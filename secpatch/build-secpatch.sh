#!/bin/bash
# build-secpatch.sh — build an OS security-patch level (ikata-agents#119)
#
#   secpatch/build-secpatch.sh <N> [--previous <PATCHES.json of level N-1>]
#                              [--baseline <snapshot timestamp>]
#                              [--packages <package list>]
#
# Builds level SEC-DEB13-<NN> for the XCESP installer ISO (Debian 13, amd64):
#   secpatch/out/sec-deb13-NN/xcesp-secpatch-deb13-NN-amd64.tgz
#   secpatch/out/sec-deb13-NN/MANIFEST.json   (the owner signs it: make sign-secpatch)
#   secpatch/out/sec-deb13-NN/PATCHES.json    (same file as inside the bundle)
#
# What a level holds (cumulative): the newest version, from trixie +
# trixie-updates + trixie-security, of every package that an ISO install can
# have (the ISO package set and its dependencies) and that is newer than in
# the baseline, the Debian 13.8 release the ISO is built from
# (snapshot.debian.org).  Every device installed from a 13.8-based ISO is at
# the baseline or newer, so one bundle fits all of them; the device upgrades
# only what it has and what is older (xcesp-ospatch --install).
#
# How: in a debian:trixie container, apt resolves the ISO package set
# against the baseline snapshot, that resolution becomes a fake dpkg status
# ("everything at 13.8"), and `apt-get --download-only dist-upgrade` against
# the current suites downloads exactly what a 13.8 system needs.  The CVEs
# per package come from the Debian changelog entries newer than the baseline
# version.  No package is installed in the container.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
N=""; PREV=""; BASELINE=20261121T120000Z; PKGS=$HERE/iso-packages-deb13.txt
while [ $# -gt 0 ]; do
    case "$1" in
        --previous) PREV=$2; shift 2 ;;
        --baseline) BASELINE=$2; shift 2 ;;
        --packages) PKGS=$2; shift 2 ;;
        -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
        *) [ -z "$N" ] || { echo "unexpected argument $1" >&2; exit 2; }; N=$1; shift ;;
    esac
done
case "$N" in ''|*[!0-9]*) echo "usage: $0 <level number> [--previous PATCHES.json]" >&2; exit 2;; esac
NN=$(printf %02d "$((10#$N))")
LEVEL=SEC-DEB13-$NN
NAME=xcesp-secpatch-deb13-$NN-amd64
OUT=$HERE/out/sec-deb13-$NN
IMAGE=${XCESP_SECPATCH_IMAGE:-docker.io/library/debian:trixie}

rm -rf "$OUT"; mkdir -p "$OUT/$NAME/repo"
grep -v '^#' "$PKGS" | sed '/^$/d' > "$OUT/packages.txt"
if [ -n "$PREV" ]; then cp "$PREV" "$OUT/previous.json"; else echo '{}' > "$OUT/previous.json"; fi

echo "Building $LEVEL (baseline snapshot $BASELINE, $(wc -l < "$OUT/packages.txt") packages) ..."
podman run --rm --network=host -v "$OUT:/out:Z" -v "$HERE/secpatch-resolve.py:/resolve.py:ro,Z" \
    -e LEVEL="$LEVEL" -e NN="$NN" -e NAME="$NAME" -e BASELINE="$BASELINE" \
    "$IMAGE" bash -euo pipefail -c '
export DEBIAN_FRONTEND=noninteractive
apt-get -qq update && apt-get -qq install -y --no-install-recommends apt-utils python3 ca-certificates >/dev/null
W=/w; mkdir -p $W/base/lists/partial $W/cur/lists/partial $W/cur/archives/partial
: > $W/empty-status
echo "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/$BASELINE/ trixie main non-free-firmware" > $W/base/sources.list
cat > $W/cur/sources.list <<EOF
deb http://deb.debian.org/debian trixie main non-free-firmware
deb http://deb.debian.org/debian trixie-updates main non-free-firmware
deb http://security.debian.org/debian-security trixie-security main non-free-firmware
EOF
aptc() {  # <dir> <status> args...  apt with a private configuration
    local d=$1 st=$2; shift 2
    apt-get -q -o Dir::Etc::sourcelist=$d/sources.list -o Dir::Etc::sourceparts=- \
        -o Dir::State::Lists=$d/lists -o Dir::State::status=$st \
        -o Dir::Cache::archives=$d/archives -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache= \
        -o APT::Get::List-Cleanup=0 -o Acquire::Languages=none -o Acquire::Retries=3 \
        -o Acquire::GzipIndexes=false "$@"
}
aptc $W/base $W/empty-status update >/dev/null
aptc $W/cur  $W/empty-status update >/dev/null
# 1. the ISO set at the baseline: what a fresh 13.8 install has
aptc $W/base $W/empty-status -s --no-install-recommends install $(cat /out/packages.txt) \
    > $W/base-sim.txt || { tail -20 $W/base-sim.txt; exit 1; }
python3 -I /resolve.py fake-status $W/base/lists $W/base-sim.txt > $W/fake-status
echo "baseline: $(grep -c ^Package: $W/fake-status) packages"
# 2. what that system needs from the current suites
aptc $W/cur $W/fake-status -s dist-upgrade > $W/cur-sim.txt
grep -E "^(Remv|Inst)" $W/cur-sim.txt | grep -c ^Inst | sed "s/^/upgrades: /"
grep ^Remv $W/cur-sim.txt | sed "s/^/note: /" || true
aptc $W/cur $W/fake-status -y --download-only dist-upgrade >/dev/null
mv $W/cur/archives/*.deb /out/$NAME/repo/ 2>/dev/null || true
cd /out/$NAME/repo && apt-ftparchive packages . > Packages 2>/dev/null
# 3. PATCHES.json (versions, origin suite, CVEs from the changelogs)
python3 -I /resolve.py patches $W/fake-status $W/cur/lists /out/$NAME/repo \
    /out/previous.json "$LEVEL" "$BASELINE" > /out/$NAME/PATCHES.json
'
cp "$OUT/$NAME/PATCHES.json" "$OUT/PATCHES.json"
tar czf "$OUT/$NAME.tgz" -C "$OUT" --owner=0 --group=0 "$NAME"
SHA=$(sha256sum "$OUT/$NAME.tgz" | cut -d' ' -f1)
python3 -I - "$OUT/MANIFEST.json" "$LEVEL" "$((10#$NN))" "$NAME.tgz" "$SHA" "$BASELINE" <<'PY'
import json, sys, datetime
out, level, n, tgz, sha, base = sys.argv[1:]
json.dump({"kind": "os-patch", "version": level, "level": int(n), "debian": "13",
           "baseline": "Debian 13.8 (snapshot " + base + ")",
           "date": datetime.date.today().isoformat(),
           "supersedes": ("SEC-DEB13-%02d" % (int(n) - 1)) if int(n) > 1 else None,
           "debian13-amd64": tgz, "sha256": {"debian13-amd64": sha}},
          open(out, "w"), indent=2)
open(out, "a").write("\n")
PY
rm -rf "$OUT/$NAME" "$OUT/packages.txt" "$OUT/previous.json"
echo "done: $OUT"
ls -la "$OUT"
python3 -I -c 'import json,sys; p=json.load(open(sys.argv[1])); print(len(p["packages"]), "packages,", sum(len(e["cves"]) for e in p["packages"]), "CVE references")' "$OUT/PATCHES.json"

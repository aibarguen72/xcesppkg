#!/bin/bash
# build-iso-repo.sh — local package repository for the offline XCESP
# installer ISO (1.1.1, plan row 12; design ~/.claude/plans/offline-iso-design.md).
#
# Usage: iso/build-iso-repo.sh [<output dir>]
#   default output: build/iso-repo/<YYYYMMDD>
#
# Every package an ISO install needs, at the versions current today (Debian 13
# main + trixie-updates + trixie-security + FRR 10.7), as a flat apt
# repository (Packages, Packages.xz, Release) plus MANIFEST.tsv.  The installer
# copies it into the new system (iso/45xcesp-repo) and installs from it only:
# no network during the install.  Network is needed here, at build time.
#
# Package set: secpatch/iso-packages-deb13.txt (installed set of an ISO
# install, also the set the OS patch levels cover) + the kernel ABI package +
# boot loaders for BIOS and UEFI + CPU microcode, closed over dependencies on
# an EMPTY dpkg status (BIOS and UEFI separately: grub-pc and grub-efi
# conflict).  Self-check: with the repo as the only source, both sets resolve.
set -euo pipefail

ISO_DIR="$(cd "$(dirname "$0")" && pwd)"
PKG_DIR="$(cd "$ISO_DIR/.." && pwd)"
OUT="${1:-$PKG_DIR/build/iso-repo/$(date +%Y%m%d)}"
LIST="$PKG_DIR/secpatch/iso-packages-deb13.txt"
KEY="$PKG_DIR/container/frrouting.gpg"
[ -f "$LIST" ] && [ -f "$KEY" ] || { echo "missing $LIST or $KEY" >&2; exit 1; }
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
find "$OUT" -maxdepth 1 -type f -delete
grep -v '^#' "$LIST" | grep -v '^[[:space:]]*$' > "$OUT/.roots"
cp "$KEY" "$OUT/.frrouting.gpg"

cat > "$OUT/.build.sh" <<'EOF'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
cd /repo
SRC=/etc/apt/sources.list.d
rm -f $SRC/*
cat > $SRC/debian.sources <<S
Types: deb
URIs: http://deb.debian.org/debian
Suites: trixie trixie-updates
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.pgp

Types: deb
URIs: http://security.debian.org/debian-security
Suites: trixie-security
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.pgp
S
apt-get -qq update
apt-get -qq install -y --no-install-recommends ca-certificates apt-utils xz-utils >/dev/null
install -m 0644 .frrouting.gpg /usr/share/keyrings/frrouting.gpg
echo "deb [signed-by=/usr/share/keyrings/frrouting.gpg] https://deb.frrouting.org/frr trixie frr-10.7" > $SRC/frr.list
apt-get -qq update

ABI=$(apt-cache depends linux-image-amd64 | awk '/Depends: linux-image-[0-9]/{print $2; exit}')
[ -n "$ABI" ] || { echo "no kernel ABI package" >&2; exit 1; }
COMMON="$(grep -vx 'grub-pc\|grub-pc-bin' .roots | tr '\n' ' ') $ABI intel-microcode iucode-tool"
BIOS="grub-pc"
UEFI="grub-efi-amd64 grub-efi-amd64-signed shim-signed efibootmgr mokutil"
: > /tmp/empty
resolve() {   # $1 = label, rest = packages; prints the closure, fails on any error
    local label=$1; shift
    apt-get -s -o Dir::State::status=/tmp/empty install --no-install-recommends "$@" > /tmp/sim.$label 2>&1 \
        || { echo "resolve $label failed:" >&2; grep -E '^E:|Depends|unmet' /tmp/sim.$label | head -20 >&2; exit 1; }
    awk '/^Inst /{print $2}' /tmp/sim.$label
}
{ resolve bios $COMMON $BIOS; resolve uefi $COMMON $UEFI; } | sort -u > .set
echo "package set: $(wc -l < .set) packages (kernel $ABI)"

apt-get -qq -o APT::Sandbox::User=root download $(cat .set) 2>&1 | grep -v '^Get:' || true
n=$(ls *.deb | wc -l)
[ "$n" -ge "$(wc -l < .set)" ] || { echo "downloaded $n of $(wc -l < .set)" >&2; exit 1; }

# sha256 of every .deb against the index it came from
for d in *.deb; do
    p=${d%%_*}
    want=$(apt-cache show --no-all-versions "$p" | awk '/^SHA256:/{print $2; exit}')
    have=$(sha256sum "$d" | cut -d' ' -f1)
    [ "$want" = "$have" ] || { echo "sha256 mismatch: $d" >&2; exit 1; }
done

apt-ftparchive packages . > Packages
xz -k -9 Packages
apt-ftparchive -o APT::FTPArchive::Release::Origin=XCESP \
    -o APT::FTPArchive::Release::Label="XCESP installer repository" \
    -o APT::FTPArchive::Release::Suite=xcesp-install \
    -o APT::FTPArchive::Release::Codename=trixie release . > Release
awk -v RS= -F'\n' '{for(i=1;i<=NF;i++){split($i,a,": ");f[a[1]]=a[2]} print f["Package"]"\t"f["Version"]"\t"f["Architecture"]"\t"f["SHA256"]"\t"f["Size"]; delete f}' Packages \
    | sort > MANIFEST.tsv

# Self-check: the repo alone resolves both sets on an empty system.
rm -f $SRC/*
echo "deb [trusted=yes] file:/repo ./" > $SRC/xcesp.list
rm -rf /var/lib/apt/lists/*
apt-get -qq update
resolve bios-check $COMMON $BIOS > /dev/null
resolve uefi-check $COMMON $UEFI > /dev/null
echo "self-check: BIOS and UEFI sets resolve from the repo alone"
EOF

podman run --rm -v "$OUT:/repo:Z" docker.io/library/debian:trixie bash /repo/.build.sh
rm -f "$OUT/.build.sh" "$OUT/.roots" "$OUT/.frrouting.gpg" "$OUT/.set"
echo "==> $OUT: $(ls "$OUT"/*.deb | wc -l) packages, $(du -sh "$OUT" | cut -f1)"

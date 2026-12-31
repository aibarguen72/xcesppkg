#!/bin/bash
# build.sh — build (and optionally save) the generic XCESP container image.
#
# Usage: container/build.sh [<xcespkg-debian tarball>] [--save]
#   default tarball: ../xcespkg-debian-<PRJVERSION>.tar.gz (debian/build-debian.sh)
#   image:  xcesp:<version>     --save: also xcesp-<version>-x86_64.tar
#           (docker-archive, for `xcesp-ctr.sh load` on another host)
set -euo pipefail

CTR_DIR="$(cd "$(dirname "$0")" && pwd)"
PKG_DIR="$(cd "$CTR_DIR/.." && pwd)"
VERSION="$(grep '^PRJVERSION' "$PKG_DIR/PROJECT" | awk -F':=' '{gsub(/ /,"",$2); print $2}')"
TARBALL=""; SAVE=0
for a in "$@"; do
    case "$a" in --save) SAVE=1 ;; *) TARBALL="$a" ;; esac
done
TARBALL="${TARBALL:-$PKG_DIR/xcespkg-debian-$VERSION.tar.gz}"
[ -f "$TARBALL" ] || { echo "tarball not found: $TARBALL (run debian/build-debian.sh)" >&2; exit 1; }
VERSION_TAG="${XCESP_CTR_TAG:-$VERSION}"
TAG="xcesp:$VERSION_TAG"

# Build context = this directory + the tarball (bare file name for COPY).
NAME="$(basename "$TARBALL")"
cp "$TARBALL" "$CTR_DIR/$NAME"
trap 'rm -f "$CTR_DIR/$NAME"' EXIT
# A security rebuild (XCESP_CTR_TAG=<ver>-sN) must re-run apt-get upgrade:
# a cached upgrade layer from the original build would carry no new fixes.
NOCACHE=(); [ -n "${XCESP_CTR_TAG:-}" ] && NOCACHE=(--no-cache)
echo "==> building $TAG from $NAME ${NOCACHE[*]}"
# 1.2 (xNMS K2): the image says what it is.  xcesp.version = the XCESP
# version of the tarball inside (from its name), image.version = the image
# tag version (adds -sN for a security rebuild).
XCESP_VER=$(echo "$NAME" | sed -n 's/^xcespkg-debian-\(.*\)\.tar\.gz$/\1/p'); XCESP_VER=${XCESP_VER:-$VERSION}
LABELS=(--label "xcesp.version=$XCESP_VER"
        --label "org.opencontainers.image.version=$VERSION_TAG"
        --label "org.opencontainers.image.revision=$(git -C "$PKG_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
        --label "org.opencontainers.image.created=$(date -u +%FT%TZ)")
podman build --pull=always "${NOCACHE[@]}" "${LABELS[@]}" --build-arg "XCESPPKG_TARBALL=$NAME" -t "$TAG" "$CTR_DIR"
podman images --filter "reference=$TAG"

if [ "$SAVE" = 1 ]; then
    OUT="$PKG_DIR/xcesp-$VERSION_TAG-x86_64.tar"
    echo "==> saving $TAG -> $OUT"
    rm -f "$OUT"   # podman cannot overwrite a docker-archive
    podman save --format=docker-archive -o "$OUT" "$TAG"
    echo "==> $OUT ($(du -h "$OUT" | cut -f1))"
    sha256sum "$OUT"
fi

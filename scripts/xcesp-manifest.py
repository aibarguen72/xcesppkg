#!/usr/bin/env python3
"""Write MANIFEST.json for an XCESPKG release.

Usage: xcesp-manifest.py VERSION KEY=TARBALL [KEY=TARBALL ...] > MANIFEST.json

Keys: x86_64 (Fedora/RHEL build), debian-x86_64 (Debian build, #107), arm64,
and since 1.2 the container image tars ctr-x86_64 (xcesp-<v>-x86_64.tar) and
ctr-modem-arm64 (xcesp-modem-<v>-arm64.tar) for xNMS (XNMS-INTERFACE §3.5).
xcespserver looks up only its host's key, so the extra keys are ignored there.
A tarball that does not exist is skipped.  The format stays readable by the
`copy sw latest` of every older xcespserver: an object with "version", one
asset name per key, and "sha256" {key: hex}.  ikata-agents#105: the release
signs the exact bytes written here (`make sign`), so never edit the file by
hand after signing.
"""

import hashlib
import json
import os
import sys


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    manifest = {'version': sys.argv[1]}
    shas = {}
    for arg in sys.argv[2:]:
        key, _, path = arg.partition('=')
        if not os.path.isfile(path):
            continue
        manifest[key] = os.path.basename(path)
        shas[key] = sha256(path)
    if 'x86_64' not in shas:
        sys.exit('xcesp-manifest: the x86_64 tarball is required')
    manifest['sha256'] = shas
    sys.stdout.write(json.dumps(manifest, indent=2) + '\n')


if __name__ == '__main__':
    main()

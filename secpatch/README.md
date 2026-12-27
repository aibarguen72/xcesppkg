# OS security-patch levels (ikata-agents#119)

Debian security patches for hosts installed from the XCESP installer ISO,
including hosts with no Internet access.

- A level is called `SEC-DEB13-NN`. Levels don't depend on the XCESP version:
  the XCESP tarball never changes the OS.
- Levels are cumulative. Each one holds the newest fixed version of every package
  that an ISO install can have and that changed since the ISO's Debian release
  (13.8). A device that skipped levels installs the newest one directly.
- A level is a flat apt repository: `repo/Packages` plus the `.deb` files, and
  `PATCHES.json`. It is signed with the XCESPKG release key, which is the same
  check as for XCESPKG releases (#105).
- `show server`, SNMP and xNMS show the level after the XCESP version, for
  example `1.1.1 SEC-DEB13-02`. Status key: `server/os-patch/level`. Status key
  with a single string: `server/sw/main/release-full`.

## Build a level (developer)

```
secpatch/build-secpatch.sh <N> [--previous secpatch/out/sec-deb13-<N-1>/PATCHES.json]
```

The build runs in a `debian:trixie` container (podman) and downloads from
snapshot.debian.org (the baseline) and from deb.debian.org and
security.debian.org (the current packages). It writes
`secpatch/out/sec-deb13-NN/`:

| File | Content |
|---|---|
| `xcesp-secpatch-deb13-NN-amd64.tgz` | the bundle (apt repository + PATCHES.json) |
| `MANIFEST.json` | kind `os-patch`, level, Debian release, bundle name and sha256 |
| `PATCHES.json` | per package: version, baseline version, source, origin (security / updates / point release), level that last changed it, CVEs |

- **Where the CVEs come from:** the Debian changelog entries that are newer than
  the baseline version.
- **Kernel CVEs:** the kernel packages don't ship their changelog, so their CVE
  list is empty. Check DSA/DLA for kernel fixes.
- **Package set:** `iso-packages-deb13.txt`, the installed packages of an ISO
  install. Update it when the ISO's package selection changes. A package that
  is only on some devices is still covered if it is in this list.

## Test before the release

There is no rollback for OS packages, so every level must pass these tests
before it ships:

1. Apply the level to a QEMU install of the oldest supported ISO and of the
   newest one: `copy os-patch <file> staged`, then `os-patch-install`, then a
   reboot.
2. Run `iso/test-firstboot.py` on both installs.
3. Run a lab regression on fclab2.

## Release (owner)

1. `make sign-secpatch LEVEL=NN XCESP_SIGNING_KEY=<key>` (the offline key).
2. Create a GitHub release of **xcesppkg** with tag `sec-deb13-NN`, title
   `OS patch level SEC-DEB13-NN`, and the flag `--latest=false`.
   - The flag matters: `copy sw latest` installs the release marked Latest, and
     it must stay the XCESPKG release.
   - Don't mark it as a pre-release: `copy os-patch latest` skips pre-releases.
3. Attach the bundle, `MANIFEST.json`, `MANIFEST.json.sig` and `PATCHES.json`.
   For a final level, also attach its SBOM, made from the bundle:

   ```
   python3 scripts/xcesp-sbom.py level xcesp-secpatch-deb13-NN-amd64.tgz \
       --deliverable xcesp-secpatch-deb13-amd64 --version SEC-DEB13-NN \
       -o sbom-xcesp-secpatch-deb13-amd64-SEC-DEB13-NN.cdx.json
   ```

   It lists every package in the bundle (purl, SHA-256 and SHA-512, licence,
   the baseline version it replaces) and every CVE of `PATCHES.json` as a
   resolved vulnerability of the fixed package versions.
4. xcybsec rescans the level and closes the class B issues with the level
   reference.

## On the device

```
copy os-patch latest staged                    # online: newest published level
copy os-patch scp://user@nms/path/xcesp-secpatch-deb13-01-amd64.tgz staged
copy os-patch xcesp-secpatch-deb13-01-amd64.tgz staged   # already in dsk/img/os-patch
os-patch-install                               # roles 1/2, runs in the background
show os-patch                                  # level, last install, history
```

- **scp/sftp/ftp source:** `MANIFEST.json` and `MANIFEST.json.sig` must be in
  the same directory as the bundle.
- **USB source:** copy all three files into `/var/xcesp/dsk/img/os-patch/`.
- **Root helper:** `/usr/lib/xcesp/xcesp-ospatch --install`. It repeats every
  check as root: signature, Debian release, no downgrade, sha256.
- **What gets upgraded:** only the installed packages that are older than the
  bundle's version. The source is a private apt source with no network access.
- **Records:** in `/var/lib/xcesp/os-patch/` (`level`, `state`,
  `history.jsonl`). They survive XCESP software swaps.
- **Containers:** they get a rebuilt image instead, and the helper refuses to
  run in a container.

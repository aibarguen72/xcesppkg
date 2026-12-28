# XCESP installer (USB / DVD, x86_64) — Debian 13 + XCESP

A bootable image that installs Debian 13 and XCESP on a server or a
virtual machine, unattended and offline (1.1.1: no network during the
install).  Built from the official Debian netinst image plus a package
repository with everything the install needs; BIOS and UEFI; hybrid, so it
can be written to a USB stick with `dd`.  About 1.1 GB (limit 1.5 GB).

## Build

```
make                                                   # xcespkg-<ver>.tar.gz
debian/build-debian.sh                                 # xcespkg-debian-<ver>.tar.gz
iso/build-iso.sh ~/Downloads/debian-13.x.y-amd64-netinst.iso
                                                       # -> xcesp-installer-<ver>-amd64.iso
```

`build-iso.sh` runs `iso/build-iso-repo.sh` first when there is no package
repository from today in `build/iso-repo/<date>` (`--refresh-repo` rebuilds
it; `XCESP_ISO_REPO=<dir>` uses another one).  The repository is every package
of `secpatch/iso-packages-deb13.txt` (the same list the OS patch levels
cover) plus the kernel, both boot loaders (BIOS and UEFI) and CPU microcode,
closed over their dependencies, at the versions current on the build day
(Debian main, trixie-updates, trixie-security, FRR 10.7).  It checks every
.deb against the archive's sha256 and that the repository alone resolves a
BIOS and a UEFI install.  Network is needed at build time only.  Design:
`~/.claude/plans/offline-iso-design.md`.

The Debian image comes from
<https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/> (check it
against `SHA256SUMS`).  `build-iso.sh` runs xorriso in a `debian:trixie`
container and keeps the image's own boot setup.  `--serial-test` builds a
variant with a serial console and a 5-second menu timeout for an
unattended QEMU test — never ship it.

## What the image does

The boot menu (BIOS and UEFI) gets three first entries, **Install XCESP
(ERASES THE FIRST DISK)** (screen), **ttyS0: Install XCESP ...** and
**ttyS1: Install XCESP ...** (installer and installed system on that serial
port, 115200 8N1); the
first is selected but nothing starts until Enter is pressed.  The menus are
also shown on, and read from, the serial port (isolinux: ttyS0 only; GRUB:
ttyS0 and ttyS1).  The entries run the Debian installer with `preseed.cfg`:

* the whole first disk, one partition plus swap (EFI partition on UEFI);
* no network setup and no network mirror: the apt-setup generator
  `45xcesp-repo` (put in place by `partman/early_command`) copies
  `/xcesp/repo` into the new system and adds it as the only package source;
  `late.sh` upgrades everything from it (base packages from the netinst pool
  to the repository's versions, new kernel, old kernel purged), removes the
  copy, and writes the installed system's online sources (Debian, security,
  FRR), which the install never contacts;
* no root login; administrator `xcespadmin` (sudo) with the initial
  password `xcesp`, which must be changed at the first login;
* Debian standard system, SSH server, and the XCESP runtime packages (FRR,
  strongSwan, net-snmp, chrony, DSP libraries, ...);
* XCESP itself from `/xcesp/xcespkg-debian-*.tar.gz` on the medium, with the
  package's `install.sh` (`late.sh`), log in `/var/log/xcesp-install.log`.

The other entries of the Debian menu are unchanged, except that Debian's
30-second automatic start of the speech-synthesis installer is removed.

## First login

On the console or over SSH, log in as `xcespadmin` / `xcesp`, set a new
password, and answer the setup (`xcesp-setup`, offered once, rerun with
`sudo xcesp-setup`):

1. management interface and address (DHCP or static, gateway, DNS);
2. XCESP status and the **system-mac** to request licences for, and how to
   enter the codes (`server 1 / license-auth system-mac / license-code`).

XCESP starts at every boot (`xcesp.service`); configure it with `xcespcli`.

#!/bin/sh
# late.sh — preseed late_command of the XCESP installer (runs in the
# installer, the new system is mounted at /target).
#
# Installs XCESP from /cdrom/xcesp/xcespkg-debian-*.tar.gz with the package's
# own install.sh inside the new system (systemctl only enables units in the
# chroot), installs the first-login setup, and forces the administrator to
# change the initial password.  The log stays in /var/log/xcesp-install.log.
set -u
LOG=/target/var/log/xcesp-install.log
echo "XCESP installer late_command $(date)" > "$LOG"

TGZ=$(ls /cdrom/xcesp/xcespkg-debian-*.tar.gz 2>/dev/null | head -1)
if [ -z "$TGZ" ]; then
    echo "no XCESP package on the installer medium" >> "$LOG"
    exit 0
fi
mkdir -p /target/root/xcesp-install
cp "$TGZ" /target/root/xcesp-install/
cp /cdrom/xcesp/xcesp-setup /target/usr/sbin/xcesp-setup
chmod 0755 /target/usr/sbin/xcesp-setup
cp /cdrom/xcesp/xcesp-firstlogin.sh /target/etc/profile.d/xcesp-firstlogin.sh
chmod 0644 /target/etc/profile.d/xcesp-firstlogin.sh

# Security updates: left out of the install (preseed services-select), added
# here so the installed system receives them with apt.
if ! grep -qs 'debian-security' /target/etc/apt/sources.list; then
    printf '\n# Security updates (added by the XCESP installer)\ndeb http://security.debian.org/debian-security trixie-security main non-free-firmware\n' \
        >> /target/etc/apt/sources.list
    echo "security source added to /etc/apt/sources.list" >> "$LOG"
fi

# ... and applied now (1.0.10): the installer takes packages from the medium /
# main mirror without upgrading them (pkgsel/upgrade none) and does not use the
# security source during the install, so a new system would otherwise start
# without the published fixes.  Bounded in time; offline, the install goes on
# and the marker tells the first login to run apt-get upgrade.
# in-target sends a command's output to the installer's syslog, not to our
# log: the commands append to the log themselves (path inside the target).
# The index update is retried (security.debian.org timed out in the 1.0.9 and
# 1.0.10 QEMU tests) and the upgrade runs with whatever indexes did download;
# success = the security index is present and nothing is left to upgrade.
# --with-new-pkgs: a kernel update is a NEW package (linux-image-<abi>) that
# plain `apt-get upgrade` keeps back (1.0.10 QEMU test); nothing is removed.
in-target sh -c 'export DEBIAN_FRONTEND=noninteractive; L=/var/log/xcesp-install.log
    for i in 1 2 3; do
        timeout 300 apt-get -q -o Acquire::http::Timeout=30 update >> $L 2>&1 && break
        echo "apt-get update attempt $i failed" >> $L; sleep 10
    done
    timeout 1800 apt-get -q -y --with-new-pkgs -o Dpkg::Options::=--force-confold upgrade >> $L 2>&1
    echo "apt-get upgrade exit $?" >> $L'
if in-target sh -c 'ls /var/lib/apt/lists/*debian-security*Packages* > /dev/null 2>&1 &&
        test "$(apt-get -s -q --with-new-pkgs upgrade 2>/dev/null | grep -c ^Inst)" = 0'; then
    echo "security / point-release upgrade done" >> "$LOG"
else
    echo "WARNING: upgrade failed or incomplete (offline?): run apt upgrade" >> "$LOG"
    mkdir -p /target/var/lib/xcesp
    touch /target/var/lib/xcesp/upgrade-pending
fi

in-target sh -c 'cd /root/xcesp-install && tar xzf xcespkg-debian-*.tar.gz && \
    cd xcespkg-debian-* && XCESP_NO_PKG_INSTALL=1 ./install.sh' >> "$LOG" 2>&1
echo "install.sh exit $?" >> "$LOG"

in-target systemctl enable xcesp.service >> "$LOG" 2>&1
in-target chage -d 0 xcespadmin >> "$LOG" 2>&1
mkdir -p /target/var/lib/xcesp
touch /target/var/lib/xcesp/firstboot-pending
exit 0

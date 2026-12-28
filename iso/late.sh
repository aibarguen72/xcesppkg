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

# Packages: the installer took the base system from the medium's Debian pool
# (13.x point release) and the rest from the medium's XCESP repository
# (iso/45xcesp-repo, current versions of the build day).  Upgrade everything
# to the repository's versions now, with the repository as the ONLY source
# (no network during the install, 1.1.1).  in-target sends a command's output
# to the installer's syslog, not to our log: the commands append to the log
# themselves (path inside the target).  --with-new-pkgs: a kernel update is a
# NEW package (linux-image-<abi>) that plain `apt-get upgrade` keeps back.
REPO=/var/lib/xcesp/install-repo
if [ -f "/target$REPO/Packages" ]; then
    echo "deb [trusted=yes] file:$REPO ./" > /target/tmp/xcesp-repo.list
    in-target sh -c 'export DEBIAN_FRONTEND=noninteractive; L=/var/log/xcesp-install.log
        A="-o Dir::Etc::SourceList=/tmp/xcesp-repo.list -o Dir::Etc::SourceParts=/nonexistent"
        apt-get -q $A update >> $L 2>&1
        timeout 1800 apt-get -q -y $A --with-new-pkgs -o Dpkg::Options::=--force-confold upgrade >> $L 2>&1
        echo "apt-get upgrade (install repository) exit $?" >> $L
        test "$(apt-get -s -q $A --with-new-pkgs upgrade 2>/dev/null | grep -c ^Inst)" = 0'
    UPGRADED=$?
else
    echo "WARNING: no install repository in the new system ($REPO)" >> "$LOG"
    UPGRADED=1
fi
if [ "$UPGRADED" = 0 ]; then
    echo "offline upgrade done: nothing left to upgrade from the install repository" >> "$LOG"
    # ikata-agents#106: keep only the kernel linux-image-amd64 depends on.
    # The media kernel stays installed after the upgrade (in d-i it is the
    # RUNNING kernel, so apt never removes it) and keeps its unfixed CVEs in
    # the GRUB fallback.  Purged only when the new kernel and its initramfs
    # are in place; the debconf answer lets the kernel package's removal check
    # (which sees the installer's kernel running) go ahead unattended.
    in-target sh -c 'L=/var/log/xcesp-install.log; export DEBIAN_FRONTEND=noninteractive
        K=$(dpkg-query -W -f="\${Depends}" linux-image-amd64 2>/dev/null | sed "s/[ ,|].*//")
        V=${K#linux-image-}
        if [ -z "$K" ] || ! dpkg-query -W -f="\${Status}" "$K" 2>/dev/null | grep -q "ok installed" ||
           [ ! -s "/boot/vmlinuz-$V" ] || [ ! -s "/boot/initrd.img-$V" ]; then
            echo "old kernels kept: target kernel ${K:-?} not complete" >> $L; exit 0
        fi
        OLD=$(dpkg-query -W -f="\${Package} \${Status}\n" "linux-image-[0-9]*" 2>/dev/null |
              awk -v k="$K" "\$4 == \"installed\" && \$1 != k {print \$1}")
        [ -n "$OLD" ] || { echo "one kernel installed: $K" >> $L; exit 0; }
        echo "linux-base linux-base/removing-running-kernel boolean false" | debconf-set-selections
        echo "purging old kernels:" $OLD "(keeping $K)" >> $L
        A="-o Dir::Etc::SourceList=/tmp/xcesp-repo.list -o Dir::Etc::SourceParts=/nonexistent"
        timeout 600 apt-get -q -y $A purge $OLD >> $L 2>&1
        echo "kernel purge exit $?" >> $L
        update-grub >> $L 2>&1'
    in-target sh -c 'dpkg-query -W -f="\${Package} \${Status}\n" "linux-image-[0-9]*" |
        grep " installed$"' >> "$LOG" 2>&1
else
    echo "WARNING: offline upgrade failed or incomplete: run apt upgrade or install an OS patch level" >> "$LOG"
    mkdir -p /target/var/lib/xcesp
    touch /target/var/lib/xcesp/upgrade-pending
fi

# The install repository goes: the copy, its sources line, its apt lists.
rm -rf "/target$REPO" /target/tmp/xcesp-repo.list
rm -f /target/var/lib/apt/lists/*xcesp_install-repo*
sed -i -e '/XCESP installer repository/d' -e '\#file:/var/lib/xcesp/install-repo#d' /target/etc/apt/sources.list
echo "install repository removed" >> "$LOG"

# Online sources of the installed system, never contacted during the install:
# a site with Internet access can use apt; an offline site installs OS patch
# levels (copy os-patch / os-patch-install).  FRR from FRR's own repository.
if ! grep -qs '^deb http://deb.debian.org/debian trixie ' /target/etc/apt/sources.list; then
    printf '\n# Debian (added by the XCESP installer)\ndeb http://deb.debian.org/debian trixie main non-free-firmware\ndeb http://deb.debian.org/debian trixie-updates main non-free-firmware\n' \
        >> /target/etc/apt/sources.list
fi
if ! grep -qs 'debian-security' /target/etc/apt/sources.list; then
    printf '\n# Security updates (added by the XCESP installer)\ndeb http://security.debian.org/debian-security trixie-security main non-free-firmware\n' \
        >> /target/etc/apt/sources.list
    echo "security source added to /etc/apt/sources.list" >> "$LOG"
fi
mkdir -p /target/etc/apt/keyrings
cp /cdrom/xcesp/frrouting.gpg /target/etc/apt/keyrings/frrouting.gpg
chmod 0644 /target/etc/apt/keyrings/frrouting.gpg
printf '## FRRouting (FRR 10.7, added by the XCESP installer)\ndeb [signed-by=/etc/apt/keyrings/frrouting.gpg] https://deb.frrouting.org/frr trixie frr-10.7\n' \
    > /target/etc/apt/sources.list.d/frr.list

in-target sh -c 'cd /root/xcesp-install && tar xzf xcespkg-debian-*.tar.gz && \
    cd xcespkg-debian-* && XCESP_NO_PKG_INSTALL=1 ./install.sh' >> "$LOG" 2>&1
echo "install.sh exit $?" >> "$LOG"

in-target systemctl enable xcesp.service >> "$LOG" 2>&1
in-target chage -d 0 xcespadmin >> "$LOG" 2>&1
mkdir -p /target/var/lib/xcesp
touch /target/var/lib/xcesp/firstboot-pending
exit 0

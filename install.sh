#!/bin/bash
# install.sh — XCESP system installer
# Must be run as root:  sudo ./install.sh
set -euo pipefail

INSTALL_DIR="$(cd "$(dirname "$0")" && pwd)"

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
BINDIR=/usr/bin
XCESP_BASE=/var/xcesp
CFG_DIR=$XCESP_BASE/cfg
LOG_DIR=$XCESP_BASE/log
SCHEMA_DIR=$XCESP_BASE/schema
RULES_DIR=$XCESP_BASE/rules
DOC_DIR=$XCESP_BASE/doc
VENV_DIR=$XCESP_BASE/venv
PYLIB_DIR=$XCESP_BASE/lib/python
MAINSW_DIR=$XCESP_BASE/mainsw
BACKUPSW_DIR=$XCESP_BASE/backupsw
DSK_DIR=$XCESP_BASE/dsk
RUN_DIR=/run/xcesp
# Persisted DHCP lease storage (survives reboot — /run is tmpfs)
VAR_LIB_DIR=/var/lib/xcesp
DHCP_LEASE_DIRS="$VAR_LIB_DIR/dhcp-client $VAR_LIB_DIR/dhcp4 $VAR_LIB_DIR/dhcp6"
SYSTEMD_DIR=/etc/systemd/system
XCESP_USER=xcesp
XCESP_GROUP=xcesp

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
info()  { echo "[INFO]  $*"; }
warn()  { echo "[WARN]  $*" >&2; }
error() { echo "[ERROR] $*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Privilege check
# ---------------------------------------------------------------------------
[ "$(id -u)" -eq 0 ] || error "install.sh must be run as root  (sudo ./install.sh)"

# ---------------------------------------------------------------------------
# System user and group
# ---------------------------------------------------------------------------
info "Checking xcesp system account..."
if ! getent group "$XCESP_GROUP" > /dev/null 2>&1; then
    groupadd --system "$XCESP_GROUP"
    info "  Created group: $XCESP_GROUP"
fi
XCESP_HOME="/home/$XCESP_USER"
if ! getent passwd "$XCESP_USER" > /dev/null 2>&1; then
    useradd --system \
            --gid "$XCESP_GROUP" \
            --home-dir "$XCESP_HOME" \
            --no-create-home \
            --shell /usr/sbin/nologin \
            --comment "XCESP service account" \
            "$XCESP_USER"
    info "  Created user: $XCESP_USER"
fi
# Home directory: needed for scp/sftp known_hosts storage.
# Idempotent — safe to run on reinstall or if user already existed.
install -d -o "$XCESP_USER" -g "$XCESP_GROUP" -m 0750 "$XCESP_HOME"
install -d -o "$XCESP_USER" -g "$XCESP_GROUP" -m 0700 "$XCESP_HOME/.ssh"

# ---------------------------------------------------------------------------
# Directory layout
# ---------------------------------------------------------------------------
info "Creating directory layout..."
for d in "$CFG_DIR" "$LOG_DIR" "$SCHEMA_DIR" \
          "$RULES_DIR/config-to-objects" "$RULES_DIR/status-to-global" \
          "$MAINSW_DIR/bin" "$MAINSW_DIR/schema" \
          "$MAINSW_DIR/rules/config-to-objects" "$MAINSW_DIR/rules/status-to-global" \
          "$MAINSW_DIR/python" \
          "$RUN_DIR" \
          $DHCP_LEASE_DIRS; do
    mkdir -p "$d"
done

# backupsw: create only if it does not exist (preserve any existing backup)
if [ ! -d "$BACKUPSW_DIR" ]; then
    mkdir -p "$BACKUPSW_DIR"
    info "  Created empty $BACKUPSW_DIR"
else
    info "  $BACKUPSW_DIR already exists — leaving untouched"
fi

# dsk: file storage directories (writable by xcesp group)
for d in "$DSK_DIR/img" "$DSK_DIR/bcfg" "$DSK_DIR/log" "$DSK_DIR/cap" "$DSK_DIR/rec"; do
    mkdir -p "$d"
    chown root:"$XCESP_GROUP" "$d"
    chmod 775 "$d"
done
info "  Created $DSK_DIR/{img,bcfg,log,cap,rec}"

# dsk/cert: X.509 certificate and private-key storage.  Subdirectory
# layout — read by FileActionHandler (cert-* actions) and by charon when
# strongSwan picks up the per-namespace creds:
#   ca/   CA certificates (public material) — group-readable
#   dev/  Device (own) certificates          — group-readable
#   key/  Private keys                       — group-readable, NOT world
# Files inside use mode 0640 (group-only); the dirs are 0750 so non-xcesp
# users can't list private key names either.  The dirs are owned by
# $XCESP_USER: xcespserver (uid xcesp) writes the keys and certs
# (ikata-agents#32).  Keep in sync with xcesp-activate.
for d in "$DSK_DIR/cert" "$DSK_DIR/cert/ca" "$DSK_DIR/cert/dev" "$DSK_DIR/cert/key"; do
    mkdir -p "$d"
    chown "$XCESP_USER:$XCESP_GROUP" "$d"
    chmod 0750 "$d"
done
info "  Created $DSK_DIR/cert/{ca,dev,key} (owner $XCESP_USER, mode 0750)"

# ---------------------------------------------------------------------------
# Binaries → /var/xcesp/mainsw/bin/  AND  /usr/bin/
# ---------------------------------------------------------------------------
info "Installing binaries..."
for bin in xcespserver xcespcli xcespproc xcespwdog xcesp-recexport; do
    src="$INSTALL_DIR/bin/$bin"
    [ -f "$src" ] || error "Binary not found in package: $src"
    install -o root -g root -m 0755 "$src" "$MAINSW_DIR/bin/$bin"
    install -o root -g root -m 0755 "$src" "$BINDIR/$bin"
    info "  $BINDIR/$bin"
done

# xcesp-ip → /usr/lib/xcesp/ (NOT on PATH).  This is a privileged wrapper
# only invoked by xcesp-dhclient-script.  Keeping it off PATH means normal
# users can't discover it; its file caps (applied by xcesp-activate) only
# help our script's code path.
info "Installing xcesp-ip wrapper..."
src="$INSTALL_DIR/bin/xcesp-ip"
if [ -f "$src" ]; then
    install -d -o root -g root -m 0755 "$MAINSW_DIR/lib/xcesp"
    install -d -o root -g root -m 0755 /usr/lib/xcesp
    install -o root -g root -m 0755 "$src" "$MAINSW_DIR/lib/xcesp/xcesp-ip"
    install -o root -g root -m 0755 "$src" /usr/lib/xcesp/xcesp-ip
    info "  /usr/lib/xcesp/xcesp-ip (and $MAINSW_DIR/lib/xcesp/)"
else
    warn "xcesp-ip wrapper not in package — DHCP client may fail on Debian/Fedora"
fi

# 0.2.10: xcesp-tacacs-auth → /usr/lib/xcesp/ (NOT on PATH).
# Custom TACACS+ authentication tool built into xcesppkg at build time
# (links libcrypto for the MD5 keystream).  Invoked by sshd ForceCommand
# on the xcesp-tacacs pool account when centralised AAA is enabled.
info "Installing xcesp-tacacs-auth..."
src="$INSTALL_DIR/bin/xcesp-tacacs-auth"
if [ -f "$src" ]; then
    install -d -o root -g root -m 0755 "$MAINSW_DIR/lib/xcesp"
    install -d -o root -g root -m 0755 /usr/lib/xcesp
    install -o root -g root -m 0755 "$src" "$MAINSW_DIR/lib/xcesp/xcesp-tacacs-auth"
    install -o root -g root -m 0755 "$src" /usr/lib/xcesp/xcesp-tacacs-auth
    info "  /usr/lib/xcesp/xcesp-tacacs-auth (and $MAINSW_DIR/lib/xcesp/)"
else
    warn "xcesp-tacacs-auth not in package — TACACS+ authentication will be unavailable"
fi

# 0.2.16: xcesp-radius-auth → /usr/lib/xcesp/ (NOT on PATH).
# Custom RADIUS authentication tool built into xcesppkg at build time
# (links libcrypto for MD5).  Invoked by sshd ForceCommand on the
# xcesp-radius pool account when centralised AAA is enabled.
info "Installing xcesp-radius-auth..."
src="$INSTALL_DIR/bin/xcesp-radius-auth"
if [ -f "$src" ]; then
    install -d -o root -g root -m 0755 "$MAINSW_DIR/lib/xcesp"
    install -d -o root -g root -m 0755 /usr/lib/xcesp
    install -o root -g root -m 0755 "$src" "$MAINSW_DIR/lib/xcesp/xcesp-radius-auth"
    install -o root -g root -m 0755 "$src" /usr/lib/xcesp/xcesp-radius-auth
    info "  /usr/lib/xcesp/xcesp-radius-auth (and $MAINSW_DIR/lib/xcesp/)"
else
    warn "xcesp-radius-auth not in package — RADIUS authentication will be unavailable"
fi

# 0.4.11: xcesp-ipsec-vip-installer → /usr/lib/xcesp/ (NOT on PATH).
# POSIX-sh updown script invoked by strongSwan's charon per CHILD_SA
# install/uninstall for connections that use the `install-vip-on <iface>`
# schema attr.  Handles the IKEv2 CFG_REPLY virtual IP by installing it
# on a caller-designated loopback interface (multi-hub scenarios where
# each hub assigns a distinct VIP — charon's global install_virtual_ip_on
# can't pin per-connection).  See xcesp-on-rtr/schema/ipsec-connection.schema.
info "Installing xcesp-ipsec-vip-installer..."
src="$INSTALL_DIR/scripts/xcesp-ipsec-vip-installer"
if [ -f "$src" ]; then
    install -d -o root -g root -m 0755 /usr/lib/xcesp
    install -o root -g root -m 0755 "$src" /usr/lib/xcesp/xcesp-ipsec-vip-installer
    install -d -o root -g root -m 0755 "$MAINSW_DIR/lib/xcesp"
    install -o root -g root -m 0755 "$src" "$MAINSW_DIR/lib/xcesp/xcesp-ipsec-vip-installer"
    info "  /usr/lib/xcesp/xcesp-ipsec-vip-installer (and $MAINSW_DIR/lib/xcesp/)"
else
    warn "xcesp-ipsec-vip-installer not in package — IPsec VIP-on-loopback install-vip-on schema attr will be inert"
fi

# xcesp-cpu-layout → /usr/lib/xcesp/ (NOT on PATH) and mainsw/scripts/.
# Run by xcesp-activate on every start: applies `server N / cpu-layout`
# (IRQ steering to housekeeping CPUs, xcespproc CPU sets, rmem_default).
info "Installing xcesp-cpu-layout..."
src="$INSTALL_DIR/scripts/xcesp-cpu-layout"
if [ -f "$src" ]; then
    install -d -o root -g root -m 0755 /usr/lib/xcesp "$MAINSW_DIR/scripts"
    install -o root -g root -m 0755 "$src" /usr/lib/xcesp/xcesp-cpu-layout
    install -o root -g root -m 0755 "$src" "$MAINSW_DIR/scripts/xcesp-cpu-layout"
    info "  /usr/lib/xcesp/xcesp-cpu-layout (and $MAINSW_DIR/scripts/)"
else
    warn "xcesp-cpu-layout not in package — server cpu-layout will be inert"
fi

# xcesp-hostperms → /usr/lib/xcesp/ and mainsw/scripts/ (ikata-agents#101).
# Re-applies XCESP's changes to package-owned files (charon setuid, daemon
# caps, FRR access).  xcesp-activate runs it on every start and installs the
# apt / dnf hooks that run it after every package transaction.  dnf5 needs
# the actions plugin for its hook: installed here, best effort.
info "Installing xcesp-hostperms..."
src="$INSTALL_DIR/scripts/xcesp-hostperms"
if [ -f "$src" ]; then
    install -d -o root -g root -m 0755 /usr/lib/xcesp "$MAINSW_DIR/scripts"
    install -o root -g root -m 0755 "$src" /usr/lib/xcesp/xcesp-hostperms
    install -o root -g root -m 0755 "$src" "$MAINSW_DIR/scripts/xcesp-hostperms"
    info "  /usr/lib/xcesp/xcesp-hostperms (and $MAINSW_DIR/scripts/)"
    if command -v dnf5 >/dev/null 2>&1 && [ "${XCESP_NO_PKG_INSTALL:-0}" != "1" ] \
            && ! ls /usr/lib*/libdnf5/plugins/actions.so >/dev/null 2>&1; then
        timeout 300 dnf -y -q install libdnf5-plugin-actions >/dev/null 2>&1 \
            && info "  libdnf5-plugin-actions installed (dnf hook)" \
            || warn "dnf could not install libdnf5-plugin-actions: after a dnf update, restart XCESP"
    fi
else
    warn "xcesp-hostperms not in package — package updates may break IPsec until XCESP restarts"
fi

# xcesp-ospatch → /usr/lib/xcesp/ and mainsw/scripts/, release public keys →
# /usr/lib/xcesp/keys/ and mainsw/keys/ (ikata-agents#119).  The root helper of
# `os-patch-install` (Debian OS security-patch levels, ISO hosts) checks a
# level's MANIFEST.json.sig with these keys; its sudoers rule is written by
# xcesp-activate (sudoers.d/xcesp-reboot), which also refreshes both after a
# CLI software swap.
info "Installing xcesp-ospatch..."
if [ -f "$INSTALL_DIR/scripts/xcesp-ospatch" ]; then
    install -d -o root -g root -m 0755 /usr/lib/xcesp /usr/lib/xcesp/keys \
        "$MAINSW_DIR/scripts" "$MAINSW_DIR/keys"
    install -o root -g root -m 0755 "$INSTALL_DIR/scripts/xcesp-ospatch" /usr/lib/xcesp/xcesp-ospatch
    install -o root -g root -m 0755 "$INSTALL_DIR/scripts/xcesp-ospatch" "$MAINSW_DIR/scripts/xcesp-ospatch"
    for k in "$INSTALL_DIR"/keys/*.pub; do
        [ -f "$k" ] || continue
        install -o root -g root -m 0644 "$k" /usr/lib/xcesp/keys/
        install -o root -g root -m 0644 "$k" "$MAINSW_DIR/keys/"
    done
    info "  /usr/lib/xcesp/xcesp-ospatch, /usr/lib/xcesp/keys (and $MAINSW_DIR/)"
else
    warn "xcesp-ospatch not in package — os-patch-install unavailable"
fi

# xcesp-fw-zone → /usr/lib/xcesp/ (NOT on PATH) and mainsw/scripts/, plus its
# sudoers rule (ikata-agents#44).  xcesp-activate creates the firewalld zone
# `xcesp` on every start; xcespproc binds the router default links it
# creates to it via `sudo -n`.  firewalld inactive: the helper does nothing.
info "Installing xcesp-fw-zone..."
src="$INSTALL_DIR/scripts/xcesp-fw-zone"
if [ -f "$src" ]; then
    install -d -o root -g root -m 0755 /usr/lib/xcesp "$MAINSW_DIR/scripts"
    install -o root -g root -m 0755 "$src" /usr/lib/xcesp/xcesp-fw-zone
    install -o root -g root -m 0755 "$src" "$MAINSW_DIR/scripts/xcesp-fw-zone"
    FW_ZONE_SUDOERS=/etc/sudoers.d/xcesp-firewalld
    cat > "$FW_ZONE_SUDOERS" <<SUDOERS
# Allow xcespproc to bind the router default links it creates to the
# firewalld zone xcesp, and to open GRE/ESP/IKE on the router default NICs
# (ikata-agents#44).  The helper validates the interface itself.
$XCESP_USER ALL=(root) NOPASSWD: /usr/lib/xcesp/xcesp-fw-zone add *, \\
                                  /usr/lib/xcesp/xcesp-fw-zone remove *, \\
                                  /usr/lib/xcesp/xcesp-fw-zone allow-tunnel *, \\
                                  /usr/lib/xcesp/xcesp-fw-zone deny-tunnel *
SUDOERS
    chmod 0440 "$FW_ZONE_SUDOERS"
    info "  /usr/lib/xcesp/xcesp-fw-zone (and $MAINSW_DIR/scripts/), $FW_ZONE_SUDOERS"
else
    warn "xcesp-fw-zone not in package — router default links stay in the firewalld default zone"
fi

# ---------------------------------------------------------------------------
# Capabilities (xcespproc needs namespace + network admin)
# ---------------------------------------------------------------------------
info "Setting file capabilities on xcespproc..."
XCESPPROC_CAPS="cap_net_admin,cap_sys_admin,cap_sys_module,cap_net_raw,cap_net_bind_service,cap_sys_time,cap_sys_nice=ep"
if command -v setcap > /dev/null 2>&1; then
    setcap "$XCESPPROC_CAPS" "$BINDIR/xcespproc"
    setcap "$XCESPPROC_CAPS" "$MAINSW_DIR/bin/xcespproc"
    info "  $XCESPPROC_CAPS set"
else
    warn "setcap not found — install libcap2-bin (Debian/Ubuntu) or libcap (RHEL/Fedora)"
    warn "Then run:  setcap $XCESPPROC_CAPS $BINDIR/xcespproc"
fi

# strongSwan / charon: setuid root, NO file capabilities.
#
# Ubuntu's strongSwan charon ships without libcap (verified:
# `ldd /usr/libexec/ipsec/charon | grep cap` is empty).  Its
# CAP_NET_BIND_SERVICE check inside capabilities_t::keep() falls through
# to a `geteuid()==0 ? TRUE : FALSE` fallback.  When xcespproc (running
# as xcesp) execs charon with file caps, the caps are granted but euid
# stays non-zero, so the check returns FALSE — socket-default refuses
# to register and logs "socket-default plugin requires CAP_NET_BIND_SERVICE
# capability".  IKE_SAs stay CONNECTING forever, no packets are sent.
#
# Fix: drop file caps and use setuid root.  charon then exec's as euid=0
# inside the per-ns mount/net namespace and socket-default binds 500/4500
# normally.  This matches the upstream Ubuntu strongswan systemd unit
# (which also runs charon as root).
#
# Earlier (<=0.1.71) we relied on file caps — replaced because of the
# libcap-less build above.  We explicitly strip any leftover file caps
# here so upgrades from 0.1.71 land in a clean state.
#
# Probe every candidate path — distros put charon under different prefixes.
for charon_bin in /usr/libexec/strongswan/charon \
                  /usr/lib/strongswan/charon \
                  /usr/libexec/ipsec/charon \
                  /usr/lib/ipsec/charon \
                  /usr/local/libexec/strongswan/charon; do
    [ -f "$charon_bin" ] || continue
    command -v setcap > /dev/null 2>&1 && setcap -r "$charon_bin" 2>/dev/null || true
    chmod u+s "$charon_bin"
    info "  setuid root applied to $charon_bin (file caps removed)"
done

# Ubuntu's strongswan-charon ships /etc/strongswan.d/charon/*.conf as
# mode 0600 root:root.  Our per-namespace charon runs as xcesp; an
# include that finds unreadable files is fatal on Ubuntu's strongSwan
# (charon dies before syslog opens).  These files contain only plugin
# enable/disable defaults — no secrets — so making them world-readable
# is safe.  Both Fedora and Debian/Ubuntu candidate paths handled.
for plugin_dir in /etc/strongswan/strongswan.d/charon \
                  /etc/strongswan.d/charon; do
    [ -d "$plugin_dir" ] || continue
    chmod a+rx "$plugin_dir" 2>/dev/null || true
    chmod a+r  "$plugin_dir"/*.conf 2>/dev/null || true
    info "  relaxed perms on $plugin_dir/*.conf for xcesp readability"
done

# ---------------------------------------------------------------------------
# FRR group integration — allow xcespproc to write to /etc/frr/<ns>/
# ---------------------------------------------------------------------------
# xcespproc creates per-namespace subdirectories under /etc/frr/ to store the
# daemons file and frr.conf for each router namespace.  /etc/frr is owned by
# frr:frr; adding xcesp to the frr group and making /etc/frr group-writable
# gives the minimum required access without granting broader privileges.
info "Checking FRR group integration..."
if getent group frr > /dev/null 2>&1; then
    if ! id -Gn "$XCESP_USER" 2>/dev/null | grep -qw frr; then
        usermod -aG frr "$XCESP_USER"
        info "  Added $XCESP_USER to frr group"
    else
        info "  $XCESP_USER is already in the frr group"
    fi
    # Ensure the frr group has write access to /etc/frr so xcespproc can
    # create per-namespace subdirectories at runtime.
    if [ -d /etc/frr ]; then
        chmod g+rwx /etc/frr
        info "  /etc/frr: group write enabled"
    fi

    # sudoers rule for frrinit.sh and vtysh.
    # frrinit.sh unconditionally checks EUID=0 and exits if not root.
    # xcespproc calls it via "sudo -n frrinit.sh start <ns>".
    # vtysh must also run as root to connect to FRR daemon VTY sockets.
    FRRINIT=""
    for candidate in /usr/libexec/frr/frrinit.sh /usr/lib/frr/frrinit.sh \
                     /usr/local/lib/frr/frrinit.sh; do
        [ -f "$candidate" ] && FRRINIT="$candidate" && break
    done
    VTYSH_BIN="$(command -v vtysh 2>/dev/null || true)"

    if [ -n "$FRRINIT" ] || [ -n "$VTYSH_BIN" ]; then
        FRR_SUDOERS=/etc/sudoers.d/xcesp-frr
        # Disable use_pty for xcesp: some systems set "Defaults use_pty" globally
        # which prevents sudo from working in service processes that have no TTY.
        echo "Defaults:$XCESP_USER !use_pty" > "$FRR_SUDOERS"
        [ -n "$FRRINIT" ] && \
            echo "$XCESP_USER ALL=(root) NOPASSWD: $FRRINIT *" >> "$FRR_SUDOERS" && \
            info "  sudoers: $XCESP_USER → $FRRINIT"
        [ -n "$VTYSH_BIN" ] && \
            echo "$XCESP_USER ALL=(root) NOPASSWD: $VTYSH_BIN *" >> "$FRR_SUDOERS" && \
            info "  sudoers: $XCESP_USER → $VTYSH_BIN"
        chmod 0440 "$FRR_SUDOERS"
        info "  $FRR_SUDOERS installed"

        # Ensure /etc/sudoers includes /etc/sudoers.d — some embedded systems
        # ship a sudoers without the @includedir line, making drop-in files invisible.
        if ! grep -qE '^[#@]includedir\s+/etc/sudoers\.d' /etc/sudoers; then
            echo "@includedir /etc/sudoers.d" >> /etc/sudoers
            info "  Added @includedir /etc/sudoers.d to /etc/sudoers"
        fi
    else
        info "  frrinit.sh not found — skipping FRR sudoers rule (install FRR first)"
    fi
    # frr-reload.py: xcespproc loads only the delta, so config removed by a
    # commit leaves the running FRR.  Without it, removals stay in FRR until
    # it restarts.  Fedora ships it with frr; Debian/Ubuntu in frr-pythontools.
    if [ ! -x /usr/libexec/frr/frr-reload.py ] && [ ! -x /usr/lib/frr/frr-reload.py ]; then
        warn "  frr-reload.py not found: config removed by a commit stays in FRR until it restarts"
        warn "    apt-get install frr-pythontools   (Debian/Ubuntu)"
    fi
else
    info "  frr group not found — FRR not installed, skipping"
fi

# ---------------------------------------------------------------------------
# sudoers rule — allow xcesp to create IPsec config directories via xcespproc
# ---------------------------------------------------------------------------
# xcespproc creates per-namespace subdirectories under /etc/swanctl/ (newer
# Fedora) or /etc/strongswan/swanctl/ (RHEL/older Fedora) to hold swanctl.conf
# and strongswan.conf for each router namespace.  These paths are under /etc/
# and not writable by the xcesp user; sudo -n mkdir -p is used at runtime.
info "Installing sudoers rule for IPsec config directory creation..."
SWAN_SUDOERS=/etc/sudoers.d/xcesp-swan
cat > "$SWAN_SUDOERS" <<'SUDOERS'
# Allow xcespproc to create and own per-namespace IPsec config directories.
# xcespproc calls "sudo -n mkdir -p <dir> && sudo -n chown $(id -u) <dir>"
# when setting up each router's namespace swanctl/strongswan conf dirs.
xcesp ALL=(root) NOPASSWD: /usr/bin/mkdir -p /etc/swanctl/*, \
                            /usr/bin/mkdir -p /etc/strongswan/swanctl/*, \
                            /usr/bin/mkdir -p /run/strongswan/*, \
                            /usr/bin/chown * /etc/swanctl/*, \
                            /usr/bin/chown * /etc/strongswan/swanctl/*, \
                            /usr/bin/chown * /run/strongswan/*
SUDOERS
chmod 0440 "$SWAN_SUDOERS"
info "  $SWAN_SUDOERS installed"

# /etc/swanctl owned by xcesp (ikata-agents#36).  xcespproc prefers
# /etc/swanctl over /etc/strongswan/swanctl and writes the host-namespace
# (router default) swanctl.conf at its top level, so the directory itself
# must be writable by xcesp — a root-owned distro dir (Fedora's
# /etc/strongswan/swanctl) makes writeSwanctlConf fail with EACCES.
# Non-fatal: IPsec on the host router is optional.  xcesp-activate
# re-applies this on every start.
if install -d -o "$XCESP_USER" -g "$XCESP_GROUP" -m 0755 /etc/swanctl 2>/dev/null; then
    info "  /etc/swanctl owned by $XCESP_USER"
else
    warn "Could not create /etc/swanctl owned by $XCESP_USER — IPsec on the host router (router default) will not get its swanctl.conf"
fi

# ---------------------------------------------------------------------------
# sudoers rule — allow xcesp to load kernel modules via xcespserver
# ---------------------------------------------------------------------------
info "Installing sudoers rule for kernel module loading..."
SUDOERS_FILE=/etc/sudoers.d/xcesp-modprobe
cat > "$SUDOERS_FILE" <<'SUDOERS'
# Allow the xcesp service account to load specific kernel modules.
# Required by xcespserver when 'mpls true', 'l2tp true', or 'vxlan true'
# is configured in xcespserver.conf under the server block.
xcesp ALL=(root) NOPASSWD: /usr/sbin/modprobe mpls_router, \
                            /usr/sbin/modprobe mpls_iptunnel, \
                            /usr/sbin/modprobe l2tp_core, \
                            /usr/sbin/modprobe l2tp_netlink, \
                            /usr/sbin/modprobe l2tp_ip, \
                            /usr/sbin/modprobe l2tp_eth, \
                            /usr/sbin/modprobe vxlan
SUDOERS
chmod 0440 "$SUDOERS_FILE"
info "  $SUDOERS_FILE installed"

# ---------------------------------------------------------------------------
# sudoers rule — allow xcesp to drive xcesp-l2tpv3d@ template units (0.5.0+)
# ---------------------------------------------------------------------------
# RtrL2tpv3dPObj in xcespproc calls `sudo -n systemctl enable/reload/disable
# xcesp-l2tpv3d@<router>.service` at commit time.  The pattern is scoped
# tightly to the template's instance form so this drop-in cannot be used
# to control unrelated units.
info "Installing sudoers rule for xcesp-l2tpv3d template unit control..."
L2TPV3D_SUDOERS=/etc/sudoers.d/xcesp-l2tpv3d
cat > "$L2TPV3D_SUDOERS" <<'SUDOERS'
# Allow xcespproc (RtrL2tpv3dPObj) to enable/disable/reload/restart
# per-router xcesp-l2tpv3d@<router>.service template instances.  Also
# permits the mkdir/chgrp/chmod calls used to lazily create
# /var/xcesp/cfg/l2tpv3d when xcespproc runs against a pre-existing
# install whose activate script hasn't been re-run yet, and the
# restorecon call inside RtrL2tpv3dPObj::writeTomlConf that keeps
# per-router TOMLs labelled etc_t on Fedora SELinux enforcing.
#
# 0.4.8: fixed `@*.service` wildcard (0.4.7 had `@.service` which
# fnmatch(3) treats as a literal dot — never matched actual router
# instances).  See also: /var/xcesp/venv/bin/xcesp-l2tpv3d and the
# venv python interpreter both labelled bin_t by activate.
xcesp ALL=(root) NOPASSWD: /usr/bin/systemctl enable --now xcesp-l2tpv3d@*.service, \
                            /usr/bin/systemctl disable --now xcesp-l2tpv3d@*.service, \
                            /usr/bin/systemctl reload  xcesp-l2tpv3d@*.service, \
                            /usr/bin/systemctl restart xcesp-l2tpv3d@*.service, \
                            /usr/bin/mkdir -p /var/xcesp/cfg/l2tpv3d, \
                            /usr/bin/chgrp xcesp /var/xcesp/cfg/l2tpv3d, \
                            /usr/bin/chmod 2775 /var/xcesp/cfg/l2tpv3d, \
                            /usr/sbin/restorecon -F /var/xcesp/cfg/l2tpv3d/*.toml
SUDOERS
chmod 0440 "$L2TPV3D_SUDOERS"
info "  $L2TPV3D_SUDOERS installed"

# ---------------------------------------------------------------------------
# Pre-load kernel modules
# ---------------------------------------------------------------------------
# We are root in install.sh, so do the modprobe here directly.  This sidesteps
# any sudoers / capability propagation issues — once loaded, the modules stay
# resident until reboot or rmmod.
#
# Missing modules are non-fatal: xcespserver only requires them if the
# corresponding feature is enabled in xcespserver.conf (mpls true / l2tp true
# / vxlan true).  We never call out to package managers because (a) the user
# may be on an isolated machine with no repository access, and (b) they may
# not need the feature at all — installing kernel-modules-extra unprompted
# is intrusive.
info "Pre-loading kernel modules (missing modules are reported but not fatal)..."
MODULES_NEEDED="mpls_router mpls_iptunnel l2tp_core l2tp_netlink l2tp_ip l2tp_eth vxlan"
MODULES_MISSING=""
for mod in $MODULES_NEEDED; do
    if modinfo "$mod" > /dev/null 2>&1; then
        if modprobe "$mod" 2>/dev/null; then
            info "  modprobe $mod: OK"
        else
            warn "  modprobe $mod: load failed"
        fi
    else
        MODULES_MISSING="$MODULES_MISSING $mod"
    fi
done
if [ -n "$MODULES_MISSING" ]; then
    warn ""
    warn "The following modules are not present on this kernel:"
    warn "    $MODULES_MISSING"
    warn ""
    warn "If you do not use the corresponding feature (MPLS / L2TP / VXLAN),"
    warn "this is harmless and you can ignore this warning."
    warn ""
    warn "If you DO need them and you are on Fedora / RHEL, install:"
    warn "    sudo dnf install kernel-modules-extra-\$(uname -r)"
    warn "and re-run this installer."
    warn ""
fi

# ---------------------------------------------------------------------------
# DSP libraries (x86_64): libopus, libspandsp, libspeexdsp are dlopen()ed by
# xcespproc for VTRUNK codecs / echo-cancel and tdmtest voice analysis.
# Installed from the distribution repositories when missing; best effort —
# an offline host keeps going and the summary below lists what is missing.
# XCESP_NO_PKG_INSTALL=1 skips the package manager.
# ---------------------------------------------------------------------------
_dsp_missing() {
    _m=""
    ldconfig -p 2>/dev/null | grep -q 'libopus\.so\.0'      || _m="$_m opus"
    ldconfig -p 2>/dev/null | grep -q 'libspeexdsp\.so\.1'  || _m="$_m speexdsp"
    ldconfig -p 2>/dev/null | grep -qE 'libspandsp\.so\.(2|3)' || _m="$_m spandsp"
    echo "$_m"
}
if [ "$(uname -m)" = "x86_64" ] && [ "${XCESP_NO_PKG_INSTALL:-0}" != "1" ]; then
    _dsp_need="$(_dsp_missing)"
    if [ -n "$_dsp_need" ]; then
        info "Installing DSP libraries:$_dsp_need"
        if command -v dnf >/dev/null 2>&1; then
            _pk=""
            for _l in $_dsp_need; do _pk="$_pk $_l"; done
            # shellcheck disable=SC2086
            timeout 300 dnf -y -q install $_pk >/dev/null 2>&1 \
                || warn "dnf could not install:$_pk (offline?)"
        elif command -v apt-get >/dev/null 2>&1; then
            _pk=""
            for _l in $_dsp_need; do
                case "$_l" in
                    opus)     _cands="libopus0" ;;
                    speexdsp) _cands="libspeexdsp1" ;;
                    spandsp)  _cands="libspandsp2t64 libspandsp2 libspandsp3" ;;
                esac
                for _c in $_cands; do
                    if apt-cache show "$_c" >/dev/null 2>&1; then _pk="$_pk $_c"; break; fi
                done
            done
            if [ -n "$_pk" ]; then
                # shellcheck disable=SC2086
                DEBIAN_FRONTEND=noninteractive timeout 300 apt-get install -y -q $_pk >/dev/null 2>&1 \
                    || warn "apt-get could not install:$_pk (offline? run apt-get update)"
            else
                warn "DSP library packages not found in the apt cache (run apt-get update)"
            fi
        else
            warn "no dnf / apt-get: install opus, spandsp, speexdsp by hand"
        fi
    fi
fi

# ---------------------------------------------------------------------------
# Configuration templates (non-destructive: existing files are never overwritten)
# ---------------------------------------------------------------------------
info "Installing configuration templates to $CFG_DIR ..."
for f in xcespserver.ini xcespproc.ini xcespwdog.ini xcespserver.conf; do
    src="$INSTALL_DIR/cfg/$f"
    dst="$CFG_DIR/$f"
    if [ ! -f "$dst" ]; then
        install -o "$XCESP_USER" -g "$XCESP_GROUP" -m 0640 "$src" "$dst"
        info "  Installed : $dst"
    else
        info "  Skipped (exists): $dst"
    fi
done

# ---------------------------------------------------------------------------
# Schema → mainsw/schema/  (then activated to /var/xcesp/schema/ below)
# ---------------------------------------------------------------------------
info "Installing schema to $MAINSW_DIR/schema ..."
cp -rT "$INSTALL_DIR/schema" "$MAINSW_DIR/schema"

# ---------------------------------------------------------------------------
# Managed-asset configs → mainsw/cfg/  (0.2.20+).
#
# Distinct from $CFG_DIR (= /var/xcesp/cfg) which holds operator-mutable
# files (xcespserver.ini, xcespserver.conf — never overwritten on
# upgrade).  $MAINSW_DIR/cfg/ holds files xcesp-activate reads as
# read-only templates and copies into the system on every service start
# — refreshed on every package install.
#
# Currently:
#   xcesp-snmpd.conf — system snmpd drop-in.  xcesp-activate installs it
#     to /etc/snmp/snmpd.conf.d/xcesp.conf when management/snmp is
#     enabled.
# ---------------------------------------------------------------------------
install -d -o root -g root -m 0755 "$MAINSW_DIR/cfg"
if [ -f "$INSTALL_DIR/cfg/xcesp-snmpd.conf" ]; then
    info "Installing xcesp-snmpd.conf to $MAINSW_DIR/cfg ..."
    install -o root -g root -m 0644 "$INSTALL_DIR/cfg/xcesp-snmpd.conf" \
        "$MAINSW_DIR/cfg/xcesp-snmpd.conf"
fi

# ---------------------------------------------------------------------------
# MIB files → mainsw/mib/  (0.2.19+).  Operator scp's these to their NMS
# host's MIB dir (typically /usr/share/snmp/mibs/) so snmpwalk -m XCESP-MIB
# can resolve OIDs to names.  Not used by xcespserver itself — the AgentX
# subagent registers under the numeric OID directly.
#
# 0.3.13 — also install our XCESP-MIB into the system MIB dir
# /usr/share/snmp/mibs/ so `snmpwalk` on this host resolves names without
# an operator scp.  Cross-distro path: present on both Fedora (net-snmp
# package) and Debian (snmp package).  Created if missing — covers
# installs where no snmp client is yet installed locally.
# ---------------------------------------------------------------------------
if [ -d "$INSTALL_DIR/yang" ]; then
    info "Installing YANG modules to $MAINSW_DIR/yang ..."
    install -d -o root -g root -m 0755 "$MAINSW_DIR/yang"
    cp -rT "$INSTALL_DIR/yang" "$MAINSW_DIR/yang"
fi

if [ -d "$INSTALL_DIR/mib" ]; then
    info "Installing MIB files to $MAINSW_DIR/mib ..."
    install -d -o root -g root -m 0755 "$MAINSW_DIR/mib"
    cp -rT "$INSTALL_DIR/mib" "$MAINSW_DIR/mib"

    # System-wide MIB dir so local snmpwalk can resolve XCESP-MIB::*
    # names.  Only our private MIB — we do NOT ship IETF standard MIBs
    # (licensing constraints; the Debian non-free path is the right
    # source for those).
    SYSTEM_MIB_DIR=/usr/share/snmp/mibs
    install -d -o root -g root -m 0755 "$SYSTEM_MIB_DIR"
    # 1.0.12: also IKATA-SNMP-MIB / IKATA-PRODUCTS-MIB (sysObjectID).
    for m in "$INSTALL_DIR/mib"/XCESP-MIB*.txt "$INSTALL_DIR/mib"/IKATA-*-MIB.txt; do
        [ -f "$m" ] || continue
        install -o root -g root -m 0644 "$m" "$SYSTEM_MIB_DIR/"
        info "  → $SYSTEM_MIB_DIR/$(basename "$m")"
    done
fi

# ---------------------------------------------------------------------------
# Python rules → mainsw/rules/  (then activated to /var/xcesp/rules/ below)
# ---------------------------------------------------------------------------
info "Installing Python rules to $MAINSW_DIR/rules ..."
cp -rT "$INSTALL_DIR/rules" "$MAINSW_DIR/rules"

# ---------------------------------------------------------------------------
# xcesppy source → mainsw/python/
# ---------------------------------------------------------------------------
info "Installing xcesppy source to $MAINSW_DIR/python ..."
cp -rT "$INSTALL_DIR/python" "$MAINSW_DIR/python"

# ---------------------------------------------------------------------------
# xcesp-l2tpv3d daemon source → mainsw/python-l2tpv3d/ (0.5.0+)
# ---------------------------------------------------------------------------
# Only present in packages built with the xcesp-l2tpv3d subproject
# available.  install.sh's venv block below runs `pip install` against
# this dir so the daemon entry point lands at $VENV_DIR/bin/xcesp-l2tpv3d.
# Pre-built Python wheels + bundled third-party wheels, web interface pages,
# and the wheel installer (0.5.122+).
if [ -d "$INSTALL_DIR/wheels" ]; then
    cp -rT "$INSTALL_DIR/wheels" "$MAINSW_DIR/wheels"
    chmod -R a+rX "$MAINSW_DIR/wheels"
fi
if [ -d "$INSTALL_DIR/web" ]; then
    cp -rT "$INSTALL_DIR/web" "$MAINSW_DIR/web"
    chmod -R a+rX "$MAINSW_DIR/web"
fi
if [ -f "$INSTALL_DIR/scripts/xcesp-pyinstall" ]; then
    install -d -o root -g root -m 0755 "$MAINSW_DIR/scripts" /usr/lib/xcesp
    install -o root -g root -m 0755 "$INSTALL_DIR/scripts/xcesp-pyinstall" "$MAINSW_DIR/scripts/xcesp-pyinstall"
    install -o root -g root -m 0755 "$INSTALL_DIR/scripts/xcesp-pyinstall" /usr/lib/xcesp/xcesp-pyinstall
fi

if [ -d "$INSTALL_DIR/python-l2tpv3d" ]; then
    info "Installing xcesp-l2tpv3d source to $MAINSW_DIR/python-l2tpv3d ..."
    cp -rT "$INSTALL_DIR/python-l2tpv3d" "$MAINSW_DIR/python-l2tpv3d"
fi

# ---------------------------------------------------------------------------
# Documentation → mainsw/doc/  (activated to /var/xcesp/doc/ below).
# Only present when the package was built with ../doc/site/ available; the
# doc-httpd server slot in xcespserver.ini gracefully no-ops if DOC_DIR is
# missing.
# ---------------------------------------------------------------------------
if [ -d "$INSTALL_DIR/doc" ]; then
    info "Installing documentation to $MAINSW_DIR/doc ..."
    mkdir -p "$MAINSW_DIR/doc"
    cp -rT "$INSTALL_DIR/doc" "$MAINSW_DIR/doc"
else
    info "  No documentation in this package (../doc/site was missing at build time)"
fi

# ---------------------------------------------------------------------------
# VERSION → mainsw/VERSION
# ---------------------------------------------------------------------------
if [ -f "$INSTALL_DIR/VERSION" ]; then
    cp "$INSTALL_DIR/VERSION" "$MAINSW_DIR/VERSION"
    info "  VERSION: $(head -1 "$MAINSW_DIR/VERSION")"
fi

# ---------------------------------------------------------------------------
# Activate mainsw → working locations (schema, rules, doc)
# ---------------------------------------------------------------------------
info "Activating mainsw to working locations..."
cp -rT "$MAINSW_DIR/schema" "$SCHEMA_DIR"
cp -rT "$MAINSW_DIR/rules"  "$RULES_DIR"
if [ -d "$MAINSW_DIR/doc" ]; then
    mkdir -p "$DOC_DIR"
    cp -rT "$MAINSW_DIR/doc" "$DOC_DIR"
fi

# ---------------------------------------------------------------------------
# Fix ownership and permissions
# ---------------------------------------------------------------------------
chown -R "$XCESP_USER:$XCESP_GROUP" \
    "$MAINSW_DIR" "$CFG_DIR" "$LOG_DIR" "$SCHEMA_DIR" "$RULES_DIR" \
    $( [ -d "$DOC_DIR" ] && printf '%s ' "$DOC_DIR" )
chmod 0750 "$CFG_DIR" "$LOG_DIR"
find "$SCHEMA_DIR" -type d -exec chmod 0755 {} \;
find "$SCHEMA_DIR" -type f -exec chmod 0644 {} \;
find "$RULES_DIR"  -type d  -exec chmod 0755 {} \;
find "$RULES_DIR"  -type f -name "*.py" -exec chmod 0755 {} \;
if [ -d "$DOC_DIR" ]; then
    find "$DOC_DIR" -type d -exec chmod 0755 {} \;
    find "$DOC_DIR" -type f -exec chmod 0644 {} \;
fi
find "$MAINSW_DIR" -type d -exec chmod 0755 {} \;
# Group-owned by xcesp with group-write so xcespserver can extract a new
# tarball into mainsw/ on swap and so `software-install` (which renames
# mainsw <-> backupsw) can rename without root.  Files inside stay
# root-owned 0644 / 0755 — the directory perms are what matter.
chown root:"$XCESP_GROUP" "$MAINSW_DIR"
chmod 2775 "$MAINSW_DIR"
chown root:"$XCESP_GROUP" "$BACKUPSW_DIR"
chmod 2775 "$BACKUPSW_DIR"
# /var/xcesp itself: xcesp group needs write here too, otherwise
# `software-install` cannot `rename mainsw -> mainsw_swap_tmp` etc.
# Setgid (mode 2775) ensures any new subdir created by xcespserver
# (e.g. extraction temps) inherits the xcesp group.
chown root:"$XCESP_GROUP" "$XCESP_BASE"
chmod 2775 "$XCESP_BASE"
chown "$XCESP_USER:$XCESP_GROUP" "$RUN_DIR"
chmod 0750 "$RUN_DIR"

# Persisted DHCP lease dirs.  The PObjs create per-namespace/device subdirs
# lazily; here we only need the top-level dirs to exist with the right
# ownership.  /var/lib survives reboot so client and server leases remain
# valid across xcesp restarts.
for d in $DHCP_LEASE_DIRS; do
    chown "$XCESP_USER:$XCESP_GROUP" "$d"
    chmod 0750 "$d"
done
chown root:"$XCESP_GROUP" "$VAR_LIB_DIR"
chmod 2775 "$VAR_LIB_DIR"

# ---------------------------------------------------------------------------
# Python environment — venv if available, direct install otherwise.
# xcesppy uses only stdlib (json, socket) so no third-party packages are
# needed; venv is just the cleaner isolation option when present.
# ---------------------------------------------------------------------------
info "Setting up Python environment..."
PYTHON_MODE="direct"

if python3 -c "import ensurepip" > /dev/null 2>&1; then
    PYTHON_MODE="venv"
else
    warn "python3-venv / ensurepip not available — xcesppy will be installed to $PYLIB_DIR instead"
fi

if [ "$PYTHON_MODE" = "venv" ]; then
    python3 -m venv "$VENV_DIR"
    # pip: xcesp-pyinstall (below) upgrades it from the shipped wheels/pip-*.whl,
    # offline (ikata-agents#102).  The index upgrade is for packages without one.
    ls "$MAINSW_DIR"/wheels/pip-*.whl >/dev/null 2>&1 \
    || "$VENV_DIR/bin/pip" install --quiet --timeout 10 --retries 1 --upgrade pip 2>/dev/null \
        || warn "  pip not upgraded (package index unreachable?) — using the venv's own pip"

    # 0.5.122+: packages ship as pre-built wheels (wheels/) so nothing is
    # built here (building needs setuptools from the package index).
    PYINSTALL="$MAINSW_DIR/scripts/xcesp-pyinstall"
    WHEELS="$MAINSW_DIR/wheels"
    if [ -x "$PYINSTALL" ] && [ -d "$WHEELS" ]; then
        info "  Installing xcesppy into virtual environment..."
        info "  $("$PYINSTALL" --local "$VENV_DIR" "$WHEELS" xcesppy)"
    elif [ -f "$MAINSW_DIR/python/pyproject.toml" ]; then
        info "  Installing xcesppy into virtual environment..."
        "$VENV_DIR/bin/pip" install --quiet "$MAINSW_DIR/python"
    fi

    if [ -f "$MAINSW_DIR/python/requirements.txt" ]; then
        info "  Installing additional Python requirements..."
        "$VENV_DIR/bin/pip" install --quiet -r "$MAINSW_DIR/python/requirements.txt"
    fi

    # 0.5.0+: xcesp-l2tpv3d daemon.  Optional (only present when the
    # subproject was available at package build time).
    if [ -x "$PYINSTALL" ] && ls "$WHEELS"/xcesp_l2tpv3d-*.whl > /dev/null 2>&1; then
        info "  Installing xcesp-l2tpv3d into virtual environment..."
        info "  $("$PYINSTALL" --local "$VENV_DIR" "$WHEELS" xcesp-l2tpv3d)"
    elif [ -f "$MAINSW_DIR/python-l2tpv3d/pyproject.toml" ]; then
        info "  Installing xcesp-l2tpv3d into virtual environment..."
        "$VENV_DIR/bin/pip" install --quiet "$MAINSW_DIR/python-l2tpv3d"
    fi

    # Web interface (optional; off until [WEB] ENABLED = true).  Its aiohttp
    # dependency comes from the package index, else from the bundled wheels.
    if [ -x "$PYINSTALL" ] && ls "$WHEELS"/xcespweb-*.whl > /dev/null 2>&1; then
        info "  Installing the web interface into virtual environment..."
        if web_msg=$("$PYINSTALL" "$VENV_DIR" "$WHEELS" xcespweb); then
            info "  $web_msg"
        else
            warn "  $web_msg — the web interface is not available on this host"
        fi
    fi

    chown -R "$XCESP_USER:$XCESP_GROUP" "$VENV_DIR"
    chmod -R o-rwx "$VENV_DIR"
    info "  Virtual environment ready: $VENV_DIR"
else
    # Copy xcesppy source to a fixed location outside the swap tree, then
    # register it via a .pth file in Python's site-packages so every user
    # and script on the system can 'import xcesppy' without setting PYTHONPATH.
    mkdir -p "$PYLIB_DIR"
    cp -rT "$MAINSW_DIR/python/xcesppy" "$PYLIB_DIR/xcesppy"
    chown -R root:root "$PYLIB_DIR"
    chmod -R a+rX "$PYLIB_DIR"

    SITE_PKG=$(python3 -c "import site; print(site.getsitepackages()[0])" 2>/dev/null || true)
    if [ -n "$SITE_PKG" ] && [ -d "$SITE_PKG" ]; then
        echo "$PYLIB_DIR" > "$SITE_PKG/xcesppy.pth"
        info "  xcesppy installed to $PYLIB_DIR"
        info "  Registered via $SITE_PKG/xcesppy.pth"
    else
        warn "Could not determine site-packages directory"
        warn "Add PYTHONPATH=$PYLIB_DIR to your environment to use xcesppy"
    fi
fi

# ---------------------------------------------------------------------------
# Management scripts → /usr/bin/  AND  $MAINSW_DIR/scripts/
# ---------------------------------------------------------------------------
# Two destinations: /usr/bin/ is what systemd invokes; mainsw/scripts/ ships
# with the package so a CLI upgrade (copy sw → backup-sw → software-install)
# can self-update /usr/bin/xcesp-activate from the new mainsw.  Without the
# mainsw copy, /usr/bin/xcesp-activate would stay frozen at install-time.
info "Installing management scripts..."
mkdir -p "$MAINSW_DIR/scripts"
install -o root -g root -m 0755 \
    "$INSTALL_DIR/scripts/xcesp-activate" "$BINDIR/xcesp-activate"
install -o root -g root -m 0755 \
    "$INSTALL_DIR/scripts/xcesp-activate" "$MAINSW_DIR/scripts/xcesp-activate"
install -o root -g root -m 0755 \
    "$INSTALL_DIR/scripts/xcesp-swap.sh"  "$BINDIR/xcesp-swap.sh"
install -o root -g root -m 0755 \
    "$INSTALL_DIR/scripts/xcesp-swap.sh"  "$MAINSW_DIR/scripts/xcesp-swap.sh"
# dhclient callback script — referenced by RtrDhcpClient via `-sf`.  Shipping
# our own avoids depending on distro-customized /sbin/dhclient-script (e.g.
# the "dnfv" ARM64 Ubuntu variant uses vtysh + arping and silently fails when
# those aren't installed, leaving dhclient bound but no address on the iface).
install -o root -g root -m 0755 \
    "$INSTALL_DIR/scripts/xcesp-dhclient-script" "$BINDIR/xcesp-dhclient-script"
install -o root -g root -m 0755 \
    "$INSTALL_DIR/scripts/xcesp-dhclient-script" "$MAINSW_DIR/scripts/xcesp-dhclient-script"

# 0.2.2: xcesp-login — login shell for management/aaa/user accounts.  Lives
# in /usr/lib/xcesp/ (off PATH) so it cannot be invoked as a user-typed
# command; sshd_config's ForceCommand and the user's account shell point at
# this absolute path.  Mirrored into mainsw/ so a CLI upgrade picks up
# changes (xcesp-activate self-refreshes /usr/lib/xcesp/ from mainsw).
mkdir -p /usr/lib/xcesp "$MAINSW_DIR/scripts"
install -o root -g root -m 0755 \
    "$INSTALL_DIR/scripts/xcesp-login" /usr/lib/xcesp/xcesp-login
install -o root -g root -m 0755 \
    "$INSTALL_DIR/scripts/xcesp-login" "$MAINSW_DIR/scripts/xcesp-login"

info "  $BINDIR/xcesp-activate         (and $MAINSW_DIR/scripts/)"
info "  $BINDIR/xcesp-swap.sh          (and $MAINSW_DIR/scripts/)"
info "  $BINDIR/xcesp-dhclient-script  (and $MAINSW_DIR/scripts/)"
info "  /usr/lib/xcesp/xcesp-login     (and $MAINSW_DIR/scripts/)"

# ---------------------------------------------------------------------------
# systemd service
# ---------------------------------------------------------------------------
info "Installing systemd service ..."
install -o root -g root -m 0644 \
    "$INSTALL_DIR/services/xcesp.service" \
    "$SYSTEMD_DIR/xcesp.service"
systemctl daemon-reload
systemctl enable xcesp.service
info "  xcesp.service installed and enabled"

# ---------------------------------------------------------------------------
# xcesp-l2tpv3d template unit + launcher wrapper (0.5.0+)
# ---------------------------------------------------------------------------
# Template unit + wrapper are optional: only present in packages built
# with the xcesp-l2tpv3d subproject.  Skip cleanly if absent so pre-0.5.0
# feature use is unaffected.
if [ -f "$INSTALL_DIR/services/xcesp-l2tpv3d@.service" ]; then
    info "Installing xcesp-l2tpv3d systemd template unit ..."
    install -o root -g root -m 0644 \
        "$INSTALL_DIR/services/xcesp-l2tpv3d@.service" \
        "$SYSTEMD_DIR/xcesp-l2tpv3d@.service"

    install -d -o root -g root -m 0755 /usr/lib/xcesp
    install -o root -g root -m 0755 \
        "$INSTALL_DIR/scripts/xcesp-l2tpv3d-launch" \
        /usr/lib/xcesp/xcesp-l2tpv3d-launch

    # Per-router TOML config dir.  xcespproc's RtrL2tpv3dPObj (writing
    # as the xcesp uid) rewrites <router>.toml on every commit; setgid
    # keeps inherited group ownership.
    install -d -o root -g "$XCESP_GROUP" -m 2775 /var/xcesp/cfg/l2tpv3d

    systemctl daemon-reload
    info "  xcesp-l2tpv3d@.service installed"
    info "  /usr/lib/xcesp/xcesp-l2tpv3d-launch installed"
    info "  /var/xcesp/cfg/l2tpv3d/ created"

    # Verify daemon binary landed in the venv (best-effort sanity check).
    if [ -x "$VENV_DIR/bin/xcesp-l2tpv3d" ]; then
        info "  Daemon entry point: $VENV_DIR/bin/xcesp-l2tpv3d"
    else
        warn "  Daemon binary NOT found at $VENV_DIR/bin/xcesp-l2tpv3d — pip install may have failed"
    fi

    # 0.4.8: SELinux fcontext rules for Fedora enforcing.  init_t (the
    # systemd context xcesp-l2tpv3d@ runs under) rejects execute on the
    # venv daemon binary and read on the config TOMLs unless we relabel
    # them from the default `var_t`.  Silently skipped on distros
    # without semanage or when SELinux is Disabled.  Idempotent: the
    # -l | grep guard avoids the noisy "rule already defined" error on
    # re-runs.  restorecon relabels files that already exist so we do
    # not have to wait for kernel type-transition on next write.
    if command -v semanage >/dev/null 2>&1 && \
       [ "$(getenforce 2>/dev/null)" != "Disabled" ]; then
        info "Applying SELinux fcontext rules for xcesp-l2tpv3d..."
        for pair in \
            "bin_t=$VENV_DIR/bin/xcesp-l2tpv3d" \
            "bin_t=$VENV_DIR/bin/python3(\.[0-9]+)?" \
            "etc_t=/var/xcesp/cfg/l2tpv3d(/.*)?"
        do
            setype="${pair%%=*}"
            pattern="${pair#*=}"
            if ! semanage fcontext -l 2>/dev/null | grep -qF "$pattern "; then
                if semanage fcontext -a -t "$setype" "$pattern" 2>/dev/null; then
                    info "  fcontext $setype $pattern"
                fi
            fi
        done
        restorecon -R "$VENV_DIR/bin" /var/xcesp/cfg/l2tpv3d 2>/dev/null || true
    fi
fi

# Restart the service if it is currently running so the upgraded binaries
# take effect immediately.  `try-restart` is a no-op when the service is
# stopped, so a fresh install does not get an unnecessary start.
if systemctl is-active --quiet xcesp.service; then
    systemctl restart xcesp.service
    info "  xcesp.service restarted (running new binaries)"
fi

# ---------------------------------------------------------------------------
# Schema installation verification
# ---------------------------------------------------------------------------
info "Verifying schema installation..."
SCHEMA_COUNT=$(find "$SCHEMA_DIR" -name "*.schema" 2>/dev/null | wc -l)
if [ "$SCHEMA_COUNT" -lt 10 ]; then
    warn "Schema directory looks incomplete: only $SCHEMA_COUNT .schema files found in $SCHEMA_DIR"
    warn "Expected at least 60. Re-run install.sh or check for cp errors above."
else
    info "  Schema files installed: $SCHEMA_COUNT (in $SCHEMA_DIR)"
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
echo ""
echo "====================================================================="
echo " XCESP installation complete"
echo "====================================================================="
echo "  Active version  : $(head -1 "$MAINSW_DIR/VERSION" 2>/dev/null)"
echo ""
echo "  Binaries        : $BINDIR/{xcespserver,xcespcli,xcespproc,xcespwdog}"
echo "  mainsw          : $MAINSW_DIR/"
echo "  backupsw        : $BACKUPSW_DIR/  (empty — ready for a second version)"
echo "  Configuration   : $CFG_DIR/"
echo "  Logs            : $LOG_DIR/"
echo "  Schema          : $SCHEMA_DIR/    ($SCHEMA_COUNT .schema files)"
echo "  Rules           : $RULES_DIR/     (synced from mainsw on each start)"
if [ "$PYTHON_MODE" = "venv" ]; then
    echo "  Python          : venv at $VENV_DIR/"
else
    echo "  Python          : direct install at $PYLIB_DIR/ (no venv)"
fi
echo "  Runtime dir     : $RUN_DIR/       (ctrl.sock lives here)"
echo ""
echo "Review $CFG_DIR/xcespwdog.ini before starting the service."
echo ""
echo "  Start   : systemctl start xcesp"
echo "  Status  : systemctl status xcesp"
echo "  Logs    : journalctl -u xcesp -f   or   tail -f $LOG_DIR/xcesp.log"
echo "  CLI     : xcespcli [--socket $RUN_DIR/ctrl.sock]"
echo ""
echo "---------------------------------------------------------------------"
echo " Operator access"
echo "---------------------------------------------------------------------"
echo "  xcespcli connects via Unix socket: $RUN_DIR/ctrl.sock"
echo "  The socket is accessible only to members of the '$XCESP_GROUP' group."
echo ""
echo "  To grant CLI access to an operator account:"
echo "    sudo usermod -aG $XCESP_GROUP <username>"
echo "  The user must log out and back in for the new group to take effect."
echo ""
echo "---------------------------------------------------------------------"
echo " Schema TAB/? completion"
echo "---------------------------------------------------------------------"
echo "  xcespcli loads its schema automatically from xcespserver (CLI_ACK)."
echo "  If TAB completion does not work, verify:"
echo "    ls $SCHEMA_DIR/on-rtr/*.schema | wc -l   # should be ~55"
echo "    xcespcli --schema-dir $SCHEMA_DIR         # check for 'schema load failed'"
echo ""
echo "---------------------------------------------------------------------"
echo " Optional: physical-layer (ethtool) support"
echo "---------------------------------------------------------------------"
echo "  If you plan to use 'phy-managed true' on device-type interfaces"
echo "  (to inspect/force speed-duplex-autoneg and read SFP+DDMI), install"
echo "  the ethtool utility on this host:"
echo "    apt install ethtool   (Debian/Ubuntu)"
echo "    dnf install ethtool   (Fedora/RHEL)"
echo "  Without it, 'show physical interface <name>' will report"
echo "  'ethtool not installed' and per-namespace phy-managed objects"
echo "  will surface an 'ethtool-missing' applyWarning."
echo ""
echo "---------------------------------------------------------------------"
echo " Optional: DHCP feature daemons"
echo "---------------------------------------------------------------------"
echo "  XCESP's DHCP support drives a small set of standard daemons inside"
echo "  the router's netns.  Install them only for the modes you intend to"
echo "  enable; each PObj logs a warning and is otherwise inert when its"
echo "  binary is missing."
echo "    Client / Relay (v4 + v6) :"
echo "      apt install isc-dhcp-client isc-dhcp-relay    (Debian/Ubuntu)"
echo "      dnf install dhcp-client dhcp-relay            (Fedora/RHEL)"
echo "    Server, IPv4 (re-uses dnsmasq from the DNS feature; no extra pkg)"
echo "    Server, IPv6 :"
echo "      apt install kea-dhcp6-server                  (Debian/Ubuntu)"
echo "      dnf install kea                               (Fedora/RHEL)"
echo "  Persisted lease files live under $VAR_LIB_DIR/dhcp{-client,4,6}/."
echo ""
echo "  Centralised AAA (TACACS+, 0.2.10+) is implemented by the bundled"
echo "  xcesp-tacacs-auth tool — no external pam_tacplus / libnss-tacplus"
echo "  packages required.  The only runtime dep is libcrypto (OpenSSL)"
echo "  which is already on every supported distro."
echo "  RADIUS-based authentication and the audit log are still pending;"
echo "  they materialise in 0.2.11."
echo ""
echo " Optional: SNMP AgentX (0.2.19+)"
echo "  XCESP can expose its state to SNMP NMS pollers as a subagent of"
echo "  the system snmpd.  Operator turns it on with:"
echo "    management snmp enabled true"
echo "  Requires the master snmpd to be installed; xcesp-activate writes"
echo "  /etc/snmp/snmpd.conf.d/xcesp.conf enabling AgentX when configured."
echo "    apt install snmpd snmp                              (Debian/Ubuntu)"
echo "    dnf install net-snmp net-snmp-utils                 (Fedora/RHEL)"
echo "  Then:  systemctl enable --now snmpd"
echo "  Pollers can walk the XCESP MIB at OID 1.3.6.1.4.1.43978.1.1 ..."
echo ""
echo " VTRUNK voice trunk + tdmtest codec analysis (x86_64, 0.5.114+)"
echo "  xc-service type vtrunk loads its DSP libraries at runtime (this"
echo "  installer installs them from the distribution repositories):"
echo "    libopus (codec opus), libspandsp (codec adpcm16/adpcm32),"
echo "    libspeexdsp (echo-cancel)."
echo "    apt install libopus0 libspandsp2 libspeexdsp1       (Debian/Ubuntu)"
echo "    dnf install opus spandsp speexdsp                   (Fedora/RHEL)"
echo "  Without them a vtrunk service using that codec / echo-cancel stays"
echo "  LLD with a '<lib> not found' reason."
_vt_missing=""
for _vt_lib in libopus.so.0 libspeexdsp.so.1; do
    ldconfig -p 2>/dev/null | grep -q "$_vt_lib" || _vt_missing="$_vt_missing $_vt_lib"
done
ldconfig -p 2>/dev/null | grep -qE 'libspandsp\.so\.(2|3)' || _vt_missing="$_vt_missing libspandsp.so.2/3"
if [ -n "$_vt_missing" ]; then
    echo "  NOTE: not installed on this host:$_vt_missing"
else
    echo "  All VTRUNK DSP libraries are present on this host."
fi
echo ""
echo "To install a second version and swap:"
echo "  1. Unpack a new package into $BACKUPSW_DIR/"
echo "  2. sudo xcesp-swap.sh"
echo "  3. systemctl restart xcesp"
echo "====================================================================="

#!/bin/bash
# xcesp-swarm-delegate — the part of xcesp-swarm that group xnms may run as
# root (XNMS-INTERFACE.md §3.1).  Installed by `xcesp-swarm install` as
# /usr/local/sbin/xcesp-swarm-delegate with the sudoers rule
#   %xnms ALL=(root) NOPASSWD: /usr/local/sbin/xcesp-swarm-delegate
#
# Usage: sudo xcesp-swarm-delegate <command> [args]
#   list                                     delegated swarms and their state
#   status <swarm> [--problems]
#   health <swarm>
#   show <swarm>
#   inventory <swarm> [--format csv|json|hosts]
#   reset <swarm> <dev> [--soft] [--seed <name>] [--timeout <sec>] [--json]
#                      <name> = a seed under /etc/xcesp-swarm/seeds/, not a path
#   restart <swarm> <dev>
#
# Only swarms listed in /etc/xcesp-swarm/delegate.conf (DELEGATE_SWARMS="a b",
# root-owned, not group/world writable) are accepted.  exec, shell, log,
# install, init, up, down, scale and destroy are never delegated: devices are
# privileged containers, so a shell in one is root on the host.
# Every argument is checked here; xcesp-swarm then runs with a clean
# environment.  Exit status: that of xcesp-swarm, or 2 for a refused call.
set -euo pipefail
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 022

SWARM_BIN=/usr/local/sbin/xcesp-swarm
ETC=/etc/xcesp-swarm
CONF=$ETC/delegate.conf

refuse() { echo "xcesp-swarm-delegate: $*" >&2; exit 2; }

[ "$(id -u)" = 0 ] || refuse "run it through sudo"
[ -x "$SWARM_BIN" ] || refuse "$SWARM_BIN not installed"

# DELEGATE_SWARMS from delegate.conf, read (not sourced) from a root-owned file.
[ -f "$CONF" ] || refuse "$CONF missing: nothing is delegated"
read -r own mode < <(stat -c '%u %a' "$CONF")
[ "$own" = 0 ] || refuse "$CONF is not owned by root"
(( (8#$mode & 8#022) == 0 )) || refuse "$CONF is group or world writable"
ALLOWED=$(sed -n 's/^[[:space:]]*DELEGATE_SWARMS[[:space:]]*=[[:space:]]*"\{0,1\}\([a-z0-9 ]*\)"\{0,1\}[[:space:]]*$/\1/p' "$CONF" | tail -1)
[ -n "${ALLOWED// /}" ] || refuse "DELEGATE_SWARMS is empty in $CONF: nothing is delegated"

swarm_ok() {
    local s="$1" a
    [[ "$s" =~ ^[a-z][a-z0-9]{0,11}$ ]] || refuse "bad swarm name '$s'"
    for a in $ALLOWED; do [ "$a" = "$s" ] && return 0; done
    refuse "swarm '$s' is not delegated ($CONF)"
}
dev_ok() {   # 7, 007, <swarm>-007
    [[ "$2" =~ ^[0-9]{1,3}$ || "$2" =~ ^$1-[0-9]{3}$ ]] || refuse "bad device '$2'"
}

run() { exec env -i PATH="$PATH" LANG=C.UTF-8 HOME=/root "$SWARM_BIN" "$@"; }

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
    list)
        [ $# = 0 ] || refuse "list takes no arguments"
        # Only the delegated swarms' rows (and the header).
        out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME=/root "$SWARM_BIN" list)
        awk -v allowed=" $ALLOWED " 'NR == 1 || index(allowed, " " $1 " ")' <<< "$out"
        ;;
    status)
        [ $# -ge 1 ] && [ $# -le 2 ] || refuse "usage: status <swarm> [--problems]"
        swarm_ok "$1"
        [ $# = 1 ] || [ "$2" = --problems ] || refuse "status: unknown option '$2'"
        run status "$@" ;;
    health|show)
        [ $# = 1 ] || refuse "usage: $cmd <swarm>"
        swarm_ok "$1"; run "$cmd" "$1" ;;
    inventory)
        swarm_ok "${1:-}"
        if [ $# = 1 ]; then run inventory "$1"; fi
        [ $# = 3 ] && [ "$2" = --format ] && [[ "$3" =~ ^(csv|json|hosts)$ ]] \
            || refuse "usage: inventory <swarm> [--format csv|json|hosts]"
        run inventory "$1" --format "$3" ;;
    restart)
        [ $# = 2 ] || refuse "usage: restart <swarm> <dev>"
        swarm_ok "$1"; dev_ok "$1" "$2"; run restart "$1" "$2" ;;
    reset)
        [ $# -ge 2 ] || refuse "usage: reset <swarm> <dev> [--soft] [--seed <name>] [--timeout <sec>] [--json]"
        swarm_ok "$1"; dev_ok "$1" "$2"
        args=(reset "$1" "$2"); shift 2
        while [ $# -gt 0 ]; do
            case "$1" in
                --soft|--json) args+=("$1"); shift ;;
                --seed)
                    [ $# -ge 2 ] && [[ "$2" =~ ^[a-z0-9][a-z0-9._-]{0,63}$ ]] && [[ "$2" != *..* ]] \
                        || refuse "reset: --seed needs a seed name"
                    [ -d "$ETC/seeds/$2" ] || refuse "reset: seed '$2' not found in $ETC/seeds"
                    args+=(--seed "$2"); shift 2 ;;
                --timeout)
                    [ $# -ge 2 ] && [[ "$2" =~ ^[0-9]{2,4}$ ]] && [ "$2" -le 3600 ] \
                        || refuse "reset: --timeout needs 10..3600"
                    args+=(--timeout "$2"); shift 2 ;;
                *) refuse "reset: option '$1' is not delegated" ;;
            esac
        done
        run "${args[@]}" ;;
    ""|help|-h|--help)
        sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//' ;;
    *)
        refuse "'$cmd' is not delegated (status, health, inventory, list, show, reset, restart)" ;;
esac

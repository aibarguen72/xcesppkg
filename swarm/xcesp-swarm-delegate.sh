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
#   secrets-key <swarm> [<dev>|all] [--json]   install the devices' secrets key
#                      (seed fleet.key, else the swarm's FLEET_KEY), state kept
#   scale <swarm> +<k>|-<k> [--expect <nodes>] [--timeout <sec>] [--json]
#                      add k devices after the highest one (fresh state, seed,
#                      wait until up) or remove the k highest (state deleted);
#                      only swarms in SCALE_SWARMS (XNMS-INTERFACE §3.3)
#   upgrade <swarm> --image xcesp:<tag> [--devices <list>|all]
#           [--expect-version <v>] [--timeout <sec>] [--keep-going] [--json]
#                      move devices to another loaded image, one at a time,
#                      state kept; only swarms in UPGRADE_SWARMS (§3.4)
#   images [--json]                          loaded xcesp:<tag> images (read only, §3.5)
#   image load <file> --sha256 <hex> [--json]  <file> below IMAGE_LOAD_ROOT (§3.5)
#   image remove <tag> [--json]                refused while a swarm or device uses it
#   license-id <swarm> [--json]              the swarm's licence key (§6.3)
#   license-id <swarm> --export [--json]     the identity, for xNMS's encrypted backup
#   license-id <swarm> --import <file> [--force] [--json]   <file> below LICENSE_ROOT
#   license-codes <swarm> --set <file> | --add <code> | --remove <code> | --list [--json]
#   license-enforce <swarm> true|false [--timeout <sec>] [--json]
#                      license-* only for DELEGATE_SWARMS (not sandboxes); files
#                      below LICENSE_ROOT, copied to $ETC/license-stage first
#   reset ... --license-from <file> | --license-clear   twin licence, <file> below LICENSE_ROOT
#   sandbox create sbx-<name> --nodes N --image xcesp:<tag> --seed-dir <dir>
#                  [--nets "<n1> <n2>.."] [--links "<a>:<if>-<b>:<if> .."]
#   sandbox up|down|destroy sbx-<name>
#   sandbox recreate sbx-<name> <dev>|all
#
# Only swarms listed in /etc/xcesp-swarm/delegate.conf (DELEGATE_SWARMS="a b",
# root-owned, not group/world writable) are accepted, plus sandbox swarms
# `sbx-<name>` when sandboxes are enabled (XNMS-INTERFACE §3.2) by these
# keys in the same file (read, never sourced):
#   SANDBOX_SEED_ROOT="/var/lib/xnms/sandboxes"  --seed-dir must be below it;
#                     empty = sandboxes disabled
#   SANDBOX_IDS="40-55"        swarm ids for sandboxes (mgmt subnets 10.<200+id>)
#   SANDBOX_MAX_NODES=20       devices per sandbox
#   SANDBOX_MAX_TOTAL=30       devices over all sandboxes
#   SANDBOX_FLEET_KEY="xnms1"  secrets key of every sandbox: /etc/xcesp-swarm/
#                     keys/<name>.key (XNMS-INTERFACE §6.5); empty = per-device keys
# and `scale` (XNMS-INTERFACE §3.3) by these:
#   SCALE_SWARMS="preprod twins"   swarms whose size may be changed; empty = none
#   SCALE_MAX_NODES=60         most devices a scaled swarm may have (required)
#   SCALE_MAX_STEP=1           most devices added or removed by one call (default 1;
#                     a step above 1 needs --expect)
#   SCALE_MIN_FREE_MB=2048     host memory that must stay available after adding
#                     (default 2048)
# and `upgrade` (XNMS-INTERFACE §3.4) by:
#   UPGRADE_SWARMS="preprod twins" swarms whose devices may change image; empty = none
# and `image load` / `image remove` (XNMS-INTERFACE §3.5) by:
#   IMAGE_LOAD_ROOT="/var/lib/xnms/images"  image tars must be below it; empty =
#                     image load/remove refused (`images` is always allowed)
#   The tar is copied into a root-owned staging dir ($ETC/image-stage) before its
#   SHA-256 is checked and it is loaded, so it cannot change in between.
# and the licence files (XNMS-INTERFACE §6.3, 4.11.0) by:
#   LICENSE_ROOT="/var/lib/xnms/licenses"  files for license-id --import,
#                     license-codes --set and reset --license-from must be below
#                     it (regular files, at most 64 KiB); empty = those refused
# Seed files are read as the calling user (sudo's SUDO_USER), never as
# root: only <dir>/default/{xcespserver.conf,ports} and
# <dir>/sbx-<name>-NNN/{xcespserver.conf,ports}, regular files (no
# symlinks, nothing resolving outside <dir>), at most 1 MiB each, copied
# into a root-owned staging dir (removed again when create is refused).  Sandboxes run with LICENSE_ENFORCE=false.
# exec, shell, log, install, an absolute scale and init/up/down/destroy of other swarms
# are never delegated: devices are privileged containers, so a shell in one
# is root on the host.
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
# KEY="value" from delegate.conf, only when the value matches $2 (else "").
conf_get() {
    local v
    v=$(sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\"\{0,1\}\([^\"]*\)\"\{0,1\}[[:space:]]*\$/\1/p" "$CONF" | tail -1)
    [[ "$v" =~ $2 ]] && echo "$v" || true
}
ALLOWED=$(conf_get DELEGATE_SWARMS '^[a-z0-9 ]*$')
SB_ROOT=$(conf_get SANDBOX_SEED_ROOT '^/[A-Za-z0-9._/-]+$')
SB_IDS=$(conf_get SANDBOX_IDS '^[0-9]{1,2}-[0-9]{1,2}$')
SB_MAX=$(conf_get SANDBOX_MAX_NODES '^[0-9]{1,3}$')
SB_TOTAL=$(conf_get SANDBOX_MAX_TOTAL '^[0-9]{1,4}$')
SB_KEY=$(conf_get SANDBOX_FLEET_KEY '^[a-z0-9][a-z0-9._-]{0,63}$')
SC_SWARMS=$(conf_get SCALE_SWARMS '^[a-z0-9 -]*$')
SC_MAX=$(conf_get SCALE_MAX_NODES '^[0-9]{1,3}$')
SC_STEP=$(conf_get SCALE_MAX_STEP '^[0-9]{1,3}$'); SC_STEP=${SC_STEP:-1}
SC_FREE=$(conf_get SCALE_MIN_FREE_MB '^[0-9]{1,7}$'); SC_FREE=${SC_FREE:-2048}
UP_SWARMS=$(conf_get UPGRADE_SWARMS '^[a-z0-9 -]*$')
IMG_ROOT=$(conf_get IMAGE_LOAD_ROOT '^/[A-Za-z0-9._/-]+$')
LIC_ROOT=$(conf_get LICENSE_ROOT '^/[A-Za-z0-9._/-]+$')
[ -n "${ALLOWED// /}" ] || [ -n "$SB_ROOT" ] || [ -n "${SC_SWARMS// /}" ] || [ -n "${UP_SWARMS// /}" ] || [ -n "$IMG_ROOT" ] \
    || refuse "DELEGATE_SWARMS, SANDBOX_SEED_ROOT, SCALE_SWARMS, UPGRADE_SWARMS and IMAGE_LOAD_ROOT are empty in $CONF: nothing is delegated"

is_sandbox() { [[ "$1" =~ ^sbx-[a-z0-9-]{1,20}$ ]] && [[ "$1" != *- ]]; }
swarm_ok() {
    local s="$1" a
    [[ "$s" =~ ^[a-z][a-z0-9-]{0,23}$ ]] || refuse "bad swarm name '$s'"
    for a in $ALLOWED; do [ "$a" = "$s" ] && return 0; done
    if [ -n "$SB_ROOT" ] && is_sandbox "$s"; then
        [ -f "$ETC/$s.conf" ] || refuse "sandbox '$s' does not exist"
        return 0
    fi
    refuse "swarm '$s' is not delegated ($CONF)"
}
dev_ok() {   # 7, 007, <swarm>-007
    [[ "$2" =~ ^[0-9]{1,3}$ || "$2" =~ ^$1-[0-9]{3}$ ]] || refuse "bad device '$2'"
}

# Scaling: only the swarms in SCALE_SWARMS (sandboxes are re-created instead).
scale_ok() {
    local s="$1" a
    [[ "$s" =~ ^[a-z][a-z0-9-]{0,23}$ ]] && [[ "$s" != *- ]] || refuse "bad swarm name '$s'"
    ! is_sandbox "$s" || refuse "scale: sandboxes are not scaled (sandbox destroy + create)"
    for a in $SC_SWARMS; do
        if [ "$a" = "$s" ]; then
            [ -f "$ETC/$s.conf" ] || refuse "swarm '$s' is not defined"
            return 0
        fi
    done
    refuse "scale: swarm '$s' is not in SCALE_SWARMS ($CONF)"
}

# Image changes: only the swarms in UPGRADE_SWARMS.
upgrade_ok() {
    local s="$1" a
    [[ "$s" =~ ^[a-z][a-z0-9-]{0,23}$ ]] && [[ "$s" != *- ]] || refuse "bad swarm name '$s'"
    for a in $UP_SWARMS; do
        if [ "$a" = "$s" ]; then
            [ -f "$ETC/$s.conf" ] || refuse "swarm '$s' is not defined"
            return 0
        fi
    done
    refuse "upgrade: swarm '$s' is not in UPGRADE_SWARMS ($CONF)"
}

# license-*: DELEGATE_SWARMS only (sandboxes are not licensed).
lic_swarm_ok() {
    local s="$1" a
    [[ "$s" =~ ^[a-z][a-z0-9-]{0,23}$ ]] || refuse "bad swarm name '$s'"
    ! is_sandbox "$s" || refuse "licensing: sandboxes are not licensed"
    for a in $ALLOWED; do [ "$a" = "$s" ] && return 0; done
    refuse "swarm '$s' is not delegated ($CONF)"
}
# A licence file below LICENSE_ROOT -> a root-owned copy (path on stdout).
lic_stage() {
    local file="$1" real root copy stage="$ETC/license-stage"
    [ -n "$LIC_ROOT" ] || refuse "licence files: LICENSE_ROOT is empty in $CONF"
    [[ "$file" =~ ^/[A-Za-z0-9._/-]+$ ]] || refuse "licence file must be an absolute path (A-Z a-z 0-9 . _ / -)"
    [ ! -L "$file" ] && [ -f "$file" ] || refuse "$file is not a regular file"
    real=$(realpath -e -- "$file") && root=$(realpath -e -- "$LIC_ROOT") \
        || refuse "$file or LICENSE_ROOT does not exist"
    [[ "$real" == "$root"/* ]] || refuse "$file is not below LICENSE_ROOT ($LIC_ROOT)"
    [ "$(stat -c %s -- "$real")" -le 65536 ] || refuse "$file is larger than 64 KiB"
    mkdir -p -m 0700 "$stage"; chown root:root "$stage"; chmod 0700 "$stage"
    copy=$(mktemp "$stage/lic-XXXXXX")
    cp -- "$real" "$copy" || { rm -f -- "$copy"; refuse "cannot copy $file"; }
    echo "$copy"
}

run()    { exec env -i PATH="$PATH" LANG=C.UTF-8 HOME=/root "$SWARM_BIN" "$@"; }
run_nx() { env -i PATH="$PATH" LANG=C.UTF-8 HOME=/root "$SWARM_BIN" "$@"; }

# ---------------------------------------------------------------- sandboxes
SB_STAGE=$ETC/sandbox-seeds
sb_enabled() {
    [ -n "$SB_ROOT" ] || refuse "sandboxes are disabled (SANDBOX_SEED_ROOT empty in $CONF)"
    [ -n "$SB_IDS" ] && [ -n "$SB_MAX" ] && [ -n "$SB_TOTAL" ] \
        || refuse "SANDBOX_IDS, SANDBOX_MAX_NODES and SANDBOX_MAX_TOTAL must be set in $CONF"
}
sb_name() { is_sandbox "${1:-}" || refuse "bad sandbox name '${1:-}' (sbx-[a-z0-9-]{1,20})"; }
sb_exists() { [ -f "$ETC/$1.conf" ] || refuse "sandbox '$1' does not exist"; }

# The user whose files are read: sudo's caller, never root.
sb_reader() {
    local u="${SUDO_USER:-}"
    [[ "$u" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] && [ "$u" != root ] && id -u "$u" >/dev/null 2>&1 \
        || refuse "sandbox create must run through sudo as the sandbox owner (SUDO_USER)"
    echo "$u"
}
# Copy seed file $2 (path below the seed dir $4) to $3, read as user $1;
# missing = skipped; a symlink, a file resolving outside the seed dir, not a
# regular file or > 1 MiB = refused.
sb_copy() {
    local u="$1" src="$2" dst="$3" base="$4" data rp
    runuser -u "$u" -- test -e "$src" 2>/dev/null || runuser -u "$u" -- test -L "$src" 2>/dev/null || return 0
    ! runuser -u "$u" -- test -L "$src" || refuse "seed: $src is a symlink (not allowed)"
    rp=$(runuser -u "$u" -- realpath -e -- "$src" 2>/dev/null) || refuse "seed: cannot resolve $src as $u"
    [[ "$rp" == "$base"/* ]] || refuse "seed: $src resolves outside the seed dir"
    runuser -u "$u" -- test -f "$src" || refuse "seed: $src is not a regular file"
    data=$(runuser -u "$u" -- head -c 1048577 -- "$src" | base64 -w0) || refuse "seed: cannot read $src as $u"
    [ "$(printf '%s' "$data" | base64 -d | wc -c)" -le 1048576 ] || refuse "seed: $src is larger than 1 MiB"
    install -d -m 0700 -o root -g root "$(dirname "$dst")"
    printf '%s' "$data" | base64 -d > "$dst"
    chmod 0600 "$dst"
}

sandbox_create() {
    local name="$1"; shift
    sb_name "$name"
    [ ! -e "$ETC/$name.conf" ] || refuse "sandbox '$name' already exists"
    local nodes="" image="" seed="" nets="" links=""
    while [ $# -gt 0 ]; do
        [ $# -ge 2 ] || refuse "sandbox create: $1 needs a value"
        case "$1" in
            --nodes)    nodes="$2" ;;
            --image)    image="$2" ;;
            --seed-dir) seed="$2" ;;
            --nets)     nets="$2" ;;
            --links)    links="$2" ;;
            *) refuse "sandbox create: option '$1' is not delegated" ;;
        esac
        shift 2
    done
    [[ "$nodes" =~ ^[0-9]{1,3}$ ]] && [ "$nodes" -ge 1 ] && [ "$nodes" -le "$SB_MAX" ] \
        || refuse "sandbox create: --nodes 1..$SB_MAX"
    local total=0 f n
    for f in "$ETC"/sbx-*.conf; do
        [ -f "$f" ] || continue
        n=$(sed -n 's/^NODES=\([0-9]\{1,3\}\).*/\1/p' "$f" | head -1)
        total=$(( total + ${n:-0} ))
    done
    [ $(( total + nodes )) -le "$SB_TOTAL" ] \
        || refuse "sandbox create: $total devices in sandboxes + $nodes > SANDBOX_MAX_TOTAL=$SB_TOTAL"
    [[ "$image" =~ ^(localhost/)?xcesp:[A-Za-z0-9._-]{1,64}$ ]] \
        || refuse "sandbox create: --image must be xcesp:<tag>"
    podman image exists "$image" 2>/dev/null || refuse "sandbox create: image $image is not loaded on this host"
    local t
    for t in $nets; do [[ "$t" =~ ^[a-z][a-z0-9]{0,7}$ ]] || refuse "sandbox create: bad network name '$t'"; done
    [[ "$nets" =~ ^[a-z0-9\ ]{0,80}$ ]] || refuse "sandbox create: bad --nets"
    for t in $links; do
        [[ "$t" =~ ^[0-9]{1,3}:[A-Za-z0-9_.]{1,15}-[0-9]{1,3}:[A-Za-z0-9_.]{1,15}$ ]] \
            || refuse "sandbox create: bad --links entry '$t'"
    done
    [[ "$links" =~ ^[A-Za-z0-9_.:\ -]{0,4000}$ ]] || refuse "sandbox create: bad --links"
    # The seed dir: below SANDBOX_SEED_ROOT (resolved), read as the caller.
    local u root real
    u=$(sb_reader)
    root=$(realpath -e -- "$SB_ROOT" 2>/dev/null) || refuse "SANDBOX_SEED_ROOT $SB_ROOT does not exist"
    [[ "$seed" =~ ^/[A-Za-z0-9._/-]+$ ]] || refuse "sandbox create: bad --seed-dir"
    real=$(runuser -u "$u" -- realpath -e -- "$seed" 2>/dev/null) || refuse "sandbox create: --seed-dir not found"
    [[ "$real" == "$root"/* ]] || refuse "sandbox create: --seed-dir must be below $SB_ROOT"
    # Free id in SANDBOX_IDS
    local lo="${SB_IDS%-*}" hi="${SB_IDS#*-}" id="" i used
    used=" $(sed -n 's/^SWARM_ID=\([0-9]\{1,2\}\).*/\1/p' "$ETC"/*.conf 2>/dev/null | tr '\n' ' ') "
    for ((i = 10#$lo; i <= 10#$hi && i <= 55; i++)); do
        [[ "$used" == *" $i "* ]] || { id=$i; break; }
    done
    [ -n "$id" ] || refuse "sandbox create: no free id in SANDBOX_IDS=$SB_IDS"
    # Stage the allowed seed files (root-owned copy, read as the caller).
    # Any refusal or failure from here on removes the staging dir again.
    local stage="$SB_STAGE/$name" d k
    rm -rf -- "$stage"
    install -d -m 0700 -o root -g root "$SB_STAGE" "$stage"
    SB_CLEANUP="$stage"
    trap '[ -n "${SB_CLEANUP:-}" ] && rm -rf -- "$SB_CLEANUP"' EXIT
    for d in default $(for ((k = 1; k <= nodes; k++)); do printf '%s-%03d ' "$name" "$k"; done); do
        sb_copy "$u" "$real/$d/xcespserver.conf" "$stage/$d/xcespserver.conf" "$real"
        sb_copy "$u" "$real/$d/ports" "$stage/$d/ports" "$real"
    done
    # The sandbox's secrets key comes from delegate.conf only, never from
    # the caller (a seed fleet.key is not among the staged files).
    local fk=()
    if [ -n "$SB_KEY" ]; then
        [[ "$SB_KEY" != *..* ]] && [ -f "$ETC/keys/$SB_KEY.key" ] && [ ! -L "$ETC/keys/$SB_KEY.key" ] \
            || refuse "SANDBOX_FLEET_KEY: $ETC/keys/$SB_KEY.key missing or not a regular file"
        fk=(--fleet-key "$SB_KEY")
    fi
    run_nx init "$name" --id "$id" --nodes "$nodes" --image "$image" --nets "$nets" \
        --links "$links" --seed-dir "$stage" --license-enforce false "${fk[@]}" || exit 1
    SB_CLEANUP=""; trap - EXIT
    # create = define + up, all or nothing: a failed up removes the whole
    # sandbox again (containers, networks, definition, staged seed).
    local rc=0
    run_nx up "$name" || rc=$?
    if [ "$rc" != 0 ]; then
        echo "xcesp-swarm-delegate: sandbox create: up failed (exit $rc), removing $name" >&2
        run_nx destroy "$name" --purge --yes >/dev/null 2>&1 || true
        rm -f -- "$ETC/$name.conf"; rm -rf -- "${SB_STAGE:?}/$name"
        exit "$rc"
    fi
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
    list)
        [ $# = 0 ] || refuse "list takes no arguments"
        # Only the delegated swarms' rows (and the header).
        out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME=/root "$SWARM_BIN" list)
        awk -v allowed=" $ALLOWED " -v sb="${SB_ROOT:+1}" \
            'NR == 1 || index(allowed, " " $1 " ") || (sb && $1 ~ /^sbx-/)' <<< "$out"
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
                --license-from)
                    [ $# -ge 2 ] || refuse "reset: --license-from needs a file"
                    ! is_sandbox "${args[1]}" || refuse "reset: sandboxes are not licensed"
                    licopy=$(lic_stage "$2"); args+=(--license-from "$licopy"); shift 2 ;;
                --license-clear) args+=(--license-clear); shift ;;
                *) refuse "reset: option '$1' is not delegated" ;;
            esac
        done
        if [ -n "${licopy:-}" ]; then
            rc=0; run_nx "${args[@]}" || rc=$?; rm -f -- "$licopy"; exit "$rc"
        fi
        run "${args[@]}" ;;
    license-id)
        [ $# -ge 1 ] || refuse "usage: license-id <swarm> [--export | --import <file> [--force]] [--json]"
        lic_swarm_ok "$1"; args=(license-id "$1"); shift; licopy=""
        while [ $# -gt 0 ]; do
            case "$1" in
                --json|--export|--force) args+=("$1"); shift ;;
                --import) [ $# -ge 2 ] || refuse "license-id: --import needs a file"
                          licopy=$(lic_stage "$2"); args+=(--import "$licopy"); shift 2 ;;
                *) refuse "license-id: option '$1' is not delegated" ;;
            esac
        done
        rc=0; run_nx "${args[@]}" || rc=$?; [ -z "$licopy" ] || rm -f -- "$licopy"; exit "$rc" ;;
    license-codes)
        [ $# -ge 2 ] || refuse "usage: license-codes <swarm> --set <file> | --add <code> | --remove <code> | --list [--json]"
        lic_swarm_ok "$1"; args=(license-codes "$1"); shift; licopy=""
        while [ $# -gt 0 ]; do
            case "$1" in
                --json|--list) args+=("$1"); shift ;;
                --add|--remove)
                    [ $# -ge 2 ] && [[ "$2" =~ ^[0-9A-Fa-f]{40}$ ]] || refuse "license-codes: $1 needs a code (40 hex digits)"
                    args+=("$1" "$2"); shift 2 ;;
                --set) [ $# -ge 2 ] || refuse "license-codes: --set needs a file"
                       licopy=$(lic_stage "$2"); args+=(--set "$licopy"); shift 2 ;;
                *) refuse "license-codes: option '$1' is not delegated" ;;
            esac
        done
        rc=0; run_nx "${args[@]}" || rc=$?; [ -z "$licopy" ] || rm -f -- "$licopy"; exit "$rc" ;;
    license-enforce)
        [ $# -ge 2 ] || refuse "usage: license-enforce <swarm> true|false [--timeout <sec>] [--json]"
        lic_swarm_ok "$1"
        [[ "$2" =~ ^(true|false)$ ]] || refuse "license-enforce: true or false"
        args=(license-enforce "$1" "$2"); shift 2
        while [ $# -gt 0 ]; do
            case "$1" in
                --json) args+=(--json); shift ;;
                --timeout)
                    [ $# -ge 2 ] && [[ "$2" =~ ^[0-9]{2,4}$ ]] && [ "$2" -ge 30 ] && [ "$2" -le 3600 ] \
                        || refuse "license-enforce: --timeout needs 30..3600"
                    args+=(--timeout "$2"); shift 2 ;;
                *) refuse "license-enforce: option '$1' is not delegated" ;;
            esac
        done
        run "${args[@]}" ;;
    secrets-key)
        [ $# -ge 1 ] && [ $# -le 3 ] || refuse "usage: secrets-key <swarm> [<dev>|all] [--json]"
        swarm_ok "$1"; args=(secrets-key "$1"); shift
        while [ $# -gt 0 ]; do
            case "$1" in
                --json) args+=(--json) ;;
                all) args+=(all) ;;
                *) dev_ok "${args[1]}" "$1"; args+=("$1") ;;
            esac
            shift
        done
        run "${args[@]}" ;;
    scale)
        [ $# -ge 2 ] || refuse "usage: scale <swarm> +<k>|-<k> [--expect <nodes>] [--timeout <sec>] [--json]"
        scale_ok "$1"
        [ -n "$SC_MAX" ] || refuse "scale: SCALE_MAX_NODES must be set in $CONF"
        [[ "$2" =~ ^[+-][0-9]{1,3}$ ]] || refuse "scale: the step must be +<k> or -<k> (no absolute count)"
        k=$(( 10#${2:1} ))
        [ "$k" -ge 1 ] && [ "$k" -le "$SC_STEP" ] || refuse "scale: step 1..$SC_STEP (SCALE_MAX_STEP)"
        args=(scale "$1" "$2" --max "$SC_MAX"); expect=""
        if [ "${2:0:1}" = + ]; then args+=(--fresh --wait --min-free "$SC_FREE"); else args+=(--purge); fi
        shift 2
        while [ $# -gt 0 ]; do
            case "$1" in
                --json) args+=(--json); shift ;;
                --expect)
                    [ $# -ge 2 ] && [[ "$2" =~ ^[0-9]{1,3}$ ]] || refuse "scale: --expect needs the device count"
                    expect="$2"; args+=(--expect "$2"); shift 2 ;;
                --timeout)
                    [ $# -ge 2 ] && [[ "$2" =~ ^[0-9]{2,4}$ ]] && [ "$2" -le 3600 ] \
                        || refuse "scale: --timeout needs 10..3600"
                    args+=(--timeout "$2"); shift 2 ;;
                *) refuse "scale: option '$1' is not delegated" ;;
            esac
        done
        [ "$k" = 1 ] || [ -n "$expect" ] || refuse "scale: a step above 1 needs --expect <nodes>"
        run "${args[@]}" ;;
    upgrade)
        [ $# -ge 1 ] || refuse "usage: upgrade <swarm> --image xcesp:<tag> [--devices <list>|all] [--expect-version <v>] [--timeout <sec>] [--keep-going] [--json]"
        upgrade_ok "$1"; sw="$1"; args=(upgrade "$1"); shift; img=""
        while [ $# -gt 0 ]; do
            case "$1" in
                --json|--keep-going) args+=("$1"); shift ;;
                --image)
                    [ $# -ge 2 ] && [[ "$2" =~ ^(localhost/)?xcesp:[A-Za-z0-9._-]{1,64}$ ]] \
                        || refuse "upgrade: --image needs xcesp:<tag>"
                    img="$2"; args+=(--image "$2"); shift 2 ;;
                --devices)
                    [ $# -ge 2 ] && { [ "$2" = all ] || [[ "$2" =~ ^([0-9]{1,3}(-[0-9]{1,3})?|$sw-[0-9]{3})([ ,]([0-9]{1,3}(-[0-9]{1,3})?|$sw-[0-9]{3}))*$ ]]; } \
                        || refuse "upgrade: --devices needs all or a list (1,5,7 / 3-6 / $sw-001)"
                    args+=(--devices "$2"); shift 2 ;;
                --expect-version)
                    [ $# -ge 2 ] && [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.]+)?$ ]] \
                        || refuse "upgrade: --expect-version needs X.Y.Z[-tag]"
                    args+=(--expect-version "$2"); shift 2 ;;
                --timeout)
                    [ $# -ge 2 ] && [[ "$2" =~ ^[0-9]{2,4}$ ]] && [ "$2" -ge 30 ] && [ "$2" -le 3600 ] \
                        || refuse "upgrade: --timeout needs 30..3600"
                    args+=(--timeout "$2"); shift 2 ;;
                *) refuse "upgrade: option '$1' is not delegated" ;;
            esac
        done
        [ -n "$img" ] || refuse "upgrade: --image is required"
        run "${args[@]}" ;;
    sandbox)
        sb_enabled
        sub="${1:-}"; [ $# -gt 0 ] && shift
        case "$sub" in
            create)
                [ $# -ge 1 ] || refuse "usage: sandbox create sbx-<name> --nodes N --image xcesp:<tag> --seed-dir <dir> [--nets ..] [--links ..]"
                sandbox_create "$@" ;;
            up|down)
                [ $# = 1 ] || refuse "usage: sandbox $sub sbx-<name>"
                sb_name "$1"; sb_exists "$1"; run "$sub" "$1" ;;
            recreate)
                [ $# = 2 ] || refuse "usage: sandbox recreate sbx-<name> <dev>|all"
                sb_name "$1"; sb_exists "$1"
                [ "$2" = all ] || dev_ok "$1" "$2"
                run recreate "$1" "$2" ;;
            destroy)
                [ $# = 1 ] || refuse "usage: sandbox destroy sbx-<name>"
                sb_name "$1"; sb_exists "$1"
                run_nx destroy "$1" --purge --yes
                rm -f -- "$ETC/$1.conf" "$ETC/$1.license-id" "$ETC/$1.license-codes"; rm -rf -- "${SB_STAGE:?}/$1"
                echo "sandbox $1 destroyed" ;;
            *) refuse "usage: sandbox create|up|down|recreate|destroy ..." ;;
        esac ;;
    images)
        [ $# = 0 ] || { [ $# = 1 ] && [ "$1" = --json ]; } || refuse "usage: images [--json]"
        run images "$@" ;;
    image)
        [ -n "$IMG_ROOT" ] || refuse "image load/remove: IMAGE_LOAD_ROOT is empty in $CONF"
        sub="${1:-}"; shift || true
        case "$sub" in
            load)
                file="" sum="" json=()
                while [ $# -gt 0 ]; do
                    case "$1" in
                        --sha256) [[ "${2:-}" =~ ^[0-9a-fA-F]{64}$ ]] || refuse "--sha256 needs 64 hex digits"
                                  sum="$2"; shift 2 ;;
                        --json)   json=(--json); shift ;;
                        -*)       refuse "image load: unknown option '$1'" ;;
                        *)        [ -z "$file" ] || refuse "image load: one file only"; file="$1"; shift ;;
                    esac
                done
                [ -n "$file" ] && [ -n "$sum" ] || refuse "usage: image load <file> --sha256 <hex> [--json]"
                [[ "$file" =~ ^/[A-Za-z0-9._/-]+$ ]] || refuse "image load: <file> must be an absolute path (A-Z a-z 0-9 . _ / -)"
                [ ! -L "$file" ] && [ -f "$file" ] || refuse "image load: $file is not a regular file"
                real=$(realpath -e -- "$file") && root=$(realpath -e -- "$IMG_ROOT") \
                    || refuse "image load: $file or IMAGE_LOAD_ROOT does not exist"
                [[ "$real" == "$root"/* ]] || refuse "image load: $file is not below IMAGE_LOAD_ROOT ($IMG_ROOT)"
                stage="$ETC/image-stage"
                mkdir -p -m 0700 "$stage"; chown root:root "$stage"; chmod 0700 "$stage"
                copy=$(mktemp "$stage/load-XXXXXX.tar")
                trap 'rm -f -- "$copy"' EXIT
                cp -- "$real" "$copy" || refuse "image load: cannot copy $file"
                rc=0; run_nx image load "$copy" --sha256 "$sum" "${json[@]}" || rc=$?
                exit "$rc" ;;
            remove)
                [ $# -ge 1 ] && [ $# -le 2 ] && [[ "$1" =~ ^[A-Za-z0-9._-]+$ ]] \
                    && { [ $# = 1 ] || [ "$2" = --json ]; } || refuse "usage: image remove <tag> [--json]"
                run image remove "$@" ;;
            *) refuse "usage: image load <file> --sha256 <hex> [--json] | image remove <tag> [--json]" ;;
        esac ;;
    ""|help|-h|--help)
        sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//' ;;
    *)
        refuse "'$cmd' is not delegated (status, health, inventory, list, show, reset, restart, secrets-key, scale, upgrade, images, image, license-id, license-codes, license-enforce, sandbox)" ;;
esac

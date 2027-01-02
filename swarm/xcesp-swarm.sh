#!/bin/bash
# xcesp-swarm — launch, monitor and stop swarms of XCESP containers (xNMS lab).
#
# A swarm is N XCESP instances (the generic xcesp:<version> image, see
# ../container) plus its own networks:
#   mgmt   management: bridge with fixed addresses, NAT to the host's uplink
#          (internet), reachable from the host (where xNMS runs) -> eth0
#   net1.. traffic: internal L2 bridges, no addresses from podman (the XCESP
#          configuration owns them), no host/internet access   -> eth1, eth2..
# Several swarms run side by side on one host, fully independent (own
# networks, subnets, MACs, state).  Each swarm is described by
# $XCESP_SWARM_ETC/<swarm>.conf (written by `init`).
#
# Usage: xcesp-swarm <command> [args]
#   init <swarm> --id <1-55> [options]   create the swarm definition
#       --nodes <N>              number of devices (default 1)
#       --image <image>          default: newest loaded xcesp:<version> (pinned)
#       --mgmt-subnet <cidr>     default: 10.<200+id>.0.0/16
#       --nets "<n1> <n2>.."     traffic networks (default "net1 net2", "" = none)
#       --links "<a>:<if>-<b>:<if> .."  point-to-point links, each on its own
#                                2-port bridge, e.g. "001:eth3-002:eth3"
#       --cpus <n> --memory <m>  per-device limits (podman --cpus / --memory)
#       --seed <name>            first-start config: $XCESP_SWARM_ETC/seeds/<name>/ (see README)
#       --seed-dir <dir>         same, from any directory
#       --license-enforce true|false  default false (xNMS test system)
#       --fleet-key <name>       secrets key of the swarm: $XCESP_SWARM_ETC/keys/<name>.key
#                                (first line = key, or PASS = lab key; XNMS-INTERFACE §6.5)
#       --force                  overwrite an existing definition
#   up <swarm> [--nodes N]       create networks, create/start devices 1..N
#   down <swarm>                 stop every device (containers + state kept)
#   scale <swarm> <N>|+<k>|-<k> [--expect <nodes>] [--max <nodes>] [--min-free <MiB>]
#         [--fresh] [--purge] [--wait] [--timeout <sec>] [--json]
#                                set the device count, or add / remove k devices
#                                at the end (XNMS-INTERFACE §3.3); removed devices'
#                                state is kept unless --purge
#   destroy <swarm> [--purge] [--yes]
#                                remove containers and networks; --purge also
#                                deletes the state directories
#   status <swarm> [--problems]  table: device, state, mgmt IP, CLI port, CPU, mem
#   monitor <swarm> [-i <sec>] [--all]
#                                live view; state changes logged to monitor.log
#   health <swarm>               exit 0 when every device is up and its CLI answers
#   inventory <swarm> [--format csv|json|hosts]   device list for xNMS
#   list                         defined swarms and their state
#   show <swarm>                 definition + derived addressing
#   preflight [<swarm>]          host checks (root, image, sysctls, memory)
#   restart <swarm> [<dev>]      restart one device or all
#   recreate <swarm> <dev>|all   re-create the container (state kept): applies
#                                changed networks, LINKS or ports files
#   upgrade <swarm> --image <img> [--devices <list>|all] [--expect-version <v>]
#           [--timeout <sec>] [--keep-going] [--json]
#                                move devices to another image, one at a time,
#                                state kept (XNMS-INTERFACE §3.4); <list> =
#                                "1,5,7", "3-6", "001 002"; all devices = the
#                                image becomes the swarm's IMAGE
#   images [--json]              loaded xcesp:<tag> images: XCESP version, id, size,
#                                created, which swarms/devices use them (§3.5)
#   image load <file> --sha256 <hex> [--json]
#                                load an xcesp:<tag> image tar only when its SHA-256
#                                matches; refuses any other image name (§3.5)
#   image remove <tag> [--json]  remove xcesp:<tag>; refused while a swarm or a
#                                device uses it (§3.5)
#   reset <swarm> <dev> [--soft] [--seed <name>] [--timeout <sec>] [--json]
#                                back to the seed: stop, wipe cfg + config state,
#                                seed, start, wait until up (XNMS-INTERFACE §3);
#                                --soft: replace the running config in place
#                                (xcespcli --replace-config), no restart;
#                                --license-from <file>: twin licence (the field
#                                node's {"key":..,"codes":[..]}), --license-clear
#   cli <swarm> <dev> [args]     xcespcli on a device (<dev> = 7, 007 or lab-007)
#   shell <swarm> <dev>          shell on a device
#   log <swarm> <dev> [-f]       device log (entrypoint + xcespwdog)
#   exec <swarm> <dev>|all -- <cmd...>   run a command on one/all devices
#   secrets-key <swarm> [<dev>|all] [--json]
#                                install the device's key (seed fleet.key, else the
#                                swarm's FLEET_KEY) on running devices, state kept
#   license-id <swarm> [--json]  the swarm's licence key (12 hex, same on every
#                                device; XNMS-INTERFACE §6.3); --export prints the
#                                identity for a backup, --import <file> [--force]
#                                puts it back (new / restored host)
#   license-codes <swarm> --set <file> | --add <code> | --remove <code> | --list [--json]
#                                swarm-wide licence codes, on every device and on
#                                new / reset devices; no restart
#   license-enforce <swarm> true|false [--timeout <sec>] [--json]
#                                set LICENSE_ENFORCE, restart the devices one at a
#                                time (state kept); --json: §3.4 progress lines
#   install                      install to /usr/local/sbin + systemd unit
#                                xcesp-swarm@<swarm>.service (up/down at boot),
#                                xcesp-swarm-delegate + sudoers for group xnms
#
# Run as root: devices are privileged containers (namespaces, MPLS, L2TP, raw
# sockets) and the host reaches the mgmt bridge directly only with rootful
# podman.  Environment: XCESP_SWARM_ETC (default /etc/xcesp-swarm),
# XCESP_SWARM_HOME (default /var/lib/xcesp-swarm), XCESP_SWARM_ENGINE (podman).
set -euo pipefail

ENGINE="${XCESP_SWARM_ENGINE:-$(command -v podman || true)}"
if [ "$(id -u)" = 0 ]; then
    ETC_DEF=/etc/xcesp-swarm; HOME_DEF=/var/lib/xcesp-swarm; ROOT=1
else
    ETC_DEF="$HOME/.config/xcesp-swarm"; HOME_DEF="$HOME/xcesp-swarm"; ROOT=0
fi
ETC="${XCESP_SWARM_ETC:-$ETC_DEF}"
SHOME="${XCESP_SWARM_HOME:-$HOME_DEF}"
SELF="$(readlink -f "$0")"
CLI_PORT=9900

die()  { echo "xcesp-swarm: $*" >&2; exit 1; }
warn() { echo "xcesp-swarm: warning: $*" >&2; }
need_engine() { [ -n "$ENGINE" ] || die "podman is required"; }
ts() { date '+%F %T'; }

# ---------------------------------------------------------------- addressing
ip2int() { local IFS=.; set -- $1; echo $(( ($1<<24) | ($2<<16) | ($3<<8) | $4 )); }
int2ip() { local n=$1; echo "$((n>>24&255)).$((n>>16&255)).$((n>>8&255)).$((n&255))"; }

# Definition -> globals.  Defaults first, then the file, then derived values.
load_conf() {
    SWARM="${1:-}"
    [ -n "$SWARM" ] || die "swarm name required"
    check_name "$SWARM"
    local f="$ETC/$SWARM.conf"
    [ -f "$f" ] || die "swarm '$SWARM' not defined ($f; use: xcesp-swarm init $SWARM --id <n>)"
    SWARM_ID=""; NODES=1; IMAGE=""; MGMT_SUBNET=""; MGMT_GATEWAY=""; HOST_OFFSET=10
    TRAFFIC_NETS="net1 net2"; CPUS=""; MEMORY=""; PARALLEL=8; SEED_DIR=""; STATE_DIR=""
    SEED=""; LICENSE_ENFORCE=false; LINKS=""; FLEET_KEY=""
    # shellcheck disable=SC1090
    . "$f"
    [[ "$SWARM_ID" =~ ^[0-9]+$ ]] && [ "$SWARM_ID" -ge 1 ] && [ "$SWARM_ID" -le 55 ] \
        || die "$f: SWARM_ID must be 1..55"
    [[ "$NODES" =~ ^[0-9]+$ ]] || die "$f: NODES must be a number"
    [ "$NODES" -le 999 ] || die "$f: NODES must be <= 999"
    MGMT_SUBNET="${MGMT_SUBNET:-10.$((200 + SWARM_ID)).0.0/16}"   # id <= 55: 10.201 .. 10.255
    STATE_DIR="${STATE_DIR:-$SHOME/$SWARM}"
    # A named seed lives in $ETC/seeds/<name>/ (contract §3.1); SEED_DIR is
    # the older form (any path).  SEED wins when both are set.
    if [ -n "$SEED" ]; then
        [[ "$SEED" =~ ^[a-z0-9][a-z0-9._-]*$ ]] || die "$f: bad SEED name '$SEED'"
        SEED_DIR="$ETC/seeds/$SEED"
        [ -d "$SEED_DIR" ] || die "$f: seed '$SEED' not found ($SEED_DIR)"
    fi
    case "$LICENSE_ENFORCE" in true|false) ;; *) die "$f: LICENSE_ENFORCE must be true or false" ;; esac
    # 4.3: the swarm's secrets key, $ETC/keys/<name>.key (checked when used).
    KEY_FILE=""
    if [ -n "$FLEET_KEY" ]; then
        [[ "$FLEET_KEY" =~ ^[a-z0-9][a-z0-9._-]{0,63}$ ]] && [[ "$FLEET_KEY" != *..* ]] \
            || die "$f: bad FLEET_KEY name '$FLEET_KEY'"
        KEY_FILE="$ETC/keys/$FLEET_KEY.key"
    fi
    [ -n "$IMAGE" ] || die "$f: IMAGE is empty"
    local base="${MGMT_SUBNET%/*}" len="${MGMT_SUBNET#*/}"
    [[ "$len" =~ ^[0-9]+$ ]] && [ "$len" -ge 8 ] && [ "$len" -le 30 ] || die "$f: bad MGMT_SUBNET $MGMT_SUBNET"
    NET_SIZE=$(( 1 << (32 - len) ))
    NET_INT=$(( $(ip2int "$base") & ~(NET_SIZE - 1) & 0xffffffff ))
    MGMT_GATEWAY="${MGMT_GATEWAY:-$(int2ip $((NET_INT + 1)))}"
    MGMT_PREFIX="$len"
    MAX_NODES=$(( NET_SIZE - 2 - HOST_OFFSET ))
    [ "$NODES" -le "$MAX_NODES" ] || die "$MGMT_SUBNET holds at most $MAX_NODES devices (NODES=$NODES)"
    NET_MGMT="xsw-$SWARM-mgmt"
    read -r -a TNETS <<< "$TRAFFIC_NETS"
    local t
    for t in "${TNETS[@]}"; do
        [[ "$t" =~ ^l[0-9]{3}$ ]] && die "$f: traffic network name '$t' is reserved for links"
    done
    # LINKS="001:eth3-002:eth3 ..." -> link n: LK_DA[n]:LK_IA[n] - LK_DB[n]:LK_IB[n]
    LK_DA=(); LK_IA=(); LK_DB=(); LK_IB=(); NLINKS=0
    local l re='^([0-9]{1,3}):([A-Za-z0-9_.]{1,15})-([0-9]{1,3}):([A-Za-z0-9_.]{1,15})$'
    for l in $LINKS; do
        [[ "$l" =~ $re ]] || die "$f: bad LINKS entry '$l' (<dev>:<if>-<dev>:<if>, e.g. 001:eth3-002:eth3)"
        NLINKS=$((NLINKS + 1))
        LK_DA[$NLINKS]=$((10#${BASH_REMATCH[1]})); LK_IA[$NLINKS]="${BASH_REMATCH[2]}"
        LK_DB[$NLINKS]=$((10#${BASH_REMATCH[3]})); LK_IB[$NLINKS]="${BASH_REMATCH[4]}"
        [ "${LK_DA[$NLINKS]}" -ge 1 ] && [ "${LK_DB[$NLINKS]}" -ge 1 ] || die "$f: LINKS '$l': devices start at 001"
        [ "${LK_DA[$NLINKS]}:${LK_IA[$NLINKS]}" != "${LK_DB[$NLINKS]}:${LK_IB[$NLINKS]}" ] \
            || die "$f: LINKS '$l': both ends are the same interface"
    done
}

check_name() {
    [[ "$1" =~ ^[a-z][a-z0-9-]{0,23}$ ]] && [[ "$1" != *- ]] \
        || die "bad swarm name '$1' (a-z, 0-9, '-', starts with a letter, max 24)"
    [ "$1" != delegate ] || die "swarm name 'delegate' is reserved ($ETC/delegate.conf)"
}
# Swarm definitions in $ETC: every *.conf except delegate.conf.
swarm_confs() {
    local f
    for f in "$ETC"/*.conf; do
        [ -e "$f" ] && [ "${f##*/}" != delegate.conf ] && echo "$f"
    done
    return 0
}

nn()      { printf '%03d' "$1"; }
cname()   { echo "xsw-$SWARM-$(nn "$1")"; }
hname()   { echo "$SWARM-$(nn "$1")"; }
node_ip() { int2ip $(( NET_INT + HOST_OFFSET + $1 )); }
# Locally administered, unique per (swarm, network, device): 02:58:<id>:<net>:<dev>
node_mac() { printf '02:58:%02x:%02x:%02x:%02x' "$SWARM_ID" "$2" $(( $1 >> 8 )) $(( $1 & 255 )); }
tnet()    { echo "xsw-$SWARM-$1"; }
lname()   { printf 'l%03d' "$1"; }                 # link n -> l001
lnet()    { echo "xsw-$SWARM-$(lname "$1")"; }

# Linux interface name: 1-15 of A-Z a-z 0-9 _ . -, no '/', not eth0 (mgmt) / lo.
valid_ifname() {
    [[ "$1" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,14}$ ]] && [ "$1" != eth0 ] && [ "$1" != lo ]
}
# The ports file of device $1 (contract §4): <seed>/<host>/ports, else
# <seed>/default/ports, else "".
ports_file() {
    [ -n "$SEED_DIR" ] || return 0
    if [ -f "$SEED_DIR/$(hname "$1")/ports" ]; then echo "$SEED_DIR/$(hname "$1")/ports"
    elif [ -f "$SEED_DIR/default/ports" ]; then echo "$SEED_DIR/default/ports"; fi
}
# Traffic interfaces of device $1, one line each:
#   <network> <podman-network> <linux-name> <mac>
# <network> is a TRAFFIC_NETS name or a link name (l001).  Default names:
# eth1..ethN for the traffic networks (in order), the LINKS name for a link
# end.  A ports line "<network-or-link-or-default-name> <linux-name>"
# renames one.  MACs: 02:58:<id>:<k>:<dev> for traffic net k, <k> = 0x80+j
# for the device's j-th link end.  Dies (in the caller's subshell: use
# `rows=$(device_ifaces i) || exit 1`) on a bad ports file.
device_ifaces() {
    local i="$1" k=1 t j=0 n m hit r a b c d key name rest pf
    local -a rows=()
    for t in "${TNETS[@]}"; do
        rows+=("$t $(tnet "$t") eth$k $(node_mac "$i" "$k")"); k=$((k + 1))
    done
    for ((n = 1; n <= NLINKS; n++)); do
        if [ "${LK_DA[$n]}" = "$i" ]; then
            j=$((j + 1)); rows+=("$(lname "$n") $(lnet "$n") ${LK_IA[$n]} $(node_mac "$i" $((128 + j)))")
        fi
        if [ "${LK_DB[$n]}" = "$i" ]; then
            j=$((j + 1)); rows+=("$(lname "$n") $(lnet "$n") ${LK_IB[$n]} $(node_mac "$i" $((128 + j)))")
        fi
    done
    [ "$j" -le 127 ] || die "$(hname "$i"): more than 127 link ends"
    pf=$(ports_file "$i")
    if [ -n "$pf" ]; then
        while read -r key name rest || [ -n "${key:-}" ]; do
            [ -z "${key:-}" ] && continue
            [[ "$key" == \#* ]] && continue
            [ -n "${name:-}" ] && [ -z "${rest:-}" ] \
                || die "$pf: '$key ${name:-} ${rest:-}': one '<network-or-link> <linux-name>' per line"
            valid_ifname "$name" || die "$pf: bad interface name '$name' (1-15 of A-Z a-z 0-9 _ . -, not eth0 or lo)"
            hit=0
            for m in "${!rows[@]}"; do
                read -r a b c d <<< "${rows[$m]}"
                if [ "$a" = "$key" ] || [ "$c" = "$key" ]; then hit=$((hit + 1)); r=$m; fi
            done
            [ "$hit" = 1 ] || die "$pf: '$key' matches $hit interfaces of $(hname "$i") (a network, link or default interface name)"
            read -r a b c d <<< "${rows[$r]}"; rows[$r]="$a $b $name $d"
        done < "$pf"
    fi
    [ "${#rows[@]}" -gt 0 ] || return 0
    for m in "${rows[@]}"; do
        read -r a b c d <<< "$m"
        valid_ifname "$c" || die "$(hname "$i"): bad interface name '$c'"
    done
    d=$(printf '%s\n' "${rows[@]}" | awk '{print $3}' | sort | uniq -d | tr '\n' ' ')
    [ -z "$d" ] || die "$(hname "$i"): interface name used twice: $d"
    printf '%s\n' "${rows[@]}"
}

# "7", "007", "lab-007", "xsw-lab-007" -> 7
node_arg() {
    local a="${1:-}" n
    [ -n "$a" ] || die "device required"
    n="${a##*-}"
    [[ "$n" =~ ^[0-9]+$ ]] || die "bad device '$a'"
    n=$((10#$n))
    [ "$n" -ge 1 ] || die "bad device '$a'"
    echo "$n"
}

ctr_exists() { "$ENGINE" container exists "$1" 2>/dev/null; }

# podman run/start/restart with stdio detached from the caller: the
# container's conmon outlives us and inherits stdin/stderr (and fds 8/9, the
# scale/upgrade and reset locks) unless they are closed or redirected here.
# With a captured pipe (ssh, xNMS) an inherited stderr kept the caller
# waiting for EOF after the result (xNMS phase 18).  podman's messages go to
# a temporary file and are printed only when it fails.
engine_detached() {
    local err rc
    err=$(mktemp "${TMPDIR:-/tmp}/xcesp-swarm.XXXXXX") || return 1
    "$ENGINE" "$@" </dev/null >/dev/null 2>"$err" 8>&- 9>&-
    rc=$?
    [ "$rc" = 0 ] || cat "$err" >&2
    rm -f "$err"
    return "$rc"
}

# Devices that exist as containers (numbers), sorted.
existing_nodes() {
    "$ENGINE" ps -a --filter "label=xcesp.swarm=$SWARM" --format '{{.Names}}' 2>/dev/null \
        | sed -n "s/^xsw-$SWARM-0*\([0-9][0-9]*\)\$/\1/p" | sort -n
}

latest_image() {
    "$ENGINE" images --format '{{.Repository}}:{{.Tag}}' 2>/dev/null \
        | grep -E '(^|/)xcesp:[0-9]' | sed 's|^localhost/||' | sort -t: -k2 -V | tail -1
}

# Run "$@ <i>" for each device number on stdin, PARALLEL at a time.
# Prints failures; returns 1 if any failed.
for_nodes_parallel() {
    local tmp i rc=0 f
    tmp=$(mktemp -d)
    while read -r i; do
        ( if "$@" "$i" >"$tmp/$i.out" 2>&1 </dev/null; then :; else touch "$tmp/$i.fail"; fi ) &
        while [ "$(jobs -rp | wc -l)" -ge "$PARALLEL" ]; do wait -n 2>/dev/null || true; done
    done
    wait
    for f in "$tmp"/*.fail; do
        [ -e "$f" ] || continue
        i=$(basename "$f" .fail); rc=1
        echo "  $(hname "$i"): FAILED: $(tail -3 "$tmp/$i.out" | tr '\n' ' ')" >&2
    done
    rm -rf "$tmp"
    return $rc
}

# ------------------------------------------------------------------ networks
ensure_networks() {
    if "$ENGINE" network exists "$NET_MGMT" 2>/dev/null; then
        local sub
        sub=$("$ENGINE" network inspect -f '{{range .Subnets}}{{.Subnet}} {{end}}' "$NET_MGMT" 2>/dev/null | awk '{print $1}')
        [ "$sub" = "$(int2ip "$NET_INT")/$MGMT_PREFIX" ] \
            || warn "$NET_MGMT has subnet $sub, definition says $MGMT_SUBNET (destroy + up to change it)"
        [ "$("$ENGINE" network inspect -f '{{.DNSEnabled}}' "$NET_MGMT" 2>/dev/null)" != "true" ] \
            || warn "$NET_MGMT was created with DNS (before 1.1.1-dev11): 'down' at host shutdown can fail; destroy + up recreates it without"
    else
        remove_stale_bridges   # left by an earlier destroy: they would block the subnet
        # --disable-dns: no aardvark-dns on the mgmt network (devices are
        # reached by IP).  With it, removing a container from the network at
        # host shutdown starts aardvark through a transient systemd scope,
        # which systemd refuses once poweroff is queued, so
        # `xcesp-swarm down` failed (netavark "remove aardvark entries").
        "$ENGINE" network create --driver bridge \
            --subnet "$MGMT_SUBNET" --gateway "$MGMT_GATEWAY" \
            --disable-dns --interface-name "xs${SWARM_ID}m" \
            --label "xcesp.swarm=$SWARM" --label xcesp.role=mgmt "$NET_MGMT" >/dev/null
        echo "network $NET_MGMT: $MGMT_SUBNET, gateway (host) $MGMT_GATEWAY, bridge xs${SWARM_ID}m"
    fi
    local k=1 t
    for t in "${TNETS[@]}"; do
        if ! "$ENGINE" network exists "$(tnet "$t")" 2>/dev/null; then
            "$ENGINE" network create --driver bridge --internal --ipam-driver none \
                --disable-dns --interface-name "xs${SWARM_ID}n$k" \
                --label "xcesp.swarm=$SWARM" --label xcesp.role=traffic "$(tnet "$t")" >/dev/null
            echo "network $(tnet "$t"): internal L2, bridge xs${SWARM_ID}n$k -> eth$k"
        fi
        k=$((k + 1))
    done
    local n
    for ((n = 1; n <= NLINKS; n++)); do
        if ! "$ENGINE" network exists "$(lnet "$n")" 2>/dev/null; then
            "$ENGINE" network create --driver bridge --internal --ipam-driver none \
                --disable-dns --interface-name "xs${SWARM_ID}l$n" \
                --label "xcesp.swarm=$SWARM" --label xcesp.role=link "$(lnet "$n")" >/dev/null
            echo "network $(lnet "$n"): link $(hname "${LK_DA[$n]}"):${LK_IA[$n]} - $(hname "${LK_DB[$n]}"):${LK_IB[$n]}, bridge xs${SWARM_ID}l$n"
        fi
        { [ "${LK_DA[$n]}" -le "$NODES" ] && [ "${LK_DB[$n]}" -le "$NODES" ]; } \
            || warn "link $(lname "$n") has an end above NODES=$NODES (that end is not connected)"
    done
}

remove_networks() {
    local n
    for n in $("$ENGINE" network ls --filter "label=xcesp.swarm=$SWARM" --format '{{.Name}}' 2>/dev/null); do
        "$ENGINE" network rm "$n" >/dev/null && echo "network $n removed"
    done
    remove_stale_bridges
}

# Run "$@" where the swarm's bridges live: the host (root), or podman's
# rootless network namespace.
in_bridge_ns() {
    if [ "$ROOT" = 1 ]; then "$@"; else "$ENGINE" unshare --rootless-netns "$@"; fi
}
# Podman (root, netavark) can leave the bridges of removed networks on the
# host, and the next swarm with this id then fails ("subnet … already
# used").  Delete this swarm id's bridges (xs<id>m, xs<id>n<k>, xs<id>l<k>)
# when no network uses them any more and nothing is attached to them.
remove_stale_bridges() {
    local br
    for br in $(in_bridge_ns ip -o link show type bridge 2>/dev/null \
                | awk -F': ' '{print $2}' | sed 's/@.*//' \
                | grep -E "^xs${SWARM_ID}(m|n[0-9]+|l[0-9]+)\$"); do
        [ -z "$(in_bridge_ns ip -o link show master "$br" 2>/dev/null)" ] || continue
        in_bridge_ns ip link del "$br" 2>/dev/null && echo "bridge $br removed (left behind by podman)"
    done
    return 0
}

# ------------------------------------------------------------------- devices
# First start with a seed dir: the image defaults + the seed files, with
# @NODE@ @HOST@ @INDEX@ @MGMT_IP@ @MGMT_PREFIX@ @MGMT_GW@ @SWARM@ replaced.
# (The entrypoint seeds the image defaults only into an EMPTY cfg dir.)
# The seed directory for device $1: <seed>/<host>/, else <seed>/default/, else "".
# A <host>/ dir holding only a ports file is not a config seed: default/ is.
seed_src() {
    [ -n "$SEED_DIR" ] || return 0
    local d="$SEED_DIR/$(hname "$1")"
    if [ -d "$d" ] && [ -n "$(cd "$d" && find . -type f ! -path ./ports ! -path ./fleet.key | head -1)" ]; then echo "$d"
    elif [ -d "$SEED_DIR/default" ]; then echo "$SEED_DIR/default"; fi
}
# Seed file $2 for device $1 on stdout, placeholders replaced.
render_seed() {
    local i="$1"
    sed -e "s|@NODE@|$(nn "$i")|g" -e "s|@INDEX@|$i|g" -e "s|@HOST@|$(hname "$i")|g" \
        -e "s|@MGMT_IP@|$(node_ip "$i")|g" -e "s|@MGMT_PREFIX@|$MGMT_PREFIX|g" \
        -e "s|@MGMT_GW@|$MGMT_GATEWAY|g" -e "s|@SWARM@|$SWARM|g" "$2"
}
# Image $1's default copy of dir $2 (cfg | lib) as a tar stream.
image_defaults() {
    "$ENGINE" run --rm --network none --entrypoint tar "$1" -C "/usr/share/xcesp-ctr/$2" -cf - .
}
seed_cfg() {
    local i="$1" cfg="$2" img="${3:-$IMAGE}" src f rel kf
    [ -z "$(ls -A "$cfg" 2>/dev/null)" ] || return 0
    # The device's key file is checked before anything is written (4.3).
    kf=$(effective_key "$i"); [ -z "$kf" ] || key_file_ok "$kf" || return 1
    # Image defaults first (the entrypoint would do it only for an EMPTY cfg,
    # and LICENSE_ENFORCE must be set before the first start).
    image_defaults "$img" cfg | tar -xf - -C "$cfg"
    place_key "$i" "$cfg" || return 1
    src=$(seed_src "$i")
    [ -n "$src" ] || return 0
    (cd "$src" && find . -type f ! -path ./ports ! -path ./fleet.key) | while read -r rel; do
        f="$cfg/${rel#./}"
        mkdir -p "$(dirname "$f")"
        render_seed "$i" "$src/$rel" > "$f"
    done
    echo "seeded cfg from $src"
}

# ---------------------------------------------------------- secrets key (4.3)
# The key file of device $1 (XNMS-INTERFACE §6.5): the seed's
# <dev>/fleet.key, else its default/fleet.key, else the swarm's FLEET_KEY
# ($ETC/keys/<name>.key), else none ("").  The key itself is never put on a
# command line or printed: only its key id.
effective_key() {
    local i="$1" f
    if [ -n "$SEED_DIR" ]; then
        for f in "$SEED_DIR/$(hname "$i")/fleet.key" "$SEED_DIR/default/fleet.key"; do
            [ -s "$f" ] && { echo "$f"; return 0; }
        done
    fi
    [ -n "$KEY_FILE" ] && echo "$KEY_FILE"
    return 0
}
# A key file must be a regular file (no symlink) and, as root, root-owned
# and not readable by group or others.
key_file_ok() {
    local f="$1" own mode
    [ -f "$f" ] && [ ! -L "$f" ] || { echo "key file $f missing or not a regular file" >&2; return 1; }
    [ -s "$f" ] || { echo "key file $f is empty" >&2; return 1; }
    if [ "$ROOT" = 1 ]; then
        read -r own mode < <(stat -c '%u %a' "$f")
        [ "$own" = 0 ] || { echo "key file $f is not owned by root" >&2; return 1; }
        (( (8#$mode & 8#077) == 0 )) || { echo "key file $f is readable by group/others (chmod 600)" >&2; return 1; }
    fi
}
# Key id of a key file: first 8 hex of sha256(first line).
key_kid() { head -n1 "$1" | tr -d '\r\n' | sha256sum | cut -c1-8; }
# Put device $1's key into its new cfg dir $2 as fleet.key (mode 0600): the
# entrypoint installs it at start and deletes the file.
place_key() {
    local kf; kf=$(effective_key "$1")
    [ -n "$kf" ] || return 0
    key_file_ok "$kf" || return 1
    head -n1 "$kf" | tr -d '\r' | as_ns sh -c 'umask 077; cat > "$1"' sh "$2/fleet.key"
}

# [SERVER] LICENSE_ENFORCE in the device's xcespserver.ini (contract §6.3).
set_license_enforce() {
    local ini="$1/xcespserver.ini" new
    [ -f "$ini" ] || return 0
    # After the first start the file belongs to the container's xcesp user
    # (mode 0640): read and write it in the user namespace (rootless).
    new="$(as_ns awk -v v="$LICENSE_ENFORCE" '
        /^\[/ { if (insec && !done) { print "LICENSE_ENFORCE      = " v; done = 1 }
                insec = ($0 == "[SERVER]") }
        insec && /^[ \t#]*LICENSE_ENFORCE[ \t]*=/ { if (!done) print "LICENSE_ENFORCE      = " v; done = 1; next }
        { print }
        END { if (insec && !done) print "LICENSE_ENFORCE      = " v }' "$ini")" || return 1
    printf '%s\n' "$new" | as_ns tee "$ini" >/dev/null
}

start_node() {
    local i="$1" c st
    c=$(cname "$i")
    # engine_detached: conmon must not inherit our stdio or the lock fds 8/9.
    if ctr_exists "$c"; then
        lic_place "$i" || warn "$(hname "$i"): licence identity not placed"
        engine_detached start "$c"
        return
    fi
    st="$STATE_DIR/$(hname "$i")"
    mkdir -p "$st/cfg" "$st/lib" "$st/dsk" "$st/log"
    seed_cfg "$i" "$st/cfg" || { echo "$(hname "$i"): not created" >&2; return 1; }
    set_license_enforce "$st/cfg"
    lic_place "$i" || warn "$(hname "$i"): licence identity not placed"
    local args=(run -d --name "$c" --hostname "$(hname "$i")"
        --privileged --restart on-failure --stop-timeout 45
        --label "xcesp.swarm=$SWARM" --label "xcesp.node=$i"
        --network "$NET_MGMT:interface_name=eth0,ip=$(node_ip "$i"),mac=$(node_mac "$i" 0)")
    local rows net pnet ifn mac
    rows=$(device_ifaces "$i") || return 1
    while read -r net pnet ifn mac; do
        [ -n "$net" ] || continue
        args+=(--network "$pnet:interface_name=$ifn,mac=$mac")
    done <<< "$rows"
    [ -n "$CPUS" ]   && args+=(--cpus "$CPUS")
    [ -n "$MEMORY" ] && args+=(--memory "$MEMORY")
    args+=(-v "$st/cfg:/var/xcesp/cfg:Z" -v "$st/lib:/var/lib/xcesp:Z"
           -v "$st/dsk:/var/xcesp/dsk:Z" -v "$st/log:/var/xcesp/log:Z"
           -v /lib/modules:/lib/modules:ro "$(device_image "$i")")
    engine_detached "${args[@]}"
}

# Image a device is created from: its own image after `upgrade --devices`
# (file <state>/image, kept across recreate / up), else the swarm's IMAGE.
device_image() {
    local f="$STATE_DIR/$(hname "$1")/image" img=""
    [ -r "$f" ] && img=$(head -n1 "$f" | tr -d '\r\n')
    echo "${img:-$IMAGE}"
}

stop_node()   { "$ENGINE" stop -t 40 "$(cname "$1")" >/dev/null; }
# Success = the container is gone afterwards.  podman can report an error
# after it has removed the container (netavark teardown racing conmon's own
# cleanup: "setns: IO error: Invalid argument"); that is only a warning.
remove_node() {
    local c err; c=$(cname "$1")
    err=$("$ENGINE" rm -f -t 40 "$c" 2>&1 >/dev/null) && return 0
    if ctr_exists "$c"; then
        echo "$(hname "$1"): not removed: $(echo "$err" | tail -1)" >&2
        return 1
    fi
    warn "$(hname "$1"): removed; podman reported: $(echo "$err" | tail -1)"
}
restart_node(){ engine_detached restart -t 40 "$(cname "$1")"; }

# Each file is written to a temporary file in the same directory and renamed
# over the old one, so a reader (xNMS) never sees a partly written file.
write_inventory() {
    mkdir -p "$STATE_DIR"
    local f tmp
    for f in csv:inventory.csv json:inventory.json hosts:hosts; do
        tmp=$(mktemp "$STATE_DIR/.${f#*:}.XXXXXX")
        if inventory "${f%%:*}" > "$tmp"; then
            chmod 0644 "$tmp" && mv -f "$tmp" "$STATE_DIR/${f#*:}"
        else
            rm -f "$tmp"; return 1
        fi
    done
}

# Image -> XCESP version, read once per image from the image's files.
declare -A IMG_VER
image_version() {
    local img="$1"
    if [ -z "${IMG_VER[$img]+set}" ]; then
        IMG_VER[$img]=$("$ENGINE" run --rm --network none --entrypoint head "$img" -1 \
            /var/xcesp/mainsw/VERSION 2>/dev/null | awk '{print $2}')
    fi
    echo "${IMG_VER[$img]}"
}
# Image a device actually runs (the swarm's IMAGE when not created yet).
node_image() {
    local img
    img=$("$ENGINE" container inspect -f '{{.ImageName}}' "$(cname "$1")" 2>/dev/null) || img=""
    echo "${img:-$(device_image "$1")}" | sed 's|^localhost/||'
}
# SSH host key fingerprints from the device's state dir: "ed25519 SHA256:.." lines.
node_hostkeys() {
    local d="$STATE_DIR/$(hname "$1")/lib/ssh" f t
    for f in "$d"/ssh_host_*_key.pub; do
        [ -r "$f" ] || continue
        t=${f##*/ssh_host_}; t=${t%_key.pub}
        echo "$t $(awk '{print $2}' "$f" | base64 -d 2>/dev/null | openssl dgst -sha256 -binary | base64 | tr -d '=\n' | sed 's/^/SHA256:/')"
    done
}

inventory() {
    local fmt="${1:-csv}" i sep="" img
    case "$fmt" in
        csv)
            echo "device,container,mgmt_ip,mgmt_mac,cli_port,swarm,ssh_port,image"
            for ((i = 1; i <= NODES; i++)); do
                echo "$(hname "$i"),$(cname "$i"),$(node_ip "$i"),$(node_mac "$i" 0),$CLI_PORT,$SWARM,22,$(node_image "$i")"
            done ;;
        json)   # contract XNMS-INTERFACE.md §5, schema_version 1
            local simg; simg=$(echo "$IMAGE" | sed 's|^localhost/||')
            printf '{\n"schema_version": 1,\n"generated": "%s",\n' "$(date -u +%FT%TZ)"
            printf '"swarm": "%s", "id": %s,\n"image": "%s", "xcesp_version": "%s",\n' \
                "$SWARM" "$SWARM_ID" "$simg" "$(image_version "$IMAGE")"
            printf '"license_enforce": %s,\n' "$LICENSE_ENFORCE"
            printf '"mgmt": { "subnet": "%s", "gateway": "%s", "bridge": "xs%sm" },\n"networks": [' \
                "$MGMT_SUBNET" "$MGMT_GATEWAY" "$SWARM_ID"
            # Interfaces of every device (ports files applied), computed once.
            local -A IFR=()
            for ((i = 1; i <= NODES; i++)); do IFR[$i]=$(device_ifaces "$i") || exit 1; done
            local k=1 t n d es net pnet ifn mac
            for t in "${TNETS[@]}"; do
                printf '%s\n  { "name": "%s", "kind": "shared", "bridge": "xs%sn%s" }' "$sep" "$t" "$SWARM_ID" "$k"
                sep=","; k=$((k + 1))
            done
            for ((n = 1; n <= NLINKS; n++)); do
                printf '%s\n  { "name": "%s", "kind": "link", "bridge": "xs%sl%s", "ends": [' "$sep" "$(lname "$n")" "$SWARM_ID" "$n"
                es=""
                for d in $(printf '%s\n' "${LK_DA[$n]}" "${LK_DB[$n]}" | sort -nu); do
                    [ "$d" -le "$NODES" ] || continue
                    while read -r net pnet ifn mac; do
                        [ "$net" = "$(lname "$n")" ] || continue
                        printf '%s { "device": "%s", "interface": "%s" }' "$es" "$(hname "$d")" "$ifn"; es=","
                    done <<< "${IFR[$d]}"
                done
                printf ' ] }'; sep=","
            done
            printf '\n],\n"devices": ['; sep=""
            for ((i = 1; i <= NODES; i++)); do
                img=$(node_image "$i")
                printf '%s\n  { "device": "%s", "index": %s, "container": "%s",\n' "$sep" "$(hname "$i")" "$i" "$(cname "$i")"
                printf '    "image": "%s", "xcesp_version": "%s",\n' "$img" "$(image_version "$img")"
                printf '    "mgmt_ip": "%s", "mgmt_mac": "%s", "ssh_port": 22, "cli_port": %s,\n' \
                    "$(node_ip "$i")" "$(node_mac "$i" 0)" "$CLI_PORT"
                printf '    "ssh_host_keys": {'
                local hs="" ht hf
                while read -r ht hf; do
                    [ -n "$ht" ] || continue
                    printf '%s "%s": "%s"' "$hs" "$ht" "$hf"; hs=","
                done < <(node_hostkeys "$i")
                printf ' },\n    "interfaces": [\n      { "name": "eth0", "network": "mgmt", "mac": "%s" }' "$(node_mac "$i" 0)"
                while read -r net pnet ifn mac; do
                    [ -n "$net" ] || continue
                    printf ',\n      { "name": "%s", "network": "%s", "mac": "%s" }' "$ifn" "$net" "$mac"
                done <<< "${IFR[$i]}"
                printf ' ] }'
                sep=","
            done
            printf '\n]\n}\n' ;;
        hosts)
            echo "# xcesp-swarm $SWARM ($MGMT_SUBNET)"
            for ((i = 1; i <= NODES; i++)); do echo "$(node_ip "$i") $(hname "$i")"; done ;;
        *) die "inventory format: csv | json | hosts" ;;
    esac
}

# ------------------------------------------------------------------- status
# Fills ST_STATE[i], ST_UP[i] (uptime text), ST_CLI[i] / ST_SSH[i] (up/down/-),
# ST_CPU[i], ST_MEM[i] for devices 1..max(NODES, existing).
declare -A ST_STATE ST_UP ST_CLI ST_SSH ST_CPU ST_MEM ST_IMG IMG_SSHD
ST_MAX=0
probe_port() {   # $1 = device, $2 = port -> exit 0 when it accepts
    if [ "$ROOT" = 1 ]; then
        timeout 2 bash -c "exec 3<>/dev/tcp/$(node_ip "$1")/$2" 2>/dev/null
    else   # rootless: the host cannot reach the bridge; probe from inside
        timeout 4 "$ENGINE" exec "$(cname "$1")" bash -c "exec 3<>/dev/tcp/127.0.0.1/$2" 2>/dev/null
    fi
}
# Does the image run sshd (xcesp 1.1.1-dev1 and later: EXPOSE 22)?  Cached.
image_has_sshd() {
    local img="$1"
    if [ -z "${IMG_SSHD[$img]+set}" ]; then
        if "$ENGINE" image inspect -f '{{range $p, $_ := .Config.ExposedPorts}}{{$p}} {{end}}' "$img" 2>/dev/null \
                | grep -qw '22/tcp'; then IMG_SSHD[$img]=1; else IMG_SSHD[$img]=0; fi
    fi
    [ "${IMG_SSHD[$img]}" = 1 ]
}
collect_status() {
    local name state status i running=() tmp n cpu mem
    ST_STATE=(); ST_UP=(); ST_CLI=(); ST_SSH=(); ST_CPU=(); ST_MEM=(); ST_IMG=()
    ST_MAX=$NODES
    local img
    while IFS='|' read -r name state status img; do
        i="${name##*-}"; i=$((10#$i))
        ST_STATE[$i]="$state"; ST_UP[$i]="$status"; ST_IMG[$i]="$img"
        [ "$i" -gt "$ST_MAX" ] && ST_MAX=$i
        [ "$state" = running ] && running+=("$i")
    done < <("$ENGINE" ps -a --filter "label=xcesp.swarm=$SWARM" --format '{{.Names}}|{{.State}}|{{.Status}}|{{.Image}}' 2>/dev/null)
    [ "${#running[@]}" -gt 0 ] || return 0
    tmp=$(mktemp -d)
    for i in "${running[@]}"; do image_has_sshd "${ST_IMG[$i]}" || true; done   # fill the cache here
    for i in "${running[@]}"; do
        ( probe_port "$i" "$CLI_PORT" && touch "$tmp/$i.cli" ) &
        if [ "${IMG_SSHD[${ST_IMG[$i]}]}" = 1 ]; then ( probe_port "$i" 22 && touch "$tmp/$i.ssh" ) & fi
        while [ "$(jobs -rp | wc -l)" -ge 32 ]; do wait -n 2>/dev/null || true; done
    done
    wait
    for i in "${running[@]}"; do
        if [ -e "$tmp/$i.cli" ]; then ST_CLI[$i]=up; else ST_CLI[$i]=down; fi
        if [ "${IMG_SSHD[${ST_IMG[$i]}]}" != 1 ]; then ST_SSH[$i]=-
        elif [ -e "$tmp/$i.ssh" ]; then ST_SSH[$i]=up; else ST_SSH[$i]=down; fi
    done
    rm -rf "$tmp"
    local names=()
    for i in "${running[@]}"; do names+=("$(cname "$i")"); done
    while IFS='|' read -r n cpu mem; do
        i="${n##*-}"; i=$((10#$i))
        ST_CPU[$i]="$cpu"; ST_MEM[$i]="${mem%% /*}"
    done < <("$ENGINE" stats --no-stream --format '{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}' "${names[@]}" 2>/dev/null || true)
}

# up / starting / down / stopped / missing / extra
node_health() {
    local i="$1" s="${ST_STATE[$1]:-missing}"
    if [ "$i" -gt "$NODES" ]; then echo extra; return; fi
    case "$s" in
        # up = CLI and SSH answer (CLI only for images without sshd)
        running) if [ "${ST_CLI[$i]:-down}" = up ] && [ "${ST_SSH[$i]:-down}" != down ]; then echo up
                 else echo starting; fi ;;
        missing) echo missing ;;
        exited|stopped|created|configured) echo stopped ;;
        *) echo "$s" ;;
    esac
}

print_status() {   # $1 = 1: only devices that are not up
    local only_bad="${1:-0}" i h n_up=0 n_run=0 rows=0
    printf '%-12s %-9s %-15s %-5s %-5s %-8s %-10s %s\n' DEVICE HEALTH MGMT-IP CLI SSH CPU MEM STATUS
    for ((i = 1; i <= ST_MAX; i++)); do
        h=$(node_health "$i")
        [ "$h" = up ] && n_up=$((n_up + 1))
        [ "${ST_STATE[$i]:-}" = running ] && n_run=$((n_run + 1))
        [ "$h" = missing ] && [ "$i" -gt "$NODES" ] && continue
        [ "$only_bad" = 1 ] && [ "$h" = up ] && continue
        printf '%-12s %-9s %-15s %-5s %-5s %-8s %-10s %s\n' "$(hname "$i")" "$h" "$(node_ip "$i")" \
            "${ST_CLI[$i]:--}" "${ST_SSH[$i]:--}" "${ST_CPU[$i]:--}" "${ST_MEM[$i]:--}" "${ST_UP[$i]:-}"
        rows=$((rows + 1))
    done
    [ "$only_bad" = 1 ] && [ "$rows" = 0 ] && echo "(no problems)"
    echo "swarm $SWARM: $NODES defined, $n_run running, $n_up up (CLI + SSH answering)"
    [ "$n_up" = "$NODES" ]
}

# -------------------------------------------------------------------- reset
# Files in a state dir belong to the container's users: under rootless podman
# only `podman unshare` (the user namespace) may remove or chown them.
as_ns() { if [ "$ROOT" = 1 ]; then "$@"; else "$ENGINE" unshare "$@"; fi; }

# Is device $1 up (CLI, and SSH when its image runs sshd)?  Image name in $2.
device_up() {
    probe_port "$1" "$CLI_PORT" || return 1
    if image_has_sshd "$2"; then probe_port "$1" 22 || return 1; fi
}

# Wait until device $1 (image $2) is up, at most $3 s.  With $4 (a time
# podman logs accepts) also wait for the entrypoint's first-start activation
# (users + SSH keys applied), so a key login works as soon as we say "up".
wait_up() {
    local i="$1" img="$2" deadline=$(( $(date +%s) + $3 )) since="${4:-}" c
    c=$(cname "$i")
    while [ "$(date +%s)" -lt "$deadline" ]; do
        if device_up "$i" "$img"; then
            [ -z "$since" ] && return 0
            # grep without -q: it reads all, so podman logs gets no SIGPIPE
            # (pipefail would turn a match into a failure).
            "$ENGINE" logs --since "$since" "$c" 2>&1 \
                | grep 'first start: users, SSH keys and AAA applied' >/dev/null && return 0
        fi
        sleep 0.5
    done
    return 1
}

# Container path (contract §3): stop, wipe cfg + the config-derived state in
# lib (kept: instance-machine-id = licence identity, ssh/ = host keys,
# keys/ = secrets key, 1.1.1; the device's key file replaces it), restore
# the image defaults, seed, set LICENSE_ENFORCE, start.  dsk/ and log/ stay.
reset_hard() {
    local i="$1" img="$2" st c
    c=$(cname "$i"); st="$STATE_DIR/$(hname "$i")"
    # The key file is checked before the device is stopped and wiped (4.3).
    local kf; kf=$(effective_key "$i"); [ -z "$kf" ] || key_file_ok "$kf" || return 1
    "$ENGINE" stop -t 40 "$c" >/dev/null
    as_ns find "$st/cfg" -mindepth 1 -delete
    as_ns find "$st/lib" -mindepth 1 -maxdepth 1 ! -name instance-machine-id ! -name ssh \
        ! -name keys ! -name license -exec rm -rf {} +
    # lib defaults with their owners (xcesp): tar inside the namespace.
    image_defaults "$img" lib | as_ns tar --numeric-owner -xpf - -C "$st/lib"
    seed_cfg "$i" "$st/cfg" "$img" >/dev/null
    set_license_enforce "$st/cfg"
    lic_place "$i" || true
    echo "$(ts) xcesp-swarm reset: state wiped and seeded$( [ -n "$SEED_DIR" ] && echo " from $SEED_DIR")" \
        | as_ns tee -a "$st/log/xcesp-swarm-reset.log" >/dev/null
    # conmon outlives us: no reset lock, no caller stdio (engine_detached).
    engine_detached start "$c"
}

# In-device path (contract §3, §6.2): the seed's xcespserver.conf (or the
# image default) becomes the running config with xcespcli --replace-config,
# then `save`.  Only xcespserver.conf: other seed files (ini) need the
# container path.  Returns 1 (message on stderr) when it cannot be used.
reset_soft() {
    local i="$1" img="$2" c src conf out
    c=$(cname "$i")
    device_up "$i" "$img" || { echo "device not up" >&2; return 1; }
    src=$(seed_src "$i")
    if [ -n "$src" ] && [ -f "$src/xcespserver.conf" ]; then
        conf=$(render_seed "$i" "$src/xcespserver.conf")
    else
        conf=$(image_defaults "$img" cfg | tar -xOf - ./xcespserver.conf)
    fi
    # Empty (the image default is only comments): --replace-config refuses
    # it, as it would delete everything; the container path does it.
    grep -qvE '^[[:space:]]*(#|$)' <<< "$conf" || { echo "the seed config is empty" >&2; return 1; }
    # A timer-commit left pending by an earlier job would refuse the `save`
    # and could later fire a light restart: end it first (`confirm`; exit 4
    # = none pending).  The reset replaces that job's config anyway.
    local rc=0
    out=$("$ENGINE" exec "$c" xcespcli -c confirm 2>&1) || rc=$?
    [ "$rc" = 0 ] || [ "$rc" = 4 ] || { echo "confirm: $(echo "$out" | tr '\n' ' ')" >&2; return 1; }
    # Fleet key (4.3): the device's key first, so the seed config's secrets
    # are encrypted with it ("already the active key" is fine).
    install_key "$i" >/dev/null || return 1
    out=$(printf '%s\n' "$conf" | "$ENGINE" exec -i "$c" xcespcli --replace-config - 2>&1) \
        || { echo "replace-config: $(echo "$out" | tr '\n' ' ')" >&2; return 1; }
    out=$("$ENGINE" exec "$c" xcespcli -c save 2>&1) \
        || { echo "save: $(echo "$out" | tr '\n' ' ')" >&2; return 1; }
    # A commit does not reach sshd / users / AAA (XNMS-INTERFACE §2.3):
    # apply the seed's users and keys now, so a key login works as soon as
    # reset returns, also after a job that changed and activated them.
    out=$("$ENGINE" exec "$c" xcespcli -c "system activate" 2>&1) \
        || { echo "system activate: $(echo "$out" | tr '\n' ' ')" >&2; return 1; }
}

cmd_reset() {
    local dev="${1:-}" soft=0 json=0 tmo=180 seedname="" licfrom="" licclear=0
    [ -n "$dev" ] || die "usage: reset <swarm> <dev> [--soft] [--seed <name>] [--license-from <file>|--license-clear] [--timeout <sec>] [--json]"
    shift
    while [ $# -gt 0 ]; do
        case "$1" in
            --soft) soft=1; shift ;;
            --json) json=1; shift ;;
            --seed) seedname="${2:-}"; shift 2 || die "reset: --seed needs a name" ;;
            --license-from) licfrom="${2:-}"; shift 2 || die "reset: --license-from needs a file" ;;
            --license-clear) licclear=1; shift ;;
            --timeout) tmo="${2:-}"; shift 2 || die "reset: --timeout needs seconds" ;;
            *) die "reset: unknown option $1" ;;
        esac
    done
    [[ "$tmo" =~ ^[0-9]+$ ]] && [ "$tmo" -ge 10 ] && [ "$tmo" -le 3600 ] || die "reset: --timeout must be 10..3600"
    if [ -n "$seedname" ]; then
        [[ "$seedname" =~ ^[a-z0-9][a-z0-9._-]*$ ]] && [[ "$seedname" != *..* ]] || die "reset: bad seed name '$seedname'"
        SEED_DIR="$ETC/seeds/$seedname"
        [ -d "$SEED_DIR" ] || die "reset: seed '$seedname' not found ($SEED_DIR)"
    fi
    need_engine
    local i c img
    i=$(node_arg "$dev"); c=$(cname "$i")
    [ "$i" -le "$NODES" ] || die "$(hname "$i") is above NODES=$NODES"
    ctr_exists "$c" || die "$(hname "$i") is not created (xcesp-swarm up $SWARM)"
    img=$(node_image "$i")
    # One reset per device at a time.
    mkdir -p "$STATE_DIR"
    exec 9>"$STATE_DIR/.reset-$(nn "$i").lock"
    flock -w "$tmo" 9 || die "$(hname "$i"): another reset is running"
    # 4.11.0 twin licence: the field node's key + codes, sealed by the device.
    if [ -n "$licfrom" ]; then
        [ "$licclear" = 0 ] || die "reset: --license-from and --license-clear together"
        [ -f "$licfrom" ] || die "reset: $licfrom is not a file"
        local lj; lj=$(head -c 65536 "$licfrom" | tr -d '\r\n\t ')
        [[ "$lj" =~ ^\{\"key\":\"[0-9a-fA-F]{12}\",\"codes\":\[(\"[0-9a-fA-F]{40}\"(,\"[0-9a-fA-F]{40}\")*)?\]\}$ ]] \
            || die "reset: $licfrom is not {\"key\":\"<12 hex>\",\"codes\":[\"<40 hex>\",...]}"
        printf '%s\n' "$lj" | lic_put "$i" twin.in 0600 || die "reset: twin licence not written"
    elif [ "$licclear" = 1 ]; then
        printf 'clear\n' | lic_put "$i" twin.clear 0600 || die "reset: twin licence not cleared"
    fi

    local t0 mode=hard result=up since secs
    t0=$(date +%s%N)
    if [ "$soft" = 1 ]; then
        if reset_soft "$i" "$img" 2>"$STATE_DIR/.reset-$(nn "$i").err"; then mode=soft
        else warn "$(hname "$i"): soft reset not possible ($(cat "$STATE_DIR/.reset-$(nn "$i").err")), using the container path"; fi
        rm -f "$STATE_DIR/.reset-$(nn "$i").err"
    fi
    if [ "$mode" = hard ]; then
        since=$(date +%s)
        reset_hard "$i" "$img" || die "reset: $(hname "$i") not reset (secrets key)"
        wait_up "$i" "$img" "$tmo" "$since" || result=timeout
    else
        wait_up "$i" "$img" "$tmo" || result=timeout
    fi
    secs=$(awk -v a="$t0" -v b="$(date +%s%N)" 'BEGIN { printf "%.1f", (b - a) / 1e9 }')
    if [ "$json" = 1 ]; then
        printf '{"device":"%s","result":"%s","seconds":%s,"mode":"%s"}\n' "$(hname "$i")" "$result" "$secs" "$mode"
    else
        echo "$(hname "$i"): $result after ${secs} s ($mode reset)"
    fi
    [ "$result" = up ]
}

# ------------------------------------------------------------------ commands
cmd_init() {
    local name="${1:-}"; check_name "$name"; shift
    local id="" nodes=1 image="" subnet="" nets="net1 net2" links="" cpus="" mem="" seed="" seedname="" lic=false force=0 fkey=
    while [ $# -gt 0 ]; do
        case "$1" in
            --id) id="$2"; shift 2 ;;
            --nodes) nodes="$2"; shift 2 ;;
            --image) image="$2"; shift 2 ;;
            --mgmt-subnet) subnet="$2"; shift 2 ;;
            --nets) nets="$2"; shift 2 ;;
            --links) links="$2"; shift 2 ;;
            --cpus) cpus="$2"; shift 2 ;;
            --memory) mem="$2"; shift 2 ;;
            --seed-dir) seed="$(readlink -f "$2")"; shift 2 ;;
            --seed) seedname="$2"; shift 2 ;;
            --license-enforce) lic="$2"; shift 2 ;;
            --fleet-key) fkey="$2"; shift 2 ;;
            --force) force=1; shift ;;
            *) die "init: unknown option $1" ;;
        esac
    done
    [[ "$id" =~ ^[0-9]+$ ]] && [ "$id" -ge 1 ] && [ "$id" -le 55 ] || die "init: --id 1..55 required (unique per host)"
    # Every value is checked BEFORE the definition is written: the file is
    # sourced as root by every later command (and init is reachable through
    # xcesp-swarm-delegate sandbox).
    [[ "$nodes" =~ ^[0-9]{1,3}$ ]] && [ "$nodes" -ge 1 ] || die "init: --nodes must be 1..999"
    [ -z "$image" ] || [[ "$image" =~ ^[A-Za-z0-9][A-Za-z0-9._/:@-]{0,199}$ ]] || die "init: bad --image '$image'"
    [ -z "$subnet" ] || [[ "$subnet" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$ ]] || die "init: bad --mgmt-subnet '$subnet'"
    local t
    for t in $nets; do
        [[ "$t" =~ ^[a-z][a-z0-9]{0,7}$ ]] || die "bad network name '$t'"
        [[ "$t" =~ ^l[0-9]{3}$ ]] && die "network name '$t' is reserved for links"
    done
    [[ "$nets" =~ ^[a-z0-9\ ]*$ ]] || die "init: bad --nets"
    for t in $links; do
        [[ "$t" =~ ^[0-9]{1,3}:[A-Za-z0-9_.]{1,15}-[0-9]{1,3}:[A-Za-z0-9_.]{1,15}$ ]] \
            || die "init: bad --links entry '$t' (<dev>:<if>-<dev>:<if>)"
    done
    [[ "$links" =~ ^[A-Za-z0-9_.:\ -]*$ ]] || die "init: bad --links"
    [ -z "$cpus" ] || [[ "$cpus" =~ ^[0-9]{1,3}(\.[0-9]{1,2})?$ ]] || die "init: bad --cpus '$cpus'"
    [ -z "$mem" ] || [[ "$mem" =~ ^[0-9]{1,6}[bkmgBKMG]?$ ]] || die "init: bad --memory '$mem'"
    [ -z "$seed" ] || { [[ "$seed" =~ ^/[A-Za-z0-9._/@+-]*$ ]] && [ -d "$seed" ]; } || die "init: bad --seed-dir '$seed'"
    [ -z "$seedname" ] || { [[ "$seedname" =~ ^[a-z0-9][a-z0-9._-]{0,63}$ ]] && [[ "$seedname" != *..* ]]; } \
        || die "init: bad --seed '$seedname'"
    [[ "$lic" =~ ^(true|false)$ ]] || die "init: --license-enforce true|false"
    [ -z "$fkey" ] || { [[ "$fkey" =~ ^[a-z0-9][a-z0-9._-]{0,63}$ ]] && [[ "$fkey" != *..* ]]; } \
        || die "init: bad --fleet-key '$fkey'"
    local f="$ETC/$name.conf" o
    [ -f "$f" ] && [ "$force" = 0 ] && die "$f exists (--force to overwrite)"
    for o in $(swarm_confs); do
        [ "$o" != "$f" ] || continue
        grep -qE "^SWARM_ID=$id([^0-9]|\$)" "$o" && die "id $id already used by $(basename "$o" .conf)"
    done
    need_engine
    image="${image:-$(latest_image)}"
    [ -n "$image" ] || die "no xcesp image loaded (podman load -i xcesp-<ver>-x86_64.tar)"
    [[ "$image" =~ ^[A-Za-z0-9][A-Za-z0-9._/:@-]{0,199}$ ]] || die "init: bad image '$image'"
    mkdir -p "$ETC"
    local tmpf; tmpf=$(mktemp "$ETC/.$name.conf.XXXXXX")
    cat > "$tmpf" <<EOF
# xcesp-swarm definition: $name (written $(ts); edit, then: xcesp-swarm up $name)
SWARM_ID=$id                 # unique per host: networks, bridges xs${id}*, MACs 02:58:$(printf %02x "$id"):..
NODES=$nodes                     # devices $name-001 .. (xcesp-swarm scale $name <N>)
IMAGE=$image          # pinned image; change + destroy/up to upgrade
MGMT_SUBNET=${subnet:-10.$((200 + id)).0.0/16}     # mgmt network; host = first address
HOST_OFFSET=10              # device i gets subnet address HOST_OFFSET+i
TRAFFIC_NETS="$nets"        # internal L2 networks -> eth1, eth2.. (order matters)
LINKS="$links"               # point-to-point links, e.g. 001:eth3-002:eth3 (own 2-port bridge each; append only)
CPUS=$cpus                       # per-device --cpus (empty = no limit)
MEMORY=$mem                     # per-device --memory, e.g. 1g (empty = no limit)
PARALLEL=8                  # devices created/started at the same time
SEED="$seedname"                      # optional: named seed $ETC/seeds/<name>/ (wins over SEED_DIR)
SEED_DIR="$seed"                  # optional: <dir>/<device>/ or <dir>/default/ -> first-start cfg
LICENSE_ENFORCE=$lic              # [SERVER] LICENSE_ENFORCE written into each device at creation
FLEET_KEY="$fkey"                    # optional: secrets key $ETC/keys/<name>.key for new / reset devices (§6.5)
#STATE_DIR=$SHOME/$name    # per-device state directories
EOF
    chmod 0644 "$tmpf" && mv -f "$tmpf" "$f"
    echo "defined swarm $name: $f"
    load_conf "$name"
    lic_ensure_id 2>/dev/null
    cmd_show_short
}

cmd_show_short() {
    echo "  $NODES devices $(hname 1) .. $(hname "$NODES"), image $IMAGE"
    echo "  mgmt $MGMT_SUBNET (host $MGMT_GATEWAY): $(node_ip 1) .. $(node_ip "$NODES") -> eth0"
    local k=1 t
    for t in "${TNETS[@]}"; do echo "  $t: internal L2 -> eth$k"; k=$((k + 1)); done
    local n
    for ((n = 1; n <= NLINKS; n++)); do
        echo "  $(lname "$n"): link $(hname "${LK_DA[$n]}"):${LK_IA[$n]} - $(hname "${LK_DB[$n]}"):${LK_IB[$n]}"
    done
    echo "  state $STATE_DIR"
    if [ -n "$FLEET_KEY" ]; then
        if key_file_ok "$KEY_FILE" 2>/dev/null; then echo "  secrets key $FLEET_KEY (key id $(key_kid "$KEY_FILE"))"
        else echo "  secrets key $FLEET_KEY ($KEY_FILE missing or unsafe)"; fi
    else
        echo "  secrets key: none (seed fleet.key or per-device key)"
    fi
}

cmd_up() {
    local n=""
    [ "${1:-}" = --nodes ] && { n="$2"; shift 2; }
    [ -n "$n" ] && set_nodes "$n"
    need_engine
    "$ENGINE" image exists "$IMAGE" || die "image $IMAGE not loaded"
    ensure_networks
    echo "starting $NODES devices of $SWARM ($PARALLEL at a time)"
    local rc=0
    seq 1 "$NODES" | for_nodes_parallel start_node || rc=1
    write_inventory
    check_ctr_networks
    local extra
    extra=$(existing_nodes | awk -v n="$NODES" '$1 > n' | tr '\n' ' ')
    [ -n "$extra" ] && warn "devices above NODES=$NODES exist ($extra): xcesp-swarm scale $SWARM $NODES removes them"
    echo "inventory: $STATE_DIR/inventory.{csv,json} and $STATE_DIR/hosts"
    echo "XCESP takes ~1 min to come up: xcesp-swarm status $SWARM"
    return $rc
}

set_nodes() {
    [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le "$MAX_NODES" ] && [ "$1" -le 999 ] \
        || die "device count must be 1..$(( MAX_NODES < 999 ? MAX_NODES : 999 ))"
    sed -i "s/^NODES=[0-9]*/NODES=$1/" "$ETC/$SWARM.conf"
    NODES="$1"
}

# Containers created before a change of TRAFFIC_NETS / LINKS keep their old
# networks (interfaces are fixed at creation): say which ones to re-create.
check_ctr_networks() {
    local i want have rows stale=()
    for i in $(existing_nodes); do
        [ "$i" -le "$NODES" ] || continue
        rows=$(device_ifaces "$i") || continue
        want=$( { echo "$NET_MGMT"; awk 'NF {print $2}' <<< "$rows"; } | sort | tr '\n' ' ')
        have=$("$ENGINE" container inspect -f '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$(cname "$i")" 2>/dev/null \
            | tr ' ' '\n' | grep . | sort | tr '\n' ' ')
        [ "$want" = "$have" ] || stale+=("$(nn "$i")")
    done
    [ "${#stale[@]}" = 0 ] || warn "devices ${stale[*]} have other networks than the definition: xcesp-swarm recreate $SWARM <dev>|all"
}

# Re-create device $1's container from the definition (state kept): new
# networks, LINKS, ports-file names.  Interfaces exist only from creation.
recreate_node() {
    remove_node "$1"
    start_node "$1"
}
cmd_recreate() {
    local t="${1:-}"; [ -n "$t" ] || die "usage: recreate <swarm> <dev>|all"
    need_engine
    "$ENGINE" image exists "$IMAGE" || die "image $IMAGE not loaded"
    ensure_networks
    if [ "$t" = all ]; then
        seq 1 "$NODES" | for_nodes_parallel recreate_node || { write_inventory; return 1; }
    else
        local i; i=$(node_arg "$t")
        [ "$i" -le "$NODES" ] || die "$(hname "$i") is above NODES=$NODES"
        recreate_node "$i"
    fi
    write_inventory
    echo "re-created; XCESP takes ~1 min to come up: xcesp-swarm status $SWARM"
}

# upgrade <swarm> --image <img> [--devices <list>|all] [--expect-version <v>]
#         [--timeout <sec>] [--keep-going] [--json]     (XNMS-INTERFACE §3.4)
# Rolling: one device at a time, re-created from the new image with its state
# directory (config, keys, identity, dsk, log) kept, then waited for until up.
# Stops at the first device that does not come up (the rest: skipped) unless
# --keep-going.  All devices upgraded and up: the new image becomes the
# swarm's IMAGE.  Some devices: they keep their own image (<state>/image).
upgrade_refuse() { echo "xcesp-swarm: upgrade: $*" >&2; exit 2; }
cmd_upgrade() {
    local img="" devs="all" expectv="" tmo=300 keep=0 json=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --image)          img="${2:-}"; shift 2 || upgrade_refuse "--image needs an image" ;;
            --devices)        devs="${2:-}"; shift 2 || upgrade_refuse "--devices needs a list" ;;
            --expect-version) expectv="${2:-}"; shift 2 || upgrade_refuse "--expect-version needs a version" ;;
            --timeout)        tmo="${2:-}"; shift 2 || upgrade_refuse "--timeout needs seconds" ;;
            --keep-going) keep=1; shift ;;
            --json)       json=1; shift ;;
            *) upgrade_refuse "unknown option $1" ;;
        esac
    done
    [ -n "$img" ] || upgrade_refuse "usage: upgrade <swarm> --image <image> [--devices <list>|all] [--expect-version <v>] [--timeout <sec>] [--keep-going] [--json]"
    [[ "$img" =~ ^[a-z0-9][a-z0-9._/-]*(:[A-Za-z0-9._-]+)?$ ]] || upgrade_refuse "bad image name '$img'"
    [[ "$tmo" =~ ^[0-9]+$ ]] && [ "$tmo" -ge 30 ] && [ "$tmo" -le 3600 ] || upgrade_refuse "--timeout must be 30..3600"
    need_engine
    "$ENGINE" image exists "$img" || upgrade_refuse "image $img not loaded (podman load -i <file>)"
    local ver; ver=$(image_version "$img")
    [ -n "$ver" ] || upgrade_refuse "image $img has no /var/xcesp/mainsw/VERSION (not an XCESP image)"
    [ -z "$expectv" ] || [ "$expectv" = "$ver" ] || upgrade_refuse "image $img is XCESP $ver, not $expectv"
    mkdir -p "$STATE_DIR"
    exec 8>"$STATE_DIR/.scale.lock"            # one size or image change at a time
    flock -w 120 8 || upgrade_refuse "another scale or upgrade of $SWARM is running"
    load_conf "$SWARM"
    # Device list: all, or "1,5,7" / "001 002" / "3-6" (devices 1..NODES)
    local list=() d a b
    if [ "$devs" = all ]; then
        list=($(seq 1 "$NODES"))
    else
        for d in ${devs//,/ }; do
            if [[ "$d" =~ ^([0-9]{1,3})-([0-9]{1,3})$ ]]; then
                a=$((10#${BASH_REMATCH[1]})); b=$((10#${BASH_REMATCH[2]}))
                [ "$a" -le "$b" ] || upgrade_refuse "bad range '$d'"
                list+=($(seq "$a" "$b"))
            elif [[ "$d" =~ ^[0-9]{1,3}$ || "$d" =~ ^$SWARM-[0-9]{3}$ ]]; then
                list+=($((10#${d##*-})))
            else
                upgrade_refuse "bad device '$d'"
            fi
        done
        list=($(printf '%s\n' "${list[@]}" | sort -nu))
    fi
    [ "${#list[@]}" -gt 0 ] || upgrade_refuse "no devices"
    for d in "${list[@]}"; do
        [ "$d" -ge 1 ] && [ "$d" -le "$NODES" ] || upgrade_refuse "$(hname "$d") is not a device of $SWARM (1..$NODES)"
    done
    ensure_networks

    # K4 (XNMS-INTERFACE §3.4, 4.10.0): with --json, progress lines while it
    # runs: {"event":"start",..} before and {"event":"device",..} after each
    # device, then the result line ("event":"result").  printf writes each
    # line in one write(2), so a reader sees it at once.
    local rows=() failed=0 stop=0 i from res secs t0 st idx=0 total=${#list[@]}
    for i in "${list[@]}"; do
        idx=$((idx + 1))
        from=$(node_image "$i")
        if [ "$stop" = 1 ]; then
            rows+=("$i|$from|skipped|0")
            [ "$json" = 1 ] && printf '{"event":"device","swarm":"%s","device":"%s","from":"%s","image":"%s","xcesp_version":"%s","result":"skipped","seconds":0,"index":%d,"total":%d}\n' \
                "$SWARM" "$(hname "$i")" "$from" "$img" "$ver" "$idx" "$total"
            continue
        fi
        [ "$json" = 1 ] && printf '{"event":"start","swarm":"%s","device":"%s","from":"%s","image":"%s","index":%d,"total":%d}\n' \
            "$SWARM" "$(hname "$i")" "$from" "$img" "$idx" "$total"
        t0=$(date +%s%N); res=up
        st="$STATE_DIR/$(hname "$i")"
        mkdir -p "$st"
        echo "$img" > "$st/image.new"
        if ! remove_node "$i"; then
            res=failed; rm -f "$st/image.new"
        else
            mv -f "$st/image.new" "$st/image"
            if ! start_node "$i"; then res=failed
            elif ! wait_up "$i" "$img" "$tmo"; then res=timeout   # state kept: no first-start line
            fi
        fi
        secs=$(awk -v a="$t0" -v b="$(date +%s%N)" 'BEGIN { printf "%.1f", (b - a) / 1e9 }')
        rows+=("$i|$from|$res|$secs")
        if [ "$json" = 1 ]; then
            printf '{"event":"device","swarm":"%s","device":"%s","from":"%s","image":"%s","xcesp_version":"%s","result":"%s","seconds":%s,"index":%d,"total":%d}\n' \
                "$SWARM" "$(hname "$i")" "$from" "$img" "$ver" "$res" "$secs" "$idx" "$total"
        else
            echo "[$idx/$total] $(hname "$i"): $from -> $img: $res after ${secs} s"
        fi
        if [ "$res" != up ]; then
            failed=$((failed + 1)); [ "$keep" = 1 ] || stop=1
        fi
    done

    # Every device of the swarm on the new image: it becomes the swarm's image.
    local pinned=false n
    if [ "$failed" = 0 ]; then
        n=0
        for i in $(seq 1 "$NODES"); do [ "$(device_image "$i")" = "$img" ] && n=$((n + 1)); done
        if [ "$n" = "$NODES" ]; then
            sed -i "s|^IMAGE=.*|IMAGE=\"$img\"|" "$ETC/$SWARM.conf"
            IMAGE="$img"
            for i in $(seq 1 "$NODES"); do rm -f "$STATE_DIR/$(hname "$i")/image"; done
            pinned=true
        fi
    fi
    write_inventory

    local result=done; [ "$failed" = 0 ] || result=failed
    if [ "$json" = 1 ]; then
        local out="" r
        for r in "${rows[@]}"; do
            IFS='|' read -r i from res secs <<< "$r"
            out+="${out:+,}{\"device\":\"$(hname "$i")\",\"from\":\"$from\",\"result\":\"$res\",\"seconds\":$secs}"
        done
        printf '{"event":"result","swarm":"%s","image":"%s","xcesp_version":"%s","result":"%s","pinned":%s,"devices":[%s]}\n' \
            "$SWARM" "$img" "$ver" "$result" "$pinned" "$out"
    else
        echo "upgrade of $SWARM to $img (XCESP $ver): $result$( [ "$pinned" = true ] && echo ", now the swarm's image")"
    fi
    [ "$failed" = 0 ]
}

cmd_down() {
    need_engine
    local nodes; nodes=$(existing_nodes)
    [ -n "$nodes" ] || { echo "swarm $SWARM: no devices"; return 0; }
    echo "stopping $(echo "$nodes" | wc -l) devices of $SWARM"
    echo "$nodes" | for_nodes_parallel stop_node
}

# ------------------------------------------------------------------ scale
# Memory size "512m", "1g", "123.4MB", "1.2GiB" -> MiB (integer); "" if unknown.
to_mib() {
    awk -v v="$1" 'BEGIN {
        if (!match(v, /^[0-9.]+/)) exit
        n = substr(v, 1, RLENGTH) + 0; u = tolower(substr(v, RLENGTH + 1))
        f["b"] = 1 / 1048576; f[""] = 1
        f["k"] = 1 / 1024;  f["kib"] = 1 / 1024;  f["kb"] = 1e3 / 1048576
        f["m"] = 1;         f["mib"] = 1;         f["mb"] = 1e6 / 1048576
        f["g"] = 1024;      f["gib"] = 1024;      f["gb"] = 1e9 / 1048576
        f["t"] = 1048576;   f["tib"] = 1048576;   f["tb"] = 1e12 / 1048576
        if (!(u in f)) exit
        printf "%d\n", n * f[u] + 0.5 }'
}
# Memory one more device needs, in MiB: the MEMORY limit, else the mean use
# of the running devices of the swarm but at least 512 (podman stats can
# report far less than a device needs once its services start), else 1024.
device_mem_mib() {
    local m
    [ -n "$MEMORY" ] && m=$(to_mib "$MEMORY") && [ -n "$m" ] && { echo "$m"; return; }
    m=$("$ENGINE" stats --no-stream --format '{{.Name}} {{.MemUsage}}' 2>/dev/null \
        | awk -v p="xsw-$SWARM-" 'index($1, p) == 1 { print $2 }' \
        | while read -r u; do to_mib "$u"; done | awk 'NF { s += $1; n++ } END { if (n) printf "%d\n", s / n }')
    m=${m:-1024}
    [ "$m" -ge 512 ] || m=512
    echo "$m"
}
# Refusal of a scale request by the swarm's state (checked under the lock):
# exit 2, one line, nothing changed.
scale_refuse() { echo "xcesp-swarm: scale: $*" >&2; exit 2; }

# scale <swarm> <N>|+<k>|-<k> [--expect <nodes>] [--max <nodes>] [--min-free <MiB>]
#       [--fresh] [--purge] [--wait] [--timeout <sec>] [--json]
# A relative step adds devices after the highest one or removes the highest
# ones; devices are never taken out of the middle.  One scale per swarm at a
# time (lock), and --expect makes it compare-and-set: refused unless NODES
# is still the value the caller saw.  --fresh: a device being added starts
# from an empty state dir (state kept by an earlier scale-down is deleted),
# so it is seeded again and gets new SSH host keys and a new instance
# identity.  --purge: the state of removed devices is deleted.  --wait: wait
# until the added devices are up (first start done, SSH host keys written).
# The inventory is rewritten before scale returns.
cmd_scale() {
    local spec="${1:-}" expect="" max="" minfree="" fresh=0 purge=0 wait=0 tmo=180 json=0
    [ -n "$spec" ] || die "usage: scale <swarm> <N>|+<k>|-<k> [--expect <nodes>] [--max <nodes>] [--min-free <MiB>] [--fresh] [--purge] [--wait] [--timeout <sec>] [--json]"
    shift
    while [ $# -gt 0 ]; do
        case "$1" in
            --expect)   expect="${2:-}"; shift 2 || die "scale: --expect needs a number" ;;
            --max)      max="${2:-}"; shift 2 || die "scale: --max needs a number" ;;
            --min-free) minfree="${2:-}"; shift 2 || die "scale: --min-free needs MiB" ;;
            --timeout)  tmo="${2:-}"; shift 2 || die "scale: --timeout needs seconds" ;;
            --fresh) fresh=1; shift ;;
            --purge) purge=1; shift ;;
            --wait)  wait=1; shift ;;
            --json)  json=1; shift ;;
            *) die "scale: unknown option $1" ;;
        esac
    done
    [[ "$spec" =~ ^[+-]?[0-9]{1,3}$ ]] || die "scale: count must be N, +k or -k"
    [ -z "$expect" ] || [[ "$expect" =~ ^[0-9]{1,3}$ ]] || die "scale: bad --expect"
    [ -z "$max" ] || [[ "$max" =~ ^[0-9]{1,3}$ ]] || die "scale: bad --max"
    [ -z "$minfree" ] || [[ "$minfree" =~ ^[0-9]{1,7}$ ]] || die "scale: bad --min-free"
    [[ "$tmo" =~ ^[0-9]+$ ]] && [ "$tmo" -ge 10 ] && [ "$tmo" -le 3600 ] || die "scale: --timeout must be 10..3600"
    need_engine
    mkdir -p "$STATE_DIR"
    exec 8>"$STATE_DIR/.scale.lock"
    flock -w 120 8 || scale_refuse "another scale of $SWARM is running"
    # NODES as it is now, under the lock.
    load_conf "$SWARM"
    local from="$NODES" to
    case "$spec" in
        +*) to=$(( from + 10#${spec#+} )) ;;
        -*) to=$(( from - 10#${spec#-} )) ;;
        *)  to=$(( 10#$spec )) ;;
    esac
    [ -z "$expect" ] || [ "$expect" = "$from" ] \
        || scale_refuse "$SWARM has $from devices, not $expect (--expect): nothing changed"
    local lim=$(( MAX_NODES < 999 ? MAX_NODES : 999 ))
    [ -z "$max" ] || [ "$max" -ge "$lim" ] || lim=$max
    [ "$to" -ge 1 ] || scale_refuse "$SWARM would have $to devices (at least 1)"
    # The ceiling limits growth only: a swarm above it may still shrink.
    [ "$to" -le "$from" ] || [ "$to" -le "$lim" ] || scale_refuse "$SWARM would have $to devices (at most $lim)"
    local t0 added=() removed=() left=() i result=done rc=0
    t0=$(date +%s%N)
    # From here on NODES may change: whatever happens, the inventory files
    # match NODES and the containers when scale returns.
    trap 'write_inventory >/dev/null 2>&1 || true' EXIT
    if [ "$to" -gt "$from" ]; then
        "$ENGINE" image exists "$IMAGE" || scale_refuse "image $IMAGE not loaded"
        if [ -n "$minfree" ]; then
            local avail per need
            avail=$(awk '/MemAvailable/ {print int($2 / 1024)}' /proc/meminfo)
            per=$(device_mem_mib)
            need=$(( (to - from) * per ))
            [ $(( avail - need )) -ge "$minfree" ] \
                || scale_refuse "host memory: ${avail} MiB available, $((to - from)) device(s) need ~${need} MiB, ${minfree} MiB must stay free"
        fi
        for ((i = from + 1; i <= to; i++)); do added+=("$i"); done
        for i in "${added[@]}"; do
            # A container left above NODES (an interrupted scale) is replaced.
            ctr_exists "$(cname "$i")" && remove_node "$i"
            if [ "$fresh" = 1 ] && [ -e "$STATE_DIR/$(hname "$i")" ]; then
                as_ns rm -rf -- "$STATE_DIR/$(hname "$i")"
            fi
        done
        set_nodes "$to"
        ensure_networks >&2
        local since; since=$(date +%s)
        # 8>&-: conmon outlives us and must not hold the scale lock.
        if ! printf '%s\n' "${added[@]}" | for_nodes_parallel start_node 8>&-; then
            # All or nothing: the new devices are removed again, NODES restored.
            printf '%s\n' "${added[@]}" | for_nodes_parallel remove_node 2>/dev/null || true
            if [ "$fresh" = 1 ]; then
                for i in "${added[@]}"; do as_ns rm -rf -- "$STATE_DIR/$(hname "$i")"; done
            fi
            set_nodes "$from"; write_inventory
            die "scale: devices not created, $SWARM back to $from devices"
        fi
        write_inventory
        result=started
        if [ "$wait" = 1 ]; then
            result=up
            local deadline=$(( $(date +%s) + tmo )) remain
            for i in "${added[@]}"; do
                remain=$(( deadline - $(date +%s) )); [ "$remain" -ge 1 ] || remain=1
                wait_up "$i" "$IMAGE" "$remain" "$since" || { result=timeout; rc=1; }
            done
            write_inventory   # now with the SSH host keys
        fi
    elif [ "$to" -lt "$from" ]; then
        local gone=()
        for ((i = from; i > to; i--)); do gone+=("$i"); done
        set_nodes "$to"
        result=removed
        for i in "${gone[@]}"; do
            if ctr_exists "$(cname "$i")" && ! remove_node "$i"; then
                # Still there: keep its state; `up` lists it as above NODES.
                left+=("$i"); result=failed; rc=1; continue
            fi
            removed+=("$i")
            if [ "$purge" = 1 ] && [ -e "$STATE_DIR/$(hname "$i")" ]; then
                as_ns rm -rf -- "$STATE_DIR/$(hname "$i")" || { result=failed; rc=1; }
            fi
        done
        write_inventory
    fi
    # Old form (absolute N, no flags): also start devices 1..N that are down
    # and remove containers above N, as before.
    if [[ "$spec" =~ ^[0-9]+$ ]] && [ "$fresh$purge$wait" = 000 ]; then
        cmd_up >&2 8>&- || rc=1
        local extra; extra=$(existing_nodes | awk -v n="$NODES" '$1 > n')
        if [ -n "$extra" ]; then
            echo "removing devices above $NODES (state kept in $STATE_DIR)" >&2
            echo "$extra" | for_nodes_parallel remove_node || rc=1
            write_inventory
        fi
    fi
    local secs; secs=$(awk -v a="$t0" -v b="$(date +%s%N)" 'BEGIN { printf "%.1f", (b - a) / 1e9 }')
    local na="" nr="" nl="" sep=""
    for i in "${added[@]}"; do na+="$sep\"$(hname "$i")\""; sep=","; done; sep=""
    for i in "${removed[@]}"; do nr+="$sep\"$(hname "$i")\""; sep=","; done; sep=""
    for i in "${left[@]}"; do nl+="$sep\"$(hname "$i")\""; sep=","; done
    if [ "$json" = 1 ]; then
        printf '{"swarm":"%s","from":%s,"nodes":%s,"added":[%s],"removed":[%s],"result":"%s","seconds":%s,"left":[%s]}\n' \
            "$SWARM" "$from" "$NODES" "$na" "$nr" "$result" "$secs" "$nl"
    else
        echo "swarm $SWARM: $from -> $NODES devices${added:+, added ${na//\"/}}${removed:+, removed ${nr//\"/}}${left:+, NOT removed ${nl//\"/}} ($result after ${secs} s)"
    fi
    return $rc
}

cmd_destroy() {
    local purge=0 yes=0
    while [ $# -gt 0 ]; do
        case "$1" in --purge) purge=1 ;; --yes|-y) yes=1 ;; *) die "destroy: unknown option $1" ;; esac
        shift
    done
    need_engine
    if [ "$yes" = 0 ]; then
        local what="containers and networks"; [ "$purge" = 1 ] && what="$what AND state ($STATE_DIR)"
        read -r -p "destroy swarm $SWARM: remove $what? [y/N] " a
        [ "$a" = y ] || [ "$a" = Y ] || die "aborted"
    fi
    local nodes; nodes=$(existing_nodes)
    [ -n "$nodes" ] && { echo "removing $(echo "$nodes" | wc -l) devices"; echo "$nodes" | for_nodes_parallel remove_node || true; }
    remove_networks
    if [ "$purge" = 1 ] && [ -d "$STATE_DIR" ]; then
        # files inside belong to the container's users; podman unshare for rootless
        if [ "$ROOT" = 1 ]; then rm -rf "$STATE_DIR"; else "$ENGINE" unshare rm -rf "$STATE_DIR"; fi
        echo "state $STATE_DIR deleted"
    fi
}

cmd_status() {
    need_engine
    collect_status
    local bad=0; [ "${1:-}" = --problems ] && bad=1
    print_status "$bad" || true
}

cmd_health() {
    need_engine
    collect_status
    local i h bad=()
    for ((i = 1; i <= NODES; i++)); do
        h=$(node_health "$i"); [ "$h" = up ] || bad+=("$(hname "$i")=$h")
    done
    if [ "${#bad[@]}" = 0 ]; then echo "OK: swarm $SWARM, $NODES/$NODES devices up"; return 0; fi
    echo "FAIL: swarm $SWARM, $(( NODES - ${#bad[@]} ))/$NODES up; ${bad[*]:0:20}"
    return 1
}

cmd_monitor() {
    local iv=10 all=0
    while [ $# -gt 0 ]; do
        case "$1" in -i|--interval) iv="$2"; shift 2 ;; --all) all=1; shift ;; *) die "monitor: unknown option $1" ;; esac
    done
    need_engine
    mkdir -p "$STATE_DIR"
    local logf="$STATE_DIR/monitor.log" i h events=""
    declare -A prev=()
    trap 'echo; exit 0' INT TERM
    echo "$(ts) monitor started" >> "$logf"
    while :; do
        collect_status
        for ((i = 1; i <= ST_MAX; i++)); do
            h=$(node_health "$i")
            [ "$h" = missing ] && [ "$i" -gt "$NODES" ] && continue
            if [ -n "${prev[$i]:-}" ] && [ "${prev[$i]}" != "$h" ]; then
                echo "$(ts) $(hname "$i") ${prev[$i]} -> $h" >> "$logf"
            fi
            prev[$i]="$h"
        done
        { printf '\033[H\033[2J'
          echo "xcesp-swarm $SWARM — $(ts) — every ${iv}s (Ctrl-C to quit)   log: $logf"
          echo
          if [ "$all" = 1 ]; then print_status 0 || true; else print_status 1 || true; fi
          echo; echo "recent events:"; tail -8 "$logf" | sed 's/^/  /'; }
        sleep "$iv"
    done
}

# --- images (XNMS-INTERFACE §3.5, xNMS K2/K3) -------------------------------
# XCESP version of an image: label xcesp.version (images from 1.2.1-dev2),
# else /var/xcesp/mainsw/VERSION inside it (older images).
image_xcesp_version() {
    local v
    v=$("$ENGINE" image inspect -f '{{index .Labels "xcesp.version"}}' "$1" 2>/dev/null || true)
    [ -n "$v" ] && [ "$v" != "<no value>" ] || v=$(image_version "$1")
    echo "$v"
}
# "<swarm> <default:0|1> <dev> <dev>.." per swarm that uses image $1 (xcesp:<tag>).
image_users() {
    local img="$1" f
    for f in $(swarm_confs); do
        ( load_conf "$(basename "$f" .conf)" >/dev/null 2>&1 || exit 0
          local d devs="" def=0
          [ "$(echo "$IMAGE" | sed 's|^localhost/||')" = "$img" ] && def=1
          for d in $(existing_nodes); do
              [ "$(node_image "$d")" = "$img" ] && devs="$devs $(hname "$d")"
          done
          [ "$def" = 1 ] || [ -n "$devs" ] && echo "$SWARM $def$devs" ) || true
    done
}
# Loaded xcesp:<tag> image names (without localhost/), sorted by version.
xcesp_images() {
    "$ENGINE" images --format '{{.Repository}}:{{.Tag}}' 2>/dev/null \
        | sed 's|^localhost/||' | grep -E '^xcesp:[A-Za-z0-9._-]+$' | sort -u -t: -k2 -V || true
}
cmd_images() {
    local json=0
    case "${1:-}" in --json) json=1 ;; "") ;; *) die "usage: images [--json]" ;; esac
    [ -n "$ENGINE" ] && "$ENGINE" info >/dev/null 2>&1 || { echo "xcesp-swarm: podman is not available" >&2; exit 3; }
    local img id size created ver users line sw def devs
    [ "$json" = 1 ] || printf '%-22s %-14s %-12s %8s  %-20s %s\n' IMAGE XCESP ID SIZE-MB CREATED USED-BY
    for img in $(xcesp_images); do
        read -r id size created < <("$ENGINE" image inspect -f '{{.Id}} {{.Size}} {{.Created.UTC.Format "2006-01-02T15:04:05Z"}}' "$img")
        ver=$(image_xcesp_version "$img")
        users=$(image_users "$img")
        if [ "$json" = 1 ]; then
            local ub="" first=1
            while read -r sw def devs; do
                [ -n "$sw" ] || continue
                local dl="" x
                for x in $devs; do dl="$dl${dl:+,}\"$x\""; done
                ub="$ub${ub:+,}{\"swarm\":\"$sw\",\"default\":$([ "$def" = 1 ] && echo true || echo false),\"devices\":[$dl]}"
            done <<< "$users"
            printf '{"image":"%s","tag":"%s","xcesp_version":"%s","image_id":"%s","size_bytes":%s,"created":"%s","used_by":[%s]}\n' \
                "$img" "${img#xcesp:}" "$ver" "${id:0:12}" "${size:-0}" "$created" "$ub"
        else
            local u=""
            while read -r sw def devs; do
                [ -n "$sw" ] || continue
                u="$u${u:+; }$sw($(echo $devs | wc -w)$([ "$def" = 1 ] && echo ",default"))"
            done <<< "$users"
            printf '%-22s %-14s %-12s %8s  %-20s %s\n' "$img" "${ver:-?}" "${id:0:12}" "$(( ${size:-0} / 1048576 ))" "$created" "${u:--}"
        fi
    done
}

image_refuse() { echo "xcesp-swarm: image $IMG_SUB: $*" >&2; exit 1; }
# Result line for image load/remove.
image_result() {   # $1 = json flag, $2 = action, $3 = image, $4 = version, $5 = id, $6 = text
    if [ "$1" = 1 ]; then
        printf '{"result":"ok","action":"%s","image":"%s","tag":"%s","xcesp_version":"%s","image_id":"%s"}\n' \
            "$2" "$3" "${3#xcesp:}" "$4" "$5"
    else
        echo "$6"
    fi
}
cmd_image() {
    IMG_SUB="${1:-}"; shift || true
    [ -n "$ENGINE" ] && "$ENGINE" info >/dev/null 2>&1 || { echo "xcesp-swarm: podman is not available" >&2; exit 3; }
    case "$IMG_SUB" in
    load)
        local file="" sum="" json=0
        while [ $# -gt 0 ]; do
            case "$1" in
                --sha256) sum="${2:-}"; shift 2 || { echo "usage: image load <file> --sha256 <hex> [--json]" >&2; exit 2; } ;;
                --json)   json=1; shift ;;
                -*)       echo "xcesp-swarm: image load: unknown option $1" >&2; exit 2 ;;
                *)        [ -z "$file" ] || { echo "xcesp-swarm: image load: one file only" >&2; exit 2; }; file="$1"; shift ;;
            esac
        done
        [ -n "$file" ] && [[ "$sum" =~ ^[0-9a-fA-F]{64}$ ]] \
            || { echo "usage: image load <file> --sha256 <64 hex> [--json]" >&2; exit 2; }
        [ -f "$file" ] && [ ! -L "$file" ] || image_refuse "$file is not a regular file"
        local got; got=$(sha256sum "$file" | cut -d' ' -f1)
        [ "$got" = "${sum,,}" ] || image_refuse "sha256 mismatch: file is $got"
        # Look inside before loading: exactly one image, tagged xcesp:<tag>.
        local man tags id
        man=$(tar -xOf "$file" manifest.json 2>/dev/null) || image_refuse "not an image archive (no manifest.json)"
        tags=$(echo "$man" | grep -o '"RepoTags":\[[^]]*\]' | grep -o '"[^"]*"' | sed -n '2,$p' | tr -d '"' | sed 's|^localhost/||')
        [ "$(echo "$man" | grep -o '"Config":' | wc -l)" = 1 ] || image_refuse "the archive holds more than one image"
        [ "$(echo "$tags" | grep -c .)" = 1 ] && [[ "$tags" =~ ^xcesp:[A-Za-z0-9._-]+$ ]] \
            || image_refuse "the archive is not one xcesp:<tag> image (tags: ${tags:-none})"
        id=$(echo "$man" | grep -o '"Config":"[^"]*"' | grep -o '[0-9a-f]\{64\}' | head -1)
        if "$ENGINE" image exists "$tags"; then
            local cur; cur=$("$ENGINE" image inspect -f '{{.Id}}' "$tags")
            [ "$cur" = "$id" ] || image_refuse "$tags is already loaded with another image (${cur:0:12}): image remove ${tags#xcesp:} first"
            image_result "$json" already-loaded "$tags" "$(image_xcesp_version "$tags")" "${cur:0:12}" "$tags already loaded (${cur:0:12})"
            return 0
        fi
        "$ENGINE" load -q -i "$file" >/dev/null || image_refuse "podman load failed"
        local ver; ver=$(image_xcesp_version "$tags")
        if [ -z "$ver" ]; then
            "$ENGINE" rmi "$tags" >/dev/null 2>&1 || true
            image_refuse "$tags is not an XCESP image (no xcesp.version label, no /var/xcesp/mainsw/VERSION): removed again"
        fi
        image_result "$json" loaded "$tags" "$ver" "${id:0:12}" "loaded $tags (XCESP $ver, ${id:0:12})"
        ;;
    remove)
        local tag="${1:-}" json=0
        [ "${2:-}" = --json ] && json=1
        [[ "$tag" =~ ^[A-Za-z0-9._-]+$ ]] && [ $# -le 2 ] || { echo "usage: image remove <tag> [--json]" >&2; exit 2; }
        local img="xcesp:$tag"
        "$ENGINE" image exists "$img" || image_refuse "$img is not loaded"
        local users; users=$(image_users "$img")
        [ -z "$users" ] || image_refuse "$img is in use: $(echo "$users" | awk '{printf "%s%s(%d%s)", (NR>1?"; ":""), $1, NF-2, ($2==1?",default":"")}')"
        local ver id; ver=$(image_xcesp_version "$img"); id=$("$ENGINE" image inspect -f '{{.Id}}' "$img")
        "$ENGINE" rmi "$img" >/dev/null || image_refuse "podman rmi failed"
        image_result "$json" removed "$img" "$ver" "${id:0:12}" "removed $img (XCESP $ver)"
        ;;
    *) echo "usage: image load <file> --sha256 <hex> [--json] | image remove <tag> [--json]" >&2; exit 2 ;;
    esac
}

cmd_list() {
    need_engine
    local f s n run
    printf '%-12s %-4s %-7s %-8s %-18s %s\n' SWARM ID DEVICES RUNNING MGMT-SUBNET IMAGE
    local confs; confs=$(swarm_confs)
    [ -n "$confs" ] || { echo "(no swarms defined in $ETC)"; return 0; }
    for f in $confs; do
        s=$(basename "$f" .conf)
        ( load_conf "$s"
          run=$("$ENGINE" ps --filter "label=xcesp.swarm=$SWARM" --format '{{.Names}}' 2>/dev/null | wc -l)
          printf '%-12s %-4s %-7s %-8s %-18s %s\n' "$SWARM" "$SWARM_ID" "$NODES" "$run" "$MGMT_SUBNET" "$IMAGE" ) || true
    done
}

cmd_preflight() {
    local ok=1 v
    [ "$ROOT" = 1 ] || { warn "not root: rootless devices are not reachable from the host on the mgmt network"; ok=0; }
    [ -n "$ENGINE" ] || { warn "podman not installed"; ok=0; }
    chk() {   # sysctl, minimum
        v=$(sysctl -n "$1" 2>/dev/null || echo "")
        if [ -n "$v" ] && [ "$v" -lt "$2" ]; then warn "sysctl $1=$v, recommended >= $2"; ok=0; fi
    }
    chk fs.inotify.max_user_instances 8192
    chk fs.inotify.max_user_watches 524288
    chk net.ipv4.neigh.default.gc_thresh3 8192
    chk net.ipv6.neigh.default.gc_thresh3 8192
    chk kernel.pid_max 4194304
    chk fs.file-max 1000000
    chk net.netfilter.nf_conntrack_max 262144
    v=$(sysctl -n net.bridge.bridge-nf-call-iptables 2>/dev/null || echo 0)
    [ "$v" = 1 ] && { warn "net.bridge.bridge-nf-call-iptables=1: traffic on net1/net2 goes through host iptables (set it to 0)"; ok=0; }
    if [ -n "${1:-}" ]; then
        load_conf "$1"
        "$ENGINE" image exists "$IMAGE" || { warn "image $IMAGE not loaded"; ok=0; }
        local avail; avail=$(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo)
        echo "swarm $SWARM: $NODES devices; host memory available ${avail} MiB (~$(( avail / NODES )) MiB per device)"
        [ -n "$MEMORY" ] || echo "  tip: measure one device with 'xcesp-swarm status' and set MEMORY to cap each one"
    fi
    if [ "$ok" = 1 ]; then echo "preflight OK"; else
        echo "fix: /etc/sysctl.d/90-xcesp-swarm.conf with the recommended values, then sysctl --system"; fi
}

cmd_install() {
    [ "$ROOT" = 1 ] || die "install: run as root"
    install -m 0755 "$SELF" /usr/local/sbin/xcesp-swarm
    cat > /etc/systemd/system/xcesp-swarm@.service <<'EOF'
[Unit]
Description=XCESP swarm %i (xcesp-swarm)
Wants=network-online.target
After=network-online.target podman.socket

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/xcesp-swarm up %i
ExecStop=/usr/local/sbin/xcesp-swarm down %i
TimeoutStartSec=0
TimeoutStopSec=900

[Install]
WantedBy=multi-user.target
EOF
    mkdir -p "$ETC" "$SHOME"
    install -d -m 0755 -o root -g root "$ETC/seeds"
    install -d -m 0700 -o root -g root "$ETC/keys"
    systemctl daemon-reload
    echo "installed /usr/local/sbin/xcesp-swarm and xcesp-swarm@.service"
    echo "  boot start: systemctl enable --now xcesp-swarm@<swarm>"
    install_delegate
}

# Delegation to group xnms (contract §3.1): root wrapper + sudoers rule +
# delegate.conf (kept when it exists; a new one delegates nothing).
install_delegate() {
    local src; src="$(dirname "$SELF")/xcesp-swarm-delegate.sh"
    if [ ! -f "$src" ]; then
        warn "$src not found: xcesp-swarm-delegate not installed (run install from the xcesppkg/swarm checkout)"
        return 0
    fi
    install -m 0755 -o root -g root "$src" /usr/local/sbin/xcesp-swarm-delegate
    local tmp; tmp=$(mktemp)
    cat > "$tmp" <<'EOF'
# xcesp-swarm: group xnms may run the delegate only (XNMS-INTERFACE.md §3.1)
%xnms ALL=(root) NOPASSWD: /usr/local/sbin/xcesp-swarm-delegate
EOF
    if visudo -cqf "$tmp"; then
        install -m 0440 -o root -g root "$tmp" /etc/sudoers.d/xcesp-swarm
    else
        warn "sudoers rule did not validate: /etc/sudoers.d/xcesp-swarm not written"
    fi
    rm -f "$tmp"
    if [ ! -f "$ETC/delegate.conf" ]; then
        cat > "$ETC/delegate.conf" <<'EOF'
# xcesp-swarm-delegate: swarms that group xnms may reset / restart / read
# (status, health, inventory, list, show).  Space separated, e.g. "twins".
# The preprod swarm is managed like field nodes: do not list it.
DELEGATE_SWARMS=""
# Sandboxes (XNMS-INTERFACE §3.2): group xnms may create / destroy swarms
# named sbx-<name>.  Empty SANDBOX_SEED_ROOT = disabled.  Example:
#   SANDBOX_SEED_ROOT="/var/lib/xnms/sandboxes"   seed dirs must be below it
#   SANDBOX_IDS="40-55"                           ids (mgmt 10.<200+id>.0.0/16)
#   SANDBOX_MAX_NODES=20                          devices per sandbox
#   SANDBOX_MAX_TOTAL=30                          devices over all sandboxes
SANDBOX_SEED_ROOT=""
SANDBOX_IDS="40-55"
SANDBOX_MAX_NODES=20
SANDBOX_MAX_TOTAL=30
# Scaling (XNMS-INTERFACE §3.3): group xnms may add or remove devices at the
# end of these swarms ("preprod twins"), one step at a time.  Empty = none.
#   SCALE_MAX_NODES=60      most devices a scaled swarm may have (required)
#   SCALE_MAX_STEP=1        most devices per call; above 1 needs --expect
#   SCALE_MIN_FREE_MB=2048  host memory that must stay available after adding
SCALE_SWARMS=""
SCALE_MAX_NODES=60
SCALE_MAX_STEP=1
SCALE_MIN_FREE_MB=2048
# Upgrades (XNMS-INTERFACE §3.4): group xnms may move devices of these swarms
# to another loaded image ("preprod twins").  Empty = none.
UPGRADE_SWARMS=""
# Image load/remove (XNMS-INTERFACE §3.5): image tars xNMS may load must lie
# below this directory ("/var/lib/xnms/images").  Empty = refused.
IMAGE_LOAD_ROOT=""
# Licence files (XNMS-INTERFACE §6.3): files for license-id --import,
# license-codes --set and reset --license-from must lie below this directory
# ("/var/lib/xnms/licenses").  Empty = refused.
LICENSE_ROOT=""
EOF
        chmod 0644 "$ETC/delegate.conf"
    elif ! grep -q '^[[:space:]]*SCALE_SWARMS' "$ETC/delegate.conf"; then
        echo "  note: $ETC/delegate.conf has no SCALE_* keys: scale is not delegated (XNMS-INTERFACE §3.3)"
    fi
    grep -q '^[[:space:]]*UPGRADE_SWARMS' "$ETC/delegate.conf" \
        || echo "  note: $ETC/delegate.conf has no UPGRADE_SWARMS key: upgrade is not delegated (XNMS-INTERFACE §3.4)"
    grep -q '^[[:space:]]*IMAGE_LOAD_ROOT' "$ETC/delegate.conf" \
        || echo "  note: $ETC/delegate.conf has no IMAGE_LOAD_ROOT key: image load/remove are not delegated (XNMS-INTERFACE §3.5)"
    grep -q '^[[:space:]]*LICENSE_ROOT' "$ETC/delegate.conf" \
        || echo "  note: $ETC/delegate.conf has no LICENSE_ROOT key: license-id --import, license-codes --set and reset --license-from are refused (XNMS-INTERFACE §6.3)"
    echo "installed /usr/local/sbin/xcesp-swarm-delegate and /etc/sudoers.d/xcesp-swarm"
    echo "  delegated swarms: $(sed -n 's/^DELEGATE_SWARMS=//p' "$ETC/delegate.conf") ($ETC/delegate.conf)"
    getent group xnms >/dev/null || warn "group xnms does not exist yet (groupadd xnms; usermod -aG xnms <xnms user>)"
}

# Install device $1's key on the running device (secrets-key install, the
# key on stdin; PASS = secrets-key lab).  Prints "<result> <kid>" with
# result installed | unchanged | none; returns 1 (reason on stderr) on failure.
install_key() {
    local i="$1" c kf out rc=0
    c=$(cname "$i"); kf=$(effective_key "$i")
    [ -n "$kf" ] || { echo "none -"; return 0; }
    key_file_ok "$kf" || return 1
    if [ "$(head -n1 "$kf" | tr -d '\r')" = PASS ]; then
        out=$("$ENGINE" exec "$c" xcespcli -c "secrets-key lab" 2>&1) || rc=$?
    else
        out=$(head -n1 "$kf" | tr -d '\r' | "$ENGINE" exec -i "$c" xcespcli -c "secrets-key install" 2>&1) || rc=$?
    fi
    if [ "$rc" = 0 ]; then echo "installed $(key_kid "$kf")"
    elif grep -q "already the active key" <<< "$out"; then echo "unchanged $(key_kid "$kf")"
    else echo "$(echo "$out" | tr '\n' ' ')" >&2; return 1; fi
}

# secrets-key <swarm> [<dev>|all] [--json]: install each device's key on the
# running devices; the device keeps its state (running and startup configs
# are re-encrypted in place).  Exit 0 when no device failed.
cmd_secrets_key() {
    local target=all json=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --json) json=1; shift ;;
            -*) die "secrets-key: unknown option $1" ;;
            *) target="$1"; shift ;;
        esac
    done
    need_engine
    local nodes i res kid err out fail=0 any=0
    if [ "$target" = all ]; then nodes=$(existing_nodes); else nodes=$(node_arg "$target"); fi
    for i in $nodes; do
        if [ -n "$(effective_key "$i")" ]; then any=1; fi
    done
    [ "$any" = 1 ] || die "secrets-key: no key for $SWARM (set FLEET_KEY, or a seed fleet.key)"
    for i in $nodes; do
        if [ "$("$ENGINE" container inspect -f '{{.State.Running}}' "$(cname "$i")" 2>/dev/null)" != true ]; then
            res=failed; kid=-; err="device not running"
        elif out=$(install_key "$i" 2>"$STATE_DIR/.sk.err"); then
            read -r res kid <<< "$out"; err=""
        else
            res=failed; kid=-; err=$(cat "$STATE_DIR/.sk.err")
        fi
        rm -f "$STATE_DIR/.sk.err"
        if [ "$res" = failed ]; then fail=1; fi
        if [ "$json" = 1 ]; then
            printf '{"device":"%s","result":"%s","kid":"%s"%s}\n' "$(hname "$i")" "$res" "$kid" \
                "$( [ -n "$err" ] && printf ',"error":"%s"' "$(printf '%s' "$err" | tr -d '"\\' | tr '\n' ' ')")"
        else
            printf '%-20s %-10s %s%s\n' "$(hname "$i")" "$res" "$kid" "${err:+  $err}"
        fi
    done
    [ "$fail" = 0 ]
}

cmd_exec() {
    local target="${1:-}"; shift || true
    [ "${1:-}" = -- ] && shift
    [ $# -gt 0 ] || die "usage: exec <swarm> <dev>|all -- <cmd...>"
    need_engine
    if [ "$target" = all ]; then
        local i
        for i in $(existing_nodes); do
            [ "$("$ENGINE" container inspect -f '{{.State.Running}}' "$(cname "$i")")" = true ] || continue
            echo "=== $(hname "$i")"
            "$ENGINE" exec "$(cname "$i")" "$@" || echo "(exit $?)"
        done
    else
        exec "$ENGINE" exec "$(cname "$(node_arg "$target")")" "$@"
    fi
}

# ------------------------------------------------- licensing (4.11.0, §6.3)
# The swarm identity is 64 random hex digits, root-only in
# $ETC/<swarm>.license-id.  A device gets H = sha256(identity:swarm) as
# license/swarm.in in its kept state; xcespserver seals it (swarm.id) and
# deletes the input.  Licence key = sha256("xcesp-swarm-mac:" H), first 12
# hex digits: the same on every device.  Swarm-wide codes:
# $ETC/<swarm>.license-codes -> license/codes on every device.
LIC_DIR_CTR=/var/lib/xcesp/license
lic_id_file()    { echo "$ETC/$SWARM.license-id"; }
lic_codes_file() { echo "$ETC/$SWARM.license-codes"; }
lic_id() {
    local v; v=$(head -n1 "$(lic_id_file)" 2>/dev/null | tr -d '\r\n' | tr 'A-F' 'a-f')
    [[ "$v" =~ ^[0-9a-f]{64}$ ]] && echo "$v"
}
# Create the identity when the swarm has none (init, up, upgrade, scale, reset).
lic_ensure_id() {
    [ -n "$(lic_id)" ] && return 0
    local f tmp; f=$(lic_id_file)
    [ ! -s "$f" ] || die "$f is damaged (not 64 hex digits): restore it (license-id --import) or remove it for a new key"
    mkdir -p "$ETC"
    tmp=$(mktemp "$ETC/.$SWARM.license-id.XXXXXX")
    od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > "$tmp"; echo >> "$tmp"
    chmod 0600 "$tmp" && mv -f "$tmp" "$f"
    warn "$SWARM: new licence identity (key $(lic_key)); keep $f in the host backup"
}
lic_hash() { printf '%s:%s' "$(lic_id)" "$SWARM" | sha256sum | cut -c1-64; }
lic_key()  { printf 'xcesp-swarm-mac:%s' "$(lic_hash)" | sha256sum | cut -c1-12; }
lic_codes() { [ -f "$(lic_codes_file)" ] && grep -E '^[0-9A-F]{40}$' "$(lic_codes_file)" || true; }

# Write stdin as license/<name> (mode $3) of device $1: through the running
# container (owner xcesp), else into the state dir (the entrypoint sets the
# owner at start).
lic_put() {
    local i="$1" name="$2" mode="$3" c st
    c=$(cname "$i"); st="$STATE_DIR/$(hname "$i")"
    if [ "$("$ENGINE" container inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" = true ]; then
        "$ENGINE" exec -i "$c" sh -c 'd='"$LIC_DIR_CTR"'; install -d -m 0770 -o xcesp -g xcesp "$d" &&
            umask 077 && cat > "$d/.$1.tmp" && chown xcesp:xcesp "$d/.$1.tmp" &&
            chmod "$2" "$d/.$1.tmp" && mv -f "$d/.$1.tmp" "$d/$1"' sh "$name" "$mode"
    else
        mkdir -p "$st/lib"
        as_ns sh -c 'mkdir -p "$1" && umask 077 && cat > "$1/.$2.tmp" && chmod "$3" "$1/.$2.tmp" &&
            mv -f "$1/.$2.tmp" "$1/$2"' sh "$st/lib/license" "$name" "$mode"
    fi
}
# Bring device $1's identity and codes up to date (before it starts, and when
# they change).  swarm.in only when the identity is new for the device.
lic_place() {
    local i="$1" st h mark
    lic_ensure_id
    st="$STATE_DIR/$(hname "$i")"; mkdir -p "$st"
    h=$(lic_hash); mark=$(printf 'mark:%s' "$h" | sha256sum | cut -c1-16)
    if [ "$(cat "$st/license.mark" 2>/dev/null)" != "$mark" ]; then
        printf '%s\n' "$h" | lic_put "$i" swarm.in 0600 || return 1
        echo "$mark" > "$st/license.mark"
    fi
    lic_codes | lic_put "$i" codes 0644
}

lic_refuse() { if [ "${json:-0}" = 1 ]; then printf '{"result":"refused","error":"%s"}\n' "$(printf '%s' "$*" | tr -d '"\\')"; fi; die "$*"; }

cmd_license_id() {
    local mode=show file="" force=0 json=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --export) mode=export; shift ;;
            --import) mode=import; file="${2:-}"; shift 2 || lic_refuse "license-id: --import needs a file" ;;
            --force)  force=1; shift ;;
            --json)   json=1; shift ;;
            *) lic_refuse "license-id: unknown option $1" ;;
        esac
    done
    case "$mode" in
        show)
            lic_ensure_id
            if [ "$json" = 1 ]; then printf '{"swarm":"%s","key":"%s"}\n' "$SWARM" "$(lic_key)"; else lic_key; fi ;;
        export)
            lic_ensure_id
            printf '{"swarm":"%s","license_id":"%s","key":"%s"}\n' "$SWARM" "$(lic_id)" "$(lic_key)" ;;
        import)
            [ -f "$file" ] || lic_refuse "license-id: $file is not a file"
            local v
            v=$(head -c 4096 "$file" | tr -d ' \r\n\t' | sed -n 's/.*"license_id":"\([0-9a-fA-F]\{64\}\)".*/\1/p')
            [ -n "$v" ] || v=$(head -c 4096 "$file" | tr -d ' \r\n\t')
            v=$(printf '%s' "$v" | tr 'A-F' 'a-f')
            [[ "$v" =~ ^[0-9a-f]{64}$ ]] || lic_refuse "license-id: $file holds no identity (64 hex digits, or --export JSON)"
            local old; old=$(lic_id || true)
            if [ -n "$old" ] && [ "$old" != "$v" ] && [ "$force" = 0 ]; then
                lic_refuse "license-id: $SWARM already has another identity (key $(lic_key)); --force replaces it"
            fi
            local tmp; mkdir -p "$ETC"; tmp=$(mktemp "$ETC/.$SWARM.license-id.XXXXXX")
            printf '%s\n' "$v" > "$tmp"; chmod 0600 "$tmp"; mv -f "$tmp" "$(lic_id_file)"
            need_engine
            local i n=0
            for i in $(existing_nodes); do lic_place "$i" && n=$((n + 1)); done
            if [ "$json" = 1 ]; then
                printf '{"swarm":"%s","key":"%s","result":"imported","devices":%d}\n' "$SWARM" "$(lic_key)" "$n"
            else
                echo "$SWARM: identity imported, key $(lic_key) ($n existing devices updated)"
            fi ;;
    esac
}

cmd_license_codes() {
    local op="" arg="" json=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --set|--add|--remove) op="${1#--}"; arg="${2:-}"; shift 2 || lic_refuse "license-codes: $1 needs a value" ;;
            --list) op=list; shift ;;
            --json) json=1; shift ;;
            *) lic_refuse "license-codes: unknown option $1" ;;
        esac
    done
    [ -n "$op" ] || lic_refuse "usage: license-codes <swarm> --set <file> | --add <code> | --remove <code> | --list [--json]"
    [[ "$SWARM" =~ ^sbx- ]] && [ "$op" != list ] && lic_refuse "license-codes: sandboxes are not licensed"
    local f new; f=$(lic_codes_file)
    case "$op" in
        list) ;;
        set)
            [ -f "$arg" ] || lic_refuse "license-codes: $arg is not a file"
            new=$(head -c 65536 "$arg" | tr -d '\r' | sed 's/#.*//; s/[[:space:]]//g' | grep -v '^$' | tr 'a-f' 'A-F' || true)
            while read -r l; do
                [ -z "$l" ] || [[ "$l" =~ ^[0-9A-F]{40}$ ]] || lic_refuse "license-codes: '$l' is not a licence code (40 hex digits)"
            done <<< "$new" ;;
        add)
            arg=$(printf '%s' "$arg" | tr 'a-f' 'A-F')
            [[ "$arg" =~ ^[0-9A-F]{40}$ ]] || lic_refuse "license-codes: '$arg' is not a licence code (40 hex digits)"
            new=$( { lic_codes; echo "$arg"; } | awk 'NF && !seen[$0]++') ;;
        remove)
            arg=$(printf '%s' "$arg" | tr 'a-f' 'A-F')
            lic_codes | grep -qx "$arg" || lic_refuse "license-codes: $arg is not a code of $SWARM"
            new=$(lic_codes | grep -vx "$arg" || true) ;;
    esac
    local out="" i res n=0 fail=0
    if [ "$op" != list ]; then
        new=$(printf '%s\n' "$new" | awk 'NF && !seen[$0]++')
        mkdir -p "$ETC"; local tmp; tmp=$(mktemp "$ETC/.$SWARM.license-codes.XXXXXX")
        printf '%s\n' "$new" | grep -v '^$' > "$tmp" || true
        chmod 0644 "$tmp"; mv -f "$tmp" "$f"
        need_engine
        for i in $(existing_nodes); do
            if lic_place "$i" 2>/dev/null; then res=ok; n=$((n + 1)); else res=failed; fail=1; fi
            out+="${out:+,}{\"device\":\"$(hname "$i")\",\"result\":\"$res\"}"
        done
    fi
    local codes; codes=$(lic_codes)
    if [ "$json" = 1 ]; then
        local cj=""; local c
        for c in $codes; do cj+="${cj:+,}\"$c\""; done
        printf '{"swarm":"%s","key":"%s","codes":[%s]%s}\n' "$SWARM" "$(lic_ensure_id; lic_key)" "$cj" \
            "$( [ "$op" != list ] && printf ',"result":"%s","devices":[%s]' "$( [ "$fail" = 0 ] && echo done || echo failed)" "$out")"
    else
        [ "$op" = list ] || echo "$SWARM: $(printf '%s\n' "$codes" | grep -c . || true) codes, written to $n devices"
        [ -z "$codes" ] || printf '%s\n' "$codes"
    fi
    [ "$fail" = 0 ]
}

cmd_license_enforce() {
    local val="" json=0 tmo=300
    while [ $# -gt 0 ]; do
        case "$1" in
            true|false) val="$1"; shift ;;
            --json) json=1; shift ;;
            --timeout) tmo="${2:-}"; shift 2 || lic_refuse "license-enforce: --timeout needs seconds" ;;
            *) lic_refuse "license-enforce: unknown option $1" ;;
        esac
    done
    [ -n "$val" ] || lic_refuse "usage: license-enforce <swarm> true|false [--timeout <sec>] [--json]"
    [[ "$tmo" =~ ^[0-9]+$ ]] && [ "$tmo" -ge 30 ] && [ "$tmo" -le 3600 ] || lic_refuse "--timeout must be 30..3600"
    [[ "$SWARM" =~ ^sbx- ]] && lic_refuse "license-enforce: sandboxes always run with LICENSE_ENFORCE=false"
    need_engine
    mkdir -p "$STATE_DIR"
    exec 8>"$STATE_DIR/.scale.lock"
    flock -w 120 8 || lic_refuse "another scale or upgrade of $SWARM is running"
    if grep -q '^LICENSE_ENFORCE=' "$ETC/$SWARM.conf"; then
        sed -i "s|^LICENSE_ENFORCE=[a-z]*|LICENSE_ENFORCE=$val|" "$ETC/$SWARM.conf"
    else
        echo "LICENSE_ENFORCE=$val" >> "$ETC/$SWARM.conf"
    fi
    LICENSE_ENFORCE="$val"
    local list=($(existing_nodes)) rows=() i res secs t0 idx=0 total failed=0 img
    total=${#list[@]}
    for i in "${list[@]}"; do
        idx=$((idx + 1))
        [ "$json" = 1 ] && printf '{"event":"start","swarm":"%s","device":"%s","index":%d,"total":%d}\n' \
            "$SWARM" "$(hname "$i")" "$idx" "$total"
        t0=$(date +%s%N); res=up; img=$(node_image "$i")
        if ! set_license_enforce "$STATE_DIR/$(hname "$i")/cfg"; then res=failed
        elif [ "$("$ENGINE" container inspect -f '{{.State.Running}}' "$(cname "$i")" 2>/dev/null)" != true ]; then
            res=stopped        # applied at its next start
        elif ! restart_node "$i"; then res=failed
        elif ! wait_up "$i" "$img" "$tmo"; then res=timeout
        fi
        secs=$(awk -v a="$t0" -v b="$(date +%s%N)" 'BEGIN { printf "%.1f", (b - a) / 1e9 }')
        rows+=("$i|$res|$secs")
        case "$res" in up|stopped) ;; *) failed=$((failed + 1)) ;; esac
        if [ "$json" = 1 ]; then
            printf '{"event":"device","swarm":"%s","device":"%s","result":"%s","seconds":%s,"index":%d,"total":%d}\n' \
                "$SWARM" "$(hname "$i")" "$res" "$secs" "$idx" "$total"
        else
            echo "[$idx/$total] $(hname "$i"): $res after ${secs} s"
        fi
    done
    local result=done out="" r; [ "$failed" = 0 ] || result=failed
    if [ "$json" = 1 ]; then
        for r in "${rows[@]}"; do
            IFS='|' read -r i res secs <<< "$r"
            out+="${out:+,}{\"device\":\"$(hname "$i")\",\"result\":\"$res\",\"seconds\":$secs}"
        done
        printf '{"event":"result","swarm":"%s","license_enforce":%s,"result":"%s","devices":[%s]}\n' \
            "$SWARM" "$val" "$result" "$out"
    else
        echo "LICENSE_ENFORCE=$val on $SWARM: $result"
    fi
    [ "$failed" = 0 ]
}

# --------------------------------------------------------------------- main
cmd="${1:-help}"; shift || true
case "$cmd" in
    init)      cmd_init "$@" ;;
    up)        load_conf "${1:-}"; shift; cmd_up "$@" ;;
    down|stop) load_conf "${1:-}"; cmd_down ;;
    scale)     load_conf "${1:-}"; shift; cmd_scale "$@" ;;
    destroy)   load_conf "${1:-}"; shift; cmd_destroy "$@" ;;
    status)    load_conf "${1:-}"; shift; cmd_status "$@" ;;
    monitor)   load_conf "${1:-}"; shift; cmd_monitor "$@" ;;
    health)    load_conf "${1:-}"; cmd_health ;;
    inventory) load_conf "${1:-}"; shift; f=csv; [ "${1:-}" = --format ] && f="$2"; inventory "$f" ;;
    show)      load_conf "${1:-}"; echo "swarm $SWARM (id $SWARM_ID), $ETC/$SWARM.conf"; cmd_show_short ;;
    list)      cmd_list ;;
    images)    cmd_images "$@" ;;
    image)     cmd_image "$@" ;;
    preflight) cmd_preflight "$@" ;;
    install)   cmd_install ;;
    restart)   load_conf "${1:-}"; need_engine
               if [ -n "${2:-}" ]; then restart_node "$(node_arg "$2")"
               else existing_nodes | for_nodes_parallel restart_node; fi ;;
    cli)       load_conf "${1:-}"; need_engine; n=$(node_arg "${2:-}"); shift 2
               exec "$ENGINE" exec -it "$(cname "$n")" xcespcli "$@" ;;
    shell)     load_conf "${1:-}"; need_engine; exec "$ENGINE" exec -it "$(cname "$(node_arg "${2:-}")")" /bin/bash ;;
    log)       load_conf "${1:-}"; need_engine; n=$(node_arg "${2:-}"); shift 2
               exec "$ENGINE" logs "$@" "$(cname "$n")" ;;
    exec)      load_conf "${1:-}"; shift; cmd_exec "$@" ;;
    secrets-key) load_conf "${1:-}"; shift; cmd_secrets_key "$@" ;;
    reset)     load_conf "${1:-}"; shift; cmd_reset "$@" ;;
    recreate)  load_conf "${1:-}"; shift; cmd_recreate "$@" ;;
    upgrade)   load_conf "${1:-}"; shift; cmd_upgrade "$@" ;;
    license-id)      load_conf "${1:-}"; shift; cmd_license_id "$@" ;;
    license-codes)   load_conf "${1:-}"; shift; cmd_license_codes "$@" ;;
    license-enforce) load_conf "${1:-}"; shift; cmd_license_enforce "$@" ;;
    help|-h|--help) sed -n '2,/^set -euo/p' "$SELF" | sed '$d; s/^# \{0,1\}//' ;;
    *) die "unknown command '$cmd' (xcesp-swarm help)" ;;
esac

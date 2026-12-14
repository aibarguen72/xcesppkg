#!/bin/bash
# run-tests.sh — xcesp-radius-auth against radius-responder.py on 127.0.0.1
# (ikata-agents#104: Message-Authenticator, Blast-RADIUS CVE-2024-3596).
#
# Builds a test binary (-DXCESP_RADIUS_AUTH_TEST: config path from
# $XCESP_RADIUS_TEST_CONF, prints the role instead of exec'ing xcesp-login)
# and checks each case's exit code and output.  Run from the repo root:
# `make test-radius`.
set -u

here=$(cd "$(dirname "$0")" && pwd)
src="$here/../../scripts/xcesp-radius-auth.cpp"
tmp=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT

g++ -std=c++17 -O2 -Wall -Wextra -DXCESP_RADIUS_AUTH_TEST \
    -o "$tmp/xcesp-radius-auth" "$src" -lcrypto || exit 1

pass=0; fail=0

# run_case <name> <expected rc> <expected client output (grep -E)>
#          <expected responder line (grep -E), or ""> <conf extra line>
#          <client password> -- <responder args...>
run_case() {
    local name=$1 want_rc=$2 want_out=$3 want_srv=$4 conf_extra=$5 pw=$6
    shift 7
    rm -f "$tmp/port"
    python3 "$here/radius-responder.py" --port 0 --port-file "$tmp/port" \
        --secret s3cr3t --user alice --password pw "$@" > "$tmp/srv.log" 2>&1 &
    local srv=$!
    for _ in $(seq 50); do [ -s "$tmp/port" ] && break; sleep 0.1; done
    {
        echo "server 127.0.0.1:$(cat "$tmp/port")"
        echo "key s3cr3t"
        echo "timeout 1"
        echo "retransmits 0"
        [ -n "$conf_extra" ] && echo "$conf_extra"
    } > "$tmp/radius.conf"
    local out rc
    out=$(printf 'alice\n%s\n' "$pw" |
          XCESP_RADIUS_TEST_CONF="$tmp/radius.conf" "$tmp/xcesp-radius-auth" 2>&1)
    rc=$?
    kill "$srv" 2>/dev/null; wait "$srv" 2>/dev/null
    local ok=1
    [ "$rc" = "$want_rc" ] || ok=0
    grep -qE "$want_out" <<<"$out" || ok=0
    if [ -n "$want_srv" ]; then grep -qE "$want_srv" "$tmp/srv.log" || ok=0; fi
    if [ $ok = 1 ]; then
        echo "PASS  $name"; pass=$((pass + 1))
    else
        echo "FAIL  $name (rc=$rc, want $want_rc)"
        sed 's/^/      client: /' <<<"$out"
        sed 's/^/      responder: /' "$tmp/srv.log"
        fail=$((fail + 1))
    fi
}

MA_OK='message-authenticator=first-valid'

run_case "accept with valid Message-Authenticator -> role 1" \
    0 'auth-ok role=1' "$MA_OK reply=accept" "" pw -- --service-type 6
run_case "accept, service-type 7 -> role 2" \
    0 'auth-ok role=2' "$MA_OK reply=accept" "" pw -- --service-type 7
run_case "reject with valid Message-Authenticator -> authoritative failure" \
    1 'Authentication failed' "$MA_OK reply=reject" "" pw -- --reject
run_case "wrong password -> reject" \
    1 'Authentication failed' 'password=bad .*reply=reject' "" wrong --
run_case "accept without Message-Authenticator, default -> discarded" \
    1 'All RADIUS servers unreachable' "$MA_OK reply=accept" "" pw -- --mode no-ma
run_case "accept without Message-Authenticator, require yes -> discarded" \
    1 'All RADIUS servers unreachable' "$MA_OK reply=accept" \
    "require-message-authenticator yes" pw -- --mode no-ma
run_case "accept without Message-Authenticator, require no -> accepted" \
    0 'auth-ok role=1' "$MA_OK reply=accept" \
    "require-message-authenticator no" pw -- --mode no-ma
run_case "accept with invalid Message-Authenticator, require no -> discarded" \
    1 'All RADIUS servers unreachable' "$MA_OK reply=accept" \
    "require-message-authenticator no" pw -- --mode bad-ma
run_case "reject without Message-Authenticator, default -> discarded" \
    1 'All RADIUS servers unreachable' "$MA_OK reply=reject" "" pw -- --mode no-ma --reject
run_case "invalid require-message-authenticator value -> config error" \
    1 'configuration error: .*require-message-authenticator must be yes or no' "" \
    "require-message-authenticator maybe" pw --

echo "$pass passed, $fail failed"
[ $fail = 0 ]

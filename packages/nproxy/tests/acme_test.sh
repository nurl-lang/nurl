#!/usr/bin/env bash
# packages/nproxy/tests/acme_test.sh — certificates from an ACME CA, end to end.
#
# Runs nproxy against pebble, Let's Encrypt's test CA (with
# pebble-challtestsrv as its DNS: every name is 127.0.0.1), and checks
# that a tls_acme server's certificate is issued over http-01 and served
# for each of its names, renewed when due without a restart, and kept
# across a restart (the account and the pair are in the state directory).
#
#   PEBBLE_DIR=/path/to/pebble packages/nproxy/tests/acme_test.sh
#
# PEBBLE_DIR holds the `pebble` and `pebble-challtestsrv` binaries and
# pebble's test certificates (certs/pebble.minica.pem, certs/localhost/),
# as in pebble's release archives and repository. Needs curl and openssl.
# Prints `ok <what>` per check; exits 1 on the first failure.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
PKG="$ROOT/packages/nproxy"
PB="${PEBBLE_DIR:?PEBBLE_DIR names the directory with pebble, pebble-challtestsrv and certs/}"
W="$(mktemp -d)"
PIDS=()
cleanup() {
    for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
    wait 2>/dev/null || true
    rm -rf "$W"
}
trap cleanup EXIT
P_HTTP=${NPROXY_ACME_PORT:-18290}
P_TLS=$((P_HTTP + 1))
P_DNS=$((P_HTTP + 2))
P_ACME=$((P_HTTP + 3))
P_MGMT=$((P_HTTP + 4))
# the certificates' life: short, so a renewal comes within the test
LIFE=${NPROXY_ACME_LIFE:-30}

fail() { echo "FAIL $*"; for f in np.log pebble.log; do [ -f "$W/$f" ] && { echo "--- $f"; tail -20 "$W/$f"; }; done; exit 1; }
ok() { echo "ok $*"; }
contains() { case "$2" in *"$3"*) ok "$1" ;; *) fail "$1: [$3] not in [$2]" ;; esac; }

"$PKG/tests/build.sh" "$W" src/main.nu "$W/nproxy" > "$W/build.log" 2>&1 || { cat "$W/build.log"; fail "build nproxy"; }
ok "built"

# pebble: its API on P_ACME (TLS, its test CA), http-01 asked of P_HTTP,
# names resolved by challtestsrv (to 127.0.0.1 only: no AAAA); no random
# waits, a bad nonce now and then (5 %, its default: the client's retry is
# exercised). Its certificates live $1 seconds, and its renewal window
# (ARI) is the whole of that life.
pebble_start() {
cat > "$W/pebble.json" <<EOF
{ "pebble": {
    "listenAddress": "127.0.0.1:$P_ACME",
    "managementListenAddress": "127.0.0.1:$P_MGMT",
    "certificate": "$PB/certs/localhost/cert.pem",
    "privateKey": "$PB/certs/localhost/key.pem",
    "httpPort": $P_HTTP,
    "tlsPort": $P_TLS,
    "ocspResponderURL": "",
    "externalAccountBindingRequired": false,
    "retryAfter": { "authz": 1, "order": 1 },
    "keyAlgorithm": "ecdsa",
    "profiles": { "default": { "description": "test", "validityPeriod": $1 } }
} }
EOF
PEBBLE_VA_NOSLEEP=1 "$PB/pebble" -config "$W/pebble.json" -dnsserver "127.0.0.1:$P_DNS" >> "$W/pebble.log" 2>&1 &
PBS=$!; PIDS+=($PBS)
for _ in $(seq 1 100); do curl -s -o /dev/null --cacert "$PB/certs/pebble.minica.pem" "https://localhost:$P_ACME/dir" && break; sleep 0.1; done
curl -s --cacert "$PB/certs/pebble.minica.pem" "https://localhost:$P_ACME/dir" | grep -q newOrder || fail "pebble did not start"
}
"$PB/pebble-challtestsrv" -dnsserver "127.0.0.1:$P_DNS" -defaultIPv6 "" -http01 "" -https01 "" -tlsalpn01 "" -doh "" -management "127.0.0.1:$((P_HTTP + 5))" > "$W/dns.log" 2>&1 &
PIDS+=($!)
pebble_start "$LIFE"
ok "pebble serves its directory"

cat > "$W/np.toml" <<EOF
[global]
access_log = "off"

[acme]
directory = "https://localhost:$P_ACME/dir"
email = "ops@a.test"
state = "$W/acme"

[[server]]
listen = ["127.0.0.1:$P_HTTP"]
server_name = ["a.test", "b.test"]
location = [ { path = "/", return = 200, body = "plain\n" } ]

[[server]]
listen = ["127.0.0.1:$P_TLS"]
server_name = ["a.test", "b.test"]
tls_acme = true
location = [ { path = "/", return = 200, body = "tls\n" } ]
EOF
"$W/nproxy" -t -c "$W/np.toml" > /dev/null || fail "config check"
ok "an [acme] configuration passes the check"

start() {
    SSL_CERT_FILE="$PB/certs/pebble.minica.pem" "$W/nproxy" -c "${1:-$W/np.toml}" >> "$W/np.log" 2>&1 &
    NPS=$!; PIDS+=($NPS)
    for _ in $(seq 1 100); do curl -s -o /dev/null "http://127.0.0.1:$P_HTTP/" && break; sleep 0.05; done
}
# shown name → the certificate a client asking for it gets
SHOWN() { echo | openssl s_client -connect "127.0.0.1:$P_TLS" -servername "$1" 2>/dev/null | openssl x509 -noout "${@:2}" 2>/dev/null; }
# the CA's certificate served for a name, waited for (up to 10 s: the
# listeners take a pair on disk up within seconds)
SERVED_BY_CA() { for _ in $(seq 1 100); do SHOWN "$1" -issuer | grep -q "Pebble Intermediate" && break; sleep 0.1; done; SHOWN "$1" -issuer; }

# before issuance a self-signed certificate is shown: against a CA that
# does not answer (nothing listens on its port), so none can be issued
sed -e "s#localhost:$P_ACME/dir#localhost:$((P_HTTP + 6))/dir#" -e "s#$W/acme#$W/acme-down#" "$W/np.toml" > "$W/np-down.toml"
start "$W/np-down.toml"
contains "before issuance: a self-signed certificate is shown" "$(SHOWN a.test -issuer)" "a.test"
kill "$NPS"; wait "$NPS" 2>/dev/null || true
: > "$W/np.log"

start
for _ in $(seq 1 300); do [ -s "$W/acme/a.test.crt" ] && break; sleep 0.1; done
[ -s "$W/acme/a.test.crt" ] || fail "no certificate issued within 30 s: $(grep acme: "$W/np.log" | head -3)"
ok "issued over http-01 into the state directory"
contains "the log says so" "$(cat "$W/np.log")" "acme: certificate issued: $W/acme/a.test.crt"
[ "$(stat -c %a "$W/acme/a.test.key")" = 600 ] || fail "the key is readable by others"
[ "$(stat -c %a "$W/acme/account.pem")" = 600 ] || fail "the account key is readable by others"
ok "the keys are the owner's alone"
for h in a.test b.test; do
    contains "the CA's certificate served for $h" "$(SERVED_BY_CA "$h")" "Pebble Intermediate"
    contains "…naming $h" "$(SHOWN "$h" -ext subjectAltName)" "DNS:$h"
done
FIRST=$(SHOWN a.test -serial)
FIRST_END=$(date -d "$(SHOWN a.test -enddate | cut -d= -f2)" +%s)
contains "content over TLS" "$(curl -sk --resolve "a.test:$P_TLS:127.0.0.1" "https://a.test:$P_TLS/")" "tls"

# renewal: two thirds into its life (or in the CA's window), served from
# the next connection on, no restart
for _ in $(seq 1 $((LIFE * 4))); do
    [ "$(grep -c "certificate issued: $W/acme/a.test.crt" "$W/np.log")" -ge 2 ] && break; sleep 0.5
done
[ "$(grep -c "certificate issued: $W/acme/a.test.crt" "$W/np.log")" -ge 2 ] || fail "not renewed within $((LIFE * 2)) s"
for _ in $(seq 1 30); do SECOND=$(SHOWN a.test -serial); [ -n "$SECOND" ] && [ "$SECOND" != "$FIRST" ] && break; sleep 0.1; done
[ -n "$SECOND" ] && [ "$SECOND" != "$FIRST" ] || fail "the renewed certificate is not served: $FIRST / $SECOND"
[ "$(date +%s)" -lt "$FIRST_END" ] || fail "the renewal was served after the first certificate expired"
ok "renewed, and served before the first certificate expired"
kill -0 "$NPS" || fail "nproxy is gone"
ok "the renewed certificate is served by the same process"

# a restart keeps the account and a pair not yet due: no new order. With
# 30-second certificates the point chosen in the window may already have
# passed (and then ordering is right), so this runs on pebble's usual
# 90-day ones, where a point in the first seconds has odds of about 1e-6.
kill "$NPS"; wait "$NPS" 2>/dev/null || true
kill "$PBS"; wait "$PBS" 2>/dev/null || true
rm -f "$W/acme/a.test.crt" "$W/acme/a.test.key"
ACCT=$(sha256sum < "$W/acme/account.pem")
pebble_start 7776000
N=$(grep -c "certificate issued" "$W/np.log")
start
for _ in $(seq 1 300); do [ "$(grep -c "certificate issued" "$W/np.log")" -gt "$N" ] && break; sleep 0.1; done
[ "$(grep -c "certificate issued" "$W/np.log")" -gt "$N" ] || fail "no 90-day certificate issued"
kill "$NPS"; wait "$NPS" 2>/dev/null || true
N=$(grep -c "certificate issued" "$W/np.log")
start
contains "after a restart the issued certificate is served at once" "$(SERVED_BY_CA a.test)" "Pebble Intermediate"
[ "$(grep -c "certificate issued" "$W/np.log")" = "$N" ] || fail "a restart ordered a certificate it had"
ok "a restart orders nothing it has"
[ "$(sha256sum < "$W/acme/account.pem")" = "$ACCT" ] || fail "the account key was made again"
ok "the account key is kept"

# a pair left unloadable (a key that is not the certificate's: a write cut
# short) stands in self-signed and is issued again
kill "$NPS"; wait "$NPS" 2>/dev/null || true
openssl ecparam -name prime256v1 -genkey -noout -out "$W/acme/a.test.key" 2>/dev/null
N=$(grep -c "certificate issued" "$W/np.log")
start
for _ in $(seq 1 300); do [ "$(grep -c "certificate issued" "$W/np.log")" -gt "$N" ] && break; sleep 0.1; done
contains "a pair that does not load is reported" "$(cat "$W/np.log")" "a self-signed stand-in until it is issued again"
[ "$(grep -c "certificate issued" "$W/np.log")" -gt "$N" ] || fail "a pair that does not load was not issued again"
contains "…and issued again, then served" "$(SERVED_BY_CA a.test)" "Pebble Intermediate"
grep -q "acme: no certificate" "$W/np.log" && fail "a failure was logged: $(grep "acme:" "$W/np.log" | head -3)"
ok "no failure on the way"
echo "nproxy acme: all checks passed"

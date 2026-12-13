#!/usr/bin/env bash
# packages/nproxy/tests/unikraft_cloud_test.sh — nproxy as a unikernel on
# Unikraft Cloud, deployed with packages/ukcloud (no Docker image), and
# checked from outside and from inside the platform.
#
# Opt-in: it needs an API token (UKC_TOKEN or UNIKRAFT_API_TOKEN) and
# runs on the account's instances. Without one it says SKIP and exits 0.
# UKC_METRO picks the metro (default fra).
#
# One image, two roles: the nproxy guest has both configurations baked
# in, and NPROXY_CONFIG picks one — the proxy in front, or the upstream
# it proxies to over the platform's private network.
#
#   1. upstream + nproxy start; the platform's edge (443, TLS terminated
#      there — its only option) reaches nproxy's plain listener: a static
#      file, a proxied answer from the upstream by its private name, and
#      nproxy's access-log line for each in the instance console.
#   2. The upstream goes (two live instances is the account's limit),
#      and a pqc unikernel probes nproxy's OWN TLS listener over the
#      private network: the handshake nproxy terminates itself must be
#      X25519MLKEM768, and pqc's exit status says so.
#
# Everything this run creates is deleted on the way out, pass or fail:
# the instances and the images (UKC_KEEP=1 keeps them for a look).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TOKEN="${UKC_TOKEN:-${UNIKRAFT_API_TOKEN:-}}"
[ -n "$TOKEN" ] || { echo "nproxy unikraft cloud: SKIP (no UKC_TOKEN / UNIKRAFT_API_TOKEN)"; exit 0; }
command -v curl >/dev/null 2>&1 || { echo "nproxy unikraft cloud: SKIP (no curl)"; exit 0; }

W=$(mktemp -d)
SFX=$(od -An -N3 -tx1 /dev/urandom | tr -d ' \n')
NP="nproxy-$SFX"; UP="upstream-$SFX"; PQ="pqc-$SFX"
UKC="$W/ukcloud"
cleanup() {
    if [ "${UKC_KEEP:-0}" != 1 ] && [ -x "$UKC" ]; then
        for n in "$PQ" "$UP" "$NP"; do "$UKC" rm "$n" >/dev/null 2>&1; done
        for n in "$NP" "$UP" "$PQ"; do "$UKC" rmi "$n" >/dev/null 2>&1; done
        # Prove it: nothing of this run is left.
        if "$UKC" ls 2>/dev/null | grep -q -- "-$SFX"; then echo "WARN: instances of this run remain"; fi
    fi
    rm -rf "$W"
}
trap cleanup EXIT
fail() { echo "FAIL $*"; [ -x "$UKC" ] && "$UKC" logs "$NP" 2>/dev/null | tail -15; exit 1; }
ok() { echo "ok $*"; }

cd "$ROOT" || exit 1
./nurl.sh packages/ukcloud/src/main.nu "$UKC" > "$W/build.log" 2>&1 || { tail -5 "$W/build.log"; fail "ukcloud builds"; }
./nurl.sh packages/nproxy/src/main.nu "$W/nproxy" > "$W/build.log" 2>&1 || { tail -5 "$W/build.log"; fail "nproxy builds"; }

mkdir -p "$W/fs/www"
(cd "$W/fs" && "$W/nproxy" --gen-cert localhost > /dev/null) || fail "a certificate"
echo "hello from nproxy on unikraft cloud" > "$W/fs/www/index.html"
cat > "$W/fs/nproxy.toml" <<'EOF'
[global]
access_log = "-"

[[upstream]]
name = "app"
servers = ["${UPSTREAM}"]

[[server]]
listen = ["0.0.0.0:8080"]
location = [
  { exact = "/health", return = 200, body = "ok\n" },
  { path = "/api/", proxy_pass = "app" },
  { path = "/", root = "/www" },
]

[[server]]
listen = ["0.0.0.0:8443"]
tls_cert = "/localhost.pem"
tls_key = "/localhost.key"
tls_pq_cert = "/localhost-mldsa.pem"
tls_pq_key = "/localhost-mldsa.key"
location = [
  { exact = "/health", return = 200, body = "tls ok\n" },
  { path = "/", root = "/www" },
]
EOF
cat > "$W/fs/upstream.toml" <<'EOF'
[global]
access_log = "-"

[[server]]
listen = ["0.0.0.0:8081"]
location = [
  { path = "/", return = 200, body = "upstream ok\n" },
]
EOF
unikernel/build_unikernel.sh packages/nproxy/src/main.nu --fs "$W/fs" -o "$W/nproxy.elf" --out-dir "$W/uk" > "$W/build.log" 2>&1 \
    || { tail -8 "$W/build.log"; fail "the nproxy image builds"; }
unikernel/build_unikernel.sh packages/pqc/src/main.nu -o "$W/pqc.elf" --out-dir "$W/uk" > "$W/build.log" 2>&1 \
    || { tail -8 "$W/build.log"; fail "the pqc image builds"; }
ok "images: nproxy $(stat -c%s "$W/nproxy.elf") bytes, pqc $(stat -c%s "$W/pqc.elf") bytes"

"$UKC" deploy "$W/nproxy.elf" "$UP" --memory 128 --env NPROXY_CONFIG=/upstream.toml > "$W/up.out" 2>&1 \
    || { cat "$W/up.out"; fail "the upstream starts"; }
ok "the upstream runs"
T0=$(date +%s%N)
"$UKC" deploy "$W/nproxy.elf" "$NP" --memory 128 --port 443:8080 \
    --env NPROXY_CONFIG=/nproxy.toml --env "UPSTREAM=$UP.internal:8081" > "$W/np.out" 2>&1 \
    || { cat "$W/np.out"; fail "nproxy starts"; }
URL=$(grep -m1 '^https://' "$W/np.out")
[ -n "$URL" ] || fail "nproxy has a public address"
# The edge routes once nproxy has announced its port; a fresh domain
# can take a few seconds to resolve.
up=0
for _ in $(seq 1 60); do
    [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' "$URL/health")" = 200 ] && { up=1; break; }
    sleep 1
done
[ "$up" = 1 ] || fail "the edge reaches nproxy"
T1=$(date +%s%N)
ok "the edge reaches nproxy ($(( (T1 - T0) / 1000000 )) ms from deploy to the first answer, push included)"

body=$(curl -s -m 10 "$URL/")
[ "$body" = "hello from nproxy on unikraft cloud" ] || fail "a static file: got [$body]"
ok "a static file through the edge"
body=$(curl -s -m 15 "$URL/api/x")
[ "$body" = "upstream ok" ] || fail "proxied to the upstream by its private name: got [$body]"
ok "proxied to the upstream over the private network"
sleep 1
log=$("$UKC" logs "$NP")
printf '%s\n' "$log" | grep -q '"GET / HTTP/1.1" 200' || fail "nproxy's access log shows the static request"
printf '%s\n' "$log" | grep -q '"GET /api/x HTTP/1.1" 200' || fail "nproxy's access log shows the proxied request"
printf '%s\n' "$log" | grep -q '\[[0-3][0-9]/[A-Z][a-z][a-z]/20[0-9][0-9]:' || fail "the access log has the real date (kvmclock)"
ok "the access log, with the wall clock, in the platform's console"

"$UKC" rm "$UP" > /dev/null || fail "the upstream goes"
"$UKC" deploy --wait --timeout 120 "$W/pqc.elf" "$PQ" --memory 128 -- probe "$NP.internal:8443" > "$W/pq.out" 2>&1
rc=$?
cat "$W/pq.out" | grep -E 'PQ|no |handshake' | sed 's/^/     /'
grep -q "^$NP.internal  *PQ   X25519MLKEM768" "$W/pq.out" || fail "nproxy's own TLS: pqc did not see X25519MLKEM768"
[ "$rc" = 0 ] || fail "pqc probe exit status $rc"
ok "nproxy terminates TLS itself with X25519MLKEM768 (pqc probe, inside the platform)"
echo "nproxy unikraft cloud: all checks passed"

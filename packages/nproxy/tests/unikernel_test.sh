#!/usr/bin/env bash
# packages/nproxy/tests/unikernel_test.sh — nproxy as a unikernel guest.
#
# Builds nproxy into a bootable image (unikernel/build_unikernel.sh) with
# its configuration, a certificate and a page baked in, boots it under
# QEMU microvm with user networking, and asks it from the host:
#
#   HTTP/1.1, a static file and a byte range, h2c, HTTPS (the hybrid
#   post-quantum group), HTTP/2 by ALPN, HTTP/3 over UDP, and a proxied
#   request to an upstream on the host, /metrics, and spans and metrics
#   at a backend on the host. The configuration's upstream and its path
#   come from the kernel command line, which is the guest's environment
#   (NPROXY_CONFIG, ${UPSTREAM}, OTEL_*).
#
# Skips (exit 0) without qemu-system-x86_64. NPROXY_UK_PORT moves the
# host ports (default 28180: +0 HTTP, +1 HTTPS/QUIC, +2 the upstream,
# +3 the telemetry backend). Needs python3.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
command -v "${QEMU:-qemu-system-x86_64}" >/dev/null 2>&1 || { echo "nproxy unikernel: SKIP (no ${QEMU:-qemu-system-x86_64})"; exit 0; }
command -v curl >/dev/null 2>&1 || { echo "nproxy unikernel: SKIP (no curl)"; exit 0; }
P=${NPROXY_UK_PORT:-28180}
case "$P" in ''|*[!0-9]*) echo "NPROXY_UK_PORT is a port number"; exit 1 ;; esac
P_TLS=$((P + 1)); P_UP=$((P + 2)); P_OTLP=$((P + 3))
W=$(mktemp -d)
PIDS=()
GUEST=""
# The guest: run_qemu.sh, and the timeout it starts QEMU under — which
# puts itself in a process group of its own, out of reach of a kill of
# the wrapper's. Every process booting this run's image goes (its path
# is this run's own temporary directory), so no QEMU keeps the ports.
cleanup() {
    [ -n "$GUEST" ] && kill -TERM "$GUEST" 2>/dev/null
    pkill -TERM -f -- "$W/nproxy.elf" 2>/dev/null
    for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done
    wait 2>/dev/null
    rm -rf "$W"
}
trap cleanup EXIT
fail() { echo "FAIL $*"; [ -f "$W/qemu.log" ] && tail -20 "$W/qemu.log"; exit 1; }
ok() { echo "ok $*"; }
expect() { [ "$2" = "$3" ] || fail "$1: got [$2] want [$3]"; ok "$1"; }

cd "$ROOT" || exit 1
packages/nproxy/tests/build.sh "$W" src/main.nu "$W/nproxy" > "$W/build.log" 2>&1 || { tail -5 "$W/build.log"; fail "nproxy builds"; }
./nurl.sh packages/nproxy/tests/support/upstream.nu "$W/upstream" > "$W/build.log" 2>&1 || fail "the upstream builds"
./nurl.sh packages/nproxy/tests/support/h3_probe.nu "$W/h3_probe" > "$W/build.log" 2>&1 || fail "the h3 probe builds"

mkdir -p "$W/fs/www"
(cd "$W/fs" && "$W/nproxy" --gen-cert localhost > /dev/null) || fail "a certificate"
echo "hello from the guest" > "$W/fs/www/index.html"
cat > "$W/fs/nproxy.toml" <<'EOF'
[global]
access_log = "-"

[telemetry]
service = "guest"

[[upstream]]
name = "app"
servers = ["${UPSTREAM}"]

[[server]]
listen = ["0.0.0.0:8080"]
location = [
  { exact = "/health", return = 200, body = "ok\n" },
  { exact = "/metrics", metrics = true },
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
(cd "$W" && "$ROOT/unikernel/build_unikernel.sh" "$ROOT/packages/nproxy/src/main.nu" --fs "$W/fs" -o "$W/nproxy.elf" --out-dir "$W/uk") > "$W/build.log" 2>&1 \
    || { tail -8 "$W/build.log"; fail "the image builds"; }
ok "the image builds ($(stat -c%s "$W/nproxy.elf") bytes)"

"$W/upstream" "$P_UP" > "$W/up.log" 2>&1 & PIDS+=($!)
# A backend that writes down which signal came from whom.
python3 - "$P_OTLP" > "$W/otlp.log" <<'EOF' & PIDS+=($!)
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

class Backend(BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        print(self.path, "from the guest" if b"service.name\x12\x07\n\x05guest" in body else "from somebody", flush=True)
        self.send_response(200)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass

HTTPServer(("127.0.0.1", int(sys.argv[1])), Backend).serve_forever()
EOF
NURL_APPEND="NPROXY_CONFIG=/nproxy.toml UPSTREAM=10.0.2.2:$P_UP OTEL_EXPORTER_OTLP_ENDPOINT=http://10.0.2.2:$P_OTLP OTEL_BSP_SCHEDULE_DELAY=500 OTEL_METRIC_EXPORT_INTERVAL=1000" \
    unikernel/run_qemu.sh "$W/nproxy.elf" -t 300 -- -m 256 \
    -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:$P-:8080,hostfwd=tcp:127.0.0.1:$P_TLS-:8443,hostfwd=udp:127.0.0.1:$P_TLS-:8443" \
    -device virtio-net-device,netdev=n0 > "$W/qemu.log" 2>&1 & GUEST=$!
# booted once it answers
up=0
for _ in $(seq 1 120); do curl -s -m 2 -o /dev/null "http://127.0.0.1:$P/health" && { up=1; break; }; sleep 0.5; done
[ "$up" = 1 ] || fail "the guest answers"
ok "the guest answers"

expect "HTTP/1.1" "$(curl -s -m 10 "http://127.0.0.1:$P/health")" "ok"
expect "a static file" "$(curl -s -m 10 "http://127.0.0.1:$P/")" "hello from the guest"
expect "a byte range" "$(curl -s -m 10 -r 0-4 -w ' %{http_code}' "http://127.0.0.1:$P/")" "hello 206"
expect "h2c" "$(curl -s -m 10 --http2-prior-knowledge -o /dev/null -w '%{http_version} %{http_code}' "http://127.0.0.1:$P/health")" "2 200"
expect "HTTPS" "$(curl -sk -m 20 "https://127.0.0.1:$P_TLS/health")" "tls ok"
expect "HTTP/2 by ALPN" "$(curl -sk -m 20 --http2 -o /dev/null -w '%{http_version} %{http_code}' "https://127.0.0.1:$P_TLS/")" "2 200"
H3=$(timeout 60 "$W/h3_probe" "$P_TLS" GET /health 2>&1 | head -1)
case "$H3" in "status=200 pq=T"*) ok "HTTP/3, hybrid group ($H3)" ;; *) fail "HTTP/3: $H3" ;; esac
expect "proxied, the upstream from the command line" "$(curl -s -m 10 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$P/api/echo")" "200"
expect "/metrics counts the request to the upstream" "$(curl -s -m 10 "http://127.0.0.1:$P/metrics" | grep -c '^http_client_request_duration_seconds_count{.*} 1$')" "1"
for signal in traces metrics; do
    for _ in $(seq 1 60); do grep -q "^/v1/$signal from the guest$" "$W/otlp.log" && break; sleep 0.5; done
    grep -q "^/v1/$signal from the guest$" "$W/otlp.log" || fail "$signal reach a backend: $(sort "$W/otlp.log" | uniq -c)"
    ok "$signal reach a backend"
done
echo "nproxy unikernel: all checks passed"

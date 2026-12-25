#!/usr/bin/env bash
# packages/nproxy/tests/nproxy_test.sh — nproxy end to end.
#
# Builds nproxy, the test upstream and the TLS probe, starts them on
# loopback ports, and checks what a client sees through the proxy:
# routing, static files, proxying (headers, bodies, framings, keep-alive
# reuse, a dead upstream), request smuggling refused, TLS with the
# post-quantum group and the ML-DSA certificate, WebSocket tunnels (HTTP/1.1
# upgrade, and extended CONNECT over HTTP/2 and HTTP/3), and the graceful
# stop.
#
#   packages/nproxy/tests/nproxy_test.sh        from the repository root
#
# Needs curl. Prints `ok <what>` per check; exits 1 on the first failure.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
PKG="$ROOT/packages/nproxy"
W="$(mktemp -d)"
PIDS=()
cleanup() {
    for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
    wait 2>/dev/null || true
    rm -rf "$W"
}
trap cleanup EXIT
P_HTTP=${NPROXY_TEST_PORT:-18190}
case "$P_HTTP" in ''|*[!0-9]*) echo "NPROXY_TEST_PORT is a port number"; exit 1 ;; esac
P_TLS=$((P_HTTP + 1))
P_UP=$((P_HTTP + 2))
P_DEAD=$((P_HTTP + 3))

fail() { echo "FAIL $*"; [ -f "$W/np.log" ] && tail -20 "$W/np.log"; exit 1; }
ok() { echo "ok $*"; }
expect() { # what got want
    [ "$2" = "$3" ] || fail "$1: got [$2] want [$3]"
    ok "$1"
}
contains() { # what haystack needle
    case "$2" in *"$3"*) ok "$1" ;; *) fail "$1: [$3] not in [$2]" ;; esac
}
lacks() {
    case "$2" in *"$3"*) fail "$1: [$3] in [$2]" ;; *) ok "$1" ;; esac
}

for t in nproxy:src/main.nu upstream:tests/support/upstream.nu tls_probe:tests/support/tls_probe.nu h3_probe:tests/support/h3_probe.nu ws_probe:tests/support/ws_probe.nu; do
    "$PKG/tests/build.sh" "$W" "${t#*:}" "$W/${t%%:*}" > "$W/build.log" 2>&1 || { cat "$W/build.log"; fail "build ${t%%:*}"; }
done
ok "built"

mkdir -p "$W/www/sub" "$W/www/.git" "$W/tls"
printf '<h1>index</h1>\n' > "$W/www/index.html"
printf 'plain file\n' > "$W/www/a.txt"
printf '0123456789' > "$W/www/d.txt"
head -c 1000 /dev/zero | tr '\0' k > "$W/www/k.txt"
printf 'sub index\n' > "$W/www/sub/index.html"
printf 'secret\n' > "$W/www/.git/config"
# a sibling of the alias directory, which /pubfoo/ must not reach
mkdir -p "$W/wwwfoo"
# dated before 1970: its tag carries a negative time
printf 'old file\n' > "$W/www/old.txt"
touch -d @-14 "$W/www/old.txt"
printf 'sibling secret\n' > "$W/wwwfoo/secret.txt"
# a name with a backslash: a separator on Windows, refused everywhere
printf 'backslash\n' > "$W/www/b\\s.txt"
(cd "$W/tls" && "$W/nproxy" --gen-cert localhost > /dev/null)

cat > "$W/np.toml" <<EOF
[global]
access_log = "$W/access.log"
max_body_bytes = 1048576
client_header_timeout_ms = 1000
websocket_idle_timeout_ms = 1500

[[upstream]]
name = "app"
servers = ["127.0.0.1:$P_UP"]
keepalive = 8

[[upstream]]
name = "dead"
servers = ["127.0.0.1:$P_DEAD"]
connect_timeout_ms = 500

[[server]]
listen = ["127.0.0.1:$P_HTTP"]
location = [
  { path = "/", proxy_pass = "app" },
  { path = "/nows/", proxy_pass = "app", websocket = false },
  { path = "/dead/", proxy_pass = "dead" },
  { path = "/static/", alias = "$W/www" },
  { path = "/pub", alias = "$W/www" },
  { exact = "/health", return = 200, body = "healthy\n" },
  { exact = "/reset", return = 205 },
  { path = "/old/", return = 301, location = "https://example.com/" },
]

[[server]]
listen = ["127.0.0.1:$P_TLS"]
tls_cert = "$W/tls/localhost.pem"
tls_key = "$W/tls/localhost.key"
tls_pq_cert = "$W/tls/localhost-mldsa.pem"
tls_pq_key = "$W/tls/localhost-mldsa.key"
location = [
  { path = "/", proxy_pass = "app" },
  { path = "/nows/", proxy_pass = "app", websocket = false },
  { path = "/static/", alias = "$W/www" },
  { exact = "/health", return = 200, body = "healthy\n" },
]
EOF

"$W/nproxy" -t -c "$W/np.toml" > /dev/null || fail "config check"
ok "config check"
printf '[[server]]\nlisten = ["127.0.0.1:1"]\nlocation = [ { path = "/", proxy_pass = "nowhere" } ]\n' > "$W/bad.toml"
if "$W/nproxy" -t -c "$W/bad.toml" > /dev/null 2>&1; then fail "a bad config is refused"; fi
ok "a bad config is refused"
# the environment: NPROXY_CONFIG names the file, ${NAME} fills a value
cat > "$W/env.toml" <<'EOT'
[global]
access_log = "off"
[[server]]
listen = ["127.0.0.1:${ENV_PORT}"]
location = [ { exact = "/x", return = 200, body = "${ENV_MSG:-dflt}" } ]
EOT
if env -u ENV_PORT "$W/nproxy" -t -c "$W/env.toml" > /dev/null 2>&1; then fail "env: an unset variable is refused"; fi
expect "env: the error names the variable" "$(env -u ENV_PORT "$W/nproxy" -t -c "$W/env.toml" 2>&1)" "nproxy: $W/env.toml: line 4: \${ENV_PORT} is not set"
ENV_PORT=$((P_HTTP + 7)) NPROXY_CONFIG="$W/env.toml" "$W/nproxy" -t > /dev/null || fail "env: NPROXY_CONFIG and a set variable"
ok "env: NPROXY_CONFIG and a set variable"
expect "env: a bad NPROXY_WORKERS is refused" "$(ENV_PORT=1 NPROXY_WORKERS=x "$W/nproxy" -c "$W/env.toml" 2>&1)" "nproxy: NPROXY_WORKERS takes a whole number from 0 to 4096, not x"

"$W/upstream" "$P_UP" > "$W/up.log" 2>&1 & PIDS+=($!)
NURL_WORKERS=2 "$W/nproxy" -c "$W/np.toml" > "$W/np.log" 2>&1 & NP=$!; PIDS+=($NP)
for _ in $(seq 1 100); do
    curl -s -o /dev/null "http://127.0.0.1:$P_HTTP/health" && curl -s -o /dev/null "http://127.0.0.1:$P_UP/" && break
    sleep 0.05
done

H="http://127.0.0.1:$P_HTTP"
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

# ── fixed answers ──────────────────────────────────────────────────
expect "return body" "$(curl -s "$H/health")" "healthy"
expect "return redirect" "$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' "$H/old/x")" "301 https://example.com/"
contains "Server and Date" "$(curl -s -D - -o /dev/null "$H/health")" "Server: nproxy"

# ── static files ───────────────────────────────────────────────────
expect "static file" "$(curl -s "$H/static/a.txt")" "plain file"
expect "static index" "$(curl -s "$H/static/")" "<h1>index</h1>"
expect "dir without slash redirects" "$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' "$H/static/sub")" "301 $H/static/sub/"
expect "hidden files hidden" "$(code "$H/static/.git/config")" "404"
expect "missing file" "$(code "$H/static/nope")" "404"
expect "dot-dot cannot climb out" "$(code --path-as-is "$H/static/../../../etc/passwd")" "400"
expect "percent-encoded dot-dot" "$(code --path-as-is "$H/static/%2e%2e/%2e%2e/etc/passwd")" "400"
expect "static POST" "$(code -X POST "$H/static/a.txt")" "405"
ET=$(curl -s -D - -o /dev/null "$H/static/a.txt" | tr -d '\r' | sed -n 's/^ETag: //p')
expect "If-None-Match" "$(code -H "If-None-Match: $ET" "$H/static/a.txt")" "304"
LM=$(curl -s -D - -o /dev/null "$H/static/a.txt" | tr -d '\r' | sed -n 's/^Last-Modified: //p')
expect "If-Modified-Since" "$(code -H "If-Modified-Since: $LM" "$H/static/a.txt")" "304"
HEADW=$(printf 'HEAD /static/a.txt HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n' | curl -s --max-time 3 telnet://127.0.0.1:$P_HTTP || true)
contains "HEAD answered" "$HEADW" "HTTP/1.1 200 OK"
expect "HEAD: nothing after the head" "$(printf '%s' "$HEADW" | tr -d '\r' | sed '1,/^$/d' | wc -c | tr -d ' ')" "0"
ET=$(curl -s -D - -o /dev/null "$H/static/a.txt" | tr -d '\r' | sed -n 's/^ETag: //p')
expect "If-None-Match: a list, weak" "$(code -H "If-None-Match: \"zz\", W/$ET" "$H/static/a.txt")" "304"
expect "If-None-Match: none matching" "$(code -H 'If-None-Match: "zz"' "$H/static/a.txt")" "200"
expect "If-Match" "$(code -H "If-Match: $ET" "$H/static/a.txt")" "200"
expect "If-Match: none matching" "$(code -H 'If-Match: "zz"' "$H/static/a.txt")" "412"
expect "If-Match: weak never matches" "$(code -H "If-Match: W/$ET" "$H/static/a.txt")" "412"
expect "If-Unmodified-Since: older" "$(code -H 'If-Unmodified-Since: Thu, 01 Jan 1970 00:00:00 GMT' "$H/static/a.txt")" "412"
expect "If-Unmodified-Since: not older" "$(code -H "If-Unmodified-Since: $LM" "$H/static/a.txt")" "200"
expect "If-Match over If-Unmodified-Since" "$(code -H "If-Match: $ET" -H 'If-Unmodified-Since: Thu, 01 Jan 1970 00:00:00 GMT' "$H/static/a.txt")" "200"
expect "alias prefix without slash" "$(curl -s "$H/pub/a.txt")" "plain file"
ETO=$(curl -s -D - -o /dev/null "$H/static/old.txt" | tr -d '\r' | sed -n 's/^ETag: //p')
contains "ETag before 1970" "$ETO" '"-e.0-9"'
expect "If-None-Match before 1970" "$(code -H "If-None-Match: $ETO" "$H/static/old.txt")" "304"
expect "alias prefix: no sibling" "$(code "$H/pubfoo/secret.txt")" "404"
expect "a decoded backslash is refused" "$(code "$H/static/b%5cs.txt")" "404"
# 205: no content, its length told, the connection reused
contains "205: Content-Length 0" "$(curl -s -D - "$H/reset" | tr -d '\r')" "Content-Length: 0"
expect "205: no content" "$(curl -s "$H/reset" | wc -c | tr -d ' ')" "0"
expect "205: the connection carries on" "$(curl -s -o /dev/null -o /dev/null -w '%{http_code}%{num_connects} ' "$H/reset" "$H/health")" "2051 2000 "
expect "redirect keeps the query" "$(curl -s -o /dev/null -w '%{redirect_url}' "$H/static/sub?x=1")" "$H/static/sub/?x=1"
expect "escaped slash ends a dot-dot" "$(curl -s --path-as-is "$H/static/sub/..%2fa.txt")" "plain file"
expect "single-dot segment" "$(curl -s --path-as-is "$H/static/./a.txt")" "plain file"
expect "escaped slash ends a single dot" "$(curl -s --path-as-is "$H/static/.%2fa.txt")" "plain file"
code --path-as-is "$H/static/sub/." > /dev/null
expect "a path ending in a single dot: still serving" "$(curl -s "$H/health")" "healthy"
HEAD413=$(printf 'HEAD /health HTTP/1.1\r\nHost: a\r\nContent-Length: 1048577\r\n\r\n' | curl -s --max-time 3 telnet://127.0.0.1:$P_HTTP || true)
contains "HEAD over the body limit: 413" "$HEAD413" "HTTP/1.1 413"
expect "HEAD over the body limit: no body" "$(printf '%s' "$HEAD413" | tr -d '\r' | sed '1,/^$/d' | wc -c | tr -d ' ')" "0"
TWO=$(printf 'GET /static/a.txt HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\nGET /health HTTP/1.1\r\nHost: a\r\n\r\n' | curl -s --max-time 3 telnet://127.0.0.1:$P_HTTP || true)
contains "static: Connection: close answered" "$TWO" "plain file"
lacks "static: Connection: close closes" "$TWO" "healthy"

# ── byte ranges ────────────────────────────────────────────────────
D="$H/static/d.txt"
contains "Accept-Ranges on a whole file" "$(curl -s -D - -o /dev/null "$D")" "Accept-Ranges: bytes"
expect "range" "$(curl -s -w ' %{http_code}' -r 2-5 "$D")" "2345 206"
contains "range: Content-Range" "$(curl -s -D - -o /dev/null -r 2-5 "$D")" "Content-Range: bytes 2-5/10"
contains "range: Content-Length" "$(curl -s -D - -o /dev/null -r 2-5 "$D")" "Content-Length: 4"
expect "suffix range" "$(curl -s -r -3 "$D")" "789"
expect "open-ended range" "$(curl -s -r 7- "$D")" "789"
expect "range past the end, clamped" "$(curl -s -r 8-100 "$D")" "89"
expect "unsatisfiable range" "$(code -r 20- "$D")" "416"
contains "416: Content-Range" "$(curl -s -D - -o /dev/null -r 20- "$D")" "Content-Range: bytes */10"
K="$H/static/k.txt"
MR=$(curl -s -D - -r 0-0,900-909 "$K" | tr -d '\r')
contains "several ranges: multipart" "$MR" "Content-Type: multipart/byteranges; boundary="
contains "several ranges: first part" "$MR" "Content-Range: bytes 0-0/1000"
contains "several ranges: second part" "$MR" "Content-Range: bytes 900-909/1000"
MRLEN=$(curl -s -D - -o /dev/null -r 0-0,900-909 "$K" | tr -d '\r' | sed -n 's/^Content-Length: //p')
expect "several ranges: Content-Length is the body" "$(curl -s -r 0-0,900-909 "$K" | wc -c | tr -d ' ')" "$MRLEN"
expect "ranges in the order asked" "$(curl -s -r 900-900,0-0 "$K" | tr -d '\r' | sed -n 's/^Content-Range: //p' | tr '\n' ' ')" "bytes 900-900/1000 bytes 0-0/1000 "
expect "overlapping ranges merged" "$(curl -s -D - -r 0-1,1-2 "$D" | tr -d '\r' | sed -n 's/^Content-Range: //p')" "bytes 0-2/10"
expect "a bad range set is ignored" "$(curl -s -w ' %{http_code}' -H 'Range: bytes=5-4' "$D")" "0123456789 200"
expect "another unit is ignored" "$(code -H 'Range: items=0-1' "$D")" "200"
expect "two Range fields: ignored" "$(code -H 'Range: bytes=0-1' -H 'Range: bytes=2-3' "$D")" "200"
expect "HEAD ignores Range" "$(curl -s -I -o /dev/null -w '%{http_code}' -r 0-1 "$D")" "200"
DET=$(curl -s -D - -o /dev/null "$D" | tr -d '\r' | sed -n 's/^ETag: //p')
expect "If-Range: the ETag" "$(code -r 0-1 -H "If-Range: $DET" "$D")" "206"
expect "If-Range: another ETag" "$(curl -s -w ' %{http_code}' -r 0-1 -H 'If-Range: "zz"' "$D")" "0123456789 200"
expect "If-Range: a weak ETag" "$(code -r 0-1 -H "If-Range: W/$DET" "$D")" "200"
DLM=$(curl -s -D - -o /dev/null "$D" | tr -d '\r' | sed -n 's/^Last-Modified: //p')
expect "If-Range: a date, the whole file" "$(code -r 0-1 -H "If-Range: $DLM" "$D")" "200"
OLM=$(curl -s -D - -o /dev/null "$H/static/old.txt" | tr -d '\r' | sed -n 's/^Last-Modified: //p')
expect "If-Range: an old date, the whole file too" "$(code -r 0-1 -H "If-Range: $OLM" "$H/static/old.txt")" "200"
expect "If-None-Match before Range" "$(code -r 0-1 -H "If-None-Match: $DET" "$D")" "304"
expect "Range kept through the proxy" "$(curl -s -r 0-3 -H 'If-Range: "t"' "$H/headers" | tr -d '\r' | grep -c -e '^Range: bytes=0-3$' -e '^If-Range: "t"$')" "2"
expect "a 206 passed back" "$(curl -s -w ' %{http_code}' -r 0-3 "$H/range")" "0123 206"
contains "a 206 passed back: Content-Range" "$(curl -s -D - -o /dev/null -r 0-3 "$H/range")" "Content-Range: bytes 0-3/10"

# ── proxying ───────────────────────────────────────────────────────
expect "proxied" "$(curl -s "$H/")" "upstream ok"
HD=$(curl -s -H 'Connection: keep-alive, X-Drop-Me' -H 'X-Drop-Me: 1' -H 'Keep-Alive: 5' -H 'X-Keep: yes' "$H/headers")
contains "X-Forwarded-For added" "$HD" "X-Forwarded-For: 127.0.0.1"
contains "X-Forwarded-Proto added" "$HD" "X-Forwarded-Proto: http"
contains "Host kept" "$HD" "Host: 127.0.0.1:$P_HTTP"
contains "end-to-end header kept" "$HD" "X-Keep: yes"
lacks "Keep-Alive dropped" "$HD" "Keep-Alive: 5"
lacks "Connection-listed header dropped" "$HD" "X-Drop-Me"
expect "POST body" "$(curl -s --data-binary 'hello body' "$H/echo")" "hello body"
CH=$(curl -s -H 'Transfer-Encoding: chunked' --data-binary 'chunk payload' "$H/echo")
contains "chunked request body" "$CH" "chunk payload"
expect "chunked response" "$(curl -s "$H/chunked")" "hello chunked world"
expect "chunked, decoded for HTTP/1.0" "$(curl -s --http1.0 "$H/chunked")" "hello chunked world"
expect "response to the close" "$(curl -s "$H/close")" "until close"
contains "to the close: chunked for HTTP/1.1" "$(curl -s -D - -o /dev/null "$H/close")" "Transfer-Encoding: chunked"
# …and a reset is no close: the half that came is not passed off as whole
RST=$(head -c 100000 /dev/zero | curl -s --data-binary @- "$H/cut" && echo " whole" || echo " cut")
expect "reset upstream: the client is told the body is cut" "$RST" "half cut"
expect "chunked body over the limit" "$(head -c 1100000 /dev/zero | curl -s -o /dev/null -w '%{http_code}' -H 'Transfer-Encoding: chunked' --data-binary @- "$H/echo")" "413"
expect "body over the limit, fixed answer" "$(head -c 1100000 /dev/zero | curl -s -o /dev/null -w '%{http_code}' --data-binary @- "$H/health")" "413"
NOHOST=$(printf 'GET /headers HTTP/1.0\r\n\r\n' | curl -s --max-time 3 telnet://127.0.0.1:$P_HTTP || true)
contains "HTTP/1.0 without Host: the upstream's name" "$NOHOST" "Host: app"
ABSQ=$(printf 'GET http://a?next=/static/a.txt HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n' | curl -s --max-time 3 telnet://127.0.0.1:$P_HTTP || true)
contains "absolute form without a path: routed as / (proxied)" "$ABSQ" "HTTP/1.1 200 X"
lacks "absolute form without a path: not the query's path" "$ABSQ" "plain file"
ABS=$(printf 'GET http://Target.example:81/headers HTTP/1.1\r\nHost: other\r\nConnection: close\r\n\r\n' | curl -s --max-time 3 telnet://127.0.0.1:$P_HTTP || true)
contains "absolute form: origin form upstream" "$ABS" "GET /headers HTTP/1.1"
contains "absolute form: the target's authority as Host" "$ABS" "Host: Target.example:81"
lacks "absolute form: the client's Host dropped" "$ABS" "Host: other"
XFF=$(curl -s -H 'Connection: X-Forwarded-For' -H 'X-Forwarded-For: 6.6.6.6' "$H/headers")
lacks "a nominated X-Forwarded-For is not kept" "$XFF" "6.6.6.6"
expect "2 MiB response" "$(curl -s "$H/big" | wc -c | tr -d ' ')" "2097152"
expect "upstream status" "$(code "$H/status/418")" "418"
expect "body over the limit" "$(head -c 1100000 /dev/zero | curl -s -o /dev/null -w '%{http_code}' --data-binary @- "$H/echo")" "413"
# each answered 200 with a nonempty number, then compared
conn_id() {
    local r; r=$(curl -s -w '\n%{http_code}' "$H/conn") || r=""
    [ "${r##*$'\n'}" = 200 ] || { echo "status:${r##*$'\n'}"; return; }
    echo "${r%$'\n'*}"
}
C1=$(conn_id); C2=$(conn_id); C3=$(conn_id)
for c in "$C1" "$C2" "$C3"; do case "$c" in ''|*[!0-9]*) fail "connection ids: [$C1 $C2 $C3]" ;; esac; done
expect "upstream connection reused" "$C1 $C2" "$C3 $C3"
expect "dead upstream" "$(code "$H/dead/x")" "502"
PIPE=$(printf 'GET /health HTTP/1.1\r\nHost: a\r\n\r\nGET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n' | curl -s --max-time 3 telnet://127.0.0.1:$P_HTTP || true)
contains "pipelined: first" "$PIPE" "healthy"
contains "pipelined: second" "$PIPE" "upstream ok"

# ── malformed and smuggling attempts ───────────────────────────────
raw() { printf "$1" | curl -s --max-time 3 telnet://127.0.0.1:$P_HTTP | head -1 | tr -d '\r' || true; }
expect "CL + TE refused" "$(raw 'POST /echo HTTP/1.1\r\nHost: a\r\nContent-Length: 4\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n')" "HTTP/1.1 400 Bad Request"
expect "two Content-Lengths refused" "$(raw 'POST /echo HTTP/1.1\r\nHost: a\r\nContent-Length: 4\r\nContent-Length: 5\r\n\r\nabcd')" "HTTP/1.1 400 Bad Request"
expect "unknown coding refused" "$(raw 'POST /echo HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: gzip\r\n\r\n')" "HTTP/1.1 501 Not Implemented"
expect "space before colon refused" "$(raw 'GET / HTTP/1.1\r\nHost : a\r\n\r\n')" "HTTP/1.1 400 Bad Request"
expect "obs-fold refused" "$(raw 'GET / HTTP/1.1\r\nHost: a\r\nX: 1\r\n  2\r\n\r\n')" "HTTP/1.1 400 Bad Request"
expect "HTTP/1.1 without Host" "$(raw 'GET / HTTP/1.1\r\n\r\n')" "HTTP/1.1 400 Bad Request"
expect "bad version" "$(raw 'GET / HTTP/2.0\r\nHost: a\r\n\r\n')" "HTTP/1.1 505 HTTP Version Not Supported"
expect "head too large" "$(code -H "X-Big: $(head -c 20000 /dev/zero | tr '\0' a)" "$H/")" "431"
expect "space inside Host refused" "$(raw 'GET / HTTP/1.1\r\nHost: a b\r\n\r\n')" "HTTP/1.1 400 Bad Request"
# a head that never ends is given client_header_timeout_ms, not the idle time
# (bash's /dev/tcp: the read ends when the server closes, not when the
# sender stops)
T0=$(date +%s%N)
exec 3<>"/dev/tcp/127.0.0.1/$P_HTTP"
printf 'GET / HTTP/1.1\r\nHost: a\r\n' >&3
timeout 5 cat <&3 > /dev/null || true
exec 3<&- 3>&-
T1=$(( ($(date +%s%N) - T0) / 1000000 ))
# (not before it either: 1000 ms configured, a little early for the
# millisecond clock)
[ "$T1" -ge 900 ] && [ "$T1" -lt 3500 ] || fail "unfinished head closed at the header timeout: took ${T1} ms"
ok "unfinished head closed at the header timeout"

# ── HTTP/2 ─────────────────────────────────────────────────────────
if curl --version | grep -q HTTP2; then
    H2() { curl -s --http2-prior-knowledge "$@"; }
    expect "h2c: spoken" "$(H2 -o /dev/null -w '%{http_version} %{http_code}' "$H/health")" "2 200"
    expect "h2c: fixed answer" "$(H2 "$H/health")" "healthy"
    expect "h2c: proxied" "$(H2 "$H/")" "upstream ok"
    HD2=$(H2 -H 'Cookie: a=1' -H 'Cookie: b=2' "$H/headers")
    contains "h2c: :authority is the Host" "$HD2" "Host: 127.0.0.1:$P_HTTP"
    contains "h2c: X-Forwarded-Proto" "$HD2" "X-Forwarded-Proto: http"
    contains "h2c: cookies joined" "$HD2" "cookie: a=1; b=2"
    contains "h2c: upstream asked by HTTP/1.1" "$HD2" "GET /headers HTTP/1.1"
    expect "h2c: POST body" "$(H2 --data-binary 'hello body' "$H/echo")" "hello body"
    # a client that waits for 100 Continue gets it at once (curl gives up
    # waiting after a second and sends anyway)
    E2=$(head -c 2000 /dev/zero | tr '\0' e | H2 -H 'Expect: 100-continue' --data-binary @- -w ' %{time_total}' "$H/echo")
    contains "h2c: 100 Continue, the body" "$E2" "eeeeeeeeee"
    awk -v t="${E2##* }" 'BEGIN { exit !(t < 0.8) }' || fail "h2c: 100 Continue sent: took ${E2##* } s"
    ok "h2c: 100 Continue sent"
    CH2=$(printf 'stream body' | H2 -T - -X POST -D - "$H/echo" | tr -d '\r')
    contains "h2c: a body with no length goes up chunked" "$CH2" "x-framing: chunked"
    contains "h2c: …whole" "$CH2" "stream body"
    expect "h2c: chunked response" "$(H2 "$H/chunked")" "hello chunked world"
    expect "h2c: response to the close" "$(H2 "$H/close")" "until close"
    contains "h2c: reset upstream: the body is cut" "$(head -c 100000 /dev/zero | H2 --data-binary @- "$H/cut" && echo " whole" || echo " cut")" " cut"
    expect "h2c: 2 MiB response" "$(H2 "$H/big" | wc -c | tr -d ' ')" "2097152"
    expect "h2c: upstream status" "$(H2 -o /dev/null -w '%{http_code}' "$H/status/418")" "418"
    expect "h2c: dead upstream" "$(H2 -o /dev/null -w '%{http_code}' "$H/dead/x")" "502"
    expect "h2c: static file" "$(H2 "$H/static/a.txt")" "plain file"
    expect "h2c: missing file" "$(H2 -o /dev/null -w '%{http_code}' "$H/static/nope")" "404"
    expect "h2c: HEAD" "$(H2 -I -o /dev/null -w '%{http_code} %{size_download}' "$H/static/a.txt")" "200 0"
    expect "h2c: range" "$(H2 -w ' %{http_code}' -r 2-5 "$D")" "2345 206"
    M2LEN=$(H2 -D - -o /dev/null -r 0-0,900-909 "$K" | tr -d '\r' | sed -n 's/^content-length: //p')
    expect "h2c: multipart range, length and body agree" "$(H2 -r 0-0,900-909 "$K" | wc -c | tr -d ' ')" "$M2LEN"
    expect "h2c: a passed-back 206" "$(H2 -w ' %{http_code}' -r 0-3 "$H/range")" "0123 206"
    expect "h2c: 301 with Location" "$(H2 -o /dev/null -w '%{http_code} %{redirect_url}' "$H/old/x")" "301 https://example.com/"
    lacks "h2c: no connection-specific fields" "$(H2 -D - -o /dev/null "$H/close" | tr -d '\r' | tr 'A-Z' 'a-z')" "connection:"
    # one connection, two streams: the fast one does not wait for the slow
    MUX=$(H2 -Z -w '%{url_effective} %{time_total} %{num_connects}\n' -o /dev/null -o /dev/null "$H/slow" "$H/health" | sort)
    FAST=$(printf '%s\n' "$MUX" | awk '/health/ {print $2}')
    SLOW=$(printf '%s\n' "$MUX" | awk '/slow/ {print $2}')
    awk -v f="$FAST" -v s="$SLOW" 'BEGIN { exit !(f < 0.4 && s >= 0.7) }' || fail "h2c: streams multiplexed: [$MUX]"
    ok "h2c: a slow stream holds no other back"
    expect "h2c: one connection for both" "$(printf '%s\n' "$MUX" | awk '{n+=$3} END {print n}')" "1"
    expect "h2 over TLS, by ALPN" "$(curl -sk --http2 -o /dev/null -w '%{http_version}' "https://127.0.0.1:$P_TLS/")" "2"
    contains "h2 over TLS: X-Forwarded-Proto https" "$(curl -sk --http2 "https://127.0.0.1:$P_TLS/headers")" "X-Forwarded-Proto: https"
    expect "HTTP/1.1 still served beside it" "$(curl -sk --http1.1 -o /dev/null -w '%{http_version}' "https://127.0.0.1:$P_TLS/")" "1.1"
    if command -v h2spec > /dev/null; then
        expect "h2spec (h2c)" "$(h2spec -h 127.0.0.1 -p "$P_HTTP" -P /health 2>&1 | tail -1)" "146 tests, 145 passed, 0 skipped, 1 failed"
        # the one: an invalid preface on a port that also speaks HTTP/1.1 is
        # taken for an HTTP/1.1 request (answered 400), not a GOAWAY
        contains "h2spec: the one failure is the invalid preface" "$(h2spec -h 127.0.0.1 -p "$P_HTTP" -P /health 2>&1 | grep -A1 '×' | head -2)" "invalid connection preface"
    fi
fi

# ── TLS ────────────────────────────────────────────────────────────
TP=$("$W/tls_probe" "$P_TLS" /)
contains "TLS: X25519MLKEM768 chosen" "$TP" "group=4588"
contains "TLS: ML-DSA-65 certificate shown" "$TP" "sig=2309"
contains "TLS: proxied" "$TP" "HTTP/1.1 200"
expect "TLS: a classical client still served" "$(curl -sk --curves X25519 "https://127.0.0.1:$P_TLS/")" "upstream ok"
contains "TLS: X-Forwarded-Proto https" "$(curl -sk "https://127.0.0.1:$P_TLS/headers")" "X-Forwarded-Proto: https"
if command -v openssl > /dev/null; then
    # a connection quiet for longer than the 100 ms buffer hold keeps going
    IDLE=$( (printf 'GET / HTTP/1.1\r\nHost: a\r\n\r\n'; sleep 0.5; printf 'GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n'; sleep 1) \
        | openssl s_client -quiet -connect 127.0.0.1:$P_TLS 2>/dev/null | grep -c 'HTTP/1.1 200' || true)
    expect "TLS: keep-alive across a quiet spell" "$IDLE" "2"
    # the header timeout holds over TLS: the record layer's reads keep the
    # head's deadline
    # (the time s_client ends, not the pipeline: its feeder sleeps on)
    T0=$(date +%s%N)
    (printf 'GET / HTTP/1.1\r\nHost: a\r\n'; sleep 5) \
        | { timeout 6 openssl s_client -quiet -connect 127.0.0.1:$P_TLS > /dev/null 2>&1; date +%s%N > "$W/tls_end"; } || true
    T1=$(( ($(cat "$W/tls_end") - T0) / 1000000 ))
    [ "$T1" -ge 900 ] && [ "$T1" -lt 3500 ] || fail "TLS: unfinished head closed at the header timeout: took ${T1} ms"
    ok "TLS: unfinished head closed at the header timeout (${T1} ms)"
fi

# ── HTTP/3 ─────────────────────────────────────────────────────────
H3() { "$W/h3_probe" "$P_TLS" "$@"; }
contains "Alt-Svc offers HTTP/3 (HTTP/1.1)" "$(curl -sk --http1.1 -D - -o /dev/null "https://127.0.0.1:$P_TLS/health" | tr -d '\r')" "Alt-Svc: h3=\":$P_TLS\"; ma=86400"
lacks "no Alt-Svc on a plain address" "$(curl -s -D - -o /dev/null "$H/health" | tr -d '\r')" "Alt-Svc"
if curl --version | grep -q HTTP2; then
    contains "Alt-Svc offers HTTP/3 (HTTP/2)" "$(curl -sk --http2 -D - -o /dev/null "https://127.0.0.1:$P_TLS/health" | tr -d '\r')" "alt-svc: h3="
fi
contains "Alt-Svc on proxied answers too" "$(curl -sk --http1.1 -D - -o /dev/null "https://127.0.0.1:$P_TLS/" | tr -d '\r')" "Alt-Svc: h3="
contains "h3: fixed answer" "$(H3 GET /health)" "status=200"
contains "h3: X25519MLKEM768" "$(H3 GET /health)" "pq=T"
contains "h3: fixed answer body" "$(H3 GET /health)" "body=healthy"
contains "h3: proxied" "$(H3 GET /)" "body=upstream ok"
HD3=$(H3 GET /headers)
contains "h3: :authority is the Host" "$HD3" "Host: localhost"
contains "h3: X-Forwarded-Proto https" "$HD3" "X-Forwarded-Proto: https"
contains "h3: X-Forwarded-For" "$HD3" "X-Forwarded-For: 127.0.0.1"
contains "h3: static file" "$(H3 GET /static/a.txt)" "body=plain file"
R3=$(H3 GET /static/d.txt 0 "range: bytes=2-5")
contains "h3: range" "$R3" "status=206"
contains "h3: range body" "$R3" "body=2345"
contains "h3: a body without a length goes up chunked" "$(H3 POST /echo 300000)" "status=200"
contains "h3: 2 MiB response" "$(H3 GET /big)" "len=2097152"
contains "h3: chunked response" "$(H3 GET /chunked)" "body=hello chunked world"
contains "h3: response to the close" "$(H3 GET /close)" "body=until close"
contains "h3: upstream status" "$(H3 GET /status/418)" "status=418"
contains "h3: missing file" "$(H3 GET /static/nope)" "status=404"
lacks "h3: no connection-specific fields" "$(H3 GET /close | tr 'A-Z' 'a-z')" "connection:"
# one listener loop, two connections: the fast one does not wait for the slow
H3 GET /slow > "$W/h3slow" &
SL=$!
sleep 0.2
F3=$(H3 GET /health)
wait "$SL"
FMS=$(printf '%s' "$F3" | sed -n 's/.* ms=\([0-9]*\).*/\1/p' | head -1)
contains "h3: slow answered" "$(cat "$W/h3slow")" "body=slow"
[ -n "$FMS" ] && [ "$FMS" -lt 400 ] || fail "h3: a slow stream holds no other back: fast took [$FMS] ms"
ok "h3: a slow stream holds no other back"

# ── WebSocket tunnels ──────────────────────────────────────────────
WS() { "$W/ws_probe" "$@"; }
expect "ws: an echo through the tunnel" "$(WS "$P_HTTP" /ws 0 echo)" "echo=hello websocket"
contains "ws: 8 MB each way, 4 messages in flight" "$(WS "$P_HTTP" /ws 0 big 8 4)" "ok=T"
expect "wss: an echo through the tunnel" "$(WS "$P_TLS" /ws 1 echo)" "echo=hello websocket"
contains "wss: 8 MB each way" "$(WS "$P_TLS" /ws 1 big 8 4)" "ok=T"
UPH=$(curl -s -H 'Connection: Upgrade' -H 'Upgrade: websocket' "$H/headers")
contains "ws: the upgrade goes on (Upgrade)" "$UPH" "Upgrade: websocket"
contains "ws: the upgrade goes on (Connection)" "$UPH" "Connection: upgrade"
lacks "ws: h2c is this hop's, never passed on" "$(curl -s -H 'Connection: Upgrade' -H 'Upgrade: h2c' "$H/headers")" "Upgrade"
lacks "ws: nor in a list with another protocol" "$(curl -s -H 'Connection: Upgrade' -H 'Upgrade: websocket, h2c' "$H/headers")" "Upgrade"
expect "ws: a 101 to a protocol not offered is a broken upstream" "$(code -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' -H 'Sec-WebSocket-Version: 13' "$H/switch-other")" "502"
lacks "ws: websocket = false passes no upgrade" "$(curl -s -H 'Connection: Upgrade' -H 'Upgrade: websocket' "$H/nows/headers")" "Upgrade"
expect "ws: websocket = false: no switch" "$(WS "$P_HTTP" /nows/ws 0 echo)" "error=WsClientBadStatus"
expect "ws: a 101 nobody asked for is a broken upstream" "$(code "$H/status/101")" "502"
CA=$(WS "$P_HTTP" /ws 0 idle | sed -n 's/closed_after=//p')
[ -n "$CA" ] && [ "$CA" -ge 1300 ] && [ "$CA" -lt 2500 ] || fail "ws: an idle tunnel closes at websocket_idle_timeout_ms (1500): after [$CA] ms"
ok "ws: an idle tunnel closes at websocket_idle_timeout_ms (${CA} ms)"
H2W=$(WS "$P_HTTP" /ws 0 h2echo)
contains "h2c: extended CONNECT answered 200" "$H2W" "status=200"
contains "h2c: an echo through the tunnel" "$H2W" "echo=hello websocket"
contains "h2: an echo through the tunnel (TLS)" "$(WS "$P_TLS" /ws 1 h2echo)" "echo=hello websocket"
contains "h2: 8 MB each way" "$(WS "$P_TLS" /ws 1 h2big 8)" "ok=T"
expect "h2: websocket = false refuses the CONNECT" "$(WS "$P_TLS" /nows/ws 1 h2echo)" "status=501"
expect "h2: an upstream accept that is not the key's is a broken upstream" "$(WS "$P_TLS" /ws-badaccept 1 h2echo)" "status=502"
H3W=$(WS "$P_TLS" /ws 1 h3echo)
contains "h3: extended CONNECT answered 200" "$H3W" "status=200"
contains "h3: an echo through the tunnel" "$H3W" "echo=hello websocket"
contains "h3: 2 MB each way" "$(WS "$P_TLS" /ws 1 h3big 2)" "ok=T"
expect "h3: websocket = false refuses the CONNECT" "$(WS "$P_TLS" /nows/ws 1 h3echo)" "status=501"

# ── several certificates on one address (SNI), renewed on disk ─────
# Three hosts on one TLS address, each with its own certificate, shown
# over HTTP/1.1, HTTP/2 and HTTP/3 by the name the client asks for; then
# one certificate replaced on disk: new connections get the new one
# within 2 s, and a connection made before carries on. The first server
# also holds *.test, so b.test and c.test check that an exact name wins
# over a wildcard listed before it, for the certificate and the content
# alike.
P_SNI=$((P_HTTP + 4))
mkdir -p "$W/sni" "$W/sni2"
for h in a.test b.test c.test; do (cd "$W/sni" && "$W/nproxy" --gen-cert "$h" > /dev/null); done
(cd "$W/sni2" && "$W/nproxy" --gen-cert a.test > /dev/null)
{
    printf '[global]\naccess_log = "off"\n'
    for h in a.test b.test c.test; do
        W1=""; [ "$h" = a.test ] && W1=', "*.test"'
        # (c.test written as an absolute name, in capitals: the same name)
        N="$h"; [ "$h" = c.test ] && N="C.Test."
        printf '[[server]]\nlisten = ["127.0.0.1:%s"]\nserver_name = ["%s"%s]\n' "$P_SNI" "$N" "$W1"
        printf 'tls_cert = "%s/sni/%s.pem"\ntls_key = "%s/sni/%s.key"\n' "$W" "$h" "$W" "$h"
        printf 'location = [ { exact = "/who", return = 200, body = "%s\\n" } ]\n' "$h"
    done
} > "$W/sni.toml"
"$W/nproxy" -t -c "$W/sni.toml" > /dev/null || fail "SNI: config check"
ok "SNI: three certificates on one address pass the config check"
NURL_WORKERS=2 "$W/nproxy" -c "$W/sni.toml" > "$W/sni.log" 2>&1 & NPS=$!; PIDS+=($NPS)
for _ in $(seq 1 100); do curl -sk -o /dev/null --resolve "a.test:$P_SNI:127.0.0.1" "https://a.test:$P_SNI/who" && break; sleep 0.05; done
# the subject of the certificate shown for NAME (curl reports it), and the answer
SUBJ() { curl -svk "$@" 2>&1 | tr -d '\r' | sed -n 's/^\*  *subject: *//p' | head -1; }
for h in a.test b.test c.test; do
    R=(--resolve "$h:$P_SNI:127.0.0.1" "https://$h:$P_SNI/who")
    contains "SNI h1: $h is shown its own certificate" "$(SUBJ --http1.1 "${R[@]}")" "CN=$h"
    expect "SNI h1: $h answered by its server" "$(curl -sk --http1.1 "${R[@]}")" "$h"
    if curl --version | grep -q HTTP2; then
        contains "SNI h2: $h is shown its own certificate" "$(SUBJ --http2 "${R[@]}")" "CN=$h"
    fi
    # HTTP/3: the probe verifies the certificate for NAME against that
    # host's own certificate alone, so only the right one connects
    contains "SNI h3: $h is shown its own certificate" "$(SSL_CERT_FILE="$W/sni/$h.pem" "$W/h3_probe" --name "$h" --verify "$P_SNI" GET /who)" "body=$h"
done
expect "SNI: an absolute Host (trailing dot) is the same server" "$(curl -sk -H 'Host: c.test.' --resolve "a.test:$P_SNI:127.0.0.1" "https://a.test:$P_SNI/who")" "c.test"
contains "SNI: a name under the first server's wildcard gets its certificate" "$(SUBJ --resolve "z.test:$P_SNI:127.0.0.1" "https://z.test:$P_SNI/who")" "CN=a.test"
expect "SNI: …and its content" "$(curl -sk --resolve "z.test:$P_SNI:127.0.0.1" "https://z.test:$P_SNI/who")" "a.test"
contains "SNI: an unknown name gets the first server's certificate" "$(SUBJ --resolve "z.example:$P_SNI:127.0.0.1" "https://z.example:$P_SNI/who")" "CN=a.test"
expect "SNI h3: the wrong certificate does not verify" "$(SSL_CERT_FILE="$W/sni/b.test.pem" "$W/h3_probe" --name a.test --verify "$P_SNI" GET /who | head -1)" "status=connect-failed"
if command -v openssl > /dev/null; then
# a connection made before the renewal (a keep-alive TLS client)
mkfifo "$W/held_in"
{ openssl s_client -quiet -connect "127.0.0.1:$P_SNI" -servername a.test < "$W/held_in" > "$W/held_out" 2>/dev/null; } &
HELD=$!
exec 7> "$W/held_in"
printf 'GET /who HTTP/1.1\r\nHost: a.test\r\n\r\n' >&7
for _ in $(seq 1 100); do grep -q 'a.test' "$W/held_out" 2>/dev/null && break; sleep 0.05; done
contains "renewal: a connection before it is served" "$(cat "$W/held_out")" "a.test"
OLD=$(openssl x509 -noout -fingerprint -sha256 -in "$W/sni/a.test.pem")
NEW=$(openssl x509 -noout -fingerprint -sha256 -in "$W/sni2/a.test.pem")
[ "$OLD" != "$NEW" ] || fail "renewal: the new certificate is a new one"
SHOWN() { echo | openssl s_client -connect "127.0.0.1:$P_SNI" -servername a.test 2>/dev/null | openssl x509 -noout -fingerprint -sha256; }
expect "renewal: the old certificate before it" "$(SHOWN)" "$OLD"
# a half-written renewal (the key not yet the certificate's) is refused
# and the old pair stays
cp "$W/sni2/a.test.pem" "$W/sni/a.test.pem"
for _ in $(seq 1 30); do grep -q 'the one loaded before stays' "$W/sni.log" && break; sleep 0.1; done
contains "renewal: a certificate without its key is refused" "$(cat "$W/sni.log")" "not the certificate's"
expect "renewal: the old pair stays meanwhile" "$(SHOWN)" "$OLD"
T0=$(date +%s%N)
cp "$W/sni2/a.test.key" "$W/sni/a.test.key"
got=""
for _ in $(seq 1 40); do [ "$(SHOWN)" = "$NEW" ] && { got=1; break; }; sleep 0.05; done
T1=$(date +%s%N)
[ -n "$got" ] || fail "renewal: the new certificate is served (still the old after 2 s)"
MS=$(( (T1 - T0) / 1000000 ))
[ "$MS" -le 2000 ] || fail "renewal: the new certificate within 2 s (took $MS ms)"
ok "renewal: the new certificate served to new connections after $MS ms"
contains "SNI h3: the renewed certificate" "$(SSL_CERT_FILE="$W/sni2/a.test.pem" "$W/h3_probe" --name a.test --verify "$P_SNI" GET /who)" "body=a.test"
printf 'GET /who HTTP/1.1\r\nHost: a.test\r\nConnection: close\r\n\r\n' >&7
exec 7>&-
wait "$HELD" || true
expect "renewal: the connection before it carried on" "$(grep -c '^a.test' "$W/held_out")" "2"
# SIGHUP reads them again at once (nothing changed: the same certificate)
kill -HUP "$NPS"
for _ in $(seq 1 30); do [ "$(grep -c 'certificate reloaded' "$W/sni.log")" -ge 4 ] && break; sleep 0.05; done
expect "SIGHUP: the certificates are read again" "$(grep -c 'certificate reloaded' "$W/sni.log")" "4"
expect "SIGHUP: still serving" "$(SHOWN)" "$NEW"
# strict_sni: a name no server has is refused
sed -i 's/^access_log = "off"$/access_log = "off"\nstrict_sni = true/' "$W/sni.toml"
kill -TERM "$NPS"; wait "$NPS" 2>/dev/null || true
NURL_WORKERS=2 "$W/nproxy" -c "$W/sni.toml" > "$W/sni.log" 2>&1 & NPS=$!; PIDS+=($NPS)
for _ in $(seq 1 100); do curl -sk -o /dev/null --resolve "a.test:$P_SNI:127.0.0.1" "https://a.test:$P_SNI/who" && break; sleep 0.05; done
expect "strict_sni: a known name served" "$(curl -sk --resolve "b.test:$P_SNI:127.0.0.1" "https://b.test:$P_SNI/who")" "b.test"
contains "strict_sni: an unknown name refused (unrecognized_name)" "$(echo | openssl s_client -connect "127.0.0.1:$P_SNI" -servername z.example 2>&1)" "unrecognized name"
kill -TERM "$NPS"; wait "$NPS" 2>/dev/null || true
else
    echo "skip SNI renewal, SIGHUP and strict_sni checks: no openssl"
    kill -TERM "$NPS"; wait "$NPS" 2>/dev/null || true
fi
lacks "SNI: no panic" "$(cat "$W/sni.log")" "panic"

# ── access log (flushed every second) ──────────────────────────────
sleep 1.3
contains "access log" "$(cat "$W/access.log")" "\"GET /health HTTP/1.1\" 200 8"
contains "access log: HTTP/3" "$(cat "$W/access.log")" "\"GET /health HTTP/3.0\" 200 8"
if curl --version | grep -q HTTP2; then contains "access log: HTTP/2" "$(cat "$W/access.log")" "\"GET /health HTTP/2.0\" 200 8"; fi
contains "access log: a multipart answer counts its framing" "$(cat "$W/access.log")" "\"GET /static/k.txt HTTP/1.1\" 206 $MRLEN "
contains "access log: a WebSocket tunnel" "$(cat "$W/access.log")" "\"GET /ws HTTP/1.1\" 101 "
contains "access log: a WebSocket over HTTP/2" "$(cat "$W/access.log")" "\"GET /ws HTTP/2.0\" 200 "

# ── graceful stop ──────────────────────────────────────────────────
# (an HTTP/2 stream under way when the stop comes is answered first)
SBASE=$(grep -c '^slow: started' "$W/up.log" || true)
if curl --version | grep -q HTTP2; then
    curl -s --http2-prior-knowledge -w ' %{http_code}' "$H/slow" > "$W/h2drain" &
    DR=$!
fi
"$W/h3_probe" "$P_TLS" GET /slow > "$W/h3drain" &
D3=$!
# both requests have reached the upstream before the stop
want=$((SBASE + 1))
curl --version | grep -q HTTP2 && want=$((want + 1))
got=0
for _ in $(seq 1 100); do [ "$(grep -c '^slow: started' "$W/up.log" || true)" -ge "$want" ] && { got=1; break; }; sleep 0.05; done
[ "$got" = 1 ] || fail "drain: the slow requests never reached the upstream (the stop would test nothing)"
kill -TERM "$NP"
for _ in $(seq 1 60); do kill -0 "$NP" 2>/dev/null || break; sleep 0.05; done
if kill -0 "$NP" 2>/dev/null; then fail "SIGTERM stops"; fi
ok "SIGTERM stops"
wait "$D3" || true
contains "h3: the stream under way finished" "$(cat "$W/h3drain")" "body=slow"
if curl --version | grep -q HTTP2; then
    wait "$DR" || true
    expect "h2: the stream under way finished" "$(tr -d '\n' < "$W/h2drain")" "slow 200"
fi
lacks "no panic" "$(cat "$W/np.log")" "panic"

echo "nproxy: all checks passed"

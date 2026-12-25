#!/usr/bin/env bash
# packages/nproxy/tests/cache_test.sh — nproxy's response cache end to end.
#
# Builds nproxy and tests/support/cache_upstream.nu, whose every answer
# carries how many requests reached its route: an answer from the cache
# repeats the count it was stored with. Checks a hit and a miss, HEAD and
# conditional requests answered from the cache, a revalidation by 304,
# Vary, request coalescing (concurrent misses, one upstream request),
# what is never stored (no-store, private, Set-Cookie, too large),
# chunked bodies, invalidation by an unsafe method, stale-if-error,
# request no-cache, and a hit over HTTP/2.
#
#   packages/nproxy/tests/cache_test.sh        from the repository root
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
P_HTTP=${NPROXY_CACHE_TEST_PORT:-18290}
case "$P_HTTP" in ''|*[!0-9]*) echo "NPROXY_CACHE_TEST_PORT is a port number"; exit 1 ;; esac
P_UP=$((P_HTTP + 1))

fail() { echo "FAIL $*"; [ -f "$W/np.log" ] && tail -20 "$W/np.log"; exit 1; }
ok() { echo "ok $*"; }
expect() { # what got want
    [ "$2" = "$3" ] || fail "$1: got [$2] want [$3]"
    ok "$1"
}
contains() { # what haystack needle
    case "$2" in *"$3"*) ok "$1" ;; *) fail "$1: [$3] not in [$2]" ;; esac
}

for t in nproxy:src/main.nu cache_upstream:tests/support/cache_upstream.nu; do
    "$PKG/tests/build.sh" "$W" "${t#*:}" "$W/${t%%:*}" > "$W/build.log" 2>&1 || { cat "$W/build.log"; fail "build ${t%%:*}"; }
done
ok "built"

cat > "$W/np.toml" <<EOF
[global]
access_log = "off"

[[upstream]]
name = "app"
servers = ["127.0.0.1:$P_UP"]

[[cache]]
name = "main"
max_mem = 4194304
max_object = 100000
lock_timeout_ms = 3000

[[server]]
listen = ["127.0.0.1:$P_HTTP"]
location = [
  { path = "/c/", proxy_pass = "app", cache = "main" },
  { path = "/_purge/", purge = "main" },
  { path = "/", proxy_pass = "app" },
]
EOF

"$W/nproxy" -t -c "$W/np.toml" > /dev/null || fail "config check"
ok "config check"
printf '[[upstream]]\nname = "a"\nservers = ["127.0.0.1:1"]\n[[server]]\nlisten = ["127.0.0.1:1"]\nlocation = [ { path = "/", proxy_pass = "a", cache = "nowhere" } ]\n' > "$W/bad.toml"
if "$W/nproxy" -t -c "$W/bad.toml" > /dev/null 2>&1; then fail "a location naming no cache zone is refused"; fi
ok "a location naming no cache zone is refused"

"$W/cache_upstream" "$P_UP" > "$W/up.log" 2>&1 & PIDS+=($!)
NURL_WORKERS=2 "$W/nproxy" -c "$W/np.toml" > "$W/np.log" 2>&1 & PIDS+=($!)
for _ in $(seq 1 100); do
    curl -s -o /dev/null "http://127.0.0.1:$P_UP/stats/0" && curl -s -o /dev/null "http://127.0.0.1:$P_HTTP/stats/0" && break
    sleep 0.05
done

H="http://127.0.0.1:$P_HTTP"
body() { curl -s "$@"; }
head_of() { curl -s -D - -o /dev/null "$@" | tr -d '\r'; }
stats() { curl -s "http://127.0.0.1:$P_UP/stats/$1"; }

# a miss, stored; then hits with the stored body
contains "miss: Cache-Status" "$(head_of "$H/c/fresh")" "Cache-Status: nproxy; fwd=uri-miss"
expect "hit: the stored body" "$(body "$H/c/fresh")" "fresh 1"
hh="$(head_of "$H/c/fresh")"
contains "hit: Cache-Status" "$hh" "Cache-Status: nproxy; hit; ttl="
contains "hit: Age" "$hh" "Age: "
contains "hit: Content-Length" "$hh" "Content-Length: 8"
expect "hit: the upstream asked once" "$(stats 0)" "count 1"
expect "HEAD answered from the GET's entry" "$(curl -s -I "$H/c/fresh" | tr -d '\r' | head -1)" "HTTP/1.1 200 X"
# (a raw exchange: nothing may follow the head's blank line)
exec 3<>"/dev/tcp/127.0.0.1/$P_HTTP"
printf 'HEAD /c/fresh HTTP/1.1\r\nHost: 127.0.0.1:%s\r\nConnection: close\r\n\r\n' "$P_HTTP" >&3
raw="$(cat <&3 | od -An -c | tr -d ' \n')"
exec 3<&-
case "$raw" in *'\r\n\r\n') ok "HEAD: nothing after the head" ;; *) fail "HEAD: bytes after the head: $raw" ;; esac
expect "If-None-Match answered from the cache" "$(curl -s -o /dev/null -w '%{http_code}' -H 'If-None-Match: "f"' "$H/c/fresh")" "304"
expect "…and a weak tag matches" "$(curl -s -o /dev/null -w '%{http_code}' -H 'If-None-Match: W/"f"' "$H/c/fresh")" "304"
expect "…a tag that differs gets the body" "$(body -H 'If-None-Match: "g"' "$H/c/fresh")" "fresh 1"
expect "still one upstream request" "$(stats 0)" "count 1"

# ranges from the stored response (RFC 9110 §14)
expect "range: one" "$(curl -s -w ' %{http_code}' -H 'Range: bytes=0-4' "$H/c/fresh")" "fresh 206"
contains "range: Content-Range" "$(curl -s -D - -o /dev/null -H 'Range: bytes=0-4' "$H/c/fresh" | tr -d '\r')" "Content-Range: bytes 0-4/8"
contains "range: near ranges coalesce" "$(curl -s -D - -o /dev/null -H 'Range: bytes=0-1,4-5' "$H/c/fresh" | tr -d '\r')" "Content-Range: bytes 0-5/8"
body "$H/c/mid" > /dev/null
mp="$(curl -s -D - -H 'Range: bytes=0-9,500-509' "$H/c/mid" | tr -d '\r')"
contains "range: several, multipart" "$mp" "Content-Type: multipart/byteranges; boundary="
contains "range: …each part's range" "$mp" "Content-Range: bytes 500-509/1000"
contains "range: …each part's type" "$mp" "Content-Type: text/plain"
expect "range: multipart's length is what it says" "$(curl -s -H 'Range: bytes=0-9,500-509' "$H/c/mid" | wc -c | tr -d ' ')" "$(curl -s -D - -o /dev/null -H 'Range: bytes=0-9,500-509' "$H/c/mid" | tr -d '\r' | sed -n 's/^Content-Length: //p')"
expect "range: unsatisfiable" "$(curl -s -o /dev/null -w '%{http_code}' -H 'Range: bytes=100-' "$H/c/fresh")" "416"
expect "range: If-Range not matching gets the whole" "$(curl -s -w ' %{http_code}' -H 'Range: bytes=0-4' -H 'If-Range: "other"' "$H/c/fresh")" "fresh 1
 200"
expect "range: still one upstream request" "$(stats 0)" "count 1"

# max-age=0 with a validator: every reuse is a revalidation, answered 304
expect "revalidate: first" "$(body "$H/c/etag")" "etag 1"
expect "revalidate: the stored body after a 304" "$(body "$H/c/etag")" "etag 1"
expect "revalidate: the upstream was asked" "$(stats 1)" "count 2"

# Vary: one entry per Accept-Encoding value
expect "vary: gzip" "$(body -H 'Accept-Encoding: gzip' "$H/c/vary")" "vary gzip 1"
expect "vary: gzip again" "$(body -H 'Accept-Encoding: gzip' "$H/c/vary")" "vary gzip 1"
expect "vary: br" "$(body -H 'Accept-Encoding: br' "$H/c/vary")" "vary br 2"
expect "vary: gzip still" "$(body -H 'Accept-Encoding:   gzip ' "$H/c/vary")" "vary gzip 1"

# coalescing: 100 concurrent misses on one key, one upstream request
CP=()
for i in $(seq 1 100); do curl -s -m 20 -o "$W/slow.$i" "$H/c/slow" & CP+=($!); done
# (only the clients: a bare wait would wait for the servers too)
for p in "${CP[@]}"; do wait "$p"; done
expect "coalescing: one upstream request for 100 misses" "$(stats 3)" "count 1"
expect "coalescing: every client got the body" "$(cat "$W"/slow.* | sort -u)" "slow 1"

# never stored
body "$H/c/nostore" > /dev/null
expect "no-store is not stored" "$(body "$H/c/nostore")" "nostore 2"
body "$H/c/private" > /dev/null
expect "private is not stored" "$(body "$H/c/private")" "private 2"
body "$H/c/cookie" > /dev/null
expect "Set-Cookie is not stored" "$(body "$H/c/cookie")" "cookie 2"
expect "too large: passed on whole" "$(body "$H/c/big" | wc -c | tr -d ' ')" "300000"
body "$H/c/big" > /dev/null
expect "too large: not stored" "$(stats 9)" "count 2"

# a chunked body is stored decoded and answered with a length
expect "chunked: first" "$(body "$H/c/chunked")" "chunked 1"
expect "chunked: from the cache" "$(body "$H/c/chunked")" "chunked 1"
contains "chunked: a hit has a length" "$(head_of "$H/c/chunked")" "Content-Length: 10"

# an unsafe method makes the key's entry stale (RFC 9111 §4.4)
curl -s -o /dev/null -X POST -d x "$H/c/fresh"
expect "POST invalidates" "$(body "$H/c/fresh")" "fresh 3"
expect "…and the new response is stored" "$(body "$H/c/fresh")" "fresh 3"

# request no-cache: the stored response is not used without the origin
expect "request no-cache goes to the upstream" "$(body -H 'Cache-Control: no-cache' "$H/c/fresh")" "fresh 4"

# stale-if-error: the origin fails after the entry went stale
expect "stale-if-error: stored" "$(body "$H/c/sie")" "sie 1"
sleep 2.2
expect "stale-if-error: a 500 answered with the stale entry" "$(body -w ' %{http_code}' "$H/c/sie")" "sie 1
 200"

# stale-while-revalidate: past max-age the stale entry answers at once,
# and a background revalidation replaces it
expect "swr: stored" "$(body "$H/c/swr")" "swr 1"
# (Age is whole seconds: past 2 s the entry is stale by at least one)
sleep 2.2
hh="$(curl -s -D - "$H/c/swr" | tr -d '\r')"
contains "swr: served stale at once" "$hh" "swr 1"
contains "swr: a stale hit (negative ttl)" "$hh" "ttl=-"
# (the revalidation runs on a fiber of its own: polled for, up to 5 s)
for _ in $(seq 1 50); do [ "$(body "$H/c/swr")" = "swr 2" ] && break; sleep 0.1; done
expect "swr: refreshed in the background" "$(body "$H/c/swr")" "swr 2"

# HTTP/2 to the client: a hit through the stream
expect "h2: a hit" "$(curl -s --http2-prior-knowledge "$H/c/fresh")" "fresh 4"

# purge: one URL, then a prefix
expect "purge: one URL" "$(curl -s -X PURGE "$H/_purge/c/fresh")" "purged 1"
expect "purge: refetched after" "$(body "$H/c/fresh")" "fresh 5"
expect "purge: DELETE works too" "$(curl -s -X DELETE "$H/_purge/c/fresh")" "purged 1"
body "$H/c/chunked" > /dev/null
expect "purge: a prefix" "$(curl -s -X PURGE "$H/_purge/c/*" | cut -d' ' -f1)" "purged"
expect "purge: the prefix reached /c/chunked" "$(body "$H/c/chunked")" "chunked 2"
expect "purge: nothing stored" "$(curl -s -o /dev/null -w '%{http_code}' -X PURGE "$H/_purge/c/never")" "404"
expect "purge: another method" "$(curl -s -o /dev/null -w '%{http_code}' "$H/_purge/c/fresh")" "405"

# the disk tier: a response in a file, back after a restart, purged with it
P_DISK=$((P_HTTP + 2))
mkdir -p "$W/cdisk"
cat > "$W/disk.toml" <<EOT
[global]
access_log = "off"
[[upstream]]
name = "app"
servers = ["127.0.0.1:$P_UP"]
[[cache]]
name = "d"
path = "$W/cdisk"
max_disk = 10000
[[server]]
listen = ["127.0.0.1:$P_DISK"]
location = [
  { path = "/c/", proxy_pass = "app", cache = "d" },
  { path = "/_purge/", purge = "d" },
]
EOT
D="http://127.0.0.1:$P_DISK"
start_disk() {
    NURL_WORKERS=2 "$W/nproxy" -c "$W/disk.toml" > "$W/disk.log" 2>&1 & DP=$!; PIDS+=($DP)
    for _ in $(seq 1 100); do curl -s -o /dev/null "$D/_purge/x" && break; sleep 0.05; done
}
start_disk
first="$(body "$D/c/fresh")"
body "$D/c/nocache" > /dev/null
published() { ls "$W/cdisk" | grep -cE '^[0-9a-f]{64}-[0-9]+$' || true; }
expect "disk: a file per response" "$(published)" "2"
kill "$DP"; wait "$DP" 2>/dev/null || true
# a temporary file a crash left, and a file that is not the cache's
cp "$W/cdisk/$(ls "$W/cdisk" | head -1)" "$W/cdisk/$(printf '0%.0s' $(seq 1 64))-1.tmp"
echo keep > "$W/cdisk/NOTES.txt"
start_disk
expect "disk: a temporary file is removed at start" "$(ls "$W/cdisk" | grep -c '\.tmp$' || true)" "0"
expect "disk: a file that is not the cache's is left alone" "$(cat "$W/cdisk/NOTES.txt")" "keep"
dh="$(curl -s -D - "$D/c/fresh" | tr -d '\r')"
# no-cache survives the restart: the stored response is still validated
nc0="$(stats 12)"
body "$D/c/nocache" > /dev/null
expect "disk: no-cache still validated after a restart" "$(stats 12)" "count $(( ${nc0#count } + 1 ))"
contains "disk: after a restart, a hit" "$dh" "Cache-Status: nproxy; hit"
contains "disk: …with the stored body" "$dh" "$first"
expect "disk: purge removes the file" "$(curl -s -X PURGE "$D/_purge/c/fresh"; published)" "purged 1
1"
body "$D/c/fresh" > /dev/null
expect "disk: a range from the file" "$(curl -s -H 'Range: bytes=0-4' "$D/c/fresh")" "fresh"
# the budget: three 4 KB responses do not fit in 10 000 bytes, so the
# first one's entry goes from the disk tier, its file with it
for r in 1 2 3; do body "$D/c/k/$r" > /dev/null; done
# (the client has its answer before the store and the eviction end:
# polled for, up to 5 s — two files, none temporary)
for _ in $(seq 1 50); do
    [ "$(published)" = 2 ] && [ "$(ls "$W/cdisk" | grep -c '\.tmp$' || true)" = 0 ] && break
    sleep 0.1
done
total=$(find "$W/cdisk" -type f -name '*-*' -exec cat {} + | wc -c | tr -d ' ')
[ "$total" -le 10000 ] || fail "disk: max_disk holds ($total bytes)"
ok "disk: max_disk holds ($total of 10000 bytes in $(published) files)"
# (least recently used first: no-cache's and the first one's files went,
# the two newest stand)
expect "disk: the oldest files went to make room" "$(published)" "2"

# zone overrides: ignore_cache_control with default_ttl_s, and min_uses
P_IG=$((P_HTTP + 3))
cat > "$W/ig.toml" <<EOT
[global]
access_log = "off"
[[upstream]]
name = "app"
servers = ["127.0.0.1:$P_UP"]
[[cache]]
name = "ig"
ignore_cache_control = true
default_ttl_s = 60
min_uses = 2
[[server]]
listen = ["127.0.0.1:$P_IG"]
location = [ { path = "/c/", proxy_pass = "app", cache = "ig" } ]
EOT
NURL_WORKERS=2 "$W/nproxy" -c "$W/ig.toml" > "$W/ig.log" 2>&1 & PIDS+=($!)
G="http://127.0.0.1:$P_IG"
for _ in $(seq 1 100); do curl -s -o /dev/null "$G/c/fresh" && break; sleep 0.05; done
# (that first request was the key's first use: not stored)
e0="$(stats 1)"
body "$G/c/etag" > /dev/null
body "$G/c/etag" > /dev/null
e2="$(stats 1)"
body "$G/c/etag" > /dev/null
expect "ignore_cache_control: max-age=0 kept for default_ttl_s (no revalidation)" "$(stats 1)" "$e2"
expect "min_uses: the first use is not stored, the second is" "${e2#count }" "$(( ${e0#count } + 2 ))"
n0="$(stats 4)"
body "$G/c/nostore" > /dev/null; body "$G/c/nostore" > /dev/null; body "$G/c/nostore" > /dev/null
expect "ignore_cache_control: no-store is still never stored" "$(stats 4)" "count $(( ${n0#count } + 3 ))"

echo "cache: all ok"

#!/usr/bin/env bash
# packages/nproxy/bench/cache_vs_nginx.sh — cache hits, nproxy against
# nginx's proxy_cache, as the README's table measures the other rows.
#
# nproxy and nginx (the official Docker image, host networking) each get
# three workers pinned to cores 0-2; the upstream (tests/support/
# cache_upstream.nu, whose /c/fresh is `max-age=60`) runs on cores 3-5;
# oha on 6-11. Both caches are warmed, then each is asked 200 000 times
# at 50 and at 256 connections for the one stored response.
#
#   packages/nproxy/bench/cache_vs_nginx.sh     from the repository root
#
# Needs oha, docker with the nginx:1.29 image, and 12 cores.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
PKG="$ROOT/packages/nproxy"
W="$(mktemp -d)"
PIDS=()
cleanup() {
    for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
    docker rm -f nproxy-bench-nginx > /dev/null 2>&1 || true
    wait 2>/dev/null || true
    rm -rf "$W"
}
trap cleanup EXIT
P_UP=18601
P_NP=18602
P_NG=18603
N=${REQUESTS:-200000}

"$PKG/tests/build.sh" "$W" src/main.nu "$W/nproxy" > /dev/null
"$ROOT/nurl.sh" "$PKG/tests/support/cache_upstream.nu" "$W/up" > /dev/null

cat > "$W/np.toml" <<EOF
[global]
access_log = "off"
[[upstream]]
name = "app"
servers = ["127.0.0.1:$P_UP"]
keepalive = 64
[[cache]]
name = "c"
[[server]]
listen = ["127.0.0.1:$P_NP"]
location = [ { path = "/c/", proxy_pass = "app", cache = "c" } ]
EOF
cat > "$W/nginx.conf" <<EOF
worker_processes 3;
worker_cpu_affinity 001 010 100;
events { worker_connections 65536; }
http {
    access_log off;
    proxy_cache_path /tmp/nginx-cache keys_zone=c:64m max_size=1g;
    upstream app { server 127.0.0.1:$P_UP; keepalive 64; }
    server {
        listen 127.0.0.1:$P_NG;
        location /c/ {
            proxy_pass http://app;
            proxy_http_version 1.1;
            proxy_set_header Connection "";
            proxy_cache c;
            add_header Cache-Status \$upstream_cache_status;
        }
    }
}
EOF

taskset -c 3-5 "$W/up" "$P_UP" > /dev/null 2>&1 & PIDS+=($!)
NURL_WORKERS=3 taskset -c 0-2 "$W/nproxy" -c "$W/np.toml" > /dev/null 2>&1 & PIDS+=($!)
docker run -d --rm --name nproxy-bench-nginx --network host --cpuset-cpus 0-2 \
    -v "$W/nginx.conf:/etc/nginx/nginx.conf:ro" nginx:1.29 > /dev/null
sleep 1
# both warmed, and the next answer a 200 from the cache, or nothing is measured
for u in "http://127.0.0.1:$P_NP/c/fresh" "http://127.0.0.1:$P_NG/c/fresh"; do
    curl -s -o /dev/null "$u"
    h="$(curl -s -D - -o /dev/null "$u" | tr -d '\r')"
    case "$h" in "HTTP/1.1 200"*) ;; *) echo "FAIL: $u answers: $(head -1 <<<"$h")"; exit 1 ;; esac
    grep -qiE '^cache-status: (nproxy; hit|hit)' <<<"$h" || { echo "FAIL: $u is not a cache hit"; exit 1; }
done

run() { # label url conns
    taskset -c 6-11 oha -n 20000 -c "$3" --no-tui "$2" > /dev/null 2>&1
    local out; out="$(taskset -c 6-11 oha -n "$N" -c "$3" --no-tui "$2" 2>&1)"
    local rps p99
    rps="$(grep -i 'requests/sec' <<<"$out" | awk '{printf "%.0f", $2}')"
    p99="$(grep -E '^\s+99\.00%' <<<"$out" | awk '{print $3, $4}')"
    local codes; codes="$(sed -n '/Status code distribution/,/^$/p' <<<"$out" | tail -n +2 | xargs)"
    case "$codes" in "[200] $N responses") ;; *) echo "FAIL: $1 c=$3 answered: $codes"; exit 1 ;; esac
    echo "$1 c=$3: $rps req/s, p99 $p99, $codes"
}
for c in 50 256; do
    run "nproxy hit" "http://127.0.0.1:$P_NP/c/fresh" "$c"
    run "nginx  hit" "http://127.0.0.1:$P_NG/c/fresh" "$c"
done

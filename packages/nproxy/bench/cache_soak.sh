#!/usr/bin/env bash
# packages/nproxy/bench/cache_soak.sh — the response cache's budgets
# under load: max_mem and max_disk held while far more distinct
# responses go through than they can hold.
#
# The upstream's /c/k/… answers any path with 4 096 cacheable bytes, so
# every random URL oha asks for is a new key: a miss that fills, stores
# to memory and disk, and evicts. nproxy's RSS and the disk tier's size
# are sampled once a second; the run fails when RSS grows past
# max_mem + SLACK_MB over what it was warm, or the files pass max_disk.
#
#   packages/nproxy/bench/cache_soak.sh                 30 s, from the repository root
#   SOAK_SECONDS=300 packages/nproxy/bench/cache_soak.sh
#
# Needs oha. Prints the samples' maxima and `soak: ok`.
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
SECS=${SOAK_SECONDS:-30}
MAX_MEM=${SOAK_MAX_MEM:-8388608}
MAX_DISK=${SOAK_MAX_DISK:-16777216}
SLACK_MB=${SOAK_SLACK_MB:-48}
P_UP=18701
P_NP=18702

"$ROOT/nurl.sh" "$PKG/src/main.nu" "$W/nproxy" > /dev/null
"$ROOT/nurl.sh" "$PKG/tests/support/cache_upstream.nu" "$W/up" > /dev/null
mkdir -p "$W/disk"
cat > "$W/np.toml" <<EOF
[global]
access_log = "off"
[[upstream]]
name = "app"
servers = ["127.0.0.1:$P_UP"]
keepalive = 64
[[cache]]
name = "soak"
max_mem = $MAX_MEM
max_disk = $MAX_DISK
path = "$W/disk"
[[server]]
listen = ["127.0.0.1:$P_NP"]
location = [ { path = "/c/", proxy_pass = "app", cache = "soak" } ]
EOF
"$W/up" "$P_UP" > /dev/null 2>&1 & PIDS+=($!)
NURL_WORKERS=2 "$W/nproxy" -c "$W/np.toml" > "$W/np.log" 2>&1 & NP=$!; PIDS+=($NP)
for _ in $(seq 1 100); do curl -s -o /dev/null "http://127.0.0.1:$P_NP/c/k/warm" && break; sleep 0.05; done

rss() { awk '/^VmRSS/ { print $2 }' "/proc/$NP/status"; }
# warm: a first round of keys, so the allocator's own start-up is not counted
oha -n 5000 -c 32 --no-tui --rand-regex-url "http://127.0.0.1:$P_NP/c/k/w[0-9]{6}" > /dev/null 2>&1
base=$(rss)
oha -z "${SECS}s" -c 64 --no-tui --rand-regex-url "http://127.0.0.1:$P_NP/c/k/[0-9]{9}" > "$W/oha.txt" 2>&1 & LOAD=$!
max_rss=$base
max_disk=0
while kill -0 "$LOAD" 2>/dev/null; do
    r=$(rss); [ "$r" -gt "$max_rss" ] && max_rss=$r
    # the files' own bytes, as max_disk counts them (not the directory's);
    # files come and go while it counts: a vanished one is no error
    d=$( (find "$W/disk" -maxdepth 1 -type f -printf '%s\n' 2>/dev/null || true) | awk '{ t += $1 } END { print t + 0 }')
    [ "$d" -gt "$max_disk" ] && max_disk=$d
    sleep 1
done
wait "$LOAD" || { echo "FAIL: the load generator failed"; exit 1; }
reqs=$(grep -i 'requests/sec' "$W/oha.txt" | awk '{printf "%.0f", $2}')
codes=$(sed -n "/Status code distribution/,/^$/p" "$W/oha.txt" | tail -n +2 | xargs)
errs=$(sed -n "/Error distribution/,/^$/p" "$W/oha.txt" | tail -n +2 | xargs)
files=$(ls "$W/disk" | wc -l | tr -d ' ')
grow=$(( (max_rss - base) * 1024 ))
echo "soak: ${SECS}s at ${reqs} req/s ($codes)${errs:+, client-side errors: $errs}"
echo "soak: RSS warm $((base / 1024)) MB, at most $((max_rss / 1024)) MB (+$((grow / 1048576)) MB; max_mem $((MAX_MEM / 1048576)) MB)"
echo "soak: disk at most $((max_disk / 1048576)) MB in $files files at the end (max_disk $((MAX_DISK / 1048576)) MB)"
# the churn must have been real: misses filled and stored, every answer a 200
case "$codes" in "[200] "*" responses") ;; *) echo "FAIL: answers other than 200: $codes"; exit 1 ;; esac
[ "$files" -gt 0 ] || { echo "FAIL: nothing reached the disk tier"; exit 1; }
[ "$grow" -le $(( MAX_MEM + SLACK_MB * 1048576 )) ] || { echo "FAIL: RSS grew past max_mem + ${SLACK_MB} MB"; exit 1; }
# (a file is written before the index's budget drops the oldest: at most
# one object over for each worker)
[ "$max_disk" -le $(( MAX_DISK + 2 * 8192 + 4096 )) ] || { echo "FAIL: the disk tier passed max_disk"; exit 1; }
echo "soak: ok"

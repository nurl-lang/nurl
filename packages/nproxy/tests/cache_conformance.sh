#!/usr/bin/env bash
# packages/nproxy/tests/cache_conformance.sh — RFC 9111 conformance of
# nproxy's response cache: a ported subset of the shared-cache tests of
# cache-tests.fyi (github.com/http-tests/cache-tests), their semantics,
# not their code.
#
# Builds nproxy and tests/support/conformance_origin.nu, an origin whose
# responses each test spells in its request target (see that file), and
# runs every case through a cached location, all cases at once (each has
# its own resource). A case reads off whether nproxy went upstream from
# the origin's request count for it, and the origin checks what the
# upstream requests carried (If-None-Match, If-Modified-Since).
#
#   packages/nproxy/tests/cache_conformance.sh [CASE…]   from the repository root
#
# Prints `ok`, `DEVIATION`, `KNOWN-BUG` or `FAIL` per case and a summary.
# Exits 1 on a FAIL: a case that fails and is not in the table below, or
# one in the table that passes now (take it off the table).
#
# Deviations (also tests/CONFORMANCE.md). Each case asserts what
# cache-tests counts as the full behaviour; these are where nproxy does
# otherwise, on purpose or for now:
#
# | case                     | RFC                 | nproxy                                                   |
# |--------------------------|---------------------|----------------------------------------------------------|
# | store-set-cookie         | 9111 §3, §7.3       | a response with Set-Cookie is never stored (choice)      |
# | store-private-qualified  | 9111 §5.2.2.7       | private="f" is taken as private: not stored (choice)     |
# | nocache-qualified        | 9111 §5.2.2.4       | no-cache="f" is taken as no-cache: revalidated (choice)  |
# | head-stored              | 9110 §9.3.2         | a HEAD response is never stored itself (choice)          |
# | invalidate-location      | 9111 §4.4           | Location of an unsafe method's answer: not invalidated   |
# | invalidate-content-location | 9111 §4.4        | Content-Location likewise (a MAY)                        |
#
# Known bugs (KNOWN_BUG below; listed until fixed, so the suite stays green):
#
# | case                     | RFC                 | observed                                                 |
# |--------------------------|---------------------|----------------------------------------------------------|
#
# There is no disk tier yet: nothing here tests one.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
PKG="$ROOT/packages/nproxy"
W="$(mktemp -d)"
PIDS=()
cleanup() {
    for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
    for p in "${PIDS[@]}"; do wait "$p" 2>/dev/null || true; done
    rm -rf "$W"
}
trap cleanup EXIT
P_HTTP=${NPROXY_CONFORMANCE_PORT:-18310}
case "$P_HTTP" in ''|*[!0-9]*) echo "NPROXY_CONFORMANCE_PORT is a port number"; exit 1 ;; esac
P_UP=$((P_HTTP + 1))

# ── deviations and known bugs (see the table above) ────────────────────
declare -A DEVIATION=(
    [store-set-cookie]="Set-Cookie responses are not stored (deliberate)"
    [store-private-qualified]="qualified private treated as unqualified (deliberate)"
    [nocache-qualified]="qualified no-cache treated as unqualified (deliberate)"
    [head-stored]="a HEAD response is never stored itself (deliberate)"
    [invalidate-location]="Location of a POST's answer is not invalidated (MAY)"
    [invalidate-content-location]="Content-Location of a POST's answer is not invalidated (MAY)"
)
# real bugs, listed until they are fixed
declare -A KNOWN_BUG=(
)

# ── build and start ───────────────────────────────────────────────────
for t in nproxy:src/main.nu conformance_origin:tests/support/conformance_origin.nu; do
    "$PKG/tests/build.sh" "$W" "${t#*:}" "$W/${t%%:*}" > "$W/build.log" 2>&1 || { cat "$W/build.log"; echo "FAIL build ${t%%:*}"; exit 1; }
done

cat > "$W/np.toml" <<EOF
[global]
access_log = "off"

[[upstream]]
name = "origin"
servers = ["127.0.0.1:$P_UP"]

[[cache]]
name = "main"
max_mem = 16777216
max_object = 1000000
heuristic_max_s = 86400
lock_timeout_ms = 3000

[[server]]
listen = ["127.0.0.1:$P_HTTP"]
location = [
  { path = "/t/", proxy_pass = "origin", cache = "main" },
  { path = "/", proxy_pass = "origin" },
]
EOF

"$W/conformance_origin" "$P_UP" > "$W/origin.log" 2>&1 & PIDS+=($!)
NURL_WORKERS=2 "$W/nproxy" -c "$W/np.toml" > "$W/np.log" 2>&1 & PIDS+=($!)
for _ in $(seq 1 100); do
    curl -s -o /dev/null "http://127.0.0.1:$P_UP/s/0" && curl -s -o /dev/null "http://127.0.0.1:$P_HTTP/s/0" && break
    sleep 0.05
done
H="http://127.0.0.1:$P_HTTP"

# ── helpers (a case runs in its own subshell, with ID and ID2 its own) ──

# percent-encode
enc() {
    local s="$1" o="" c i
    for ((i = 0; i < ${#s}; i++)); do
        c="${s:i:1}"
        case "$c" in [A-Za-z0-9._~-]) o+="$c" ;; *) o+=$(printf '%%%02X' "'$c") ;; esac
    done
    printf '%s' "$o"
}
# one response block: status, then field lines
R() { local IFS=$'\n'; printf '%s' "$*"; }
# an HTTP-date, now + $1 seconds
hdate() { LC_ALL=C date -u -d "@$(($(date +%s) + $1))" '+%a, %d %b %Y %H:%M:%S GMT'; }
# the URL of this case's resource with responses $1 (blocks joined by |);
# $2: a path under it; $3: the test id (default ID)
u() { printf '%s/t/%s%s?%s' "$H" "${3:-$ID}" "${2:-}" "$(enc "$1")"; }
# a request through nproxy: sets ST (status), HD (head), BD (body)
fetch() {
    local f="$W/r.$ID"
    : > "$f.h"; : > "$f.b"
    ST=$(curl -s -m 10 -D "$f.h" -o "$f.b" -w '%{http_code}' "$@")
    HD=$(tr -d '\r' < "$f.h")
    BD=$(cat "$f.b")
}
# a field of the last response
hdr() { printf '%s\n' "$HD" | grep -i "^$1:" | head -1 | sed 's/^[^:]*: *//'; }
# the origin's counts for the case: requests, conditional ones, failed checks
ostat() { curl -s "http://127.0.0.1:$P_UP/s/${2:-$ID}" | awk -v k="$1" '{ for (i = 1; i < NF; i++) if ($i == k) print $(i + 1) }'; }
count() { ostat count "${1:-}"; }
FAILS=""
eq() { [ "$2" = "$3" ] || FAILS+="$1: got [$2] want [$3]; "; }
has() { case "$2" in *"$3"*) ;; *) FAILS+="$1: no [$3]; " ;; esac; }
ge() { [ -n "$2" ] && [ "$2" -ge "$3" ] 2>/dev/null || FAILS+="$1: got [$2] want >= $3; "; }
checks_ok() { eq "origin checks of the upstream requests" "$(ostat bad)" 0; }

# two GETs (curl args after the spec go with both): reused, or not
hit() {
    local url; url=$(u "$1"); shift
    fetch "$@" "$url"; local s1="$ST"
    fetch "$@" "$url"
    eq "status" "$ST" "$s1"
    eq "origin requests" "$(count)" 1
}
miss() {
    local url; url=$(u "$1"); shift
    fetch "$@" "$url"
    fetch "$@" "$url"
    eq "origin requests" "$(count)" 2
}

CASES=()
declare -A DESC=()
def() { CASES+=("$1"); DESC[$1]="$2"; }

# ── freshness (RFC 9111 §4.2) ──────────────────────────────────────────
def fresh-max-age "max-age=3600 is reused"
c_fresh-max-age() { hit "$(R 200 'Cache-Control: max-age=3600')"; eq body "$BD" r1; }
def stale-max-age-0 "max-age=0 is not reused without the origin"
c_stale-max-age-0() { miss "$(R 200 'Cache-Control: max-age=0')"; eq body "$BD" r2; }
def stale-max-age-age "max-age=2 with Age: 3 is stale on arrival"
c_stale-max-age-age() { miss "$(R 200 'Cache-Control: max-age=2' 'Age: 3')"; }
def fresh-max-age-age "max-age=3600 with Age: 30 is reused"
c_fresh-max-age-age() { hit "$(R 200 'Cache-Control: max-age=3600' 'Age: 30')"; }
def fresh-s-maxage "s-maxage=3600 is reused"
c_fresh-s-maxage() { hit "$(R 200 'Cache-Control: s-maxage=3600')"; }
def s-maxage-over-max-age "s-maxage=3600 wins over max-age=0 (shared cache)"
c_s-maxage-over-max-age() { hit "$(R 200 'Cache-Control: max-age=0, s-maxage=3600')"; }
def s-maxage-0-over-max-age "s-maxage=0 wins over max-age=3600 (shared cache)"
c_s-maxage-0-over-max-age() { miss "$(R 200 'Cache-Control: max-age=3600, s-maxage=0')"; }
def expires-future "Expires an hour ahead of Date is reused"
c_expires-future() { hit "$(R 200 "Date: $(hdate 0)" "Expires: $(hdate 3600)")"; }
def expires-past "Expires before Date is not reused"
c_expires-past() { miss "$(R 200 "Date: $(hdate 0)" "Expires: $(hdate -3600)")"; }
def expires-invalid "an invalid Expires (0) means already expired (§5.3)"
c_expires-invalid() { miss "$(R 200 "Date: $(hdate 0)" 'Expires: 0')"; }
def expires-date-old "freshness from Expires - Date, with Date in the past"
c_expires-date-old() { hit "$(R 200 "Date: $(hdate -1000)" "Expires: $(hdate 3600)")"; }
def max-age-over-expires "max-age=3600 wins over a past Expires"
c_max-age-over-expires() { hit "$(R 200 'Cache-Control: max-age=3600' "Date: $(hdate 0)" "Expires: $(hdate -3600)")"; }
def max-age-0-over-expires "max-age=0 wins over a future Expires"
c_max-age-0-over-expires() { miss "$(R 200 'Cache-Control: max-age=0' "Date: $(hdate 0)" "Expires: $(hdate 3600)")"; }
def max-age-invalid "max-age=abc is stale (§4.2.1)"
c_max-age-invalid() { miss "$(R 200 'Cache-Control: max-age=abc')"; }
def max-age-negative "max-age=-1 is stale"
c_max-age-negative() { miss "$(R 200 'Cache-Control: max-age=-1')"; }
def max-age-junk-after "max-age=3600a is stale"
c_max-age-junk-after() { miss "$(R 200 'Cache-Control: max-age=3600a')"; }
def max-age-dup-sameline "max-age=3600, max-age=0: the first occurrence (§4.2.1)"
c_max-age-dup-sameline() { hit "$(R 200 'Cache-Control: max-age=3600, max-age=0')"; }
def max-age-dup-lines "max-age on two field lines: the first occurrence"
c_max-age-dup-lines() { hit "$(R 200 'Cache-Control: max-age=3600' 'Cache-Control: max-age=0')"; }
def max-age-quoted "max-age=\"3600\" is accepted (§5.2)"
c_max-age-quoted() { hit "$(R 200 'Cache-Control: max-age="3600"')"; }
def max-age-case "MAX-AGE=3600: directive names are case-insensitive"
c_max-age-case() { hit "$(R 200 'Cache-Control: MAX-AGE=3600')"; }
def max-age-huge "max-age=99999999999 saturates (§1.2.2), fresh"
c_max-age-huge() { hit "$(R 200 'Cache-Control: max-age=99999999999')"; }
def unknown-directives "unknown directives are ignored (§5.2.3)"
c_unknown-directives() { hit "$(R 200 'Cache-Control: foo=bar, max-age=3600, baz, qux="a,b"')"; }
def resp-pragma-ignored "a response's Pragma: no-cache does not stop reuse (RFC 9111 §5.4)"
c_resp-pragma-ignored() { hit "$(R 200 'Cache-Control: max-age=3600' 'Pragma: no-cache')"; }
def cc-trailing-comma "Cache-Control: max-age=3600, (empty list members are ignored)"
c_cc-trailing-comma() { hit "$(R 200 'Cache-Control: , max-age=3600,')"; }
def date-invalid "an invalid Date is taken as the time of receipt"
c_date-invalid() { hit "$(R 200 'Cache-Control: max-age=3600' 'Date: yesterday')"; }
def must-revalidate-fresh "must-revalidate does not stop reuse while fresh"
c_must-revalidate-fresh() { hit "$(R 200 'Cache-Control: max-age=3600, must-revalidate')"; }
def immutable-fresh "immutable with max-age is reused"
c_immutable-fresh() { hit "$(R 200 'Cache-Control: max-age=3600, immutable')"; }
def heuristic-200 "200 with an old Last-Modified is heuristically fresh (§4.2.2)"
c_heuristic-200() { hit "$(R 200 "Date: $(hdate 0)" "Last-Modified: $(hdate -100000)")"; }
def heuristic-lm-now "Last-Modified equal to Date gives no heuristic freshness"
c_heuristic-lm-now() { local d; d=$(hdate 0); miss "$(R 200 "Date: $d" "Last-Modified: $d")"; }
def heuristic-public "public makes any status heuristically cacheable (§4.2.2)"
c_heuristic-public() { hit "$(R 302 'Cache-Control: public' "Date: $(hdate 0)" "Last-Modified: $(hdate -100000)")"; }
for code in 301 404 410; do
    def "heuristic-$code" "$code with an old Last-Modified is heuristically fresh"
    eval "c_heuristic-$code() { hit \"\$(R $code \"Date: \$(hdate 0)\" \"Last-Modified: \$(hdate -100000)\")\"; }"
done
for code in 302 307 500; do
    def "heuristic-$code-not" "$code is not heuristically cacheable"
    eval "c_heuristic-$code-not() { miss \"\$(R $code \"Date: \$(hdate 0)\" \"Last-Modified: \$(hdate -100000)\")\"; }"
done

# ── Age (§4.2.3, §5.1) ─────────────────────────────────────────────────
def age-on-hit "a hit carries Age, from the stored Age"
c_age-on-hit() { hit "$(R 200 'Cache-Control: max-age=3600' 'Age: 30')"; ge "Age" "$(hdr Age)" 30; }
def age-grows "a hit's Age grows while it is stored"
c_age-grows() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')")
    fetch "$url"; sleep 2.2; fetch "$url"
    eq "origin requests" "$(count)" 1; ge "Age" "$(hdr Age)" 2
}
def age-invalid "Age: abc is ignored (§5.1)"
c_age-invalid() { hit "$(R 200 'Cache-Control: max-age=3600' 'Age: abc')"; }
def age-negative "Age: -7200 is ignored"
c_age-negative() { hit "$(R 200 'Cache-Control: max-age=3600' 'Age: -7200')"; }
def age-list-first "Age: 7200, 0: the first member counts, stale"
c_age-list-first() { miss "$(R 200 'Cache-Control: max-age=3600' 'Age: 7200, 0')"; }
def age-list-first-fresh "Age: 0, 7200: the first member counts, fresh"
c_age-list-first-fresh() { hit "$(R 200 'Cache-Control: max-age=3600' 'Age: 0, 7200')"; }
def age-apparent "apparent age from an old Date makes it stale"
c_age-apparent() { miss "$(R 200 'Cache-Control: max-age=600' "Date: $(hdate -3600)")"; }

# ── storability (§3) ───────────────────────────────────────────────────
def store-no-store "no-store is not stored"
c_store-no-store() { miss "$(R 200 'Cache-Control: no-store, max-age=3600')"; }
def store-private "private is not stored by a shared cache"
c_store-private() { miss "$(R 200 'Cache-Control: private, max-age=3600')"; }
def store-private-qualified "private=\"X-Foo\": the rest may be stored and reused"
c_store-private-qualified() { hit "$(R 200 'Cache-Control: private="X-Foo", max-age=3600' 'X-Foo: a')"; [ -z "$(hdr X-Foo)" ] || FAILS+="X-Foo reused; "; }
def store-auth "a request with Authorization: not reused"
c_store-auth() { miss "$(R 200 'Cache-Control: max-age=3600')" -H 'Authorization: Basic YTpi'; }
def store-auth-public "Authorization with public: reused (§3.5)"
c_store-auth-public() { hit "$(R 200 'Cache-Control: public, max-age=3600')" -H 'Authorization: Basic YTpi'; }
def store-auth-s-maxage "Authorization with s-maxage: reused (§3.5)"
c_store-auth-s-maxage() { hit "$(R 200 'Cache-Control: s-maxage=3600')" -H 'Authorization: Basic YTpi'; }
def store-auth-must-revalidate "Authorization with must-revalidate: reused (§3.5)"
c_store-auth-must-revalidate() { hit "$(R 200 'Cache-Control: max-age=3600, must-revalidate')" -H 'Authorization: Basic YTpi'; }
def store-set-cookie "a response with Set-Cookie may be stored (§7.3)"
c_store-set-cookie() { hit "$(R 200 'Cache-Control: max-age=3600' 'Set-Cookie: a=b')"; }
def store-vary-star "Vary: * is never reused (§4.1)"
c_store-vary-star() { miss "$(R 200 'Cache-Control: max-age=3600' 'Vary: *')"; }
def store-no-cache-reval "response no-cache: stored, revalidated before reuse"
c_store-no-cache-reval() {
    local url; url=$(u "$(R 200 'Cache-Control: no-cache, max-age=3600' 'ETag: "a"')|$(R 304 'ETag: "a"' 'X-Origin-Expect: if-none-match: "a"')")
    fetch "$url"; fetch "$url"
    eq status "$ST" 200; eq body "$BD" r1; eq "origin requests" "$(count)" 2; eq conditional "$(ostat cond)" 1; checks_ok
}
def store-no-cache-no-validator "response no-cache without a validator: fetched again"
c_store-no-cache-no-validator() { miss "$(R 200 'Cache-Control: no-cache, max-age=3600')"; eq body "$BD" r2; }
def nocache-qualified "no-cache=\"X-Foo\": reused without that field"
c_nocache-qualified() { hit "$(R 200 'Cache-Control: no-cache="X-Foo", max-age=3600' 'X-Foo: a')"; }
def store-hop-by-hop "fields named by Connection are not stored (§3.1)"
c_store-hop-by-hop() { hit "$(R 200 'Cache-Control: max-age=3600' 'Connection: X-Hop' 'X-Hop: a' 'X-Keep: b')"; [ -z "$(hdr X-Hop)" ] || FAILS+="X-Hop stored; "; eq X-Keep "$(hdr X-Keep)" b; }
for code in 203 204 299 301 302 303 307 308 400 404 410 500 503 599; do
    def "status-$code" "$code with max-age=3600 is reused"
    eval "c_status-$code() { hit \"\$(R $code 'Cache-Control: max-age=3600')\"; eq status \"\$ST\" $code; }"
done

# ── request directives (§5.2.1) ────────────────────────────────────────
def req-max-age-0 "request max-age=0 goes to the origin"
c_req-max-age-0() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -H 'Cache-Control: max-age=0' "$url"; eq "origin requests" "$(count)" 2; eq body "$BD" r2; }
def req-max-age-older "request max-age=50 on an entry aged 100: to the origin"
c_req-max-age-older() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'Age: 100')"); fetch "$url"; fetch -H 'Cache-Control: max-age=50' "$url"; eq "origin requests" "$(count)" 2; }
def req-max-age-younger "request max-age=500 on an entry aged 100: reused"
c_req-max-age-younger() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'Age: 100')"); fetch "$url"; fetch -H 'Cache-Control: max-age=500' "$url"; eq "origin requests" "$(count)" 1; }
def req-min-fresh-over "request min-fresh beyond what is left: to the origin"
c_req-min-fresh-over() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -H 'Cache-Control: min-fresh=7200' "$url"; eq "origin requests" "$(count)" 2; }
def req-min-fresh-under "request min-fresh within what is left: reused"
c_req-min-fresh-under() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -H 'Cache-Control: min-fresh=10' "$url"; eq "origin requests" "$(count)" 1; }
def req-max-stale "request max-stale=60 takes a response stale by 9"
c_req-max-stale() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10')"); fetch "$url"; fetch -H 'Cache-Control: max-stale=60' "$url"; eq "origin requests" "$(count)" 1; eq body "$BD" r1; }
def req-max-stale-any "request max-stale (no value) takes any stale response"
c_req-max-stale-any() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 1000')"); fetch "$url"; fetch -H 'Cache-Control: max-stale' "$url"; eq "origin requests" "$(count)" 1; }
def req-max-stale-short "request max-stale=2 refuses a response stale by 9"
c_req-max-stale-short() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10')"); fetch "$url"; fetch -H 'Cache-Control: max-stale=2' "$url"; eq "origin requests" "$(count)" 2; }
def req-max-stale-must-revalidate "max-stale does not override must-revalidate (§5.2.2.2)"
c_req-max-stale-must-revalidate() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1, must-revalidate' 'Age: 10')"); fetch "$url"; fetch -H 'Cache-Control: max-stale=60' "$url"; eq "origin requests" "$(count)" 2; }
def req-max-stale-proxy-revalidate "max-stale does not override proxy-revalidate"
c_req-max-stale-proxy-revalidate() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1, proxy-revalidate' 'Age: 10')"); fetch "$url"; fetch -H 'Cache-Control: max-stale=60' "$url"; eq "origin requests" "$(count)" 2; }
def req-max-stale-s-maxage "max-stale does not override s-maxage (§5.2.2.10)"
c_req-max-stale-s-maxage() { local url; url=$(u "$(R 200 'Cache-Control: s-maxage=1' 'Age: 10')"); fetch "$url"; fetch -H 'Cache-Control: max-stale=60' "$url"; eq "origin requests" "$(count)" 2; }
def req-no-cache "request no-cache goes to the origin"
c_req-no-cache() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -H 'Cache-Control: no-cache' "$url"; eq "origin requests" "$(count)" 2; eq body "$BD" r2; }
def req-pragma-no-cache "Pragma: no-cache without Cache-Control goes to the origin (§5.4)"
c_req-pragma-no-cache() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -H 'Pragma: no-cache' "$url"; eq "origin requests" "$(count)" 2; }
def req-pragma-with-cc "Pragma: no-cache is ignored beside Cache-Control"
c_req-pragma-with-cc() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -H 'Pragma: no-cache' -H 'Cache-Control: max-age=7200' "$url"; eq "origin requests" "$(count)" 1; }
def req-no-store "the response to a request with no-store is not stored"
c_req-no-store() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch -H 'Cache-Control: no-store' "$url"; fetch "$url"; eq "origin requests" "$(count)" 2; }
def req-only-if-cached-miss "only-if-cached with nothing stored: 504"
c_req-only-if-cached-miss() { fetch -H 'Cache-Control: only-if-cached' "$(u "$(R 200 'Cache-Control: max-age=3600')")"; eq status "$ST" 504; eq "origin requests" "$(count)" 0; }
def req-only-if-cached-fresh "only-if-cached with a fresh entry: the entry"
c_req-only-if-cached-fresh() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -H 'Cache-Control: only-if-cached' "$url"; eq status "$ST" 200; eq body "$BD" r1; eq "origin requests" "$(count)" 1; }
def req-only-if-cached-stale "only-if-cached with a stale entry: 504, never the origin (§5.2.1.7)"
c_req-only-if-cached-stale() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' 'ETag: "a"')"); fetch "$url"; fetch -H 'Cache-Control: only-if-cached' "$url"; eq status "$ST" 504; eq "origin requests" "$(count)" 1; }
def req-only-if-cached-max-stale "only-if-cached, max-stale with a stale entry: the entry"
c_req-only-if-cached-max-stale() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10')"); fetch "$url"; fetch -H 'Cache-Control: only-if-cached, max-stale=60' "$url"; eq status "$ST" 200; eq "origin requests" "$(count)" 1; }

# ── revalidation (§4.3) ────────────────────────────────────────────────
def reval-etag "a stale entry with an ETag is revalidated with If-None-Match; 304 → the entry"
c_reval-etag() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' 'ETag: "a"')|$(R 304 'ETag: "a"' 'X-Origin-Expect: if-none-match: "a"')")
    fetch "$url"; fetch "$url"
    eq status "$ST" 200; eq body "$BD" r1; eq "origin requests" "$(count)" 2; eq conditional "$(ostat cond)" 1; checks_ok
}
def reval-weak-etag "a weak ETag goes back as it is"
c_reval-weak-etag() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' 'ETag: W/"a"')|$(R 304 'ETag: W/"a"' 'X-Origin-Expect: if-none-match: W/"a"')")
    fetch "$url"; fetch "$url"
    eq body "$BD" r1; eq conditional "$(ostat cond)" 1; checks_ok
}
def reval-last-modified "a stale entry with Last-Modified is revalidated with If-Modified-Since"
c_reval-last-modified() {
    local lm; lm=$(hdate -100000)
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' "Last-Modified: $lm")|$(R 304 "X-Origin-Expect: if-modified-since: $lm")")
    fetch "$url"; fetch "$url"
    eq status "$ST" 200; eq body "$BD" r1; eq conditional "$(ostat cond)" 1; checks_ok
}
def reval-304-freshens "a 304's max-age makes the entry fresh again"
c_reval-304-freshens() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' 'ETag: "a"')|$(R 304 'Cache-Control: max-age=3600' 'ETag: "a"')")
    fetch "$url"; fetch "$url"; fetch "$url"
    eq body "$BD" r1; eq "origin requests" "$(count)" 2
}
def reval-304-updates-fields "a 304's fields replace the stored ones (§4.3.4)"
c_reval-304-updates-fields() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' 'ETag: "a"' 'X-Version: 1')|$(R 304 'Cache-Control: max-age=3600' 'ETag: "a"' 'X-Version: 2')")
    fetch "$url"; fetch "$url"
    eq "X-Version after the 304" "$(hdr X-Version)" 2
    fetch "$url"
    eq "X-Version on the next hit" "$(hdr X-Version)" 2
}
def vary-rewritten-field "Vary on a field the proxy sets (X-Real-IP): not stored, the key could not hold the value the origin saw"
c_vary-rewritten-field() { miss "$(R 200 'Cache-Control: max-age=3600' 'Vary: X-Real-IP')"; }
def reval-200-nostore-retires "a revalidation answered by a whole 200 that may not be stored takes the old entry out"
c_reval-200-nostore-retires() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'ETag: "a"')|$(R 200 'Cache-Control: no-store')|$(R 200 'Cache-Control: max-age=3600')")
    fetch "$url"; fetch -H 'Cache-Control: no-cache' "$url"
    eq "the new answer" "$BD" r2
    fetch "$url"
    eq "the old entry is gone" "$BD" r3; eq "origin requests" "$(count)" 3
}
def reval-304-other-etag "a 304 naming another strong ETag does not validate the stored one: the request is asked again (§4.3.4)"
c_reval-304-other-etag() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' 'ETag: "a"')|$(R 304 'Cache-Control: max-age=3600' 'ETag: "b"')|$(R 200 'Cache-Control: max-age=3600' 'ETag: "b"')")
    fetch "$url"; fetch "$url"
    eq status "$ST" 200; eq body "$BD" r3; eq "origin requests" "$(count)" 3
    fetch "$url"
    eq "the new response is stored" "$BD" r3; eq "origin requests after" "$(count)" 3
}
def reval-304-updates-cc "a 304's Cache-Control is what the client sees after it"
c_reval-304-updates-cc() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' 'ETag: "a"')|$(R 304 'Cache-Control: max-age=3600' 'ETag: "a"')")
    fetch "$url"; fetch "$url"
    eq "Cache-Control" "$(hdr Cache-Control)" "max-age=3600"
}
def reval-304-keeps-stored "a 304 that omits a stored field keeps it (304-lm-use-stored)"
c_reval-304-keeps-stored() {
    local lm; lm=$(hdate -100000)
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' "Last-Modified: $lm" 'Test-Header: a')|$(R 304 "Last-Modified: $lm")")
    fetch "$url"; fetch "$url"
    eq status "$ST" 200; eq Test-Header "$(hdr Test-Header)" a; eq conditional "$(ostat cond)" 1
}
def reval-304-keeps-expires "freshness after a 304 comes from the updated stored fields: a stored Expires stands"
c_reval-304-keeps-expires() {
    # stale by its max-age; the 304 replaces Cache-Control with one that
    # has no max-age, so the stored Expires decides
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' "Date: $(hdate 0)" "Expires: $(hdate 3600)" 'ETag: "a"')|$(R 304 'Cache-Control: public' 'ETag: "a"')")
    fetch "$url"; fetch "$url"; fetch "$url"
    eq body "$BD" r1; eq "origin requests" "$(count)" 2
}
def reval-200-replaces "a 200 to a revalidation replaces the entry"
c_reval-200-replaces() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10' 'ETag: "a"')|$(R 200 'Cache-Control: max-age=3600' 'ETag: "b"')")
    fetch "$url"; fetch "$url"; eq body "$BD" r2
    fetch "$url"; eq body "$BD" r2; eq "origin requests" "$(count)" 2
}
def cond-inm-hit "If-None-Match matching a fresh entry: 304 from the cache"
c_cond-inm-hit() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'ETag: "a"')"); fetch "$url"; fetch -H 'If-None-Match: "a"' "$url"; eq status "$ST" 304; eq ETag "$(hdr ETag)" '"a"'; eq "origin requests" "$(count)" 1; }
def cond-inm-list "If-None-Match with a list holding the tag: 304"
c_cond-inm-list() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'ETag: "a"')"); fetch "$url"; fetch -H 'If-None-Match: "x", "a"' "$url"; eq status "$ST" 304; eq "origin requests" "$(count)" 1; }
def cond-inm-star "If-None-Match: * on a fresh entry: 304"
c_cond-inm-star() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'ETag: "a"')"); fetch "$url"; fetch -H 'If-None-Match: *' "$url"; eq status "$ST" 304; eq "origin requests" "$(count)" 1; }
def cond-inm-other "If-None-Match with another tag: the stored 200"
c_cond-inm-other() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'ETag: "a"')"); fetch "$url"; fetch -H 'If-None-Match: "b"' "$url"; eq status "$ST" 200; eq body "$BD" r1; eq "origin requests" "$(count)" 1; }
def cond-ims-hit "If-Modified-Since after Last-Modified: 304 from the cache"
c_cond-ims-hit() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' "Last-Modified: $(hdate -100000)")"); fetch "$url"; fetch -H "If-Modified-Since: $(hdate 0)" "$url"; eq status "$ST" 304; eq "origin requests" "$(count)" 1; }
def cond-ims-older "If-Modified-Since before Last-Modified: the stored 200"
c_cond-ims-older() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' "Last-Modified: $(hdate -100000)")"); fetch "$url"; fetch -H "If-Modified-Since: $(hdate -200000)" "$url"; eq status "$ST" 200; eq "origin requests" "$(count)" 1; }
def cond-inm-over-ims "If-None-Match decides, If-Modified-Since is ignored (RFC 9110 §13.2.2)"
c_cond-inm-over-ims() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'ETag: "a"' "Last-Modified: $(hdate -100000)")"); fetch "$url"; fetch -H 'If-None-Match: "b"' -H "If-Modified-Since: $(hdate 0)" "$url"; eq status "$ST" 200; }

# ── Vary (§4.1) ────────────────────────────────────────────────────────
def vary-match "Vary: Foo with the same Foo: reused"
c_vary-match() { hit "$(R 200 'Cache-Control: max-age=3600' 'Vary: Foo')" -H 'Foo: 1'; }
def vary-mismatch "Vary: Foo with another Foo: not reused"
c_vary-mismatch() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'Vary: Foo')"); fetch -H 'Foo: 1' "$url"; fetch -H 'Foo: 2' "$url"; eq "origin requests" "$(count)" 2; eq body "$BD" r2; }
def vary-absent-both "Vary: Foo, no Foo either time: reused"
c_vary-absent-both() { hit "$(R 200 'Cache-Control: max-age=3600' 'Vary: Foo')"; }
def vary-absent-then-present "Vary: Foo, absent then present: not reused"
c_vary-absent-then-present() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'Vary: Foo')"); fetch "$url"; fetch -H 'Foo: 1' "$url"; eq "origin requests" "$(count)" 2; }
def vary-whitespace "Vary: Foo, values differing only by surrounding whitespace: reused"
c_vary-whitespace() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'Vary: Foo')"); fetch -H 'Foo: 1' "$url"; fetch -H 'Foo:    1  ' "$url"; eq "origin requests" "$(count)" 1; }
def vary-name-case "Vary names match the request's fields in any case"
c_vary-name-case() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'Vary: FOO')"); fetch -H 'foo: 1' "$url"; fetch -H 'Foo: 2' "$url"; fetch -H 'fOO: 1' "$url"; eq "origin requests" "$(count)" 2; }
def vary-two-match "Vary: Foo, Bar with both the same: reused"
c_vary-two-match() { hit "$(R 200 'Cache-Control: max-age=3600' 'Vary: Foo, Bar')" -H 'Foo: 1' -H 'Bar: 2'; }
def vary-two-mismatch "Vary: Foo, Bar with Bar different: not reused"
c_vary-two-mismatch() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'Vary: Foo, Bar')"); fetch -H 'Foo: 1' -H 'Bar: 2' "$url"; fetch -H 'Foo: 1' -H 'Bar: 3' "$url"; eq "origin requests" "$(count)" 2; }
def vary-two-lines "Vary on two field lines: both count"
c_vary-two-lines() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'Vary: Foo' 'Vary: Bar')"); fetch -H 'Foo: 1' -H 'Bar: 2' "$url"; fetch -H 'Foo: 1' -H 'Bar: 3' "$url"; eq "origin requests" "$(count)" 2; }
def vary-variants "two variants of one URL are both kept"
c_vary-variants() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'Vary: Foo')")
    fetch -H 'Foo: 1' "$url"; fetch -H 'Foo: 2' "$url"; fetch -H 'Foo: 1' "$url"; eq "Foo: 1" "$BD" r1
    fetch -H 'Foo: 2' "$url"; eq "Foo: 2" "$BD" r2; eq "origin requests" "$(count)" 2
}
def vary-multi-line-request "a request field on two lines is one value (combined)"
c_vary-multi-line-request() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'Vary: Foo')"); fetch -H 'Foo: 1' -H 'Foo: 2' "$url"; fetch -H 'Foo: 1, 2' "$url"; eq "origin requests" "$(count)" 1; }

# ── invalidation (§4.4) ────────────────────────────────────────────────
for m in POST PUT DELETE PATCH; do
    def "invalidate-$m" "a $m to the URL makes its entry stale"
    eval "c_invalidate-$m() { local url; url=\$(u \"\$(R 200 'Cache-Control: max-age=3600')\"); fetch \"\$url\"; fetch -X $m -d x \"\$url\"; fetch \"\$url\"; eq body \"\$BD\" r3; eq 'origin requests' \"\$(count)\" 3; }"
done
def invalidate-post-error "a POST answered 500 does not invalidate"
c_invalidate-post-error() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')|500|$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -X POST -d x "$url"; eq "POST status" "$ST" 500; fetch "$url"; eq body "$BD" r1; eq "origin requests" "$(count)" 2; }
def invalidate-head-not "a HEAD does not invalidate"
c_invalidate-head-not() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -I "$url"; fetch "$url"; eq body "$BD" r1; eq "origin requests" "$(count)" 1; }
def invalidate-other-url "a POST to another URL leaves this entry"
c_invalidate-other-url() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -X POST -d x "$(u "$(R 200)" "" "$ID2")"; fetch "$url"; eq body "$BD" r1; eq "origin requests" "$(count)" 1; }
def invalidate-location "a POST's Location (same origin) is invalidated"
c_invalidate-location() {
    local other; other=$(u "$(R 200 'Cache-Control: max-age=3600')" "" "$ID2")
    local url; url=$(u "$(R 201 "Location: ${other#"$H"}")")
    fetch "$other"; fetch -X POST -d x "$url"; fetch "$other"
    eq "origin requests for the Location" "$(count "$ID2")" 2
}
def invalidate-content-location "a POST's Content-Location (same origin) is invalidated"
c_invalidate-content-location() {
    local other; other=$(u "$(R 200 'Cache-Control: max-age=3600')" "" "$ID2")
    local url; url=$(u "$(R 200 "Content-Location: ${other#"$H"}")")
    fetch "$other"; fetch -X POST -d x "$url"; fetch "$other"
    eq "origin requests for the Content-Location" "$(count "$ID2")" 2
}

# ── stale-while-revalidate, stale-if-error (RFC 5861) ──────────────────
def swr-serves-stale "stale-while-revalidate: a stale entry within the window answers"
c_swr-serves-stale() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1, stale-while-revalidate=600' 'Age: 10')"); fetch "$url"; fetch "$url"; eq status "$ST" 200; eq body "$BD" r1; }
def swr-background-refresh "stale-while-revalidate: the stale answer starts a revalidation"
c_swr-background-refresh() {
    local url; url=$(u "$(R 200 'Cache-Control: max-age=1, stale-while-revalidate=600' 'Age: 10')|$(R 200 'Cache-Control: max-age=3600')")
    fetch "$url"; fetch "$url"
    # (the revalidation runs in the background: polled for, up to 5 s)
    local t; for t in $(seq 1 50); do [ "$(count)" -ge 2 ] && break; sleep 0.1; done
    for t in $(seq 1 50); do fetch "$url"; [ "$BD" = r2 ] && break; sleep 0.1; done
    eq body "$BD" r2; eq "origin requests" "$(count)" 2
}
def swr-past-window "stale-while-revalidate: past the window, to the origin"
c_swr-past-window() { miss "$(R 200 'Cache-Control: max-age=1, stale-while-revalidate=5' 'Age: 100')"; }
for code in 500 502 503 504; do
    def "sie-$code" "stale-if-error: a $code is answered with the stale entry"
    eval "c_sie-$code() { local url; url=\$(u \"\$(R 200 'Cache-Control: max-age=1, stale-if-error=600' 'Age: 10')|$code\"); fetch \"\$url\"; fetch \"\$url\"; eq status \"\$ST\" 200; eq body \"\$BD\" r1; eq 'origin requests' \"\$(count)\" 2; }"
done
def sie-past-window "stale-if-error: past the window the error goes through"
c_sie-past-window() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1, stale-if-error=5' 'Age: 100')|500"); fetch "$url"; fetch "$url"; eq status "$ST" 500; }
def sie-request "request stale-if-error: a 500 is answered with the stale entry"
c_sie-request() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10')|500"); fetch "$url"; fetch -H 'Cache-Control: stale-if-error=600' "$url"; eq status "$ST" 200; eq body "$BD" r1; }
def sie-none "no stale-if-error: the 500 goes through"
c_sie-none() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1' 'Age: 10')|500"); fetch "$url"; fetch "$url"; eq status "$ST" 500; }
def sie-must-revalidate "stale-if-error does not override must-revalidate"
c_sie-must-revalidate() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1, must-revalidate, stale-if-error=600' 'Age: 10')|500"); fetch "$url"; fetch "$url"; eq status "$ST" 500; }
def sie-success "stale-if-error: a 200 replaces the entry as usual"
c_sie-success() { local url; url=$(u "$(R 200 'Cache-Control: max-age=1, stale-if-error=600' 'Age: 10')|$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch "$url"; eq body "$BD" r2; fetch "$url"; eq body "$BD" r2; eq "origin requests" "$(count)" 2; }

# ── HEAD, ranges, keys, Cache-Status ───────────────────────────────────
def head-from-get "a HEAD is answered from a stored GET"
c_head-from-get() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600' 'ETag: "a"')"); fetch "$url"; fetch -I "$url"; eq status "$ST" 200; eq Content-Length "$(hdr Content-Length)" 2; eq ETag "$(hdr ETag)" '"a"'; eq "origin requests" "$(count)" 1; }
def head-not-for-get "a HEAD's response does not answer a later GET"
c_head-not-for-get() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch -I "$url"; fetch "$url"; eq body "$BD" r2; eq "origin requests" "$(count)" 2; }
def head-stored "a HEAD's response may answer a later HEAD"
c_head-stored() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch -I "$url"; fetch -I "$url"; eq "origin requests" "$(count)" 1; }
def range-from-stored "a Range request is answered from a stored complete response (206)"
c_range-from-stored() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; fetch -H 'Range: bytes=0-0' "$url"; eq status "$ST" 206; eq body "$BD" r; eq "origin requests" "$(count)" 1; }
def key-path "another path is another key"
c_key-path() { local s; s=$(R 200 'Cache-Control: max-age=3600'); fetch "$(u "$s" /a)"; fetch "$(u "$s" /b)"; eq "origin requests" "$(count)" 2; }
def key-host-case "the host is matched in any case"
c_key-host-case() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch -H 'Host: Example.COM' "$url"; fetch -H 'Host: example.com' "$url"; eq "origin requests" "$(count)" 1; }
def cache-status "Cache-Status (RFC 9211): fwd=uri-miss, then hit"
c_cache-status() { local url; url=$(u "$(R 200 'Cache-Control: max-age=3600')"); fetch "$url"; has "miss" "$(hdr Cache-Status)" "fwd=uri-miss"; fetch "$url"; has "hit" "$(hdr Cache-Status)" "hit"; }

# ── run ───────────────────────────────────────────────────────────────
[ ${#CASES[@]} -le 512 ] || { echo "FAIL more than 512 cases: the origin has 1024 ids"; exit 1; }
SELECT=("$@")
# a selector that names no case is a mistake, not an empty run
for s in "${SELECT[@]}"; do
    known=0
    for name in "${CASES[@]}"; do [ "$s" = "$name" ] && known=1; done
    [ $known = 1 ] || { echo "FAIL no case is named $s"; exit 1; }
done
CPIDS=()
idx=0
for name in "${CASES[@]}"; do
    if [ ${#SELECT[@]} -gt 0 ]; then
        hit_sel=0
        for s in "${SELECT[@]}"; do [ "$s" = "$name" ] && hit_sel=1; done
        [ $hit_sel = 1 ] || { idx=$((idx + 1)); continue; }
    fi
    (
        ID=$((idx * 2)) ID2=$((idx * 2 + 1))
        "c_$name"
        printf '%s' "$FAILS" > "$W/res.$idx"
    ) & CPIDS+=($!)
    idx=$((idx + 1))
done
# (only the cases: a bare wait would wait for the servers too)
for p in "${CPIDS[@]}"; do wait "$p"; done

n_ok=0 n_dev=0 n_bug=0 n_fail=0
idx=0
for name in "${CASES[@]}"; do
    f="$W/res.$idx"
    idx=$((idx + 1))
    [ -f "$f" ] || continue
    r=$(cat "$f")
    listed="${DEVIATION[$name]:-}"
    bug="${KNOWN_BUG[$name]:-}"
    if [ -z "$r" ]; then
        if [ -n "$listed$bug" ]; then
            echo "FAIL $name — listed as ${listed:+a deviation}${bug:+a known bug} but passes now: take it off the list"
            n_fail=$((n_fail + 1))
        else
            echo "ok $name"
            n_ok=$((n_ok + 1))
        fi
    elif [ -n "$bug" ]; then
        echo "KNOWN-BUG $name — $bug"
        n_bug=$((n_bug + 1))
    elif [ -n "$listed" ]; then
        echo "DEVIATION $name — $listed"
        n_dev=$((n_dev + 1))
    else
        echo "FAIL $name (${DESC[$name]}) — $r"
        n_fail=$((n_fail + 1))
    fi
done
echo "cache conformance: $((n_ok + n_dev + n_bug + n_fail)) cases: $n_ok ok, $n_dev deviations, $n_bug known bugs, $n_fail failed"
[ $n_fail = 0 ] || { tail -20 "$W/np.log"; exit 1; }

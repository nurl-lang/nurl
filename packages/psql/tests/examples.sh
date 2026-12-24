#!/usr/bin/env bash
# tests/examples.sh BIN URL — the three programs of examples/, as BIN/etl,
# BIN/web and BIN/worker, against the server of URL. BIN/psql is the package's
# command. run.sh builds them and calls this. It needs curl.
set -uo pipefail

BIN="$1" URL="$2" PORT="${PSQL_TEST_WEB_PORT:-18080}" bad=0
WORKERS=() WEB=""
# Tables of their own, in a schema that every connection begins in.
OWN="$URL&options=-c%20search_path%3Dnurl_example"

sql() { timeout 20 "$BIN/psql" "$OWN" -c "$1" 2>&1; }

finish() {
    [ -z "$WEB" ] || kill "$WEB" 2>/dev/null
    [ ${#WORKERS[@]} -eq 0 ] || kill "${WORKERS[@]}" 2>/dev/null
    sql "DROP SCHEMA nurl_example CASCADE" >/dev/null
    wait 2>/dev/null
}
trap finish EXIT

# is LABEL WANT GOT
is() {
    if [ "$2" = "$3" ]; then echo "ok   $1"; else
        printf 'FAIL %s\n  wanted: %s\n  got:    %s\n' "$1" "$2" "$3"
        bad=1
    fi
}

# The one value a query answers.
value() { sql "$1" | sed -n '3s/^ *//;3s/ *$//;3p'; }

# value_becomes WANT SQL: wait for it, ten seconds.
value_becomes() {
    local k got
    for k in $(seq 100); do
        got="$(value "$2")"
        [ "$got" != "$1" ] || break
        sleep 0.1
    done
    echo "$got"
}

sql "DROP SCHEMA IF EXISTS nurl_example CASCADE" >/dev/null
sql "CREATE SCHEMA nurl_example" >/dev/null
sql "CREATE TABLE orders (id bigserial PRIMARY KEY, customer text NOT NULL CHECK (customer <> ''), total numeric(12,2) NOT NULL, rate numeric NOT NULL DEFAULT 1, placed timestamptz DEFAULT now(), UNIQUE (customer, total));
CREATE TABLE orders_eur (id int8, customer text, eur numeric, placed timestamptz);
CREATE TABLE jobs (id bigserial PRIMARY KEY, what text, due timestamptz DEFAULT now());
CREATE TABLE done (what text)" >/dev/null

# ── web ──
DATABASE_URL="$OWN" PORT="$PORT" "$BIN/web" 2>/dev/null & WEB=$!
ask() { curl -s --max-time 10 -w ' %{http_code}' "$@"; }
at="http://127.0.0.1:$PORT/orders"
for k in $(seq 100); do ask "$at/1" >/dev/null && break; sleep 0.1; done
is "web: an order" '{"id":1,"customer":"Ada","total":"12.50"} 201' "$(ask -d '{"customer":"Ada","total":"12.50"}' "$at")"
is "web: …read back" '{"id":1,"customer":"Ada","total":"12.50"} 200' "$(ask "$at/1")"
is "web: …twice" 'there is one already 409' "$(ask -d '{"customer":"Ada","total":"12.50"}' "$at")"
is "web: what the table does not take" 'the table does not take that 400' "$(ask -d '{"customer":"Eve","total":"much"}' "$at")"
is "web: none such" 'no such order 404' "$(ask "$at/99")"
kill -TERM "$WEB"
wait "$WEB"
is "web: ends when it is told to" 0 $?
WEB=""

# ── etl ──
sql "INSERT INTO orders (customer, total, rate) SELECT 'c' || g, g + 0.01, 0.123456789 FROM generate_series(1, 20000) g; INSERT INTO orders VALUES (999999999, 'none', 5, 1, NULL)" >/dev/null
is "etl: every row" "20002 rows" "$(FROM_URL="$OWN" TO_URL="$OWN" timeout 60 "$BIN/etl" 2>&1)"
is "etl: …and again" "20002 rows" "$(FROM_URL="$OWN" TO_URL="$OWN" timeout 60 "$BIN/etl" 2>&1)"
is "etl: …all of them as they should be" 0 "$(value "SELECT count(*) FROM (SELECT id, customer, total * rate, placed FROM orders EXCEPT ALL SELECT * FROM orders_eur) q")"
is "etl: …and no other" 20002 "$(value "SELECT count(*) FROM orders_eur")"

# ── worker ──
# (Its connections are told from others by their name.)
DATABASE_URL="$OWN&application_name=nurl_worker" "$BIN/worker" 2>/dev/null & WORKERS+=($!)
DATABASE_URL="$OWN&application_name=nurl_worker" "$BIN/worker" 2>/dev/null & WORKERS+=($!)
sql "INSERT INTO jobs (what) SELECT 'job' || g FROM generate_series(1, 300) g; INSERT INTO jobs (what) VALUES ('42'); NOTIFY jobs" >/dev/null
is "worker: every job" 300 "$(value_becomes 300 "SELECT count(DISTINCT what) FROM done")"
is "worker: …once" 300 "$(value "SELECT count(*) FROM done")"
is "worker: …and the one that fails is not lost" 42 "$(value "SELECT what FROM jobs")"
sql "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'nurl_worker'" >/dev/null
sql "INSERT INTO jobs (what) VALUES ('after')" >/dev/null
is "worker: goes on after its connections were lost" 1 "$(value_becomes 1 "SELECT count(*) FROM done WHERE what = 'AFTER'")"

exit $bad

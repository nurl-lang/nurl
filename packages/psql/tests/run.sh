#!/usr/bin/env bash
# tests/run.sh — the psql package's tests.
#
#   tests/run.sh wire            the protocol codec, and servers that break the
#                                protocol; no PostgreSQL (AddressSanitizer)
#   tests/run.sh live [MAJOR…]   the client against PostgreSQL (AddressSanitizer), the
#                                command, the README's quick start and the programs
#                                of examples/ (with curl); every major
#                                named, or every one installed, at the same time
#   tests/run.sh all             both (the default)
#   tests/run.sh bouncer [MAJOR] 2000 fibers through PgBouncer in transaction mode,
#                                without prepared statements kept and with them
#
# It needs a NURL toolchain and nothing else of the NURL repository: `nurl`
# and `nurlpkg` on PATH, or $NURL_HOME naming the toolchain's directory. The
# sanitized builds need clang.
#
# With PSQL_TEST_PORT set, `live` uses that server (PSQL_TEST_HOST, _USER,
# _PASSWORD, _DB as live_test.nu reads them). Otherwise it starts a cluster of
# its own per major from the server binaries under /usr/lib/postgresql/MAJOR/bin
# ($PG_ROOT for another root) or, when there are none, from the ones on PATH:
# SCRAM-SHA-256 logins, TLS on with a self-signed certificate, listening on
# 127.0.0.1 alone, in a temporary directory removed at the end. The server
# refuses to run as root, so as root it runs as $PSQL_TEST_PG_USER (postgres).
# Asking for `live` with no server to be found is an error, not a skip.
set -euo pipefail

cd "$(dirname "$0")/.."
PKG="$PWD"

if [ -n "${NURL_HOME:-}" ]; then PATH="$NURL_HOME/bin:$PATH"; fi
command -v nurl >/dev/null && command -v nurlpkg >/dev/null || {
    echo "run.sh: no NURL toolchain: put nurl and nurlpkg on PATH, or set NURL_HOME" >&2
    exit 2
}

PG_ROOT="${PG_ROOT:-/usr/lib/postgresql}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/nurl-psql.XXXXXX")"
chmod 755 "$WORK"

as_pg() {
    if [ "$(id -u)" = 0 ]; then
        setpriv --reuid="${PSQL_TEST_PG_USER:-postgres}" --regid="${PSQL_TEST_PG_USER:-postgres}" --init-groups "$@"
    else
        "$@"
    fi
}

# Stop every server that runs; false when one does not stop.
stop_servers() {
    local c rc=0
    for c in "$WORK"/pg-*/bouncer-*/pid; do [ ! -s "$c" ] || kill "$(cat "$c")" 2>/dev/null || true; done
    for c in "$WORK"/pg-*; do
        [ -e "$c/data/postmaster.pid" ] || continue
        (cd "$c" && as_pg "$(cat "$c/bin")/pg_ctl" -D "$c/data" -m immediate stop) >/dev/null 2>&1 || rc=1
    done
    return $rc
}

# An interrupted run still has workers, and one may be starting a server: no
# new one starts from here on, the checks end when their server stops, and
# the last look comes after the last worker.
cleanup() {
    trap '' INT TERM
    : >"$WORK/stopping"
    while [ -n "$(jobs -pr)" ]; do
        stop_servers || true
        sleep 0.2
    done
    if stop_servers; then rm -rf "$WORK"; else echo "run.sh: a test server is still running; its files are in $WORK" >&2; fi
}
trap cleanup EXIT

# build NAME SOURCE [SAN] — the compiler's output is shown only when it fails.
build() {
    local log="$WORK/$1.log"
    if ! NURL_SAN="${3:-0}" nurl "$2" "$WORK/$1" >"$log" 2>&1; then
        echo "FAIL build $2" >&2
        cat "$log" >&2
        return 1
    fi
    echo "built $2"
}

# Run a test program; one that hangs is stopped and fails (exit 124).
limited() { timeout "${PSQL_TEST_TIMEOUT:-120}" "$@"; }

# Wait for every background job named; fail when one did.
join() {
    local rc=0 p
    for p in "$@"; do wait "$p" || rc=1; done
    return $rc
}

wire() {
    local pids=()
    build wire tests/wire_test.nu 1 & pids+=($!)
    build hostile tests/hostile_test.nu 1 & pids+=($!)
    build config tests/config_test.nu 1 & pids+=($!)
    build login tests/login_test.nu 1 & pids+=($!)
    build libpq tests/libpq_test.nu 1 & pids+=($!)
    build sim tests/sim_test.nu 1 & pids+=($!)
    refuses tests/refused_spawn.nu "NotSend\|not Send" & pids+=($!)
    refuses tests/refused_row.nu "holds a view of" & pids+=($!)
    join "${pids[@]}"
    limited "$WORK/wire"
    limited "$WORK/hostile"
    limited "$WORK/config"
    limited "$WORK/login"
    limited "$WORK/libpq"
    limited "$WORK/sim"
}

# A program the compiler has to refuse, and why.
refuses() {
    local log="$WORK/$(basename "$1").log"
    if nurl "$1" "$log.out" >"$log" 2>&1; then echo "FAIL $1 compiled" >&2; return 1; fi
    if ! grep -q "$2" "$log"; then
        echo "FAIL $1 was refused for another reason" >&2
        cat "$log" >&2
        return 1
    fi
    echo "refused $1"
}

# The README's first ```nurl block, compiled as a program of a project that
# depends on this package.
build_quickstart() {
    local d="$WORK/quickstart-project"
    mkdir -p "$d/deps"
    ln -s "$PKG" "$d/deps/psql"
    ln -s "$PKG/deps/cli" "$d/deps/cli"
    awk '/^```nurl$/ && !n { on = 1; n = 1; next } /^```$/ { on = 0 } on' README.md >"$d/quickstart.nu"
    if [ ! -s "$d/quickstart.nu" ]; then echo "FAIL README.md has no nurl block" >&2; return 1; fi
    if ! (cd "$d" && nurl quickstart.nu "$WORK/quickstart") >"$WORK/quickstart.log" 2>&1; then
        echo "FAIL build README quick start" >&2
        cat "$WORK/quickstart.log" >&2
        return 1
    fi
    echo "built README quick start"
}

# certificates HASH — into the current directory: a CA, one for the server
# (`localhost`) and one for the role nurl_cert signed by it, and one that has
# nothing to do with them.
certificates() {
    local name key=(-newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes)
    as_pg openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=nurl test CA" -addext "keyUsage=critical,keyCertSign" -keyout ca.key -out ca.crt &&
        as_pg openssl req -x509 "${key[@]}" -days 2 -subj "/CN=localhost" -keyout other.key -out other.crt &&
        echo "subjectAltName=DNS:localhost" | as_pg tee san >/dev/null || return 1
    for name in localhost client; do
        as_pg openssl req "${key[@]}" -subj "/CN=$([ $name = client ] && echo nurl_cert || echo $name)" -keyout $name.key -out $name.csr &&
            as_pg openssl x509 -req -in $name.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 2 "-$1" -extfile san -out $name.crt || return 1
    done
    as_pg chmod 600 ./*.key
}

# start_cluster NAME BIN PORT
start_cluster() {
    local c="$WORK/pg-$1" bin="$2" port="$3"
    mkdir "$c"
    echo "$bin" >"$c/bin"
    echo secret >"$c/pw"
    if [ "$(id -u)" = 0 ]; then chown "${PSQL_TEST_PG_USER:-postgres}" "$c"; fi
    (
        cd "$c"
        as_pg "$bin/initdb" -D "$c/data" -U nurl --pwfile="$c/pw" --auth=scram-sha-256 -E UTF8 >"$c/init.log" 2>&1 || {
            cat "$c/init.log" >&2
            exit 1
        }
        as_pg mkdir "$c/certs" && cd "$c/certs"
        # Three hashes among the majors: a login is bound to the certificate
        # by the hash that it is signed with.
        certificates "$(printf '%s\n' sha256 sha384 sha512 | sed -n "$((port % 3 + 1))p")" >"$c/certs.log" 2>&1 || {
            cat "$c/certs.log" >&2
            exit 1
        }
        cd "$c"
        printf '%s\n' "hostssl all nurl_cert all cert" "host all nurl_trust all trust" "host all all all scram-sha-256" |
            as_pg tee "$c/data/pg_hba.conf" >/dev/null
        printf '%s\n' "port = $port" "listen_addresses = '127.0.0.1'" "unix_socket_directories = '$c'" \
            "ssl = on" "ssl_cert_file = '$c/certs/localhost.crt'" "ssl_key_file = '$c/certs/localhost.key'" \
            "ssl_ca_file = '$c/certs/ca.crt'" "fsync = off" | as_pg tee -a "$c/data/postgresql.conf" >/dev/null
        [ ! -e "$WORK/stopping" ] || exit 1
        as_pg "$bin/pg_ctl" -D "$c/data" -l "$c/data/server.log" -w start >/dev/null || {
            cat "$c/data/server.log" >&2
            exit 1
        }
        printf 'CREATE ROLE %s LOGIN;\n' nurl_cert nurl_trust nurl_typed |
            PGPASSWORD=secret "$bin/psql" -q -h 127.0.0.1 -p "$port" -U nurl -d postgres
    )
}

# TEXT with every byte percent-encoded, for a part of a URI.
url_part() { printf %s "$1" | od -An -v -tx1 | tr -d ' \n' | sed 's/../%&/g'; }

# The server PSQL_TEST_* names, settled once: the live test, the command and
# the quick start all read the values this leaves.
server_settings() {
    if ! [[ "$PSQL_TEST_PORT" =~ ^[1-9][0-9]{0,4}$ ]] || [ "$PSQL_TEST_PORT" -gt 65535 ]; then
        echo "run.sh: PSQL_TEST_PORT is not a port number: $PSQL_TEST_PORT" >&2
        exit 2
    fi
    export PSQL_TEST_PORT PSQL_TEST_HOST="${PSQL_TEST_HOST:-127.0.0.1}" PSQL_TEST_USER="${PSQL_TEST_USER:-postgres}"
    export PSQL_TEST_PASSWORD="${PSQL_TEST_PASSWORD:-}" PSQL_TEST_DB="${PSQL_TEST_DB-postgres}"
    # Set but empty: the login's own database.
    if [ -z "$PSQL_TEST_DB" ]; then PSQL_TEST_DB="$PSQL_TEST_USER"; fi
}

# The live checks against the server PSQL_TEST_* names. Each program's exit
# status is tested by hand: errexit is off in a function an `if` calls.
live_checks() {
    limited "$WORK/live" || { echo "FAIL live_test exited with $?"; return 1; }
    limited "$WORK/session" || { echo "FAIL session_test exited with $?"; return 1; }
    limited "$WORK/copy" || { echo "FAIL copy_test exited with $?"; return 1; }
    limited "$WORK/types" || { echo "FAIL types_test exited with $?"; return 1; }
    limited "$WORK/codec" || { echo "FAIL codec_test exited with $?"; return 1; }
    limited "$WORK/listen" || { echo "FAIL listen_test exited with $?"; return 1; }
    limited "$WORK/pool" || { echo "FAIL pool_test exited with $?"; return 1; }
    limited "$WORK/secure" || { echo "FAIL secure_test exited with $?"; return 1; }
    PSQL_TEST_TIMEOUT="${PSQL_TEST_TIMEOUT:-300}" limited "$WORK/cut" || { echo "FAIL cut_test exited with $?"; return 1; }
    # (No length that a server claims is worth an allocation of 64 MiB here.)
    ASAN_OPTIONS="${ASAN_OPTIONS:-}:max_allocation_size_mb=64" limited "$WORK/fuzz" || { echo "FAIL fuzz_test exited with $?"; return 1; }
    PSQL_TEST_TIMEOUT=$((${PSQL_SOAK_SECONDS:-10} + ${PSQL_TEST_TIMEOUT:-120})) limited "$WORK/soak" || { echo "FAIL soak_test exited with $?"; return 1; }
    limited "$WORK/cancel" || { echo "FAIL cancel_test exited with $?"; return 1; }
    local out url rc
    out="$(PGPASSWORD="$PSQL_TEST_PASSWORD" limited "$WORK/psql" -h "$PSQL_TEST_HOST" -p "$PSQL_TEST_PORT" \
        -U "$PSQL_TEST_USER" -d "$PSQL_TEST_DB" --sslmode require -c "select 41 + 1 as answer")" ||
        { printf 'FAIL the command exited with an error\n%s\n' "$out"; return 1; }
    case "$out" in
        *answer*42*"(1 row)"*) echo "ok   the command: -c over TLS" ;;
        *) printf 'FAIL the command: -c over TLS\n%s\n' "$out"; return 1 ;;
    esac
    out="$("$WORK/psql" -h "$PSQL_TEST_HOST" -p "$PSQL_TEST_PORT" --sslmode verify-ful -c "select 1" 2>&1)" && rc=0 || rc=$?
    if [ "$rc" = 2 ]; then echo "ok   the command: a misspelled sslmode is refused"
    else printf 'FAIL the command: a misspelled sslmode, exit %s\n%s\n' "$rc" "$out"; return 1; fi
    url="postgres://$(url_part "$PSQL_TEST_USER"):$(url_part "$PSQL_TEST_PASSWORD")"
    url="$url@$PSQL_TEST_HOST:$PSQL_TEST_PORT/$(url_part "$PSQL_TEST_DB")?sslmode=require"
    out="$(limited "$WORK/psql" "$url" -c "select 6 * 7")" || true
    case "$out" in
        *42*"(1 row)"*) echo "ok   the command: a URL, percent-encoded" ;;
        *) printf 'FAIL the command: a URL, percent-encoded\n%s\n' "$out"; return 1 ;;
    esac
    out="$(DATABASE_URL="$url" limited "$WORK/quickstart")" ||
        { printf "FAIL the README's quick start exited with an error\n%s\n" "$out"; return 1; }
    if [ "$out" = "$(printf "1 O'Brien\n2 O'Brien\n3 O'Brien")" ]; then
        echo "ok   the README's quick start runs as written"
    else
        printf "FAIL the README's quick start runs as written\n%s\n" "$out"
        return 1
    fi
    PSQL_TEST_WEB_PORT=$((PSQL_TEST_PORT < 60000 ? PSQL_TEST_PORT + 1000 : 18080)) bash tests/examples.sh "$WORK" "$url" || return 1
    # Last: it ends connections on the server and starts a cluster of ours anew.
    limited "$WORK/fault" || { echo "FAIL fault_test exited with $?"; return 1; }
}

# restarter NAME BIN — a program that starts the cluster anew, and its path.
restarter() {
    local c="$WORK/pg-$1"
    printf '%s\n' '#!/usr/bin/env bash' "$(declare -f as_pg)" "cd '$c' && as_pg '$2/pg_ctl' -D data -l data/server.log -m fast -w restart >/dev/null" >"$c/restart"
    chmod 755 "$c/restart"
    echo "$c/restart"
}

# live_one NAME BIN PORT — a cluster of its own, its output kept together.
live_one() {
    if start_cluster "$1" "$2" "$3" >"$WORK/out-$1" 2>&1 && (
        export PSQL_TEST_HOST=127.0.0.1 PSQL_TEST_PORT="$3" PSQL_TEST_USER=nurl PSQL_TEST_PASSWORD=secret PSQL_TEST_DB=postgres
        export PSQL_TEST_CERTS="$WORK/pg-$1/certs" PSQL_TEST_RESTART
        PSQL_TEST_RESTART="$(restarter "$1" "$2")"
        live_checks
    ) >>"$WORK/out-$1" 2>&1; then
        echo "PostgreSQL $1: $(grep -c '^ok' "$WORK/out-$1") checks passed"
    else
        echo "FAIL PostgreSQL $1" >&2
        grep -v '^ok ' "$WORK/out-$1" >&2 || true
        return 1
    fi
}

live() {
    local pids=() majors=() m bin
    if [ -n "${PSQL_TEST_PORT:-}" ]; then server_settings; else
        if [ $# -gt 0 ]; then majors=("$@")
        else for bin in $(ls -d "$PG_ROOT"/*/bin/initdb 2>/dev/null | sort -V); do
            m="${bin%/bin/initdb}"; majors+=("${m##*/}")
        done; fi
        for m in "${majors[@]}"; do
            [ -x "$PG_ROOT/$m/bin/initdb" ] || { echo "run.sh: no PostgreSQL $m server under $PG_ROOT" >&2; exit 2; }
        done
        if [ ${#majors[@]} -eq 0 ] && ! command -v initdb >/dev/null; then
            echo "run.sh: no PostgreSQL server binaries, and PSQL_TEST_PORT is not set" >&2
            exit 2
        fi
    fi

    build live tests/live_test.nu 1 & pids+=($!)
    build session tests/session_test.nu 1 & pids+=($!)
    build copy tests/copy_test.nu 1 & pids+=($!)
    build cancel tests/cancel_test.nu 1 & pids+=($!)
    build types tests/types_test.nu 1 & pids+=($!)
    build listen tests/listen_test.nu 1 & pids+=($!)
    build pool tests/pool_test.nu 1 & pids+=($!)
    build secure tests/secure_test.nu 1 & pids+=($!)
    build codec tests/codec_test.nu 1 & pids+=($!)
    build cut tests/cut_test.nu & pids+=($!)
    build fuzz tests/fuzz_test.nu 1 & pids+=($!)
    build soak tests/soak_test.nu & pids+=($!)
    build fault tests/fault_test.nu 1 & pids+=($!)
    build psql src/main.nu & pids+=($!)
    for m in etl web worker; do build $m examples/$m.nu & pids+=($!); done
    build_quickstart & pids+=($!)
    join "${pids[@]}"

    if [ -n "${PSQL_TEST_PORT:-}" ]; then live_checks; return; fi
    # Below the ports a system gives to outgoing connections (32768 and up on
    # Linux), of which the tests make thousands: one of those could sit on it.
    local port="${PSQL_TEST_BASE_PORT:-15400}"
    if [ ${#majors[@]} -eq 0 ]; then live_one path "$(dirname "$(command -v initdb)")" "$port"; return; fi
    pids=()
    for m in "${majors[@]}"; do live_one "$m" "$PG_ROOT/$m/bin" $((port + m)) & pids+=($!); done
    join "${pids[@]}"
}

# start_bouncer NAME PORT SERVER-PORT STATEMENTS — a PgBouncer before the cluster
# NAME that lends three server connections, each for a transaction, and keeps
# track of STATEMENTS prepared statements of a client.
start_bouncer() {
    local d="$WORK/pg-$1/bouncer-$4" n
    as_pg mkdir "$d"
    printf '"nurl" "secret"\n' | as_pg tee "$d/users" >/dev/null
    printf '%s\n' "[databases]" "* = host=127.0.0.1 port=$3" "[pgbouncer]" "listen_addr = 127.0.0.1" "listen_port = $2" \
        "unix_socket_dir =" "auth_type = scram-sha-256" "auth_file = $d/users" "pool_mode = transaction" "default_pool_size = 3" \
        "max_client_conn = 200" "max_prepared_statements = $4" "logfile = $d/log" "pidfile = $d/pid" | as_pg tee "$d/ini" >/dev/null
    as_pg pgbouncer -q -d "$d/ini" || return 1
    for n in {1..100}; do (: </dev/tcp/127.0.0.1/"$2") 2>/dev/null && return 0; sleep 0.1; done
    echo "FAIL PgBouncer does not answer" >&2
    return 1
}

bouncer() {
    local m="${1:-$(ls "$PG_ROOT" 2>/dev/null | sort -V | tail -1)}" port="${PSQL_TEST_BASE_PORT:-15400}" kept rc=0
    PATH="$PATH:/usr/sbin"
    command -v pgbouncer >/dev/null || { echo "run.sh: no pgbouncer on PATH" >&2; exit 2; }
    [ -x "$PG_ROOT/$m/bin/initdb" ] || { echo "run.sh: no PostgreSQL $m server under $PG_ROOT" >&2; exit 2; }
    build soak tests/soak_test.nu
    port=$((port + 100))
    start_cluster "$m" "$PG_ROOT/$m/bin" "$port"
    export PSQL_TEST_HOST=127.0.0.1 PSQL_TEST_USER=nurl PSQL_TEST_PASSWORD=secret PSQL_TEST_DB=postgres
    for kept in 0 100; do
        start_bouncer "$m" $((port + 1 + kept)) "$port" "$kept"
        echo "PgBouncer in transaction mode, $kept prepared statements a client:"
        # (With 0 it knows none of the client's: the client keeps none either.)
        PSQL_TEST_PORT=$((port + 1 + kept)) PSQL_SOAK_STMT_CACHE=$((kept * 64 / 100)) \
            PSQL_TEST_TIMEOUT=$((${PSQL_SOAK_SECONDS:-10} + ${PSQL_TEST_TIMEOUT:-120})) limited "$WORK/soak" || rc=1
    done
    return $rc
}

[ -e deps/cli ] || nurlpkg install >"$WORK/install.log" 2>&1 || { cat "$WORK/install.log" >&2; exit 1; }

cmd="${1:-all}"
[ $# -eq 0 ] || shift
case "$cmd" in
    wire) wire ;;
    live) live "$@" ;;
    all) wire; live "$@" ;;
    bouncer) bouncer "$@" ;;
    *) echo "usage: tests/run.sh [wire | live [MAJOR…] | all [MAJOR…] | bouncer [MAJOR]]" >&2; exit 2 ;;
esac
echo "psql: $cmd passed"

#!/usr/bin/env bash
# ============================================================
#  tools/w3c_trace_gate.sh — W3C Trace Context conformance gate
#
#  Runs the W3C's own validation suite (github.com/w3c/trace-context,
#  test/test.py, pinned below) against tools/w3c_trace/service.nu: an HTTP
#  service that takes a caller's traceparent and tracestate, and hands the
#  trace on in the calls it makes. Every test must pass, the strict ones
#  included.
#
#  Tools: build/nurlc, python3 with aiohttp, and git (or $W3C_TRACE_DIR, a
#  checkout of the suite at the pinned commit).
#
#  Usage:  ./tools/w3c_trace_gate.sh       (from the repo root)
#  Exit:   0 = every test passed · 1 = a deviation · 2 = tooling
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

SUITE_REPO=https://github.com/w3c/trace-context
SUITE_COMMIT=acab820be9db7b3433668baa5cdd43f57f4c4be0
SUITE_TESTS=41
PORT="${W3C_TRACE_PORT:-18474}"
HARNESS="${W3C_TRACE_HARNESS_PORT:-18475}"

[[ -x build/nurlc ]] || { echo "w3c_trace_gate: build/nurlc missing — run ./build.sh" >&2; exit 2; }
python3 -c 'import aiohttp' 2>/dev/null || { echo "w3c_trace_gate: python3 needs aiohttp" >&2; exit 2; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/w3c-trace.XXXXXX")"
SERVICE=
cleanup() { [[ -n "$SERVICE" ]] && kill "$SERVICE" 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT

SUITE="${W3C_TRACE_DIR:-$WORK/suite}"
if [[ ! -d "$SUITE" ]]; then
    git init -q "$SUITE" && git -C "$SUITE" fetch -q --depth 1 "$SUITE_REPO" "$SUITE_COMMIT" \
        && git -C "$SUITE" checkout -q FETCH_HEAD \
        || { echo "w3c_trace_gate: could not fetch the suite" >&2; exit 2; }
fi
have="$(git -C "$SUITE" rev-parse HEAD 2>/dev/null)"
[[ "$have" == "$SUITE_COMMIT" ]] || { echo "w3c_trace_gate: the suite is at ${have:-?}, not $SUITE_COMMIT" >&2; exit 2; }

./nurl.sh tools/w3c_trace/service.nu "$WORK/service" >"$WORK/build.log" 2>&1 \
    || { echo "w3c_trace_gate: building the service failed:" >&2; cat "$WORK/build.log" >&2; exit 2; }
"$WORK/service" "$PORT" 2>"$WORK/service.log" &
SERVICE=$!
# (Its own word that it listens, not an answer on the port: another process
# may hold that one.)
for _ in $(seq 1 100); do
    grep -qs "^listening" "$WORK/service.log" && break
    kill -0 "$SERVICE" 2>/dev/null || break
    sleep 0.05
done
if ! grep -qs "^listening" "$WORK/service.log"; then
    echo "w3c_trace_gate: the service did not start on port $PORT:" >&2
    cat "$WORK/service.log" >&2
    exit 1
fi

SPEC_LEVEL=2 STRICT_LEVEL=2 HARNESS_PORT="$HARNESS" python3 "$SUITE/test/test.py" "http://127.0.0.1:$PORT/test" >"$WORK/suite.log" 2>&1
if kill -0 "$SERVICE" 2>/dev/null && grep -qx "Ran $SUITE_TESTS tests in .*" "$WORK/suite.log" && grep -qx "OK" "$WORK/suite.log"; then
    echo "w3c_trace_gate: $SUITE_TESTS of $SUITE_TESTS tests pass"
else
    echo "w3c_trace_gate: FAIL" >&2
    cat "$WORK/suite.log" "$WORK/service.log" >&2
    exit 1
fi

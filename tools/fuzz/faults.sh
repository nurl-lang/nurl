#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/fuzz/faults.sh — tests of the corpus, run again while the kernel
#  gives its rare answers: a part of a read or a write, a call a signal
#  interrupted (tools/fuzz/faults.c says which; AGORA-1555). The program must
#  say what it always says: its golden is the oracle.
#
#  Usage:  tools/fuzz/faults.sh [--all] [--seeds "1 2 3"] [NAME…]
#            the tests that use files, pipes, processes and local sockets;
#            --all: those over the network too
#  Env:    NURL_TEST_JOBS, NURL_TEST_TIMEOUT as compiler/tests/run_tests.sh
#  Exit:   0 every test says what its golden says · 1 one does not ·
#          2 setup error
#
#  Not covered: what libc calls for itself (fread, printf), which a
#  preloaded library does not see (tools/tests/test_signals_io.py), failed
#  calls (a full disk, no memory), and a program's own C code.
# ============================================================
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CC="${CC:-clang}"
[ "$(uname -s)" = Linux ] || { echo "faults: SKIP (not Linux)"; exit 0; }
what='std/(fs|fswatch|mmap|pfile|pipe|process|term|unixsock)\.nu|fs/|ext/(tempfile|zip|tar|mcp)'
seeds="1 2" names=()
while [ $# -gt 0 ]; do
    case "$1" in
        --all)   what="$what|std/(net|dns|udp|tls|async|channel|time|signal|random)|ext/(http|websocket|smtp|mqtt|sqlite)"; shift ;;
        --seeds) seeds="$2"; shift 2 ;;
        -*)      echo "faults: unknown option $1" >&2; exit 2 ;;
        *)       names+=("$1"); shift ;;
    esac
done
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
"$CC" -O1 -Wall -Wextra -Werror -shared -fPIC "$ROOT/tools/fuzz/faults.c" -o "$TMP/faults.so" -ldl || exit 2
if [ ${#names[@]} -eq 0 ]; then
    # (a test of a refusal runs nothing)
    mapfile -t names < <(cd "$ROOT/compiler/tests" && grep -lE "^\\$ \`stdlib/($what)" ./*.nu |
        sed 's|^\./||; s|\.nu$||' | grep -vE '^(diag|borrow|should)_')
fi
faults=""
for s in $seeds; do faults="$faults short:$s eintr:$s slowfs:$s"; done
echo "faults: ${#names[@]} test(s), each under$faults"
FAULT_LOG="$TMP/given" NURL_TEST_FAULTS="$faults" NURL_TEST_FAULT_LIB="$TMP/faults.so" \
    "$ROOT/compiler/tests/run_tests.sh" "${names[@]}"
rc=$?
# A run in which nothing went wrong on purpose proves nothing.
awk '{ n++; s += $1; if ($1) k++ } END { printf "faults: %d in %d run(s), %d of them with none\n", s, n, n - k; exit s < 1000 }' \
    "$TMP/given" 2>/dev/null || [ ${#names[@]} -lt 20 ] || { echo "faults: the library gave next to no fault" >&2; exit 2; }
exit $rc

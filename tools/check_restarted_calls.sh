#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/check_restarted_calls.sh — the library makes no raw call that a
#  signal can interrupt (AGORA-1555).
#
#  read, write and waitpid (stdlib/core/posix.nu) fail with EINTR when a
#  signal comes while they sleep, and open does on NFS and FUSE; code that
#  forgets it takes that for the end of the input or a broken file. The
#  library calls nurl_fd_read, nurl_fd_write, nurl_waitpid and nurl_fd_open,
#  which make the call again; in the C runtime each such call goes through
#  NURL__AGAIN, or says on its line why none can come: `/* raw: … */`.
#
#  Usage: check_restarted_calls.sh [ROOT]     (ROOT: another tree, for its test)
#  Exit:  0 clean · 1 a raw call · 2 the search itself failed
# ============================================================
set -uo pipefail
cd "${1:-$(dirname "${BASH_SOURCE[0]}")/..}" || exit 2
# grep: 1 is "no match", anything above is an error, and an error is no answer.
search() { local out rc; out=$(grep "$@"); rc=$?; [ $rc -le 1 ] || { echo "check_restarted_calls: grep failed" >&2; exit 2; }; printf '%s' "$out"; }
nu=$(search -rnE '\( (read|write|waitpid|open) ' --include=*.nu stdlib) || exit 2
c=$(search -nE '(^|[^A-Za-z0-9_>."])(open|openat|p?readv?|p?writev?|fsync|fdatasync|f?truncate|flock|waitpid)\(' \
    stdlib/runtime_core.c stdlib/runtime_ffi.c) || exit 2
# (comments, and the definitions of the names Windows and the bare target lack)
nu=$(printf '%s\n' "$nu" | sed -E '/^[^:]+:[0-9]+: *\/\//d')
c=$(printf '%s\n' "$c" | sed -E '/^[^:]+:[0-9]+: *(\*|\/\/|\/\*)/d; /^[^:]+:[0-9]+:int +[a-z]+\([a-z]/d; /NURL__AGAIN\(/d; /\/\* raw: /d; /read\(\)==0/d')
if [ -n "$nu$c" ]; then
    echo "check_restarted_calls: a call that a signal can interrupt, made raw:"
    printf '%s\n' "$nu" "$c" | sed '/^$/d; s/^/    /'
    echo "  use nurl_fd_read, nurl_fd_write, nurl_waitpid, nurl_fd_open (NURL__AGAIN in C)"
    exit 1
fi
echo "check_restarted_calls: OK"

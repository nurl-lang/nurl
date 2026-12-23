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
#  which make the call again; in the C runtime the calls on files go through
#  NURL__AGAIN.
#
#  Exit 0 clean · 1 a raw call
# ============================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
bad=$(grep -rnE '\( (read|write|waitpid|open) ' --include=*.nu stdlib | grep -vE '^[^:]+:[0-9]+: *//' || true)
c=$(grep -nE '= *(open|p?read|p?write|fsync|fdatasync|f?truncate|flock)\((path|fd|f|fileno)' stdlib/runtime_core.c |
    grep -vE 'NURL__AGAIN|O_RDONLY\);|read\(fd, (line|buf)' || true)
if [ -n "$bad$c" ]; then
    echo "check_restarted_calls: a call that a signal can interrupt, made raw:"
    printf '%s\n' "$bad" "$c" | grep . | sed 's/^/    /'
    echo "  use nurl_fd_read, nurl_fd_write, nurl_waitpid, nurl_fd_open (NURL__AGAIN in C)"
    exit 1
fi
echo "check_restarted_calls: OK"

#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/check_builtins_doc.sh — assert that the documentation
#  module stdlib/core/builtins.nu stays in sync with the runtime
#  preamble the compiler emits into every program.
#
#  stdlib/core/builtins.nu exists so the pre-registered C-runtime
#  surface (nurl_str_float, nurl_println, …) is DISCOVERABLE —
#  nurldoc renders it, nurl_api indexes it, nurl_grep sees it. It is
#  hand-written (the doc prose is the point), so it can drift from
#  the authoritative list: the `__emit_rt_decl syms `declare …``
#  (and `__emit_rt_decl_as`) lines inside emit_header in compiler/nurlc.nu. This gate fails
#  when the two disagree.
#
#  Direction 1: every preamble symbol must be documented in
#  builtins.nu, unless listed in SKIP below (compiler/IR machinery a
#  user never calls, or shapes NURL FFI cannot spell).
#  Direction 2: every FFI name in builtins.nu must exist in the
#  preamble — no stale entries after a runtime removal.
# ============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# Deliberately undocumented preamble symbols:
#   llvm.dbg.declare       — LLVM debug-info intrinsic, not callable
#   llvm.trunc.f32/f64     — LLVM intrinsic behind the float-to-integer
#                            range guard the compiler emits for '# i x'
#   nurl_init              — argv stash called by the generated main()
#   nurl_journal_*         — panic-unwind allocation journal (compiler-emitted)
#   nurl_jframe_drop / nurl_jframe_clo_drop / nurl_jdrop_cloenv — the
#                            journal's thunks for a function's frame tables
#                            and a closure temporary (compiler-emitted)
#   nurl_ret_owned_*       — compiler-private thread-local return proof
#   nurl_closure_own       — compiler-private closure-env ownership select
#   nurl_closure_slice_drop — compiler-emitted drop of a closure slice's envs
#   nurl_closure_adopt / nurl_closure_adopt_in / nurl_closure_own_copy — compiler-emitted: a closure
#                            stored into a field or a slice takes over
#                            what its env only viewed (MEMORY.md §7.5)
#   nurl_closure_handover  — compiler-emitted: a closure temporary written
#                            as a spawn's argument is handed to the spawn,
#                            which adopts it in place (MEMORY.md §7.4)
#   nurl_vec_drop          — compiler-emitted container destructor hook
#   nurl_cc_visit          — called by compiler-generated cycle-collector
#                            trace functions (__nurl_trace_<T>)
#   nurl_closure_cc_trace  — the trace slot of a closure env descriptor
#   nurl_sendck_begin / _visit / _end, nurl_closure_send_check — called by
#                            the code `( mem_send_check [T] x what )`
#                            expands to (__nurl_sendck_<T>, a closure env's
#                            sendck slot; MEMORY.md §6.5)
#   nurl_panic_index_u     — compiler-emitted: a slice index of an unsigned
#                            type checked past the length (AGORA-1189);
#                            the library calls nurl_panic_index
#   printf                 — variadic libc; documented C everywhere
#   strtod                 — i8** out-param; use float.nu's checked parsers
SKIP='^(llvm\.dbg\.declare|llvm\.trunc\.f32|llvm\.trunc\.f64|nurl_init|nurl_journal_push|nurl_journal_push_drop|nurl_journal_push_drop2|nurl_journal_forget|nurl_journal_forget_slot|nurl_journal_disown|nurl_jframe_drop|nurl_jframe_clo_drop|nurl_jdrop_cloenv|nurl_ret_owned_get|nurl_ret_owned_set|nurl_ret_hown_get|nurl_ret_hown_set|nurl_vec_slot_clear_if|nurl_closure_own|nurl_closure_adopt|nurl_closure_adopt_in|nurl_closure_own_copy|nurl_closure_handover|nurl_closure_slice_drop|nurl_vec_drop|nurl_cc_visit|nurl_closure_cc_trace|nurl_closure_send_check|nurl_sendck_begin|nurl_sendck_visit|nurl_sendck_end|nurl_vec_clone|nurl_panic_index_u|printf|strtod)$'

# `__emit_rt_decl_as` is the same registration for a builtin the module
# defines inline (nurl_free): the `declare` it is given is its contract.
preamble="$(grep -oE '__emit_rt_decl(_as)? syms `declare [^`]+' compiler/nurlc.nu \
  | grep -oE '@[A-Za-z0-9_.]+' | sed 's/^@//' | sort -u)"

documented="$(grep -oE '^& `c` @ [A-Za-z0-9_]+' stdlib/core/builtins.nu \
  | awk '{ print $4 }' | sort -u)"

missing="$(comm -23 <(echo "$preamble" | grep -Ev "$SKIP") <(echo "$documented"))"
stale="$(comm -13 <(echo "$preamble") <(echo "$documented"))"

status=0
if [ -n "$missing" ]; then
    echo "ERROR: preamble builtins missing from stdlib/core/builtins.nu:" >&2
    echo "$missing" | sed 's/^/  /' >&2
    echo "Document them there (or add to SKIP in $0 with a reason)." >&2
    status=1
fi
if [ -n "$stale" ]; then
    echo "ERROR: stdlib/core/builtins.nu documents symbols the compiler preamble no longer declares:" >&2
    echo "$stale" | sed 's/^/  /' >&2
    echo "Remove them from builtins.nu." >&2
    status=1
fi

if [ "$status" -eq 0 ]; then
    n="$(echo "$documented" | wc -l)"
    echo "OK: stdlib/core/builtins.nu documents all $n non-skipped preamble builtins."
fi
exit "$status"

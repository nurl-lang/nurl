/*
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * unikernel/tests/core_stubs.h — what runtime_bare.c takes from
 * runtime_core.c and a gate that links it alone never uses: nothing in one
 * recovers, panics or carries a context-local value. The gate has included
 * its own libc before this, nolibc's or the host's.
 */

/* The scheduler also exchanges each coroutine's recover chain and panic
 * journal (runtime_core.c's thread-locals) around every switch. Nothing
 * here recovers or panics, so there is no state to exchange. */
void nurl__rctx_swap(void *ctx);
void nurl__rctx_swap(void *ctx) { (void)ctx; }
void nurl__rctx_release(void *ctx);
void nurl__rctx_release(void *ctx) { (void)ctx; }
/* …and the size of what the stub swap exchanges: nothing, so any slot
 * fits (runtime_bare.c checks its slot against it at the first coroutine). */
const unsigned long nurl__rctx_bytes = 0;

/* A block of context-local values (stdlib/runtime_context.c) comes from
 * runtime_core.c's allocator, and what a panic would leave of one from its
 * journal. No coroutine here carries any, and nothing panics. */
void *nurl_zalloc(long long bytes);
void *nurl_zalloc(long long bytes) { return calloc(1, (unsigned long)bytes); }
void *nurl_realloc(void *ptr, long long bytes);
void *nurl_realloc(void *ptr, long long bytes) { return realloc(ptr, (unsigned long)bytes); }
void  nurl_free(void *ptr);
void  nurl_free(void *ptr) { free(ptr); }
void  nurl_journal_push_drop2(void *slot, void *flag, void (*drop)(void *));
void  nurl_journal_push_drop2(void *slot, void *flag, void (*drop)(void *)) { (void)slot; (void)flag; (void)drop; }
void  nurl_journal_forget_slot(void *slot);
void  nurl_journal_forget_slot(void *slot) { (void)slot; }
/* …and no coroutine leaves refcount cycles. */
void nurl_cc_context_end(void);
void nurl_cc_context_end(void) {}

/* Code for the program's end (stdlib/runtime_end.c) runs under a recover and
 * tells of a panic on standard error. None is registered here. */
void (*nurl__at_end)(void);
void nurl_eprint(const char *s);
void nurl_eprint(const char *s) { (void)s; }
void nurl_eprintln(const char *s);
void nurl_eprintln(const char *s) { (void)s; }
long long nurl_recover(void *fn, void *env);
long long nurl_recover(void *fn, void *env) { (void)fn; (void)env; return 0; }
const char *nurl_panic_last_msg(void);
const char *nurl_panic_last_msg(void) { return ""; }

// A raw string parameter that a function frees on some paths only — a
// count that may not reach zero — is not registered with the panic journal
// at the function's entry (AGORA-1087). Registered there, the entry
// outlived the call on the path that did not free it, and the next panic's
// drain freed the caller's live string: `keep` below printed freed memory
// (heap-use-after-free under ASan). `eat`, which frees on every path, keeps
// its registration: a panic before its free still reclaims the string.
// `release_if` keeps what it does not free (`g_kept`), as a count's owner
// keeps its block, and `main` releases it: the callee is handed a copy of
// `step`'s borrowed string, which it owns from there (`__nurl_sinkstr`).
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: ~ i g_kept 0

unsafe @ release_if s p i last → v {
    ? > last 0 { ( nurl_free p ) } { = g_kept # i p }
}

@ step s p → v {
    ( release_if p 0 )
    ( panic `after a release that kept the string` )
}

unsafe @ eat s p → v {
    ( panic `before the free` )
    ( nurl_free p )
}

unsafe @ main → i {
    // (The string is held as an address, the way a counted block's owner
    // holds its block, and handed over by a cast: `# s impl`.)
    : i addr # i ( nurl_strdup `still mine after the panic` )
    : !v PanicInfo r ( recover \ → v { ( step # s addr ) } )
    ( nurl_println # s addr )
    ( nurl_free # s addr )
    ( nurl_free # s g_kept )
    : !v PanicInfo r2 ( recover \ → v { ( eat ( nurl_strdup `reclaimed by the drain` ) ) } )
    ( nurl_println `done` )
    ^ 0
}

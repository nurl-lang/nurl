// `( eat x ( put x 1 ) )`, `eat` taking its first argument over: `put`, a later argument, gives `x` a new value.
// Closed: `eat` was given the value `put` released. The call reads `x` when it runs, as the checker does: the new
// value. AGORA-1924. ASan: use after free.
// map: §7.6 | A2 | runs-clean | - | a binding named as an argument is read when the call runs
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ eat sink String a i m → i { ^ + ( string_len a ) m }

@ put inout String a i m → i { = a ( st m ) ^ m }

@ main → i {
    : ~ String x ( st 1 )
    ( nurl_println_int ( eat x ( put x 5 ) ) )
    ^ 0
}

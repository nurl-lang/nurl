// slice_a_later_argument_binds_read_past_its_end_under_recover_runs_clean: AGORA-1932 — what a later argument may do was asked of its text by the types of the names in it, and a name it binds itself had none yet: `( eat x { : [i y w  . y 9 } )` was taken for one that cannot panic, x was read before it, and a panic left x's value to nobody. A payload read by its number, which may not be there, was not asked about at all.
// map: §7.6 | A2 | runs-clean | - | AGORA-1932: a later argument that panics in a read of a slice it binds, or of an option's payload
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: P { String s i k }

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ eat sink String a i m → i { ^ + ( string_len a ) m }

@ take sink String a P m → i { ^ + ( string_len a ) . m k }

@ bound i n → i {
    : [i w [i | 1 2 3]
    : ~ String x ( st 1 )
    ^ ( eat x { : [i y w . y n } )
}

@ payload ? P o → i {
    : ~ String x ( st 1 )
    ^ ( take x . o 1 )
}

@ main → i {
    ( nurl_println_int ( bound 1 ) )
    ( recover \ → v { ( nurl_println_int ( bound 9 ) ) } )
    ( nurl_println_int ( payload @ ?P { T @ P { ( st 2 ) 4 } } ) )
    ( recover \ → v { : ?P o @ ?P { F } ( nurl_println_int ( payload o ) ) } )
    ^ 0
}

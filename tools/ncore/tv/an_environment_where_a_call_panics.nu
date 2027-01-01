// an_environment_where_a_call_panics: a closure's environment that is a call's for an argument, and a name's,
// each over a call that may panic under `recover` (AGORA-2251, selftest.sh).
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ risky i k → i { ? == k 2 { ( nurl_panic `boom` ) } {} ^ + k 1 }

@ plain i k → i { ^ ( risky k ) }

@ text → String { ^ ( string_from ( nurl_str_cat `abc` `def` ) ) }

@ mk i k → ( @ i ) { : String t ( text ) ^ \ → i { ^ ( risky + k ( string_len t ) ) } }

@ call1 ( @ i ) f → i { ^ ( f ) }

@ fresh_arg i k → i { ^ ( call1 ( mk k ) ) }

@ held i k → i { : ( @ i ) g ( mk k ) ^ + 1 ( call1 g ) }

// (…and a copy that may panic, for what is asked of one that is told not to run)
: Tok { String tag }

@ Tok_clone Tok t → Tok {
    ? == ( string_len . t tag ) 99 { ( panic `boom` ) } {}
    ^ @ Tok { ( string_clone . t tag ) }
}

@ keeps ( Vec Tok ) v → ( @ i ) { ^ \ → i { ^ ( vec_len [Tok] v ) } }

@ main → i {
    : ~ i got 0
    : ~ i q 0
    ~ < q 3 {
        : !v PanicInfo r1 ( recover \ → v { = got + got ( fresh_arg -4 ) } )
        : !v PanicInfo r2 ( recover \ → v { = got + got ( held -4 ) } )
        = q + q 1
    }
    : ( Vec Tok ) a ( vec_new [Tok] )
    ( vec_push [Tok] a @ Tok { ( text ) } )
    : ( @ i ) kept ( keeps a )
    ( nurl_println_int + got + ( kept ) ( vec_len [Tok] a ) )
    ^ 0
}

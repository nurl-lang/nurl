// field_taken_out_of_a_value_with_a_release_hook_runs_clean: a field whose type has a `T_drop` hook, or a payload, taken out of a value, or kept out of an `inout` parameter
// The hook ran again on what was left where the field had been: zeros
// map: §7.6 | A2 | runs-clean | - | AGORA-2274: a field taken out is no value any more, and no hook runs on it
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

// Each value has a bit of its own: one release too many cannot make up for one too few. A
// value of zeros, which nobody made, has none.
: ~ i g_next 1
: ~ i g_gone 0
: ~ i g_twice 0
: ~ i g_bad 0
: ~ i g_sum 0

@ born → i { : i b g_next = g_next * g_next 2 ^ b }

@ over i b → v { ? | == b 0 != 0 & g_gone b { = g_twice + g_twice 1 } {} = g_gone | g_gone b }

@ keep i x → v { = g_sum + g_sum x }

@ settle s name → v {
    ? | != g_twice 0 != g_gone - g_next 1 { ( nurl_eprintln ( nurl_str_cat `released twice, or never: ` name ) ) = g_bad 1 } {}
    = g_next 1
    = g_gone 0
    = g_twice 0
}

: K { String tag i n i bit }

@ K_drop sink K k → v { ( over . k bit ) ( string_free . k tag ) }

@ K_clone K k → K { ^ @ K { ( string_from `a copy that is long enough` ) . k n ( born ) } }

@ mk i n → K { ^ @ K { ( string_from `a text that is long enough` ) n ( born ) } }

: J { K k i z }
: KK { K a K b }

@ f1 sink J a → K { ^ . a k }

@ f2 sink J a → K { ^ . a k }

@ kk → K { ^ ( mk 8 ) }

@ f3 inout K p → KK { ^ @ KK { ( kk ) p } }

@ f4 inout K p → KK { ^ @ KK { p ( mk 8 ) } }
// a1
@ c1 i k → v { { : K y ( f1 @ J { ( mk 3 ) 4 } ) { : i vv . y n ( keep vv ) } { : i vv ( string_len . y tag ) ( keep vv ) } } }
// a1n
@ c2 i k → v { { : J j @ J { ( mk 3 ) 4 } : K y ( f2 j ) { : i vv . y n ( keep vv ) } { : i vv ( string_len . y tag ) ( keep vv ) } } }
// i14
@ c3 i k → v { { : ~ K l ( mk 2 ) { : KK y ( f3 l ) { : i vv . . y b n ( keep vv ) } } { : i vv ( string_len . l tag ) ( keep vv ) } } }
// i14b
@ c4 i k → v { { : ~ K l ( mk 2 ) { : KK y ( f4 l ) { : i vv . . y a n ( keep vv ) } } { : i vv ( string_len . l tag ) ( keep vv ) } } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `a1` )
        ( c2 k ) ( settle `a1n` )
        ( c3 k ) ( settle `i14` )
        ( c4 k ) ( settle `i14b` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}

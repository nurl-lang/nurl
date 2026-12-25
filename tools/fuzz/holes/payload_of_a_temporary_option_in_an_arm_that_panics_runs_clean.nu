// payload_of_a_temporary_option_in_an_arm_that_panics_runs_clean: `?? (
// vec_pop v ) { T a → … }`, `a` an enum or a struct whose drop the compiler makes and
// that has no copy. The arm owns it, also where it panics.
// map: §7.6, §7.10 | A2 | runs-clean | - | a panic in the arm lost the value, in v0.105.0 too (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

: | G { Full H Bare i }

: R { H h i k }

@ mkg i n → G { ^ @ G { Full ( mk n ) } }

@ seeg G x → i { ^ ?? x { Full h → ( see h ) Bare n → n } }

@ out_of_a_vec → i {
    : ( Vec G ) v ( vec_new [G] )
    ( vec_push [G] v ( mkg 1 ) )
    ?? ( vec_pop [G] v ) {
        T a → {
            ? == ( seeg a ) 1 { ( nurl_panic `stop` ) } {}
            ^ ( seeg a )
        }
        F → { ^ 0 }
    }
}

@ under_another_name → i {
    : ( Vec R ) v ( vec_new [R] )
    ( vec_push [R] v @ R { ( mk 2 ) 0 } )
    ?? ( vec_pop [R] v ) {
        T a → {
            : ~ R z a
            = z @ R { ( mk 3 ) 0 }
            ? == ( see . z h ) 3 { ( nurl_panic `stop` ) } {}
            ^ ( see . z h )
        }
        F → { ^ 0 }
    }
}

@ stops ( @ i ) f → b { ^ ?? ( recover \ → v { : i r ( f ) } ) { T u → F F e → T } }

@ main → i {
    ( check ( stops \ → i { ^ ( out_of_a_vec ) } ) `the first panics` )
    ( check ( stops \ → i { ^ ( under_another_name ) } ) `the second panics` )
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}

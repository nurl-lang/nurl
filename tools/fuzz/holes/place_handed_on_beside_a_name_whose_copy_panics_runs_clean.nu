// place_handed_on_beside_a_name_whose_copy_panics_runs_clean: an `inout` name, a field of one and a loop's element are handed to a `sink` beside a capture whose `_clone` panics at its k-th call, under `recover`, for every k: what the place has until the call runs is the place's alone, and released once; what went is the call's.
// Guard for AGORA-2255: the value was in the panic journal as the call's while its place had it still, and a panic in between released it twice.
// main 643e1ab11: accepted, and runs clean; a first form of the mend of AGORA-2255 read freed memory here.
// map: §7.5 | B | runs-clean | - | AGORA-2255 guard: a place that is emptied as the call runs owns its value until then
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_left 0
: ~ i g_live 0

: Tok { String tag i id }

@ Tok_drop sink Tok t → v { = g_live - g_live 1 }

@ Tok_clone Tok t → Tok {
    = g_left - g_left 1
    ? == g_left 0 { ( panic `clone panics` ) } {}
    = g_live + g_live 1
    ^ @ Tok { ( string_from `a tag long enough for the heap` ) . t id }
}

@ toks i n → ( Vec Tok ) {
    : ( Vec Tok ) v ( vec_new [Tok] )
    : ~ i q 0
    ~ < q n {
        = g_live + g_live 1
        ( vec_push [Tok] v @ Tok { ( string_from `a tag long enough for the heap` ) q } )
        = q + q 1
    }
    ^ v
}

: Held { ( Vec Tok ) x ? ( Vec Tok ) o i n }

@ held → Held { ^ @ Held { ( toks 2 ) @ ?( Vec Tok ) { T ( toks 1 ) } 1 } }

@ num i k → i { ^ k }

@ eat sink ( Vec Tok ) x i k sink ( Vec Tok ) y i m → i { ^ + + k m + ( vec_len [Tok] x ) ( vec_len [Tok] y ) }

@ eat2 sink ( Vec Tok ) x sink ( Vec Tok ) y → i { ^ + ( vec_len [Tok] x ) ( vec_len [Tok] y ) }

@ eato sink ? ( Vec Tok ) x sink ( Vec Tok ) y → i { ^ + ?? x { T v → ( vec_len [Tok] v ) F → 0 } ( vec_len [Tok] y ) }

@ keeps ( Vec Tok ) x ( Vec Tok ) y → i {
    : Held h @ Held { x @ ?( Vec Tok ) { T y } 2 }
    ^ ( vec_len [Tok] . h x )
}

@ an_inout sink ( Vec Tok ) b → ( @ i inout ( Vec Tok ) ) { ^ \ inout ( Vec Tok ) a → i { : i n ( eat a ( num 2 ) b ( num 3 ) ) = a ( toks 1 ) ^ n } }

@ an_inout_near sink ( Vec Tok ) b → ( @ i inout ( Vec Tok ) ) { ^ \ inout ( Vec Tok ) a → i { : i n ( eat2 a b ) = a ( toks 1 ) ^ n } }

@ an_inout_last sink ( Vec Tok ) b → ( @ i inout ( Vec Tok ) ) { ^ \ inout ( Vec Tok ) a → i { : i n ( eat2 b a ) = a ( toks 1 ) ^ n } }

@ an_inout_kept sink ( Vec Tok ) b → ( @ i inout ( Vec Tok ) ) { ^ \ inout ( Vec Tok ) a → i { : i n ( keeps a b ) ^ n } }

@ a_field sink ( Vec Tok ) b → ( @ i inout Held ) { ^ \ inout Held h → i { : i n ( eat2 . h x b ) = . h x ( toks 1 ) ^ n } }

@ an_option_field sink ( Vec Tok ) b → ( @ i inout Held ) { ^ \ inout Held h → i { : i n ( eato . h o b ) = . h o @ ?( Vec Tok ) { F } ^ n } }

@ a_local sink ( Vec Tok ) b → ( @ i inout ( Vec Tok ) ) { ^ \ inout ( Vec Tok ) a → i { : ( Vec Tok ) m ( toks 2 ) : i n ( eat m ( num 1 ) b ( num 2 ) ) ^ + n ( vec_len [Tok] a ) } }

@ elements sink ( Vec Tok ) b → ( @ i inout ( Vec Tok ) ) {
    ^ \ inout ( Vec Tok ) a → i {
        : ( Vec ( Vec Tok ) ) vs ( vec_new [( Vec Tok )] )
        ( vec_push [( Vec Tok )] vs ( toks 1 ) )
        ( vec_push [( Vec Tok )] vs ( toks 2 ) )
        : i n ( vec_len [Tok] a )
        ~ x vs { ^ + n ( eat2 x b ) }
        ^ n
    }
}

@ bad s what → v { ( nurl_eprintln ( string_data ( string_concat ( string_from `probe check failed: lost or released twice: ` ) ( string_from what ) ) ) ) }

// Each is made anew and run twice, with the copy panicking at call k: k = 1, 2, … 9 (past the last: no panic).
@ sweep s what ( @ ( @ i inout ( Vec Tok ) ) ) make → v {
    : i base g_live
    : ~ i k 0
    ~ < k 10 {
        : ~ ( Vec Tok ) a ( toks 2 )
        : ( @ i inout ( Vec Tok ) ) f ( make )
        : ~ i q 0
        ~ < q 2 {
            : !v PanicInfo r ( recover \ → v { = g_left k : i _n ( f a ) = g_left 0 } )
            = g_left 0
            : ~ i sum 0
            ~ t a { = sum + sum ( string_len . t tag ) }
            ? != sum * 30 ( vec_len [Tok] a ) { ( bad what ) } {}
            = q + q 1
        }
        = k + k 1
    }
    ? != g_live base { ( bad what ) = g_live base } {}
    ( nurl_println what )
}

@ sweep_held s what ( @ ( @ i inout Held ) ) make → v {
    : i base g_live
    : ~ i k 0
    ~ < k 10 {
        : ~ Held a ( held )
        : ( @ i inout Held ) f ( make )
        : ~ i q 0
        ~ < q 2 {
            : !v PanicInfo r ( recover \ → v { = g_left k : i _n ( f a ) = g_left 0 } )
            = g_left 0
            : ~ i sum 0
            ~ t . a x { = sum + sum ( string_len . t tag ) }
            ? != sum * 30 ( vec_len [Tok] . a x ) { ( bad what ) } {}
            = q + q 1
        }
        = k + k 1
    }
    ? != g_live base { ( bad what ) = g_live base } {}
    ( nurl_println what )
}

@ main → i {
    ( sweep `inout` \ → ( @ i inout ( Vec Tok ) ) { ^ ( an_inout ( toks 3 ) ) } )
    ( sweep `inout near` \ → ( @ i inout ( Vec Tok ) ) { ^ ( an_inout_near ( toks 3 ) ) } )
    ( sweep `inout last` \ → ( @ i inout ( Vec Tok ) ) { ^ ( an_inout_last ( toks 3 ) ) } )
    ( sweep `inout kept` \ → ( @ i inout ( Vec Tok ) ) { ^ ( an_inout_kept ( toks 3 ) ) } )
    ( sweep `local` \ → ( @ i inout ( Vec Tok ) ) { ^ ( a_local ( toks 3 ) ) } )
    ( sweep `elements` \ → ( @ i inout ( Vec Tok ) ) { ^ ( elements ( toks 3 ) ) } )
    ( sweep_held `field` \ → ( @ i inout Held ) { ^ ( a_field ( toks 3 ) ) } )
    ( sweep_held `option field` \ → ( @ i inout Held ) { ^ ( an_option_field ( toks 3 ) ) } )
    ^ 0
}

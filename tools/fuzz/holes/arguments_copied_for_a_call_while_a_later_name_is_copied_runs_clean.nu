// arguments_copied_for_a_call_while_a_later_name_is_copied_runs_clean: a closure gives a call copies of what it captures; each capture's own `_clone` panics at its k-th call, under `recover`, for every k: what the call has of its other arguments, a copy, a value made for it or one moved to it, is let go.
// Guard for AGORA-2255: a name among a call's arguments is read as the call runs, and that it may panic then was not asked: the arguments made before it were nobody's.
// main 0ccc2cac4: accepted, and copies are lost in six of the shapes.
// map: §7.5 | B | runs-clean | - | AGORA-2255 guard: an argument is the call's while a later name's copy is made
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`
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
    ~ < q n { = g_live + g_live 1 ( vec_push [Tok] v @ Tok { ( string_from `a tag long enough for the heap` ) q } ) = q + q 1 }
    ^ v
}

: Pr { ( Vec Tok ) x ( Vec Tok ) y }

@ eat2 ( Vec Tok ) x ( Vec Tok ) y → i { ?? ( thread_spawn \ → v { : i _n + ( vec_len [Tok] x ) ( vec_len [Tok] y ) } ) { T t → { ^ ( thread_join t ) } F _ → { ^ 3 } } }

@ eat3 ( Vec Tok ) x i k ( Vec Tok ) y ( Vec Tok ) z → i { ?? ( thread_spawn \ → v { : i _n + ( vec_len [Tok] z ) + ( vec_len [Tok] x ) ( vec_len [Tok] y ) } ) { T t → { ^ ( thread_join t ) } F _ → { ^ 3 } } }

@ num i k → i { ^ k }

@ sweep s what ( @ i ) f → v {
    : i base g_live
    : ~ i k 1
    : ~ b done F
    ~ ! done {
        : ~ i got -1
        : !v PanicInfo r ( recover \ → v { = g_left k = got ( f ) = g_left 0 } )
        = g_left 0
        ? >= got 0 { = done T } { = k + k 1 }
        ? != g_live base { ( nurl_eprintln ( string_data ( string_concat ( string_from `probe check failed: lost or released twice: ` ) ( string_from what ) ) ) ) ^ } {}
        ? > k 60 { ( nurl_eprintln `probe check failed: no run finishes` ) ^ } {}
    }
    = g_left 0
    ( nurl_print what ) ( nurl_print ` ` ) ( nurl_println_int k )
}

@ main → i {
    : ( Vec Tok ) a ( toks 2 )
    : ( Vec Tok ) c ( toks 3 )
    ( sweep `two names` \ → i { ^ ( eat2 ( mem_dup a ) ( mem_dup c ) ) } )
    ( sweep `made` \ → i { : ( Vec Tok ) m ( toks 1 ) ^ ( eat2 m ( mem_dup c ) ) } )
    ( sweep `literal` \ → i { : Pr p @ Pr { ( mem_dup a ) ( mem_dup c ) } ^ + ( vec_len [Tok] . p x ) ( vec_len [Tok] . p y ) } )
    ( sweep `two` \ → i { ^ ( eat2 a c ) } )
    ( sweep `late` \ → i { ^ ( eat3 a ( num 2 ) ( toks 2 ) c ) } )
    ( sweep `late moved` \ → i { : ( Vec Tok ) m ( toks 1 ) ^ ( eat3 a ( num 2 ) m c ) } )
    ( sweep `moved first` \ → i { : ( Vec Tok ) m ( toks 1 ) ^ ( eat3 m ( num 2 ) a c ) } )
    ( sweep `made first` \ → i { ^ ( eat3 ( toks 1 ) 2 a c ) } )
    ( sweep `literal` \ → i { : Pr p @ Pr { a c } ^ + ( vec_len [Tok] . p x ) ( vec_len [Tok] . p y ) } )
    ( sweep `by name` \ → i { ^ ( eat3 x : a k : 2 y : ( toks 1 ) z : c ) } )
    ? != g_live 5 { ( nurl_eprintln `probe check failed: at the end` ) } {}
    ^ 0
}

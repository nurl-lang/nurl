// option_of_a_slice_or_an_option_of_library_handles_drops_them_runs_clean: a `?( Rc i )`, a `??( Rc String )`, a `![( Deque i ) i` and a struct's `??( Deque String )`, dropped where nothing else in the program drops that Rc or Deque; and the same shapes over values that are there
// Closed (AGORA-1379): the handle's own drop is instantiated from every drop that calls it (__libh_walk through an option, a result and a slice).
// main 3986f4e: nurlc accepted the program and clang refused the module: use of undefined value '@__nurl_fn.Rc_drop__i64' (Rc_drop__String, Deque_drop__i64, Deque_drop__String).
// map: §7.6 | A1 | runs-clean | - | AGORA-1379: an option of a library handle is dropped by a function the module defines
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/deque.nu`
$ `stdlib/std/rc.nu`

: W { ?? ( Rc f ) a i n }

@ probe b c → ?( Rc f ) {
    ? ! c { ^ @ ?( Rc f ) { F } } {}
    : r \ @ ?f { T 3.0 }
    ^ @ ?( Rc f ) { T ( rc_new [f] r ) }
}

@ nested b c → ?? ( Rc f ) { ^ @ ?? ( Rc f ) { T ( probe c ) } }

@ slices b c → ![( Rc f ) i {
    ? ! c { ^ @ ![( Rc f ) i { F 4 } } {}
    ^ @ ![( Rc f ) i { T [( Rc f ) | ( rc_new [f] 1.0 ) ( rc_new [f] 2.0 )] }
}
@ deques b c → ?[( Deque ( Vec String ) ) {
    ? ! c { ^ @ ?[( Deque ( Vec String ) ) { F } } {}
    : ( Vec String ) sv ( vec_new [String] )
    ( vec_push [String] sv ( string_from `a string long enough for the heap` ) )
    : ( Deque ( Vec String ) ) d ( deque_new [( Vec String )] )
    ( deque_push_back [( Vec String )] d sv )
    ^ @ ?[( Deque ( Vec String ) ) { T [( Deque ( Vec String ) ) | d] }
}

: V { ?? ( Deque String ) a i n }
@ none_rc b c → ?( Rc i ) {
    : r \ @ ?i { T 3 }
    ^ @ ?( Rc i ) { F }
}
@ none_nested b c → ?? ( Rc String ) { ^ @ ?? ( Rc String ) { F } }
@ none_slice b c → ![( Deque i ) i { ^ @ ![( Deque i ) i { F 3 } }

@ main → i {
    ( none_rc T )
    ( none_nested T )
    ( none_slice T )
    : V v @ V { @ ?? ( Deque String ) { F } 3 }
    ( nurl_println_int . v n )
    : ~ i k 0
    ~ < k 2 {
        : b c == k 1
        ( probe c )
        ( nested c )
        ( slices c )
        ( deques c )
        : ~ W w @ W { ( nested c ) k }
        = . w a ( nested ! c )
        ( nurl_println_int . w n )
        = k + k 1
    }
    ^ 0
}

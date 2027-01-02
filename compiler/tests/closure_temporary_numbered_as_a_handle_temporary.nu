// closure_temporary_numbered_as_a_handle_temporary.nu - what a call is handed and releases is kept in
// a slot of the function for as long as the call runs, and for a handle a flag beside the slot says
// whether the call took it over. A closure has no such flag. The slots of two functions may have
// one number, as here: what was known of the first one's flag was taken for the second one's, and
// the program did not assemble. (Made by tools/fuzz/clofuzz.py --made, reduced. AGORA-2270)
$ `stdlib/std/rc.nu`
$ `stdlib/std/hashmap.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ look ( Vec i ) x → v { ? == ( vec_len [i] x ) 12345 { ( nurl_println_int 1 ) } {} }

@ coin → b { ^ > ( nurl_argc ) 0 }

% Mkr [T] { @ mkr T h i n → ( @ v ( Vec i ) ) }

: HA { ( @ v ( Vec i ) ) f i n }
: HM { ( @ ( @ v ( Vec i ) ) i ) f i n }
: HS { ( @ ( Slice i ) ( Vec i ) ) f i n }

% Mkr HA { @ mkr HA h i n → ( @ v ( Vec i ) ) { ^ . h f } }

@ with_handles_0 sink ( Rc ( @ ( Slice i ) ( Vec i ) ) ) a1 ? ( Slice i ) a2 ( @ v ( Vec i ) ) a3 → HM {
    : ( @ v ( Vec i ) ) a4 a3
    ^ @ HM { \ i p12 → ( @ v ( Vec i ) ) { ^ a4 } 1 }
}

@ with_handles → i {
    : ( Vec i ) v13 ( mk 1 )
    : ( Vec i ) v14 ( mk 2 )
    : ( Rc ( Vec i ) ) q15 ( rc_new [( Vec i )] ( mk 3 ) )
    : ( Slice i ) w1 ( slice_from_vec [i] v13 )
    : ( Slice i ) w2 ( slice_from_vec [i] ( rc_get [( Vec i )] q15 ) )
    : ( @ ( @ ( Slice i ) ( Vec i ) ) i ) n19 \ i p17 → ( @ ( Slice i ) ( Vec i ) ) { : ( Rc ( @ ( Slice i ) ( Vec i ) ) ) sq18 ( rc_new [( @ ( Slice i ) ( Vec i ) )] \ ( Vec i ) p → ( Slice i ) { ^ ( slice_from_vec [i] p ) } ) ^ ( rc_get [( @ ( Slice i ) ( Vec i ) )] sq18 ) }
    : ( @ ( Slice i ) ( Vec i ) ) s20 ( n19 9 )
    : %Mkr y21 ( dyn Mkr @ HA { ? ( coin ) { \ ( Vec i ) p → v { ( look p ) } } { \ ( Vec i ) p → v { ( look p ) } } 1 } )
    : HM mq23 ( with_handles_0 ( rc_new [( @ ( Slice i ) ( Vec i ) )] \ ( Vec i ) p16 → ( Slice i ) { ^ ( slice_from_vec [i] p16 ) } ) @ ?( Slice i ) { T ( s20 v14 ) } ? ( coin ) { ( mkr y21 2 ) } { \ ( Vec i ) p22 → v { ( look p22 ) } } )
    : ( Slice i ) l24 ( slice_from_vec [i] ( rc_get [( Vec i )] q15 ) )
    ^ ( first l24 )
}

@ with_closures_0 sink ( @ ( Slice i ) ( Vec i ) ) a1 ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) a2 HS a3 → ?( @ v ( Vec i ) ) {
    : ?( @ ( @ v ( Vec i ) ) i ) mq4 @ ?( @ ( @ v ( Vec i ) ) i ) { T \ i n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( look p ) } } }
    : ( @ ( @ v ( Vec i ) ) i ) m6 ?? mq4 { T y5 → { y5 } F → { \ i n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( look p ) } } } }
    : ( @ v ( Vec i ) ) a7 ( m6 5 )
    ^ @ ?( @ v ( Vec i ) ) { T ? ( coin ) { a7 } { a7 } }
}

@ with_closures → i {
    : ( Vec i ) v9 ( mk 1 )
    : ( Vec i ) v10 ( mk 2 )
    : ( Rc ( Vec i ) ) q11 ( rc_new [( Vec i )] ( mk 3 ) )
    : ( Slice i ) w1 ( slice_from_vec [i] v9 )
    : ( Slice i ) w2 ( slice_from_vec [i] ( rc_get [( Vec i )] q11 ) )
    : ( @ v ( Vec i ) ) a13 \ ( Vec i ) p12 → v { ( look p12 ) }
    ( a13 v9 )
    : ( @ ( @ ( Slice i ) ( Vec i ) ) i ) n24 \ i p17 → ( @ ( Slice i ) ( Vec i ) ) { : ( @ v ( @ v ( Vec i ) ) ( Vec i ) ) r22 \ ( @ v ( Vec i ) ) p18 ( Vec i ) p19 → v { : ?( @ v ( Vec i ) ) aq21 ( with_closures_0 \ ( Vec i ) p → ( Slice i ) { ^ ( slice_from_vec [i] p ) } \ ( @ v ( Vec i ) ) p20 → ( @ v ( Vec i ) ) { ^ p20 } @ HS { \ ( Vec i ) p → ( Slice i ) { ^ ( slice_from_vec [i] p ) } 1 } ) } ( r22 a13 v10 ) ^ \ ( Vec i ) p23 → ( Slice i ) { ^ ( slice_from_vec [i] p23 ) } }
    : ?( @ v ( Vec i ) ) aq25 ( with_closures_0 \ ( Vec i ) p14 → ( Slice i ) { ^ ( slice_from_vec [i] p14 ) } \ ( @ v ( Vec i ) ) p15 → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p16 → v { ( look p16 ) } } @ HS { ( n24 5 ) 1 } )
    ^ ( first w2 )
}

@ main → i {
    : i a ( with_handles )
    : i b ( with_closures )
    ( nurl_println_int a )
    ( nurl_println_int b )
    ^ 0
}

// arm_ends_beside_a_closure.nu — an arm or a block hands on a value of a type
// that holds a closure, `: C { ( @ i ) f }`: what the arm bound and did not
// hand on is released at its end, as beside any other type; a part of its own
// binding is handed on as a copy. (AGORA-1727)

$ `stdlib/core/vec.nu`

: C { ( @ i ) f }

: B { C v i n }

@ mk i n → C {
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v k ) = k + k 1 }
    ^ @ C { \ → i { ^ ( vec_len [i] v ) } }
}

@ id C a → C { ^ a }

@ call C c → i { : ( @ i ) g . c f ^ ( g ) }

@ not_the_one b c b d C a C e → C { ^ ? c { : C m ( mk 5 ) ? d a m } { e } }

@ a_part_of_its_own b c C e → C { ^ ? c { : B l @ B { ( mk 6 ) 1 } . l v } { e } }

@ through_a_call b c C e → C { ^ ? c ( id { : B l @ B { ( mk 7 ) 1 } . l v } ) e }

@ bound b c C a → i {
    : C r ? c { : C m ( mk 8 ) ? == 1 ( call a ) a m } { ( mk 9 ) }
    ^ ( call r )
}

@ of_a_match ? i o C a → C { ^ ?? o { T k → { : C m ( mk k ) ? > k 3 a m } F → a } }

@ main → i {
    : C x ( mk 1 )
    : C y ( mk 2 )
    ( nurl_println_int ( call ( not_the_one T T x y ) ) )
    ( nurl_println_int ( call ( not_the_one T F x y ) ) )
    ( nurl_println_int ( call ( not_the_one F F x y ) ) )
    ( nurl_println_int ( call ( a_part_of_its_own T y ) ) )
    ( nurl_println_int ( call ( through_a_call T y ) ) )
    ( nurl_println_int ( bound T x ) )
    ( nurl_println_int ( bound T y ) )
    ( nurl_println_int ( bound F x ) )
    ( nurl_println_int ( call ( of_a_match @ ?i { T 3 } x ) ) )
    ( nurl_println_int ( call ( of_a_match @ ?i { T 4 } x ) ) )
    ( nurl_println_int ( call ( of_a_match @ ?i { F } x ) ) )
    ^ 0
}

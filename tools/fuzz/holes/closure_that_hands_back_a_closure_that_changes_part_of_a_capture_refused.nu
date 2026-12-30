// closure_that_hands_back_a_closure_that_changes_part_of_a_capture_refused: AGORA-1989 — `g \ → ( @ v ) { ^ ( mk . c f ) }`, where what `mk` makes pushes into its argument: a use after free once `c.f` had another value; the push would go to a copy.
// map: §7.5 | A2 | rejected | - | AGORA-1989: the closure that a closure hands back owns what it captured
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ mk ( Vec i ) x → ( @ v ) { ^ \ → v { ( vec_push [i] x 9 ) } }

@ mk2 ( Vec i ) x ( Vec i ) y → ( @ v ) { ^ \ → v { ( vec_push [i] x 9 ) ( vec_push [i] y 9 ) } }

: S { ( Vec i ) f i k }

@ nw → ( Vec i ) { ^ ( vec_new [i] ) }

@ main → i { : ~ S c @ S { ( nw ) 1 } : ( @ ( @ v ) ) g \ → ( @ v ) { ^ ( mk . c f ) } : ( @ v ) r ( g ) = . c f ( nw ) ( r ) ( r ) ( nurl_println_int ( vec_len [i] . c f ) ) ^ 0 }

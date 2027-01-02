// closure_runs_on_its_capture_what_another_hands_back_of_another_refused: a closure runs on its capture what one closure hands back of another
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure runs on its capture what one closure hands back of another
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( mk 3 ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

@ reader sink Rd x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ v ( @ v ( Vec i ) ) ) u \ ( @ v ( Vec i ) ) p → v { ( p v ) }
    : ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) d \ ( @ v ( Vec i ) ) p → ( @ v ( Vec i ) ) { : ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) e \ ( @ v ( Vec i ) ) s → ( @ v ( Vec i ) ) { : ( @ v ( Vec i ) ) a p ^ a } ^ ( e \ ( Vec i ) x → v { ( look x ) } ) }
    : ( @ v ( Vec i ) ) k \ ( Vec i ) x → v { ( grow x ) }
    ( u ( d k ) )
    ^ ( first w )
}

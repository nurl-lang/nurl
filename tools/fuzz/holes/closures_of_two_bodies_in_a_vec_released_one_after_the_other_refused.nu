// closures_of_two_bodies_in_a_vec_released_one_after_the_other_refused: a Vec of closures of two bodies: the drop of what one captured ends what the drop of the other's reads
// Closures at one place were taken for alternatives, as a join's are. The elements of a container are all there.
// map: §2.14 | A2 | rejected | - | AGORA-2254: a Vec of closures of two bodies: the drop of what one captured ends what the drop of the other's reads
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

@ reader sink Rd x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    ( vec_push [( @ i )] fs ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) )
    ( vec_push [( @ i )] fs ( reader @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] r ) ) } ) )
    ^ 0
}

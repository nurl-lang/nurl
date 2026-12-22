// closure_capturing_a_loop_local_kept_by_a_break: AGORA-1440: a closure that captured the body's Vec, called after the `break`
// The capture is a borrow of a Vec released as the `break` leaves the body.
// map: §2.11 | A2 | rejected | - | AGORA-1440: a closure over a body's local kept by a `break`
$ `stdlib/core/vec.nu`

@ made i n → ( Vec i ) { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ( Vec i ) g ( made 1 )
    : ~ ( @ i ) f \ → i { ^ ( vec_len [i] g ) }
    ~ T {
        : ( Vec i ) b ( made 5 )
        = f \ → i { ^ ( vec_at [i] b 0 ) }
        break
    }
    ( nurl_println ( nurl_str_int ( f ) ) )
    ^ 0
}

// A `break` ends what the loop's body bound, as the body's own end does: a
// slice of a Vec bound there is refused after the loop, and the message
// names the `break` (AGORA-1440).
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ made i n → ( Vec i ) { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ( Vec i ) g ( made 1 )
    : ~ ( Slice i ) v ( slice_from_vec [i] g )
    ~ T {
        : ( Vec i ) b ( made 5 )
        = v ( slice_from_vec [i] b )
        break
    }
    ( nurl_println ( nurl_str_int ( slice_at [i] v 0 ) ) )
    ^ 0
}

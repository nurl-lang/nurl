// view_of_a_loop_local_kept_by_a_break: AGORA-1440: a slice of a Vec the loop's body binds, kept past the loop by a `break`
// The Vec is released as the `break` leaves the body, and the slice is read after the loop.
// map: §7.6 | A2 | rejected | - | AGORA-1440: a view of a body's local kept by a `break`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ made i n → ( Vec i ) { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ show ( Slice i ) v → v { ( nurl_println ( nurl_str_int ( slice_at [i] v 0 ) ) ) }

@ main → i {
    : ( Vec i ) g ( made 1 )
    : ~ ( Slice i ) v ( slice_from_vec [i] g )
    : ~ i n 0
    ~ < n 3 {
        : ( Vec i ) b ( made 5 )
        = v ( slice_from_vec [i] b )
        = n + n 1
        ? == n 2 { break } {}
        = v ( slice_from_vec [i] g )
    }
    ( show v )
    ^ 0
}

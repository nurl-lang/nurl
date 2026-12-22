// view_of_an_outer_body_local_across_an_inner_break: AGORA-1440 guard: a `break` ends only what its own loop's blocks bound
// Guard: the view is of the outer body's Vec, which lives on after the inner loop's `break`; one of the inner body's Vec is given a new value before the `break`.
// map: §2.5 | A2 | runs-clean | - | AGORA-1440 guard: a `break` out of the inner loop leaves the outer body's bindings alone
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ made i n → ( Vec i ) { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ show ( Slice i ) v → v { ( nurl_println ( nurl_str_int ( slice_at [i] v 0 ) ) ) }

@ main → i {
    : ( Vec i ) g ( made 1 )
    : ~ ( Slice i ) v ( slice_from_vec [i] g )
    : ~ i n 0
    ~ < n 3 {
        = n + n 1
        : ( Vec i ) b ( made n )
        = v ( slice_from_vec [i] b )
        : ~ i m 0
        ~ < m 3 {
            = m + m 1
            : ( Vec i ) d ( made + 10 m )
            : ~ ( Slice i ) w ( slice_from_vec [i] d )
            ? == m 2 { ( show w ) break } {}
            = w v
            ? == n 2 { ( show w ) continue } {}
        }
        ( show v )
        = v ( slice_from_vec [i] g )
        ? == n 2 { break } {}
    }
    ( show v )
    ^ 0
}

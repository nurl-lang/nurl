// view_of_a_slice_field_read_after_its_vec_grew: a view that a call made of a slice in a
// field is of the Vec, and ends where that may move its buffer. Never accepted.
// map: §2.4 | A2 | rejected | - | a view of a slice in a field, made by a call, read after a push to the Vec that the slice views
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Look { ( Slice i ) a i n }

@ part Look t i from i n → ( Slice i ) { ^ ( slice_window [i] . t a from n ) }

@ main → i {
    : ( Vec i ) v ( vec_zeroed [i] 4 )
    : Look t @ Look { ( slice_from_vec [i] v ) 1 }
    : ( Slice i ) x ( part t + . t n 1 1 )
    : ~ i k 0
    ~ < k 100 { ( vec_push [i] v k ) = k + k 1 }
    ( nurl_println_int ( slice_at [i] x 0 ) )
    ^ 0
}

// view_of_a_slice_field_kept_past_what_it_views: the other side of
// view_of_a_slice_field_handed_on_runs_clean: the slice in the field is of a Vec of the
// function that hands the view back. Never accepted (AGORA-2086 made the rule more
// exact).
// map: §2.8 | A2 | rejected | - | a view of a slice in a field, made by a call and handed back past the Vec that the slice views
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Look { ( Slice i ) a i n }

@ part Look t i from i n → ( Slice i ) { ^ ( slice_window [i] . t a from n ) }

@ gone i k → ( Slice i ) {
    : ( Vec i ) v ( vec_zeroed [i] 64 )
    : Look t @ Look { ( slice_from_vec [i] v ) 1 }
    ^ ( part t + k 1 2 )
}

@ main → i {
    : ( Slice i ) x ( gone 1 )
    : ( Vec i ) other ( vec_zeroed [i] 64 )
    ( vec_put [i] other 2 7 )
    ( nurl_println_int + ( slice_at [i] x 0 ) ( vec_at [i] other 2 ) )
    ^ 0
}

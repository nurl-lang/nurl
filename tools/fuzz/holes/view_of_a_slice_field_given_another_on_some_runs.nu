// view_of_a_slice_field_given_another_on_some_runs: as
// view_of_a_slice_field_kept_past_what_it_views, where the field gets the slice of the
// function's own Vec on some runs only. Never accepted.
// map: §2.8 | A2 | rejected | - | a view of a slice in a field that is given another slice, of a Vec that ends, on some runs, handed back
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Look { ( Slice i ) a i n }

@ part Look t i from i n → ( Slice i ) { ^ ( slice_window [i] . t a from n ) }

@ gone ( Vec i ) w i k → ( Slice i ) {
    : ( Vec i ) v ( vec_zeroed [i] 64 )
    : ~ Look t @ Look { ( slice_from_vec [i] w ) 1 }
    ? > k 0 { = . t a ( slice_from_vec [i] v ) } {}
    ^ ( part t + k 1 2 )
}

@ main → i {
    : ( Vec i ) w ( vec_zeroed [i] 64 )
    ( nurl_println_int ( slice_at [i] ( gone w 1 ) 0 ) )
    ^ 0
}

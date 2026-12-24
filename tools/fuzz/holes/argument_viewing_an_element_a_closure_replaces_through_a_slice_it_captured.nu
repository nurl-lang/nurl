// argument_viewing_an_element_a_closure_replaces_through_a_slice_it_captured: `( g ( string_data ( vec_at [String] xs 0 ) ) )`, `g` giving that element a new value through a slice in its capture
// On main c2d72a573 the call read the released string.
// map: §7.5 | A1 | rejected | - | AGORA-1524: an argument of a closure call lives through the call

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { ( Slice String ) s i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink ( Vec H ) a → i { ^ ( vec_len [H] a ) }

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ~ ( Vec H ) z ( vec_new [H] )
    ( vec_push [H] z @ H { ( slice_from_vec [String] xs ) 1 } )
    : ( @ i s ) g \ s t → i {
        : H h ( vec_at [H] z 0 )
        ( slice_put [String] . h s 0 ( mk 2 ) )
        : i n 1
        ^ + n ( nurl_str_len t )
    }

    ( nurl_println_int ( g ( string_data ( vec_at [String] xs 0 ) ) ) )
    ^ 0
}

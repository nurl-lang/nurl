// argument_viewing_an_element_a_closure_replaces_through_a_slice_it_took: `g` gives the element of `xs` a new value through the slice that its capture holds, and is handed a view of the old one
// The value `g` took is its own, but what that value views is not.
// map: §7.5 | A1 | rejected | - | AGORA-1524: an effect goes through the views the environment holds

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
        : i n ( eat z )
        ^ + n ( nurl_str_len t )
    }
    = z ( vec_new [H] )
    ( nurl_println_int ( g ( string_data ( vec_at [String] xs 0 ) ) ) )
    ^ 0
}

// view_read_after_a_closure_replaced_its_element_through_a_slice_it_took: `t` views an element of `xs`, and `g` gave it a new value through the slice in the value it took
// The value `g` took is its own, but what that value views is not.
// map: §7.5 | A1 | rejected | - | AGORA-1524: an effect goes through the views the environment holds

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { ( Slice String ) s i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink ( Vec H ) a → i { ^ ( vec_len [H] a ) }

@ both ( @ i ) f s t → i { : i n ( f ) ^ + n ( nurl_str_len t ) }

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ~ ( Vec H ) z ( vec_new [H] )
    ( vec_push [H] z @ H { ( slice_from_vec [String] xs ) 1 } )
    : ( @ i ) g \ → i {
        : H h ( vec_at [H] z 0 )
        ( slice_put [String] . h s 0 ( mk 2 ) )
        ^ ( eat z )
    }
    = z ( vec_new [H] )
    : s t ( string_data ( vec_at [String] xs 0 ) )
    ( nurl_println_int ( g ) )
    ( nurl_println t )
    ^ 0
}

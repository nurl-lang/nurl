// view_read_after_a_kept_closure_replaced_its_element_through_a_slice: `@ ?( @ i ) { T g }`, `g` giving an element of `xs` a new value through a slice in its capture; the option's closure runs, and a view of the old one is read
// The copy's value is its own, and what that value views is not. On main c2d72a573 the released string was read.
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
        ^ 1
    }

    : s t ( string_data ( vec_at [String] xs 0 ) )
    : ?( @ i ) o @ ?( @ i ) { T g }
    ?? o { T h → ( nurl_println_int ( h ) ) F → {} }
    ( nurl_println t )
    ^ 0
}

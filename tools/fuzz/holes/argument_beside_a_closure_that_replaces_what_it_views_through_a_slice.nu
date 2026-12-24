// argument_beside_a_closure_that_replaces_what_it_views_through_a_slice: `( both g ( string_data ( vec_at [String] xs 0 ) ) )`, `g` giving that element a new value through a slice in its capture
// On main c2d72a573 the call read the released string.
// map: §7.5 | A1 | rejected | - | AGORA-1524: what a closure argument changes through a view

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

    ( nurl_println_int ( both g ( string_data ( vec_at [String] xs 0 ) ) ) )
    ^ 0
}

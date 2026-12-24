// argument_holding_a_view_of_what_the_closure_replaces_when_it_runs: `( g @ W { ( string_data ( vec_at [String] xs 0 ) ) 1 } )`, `g` giving that element a new value
// The view is in a struct: the call was asked only for what the argument itself is a view of. On main c2d72a573 the body read the released string.
// map: §7.5 | A1 | rejected | - | AGORA-1524: an argument of a closure call, and what it holds, lives through the call

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { ( Slice String ) s i n }
: W { s t i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink ( Vec H ) a → i { ^ ( vec_len [H] a ) }

@ both ( @ i ) f W t → i { : i n ( f ) ^ + n ( nurl_str_len . t t ) }

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ~ ( Vec H ) z ( vec_new [H] )
    ( vec_push [H] z @ H { ( slice_from_vec [String] xs ) 1 } )
    : ( @ i W ) g \ W t → i {
        : H h ( vec_at [H] z 0 )
        ( slice_put [String] . h s 0 ( mk 2 ) )
        : i n 1 ^ + n ( nurl_str_len . t t )
    }

    ( nurl_println_int ( g @ W { ( string_data ( vec_at [String] xs 0 ) ) 1 } ) )
    ^ 0
}

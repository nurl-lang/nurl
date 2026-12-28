// A slice into an element of a slice, handed back by a closure whose body the
// caller does not know; then the element is given a new value (AGORA-1931).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: N { String t ( Vec N ) kids }
: R { ( Slice N ) z i n }

@ leaf i k → N { ^ @ N { ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) ( vec_new [N] ) } }

@ node i k → N { : ~ N n ( leaf k ) ( vec_push [N] . n kids ( leaf + k 1 ) ) ^ n }

@ kids N x → ( Slice N ) { ^ ( slice_from_vec [N] . x kids ) }

@ show ( Slice N ) x → v { ( nurl_print ( string_data . ( slice_at [N] x 0 ) t ) ) }

@ go ( @ ( Slice N ) ( Slice N ) ) f → v {
    : ( Vec N ) v ( vec_new [N] )
    ( vec_push [N] v ( node 1 ) )
    : ( Slice N ) a ( slice_from_vec [N] v )
    : ( Slice N ) q ( f a )
    ( slice_put [N] a 0 ( node 5 ) )
    ( show q )
}

@ main → i { ( go \ ( Slice N ) x → ( Slice N ) { ^ ( kids ( slice_at [N] x 0 ) ) } ) ^ 0 }

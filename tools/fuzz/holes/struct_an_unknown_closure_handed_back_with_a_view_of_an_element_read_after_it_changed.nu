// A struct with a slice into an element of a Vec, handed back by a closure whose
// body the caller does not know; then the element is given a new value
// (AGORA-1931).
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

@ go ( @ R ( Vec N ) ) f → v {
    : ( Vec N ) v ( vec_new [N] )
    ( vec_push [N] v ( node 1 ) )

    : R q ( f v )
    ( vec_set [N] v 0 ( node 5 ) )
    ( show . q z )
}

@ main → i { ( go \ ( Vec N ) x → R { ^ @ R { ( kids ( vec_at [N] x 0 ) ) 1 } } ) ^ 0 }

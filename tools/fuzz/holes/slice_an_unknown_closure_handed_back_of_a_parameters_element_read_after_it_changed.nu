// A slice into an element of a slice in a parameter, handed back by a closure whose
// body the caller does not know; then the element is given a new value
// (AGORA-1931).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: N { String t ( Vec N ) kids }
: K { ( Slice N ) a ( Slice N ) b }

@ leaf i k → N { ^ @ N { ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) ( vec_new [N] ) } }

@ node i k → N { : ~ N n ( leaf k ) ( vec_push [N] . n kids ( leaf + k 1 ) ) ^ n }

@ kids N x → ( Slice N ) { ^ ( slice_from_vec [N] . x kids ) }

@ kids2 ( Slice N ) x → ( Slice N ) { ^ ( slice_from_vec [N] . ( slice_at [N] x 0 ) kids ) }

@ pick ( Slice N ) x b c → ( Slice N ) { ^ ? c x ( kids2 x ) }

@ opt ( Slice N ) x → ?( Slice N ) { ^ @ ?( Slice N ) { T ( kids2 x ) } }

@ deep ( Slice N ) x → ( Slice N ) { ^ ( kids2 ( kids2 x ) ) }

@ rec ( Slice N ) x i d → ( Slice N ) { ? == d 0 { ^ x } {} ^ ( rec ( kids2 x ) - d 1 ) }

@ via ( @ ( Slice N ) ( Slice N ) ) f ( Slice N ) x → ( Slice N ) { ^ ( f x ) }

@ show ( Slice N ) x → v { ( nurl_print ( string_data . ( slice_at [N] x 0 ) t ) ) }

@ go inout K k ( @ ( Slice N ) ( Slice N ) ) f → v {
    : ( Slice N ) q ( f . k a )
    ( slice_put [N] . k a 0 ( node 5 ) )
    ( show q )
}

@ main → i {
    : ( Vec N ) v ( vec_new [N] )
    : ~ N m ( node 1 )
    : ~ N mm ( leaf 0 ) ( vec_push [N] . mm kids m )
    ( vec_push [N] v mm )
    : ~ K k @ K { ( slice_from_vec [N] v ) ( slice_from_vec [N] v ) }
    ( go k \ ( Slice N ) x → ( Slice N ) { ^ ( kids2 x ) } )
    ^ 0
}

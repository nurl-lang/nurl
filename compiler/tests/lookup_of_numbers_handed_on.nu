// AGORA-2244: what a function hands on of a lookup, of numbers alone, is no
// borrow: the Vec may be cleared under it, and the core IR's summary says so.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Point { i x i y }

@ point_at ( Vec Point ) v i k → ?Point { ^ ( vec_get [Point] v k ) }

@ text_at ( Vec String ) v i k → ?String { ^ ( vec_get [String] v k ) }

@ main → i {
    : ( Vec Point ) v ( vec_new [Point] )
    ( vec_push [Point] v @ Point { 1 2 } )
    : ?Point p ( point_at v 0 )
    ( vec_clear [Point] v )
    : i a ?? p { T q → + . q x . q y F → 0 }
    : ( Vec String ) w ( vec_new [String] )
    ( vec_push [String] w ( string_from `ab` ) )
    : i b ?? ( text_at w 0 ) { T t → ( string_len t ) F → 0 }
    ^ ? == + a b 5 0 1
}

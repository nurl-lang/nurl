// AGORA-2244: a function hands on what `vec_get` answers, of numbers alone:
// nothing is lent, and the Vec may change under it.
$ `stdlib/core/vec.nu`

: Point { i x i y }

@ point_at ( Vec Point ) v i k → ?Point { ^ ( vec_get [Point] v k ) }

@ main → i {
    : ( Vec Point ) v ( vec_new [Point] )
    ( vec_push [Point] v @ Point { 1 2 } )
    : ?Point p ( point_at v 0 )
    ( vec_clear [Point] v )
    ^ ?? p { T q → - + . q x . q y 3 F → 1 }
}

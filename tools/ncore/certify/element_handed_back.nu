// AGORA-2244: a function hands back an element of the Vec it was given, or of
// one in a field of a struct it was given: lent as the Vec is.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Cell { String text i n }

: Sheet { ( Vec Cell ) cells i width }

@ cell_at Sheet s i row i col → Cell { ^ ( vec_at [Cell] . s cells + * row . s width col ) }

@ name_at ( Vec String ) v i k → String { : String x ( vec_at [String] v k ) ^ x }

@ main → i {
    : Sheet s @ Sheet { ( vec_new [Cell] ) 1 }
    ( vec_push [Cell] . s cells @ Cell { ( string_from `a` ) 1 } )
    ( vec_push [Cell] . s cells @ Cell { ( string_from `bcd` ) 2 } )
    : Cell c ( cell_at s 1 0 )
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `xy` ) )
    ^ ? == 5 + ( string_len . c text ) ( string_len ( name_at v 0 ) ) 0 1
}

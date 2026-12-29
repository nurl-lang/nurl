// t2015_2: … where the second name views a field of another struct, and the third is handed on
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: E { String under String other }
: W { E e i n }

@ keep ( Vec E ) v sink E e → v { ( vec_push [E] v e ) }

@ main → i {
    : ( Vec E ) out ( vec_new [E] )
    {
        : W w @ W { @ E { ( string_from `the first text, long enough for a heap buffer` ) ( string_from `another text, long enough for a heap buffer` ) } 1 }
        : ~ E x . w e
        = . x under ( string_from `the changed text, long enough for a heap buffer` )
        : E y x
        ( keep out y )
    }
    : E e ( vec_at [E] out 0 )
    ( nurl_println ( string_data . e under ) )
    ^ 0
}

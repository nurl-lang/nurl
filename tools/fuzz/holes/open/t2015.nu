// t2015: a third name of a struct whose second name was given a field of its own, put into a struct literal
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: E { String under String other }
: W { E e i n }

@ keep ( Vec E ) v sink E e → v { ( vec_push [E] v e ) }

@ main → i {
    : ( Vec E ) out ( vec_new [E] )
    {
        : E g @ E { ( string_from `the first text, long enough for a heap buffer` ) ( string_from `another text, long enough for a heap buffer` ) }
        : ~ E x g
        = . x under ( string_from `the changed text, long enough for a heap buffer` )
        : E y x
        : W l @ W { y 3 }
        ( keep out . l e )
    }
    : E e ( vec_at [E] out 0 )
    ( nurl_println ( string_data . e under ) )
    ^ 0
}

// AGORA-2259: the copy of a loop's element reads the element. After a call took
// it over there is nothing to read.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ take sink String s → i { ^ ( string_len s ) }

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `a` ) )
    : ( Vec String ) out ( vec_new [String] )
    : ~ i n 0
    ~ x v {
        = n + n ( take x )
        ( vec_push [String] out x )
    }
    ^ - n ( vec_len [String] out )
}

// (AGORA-1298) A String field of a payload `vec_get` lends, handed to a
// function that builds a String of its own with the library's
// `string_push_int`. That library function changes only its own String
// (`mutates`, `reallocs` of a `String` parameter, no `ireallocs`): its stub
// changes nothing through a borrow, so neither does the builder, and the
// call may be handed a field that holds a borrow (`CallThruOK`).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Cand { String host i port }

@ endpoint String host i port → String {
    : String s ( string_with_cap 48 )
    ( string_push_str s ( string_data host ) )
    ( string_push_int s port )
    ^ s
}

@ main → i {
    : ~ ( Vec Cand ) cs ( vec_new [Cand] )
    ( vec_push [Cand] cs @ Cand { ( string_from `h` ) 7 } )
    : ~ i n 0
    ?? ( vec_get [Cand] cs 0 ) {
        T c → {
            : String e ( endpoint . c host . c port )
            = n ( string_len e )
        }
        F → {}
    }
    ^ - n 2
}

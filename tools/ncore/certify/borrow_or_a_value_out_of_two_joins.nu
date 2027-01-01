// "The first, or the second, or a default" (AGORA-2233): a join given the value
// of another, each a borrow on some paths and a value of the function's own on
// others. Both have one owner beside them, which outlives both.
$ `stdlib/core/string.nu`

@ first ? String a ? String b → i {
    : String r ?? a { T x → x F → ?? b { T y → y F → ( string_from `none` ) } }
    ^ + ( string_len r ) ( string_len r )
}

@ picked ? String a i n → i {
    : String r ?? a {
        T x → ? > n 1 x ( string_from `q` )
        F → ? > n 3 ( string_from `none` ) ( string_from `nine` )
    }
    ^ ( string_len r )
}

@ main → i {
    : ?String a @ ?String { T ( string_from `zz` ) }
    : ?String e @ ?String { F }
    ^ - + + ( first a e ) ( first e a ) ( picked e 2 ) 12
}

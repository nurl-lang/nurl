// A name that is a borrow on one path and a value of the function's own on
// another, read after a function took it over (AGORA-2233): where it had a value
// of its own, that function has let it go. Refused.
$ `stdlib/core/string.nu`

@ taken sink String s → i { ^ ( string_len s ) }

@ give ? String o → i {
    : String r ?? o { T x → x F → ( string_from `none` ) }
    : i n ( taken r )
    ^ + n ( string_len r )
}

@ main → i {
    : ?String o @ ?String { T ( string_from `zz` ) }
    ^ - ( give o ) 4
}

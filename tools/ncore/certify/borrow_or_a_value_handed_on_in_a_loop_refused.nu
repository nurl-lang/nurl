// A name that is a borrow on one path and a value of the function's own on
// another, handed to a function that takes it over in a loop (AGORA-2233): the
// second time round its value is gone. Refused.
$ `stdlib/core/string.nu`

@ taken sink String s → i { ^ ( string_len s ) }

@ twice ? String o → i {
    : String r ?? o { T x → x F → ( string_from `none` ) }
    : ~ i k 0
    : ~ i s 0
    ~ < k 2 {
        = s + s ( taken r )
        = k + k 1
    }
    ^ s
}

@ main → i {
    : ?String o @ ?String { T ( string_from `zz` ) }
    ^ - ( twice o ) 4
}

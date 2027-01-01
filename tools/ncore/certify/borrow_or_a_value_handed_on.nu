// A name that is a borrow on one path and a value of the function's own on
// another, handed on (AGORA-2233): back to the caller, to a function that takes
// it over, into a Vec, into a struct. Its value goes where it has one of its
// own, a copy where it borrows.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Row { String name i n }

@ taken sink String s → i { ^ ( string_len s ) }

@ short i n → String {
    : String whole ( string_from `abc` )
    : ~ String body whole
    ? > n 2 {
        : String inner ( string_from `ab` )
        = body inner
    } {}
    ^ body
}

@ give ? String o → i {
    : String r ?? o { T x → x F → ( string_from `none` ) }
    ^ ( taken r )
}

@ kept ? String o → i {
    : ( Vec String ) w ( vec_new [String] )
    : String r ?? o { T x → x F → ( string_from `none` ) }
    ( vec_push [String] w r )
    ^ ( vec_len [String] w )
}

@ row ? String o → Row {
    : String r ?? o { T x → x F → ( string_from `none` ) }
    ^ @ Row { r 3 }
}

@ main → i {
    : ?String a @ ?String { T ( string_from `zz` ) }
    : ?String b @ ?String { T ( string_from `yy` ) }
    : ?String e @ ?String { F }
    : Row w ( row e )
    ^ - + + ( string_len ( short 3 ) ) ( give a ) + ( kept b ) . w n 8
}

// (AGORA-1970) A function whose result is its caller's on some calls and lent on others
// says which at each return (`@__nurl_hown_pub`). `pick` hands back a text of its own or a
// field of its parameter, `whole` one or its parameter, `kept` its parameter or what it was
// given in its place, which its drop flag tells, `both` two of its own or one of its
// parameter's twice, `pair`, `paired` and `wrapped` two of its own or two parameters (in a
// struct, an enum, a struct in a struct), `given` a parameter that is its own or one it
// borrows, and the library's `vec_get` an element in an option, or none. selftest.sh turns
// each answer round, leaves it out, and gives it under another key.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Row { String name i n }

@ pick Row r b own → String {
    ? own { ^ ( string_from `a text of its own` ) } {}
    ^ . r name
}

@ kept String s b other → String {
    : ~ String p s
    ? other { = p ( string_from `another` ) } {}
    ^ p
}

@ whole String s b own → String {
    ? own { ^ ( string_from `whole` ) } {}
    ^ s
}

// (in a literal: one said to be lent over a text it made leaks it, AGORA-2023)
@ held Row r b own → ?String {
    ? own { ^ @ ?String { T ( string_from `held` ) } } {}
    ^ @ ?String { T . r name }
}

: Two { String a String b }

@ both Row r b own → Two {
    ? own { ^ @ Two { ( string_from `one` ) ( string_from `two` ) } } {}
    ^ @ Two { . r name . r name }
}

: | Pr { Pair String String Nix }

@ pair String a String b b own → Two {
    ? own { ^ @ Two { ( string_from `one` ) ( string_from `two` ) } } {}
    ^ @ Two { a b }
}

: Wr { Two t i n }

@ wrapped String a String b b own → Wr {
    ? own { ^ @ Wr { @ Two { ( string_from `one` ) ( string_from `two` ) } 1 } } {}
    ^ @ Wr { @ Two { a b } 2 }
}

@ paired String a String b b own → Pr {
    ? own { ^ @ Pr { Pair ( string_from `one` ) ( string_from `two` ) } } {}
    ^ @ Pr { Pair a b }
}

@ given sink String a String b b own → String {
    ? own { ^ a } {}
    ^ b
}

@ len String s → i { ^ ( string_len s ) }

@ main → i {
    : Row r @ Row { ( string_from `lent` ) 1 }
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `element` ) )
    : ~ i n 0
    : ~ b own F
    ~ < n 2 {
        : String a ( pick r own )
        : String b ( kept . r name own )
        : String c ( whole . r name own )
        ( nurl_println_int + + ( len a ) ( len b ) ( len c ) )
        ?? ( vec_get [String] v n ) { T e → { ( nurl_println_int ( len e ) ) } F → { ( nurl_println_int 0 ) } }
        ( nurl_println_int ( len ( given ( string_from `given` ) . r name own ) ) )
        : Two q ( pair a b own )
        ( nurl_println_int + ( len . q a ) ( len . q b ) )
        : Wr e ( wrapped a b own )
        ( nurl_println_int + ( len . . e t a ) . e n )
        ?? ( paired a b own ) { Pair x y → { ( nurl_println_int + ( len x ) ( len y ) ) } Nix → {} }
        : Two w ( both r own )
        ( nurl_println_int + ( len . w a ) ( len . w b ) )
        ?? ( held r own ) { T e → { ( nurl_println_int ( len e ) ) } F → {} }
        = own T
        = n + n 1
    }
    ^ 0
}

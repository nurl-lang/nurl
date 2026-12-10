// A data enum: a variant of no payload, of a string, of a string and a number; matched with a default arm.
$ `stdlib/core/string.nu`

: | Msg {
    Quit
    Text String
    Pair String i
    Ping
}

@ weight Msg m → i {
    ^ ?? m {
        Text s → ( string_len s )
        Pair s n → + ( string_len s ) n
        _ → 0
    }
}

@ main → i {
    : Msg a @ Msg { Text ( string_from `hello` ) }
    : Msg b @ Msg { Pair ( string_from `ab` ) 3 }
    : Msg c @ Msg { Quit }
    ^ - + + ( weight a ) ( weight b ) ( weight c ) 10
}

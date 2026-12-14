$ `stdlib/core/string.nu`

// AGORA-1256: result literals with owned payloads: an ok of a String and
// an error of a struct holding one, each moved into the result.

: Fault { i code String why }

@ greet i k → !String Fault {
    ? > k 0 { ^ @ !String Fault { T ( string_from `hello` ) } } {}
    : String w ( string_from `not positive` )
    ^ @ !String Fault { F @ Fault { k w } }
}

@ main → i {
    : !String Fault r ( greet 2 )
    ?? r { T s → { ^ ( string_len s ) } F f → { ^ 0 } }
}

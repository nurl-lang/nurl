$ `stdlib/core/string.nu`

// AGORA-1258: slots nurlc gives no drop flag, because it always moves
// their value out: a local returned on one path (`w`), an option's join
// slot set on each path (`pick`), a local moved into a result's join slot
// (`greet`'s `why`), and a match arm's payload slot, a view of the result
// main still owns. tv registers each as a slot released by no operation,
// and D's checker proves that every path hands its value on.

: Fault { i code String why }

@ mk i k → String {
    ? > k 0 { ^ ( string_from `yes` ) } {}
    : String w ( string_from `no` )
    ^ w
}

@ pick i k → ?String {
    ? > k 0 { ^ @ ?String { T ( string_from `yes` ) } } {}
    ^ @ ?String { F }
}

@ greet i k → !String Fault {
    ? > k 0 { ^ @ !String Fault { T ( string_from `hello` ) } } {}
    : String why ( string_from `not positive` )
    ^ @ !String Fault { F @ Fault { k why } }
}

@ main → i {
    : String a ( mk 2 )
    : ?String b ( pick 2 )
    : !String Fault r ( greet 2 )
    ?? r { T s → { ^ + ( string_len a ) ( string_len s ) } F f → { ^ 0 } }
}

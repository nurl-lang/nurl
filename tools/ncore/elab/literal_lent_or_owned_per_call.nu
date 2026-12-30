// AGORA-2030: a function that answers per call and hands back a literal, lent
// where it holds two parameters and its own where it holds fresh values.
$ `stdlib/core/string.nu`

: K2 { String a String b }

@ mk → String { ^ ( string_from `fresh` ) }

@ both String a String b i k → K2 {
    ? == k 1 { ^ @ K2 { a b } } {}
    ^ @ K2 { ( mk ) ( mk ) }
}

@ size String s b c → i {
    : String t ( string_from `t` )
    : K2 r ( both s t ? c 1 0 )
    ^ ( string_len . r a )
}

@ main → i {
    : String s ( string_from `abc` )
    // 3 + 5
    ^ - + ( size s T ) ( size s F ) 8
}

// A function hands back the value a `?` makes, an owned String in each arm: nurlc declares the join before its value (`let x none`), and each arm moves its value in (AGORA-1257).
$ `stdlib/core/string.nu`

@ pick i a → String {
    ^ ? > a 1 { ( string_from `big` ) } { ( string_from `small` ) }
}

@ main → i {
    : String s ( pick 2 )
    ^ ( string_len s )
}

// A closure that a name holds, a copy of a parameter: its environment is the name's, by
// a mark that is cleared where the environment is let go.
$ `stdlib/core/string.nu`

@ told ( @ i i ) f i n → i { : ( @ i i ) tell ( mem_dup f ) ^ ( tell n ) }

@ main → i {
    : String t ( string_from `what the closure has` )
    ^ - ( told \ i x → i { ^ + x ( string_len t ) } 1 ) 21
}

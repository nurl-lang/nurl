// two arms hand back closures over one local: the one in a block only views it (AGORA-1954).
// map: §7.5 | A2 | rejected | - | of a join's closures over one value, each must own it for the value to leave with them
$ `stdlib/core/string.nu`

@ cap i g → ( @ i ) {
    : String q ( string_from `a string of this function` )
    ^ ? > g 0 \ → i { ^ ( string_len q ) } { : i k + g 1 \ → i { ^ + ( string_len q ) k } }
}

@ main → i {
    : ( @ i ) c ( cap 0 )
    ^ - ( c ) 26
}

// two arms hand back closures over one local, and each environment owns it (AGORA-1954).
// map: §7.5 | A2 | runs-clean | - | a closure literal in a bare arm of a join handed back owns what it captured, however deep the join
$ `stdlib/core/string.nu`

@ cap ? i o i g → ( @ i ) {
    : String q ( string_from `a string of this function` )
    ^ ?? o { T k → ? > g 0 \ → i { ^ ( string_len q ) } \ → i { ^ k } F → \ → i { ^ ( string_len q ) } }
}

@ main → i {
    : ( @ i ) c ( cap @ ?i { T 3 } 1 )
    : ( @ i ) d ( cap @ ?i { F } 0 )
    ^ - + ( c ) ( d ) 50
}

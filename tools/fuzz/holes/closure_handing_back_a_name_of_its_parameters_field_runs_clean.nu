// a closure names a field of its parameter and hands the name back: the caller and the argument both released it (AGORA-1955).
// map: §7.5 | A2 | runs-clean | - | a closure hands back a value its caller owns: what its body only lends is copied
$ `stdlib/core/string.nu`

: S { String a }

@ main → i {
    : S x @ S { ( string_from `a text long enough for the heap` ) }
    : ( @ String S ) get \ S q → String { : String r . q a ^ r }
    : String w ( get x )
    ^ - ( string_len w ) ( string_len . x a )
}

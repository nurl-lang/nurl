// a closure hands back a field of a field of its parameter: the caller and the argument both released it (AGORA-1955).
// map: §7.5 | A2 | runs-clean | - | a closure hands back a value its caller owns: what its body only lends is copied
$ `stdlib/core/string.nu`

: S { String a }

: O { S in }

@ main → i {
    : O x @ O { @ S { ( string_from `a text long enough for the heap` ) } }
    : ( @ String O ) get \ O q → String { ^ . . q in a }
    : String w ( get x )
    ^ - ( string_len w ) ( string_len . . x in a )
}

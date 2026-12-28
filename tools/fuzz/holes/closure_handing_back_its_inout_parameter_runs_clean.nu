// a closure hands back its `inout` parameter, and a field of one: the caller and the place both released it (AGORA-1955).
// map: §7.5 | A2 | runs-clean | - | a closure hands back a value its caller owns: what its body only lends is copied
$ `stdlib/core/string.nu`

: S { String a }

@ main → i {
    : ~ S x @ S { ( string_from `a text long enough for the heap` ) }
    : ~ String y ( string_from `another text long enough for it` )
    : ( @ String inout S ) part \ inout S q → String { ^ . q a }
    : ( @ String inout String ) all \ inout String q → String { ^ q }
    : String v ( part x )
    : String w ( all y )
    ^ + - ( string_len v ) ( string_len . x a ) - ( string_len w ) ( string_len y )
}

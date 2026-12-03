// (AGORA-1105) A function that hands back its borrowed String, whole
// (`fwd`) or either of two (`pick`): its result lends the parameters, and
// the caller binds it as a view of them, never released.
$ `stdlib/core/string.nu`

@ fwd String x → String { ^ x }

@ pick String a String b i k → String {
    ? > k 0 { ^ a } {}
    ^ b
}

@ main → i {
    : String s ( string_from `a string long enough for the heap, one` )
    : String t ( string_from `a string long enough for the heap, two` )
    : String r ( fwd s )
    : String q ( pick s t 1 )
    ^ - ( string_len r ) ( string_len q )
}

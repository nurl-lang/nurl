$ `stdlib/core/string.nu`

// (AGORA-1126) A caller binds the result of a function that lends its
// argument back whole (fwd: its one parameter; pick: either of two) as a
// view of the argument: no drop flag, never released. The owners, s and t,
// are released once, at the end.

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

// (AGORA-1105) A binding of an `inout` String parameter given to another
// `inout` one: the binding borrows (an `inout` value is never moved out
// of), and nurlc copies at the assignment, so the function is assumed.

$ `stdlib/core/string.nu`

@ put inout String a inout String b → i {
    : String t a
    = b t
    ^ ( string_len b )
}

@ main → i {
    : ~ String s ( string_from `a string long enough for the heap, one` )
    : ~ String u ( string_from `a string long enough for the heap, two` )
    ^ ( put s u )
}

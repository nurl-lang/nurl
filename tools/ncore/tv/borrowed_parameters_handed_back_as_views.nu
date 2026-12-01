$ `stdlib/core/string.nu`

// (AGORA-1104) A function whose result lends a parameter (its summary's
// `lkind`) hands the borrowed block back as a view: the return reads it and
// hands no ownership on. fwd lends its one parameter; pick lends either.

@ fwd String x → String { ^ x }

@ pick String x String y b c → String {
    ? c { ^ x } {}
    ^ y
}

@ main → i {
    : String a ( string_from `a fresh string long enough for the heap, one` )
    : String d ( string_from `a fresh string long enough for the heap, two` )
    ( nurl_println ( string_data ( fwd a ) ) )
    ( nurl_println ( string_data ( pick a d T ) ) )
    ^ 0
}

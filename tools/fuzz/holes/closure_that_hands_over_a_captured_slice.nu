// closure_that_hands_over_a_captured_slice: `: ~ [String z …  : g \ → i { ^ ( eat z ) }  ( g )`: the environment holds a view of the slice, and the binding owns it
// Closed (AGORA-1526): refused in the closure's body, a slice of a local's and of an `inout` parameter's, handed over by its own name or by a second one.
// main 949df9abd: accepted; the callee released the elements and the buffer, and the binding again.
// map: §7.5 | A1 | rejected | - | AGORA-1526: a closure hands a slice it captured to a `sink`
$ `stdlib/core/string.nu`

@ eat sink [String a → i { ^ ( string_len . a 0 ) }

@ main → i {
    : ~ [String z [String | ( string_from `a string that is long enough` ) ( string_from `another one` )]
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ( nurl_println_int ( g ) )
    ^ 0
}

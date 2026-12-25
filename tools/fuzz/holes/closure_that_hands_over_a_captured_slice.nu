// closure_that_hands_over_a_captured_slice: `: ~ [String z …  : g \ → i { ^ ( eat z ) }  ( g )`: the closure takes the slice over, as it does a Vec or a String, and hands it on once
// The environment held a view of the slice and the binding released what the callee had released (AGORA-1526); then it was refused.
// map: §7.5 | A1 | runs-clean | - | AGORA-1526, AGORA-1512: a closure hands a slice it captured to a `sink`
$ `stdlib/core/string.nu`

@ eat sink [String a → i { ^ ( string_len . a 0 ) }

@ main → i {
    : ~ [String z [String | ( string_from `a string that is long enough` ) ( string_from `another one` )]
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ( nurl_println_int ( g ) )
    ^ 0
}

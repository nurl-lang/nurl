// returned_literal_of_a_lent_string_and_no_closure: `^ @ W { 1 t @ ? ( @ v ) { F } }`: the option beside the String made the literal the caller's to release, and with it the String it still held.
// map: §7.6 | A2 | runs-clean | - | AGORA-1494: an option literal that holds nothing does not make a literal of a lent String its own
$ `stdlib/core/string.nu`

: W { i n String s ? ( @ v ) o }

@ mk String t → W { ^ @ W { 1 t @ ?( @ v ) { F } } }

@ main → i {
    : String t ( string_from `a text long enough for a block of its own` )
    { : W w ( mk t ) ( nurl_println ( string_data . w s ) ) }
    ( nurl_println ( string_data t ) )
    ^ 0
}

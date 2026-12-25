// part_of_a_blocks_local_a_call_hands_back_kept_past_its_scope: `? c { = r (
// same { : W l ( mkw ) . l s } ) } {}`: `l` ends with the arm, and `r` read it
// after: the checkers took the argument for a copy (AGORA-1641).
// map: §1, §2.10 | A2 | rejected | - | a block's local lives as long as the scope around the block, and a call that hands its part back lends it
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

: W { String s i k }

@ mkw → W { ^ @ W { ( txt ) 1 } }

@ same String x → String { ^ x }

@ eat sink String x → i { ^ ( string_len x ) }

@ g b c String y → String {
    : ~ String r y
    ? c { = r ( same { : W l ( mkw ) . l s } ) } {}
    ^ r
}

@ f b c → i { : String y ( txt ) ^ ( string_len ( g c y ) ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}

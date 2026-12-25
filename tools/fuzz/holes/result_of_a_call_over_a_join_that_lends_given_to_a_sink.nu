// result_of_a_call_over_a_join_that_lends_given_to_a_sink: `( eat ( same ? c . w
// f ( mkh 2 ) ) )`: the result was taken for a value of its own, and the callee
// and `w` released the field (AGORA-1547).
// map: §2.2, §7.6 | A2 | rejected | - | a call handed a join that lends on one arm lends on that arm too: no copy, no owner to give
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: W { H f i k }

@ same H h → H { ^ h }

@ eat sink H h → i { ^ . h n }

@ f b c → i { : W w @ W { ( mkh 1 ) 1 } ^ ( eat ( same ? c . w f ( mkh 2 ) ) ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}

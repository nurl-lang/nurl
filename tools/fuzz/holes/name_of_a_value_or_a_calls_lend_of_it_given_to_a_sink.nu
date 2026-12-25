// name_of_a_value_or_a_calls_lend_of_it_given_to_a_sink: `: H j ? c ( same a ) a
// ( eat j )`: the owner was handed over on one arm only (AGORA-1547).
// map: §2.2, §7.6 | A2 | rejected | - | …nor does a name whose one arm names the owner and whose other lends it through a call
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: W { H f i k }

@ same H h → H { ^ h }

@ eat sink H h → i { ^ . h n }

@ f b c → i { : H a ( mkh 1 ) : H j ? c ( same a ) a ^ ( eat j ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}

// name_of_a_parameter_given_a_value_and_handed_back_by_a_call_runs_clean: `:
// ~ H r y  ? c { = r ( mk ) } {}  ^ ( id r )`: r's own value goes to the
// caller where it has one, and y is lent back where it has not (AGORA-1844).
// map: §2.2, §7.6 | A2 | runs-clean | - | a call hands back what its argument is
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ id H h → H { ^ h }

@ f H y b c → H { : ~ H r y ? c { = r ( mkh 2 ) } {} ^ ( id r ) }

@ each b c → v {
    : H p ( mkh 1 )
    { : H z ( f p c ) ( nurl_println_int ( ush z ) ) }
    ( nurl_println_int ( ush p ) )
    : H t ( f ( mkh 3 ) c )
    ( nurl_println_int ( ush t ) )
}

@ main → i { ( each T ) ( each F ) ^ 0 }

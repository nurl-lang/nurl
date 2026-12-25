// sink_parameter_in_a_literal_handed_back.nu — a `sink` parameter, by its own
// name or a second one, in a literal argument that the callee hands back whole:
// the result owns its fields, and the parameter is released once, here.
// (AGORA-1715)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ ln String x → i { ^ ( string_len x ) }

: W { String s }

: W2 { String s String t }

@ same W x → W { ^ x }

@ same2 W2 x → W2 { ^ x }

@ maybe W x b c → W { ? c { ^ x } {} ^ @ W { ( ms 5 ) } }

@ eat sink W x → i { ^ ( ln . x s ) }

@ second_name sink String e → i { : String a e : W r ( same @ W { a } ) ^ ( ln . r s ) }

@ own_name sink String e → i { : W r ( same @ W { e } ) ^ ( ln . r s ) }

@ beside_a_fresh_one sink String e → i { : W2 r ( same2 @ W2 { e ( ms 66 ) } ) ^ ( ln . r t ) }

@ second_name_beside_one sink String e → i { : ~ String a e : W2 r ( same2 @ W2 { a ( ms 66 ) } ) ^ ( ln . r t ) }

@ on_some_runs sink String e b c → i { : String a e : W r ( maybe @ W { a } c ) ^ ( ln . r s ) }

@ handed_on sink String e → i { : String a e ^ ( eat ( same @ W { a } ) ) }

@ twice_through sink String e → i { : String a e : W r ( same ( same @ W { a } ) ) ^ ( ln . r s ) }

@ called_before_it_is_compiled sink String e → i { : String a e : W r ( later @ W { a } ) ^ ( ln . r s ) }

@ later W x → W { ^ x }

@ main → i {
    ( nurl_println_int ( second_name ( ms 1 ) ) )
    ( nurl_println_int ( own_name ( ms 1 ) ) )
    ( nurl_println_int ( beside_a_fresh_one ( ms 1 ) ) )
    ( nurl_println_int ( second_name_beside_one ( ms 1 ) ) )
    ( nurl_println_int ( on_some_runs ( ms 1 ) T ) )
    ( nurl_println_int ( on_some_runs ( ms 1 ) F ) )
    ( nurl_println_int ( handed_on ( ms 1 ) ) )
    ( nurl_println_int ( twice_through ( ms 1 ) ) )
    ( nurl_println_int ( called_before_it_is_compiled ( ms 1 ) ) )
    ^ 0
}

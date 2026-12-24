// binding_given_a_lend_by_an_assignment_handed_to_a_sink_parameter_runs_clean: `: ~ T w ( mk )  ? c { = w <lend> } {}  ( eat w )` for a field, an element, a `vec_at` lend, a second name and a parameter; a String, a struct and an option; in a branch and in a loop
// Closed (AGORA-1508): such a binding is lent exactly where its drop flag is clear (__asg_lend_note, __lent_by_flag), and what takes it is handed a copy there.
// main 3986f4e: `element` and `looped`: heap-use-after-free under AddressSanitizer at the holder's release; the field ones were refused.
// map: §7.6 | A1 | runs-clean | - | AGORA-1508: a `: ~` binding given a lend by `=` on some paths and handed to a `sink`, a container, a literal: copied where it holds another's value
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String s i n }
: H { String s P p ? String o i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a text of its own, number ` ( nurl_str_int n ) ) ) }

@ mkp i n → P { ^ @ P { ( mk n ) n } }

@ eat sink String a → i { ^ ( string_len a ) }

@ eatp sink P a → i { ^ + ( string_len . a s ) . a n }

@ eato sink ? String a → i { ^ ?? a { T s → ( string_len s ) F → 0 } }

@ field H h b c → i { : ~ String w ( mk 1 ) ? c { = w . h s } {} ^ ( eat w ) }

@ struct_field H h b c → i { : ~ P w ( mkp 1 ) ? c { = w . h p } {} ^ ( eatp w ) }

@ option_field H h b c → i { : ~ ? String w @ ?String { T ( mk 1 ) } ? c { = w . h o } {} ^ ( eato w ) }

@ lend ( Vec String ) v b c → i { : ~ String w ( mk 1 ) ? c { = w ( vec_at [String] v 0 ) } {} ^ ( eat w ) }

@ element [String xs b c → i { : i k 0 : ~ String w ( mk 1 ) ? c { = w . xs k } {} ^ ( eat w ) }
@ pushed ( Vec String ) v b c → i {
    : ( Vec String ) kp ( vec_new [String] )
    : ~ String w ( mk 1 )
    ? c { = w ( vec_at [String] v 0 ) } {}
    ( vec_push [String] kp w )
    ^ ( string_len ( vec_at [String] kp 0 ) )
}
@ in_a_literal H h b c → i { : ~ String w ( mk 1 ) ? c { = w . h s } {} : P p @ P { w 3 } ^ + ( string_len . p s ) . p n }
@ looped ( Vec String ) v → i {
    : ~ i t 0
    : ~ String w ( mk 1 )
    ~ x v { = t + t ( eat w ) = w x }
    ^ + t ( string_len w )
}

@ main → i {
    : H h @ H { ( mk 10 ) ( mkp 11 ) @ ?String { T ( mk 12 ) } 4 }
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( mk 13 ) )
    ( vec_push [String] v ( mk 14 ) )
    : [String xs [String | ( mk 15 ) ( mk 16 )]
    : ~ i k 0
    ~ < k 2 {
        : b c == k 1
        ( nurl_println_int + ( field h c ) + ( struct_field h c ) ( option_field h c ) )
        ( nurl_println_int + ( lend v c ) + ( element xs c ) + ( pushed v c ) ( in_a_literal h c ) )
        = k + k 1
    }
    ( nurl_println_int ( looped v ) )
    ( nurl_println ( string_data . h s ) )
    ( nurl_println ( string_data ( vec_at [String] v 1 ) ) )
    ^ 0
}

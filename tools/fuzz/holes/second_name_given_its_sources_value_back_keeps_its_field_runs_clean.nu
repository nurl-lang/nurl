// second_name_given_its_sources_value_back_keeps_its_field_runs_clean: a second name
// that was given a field of its own, and then the very value it holds, goes on
// owning that field.
// map: §7.6 | A2 | runs-clean | - | `= y w`, `w` a name of `y`, released the field and kept it (AGORA-1503)
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println ( string_data . h t ) ) } }

@ text s x → String { ^ ( string_from ( nurl_str_cat x ` and more text that is on the heap` ) ) }

@ mk s x → H { ^ @ H { 1 ( text x ) } }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ first H h → i { ^ ( nurl_str_get ( string_data . h t ) 0 ) }

@ back b c → v {
    : H a ( mk `a` )
    : ~ H y a
    ? c { = . y t ( text `b` ) } {}
    : ~ H w y
    = y w
    ( check == ( first y ) ? c 98 97 `the name` )
}

@ back_in_a_match b c → i {
    : ?H o @ ?H { T ( mk `o` ) }
    ^ ?? o {
        T h → {
            : ~ H z h
            : ~ H y z
            ? c { = . y t ( text `p` ) } {}
            = z y
            ( first z )
        }
        F → 0
    }
}

@ main → i {
    ( back T )
    ( back F )
    ( check == ( back_in_a_match T ) 112 `a payload's name` )
    ( check == ( back_in_a_match F ) 111 `a payload's name, unchanged` )
    ^ 0
}

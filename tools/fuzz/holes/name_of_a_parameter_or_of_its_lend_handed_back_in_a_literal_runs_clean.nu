// name_of_a_parameter_or_of_its_lend_handed_back_in_a_literal_runs_clean: AGORA-1945 — a name of a parameter handed back in an option beside a return of a value of the function's own: its callers were told "lent" on every run, and the other's value leaked. And a struct that a call lent, put in an enum's variant: it was copied into the variant's box, and the function said it was lent.
// map: §7.6 | B | runs-clean | - | AGORA-1945: what a function answers of a literal over a second name, and over a copy in a box
$ `stdlib/core/string.nu`

: R { i n String s }

: | E { None One R Two String R }

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string that is long enough ` ( nurl_str_int k ) ) ) }

@ lent R x → R { ^ x }

@ show ? String o → v { ?? o { T r → { ( nurl_println ( string_data r ) ) } F → { ( nurl_println `-` ) } } }

@ see E e → v {
    ?? e {
        None → { ( nurl_println `-` ) }
        One r → { ( nurl_println ( string_data . r s ) ) }
        Two t r → { ( nurl_println ( string_data t ) ) ( nurl_println ( string_data . r s ) ) }
    }
}

@ first i k String h → ?String { : String w h ? > k 0 { ^ @ ?String { T w } } {} ^ @ ?String { T ( mk 2 ) } }

@ last i k String h → ?String { : ~ String w h ? > k 0 { ^ @ ?String { T ( mk 2 ) } } {} ^ @ ?String { T w } }

@ owned i k String h → ?String { : String oo ( mk 2 ) ? > k 0 { : String w h ^ @ ?String { T w } } {} ^ @ ?String { T oo } }

@ boxed i k R h → E { ? > k 0 { : R w ( lent h ) ^ @ E { One w } } {} ^ @ E { None } }

@ beside i k R h String t → E { : R w ( lent h ) ? > k 0 { ^ @ E { Two t w } } {} ^ @ E { One w } }

@ main → i {
    : String a ( mk 1 )
    : R b @ R { 1 ( mk 3 ) }
    : ~ i k 0
    ~ < k 2 {
        ( show ( first k a ) )
        ( show ( last k a ) )
        ( show ( owned k a ) )
        ( see ( boxed k b ) )
        ( see ( beside k b ( mk 8 ) ) )
        = k + k 1
    }
    ( nurl_println ( string_data a ) )
    ( nurl_println ( string_data . b s ) )
    ^ 0
}

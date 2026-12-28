// borrowed_payload_beside_a_wide_one_in_a_returned_variant_runs_clean: AGORA-1963 — a variant handed back with a borrowed payload beside one wider than a word, `^ @ E { Two p \ → i { ^ 2 } }`: the enum was lent whole, and the block it keeps the wide payload in was released by no one, whatever stands there: a closure, a struct of plain words, an empty option. Leak.
// map: §7.6 | B | runs-clean | - | AGORA-1963: the block of a wide payload is a value of the literal's own, so what stands beside it is copied or taken over
$ `stdlib/core/string.nu`

: H { String s i n }

: W { i a i b }

: | E { None Two String ( @ i ) }

: | P { Nop Pair String W }

: | O { Noo Opt ? ( @ i ) String }

@ text → String { ^ ( string_from `a string that is long enough` ) }

@ closure String p → E { ^ @ E { Two p \ → i { ^ 2 } } }

@ given String p ( @ i ) c → E { ^ @ E { Two p c } }

@ words String p → P { ^ @ P { Pair p @ W { 3 4 } } }

@ empty String p → O { ^ @ O { Opt @ ?( @ i ) { F } p } }

@ part H h → E { ^ @ E { Two . h s \ → i { ^ 1 } } }

@ see E e → v { ?? e { Two s f → { ( nurl_println_int + ( string_len s ) ( f ) ) } None → {} } }

@ main → i {
    : String a ( text )
    ( see ( closure a ) )
    : String b ( text )
    ( see ( given b \ → i { ^ 5 } ) )
    : String c ( text )
    ?? ( words c ) { Pair s x → { ( nurl_println_int + ( string_len s ) . x b ) } Nop → {} }
    : String d ( text )
    ?? ( empty d ) { Opt o s → { ( nurl_println_int ( string_len s ) ) } Noo → {} }
    : H h @ H { ( text ) 1 }
    ( see ( part h ) )
    ( nurl_println ( string_data . h s ) )
    ^ 0
}

// clo_hands_its_captures_copy_to_a_taker.nu — AGORA-1840: `serve` takes its
// parameter over with no word `sink`: a closure hands it a copy of its capture
// and may run again. Certified: M.safe, M.leak.
$ `stdlib/core/string.nu`

: P { String s i n }

@ keep sink String s i n → P { ^ @ P { s n } }

@ run → i {
    : String t ( string_from `one that stays with the closure` )
    : ( @ i ) g \ → i { ^ ( serve t 2 ) }
    ^ + ( g ) ( g )
}

@ serve String s i n → i { : P p ( keep s n ) ^ + ( string_len . p s ) . p n }

@ main → i { ^ - ( run ) 66 }

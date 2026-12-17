// (AGORA-1326) A payload a match binds, read by calls that lend it and then
// handed whole to a `sink`: nurlc moves it out of its enum (its own slot,
// its drop flag set down at the call), A2's match by value (`.taker`).
// The shape of a relay client handed to `transport_open_relay` after
// `relay_register` and `relay_set_timeout` read it; and the same payload
// handed over on one branch only, released on the other.
$ `stdlib/core/string.nu`

: Hold { String s }

@ mk i k → !String i {
    ? > k 0 { ^ @ !String i { T ( string_from `a payload long enough for a heap buffer` ) } } {}
    ^ @ !String i { F 1 }
}

@ keep sink String s → Hold { ^ @ Hold { s } }

@ peek String s → i { ^ ( string_len s ) }

// read twice, then handed over
@ read_then_kept i n → i {
    ?? ( mk n ) {
        T s → {
            : i a ( peek s )
            : i b ( peek s )
            : Hold h ( keep s )
            ^ + + a b ( string_len . h s )
        }
        F _ → { ^ 0 }
    }
}

// handed over on one branch only
@ kept_on_one_branch i n → i {
    ?? ( mk n ) {
        T s → {
            ? > ( peek s ) 2 {
                : Hold h ( keep s )
                ^ ( string_len . h s )
            } {}
        }
        F _ → {}
    }
    ^ 0
}

@ main → i {
    ( nurl_println ( nurl_str_int ( read_then_kept 3 ) ) )
    ( nurl_println ( nurl_str_int ( kept_on_one_branch 3 ) ) )
    ^ 0
}

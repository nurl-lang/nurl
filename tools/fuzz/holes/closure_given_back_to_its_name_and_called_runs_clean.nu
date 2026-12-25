// closure_given_back_to_its_name_and_called_runs_clean: `: ~ ( @ i ) v a  = v
// a`, by the name or as the tail of a block: v had the environment of a, and
// the `=` released it as the old one. Both were called afterwards
// (AGORA-1844).
// map: §7.4 | A2 | runs-clean | - | a store of the value a name has releases nothing

@ mkc i n → ( @ i ) { : i k n ^ \ → i { ^ + k 1 } }

@ handed sink ( @ i ) a → ( @ i ) { : ~ ( @ i ) v a = v a ^ v }

@ tail → i {
    : ( @ i ) a ( mkc 3 )
    : ~ ( @ i ) v a
    = v { a }
    ^ + * 10 ( v ) ( a )
}

@ main → i {
    : ( @ i ) q ( handed ( mkc 1 ) )
    ( nurl_println_int ( q ) )
    ( nurl_println_int ( tail ) )
    ^ 0
}

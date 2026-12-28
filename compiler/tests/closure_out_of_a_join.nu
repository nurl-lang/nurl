// A closure made in an arm of a `?` or `??` is the join's to hand on wherever the join's
// value is taken: a body's last value, a bare arm of another join, a block's last value
// (AGORA-1953). Where nobody takes it, the arm releases it.
$ `stdlib/core/string.nu`

: Loud { i n }

% Drop Loud { @ drop Loud l → v { ( nurl_print `drop ` ) ( nurl_println_int . l n ) } }

@ fall i g → ( @ i ) {
    ? > g 0 \ → i { ^ + g 40 } \ → i { ^ g }
}

@ fall_match ? i o → ( @ i ) {
    ?? o { T k → { : i m * k 2 ? > m 4 \ → i { ^ m } \ → i { ^ k } } F → \ → i { ^ 1 } }
}

@ deep ? i o ? i p i g → ( @ i ) {
    : String q ( string_from `eleven byte` )
    ^ ?? o { T k → ?? p { T m → ? > g 0 \ → i { ^ ( string_len q ) } \ → i { ^ m } F → \ → i { ^ k } } F → \ → i { ^ + g ( string_len q ) } }
}

@ given i g → i {
    : ~ ( @ i ) c \ → i { ^ 0 }
    = c ?? @ ?i { T g } { T k → ? > g 0 \ → i { ^ + k 1 } \ → i { ^ k } F → \ → i { ^ g } }
    ^ ( c )
}

@ nobody i g → i {
    : Loud l @ Loud { g }
    ? > g 0 \ → i { ^ . l n } \ → i { ^ g }
    ^ g
}

@ run ( @ i ) c → v { ( nurl_println_int ( c ) ) }

@ main → i {
    ( run ( fall 2 ) )
    ( run ( fall 0 ) )
    ( run ( fall_match @ ?i { T 3 } ) )
    ( run ( fall_match @ ?i { T 1 } ) )
    ( run ( fall_match @ ?i { F } ) )
    ( run ( deep @ ?i { T 5 } @ ?i { T 6 } 1 ) )
    ( run ( deep @ ?i { T 5 } @ ?i { T 6 } 0 ) )
    ( run ( deep @ ?i { T 5 } @ ?i { F } 0 ) )
    ( run ( deep @ ?i { F } @ ?i { F } 4 ) )
    ( nurl_println_int ( given 7 ) )
    ( nurl_println_int ( nobody 9 ) )
    ^ 0
}

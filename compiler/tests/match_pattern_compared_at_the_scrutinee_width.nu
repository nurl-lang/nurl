// match_pattern_compared_at_the_scrutinee_width.nu — a number pattern is
// compared at the width of the value it matches: 255 is the i8 -1, so
// `classify -1` takes the 255 arm. nurl-cert's interpreter
// (tools/ncore/interp.sh, AGORA-1108) must compare the same way to agree
// with the binary.
//
// Determinism: pure computation + stdout, no clock/socket/env.

@ classify i8 x → i {
    ?? x { 255 → { ^ 1 } 1 → { ^ 2 } _ → { ^ 3 } }
    ^ 0
}

@ main → i {
    ( nurl_println_int ( classify # i8 -1 ) )
    ( nurl_println_int ( classify # i8 1 ) )
    ( nurl_println_int ( classify # i8 5 ) )
    ^ 0
}

// (AGORA-1644) The compiler's scalar instructions on numbers: bit counts, byte
// order, rotates, wide products, carries.
@ bits i x → i {
    : i a ( nurl_ctz x )
    : i b ( nurl_clz x )
    ^ + + a b ( nurl_popcnt x )
}

@ turned i x → i {
    : i a ( nurl_bswap32 x )
    : i b ( nurl_bswap64 x )
    ^ | ( nurl_rotl32 a 8 ) ( nurl_rotr64 b 56 )
}

@ wide i x i y → i {
    : i c ( nurl_addc_hi x y 0 )
    : i m ( nurl_mac_lo x y c 0 )
    ^ + + ( nurl_umulhi x y ) ( nurl_smulhi x y ) - m ( nurl_subb_lo x y 0 )
}

@ main → i {
    ^ - + ( bits 8 ) & ( turned 0 ) ( wide 3 4 ) 64
}

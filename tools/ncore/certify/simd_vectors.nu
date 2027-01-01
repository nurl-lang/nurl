// (AGORA-2234) SIMD vectors are values of numbers: made, joined, given to a
// name that changes, handed to a function and back, and read out of.
@ twice v128 a → v128 { ^ ( nurl_v128_add32 a a ) }

@ mix i x i y → i {
    : v128 a ( nurl_v128_set64 # u64 x # u64 y )
    : ~ v128 b ( nurl_v128_xor a ( nurl_v128_zero ) )
    ? > x 3 { = b ( twice b ) } {}
    : v256 w ( nurl_v256_bcast64 # u64 x )
    : v128 c ? > y 0 a b
    ^ + + # i ( nurl_v128_get64 b 0 ) # i ( nurl_v256_get64 w 1 ) # i ( nurl_v128_get64 c 1 )
}

@ main → i { ^ - + ( mix 1 2 ) ( mix 5 0 ) 19 }

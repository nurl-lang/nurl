// src/ops_int.nu — integer helpers the instruction table's semantics use.

// the low 32 bits, sign-extended and zero-extended
inline @ sx32 i x → i { ^ >> << x 32 32 }

inline @ zx32 i x → i { ^ & x 4294967295 }

// the low n bytes, zero-extended, as a signed or unsigned load gives them
@ extend i x i n b signed → i {
    ? | ! signed >= n 8 { ^ x } {}
    : i up - 64 * n 8
    ^ >> << x up up
}

// ── multiply high, divide ───────────────────────────────────────
// Division by zero gives all ones and leaves the dividend; the one signed
// overflow gives the dividend and leaves zero.

inline @ mulh_ss i x i y → i { ^ ( nurl_smulhi x y ) }

inline @ mulh_uu i x i y → i { ^ ( nurl_umulhi x y ) }

inline @ mulh_su i x i y → i { ^ - ( nurl_umulhi x y ) ? < x 0 y 0 }

: i INT_MIN - -9223372036854775807 1

@ div_s i x i y → i {
    ? == y 0 { ^ -1 } {}
    ? & == y -1 == x INT_MIN { ^ x } {}
    ^ / x y
}

@ rem_s i x i y → i {
    ? == y 0 { ^ x } {}
    ? == y -1 { ^ 0 } {}
    ^ % x y
}

@ div_u i x i y → i { ? == y 0 { ^ -1 } {} ^ # i / # u64 x # u64 y }

@ rem_u i x i y → i { ? == y 0 { ^ x } {} ^ # i % # u64 x # u64 y }

@ div_sw i x i y → i { ^ ( sx32 ( div_s ( sx32 x ) ( sx32 y ) ) ) }

@ rem_sw i x i y → i { ^ ( rem_s ( sx32 x ) ( sx32 y ) ) }

@ div_uw i x i y → i { ^ ( sx32 ( div_u ( zx32 x ) ( zx32 y ) ) ) }

@ rem_uw i x i y → i { ^ ( sx32 ( rem_u ( zx32 x ) ( zx32 y ) ) ) }

// a register as an AMO of 4 or 8 bytes compares and stores it
inline @ amo4 i x → i { ^ ( sx32 x ) }

inline @ amo8 i x → i { ^ x }

// a loaded floating-point value as its register holds it
inline @ box4 i x → i { ^ | -4294967296 & x 4294967295 }

inline @ box8 i x → i { ^ x }

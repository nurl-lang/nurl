// src/fp.nu — the floating-point instructions' operations, as the table
// names them: on register values, a binary32 one boxed in 64 bits.
//
// Each tries the host's unit first. Once the inexact flag is set and the
// rounding is to nearest-even, an ordinary result (finite, not zero, not
// near the subnormals) of the host's operation is the exact answer and
// leaves no flag that is not already set. Everything else goes to
// softfloat.nu.

$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`
$ `softfloat.nu`
$ `ops_int.nu`

: i BOX -4294967296

inline @ box32 i x → i { ^ | BOX & x 4294967295 }

// a register read as binary32: the canonical NaN unless it is boxed
inline @ unbox32 i x → i { ^ ? == & x BOX BOX & x 4294967295 2143289344 }

inline @ fp_easy Hart h i rm → b { ^ & == rm RM_RNE != & ( hg h H_FCSR ) FL_NX 0 }

// an exponent field that is neither subnormal, nor next to it, nor the last
inline @ f64_plain i r → b { ^ < # u64 - & >> r 52 2047 2 # u64 2045 }

inline @ f32_plain i r → b { ^ < # u64 - & >> r 23 255 2 # u64 253 }

// The rounding mode an instruction asks for, -1 when the unit is off or
// the mode is reserved.
inline @ fp_rm Hart h i field → i {
    ? == ( hg h H_FS ) 0 { ^ -1 } {}
    ? < field 5 { ^ field } {}
    ? != field 7 { ^ -1 } {}
    : i frm & >> ( hg h H_FCSR ) 5 7
    ^ ? < frm 5 frm -1
}

// ── binary64 ────────────────────────────────────────────────────

@ f64_add Hart h i rm i x i y → i {
    ? ( fp_easy h rm ) {
        : i r ( f64_to_bits + ( bits_to_f64 x ) ( bits_to_f64 y ) )
        ? ( f64_plain r ) { ^ r } {}
    } {}
    ^ ( sf_add h 52 rm x y F )
}

@ f64_sub Hart h i rm i x i y → i {
    ? ( fp_easy h rm ) {
        : i r ( f64_to_bits - ( bits_to_f64 x ) ( bits_to_f64 y ) )
        ? ( f64_plain r ) { ^ r } {}
    } {}
    ^ ( sf_add h 52 rm x y T )
}

@ f64_mul Hart h i rm i x i y → i {
    ? ( fp_easy h rm ) {
        : i r ( f64_to_bits * ( bits_to_f64 x ) ( bits_to_f64 y ) )
        ? ( f64_plain r ) { ^ r } {}
    } {}
    ^ ( sf_mul h 52 rm x y )
}

@ f64_div Hart h i rm i x i y → i {
    ? ( fp_easy h rm ) {
        : i r ( f64_to_bits / ( bits_to_f64 x ) ( bits_to_f64 y ) )
        ? ( f64_plain r ) { ^ r } {}
    } {}
    ^ ( sf_div h 52 rm x y )
}

@ f64_sqrt Hart h i rm i x → i {
    ? ( fp_easy h rm ) {
        : i r ( f64_to_bits ( sqrt ( bits_to_f64 x ) ) )
        ? ( f64_plain r ) { ^ r } {}
    } {}
    ^ ( sf_sqrt h 52 rm x )
}

@ f64_fma Hart h i rm i x i y i z i np i nz → i {
    ? ( fp_easy h rm ) {
        : i top - -9223372036854775807 1
        : i r ( f64_to_bits ( fma ( bits_to_f64 ? != np 0 ^^ x top x ) ( bits_to_f64 y ) ( bits_to_f64 ? != nz 0 ^^ z top z ) ) )
        ? ( f64_plain r ) { ^ r } {}
    } {}
    ^ ( sf_fma h 52 rm x y z != np 0 != nz 0 )
}

// one rounding, whatever the host's compiler makes of a * b + c
& `m` @ fma f x f y f z → f

inline @ f64_sgnj i x i y → i { ^ | & x 9223372036854775807 & y - -9223372036854775807 1 }

inline @ f64_sgnjn i x i y → i { ^ | & x 9223372036854775807 & ~ y - -9223372036854775807 1 }

inline @ f64_sgnjx i x i y → i { ^ ^^ x & y - -9223372036854775807 1 }

@ f64_min Hart h i x i y → i { ^ ( sf_minmax h 52 x y F ) }

@ f64_max Hart h i x i y → i { ^ ( sf_minmax h 52 x y T ) }

@ f64_eq Hart h i x i y → i { ^ ( sf_eq h 52 x y ) }

@ f64_lt Hart h i x i y → i { ^ ( sf_less h 52 x y F ) }

@ f64_le Hart h i x i y → i { ^ ( sf_less h 52 x y T ) }

@ f64_class i x → i { ^ ( sf_class 52 x ) }

@ f64_to_w Hart h i rm i x → i { ^ ( sf_to_int h 52 rm x 32 T ) }

@ f64_to_wu Hart h i rm i x → i { ^ ( sx32 ( sf_to_int h 52 rm x 32 F ) ) }

@ f64_to_l Hart h i rm i x → i { ^ ( sf_to_int h 52 rm x 64 T ) }

@ f64_to_lu Hart h i rm i x → i { ^ ( sf_to_int h 52 rm x 64 F ) }

@ f64_from_l Hart h i rm i x → i { ^ ( sf_from_int h 52 rm < x 0 ? < x 0 - 0 x x ) }

@ f64_from_lu Hart h i rm i x → i { ^ ( sf_from_int h 52 rm F x ) }

@ f64_from_w Hart h i rm i x → i { ^ ( f64_from_l h rm ( sx32 x ) ) }

@ f64_from_wu Hart h i rm i x → i { ^ ( f64_from_l h rm ( zx32 x ) ) }

@ f64_from_f32 Hart h i x → i { ^ ( sf_f64_from_f32 h ( unbox32 x ) ) }

// ── binary32 ────────────────────────────────────────────────────

@ f32_add Hart h i rm i x i y → i {
    : i p ( unbox32 x )
    : i q ( unbox32 y )
    ? ( fp_easy h rm ) {
        : i r ( f32_to_bits + ( bits_to_f32 p ) ( bits_to_f32 q ) )
        ? ( f32_plain r ) { ^ ( box32 r ) } {}
    } {}
    ^ ( box32 ( sf_add h 23 rm p q F ) )
}

@ f32_sub Hart h i rm i x i y → i {
    : i p ( unbox32 x )
    : i q ( unbox32 y )
    ? ( fp_easy h rm ) {
        : i r ( f32_to_bits - ( bits_to_f32 p ) ( bits_to_f32 q ) )
        ? ( f32_plain r ) { ^ ( box32 r ) } {}
    } {}
    ^ ( box32 ( sf_add h 23 rm p q T ) )
}

@ f32_mul Hart h i rm i x i y → i {
    : i p ( unbox32 x )
    : i q ( unbox32 y )
    ? ( fp_easy h rm ) {
        : i r ( f32_to_bits * ( bits_to_f32 p ) ( bits_to_f32 q ) )
        ? ( f32_plain r ) { ^ ( box32 r ) } {}
    } {}
    ^ ( box32 ( sf_mul h 23 rm p q ) )
}

@ f32_div Hart h i rm i x i y → i {
    : i p ( unbox32 x )
    : i q ( unbox32 y )
    ? ( fp_easy h rm ) {
        : i r ( f32_to_bits / ( bits_to_f32 p ) ( bits_to_f32 q ) )
        ? ( f32_plain r ) { ^ ( box32 r ) } {}
    } {}
    ^ ( box32 ( sf_div h 23 rm p q ) )
}

@ f32_sqrt Hart h i rm i x → i { ^ ( box32 ( sf_sqrt h 23 rm ( unbox32 x ) ) ) }

@ f32_fma Hart h i rm i x i y i z i np i nz → i {
    ^ ( box32 ( sf_fma h 23 rm ( unbox32 x ) ( unbox32 y ) ( unbox32 z ) != np 0 != nz 0 ) )
}

inline @ f32_sgnj i x i y → i { ^ ( box32 | & ( unbox32 x ) 2147483647 & ( unbox32 y ) 2147483648 ) }

inline @ f32_sgnjn i x i y → i { ^ ( box32 | & ( unbox32 x ) 2147483647 & ~ ( unbox32 y ) 2147483648 ) }

inline @ f32_sgnjx i x i y → i { ^ ( box32 ^^ ( unbox32 x ) & ( unbox32 y ) 2147483648 ) }

@ f32_min Hart h i x i y → i { ^ ( box32 ( sf_minmax h 23 ( unbox32 x ) ( unbox32 y ) F ) ) }

@ f32_max Hart h i x i y → i { ^ ( box32 ( sf_minmax h 23 ( unbox32 x ) ( unbox32 y ) T ) ) }

@ f32_eq Hart h i x i y → i { ^ ( sf_eq h 23 ( unbox32 x ) ( unbox32 y ) ) }

@ f32_lt Hart h i x i y → i { ^ ( sf_less h 23 ( unbox32 x ) ( unbox32 y ) F ) }

@ f32_le Hart h i x i y → i { ^ ( sf_less h 23 ( unbox32 x ) ( unbox32 y ) T ) }

@ f32_class i x → i { ^ ( sf_class 23 ( unbox32 x ) ) }

@ f32_to_w Hart h i rm i x → i { ^ ( sf_to_int h 23 rm ( unbox32 x ) 32 T ) }

@ f32_to_wu Hart h i rm i x → i { ^ ( sx32 ( sf_to_int h 23 rm ( unbox32 x ) 32 F ) ) }

@ f32_to_l Hart h i rm i x → i { ^ ( sf_to_int h 23 rm ( unbox32 x ) 64 T ) }

@ f32_to_lu Hart h i rm i x → i { ^ ( sf_to_int h 23 rm ( unbox32 x ) 64 F ) }

@ f32_from_l Hart h i rm i x → i { ^ ( box32 ( sf_from_int h 23 rm < x 0 ? < x 0 - 0 x x ) ) }

@ f32_from_lu Hart h i rm i x → i { ^ ( box32 ( sf_from_int h 23 rm F x ) ) }

@ f32_from_w Hart h i rm i x → i { ^ ( f32_from_l h rm ( sx32 x ) ) }

@ f32_from_wu Hart h i rm i x → i { ^ ( f32_from_l h rm ( zx32 x ) ) }

@ f32_from_f64 Hart h i rm i x → i { ^ ( box32 ( sf_f32_from_f64 h rm x ) ) }

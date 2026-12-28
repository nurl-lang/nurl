// src/vecint.nu — integer operations on vectors that interp.nu's executors do
// not have: saturating, halving and absolute-difference arithmetic, and the
// operations by element.
//
// vec_int takes the instruction word apart itself and answers F, with nothing
// changed, for a word it does not know. A lane is its bits, zero-extended.

$ `stdlib/core/vec.nu`
$ `cpu.nu`

inline @ vi_mask i eb → i { ^ ? == eb 64 -1 - << 1 eb 1 }

inline @ vi_sx i a i eb → i { ^ >> << a - 64 eb - 64 eb }

inline @ vi_ult i a i b → b { ^ < # u64 a # u64 b }

inline @ vi_max i eb → i { ^ # i >> # u64 -1 - 65 eb }

inline @ vi_min i eb → i { ^ - - 0 ( vi_max eb ) 1 }

inline @ vi_clamp i x i eb → i { ^ ? > x ( vi_max eb ) ( vi_max eb ) ? < x ( vi_min eb ) ( vi_min eb ) x }

// a and b are sign-extended
@ vi_sqadd i a i b i eb → i {
    : i s + a b
    ? < eb 64 { ^ ( vi_clamp s eb ) } {}
    ? < & ^^ a s ^^ b s 0 { ^ ? < a 0 ( vi_min 64 ) ( vi_max 64 ) } {}
    ^ s
}

@ vi_sqsub i a i b i eb → i {
    : i s - a b
    ? < eb 64 { ^ ( vi_clamp s eb ) } {}
    ? < & ^^ a b ^^ a s 0 { ^ ? < a 0 ( vi_min 64 ) ( vi_max 64 ) } {}
    ^ s
}

@ vi_uqadd i a i b i eb → i {
    : i s + a b
    ? < eb 64 { ^ ? > s ( vi_mask eb ) ( vi_mask eb ) s } {}
    ^ ? ( vi_ult s a ) -1 s
}

// the high half of twice the product of two signed lanes of 16 or 32 bits
@ vi_sqdmulh i a i b i eb b round → i {
    ^ ( vi_clamp >> + * a b ? round << 1 - eb 2 0 - eb 1 eb )
}

// twice the product, in lanes of twice the width
@ vi_sqdmull i a i b i eb → i {
    ? & == a ( vi_min eb ) == b a { ^ ( vi_max * 2 eb ) } {}
    ^ * 2 * a b
}

@ vi_pmul i a i b → i {
    : ~ i r 0
    : ~ i k 0
    ~ < k 8 {
        ? != & >> b k 1 0 { = r ^^ r << a k } {}
        = k + k 1
    }
    ^ r
}

@ vi_absdiff i a i b → i { ^ ? > a b - a b - b a }

@ vi_store inout Cpu c i rd ( Vec i ) r i eb → v {
    : ~ i lo 0
    : ~ i hi 0
    : i per / 64 eb
    : ~ i k 0
    ~ < k ( vec_len [i] r ) {
        : i x & ( vec_at [i] r k ) ( vi_mask eb )
        ? < k per { = lo | lo << x * k eb } { = hi | hi << x * - k per eb }
        = k + k 1
    }
    ( fp_set128 c rd lo hi )
}

// "three same"; a, b and the old lane d as they are extended by U
@ vi_three i opc i u i size i a i b i d i eb → i {
    ^ ?? opc {
        0 → >> + a b 1  // shadd uhadd
        1 → ? == u 0 ( vi_sqadd a b eb ) ( vi_uqadd a b eb )
        2 → >> + + a b 1 1  // srhadd urhadd
        4 → >> - a b 1  // shsub uhsub
        12 → ? > a b a b  // smax umax
        13 → ? < a b a b
        14 → ( vi_absdiff a b )
        15 → + d ( vi_absdiff a b )
        19 → ( vi_pmul a b )
        _ → ( vi_sqdmulh a b eb == u 1 )
    }
}

@ vi_three_same inout Cpu c i word → b {
    : i q & >> word 30 1
    : i u & >> word 29 1
    : i size & >> word 22 3
    : i opc & >> word 11 31
    : b known ?? opc {
        0 → != size 3
        1 → | != size 3 == q 1
        2 → != size 3
        4 → != size 3
        12 → != size 3
        13 → != size 3
        14 → != size 3
        15 → != size 3
        19 → & == u 1 == size 0
        22 → | == size 1 == size 2
        _ → F
    }
    ? ! known { ^ F } {}
    : i es << 1 size
    : i eb * 8 es
    : i rd & word 31
    : i rn & >> word 5 31
    : i rm & >> word 16 31
    // sqrdmulh has U set and signed lanes; so has uqadd unsigned ones at 64
    : b signed | == u 0 == opc 22
    : i lanes / * 8 + q 1 es
    : ( Vec i ) r ( vec_new [i] )
    : ~ i k 0
    ~ < k lanes {
        : i a ( fp_get_lane c rn k es )
        : i b ( fp_get_lane c rm k es )
        ( vec_push [i] r ( vi_three opc u size ? signed ( vi_sx a eb ) a ? signed ( vi_sx b eb ) b ( fp_get_lane c rd k es ) eb ) )
        = k + k 1
    }
    ( vi_store c rd r eb )
    ^ T
}

// ── two-register miscellaneous ──────────────────────────────────

// leading zeros, or with `sign` leading copies of the sign after it
@ vi_leading i a i eb b sign → i {
    : ~ i x a
    ? & sign < ( vi_sx a eb ) 0 { = x & ~ a ( vi_mask eb ) } {}
    : ~ i n 0
    ~ & < n eb == & >> x - - eb 1 n 1 0 { = n + n 1 }
    ^ ? sign - n 1 n
}

@ vi_rbit8 i a → i {
    : ~ i r 0
    : ~ i k 0
    ~ < k 8 {
        = r | << r 1 & >> a k 1
        = k + k 1
    }
    ^ r
}

// suqadd: a signed lane and an unsigned one; usqadd: the other way round
@ vi_mixed_add i d i a i u i eb → i {
    ? == u 0 {
        : i sd ( vi_sx d eb )
        ^ ? ( vi_ult - ( vi_max eb ) sd a ) ( vi_max eb ) + sd a
    } {}
    : i sa ( vi_sx a eb )
    ? >= sa 0 { ^ ( vi_uqadd d sa eb ) } {}
    ^ ? ( vi_ult d - 0 sa ) 0 + d sa
}

@ vi_misc_one i opc i u i a i d i eb → i {
    ^ ?? opc {
        3 → ( vi_mixed_add d a u eb )
        4 → ( vi_leading a eb == u 0 )
        5 → ( vi_rbit8 a )
        _ → {
            // sqabs and sqneg: the least value has no opposite
            : i s ( vi_sx a eb )
            ? & == u 0 >= s 0 s ? == s ( vi_min eb ) ( vi_max eb ) - 0 s
        }
    }
}

// halves of a wide lane, with saturation: sqxtn uqxtn sqxtun
@ vi_narrow i x i opc i u i eb → i {
    : i s ( vi_sx x * 2 eb )
    ? & == opc 20 == u 0 { ^ ( vi_clamp s eb ) } {}
    ? == opc 20 { ^ ? ( vi_ult ( vi_mask eb ) x ) ( vi_mask eb ) x } {}
    ^ ? < s 0 0 ? > s ( vi_mask eb ) ( vi_mask eb ) s
}

@ vi_misc inout Cpu c i word → b {
    : i q & >> word 30 1
    : i u & >> word 29 1
    : i size & >> word 22 3
    : i opc & >> word 12 31
    : i es << 1 size
    : i eb * 8 es
    : i rd & word 31
    : i rn & >> word 5 31
    : ( Vec i ) r ( vec_new [i] )
    : ~ i k 0
    ? | == opc 20 & == opc 18 == u 1 {
        ? == size 3 { ^ F } {}
        : i n / 8 es
        ~ < k n {
            ( vec_push [i] r ( vi_narrow ( fp_get_lane c rn k * 2 es ) opc u eb ) )
            = k + k 1
        }
        : i old ( fp_lo c rd )
        ( vi_store c rd r eb )
        ? == q 1 { ( fp_set128 c rd old ( fp_lo c rd ) ) } {}
        ^ T
    } {}
    ? & == opc 19 == u 1 {
        // shll: by the width of the lane
        ? == size 3 { ^ F } {}
        : i n / 8 es
        ~ < k n {
            ( vec_push [i] r << ( fp_get_lane c rn + k * q n es ) eb )
            = k + k 1
        }
        ( vi_store c rd r * 2 eb )
        ^ T
    } {}
    : b wide | != size 3 == q 1
    : b known ?? opc { 3 → wide 4 → != size 3 5 → & == u 1 == size 1 7 → wide _ → F }
    ? ! known { ^ F } {}
    // rbit works on bytes, whatever size says
    : i step ? == opc 5 1 es
    : i lanes / * 8 + q 1 step
    ~ < k lanes {
        ( vec_push [i] r ( vi_misc_one opc u ( fp_get_lane c rn k step ) ( fp_get_lane c rd k step ) * 8 step ) )
        = k + k 1
    }
    ( vi_store c rd r * 8 step )
    ^ T
}

// ── longer results: "three different" and by element ────────────

// kind 0 multiply, 1 multiply and add, 2 multiply and subtract; the products
// doubled and saturated when `sat`. a and b are extended, d is a wide lane.
@ vi_long i kind b sat i a i b i d i eb → i {
    ? ! sat { ^ ?? kind { 0 → * a b 1 → + d * a b _ → - d * a b } } {}
    : i p ( vi_sqdmull a b eb )
    : i wide ( vi_sx d * 2 eb )
    ^ ?? kind { 0 → p 1 → ( vi_sqadd wide p * 2 eb ) _ → ( vi_sqsub wide p * 2 eb ) }
}

@ vi_three_diff inout Cpu c i word → b {
    : i q & >> word 30 1
    : i u & >> word 29 1
    : i size & >> word 22 3
    : i opc & >> word 12 15
    : b doubling & == u 0 | == size 1 == size 2
    : b known ?? opc { 5 → != size 3 7 → != size 3 9 → doubling 10 → != size 3 11 → doubling 13 → doubling 14 → & == u 0 == size 0 _ → F }
    ? ! known { ^ F } {}
    : i es << 1 size
    : i eb * 8 es
    : i n / 8 es
    : i rd & word 31
    : i rn & >> word 5 31
    : i rm & >> word 16 31
    : ( Vec i ) r ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        : i at + k * q n
        : ~ i a ( fp_get_lane c rn at es )
        : ~ i b ( fp_get_lane c rm at es )
        ? & == u 0 != opc 14 { = a ( vi_sx a eb ) = b ( vi_sx b eb ) } {}
        : i d ( fp_get_lane c rd k * 2 es )
        ( vec_push [i] r ?? opc {
            5 → + d ( vi_absdiff a b )
            7 → ( vi_absdiff a b )
            9 → ( vi_long 1 T a b d eb )
            10 → ( vi_long 2 F a b d eb )
            11 → ( vi_long 2 T a b d eb )
            13 → ( vi_long 0 T a b d eb )
            _ → ( vi_pmul a b )
        } )
        = k + k 1
    }
    ( vi_store c rd r * 2 eb )
    ^ T
}

@ vi_element inout Cpu c i word → b {
    : i q & >> word 30 1
    : i u & >> word 29 1
    : i size & >> word 22 3
    : i opc & >> word 12 15
    ? | == size 0 == size 3 { ^ F } {}
    : b known ?? opc {
        0 → == u 1  // mla
        4 → == u 1  // mls
        8 → == u 0  // mul
        2 → T  // smlal umlal
        6 → T  // smlsl umlsl
        10 → T  // smull umull
        3 → == u 0  // sqdmlal
        7 → == u 0  // sqdmlsl
        11 → == u 0  // sqdmull
        12 → == u 0  // sqdmulh
        13 → == u 0  // sqrdmulh
        _ → F
    }
    ? ! known { ^ F } {}
    : i es << 1 size
    : i eb * 8 es
    : i h & >> word 11 1
    : i l & >> word 21 1
    : i mbit & >> word 20 1
    : i rd & word 31
    : i rn & >> word 5 31
    : i rm ? == size 1 & >> word 16 15 & >> word 16 31
    : i index ? == size 1 | | << h 2 << l 1 mbit | << h 1 l
    : i raw ( fp_get_lane c rm index es )
    : i y ? == u 0 ( vi_sx raw eb ) raw
    : b long | | == & opc 3 2 == & opc 3 3 F
    : i n / 8 es
    : i lanes ? long n * n + q 1
    : ( Vec i ) r ( vec_new [i] )
    : ~ i k 0
    ~ < k lanes {
        : i at ? long + k * q n k
        : i one ( fp_get_lane c rn at es )
        : i a ? == u 0 ( vi_sx one eb ) one
        : i d ( fp_get_lane c rd k ? long * 2 es es )
        ( vec_push [i] r ?? opc {
            0 → + d * a y
            4 → - d * a y
            8 → * a y
            12 → ( vi_sqdmulh a y eb F )
            13 → ( vi_sqdmulh a y eb T )
            _ → ( vi_long ?? >> opc 2 { 0 → 1 1 → 2 _ → 0 } == & opc 1 1 a y d eb )
        } )
        = k + k 1
    }
    ( vi_store c rd r ? long * 2 eb eb )
    ^ T
}

@ vec_int inout Cpu c i word → b {
    ? == & >> word 24 1 1 { ^ ( vi_element c word ) } {}
    ? == & >> word 10 1 1 { ^ ( vi_three_same c word ) } {}
    ? == & >> word 11 1 0 { ^ ( vi_three_diff c word ) } {}
    ^ ( vi_misc c word )
}

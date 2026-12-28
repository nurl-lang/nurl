// src/fpexec.nu — the floating-point instructions, scalar and vector.
//
// fp_scalar and fp_vector take the instruction word apart themselves: a row of
// the table names an encoding class, and the class's fields say the rest. Each
// answers F for a word it does not know, and has changed nothing then.
//
// Half precision is a format to convert from and to, as in Armv8.0; what came
// later is not here.

$ `stdlib/core/vec.nu`
$ `cpu.nu`
$ `fpu.nu`

inline @ bits_at i word i low i n → i { ^ & >> word low - << 1 n 1 }

inline @ fp_get Cpu c i r i es → i {
    : i v ( fp_lo c r )
    ^ ? == es 8 v & v 0xFFFFFFFF
}

inline @ fp_put inout Cpu c i r i x i es → v {
    ? == es 8 { ( fp_set_d c r x ) } { ( fp_set_s c r x ) }
}

// the 8-bit immediate of fmov: sign, three bits of exponent, four of fraction
@ fp_imm8 i m i es → i {
    : i b6 & >> m 6 1
    : i exp | ? == b6 0 1024 1020 & >> m 4 3
    : i x | | << >> m 7 63 << exp 52 << & m 15 48
    ^ ? == es 8 x ( fp_narrow x )
}

// the order of two values as flags: n z c v
inline @ fp_flags i order → i {
    ^ ?? order {
        0 → | FLAG_C FLAG_V
        1 → FLAG_N
        2 → | FLAG_Z FLAG_C
        _ → FLAG_C
    }
}

// which way frint and fcvt round, by their two bits of rmode
inline @ fp_mode i bits → i {
    ^ ?? bits { 0 → FP_TIES_EVEN 1 → FP_UP 2 → FP_DOWN _ → FP_TO_ZERO }
}

// fmul fdiv fadd fsub fmax fmin fmaxnm fminnm fnmul, as they are numbered
@ fp_two i op i a i b i es → i {
    ^ ?? op {
        0 → ( fp_mul a b es )
        1 → ( fp_div a b es )
        2 → ( fp_add a b es )
        3 → ( fp_sub a b es )
        4 → ( fp_max a b es )
        5 → ( fp_min a b es )
        6 → ( fp_maxnm a b es F )
        7 → ( fp_maxnm a b es T )
        _ → ( fp_neg ( fp_mul a b es ) es )
    }
}

@ fp_scalar inout Cpu c i word → b {
    : i rd & word 31
    : i rn ( bits_at word 5 5 )
    : i rm ( bits_at word 16 5 )
    : i type ( bits_at word 22 2 )
    ? > type 1 { ^ F } {}
    : i es ? == type 1 8 4
    ? == ( bits_at word 24 5 ) 31 {
        // fmadd fmsub fnmadd fnmsub
        : i neg ( bits_at word 21 1 )
        : ~ i a ( fp_get c rn es )
        : ~ i z ( fp_get c ( bits_at word 10 5 ) es )
        ? != neg 0 { = z ( fp_neg z es ) } {}
        ? != neg ( bits_at word 15 1 ) { = a ( fp_neg a es ) } {}
        ( fp_put c rd ( fp_muladd z a ( fp_get c rm es ) es ) es )
        ^ T
    } {}
    ? == ( bits_at word 21 1 ) 0 {
        // between a general register and fixed point
        : i sf ( bits_at word 31 1 )
        : i frac - 64 ( bits_at word 10 6 )
        ? & == sf 0 > frac 32 { ^ F } {}
        : i op ( bits_at word 16 5 )
        : b unsigned == & op 1 1
        ?? op {
            24 → {}
            25 → {}
            2 → {}
            3 → {}
            _ → { ^ F }
        }
        ? >= op 24 {
            ( cpu_wz c rd ( fp_to_int ( fp_get c rn es ) es FP_TO_ZERO unsigned ? == sf 1 64 32 frac ) )
        } {
            : ~ i n ( cpu_rz c rn )
            ? == sf 0 { = n ? unsigned & n 0xFFFFFFFF >> << n 32 32 } {}
            ( fp_put c rd ( fp_from_int n unsigned es frac ) es )
        }
        ^ T
    } {}
    ?? ( bits_at word 10 2 ) {
        1 → {
            // fccmp
            ? ( cond_holds . c nzcv ( bits_at word 12 4 ) ) {
                = . c nzcv ( fp_flags ( fp_order ( fp_get c rn es ) ( fp_get c rm es ) es ) )
            } { = . c nzcv << & word 15 28 }
            ^ T
        }
        2 → {
            : i op ( bits_at word 12 4 )
            ? > op 8 { ^ F } {}
            ( fp_put c rd ( fp_two op ( fp_get c rn es ) ( fp_get c rm es ) es ) es )
            ^ T
        }
        3 → {
            ( fp_put c rd ( fp_get c ? ( cond_holds . c nzcv ( bits_at word 12 4 ) ) rn rm es ) es )
            ^ T
        }
        _ → {}
    }
    ? == ( bits_at word 12 1 ) 1 {
        ? != ( bits_at word 5 5 ) 0 { ^ F } {}
        ( fp_put c rd ( fp_imm8 ( bits_at word 13 8 ) es ) es )
        ^ T
    } {}
    ? == ( bits_at word 13 1 ) 1 {
        // fcmp and fcmpe, with a register or with 0
        ? != & word 7 0 { ^ F } {}
        : b zero == ( bits_at word 3 1 ) 1
        = . c nzcv ( fp_flags ( fp_order ( fp_get c rn es ) ? zero 0 ( fp_get c rm es ) es ) )
        ^ T
    } {}
    ? == ( bits_at word 14 1 ) 1 {
        // one source
        : i op ( bits_at word 15 6 )
        : i a ( fp_get c rn es )
        ?? op {
            0 → { ( fp_put c rd a es ) ^ T }
            1 → { ( fp_put c rd ( fp_abs a es ) es ) ^ T }
            2 → { ( fp_put c rd ( fp_neg a es ) es ) ^ T }
            3 → { ( fp_put c rd ( fp_sqrt a es ) es ) ^ T }
            _ → {}
        }
        : i mode ?? op {
            8 → FP_TIES_EVEN
            9 → FP_UP
            10 → FP_DOWN
            11 → FP_TO_ZERO
            12 → FP_TIES_AWAY
            14 → FP_TIES_EVEN
            15 → FP_TIES_EVEN
            _ → -1
        }
        ? < mode 0 { ^ F } {}
        ( fp_put c rd ( fp_rint a es mode ) es )
        ^ T
    } {}
    // to an integer in a general register; the other way is ex_icvt's
    : i op ( bits_at word 16 3 )
    : i rmode ( bits_at word 19 2 )
    ? & > op 1 | != rmode 0 & != op 4 != op 5 { ^ F } {}
    ( cpu_wz c rd ( fp_to_int ( fp_get c rn es ) es ? > op 1 FP_TIES_AWAY ( fp_mode rmode ) == & op 1 1 ? == ( bits_at word 31 1 ) 1 64 32 0 ) )
    ^ T
}

// ── vectors ─────────────────────────────────────────────────────

inline @ fp_true i es → i { ^ ? == es 8 -1 0xFFFFFFFF }

// The operations of "three same" on one lane, by U, bit 23 and opcode; -1 for
// none. Pairwise ones have 32 added.
@ fp_three_kind i u i a i opc → i {
    ^ ?? | | << u 6 << a 5 - opc 24 {
        0 → 6  // fmaxnm
        32 → 7  // fminnm
        64 → 38  // fmaxnmp
        96 → 39
        1 → 9  // fmla
        33 → 10  // fmls
        2 → 2  // fadd
        34 → 3  // fsub
        66 → 34  // faddp
        98 → 11  // fabd
        3 → 12  // fmulx
        67 → 0  // fmul
        4 → 13  // fcmeq
        68 → 14  // fcmge
        100 → 15  // fcmgt
        69 → 16  // facge
        101 → 17  // facgt
        6 → 4  // fmax
        38 → 5  // fmin
        70 → 36  // fmaxp
        102 → 37
        7 → 18  // frecps
        39 → 19  // frsqrts
        71 → 1  // fdiv
        _ → -1
    }
}

@ fp_three i kind i d i a i b i es → i {
    ? < kind 8 { ^ ( fp_two kind a b es ) } {}
    ^ ?? kind {
        9 → ( fp_muladd d a b es )
        10 → ( fp_muladd d ( fp_neg a es ) b es )
        11 → ( fp_abs ( fp_sub a b es ) es )
        12 → ( fp_mulx a b es )
        13 → ? == ( fp_order a b es ) 2 ( fp_true es ) 0
        14 → ? >= ( fp_order a b es ) 2 ( fp_true es ) 0
        15 → ? == ( fp_order a b es ) 3 ( fp_true es ) 0
        16 → ? >= ( fp_order ( fp_abs a es ) ( fp_abs b es ) es ) 2 ( fp_true es ) 0
        17 → ? == ( fp_order ( fp_abs a es ) ( fp_abs b es ) es ) 3 ( fp_true es ) 0
        18 → ( fp_recps a b es )
        _ → ( fp_rsqrts a b es )
    }
}

inline @ lane_of i lo i hi i k i es → i {
    ? == es 8 { ^ ? == k 0 lo hi } {}
    ^ & >> ? < k 2 lo hi * 32 & k 1 0xFFFFFFFF
}

// `lanes` results of es bytes each into rd, the rest of it zero
@ fp_put_lanes inout Cpu c i rd ( Vec i ) r i lanes i es → v {
    ? == es 8 {
        ( fp_set128 c rd ( vec_at [i] r 0 ) ? > lanes 1 ( vec_at [i] r 1 ) 0 )
        ^ v
    } {}
    : i lo | ( vec_at [i] r 0 ) ? > lanes 1 << ( vec_at [i] r 1 ) 32 0
    ( fp_set128 c rd lo ? > lanes 2 | ( vec_at [i] r 2 ) << ( vec_at [i] r 3 ) 32 0 )
}

@ fp_vec_three inout Cpu c i word i lanes i es → b {
    : i kind ( fp_three_kind ( bits_at word 29 1 ) ( bits_at word 23 1 ) ( bits_at word 11 5 ) )
    ? < kind 0 { ^ F } {}
    : b scalar == ( bits_at word 28 1 ) 1
    // alone there are fabd, fmulx, the comparisons and Newton's steps
    ? & scalar | < kind 11 > kind 19 { ^ F } {}
    : i rd & word 31
    : i alo ( fp_lo c ( bits_at word 5 5 ) )
    : i ahi ( fp_hi c ( bits_at word 5 5 ) )
    : i blo ( fp_lo c ( bits_at word 16 5 ) )
    : i bhi ( fp_hi c ( bits_at word 16 5 ) )
    : ( Vec i ) r ( vec_new [i] )
    : ~ i k 0
    ~ < k lanes {
        ? >= kind 32 {
            // neighbours of the first operand, then of the second
            : i half / lanes 2
            : b first < k half
            : i at * 2 ? first k - k half
            : i lo ? first alo blo
            : i hi ? first ahi bhi
            ( vec_push [i] r ( fp_two - kind 32 ( lane_of lo hi at es ) ( lane_of lo hi + at 1 es ) es ) )
        } {
            ( vec_push [i] r ( fp_three kind ( lane_of ( fp_lo c rd ) ( fp_hi c rd ) k es ) ( lane_of alo ahi k es ) ( lane_of blo bhi k es ) es ) )
        }
        = k + k 1
    }
    ( fp_put_lanes c rd r lanes es )
    ^ T
}

@ fp_one i kind i a i es → i {
    ^ ?? kind {
        12 → ? == ( fp_order a 0 es ) 3 ( fp_true es ) 0
        13 → ? == ( fp_order a 0 es ) 2 ( fp_true es ) 0
        14 → ? == ( fp_order a 0 es ) 1 ( fp_true es ) 0
        15 → ( fp_abs a es )
        44 → ? >= ( fp_order a 0 es ) 2 ( fp_true es ) 0
        45 → {
            : i o ( fp_order a 0 es )
            ? | == o 1 == o 2 ( fp_true es ) 0
        }
        47 → ( fp_neg a es )
        61 → ( fp_rsqrte a es )
        29 → ( fp_recpe a es )
        _ → ( fp_sqrt a es )
    }
}

// two-register miscellaneous
@ fp_vec_misc inout Cpu c i word i lanes i es → b {
    : i u ( bits_at word 29 1 )
    : i a ( bits_at word 23 1 )
    : i opc ( bits_at word 12 5 )
    : b scalar == ( bits_at word 28 1 ) 1
    : i rd & word 31
    : i lo ( fp_lo c ( bits_at word 5 5 ) )
    : i hi ( fp_hi c ( bits_at word 5 5 ) )
    : b upper == ( bits_at word 30 1 ) 1
    : ( Vec i ) r ( vec_new [i] )
    ? & & & | == opc 22 == opc 23 == a 0 == u 0 & == es 4 ! scalar {
        // fcvtn and fcvtl between binary32 and binary16
        ? == opc 22 {
            : i two | ( fp_half & lo 0xFFFFFFFF ) << ( fp_half & >> lo 32 0xFFFFFFFF ) 16
            : i four | two << | ( fp_half & hi 0xFFFFFFFF ) << ( fp_half & >> hi 32 0xFFFFFFFF ) 16 32
            ? upper { ( fp_set128 c rd ( fp_lo c rd ) four ) } { ( fp_set128 c rd four 0 ) }
            ^ T
        } {}
        : i x ? upper hi lo
        : i first | ( fp_half_widen & x 65535 ) << ( fp_half_widen & >> x 16 65535 ) 32
        ( fp_set128 c rd first | ( fp_half_widen & >> x 32 65535 ) << ( fp_half_widen & >> x 48 65535 ) 32 )
        ^ T
    } {}
    ? & == opc 22 == a 0 {
        // fcvtn: into the lower half, or with Q the upper one; fcvtxn
        ? | == es 4 & scalar == u 0 { ^ F } {}
        : i x ? == u 0 ( fp_narrow lo ) ( fp_narrow_odd lo )
        ? scalar { ( fp_set_s c rd x ) ^ T } {}
        : i two | x << ? == u 0 ( fp_narrow hi ) ( fp_narrow_odd hi ) 32
        ? upper { ( fp_set128 c rd ( fp_lo c rd ) two ) } { ( fp_set128 c rd two 0 ) }
        ^ T
    } {}
    ? & & == opc 23 == a 0 == u 0 {
        ? | scalar == es 4 { ^ F } {}
        : i x ? upper hi lo
        ( fp_set128 c rd ( fp_widen & x 0xFFFFFFFF ) ( fp_widen & >> x 32 0xFFFFFFFF ) )
        ^ T
    } {}
    // what it is, and for the conversions how to round
    : ~ i kind -1
    : ~ i mode -1
    : ~ b round F
    : ~ b from F
    ?? opc {
        12 → { ? == a 1 { = kind ? == u 0 12 44 } {} }
        13 → { ? == a 1 { = kind ? == u 0 13 45 } {} }
        14 → { ? & == a 1 == u 0 { = kind 14 } {} }
        15 → { ? & == a 1 ! scalar { = kind ? == u 0 15 47 } {} }
        24 → { = round T ? == u 0 { = mode ? == a 0 FP_TIES_EVEN FP_UP } { ? == a 0 { = mode FP_TIES_AWAY } {} } }
        25 → { = round T = mode ? == u 0 ? == a 0 FP_DOWN FP_TO_ZERO FP_TIES_EVEN }
        26 → { = mode ? == a 0 FP_TIES_EVEN FP_UP }
        27 → { = mode ? == a 0 FP_DOWN FP_TO_ZERO }
        28 → { ? == a 0 { = mode FP_TIES_AWAY } {} }
        29 → { ? == a 1 { = kind ? == u 0 29 61 } { = from T } }
        31 → {
            ? & & == a 1 == u 1 ! scalar { = kind 63 } {}
            // frecpx
            ? & & == a 1 == u 0 scalar {
                ( fp_put c rd ( fp_recpx ( lane_of lo hi 0 es ) es ) es )
                ^ T
            } {}
        }
        _ → {}
    }
    ? & round scalar { ^ F } {}
    ? & & < kind 0 < mode 0 ! from {
        // urecpe and ursqrte are integer estimates, on 32 bits only
        ? | | | != opc 28 == a 0 scalar == es 8 { ^ F } {}
        : ~ i k 0
        ~ < k lanes {
            ( vec_push [i] r ( int_estimate ( lane_of lo hi k 4 ) u ) )
            = k + k 1
        }
        ( fp_put_lanes c rd r lanes 4 )
        ^ T
    } {}
    : ~ i k 0
    ~ < k lanes {
        : i x ( lane_of lo hi k es )
        ( vec_push [i] r ? >= kind 0 ( fp_one kind x es ) ? round ( fp_rint x es mode ) ? from ( fp_from_int ( lane_int x u es ) == u 1 es 0 ) ( fp_to_int x es mode == u 1 * es 8 0 ) )
        = k + k 1
    }
    ( fp_put_lanes c rd r lanes es )
    ^ T
}

inline @ lane_int i x i u i es → i { ^ ? | == es 8 == u 1 x >> << x 32 32 }

@ int_estimate i x i u → i {
    ? == u 0 {
        ? < x 0x80000000 { ^ 0xFFFFFFFF } {}
        ^ << ( recip_estimate >> x 23 ) 23
    } {}
    ? < x 0x40000000 { ^ 0xFFFFFFFF } {}
    ^ << ( rsqrt_estimate >> x 23 ) 23
}

// one operand of the second register for all lanes
@ fp_vec_element inout Cpu c i word i lanes i es → b {
    : i u ( bits_at word 29 1 )
    : i kind ?? | << u 4 ( bits_at word 12 4 ) { 1 → 9 5 → 10 9 → 0 25 → 12 _ → -1 }
    ? < kind 0 { ^ F } {}
    // which lane: H and L, or H alone, and then L is 0
    : i h ( bits_at word 11 1 )
    : i l ( bits_at word 21 1 )
    ? & == es 8 == l 1 { ^ F } {}
    : i rm ( bits_at word 16 5 )
    : i y ( lane_of ( fp_lo c rm ) ( fp_hi c rm ) ? == es 8 h | << h 1 l es )
    : i rd & word 31
    : i lo ( fp_lo c ( bits_at word 5 5 ) )
    : i hi ( fp_hi c ( bits_at word 5 5 ) )
    : ( Vec i ) r ( vec_new [i] )
    : ~ i k 0
    ~ < k lanes {
        ( vec_push [i] r ( fp_three kind ( lane_of ( fp_lo c rd ) ( fp_hi c rd ) k es ) ( lane_of lo hi k es ) y es ) )
        = k + k 1
    }
    ( fp_put_lanes c rd r lanes es )
    ^ T
}

// scvtf, ucvtf, fcvtzs and fcvtzu with some bits behind the point
@ fp_vec_fixed inout Cpu c i word → b {
    : i value ( bits_at word 16 7 )
    ? < value 32 { ^ F } {}
    : i es ? >= value 64 8 4
    : i frac - * 16 es value
    : b scalar == ( bits_at word 28 1 ) 1
    : i q ( bits_at word 30 1 )
    ? & & == es 8 == q 0 ! scalar { ^ F } {}
    : i lanes ? scalar 1 / * 8 + q 1 es
    : i u ( bits_at word 29 1 )
    : b to == ( bits_at word 11 5 ) 31
    : i lo ( fp_lo c ( bits_at word 5 5 ) )
    : i hi ( fp_hi c ( bits_at word 5 5 ) )
    : ( Vec i ) r ( vec_new [i] )
    : ~ i k 0
    ~ < k lanes {
        : i x ( lane_of lo hi k es )
        ( vec_push [i] r ? to ( fp_to_int x es FP_TO_ZERO == u 1 * es 8 frac ) ( fp_from_int ( lane_int x u es ) == u 1 es frac ) )
        = k + k 1
    }
    ( fp_put_lanes c & word 31 r lanes es )
    ^ T
}

// fmov of an 8-bit immediate into every lane
@ fp_vec_imm inout Cpu c i word → b {
    : i q ( bits_at word 30 1 )
    : i es ? == ( bits_at word 29 1 ) 1 8 4
    ? | & == es 8 == q 0 != ( bits_at word 11 1 ) 0 { ^ F } {}
    : i x ( fp_imm8 | << ( bits_at word 16 3 ) 5 ( bits_at word 5 5 ) es )
    : i both ? == es 8 x | x << x 32
    ( fp_set128 c & word 31 both ? == q 1 both 0 )
    ^ T
}

// The lanes of the class's words: bit 22 says binary64, Q (or the scalar form)
// how many. 0 for a reserved combination.
@ fp_lanes i word → i {
    : i es ? == ( bits_at word 22 1 ) 1 8 4
    ? == ( bits_at word 28 1 ) 1 { ^ 1 } {}
    : i q ( bits_at word 30 1 )
    ? & == es 8 == q 0 { ^ 0 } {}
    ^ / * 8 + q 1 es
}

// what of "three same", "two-register miscellaneous" and "by element" is
// floating point
@ fp_vector inout Cpu c i word → b {
    : i opc ( bits_at word 12 5 )
    // fcvtn and fcvtl take their Q for which half it is
    : b half & & == ( bits_at word 24 1 ) 0 == ( bits_at word 10 2 ) 2 | == opc 22 == opc 23
    : i lanes ? half 2 ( fp_lanes word )
    ? == lanes 0 { ^ F } {}
    : i es ? == ( bits_at word 22 1 ) 1 8 4
    ? == ( bits_at word 24 1 ) 1 {
        ? == ( bits_at word 23 1 ) 0 { ^ F } {}
        ^ ( fp_vec_element c word lanes es )
    } {}
    ? == ( bits_at word 10 1 ) 1 { ^ ( fp_vec_three c word lanes es ) } {}
    // "three different" has nothing in floating point
    ? == ( bits_at word 11 1 ) 0 { ^ F } {}
    ^ ( fp_vec_misc c word lanes es )
}

// one lane out of a whole register, or out of a pair: fmaxv and its like,
// faddp and its like
@ fp_reduce inout Cpu c i word → b {
    : i opc ( bits_at word 12 5 )
    : i a ( bits_at word 23 1 )
    : b pair == ( bits_at word 28 1 ) 1
    : i es ? == ( bits_at word 22 1 ) 1 8 4
    : i op ?? opc { 12 → + 6 a 15 → + 4 a 13 → ? & pair == a 0 2 -1 _ → -1 }
    ? | | < op 0 == ( bits_at word 29 1 ) 0 & ! pair | == es 8 == ( bits_at word 30 1 ) 0 { ^ F } {}
    : i lo ( fp_lo c ( bits_at word 5 5 ) )
    : i hi ( fp_hi c ( bits_at word 5 5 ) )
    : ~ i r ( fp_two op ( lane_of lo hi 0 es ) ( lane_of lo hi 1 es ) es )
    ? ! pair { = r ( fp_two op r ( fp_two op ( lane_of lo hi 2 es ) ( lane_of lo hi 3 es ) es ) es ) } {}
    ( fp_put c & word 31 r es )
    ^ T
}

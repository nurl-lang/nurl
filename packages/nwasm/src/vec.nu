// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// vec.nu — the 128-bit vector instructions in x86-64 machine code, for both
// JIT tiers. Every instruction is the VEX form, so the code needs an
// x86-64-v3 CPU (AVX2, 2013): on an older one a function with vectors runs in
// the interpreter (simd.nu).
//
// A tier hands over places; the code comes back in `o`, with a list of the
// spots that read a literal. A place is an xmm register (0 … 15), or memory:
// a frame slot, linear memory or a literal. Everything an instruction needs
// beside its operands and its result are t0 and t1, which hold no operand,
// and for a first operand that is not in a register, t0 or `la` / `lb`.

$ `stdlib/core/vec.nu`
$ `simd.nu`

: Vx {
    ( Vec u ) o  // the code
    ( Vec i ) lit  // the literals, two words each …
    ( Vec i ) at  // … the disp32 fields that name one …
    ( Vec i ) which  // … and which: number | bytes behind the field << 32
    i t0
    i t1
    i la  // registers for a first and a second operand that sit in memory
    i lb
}

@ vx_new i t0 i t1 i la i lb → Vx { ^ @ Vx { ( vec_new [u] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) t0 t1 la lb } }

@ vx_clear inout Vx x → v {
    ( vec_clear [u] . x o ) ( vec_clear [i] . x lit ) ( vec_clear [i] . x at ) ( vec_clear [i] . x which )
}

// ── places ──────────────────────────────────────────────────────
@ vx_isreg i p → b { ^ < p 16 }

// [rbx + disp]: a frame slot
@ vx_frame i disp → i { ^ | << 1 40 disp }

// [r11 + idx + disp]: linear memory
@ vx_linear i idx i disp → i { ^ | | << 2 40 << idx 32 & disp 4294967295 }

// a literal of 16 bytes
@ vx_lit inout Vx x i lo i hi → i {
    : i n ( vec_len [i] . x lit )
    : ~ i k 0
    ~ < k n {
        ? & == lo ( vec_at [i] . x lit k ) == hi ( vec_at [i] . x lit + k 1 ) { ^ | << 3 40 >> k 1 } {}
        = k + k 2
    }
    ( vec_push [i] . x lit lo ) ( vec_push [i] . x lit hi )
    ^ | << 3 40 >> n 1
}

// ── encoding ────────────────────────────────────────────────────
@ __xb inout Vx x i by → v { ( vec_push [u] . x o # u & by 255 ) }

@ __xd inout Vx x i d → v { ( __xb x d ) ( __xb x >> d 8 ) ( __xb x >> d 16 ) ( __xb x >> d 24 ) }

// pp: 0 none, 1 = 66, 2 = F3, 3 = F2; map: 1 = 0F, 2 = 0F38, 3 = 0F3A
@ vx_66 → i { ^ 1 }

@ __vex inout Vx x i pp i map i w i reg i vv i ix i base → v {
    : i r ^^ 1 & >> reg 3 1
    : i xx ^^ 1 & >> ix 3 1
    : i bb ^^ 1 & >> base 3 1
    : i low | << ^^ 15 & vv 15 3 pp
    ? & & == map 1 == w 0 == 3 + xx * 2 bb {
        ( __xb x 197 ) ( __xb x | << r 7 low )
    } {
        ( __xb x 196 ) ( __xb x | | | << r 7 << xx 6 << bb 5 map ) ( __xb x | << w 7 low )
    }
}

// op reg, vv, rm; vv = 0 when the form has none. `tail` bytes follow (an
// immediate): a literal's address counts from behind them.
@ __ins inout Vx x i pp i map i w i op i reg i vv i rm i tail → v {
    : i r3 << & reg 7 3
    ? < rm 16 {
        ( __vex x pp map w reg vv 0 rm ) ( __xb x op ) ( __xb x | | 192 r3 & rm 7 ) ^ v
    } {}
    : i kind >> rm 40
    ? == kind 1 {
        : i disp & rm 4294967295
        ( __vex x pp map w reg vv 0 3 ) ( __xb x op )
        ? < disp 128 { ( __xb x | | 64 r3 3 ) ( __xb x disp ) } { ( __xb x | | 128 r3 3 ) ( __xd x disp ) }
        ^ v
    } {}
    ? == kind 2 {
        : i ix & >> rm 32 15
        ( __vex x pp map w reg vv ix 11 ) ( __xb x op )
        : i d >> << rm 32 32
        : i sib | << & ix 7 3 3
        ? == d 0 { ( __xb x | r3 4 ) ( __xb x sib ) ^ v } {}
        ? & >= d -128 < d 128 { ( __xb x | | 64 r3 4 ) ( __xb x sib ) ( __xb x d ) } { ( __xb x | | 128 r3 4 ) ( __xb x sib ) ( __xd x d ) }
        ^ v
    } {}
    ( __vex x pp map w reg vv 0 0 ) ( __xb x op ) ( __xb x | r3 5 )
    ( vec_push [i] . x at ( vec_len [u] . x o ) )
    ( vec_push [i] . x which | << tail 32 & rm 4294967295 )
    ( __xd x 0 )
}

// the common shapes: 66-prefixed integer forms of map 0F, 0F38
@ __i1 inout Vx x i op i d i a i s2 → v { ( __ins x 1 1 0 op d a s2 0 ) }

@ __i2 inout Vx x i op i d i a i s2 → v { ( __ins x 1 2 0 op d a s2 0 ) }

: ~ i g_vxv4 -1

// Has the CPU x86-64-v4 (NURL_CPU_V4=0 takes it away)? Of AVX-512 the code
// uses what it has for 128 bits and AVX2 has not.
@ vx_v4 → b {
    ? < g_vxv4 0 { = g_vxv4 ? != 0 # i ( nurl_cpu_x86_v4 ) 1 0 } {}
    ^ == g_vxv4 1
}

// vpmullq d, a, b0 (AVX-512 DQ and VL), all in xmm0..15: EVEX with every
// extension bit off
@ __vpmullq inout Vx x i d i a i b0 → v {
    ( __xb x 98 )
    ( __xb x | | | << ^^ & >> d 3 1 1 7 64 << ^^ & >> b0 3 1 1 5 18 )  // R X B R', map 0F38
    ( __xb x | 133 << ^^ a 15 3 )  // W1, vvvv, 66
    ( __xb x 8 )  // 128 bits, V', no mask
    ( __xb x 64 )
    ( __xb x | | 192 << & d 7 3 & b0 7 )
}

@ __imm inout Vx x i pp i map i w i op i d i a i s2 i k → v { ( __ins x pp map w op d a s2 1 ) ( __xb x k ) }

// a shift by a constant: 71 / 72 / 73 with the operation in reg
@ __shk inout Vx x i op i ext i d i a i k → v { ( __ins x 1 1 0 op ext d a 1 ) ( __xb x k ) }

@ __ones inout Vx x i d → v { ( __i1 x 118 d d d ) }  // pcmpeqd

@ __zero inout Vx x i d → v { ( __i1 x 239 d d d ) }  // pxor

// d ← place
@ vx_load inout Vx x i d i p → v {
    ? == d p { ^ v } {}
    ? == >> p 40 3 {
        : i k * 2 & p 4294967295
        : i lo ( vec_at [i] . x lit k )
        : i hi ( vec_at [i] . x lit + k 1 )
        ? & == lo 0 == hi 0 { ( __zero x d ) ^ v } {}
        ? & == lo -1 == hi -1 { ( __ones x d ) ^ v } {}
    } {}
    // movaps between registers, movups from memory; store form when that is shorter
    ? & & < p 16 >= p 8 < d 8 { ( __ins x 0 1 0 41 p 0 d 0 ) ^ v } {}
    ( __ins x 0 1 0 ? < p 16 40 16 d 0 p 0 )
}

// place ← s
@ vx_store inout Vx x i p i s → v { ? < p 16 { ( vx_load x p s ) } { ( __ins x 0 1 0 17 s 0 p 0 ) } }

// the operand in a register: itself, or loaded into t
@ __reg inout Vx x i p i t → i { ? < p 16 { ^ p } {} ( vx_load x t p ) ^ t }

// ── one instruction each ────────────────────────────────────────
// form << 20 | map << 16 | pp << 12 | op, or 0. Forms: 1 d ← a op b, 2 the
// same and a, b may trade places, 3 d ← b op a, 4 d ← op a; 8 more: W = 1.
@ __one i form i map i pp i op → i { ^ | | | << form 20 << map 16 << pp 12 op }

@ __tab i sub → i {
    // compares: eq, gt_s, lt_s of each width
    ? & >= sub 35 <= sub 64 {
        : i k % - sub 35 10
        : i w / - sub 35 10
        ? == k 0 { ^ ( __one 2 1 1 + 116 w ) } {}
        ? == k 2 { ^ ( __one 3 1 1 + 100 w ) } {}
        ? == k 4 { ^ ( __one 1 1 1 + 100 w ) } {}
        ^ 0
    } {}
    ? & >= sub 78 <= sub 81 {  // and andnot or xor (a & ~b is pandn b, a)
        ^ ? == sub 78 ( __one 2 1 1 219 ) ? == sub 79 ( __one 3 1 1 223 ) ? == sub 80 ( __one 2 1 1 235 ) ( __one 2 1 1 239 )
    } {}
    ? == sub 94 { ^ ( __one 4 1 1 90 ) } {}  // cvtpd2ps
    ? == sub 95 { ^ ( __one 4 1 0 90 ) } {}  // cvtps2pd
    ? == sub 96 { ^ ( __one 4 2 1 28 ) } {}
    ? == sub 101 { ^ ( __one 1 1 1 99 ) } {}  // packsswb
    ? == sub 102 { ^ ( __one 1 1 1 103 ) } {}
    ? == sub 110 { ^ ( __one 2 1 1 252 ) } {}
    ? == sub 111 { ^ ( __one 2 1 1 236 ) } {}
    ? == sub 112 { ^ ( __one 2 1 1 220 ) } {}
    ? == sub 113 { ^ ( __one 1 1 1 248 ) } {}
    ? == sub 114 { ^ ( __one 1 1 1 232 ) } {}
    ? == sub 115 { ^ ( __one 1 1 1 216 ) } {}
    ? == sub 118 { ^ ( __one 2 2 1 56 ) } {}
    ? == sub 119 { ^ ( __one 2 1 1 218 ) } {}
    ? == sub 120 { ^ ( __one 2 2 1 60 ) } {}
    ? == sub 121 { ^ ( __one 2 1 1 222 ) } {}
    ? == sub 123 { ^ ( __one 2 1 1 224 ) } {}
    ? == sub 128 { ^ ( __one 4 2 1 29 ) } {}
    ? == sub 133 { ^ ( __one 1 1 1 107 ) } {}
    ? == sub 134 { ^ ( __one 1 2 1 43 ) } {}
    ? == sub 135 { ^ ( __one 4 2 1 32 ) } {}  // pmovsxbw
    ? == sub 137 { ^ ( __one 4 2 1 48 ) } {}
    ? == sub 142 { ^ ( __one 2 1 1 253 ) } {}
    ? == sub 143 { ^ ( __one 2 1 1 237 ) } {}
    ? == sub 144 { ^ ( __one 2 1 1 221 ) } {}
    ? == sub 145 { ^ ( __one 1 1 1 249 ) } {}
    ? == sub 146 { ^ ( __one 1 1 1 233 ) } {}
    ? == sub 147 { ^ ( __one 1 1 1 217 ) } {}
    ? == sub 149 { ^ ( __one 2 1 1 213 ) } {}
    ? == sub 150 { ^ ( __one 2 1 1 234 ) } {}
    ? == sub 151 { ^ ( __one 2 2 1 58 ) } {}
    ? == sub 152 { ^ ( __one 2 1 1 238 ) } {}
    ? == sub 153 { ^ ( __one 2 2 1 62 ) } {}
    ? == sub 155 { ^ ( __one 2 1 1 227 ) } {}
    ? == sub 160 { ^ ( __one 4 2 1 30 ) } {}
    ? == sub 167 { ^ ( __one 4 2 1 35 ) } {}  // pmovsxwd
    ? == sub 169 { ^ ( __one 4 2 1 51 ) } {}
    ? == sub 174 { ^ ( __one 2 1 1 254 ) } {}
    ? == sub 177 { ^ ( __one 1 1 1 250 ) } {}
    ? == sub 181 { ^ ( __one 2 2 1 64 ) } {}
    ? == sub 182 { ^ ( __one 2 2 1 57 ) } {}
    ? == sub 183 { ^ ( __one 2 2 1 59 ) } {}
    ? == sub 184 { ^ ( __one 2 2 1 61 ) } {}
    ? == sub 185 { ^ ( __one 2 2 1 63 ) } {}
    ? == sub 186 { ^ ( __one 2 1 1 245 ) } {}
    ? == sub 199 { ^ ( __one 4 2 1 37 ) } {}  // pmovsxdq
    ? == sub 201 { ^ ( __one 4 2 1 53 ) } {}
    ? == sub 206 { ^ ( __one 2 1 1 212 ) } {}
    ? == sub 209 { ^ ( __one 1 1 1 251 ) } {}
    ? == sub 214 { ^ ( __one 2 2 1 41 ) } {}
    ? == sub 216 { ^ ( __one 3 2 1 55 ) } {}
    ? == sub 217 { ^ ( __one 1 2 1 55 ) } {}
    // f32x4 / f64x2 sqrt add sub mul div pmin pmax
    ? | == sub 227 == sub 239 { ^ ( __one 4 1 ? == sub 227 0 1 81 ) } {}
    ? | & >= sub 228 <= sub 231 & >= sub 240 <= sub 243 {
        : i k & 3 sub
        ^ ( __one ? | == k 0 == k 2 2 1 1 ? < sub 240 0 1 ? == k 0 88 ? == k 1 92 ? == k 2 89 94 )
    } {}
    ? | == sub 234 == sub 246 { ^ ( __one 3 1 ? == sub 234 0 1 93 ) } {}  // pmin: minps b, a
    ? | == sub 235 == sub 247 { ^ ( __one 3 1 ? == sub 235 0 1 95 ) } {}
    ? == sub 250 { ^ ( __one 4 1 0 91 ) } {}  // cvtdq2ps
    ? == sub 254 { ^ ( __one 4 1 2 230 ) } {}  // cvtdq2pd
    ^ 0
}

// roundps / roundpd: ceil 10, floor 9, trunc 11, nearest 8; 0 for others
@ __round i sub → i {
    ? | == sub 103 == sub 116 { ^ 10 } {}
    ? | == sub 104 == sub 117 { ^ 9 } {}
    ? | == sub 105 == sub 122 { ^ 11 } {}
    ? | == sub 106 == sub 148 { ^ 8 } {}
    ^ 0
}

// ── the instructions on vectors ─────────────────────────────────
// d ← sub a b c, d a register; it may be one of the operands'. False: `sub`
// has a scalar operand or result, or touches memory (the functions below).
@ vx_op inout Vx x i sub i d i a i b0 i c → b {
    : i one ( __tab sub )
    ? != one 0 {
        : i form >> one 20
        : i map & >> one 16 15
        : i pp & >> one 12 15
        : i op & one 255
        ? == form 4 { ( __ins x pp map 0 op d 0 a 0 ) ^ T } {}
        : b swap | == form 3 & & == form 2 >= a 16 < b0 16
        : i p ( __reg x ? swap b0 a . x t0 )
        ( __ins x pp map 0 op d p ? swap a b0 0 )
        ^ T
    } {}
    : i t0 . x t0
    : i t1 . x t1
    : i rnd ( __round sub )
    ? != rnd 0 { ( __imm x 1 3 0 ? <= sub 106 8 9 d 0 a rnd ) ^ T } {}
    ? & >= sub 35 <= sub 64 { ( __cmp_int x - sub 35 d a b0 ) ^ T } {}
    ? & >= sub 65 <= sub 76 {
        // cmpps / cmppd: eq 0, neq 4, lt 1, le 2; gt and ge the other way round
        : i k ? < sub 71 - sub 65 - sub 71
        : i pp ? < sub 71 0 1
        : b swap | == k 3 == k 5
        : i p ( __reg x ? swap b0 a t0 )
        ( __imm x pp 1 0 194 d p ? swap a b0 ? == k 0 0 ? == k 1 4 ? | == k 2 == k 3 1 2 )
        ^ T
    } {}
    ? == sub 14 {  // swizzle: an index past 15 gets its top bit
        ( __i1 x 220 t0 ( __reg x b0 t0 ) ( vx_lit x 8102099357864587376 8102099357864587376 ) )
        ( __i2 x 0 d ( __reg x a t1 ) t0 )
        ^ T
    } {}
    ? == sub 77 { ( __ones x t0 ) ( __i1 x 239 d t0 a ) ^ T } {}
    ? == sub 82 {  // (a & c) | (b & ~c)
        : i rc ( __reg x c . x la )
        ( __i1 x 219 t0 rc a )
        ( __i1 x 223 t1 rc b0 )
        ( __i1 x 235 d t0 t1 )
        ^ T
    } {}
    ^ ( __op2 x sub d a b0 )
}

// i8x16 … i32x4: ne, lt_u, gt_u, le, ge
@ __cmp_int inout Vx x i n i d i a i b0 → v {
    : i k % n 10
    : i w / n 10
    : i t0 . x t0
    : i t1 . x t1
    ? == k 1 {
        ( __i1 x + 116 w t0 ( __reg x a t0 ) b0 )
        ( __ones x t1 ) ( __i1 x 239 d t0 t1 )
        ^ v
    } {}
    // a ≤ b: min(a, b) = a; a ≥ b: max(a, b) = a; a < b and a > b are their opposites
    : b sgn | == k 6 == k 8
    : b least | | == k 6 == k 7 == k 5  // le, or gt_u = ! le_u
    : i p ( __reg x a t1 )
    : i o ? least ? sgn ? == w 0 56 ? == w 1 234 57 ? == w 0 218 ? == w 1 58 59 ? sgn ? == w 0 60 ? == w 1 238 61 ? == w 0 222 ? == w 1 62 63
    ? > o 64 { ( __i1 x o t0 p b0 ) } { ( __i2 x o t0 p b0 ) }
    ? | == k 3 == k 5 {
        ( __i1 x + 116 w t0 t0 p )
        ( __ones x t1 ) ( __i1 x 239 d t0 t1 )
    } { ( __i1 x + 116 w d t0 p ) }
}

@ __op2 inout Vx x i sub i d i a i b0 → b {
    : i t0 . x t0
    : i t1 . x t1
    ? | == sub 97 | == sub 129 | == sub 161 == sub 193 {  // neg
        ( __zero x t0 ) ( __i1 x ? == sub 97 248 ? == sub 129 249 ? == sub 161 250 251 d t0 a ) ^ T
    } {}
    ? == sub 98 {  // popcnt: two table look-ups of four bits
        : i m ( vx_lit x 1085102592571150095 1085102592571150095 )
        : i p ( __reg x a . x la )
        ( __i1 x 219 t0 p m )
        ( __shk x 113 2 t1 p 4 ) ( __i1 x 219 t1 t1 m )
        ( vx_load x d ( vx_lit x 216737935419048192 289078108257124865 ) )
        ( __i2 x 0 t0 d t0 ) ( __i2 x 0 t1 d t1 )
        ( __i1 x 252 d t0 t1 )
        ^ T
    } {}
    ? | == sub 124 == sub 125 {  // extadd_pairwise i8 → i16: maddubs with ones, unsigned first
        : i ones ( vx_lit x 72340172838076673 72340172838076673 )
        ? == sub 124 { ( vx_load x t0 ones ) ( __i2 x 4 d t0 a ) } { ( __i2 x 4 d ( __reg x a t0 ) ones ) }
        ^ T
    } {}
    ? == sub 126 { ( __i1 x 245 d ( __reg x a t0 ) ( vx_lit x 281479271743489 281479271743489 ) ) ^ T } {}
    ? == sub 127 {
        : i p ( __reg x a . x la )
        ( __shk x 114 2 t0 p 16 )
        ( __zero x t1 ) ( __imm x 1 3 0 14 t1 t1 p 85 )  // pblendw: the even words
        ( __i1 x 254 d t0 t1 )
        ^ T
    } {}
    ? == sub 130 {  // pmulhrsw, but 8000 * 8000 saturates
        ( __i2 x 11 t0 ( __reg x a t0 ) b0 )
        ( __i1 x 117 t1 t0 ( vx_lit x -9223231297218904064 -9223231297218904064 ) )
        ( __i1 x 239 d t0 t1 )
        ^ T
    } {}
    ? | == sub 136 | == sub 138 | == sub 168 | == sub 170 | == sub 200 == sub 202 {  // extend_high
        ( __imm x 1 1 0 112 t0 0 a 238 )  // pshufd: the high half
        ( __i2 x ? == sub 136 32 ? == sub 138 48 ? == sub 168 35 ? == sub 170 51 ? == sub 200 37 53 d 0 t0 )
        ^ T
    } {}
    ? & >= sub 156 <= sub 159 {  // i16x8.extmul: widen, multiply
        ? < sub 158 { ( __i2 x 32 t0 0 ( __half x sub t0 a ) ) ( __i2 x 32 t1 0 ( __half x sub t1 b0 ) ) }
        { ( __i2 x 48 t0 0 ( __half x sub t0 a ) ) ( __i2 x 48 t1 0 ( __half x sub t1 b0 ) ) }
        ( __i1 x 213 d t0 t1 )
        ^ T
    } {}
    ? & >= sub 188 <= sub 191 {  // i32x4.extmul: low and high halves of the products, interleaved
        : i p ( __reg x a . x la )
        ( __i1 x 213 t0 p b0 )
        ( __i1 x ? < sub 190 229 228 t1 p b0 )
        ( __i1 x ? == & sub 1 0 97 105 d t0 t1 )
        ^ T
    } {}
    ? & >= sub 220 <= sub 223 {  // i64x2.extmul
        : i pick ? == & sub 1 0 80 250
        ( __imm x 1 1 0 112 t0 0 a pick )
        ( __imm x 1 1 0 112 t1 0 b0 pick )
        ? < sub 222 { ( __i2 x 40 d t0 t1 ) } { ( __i1 x 244 d t0 t1 ) }
        ^ T
    } {}
    ? == sub 192 {  // i64x2.abs
        ( __zero x t0 ) ( __i2 x 55 t0 t0 a )
        ( __i1 x 239 t1 t0 a ) ( __i1 x 251 d t1 t0 )
        ^ T
    } {}
    ? == sub 213 {  // i64x2.mul: one instruction, or three 32-bit multiplies
        : i p ( __reg x a . x la )
        : i q ( __reg x b0 . x lb )
        ? ( vx_v4 ) { ( __vpmullq x d p q ) ^ T } {}
        ( __shk x 115 2 t0 p 32 ) ( __i1 x 244 t0 t0 q )
        ( __shk x 115 2 t1 q 32 ) ( __i1 x 244 t1 t1 p )
        ( __i1 x 212 t0 t0 t1 ) ( __shk x 115 6 t0 t0 32 )
        ( __i1 x 244 t1 p q ) ( __i1 x 212 d t0 t1 )
        ^ T
    } {}
    ? | == sub 215 | == sub 218 == sub 219 {  // i64x2 ne, le_s, ge_s
        ? == sub 215 { ( __i2 x 41 t0 ( __reg x a t0 ) b0 ) } {
            ? == sub 218 { ( __i2 x 55 t0 ( __reg x a t0 ) b0 ) } { ( __i2 x 55 t0 ( __reg x b0 t0 ) a ) }
        }
        ( __ones x t1 ) ( __i1 x 239 d t0 t1 )
        ^ T
    } {}
    ^ ( __opf x sub d a b0 )
}

// the half of `s` an extmul reads: s itself, or its high half brought to t
@ __half inout Vx x i sub i t i s0 → i {
    ? == & sub 1 0 { ^ s0 } {}
    ( __imm x 1 1 0 112 t 0 s0 238 )
    ^ t
}

// float lanes: what takes more than one instruction
@ __opf inout Vx x i sub i d i a i b0 → b {
    : i t0 . x t0
    : i t1 . x t1
    ? | | == sub 224 == sub 225 | == sub 236 == sub 237 {  // abs, neg: a mask from all ones
        : b wide >= sub 236
        : b absolute == 0 & sub 1
        ( __ones x t0 )
        ( __shk x ? wide 115 114 ? absolute 2 6 t0 t0 ? absolute 1 ? wide 63 31 )
        ( __ins x 0 1 0 ? absolute 84 87 d t0 a 0 )
        ^ T
    } {}
    ? | == sub 232 | == sub 233 | == sub 244 == sub 245 {  // min, max: NaNs and signed zeros
        : i pp ? < sub 240 0 1
        : i p ( __reg x a . x la )
        : i q ( __reg x b0 . x lb )
        : i nan ? == pp 0 10 13
        : i sh ? == pp 0 114 115
        ? == 0 & sub 1 {
            ( __ins x pp 1 0 93 t0 p q 0 ) ( __ins x pp 1 0 93 t1 q p 0 )
            ( __ins x pp 1 0 86 t0 t0 t1 0 )  // or: either's -0 or NaN
            ( __imm x pp 1 0 194 t1 t0 t1 3 )  // unordered
            ( __ins x pp 1 0 86 t0 t0 t1 0 )
            ( __shk x sh 2 t1 t1 nan )
            ( __ins x pp 1 0 85 d t1 t0 0 )  // andn: the NaN made canonical
        } {
            ( __ins x pp 1 0 95 t0 p q 0 ) ( __ins x pp 1 0 95 t1 q p 0 )
            ( __ins x pp 1 0 87 t1 t0 t1 0 )  // where the two differ
            ( __ins x pp 1 0 86 t0 t0 t1 0 )
            ( __ins x pp 1 0 92 t1 t0 t1 0 )  // -0 - -0 is +0
            ( __imm x pp 1 0 194 t0 t0 t0 3 )
            ( __shk x sh 2 t0 t0 nan )
            ( __ins x pp 1 0 85 d t0 t1 0 )
        }
        ^ T
    } {}
    ? == sub 251 {  // convert_i32x4_u: both halves exact, one addition rounds
        : i p ( __reg x a . x la )
        ( __shk x 114 6 t0 p 16 ) ( __shk x 114 2 t0 t0 16 )
        ( __i1 x 250 t1 p t0 ) ( __ins x 0 1 0 91 t0 0 t0 0 )
        ( __shk x 114 2 t1 t1 1 ) ( __ins x 0 1 0 91 t1 0 t1 0 )
        ( __ins x 0 1 0 88 t1 t1 t1 0 ) ( __ins x 0 1 0 88 d t1 t0 0 )
        ^ T
    } {}
    ? == sub 248 {  // trunc_sat_f32x4_s
        : i p ( __reg x a . x la )
        ( __imm x 0 1 0 194 t0 p p 0 ) ( __ins x 0 1 0 84 t0 p t0 0 )  // NaN → 0
        ( __ins x 2 1 0 91 t1 0 t0 0 )  // cvttps2dq: 80000000 where it does not fit
        ( __ins x 0 1 0 85 t0 t0 t1 0 ) ( __shk x 114 4 t0 t0 31 )  // … and the lane is positive
        ( __i1 x 239 d t0 t1 )
        ^ T
    } {}
    ? == sub 249 {  // trunc_sat_f32x4_u: x, and x - 2^31 for the upper half of the range
        ( __zero x t0 ) ( __ins x 0 1 0 95 t0 ( __reg x a . x la ) t0 0 )  // max(a, 0): NaN → 0
        : i big ( vx_lit x 5692549930321707008 5692549930321707008 )
        ( __ins x 0 1 0 92 t1 t0 big 0 )
        ( __ins x 2 1 0 91 d 0 t0 0 )
        ( __imm x 0 1 0 194 t0 t1 big 13 )  // still ≥ 2^31: too big
        ( __ins x 2 1 0 91 t1 0 t1 0 ) ( __i1 x 239 t1 t1 t0 )
        ( __zero x t0 ) ( __i2 x 61 t1 t1 t0 )
        ( __i1 x 254 d d t1 )
        ^ T
    } {}
    ? == sub 252 {  // i32x4.trunc_sat_f64x2_s_zero
        : i p ( __reg x a . x la )
        ( __imm x 1 1 0 194 t0 p p 0 )
        ( __ins x 1 1 0 84 t0 t0 ( vx_lit x 4746794007244308480 4746794007244308480 ) 0 )  // 2^31 - 1; NaN: 0
        ( __ins x 1 1 0 93 t0 p t0 0 )
        ( __ins x 1 1 0 230 d 0 t0 0 )
        ^ T
    } {}
    ? == sub 253 {  // … _u_zero: the value sits in the low bits of 2^52 + x
        ( __zero x t1 ) ( __ins x 1 1 0 95 t0 ( __reg x a t0 ) t1 0 )
        ( __ins x 1 1 0 93 t0 t0 ( vx_lit x 4751297606873776128 4751297606873776128 ) 0 )
        ( __imm x 1 3 0 9 t0 0 t0 11 )
        ( __ins x 1 1 0 88 t0 t0 ( vx_lit x 4841369599423283200 4841369599423283200 ) 0 )
        ( __imm x 0 1 0 198 d t0 t1 136 )
        ^ T
    } {}
    ? == sub 255 {  // f64x2.convert_low_i32x4_u: 2^52 + x, less 2^52
        ( __ins x 0 1 0 20 t0 ( __reg x a t0 ) ( vx_lit x 4841369600550502400 4841369600550502400 ) 0 )
        ( __ins x 1 1 0 92 d t0 ( vx_lit x 4841369599423283200 4841369599423283200 ) 0 )
        ^ T
    } {}
    ^ F
}

// ── shuffles ────────────────────────────────────────────────────
// Lane numbers of w bytes when the sixteen byte numbers move whole lanes of
// that width, four bits each (a lane of b: + lanes), else -1.
@ __lanes i lo i hi i w → i {
    : V2 s @ V2 { lo hi }
    : i n / 16 w
    : ~ i r 0
    : ~ i k 0
    ~ < k n {
        : i first ( v2_lane s 8 * k w )
        ? != 0 % first w { ^ -1 } {}
        : ~ i j 1
        ~ < j w { ? != + first j ( v2_lane s 8 + * k w j ) { ^ -1 } {} = j + j 1 }
        = r | r << / first w * 4 k
        = k + k 1
    }
    ^ r
}

// i8x16.shuffle: d ← bytes of a and b by lo, hi
@ vx_shuffle inout Vx x i d i a i b0 i lo i hi → v {
    : V2 s @ V2 { lo hi }
    : i t0 . x t0
    : i t1 . x t1
    // one source only, or the same on both sides
    : ~ b onlya T
    : ~ b onlyb T
    : ~ b slide T  // sixteen bytes in a row of b:a
    : i first ( v2_lane s 8 0 )
    : ~ V2 ma @ V2 { 0 0 }
    : ~ V2 mb @ V2 { 0 0 }
    : ~ i k 0
    ~ < k 16 {
        : i j ( v2_lane s 8 k )
        ? < j 16 { = onlyb F } { = onlya F }
        ? != j + first k { = slide F } {}
        = ma ( v2_put ma 8 k ? < j 16 j 128 )
        = mb ( v2_put mb 8 k ? < j 16 128 - j 16 )
        = k + k 1
    }
    : i l4 ( __lanes lo hi 4 )
    ? & >= l4 0 | onlya onlyb {  // pshufd
        : i pick | | | & l4 3 << & >> l4 4 3 2 << & >> l4 8 3 4 << & >> l4 12 3 6
        : i src ? onlya a b0
        ? == pick 228 { ( vx_load x d src ) } { ( __imm x 1 1 0 112 d 0 src pick ) }
        ^ v
    } {}
    // punpckl / punpckh of 16, 32 and 64 bits
    : ~ i w 2
    ~ <= w 8 {
        : i l ( __lanes lo hi w )
        : i n / 16 w
        ? >= l 0 {
            : ~ i side 0
            ~ < side 2 {
                : ~ b yes T
                : ~ b rev T
                : ~ i q 0
                ~ < q n {
                    : i got & 15 >> l * 4 q
                    : i want + + >> q 1 ? == & q 1 0 0 n ? == side 0 0 / n 2
                    ? != got want { = yes F } {}
                    ? != got % + want n * 2 n { = rev F } {}
                    = q + q 1
                }
                ? | yes rev {
                    : i op + ? == w 8 108 ? == w 4 98 97 ? == side 0 0 ? == w 8 1 8
                    ( __i1 x op d ( __reg x ? yes a b0 t0 ) ? yes b0 a )
                    ^ v
                } {}
                = side + side 1
            }
        } {}
        = w * w 2
    }
    // … and of bytes
    : i bl ( __bytes8 x lo hi )
    ? >= bl 0 {
        ( __i1 x ? < bl 2 96 104 d ( __reg x ? == & bl 1 0 a b0 t0 ) ? == & bl 1 0 b0 a )
        ^ v
    } {}
    ? & slide < first 16 {  // palignr
        ( __imm x 1 3 0 15 d ( __reg x b0 t0 ) a first ) ^ v
    } {}
    ? >= l4 0 {  // shufps: two lanes of one, then two of the other
        : i s0 / & l4 15 4
        : i s1 / & >> l4 4 15 4
        : i s2 / & >> l4 8 15 4
        : i s3 / & >> l4 12 15 4
        ? & == s0 s1 == s2 s3 {
            : i pick | | | & l4 3 << & >> l4 4 3 2 << & >> l4 8 3 4 << & >> l4 12 3 6
            ( __imm x 0 1 0 198 d ( __reg x ? == s0 0 a b0 t0 ) ? == s2 0 a b0 pick )
            ^ v
        } {}
    } {}
    ? | onlya onlyb {
        : i src ? onlya a b0
        ( __i2 x 0 d ( __reg x src t0 ) ? onlya ( vx_lit x . ma lo . ma hi ) ( vx_lit x . mb lo . mb hi ) )
        ^ v
    } {}
    : i pa ( __reg x a . x la )
    : i pb ( __reg x b0 . x lb )
    ( __i2 x 0 t0 pa ( vx_lit x . ma lo . ma hi ) )
    ( __i2 x 0 t1 pb ( vx_lit x . mb lo . mb hi ) )
    ( __i1 x 235 d t0 t1 )
}

// interleaved bytes: 0 low halves, a's first; 1 low, b's first; 2, 3 high
@ __bytes8 inout Vx x i lo i hi → i {
    : V2 s @ V2 { lo hi }
    : ~ i kind 0
    ~ < kind 4 {
        : ~ b yes T
        : ~ i k 0
        ~ < k 16 {
            : i want + + >> k 1 ? == & k 1 & kind 1 0 16 ? < kind 2 0 8
            ? != want ( v2_lane s 8 k ) { = yes F = k 16 } { = k + k 1 }
        }
        ? yes { ^ kind } {}
        = kind + kind 1
    }
    ^ -1
}

// ── shifts ──────────────────────────────────────────────────────
// group: 0 shl, 1 shr_s, 2 shr_u; lanes of 8 << lw bits
@ __shop i group i lw → i {  // the opcode of the form with a count in a register
    ^ + ? == group 0 240 ? == group 1 224 208 lw
}

// The masked count goes through eax into t1.
@ __count inout Vx x i g i mask i plus → v {
    // and eax, … needs the count there: mov eax, g
    ? != g 0 { ( __gpr x 139 0 g ) } {}
    ( __xb x 131 ) ( __xb x 224 ) ( __xb x mask )  // and eax, mask
    ? != plus 0 { ( __xb x 131 ) ( __xb x 192 ) ( __xb x plus ) } {}
    ( __ins x 1 1 0 110 . x t1 0 0 0 )  // vmovd t1, eax
}

// op r32, r/m32 with registers
@ __gpr inout Vx x i op i reg i rm → v {
    : i rex | << & >> reg 3 1 2 & >> rm 3 1
    ? != rex 0 { ( __xb x | 64 rex ) } {}
    ( __xb x op ) ( __xb x | | 192 << & reg 7 3 & rm 7 )
}

// d ← a shifted by register g (kc < 0) or by the constant kc. eax is lost.
@ vx_shift inout Vx x i sub i d i a i g i kc → v {
    : i lw / - sub 107 32
    : i group % - sub 107 32
    : i bits << 8 lw
    : i t0 . x t0
    : i t1 . x t1
    : i n & kc - bits 1
    ? & >= kc 0 == n 0 { ( vx_load x d a ) ^ v } {}
    ? == lw 0 {
        ? == group 1 {  // shr_s: as words, each byte doubled
            ? < kc 0 { ( __count x g 7 8 ) } {}
            : i p ( __reg x a . x la )
            ( __i1 x 104 t0 p p ) ( __i1 x 96 d p p )
            ? < kc 0 { ( __i1 x 225 t0 t0 t1 ) ( __i1 x 225 d d t1 ) } { ( __shk x 113 4 t0 t0 + n 8 ) ( __shk x 113 4 d d + n 8 ) }
            ( __i1 x 99 d d t0 )
            ^ v
        } {}
        // shift words, then clear the bits that came from the neighbour
        ? >= kc 0 {
            : i m1 ? == group 0 & 255 << 255 n >> 255 n
            : i m2 | m1 << m1 8
            : i m4 | m2 << m2 16
            : i m8 | m4 << m4 32
            ( __shk x 113 ? == group 0 6 2 t0 ( __reg x a t0 ) n )
            ( __i1 x 219 d t0 ( vx_lit x m8 m8 ) )
            ^ v
        } {}
        ( __count x g 7 0 )
        ( __ones x t0 )
        ? == group 2 { ( __shk x 113 2 t0 t0 8 ) } {}
        : i op ( __shop group 1 )
        ( __i1 x op t0 t0 t1 ) ( __i2 x 120 t0 0 t0 )  // the mask, broadcast from its low byte
        ( __i1 x op t1 ( __reg x a . x la ) t1 )
        ( __i1 x 219 d t0 t1 )
        ^ v
    } {}
    ? & == lw 3 == group 1 {  // i64x2.shr_s: a logical shift and the sign put back
        : i p ( __reg x a . x la )
        ? >= kc 0 {
            : i m << 1 - 63 n
            ( __shk x 115 2 t1 p n )
            ( vx_load x t0 ( vx_lit x m m ) )
        } {
            ( __count x g 63 0 )
            ( vx_load x t0 ( vx_lit x -9223372036854775808 -9223372036854775808 ) ) ( __i1 x 211 t0 t0 t1 )
            ( __i1 x 211 t1 p t1 )
        }
        ( __i1 x 239 t1 t1 t0 ) ( __i1 x 251 d t1 t0 )
        ^ v
    } {}
    ? >= kc 0 { ( __shk x + 112 lw ? == group 0 6 ? == group 1 4 2 d ( __reg x a t0 ) n ) ^ v } {}
    ( __count x g - bits 1 0 )
    ( __i1 x ( __shop group lw ) d ( __reg x a . x la ) t1 )
}

// ── vectors and scalars ─────────────────────────────────────────
// splat of a GPR (15 i8x16 … 18 i64x2), or of an xmm (19 f32x4, 20 f64x2)
@ vx_splat inout Vx x i sub i d i g i s0 → v {
    ? >= sub 19 { ( __i2 x ? == sub 19 24 89 d 0 s0 ) ^ v } {}
    ( __ins x 1 1 ? == sub 18 1 0 110 . x t0 0 g 0 )
    ( __i2 x ? == sub 15 120 ? == sub 16 121 ? == sub 17 88 89 d 0 . x t0 )
}

// f32 or f64 lane k of a as an xmm's low lane; an f32 alone in its 64 bits
@ vx_extractf inout Vx x i sub i d i a0 i k → v {
    : i a ( __reg x a0 . x t0 )
    ? == sub 31 { ( __imm x 1 3 0 33 d a a | << k 6 14 ) ^ v } {}  // insertps, the rest zeroed
    ? == k 0 { ( vx_load x d a ) } { ( __i1 x 109 d a a ) }  // punpckhqdq
}

// extract a lane into a GPR: 21 … 33; an i32 with its sign when `sx`, else
// zero-extended
@ vx_extract inout Vx x i sub i g i a0 i k b sx → v {
    : i a ( __reg x a0 . x t0 )
    ? <= sub 22 {  // pextrb; movsx when signed
        ( __imm x 1 3 0 20 a 0 g k )
        ? == sub 21 { ( __sx x 190 g ) } {}
        ^ v
    } {}
    ? <= sub 25 {
        ( __imm x 1 1 0 197 g 0 a k )
        ? == sub 24 { ( __sx x 191 g ) } {}
        ^ v
    } {}
    : b wide | == sub 29 == sub 33
    ? == k 0 { ( __ins x 1 1 ? wide 1 0 126 a 0 g 0 ) } { ( __imm x 1 3 ? wide 1 0 22 a 0 g k ) }
    ? & sx == sub 27 {  // movsxd g, g32
        ( __xb x | 72 ? >= g 8 5 0 ) ( __xb x 99 ) ( __xb x | | 192 << & g 7 3 & g 7 )
    } {}
}

// movsx g64, g8 / g16
@ __sx inout Vx x i op i g → v {
    ( __xb x | 72 ? >= g 8 5 0 ) ( __xb x 15 ) ( __xb x op ) ( __xb x | | 192 << & g 7 3 & g 7 )
}

// replace lane k of a with GPR g, or for the float forms xmm s0
@ vx_replace inout Vx x i sub i d i a0 i g i s0 i k → v {
    : i a ( __reg x a0 . x la )
    ? == sub 23 { ( __imm x 1 3 0 32 d a g k ) ^ v } {}
    ? == sub 26 { ( __imm x 1 1 0 196 d a g k ) ^ v } {}
    ? == sub 28 { ( __imm x 1 3 0 34 d a g k ) ^ v } {}
    ? == sub 30 { ( __imm x 1 3 1 34 d a g k ) ^ v } {}
    ? == sub 32 { ( __imm x 1 3 0 33 d a s0 << k 4 ) ^ v } {}  // insertps
    ? == k 0 { ( __ins x 3 1 0 16 d a s0 0 ) } { ( __ins x 1 1 0 20 d a s0 0 ) }  // movsd, unpcklpd
}

// any_true, all_true, bitmask into g, zero-extended
@ vx_test inout Vx x i sub i g i a0 → v {
    : i t0 . x t0
    : i a ( __reg x a0 . x la )
    ? | == sub 83 | == sub 99 | == sub 131 | == sub 163 == sub 195 {
        ? == sub 83 { ( __i2 x 23 a 0 a ) } {
            ( __zero x t0 )
            ? == sub 195 { ( __i2 x 41 t0 t0 a ) } { ( __i1 x + 116 / - sub 99 32 t0 t0 a ) }
            ( __i2 x 23 t0 0 t0 )
        }
        // setcc g8; movzx g, g8
        : i rex ? >= g 8 65 ? >= g 4 64 0
        ? != rex 0 { ( __xb x rex ) } {}
        ( __xb x 15 ) ( __xb x ? == sub 83 149 148 ) ( __xb x | 192 & g 7 )
        ( __zx8 x g )
        ^ v
    } {}
    ? == sub 100 { ( __i1 x 215 g 0 a ) ^ v } {}
    ? == sub 132 { ( __i1 x 99 t0 a a ) ( __i1 x 215 g 0 t0 ) ( __zx8 x g ) ^ v } {}
    ( __ins x ? == sub 164 0 1 1 0 80 g 0 a 0 )
}

@ __zx8 inout Vx x i g → v {
    : i rex ? >= g 8 69 ? >= g 4 64 0
    ? != rex 0 { ( __xb x rex ) } {}
    ( __xb x 15 ) ( __xb x 182 ) ( __xb x | | 192 << & g 7 3 & g 7 )
}

// ── linear memory ───────────────────────────────────────────────
// d ← the load at place m; for a lane, into a copy of a
@ vx_ld inout Vx x i sub i d i m i a0 i k → v {
    ? == sub 0 { ( vx_load x d m ) ^ v } {}
    ? <= sub 6 { ( __i2 x + ? == & sub 1 1 32 48 ? <= sub 2 0 ? <= sub 4 3 5 d 0 m ) ^ v } {}
    ? <= sub 10 { ( __i2 x ? == sub 7 120 ? == sub 8 121 ? == sub 9 88 89 d 0 m ) ^ v } {}
    ? == sub 92 { ( __ins x 1 1 0 110 d 0 m 0 ) ^ v } {}
    ? == sub 93 { ( __ins x 2 1 0 126 d 0 m 0 ) ^ v } {}
    : i a ( __reg x a0 . x la )
    ? == sub 84 { ( __imm x 1 3 0 32 d a m k ) ^ v } {}
    ? == sub 85 { ( __imm x 1 1 0 196 d a m k ) ^ v } {}
    ( __imm x 1 3 ? == sub 87 1 0 34 d a m k )
}

// place m ← s, or a lane of it
@ vx_st inout Vx x i sub i m i s0 i k → v {
    : i a ( __reg x s0 . x la )
    ? == sub 11 { ( vx_store x m a ) ^ v } {}
    ? == sub 88 { ( __imm x 1 3 0 20 a 0 m k ) ^ v } {}
    ? == sub 89 { ( __imm x 1 3 0 21 a 0 m k ) ^ v } {}
    ? & == sub 90 == k 0 { ( __ins x 1 1 0 126 a 0 m 0 ) ^ v } {}
    ? & == sub 91 == k 0 { ( __ins x 1 1 0 214 a 0 m 0 ) ^ v } {}
    ( __imm x 1 3 ? == sub 91 1 0 22 a 0 m k )
}

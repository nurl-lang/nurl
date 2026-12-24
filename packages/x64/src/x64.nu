// packages/x64/src/x64.nu — x86-64 machine code, one instruction at a time.
//
// Every function appends bytes to a `( Vec u )`. Nothing here allocates
// registers, knows about pages or keeps state: it is the layer a code
// generator stands on, and safe code.
//
// Registers are numbers: 0 to 15 are rax rcx rdx rbx rsp rbp rsi rdi r8 …
// r15, and xmm0 to xmm15 where an instruction takes those. `w` is 1 for the
// 64-bit form and 0 for the 32-bit one, which clears the upper half of the
// register it writes. A memory operand is base, index (-1 for none; never
// 4), the index's shift (0 to 3) and a displacement; a base of -1 leaves
// [index << shift + disp32].

$ `stdlib/core/vec.nu`

: i RAX 0
: i RCX 1
: i RDX 2
: i RBX 3
: i RSP 4
: i RBP 5
: i RSI 6
: i RDI 7
: i R8 8
: i R9 9
: i R10 10
: i R11 11
: i R12 12
: i R13 13
: i R14 14
: i R15 15

// the condition codes of jcc, setcc and cmovcc; c ^^ 1 is c's opposite
: i CC_O 0
: i CC_NO 1
: i CC_B 2
: i CC_AE 3
: i CC_E 4
: i CC_NE 5
: i CC_BE 6
: i CC_A 7
: i CC_S 8
: i CC_NS 9
: i CC_P 10
: i CC_NP 11
: i CC_L 12
: i CC_GE 13
: i CC_LE 14
: i CC_G 15

// the two-operand arithmetic instructions, as their encodings number them
: i ALU_ADD 0
: i ALU_OR 1
: i ALU_ADC 2
: i ALU_SBB 3
: i ALU_AND 4
: i ALU_SUB 5
: i ALU_XOR 6
: i ALU_CMP 7

// the shifts
: i SH_ROL 0
: i SH_ROR 1
: i SH_SHL 4
: i SH_SHR 5
: i SH_SAR 7

// ── bytes ───────────────────────────────────────────────────────

@ x64_b ( Vec u ) o i x → v { ( vec_push [u] o # u & x 255 ) }

@ x64_d ( Vec u ) o i x → v { ( x64_b o x ) ( x64_b o >> x 8 ) ( x64_b o >> x 16 ) ( x64_b o >> x 24 ) }

@ x64_q ( Vec u ) o i x → v { ( x64_d o x ) ( x64_d o >> x 32 ) }

@ x64_fits8 i x → b { ^ & >= x -128 <= x 127 }

@ x64_fits32 i x → b { ^ & >= x -2147483648 <= x 2147483647 }

// make the rel32 at byte `at` reach byte `to`
@ x64_patch32 ( Vec u ) o i at i to → v {
    : i rel - to + at 4
    ( vec_put [u] o at # u & rel 255 )
    ( vec_put [u] o + at 1 # u & >> rel 8 255 )
    ( vec_put [u] o + at 2 # u & >> rel 16 255 )
    ( vec_put [u] o + at 3 # u & >> rel 24 255 )
}

// ── operands ────────────────────────────────────────────────────

// REX = 0100WRXB. `force` writes it even when it says nothing: the byte
// registers spl, bpl, sil and dil exist only under a REX prefix.
@ x64_rex ( Vec u ) o i w i reg i idx i base i force → v {
    : i x | | | << w 3 << & >> reg 3 1 2 << & >> idx 3 1 1 & >> base 3 1
    ? | != x 0 != force 0 { ( x64_b o | 64 x ) } {}
}

@ x64_modrr ( Vec u ) o i reg i rm → v { ( x64_b o | | 192 << & reg 7 3 & rm 7 ) }

@ x64_modmem ( Vec u ) o i reg i base i idx i sc i disp → v {
    : i r3 << & reg 7 3
    // 4 in the place of an index says that there is none
    : i x3 ? < idx 0 4 & idx 7
    ? < base 0 {
        ( x64_b o | r3 4 ) ( x64_b o | | << sc 6 << x3 3 5 ) ( x64_d o disp )
        ^ v
    } {}
    : i b3 & base 7
    : i md ? & == disp 0 != b3 5 0 ? ( x64_fits8 disp ) 1 2
    ? & < idx 0 != b3 4 { ( x64_b o | | << md 6 r3 b3 ) } {
        ( x64_b o | | << md 6 r3 4 )
        ( x64_b o | | << sc 6 << x3 3 b3 )
    }
    ? == md 1 { ( x64_b o disp ) } {}
    ? == md 2 { ( x64_d o disp ) } {}
}

// n bytes that do nothing, in as few instructions as there may be
@ x64_nops ( Vec u ) o i n → v {
    : ~ i left n
    ~ > left 0 {
        : i k ? > left 9 9 left
        ? == k 1 { ( x64_b o 144 ) } {
            ? | | == k 2 == k 6 == k 9 { ( x64_b o 102 ) } {}
            ?? k {
                2 → { ( x64_b o 144 ) }
                3 → { ( x64_b o 15 ) ( x64_b o 31 ) ( x64_b o 0 ) }
                4 → { ( x64_b o 15 ) ( x64_b o 31 ) ( x64_b o 64 ) ( x64_b o 0 ) }
                7 → { ( x64_b o 15 ) ( x64_b o 31 ) ( x64_b o 128 ) ( x64_d o 0 ) }
                5 → { ( x64_b o 15 ) ( x64_b o 31 ) ( x64_b o 68 ) ( x64_b o 0 ) ( x64_b o 0 ) }
                6 → { ( x64_b o 15 ) ( x64_b o 31 ) ( x64_b o 68 ) ( x64_b o 0 ) ( x64_b o 0 ) }
                // 8, and 9 with its prefix
                _ → { ( x64_b o 15 ) ( x64_b o 31 ) ( x64_b o 132 ) ( x64_b o 0 ) ( x64_d o 0 ) }
            }
        }
        = left - left k
    }
}

// [prefix] [REX] [0F] opcode ModRM, both operands registers. `b8` marks the
// ones that are byte registers: 1 rm, 2 reg, 3 both.
@ x64_rr ( Vec u ) o i pfx i w i esc i opc i reg i rm i b8 → v {
    : i f ? | & != 0 & b8 1 & >= rm 4 <= rm 7 & != 0 & b8 2 & >= reg 4 <= reg 7 1 0
    ? != pfx 0 { ( x64_b o pfx ) } {}
    ( x64_rex o w reg 0 rm f )
    ? != esc 0 { ( x64_b o 15 ) } {}
    ( x64_b o opc )
    ( x64_modrr o reg rm )
}

// the same with a memory operand
@ x64_rm ( Vec u ) o i pfx i w i esc i opc i reg i base i idx i sc i disp i b8 → v {
    : i f ? & != 0 & b8 2 & >= reg 4 <= reg 7 1 0
    ? != pfx 0 { ( x64_b o pfx ) } {}
    ( x64_rex o w reg ? < idx 0 0 idx ? < base 0 0 base f )
    ? != esc 0 { ( x64_b o 15 ) } {}
    ( x64_b o opc )
    ( x64_modmem o reg base idx sc disp )
}

// ── moves ───────────────────────────────────────────────────────

@ x64_mov ( Vec u ) o i w i dst i src → v { ? != dst src { ( x64_rr o 0 w 0 137 src dst 0 ) } {} }

// dst ← src's low half, zero-extended (dst may be src)
@ x64_mov32 ( Vec u ) o i dst i src → v { ( x64_rr o 0 0 0 137 src dst 0 ) }

// dst ← src's low half, sign-extended
@ x64_movsxd ( Vec u ) o i dst i src → v { ( x64_rr o 0 1 0 99 dst src 0 ) }

@ x64_ld ( Vec u ) o i w i dst i base i disp → v { ( x64_rm o 0 w 0 139 dst base -1 0 disp 0 ) }

@ x64_st ( Vec u ) o i w i base i disp i src → v { ( x64_rm o 0 w 0 137 src base -1 0 disp 0 ) }

// dst ← a constant in its shortest form. With `keep` the flags survive.
@ x64_mov_ri ( Vec u ) o i dst i imm i keep → v {
    ? & == imm 0 == keep 0 { ( x64_rr o 0 0 0 49 dst dst 0 ) ^ v } {}  // xor r32,r32
    ? & >= imm 0 <= imm 4294967295 {
        ( x64_rex o 0 0 0 dst 0 ) ( x64_b o + 184 & dst 7 ) ( x64_d o imm )  // mov r32,imm32
        ^ v
    } {}
    ? ( x64_fits32 imm ) {
        ( x64_rex o 1 0 0 dst 0 ) ( x64_b o 199 ) ( x64_modrr o 0 dst ) ( x64_d o imm )  // mov r64,simm32
        ^ v
    } {}
    ( x64_rex o 1 0 0 dst 0 ) ( x64_b o + 184 & dst 7 ) ( x64_q o imm )  // movabs
}

@ x64_push ( Vec u ) o i r → v { ( x64_rex o 0 0 0 r 0 ) ( x64_b o + 80 & r 7 ) }

@ x64_pop ( Vec u ) o i r → v { ( x64_rex o 0 0 0 r 0 ) ( x64_b o + 88 & r 7 ) }

@ x64_xchg ( Vec u ) o i w i a i c → v { ( x64_rr o 0 w 0 135 a c 0 ) }

@ x64_lea ( Vec u ) o i w i dst i base i idx i sc i disp → v { ( x64_rm o 0 w 0 141 dst base idx sc disp 0 ) }

// ── arithmetic ──────────────────────────────────────────────────

@ x64_alu_rr ( Vec u ) o i w i op i dst i src → v { ( x64_rr o 0 w 0 + * op 8 1 src dst 0 ) }

@ x64_alu_rm ( Vec u ) o i w i op i dst i base i disp → v { ( x64_rm o 0 w 0 + * op 8 3 dst base -1 0 disp 0 ) }

@ x64_alu_mr ( Vec u ) o i w i op i base i disp i src → v { ( x64_rm o 0 w 0 + * op 8 1 src base -1 0 disp 0 ) }

// imm fits 32 bits, sign-extended for the 64-bit form
@ x64_alu_ri ( Vec u ) o i w i op i dst i imm → v {
    : b small ( x64_fits8 imm )
    ( x64_rex o w 0 0 dst 0 ) ( x64_b o ? small 131 129 ) ( x64_modrr o op dst )
    ? small { ( x64_b o imm ) } { ( x64_d o imm ) }
}

@ x64_alu_mi ( Vec u ) o i w i op i base i disp i imm → v {
    : b small ( x64_fits8 imm )
    ( x64_rm o 0 w 0 ? small 131 129 op base -1 0 disp 0 )
    ? small { ( x64_b o imm ) } { ( x64_d o imm ) }
}

@ x64_test_rr ( Vec u ) o i w i a i c → v { ( x64_rr o 0 w 0 133 c a 0 ) }

// test r32, imm32
@ x64_test_ri ( Vec u ) o i r i imm → v { ( x64_rex o 0 0 0 r 0 ) ( x64_b o 247 ) ( x64_modrr o 0 r ) ( x64_d o imm ) }

@ x64_imul_rr ( Vec u ) o i w i dst i src → v { ( x64_rr o 0 w 1 175 dst src 0 ) }

@ x64_imul_rm ( Vec u ) o i w i dst i base i disp → v { ( x64_rm o 0 w 1 175 dst base -1 0 disp 0 ) }

@ x64_imul_rri ( Vec u ) o i w i dst i src i imm → v {
    ? ( x64_fits8 imm ) { ( x64_rr o 0 w 0 107 dst src 0 ) ( x64_b o imm ) } {
        ( x64_rr o 0 w 0 105 dst src 0 ) ( x64_d o imm )
    }
}

// The one-operand group: not 2, neg 3, mul 4, imul 5, div 6, idiv 7.
@ x64_grp3 ( Vec u ) o i w i op i rm → v { ( x64_rex o w 0 0 rm 0 ) ( x64_b o 247 ) ( x64_modrr o op rm ) }

@ x64_grp3_m ( Vec u ) o i w i op i base i disp → v { ( x64_rm o 0 w 0 247 op base -1 0 disp 0 ) }

@ x64_shift_ri ( Vec u ) o i w i op i dst i imm → v {
    ( x64_rex o w 0 0 dst 0 ) ( x64_b o 193 ) ( x64_modrr o op dst ) ( x64_b o imm )
}

// by cl
@ x64_shift_cl ( Vec u ) o i w i op i dst → v { ( x64_rex o w 0 0 dst 0 ) ( x64_b o 211 ) ( x64_modrr o op dst ) }

// BMI2: dst ← src shifted by cnt, three registers of any kind, no flags.
// op is SH_SHL, SH_SHR or SH_SAR. (VEX.LZ.0F38.W F7 /r, the count in vvvv.)
@ x64_shx ( Vec u ) o i w i op i dst i src i cnt → v {
    : i pp ?? op { 4 → 1 7 → 2 _ → 3 }
    ( x64_b o 196 )
    ( x64_b o | | | << ^^ & >> dst 3 1 1 7 64 << ^^ & >> src 3 1 1 5 2 )
    ( x64_b o | | << w 7 << ^^ & cnt 15 15 3 pp )
    ( x64_b o 247 )
    ( x64_modrr o dst src )
}

// BMI2: hi:lo ← rdx times src, unsigned, no flags. (VEX.LZ.F2.0F38.W F6 /r,
// lo in vvvv.)
@ x64_mulx ( Vec u ) o i w i hi i lo i src → v {
    ( x64_b o 196 )
    ( x64_b o | | | << ^^ & >> hi 3 1 1 7 64 << ^^ & >> src 3 1 1 5 2 )
    ( x64_b o | | << w 7 << ^^ & lo 15 15 3 3 )
    ( x64_b o 246 )
    ( x64_modrr o hi src )
}

// BMI2: dst ← src turned right by n, no flags. (VEX.LZ.F2.0F3A.W F0 /r ib.)
@ x64_rorx ( Vec u ) o i w i dst i src i n → v {
    ( x64_b o 196 )
    ( x64_b o | | | << ^^ & >> dst 3 1 1 7 64 << ^^ & >> src 3 1 1 5 3 )
    ( x64_b o | << w 7 123 )
    ( x64_b o 240 )
    ( x64_modrr o dst src )
    ( x64_b o n )
}

@ x64_setcc ( Vec u ) o i cc i rm → v { ( x64_rr o 0 0 1 + 144 cc 0 rm 1 ) }

@ x64_movzx8 ( Vec u ) o i dst i src → v { ( x64_rr o 0 0 1 182 dst src 1 ) }

@ x64_cmov_rr ( Vec u ) o i w i cc i dst i src → v { ( x64_rr o 0 w 1 + 64 cc dst src 0 ) }

// ── control ─────────────────────────────────────────────────────
// A jump is written with a rel32 of zero; the functions that write one
// return where it is, for x64_patch32.

@ x64_jcc ( Vec u ) o i cc → i { ( x64_b o 15 ) ( x64_b o + 128 cc ) ( x64_d o 0 ) ^ - ( vec_len [u] o ) 4 }

@ x64_jmp ( Vec u ) o → i { ( x64_b o 233 ) ( x64_d o 0 ) ^ - ( vec_len [u] o ) 4 }

@ x64_call ( Vec u ) o → i { ( x64_b o 232 ) ( x64_d o 0 ) ^ - ( vec_len [u] o ) 4 }

@ x64_ret ( Vec u ) o → v { ( x64_b o 195 ) }

@ x64_jmp_r ( Vec u ) o i r → v { ( x64_rex o 0 0 0 r 0 ) ( x64_b o 255 ) ( x64_modrr o 4 r ) }

@ x64_jmp_m ( Vec u ) o i base i idx i sc i disp → v { ( x64_rm o 0 0 0 255 4 base idx sc disp 0 ) }

// The opcodes of the scalar floating-point instructions x64_vop and x64_rr
// take, and of the ps-form logic on whole registers.
: i FOP_SQRT 81
: i FOP_AND 84
: i FOP_OR 86
: i FOP_XOR 87
: i FOP_ADD 88
: i FOP_MUL 89
: i FOP_CVT 90  // to the other width
: i FOP_SUB 92
: i FOP_MIN 93
: i FOP_DIV 94
: i FOP_MAX 95
: i FOP_UCOMI 46  // compare; a quiet NaN is no exception
: i FOP_COMI 47  // compare; any NaN is one

// the fused forms, for x64_fma231
: i FMA_ADD 185
: i FMA_SUB 187
: i FMA_NADD 189
: i FMA_NSUB 191

// ── scalar floating point ───────────────────────────────────────

@ x64_movq_xg ( Vec u ) o i x i g → v { ( x64_rr o 102 1 1 110 x g 0 ) }

@ x64_movq_gx ( Vec u ) o i g i x → v { ( x64_rr o 102 1 1 126 x g 0 ) }

@ x64_movd_xg ( Vec u ) o i x i g → v { ( x64_rr o 102 0 1 110 x g 0 ) }

@ x64_movd_gx ( Vec u ) o i g i x → v { ( x64_rr o 102 0 1 126 x g 0 ) }

// xmm ← 64 bits of memory, and back (movsd: the rest is cleared)
@ x64_ldsd ( Vec u ) o i x i base i disp → v { ( x64_rm o 242 0 1 16 x base -1 0 disp 0 ) }

@ x64_stsd ( Vec u ) o i base i disp i x → v { ( x64_rm o 242 0 1 17 x base -1 0 disp 0 ) }

@ x64_movaps ( Vec u ) o i dst i src → v { ? != dst src { ( x64_rr o 0 0 1 40 dst src 0 ) } {} }

// The VEX prefix of a 128-bit instruction in map 0F: pp is 0 none, 1 66,
// 2 F3, 3 F2; v1 the first source; base and idx the memory operand's
// registers, or the source register in `base` and -1 in `idx`.
@ x64_vex ( Vec u ) o i pp i dst i v1 i base i idx → v {
    : i r ^^ & >> dst 3 1 1
    : i b1 ? < base 0 1 ^^ & >> base 3 1 1
    : i x1 ? < idx 0 1 ^^ & >> idx 3 1 1
    : i vv << ^^ & v1 15 15 3
    ? & == b1 1 == x1 1 { ( x64_b o 197 ) ( x64_b o | | << r 7 vv pp ) } {
        ( x64_b o 196 ) ( x64_b o | | | << r 7 << x1 6 << b1 5 1 )
        ( x64_b o | vv pp )
    }
}

// op dst, v1, src: the AVX form of a scalar operation, three registers
@ x64_vop ( Vec u ) o i pp i opc i dst i v1 i src → v { ( x64_vex o pp dst v1 src -1 ) ( x64_b o opc ) ( x64_modrr o dst src ) }

// the same with its last operand in memory
@ x64_vop_m ( Vec u ) o i pp i opc i dst i v1 i base i idx i sc i disp → v {
    ( x64_vex o pp dst v1 base idx ) ( x64_b o opc ) ( x64_modmem o dst base idx sc disp )
}

// FMA3, dst ← ±(v1 · src) ± dst (the 231 forms): opc is 0xB9 fmadd, 0xBB
// fmsub, 0xBD fnmadd, 0xBF fnmsub; w 1 for binary64.
@ x64_fma231 ( Vec u ) o i w i opc i dst i v1 i src → v {
    ( x64_b o 196 )
    ( x64_b o | | | << ^^ & >> dst 3 1 1 7 64 << ^^ & >> src 3 1 1 5 2 )
    ( x64_b o | | << w 7 << ^^ & v1 15 15 3 1 )
    ( x64_b o opc )
    ( x64_modrr o dst src )
}

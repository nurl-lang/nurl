// src/disasm.nu — the disassembler: instruction word + pc → text.
//
//   a64_disasm word pc → String
//
// The operand text is driven by the table: each row's operands column is a
// comma list of tokens — rd/rn/rm/ra/rt (pattern fields; rt is the d field
// of a load/store/cbz row), imm (the row's immediate), c (condition name),
// mem (memory operand, index mode from the class parameter), memreg
// (register-offset memory operand, [rn, rm, lsl #shift] with the shift from
// the class's byte count), target (pc + imm as an absolute hex address;
// adrp uses the pc's page), and lsl#imm / lsr#imm / asr#imm (a
// shifted-register row's shift, printed when the shift is not zero, and
// always for lsr/asr — llvm omits only lsl #0). Row-name suffixes (.w .reg
// .lsl12 .pre .post .lsl .lsr) are table-only and are not printed; .w rows
// print w registers.
//
// Register 31 follows LLVM's conventions per class: add/sub immediate
// (alui) prints sp/wsp for both Rd and Rn; every other class prints
// xzr/wzr, except a memory base, which is always sp (x-form) for 31.
//
// Aliases LLVM prints are reproduced: cmp/cmn (adds/subs with Rd=31, immediate
// and shifted-register forms), mov (movz/movn with the shifted resp. inverted
// value; orr.reg with Rn=31 and shift 0), movk (with lsl #shift from the class
// parameter), mul (madd with Ra=31), mneg (msub with Ra=31), cset (csinc with
// Rm=Rn=31, condition inverted), ret (Rn=30 prints no operand), b.<cond>,
// and the bitfield aliases lsl/lsr/asr/ubfx/ubfiz/sbfx/sbfiz over
// ubfm/sbfm. lslv/lsrv print as lsl/lsr.
//
// Where the text differs from llvm-objdump's (the README's Limits has more):
//  - Branch/adr/adrp targets print as bare absolute hex; llvm appends a
//    symbol annotation (`<_start+0x90>`) when it has a symbol table.
//  - llvm's `// =…` value comments are not printed.
//  - A word that no row matches prints as `.word 0x…`.
//  - Bitfield aliases not listed above (bfi/bfxil and the like) print as
//    the raw ubfm/sbfm form llvm would also use for unaliased encodings.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `gen/ops.nu`
$ `gen/imm.nu`
$ `gen/decode.nu`

// ── small helpers ───────────────────────────────────────────────

@ words String t → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Vec String ) parts ( string_split t ` ` )
    ~ w parts { ? > ( string_len w ) 0 { ( vec_push [String] out ( string_clone w ) ) } {} }
    ^ out
}

@ num String t → i {
    ?? ( string_to_int t ) {
        T n → { ^ n }
        F e → { ^ 0 }
    }
}

// 0x… in lowercase, minimal digits; v must be non-negative
@ push_hex String o i v → v {
    ( string_push_str o `0x` )
    : ~ i k 15
    : ~ b started F
    ~ >= k 0 {
        : i d & >> v * k 4 15
        ? | started != d 0 {
            ( string_push_char o ? < d 10 + 48 d + 87 d )
            = started T
        } {}
        = k - k 1
    }
    ? ! started { ( string_push_char o 48 ) } {}
}

// signed: -0x… for negative values
@ push_shex String o i v → v {
    ? < v 0 { ( string_push_char o 45 ) ( push_hex o - 0 v ) } { ( push_hex o v ) }
}

// 0x followed by exactly eight digits (llvm's .word form)
@ push_hex8 String o i v → v {
    ( string_push_str o `0x` )
    : ~ i k 7
    ~ >= k 0 {
        : i d & >> v * k 4 15
        ( string_push_char o ? < d 10 + 48 d + 87 d )
        = k - k 1
    }
}

// eq ne cs cc mi pl vs vc hi ls ge lt gt le al nv
@ cond_name i c → s {
    ^ ?? c {
        0 → `eq`
        1 → `ne`
        2 → `cs`
        3 → `cc`
        4 → `mi`
        5 → `pl`
        6 → `vs`
        7 → `vc`
        8 → `hi`
        9 → `ls`
        10 → `ge`
        11 → `lt`
        12 → `gt`
        13 → `le`
        14 → `al`
        _ → `nv`
    }
}

// a register name; sp31 selects what 31 prints as (sp/wsp vs xzr/wzr)
@ push_reg String o i r i isw b sp31 → v {
    ? == r 31 {
        ? sp31 { ( string_push_str o ? isw `wsp` `sp` ) } { ( string_push_str o ? isw `wzr` `xzr` ) }
        ^ v
    } {}
    ( string_push_str o ? isw `w` `x` )
    ( string_push_int o r )
}

// a register of the bank the token's first letter names
@ push_bank String o String ts i r → v {
    : i bank ( string_get ts 0 )
    ? & == r 31 | == bank 119 == bank 120 { ( push_reg o r == bank 119 F ) ^ v } {}
    ( string_push_char o bank )
    ( string_push_int o r )
}

// a memory base register: always x-form, 31 is sp
@ push_basereg String o i r → v {
    ? == r 31 { ( string_push_str o `sp` ) ^ v } {}
    ( string_push_str o `x` )
    ( string_push_int o r )
}

// ── per-op shape, from the row's name and class ─────────────────

// 32-bit form? A `.w` name component, or a load/store class whose width
// says so (stores: under 8 bytes; loads: unsigned under 8 bytes — the
// sign-extending loads are x-form unless the name says .w).
@ op_isw ( Vec String ) nc ( Vec String ) cw → b {
    ~ c nc { ? ( nurl_str_eq ( string_data c ) `w` ) { ^ T } {} }
    : s kind ( string_data ( vec_at [String] cw 0 ) )
    ? | ( nurl_str_eq kind `load` ) ( nurl_str_eq kind `store` ) {
        ? ( nurl_str_eq kind `store` ) { ^ != ( num ( vec_at [String] cw 1 ) ) 8 } {
            ? ( nurl_str_eq ( string_data ( vec_at [String] cw 2 ) ) `s` ) { ^ F } {}
            ^ != ( num ( vec_at [String] cw 1 ) ) 8
        }
    } {}
    ^ F
}

// ── operand tokens ──────────────────────────────────────────────

// The value a logical immediate stands for, from N:immr:imms: a run of ones,
// turned right by immr, in an element that is repeated over the register.
@ logic_mask i imm b isw → i {
    : i s & imm 63
    : i r & >> imm 6 63
    // the element's size is the highest bit of N:NOT(imms)
    : i width | << & >> imm 12 1 6 ^^ s 63
    : ~ i len 6
    ~ & > len 0 == & >> width len 1 0 { = len - len 1 }
    : i size << 1 len
    : i ones + & s - size 1 1
    : i turn & r - size 1
    : ~ i out 0
    : ~ i k 0
    ~ < k ? isw 32 64 {
        ? < % + k turn size ones { = out | out << 1 k } {}
        = k + k 1
    }
    ^ out
}

// the immediate token: hex but for svc (decimal 0 only) and the lsl #12
// rows (raw field, then the shift)
@ push_imm String o i op i fmt i imm b isw → v {
    ( string_push_char o 35 )
    ? == fmt IMMF_LOGIC { ( push_hex o ( logic_mask imm isw ) ) ^ v } {}
    // the value and the flags lie side by side
    // N is the width once more
    ? == fmt IMMF_EXTR { ( push_hex o & imm 63 ) ^ v } {}
    ? == fmt IMMF_CCMP { ( push_hex o >> imm 4 ) ^ v } {}
    ? == op OP_SVC {
        ? == imm 0 { ( string_push_char o 48 ) ^ v } {}
        ( push_hex o imm )
        ^ v
    } {}
    ? == fmt IMMF_IMM12S {
        ( push_hex o >> imm 12 )
        ( string_push_str o `, lsl #12` )
        ^ v
    } {}
    ( push_shex o imm )
}

// the memory token; the index mode is the class's last parameter
@ push_mem String o ( Vec String ) cw i rn i imm → v {
    ( string_push_char o 91 )
    ( push_basereg o rn )
    : s mode ( string_data ( vec_at [String] cw - ( vec_len [String] cw ) 1 ) )
    ? ( nurl_str_eq mode `pre` ) {
        ( string_push_str o `, #` ) ( push_shex o imm ) ( string_push_str o `]!` )
        ^ v
    } {}
    ? ( nurl_str_eq mode `post` ) {
        ( string_push_str o `], #` ) ( push_shex o imm )
        ^ v
    } {}
    ? == imm 0 { ( string_push_char o 93 ) ^ v } {}
    ( string_push_str o `, #` ) ( push_shex o imm ) ( string_push_char o 93 )
}

// the target token: pc + imm, on the pc's page for adrp
@ push_target String o i op i fmt i pc i imm → v {
    // tbz and tbnz: the distance lies above the bit's number
    ? == fmt IMMF_TB14 { ( push_shex o + pc << >> imm 8 2 ) ^ v } {}
    ? == op OP_ADRP { ( push_shex o + & pc ~ 4095 imm ) ^ v } {}
    ( push_shex o + pc imm )
}

// log2 of a byte count (1/2/4/8/16), for the register-offset shift
@ log2_bytes i bytes → i {
    ?? bytes {
        1 → { ^ 0 }
        2 → { ^ 1 }
        4 → { ^ 2 }
        16 → { ^ 4 }
        _ → { ^ 3 }
    }
}

// how a register is extended, by the option field
@ ext_name i option → s {
    ^ ?? & option 7 {
        0 → `uxtb`
        1 → `uxth`
        2 → `uxtw`
        3 → `uxtx`
        4 → `sxtb`
        5 → `sxth`
        6 → `sxtw`
        _ → `sxtx`
    }
}

// The register-offset memory token. The immediate is option:S; with S the
// register is shifted by log2 of the class's byte count.
@ push_memreg String o ( Vec String ) cw i rn i rm i imm → v {
    : i option >> imm 1
    : b scaled != & imm 1 0
    ( string_push_char o 91 )
    ( push_basereg o rn )
    ( string_push_str o `, ` )
    ( push_reg o rm != & option 3 3 F )
    ? | != option 3 scaled {
        ( string_push_str o `, ` )
        ( string_push_str o ? == option 3 `lsl` ( ext_name option ) )
        ? scaled {
            ( string_push_str o ` #` )
            ( string_push_int o ( log2_bytes ( num ( vec_at [String] cw 1 ) ) ) )
        } {}
    } {}
    ( string_push_char o 93 )
}

// The extension of an extended-register operand, option:imm3. Next to the
// stack pointer the one that changes nothing is written lsl, or not at all.
@ push_ext String o i imm b isw b sp → v {
    : i option >> imm 3
    : i shift & imm 7
    : b plain & sp == option ? isw 2 3
    ? & plain == shift 0 { ^ v } {}
    ( string_push_str o ? plain `lsl` ( ext_name option ) )
    ? != shift 0 { ( string_push_str o ` #` ) ( string_push_int o shift ) } {}
}

// a shift token (`lsl#imm` etc): the name before the #, decimal amount.
// llvm omits only lsl #0 — lsr and asr print even at zero — so the token
// prints when the amount is not zero or the shift is not lsl
@ push_shift String o String ts i imm → v {
    : i h ( nurl_str_find ( string_data ts ) `#` )
    : String kstr ( string_substr ts 0 h )
    : b isl == ( nurl_str_eq ( string_data kstr ) `lsl` ) 1
    ? & == imm 0 isl { ^ v } {}
    ( string_append o kstr )
    ( string_push_str o ` #` )
    ( string_push_int o imm )
}

// which token is this?
@ token_kind s ts → i {
    ? ( nurl_str_eq ts `rd` ) { ^ 1 } {}
    ? ( nurl_str_eq ts `rn` ) { ^ 2 } {}
    ? ( nurl_str_eq ts `rm` ) { ^ 3 } {}
    ? ( nurl_str_eq ts `ra` ) { ^ 4 } {}
    ? ( nurl_str_eq ts `rt` ) { ^ 5 } {}
    ? ( nurl_str_eq ts `imm` ) { ^ 6 } {}
    ? ( nurl_str_eq ts `c` ) { ^ 7 } {}
    ? ( nurl_str_eq ts `mem` ) { ^ 8 } {}
    ? ( nurl_str_eq ts `target` ) { ^ 9 } {}
    ? ( nurl_str_eq ts `memreg` ) { ^ 11 } {}
    ? ( nurl_str_eq ts `rs` ) { ^ 12 } {}
    ? ( nurl_str_eq ts `ext` ) { ^ 13 } {}
    ? ( nurl_str_eq ts `bit` ) { ^ 14 } {}
    ? ( nurl_str_eq ts `nzcv` ) { ^ 15 } {}
    // s, d, w or x, and which field
    ? & == ( nurl_str_len ts ) 2 >= ( nurl_str_find `sd dd wd xd` ts ) 0 { ^ 21 } {}
    ? & == ( nurl_str_len ts ) 2 >= ( nurl_str_find `sn dn wn xn` ts ) 0 { ^ 22 } {}
    ? ( nurl_str_eq ts `ft` ) { ^ 19 } {}
    ? ( nurl_str_eq ts `ft2` ) { ^ 20 } {}
    ? | ( nurl_str_eq ts `vd` ) ( nurl_str_eq ts `vt` ) { ^ 16 } {}
    ? ( nurl_str_eq ts `vn` ) { ^ 17 } {}
    ? ( nurl_str_eq ts `vm` ) { ^ 18 } {}
    ? >= ( nurl_str_find ts `#` ) 0 { ^ 10 } {}
    ^ 0
}

// ── the alias paths ─────────────────────────────────────────────

// ubfm/sbfm and the bitfield aliases LLVM prints over them
@ disas_bitfield String o i op i rd i rn i imm i isw → v {
    : i immr >> imm 6
    : i imms & imm 63
    : b isub | == op OP_SBFM == op OP_SBFM_W
    : i width ? isw 32 64
    : i top - width 1
    ? | == op OP_BFM == op OP_BFM_W {
        : b low >= imms immr
        ( string_push_str o ? low `bfxil ` `bfi ` ) ( push_reg o rd isw F ) ( string_push_str o `, ` )
        ( push_reg o rn isw F ) ( string_push_str o `, #` ) ( string_push_int o ? low immr & - width immr top )
        ( string_push_str o `, #` ) ( string_push_int o ? low - + imms 1 immr + imms 1 )
        ^ v
    } {}
    ? isub {
        ? == imms top {
            ( string_push_str o `asr ` ) ( push_reg o rd isw F ) ( string_push_str o `, ` )
            ( push_reg o rn isw F ) ( string_push_str o `, #` ) ( string_push_int o immr )
            ^ v
        } {}
        ? >= imms immr {
            ( string_push_str o `sbfx ` ) ( push_reg o rd isw F ) ( string_push_str o `, ` )
            ( push_reg o rn isw F ) ( string_push_str o `, #` ) ( string_push_int o immr )
            ( string_push_str o `, #` ) ( string_push_int o - + imms 1 immr )
            ^ v
        } {}
        ( string_push_str o `sbfiz ` ) ( push_reg o rd isw F ) ( string_push_str o `, ` )
        ( push_reg o rn isw F ) ( string_push_str o `, #` ) ( string_push_int o & - width immr top )
        ( string_push_str o `, #` ) ( string_push_int o + imms 1 )
        ^ v
    } {}
    ? == imms top {
        ( string_push_str o `lsr ` ) ( push_reg o rd isw F ) ( string_push_str o `, ` )
        ( push_reg o rn isw F ) ( string_push_str o `, #` ) ( string_push_int o immr )
        ^ v
    } {}
    ? == immr & + imms 1 top {
        ( string_push_str o `lsl ` ) ( push_reg o rd isw F ) ( string_push_str o `, ` )
        ( push_reg o rn isw F ) ( string_push_str o `, #` ) ( string_push_int o - top imms )
        ^ v
    } {}
    ? >= imms immr {
        ( string_push_str o `ubfx ` ) ( push_reg o rd isw F ) ( string_push_str o `, ` )
        ( push_reg o rn isw F ) ( string_push_str o `, #` ) ( string_push_int o immr )
        ( string_push_str o `, #` ) ( string_push_int o - + imms 1 immr )
        ^ v
    } {}
    ( string_push_str o `ubfiz ` ) ( push_reg o rd isw F ) ( string_push_str o `, ` )
    ( push_reg o rn isw F ) ( string_push_str o `, #` ) ( string_push_int o & - width immr top )
    ( string_push_str o `, #` ) ( string_push_int o + imms 1 )
}

// The rows of class `shifted`, which leave the width, the inversion of the last
// operand and the amount open.
@ disas_shifted String o ( Vec String ) nc i word i rd i rn i rm → v {
    : s base ( string_data ( vec_at [String] nc 0 ) )
    : i isw ? == & >> word 31 1 0 1 0
    : b logic == & >> word 24 31 10
    : b inverted & logic != & >> word 21 1 0
    ( string_push_str o ? ! inverted base ? ( nurl_str_eq base `and` ) `bic` ? ( nurl_str_eq base `orr` ) `orn` ? ( nurl_str_eq base `ands` ) `bics` `eon` )
    ( string_push_char o 32 )
    ( push_reg o rd isw F )
    ( string_push_str o `, ` )
    ( push_reg o rn isw F )
    ( string_push_str o `, ` )
    ( push_reg o rm isw F )
    : i kind & >> word 22 3
    ? & == kind 0 == & >> word 10 63 0 { ^ v } {}
    ( string_push_str o `, ` )
    ( push_shift o ( string_from ?? kind { 0 → `lsl#` 1 → `lsr#` 2 → `asr#` _ → `ror#` } ) & >> word 10 63 )
}

// movz/movn/movk: the mov alias (shifted value, resp. inverted value
// masked to the register width), or movk with its lsl #shift
@ disas_movw String o i rd i imm i isw ( Vec String ) cw → v {
    : s wc ( string_data ( vec_at [String] cw 1 ) )
    : i shift ( num ( vec_at [String] cw 2 ) )
    // the topmost field has the value's sign bit
    : i field & >> imm shift 65535
    ? ( nurl_str_eq wc `movk` ) {
        ( string_push_str o `movk ` )
        ( push_reg o rd isw F )
        ( string_push_str o `, #` )
        ( push_hex o field )
        ? != shift 0 { ( string_push_str o `, lsl #` ) ( string_push_int o shift ) } {}
        ^ v
    } {}
    ? ( nurl_str_eq wc `movn` ) {
        : ~ i val ~ << field shift
        ? isw { = val & val 0xFFFFFFFF = val >> << val 32 32 } {}
        ( string_push_str o `mov ` )
        ( push_reg o rd isw F )
        ( string_push_str o `, #` )
        ( push_shex o val )
        ^
    } {}
    ( string_push_str o `mov ` )
    ( push_reg o rd isw F )
    ( string_push_str o `, #` )
    ( push_hex o imm )
}

// ── system instructions (class "sys …") ─────────────────────────
// The class words carry the print text: "sys mrs TPIDR_EL0" prints
// `mrs x0, TPIDR_EL0`, "sys msr TPIDR_EL0" prints `msr TPIDR_EL0, x0`,
// "sys dc zva" prints `dc zva, x0`, "sys dmb" prints `dmb sy` (the
// option name comes from the BARR immediate), "sys bti c" prints
// `bti c`, and "sys hint" prints the row name (yield, paciasp, …).

@ push_barr String o i imm → v {
    : s name ?? imm {
        15 → `sy`
        14 → `st`
        11 → `ish`
        10 → `ishst`
        9 → `ishld`
        7 → `nsh`
        6 → `nshst`
        5 → `nshld`
        3 → `osh`
        2 → `oshst`
        1 → `oshld`
        _ → `?`
    }
    ( string_push_str o name )
}

@ disas_sys String o ( Vec String ) cw i word i op i rd i imm → v {
    : s kind ( string_data ( vec_at [String] cw 1 ) )
    ? ( nurl_str_eq kind `mrs` ) {
        ( string_push_str o `mrs ` )
        ( push_reg o rd 0 F )
        ( string_push_str o `, ` )
        ( string_push_str o ( string_data ( vec_at [String] cw 2 ) ) )
        ^ v
    } {}
    ? ( nurl_str_eq kind `msr` ) {
        ( string_push_str o `msr ` )
        ( string_push_str o ( string_data ( vec_at [String] cw 2 ) ) )
        ( string_push_str o `, ` )
        ( push_reg o rd 0 F )
        ^ v
    } {}
    ? ( nurl_str_eq kind `dc` ) {
        ( string_push_str o `dc ` )
        ( string_push_str o ( string_data ( vec_at [String] cw 2 ) ) )
        ( string_push_str o `, ` )
        ( push_reg o rd 0 F )
        ^ v
    } {}
    ? | ( nurl_str_eq kind `dmb` ) ( nurl_str_eq kind `dsb` ) {
        ( string_push_str o kind )
        ( string_push_char o 32 )
        ( push_barr o imm )
        ^ v
    } {}
    ? ( nurl_str_eq kind `isb` ) { ( string_push_str o `isb` ) ^ v } {}
    ? ( nurl_str_eq kind `ic` ) {
        ( string_push_str o `ic ` )
        ( string_push_str o ( string_data ( vec_at [String] cw 2 ) ) )
        ^ v
    } {}
    ? ( nurl_str_eq kind `bti` ) {
        ( string_push_str o `bti` )
        ? > ( vec_len [String] cw ) 2 {
            ( string_push_char o 32 )
            ( string_push_str o ( string_data ( vec_at [String] cw 2 ) ) )
        } {}
        ^ v
    } {}
    // hint: the row name is the mnemonic (yield, wfe, paciasp, …)
    : ( Vec String ) nc ( string_split ( string_from ( a64_op_name op ) ) `.` )
    ( string_push_str o ( string_data ( vec_at [String] nc 0 ) ) )
}

// ── the entry point ─────────────────────────────────────────────

@ a64_disasm i word i pc → String {
    : String out ( string_new )
    : i op ( a64_decode word )
    ? == op -1 {
        ( string_push_str out `.word ` )
        ( push_hex8 out & word 0xFFFFFFFF )
        ^ out
    } {}
    : s name ( a64_op_name op )
    : s cls ( a64_op_class op )
    : s ops ( a64_op_operands op )
    : ( Vec String ) nc ( string_split ( string_from name ) `.` )
    : ( Vec String ) cw ( words ( string_from cls ) )
    : b isw ( op_isw nc cw )
    : s kind ( string_data ( vec_at [String] cw 0 ) )
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i ra ( a64_ra word )
    : i csh ( a64_op_cshift op )
    : ~ i c 0
    ? >= csh 0 { = c & >> word csh 15 } {}
    : i fmt ( a64_op_immfmt op )
    : ~ i imm 0
    ? != fmt 0 { = imm ( a64_imm_extract fmt word ) } {}
    : b alui ( nurl_str_eq kind `alui` )

    // ── system instructions: the class words carry the print text ──
    ? ( nurl_str_eq kind `sys` ) {
        ( disas_sys out cw word op rd imm )
        ^ out
    } {}

    ? ( nurl_str_eq kind `excl` ) {
        // bit 30 is the width, bit 15 the ordering
        : i narrow ? == & >> word 30 1 0 1 0
        : b ordered != & >> word 15 1 0
        : b loads ( nurl_str_eq name `ldxp` )
        ( string_push_str out ? loads ? ordered `ldaxp ` `ldxp ` ? ordered `stlxp ` `stxp ` )
        ? ! loads { ( push_reg out rm T F ) ( string_push_str out `, ` ) } {}
        ( push_reg out rd narrow F )
        ( string_push_str out `, ` )
        ( push_reg out ra narrow F )
        ( string_push_str out `, [` )
        ( push_basereg out rn )
        ( string_push_char out 93 )
        ^ out
    } {}
    ? ( nurl_str_eq kind `shifted` ) {
        ( disas_shifted out nc word rd rn rm )
        ^ out
    } {}

    // ── the alias paths ──
    ? == op OP_B_COND {
        ( string_push_str out `b.` )
        ( string_push_str out ( cond_name c ) )
        ( string_push_char out 32 )
        ( push_shex out + pc imm )
        ^ out
    } {}
    ? | | == op OP_BFM == op OP_BFM_W | | == op OP_UBFM == op OP_SBFM | == op OP_UBFM_W == op OP_SBFM_W {
        ( disas_bitfield out op rd rn imm isw )
        ^ out
    } {}
    ? ( nurl_str_eq kind `movw` ) {
        ( disas_movw out rd imm isw cw )
        ^ out
    } {}
    ? & | | == op OP_ADDS == op OP_ADDS_W | == op OP_ADDS_LSL12 == op OP_ADDS_W_LSL12 == rd 31 {
        ( string_push_str out `cmn ` )
        ( push_reg out rn isw T )
        ( string_push_str out `, ` )
        ( push_imm out op fmt imm isw )
        ^ out
    } {}
    ? & | | == op OP_SUBS == op OP_SUBS_W | == op OP_SUBS_LSL12 == op OP_SUBS_W_LSL12 == rd 31 {
        ( string_push_str out `cmp ` )
        ( push_reg out rn isw T )
        ( string_push_str out `, ` )
        ( push_imm out op fmt imm isw )
        ^ out
    } {}
    ? & == op OP_SUBS_REG == rd 31 {
        ( string_push_str out `cmp ` )
        ( push_reg out rn isw F )
        ( string_push_str out `, ` )
        ( push_reg out rm isw F )
        ? != imm 0 {
            ( string_push_str out `, lsl #` )
            ( string_push_int out imm )
        } {}
        ^ out
    } {}
    ? & & | == op OP_ORR_REG == op OP_ORR_REG_W == rn 31 == imm 0 {
        ( string_push_str out `mov ` )
        ( push_reg out rd isw F )
        ( string_push_str out `, ` )
        ( push_reg out rm isw F )
        ^ out
    } {}
    ? & == op OP_MADD == ra 31 {
        ( string_push_str out `mul ` )
        ( push_reg out rd isw F ) ( string_push_str out `, ` )
        ( push_reg out rn isw F ) ( string_push_str out `, ` )
        ( push_reg out rm isw F )
        ^ out
    } {}
    ? & == op OP_MSUB == ra 31 {
        ( string_push_str out `mneg ` )
        ( push_reg out rd isw F ) ( string_push_str out `, ` )
        ( push_reg out rn isw F ) ( string_push_str out `, ` )
        ( push_reg out rm isw F )
        ^ out
    } {}
    ? & & == op OP_CSINC == rn 31 == rm 31 {
        ( string_push_str out `cset ` )
        ( push_reg out rd isw F )
        ( string_push_str out `, ` )
        ( string_push_str out ( cond_name ^^ c 1 ) )
        ^ out
    } {}
    ? & == op OP_RET == rn 30 {
        ( string_push_str out `ret` )
        ^ out
    } {}

    ? & | == op OP_ANDS_IMM == op OP_ANDS_IMM_W == rd 31 {
        ( string_push_str out `tst ` )
        ( push_reg out rn isw F )
        ( string_push_str out `, ` )
        ( push_imm out op fmt imm isw )
        ^ out
    } {}

    // ── the generic path: mnemonic, then the operands tokens ──
    : s base ( string_data ( vec_at [String] nc 0 ) )
    : s mn ? ( nurl_str_eq base `lslv` ) `lsl` ? ( nurl_str_eq base `lsrv` ) `lsr` base
    ( string_push_str out mn )
    ? == ( nurl_str_len ops ) 0 { ^ out } {}
    ( string_push_char out 32 )
    : ( Vec String ) toks ( string_split ( string_from ops ) `,` )
    // where 31 is the stack pointer: not in what sets the flags
    : b isext ( nurl_str_eq kind `ext` )
    : b sets ? < ( vec_len [String] cw ) 2 F | ( nurl_str_eq ( string_data ( vec_at [String] cw 1 ) ) `adds` ) | ( nurl_str_eq ( string_data ( vec_at [String] cw 1 ) ) `subs` ) ( nurl_str_eq ( string_data ( vec_at [String] cw 1 ) ) `ands` )
    : b dsp & | | alui isext != ( nurl_str_eq kind `logi` ) 0 ! sets
    : b nsp | alui isext
    : ~ b first T
    ~ t toks {
        : String piece ( string_new )
        ?? ( token_kind ( string_data t ) ) {
            1 → { ( push_reg piece rd isw dsp ) }
            2 → { ( push_reg piece rn isw nsp ) }
            3 → { ( push_reg piece rm | isw & isext != & >> imm 3 3 3 F ) }
            4 → { ( push_reg piece ra isw F ) }
            5 → { ( push_reg piece rd isw F ) }
            6 → { ( push_imm piece op fmt imm isw ) }
            7 → { ( string_push_str piece ( cond_name c ) ) }
            8 → { ( push_mem piece cw rn imm ) }
            9 → { ( push_target piece op fmt pc imm ) }
            10 → { ( push_shift piece t imm ) }
            11 → { ( push_memreg piece cw rn rm imm ) }
            // a store-exclusive answers in a w register
            12 → { ( push_reg piece rm T F ) }
            13 → { ( push_ext piece imm isw | == rn 31 & == rd 31 ! sets ) }
            14 → { ( string_push_char piece 35 ) ( push_hex piece & imm 63 ) }
            15 → { ( string_push_char piece 35 ) ( push_hex piece & imm 15 ) }
            16 → { ( string_push_char piece 118 ) ( string_push_int piece rd ) }
            17 → { ( string_push_char piece 118 ) ( string_push_int piece rn ) }
            21 → { ( push_bank piece t rd ) }
            22 → { ( push_bank piece t rn ) }
            // b, h, s, d or q: the third word of the class
            19 → { ( string_append piece ( string_clone ( vec_at [String] cw 2 ) ) ) ( string_push_int piece rd ) }
            20 → { ( string_append piece ( string_clone ( vec_at [String] cw 2 ) ) ) ( string_push_int piece ra ) }
            18 → { ( string_push_char piece 118 ) ( string_push_int piece rm ) }
        }
        ? > ( string_len piece ) 0 {
            ? ! first { ( string_push_str out `, ` ) } {}
            = first F
            ( string_append out piece )
        } {}
    }
    ^ out
}

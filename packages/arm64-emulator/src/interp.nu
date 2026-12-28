// src/interp.nu — the interpreter loop.
//
// machine_run steps the machine until it stops: fetch the 32-bit word
// at PC, a64_decode it, execute by op number, advance PC by 4 unless a
// branch overwrote it. The fuel counter stops a runaway guest with
// the named reason `fuel exhausted`; an out-of-window access stops it
// with the mem.nu fault name; a word that does not decode stops it
// with `unknown instruction`.
//
// Execution dispatches on op-number ranges that follow the class
// grouping of the a64 table (ops.nu lists the ops in class order):
//
//   0..9   alui  add/sub/adds/subs immediate        (ex_alui)
//   10..21 alur  shifted-register add/sub/and/orr/eor/ands (ex_alur)
//   22..31 movw  movz/movn/movk                     (ex_movw)
//   32..33 misc  ubfm/sbfm bitfield                 (ex_bitfield)
//   34..37 misc  lslv/lsrv + mul udiv/sdiv          (ex_misc2)
//   38..39 mul   madd/msub                          (ex_mul)
//   40..41 cond  csel/csinc                         (ex_cond)
//   42..49 branch b/bl/b.cond/cbz/cbnz/br/blr/ret   (ex_branch)
//   50..70 load/store all forms                     (ex_loadstore)
//   71..74 misc  nop/svc/adr/adrp                   (ex_misc)
//   75..80 ext   ldur/stur, subs.reg, eor.reg.lsl,
//               add.reg.lsr, ldr.reg                (ex_ext)
//   81..113 sys  bti/hints/pac/mrs/msr/dc/barriers  (ex_sys)
//   114..277 integer rows: the scalar-integer rows real
//               libc binaries need (ex_new and its groups)
//   278..346 FP/SIMD data movement
//               (ex_fp and its groups)
//
// Register 31 follows the cpu.nu helper rule per class: add/sub
// immediate reads SP as base and writes SP as dest (ZR as dest for
// the flag-setting forms); load/store and pair bases read SP; every
// other class reads ZR and discards writes to 31. Pre/post-index
// writeback goes to SP.
//
// Known gaps, all outside what the a64 table decodes: misaligned
// PC is not trapped, and 32-bit ubfm/sbfm/csel/cbz, the w forms of
// ldur/stur, register-offset stores, movk x at hw≠2 and movz/movn x at
// hw≥2, and most shift variants of the shifted-register rows (a plain
// sub xd, xn, xm — lsl #0 — among them) do not decode at all (they stop
// with `unknown instruction`).

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/a64/src/a64.nu`
$ `cpu.nu`
$ `fpexec.nu`
$ `vecint.nu`
$ `mem.nu`
$ `machine.nu`
$ `linux.nu`

// ── trace formatting ─────────────────────────────────────────────

// 0x… in lowercase, minimal digits (a negative v prints all 16).
@ em_hex String o i v → v {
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

@ trace_insn inout Machine m i pc i word i op → v {
    : String line ( string_new )
    ( string_push_str line `pc=` )
    ( em_hex line pc )
    ( string_push_char line 32 )
    ( string_push_str line ( a64_op_name op ) )
    ( string_push_str line `  x0=` )
    ( em_hex line ( cpu_rz . m cpu 0 ) )
    ( string_push_str line ` x1=` )
    ( em_hex line ( cpu_rz . m cpu 1 ) )
    ( string_push_str line ` x8=` )
    ( em_hex line ( cpu_rz . m cpu 8 ) )
    ( string_push_str line ` sp=` )
    ( em_hex line . . m cpu sp )
    ( string_push_str line ` nzcv=` )
    ( em_hex line . . m cpu nzcv )
    ( nurl_eprintln ( string_data line ) )
}

// ── the run loop ─────────────────────────────────────────────────

@ machine_run inout Machine m → v {
    : ~ i slice TIME_SLICE
    ~ ( machine_running m ) {
        ( machine_step m )
        = slice - slice 1
        ? & | <= slice 0 . m yielded ( machine_running m ) {
            = . m yielded F
            ( machine_rotate m )
            = slice TIME_SLICE
        } {}
        // switch threads when the running one blocked/exited
        // (only while still running — never overwrite a stop reason)
        ? ( machine_running m ) { ( machine_schedule m ) } {}
    }
    // `unwritten` says how many files the host did not take
    = . m unwritten ( files_settle m )
}

// ── system mode: MMIO side effects ───────────────────────────────
// PL011 DR writes accumulate in mem.uart during the instruction;
// after each step they are drained to the capture buffer (tests) or
// the host stdout (the command) — byte-exact, the same surface the
// user-mode fd-1 write path uses.
@ machine_drain_uart inout Machine m → v {
    : i n ( vec_len [u] . . m mem uart )
    ? == n 0 { ^ v } {}
    ? . m capture {
        : ~ i k 0
        ~ < k n {
            ( vec_push [u] . m out ( vec_at [u] . . m mem uart k ) )
            = k + k 1
        }
    } {
        ( write_bytes . . m mem uart )
    }
    = . . m mem uart ( vec_new [u] )
}

// An access outside the memory: a handler of SIGSEGV gets it, or the machine
// stops.
@ machine_fault inout Machine m i pc → v {
    : i addr . . m mem fault_addr
    : s why . . m mem fault
    = . . m mem fault ``
    ? ( signal_fault m SIGSEGV pc addr ) { ^ v } {}
    = . . m mem fault why
    = . . m mem fault_addr addr
    ( machine_stop_fault m )
}

// A load or store that faults must leave the registers as they were for a
// handler of SIGSEGV. What one can change is named by its register fields: as
// a general register, or as one of up to four vector registers from Rt on.
// Only a process with such a handler (Machine.precise) pays for this.
@ regs_keep inout Machine m i word → v {
    : ( Vec i ) k ( vec_new [i] )
    ( vec_push [i] k . . m cpu sp )
    ( vec_push [i] k ( cpu_rz . m cpu & word 31 ) )
    ( vec_push [i] k ( cpu_rz . m cpu & >> word 5 31 ) )
    ( vec_push [i] k ( cpu_rz . m cpu & >> word 10 31 ) )
    ( vec_push [i] k ( cpu_rz . m cpu & >> word 16 31 ) )
    : ~ i j 0
    ~ < j 5 {
        : i r ( kept_vector word j )
        ( vec_push [i] k ( fp_lo . m cpu r ) )
        ( vec_push [i] k ( fp_hi . m cpu r ) )
        = j + j 1
    }
    = . m kept k
}

// the vector registers a load can change: Rt to Rt+3, and Rt2 of a pair
@ kept_vector i word i j → i { ^ ? == j 4 & >> word 10 31 & + word j 31 }

@ regs_back inout Machine m i word → v {
    ? != ( vec_len [i] . m kept ) 15 { ^ v } {}
    = . . m cpu sp ( vec_at [i] . m kept 0 )
    ( cpu_wz . m cpu & word 31 ( vec_at [i] . m kept 1 ) )
    ( cpu_wz . m cpu & >> word 5 31 ( vec_at [i] . m kept 2 ) )
    ( cpu_wz . m cpu & >> word 10 31 ( vec_at [i] . m kept 3 ) )
    ( cpu_wz . m cpu & >> word 16 31 ( vec_at [i] . m kept 4 ) )
    : ~ i j 0
    ~ < j 5 {
        : i at + 5 * j 2
        ( fp_set128 . m cpu ( kept_vector word j ) ( vec_at [i] . m kept at ) ( vec_at [i] . m kept + at 1 ) )
        = j + j 1
    }
}

@ machine_step inout Machine m → v {
    ? <= . m fuel 0 {
        = . m stop `fuel exhausted`
        ^ v
    } {}
    = . m fuel - . m fuel 1
    = . m steps + . m steps 1
    : i pc . . m cpu pc
    : i word ( mem_r32 . m mem pc )
    ? ( mem_faulted . m mem ) { ( machine_fault m pc ) ^ v } {}
    // word, group and operation of what was decoded last at this place
    : i at & ^^ word >> word 13 8191
    : ~ i known ( vec_at [i] . m decoded at )
    ? != >> known 17 word {
        : i op1 ( a64_decode word )
        ? == op1 -1 {
            ( insn_refused m word pc )
            ^ v
        } {}
        = known | | << word 17 << ( op_group op1 ) 10 op1
        ( vec_set [i] . m decoded at known )
    } {}
    : i op & known 1023
    : i group & >> known 10 127
    ? . m trace { ( trace_insn m pc word op ) } {}
    // the default: PC advances by 4; a taken branch overwrites it
    = . . m cpu pc + pc 4
    ? . m precise { ( regs_keep m word ) } {}
    ( exec_insn m word op group pc )
    // system mode: drain the UART, then honor the test finisher
    ? . . m mem system {
        ( machine_drain_uart m )
        ? . . m mem finished {
            = . m exit_code . . m mem finish_code
            = . m stop `finisher`
        } {}
    } {}
    ? ( mem_faulted . m mem ) {
        ? . m precise { ( regs_back m word ) } {}
        ( machine_fault m pc )
    } {}
}

// Which executor carries an operation out, as a number: exec_insn's arms.
// The decode cache keeps it with the operation.
@ op_group i op → i {
    ? <= op 9 { ^ 0 } {}
    ? <= op 21 { ^ 1 } {}
    ? <= op 31 { ^ 2 } {}
    ? <= op 33 { ^ 3 } {}
    ? <= op 37 { ^ 4 } {}
    ? <= op 39 { ^ 5 } {}
    ? <= op 41 { ^ 6 } {}
    ? <= op 49 { ^ 7 } {}
    ? <= op 70 { ^ 8 } {}
    ? <= op 74 { ^ 9 } {}
    ? <= op 80 { ^ 10 } {}
    ? <= op OP_IC_IALLU { ^ 11 } {}
    ? >= op OP_FP_THREE { ^ 12 } {}
    ? <= op OP_SUBS_W_LSL12 { ^ 13 } {}
    ? <= op OP_BICS_REG { ^ 14 } {}
    ? <= op OP_ANDS_IMM { ^ 15 } {}
    ? <= op OP_MOVK_LSL48 { ^ 16 } {}
    ? <= op OP_BFM { ^ 17 } {}
    ? <= op OP_EXTR { ^ 18 } {}
    ? <= op OP_SUBS_EXT { ^ 19 } {}
    ? <= op OP_CBNZ_W { ^ 20 } {}
    ? <= op OP_TBNZ { ^ 21 } {}
    ? <= op OP_CCMP_REG { ^ 22 } {}
    ? <= op OP_CSNEG { ^ 23 } {}
    ? <= op OP_SDIV_W { ^ 24 } {}
    ? <= op OP_CLZ { ^ 25 } {}
    ? <= op OP_MSUB_W { ^ 26 } {}
    ? <= op OP_SMULH { ^ 27 } {}
    ? <= op OP_SBC { ^ 28 } {}
    ? <= op OP_LDP_PRE { ^ 29 } {}
    ? <= op OP_LDURSW_UNSCALED { ^ 30 } {}
    ? <= op OP_STR_PRE { ^ 31 } {}
    ? <= op OP_STR_REG { ^ 32 } {}
    ? <= op OP_LDAR { ^ 33 } {}
    ? & >= op OP_LDLIT_W <= op OP_PRFM_REG { ^ 34 } {}
    ? == op OP_LDRSH_REG { ^ 32 } {}
    ? == op OP_SMSUBL { ^ 27 } {}
    ? & >= op OP_LDNR <= op OP_LDNR_POST { ^ 35 } {}
    ? & >= op OP_DGH <= op OP_SMSTOP { ^ 36 } {}
    ? == op OP_SHIFTIMM_GEN { ^ 37 } {}
    ? & >= op OP_LDRH_PRE <= op OP_LDRSH_W_PRE { ^ 31 } {}
    ? == op OP_SHIFTIMM_SCALAR { ^ 38 } {}
    ? & >= op OP_BIC_REG_LSR <= op OP_BICS_REG_W_ASR { ^ 39 } {}
    ? & >= op OP_ADC_W <= op OP_SBCS_W { ^ 40 } {}
    ? == op OP_REV32_X { ^ 25 } {}
    ? & >= op OP_LDXRB <= op OP_LDARH { ^ 33 } {}
    ? == op OP_RORV { ^ 4 } {}
    ? == op OP_RORV_W { ^ 24 } {}
    ? & >= op OP_FCVT_S_D <= op OP_FCVT_D_S { ^ 41 } {}
    ? & >= op OP_SCVTF_S_W <= op OP_UCVTF_D_X { ^ 42 } {}
    ? & >= op OP_SCVTF_S_S <= op OP_UCVTF_D_D { ^ 43 } {}
    ? == op OP_MRS_MIDR_EL1 { ^ 11 } {}
    ? & >= op OP_LDST1_LANE_B <= op OP_LDST1_LANE_SD { ^ 44 } {}
    ? == op OP_ADDP_SCALAR { ^ 11 } {}
    ? <= op OP_LDR_Q { ^ 45 } {}
    ? <= op OP_LDUR_Q { ^ 46 } {}
    ? <= op OP_LDR_Q_PRE { ^ 47 } {}
    ? <= op OP_LDP_Q_PRE { ^ 48 } {}
    ? <= op OP_LDR_Q_REG { ^ 49 } {}
    ? == op OP_DUP_GEN { ^ 50 } {}
    ? == op OP_MOVI_GEN { ^ 51 } {}
    ? == op OP_LD1_MULTI { ^ 52 } {}
    ? == op OP_LD1_MULTI_POST { ^ 53 } {}
    ? == op OP_NEON_3SAME { ^ 54 } {}
    ? == op OP_NEON_2MISC { ^ 55 } {}
    ? == op OP_NEON_2MISC_HI { ^ 56 } {}
    ? == op OP_NEON_3DIFF { ^ 57 } {}
    ? == op OP_EXT { ^ 58 } {}
    ? == op OP_CHKFEAT { ^ 36 } {}
    ? == op OP_DUP_EL { ^ 59 } {}
    ? == op OP_INS_EL { ^ 59 } {}
    ? == op OP_SMOV { ^ 59 } {}
    ? == op OP_UMOV { ^ 59 } {}
    ? == op OP_INS_ELV { ^ 60 } {}
    ? == op OP_NEON_ACROSS { ^ 61 } {}
    ? == op OP_NEON_TBL { ^ 62 } {}
    ? >= op OP_UZP1 { ^ 63 } {}
    ^ 64
}

@ exec_insn inout Machine m i word i op i group i pc → v {
    ?? group {
        0 → { ( ex_alui m word op ) }
        1 → { ( ex_alur m word op ) }
        2 → { ( ex_movw m word op ) }
        3 → { ( ex_bitfield m word op ) }
        4 → { ( ex_misc2 m word op ) }
        5 → { ( ex_mul m word op ) }
        6 → { ( ex_cond m word op ) }
        7 → { ( ex_branch m word op pc ) }
        8 → { ( ex_loadstore m word op ) }
        9 → { ( ex_misc m word op pc ) }
        10 → { ( ex_ext m word op ) }
        11 → { ( ex_sys m word op ) }
        12 → { ( ex_class m word op ) }
        13 → { ( ex_alui2 m word op ) }
        14 → { ( ex_shreg m word op ) }
        15 → { ( ex_logimm m word op ) }
        16 → { ( ex_movw2 m word op ) }
        17 → { ( ex_bitfield2 m word op ) }
        18 → { ( ex_extr m word op ) }
        19 → { ( ex_extreg m word op ) }
        20 → { ( ex_cb2 m word op pc ) }
        21 → { ( ex_tb m word op pc ) }
        22 → { ( ex_ccmp m word op ) }
        23 → { ( ex_csel2 m word op ) }
        24 → { ( ex_src2 m word op ) }
        25 → { ( ex_src1 m word op ) }
        26 → { ( ex_madd2 m word op ) }
        27 → { ( ex_mull m word op ) }
        28 → { ( ex_carry m word op ) }
        29 → { ( ex_pair2 m word op ) }
        30 → { ( ex_unscaled2 m word op ) }
        31 → { ( ex_idx2 m word op ) }
        32 → { ( ex_regoff m word op ) }
        33 → { ( ex_excl m word op ) }
        34 → { ( ex_litload m word op pc ) }
        35 → { ( ex_lsrepl m word op ) }
        36 → {}
        37 → { ( ex_shiftimm m word ) }
        38 → { ( ex_shiftimm_scalar m word ) }
        39 → { ( ex_logshift m word ) }
        40 → { ( ex_carry2 m word ) }
        41 → { ( ex_fcvt m word op ) }
        42 → { ( ex_icvt m word op ) }
        43 → { ( ex_icvt_lane m word op ) }
        44 → { ( ex_lane1 m word op ) }
        45 → { ( ex_fpuoff m word op ) }
        46 → { ( ex_fpunscaled m word op ) }
        47 → { ( ex_fpidx m word op ) }
        48 → { ( ex_fppair m word op ) }
        49 → { ( ex_fpregoff m word op ) }
        50 → { ( ex_dup m word ) }
        51 → { ( ex_movi m word ) }
        52 → { ( ex_ldmulti m word F ) }
        53 → { ( ex_ldmulti m word T ) }
        54 → { ( ex_3same m word ) }
        55 → { ( ex_2misc m word ) }
        56 → { ( ex_2misc_hi m word ) }
        57 → { ( ex_3diff m word ) }
        58 → { ( ex_asimext m word ) }
        59 → { ( ex_copy m word op ) }
        60 → { ( ex_insv m word ) }
        61 → { ( ex_across m word ) }
        62 → { ( ex_tbl m word ) }
        63 → { ( ex_permute m word op ) }
        _ → { ( ex_fmov m word op ) }
    }
}

// ── alui: add/sub/adds/subs immediate (ops 0..9) ─────────────────
// Rn=31 is SP; Rd=31 is SP for the plain forms and ZR (discard) for
// the flag-setting forms — the cmp/cmn aliases.

@ ex_alui inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i imm ( a64_imm_extract ( a64_op_immfmt op ) word )
    : b isw >= op 5
    : i g ? isw - op 5 op
    : b issub | == g 2 == g 4
    : b sets | == g 3 == g 4
    ? isw {
        : i a ( cpu_rsp_w . m cpu rn )
        : i r & ? issub - a imm + a imm 0xFFFFFFFF
        ? sets {
            = . . m cpu nzcv ? issub ( nzcv_sub32 a imm r ) ( nzcv_add32 a imm r )
            ( cpu_wz_w . m cpu rd r )
        } {
            ( cpu_wsp_w . m cpu rd r )
        }
    } {
        : i a ( cpu_rsp . m cpu rn )
        : i r ? issub - a imm + a imm
        ? sets {
            = . . m cpu nzcv ? issub ( nzcv_sub64 a imm r ) ( nzcv_add64 a imm r )
            ( cpu_wz . m cpu rd r )
        } {
            ( cpu_wsp . m cpu rd r )
        }
    }
}

// ── alur: shifted register (ops 10..21) ──────────────────────────
// All of Rn/Rm/Rd are ZR at 31. The table fixes one shift per row:
// sub rows shift lsr, eor rows asr, the rest lsl.

// kind: 0 lsl, 1 lsr (logical), 2 asr (arithmetic)
@ shift64 i v i sh i kind → i {
    ?? kind {
        0 → { ^ << v sh }
        1 → {
            : u64 u # u64 v
            ^ # i >> u sh
        }
        _ → { ^ >> v sh }
    }
}

@ shift32 i v i sh i kind → i {
    : i v32 & v 0xFFFFFFFF
    : i s & sh 31
    ?? kind {
        0 → { ^ & << v32 s 0xFFFFFFFF }
        1 → {
            : u64 u # u64 v32
            ^ & # i >> u s 0xFFFFFFFF
        }
        _ → {
            : i se >> << v32 32 32
            ^ & >> se s 0xFFFFFFFF
        }
    }
}

// k: 0 add, 1 sub, 2 and, 3 orr, 4 eor, 5 ands (same op as and; the
// caller sets the flags)
@ alur_op i k i a i b → i {
    ?? k {
        0 → { ^ + a b }
        1 → { ^ - a b }
        2 → { ^ & a b }
        3 → { ^ | a b }
        4 → { ^ ^^ a b }
        _ → { ^ & a b }
    }
}

@ ex_alur inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i sh ( a64_imm_extract IMMF_SH6 word )
    : b isw >= op 16
    ? & isw >= sh 32 { ( stop_unknown m word ) ^ v } {}
    : i k ? isw - op 16 - op 10
    : i sk ? == k 1 1 ? == k 4 2 0
    : i b ( cpu_rz . m cpu rm )
    ? isw {
        : i a ( cpu_rz_w . m cpu rn )
        : i sv ( shift32 b sh sk )
        : i r & ( alur_op k a sv ) 0xFFFFFFFF
        ? == k 5 { = . . m cpu nzcv ( nzcv_logical r F ) } {}
        ( cpu_wz_w . m cpu rd r )
    } {
        : i a ( cpu_rz . m cpu rn )
        : i sv ( shift64 b sh sk )
        : i r ( alur_op k a sv )
        ? == k 5 { = . . m cpu nzcv ( nzcv_logical r T ) } {}
        ( cpu_wz . m cpu rd r )
    }
}

// ── movw: movz/movn/movk (ops 22..31) ─────────────────────────────
// The extracted immediate is already shifted; Rd=31 is ZR.

// kind*64 + shift: kind 0 movz, 1 movn, 2 movk
@ movw_ks i op → i {
    ?? op {
        22 → { ^ 0 }
        23 → { ^ 16 }
        24 → { ^ 64 }
        25 → { ^ 160 }
        26 → { ^ 0 }
        27 → { ^ 16 }
        28 → { ^ 64 }
        29 → { ^ 80 }
        30 → { ^ 128 }
        31 → { ^ 144 }
        _ → { ^ 0 }
    }
}

@ ex_movw inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i imm ( a64_imm_extract ( a64_op_immfmt op ) word )
    : i ks ( movw_ks op )
    : i kind / ks 64
    : i shift % ks 64
    ? >= op 26 {
        : i old ( cpu_rz_w . m cpu rd )
        : ~ i r imm
        ? == kind 1 { = r & ~ imm 0xFFFFFFFF } {}
        ? == kind 2 {
            : i mask << 65535 shift
            = r | & old ~ mask imm
        } {}
        ( cpu_wz_w . m cpu rd r )
    } {
        : i old ( cpu_rz . m cpu rd )
        : ~ i r imm
        ? == kind 1 { = r ~ imm } {}
        ? == kind 2 {
            : i mask << 65535 shift
            = r | & old ~ mask imm
        } {}
        ( cpu_wz . m cpu rd r )
    }
}

// ── bitfield: ubfm/sbfm (ops 32..33) ──────────────────────────────
// 64-bit only in the table (N=1). immr = bits 11:6, imms = bits 5:0
// of the BF12 immediate. These are the real encodings behind the
// lsl/lsr/asr immediate aliases.

// n low bits set; n in 1..64
@ bitmask i n → i {
    ? == n 64 { ^ -1 } {}
    ^ - << 1 n 1
}

// sign-extend v from bit n-1; n in 1..64
@ sext_n i v i n → i {
    ? == n 64 { ^ v } {}
    ^ >> << v - 64 n - 64 n
}

@ ex_bitfield inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i imm ( a64_imm_extract IMMF_BF12 word )
    : i immr >> imm 6
    : i imms & imm 63
    : i src ( cpu_rz . m cpu rn )
    : b isub == op OP_SBFM
    : ~ i res 0
    ? >= imms immr {
        // extract bits immr..imms to the bottom (ubfx/sbfx, and the
        // lsr/asr aliases); sbfm sign-extends from the top bit taken
        : i w + - imms immr 1
        : i ex & ( shift64 src immr 1 ) ( bitmask w )
        ? isub { = res ( sext_n ex w ) } { = res ex }
    } {
        // insert the low imms+1 bits at 64-immr (ubfiz/sbfiz, and the
        // lsl alias); sbfm sign-extends the inserted field first
        : i w + imms 1
        : ~ i low & src ( bitmask w )
        ? isub { = low ( sext_n low w ) } {}
        = res << low - 64 immr
    }
    ( cpu_wz . m cpu rd res )
}

// ── 2-source misc: lslv/lsrv/udiv/sdiv (ops 34..37) ───────────────
// A64 divides by zero give 0 (no trap), and sdiv of MIN by -1 gives
// MIN — NURL's / panics on both, so both are handled here.

: i I64_MIN - -9223372036854775807 1

@ ex_misc2 inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i a ( cpu_rz . m cpu rn )
    : i b ( cpu_rz . m cpu rm )
    ?? op {
        34 → { ( cpu_wz . m cpu rd << a & b 63 ) }
        35 → { ( cpu_wz . m cpu rd ( shift64 a & b 63 1 ) ) }
        36 → {
            ? == b 0 { ( cpu_wz . m cpu rd 0 ) } {
                : u64 ua # u64 a
                : u64 ub # u64 b
                ( cpu_wz . m cpu rd # i / ua ub )
            }
        }
        37 → {
            ? == b 0 { ( cpu_wz . m cpu rd 0 ) } {
                ? & == a I64_MIN == b -1 { ( cpu_wz . m cpu rd a ) } {
                    ( cpu_wz . m cpu rd / a b )
                }
            }
        }
        OP_RORV → { ( cpu_wz . m cpu rd ( ror64 a & b 63 ) ) }
        _ → {}
    }
}

// ── multiply: madd/msub (ops 38..39) ─────────────────────────────
// Ra=31 reads as ZR — the mul/mneg aliases. NURL's * wraps, as A64's.

@ ex_mul inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i ra ( a64_ra word )
    : i a ( cpu_rz . m cpu rn )
    : i b ( cpu_rz . m cpu rm )
    : i c ( cpu_rz . m cpu ra )
    ?? op {
        38 → { ( cpu_wz . m cpu rd + c * a b ) }
        39 → { ( cpu_wz . m cpu rd - c * a b ) }
        _ → {}
    }
}

// ── conditional select: csel/csinc (ops 40..41) ──────────────────
// The condition sits at bits 15:12; all registers are ZR at 31.

@ ex_cond inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i c & >> word 12 15
    : b take ( cond_holds . . m cpu nzcv c )
    : i a ( cpu_rz . m cpu rn )
    : i b ( cpu_rz . m cpu rm )
    ?? op {
        40 → { ( cpu_wz . m cpu rd ? take a b ) }
        41 → { ( cpu_wz . m cpu rd ? take a + b 1 ) }
        _ → {}
    }
}

// ── branches (ops 42..49) ────────────────────────────────────────
// PC was already advanced by 4; a taken branch overwrites it. bl/blr
// link x30 = the next instruction. Targets are pc-relative to the
// branch's own address (the pc argument).

@ ex_branch inout Machine m i word i op i pc → v {
    ?? op {
        42 → { = . . m cpu pc + pc ( a64_imm_extract IMMF_B26 word ) }
        43 → {
            ( cpu_wz . m cpu 30 + pc 4 )
            = . . m cpu pc + pc ( a64_imm_extract IMMF_B26 word )
        }
        44 → {
            : i c & word 15
            ? ( cond_holds . . m cpu nzcv c ) {
                = . . m cpu pc + pc ( a64_imm_extract IMMF_BCC word )
            } {}
        }
        45 → {
            : i rt ( a64_rd word )
            ? == ( cpu_rz . m cpu rt ) 0 {
                = . . m cpu pc + pc ( a64_imm_extract IMMF_CB19 word )
            } {}
        }
        46 → {
            : i rt ( a64_rd word )
            ? != ( cpu_rz . m cpu rt ) 0 {
                = . . m cpu pc + pc ( a64_imm_extract IMMF_CB19 word )
            } {}
        }
        47 → {
            : i target ( cpu_rz . m cpu ( a64_rn word ) )
            = . . m cpu pc target
        }
        48 → {
            // the target first: it may be x30 itself
            : i target ( cpu_rz . m cpu ( a64_rn word ) )
            ( cpu_wz . m cpu 30 + pc 4 )
            = . . m cpu pc target
        }
        49 → {
            : i target ( cpu_rz . m cpu ( a64_rn word ) )
            = . . m cpu pc target
        }
        _ → {}
    }
}

// ── loads and stores (ops 50..70) ────────────────────────────────
// The base Rn=31 is SP in every form; Rt/Rt2=31 is ZR (loads
// discard, stores write 0). Unsigned-offset immediates come out of
// a64_imm_extract already scaled; pre/post use the unscaled imm9;
// pairs use the scaled signed imm7. Sign-extending loads extend to
// 64 bits (x form) or 32 bits (.w form); plain sub-64-bit loads
// zero-extend into the 32-bit register.

@ ex_loadstore inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i ra ( a64_ra word )
    : i imm ( a64_imm_extract ( a64_op_immfmt op ) word )
    ? <= op 62 {
        // unsigned immediate offset
        : i addr + ( cpu_rsp . m cpu rn ) imm
        ?? op {
            50 → {
                : i val ( mem_r64 . m mem addr )
                ( cpu_wz . m cpu rd val )
            }
            51 → {
                : i val ( mem_r32 . m mem addr )
                ( cpu_wz_w . m cpu rd val )
            }
            52 → {
                : i val ( mem_r8 . m mem addr )
                ( cpu_wz_w . m cpu rd val )
            }
            53 → {
                : i val ( mem_r16 . m mem addr )
                ( cpu_wz_w . m cpu rd val )
            }
            54 → {
                : i val ( mem_r8 . m mem addr )
                ( cpu_wz . m cpu rd >> << val 56 56 )
            }
            55 → {
                : i val ( mem_r8 . m mem addr )
                ( cpu_wz_w . m cpu rd >> << val 56 56 )
            }
            56 → {
                : i val ( mem_r16 . m mem addr )
                ( cpu_wz . m cpu rd >> << val 48 48 )
            }
            57 → {
                : i val ( mem_r16 . m mem addr )
                ( cpu_wz_w . m cpu rd >> << val 48 48 )
            }
            58 → {
                : i val ( mem_r32 . m mem addr )
                ( cpu_wz . m cpu rd >> << val 32 32 )
            }
            59 → {
                : i val ( cpu_rz . m cpu rd )
                ( mem_w64 . m mem addr val )
            }
            60 → {
                : i val ( cpu_rz . m cpu rd )
                ( mem_w32 . m mem addr val )
            }
            61 → {
                : i val ( cpu_rz . m cpu rd )
                ( mem_w8 . m mem addr val )
            }
            62 → {
                : i val ( cpu_rz . m cpu rd )
                ( mem_w16 . m mem addr val )
            }
            _ → {}
        }
        ^ v
    } {}
    ? <= op 66 {
        // pre/post index, unscaled imm9; writeback goes to SP at 31
        : i base ( cpu_rsp . m cpu rn )
        ? | == op 63 == op 65 {
            : i addr + base imm
            ( cpu_wsp . m cpu rn addr )
            ? == op 63 {
                : i val ( mem_r64 . m mem addr )
                ( cpu_wz . m cpu rd val )
            } {
                : i val ( mem_r32 . m mem addr )
                ( cpu_wz_w . m cpu rd val )
            }
            ^ v
        } {}
        ? == op 64 {
            : i val ( mem_r64 . m mem base )
            ( cpu_wz . m cpu rd val )
            ( cpu_wsp . m cpu rn + base imm )
            ^ v
        } {}
        : i val ( mem_r32 . m mem base )
        ( cpu_wz_w . m cpu rd val )
        ( cpu_wsp . m cpu rn + base imm )
        ^ v
    } {}
    // register pair, scaled signed offset
    : i addr + ( cpu_rsp . m cpu rn ) imm
    ?? op {
        67 → {
            : i v0 ( mem_r64 . m mem addr )
            : i v1 ( mem_r64 . m mem + addr 8 )
            ( cpu_wz . m cpu rd v0 )
            ( cpu_wz . m cpu ra v1 )
        }
        68 → {
            : i v0 ( mem_r32 . m mem addr )
            : i v1 ( mem_r32 . m mem + addr 4 )
            ( cpu_wz_w . m cpu rd v0 )
            ( cpu_wz_w . m cpu ra v1 )
        }
        69 → {
            : i v0 ( cpu_rz . m cpu rd )
            : i v1 ( cpu_rz . m cpu ra )
            ( mem_w64 . m mem addr v0 )
            ( mem_w64 . m mem + addr 8 v1 )
        }
        70 → {
            : i v0 ( cpu_rz . m cpu rd )
            : i v1 ( cpu_rz . m cpu ra )
            ( mem_w32 . m mem addr v0 )
            ( mem_w32 . m mem + addr 4 v1 )
        }
        _ → {}
    }
}

// ── misc: nop/svc/adr/adrp (ops 71..74) ──────────────────────────

@ ex_misc inout Machine m i word i op i pc → v {
    ?? op {
        71 → { ^ v }
        72 → {
            // system mode has no exception vectors yet: svc stops the
            // machine with a named reason (documented limit)
            ? . . m mem system {
                = . m stop `svc in system mode (no exception vectors)`
            } {
                ( linux_syscall m )
                // a signal the call raised or let through is taken before the
                // next instruction
                ? != | | . . m signals pending . . m cpu pending . . m signals alarm_at 0 { ( signals_deliver m ) } {}
            }
        }
        73 → {
            : i imm ( a64_imm_extract IMMF_ADR word )
            ( cpu_wz . m cpu ( a64_rd word ) + pc imm )
        }
        74 → {
            : i imm ( a64_imm_extract IMMF_ADRP word )
            ( cpu_wz . m cpu ( a64_rd word ) + & pc ~ 4095 imm )
        }
        _ → {}
    }
}

// ── ext: the rows appended to the table on 2026-12-26 (ops 75..80) ──
// 75 ldur / 76 stur — unscaled signed imm9; the base Rn=31 is SP, Rt=31
// is ZR. 77 subs.reg — shifted-register subs (lsl variant), sets NZCV
// from the shifted operand; Rd=31 is ZR (the cmp alias). 78 eor.reg.lsl
// and 79 add.reg.lsr — shifted-register variants, no flags. 80 ldr.reg —
// register offset, option LSL scaled: address = rn + rm << 3.

@ ex_ext inout Machine m i word i op → v {
    ?? op {
        75 → {
            : i addr + ( cpu_rsp . m cpu ( a64_rn word ) ) ( a64_imm_extract IMMF_SIMM9 word )
            ( cpu_wz . m cpu ( a64_rd word ) ( mem_r64 . m mem addr ) )
        }
        76 → {
            : i addr + ( cpu_rsp . m cpu ( a64_rn word ) ) ( a64_imm_extract IMMF_SIMM9 word )
            ( mem_w64 . m mem addr ( cpu_rz . m cpu ( a64_rd word ) ) )
        }
        77 → {
            : i a ( cpu_rz . m cpu ( a64_rn word ) )
            : i b ( shift64 ( cpu_rz . m cpu ( a64_rm word ) ) ( a64_imm_extract IMMF_SH6 word ) 0 )
            : i r - a b
            = . . m cpu nzcv ( nzcv_sub64 a b r )
            ( cpu_wz . m cpu ( a64_rd word ) r )
        }
        78 → {
            : i b ( shift64 ( cpu_rz . m cpu ( a64_rm word ) ) ( a64_imm_extract IMMF_SH6 word ) 0 )
            ( cpu_wz . m cpu ( a64_rd word ) ^^ ( cpu_rz . m cpu ( a64_rn word ) ) b )
        }
        79 → {
            : i b ( shift64 ( cpu_rz . m cpu ( a64_rm word ) ) ( a64_imm_extract IMMF_SH6 word ) 1 )
            ( cpu_wz . m cpu ( a64_rd word ) + ( cpu_rz . m cpu ( a64_rn word ) ) b )
        }
        80 → { ( ex_regoff m word op ) }
        _ → { ( stop_unknown m word ) }
    }
}

// ── sys: the system-instruction rows (ops 81..113) ─────────────────
// bti / hints / pac / barriers / ic are no-ops in user mode: there is
// no branch protection to enforce, no other core to signal, and no
// cache maintenance to do. mrs/msr name the system register through
// the OP_ constant: TPIDR_EL0 and TPIDR2_EL0 are real storage (the
// cpu.nu fields — TPIDR_EL0 is the TLS base every errno access reads),
// DCZID_EL0 reports 512-byte blocks with dc zva permitted (DZPS=7,
// the value qemu-aarch64 8.2 reports — glibc's memset only takes its
// dc zva path when DZPS==4, so matching qemu keeps the reference and
// this emulator on the same memset path), CTR_EL0 reports the
// qemu-user-probed value 0x80038003 (DminLine=IminLine=3, 32-byte
// lines, CWG=8, bit31 set — probed with a directed guest on both
// sides; an earlier revision returned 0x40004 which diverged
// from the reference), MIDR_EL1 returns the qemu-user-probed
// 0x000f0510 (real hardware traps MIDR_EL1 at EL0; the fidelity
// target is the qemu-user reference machine profile, same
// justification class as AT_HWCAP=0), CNTVCT_EL0 is a
// monotonic counter derived from the step count at the CNTFRQ_EL0
// rate of 1 GHz, and the remaining registers read as 0. dc zva and
// dc gzva zero the 512-byte block containing the address (DZPS=7:
// block = 4 << 7 bytes); dc gva is a no-op (there are no allocation
// tags to flush). Any other word in this range stops the machine with
// `unknown instruction` — never a silent no-op.

// An instruction that the table or an executor does not have. The executor has
// changed nothing yet, so a handler of SIGILL finds the machine as it was.
@ stop_unknown inout Machine m i word → v { ( insn_refused m word - . . m cpu pc 4 ) }

@ insn_refused inout Machine m i word i pc → v {
    ? ( signal_fault m SIGILL pc pc ) {
        ? . m strace {
            : String line ( string_from `SIGILL for ` )
            ( em_hex line word )
            ( string_push_str line ` at ` )
            ( em_hex line pc )
            ( nurl_eprintln ( string_data line ) )
        } {}
        ^ v
    } {}
    = . m stop `unknown instruction`
    = . m bad_word word
}

@ ex_sys inout Machine m i word i op → v {
    ?? op {
        OP_MRS_TPIDR_EL0 → { ( cpu_wz . m cpu ( a64_rd word ) . . m cpu tpidr_el0 ) }
        OP_MRS_TPIDR2_EL0 → { ( cpu_wz . m cpu ( a64_rd word ) . . m cpu tpidr2_el0 ) }
        OP_MSR_TPIDR_EL0 → { = . . m cpu tpidr_el0 ( cpu_rz . m cpu ( a64_rd word ) ) }
        OP_MSR_TPIDR2_EL0 → { = . . m cpu tpidr2_el0 ( cpu_rz . m cpu ( a64_rd word ) ) }
        OP_MRS_DCZID_EL0 → { ( cpu_wz . m cpu ( a64_rd word ) 7 ) }
        OP_MRS_CTR_EL0 → { ( cpu_wz . m cpu ( a64_rd word ) 0x80038003 ) }
        OP_MRS_MIDR_EL1 → { ( cpu_wz . m cpu ( a64_rd word ) 0x000f0510 ) }
        // addp d, v.2d (op 466): wrapping u64 lane0 + lane1 of V[rn],
        // written to the low 64 of V[rd] with the upper 64 zeroed
        // (fp_set_d). Lanes are read before the write, so rd == rn is
        // safe. Semantics proven byte-exact vs qemu (tests/guests/
        // addp.s); see the a64.isa row comment.
        OP_ADDP_SCALAR → {
            : i rn ( a64_rn word )
            : i lo ( fp_lo . m cpu rn )
            : i hi ( fp_hi . m cpu rn )
            ( fp_set_d . m cpu ( a64_rd word ) & + lo hi ( bitmask 64 ) )
        }
        OP_MRS_CNTVCT_EL0 → {
            : i st . m steps
            ( cpu_wz . m cpu ( a64_rd word ) * st 1000 )
        }
        OP_MRS_CNTFRQ_EL0 → { ( cpu_wz . m cpu ( a64_rd word ) 1000000000 ) }
        OP_MRS_SPSEL → { ( cpu_wz . m cpu ( a64_rd word ) 0 ) }
        OP_MRS_DAIF → { ( cpu_wz . m cpu ( a64_rd word ) 0 ) }
        OP_MRS_FPSR → { ( cpu_wz . m cpu ( a64_rd word ) 0 ) }
        OP_MRS_FPCR → { ( cpu_wz . m cpu ( a64_rd word ) 0 ) }
        OP_MRS_GCSPR_EL0 → { ( cpu_wz . m cpu ( a64_rd word ) 0 ) }
        OP_DC_ZVA → { ( ex_dczva m word ) }
        OP_DC_GZVA → { ( ex_dczva m word ) }
        OP_DC_GVA → { ^ v }
        OP_BTI → { ^ v }
        OP_BTI_C → { ^ v }
        OP_BTI_J → { ^ v }
        OP_BTI_JC → { ^ v }
        OP_YIELD → { ^ v }
        OP_WFE → { ^ v }
        OP_WFI → { ^ v }
        OP_SEV → { ^ v }
        OP_SEVL → { ^ v }
        OP_PACIASP → { ^ v }
        OP_AUTIASP → { ^ v }
        OP_PACIBSP → { ^ v }
        OP_AUTIBSP → { ^ v }
        OP_DMB → { ^ v }
        OP_DSB → { ^ v }
        OP_ISB → { ^ v }
        OP_IC_IALLU → { ^ v }
        // FEAT_CHK: qemu-aarch64 8.2 executes chkfeat as a no-op for
        // every x16 value (verified with a .inst guest); we match it.
        OP_CHKFEAT → { ^ v }
        _ → { ( stop_unknown m word ) }
    }
}

// dc zva: zero the 512-byte block containing the address register
// (which sits in the rd field; DCZID_EL0 DZPS=7 means block =
// 4 << 7 = 512 bytes, 64 words). Bounds come from mem_w64's own
// fault — machine_step checks mem_faulted after exec_insn returns.
@ ex_dczva inout Machine m i word → v {
    : i base & ( cpu_rz . m cpu ( a64_rd word ) ) ~ 511
    : ~ i off 0
    ~ <= off 504 {
        ( mem_w64 . m mem + base off 0 )
        = off + off 8
    }
}

// ── integer rows: ops 114..277 ────────────────────────────────
// The scalar-integer rows added for real libc binaries (see
// a64/isa/a64.isa). Grouped by encoding family; every group notes its
// register-31 rule. All shifted-register, logical, conditional and
// multiply forms read ZR at 31 and discard writes to 31; add/sub
// immediate and extended forms read SP as base and write SP as dest
// (ZR as dest for the flag-setting forms); load/store bases read SP
// and pre/post writeback goes to SP.

// ── small helpers ────────────────────────────────────────────────

// the logical-immediate bitmask (ARM's DecodeBitMasks). imm packs
// N(12) immr(11:6) imms(5:0); isw selects the 32-bit result mask.
@ decode_bitmask i imm b isw → i {
    : i n & >> imm 12 1
    : i immr & >> imm 6 63
    : i imms & imm 63
    : i v | << n 6 ^^ imms 63
    : ~ i len -1
    : ~ i k 6
    ~ >= k 0 {
        ? & == len -1 != & v << 1 k 0 { = len k } {}
        = k - k 1
    }
    ? < len 1 { ^ 0 } {}
    : i levels - << 1 len 1
    : i s & imms levels
    : i r & immr levels
    ? == s levels { ^ 0 } {}
    : i esize << 1 len
    : i welem - << 1 + s 1 1
    : ~ i wmask 0
    : ~ i pos 0
    ~ < pos 64 {
        = wmask | wmask << welem pos
        = pos + pos esize
    }
    ? == r 0 { ^ ? isw & wmask 0xFFFFFFFF wmask } {}
    : i emask ( bitmask esize )
    : ~ i res 0
    = pos 0
    ~ < pos 64 {
        : i e & >> wmask pos emask
        : i lo >> e r
        : i hi << e - esize r
        : i e2 & | lo hi emask
        = res | res << e2 pos
        = pos + pos esize
    }
    ? isw { ^ & res 0xFFFFFFFF } {}
    ^ res
}

// extend rm per the option field: 0 uxtb 1 uxth 2 uxtw 3 uxtx
// 4 sxtb 5 sxth 6 sxtw 7 sxtx
@ extend_rm i rm i option → i {
    ?? option {
        0 → { ^ & rm 255 }
        1 → { ^ & rm 65535 }
        2 → { ^ & rm 0xFFFFFFFF }
        3 → { ^ rm }
        4 → { ^ >> << & rm 255 56 56 }
        5 → { ^ >> << & rm 65535 48 48 }
        6 → { ^ >> << & rm 0xFFFFFFFF 32 32 }
        _ → { ^ rm }
    }
}

@ ror64 i v i sh → i {
    ? == sh 0 { ^ v } {}
    : u64 u # u64 v
    ^ | # i >> u sh << v - 64 sh
}

@ ror32 i v i sh → i {
    : i v32 & v 0xFFFFFFFF
    : i s & sh 31
    ? == s 0 { ^ v32 } {}
    : u64 u # u64 v32
    ^ & | # i >> u s << v32 - 32 s 0xFFFFFFFF
}

// shift by kind: 0 lsl 1 lsr 2 asr 3 ror; isw selects the 32-bit form
@ shift_by i v i sh i kind b isw → i {
    ? isw {
        ? == kind 3 { ^ ( ror32 v sh ) } { ^ ( shift32 v sh kind ) }
    } {
        ? == kind 3 { ^ ( ror64 v sh ) } { ^ ( shift64 v sh kind ) }
    }
}

@ clz64 i v → i {
    ? == v 0 { ^ 64 } {}
    : ~ i n 0
    : ~ i x v
    ~ >= x 0 {
        = n + n 1
        = x << x 1
    }
    ^ n
}

@ clz32 i v → i {
    : i v32 & v 0xFFFFFFFF
    ? == v32 0 { ^ 32 } {}
    ^ ( clz64 << v32 32 )
}

@ rev64 i v → i {
    : ~ i r 0
    : ~ i k 0
    ~ < k 8 {
        = r | << r 8 & >> v * k 8 255
        = k + k 1
    }
    ^ r
}

@ rev32 i v → i {
    : i v32 & v 0xFFFFFFFF
    : ~ i r 0
    : ~ i k 0
    ~ < k 4 {
        = r | << r 8 & >> v32 * k 8 255
        = k + k 1
    }
    ^ r
}

@ rev32_x i v → i {
    // reverse the bytes inside each 32-bit word of the 64-bit
    // register: the low and high words are swapped independently
    : i lo ( rev32 v )
    : i sh >> v 32
    : i hi ( rev32 sh )
    ^ | lo << hi 32
}

// reverse the bytes inside each 16-bit halfword of the low 32 bits
@ rev16_32 i v → i {
    : i v32 & v 0xFFFFFFFF
    : i lo & v32 65535
    : i hi & >> v32 16 65535
    : i rlo | << & lo 255 8 >> lo 8
    : i rhi | << & hi 255 8 >> hi 8
    ^ | << rhi 16 rlo
}

@ rbit64 i v → i {
    : ~ i r 0
    : ~ i k 0
    ~ < k 64 {
        = r | << r 1 & >> v k 1
        = k + k 1
    }
    ^ r
}

@ rbit32 i v → i {
    : i v32 & v 0xFFFFFFFF
    : ~ i r 0
    : ~ i k 0
    ~ < k 32 {
        = r | << r 1 & >> v32 k 1
        = k + k 1
    }
    ^ r
}

// high 64 bits of the unsigned 64x64 product, in wrapping arithmetic.
// NURL's >> on i is ARITHMETIC (sign-extending), so every shift here
// that must be logical casts its operand to u64 first — an i shift
// sign-extends when bit 63 is set and corrupts the high word (found
// via glibc's __gen_tempname magic-number division: umulh off by
// 2^20 for half of all random inputs).
@ umulh64 i a i b → i {
    : u64 au # u64 a
    : u64 bu # u64 b
    : i al & a 0xFFFFFFFF
    : i bl & b 0xFFFFFFFF
    : i ah # i >> au 32
    : i bh # i >> bu 32
    : i ll * al bl
    : i lh * al bh
    : i hl * ah bl
    : i hh * ah bh
    : u64 s1 # u64 + lh hl
    : b c1 < s1 # u64 lh
    : u64 s2 # u64 + s1 >> # u64 ll 32
    : b c2 < s2 s1
    : i mid + + lh hl >> # u64 ll 32
    : i carry + ? c1 1 0 ? c2 1 0
    ^ + + hh >> # u64 mid 32 << carry 32
}

@ smulh64 i a i b → i {
    : ~ i r ( umulh64 a b )
    ? < a 0 { = r - r b } {}
    ? < b 0 { = r - r a } {}
    ^ r
}

// ── 114..119: add/sub/adds/subs immediate, lsl #12 ────────────────
// Rn=31 is SP; Rd=31 is SP for the plain forms, ZR for the
// flag-setting forms (the cmp/cmn aliases).

@ ex_alui2 inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i imm ( a64_imm_extract IMMF_IMM12S word )
    : b isw >= op OP_ADDS_W_LSL12
    : b issub | | | == op OP_SUB_LSL12 == op OP_SUBS_LSL12 == op OP_SUB_W_LSL12 == op OP_SUBS_W_LSL12
    : b sets | | | == op OP_ADDS_LSL12 == op OP_SUBS_LSL12 == op OP_ADDS_W_LSL12 == op OP_SUBS_W_LSL12
    ? isw {
        : i a ( cpu_rsp_w . m cpu rn )
        : i r & ? issub - a imm + a imm 0xFFFFFFFF
        ? sets {
            = . . m cpu nzcv ? issub ( nzcv_sub32 a imm r ) ( nzcv_add32 a imm r )
            ( cpu_wz_w . m cpu rd r )
        } {
            ( cpu_wsp_w . m cpu rd r )
        }
    } {
        : i a ( cpu_rsp . m cpu rn )
        : i r ? issub - a imm + a imm
        ? sets {
            = . . m cpu nzcv ? issub ( nzcv_sub64 a imm r ) ( nzcv_add64 a imm r )
            ( cpu_wz . m cpu rd r )
        } {
            ( cpu_wsp . m cpu rd r )
        }
    }
}

// ── 120..153: shifted register, arithmetic and logical ────────────
// params packs isw*10000 + kind*100 + shift*10 + sets; kind: 0 add
// 1 sub 2 adds 3 subs 4 and 5 bic 6 orr 7 orn 8 eor 9 ands 10 bics;
// shift: 0 lsl 1 lsr 2 asr 3 ror.

@ shreg_params i op → i {
    ?? op {
        OP_ADD_REG_W_LSR → { ^ 10010 }
        OP_ADD_REG_W_ASR → { ^ 10020 }
        OP_ADDS_REG_W → { ^ 10201 }
        OP_SUB_REG_W_LSL → { ^ 10100 }
        OP_SUB_REG_W_ASR → { ^ 10120 }
        OP_SUBS_REG_W → { ^ 10301 }
        OP_SUBS_REG_W_LSR → { ^ 10311 }
        OP_SUBS_REG_W_ASR → { ^ 10321 }
        OP_ADD_REG_ASR → { ^ 20 }
        OP_ADDS_REG → { ^ 201 }
        OP_SUB_REG_LSL → { ^ 100 }
        OP_SUB_REG_ASR → { ^ 120 }
        OP_SUBS_REG_LSR → { ^ 311 }
        OP_SUBS_REG_ASR → { ^ 321 }
        OP_BIC_REG_W → { ^ 10500 }
        OP_AND_REG_W_LSR → { ^ 10410 }
        OP_AND_REG_W_ASR → { ^ 10420 }
        OP_BIC_REG_W_ASR → { ^ 10520 }
        OP_ORN_REG_W → { ^ 10700 }
        OP_ORR_REG_W_LSR → { ^ 10610 }
        OP_ORR_REG_W_ASR → { ^ 10620 }
        OP_EOR_REG_W_LSL → { ^ 10800 }
        OP_EOR_REG_W_LSR → { ^ 10810 }
        OP_EOR_REG_W_ROR → { ^ 10830 }
        OP_BICS_REG_W → { ^ 11001 }
        OP_ANDS_REG_W_LSR → { ^ 10411 }
        OP_BIC_REG → { ^ 500 }
        OP_AND_REG_LSR → { ^ 410 }
        OP_BIC_REG_ASR → { ^ 520 }
        OP_ORN_REG → { ^ 700 }
        OP_ORR_REG_LSR → { ^ 610 }
        OP_EOR_REG_LSR → { ^ 810 }
        OP_EOR_REG_ROR → { ^ 830 }
        OP_BICS_REG → { ^ 1001 }
        _ → { ^ 0 }
    }
}

@ ex_shreg inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i sh ( a64_imm_extract IMMF_SH6 word )
    : i p ( shreg_params op )
    : b isw >= p 10000
    ? & isw >= sh 32 { ( stop_unknown m word ) ^ v } {}
    : i kind / % p 10000 100
    : i shift / % p 100 10
    : b sets == % p 10 1
    : i a ? isw ( cpu_rz_w . m cpu rn ) ( cpu_rz . m cpu rn )
    : i b0 ? isw ( cpu_rz_w . m cpu rm ) ( cpu_rz . m cpu rm )
    : ~ i b ( shift_by b0 sh shift isw )
    ? isw { = b & b 0xFFFFFFFF } {}
    ? < kind 4 {
        : b issub | == kind 1 == kind 3
        : ~ i r ? issub - a b + a b
        ? isw { = r & r 0xFFFFFFFF } {}
        ? sets {
            ? isw {
                = . . m cpu nzcv ? issub ( nzcv_sub32 a b r ) ( nzcv_add32 a b r )
            } {
                = . . m cpu nzcv ? issub ( nzcv_sub64 a b r ) ( nzcv_add64 a b r )
            }
        } {}
        ? isw { ( cpu_wz_w . m cpu rd r ) } { ( cpu_wz . m cpu rd r ) }
        ^ v
    } {}
    : ~ i r 0
    ?? kind {
        4 → { = r & a b }
        5 → { = r & a ~ b }
        6 → { = r | a b }
        7 → { = r | a ~ b }
        8 → { = r ^^ a b }
        9 → { = r & a b }
        _ → { = r & a ~ b }
    }
    ? isw { = r & r 0xFFFFFFFF } {}
    ? sets { = . . m cpu nzcv ( nzcv_logical r ! isw ) } {}
    ? isw { ( cpu_wz_w . m cpu rd r ) } { ( cpu_wz . m cpu rd r ) }
}

// ── 154..161: logical immediate ──────────────────────────────────
// kind by position: 0 and 1 orr 2 eor 3 ands; ands sets N/Z.

@ ex_logimm inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i imm ( a64_imm_extract IMMF_LOGIC word )
    : b isw <= op OP_ANDS_IMM_W
    : i bm ( decode_bitmask imm isw )
    // no mask is 0: that is how a reserved immediate comes back
    ? | == bm 0 & isw != & >> imm 12 1 0 { ( stop_unknown m word ) ^ v } {}
    : i a ? isw ( cpu_rz_w . m cpu rn ) ( cpu_rz . m cpu rn )
    : i k % - op OP_AND_IMM_W 4
    : ~ i r 0
    ?? k {
        0 → { = r & a bm }
        1 → { = r | a bm }
        2 → { = r ^^ a bm }
        _ → { = r & a bm }
    }
    ? isw { = r & r 0xFFFFFFFF } {}
    ? == k 3 { = . . m cpu nzcv ( nzcv_logical r ! isw ) } {}
    // register 31 is sp but for ands
    ? == k 3 {
        ? isw { ( cpu_wz_w . m cpu rd r ) } { ( cpu_wz . m cpu rd r ) }
    } {
        ? isw { ( cpu_wsp_w . m cpu rd r ) } { ( cpu_wsp . m cpu rd r ) }
    }
}

// ── 162..169: move wide, the missing hw variants (64-bit) ────────

@ movw2_shift i op → i {
    ?? op {
        OP_MOVN_LSL16 → { ^ 16 }
        OP_MOVN_LSL32 → { ^ 32 }
        OP_MOVN_LSL48 → { ^ 48 }
        OP_MOVZ_LSL32 → { ^ 32 }
        OP_MOVZ_LSL48 → { ^ 48 }
        OP_MOVK → { ^ 0 }
        OP_MOVK_LSL16 → { ^ 16 }
        _ → { ^ 48 }
    }
}

@ ex_movw2 inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i imm ( a64_imm_extract ( a64_op_immfmt op ) word )
    : i kind ? <= op OP_MOVN_LSL48 1 ? <= op OP_MOVZ_LSL48 0 2
    : i shift ( movw2_shift op )
    : i old ( cpu_rz . m cpu rd )
    : ~ i r imm
    ? == kind 1 { = r ~ imm } {}
    ? == kind 2 {
        : i mask << 65535 shift
        = r | & old ~ mask imm
    } {}
    ( cpu_wz . m cpu rd r )
}

// ── 170..173: bitfield, 32-bit forms and bfm ─────────────────────
// bfm needs the old destination (bfi/bfxil insert into it).

@ ex_bitfield2 inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i imm ( a64_imm_extract IMMF_BF12 word )
    : ~ i immr >> imm 6
    : ~ i imms & imm 63
    : b isw | | == op OP_SBFM_W == op OP_BFM_W == op OP_UBFM_W
    : i W ? isw 32 64
    ? & isw | >= immr 32 >= imms 32 { ( stop_unknown m word ) ^ v } {}
    : i src ? isw ( cpu_rz_w . m cpu rn ) ( cpu_rz . m cpu rn )
    : b issub | == op OP_SBFM_W == op OP_SBFM
    : b isbfm | == op OP_BFM_W == op OP_BFM
    : ~ i res 0
    ? >= imms immr {
        : i w + - imms immr 1
        : i ex & ( shift64 src immr 1 ) ( bitmask w )
        ? isbfm {
            : i dst ( cpu_rz . m cpu rd )
            = res | & dst ~ ( bitmask w ) ex
        } {
            ? issub { = res ( sext_n ex w ) } { = res ex }
        }
    } {
        : i w + imms 1
        : i pos - W immr
        : ~ i low & src ( bitmask w )
        ? issub { = low ( sext_n low w ) } {}
        ? isbfm {
            : i dst ( cpu_rz . m cpu rd )
            : i fmask << ( bitmask w ) pos
            = res | & dst ~ fmask << low pos
        } {
            = res << low pos
        }
    }
    ? isw { ( cpu_wz_w . m cpu rd res ) } { ( cpu_wz . m cpu rd res ) }
}

// ── 174..175: extract (the ror immediate alias) ──────────────────

@ ex_extr inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i imm ( a64_imm_extract IMMF_EXTR word )
    : b isw == op OP_EXTR_W
    : i W ? isw 32 64
    : i sh ? isw & imm 31 & imm 63
    ? & isw >= imm 32 { ( stop_unknown m word ) ^ v } {}
    : i a ? isw ( cpu_rz_w . m cpu rn ) ( cpu_rz . m cpu rn )
    : i b ? isw ( cpu_rz_w . m cpu rm ) ( cpu_rz . m cpu rm )
    : ~ i r b
    ? != sh 0 {
        : u64 ub # u64 b
        = r | # i >> ub sh << a - W sh
    } {}
    ? isw { = r & r 0xFFFFFFFF ( cpu_wz_w . m cpu rd r ) } { ( cpu_wz . m cpu rd r ) }
}

// ── 176..183: add/sub extended register ──────────────────────────
// Rn=31 is SP; Rd=31 is SP for the plain forms, ZR for the
// flag-setting forms.

@ ex_extreg inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i imm ( a64_imm_extract IMMF_EXTI word )
    : i option >> imm 3
    : i scale & imm 7
    ? > scale 4 { ( stop_unknown m word ) ^ v } {}
    : b isw <= op OP_SUBS_EXT_W
    : b issub | | | == op OP_SUB_EXT_W == op OP_SUBS_EXT_W == op OP_SUB_EXT == op OP_SUBS_EXT
    : b sets | | | == op OP_ADDS_EXT_W == op OP_SUBS_EXT_W == op OP_ADDS_EXT == op OP_SUBS_EXT
    : i a ? isw ( cpu_rsp_w . m cpu rn ) ( cpu_rsp . m cpu rn )
    : ~ i b << ( extend_rm ( cpu_rz . m cpu rm ) option ) scale
    ? isw { = b & b 0xFFFFFFFF } {}
    : ~ i r ? issub - a b + a b
    ? isw { = r & r 0xFFFFFFFF } {}
    ? sets {
        ? isw {
            = . . m cpu nzcv ? issub ( nzcv_sub32 a b r ) ( nzcv_add32 a b r )
        } {
            = . . m cpu nzcv ? issub ( nzcv_sub64 a b r ) ( nzcv_add64 a b r )
        }
    } {}
    ? sets {
        ? isw { ( cpu_wz_w . m cpu rd r ) } { ( cpu_wz . m cpu rd r ) }
    } {
        ? isw { ( cpu_wsp_w . m cpu rd r ) } { ( cpu_wsp . m cpu rd r ) }
    }
}

// ── 184..185: compare and branch, 32-bit ─────────────────────────

@ ex_cb2 inout Machine m i word i op i pc → v {
    : i rt ( a64_rd word )
    : b zero == ( cpu_rz_w . m cpu rt ) 0
    : b take ? == op OP_CBZ_W zero ! zero
    ? take { = . . m cpu pc + pc ( a64_imm_extract IMMF_CB19 word ) } {}
}

// ── 186..187: test and branch ────────────────────────────────────
// The TB14 immediate packs the bit number in the low 6 bits and the
// sign-extended byte offset above them.

@ ex_tb inout Machine m i word i op i pc → v {
    : i rt ( a64_rd word )
    : i imm ( a64_imm_extract IMMF_TB14 word )
    : i bitnum & imm 63
    : i offset >> imm 6
    : i bit & >> ( cpu_rz . m cpu rt ) bitnum 1
    : b take ? == op OP_TBZ == bit 0 != bit 0
    ? take { = . . m cpu pc + pc offset } {}
}

// ── 188..193: conditional compare ────────────────────────────────
// If the condition holds, the flags come from the compare; otherwise
// they are replaced by the nzcv immediate (bits 3:0 → N,Z,C,V at
// 31:28). ccmn adds instead of subtracting.

@ ex_ccmp inout Machine m i word i op → v {
    : i rn ( a64_rn word )
    : i c & >> word 12 15
    : i imm ( a64_imm_extract ( a64_op_immfmt op ) word )
    : b isw | | == op OP_CCMP_IMM_W == op OP_CCMN_IMM_W == op OP_CCMP_REG_W
    : b isadd | == op OP_CCMN_IMM_W == op OP_CCMN_IMM
    : b isreg >= op OP_CCMP_REG_W
    : i nzcvi & imm 15
    ? ( cond_holds . . m cpu nzcv c ) {
        : i a ? isw ( cpu_rz_w . m cpu rn ) ( cpu_rz . m cpu rn )
        : i b ? isreg ? isw ( cpu_rz_w . m cpu ( a64_rm word ) ) ( cpu_rz . m cpu ( a64_rm word ) ) >> imm 4
        : ~ i r ? isadd + a b - a b
        ? isw { = r & r 0xFFFFFFFF } {}
        ? isw {
            = . . m cpu nzcv ? isadd ( nzcv_add32 a b r ) ( nzcv_sub32 a b r )
        } {
            = . . m cpu nzcv ? isadd ( nzcv_add64 a b r ) ( nzcv_sub64 a b r )
        }
    } {
        = . . m cpu nzcv << nzcvi 28
    }
}

// ── 194..199: conditional select, the missing forms ──────────────

@ ex_csel2 inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i c & >> word 12 15
    : b take ( cond_holds . . m cpu nzcv c )
    : b isw <= op OP_CSNEG_W
    : i a ? isw ( cpu_rz_w . m cpu rn ) ( cpu_rz . m cpu rn )
    : i b ? isw ( cpu_rz_w . m cpu rm ) ( cpu_rz . m cpu rm )
    : ~ i r ? take a b
    ? ! take {
        ?? op {
            OP_CSINC_W → { = r + b 1 }
            OP_CSINV_W → { = r ~ b }
            OP_CSNEG_W → { = r - 0 b }
            OP_CSINV → { = r ~ b }
            OP_CSNEG → { = r - 0 b }
            _ → {}
        }
    } {}
    ? isw { = r & r 0xFFFFFFFF ( cpu_wz_w . m cpu rd r ) } { ( cpu_wz . m cpu rd r ) }
}

// ── 200..205: 2-source, 32-bit forms and asrv ────────────────────
// A64 divides by zero give 0 and sdiv of MIN by -1 gives MIN.

@ ex_src2 inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : b isw != op OP_ASRV
    : i a ? isw ( cpu_rz_w . m cpu rn ) ( cpu_rz . m cpu rn )
    : i b ? isw ( cpu_rz_w . m cpu rm ) ( cpu_rz . m cpu rm )
    : i sh & b ? isw 31 63
    ?? op {
        OP_LSLV_W → { ( cpu_wz_w . m cpu rd & << a sh 0xFFFFFFFF ) }
        OP_LSRV_W → { ( cpu_wz_w . m cpu rd ( shift32 a sh 1 ) ) }
        OP_ASRV_W → { ( cpu_wz_w . m cpu rd ( shift32 a sh 2 ) ) }
        OP_ASRV → { ( cpu_wz . m cpu rd ( shift64 a sh 2 ) ) }
        OP_RORV_W → { ( cpu_wz_w . m cpu rd ( ror32 a sh ) ) }
        OP_UDIV_W → {
            ? == b 0 { ( cpu_wz_w . m cpu rd 0 ) } {
                : u64 ua # u64 a
                : u64 ub # u64 b
                ( cpu_wz_w . m cpu rd # i / ua ub )
            }
        }
        OP_SDIV_W → {
            ? == b 0 { ( cpu_wz_w . m cpu rd 0 ) } {
                : i sa >> << a 32 32
                : i sb >> << b 32 32
                ? & == sa - -2147483647 1 == sb -1 { ( cpu_wz_w . m cpu rd sa ) } {
                    ( cpu_wz_w . m cpu rd / sa sb )
                }
            }
        }
        _ → {}
    }
}

// ── 206..212: 1-source: rbit/rev16/rev/clz ───────────────────────

@ ex_src1 inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i a ( cpu_rz . m cpu ( a64_rn word ) )
    ?? op {
        OP_RBIT_W → { ( cpu_wz_w . m cpu rd ( rbit32 a ) ) }
        OP_REV16_W → { ( cpu_wz_w . m cpu rd ( rev16_32 a ) ) }
        OP_REV_W → { ( cpu_wz_w . m cpu rd ( rev32 a ) ) }
        OP_CLZ_W → { ( cpu_wz_w . m cpu rd ( clz32 a ) ) }
        OP_RBIT → { ( cpu_wz . m cpu rd ( rbit64 a ) ) }
        OP_REV → { ( cpu_wz . m cpu rd ( rev64 a ) ) }
        OP_REV32_X → { ( cpu_wz . m cpu rd ( rev32_x a ) ) }
        OP_CLZ → { ( cpu_wz . m cpu rd ( clz64 a ) ) }
        _ → {}
    }
}

// ── 213..214: madd/msub, 32-bit ──────────────────────────────────

@ ex_madd2 inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i a ( cpu_rz_w . m cpu ( a64_rn word ) )
    : i b ( cpu_rz_w . m cpu ( a64_rm word ) )
    : i c ( cpu_rz_w . m cpu ( a64_ra word ) )
    : i r ? == op OP_MADD_W + c * a b - c * a b
    ( cpu_wz_w . m cpu rd r )
}

// ── 215..219: long multiply and multiply-high ────────────────────
// umaddl/umsubl/smaddl: 32x32 → 64 plus/minus the 64-bit Ra.
// umulh/smulh: the high 64 bits of the 64x64 product.

@ ex_mull inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    ?? op {
        OP_UMADDL → {
            : i a ( cpu_rz_w . m cpu ( a64_rn word ) )
            : i b ( cpu_rz_w . m cpu ( a64_rm word ) )
            : i c ( cpu_rz . m cpu ( a64_ra word ) )
            ( cpu_wz . m cpu rd + c * a b )
        }
        OP_UMSUBL → {
            : i a ( cpu_rz_w . m cpu ( a64_rn word ) )
            : i b ( cpu_rz_w . m cpu ( a64_rm word ) )
            : i c ( cpu_rz . m cpu ( a64_ra word ) )
            ( cpu_wz . m cpu rd - c * a b )
        }
        OP_SMADDL → {
            : i sa >> << ( cpu_rz_w . m cpu ( a64_rn word ) ) 32 32
            : i sb >> << ( cpu_rz_w . m cpu ( a64_rm word ) ) 32 32
            : i c ( cpu_rz . m cpu ( a64_ra word ) )
            ( cpu_wz . m cpu rd + c * sa sb )
        }
        OP_SMSUBL → {
            : i sa >> << ( cpu_rz_w . m cpu ( a64_rn word ) ) 32 32
            : i sb >> << ( cpu_rz_w . m cpu ( a64_rm word ) ) 32 32
            : i c ( cpu_rz . m cpu ( a64_ra word ) )
            ( cpu_wz . m cpu rd - c * sa sb )
        }
        OP_UMULH → {
            ( cpu_wz . m cpu rd ( umulh64 ( cpu_rz . m cpu ( a64_rn word ) ) ( cpu_rz . m cpu ( a64_rm word ) ) ) )
        }
        OP_SMULH → {
            ( cpu_wz . m cpu rd ( smulh64 ( cpu_rz . m cpu ( a64_rn word ) ) ( cpu_rz . m cpu ( a64_rm word ) ) ) )
        }
        _ → {}
    }
}

// ── 220..222: add/sub with carry (no flags set) ──────────────────

@ ex_carry inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : b isw == op OP_SBC_W
    : i a ? isw ( cpu_rz_w . m cpu ( a64_rn word ) ) ( cpu_rz . m cpu ( a64_rn word ) )
    : i b ? isw ( cpu_rz_w . m cpu ( a64_rm word ) ) ( cpu_rz . m cpu ( a64_rm word ) )
    : i cin ? ( flag_c . . m cpu nzcv ) 1 0
    : i r ? == op OP_ADC + + a b cin + - - a b 1 cin
    ? isw { ( cpu_wz_w . m cpu rd r ) } { ( cpu_wz . m cpu rd r ) }
}

// ── 223..229: load/store pair, post/pre index and ldpsw ──────────
// Base Rn=31 is SP; writeback goes to SP; Rt/Rt2=31 is ZR.

@ ex_pair2 inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i ra ( a64_ra word )
    : i rn ( a64_rn word )
    : i imm ( a64_imm_extract ( a64_op_immfmt op ) word )
    : i base ( cpu_rsp . m cpu rn )
    ? | | | == op OP_STP_W_POST == op OP_LDP_W_POST == op OP_STP_POST == op OP_LDP_POST {
        ? | == op OP_STP_W_POST == op OP_STP_POST {
            ? == op OP_STP_W_POST {
                ( mem_w32 . m mem base ( cpu_rz_w . m cpu rd ) )
                ( mem_w32 . m mem + base 4 ( cpu_rz_w . m cpu ra ) )
            } {
                ( mem_w64 . m mem base ( cpu_rz . m cpu rd ) )
                ( mem_w64 . m mem + base 8 ( cpu_rz . m cpu ra ) )
            }
        } {
            ? == op OP_LDP_W_POST {
                ( cpu_wz_w . m cpu rd ( mem_r32 . m mem base ) )
                ( cpu_wz_w . m cpu ra ( mem_r32 . m mem + base 4 ) )
            } {
                ( cpu_wz . m cpu rd ( mem_r64 . m mem base ) )
                ( cpu_wz . m cpu ra ( mem_r64 . m mem + base 8 ) )
            }
        }
        ( cpu_wsp . m cpu rn + base imm )
        ^ v
    } {}
    ? | == op OP_STP_PRE == op OP_LDP_PRE {
        : i addr + base imm
        ( cpu_wsp . m cpu rn addr )
        ? == op OP_STP_PRE {
            ( mem_w64 . m mem addr ( cpu_rz . m cpu rd ) )
            ( mem_w64 . m mem + addr 8 ( cpu_rz . m cpu ra ) )
        } {
            ( cpu_wz . m cpu rd ( mem_r64 . m mem addr ) )
            ( cpu_wz . m cpu ra ( mem_r64 . m mem + addr 8 ) )
        }
        ^ v
    } {}
    // ldpsw: signed offset, two words sign-extended into x regs
    : i addr + base imm
    ( cpu_wz . m cpu rd >> << ( mem_r32 . m mem addr ) 32 32 )
    ( cpu_wz . m cpu ra >> << ( mem_r32 . m mem + addr 4 ) 32 32 )
}

// ── 230..238: load/store unscaled, the missing sizes ─────────────

@ ex_unscaled2 inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i addr + ( cpu_rsp . m cpu ( a64_rn word ) ) ( a64_imm_extract IMMF_SIMM9 word )
    ?? op {
        OP_STURB → { ( mem_w8 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_LDURB → { ( cpu_wz_w . m cpu rd ( mem_r8 . m mem addr ) ) }
        OP_STURH → { ( mem_w16 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_LDURH → { ( cpu_wz_w . m cpu rd ( mem_r16 . m mem addr ) ) }
        OP_LDURSH → { ( cpu_wz . m cpu rd >> << ( mem_r16 . m mem addr ) 48 48 ) }
        OP_LDURSH_W → { ( cpu_wz_w . m cpu rd >> << ( mem_r16 . m mem addr ) 48 48 ) }
        OP_STUR_W → { ( mem_w32 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_LDUR_W → { ( cpu_wz_w . m cpu rd ( mem_r32 . m mem addr ) ) }
        OP_LDURSW_UNSCALED → { ( cpu_wz . m cpu rd >> << ( mem_r32 . m mem addr ) 32 32 ) }
        _ → {}
    }
}

// ── 239..254: load/store pre/post index, the missing sizes ───────
// Even ops are post-index (access at the base, then writeback),
// odd ops pre-index (writeback first, access at base+imm) — the
// same ordering ex_loadstore uses.

@ idx_access inout Machine m i word i op i addr → v {
    : i rd ( a64_rd word )
    ?? op {
        OP_STRB_POST → { ( mem_w8 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_STRB_PRE → { ( mem_w8 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_LDRB_POST → { ( cpu_wz_w . m cpu rd ( mem_r8 . m mem addr ) ) }
        OP_LDRB_PRE → { ( cpu_wz_w . m cpu rd ( mem_r8 . m mem addr ) ) }
        OP_LDRSB_W_POST → { ( cpu_wz_w . m cpu rd >> << ( mem_r8 . m mem addr ) 56 56 ) }
        OP_LDRSB_W_PRE → { ( cpu_wz_w . m cpu rd >> << ( mem_r8 . m mem addr ) 56 56 ) }
        OP_STRH_POST → { ( mem_w16 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_STRH_PRE → { ( mem_w16 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_LDRH_POST → { ( cpu_wz_w . m cpu rd ( mem_r16 . m mem addr ) ) }
        OP_LDRSH_POST → { ( cpu_wz . m cpu rd >> << ( mem_r16 . m mem addr ) 48 48 ) }
        OP_STR_W_POST → { ( mem_w32 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_STR_W_PRE → { ( mem_w32 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_LDRSW_POST → { ( cpu_wz . m cpu rd >> << ( mem_r32 . m mem addr ) 32 32 ) }
        OP_LDRSW_PRE → { ( cpu_wz . m cpu rd >> << ( mem_r32 . m mem addr ) 32 32 ) }
        OP_STR_POST → { ( mem_w64 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_STR_PRE → { ( mem_w64 . m mem addr ( cpu_rz . m cpu rd ) ) }
        // 399..404: ldrh.pre and the sign-extending
        // x/w forms. x forms sign-extend into the full 64-bit
        // register, .w forms into the 32-bit register (which zeroes
        // the upper half) — the same rule ex_loadstore documents.
        OP_LDRH_PRE → { ( cpu_wz_w . m cpu rd ( mem_r16 . m mem addr ) ) }
        OP_LDRSB_X_POST → { ( cpu_wz . m cpu rd >> << ( mem_r8 . m mem addr ) 56 56 ) }
        OP_LDRSB_X_PRE → { ( cpu_wz . m cpu rd >> << ( mem_r8 . m mem addr ) 56 56 ) }
        OP_LDRSH_PRE → { ( cpu_wz . m cpu rd >> << ( mem_r16 . m mem addr ) 48 48 ) }
        OP_LDRSH_W_POST → { ( cpu_wz_w . m cpu rd >> << ( mem_r16 . m mem addr ) 48 48 ) }
        OP_LDRSH_W_PRE → { ( cpu_wz_w . m cpu rd >> << ( mem_r16 . m mem addr ) 48 48 ) }
        _ → {}
    }
}

@ ex_idx2 inout Machine m i word i op → v {
    : i rn ( a64_rn word )
    : i imm ( a64_imm_extract IMMF_SIMM9 word )
    : i base ( cpu_rsp . m cpu rn )
    // bit 11 says pre-index
    ? == 0 & >> word 11 1 {
        ( idx_access m word op base )
        ( cpu_wsp . m cpu rn + base imm )
    } {
        : i addr + base imm
        ( cpu_wsp . m cpu rn addr )
        ( idx_access m word op addr )
    }
}

// ── 255..265 and op 80: load/store register offset ───────────────
// The REGZ immediate packs option(3:1) and the scale flag S(0);
// the offset is the extended Rm shifted by log2(size) when S=1.
// lsz is log2 of the access size in bytes.

@ regoff_addr Cpu c i rn i rm i imm i lsz → i {
    : i option >> imm 1
    : i s & imm 1
    : ~ i off ( extend_rm ( cpu_rz c rm ) option )
    ? != s 0 { = off << off lsz } {}
    ^ + ( cpu_rsp c rn ) off
}

@ regoff_lsz i op → i {
    ?? op {
        OP_STRB_REG → { ^ 0 }
        OP_LDRB_REG → { ^ 0 }
        OP_LDRSB_REG → { ^ 0 }
        OP_LDRSB_REG_W → { ^ 0 }
        OP_STRH_REG → { ^ 1 }
        OP_LDRH_REG → { ^ 1 }
        OP_LDRSH_REG → { ^ 1 }
        OP_LDRSH_REG_W → { ^ 1 }
        OP_STR_W_REG → { ^ 2 }
        OP_LDR_W_REG → { ^ 2 }
        OP_LDRSW_REG → { ^ 2 }
        _ → { ^ 3 }
    }
}

@ ex_regoff inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i imm ( a64_imm_extract IMMF_REGZ word )
    // option must be UXTW(2), LSL(3), SXTW(6) or SXTX(7); the other
    // four values are reserved (llvm <unknown>) and stop the machine
    : i option >> imm 1
    ? & & & != option 2 != option 3 != option 6 != option 7 { ( stop_unknown m word ) ^ v } {}
    : i addr ( regoff_addr . m cpu ( a64_rn word ) ( a64_rm word ) imm ( regoff_lsz op ) )
    ?? op {
        OP_STRB_REG → { ( mem_w8 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_LDRB_REG → { ( cpu_wz_w . m cpu rd ( mem_r8 . m mem addr ) ) }
        OP_LDRSB_REG → { ( cpu_wz . m cpu rd >> << ( mem_r8 . m mem addr ) 56 56 ) }
        OP_LDRSB_REG_W → { ( cpu_wz_w . m cpu rd >> << ( mem_r8 . m mem addr ) 56 56 ) }
        OP_STRH_REG → { ( mem_w16 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_LDRH_REG → { ( cpu_wz_w . m cpu rd ( mem_r16 . m mem addr ) ) }
        OP_LDRSH_REG → { ( cpu_wz . m cpu rd >> << ( mem_r16 . m mem addr ) 48 48 ) }
        OP_LDRSH_REG_W → { ( cpu_wz_w . m cpu rd >> << ( mem_r16 . m mem addr ) 48 48 ) }
        OP_STR_W_REG → { ( mem_w32 . m mem addr ( cpu_rz . m cpu rd ) ) }
        OP_LDR_W_REG → { ( cpu_wz_w . m cpu rd ( mem_r32 . m mem addr ) ) }
        OP_LDRSW_REG → { ( cpu_wz . m cpu rd >> << ( mem_r32 . m mem addr ) 32 32 ) }
        OP_STR_REG → { ( mem_w64 . m mem addr ( cpu_rz . m cpu rd ) ) }
        _ → { ( cpu_wz . m cpu rd ( mem_r64 . m mem addr ) ) }
    }
}

// ── 266..277: exclusives and acquire/release ─────────────────────
// Single-threaded, so acquire/release need no ordering work: loads
// and stores are plain; stxr/stlxr write whether they stored, 0 or 1,
// to the 32-bit register in the Rm field.

@ ex_excl inout Machine m i word i op → v {
    : i rt ( a64_rd word )
    : i addr ( cpu_rsp . m cpu ( a64_rn word ) )
    // A load marks its address; a store goes through while the mark is there,
    // and every such store takes it away, as does a switch of threads.
    : b storing | | | | | | | == op OP_STXR_W == op OP_STLXR_W == op OP_STXR == op OP_STLXR == op OP_STXRB == op OP_STXRH == op OP_STLXRB == op OP_STLXRH
    ? storing {
        : b held == . . m cpu watched addr
        = . . m cpu watched -1
        ( cpu_wz_w . m cpu ( a64_rm word ) ? held 0 1 )
        ? ! held { ^ v } {}
    } {}
    : b marking | | | | | | | == op OP_LDXR_W == op OP_LDAXR_W == op OP_LDXR == op OP_LDAXR == op OP_LDXRB == op OP_LDXRH == op OP_LDAXRB == op OP_LDAXRH
    ? marking { = . . m cpu watched addr } {}
    ?? op {
        OP_STXR_W → {
            ( mem_w32 . m mem addr ( cpu_rz . m cpu rt ) )
        }
        OP_STLXR_W → {
            ( mem_w32 . m mem addr ( cpu_rz . m cpu rt ) )
        }
        OP_LDXR_W → { ( cpu_wz_w . m cpu rt ( mem_r32 . m mem addr ) ) }
        OP_LDAXR_W → { ( cpu_wz_w . m cpu rt ( mem_r32 . m mem addr ) ) }
        OP_STLR_W → { ( mem_w32 . m mem addr ( cpu_rz . m cpu rt ) ) }
        OP_LDAR_W → { ( cpu_wz_w . m cpu rt ( mem_r32 . m mem addr ) ) }
        OP_STXR → {
            ( mem_w64 . m mem addr ( cpu_rz . m cpu rt ) )
        }
        OP_STLXR → {
            ( mem_w64 . m mem addr ( cpu_rz . m cpu rt ) )
        }
        OP_LDXR → { ( cpu_wz . m cpu rt ( mem_r64 . m mem addr ) ) }
        OP_LDAXR → { ( cpu_wz . m cpu rt ( mem_r64 . m mem addr ) ) }
        OP_STLR → { ( mem_w64 . m mem addr ( cpu_rz . m cpu rt ) ) }
        OP_LDAR → { ( cpu_wz . m cpu rt ( mem_r64 . m mem addr ) ) }
        // byte/halfword forms (434..445;
        // word 0x08dffd08 = ldarb w8,[x8]). Loads zero-extend
        // into the W destination; stores write the low byte/half;
        OP_LDXRB → { ( cpu_wz_w . m cpu rt ( mem_r8 . m mem addr ) ) }
        OP_LDXRH → { ( cpu_wz_w . m cpu rt ( mem_r16 . m mem addr ) ) }
        OP_LDAXRB → { ( cpu_wz_w . m cpu rt ( mem_r8 . m mem addr ) ) }
        OP_LDAXRH → { ( cpu_wz_w . m cpu rt ( mem_r16 . m mem addr ) ) }
        OP_STXRB → {
            ( mem_w8 . m mem addr & ( cpu_rz . m cpu rt ) 255 )
        }
        OP_STXRH → {
            ( mem_w16 . m mem addr & ( cpu_rz . m cpu rt ) 65535 )
        }
        OP_STLXRB → {
            ( mem_w8 . m mem addr & ( cpu_rz . m cpu rt ) 255 )
        }
        OP_STLXRH → {
            ( mem_w16 . m mem addr & ( cpu_rz . m cpu rt ) 65535 )
        }
        OP_STLRB → { ( mem_w8 . m mem addr & ( cpu_rz . m cpu rt ) 255 ) }
        OP_STLRH → { ( mem_w16 . m mem addr & ( cpu_rz . m cpu rt ) 65535 ) }
        OP_LDARB → { ( cpu_wz_w . m cpu rt ( mem_r8 . m mem addr ) ) }
        OP_LDARH → { ( cpu_wz_w . m cpu rt ( mem_r16 . m mem addr ) ) }
        _ → {}
    }
}

// ── the dispatcher for ops 114..277 ──────────────────────────────

// ── ASIMD load single structure, replicate (ops 379..380) ────────
// ld1r/ld2r/ld3r/ld4r: load nregs consecutive elements of esize
// bytes from [rn]; destination register rd+k gets element k
// replicated across all its lanes (Q=1: 16 bytes per register, Q=0:
// 8 bytes and the upper half is zeroed). nregs = 1 + R + 2*reg34,
// esize = 1<<size bytes. The post-index form writes rn back: an Rm
// field of 31 decodes as the immediate form (amount = nregs*esize;
// llvm assembles/disassembles x31 exactly this way), any other Rm
// adds the full 64-bit Xm. Semantics verified byte-exact against
// qemu-aarch64 (tests/guests/repltest.s).
@ ex_lsrepl inout Machine m i word i op → v {
    : i imm ( a64_imm_extract IMMF_SSLK word )
    : i q >> imm 4
    : i r & >> imm 3 1
    : i r34 & >> imm 2 1
    : i size & imm 3
    : i nregs + 1 + r * 2 r34
    : i esize << 1 size
    : i lanes / ? == q 1 16 8 esize
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i addr ( cpu_rsp . m cpu rn )
    : ~ i k 0
    ~ < k nregs {
        : i a + addr * k esize
        : i e ? == esize 1 ( mem_r8 . m mem a ) ? == esize 2 ( mem_r16 . m mem a ) ? == esize 4 ( mem_r32 . m mem a ) ( mem_r64 . m mem a )
        : i vr & + rd k 31
        : ~ i j 0
        ~ < j lanes {
            ( fp_set_lane . m cpu vr j esize e )
            = j + j 1
        }
        ? == q 0 { ( fp_set128 . m cpu vr ( fp_lo . m cpu vr ) 0 ) } {}
        = k + k 1
    }
    ? == op OP_LDNR_POST {
        : i rm ( a64_rm word )
        : i amount ? == rm 31 * nregs esize ( cpu_rz . m cpu rm )
        ( cpu_wsp . m cpu rn + addr amount )
    } {}
}

@ ex_vector inout Machine m i word → v {
    ? ( fp_vector . m cpu word ) { ^ v } {}
    ( known_or_stop m word ( vec_int . m cpu word ) )
}

// a class that an executor takes apart by itself; F is a word it refused
@ known_or_stop inout Machine m i word b known → v {
    ? ! known { ( stop_unknown m word ) } {}
}

// fpcr: the modes the arithmetic here does not have stop the machine by name
@ ex_fpcr inout Machine m i word → v {
    ? != & ( cpu_rz . m cpu ( a64_rd word ) ) 0x3C00000 0 { = . m stop `floating-point mode other than the default` } {}
}

// An integer operation on one lane is the vector operation's first lane, with
// the rest of the register cleared. What has a scalar form at all is said here.
@ ex_one inout Machine m i word i op → v {
    : i size & >> word 22 3
    : i u & >> word 29 1
    : b same == op OP_ONE_3SAME
    : i opc & >> word ? same 11 12 ? same 31 ? | == op OP_ONE_ELEMENT == op OP_ONE_3DIFF 15 31
    : ~ b known F
    : ~ b long F
    : ~ b low F
    ? same {
        = known ?? opc { 1 → T 5 → T 9 → T 11 → T 22 → T 6 → == size 3 7 → == size 3 8 → == size 3 10 → == size 3 16 → == size 3 17 → == size 3 _ → F }
    } {
        ? | == op OP_ONE_ELEMENT == op OP_ONE_3DIFF {
            = known ?? opc { 3 → T 7 → T 11 → T 9 → T 13 → T 12 → == op OP_ONE_ELEMENT _ → F }
            = long | == op OP_ONE_3DIFF == & opc 3 3
            = low long
        } {
            = known ?? opc { 3 → T 7 → T 8 → == size 3 9 → == size 3 10 → & == size 3 == u 0 11 → == size 3 18 → == u 1 20 → T _ → F }
            = low | == opc 18 == opc 20
        }
    }
    ? ! known { ( stop_unknown m word ) ^ v } {}
    // Q would choose the upper half where the operation has halves
    : i plain & word ~ | << 1 28 << 1 30
    : i asvec ? low plain | plain << 1 30
    ? same { ( ex_3same m asvec ) } {
        ? | == op OP_ONE_ELEMENT == op OP_ONE_3DIFF {
            ? ! ( vec_int . m cpu asvec ) { ( stop_unknown m word ) ^ v } {}
        } {
            ? < opc 16 { ( ex_2misc m asvec ) } { ( ex_2misc_hi m asvec ) }
        }
    }
    // what ran as a vector operation may have been refused there
    ? ! ( machine_running m ) { ^ v } {}
    : i bits * 8 << ? long 2 1 size
    ? > bits 64 { ( stop_unknown m word ) ^ v } {}
    : i rd ( a64_rd word )
    ( fp_set128 . m cpu rd & ( fp_lo . m cpu rd ) ( bitmask bits ) 0 )
}

// mov of one lane into a scalar register
@ ex_one_dup inout Machine m i word → v {
    : i imm5 & >> word 16 31
    : i unit & imm5 - 0 imm5
    ? | == unit 0 == unit 16 { ( stop_unknown m word ) ^ v } {}
    : i index / imm5 * 2 unit
    ( fp_set128 . m cpu ( a64_rd word ) ( fp_get_lane . m cpu ( a64_rn word ) index unit ) 0 )
}

// ldxp, ldaxp, stxp, stlxp: two registers, 32 or 64 bits each
@ ex_exclpair inout Machine m i word i op → v {
    : i addr ( cpu_rsp . m cpu ( a64_rn word ) )
    : i rt ( a64_rd word )
    : i rt2 ( a64_ra word )
    : b wide == & >> word 30 1 1
    ? == op OP_LDXP {
        = . . m cpu watched addr
        ? wide {
            ( cpu_wz . m cpu rt ( mem_r64 . m mem addr ) )
            ( cpu_wz . m cpu rt2 ( mem_r64 . m mem + addr 8 ) )
        } {
            ( cpu_wz_w . m cpu rt ( mem_r32 . m mem addr ) )
            ( cpu_wz_w . m cpu rt2 ( mem_r32 . m mem + addr 4 ) )
        }
        ^ v
    } {}
    : b held == . . m cpu watched addr
    = . . m cpu watched -1
    : i x ( cpu_rz . m cpu rt )
    : i y ( cpu_rz . m cpu rt2 )
    ( cpu_wz_w . m cpu ( a64_rm word ) ? held 0 1 )
    ? ! held { ^ v } {}
    ? wide {
        ( mem_w64 . m mem addr x )
        ( mem_w64 . m mem + addr 8 y )
    } {
        ( mem_w32 . m mem addr x )
        ( mem_w32 . m mem + addr 4 y )
    }
}

// adds with a register shifted right
@ ex_adds_shifted inout Machine m i word → v {
    : b isw == & >> word 31 1 0
    : i amount & >> word 10 63
    ? & isw >= amount 32 { ( stop_unknown m word ) ^ v } {}
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i a ? isw ( cpu_rz_w . m cpu rn ) ( cpu_rz . m cpu rn )
    : ~ i b ( shift_by ? isw ( cpu_rz_w . m cpu rm ) ( cpu_rz . m cpu rm ) amount & >> word 22 3 isw )
    ? isw {
        = b & b 0xFFFFFFFF
        : i r & + a b 0xFFFFFFFF
        = . . m cpu nzcv ( nzcv_add32 a b r )
        ( cpu_wz_w . m cpu ( a64_rd word ) r )
        ^ v
    } {}
    = . . m cpu nzcv ( nzcv_add64 a b + a b )
    ( cpu_wz . m cpu ( a64_rd word ) + a b )
}

// Two registers, in the forms ex_pair2 and ex_fppair do not have. bits 25:23
// say how the address is made: 0 no hint for the cache, 1 post-index, 2
// offset, 3 pre-index.
@ ex_pair_any inout Machine m i word → v {
    : i opc & >> word 30 3
    : b vector == & >> word 26 1 1
    : b load == & >> word 22 1 1
    ? | == opc 3 & & ! vector == opc 1 ! load { ( stop_unknown m word ) ^ v } {}
    : i es ? vector << 4 opc ? == opc 2 8 4
    : i mode & >> word 23 3
    : i imm * >> << word 42 57 es
    : i rn ( a64_rn word )
    : i base ( cpu_rsp . m cpu rn )
    : i addr ? == mode 1 base + base imm
    : ~ i k 0
    ~ < k 2 {
        : i r ? == k 0 ( a64_rd word ) ( a64_ra word )
        : i at + addr * k es
        ? vector {
            ? load {
                : i lo ? == es 4 ( mem_r32 . m mem at ) ( mem_r64 . m mem at )
                ( fp_set128 . m cpu r lo ? == es 16 ( mem_r64 . m mem + at 8 ) 0 )
            } {
                ? == es 4 { ( mem_w32 . m mem at ( fp_lo . m cpu r ) ) } { ( mem_w64 . m mem at ( fp_lo . m cpu r ) ) }
                ? == es 16 { ( mem_w64 . m mem + at 8 ( fp_hi . m cpu r ) ) } {}
            }
        } {
            ? load {
                ? == es 8 { ( cpu_wz . m cpu r ( mem_r64 . m mem at ) ) } {
                    : i x ( mem_r32 . m mem at )
                    ( cpu_wz . m cpu r ? == opc 1 >> << x 32 32 x )
                }
            } {
                ? == es 8 { ( mem_w64 . m mem at ( cpu_rz . m cpu r ) ) } { ( mem_w32 . m mem at ( cpu_rz . m cpu r ) ) }
            }
        }
        = k + k 1
    }
    ? == & mode 1 1 { ( cpu_wsp . m cpu rn + base imm ) } {}
}

// ldtr and sttr, which are ldur and stur to a program, and ldursb: the size in
// bits 31:30; bits 23:22 are store, load, and load with the sign to 64 or 32
@ ex_single_any inout Machine m i word → v {
    : i size & >> word 30 3
    : i opc & >> word 22 3
    ? | & == size 3 > opc 1 & == size 2 == opc 3 { ( stop_unknown m word ) ^ v } {}
    : i at + ( cpu_rsp . m cpu ( a64_rn word ) ) ( a64_imm_extract IMMF_SIMM9 word )
    : i rt ( a64_rd word )
    ? == opc 0 {
        : i x ( cpu_rz . m cpu rt )
        ?? size {
            0 → { ( mem_w8 . m mem at & x 255 ) }
            1 → { ( mem_w16 . m mem at & x 65535 ) }
            2 → { ( mem_w32 . m mem at x ) }
            _ → { ( mem_w64 . m mem at x ) }
        }
        ^ v
    } {}
    : i x ?? size {
        0 → ( mem_r8 . m mem at )
        1 → ( mem_r16 . m mem at )
        2 → ( mem_r32 . m mem at )
        _ → ( mem_r64 . m mem at )
    }
    ? == opc 1 { ( cpu_wz . m cpu rt x ) ^ v } {}
    : i wide ( vi_sx x << 8 size )
    ? == opc 2 { ( cpu_wz . m cpu rt wide ) } { ( cpu_wz_w . m cpu rt wide ) }
}

// A trap: a handler of SIGTRAP gets it with pc at the instruction, or the
// process ends by it.
@ ex_brk inout Machine m i word i pc → v {
    ? . . m mem system { ( stop_unknown m word ) ^ v } {}
    ? ! ( signal_fault m SIGTRAP pc pc ) { ( signal_kill m SIGTRAP ) } {}
}

// the rows from adds.reg.lsr on
@ ex_more inout Machine m i word i op → v {
    ? <= op OP_ADDS_REG_ASR { ( ex_adds_shifted m word ) ^ v } {}
    ? <= op OP_ANDS_ROR { ( ex_logshift m word ) ^ v } {}
    ? <= op OP_LDST_S_PRE { ( ex_pair_any m word ) ^ v } {}
    ? <= op OP_LDURSB { ( ex_single_any m word ) ^ v } {}
    // prefetches and the caches: there are none to look after
    ? <= op OP_IC_IVAU { ^ v } {}
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    ?? op {
        OP_REV16 → {
            : i x ( cpu_rz . m cpu rn )
            ( cpu_wz . m cpu rd | ( rev16_32 & x 0xFFFFFFFF ) << ( rev16_32 & >> x 32 0xFFFFFFFF ) 32 )
        }
        OP_FMOV_X_TOP → { ( cpu_wz . m cpu rd ( fp_hi . m cpu rn ) ) }
        OP_FMOV_TOP_X → { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) ( cpu_rz . m cpu rn ) ) }
        OP_FCVT_FROM_H → {
            : i x ( fp_half_widen & ( fp_lo . m cpu rn ) 65535 )
            ? == & >> word 15 1 1 { ( fp_set_d . m cpu rd ( fp_widen x ) ) } { ( fp_set_s . m cpu rd x ) }
        }
        OP_FCVT_TO_H → {
            : i x ( fp_lo . m cpu rn )
            ( fp_set_h . m cpu rd ( fp_half ? == & >> word 22 1 1 ( fp_narrow_odd x ) & x 0xFFFFFFFF ) )
        }
        _ → { ( ex_brk m word - . . m cpu pc 4 ) }
    }
}

// the classes that are taken apart by their encoding
@ ex_class inout Machine m i word i op → v {
    ? >= op OP_ADDS_REG_LSR { ( ex_more m word op ) ^ v } {}
    ? <= op OP_FCVT_FIXED { ( known_or_stop m word ( fp_scalar . m cpu word ) ) ^ v } {}
    ? == op OP_ONE_PAIR { ( known_or_stop m word ( fp_reduce . m cpu word ) ) ^ v } {}
    ? == op OP_MSR_FPCR { ( ex_fpcr m word ) ^ v } {}
    ? == op OP_MSR_FPSR { ^ v } {}
    ? == op OP_CLREX { = . . m cpu watched -1 ^ v } {}
    ? | == op OP_LDXP == op OP_STXP { ( ex_exclpair m word op ) ^ v } {}
    ? == op OP_ONE_DUP { ( ex_one_dup m word ) ^ v } {}
    ? ( fp_vector . m cpu word ) { ^ v } {}
    ? == op OP_NEON_ELEMENT { ( known_or_stop m word ( vec_int . m cpu word ) ) } { ( ex_one m word op ) }
}

// ── FP/SIMD data movement (ops 278..346) ─────
// The vector loads/stores glibc's memset/memcpy use, dup (general to
// vector), and the fmov register moves. No FP arithmetic: the size
// index 0..4 means 1/2/4/8/16 bytes (b/h/s/d/q). Base Rn=31 is SP;
// pre/post writeback goes to SP.

@ fp_load inout Machine m i rd i idx i addr → v {
    ?? idx {
        0 → { ( fp_set_b . m cpu rd ( mem_r8 . m mem addr ) ) }
        1 → { ( fp_set_h . m cpu rd ( mem_r16 . m mem addr ) ) }
        2 → { ( fp_set_s . m cpu rd ( mem_r32 . m mem addr ) ) }
        3 → { ( fp_set_d . m cpu rd ( mem_r64 . m mem addr ) ) }
        _ → {
            ( fp_set128 . m cpu rd ( mem_r64 . m mem addr ) ( mem_r64 . m mem + addr 8 ) )
        }
    }
}

@ fp_store inout Machine m i rd i idx i addr → v {
    ?? idx {
        0 → { ( mem_w8 . m mem addr & ( fp_lo . m cpu rd ) 255 ) }
        1 → { ( mem_w16 . m mem addr & ( fp_lo . m cpu rd ) 65535 ) }
        2 → { ( mem_w32 . m mem addr & ( fp_lo . m cpu rd ) 0xFFFFFFFF ) }
        3 → { ( mem_w64 . m mem addr ( fp_lo . m cpu rd ) ) }
        _ → {
            ( mem_w64 . m mem addr ( fp_lo . m cpu rd ) )
            ( mem_w64 . m mem + addr 8 ( fp_hi . m cpu rd ) )
        }
    }
}

// 278..287: unsigned offset. A store, then the load of the same size.
@ ex_fpuoff inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i addr + ( cpu_rsp . m cpu ( a64_rn word ) ) ( a64_imm_extract ( a64_op_immfmt op ) word )
    : i idx / - op OP_STR_B 2
    ? == 0 % - op OP_STR_B 2 { ( fp_store m rd idx addr ) } { ( fp_load m rd idx addr ) }
}

// 288..297: unscaled.
@ ex_fpunscaled inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i addr + ( cpu_rsp . m cpu ( a64_rn word ) ) ( a64_imm_extract IMMF_SIMM9 word )
    : i idx / - op OP_STUR_B 2
    ? == 0 % - op OP_STUR_B 2 { ( fp_store m rd idx addr ) } { ( fp_load m rd idx addr ) }
}

// 298..317: pre/post index. Groups of four per size: store post,
// store pre, load post, load pre.
@ ex_fpidx inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i imm ( a64_imm_extract IMMF_SIMM9 word )
    : i base ( cpu_rsp . m cpu rn )
    : i idx / - op OP_STR_B_POST 4
    : b isload == 1 % / - op OP_STR_B_POST 2 2
    : b ispre == 1 % - op OP_STR_B_POST 2
    ? ispre {
        : i addr + base imm
        ( cpu_wsp . m cpu rn addr )
        ? isload { ( fp_load m rd idx addr ) } { ( fp_store m rd idx addr ) }
    } {
        ? isload { ( fp_load m rd idx base ) } { ( fp_store m rd idx base ) }
        ( cpu_wsp . m cpu rn + base imm )
    }
}

// 318..329: pairs. Groups of six per size (d then q): store offset,
// load offset, store post, load post, store pre, load pre.
@ ex_fppair inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i ra ( a64_ra word )
    : i rn ( a64_rn word )
    : i imm ( a64_imm_extract ( a64_op_immfmt op ) word )
    : i base ( cpu_rsp . m cpu rn )
    : i grp / - op OP_STP_D 6
    : i fidx + grp 3
    : i stride ? == grp 0 8 16
    : i sub % - op OP_STP_D 6
    : b isload == 1 % sub 2
    ? | == sub 4 == sub 5 {
        : i addr + base imm
        ( cpu_wsp . m cpu rn addr )
        ? isload {
            ( fp_load m rd fidx addr )
            ( fp_load m ra fidx + addr stride )
        } {
            ( fp_store m rd fidx addr )
            ( fp_store m ra fidx + addr stride )
        }
        ^ v
    } {}
    ? | == sub 2 == sub 3 {
        ? isload {
            ( fp_load m rd fidx base )
            ( fp_load m ra fidx + base stride )
        } {
            ( fp_store m rd fidx base )
            ( fp_store m ra fidx + base stride )
        }
        ( cpu_wsp . m cpu rn + base imm )
        ^ v
    } {}
    : i addr + base imm
    ? isload {
        ( fp_load m rd fidx addr )
        ( fp_load m ra fidx + addr stride )
    } {
        ( fp_store m rd fidx addr )
        ( fp_store m ra fidx + addr stride )
    }
}

// 330..339: register offset. The size index is also log2(bytes).
@ ex_fpregoff inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i imm ( a64_imm_extract IMMF_REGZ word )
    : i option >> imm 1
    ? & & & != option 2 != option 3 != option 6 != option 7 { ( stop_unknown m word ) ^ v } {}
    : i idx / - op OP_STR_B_REG 2
    : i addr ( regoff_addr . m cpu ( a64_rn word ) ( a64_rm word ) imm idx )
    ? == 0 % - op OP_STR_B_REG 2 { ( fp_store m rd idx addr ) } { ( fp_load m rd idx addr ) }
}

// ── load/store literal + prefetch (ops 368..376) ──────────────────
// The literal class: opc(31:30) 011 V(26) 00 imm19(23:5) Rt; the byte
// offset is imm19<<2 sign-extended (the LIT19 extract) added to the
// PC of the instruction. GP forms write Wd (zeroing the upper half)
// or Xd; ldrsw sign-extends. The FP-SIMD forms load into the low
// bits of Vd and ZERO the rest of the register (qemu-verified,
// tests/guests/littest.s). prfm (all three forms) is a no-op hint:
// it never faults and touches no memory.
@ ex_litload inout Machine m i word i op i pc → v {
    ? >= op OP_PRFM_LIT { ^ v } {}
    : i rd ( a64_rd word )
    : i addr + pc ( a64_imm_extract IMMF_LIT19 word )
    ?? op {
        OP_LDLIT_W → { ( cpu_wz_w . m cpu rd ( mem_r32 . m mem addr ) ) }
        OP_LDLIT_X → { ( cpu_wz . m cpu rd ( mem_r64 . m mem addr ) ) }
        OP_LDLIT_SW → { ( cpu_wz . m cpu rd >> << ( mem_r32 . m mem addr ) 32 32 ) }
        OP_LDLIT_S → { ( fp_set128 . m cpu rd ( mem_r32 . m mem addr ) 0 ) }
        OP_LDLIT_D → { ( fp_set128 . m cpu rd ( mem_r64 . m mem addr ) 0 ) }
        OP_LDLIT_Q → { ( fp_set128 . m cpu rd ( mem_r64 . m mem addr ) ( mem_r64 . m mem + addr 8 ) ) }
        _ → { ( stop_unknown m word ) }
    }
}

// 339: dup (general to vector). The DUPK immediate packs Q(5) and
// imm5(4:0); the element size in bits is 8 * imm5 (imm5 = 1, 2, 4, 8
// for b/h/s/d elements) and Q selects a 128- vs 64-bit destination.
@ ex_dup inout Machine m i word → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i imm ( a64_imm_extract IMMF_DUPK word )
    : i q >> imm 5
    : i imm5 & imm 31
    // the lowest bit set in imm5 is the size of an element in bytes; the
    // bits above it are ignored
    : i unit & imm5 - 0 imm5
    ? | | == unit 0 == unit 16 & == unit 8 == q 0 { ( stop_unknown m word ) ^ v } {}
    : i esize * 8 unit
    : i width ? == q 1 128 64
    : i elem ? == esize 64 ( cpu_rz . m cpu rn ) & ( cpu_rz_w . m cpu rn ) ( bitmask esize )
    : ~ i lo 0
    : ~ i hi 0
    : ~ i pos 0
    ~ < pos width {
        ? < pos 64 { = lo | lo << elem pos } { = hi | hi << elem - pos 64 }
        = pos + pos esize
    }
    ( fp_set128 . m cpu rd lo hi )
}

// 341..346: fmov register moves (bit copies, no conversion).
@ ex_fmov inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    ?? op {
        OP_FMOV_S → { ( fp_set_s . m cpu rd & ( fp_lo . m cpu rn ) 0xFFFFFFFF ) }
        OP_FMOV_D → { ( fp_set_d . m cpu rd ( fp_lo . m cpu rn ) ) }
        OP_FMOV_W_S → { ( cpu_wz_w . m cpu rd & ( fp_lo . m cpu rn ) 0xFFFFFFFF ) }
        OP_FMOV_S_W → { ( fp_set_s . m cpu rd ( cpu_rz_w . m cpu rn ) ) }
        OP_FMOV_X_D → { ( cpu_wz . m cpu rd ( fp_lo . m cpu rn ) ) }
        OP_FMOV_D_X → { ( fp_set_d . m cpu rd ( cpu_rz . m cpu rn ) ) }
        // no silent catch-all: an op that reaches here undispatched
        // is a table/dispatch gap and must stop the machine by name
        _ → { ( stop_unknown m word ) }
    }
}

// ── scalar FP precision converts (448..449) ────────
// fcvt.s.d: D → S, round-to-nearest-even. fcvt.d.s: S → D, exact.
// The value conversion rides NURL's float-width coercion (`# f32` is
// fptrunc, `# f` is fpext — LLVM IEEE-754, correctly rounded on the
// host FPU, the same FPU qemu-user itself uses).
//
// FFI allowlist justification (guardrail (a), see tests/safety.sh):
// the bit casts at the register-file boundary go through the stdlib
// floatbits surface — nurl_bits_to_f64 / nurl_f64_to_bits /
// nurl_bits_to_f32 / nurl_f32_to_bits, the four functions approved
// here. No safe alternative exists: NURL `#` casts are numeric
// VALUE conversions and safe NURL has no bit-punning surface;
// floatbits.nu is the stdlib-sanctioned bitcast surface (memcpy
// bitcasts in runtime_core.c, zero-allocation, strict-aliasing-safe,
// correct for NaN/±Inf/subnormals). Discipline (guardrail (d)): bits
// are read straight from the register file and written straight back;
// no floatbits call ever follows an unrelated call.
//
// Known caveat: NaN payload propagation
// through fptrunc/fpext may differ from A64 hardware/qemu in edge
// cases; directed guests cover what is reachable.
@ ex_fcvt inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    ?? op {
        OP_FCVT_S_D → {
            // bitcast: reinterpret the D register's 64 bits as f64
            : f d ( bits_to_f64 ( fp_lo . m cpu rn ) )
            // fptrunc D→S, round-to-nearest-even
            : f32 s # f32 d
            // bitcast: write the S result's 32 bits back
            ( fp_set_s . m cpu rd ( f32_to_bits s ) )
        }
        OP_FCVT_D_S → {
            // bitcast: reinterpret the S register's low 32 bits as f32
            : f32 s ( bits_to_f32 & ( fp_lo . m cpu rn ) 0xFFFFFFFF )
            // fpext S→D, exact
            : f d # f s
            // bitcast: write the D result's 64 bits back
            ( fp_set_d . m cpu rd ( f64_to_bits d ) )
        }
        // no silent catch-all: an op that reaches here undispatched
        // is a table/dispatch gap and must stop the machine by name
        _ → { ( stop_unknown m word ) }
    }
}

// ── integer -> scalar FP converts (450..457) ────────
// scvtf/ucvtf x S/D destination x W/X source. Signed forms interpret
// the source as signed (W sources sign-extend from 32 bits —
// cpu_rz_w zero-extends, so the sign extension is manual here);
// unsigned forms reinterpret the source bits as u64 (`# u64` is the
// signed<->unsigned reinterpretation cast). The value conversion
// rides NURL's numeric `# f32` / `# f` casts, verified empirically
// to be exactly sitofp/uitofp with round-to-nearest-even (2^24+1 ->
// 2^24 tie-to-even; i64 max -> 2^63; u64 all-ones -> 2^64, not
// -1.0) — matching A64's FPCR-default RNE. The only FFI in this
// executor is the floatbits bitcast writing the result back into the
// register file (allowlist justification at ex_fcvt above).
@ ex_icvt inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    ?? op {
        OP_SCVTF_S_W → {
            : i w ( cpu_rz_w . m cpu rn )
            : i se ? >= w 0x80000000 - w 0x100000000 w
            : f32 s # f32 se
            ( fp_set_s . m cpu rd ( f32_to_bits s ) )
        }
        OP_SCVTF_D_W → {
            : i w ( cpu_rz_w . m cpu rn )
            : i se ? >= w 0x80000000 - w 0x100000000 w
            : f d # f se
            ( fp_set_d . m cpu rd ( f64_to_bits d ) )
        }
        OP_SCVTF_S_X → {
            : f32 s # f32 ( cpu_rz . m cpu rn )
            ( fp_set_s . m cpu rd ( f32_to_bits s ) )
        }
        OP_SCVTF_D_X → {
            : f d # f ( cpu_rz . m cpu rn )
            ( fp_set_d . m cpu rd ( f64_to_bits d ) )
        }
        OP_UCVTF_S_W → {
            : u64 u # u64 ( cpu_rz_w . m cpu rn )
            : f32 s # f32 u
            ( fp_set_s . m cpu rd ( f32_to_bits s ) )
        }
        OP_UCVTF_D_W → {
            : u64 u # u64 ( cpu_rz_w . m cpu rn )
            : f d # f u
            ( fp_set_d . m cpu rd ( f64_to_bits d ) )
        }
        OP_UCVTF_S_X → {
            : u64 u # u64 ( cpu_rz . m cpu rn )
            : f32 s # f32 u
            ( fp_set_s . m cpu rd ( f32_to_bits s ) )
        }
        OP_UCVTF_D_X → {
            : u64 u # u64 ( cpu_rz . m cpu rn )
            : f d # f u
            ( fp_set_d . m cpu rd ( f64_to_bits d ) )
        }
        // no silent catch-all: an op that reaches here undispatched
        // is a table/dispatch gap and must stop the machine by name
        _ → { ( stop_unknown m word ) }
    }
}

// ── ASIMD scalar-lane int->FP converts (458..461) ───
// scvtf/ucvtf s/d forms: convert only the LOW lane of the source
// vector and ZERO the upper bits of the destination (verified
// against qemu .inst probes — see the a64.isa row comments).
// fp_set_s / fp_set_d already zero the upper words, so the arms
// are the same conversions as the general-register forms with the
// source read from the vector register file instead.
@ ex_icvt_lane inout Machine m i word i op → v {
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    ?? op {
        OP_SCVTF_S_S → {
            : i w & ( fp_lo . m cpu rn ) 0xFFFFFFFF
            : i se ? >= w 0x80000000 - w 0x100000000 w
            : f32 s # f32 se
            ( fp_set_s . m cpu rd ( f32_to_bits s ) )
        }
        OP_SCVTF_D_D → {
            : f d # f ( fp_lo . m cpu rn )
            ( fp_set_d . m cpu rd ( f64_to_bits d ) )
        }
        OP_UCVTF_S_S → {
            : u64 u # u64 & ( fp_lo . m cpu rn ) 0xFFFFFFFF
            : f32 s # f32 u
            ( fp_set_s . m cpu rd ( f32_to_bits s ) )
        }
        OP_UCVTF_D_D → {
            : u64 u # u64 ( fp_lo . m cpu rn )
            : f d # f u
            ( fp_set_d . m cpu rd ( f64_to_bits d ) )
        }
        // no silent catch-all (same rule as ex_icvt)
        _ → { ( stop_unknown m word ) }
    }
}

// ── NEON modified immediate: movi/mvni (op 347) ──────────────────
// cmode semantics (verified against clang/llvm samples):
//   0x0: 32-bit lanes = imm13            0x8: 16-bit lanes = imm13
//   0x2/0x4/0x6: 32-bit lanes = imm13 << 8/16/24
//   0xe Q=1: 8-bit lanes = imm13&0xff    0xe Q=0 (d-form): imm13*0xff
// op (b29) = 1 inverts the lane for cmode 0x0..0x8 (mvni).
// imm13 = imm8<<5 | imm2<<3 | imm3. Unverified cmode values stop.

@ movi_lanes inout Machine m i rd i lanebits i width i lane → v {
    : ~ i lo 0
    : ~ i hi 0
    : ~ i pos 0
    : i lm ( bitmask lanebits )
    : i lv & lane lm
    ~ < pos width {
        ? < pos 64 { = lo | lo << lv pos } { = hi | hi << lv - pos 64 }
        = pos + pos lanebits
    }
    ( fp_set128 . m cpu rd lo hi )
}

// ── ASIMD shift by immediate (words in the movi.gen row's class ──
// space with b23:b19 != 0). Decoded straight from the word:
//   Q = b30, U = b29, immh:immb = b23:16 (value), opcode = b15:11,
//   Rn = b9:5, Rd = b4:0; b10 = 1 fixed.
// value encodes the element size and the shift: the lane size in
// BYTES is 1/2/4/8 for value in [8,15]/[16,31]/[32,63]/[64,127];
// left shifts use shift = value - 8*esize, right shifts
// shift = 16*esize - value. Implemented: ushr/sshr (opcode 0),
// shl (opcode 10, U=0), shrn (opcode 16, U=0). shrn narrows: dest
// lane size = esize(value), source lane size = 2*dest, shift =
// 16*dest - value; the result lands in the Q-selected 8-byte half
// of the destination and the other half is zeroed (verified against
// qemu-aarch64). Anything else stops the machine.

// The lane size in bytes for an immh:immb value, or -1 when invalid.
@ shift_esize i value → i {
    ? >= value 128 { ^ -1 } {
        ? >= value 64 { ^ 8 } {
            ? >= value 32 { ^ 4 } {
                ? >= value 16 { ^ 2 } {
                    ? >= value 8 { ^ 1 } {
                        ^ -1
                    } } } } }
}

// Pure lane access on a snapshotted register pair (lo, hi) — the 16
// bytes of one vector register as two 64-bit words. Executors that
// write rd while reading rn/rm must snapshot the sources first: rd may
// alias a source register, and a write would corrupt source lanes not
// yet read (verified hazards: shrn's half-zeroing, neon_pairwise's
// upper-half writes). Byte k of the value: k < 8 lives in lo, k >= 8
// in hi; lanes are little-endian within the pair.
@ snap_byte i lo i hi i k → i {
    ? < k 8 { ^ & >> lo * k 8 255 } { ^ & >> hi * - k 8 8 255 }
}

@ snap_lane i lo i hi i idx i esize → i {
    : i at * idx esize
    : i half ? < at 8 lo hi
    ? == esize 8 { ^ half } {}
    ^ & >> half * & at 7 8 - << 1 * esize 8 1
}

// ── ASIMD shift by immediate (words in the movi.gen row's class ──
// space with b23:b19 != 0). Decoded straight from the word:
//   Q = b30, U = b29, immh:immb = b23:16 (value), opcode = b15:11,
//   Rn = b9:5, Rd = b4:0; b10 = 1 fixed.
// value encodes the element size and the shift: esize = shift_esize(
// value) is the DESTINATION element bytes for the narrowing ops
// (16..19) and the element bytes otherwise; right shifts use
// shift = 16*esize - value (1..esize*8, full width included), left
// shifts use shift = value - 8*esize (0..esize*8-1).
// Opcode map (llvm-objdump-verified): 0 sshr/ushr, 2 ssra/usra,
// 4 srshr/urshr, 6 srsra/ursra, 8 sri (U=1 only), 10 shl/sli,
// 12 sqshlu (U=1 only), 14 sqshl/uqshl, 16 shrn/sqshrun,
// 17 rshrn/sqrshrun, 18 sqshrn/uqshrn, 19 sqrshrn/uqrshrn,
// 20 sshll/ushll; 28/31 are the FP scvtf/ucvtf/fcvtzs/fcvtzu forms
// (not implemented yet). All lane shift semantics route through
// vshift_lane (qemu-verified for the variable-shift family), which
// also handles shift == lane width without panicking. Q=0 writes
// zero the upper half of the destination.
@ shiftimm_q0 inout Machine m i q i rd → v {
    ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
}

// sign-extend a lane of eb bits (eb in 8..64) to a full i
@ sext_lane i a i eb → i { ^ >> << a - 64 eb - 64 eb }

@ ex_shiftimm inout Machine m i word → v {
    : i q & >> word 30 1
    : i u & >> word 29 1
    : i value & >> word 16 255
    : i opc & >> word 11 31
    : i rn & >> word 5 31
    : i rd & word 31
    : i esize ( shift_esize value )
    ? == esize -1 { ( stop_unknown m word ) ^ v } {}
    ? | == opc 28 == opc 31 { ( known_or_stop m word ( fp_vec_fixed . m cpu word ) ) ^ v } {}
    : i eb * 8 esize
    : i total * 8 + q 1
    : i mask ( bitmask eb )
    : i rshift - * 16 esize value
    : i lshift - value eb
    : i lanes / total esize
    ? == opc 0 {
        // sshr (U=0) / ushr (U=1)
        : ~ i i 0
        ~ < i lanes {
            : i a ( fp_get_lane . m cpu rn i esize )
            ( fp_set_lane . m cpu rd i esize ( vshift_lane a - 0 rshift eb mask 8 u ) )
            = i + i 1
        }
        ( shiftimm_q0 m q rd )
        ^ v
    } {}
    ? == opc 2 {
        // ssra (U=0) / usra (U=1): accumulate
        : ~ i i 0
        ~ < i lanes {
            : i a ( fp_get_lane . m cpu rn i esize )
            : i d ( fp_get_lane . m cpu rd i esize )
            ( fp_set_lane . m cpu rd i esize & + d ( vshift_lane a - 0 rshift eb mask 8 u ) mask )
            = i + i 1
        }
        ( shiftimm_q0 m q rd )
        ^ v
    } {}
    ? == opc 4 {
        // srshr (U=0) / urshr (U=1): rounding right shift
        : ~ i i 0
        ~ < i lanes {
            : i a ( fp_get_lane . m cpu rn i esize )
            ( fp_set_lane . m cpu rd i esize ( vshift_lane a - 0 rshift eb mask 10 u ) )
            = i + i 1
        }
        ( shiftimm_q0 m q rd )
        ^ v
    } {}
    ? == opc 6 {
        // srsra (U=0) / ursra (U=1): rounding right shift accumulate
        : ~ i i 0
        ~ < i lanes {
            : i a ( fp_get_lane . m cpu rn i esize )
            : i d ( fp_get_lane . m cpu rd i esize )
            ( fp_set_lane . m cpu rd i esize & + d ( vshift_lane a - 0 rshift eb mask 10 u ) mask )
            = i + i 1
        }
        ( shiftimm_q0 m q rd )
        ^ v
    } {}
    ? == opc 8 {
        // sri (U=1 only): shift right and insert — the top rshift
        // bits of each destination lane are preserved
        ? != u 1 { ( stop_unknown m word ) ^ v } {}
        : i keep ^^ mask ( bitmask - eb rshift )
        : ~ i i 0
        ~ < i lanes {
            : i a ( fp_get_lane . m cpu rn i esize )
            : i d ( fp_get_lane . m cpu rd i esize )
            ( fp_set_lane . m cpu rd i esize | ( vshift_lane a - 0 rshift eb mask 8 1 ) & d keep )
            = i + i 1
        }
        ( shiftimm_q0 m q rd )
        ^ v
    } {}
    ? == opc 10 {
        ? == u 0 {
            // shl: shift left
            : ~ i i 0
            ~ < i lanes {
                : i a ( fp_get_lane . m cpu rn i esize )
                ( fp_set_lane . m cpu rd i esize & << a lshift mask )
                = i + i 1
            }
        } {
            // sli: shift left and insert — the low lshift bits of
            // each destination lane are preserved
            : i keep ( bitmask lshift )
            : ~ i i 0
            ~ < i lanes {
                : i a ( fp_get_lane . m cpu rn i esize )
                : i d ( fp_get_lane . m cpu rd i esize )
                ( fp_set_lane . m cpu rd i esize | & << a lshift mask & d keep )
                = i + i 1
            }
        }
        ( shiftimm_q0 m q rd )
        ^ v
    } {}
    ? == opc 12 {
        // sqshlu (U=1 only): signed saturating left, unsigned result
        ? != u 1 { ( stop_unknown m word ) ^ v } {}
        : ~ i i 0
        ~ < i lanes {
            : i a ( fp_get_lane . m cpu rn i esize )
            ( fp_set_lane . m cpu rd i esize ? != & >> a - eb 1 1 0 0 ( vshift_lane a lshift eb mask 9 1 ) )
            = i + i 1
        }
        ( shiftimm_q0 m q rd )
        ^ v
    } {}
    ? == opc 14 {
        // sqshl (U=0) / uqshl (U=1): saturating left
        : ~ i i 0
        ~ < i lanes {
            : i a ( fp_get_lane . m cpu rn i esize )
            ( fp_set_lane . m cpu rd i esize ( vshift_lane a lshift eb mask 9 u ) )
            = i + i 1
        }
        ( shiftimm_q0 m q rd )
        ^ v
    } {}
    ? >= opc 16 {
        ? <= opc 20 { ( ex_shiftimm_narrow m word q u value opc rn rd esize eb total rshift lshift ) ^ v } { ( stop_unknown m word ) ^ v } {}
        ^ v
    } {}
    ( stop_unknown m word )
}

// 404: scalar d-form shift-by-immediate. The
// encoding shares the value field (b23:16) and opcode map (b15:11)
// with the vector form; b28=1 marks scalar and b30 is fixed 1 where
// the vector form reads Q. Valid scalar words have value in 64..127
// (right shift = 128 - value, left shift = value - 64, so esize is
// always 64 bits) and an opcode in {0,2,4,6,8,10,12,14} — the
// narrowing/long (16..20) and FP-convert forms that share this
// encoding space are not scalar shifts and stop as unknown. The
// executor clears b30 and delegates to ex_shiftimm, which then reads
// Q=0: total 8 bytes, one lane, and the upper half of the
// destination zeroed — exactly the scalar semantics (verified
// byte-exact against qemu, tests/guests/scshift.s). Words that fail
// validation stop with the ORIGINAL word in the message.
@ ex_shiftimm_scalar inout Machine m i word → v {
    : i value & >> word 16 255
    : i opc & >> word 11 31
    ? | == opc 28 == opc 31 { ( known_or_stop m word ( fp_vec_fixed . m cpu word ) ) ^ v } {}
    // The saturating left shifts and the narrowing shifts take any size, the
    // others 64 bits. Both are the vector form's first lane.
    : b narrow & >= opc 16 <= opc 19
    : b known | | & <= opc 10 & >= value 64 == & opc 1 0 | == opc 12 == opc 14 & narrow < value 64
    : i esize ( shift_esize value )
    ? | | ! known > value 127 == esize -1 { ( stop_unknown m word ) ^ v } {}
    // 16 and 17 are sqshrun and sqrshrun; shrn has no scalar form
    ? & | == opc 16 == opc 17 == & >> word 29 1 0 { ( stop_unknown m word ) ^ v } {}
    : i plain & word ~ | << 1 28 << 1 30
    ( ex_shiftimm m ? narrow plain | plain << 1 30 )
    : i rd ( a64_rd word )
    ( fp_set128 . m cpu rd & ( fp_lo . m cpu rd ) ( bitmask * 8 esize ) 0 )
}

// 406..426: the remaining logical shifted-register
// combos — {and,orr,eor,ands} x {normal, inverted (bic/orn/eon/
// bics)} x {lsl,lsr,asr} x {x,w} minus the 27 combos that already
// had rows. One generic executor reads every field from the word:
//   sf = b31 (1 = 64-bit x form, 0 = 32-bit w form)
//   opc = b30:29 (00 and/bic, 01 orr/orn, 10 eor/eon, 11 ands/bics)
//   shift = b23:22 (00 lsl, 01 lsr, 10 asr), N = b21 (invert Rm)
//   imm6 = b15:10, Rm = b20:16, Rn = b9:5, Rd = b4:0
// Rn=31 and Rm=31 read ZR (cpu_rz), never SP; Rd=31 discards.
// W forms with imm6 >= 32 are unallocated (clang rejects them) and
// stop the machine by name. ands/bics set NZCV from the result
// (N = top bit, Z = zero, C = V = 0); the plain forms leave NZCV
// untouched. W writes zero the upper half (cpu_wz_w).
@ ex_logshift inout Machine m i word → v {
    : i sf & >> word 31 1
    : i opc & >> word 29 3
    : i sh & >> word 22 3
    : i n & >> word 21 1
    : i imm6 & >> word 10 63
    : i rn & >> word 5 31
    : i rd & word 31
    : i rm & >> word 16 31
    ? & == sf 0 >= imm6 32 { ( stop_unknown m word ) ^ v } {}
    : i a ? == sf 1 ( cpu_rz . m cpu rn ) ( cpu_rz_w . m cpu rn )
    : i b0 ? == sf 1 ( cpu_rz . m cpu rm ) ( cpu_rz_w . m cpu rm )
    : ~ i b ( shift_by b0 imm6 sh == sf 0 )
    ? == sf 0 { = b & b 0xFFFFFFFF } {}
    ? == n 1 {
        ? == sf 1 { = b ^^ b -1 } { = b & ^^ b -1 0xFFFFFFFF }
    } {}
    : ~ i r 0
    ?? opc {
        0 → { = r & a b }
        1 → { = r | a b }
        2 → { = r ^^ a b }
        _ → { = r & a b }
    }
    ? == opc 3 {
        // ands/bics: NZCV from the result at width — N = top bit,
        // Z = result == 0, C = V = 0 (nzcv word: N b31, Z b30)
        : i rw ? == sf 1 r & r 0xFFFFFFFF
        : i nb ? == sf 1 & >> r 63 1 & >> r 31 1
        : i zb ? == rw 0 1 0
        = . . m cpu nzcv | << nb 31 << zb 30
    } {}
    ? == sf 1 ( cpu_wz . m cpu rd r ) ( cpu_wz_w . m cpu rd r )
}

// 427..431: the remaining add/subtract-with-carry
// forms — adc.w, adcs, adcs.w, sbcs, sbcs.w (the libcrypto bignum
// word 0xba0b0294 = adcs x20, x20, x11). Reads sf (b31), op
// (b30: 0 add, 1 sub) and S (b29: set flags) from the word. The
// effective second operand is b for ADC and ~b for SBC (a - b -
// (1-cin) = a + ~b + cin), so both share one adder. When S=1, NZCV
// is set from the result at width: N = top bit, Z = zero,
// C = unsigned carry-out (decomposed as the carry of a+b plus the
// cin wrap), V = signed overflow (((a^res)&(b_eff^res)) top bit) —
// formulas verified over 400k random+edge cases against the
// true-integer definitions. The W form computes exactly in the
// 64-bit domain (inputs < 2^32, sum < 2^33). Rd=31 discards,
// Rn/Rm=31 read ZR.
@ ex_carry2 inout Machine m i word → v {
    : i sf & >> word 31 1
    : i sub & >> word 30 1
    : i s & >> word 29 1
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i a ? == sf 1 ( cpu_rz . m cpu rn ) ( cpu_rz_w . m cpu rn )
    : i b0 ? == sf 1 ( cpu_rz . m cpu rm ) ( cpu_rz_w . m cpu rm )
    : i cin ? ( flag_c . . m cpu nzcv ) 1 0
    : i b ? == sub 1 ? == sf 1 ^^ b0 -1 & ^^ b0 -1 0xFFFFFFFF b0
    : i res1 + a b
    : i r + res1 cin
    ? == s 1 {
        ? == sf 1 {
            : i c1 ? < # u64 res1 # u64 a 1 0
            : i c2 ? & == cin 1 == res1 -1 1 0
            : i t & ^^ a r ^^ b r
            : i nb ? < r 0 1 0
            : i zb ? == r 0 1 0
            : i cb | c1 c2
            : i vb & >> t 63 1
            = . . m cpu nzcv | | << nb 31 << zb 30 | << cb 29 << vb 28
        } {
            // 32-bit: exact in the 64-bit domain
            : i sum + + a b cin
            : i r32 & sum 0xFFFFFFFF
            : i sa >> << a 32 32
            : i sb >> << b 32 32
            : i true + + sa sb cin
            : i lo - 0 << 1 31
            : i hi - << 1 31 1
            : i nb & >> r32 31 1
            : i zb ? == r32 0 1 0
            : i cb ? > sum 0xFFFFFFFF 1 0
            : i vb ? | < true lo > true hi 1 0
            = . . m cpu nzcv | | << nb 31 << zb 30 | << cb 29 << vb 28
        }
    } {}
    ? == sf 1 ( cpu_wz . m cpu rd r ) ( cpu_wz_w . m cpu rd r )
}
// the DESTINATION element bytes for 16..19 (source is twice that)
// and the SOURCE element bytes for 20 (destination is twice that).
@ ex_shiftimm_narrow inout Machine m i word i q i u i value i opc i rn i rd i esize i eb i total i rshift i lshift → v {
    ? == esize 8 { ( stop_unknown m word ) ^ v } {}
    ? == opc 20 {
        // sshll (U=0) / ushll (U=1): shift left long. The destination
        // is always the full 16 bytes; Q selects the source half
        // (Q=0 low, Q=1 high), one dest lane per src lane — probed
        // against qemu-aarch64 (tests/guests/shimmtest.s)
        : i sesize * 2 esize
        : i seb * 2 eb
        : i smask ( bitmask seb )
        : i dlanes / 16 sesize
        : i shalf / 8 esize
        : i srco ( fp_lo . m cpu rn )
        : i srchi ( fp_hi . m cpu rn )
        : ~ i j 0
        ~ < j dlanes {
            : i sidx + * q shalf j
            : i a ( snap_lane srco srchi sidx esize )
            : i v ? == u 0 ( sext_lane a eb ) a
            ( fp_set_lane . m cpu rd j sesize & << v lshift smask )
            = j + j 1
        }
        ^ v
    } {}
    // narrowing ops 16..19: source element is twice the destination
    : i sesize * 2 esize
    : i seb * 2 eb
    : i smask ( bitmask seb )
    : i dmask ( bitmask eb )
    : i dmin - 0 << 1 - eb 1
    : i dmax + dmin ( bitmask eb )
    : i nl / 16 sesize
    : i half / 8 esize
    // snapshot the source before any write (rd may alias rn)
    : i srco ( fp_lo . m cpu rn )
    : i srchi ( fp_hi . m cpu rn )
    // Q=0 writes the low half and zeroes the upper half; Q=1 ("2"
    // forms) writes the high half and PRESERVES the low half
    // (qemu-probed, tests/guests/shimmtest.s)
    ? == q 0 {
        : ~ i z 0
        ~ < z 8 {
            ( fp_set_byte . m cpu rd + 8 z 0 )
            = z + z 1
        }
    } {}
    : i rnd ? | == opc 17 == opc 19 10 8
    // sqshrun/sqrshrun (16/17) take a SIGNED source whatever U says,
    // so their shift is arithmetic; 18/19 follow U (sqshrn arith,
    // uqshrn logical)
    : i shu ? | == opc 16 == opc 17 0 u
    : ~ i i 0
    ~ < i nl {
        : i a ( snap_lane srco srchi i sesize )
        : i s ( vshift_lane a - 0 rshift seb smask rnd shu )
        : i rs ( sext_lane s seb )
        : i r ? == u 0 ? | == opc 16 == opc 17 & s dmask ? < rs dmin dmin ? > rs dmax dmax & s dmask ? | == opc 16 == opc 17 ? < rs 0 0 ? ( u_gt rs dmask ) dmask & s dmask ? ( u_gt s dmask ) dmask & s dmask
        ( fp_set_lane . m cpu rd + * q half i esize r )
        = i + i 1
    }
    ^ v
}

@ movi_bic inout Machine m i rd i lanebytes i width i lane → v {
    : i lm ( bitmask * 8 lanebytes )
    : i lv & lane lm
    : i nl / width * 8 lanebytes
    : ~ i i 0
    ~ < i nl {
        : i a ( fp_get_lane . m cpu rd i lanebytes )
        : i nv ~ lv
        : i r1 & a nv
        : i r & r1 lm
        ( fp_set_lane . m cpu rd i lanebytes r )
        = i + i 1
    }
    ? == width 64 {
        : ~ i z 8
        ~ < z 16 {
            ( fp_set_byte . m cpu rd z 0 )
            = z + z 1
        }
    } {}
    ^ v
}

// ORR immediate (op=0 with cmode<0>=1): dest lane |= imm-lane over
// the Q-selected width. Like BIC, a Q=0 form ZEROES the upper 64
// bits of the destination — verified against qemu-aarch64 with
// .inst probes (orr v0.2s,#1 on a full 16-byte pattern leaves the
// low 64 OR'd and the high 64 zero; orr v0.4s,#1 keeps the high 64
// OR'd). The upper-zeroing surprises but it is what hardware does
// for every modified-immediate form, read-modify-write included.
@ movi_orr inout Machine m i rd i lanebytes i width i lane → v {
    : i lm ( bitmask * 8 lanebytes )
    : i lv & lane lm
    : i nl / width * 8 lanebytes
    : ~ i i 0
    ~ < i nl {
        : i a ( fp_get_lane . m cpu rd i lanebytes )
        : i r1 | a lv
        : i r & r1 lm
        ( fp_set_lane . m cpu rd i lanebytes r )
        = i + i 1
    }
    ? == width 64 {
        : ~ i z 8
        ~ < z 16 {
            ( fp_set_byte . m cpu rd z 0 )
            = z + z 1
        }
    } {}
    ^ v
}

// Lane geometry of a modified immediate, from cmode<3:1> (c3):
// element size in bits.
@ movi_esize i c3 → i {
    ? < c3 4 { ^ 32 } { ? < c3 6 { ^ 16 } { ^ 32 } }
}

// Lane shift of a modified immediate, from cmode<3:1> (c3) and
// cmode itself (the MSL forms c/d shift by 8/16).
@ movi_shift i cmode i c3 → i {
    ?? c3 {
        0 → { ^ 0 }
        1 → { ^ 8 }
        2 → { ^ 16 }
        3 → { ^ 24 }
        4 → { ^ 0 }
        5 → { ^ 8 }
        _ → { ? == cmode 12 { ^ 8 } { ^ 16 } }
    }
}

@ ex_movi inout Machine m i word → v {
    // The row's pattern covers the whole modified-immediate /
    // shift-by-immediate class space (they share every fixed bit).
    // Real modified-immediate words always have b23:b19 = 00000
    // (llvm emits immediates <= 255, so imm8 <= 7); every valid
    // shift-by-immediate word has immh:immb >= 8, i.e. b23:b19 != 0.
    // Dispatch on those bits so a shift word is never silently
    // executed as a movi.
    ? != & >> word 19 31 0 {
        ( ex_shiftimm m word )
        ^ v
    } {}
    : i rd ( a64_rd word )
    : i imm ( a64_imm_extract IMMF_MOVIK word )
    : i q >> imm 18
    : i op & >> imm 17 1
    : i imm8 & >> imm 9 255
    : i cmode & >> imm 5 15
    : i imm2 & >> imm 3 3
    : i imm3 & imm 7
    : i imm13 | | << imm8 5 << imm2 3 imm3
    : i width ? == q 1 128 64
    // Modified-immediate semantics, verified bit-for-bit against
    // qemu-aarch64 (guest moviall.s) and llvm-objdump printouts:
    //   concat = imm8:imm2:imm3 (13 bits, <= 255 in practice)
    //   cmode<3:1> picks the lane geometry:
    //     000..011 → 32-bit lanes, concat << 0/8/16/24
    //     100/101  → 16-bit lanes, concat << 0/8
    //     110      → 32-bit lanes, MSL mask: ((concat+1) << 8|16) - 1
    //   cmode 1110: see the branch below (re-derived from llvm-objdump;
    //     op selects 8-bit lanes vs 64-bit byte-mask lanes)
    //   op (b29) + cmode<0> (b12) pick the operation for cmode <= 1101:
    //     op=0, cmode even  → MOVI: write lane
    //     op=1, cmode even  → MVNI: write ~lane (masked to lane width)
    //     op=0, cmode odd   → ORR:  dest lane |= lane  (
    //                        0x0f001420 = orr v0.2s,#1 — an earlier
    //                        revision of this comment wrongly called
    //                        this form an invalid "ORN" and stopped)
    //     op=1, cmode odd   → BIC:  dest lane &= ~lane  (cmode <= 0xb)
    //     cmode c/d         → op selects MOVI / MVNI of the MSL mask
    //   cmode f is not a valid encoding; it stops the machine.
    //   Every form — write and read-modify-write alike — ZEROES the
    //   upper 64 bits of the destination when Q=0 (qemu-verified).
    ? == cmode 14 {
        // cmode 1110, re-derived bit-for-bit from llvm-objdump
        // printouts (the earlier model was only right for concat in
        // {0,1}, where the old and new rules coincide):
        //   op=0 → 8-bit lanes (Q=1: 16 lanes, Q=0: 8 lanes),
        //          lane = concat & 0xff
        //   op=1 → 64-bit lanes (Q=1: 2 lanes, Q=0: 1 lane), lane =
        //          byte mask: each set bit k of concat (k < 8) puts
        //          0xff in byte k of the lane. concat >= 256 (a byte
        //          position past the 64-bit lane) is unallocated.
        // llvm prints movi for both forms; there is no invert form.
        ? >= imm13 256 { ( stop_unknown m word ) ^ v } {}
        ? == op 0 {
            : i lane & imm13 255
            ( movi_lanes m rd 8 width lane )
            ^ v
        } {
            : ~ i lane 0
            : ~ i k 0
            ~ < k 8 {
                ? == & >> imm13 k 1 1 { = lane | lane << 255 * k 8 } {}
                = k + k 1
            }
            ( movi_lanes m rd 64 width lane )
            ^ v
        }
    } {}
    ? >= cmode 15 { ( known_or_stop m word ( fp_vec_imm . m cpu word ) ) ^ v } {}
    : i c3 >> cmode 1
    : i esize ( movi_esize c3 )
    : i sh ( movi_shift cmode c3 )
    : ~ i lane 0
    ? == c3 6 {
        // MSL mask: ((concat+1) << sh) - 1
        = lane - << + imm13 1 sh 1
    } {
        = lane << imm13 sh
    }
    : i odd & cmode 1
    : ~ i wlane lane
    ? != op 0 { = wlane ~ lane } {}
    ? == c3 6 {
        // MSL mask forms: op selects MOVI / MVNI (write forms)
        ( movi_lanes m rd esize width wlane )
        ^ v
    } {}
    ? == op 0 {
        ? == odd 0 {
            ( movi_lanes m rd esize width lane )
            ^ v
        } {
            // ORR: dest lane |= imm-lane (movi_orr zeroes the upper
            // 64 bits on Q=0, like every modified-immediate form)
            ( movi_orr m rd / esize 8 width lane )
            ^ v
        }
    } {}
    ? == odd 0 {
        // MVNI: write ~lane, masked to the lane width by movi_lanes
        ( movi_lanes m rd esize width wlane )
        ^ v
    } {
        // BIC: dest lane &= ~lane
        ( movi_bic m rd / esize 8 width lane )
        ^ v
    }
}

// ── ASIMD extract (op 353) ────────────────────────────────────────
// ext Vd, Vn, Vm, #imm4: result byte i is byte (i + imm4) of the
// concatenation of Vn (low half) and Vm (high half), over the
// Q-selected width (16 bytes for Q=1, 8 for Q=0). A Q=0 write
// zeroes the upper half of the destination. All source bytes are
// read before any destination byte is written, so in-place forms
// (rd == rn == rm, which busybox uses) are correct. Semantics
// verified byte-for-byte against qemu-aarch64 (guest exttest.s).
@ ex_asimext inout Machine m i word → v {
    : i q & >> word 30 1
    : i imm4 & >> word 11 15
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    ? & == q 0 >= imm4 8 { ( stop_unknown m word ) ^ v } {}
    : i n ? == q 1 16 8
    : ~ i lo 0
    : ~ i hi 0
    : ~ i i 0
    ~ < i n {
        : i src + i imm4
        : ~ i b 0
        ? < src n {
            = b ( fp_get_byte . m cpu rn src )
        } {
            = b ( fp_get_byte . m cpu rm - src n )
        }
        ? < i 8 {
            = lo | lo << b * i 8
        } {
            = hi | hi << b - * i 8 64
        }
        = i + i 1
    }
    ( fp_set128 . m cpu rd lo hi )
    ^ v
}

// ── ASIMD load/store multiple structures (ops 348..349) ────────────
// ld1/st1 (1..4 registers, no interleave), ld2/ld3/ld4 (interleaved),
// no-offset and post-index forms. The opcode field picks the register
// count and the interleaving; Q picks 8 vs 16 bytes per register;
// size is the element size for the interleaved forms. A Q=0 load
// zeroes the upper half of each destination register, as a d-write
// does. Post-index steps Rn by the total byte count (Rm = 31) or by
// X[Rm]. The replicate forms (b24 = 1) are not in the table and stop
// the machine as unknown instructions.

// opcode → nregs | (inter << 4); -1 for an encoding we do not implement.
@ ldmulti_params i opc → i {
    ?? opc {
        7 → { ^ + 1 16 }
        10 → { ^ + 2 16 }
        6 → { ^ + 3 16 }
        2 → { ^ + 4 16 }
        8 → { ^ + 2 * 16 2 }
        4 → { ^ + 3 * 16 3 }
        0 → { ^ + 4 * 16 4 }
        _ → { ^ -1 }
    }
}

@ ex_ldmulti inout Machine m i word b post → v {
    : i imm ( a64_imm_extract IMMF_LDMK word )
    : i q >> imm 7
    : i l & >> imm 6 1
    : i opc & >> imm 2 15
    : i size & imm 3
    : i p ( ldmulti_params opc )
    ? == p -1 { ( stop_unknown m word ) ^ v } {}
    : i nregs & p 15
    : i inter >> p 4
    : i rt ( a64_rd word )
    : i rn ( a64_rn word )
    : i addr ( cpu_rsp . m cpu rn )
    : i esize << 1 size
    : i regbytes * 8 + q 1
    : i total * regbytes nregs
    ? ! ( mem_ok . m mem addr total ) {
        ( mem_fault . m mem addr `mem: ld1/st1 block outside window` )
        ^ v
    } {}
    // a Q=0 load writes whole d-registers: zero the upper halves first
    ? & & == l 1 == q 0 > nregs 0 {
        : ~ i r 0
        ~ < r nregs {
            ( fp_set128 . m cpu & + rt r 31 0 0 )
            = r + r 1
        }
    } {}
    : i nelems / total esize
    : ~ i e 0
    ~ < e nelems {
        : i reg ? == inter 1 / * e esize regbytes % e inter
        : i inreg ? == inter 1 % * e esize regbytes * / e inter esize
        : i gr & + rt reg 31
        // every byte of the element transfers, not just its first:
        // esize > 1 forms (ld1 {v4.2d, v5.2d} et al.) otherwise leave
        // the remaining element bytes stale (found via glibc strcspn:
        // its 32-byte reject-table load read back mostly zeros)
        : ~ i k 0
        ~ < k esize {
            : i dste + inreg k
            : i srca + addr + * e esize k
            ? == l 1 {
                ( fp_set_byte . m cpu gr dste ( mem_r8 . m mem srca ) )
            } {
                ( mem_w8 . m mem srca ( fp_get_byte . m cpu gr dste ) )
            }
            = k + k 1
        }
        = e + e 1
    }
    ? post {
        : i rm ( a64_rm word )
        : i inc ? == rm 31 total ( cpu_rz . m cpu rm )
        ( cpu_wsp . m cpu rn + addr inc )
    } {}
}

// ── ASIMD load/store single structure to one lane (ops 463..465, ──
// 0x0d400640 = ld1 { v0.b }[1], [x18]).
// Field map (empirical, 35 clang/llvm-objdump probes; see the a64.isa
// row comments): Q=b30, post=b23, L=b22 (1=load), count = 1+b21+2*b13,
// Rm=b20:16 (post-index register; 31 = immediate step esize*count;
// must be 0 when post=0), S=b12, size=b11:10, Rn=b9:5, Rt=b4:0.
// Element class from b15:b14 (the op row already fixed it; decoded
// here from the word so one executor serves all three rows):
//   00 .b: esize 1, index = Q:S:size
//   01 .h: esize 2, index = Q:S:b11, b10 must be 0
//   10 .s: esize 4, index = Q:S,   size must be 00
//      .d: esize 8, index = Q,      size must be 01 and S must be 0
//   11:    unallocated -> stop
// Semantics (qemu .inst-proven): the memory address is Rn + k*esize
// for the k-th register — the lane index selects only the register
// lane. Loads write ONE lane of each destination register and
// PRESERVE every other lane including the Q=0 upper 64 bits (true
// read-modify-write, unlike full-vector writes). Stores read one
// lane per register. Post-index advances Rn by esize*count (Rm=31)
// or X[Rm]; the writeback follows the load/store SP rule (cpu_wsp).
// Register indices wrap mod 32. Anything unallocated stops the
// machine — never a silent no-op.
@ ex_lane1 inout Machine m i word i op → v {
    : i q & >> word 30 1
    : i post & >> word 23 1
    : i isload & >> word 22 1
    : i c1 & >> word 21 1
    : i rm & >> word 16 31
    : i b15 & >> word 15 1
    : i b14 & >> word 14 1
    : i c2 & >> word 13 1
    : i s & >> word 12 1
    : i sz & >> word 10 3
    : i b11 & >> word 11 1
    : i b10 & >> word 10 1
    : i rn ( a64_rn word )
    : i rt ( a64_rd word )
    : i count + 1 + c1 * 2 c2
    ? & == b15 1 == b14 1 { ( stop_unknown m word ) ^ v } {}
    : ~ i esize 0
    : ~ i index 0
    ? == b15 0 {
        ? == b14 0 {
            = esize 1
            = index + * q 8 + * s 4 sz
        } {
            ? != b10 0 { ( stop_unknown m word ) ^ v } {}
            = esize 2
            = index + * q 4 + * s 2 b11
        }
    } {
        ? == sz 0 {
            = esize 4
            = index + * q 2 s
        } {
            ? & == sz 1 == s 0 {
                = esize 8
                = index q
            } {
                ( stop_unknown m word ) ^ v
            }
        }
    }
    : ~ i step 0
    ? == post 1 {
        ? == rm 31 { = step * esize count } { = step ( cpu_rz . m cpu rm ) }
    } {
        ? != rm 0 { ( stop_unknown m word ) ^ v } {}
    }
    : i base ( cpu_rsp . m cpu rn )
    : i total * esize count
    ? ! ( mem_ok . m mem base total ) {
        ( mem_fault . m mem base `mem: ld/st lane outside window` )
        ^ v
    } {}
    : ~ i k 0
    ~ < k count {
        : i gr & + rt k 31
        : i addr + base * k esize
        ? == isload 1 {
            : i val ? == esize 1 ( mem_r8 . m mem addr ) ? == esize 2 ( mem_r16 . m mem addr ) ? == esize 4 ( mem_r32 . m mem addr ) ( mem_r64 . m mem addr )
            ( fp_set_lane . m cpu gr index esize val )
        } {
            : i val ( fp_get_lane . m cpu gr index esize )
            ? == esize 1 { ( mem_w8 . m mem addr val ) } {
                ? == esize 2 { ( mem_w16 . m mem addr val ) } {
                    ? == esize 4 { ( mem_w32 . m mem addr val ) } {
                        ( mem_w64 . m mem addr val )
                    } } }
        }
        = k + k 1
    }
    ? == post 1 { ( cpu_wsp . m cpu rn + base step ) } {}
}

// ── ASIMD three-same / two-reg-misc vector integer (ops 350..351) ──
// Element-wise operations on lanes of 1<<size bytes; Q picks 8 vs 16
// bytes per register. three-same dispatches on (U, opc5, size):
//   opc5 10000: add (U=0) / sub (U=1)
//   opc5 10001: cmtst (U=0) / cmeq (U=1)
//   opc5 00011: U=0: and/bic/orr/orn by size 0..3
//               U=1: eor/bsl/bit/bif by size 0..3
//   opc5 00110: cmgt (U=0) / cmhi (U=1)   opc5 00111: cmge / cmhs
//   opc5 10100: smaxp / umaxp   opc5 10101: sminp / uminp
//   opc5 10111: addp (U=0)
// two-reg-misc dispatches on (U, opc5): cmeq #0 (U=0 opc5 10011),
// cnt (U=0 opc5 01011), mvn (U=1 opc5 01011). Compares answer
// all-ones or 0 per lane. Anything else stops the machine as an
// unknown instruction — never a silent no-op.

// lanes are zero-extended: compare them with their signs in place
@ lane_signed_ge i a i b i esize → b {
    ^ >= ( vi_sx a * 8 esize ) ( vi_sx b * 8 esize )
}

@ lane_signed_gt i a i b i esize → b {
    ^ > ( vi_sx a * 8 esize ) ( vi_sx b * 8 esize )
}

// kind: 0 add, 1 sub, 2 cmtst, 3 cmeq, 8 cmge, 9 cmgt, 10 cmhi,
// 11 cmhs, 16 and, 17 bic, 18 orr, 19 orn, 20 eor, 21 bsl, 22 bit,
// 23 bif. a = rn lane, b = rm lane, d = rd lane (for bsl/bit/bif).
@ lane_eval i kind i a i b i d i esize → i {
    ?? kind {
        0 → { ^ + a b }
        1 → { ^ - a b }
        2 → { ^ ? != & a b 0 - 0 1 0 }
        3 → { ^ ? == a b - 0 1 0 }
        8 → { ^ ? ( lane_signed_ge a b esize ) - 0 1 0 }
        9 → { ^ ? ( lane_signed_gt a b esize ) - 0 1 0 }
        10 → { ^ ? ( u_ge b a ) 0 - 0 1 }
        11 → { ^ ? ( u_ge a b ) - 0 1 0 }
        16 → { ^ & a b }
        17 → { ^ & a ~ b }
        18 → { ^ | a b }
        19 → { ^ | a ~ b }
        20 → { ^ ^^ a b }
        21 → { ^ | & d a & ~ d b }
        22 → { ^ | & d ~ b & a b }
        23 → { ^ | & d b & a ~ b }
        // 24..26: the vector mul/mla/mls family (as in
        // libcrypto's 0x6e7d9419 = mls v25.8h,v0.8h,v29.8h).
        // fp_get_lane zero-extends and fp_set_lane truncates to the
        // lane width, so the plain i product's low esize bits are the
        // result — signedness is irrelevant mod 2^esize and the i64
        // wrap only affects bits above the lane.
        24 → { ^ * a b }
        25 → { ^ + d * a b }
        26 → { ^ - d * a b }
        // 27/28: saturating subtract — sqsub (opc5 5, U=0) / uqsub
        // (opc5 5, U=1); 0x2ea02c20 =
        // uqsub v0.2s, v1.2s, v0.2s. The signed form clamps the true
        // difference to the lane's signed range; the unsigned form
        // floors at 0. Both compare before subtracting so the w=64
        // case (where the true difference can exceed 64 bits) never
        // overflows i64: for sb >= 0 the result underflows only when
        // sa < vmin + sb, for sb < 0 it overflows only when
        // sa > vmax + sb; in the remaining cases sa - sb lies inside
        // [vmin, vmax]. a and b arrive zero-extended (fp_get_lane),
        // so the unsigned compare is the plain u_ge sign-flip.
        27 → {
            : i w * esize 8
            : i sa >> << a - 64 w - 64 w
            : i sb >> << b - 64 w - 64 w
            : i vmin - 0 << 1 - w 1
            : i vmax + vmin ( bitmask w )
            ? >= sb 0 {
                ? < sa + vmin sb { ^ vmin } { ^ - sa sb }
            } {
                ? > sa + vmax sb { ^ vmax } { ^ - sa sb }
            }
        }
        28 → { ^ ? ( u_ge a b ) - a b 0 }
        _ → { ^ 0 }
    }
}

@ neon_lane_op inout Machine m i rd i rn i rm i lanes i esize i mask i kind → v {
    : ~ i i 0
    ~ < i lanes {
        : i a ( fp_get_lane . m cpu rn i esize )
        : i b ( fp_get_lane . m cpu rm i esize )
        : i d ( fp_get_lane . m cpu rd i esize )
        ( fp_set_lane . m cpu rd i esize & ( lane_eval kind a b d esize ) mask )
        = i + i 1
    }
}

// Pairwise ops: result lane i = op(a[2i], a[2i+1]) for the lower half,
// op(b[2i], b[2i+1]) for the upper half.
@ pair_eval i opc5 i u i x i y i esize → i {
    ?? opc5 {
        23 → { ^ + x y }
        20 → { ^ ? == u 0 ? ( lane_signed_ge x y esize ) x y ? > x y x y }
        21 → { ^ ? == u 0 ? ( lane_signed_ge x y esize ) y x ? > x y y x }
        _ → { ^ 0 }
    }
}

@ neon_pairwise inout Machine m i rd i rn i rm i lanes i esize i mask i opc5 i u → v {
    : i half / lanes 2
    // snapshot both sources before writing: rd may alias rn or rm, and
    // the upper-half writes would corrupt source lanes not yet read
    : i rno ( fp_lo . m cpu rn )
    : i rnh ( fp_hi . m cpu rn )
    : i rmo ( fp_lo . m cpu rm )
    : i rmh ( fp_hi . m cpu rm )
    : ~ i i 0
    ~ < i half {
        : i a0 ( snap_lane rno rnh * 2 i esize )
        : i a1 ( snap_lane rno rnh + * 2 i 1 esize )
        : i b0 ( snap_lane rmo rmh * 2 i esize )
        : i b1 ( snap_lane rmo rmh + * 2 i 1 esize )
        ( fp_set_lane . m cpu rd i esize & ( pair_eval opc5 u a0 a1 esize ) mask )
        ( fp_set_lane . m cpu rd + i half esize & ( pair_eval opc5 u b0 b1 esize ) mask )
        = i + i 1
    }
}

// ── ASIMD variable-shift 3same family ─────────────────────────────
// sshl/ushl (opc5=8), sqshl/uqshl (opc5=9), srshl/urshl (opc5=10),
// sqrshl/uqrshl (opc5=11); U=1 selects the unsigned form. Semantics
// verified byte-exact against qemu-aarch64 (tests/guests/vshifttest.s):
// the shift amount is the SIGNED LOW BYTE of the matching amount lane
// (not the full lane: a halfword amount of 255 means -1). amt >= 0
// shifts left — wrapping for opc5 8/10, saturating for opc5 9/11 —
// and amt < 0 shifts right by -amt, arithmetic for U=0 and logical
// for U=1, with a +1<<(s-1) rounding term for opc5 10/11. Left
// amounts >= the lane width give 0 (wrapping forms) or saturate by
// sign (saturating forms, val==0 gives 0). Right shifts with
// s >= width give the sign pattern (signed non-rounding), 0 (every
// other form) — except unsigned rounding at s == width exactly,
// which gives 1 when the lane is >= 2^(w-1).

// unsigned 64-bit comparisons via sign-bit flip (i compares signed)
@ u_gt i a i b → b { ^ > ^^ a << 1 63 ^^ b << 1 63 }

@ u_ge i a i b → b { ^ >= ^^ a << 1 63 ^^ b << 1 63 }

// logical right shift of a 64-bit pattern, 1 <= s <= 63
@ lsr64 i x i s → i { ^ & >> x s + << 1 - 64 s -1 }

// one lane of the variable-shift family. w = lane width in bits,
// mask = low-w ones pattern (-1 for w=64), uval = lane bit pattern,
// amt = signed shift amount (-128..127).
@ vshift_lane i uval i amt i w i mask i opc5 i u → i {
    : i vmin - 0 << 1 - w 1
    : i vmax + vmin mask
    : i neg != & >> uval - w 1 1 0
    : i sval >> << uval - 64 w - 64 w
    ? >= amt 0 {
        ? >= amt w {
            // left shift by >= the lane width
            ? | == opc5 8 == opc5 10 { ^ 0 } {
                ? == u 0 { ^ ? == uval 0 0 ? neg vmin vmax } { ^ ? == uval 0 0 mask }
            }
        } {
            ? | == opc5 8 == opc5 10 { ^ & << uval amt mask } {
                ? == u 0 {
                    // signed saturating left
                    ? >= sval 0 {
                        ^ ? > sval >> vmax amt vmax << sval amt
                    } {
                        ^ ? < sval >> vmin amt vmin << sval amt
                    }
                } {
                    // unsigned saturating left
                    : i lim ? == amt 0 mask + << 1 - w amt -1
                    ^ ? ( u_gt uval lim ) mask & << uval amt mask
                }
            }
        }
    } {
        // right shift by s = -amt (1..128)
        : i s - 0 amt
        ? >= s w {
            ? == u 0 {
                ? | == opc5 8 == opc5 9 { ^ ? neg mask 0 } { ^ 0 }
            } {
                ? | == opc5 8 == opc5 9 { ^ 0 } {
                    ^ ? & == s w ( u_ge uval << 1 - w 1 ) 1 0
                }
            }
        } {
            ? == u 0 {
                ? | == opc5 8 == opc5 9 {
                    ^ & >> sval s mask
                } {
                    // rounding: (val>>s) + bit(val, s-1), no overflow
                    ^ & + >> sval s & >> sval - s 1 1 mask
                }
            } {
                ? | == opc5 8 == opc5 9 {
                    ^ & ( lsr64 uval s ) mask
                } {
                    ^ & + ( lsr64 uval s ) & >> uval - s 1 1 mask
                }
            }
        }
    }
}

@ neon_vshift inout Machine m i rd i rn i rm i lanes i esize i mask i opc5 i u → v {
    : i w * esize 8
    : ~ i i 0
    ~ < i lanes {
        : i a ( fp_get_lane . m cpu rn i esize )
        : i b ( fp_get_lane . m cpu rm i esize )
        // amount = signed low byte of the amount lane
        : i amt >> << & b 255 56 56
        // same-lane dependency only, so rd may alias rn/rm
        ( fp_set_lane . m cpu rd i esize & ( vshift_lane a amt w mask opc5 u ) mask )
        = i + i 1
    }
}

@ ex_3same inout Machine m i word → v {
    : i imm ( a64_imm_extract IMMF_V3K word )
    : i q >> imm 8
    : i u & >> imm 7 1
    : i size & >> imm 5 3
    : i opc5 & imm 31
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i esize << 1 size
    : i total * 8 + q 1
    : i lanes / total esize
    ? >= opc5 24 { ( ex_vector m word ) ^ v } {}
    : i mask ? == esize 8 - 0 1 - << 1 * esize 8 1
    // Q=0 writes zero the upper half of rd (qemu-verified); every
    // path below shares that rule
    ? | == opc5 8 | == opc5 9 | == opc5 10 == opc5 11 {
        ( neon_vshift m rd rn rm lanes esize mask opc5 u )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? == opc5 16 {
        ( neon_lane_op m rd rn rm lanes esize mask ? == u 0 0 1 )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? == opc5 17 {
        ( neon_lane_op m rd rn rm lanes esize mask ? == u 0 2 3 )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? == opc5 3 {
        ( neon_lane_op m rd rn rm lanes esize mask + 16 + * u 4 size )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? == opc5 6 {
        ( neon_lane_op m rd rn rm lanes esize mask ? == u 0 9 10 )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? == opc5 7 {
        ( neon_lane_op m rd rn rm lanes esize mask ? == u 0 8 11 )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? | == opc5 20 == opc5 21 {
        ( neon_pairwise m rd rn rm lanes esize mask opc5 u )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? & == opc5 23 == u 0 {
        ( neon_pairwise m rd rn rm lanes esize mask opc5 u )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    // mul/mla/mls (vector), opc5 10010 = mla
    // (U=0) / mls (U=1); opc5 10011 = mul (U=0; pmul for U=1 is vec_int's).
    // esize 64 (size=3) is unallocated for all three — clang
    // rejects the .d forms. Every encoding verified bit-for-bit
    // against clang+llvm-objdump (14 probe words across
    // 8b/16b/4h/8h/2s/4s, Q=0/1); semantics guest
    // tests/guests/neonmul.s. No new table row: the words already
    // decode as neon.3same (op 350); this extends the executor.
    ? | == opc5 18 == opc5 19 {
        ? == size 3 {
            ( stop_unknown m word )
            ^ v
        } {}
        ? == opc5 18 {
            ( neon_lane_op m rd rn rm lanes esize mask ? == u 0 25 26 )
        } {
            ? == u 0 {
                ( neon_lane_op m rd rn rm lanes esize mask 24 )
            } {
                ( ex_vector m word )
                ^ v
            }
        }
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    // sqsub/uqsub (opc5 5; U selects signed/unsigned), as in
    // 0x2ea02c20 = uqsub v0.2s. All element sizes including .d
    // are allocated. Semantics in lane_eval kinds 27/28; directed
    // guest tests/guests/satsub.s.
    ? == opc5 5 {
        ( neon_lane_op m rd rn rm lanes esize mask ? == u 0 27 28 )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ( ex_vector m word )
}

// compare-with-zero 2misc family (opc5 17/19/21, verified against
// qemu with tests/guests/misc2test.s): the predicate applies to the
// SIGN-EXTENDED lane value — opc5 17 = cmgt (U=0) / cmge (U=1),
// opc5 19 = cmeq (U=0) / cmle (U=1), opc5 21 = cmlt (U=0 only; U=1
// is unallocated and stops in the dispatcher). kind: 0=gt 1=ge 2=eq
// 3=le 4=lt. A true lane is all-ones, a false lane is 0.
@ misc2_cmp inout Machine m i rd i rn i lanes i esize i mask i kind → v {
    : i sbits * esize 8
    : ~ i i 0
    ~ < i lanes {
        // sign-extend the lane (same double-shift ext_lane uses)
        : i a >> << ( fp_get_lane . m cpu rn i esize ) - 64 sbits - 64 sbits
        : i r ? == kind 0 > a 0 ? == kind 1 >= a 0 ? == kind 2 == a 0 ? == kind 3 <= a 0 < a 0
        ( fp_set_lane . m cpu rd i esize ? r mask 0 )
        = i + i 1
    }
}

@ ex_2misc inout Machine m i word → v {
    : i imm ( a64_imm_extract IMMF_V3K8 word )
    : i q >> imm 8
    : i u & >> imm 7 1
    : i size & >> imm 5 3
    // V3K8 carries op4 at imm 4:1 with b11 fixed to 1, so the real
    // opc5 (b15:11) is (op4 << 1) | 1 — always odd
    : i opc5 | << & >> imm 1 15 1 1
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i esize << 1 size
    : i total * 8 + q 1
    : i lanes / total esize
    : i mask ? == esize 8 - 0 1 - << 1 * esize 8 1
    ? | == opc5 17 == opc5 19 {
        // cmgt/cmge (opc5 17) and cmeq/cmle (opc5 19) against #0
        ( misc2_cmp m rd rn lanes esize mask ? == opc5 17 ? == u 0 0 1 ? == u 0 2 3 )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? & == opc5 21 == u 0 {
        // cmlt #0 (U=1 is unallocated and falls through to the stop)
        ( misc2_cmp m rd rn lanes esize mask 4 )
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? == opc5 23 {
        // abs (U=0) / neg (U=1): wrapping at the lane width, so
        // abs/neg of the most negative lane value gives itself back
        : ~ i i 0
        ~ < i lanes {
            : i sbits * esize 8
            : i a >> << ( fp_get_lane . m cpu rn i esize ) - 64 sbits - 64 sbits
            ( fp_set_lane . m cpu rd i esize ? == u 0 ? < a 0 - 0 a a - 0 a )
            = i + i 1
        }
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? & == opc5 11 == u 0 {
        // cnt: per-byte population count (size must be 0)
        ? != size 0 { ( stop_unknown m word ) ^ v } {}
        : ~ i i 0
        ~ < i lanes {
            : i a ( fp_get_lane . m cpu rn i esize )
            : ~ i c 0
            : ~ i k 0
            ~ < k 8 {
                = c + c & >> a k 1
                = k + k 1
            }
            ( fp_set_lane . m cpu rd i esize c )
            = i + i 1
        }
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? & == opc5 11 == u 1 {
        ? != size 0 { ( ex_vector m word ) ^ v } {}
        // mvn: bitwise not of the source
        : ~ i i 0
        ~ < i lanes {
            : i a ( fp_get_lane . m cpu rn i esize )
            ( fp_set_lane . m cpu rd i esize & ~ a mask )
            = i + i 1
        }
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? | == opc5 5 == opc5 13 {
        // saddlp/uaddlp (opc5 5) and sadalp/uadalp (opc5 13): the
        // pairwise widening add (and accumulate) family, which lives
        // inside the two-register-misc encode space. size = log2 of
        // the SOURCE element bytes (0=b, 1=h, 2=s; 3 is reserved and
        // stops); U selects unsigned (1) over signed (0). Dest lanes
        // are half the source lanes at double width:
        // dest[i] = src[2i] + src[2i+1], each extended from the
        // source width; adalp adds into the current dest lane
        // (fp_set_lane masks, so the accumulate wraps at the dest
        // width). Q=0 zeroes the upper half of the destination.
        // Encoding verified bit-for-bit against clang+llvm-objdump
        // (uaddlp v0.8h, v1.16b = 0x6e202820, uadalp v0.8h, v1.16b =
        // 0x6e206820, saddlp = 0x4e202820, sadalp = 0x4e206820);
        // semantics verified against qemu-aarch64 with the directed
        // guest tests/guests/lptest.s.
        ? == size 3 { ( stop_unknown m word ) ^ v } {}
        : i sesize << 1 size
        : i desize * 2 sesize
        : i dlanes / total desize
        : ~ i i 0
        ~ < i dlanes {
            : ~ i s + ( ext_lane ( fp_get_lane . m cpu rn * i 2 sesize ) sesize u ) ( ext_lane ( fp_get_lane . m cpu rn + * i 2 1 sesize ) sesize u )
            ? == opc5 13 { = s + s ( fp_get_lane . m cpu rd i desize ) } {}
            ( fp_set_lane . m cpu rd i desize s )
            = i + i 1
        }
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    // rev64 / rev32 / rev16 (libssl's
    // 0x0e200bff = rev64 v31.8b, v31.8b). opc5 00001: U=0 rev64
    // (size 0..2; size 3 unallocated), U=1 rev32 (size 0..1;
    // size >= 2 unallocated); opc5 00011: U=0 rev16 (size 0 only),
    // U=1 unallocated (falls through to the stop). Reverse
    // esize-byte elements within each chunk (8/4/2 bytes); the
    // source is snapshotted (rd may alias rn); Q=0 zeroes the upper
    // half. Encodings verified vs clang+llvm-objdump (12 probes);
    // boundary forms rejected by clang. Guest: tests/guests/rev.s.
    ? == opc5 1 {
        ? & == u 1 > size 1 { ( stop_unknown m word ) ^ v } {}
        ? & == u 0 == size 3 { ( stop_unknown m word ) ^ v } {}
        : i chunkb ? == u 0 8 4
        : i chunkl / chunkb esize
        : i rno ( fp_lo . m cpu rn )
        : i rnh ( fp_hi . m cpu rn )
        : ~ i i 0
        ~ < i lanes {
            : i src + * / i chunkl chunkl - - chunkl 1 % i chunkl
            : i a ( snap_lane rno rnh src esize )
            ( fp_set_lane . m cpu rd i esize a )
            = i + i 1
        }
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ? & == opc5 3 == u 0 {
        // rev16: byte pairs within each halfword (size must be 0)
        ? != size 0 { ( stop_unknown m word ) ^ v } {}
        : i rno ( fp_lo . m cpu rn )
        : i rnh ( fp_hi . m cpu rn )
        : ~ i i 0
        ~ < i lanes {
            : i src + * / i 2 2 - 1 % i 2
            : i a ( snap_lane rno rnh src esize )
            ( fp_set_lane . m cpu rd i esize a )
            = i + i 1
        }
        ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        ^ v
    } {}
    ( ex_vector m word )
}

// ── the dispatcher for ops 278..346 ──────────────────────────────

// ── ASIMD permute: uzp1/uzp2/trn1/trn2/zip1/zip2 (ops 354..359) ───
// Element size = 1<<size bytes (size 0..3 → b/h/s/d lanes); a Q=1
// vector holds 16/esize elements per source, Q=0 holds 8/esize and
// zeroes the upper half of the destination. Both sources are
// snapshotted lane by lane BEFORE any destination write: glibc
// 2.44's ld.so executes uzp1 v30.2d, v28.2d, v30.2d with Vd==Vm,
// and writing first would corrupt unread source lanes (the same
// read-after-write rule as snap_byte/snap_lane). Semantics per the
// ARM ARM, verified byte-exact against qemu-aarch64 with
// tests/guests/permutetest.s (n = elements per source, h = n/2):
//   uzp1: dst = vn[0,2,4,…] ++ vm[0,2,4,…]     (even elements)
//   uzp2: dst = vn[1,3,5,…] ++ vm[1,3,5,…]     (odd elements)
//   zip1: dst = vn[0],vm[0],vn[1],vm[1],…      (low halves interleaved)
//   zip2: dst = vn[h],vm[h],vn[h+1],vm[h+1],…  (high halves interleaved)
//   trn1: dst = vn[0],vm[0],vn[2],vm[2],…      (even rows interleaved)
//   trn2: dst = vn[1],vm[1],vn[3],vm[3],…      (odd rows interleaved)

@ ex_permute inout Machine m i word i op → v {
    : i imm ( a64_imm_extract IMMF_VPERMQ word )
    : i q & >> imm 2 1
    : i size & imm 3
    ? & == q 0 == size 3 { ( stop_unknown m word ) ^ v } {}
    : i esize << 1 size
    : i vb ? == q 1 16 8
    : i n / vb esize
    : i half / n 2
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    // snapshot both sources before writing the destination
    : ( Vec i ) sn ( vec_new [i] )
    : ( Vec i ) sm ( vec_new [i] )
    : ~ i i 0
    ~ < i n {
        ( vec_push [i] sn ( fp_get_lane . m cpu rn i esize ) )
        ( vec_push [i] sm ( fp_get_lane . m cpu rm i esize ) )
        = i + i 1
    }
    : ( Vec i ) dst ( vec_new [i] )
    : ~ i k 0
    ?? op {
        OP_UZP1 → {
            ~ < k half {
                ( vec_push [i] dst ( vec_at [i] sn * 2 k ) )
                = k + k 1
            }
            = k 0
            ~ < k half {
                ( vec_push [i] dst ( vec_at [i] sm * 2 k ) )
                = k + k 1
            }
        }
        OP_UZP2 → {
            ~ < k half {
                ( vec_push [i] dst ( vec_at [i] sn + * 2 k 1 ) )
                = k + k 1
            }
            = k 0
            ~ < k half {
                ( vec_push [i] dst ( vec_at [i] sm + * 2 k 1 ) )
                = k + k 1
            }
        }
        OP_ZIP1 → {
            ~ < k half {
                ( vec_push [i] dst ( vec_at [i] sn k ) )
                ( vec_push [i] dst ( vec_at [i] sm k ) )
                = k + k 1
            }
        }
        OP_ZIP2 → {
            ~ < k half {
                ( vec_push [i] dst ( vec_at [i] sn + half k ) )
                ( vec_push [i] dst ( vec_at [i] sm + half k ) )
                = k + k 1
            }
        }
        OP_TRN1 → {
            ~ < k half {
                ( vec_push [i] dst ( vec_at [i] sn * 2 k ) )
                ( vec_push [i] dst ( vec_at [i] sm * 2 k ) )
                = k + k 1
            }
        }
        OP_TRN2 → {
            ~ < k half {
                ( vec_push [i] dst ( vec_at [i] sn + * 2 k 1 ) )
                ( vec_push [i] dst ( vec_at [i] sm + * 2 k 1 ) )
                = k + k 1
            }
        }
        _ → { ( stop_unknown m word ) ^ v }
    }
    // write the destination lanes, then zero the upper half for Q=0
    = k 0
    ~ < k n {
        ( fp_set_lane . m cpu rd k esize ( vec_at [i] dst k ) )
        = k + k 1
    }
    ? == q 0 {
        ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 )
    } {}
}

// ── ASIMD two-misc b16=1 variant (op 360): xtn (opc5=5, U=0) ──────
// xtn truncates each wide source lane to its low nes bytes. Sources
// are read in full (w wide lanes); results are w narrow lanes written
// to the Q-selected half of the destination: Q=0 low half + zero
// upper, Q=1 high half + preserve lower (verified against qemu with
// tests/guests/tdifftest.s). Other opc5 values of this variant
// (sqxtn/sqxtun/fcvtl/scvtf/...) stop as unknown for now.

@ ex_2misc_hi inout Machine m i word → v {
    : i imm ( a64_imm_extract IMMF_V3K8 word )
    : i q >> imm 8
    : i u & >> imm 7 1
    : i size & >> imm 5 3
    : i opc5 | << & >> imm 1 15 1 1
    // xtn is here; the rest is told apart elsewhere
    ? | | == size 3 != opc5 5 != u 0 { ( ex_vector m word ) ^ v } {}
    : i nes << 1 size
    : i wes * 2 nes
    : i w / 8 nes
    : i mask - << 1 * nes 8 1
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    // snapshot the source before writing (rd may alias rn)
    : ( Vec i ) sn ( vec_new [i] )
    : ~ i i 0
    ~ < i w {
        ( vec_push [i] sn ( fp_get_lane . m cpu rn i wes ) )
        = i + i 1
    }
    : ~ i k 0
    ~ < k w {
        : i lane ? == q 1 + w k k
        ( fp_set_lane . m cpu rd lane nes & ( vec_at [i] sn k ) mask )
        = k + k 1
    }
    ? == q 0 {
        ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 )
    } {}
}

// ── ASIMD three-different (op 361): saddl/uaddl/ssubl/usubl ───────
// (op4 0/2), saddw/uaddw/ssubw/usubw (op4 1/3), addhn/raddhn (op4 4),
// subhn/rsubhn (op4 6). size = log2 narrow element bytes (size=3 is
// reserved and stops); U selects unsigned (long/wide ops) or rounding
// (narrow ops). Semantics verified byte-exact against qemu-aarch64
// (tests/guests/tdifftest.s), with n = 16/nes narrow lanes per
// register and w = n/2 = 8/nes wide lanes per register:
//   op4 0/2 (long): read the Q-selected half of both narrow sources
//     (lanes 0..w-1 when Q=0, w..n-1 when Q=1), extend (sign when
//     U=0, zero when U=1) and add/subtract; write all w wide lanes
//     (the whole destination).
//   op4 1/3 (wide): read vn in full (w wide lanes) and the Q-selected
//     half of narrow vm; add/subtract; write all w wide lanes.
//   op4 4/6 (narrow): read both sources in full (w wide lanes);
//     addhn: r = high nes bytes of (vn+vm), raddhn adds 1<<(nes*8-1)
//     before the shift; subhn/rsubhn subtract. Write the Q-selected
//     half of the destination in narrow lanes: Q=0 lanes 0..w-1 and
//     zero the upper half, Q=1 lanes w..n-1 and preserve the lower.
// All sources are snapshotted before any destination write (vd may
// alias vn/vm).

@ ext_lane i v i nes i u → i {
    : i nbits * nes 8
    ? == u 1 { ^ & v ( bitmask nbits ) }
    ^ >> << v - 64 nbits - 64 nbits
}

@ ex_3diff inout Machine m i word → v {
    : i imm ( a64_imm_extract IMMF_V3K8 word )
    : i q >> imm 8
    : i u & >> imm 7 1
    : i size & >> imm 5 3
    : i op4 & >> imm 1 15
    ? == size 3 { ( stop_unknown m word ) ^ v } {}
    : i nes << 1 size
    : i wes * 2 nes
    : i n / 16 nes
    : i w / n 2
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    // snapshot narrow and wide lanes of both sources
    : ( Vec i ) snn ( vec_new [i] )
    : ( Vec i ) smn ( vec_new [i] )
    : ( Vec i ) snw ( vec_new [i] )
    : ( Vec i ) smw ( vec_new [i] )
    : ~ i i 0
    ~ < i n {
        ( vec_push [i] snn ( fp_get_lane . m cpu rn i nes ) )
        ( vec_push [i] smn ( fp_get_lane . m cpu rm i nes ) )
        = i + i 1
    }
    : ~ i i 0
    ~ < i w {
        ( vec_push [i] snw ( fp_get_lane . m cpu rn i wes ) )
        ( vec_push [i] smw ( fp_get_lane . m cpu rm i wes ) )
        = i + i 1
    }
    : ( Vec i ) dst ( vec_new [i] )
    : ~ i mode 0
    : ~ i k 0
    ?? op4 {
        0 → {
            ~ < k w {
                : i idx ? == q 1 + w k k
                ( vec_push [i] dst + ( ext_lane ( vec_at [i] snn idx ) nes u ) ( ext_lane ( vec_at [i] smn idx ) nes u ) )
                = k + k 1
            }
        }
        2 → {
            ~ < k w {
                : i idx ? == q 1 + w k k
                ( vec_push [i] dst - ( ext_lane ( vec_at [i] snn idx ) nes u ) ( ext_lane ( vec_at [i] smn idx ) nes u ) )
                = k + k 1
            }
        }
        1 → {
            ~ < k w {
                : i idx ? == q 1 + w k k
                ( vec_push [i] dst + ( vec_at [i] snw k ) ( ext_lane ( vec_at [i] smn idx ) nes u ) )
                = k + k 1
            }
        }
        3 → {
            ~ < k w {
                : i idx ? == q 1 + w k k
                ( vec_push [i] dst - ( vec_at [i] snw k ) ( ext_lane ( vec_at [i] smn idx ) nes u ) )
                = k + k 1
            }
        }
        4 → {
            = mode 1
            : i round << 1 - * nes 8 1
            ~ < k w {
                : ~ i s + ( vec_at [i] snw k ) ( vec_at [i] smw k )
                ? == u 1 { = s + s round } {}
                ( vec_push [i] dst & >> s * nes 8 - << 1 * nes 8 1 )
                = k + k 1
            }
        }
        6 → {
            = mode 1
            : i round << 1 - * nes 8 1
            ~ < k w {
                : ~ i s - ( vec_at [i] snw k ) ( vec_at [i] smw k )
                ? == u 1 { = s + s round } {}
                ( vec_push [i] dst & >> s * nes 8 - << 1 * nes 8 1 )
                = k + k 1
            }
        }
        8 → {
            // smlal (u=0) / umlal (u=1): wide dest lane += narrow
            // product. Snapshot rd's wide lanes first — rd may alias
            // rn/rm, and all reads happen before the write loop below.
            : ( Vec i ) srd ( vec_new [i] )
            : ~ i j 0
            ~ < j w {
                ( vec_push [i] srd ( fp_get_lane . m cpu rd j wes ) )
                = j + j 1
            }
            ~ < k w {
                : i idx ? == q 1 + w k k
                : i p * ( ext_lane ( vec_at [i] snn idx ) nes u ) ( ext_lane ( vec_at [i] smn idx ) nes u )
                ( vec_push [i] dst + ( vec_at [i] srd k ) p )
                = k + k 1
            }
        }
        12 → {
            // smull (u=0) / umull (u=1): wide dest lane = narrow
            // product (libcrypto's umull v.4s,
            // v.4h, v.4h = 0x2e7ec37a). The product wraps mod 2^64 in
            // NURL i arithmetic, which preserves exactly the low
            // wes*8 bits fp_set_lane writes.
            ~ < k w {
                : i idx ? == q 1 + w k k
                ( vec_push [i] dst * ( ext_lane ( vec_at [i] snn idx ) nes u ) ( ext_lane ( vec_at [i] smn idx ) nes u ) )
                = k + k 1
            }
        }
        _ → { ( ex_vector m word ) ^ v }
    }
    ? == mode 0 {
        // long/wide ops: write all w wide lanes (the whole register)
        : ~ i k 0
        ~ < k w {
            ( fp_set_lane . m cpu rd k wes ( vec_at [i] dst k ) )
            = k + k 1
        }
    } {
        // narrow ops: write the Q-selected half in narrow lanes
        : ~ i k 0
        ~ < k w {
            : i lane ? == q 1 + w k k
            ( fp_set_lane . m cpu rd lane nes ( vec_at [i] dst k ) )
            = k + k 1
        }
        ? == q 0 {
            ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 )
        } {}
    }
}

// ── ASIMD copy class (ops 362..365): dup.el / ins.el / smov / umov ──
// V3CP imm: bit 5 = Q (b30), bits 4:0 = the imm5 field (b20:16); U
// (b29) is fixed 0 in the table rows (U=1 variants such as
// ins-from-vector are separate allocations and do not decode here).
// imm5 encodes the element size as the position of its lowest set
// bit and the element index in the bits above it:
// imm5 = (index << (size+1)) | (1 << size). imm5 = 0 or an index
// >= 16/esize is unallocated and stops the machine. Semantics
// verified byte-exact against qemu-aarch64 (tests/guests/tdifftest.s):
//   dup.el: replicate source lane `index` of vn across the
//     destination lanes; Q=1 writes all 16/esize lanes, Q=0 writes
//     the low 8/esize lanes and ZEROES the upper half. The source
//     lane is read from the full 128-bit register regardless of Q
//     (qemu executes Q=0 with index >= 8/esize; we match qemu).
//   ins.el: destination lane `index` = low esize bytes of GP
//     register rn, all other lanes preserved. Q=0 is UNALLOCATED
//     (qemu SIGILL, llvm-objdump <unknown>) and stops the machine.
//   smov/umov: GP destination rd = sign/zero-extended lane `index`
//     of vector rn; Q=1 writes Xd (64-bit), Q=0 writes Wd (32-bit,
//     zeroing the upper half). The source index reads the full
//     register regardless of Q (qemu-verified).

@ ex_copy inout Machine m i word i op → v {
    : i imm ( a64_imm_extract IMMF_V3CP word )
    : i q & >> imm 5 1
    : i imm5 & imm 31
    ? == & imm5 15 0 { ( stop_unknown m word ) ^ v } {}
    // size = position of the lowest set bit of imm5
    : ~ i size 0
    ~ == & >> imm5 size 1 0 { = size + size 1 }
    : i esize << 1 size
    : i index >> imm5 + size 1
    : i lanes >> 16 size
    ? >= index lanes { ( stop_unknown m word ) ^ v } {}
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    ?? op {
        OP_DUP_EL → {
            // read the source lane before any write (rd may alias rn)
            : i src ( fp_get_lane . m cpu rn index esize )
            : i dl ? == q 1 lanes >> 8 size
            : ~ i k 0
            ~ < k dl {
                ( fp_set_lane . m cpu rd k esize src )
                = k + k 1
            }
            ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
        }
        OP_INS_EL → {
            ? == q 0 { ( stop_unknown m word ) ^ v } {}
            : i nbits * esize 8
            : i val & ( cpu_rz . m cpu rn ) ( bitmask nbits )
            ( fp_set_lane . m cpu rd index esize val )
        }
        OP_SMOV → {
            : i val ( ext_lane ( fp_get_lane . m cpu rn index esize ) esize 0 )
            ? == q 1 { ( cpu_wz . m cpu rd val ) } { ( cpu_wz_w . m cpu rd val ) }
        }
        OP_UMOV → {
            : i val ( fp_get_lane . m cpu rn index esize )
            ? == q 1 { ( cpu_wz . m cpu rd val ) } { ( cpu_wz_w . m cpu rd val ) }
        }
        _ → { ( stop_unknown m word ) }
    }
}

// ── ASIMD ins element from vector element (op 432, ins.elv) ──────
// libcrypto's 0x6e03063f = mov
// v31.b[1], v17.b[0]. The U=1 copy-class allocation; Q is fixed 1 in
// the encoding (a Q=0 word SIGILLs under qemu — probed with .inst).
// V3IV imm packs imm5 << 5 | src: imm5 (word b20:16) encodes the
// destination size+index as (index << (size+1)) | (1 << size) — the
// lowest set bit position is the element size log2, the bits above
// are the lane index — and src (word b15:11) is the source lane
// index shifted left by size (src = index2 << size, verified
// bit-for-bit over 15 clang+llvm-objdump probe words). Semantics:
// destination lane index1 = source lane index2 of Rn at the same
// element size; every other destination lane is preserved. The
// source lane is read before the write (Rd may alias Rn). imm5 = 0,
// an index >= 16/esize, or a source index >= 16/esize is
// unallocated and stops the machine. Semantics guest
// tests/guests/insv.s, byte-exact against qemu-aarch64.
@ ex_insv inout Machine m i word → v {
    : i imm ( a64_imm_extract IMMF_V3IV word )
    : i imm5 & >> imm 5 31
    : i srcf & imm 31
    ? == & imm5 15 0 { ( stop_unknown m word ) ^ v } {}
    // size = position of the lowest set bit of imm5
    : ~ i size 0
    ~ == & >> imm5 size 1 0 { = size + size 1 }
    : i esize << 1 size
    : i index >> imm5 + size 1
    : i lanes >> 16 size
    ? >= index lanes { ( stop_unknown m word ) ^ v } {}
    : i srcidx >> srcf size
    ? >= srcidx lanes { ( stop_unknown m word ) ^ v } {}
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i val ( fp_get_lane . m cpu rn srcidx esize )
    ( fp_set_lane . m cpu rd index esize val )
}

// ── ASIMD across-lanes (op 366): addv / saddlv / uaddlv / smaxv /
// sminv / umaxv / uminv ─────────────────────────────────────────────
// V3AL imm: bit 9 = Q (b30), bit 8 = U (b29), bits 7:6 = size
// (b23:22), bit 5 = ophi (b16), bits 4:1 = op4 (b15:12). lanes =
// (Q ? 16 : 8) >> size. Verified opcode combos (qemu-aarch64,
// tests/guests/tdifftest.s):
//   addv:    ophi=1 op4=11 U=0 — wrapping sum of the lanes in
//            element size; result in the low element, rest of vd
//            ZEROED. size 0..2 (the d form is not encodable).
//   saddlv:  ophi=0 op4=3 U=0 — sum of sign-extended lanes into a
//            double-width accumulator; uaddlv (U=1) zero-extends.
//            Result in the low double-width element, rest ZEROED.
//            size 0..2 (size 3 would need a 16-byte element).
//   max/min: op4=10 — ophi=0 max, ophi=1 min; U=0 signed, U=1
//            unsigned (smaxv/sminv/umaxv/uminv). Result in the low
//            element, rest ZEROED. size 0..2.
//   Anything else (fmaxv/fminv have op4=15) stops the machine.
// Source lanes are snapshotted before writing rd (rd may alias rn).

@ ex_across inout Machine m i word → v {
    : i imm ( a64_imm_extract IMMF_V3AL word )
    : i q & >> imm 9 1
    : i u & >> imm 8 1
    : i size & >> imm 6 3
    : i ophi & >> imm 5 1
    : i op4 & >> imm 1 15
    ? == size 3 { ( stop_unknown m word ) ^ v } {}
    : i esize << 1 size
    : i lanes >> ? == q 1 16 8 size
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : ( Vec i ) sn ( vec_new [i] )
    : ~ i i 0
    ~ < i lanes {
        ( vec_push [i] sn ( fp_get_lane . m cpu rn i esize ) )
        = i + i 1
    }
    ?? op4 {
        11 → {
            ? | != ophi 1 != u 0 { ( stop_unknown m word ) ^ v } {}
            // addv: wrapping sum in element size
            : ~ i s 0
            : ~ i k 0
            ~ < k lanes { = s + s ( vec_at [i] sn k ) = k + k 1 }
            : i nbits * esize 8
            ( fp_set128 . m cpu rd & s ( bitmask nbits ) 0 )
        }
        3 → {
            ? != ophi 0 { ( stop_unknown m word ) ^ v } {}
            // saddlv/uaddlv: widening sum
            : ~ i s 0
            : ~ i k 0
            ~ < k lanes { = s + s ( ext_lane ( vec_at [i] sn k ) esize u ) = k + k 1 }
            : i nbits * * 2 esize 8
            ( fp_set128 . m cpu rd & s ( bitmask nbits ) 0 )
        }
        10 → {
            // max/min: ophi=0 max, ophi=1 min; U selects unsigned
            : ~ i r ( vec_at [i] sn 0 )
            : ~ i k 1
            ~ < k lanes {
                : i v ( vec_at [i] sn k )
                : i sv ( ext_lane v esize u )
                : i sr ( ext_lane r esize u )
                ? | & == ophi 0 > sv sr & == ophi 1 < sv sr { = r v } {}
                = k + k 1
            }
            : i nbits * esize 8
            ( fp_set128 . m cpu rd & r ( bitmask nbits ) 0 )
        }
        _ → { ( known_or_stop m word ( fp_reduce . m cpu word ) ) ^ v }
    }
}

// ── ASIMD table lookup (op 367): tbl / tbx ─────────────────────────
// V3TB imm: bit 3 = Q (b30), bits 2:1 = len-1 (b14:13), bit 0 = tbx
// (b12). The table is the len consecutive vector registers starting
// at rn (each 16 bytes, concatenated); rm holds one byte index per
// destination byte. Per destination byte k (0..7 when Q=0, 0..15
// when Q=1): idx = byte k of rm; if idx < 16*len the result byte is
// table byte idx, otherwise tbl writes 0 and tbx preserves the
// destination byte. When Q=0 the upper half of vd is ZEROED for
// both tbl and tbx (qemu-verified). All index and table bytes are
// snapshotted before any destination write (vd may alias rn/rm).
// Semantics verified byte-exact against qemu-aarch64
// (tests/guests/tdifftest.s).

@ ex_tbl inout Machine m i word → v {
    : i imm ( a64_imm_extract IMMF_V3TB word )
    : i q & >> imm 3 1
    : i len + & >> imm 1 3 1
    : i tbx & imm 1
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i n ? == q 1 16 8
    : ( Vec i ) idx ( vec_new [i] )
    : ~ i i 0
    ~ < i n {
        ( vec_push [i] idx ( fp_get_byte . m cpu rm i ) )
        = i + i 1
    }
    : ( Vec i ) tab ( vec_new [i] )
    : ~ i t 0
    : ~ i reg rn
    : ~ i bo 0
    ~ < t * len 16 {
        ( vec_push [i] tab ( fp_get_byte . m cpu reg bo ) )
        = bo + bo 1
        ? == bo 16 { = bo 0 = reg & + reg 1 31 } {}
        = t + t 1
    }
    : ~ i k 0
    ~ < k n {
        : i ix ( vec_at [i] idx k )
        ? < ix * len 16 {
            ( fp_set_byte . m cpu rd k ( vec_at [i] tab ix ) )
        } {
            ? == tbx 0 { ( fp_set_byte . m cpu rd k 0 ) } {}
        }
        = k + k 1
    }
    ? == q 0 { ( fp_set128 . m cpu rd ( fp_lo . m cpu rd ) 0 ) } {}
}

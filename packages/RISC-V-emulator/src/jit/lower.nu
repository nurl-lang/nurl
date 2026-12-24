// src/jit/lower.nu — one guest instruction to host code: integers.
//
// Every function here lowers the instruction G_INS and leaves the table
// saying where its result is. What costs nothing is done without code: a
// constant is remembered, a word's sign extension waits until somebody
// wants the upper half.

$ `edges.nu`

: i X_LEAVE 0  // save everything and return to the runtime
: i X_DISPATCH 1  // on to the guest address in rax

@ em_begin_ins Em e i k → v {
    ( em_gw_set e G_INS k )
    ( em_gw_set e G_ENTRY 0 )
    ( em_gw_set e G_PIN 0 )
    ( em_gw_set e G_PIN_X 0 )
}

// ── small choices ───────────────────────────────────────────────

// Is v's value a sign-extended word?
@ em_word_like Em e i v → b {
    ? ( em_is_const e v ) { : i k ( em_const_of e v ) ^ == k ( sx32 k ) } {}
    ^ ( fa_has . e facts FA_WORD v )
}

@ em_alu_of i p → i {
    ? == p P_ADD { ^ ALU_ADD } {}
    ? == p P_SUB { ^ ALU_SUB } {}
    ? == p P_AND { ^ ALU_AND } {}
    ? == p P_OR { ^ ALU_OR } {}
    ? == p P_XOR { ^ ALU_XOR } {}
    ^ -1
}

@ em_shift_of i p → i {
    ? == p P_SLL { ^ SH_SHL } {}
    ? == p P_SRL { ^ SH_SHR } {}
    ? == p P_SRA { ^ SH_SAR } {}
    ^ -1
}

// what the interpreter would compute, for two constants
@ em_fold i p b word i x i y → i {
    : i s & y ? word 31 63
    ? word {
        ? == p P_ADD { ^ ( sx32 + x y ) } {}
        ? == p P_SUB { ^ ( sx32 - x y ) } {}
        ? == p P_SLL { ^ ( sx32 << x s ) } {}
        ? == p P_SRL { ^ ( sx32 >> ( zx32 x ) s ) } {}
        ^ >> ( sx32 x ) s
    } {}
    ? == p P_ADD { ^ + x y } {}
    ? == p P_SUB { ^ - x y } {}
    ? == p P_AND { ^ & x y } {}
    ? == p P_OR { ^ | x y } {}
    ? == p P_XOR { ^ ^^ x y } {}
    ? == p P_SLL { ^ << x s } {}
    ? == p P_SRL { ^ # i >> # u64 x s } {}
    ? == p P_SRA { ^ >> x s } {}
    ? == p P_SLT { ^ # i < x y } {}
    ^ # i < # u64 x # u64 y
}

// ── arithmetic with a constant ──────────────────────────────────

@ em_lower_alui Em e i rd i rs i p i k b word → v {
    ? ( em_is_const e rs ) { ( em_wrote_const e rd ( em_fold p word ( em_const_of e rs ) k ) ) ^ v } {}
    : i w ? word 0 1
    ? | == p P_SLT == p P_SLTU { ( __set_ri e rd rs p k ) ^ v } {}
    : i sh ( em_shift_of p )
    ? >= sh 0 { ( __shift_ri e rd rs sh & k ? word 31 63 word ) ^ v } {}
    ? == p P_ADD {
        ? & == k 0 ! word { ( __copy e rd rs ) ^ v } {}
        ? & == k 0 word {
            // sext.w: the sign is taken when it is wanted
            ? ( em_word_like e rs ) { ( __copy e rd rs ) ^ v } {}
            : i a ( em_use32 e rs )
            : i d ( em_dest e rd )
            ( x64_mov32 . e o d a )
            ( em_wrote e rd d F_SX )
            ^ v
        } {}
        ? ( em_stays_home e rs ) {
            : i d ( em_from_home e rd rs w )
            ( x64_alu_ri . e o w ALU_ADD d k ) ( em_flags_tell e d ) ( em_carry_tells e w ALU_ADD )
            ( em_wrote e rd d ? word F_SX 0 )
            ^ v
        } {}
        : i a ? word ( em_use32 e rs ) ( em_use64 e rs )
        : i d ( em_dest e rd )
        ? == a d { ( x64_alu_ri . e o w ALU_ADD d k ) ( em_flags_tell e d ) ( em_carry_tells e w ALU_ADD ) } { ( x64_lea . e o w d a -1 0 k ) }
        ( em_wrote e rd d ? word F_SX 0 )
        ^ v
    } {}
    // and, or, xor
    ? & == p P_XOR == k -1 {
        : i d ( em_copy_to_dest e rd rs 1 )
        ( x64_grp3 . e o 1 2 d )
        ( em_wrote e rd d 0 )
        ^ v
    } {}
    ? & == p P_AND >= k 0 {
        // the upper half goes, so only the lower is needed
        : i d ( em_copy_to_dest e rd rs 0 )
        ? == k 255 { ( x64_movzx8 . e o d d ) } { ( x64_alu_ri . e o 0 ALU_AND d k ) ( em_flags_tell e d ) }
        ( em_wrote e rd d 0 )
        ^ v
    } {}
    : i d ( em_copy_to_dest e rd rs 1 )
    ( x64_alu_ri . e o 1 ( em_alu_of p ) d k ) ( em_flags_tell e d )
    ( em_wrote e rd d 0 )
}

// rd's new register with rs's value from its home in it; w 0 for the low
// half alone.
@ em_from_home Em e i rd i rs i w → i {
    : i d ( em_dest e rd )
    ( x64_ld . e o w d RBP ( em_home rs ) )
    ^ d
}

// the same wherever rs is
@ em_copy_to_dest Em e i rd i rs i w → i {
    ? ( em_stays_home e rs ) { ^ ( em_from_home e rd rs w ) } {}
    : i a ? == w 1 ( em_use64 e rs ) ( em_use32 e rs )
    : i d ( em_dest e rd )
    ( x64_mov . e o w d a )
    ^ d
}

// rd ← rs
@ __copy Em e i rd i rs → v {
    ? == rd rs { ^ v } {}
    ? ( em_is_const e rs ) { ( em_wrote_const e rd ( em_const_of e rs ) ) ^ v } {}
    ? ( em_stays_home e rs ) { ( em_wrote e rd ( em_from_home e rd rs 1 ) 0 ) ^ v } {}
    : i a ( em_use32 e rs )
    : i sx & ( em_fl e rs ) F_SX
    : i d ( em_dest e rd )
    ( x64_mov . e o ? != sx 0 0 1 d a )
    ( em_wrote e rd d sx )
}

@ __shift_ri Em e i rd i rs i sh i n b word → v {
    : i w ? word 0 1
    // a word shifted right by anything has no sign left
    : i pend ? & word ! & == sh SH_SHR > n 0 F_SX 0
    ? ( em_stays_home e rs ) {
        : i d ( em_from_home e rd rs w )
        ? != n 0 { ( x64_shift_ri . e o w sh d n ) ( em_flags_tell e d ) } {}
        ( em_wrote e rd d pend )
        ^ v
    } {}
    : i a ? | word & == sh SH_SHL >= n 32 ( em_use32 e rs ) ( em_use64 e rs )
    : i d ( em_dest e rd )
    ? & & == sh SH_SHL ! word & >= n 1 <= n 3 {
        ? & != a d == n 1 { ( x64_lea . e o 1 d a a 0 0 ) } {
            ? != a d { ( x64_lea . e o 1 d -1 a n 0 ) } { ( x64_shift_ri . e o 1 sh d n ) }
        }
        ( em_wrote e rd d 0 )
        ^ v
    } {}
    ? & != a d == n 0 { ( x64_mov . e o w d a ) } {
        ? != a d { ( x64_mov . e o w d a ) } {}
        ? != n 0 { ( x64_shift_ri . e o w sh d n ) ( em_flags_tell e d ) } {}
    }
    ( em_wrote e rd d pend )
}

// slt and sltu with a constant; seqz is sltiu 1
@ __set_ri Em e i rd i rs i p i k → v {
    ? & == p P_SLTU == k 0 { ( em_wrote_const e rd 0 ) ^ v } {}
    : b word ( em_word_like e rs )
    : i a ? word ( em_use32 e rs ) ( em_use64 e rs )
    : i w ? word 0 1
    ? & == p P_SLTU == k 1 {
        ( x64_test_rr . e o w a a )
        ( em_set_flag e rd CC_E )
        ^ v
    } {}
    ( x64_alu_ri . e o w ALU_CMP a k )
    ( em_set_flag e rd ? == p P_SLT CC_L CC_B )
}

// rd ← 1 when the condition holds, else 0
@ em_set_flag Em e i rd i cc → v {
    ( x64_setcc . e o cc RAX )
    ( em_set_from_rax e rd )
}

// rd ← al, 0 or 1
@ em_set_from_rax Em e i rd → v {
    : i d ( em_dest e rd )
    ( x64_movzx8 . e o d RAX )
    ( em_wrote e rd d 0 )
}

// ── arithmetic on two registers ─────────────────────────────────

@ em_lower_alu Em e i rd i rs1 i rs2 i p b word → v {
    ? & ( em_is_const e rs1 ) ( em_is_const e rs2 ) {
        ( em_wrote_const e rd ( em_fold p word ( em_const_of e rs1 ) ( em_const_of e rs2 ) ) )
        ^ v
    } {}
    ? ( em_is_const e rs2 ) {
        : i k ( em_const_of e rs2 )
        : b sub == p P_SUB
        : i kk ? sub - 0 k k
        ? | ( x64_fits32 kk ) >= ( em_shift_of p ) 0 {
            ( em_lower_alui e rd rs1 ? sub P_ADD p kk word )
            ^ v
        } {}
    } {}
    ? & ( em_is_const e rs1 ) | | | == p P_ADD == p P_AND == p P_OR == p P_XOR {
        ? ( x64_fits32 ( em_const_of e rs1 ) ) { ( em_lower_alui e rd rs2 p ( em_const_of e rs1 ) word ) ^ v } {}
    } {}
    ? | == p P_SLT == p P_SLTU { ( __set_rr e rd rs1 rs2 p ) ^ v } {}
    : i w ? word 0 1
    : i sh ( em_shift_of p )
    ? >= sh 0 {
        : i a ? word ( em_use32 e rs1 ) ( em_use64 e rs1 )
        : i c ( em_use32 e rs2 )
        : i d ( em_dest e rd )
        ( x64_shx . e o w sh d a c )
        ( em_wrote e rd d ? word F_SX 0 )
        ^ v
    } {}
    ? ( __alu_from_home e rd rs1 rs2 p w ) { ^ v } {}
    : i a ? word ( em_use32 e rs1 ) ( em_use64 e rs1 )
    : i c ? word ( em_use32 e rs2 ) ( em_use64 e rs2 )
    : i d ( em_dest e rd )
    ? == p P_SUB {
        ? == a d { ( x64_alu_rr . e o w ALU_SUB d c ) ( em_flags_tell e d ) } {
            ? == c d {
                ( x64_grp3 . e o w 3 d )
                ( x64_alu_rr . e o w ALU_ADD d a ) ( em_flags_tell e d )
            } { ( x64_mov . e o w d a ) ( x64_alu_rr . e o w ALU_SUB d c ) ( em_flags_tell e d ) }
        }
    } {
        : i op ( em_alu_of p )
        ? == a d { ( x64_alu_rr . e o w op d c ) ( em_flags_tell e d ) ( em_carry_tells e w op ) } {
            ? == c d { ( x64_alu_rr . e o w op d a ) ( em_flags_tell e d ) ( em_carry_tells e w op ) } {
                ? == op ALU_ADD { ( x64_lea . e o w d a c 0 0 ) } {
                    ( x64_mov . e o w d a )
                    ( x64_alu_rr . e o w op d c ) ( em_flags_tell e d )
                }
            }
        }
    }
    ( em_wrote e rd d ? word F_SX 0 )
}

// The forms with one operand at home: the second as a memory operand, the
// first loaded where the result goes. F when neither is better left there.
@ __alu_from_home Em e i rd i rs1 i rs2 i p i w → b {
    : b h1 ( em_stays_home e rs1 )
    : b h2 ( em_stays_home e rs2 )
    ? ! | h1 h2 { ^ F } {}
    : i op ( em_alu_of p )
    : i f ? == w 0 F_SX 0
    ? h2 {
        ? & h1 != op ALU_SUB {
            : i d ( em_from_home e rd rs1 w )
            ( x64_alu_rm . e o w op d RBP ( em_home rs2 ) ) ( em_carry_tells e w op )
            ( em_wrote e rd d f )
            ^ T
        } {}
        : i d ( em_copy_to_dest e rd rs1 w )
        ( x64_alu_rm . e o w op d RBP ( em_home rs2 ) ) ( em_carry_tells e w op )
        ( em_wrote e rd d f )
        ^ T
    } {}
    ? != op ALU_SUB {
        // the other way round
        : i d ( em_copy_to_dest e rd rs2 w )
        ( x64_alu_rm . e o w op d RBP ( em_home rs1 ) ) ( em_carry_tells e w op )
        ( em_wrote e rd d f )
        ^ T
    } {}
    : i c ? == w 0 ( em_use32 e rs2 ) ( em_use64 e rs2 )
    : i d ( em_dest e rd )
    ? == c d {
        ( x64_grp3 . e o w 3 d )
        ( x64_alu_rm . e o w ALU_ADD d RBP ( em_home rs1 ) )
    } {
        ( x64_ld . e o w d RBP ( em_home rs1 ) )
        ( x64_alu_rr . e o w ALU_SUB d c ) ( em_flags_tell e d )
    }
    ( em_wrote e rd d f )
    ^ T
}

@ __set_rr Em e i rd i rs1 i rs2 i p → v {
    ? == rs1 0 {
        // snez, or 0 < rs2
        : b word ( em_word_like e rs2 )
        : i a ? word ( em_use32 e rs2 ) ( em_use64 e rs2 )
        ( x64_test_rr . e o ? word 0 1 a a )
        ( em_set_flag e rd ? == p P_SLT CC_G CC_NE )
        ^ v
    } {}
    : i cc ( em_compare e rs1 rs2 ? == p P_SLT CC_L CC_B )
    ( em_set_flag e rd cc )
}

// Compare two registers for the condition cc; returns the condition to test
// (the operands may have been taken the other way round).
@ em_compare Em e i rs1 i rs2 i cc → i {
    : b word & ( em_word_like e rs1 ) ( em_word_like e rs2 )
    : i w ? word 0 1
    ? ( em_is_const e rs2 ) {
        : i k ( em_const_of e rs2 )
        ? & ( x64_fits32 k ) ( em_stays_home e rs1 ) {
            ( x64_alu_mi . e o w ALU_CMP RBP ( em_home rs1 ) k )
            ^ cc
        } {}
        ? ( x64_fits32 k ) {
            : i a ? word ( em_use32 e rs1 ) ( em_use64 e rs1 )
            : b known & == ( em_gw e G_FLAGS_AT ) ( em_here e ) == ( em_gw e G_FLAGS_OF ) a
            ? & & == k 0 known | == cc CC_E == cc CC_NE { ^ cc } {}
            ? & == k 0 | | | == cc CC_E == cc CC_NE == cc CC_L == cc CC_GE {
                ( x64_test_rr . e o w a a )
                ^ ? == cc CC_L CC_S ? == cc CC_GE CC_NS cc
            } {}
            ( x64_alu_ri . e o w ALU_CMP a k )
            ^ cc
        } {}
    } {}
    ? ( em_is_const e rs1 ) {
        : i k ( em_const_of e rs1 )
        ? & ( x64_fits32 k ) ( em_stays_home e rs2 ) {
            ( x64_alu_mi . e o w ALU_CMP RBP ( em_home rs2 ) k )
            ^ ( em_swapped cc )
        } {}
        ? ( x64_fits32 k ) {
            : i a ? word ( em_use32 e rs2 ) ( em_use64 e rs2 )
            ( x64_alu_ri . e o w ALU_CMP a k )
            ^ ( em_swapped cc )
        } {}
    } {}
    ? ( em_stays_home e rs2 ) {
        : i a ? word ( em_use32 e rs1 ) ( em_use64 e rs1 )
        ( x64_alu_rm . e o w ALU_CMP a RBP ( em_home rs2 ) )
        ^ cc
    } {}
    ? ( em_stays_home e rs1 ) {
        : i c ? word ( em_use32 e rs2 ) ( em_use64 e rs2 )
        ( x64_alu_rm . e o w ALU_CMP c RBP ( em_home rs1 ) )
        ^ ( em_swapped cc )
    } {}
    : i a ? word ( em_use32 e rs1 ) ( em_use64 e rs1 )
    : i c ? word ( em_use32 e rs2 ) ( em_use64 e rs2 )
    ( x64_alu_rr . e o w ALU_CMP a c )
    ^ cc
}

// the condition that says of (y, x) what cc says of (x, y)
@ em_swapped i cc → i {
    ^ ?? cc { 2 → CC_A 3 → CC_BE 12 → CC_G 13 → CC_LE _ → cc }
}

// ── multiply, divide ────────────────────────────────────────────

@ em_lower_mul Em e i rd i rs1 i rs2 i p b word → v {
    ? | == rs1 0 == rs2 0 { ( em_wrote_const e rd 0 ) ^ v } {}
    ? | word == p P_LO {
        : i w ? word 0 1
        ? & ( em_stays_home e rs2 ) ! ( em_is_const e rs1 ) {
            : i d ( em_copy_to_dest e rd rs1 w )
            ( x64_imul_rm . e o w d RBP ( em_home rs2 ) )
            ( em_wrote e rd d ? word F_SX 0 )
            ^ v
        } {}
        ? & ( em_stays_home e rs1 ) ! ( em_is_const e rs2 ) {
            : i d ( em_copy_to_dest e rd rs2 w )
            ( x64_imul_rm . e o w d RBP ( em_home rs1 ) )
            ( em_wrote e rd d ? word F_SX 0 )
            ^ v
        } {}
        ? & ( em_is_const e rs2 ) ( x64_fits32 ( em_const_of e rs2 ) ) {
            : i a ? word ( em_use32 e rs1 ) ( em_use64 e rs1 )
            : i d ( em_dest e rd )
            ( x64_imul_rri . e o w d a ( em_const_of e rs2 ) )
            ( em_wrote e rd d ? word F_SX 0 )
            ^ v
        } {}
        : i a ? word ( em_use32 e rs1 ) ( em_use64 e rs1 )
        : i c ? word ( em_use32 e rs2 ) ( em_use64 e rs2 )
        : i d ( em_dest e rd )
        ? == a d { ( x64_imul_rr . e o w d c ) } {
            ? == c d { ( x64_imul_rr . e o w d a ) } {
                ( x64_mov . e o w d a )
                ( x64_imul_rr . e o w d c )
            }
        }
        ( em_wrote e rd d ? word F_SX 0 )
        ^ v
    } {}
    ( em_scratch_rcx e )
    : i a ( em_use64 e rs1 )
    : i c ( em_use64 e rs2 )
    : i d ( em_dest e rd )
    ? == p P_UU { ( __high_unsigned e d a c ) ( em_wrote e rd d 0 ) ^ v } {}
    // imul and mul leave the high half in rdx, which gets its value back
    ( x64_mov . e o 1 RCX RDX )
    ? == p P_SU {
        // signed times unsigned: the unsigned product less rs2 when rs1 is
        // negative
        ( x64_push . e o c )
        ( x64_push . e o a )
    } {}
    ( x64_mov . e o 1 RAX a )
    ( x64_grp3 . e o 1 ? == p P_SS 5 4 c )
    ( x64_mov . e o 1 RAX RDX )
    ( x64_mov . e o 1 RDX RCX )
    ? == p P_SU {
        ( x64_pop . e o RCX )
        ( x64_shift_ri . e o 1 SH_SAR RCX 63 )
        ( x64_alu_rm . e o 1 ALU_AND RCX RSP 0 )
        ( x64_alu_rr . e o 1 ALU_SUB RAX RCX )
        ( x64_pop . e o RCX )
    } {}
    ( x64_mov . e o 1 d RAX )
    ( em_wrote e rd d 0 )
}

// d ← the high half of a times c. mulx takes one factor from rdx and writes
// where it is told; when rdx holds neither it lends itself.
@ __high_unsigned Em e i d i a i c → v {
    ? | == a RDX == c RDX { ( x64_mulx . e o 1 d RAX ? == a RDX c a ) ^ v } {}
    ? == d RDX {
        ( x64_mov . e o 1 RDX a )
        ( x64_mulx . e o 1 RDX RAX c )
        ^ v
    } {}
    ( x64_mov . e o 1 RCX RDX )
    ( x64_mov . e o 1 RDX a )
    ( x64_mulx . e o 1 d RAX c )
    ( x64_mov . e o 1 RDX RCX )
}

// The quotient or the remainder, signed or not. Division by zero and by -1
// take ways of their own: the host's instruction would fault.
@ em_lower_div Em e i rd i rs1 i rs2 b signed b rem b word → v {
    ( em_scratch_rcx e )
    : i w ? word 0 1
    : i a ? word ( em_use32 e rs1 ) ( em_use64 e rs1 )
    : i c ? word ( em_use32 e rs2 ) ( em_use64 e rs2 )
    : i d ( em_dest e rd )
    ( x64_push . e o RDX )
    // rs2 x0 is already in rcx; the dividend may not be there then
    ( x64_mov . e o w RAX a )
    ( x64_mov . e o w RCX c )
    ( x64_test_rr . e o w RCX RCX )
    : i zero ( x64_jcc . e o CC_E )
    : ~ i minus -1
    ? signed {
        ( x64_alu_ri . e o w ALU_CMP RCX -1 )
        = minus ( x64_jcc . e o CC_E )
        ( x64_rex . e o w 0 0 0 0 ) ( x64_b . e o 153 )  // cdq, cqo
        ( x64_grp3 . e o w 7 RCX )
    } {
        ( x64_alu_rr . e o 0 ALU_XOR RDX RDX )
        ( x64_grp3 . e o w 6 RCX )
    }
    ? rem { ( x64_mov . e o w RAX RDX ) } {}
    : i done ( x64_jmp . e o )
    ( x64_patch32 . e o zero ( em_here e ) )
    // by zero: all ones, or the dividend, which rax still holds
    ? ! rem { ( x64_mov_ri . e o RAX -1 1 ) } {}
    ? signed {
        : i done2 ( x64_jmp . e o )
        ( x64_patch32 . e o minus ( em_here e ) )
        ? rem { ( x64_mov_ri . e o RAX 0 1 ) } { ( x64_grp3 . e o w 3 RAX ) }
        ( x64_patch32 . e o done2 ( em_here e ) )
    } {}
    ( x64_patch32 . e o done ( em_here e ) )
    ( x64_pop . e o RDX )
    ( x64_mov . e o 1 d RAX )
    ( em_wrote e rd d ? word F_SX 0 )
}

// ── memory ──────────────────────────────────────────────────────

// Form the host address of rs + imm: [r15 + G_MBASE + G_MDISP]. The host
// must not be reached however wild the guest's address is. A register known
// to be near the guest's memory keeps every such access inside the guard
// areas; any other is compared with the end of memory first, and when it
// lies outside, the interpreter does the instruction.
@ em_address Em e i rs i imm → v {
    ? ( em_is_const e rs ) {
        : i a + ( em_const_of e rs ) imm
        ? & >= a 0 < a 2147483640 { ( em_gw_set e G_MBASE -1 ) ( em_gw_set e G_MDISP a ) ^ v } {}
    } {}
    : b lent & ( em_stays_home e rs ) == ( em_gw e G_SPARE ) 0
    ? lent { ( em_scratch_rcx e ) ( x64_ld . e o 1 RCX RBP ( em_home rs ) ) } {}
    : i h ? lent RCX ( em_use64 e rs )
    ? ! ( fa_has . e facts FA_WIDE rs ) {
        ( em_cold_step e ( x64_jcc . e o ( em_outside e h ) ) )
    } {}
    ( em_gw_set e G_MBASE h )
    ( em_gw_set e G_MDISP imm )
}

// Hold the guest address in host register h against the ends of the guest's
// memory. The answer is the condition that is true when it lies outside.
@ em_outside Em e i h → i {
    ? ! . . e r halves {
        ( x64_alu_rm . e o 1 ALU_CMP h RBP * 8 H_TOP )
        ^ CC_AE
    } {}
    // nothing but its sign may lie above bit 37
    ( x64_mov . e o 1 RAX h )
    ( x64_shift_ri . e o 1 SH_SAR RAX 38 )
    ( x64_alu_ri . e o 1 ALU_ADD RAX 1 )
    ( x64_alu_ri . e o 1 ALU_CMP RAX 1 )
    ^ CC_A
}

// This instruction may fault at the code about to be written.
@ em_may_fault Em e → v {
    ( em_add_site e ( em_here e ) K_ACCESS ( em_cur_pc e ) ( em_gw e G_CREDIT ) ( em_gw e G_START ) ( vec_len [i] . e ev ) -1 )
}

// one instruction with the memory operand `address` made
@ em_mem Em e i pfx i w i esc i opc i reg i b8 → v {
    : i m ( em_gw e G_MBASE )
    ( x64_rm . e o pfx w esc opc reg R15 m 0 ( em_gw e G_MDISP ) b8 )
}

@ em_lower_load Em e i rd i rs i imm i n b signed → v {
    ( em_address e rs imm )
    // the return address goes where a region's edge wants it
    : i d ? & == rd 1 | == ( em_loc e 1 ) RCX == ( vec_at [i] . e own RCX ) -1 RCX ( em_dest e rd )
    ( em_may_fault e )
    ?? n {
        1 → { ? signed { ( em_mem e 0 1 1 190 d 0 ) } { ( em_mem e 0 0 1 182 d 0 ) } }
        2 → { ? signed { ( em_mem e 0 1 1 191 d 0 ) } { ( em_mem e 0 0 1 183 d 0 ) } }
        4 → { ? signed { ( em_mem e 0 1 0 99 d 0 ) } { ( em_mem e 0 0 0 139 d 0 ) } }
        _ → { ( em_mem e 0 1 0 139 d 0 ) }
    }
    ( em_wrote e rd d 0 )
}

@ em_lower_store Em e i rs i data i imm i n → v {
    ( em_address e rs imm )
    ? & ( em_is_const e data ) ( x64_fits32 ( em_const_of e data ) ) {
        : i k ( em_const_of e data )
        ( em_may_fault e )
        ?? n {
            1 → { ( em_mem e 0 0 0 198 0 0 ) ( x64_b . e o k ) }
            2 → { ( em_mem e 102 0 0 199 0 0 ) ( x64_b . e o k ) ( x64_b . e o >> k 8 ) }
            4 → { ( em_mem e 0 0 0 199 0 0 ) ( x64_d . e o k ) }
            _ → { ( em_mem e 0 1 0 199 0 0 ) ( x64_d . e o k ) }
        }
        ^ v
    } {}
    : b lent ( em_stays_home e data )
    ? lent { ( x64_ld . e o ? == n 8 1 0 RAX RBP ( em_home data ) ) } {}
    // A prologue stores the return address right out of rcx; and there a loop
    // may have left a word whose sign is still to be taken.
    ? == n 8 { ( em_clean_sx e data ) } {}
    : i a ? lent RAX ? ( em_passing e ( em_loc e data ) ) RCX ? == n 8 ( em_use64 e data ) ( em_use32 e data )
    ( em_may_fault e )
    ?? n {
        1 → { ( em_mem e 0 0 0 136 a 2 ) }
        2 → { ( em_mem e 102 0 0 137 a 0 ) }
        4 → { ( em_mem e 0 0 0 137 a 0 ) }
        _ → { ( em_mem e 0 1 0 137 a 0 ) }
    }
}

// ── cold ways ───────────────────────────────────────────────────

// The jump at `site` leaves for the runtime with everything as it is now.
@ em_cold_leave Em e i site i kind i pc i credit → v {
    ( vec_push [i] . e cold COLD_LEAVE )
    ( vec_push [i] . e cold site )
    ( vec_push [i] . e cold kind )
    ( vec_push [i] . e cold pc )
    ( vec_push [i] . e cold credit )
    ( vec_push [i] . e cold ( em_gw e G_START ) )
    ( vec_push [i] . e cold ( vec_len [i] . e ev ) )
}

// … and has the interpreter do the current instruction.
@ em_cold_step Em e i site → v { ( em_cold_leave e site K_STEP ( em_cur_pc e ) ( em_gw e G_CREDIT ) ) }

// ── one instruction ─────────────────────────────────────────────

// Lower instruction k, one that does not end its block, and carry what is
// known over it.
@ em_lower Em e i k → v {
    ( em_begin_ins e k )
    ( __lower e k )
    ( fa_step . e facts ( rg_ins . e r k ) )
}

@ __lower Em e i k → v {
    : Ins n ( rg_ins . e r k )
    : i op ( ins_op n )
    : i cl ( isa_class op )
    ? >= cl CL_FLOAD { ( em_lower_fp e n ) ^ v } {}
    : i rd ? == ( ins_rd n ) H_SINK 0 ( ins_rd n )
    : i a ( ins_rs1 n )
    : i c ( ins_rs2 n )
    : i p1 ( isa_p1 op )
    // one hart sees its own accesses in order anyway
    ? | == cl CL_FENCE == cl CL_FENCE_I { ^ v } {}
    ? | | == cl CL_LR == cl CL_SC == cl CL_AMO { ( em_lower_atomic e n ) ^ v } {}
    // x0 as a destination: only an access still does something
    ? & == rd 0 & != cl CL_LOAD != cl CL_STORE { ^ v } {}
    ? == cl CL_CONST { ( em_wrote_const e rd . n imm ) ^ v } {}
    ? == cl CL_PCREL { ( em_wrote_const e rd + ( em_cur_pc e ) . n imm ) ^ v } {}
    ? | == cl CL_ALUI == cl CL_ALUWI { ( em_lower_alui e rd a p1 . n imm == cl CL_ALUWI ) ^ v } {}
    ? | == cl CL_ALU == cl CL_ALUW { ( em_lower_alu e rd a c p1 == cl CL_ALUW ) ^ v } {}
    ? == cl CL_LOAD { ( __load_or_probe e rd a . n imm p1 == ( isa_p2 op ) P_S ) ^ v } {}
    ? == cl CL_STORE { ( em_lower_store e a c . n imm p1 ) ^ v } {}
    ? | == cl CL_MUL == cl CL_MULW { ( em_lower_mul e rd a c p1 == cl CL_MULW ) ^ v } {}
    : b rem | == cl CL_REM == cl CL_REMW
    ( em_lower_div e rd a c == p1 P_S rem | == cl CL_DIVW == cl CL_REMW )
}

// A load into x0 still faults where it must: it is made into rax.
@ __load_or_probe Em e i rd i rs i imm i n b signed → v {
    ? != rd 0 { ( em_lower_load e rd rs imm n signed ) ^ v } {}
    ( em_address e rs imm )
    ( em_may_fault e )
    ? == n 1 { ( em_mem e 0 0 1 182 RAX 0 ) } {
        ? == n 2 { ( em_mem e 0 0 1 183 RAX 0 ) } { ( em_mem e 0 ? == n 8 1 0 0 139 RAX 0 ) }
    }
}

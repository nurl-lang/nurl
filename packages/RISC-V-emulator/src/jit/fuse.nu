// src/jit/fuse.nu — several guest instructions that are one on the host.
//
// RV64GC has no instruction for a word without its sign, an index times
// eight plus a base, a rotation, both halves of a product, or an addition with
// carry; compilers write them as two or three, and their schedulers put others
// in between. The first of such a run is lowered to all of it, and the others
// are `done`.
//
// That shows a register's last value too early. Nobody may see it: on the
// way to the last of the run no instruction reads or writes the register,
// and none can fault or leave.

$ `lower.nu`

// how far ahead the rest of a run may be
: i FUSE_REACH 9

// Lower instruction k; `end` is the first that does not belong to its block's
// plain ones.
@ em_lower_next Em e i k i end → v {
    : i done ( em_gw e G_DONE )
    ( em_gw_set e G_DONE # i >> # u64 done 1 )
    ? | != 0 & done 1 ( __fuse e k end ) { ( fa_step . e facts ( rg_ins . e r k ) ) ^ v } {}
    ( em_lower e k )
}

// Instruction j came with k. Whatever j reads and k does not must be in hand
// by now: from here on j no longer keeps anybody's value alive.
@ __done Em e i k i j → v {
    ( em_gw_set e G_DONE | ( em_gw e G_DONE ) << 1 - - j k 1 )
    // nobody has to think of it any more
    ( vec_put [i] . . e r reads j 0 )
    ( vec_put [i] . . e r writes j 0 )
}

// The first instruction after k that reads or writes a register of `regs`,
// when nothing on the way there can stop; -1 without one in reach.
@ __next Em e i k i end i regs → i {
    : i last ? < + k FUSE_REACH end + k FUSE_REACH end
    : ~ i j + k 1
    ~ < j last {
        ? != 0 & regs | ( iv_at . . e r reads j ) ( iv_at . . e r writes j ) { ^ ? ( rg_may_stop . e r j ) -1 j } {}
        ? ( rg_may_stop . e r j ) { ^ -1 } {}
        = j + j 1
    }
    ^ -1
}

// Does an instruction between k and j write a register of `regs`?
@ __written Em e i k i j i regs → b {
    : ~ i q + k 1
    ~ < q j { ? != 0 & regs ( iv_at . . e r writes q ) { ^ T } {} = q + q 1 }
    ^ F
}

// Is n the operation p with a constant, on 64 bits or on a word?
@ __is_shift Ins n i p b word → b {
    : i op ( ins_op n )
    ^ & & == ( isa_class op ) ? word CL_ALUWI CL_ALUI == ( isa_p1 op ) p != ( ins_rd n ) H_SINK
}

@ __fuse Em e i k i end → b {
    : Ins n ( rg_ins . e r k )
    ? == k ( em_gw e G_TURN ) {
        ( em_gw_set e G_TURN -1 )
        ( __turn e k ( em_gw e G_TURN_OR ) n )
        ^ T
    } {}
    ? >= + k 1 end { ^ F } {}
    : i cl ( isa_class ( ins_op n ) )
    ? == cl CL_MUL { ^ ( __product e k end n ) } {}
    ? & == cl CL_ALU == ( isa_p1 ( ins_op n ) ) P_SLTU { ^ ( __carry e k end n ) } {}
    ? | & != cl CL_ALUI != cl CL_ALUWI | == ( ins_rs1 n ) 0 ( em_is_const e ( ins_rs1 n ) ) { ^ F } {}
    ? ( __rotation e k end n ) { ^ T } {}
    ? ! ( __is_shift n P_SLL F ) { ^ F } {}
    : i j ( __next e k end ( rg_bit ( ins_rd n ) ) )
    ? < j 0 { ^ F } {}
    : i by & . n imm 63
    : Ins m ( rg_ins . e r j )
    ? & == ( ins_rs1 m ) ( ins_rd n ) == ( ins_rd m ) ( ins_rd n ) {
        ? ( __is_shift m P_SRL F ) { ^ ( __field e k j end n by & . m imm 63 ) } {}
        ? ( __is_shift m P_SRA F ) { ^ ( __signed_field e k j n by & . m imm 63 ) } {}
    } {}
    ^ & & >= by 1 <= by 3 ( __index e k j n by )
}

// ── indexes and parts of a register ─────────────────────────────

// the register that instruction j adds to rd, its own destination, and that
// nobody has written since k; 0 when it is no such addition
@ __added Em e i k i j i rd → i {
    ? < j 0 { ^ 0 } {}
    : Ins n ( rg_ins . e r j )
    ? | | != ( isa_class ( ins_op n ) ) CL_ALU != ( isa_p1 ( ins_op n ) ) P_ADD != ( ins_rd n ) rd { ^ 0 } {}
    : i a ( ins_rs1 n )
    : i c ( ins_rs2 n )
    : i x ? == a rd c ? == c rd a 0
    ^ ? | | == x rd ( em_is_const e x ) ( __written e k j ( rg_bit x ) ) 0 x
}

// slli rd, rs, by; add rd, rd, x: rd ← x + rs * 2^by
@ __index Em e i k i j Ins n i by → b {
    : i rd ( ins_rd n )
    : i x ( __added e k j rd )
    ? == x 0 { ^ F } {}
    ( em_begin_ins e k )
    ? | ( em_stays_home e x ) ( em_stays_home e ( ins_rs1 n ) ) { ^ F } {}
    : i a ( em_use64 e ( ins_rs1 n ) )
    : i c ( em_use64 e x )
    ( __done e k j )
    : i d ( em_dest e rd )
    ( x64_lea . e o 1 d c a by 0 )
    ( em_wrote e rd d 0 )
    ^ T
}

// slli rd, rs, up; srli rd, rd, down: the low bits of rs, somewhere else
@ __field Em e i k i j i end Ins n i up i down → b {
    : i rs ( ins_rs1 n )
    : i rd ( ins_rd n )
    ? & == up 48 == down 48 {
        ( __done e k j )
        ( em_begin_ins e k )
        : i a ( em_use32 e rs )
        : i d ( em_dest e rd )
        ( x64_rr . e o 0 0 1 183 d a 0 )
        ( em_wrote e rd d 0 )
        ^ T
    } {}
    ? != up 32 { ^ F } {}
    // a word as an index: then the addition may come along
    : i by - 32 down
    : i j2 ? & >= by 1 <= by 3 ( __next e j end ( rg_bit rd ) ) -1
    : i x ( __added e k j2 rd )
    ( em_begin_ins e k )
    ? & != x 0 ! | ( em_stays_home e x ) ( em_stays_home e rs ) {
        : i a ( em_use32 e rs )
        : i c ( em_use64 e x )
        ( __done e k j )
        ( __done e k j2 )
        : i d ( em_dest e rd )
        ( x64_mov32 . e o d a )
        ( x64_lea . e o 1 d c d by 0 )
        ( em_wrote e rd d 0 )
        ^ T
    } {}
    ( __done e k j )
    : ~ i d -1
    ? ( em_stays_home e rs ) { = d ( em_from_home e rd rs 0 ) } {
        : i a ( em_use32 e rs )
        = d ( em_dest e rd )
        ( x64_mov32 . e o d a )
    }
    ? > by 0 { ( x64_shift_ri . e o 1 SH_SHL d by ) } {}
    ? < by 0 { ( x64_shift_ri . e o 0 SH_SHR d - 0 by ) } {}
    ( em_wrote e rd d 0 )
    ^ T
}

// slli rd, rs, up; srai rd, rd, up: a byte or a halfword with its sign
@ __signed_field Em e i k i j Ins n i up i down → b {
    ? | != up down & != up 48 != up 56 { ^ F } {}
    ( __done e k j )
    ( em_begin_ins e k )
    : i a ( em_use32 e ( ins_rs1 n ) )
    : i d ( em_dest e ( ins_rd n ) )
    ( x64_rr . e o 0 1 1 ? == up 48 191 190 d a ? == up 48 0 1 )
    ( em_wrote e ( ins_rd n ) d 0 )
    ^ T
}

// ── rotations ───────────────────────────────────────────────────

// A register shifted one way by a constant and the other way by the rest of
// 64, or of 32 as a word, and both put together. The one of the two that
// receives the whole becomes the rotation; the other keeps its shift.
@ __rotation Em e i k i end Ins n → b {
    : b word == ( isa_class ( ins_op n ) ) CL_ALUWI
    : b left ( __is_shift n P_SLL word )
    ? ! | left ( __is_shift n P_SRL word ) { ^ F } {}
    : i x ( ins_rs1 n )
    : i p ( ins_rd n )
    : i bits ? word 32 64
    : i by & . n imm - bits 1
    ? | == by 0 == p x { ^ F } {}
    // the other shift: the next that has to do with p or changes x …
    : ~ i j k
    : ~ b found F
    ~ ! found {
        = j ( __next e j end | ( rg_bit x ) ( rg_bit p ) )
        ? | < j 0 >= - j k FUSE_REACH { ^ F } {}
        : Ins m ( rg_ins . e r j )
        = found & & ( __is_shift m ? left P_SRL P_SLL word ) == ( ins_rs1 m ) x == & . m imm - bits 1 - bits by
        ? & ! found != 0 | & ( iv_at . . e r writes j ) | ( rg_bit x ) ( rg_bit p ) & ( iv_at . . e r reads j ) ( rg_bit p ) { ^ F } {}
    }
    : i q ( ins_rd ( rg_ins . e r j ) )
    ? == q p { ^ F } {}
    // … and what puts them together, before anybody else has to do with them
    : i j2 ( __next e j end | ( rg_bit p ) ( rg_bit q ) )
    ? < j2 0 { ^ F } {}
    : Ins o ( rg_ins . e r j2 )
    : i how ( isa_p1 ( ins_op o ) )
    ? | != ( isa_class ( ins_op o ) ) CL_ALU & & != how P_OR != how P_XOR != how P_ADD { ^ F } {}
    ? ! | & == ( ins_rs1 o ) p == ( ins_rs2 o ) q & == ( ins_rs1 o ) q == ( ins_rs2 o ) p { ^ F } {}
    ? == ( ins_rd o ) p { ( __turn e k j2 n ) ^ T } {}
    ? & == ( ins_rd o ) q < ( em_gw e G_TURN ) k {
        ( em_gw_set e G_TURN j )
        ( em_gw_set e G_TURN_OR j2 )
    } {}
    ^ F
}

// Shift n becomes the rotation that it is a part of, with instruction j.
@ __turn Em e i k i j Ins n → v {
    ( __done e k j )
    ( em_begin_ins e k )
    : b word == ( isa_class ( ins_op n ) ) CL_ALUWI
    : i bits ? word 32 64
    : i by & . n imm - bits 1
    : i a ? word ( em_use32 e ( ins_rs1 n ) ) ( em_use64 e ( ins_rs1 n ) )
    : i d ( em_dest e ( ins_rd n ) )
    ( x64_rorx . e o ? word 0 1 d a ? ( __is_shift n P_SLL word ) - bits by by )
    ( em_wrote e ( ins_rd n ) d ? word F_SX 0 )
}

// ── carries ─────────────────────────────────────────────────────

// sltu c, x, y; add rd, o, c: whether x is less goes into a sum, which is how a
// carry is added; or it is taken off, a borrow. The host compares and adds with
// carry, and c is never made. So c has to be the sum, or be written anew before
// anybody can see it.
@ __carry Em e i k i end Ins n → b {
    : i x ( ins_rs1 n )
    : i y ( ins_rs2 n )
    : i c ( ins_rd n )
    ? | | == x 0 == y 0 | ( em_is_const e x ) ( em_is_const e y ) { ^ F } {}
    : i j ( __next e k end ( rg_bit c ) )
    ? < j 0 { ^ F } {}
    : Ins m ( rg_ins . e r j )
    : i how ( isa_p1 ( ins_op m ) )
    ? | != ( isa_class ( ins_op m ) ) CL_ALU & != how P_ADD != how P_SUB { ^ F } {}
    : i rd ( ins_rd m )
    // the other operand, when one of the two is c
    : i o ? == ( ins_rs2 m ) c ( ins_rs1 m ) ? & == how P_ADD == ( ins_rs1 m ) c ( ins_rs2 m ) 0
    ? | | == o 0 == o c == rd H_SINK { ^ F } {}
    ? | ( __touched e k j ( rg_bit rd ) ) ( __written e k j ( rg_bit o ) ) { ^ F } {}
    ? & != rd c ! ( __gone e j end c ) { ^ F } {}

    : b stands ( __carry_stands e k x y )
    ( em_begin_ins e k )
    : i a ? stands -1 ( em_use64 e x )
    : i b0 ? | stands ( em_stays_home e y ) -1 ( em_use64 e y )
    : ~ i s ? | >= ( em_loc e o ) 0 ( em_is_const e o ) ( em_use64 e o ) -1
    ( __done e k j )
    ? & < s 0 ! ( em_stays_home e o ) { = s ( em_use64 e o ) } {}
    : i d ( em_dest e rd )
    // from here on nothing but moves between the flags and their use
    ? ! stands {
        ? < b0 0 { ( x64_alu_rm . e o 1 ALU_CMP a RBP ( em_home y ) ) } { ( x64_alu_rr . e o 1 ALU_CMP a b0 ) }
    } {}
    ? < s 0 { ( x64_ld . e o 1 d RBP ( em_home o ) ) } { ( x64_mov . e o 1 d s ) }
    ( x64_alu_ri . e o 1 ? == how P_ADD ALU_ADC ALU_SBB d 0 )
    ( em_wrote e rd d 0 )
    ^ T
}

// Does an instruction between k and j read or write a register of `regs`?
@ __touched Em e i k i j i regs → b {
    : ~ i q + k 1
    ~ < q j { ? != 0 & regs | ( iv_at . . e r reads q ) ( iv_at . . e r writes q ) { ^ T } {} = q + q 1 }
    ^ F
}

// After instruction j, is v written anew before it is read, and before
// anything from where the hart's state can be asked for?
@ __gone Em e i j i end i v → b {
    : i m ( rg_bit v )
    : ~ i q + j 1
    ~ < q end {
        ? | != 0 & ( iv_at . . e r reads q ) m ( rg_may_stop . e r q ) { ^ F } {}
        ? != 0 & ( iv_at . . e r writes q ) m { ^ T } {}
        = q + q 1
    }
    ^ F
}

// Is the host's carry whether x < y? It is right after the code of the addition
// that made x from y.
@ __carry_stands Em e i k i x i y → b {
    ? | != ( em_gw e G_CARRY_AT ) ( em_here e ) != ( em_gw e G_CARRY_INS ) - k 1 { ^ F } {}
    : Ins n ( rg_ins . e r - k 1 )
    ? | != ( ins_rd n ) x == x y { ^ F } {}
    ^ | == ( ins_rs1 n ) y & == ( isa_class ( ins_op n ) ) CL_ALU == ( ins_rs2 n ) y
}

// ── products ────────────────────────────────────────────────────

// mulhu and mul of the same two registers, in either order
@ __product Em e i k i end Ins n → b {
    : i p ( isa_p1 ( ins_op n ) )
    : i rs ( ins_rs1 n )
    : i rt ( ins_rs2 n )
    : i r1 ( ins_rd n )
    ? | & != p P_UU != p P_LO | | == r1 rs == r1 rt == r1 H_SINK { ^ F } {}
    ? | | == rs 0 == rt 0 & ( em_is_const e rs ) ( em_is_const e rt ) { ^ F } {}
    : i j ( __other_half e k end rs rt ? == p P_UU P_LO P_UU )
    ? < j 0 { ^ F } {}
    : i r2 ( ins_rd ( rg_ins . e r j ) )
    ? | == r2 r1 == r2 H_SINK { ^ F } {}
    // nobody has anything to do with its result before
    : ~ i q + k 1
    ~ < q j { ? != 0 & ( rg_bit r2 ) | ( iv_at . . e r reads q ) ( iv_at . . e r writes q ) { ^ F } {} = q + q 1 }
    ( __done e k j )
    ( em_begin_ins e k )
    ( em_scratch_rcx e )
    : i a ( em_use64 e rs )
    : i c ( em_use64 e rt )
    : i d1 ( __own_dest e r1 )
    : i d2 ( __own_dest e r2 )
    : i hi ? == p P_UU d1 d2
    : i lo ? == p P_UU d2 d1
    ? | == a RDX == c RDX { ( x64_mulx . e o 1 hi lo ? == a RDX c a ) } {
        // mulx takes one factor from rdx, which gets its value back
        : b gone | == hi RDX == lo RDX
        ? ! gone { ( x64_mov . e o 1 RCX RDX ) } {}
        ( x64_mov . e o 1 RDX a )
        ( x64_mulx . e o 1 hi lo c )
        ? ! gone { ( x64_mov . e o 1 RDX RCX ) } {}
    }
    ( em_wrote e r1 d1 0 )
    ( em_wrote e r2 d2 0 )
    ^ T
}

// the instruction ahead that multiplies rs and rt for the half `p`, while both
// are what they are; -1 for none
@ __other_half Em e i k i end i rs i rt i p → i {
    : i last ? < + k FUSE_REACH end + k FUSE_REACH end
    : ~ i j + k 1
    ~ < j last {
        : Ins m ( rg_ins . e r j )
        ? & == ( isa_class ( ins_op m ) ) CL_MUL == ( isa_p1 ( ins_op m ) ) p {
            ? | & == rs ( ins_rs1 m ) == rt ( ins_rs2 m ) & == rs ( ins_rs2 m ) == rt ( ins_rs1 m ) { ^ j } {}
        } {}
        ? | ( rg_may_stop . e r j ) != 0 & ( iv_at . . e r writes j ) | ( rg_bit rs ) ( rg_bit rt ) { ^ -1 } {}
        = j + j 1
    }
    ^ -1
}

// as `em_dest`, but always a register of its own and never rax
@ __own_dest Em e i rd → i {
    : i now ( em_loc e rd )
    ? & >= now 0 ! ( em_passing e now ) { ( em_pin e now ) ^ now } {}
    : i want ( vec_at [i] . e want rd )
    : i h ( em_free_host e ? ( em_passing e want ) -1 want )
    ( em_pin e h )
    ^ h
}

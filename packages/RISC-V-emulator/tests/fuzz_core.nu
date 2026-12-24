// tests/fuzz_core.nu — random instructions for random programs.
//
// The instructions come from the emulator's own table, so a new row is
// fuzzed without a line changed here. The kinds a plain draw would make
// useless get help: an address is formed in a register just before the
// access, a branch goes forward or closes a loop that counts down.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `../src/encode.nu`
$ `../src/decode.nu`

// x5 forms addresses and long constants, x6 counts loops: the rest is free,
// but for what `busy` names
: i R_TMP 5
: i R_LOOP 6
// where code and data are, but for the program's place (`placed`)
: i CODE_AT 65536
: i DATA_AT 4194304
: i DATA_SIZE 8192

// the upper half of a register that holds a binary32
: i BOXED -4294967296

: Gen {
    ( Vec i ) seed
    ( Vec u ) code
    // registers the program's shape needs, a bit each; then 1 when it may do
    // what ends it or changes its own code
    ( Vec i ) busy
    ( Vec i ) sites  // instructions that may be replaced: their addresses
    i place  // what to add to CODE_AT and DATA_AT
}

// A sanitized emulator has no addresses but small ones: FUZZ_LOW is set then.
@ __low → b { ^ ?? ( env_get `FUZZ_LOW` ) { T _ → T F _ → F } }

// Programs live at small addresses, where bit 31 of an address is set, and
// where addresses take more than 32 bits, by turns.
@ placed i seed → i {
    : i where ? ( __low ) 0 & seed 3
    ^ ?? where { 1 → 2147483648 3 → 137438953472 _ → 0 }
}

@ code_at Gen g → i { ^ + CODE_AT . g place }

@ data_at Gen g → i { ^ + DATA_AT . g place }

@ gen_new i start i place → Gen {
    : Gen g @ Gen { ( vec_zeroed [i] 1 ) ( vec_new [u] ) ( vec_zeroed [i] 2 ) ( vec_new [i] ) place }
    // the one state xorshift never leaves
    ( vec_put [i] . g seed 0 ? == start 0 1 start )
    : ~ i warm 0
    ~ < warm 8 { ( rnd g ) = warm + warm 1 }
    ^ g
}

@ is_busy Gen g i r → b { ^ != 0 & >> ( vec_at [i] . g busy 0 ) & r 31 1 }

// xorshift64*
@ rnd Gen g → i {
    : ~ i x ( vec_at [i] . g seed 0 )
    = x ^^ x # i >> # u64 x 12
    = x ^^ x << x 25
    = x ^^ x # i >> # u64 x 27
    ( vec_put [i] . g seed 0 x )
    ^ # i >> # u64 * x 2685821657736338717 1
}

@ below Gen g i n → i { ^ % ( rnd g ) n }

@ emit Gen g i w → v { ( bytes_push_u32_le . g code # u32 w ) }

@ emit16 Gen g i w → v { ( bytes_push_u16_le . g code # u16 w ) }

@ here Gen g → i { ^ + ( code_at g ) ( vec_len [u] . g code ) }

// a value worth testing: anything, or something near an edge
@ value Gen g → i {
    : i x | << ( rnd g ) 1 & ( rnd g ) 1
    ?? ( below g 8 ) {
        0 → { ^ >> x 32 }
        1 → { ^ & x 4294967295 }
        2 → { ^ - ( below g 5 ) 2 }
        3 → { ^ + << 1 ( below g 64 ) - ( below g 3 ) 1 }
        4 → { ^ - - 0 << 1 ( below g 63 ) ( below g 2 ) }
        _ → { ^ x }
    }
}

// a floating-point register's worth: any bits, an edge of either format, a
// boxed binary32 or one whose box is broken
@ fp_value Gen g → i {
    : i x | << ( rnd g ) 1 & ( rnd g ) 1
    : i sign & x - -9223372036854775807 1
    ?? ( below g 12 ) {
        0 → { ^ | sign ( below g 4 ) }  // zero and the smallest subnormals
        1 → { ^ | sign - 4503599627370497 ( below g 4 ) }  // around the smallest normal
        2 → { ^ | sign - 9218868437227405313 ( below g 3 ) }  // infinity, the largest, a NaN
        3 → { ^ | sign 9221120237041090560 }  // the quiet NaN
        4 → { ^ | sign + 4607182418800017407 ( below g 3 ) }  // around one
        5 → { ^ | BOXED & x 2147483651 }  // the same for binary32
        6 → { ^ | BOXED | & x 2147483648 - 8388609 ( below g 4 ) }
        7 → { ^ | BOXED | & x 2147483648 - 2139095041 ( below g 3 ) }
        8 → { ^ | BOXED | & x 2147483648 + 1065353215 ( below g 3 ) }
        9 → { ^ | BOXED & x 4294967295 }
        10 → { ^ | sign << + 1000 ( below g 60 ) 52 }  // a power of two
        _ → { ^ x }
    }
}

// a register the instruction may write, and one it may read
@ dest Gen g → i {
    : i r ( below g 32 )
    ^ ? ( may_write g r ) r ? ( is_busy g 7 ) 8 7
}

@ may_write Gen g i r → b { ^ ! | | == r R_TMP == r R_LOOP ( is_busy g r ) }

@ src Gen g → i { ^ ( below g 32 ) }

// rd ← a constant of 32 bits or an address near this one, in two
// instructions
@ load_const Gen g i rd i x → v {
    ? != x >> << x 32 32 {
        // too large for LUI: an address, and so not far from here
        : i far - x ( here g )
        : i low >> << far 52 52
        ( emit g ( encode OP_AUIPC rd 0 0 - far low ) )
        ( emit g ( encode OP_ADDI rd rd 0 low ) )
        ^ v
    } {}
    : i lo >> << x 52 52
    ( emit g ( encode OP_LUI rd 0 0 - x lo ) )
    ( emit g ( encode OP_ADDI rd rd 0 lo ) )
}

// x5 ← an address `off` bytes below a place in the data, any alignment
@ address Gen g i off → v {
    ( load_const g R_TMP - + ( data_at g ) + 2048 ( below g - DATA_SIZE 4096 ) off )
}

// any rounding mode an instruction may name: the five, or the current one
@ any_rm Gen g → i { : i r ( below g 8 ) ^ ? | == r 5 == r 6 7 r }

// x5 ← an aligned address in the data
@ address_aligned Gen g i n → v {
    ( load_const g R_TMP + ( data_at g ) & ( below g - DATA_SIZE 16 ) - 0 n )
}

// Write one of the floating-point control registers. The rounding mode
// stays one of the five; a reserved one would make later instructions
// illegal.
@ set_fcsr Gen g → v {
    ?? ( below g 3 ) {
        0 → { ( emit g ( encode OP_CSRRWI ( dest g ) ( below g 32 ) 0 1 ) ) }
        1 → { ( emit g ( encode OP_CSRRWI ( dest g ) ( below g 5 ) 0 2 ) ) }
        _ → {
            ( emit g ( encode OP_ADDI R_TMP 0 0 | << ( below g 5 ) 5 ( below g 32 ) ) )
            ( emit g ( encode OP_CSRRW ( dest g ) R_TMP 0 3 ) )
        }
    }
}

// LR, a few instructions that touch no memory, and SC to the same place
@ reserve Gen g → v {
    : b wide == ( below g 2 ) 0
    : i n ? wide 8 4
    ( address_aligned g n )
    ( emit g ( encode ? wide OP_LR_D OP_LR_W ( dest g ) R_TMP 0 0 ) )
    : ~ i k ( below g 4 )
    ~ > k 0 { ( emit g ( encode OP_ADDI ( dest g ) ( src g ) 0 ( rnd g ) ) ) = k - k 1 }
    ( emit g ( encode ? wide OP_SC_D OP_SC_W ( dest g ) R_TMP ( src g ) 0 ) )
}

// A compressed instruction: random bits in the free places of a random
// encoding, taken when it computes something without memory or a jump.
@ compressed Gen g → v {
    ~ T {
        : i k + 1 ( below g COMPRESSED_COUNT )
        : i w & 65535 | ( isa_c_match k ) & ( rnd g ) ~ ( isa_c_mask k )
        : Ins n ( decode w )
        : i op ( ins_op n )
        ? == op 0 { continue } {}
        : i cl ( isa_class op )
        ? | | | | == cl CL_ALU == cl CL_ALUW == cl CL_ALUI == cl CL_ALUWI == cl CL_CONST {
            ? | | == ( ins_rd n ) R_TMP == ( ins_rd n ) R_LOOP ( is_busy g ( ins_rd n ) ) { continue } {}
            ( emit16 g w )
            ^ v
        } {}
        ? | | | == cl CL_LOAD == cl CL_FLOAD == cl CL_STORE == cl CL_FSTORE {
            ? & == cl CL_LOAD | | == ( ins_rd n ) R_TMP == ( ins_rd n ) R_LOOP ( is_busy g ( ins_rd n ) ) { continue } {}
            ? ( is_busy g ( ins_rs1 n ) ) { continue } {}
            ( load_const g ( ins_rs1 n ) + ( data_at g ) + 512 ( below g 4096 ) )
            ( emit16 g w )
            ^ v
        } {}
    }
}

// Up to two instructions that compute something else, with registers that may
// be anybody's: what a scheduler puts between two that belong together.
@ between Gen g → v {
    : ~ i n ? ( chance g ) 0 ( below g 3 )
    ~ > n 0 {
        : i op ?? ( below g 6 ) { 0 → OP_ADD 1 → OP_XOR 2 → OP_ADDI 3 → OP_SRLIW 4 → OP_MUL _ → OP_SUBW }
        ( emit g ( encode op ( dest g ) ( src g ) ( src g ) & ( rnd g ) 31 ) )
        = n - n 1
    }
}

// Two or three instructions that compilers write together, for what a host
// does in one; and now and then almost those.
@ idiom Gen g → v {
    : i d ( dest g )
    : i s ( src g )
    : i x ( src g )
    // the register the run goes on with, most often the one just written
    : i t ? == ( below g 10 ) 0 ( dest g ) d
    ?? ( below g 10 ) {
        0 → {
            // a word without its sign, moved, and perhaps added to something
            ( emit g ( encode OP_SLLI d s 0 32 ) )
            ( between g )
            ( emit g ( encode OP_SRLI t d 0 ? == ( below g 3 ) 0 32 + 27 ( below g 10 ) ) )
            ( between g )
            ? ( chance g ) { ( emit g ( encode OP_ADD t ? ( chance g ) t x x 0 ) ) } { ( emit g ( encode OP_ADD t t x 0 ) ) }
        }
        1 → { ( emit g ( encode OP_SLLI d s 0 ( below g 5 ) ) ) ( between g ) ( emit g ( encode OP_ADD t d x 0 ) ) }
        2 → { ( emit g ( encode OP_SLLI d s 0 ( below g 5 ) ) ) ( between g ) ( emit g ( encode OP_ADD t x d 0 ) ) }
        3 → {
            : i n ? ( chance g ) 48 56
            ( emit g ( encode OP_SLLI d s 0 n ) )
            ( between g )
            ( emit g ( encode ? ( chance g ) OP_SRLI OP_SRAI t d 0 ? == ( below g 8 ) 0 + n 1 n ) )
        }
        4 → {
            : b high ( chance g )
            : b turned ( chance g )
            ( emit g ( encode ? high OP_MULHU OP_MUL d s x 0 ) )
            ( between g )
            ( emit g ( encode ? high OP_MUL OP_MULHU ( dest g ) ? turned x s ? turned s x 0 ) )
        }
        5 → ( carried g )
        6 → ( carried g )
        // a rotation, of a word or of all
        _ → {
            : b word ( chance g )
            : i bits ? word 32 64
            : i n + 1 ( below g - bits 1 )
            : i m ? == ( below g 10 ) 0 ( below g bits ) - bits n
            : b left ( chance g )
            : i e ? & ( chance g ) ( may_write g s ) s ( dest g )
            : i right ? word OP_SRLIW OP_SRLI
            : i up ? word OP_SLLIW OP_SLLI
            ( emit g ( encode ? left up right d s 0 n ) )
            ( between g )
            ( emit g ( encode ? left right up e s 0 m ) )
            ( between g )
            : i to ? ( chance g ) d ? == ( below g 5 ) 0 ( dest g ) e
            : b turned ( chance g )
            ( emit g ( encode ?? ( below g 3 ) { 0 → OP_XOR 1 → OP_ADD _ → OP_OR } to ? turned e d ? turned d e 0 ) )
        }
    }
}

// An addition, whether it went over, and that added to or taken from another
// register; or whether one register is less than another in the place of that.
@ carried Gen g → v {
    : i lo ( dest g )
    : i a ? ( chance g ) lo ( src g )
    : i b0 ( src g )
    ? ( chance g ) { ( emit g ( encode ? == ( below g 4 ) 0 OP_ADDW OP_ADD lo a b0 0 ) ) } { ( emit g ( encode OP_ADDI lo a 0 - ( below g 5 ) 2 ) ) }
    ( between g )
    : i c ? == ( below g 8 ) 0 lo ( dest g )
    ( emit g ( encode ? == ( below g 6 ) 0 OP_SLT OP_SLTU c lo ? ( chance g ) a b0 0 ) )
    ( between g )
    : i hi ? ( chance g ) c ( dest g )
    : i o ? & ( chance g ) != hi c hi ( src g )
    ? == ( below g 4 ) 0 { ( emit g ( encode OP_SUB hi o c 0 ) ) } {
        ? ( chance g ) { ( emit g ( encode OP_ADD hi o c 0 ) ) } { ( emit g ( encode OP_ADD hi c o 0 ) ) }
    }
    // most often nobody asks for the carry itself again
    ? > ( below g 3 ) 0 { ( emit g ( encode OP_ADDI c ( src g ) 0 1 ) ) } {}
}

@ chance Gen g → b { ^ == ( below g 2 ) 0 }

// One random instruction of the straight-line kind, or a run of a few.
@ plain Gen g → v {
    ? == ( below g 4 ) 0 { ( compressed g ) ^ v } {}
    ? == ( below g 10 ) 0 { ( idiom g ) ^ v } {}
    ? == ( below g 40 ) 0 { ( set_fcsr g ) ^ v } {}
    ? == ( below g 60 ) 0 { ( reserve g ) ^ v } {}
    ~ T {
        : i op + 1 ( below g OP_COUNT )
        : i cl ( isa_class op )
        : i at ( isa_attr op )
        ? | | | | | == cl CL_CSR == cl CL_CSRI == cl CL_LR == cl CL_SC == cl CL_ECALL == cl CL_EBREAK { continue } {}
        ? | | | == cl CL_MRET == cl CL_SRET == cl CL_WFI == cl CL_SFENCE { continue } {}
        ? | | == cl CL_BRANCH == cl CL_JAL == cl CL_JALR { continue } {}
        : i imm ( rnd g )
        ? | == cl CL_LOAD == cl CL_FLOAD {
            : i off - ( below g 4096 ) 2048
            ( address g off )
            ( emit g ( encode op ? == cl CL_LOAD ( dest g ) ( src g ) R_TMP 0 off ) )
            ^ v
        } {}
        ? | == cl CL_STORE == cl CL_FSTORE {
            : i off - ( below g 4096 ) 2048
            ( address g off )
            ( emit g ( encode op 0 R_TMP ( src g ) off ) )
            ^ v
        } {}
        ? == cl CL_AMO {
            ( address_aligned g ( isa_p1 op ) )
            ( emit g ( encode op ( dest g ) R_TMP ( src g ) 0 ) )
            ^ v
        } {}
        ? != 0 & at AT_FLOAT {
            : i rd ? != 0 & at AT_RD ( dest g ) ( src g )
            ( emit g ( encode_fp op rd ( src g ) ( src g ) ( src g ) ( any_rm g ) ) )
            ^ v
        } {}
        // the rest computes: registers, an immediate, or neither
        ( emit g ( encode op ( dest g ) ( src g ) ( src g ) imm ) )
        ^ v
    }
}

@ patch Gen g i at i w → v {
    : i o - at ( code_at g )
    : ~ i k 0
    ~ < k 4 { ( vec_put [u] . g code + o k # u & >> w * k 8 255 ) = k + k 1 }
}

@ any_branch Gen g → i {
    ~ T { : i op + 1 ( below g OP_COUNT ) ? == ( isa_class op ) CL_BRANCH { ^ op } {} }
    ^ 0
}

// A branch over a few instructions: taken or not, the paths meet again.
@ skip Gen g → v {
    : i at ( here g )
    : i op ( any_branch g )
    : i a ( src g )
    : i c ( src g )
    ( emit g 0 )
    : ~ i n + 1 ( below g 6 )
    ~ > n 0 { ( plain g ) = n - n 1 }
    ( patch g at ( encode op 0 a c - ( here g ) at ) )
}

// the same with the compressed branches and the compressed jump
@ skip_c Gen g → v {
    : i at ( here g )
    : i kind ( below g 3 )
    : i r ( below g 8 )
    ( emit16 g 0 )
    : ~ i n + 1 ( below g 4 )
    ~ > n 0 { ( plain g ) = n - n 1 }
    : i d - ( here g ) at
    : i w ?? kind {
        0 → | | 40961 0 ( imm_put_CJ d )
        1 → | | 49153 << r 7 ( imm_put_CB d )
        _ → | | 57345 << r 7 ( imm_put_CB d )
    }
    : i o - at ( code_at g )
    ( vec_put [u] . g code o # u & w 255 )
    ( vec_put [u] . g code + o 1 # u >> w 8 )
}

// a jump over a few instructions, by JAL or through a register
@ hop Gen g → v {
    ? == ( below g 2 ) 0 {
        : i at ( here g )
        ( emit g 0 )
        : ~ i n ( below g 4 )
        ~ > n 0 { ( plain g ) = n - n 1 }
        ( patch g at ( encode OP_JAL ( dest g ) 0 0 - ( here g ) at ) )
    } {
        : i at ( here g )
        // R_TMP is even here, so an odd offset tests that JALR drops bit 0
        ( emit g ( encode OP_AUIPC R_TMP 0 0 0 ) )
        // half the time the target is known before the program runs, and else
        // it goes through a floating-point register, where nobody follows it
        : b known == ( below g 2 ) 0
        ? ! known { ( emit g ( encode OP_FMV_D_X 0 R_TMP 0 0 ) ) ( emit g ( encode OP_FMV_X_D R_TMP 0 0 0 ) ) } {}
        : i jump ( here g )
        ( emit g 0 )
        : ~ i n ( below g 4 )
        ~ > n 0 { ( emit g ( encode OP_ADDI ( dest g ) ( src g ) 0 ( rnd g ) ) ) = n - n 1 }
        ( patch g jump ( encode OP_JALR ? == ( below g 4 ) 0 R_TMP ( dest g ) R_TMP 0 + - ( here g ) at ( below g 2 ) ) )
    }
}

// A loop that runs a few times. x6 counts down; the body never writes it.
@ loop Gen g → v {
    ( emit g ( encode OP_ADDI R_LOOP 0 0 + 1 ( below g 9 ) ) )
    : i top ( here g )
    : ~ i n + 1 ( below g 10 )
    ~ > n 0 { ?? ( below g 8 ) { 0 → { ( skip g ) } 1 → { ( skip_c g ) } _ → { ( plain g ) } } = n - n 1 }
    ( emit g ( encode OP_ADDI R_LOOP R_LOOP 0 -1 ) )
    ( emit g ( encode OP_BNE 0 R_LOOP 0 - top ( here g ) ) )
}

@ syscall3 Gen g i nr i a i c i d → v {
    ( load_const g 10 a ) ( load_const g 11 c ) ( load_const g 12 d ) ( load_const g 17 nr )
    ( emit g ( encode OP_ECALL 0 0 0 0 ) )
}

// tests/fuzz_gen.nu — a random RV64 program as a Linux ELF.
//
//   fuzz_gen SEED COUNT OUT     COUNT random instructions, written to OUT
//
// The program gives every register a random value, runs the instructions
// over a block of random data, writes its registers and the data to
// standard output and exits. What it prints is the hart's whole visible
// state, so two emulators agree on the program when they print the same.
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

// x5 forms addresses and long constants, x6 counts loops: the rest is free
: i R_TMP 5
: i R_LOOP 6
: i CODE_AT 65536
: i DATA_AT 4194304
: i DATA_SIZE 8192

// the upper half of a register that holds a binary32
: i BOXED -4294967296

: Gen {
    ( Vec i ) seed
    ( Vec u ) code
}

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

@ here Gen g → i { ^ + CODE_AT ( vec_len [u] . g code ) }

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
    ^ ? | == r R_TMP == r R_LOOP 7 r
}

@ src Gen g → i { ^ ( below g 32 ) }

// rd ← a constant below 2^31, in two instructions
@ load_const Gen g i rd i x → v {
    : i lo >> << x 52 52
    ( emit g ( encode OP_LUI rd 0 0 - x lo ) )
    ( emit g ( encode OP_ADDI rd rd 0 lo ) )
}

// x5 ← an address `off` bytes below a place in the data, any alignment
@ address Gen g i off → v {
    ( load_const g R_TMP - + DATA_AT + 2048 ( below g - DATA_SIZE 4096 ) off )
}

// any rounding mode an instruction may name: the five, or the current one
@ any_rm Gen g → i { : i r ( below g 8 ) ^ ? | == r 5 == r 6 7 r }

// x5 ← an aligned address in the data
@ address_aligned Gen g i n → v {
    ( load_const g R_TMP + DATA_AT & ( below g - DATA_SIZE 16 ) - 0 n )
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
            ? | == ( ins_rd n ) R_TMP == ( ins_rd n ) R_LOOP { continue } {}
            ( emit16 g w )
            ^ v
        } {}
        ? | | | == cl CL_LOAD == cl CL_FLOAD == cl CL_STORE == cl CL_FSTORE {
            ? & == cl CL_LOAD | == ( ins_rd n ) R_TMP == ( ins_rd n ) R_LOOP { continue } {}
            ( load_const g ( ins_rs1 n ) + DATA_AT + 512 ( below g 4096 ) )
            ( emit16 g w )
            ^ v
        } {}
    }
}

// One random instruction of the straight-line kind.
@ plain Gen g → v {
    ? == ( below g 4 ) 0 { ( compressed g ) ^ v } {}
    ? == ( below g 40 ) 0 { ( set_fcsr g ) ^ v } {}
    ? == ( below g 60 ) 0 { ( reserve g ) ^ v } {}
    ~ T {
        : i op + 1 ( below g OP_COUNT )
        : i cl ( isa_class op )
        : i at ( isa_attr op )
        ? | | | | | == cl CL_CSR == cl CL_CSRI == cl CL_LR == cl CL_SC == cl CL_ECALL == cl CL_EBREAK { continue } {}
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
    : i o - at CODE_AT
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
    : i o - at CODE_AT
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
        ( emit g 0 )
        : ~ i n ( below g 4 )
        ~ > n 0 { ( emit g ( encode OP_ADDI ( dest g ) ( src g ) 0 ( rnd g ) ) ) = n - n 1 }
        ( patch g + at 4 ( encode OP_JALR ( dest g ) R_TMP 0 + - ( here g ) at ( below g 2 ) ) )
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

@ elf ( Vec u ) code ( Vec u ) data → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    ( bytes_push_u32_le o # u32 1179403647 ) ( bytes_push_u32_le o # u32 65794 )
    ( bytes_push_u64_le o # u64 0 )
    ( bytes_push_u16_le o # u16 2 ) ( bytes_push_u16_le o # u16 243 ) ( bytes_push_u32_le o # u32 1 )
    ( bytes_push_u64_le o # u64 CODE_AT ) ( bytes_push_u64_le o # u64 64 ) ( bytes_push_u64_le o # u64 0 )
    ( bytes_push_u32_le o # u32 5 )
    ( bytes_push_u16_le o # u16 64 ) ( bytes_push_u16_le o # u16 56 ) ( bytes_push_u16_le o # u16 2 )
    ( bytes_push_u16_le o # u16 0 ) ( bytes_push_u16_le o # u16 0 ) ( bytes_push_u16_le o # u16 0 )
    : i nc ( vec_len [u] code )
    : i nd ( vec_len [u] data )
    : i dat & + + 4096 nc 4095 -4096
    ( segment o 5 4096 CODE_AT nc ) ( segment o 6 dat DATA_AT nd )
    ( pad o 4096 ) ( bytes_extend_bytes o code ) ( pad o dat ) ( bytes_extend_bytes o data )
    ^ o
}

@ segment ( Vec u ) o i flags i off i va i n → v {
    ( bytes_push_u32_le o # u32 1 ) ( bytes_push_u32_le o # u32 flags )
    ( bytes_push_u64_le o # u64 off ) ( bytes_push_u64_le o # u64 va ) ( bytes_push_u64_le o # u64 va )
    ( bytes_push_u64_le o # u64 n ) ( bytes_push_u64_le o # u64 n ) ( bytes_push_u64_le o # u64 4096 )
}

@ pad ( Vec u ) o i n → v { ~ < ( vec_len [u] o ) n { ( vec_push [u] o 0 ) } }

@ arg ( Vec String ) a i k → i { ^ ?? ( string_to_int ( vec_at [String] a k ) ) { T n → n F e → 0 } }

@ main → i {
    : ( Vec String ) a ( env_args_list )
    ? < ( vec_len [String] a ) 4 { ( nurl_eprint `usage: fuzz_gen SEED COUNT OUT\n` ) ^ 2 } {}
    : Gen g @ Gen { ( vec_zeroed [i] 1 ) ( vec_new [u] ) }
    : i mixed + * ( arg a 1 ) 7046029254386353131 88172645463325252
    // the one state xorshift never leaves
    ( vec_put [i] . g seed 0 ? == mixed 0 1 mixed )
    : ~ i warm 0
    ~ < warm 8 { ( rnd g ) = warm + warm 1 }

    // the data: the registers' first values, then random bytes
    : ( Vec u ) data ( vec_new [u] )
    : ~ i k 0
    ~ < k / DATA_SIZE 8 {
        ( bytes_push_u64_le data # u64 ? | < k 32 & > k 64 == & k 1 0 ( value g ) ( fp_value g ) )
        = k + k 1
    }

    ( load_const g 31 DATA_AT )
    = k 0
    ~ < k 32 { ( emit g ( encode OP_FLD k 31 0 + 256 * k 8 ) ) = k + k 1 }
    = k 1
    ~ < k 32 { ( emit g ( encode OP_LD k 31 0 * k 8 ) ) = k + k 1 }

    : i count ( arg a 2 )
    ~ < ( vec_len [u] . g code ) * count 4 {
        ?? ( below g 12 ) {
            0 → { ( loop g ) }
            1 → { ( skip g ) }
            2 → { ( hop g ) }
            3 → { ( skip_c g ) }
            _ → { ( plain g ) }
        }
    }

    // x5 is the program's own by now: it takes the data's address, and the
    // registers go to the data's start
    ( load_const g R_TMP DATA_AT )
    = k 1
    ~ < k 32 { ( emit g ( encode OP_SD 0 R_TMP k * k 8 ) ) = k + k 1 }
    = k 0
    ~ < k 32 { ( emit g ( encode OP_FSD 0 R_TMP k + 256 * k 8 ) ) = k + k 1 }
    ( emit g ( encode OP_CSRRS 7 0 0 3 ) )
    ( emit g ( encode OP_SD 0 R_TMP 7 0 ) )
    ( syscall3 g 64 1 DATA_AT DATA_SIZE )
    ( syscall3 g 93 0 0 0 )
    ?? ( write_file_bytes ( string_data ( vec_at [String] a 3 ) ) ( elf . g code data ) ) {
        T _ → { ^ 0 }
        F e → { ( nurl_eprint `fuzz_gen: cannot write the program\n` ) ^ 1 }
    }
}

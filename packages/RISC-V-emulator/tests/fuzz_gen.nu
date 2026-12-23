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

// x5 forms addresses and long constants, x6 counts loops: the rest is free
: i R_TMP 5
: i R_LOOP 6
: i CODE_AT 65536
: i DATA_AT 4194304
: i DATA_SIZE 8192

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

// One random instruction of the straight-line kind.
@ plain Gen g → v {
    ~ T {
        : i op + 1 ( below g OP_COUNT )
        : i cl ( isa_class op )
        : i imm ( rnd g )
        ? | | | == cl CL_ALU == cl CL_ALUW == cl CL_ALUI == cl CL_ALUWI {
            ( emit g ( encode op ( dest g ) ( src g ) ( src g ) imm ) )
            ^ v
        } {}
        ? | == cl CL_CONST == cl CL_PCREL { ( emit g ( encode op ( dest g ) 0 0 imm ) ) ^ v } {}
        ? == cl CL_FENCE { ( emit g ( encode op 0 0 0 0 ) ) ^ v } {}
        ? == cl CL_LOAD {
            : i off - ( below g 4096 ) 2048
            ( address g off )
            ( emit g ( encode op ( dest g ) R_TMP 0 off ) )
            ^ v
        } {}
        ? == cl CL_STORE {
            : i off - ( below g 4096 ) 2048
            ( address g off )
            ( emit g ( encode op 0 R_TMP ( src g ) off ) )
            ^ v
        } {}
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
        ( emit g ( encode OP_AUIPC R_TMP 0 0 0 ) )
        ( emit g 0 )
        : ~ i n ( below g 4 )
        ~ > n 0 { ( emit g ( encode OP_ADDI ( dest g ) ( src g ) 0 ( rnd g ) ) ) = n - n 1 }
        ( patch g + at 4 ( encode OP_JALR ( dest g ) R_TMP 0 - ( here g ) at ) )
    }
}

// A loop that runs a few times. x6 counts down; the body never writes it.
@ loop Gen g → v {
    ( emit g ( encode OP_ADDI R_LOOP 0 0 + 1 ( below g 9 ) ) )
    : i top ( here g )
    : ~ i n + 1 ( below g 10 )
    ~ > n 0 { ? == ( below g 5 ) 0 { ( skip g ) } { ( plain g ) } = n - n 1 }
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
    ~ < k / DATA_SIZE 8 { ( bytes_push_u64_le data # u64 ( value g ) ) = k + k 1 }

    ( load_const g 31 DATA_AT )
    = k 1
    ~ < k 32 { ( emit g ( encode OP_LD k 31 0 * k 8 ) ) = k + k 1 }

    : i count ( arg a 2 )
    ~ < ( vec_len [u] . g code ) * count 4 {
        ?? ( below g 12 ) {
            0 → { ( loop g ) }
            1 → { ( skip g ) }
            2 → { ( hop g ) }
            _ → { ( plain g ) }
        }
    }

    // x5 is the program's own by now: it takes the data's address, and the
    // registers go to the data's start
    ( load_const g R_TMP DATA_AT )
    = k 1
    ~ < k 32 { ( emit g ( encode OP_SD 0 R_TMP k * k 8 ) ) = k + k 1 }
    ( syscall3 g 64 1 DATA_AT DATA_SIZE )
    ( syscall3 g 93 0 0 0 )
    ?? ( write_file_bytes ( string_data ( vec_at [String] a 3 ) ) ( elf . g code data ) ) {
        T _ → { ^ 0 }
        F e → { ( nurl_eprint `fuzz_gen: cannot write the program\n` ) ^ 1 }
    }
}

// tests/fuzz_gen.nu — a random RV64 program as a Linux ELF.
//
//   fuzz_gen SEED COUNT OUT        COUNT random instructions, written to OUT
//   fuzz_gen SEED COUNT OUT flow   about as many, in functions and loops
//   fuzz_gen SEED COUNT OUT wild   the same, but some write to their own code
//                                  and some run into a fault
//
// The program gives every register a random value, runs the instructions
// over a block of random data, writes its registers and the data to
// standard output and exits. What it prints is the hart's whole visible
// state, so two emulators agree on the program when they print the same.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `fuzz_core.nu`
$ `fuzz_flow.nu`

// `access` is what the code's own pages allow: R 4, W 2, X 1
@ elf Gen g ( Vec u ) data i access → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    ( bytes_push_u32_le o # u32 1179403647 ) ( bytes_push_u32_le o # u32 65794 )
    ( bytes_push_u64_le o # u64 0 )
    ( bytes_push_u16_le o # u16 2 ) ( bytes_push_u16_le o # u16 243 ) ( bytes_push_u32_le o # u32 1 )
    ( bytes_push_u64_le o # u64 ( code_at g ) ) ( bytes_push_u64_le o # u64 64 ) ( bytes_push_u64_le o # u64 0 )
    ( bytes_push_u32_le o # u32 5 )
    ( bytes_push_u16_le o # u16 64 ) ( bytes_push_u16_le o # u16 56 ) ( bytes_push_u16_le o # u16 2 )
    ( bytes_push_u16_le o # u16 0 ) ( bytes_push_u16_le o # u16 0 ) ( bytes_push_u16_le o # u16 0 )
    : i nc ( vec_len [u] . g code )
    : i nd ( vec_len [u] data )
    : i dat & + + 4096 nc 4095 -4096
    ( segment o access 4096 ( code_at g ) nc ) ( segment o 6 dat ( data_at g ) nd )
    ( pad o 4096 ) ( bytes_extend_bytes o . g code ) ( pad o dat ) ( bytes_extend_bytes o data )
    ^ o
}

@ segment ( Vec u ) o i flags i off i va i n → v {
    ( bytes_push_u32_le o # u32 1 ) ( bytes_push_u32_le o # u32 flags )
    ( bytes_push_u64_le o # u64 off ) ( bytes_push_u64_le o # u64 va ) ( bytes_push_u64_le o # u64 va )
    ( bytes_push_u64_le o # u64 n ) ( bytes_push_u64_le o # u64 n ) ( bytes_push_u64_le o # u64 4096 )
}

@ pad ( Vec u ) o i n → v { ~ < ( vec_len [u] o ) n { ( vec_push [u] o 0 ) } }

@ arg ( Vec String ) a i k → i { ^ ?? ( string_to_int ( vec_at [String] a k ) ) { T n → n F e → 0 } }

@ straight Gen g i count → v {
    ~ < ( vec_len [u] . g code ) * count 4 {
        ?? ( below g 12 ) {
            0 → { ( loop g ) }
            1 → { ( skip g ) }
            2 → { ( hop g ) }
            3 → { ( skip_c g ) }
            _ → { ( plain g ) }
        }
    }
}

@ main → i {
    : ( Vec String ) a ( env_args_list )
    ? < ( vec_len [String] a ) 4 { ( nurl_eprint `usage: fuzz_gen SEED COUNT OUT [flow|wild]\n` ) ^ 2 } {}
    : Gen g ( gen_new + * ( arg a 1 ) 7046029254386353131 88172645463325252 ( placed ( arg a 1 ) ) )

    // the data: the registers' first values, then random bytes
    : ( Vec u ) data ( vec_new [u] )
    : ~ i k 0
    ~ < k / DATA_SIZE 8 {
        ( bytes_push_u64_le data # u64 ? | < k 32 & > k 64 == & k 1 0 ( value g ) ( fp_value g ) )
        = k + k 1
    }

    ( load_const g 31 ( data_at g ) )
    = k 0
    ~ < k 32 { ( emit g ( encode OP_FLD k 31 0 + 256 * k 8 ) ) = k + k 1 }
    = k 1
    ~ < k 32 { ( emit g ( encode OP_LD k 31 0 * k 8 ) ) = k + k 1 }

    : i count ( arg a 2 )
    : b shaped > ( vec_len [String] a ) 4
    ? & shaped != 0 ( nurl_str_eq ( string_data ( vec_at [String] a 4 ) ) `wild` ) { ( vec_put [i] . g busy 1 1 ) } {}
    ? shaped { ( flow g count ) } { ( straight g count ) }

    // x5 is the program's own by now: it takes the data's address, and the
    // registers go to the data's start
    ( load_const g R_TMP ( data_at g ) )
    = k 1
    ~ < k 32 { ( emit g ( encode OP_SD 0 R_TMP k * k 8 ) ) = k + k 1 }
    = k 0
    ~ < k 32 { ( emit g ( encode OP_FSD 0 R_TMP k + 256 * k 8 ) ) = k + k 1 }
    ( emit g ( encode OP_CSRRS 7 0 0 3 ) )
    ( emit g ( encode OP_SD 0 R_TMP 7 0 ) )
    ( syscall3 g 64 1 ( data_at g ) DATA_SIZE )
    ( syscall3 g 93 0 0 0 )
    ?? ( write_file_bytes ( string_data ( vec_at [String] a 3 ) ) ( elf g data ? == ( vec_at [i] . g busy 1 ) 0 5 7 ) ) {
        T _ → { ^ 0 }
        F e → { ( nurl_eprint `fuzz_gen: cannot write the program\n` ) ^ 1 }
    }
}

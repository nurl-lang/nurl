// tests/emit_test.nu — the translator alone, on a program's own code.
//
//   emit_test PROGRAM
//
// Runs the program on the interpreter and translates from every address a
// jump leads to, without running what comes out. That needs nothing from
// the host, so it works under the sanitizers too, and on any processor.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `../src/linux.nu`

@ main → i {
    : ( Vec String ) argv ( env_args_list )
    ? < ( vec_len [String] argv ) 2 { ( nurl_eprint `usage: emit_test PROGRAM\n` ) ^ 2 } {}
    : ( Vec u ) file ?? ( read_file_bytes ( string_data ( vec_at [String] argv 1 ) ) ) { T bytes → bytes F e → { ^ 2 } }
    : Proc p ( proc_new ( machine_new 28 65536 ) \ i n ( Vec u ) out → i { 0 } \ i fd ( Vec u ) bytes → i { ( vec_len [u] bytes ) } )
    ( proc_deterministic p )
    ?? ( proc_load p ( slice_from_vec [u] file ) argv ( vec_new [String] ) ) { T _ → {} F _ → { ^ 2 } }
    : Machine m . p m
    // the addresses translated from, each once
    : ( Vec i ) seen ( vec_zeroed [i] 65536 )
    : ~ i regions 0
    : ~ i bytes 0
    ( hs . m hart H_LIMIT 2000000 )
    ( hs . m hart H_CNT 2000000 )
    ~ > ( hg . m hart H_CNT ) 0 {
        : i pc ( reg_pc m )
        : i cell & >> pc 1 65535
        ? != ( vec_at [i] seen cell ) pc {
            ( vec_put [i] seen cell pc )
            : ~ i bold 0
            ~ < bold 2 {
                : Region r ( region_find m pc != bold 0 F )
                ? >= ( rg_block_at r pc ) 0 {
                    : Em e ( emit_region r )
                    = regions + regions 1
                    = bytes + bytes ( em_here e )
                } {}
                = bold + bold 1
            }
        } {}
        ( interp_some m T )
        : i why ( hg . m hart H_STOP )
        ( hs . m hart H_STOP 0 )
        ? == why STOP_ECALL { ? ! ( proc_syscall p ) { break } {} } { ? != why 0 { break } {} }
    }
    ( nurl_println ( nurl_str_cat4 `emit_test: ` ( nurl_str_int regions ) ` regions, bytes of code: ` ( nurl_str_int bytes ) ) )
    ^ ? > regions 0 0 1
}

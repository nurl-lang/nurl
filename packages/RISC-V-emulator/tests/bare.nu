// tests/bare.nu — run a bare-metal test that says how it ended in `tohost`.
//
//   bare [--interpret | --eager] ELF [MAX_INSTRUCTIONS]
//
// The test runs on the "virt" board and starts in machine mode where the
// file says. It passes when it writes 1 to the word its symbol `tohost`
// names; any other number is 1 + twice the number of the check that failed, or
// a character to print. Exit status 0, 1, or 2 when it never says.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `../src/virt.nu`
$ `symbol.nu`

@ main → i {
    : ( Vec String ) a ( env_args_list )
    : b plain != 0 ( nurl_str_eq ( string_data ( vec_at [String] a 1 ) ) `--interpret` )
    : b eager != 0 ( nurl_str_eq ( string_data ( vec_at [String] a 1 ) ) `--eager` )
    : i first ? | plain eager 2 1
    : ( Vec u ) file ?? ( read_file_bytes ( string_data ( vec_at [String] a first ) ) ) { T x → x F _ → { ( nurl_eprint `bare: cannot read the file\n` ) ^ 2 } }
    : ( Slice u ) f ( slice_from_vec [u] file )
    : Machine m ( virt_new 128 \ ( Vec u ) text → v { ( nurl_print ( string_data ( string_from_vec ( vec_clone [u] text ) ) ) ) } \ → ( Vec u ) { ( vec_new [u] ) } )
    ? ! plain { ( machine_jit m ) } {}
    ? eager { ( jit_eager m 1 ) } {}
    : i start ?? ( elf_load_physical . m bus f ) { T x → x F e → { ( nurl_eprint ( elf_err_text e ) ) ^ 2 } }
    ( bus_settle m )
    ( reg_pc_set m start )
    : i at ( symbol f `tohost` )
    ? == at -1 { ( nurl_eprint `bare: no symbol tohost\n` ) ^ 2 } {}
    : ~ i left 50000000
    ? > ( vec_len [String] a ) + first 1 { ?? ( string_to_int ( vec_at [String] a + first 1 ) ) { T n → { = left n } F _ → {} } } {}
    ~ > left 0 {
        ( system_run m 10000 )
        = left - left 10000
        : i x ( bus_get . m bus at 8 )
        ? == x 1 { ^ 0 } {}
        // device 1, command 1 is a character for the console
        ? == >> x 48 257 {
            : String c ( string_new )
            ( string_push_char c & x 255 )
            ( nurl_print ( string_data c ) )
            ( bus_put . m bus at 8 0 )
            ( bus_settle m )
            continue
        } {}
        ? != x 0 { ( nurl_print `check ` ) ( nurl_print ( nurl_str_int >> x 1 ) ) ( nurl_print ` failed\n` ) ^ 1 } {}
    }
    ( nurl_print `never ended; pc ` ) ( nurl_print ( nurl_str_int ( reg_pc m ) ) ) ( nurl_print `\n` )
    ^ 2
}

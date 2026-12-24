// src/main.nu — riscv-emulator on the command line.
//
//   riscv-emulator [OPTION…] PROGRAM [ARG…]
//
//   --env NAME[=VAL]  give the program an environment variable, NAME alone
//                     with the value it has here (repeatable)
//   --dir DIR         let the program read what lies under DIR (repeatable)
//   --fuel N          stop after N instructions
//   --count           say how many instructions retired
//   --deterministic   clocks count instructions, random bytes come from a
//                     fixed seed
//   --interpret       translate nothing
//   --eager           translate everything the first time it is reached
//   --stats           say what was translated
//
//   riscv-emulator -M virt -kernel FILE …
//
// is a whole machine instead, with QEMU's options: see board_cli.nu.
//
// Runs a static RV64 Linux program. The exit status is the program's own;
// 128 + the signal Linux would have sent when it faults, 124 when the fuel
// runs out, 126 when the file cannot be loaded.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `linux.nu`
$ `host.nu`
$ `board_cli.nu`

: Options { i fuel b count b fixed b interpret b eager b stats i first ( Vec String ) env ( Vec String ) dirs }

@ usage → i {
    ( nurl_eprint `usage: riscv-emulator [--env NAME[=VALUE]] [--dir DIR] [--fuel N] [--count] [--deterministic] [--interpret] [--eager] [--stats] PROGRAM [ARG...]\n` )
    ^ 2
}

// The program's own arguments start at the first word that is not an
// option, so its options are never taken for ours. `first` is -1 on an
// error.
@ parse ( Vec String ) argv → Options {
    : ~ Options o @ Options { 9223372036854775807 F F F F F -1 ( vec_new [String] ) ( vec_new [String] ) }
    : ~ i k 1
    ~ < k ( vec_len [String] argv ) {
        : s a ( string_data ( vec_at [String] argv k ) )
        ? != 0 ( nurl_str_eq a `--count` ) { = . o count T = k + k 1 continue } {}
        ? != 0 ( nurl_str_eq a `--deterministic` ) { = . o fixed T = k + k 1 continue } {}
        ? != 0 ( nurl_str_eq a `--interpret` ) { = . o interpret T = k + k 1 continue } {}
        ? != 0 ( nurl_str_eq a `--eager` ) { = . o eager T = k + k 1 continue } {}
        ? != 0 ( nurl_str_eq a `--stats` ) { = . o stats T = k + k 1 continue } {}
        ? & != 0 ( nurl_str_eq a `--env` ) < + k 1 ( vec_len [String] argv ) {
            ( add_env . o env ( vec_at [String] argv + k 1 ) )
            = k + k 2
            continue
        } {}
        ? & != 0 ( nurl_str_eq a `--dir` ) < + k 1 ( vec_len [String] argv ) {
            ( vec_push [String] . o dirs ( string_clone ( vec_at [String] argv + k 1 ) ) )
            = k + k 2
            continue
        } {}
        ? & != 0 ( nurl_str_eq a `--fuel` ) < + k 1 ( vec_len [String] argv ) {
            ?? ( string_to_int ( vec_at [String] argv + k 1 ) ) { T n → { = . o fuel n } F e → { ^ o } }
            = k + k 2
            continue
        } {}
        ? != 0 ( nurl_str_starts a `--` ) { ^ o } {}
        = . o first k
        ^ o
    }
    ^ o
}

@ add_env ( Vec String ) env String spec → v {
    ? ( string_contains spec `=` ) { ( vec_push [String] env ( string_clone spec ) ) ^ v } {}
    ?? ( env_get ( string_data spec ) ) {
        T val → {
            : String e ( string_clone spec )
            ( string_push_str e `=` )
            ( string_append e val )
            ( vec_push [String] env e )
        }
        F _ → {}
    }
}

@ say s a s c → v { ( nurl_eprint ( nurl_str_cat4 `riscv-emulator: ` a c `\n` ) ) }

@ signal_of i cause → i {
    ^ ?? cause { 2 → 4 3 → 5 4 → 7 6 → 7 _ → 11 }
}

@ report Proc p ProcEnd e → i {
    ~ nr . p unknown { ( say `system call not implemented: ` ( nurl_str_int nr ) ) }
    ^ ?? e {
        Exited code → code
        Signalled sig → { ( say `the program ended on signal ` ( nurl_str_int sig ) ) + 128 sig }
        Faulted cause val pc → {
            : String t ( string_from `cause ` )
            ( string_push_int t cause )
            ( string_push_str t `, value 0x` ) ( string_append t ( hex val ) )
            ( string_push_str t `, pc 0x` ) ( string_append t ( hex pc ) )
            ( say `the program faulted: ` ( string_data t ) )
            + 128 ( signal_of cause )
        }
        OutOfFuel → { ( say `out of fuel` `` ) 124 }
        Unloadable err → { ( say `` ( elf_err_text err ) ) 126 }
    }
}

@ hex i x → String {
    : String t ( string_new )
    : ~ i at 60
    ~ & > at 0 == 0 & >> x at 15 { = at - at 4 }
    ~ >= at 0 {
        : i d & >> x at 15
        ( string_push_char t ? < d 10 + 48 d + 87 d )
        = at - at 4
    }
    ^ t
}

@ say_stats Machine m → v {
    ( say `regions translated: ` ( nurl_str_int ( jit_stat m J_REGIONS ) ) )
    ( say `bytes of code: ` ( nurl_str_int ( jit_stat m J_USED ) ) )
    ( say `returns to the runtime: ` ( nurl_str_int ( jit_stat m J_LEFT ) ) )
    ( say `code forgotten: ` ( nurl_str_int ( jit_stat m J_FLUSHES ) ) )
}

@ main → i {
    ( host_outlives_pipes )
    : ( Vec String ) argv ( env_args_list )
    ? ( is_board_command argv ) { ^ ( board_main argv ) } {}
    : Options o ( parse argv )
    ? < . o first 0 { ^ ( usage ) } {}
    : String prog ( string_clone ( vec_at [String] argv . o first ) )
    : ( Vec u ) file ?? ( read_file_bytes ( string_data prog ) ) {
        T bytes → bytes
        F e → { ( say `cannot read ` ( string_data prog ) ) ^ 126 }
    }
    : ( Vec String ) guest ( vec_new [String] )
    : ~ i k . o first
    ~ < k ( vec_len [String] argv ) { ( vec_push [String] guest ( string_clone ( vec_at [String] argv k ) ) ) = k + k 1 }
    : Proc p ( proc_new ( machine_new ( machine_user_bits ) 1048576 ) ( host_input ) ( host_output ) )
    ~ d . o dirs {
        ? ! ( proc_allow_dir p ( string_data d ) ) {
            ( say `no such directory: ` ( string_data d ) )
            ^ 126
        } {}
    }
    ? . o fixed { ( proc_deterministic p ) } {}
    ? ! . o interpret { ( machine_jit . p m ) } {}
    ? . o eager { ( jit_eager . p m 1 ) } {}
    : ProcEnd e ?? ( proc_load p ( slice_from_vec [u] file ) guest . o env ) {
        T _ → ( proc_run p . o fuel )
        F err → @ ProcEnd { Unloadable err }
    }
    ? . o count { ( say `instructions: ` ( nurl_str_int ( machine_retired . p m ) ) ) } {}
    ? . o stats { ( say_stats . p m ) } {}
    ^ ( report p e )
}

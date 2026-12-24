// tests/bare_lockstep.nu — a whole machine on both engines at once.
//
//   bare_lockstep ELF STEP [MAX_INSTRUCTIONS]
//
// Runs a bare-metal program or a kernel on the interpreter and on generated
// code, STEP instructions at a time, and compares everything a program can
// see: the registers, the control registers, how many instructions have
// retired, and now and then all of memory. Ends when the program writes to
// `tohost` or turns the machine off. Exit status 1 at the first difference, 2
// where the host cannot run generated code.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `../src/virt.nu`
$ `symbol.nu`

@ quiet i mb → Machine { ^ ( virt_new mb \ ( Vec u ) text → v {} \ → ( Vec u ) { ( vec_new [u] ) } ) }

@ say s a i x → v { ( nurl_print a ) ( nurl_print ( nurl_str_int x ) ) }

@ word_name i k → s {
    ^ ? < k 32 `x` ? & >= k H_F < k + H_F 32 `f` ? == k H_PC `pc ` ? == k H_FCSR `fcsr ` `hart word `
}

// the first word in which the harts differ, -1 for none
@ difference Machine a Machine c → i {
    : ~ i k 1
    ~ < k H_MTIMECMP {
        : b seen | | < k 32 & >= k H_F < k + H_F 32 | >= k H_PRIV | | == k H_PC == k H_FCSR | == k H_FS == k H_RETIRED
        ? & seen != ( hg . a hart k ) ( hg . c hart k ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// the first differing word of memory, -1 for none
@ memory_difference Machine a Machine c → i {
    : i n . . a bus size
    : ~ i at 0
    ~ < at n {
        ? != ( win_ld8s . . a bus win at ) ( win_ld8s . . c bus win at ) { ^ + . . a bus base at } {}
        = at + at 8
    }
    ^ -1
}

@ main → i {
    : ( Vec String ) a ( env_args_list )
    ? < ( vec_len [String] a ) 3 { ( nurl_eprint `usage: bare_lockstep ELF STEP [MAX]\n` ) ^ 1 } {}
    : ( Vec u ) file ?? ( read_file_bytes ( string_data ( vec_at [String] a 1 ) ) ) { T x → x F _ → { ( nurl_eprint `cannot read the file\n` ) ^ 2 } }
    : i step ?? ( string_to_int ( vec_at [String] a 2 ) ) { T n → ? < n 1 1 n F _ → 1 }
    : ~ i left 20000000
    ? > ( vec_len [String] a ) 3 { ?? ( string_to_int ( vec_at [String] a 3 ) ) { T n → { = left n } F _ → {} } } {}
    : Machine m ( quiet 64 )
    : Machine o ( quiet 64 )
    ? ! ( machine_jit m ) { ( nurl_print `no generated code on this host\n` ) ^ 0 } {}
    ( jit_eager m 1 )
    : ( Vec u ) none ( vec_new [u] )
    : i at ( symbol ( slice_from_vec [u] file ) `tohost` )
    // a program that starts where firmware would be is its own firmware
    : b bare < ( le ( slice_from_vec [u] file ) 24 8 ) + RAM_BASE KERNEL_OFFSET
    ?? ( virt_boot m file none `wallclock=1` bare ) { T _ → {} F e → { ( nurl_eprint ( boot_err_text e ) ) ^ 1 } }
    ?? ( virt_boot o file none `wallclock=1` bare ) { T _ → {} F _ → { ^ 2 } }
    : ~ i rounds 0
    ~ > left 0 {
        : i pc ( reg_pc o )
        : SystemEnd e1 ( system_run m step )
        : SystemEnd e2 ( system_run o step )
        : i k ( difference m o )
        = rounds + rounds 1
        : i w ? | >= k 0 == % rounds 4096 0 ( memory_difference m o ) -1
        ? | >= k 0 >= w 0 {
            ( say `differs after the ` step ) ( say ` instructions from ` pc ) ( say `, ` ( machine_retired o ) ) ( nurl_print ` retired: ` )
            ? >= k 0 { ( say ( word_name k ) ? < k H_F k ? < k + H_F 32 - k H_F k ) ( say ` generated ` ( hg . m hart k ) ) ( say `, interpreted ` ( hg . o hart k ) ) } {}
            ? >= w 0 { ( say `, memory at ` w ) } {}
            ( nurl_print `\n` )
            ^ 1
        } {}
        : b off ?? e2 { Spent → F _ → T }
        ? | off & != at -1 != ( bus_get . o bus at 8 ) 0 { = left 0 } { = left - left step }
    }
    : i w ( memory_difference m o )
    ? >= w 0 { ( say `memory differs at ` w ) ( nurl_print `\n` ) ^ 1 } {}
    ( say `agree over ` ( machine_retired o ) ) ( say ` instructions, regions ` ( jit_stat m J_REGIONS ) ) ( nurl_print `\n` )
    ^ 0
}

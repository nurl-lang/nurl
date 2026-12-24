// tests/lockstep.nu — generated code against the interpreter.
//
//   lockstep PROGRAM [SEED [STEP [HOT [MOST]]]]
//
// Two machines run the same program, one on generated code and one on the
// interpreter alone, for the same number of instructions at a time (1 to
// STEP of them, drawn from SEED). What is jumped to is translated the HOTth
// time, at once unless told otherwise. After each stretch their registers
// must be the same, and at the end, or after MOST instructions, their memory.
// Exit status 1 when they part.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `../src/linux.nu`
$ `../src/host.nu`
$ `check.nu`

@ load ( Vec u ) file s name b jit → Proc {
    : Proc p ( proc_new ( machine_new ( machine_user_bits ) 1048576 ) ( host_input ) ( host_output ) )
    ( proc_deterministic p )
    ? jit { ? ! ( machine_jit . p m ) { ( nurl_eprint `lockstep: no generated code on this host\n` ) ( nurl_exit 2 ) } {} } {}
    : ( Vec String ) argv ( vec_new [String] )
    ( vec_push [String] argv ( string_from name ) )
    ?? ( proc_load p ( slice_from_vec [u] file ) argv ( vec_new [String] ) ) {
        T _ → {}
        F _ → { ( nurl_eprint `lockstep: the program does not load\n` ) ( nurl_exit 2 ) }
    }
    ^ p
}

@ hex16 i x → String {
    : String t ( string_new )
    : ~ i at 60
    ~ >= at 0 {
        : i d & >> x at 15
        ( string_push_char t ? < d 10 + 48 d + 87 d )
        = at - at 4
    }
    ^ t
}

@ say_diff s what i k i got i want → v {
    ( nurl_eprint ( nurl_str_cat3 `  ` what ( nurl_str_int k ) ) )
    ( nurl_eprint ( nurl_str_cat3 ` is ` ( string_data ( hex16 got ) ) ` in generated code, ` ) )
    ( nurl_eprint ( nurl_str_cat3 `` ( string_data ( hex16 want ) ) ` in the interpreter\n` ) )
}

@ same_state Machine a Machine c → b {
    : ~ b ok == ( reg_pc a ) ( reg_pc c )
    ? ! ok { ( say_diff `pc` 0 ( reg_pc a ) ( reg_pc c ) ) } {}
    : ~ i k 0
    ~ < k 32 {
        ? != ( reg_get a k ) ( reg_get c k ) { = ok F ( say_diff `x` k ( reg_get a k ) ( reg_get c k ) ) } {}
        ? != ( freg_get a k ) ( freg_get c k ) { = ok F ( say_diff `f` k ( freg_get a k ) ( freg_get c k ) ) } {}
        = k + k 1
    }
    ? != ( fcsr_get a ) ( fcsr_get c ) { = ok F ( say_diff `fcsr` 0 ( fcsr_get a ) ( fcsr_get c ) ) } {}
    ? != ( machine_retired a ) ( machine_retired c ) { = ok F ( say_diff `retired` 0 ( machine_retired a ) ( machine_retired c ) ) } {}
    ^ ok
}

// How a stretch ended, as numbers: the way, and what belongs to it. A fault
// has its cause, the address or instruction it is about, and its place.
@ end_words ProcEnd e → ( Vec i ) {
    ^ ?? e {
        Exited n → ( vec4 0 n 0 0 )
        Signalled n → ( vec4 1 n 0 0 )
        Faulted cause value pc → ( vec4 2 cause value pc )
        OutOfFuel → ( vec4 3 0 0 0 )
        Unloadable _ → ( vec4 4 0 0 0 )
    }
}

@ same_end ProcEnd x ProcEnd y → b {
    : ( Vec i ) a ( end_words x )
    : ( Vec i ) c ( end_words y )
    : ~ b ok T
    : ~ i k 0
    ~ < k 4 {
        ? != ( vec_at [i] a k ) ( vec_at [i] c k ) { = ok F ( say_diff `the end, word` k ( vec_at [i] a k ) ( vec_at [i] c k ) ) } {}
        = k + k 1
    }
    ^ ok
}

// The pages that are mapped, and what is in them. The programs of the fuzzer
// live at a few places; when all that is mapped has been seen there, the rest
// of 2^26 pages need not be looked at.
@ same_memory Machine a Machine c → b {
    ? != ( ctl a M_MAPPED ) ( ctl c M_MAPPED ) { ( say_diff `pages mapped` 0 ( ctl a M_MAPPED ) ( ctl c M_MAPPED ) ) ^ F } {}
    : i all << 1 - ( ctl a M_BITS ) PAGE_LOG2
    : i near 8192
    : ~ i seen 0
    : ~ i k 0
    ~ < k 4 {
        : i from ?? k { 0 → 0 1 → 524288 2 → 33554432 _ → - all near }
        ? <= + from near all {
            : i n ( __same_pages a c from + from near )
            ? < n 0 { ^ F } {}
            = seen + seen n
        } {}
        = k + k 1
    }
    ? == seen ( ctl a M_MAPPED ) { ^ T } {}
    ^ >= ( __same_pages a c 0 all ) 0
}

// how many of the pages [from, to) are mapped, -1 when the machines differ
// in one
@ __same_pages Machine a Machine c i from i to → i {
    : ~ i mapped 0
    : ~ i pg from
    ~ < pg to {
        : i pa & ( cg . a pages pg ) 15
        ? != pa & ( cg . c pages pg ) 15 { ( say_diff `permissions of page` pg pa & ( cg . c pages pg ) 15 ) ^ -1 } {}
        ? != 0 & pa PG_MAP { = mapped + mapped 1 } {}
        ? != 0 & pa PG_R {
            : ~ i o 0
            ~ < o PAGE_SIZE {
                : i at + << pg PAGE_LOG2 o
                : i x ( win_ld8s . . a bus win at )
                : i y ( win_ld8s . . c bus win at )
                ? != x y { ( say_diff `memory at` at x y ) ^ -1 } {}
                = o + o 8
            }
        } {}
        = pg + pg 1
    }
    ^ mapped
}

@ main → i {
    : ( Vec String ) argv ( env_args_list )
    ? < ( vec_len [String] argv ) 2 { ( nurl_eprint `usage: lockstep PROGRAM [SEED [STEP [HOT [MOST]]]]\n` ) ^ 2 } {}
    : s name ( string_data ( vec_at [String] argv 1 ) )
    : ( Vec u ) file ?? ( read_file_bytes name ) { T bytes → bytes F e → { ^ 2 } }
    : i most ? > ( vec_len [String] argv ) 5 ?? ( string_to_int ( vec_at [String] argv 5 ) ) { T n → n F _ → 0 } 9223372036854775807
    : i hot ? > ( vec_len [String] argv ) 4 ?? ( string_to_int ( vec_at [String] argv 4 ) ) { T n → n F _ → 1 } 1
    : ~ i seed ? > ( vec_len [String] argv ) 2 ?? ( string_to_int ( vec_at [String] argv 2 ) ) { T n → n F _ → 1 } 1
    : i step ? > ( vec_len [String] argv ) 3 ?? ( string_to_int ( vec_at [String] argv 3 ) ) { T n → n F _ → 1000 } 100000
    : Proc a ( load file name T )
    : Proc c ( load file name F )
    ( jit_eager . a m hot )
    : ~ i before 0
    ~ T {
        = seed ^^ seed << seed 13
        = seed ^^ seed & >> seed 7 144115188075855871
        = seed ^^ seed << seed 17
        : i n + 1 % & seed 1152921504606846975 step
        : ProcEnd x ( proc_run a n )
        : ProcEnd y ( proc_run c n )
        ? | ! ( same_end x y ) ! ( same_state . a m . c m ) {
            ( nurl_eprint ( nurl_str_cat4 `lockstep: they part between instruction ` ( nurl_str_int before ) ` and ` ( nurl_str_int ( machine_retired . c m ) ) ) )
            ( nurl_eprint `\n` )
            ^ 1
        } {}
        = before ( machine_retired . c m )
        : b more ?? x { OutOfFuel → T _ → F }
        ? | ! more > before most { break } {}
    }
    ? ! ( same_memory . a m . c m ) { ^ 1 } {}
    ( nurl_eprint ( nurl_str_cat4 `lockstep: ` ( nurl_str_int before ) ` instructions agree, regions translated: ` ( nurl_str_int ( jit_stat . a m J_REGIONS ) ) ) )
    ( nurl_eprint `\n` )
    ^ 0
}

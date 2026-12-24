// packages/nwasm/tests/stack_test.nu — guest recursion without end is a trap
// on every stack a guest can run on: the main thread's, another thread's, a
// fiber's (tests/wat/stack.wat). run.sh runs it again under small stack
// limits. Run from the package root:
//   NURL_STDLIB=<repo> ../../nurl.sh tests/stack_test.nu /tmp/sk && /tmp/sk

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/ext/env.nu`
$ `src/module.nu`
$ `src/interp.nu`

@ wasm_stack → s { ^ `0061736d0100000001160460000060057e7e7e7e7e017e60017e017e6000017e03100f0000000100010002000000000000030404017000020503010001073407046e6f6e650008066d757475616c000904696e6430000a0467726f77000b0466697665000c04696e6435000d04646f776e000e0908010041000b0204050ac1010f0600100010000b0600100210020b0600100110010b1d0020002001200220032004100320007c20017c20027c20037c20047c0b0c00410011000041001100000b200020002001200220032004410111010020007c20017c20027c20037c20047c0b0b00410040001a100610060b1500200050047e420005200042017d100720007c0b0b040010000b040010010b040010040b040010060b0f004201420242034204420510031a0b0f004201420242034204420510051a0b080042b0ea0110070b0042046e616d6501300800046e6f6e6501046576656e02036f64640304666976650404696e64300504696e6435060467726f770704646f776e0409020002743001027435` }

: Got { ( Vec u ) msg i top }

// the trap message (empty: none) and the top of the value stack
@ call s export → Got {
    ?? ( bytes_from_hex ( wasm_stack ) ) {
        T bytes → {
            : Module m ( module_decode bytes )
            : i fidx ( module_export_func m export )
            ? & ( module_ok m ) >= fidx 0 {
                : Interp it ( interp_new m )
                ( interp_run_start it )
                ( exec_func it fidx )
                ? ( interp_trapped it ) { ^ @ Got { ( interp_trapmsg it ) 0 } } {}
                : i n ( interp_stack_len it )
                ^ @ Got { ( vec_new [u] ) ? > n 0 ( interp_stack_at it - n 1 ) 0 }
            } {}
        }
        F → {}
    }
    ^ @ Got { ( vec_new [u] ) -1 }
}

// how many exports did not do what they must, on this stack
@ all s place → i {
    : ~ i bad 0
    : ( Vec s ) names ( vec_new [s] )
    ( vec_push [s] names `none` ) ( vec_push [s] names `mutual` ) ( vec_push [s] names `ind0` )
    ( vec_push [s] names `grow` ) ( vec_push [s] names `five` ) ( vec_push [s] names `ind5` )
    : ~ i k 0
    ~ < k ( vec_len [s] names ) {
        : s name ( vec_at [s] names k )
        : Got g ( call name )
        : String msg ( bytes_to_str . g msg )
        : b ok ( string_starts_with msg `call stack exhausted\n` )
        ? ! ok { = bad + bad 1 ( nurl_print place ) ( nurl_print `: ` ) ( nurl_print name ) ( nurl_print `: ` ) ( nurl_println ( string_data msg ) ) } {}
        = k + k 1
    }
    : Got g ( call `down` )
    ? != . g top 450015000 { = bad + bad 1 ( nurl_print place ) ( nurl_print `: down: ` ) ( nurl_println_int . g top ) } {}
    ^ bad
}

@ main → i {
    ?? ( env_get `NURL_NWASM_JIT` ) { T jv → { ? == 0 ( nurl_str_eq ( string_data jv ) `0` ) { ( interp_enable_jit ) } {} } F → { ( interp_enable_jit ) } }
    ?? ( env_get `NURL_NWASM_TIER` ) { T nv → { ( interp_tier ( nurl_str_to_int ( string_data nv ) ) ) } F → { ( interp_tier 0 ) } }
    ?? ( env_get `NURL_NWASM_PIN` ) { T pv → { ? != 0 ( nurl_str_eq ( string_data pv ) `0` ) { ( interp_disable_pin ) } {} } F → {} }
    ?? ( env_get `NURL_NWASM_RJIT` ) { T rv → { ? != 0 ( nurl_str_eq ( string_data rv ) `0` ) { ( interp_disable_rjit ) } {} } F → {} }
    ?? ( env_get `NURL_NWASM_BMI2` ) { T bv → { ? != 0 ( nurl_str_eq ( string_data bv ) `0` ) { ( interp_disable_bmi2 ) } {} } F → {} }
    ?? ( env_get `NURL_NWASM_GUARD` ) { T gv → { ? != 0 ( nurl_str_eq ( string_data gv ) `0` ) { ( interp_disable_guard ) } {} } F → {} }
    : ~ i bad ( all `main thread` )
    : Atomic other ( atomic_new 0 )
    ?? ( thread_spawn \ → v { : i _a ( atomic_add other ( all `thread` ) ) } ) {
        T t → { : i _j ( thread_join t ) }
        F _ → { = bad + bad 1 }
    }
    : Fiber f ( spawn_joinable \ → v { : i _a ( atomic_add other ( all `fiber` ) ) } )
    ( fiber_join f )
    ( runtime_shutdown )
    = bad + bad ( atomic_load other )
    // the main thread's own limit is untouched by the others'
    = bad + bad ( all `main thread again` )
    ? == bad 0 { ( nurl_print `all stack tests passed\n` ) } {}
    ^ ? > bad 0 1 0
}

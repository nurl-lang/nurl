// packages/nwasm/tests/float_test.nu — offline tests for f32/f64 ops and
// int↔float conversions. Args/results are passed as IEEE-754 bit patterns
// (via std/floatbits) so checks are exact; the expected bit constants are
// cross-checked against struct.pack and the reference wasmtime.
//   NURL_STDLIB=<repo> ../../nurl.sh tests/float_test.nu /tmp/ft && /tmp/ft

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/env.nu`
$ `src/module.nu`
$ `src/interp.nu`

@ wasm_fadd → s { ^ `0061736d0100000001070160027c7c017c03020100070801046661646400000a0901070020002001a00b` }

@ wasm_fmul → s { ^ `0061736d0100000001070160027c7c017c0302010007080104666d756c00000a0901070020002001a20b` }

@ wasm_fsqrt → s { ^ `0061736d0100000001060160017c017c0302010007090105667371727400000a0701050020009f0b` }

@ wasm_f2i → s { ^ `0061736d0100000001060160017c017f030201000707010366326900000a070105002000aa0b` }

@ wasm_i2f → s { ^ `0061736d0100000001060160017f017c030201000707010369326600000a070105002000b70b` }

@ ev s hex s export ( Vec i ) args → i {
    : !( Vec u ) ParseErr dr ( bytes_from_hex hex )
    : ~ i r -999999
    ?? dr {
        T bytes → {
            : Module m ( module_decode bytes )
            ? ( module_ok m ) {
                : i fidx ( module_export_func m export )
                ? >= fidx 0 {
                    : Interp it ( interp_new m )
                    : i na ( vec_len [i] args )
                    : ~ i k 0
                    ~ < k na { ( interp_stack_push it ?? ( vec_get [i] args k ) { T x → x F → 0 } ) = k + k 1 }
                    ( exec_func it fidx )
                    ? ! ( interp_trapped it ) {
                        : i n ( interp_stack_len it )
                        ? > n 0 { = r ( interp_stack_at it - n 1 ) } {}
                    } {}
                } {}
            } {}
        }
        F → {}
    }
    ^ r
}

@ run1 s hex s export i x → i {
    : ( Vec i ) a ( vec_new [i] ) ( vec_push [i] a x ) : i r ( ev hex export a ) ^ r
}

@ run2 s hex s export i x i y → i {
    : ( Vec i ) a ( vec_new [i] ) ( vec_push [i] a x ) ( vec_push [i] a y ) : i r ( ev hex export a ) ^ r
}

@ pi s label i a i b → v {
    ( nurl_print label ) ( nurl_println_int a )
    ( nurl_print ? == a b ` == ` ` != ` ) ( nurl_println_int b )
}

@ main → i {
    // Mirror the CLI's engine-mode switches so the suite exercises the
    // same tier the user runs: JIT on by default, NURL_NWASM_JIT=0 keeps
    // the pure interpreter, PIN=0 unpins, GUARD=0 keeps bounds checks.
    ?? ( env_get `NURL_NWASM_JIT` ) { T jv → { ? == 0 ( nurl_str_eq ( string_data jv ) `0` ) { ( interp_enable_jit ) } {} } F → { ( interp_enable_jit ) } }
    ?? ( env_get `NURL_NWASM_TIER` ) { T nv → { ( interp_tier ( nurl_str_to_int ( string_data nv ) ) ) } F → { ( interp_tier 0 ) } }
    ?? ( env_get `NURL_NWASM_PIN` ) { T pv → { ? != 0 ( nurl_str_eq ( string_data pv ) `0` ) { ( interp_disable_pin ) } {} } F → {} }
    ?? ( env_get `NURL_NWASM_RJIT` ) { T rv → { ? != 0 ( nurl_str_eq ( string_data rv ) `0` ) { ( interp_disable_rjit ) } {} } F → {} }
    ?? ( env_get `NURL_NWASM_BMI2` ) { T bv → { ? != 0 ( nurl_str_eq ( string_data bv ) `0` ) { ( interp_disable_bmi2 ) } {} } F → {} }
    ?? ( env_get `NURL_NWASM_GUARD` ) { T gv → { ? != 0 ( nurl_str_eq ( string_data gv ) `0` ) { ( interp_disable_guard ) } {} } F → {} }
    // bit patterns: 1.5, 2.25, 3.75, 3.375, 2.0, sqrt2, 7.9, 7.0
    // f64.add(1.5, 2.25) → 3.75
    ( pi `fadd 1.5+2.25:  ` ( run2 ( wasm_fadd ) `fadd` 4609434218613702656 4612248968380809216 ) 4615626668101337088 )
    // f64.mul(1.5, 2.25) → 3.375
    ( pi `fmul 1.5*2.25:  ` ( run2 ( wasm_fmul ) `fmul` 4609434218613702656 4612248968380809216 ) 4614782243171205120 )
    // f64.sqrt(2.0) → 1.41421356…
    ( pi `fsqrt 2.0:      ` ( run1 ( wasm_fsqrt ) `fsqrt` 4611686018427387904 ) 4609047870845172685 )
    // i32.trunc_f64_s(7.9) → 7
    ( pi `f2i 7.9:        ` ( run1 ( wasm_f2i ) `f2i` 4620580627691444634 ) 7 )
    // f64.convert_i32_s(7) → 7.0
    ( pi `i2f 7:          ` ( run1 ( wasm_i2f ) `i2f` 7 ) 4619567317775286272 )
    ^ 0
}

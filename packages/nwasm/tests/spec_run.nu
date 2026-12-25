// packages/nwasm/tests/spec_run.nu — runs one file of the official
// WebAssembly test suite, as tests/spec.py writes it out:
//
//   M <line> <module.wasm>                         instantiate; it is the module from here on
//   I <line> <module.wasm>                         must not decode, or not validate
//   U <line> <module.wasm>                         must fail to instantiate
//   R <line> <export, hex> <args> = <results>      must return these
//   A <line> <export, hex> <args> =                must return; what does not matter
//   T <line> <export, hex> <args> = <message, hex> must trap; the message begins so (a|b: or so)
//
// A value is <type>:<bits, decimal>; a result may be f32:c / f32:a (a canonical
// or arithmetic NaN), f64 likewise. A v128 is two: i64s, f64s or p:<f32>:<f32>,
// the low half first. The engine is
// chosen by the environment, as nwasm's own (NURL_NWASM_JIT=0, …).
// Prints each assertion that fails and, last, `<passed> <failed>`.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `src/module.nu`
$ `src/interp.nu`
$ `src/validate.nu`

@ unhex String h → String {
    : String out ( string_new )
    : ~ i k 0
    ~ < + k 1 ( string_len h ) {
        : i a ( string_get h k )
        : i b ( string_get h + k 1 )
        : i x ? > a 57 - a 87 - a 48
        : i y ? > b 57 - b 87 - b 48
        ( string_push_char out | << x 4 y )
        = k + k 2
    }
    ^ out
}

@ word ( Vec String ) ws i k → String { ^ ?? ( vec_get [String] ws k ) { T w → w F → ( string_new ) } }

@ text ( Vec u ) b → String { ^ ( bytes_to_str b ) }

// does the i64 cell `got` hold the expected value `want`?
@ matches String want i got → b {
    : ( Vec String ) p ( string_split want `:` )
    : String ty ( word p 0 )
    : String val ( word p 1 )
    ? ( string_starts_with ty `p` ) {  // two f32 lanes
        : ~ String lo ( string_from `f32:` )
        : ~ String hi ( string_from `f32:` )
        ( string_push_str lo ( string_data val ) )
        ( string_push_str hi ( string_data ( word p 2 ) ) )
        ^ & ( matches lo & got 4294967295 ) ( matches hi & >> got 32 4294967295 )
    } {}
    : b w32 | ( string_starts_with ty `i32` ) ( string_starts_with ty `f32` )
    : i g ? w32 & got 4294967295 got
    ? ( string_starts_with val `c` ) { ^ ? w32 == & g 2147483647 2143289344 == & g 9223372036854775807 9221120237041090560 } {}
    ? ( string_starts_with val `a` ) { ^ ? w32 == & g 2143289344 2143289344 == & g 9221120237041090560 9221120237041090560 } {}
    : i v ( nurl_str_to_int ( string_data val ) )
    ^ == g ? w32 & v 4294967295 v
}

@ push_arg Interp it String a → v {
    : ( Vec String ) p ( string_split a `:` )
    : i v ( nurl_str_to_int ( string_data ( word p 1 ) ) )
    ( interp_stack_push it ? ( string_starts_with a `i32` ) - ^^ & v 4294967295 2147483648 2147483648 v )
}

@ env_off s name → b { ^ ?? ( env_get name ) { T v → != 0 ( nurl_str_eq ( string_data v ) `0` ) F → F } }

@ main → i {
    ? ! ( env_off `NURL_NWASM_JIT` ) { ( interp_enable_jit ) } {}
    ( interp_tier ?? ( env_get `NURL_NWASM_TIER` ) { T v → ( nurl_str_to_int ( string_data v ) ) F → 0 } )
    ? ( env_off `NURL_NWASM_RJIT` ) { ( interp_disable_rjit ) } {}
    ? ( env_off `NURL_NWASM_PIN` ) { ( interp_disable_pin ) } {}
    ? ( env_off `NURL_NWASM_BMI2` ) { ( interp_disable_bmi2 ) } {}
    ? ( env_off `NURL_NWASM_GUARD` ) { ( interp_disable_guard ) } {}
    : String script ?? ( read_file ( string_data ( env_arg 1 ) ) ) { T t → t F _ → { ( nurl_eprintln `spec_run: cannot read the script` ) ^ 2 } }
    : ( Vec String ) lines ( string_split script `\n` )
    : ~ i good 0
    : ~ i bad 0
    : ~ Module m ( module_decode ( vec_new [u] ) )
    : ~ Interp it ( interp_new m )
    : ~ i li 0
    ~ < li ( vec_len [String] lines ) {
        : ( Vec String ) ws ( string_split ( vec_at [String] lines li ) ` ` )
        : String kind ( word ws 0 )
        : String why ( string_new )
        ? ( string_starts_with kind `M` ) {
            ?? ( read_file_bytes ( string_data ( word ws 2 ) ) ) {
                F _ → { ( string_push_str why `cannot read the module` ) }
                T b → {
                    = m ( module_decode b )
                    : String e ? ( module_ok m ) ( module_validate m ) ( text ( module_err m ) )
                    ( string_push_str why ( string_data e ) )
                    ? == 0 ( string_len why ) {
                        = it ( interp_new m )
                        ( interp_run_start it )
                        ? ( interp_trapped it ) { ( string_push_str why ( string_data ( text ( interp_trapmsg it ) ) ) ) } {}
                    } {}
                }
            }
        } {}
        ? | ( string_starts_with kind `I` ) ( string_starts_with kind `U` ) {
            ?? ( read_file_bytes ( string_data ( word ws 2 ) ) ) {
                F _ → { ( string_push_str why `cannot read the module` ) }
                T b → {
                    : Module x ( module_decode b )
                    : ~ b refused ! ( module_ok x )
                    ? ! refused { = refused > ( string_len ( module_validate x ) ) 0 } {}
                    ? & ! refused ( string_starts_with kind `U` ) {
                        : Interp xi ( interp_new x )
                        ( interp_run_start xi )
                        = refused ( interp_trapped xi )
                    } {}
                    ? refused {} { ( string_push_str why `accepted` ) }
                }
            }
        } {}
        ? | | ( string_starts_with kind `R` ) ( string_starts_with kind `T` ) ( string_starts_with kind `A` ) {
            : String name ( unhex ( word ws 2 ) )
            : i fx ( module_export_func m ( string_data name ) )
            : ~ i k 3
            ~ & < k ( vec_len [String] ws ) ! ( string_eq ( vec_at [String] ws k ) ( string_from `=` ) ) {
                ( push_arg it ( vec_at [String] ws k ) )
                = k + k 1
            }
            = k + k 1
            ? < fx 0 { ( string_push_str why `no such export` ) } { ( exec_func it fx ) }
            : String trap ? ( interp_trapped it ) ( text ( interp_trapmsg it ) ) ( string_new )
            : i n ( interp_stack_len it )
            ? ( string_starts_with kind `T` ) {
                : String want ( unhex ( word ws k ) )
                : ( Vec String ) any ( string_split want `|` )  // (the engines word some traps differently)
                : ~ b named F
                : ~ i w 0
                ~ < w ( vec_len [String] any ) { ? ( string_starts_with trap ( string_data ( vec_at [String] any w ) ) ) { = named T } {} = w + w 1 }
                ? named {} {
                    ( string_push_str why `trap '` ) ( string_push_str why ( string_data trap ) ) ( string_push_str why `' for '` )
                    ( string_push_str why ( string_data want ) ) ( string_push_str why `'` )
                }
            } {
                : i want - ( vec_len [String] ws ) k
                ( string_push_str why ( string_data trap ) )
                ? & & == 0 ( string_len why ) != n want ( string_starts_with kind `R` ) { ( string_push_str why `another number of results` ) } {}
                : ~ i j 0
                ~ & == 0 ( string_len why ) < j want {
                    : String w ( vec_at [String] ws + k j )
                    ? ( matches w ( interp_stack_at it j ) ) {} {
                        ( string_push_str why `result ` ) ( string_push_int why ( interp_stack_at it j ) )
                        ( string_push_str why ` for ` ) ( string_push_str why ( string_data w ) )
                    }
                    = j + j 1
                }
            }
            ( interp_reset it )
        } {}
        ? > ( string_len kind ) 0 {
            ? == 0 ( string_len why ) { = good + good 1 } {
                = bad + bad 1
                ( nurl_print `line ` ) ( nurl_print ( string_data ( word ws 1 ) ) ) ( nurl_print ` ` ) ( nurl_print ( string_data kind ) )
                ( nurl_print `: ` ) ( nurl_println ( string_data why ) )
            }
        } {}
        = li + li 1
    }
    ( nurl_print ( nurl_str_int good ) ) ( nurl_print ` ` ) ( nurl_println ( nurl_str_int bad ) )
    ^ ? > bad 0 1 0
}

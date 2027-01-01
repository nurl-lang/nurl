// nurl-cert — memory-safety certificates for NURL programs (AGORA-1019).
//
//   nurl-cert certify prog.nu [--out prog.cert] [--profile kernel|fast]
//                             [--binary prog]
//   nurl-cert verify prog.cert [--binary prog]
//   nurl-cert translate prog.core
//   nurl-cert coverage DIR
//   nurl-cert report prog.cert [--out FILE] [--graph FILE]
//
// `certify` turns a program into a bundle whose Claims.lean states, about
// the program's own term, that it never gets stuck (M.safe) and that it
// releases everything it allocates, a panic's unwinding included
// (M.leak), each proved from formal/'s theorems with the checker's verdict
// decided by the Lean kernel. `verify` checks a bundle again without
// nurlc. `translate` prints the Lean term of a core IR (`nurlc
// --emit-core`). `coverage` prints the
// coverage table (Markdown) of the bundles DIR/*.cert: programs by verdict,
// own functions by status, and why the unsupported ones are (AGORA-1015).
// docs/dev/CERTIFICATE.md describes the bundle.
//
// Exit codes: certify 0 accepted, each M claim proved, assumed or (under fast) validated ·
// 1 an error · 2 unsupported by the translation · 3 refused by the
// checker; verify 0 verified · 1 a check failed · 2 usage or no bundle;
// translate 0 translated · 1 a core IR it cannot read · 2 unsupported;
// coverage 0 printed · 1 DIR cannot be listed.
// report 0 written · 1 a bundle it cannot read or write.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/args.nu`
$ `stdlib/ext/env.nu`
$ `util.nu`
$ `certify.nu`
$ `verify.nu`
$ `words.nu`
$ `coverage.nu`
$ `report.nu`
$ `tv.nu`
$ `interp.nu`
$ `fmodel.nu`
$ `panics.nu`

@ __usage → v {
    ( nurl_print `nurl-cert — memory-safety certificates for NURL programs\n\n` )
    ( nurl_print `Usage:\n` )
    ( nurl_print `  nurl-cert certify <prog.nu> [options]   write the certificate bundle\n` )
    ( nurl_print `  nurl-cert verify <prog.cert> [options]  check a bundle again (no nurlc needed)\n` )
    ( nurl_print `  nurl-cert translate <prog.core>         print the Lean term of a core IR (nurlc --emit-core)\n` )
    ( nurl_print `  nurl-cert words <prog.core>             print the core IR as Lean data (C.Elab.IR)\n` )
    ( nurl_print `  nurl-cert coverage <dir>                the coverage table of the bundles dir/*.cert (Markdown)\n` )
    ( nurl_print `  nurl-cert report <prog.cert> [options]  the review document of a bundle (report.md + graph.json, AGORA-1012)\n` )
    ( nurl_print `  nurl-cert tv <prog.ll> [options]        validate LLVM drops and extract D.FnCFG (Phase D)\n` )
    ( nurl_print `  nurl-cert tvir <prog.core> <prog.g.ll>  list never-moved bindings and temporaries from core IR\n` )
    ( nurl_print `  nurl-cert panics <prog.core> [<answers>] the places it can stop with an error (F.defined, step 1);\n` )
    ( nurl_print `                   <answers>: nurlc --may-panic= on the names --foreign prints\n` )
    ( nurl_print `  nurl-cert interp <prog.vcore>           run main of a values IR (nurlc --emit-core=values):\n` )
    ( nurl_print `                   what it prints, and its status\n` )
    ( nurl_print `  nurl-cert fmodel <prog.vcore>           print the functional model (Lean) of a values IR\n` )
    ( nurl_print `                   (nurlc --emit-core=values)\n\n` )
    ( nurl_print `Options:\n` )
    ( nurl_print `  --out DIR        the bundle (default <prog>.cert)\n` )
    ( nurl_print `  --graph FILE     report: write graph.json, the architecture map's data\n` )
    ( nurl_print `  --profile P      kernel (default: the Lean kernel decides, standard axioms only)\n` )
    ( nurl_print `                   or fast (compiled code decides; claims are 'validated')\n` )
    ( nurl_print `  --binary FILE    certify: record its hash; verify: check it is that binary\n` )
    ( nurl_print `  --model          certify: state F.model too, the program's functional model\n` )
    ( nurl_print `                   (Model.lean: what main computes and prints; its check costs what\n` )
    ( nurl_print `                   the kernel's run of main costs)\n` )
    ( nurl_print `  --core-only      certify, verify: judge the core IR of a program that nurlc refuses to\n` )
    ( nurl_print `                   compile, too. Such a bundle is of no binary; for tests of the checker\n` )
    ( nurl_print `  --foreign        panics: print the callee names outside the IR to ask nurlc about\n` )
    ( nurl_print `  --rebuild        verify: make Program.core, Program.lean (and Model.core) from the\n` )
    ( nurl_print `                   sources again with nurlc and the translator, and compare them\n` )
    ( nurl_print `  --formal DIR     the formal/ tree (default $NURL_FORMAL, else ./formal)\n` )
    ( nurl_print `  --nurlc PATH     the compiler (default $NURLC, else nurlc)\n` )
    ( nurl_print `  --lean PATH      Lean (default $LEAN, else lean: elan's picks formal/'s toolchain)\n` )
    ( nurl_print `  --stdlib DIR     the standard library's root (default $NURL_STDLIB, else <formal>/..)\n` )
    ( nurl_print `  --root DIR       the program's root: where the build compiles from and a package's\n` )
    ( nurl_print `                   deps/ lie (default the working directory). A bundle names every\n` )
    ( nurl_print `                   file relative to it; verify finds the sources there\n` )
    ( nurl_print `  --version        print the version and exit\n` )
}

@ __mkparser → ArgParser {
    : ArgParser p ( args_new `nurl-cert` `memory-safety certificates for NURL programs` )
    ( args_flag p `help` 104 `show this help` )
    ( args_flag p `version` 118 `print the version and exit` )
    ( args_flag p `rebuild` 0 `verify: make the core IR and the term again (needs nurlc)` )
    ( args_flag p `journal` 0 `tv: check panic journal registrations (D1)` )
    ( args_flag p `verbose` 0 `tv: print unsupported functions` )
    ( args_flag p `model` 0 `certify: state F.model too, the program's functional model (Model.lean)` )
    ( args_flag p `core-only` 0 `certify, verify: judge a program that nurlc refuses to compile, too` )
    ( args_flag p `foreign` 0 `panics: print the callee names outside the IR to ask nurlc --may-panic= about` )
    ( args_opt p `out` 111 `DIR` `the bundle` )
    ( args_opt p `graph` 0 `FILE` `report: write graph.json, the architecture map's data (needs the bundle's Program.core)` )
    ( args_opt p `profile` 0 `P` `kernel or fast` )
    ( args_opt p `binary` 0 `FILE` `the built program` )
    ( args_opt p `llvm-ir` 0 `FILE` `certify: LLVM IR from the build (B.bind)` )
    ( args_opt p `obj` 0 `FILE` `certify: object file compiled from --llvm-ir (B.bind)` )
    ( args_opt p `cc` 0 `NAME` `certify: portable compiler name for --obj (e.g. clang)` )
    ( args_opt p `cc-flags` 0 `FLAGS` `certify: compiler flags for --obj (e.g. "-O2")` )
    ( args_opt p `nurlc-target` 0 `SWITCH` `certify: nurlc's target switch, as nurl.sh passes it: aarch64 (--target=aarch64) or no-cpu-dispatch` )
    ( args_opt p `formal` 0 `DIR` `the formal/ tree` )
    ( args_opt p `nurlc` 0 `PATH` `the compiler` )
    ( args_opt p `lean` 0 `PATH` `Lean` )
    ( args_opt p `stdlib` 0 `DIR` `the standard library's root` )
    ( args_opt p `root` 0 `DIR` `the program's root` )
    ( args_opt p `sums` 0 `FILE` `tv: core IR for sink/keeps summaries (D0c)` )
    ( args_opt p `protect` 0 `FILE` `tv: protected bindings file (D0b/D0d)` )
    ( args_opt p `g-ll` 0 `FILE` `tv: --g LLVM IR for core-IR binding protection (D0b/D0d)` )
    ( args_opt p `core` 0 `FILE` `tv: core IR for may-panic analysis (D1)` )
    ( args_opt p `emit-lean` 0 `FILE` `tv: write Drops.lean for validated functions` )
    ( args_opt p `refute-lean` 0 `FILE` `tv: write, for each mismatch, its graph and a failing run the kernel checks` )
    ( args_opt p `fn` 0 `NAME` `tv: check only the named LLVM function` )
    ^ p
}

@ __argv → ( Vec String ) {
    : ( Vec String ) argv ( vec_new [String] )
    : i ac ( env_args_count )
    : ~ i i 1
    ~ < i ac { ( vec_push [String] argv ( env_arg i ) ) = i + i 1 }
    ^ argv
}

// An option's value, else an environment variable's, else `dflt`.
@ __opt ArgParser p s name s env s dflt → String {
    ^ ?? ( args_value p name ) {
        T v → ( string_clone v )
        F _ → {
            ? == 0 ( nurl_str_len env ) { ( string_from dflt ) } {
                ?? ( env_get env ) {
                    T e → e
                    F → ( string_from dflt )
                }
            }
        }
    }
}

// A path option, made absolute: the run changes directory into formal/.
@ __opt_abs ArgParser p s name s env s dflt → String {
    : String v ( __opt p name env dflt )
    ? == 0 ( string_len v ) { ^ v } {}
    ^ ( nc_abs ( string_data v ) )
}

// A command found on PATH stays a bare name; one with a slash (or, on
// Windows, a backslash) is a path.
@ __opt_cmd ArgParser p s name s env s dflt → String {
    : String v ( __opt p name env dflt )
    : b bs & ( nc_backslash_sep ) ( string_contains v `\\` )
    ? | ( string_contains v `/` ) bs { ^ ( nc_abs ( string_data v ) ) } {}
    ^ v
}

@ __cmd_certify ArgParser p String target → i {
    : String src ( nc_abs ( string_data target ) )
    : ~ String dflt_out ( string_clone src )
    ? ( string_ends_with dflt_out `.nu` ) { = dflt_out ( string_substr src 0 - ( string_len src ) 3 ) } {}
    ( string_push_str dflt_out `.cert` )
    : String out ( __opt_abs p `out` `` ( string_data dflt_out ) )
    : String prof ( __opt p `profile` `` `kernel` )
    ? ! ( cert_profile_ok ( string_data prof ) ) {
        ( nurl_eprintln `nurl-cert: --profile is kernel or fast` )
        ^ 2
    } {}
    : String formal ( __opt_abs p `formal` `NURL_FORMAL` `formal` )
    : String nurlc ( __opt_cmd p `nurlc` `NURLC` `nurlc` )
    : String lean ( __opt_cmd p `lean` `LEAN` `lean` )
    : String binary ( __opt_abs p `binary` `` `` )
    : String llvm_ir ( __opt_abs p `llvm-ir` `` `` )
    : String obj ( __opt_abs p `obj` `` `` )
    : String cc ( __opt p `cc` `` `` )
    : String cc_flags ( __opt p `cc-flags` `` `` )
    : String nurlc_target ( __opt p `nurlc-target` `` `` )
    : String sl_dflt ( nc_join ( string_data formal ) `..` )
    : String stdlib ( __opt_abs p `stdlib` `NURL_STDLIB` ( string_data sl_dflt ) )
    // nurlc runs where the build runs it: a package's `deps/<name>/…`
    // imports resolve from its root, the working directory (AGORA-1032)
    : String cwd ?? ( env_cwd ) { T c → c F _ → ( string_from `.` ) }
    : String root ( __opt_abs p `root` `` ( string_data cwd ) )
    : b model ( args_present p `model` )
    : CertOpts o @ CertOpts { src out prof nurlc formal lean binary stdlib root llvm_ir obj cc cc_flags nurlc_target model ( args_present p `core-only` ) }
    ^ ( cert_certify o )
}

@ __cmd_verify ArgParser p String target → i {
    : String bundle ( nc_abs ( string_data target ) )
    : String binary ( __opt_abs p `binary` `` `` )
    : String formal ( __opt_abs p `formal` `NURL_FORMAL` `formal` )
    : String lean ( __opt_cmd p `lean` `LEAN` `lean` )
    : b rebuild ( args_present p `rebuild` )
    : String nurlc ( __opt_cmd p `nurlc` `NURLC` `nurlc` )
    : String sl_dflt ( nc_join ( string_data formal ) `..` )
    : String stdlib ( __opt_abs p `stdlib` `NURL_STDLIB` ( string_data sl_dflt ) )
    : String cwd ?? ( env_cwd ) { T c → c F _ → ( string_from `.` ) }
    : String root ( __opt_abs p `root` `` ( string_data cwd ) )
    : VerOpts o @ VerOpts { bundle binary formal lean rebuild nurlc stdlib root ( args_present p `core-only` ) }
    ^ ( cert_verify o )
}

// `words`: the core IR as Lean data (`def ir : C.Elab.IR`, AGORA-1029).
@ __cmd_words String target → i {
    : String text ?? ( nc_read ( string_data target ) ) {
        T x → x
        F → {
            ( nc_eprint2 `nurl-cert: cannot read ` ( string_data target ) )
            ^ 1
        }
    }
    // (the words are made from the text up to its first NUL)
    ? ! ( cert_words_ok text ) {
        ( nc_eprint2 `nurl-cert: the core IR holds a NUL byte: ` ( string_data target ) )
        ^ 1
    } {}
    : String w ( cert_words ( string_data text ) T F ( vec_new [String] ) F )
    ( nurl_print ( string_data w ) )
    ^ 0
}

// `panics`: F.defined, step 1 (panics.nu, AGORA-1023): the places the
// program can stop with an error, and the claim. `panics <prog.core>
// --foreign` prints the callee names outside the IR to ask nurlc about
// (`nurlc --may-panic=<names>`); `panics <prog.core> [<answers>]` the list,
// a callee with no answer listed as one that can panic. 1 for an IR it
// cannot read.
@ __cmd_panics String target String answers b foreign → i {
    : String text ?? ( nc_read ( string_data target ) ) {
        T x → x
        F → {
            ( nc_eprint2 `nurl-cert: cannot read ` ( string_data target ) )
            ^ 1
        }
    }
    : CoreIR ir ?? ( core_read ( string_data text ) ) {
        T x → x
        F why → {
            ( nc_eprint2 `nurl-cert: ` ( string_data why ) )
            ^ 1
        }
    }
    ? foreign {
        : String names ( panics_foreign ir )
        ( nurl_println ( string_data names ) )
        ^ 0
    } {}
    : ~ String atext ( string_new )
    ? > ( string_len answers ) 0 {
        = atext ?? ( nc_read ( string_data answers ) ) {
            T x → x
            F → {
                ( nc_eprint2 `nurl-cert: cannot read ` ( string_data answers ) )
                ^ 1
            }
        }
    } {}
    : ( HashMap String i ) ans ( panics_answers ( string_data atext ) )
    : ~ i n 0
    : String rep ( panics_report ir ans n )
    ( nurl_print ( string_data rep ) )
    ^ 0
}

// `fmodel`: a program's functional model (fmodel.nu, AGORA-1022): the
// Lean file on stdout, or `unsupported: <why>` on stderr and exit 2; 1
// for an IR it cannot read.
@ __cmd_fmodel String target → i {
    : String text ?? ( nc_read ( string_data target ) ) {
        T x → x
        F → {
            ( nc_eprint2 `nurl-cert: cannot read ` ( string_data target ) )
            ^ 1
        }
    }
    : CoreIR ir ?? ( core_read ( string_data text ) ) {
        T x → x
        F why → {
            ( nc_eprint2 `nurl-cert: ` ( string_data why ) )
            ^ 1
        }
    }
    : String head ?? ( fm_vterm_text ( string_data text ) 1 ) {
        T x → x
        F why → {
            ( nc_eprint2 `unsupported: ` ( string_data why ) )
            ^ 2
        }
    }
    ^ ?? ( fmodel_gen ir ( string_data head ) T ) {
        T lean → {
            ( nurl_print ( string_data lean ) )
            0
        }
        F why → {
            ( nc_eprint2 `unsupported: ` ( string_data why ) )
            2
        }
    }
}

// `vterm`: the translation of a values IR twice (AGORA-1111): the plain
// term P, the values mode's term read as the value layer's VP, and
// `theorem vp_erase : F.VProg.erase VP = P := rfl`, the model's program is
// the memory-safety certificate's. On stdout; `unsupported: …` and 2 as
// `translate`.
@ __cmd_vterm String target → i {
    : String text ?? ( nc_read ( string_data target ) ) {
        T x → x
        F → {
            ( nc_eprint2 `nurl-cert: cannot read ` ( string_data target ) )
            ^ 1
        }
    }
    ^ ?? ( fm_vterm_text ( string_data text ) 0 ) {
        T x → {
            ( nurl_print ( string_data x ) )
            0
        }
        F why → {
            ( nc_eprint2 `unsupported: ` ( string_data why ) )
            2
        }
    }
}

// `interp`: run the value-carrying core IR (`nurlc --emit-core=values`)
// from `main` (interp.nu, AGORA-1021): what it prints on stdout, and its
// status — main's value as a process's, `nurl panic: …` on stderr and 134
// for a panic (the runtime's abort), `interp-unsupported: <why>` on stderr
// and 3 for what the interpreter does not run; 1 for an IR it cannot read.
@ __cmd_interp String target → i {
    : String text ?? ( nc_read ( string_data target ) ) {
        T x → x
        F → {
            ( nc_eprint2 `nurl-cert: cannot read ` ( string_data target ) )
            ^ 1
        }
    }
    : CoreIR ir ?? ( core_read ( string_data text ) ) {
        T x → x
        F why → {
            ( nc_eprint2 `nurl-cert: ` ( string_data why ) )
            ^ 1
        }
    }
    : IState st ( interp_main ir )
    ( nurl_print ( string_data . st out ) )
    ? == . st end IX_RET { ^ & . st rv 255 } {}
    ? == . st end IX_PANIC {
        ( nc_eprint2 `nurl panic: ` ( string_data . st why ) )
        ^ 134
    } {}
    ( nc_eprint2 `interp-unsupported: ` ( string_data . st why ) )
    ^ 3
}

// `translate`: the term on stdout, or `unsupported: <why>` on stderr and
// exit 2 (the prototype's output and exit code); a core IR it cannot read is
// exit 1, and so is one of a format older than 7 (its summaries leave out
// parameters a function takes over; certify and verify refuse it the same
// way, AGORA-1068, AGORA-1830).
@ __cmd_translate String target → i {
    : String text ?? ( nc_read ( string_data target ) ) {
        T x → x
        F → {
            ( nc_eprint2 `nurl-cert: cannot read ` ( string_data target ) )
            ^ 1
        }
    }
    ? ! ( cert_core_version_ok ( string_data text ) ) {
        ( nc_eprint2 `nurl-cert: the core IR is of a format older than 7 (it does not say which function writes into what threads share, AGORA-2245): ` ( string_data target ) )
        ^ 1
    } {}
    ^ ?? ( tolean_translate ( string_data text ) ) {
        T lean → {
            ( nurl_print ( string_data lean ) )
            0
        }
        F why → {
            ? ( tolean_unread ) {
                ( nc_eprint2 `nurl-cert: ` ( string_data why ) )
                1
            } {
                ( nc_eprint2 `unsupported: ` ( string_data why ) )
                2
            }
        }
    }
}

// `coverage`: the table of the bundles under `dir` on stdout.
@ __cmd_coverage String dir → i {
    ^ ?? ( cov_table ( string_data dir ) ( string_data dir ) ) {
        T t → {
            ( nurl_print ( string_data t ) )
            0
        }
        F → {
            ( nc_eprint2 `nurl-cert: cannot list ` ( string_data dir ) )
            1
        }
    }
}

// `report`: the review document of a bundle (report.nu, AGORA-1012):
// report.md on stdout, or --out FILE. 1 for a bundle it cannot read.
@ __cmd_report ArgParser p String target → i {
    : String bundle ( nc_abs ( string_data target ) )
    : String mp ( nc_join ( string_data bundle ) `manifest.json` )
    : String mtext ?? ( nc_read ( string_data mp ) ) {
        T x → x
        F → {
            ( nc_eprint2 `nurl-cert: cannot read ` ( string_data mp ) )
            ^ 1
        }
    }
    : String core ?? ( nc_read ( string_data ( nc_join ( string_data bundle ) `Program.core` ) ) ) { T x → x F → ( string_new ) }
    : String lean ?? ( nc_read ( string_data ( nc_join ( string_data bundle ) `Program.lean` ) ) ) { T x → x F → ( string_new ) }
    : ~ i rc 1
    ?? ( json_parse ( string_data mtext ) ) {
        T m → {
            : String out ( __opt_abs p `out` `` `` )
            : String doc ( report_md m ( string_data core ) ( string_data lean ) )
            ? > ( string_len out ) 0 {
                ? ( nc_write ( string_data out ) ( string_data doc ) ) { = rc 0 } {
                    ( nc_eprint2 `nurl-cert: cannot write ` ( string_data out ) )
                }
            } {
                ( nurl_print ( string_data doc ) )
                = rc 0
            }
            : String gfile ( __opt_abs p `graph` `` `` )
            ? > ( string_len gfile ) 0 {
                ? == 0 ( string_len core ) {
                    ( nurl_eprintln `nurl-cert: the bundle has no Program.core; no graph.json` )
                    = rc 1
                } {
                    : CapIR ir ( cert_caps_scan ( string_data core ) )
                    : String g ( rp_graph m ir ( string_data lean ) )
                    ? ( nc_write ( string_data gfile ) ( string_data g ) ) {} {
                        ( nc_eprint2 `nurl-cert: cannot write ` ( string_data gfile ) )
                        = rc 1
                    }
                }
            } {}
        }
        F _ → {
            ( nc_eprint2 `nurl-cert: cannot parse ` ( string_data mp ) )
        }
    }
    ^ rc
}

// `tvir`: print never-moved bindings, one-arm moves, and never-moved call temporaries.
@ __cmd_tvir String core_path String gll_path → i {
    : String core ?? ( nc_read ( string_data core_path ) ) {
        T x → x
        F → {
            ( nc_eprint2 `nurl-cert: cannot read ` ( string_data core_path ) )
            ^ 1
        }
    }
    : String gll ?? ( nc_read ( string_data gll_path ) ) {
        T x → x
        F → {
            ( nc_eprint2 `nurl-cert: cannot read ` ( string_data gll_path ) )
            ^ 1
        }
    }
    : ~ TvCtx ctx ( tv_ctx_new )
    : String out ( tv_ctx_load_protect_ir ctx ( string_data core ) ( string_data gll ) )
    ( nurl_print ( string_data out ) )
    ^ 0
}

// `tv`: validate LLVM IR drops and optionally emit `Drops.lean` (Phase D).
// `tv`'s LLVM parsed a line at a time, and the panic sets loaded into ctx.
// The text is read whole only for the panic sets, after the parse, and is
// released when this returns (the module holds its own lines), so it is
// never held beside the summaries. The panic-set loader shares no context
// field with the others.
@ __cmd_tv_parse ArgParser p String ll_path inout TvCtx ctx → ?LlMod {
    : LlMod m ?? ( ll_parse_file ( string_data ll_path ) ) {
        T x → x
        F → {
            ( nc_eprint2 `nurl-cert: cannot read ` ( string_data ll_path ) )
            ^ @ ?LlMod { F }
        }
    }
    // (the panic sets: a journal asked for, and a `recover` in the module)
    : String core_j ( __opt p `core` `` `` )
    ? & & ( args_present p `journal` ) . m has_recover > ( string_len core_j ) 0 {
        : String ll_text ?? ( nc_read ( string_data ll_path ) ) {
            T x → x
            F → {
                ( nc_eprint2 `nurl-cert: cannot read ` ( string_data ll_path ) )
                ^ @ ?LlMod { F }
            }
        }
        ?? ( nc_read ( string_data core_j ) ) {
            T ct → ( tv_ctx_load_may_panic ctx ( string_data ct ) ( string_data ll_text ) ( __opt_cmd p `nurlc` `NURLC` `nurlc` ) )
            F → {
                ( nc_eprint2 `nurl-cert: cannot read ` ( string_data core_j ) )
                ^ @ ?LlMod { F }
            }
        }
    } {}
    ^ @ ?LlMod { T m }
}

// `tv`'s module and context: the module, then the summaries and
// protections loaded into ctx.
@ __cmd_tv_load ArgParser p String ll_path inout TvCtx ctx → ?LlMod {
    : LlMod m ?? ( __cmd_tv_parse p ll_path ctx ) {
        T x → x
        F → { ^ @ ?LlMod { F } }
    }
    : String sums_path ( __opt p `sums` `` `` )
    ? > ( string_len sums_path ) 0 {
        ?? ( nc_read ( string_data sums_path ) ) {
            T ct → ( tv_ctx_load_sums ctx ( string_data ct ) )
            F → {
                ( nc_eprint2 `nurl-cert: cannot read ` ( string_data sums_path ) )
                ^ @ ?LlMod { F }
            }
        }
    } {}
    : String prot_path ( __opt p `protect` `` `` )
    ? > ( string_len prot_path ) 0 {
        ?? ( nc_read ( string_data prot_path ) ) {
            T pt → ( tv_ctx_load_protect_file ctx ( string_data pt ) )
            F → {
                ( nc_eprint2 `nurl-cert: cannot read ` ( string_data prot_path ) )
                ^ @ ?LlMod { F }
            }
        }
    } {}
    : String gll_path ( __opt p `g-ll` `` `` )
    : String core_path ( __opt p `core` `` `` )
    ? & > ( string_len gll_path ) 0 | > ( string_len sums_path ) 0 > ( string_len core_path ) 0 {
        : String csrc ? > ( string_len sums_path ) 0 ( string_clone sums_path ) ( string_clone core_path )
        ?? ( nc_read ( string_data csrc ) ) {
            T ct → {
                ?? ( nc_read ( string_data gll_path ) ) {
                    T gt → { : String _p ( tv_ctx_load_protect_ir ctx ( string_data ct ) ( string_data gt ) ) }
                    F → {
                        ( nc_eprint2 `nurl-cert: cannot read ` ( string_data gll_path ) )
                        ^ @ ?LlMod { F }
                    }
                }
            }
            F → {
                ( nc_eprint2 `nurl-cert: cannot read ` ( string_data csrc ) )
                ^ @ ?LlMod { F }
            }
        }
    } {}
    ^ @ ?LlMod { T m }
}

@ __cmd_tv ArgParser p String ll_path → i {
    : ~ TvCtx ctx ( tv_ctx_new )
    : LlMod m ?? ( __cmd_tv_load p ll_path ctx ) {
        T x → x
        F → { ^ 1 }
    }
    : b want_j ( args_present p `journal` )
    : b journal & want_j . m has_recover
    = . ctx want_ref > ( string_len ( __opt p `refute-lean` `` `` ) ) 0
    : String only_fn ( __opt p `fn` `` `` )
    : ( HashMap String i ) only_map ( map_new [String i] )
    : b filter_only > ( string_len only_fn ) 0
    // (a function's simd tiers with it, as certify checks them: AGORA-1067)
    : ~ String defs_why ( string_new )
    ? filter_only {
        : ( Vec String ) ds ( tv_own_defs m ( string_data only_fn ) defs_why )
        : i nd ( vec_len [String] ds )
        : ~ i dj 0
        ~ < dj nd { ( ll_map_set only_map ( string_data ( vec_at [String] ds dj ) ) 1 ) = dj + dj 1 }
        ? == nd 0 { ( ll_map_set only_map ( string_data only_fn ) 1 ) } {}
    } {}
    : ( Vec TvFnRes ) res ( tv_check_module m ctx want_j only_map filter_only )
    : b verb | ( args_present p `verbose` ) ( args_present p `version` )
    : ~ i ok 0
    : ~ i uns 0
    : ~ i bad 0
    : ~ i jok 0
    : i nr ( vec_len [TvFnRes] res )
    : ~ i ri 0
    ~ < ri nr {
        : TvFnRes r ( vec_at [TvFnRes] res ri )
        ? == . r status 0 {
            = ok + ok 1
            ? . r journal_checked { = jok + jok 1 } {}
        } {
            ? == . r status 2 {
                = bad + bad 1
                ( nurl_println ( string_data . r reason ) )
            } {
                = uns + uns 1
            }
        }
        = ri + ri 1
    }
    // (a definition of the --fn function that is no tier it may have)
    ? > ( string_len defs_why ) 0 {
        = uns + uns 1
        ? verb { ( nurl_print `unsupported: ` ) ( nurl_print ( string_data only_fn ) ) ( nurl_print `: ` ) ( nurl_println ( string_data defs_why ) ) } {}
    } {}
    ? verb {
        = ri 0
        ~ < ri nr {
            : TvFnRes r ( vec_at [TvFnRes] res ri )
            ? == . r status 1 {
                ( nurl_print `unsupported: ` )
                ( nurl_println ( string_data . r reason ) )
            } {}
            = ri + ri 1
        }
    } {}
    // (AGORA-2139, AGORA-2173) what a `validated` function's `unsafe` code releases, and puts a value
    // over, on its author's word
    : ~ i loose 0
    : ~ i loose_in 0
    : ~ i over 0
    : ~ i over_in 0
    = ri 0
    ~ < ri nr {
        : TvFnRes r ( vec_at [TvFnRes] res ri )
        : s rn ( string_data . r name )
        : i fi ? && == . r status 0 ( tr_unsafe ctx rn ) ( ll_map_get . ctx fn_ix rn ) -1
        : i n ? >= fi 0 ? ( tb_lets_go m ctx ( vec_at [LlFn] . m fns fi ) ) 0 ( tr_loose ( vec_at [LlFn] . m fns fi ) ) 0
        ? > n 0 {
            = loose + loose n
            = loose_in + loose_in 1
            ? verb {
                : String w ( string_from `assumed: ` )
                ( string_push_str w rn )
                ( string_push_str w ` (unsafe) releases what nothing here follows: ` )
                ( string_push_int w n )
                ( nurl_println ( string_data w ) )
            } {}
        } {}
        : i o ? >= fi 0 ( tp_loose_puts m ctx ( vec_at [LlFn] . m fns fi ) ) 0
        ? > o 0 {
            = over + over o
            = over_in + over_in 1
            ? verb {
                : String w ( string_from `assumed: ` )
                ( string_push_str w rn )
                ( string_push_str w ` (unsafe) puts a value into memory that holds none, as far as is seen here: ` )
                ( string_push_int w o )
                ( nurl_println ( string_data w ) )
            } {}
        } {}
        = ri + ri 1
    }
    ? && > over 0 ! verb {
        : String w ( string_from `assumed: ` )
        ( string_push_int w over )
        ( string_push_str w ` values put into memory that holds none, as far as is seen here, in unsafe code: functions ` )
        ( string_push_int w over_in )
        ( string_push_str w ` (-v names them)` )
        ( nurl_println ( string_data w ) )
    } {}
    ? && > loose 0 ! verb {
        : String w ( string_from `assumed: ` )
        ( string_push_int w loose )
        ( string_push_str w ` releases of memory nothing here follows, in unsafe code: functions ` )
        ( string_push_int w loose_in )
        ( string_push_str w ` (-v names them)` )
        ( nurl_println ( string_data w ) )
    } {}
    : String lean_out ( __opt p `emit-lean` `` `` )
    ? > ( string_len lean_out ) 0 {
        : String prof ( __opt p `profile` `` `kernel` )
        : String dl ( tv_emit_drops_lean res ( vec_new [( Vec i )] ) ( string_new ) F ( nc_is prof `fast` ) )
        ? ! ( nc_write ( string_data lean_out ) ( string_data dl ) ) {
            ( nc_eprint2 `nurl-cert: cannot write ` ( string_data lean_out ) )
            ^ 1
        } {}
    } {}
    // AGORA-1056: each refused function's graph and a failing run of it,
    // for the kernel to check
    : String ref_out ( __opt p `refute-lean` `` `` )
    ? > ( string_len ref_out ) 0 {
        : String rl ( tv_emit_refute_lean res )
        ? ! ( nc_write ( string_data ref_out ) ( string_data rl ) ) {
            ( nc_eprint2 `nurl-cert: cannot write ` ( string_data ref_out ) )
            ^ 1
        } {}
    } {}
    : String sum ( string_from `validated ` )
    ( string_push_int sum ok )
    ( string_push_str sum `, unsupported ` )
    ( string_push_int sum uns )
    ( string_push_str sum `, mismatch ` )
    ( string_push_int sum bad )
    ? journal {
        ( string_push_str sum `, journal-checked ` )
        ( string_push_int sum jok )
    } {}
    ( nurl_println ( string_data sum ) )
    ^ ? > bad 0 3 0
}

@ main → i {
    : ArgParser p ( __mkparser )
    : ( Vec String ) argv ( __argv )
    : ~ i rc 0
    ? ( args_parse p argv ) {
        : i np ( args_positional_count p )
        ? & ( args_present p `version` ) == np 0 {
            ( nurl_print `nurl-cert ` )
            ( nurl_print NURLCERT_VERSION )
            ( nurl_print `\n` )
        } {
            ? | ( args_present p `help` ) < np 2 {
                ( __usage )
                ? ! ( args_present p `help` ) { = rc 2 } {}
            } {
                : ( Vec String ) pos ( args_positionals p )
                : String cmd ?? ( vec_get [String] pos 0 ) { T s → ( string_clone s ) F _ → ( string_new ) }
                : String arg ?? ( vec_get [String] pos 1 ) { T s → ( string_clone s ) F _ → ( string_new ) }
                ? ( nc_is cmd `certify` ) { = rc ( __cmd_certify p arg ) } {
                    ? ( nc_is cmd `verify` ) { = rc ( __cmd_verify p arg ) } {
                        ? ( nc_is cmd `words` ) { = rc ( __cmd_words arg ) } {
                            ? ( nc_is cmd `translate` ) { = rc ( __cmd_translate arg ) } {
                                ? ( nc_is cmd `interp` ) { = rc ( __cmd_interp arg ) } {
                                    ? ( nc_is cmd `coverage` ) { = rc ( __cmd_coverage arg ) } {
                                        ? ( nc_is cmd `report` ) { = rc ( __cmd_report p arg ) } {
                                            ? ( nc_is cmd `tv` ) { = rc ( __cmd_tv p arg ) } {
                                                ? ( nc_is cmd `tvir` ) {
                                                    ? < np 3 {
                                                        ( nurl_eprintln `nurl-cert: tvir expects <prog.core> <prog.g.ll>` )
                                                        = rc 2
                                                    } {
                                                        : String arg2 ?? ( vec_get [String] pos 2 ) { T s → ( string_clone s ) F _ → ( string_new ) }
                                                        = rc ( __cmd_tvir arg arg2 )
                                                    }
                                                } {
                                                    ? ( nc_is cmd `fmodel` ) { = rc ( __cmd_fmodel arg ) } {
                                                        ? ( nc_is cmd `vterm` ) { = rc ( __cmd_vterm arg ) } {
                                                            ? ( nc_is cmd `panics` ) {
                                                                : String arg2 ?? ( vec_get [String] pos 2 ) { T s → ( string_clone s ) F _ → ( string_new ) }
                                                                = rc ( __cmd_panics arg arg2 ( args_present p `foreign` ) )
                                                            } {
                                                                ( nurl_eprint `nurl-cert: unknown command: ` )
                                                                ( nurl_eprintln ( string_data cmd ) )
                                                                = rc 2
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    } {
        ( nurl_eprint `nurl-cert: ` )
        ( nurl_eprintln ( args_error p ) )
        ( nurl_eprintln `try 'nurl-cert --help'` )
        = rc 2
    }
    ^ rc
}

// verify.nu — `nurl-cert verify prog.cert [--binary prog]`.
//
// Re-checks a bundle without nurlc: every hash again, Claims.lean written
// again from the template and compared byte for byte, Program.lean held to
// the program grammar, Elab.lean (when the manifest records it) made again
// from Program.core and compared byte for byte, the proofs checked again by Lean against formal/
// (whose tree must hash to what the manifest pins), `#print axioms` read
// again, and every claim's status recomputed and compared with the
// manifest's. Exit 0 only when all of it agrees; each disagreement is
// printed, so a tampered bundle says what was tampered with.

$ `util.nu`
$ `claims.nu`
$ `shape.nu`
$ `lean.nu`
$ `manifest.nu`
$ `certify.nu`
$ `caps.nu`
$ `wasm.nu`
$ `summaries.nu`

: VerOpts {
    String bundle
    String binary
    String formal
    String lean
    b rebuild
    String nurlc
    String stdlib
    String root
    // `--core-only`: a bundle of a program that nurlc refuses is one, too
    b core_only
}

: Tally {
    i bad
}

@ __vf_ok s what → v {
    ( nurl_print `  ok    ` )
    ( nurl_println what )
}

@ __vf_bad inout Tally t s what s detail → v {
    ( nurl_print `  FAIL  ` )
    ( nurl_print what )
    ? > ( nurl_str_len detail ) 0 { ( nurl_print `: ` ) ( nurl_print detail ) } {}
    ( nurl_print `\n` )
    = . t bad + . t bad 1
}

@ __vf_check inout Tally t b good s what s detail → v {
    ? good { ( __vf_ok what ) } { ( __vf_bad t what detail ) }
}

@ __vf_path s pre i k s post → String {
    : String p ( string_from pre )
    ( string_push_int p k )
    ( string_push_str p post )
    ^ p
}

// A file in the bundle hashes to the manifest's `hashes.<key>`.
@ __vf_hash inout Tally t Json m s bundle s file s key → v {
    : String kp ( string_from `hashes.` )
    ( string_push_str kp key )
    : String want ( mj_get_str m ( string_data kp ) )
    : String path ( nc_join bundle file )
    : String what ( string_from file )
    ( string_push_str what ` hashes as recorded` )
    ?? ( nc_sha256_file ( string_data path ) ) {
        T h → ( __vf_check t ( string_eq h want ) ( string_data what ) `the file was changed` )
        F → ( __vf_bad t ( string_data what ) `missing` )
    }
}

@ cert_verify VerOpts o → i {
    : s bundle ( string_data . o bundle )
    : ~ Tally t @ Tally { 0 }
    : String mpath ( nc_join bundle `manifest.json` )
    : String mtext ?? ( nc_read ( string_data mpath ) ) {
        T x → x
        F → {
            ( nurl_eprint `nurl-cert: no manifest.json in ` )
            ( nurl_eprintln bundle )
            ^ 2
        }
    }
    : Json m ?? ( json_parse ( string_data mtext ) ) {
        T j → j
        F _ → {
            ( nurl_eprintln `nurl-cert: manifest.json is not JSON` )
            ^ 2
        }
    }
    ( nurl_print `verifying ` )
    ( nurl_println bundle )
    : String schema ( mj_get_str m `schema` )
    ( __vf_check t ( nc_is schema CERT_SCHEMA ) `the manifest's schema is nurl-cert/3` ( string_data schema ) )
    : String prof ( mj_get_str m `profile` )
    // (which one, and what it trusts: the verdict's and Drops.lean's
    // records' decides are the kernel's, or under fast compiled code's)
    ? ( cert_profile_ok ( string_data prof ) ) {
        : String pw ( string_from `the profile is kernel or fast: ` )
        ( string_push_str pw ( string_data prof ) )
        ? != 0 ( nurl_str_eq ( string_data prof ) `fast` ) {
            ( string_push_str pw ` (native_decide: compiled code decides the verdict and the embedding records, Lean.ofReduceBool)` )
        } { ( string_push_str pw ` (the kernel decides the verdict and the embedding records)` ) }
        ( __vf_ok ( string_data pw ) )
    } { ( __vf_bad t `the profile is kernel or fast` ( string_data prof ) ) }
    ( __vf_portable t m )
    // A threaded program's claims are A3's (one more, M.race): it is
    // threaded when its Program.lean, held to the grammar, names spawns.
    // A conditional certificate names assumed functions (C.Complete).
    : String ptext0 ?? ( nc_read ( string_data ( nc_join bundle `Program.lean` ) ) ) { T x → x F → ( string_new ) }
    : ShapeRes sh0 ( cert_shape ptext0 )
    : b threads & . sh0 ok . sh0 threads
    : b globs & . sh0 ok . sh0 globs
    : b cond & . sh0 ok > ( vec_len [i] . sh0 assumed ) 0
    // The bundle's term is the kernel's (Elab.lean, Cert.elab) when the
    // manifest records Elab.lean's hash; the translation ledger row then
    // says so, and the files must be there. Otherwise there is no Elab.lean
    // and the row is the translator's.
    : b elab ( __vf_has m `hashes.elab_lean` )
    // (the encodings the kernel's term rests on, read off Program.lean as
    // certify reads them: their ledger rows and premises)
    : ~ ( Vec String ) enc ( vec_new [String] )
    ? elab { = enc ( cert_enc_ids ( string_data ptext0 ) ) } {}
    // For a conditional bundle, reconstruct each assumed function's ledger
    // row from Program.lean (stub signature, callees, hasThru), Program.core
    // (name, file:line) and coverage.functions (reason).
    : ( Vec AssumedRow ) assumed_rows ( vec_new [AssumedRow] )
    : ( Vec String ) assumed_ids ( vec_new [String] )
    : ~ b assumed_ok T
    // (AGORA-1187) the library functions the term takes in: their names,
    // from the translation of the bundle's own Program.core (AGORA-1305: a
    // term with no stub may take some in too, each translated; one with a
    // stub reads no library body)
    // (AGORA-1870: the term is of what a run can enter: Program.core
    // without the functions the walk does not reach, cut again here)
    : Reached rc ( reach_cut ?? ( nc_read ( string_data ( nc_join bundle `Program.core` ) ) ) { T x → x F → ( string_new ) } )
    : Translated tr0 ( cert_translate . rc core T ! cond )
    : ( Vec String ) libs ( cert_lib_names tr0 )
    ? cond {
        : ( Vec FnRow ) fns0 ( cert_prog_functions ( string_data . tr0 core ) libs )
        : i nf0 ( vec_len [FnRow] fns0 )
        : i na0 ( vec_len [i] . sh0 assumed )
        : ~ i ai 0
        ~ < ai na0 {
            : i idx ( vec_at [i] . sh0 assumed ai )
            ? | < idx 0 >= idx nf0 {
                = assumed_ok F
            } {
                : FnRow fr ( vec_at [FnRow] fns0 idx )
                : StubRead sr ( cert_stub_read ptext0 idx )
                ? ! . sr ok {
                    = assumed_ok F
                } {
                    : String cstr ( string_new )
                    : i ncal ( vec_len [i] . sr callees )
                    : ~ i ci 0
                    ~ < ci ncal {
                        ? > ci 0 { ( string_push_str cstr `, ` ) } {}
                        : i g ( vec_at [i] . sr callees ci )
                        ? & >= g 0 < g nf0 {
                            ( string_push_str cstr ( string_data . ( vec_at [FnRow] fns0 g ) name ) )
                        } {
                            ( string_push_str cstr `fn` )
                            ( string_push_int cstr g )
                        }
                        = ci + ci 1
                    }
                    : String loc ( string_clone . fr file )
                    ( string_push_str loc `:` )
                    ( string_push_str loc ( string_data . fr line ) )
                    // Find this function's reason in coverage.functions (must be `unsupported`).
                    : ~ String why ( string_new )
                    : ~ b found_cov F
                    : ~ i fi 0
                    // (AGORA-1187: a library function taken in is assumed by
                    // design, and has no row of the program's own coverage)
                    : b lib_fn ( string_starts_with . fr file `stdlib/` )
                    ? lib_fn {
                        = why ( string_clone . fr name )
                        ( string_push_str why `: a library function, assumed` )
                        = found_cov T
                    } {}
                    ~ & ! lib_fn ( __vf_has m ( string_data ( __vf_path `coverage.functions.` fi `` ) ) ) {
                        : String cn ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` fi `.name` ) ) )
                        ? ( string_eq cn . fr name ) {
                            : String cst ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` fi `.status` ) ) )
                            ? ( nc_is cst `unsupported` ) {
                                = why ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` fi `.reason` ) ) )
                                = found_cov T
                            } {}
                            break
                        } {}
                        = fi + fi 1
                    }
                    ? ! found_cov { = assumed_ok F } {}
                    ( vec_push [AssumedRow] assumed_rows @ AssumedRow {
                        idx ( string_clone . fr name ) . sr sig cstr . sr has_thru why loc
                    } )
                    ( vec_push [String] assumed_ids ( cert_assumed_id ( string_data . fr name ) ) )
                }
            }
            = ai + ai 1
        }
        // (AGORA-1644: and every function the term has no place for)
        ? ( cert_open ptext0 ) { ( vec_push [String] assumed_ids ( string_from CERT_LEFT_OUT ) ) } {}
        ? ( cert_holes ptext0 ) { ( vec_push [String] assumed_ids ( string_from CERT_LEFT_GLOBS ) ) } {}
        ? > ( vec_len [String] ( cert_hidden_drops . tr0 core cond ) ) 0 { ( vec_push [String] assumed_ids ( string_from CERT_HIDDEN_DROPS ) ) } {}
        ( __vf_check t assumed_ok `assumed functions in Program.lean match Program.core and coverage.functions` `` )
    } {}
    // Library-boundary summaries (AGORA-1014): load B.summaryTable from
    // formal/B/Summaries.lean and verify every library summary used by
    // non-assumed own functions in Program.core has a matching row.
    : ( Vec String ) assumed_names ( vec_new [String] )
    : ~ i ani 0
    ~ < ani ( vec_len [AssumedRow] assumed_rows ) {
        ( vec_push [String] assumed_names ( string_clone . ( vec_at [AssumedRow] assumed_rows ani ) name ) )
        = ani + ani 1
    }
    : ~ ( Vec LibSumRow ) lib_sums ( vec_new [LibSumRow] )
    : ~ b lib_sum_ok F
    : ~ String lib_sum_err ( string_new )
    ?? ( cert_load_summaries ( string_data . o formal ) ) {
        T stab → {
            ?? ( cert_core_lib_summaries ( string_data . tr0 core ) stab assumed_names libs . sh0 ok ) {
                T ls → {
                    = lib_sums ls
                    = lib_sum_ok T
                }
                F e → { = lib_sum_err e }
            }
        }
        F e → { = lib_sum_err e }
    }
    ( __vf_check t lib_sum_ok `library summaries match formal/B/Summaries.lean` ( string_data lib_sum_err ) )
    : ( Vec String ) lib_premise_ids ( cert_lib_summary_premise_ids lib_sums )
    // N.cap is proved in the bundle when the manifest records Caps.lean's
    // hash (AGORA-1013): Caps.lean, caps.tsv and `capabilities` are there
    : b caps ( __vf_has m `hashes.caps_lean` )
    // Phase D: Drops.lean and Program.ll, plus optional B.bind build metadata (AGORA-1017)
    : b drops ( __vf_has m `hashes.drops_lean` )
    // F.model is proved in the bundle when the manifest records Model.lean's
    // hash (AGORA-1022): Model.core and Model.lean are there
    : b model ( __vf_has m `hashes.model_lean` )
    : b has_ll ( __vf_has m `hashes.llvm_ir` )
    : b has_build ( __vf_has m `build` )
    // (AGORA-1983) an accepted program is one nurlc compiles
    ? ( nc_is ( mj_get_str m `program.verdict` ) `accepted` ) {
        ( __vf_check t | has_ll . o core_only `nurlc compiles the accepted program: the bundle has its LLVM IR` `no hashes.llvm_ir: nurlc refused the program, and there is no binary (--core-only lets that be)` )
    } {}
    : b has_obj ( __vf_has m `hashes.object` )
    // The unsafe rows a bundle must have: Program.core's `unsafe` records,
    // not the ledger's own rows, which a bundle can lose together with
    // their premises and agree with itself (AGORA-1068, AGORA-1069 item 1).
    : String core_u ?? ( nc_read ( string_data ( nc_join bundle `Program.core` ) ) ) { T x → x F → ( string_new ) }
    : ( Vec String ) core_urows ( cert_core_unsafe_rows ( string_data core_u ) )
    ( __vf_check t ( string_eq ( core_lf core_u ) core_u ) `Program.core's lines end as certify writes them` `` )
    ( __vf_check t ( cert_core_version_ok ( string_data core_u ) ) `Program.core is of the core IR's format 7 (its init and unsafe records are there, and its summaries name what a function takes over and which function writes a text)` `` )
    ( __vf_structure t m ( string_data prof ) threads cond globs elab ( cert_marked ( string_data ptext0 ) ) enc assumed_ids assumed_rows lib_premise_ids lib_sums caps drops has_build core_urows ( vec_len [String] . rc left ) ( cert_open ptext0 ) ( cert_hole_names . tr0 core ) ( cert_hidden_drops . tr0 core cond ) )

    // The sources, by their names under the program's root (--root, else
    // the working directory; the library's from --stdlib unless the root
    // has its own): the files of a package, unpacked anywhere.
    : String sback ?? ( env_cwd ) { T c → c F _ → ( string_from `/` ) }
    : b in_sroot ?? ( env_chdir ( string_data . o root ) ) { T _ → T F _ → F }
    : ~ i k 0
    : ~ b more T
    : ~ b srcs_ok T
    : ~ String src_detail ( string_new )
    ~ more {
        : String pk ( __vf_path `hashes.sources.` k `.path` )
        ?? ( json_get m ( string_data pk ) ) {
            T pj → {
                : String p ( string_from ( json_as_str pj ) )
                : String want ( mj_get_str m ( string_data ( __vf_path `hashes.sources.` k `.sha256` ) ) )
                ?? ( nc_sha256_file ( string_data ( nc_src_path ( string_data . o stdlib ) ( string_data p ) ) ) ) {
                    T h → {
                        ? ! ( string_eq h want ) {
                            = srcs_ok F
                            = src_detail ( string_clone p )
                            ( string_push_str src_detail ` changed` )
                        } {}
                    }
                    F → {
                        = srcs_ok F
                        = src_detail ( string_clone p )
                        ( string_push_str src_detail ` missing` )
                    }
                }
                = k + k 1
            }
            F → { = more F }
        }
    }
    ?? ( env_chdir ( string_data sback ) ) { T _ → {} F _ → {} }
    ? ! in_sroot { = srcs_ok F = src_detail ( string_from `cannot enter the root (--root)` ) } {}
    : String srcs_what ( string_from `every source file hashes as recorded (` )
    ( string_push_int srcs_what k )
    ( string_push_str srcs_what `)` )
    ( __vf_check t & srcs_ok > k 0 ( string_data srcs_what ) ( string_data src_detail ) )

    ( __vf_hash t m bundle `Program.core` `core_ir` )
    : String ll_path ( nc_join bundle `Program.ll` )
    // Program.ll is read once: the bytes hashed are the bytes the object is
    // replayed from and the drop paths are extracted from.
    : b ll_read ? has_ll ( file_exists ( string_data ll_path ) ) F
    : String ll_text ? ll_read ?? ( nc_read ( string_data ll_path ) ) { T x → x F → ( string_new ) } ( string_new )
    ? has_ll {
        ? ll_read {
            // every byte of the file is hashed, and the text the replay and
            // the extraction read is all of them (no NUL ends it early)
            ?? ( read_file_bytes ( string_data ll_path ) ) {
                T llb → {
                    : String llh ( bytes_to_hex ( sha256_pure llb ) )
                    : b whole == ( vec_len [u] llb ) ( string_len ll_text )
                    ( __vf_check t & whole ( string_eq llh ( mj_get_str m `hashes.llvm_ir` ) ) `Program.ll hashes as recorded`
                    ? whole `the file was changed` `the file has a NUL byte` )
                }
                F _ → ( __vf_bad t `Program.ll hashes as recorded` `cannot read it` )
            }
        } {
            ( __vf_bad t `Program.ll hashes as recorded` `missing` )
        }
    } {
        ( __vf_check t ! ( file_exists ( string_data ll_path ) ) `no Program.ll, as the manifest records no LLVM IR` `` )
    }

    // formal/ at the pinned tree.
    : String fwant ( mj_get_str m `versions.formal_tree` )
    : String fhave ( cert_formal_hash ( string_data . o formal ) )
    ( __vf_check t ( string_eq fwant fhave ) `formal/ is the tree the certificate was made against` ( string_data . o formal ) )

    // The binary (and, for a WebAssembly module with N.cap, a binary-level
    // cross-check of its import section against the classes N.cap names;
    // for a native build with B.bind metadata, deterministic re-compile of
    // Program.ll -> object compared against hashes.object).
    // An object binding is a binding of Program.ll: without the IR it binds
    // nothing, and is refused rather than skipped.
    ? & | has_obj has_build ! has_ll {
        ( __vf_bad t `B.bind: the object binding names the LLVM IR it was compiled from` `the manifest binds an object but records no LLVM IR` )
    } {}
    ? > ( string_len . o binary ) 0 {
        : String bwant ( mj_get_str m `hashes.binary.sha256` )
        ?? ( read_file_bytes ( string_data . o binary ) ) {
            T bytes → {
                : String h ( bytes_to_hex ( sha256_pure bytes ) )
                ( __vf_check t & > ( string_len bwant ) 0 ( string_eq h bwant ) `the binary is the one certified` ( string_data . o binary ) )
                ? & caps ( cert_is_wasm bytes ) {
                    : ( Vec String ) doors ( vec_new [String] )
                    : ~ i di 0
                    : ~ b dmore T
                    ~ dmore {
                        : String dp ( __vf_path `capabilities.classes.` di `.class` )
                        ?? ( json_get m ( string_data dp ) ) {
                            T dj → {
                                ( vec_push [String] doors ( string_from ( json_as_str dj ) ) )
                                = di + di 1
                            }
                            F → { = dmore F }
                        }
                    }
                    : String tab_text ?? ( nc_read ( string_data ( nc_join bundle `caps.tsv` ) ) ) { T x → x F → ( string_new ) }
                    ?? ( cert_caps_table tab_text ) {
                        T tab → {
                            : String werr ( cert_wasm_check_caps bytes doors tab )
                            ( __vf_check t == 0 ( string_len werr ) `wasm imports match N.cap` ( string_data werr ) )
                        }
                        F e → ( __vf_bad t `wasm imports match N.cap` ( string_data e ) )
                    }
                } {}
            }
            F _ → ( __vf_bad t `the binary is the one certified` `cannot read it` )
        }
        ? & & has_obj has_build has_ll {
            : s bind_what `B.bind: re-compiling Program.ll reproduces hashes.object byte for byte`
            : String bcc ( mj_get_str m `build.cc` )
            : String owant ( mj_get_str m `hashes.object` )
            : ( Vec String ) bflags ?? ( json_get m `build.flags` ) { T j → ( __vf_strs j ) F → ( vec_new [String] ) }
            // The compiler and its switches come from the bundle: nothing
            // runs unless it is a clang with the switches nurl.sh records.
            : String rwhy ( cert_replay_build_why ( string_data bcc ) bflags )
            ? > ( string_len rwhy ) 0 {
                ( __vf_bad t bind_what ( string_data rwhy ) )
            } {
                // Nothing is compiled from a bundle that already failed a check
                // (a changed Program.ll among them): the replay runs only on what
                // verify has accepted so far.
                ? > . t bad 0 {
                    ( __vf_bad t bind_what `not replayed: an earlier check failed` )
                } {
                    ? & > ( string_len ll_text ) 0 > ( string_len owant ) 0 {
                        // A directory of this run's own, so two verifies of one
                        // bundle cannot remove each other's object.
                        ?? ( fs_tempdir `` `nurl-cert-bind.` ) {
                            T tdir → {
                                : String tmp_o ( nc_join ( string_data tdir ) `bind.o` )
                                : ( Vec String ) cargs ( vec_clone [String] bflags )
                                ( vec_push [String] cargs ( string_from `-c` ) )
                                ( vec_push [String] cargs ( string_from `-x` ) )
                                ( vec_push [String] cargs ( string_from `ir` ) )
                                ( vec_push [String] cargs ( string_from `-` ) )
                                ( vec_push [String] cargs ( string_from `-o` ) )
                                ( vec_push [String] cargs ( string_clone tmp_o ) )
                                : Run br ( nc_run_stdin ( string_data bcc ) cargs ( string_data ll_text ) )
                                : ~ b bind_ok F
                                : ~ String bind_err ( string_new )
                                ? & . br started == . br code 0 {
                                    ?? ( nc_sha256_file ( string_data tmp_o ) ) {
                                        T oh → {
                                            ? ( string_eq oh owant ) {
                                                = bind_ok T
                                            } {
                                                = bind_err ( string_from `re-compiled object sha256 differs from hashes.object (another version of clang writes other bytes: is the one PATH finds first, which a Lean release may bring, the one that built the program?)` )
                                            }
                                        }
                                        F → { = bind_err ( string_from `compiler produced no object file` ) }
                                    }
                                } {
                                    = bind_err ( __vf_first . br err )
                                    ? == 0 ( string_len bind_err ) { = bind_err ( string_from `compiler failed to re-compile Program.ll` ) } {}
                                }
                                ?? ( dir_remove_all ( string_data tdir ) ) { T _ → {} F _ → {} }
                                ( __vf_check t bind_ok bind_what ( string_data bind_err ) )
                            }
                            F _ → ( __vf_bad t bind_what `cannot create a temporary directory` )
                        }
                    } {
                        ( __vf_bad t bind_what `missing Program.ll or invalid build metadata` )
                    }
                }
            }
        } {}
    } {}

    // The claims.
    : String verdict ( mj_get_str m `program.verdict` )
    : i nclaims ( cert_claim_count threads )
    : String claims_path ( nc_join bundle `Claims.lean` )
    : String elab_path ( nc_join bundle `Elab.lean` )
    : String drops_path ( nc_join bundle `Drops.lean` )
    // The manifest's case and the files agree.
    : b has_e ( file_exists ( string_data elab_path ) )
    : b case_ok ? elab & ( nc_is verdict `accepted` ) has_e ! has_e
    ( __vf_check t case_ok ? elab `Elab.lean is there, as the manifest records (the term is the kernel's, Cert.elab)`
    `no Elab.lean, as the manifest records none (the term is the translator's)` `` )
    : b has_d ( file_exists ( string_data drops_path ) )
    : b dcase_ok ? drops & & ( nc_is verdict `accepted` ) has_ll has_d ! has_d
    ( __vf_check t dcase_ok ? drops `Drops.lean is there, as the manifest records (Phase D path model)`
    `no Drops.lean, as the manifest records none` `` )
    // Phase D: re-run pure-NURL drop extraction on Program.ll + Program.core.
    : String core_d ?? ( nc_read ( string_data ( nc_join bundle `Program.core` ) ) ) { T x → x F → ( string_new ) }
    // Program.core's `unsafe` records are the ledger's `unsafe-<n>` rows
    // (__vf_structure). Each `unsafe` function of the program's own, by its
    // `fn` line's flags (which the elaboration reads: such a function is
    // an assumed one of the term), has its record (AGORA-1068).
    : ( Vec String ) ufns ( cert_unsafe_fns ( string_data core_d ) )
    : ( Vec String ) uwhats ( cert_core_unsafe_rows ( string_data core_d ) )
    : ~ String umiss ( string_new )
    : ~ i ui 0
    ~ < ui ( vec_len [String] ufns ) {
        : String pre ( string_clone ( vec_at [String] ufns ui ) )
        : ~ b found F
        : ~ i uj 0
        ~ < uj ( vec_len [String] uwhats ) {
            ? ( string_starts_with ( vec_at [String] uwhats uj ) ( string_data pre ) ) { = found T } {}
            = uj + uj 1
        }
        ? & ! found == 0 ( string_len umiss ) { = umiss ( string_clone pre ) } {}
        = ui + ui 1
    }
    ( __vf_check t == 0 ( string_len umiss ) `every unsafe function of Program.core has its unsafe record there` ( string_data umiss ) )
    : ( Vec FnRow ) fns_d ( cert_functions ( string_data core_d ) )
    : i nf_d ( vec_len [FnRow] fns_d )
    // (AGORA-1127: Drops.lean's slot maps name A2's variables as the term
    // of the bundle's Program.lean numbers them)
    : DropsExtract de_d ? & has_ll > ( string_len ll_text ) 0 ( cert_extract_drops ( string_data ll_text ) ( string_data core_d ) ( string_data . tr0 core ) fns_d ( string_data ptext0 ) ( string_data prof ) )
    @ DropsExtract { F ( string_new ) 0 nf_d ( string_new ) ( vec_new [i] ) ( vec_new [String] ) 0 0 }
    ? has_ll {
        ? ! ( nc_is verdict `error` ) {
            ( __vf_check t ! . de_d has_mismatch `Program.ll has no drop mismatches (Phase D)` ( string_data . de_d mismatch_reason ) )
        } {}
    } {}
    : ~ b drops_proved_ok F
    ? ( nc_is verdict `accepted` ) {
        ( __vf_hash t m bundle `Program.lean` `program_lean` )
        ( __vf_hash t m bundle `Claims.lean` `claims_lean` )
        : String ptext ?? ( nc_read ( string_data ( nc_join bundle `Program.lean` ) ) ) { T x → x F → ( string_new ) }
        : ShapeRes sh ( cert_shape ptext )
        ( __vf_check t . sh ok `Program.lean only defines the program` ( string_data . sh why ) )
        ? globs {
            : String mst ( cert_make_starts_thread ( string_data ?? ( nc_read ( string_data ( nc_join bundle `Program.core` ) ) ) { T x → x F → ( string_new ) } ) )
            ( __vf_check t == 0 ( string_len mst ) `no global set at start is made by what may start a thread` ( string_data mst ) )
        } {}
        : i slots ?? ( json_get m `program.slots` ) { T j → ( json_as_int j ) F → -1 }
        ( __vf_check t == slots . sh nv `the claims are stated over the program's slots` `` )
        : String want ( cert_claims_lean ( string_data prof ) . sh nv threads cond globs ptext ( cert_verdict_part ) )
        : String have ?? ( nc_read ( string_data claims_path ) ) { T x → x F → ( string_new ) }
        ( __vf_check t ( string_eq want have ) `Claims.lean is the claims' template, byte for byte` `its statements or proofs were edited` )
        ? elab {
            ( __vf_hash t m bundle `Elab.lean` `elab_lean` )
            : String ehave ?? ( nc_read ( string_data elab_path ) ) { T x → x F → ( string_new ) }
            : b esame ?? ( cert_elab_lean . tr0 core threads cond globs ( cert_marked ( string_data ptext ) ) ( cert_rec_depth_set ptext ) libs ptext ( cert_elab_part ) ) { T w → ( string_eq w ehave ) F → F }
            ( __vf_check t esame `Elab.lean is Program.core's words and the template, byte for byte`
            `its words, statement or proof are not what nurl-cert makes of Program.core` )
        } {}
        ? drops {
            ( __vf_hash t m bundle `Drops.lean` `drops_lean` )
            : String dhave ?? ( nc_read ( string_data drops_path ) ) { T x → x F → ( string_new ) }
            ( __vf_check t & ! . de_d has_mismatch ( string_eq . de_d drops_lean dhave )
            `Drops.lean is what the Phase D extractor makes of Program.ll, byte for byte`
            `its CFGs, statement or proof were edited` )
        } {}
        ? caps {
            // N.cap: the list, the classes and their chains made again from
            // the bundle's own Program.lean, Program.core and caps.tsv;
            // Caps.lean the template over that list, byte for byte
            ( __vf_hash t m bundle `Caps.lean` `caps_lean` )
            ( __vf_hash t m bundle `caps.tsv` `caps_tsv` )
            // (made again only from files every check above passed: the
            // work is in proportion to them, and a refused file gets none)
            ? > . t bad 0 {
                ( __vf_bad t `the capabilities can be made again from the bundle` `not run: the bundle failed the checks above` )
            } {
                : String tab_text ?? ( nc_read ( string_data ( nc_join bundle `caps.tsv` ) ) ) { T x → x F → ( string_new ) }
                // (with the library functions the term takes in, `libs`
                // above, whose capabilities the term's stubs carry, AGORA-1187)
                ?? ( cert_caps_make ptext . rc core tab_text libs . tr0 cut ) {
                    T cm → {
                        : String khave ?? ( nc_read ( string_data ( nc_join bundle `Caps.lean` ) ) ) { T x → x F → ( string_new ) }
                        ( __vf_check t ( string_eq ( cert_caps_lean . cm runs ( string_data prof ) threads globs ) khave )
                        `Caps.lean is the template over the functions the term can enter, byte for byte` `its list, statement or proof were edited` )
                        : String jwant ( json_stringify . cm json )
                        : String jhave ?? ( json_get m `capabilities` ) { T j → ( json_stringify j ) F → ( string_new ) }
                        ( __vf_check t ( string_eq jwant jhave )
                        `the capabilities are the ones the term, the core IR and caps.tsv give (list, classes, chains)` `` )
                        : i ncl ( cert_claim_count threads )
                        : String sen ( mj_get_str m ( string_data ( __vf_path `claims.` + ncl 1 `.sentence.en` ) ) )
                        : String sfi ( mj_get_str m ( string_data ( __vf_path `claims.` + ncl 1 `.sentence.fi` ) ) )
                        ( __vf_check t & ( string_eq sen ( cert_caps_sentence_en . . cm res doors ) ) ( string_eq sfi ( cert_caps_sentence_fi . . cm res doors ) )
                        `N.cap's sentences name exactly the classes it reaches` `` )
                    }
                    F e → ( __vf_bad t `the capabilities can be made again from the bundle` ( string_data e ) )
                }
            }
        } {
            ( __vf_check t & ! ( file_exists ( string_data ( nc_join bundle `Caps.lean` ) ) ) ! ( __vf_has m `capabilities` )
            `no Caps.lean and no capabilities, as the manifest records no N.cap proof` `` )
        }
        // Lean, again, and only on files every check above passed: Lean runs
        // code while it elaborates a file (`#eval`, `run_cmd`), so a file
        // the grammar, the template or a hash refused is never handed to it.
        ? > . t bad 0 {
            ( __vf_bad t `Lean checks Program.lean and Claims.lean` `not run: the bundle failed the checks above` )
            ? elab { ( __vf_bad t `Lean proves Cert.elab (Elab.lean) on the standard axioms` `not run` ) } {}
            ? caps { ( __vf_bad t `Lean proves Cert.n_cap (Caps.lean)` `not run` ) } {}
            ? drops { ( __vf_bad t `Lean proves Cert.drops_safe (Drops.lean)` `not run` ) } {}
            : ~ i c 0
            ~ < c nclaims {
                : String what ( string_from ( cert_claim_id c ) )
                ( string_push_str what `: the manifest's status is what Lean reports` )
                ( __vf_bad t ( string_data what ) `not checked` )
                = c + c 1
            }
            ^ ( __vf_end t )
        } {}
        : String work ( nc_join bundle `.build` )
        // A fresh directory for the one Lean file the check runs
        // (`cert_lean_check3`: the bundle's modules, combined).
        ?? ( dir_remove_all ( string_data work ) ) { T _ → {} F _ → {} }
        ( nc_mkdirs ( string_data work ) )
        : LeanRun lr ( cert_lean_check3 ( string_data . o lean ) ( string_data . o formal ) bundle ( string_data work ) elab caps drops )
        : b clean & . lr ran ! ( cert_lean_has_error . lr log )
        ( __vf_check t clean `Lean checks Program.lean and Claims.lean` ( string_data ( __vf_first . lr log ) ) )
        // The term is the kernel's: Lean proves Cert.elab again, in the same
        // run as the claims (and only an exit 0 counts).
        ? elab {
            ( __vf_check t ( cert_elab_proved lr ) `Lean proves Cert.elab (Elab.lean) on the standard axioms`
            ( string_data ( __vf_first . lr elab_log ) ) )
        } {}
        // Phase D: Lean proves Cert.drops_safe again under the profile's axioms.
        ? drops {
            = drops_proved_ok ( cert_drops_proved lr ( string_data prof ) )
            ( __vf_check t drops_proved_ok `Lean proves Cert.drops_safe (Drops.lean)`
            ( string_data ( __vf_first . lr drops_log ) ) )
        } {}
        // N.cap: Lean proves Cert.n_cap again, and its status and axioms are
        // the manifest's
        : String nst ( mj_get_str m ( string_data ( __vf_path `claims.` + nclaims 1 `.status` ) ) )
        ? caps {
            : b kp ( cert_caps_proved lr )
            ( __vf_check t kp `Lean proves Cert.n_cap (Caps.lean)` ( string_data ( __vf_first . lr caps_log ) ) )
            : ( Vec String ) kal ?? ( cert_lean_axioms . lr caps_log `Cert.n_cap` ) { T ax → ( cert_axiom_list ax ) F → ( vec_new [String] ) }
            : s kraw ? kp ( cert_status_of ( string_data prof ) kal ) `open`
            : String kst ( string_from ? & cond == 0 ( nurl_str_eq kraw `open` ) `assumed` kraw )
            ( __vf_check t ( string_eq kst nst ) `N.cap: the manifest's status is what Lean reports` ( string_data nst ) )
            : String kaxp ( __vf_path `claims.` + nclaims 1 `.axioms` )
            : ( Vec String ) mkal ?? ( json_get m ( string_data kaxp ) ) { T j → ( __vf_strs j ) F → ( vec_new [String] ) }
            ( __vf_check t ( string_eq ( string_join kal `, ` ) ( string_join mkal `, ` ) ) `N.cap: the manifest lists the axioms Lean lists` `` )
        } {
            ( __vf_check t ( nc_is nst `open` ) `N.cap is open, as the bundle holds no proof of it` ( string_data nst ) )
        }
        // F.model: Model.lean is fmodel's of Model.core, byte for byte, and
        // Lean proves its theorems again, on the standard axioms
        ( __vf_model t m bundle ( string_data . o lean ) ( string_data . o formal ) ( string_data work ) + nclaims 2 model )
        ?? ( dir_remove_all ( string_data work ) ) { T _ → {} F _ → {} }
        : ~ i c 0
        ~ < c nclaims {
            : String mid ( mj_get_str m ( string_data ( __vf_path `claims.` c `.id` ) ) )
            : String mst ( mj_get_str m ( string_data ( __vf_path `claims.` c `.status` ) ) )
            : String what ( string_from ( cert_claim_id c ) )
            ( string_push_str what `: the manifest's status is what Lean reports` )
            ? ! ( nc_is mid ( cert_claim_id c ) ) {
                ( __vf_bad t ( string_data what ) `the claims are not in the template's order` )
            } {
                ?? ( cert_lean_axioms . lr log ( cert_claim_lean c ) ) {
                    T ax → {
                        : ( Vec String ) al ( cert_axiom_list ax )
                        : s raw ? clean ( cert_status_of ( string_data prof ) al ) `open`
                        : String st ( string_from ? & cond == 0 ( nurl_str_eq raw `open` ) `assumed` raw )
                        : String detail ( string_from `Lean says ` )
                        ( string_push_str detail ( string_data st ) )
                        ( string_push_str detail ` (axioms: ` )
                        ( string_push_str detail ( string_data ax ) )
                        ( string_push_str detail `), the manifest says ` )
                        ( string_push_str detail ( string_data mst ) )
                        ( __vf_check t ( string_eq st mst ) ( string_data what ) ( string_data detail ) )
                        // and the axioms it lists are the ones Lean lists
                        : ( Vec String ) mal ( vec_new [String] )
                        : ~ i q 0
                        : ~ b qm T
                        ~ qm {
                            : String qs ( __vf_path `.axioms.` q `` )
                            : String qk ( __vf_path `claims.` c ( string_data qs ) )
                            ?? ( json_get m ( string_data qk ) ) {
                                T aj → { ( vec_push [String] mal ( string_from ( json_as_str aj ) ) ) = q + q 1 }
                                F → { = qm F }
                            }
                        }
                        : String wax ( string_join al `, ` )
                        : String hax ( string_join mal `, ` )
                        : String aw ( string_from ( cert_claim_id c ) )
                        ( string_push_str aw `: the manifest lists the axioms Lean lists` )
                        ( __vf_check t ( string_eq wax hax ) ( string_data aw ) ( string_data hax ) )
                    }
                    F → {
                        : String detail ( string_from `Lean reports no axioms for ` )
                        ( string_push_str detail ( cert_claim_lean c ) )
                        ( __vf_check t ( nc_is mst `open` ) ( string_data what ) ( string_data detail ) )
                    }
                }
            }
            = c + c 1
        }
    } {
        // Refused or unsupported: no proof may be in the bundle, and no
        // claim above `open`.
        : String plp ( nc_join bundle `Program.lean` )
        ? ( file_exists ( string_data plp ) ) { ( __vf_hash t m bundle `Program.lean` `program_lean` ) } {}
        ( __vf_check t ! ( file_exists ( string_data claims_path ) ) `no Claims.lean beside a program the checker did not accept` `` )
        : String nst0 ( mj_get_str m ( string_data ( __vf_path `claims.` + nclaims 1 `.status` ) ) )
        ( __vf_check t & & & ( nc_is nst0 `open` ) ! caps ! ( file_exists ( string_data ( nc_join bundle `Caps.lean` ) ) ) ! ( __vf_has m `capabilities` )
        `N.cap is open, with no Caps.lean, beside a program the checker did not accept` ( string_data nst0 ) )
        ( __vf_check t ! model `no Model.lean beside a program the checker did not accept` `` )
        : String mwork0 ( nc_join bundle `.build` )
        ( __vf_model t m bundle ( string_data . o lean ) ( string_data . o formal ) ( string_data mwork0 ) + nclaims 2 F )
        : ~ i c 0
        ~ < c nclaims {
            : String mst ( mj_get_str m ( string_data ( __vf_path `claims.` c `.status` ) ) )
            : String what ( string_from ( cert_claim_id c ) )
            ( string_push_str what ` is open` )
            ( __vf_check t ( nc_is mst `open` ) ( string_data what ) ( string_data mst ) )
            = c + c 1
        }
    }
    // Phase D: verify every own function's `binary` / `binary_reason` and
    // every M claim's `binary_status` / `effective_status` against the
    // recomputed extraction and Drops.lean check.
    : b acc_d ( nc_is verdict `accepted` )
    : ( Vec String ) bin_st_w ( vec_new [String] )
    : ~ b cov_bin_ok T
    : ~ String cov_bin_err ( string_new )
    : ~ i fj 0
    ~ < fj nf_d {
        : i b_fst ? & has_ll < fj ( vec_len [i] . de_d fn_status ) ( vec_at [i] . de_d fn_status fj ) 1
        : String b_fwhy ? & has_ll < fj ( vec_len [String] . de_d fn_reason ) ( string_clone ( vec_at [String] . de_d fn_reason fj ) ) ( string_new )
        : s bst_w ( cert_fn_bin_st has_ll b_fst acc_d drops_proved_ok ( string_data prof ) )
        : String bwhy_w ( cert_fn_bin_why has_ll b_fst b_fwhy acc_d drops_proved_ok ( string_new ) )
        ( vec_push [String] bin_st_w ( string_from bst_w ) )
        : String have_bst ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` fj `.binary` ) ) )
        : String have_bwhy ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` fj `.binary_reason` ) ) )
        // The row is the function the status was computed for.
        : String have_fn ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` fj `.name` ) ) )
        : String have_ff ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` fj `.file` ) ) )
        : String have_fl ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` fj `.line` ) ) )
        : FnRow frd ( vec_at [FnRow] fns_d fj )
        : b same_fn & & ( string_eq have_fn . frd name ) ( string_eq have_ff . frd file ) ( string_eq have_fl . frd line )
        ? ! same_fn {
            ? cov_bin_ok {
                = cov_bin_ok F
                = cov_bin_err ( string_from `coverage.functions.` )
                ( string_push_int cov_bin_err fj )
                ( string_push_str cov_bin_err ` is not ` )
                ( string_push_str cov_bin_err ( string_data . frd name ) )
                ( string_push_str cov_bin_err ` (` )
                ( string_push_str cov_bin_err ( string_data . frd file ) )
                ( string_push_str cov_bin_err `:` )
                ( string_push_str cov_bin_err ( string_data . frd line ) )
                ( string_push_str cov_bin_err `)` )
            } {}
        } {}
        ? ! ( nc_is have_bst bst_w ) {
            ? cov_bin_ok {
                = cov_bin_ok F
                = cov_bin_err ( string_clone . ( vec_at [FnRow] fns_d fj ) name )
                ( string_push_str cov_bin_err `: manifest has ` )
                ( string_push_str cov_bin_err ( string_data have_bst ) )
                ( string_push_str cov_bin_err `, expected ` )
                ( string_push_str cov_bin_err bst_w )
            } {}
        } {
            : b why_ok ? & & & has_ll == b_fst 0 acc_d ! drops_proved_ok
            ( string_starts_with have_bwhy `Lean did not prove Cert.drops_safe: ` )
            ( string_eq have_bwhy bwhy_w )
            ? ! why_ok {
                ? cov_bin_ok {
                    = cov_bin_ok F
                    = cov_bin_err ( string_clone . ( vec_at [FnRow] fns_d fj ) name )
                    ( string_push_str cov_bin_err `: binary_reason differs` )
                } {}
            } {}
        }
        = fj + fj 1
    }
    ? ( __vf_has m ( string_data ( __vf_path `coverage.functions.` nf_d `` ) ) ) {
        = cov_bin_ok F
        = cov_bin_err ( string_from `extra entries in coverage.functions` )
    } {}
    ( __vf_check t cov_bin_ok `coverage.functions binary statuses match Phase D extraction` ( string_data cov_bin_err ) )
    // Each own function's status and reason, and the counts beside them,
    // made again (AGORA-1069): from the verdict and the M claims' statuses
    // this verify checked against Lean, and Program.lean's assumed
    // functions, as certify writes them — they were checked against an
    // enum and counted as numbers only, so a function's status raised or a
    // count inflated verified, and `nurl-cert coverage` summed it. An
    // accepted program's functions have the program's status
    // (cert_cov_status) and reason; a conditional one's assumed functions
    // are `unsupported`. A program not accepted has none above `open` (a
    // refused one's are `refused`): which of its functions the translation
    // covered is the translator's to say, which --rebuild runs again.
    : ( Vec String ) mst_c ( vec_new [String] )
    : ~ i mi 0
    ~ < mi nclaims {
        ( vec_push [String] mst_c ( mj_get_str m ( string_data ( __vf_path `claims.` mi `.status` ) ) ) )
        = mi + mi 1
    }
    : String fst_c ( cert_cov_status verdict mst_c cond ( string_data prof ) )
    : String preason ( mj_get_str m `program.reason` )
    : b refused_v ( nc_is verdict `refused` )
    : ( Vec String ) ckeys ( vec_new [String] )
    : ( Vec i ) ccounts ( vec_new [i] )
    : ~ b cst_ok T
    : ~ String cst_err ( string_new )
    // (an assumed function's index is Program.lean's, which counts the
    // library functions taken in, AGORA-1187: an own row is found by its
    // name, among the assumed rows of the program's own files)
    : i na_c ( vec_len [AssumedRow] assumed_rows )
    : ~ i fk 0
    ~ < fk nf_d {
        : String hst ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` fk `.status` ) ) )
        : String hwhy ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` fk `.reason` ) ) )
        ( cert_cov_count ckeys ccounts ( string_data hst ) )
        : ~ b assumed_f F
        ? cond {
            : ~ i ak 0
            ~ < ak na_c {
                : AssumedRow ar ( vec_at [AssumedRow] assumed_rows ak )
                ? & ! ( string_starts_with . ar loc `stdlib/` ) ( string_eq . ar name . ( vec_at [FnRow] fns_d fk ) name ) { = assumed_f T } {}
                = ak + ak 1
            }
        } {}
        : ~ b good T
        // (one no run enters is `unreached`, whatever the verdict is, and no
        // other function is)
        : b left_f ( reach_left . rc left ( string_data . ( vec_at [FnRow] fns_d fk ) name ) )
        ? | left_f ( nc_is hst `unreached` ) { = good & & left_f ( nc_is hst `unreached` ) ( nc_is hwhy CERT_UNREACHED ) } {
            ? acc_d {
                // (AGORA-1644: a function with no place in the term is `unsupported`,
                // for the reason the translation gives now)
                ? ( reach_left . tr0 cut ( string_data . ( vec_at [FnRow] fns_d fk ) name ) ) {
                    = good & ( nc_is hst `unsupported` ) ( string_eq hwhy ( cert_miss_why . tr0 miss ( string_data . ( vec_at [FnRow] fns_d fk ) name ) ) )
                } { ? assumed_f {
                        // (…so is an open `main`: the row of what is assumed
                        // of it is made from this one)
                        = good & ( nc_is hst `unsupported` ) | ! & ( cert_open ptext0 ) ( nc_is . ( vec_at [FnRow] fns_d fk ) name `main` ) ( string_eq hwhy ( cert_miss_why . tr0 miss `main` ) )
                    } {
                        = good & ( string_eq hst fst_c ) ( string_eq hwhy preason )
                    } }
            } {
                : b low | | ( nc_is hst `open` ) ( nc_is hst `unsupported` ) ( nc_is hst `error` )
                = good ? refused_v | low ( nc_is hst `refused` ) low
            }
        }
        ? & ! good cst_ok {
            = cst_ok F
            = cst_err ( string_clone . ( vec_at [FnRow] fns_d fk ) name )
            ( string_push_str cst_err `: manifest has ` )
            ( string_push_str cst_err ( string_data hst ) )
            ? & acc_d ! assumed_f {
                ( string_push_str cst_err `, expected ` )
                ( string_push_str cst_err ( string_data fst_c ) )
                ? ! ( string_eq hwhy preason ) { ( string_push_str cst_err ` (its reason is not the program's)` ) } {}
            } {}
        } {}
        = fk + fk 1
    }
    // The counts: exactly the statuses of coverage.functions, each its number.
    : ( Vec String ) ckm ?? ( json_get m `coverage` ) { T j → ( json_obj_keys j ) F → ( vec_new [String] ) }
    : ~ i nck 0
    : ~ i ci 0
    ~ < ci ( vec_len [String] ckm ) {
        : String key ( string_clone ( vec_at [String] ckm ci ) )
        ? ! ( nc_is key `functions` ) {
            = nck + nck 1
            : ~ i want -1
            : ~ i kk 0
            ~ < kk ( vec_len [String] ckeys ) {
                ? ( string_eq ( vec_at [String] ckeys kk ) key ) { = want ( vec_at [i] ccounts kk ) } {}
                = kk + kk 1
            }
            : String kpath ( string_from `coverage.` )
            ( string_push_str kpath ( string_data key ) )
            : i have ?? ( json_get m ( string_data kpath ) ) { T v → ( json_as_int v ) F → -2 }
            ? & cst_ok | < want 0 != have want {
                = cst_ok F
                = cst_err ( string_from `coverage.` )
                ( string_push_str cst_err ( string_data key ) )
                ( string_push_str cst_err ` is ` )
                ( string_push_int cst_err have )
                ( string_push_str cst_err `, coverage.functions has ` )
                ( string_push_int cst_err ? < want 0 0 want )
            } {}
        } {}
        = ci + ci 1
    }
    ? & cst_ok != nck ( vec_len [String] ckeys ) {
        = cst_ok F
        = cst_err ( string_from `a status of coverage.functions has no count beside them` )
    } {}
    ( __vf_check t cst_ok `coverage.functions statuses, reasons and counts are the claims' and the verdict's` ( string_data cst_err ) )
    : s bin_agg_w ( cert_agg_binary_status bin_st_w fns_d . rc left )
    : ~ b mbin_ok T
    : ~ String mbin_err ( string_new )
    : ~ i mc 0
    ~ < mc nclaims {
        : String have_bs ( mj_get_str m ( string_data ( __vf_path `claims.` mc `.binary_status` ) ) )
        : String have_es ( mj_get_str m ( string_data ( __vf_path `claims.` mc `.effective_status` ) ) )
        : String have_st ( mj_get_str m ( string_data ( __vf_path `claims.` mc `.status` ) ) )
        : s want_es ( cert_m_effective_status ( string_data have_st ) bin_agg_w )
        ? | ! ( nc_is have_bs bin_agg_w ) ! ( nc_is have_es want_es ) {
            ? mbin_ok {
                = mbin_ok F
                = mbin_err ( string_from ( cert_claim_id mc ) )
                ( string_push_str mbin_err `: binary_status/effective_status mismatch` )
            } {}
        } {}
        = mc + mc 1
    }
    ( __vf_check t mbin_ok `M claims binary_status and effective_status match Phase D` ( string_data mbin_err ) )
    // --rebuild: the term is the source's. nurlc's core IR of the source
    // again, and the translation of it again, byte for byte: what a plain
    // verify takes from the translation ledger row, checked.
    ? . o rebuild {
        : String src ( mj_get_str m `program.source` )
        // from the program's root (--root, else the working directory), as
        // certify ran it (AGORA-1032): the library from --stdlib, a
        // package's deps/ from the root, the program by its name there
        : String back ?? ( env_cwd ) { T c → c F _ → ( string_from `/` ) }
        : b env_ok ( cert_nurlc_env ( string_data . o stdlib ) )
        : b in_root ?? ( env_chdir ( string_data . o root ) ) { T _ → T F _ → F }
        : b root_ok & & env_ok in_root ( cert_root_ok ( string_data . o stdlib ) )
        ( __vf_check t root_ok `--rebuild: nurlc runs from the program's root (--root), which holds no stdlib/ but the library's` ( string_data . o root ) )
        : ( Vec String ) a1 ( vec_new [String] )
        ( vec_push [String] a1 ( string_from `--emit-core` ) )
        : String tag ( rand_hex_str 16 )
        : String tag_arg ( string_from `--list-sources=` )
        ( string_push_str tag_arg ( string_data tag ) )
        ( vec_push [String] a1 tag_arg )
        ( vec_push [String] a1 ( string_clone src ) )
        // (no compile from a root that failed that check: nurlc would read
        // its files; the checks below then fail on a run never started)
        : Run r1 ? root_ok ( cert_nurlc_core ( string_data . o nurlc ) a1 ) @ Run { F -1 ( string_new ) ( string_new ) }
        // and Model.core, where the bundle holds one: nurlc's value-carrying
        // core IR of the same sources, from the same root, as certify ran it
        : b has_mcore ( file_exists ( string_data ( nc_join bundle `Model.core` ) ) )
        : ( Vec String ) a2 ( vec_new [String] )
        ( vec_push [String] a2 ( string_from `--emit-core=values` ) )
        : String tag2 ( rand_hex_str 16 )
        : String tag2_arg ( string_from `--list-sources=` )
        ( string_push_str tag2_arg ( string_data tag2 ) )
        ( vec_push [String] a2 tag2_arg )
        ( vec_push [String] a2 ( string_clone src ) )
        : Run r2 ? & root_ok has_mcore ( cert_nurlc_core ( string_data . o nurlc ) a2 ) @ Run { F -1 ( string_new ) ( string_new ) }
        ?? ( env_chdir ( string_data back ) ) { T _ → {} F _ → {} }
        : String core_have ?? ( nc_read ( string_data ( nc_join bundle `Program.core` ) ) ) { T x → x F → ( string_new ) }
        ( __vf_check t & & . r1 started == . r1 code 0 ( string_eq . r1 out core_have )
        `--rebuild: nurlc makes Program.core from the sources again` `` )
        // and the bytes that compile read are the recorded ones: the hashes
        // of its own snapshots, in the same run, against the manifest's
        : ( Vec String ) rp ( vec_new [String] )
        : ( Vec String ) rs ( vec_new [String] )
        : ( Vec String ) rrest ( vec_new [String] )
        : ( Vec i ) rnl ( vec_new [i] )
        : b rec_ok ( cert_records . r1 err ( string_data tag ) rp rs rnl rrest )
        : ( Vec String ) mp ( vec_new [String] )
        : ( Vec String ) ms ( vec_new [String] )
        : ~ i q 0
        ~ ( __vf_has m ( string_data ( __vf_path `hashes.sources.` q `` ) ) ) {
            ( vec_push [String] mp ( mj_get_str m ( string_data ( __vf_path `hashes.sources.` q `.path` ) ) ) )
            ( vec_push [String] ms ( mj_get_str m ( string_data ( __vf_path `hashes.sources.` q `.sha256` ) ) ) )
            = q + q 1
        }
        ( __vf_check t & & rec_ok ( cert_same rp mp ) ( cert_same rs ms )
        `--rebuild: the compile read exactly the recorded source bytes` `` )
        ? has_mcore {
            : String mcore_have ?? ( nc_read ( string_data ( nc_join bundle `Model.core` ) ) ) { T x → x F → ( string_new ) }
            ( __vf_check t & & . r2 started == . r2 code 0 ( string_eq . r2 out mcore_have )
            `--rebuild: nurlc makes Model.core from the sources again (--emit-core=values)` `` )
            : ( Vec String ) mrp ( vec_new [String] )
            : ( Vec String ) mrs ( vec_new [String] )
            : ( Vec String ) mrrest ( vec_new [String] )
            : ( Vec i ) mrnl ( vec_new [i] )
            : b mrec_ok ( cert_records . r2 err ( string_data tag2 ) mrp mrs mrnl mrrest )
            ( __vf_check t & & mrec_ok ( cert_same mrp mp ) ( cert_same mrs ms )
            `--rebuild: the Model.core compile read exactly the recorded source bytes` `` )
        } {}
        : String plp ( nc_join bundle `Program.lean` )
        ? ( file_exists ( string_data plp ) ) {
            // (AGORA-1305) a bundle with a stub reads no library body (a
            // probe in certify may have found the checker refuses one:
            // `cert_probe_refused`)
            : Translated tr ( cert_translate . rc core T ! cond )
            : String lean_have ?? ( nc_read ( string_data plp ) ) { T x → x F → ( string_new ) }
            ( __vf_check t & . tr ok ( string_eq . tr lean lean_have )
            `--rebuild: the translation makes Program.lean from Program.core again` `` )
        } {}
    } {}

    // M.unsafe is the report's, never more than assumed.
    : String uid ( mj_get_str m ( string_data ( __vf_path `claims.` nclaims `.id` ) ) )
    : String ust ( mj_get_str m ( string_data ( __vf_path `claims.` nclaims `.status` ) ) )
    : b has_ir ?? ( json_get m `hashes.llvm_ir` ) { T _ → T F → F }
    : s uwant ? has_ir `assumed` `open`
    ( __vf_check t & ( nc_is uid `M.unsafe` ) ( nc_is ust uwant ) `M.unsafe is assumed (nurlc's report, not a theorem), open without one` ( string_data ust ) )
    : String nid ( mj_get_str m ( string_data ( __vf_path `claims.` + nclaims 1 `.id` ) ) )
    ( __vf_check t ( nc_is nid `N.cap` ) `the claim after M.unsafe is N.cap` ( string_data nid ) )
    : String fid ( mj_get_str m ( string_data ( __vf_path `claims.` + nclaims 2 `.id` ) ) )
    ( __vf_check t ( nc_is fid `F.model` ) `the claim after N.cap is F.model` ( string_data fid ) )
    : String xk ( __vf_path `claims.` + nclaims 3 `.id` )
    : b extra ?? ( json_get m ( string_data xk ) ) { T _ → T F → F }
    ( __vf_check t ! extra `the manifest claims nothing beyond the template's claims` `` )

    ^ ( __vf_end t )
}

// F.model (AGORA-1022), claim `c`: with Model.lean (`model`), its files
// are the hashed ones, Model.lean is the one fmodel writes of Model.core,
// and Lean proves pv_cert, vp_erase and Prog.model_main_eq on the standard
// axioms, which the claim lists; without it, neither file is there and
// the claim is open.
@ __vf_model inout Tally t Json m s bundle s lean s formal s work i c b model → v {
    : String mst ( mj_get_str m ( string_data ( __vf_path `claims.` c `.status` ) ) )
    : b has_ml ( file_exists ( string_data ( nc_join bundle `Model.lean` ) ) )
    : b has_mc ( file_exists ( string_data ( nc_join bundle `Model.core` ) ) )
    ? ! model {
        ( __vf_check t & & ! has_ml ! has_mc ( nc_is mst `open` ) `F.model is open, with no Model.lean or Model.core` ( string_data mst ) )
        ^ v
    } {}
    : i bad0 . t bad
    ( __vf_hash t m bundle `Model.core` `model_core` )
    ( __vf_hash t m bundle `Model.lean` `model_lean` )
    : String core ?? ( nc_read ( string_data ( nc_join bundle `Model.core` ) ) ) { T x → x F → ( string_new ) }
    : String have ?? ( nc_read ( string_data ( nc_join bundle `Model.lean` ) ) ) { T x → x F → ( string_new ) }
    : String want ?? ( fmodel_bundle ( string_data core ) ) { T x → x F e → e }
    ( __vf_check t ( string_eq want have ) `Model.lean is the one fmodel writes of Model.core, byte for byte` `its term, model or statements were edited` )
    // A Model.lean that failed a check above is the bundle's text, not
    // fmodel's: Lean never elaborates it (its commands could run anything).
    ? != . t bad bad0 {
        ( __vf_bad t `Lean proves pv_cert, vp_erase and Prog.model_main_eq (Model.lean) on the standard axioms` `not run: Model.lean or Model.core was rejected above` )
        ^ v
    } {}
    ?? ( dir_remove_all work ) { T _ → {} F _ → {} }
    ( nc_mkdirs work )
    : ModelRun mr ( cert_lean_model lean formal bundle work )
    ?? ( dir_remove_all work ) { T _ → {} F _ → {} }
    ( __vf_check t . mr proved `Lean proves pv_cert, vp_erase and Prog.model_main_eq (Model.lean) on the standard axioms` ( string_data . mr why ) )
    ( __vf_check t ( nc_is mst `proved` ) `F.model is proved, as Lean reports` ( string_data mst ) )
    : String maxp ( __vf_path `claims.` c `.axioms` )
    : ( Vec String ) mal ?? ( json_get m ( string_data maxp ) ) { T j → ( __vf_strs j ) F → ( vec_new [String] ) }
    ( __vf_check t ( string_eq ( string_join . mr axioms `, ` ) ( string_join mal `, ` ) ) `F.model: the manifest lists the axioms Lean lists` `` )
}

@ __vf_end Tally t → i {
    ? == . t bad 0 {
        ( nurl_println `verified` )
        ^ 0
    } {}
    ( nurl_print `NOT verified: ` )
    ( nurl_print_int . t bad )
    ( nurl_println ` check(s) failed` )
    ^ 1
}

// ── The manifest's shape ─────────────────────────────────────────────
//
// What docs/dev/certificate.schema.json requires, checked here (verify
// needs no Python): the top-level members and no others, every required
// field, the claims in the template's order with the template's ids,
// names, sentences and premises, and the trust ledger exactly as certify
// writes it for this profile and these unsafe rows. A manifest that drops
// or rewrites what the claims rest on does not verify.

// A bundle names no machine's paths (AGORA-1032): the program, every
// source and every function's file by a name relative to the program's
// root (or `stdlib/…`), and the binary by its file name only. A bundle made
// on one machine is read on others; a path of the one it was made on means
// nothing there and tells what it should not.
// Does `text` (a reason: the words of an error) name a path of the
// machine — a word that starts `/`, `\` or a drive (`C:\`, `C:/`), after
// any opening quote or bracket? (AGORA-1069: Lean's messages named the
// bundle's `.build/All.lean` by the machine's path.)
@ __vf_names_machine_path s text → b {
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        : b start | == k 0 | | == ( slice_byte t - k 1 ) 32 == ( slice_byte t - k 1 ) 10 == ( slice_byte t - k 1 ) 9
        ? start {
            : ~ i q k
            ~ & < q n | | | == ( slice_byte t q ) 40 == ( slice_byte t q ) 96 == ( slice_byte t q ) 39 | == ( slice_byte t q ) 34 == ( slice_byte t q ) 91 { = q + q 1 }
            : i d ( slice_byte t q )
            ? | == d 47 == d 92 { ^ T } {}
            : b letter | & >= d 65 <= d 90 & >= d 97 <= d 122
            ? & & letter == ( slice_byte t + q 1 ) 58 | == ( slice_byte t + q 2 ) 47 == ( slice_byte t + q 2 ) 92 { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

@ __vf_portable inout Tally t Json m → v {
    // (a flag, not the name's text: an empty name is rejected too)
    : ~ b bad F
    : ~ String badp ( string_new )
    : String ps ( mj_get_str m `program.source` )
    ? ! ( nc_portable_name ( string_data ps ) ) { = bad T = badp ( string_from `program.source ` ) ( string_push_str badp ( string_data ps ) ) } {}
    : ~ i q 0
    ~ ( __vf_has m ( string_data ( __vf_path `hashes.sources.` q `` ) ) ) {
        : String sp ( mj_get_str m ( string_data ( __vf_path `hashes.sources.` q `.path` ) ) )
        ? & ! bad ! ( nc_portable_name ( string_data sp ) ) { = bad T = badp ( string_from `hashes.sources ` ) ( string_push_str badp ( string_data sp ) ) } {}
        = q + q 1
    }
    = q 0
    ~ ( __vf_has m ( string_data ( __vf_path `coverage.functions.` q `` ) ) ) {
        : String fp ( mj_get_str m ( string_data ( __vf_path `coverage.functions.` q `.file` ) ) )
        ? & ! bad ! ( nc_portable_name ( string_data fp ) ) { = bad T = badp ( string_from `coverage.functions.file ` ) ( string_push_str badp ( string_data fp ) ) } {}
        = q + q 1
    }
    ? ( __vf_has m `hashes.binary` ) {
        : String bp ( mj_get_str m `hashes.binary.path` )
        : b plain & ( nc_portable_name ( string_data bp ) ) ! ( string_contains bp `/` )
        ? & ! bad ! plain { = bad T = badp ( string_from `hashes.binary.path ` ) ( string_push_str badp ( string_data bp ) ) } {}
    } {}
    ? ( __vf_has m `build` ) {
        : String bcc ( mj_get_str m `build.cc` )
        ? & ! bad ! ( cert_portable_cc ( string_data bcc ) ) { = bad T = badp ( string_from `build.cc ` ) ( string_push_str badp ( string_data bcc ) ) } {}
    } {}
    // ... and no error's words do either: program.reason, every claim's
    // and every function's reason (AGORA-1069).
    : ( Vec String ) rs ( vec_new [String] )
    ( vec_push [String] rs ( string_from `program.reason` ) )
    = q 0
    ~ ( __vf_has m ( string_data ( __vf_path `claims.` q `` ) ) ) {
        ( vec_push [String] rs ( __vf_path `claims.` q `.reason` ) )
        = q + q 1
    }
    = q 0
    ~ ( __vf_has m ( string_data ( __vf_path `coverage.functions.` q `` ) ) ) {
        ( vec_push [String] rs ( __vf_path `coverage.functions.` q `.reason` ) )
        = q + q 1
    }
    : i rn ( vec_len [String] rs )
    = q 0
    ~ & < q rn ! bad {
        : String key ( string_clone ( vec_at [String] rs q ) )
        ? ( __vf_has m ( string_data key ) ) {
            : String rt ( mj_get_str m ( string_data key ) )
            ? ( __vf_names_machine_path ( string_data rt ) ) { = bad T = badp ( string_clone key ) ( string_push_str badp ` ` ) ( string_push_str badp ( string_data rt ) ) } {}
        } {}
        = q + q 1
    }
    ( __vf_check t ! bad `the bundle names no machine's paths: every file relative to the program's root` ( string_data badp ) )
}

@ __vf_has Json m s path → b { ^ ?? ( json_get m path ) { T _ → T F → F } }

@ __vf_structure inout Tally t Json m s prof b threads b cond b globs b elab b marked ( Vec String ) enc ( Vec String ) assumed_ids ( Vec AssumedRow ) assumed_rows ( Vec String ) lib_premise_ids ( Vec LibSumRow ) lib_sums b caps b drops b has_build ( Vec String ) core_urows i n_left b open ( Vec String ) holes ( Vec String ) hidden → v {
    // the top-level members, exactly
    : ( Vec String ) keys ( json_obj_keys m )
    : String wbase ( string_from `schema tool profile program claims coverage hashes versions ledger` )
    ? caps { ( string_push_str wbase ` capabilities` ) } {}
    ? has_build { ( string_push_str wbase ` build` ) } {}
    : ( Vec String ) want ( string_split wbase ` ` )
    ( nc_sort keys )
    ( nc_sort want )
    ( __vf_check t ( cert_same keys want ) `the manifest has the schema's members and no others` ( string_data ( string_join keys ` ` ) ) )
    // every object: its required members, no others; the leaves' types and
    // the values the schema fixes
    : ~ String bad ( string_new )
    ( __vf_obj m `tool` `name version` `` bad )
    ( __vf_obj m `program` `source verdict reason slots` `` bad )
    ( __vf_obj m `hashes` `sources core_ir` `llvm_ir program_lean claims_lean elab_lean drops_lean caps_lean caps_tsv model_core model_lean object binary` bad )
    ( __vf_obj m `versions` `nurlc formal_tree formal_commit lean_toolchain` `` bad )
    ? ! ( nc_is ( mj_get_str m `tool.name` ) `nurl-cert` ) { ( string_push_str bad `tool.name ` ) } {}
    ( __vf_strings m `tool.version program.source program.verdict program.reason hashes.core_ir versions.nurlc versions.formal_tree versions.formal_commit versions.lean_toolchain` bad )
    ? ! ( __vf_enum ( mj_get_str m `program.verdict` ) `accepted refused unsupported error` ) { ( string_push_str bad `program.verdict ` ) } {}
    ? ! ?? ( json_get m `program.slots` ) { T j → ( __vf_count j ) F → F } { ( string_push_str bad `program.slots ` ) } {}
    ( __vf_sha m `hashes.core_ir` T bad )
    ( __vf_sha m `hashes.llvm_ir` F bad )
    ( __vf_sha m `hashes.program_lean` F bad )
    ( __vf_sha m `hashes.claims_lean` F bad )
    ( __vf_sha m `hashes.elab_lean` F bad )
    ( __vf_sha m `hashes.drops_lean` drops bad )
    ( __vf_sha m `hashes.caps_lean` F bad )
    ( __vf_sha m `hashes.caps_tsv` caps bad )
    ( __vf_sha m `hashes.model_core` ( __vf_has m `hashes.model_lean` ) bad )
    ? != ( __vf_has m `hashes.model_core` ) ( __vf_has m `hashes.model_lean` ) { ( string_push_str bad `hashes.model_core/model_lean ` ) } {}
    ( __vf_sha m `hashes.object` has_build bad )
    ? != has_build ( __vf_has m `hashes.object` ) { ( string_push_str bad `build/hashes.object ` ) } {}
    ? has_build {
        ( __vf_obj m `build` `cc flags` `nurlc_flags` bad )
        ( __vf_strings m `build.cc` bad )
        ( __vf_str_array m `build.flags` bad )
        ? ( __vf_has m `build.nurlc_flags` ) { ( __vf_str_array m `build.nurlc_flags` bad ) } {}
        // only nurl.sh's target switches
        : ~ i nfi 0
        ~ ( __vf_has m ( string_data ( __vf_path `build.nurlc_flags.` nfi `` ) ) ) {
            : String nf ( mj_get_str m ( string_data ( __vf_path `build.nurlc_flags.` nfi `` ) ) )
            ? ! | ( nc_is nf `--target=aarch64` ) ( nc_is nf `--no-cpu-dispatch` ) {
                ( string_push_str bad `build.nurlc_flags ` )
            } {}
            = nfi + nfi 1
        }
    } {}
    ? caps {
        ( __vf_obj m `capabilities` `runs functions classes` `` bad )
        : ( Vec String ) carr ( string_split ( string_from `capabilities.runs capabilities.functions capabilities.classes` ) ` ` )
        : i nca ( vec_len [String] carr )
        : ~ i ca 0
        ~ < ca nca {
            : String cpth ( string_clone ( vec_at [String] carr ca ) )
            : b isa ?? ( json_get m ( string_data cpth ) ) { T j → ( json_is_arr j ) F → F }
            ? ! isa {
                ( string_push_str bad ( string_data cpth ) )
                ( string_push_str bad `(not an array) ` )
            } {}
            = ca + ca 1
        }
    } {}
    ( __vf_sha m `versions.formal_tree` T bad )
    ? ( __vf_has m `hashes.binary` ) {
        ( __vf_obj m `hashes.binary` `path sha256` `` bad )
        ( __vf_strings m `hashes.binary.path` bad )
        ( __vf_sha m `hashes.binary.sha256` T bad )
    } {}
    : ~ i q 0
    ~ ( __vf_has m ( string_data ( __vf_path `hashes.sources.` q `` ) ) ) {
        : String sp ( __vf_path `hashes.sources.` q `` )
        ( __vf_obj m ( string_data sp ) `path sha256` `` bad )
        : String spp ( __vf_path `hashes.sources.` q `.path` )
        ( __vf_strings m ( string_data spp ) bad )
        : String sps ( __vf_path `hashes.sources.` q `.sha256` )
        ( __vf_sha m ( string_data sps ) T bad )
        = q + q 1
    }
    ? == q 0 { ( string_push_str bad `hashes.sources ` ) } {}
    : i nmc ( cert_claim_count threads )
    : i ncl + nmc 3
    : ~ i c 0
    ~ < c ncl {
        : String cp ( __vf_path `claims.` c `` )
        ? < c nmc {
            ( __vf_obj m ( string_data cp ) `id lean status binary_status effective_status sentence reason axioms premises` `` bad )
            : String cbs ( __vf_path `claims.` c `.binary_status` )
            ? ! ( __vf_enum ( mj_get_str m ( string_data cbs ) ) `proved-path-model validated unsupported` ) {
                ( string_push_str bad ( string_data cbs ) )
                ( string_push_str bad ` ` )
            } {}
            : String ces ( __vf_path `claims.` c `.effective_status` )
            ? ! ( __vf_enum ( mj_get_str m ( string_data ces ) ) `proved validated assumed open refuted not-claimed` ) {
                ( string_push_str bad ( string_data ces ) )
                ( string_push_str bad ` ` )
            } {}
        } {
            ( __vf_obj m ( string_data cp ) `id lean status sentence reason axioms premises` `` bad )
        }
        : String csp ( __vf_path `claims.` c `.sentence` )
        ( __vf_obj m ( string_data csp ) `en fi` `` bad )
        : String cr ( __vf_path `claims.` c `.reason` )
        ( __vf_strings m ( string_data cr ) bad )
        : String cst ( __vf_path `claims.` c `.status` )
        ? ! ( __vf_enum ( mj_get_str m ( string_data cst ) ) `proved validated assumed open refuted not-claimed` ) {
            ( string_push_str bad ( string_data cst ) )
            ( string_push_str bad ` ` )
        } {}
        : String cax ( __vf_path `claims.` c `.axioms` )
        ( __vf_str_array m ( string_data cax ) bad )
        = c + c 1
    }
    // coverage: the functions, and counts beside them
    : ( Vec String ) ck ?? ( json_get m `coverage` ) { T j → ( json_obj_keys j ) F → ( vec_new [String] ) }
    : i nck ( vec_len [String] ck )
    : ~ b has_fns F
    : ~ i z 0
    ~ < z nck {
        ?? ( vec_get [String] ck z ) {
            T key → {
                ? ( nc_is key `functions` ) { = has_fns T } {
                    : String kp ( string_from `coverage.` )
                    ( string_push_str kp ( string_data key ) )
                    ? ! ?? ( json_get m ( string_data kp ) ) { T j → ( __vf_count j ) F → F } {
                        ( string_push_str bad ( string_data kp ) )
                        ( string_push_str bad ` ` )
                    } {}
                }
            }
            F _ → {}
        }
        = z + z 1
    }
    ? ! has_fns { ( string_push_str bad `coverage.functions ` ) } {}
    // the arrays are arrays: a null one would skip its rows' checks
    : ( Vec String ) arrs ( string_split ( string_from `coverage.functions claims ledger hashes.sources` ) ` ` )
    : i na ( vec_len [String] arrs )
    : ~ i y 0
    ~ < y na {
        ?? ( vec_get [String] arrs y ) {
            T ap → {
                : b is_arr ?? ( json_get m ( string_data ap ) ) { T j → ( json_is_arr j ) F → F }
                ? ! is_arr {
                    ( string_push_str bad ( string_data ap ) )
                    ( string_push_str bad `(not an array) ` )
                } {}
            }
            F _ → {}
        }
        = y + y 1
    }
    : ~ i f 0
    ~ ( __vf_has m ( string_data ( __vf_path `coverage.functions.` f `` ) ) ) {
        : String fp ( __vf_path `coverage.functions.` f `` )
        ( __vf_obj m ( string_data fp ) `name file line lines status reason binary binary_reason` `` bad )
        : String flp ( __vf_path `coverage.functions.` f `.lines` )
        ? ! ?? ( json_get m ( string_data flp ) ) { T j → ( __vf_count j ) F → F } { ( string_push_str bad ( string_data flp ) ) ( string_push_str bad ` ` ) } {}
        : String fps ( string_from `` )
        ( string_push_str fps ( string_data ( __vf_path `coverage.functions.` f `.name ` ) ) )
        ( string_push_str fps ( string_data ( __vf_path `coverage.functions.` f `.file ` ) ) )
        ( string_push_str fps ( string_data ( __vf_path `coverage.functions.` f `.line ` ) ) )
        ( string_push_str fps ( string_data ( __vf_path `coverage.functions.` f `.reason ` ) ) )
        ( string_push_str fps ( string_data ( __vf_path `coverage.functions.` f `.binary_reason` ) ) )
        ( __vf_strings m ( string_data fps ) bad )
        : String fs ( __vf_path `coverage.functions.` f `.status` )
        ? ! ( __vf_enum ( mj_get_str m ( string_data fs ) ) `proved validated conditional open refused unsupported unreached error` ) {
            ( string_push_str bad ( string_data fs ) )
            ( string_push_str bad ` ` )
        } {}
        : String fb ( __vf_path `coverage.functions.` f `.binary` )
        ? ! ( __vf_enum ( mj_get_str m ( string_data fb ) ) `proved-path-model validated unsupported` ) {
            ( string_push_str bad ( string_data fb ) )
            ( string_push_str bad ` ` )
        } {}
        = f + f 1
    }
    ( __vf_check t == 0 ( string_len bad ) `every member is the schema's, with its required fields and value types` ( string_data bad ) )
    // (the `unsafe-<n>` rows, one for each `unsafe` record of Program.core:
    // the M claims and N.cap name each in their premises, and M.unsafe's
    // sentence says whether there is any)
    : i nus ( vec_len [String] core_urows )
    // the claims: the template's, in its order
    : i nc ( cert_claim_count threads )
    : ~ b claims_ok T
    : ~ i c 0
    ~ <= c nc {
        : s id ? == c nc `M.unsafe` ( cert_claim_id c )
        : s lean ? == c nc `` ( cert_claim_lean c )
        : String prem_c ( cert_claim_premises prof c elab enc assumed_ids lib_premise_ids drops nus )
        : s prem ? == c nc `unsafe-report` ( string_data prem_c )
        ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` c `.id` ) ) ) id ) { = claims_ok F } {}
        ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` c `.lean` ) ) ) lean ) { = claims_ok F } {}
        ? == c nc {
            ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` c `.sentence.en` ) ) ) ( string_data ( cert_unsafe_en nus ) ) ) { = claims_ok F } {}
            ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` c `.sentence.fi` ) ) ) ( string_data ( cert_unsafe_fi nus ) ) ) { = claims_ok F } {}
        } {
            ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` c `.sentence.en` ) ) ) ( string_data ( cert_sentence_of threads cond globs open c F ) ) ) { = claims_ok F } {}
            ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` c `.sentence.fi` ) ) ) ( string_data ( cert_sentence_of threads cond globs open c T ) ) ) { = claims_ok F } {}
        }
        : String pk ( __vf_path `claims.` c `.premises` )
        // element by element: one string that reads like the four
        // premises is one premise, which no ledger row is.
        : ( Vec String ) have ?? ( json_get m ( string_data pk ) ) { T j → ( __vf_strs j ) F → ( vec_new [String] ) }
        : ( Vec String ) wantp ( string_split ( string_from prem ) ` ` )
        ? ! ( cert_same have wantp ) { = claims_ok F } {}
        = c + c 1
    }
    // N.cap: its id, theorem and premises; an open one's sentences are the
    // open ones (a proved one's are checked against the classes made again)
    : i nk + nc 1
    ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` nk `.id` ) ) ) `N.cap` ) { = claims_ok F } {}
    ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` nk `.lean` ) ) ) `Cert.n_cap` ) { = claims_ok F } {}
    : String kprem ( cert_caps_premises prof caps elab enc nus assumed_ids )
    : String kpk ( __vf_path `claims.` nk `.premises` )
    : ( Vec String ) khave ?? ( json_get m ( string_data kpk ) ) { T j → ( __vf_strs j ) F → ( vec_new [String] ) }
    ? ! ( cert_same khave ( string_split kprem ` ` ) ) { = claims_ok F } {}
    ? ! caps {
        ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` nk `.sentence.en` ) ) ) ( cert_caps_open_en ) ) { = claims_ok F } {}
        ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` nk `.sentence.fi` ) ) ) ( cert_caps_open_fi ) ) { = claims_ok F } {}
    } {}
    // F.model: its id, theorem, premises and sentences (proved or open)
    : b model ( __vf_has m `hashes.model_lean` )
    : i nfm + nc 2
    ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` nfm `.id` ) ) ) `F.model` ) { = claims_ok F } {}
    ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` nfm `.lean` ) ) ) `Prog.model_main_eq` ) { = claims_ok F } {}
    : String fpk ( __vf_path `claims.` nfm `.premises` )
    : ( Vec String ) fhave ?? ( json_get m ( string_data fpk ) ) { T j → ( __vf_strs j ) F → ( vec_new [String] ) }
    ? ! ( cert_same fhave ( string_split ( string_from ( cert_model_premises ) ) ` ` ) ) { = claims_ok F } {}
    ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` nfm `.sentence.en` ) ) ) ( cert_model_en model ) ) { = claims_ok F } {}
    ? ! ( nc_is ( mj_get_str m ( string_data ( __vf_path `claims.` nfm `.sentence.fi` ) ) ) ( cert_model_fi model ) ) { = claims_ok F } {}
    ( __vf_check t claims_ok `the claims are the template's: ids, theorems, sentences, premises` `` )
    // the ledger, as certify writes it, its `unsafe-<n>` rows Program.core's
    : Json lw ( cert_ledger prof core_urows threads globs elab marked enc assumed_rows lib_sums caps drops model n_left open holes hidden )
    : String lws ( json_stringify lw )
    : String lhs ?? ( json_get m `ledger` ) { T j → ( json_stringify j ) F → ( string_new ) }
    ( __vf_check t ( string_eq lws lhs ) `the trust ledger is the one certify writes (no row dropped or reworded)` `` )
}

// A JSON array's elements, each as a String (`` for a non-string).
@ __vf_strs Json a → ( Vec String ) {
    : ( Vec String ) o ( vec_new [String] )
    : i n ( json_arr_len a )
    : ~ i k 0
    ~ < k n {
        ?? ( json_arr_get a k ) {
            T x → ( vec_push [String] o ( string_from ( json_as_str x ) ) )
            F → {}
        }
        = k + k 1
    }
    ^ o
}

@ __vf_first String log → String {
    : ( Vec String ) ls ( nc_lines ( string_data log ) )
    ^ ?? ( vec_get [String] ls 0 ) { T l → ( string_clone l ) F → ( string_new ) }
}

// The object at `path`: every member of `req` present, none outside `req`
// and `opt`. What is wrong is appended to `bad`.
@ __vf_obj Json m s path s req s opt inout String bad → v {
    : b is_obj ?? ( json_get m path ) { T j → ( json_is_obj j ) F → F }
    ? ! is_obj {
        ( string_push_str bad path )
        ( string_push_str bad ` ` )
        ^ v
    } {}
    : ( Vec String ) keys ?? ( json_get m path ) { T j → ( json_obj_keys j ) F → ( vec_new [String] ) }
    : String all ( string_from req )
    ( string_push_str all ` ` )
    ( string_push_str all opt )
    : ( Vec String ) rk ( string_split ( string_from req ) ` ` )
    : i nr ( vec_len [String] rk )
    : ~ i k 0
    ~ < k nr {
        ?? ( vec_get [String] rk k ) {
            T r → {
                ? & > ( string_len r ) 0 ! ( __vf_in r keys ) {
                    ( string_push_str bad path )
                    ( string_push_str bad `.` )
                    ( string_push_str bad ( string_data r ) )
                    ( string_push_str bad ` ` )
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    : ( Vec String ) ak ( string_split all ` ` )
    : i nk ( vec_len [String] keys )
    : ~ i j 0
    ~ < j nk {
        ?? ( vec_get [String] keys j ) {
            T key → {
                ? ! ( __vf_in key ak ) {
                    ( string_push_str bad path )
                    ( string_push_str bad `.` )
                    ( string_push_str bad ( string_data key ) )
                    ( string_push_str bad `(extra) ` )
                } {}
            }
            F _ → {}
        }
        = j + j 1
    }
}

@ __vf_in String x ( Vec String ) v → b {
    : i n ( vec_len [String] v )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] v k ) { T y → { ? ( string_eq x y ) { ^ T } {} } F _ → {} }
        = k + k 1
    }
    ^ F
}

@ __vf_enum String x s alts → b {
    : ( Vec String ) v ( string_split ( string_from alts ) ` ` )
    ^ ( __vf_in x v )
}

// Each path (space-separated) is a string.
@ __vf_strings Json m s paths inout String bad → v {
    : ( Vec String ) ps ( string_split ( string_from paths ) ` ` )
    : i n ( vec_len [String] ps )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] ps k ) {
            T p → {
                : b ok ?? ( json_get m ( string_data p ) ) { T j → ( json_is_str j ) F → F }
                ? ! ok {
                    ( string_push_str bad ( string_data p ) )
                    ( string_push_str bad ` ` )
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
}

// A sha256 in lowercase hex; `need`: it must be there.
@ __vf_sha Json m s path b need inout String bad → v {
    ? & ! need ! ( __vf_has m path ) { ^ v } {}
    : String h ( mj_get_str m path )
    : ~ b ok == ( string_len h ) 64
    : ( Slice u ) hv ( slice_of_str ( string_data h ) )
    : i n ( slice_len [u] hv )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte hv k )
        ? ! | & >= c 48 <= c 57 & >= c 97 <= c 102 { = ok F } {}
        = k + k 1
    }
    ? ! ok {
        ( string_push_str bad path )
        ( string_push_str bad ` ` )
    } {}
}

// An array of strings.
@ __vf_str_array Json m s path inout String bad → v {
    : b ok ?? ( json_get m path ) {
        T j → {
            : ~ b all ( json_is_arr j )
            : i n ( json_arr_len j )
            : ~ i k 0
            ~ < k n {
                ?? ( json_arr_get j k ) { T x → { ? ! ( json_is_str x ) { = all F } {} } F → {} }
                = k + k 1
            }
            all
        }
        F → F
    }
    ? ! ok {
        ( string_push_str bad path )
        ( string_push_str bad ` ` )
    } {}
}

// A count: a JSON number that is a nonnegative integer (digits only, as
// the schema's `integer, minimum 0`; no sign, fraction or exponent).
@ __vf_count Json j → b {
    ? ! ( json_is_num j ) { ^ F } {}
    : String txt ( json_stringify j )
    : ( Slice u ) tv ( slice_of_str ( string_data txt ) )
    : i n ( slice_len [u] tv )
    ? == n 0 { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte tv k )
        ? | < c 48 > c 57 { ^ F } {}
        = k + k 1
    }
    ^ T
}

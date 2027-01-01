// certify.nu — `nurl-cert certify`: one program to a certificate bundle.
//
//   prog.cert/
//     Program.core    nurlc's core IR of the program (the translation's input)
//     Program.lean    the program as a term of formal/A2 (P, entry)
//     Claims.lean     the claims, stated and proved (only when the checker
//                     accepts; see claims.nu)
//     Elab.lean       Program.core as words (words.nu), and the proof that
//                     Program.lean's term is the one the kernel builds from
//                     them (C.Elab.elabIR): only when the checker accepts
//                     and Lean proves Cert.elab
//     manifest.json   statuses, coverage, hashes, versions, trust ledger
//
// Fail closed: a program the translation does not cover is `unsupported`,
// one the checker refuses is `refused`, and neither gets a Claims.lean or
// a claim above `open`. A claim's status is read off what Lean reports for
// it (lean.nu), never assumed.

$ `util.nu`
$ `claims.nu`
$ `shape.nu`
$ `lean.nu`
$ `manifest.nu`
$ `tolean.nu`
$ `words.nu`
$ `caps.nu`
$ `summaries.nu`
$ `coverage.nu`
$ `reach.nu`
$ `tv.nu`
$ `tv_embed.nu`
$ `fmodel.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/pfile.nu`

: s NURLCERT_VERSION ( pkg_version )

: CertOpts {
    String src
    String out
    String prof
    String nurlc
    String formal
    String lean
    String binary
    String stdlib
    String root
    // Optional B.bind build inputs (from `nurl.sh --certify`):
    String llvm_ir
    String obj
    String cc
    String cc_flags
    // nurl.sh's target switch for nurlc (`--target=aarch64` on AArch64,
    // `--no-cpu-dispatch` on other hosts that are not x86-64; empty on
    // x86-64): certify compiles with it, so its LLVM IR is the build's
    String nurlc_target
    // `--model`: state F.model too (AGORA-1022): its Lean run costs what
    // the program's run of main costs the kernel, so only when asked
    b model
    // `--core-only`: judge the core IR of a program that nurlc refuses to
    // compile, too (AGORA-1983): for who tests the checker, not a program
    b core_only
}

// ── The translation (one interface) ──────────────────────────────────
//
// `.core` text in, Program.lean out. The translator is tolean.nu (checked
// against formal/C's elabIR in the kernel: tools/ncore/elab_parity.sh,
// Cert.elab); only its frame is
// rewritten here: the import (C.Cert, which has the claims' lemmas) and
// the `#eval` line (the claims replace it). The shape check in shape.nu
// then holds the result to the program grammar.

: Translated {
    b ok
    String lean
    String why
    // the program's own functions the translation does not cover, each with
    // its reason (AGORA-1015); an empty name: the ones after the last were
    // not reached
    ( Vec TlMiss ) miss
    // stubs emitted for assumed functions (AGORA-1033)
    ( Vec TlStub ) stubs
    // (AGORA-1305) the library functions the term takes in, in its order:
    // translated, or assumed by one of `stubs`
    ( Vec String ) libs
    // (AGORA-1644) the core IR the term is of: the text it was asked for,
    // less the functions `cut`, which have no term (`miss` says why of each)
    String core
    ( Vec String ) cut
    // is `why` that the core IR can not be read?
    b unread
    // the program's functions in the term's order, `def fn<k>`'s the k-th; what
    // the translator makes of closures and spawns is behind them (AGORA-2135)
    ( Vec String ) names
}

// (AGORA-1187) The names of the library functions the translation `tr`
// takes in, translated or assumed by a stub (AGORA-1305: `Translated.libs`):
// certify numbers them among the program's (`cert_prog_functions`), N.cap
// counts them as the program's (`cert_caps_fns`), at the indices the term
// gives them, and the words C.Elab reads keep their records.
@ cert_lib_names Translated tr → ( Vec String ) { ^ ( vec_clone [String] . tr libs ) }

@ __ct_reframe s text → String {
    : ( Vec String ) ls ( nc_lines text )
    : String o ( string_with_cap + ( nurl_str_len text ) 16 )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] ls k ) {
            T l → {
                ? ( string_starts_with l `#eval ` ) {} {
                    // (a threaded program's frame imports C.Cert3; its Claims.lean
                    // imports that itself, so Program.lean stays the one grammar)
                    ? | | ( nc_is l `import C.A2Prog` ) ( nc_is l `import C.CertG` ) ( nc_is l `import C.Cert3` ) {
                        ( string_push_str o `import C.Cert` )
                    } {
                        ( string_push_str o ( string_data l ) )
                    }
                    ( string_push_char o 10 )
                }
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ o
}

// With `all` T, every function the translation does not cover goes into
// `miss` (certify's coverage); with F it stops at the first (verify).
// The term's file with, for a deep term, the elaborator's bound it needs as
// its third line (`cert_rec_depth`, shape.nu; AGORA-1034).
@ __ct_depth String text → String {
    : i need ( cert_rec_depth text )
    ? == need 0 { ^ ( string_clone text ) } {}
    : s head `import C.Cert
open A2 C
`
    : i hn ( nurl_str_len head )
    : String o ( string_from head )
    ( string_push_str o `set_option maxRecDepth ` )
    ( string_push_int o need )
    ( string_push_char o 10 )
    ( string_push_str o ( string_data ( string_substr text hn - ( string_len text ) hn ) ) )
    ^ o
}

// (AGORA-1305) Does the checker refuse a function of the term of `ptext`,
// one of the library bodies it reads or one its own (`fnOK2B` or
// `stmtCodesB` false)? Asked in one run of Lean over compiled code
// (`#eval`). Its answer is untrusted: it only picks whether the term reads
// library bodies at all (a term with a stub reads none, and its own the
// checker may accept there); the kernel then decides the term as always.
// T also where Lean gives no answer.
@ cert_probe_refused s lean s work String ptext → b {
    : String o ( string_from `import C.Complete
` )
    ( string_push_str o ( string_data ptext ) )
    ( string_push_str o `
#eval (List.range P.length).any fun f => match P[f]? with
  | some fn => !(C.fnOK2B P f fn && C.stmtCodesB P fn.body)
  | none => true
` )
    : String file ( nc_join work `Probe.lean` )
    ? ! ( nc_write ( string_data file ) ( string_data o ) ) { ^ T } {}
    : ( Vec String ) a ( vec_new [String] )
    ( vec_push [String] a ( string_from LEAN_THREADS ) )
    ( vec_push [String] a ( string_clone file ) )
    : Run r ( nc_run lean a )
    ? | ! . r started != . r code 0 { ^ T } {}
    // (its answer, alone on its line)
    : ( Vec String ) ls ( nc_lines ( string_data . r out ) )
    : ~ i k 0
    ~ < k ( vec_len [String] ls ) {
        ? ( nc_is ( string_trim ( vec_at [String] ls k ) ) `false` ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// (AGORA-1305) Does translation `tr` take in a library function it does not
// assume (one whose body it translated)?
@ cert_tr_has_lib_body Translated tr → b {
    : ~ i k 0
    ~ < k ( vec_len [String] . tr libs ) {
        : String n ( vec_at [String] . tr libs k )
        : ~ b st F
        : ~ i q 0
        ~ < q ( vec_len [TlStub] . tr stubs ) {
            ? ( string_eq . ( vec_at [TlStub] . tr stubs q ) name n ) { = st T } {}
            = q + q 1
        }
        ? ! st { ^ T } {}
        = k + k 1
    }
    ^ F
}

// A run of nurlc that prints a core IR: its lines end in `\n` (`core_lf`).
@ cert_nurlc_core s nurlc ( Vec String ) args → Run {
    : Run r ( nc_run nurlc args )
    ^ @ Run { . r started . r code ( core_lf . r out ) ( string_clone . r err ) }
}

// The translation of core IR `text`, which is the bundle's Program.core
// without the functions no run enters (`reach_cut`). (AGORA-1305) With
// `bodies` unset, every library function taken in is a stub, its body
// unread (`tolean_translate_fns`).
// (AGORA-1644) A function that is neither translated nor assumed has no term,
// nor has what is above it (`reach_open`): the term is of the rest, `main` an
// open stub. A program made without them is translated again, until every
// function that is left has a term or a stub.
@ cert_translate String text b all b bodies → Translated {
    : ~ Translated tr ( __ct_translate text all bodies )
    ? | ! all . tr ok { ^ tr } {}
    // (a global made by what may start a thread is none of the model's, a hole
    // no more than another: asked of the whole core IR, which verify reads,
    // before anything is left out of it)
    : String mst ( cert_make_starts_thread ( string_data text ) )
    ? > ( string_len mst ) 0 { ^ @ Translated { F ( string_new ) mst ( vec_new [TlMiss] ) ( vec_new [TlStub] ) ( vec_new [String] ) ( string_clone text ) ( vec_new [String] ) F ( vec_new [String] ) } } {}
    : ( Vec TlMiss ) gone ( vec_new [TlMiss] )
    : ( Vec String ) cut ( vec_new [String] )
    : ~ String core ( string_clone text )
    // (`main` keeps its own reason, where it had one before it was opened)
    : ~ String mwhy ( string_new )
    : ~ b more T
    ~ & more ! . tr ok {
        // (a core IR the reader cannot read is no program: that is said, and
        // no function of it left out to hide it)
        : String iw ( __ct_internal tr )
        ? > ( string_len iw ) 0 {
            ^ @ Translated { F ( string_new ) iw ( __ct_internal_first . tr miss ) ( vec_new [TlStub] ) ( vec_new [String] ) ( string_clone text ) ( vec_new [String] ) T ( vec_new [String] ) }
        } {}
        : ( Vec String ) left ( vec_new [String] )
        : ~ i k 0
        ~ < k ( vec_len [TlMiss] . tr miss ) {
            : TlMiss m ( vec_at [TlMiss] . tr miss k )
            ? > ( string_len . m nostub ) 0 {
                ( vec_push [String] left ( string_clone . m name ) )
                ? ( nc_is . m name `main` ) { = mwhy ( __ct_nowhere m ) } {}
            } {}
            = k + k 1
        }
        = more F
        ? > ( vec_len [String] left ) 0 {
            ?? ( reach_open core left ) {
                // (a round that takes nothing out would be made again for ever)
                T o → ? ! ( string_eq . o core core ) {
                    ( __ct_gone . tr miss . o cut . o via . o how gone )
                    ( vec_append [String] cut . o cut )
                    = core . o core
                    = tr ( __ct_translate core all F )
                    = more T
                } {}
                F → {}
            }
        } {}
    }
    // (none has a term but `main`'s stub and the assumed ones: nothing to
    // check, and the program is `unsupported` for what the first round said)
    ? ! . tr ok { ^ ( __ct_translate text all bodies ) } {}
    ? > ( string_len mwhy ) 0 {
        : i at ( __ct_miss_at . tr miss `main` )
        ? >= at 0 { ( vec_put [TlMiss] . tr miss at @ TlMiss { ( string_from `main` ) ( string_clone mwhy ) ( string_new ) 0 } ) } {}
        : ~ i k 0
        ~ < k ( vec_len [TlStub] . tr stubs ) {
            : TlStub sb ( vec_at [TlStub] . tr stubs k )
            ? ( nc_is . sb name `main` ) {
                ( vec_put [TlStub] . tr stubs k @ TlStub { . sb idx ( string_clone . sb name ) ( string_clone . sb sig ) ( string_clone . sb callees ) . sb has_thru ( string_clone mwhy ) } )
            } {}
            = k + k 1
        }
    } {}
    ( vec_append [TlMiss] . tr miss gone )
    ^ @ Translated { T ( string_clone . tr lean ) ( string_new ) . tr miss . tr stubs . tr libs core cut F . tr names }
}

// Where the translation `tr` met a core IR it cannot read (`internal: …`), or
// "".
@ __ct_internal Translated tr → String {
    : ~ i k 0
    ~ < k ( vec_len [TlMiss] . tr miss ) {
        : TlMiss m ( vec_at [TlMiss] . tr miss k )
        ? == . m unread 1 { ^ ( string_clone . m why ) } {}
        // (or the attempt to assume it met one)
        ? == . m unread 2 { ^ ( string_clone . m nostub ) } {}
        = k + k 1
    }
    ^ ? . tr unread ( string_clone . tr why ) ( string_new )
}

// `miss` with the functions whose core IR could not be read first: the first
// is what the program is `unsupported` for.
@ __ct_internal_first ( Vec TlMiss ) miss → ( Vec TlMiss ) {
    : ( Vec TlMiss ) out ( vec_new [TlMiss] )
    : ~ i round 0
    ~ < round 2 {
        : ~ i k 0
        ~ < k ( vec_len [TlMiss] miss ) {
            : TlMiss m ( vec_at [TlMiss] miss k )
            : b unread != . m unread 0
            ? ? == round 0 unread ! unread { ( vec_push [TlMiss] out @ TlMiss { ( string_clone . m name ) ( string_clone . m why ) ( string_clone . m nostub ) . m unread } ) } {}
            = k + k 1
        }
        = round + round 1
    }
    ^ out
}

// Why function `m` is neither translated nor assumed.
@ __ct_nowhere TlMiss m → String {
    : String why ( string_clone . m why )
    ( string_push_str why `; no part of the term, as it can not be assumed (` )
    ( string_push_str why ( string_data . m nostub ) )
    ( string_push_str why `)` )
    ^ why
}

// The functions `cut` with why each has no term, onto `gone`: what the
// translation said of it, or the function with none that it reaches (`via`), by
// a call or a closure, or only by a global that one makes, or by a closure it
// calls that may be that one (`how`, Opened's).
@ __ct_gone ( Vec TlMiss ) miss ( Vec String ) cut ( Vec String ) via ( Vec i ) how ( Vec TlMiss ) gone → v {
    : ~ i k 0
    ~ < k ( vec_len [String] cut ) {
        : s name ( string_data ( vec_at [String] cut k ) )
        : String to ( vec_at [String] via k )
        : ~ String why ( string_new )
        ? > ( string_len to ) 0 {
            = why ( string_from name )
            ( string_push_str why `: no part of the term, as ` )
            ( string_push_str why ( string_data to ) )
            // (a bundle's reasons are compared word for word: the words of a
            // call are those of every version since 0.23.0)
            ( string_push_str why ? == ( vec_at [i] how k ) 1 `, whose global it reads, is none` ? == ( vec_at [i] how k ) 2 `, a closure it may call, is none` `, which it calls or hands on, is none` )
        } {
            : i at ( __ct_miss_at miss name )
            ? >= at 0 {
                = why ( __ct_nowhere ( vec_at [TlMiss] miss at ) )
            } {}
        }
        ( vec_push [TlMiss] gone @ TlMiss { ( string_from name ) why ( string_new ) 0 } )
        = k + k 1
    }
}

@ __ct_translate String text b all b bodies → Translated {
    : ( Vec TlMiss ) miss ( vec_new [TlMiss] )
    : ( Vec TlStub ) stubs ( vec_new [TlStub] )
    : ( Vec String ) libs ( vec_new [String] )
    : ( Vec String ) names ( vec_new [String] )
    : !String String r ? all ( tolean_translate_fns ( string_data text ) miss stubs libs names bodies ) ( tolean_translate ( string_data text ) )
    ^ ?? r {
        T lean → {
            // (AGORA-1639: a global made by what may start a thread is no
            // global of the model's, `A3.Made`: the program has no term)
            : String mst ( cert_make_starts_thread ( string_data text ) )
            ? > ( string_len mst ) 0 { ^ @ Translated { F ( string_new ) mst ( vec_new [TlMiss] ) ( vec_new [TlStub] ) ( vec_new [String] ) ( string_clone text ) ( vec_new [String] ) F ( vec_new [String] ) } } {}
            ^ @ Translated { T ( __ct_depth ( __ct_reframe ( string_data lean ) ) ) ( string_new ) miss stubs libs ( string_clone text ) ( vec_new [String] ) F names }
        }
        F why → @ Translated { F ( string_new ) why miss stubs libs ( string_clone text ) ( vec_new [String] ) ( tolean_unread ) names }
    }
}

// ── What nurlc says ──────────────────────────────────────────────────

// The records of a `--list-sources=TAG` run (nurlc prints them on stderr):
//   source:TAG <length> <name>\n<length bytes>\n
// each name into `paths`, the sha256 of the bytes nurlc compiled into
// `shas` and their number of lines into `nls`, and every other line of
// stderr into `rest`. F when a record is
// cut short. A line a diagnostic quotes from a source cannot pass for a
// record: TAG is fresh and random per run.
@ cert_records String err s tag ( Vec String ) paths ( Vec String ) shas ( Vec i ) nls ( Vec String ) rest → b {
    : String head ( string_from `source:` )
    ( string_push_str head tag )
    ( string_push_str head ` ` )
    : ( Slice u ) hv ( slice_of_str ( string_data head ) )
    : i hn ( slice_len [u] hv )
    : ( Slice u ) t ( slice_of_str ( string_data err ) )
    : i n ( slice_len [u] t )
    : ~ i a 0
    ~ < a n {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 10 { = z + z 1 }
        : ~ b is_head <= + a hn z
        : ~ i k 0
        ~ & is_head < k hn {
            ? != ( slice_byte t + a k ) ( slice_byte hv k ) { = is_head F } {}
            = k + k 1
        }
        ? is_head {
            : ~ i p + a hn
            : ~ i len 0
            : i d0 p
            ~ & < p z & >= ( slice_byte t p ) 48 <= ( slice_byte t p ) 57 {
                = len + * len 10 - ( slice_byte t p ) 48
                = p + p 1
            }
            ? | == p d0 | >= p z != ( slice_byte t p ) 32 { ^ F } {}
            : String path ( string_new )
            ( string_push_window path t + p 1 - - z p 1 )
            : i start + z 1
            ? > + start len n { ^ F } {}
            : ( Slice u ) win ( slice_window [u] t start len )
            : ( Vec u ) bytes ( slice_to_vec [u] win )
            : ~ i nl 0
            : ~ i q 0
            ~ < q len { ? == ( slice_byte win q ) 10 { = nl + nl 1 } {} = q + q 1 }
            ? & > len 0 != ( slice_byte win - len 1 ) 10 { = nl + nl 1 } {}
            ( vec_push [String] paths path )
            ( vec_push [String] shas ( bytes_to_hex ( sha256_pure bytes ) ) )
            ( vec_push [i] nls nl )
            = a + + start len 1
        } {
            : String l ( string_new )
            ( string_push_window l t a - z a )
            ( vec_push [String] rest l )
            = a + z 1
        }
    }
    ^ T
}

// `--unsafe-report` lines: `file:line what`, a colon and digits and then a
// space (a diagnostic has `file:line:col:`), or `unsafe: none …`.
@ __ct_is_report_line String l → b {
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ < k n {
        ? == ( slice_byte t k ) 58 {
            : ~ i e + k 1
            ~ & < e n & >= ( slice_byte t e ) 48 <= ( slice_byte t e ) 57 { = e + e 1 }
            ? & > e + k 1 & < e n == ( slice_byte t e ) 32 { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

@ __ct_unsafe_rows ( Vec String ) ls → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] ls k ) {
            T l → { ? ( __ct_is_report_line l ) { ( vec_push [String] out ( string_clone l ) ) } {} }
            F _ → {}
        }
        = k + k 1
    }
    ^ out
}

// The program's `unsafe` records of the core IR (`unsafe <file:line what>`,
// one for each line nurlc's `--unsafe-report` prints: an `unsafe`
// function, an `unsafe % Send` / `% Sync` assertion, a foreign function's
// `in` / `sync` / `nocapture` claim), in order. The ledger's `unsafe-<n>`
// rows are these, and `verify` makes them again from Program.core, not
// from the ledger (AGORA-1068, AGORA-1069 item 1).
@ cert_core_unsafe_rows s core → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Vec String ) ls ( nc_lines core )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] ls k ) {
            T l → {
                ? ( string_starts_with l `unsafe	` ) {
                    ( vec_push [String] out ( string_substr l 7 - ( string_len l ) 7 ) )
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ out
}

// Does the core IR say it is of format 7 or later (`version <n>`)? Format
// 2 has the `init` and `unsafe` records and seven flags on a `ty` line
// (AGORA-1068): without the version line, an IR without them cannot be
// told from one whose program has none. Format 5 has the ownership engine's
// answers in its `sum` lines (AGORA-1830): in an older one a function that
// takes a parameter over may read as one that only reads it. Format 6 says
// which function writes a text (`textw`, AGORA-2212): an older one is silent,
// and its silence would be read as no such write. Format 7 says so of a
// function that changes what an `Arc` shares (`sharew`, AGORA-2245).
@ cert_core_version_ok s core → b {
    : ( Vec String ) ls ( nc_lines core )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] ls k ) {
            T l → {
                ? ( string_starts_with l `version	` ) {
                    ?? ( string_to_int ( string_substr l 8 - ( string_len l ) 8 ) ) {
                        T v → { ^ >= v 7 }
                        F _ → { ^ F }
                    }
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ F
}

// M.unsafe's sentences, by how many `unsafe-<n>` rows there are.
@ cert_unsafe_en i nu → String {
    ^ ? == nu 0 ( string_from `It contains no hand-vouched (unsafe) code outside the standard library.` )
    ( string_from `It contains hand-vouched (unsafe) code outside the standard library: see the ledger rows unsafe-*.` )
}

@ cert_unsafe_fi i nu → String {
    ^ ? == nu 0 ( string_from `Siinä ei ole käsin taattua (unsafe) koodia vakiokirjaston ulkopuolella.` )
    ( string_from `Siinä on käsin taattua (unsafe) koodia vakiokirjaston ulkopuolella: katso rivit unsafe-*.` )
}

// The file each source name is read from (nc_src_path).
@ __ct_src_paths s stdlib ( Vec String ) names → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( vec_len [String] names )
    : ~ i k 0
    ~ < k n {
        ( vec_push [String] out ( nc_src_path stdlib ( string_data ( vec_at [String] names k ) ) ) )
        = k + k 1
    }
    ^ out
}

// The sha256 of each file, in order; shorter than `paths` when one
// cannot be read.
@ __ct_hash_all ( Vec String ) paths → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( vec_len [String] paths )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] paths k ) {
            T p → {
                ?? ( nc_sha256_file ( string_data p ) ) {
                    T h → ( vec_push [String] out h )
                    F → { ^ out }
                }
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ out
}

@ cert_same ( Vec String ) a ( Vec String ) b → b {
    : i n ( vec_len [String] a )
    ? != n ( vec_len [String] b ) { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : b eq ?? ( vec_get [String] a k ) {
            T x → ?? ( vec_get [String] b k ) { T y → ( string_eq x y ) F _ → F }
            F _ → F
        }
        ? ! eq { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The program's own functions in the core IR (`fn` lines whose source is
// not the standard library's): name, file, line.
: FnRow {
    String name
    String file
    String line
}

@ __ct_is_lib String f → b {
    ^ ( string_starts_with f `stdlib/` )
}

@ cert_functions s core → ( Vec FnRow ) {
    : ( Vec FnRow ) out ( vec_new [FnRow] )
    : ( Vec String ) ls ( nc_lines core )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] ls k ) {
            T l → {
                ? ( string_starts_with l `fn	` ) {
                    : ( Vec String ) c ( string_split l `	` )
                    ? >= ( vec_len [String] c ) 6 {
                        : String name ?? ( vec_get [String] c 1 ) { T x → ( string_clone x ) F → ( string_new ) }
                        : String line ?? ( vec_get [String] c 4 ) { T x → ( string_clone x ) F → ( string_new ) }
                        : String file ?? ( vec_get [String] c 5 ) { T x → ( string_clone x ) F → ( string_new ) }
                        ? ! ( __ct_is_lib file ) { ( vec_push [FnRow] out @ FnRow { name file line } ) } {}
                    } {}
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ out
}

// (AGORA-1187) The program's functions as the term numbers them: its own
// and, in the order of the core IR, each library function named in `libs`
// (the ones the translation takes in, each assumed by a stub:
// `cert_lib_names`), the first of a name, as the translator takes it.
@ cert_prog_functions s core ( Vec String ) libs → ( Vec FnRow ) {
    : ( Vec FnRow ) out ( vec_new [FnRow] )
    : ( Vec String ) seen ( vec_new [String] )
    : ( Vec String ) ls ( nc_lines core )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] ls k ) {
            T l → {
                ? ( string_starts_with l `fn	` ) {
                    : ( Vec String ) c ( string_split l `	` )
                    ? >= ( vec_len [String] c ) 6 {
                        : String name ?? ( vec_get [String] c 1 ) { T x → ( string_clone x ) F → ( string_new ) }
                        : String line ?? ( vec_get [String] c 4 ) { T x → ( string_clone x ) F → ( string_new ) }
                        : String file ?? ( vec_get [String] c 5 ) { T x → ( string_clone x ) F → ( string_new ) }
                        ? ! ( __ct_is_lib file ) { ( vec_push [FnRow] out @ FnRow { name file line } ) } {
                            ? & ( _cp_lib_in libs name ) ! ( _cp_lib_in seen name ) {
                                ( vec_push [String] seen ( string_clone name ) )
                                ( vec_push [FnRow] out @ FnRow { name file line } )
                            } {}
                        }
                    } {}
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ out
}

// The program's own `unsafe` functions, read off the core IR and not off
// the unsafe report: each as `<file>:<line> `, the start of the report's
// line for it (bit 0 of the `fn` line's flags; a file of the standard
// library has it for every function and is not the program's; a closure
// of an unsafe function has it too and no line of its own in the report,
// its enclosing function has). Flags that are no number count as unsafe:
// the readers refuse such a program. `verify` asks the ledger for a row
// of each (AGORA-1068): the ledger's own rows are text a bundle can lose,
// and Program.core is what the term is made of.
@ cert_unsafe_fns s core → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Vec String ) ls ( nc_lines core )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] ls k ) {
            T l → {
                ? ( string_starts_with l `fn	` ) {
                    : ( Vec String ) c ( string_split l `	` )
                    ? >= ( vec_len [String] c ) 7 {
                        : String name ?? ( vec_get [String] c 1 ) { T x → ( string_clone x ) F → ( string_new ) }
                        : String line ?? ( vec_get [String] c 4 ) { T x → ( string_clone x ) F → ( string_new ) }
                        : String file ?? ( vec_get [String] c 5 ) { T x → ( string_clone x ) F → ( string_new ) }
                        : String fl ?? ( vec_get [String] c 6 ) { T x → ( string_clone x ) F → ( string_new ) }
                        : i flags ?? ( string_to_int fl ) { T x → x F _ → 1 }
                        ? & & ! ( __ct_is_lib file ) != 0 & flags 1 ! ( string_starts_with name `__closure` ) {
                            : String pre ( string_clone file )
                            ( string_push_str pre `:` )
                            ( string_push_str pre ( string_data line ) )
                            ( string_push_str pre ` ` )
                            ( vec_push [String] out pre )
                        } {}
                    } {}
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ out
}

@ __ct_first_line String s → String {
    : ( Vec String ) ls ( nc_lines ( string_data s ) )
    ^ ?? ( vec_get [String] ls 0 ) { T l → ( string_trim l ) F → ( string_new ) }
}

// The first error among the lines `ls` that nurlc printed besides the sources
// (`f.nu:3:5: error: …`; a source's own line may read so): what it found,
// without the advice that follows in the same line.
@ __ct_nurlc_err ( Vec String ) ls → String {
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] ls k ) {
            T l → {
                ? ( string_contains l `: error: ` ) {
                    : String t ( string_trim l )
                    : i e ( nurl_str_find ( string_data t ) `: error: ` )
                    : String said ( string_substr t + e 9 - - ( string_len t ) e 9 )
                    : i dot ( nurl_str_find ( string_data said ) `. ` )
                    ^ ? < dot 0 t ( string_substr t 0 + + e 9 dot )
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ ( string_from `it did not say why` )
}

// The first line of `s` that is one of Lean's errors, else its first line.
@ __ct_first_err String s → String {
    : ( Vec String ) ls ( nc_lines ( string_data s ) )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ < k n {
        : String l ( string_clone ( vec_at [String] ls k ) )
        ? ( string_contains l `: error` ) { ^ ( string_trim l ) } {}
        = k + k 1
    }
    ^ ( __ct_first_line s )
}

// Is the function `name` one of those the checker refuses?
@ __ct_is_refused RefusedFns r ( Vec String ) names String name → b {
    : ~ i k 0
    ~ < k ( vec_len [i] . r at ) {
        : i f ( vec_at [i] . r at k )
        ? & < f ( vec_len [String] names ) ( string_eq name ( vec_at [String] names f ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The function `fn<f>` of the term, by its name and place in the source, into `o`.
@ __ct_refused_name inout String o i f ( Vec String ) names ( Vec FnRow ) fns → v {
    ? >= f ( vec_len [String] names ) {
        ( string_push_str o `what the translator makes of a closure (fn` )
        ( string_push_int o f )
        ( string_push_str o ` of Program.lean)` )
        ^
    } {}
    : String name ( string_clone ( vec_at [String] names f ) )
    // (a file's private `__f` is `__f__fp12` in the core IR)
    : i mark ( nurl_str_find ( string_data name ) `__fp` )
    ( string_push_str o ? > mark 0 ( nurl_str_slice ( string_data name ) 0 mark ) ( string_data name ) )
    // (one that is not the program's own is the library's)
    : ~ i j 0
    ~ & < j ( vec_len [FnRow] fns ) ! ( string_eq name . ( vec_at [FnRow] fns j ) name ) { = j + j 1 }
    ? < j ( vec_len [FnRow] fns ) {
        ( string_push_str o ` at ` )
        ( string_push_str o ( string_data . ( vec_at [FnRow] fns j ) file ) )
        ( string_push_char o 58 )
        ( string_push_str o ( string_data . ( vec_at [FnRow] fns j ) line ) )
    } { ( string_push_str o ` of the library` ) }
}

// Why the program is refused: the functions the checker refuses, the first
// three by name and place, or the program where none is alone (its entry, a
// condition on the whole of it) or Lean did not say; and the checker, by the
// name of its verdict. `proved`: the kernel proved it in a run of its own.
@ __ct_refused_why RefusedFns r ( Vec String ) names ( Vec FnRow ) fns b threads b cond b globs b proved → String {
    : ~ String o ( string_from `the verified checker refuses ` )
    : i n ( vec_len [i] . r at )
    ? == n 0 { ( string_push_str o `the program` ) } {}
    : ~ i k 0
    ~ & < k n < k 3 {
        ? > k 0 { ( string_push_str o ? & == k 1 == n 2 ` and ` `, ` ) } {}
        ( __ct_refused_name o ( vec_at [i] . r at k ) names fns )
        = k + k 1
    }
    ? > n 3 {
        ( string_push_str o ` and ` )
        ( string_push_int o - n 3 )
        ( string_push_str o ` more` )
    } {}
    ( string_push_str o ` (C.` )
    ( string_push_str o ? globs `certOKGB` ? threads `certOK3B` `certOK2B` )
    ? cond { ( string_push_str o `A` ) } {}
    ( string_push_str o ? proved ` is false, proved by the kernel)` ` is false)` )
    ^ o
}

// The status of a program's own functions that the translation covered:
// what certify writes in coverage.functions and verify makes again from
// the claims it checked (AGORA-1069).
@ cert_cov_status String verdict ( Vec String ) statuses b cond s prof → String {
    ? ! ( nc_is verdict `accepted` ) { ^ ( string_clone verdict ) } {}
    ? cond {
        // In a conditional certificate, every M claim is `assumed` when Lean
        // proved the conditional theorem: each non-assumed function was
        // checked by fnOK2B/stmtCodesB itself, but what is proved of it
        // holds only if the assumed functions follow their summaries. It is
        // `conditional`, a status of its own: it was `proved` (under kernel)
        // or `validated` (under fast), which the coverage table summed with
        // the unconditional ones (AGORA-1069).
        : i n ( vec_len [String] statuses )
        : ~ b all_ok > n 0
        : ~ i k 0
        ~ < k n {
            ?? ( vec_get [String] statuses k ) {
                T st → { ? ! ( nc_is st `assumed` ) { = all_ok F } {} }
                F _ → { = all_ok F }
            }
            = k + k 1
        }
        ? all_ok { ^ ( string_from `conditional` ) } {}
        ^ ( string_from `open` )
    } {}
    : ~ i rank 2
    : i n ( vec_len [String] statuses )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] statuses k ) {
            T st → {
                ? ( nc_is st `validated` ) { ? > rank 1 { = rank 1 } {} } {
                    ? ! ( nc_is st `proved` ) { = rank 0 } {}
                }
            }
            F _ → {}
        }
        = k + k 1
    }
    ? == rank 2 { ^ ( string_from `proved` ) } {}
    ? == rank 1 { ^ ( string_from `validated` ) } {}
    ^ ( string_from `open` )
}

// Why a function of the program's own is no part of the certificate's term
// (AGORA-1870): coverage status `unreached`.
: s CERT_UNREACHED `no run of the program enters it: nothing reached from main calls it, makes a closure of it or can dispatch to it, and it is no hook`

// The index in `miss` of function `name`, -1 when the translation covers it.
@ __ct_miss_at ( Vec TlMiss ) miss s name → i {
    : i n ( vec_len [TlMiss] miss )
    : ~ i k 0
    ~ < k n {
        ? ( nc_is . ( vec_at [TlMiss] miss k ) name name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Why function `name` is not covered, as `miss` says; "" when it is.
@ cert_miss_why ( Vec TlMiss ) miss s name → String {
    : i k ( __ct_miss_at miss name )
    ? < k 0 { ^ ( string_new ) } {}
    ^ ( string_clone . ( vec_at [TlMiss] miss k ) why )
}

// The index in `miss` of its entry with an empty name (the translation
// stopped, or never reached the functions), or -1.
@ __ct_stop_ix ( Vec TlMiss ) miss → i {
    : i n ( vec_len [TlMiss] miss )
    : ~ i k 0
    ~ < k n {
        ? == ( string_len . ( vec_at [TlMiss] miss k ) name ) 0 { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// One more of status `st`: its count in `counts`, beside `keys` in order of
// first use.
@ cert_cov_count ( Vec String ) keys ( Vec i ) counts s st → v {
    : i n ( vec_len [String] keys )
    : ~ i at -1
    : ~ i k 0
    ~ < k n {
        ? & < at 0 ( nc_is ( vec_at [String] keys k ) st ) { = at k } {}
        = k + k 1
    }
    ? < at 0 {
        ( vec_push [String] keys ( string_from st ) )
        ( vec_push [i] counts 1 )
    } {
        : b _s ( vec_set [i] counts at + ( vec_at [i] counts at ) 1 )
    }
}

// ── The ledger ───────────────────────────────────────────────────────

// An encoding's ledger row (docs/dev/TRANSLATION_TRUST.md, "The encodings,
// and where each is argued"): how C.Elab.elabIR reads a part of the core IR
// as the calculus, which no theorem ties to the core IR's meaning (it has
// none of its own yet), each argued by its design note.
@ __ct_enc_row s id s mc → Json {
    : s note `docs/dev/TRANSLATION_TRUST.md (the encodings), formal/C/Elab.lean`
    : s who `the NURL formal model (claude-formal)`
    ? != 0 ( nurl_str_eq id `enc-numbers` ) {
        ^ ( mj_row id `a number is A2's int; an untracked number (c) is any number, a computation over tracked operands any number with its operands still read`
        `a number's value is no part of the memory model, and the model's runs must include the program's whatever its numbers (C.ite_any_both: both arms of an if are runs)` note who mc )
    } {}
    ? != 0 ( nurl_str_eq id `enc-raw-text` ) {
        ^ ( mj_row id `raw text: bound from a literal or a fresh string it is owned text (.vec .int), held in a value or made by string_data a view (.slice .int)`
        `owned text against a view (MEMORY.md §1, §2.13); the core IR has no provenance flag to prove it from` note who mc )
    } {}
    ? != 0 ( nurl_str_eq id `enc-shapes` ) {
        ^ ( mj_row id `an option is sum int t (None the first variant), a struct its fields nested in pairs, a struct of one field its field`
        `layout-free shapes: no ownership choice is made in them` note who mc )
    } {}
    ? != 0 ( nurl_str_eq id `enc-destructors` ) {
        ^ ( mj_row id `a type with a % Drop of the program's own is .dtor f u (f its drop__, a struct of one field padded with a number), its values bound by .letd`
        `the destructor runs at the end of every value of the type (A2-drop's theorems)` note who mc )
    } {}
    ? != 0 ( nurl_str_eq id `enc-closures` ) {
        ^ ( mj_row id `a closure is .fn [σ] .any, σ its type's interface; a capture is by name or held in the environment (CORE_VF_ENVOWN), by name read only (inp) or changed (inout drop)`
        `a capture by name is a dependency on the binding (MEMORY.md §2.11); by name against by value is meaning, the mode precision` note who mc )
    } {}
    ? != 0 ( nurl_str_eq id `enc-threads` ) {
        ^ ( mj_row id `a spawned closure is of class send with an interface of its own; a spawn is A3's call of a wrapper that takes the closure over and calls it, a join a read; a thread's handle and error are numbers, a result sum E T`
        `a spawn moves the closure to a new thread, its captures held by value; thread_spawn_owned's failure is outside the model, and the closure is moved where nurlc copies its environment (a use after the spawn is refused)` note who mc )
    } {}
    ? != 0 ( nurl_str_eq id `enc-cells` ) {
        ^ ( mj_row id `the standard library's Shared T (a counted handle: base Shared, one type argument, a library drop) is A3.5's cell share, cell T, of a payload of numbers, buffers, pairs, sums, lock and cell shares; a share of another library handle's state is cell int, or, where two threads may use the shares at once (the ty line's t: a Mutex, a Locked T, an Arc T), a lock block's, lk int; a library handle that holds values of the program's own (the ty line's o: a HashMap String Entry) is such a share where a copy of it is one, else a buffer of shares, vec (cell int)`
        `every copy of the handle is one state, which the library alone changes in place and the last owner's drop releases; the library's calls on it are assumed functions, each a premise of its own (AGORA-1187)` note who mc )
    } {}
    ? != 0 ( nurl_str_eq id `enc-globals` ) {
        ^ ( mj_row id `a module global set at start (an init line) is A3.6's declaration, its make and its type: every make has run before main, in order, and a use of the global is a new share of what it holds, released where the statement ends; a global that is a number (a FiberLocal's key) is declared as a lock over it, by a function that calls its make, and a use of it is any number`
        `the binary's main calls the same functions in the same order before the program's main (emit_global_inits), a use of the global hands its handle on without a share, or shares it, and nothing writes or releases it (docs/MEMORY.md §1); a make spawns no thread` note who mc )
    } {}
    ? != 0 ( nurl_str_eq id `enc-channels` ) {
        ^ ( mj_row id `a channel is lk (prod (vec A) int), its queue and its closed flag; Channel_share is lockClone; a channel bound from another binding is a move`
        `A3.4's channel; one owner per handle, as nurlc moves it (Ty.ChanOf)` note who mc )
    } {}
    ^ ( mj_row id `the walk's summaries read into the term: a parameter the walk infers taken over is sink, one a callee changes inout (AGORA-994), a cursor a borrow, a change of a Vec's elements an edit through one`
    `it reads nurlc's own borrow walk, which the certificate is meant not to need (the engine computing the summaries itself, AGORA-877, removes it)` note who mc )
}

// One assumed function's trust-ledger record (AGORA-1033).
: AssumedRow {
    i idx
    String name
    String sig
    String callees
    b has_thru
    String why
    String loc
}

@ cert_assumed_id s name → String {
    : String id ( string_from `assumed-fn:` )
    ( string_push_str id name )
    ^ id
}

// (`caps`: N.cap is proved, about the program with its stubs: the row backs
// it too)
@ cert_assumed_row AssumedRow a b threads b globs b caps → Json {
    : String id ( cert_assumed_id ( string_data . a name ) )
    : String what ( string_from `function ` )
    ( string_push_str what ( string_data . a name ) )
    ( string_push_str what ` (fn` )
    ( string_push_int what . a idx )
    ( string_push_str what `): completion obligations (` )
    ( string_push_str what ( string_data . a sig ) )
    ( string_push_str what `; callees [` )
    ( string_push_str what ( string_data . a callees ) )
    ( string_push_str what `]; hasThru ` )
    ( string_push_str what ? . a has_thru `true` `false` )
    ( string_push_str what ? globs `) and proof obligations (FnOK, codesOK, globsAt; and what a global's make can enter names only functions the makes can enter, so it starts no thread)` ? threads `) and proof obligations (FnOK, codesOK, globsAt)` `) and proof obligations (FnOK, codesOK)` )
    : s mc ? threads `M.safe M.leak M.race` `M.safe M.leak`
    ^ ( mj_row ( string_data id ) ( string_data what ) ( string_data . a why ) ( string_data . a loc )
    `assumed (not translated; checked only by signature and call summary)` ? caps ( string_data ( __ct_with_ncap mc ) ) mc )
}

// ── Phase D: LLVM drop extraction (shared by certify and verify) ──────

: DropsExtract {
    b has_mismatch
    String mismatch_reason
    i n_proved
    i n_unsup
    String drops_lean
    // parallel to `fns`: 0 = ok (in Drops.lean), 1 = unsupported, 2 = mismatch
    ( Vec i ) fn_status
    ( Vec String ) fn_reason
    // the functions whose body Drops.lean places in their graph
    // (`drops_embedded`, AGORA-1127), and the validated ones with none
    i n_emb
    i n_noemb
}

// Run pure-NURL drop validation and `D.FnCFG` extraction over the program's
// own functions `fns` from `ll_text` and `core_text` (AGORA-1017), each
// graph's slots named as A2's variables as the term of Program.lean
// `ptext` numbers them (AGORA-1127; empty: no names).
// Pure and deterministic: requires no `nurlc` invocation in either certify or verify.
@ cert_extract_drops s ll_text s core_text s term_core ( Vec FnRow ) fns s ptext s prof → DropsExtract {
    : LlMod lm ( ll_parse_module ll_text )
    : ~ TvCtx ctx ( tv_ctx_new )
    ( tv_ctx_load_sums ctx core_text )
    : b want_j . lm has_recover
    ? want_j {
        ( tv_ctx_load_may_panic ctx core_text ll_text ( string_new ) )
    } {}
    : ( HashMap String i ) only ( map_new [String i] )
    : i nf ( vec_len [FnRow] fns )
    // (AGORA-1067) each own function's definitions: itself and its simd
    // tiers, every one checked; a definition tv_own_defs does not know
    // makes the function unsupported
    : ( Vec ( Vec String ) ) defs ( vec_new [( Vec String )] )
    : ( Vec String ) defs_why ( vec_new [String] )
    : ~ i k 0
    ~ < k nf {
        : String lln ( tv_ll_name ( string_data . ( vec_at [FnRow] fns k ) name ) )
        : ~ String dw ( string_new )
        : ( Vec String ) ds ( tv_own_defs lm ( string_data lln ) dw )
        : i nd ( vec_len [String] ds )
        : ~ i dj 0
        ~ < dj nd { ( ll_map_set only ( string_data ( vec_at [String] ds dj ) ) 1 ) = dj + dj 1 }
        ( vec_push [( Vec String )] defs ds )
        ( vec_push [String] defs_why dw )
        = k + k 1
    }
    : ( Vec TvFnRes ) res ( tv_check_module lm ctx want_j only T )
    : ( HashMap String i ) res_idx ( map_new [String i] )
    : i nr ( vec_len [TvFnRes] res )
    = k 0
    ~ < k nr {
        ( ll_map_set res_idx ( string_data . ( vec_at [TvFnRes] res k ) name ) k )
        = k + k 1
    }
    : ( Vec i ) fn_st ( vec_new [i] )
    : ( Vec String ) fn_why ( vec_new [String] )
    : ~ b has_mis F
    : ~ String mis_why ( string_new )
    : ~ i n_ok 0
    : ~ i n_un 0
    = k 0
    ~ < k nf {
        // the worst of its definitions' results (a mismatch, then an
        // unsupported one); none read is unsupported
        : ( Vec String ) ds ( vec_at [( Vec String )] defs k )
        : i nd ( vec_len [String] ds )
        : ~ i ri -1
        : ~ i dj 0
        ~ < dj nd {
            : i rj ( ll_map_get res_idx ( string_data ( vec_at [String] ds dj ) ) )
            ? < rj 0 { = ri -1 = dj nd } {
                ? | < ri 0 > . ( vec_at [TvFnRes] res rj ) status . ( vec_at [TvFnRes] res ri ) status { = ri rj } {}
                = dj + dj 1
            }
        }
        : s dw ( string_data ( vec_at [String] defs_why k ) )
        ? & >= ri 0 & > ( nurl_str_len dw ) 0 != . ( vec_at [TvFnRes] res ri ) status 2 {
            ( vec_push [i] fn_st 1 )
            ( vec_push [String] fn_why ( string_from dw ) )
            = n_un + n_un 1
        } {
            ? >= ri 0 {
                : TvFnRes r ( vec_at [TvFnRes] res ri )
                ( vec_push [i] fn_st . r status )
                ( vec_push [String] fn_why ( string_clone . r reason ) )
                ? == . r status 0 {
                    = n_ok + n_ok 1
                } {
                    ? == . r status 2 {
                        ? ! has_mis {
                            = has_mis T
                            = mis_why ( string_clone . r reason )
                        } {}
                    } {
                        = n_un + n_un 1
                    }
                }
            } {
                ( vec_push [i] fn_st 1 )
                ( vec_push [String] fn_why ( string_from `function not present in LLVM IR` ) )
                = n_un + n_un 1
            }
        }
        = k + k 1
    }
    : b fast != 0 ( nurl_str_eq prof `fast` )
    : ~ String dl ( string_new )
    : ~ i n_emb 0
    : ~ i n_noemb 0
    ? & ! has_mis > n_ok 0 {
        // (AGORA-1127) each graph's slot map, and each function's body
        // placed in its graph
        : TvMaps tm ( tv_slot_maps res lm term_core ptext )
        : TeLean el ( te_emit_lean res tm ptext fast )
        = n_emb . el n_emb
        = n_noemb . el n_none
        = dl ( tv_emit_drops_lean res . tm maps . el text > . el n_emb 0 fast )
    } {}
    ^ @ DropsExtract { has_mis mis_why n_ok n_un dl fn_st fn_why n_emb n_noemb }
}

// Aggregate Phase D binary status across all own functions:
// `proved-path-model` when every own function is `proved-path-model`,
// `validated` when every own function is `proved-path-model` or `validated`,
// `unsupported` otherwise (or when there are no own functions / no LLVM IR).
// The claims are of the program's runs, so a function no run enters
// (`left`, AGORA-1870) does not lower it.
@ cert_agg_binary_status ( Vec String ) bin_statuses ( Vec FnRow ) fns ( Vec String ) left → s {
    : i n ( vec_len [String] bin_statuses )
    : ~ i seen 0
    : ~ b all_proved T
    : ~ i k 0
    ~ < k n {
        ? ! ( reach_left left ( string_data . ( vec_at [FnRow] fns k ) name ) ) {
            : s st ( string_data ( vec_at [String] bin_statuses k ) )
            ? != 0 ( nurl_str_eq st `unsupported` ) { ^ `unsupported` } {}
            ? == 0 ( nurl_str_eq st `proved-path-model` ) { = all_proved F } {}
            = seen + seen 1
        } {}
        = k + k 1
    }
    ? == seen 0 { ^ `unsupported` } {}
    ^ ? all_proved `proved-path-model` `validated`
}

// Per-function Phase D binary status (`coverage.functions[].binary`).
@ cert_fn_bin_st b compiled i fst b accepted b drops s prof → s {
    ? ! compiled { ^ `unsupported` } {}
    ? == fst 0 {
        ? drops {
            ^ ? != 0 ( nurl_str_eq prof `kernel` ) `proved-path-model` `validated`
        } {}
        ? accepted { ^ `unsupported` } {}
        ^ `validated`
    } {}
    ^ `unsupported`
}

// Per-function Phase D binary reason (`coverage.functions[].binary_reason`).
@ cert_fn_bin_why b compiled i fst String fwhy b accepted b drops String drops_err → String {
    ? ! compiled { ^ ( string_from `no LLVM IR (nurlc did not compile the program)` ) } {}
    ? == fst 0 {
        ? | drops ! accepted { ^ ( string_new ) } {}
        : String o ( string_from `Lean did not prove Cert.drops_safe: ` )
        ( string_push_str o ( string_data drops_err ) )
        ^ o
    } {}
    ^ ( string_clone fwhy )
}

// Split space-separated compiler flags into a clean array (dropping empty parts).
@ cert_split_flags s raw → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : String s0 ( string_trim ( string_from raw ) )
    ? == 0 ( string_len s0 ) { ^ out } {}
    : ( Vec String ) parts ( string_split s0 ` ` )
    : i n ( vec_len [String] parts )
    : ~ i k 0
    ~ < k n {
        : String p ( string_trim ( vec_at [String] parts k ) )
        ? > ( string_len p ) 0 { ( vec_push [String] out p ) } {}
        = k + k 1
    }
    ^ out
}

// Portable compiler command name for `build.cc`: a plain executable name
// with no path separator or drive letter (e.g. `clang`, `clang-18`).
@ cert_portable_cc s cc → b {
    : String cs ( string_from cc )
    ^ & & > ( string_len cs ) 0 ( nc_portable_name cc ) ! ( string_contains cs `/` )
}

// `--nurlc-target NAME`: nurl.sh's target switch for nurlc, by name
// (`aarch64` → `--target=aarch64`, `no-cpu-dispatch` → `--no-cpu-dispatch`);
// "" for none or any other name.
@ cert_nurlc_target_switch s name → String {
    ? != 0 ( nurl_str_eq name `aarch64` ) { ^ ( string_from `--target=aarch64` ) } {}
    ? != 0 ( nurl_str_eq name `no-cpu-dispatch` ) { ^ ( string_from `--no-cpu-dispatch` ) } {}
    ^ ( string_new )
}

// `verify --binary` runs `build.cc` with `build.flags` to replay the object.
// Both come from the bundle, so only what nurl.sh --certify itself records is
// replayed: a clang by its plain name (`clang`, `clang-<N>`, or `cc`, which
// nurl.sh takes only when it is clang; `.exe` allowed), and the optimisation,
// LTO, opaque-pointer and warning switches it passes, and the one with which
// clang writes no time of day into a Windows object (nurl.bat). Anything else (another
// program, `-fplugin=`, `-Xclang -load`, `-o`, a response file) would let a
// bundle run code of its choice on the verifier's machine. "" when it replays.
@ __ct_is_digits String t i from → b {
    : i n ( string_len t )
    ? >= from n { ^ F } {}
    : ~ i k from
    ~ < k n {
        : i c ( string_get t k )
        ? | < c 48 > c 57 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ cert_replay_cc_ok s cc → b {
    : ~ String c ( string_from cc )
    ? ( string_ends_with c `.exe` ) { = c ( string_substr c 0 - ( string_len c ) 4 ) } {}
    ? | ( nc_is c `clang` ) ( nc_is c `cc` ) { ^ T } {}
    ^ & ( string_starts_with c `clang-` ) ( __ct_is_digits c 6 )
}

@ __ct_replay_flag s f → b {
    : String w ( string_from `-O0 -O1 -O2 -O3 -Os -Oz -flto -flto=thin -Wno-override-module -mno-incremental-linker-compatible` )
    : ( Vec String ) ok ( string_split w ` ` )
    : i n ( vec_len [String] ok )
    : ~ i k 0
    ~ < k n {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] ok k ) ) f ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ cert_replay_build_why s cc ( Vec String ) flags → String {
    ? ! ( cert_replay_cc_ok cc ) {
        : String w ( string_from `build.cc is not a clang verify replays: ` )
        ( string_push_str w cc )
        ^ w
    } {}
    : i n ( vec_len [String] flags )
    : ~ i k 0
    ~ < k n {
        : s f ( string_data ( vec_at [String] flags k ) )
        : ~ b ok ( __ct_replay_flag f )
        // `-Xclang` only as the pair `-Xclang -opaque-pointers`.
        ? & ! ok & != 0 ( nurl_str_eq f `-Xclang` ) < + k 1 n {
            ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] flags + k 1 ) ) `-opaque-pointers` ) {
                = ok T
                = k + k 1
            } {}
        } {}
        ? ! ok {
            : String w ( string_from `build.flags has a switch verify does not replay: ` )
            ( string_push_str w f )
            ^ w
        } {}
        = k + k 1
    }
    ^ ( string_new )
}

// (AGORA-1644) The ledger row of the functions the term has no place for,
// and the premise that names it.
: s CERT_LEFT_OUT `left-out-functions`

// (AGORA-1644) …and of the module globals such a function makes.
: s CERT_LEFT_GLOBS `left-out-globals`

// The lines of a core IR that begin with `head` (a newline, then a record's
// name and its tab), each split at its tabs. Found by the C library's search:
// the text is megabytes, and the lines asked for are few.
@ cert_rows String core s head → ( Vec ( Vec String ) ) {
    : ( Vec ( Vec String ) ) out ( vec_new [( Vec String )] )
    : ( Slice u ) t ( slice_of_str ( string_data core ) )
    : i n ( slice_len [u] t )
    : ~ i a ( nc_next t 0 n ( slice_of_str head ) )
    ~ < a n {
        : i z ( nc_next t + a 1 n ( slice_of_str `\n` ) )
        : String l ( string_new )
        ( string_push_window l t + a 1 - - z a 1 )
        ( vec_push [( Vec String )] out ( string_split l `	` ) )
        = a ( nc_next t z n ( slice_of_str head ) )
    }
    ^ out
}

// (AGORA-1644) The module globals the term has nothing of, by name: the `init`
// lines of its core IR with `-` for what makes one (`reach_open`).
@ cert_hole_names String core → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Vec ( Vec String ) ) rows ( cert_rows core `\ninit	` )
    ~ ws rows {
        ? & > ( vec_len [String] ws ) 2 ( nc_is ( vec_at [String] ws 2 ) `-` ) { ( vec_push [String] out ( string_clone ( vec_at [String] ws 1 ) ) ) } {}
    }
    ^ out
}

// (AGORA-2235) The ledger row of the destructors that run at no step of the
// term: where the last share of a library handle ends that holds a value with
// one (`p` on its `ty` line).
: s CERT_HIDDEN_DROPS `hidden-destructors`

// (AGORA-2235) Those destructors, by name: of a program whose core IR `core`
// has such a handle, every destructor of its own that a run can enter
// (`drop__X`); none of any other, or of a program that is no conditional
// certificate's (`cond`: a share is made by a library function, which is
// assumed).
@ cert_hidden_drops String core b cond → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ? ! cond { ^ out } {}
    : ( Vec ( Vec String ) ) fns ( cert_rows core `\nfn	drop__` )
    ? == 0 ( vec_len [( Vec String )] fns ) { ^ out } {}
    : ~ b has F
    : ( Vec ( Vec String ) ) tys ( cert_rows core `\nty	` )
    ~ ws tys {
        ? > ( vec_len [String] ws ) 3 {
            : String d ( string_clone ( vec_at [String] ws 3 ) )
            ? & ( string_starts_with d `1` ) ( string_contains d `p` ) { = has T } {}
        } {}
    }
    ? ! has { ^ out } {}
    ~ ws fns { ( vec_push [String] out ( string_clone ( vec_at [String] ws 1 ) ) ) }
    ^ out
}

// `elab`: the bundle has Elab.lean, so the term is the kernel's
// (`Cert.elab`): the translation is what is left of it, the core IR's
// words (`core-ir-words`), and the encodings the term uses (`enc`,
// cert_enc_ids), each a row (AGORA-1029). `assumed_rows`: one row per
// assumed function (AGORA-1033).
@ cert_ledger s prof ( Vec String ) unsafe_rows b threads b globs b elab b marked ( Vec String ) enc ( Vec AssumedRow ) assumed_rows ( Vec LibSumRow ) lib_sums b caps b drops b model i n_left b open ( Vec String ) holes ( Vec String ) hidden → Json {
    // the claims a shared row backs: M.race too, for a threaded program
    : s mc ? threads `M.safe M.leak M.race` `M.safe M.leak`
    : s muc ? threads `M.unsafe M.safe M.leak M.race` `M.unsafe M.safe M.leak`
    : Json L ( json_arr_new )
    ( json_arr_push L ( mj_row `lean-kernel` `the Lean 4 kernel and the toolchain formal/lean-toolchain pins`
    ? model `it checks every proof in Program.lean, Claims.lean and Model.lean` `it checks every proof in Program.lean and Claims.lean`
    `formal/lean-toolchain` `the Lean developers` ? model `M.safe M.leak F.model` mc ) )
    // F.model (AGORA-1022): what its theorems are about, and what they
    // do not reach
    ( json_arr_push L ( mj_row `functional-model` `the program's functional model: nurlc --emit-core=values (Model.core) and nurl-cert's translator in its values mode (packages/nurl-cert/src/tolean.nu, fmodel.nu) make Model.lean's term P, its value layer's program VP and Model.main`
    ? model `the kernel proves that the verified checker accepts P (pv_cert, C.certOK2B, so M.safe and M.leak hold of it), that VP erases to P (vp_erase), and that F.run of VP from main ends as Model.main says, with what it prints (Prog.model_main_eq); F's operator table (formal/F/Ops.lean) is NURL's arithmetic as the runtime computes it, which is tested (tools/ncore/interp.sh), not proved; nothing proves that Model.core is the source's, as for Program.core; verify makes Model.lean again from Model.core and compares it byte for byte`
    `no Model.lean: the program's functional model is not claimed`
    `compiler/nurlc.nu (--emit-core=values), packages/nurl-cert/src/tolean.nu, packages/nurl-cert/src/fmodel.nu, formal/F` `nurlc and nurl-cert (untrusted; the theorems are the kernel's)` `F.model` ) )
    ? != 0 ( nurl_str_eq prof `fast` ) {
        ( json_arr_push L ( mj_row `lean-compiler` `the Lean compiler and its runtime (native_decide)`
        `under the fast profile the checker's verdict is computed by compiled code, not by the kernel`
        `Claims.lean, theorem Cert.verdict` `the Lean developers` mc ) )
    } {}
    : s defs ? globs `the claims' definitions: A3's semantics over A2's (A3.Reach, A3.Race, A3.Made, A3.Cfg.start, A3.MemorySafe, A3.RaceFree, A3.NoLeak, A2.Stuck)` ? threads `the claims' definitions: A3's semantics over A2's (A3.Reach, A3.Race, A3.Cfg.init, A2.Stuck, Cfg.alloc)` `the claims' definitions: A2's semantics (A2.Steps, A2.Stuck, A2.emptyMem, Mem.alloc)`
    ( json_arr_push L ( mj_row `claim-definitions` defs
    `a claim means what these definitions say; formal/CLAIM.md is their review document`
    `formal/CLAIM.md, formal/A2/Semantics.lean` `the NURL formal model (claude-formal)` mc ) )
    ? elab {
        // (a program that spawns: Cert.elab is about C.Elab.elabIR3 / elabIR3Cond;
        // a conditional program: C.Elab.elabIRCond / elabIR3Cond; one with
        // marked parameters, any of them: C.Elab.elabIRMarked)
        : b has_a > ( vec_len [AssumedRow] assumed_rows ) 0
        : String what ( string_from `the core IR and its words, the part of the translation the kernel does not check: nurlc --emit-core, and the core IR as words (packages/nurl-cert/src/words.nu); the term is checked by the kernel (Elab.lean, theorem Cert.elab: ` )
        ( string_push_str what ? globs `C.Elab.elabIRG builds P (with stubs at assumed, if any, and the parameters it changes through a borrow marked, if any), the globals' declarations (globals), its spawn wrappers (spawns) and entry`
        ? marked `C.Elab.elabIRMarked builds P (with stubs at assumed, if any, and the parameters it changes through a borrow marked), its spawn wrappers and entry`
        ? & threads has_a `C.Elab.elabIR3Cond builds P (with stubs at assumed), its spawn wrappers (spawns) and entry`
        ? threads `C.Elab.elabIR3 builds P, its spawn wrappers (spawns) and entry`
        ? has_a `C.Elab.elabIRCond builds P (with stubs at assumed) and entry`
        `C.Elab.elabIR builds P and entry` )
        ( string_push_str what ` from the words)` )
        ( json_arr_push L ( mj_row `core-ir-words` ( string_data what )
        `nothing proves that the core IR is the source's; verify makes Elab.lean, words and all, again from Program.core and compares it byte for byte`
        `compiler/nurlc.nu (--emit-core), packages/nurl-cert/src/words.nu` `nurlc (untrusted, tested by the hole corpus) and nurl-cert's words (re-made by verify)` mc ) )
        : i ne ( vec_len [String] enc )
        : ~ i j 0
        ~ < j ne {
            ( json_arr_push L ( __ct_enc_row ( string_data ( vec_at [String] enc j ) ) mc ) )
            = j + j 1
        }
    } {
        ( json_arr_push L ( mj_row `translation` `the translation from source to the Lean term: nurlc --emit-core, then nurl-cert's translator (packages/nurl-cert/src/tolean.nu)`
        `nothing yet proves that P is the program the source describes (AGORA-1020 moves it inside the kernel's sight)`
        `compiler/nurlc.nu (--emit-core), packages/nurl-cert/src/tolean.nu` `nurl-cert's translator (untrusted; tested by tests/translate_test.sh, and over the certify corpus compared with formal/C's elabIR, tools/ncore/elab_parity.sh)` mc ) )
    }
    // (AGORA-1870) what is no part of the term, and why that hides nothing
    ? > n_left 0 {
        ( json_arr_push L ( mj_row `unreached-functions` `the functions of the program's own that no run enters are no part of the term (packages/nurl-cert/src/reach.nu; coverage.functions names them, status unreached)`
        `the walk starts at main, at what makes a global before it and at every hook the compiler calls at no statement, and follows every call, closure and dyn impl in the core IR. A translated function that called one left out would have no term, and what an assumed function calls is part of its premise; that no other code calls one is read off the core IR, not proved`
        `Program.core, packages/nurl-cert/src/reach.nu` `nurl-cert (pure NURL, re-run by verify)` mc ) )
    } {}
    ( json_arr_push L ( mj_row `library-summaries` `the standard library as the term has it: its calls are A2 primitives and declared summaries`
    `each library summary used by the program has a refinement theorem in formal/B/Summaries.lean, or is listed below as modelled without one, or as assumed (AGORA-1014, AGORA-1072)`
    `packages/nurl-cert/src/tolean.nu, formal/B/Summaries.lean, formal/B/SUMMARIES.md` `the NURL formal model (claude-formal)` mc ) )
    : i nls ( vec_len [LibSumRow] lib_sums )
    : ~ i lsi 0
    ~ < lsi nls {
        ( json_arr_push L ( cert_lib_summary_row ( vec_at [LibSumRow] lib_sums lsi ) mc ) )
        = lsi + lsi 1
    }
    ? drops {
        ( json_arr_push L ( mj_row `llvm-path-extractor` `the LLVM CFG/path extractor (packages/nurl-cert/src/llvm_ir.nu, tv.nu) that lowers Program.ll into Drops.lean for D.checkCFGs`
        `D.checkCFGs_sound proves the path model; D.Tie has per-operation lemmas relating it to A2's frame semantics, not composed with a function's graph; the extractor from LLVM text to D.FnCFG, and that a function's graph is its A2 body's, are tested by selftest.sh and the certify corpus, not mechanized. It reads owning types, summaries and each own function's definitions (its simd tiers) from Program.core, walks every function, and refuses an owned value at a hand-on it does not track or passed to a callee whose modes it does not know; it assumes a callee with no summary borrows what it is passed`
        `packages/nurl-cert/src/llvm_ir.nu, packages/nurl-cert/src/tv.nu, formal/D/Path.lean, formal/D/Tie.lean` `nurl-cert (pure NURL, re-run by verify)` mc ) )
    } {}
    // What the row says is proved is what Drops.lean holds: the functions
    // whose `binary` is proved-path-model, or none when there is no Drops.lean.
    : s llvm_why ? drops `Drops.lean proves the drop paths of the own functions coverage.functions marks binary proved-path-model, in Lean (D.checkCFGs_sound, D.checkCFGs_prefix_sound: the path model's own safety; D.Tie's lemmas relate single operations to A2 and are not composed with the graphs); the others' are not proved; LLVM's lowering from IR to machine code is assumed`
    `no Drops.lean: the LLVM IR's drop paths are not proved; LLVM's lowering from IR to machine code is assumed`
    ( json_arr_push L ( mj_row `llvm` `LLVM: the IR to machine code` llvm_why
    `the LLVM IR hash in this manifest` `the LLVM project` mc ) )
    ( json_arr_push L ( mj_row `linker` `the linker` `it joins the program with the C runtime` `the build` `the toolchain's linker` mc ) )
    ( json_arr_push L ( mj_row `os` `the operating system` `memory, threads and files are the kernel's` `the host` `the OS vendor` mc ) )
    ( json_arr_push L ( mj_row `c-runtime` `the C runtime the program links against` `allocation, I/O and panics go through it`
    `stdlib/runtime*.c` `the NURL project` mc ) )
    ? threads {
        ( json_arr_push L ( mj_row `drf-sc` `the C11 / LLVM memory model's DRF-SC guarantee`
        `M.race is A3's race freedom of the program's model; that a race-free program behaves sequentially consistently in the binary is the memory model's theorem, cited, not mechanized`
        `formal/CLAIM.md (trusted base), A3/DESIGN.md` `the C11 and LLVM memory models (Batty et al.; LLVM LangRef)` `M.race` ) )
    } {}
    // N.cap's own rows, when it is proved (AGORA-1013)
    ? caps { ( cert_caps_rows L ) } {}
    ( json_arr_push L ( mj_row `unsafe-report` `nurlc --unsafe-report: the program's own hand-vouched code`
    `M.unsafe is what this report says, not a theorem` `compiler/nurlc.nu (--unsafe-report)` `nurlc` `M.unsafe` ) )
    : i n ( vec_len [String] unsafe_rows )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] unsafe_rows k ) {
            T r → {
                : String id ( string_from `unsafe-` )
                ( string_push_int id + k 1 )
                ( json_arr_push L ( mj_row ( string_data id ) ( string_data r ) `the program vouches for this by hand (unsafe), no rule checks it`
                ( string_data r ) `the program's author` ? caps ( string_data ( __ct_with_ncap muc ) ) muc ) )
            }
            F _ → {}
        }
        = k + k 1
    }
    // (AGORA-1644) the functions the term has no place for, main's own body
    // among them
    ? open {
        ( json_arr_push L ( mj_row CERT_LEFT_OUT `the functions of the program that a run can enter and the term has no place for: each that can be neither translated nor assumed, and each that calls or hands on one, main's body among them (coverage.functions names them, status unsupported, with why)`
        ? globs `the claims assume them well-typed as the assumed functions are (C.openA: FnOK, codesOK, globsAt), whatever they call and whichever functions of theirs they spawn, and that no make of a global enters one that is spawned; nothing of them is checked. main is an open stub (assumed-fn:main)`
        ? threads `the claims assume them well-typed as the assumed functions are (C.openA: FnOK, codesOK, globsAt), whatever they call and whichever functions of theirs they spawn; nothing of them is checked. main is an open stub (assumed-fn:main)`
        `the claims assume them well-typed as the assumed functions are (C.openA: FnOK, codesOK), whatever they call; nothing of them is checked. main is an open stub (assumed-fn:main)`
        `Program.core, packages/nurl-cert/src/reach.nu, formal/C/Complete.lean` `assumed (not translated, not modelled)` ? caps ( string_data ( __ct_with_ncap mc ) ) mc ) )
    } {}
    // (AGORA-1644) …and the globals such a function makes
    ? > ( vec_len [String] holes ) 0 {
        : String hn ( string_from `the module globals that a function with no place in the term makes at start: ` )
        ( string_push_str hn ( string_data ( string_join holes `, ` ) ) )
        ( string_push_str hn ` (def holes, their places among the program's)` )
        ( json_arr_push L ( mj_row CERT_LEFT_GLOBS ( string_data hn )
        `the claims assume that each is made as the language's rules say, by a function of the ones left out, and is of a type that synchronises itself (C.HolesOK), whatever its type is (C.Fills); no function that is checked reads one (C.declTyH)`
        `Program.core, packages/nurl-cert/src/reach.nu, formal/C/CertG.lean` `assumed (not translated, not modelled)` ? caps ( string_data ( __ct_with_ncap mc ) ) mc ) )
    } {}
    // (AGORA-2235) …and the destructors that run at no step of the term
    ? > ( vec_len [String] hidden ) 0 {
        : String dn ( string_from `where the last share of a library handle ends that holds a value with a destructor of the program's own, that destructor runs, and the term has no step for it: ` )
        ( string_push_str dn ( string_data ( string_join hidden `, ` ) ) )
        ( json_arr_push L ( mj_row CERT_HIDDEN_DROPS ( string_data dn )
        `each is handed a value that nobody else has, which its library function has kept as it was given; it ends nothing and changes nothing that the function views in whose body the share ends. The destructor itself is a function of the program like any other: checked, or assumed by a row of its own, and among those a run can enter (N.cap)`
        `nurlc's core IR (the letter p of a ty line, docs/dev/CORE_IR.md), packages/nurl-cert/src/tolean.nu` `assumed (not modelled)` ? caps ( string_data ( __ct_with_ncap mc ) ) mc ) )
    } {}
    : i na ( vec_len [AssumedRow] assumed_rows )
    : ~ i ak 0
    ~ < ak na {
        ( json_arr_push L ( cert_assumed_row ( vec_at [AssumedRow] assumed_rows ak ) threads globs caps ) )
        = ak + ak 1
    }
    ^ L
}

// The claims a hand-vouched place backs, and N.cap too.
@ __ct_with_ncap s c → String {
    : String o ( string_from c )
    ( string_push_str o ` N.cap` )
    ^ o
}

// ── formal/'s commit ─────────────────────────────────────────────────
//
// `versions.formal_commit` (informational: verify pins the tree's hash,
// not the commit). Read off the repository's files where they are the
// plain case, a `.git` directory or a worktree's `.git` file, `HEAD` a ref
// or a commit, the ref loose or in `packed-refs`: that costs a few small
// reads, where starting `git rev-parse HEAD` cost about 9 ms of every
// certify. Anything else asks git, as before.

@ __ct_hex40 String x → b {
    : ( Slice u ) t ( slice_of_str ( string_data x ) )
    : i n ( slice_len [u] t )
    ? != n 40 { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? ! | & >= c 48 <= c 57 & >= c 97 <= c 102 { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The directory above `p` ("" at the root).
@ __ct_parent String p → String {
    : ( Slice u ) t ( slice_of_str ( string_data p ) )
    : ~ i k - ( slice_len [u] t ) 1
    ~ & > k 0 | == ( slice_byte t k ) 47 == ( slice_byte t k ) 92 { = k - k 1 }
    ~ & > k 0 & != ( slice_byte t k ) 47 != ( slice_byte t k ) 92 { = k - k 1 }
    ? <= k 0 { ^ ( string_new ) } {}
    ^ ( string_substr p 0 k )
}

@ __ct_git_commit_files s dir → String {
    // the repository's git directory, from `dir` up
    : ~ String d ( nc_abs dir )
    : ~ String gitdir ( string_new )
    : ~ i up 0
    ~ & == 0 ( string_len gitdir ) & > ( string_len d ) 0 < up 64 {
        : String g ( nc_join ( string_data d ) `.git` )
        ?? ( dir_list ( string_data g ) ) {
            T _ → { = gitdir ( string_clone g ) }
            F _ → {
                ?? ( nc_read ( string_data g ) ) {
                    T txt → {
                        : String l ( string_trim txt )
                        ? ( string_starts_with l `gitdir: ` ) {
                            : String rest ( string_substr l 8 - ( string_len l ) 8 )
                            = gitdir ? ( nc_is_abs ( string_data rest ) ) rest ( nc_join ( string_data d ) ( string_data rest ) )
                        } { ^ ( string_new ) }
                    }
                    F → {}
                }
            }
        }
        = d ( __ct_parent d )
        = up + up 1
    }
    ? == 0 ( string_len gitdir ) { ^ ( string_new ) } {}
    // a worktree's refs are its common directory's
    : ~ String common ( string_clone gitdir )
    ?? ( nc_read ( string_data ( nc_join ( string_data gitdir ) `commondir` ) ) ) {
        T c → {
            : String cd ( string_trim c )
            = common ? ( nc_is_abs ( string_data cd ) ) cd ( nc_join ( string_data gitdir ) ( string_data cd ) )
        }
        F → {}
    }
    : String head ?? ( nc_read ( string_data ( nc_join ( string_data gitdir ) `HEAD` ) ) ) { T h → ( string_trim h ) F → { ^ ( string_new ) } }
    ? ( __ct_hex40 head ) { ^ head } {}
    ? ! ( string_starts_with head `ref: ` ) { ^ ( string_new ) } {}
    : String ref ( string_substr head 5 - ( string_len head ) 5 )
    ?? ( nc_read ( string_data ( nc_join ( string_data common ) ( string_data ref ) ) ) ) {
        T x → {
            : String sha ( string_trim x )
            ? ( __ct_hex40 sha ) { ^ sha } {}
        }
        F → {}
    }
    ?? ( nc_read ( string_data ( nc_join ( string_data common ) `packed-refs` ) ) ) {
        T pr → {
            : ( Vec String ) ls ( nc_lines ( string_data pr ) )
            : i n ( vec_len [String] ls )
            : ~ i k 0
            ~ < k n {
                : String l ( string_clone ( vec_at [String] ls k ) )
                ? & > ( string_len l ) 41 ( string_ends_with l ( string_data ref ) ) {
                    : String sha ( string_substr l 0 40 )
                    : String tail ( string_substr l 41 - ( string_len l ) 41 )
                    ? & ( __ct_hex40 sha ) ( string_eq tail ref ) { ^ sha } {}
                } {}
                = k + k 1
            }
        }
        F → {}
    }
    ^ ( string_new )
}

@ __ct_formal_commit s formal → String {
    : String c ( __ct_git_commit_files formal )
    ? > ( string_len c ) 0 { ^ c } {}
    : ( Vec String ) ga ( vec_new [String] )
    ( vec_push [String] ga ( string_from `-C` ) )
    ( vec_push [String] ga ( string_from formal ) )
    ( vec_push [String] ga ( string_from `rev-parse` ) )
    ( vec_push [String] ga ( string_from `HEAD` ) )
    : Run gr ( nc_run `git` ga )
    ^ ? & . gr started == . gr code 0 ( __ct_first_line . gr out ) ( string_new )
}

// ── Certify ──────────────────────────────────────────────────────────

@ __ct_claim s id s lean s status s en s fi s reason ( Vec String ) axioms s premises → Json {
    : Json c ( json_obj_new )
    ( mj_str c `id` id )
    ( mj_str c `lean` lean )
    ( mj_str c `status` status )
    : Json sen ( json_obj_new )
    ( mj_str sen `en` en )
    ( mj_str sen `fi` fi )
    ( mj_set c `sentence` sen )
    ( mj_str c `reason` reason )
    ( mj_set c `axioms` ( mj_strs axioms ) )
    : String ps ( string_from premises )
    ( mj_set c `premises` ( mj_strs ( string_split ps ` ` ) ) )
    ^ c
}

// M claim with Phase D binary status and effective status (spec §4, AGORA-1017).
@ __ct_claim_m s id s lean s status s bin_status s eff_status s en s fi s reason ( Vec String ) axioms s premises → Json {
    : Json c ( __ct_claim id lean status en fi reason axioms premises )
    ( mj_str c `binary_status` bin_status )
    ( mj_str c `effective_status` eff_status )
    ^ c
}

// The second compile (the LLVM IR and the unsafe report), nurlc's version
// and the hash of formal/'s tree (`cert_formal_hash`, as its `out`), on a
// thread: a channel the three come back on, in that order. Where no thread
// starts, all three run here first. The hash reads formal/'s sources only,
// which no step of certify writes, so it is the same taken beside the
// translation and Lean as after them, where it was taken before: a run of
// certify waited ≈ 0.2 s on it after Lean (AGORA-1187).
: Compile2 {
    ( Channel Run ) ch
    Thread th
}

@ __ct_compile2_run String nurlc ( Vec String ) a2 String formal ( Channel Run ) tx → v {
    ( chan_send [Run] tx ( nc_run ( string_data nurlc ) a2 ) )
    : ( Vec String ) a3 ( vec_new [String] )
    ( vec_push [String] a3 ( string_from `--version` ) )
    ( chan_send [Run] tx ( nc_run ( string_data nurlc ) a3 ) )
    ( chan_send [Run] tx @ Run { T 0 ( cert_formal_hash ( string_data formal ) ) ( string_new ) } )
}

@ __ct_compile2 String nurlc ( Vec String ) a2 String formal → Compile2 {
    : ( Channel Run ) ch ( chan_new [Run] )
    : ( Channel Run ) tx ( Channel_share [Run] ch )
    : String n2 ( string_clone nurlc )
    : ( Vec String ) b2 ( vec_clone [String] a2 )
    : String f2 ( string_clone formal )
    : ( @ v ) job \ → v { ( __ct_compile2_run nurlc a2 formal tx ) }
    ^ ?? ( thread_spawn_owned job ) {
        T t → @ Compile2 { ch t }
        F _ → {
            ( __ct_compile2_run n2 b2 f2 ch )
            @ Compile2 { ch ( thread_null ) }
        }
    }
}

// The next run back from the thread (none started: not started).
// formal/'s build of every module the check may import (lean.nu's
// `cert_formal_build_all`), on a thread started once nurlc has made the
// core IR: lake's look at the tree (≈ 0.2–0.4 s) runs beside the
// translation, the second compile and Phase D, not before Lean. Its answer
// is read before Lean runs, or at the end where Lean does not; the check
// asks lake again for any module it imports outside that set, or when
// this build did not succeed (AGORA-1187).
: PreBuild {
    ( Channel Run ) ch
    Thread th
}

@ __ct_prebuild_run String lean String formal ( Channel Run ) tx → v {
    : b ok ( cert_formal_build_all ( string_data lean ) ( string_data formal ) )
    ( chan_send [Run] tx @ Run { T ? ok 0 1 ( string_new ) ( string_new ) } )
}

@ __ct_prebuild String lean String formal → PreBuild {
    : ( Channel Run ) ch ( chan_new [Run] )
    : ( Channel Run ) tx ( Channel_share [Run] ch )
    : String l2 ( string_clone lean )
    : String f2 ( string_clone formal )
    : ( @ v ) job \ → v { ( __ct_prebuild_run lean formal tx ) }
    ^ ?? ( thread_spawn_owned job ) {
        T t → @ PreBuild { ch t }
        F _ → {
            ( __ct_prebuild_run l2 f2 ch )
            @ PreBuild { ch ( thread_null ) }
        }
    }
}

// The build's answer, its thread joined: did it make every module?
@ __ct_prebuild_wait PreBuild p → b {
    : b ok ?? ( chan_recv [Run] . p ch ) { T r → & . r started == . r code 0 F → F }
    ( thread_join . p th )
    ^ ok
}

@ __ct_compile2_next Compile2 c → Run {
    ^ ?? ( chan_recv [Run] . c ch ) { T r → r F → @ Run { F -1 ( string_new ) ( string_new ) } }
}

@ __ct_fail s msg → i {
    ( nurl_eprint `nurl-cert: ` )
    ( nurl_eprintln msg )
    ^ 1
}

// The names certify writes into a bundle's directory (`.build` is its Lean
// work directory, removed when the check is done).
@ __ct_bundle_name String n → b {
    ^ | | | | | | | | | | | ( nc_is n `manifest.json` ) ( nc_is n `Claims.lean` ) ( nc_is n `Program.lean` )
    ( nc_is n `Program.core` ) ( nc_is n `Program.ll` ) ( nc_is n `Elab.lean` ) ( nc_is n `Caps.lean` )
    ( nc_is n `caps.tsv` ) ( nc_is n `Drops.lean` ) ( nc_is n `Model.core` ) ( nc_is n `Model.lean` ) ( nc_is n `.build` )
}

// The first entry of `dir` that is not a file a bundle has ('' = none:
// certify may replace or remove the directory). Every entry is looked at,
// a manifest or not: a file a person put beside a bundle is never removed
// with it. A directory that cannot be listed answers `?`.
@ __ct_foreign s dir → String {
    ?? ( dir_list dir ) {
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                : String n ( vec_at [String] names k )
                ? ! ( __ct_bundle_name n ) { ^ ( string_clone n ) } {}
                // by its kind too: `.build` is certify's work directory, every
                // other name a regular file (lstat: a link is neither), so a
                // directory named like a bundle file is not one
                : i t ( nurl_path_type ( string_data ( nc_join dir ( string_data n ) ) ) )
                : b dir_ok ( nc_is n `.build` )
                ? != t ? dir_ok 2 1 {
                    : String m ( string_clone n )
                    ( string_push_str m ? dir_ok ` (not a directory)` ` (not a regular file)` )
                    ^ m
                } {}
                = k + k 1
            }
            ^ ( string_new )
        }
        F _ → { ^ ( string_from `?` ) }
    }
}

// Remove the directory at `path`; T when it is gone (or never was).
@ __ct_clear_dir s path → b {
    ^ ?? ( dir_remove_all path ) {
        T _ → T
        F e → ?? e { NotFound → T _ → F }
    }
}

// Refuse a directory certify would replace or remove (`what` names it in
// the message) unless it is missing or holds nothing but bundle files.
// The answer: '' = go on, else the message.
@ __ct_owned_dir s path s what → String {
    : i t ( nurl_path_type path )
    ? == t 0 { ^ ( string_new ) } {}
    : String m ( string_from what )
    ? != t 2 {
        ( string_push_str m ` is not a directory: certify does not touch it` )
        ^ m
    } {}
    : String f ( __ct_foreign path )
    ? == 0 ( string_len f ) { ^ ( string_new ) } {}
    ( string_push_str m ` holds ` )
    ( string_push_str m ( string_data f ) )
    ( string_push_str m `, which a bundle does not have: certify replaces or removes the whole directory, so it does not touch this one` )
    ^ m
}

// `path` with its trailing separators taken off (`/`, and `\` where the
// host takes it: nc_backslash_sep): the bundle's siblings are named after
// it, and `prog.cert/.new` would be inside it. A root stays whole: `/`,
// and a drive's `C:\` (without its separator it is `C:`, the drive's
// working directory).
@ __ct_strip_slash s path → String {
    : String p ( string_from path )
    : ~ i n ( string_len p )
    : b bs ( nc_backslash_sep )
    : b drive & bs & > n 2 == 58 ( string_get p 1 )
    ~ & & > n ? drive 3 1 | == 47 ( string_get p - n 1 ) & bs == 92 ( string_get p - n 1 ) T { = n - n 1 }
    ^ ( string_substr p 0 n )
}

// A bundle is replaced whole, never file by file: --out always holds one
// complete bundle, the previous one or the new one. The new bundle is
// written into `<out>.new` beside it. Only when its manifest is there,
// the last file certify writes, does it take `<out>`'s place: the old
// bundle is renamed to `<out>.old`, the new one to `<out>`, and the old
// one is removed. A certify that stops before its manifest (nurlc
// refuses, Lean is missing, the disk fills, the run is killed) leaves
// the previous bundle as it was, and so does one whose manifest write
// failed or whose Lean could not run (its `error` is the environment's). A refused program still gets a whole bundle, whose manifest
// says refused. Certify replaces or removes only directories that hold
// nothing but bundle files: --out, <out>.new, <out>.old. The one moment with no `<out>`
// is between the two renames; a certify that finds `<out>.old` and no
// `<out>` puts the old bundle back first.
// One certify per bundle at a time: two runs naming the same --out would
// share <out>.new and <out>.old, each clearing or promoting the other's
// stage. A run holds an exclusive lock on `<out>.lock` throughout
// (pfile_try_lock: flock, LockFileEx on Windows, taken without waiting).
// The kernel lets go of it when the process ends, killed or not, so there
// is no stale lock to judge; the file itself stays, never deleted (a
// delete would race the next run's open).
@ cert_certify CertOpts o → i {
    // (`.` parts dropped too: `prog.cert/.` is prog.cert, and its siblings
    // must not be `prog.cert/..new`)
    : String fin ( __ct_strip_slash ( string_data ( nc_drop_dots ( string_data . o out ) ) ) )
    : String lp ( string_clone fin )
    ( string_push_str lp `.lock` )
    // --out's parent directories are made first, as certify always has:
    // the lock lives beside the bundle. Not --out itself, which only the
    // swap under the lock creates.
    : b _made ( nc_mkdirs ( string_data ( path_dirname ( string_data fin ) ) ) )
    ?? ( pfile_open ( string_data lp ) PFILE_CREATE ) {
        F _ → { ^ ( __ct_fail `cannot open <out>.lock, the lock that keeps two certify runs off one bundle` ) }
        T lk → {
            ?? ( pfile_try_lock lk ) {
                T held → {
                    ? ! held { ^ ( __ct_fail `another certify is writing this bundle (it holds <out>.lock); the bundle is unchanged` ) } {}
                }
                F _ → { ^ ( __ct_fail `cannot lock <out>.lock` ) }
            }
            // (lk, and with it the lock, lives to the end of this arm)
            ^ ( __ct_certify_whole o fin )
        }
    }
}

@ __ct_certify_whole CertOpts o String fin → i {
    : String stage ( string_clone fin )
    ( string_push_str stage `.new` )
    : String old ( string_clone fin )
    ( string_push_str old `.old` )
    // The two siblings are certify's own only when they hold nothing but
    // bundle files: anything else in them is left alone, and so is --out.
    : String why_old ( __ct_owned_dir ( string_data old ) `<out>.old` )
    ? > ( string_len why_old ) 0 { ^ ( __ct_fail ( string_data why_old ) ) } {}
    : String why_new ( __ct_owned_dir ( string_data stage ) `<out>.new` )
    ? > ( string_len why_new ) 0 { ^ ( __ct_fail ( string_data why_new ) ) } {}
    ? & == 0 ( nurl_path_type ( string_data fin ) ) == 2 ( nurl_path_type ( string_data old ) ) {
        ?? ( fs_rename ( string_data old ) ( string_data fin ) ) {
            T _ → {}
            F _ → { ^ ( __ct_fail `cannot put back the bundle an interrupted certify left at <out>.old` ) }
        }
    } {}
    : String why_out ( __ct_owned_dir ( string_data fin ) `the bundle directory (--out)` )
    ? > ( string_len why_out ) 0 { ^ ( __ct_fail ( string_data why_out ) ) } {}
    // Both siblings cleared before anything is written: a stage that could
    // not be removed may still hold an older run's manifest, which would
    // make a failed run look complete.
    ? ! ( __ct_clear_dir ( string_data stage ) ) { ^ ( __ct_fail `cannot remove <out>.new, left by an earlier certify; the bundle is unchanged` ) } {}
    ? ! ( __ct_clear_dir ( string_data old ) ) { ^ ( __ct_fail `cannot remove <out>.old, left by an earlier certify; the bundle is unchanged` ) } {}
    ? ! ( nc_mkdirs ( string_data stage ) ) { ^ ( __ct_fail `cannot create the bundle directory` ) } {}
    : ~ b written F
    : ~ b env_failed F
    : i rc ( __ct_certify_into o ( string_data stage ) written env_failed )
    // The new bundle takes --out's place only when its manifest was written
    // whole (not merely when a file of that name is there), and not when
    // Lean could not run, while there is a bundle to keep: its `error`
    // says nothing about the program.
    : b had == 2 ( nurl_path_type ( string_data fin ) )
    // (a bundle to keep: one with a manifest, not an empty directory)
    : b had_bundle & had ( file_exists ( string_data ( nc_join ( string_data fin ) `manifest.json` ) ) )
    ? | ! written & env_failed had_bundle {
        ?? ( dir_remove_all ( string_data stage ) ) { T _ → {} F _ → {} }
        ^ rc
    } {}
    ? had {
        ?? ( fs_rename ( string_data fin ) ( string_data old ) ) {
            T _ → {
                // (a file another process put into --out since it was checked:
                // the old bundle goes back, with it, and nothing is removed)
                : String late ( __ct_foreign ( string_data old ) )
                ? > ( string_len late ) 0 {
                    ?? ( fs_rename ( string_data old ) ( string_data fin ) ) { T _ → {} F _ → {} }
                    ?? ( dir_remove_all ( string_data stage ) ) { T _ → {} F _ → {} }
                    : String m ( string_from `the bundle directory (--out) came to hold ` )
                    ( string_push_str m ( string_data late ) )
                    ( string_push_str m ` while certify ran; it is unchanged` )
                    ^ ( __ct_fail ( string_data m ) )
                } {}
            }
            F _ → {
                ?? ( dir_remove_all ( string_data stage ) ) { T _ → {} F _ → {} }
                ^ ( __ct_fail `cannot move the previous bundle aside; it is unchanged` )
            }
        }
    } {}
    ?? ( fs_rename ( string_data stage ) ( string_data fin ) ) {
        T _ → {}
        F _ → {
            ?? ( fs_rename ( string_data old ) ( string_data fin ) ) { T _ → {} F _ → {} }
            ?? ( dir_remove_all ( string_data stage ) ) { T _ → {} F _ → {} }
            ^ ( __ct_fail `cannot move the new bundle into place; the previous one is unchanged` )
        }
    }
    ?? ( dir_remove_all ( string_data old ) ) { T _ → {} F _ → {} }
    ^ rc
}

// certify itself, into the directory `out` (cert_certify's `<out>.new`).
@ __ct_certify_into CertOpts o s out inout b written inout b env_failed → i {
    : s prof ( string_data . o prof )
    ? ! ( nc_mkdirs out ) { ^ ( __ct_fail `cannot create the bundle directory` ) } {}

    // nurlc runs where the build runs it, from the program's root (--root,
    // else the working directory), so it resolves every import as the build
    // does: a package's `deps/<name>/…` from its root, the library from
    // $NURL_STDLIB, which is set to --stdlib for it. The program is named
    // relative to the root, and so is every file nurlc names (the core IR,
    // its records, its unsafe report): `src/main.nu`, `deps/<name>/…`, and
    // `stdlib/…` for the library, which is how the translation tells the
    // library from the program. A bundle is made on one machine and read on
    // others: it names no file by a path of the machine it was made on
    // (AGORA-1032).
    // (the root resolved by the file system, as a directory that exists:
    // `--root ..` or a root through a symlink is the directory it names,
    // with no `..` read as text. The program's path is not resolved: a part
    // of a package, `src/` say, may itself be a link, and the program is
    // named by the path it is given under the root.)
    : String root_c ?? ( path_canonical @ Path { ( string_clone . o root ) } ) {
        T p → ( string_from ( path_str p ) )
        F → { ^ ( __ct_fail `cannot resolve the root (--root): no such directory` ) }
    }
    : String root_nd ( nc_drop_dots ( string_data root_c ) )
    : String src_nd ( nc_drop_dots ( string_data . o src ) )
    : String relp ?? ( nc_rel_under ( string_data root_nd ) ( string_data src_nd ) ) {
        T x → x
        F → { ^ ( __ct_fail `the program does not lie under its root (--root, else the working directory): a certificate names its files relative to the root` ) }
    }
    ? ! ( nc_portable_name ( string_data relp ) ) {
        ^ ( __ct_fail `the program's path under its root climbs out of it or is not a plain relative path` )
    } {}
    : s src ( string_data relp )
    : String back ?? ( env_cwd ) { T c → c F _ → ( string_from `/` ) }
    ? ! ( cert_nurlc_env ( string_data . o stdlib ) ) { ^ ( __ct_fail `cannot set NURL_STDLIB for nurlc` ) } {}
    ?? ( env_chdir ( string_data . o root ) ) {
        T _ → {}
        F _ → { ^ ( __ct_fail `cannot enter the root (--root)` ) }
    }
    ? ! ( cert_root_ok ( string_data . o stdlib ) ) {
        ^ ( __ct_fail `the program's root holds a stdlib/ of its own, not the standard library (--stdlib): nurlc would read its files as the library's; certify from a root without one` )
    } {}

    // nurlc's target switch: only the ones nurl.sh passes
    : String tsw ( cert_nurlc_target_switch ( string_data . o nurlc_target ) )
    ? & > ( string_len . o nurlc_target ) 0 == 0 ( string_len tsw ) {
        ^ ( __ct_fail `--nurlc-target is aarch64 or no-cpu-dispatch (the target switches nurl.sh passes nurlc)` )
    } {}

    // 1. nurlc: the core IR and the files it read.
    : ( Vec String ) a1 ( vec_new [String] )
    ( vec_push [String] a1 ( string_from `--emit-core` ) )
    ? > ( string_len tsw ) 0 { ( vec_push [String] a1 ( string_clone tsw ) ) } {}
    : String tag ( rand_hex_str 16 )
    : String tag_arg ( string_from `--list-sources=` )
    ( string_push_str tag_arg ( string_data tag ) )
    ( vec_push [String] a1 tag_arg )
    ( vec_push [String] a1 ( string_from src ) )
    : Run r1 ( cert_nurlc_core ( string_data . o nurlc ) a1 )
    ? | ! . r1 started != . r1 code 0 {
        ( nurl_eprint ( string_data . r1 err ) )
        ^ ( __ct_fail `nurlc did not compile the program; nothing to certify` )
    } {}
    : String core_path ( nc_join out `Program.core` )
    ? ! ( nc_write ( string_data core_path ) ( string_data . r1 out ) ) { ^ ( __ct_fail `cannot write Program.core` ) } {}
    // (the core IR's format: 6 says which function writes a text, and 5 that its summaries name every parameter
    // a function takes over or changes; a nurlc from before, given by
    // --nurlc, leaves some out, and the function would read as a reader)
    ? ! ( cert_core_version_ok ( string_data . r1 out ) ) {
        ^ ( __ct_fail `nurlc's core IR is of a format older than 7 (it does not say which function writes into what threads share, AGORA-2245): use the nurlc this nurl-cert is built with; nothing is certified` )
    } {}
    // The hashes are of the bytes the core IR was made from: nurlc prints
    // each snapshot it compiled, and certify hashes those bytes. Each file
    // on disk must hold those bytes when certify checks it, so that
    // verify, which re-hashes the files, checks the bytes that were
    // compiled. A file that differs then (or one nurlc did not read whole)
    // certifies nothing; an edit undone before that check is not seen, and
    // need not be: the recorded hash is still of the compiled bytes.
    : ( Vec String ) sources ( vec_new [String] )
    : ( Vec String ) shas ( vec_new [String] )
    : ( Vec i ) src_lines ( vec_new [i] )
    : ( Vec String ) rest1 ( vec_new [String] )
    ? ! ( cert_records . r1 err ( string_data tag ) sources shas src_lines rest1 ) { ^ ( __ct_fail `nurlc's list of sources is cut short` ) } {}
    ? == 0 ( vec_len [String] sources ) { ^ ( __ct_fail `nurlc listed no sources` ) } {}
    // Every file the program is made of lies under its root or is the
    // library's: one outside (an import that climbs out with `..`, or one
    // given by an absolute path) would put that machine's path in the
    // bundle, so the program certifies nothing.
    : ~ i qs 0
    ~ < qs ( vec_len [String] sources ) {
        : String nm ( string_clone ( vec_at [String] sources qs ) )
        ? ! ( nc_portable_name ( string_data nm ) ) {
            ( nc_eprint2 `nurl-cert: a source file outside the program's root: ` ( string_data nm ) )
            ^ ( __ct_fail `a certificate names its files relative to the program's root; certify from a root that holds every file` )
        } {}
        = qs + qs 1
    }
    : ( Vec String ) disk ( __ct_hash_all ( __ct_src_paths ( string_data . o stdlib ) sources ) )
    ? ! ( cert_same shas disk ) {
        ^ ( __ct_fail `a source file on disk is not the bytes nurlc compiled (changed during the run?); nothing is certified` )
    } {}

    // 2. nurlc: the LLVM IR and the unsafe report, and nurlc's version. They
    // go only into the manifest, so they run on a thread while the
    // translation and Lean run (`__ct_compile2`), and are read after Lean.
    // The thread starts them here, with the root the working directory,
    // which no step changes until they are read
    // (Lean's run sets its toolchain in the environment, `cert_lean_env`).
    : ( Vec String ) a2 ( vec_new [String] )
    ( vec_push [String] a2 ( string_from `--unsafe-report` ) )
    // (AGORA-1100) each binding's slot named in a comment, for the slot map
    // Drops.lean states the graphs in (`tv_slot_maps`); the code is the same
    ( vec_push [String] a2 ( string_from `--slot-names` ) )
    ? > ( string_len tsw ) 0 { ( vec_push [String] a2 ( string_clone tsw ) ) } {}
    : String tag2 ( rand_hex_str 16 )
    : String tag2_arg ( string_from `--list-sources=` )
    ( string_push_str tag2_arg ( string_data tag2 ) )
    ( vec_push [String] a2 tag2_arg )
    ( vec_push [String] a2 ( string_from src ) )
    // (Lean's environment is set before the thread starts: `cert_lean_env`)
    ? ! ( cert_lean_env ( string_data . o formal ) ) { ^ ( __ct_fail `cannot set LEAN_PATH for Lean` ) } {}
    // (formal/'s lake-manifest.json, part of the tree's hash: where it is
    // missing, the prebuild's Lake may write it while the thread hashes, so
    // the hash is taken again once the prebuild is done, below. It is looked
    // for before the prebuild starts: a manifest Lake is still writing is
    // not taken for one that was there)
    : b manifest0 ( file_exists ( string_data ( nc_join ( string_data . o formal ) `lake-manifest.json` ) ) )
    : PreBuild pb ( __ct_prebuild ( string_clone . o lean ) ( string_clone . o formal ) )
    : ~ b pb_waited F
    : ~ b prebuilt F
    : Compile2 c2 ( __ct_compile2 ( string_clone . o nurlc ) a2 ( string_clone . o formal ) )

    // 3. The translation, held to the program grammar: of what a run can
    // enter (AGORA-1870). The functions no run enters are named in the
    // coverage, `unreached`; the rest of the bundle reads the same text.
    : Reached rc ( reach_cut . r1 out )
    : ~ String verdict ( string_from `accepted` )
    // (`error`, and it was a signal that stopped Lean: exit 4, not 1)
    : ~ b undecided F
    // (`refused`: the functions the checker refuses, AGORA-2135)
    : ~ RefusedFns refused @ RefusedFns { F ( vec_new [i] ) }
    : ~ String reason ( string_new )
    : ~ Translated tr ( cert_translate . rc core T T )
    // (AGORA-1305) a term that reads library bodies has nothing assumed; if
    // the checker refuses one of its functions (probed once formal/ is
    // built, `cert_probe_refused`), the term is made again with each library
    // function a stub, as when one is assumed anyway
    ? & . tr ok ( cert_tr_has_lib_body tr ) {
        = prebuilt ( __ct_prebuild_wait pb )
        = pb_waited T
        // (in `.build`, the bundle's work directory: one a run stopped in
        // the middle of left behind is certify's own, removed on the next)
        : String pwork ( nc_join out `.build` )
        ?? ( dir_remove_all ( string_data pwork ) ) { T _ → {} F _ → {} }
        ( nc_mkdirs ( string_data pwork ) )
        ? ( cert_probe_refused ( string_data . o lean ) ( string_data pwork ) . tr lean ) {
            = tr ( cert_translate . rc core T F )
        } {}
        ?? ( dir_remove_all ( string_data pwork ) ) { T _ → {} F _ → {} }
    } {}
    : String prog_path ( nc_join out `Program.lean` )
    : String claims_path ( nc_join out `Claims.lean` )
    : String elab_path ( nc_join out `Elab.lean` )
    : ~ i nv 0
    : ~ b threads F
    // (AGORA-1639) module globals set at start: A3's claims, C.CertG
    : ~ b globs F
    : ~ b cond F
    ? . tr ok {
        : ShapeRes sh ( cert_shape . tr lean )
        ? . sh ok {
            = nv . sh nv
            = threads . sh threads
            = globs . sh globs
            = cond > ( vec_len [i] . sh assumed ) 0
        } {
            = verdict ( string_from `unsupported` )
            = reason ( string_from `the translator's output is outside the program grammar: ` )
            ( string_push_str reason ( string_data . sh why ) )
        }
    } {
        = verdict ( string_from `unsupported` )
        = reason ( string_clone . tr why )
    }
    ?? ( file_delete ( string_data prog_path ) ) { T _ → {} F _ → {} }
    : ~ b wrote_prog ( nc_is verdict `accepted` )
    ? wrote_prog {
        ? ! ( nc_write ( string_data prog_path ) ( string_data . tr lean ) ) { ^ ( __ct_fail `cannot write Program.lean` ) } {}
    } {}

    // 3b. Receive the second compile (LLVM IR + unsafe report) before Lean
    // runs, so Phase D drop extraction can produce Drops.lean for the same
    // Lean process (AGORA-1017). nurlc --version still runs on the thread.
    : Run r2 ( __ct_compile2_next c2 )
    ? ! . r2 started { ^ ( __ct_fail `nurlc did not start` ) } {}
    : ( Vec String ) sources2 ( vec_new [String] )
    : ( Vec String ) shas2 ( vec_new [String] )
    : ( Vec String ) rest2 ( vec_new [String] )
    : ( Vec i ) nls2 ( vec_new [i] )
    : b rec2 ( cert_records . r2 err ( string_data tag2 ) sources2 shas2 nls2 rest2 )
    ? | | ! rec2 ! ( cert_same sources sources2 ) ! ( cert_same shas shas2 ) {
        ^ ( __ct_fail `the compile for the LLVM IR and the unsafe report read other source bytes than the first; nothing is certified` )
    } {}
    // nurlc's own borrow walk may refuse a program the core IR still
    // describes: it has no LLVM IR then, and its unsafe records are cut short.
    : b compiled == . r2 code 0
    : String llvm_sha ? compiled ( nc_sha256_text ( string_data . r2 out ) ) ( string_new )
    // (the unsafe rows: Program.core's `unsafe` records, which verify reads
    // again; nurlc's borrow walk refusing the program cuts them short too)
    : ( Vec String ) unsafe_rows ( cert_core_unsafe_rows ( string_data . r1 out ) )
    // ... and they are the report's lines: a nurlc that writes no `unsafe`
    // records (one from before them, given by --nurlc) would otherwise make
    // a program with hand-vouched code read as having none
    ? & compiled ! ( cert_same unsafe_rows ( __ct_unsafe_rows rest2 ) ) {
        ^ ( __ct_fail `nurlc's core IR and its --unsafe-report list different unsafe places (a nurlc older than its unsafe records?); nothing is certified` )
    } {}

    // B.bind: when --llvm-ir is supplied (e.g. from `nurl.sh --certify`),
    // it must match the exact LLVM IR bytes nurlc produced here.
    ? > ( string_len . o llvm_ir ) 0 {
        ? ! compiled {
            ^ ( __ct_fail `cannot bind --llvm-ir: nurlc did not produce LLVM IR` )
        } {}
        ?? ( nc_sha256_file ( string_data . o llvm_ir ) ) {
            T h → {
                ? ! ( string_eq h llvm_sha ) {
                    ^ ( __ct_fail `the LLVM IR given with --llvm-ir differs from nurlc's output; nothing is certified` )
                } {}
            }
            F → { ^ ( __ct_fail `cannot read the LLVM IR given with --llvm-ir` ) }
        }
    } {}
    // B.bind: when --obj is supplied, hash it and validate portable --cc.
    : b has_obj > ( string_len . o obj ) 0
    : ~ String obj_sha ( string_new )
    : ~ ( Vec String ) build_flags ( vec_new [String] )
    ? has_obj {
        ? ! compiled {
            ^ ( __ct_fail `cannot bind --obj: nurlc did not produce LLVM IR` )
        } {}
        // The object binds the IR it was compiled from: that IR is --llvm-ir,
        // checked above to be nurlc's output byte for byte.
        ? == 0 ( string_len . o llvm_ir ) {
            ^ ( __ct_fail `--obj needs --llvm-ir, the LLVM IR the object was compiled from` )
        } {}
        ? ! ( cert_portable_cc ( string_data . o cc ) ) {
            ^ ( __ct_fail `--obj requires a portable compiler name with --cc (plain command name, no path separators)` )
        } {}
        ?? ( nc_sha256_file ( string_data . o obj ) ) {
            T h → { = obj_sha h }
            F → { ^ ( __ct_fail `cannot read the object file given with --obj` ) }
        }
        = build_flags ( cert_split_flags ( string_data . o cc_flags ) )
        : String rwhy ( cert_replay_build_why ( string_data . o cc ) build_flags )
        ? > ( string_len rwhy ) 0 {
            : String fw ( string_from `--obj: ` )
            ( string_push_str fw ( string_data rwhy ) )
            ^ ( __ct_fail ( string_data fw ) )
        } {}
    } {}

    : String ll_path ( nc_join out `Program.ll` )
    ? compiled {
        ? ! ( nc_write ( string_data ll_path ) ( string_data . r2 out ) ) { ^ ( __ct_fail `cannot write Program.ll` ) } {}
    } {}

    // Own functions (used by both Phase D drop extraction and coverage).
    : ( Vec FnRow ) fns ( cert_functions ( string_data . r1 out ) )
    : i nf ( vec_len [FnRow] fns )

    // Phase D: pure-NURL drop validation and D.FnCFG extraction (AGORA-1017).
    : DropsExtract de ? compiled ( cert_extract_drops ( string_data . r2 out ) ( string_data . r1 out ) ( string_data . tr core ) fns ( string_data . tr lean ) prof )
    @ DropsExtract { F ( string_new ) 0 nf ( string_new ) ( vec_new [i] ) ( vec_new [String] ) 0 0 }
    ? & compiled . de has_mismatch {
        = verdict ( string_from `error` )
        = reason ( string_from `LLVM drop validation failed: ` )
        ( string_push_str reason ( string_data . de mismatch_reason ) )
        // Program.lean stays, hashed as on the accepted path: verify reads
        // the claim template's shape (threads, conditional) from it.
    } {}

    // 4. Lean: the claims, checked (plus optional Elab, Caps, Drops in one run).
    : String formal ( string_clone . o formal )
    : ( Vec ( Vec String ) ) axioms ( vec_new [( Vec String )] )
    : ( Vec String ) statuses ( vec_new [String] )
    : i nclaims ( cert_claim_count threads )
    : ~ b elab F
    // why a candidate the checker accepts has no Cert.elab (printed)
    : ~ String elab_why ( string_new )
    // Phase D (Drops.lean)
    : String drops_path ( nc_join out `Drops.lean` )
    : ~ b try_drops F
    : ~ b drops F
    : ~ String drops_err ( string_new )
    // N.cap: attempted, proved, why not, and what the manifest says of it
    : String caps_path ( nc_join out `Caps.lean` )
    : String ctab_path ( nc_join out `caps.tsv` )
    : ~ b try_caps F
    : ~ b caps F
    : ~ String caps_why ( string_from `the program is not accepted: nothing is claimed of it` )
    : ~ Json caps_json ( json_obj_new )
    : ~ ( Vec String ) caps_doors ( vec_new [String] )
    : ~ ( Vec String ) caps_axioms ( vec_new [String] )
    : ~ String caps_status ( string_from `open` )
    ? ( nc_is verdict `accepted` ) {
        : String claims ( cert_claims_lean prof nv threads cond globs . tr lean ( cert_verdict_part ) )
        ? ! ( nc_write ( string_data claims_path ) ( string_data claims ) ) { ^ ( __ct_fail `cannot write Claims.lean` ) } {}
        // C.Elab: does the kernel build this very term from the core IR's
        // words? Lean decides, in the claims' run, for every term
        // that can be elabIR's at all (`cert_elab_candidate`: one with a
        // constructor elabIR never builds cannot, so Lean is not asked). A
        // core IR that is not UTF-8 has no words. Conditional bundles (with
        // stubs) get no Elab.lean in this step (AGORA-1033).
        : ~ b try_elab F
        ? ( cert_elab_candidate ( string_data . tr lean ) ) {
            ?? ( cert_elab_lean . tr core threads cond globs ( cert_marked ( string_data . tr lean ) ) ( cert_rec_depth . tr lean ) ( cert_lib_names tr ) . tr lean ( cert_elab_part ) ) {
                T el → { = try_elab ( nc_write ( string_data elab_path ) ( string_data el ) ) }
                F → {}
            }
        } {}
        // N.cap (AGORA-1013): the functions a run can enter, the classes
        // they reach (the core IR, through the capability table), and
        // Caps.lean, which Lean checks in the same run, as an optional part.
        : String ctab_src ( nc_join ( string_data . o stdlib ) `stdlib/caps.tsv` )
        ?? ( nc_read ( string_data ctab_src ) ) {
            T tab → {
                ?? ( cert_caps_make . tr lean . rc core tab ( cert_lib_names tr ) . tr cut ) {
                    T cm → {
                        ? & ( nc_write ( string_data caps_path ) ( string_data ( cert_caps_lean . cm runs prof threads globs ) ) )
                        ( nc_write ( string_data ctab_path ) ( string_data tab ) ) {
                            = try_caps T
                            = caps_json . cm json
                            = caps_doors ( vec_clone [String] . . cm res doors )
                        } {}
                    }
                    F e → { = caps_why e }
                }
            }
            F → { = caps_why ( string_from `no capability table (stdlib/caps.tsv) under the standard library's root` ) }
        }
        // Phase D: write Drops.lean when at least one own function extracted cleanly.
        ? & & compiled ! . de has_mismatch > . de n_proved 0 {
            = try_drops ( nc_write ( string_data drops_path ) ( string_data . de drops_lean ) )
        } {}
        : String work ( nc_join out `.build` )
        // A fresh directory for the one Lean file the check runs
        // (`cert_lean_check3`: the bundle's modules, combined).
        ?? ( dir_remove_all ( string_data work ) ) { T _ → {} F _ → {} }
        ( nc_mkdirs ( string_data work ) )
        // (AGORA-1305: once only; the probe may have waited already)
        ? ! pb_waited {
            = prebuilt ( __ct_prebuild_wait pb )
            = pb_waited T
        } {}
        : LeanRun lr ( cert_lean_check4 ( string_data . o lean ) ( string_data formal ) out ( string_data work ) try_elab try_caps try_drops prebuilt )
        : b said ( cert_lean_refused . lr log )
        : b failed | ! . lr ran ( cert_lean_has_error . lr log )
        // (not after a run that a signal stopped: it says of no part that it failed)
        ? | said & failed == 0 . lr signal {
            = refused ( cert_lean_refused_fns ( string_data . o lean ) ( string_data formal ) out ( string_data work ) cond . lr log )
        } {}
        // (Lean's explanation of the failure may itself fail on a deep
        // term: the refusal is then proved in a run of its own)
        : Refutation rf ? & & ! said failed == 0 . lr signal ( cert_lean_refutes ( string_data . o lean ) ( string_data formal ) out ( string_data work ) threads cond globs . lr log refused ) @ Refutation { F 0 0 . lr signal }
        ? | said . rf proved {
            = verdict ( string_from `refused` )
            = reason ( __ct_refused_why refused . tr names fns threads cond globs ! said )
        } {
            ? failed {
                // (Lean could not decide: the environment failed, not the
                // program; cert_certify keeps the bundle there was)
                = env_failed T
                = verdict ( string_from `error` )
                ? != 0 . rf signal {
                    = undecided T
                    = reason ( string_from `undecided: signal ` )
                    ( string_push_int reason . rf signal )
                    ( string_push_str reason ` stopped Lean before it had checked the program` )
                    ? == 9 . rf signal { ( string_push_str reason ` (as a machine does that has no memory left)` ) } {}
                } {
                    = reason ( string_from `Lean did not check the claims: ` )
                    ( string_push_str reason ( string_data ( __ct_first_line . lr log ) ) )
                }
                ( nurl_eprint ( string_data . lr log ) )
            } {}
        }
        // (AGORA-1983) The checker accepts the term, and nurlc refuses the
        // program: there is no binary that a certificate could be of, and
        // what nurlc's rules know and the model does not (that a text, or
        // what an Arc shares, may not be written) is what it refuses for.
        ? & & ( nc_is verdict `accepted` ) ! compiled ! . o core_only {
            = verdict ( string_from `unsupported` )
            = reason ( string_from `nurlc refuses the program: ` )
            ( string_push_str reason ( string_data ( __ct_nurlc_err rest2 ) ) )
        } {}
        // The bundle keeps Elab.lean only for a program the checker accepts
        // and a run that proved Cert.elab on the standard axioms; otherwise
        // it is as before, its term the translator's (the translation row).
        = elab & & try_elab ( nc_is verdict `accepted` ) ( cert_elab_proved lr )
        ? & & try_elab ( nc_is verdict `accepted` ) ! elab {
            = elab_why ( __ct_first_err . lr elab_log )
            ? == 0 ( string_len elab_why ) { = elab_why ( string_from `Lean did not prove it on the standard axioms` ) } {}
        } {}
        // Phase D: keep Drops.lean only when the program is accepted and Lean
        // proved Cert.drops_safe under the profile's axioms.
        = drops & & try_drops ( nc_is verdict `accepted` ) ( cert_drops_proved lr prof )
        ? & & try_drops ( nc_is verdict `accepted` ) ! drops {
            = drops_err ( __ct_first_err . lr drops_log )
            ? == 0 ( string_len drops_err ) { = drops_err ( string_from `Lean did not prove Cert.drops_safe under the profile's axioms` ) } {}
        } {}
        ?? ( dir_remove_all ( string_data work ) ) { T _ → {} F _ → {} }
        ? ! elab { ?? ( file_delete ( string_data elab_path ) ) { T _ → {} F _ → {} } } {}
        ? ! drops { ?? ( file_delete ( string_data drops_path ) ) { T _ → {} F _ → {} } } {}
        = caps & & try_caps ( nc_is verdict `accepted` ) ( cert_caps_proved lr )
        ? caps {
            ?? ( cert_lean_axioms . lr caps_log `Cert.n_cap` ) {
                T ax → { = caps_axioms ( cert_axiom_list ax ) }
                F → {}
            }
            = caps_status ( string_from ( cert_status_of prof caps_axioms ) )
            = caps_why ( string_new )
            ? ( nc_is caps_status `open` ) {
                = caps F
                = caps_why ( string_from `Cert.n_cap rests on axioms beyond the profile's` )
            } {
                // a conditional bundle's N.cap is about the program with its
                // stubs: assumed, as its M claims are (AGORA-1033)
                ? cond { = caps_status ( string_from `assumed` ) } {}
            }
        } {
            ? & try_caps ( nc_is verdict `accepted` ) {
                = caps_why ( string_from `Lean did not check the list of functions a run can enter: ` )
                ( string_push_str caps_why ( string_data ( __ct_first_err . lr caps_log ) ) )
            } {}
        }
        ? ! caps {
            ?? ( file_delete ( string_data caps_path ) ) { T _ → {} F _ → {} }
            ?? ( file_delete ( string_data ctab_path ) ) { T _ → {} F _ → {} }
            = caps_status ( string_from `open` )
            = caps_axioms ( vec_new [String] )
        } {}
        : ~ i k 0
        ~ < k nclaims {
            ?? ( cert_lean_axioms . lr log ( cert_claim_lean k ) ) {
                T ax → {
                    : ( Vec String ) al ( cert_axiom_list ax )
                    ? ( nc_is verdict `accepted` ) {
                        : s raw ( cert_status_of prof al )
                        : s cst ? & cond == 0 ( nurl_str_eq raw `open` ) `assumed` raw
                        ( vec_push [String] statuses ( string_from cst ) )
                    } { ( vec_push [String] statuses ( string_from `open` ) ) }
                    ( vec_push [( Vec String )] axioms al )
                }
                F → {
                    ( vec_push [String] statuses ( string_from `open` ) )
                    ( vec_push [( Vec String )] axioms ( vec_new [String] ) )
                }
            }
            = k + k 1
        }
        ? ! ( nc_is verdict `accepted` ) {
            // No proved claim may stand next to a refusal.
            ?? ( file_delete ( string_data claims_path ) ) { T _ → {} F _ → {} }
        } {}
    } {
        : ~ i k 0
        ~ < k nclaims {
            ( vec_push [String] statuses ( string_from `open` ) )
            ( vec_push [( Vec String )] axioms ( vec_new [String] ) )
            = k + k 1
        }
    }

    // F.model (AGORA-1022): the program's functional model, for a program
    // the checker accepts and F runs (no threads, no assumed functions):
    // its value-carrying core IR from the same sources (Model.core), the
    // model fmodel writes of it (Model.lean), checked in a Lean run of its
    // own; kept only when its theorems rest on the standard axioms.
    : String model_path ( nc_join out `Model.lean` )
    : String mcore_path ( nc_join out `Model.core` )
    : ~ b model F
    : ~ String model_why ( string_from ? ! . o model `not asked for (certify --model)` ? ( nc_is verdict `accepted` ) `the functional model is of a program without threads or assumed functions` `the program is not accepted: nothing is claimed of it` )
    : ~ ( Vec String ) model_axioms ( vec_new [String] )
    ? & & & . o model ( nc_is verdict `accepted` ) ! threads ! cond {
        : ( Vec String ) a3 ( vec_new [String] )
        ( vec_push [String] a3 ( string_from `--emit-core=values` ) )
        ? > ( string_len tsw ) 0 { ( vec_push [String] a3 ( string_clone tsw ) ) } {}
        : String tag3 ( rand_hex_str 16 )
        : String tag3_arg ( string_from `--list-sources=` )
        ( string_push_str tag3_arg ( string_data tag3 ) )
        ( vec_push [String] a3 tag3_arg )
        ( vec_push [String] a3 ( string_from src ) )
        : Run rv ( cert_nurlc_core ( string_data . o nurlc ) a3 )
        : ( Vec String ) sources3 ( vec_new [String] )
        : ( Vec String ) shas3 ( vec_new [String] )
        : ( Vec String ) rest3 ( vec_new [String] )
        : ( Vec i ) nls3 ( vec_new [i] )
        : b rec3 & & . rv started == . rv code 0 ( cert_records . rv err ( string_data tag3 ) sources3 shas3 nls3 rest3 )
        ? | | ! rec3 ! ( cert_same sources sources3 ) ! ( cert_same shas shas3 ) {
            = model_why ( string_from `the compile for the value-carrying core IR read other source bytes than the first, or failed` )
        } {
            ?? ( fmodel_bundle ( string_data . rv out ) ) {
                T mt → {
                    ? & ( nc_write ( string_data mcore_path ) ( string_data . rv out ) ) ( nc_write ( string_data model_path ) ( string_data mt ) ) {
                        : String mwork ( nc_join out `.build` )
                        ?? ( dir_remove_all ( string_data mwork ) ) { T _ → {} F _ → {} }
                        ( nc_mkdirs ( string_data mwork ) )
                        : ModelRun mr ( cert_lean_model ( string_data . o lean ) ( string_data formal ) out ( string_data mwork ) )
                        ?? ( dir_remove_all ( string_data mwork ) ) { T _ → {} F _ → {} }
                        ? . mr proved {
                            = model T
                            = model_axioms ( vec_clone [String] . mr axioms )
                            = model_why ( string_new )
                        } { = model_why ( string_clone . mr why ) }
                    } { = model_why ( string_from `cannot write Model.core or Model.lean` ) }
                }
                F e → {
                    = model_why ( string_from `outside the functional model: ` )
                    ( string_push_str model_why ( string_data e ) )
                }
            }
        }
    } {}
    ? ! model {
        ?? ( file_delete ( string_data model_path ) ) { T _ → {} F _ → {} }
        ?? ( file_delete ( string_data mcore_path ) ) { T _ → {} F _ → {} }
    } {}

    // Receive nurlc's version and formal/'s hash from the thread and restore
    // working directory.
    ? ! pb_waited { : b _pb ( __ct_prebuild_wait pb ) } {}
    : Run r3 ( __ct_compile2_next c2 )
    : Run r4 ( __ct_compile2_next c2 )
    ( thread_join . c2 th )
    : String formal_tree ? & . r4 started manifest0 ( string_clone . r4 out ) ( cert_formal_hash ( string_data formal ) )
    ?? ( env_chdir ( string_data back ) ) { T _ → {} F _ → {} }
    : String nurlc_ver ( __ct_first_line . r3 out )

    // 5. The manifest.
    // Phase D per-function binary status and aggregate binary status.
    : b acc ( nc_is verdict `accepted` )
    : ( Vec String ) bin_statuses ( vec_new [String] )
    : ( Vec String ) bin_reasons ( vec_new [String] )
    : ~ i bj 0
    ~ < bj nf {
        : i b_fst ? & compiled < bj ( vec_len [i] . de fn_status ) ( vec_at [i] . de fn_status bj ) 1
        : String b_fwhy ? & compiled < bj ( vec_len [String] . de fn_reason ) ( string_clone ( vec_at [String] . de fn_reason bj ) ) ( string_new )
        : s bst ( cert_fn_bin_st compiled b_fst acc drops prof )
        : String bwhy ( cert_fn_bin_why compiled b_fst b_fwhy acc drops drops_err )
        ( vec_push [String] bin_statuses ( string_from bst ) )
        ( vec_push [String] bin_reasons bwhy )
        = bj + bj 1
    }
    : s bin_agg ( cert_agg_binary_status bin_statuses fns . rc left )

    // each function's span in lines, counted here from the snapshots nurlc
    // compiled (cov_span): a bundle's coverage table reads no source file
    : ( Vec CovFn ) cfs ( vec_new [CovFn] )
    : ~ i cj 0
    ~ < cj nf {
        : FnRow cr ( vec_at [FnRow] fns cj )
        : i cl ?? ( string_to_int . cr line ) { T x → x F _ → 0 }
        ( vec_push [CovFn] cfs @ CovFn { ( string_clone . cr file ) cl ( string_new ) ( string_new ) ( string_clone . cr name ) } )
        = cj + cj 1
    }
    // Assumed functions' ledger rows and premise ids (AGORA-1033).
    : ( Vec AssumedRow ) assumed_rows ( vec_new [AssumedRow] )
    : ( Vec String ) assumed_ids ( vec_new [String] )
    // (AGORA-1187: the term's numbering, the library functions it takes in
    // among the program's)
    : ( Vec FnRow ) pfns ( cert_prog_functions ( string_data . tr core ) ( cert_lib_names tr ) )
    : i npf ( vec_len [FnRow] pfns )
    ? cond {
        : i nst ( vec_len [TlStub] . tr stubs )
        : ~ i si 0
        ~ < si nst {
            : TlStub sb ( vec_at [TlStub] . tr stubs si )
            : String loc ( string_new )
            ? & >= . sb idx 0 < . sb idx npf {
                : FnRow fr ( vec_at [FnRow] pfns . sb idx )
                ( string_push_str loc ( string_data . fr file ) )
                ( string_push_str loc `:` )
                ( string_push_str loc ( string_data . fr line ) )
            } {}
            ( vec_push [AssumedRow] assumed_rows @ AssumedRow {
                . sb idx ( string_clone . sb name ) ( string_clone . sb sig )
                ( string_clone . sb callees ) . sb has_thru ( string_clone . sb why ) loc
            } )
            ( vec_push [String] assumed_ids ( cert_assumed_id ( string_data . sb name ) ) )
            = si + si 1
        }
        // (AGORA-1644: and every function the term has no place for)
        ? ( cert_open . tr lean ) { ( vec_push [String] assumed_ids ( string_from CERT_LEFT_OUT ) ) } {}
        ? ( cert_holes . tr lean ) { ( vec_push [String] assumed_ids ( string_from CERT_LEFT_GLOBS ) ) } {}
        ? > ( vec_len [String] ( cert_hidden_drops . tr core cond ) ) 0 { ( vec_push [String] assumed_ids ( string_from CERT_HIDDEN_DROPS ) ) } {}
    } {}
    : Json m ( json_obj_new )
    ( mj_str m `schema` CERT_SCHEMA )
    : Json tool ( json_obj_new )
    ( mj_str tool `name` `nurl-cert` )
    ( mj_str tool `version` NURLCERT_VERSION )
    ( mj_set m `tool` tool )
    ( mj_str m `profile` prof )
    : Json pg ( json_obj_new )
    ( mj_str pg `source` src )
    ( mj_str pg `verdict` ( string_data verdict ) )
    ( mj_str pg `reason` ( string_data reason ) )
    ( mj_int pg `slots` nv )
    ( mj_set m `program` pg )

    // Library-boundary summaries (AGORA-1014): read B.summaryTable from
    // formal/B/Summaries.lean and mechanically verify every library summary
    // used by non-assumed own functions has a row.
    : ( Vec String ) assumed_names ( vec_new [String] )
    : ~ i ani 0
    ~ < ani ( vec_len [AssumedRow] assumed_rows ) {
        ( vec_push [String] assumed_names ( string_clone . ( vec_at [AssumedRow] assumed_rows ani ) name ) )
        = ani + ani 1
    }
    : ( Vec LibSumRow ) sum_tab ?? ( cert_load_summaries ( string_data formal ) ) {
        T x → x
        F e → { ^ ( __ct_fail ( string_data e ) ) }
    }
    : ( Vec LibSumRow ) lib_sums ?? ( cert_core_lib_summaries ( string_data . tr core ) sum_tab assumed_names ( cert_lib_names tr ) . tr ok ) {
        T x → x
        F e → { ^ ( __ct_fail ( string_data e ) ) }
    }
    : ( Vec String ) lib_premise_ids ( cert_lib_summary_premise_ids lib_sums )

    // the encodings the kernel's term rests on, each a ledger row
    : ~ ( Vec String ) enc ( vec_new [String] )
    ? elab { = enc ( cert_enc_ids ( string_data . tr lean ) ) } {}
    : Json cl ( json_arr_new )
    : ~ i k 0
    ~ < k nclaims {
        : String st ?? ( vec_get [String] statuses k ) { T x → ( string_clone x ) F → ( string_from `open` ) }
        : ( Vec String ) ax ?? ( vec_get [( Vec String )] axioms k ) { T x → ( vec_clone [String] x ) F → ( vec_new [String] ) }
        : String why ? ( nc_is st `open` ) ( string_clone reason ) ( string_new )
        : String prem ( cert_claim_premises prof k elab enc assumed_ids lib_premise_ids drops ( vec_len [String] unsafe_rows ) )
        : s eff ( cert_m_effective_status ( string_data st ) bin_agg )
        ( json_arr_push cl ( __ct_claim_m ( cert_claim_id k ) ( cert_claim_lean k ) ( string_data st ) bin_agg eff
        ( string_data ( cert_sentence_of threads cond globs ( cert_open . tr lean ) k F ) ) ( string_data ( cert_sentence_of threads cond globs ( cert_open . tr lean ) k T ) ) ( string_data why ) ax ( string_data prem ) ) )
        = k + k 1
    }
    // M.unsafe: what nurlc's report says.
    : i nu ( vec_len [String] unsafe_rows )
    : String uen ( cert_unsafe_en nu )
    : String ufi ( cert_unsafe_fi nu )
    : s ust ? compiled `assumed` `open`
    : s uwhy ? compiled `nurlc --unsafe-report` `nurlc refuses to compile the program, so its unsafe report is incomplete`
    ( json_arr_push cl ( __ct_claim `M.unsafe` `` ust ( string_data uen ) ( string_data ufi )
    uwhy ( vec_new [String] ) `unsafe-report` ) )
    // N.cap: which functions a run can enter (Cert.n_cap), and the classes
    // they reach (AGORA-1013)
    : String cen ? caps ( cert_caps_sentence_en caps_doors ) ( string_from ( cert_caps_open_en ) )
    : String cfi ? caps ( cert_caps_sentence_fi caps_doors ) ( string_from ( cert_caps_open_fi ) )
    : String cprem ( cert_caps_premises prof caps elab enc nu assumed_ids )
    ( json_arr_push cl ( __ct_claim `N.cap` `Cert.n_cap` ( string_data caps_status ) ( string_data cen ) ( string_data cfi )
    ( string_data caps_why ) caps_axioms ( string_data cprem ) ) )
    // F.model: what the program computes and prints (Prog.model_main_eq)
    ( json_arr_push cl ( __ct_claim `F.model` `Prog.model_main_eq` ? model `proved` `open` ( cert_model_en model ) ( cert_model_fi model )
    ( string_data model_why ) model_axioms ( cert_model_premises ) ) )
    ( mj_set m `claims` cl )
    ? caps { ( mj_set m `capabilities` caps_json ) } {}

    // Coverage: the program's own functions.
    : Json cov ( json_obj_new )
    : Json fa ( json_arr_new )
    // A function's status is the program's: its claims' weakest status
    // when accepted (`proved` only when every M claim is kernel-proved;
    // `conditional` in a conditional certificate when every M claim is
    // `assumed`), else the verdict.
    : String fst ( cert_cov_status verdict statuses cond prof )
    // A function the translation does not cover is `unsupported` with its
    // own reason (`error` where the translation stopped on it), whatever the
    // others are (AGORA-1015). One it covers in a program that is not
    // translated whole is `open`: no claim is proved for it. The functions
    // after the one the translation stopped in are `error`, not reached; and
    // where it refused the program before it translated any function (no
    // `main`), every one is `unsupported`, with the program's reason.
    : i six ( __ct_stop_ix . tr miss )
    : ~ String stopped ( string_new )
    // (the function it stopped in: the entry before the mark)
    : ~ String stop_at ( string_new )
    ? >= six 0 { = stopped ( string_clone . ( vec_at [TlMiss] . tr miss six ) why ) } {}
    ? > six 0 { = stop_at ( string_clone . ( vec_at [TlMiss] . tr miss - six 1 ) name ) } {}
    : b none_reached == six 0
    : ~ b past F
    : ( Vec String ) cst ( vec_new [String] )
    : ( Vec i ) ccount ( vec_new [i] )
    : ~ i j 0
    ~ < j nf {
        ?? ( vec_get [FnRow] fns j ) {
            T f → {
                : ~ String st ( string_clone fst )
                : ~ String why ( string_clone reason )
                : i mi ( __ct_miss_at . tr miss ( string_data . f name ) )
                ? ( reach_left . rc left ( string_data . f name ) ) {
                    = st ( string_from `unreached` )
                    = why ( string_from CERT_UNREACHED )
                } {
                    ? >= mi 0 {
                        = why ( string_clone . ( vec_at [TlMiss] . tr miss mi ) why )
                        : i unread . ( vec_at [TlMiss] . tr miss mi ) unread
                        ? == unread 2 { = why ( string_clone . ( vec_at [TlMiss] . tr miss mi ) nostub ) } {}
                        = st ( string_from ? != unread 0 `error` `unsupported` )
                        ? & > ( string_len stop_at ) 0 ( nc_is . f name ( string_data stop_at ) ) { = past T } {}
                    } {
                        ? none_reached {
                            = st ( string_from `unsupported` )
                            = why ( string_from `not translated: the program is refused before its functions are: ` )
                            ( string_push_str why ( string_data stopped ) )
                        } {
                            ? past {
                                = st ( string_from `error` )
                                = why ( string_clone stopped )
                            } {
                                ? ( nc_is verdict `unsupported` ) {
                                    = st ( string_from `open` )
                                    = why ( string_from `translated; the program is not: ` )
                                    ( string_push_str why ( string_data reason ) )
                                } {}
                                // (one the checker has nothing against, where
                                // it is known which it refuses)
                                ? & & ( nc_is verdict `refused` ) . refused known ! ( __ct_is_refused refused . tr names . f name ) {
                                    = st ( string_from `open` )
                                } {}
                            }
                        }
                    }
                }
                ( cert_cov_count cst ccount ( string_data st ) )
                : Json fo ( json_obj_new )
                ( mj_str fo `name` ( string_data . f name ) )
                ( mj_str fo `file` ( string_data . f file ) )
                ( mj_str fo `line` ( string_data . f line ) )
                ( mj_int fo `lines` ( cov_span cfs j sources src_lines ) )
                ( mj_str fo `status` ( string_data st ) )
                ( mj_str fo `reason` ( string_data why ) )
                ( mj_str fo `binary` ( string_data ( vec_at [String] bin_statuses j ) ) )
                ( mj_str fo `binary_reason` ( string_data ( vec_at [String] bin_reasons j ) ) )
                ( json_arr_push fa fo )
            }
            F _ → {}
        }
        = j + j 1
    }
    ( mj_set cov `functions` fa )
    : ~ i jc 0
    ~ < jc ( vec_len [String] cst ) {
        ( mj_int cov ( string_data ( vec_at [String] cst jc ) ) ( vec_at [i] ccount jc ) )
        = jc + jc 1
    }
    ( mj_set m `coverage` cov )

    // Hashes.
    : Json hs ( json_obj_new )
    : Json sa ( json_arr_new )
    : i ns ( vec_len [String] sources )
    : ~ i q 0
    ~ < q ns {
        ?? ( vec_get [String] sources q ) {
            T p → {
                : Json so ( json_obj_new )
                ( mj_str so `path` ( string_data p ) )
                ?? ( vec_get [String] shas q ) {
                    T h → ( mj_str so `sha256` ( string_data h ) )
                    F _ → {}
                }
                ( json_arr_push sa so )
            }
            F _ → {}
        }
        = q + q 1
    }
    ( mj_set hs `sources` sa )
    ( mj_str hs `core_ir` ( string_data ( nc_sha256_text ( string_data . r1 out ) ) ) )
    ? compiled { ( mj_str hs `llvm_ir` ( string_data llvm_sha ) ) } {}
    ? wrote_prog { ( mj_str hs `program_lean` ( string_data ( nc_sha256_text ( string_data . tr lean ) ) ) ) } {}
    ? ( nc_is verdict `accepted` ) {
        ?? ( nc_sha256_file ( string_data claims_path ) ) {
            T h → ( mj_str hs `claims_lean` ( string_data h ) )
            F → {}
        }
    } {}
    ? elab {
        ?? ( nc_sha256_file ( string_data elab_path ) ) { T h → ( mj_str hs `elab_lean` ( string_data h ) ) F → {} }
    } {}
    ? drops {
        ?? ( nc_sha256_file ( string_data drops_path ) ) { T h → ( mj_str hs `drops_lean` ( string_data h ) ) F → {} }
    } {}
    ? model {
        ?? ( nc_sha256_file ( string_data mcore_path ) ) { T h → ( mj_str hs `model_core` ( string_data h ) ) F → {} }
        ?? ( nc_sha256_file ( string_data model_path ) ) { T h → ( mj_str hs `model_lean` ( string_data h ) ) F → {} }
    } {}
    ? caps {
        ?? ( nc_sha256_file ( string_data caps_path ) ) { T h → ( mj_str hs `caps_lean` ( string_data h ) ) F → {} }
        ?? ( nc_sha256_file ( string_data ctab_path ) ) { T h → ( mj_str hs `caps_tsv` ( string_data h ) ) F → {} }
    } {}
    ? has_obj {
        ( mj_str hs `object` ( string_data obj_sha ) )
        : Json bld ( json_obj_new )
        ( mj_str bld `cc` ( string_data . o cc ) )
        ( mj_set bld `flags` ( mj_strs build_flags ) )
        // the target switch Program.ll was compiled with (none on x86-64)
        : ( Vec String ) nfl ( vec_new [String] )
        ? > ( string_len tsw ) 0 { ( vec_push [String] nfl ( string_clone tsw ) ) } {}
        ( mj_set bld `nurlc_flags` ( mj_strs nfl ) )
        ( mj_set m `build` bld )
    } {}
    ? > ( string_len . o binary ) 0 {
        : Json bo ( json_obj_new )
        // (its file name only: the directory is the machine's)
        : String bname ( path_basename ( string_data . o binary ) )
        ? | ! ( nc_portable_name ( string_data bname ) ) ( string_contains bname `/` ) {
            ^ ( __ct_fail `the binary's file name (--binary) is not a plain file name: it has a colon, a backslash or a dot-dot part` )
        } {}
        ( mj_str bo `path` ( string_data bname ) )
        ?? ( nc_sha256_file ( string_data . o binary ) ) {
            T h → ( mj_str bo `sha256` ( string_data h ) )
            F → { ^ ( __ct_fail `cannot read the binary given with --binary` ) }
        }
        ( mj_set hs `binary` bo )
    } {}
    ( mj_set m `hashes` hs )

    // Versions.
    : Json vs ( json_obj_new )
    ( mj_str vs `nurlc` ( string_data nurlc_ver ) )
    ( mj_str vs `formal_tree` ( string_data formal_tree ) )
    ( mj_str vs `formal_commit` ( string_data ( __ct_formal_commit ( string_data formal ) ) ) )
    : String tc_path ( nc_join ( string_data formal ) `lean-toolchain` )
    : String tc ?? ( nc_read ( string_data tc_path ) ) { T t → ( string_trim t ) F → ( string_new ) }
    ( mj_str vs `lean_toolchain` ( string_data tc ) )
    ( mj_set m `versions` vs )

    ( mj_set m `ledger` ( cert_ledger prof unsafe_rows threads globs elab ( cert_marked ( string_data . tr lean ) ) enc assumed_rows lib_sums caps drops model ( vec_len [String] . rc left ) ( cert_open . tr lean ) ( cert_hole_names . tr core ) ( cert_hidden_drops . tr core cond ) ) )

    : String text ( json_pretty m )
    ( string_push_char text 10 )
    // The manifest is what makes the bundle complete (cert_certify swaps it
    // in when it is there), so a write that fails must not leave part of one.
    : String mpath ( nc_join out `manifest.json` )
    ? ! ( nc_write ( string_data mpath ) ( string_data text ) ) {
        ?? ( file_delete ( string_data mpath ) ) { T _ → {} F _ → {} }
        ^ ( __ct_fail `cannot write manifest.json` )
    } {}
    = written T

    ( nurl_print ( string_data verdict ) )
    ? > ( string_len reason ) 0 { ( nurl_print `: ` ) ( nurl_print ( string_data reason ) ) } {}
    ( nurl_print `\n` )
    ? ( nc_is verdict `accepted` ) {
        : ~ b all T
        : ~ i z 0
        ~ < z nclaims {
            ?? ( vec_get [String] statuses z ) {
                T st → {
                    ( nurl_print `  ` )
                    ( nurl_print ( cert_claim_id z ) )
                    ( nurl_print ` ` )
                    ( nurl_println ( string_data st ) )
                    ? ( nc_is st `open` ) { = all F } {}
                }
                F _ → {}
            }
            = z + z 1
        }
        ( nurl_print `  N.cap ` )
        ( nurl_println ( string_data caps_status ) )
        ? > ( string_len caps_why ) 0 {
            ( nurl_print `  N.cap not proved: ` )
            ( nurl_println ( string_data caps_why ) )
        } {}
        ? cond {
            ( nurl_print `  assumed: ` )
            ( nurl_print_int ( vec_len [AssumedRow] assumed_rows ) )
            ( nurl_println ` function(s)` )
        } {}
        ? ( cert_open . tr lean ) {
            ( nurl_print `  left out: ` )
            ( nurl_print_int + ( vec_len [String] . tr cut ) 1 )
            ( nurl_println ` function(s) with no term, or above one, main's body among them: assumed, whatever they call` )
        } {}
        ? > ( vec_len [String] . rc left ) 0 {
            ( nurl_print `  no run enters: ` )
            ( nurl_print_int ( vec_len [String] . rc left ) )
            ( nurl_println ` function(s), left out of the term` )
        } {}
        ( nurl_println ? elab `  term: Cert.elab (the kernel built it from the core IR's words)` `  term: the translator's (the translation ledger row)` )
        ? > ( string_len elab_why ) 0 {
            ( nurl_print `  Cert.elab not proved: ` )
            ( nurl_println ( string_data elab_why ) )
        } {}
        ? model { ( nurl_println `  F.model: Model.lean (Prog.model_main_eq: the run of main is Model.main)` ) } {
            ? . o model {
                ( nurl_print `  F.model not proved: ` )
                ( nurl_println ( string_data model_why ) )
            } {}
        }
        ? drops {
            ( nurl_print `  drops: Drops.lean (` )
            ( nurl_print_int . de n_proved )
            ( nurl_print `/` )
            ( nurl_print_int nf )
            ( nurl_print ` own functions ` )
            ( nurl_print ? != 0 ( nurl_str_eq prof `kernel` ) `proved-path-model` `validated` )
            ( nurl_println `)` )
            // (per LLVM graph, as Drops.lean's records are: a function and
            // its `.ctl` body are two graphs, while the line above counts
            // own functions)
            ? > + . de n_emb . de n_noemb 0 {
                ( nurl_print `  embedded: ` )
                ( nurl_print_int . de n_emb )
                ( nurl_print `/` )
                ( nurl_print_int + . de n_emb . de n_noemb )
                ( nurl_print ` validated LLVM graphs have their function's body placed in them` )
                ? > . de n_emb 0 { ( nurl_println ` (Cert.drops_embedded)` ) } { ( nurl_println `` ) }
            } {}
        } {
            ? > ( string_len drops_err ) 0 {
                ( nurl_print `  Cert.drops_safe not proved: ` )
                ( nurl_println ( string_data drops_err ) )
            } {}
        }
        ^ ? all 0 1
    } {}
    ? ( nc_is verdict `refused` ) { ^ 3 } {}
    ? ( nc_is verdict `unsupported` ) { ^ 2 } {}
    ^ ? undecided 4 1
}

// lean.nu — Lean as nurl-cert runs it: the checked tree of formal/, its
// hash, and one run of the kernel over a bundle's Program.lean and
// Claims.lean (and, for a program in C.Elab's subset, Elab.lean).

$ `util.nu`
$ `claims.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/time.nu`

// ── formal/'s tree ───────────────────────────────────────────────────
//
// What a certificate is checked against: every Lean source of formal/ and
// the files that pin how it is built (lakefile.toml, lean-toolchain,
// lake-manifest.json); `.lake/` (build output) is not part of it. The
// tree's hash is the sha256 of `sha256sum`-style lines, one per file in
// byte order of the relative paths, so `sha256sum` reproduces it.

@ __lt_wanted String name → b {
    ? ( string_ends_with name `.lean` ) { ^ T } {}
    : s n ( string_data name )
    ^ | | != 0 ( nurl_str_eq n `lakefile.toml` ) != 0 ( nurl_str_eq n `lean-toolchain` )
    != 0 ( nurl_str_eq n `lake-manifest.json` )
}

@ __lt_walk s root s rel ( Vec String ) out → v {
    : String dir ? == 0 ( nurl_str_len rel ) ( string_from root ) ( nc_join root rel )
    ?? ( dir_list ( string_data dir ) ) {
        T names → {
            : i n ( vec_len [String] names )
            : ~ i k 0
            ~ < k n {
                ?? ( vec_get [String] names k ) {
                    T e → {
                        : s es ( string_data e )
                        ? & & == 0 ( nurl_str_eq es `.lake` ) == 0 ( nurl_str_eq es `.` ) == 0 ( nurl_str_eq es `..` ) {
                            : String r ? == 0 ( nurl_str_len rel ) ( string_from es ) ( nc_join rel es )
                            : String full ( nc_join root ( string_data r ) )
                            ?? ( fs_stat ( string_data full ) ) {
                                T st → {
                                    ? ( stat_is_dir st ) {
                                        ( __lt_walk root ( string_data r ) out )
                                    } {
                                        ? ( __lt_wanted e ) { ( vec_push [String] out ( string_clone r ) ) } {}
                                    }
                                }
                                F _ → {}
                            }
                        } {}
                    }
                    F _ → {}
                }
                = k + k 1
            }
        }
        F _ → {}
    }
}

// The listing (`<sha256>  <path>\n` per file) and, from it, the hash.
@ cert_formal_listing s root → String {
    : ( Vec String ) files ( vec_new [String] )
    ( __lt_walk root `` files )
    ( nc_sort files )
    : String o ( string_new )
    : i n ( vec_len [String] files )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] files k ) {
            T f → {
                : String full ( nc_join root ( string_data f ) )
                ?? ( nc_sha256_file ( string_data full ) ) {
                    T h → ( string_push_str o ( string_data h ) )
                    F → ( string_push_str o `unreadable` )
                }
                ( string_push_str o `  ` )
                ( string_push_str o ( string_data f ) )
                ( string_push_char o 10 )
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ o
}

@ cert_formal_hash s root → String {
    : String l ( cert_formal_listing root )
    ^ ( nc_sha256_text ( string_data l ) )
}

// ── One check ────────────────────────────────────────────────────────

// Lean's worker threads. A check is one file whose parallel parts are few
// (the claims' theorems, Elab.lean's, Caps.lean's) and mostly the kernel's
// sequential work; a worker more than two finds nothing to do and only
// keeps an allocator heap of its own. Over the certify corpus two workers
// against Lean's default (one per core, four here) took 3.0 % less time and
// 0.34 % less peak memory (AGORA-1013).
: s LEAN_THREADS `--threads=2`

: LeanRun {
    b ran
    String log
    // `elab`: Elab.lean checked too, and its part of the output
    b elab_ran
    String elab_log
    // `caps`: Caps.lean (N.cap, AGORA-1013) checked too, and its part
    b caps_ran
    String caps_log
    // `drops`: Drops.lean (Phase D, AGORA-1017) checked too, and its part
    b drops_ran
    String drops_log
    // the signal that stopped Lean before it was done with the claims (0: none did)
    i signal
}

// A blank line, or a comment line (`--`).
@ __lt_quiet String l → b {
    ^ | == 0 ( string_len ( string_trim l ) ) ( string_starts_with l `--` )
}

// `text` without its import lines, which must be exactly `want`, in order,
// one after the other, with nothing but blank and comment lines before them
// and no other line of the text starting `import `; none otherwise.
@ __lt_unimport String text ( Vec String ) want → ?String {
    : ( Vec String ) ls ( nc_lines ( string_data text ) )
    : String o ( string_with_cap + ( string_len text ) 1 )
    : i n ( vec_len [String] ls )
    : i nw ( vec_len [String] want )
    : ~ i seen 0
    : ~ b before T
    : ~ i k 0
    ~ < k n {
        : String l ( string_clone ( vec_at [String] ls k ) )
        ? ( string_starts_with l `import ` ) {
            ? | ! before >= seen nw { ^ @ ?String { F } } {}
            ? ! ( string_eq l ( vec_at [String] want seen ) ) { ^ @ ?String { F } } {}
            = seen + seen 1
        } {
            ? > seen 0 { = before F } {
                ? ! ( __lt_quiet l ) { = before F } {}
            }
            ( string_push_str o ( string_data l ) )
            ( string_push_char o 10 )
        }
        = k + k 1
    }
    ? != seen nw { ^ @ ?String { F } } {}
    ^ @ ?String { T o }
}

// `text` without its import lines, which are `import Program` and one of the
// modules `mods` names (`|` between them; an empty name: none besides
// Program), that one first where `first`, else second. `mod`: which.
@ __lt_body String text b first String mods inout String mod → ?String {
    : ( Vec String ) ms ( string_split mods `|` )
    : ~ i k 0
    ~ < k ( vec_len [String] ms ) {
        : String m ( string_clone ( vec_at [String] ms k ) )
        : String l ( string_from `import ` )
        ( string_push_str l ( string_data m ) )
        : ( Vec String ) want ? == ( string_len m ) 0 ( __lt_v1 `import Program` )
        ? first ( __lt_v2 ( string_data l ) `import Program` ) ( __lt_v2 `import Program` ( string_data l ) )
        ?? ( __lt_unimport text want ) {
            T b → {
                = mod m
                ^ @ ?String { T b }
            }
            F → {}
        }
        = k + k 1
    }
    ^ @ ?String { F }
}

// `--root=<work>`: the work directory is the root of Lean's module names,
// so the combined file is the module `All` wherever the bundle is (Lean
// otherwise names it by its path from the current directory, and a
// private declaration's name carries that: `_private.<module>.0.…`).
@ __lt_root s work → String {
    : String o ( string_from `--root=` )
    ( string_push_str o work )
    ^ o
}

// `import <name>`, and with `meta`, `meta import <name>` too.
@ __lt_imp String o s name b meta_too → v {
    ( string_push_str o `import ` )
    ( string_push_str o name )
    ( string_push_char o 10 )
    ? meta_too {
        ( string_push_str o `meta import ` )
        ( string_push_str o name )
        ( string_push_char o 10 )
    } {}
}

@ __lt_v1 s a → ( Vec String ) {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from a ) )
    ^ v
}

@ __lt_v2 s a s b → ( Vec String ) {
    : ( Vec String ) v ( __lt_v1 a )
    ( vec_push [String] v ( string_from b ) )
    ^ v
}

// One Lean file that checks the bundle's three modules as Lean would check
// them one by one (`lake build`, the module way: Program.lean, then Claims.lean
// and Elab.lean against its olean):
//   import C.Cert                  (Program.lean's first line)
//   import K.Cert                  (Claims.lean's own import: the checker as the kernel
//                                   runs it, formal/K/; K.Cert3, with threads or globals)
//   import K.Elab                  (Elab.lean's own import)
//   section
//   open A2 C                      (Program.lean's second line)
//   <the rest of Program.lean>
//   end
//   <Claims.lean, its imports left out>
//   <Elab.lean, its imports left out>     (from line `estart` on)
// It means what the modules mean: Program.lean's grammar (shape.nu) allows
// no option, notation, instance, namespace or attribute, so its definitions
// read the same inline as imported; the `section` ends its `open` before
// the claims, as the end of its module does; Claims.lean and Elab.lean are
// the templates byte for byte (certify writes them, verify compares them
// before Lean runs). Only lines checked to be exactly the expected ones are
// left out; anything else is none (`why`). No `.olean` passes from one
// process to the next any more.
@ __lt_combined String prog String claims ? String elab ? String caps ? String drops inout String why inout i estart inout i cstart inout i dstart → ?String {
    : s head `import C.Cert\nopen A2 C\n`
    ? ! ( string_starts_with prog head ) {
        = why ( string_from `Program.lean does not start with its two lines 'import C.Cert' and 'open A2 C'` )
        ^ @ ?String { F }
    } {}
    : String pbody ( string_substr prog ( nurl_str_len head ) - ( string_len prog ) ( nurl_str_len head ) )
    // (each file's one import besides Program.lean's: what its template
    // names for the program's kind; a claims file for compiled code names
    // the checker's module, one for the kernel formal/K/'s, AGORA-1407)
    : ~ String cmod ( string_new )
    : String cbody ?? ( __lt_body claims T ( string_from `|K.Cert|K.Cert3|C.Cert3|C.Complete|C.Complete3|C.CertG` ) cmod ) {
        T c → c
        F → {
            = why ( string_from `Claims.lean's imports are not the template's` )
            ^ @ ?String { F }
        }
    }
    : ~ String emod ( string_new )
    : ~ String ebody ( string_new )
    ?? elab {
        T e → {
            ?? ( __lt_body e F ( string_from `K.Elab` ) emod ) {
                T x → { = ebody x }
                F → {
                    = why ( string_from `Elab.lean's imports are not the template's` )
                    ^ @ ?String { F }
                }
            }
        }
        F → {}
    }
    : ~ String kmod ( string_new )
    : ~ String kbody ( string_new )
    ?? caps {
        T c → {
            ?? ( __lt_body c F ( string_from `C.Caps|C.Caps3|C.CapsG` ) kmod ) {
                T x → { = kbody x }
                F → {
                    = why ( string_from `Caps.lean's imports are not the template's` )
                    ^ @ ?String { F }
                }
            }
        }
        F → {}
    }
    : ~ String dmod ( string_new )
    : ~ String dbody ( string_new )
    ?? drops {
        T d → {
            // (Drops.lean that states its functions' embeddings reads
            // Program.lean's term, AGORA-1127; one that does not, D.Rename's
            // alone)
            ?? ( __lt_unimport d ( __lt_v1 `import D.Rename` ) ) {
                T x → {
                    = dbody x
                    = dmod ( string_from `D.Rename` )
                }
                F → {
                    ?? ( __lt_body d F ( string_from `D.EmbCert` ) dmod ) {
                        T x → { = dbody x }
                        F → {
                            = why ( string_from `Drops.lean's imports are not the template's` )
                            ^ @ ?String { F }
                        }
                    }
                }
            }
        }
        F → {}
    }
    : b has_elab > ( string_len emod ) 0
    : b has_caps > ( string_len kmod ) 0
    : b has_drops > ( string_len dmod ) 0
    : String o ( string_with_cap + + + + + ( string_len prog ) ( string_len cbody ) ( string_len ebody ) ( string_len kbody ) ( string_len dbody ) 256 )
    // (a module, AGORA-1043: it loads only what formal/'s modules make
    // public, not their proofs or Lean's own private parts; the fast
    // profile's `native_decide` runs the checker's compiled code, which a
    // module reaches by a `meta import`)
    : b fast | | ( string_contains claims `native_decide` ) ?? caps { T c → ( string_contains c `native_decide` ) F → F } ?? drops { T d → ( string_contains d `native_decide` ) F → F }
    ( string_push_str o `module\n` )
    ( __lt_imp o `C.Cert` fast )
    // (formal/K/ is for the kernel; compiled code has nothing of it to run)
    ? > ( string_len cmod ) 0 { ( __lt_imp o ( string_data cmod ) & fast ! ( string_starts_with cmod `K.` ) ) } {}
    ? has_elab { ( __lt_imp o ( string_data emod ) F ) } {}
    ? has_caps { ( __lt_imp o ( string_data kmod ) fast ) } {}
    ? has_drops { ( __lt_imp o ( string_data dmod ) fast ) } {}
    // (The kernel reads the terms: no code is made of them where none runs, and
    // the linter has nothing to say of them. A quarter of what Lean needs to read
    // Program.lean, AGORA-2135.)
    ( string_push_str o ? fast `section\nopen A2 C\n` `section\nset_option linter.all false\nopen A2 C\n` )
    ( string_push_str o ( string_data ? fast pbody ( __lt_no_code pbody ) ) )
    ( string_push_str o `\nend\n\n` )
    ( string_push_str o ( string_data cbody ) )
    // (AGORA-1644) Claims that say nothing of functions left out are about a
    // term with none: the kernel finds no open stub in it, whatever way
    // Program.lean writes one. (`cert_open` reads the text the translator
    // writes.) In `A2`'s own words, so that an older formal/ checks it too.
    ? ! ( string_contains cbody `CompletesOpen` ) {
        ( string_push_str o `\nopen A2 in\ntheorem Cert.no_open_stub : (P.all fun fn => match fn.body with\n    | .seq .panic .panic => false\n    | _ => true) = true := by decide +kernel\n` )
    } {}
    ? has_elab {
        ( string_push_str o `\n` )
        // (the line the Elab.lean part starts at: the lines so far, plus one)
        : ( Slice u ) t ( slice_of_str ( string_data o ) )
        : i n ( slice_len [u] t )
        : ~ i nl 0
        : ~ i k 0
        ~ < k n { ? == ( slice_byte t k ) 10 { = nl + nl 1 } {} = k + k 1 }
        = estart + nl 1
        ( string_push_str o ( string_data ebody ) )
    } {}
    ? has_caps {
        ( string_push_str o `\n` )
        // (the line the Caps.lean part starts at)
        : ( Slice u ) t ( slice_of_str ( string_data o ) )
        : i n ( slice_len [u] t )
        : ~ i nl 0
        : ~ i k 0
        ~ < k n { ? == ( slice_byte t k ) 10 { = nl + nl 1 } {} = k + k 1 }
        = cstart + nl 1
        ( string_push_str o ( string_data kbody ) )
    } {}
    ? has_drops {
        ( string_push_str o `\n` )
        // (the line the Drops.lean part starts at)
        : ( Slice u ) t ( slice_of_str ( string_data o ) )
        : i n ( slice_len [u] t )
        : ~ i nl 0
        : ~ i k 0
        ~ < k n { ? == ( slice_byte t k ) 10 { = nl + nl 1 } {} = k + k 1 }
        = dstart + nl 1
        ( string_push_str o ( string_data dbody ) )
    } {}
    ^ @ ?String { T o }
}

// The body of Program.lean, `\ndef fn3 : Fn :=` and the program's list
// `noncomputable`: the same terms, line by line.
@ __lt_no_code String body → String {
    ^ ( string_replace ( string_replace body `\ndef fn` `\nnoncomputable def fn` ) `\ndef P : ` `\nnoncomputable def P : ` )
}

// One of Lean's messages (`lean --json`: one object a line) as the text
// the readers below take: an error or a warning as `<file>:<line>:<col>:
// <severity>: <text>`, the rest (`#print axioms`) as its text. A message
// that is no error is one line of the log, whole (`__lt_one_line`): Lean
// breaks a list of axioms too long for 120 columns after every comma, and
// a reader that took the message by its first line read the list as its
// first axiom (AGORA-1070). An error keeps its lines, for the person who
// reads it; a log that holds one proves no claim.
@ cert_lean_msg_text s file i line i col s sev s data → String {
    : String o ( string_new )
    : b err ( nc_is_s sev `error` )
    ? | err ( nc_is_s sev `warning` ) {
        ( string_push_str o file )
        ( string_push_str o `:` )
        ( string_push_int o line )
        ( string_push_str o `:` )
        ( string_push_int o col )
        ( string_push_str o `: ` )
        ( string_push_str o sev )
        ( string_push_str o `: ` )
    } {}
    ? err { ( string_push_str o data ) } { ( string_push_str o ( string_data ( __lt_one_line data ) ) ) }
    ( string_push_char o 10 )
    ^ o
}

// `data` on one line: each line break, with the blanks around it, is one
// space.
@ __lt_one_line s data → String {
    : String d ( string_from data )
    : ( Slice u ) t ( slice_of_str data )
    : i n ( slice_len [u] t )
    : String o ( string_new )
    : ~ i k 0
    : ~ i from 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? | == c 10 == c 13 {
            // (the blanks before the break go too)
            : ~ i e k
            ~ & > e from == ( slice_byte t - e 1 ) 32 { = e - e 1 }
            ( string_push_str o ( string_data ( string_substr d from - e from ) ) )
            ~ & < k n | | == ( slice_byte t k ) 10 == ( slice_byte t k ) 13 == ( slice_byte t k ) 32 { = k + k 1 }
            ? < k n { ( string_push_char o 32 ) } {}
            = from k
        } { = k + k 1 }
    }
    ( string_push_str o ( string_data ( string_substr d from - n from ) ) )
    ^ o
}

@ nc_is_s s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

// Lean's environment, for a run on formal/'s build: `LEAN_PATH` its library
// (`lake env lean` set the same and cost ≈ 45 ms a run before Lean
// started, AGORA-1029 step 9; `lean` adds its own library itself), set in
// nurl-cert's own environment, which Lean inherits, so no `env` program
// stands between (there is none on a Windows PATH, AGORA-1031); and
// `ELAN_TOOLCHAIN` formal/'s toolchain (formal/lean-toolchain), which elan's
// `lean` runs, as it did when Lean ran inside formal/. No step changes the
// working directory, so a compile certify runs meanwhile on another thread
// starts where it was started (AGORA-1013). An `ELAN_TOOLCHAIN` the caller
// set stands, as it did inside formal/ (so does one this function set
// earlier). F when `LEAN_PATH` cannot be set.
@ cert_lean_env s formal → b {
    : String lp ( string_from formal )
    ( string_push_str lp `/.lake/build/lib/lean` )
    : b set ( __lt_setenv `LEAN_PATH` ( string_data lp ) )
    // (set once: certify sets it before its compile thread starts, and a
    // value already in place is not set again, so no thread starts a
    // process while the environment changes)
    : b had ?? ( env_get `ELAN_TOOLCHAIN` ) { T _ → T F → F }
    ? ! had {
        ?? ( nc_read ( string_data ( nc_join formal `lean-toolchain` ) ) ) {
            T tc → {
                : String tcs ( string_trim tc )
                ? > ( string_len tcs ) 0 { : b _t ( __lt_setenv `ELAN_TOOLCHAIN` ( string_data tcs ) ) } {}
            }
            F → {}
        }
    } {}
    ^ set
}

// nurlc's environment: $NURL_STDLIB is the standard library's root
// (--stdlib), where a compile from the program's root finds the library
// when the root holds no `stdlib/` of its own (AGORA-1032). Set before
// any nurlc runs, and before a thread starts one.
@ cert_nurlc_env s stdlib → b {
    ^ ( __lt_setenv `NURL_STDLIB` stdlib )
}

// Set `name` to `v` unless it holds `v` already.
@ __lt_setenv s name s v → b {
    : b same ?? ( env_get name ) { T x → ( nc_is_s ( string_data x ) v ) F → F }
    ? same { ^ T } {}
    ^ ?? ( env_set name v ) { T _ → T F _ → F }
}

// `lake` for a run of `lean`: $LAKE, else the `lake` beside `lean` (elan's
// proxies and a toolchain's bin/ hold both), else the one on PATH.
@ __lt_lake s lean → String {
    ?? ( env_get `LAKE` ) {
        T v → { ? > ( string_len v ) 0 { ^ v } {} }
        F → {}
    }
    : String base ( path_basename lean )
    ? ! ( nc_is_s ( string_data base ) lean ) {
        : String dir ( path_dirname lean )
        : String exe ? ( string_ends_with base `.exe` ) ( string_from `lake.exe` ) ( string_from `lake` )
        : String beside ( nc_join ( string_data dir ) ( string_data exe ) )
        : b there ?? ( fs_stat ( string_data beside ) ) { T st → ! ( stat_is_dir st ) F _ → F }
        ? there { ^ beside } {}
    } {}
    ^ ( string_from `lake` )
}

// The modules `text`'s import header names (`import C.Cert`,
// `meta import C.Elab`), in order.
@ __lt_imports s text → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i hdr ( __lt_header_lines text )
    : ( Vec String ) ls ( nc_lines text )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ & < k n < k hdr {
        : String l ( string_trim ( string_clone ( vec_at [String] ls k ) ) )
        ? ( string_starts_with l `meta import ` ) { ( vec_push [String] out ( string_trim ( string_substr l 12 - ( string_len l ) 12 ) ) ) } {
            ? ( string_starts_with l `import ` ) { ( vec_push [String] out ( string_trim ( string_substr l 7 - ( string_len l ) 7 ) ) ) } {}
        }
        = k + k 1
    }
    ^ out
}

// `lake` with `a`, one build of formal/ at a time (AGORA-1127). Lake does
// not build one workspace from two processes at once: two certify runs that
// found the same module stale (one no earlier build had made, as a CI cache
// that predates the module) both made it, and one's build failed on the
// other's files half-written, so that run checked its Drops.lean's imports
// as not its sources' and dropped Drops.lean. A run now waits for the hold
// on `formal/.lake/nurl-cert-build.lock` (pfile_try_hold, asked every
// 20 ms) and keeps it through its `lake build`, so the later one finds the
// module made and its build does nothing. A lock file this run may only
// read is held as it is.
//
// The hold lasts as long as lake, not as this run: lake holds it too
// (pfile_keep_in_children), so a run killed while lake builds leaves it
// with lake, and the next run starts no lake while that one lives. The
// hold is the open file's (POSIX: flock(2); Windows: an open sharing
// nothing, whose handle lake inherits), let go when its last holder ends,
// killed or not; the file stays. On Windows lake also runs tied to this
// run (nc_run_tied: a job object killed when this run ends), so a killed
// run's build stops rather than goes on alone.
//
// A run that cannot have the hold (the lock file cannot be made or
// opened, it cannot be held, or a child could not keep it) builds
// nothing: lake runs with `--no-build`, which makes no module and fails
// where one is stale. A build that is the tree's is checked as before;
// one that is not fails closed, saying why the lock could not be had.
// Lake's own access to `.lake/build/` is not asked: a workspace whose
// `.lake/` takes no new file may still let lake write its build, and two
// runs there would build it at once.
@ __lt_lake_locked s lake ( Vec String ) a s formal → Run {
    : String dir ( nc_join formal `.lake` )
    : b _made ( nc_mkdirs ( string_data dir ) )
    : String lp ( nc_join ( string_data dir ) `nurl-cert-build.lock` )
    : ~ b asked T
    ~ asked {
        ?? ( pfile_try_hold ( string_data lp ) ) {
            F e → { ^ ( __lt_lake_unlocked lake a ( io_err_msg e ) ) }
            T o → {
                ?? o {
                    F → { ( sleep_ms 20 ) }
                    T lk → {
                        ?? ( pfile_keep_in_children lk ) {
                            T kept → {
                                ? ! kept { ^ ( __lt_lake_unlocked lake a `a child process cannot hold it here` ) } {}
                            }
                            F e → { ^ ( __lt_lake_unlocked lake a ( io_err_msg e ) ) }
                        }
                        // (lk, and with it the hold, lives to the end of this arm)
                        = asked F
                        ^ ( nc_run_tied lake a )
                    }
                }
            }
        }
    }
    ^ ( __lt_lake_unlocked lake a `` )
}

// Lake with `a` and `--no-build`, for a run that could not have the lock
// (`why`): it builds nothing, and where a module is stale the run did not
// start, for want of the lock.
@ __lt_lake_unlocked s lake ( Vec String ) a s why → Run {
    : ( Vec String ) b ( vec_new [String] )
    : i n ( vec_len [String] a )
    : ~ i k 0
    ~ < k n { ( vec_push [String] b ( string_clone ( vec_at [String] a k ) ) ) = k + k 1 }
    ( vec_push [String] b ( string_from `--no-build` ) )
    : Run r ( nc_run_tied lake b )
    ? & . r started == . r code 0 { ^ r } {}
    : String m ( string_from `cannot lock formal/.lake/nurl-cert-build.lock, which keeps two builds of formal/ apart (` )
    ( string_push_str m why )
    ( string_push_str m `), and without it nothing is built: ` )
    ? . r started {
        ( string_push_str m `lake build --no-build exited ` )
        ( string_push_int m . r code )
        ( string_push_str m ` (a module is stale)` )
    } { ( string_push_str m ( string_data ( string_trim . r err ) ) ) }
    ^ @ Run { F -1 ( string_new ) m }
}

// formal/'s build of the modules `text` imports, made from the tree that
// was hashed, before Lean reads them from `LEAN_PATH` (AGORA-1069): `lake
// build` of exactly those modules in formal/ (`-d`, no change of working
// directory), with formal/'s toolchain (`cert_lean_env` first). On a build
// that is the tree's it does nothing (≈ 0.2 s); after a source changed it
// makes the modules again. Before, `.lake/` was not looked at: after a
// `git pull` that changed a definition and no rebuild, the claims were
// checked against the old definitions while the bundle named the new
// tree's hash. Fail closed: none when the build is the tree's, else why
// not, with formal/'s own path written `formal` (a bundle names no
// machine's paths).
@ cert_formal_build s lean s formal s text → ?String {
    : ( Vec String ) mods ( __lt_imports text )
    ^ ( __lt_build_mods lean formal mods )
}

// Every module a bundle's check imports (`__lt_combined`'s header: the
// templates' imports, each one's own).
@ __lt_all_mods → ( Vec String ) {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `C.Cert` ) )
    ( vec_push [String] v ( string_from `C.Cert3` ) )
    ( vec_push [String] v ( string_from `C.Complete` ) )
    ( vec_push [String] v ( string_from `C.Complete3` ) )
    ( vec_push [String] v ( string_from `K.Cert` ) )
    ( vec_push [String] v ( string_from `K.Cert3` ) )
    ( vec_push [String] v ( string_from `K.Elab` ) )
    ( vec_push [String] v ( string_from `C.Caps` ) )
    ( vec_push [String] v ( string_from `C.Caps3` ) )
    ( vec_push [String] v ( string_from `C.CertG` ) )
    ( vec_push [String] v ( string_from `C.CapsG` ) )
    ( vec_push [String] v ( string_from `D.Rename` ) )
    ( vec_push [String] v ( string_from `D.EmbCert` ) )
    ^ v
}

// formal/'s build of every module a bundle's check may import
// (`__lt_all_mods`), as `cert_formal_build` makes it of the ones a check
// does import: certify asks it on a thread while it translates, so that
// the check's own wait on lake is none (`cert_lean_check4`'s `prebuilt`).
// True when lake made them all, or found them made.
@ cert_formal_build_all s lean s formal → b {
    ^ ?? ( __lt_build_mods lean formal ( __lt_all_mods ) ) { T _ → F F → T }
}

// Is each module `text` imports one of `__lt_all_mods`?
@ __lt_all_known s text → b {
    : ( Vec String ) mods ( __lt_imports text )
    : ( Vec String ) all ( __lt_all_mods )
    : i n ( vec_len [String] mods )
    : ~ i k 0
    ~ < k n {
        : ~ b found F
        : ~ i j 0
        ~ < j ( vec_len [String] all ) {
            ? ( string_eq ( vec_at [String] mods k ) ( vec_at [String] all j ) ) { = found T } {}
            = j + j 1
        }
        ? ! found { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __lt_build_mods s lean s formal ( Vec String ) mods → ?String {
    ? == 0 ( vec_len [String] mods ) { ^ @ ?String { F } } {}
    : String lake ( __lt_lake lean )
    : ( Vec String ) a ( vec_new [String] )
    ( vec_push [String] a ( string_from `-d` ) )
    ( vec_push [String] a ( string_from formal ) )
    ( vec_push [String] a ( string_from `build` ) )
    : i n ( vec_len [String] mods )
    : ~ i k 0
    ~ < k n { ( vec_push [String] a ( string_clone ( vec_at [String] mods k ) ) ) = k + k 1 }
    : Run r ( __lt_lake_locked ( string_data lake ) a formal )
    ? & . r started == . r code 0 { ^ @ ?String { F } } {}
    : String why ( string_from `formal/'s build of ` )
    = k 0
    ~ < k n {
        ? > k 0 { ( string_push_str why ` ` ) } {}
        ( string_push_str why ( string_data ( vec_at [String] mods k ) ) )
        = k + k 1
    }
    ? ! . r started {
        ( string_push_str why ` could not be checked against its sources: ` )
        ( string_push_str why ( string_data ( string_trim . r err ) ) )
        ? ( string_contains . r err `ProcessNotFound` ) {
            ( string_push_str why `. nurl-cert needs Lean 4 (lean and lake), and neither $LEAN, $LAKE nor PATH leads to one: install elan, https://github.com/leanprover/elan, which gets the version the proof names by itself` )
        } {}
        ^ @ ?String { T why }
    } {}
    ( string_push_str why ` is not its sources' and lake could not make it` )
    // (the first of lake's error lines, formal/'s path as `formal`)
    : String all ( string_from ( string_data . r out ) )
    ( string_push_str all ( string_data . r err ) )
    : ( Vec String ) ls ( nc_lines ( string_data ( string_replace all formal `formal` ) ) )
    : i m ( vec_len [String] ls )
    = k 0
    : ~ b said F
    ~ & < k m ! said {
        : String l ( string_trim ( string_clone ( vec_at [String] ls k ) ) )
        ? ( string_contains l `error` ) {
            ( string_push_str why `: ` )
            ( string_push_str why ( string_data l ) )
            = said T
        } {}
        = k + k 1
    }
    ^ @ ?String { T why }
}

// `path` as the bundle names it: below `bundle`, relative to it
// (`.build/All.lean`), else its file name — a message of the bundle names
// no machine's path (AGORA-1069).
@ __lt_rel s bundle s path → String {
    : String pre ( string_from bundle )
    ( string_push_str pre `/` )
    : String ps ( string_from path )
    ? ( string_starts_with ps ( string_data pre ) ) { ^ ( string_substr ps ( string_len pre ) - ( string_len ps ) ( string_len pre ) ) } {}
    ^ ( path_basename path )
}

// The lines of `text`'s import header: its first lines, as long as they
// start `import ` or `meta import ` (after its `module` line).
@ __lt_header_lines s text → i {
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    : ~ i lines 0
    : ~ i k 0
    ~ < k n {
        ? ! | | ( __lt_at t k `import ` ) ( __lt_at t k `meta import ` ) & == lines 0 ( __lt_at t k `module\n` ) { ^ lines } {}
        = lines + lines 1
        ~ & < k n != ( slice_byte t k ) 10 { = k + k 1 }
        = k + k 1
    }
    ^ lines
}

@ __lt_at ( Slice u ) t i k s p → b {
    : ( Slice u ) q ( slice_of_str p )
    : i m ( slice_len [u] q )
    ? > + k m ( slice_len [u] t ) { ^ F } {}
    : ~ i j 0
    ~ < j m {
        ? != ( slice_byte t + k j ) ( slice_byte q j ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

// Check `bundle/Program.lean` and `bundle/Claims.lean` (and with `elab`,
// `bundle/Elab.lean`) in one Lean process: the file `__lt_combined` makes,
// in `work`, run by `lean --json` with formal/'s toolchain and its build on
// `LEAN_PATH` (`<formal>/.lake/build/lib/lean`, set in the environment, so
// that `import C.Cert` is formal/'s). Each message is the claims' (`log`) or Elab.lean's
// (`elab_log`) by its own position, not by where it comes in the output: a
// message of the file from the Elab.lean part's first line on is Elab.lean's,
// any other the claims'. Fail closed: output that cannot be placed (a line
// that is not one of Lean's messages, a message of another file or without
// a line, anything on stderr) is the claims', as an error. The claims' run
// finished when Lean exited 0, or exited 1 for errors of the Elab.lean part
// alone (they only mean that Cert.elab is not proved); Elab.lean's counts
// only on an exit 0.
@ cert_lean_check s lean s formal s bundle s work b elab → LeanRun {
    ^ ( cert_lean_check3 lean formal bundle work elab F F )
}

// ... and with Caps.lean too (`caps`, N.cap).
@ cert_lean_check2 s lean s formal s bundle s work b elab b caps → LeanRun {
    ^ ( cert_lean_check3 lean formal bundle work elab caps F )
}

// ... and with Drops.lean too (`drops`, Phase D, AGORA-1017): its messages,
// from line `dstart` on, are its own part (`drops_log`).
@ cert_lean_check3 s lean s formal s bundle s work b elab b caps b drops → LeanRun {
    ^ ( cert_lean_check4 lean formal bundle work elab caps drops F )
}

// ... where `prebuilt` says formal/'s build of every module a check may
// import was made from the tree in this run (`cert_formal_build_all`): a
// header of those modules alone is then not asked of lake again.
@ cert_lean_check4 s lean s formal s bundle s work b elab b caps b drops b prebuilt → LeanRun {
    : ~ String log ( string_new )
    : String prog ( nc_join bundle `Program.lean` )
    : String claims ( nc_join bundle `Claims.lean` )
    : String all ( nc_join work `All.lean` )
    // (the name the log gives it: `.build/All.lean`, not the machine's path)
    : String allname ( __lt_rel bundle ( string_data all ) )
    : String ptext ?? ( nc_read ( string_data prog ) ) { T x → x F → ( string_new ) }
    : String ctext ?? ( nc_read ( string_data claims ) ) { T x → x F → ( string_new ) }
    : ~ ? String etext @ ?String { F }
    ? elab {
        ?? ( nc_read ( string_data ( nc_join bundle `Elab.lean` ) ) ) {
            T x → { = etext @ ?String { T x } }
            F → {}
        }
    } {}
    : ~ ? String ktext @ ?String { F }
    ? caps {
        ?? ( nc_read ( string_data ( nc_join bundle `Caps.lean` ) ) ) {
            T x → { = ktext @ ?String { T x } }
            F → {}
        }
    } {}
    : ~ ? String dtext @ ?String { F }
    ? drops {
        ?? ( nc_read ( string_data ( nc_join bundle `Drops.lean` ) ) ) {
            T x → { = dtext @ ?String { T x } }
            F → {}
        }
    } {}
    : ~ String why ( string_new )
    : ~ String text ( string_new )
    : ~ i estart 0
    : ~ i cstart 0
    : ~ i dstart 0
    ?? ( __lt_combined ptext ctext etext ktext dtext why estart cstart dstart ) {
        T t → { = text t }
        F → {
            ( string_push_str log ( string_data why ) )
            ^ @ LeanRun { F log F ( string_new ) F ( string_new ) F ( string_new ) 0 }
        }
    }
    ? ! ( nc_write ( string_data all ) ( string_data text ) ) {
        ( string_push_str log `cannot write the combined Lean file ` )
        ( string_push_str log ( string_data allname ) )
        ^ @ LeanRun { F log F ( string_new ) F ( string_new ) F ( string_new ) 0 }
    } {}
    : ( Vec String ) a1 ( vec_new [String] )
    // (Lean's environment: `cert_lean_env`)
    ? ! ( cert_lean_env formal ) {
        ( string_push_str log `cannot set LEAN_PATH for Lean` )
        ^ @ LeanRun { F log F ( string_new ) F ( string_new ) F ( string_new ) 0 }
    } {}
    ( vec_push [String] a1 ( string_from LEAN_THREADS ) )
    ( vec_push [String] a1 ( string_from `--json` ) )
    ( vec_push [String] a1 ( __lt_root work ) )
    ( vec_push [String] a1 ( string_clone all ) )
    // formal/'s build of the imports is the tree's (`cert_formal_build`), or
    // Lean does not run: the header is not loaded, as when Lean cannot load
    // it, and the parts are checked again with fewer imports below.
    : ?String berr ? & prebuilt ( __lt_all_known ( string_data text ) ) @ ?String { F } ( cert_formal_build lean formal ( string_data text ) )
    : Run r ?? berr { T _ → @ Run { T 1 ( string_new ) ( string_new ) } F → ( nc_run lean a1 ) }
    : b has_elab ?? etext { T _ → T F → F }
    : b has_caps ?? ktext { T _ → T F → F }
    : b has_drops ?? dtext { T _ → T F → F }
    : ~ String elog ( string_new )
    : ~ String klog ( string_new )
    : ~ String dlog ( string_new )
    : ( Vec String ) ls ( nc_lines ( string_data . r out ) )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    // an error Lean itself placed in the claims' part
    : ~ b cerr F
    // an error in the import header
    : ~ b herr F
    : i hdr ( __lt_header_lines ( string_data text ) )
    ?? berr {
        T why → {
            ( string_push_str log ( string_data allname ) )
            ( string_push_str log `:1:0: error: ` )
            ( string_push_str log ( string_data why ) )
            ( string_push_char log 10 )
            = herr T
        }
        F → {}
    }
    ~ < k n {
        : String l ( string_clone ( vec_at [String] ls k ) )
        ? > ( string_len ( string_trim l ) ) 0 {
            : ~ b placed F
            ?? ( json_parse ( string_data l ) ) {
                T j → {
                    : String file ?? ( json_get j `fileName` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                    : String sev ?? ( json_get j `severity` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                    : String data ?? ( json_get j `data` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                    : ?i line ?? ( json_get j `pos.line` ) { T v → ( json_num_as_i v ) F → @ ?i { F 0 } }
                    : i col ?? ( json_get j `pos.column` ) { T v → ( json_as_int v ) F → 0 }
                    ?? line {
                        T ln → {
                            ? & ( string_eq file all ) | ( nc_is_s ( string_data sev ) `error` ) | ( nc_is_s ( string_data sev ) `warning` ) ( nc_is_s ( string_data sev ) `information` ) {
                                : String mt ( cert_lean_msg_text ( string_data allname ) ln col ( string_data sev ) ( string_data data ) )
                                ? & has_drops >= ln dstart {
                                    ( string_push_str dlog ( string_data mt ) )
                                } {
                                    ? & has_caps >= ln cstart {
                                        ( string_push_str klog ( string_data mt ) )
                                    } {
                                        ? & has_elab >= ln estart {
                                            ( string_push_str elog ( string_data mt ) )
                                        } {
                                            ( string_push_str log ( string_data mt ) )
                                            ? ( nc_is_s ( string_data sev ) `error` ) {
                                                ? <= ln hdr { = herr T } { = cerr T }
                                            } {}
                                        }
                                    }
                                }
                                = placed T
                            } {}
                        }
                        F → {}
                    }
                }
                F _ → {}
            }
            ? ! placed {
                // (fail closed: the claims', as an error)
                ( string_push_str log ( string_data allname ) )
                ( string_push_str log `:0:0: error: Lean output nurl-cert cannot place: ` )
                ( string_push_str log ( string_data l ) )
                ( string_push_char log 10 )
            } {}
        } {}
        = k + k 1
    }
    ? > ( string_len ( string_trim . r err ) ) 0 {
        ( string_push_str log ( string_data allname ) )
        ( string_push_str log `:0:0: error: Lean wrote to stderr: ` )
        ( string_push_str log ( string_data . r err ) )
        ( string_push_char log 10 )
    } {}
    : b ok0 & . r started == . r code 0
    : b any_opt | | has_elab has_caps has_drops
    : b opt_err | | ( cert_lean_has_error elog ) ( cert_lean_has_error klog ) ( cert_lean_has_error dlog )
    : b elab_failed & & & & any_opt . r started == . r code 1 opt_err ! ( cert_lean_has_error log )
    // An import header Lean cannot load with Drops.lean's D.Rename: check the
    // rest again without it before giving up Elab and Caps as well (the
    // nested run falls back to the claims alone if that fails too).
    ? & & & herr has_drops ! cerr ! ok0 {
        : LeanRun again ( cert_lean_check3 lean formal bundle work has_elab has_caps F )
        : String dnote ( string_from `Lean could not load the imports with the optional parts' (` )
        ( string_push_str dnote ( string_data ( string_trim log ) ) )
        ( string_push_str dnote `); the rest was checked again without Drops.lean` )
        ^ @ LeanRun { . again ran . again log . again elab_ran . again elab_log . again caps_ran . again caps_log F dnote . again signal }
    } {}
    ? & & any_opt ! | ok0 elab_failed ! cerr {
        : LeanRun again ( cert_lean_check3 lean formal bundle work F F F )
        : String note ( string_new )
        ? herr {
            ( string_push_str note `Lean could not load the imports with the optional parts' (` )
            ( string_push_str note ( string_data ( string_trim log ) ) )
            ( string_push_str note `); the claims were checked again alone` )
        } {
            ( string_push_str note `the Lean run ended abnormally (exit ` )
            ( string_push_int note . r code )
            ( string_push_str note `) before the optional parts were checked; the claims were checked again alone` )
        }
        : String knote ( string_clone note )
        : String dnote ( string_clone note )
        ^ @ LeanRun { . again ran . again log F note F knote F dnote . again signal }
    } {}
    // (128 and a signal's number: what process_run says of a child that one stopped)
    : i signal ? & . r started > . r code 128 - . r code 128 0
    ? != 0 signal {
        ( string_push_str log ( string_data allname ) )
        ( string_push_str log `:0:0: error: signal ` )
        ( string_push_int log signal )
        ( string_push_str log ` stopped Lean before it was done\n` )
    } {}
    : b ran_ok | ok0 elab_failed
    : b eran & & ran_ok has_elab ! ( cert_lean_has_error elog )
    : b kran & & ran_ok has_caps ! ( cert_lean_has_error klog )
    : b dran & & ran_ok has_drops ! ( cert_lean_has_error dlog )
    ^ @ LeanRun { ran_ok log eran elog kran klog dran dlog signal }
}

// Drops.lean (Phase D, AGORA-1017) proved under profile `prof`: its part
// ran with no error, and `Cert.drops_safe` rests on the profile's axioms.
@ cert_drops_proved LeanRun lr s prof → b {
    ? | ! . lr drops_ran ( cert_lean_has_error . lr drops_log ) { ^ F } {}
    : s want ? != 0 ( nurl_str_eq prof `kernel` ) `proved` `validated`
    // (AGORA-1127) the embeddings, where Drops.lean states them, on the same axioms
    : b emb_ok ?? ( cert_lean_axioms . lr drops_log `Cert.drops_embedded` ) {
        T ax → != 0 ( nurl_str_eq ( cert_status_of prof ( cert_axiom_list ax ) ) want )
        F → T
    }
    ? ! emb_ok { ^ F } {}
    ^ ?? ( cert_lean_axioms . lr drops_log `Cert.drops_safe` ) {
        T ax → != 0 ( nurl_str_eq ( cert_status_of prof ( cert_axiom_list ax ) ) want )
        F → F
    }
}

// Lean proved `Cert.elab` on the standard axioms alone: the run exited 0,
// reported no error, and `#print axioms` lists no other axiom.
// Caps.lean (N.cap) proved: its part ran with no error, and Lean lists
// `Cert.n_cap`'s axioms (which the status is read off).
@ cert_caps_proved LeanRun lr → b {
    ? | ! . lr caps_ran ( cert_lean_has_error . lr caps_log ) { ^ F } {}
    ^ ?? ( cert_lean_axioms . lr caps_log `Cert.n_cap` ) { T _ → T F → F }
}

@ cert_elab_proved LeanRun lr → b {
    ? | ! . lr elab_ran ( cert_lean_has_error . lr elab_log ) { ^ F } {}
    ^ ?? ( cert_lean_axioms . lr elab_log `Cert.elab` ) {
        T ax → ( cert_axioms_std ( cert_axiom_list ax ) )
        F → F
    }
}

// ── Reading the run ──────────────────────────────────────────────────

@ cert_lean_has_error String log → b { ^ ( string_contains log `: error` ) }

// What `cert_lean_refutes` found.
: Refutation {
    b proved  // the kernel proves that the checker refuses the program
    i from  // …for the `count` functions from this one on; for the whole of it, if `count` is 0
    i count
    i signal  // the signal that stopped Lean before it could (0: none did)
}

// Does the kernel prove that the checker refuses the program in `bundle`
// (`C.certOK2B P entry 1 = false`, or A3's `C.certOK3B P spawns entry 1`)?
// Lean explains a failed `decide +kernel` by reducing the proposition again
// in the elaborator, and certify reads that explanation ("… is false"). On
// a term too deep for the elaborator the explanation fails too, and only
// the kernel's own mismatch is left, which would also be what a reduction
// that got stuck leaves (AGORA-1034). So a refusal is not read off that
// message: it is proved, in a run of its own, or the verdict stays an
// error. Program.lean has passed the grammar check (shape.nu) before.
//
// The verdict of a large program is several theorems (parts.nu), and `log` names
// the one that Lean did not prove. Its functions alone are then what the kernel is asked
// about (formal/C/Refuse.lean), or the one of them that is `refused`: over the
// whole program it would keep the work of each function up to that one, 9 GB
// for packages/RISC-V-emulator, whose other checks take 4 (AGORA-2106).
@ cert_lean_refutes s lean s formal s bundle s work b threads b cond b globs String log RefusedFns refused → Refutation {
    : ~ Refutation no @ Refutation { F 0 0 0 }
    : String ptext ?? ( nc_read ( string_data ( nc_join bundle `Program.lean` ) ) ) { T x → x F → { ^ no } }
    : String all ?? ( nc_read ( string_data ( nc_join work `All.lean` ) ) ) { T x → x F → ( string_new ) }
    : ( Vec Refutation ) parts ( __lt_refused_parts log all )
    // (one function, where Lean's compiled code found which)
    : Refutation part ? > ( vec_len [i] . refused at ) 0 @ Refutation { F ( vec_at [i] . refused at 0 ) 1 0 }
    ? > ( vec_len [Refutation] parts ) 0 ( vec_at [Refutation] parts 0 ) no
    : ~ String o ( string_new )
    : ?String flipped ? > . part count 0 @ ?String { F } ( __lt_verdict_false all )
    ?? flipped {
        T t → { = o t }
        F → {
            ( string_push_str o `module\n` )
            ( string_push_str o ? | threads globs `import K.Cert3\n` `import K.Cert\n` )
            ? > . part count 0 { ( string_push_str o `import C.Refuse\n` ) } {}
            ( string_push_str o ( string_data ( __lt_no_code ptext ) ) )
            // (the checker, its form for the kernel, and what it is asked)
            : s name ? globs ? cond `certOKGBA` `certOKGB` ? threads ? cond `certOK3BA` `certOK3B` ? cond `certOK2BA` `certOK2B`
            ( string_push_str o `\ntheorem refuted : C.` ) ( string_push_str o name )
            ( string_push_str o ` P` ) ( string_push_str o ? | threads globs ` spawns` `` ) ( string_push_str o ? cond ` assumed` `` )
            ( string_push_str o ? globs ` (C.decls globals)` `` )
            ( string_push_str o ` entry 1 = false := ` )
            ? > . part count 0 {
                ( string_push_str o `C.` ) ( string_push_str o name )
                ( string_push_str o `_refused (a := ` ) ( string_push_int o . part from )
                ( string_push_str o `) (k := ` ) ( string_push_int o . part count )
                ( string_push_str o ? cond `) (K.fnsBA_of (by decide +kernel)) (by decide +kernel)\n` `) (K.fnsB_of (by decide +kernel)) (by decide +kernel)\n` )
            } { ( string_push_str o `K.` ) ( string_push_str o name ) ( string_push_str o `_of (by decide +kernel)\n` ) }
        }
    }
    : String file ( nc_join work `Refute.lean` )
    ? ! ( nc_write ( string_data file ) ( string_data o ) ) { ^ no } {}
    : b set ( cert_lean_env formal )
    // (formal/'s build of its imports is the tree's, or nothing is proved:
    // `cert_formal_build`)
    ? ! set { ^ no } {}
    ?? ( cert_formal_build lean formal ( string_data o ) ) { T _ → { ^ no } F → {} }
    : ( Vec String ) a ( vec_new [String] )
    ( vec_push [String] a ( string_from LEAN_THREADS ) )
    ( vec_push [String] a ( string_from `--json` ) )
    ( vec_push [String] a ( __lt_root work ) )
    ( vec_push [String] a ( string_clone file ) )
    : Run r ? set ( nc_run lean a ) @ Run { F -1 ( string_new ) ( string_new ) }
    // proved: Lean exited 0, wrote no error and nothing on stderr
    = . no proved & & & . r started == . r code 0 ! ( string_contains . r out `\"severity\":\"error\"` ) == 0 ( string_len . r err )
    ? . no proved { = . no from . part from = . no count . part count } {}
    ? & . r started > . r code 128 { = . no signal - . r code 128 } {}
    ^ no
}

// The number that `t` has at byte `p`, -1 for none.
@ __lt_num ( Slice u ) t i p → i {
    : ~ i n -1
    : ~ i q p
    ~ & >= ( slice_byte t q ) 48 <= ( slice_byte t q ) 57 {
        = n + * 10 ? < n 0 0 n - ( slice_byte t q ) 48
        = q + q 1
    }
    ^ n
}

// The parts of the verdict (`theorem fns3 : … 105 := fns2.step 13 …`) that `log`
// has an error of, each by its functions, in order: by the errors' lines in `all`,
// the file Lean was given.
@ __lt_refused_parts String log String all → ( Vec Refutation ) {
    : ( Vec Refutation ) parts ( vec_new [Refutation] )
    : ( Vec String ) es ( nc_lines ( string_data log ) )
    : ( Vec String ) ls ( nc_lines ( string_data all ) )
    : ~ i done 0
    : ~ i k 0
    ~ < k ( vec_len [String] es ) {
        : ( Slice u ) e ( string_bytes ( vec_at [String] es k ) )
        : i at ( __lt_find e `All.lean:` 0 )
        : i ln ? | < at 0 < ( __lt_find e `: error: ` 0 ) 0 -1 ( __lt_num e + at 9 )
        ? & > ln 0 <= ln ( vec_len [String] ls ) {
            : ( Slice u ) l ( string_bytes ( vec_at [String] ls - ln 1 ) )
            : i def ( __lt_find l ` := ` 0 )
            : i step ( __lt_find l `.step ` 0 )
            ? & & == 0 ( __lt_find l `theorem fns` 0 ) > def 0 > step def {
                // (what stands before ` := ` is where the part ends)
                : ~ i d def
                ~ & > d 0 & >= ( slice_byte l - d 1 ) 48 <= ( slice_byte l - d 1 ) 57 { = d - d 1 }
                : i end ( __lt_num l d )
                : i count ( __lt_num l + step 6 )
                ? & & > count 0 >= end count > end done {
                    ( vec_push [Refutation] parts @ Refutation { F - end count count 0 } )
                    = done end
                } {}
            } {}
        } {}
        = k + k 1
    }
    ^ parts
}

// Which functions the checker refuses (AGORA-2135), by their index in the term.
: RefusedFns {
    b known  // did Lean say? (`at` is empty, too, where every function is accepted, and the entry or a condition on the whole program is not)
    ( Vec i ) at
}

// …of the program in `bundle`, whose claims' check in `work` ended with `log`.
// Compiled code asks after each function of the parts that failed, or of a program
// whose verdict is one theorem: an answer for a person and for what the kernel is
// asked next, and no part of a proof. The kernel says of a part only that not all of
// it is accepted, and of all of a large program compiled code takes long.
@ cert_lean_refused_fns s lean s formal s bundle s work b cond String log → RefusedFns {
    : RefusedFns none @ RefusedFns { F ( vec_new [i] ) }
    : String ptext ?? ( nc_read ( string_data ( nc_join bundle `Program.lean` ) ) ) { T x → x F → { ^ none } }
    : String all ?? ( nc_read ( string_data ( nc_join work `All.lean` ) ) ) { T x → x F → { ^ none } }
    : ( Vec Refutation ) parts ( __lt_refused_parts log all )
    : i np ( vec_len [Refutation] parts )
    // (in parts, and none of them failed)
    ? & == np 0 >= ( __lt_find ( string_bytes all ) `\ntheorem fns1 : ` 0 ) 0 { ^ @ RefusedFns { T ( vec_new [i] ) } } {}
    : String o ( string_from ? cond `import C.Complete\n` `` )
    ( string_push_str o ( string_data ptext ) )
    ( string_push_str o `\n#eval (` )
    ? == np 0 { ( string_push_str o `List.range P.length` ) } {}
    : ~ i k 0
    ~ < k np {
        : Refutation p ( vec_at [Refutation] parts k )
        ? > k 0 { ( string_push_str o ` ++ ` ) } {}
        ( string_push_str o `List.range' ` )
        ( string_push_int o . p from )
        ( string_push_char o 32 )
        ( string_push_int o . p count )
        = k + k 1
    }
    ( string_push_str o ? cond `).filter fun f => !C.fnAtBA P assumed f\n` `).filter fun f => !C.fnAtB P f\n` )
    : String file ( nc_join work `Which.lean` )
    ? | ! ( nc_write ( string_data file ) ( string_data o ) ) ! ( cert_lean_env formal ) { ^ none } {}
    ?? ( cert_formal_build lean formal ( string_data o ) ) { T _ → { ^ none } F → {} }
    : ( Vec String ) a ( vec_new [String] )
    ( vec_push [String] a ( string_from LEAN_THREADS ) )
    ( vec_push [String] a ( __lt_root work ) )
    ( vec_push [String] a ( string_clone file ) )
    : Run r ( nc_run lean a )
    ? ! & . r started == . r code 0 { ^ none } {}
    // Its one message is the list, `[3, 17]`.
    : ( Slice u ) t ( string_bytes . r out )
    : i open ( __lt_find t `[` 0 )
    : i close ? < open 0 -1 ( __lt_find t `]` open )
    ? < close 0 { ^ none } {}
    : ( Vec i ) at ( vec_new [i] )
    : ~ i q open
    ~ < q close {
        : i n ( __lt_num t q )
        ? >= n 0 { ( vec_push [i] at n ) } {}
        // (behind the number, or the byte that was none)
        ~ & < q close & >= ( slice_byte t q ) 48 <= ( slice_byte t q ) 57 { = q + q 1 }
        = q + q 1
    }
    ^ @ RefusedFns { T at }
}

// Where `w` is in `t` from byte `from` on, -1 for nowhere.
@ __lt_find ( Slice u ) t s w i from → i { ^ ( slice_find_bytes t from ( slice_of_str w ) ) }

// `all` up to its verdict, which is stated to be false: for a verdict in parts, all of
// which Lean proved, so that what the checker refuses is the entry or a
// condition on the whole program. None for a verdict in one part.
@ __lt_verdict_false String all → ?String {
    : ( Slice u ) t ( string_bytes all )
    : i v ( __lt_find t `\ntheorem verdict : ` 0 )
    ? | < v 0 < ( __lt_find t `\ntheorem fns1 : ` 0 ) 0 { ^ @ ?String { F } } {}
    : i end ( __lt_find t `\n\n` + v 1 )
    : i eq ( __lt_find t ` = true := by\n` v )
    ? | | < end 0 < eq 0 > eq end { ^ @ ?String { F } } {}
    : String o ( string_from_slice t 0 eq )
    ( string_push_str o ` = false := by\n` )
    : i rest + eq 14
    ( string_push_window o t rest - end rest )
    ( string_push_char o 10 )
    ^ @ ?String { T o }
}

// The kernel (or compiled code) decided that the checker refuses.
@ cert_lean_refused String log → b {
    ^ & ( string_contains log `that the proposition` ) ( string_contains log `is false` )
}

// The axioms `#print axioms` lists for `name`, comma-separated as Lean
// prints them ("" for none), or none when the log does not report the
// name in exactly one of Lean's two forms: `'<name>' does not depend on
// any axioms`, or `'<name>' depends on axioms: [<list>]` with the list
// closed by the line's last character. Each report is a whole message
// (`cert_lean_msg_text`), so the list is all of it. Fail closed (AGORA-1070):
// a report in any other form, or two reports of the name that differ, is
// no report, and the claim stays `open`.
@ cert_lean_axioms String log s name → ?String {
    : ( Vec String ) ls ( nc_lines ( string_data log ) )
    : String head ( string_from `'` )
    ( string_push_str head name )
    ( string_push_str head `' ` )
    // (in the combined file, the module `All` (`__lt_root`), the claims are
    // its private declarations: Lean names `Cert.m_safe`
    // `_private.All.0.Cert.m_safe`)
    : String phead ( string_from `'_private.All.0.` )
    ( string_push_str phead name )
    ( string_push_str phead `' ` )
    : i n ( vec_len [String] ls )
    : ~ ? String found @ ?String { F }
    : ~ b bad F
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] ls k ) {
            T l → {
                : i h ? ( string_starts_with l ( string_data head ) ) ( string_len head ) ? ( string_starts_with l ( string_data phead ) ) ( string_len phead ) 0
                ? > h 0 {
                    ?? ( __la_report ( string_substr l h - ( string_len l ) h ) ) {
                        T ax → {
                            ?? found {
                                T was → { ? ! ( string_eq was ax ) { = bad T } {} }
                                F → { = found @ ?String { T ax } }
                            }
                        }
                        F → { = bad T }
                    }
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ? bad { ^ @ ?String { F } } {}
    ^ found
}

// What a report says after the name: the list's text ("" for no axioms),
// or none when it is neither of Lean's two forms.
@ __la_report String rest → ?String {
    ? ( nc_is_s ( string_data rest ) `does not depend on any axioms` ) { ^ @ ?String { T ( string_new ) } } {}
    : s open `depends on axioms: [`
    : i a ( nurl_str_len open )
    : i z ( string_len rest )
    ? | | ! ( string_starts_with rest open ) ! ( string_ends_with rest `]` ) <= z a { ^ @ ?String { F } } {}
    : String inner ( string_substr rest a - - z a 1 )
    // (a name with a bracket in it, which only `«…»` can spell, is no list
    // this reader takes apart)
    ? | ( string_contains inner `[` ) ( string_contains inner `]` ) { ^ @ ?String { F } } {}
    ^ @ ?String { T inner }
}

// The axioms as a list.
@ cert_axiom_list String ax → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ? == 0 ( string_len ax ) { ^ out } {}
    : ( Vec String ) parts ( string_split ax `,` )
    : i n ( vec_len [String] parts )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] parts k ) {
            T p → ( vec_push [String] out ( string_trim p ) )
            F _ → {}
        }
        = k + k 1
    }
    ^ out
}

// Every axiom is one of the three standard ones.
@ cert_axioms_std ( Vec String ) axioms → b {
    : i n ( vec_len [String] axioms )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] axioms k ) {
            T a → { ? ! ( cert_std_axiom ( string_data a ) ) { ^ F } {} }
            F _ → {}
        }
        = k + k 1
    }
    ^ T
}

// A claim's status from its axioms, never more than the axioms allow.
// `kernel`: `proved` when it rests on the three standard axioms only.
// `fast`: `validated` when the rest is the compiled-code axioms
// `native_decide` makes, and at least one of them is there: the profile
// decides by compiled code, so a list that names none is not the list of
// that proof (AGORA-1070: a list cut at its first line read so). Otherwise
// `open`.
@ __la_native s a → b {
    ^ | != 0 ( nurl_str_eq a `Lean.ofReduceBool` ) ( string_contains ( string_from a ) `._native.native_decide.ax_` )
}

@ cert_status_of s prof ( Vec String ) axioms → s {
    : i n ( vec_len [String] axioms )
    : ~ b std T
    : ~ b nat T
    : ~ b some_nat F
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] axioms k ) {
            T a → {
                ? ! ( cert_std_axiom ( string_data a ) ) {
                    = std F
                    ? ( __la_native ( string_data a ) ) { = some_nat T } { = nat F }
                } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ? != 0 ( nurl_str_eq prof `kernel` ) { ^ ? std `proved` `open` } {}
    ? & & nat some_nat != 0 ( nurl_str_eq prof `fast` ) { ^ `validated` } {}
    ^ `open`
}

// The text log (cert_lean_msg_text's) of a Lean run of the one file `file`
// (`lean --json`'s lines `out`, its stderr `err`), its messages named
// `name`: a line it cannot place, or anything on stderr, is an error in it.
@ __lt_json_log s out s err s file s name → String {
    : String log ( string_new )
    : ( Vec String ) ls ( nc_lines out )
    : ~ i k 0
    ~ < k ( vec_len [String] ls ) {
        : String l ( string_clone ( vec_at [String] ls k ) )
        ? > ( string_len ( string_trim l ) ) 0 {
            : ~ b placed F
            ?? ( json_parse ( string_data l ) ) {
                T j → {
                    : String fl ?? ( json_get j `fileName` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                    : String sev ?? ( json_get j `severity` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                    : String data ?? ( json_get j `data` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                    : ?i line ?? ( json_get j `pos.line` ) { T v → ( json_num_as_i v ) F → @ ?i { F 0 } }
                    : i col ?? ( json_get j `pos.column` ) { T v → ( json_as_int v ) F → 0 }
                    ?? line {
                        T ln → {
                            ? & ( nc_is_s ( string_data fl ) file ) | ( nc_is_s ( string_data sev ) `error` ) | ( nc_is_s ( string_data sev ) `warning` ) ( nc_is_s ( string_data sev ) `information` ) {
                                ( string_push_str log ( string_data ( cert_lean_msg_text name ln col ( string_data sev ) ( string_data data ) ) ) )
                                = placed T
                            } {}
                        }
                        F → {}
                    }
                }
                F _ → {}
            }
            ? ! placed {
                ( string_push_str log name ) ( string_push_str log `:0:0: error: Lean output nurl-cert cannot place: ` )
                ( string_push_str log ( string_data l ) ) ( string_push_char log 10 )
            } {}
        } {}
        = k + k 1
    }
    ? > ( string_len ( string_trim ( string_from err ) ) ) 0 {
        ( string_push_str log name ) ( string_push_str log `:0:0: error: Lean wrote to stderr: ` )
        ( string_push_str log err ) ( string_push_char log 10 )
    } {}
    ^ log
}

// F.model (AGORA-1022): Model.lean of `bundle`, checked in a Lean run of its
// own (its P is the values IR's translation, named as Program.lean's is, so
// it is no part of the combined file): proved when Lean exits 0 with no
// error and nothing on stderr, and each of its theorems - pv_cert,
// vp_erase, Prog.model_main_eq - rests on the three standard axioms only
// (the claim is a kernel proof whatever the profile). `axioms`: the union
// Lean lists; `why`: what failed.
: ModelRun {
    b proved
    ( Vec String ) axioms
    String why
}

@ cert_lean_model s lean s formal s bundle s work → ModelRun {
    : ( Vec String ) none ( vec_new [String] )
    : String mtext ?? ( nc_read ( string_data ( nc_join bundle `Model.lean` ) ) ) {
        T x → x
        F → { ^ @ ModelRun { F none ( string_from `no Model.lean` ) } }
    }
    : String o ( string_clone mtext )
    ( string_push_str o `#print axioms pv_cert\n#print axioms vp_erase\n#print axioms Prog.model_main_eq\n` )
    : String file ( nc_join work `Model.lean` )
    ? ! ( nc_write ( string_data file ) ( string_data o ) ) { ^ @ ModelRun { F none ( string_from `cannot write the Lean file of Model.lean` ) } } {}
    ? ! ( cert_lean_env formal ) { ^ @ ModelRun { F none ( string_from `cannot set LEAN_PATH for Lean` ) } } {}
    ?? ( cert_formal_build lean formal ( string_data o ) ) {
        T e → { ^ @ ModelRun { F none e } }
        F → {}
    }
    : ( Vec String ) a ( vec_new [String] )
    ( vec_push [String] a ( string_from LEAN_THREADS ) )
    ( vec_push [String] a ( string_from `--json` ) )
    ( vec_push [String] a ( __lt_root work ) )
    ( vec_push [String] a ( string_clone file ) )
    : Run r ( nc_run lean a )
    : String log ( __lt_json_log ( string_data . r out ) ( string_data . r err ) ( string_data file ) ( string_data ( __lt_rel bundle ( string_data file ) ) ) )
    ? | | ! . r started != . r code 0 ( cert_lean_has_error log ) {
        : String why ( string_from `Lean did not check Model.lean: ` )
        : ( Vec String ) ls ( nc_lines ( string_data log ) )
        : ~ i q 0
        : ~ b put F
        ~ & < q ( vec_len [String] ls ) ! put {
            ? ( string_contains ( vec_at [String] ls q ) `: error` ) { ( string_push_str why ( string_data ( string_trim ( vec_at [String] ls q ) ) ) ) = put T } {}
            = q + q 1
        }
        ? ! put { ( string_push_str why `Lean did not run` ) } {}
        ^ @ ModelRun { F none why }
    } {}
    : ~ ( Vec String ) all ( vec_new [String] )
    : ( Vec String ) names ( string_split ( string_from `pv_cert vp_erase Prog.model_main_eq` ) ` ` )
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : String nm ( string_clone ( vec_at [String] names k ) )
        ?? ( cert_lean_axioms log ( string_data nm ) ) {
            T ax → {
                : ( Vec String ) al ( cert_axiom_list ax )
                ? ! ( cert_axioms_std al ) {
                    : String why ( string_clone nm )
                    ( string_push_str why ` rests on axioms beyond the standard three: ` )
                    ( string_push_str why ( string_data ax ) )
                    ^ @ ModelRun { F none why }
                } {}
                : ~ i q 0
                ~ < q ( vec_len [String] al ) {
                    : String x ( string_clone ( vec_at [String] al q ) )
                    : ~ b seen F
                    : ~ i w 0
                    ~ < w ( vec_len [String] all ) { ? ( string_eq x ( vec_at [String] all w ) ) { = seen T } {} = w + w 1 }
                    ? ! seen { ( vec_push [String] all x ) } {}
                    = q + q 1
                }
            }
            F → {
                : String why ( string_from `Lean reports no axioms for ` )
                ( string_push_str why ( string_data nm ) )
                ^ @ ModelRun { F none why }
            }
        }
        = k + k 1
    }
    ( nc_sort all )
    ^ @ ModelRun { T all ( string_new ) }
}

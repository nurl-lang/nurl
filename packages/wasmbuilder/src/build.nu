// packages/wasmbuilder/src/build.nu — the wasm build driver (library API).
//
// The pipeline, end to end and fully local:
//
//   .nu ──nurlc──▶ LLVM IR ──wb_prepare_ir_for_wasi──▶ wasm32 IR
//        ──[zig] cc --target=wasm32-wasi + runtime.wasm.o──▶ .wasm
//
// Link flags:
//   -Wl,--gc-sections      The DEFAULT since 2026-07: drops the unreachable
//                          part of the NURL runtime from every module —
//                          ~25 % of the bytes and ~80 % of a JIT's
//                          load-the-module floor. An old note here said NURL
//                          closures (function-table indices) could not
//                          survive the table renumbering, "proven on
//                          nurlc.wasm >150 fns"; re-tested 2026-07-27 at
//                          exactly that scale — a --gc-sections nurlc.wasm
//                          SELF-COMPILES byte-identically to the native
//                          compiler under both the external wasmtime and
//                          the pure-NURL nwasm, and the closure corpus
//                          (test_05/test_06) passes. Wherever that trap came
//                          from, today's wasm-ld relocates address-taken
//                          functions correctly through GC. `--no-gc-sections`
//                          / `. opts no_gc_sections` remains as the escape
//                          hatch; a trap that appears only without it would
//                          be a table-renumbering bug — please report it.
//   (nurlapi's -Wl,--allow-undefined is replaced by per-declare
//   "wasm-import-module"="env" IR attributes — zig cc's driver rejects
//   the linker flag; see wasi_ir.nu. Same semantics: undefined symbols
//   become wasm imports the host runtime resolves.)
//
// Library entry points (embed these — no subprocess, no HTTP):
//   ( wb_build_file  nu_path out_wasm opts ) → !v String
//   ( wb_build_source source filename opts ) → !( Vec u ) String
//
// Other packages import `src/build.nu` (which pulls wasi_ir.nu +
// toolchain.nu); the CLI in main.nu is a thin wrapper over the same calls.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/process.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/regex.nu`
$ `wasi_ir.nu`
$ `toolchain.nu`
$ `stdlib/core/slice.nu`

// Build options. `opt` is a BORROWED view (literal or string_data of a
// caller-owned String) — WbOpts is passed by value, so it must not own
// heap fields.
: WbOpts {
    s opt  // clang opt level: `-O0`..`-O3`, `-Oz` (nurlapi uses -O1)
    b host_imports  // pass --ffi-host-imports (auto-dropped on old nurlc)
    b asyncify  // wasm-opt asyncify wrap for canvas programs (needs binaryen)
    b keep_ll  // leave the rewritten .ll next to the .wasm
    b quiet  // suppress progress lines on stderr
    s extra_obj  // extra object(s), space-separated, linked in (`` = none) — e.g.
    // a generated kernels_static.o so `& c` symbols resolve
    // statically instead of becoming env imports
    s extra_cflags  // extra compile/link flags, space-separated (`` = none)
    // — e.g. `-msimd128` for wasm SIMD
    s asyncify_imports  // comma-separated async import names (`` = none);
    // e.g. `env.wgpu_download` for the WebGPU backend's async readback
    b threads  // build for wasi-threads: shared memory, atomics, and the
    // guest-side pthread implementation in runtime.c. The module
    // then imports `wasi.thread-spawn` and exports
    // `wasi_thread_start` + `__stack_pointer`, so it needs a
    // runtime that implements the proposal (packages/nwasm
    // does). Off by default: a shared memory is a different
    // memory model, not a free upgrade.
    b no_gc_sections  // link with --no-gc-sections instead of the default
    // --gc-sections — the escape hatch if a call_indirect trap
    // ever points at table renumbering again (see the link-flags
    // note at the top of this file). Costs ~25 % module size and
    // most of a JIT runtime's module-load floor.
    b debug  // keep the DWARF sections instead of the default
    // --strip-debug. Off by default so the wasm artefact matches
    // what `nurl.sh` produces natively, where debug info is what
    // `-g` asks for and 17 KB is what you get without it. A wasm
    // module is a SHIPPING artefact — it goes over a network
    // before it runs — and the debug info dominates it: an empty
    // program links to 1,126,353 bytes of which 3,070 are code
    // and 1,121,271 are DWARF. Stripping is a link flag, not a
    // post-pass, so it needs no binaryen and costs no build time.
    b no_lto  // compile the program apart from the runtime instead of
    // optimising both as one module at link time
}

// Split a space-separated flag string into owned Strings (caller frees).
// NOTE: the Vec Strings LEAK by design at the single link call site (a
// handful of tiny strings once per build) to keep the argv `s` views
// alive through process_run.
@ string_split_borrow s flags → ( Vec String ) {
    : ( Slice u ) flags_v ( slice_of_str flags )
    : ( Vec String ) out ( vec_new [String] )
    : i n ( nurl_str_len flags )
    : ~ i a 0
    : ~ i k 0
    ~ <= k n {
        : ~ i c 32
        ? < k n { = c ( slice_byte flags_v k ) } {}
        ? == c 32 {
            ? > k a {
                : String w ( string_with_cap + - k a 1 )
                : ~ i j a
                ~ < j k { ( string_push_char w ( slice_byte flags_v j ) ) = j + j 1 }
                ( vec_push [String] out w )
            } {}
            = a + k 1
        } {}
        = k + k 1
    }
    ^ out
}

@ wb_opts_default → WbOpts {
    ^ @ WbOpts { `-O2` T F F F `` `` `` F F F F }
}

// Is the module optimised as one at link time? A NURL function is visible
// outside its module as LLVM IR has it, so clang alone keeps every one of
// them, inlines none for having a single caller, and knows no call of the
// runtime's; the link sees that nothing else calls either. nurl.sh links
// native programs the same way.
//
// Not where the target's features are the caller's (`-matomics` of a
// threads build, `-msimd128`): they are flags of the compile, the bitcode of
// a `.ll` does not carry them, and the link would generate code without
// them. Not for a debugger or `-O0`, which want the code as it is written.
// Only with zig, whose compiler and linker are one LLVM. And not for a
// program whose IR (`ir_len` bytes) is past 32 MiB: optimised as one module
// the compiler itself took 256 s and 3.6 GB instead of 138 s and 2.5 GB, and
// ran no faster for it, since what is inlined there is mostly cold code.
@ __wb_lto WbCompiler cc WbOpts opts i ir_len → b {
    ? > ir_len 33554432 { ^ F } {}
    ? | | | ! . cc is_zig . opts no_lto . opts threads . opts debug { ^ F } {}
    ? != 0 ( nurl_str_eq . opts opt `-O0` ) { ^ F } {}
    : ( Vec String ) fl ( string_split_borrow . opts extra_cflags )
    : ~ i k 0
    ~ < k ( vec_len [String] fl ) {
        ? ( string_starts_with ( vec_at [String] fl k ) `-m` ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __wb_say b quiet s msg → v {
    ? quiet {} { ( nurl_eprintln msg ) }
}

// Run nurlc on `nu_path`, IR to String. Tries --ffi-host-imports first
// (external FFI symbols become wasm imports — needed for GPU kernels and
// for skipping native FFI sentinel gates); a pre-0.10.8 nurlc rejects the
// flag with "cannot open '--ffi-host-imports'", in which case we rerun
// without it rather than fail.
//
// `source` non-empty: nurlc reads it on stdin and knows it as `nu_path`
// (`--stdin <name>`) — no file needed, and the diagnostics name the
// caller's file rather than a temp workspace.
@ __wb_run_nurlc s nurlc s nu_path s source b host_imports → !String String {
    : ~ b with_flag host_imports
    : ~ i attempt 0
    ~ < attempt 2 {
        : ( Vec s ) args ( vec_new [s] )
        ? > ( nurl_str_len source ) 0 { ( vec_push [s] args `--stdin` ) } {}
        ( vec_push [s] args nu_path )
        // no x86-64-v3 clone of a `simd` function: wasm32 is not x86-64
        // (nurl.sh passes the same flag for every non-x86-64 target)
        ( vec_push [s] args `--no-cpu-dispatch` )
        ? with_flag { ( vec_push [s] args `--ffi-host-imports` ) } {}
        : !Output ProcessErr r ( process_run nurlc args source )
        ?? r {
            T o → {
                ? ( output_success o ) {
                    : String ir ( string_from ( output_stdout o ) )
                    ^ @ !String String { T ir }
                } {}
                : String se ( string_from ( output_stderr o ) )
                // old-toolchain flag rejection → retry once without it.
                ? & with_flag ( __wb_flag_rejected se ) {
                    = with_flag F
                } {
                    : String msg ( string_from `nurlc failed:\n` )
                    ( string_push_str msg ( string_data se ) )
                    ^ @ !String String { F msg }
                }
            }
            F _ → { ^ @ !String String { F ( string_from `could not run nurlc` ) } }
        }
        = attempt + attempt 1
    }
    ^ @ !String String { F ( string_from `nurlc failed` ) }
}

// Did nurlc refuse --ffi-host-imports? Pre-0.10.8 compilers answer either
// "nurlc: cannot open '--ffi-host-imports'" (the flag taken as a file) or
// a bare usage line, depending on vintage, and that answer is the first
// line of stderr. Only the first line counts: a diagnostic's header comes
// first and the source it echoes after it, so the caller's source (a
// string that spells the flag) never reads as the refusal.
@ __wb_flag_rejected String se → b {
    ^ | ( string_starts_with se `nurlc: cannot open '--ffi-host-imports'` ) ( string_starts_with se `usage: nurlc` )
}

// Post-rewrite IR scan for canvas/audio host imports (same patterns as
// nurlapi — the host functions are declared by stdlib/ext/canvas.nu and
// stdlib/ext/audio.nu, which a program may reach through another import,
// so scanning the source string would miss it).
@ __wb_ir_uses s pattern String ir → b {
    : ~ b uses F
    : !Regex ParseErr re ( regex_compile pattern )
    ?? re { T rc → { = uses ( regex_test rc ( string_data ir ) ) } F _ → {} }
    ^ uses
}

// Compile one .nu file to `out_wasm`. The heavy lifting shared by the CLI
// and wb_build_source.
@ wb_build_file s nu_path s out_wasm WbOpts opts → !v String {
    ? ( file_exists nu_path ) {} {
        : String msg ( string_from `source not found: ` )
        ( string_push_str msg nu_path )
        ^ @ !v String { F msg }
    }
    ^ ( __wb_build nu_path `` out_wasm opts )
}

// Compile NURL source text to `out_wasm`, the text known as `name`: nurlc
// reads it on stdin, so its diagnostics say `name:6:12` and no source file
// is written. Imports resolve as for a file `name` in the working
// directory. For a tool that holds the program in memory (nurl-mcp).
@ wb_build_text s source s name s out_wasm WbOpts opts → !v String {
    ? == 0 ( nurl_str_len source ) { ^ @ !v String { F ( string_from `empty source` ) } } {}
    ^ ( __wb_build ? == 0 ( nurl_str_len name ) `main.nu` name source out_wasm opts )
}

// `source` non-empty: the program is that text, known as `nu_path`
// (which need not exist); else the file at `nu_path`.
@ __wb_build s nu_path s source s out_wasm WbOpts opts → !v String {

    // 1. nurlc → IR
    : !String String nr ( wb_find_nurlc )
    : ~ String nurlc ( string_new )
    ?? nr { T p → { = nurlc p } F e → { ^ @ !v String { F e } } }
    ( __wb_say . opts quiet `wasmbuilder: nurlc → LLVM IR` )
    : !String String irr ( __wb_run_nurlc ( string_data nurlc ) nu_path source . opts host_imports )
    : ~ String ir ( string_new )
    ?? irr { T i → { = ir i } F e → { ^ @ !v String { F e } } }

    // 2. retarget for wasm32-wasi
    ( __wb_say . opts quiet `wasmbuilder: rewriting IR for wasm32-wasi` )
    : String ir_fixed ( wb_prepare_ir_for_wasi_opts ir . opts threads )

    : b uses_canvas ( __wb_ir_uses `@nurl_canvas_(open|present|sleep|should_close|close|mouse_x|mouse_y|mouse_btn)\(` ir_fixed )
    : b uses_audio ( __wb_ir_uses `@nurl_audio_(level|bin|bin_count|peak_bin|centroid|freq_of|sample_rate|is_silent|ready)\(` ir_fixed )

    // 3. wasm compiler + runtime objects
    : !WbCompiler String cr ( wb_find_compiler T )
    : ~ WbCompiler cc @ WbCompiler { ( string_new ) T }
    ?? cr { T c → { = cc c } F e → { ^ @ !v String { F e } } }

    // Does this program reach the socket layer at all? The runtime object
    // gets the `nurl_net` import bridge only then — otherwise the module
    // would declare imports it never calls, and a runtime that cannot
    // resolve them (the external wasmtime, a browser) refuses to
    // instantiate it. --gc-sections used to hide that by dropping the
    // unused wrappers; --no-gc-sections did not, which is how a socket-free
    // benchmark ended up unrunnable.
    // A CALL, not a declare: nurlc's preamble declares the whole raw socket
    // ABI in every program, so matching the declaration would turn the
    // bridge on for a program that never opens anything.
    : b uses_net ( __wb_ir_uses `call [^@\n]*@nurl_(tcp|udp|dns)_[a-z_0-9]+\(` ir_fixed )
    : ~ String feat ( string_new )
    ? uses_net { ( string_push_str feat `net` ) } {}
    ? . opts threads {
        ? > ( string_len feat ) 0 { ( string_push_char feat 45 ) } {}
        ( string_push_str feat `threads` )
    } {}
    : b lto ( __wb_lto cc opts ( string_len ir_fixed ) )
    ? lto {
        ? > ( string_len feat ) 0 { ( string_push_char feat 45 ) } {}
        ( string_push_str feat `lto` )
    } {}
    : !String String ror ( wb_ensure_wasm_obj_feat cc `runtime.c` ( string_data feat ) )
    : ~ String runtime_o ( string_new )
    ?? ror { T p → { = runtime_o p } F e → {
            ^ @ !v String { F e }
        } }

    : ~ String canvas_o ( string_new )
    ? uses_canvas {
        : !String String cor ( wb_ensure_wasm_obj_feat cc `canvas_wasm.c` ? lto `lto` `` )
        ?? cor { T p → { = canvas_o p } F e → {
                ^ @ !v String { F e }
            } }
    } {}
    : ~ String audio_o ( string_new )
    ? uses_audio {
        : !String String aor ( wb_ensure_wasm_obj_feat cc `audio_wasm.c` ? lto `lto` `` )
        ?? aor { T p → { = audio_o p } F e → {
                ^ @ !v String { F e }
            } }
    } {}

    // 4. write the .ll next to the output, link, clean up
    : String ll_path ( string_from out_wasm )
    ( string_push_str ll_path `.ll` )
    : !v IoErr wr ( write_file ( string_data ll_path ) ( string_data ir_fixed ) )
    ?? wr { T _ → {} F _ → {
            ^ @ !v String { F ( string_from `could not write the intermediate .ll (is the output directory writable?)` ) }
        } }

    // Optimised as one module, the program is compiled to bitcode first and
    // wasm-ld does the rest with the runtime's: it takes bitcode for what it
    // is. (`-flto` on the link itself would have zig build its libc and
    // compiler-rt as bitcode too, and every link optimise them: 0.7 s
    // against 0.1 s for a small program.)
    : String bc_path ( string_from out_wasm )
    ( string_push_str bc_path `.bc.o` )
    ? lto {
        : ( Vec s ) cargs ( vec_new [s] )
        ( vec_push [s] cargs `cc` )
        ( vec_push [s] cargs `--target=wasm32-wasi` )
        ( vec_push [s] cargs . opts opt )
        ( vec_push [s] cargs `-Xclang` )
        ( vec_push [s] cargs . opts opt )
        ( vec_push [s] cargs `-Wno-override-module` )
        ( wb_push_lto_flags cargs )
        ( vec_push [s] cargs `-c` )
        ( vec_push [s] cargs ( string_data ll_path ) )
        ( vec_push [s] cargs `-o` )
        ( vec_push [s] cargs ( string_data bc_path ) )
        : ~ String cerr ( string_new )
        : ~ b cok F
        ?? ( process_run ( string_data . cc cmd ) cargs `` ) {
            T o → {
                = cok ( output_success o )
                ? cok {} {
                    ( string_push_str cerr `wasm compile failed:\n` )
                    ( string_push_str cerr ( output_stderr o ) )
                }
            }
            F _ → { ( string_push_str cerr `could not run the wasm compiler` ) }
        }
        ? cok {} {
            ? . opts keep_ll {} { ( file_delete ( string_data ll_path ) ) }
            ( file_delete ( string_data bc_path ) )
            ^ @ !v String { F cerr }
        }
    } {}

    ( __wb_say . opts quiet `wasmbuilder: linking .wasm (zig cc --target=wasm32-wasi)` )
    : ( Vec s ) args ( vec_new [s] )
    ? . cc is_zig { ( vec_push [s] args `cc` ) } {}
    ( vec_push [s] args `--target=wasm32-wasi` )
    ( vec_push [s] args . opts opt )
    // `zig cc` drops -O for LLVM IR inputs. Not for C — `zig cc -O2 -c x.c`
    // forwards -O2 to cc1 as expected — but for a `.ll` it passes NOTHING
    // and cc1 defaults to -O0. This pipeline hands zig a `.ll`, so every
    // wasm module wasmbuilder produced shipped UNOPTIMISED user code: no
    // mem2reg, so a loop counter stayed a linear-memory load/store pair.
    // A JIT hides it (Cranelift re-optimises what it is given, so the
    // external wasmtime timings barely moved) and an interpreter cannot:
    // bench/lcg.nu at 1M iterations ran 1.09 s on packages/nwasm before
    // this line and 0.20 s after it — 5.5x, from two argv tokens.
    // `nurl.sh` carries the same workaround for native builds; this is the
    // wasm side of it. `-Xclang <level>` goes straight to cc1 and survives.
    ? . cc is_zig { ( vec_push [s] args `-Xclang` ) ( vec_push [s] args . opts opt ) } {}
    ( vec_push [s] args `-Wno-override-module` )
    // wasi-threads: atomics + a shared memory the runtime reserves at its
    // maximum, and the stack pointer exported so the host can give each
    // thread its own. (The heap is handled inside runtime.c, which
    // defines the whole C allocation surface for this build — wasm32's
    // libc allocator is single-threaded and cannot be locked from
    // outside.)
    ? . opts threads {
        ( vec_push [s] args `-matomics` )
        ( vec_push [s] args `-mbulk-memory` )
        ( vec_push [s] args `-Wl,--shared-memory` )
        ( vec_push [s] args `-Wl,--max-memory=1073741824` )
        ( vec_push [s] args `-Wl,--export=__stack_pointer` )
        ( vec_push [s] args `-Wl,--export=wasi_thread_start` )
    } {}
    // Section GC is a single explicit choice, not a flag-string fight: a
    // caller layering `-Wl,--(no-)gc-sections` through extra_cflags would
    // be relying on wasm-ld's last-one-wins ordering to defeat the one we
    // push here. `. opts no_gc_sections` picks one flag or the other, so
    // the argv says what was meant. GC is the default; the field is the
    // escape hatch.
    ? . opts no_gc_sections
    { ( vec_push [s] args `-Wl,--no-gc-sections` ) }
    { ( vec_push [s] args `-Wl,--gc-sections` ) }
    // DWARF is 99.6 % of an unstripped module and nothing in the default
    // pipeline asks for it. wasm-ld drops it at link time; the asyncify
    // path below reaches for binaryen's --strip-dwarf for its own reason
    // (wasm-opt aborts on these tables), which is the same removal one
    // tool later and does not cover the default build.
    //
    // Not when the asyncify step follows: wasm-ld's strip takes the
    // `target_features` section with it, and that section is how
    // wasm-opt learns which features the module uses — without it
    // binaryen validates against the MVP and rejects every SIMD or
    // bulk-memory instruction ("SIMD operation (SIMD is disabled)").
    // That step strips the debug info itself, and the features section
    // after it has done its job.
    : b __asy_custom > ( nurl_str_len . opts asyncify_imports ) 0
    : b will_asyncify & . opts asyncify | uses_canvas __asy_custom
    ? | . opts debug will_asyncify {} { ( vec_push [s] args `-Wl,--strip-debug` ) }
    // The space-separated flag and object strings are split into separate
    // argv slots. `args` holds BORROWED views (string_data) of the split
    // words, so their owners `fl` / `obs` live at function scope, until
    // after process_run. Declared inside the `?` branches that filled `args`, they were
    // auto-dropped at the end of the branch and the link argv carried
    // freed strings ("error: <garbage>: unrecognized file extension").
    // Splitting "" yields no words.
    : ( Vec String ) fl ( string_split_borrow . opts extra_cflags )
    : ( Vec String ) obs ( string_split_borrow . opts extra_obj )
    : ~ i fk 0
    ~ < fk ( vec_len [String] fl ) {
        ?? ( vec_get [String] fl fk ) { T x → { ( vec_push [s] args ( string_data x ) ) } F _ → {} }
        = fk + fk 1
    }
    ( vec_push [s] args ( string_data ? lto bc_path ll_path ) )
    ( vec_push [s] args ( string_data runtime_o ) )
    ? uses_canvas { ( vec_push [s] args ( string_data canvas_o ) ) } {}
    ? uses_audio { ( vec_push [s] args ( string_data audio_o ) ) } {}
    // extra_obj is space-separated: split so several objects can link
    // (e.g. kernels_static.wasm.o + wgpu_asyncify.wasm.o for a module
    // that supports both the static-CPU and WebGPU backends).
    : ~ i ok 0
    ~ < ok ( vec_len [String] obs ) {
        ?? ( vec_get [String] obs ok ) { T x → { ( vec_push [s] args ( string_data x ) ) } F _ → {} }
        = ok + ok 1
    }
    ( vec_push [s] args `-o` )
    ( vec_push [s] args out_wasm )
    ( vec_push [s] args `-lm` )
    : !Output ProcessErr lr ( process_run ( string_data . cc cmd ) args `` )

    : ~ b link_ok F
    : ~ String link_err ( string_new )
    ?? lr {
        T o → {
            = link_ok ( output_success o )
            ? link_ok {} {
                = link_err ( string_from `wasm link failed:\n` )
                ( string_push_str link_err ( output_stderr o ) )
            }
        }
        F _ → {
            = link_err ( string_from `could not run the wasm compiler` )
        }
    }
    ? . opts keep_ll {} { ( file_delete ( string_data ll_path ) ) }
    ? lto { ( file_delete ( string_data bc_path ) ) } {}
    ? link_ok {} { ^ @ !v String { F link_err } }

    // 5. optional asyncify wrap (canvas-in-browser programs). Restricted
    //    to canvas.sleep, matching the playground pipeline; any module
    //    can name its own async imports via opts.asyncify_imports (e.g.
    //    env.wgpu_download for the WebGPU backend).
    ? will_asyncify {
        ( __wb_say . opts quiet `wasmbuilder: wasm-opt --asyncify` )
        : String tmp_out ( string_from out_wasm )
        ( string_push_str tmp_out `.async` )
        : s imps ? __asy_custom . opts asyncify_imports `canvas.sleep`
        : s parg ( nurl_str_cat `--pass-arg=asyncify-imports@` imps )
        : ( Vec s ) oargs ( vec_new [s] )
        // strip DWARF first: wasm-opt's asyncify pass aborts on the debug
        // line-table extensions wasi-sdk/zig objects carry
        // (`Fatal: TODO: DW_LNE_define_file`).
        // Without --debug the link kept the debug info for this step
        // (see the link flags), so all of it goes here.
        ( vec_push [s] oargs ? . opts debug `--strip-dwarf` `--strip-debug` )
        ( vec_push [s] oargs `--asyncify` )
        ( vec_push [s] oargs parg )
        ( vec_push [s] oargs `-O2` )
        ( vec_push [s] oargs `--strip-target-features` )
        ( vec_push [s] oargs out_wasm )
        ( vec_push [s] oargs `-o` )
        ( vec_push [s] oargs ( string_data tmp_out ) )
        : String wopt ( env_var_or `NURL_WASM_OPT` `wasm-opt` )
        : !Output ProcessErr orr ( process_run ( string_data wopt ) oargs `` )
        ?? orr {
            T o → {
                ? ( output_success o ) {
                    : !v IoErr mv ( fs_rename ( string_data tmp_out ) out_wasm )
                    ?? mv { T _ → {} F _ → { ^ @ !v String { F ( string_from `asyncify output rename failed` ) } } }
                } {
                    : String msg ( string_from `wasm-opt --asyncify failed:\n` )
                    ( string_push_str msg ( output_stderr o ) )
                    ^ @ !v String { F msg }
                }
            }
            F _ → {
                ^ @ !v String { F ( string_from `wasm-opt not found — --asyncify needs binaryen (apt install binaryen)` ) }
            }
        }
    } {}

    ^ @ !v String { T }
}

// Compile NURL source (a string) to wasm bytes — the embedding API
// swarm-mcp's kernel path uses. Single-file sources only (imports resolve
// against the installed stdlib; a multi-file package should go through
// wb_build_file on its entry point instead).
@ wb_build_source s source s filename WbOpts opts → !( Vec u ) String {
    // temp workspace: $TMPDIR (or %TEMP%, or /tmp)/<mkstemp>.d/
    : ~ String tdir ( env_var_or `TMPDIR` `` )
    ? == ( string_len tdir ) 0 { = tdir ( env_var_or `TEMP` `/tmp` ) } {}
    : !String IoErr tfr ( fs_tempfile ( string_data tdir ) `wasmbuild-` )
    : ~ String work ( string_new )
    ?? tfr { T t → {
            ( file_delete ( string_data t ) )
            = work t
            ( string_push_str work `.d` )
        } F _ → { ^ @ !( Vec u ) String { F ( string_from `could not create a temp workspace` ) } } }
    : !v IoErr mk ( dir_create_all ( string_data work ) )
    ?? mk { T _ → {} F _ → {
            ^ @ !( Vec u ) String { F ( string_from `could not create a temp workspace` ) }
        } }

    : ~ String fname ( string_from ? == 0 ( nurl_str_len filename ) `main.nu` filename )
    : ~ String out_name ( path_basename ( string_data fname ) )
    ? ( string_ends_with out_name `.nu` ) {
        : String t ( string_substr out_name 0 - ( string_len out_name ) 3 )
        = out_name t
    } {}
    ( string_push_str out_name `.wasm` )
    : String out_path ( path_join ( string_data work ) ( string_data out_name ) )

    // nurlc reads the source on stdin, known as `fname` — the name its
    // diagnostics give, not the temp workspace (which holds the output).
    : !v String br ( __wb_build ( string_data fname ) source ( string_data out_path ) opts )
    ?? br { T _ → {} F e → {
            ( dir_remove ( string_data work ) )
            ^ @ !( Vec u ) String { F e }
        } }

    : !( Vec u ) IoErr rr ( read_file_bytes ( string_data out_path ) )
    ( file_delete ( string_data out_path ) )
    ( dir_remove ( string_data work ) )
    ?? rr {
        T bytes → { ^ @ !( Vec u ) String { T bytes } }
        F _ → { ^ @ !( Vec u ) String { F ( string_from `built .wasm could not be read back` ) } }
    }
}

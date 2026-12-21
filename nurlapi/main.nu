$ `packages/http/src/http.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/int.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/random.nu`
$ `stdlib/ext/regex.nu`
$ `stdlib/ext/mcp.nu`
$ `stdlib/ext/mcp_http.nu`
$ `stdlib/ext/mcp_server.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/nurldoc.nu`
$ `stdlib/ext/mcp_search.nu`
$ `packages/wasmbuilder/src/wasi_ir.nu`
$ `nurlapi/pptws.nu`
$ `stdlib/core/slice.nu`

// ── Globals ──────────────────────────────────────────────────────────

@ get_nurlc_path → String { ^ ( env_var_or `NURLC_PATH` `/opt/nurl/build/nurlc` ) }

@ get_stdlib_dir → String { ^ ( env_var_or `NURL_STDLIB_DIR` `/opt/nurl/stdlib` ) }

@ get_output_dir → String { ^ ( env_var_or `NURL_OUTPUT_DIR` `/app/output` ) }

@ get_examples_dir → String { ^ ( env_var_or `NURL_EXAMPLES_DIR` `/opt/nurl/examples` ) }

@ get_wasi_clang → String { ^ ( env_var_or `WASI_CLANG` `/opt/wasi-sdk/bin/clang` ) }

@ get_runtime_wasm_o → String { ^ ( env_var_or `NURL_RUNTIME_WASM_O` `/opt/nurl/stdlib/runtime.wasm.o` ) }

@ get_canvas_wasm_o → String { ^ ( env_var_or `NURL_CANVAS_WASM_O` `/opt/nurl/stdlib/canvas.wasm.o` ) }

@ get_audio_wasm_o → String { ^ ( env_var_or `NURL_AUDIO_WASM_O` `/opt/nurl/stdlib/audio_wasm.o` ) }

@ get_runtime_win_o → String { ^ ( env_var_or `NURL_RUNTIME_WIN_O` `/opt/nurl/stdlib/runtime.win.o` ) }

@ get_runtime_win_curl_o → String { ^ ( env_var_or `NURL_RUNTIME_WIN_CURL_O` `/opt/nurl/stdlib/runtime.win.curl.o` ) }

@ get_runtime_mac_o → String { ^ ( env_var_or `NURL_RUNTIME_MAC_O` `/opt/nurl/stdlib/runtime.mac.o` ) }

@ get_zig → String { ^ ( env_var_or `NURL_ZIG` `/opt/zig/zig` ) }

@ get_wasm_opt → String { ^ ( env_var_or `NURL_WASM_OPT` `wasm-opt` ) }

@ get_work_root → String { ^ ( env_var_or `NURL_WORK_ROOT` `/opt/nurl` ) }

@ get_static_dir → String { ^ ( env_var_or `NURL_STATIC_DIR` `/app/static` ) }

@ get_readme_path → String { ^ ( env_var_or `NURL_README_PATH` `/opt/nurl/README.md` ) }

@ get_grammar_path → String { ^ ( env_var_or `NURL_GRAMMAR_PATH` `/opt/nurl/spec/grammar.ebnf` ) }

@ get_tests_dir → String { ^ ( env_var_or `NURL_TESTS_DIR` `/opt/nurl/compiler/tests` ) }

@ get_mingw_gcc → String { ^ ( env_var_or `NURL_MINGW_GCC` `/usr/bin/x86_64-w64-mingw32-gcc` ) }

@ get_mingw_curl_prefix → String { ^ ( env_var_or `NURL_MINGW_CURL_PREFIX` `/opt/curl-mingw` ) }

@ get_roadmap_path → String { ^ ( env_var_or `NURL_ROADMAP_PATH` `/opt/nurl/ROADMAP.md` ) }

// The docs/ prose tree behind nurl_docs and the /docs/* routes.
@ get_docs_dir → String { ^ ( env_var_or `NURL_DOCS_DIR` `/opt/nurl/docs` ) }

// Running a freshly compiled program is UNSANDBOXED code execution: the
// binary gets this container's filesystem, its network and its
// environment. The playground is an unauthenticated public compile
// farm, so the capability ships OFF and the hosted deployment leaves it
// off. `NURL_ALLOW_RUN=1` is the operator saying otherwise — the same
// switch, and the same reasoning, as nurl-mcp's `--allow-run` over HTTP.
//
// The one sandboxed execution path the server already offers stays the
// recommended one: nurl_build_unikernel boots the program as its own
// kernel under QEMU with no network and a time cap.
@ run_allowed → b {
    : String v ( env_var_or `NURL_ALLOW_RUN` `` )
    : b r | != 0 ( nurl_str_eq ( string_data v ) `1` ) != 0 ( nurl_str_eq ( string_data v ) `true` )
    ^ r
}

// ── Caller-selectable nurlc flags ────────────────────────────────────
//
// The build endpoints ran nurlc with a fixed argv, and that made two of
// 0.55.0's headline features unreachable through the API: `--lint` (the
// report on an allocation nothing owns) and the `--no-borrowck` panic fix
// have no other entry point here. An agent driving this server could read
// the changelog entry for the lint and had no way to make the lint speak
// — which is precisely the audience the lint was written for.
//
// An ALLOW-LIST, not a passthrough. `nurlc` also takes `--keep=a,b`,
// `--split-out=PREFIX` and a file argument, so a free-form flag string
// would let an unauthenticated caller name paths inside the container.
// Every flag below changes only how the compiler CHECKS the one source
// it was handed; none of them names a path or writes a file.
//
// `--no-borrowck` is deprecated and not offered: a program the checker
// rejects wrongly is a compiler bug to report, not a build to force.
//
// The match returns the STATIC literal rather than the caller's bytes,
// so what lands in argv outlives the request's split parts and cannot be
// a substring the allow-list read differently than the compiler will.
@ nurlc_flag_literal s f → s {
    ? != 0 ( nurl_str_eq f `--lint` ) { ^ `--lint` } {}
    ? != 0 ( nurl_str_eq f `--strict-borrowck` ) { ^ `--strict-borrowck` } {}
    ? != 0 ( nurl_str_eq f `--no-strict-arity` ) { ^ `--no-strict-arity` } {}
    ? != 0 ( nurl_str_eq f `--no-cpu-dispatch` ) { ^ `--no-cpu-dispatch` } {}
    ^ ``
}

// The same list as prose, for the schema and the rejection message.
@ nurlc_flags_allowed_list → s {
    ^ `--lint --strict-borrowck --no-strict-arity --no-cpu-dispatch`
}

// The FIRST word of `flags` that is not on the list, or an empty String
// when every word is. Validation is separate from pushing so a handler
// can refuse at the top — where an early `^` is already the shape — and
// the argv assembly further down stays a straight line. Refusing loudly
// matters for the same reason `run` does: a caller that asked for the
// lint and got a plain build would read the silence as "no findings".
@ bad_nurlc_flag s flags → String {
    : String bad ( string_new )
    ? == 0 ( nurl_str_len flags ) { ^ bad } {}
    : String fs ( string_from flags )
    : ( Vec String ) parts ( string_split fs ` ` )
    : i n ( vec_len [String] parts )
    : ~ i i 0
    ~ < i n {
        ?? ( vec_get [String] parts i ) {
            T part → {
                : s f ( string_data part )
                ? & != 0 ( nurl_str_len f ) == 0 ( nurl_str_len ( nurlc_flag_literal f ) )
                { ? == 0 ( string_len bad ) { ( string_push_str bad f ) } {} } {}
            }
            F → {}
        }
        = i + i 1
    }
    ^ bad
}

// Push the static literal for each recognised word of `flags` onto
// `args`. Unrecognised words are skipped — bad_nurlc_flag has already
// refused the request by the time this runs.
@ push_nurlc_flags ( Vec s ) args s flags → v {
    ? == 0 ( nurl_str_len flags ) { ^ v } {}
    : String fs ( string_from flags )
    : ( Vec String ) parts ( string_split fs ` ` )
    : i n ( vec_len [String] parts )
    : ~ i i 0
    ~ < i n {
        ?? ( vec_get [String] parts i ) {
            T part → {
                : s lit ( nurlc_flag_literal ( string_data part ) )
                ? != 0 ( nurl_str_len lit ) { ( vec_push [s] args lit ) } {}
            }
            F → {}
        }
        = i + i 1
    }
}

// `opt` is pushed straight into clang/zig argv, so it is a literal from a
// closed set — never caller text. A raw string here let
// `--ld-path=<file>` make the driver execute an arbitrary binary as the
// linker: pre-auth RCE on every build endpoint.
@ opt_literal s o → s {
    ? != 0 ( nurl_str_eq o `-O0` ) { ^ `-O0` } {}
    ? != 0 ( nurl_str_eq o `-O1` ) { ^ `-O1` } {}
    ? != 0 ( nurl_str_eq o `-O2` ) { ^ `-O2` } {}
    ? != 0 ( nurl_str_eq o `-O3` ) { ^ `-O3` } {}
    ? != 0 ( nurl_str_eq o `-Os` ) { ^ `-Os` } {}
    ? != 0 ( nurl_str_eq o `-Oz` ) { ^ `-Oz` } {}
    ^ ``
}

// The 400 for an `opt` that is not on the list.
@ bad_opt_response s bad → HttpResponse {
    : String m ( string_with_cap 160 )
    ( string_push_str m `unsupported opt '` )
    ( string_push_str m bad )
    ( string_push_str m `' — opt accepts only: -O0 -O1 -O2 -O3 -Os -Oz` )
    : Json e ( json_obj_new )
    ( json_obj_set e `error` ( json_str_lit ( string_data m ) ) )
    : String body ( json_stringify e )
    : HttpResponse hr ( response_text 400 ( string_data body ) )
    ( response_set_header hr `Content-Type` `application/json` )
    ^ hr
}

// The 400 for a flag that is not on the list. Built through the JSON
// writer rather than string-pasted, because `bad` is caller bytes.
@ bad_flag_response String bad → HttpResponse {
    : String m ( string_with_cap 200 )
    ( string_push_str m `unsupported compiler flag '` )
    ( string_push_str m ( string_data bad ) )
    ( string_push_str m `' — 'flags' accepts only: ` )
    ( string_push_str m ( nurlc_flags_allowed_list ) )
    : Json e ( json_obj_new )
    ( json_obj_set e `error` ( json_str_lit ( string_data m ) ) )
    : String body ( json_stringify e )
    : HttpResponse hr ( response_text 400 ( string_data body ) )
    ( response_set_header hr `Content-Type` `application/json` )
    ^ hr
}

// Execute a just-built binary under the same timeout(1) wrapper every
// build tool uses, and fold the result into the response.
@ __run_built_binary Json res s bin_path → v {
    : ( Vec s ) noargs ( vec_new [s] )
    : !Output ProcessErr r ( run_tool `` bin_path noargs )
    ?? r {
        T o → {
            : Json run ( json_obj_new )
            ( json_obj_set run `exit_code` ( json_int ( output_exit_code o ) ) )
            ( json_obj_set run `stdout` ( json_str_lit ( output_stdout o ) ) )
            ( json_obj_set run `stderr` ( json_str_lit ( output_stderr o ) ) )
            ( json_obj_set res `run` run )
        }
        F e → {
            : Json run ( json_obj_new )
            ( json_obj_set run `error` ( json_str_lit `the built binary could not be executed` ) )
            ( json_obj_set res `run` run )
        }
    }
}

@ get_license_mit_path → String { ^ ( env_var_or `NURL_LICENSE_MIT_PATH` `/opt/nurl/LICENSE-MIT` ) }

@ get_license_apache_path → String { ^ ( env_var_or `NURL_LICENSE_APACHE_PATH` `/opt/nurl/LICENSE-APACHE` ) }

@ get_notice_path → String { ^ ( env_var_or `NURL_NOTICE_PATH` `/opt/nurl/NOTICE` ) }

// The MCP build tools POST to this server's own HTTP endpoints. Default:
// the port it listens on — a fixed :8000 sent every build of a server on
// another port (NURL_PORT) to whatever answered on 8000, or nowhere.
@ get_mcp_loopback_url → String {
    : String explicit ( env_var_or `NURL_MCP_LOOPBACK_URL` `` )
    ? > ( string_len explicit ) 0 { ^ explicit } {}
    : String u ( string_from `http://127.0.0.1:` )
    ( string_push_int u ( get_port ) )
    ^ u
}
// Listen port — NURL_PORT overrides the 8000 default (handy for local dev when
// another instance already holds 8000, and for the WS relay smoke tests).
@ get_port → i {
    : String ps ( env_var_or `NURL_PORT` `8000` )
    : i p ( nurl_str_to_int ( string_data ps ) )
    ^ ? > p 0 p 8000
}

@ get_mcp_server_name → String { ^ ( env_var_or `NURL_MCP_SERVER_NAME` `nurl` ) }

@ get_mcp_server_version → String { ^ ( env_var_or `NURL_MCP_SERVER_VERSION` `1.9.4` ) }

@ get_changelog_path → String { ^ ( env_var_or `NURL_CHANGELOG_PATH` `/opt/nurl/CHANGELOG.md` ) }

// Per-zig-target runtime object path. Used by /build_target so we don't
// have to keep a switch in NURL code — the Dockerfile builds one
// runtime.<id>.o per registered target and the path lookup follows
// suit: `runtime.<target_id>.o` under NURL_STDLIB_DIR.
@ get_runtime_target_o s target_id → String {
    : String sdir ( get_stdlib_dir )
    : String fname ( string_with_cap 32 )
    ( string_push_str fname `runtime.` )
    ( string_push_str fname target_id )
    ( string_push_str fname `.o` )
    : String full ( path_join ( string_data sdir ) ( string_data fname ) )
    ^ full
}

// `<unix ms>_<128 random bits, hex>`. The build id is the only key to a
// build's files — /download/<id>/<file> serves the source, the IR and
// the binary to whoever names it — so it has to be unguessable. It used
// to be the clock plus the nanoseconds within that millisecond: anyone
// who knew roughly when a build ran could walk the space and read other
// users' programs. The millisecond prefix stays because the output
// sweeper ages directories by it (__build_dir_ms).
@ create_build_id → String {
    : String build_id ( string_with_cap 48 )
    ( string_push_int build_id ( now_ms ) )
    ( string_push_char build_id 95 )
    : String r ( rand_hex_str 16 )
    ( string_push_str build_id ( string_data r ) )
    ^ build_id
}

@ drop_str String s → v {}

// A caller-supplied relative path: non-empty and `path_rel_ok` (no `..`
// segment, not absolute). `path_join` returns an absolute second argument
// verbatim, so checking only `..` let `/examples//etc/passwd` read any
// file on the host.
@ __user_rel_ok s rel → b {
    ^ & > ( nurl_str_len rel ) 0 ( path_rel_ok rel )
}

// ── M11 hardening: tool timeouts, per-IP rate limit, output GC ────────
//
// The playground is an unauthenticated public compile farm; these keep a
// single client (or a pathological source) from wedging or filling it:
//   * every build-tool invocation runs under coreutils timeout(1)
//     (`process_run` has no per-child timeout yet — std/process.nu MVP),
//   * POST /build* + POST /mcp are rate-limited per client IP,
//   * request bodies have an explicit cap (source / wasm IR),
//   * /app/output build dirs are TTL-swept and count-capped.

// ── Build sandbox (Agora #207) ────────────────────────────────────────
//
// Every build tool runs under nurl-sandbox (nurlapi/sandbox/nurl_sandbox.c).
// Landlock confines the tool, and everything it starts, to the system and
// toolchain trees (read-only) and its own build directory (read-write).
// It can't see /app, other builds' directories or /tmp, and has no TCP.
// A hole in some tool's handling of its input (raw IR once
// reached clang) then reads nothing of the server's or of other users'.
// NURL_SANDBOX picks the policy:
//   auto (default)  confine when the wrapper is installed and the kernel
//                   has Landlock; otherwise run the tool as before;
//   required        never run a build tool unconfined: without the
//                   wrapper or Landlock the build fails;
//   off             no wrapper.
// GET /health reports which one is in force (sandbox_status).
@ get_sandbox_bin → String { ^ ( env_var_or `NURL_SANDBOX_BIN` `/opt/nurl/build/nurl-sandbox` ) }

@ get_sandbox_mode → String { ^ ( env_var_or `NURL_SANDBOX` `auto` ) }

// The nesting limit nurlc compiles every request's source under: fixed,
// so neither a caller's flags nor anything else can raise it. nurlc
// defaults to 1000, far past hand-written code; a playground for trying
// the language needs much less. The bundled examples and the compiler
// test corpus, stdlib imports included, peak below 50.
@ get_playground_max_nesting → String { ^ ( env_var_or `NURL_PLAYGROUND_MAX_NESTING` `200` ) }

// Run a build tool under timeout(1) so a hanging compile can't hold a
// compile-gate permit forever. -k 5: SIGKILL 5s after the soft TERM.
// Falls back to a plain run where timeout(1) doesn't exist (bare local
// dev outside the container). `dir` is the request's build directory,
// the one place the tool may write; `` runs it outside the sandbox.
@ run_tool s dir s path ( Vec s ) args → !Output ProcessErr { ^ ( run_tool_in dir path args `` ) }

// run_tool with more variables in the tool's environment: the per-request
// import roots of a build that compiles files it wrote
// (`NURL_IMPORT_ROOTS=<toolchain>:<build dir>`) and the nesting limit,
// passed on through a script between here and nurlc.
@ run_tool_env s dir ( Vec s ) kvs s path ( Vec s ) args → !Output ProcessErr {
    : ( Vec s ) eargs ( vec_new [s] )
    : i nkv ( vec_len [s] kvs )
    : ~ i j 0
    ~ < j nkv { ?? ( vec_get [s] kvs j ) { T kv → ( vec_push [s] eargs kv ) F → {} } = j + j 1 }
    ( vec_push [s] eargs path )
    : i n ( vec_len [s] args )
    : ~ i k 0
    ~ < k n { ?? ( vec_get [s] args k ) { T a → ( vec_push [s] eargs a ) F → {} } = k + k 1 }
    ^ ( run_tool dir `/usr/bin/env` eargs )
}

// The import roots of a compile that may also read `dir` (a build
// directory it wrote sources into): the toolchain tree, then `dir`.
@ import_roots_kv s dir → String {
    : String kv ( string_from `NURL_IMPORT_ROOTS=` )
    : String wr ( get_work_root )
    ( string_push_str kv ( string_data wr ) )
    ( string_push_char kv 58 )
    ( string_push_str kv dir )
    ^ kv
}

@ __push_all ( Vec s ) dst ( Vec s ) src → v {
    : i n ( vec_len [s] src )
    : ~ i k 0
    ~ < k n { ?? ( vec_get [s] src k ) { T a → ( vec_push [s] dst a ) F → {} } = k + k 1 }
}

// `--<kind>=<path>` for nurl-sandbox's argv.
@ __sandbox_flag s kind s path → String {
    : String f ( string_from `--` )
    ( string_push_str f kind )
    ( string_push_char f 61 )
    ( string_push_str f path )
    ^ f
}

// Whether a build tool for `dir` runs under the wrapper (see Build sandbox).
@ sandbox_wraps s dir → b {
    ? == ( nurl_str_len dir ) 0 { ^ F } {}
    : String mode ( get_sandbox_mode )
    ? != 0 ( nurl_str_eq ( string_data mode ) `off` ) { ^ F } {}
    ? != 0 ( nurl_str_eq ( string_data mode ) `required` ) { ^ T } {}
    : String sb ( get_sandbox_bin )
    ^ ( file_exists ( string_data sb ) )
}

// What GET /health says about the build sandbox: `off`, `landlock <abi>`
// (confined), or why builds run unconfined — or fail, under `required`.
@ sandbox_status → String {
    : String mode ( get_sandbox_mode )
    ? != 0 ( nurl_str_eq ( string_data mode ) `off` ) { ^ ( string_from `off` ) } {}
    : b req != 0 ( nurl_str_eq ( string_data mode ) `required` )
    : String sb ( get_sandbox_bin )
    ? ! ( file_exists ( string_data sb ) ) {
        ? req { ^ ( string_from `required, but nurl-sandbox is not installed: builds fail` ) } {}
        ^ ( string_from `nurl-sandbox is not installed: builds run unconfined` )
    } {}
    : ( Vec s ) pa ( vec_new [s] )
    ( vec_push [s] pa `--probe` )
    : ~ String probe ( string_from `the probe did not run` )
    : !Output ProcessErr pr ( process_run ( string_data sb ) pa `` )
    ?? pr {
        T po → { = probe ( string_trim ( string_from ( output_stdout po ) ) ) }
        F _ → {}
    }
    ? ( string_starts_with probe `landlock ` ) { ^ probe } {}
    : String m ( string_from ? req `required, but Landlock is not available (` `Landlock is not available (` )
    ( string_push_str m ( string_data probe ) )
    ( string_push_str m ? req `): builds fail` `): builds run unconfined` )
    ^ m
}

// run_tool with `stdin` piped to the tool.
@ run_tool_in s dir s path ( Vec s ) args s stdin → !Output ProcessErr {
    : String secs ( env_var_or `NURL_COMPILE_TIMEOUT_SECS` `120` )
    ^ ( run_tool_timed dir ( string_data secs ) path args stdin )
}

// [timeout(1) after `secs`] [nurl-sandbox for `dir`] path args.
@ run_tool_timed s dir s secs s path ( Vec s ) args s stdin → !Output ProcessErr {
    : b wrap ( sandbox_wraps dir )
    // The wrapper's flags own their text until process_run returns.
    : ( Vec String ) owned ( vec_new [String] )
    : ( Vec s ) cmd ( vec_new [s] )
    : String sb ( get_sandbox_bin )
    ? wrap {
        : String mode ( get_sandbox_mode )
        ? != 0 ( nurl_str_eq ( string_data mode ) `required` ) { ( vec_push [s] cmd `--require` ) } {}
        // The build directory first: it becomes the tool's TMPDIR.
        ( vec_push [String] owned ( __sandbox_flag `rw` dir ) )
        : String zc ( env_var_or `ZIG_GLOBAL_CACHE_DIR` `` )
        ? > ( string_len zc ) 0 { ( vec_push [String] owned ( __sandbox_flag `rw` ( string_data zc ) ) ) } {}
        // A relocated qemu's firmware (__uk_smoke_boot passes it as -L).
        : String qs ( env_var_or `NURL_QEMU_SHARE` `` )
        ? > ( string_len qs ) 0 { ( vec_push [String] owned ( __sandbox_flag `ro` ( string_data qs ) ) ) } {}
        // The toolchain trees, wherever this deployment keeps them (the
        // image's are under /opt, which the wrapper reads by default),
        // and whatever else NURL_SANDBOX_RO names, ':'-separated.
        : String wr ( get_work_root )
        ( vec_push [String] owned ( __sandbox_flag `ro` ( string_data wr ) ) )
        : String sd ( get_stdlib_dir )
        ( vec_push [String] owned ( __sandbox_flag `ro` ( string_data sd ) ) )
        : String extra ( env_var_or `NURL_SANDBOX_RO` `` )
        : ( Vec String ) parts ( string_split extra `:` )
        : i np ( vec_len [String] parts )
        : ~ i k 0
        ~ < k np {
            ?? ( vec_get [String] parts k ) {
                T p → { ? > ( string_len p ) 0 { ( vec_push [String] owned ( __sandbox_flag `ro` ( string_data p ) ) ) } {} }
                F → {}
            }
            = k + k 1
        }
        : i no ( vec_len [String] owned )
        = k 0
        ~ < k no { ?? ( vec_get [String] owned k ) { T f → ( vec_push [s] cmd ( string_data f ) ) F → {} } = k + k 1 }
        ( vec_push [s] cmd `--` )
        ( vec_push [s] cmd path )
    } {}
    ( __push_all cmd args )
    : s prog ? wrap ( string_data sb ) path
    ? ! ( file_exists `/usr/bin/timeout` ) { ^ ( process_run prog cmd stdin ) } {}
    : ( Vec s ) targs ( vec_new [s] )
    ( vec_push [s] targs `-k` )
    ( vec_push [s] targs `5` )
    ( vec_push [s] targs secs )
    ( vec_push [s] targs prog )
    ( __push_all targs cmd )
    : !Output ProcessErr r ( process_run `/usr/bin/timeout` targs stdin )
    ^ r
}

// The nurlc command line for a request's source: the caller's allow-listed
// flags, then `--stdin <filename>`. nurlc reads the program from its stdin
// (run_nurlc) and knows it by the request's logical filename, so every
// diagnostic reads `main.nu:6:…` — the name the caller sent — and never
// the build directory it would otherwise have been written into. Nothing
// to write before compiling, nothing to rewrite after.
@ nurlc_stdin_args s filename s flags → ( Vec s ) {
    : ( Vec s ) args ( vec_new [s] )
    ( push_nurlc_flags args flags )
    ( vec_push [s] args `--stdin` )
    ( vec_push [s] args filename )
    ^ args
}

// nurlc on a request's source, in its build directory `dir`, under the
// playground's fixed nesting limit — ahead of the caller's flags, so
// nothing after it can raise it (and the flag allow-list admits none).
@ run_nurlc s dir ( Vec s ) args s source → !Output ProcessErr {
    : String nurlc ( get_nurlc_path )
    : String lim ( string_from `--max-nesting-fixed=` )
    : String n ( get_playground_max_nesting )
    ( string_push_str lim ( string_data n ) )
    : ( Vec s ) full ( vec_new [s] )
    ( vec_push [s] full ( string_data lim ) )
    ( __push_all full args )
    ^ ( run_tool_in dir ( string_data nurlc ) full source )
}

// A request's `filename` names files in its build directory (the .ll, the
// binary) and is the name its diagnostics carry, so it is one plain file
// name: 1–64 bytes of [A-Za-z0-9._-], not starting with '.' or '-'. It was
// joined to the build directory unchecked, so `../../x.nu` wrote the
// source, its IR and the binary outside it.
@ build_filename_ok s f → b {
    : ( Slice u ) fv ( slice_of_str f )
    : i n ( nurl_str_len f )
    ? | < n 1 > n 64 { ^ F } {}
    : i c0 ( slice_byte fv 0 )
    ? | == c0 46 == c0 45 { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte fv k )
        : b ok | | | | & >= c 97 <= c 122 & >= c 65 <= c 90 & >= c 48 <= c 57 == c 46 | == c 95 == c 45
        ? ! ok { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ bad_filename_response → HttpResponse {
    ^ ( response_text 400 `{"error":"filename must be one plain file name: 1-64 bytes of [A-Za-z0-9._-], not starting with '.' or '-' (e.g. main.nu). It is the name diagnostics report and the stem of the built artifacts."}\n` )
}

// Explicit cap on build request bodies (source or wasm IR). The HTTP
// layer already caps bodies at 10 MiB; this is the tighter, documented
// build-specific bound.
@ get_max_build_body → i {
    : String s ( env_var_or `NURL_MAX_BUILD_BODY` `8388608` )
    : i n ?? ( int_parse ( string_data s ) ) { T v → v F _ → 8388608 }
    ^ n
}

// Fixed-window per-IP rate limiter for compile routes. State is a boxed
// registry behind a module global (same shape as pptws' PptReg).
: RlReg {
    ( Vec String ) ips
    ( Vec i ) wins  // window start, epoch ms
    ( Vec i ) cnts
    Mutex lock
}
: ~ i g_rl_reg 0

unsafe @ __rl_reg → *RlReg { ^ # *RlReg g_rl_reg }

unsafe @ rl_install → v {
    : *RlReg reg # *RlReg ( nurl_alloc Z RlReg )
    = . reg ips ( vec_new [String] )
    = . reg wins ( vec_new [i] )
    = . reg cnts ( vec_new [i] )
    = . reg lock ( mutex_new )
    = g_rl_reg # i reg
}

// Two per-IP budgets: direct /build* posts are pure compile work (20/min
// is generous for a human, hostile for a farm); POST /mcp carries whole
// MCP sessions — dozens of LIGHT calls (initialize, tools/list,
// resources/read) around the occasional build — so it gets a wider
// window. Both share the compile semaphore, so concurrency stays bounded
// either way.
@ get_builds_per_min → i {
    : String s ( env_var_or `NURL_BUILDS_PER_MIN` `20` )
    : i n ?? ( int_parse ( string_data s ) ) { T v → v F _ → 20 }
    ^ ? > n 0 n 1
}

@ get_mcp_per_min → i {
    : String s ( env_var_or `NURL_MCP_PER_MIN` `120` )
    : i n ?? ( int_parse ( string_data s ) ) { T v → v F _ → 120 }
    ^ ? > n 0 n 1
}

// Client IP for rate-limiting. The playground fronts through Cloudflare,
// which sets CF-Connecting-IP; a direct/local deployment falls back to
// X-Forwarded-For, else one shared "direct" bucket.
@ __client_ip HttpRequest req → String {
    ?? ( header_get . req headers `cf-connecting-ip` ) { T v → { ^ v } F → {} }
    ?? ( header_get . req headers `x-forwarded-for` ) { T v → { ^ v } F → {} }
    ^ ( string_from `direct` )
}

// True when `key` (a class-prefixed client IP, e.g. "b:1.2.3.4") is
// within its per-minute budget — and count the request. One coarse lock;
// the section is a short vector scan.
unsafe @ rl_allow s key i limit → b {
    ? == g_rl_reg 0 { ^ T } {}
    : *RlReg reg ( __rl_reg )
    : i now ( now_ms )
    ( mutex_lock . reg lock )
    // Safety valve: an attacker cycling source IPs would otherwise grow
    // the table without bound. Reset wholesale past 4096 distinct IPs —
    // crude, but bounded memory beats precise bookkeeping here.
    ? > ( vec_len [String] . reg ips ) 4096 {
        ( vec_clear [String] . reg ips )
        ( vec_clear [i] . reg wins )
        ( vec_clear [i] . reg cnts )
    } {}
    : i n ( vec_len [String] . reg ips )
    : ~ i idx -1
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] . reg ips k ) {
            T s2 → { ? != 0 ( nurl_str_eq ( string_data s2 ) key ) { = idx k } {} }
            F → {}
        }
        = k + k 1
    }
    : ~ b ok T
    ? < idx 0 {
        ( vec_push [String] . reg ips ( string_from key ) )
        ( vec_push [i] . reg wins now )
        ( vec_push [i] . reg cnts 1 )
    } {
        : i win ?? ( vec_get [i] . reg wins idx ) { T v → v F → 0 }
        : i cnt ?? ( vec_get [i] . reg cnts idx ) { T v → v F → 0 }
        ? > - now win 60000 {
            ( vec_set [i] . reg wins idx now )
            ( vec_set [i] . reg cnts idx 1 )
        } {
            ( vec_set [i] . reg cnts idx + cnt 1 )
            ? >= cnt limit { = ok F } {}
        }
    }
    ( mutex_unlock . reg lock )
    ^ ok
}

// GC the build-output dir: build ids start with their epoch-ms stamp
// (create_build_id), so age falls straight out of the name — no stat
// needed. Sweeps entries older than the TTL, then trims to the count
// cap oldest-first. Entries without a leading ms stamp are left alone.
@ __build_dir_ms s name → i {
    : ( Slice u ) name_v ( slice_of_str name )
    : ~ i v 0
    : ~ i k 0
    : i n ( nurl_str_len name )
    ~ < k n {
        : i c ( slice_byte name_v k )
        ? & >= c 48 <= c 57 { = v + * v 10 - c 48 = k + k 1 } { = k n }
    }
    ^ v
}

@ sweep_output_dir → v {
    : String ttl_s ( env_var_or `NURL_OUTPUT_TTL_SECS` `3600` )
    : i ttl_ms * ?? ( int_parse ( string_data ttl_s ) ) { T v → v F _ → 3600 } 1000
    : String max_s ( env_var_or `NURL_OUTPUT_MAX_BUILDS` `512` )
    : i max_builds ?? ( int_parse ( string_data max_s ) ) { T v → v F _ → 512 }
    : i now ( now_ms )
    : String od ( get_output_dir )
    : !( Vec String ) IoErr dr ( dir_list ( string_data od ) )
    ?? dr {
        T files → {
            // Pass 1: TTL. Collect survivors' stamps for the quota pass.
            : ~ ( Vec i ) alive_ms ( vec_new [i] )
            : i n ( vec_len [String] files )
            : ~ i k 0
            ~ < k n {
                ?? ( vec_get [String] files k ) {
                    T f → {
                        : i ms ( __build_dir_ms ( string_data f ) )
                        ? > ms 0 {
                            ? > - now ms ttl_ms {
                                : String p ( path_join ( string_data od ) ( string_data f ) )
                                ?? ( dir_remove_all ( string_data p ) ) { T _ → {} F _ → {} }
                            } { ( vec_push [i] alive_ms ms ) }
                        } {}
                    }
                    F → {}
                }
                = k + k 1
            }
            // Pass 2: count cap — drop oldest survivors until under it.
            : ~ i alive ( vec_len [i] alive_ms )
            ~ > alive max_builds {
                : ~ i oldest 9223372036854775807
                : ~ i j 0
                ~ < j alive { ?? ( vec_get [i] alive_ms j ) { T v → { ? < v oldest { = oldest v } {} } F → {} } = j + j 1 }
                : ~ i m 0
                ~ < m ( vec_len [String] files ) {
                    ?? ( vec_get [String] files m ) {
                        T f → {
                            ? == ( __build_dir_ms ( string_data f ) ) oldest {
                                : String p ( path_join ( string_data od ) ( string_data f ) )
                                ?? ( dir_remove_all ( string_data p ) ) { T _ → {} F _ → {} }
                            } {}
                        }
                        F → {}
                    }
                    = m + m 1
                }
                // Drop the swept stamp from alive_ms.
                : ( Vec i ) rest ( vec_new [i] )
                : ~ i q 0
                ~ < q alive { ?? ( vec_get [i] alive_ms q ) { T v → { ? != v oldest { ( vec_push [i] rest v ) } {} } F → {} } = q + q 1 }
                = alive_ms rest
                = alive ( vec_len [i] alive_ms )
            }
        }
        F _ → {}
    }
}

@ list_stdlib_modules → Json {
    : String sdir ( get_stdlib_dir )
    : !( Vec String ) IoErr dr ( dir_list ( string_data sdir ) )
    : Json arr ( json_arr_new )
    ?? dr {
        T files → {
            : ~ i i 0 ~ < i ( vec_len [String] files ) {
                ?? ( vec_get [String] files i ) { T f → {
                        ? ( string_ends_with f `.nu` ) { ( json_arr_push arr ( json_str_lit ( string_data f ) ) ) } {}
                        : String sub ( path_join ( string_data sdir ) ( string_data f ) )
                        ? ( file_exists ( string_data sub ) ) {
                            : !( Vec String ) IoErr dr2 ( dir_list ( string_data sub ) )
                            ?? dr2 { T files2 → {
                                    : ~ i j 0 ~ < j ( vec_len [String] files2 ) {
                                        ?? ( vec_get [String] files2 j ) { T f2 → {
                                                ? ( string_ends_with f2 `.nu` ) {
                                                    : String rel ( path_join ( string_data f ) ( string_data f2 ) )
                                                    ( json_arr_push arr ( json_str_lit ( string_data rel ) ) )
                                                } {}
                                            } F → {} } = j + j 1
                                    }
                                } F _ → {} }
                        } {}
                    } F → {} } = i + i 1
            }
        } F _ → {}
    }
    ^ arr
}

// ── IR Shimming for WASM ─────────────────────────────────────────────
//
// The wasm32-wasi IR rewrite (rename `@main`, libc width-shims, POSIX
// stubs, env-import marking) lives in packages/wasmbuilder/src/wasi_ir.nu
// and is imported above — one rewriter for the local wasmbuilder CLI and
// this service. This file used to carry its own fork of that logic; the
// copies drifted (the fork predated the vararg `...` drop in
// `__wb_ir_decl_params`, so any program whose IR declares a vararg libc
// symbol — `open` via stdlib/core/io.nu, `fcntl`, `printf` — emitted the
// illegal `... %aN` in a define and failed to link). Fix it once, in the
// package.

// ── Shared logic ─────────────────────────────────────────────────────

@ get_common_json Json root s key s default → s {
    : ?Json opt ( json_obj_get root key )
    ?? opt { T j → { ^ ( json_str_data j ) } F _ → { ^ default } }
}

@ get_common_bool Json root s key b default → b {
    : ?Json opt ( json_obj_get root key )
    ?? opt { T j → { ^ ( json_bool_val j ) } F _ → { ^ default } }
}

@ json_str_or_null s str → Json {
    ? == ( nurl_str_len str ) 0 { ^ ( json_null ) } { ^ ( json_str_lit str ) }
}

// ── Build-response helpers (shared by /build*, mirrors api/'s shape) ──

// The server's public base URL from the environment: NURL_PUBLIC_URL
// first, then NURL_API_URL (the name the playground deployment already
// exports). Trailing '/' trimmed; "" when neither is set — callers then
// fall back to relative URLs (fine for same-host browser use) or to the
// request's forwarded scheme + Host.
@ __public_base_url → String {
    : ~ String env ( env_var_or `NURL_PUBLIC_URL` `` )
    ? == ( string_len env ) 0 {
        = env ( env_var_or `NURL_API_URL` `` )
    } {}
    : i n ( string_len env )
    ? & > n 0 ( string_ends_with env `/` ) {
        : String trimmed ( string_substr env 0 - n 1 )
        ^ trimmed
    } {}
    ^ env
}

// Build the standard { name, bytes, download_url, token } artifact object.
// `token` is `<build_id>/<name>` — the same opaque identifier used by the
// /download/<build_id>/<name> route, exposed separately so clients can
// reconstruct the URL without re-parsing it (matches api/'s BuildArtifact).
@ make_artifact_json s name i bytes s build_id → Json {
    : Json o ( json_obj_new )
    ( json_obj_set o `name` ( json_str_lit name ) )
    ( json_obj_set o `bytes` ( json_int bytes ) )
    : String token ( string_with_cap 64 )
    ( string_push_str token build_id )
    ( string_push_str token `/` )
    ( string_push_str token name )
    // Absolute when the deployment exports its public URL — an MCP
    // caller on another machine cannot guess the host from a bare path.
    : String base ( __public_base_url )
    : String url ( string_with_cap 96 )
    ( string_push_str url ( string_data base ) )
    ( string_push_str url `/download/` )
    ( string_push_str url ( string_data token ) )
    ( json_obj_set o `download_url` ( json_str_lit ( string_data url ) ) )
    ( json_obj_set o `token` ( json_str_lit ( string_data token ) ) )
    ^ o
}

// Concatenate nurlc + clang stderr blobs into one combined log, mirror
// of Python's `"\n".join(s for s in stderr_log if s).strip()`. Returns
// an owned String — caller frees.
@ combine_stderr s a s b → String {
    : i la ( nurl_str_len a )
    : i lb ( nurl_str_len b )
    : String out ( string_with_cap + + la lb 2 )
    ? > la 0 { ( string_push_str out a ) } {}
    ? & > la 0 > lb 0 { ( string_push_char out 10 ) } {}
    ? > lb 0 { ( string_push_str out b ) } {}
    // No post-trim: nurlc/clang stderr blobs are already line-terminated
    // and the playground's <pre> rendering tolerates the trailing newline.
    // Trimming inline triggered a double-free against the explicit `out`
    // free + compiler auto-drop on the trimmed-branch return path.
    ^ out
}

// Parse nurlc's stderr into a Json array of structured diagnostics,
// `{ "file", "line", "col", "severity", "message" }` — plus `fix`
// `{ "insert_line", "text" }` when the cure is one line to add (a missing
// `$` import) — one per line of
// either shape nurlc writes:
//
//   file:line:col: severity: message   the front end, the lint and the
//                                      borrow checker (anchored at the
//                                      statement it describes)
//   file:line: severity: message       the deferred checks that know only
//                                      a line (die_at): `col` is null,
//                                      never a guess
//
// Leading blanks are skipped (the unikernel build indents the compiler's
// output under its own header). A diagnostic's source echo is never read
// as a diagnostic, whatever the source text (see the loop). Carets and the
// unlocated summary lines ("error: aborting …") match neither shape. Every class of
// diagnostic lands here, so `nurlc_errors: []` beside status=error can
// only mean a failure that is not the program's (a crashed tool), never
// an error the parser did not recognise.
@ parse_nurlc_diagnostics s blob → Json {
    : ( Slice u ) bv ( slice_of_str blob )
    : Json arr ( json_arr_new )
    : i n ( nurl_str_len blob )
    : ~ i lo 0
    ~ < lo n {
        : i eol ( __diag_eol bv lo n )
        // nurlc follows a diagnostic's source echo with exactly one caret
        // line, and an echoed line of `^` is caret-shaped too. So in a run
        // of caret-shaped lines the last is a caret and the rest pair off
        // backwards from it: a line is an echo exactly when an odd run
        // follows it. An echo is display text, never a diagnostic, whatever
        // the source reads like; a header-only diagnostic (a lint warning)
        // is followed by no caret and keeps the next one.
        : ~ b echo F
        : ~ i p + eol 1
        ~ < p n {
            : i pe ( __diag_eol bv p n )
            ? ( __diag_is_caret bv p pe ) { = echo ! echo = p + pe 1 } { = p n }
        }
        ? echo {} { ( __diag_push_line arr blob bv lo eol ) }
        = lo + eol 1
    }
    ^ arr
}

// The end of the line that starts at `lo`: its '\n', or `n`.
@ __diag_eol ( Slice u ) bv i lo i n → i {
    : ~ i e lo
    ~ & < e n != ( slice_byte bv e ) 10 { = e + e 1 }
    ^ e
}

// The first ':' in [a, b), or -1.
@ __diag_colon ( Slice u ) bv i a i b → i {
    : ~ i k a
    ~ < k b {
        ? == ( slice_byte bv k ) 58 { ^ k } {}
        = k + k 1
    }
    ^ - 0 1
}

// The decimal number spelled by [a, b), or -1 when the span is empty or
// holds anything but digits.
@ __diag_uint ( Slice u ) bv i a i b → i {
    ? >= a b { ^ - 0 1 } {}
    : ~ i v 0
    : ~ i k a
    ~ < k b {
        : i c ( slice_byte bv k )
        ? | < c 48 > c 57 { ^ - 0 1 } {}
        = v + * v 10 - c 48
        = k + k 1
    }
    ^ v
}

// The first byte at or after `k` in [k, b) that is not a blank.
@ __diag_skip_blank ( Slice u ) bv i k i b → i {
    : ~ i j k
    ~ & < j b | == ( slice_byte bv j ) 32 == ( slice_byte bv j ) 9 { = j + j 1 }
    ^ j
}

// The end (one past the closing backtick) of the import line '$ `path`'
// starting at byte `from` of `msg`, or -1 when no such line starts there.
@ __diag_import_end s msg i from → i {
    : ( Slice u ) mv ( slice_of_str msg )
    : i n ( nurl_str_len msg )
    ? | > + from 3 n | != ( slice_byte mv from ) 36 | != ( slice_byte mv + from 1 ) 32 != ( slice_byte mv + from 2 ) 96 { ^ - 0 1 } {}
    : ~ i k + from 3
    ~ & < k n != ( slice_byte mv k ) 96 { = k + k 1 }
    ? | >= k n == k + from 3 { ^ - 0 1 } {}
    // The line ends the message (nurlc writes it last), followed at most by
    // the instantiation context nurlc appends (' [in …]'): a cue and a '$'
    // line inside other text, such as source the quote diagnostic echoes,
    // are no fix.
    : ~ i t ( __diag_skip_ws mv + k 1 n )
    ? & & < + t 4 n == ( slice_byte mv t ) 91 & == ( slice_byte mv + t 1 ) 105 & == ( slice_byte mv + t 2 ) 110 == ( slice_byte mv + t 3 ) 32 {
        : ~ i e n
        ~ & > e t ( __diag_is_ws ( slice_byte mv - e 1 ) ) { = e - e 1 }
        ? | <= e t != ( slice_byte mv - e 1 ) 93 { ^ - 0 1 } {}
        = t n
    } {}
    ? < t n { ^ - 0 1 } {}
    ^ + k 1
}

// A space, tab or CR.
@ __diag_is_ws i c → b {
    ^ | | == c 32 == c 9 == c 13
}

// The first byte at or after `k` (below `n`) that is no space, tab or CR.
@ __diag_skip_ws ( Slice u ) mv i k i n → i {
    : ~ i t k
    ~ & < t n ( __diag_is_ws ( slice_byte mv t ) ) { = t + t 1 }
    ^ t
}

// Is [a, b) a caret line: blanks, one '^', then blanks?
@ __diag_is_caret ( Slice u ) bv i a i b → b {
    : ~ i k ( __diag_skip_ws bv a b )
    ? | >= k b != ( slice_byte bv k ) 94 { ^ F } {}
    ^ == ( __diag_skip_ws bv + k 1 b ) b
}

// Line [lo, eol) of `blob` as one diagnostic, appended to `arr` when it
// has one of the two located shapes.
@ __diag_push_line Json arr s blob ( Slice u ) bv i lo i eol → v {
    : i a ( __diag_skip_blank bv lo eol )
    : i c1 ( __diag_colon bv a eol )
    ? <= c1 a { ^ } {}
    : i c2 ( __diag_colon bv + c1 1 eol )
    ? < c2 0 { ^ } {}
    : i line ( __diag_uint bv + c1 1 c2 )
    ? < line 1 { ^ } {}
    : ~ i col - 0 1
    : ~ i rest + c2 1
    : i c3 ( __diag_colon bv rest eol )
    ? > c3 0 {
        : i cv ( __diag_uint bv rest c3 )
        ? > cv 0 { = col cv = rest + c3 1 } {}
    } {}
    = rest ( __diag_skip_blank bv rest eol )
    : i c4 ( __diag_colon bv rest eol )
    ? < c4 0 { ^ } {}
    : s sev ( nurl_str_slice blob rest - c4 rest )
    ? ! | | != 0 ( nurl_str_eq sev `error` ) != 0 ( nurl_str_eq sev `warning` ) != 0 ( nurl_str_eq sev `note` ) { ^ } {}
    : i m ( __diag_skip_blank bv + c4 1 eol )
    : Json o ( json_obj_new )
    ( json_obj_set o `file` ( json_str_lit ( nurl_str_slice blob a - c1 a ) ) )
    ( json_obj_set o `line` ( json_int line ) )
    ? < col 0 { ( json_obj_set o `col` ( json_null ) ) } { ( json_obj_set o `col` ( json_int col ) ) }
    ( json_obj_set o `severity` ( json_str_lit sev ) )
    : s msg ( nurl_str_slice blob m - eol m )
    ( json_obj_set o `message` ( json_str_lit msg ) )
    // A missing import names its cure as the exact line to add; hand it
    // over as an edit too, so a client applies it without parsing prose.
    // The edit is the import line alone — '$ ', a backtick, the path, the
    // closing backtick — never the text after it; a message without that
    // shape after the cue carries no fix.
    : s cue `add this line at the top of the file:  `
    : i fx ( nurl_str_find msg cue )
    ? >= fx 0 {
        : i from + fx ( nurl_str_len cue )
        : i end ( __diag_import_end msg from )
        ? > end from {
            : Json fix ( json_obj_new )
            ( json_obj_set fix `insert_line` ( json_int 1 ) )
            ( json_obj_set fix `text` ( json_str_lit ( nurl_str_slice msg from - end from ) ) )
            ( json_obj_set o `fix` fix )
        } {}
    } {}
    ( json_arr_push arr o )
}

// Stamp the shared BuildResponse fields onto `res`. Caller owns `res`.
//
// Every byte of compiler output appears ONCE: `stderr` is the build's
// whole log, every stage in order (nurlc, then the C/link toolchain), and
// `nurlc_errors` is nurlc's part of it parsed. Which stage failed is
// `nurlc_returncode` / `clang_returncode`. The per-stage copies this
// response used to carry beside the combined log (`nurlc_stderr`,
// `clang_stderr`, `clang_stdout`) doubled what an agent pays for every
// failed build and said nothing the log does not.
//
// `ll_artifact` / `binary_artifact` are emitted as `null` here so every
// response has the same key set; success paths overwrite them via
// `json_obj_set` (which replaces in-place) after this call returns.
@ stamp_build_response Json res s status s message s filename
b uses_canvas
i nurlc_rc s nurlc_stderr i nurlc_stdout_bytes
i clang_rc s build_stdout s build_stderr → v {
    ( json_obj_set res `status` ( json_str_lit status ) )
    ( json_obj_set res `message` ( json_str_lit message ) )
    ( json_obj_set res `filename` ( json_str_lit filename ) )
    ( json_obj_set res `uses_canvas` ( json_bool uses_canvas ) )
    ( json_obj_set res `nurlc_returncode` ( json_int nurlc_rc ) )
    ( json_obj_set res `nurlc_stdout_bytes` ( json_int nurlc_stdout_bytes ) )
    // clang_rc == -1 is the "clang never ran" sentinel — emit null to match
    // api/'s `clang_returncode: int | None` shape.
    ? == clang_rc - 0 1
    { ( json_obj_set res `clang_returncode` ( json_null ) ) }
    { ( json_obj_set res `clang_returncode` ( json_int clang_rc ) ) }
    ( json_obj_set res `stdout` ( json_str_or_null build_stdout ) )
    ( json_obj_set res `stderr` ( json_str_or_null build_stderr ) )
    ( json_obj_set res `nurlc_errors` ( parse_nurlc_diagnostics nurlc_stderr ) )
    ( json_obj_set res `ll_artifact` ( json_null ) )
    ( json_obj_set res `binary_artifact` ( json_null ) )
}

// Append the native-build runtime libs to the clang command. Matches
// what nurl.sh produces locally so a /build link succeeds against the
// committed stdlib/runtime.native.o (FFI-rich: libcurl + openssl +
// sqlite3 + libpq + zlib).
//
// `-Wl,--as-needed` MUST precede the `-l` flags: it makes the linker
// keep a DT_NEEDED entry only for a library the program actually
// references a symbol from — without it every downloaded binary carried
// hard deps on libpq/libsqlite3/libcurl/… and failed to LOAD on any box
// missing one of them (`error while loading shared libraries:
// libpq.so.5`), even for a hello world. Same flag, same position, as
// nurl.sh's local link line.
@ push_native_runtime_libs ( Vec s ) args → v {
    ( vec_push [s] args `-Wl,--as-needed` )
    ( vec_push [s] args `-lm` )
    ( vec_push [s] args `-lpthread` )
    ( vec_push [s] args `-lcurl` )
    ( vec_push [s] args `-lssl` )
    ( vec_push [s] args `-lcrypto` )
    ( vec_push [s] args `-lsqlite3` )
    ( vec_push [s] args `-lpq` )
    ( vec_push [s] args `-lz` )
}

// Build a 200 OK JSON response for the nurlc-failed-before-link path.
// Mirrors api/'s behaviour (status=error, returncode != 0, structured
// nurlc_errors[]) so the playground's BUILD FAILED renderer works
// uniformly across success + failure + partial-failure cases.
//
// String/Json bindings are auto-dropped at scope exit — do NOT add
// explicit string_free / json_free for `combined`, `res`, `body`
// here (the compiler emits both, double-freeing).
@ nurlc_failure_response s filename i nurlc_rc s nurlc_stderr i nurlc_stdout_bytes → HttpResponse {
    : Json res ( json_obj_new )
    ( stamp_build_response res
    `error` `nurlc failed` filename F
    nurlc_rc nurlc_stderr nurlc_stdout_bytes
    - 0 1 `` nurlc_stderr )
    : String body ( json_stringify res )
    : HttpResponse hr ( response_text 200 ( string_data body ) )
    ( response_set_header hr `Content-Type` `application/json` )
    ^ hr
}

// Detect a native-only library dependency that the WebAssembly / Windows
// cross-builds can't satisfy (those targets don't ship the library), so we
// can report a clear message instead of the raw linker wall of undefined
// symbols (e.g. `undefined symbol: PQexec`). Returns a human description of
// the library, or empty if the source needs none. Keyed off the stdlib
// import path — the reliable signal.
@ native_only_dep s source → s {
    ? >= ( nurl_str_find source `stdlib/ext/postgres.nu` ) 0
    { ^ `the PostgreSQL client (libpq, via stdlib/ext/postgres.nu)` } {}
    ^ ``
}

// A clean "BUILD FAILED" JSON response for a program whose native-only
// dependency has no build on `target` ("WebAssembly" / "Windows"). Renders
// through the playground's normal failure path (status=error, message +
// stderr), not a scary linker dump.
@ unsupported_target_response s filename s libdesc s target → HttpResponse {
    : String msg ( string_from `This program uses ` )
    ( string_push_str msg libdesc )
    ( string_push_str msg `, which has no ` )
    ( string_push_str msg target )
    ( string_push_str msg ` build — only the Native (Linux) target can link it. Switch to the Native target to build and run this example.` )
    : Json res ( json_obj_new )
    ( stamp_build_response res `error` ( string_data msg ) filename F
    0 `` 0 - 0 1 `` `` )
    : String body ( json_stringify res )
    : HttpResponse hr ( response_text 200 ( string_data body ) )
    ( response_set_header hr `Content-Type` `application/json` )
    ^ hr
}

@ get_body_str HttpRequest req → String {
    : i blen ( vec_len [u] . req body )
    : String body_str ( string_with_cap + blen 1 )
    : ~ i bi 0 ~ < bi blen { : ?u co ( vec_get [u] . req body bi ) ?? co { T c → { ( string_push_char body_str c ) } F → {} } = bi + bi 1 } ( _string_seal body_str )
    ^ body_str
}

// ── Build handler (Native Linux) ─────────────────────────────────────

@ h_build HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] POST /build\n` )
    : String body_str ( get_body_str req )
    : !Json JsonError root_res ( json_parse ( string_data body_str ) )
    ?? root_res {
        T root → {
            : s source ( get_common_json root `source` `` )
            ? == ( nurl_str_len source ) 0 { ^ ( response_text 400 `{"error":"source is required"}\n` ) } {}
            : s filename ( get_common_json root `filename` `main.nu` )
            ? ! ( build_filename_ok filename ) { ^ ( bad_filename_response ) } {}
            : s opt ( get_common_json root `opt` `-O2` )
            : s opt_lit ( opt_literal opt )
            ? == ( nurl_str_len opt_lit ) 0 { ^ ( bad_opt_response opt ) } {}
            // Caller-selectable compiler flags (allow-listed). Validated
            // here, at the top, so a bad one is a 400 rather than a build
            // that quietly did not do what was asked.
            : s __flags ( get_common_json root `flags` `` )
            : String __badf ( bad_nurlc_flag __flags )
            ? != 0 ( string_len __badf )
            {
                ^ ( bad_flag_response __badf ) } {}

            : String build_id ( create_build_id )
            : String build_dir ( path_join ( string_data ( get_output_dir ) ) ( string_data build_id ) )

            : !v IoErr dr ( dir_create ( string_data build_dir ) )
            ?? dr {
                T _ → {
                    : ~ String bin_name ( string_from filename )
                    ? ( string_ends_with bin_name `.nu` ) { : String tmp ( string_substr bin_name 0 - ( string_len bin_name ) 3 ) = bin_name tmp } {}
                    : String ll_name ( string_from ( string_data bin_name ) ) ( string_push_str ll_name `.ll` )
                    : String ll_path ( path_join ( string_data build_dir ) ( string_data ll_name ) )
                    : String bin_path ( path_join ( string_data build_dir ) ( string_data bin_name ) )

                    : b uses_canvas >= ( nurl_str_find source `stdlib/ext/canvas.nu` ) 0

                    : ( Vec s ) nurlc_args ( nurlc_stdin_args filename __flags )
                    : !Output ProcessErr nurlc_res ( run_nurlc ( string_data build_dir ) nurlc_args source )

                    ?? nurlc_res {
                        T n_out → {
                            : i n_rc ( output_exit_code n_out )
                            ? ( output_success n_out ) {
                                ( write_file ( string_data ll_path ) ( output_stdout n_out ) )
                                : ( Vec s ) clang_args ( vec_new [s] )
                                ( vec_push [s] clang_args opt_lit )
                                ( vec_push [s] clang_args `-Wno-override-module` )
                                ( vec_push [s] clang_args ( string_data ll_path ) )
                                : String runtime_o ( path_join ( string_data ( get_stdlib_dir ) ) `runtime.native.o` )
                                ( vec_push [s] clang_args ( string_data runtime_o ) )
                                ( vec_push [s] clang_args `-o` )
                                ( vec_push [s] clang_args ( string_data bin_path ) )
                                ( push_native_runtime_libs clang_args )

                                : !Output ProcessErr clang_res ( run_tool ( string_data build_dir ) `clang` clang_args )

                                ?? clang_res {
                                    T c_out → {
                                        : i c_rc ( output_exit_code c_out )
                                        : i n_so_bytes ( nurl_str_len ( output_stdout n_out ) )
                                        : s c_so ( output_stdout c_out )
                                        : s c_se ( output_stderr c_out )
                                        : s n_se ( output_stderr n_out )
                                        : String combined_stderr ( combine_stderr n_se c_se )

                                        : Json res ( json_obj_new )
                                        ( stamp_build_response res
                                        ? == c_rc 0 `ok` `error`
                                        ? == c_rc 0 `compiled nurl → native binary` `build failed (see stderr)`
                                        filename uses_canvas
                                        n_rc n_se n_so_bytes
                                        c_rc c_so ( string_data combined_stderr ) )

                                        ? == c_rc 0 {
                                            : !i IoErr ll_sz ( file_size ( string_data ll_path ) )
                                            : !i IoErr bn_sz ( file_size ( string_data bin_path ) )
                                            ( json_obj_set res `ll_artifact`
                                            ( make_artifact_json ( string_data ll_name )
                                            ?? ll_sz { T s → s F _ → 0 } ( string_data build_id ) ) )
                                            ( json_obj_set res `binary_artifact`
                                            ( make_artifact_json ( string_data bin_name )
                                            ?? bn_sz { T s → s F _ → 0 } ( string_data build_id ) ) )
                                            // Compile-and-run in one call, when the
                                            // operator has enabled it. Refusing loudly
                                            // beats ignoring the flag: a caller that
                                            // asked to run and got only a build would
                                            // read the silence as "it printed nothing".
                                            ? ( get_common_bool root `run` F ) {
                                                ? ( run_allowed ) {
                                                    ( __run_built_binary res ( string_data bin_path ) )
                                                } {
                                                    : Json rj ( json_obj_new )
                                                    ( json_obj_set rj `error` ( json_str_lit `running built programs is disabled on this server - it is unsandboxed code execution against the container's filesystem, network and environment. Set NURL_ALLOW_RUN=1 to enable it, or use build_unikernel, which boots the program under QEMU with no network and a time cap.` ) )
                                                    ( json_obj_set res `run` rj )
                                                } }
                                            {}
                                        } {}

                                        : String body ( json_stringify res )
                                        : HttpResponse hr ( response_text 200 ( string_data body ) )
                                        ( response_set_header hr `Content-Type` `application/json` )

                                        ^ hr
                                    }
                                    F ce → { ^ ( response_text 500 `{"error":"clang process failed"}\n` ) }
                                }
                            } {
                                : HttpResponse hr_err ( nurlc_failure_response filename ( output_exit_code n_out ) ( output_stderr n_out ) ( nurl_str_len ( output_stdout n_out ) ) )
                                ^ hr_err
                            }
                        }
                        F _ → { ^ ( response_text 500 `{"error":"nurlc failed"}\n` ) }
                    }
                }
                F _ → { ^ ( response_text 500 `{"error":"could not create build dir"}\n` ) }
            }
        }
        F err → { ^ ( response_text 400 `{"error":"invalid json"}\n` ) }
    }
}

// ── Build handler (WASM) ─────────────────────────────────────────────

@ h_build_wasm HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] POST /build_wasm\n` )
    : String body_str ( get_body_str req )
    : !Json JsonError root_res ( json_parse ( string_data body_str ) )
    ?? root_res {
        T root → {
            : s source ( get_common_json root `source` `` )
            ? == ( nurl_str_len source ) 0 { ^ ( response_text 400 `{"error":"source is required"}\n` ) } {}
            : s filename ( get_common_json root `filename` `main.nu` )
            ? ! ( build_filename_ok filename ) { ^ ( bad_filename_response ) } {}
            // Native-only dependency (e.g. libpq) → no wasm build; report
            // cleanly instead of dumping the wasm-ld undefined-symbol wall.
            : s __wasm_nodep ( native_only_dep source )
            ? != 0 ( nurl_str_len __wasm_nodep )
            {
                ^ ( unsupported_target_response filename __wasm_nodep `WebAssembly` ) } {}
            // Caller-selectable compiler flags (allow-listed). Validated
            // here, at the top, so a bad one is a 400 rather than a build
            // that quietly did not do what was asked.
            : s __flags ( get_common_json root `flags` `` )
            : String __badf ( bad_nurlc_flag __flags )
            ? != 0 ( string_len __badf )
            {
                ^ ( bad_flag_response __badf ) } {}
            : b emit_ll ( get_common_bool root `emit_ll` F )
            // links_only:true (the MCP tool sets it) omits the inline
            // wasm_base64 payload and the inline llvm_ir blob — the caller
            // fetches them via wasm_artifact / ll_artifact download URLs
            // instead of paying for a base64 copy in the response (and in
            // the model's context, when the caller is an LLM). The
            // playground keeps the default inline path.
            : b links_only ( get_common_bool root `links_only` F )
            // /build_wasm opt level — defaults to -O1 (was -O2). On serde_demo /
            // claude_chat / json_basic the -O2 link step accounted for 14-24 s of
            // the perceived "playground feels slow"; -O1 produces ~5-15% larger
            // .wasm but cuts compile time roughly in half. Caller can still
            // explicitly request `-O2` or `-Oz` via the JSON `opt` field.
            : s opt ( get_common_json root `opt` `-O1` )
            : s opt_lit ( opt_literal opt )
            ? == ( nurl_str_len opt_lit ) 0 { ^ ( bad_opt_response opt ) } {}

            : String build_id ( create_build_id )
            : String build_dir ( path_join ( string_data ( get_output_dir ) ) ( string_data build_id ) )

            : !v IoErr dr ( dir_create ( string_data build_dir ) )
            ?? dr {
                T _ → {
                    : ~ String bin_name ( string_from filename )
                    ? ( string_ends_with bin_name `.nu` ) { : String tmp ( string_substr bin_name 0 - ( string_len bin_name ) 3 ) = bin_name tmp } {}
                    : String ll_name ( string_from ( string_data bin_name ) ) ( string_push_str ll_name `.ll` )
                    : String wasm_name ( string_from ( string_data bin_name ) ) ( string_push_str wasm_name `.wasm` )

                    : String ll_path ( path_join ( string_data build_dir ) ( string_data ll_name ) )
                    : ~ String wasm_path ( path_join ( string_data build_dir ) ( string_data wasm_name ) )

                    : b uses_canvas >= ( nurl_str_find source `stdlib/ext/canvas.nu` ) 0
                    : b uses_audio >= ( nurl_str_find source `stdlib/ext/audio.nu` ) 0

                    // --ffi-host-imports: external `&`-FFI libraries (e.g. the
                    // GPU package's cuda/nvrtc symbols) are resolved as wasm
                    // IMPORTS by the host runtime, not linked natively — so the
                    // native build-time sentinel gate must be skipped here.
                    // The IR always comes from nurlc on the uploaded source.
                    // A caller-supplied `ir` field used to go to clang as is,
                    // past every check nurlc and the flag allow-list make: raw
                    // IR can tell the assembler and linker to pull in files
                    // the server can read. A request's `ir` is ignored.
                    : ~ String ir ( string_new )
                    : ~ String n_se_s ( string_new )
                    : ~ i n_rc 0
                    : ~ b nok F
                    : ~ b proc_ok T
                    // --no-cpu-dispatch: the `simd` prefix expands to an
                    // x86-64-v3 clone, and nurlc emits no target triple
                    // to tell clang this module is bound for wasm32 —
                    // left on, every marked function draws one "not a
                    // recognized feature for this target" line per
                    // feature.
                    : ( Vec s ) nurlc_args ( nurlc_stdin_args filename __flags ) ( vec_push [s] nurlc_args `--ffi-host-imports` ) ( vec_push [s] nurlc_args `--no-cpu-dispatch` )
                    : !Output ProcessErr nurlc_res ( run_nurlc ( string_data build_dir ) nurlc_args source )
                    ?? nurlc_res {
                        T n_out → {
                            = n_rc ( output_exit_code n_out )
                            = nok ( output_success n_out )
                            = n_se_s ( string_from ( output_stderr n_out ) )
                            ? nok { = ir ( string_from ( output_stdout n_out ) ) } {}
                        }
                        F _ → { = proc_ok F }
                    }
                    ? ! proc_ok {
                        ^ ( response_text 500 `{"error":"nurlc process failed"}\n` )
                    } {}
                    ? ! nok {
                        : HttpResponse hr_err ( nurlc_failure_response filename n_rc ( string_data n_se_s ) 0 )
                        ^ hr_err
                    } {}
                    : String ir_fixed ( wb_prepare_ir_for_wasi ir )
                    ( write_file ( string_data ll_path ) ( string_data ir_fixed ) )

                    // NURL regex doesn't support \b (unknown-escape falls through
                    // to literal 'b'), so the trailing `(` of the IR call/decl
                    // serves as the word boundary instead. The host functions
                    // (nurl_canvas_*, nurl_audio_*) are declared by
                    // stdlib/ext/canvas.nu and stdlib/ext/audio.nu, which a
                    // program may reach through another import, so the IR —
                    // not the source text — is what says whether to link
                    // canvas.wasm.o (sand.nu and doomfire.nu once silently
                    // failed to link it).
                    : ~ b uses_canvas F
                    : !Regex ParseErr re_canv ( regex_compile `@nurl_canvas_(open|present|sleep|should_close|close|mouse_x|mouse_y|mouse_btn)\(` )
                    ?? re_canv { T rc → { = uses_canvas ( regex_test rc ( string_data ir_fixed ) ) } F _ → {} }

                    : ~ b uses_audio F
                    : !Regex ParseErr re_aud ( regex_compile `@nurl_audio_(level|bin|bin_count|peak_bin|centroid|freq_of|sample_rate|is_silent|ready)\(` )
                    ?? re_aud { T ra → { = uses_audio ( regex_test ra ( string_data ir_fixed ) ) } F _ → {} }

                    // (The runtime objects' paths outlive the argument list
                    // that views them.)
                    : String rt_wasm_o ( get_runtime_wasm_o )
                    : String canvas_wasm_o ( get_canvas_wasm_o )
                    : String audio_wasm_o ( get_audio_wasm_o )
                    : ( Vec s ) clang_args ( vec_new [s] )
                    ( vec_push [s] clang_args `--target=wasm32-wasi` ) ( vec_push [s] clang_args opt_lit ) ( vec_push [s] clang_args `-Wno-override-module` )
                    // Keep dead-code elimination off: NURL closures take function
                    // addresses (→ wasm function-table indices). --gc-sections
                    // prunes/renumbers the table so a stored call_indirect index no
                    // longer maps to its function, trapping at scale (e.g. nurlc.wasm
                    // compiling >150-function programs). --no-gc-sections keeps the
                    // table stable so indices stay valid.
                    //
                    // 2026-07-27: that trap no longer reproduces — packages/
                    // wasmbuilder (this same pipeline, zig's wasm-ld) now defaults
                    // to --gc-sections, validated by a byte-identical nurlc.wasm
                    // SELF-COMPILE under two runtimes plus the closure corpus.
                    // This service still links --no-gc-sections only because its
                    // wasi-sdk container path has not been re-validated the same
                    // way; flipping it is a measured ~25 % module-size win.
                    ( vec_push [s] clang_args `-Wl,--no-gc-sections` )
                    // Undefined symbols become wasm IMPORTS the host
                    // runtime resolves (WASI, and — via the GPU
                    // package's cuda/nvrtc FFI — a CUDA host bridge).
                    // A genuinely missing symbol then traps at run
                    // time with its name, under our nwasm runtime.
                    ( vec_push [s] clang_args `-Wl,--allow-undefined` )
                    ( vec_push [s] clang_args ( string_data ll_path ) )
                    ( vec_push [s] clang_args ( string_data rt_wasm_o ) )
                    ? uses_canvas { ( vec_push [s] clang_args ( string_data canvas_wasm_o ) ) } {}
                    ? uses_audio { ( vec_push [s] clang_args ( string_data audio_wasm_o ) ) } {}
                    ( vec_push [s] clang_args `-o` ) ( vec_push [s] clang_args ( string_data wasm_path ) ) ( vec_push [s] clang_args `-lm` )

                    : !Output ProcessErr clang_res ( run_tool ( string_data build_dir ) ( string_data ( get_wasi_clang ) ) clang_args )

                    ?? clang_res {
                        T c_out → {
                            : ~ i c_rc ( output_exit_code c_out )
                            : s c_se ( output_stderr c_out )
                            : s n_se ( string_data n_se_s )
                            : String combined_stderr ( combine_stderr n_se c_se )

                            // ── Asyncify wrap for canvas programs ──────────────────
                            // canvas.sleep yields back to the browser event loop;
                            // browser_wasi_shim drives this via `asyncify_get_state`
                            // / `asyncify_start_unwind`. Without this pass the first
                            // frame renders but the second `canvas_sleep` call hits
                            // "asyncify_get_state is not a function". We restrict the
                            // pass to `canvas.sleep` so the instrumentation overhead
                            // stays minimal.
                            ? & == c_rc 0 uses_canvas {
                                : String async_name ( string_from ( string_data bin_name ) ) ( string_push_str async_name `.async.wasm` )
                                : String asyncified_path ( path_join ( string_data build_dir ) ( string_data async_name ) )
                                : ( Vec s ) opt_args ( vec_new [s] )
                                ( vec_push [s] opt_args `--asyncify` )
                                ( vec_push [s] opt_args `--pass-arg=asyncify-imports@canvas.sleep` )
                                ( vec_push [s] opt_args `-O2` )
                                ( vec_push [s] opt_args ( string_data wasm_path ) )
                                ( vec_push [s] opt_args `-o` )
                                ( vec_push [s] opt_args ( string_data asyncified_path ) )
                                : !Output ProcessErr opt_res ( run_tool ( string_data build_dir ) ( string_data ( get_wasm_opt ) ) opt_args )
                                ?? opt_res {
                                    T o_out → {
                                        : i opt_rc ( output_exit_code o_out )
                                        ? == opt_rc 0 {
                                            = wasm_path asyncified_path
                                        } {
                                            = c_rc opt_rc
                                            ? > ( string_len combined_stderr ) 0 { ( string_push_char combined_stderr 10 ) } {}
                                            ( string_push_str combined_stderr `wasm-opt --asyncify failed:\n` )
                                            ( string_push_str combined_stderr ( output_stderr o_out ) )
                                        }
                                    }
                                    F _ → {
                                        = c_rc 127
                                        ? > ( string_len combined_stderr ) 0 { ( string_push_char combined_stderr 10 ) } {}
                                        ( string_push_str combined_stderr `wasm-opt not found at ` )
                                        ( string_push_str combined_stderr ( string_data ( get_wasm_opt ) ) )
                                        ( string_push_str combined_stderr ` — canvas requires binaryen (apt install binaryen)` )
                                    }
                                }
                            } {}

                            : Json res ( json_obj_new )
                            ( json_obj_set res `status` ( json_str_lit ? == c_rc 0 `ok` `error` ) )
                            // Match native handler's message text so the playground's
                            // build-info chip ("compiled" vs "build failed") agrees.
                            ( json_obj_set res `message` ( json_str_lit ? == c_rc 0 `compiled nurl → wasm32-wasi` `build failed (see stderr)` ) )
                            ( json_obj_set res `filename` ( json_str_lit filename ) )
                            ( json_obj_set res `wasm_base64` ( json_null ) )
                            ( json_obj_set res `wasm_bytes` ( json_int 0 ) )
                            ( json_obj_set res `nurlc_returncode` ( json_int n_rc ) )
                            ( json_obj_set res `nurlc_errors` ( parse_nurlc_diagnostics n_se ) )
                            ( json_obj_set res `clang_returncode` ( json_int c_rc ) )
                            // One log, every stage (nurlc, wasi-clang, wasm-opt),
                            // as stamp_build_response writes it — no per-stage
                            // copies beside it.
                            ( json_obj_set res `stderr` ( json_str_or_null ( string_data combined_stderr ) ) )
                            ( json_obj_set res `llvm_ir` ? & ! links_only | emit_ll != c_rc 0 { ( json_str_lit ( string_data ir_fixed ) ) } { ( json_null ) } )
                            ( json_obj_set res `uses_canvas` ( json_bool uses_canvas ) )
                            ( json_obj_set res `uses_audio` ( json_bool uses_audio ) )

                            // The .ll is on disk whenever nurlc succeeded (we are
                            // past the nok gate), so its artifact is exposed even
                            // when the LINK failed — that is exactly when a caller
                            // wants to inspect the IR.
                            : !i IoErr ll_size_res ( file_size ( string_data ll_path ) )
                            : i ll_bytes ?? ll_size_res { T s → s F _ → 0 }
                            ( json_obj_set res `ll_artifact` ( make_artifact_json ( string_data ll_name ) ll_bytes ( string_data build_id ) ) )

                            : ~ String wasm_url ( string_new )
                            ? == c_rc 0 {
                                : !i IoErr wasm_size_res ( file_size ( string_data wasm_path ) )
                                : i w_bytes ?? wasm_size_res { T s → s F _ → 0 }
                                ( json_obj_set res `wasm_bytes` ( json_int w_bytes ) )
                                // Artifact name = the file actually produced —
                                // <bin>.async.wasm after the asyncify pass, not
                                // the pre-instrumentation <bin>.wasm.
                                : String final_name ( path_basename ( string_data wasm_path ) )
                                ( json_obj_set res `wasm_artifact` ( make_artifact_json ( string_data final_name ) w_bytes ( string_data build_id ) ) )
                                ? links_only {} {
                                    : !( Vec u ) IoErr wasm_data_res ( read_file_bytes ( string_data wasm_path ) )
                                    ?? wasm_data_res { T w_data → {
                                            : String b ( b64_encode_vec w_data ) ( json_obj_set res `wasm_base64` ( json_str_lit ( string_data b ) ) ) } F _ → {} }
                                }
                                = wasm_url ( string_with_cap 96 )
                                : String w_base ( __public_base_url )
                                ( string_push_str wasm_url ( string_data w_base ) )
                                ( string_push_str wasm_url `/download/` ) ( string_push_str wasm_url ( string_data build_id ) ) ( string_push_str wasm_url `/` ) ( string_push_str wasm_url ( string_data final_name ) )
                                ( json_obj_set res `download_url` ( json_str_lit ( string_data wasm_url ) ) )
                            } {}

                            : String body ( json_stringify res )
                            : HttpResponse hr ( response_text 200 ( string_data body ) )
                            ( response_set_header hr `Content-Type` `application/json` )

                            ^ hr
                        }
                        F ce → { ^ ( response_text 500 `{"error":"wasi-clang failed"}\n` ) }
                    }
                }
                F _ → { ^ ( response_text 500 `{"error":"could not create build dir"}\n` ) }
            }
        }
        F err → { ^ ( response_text 400 `{"error":"invalid json"}\n` ) }
    }
}

// ── Build handler (Windows) ──────────────────────────────────────────

@ h_build_windows HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] POST /build_windows\n` )
    : String body_str ( get_body_str req )
    : !Json JsonError root_res ( json_parse ( string_data body_str ) )
    ?? root_res {
        T root → {
            : s source ( get_common_json root `source` `` )
            ? == ( nurl_str_len source ) 0 { ^ ( response_text 400 `{"error":"source is required"}\n` ) } {}
            : s filename ( get_common_json root `filename` `main.nu` )
            ? ! ( build_filename_ok filename ) { ^ ( bad_filename_response ) } {}
            // Native-only dependency (e.g. libpq) → no Windows cross-build;
            // report cleanly instead of the mingw undefined-reference wall.
            : s __win_nodep ( native_only_dep source )
            ? != 0 ( nurl_str_len __win_nodep )
            {
                ^ ( unsupported_target_response filename __win_nodep `Windows` ) } {}
            // Caller-selectable compiler flags (allow-listed). Validated
            // here, at the top, so a bad one is a 400 rather than a build
            // that quietly did not do what was asked.
            : s __flags ( get_common_json root `flags` `` )
            : String __badf ( bad_nurlc_flag __flags )
            ? != 0 ( string_len __badf )
            {
                ^ ( bad_flag_response __badf ) } {}
            : s opt ( get_common_json root `opt` `-O2` )
            : s opt_lit ( opt_literal opt )
            ? == ( nurl_str_len opt_lit ) 0 { ^ ( bad_opt_response opt ) } {}
            : String build_id ( create_build_id )
            : String build_dir ( path_join ( string_data ( get_output_dir ) ) ( string_data build_id ) )
            : !v IoErr dr ( dir_create ( string_data build_dir ) )
            ?? dr {
                T _ → {
                    : String ll_path ( path_join ( string_data build_dir ) `main.ll` )
                    : ~ String bin_name ( string_from filename )
                    ? ( string_ends_with bin_name `.nu` ) { : String tmp ( string_substr bin_name 0 - ( string_len bin_name ) 3 ) = bin_name tmp } {}
                    ( string_push_str bin_name `.exe` )
                    : String bin_path ( path_join ( string_data build_dir ) ( string_data bin_name ) )
                    : ( Vec s ) nurlc_args ( nurlc_stdin_args filename __flags )
                    : !Output ProcessErr nurlc_res ( run_nurlc ( string_data build_dir ) nurlc_args source )
                    ?? nurlc_res {
                        T n_out → {
                            : i n_rc ( output_exit_code n_out )
                            ? ( output_success n_out ) {
                                ( write_file ( string_data ll_path ) ( output_stdout n_out ) )

                                // Two-step build: (1) clang --target=mingw -c → .o,
                                // (2) x86_64-w64-mingw32-gcc to link with libgcc /
                                // libwinpthread / static libcurl. Single-step clang link
                                // fails on -lgcc lookup since clang's mingw driver can't
                                // resolve mingw-w64's installed support libs by itself.
                                : String obj_path ( path_join ( string_data build_dir ) `main.o` )

                                : ( Vec s ) clang_args ( vec_new [s] )
                                ( vec_push [s] clang_args opt_lit )
                                ( vec_push [s] clang_args `-Wno-override-module` )
                                ( vec_push [s] clang_args `--target=x86_64-w64-mingw32` )
                                // Emit one section per function/datum so the linker's
                                // --gc-sections (below) can drop the parts of the runtime
                                // this program never calls — e.g. the TCP/TLS code that
                                // otherwise drags in ws2_32 / crypt32 / bcrypt imports.
                                ( vec_push [s] clang_args `-ffunction-sections` )
                                ( vec_push [s] clang_args `-fdata-sections` )
                                ( vec_push [s] clang_args `-c` )
                                ( vec_push [s] clang_args ( string_data ll_path ) )
                                ( vec_push [s] clang_args `-o` )
                                ( vec_push [s] clang_args ( string_data obj_path ) )
                                : !Output ProcessErr clang_res ( run_tool ( string_data build_dir ) `clang` clang_args )

                                ?? clang_res {
                                    T c_out → {
                                        : i c_rc ( output_exit_code c_out )

                                        // Build the linker command once. We always run mingw-
                                        // gcc — if the compile failed it still gets called but
                                        // exits with its own (informative) error.
                                        : ( Vec s ) link_args ( vec_new [s] )
                                        ( vec_push [s] link_args opt_lit )
                                        // -s strips the COFF symbol table + DWARF debug
                                        // sections, which are the bulk of an unstripped mingw
                                        // binary (~halves the .exe on its own). --gc-sections
                                        // is kept too, but mingw's PE linker barely acts on it
                                        // — it does NOT drop unused runtime code on COFF the
                                        // way ELF ld does. That dead-code removal is handled
                                        // instead by the curl-variant split below.
                                        ( vec_push [s] link_args `-s` )
                                        ( vec_push [s] link_args `-Wl,--gc-sections` )
                                        ( vec_push [s] link_args ( string_data obj_path ) )

                                        // Pick the runtime variant. The default runtime.win.o
                                        // is built WITHOUT libcurl; a program only needs the
                                        // curl bridge when it pulls in stdlib/ext/http.nu,
                                        // which surfaces as nurl_curl_* references in the IR.
                                        // For those we swap in runtime.win.curl.o and link
                                        // static libcurl + its Schannel deps. This keeps
                                        // libcurl (a few hundred KB of .text, plus the
                                        // bcrypt/crypt32/secur32 imports) out of every
                                        // non-HTTP exe — which PE --gc-sections cannot do.
                                        : String curl_marker ( path_join ( string_data ( get_stdlib_dir ) ) `runtime.win.curl` )
                                        : b uses_curl & ( file_exists ( string_data curl_marker ) ) >= ( nurl_str_find ( output_stdout n_out ) `nurl_curl` ) 0
                                        : String rt_win_o ? uses_curl ( get_runtime_win_curl_o ) ( get_runtime_win_o )
                                        ( vec_push [s] link_args ( string_data rt_win_o ) )

                                        // Static-link libgcc + winpthread so the .exe doesn't
                                        // depend on libgcc_s_seh-1.dll / libwinpthread-1.dll
                                        // — those aren't present on a stock Windows install,
                                        // and missing them makes the program exit silently
                                        // with STATUS_DLL_NOT_FOUND (0xC0000135), which looks
                                        // exactly like "the exe runs but prints nothing".
                                        // System DLL imports stay dynamic via -Wl,-Bdynamic.
                                        ( vec_push [s] link_args `-static-libgcc` )
                                        ( vec_push [s] link_args `-Wl,-Bstatic` )
                                        ( vec_push [s] link_args `-lpthread` )
                                        ( vec_push [s] link_args `-Wl,-Bdynamic` )
                                        : String curl_L ( string_with_cap 64 )
                                        ? uses_curl {
                                            ( string_push_str curl_L `-L` )
                                            ( string_push_str curl_L ( string_data ( get_mingw_curl_prefix ) ) )
                                            ( string_push_str curl_L `/lib` )
                                            ( vec_push [s] link_args ( string_data curl_L ) )
                                            ( vec_push [s] link_args `-lcurl` )
                                            ( vec_push [s] link_args `-lws2_32` )
                                            ( vec_push [s] link_args `-lcrypt32` )
                                            ( vec_push [s] link_args `-lbcrypt` )
                                            ( vec_push [s] link_args `-lncrypt` )
                                            ( vec_push [s] link_args `-lsecur32` )
                                            ( vec_push [s] link_args `-ladvapi32` )
                                        } {
                                            // The curl-free runtime still carries the TCP
                                            // (winsock), random (advapi32/bcrypt) and WinHTTP
                                            // paths. Without libcurl the HTTP backend falls
                                            // back to WinHTTP (nurl_http_perform_full_to), so
                                            // -lwinhttp is required even for non-HTTP programs
                                            // since the whole object is linked. These are all
                                            // tiny system import libs — no static bloat.
                                            ( vec_push [s] link_args `-lws2_32` )
                                            ( vec_push [s] link_args `-ladvapi32` )
                                            ( vec_push [s] link_args `-lbcrypt` )
                                            ( vec_push [s] link_args `-lwinhttp` )
                                        }
                                        ( vec_push [s] link_args `-o` )
                                        ( vec_push [s] link_args ( string_data bin_path ) )
                                        : !Output ProcessErr link_res ( run_tool ( string_data build_dir ) ( string_data ( get_mingw_gcc ) ) link_args )

                                        ?? link_res {
                                            T l_out → {
                                                : i lnk_rc ( output_exit_code l_out )
                                                : i n_so_bytes ( nurl_str_len ( output_stdout n_out ) )
                                                : s c_so ( output_stdout c_out )
                                                : s c_se ( output_stderr c_out )
                                                : s n_se ( output_stderr n_out )
                                                : s l_se ( output_stderr l_out )
                                                : String stage1 ( combine_stderr n_se c_se )
                                                : String combined_stderr ( combine_stderr ( string_data stage1 ) l_se )

                                                : i final_rc ? != c_rc 0 c_rc lnk_rc
                                                : b ok & == c_rc 0 == lnk_rc 0

                                                : Json res ( json_obj_new )
                                                ( stamp_build_response res
                                                ? ok `ok` `error`
                                                ? ok `compiled nurl → windows .exe` `build failed (see stderr)`
                                                filename F
                                                n_rc n_se n_so_bytes
                                                final_rc c_so ( string_data combined_stderr ) )

                                                ? ok {
                                                    : !i IoErr bn_sz ( file_size ( string_data bin_path ) )
                                                    ( json_obj_set res `binary_artifact`
                                                    ( make_artifact_json ( string_data bin_name )
                                                    ?? bn_sz { T s → s F _ → 0 } ( string_data build_id ) ) )
                                                } {}

                                                : String body ( json_stringify res )
                                                : HttpResponse hr ( response_text 200 ( string_data body ) )
                                                ( response_set_header hr `Content-Type` `application/json` )
                                                ^ hr
                                            }
                                            F _ → { ^ ( response_text 500 `{"error":"mingw-gcc invocation failed"}\n` ) }
                                        }
                                    } F ce → { ^ ( response_text 500 `{"error":"clang process failed"}\n` ) } }
                            } {
                                : HttpResponse hr_err ( nurlc_failure_response filename ( output_exit_code n_out ) ( output_stderr n_out ) ( nurl_str_len ( output_stdout n_out ) ) )
                                ^ hr_err
                            } } F _ → { ^ ( response_text 500 `{"error":"nurlc failed"}\n` ) } }
                } F _ → { ^ ( response_text 500 `{"error":"could not create build dir"}\n` ) } } } F _ → { ^ ( response_text 400 `{"error":"invalid json"}\n` ) } }
}

// ── Build handler (macOS) ────────────────────────────────────────────

@ h_build_macos HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] POST /build_macos\n` )
    : String body_str ( get_body_str req )
    : !Json JsonError root_res ( json_parse ( string_data body_str ) )
    ?? root_res {
        T root → {
            : s source ( get_common_json root `source` `` )
            ? == ( nurl_str_len source ) 0 { ^ ( response_text 400 `{"error":"source is required"}\n` ) } {}
            : s filename ( get_common_json root `filename` `main.nu` )
            ? ! ( build_filename_ok filename ) { ^ ( bad_filename_response ) } {}
            : s opt ( get_common_json root `opt` `-O2` )
            : s opt_lit ( opt_literal opt )
            ? == ( nurl_str_len opt_lit ) 0 { ^ ( bad_opt_response opt ) } {}
            // Caller-selectable compiler flags (allow-listed). Validated
            // here, at the top, so a bad one is a 400 rather than a build
            // that quietly did not do what was asked.
            : s __flags ( get_common_json root `flags` `` )
            : String __badf ( bad_nurlc_flag __flags )
            ? != 0 ( string_len __badf )
            {
                ^ ( bad_flag_response __badf ) } {}
            : String build_id ( create_build_id )
            : String build_dir ( path_join ( string_data ( get_output_dir ) ) ( string_data build_id ) )
            : !v IoErr dr ( dir_create ( string_data build_dir ) )
            ?? dr {
                T _ → {
                    : String ll_path ( path_join ( string_data build_dir ) `main.ll` )
                    : ~ String bin_name ( string_from filename )
                    ? ( string_ends_with bin_name `.nu` ) { : String tmp ( string_substr bin_name 0 - ( string_len bin_name ) 3 ) = bin_name tmp } {}
                    : String bin_path ( path_join ( string_data build_dir ) ( string_data bin_name ) )
                    : ( Vec s ) nurlc_args ( nurlc_stdin_args filename __flags )
                    : !Output ProcessErr nurlc_res ( run_nurlc ( string_data build_dir ) nurlc_args source )
                    ?? nurlc_res {
                        T n_out → {
                            : i n_rc ( output_exit_code n_out )
                            ? ( output_success n_out ) {
                                ( write_file ( string_data ll_path ) ( output_stdout n_out ) )
                                : String rt_mac_o ( get_runtime_mac_o )
                                : ( Vec s ) zig_args ( vec_new [s] )
                                ( vec_push [s] zig_args `cc` ) ( vec_push [s] zig_args `-target` ) ( vec_push [s] zig_args `x86_64-macos-none` ) ( vec_push [s] zig_args opt_lit )
                                ( vec_push [s] zig_args `-Wno-override-module` ) ( vec_push [s] zig_args ( string_data ll_path ) ) ( vec_push [s] zig_args ( string_data rt_mac_o ) ) ( vec_push [s] zig_args `-o` ) ( vec_push [s] zig_args ( string_data bin_path ) )
                                : !Output ProcessErr zig_res ( run_tool ( string_data build_dir ) ( string_data ( get_zig ) ) zig_args )
                                ?? zig_res {
                                    T z_out → {
                                        : i z_rc ( output_exit_code z_out )
                                        : i n_so_bytes ( nurl_str_len ( output_stdout n_out ) )
                                        : s z_so ( output_stdout z_out )
                                        : s z_se ( output_stderr z_out )
                                        : s n_se ( output_stderr n_out )
                                        : String combined_stderr ( combine_stderr n_se z_se )

                                        : Json res ( json_obj_new )
                                        ( stamp_build_response res
                                        ? == z_rc 0 `ok` `error`
                                        ? == z_rc 0 `compiled nurl → macOS Mach-O` `build failed (see stderr)`
                                        filename F
                                        n_rc n_se n_so_bytes
                                        z_rc z_so ( string_data combined_stderr ) )

                                        ? == z_rc 0 {
                                            : !i IoErr bn_sz ( file_size ( string_data bin_path ) )
                                            ( json_obj_set res `binary_artifact`
                                            ( make_artifact_json ( string_data bin_name )
                                            ?? bn_sz { T s → s F _ → 0 } ( string_data build_id ) ) )
                                        } {}

                                        : String body ( json_stringify res )
                                        : HttpResponse hr ( response_text 200 ( string_data body ) )
                                        ( response_set_header hr `Content-Type` `application/json` )
                                        ^ hr
                                    } F ce → { ^ ( response_text 500 `{"error":"zig process failed"}\n` ) } }
                            } {
                                : HttpResponse hr_err ( nurlc_failure_response filename ( output_exit_code n_out ) ( output_stderr n_out ) ( nurl_str_len ( output_stdout n_out ) ) )
                                ^ hr_err
                            } } F _ → { ^ ( response_text 500 `{"error":"nurlc failed"}\n` ) } }
                } F _ → { ^ ( response_text 500 `{"error":"could not create build dir"}\n` ) } } } F _ → { ^ ( response_text 400 `{"error":"invalid json"}\n` ) } }
}

// ── Examples handler ────────────────────────────────────────────────

// The measured unikernel capability of the bundled examples — written
// at image-build time by unikernel/measure_capability.sh, absent in a
// deployment that never measured (annotation is skipped, not faked).
@ get_uk_examples_path → String {
    ^ ( env_var_or `NURL_UNIKERNEL_EXAMPLES` `/opt/nurl/unikernel-examples.json` )
}

// Borrowed lookup into the parsed manifest: T when `name` is listed as
// capable; reason (borrowed) via the out param convention is avoided —
// the caller re-asks with __uk_example_reason. Two O(n) scans over a
// 64-entry array cost nothing next to the dir listing around them.
@ __uk_example_entry Json man s name → ?Json {
    : i n ( json_arr_len man )
    : ~ i k 0
    ~ < k n {
        ?? ( json_arr_get man k ) {
            T e → {
                ?? ( json_obj_get e `name` ) {
                    T nj → {
                        ? != 0 ( nurl_str_eq ( json_str_data nj ) name ) {
                            ^ @ ?Json { T e }
                        } {}
                    }
                    F → {}
                }
            }
            F → {}
        }
        = k + k 1
    }
    ^ @ ?Json { F 0 }
}

@ h_examples HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /examples\n` )
    : String edir ( get_examples_dir )
    : !( Vec String ) IoErr dr ( dir_list ( string_data edir ) )
    ?? dr {
        T files → {
            : Json arr ( json_arr_new )
            // The capability manifest, when this deployment has one.
            // Json is an enum with owned payloads — held in a plain
            // mutable binding plus a flag, never smuggled through an
            // integer cast.
            : String mpath ( get_uk_examples_path )
            : ~ b have_man F
            : ~ Json man ( json_null )
            ? ( file_exists ( string_data mpath ) ) {
                : !String IoErr mr ( read_file ( string_data mpath ) )
                ?? mr {
                    T mtxt → {
                        : !Json JsonError mj ( json_parse ( string_data mtxt ) )
                        ?? mj { T m → { = man m = have_man T } F _ → {} }
                    }
                    F _ → {}
                }
            } {}
            : ~ i i 0 ~ < i ( vec_len [String] files ) {
                : ?String fs_opt ( vec_get [String] files i )
                ?? fs_opt { T f → { ? ( string_ends_with f `.nu` ) { : String fpath ( path_join ( string_data edir ) ( string_data f ) ) : !i IoErr szr ( file_size ( string_data fpath ) ) : Json obj ( json_obj_new ) ( json_obj_set obj `name` ( json_str_lit ( string_data f ) ) ) ( json_obj_set obj `path` ( json_str_lit ( string_data f ) ) ) ( json_obj_set obj `bytes` ( json_int ?? szr { T s → s F _ → 0 } ) ) ? have_man { ?? ( __uk_example_entry man ( string_data f ) ) { T e → { ?? ( json_obj_get e `unikernel` ) { T uj → { ( json_obj_set obj `unikernel` ( json_bool ( json_as_bool uj ) ) ) } F → {} } ?? ( json_obj_get e `reason` ) { T rj → { ( json_obj_set obj `unikernel_reason` ( json_str_lit ( json_str_data rj ) ) ) } F → {} } } F _ → {} } } {} ( json_arr_push arr obj ) } {} } F → {} }
                = i + i 1
            }
            : String body ( json_stringify arr )
            : HttpResponse res ( response_text 200 ( string_data body ) ) ( response_set_header res `Content-Type` `application/json` )
            ^ res
        }
        F _ → { ^ ( response_text 500 `{"error":"could not list examples"}\n` ) }
    }
}

@ h_get_example HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /examples/` )
    ?? ( params_get params `name` ) { T n → { ( nurl_print ( string_data n ) ) } F → {} }
    ( nurl_print `\n` )
    : ?String name_opt ( params_get params `name` )
    ?? name_opt { T name → {
            ? ! ( __user_rel_ok ( string_data name ) ) {
                ^ ( response_text 403 `{"error":"forbidden"}\n` )
            } {}
            // A `.md` (e.g. examples/README.md) renders as HTML; `.nu` source
            // stays JSON for the playground's examples dropdown / wasm runner.
            : i nlen ( string_len name )
            ? & & & >= nlen 4
            == ( nurl_str_get ( string_data name ) - nlen 3 ) 46
            == ( nurl_str_get ( string_data name ) - nlen 2 ) 109
            == ( nurl_str_get ( string_data name ) - nlen 1 ) 100 {
                : String rel ( string_with_cap + nlen 10 )
                ( string_push_str rel `examples/` ) ( string_push_str rel ( string_data name ) )
                : HttpResponse mr ( __serve_repo_doc ( string_data rel ) )
                ^ mr
            } {}
            : String edir ( get_examples_dir )
            : String fpath ( path_join ( string_data edir ) ( string_data name ) )
            : !String IoErr cr ( read_file ( string_data fpath ) )
            ?? cr {
                T source → {
                    : Json obj ( json_obj_new ) ( json_obj_set obj `name` ( json_str_lit ( string_data name ) ) ) ( json_obj_set obj `source` ( json_str_lit ( string_data source ) ) ) ( json_obj_set obj `bytes` ( json_int ( string_len source ) ) )
                    : String body ( json_stringify obj )
                    : HttpResponse hr ( response_text 200 ( string_data body ) ) ( response_set_header hr `Content-Type` `application/json` )
                    ^ hr }
                F _ → { ^ ( response_text 404 `{"error":"example not found"}\n` ) } } }
        F _ → { ^ ( response_text 400 `{"error":"missing example name"}\n` ) } }
}

// ── Health, MCP, Download ────────────────────────────────────────────

@ h_health HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /health\n` )
    : String nurlc_path ( get_nurlc_path ) : String stdlib_dir ( get_stdlib_dir ) : String wasi_clang ( get_wasi_clang ) : String runtime_wasm ( get_runtime_wasm_o )
    : Json j ( json_obj_new )
    ( json_obj_set j `status` ( json_str_lit `ok` ) )
    // Exact image identity (git SHA baked at image build) — the Worker
    // compares this against its NURL_DEPLOY_ID and recycles an instance
    // still running an older image.
    : String build_id ( env_var_or `NURL_BUILD_ID` `` )
    ( json_obj_set j `build_id` ( json_str_lit ( string_data build_id ) ) )
    ( json_obj_set j `nurlc_available` ( json_bool ( file_exists ( string_data nurlc_path ) ) ) )
    ( json_obj_set j `nurlc_path` ( json_str_lit ( string_data nurlc_path ) ) )
    ( json_obj_set j `wasi_toolchain_available` ( json_bool | ( file_exists ( string_data wasi_clang ) ) ( file_exists ( string_data runtime_wasm ) ) ) )
    ( json_obj_set j `stdlib_available` ( json_bool ( file_exists ( string_data stdlib_dir ) ) ) )
    ( json_obj_set j `stdlib_dir` ( json_str_lit ( string_data stdlib_dir ) ) )
    ( json_obj_set j `stdlib_modules` ( list_stdlib_modules ) )
    // Whether build tools run confined (see Build sandbox).
    : String sbs ( sandbox_status )
    ( json_obj_set j `sandbox_status` ( json_str_lit ( string_data sbs ) ) )

    : String body ( json_stringify j )
    : HttpResponse r ( response_text 200 ( string_data body ) ) ( response_set_header r `Content-Type` `application/json; charset=utf-8` )
    ^ r
}

// Push a single string entry into a JSON array.
@ __mcp_info_push_str Json arr s v → v {
    ( json_arr_push arr ( json_str_lit v ) )
}

// Resolve the public base URL for absolute links (OAuth issuer/endpoints,
// the example mcp.json snippet). Prefer the NURL_PUBLIC_URL env var; then
// the standard reverse-proxy signal X-Forwarded-Proto + Host (a proxy
// terminates TLS upstream and tunnels plain http to us — the Cloudflare
// Worker sets the header); then http:// + Host; degrade to
// http://localhost:8000 if even that is missing. Returns an owned String.
@ __mcp_info_base_url HttpRequest req → String {
    : String env ( __public_base_url )
    ? != ( string_len env ) 0 { ^ env } {}
    : ~ s scheme `http`
    : ?String proto_opt ( header_get . req headers `X-Forwarded-Proto` )
    ?? proto_opt {
        T proto → {
            ? != 0 ( nurl_str_eq ( string_data proto ) `https` ) { = scheme `https` } {}
        }
        F _ → {}
    }
    : ?String host_opt ( header_get . req headers `Host` )
    ?? host_opt {
        T host → {
            : String out ( string_with_cap 64 )
            ( string_push_str out scheme )
            ( string_push_str out `://` )
            ( string_push_str out ( string_data host ) )
            ^ out
        }
        F _ → { ^ ( string_from `http://localhost:8000` ) }
    }
}

@ h_mcp_info HttpRequest req Params params → HttpResponse {
    : Json j ( json_obj_new )
    ( json_obj_set j `url_path` ( json_str_lit `/mcp` ) )
    ( json_obj_set j `transport` ( json_str_lit `streamable-http` ) )

    : Json tools ( json_arr_new )
    ( __mcp_info_push_str tools `nurl_build_native` )
    ( __mcp_info_push_str tools `nurl_build_windows` )
    ( __mcp_info_push_str tools `nurl_build_macos` )
    ( __mcp_info_push_str tools `nurl_build_wasm` )
    ( __mcp_info_push_str tools `nurl_build_target` )
    ( __mcp_info_push_str tools `nurl_build_unikernel` )
    ( __mcp_info_push_str tools `nurl_list_examples` )
    ( __mcp_info_push_str tools `nurl_read_example` )
    ( __mcp_info_push_str tools `nurl_list_stdlib` )
    ( __mcp_info_push_str tools `nurl_read_stdlib` )
    ( __mcp_info_push_str tools `nurl_list_tests` )
    ( __mcp_info_push_str tools `nurl_read_test` )
    ( __mcp_info_push_str tools `nurl_read_grammar` )
    ( __mcp_info_push_str tools `nurl_read_readme` )
    ( __mcp_info_push_str tools `nurl_read_roadmap` )
    ( __mcp_info_push_str tools `nurl_docs` )
    ( __mcp_info_push_str tools `nurl_changelog` )
    ( __mcp_info_push_str tools `nurl_api` )
    ( __mcp_info_push_str tools `nurl_grep` )
    ( json_obj_set j `tools` tools )

    : Json resources ( json_arr_new )
    ( __mcp_info_push_str resources `nurl://grammar` )
    ( __mcp_info_push_str resources `nurl://readme` )
    ( __mcp_info_push_str resources `nurl://roadmap` )
    ( __mcp_info_push_str resources `nurl://stdlib/{path}` )
    ( __mcp_info_push_str resources `nurl://example/{name}` )
    ( __mcp_info_push_str resources `nurl://test/{name}` )
    ( json_obj_set j `resources` resources )

    : Json prompts ( json_arr_new )
    ( __mcp_info_push_str prompts `nurl_coding_assistant` )
    ( json_obj_set j `prompts` prompts )

    // client_config_example: { mcpServers: { nurl: { url, transport } } }
    : String base ( __mcp_info_base_url req )
    : String mcp_url ( string_with_cap + ( string_len base ) 4 )
    ( string_push_str mcp_url ( string_data base ) )
    ( string_push_str mcp_url `/mcp` )
    : Json nurl_entry ( json_obj_new )
    ( json_obj_set nurl_entry `url` ( json_str_lit ( string_data mcp_url ) ) )
    ( json_obj_set nurl_entry `transport` ( json_str_lit `streamable-http` ) )
    : Json servers ( json_obj_new )
    ( json_obj_set servers `nurl` nurl_entry )
    : Json client_cfg ( json_obj_new )
    ( json_obj_set client_cfg `mcpServers` servers )
    ( json_obj_set j `client_config_example` client_cfg )

    : String body ( json_stringify j )
    : HttpResponse r ( response_text 200 ( string_data body ) )
    ( response_set_header r `Content-Type` `application/json; charset=utf-8` )
    ^ r
}

// ── OpenAPI 3.1 schema served at /openapi.json ────────────────────
//
// Minimal but valid OpenAPI doc — enumerates every public route and
// gives a one-line summary per endpoint. Schemas are kept loose (no
// `$ref` chains) so the doc is self-contained and doesn't require us
// to mirror api/'s 24-schema component map. Adequate for tooling
// (Swagger UI, openapi-clients) that wants endpoint discovery.

// Helper: append one `{method: { summary, responses: { "200": ... } }}`
// entry under `path` in `paths`.
@ __oa_path Json paths s path s method s summary s desc → v {
    : Json op ( json_obj_new )
    : Json tags ( json_arr_new ) ( json_arr_push tags ( json_str_lit `default` ) )
    ( json_obj_set op `tags` tags )
    ( json_obj_set op `summary` ( json_str_lit summary ) )
    ( json_obj_set op `description` ( json_str_lit desc ) )

    : Json ok ( json_obj_new )
    ( json_obj_set ok `description` ( json_str_lit `Successful response.` ) )
    : Json responses ( json_obj_new )
    ( json_obj_set responses `200` ok )
    ( json_obj_set op `responses` responses )

    // Path entry — append onto existing entry if present, else new.
    : ?Json existing ( json_obj_get paths path )
    ?? existing {
        T pj → { ( json_obj_set pj method op ) }
        F _ → {
            : Json pj ( json_obj_new )
            ( json_obj_set pj method op )
            ( json_obj_set paths path pj )
        }
    }
}

@ h_openapi_json HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /openapi.json\n` )
    : Json doc ( json_obj_new )
    ( json_obj_set doc `openapi` ( json_str_lit `3.1.0` ) )

    : Json info ( json_obj_new )
    ( json_obj_set info `title` ( json_str_lit `NURL Compiler API (NURL-native)` ) )
    ( json_obj_set info `version` ( json_str_lit `0.1.0` ) )
    ( json_obj_set info `description` ( json_str_lit `HTTP interface to the NURL compiler — pure-NURL implementation. Compiles NURL source to native x86_64 binaries (POST /build) or wasm32-wasi WebAssembly (POST /build_wasm), serves the in-browser playground at /, and exposes the same surface as a Model Context Protocol server at POST /mcp (Streamable HTTP). See GET /mcp-info for MCP connection details.` ) )
    ( json_obj_set doc `info` info )

    : Json paths ( json_obj_new )

    ( __oa_path paths `/health` `get` `Liveness probe` `Returns 200 OK with a small JSON payload.` )
    ( __oa_path paths `/build` `post` `Compile NURL source to a native x86_64 Linux binary (mirrors nurl.sh)` `nurlc → LLVM IR → clang link → ELF. Returns BuildResponse with ll_artifact + binary_artifact download URLs on success.` )
    ( __oa_path paths `/build_wasm` `post` `Compile NURL source to a wasm32-wasi WebAssembly module` `nurlc → wasi-clang link → .wasm. Returns base64 wasm + canvas/audio FFI flags + wasm_artifact/ll_artifact download URLs; links_only:true omits the inline base64.` )
    ( __oa_path paths `/build_windows` `post` `Cross-compile to a Windows .exe via mingw-w64` `nurlc → clang+mingw link → PE/COFF. Static libcurl + Schannel TLS.` )
    ( __oa_path paths `/build_macos` `post` `Cross-compile to a macOS x86_64 Mach-O binary via zig cc` `Unsigned — clear quarantine attribute before running on macOS.` )
    ( __oa_path paths `/build_target` `post` `Cross-compile to a registered zig target (linux-arm64-musl, riscv64, …)` `See GET /targets for available target ids.` )
    ( __oa_path paths `/build_unikernel` `post` `Build a bootable unikernel image (x86_64 PVH/microvm or AArch64 QEMU virt)` `nurlc → freestanding link against unikernel/nolibc + runtime_bare. Body: source, filename?, arch? ("x86_64" default | "aarch64"), args? (guest argv, display only), files? ({relative/path: base64} baked into the image as a read-only filesystem), boot? (boot it server-side and return the guest console). Returns elf_artifact + image size + ready-to-paste qemu boot commands.` )
    ( __oa_path paths `/targets` `get` `List available cross-compile targets` `Returns the TargetInfo[] used by the playground's dropdown.` )

    ( __oa_path paths `/examples` `get` `List bundled example programs` `JSON array of {name, path, bytes}.` )
    ( __oa_path paths `/examples/{name}` `get` `Return the source of a bundled example` `Path-encoded name as returned by /examples.` )

    ( __oa_path paths `/stdlib` `get` `List bundled stdlib modules (recursive)` `JSON array of {name, path, bytes}, sorted.` )
    ( __oa_path paths `/stdlib/{name}` `get` `Return the source of a stdlib module` `Returns {name, source, bytes}.` )

    ( __oa_path paths `/tests` `get` `List bundled compiler tests (recursive)` `JSON array of {name, path, bytes}, sorted.` )
    ( __oa_path paths `/tests/{name}` `get` `Return the source of a bundled test` `Returns {name, source, bytes}.` )

    ( __oa_path paths `/readme` `get` `Render README.md as HTML` `Markdown rendered with same chrome as api/'s viewer.` )
    ( __oa_path paths `/readme.md` `get` `Raw README.md source` `text/markdown response.` )
    ( __oa_path paths `/roadmap` `get` `Render ROADMAP.md as HTML` `Markdown rendered with same chrome as api/'s viewer.` )
    ( __oa_path paths `/roadmap.md` `get` `Raw ROADMAP.md source` `text/markdown response.` )
    ( __oa_path paths `/grammar` `get` `Render the current NURL grammar (spec/grammar.ebnf)` `EBNF wrapped in a fenced code block.` )
    ( __oa_path paths `/grammar.ebnf` `get` `Raw spec/grammar.ebnf` `text/plain response.` )

    ( __oa_path paths `/license` `get` `Combined license overview (HTML)` `MIT + Apache-2.0 dual-license summary.` )
    ( __oa_path paths `/license/mit` `get` `MIT license, HTML-rendered` `From LICENSE-MIT.` )
    ( __oa_path paths `/license/apache` `get` `Apache-2.0 license, HTML-rendered` `From LICENSE-APACHE.` )
    ( __oa_path paths `/LICENSE-MIT` `get` `Raw MIT license source` `text/plain.` )
    ( __oa_path paths `/LICENSE-APACHE` `get` `Raw Apache-2.0 license source` `text/plain.` )
    ( __oa_path paths `/NOTICE` `get` `Third-party attributions` `text/plain.` )

    ( __oa_path paths `/stdlib-viewer` `get` `Browsable directory listing for stdlib/` `Lightweight HTML index linking to each .nu file.` )
    ( __oa_path paths `/stdlib-docs` `get` `Rendered stdlib API reference (index)` `Auto-generated from module sources by nurldoc, rendered as HTML with the doc chrome.` )
    ( __oa_path paths `/stdlib-docs/{path}` `get` `Rendered API docs for one stdlib module` `nurldoc → Markdown → HTML. Append .md for the raw Markdown.` )
    ( __oa_path paths `/tests-viewer` `get` `Browsable directory listing for compiler/tests/` `Lightweight HTML index linking to each .nu file.` )

    ( __oa_path paths `/docs` `get` `Swagger UI for this OpenAPI 3.1 schema` `Loads /openapi.json into swagger-ui-dist served from unpkg CDN.` )

    ( __oa_path paths `/mcp-info` `get` `MCP server connection info` `Tools, resources, prompts + drop-in mcp.json snippet.` )
    ( __oa_path paths `/mcp` `post` `Model Context Protocol JSON-RPC endpoint (Streamable HTTP)` `Same surface as /build*, /examples, /stdlib, /tests over MCP.` )
    ( __oa_path paths `/mcp` `get` `MCP SSE channel (some clients open a GET as well)` `Returns a streaming SSE channel for server→client notifications.` )

    ( __oa_path paths `/download/{token}` `get` `Stream a build artifact by token` `Tokens come from BuildResponse.ll_artifact.token / binary_artifact.token.` )

    ( __oa_path paths `/.well-known/oauth-protected-resource` `get` `OAuth 2.0 protected resource metadata (RFC 9728)` `Rubber-stamp stub for MCP client compatibility.` )
    ( __oa_path paths `/.well-known/oauth-authorization-server` `get` `OAuth 2.0 authorization server metadata (RFC 8414)` `Rubber-stamp stub for MCP client compatibility.` )
    ( __oa_path paths `/.well-known/openid-configuration` `get` `OIDC discovery alias` `Same shape as the OAuth metadata above.` )
    ( __oa_path paths `/register` `post` `Dynamic Client Registration (RFC 7591)` `Accepts any body; returns a synthetic client_id.` )
    ( __oa_path paths `/authorize` `get` `OAuth authorization endpoint` `Instantly redirects back with a synthetic code.` )
    ( __oa_path paths `/token` `post` `OAuth token endpoint` `Returns a long-lived opaque bearer; /mcp never validates it.` )

    ( json_obj_set doc `paths` paths )

    : Json components ( json_obj_new )
    ( json_obj_set components `schemas` ( json_obj_new ) )
    ( json_obj_set doc `components` components )

    : String body ( json_stringify doc )
    : HttpResponse r ( response_text 200 ( string_data body ) )
    ( response_set_header r `Content-Type` `application/json; charset=utf-8` )
    ^ r
}

// ── Swagger UI shell served at /docs ──────────────────────────────
//
// Renders the OpenAPI 3.1 schema from /openapi.json. The Swagger UI
// assets are pulled from a CDN (unpkg) — no extra files are bundled
// into the image. index.html links here from the "Swagger" chip.
@ h_docs_html HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /docs\n` )
    : String html ( string_with_cap 1024 )
    ( string_push_str html `<!doctype html>\n<html lang="en"><head>\n<meta charset="utf-8" />\n<title>NURL Compiler API · Swagger UI</title>\n<meta name="viewport" content="width=device-width,initial-scale=1" />\n<link rel="icon" type="image/svg+xml" href="/favicon.svg" />\n<link rel="stylesheet" href="https://unpkg.com/swagger-ui-dist@5/swagger-ui.css" />\n<style>body{margin:0;background:#0f1115;color:#e6e6e6}.swagger-ui{color:#e6e6e6}.swagger-ui .info .title,.swagger-ui .info p,.swagger-ui .info li,.swagger-ui .info a,.swagger-ui .info h1,.swagger-ui .info h2,.swagger-ui .info h3,.swagger-ui .info h4,.swagger-ui .info h5{color:#e6e6e6}.swagger-ui .scheme-container{background:#171a21;box-shadow:none}.swagger-ui .opblock-tag{color:#dbeeff;border-bottom-color:#2a2f3a}.swagger-ui .opblock-tag small{color:#9aa4b2}.swagger-ui .opblock .opblock-summary-path,.swagger-ui .opblock .opblock-summary-path__deprecated,.swagger-ui .opblock .opblock-summary-description{color:#e6e6e6}.swagger-ui .opblock-description-wrapper p,.swagger-ui .opblock-title_normal p,.swagger-ui .markdown p,.swagger-ui .markdown li,.swagger-ui .renderedMarkdown p,.swagger-ui .renderedMarkdown li{color:#cfd6e0}.swagger-ui .opblock{background:#141821;border-color:#2a2f3a;box-shadow:none}.swagger-ui .opblock .opblock-section-header{background:#171a21;box-shadow:none}.swagger-ui .opblock .opblock-section-header h4,.swagger-ui .opblock .opblock-section-header>label{color:#e6e6e6}.swagger-ui .tab li,.swagger-ui .parameter__name,.swagger-ui .parameter__type,.swagger-ui table thead tr td,.swagger-ui table thead tr th,.swagger-ui .response-col_status,.swagger-ui .response-col_links,.swagger-ui .col_header,.swagger-ui label{color:#e6e6e6}.swagger-ui .parameter__in,.swagger-ui .parameter__extension{color:#9aa4b2}.swagger-ui table{border-color:#2a2f3a}.swagger-ui table tbody tr td{color:#cfd6e0;border-color:#2a2f3a}.swagger-ui .responses-inner h4,.swagger-ui .responses-inner h5{color:#e6e6e6}.swagger-ui input[type=text],.swagger-ui input[type=password],.swagger-ui input[type=email],.swagger-ui textarea,.swagger-ui select{background:#0f1115;color:#e6e6e6;border-color:#2a2f3a}.swagger-ui section.models{border-color:#2a2f3a}.swagger-ui section.models h4,.swagger-ui .model-title,.swagger-ui .model{color:#e6e6e6}.swagger-ui section.models .model-container{background:#141821}.swagger-ui .prop-type{color:#7fd0ff}.swagger-ui .prop-format{color:#9aa4b2}.swagger-ui svg{fill:#cfd6e0}.swagger-ui .model-toggle:after{filter:invert(1)}.swagger-ui .topbar{background:#171a21}.swagger-ui .btn{color:#e6e6e6;border-color:#3a4150;background:#1a1f29}.swagger-ui .opblock-body pre.microlight,.swagger-ui .highlight-code>.microlight{background:#0b0d11;color:#e6e6e6}.swagger-ui .info .base-url,.swagger-ui .info hgroup.main a{color:#9aa4b2}</style>\n</head><body>\n<div id="swagger-ui"></div>\n<script src="https://unpkg.com/swagger-ui-dist@5/swagger-ui-bundle.js" crossorigin></script>\n<script>\nwindow.onload = () => {\n  window.ui = SwaggerUIBundle({\n    url: '/openapi.json',\n    dom_id: '#swagger-ui',\n    deepLinking: true,\n    presets: [SwaggerUIBundle.presets.apis],\n    layout: 'BaseLayout'\n  });\n};\n</script>\n</body></html>\n` )
    : HttpResponse r ( response_text 200 ( string_data html ) )
    ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
    ^ r
}

// ── OAuth 2.0 / OIDC rubber-stamp stubs for MCP client compatibility ──
//
// Mirrors api/'s endpoints (Claude Desktop probes these even on
// unauthenticated servers). Every endpoint says "yes, you may" without
// involving a user or persisting state.

// Append the body of `j` to `out` as the response body (JSON, 200 OK).
@ __json_response_200 Json j → HttpResponse {
    : String body ( json_stringify j )
    : HttpResponse r ( response_text 200 ( string_data body ) )
    ( response_set_header r `Content-Type` `application/json; charset=utf-8` )
    ^ r
}

@ h_oauth_protected_resource HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /.well-known/oauth-protected-resource\n` )
    : String base ( __mcp_info_base_url req )
    : String mcp_url ( string_with_cap + ( string_len base ) 5 )
    ( string_push_str mcp_url ( string_data base ) ) ( string_push_str mcp_url `/mcp` )
    : Json j ( json_obj_new )
    ( json_obj_set j `resource` ( json_str_lit ( string_data mcp_url ) ) )
    : Json servers ( json_arr_new )
    ( json_arr_push servers ( json_str_lit ( string_data base ) ) )
    ( json_obj_set j `authorization_servers` servers )
    : Json methods ( json_arr_new )
    ( json_arr_push methods ( json_str_lit `header` ) )
    ( json_obj_set j `bearer_methods_supported` methods )
    ( json_obj_set j `scopes_supported` ( json_arr_new ) )
    : HttpResponse r ( __json_response_200 j )
    ^ r
}

// Build helper: append "<base><suffix>" string-literal to the given
// JSON object under key `k`. Frees nothing — base is owned by caller.
@ __oauth_put_url Json j s k s base s suffix → v {
    : String u ( string_with_cap + ( nurl_str_len base ) ( nurl_str_len suffix ) )
    ( string_push_str u base )
    ( string_push_str u suffix )
    ( json_obj_set j k ( json_str_lit ( string_data u ) ) )
}

@ h_oauth_auth_server HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /.well-known/oauth-authorization-server\n` )
    : String base ( __mcp_info_base_url req )
    : s bp ( string_data base )
    : Json j ( json_obj_new )
    ( json_obj_set j `issuer` ( json_str_lit bp ) )
    ( __oauth_put_url j `authorization_endpoint` bp `/authorize` )
    ( __oauth_put_url j `token_endpoint` bp `/token` )
    ( __oauth_put_url j `registration_endpoint` bp `/register` )
    : Json rt ( json_arr_new ) ( json_arr_push rt ( json_str_lit `code` ) )
    ( json_obj_set j `response_types_supported` rt )
    : Json gt ( json_arr_new )
    ( json_arr_push gt ( json_str_lit `authorization_code` ) )
    ( json_arr_push gt ( json_str_lit `client_credentials` ) )
    ( json_obj_set j `grant_types_supported` gt )
    : Json am ( json_arr_new ) ( json_arr_push am ( json_str_lit `none` ) )
    ( json_obj_set j `token_endpoint_auth_methods_supported` am )
    : Json cm ( json_arr_new )
    ( json_arr_push cm ( json_str_lit `S256` ) )
    ( json_arr_push cm ( json_str_lit `plain` ) )
    ( json_obj_set j `code_challenge_methods_supported` cm )
    ( json_obj_set j `scopes_supported` ( json_arr_new ) )
    : HttpResponse r ( __json_response_200 j )
    ^ r
}

// POST /register — rubber-stamp Dynamic Client Registration (RFC 7591).
// Returns a synthetic client_id; echoes back metadata fields the caller
// supplied so strict clients (Claude.ai) recognise it as valid.
@ h_oauth_register HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] POST /register\n` )
    : String body_str ( get_body_str req )
    : !Json JsonError parsed ( json_parse ( string_data body_str ) )
    : Json res ( json_obj_new )

    : String cid ( string_with_cap 32 )
    ( string_push_str cid `nurl-mcp-` )
    : i now_ms ( now_ms )
    ( string_push_str cid `synthetic-` )
    // We don't have itoa; reuse json_int_to_string semantics via Json.
    : Json tmp ( json_int now_ms )
    : String t_str ( json_stringify tmp )
    ( string_push_str cid ( string_data t_str ) )
    ( json_obj_set res `client_id` ( json_str_lit ( string_data cid ) ) )
    ( json_obj_set res `client_id_issued_at` ( json_int / now_ms 1000 ) )
    : Json def_gt ( json_arr_new ) ( json_arr_push def_gt ( json_str_lit `authorization_code` ) )
    ( json_obj_set res `grant_types` def_gt )
    : Json def_rt ( json_arr_new ) ( json_arr_push def_rt ( json_str_lit `code` ) )
    ( json_obj_set res `response_types` def_rt )
    ( json_obj_set res `redirect_uris` ( json_arr_new ) )
    ( json_obj_set res `token_endpoint_auth_method` ( json_str_lit `none` ) )

    // Echo back known DCR metadata fields when present in the body.
    ?? parsed {
        T body → {
            ( __oauth_echo body res `redirect_uris` )
            ( __oauth_echo body res `grant_types` )
            ( __oauth_echo body res `response_types` )
            ( __oauth_echo body res `token_endpoint_auth_method` )
            ( __oauth_echo body res `client_name` )
            ( __oauth_echo body res `client_uri` )
            ( __oauth_echo body res `logo_uri` )
            ( __oauth_echo body res `scope` )
            ( __oauth_echo body res `contacts` )
            ( __oauth_echo body res `tos_uri` )
            ( __oauth_echo body res `policy_uri` )
            ( __oauth_echo body res `jwks_uri` )
            ( __oauth_echo body res `jwks` )
            ( __oauth_echo body res `software_id` )
            ( __oauth_echo body res `software_version` )
            ( __oauth_echo body res `software_statement` )
            ( __oauth_echo body res `application_type` )
        }
        F _ → {}
    }

    : String body ( json_stringify res )
    : HttpResponse r ( response_text 201 ( string_data body ) )
    ( response_set_header r `Content-Type` `application/json; charset=utf-8` )
    ^ r
}

// Pass-through one body key to res unchanged. `body` retains ownership
// of the original — we deep-clone before transferring into `res` so the
// later json_free(body) doesn't double-free the value.
@ __oauth_echo Json body Json res s key → v {
    : ?Json val_opt ( json_obj_get body key )
    ?? val_opt {
        T val → { ( json_obj_set res key ( json_clone val ) ) }
        F _ → {}
    }
}

// Pluck a query parameter by name from a parsed pairs vector. Returns
// an OWNED clone of the value (caller frees); F if not present.
@ __oauth_query_get ( Vec QueryPair ) pairs s name → ?String {
    : i n ( vec_len [QueryPair] pairs )
    : ~ i k 0
    : ~ ? String found @ ?String { F }
    ~ < k n {
        ?? ( vec_get [QueryPair] pairs k ) {
            T p → {
                ? != 0 ( nurl_str_eq ( string_data . p key ) name ) {
                    = found @ ?String { T ( string_from ( string_data . p value ) ) }
                    = k n
                } { = k + k 1 }
            }
            F _ → { = k + k 1 }
        }
    }
    ^ found
}

// GET /authorize — instantly redirect with a dummy code. No consent UI.
@ h_oauth_authorize HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /authorize\n` )
    : ( Vec QueryPair ) pairs ( parse_query ( string_data . req query ) )
    : ?String redir_opt ( __oauth_query_get pairs `redirect_uri` )
    : ?String state_opt ( __oauth_query_get pairs `state` )
    ?? redir_opt {
        T redir → {
            : String loc ( string_with_cap + ( string_len redir ) 64 )
            ( string_push_str loc ( string_data redir ) )
            ? >= ( nurl_str_find ( string_data redir ) `?` ) 0 {
                ( string_push_char loc 38 )
            } { ( string_push_char loc 63 ) }
            ( string_push_str loc `code=synthetic-` )
            : Json tmp ( json_int ( now_ms ) )
            : String ts ( json_stringify tmp )
            ( string_push_str loc ( string_data ts ) )
            ?? state_opt {
                T st → {
                    ( string_push_str loc `&state=` )
                    ( string_push_str loc ( string_data st ) )
                }
                F _ → {}
            }
            : HttpResponse r ( response_new 302 )
            ( response_set_header r `Location` ( string_data loc ) )
            ^ r
        }
        F _ → {
            ?? state_opt { T st → {} F _ → {} }
            ^ ( response_text 400 `{"error":"redirect_uri required"}` )
        }
    }
}

// POST /token — accepts any grant; returns an opaque bearer the /mcp
// handler never actually checks. Long expiry so clients don't refresh.
@ h_oauth_token HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] POST /token\n` )
    : Json j ( json_obj_new )
    : String tok ( string_with_cap 64 )
    ( string_push_str tok `synthetic-` )
    : Json tmp ( json_int ( now_ms ) )
    : String t_str ( json_stringify tmp )
    ( string_push_str tok ( string_data t_str ) )
    ( json_obj_set j `access_token` ( json_str_lit ( string_data tok ) ) )
    ( json_obj_set j `token_type` ( json_str_lit `Bearer` ) )
    ( json_obj_set j `expires_in` ( json_int 31536000 ) )
    ( json_obj_set j `scope` ( json_str_lit `` ) )
    : HttpResponse r ( __json_response_200 j )
    ^ r
}

// A download served from /download/<id>/<file> is attacker-controlled
// bytes (the build's source, its IR, the compiled artifact) under an
// attacker-chosen filename, on the playground's own origin. An artifact
// is opaque bytes, never a document, so every one is answered the same
// way and the name decides nothing:
//
//   * Content-Type: application/octet-stream — the extension is the
//     caller's choice (`poc.html`, `x.svg`, `x.js`) and says nothing
//     about the bytes, so it is not asked.
//   * Content-Disposition: attachment — the browser saves the file
//     instead of rendering it inline, so an ELF a caller named `x.html`
//     is downloaded, not parsed as HTML with its embedded <script> run.
//   * X-Content-Type-Options: nosniff — the browser trusts the declared
//     Content-Type and will not sniff the bytes into something active.
//
// The Cloudflare Worker in front of the playground serves these URLs
// from R2 and forces the same three headers there
// (cloudflare/src/artifacts.ts: artifactResponseHeaders).
//
// The filename hint is sanitised to [A-Za-z0-9._-] (every other byte
// dropped) before it goes into the header, so no CR, LF or quote from a
// caller-chosen name — an initfs key under __initfs_path_ok permits a
// quote, and the download routes gate only on __user_rel_ok — can inject
// a header line or break out of the quoted value. The disposition is
// `attachment` regardless, so the name is only a convenience.
@ __set_artifact_download_headers HttpResponse r s filename → v {
    ( response_set_header r `Content-Type` `application/octet-stream` )
    ( response_set_header r `X-Content-Type-Options` `nosniff` )
    : ( Slice u ) f_v ( slice_of_str filename )
    : i fn ( nurl_str_len filename )
    : String cd ( string_with_cap + 32 fn )
    ( string_push_str cd `attachment; filename="` )
    : ~ i k 0
    ~ < k fn {
        : i c ( slice_byte f_v k )
        : b safe | | | | & >= c 97 <= c 122 & >= c 65 <= c 90 & >= c 48 <= c 57 == c 46 | == c 95 == c 45
        ? safe { ( string_push_char cd c ) } {}
        = k + k 1
    }
    ( string_push_str cd `"` )
    ( response_set_header r `Content-Disposition` ( string_data cd ) )
}

// Reads <output_dir>/<build_id>/<filename> directly and returns it
// with the right Content-Type. Replaces an earlier serve_static call
// whose request-path-based resolution double-prefixed the build dir
// ("/download/<id>/<file>" → "<build_dir>/download/<id>/<file>" → 404).
@ h_download HttpRequest req Params params → HttpResponse {
    : ?String bid_opt ( params_get params `build_id` )
    : ?String fname_opt ( params_get params `filename` )
    ?? bid_opt { T bid → {
            ?? fname_opt { T fname → {
                    // Path-traversal defence — refuse `..` in either segment.
                    ? | ! ( __user_rel_ok ( string_data bid ) ) ! ( __user_rel_ok ( string_data fname ) ) {
                        ^ ( response_text 403 `forbidden\n` )
                    } {}
                    : String out_dir_base ( get_output_dir )
                    : String build_dir ( path_join ( string_data out_dir_base ) ( string_data bid ) )
                    : String fpath ( path_join ( string_data build_dir ) ( string_data fname ) )
                    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fpath ) )
                    ?? rd {
                        T body → {
                            : HttpResponse r ( response_new 200 )
                            ( __set_artifact_download_headers r ( string_data fname ) )
                            ( response_set_body_bytes r body )
                            ^ r
                        }
                        F _ → {
                            ^ ( response_text 404 `not found\n` )
                        }
                    }
                } F _ → { ^ ( response_text 400 `{"error":"filename missing"}\n` ) } }
        } F _ → { ^ ( response_text 400 `{"error":"build_id missing"}\n` ) } }
}

@ h_static HttpRequest req Params params → HttpResponse {
    : String sdir ( get_static_dir )
    : HttpResponse res ( serve_static ( string_data sdir ) req )
    ^ res
}

// ─── String-direct variants (no Params) ────────────────────────────────
// The Vec[Route]/Vec[QueryPair] multi-field-struct stride bug manifests
// under Linux + pthread + clang -O2 (even-indexed slots read into thread
// stack regions). To stay threadsafe we bypass Params and route
// dispatch manually, passing captured path segments as plain Strings.

@ h_get_example_for HttpRequest req String name → HttpResponse {
    ( nurl_print `[srv] GET /examples/` )
    ( nurl_print ( string_data name ) )
    ( nurl_print `\n` )
    ? ! ( __user_rel_ok ( string_data name ) ) {
        ^ ( response_text 403 `{"error":"forbidden"}\n` )
    } {}
    : String edir ( get_examples_dir )
    : String fpath ( path_join ( string_data edir ) ( string_data name ) )
    : !String IoErr cr ( read_file ( string_data fpath ) )
    ?? cr {
        T source → {
            : Json obj ( json_obj_new )
            ( json_obj_set obj `name` ( json_str_lit ( string_data name ) ) )
            ( json_obj_set obj `source` ( json_str_lit ( string_data source ) ) )
            ( json_obj_set obj `bytes` ( json_int ( string_len source ) ) )
            : String body ( json_stringify obj )
            : HttpResponse hr ( response_text 200 ( string_data body ) )
            ( response_set_header hr `Content-Type` `application/json` )
            ^ hr
        }
        F _ → {
            ^ ( response_text 404 `{"error":"example not found"}\n` )
        }
    }
}

@ h_download_for HttpRequest req String build_id String filename → HttpResponse {
    ( nurl_print `[srv] GET /download/` )
    ( nurl_print ( string_data build_id ) )
    ( nurl_print `/` )
    ( nurl_print ( string_data filename ) )
    ( nurl_print `\n` )
    ? | ! ( __user_rel_ok ( string_data build_id ) ) ! ( __user_rel_ok ( string_data filename ) ) {
        ^ ( response_text 403 `forbidden\n` )
    } {}
    : String out_dir_base ( get_output_dir )
    : String build_dir ( path_join ( string_data out_dir_base ) ( string_data build_id ) )
    : String fpath ( path_join ( string_data build_dir ) ( string_data filename ) )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fpath ) )
    ?? rd {
        T body → {
            : HttpResponse r ( response_new 200 )
            ( __set_artifact_download_headers r ( string_data filename ) )
            ( response_set_body_bytes r body )
            ^ r
        }
        F _ → {
            ^ ( response_text 404 `not found\n` )
        }
    }
}

@ h_static_for HttpRequest req String tail → HttpResponse {
    ? ! ( __user_rel_ok ( string_data tail ) ) {
        ^ ( response_text 403 `forbidden\n` )
    } {}
    : String full ( path_join `static` ( string_data tail ) )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data full ) )
    ?? rd {
        T body → {
            : String ext ( path_extension ( string_data full ) )
            : s mime ( mime_for_ext ( string_data ext ) )
            : HttpResponse r ( response_new 200 )
            ( response_set_header r `Content-Type` mime )
            ( response_set_body_bytes r body )
            ^ r
        }
        F _ → { ^ ( response_text 404 `not found\n` ) }
    }
}

// Manual dispatcher — uses ONLY string compares + substring extraction.
// No Vec[Route], no Params, no closures stored in heap-Vec — so it
// avoids the multi-field-Vec stride bug that hits Linux/pthread builds.
@ manual_dispatch HttpRequest req → HttpResponse {
    : String mtmp ( string_from ( string_data . req method ) )
    : String ptmp ( string_from ( string_data . req path ) )
    : b is_get ( string_eq mtmp ( string_from `GET` ) )
    : b is_post ( string_eq mtmp ( string_from `POST` ) )

    // ── POST routes (build endpoints) ──
    ? & is_post ( string_eq ptmp ( string_from `/build` ) ) {
        ^ ( h_build req ( params_new ) )
    } {}
    ? & is_post ( string_eq ptmp ( string_from `/build_wasm` ) ) {
        ^ ( h_build_wasm req ( params_new ) )
    } {}
    ? & is_post ( string_eq ptmp ( string_from `/build_windows` ) ) {
        ^ ( h_build_windows req ( params_new ) )
    } {}
    ? & is_post ( string_eq ptmp ( string_from `/build_macos` ) ) {
        ^ ( h_build_macos req ( params_new ) )
    } {}

    // ── GET literal routes ──
    ? & is_get ( string_eq ptmp ( string_from `/health` ) ) {
        ^ ( h_health req ( params_new ) )
    } {}
    ? & is_get ( string_eq ptmp ( string_from `/mcp-info` ) ) {
        ^ ( h_mcp_info req ( params_new ) )
    } {}
    ? & is_get ( string_eq ptmp ( string_from `/examples` ) ) {
        ^ ( h_examples req ( params_new ) )
    } {}
    ? & is_get ( string_eq ptmp ( string_from `/favicon.ico` ) ) {
        ^ ( h_favicon req ( params_new ) )
    } {}
    ? & is_get ( string_eq ptmp ( string_from `/favicon.svg` ) ) {
        ^ ( h_favicon req ( params_new ) )
    } {}
    ? & is_get ( string_eq ptmp ( string_from `/` ) ) {
        ^ ( h_static req ( params_new ) )
    } {}

    // ── GET wildcard routes (substring tail extraction) ──
    // /examples/<name>
    ? & is_get ( string_starts_with ptmp `/examples/` ) {
        : i plen ( string_len ptmp )
        : String name ( string_substr ptmp 10 - plen 10 )
        : HttpResponse res ( h_get_example_for req name )
        ^ res
    } {}

    // /download/<build_id>/<filename>
    ? & is_get ( string_starts_with ptmp `/download/` ) {
        : i plen ( string_len ptmp )
        : String tail ( string_substr ptmp 10 - plen 10 )
        : ?i slash ( string_index_of tail `/` )
        ?? slash {
            T sx → {
                : i tlen ( string_len tail )
                : String build_id ( string_substr tail 0 sx )
                : String fname ( string_substr tail + sx 1 - - tlen sx 1 )
                : HttpResponse res ( h_download_for req build_id fname )
                ^ res
            }
            F _ → {
                ^ ( response_text 400 `{"error":"download path malformed"}\n` )
            }
        }
    } {}

    // /static/<path>
    ? & is_get ( string_starts_with ptmp `/static/` ) {
        : i plen ( string_len ptmp )
        : String tail ( string_substr ptmp 8 - plen 8 )
        : HttpResponse res ( h_static_for req tail )
        ^ res
    } {}

    // ── Catch-all GET → serve from `static/` ──
    ? is_get {
        ^ ( h_static req ( params_new ) )
    } {}

    // ── Fallback ──
    ^ ( response_text 404 `not found\n` )
}

@ h_favicon HttpRequest req Params params → HttpResponse {
    : String sdir ( get_static_dir )
    : String fp ( path_join ( string_data sdir ) `favicon.svg` )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T body → {
            : HttpResponse r ( response_new 200 )
            ( response_set_header r `Content-Type` `image/svg+xml` )
            ( response_set_body_bytes r body )
            ^ r
        }
        F _ → { ^ ( response_text 404 `not found\n` ) }
    }
}

// Serves /static/*path by stripping the `/static/` prefix and joining the
// remainder against the local `static/` directory. Without this, hitting
// `/static/favicon.svg` would resolve to `static/static/favicon.svg`.
@ h_static_prefixed HttpRequest req Params params → HttpResponse {
    : ?String tail_opt ( params_get params `path` )
    ?? tail_opt {
        T tail → {
            ? ! ( __user_rel_ok ( string_data tail ) ) {
                ^ ( response_text 403 `forbidden\n` )
            } {}
            : String sdir ( get_static_dir )
            : String full ( path_join ( string_data sdir ) ( string_data tail ) )
            : !( Vec u ) IoErr rd ( read_file_bytes ( string_data full ) )
            ?? rd {
                T body → {
                    : String ext ( path_extension ( string_data full ) )
                    : s mime ( mime_for_ext ( string_data ext ) )
                    : HttpResponse r ( response_new 200 )
                    ( response_set_header r `Content-Type` mime )
                    ( response_set_body_bytes r body )
                    ^ r
                }
                F _ → { ^ ( response_text 404 `not found\n` ) }
            }
        }
        F _ → { ^ ( response_text 400 `{"error":"path missing"}\n` ) }
    }
}

// ── Markdown → HTML renderer (Python markdown lib equivalent) ─────
//
// Minimal but README/ROADMAP-grade renderer. Supports:
//   * ATX headings (# .. ######)
//   * Fenced code blocks (```lang … ```) with language class
//   * Tables (GitHub-style `| col | col |` with `|---|---|` separator)
//   * Blockquotes (>)
//   * Unordered + ordered lists (- / *  /  1. 2. …)
//   * Horizontal rule (---, ***, ___)
//   * Inline: backtick code, **bold**, *em*, [text](url), <autolink>
//   * HTML escapes raw text, leaves entity refs alone.
//
// Not supported: nested lists by indent, definition lists, footnotes,
// reference-style links, setext headings, raw HTML passthrough. Python
// markdown handles those, but they don't appear in our doc set.

@ __html_escape_char String out i c → v {
    ? == c 38 { ( string_push_str out `&amp;` ) } {
        ? == c 60 { ( string_push_str out `&lt;` ) } {
            ? == c 62 { ( string_push_str out `&gt;` ) } {
                ? == c 34 { ( string_push_str out `&quot;` ) } {
                    ( string_push_char out c )
                }
            }
        }
    }
}

@ _html_escape_into s src String out → v {
    : ( Slice u ) src_v ( slice_of_str src )
    : i n ( nurl_str_len src )
    : ~ i k 0
    ~ < k n {
        ( __html_escape_char out ( slice_byte src_v k ) )
        = k + k 1
    }
}

// Helper: get byte from a string buffer at idx (0 if past end).
@ __md_byte s buf i n i idx → i {
    ? | < idx 0 >= idx n { ^ 0 } {}
    ^ ( nurl_str_get buf idx )
}

// Skip ASCII spaces from `start`. Returns next non-space index.
@ __md_skip_ws s buf i n i start → i {
    : ( Slice u ) buf_v ( slice_of_str buf )
    : ~ i i start
    ~ < i n {
        : i c ( slice_byte buf_v i )
        ? | == c 32 == c 9 { = i + i 1 } { ^ i }
    }
    ^ i
}

// Render inline elements from `buf[from..to)` into `out`. Inline grammar
// is recursion-free: walks left→right, handles `` ` `` (code spans),
// `**` (bold), `*` (em), `[txt](url)`, `<url>` autolinks. `to` is the
// exclusive upper bound; `buf` is the underlying NUL-terminated buffer.
@ __md_inline s buf i from i to String out → v {
    : ( Slice u ) buf_v ( slice_of_str buf )
    : ~ i i from
    ~ < i to {
        : i c ( slice_byte buf_v i )
        : i c1 ( __md_byte buf to + i 1 )

        // Backslash-escape: consume next char verbatim.
        ? == c 92 {
            ? > c1 0 {
                ( __html_escape_char out c1 )
                = i + i 2
            } {
                ( string_push_char out c )
                = i + i 1
            }
        } {

            // Code span: `…`
            ? == c 96 {
                : ~ i end - 0 1
                : ~ i j + i 1
                ~ < j to {
                    ? == ( slice_byte buf_v j ) 96 { = end j = j to } { = j + j 1 }
                }
                ? >= end 0 {
                    ( string_push_str out `<code>` )
                    : ~ i k + i 1
                    ~ < k end {
                        ( __html_escape_char out ( slice_byte buf_v k ) )
                        = k + k 1
                    }
                    ( string_push_str out `</code>` )
                    = i + end 1
                } {
                    ( __html_escape_char out c )
                    = i + i 1
                }
            } {

                // Bold: **…**
                ? & == c 42 == c1 42 {
                    : ~ i end - 0 1
                    : ~ i j + i 2
                    ~ < j - to 1 {
                        ? & == ( slice_byte buf_v j ) 42 == ( slice_byte buf_v + j 1 ) 42 {
                            = end j = j to
                        } { = j + j 1 }
                    }
                    ? >= end 0 {
                        ( string_push_str out `<strong>` )
                        ( __md_inline buf + i 2 end out )
                        ( string_push_str out `</strong>` )
                        = i + end 2
                    } {
                        ( __html_escape_char out c )
                        = i + i 1
                    }
                } {

                    // Em: *…* (single, no nesting)
                    ? == c 42 {
                        : ~ i end - 0 1
                        : ~ i j + i 1
                        ~ < j to {
                            ? == ( slice_byte buf_v j ) 42 { = end j = j to } { = j + j 1 }
                        }
                        ? >= end 0 {
                            ( string_push_str out `<em>` )
                            : ~ i k + i 1
                            ~ < k end {
                                ( __html_escape_char out ( slice_byte buf_v k ) )
                                = k + k 1
                            }
                            ( string_push_str out `</em>` )
                            = i + end 1
                        } {
                            ( __html_escape_char out c )
                            = i + i 1
                        }
                    } {

                        // Image: ![alt](url)
                        ? & == c 33 == c1 91 {
                            : ~ i mid - 0 1
                            : ~ i close - 0 1
                            : ~ i j + i 2
                            ~ < j to {
                                ? == ( slice_byte buf_v j ) 93 {
                                    ? == ( __md_byte buf to + j 1 ) 40 { = mid j = close mid = j to } { = j to }
                                } { = j + j 1 }
                            }
                            ? >= mid 0 {
                                : ~ i k + mid 2
                                ~ < k to {
                                    ? == ( slice_byte buf_v k ) 41 { = close k = k to } { = k + k 1 }
                                }
                            } {}
                            ? & >= mid 0 > close mid {
                                ( string_push_str out `<img alt="` )
                                : ~ i a + i 2
                                ~ < a mid {
                                    ( __html_escape_char out ( slice_byte buf_v a ) )
                                    = a + a 1
                                }
                                ( string_push_str out `" src="` )
                                : ~ i b + mid 2
                                ~ < b close {
                                    ( __html_escape_char out ( slice_byte buf_v b ) )
                                    = b + b 1
                                }
                                ( string_push_str out `">` )
                                = i + close 1
                            } {
                                ( __html_escape_char out c )
                                = i + i 1
                            }
                        } {

                            // Link: [text](url)
                            ? == c 91 {
                                : ~ i mid - 0 1
                                : ~ i close - 0 1
                                : ~ i j + i 1
                                ~ < j to {
                                    ? == ( slice_byte buf_v j ) 93 {
                                        ? == ( __md_byte buf to + j 1 ) 40 { = mid j = close mid = j to } { = j to }
                                    } { = j + j 1 }
                                }
                                ? >= mid 0 {
                                    : ~ i k + mid 2
                                    ~ < k to {
                                        ? == ( slice_byte buf_v k ) 41 { = close k = k to } { = k + k 1 }
                                    }
                                } {}
                                ? & >= mid 0 > close mid {
                                    ( string_push_str out `<a href="` )
                                    : ~ i b + mid 2
                                    ~ < b close {
                                        ( __html_escape_char out ( slice_byte buf_v b ) )
                                        = b + b 1
                                    }
                                    ( string_push_str out `">` )
                                    ( __md_inline buf + i 1 mid out )
                                    ( string_push_str out `</a>` )
                                    = i + close 1
                                } {
                                    ( __html_escape_char out c )
                                    = i + i 1
                                }
                            } {

                                // Autolink: <http://…> / <https://…>
                                ? == c 60 {
                                    : i p2 ( __md_byte buf to + i 1 )
                                    : i p3 ( __md_byte buf to + i 2 )
                                    : i p4 ( __md_byte buf to + i 3 )
                                    : i p5 ( __md_byte buf to + i 4 )
                                    : i p6 ( __md_byte buf to + i 5 )
                                    : b is_url & & == p2 104 & == p3 116 & == p4 116 == p5 112 | == p6 58 == p6 115
                                    ? is_url {
                                        : ~ i end - 0 1
                                        : ~ i j + i 1
                                        ~ < j to {
                                            ? == ( slice_byte buf_v j ) 62 { = end j = j to } { = j + j 1 }
                                        }
                                        ? >= end 0 {
                                            ( string_push_str out `<a href="` )
                                            : ~ i k + i 1
                                            ~ < k end {
                                                ( __html_escape_char out ( slice_byte buf_v k ) )
                                                = k + k 1
                                            }
                                            ( string_push_str out `">` )
                                            : ~ i k2 + i 1
                                            ~ < k2 end {
                                                ( __html_escape_char out ( slice_byte buf_v k2 ) )
                                                = k2 + k2 1
                                            }
                                            ( string_push_str out `</a>` )
                                            = i + end 1
                                        } {
                                            ( __html_escape_char out c )
                                            = i + i 1
                                        }
                                    } {
                                        ( __html_escape_char out c )
                                        = i + i 1
                                    }
                                } {

                                    ( __html_escape_char out c )
                                    = i + i 1
                                } } } } } } }
    }
}

// Open / close block-level wrappers, closing whatever single open
// block was previously active. `state` is a 1-element mutable Vec[i]
// holding the active block kind (0=none, 1=p, 2=ul, 3=ol, 4=blockquote).
@ __md_close_block ( Vec i ) state String out → v {
    : i kind ?? ( vec_get [i] state 0 ) { T kv → kv F _ → 0 }
    ? == kind 1 { ( string_push_str out `</p>\n` ) } {}
    ? == kind 2 { ( string_push_str out `</ul>\n` ) } {}
    ? == kind 3 { ( string_push_str out `</ol>\n` ) } {}
    ? == kind 4 { ( string_push_str out `</blockquote>\n` ) } {}
    ( vec_set [i] state 0 0 )
}

@ __md_open_block ( Vec i ) state i kind String out s tag → v {
    : i cur ?? ( vec_get [i] state 0 ) { T cv → cv F _ → 0 }
    ? != cur kind {
        ( __md_close_block state out )
        ( string_push_char out 60 )  // '<'
        ( string_push_str out tag )
        ( string_push_str out `>\n` )
        ( vec_set [i] state 0 kind )
    } {}
}

// Render fenced code-block lines. `info` is the optional language tag.
@ __md_open_code String out s info → v {
    : i ilen ( nurl_str_len info )
    ? > ilen 0 {
        ( string_push_str out `<pre><code class="language-` )
        ( _html_escape_into info out )
        ( string_push_str out `">` )
    } {
        ( string_push_str out `<pre><code>` )
    }
}

// Convert `src` (markdown) to HTML. Returns an owned String.
// ── GFM table support ────────────────────────────────────────────────

// Index of the next '\n' at/after `pos`, or -1 if none.
@ __md_nl_at ( Slice u ) src_v i pos i n → i {
    : ~ i scan pos
    ~ < scan n { ? == ( slice_byte src_v scan ) 10 { ^ scan } { = scan + scan 1 } }
    ^ - 0 1
}

// Start of the line after the one beginning at `pos`.
@ __md_next_pos ( Slice u ) src_v i pos i n → i {
    : i nl ( __md_nl_at src_v pos n )
    ^ ? >= nl 0 + nl 1 n
}

// The line beginning at `pos` as an owned String, sans trailing \r / \n.
@ __md_read_line ( Slice u ) src_v i pos i n → String {
    : i nl ( __md_nl_at src_v pos n )
    : i hard_end ? >= nl 0 nl n
    : i line_end ? & > hard_end pos == ( slice_byte src_v - hard_end 1 ) 13 - hard_end 1 hard_end
    : String line ( string_with_cap + - line_end pos 1 )
    : ~ i k pos ~ < k line_end { ( string_push_char line ( slice_byte src_v k ) ) = k + k 1 }
    ( _string_seal line )
    ^ line
}

@ __md_has_pipe s line i n → b {
    : ( Slice u ) line_v ( slice_of_str line )
    : ~ i i 0
    ~ < i n { ? == ( slice_byte line_v i ) 124 { ^ T } {} = i + i 1 }
    ^ F
}

// A GFM delimiter row: only `| - : space tab`, with at least one `-`.
@ __md_is_table_delim s line i n → b {
    : ( Slice u ) line_v ( slice_of_str line )
    ? == n 0 { ^ F } {}
    : ~ b seen_dash F
    : ~ i i 0
    ~ < i n {
        : i c ( slice_byte line_v i )
        ? | | | | == c 124 == c 45 == c 58 == c 32 == c 9 {
            ? == c 45 { = seen_dash T } {}
        } { ^ F }
        = i + i 1
    }
    ^ seen_dash
}

// Emit one `<tr>` of cells. `celltag` is "th" or "td". Splits on `|`,
// dropping the empty segments a leading/trailing `|` produces, and trims
// each cell before inline-formatting it.
@ __md_table_row s line i n String out s celltag → v {
    : ( Slice u ) line_v ( slice_of_str line )
    // Content range [s0, e0): skip outer whitespace + one outer pipe each end.
    : ~ i s0 0
    ~ & < s0 n | == ( slice_byte line_v s0 ) 32 == ( slice_byte line_v s0 ) 9 { = s0 + s0 1 }
    ? & < s0 n == ( slice_byte line_v s0 ) 124 { = s0 + s0 1 } {}
    : ~ i e0 n
    ~ & > e0 s0 | == ( slice_byte line_v - e0 1 ) 32 == ( slice_byte line_v - e0 1 ) 9 { = e0 - e0 1 }
    ? & > e0 s0 == ( slice_byte line_v - e0 1 ) 124 { = e0 - e0 1 } {}
    // Walk cells between pipes in [s0, e0].
    : ~ i cell_start s0
    : ~ i i s0
    ~ <= i e0 {
        ? | == i e0 & < i e0 == ( slice_byte line_v i ) 124 {
            // Trim [cell_start, i).
            : ~ i cs cell_start
            ~ & < cs i | == ( slice_byte line_v cs ) 32 == ( slice_byte line_v cs ) 9 { = cs + cs 1 }
            : ~ i ce i
            ~ & > ce cs | == ( slice_byte line_v - ce 1 ) 32 == ( slice_byte line_v - ce 1 ) 9 { = ce - ce 1 }
            ( string_push_char out 60 ) ( string_push_str out celltag ) ( string_push_char out 62 )
            ( __md_inline line cs ce out )
            ( string_push_str out `</` ) ( string_push_str out celltag ) ( string_push_char out 62 )
            = cell_start + i 1
        } {}
        = i + i 1
    }
}

@ md_to_html s src → String {
    : ( Slice u ) src_v ( slice_of_str src )
    : i n ( nurl_str_len src )
    : String out ( string_with_cap n )
    : ( Vec i ) state ( vec_new [i] ) ( vec_push [i] state 0 )

    : ~ b in_code F

    : ~ i pos 0
    ~ < pos n {
        // Find next newline.
        : ~ i nl_at - 0 1
        : ~ i scan pos
        ~ < scan n {
            ? == ( slice_byte src_v scan ) 10 { = nl_at scan = scan n } { = scan + scan 1 }
        }
        : i hard_end ? >= nl_at 0 nl_at n
        : ~ i next_pos ? >= nl_at 0 + nl_at 1 n
        : i line_end ? & > hard_end pos == ( slice_byte src_v - hard_end 1 ) 13 - hard_end 1 hard_end
        : i line_len - line_end pos

        : String line ( string_with_cap + line_len 1 )
        : ~ i k pos
        ~ < k line_end {
            ( string_push_char line ( slice_byte src_v k ) )
            = k + k 1
        }
        ( _string_seal line )

        : s lp ( string_data line )

        : b is_fence & & & >= line_len 3
        == ( nurl_str_get lp 0 ) 96
        == ( __md_byte lp line_len 1 ) 96
        == ( __md_byte lp line_len 2 ) 96
        ? in_code {
            ? is_fence {
                ( string_push_str out `</code></pre>\n` )
                = in_code F
            } {
                ( _html_escape_into lp out )
                ( string_push_char out 10 )
            }
        } {
            ? == line_len 0 {
                ( __md_close_block state out )
            } {
                ? is_fence {
                    ( __md_close_block state out )
                    : String info ( string_substr line 3 - line_len 3 )
                    ( __md_open_code out ( string_data info ) )
                    = in_code T
                } {
                    // Heading?
                    : ~ i hcount 0
                    : ~ i hi 0
                    ~ < hi line_len {
                        ? & == ( __md_byte lp line_len hi ) 35 < hi 6 { = hcount + hcount 1 = hi + hi 1 } { = hi line_len }
                    }
                    ? & > hcount 0 == ( __md_byte lp line_len hcount ) 32 {
                        ( __md_close_block state out )
                        ( string_push_str out `<h` )
                        : String hn ( string_with_cap 2 ) ( string_push_char hn + 48 hcount ) ( _string_seal hn )
                        ( string_push_str out ( string_data hn ) )
                        ( string_push_char out 62 )
                        : i htxt_start + hcount 1
                        ( __md_inline lp htxt_start line_len out )
                        ( string_push_str out `</h` )
                        ( string_push_str out ( string_data hn ) )
                        ( string_push_str out `>\n` )
                    } {
                        // Horizontal rule?
                        ? ( __md_is_hr lp line_len ) {
                            ( __md_close_block state out )
                            ( string_push_str out `<hr />\n` )
                        } {
                            // Blockquote?
                            ? & == ( nurl_str_get lp 0 ) 62 == ( __md_byte lp line_len 1 ) 32 {
                                ( __md_open_block state 4 out `blockquote` )
                                ( __md_inline lp 2 line_len out )
                                ( string_push_char out 10 )
                            } {
                                // Unordered list item?
                                ? & | == ( nurl_str_get lp 0 ) 45 == ( nurl_str_get lp 0 ) 42 == ( __md_byte lp line_len 1 ) 32 {
                                    ( __md_open_block state 2 out `ul` )
                                    ( string_push_str out `<li>` )
                                    ( __md_inline lp 2 line_len out )
                                    ( string_push_str out `</li>\n` )
                                } {
                                    // Ordered list item?
                                    ? ( __md_starts_ol lp line_len ) {
                                        ( __md_open_block state 3 out `ol` )
                                        : i dot_idx ( __md_find_dot lp line_len )
                                        : i text_idx + dot_idx 2
                                        ( string_push_str out `<li>` )
                                        ( __md_inline lp text_idx line_len out )
                                        ( string_push_str out `</li>\n` )
                                    } {
                                        // GFM table? Current line has a `|` and
                                        // the next line is a delimiter row.
                                        : ~ b is_table F
                                        ? ( __md_has_pipe lp line_len ) {
                                            : String dline ( __md_read_line src_v next_pos n )
                                            = is_table ( __md_is_table_delim ( string_data dline ) ( string_len dline ) )
                                        } {}
                                        ? is_table {
                                            ( __md_close_block state out )
                                            ( string_push_str out `<table>\n<thead>\n<tr>` )
                                            ( __md_table_row lp line_len out `th` )
                                            ( string_push_str out `</tr>\n</thead>\n<tbody>\n` )
                                            // Skip past the delimiter row, then
                                            // consume contiguous `|`-bearing rows.
                                            : ~ i tp ( __md_next_pos src_v next_pos n )
                                            : ~ b done F
                                            ~ & ! done < tp n {
                                                : String row ( __md_read_line src_v tp n )
                                                : i rl ( string_len row )
                                                ? & > rl 0 ( __md_has_pipe ( string_data row ) rl ) {
                                                    ( string_push_str out `<tr>` )
                                                    ( __md_table_row ( string_data row ) rl out `td` )
                                                    ( string_push_str out `</tr>\n` )
                                                    = tp ( __md_next_pos src_v tp n )
                                                } { = done T }
                                            }
                                            ( string_push_str out `</tbody>\n</table>\n` )
                                            = next_pos tp
                                        } {
                                            // Paragraph
                                            ( __md_open_block state 1 out `p` )
                                            ( __md_inline lp 0 line_len out )
                                            ( string_push_char out 32 )
                                        }
                                    } } } } }
                } }
        }

        = pos next_pos
    }
    ( __md_close_block state out )
    ? in_code { ( string_push_str out `</code></pre>\n` ) } {}
    ^ out
}

// Horizontal rule detector: line is 3+ of one char from {-, *, _},
// optionally with intervening spaces, and nothing else.
@ __md_is_hr s line i n → b {
    : ( Slice u ) line_v ( slice_of_str line )
    ? < n 3 { ^ F } {}
    : i first ( slice_byte line_v 0 )
    ? & != first 45 & != first 42 != first 95 { ^ F } {}
    : ~ i k 0
    : ~ i count 0
    ~ < k n {
        : i c ( slice_byte line_v k )
        ? == c first { = count + count 1 } {
            ? | == c 32 == c 9 {} { ^ F } }
        = k + k 1
    }
    ^ >= count 3
}

// Detect ordered-list item prefix: digits followed by '.' and ' '.
@ __md_starts_ol s line i n → b {
    : ( Slice u ) line_v ( slice_of_str line )
    : ~ i k 0
    : ~ i digits 0
    ~ < k n {
        : i c ( slice_byte line_v k )
        ? & >= c 48 <= c 57 { = digits + digits 1 = k + k 1 } { = k n }
    }
    ? <= digits 0 { ^ F } {}
    ? & < digits n == ( slice_byte line_v digits ) 46 {
        ? & < + digits 1 n == ( slice_byte line_v + digits 1 ) 32 { ^ T } { ^ F }
    } { ^ F }
}

@ __md_find_dot s line i n → i {
    : ( Slice u ) line_v ( slice_of_str line )
    : ~ i k 0
    ~ < k n { : i c ( slice_byte line_v k ) ? == c 46 { ^ k } {} = k + k 1 }
    ^ - 0 1
}

// Doc-page wrapper — same chrome as api/'s _DOC_PAGE_TEMPLATE.
@ __doc_page_html s title String body s raw_path → String {
    : String out ( string_with_cap + ( string_len body ) 4096 )
    ( string_push_str out `<!doctype html>\n<html lang="en"><head>\n<meta charset="utf-8" />\n<title>` )
    ( string_push_str out title )
    ( string_push_str out ` · NURL</title>\n<meta name="viewport" content="width=device-width,initial-scale=1" />\n<link rel="icon" type="image/svg+xml" href="/favicon.svg" />\n<style>\n  :root { --bg:#0f1115; --panel:#161a21; --panel-2:#1b2029; --border:#262c38; --fg:#e6e8ee; --fg-dim:#9aa3b2; --accent:#7cc4ff; }\n  html,body { background:var(--bg); color:var(--fg); margin:0; }\n  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Inter, Roboto, sans-serif; line-height:1.6; }\n  .wrap { max-width: 860px; margin: 0 auto; padding: 2rem 1.25rem 4rem; }\n  header.doc-hdr { display:flex; align-items:center; gap:.75rem; padding:.75rem 1rem; border-bottom:1px solid var(--border); background:var(--panel); position:sticky; top:0; z-index:10; }\n  header.doc-hdr a { color:var(--accent); text-decoration:none; font-size:.9rem; }\n  header.doc-hdr a:hover { text-decoration:underline; }\n  header.doc-hdr .title { font-weight:600; }\n  header.doc-hdr .spacer { flex:1; }\n  h1,h2,h3,h4 { color:#fff; margin-top:2rem; }\n  h1 { border-bottom:1px solid var(--border); padding-bottom:.35em; }\n  h2 { border-bottom:1px solid var(--border); padding-bottom:.25em; }\n  a { color:var(--accent); }\n  code, pre { font-family: ui-monospace, "SF Mono", Menlo, Consolas, monospace; }\n  code { background:var(--panel-2); padding:.1em .35em; border-radius:4px; font-size:.92em; color:#e6e8ee; }\n  pre { background:var(--panel); border:1px solid var(--border); padding:.85rem 1rem; border-radius:8px; overflow:auto; font-size:.85rem; line-height:1.5; }\n  pre code { background:transparent; padding:0; }\n  blockquote { border-left:3px solid var(--border); margin:1em 0; padding:.25rem 1rem; color:var(--fg-dim); background:var(--panel); }\n  table { border-collapse:collapse; }\n  th, td { border:1px solid var(--border); padding:.4rem .75rem; }\n  th { background:var(--panel); }\n  hr { border:0; border-top:1px solid var(--border); margin:2rem 0; }\n  img { max-width:100%; }\n  ul, ol { padding-left: 1.5rem; }\n</style>\n</head><body>\n<header class="doc-hdr">\n  <a href="/">← Playground</a>\n  <span class="title">` )
    ( string_push_str out title )
    ( string_push_str out `</span>\n  <div class="spacer"></div>\n  <a href="` )
    ( string_push_str out raw_path )
    ( string_push_str out `" target="_blank" rel="noopener">raw</a>\n</header>\n<div class="wrap">\n` )
    ( string_push_str out ( string_data body ) )
    ( string_push_str out `\n</div>\n</body></html>\n` )
    ^ out
}

// Helper: serve a markdown file at `fp` rendered as HTML with the
// shared doc chrome. 404 if the source isn't present.
@ __serve_md_as_html s fp s title s raw_path s not_found_msg → HttpResponse {
    : !( Vec u ) IoErr rd ( read_file_bytes fp )
    ?? rd {
        T body → {
            : i blen ( vec_len [u] body )
            : String src ( string_with_cap + blen 1 )
            : ~ i ki 0
            ~ < ki blen { : ?u co ( vec_get [u] body ki ) ?? co { T c → { ( string_push_char src c ) } F → {} } = ki + ki 1 }
            ( _string_seal src )
            : String rendered ( md_to_html ( string_data src ) )
            : String page ( __doc_page_html title rendered raw_path )
            : HttpResponse r ( response_text 200 ( string_data page ) )
            ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
            ^ r
        }
        F _ → { ^ ( response_text 404 not_found_msg ) }
    }
}

// Serve any repo file by its repo-relative path (under the work root):
// `.md` rendered as HTML with the doc chrome, everything else as plain
// text. The route hierarchy mirrors the repo layout (`/docs/…`, `/spec/…`,
// `/bench/…`, `/ROADMAP.md`, …) so that the relative links the browser
// finds inside a rendered README/doc resolve to a live, rendered target
// instead of a 404. Path traversal is rejected.
@ __serve_repo_doc s rel → HttpResponse {
    ? ! ( __user_rel_ok rel ) { ^ ( response_text 403 `forbidden\n` ) } {}
    : String root ( get_work_root )
    : String fp ( path_join ( string_data root ) rel )
    : i rn ( nurl_str_len rel )
    : b is_md & & & >= rn 4
    == ( nurl_str_get rel - rn 3 ) 46
    == ( nurl_str_get rel - rn 2 ) 109
    == ( nurl_str_get rel - rn 1 ) 100
    : String rawp ( string_with_cap + rn 1 )
    ( string_push_char rawp 47 ) ( string_push_str rawp rel )
    : HttpResponse r ? is_md
    ( __serve_md_as_html ( string_data fp ) rel ( string_data rawp ) `not found\n` )
    ( __serve_file_text ( string_data fp ) `text/plain; charset=utf-8` `not found\n` )
    ^ r
}

// Wildcard doc handlers — prepend the route's repo subdirectory to the
// captured `*path` tail, then hand off to __serve_repo_doc.
@ __serve_repo_subdir Params params s subdir → HttpResponse {
    ?? ( params_get params `path` ) {
        T tail → {
            : String rel ( string_with_cap + ( string_len tail ) 8 )
            ( string_push_str rel subdir )
            ( string_push_str rel ( string_data tail ) )
            : HttpResponse r ( __serve_repo_doc ( string_data rel ) )
            ^ r
        }
        F _ → { ^ ( response_text 400 `path missing\n` ) }
    }
}

@ h_docs_file HttpRequest req Params params → HttpResponse { ^ ( __serve_repo_subdir params `docs/` ) }

@ h_spec_file HttpRequest req Params params → HttpResponse { ^ ( __serve_repo_subdir params `spec/` ) }

@ h_bench_file HttpRequest req Params params → HttpResponse { ^ ( __serve_repo_subdir params `bench/` ) }

// formal/: the proof's prose and probe table (the image carries no Lean
// sources). docs/MEMORY.md links ../formal/RULES.md; this is where it lands.
@ h_formal_file HttpRequest req Params params → HttpResponse { ^ ( __serve_repo_subdir params `formal/` ) }

// ── Doc passthrough — README.md / grammar.ebnf ────────────────────

@ h_readme HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /readme\n` )
    : String fp ( get_readme_path )
    : HttpResponse r ( __serve_md_as_html ( string_data fp ) `README` `/readme.md` `README.md not found\n` )
    ^ r
}

@ h_grammar HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /grammar\n` )
    : String fp ( get_grammar_path )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T body → {
            : i blen ( vec_len [u] body )
            : String text ( string_with_cap + blen 1 )
            : ~ i ki 0
            ~ < ki blen { : ?u co ( vec_get [u] body ki ) ?? co { T c → { ( string_push_char text c ) } F → {} } = ki + ki 1 }
            ( _string_seal text )
            // Wrap the EBNF as a single fenced code block and pump it through
            // the markdown renderer so we reuse the doc-page chrome.
            : String wrapped ( string_with_cap + ( string_len text ) 64 )
            ( string_push_str wrapped `# Grammar (` )
            ( string_push_char wrapped 96 )
            ( string_push_str wrapped `spec/grammar.ebnf` )
            ( string_push_char wrapped 96 )
            ( string_push_str wrapped `)\n\n` )
            ( string_push_char wrapped 96 ) ( string_push_char wrapped 96 ) ( string_push_char wrapped 96 )
            ( string_push_str wrapped `ebnf\n` )
            ( string_push_str wrapped ( string_data text ) )
            ( string_push_char wrapped 10 )
            ( string_push_char wrapped 96 ) ( string_push_char wrapped 96 ) ( string_push_char wrapped 96 )
            ( string_push_char wrapped 10 )
            : String rendered ( md_to_html ( string_data wrapped ) )
            : String page ( __doc_page_html `Grammar` rendered `/grammar.ebnf` )
            : HttpResponse hr ( response_text 200 ( string_data page ) )
            ( response_set_header hr `Content-Type` `text/html; charset=utf-8` )
            ^ hr
        }
        F _ → {
            ^ ( response_text 404 `grammar.ebnf not found\n` )
        }
    }
}

// ── Raw doc passthroughs — text/markdown / text/plain ─────────────

// Internal: read a file and return it with the chosen Content-Type.
// 404 if the file isn't present, identical to api/'s HTTPException 404.
@ __serve_file_text s fpath s mime s not_found_msg → HttpResponse {
    : !( Vec u ) IoErr rd ( read_file_bytes fpath )
    ?? rd {
        T body → {
            : HttpResponse r ( response_new 200 )
            ( response_set_header r `Content-Type` mime )
            ( response_set_body_bytes r body )
            ^ r
        }
        F _ → { ^ ( response_text 404 not_found_msg ) }
    }
}

@ h_readme_md HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /readme.md\n` )
    : String fp ( get_readme_path )
    : HttpResponse r ( __serve_file_text ( string_data fp ) `text/markdown; charset=utf-8` `README.md not found\n` )
    ^ r
}

@ h_roadmap HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /roadmap\n` )
    : String fp ( get_roadmap_path )
    : HttpResponse r ( __serve_md_as_html ( string_data fp ) `Roadmap` `/roadmap.md` `ROADMAP.md not found\n` )
    ^ r
}

@ h_roadmap_md HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /roadmap.md\n` )
    : String fp ( get_roadmap_path )
    : HttpResponse r ( __serve_file_text ( string_data fp ) `text/markdown; charset=utf-8` `ROADMAP.md not found\n` )
    ^ r
}

@ h_grammar_ebnf HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /grammar.ebnf\n` )
    : String fp ( get_grammar_path )
    : HttpResponse r ( __serve_file_text ( string_data fp ) `text/plain; charset=utf-8` `grammar.ebnf not found\n` )
    ^ r
}

@ h_license_mit_raw HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /LICENSE-MIT\n` )
    : String fp ( get_license_mit_path )
    : HttpResponse r ( __serve_file_text ( string_data fp ) `text/plain; charset=utf-8` `LICENSE-MIT not found\n` )
    ^ r
}

@ h_license_apache_raw HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /LICENSE-APACHE\n` )
    : String fp ( get_license_apache_path )
    : HttpResponse r ( __serve_file_text ( string_data fp ) `text/plain; charset=utf-8` `LICENSE-APACHE not found\n` )
    ^ r
}

@ h_notice_raw HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /NOTICE\n` )
    : String fp ( get_notice_path )
    : HttpResponse r ( __serve_file_text ( string_data fp ) `text/plain; charset=utf-8` `NOTICE not found\n` )
    ^ r
}

// /license — minimal HTML index that links to the two raw text files.
@ h_license HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /license\n` )
    : String html ( string_with_cap 1024 )
    ( string_push_str html `<!doctype html><html lang="en"><head><meta charset="utf-8"><title>License · NURL</title>` )
    ( string_push_str html `<style>body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#0f1115;color:#e6e8ee;max-width:780px;margin:2rem auto;padding:0 1.25rem;line-height:1.6}a{color:#7cc4ff}h1{border-bottom:1px solid #262c38;padding-bottom:.35em}</style>` )
    ( string_push_str html `</head><body><h1>NURL — License</h1>` )
    ( string_push_str html `<p>NURL is dual-licensed under either of:</p><ul>` )
    ( string_push_str html `<li><a href="/license/mit">MIT License</a> (<a href="/LICENSE-MIT">raw</a>)</li>` )
    ( string_push_str html `<li><a href="/license/apache">Apache License 2.0</a> (<a href="/LICENSE-APACHE">raw</a>)</li>` )
    ( string_push_str html `</ul><p>at your option. SPDX: <code>MIT OR Apache-2.0</code></p>` )
    ( string_push_str html `<p>See also <a href="/NOTICE">NOTICE</a>.</p></body></html>` )
    : HttpResponse r ( response_text 200 ( string_data html ) )
    ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
    ^ r
}

// /license/mit, /license/apache — the rendered-page variants. Python
// renders markdown→HTML; until the NURL markdown parser lands these
// serve the raw text wrapped in a dark <pre> so the page looks like
// the rest of the playground rather than a stark white default.
@ __serve_doc_pre s title s fpath s raw_path s not_found_msg → HttpResponse {
    : !( Vec u ) IoErr rd ( read_file_bytes fpath )
    ?? rd {
        T body → {
            : String html ( string_with_cap + ( vec_len [u] body ) 2048 )
            ( string_push_str html `<!doctype html><html lang="en"><head><meta charset="utf-8">` )
            ( string_push_str html `<title>` ) ( string_push_str html title ) ( string_push_str html ` · NURL</title>` )
            ( string_push_str html `<style>body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#0f1115;color:#e6e8ee;margin:0}header{display:flex;align-items:center;gap:.75rem;padding:.75rem 1rem;border-bottom:1px solid #262c38;background:#161a21;position:sticky;top:0}header a{color:#7cc4ff;text-decoration:none;font-size:.9rem}header .title{font-weight:600}header .spacer{flex:1}.wrap{max-width:860px;margin:0 auto;padding:1.5rem 1.25rem 4rem}pre{font-family:ui-monospace,Menlo,Consolas,monospace;background:#161a21;border:1px solid #262c38;padding:1rem;border-radius:8px;white-space:pre-wrap;word-wrap:break-word;font-size:.85rem;line-height:1.5}</style>` )
            ( string_push_str html `</head><body><header><a href="/">← Playground</a><span class="title">` )
            ( string_push_str html title )
            ( string_push_str html `</span><div class="spacer"></div><a href="` )
            ( string_push_str html raw_path )
            ( string_push_str html `" target="_blank" rel="noopener">raw</a></header><div class="wrap"><pre>` )
            // Append body as escaped HTML. Minimal escape: &, <, >. For licenses + .md
            // these characters are rare; we walk the byte buffer once.
            : i blen ( vec_len [u] body )
            : ~ i k 0
            ~ < k blen {
                : ?u co ( vec_get [u] body k )
                ?? co {
                    T c → {
                        ? == c 38 { ( string_push_str html `&amp;` ) } {
                            ? == c 60 { ( string_push_str html `&lt;` ) } {
                                ? == c 62 { ( string_push_str html `&gt;` ) } {
                                    ( string_push_char html c )
                                }
                            }
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
            ( string_push_str html `</pre></div></body></html>` )
            : HttpResponse r ( response_text 200 ( string_data html ) )
            ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
            ^ r
        }
        F _ → { ^ ( response_text 404 not_found_msg ) }
    }
}

@ h_license_mit HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /license/mit\n` )
    : String fp ( get_license_mit_path )
    : HttpResponse r ( __serve_doc_pre `MIT License` ( string_data fp ) `/LICENSE-MIT` `LICENSE-MIT not found\n` )
    ^ r
}

@ h_license_apache HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /license/apache\n` )
    : String fp ( get_license_apache_path )
    : HttpResponse r ( __serve_doc_pre `Apache License 2.0` ( string_data fp ) `/LICENSE-APACHE` `LICENSE-APACHE not found\n` )
    ^ r
}

// ── Recursive .nu file listings — /stdlib + /tests JSON ──────────

@ h_stdlib_list HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /stdlib\n` )
    : String dir ( get_stdlib_dir )
    : Json arr ( json_arr_new )
    ( msearch_walk_nu_files arr ( string_data dir ) `` )
    : String body ( json_stringify arr )
    : HttpResponse r ( response_text 200 ( string_data body ) )
    ( response_set_header r `Content-Type` `application/json; charset=utf-8` )
    ^ r
}

@ h_tests_list HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /tests\n` )
    : String dir ( get_tests_dir )
    : Json arr ( json_arr_new )
    ( msearch_walk_nu_files arr ( string_data dir ) `` )
    : String body ( json_stringify arr )
    : HttpResponse r ( response_text 200 ( string_data body ) )
    ( response_set_header r `Content-Type` `application/json; charset=utf-8` )
    ^ r
}

// ── Directory listing viewers — /stdlib-viewer + /tests-viewer ──

// Single Monaco-highlighted viewer page lives in
// `static/viewer.html` and self-detects stdlib vs. tests via
// `location.pathname`. Both /stdlib-viewer and /tests-viewer serve
// the SAME file — only the URL the browser landed on differs, which
// the page's JS uses to pick the back-end endpoint (`/stdlib` vs
// `/tests`), the title, and the breadcrumb prefix. This keeps the
// NURL handler a thin static-file passthrough; replacing the previous
// inline-built minimal directory listing.
@ __serve_viewer_html → HttpResponse {
    : String sdir ( get_static_dir )
    : String fp ( path_join ( string_data sdir ) `viewer.html` )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T body → {
            : HttpResponse r ( response_new 200 )
            ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
            ( response_set_body_bytes r body )
            ^ r
        }
        F _ → { ^ ( response_text 500 `viewer.html not found in static dir\n` ) }
    }
}

// Serve the Game Boy WebAssembly demo page (static/gameboydemo.html).
@ __serve_gameboydemo → HttpResponse {
    : String sdir ( get_static_dir )
    : String fp ( path_join ( string_data sdir ) `gameboydemo.html` )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T body → {
            : HttpResponse r ( response_new 200 )
            ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
            ( response_set_body_bytes r body )
            ^ r
        }
        F _ → { ^ ( response_text 500 `gameboydemo.html not found in static dir\n` ) }
    }
}

// Serve the PTT-Chat WebAssembly voice demo page (static/pptchatdemo.html).
@ __serve_pptchatdemo → HttpResponse {
    : String sdir ( get_static_dir )
    : String fp ( path_join ( string_data sdir ) `pptchatdemo.html` )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T body → {
            : HttpResponse r ( response_new 200 )
            ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
            ( response_set_body_bytes r body )
            ^ r
        }
        F _ → { ^ ( response_text 500 `pptchatdemo.html not found in static dir\n` ) }
    }
}

// Serve the Commodore 64 WebAssembly demo page (static/c64demo.html).
@ __serve_c64demo → HttpResponse {
    : String sdir ( get_static_dir )
    : String fp ( path_join ( string_data sdir ) `c64demo.html` )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T body → {
            : HttpResponse r ( response_new 200 )
            ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
            ( response_set_body_bytes r body )
            ^ r
        }
        F _ → { ^ ( response_text 500 `c64demo.html not found in static dir\n` ) }
    }
}

// Serve the objdet WebGPU demo page (static/objdetdemo.html) — tiny-YOLOv2
// object detection running on the browser GPU via the gpu package's WebGPU
// backend (WGSL compute shaders), pure NURL compiled to wasm.
@ __serve_objdetdemo → HttpResponse {
    : String sdir ( get_static_dir )
    : String fp ( path_join ( string_data sdir ) `objdetdemo.html` )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T body → {
            : HttpResponse r ( response_new 200 )
            ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
            ( response_set_body_bytes r body )
            ^ r
        }
        F _ → { ^ ( response_text 500 `objdetdemo.html not found in static dir\n` ) }
    }
}

@ h_stdlib_viewer HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /stdlib-viewer\n` )
    ^ ( __serve_viewer_html )
}

@ h_tests_viewer HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /tests-viewer\n` )
    ^ ( __serve_viewer_html )
}

// Single-file passthrough used by /stdlib/<path> and /tests/<path>.
// Returns a `{name, source, bytes}` JSON object so the shape matches
// api/'s StdlibContent / TestContent (the viewer pages fetch JSON).
// Refuses `..` segments.
@ __serve_module_json HttpRequest req String dir s name → HttpResponse {
    ? ! ( __user_rel_ok name ) {
        ^ ( response_text 403 `{"error":"forbidden"}` )
    } {}
    : String fpath ( path_join ( string_data dir ) name )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fpath ) )
    ?? rd {
        T body → {
            : i sz ( vec_len [u] body )
            : String src ( string_with_cap + sz 1 )
            : ~ i ki 0 ~ < ki sz { : ?u co ( vec_get [u] body ki ) ?? co { T c → { ( string_push_char src c ) } F → {} } = ki + ki 1 }
            ( _string_seal src )
            : Json o ( json_obj_new )
            ( json_obj_set o `name` ( json_str_lit name ) )
            ( json_obj_set o `source` ( json_str_lit ( string_data src ) ) )
            ( json_obj_set o `bytes` ( json_int sz ) )
            : String body_s ( json_stringify o )
            : HttpResponse r ( response_text 200 ( string_data body_s ) )
            ( response_set_header r `Content-Type` `application/json` )
            ^ r
        }
        F _ → {
            ^ ( response_text 404 `{"error":"not found"}` )
        }
    }
}

@ h_stdlib_file HttpRequest req Params params → HttpResponse {
    : ?String tail_opt ( params_get params `path` )
    ?? tail_opt {
        T tail → {
            : String dir ( get_stdlib_dir )
            : HttpResponse r ( __serve_module_json req dir ( string_data tail ) )
            ^ r
        }
        F _ → { ^ ( response_text 400 `{"error":"path missing"}\n` ) }
    }
}

@ h_tests_file HttpRequest req Params params → HttpResponse {
    : ?String tail_opt ( params_get params `path` )
    ?? tail_opt {
        T tail → {
            : String dir ( get_tests_dir )
            : HttpResponse r ( __serve_module_json req dir ( string_data tail ) )
            ^ r
        }
        F _ → { ^ ( response_text 400 `{"error":"path missing"}\n` ) }
    }
}

// ── /stdlib-docs — rendered API reference (nurldoc → md_to_html) ──────
//
// The stdlib source is self-documenting (a `//` module-header block + doc
// comments above each declaration); `nurldoc_render` turns one module
// into Markdown and the existing md_to_html + doc chrome present it with
// the same dark theme as the README/spec pages. `/stdlib-docs` is an
// auto-generated index; `/stdlib-docs/<path>` renders one module
// (`<path>.md` returns the raw Markdown).

// First path segment of `p` ("std/time.nu" → "std"; "json.nu" → "root").
@ __sd_group s p → String {
    : ( Slice u ) p_v ( slice_of_str p )
    : i n ( nurl_str_len p )
    : ~ i slash -1
    : ~ i k 0
    ~ & < k n < slash 0 { ? == ( slice_byte p_v k ) 47 { = slash k } {} = k + k 1 }
    ? < slash 0 { ^ ( string_from `root` ) } {}
    ^ ( string_from ( nurl_str_slice p 0 slash ) )
}

@ __stdlib_doc_index → HttpResponse {
    : Json mods ( list_stdlib_modules )
    : i nm ( json_arr_len mods )
    : ( Vec String ) paths ( vec_new [String] )
    : ~ i i 0
    ~ < i nm {
        : ?Json e ( json_arr_get mods i )
        ?? e { T j → ( vec_push [String] paths ( string_from ( json_str_data j ) ) ) F _ → {} }
        = i + i 1
    }
    : ( @ i String String ) cmp \ String a String b → i { ^ ( nurl_str_cmp ( string_data a ) ( string_data b ) ) }
    ( sort_by [String] paths cmp )

    : String md ( string_with_cap 8192 )
    ( string_push_str md `# NURL Standard Library\n\n` )
    ( string_push_str md `Auto-generated API reference — extracted from each module's source by ` )
    ( string_push_char md 96 ) ( string_push_str md `nurldoc` ) ( string_push_char md 96 )
    ( string_push_str md `. Pick a module for its rendered signatures and doc comments.\n` )
    : ~ String cur ( string_from `` )
    : ~ i k 0
    ~ < k ( vec_len [String] paths ) {
        ?? ( vec_get [String] paths k ) {
            T p → {
                : s ps ( string_data p )
                : String grp ( __sd_group ps )
                ? == 0 ( nurl_str_eq ( string_data grp ) ( string_data cur ) ) {
                    ( string_push_str md `\n## ` ) ( string_push_str md ( string_data grp ) ) ( string_push_str md `\n\n` )
                    = cur ( string_from ( string_data grp ) )
                } {}
                ( string_push_str md `- [` ) ( string_push_str md ps )
                ( string_push_str md `](/stdlib-docs/` ) ( string_push_str md ps ) ( string_push_str md `)\n` )
            }
            F _ → {}
        }
        = k + k 1
    }

    : String html ( md_to_html ( string_data md ) )
    : String page ( __doc_page_html `NURL Standard Library` html `/stdlib-docs` )
    : HttpResponse r ( response_text 200 ( string_data page ) )
    ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
    ^ r
}

@ h_stdlib_docs HttpRequest req Params params → HttpResponse {
    : ?String tail_opt ( params_get params `path` )
    ?? tail_opt {
        T tail → {
            ( nurl_print `[srv] GET /stdlib-docs/` ) ( nurl_print ( string_data tail ) ) ( nurl_print `\n` )
            ? ! ( __user_rel_ok ( string_data tail ) ) {
                ^ ( response_text 403 `forbidden\n` )
            } {}
            : i tn ( string_len tail )
            : b is_raw ( string_ends_with tail `.md` )
            : String rel ? is_raw ( string_from ( nurl_str_slice ( string_data tail ) 0 - tn 3 ) ) ( string_from ( string_data tail ) )
            : String dir ( get_stdlib_dir )
            : String fp ( path_join ( string_data dir ) ( string_data rel ) )
            : !String IoErr cr ( read_file ( string_data fp ) )
            : HttpResponse res ?? cr {
                T src → {
                    : String docmd ( nurldoc_render ( string_data src ) ( string_data rel ) )
                    : HttpResponse r ? is_raw {
                        : HttpResponse rr ( response_text 200 ( string_data docmd ) )
                        ( response_set_header rr `Content-Type` `text/markdown; charset=utf-8` )
                        ^ rr
                    } {
                        : String html ( md_to_html ( string_data docmd ) )
                        : String rawp ( string_with_cap + ( string_len rel ) 20 )
                        ( string_push_str rawp `/stdlib-docs/` ) ( string_push_str rawp ( string_data rel ) ) ( string_push_str rawp `.md` )
                        : String page ( __doc_page_html ( string_data rel ) html ( string_data rawp ) )
                        : HttpResponse rr ( response_text 200 ( string_data page ) )
                        ( response_set_header rr `Content-Type` `text/html; charset=utf-8` )
                        ^ rr
                    }
                    ^ r
                }
                F _ → ( response_text 404 `module not found\n` )
            }
            ^ res
        }
        F _ → { ^ ( response_text 400 `path missing\n` ) }
    }
}

@ h_stdlib_docs_index HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /stdlib-docs\n` )
    ^ ( __stdlib_doc_index )
}

// ── /targets — JSON list of compile targets (UI dropdown source) ──

// Append one TargetInfo entry to `arr`. Shape mirrors api/'s
// TargetInfo dataclass — id / label / group / endpoint / runnable /
// notes — so the playground's existing dropdown JS works unchanged.
@ __push_target Json arr s id s label s group s endpoint b runnable s notes → v {
    : Json o ( json_obj_new )
    ( json_obj_set o `id` ( json_str_lit id ) )
    ( json_obj_set o `label` ( json_str_lit label ) )
    ( json_obj_set o `group` ( json_str_lit group ) )
    ( json_obj_set o `endpoint` ( json_str_lit endpoint ) )
    ( json_obj_set o `runnable` ( json_bool runnable ) )
    ( json_obj_set o `notes` ( json_str_lit notes ) )
    ( json_arr_push arr o )
}

@ h_targets HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] GET /targets\n` )
    : Json arr ( json_arr_new )
    ( __push_target arr `wasm` `WebAssembly · wasm32-wasi` `WebAssembly` `/build_wasm` T `runs in-browser · full canvas/audio FFI` )
    ( __push_target arr `linux-x64` `Linux x86_64 · native (glibc)` `Linux` `/build` F `full FFI: HTTP / sqlite / canvas` )
    ( __push_target arr `linux-x64-musl` `Linux x86_64 · musl (static)` `Linux` `/build_target` F `static ELF · no HTTP/canvas/audio` )
    ( __push_target arr `linux-arm64-musl` `Linux ARM64 · musl (static)` `Linux` `/build_target` F `static ELF · no HTTP/canvas/audio` )
    ( __push_target arr `linux-arm64-gnu` `Linux ARM64 · glibc` `Linux` `/build_target` F `dynamic ELF (glibc 2.31+) · no HTTP/canvas/audio` )
    ( __push_target arr `linux-riscv64-musl` `Linux RISC-V 64 · musl (static)` `Linux` `/build_target` F `static ELF · no HTTP/canvas/audio` )
    ( __push_target arr `macos-x64` `macOS x86_64 · Intel` `macOS` `/build_target` F `libSystem only · no HTTP/canvas/audio` )
    ( __push_target arr `macos-arm64` `macOS ARM64 · Apple Silicon` `macOS` `/build_target` F `libSystem only · no HTTP/canvas/audio` )
    ( __push_target arr `windows-x64` `Windows x86_64 · .exe (mingw-w64)` `Windows` `/build_windows` F `static libcurl HTTP · no canvas/audio` )
    ( __push_target arr `unikernel-x64` `Unikernel x86_64 · bootable image (QEMU microvm)` `Unikernel` `/build_unikernel` F `boots as its own kernel · pure-NURL TCP/IP + TLS · no fork/exec/signals, no sqlite/canvas` )
    ( __push_target arr `unikernel-arm64` `Unikernel AArch64 · bootable image (QEMU virt)` `Unikernel` `/build_unikernel` F `the same image on the other architecture · device tree instead of a command line · no fork/exec/signals, no sqlite/canvas` )
    : String body ( json_stringify arr )
    : HttpResponse r ( response_text 200 ( string_data body ) )
    ( response_set_header r `Content-Type` `application/json; charset=utf-8` )
    ^ r
}

// ── /build_target — generic cross-compile via zig cc ───────────────

// Resolve target_id → (zig triple, static-flag, libs string).
// Returns empty triple when the id is unknown (caller emits 400).
@ __zig_triple_for s id → s {
    ? ( nurl_str_eq id `linux-x64-musl` ) { ^ `x86_64-linux-musl` } {}
    ? ( nurl_str_eq id `linux-arm64-musl` ) { ^ `aarch64-linux-musl` } {}
    ? ( nurl_str_eq id `linux-arm64-gnu` ) { ^ `aarch64-linux-gnu.2.31` } {}
    ? ( nurl_str_eq id `linux-riscv64-musl` ) { ^ `riscv64-linux-musl` } {}
    ? ( nurl_str_eq id `macos-x64` ) { ^ `x86_64-macos-none` } {}
    ? ( nurl_str_eq id `macos-arm64` ) { ^ `aarch64-macos-none` } {}
    ^ ``
}

// Is this target x86-64? The `simd` prefix expands to an x86-64-v3
// clone plus a CPUID dispatcher, and nurlc emits no target triple, so
// anything aimed elsewhere has to say what it is — `--target=aarch64`,
// whose crypto primitives lower to the ARMv8 Cryptographic Extension,
// or --no-cpu-dispatch — or clang answers with one "not a recognized
// feature for this target" line per feature per marked function.
@ __zig_is_x86_64 s id → b {
    ? ( nurl_str_eq id `linux-x64-musl` ) { ^ T } {}
    ? ( nurl_str_eq id `macos-x64` ) { ^ T } {}
    ^ F
}

@ __zig_is_arm64 s id → b {
    ? ( nurl_str_eq id `linux-arm64-musl` ) { ^ T } {}
    ? ( nurl_str_eq id `linux-arm64-gnu` ) { ^ T } {}
    ? ( nurl_str_eq id `macos-arm64` ) { ^ T } {}
    ^ F
}

// The nurlc flag that names a cross target's architecture, or `` for
// x86-64 (the nurlc here is an x86-64 one).
@ __zig_cpu_flag s id → s {
    ? ( __zig_is_x86_64 id ) { ^ `` } {}
    ? ( __zig_is_arm64 id ) { ^ `--target=aarch64` } {}
    ^ `--no-cpu-dispatch`
}

@ __zig_is_static s id → b {
    ? ( nurl_str_eq id `linux-x64-musl` ) { ^ T } {}
    ? ( nurl_str_eq id `linux-arm64-musl` ) { ^ T } {}
    ? ( nurl_str_eq id `linux-riscv64-musl` ) { ^ T } {}
    ^ F
}

@ __zig_is_linux s id → b {
    ? ( nurl_str_eq id `linux-x64-musl` ) { ^ T } {}
    ? ( nurl_str_eq id `linux-arm64-musl` ) { ^ T } {}
    ? ( nurl_str_eq id `linux-arm64-gnu` ) { ^ T } {}
    ? ( nurl_str_eq id `linux-riscv64-musl` ) { ^ T } {}
    ^ F
}

@ h_build_target HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] POST /build_target\n` )
    : String body_str ( get_body_str req )
    : !Json JsonError root_res ( json_parse ( string_data body_str ) )
    ?? root_res {
        T root → {
            : s source ( get_common_json root `source` `` )
            : s target ( get_common_json root `target` `` )
            : s filename ( get_common_json root `filename` `main.nu` )
            ? ! ( build_filename_ok filename ) { ^ ( bad_filename_response ) } {}
            : s opt ( get_common_json root `opt` `-O2` )
            : s opt_lit ( opt_literal opt )
            ? == ( nurl_str_len opt_lit ) 0 { ^ ( bad_opt_response opt ) } {}
            ? == ( nurl_str_len source ) 0 { ^ ( response_text 400 `{"error":"source is required"}\n` ) } {}
            : s triple ( __zig_triple_for target )
            ? == ( nurl_str_len triple ) 0 {
                ^ ( response_text 400 `{"error":"unknown target id (see GET /targets)"}\n` )
            } {}
            // Caller-selectable compiler flags (allow-listed). Validated
            // here, at the top, so a bad one is a 400 rather than a build
            // that quietly did not do what was asked.
            : s __flags ( get_common_json root `flags` `` )
            : String __badf ( bad_nurlc_flag __flags )
            ? != 0 ( string_len __badf )
            {
                ^ ( bad_flag_response __badf ) } {}
            : b is_static ( __zig_is_static target )
            : b is_linux ( __zig_is_linux target )

            : String build_id ( create_build_id )
            : String build_dir ( path_join ( string_data ( get_output_dir ) ) ( string_data build_id ) )
            : !v IoErr dr ( dir_create ( string_data build_dir ) )
            ?? dr {
                T _ → {
                    : String ll_path ( path_join ( string_data build_dir ) `main.ll` )
                    : ~ String bin_name ( string_from filename )
                    ? ( string_ends_with bin_name `.nu` ) { : String tmp ( string_substr bin_name 0 - ( string_len bin_name ) 3 ) = bin_name tmp } {}
                    : String bin_path ( path_join ( string_data build_dir ) ( string_data bin_name ) )
                    : String rt_o ( get_runtime_target_o target )

                    : ( Vec s ) nurlc_args ( nurlc_stdin_args filename __flags )
                    : s cpu_flag ( __zig_cpu_flag target )
                    ? > ( nurl_str_len cpu_flag ) 0 { ( vec_push [s] nurlc_args cpu_flag ) } {}
                    : !Output ProcessErr nurlc_res ( run_nurlc ( string_data build_dir ) nurlc_args source )
                    ?? nurlc_res {
                        T n_out → {
                            : i n_rc ( output_exit_code n_out )
                            ? ( output_success n_out ) {
                                ( write_file ( string_data ll_path ) ( output_stdout n_out ) )
                                : ( Vec s ) zig_args ( vec_new [s] )
                                ( vec_push [s] zig_args `cc` )
                                ( vec_push [s] zig_args `-target` ) ( vec_push [s] zig_args triple )
                                ( vec_push [s] zig_args opt_lit )
                                ( vec_push [s] zig_args `-Wno-override-module` )
                                ? is_static { ( vec_push [s] zig_args `-static` ) } {}
                                ( vec_push [s] zig_args ( string_data ll_path ) )
                                ( vec_push [s] zig_args ( string_data rt_o ) )
                                ? is_linux { ( vec_push [s] zig_args `-lm` ) ( vec_push [s] zig_args `-lpthread` ) } {}
                                ( vec_push [s] zig_args `-o` ) ( vec_push [s] zig_args ( string_data bin_path ) )
                                : !Output ProcessErr zig_res ( run_tool ( string_data build_dir ) ( string_data ( get_zig ) ) zig_args )
                                ?? zig_res {
                                    T z_out → {
                                        : i z_rc ( output_exit_code z_out )
                                        : i n_so_bytes ( nurl_str_len ( output_stdout n_out ) )
                                        : s z_so ( output_stdout z_out )
                                        : s z_se ( output_stderr z_out )
                                        : s n_se ( output_stderr n_out )
                                        : String combined_stderr ( combine_stderr n_se z_se )

                                        : Json res ( json_obj_new )
                                        ( stamp_build_response res
                                        ? == z_rc 0 `ok` `error`
                                        ? == z_rc 0 `compiled nurl → zig target` `build failed (see stderr)`
                                        filename F
                                        n_rc n_se n_so_bytes
                                        z_rc z_so ( string_data combined_stderr ) )
                                        // Target-specific extras retained on top of the
                                        // shared shape (api/ uses BuildResponse without
                                        // them; harmless additions for inspection).
                                        ( json_obj_set res `target` ( json_str_lit target ) )
                                        ( json_obj_set res `triple` ( json_str_lit triple ) )

                                        ? == z_rc 0 {
                                            : !i IoErr bn_sz ( file_size ( string_data bin_path ) )
                                            ( json_obj_set res `binary_artifact`
                                            ( make_artifact_json ( string_data bin_name )
                                            ?? bn_sz { T s → s F _ → 0 } ( string_data build_id ) ) )
                                        } {}

                                        : String body ( json_stringify res )
                                        : HttpResponse hr ( response_text 200 ( string_data body ) )
                                        ( response_set_header hr `Content-Type` `application/json` )
                                        ^ hr
                                    }
                                    F _ → { ^ ( response_text 500 `{"error":"zig cc invocation failed"}\n` ) }
                                }
                            } {
                                : HttpResponse hr_err ( nurlc_failure_response filename ( output_exit_code n_out ) ( output_stderr n_out ) ( nurl_str_len ( output_stdout n_out ) ) )
                                ^ hr_err
                            }
                        }
                        F _ → { ^ ( response_text 500 `{"error":"nurlc failed"}\n` ) }
                    }
                }
                F _ → { ^ ( response_text 500 `{"error":"could not create build dir"}\n` ) }
            }
        }
        F _ → { ^ ( response_text 400 `{"error":"invalid json"}\n` ) }
    }
}

// ── Build handler (unikernel x86_64 PVH image) ───────────────────────
//
// One tool call: unikernel/build_unikernel.sh does nurlc + kernel-flag
// clang + the initfs embed + the PVH link, and since phase U0 it is
// loud on failure and safe to run concurrently — per-request --out-dir,
// shared flocked object cache (NURL_UNIKERNEL_CACHE, shipped warm in
// the image). The handler's own work is exactly: unpack the request,
// guard the initfs paths, run the tool, shape the reply.

// The two architectures this endpoint can build, and everything that
// differs between them, in one place: the build script, the qemu the
// smoke boot runs, the machine flags, and whether the clock has to be
// told its frequency. A third architecture adds a row here and a file
// in unikernel/boot — that is what the port surface being four files
// buys the layer above it.
@ __uk_arch_ok s arch → b {
    ^ | != 0 ( nurl_str_eq arch `x86_64` ) != 0 ( nurl_str_eq arch `aarch64` )
}

@ __uk_is_arm s arch → b { ^ != 0 ( nurl_str_eq arch `aarch64` ) }

// A guest argv is embedded in the kernel command line's `args="…"` token.
// The guest's cmdline reader ends that token at the next '"' and has no
// escape syntax (unikernel/boot: build_argv), so a quote in `args` would
// silently truncate the program's argv and hand the rest of it to the
// guest as command-line keys of its own. A control byte would break the
// displayed command across lines. Refuse both at the request boundary,
// before a build directory exists. `$`, backticks and `'` are fine: the
// returned command carries the argv as a single-quoted shell token
// (__sh_push_sq), and the guest copies them literally.
@ __uk_args_ok s args → b {
    : ( Slice u ) v ( slice_of_str args )
    : i n ( nurl_str_len args )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte v k )
        ? | < c 32 == c 34 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ get_unikernel_build_script s arch → String {
    ? ( __uk_is_arm arch ) {
        ^ ( env_var_or `NURL_UNIKERNEL_BUILD_ARM64`
        `/opt/nurl/unikernel/build_unikernel_arm64.sh` )
    } {}
    ^ ( env_var_or `NURL_UNIKERNEL_BUILD` `/opt/nurl/unikernel/build_unikernel.sh` )
}

@ get_qemu_path_for s arch → String {
    ? ( __uk_is_arm arch ) {
        ^ ( env_var_or `NURL_QEMU_ARM64` `/usr/bin/qemu-system-aarch64` )
    } {}
    ^ ( env_var_or `NURL_QEMU` `/usr/bin/qemu-system-x86_64` )
}

// An initfs key is a RELATIVE path that stays inside the archive: no
// leading slash, no backslash, no empty / "." / ".." segment. The tar
// is built with `tar -C dir .`, so a "../" key would write outside the
// build workspace before the guest ever saw it.
@ __initfs_path_ok s p → b {
    : ( Slice u ) p_v ( slice_of_str p )
    : i n ( nurl_str_len p )
    ? == n 0 { ^ F } {}
    ? == ( slice_byte p_v 0 ) 47 { ^ F } {}
    : ~ i k 0
    : ~ i seg 0
    // dots ≥ 0 while every byte of the segment so far is '.', −1 after
    // any other byte — "..." is a legal (if odd) name, "." and ".." are
    // path steps and are refused.
    : ~ i dots 0
    : ~ b ok T
    ~ & ok < k n {
        : i c ( slice_byte p_v k )
        ? == c 92 { = ok F } {}
        ? == c 47 {
            ? | == seg 0 & > dots 0 <= seg 2 { = ok F } {}
            = seg 0
            = dots 0
        } {
            = seg + seg 1
            ? == c 46 { ? >= dots 0 { = dots + dots 1 } {} } { = dots - 0 1 }
        }
        = k + k 1
    }
    ? & ok | == seg 0 & > dots 0 <= seg 2 { = ok F } {}
    ^ ok
}

// Append `val` to `out` as a single POSIX-shell token in single quotes,
// so it is safe to paste into a shell: nothing inside single quotes is
// special, so a value like $(…) or `…` cannot start a command
// substitution and a " cannot break out of its quoting. An embedded
// single quote is emitted with the classic '\'' idiom (close-quote,
// backslash-escaped quote, reopen-quote).
@ __sh_push_sq String out s val → v {
    : ( Slice u ) v_v ( slice_of_str val )
    : i n ( nurl_str_len val )
    ( string_push_char out 39 )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte v_v k )
        ? == c 39 {
            ( string_push_char out 39 )
            ( string_push_char out 92 )
            ( string_push_char out 39 )
            ( string_push_char out 39 )
        } {
            ( string_push_char out c )
        }
        = k + k 1
    }
    ( string_push_char out 39 )
}

// The boot command, exactly as unikernel/run_qemu.sh runs it — the
// flags the guest gate boots 20/20 with. `$(date +%s)` is left for the
// user's shell to fill (X.509 validity in the guest is checked against
// the told wallclock), and `args="…"` is the program's argv. The whole
// string is DISPLAY TEXT — the server never executes it, but the caller
// does: it is handed to them to paste into a shell, so the guest's argv
// (`args`), which the caller controls, is emitted as a single-quoted
// token (__sh_push_sq). Without that a value like $(touch /tmp/pwned)
// would run on the caller's machine the moment they ran the command.
@ __uk_boot_cmd s arch s elf_name s args b with_net → String {
    : b arm ( __uk_is_arm arch )
    : String c ( string_with_cap 512 )
    ? arm {
        // virt, not microvm; and force-legacy is needed on BOTH boards
        // (the virt default is legacy too, which cost a debugging
        // round). No tsc_khz=: CNTFRQ_EL0 states the frequency.
        ( string_push_str c `qemu-system-aarch64 -M virt -accel kvm -cpu max -m 64 -nodefaults -no-reboot -no-user-config -global virtio-mmio.force-legacy=false -serial stdio -display none` )
    } {
        ( string_push_str c `qemu-system-x86_64 -M microvm,acpi=off,rtc=off -accel kvm -cpu max -m 64 -nodefaults -no-reboot -no-user-config -global virtio-mmio.force-legacy=false -serial stdio -display none` )
    }
    ? with_net {
        ( string_push_str c ` -netdev user,id=n0,hostfwd=tcp:127.0.0.1:8080-:8080 -device virtio-net-device,netdev=n0` )
    } {}
    ( string_push_str c ` -kernel ` )
    ( string_push_str c elf_name )
    ( string_push_str c ` -append "` )
    ? arm {} { ( string_push_str c `tsc_khz=1000000 ` ) }
    ( string_push_str c `wallclock=$(date +%s)` )
    ? > ( nurl_str_len args ) 0 {
        // Close the double-quoted run (so $(date +%s) above still
        // expands), emit the caller's argv as an inert single-quoted
        // token, then reattach a literal `"` on each side so the guest
        // still receives args="…". Concatenated with no spaces, the
        // three pieces are one shell word.
        ( string_push_str c ` args=\\""` )
        ( __sh_push_sq c args )
        ( string_push_str c `\\"` )
    } {
        ( string_push_str c `"` )
    }
    ^ c
}

// ── Smoke boot (U3): prove the image boots, from inside the container ──
//
// TCG only — the container has no /dev/kvm — bounded by its own wall
// clock via timeout(1) and run with NO network device, so the guest can
// print and exit but never reach anything. A server program that would
// listen forever still proves it boots: the log holds everything it
// printed before the deadline and `exit` stays null. Concurrency is
// bounded by the compile gate the request already holds (≤ 4 boots),
// and the timeout's -k makes the kill unconditional.

@ get_qemu_path → String { ^ ( env_var_or `NURL_QEMU` `/usr/bin/qemu-system-x86_64` ) }

@ get_boot_secs → String { ^ ( env_var_or `NURL_UNIKERNEL_BOOT_SECS` `20` ) }

// Last `[nurl-exit] N` in the console, -1 if the guest never exited.
// nurl_str_find answers the FIRST hit, so the scan advances a borrowed
// pointer past each one — the last hit wins, which matters because a
// program's own output may legitimately contain the marker text.
unsafe @ __uk_exit_code s log → i {
    : ~ i best - 0 1
    : ~ s cur log
    : ~ b more T
    ~ more {
        : i at ( nurl_str_find cur `[nurl-exit] ` )
        ? < at 0 { = more F } {
            : s tail # s + # i cur + at 12
            : ( Slice u ) tail_v ( slice_of_str tail )
            : i tn ( nurl_str_len tail )
            : ~ i v 0
            : ~ i k 0
            : ~ b digits F
            : ~ b run T
            ~ & run < k tn {
                : i c ( slice_byte tail_v k )
                ? & >= c 48 <= c 57 {
                    = v + * v 10 - c 48
                    = digits T
                    = k + k 1
                } { = run F }
            }
            ? digits { = best v } {}
            = cur # s + # i cur + at 1
        }
    }
    ^ best
}

@ __uk_smoke_boot s arch s elf_path s uargs → Json {
    : b arm ( __uk_is_arm arch )
    : Json o ( json_obj_new )
    : String qemu ( get_qemu_path_for arch )
    ? ! ( file_exists ( string_data qemu ) ) {
        ( json_obj_set o `ran` ( json_bool F ) )
        ( json_obj_set o `error` ( json_str_lit `qemu is not available in this deployment` ) )
        ^ o
    } {}
    : String secs ( get_boot_secs )
    : String append ( string_with_cap 256 )
    // No tsc_khz= on AArch64: the generic timer states its own
    // frequency, so the x86 handshake is an x86 quirk.
    ? arm {} { ( string_push_str append `tsc_khz=1000000 ` ) }
    ( string_push_str append `wallclock=` )
    ( string_push_str append ( nurl_str_int / ( now_ms ) 1000 ) )
    ? > ( nurl_str_len uargs ) 0 {
        ( string_push_str append ` args="` )
        ( string_push_str append uargs )
        ( string_push_str append `"` )
    } {}
    : ( Vec s ) qa ( vec_new [s] )
    ? arm {
        ( vec_push [s] qa `-M` ) ( vec_push [s] qa `virt` )
    } {
        ( vec_push [s] qa `-M` ) ( vec_push [s] qa `microvm,acpi=off,rtc=off` )
    }
    ( vec_push [s] qa `-accel` ) ( vec_push [s] qa `tcg` )
    ( vec_push [s] qa `-cpu` ) ( vec_push [s] qa `max` )
    ( vec_push [s] qa `-m` ) ( vec_push [s] qa `64` )
    ( vec_push [s] qa `-nodefaults` )
    ( vec_push [s] qa `-no-reboot` )
    ( vec_push [s] qa `-no-user-config` )
    ( vec_push [s] qa `-global` ) ( vec_push [s] qa `virtio-mmio.force-legacy=false` )
    ( vec_push [s] qa `-serial` ) ( vec_push [s] qa `stdio` )
    ( vec_push [s] qa `-display` ) ( vec_push [s] qa `none` )
    // A relocated qemu (not installed under /usr) finds its firmware
    // only when told where — the packaged one never needs this.
    : String share ( env_var_or `NURL_QEMU_SHARE` `` )
    // (the same override serves both architectures — one qemu install)
    ? > ( string_len share ) 0 {
        ( vec_push [s] qa `-L` ) ( vec_push [s] qa ( string_data share ) )
    } {}
    ( vec_push [s] qa `-kernel` ) ( vec_push [s] qa elf_path )
    ( vec_push [s] qa `-append` ) ( vec_push [s] qa ( string_data append ) )
    // Under the sandbox like every build tool: qemu reads the image in
    // the build directory and its firmware under /usr, nothing else.
    : String boot_dir ( path_dirname elf_path )
    : !Output ProcessErr br ( run_tool_timed ( string_data boot_dir ) ( string_data secs ) ( string_data qemu ) qa `` )
    ?? br {
        T bout → {
            : i brc ( output_exit_code bout )
            // The UART's CRLF is transport, not content; and a hostile
            // program can print for ever, so the log is capped.
            : s raw_log ( output_stdout bout )
            : ( Slice u ) raw_log_v ( slice_of_str raw_log )
            : i rl ( nurl_str_len raw_log )
            : i cap ? > rl 65536 65536 rl
            : String log ( string_with_cap + cap 1 )
            : ~ i k 0
            ~ < k cap {
                : i c ( slice_byte raw_log_v k )
                ? != c 13 { ( string_push_char log c ) } {}
                = k + k 1
            }
            : i gexit ( __uk_exit_code ( string_data log ) )
            ( json_obj_set o `ran` ( json_bool T ) )
            ( json_obj_set o `timed_out` ( json_bool ? == brc 124 T F ) )
            ( json_obj_set o `log` ( json_str_lit ( string_data log ) ) )
            ? >= gexit 0 {
                ( json_obj_set o `exit` ( json_int gexit ) )
            } {
                ( json_obj_set o `exit` ( json_null ) )
            }
            ( json_obj_set o `truncated` ( json_bool ? > rl 65536 T F ) )
            // qemu's OWN complaints (bad firmware path, bad flags) are
            // stderr, not console — without this a failed boot is an
            // empty log and nothing to debug with.
            ( json_obj_set o `qemu_stderr` ( json_str_lit ( output_stderr bout ) ) )
        }
        F _ → {
            ( json_obj_set o `ran` ( json_bool F ) )
            ( json_obj_set o `error` ( json_str_lit `boot process failed to start` ) )
        }
    }
    ^ o
}

@ h_build_unikernel HttpRequest req Params params → HttpResponse {
    ( nurl_print `[srv] POST /build_unikernel\n` )
    : String body_str ( get_body_str req )
    : !Json JsonError root_res ( json_parse ( string_data body_str ) )
    ?? root_res {
        T root → {
            : s source ( get_common_json root `source` `` )
            ? == ( nurl_str_len source ) 0 { ^ ( response_text 400 `{"error":"source is required"}\n` ) } {}
            : s filename ( get_common_json root `filename` `main.nu` )
            ? ! ( build_filename_ok filename ) { ^ ( bad_filename_response ) } {}
            : s uargs ( get_common_json root `args` `` )
            ? ! ( __uk_args_ok uargs ) {
                ^ ( response_text 400 `{"error":"args must not contain double quotes or control characters: the guest reads args=\"…\" up to the next double quote and has no escape syntax, so the rest of the argv would be lost"}\n` )
            } {}
            // Which machine. x86_64 stays the default: it is what every
            // caller written before this field asked for, and a silent
            // change of architecture would be the worst kind of
            // compatibility break — the image builds, downloads, and
            // does not boot.
            : s arch ( get_common_json root `arch` `x86_64` )
            ? ! ( __uk_arch_ok arch ) {
                ^ ( response_text 400 `{"error":"arch must be \"x86_64\" or \"aarch64\""}\n` )
            } {}
            : ~ b want_boot F
            ?? ( json_obj_get root `boot` ) { T bj → { = want_boot ( json_as_bool bj ) } F → {} }

            : String build_id ( create_build_id )
            : String build_dir ( path_join ( string_data ( get_output_dir ) ) ( string_data build_id ) )
            : !v IoErr dr ( dir_create ( string_data build_dir ) )
            ?? dr {
                T _ → {
                    : String nu_path ( path_join ( string_data build_dir ) filename )
                    ( write_file ( string_data nu_path ) source )
                    : ~ String elf_name ( string_from filename )
                    ? ( string_ends_with elf_name `.nu` ) { : String tmp ( string_substr elf_name 0 - ( string_len elf_name ) 3 ) = elf_name tmp } {}
                    ( string_push_str elf_name `.elf` )
                    : String elf_path ( path_join ( string_data build_dir ) ( string_data elf_name ) )

                    // The optional baked-in filesystem: {"files": {"etc/x": base64}}.
                    : String fs_dir ( path_join ( string_data build_dir ) `initfs` )
                    : ~ b fs_used F
                    : ~ b fs_bad F
                    ?? ( json_obj_get root `files` ) {
                        T fo → {
                            : ( Vec String ) keys ( json_obj_keys fo )
                            : i nk ( vec_len [String] keys )
                            : ~ i ki 0
                            ~ & ! fs_bad < ki nk {
                                : s key ?? ( vec_get [String] keys ki ) { T ks → ( string_data ks ) F → `` }
                                ? ! ( __initfs_path_ok key ) { = fs_bad T } {
                                    ?? ( json_obj_get fo key ) {
                                        T fv → {
                                            ?? ( b64_decode_vec ( json_str_data fv ) ) {
                                                T bytes → {
                                                    : String fpath ( path_join ( string_data fs_dir ) key )
                                                    : String fdir ( path_dirname ( string_data fpath ) )
                                                    : !v IoErr mk ( dir_create_all ( string_data fdir ) )
                                                    ?? mk {
                                                        T _ → {
                                                            : !v IoErr wr ( write_file_bytes ( string_data fpath ) bytes )
                                                            ?? wr { T _ → { = fs_used T } F _ → { = fs_bad T } }
                                                        }
                                                        F _ → { = fs_bad T }
                                                    }
                                                }
                                                F _ → { = fs_bad T }
                                            }
                                        }
                                        F → { = fs_bad T }
                                    }
                                }
                                = ki + ki 1
                            }
                        }
                        F → {}
                    }
                    ? fs_bad {
                        ^ ( response_text 400 `{"error":"files: every key must be a relative path with no '..' segments, and every value valid base64"}\n` )
                    } {}

                    : ( Vec s ) targs ( vec_new [s] )
                    ( vec_push [s] targs ( string_data nu_path ) )
                    ( vec_push [s] targs `--out-dir` )
                    ( vec_push [s] targs ( string_data build_dir ) )
                    ( vec_push [s] targs `--name` )
                    ( vec_push [s] targs filename )
                    ? fs_used {
                        ( vec_push [s] targs `--fs` )
                        ( vec_push [s] targs ( string_data fs_dir ) )
                    } {}
                    : String script ( get_unikernel_build_script arch )
                    // The program may import files it baked into its own
                    // initfs, so this compile reads the build directory
                    // too — and nothing else outside the toolchain.
                    : String roots ( import_roots_kv ( string_data build_dir ) )
                    // The script runs nurlc without flags: the playground's
                    // nesting limit reaches it through the environment.
                    : String nest ( string_from `NURL_MAX_NESTING=` )
                    : String nest_n ( get_playground_max_nesting )
                    ( string_push_str nest ( string_data nest_n ) )
                    : ( Vec s ) kvs ( vec_new [s] )
                    ( vec_push [s] kvs ( string_data roots ) )
                    ( vec_push [s] kvs ( string_data nest ) )
                    : !Output ProcessErr t_res ( run_tool_env ( string_data build_dir ) kvs ( string_data script ) targs )

                    ?? t_res {
                        T t_out → {
                            : i t_rc ( output_exit_code t_out )
                            : Json res ( json_obj_new )
                            ( json_obj_set res `status` ( json_str_lit ? == t_rc 0 `ok` `error` ) )
                            ( json_obj_set res `message` ( json_str_lit ? == t_rc 0
                            ? ( __uk_is_arm arch )
                            `compiled nurl → bootable AArch64 unikernel image (QEMU virt)`
                            `compiled nurl → bootable x86_64 PVH unikernel image`
                            `build failed (see stderr)` ) )
                            ( json_obj_set res `filename` ( json_str_lit filename ) )
                            ( json_obj_set res `arch` ( json_str_lit arch ) )
                            ( json_obj_set res `script_returncode` ( json_int t_rc ) )
                            ( json_obj_set res `stderr` ( json_str_lit ( output_stderr t_out ) ) )
                            // The script's log carries nurlc's diagnostics (indented
                            // under its own header); the same structured view
                            // every other build tool answers with.
                            ( json_obj_set res `nurlc_errors` ( parse_nurlc_diagnostics ( output_stderr t_out ) ) )
                            ? == t_rc 0 {
                                ? want_boot {
                                    ( json_obj_set res `boot_result`
                                    ( __uk_smoke_boot arch ( string_data elf_path ) uargs ) )
                                } {}
                                : !i IoErr esz ( file_size ( string_data elf_path ) )
                                : i ebytes ?? esz { T sz → sz F _ → 0 }
                                ( json_obj_set res `elf_artifact`
                                ( make_artifact_json ( string_data elf_name ) ebytes ( string_data build_id ) ) )
                                ( json_obj_set res `image_bytes` ( json_int ebytes ) )
                                // On AArch64 the build also emits the flat
                                // `Image` — the container Firecracker and
                                // cloud-hypervisor take on this architecture,
                                // where x86 gives them the ELF's PVH note.
                                // Same program, second wrapper; offered only
                                // when the build actually produced one.
                                : ~ b have_image F
                                ? ( __uk_is_arm arch ) {
                                    : ~ String img_name ( string_from ( string_data elf_name ) )
                                    ? ( string_ends_with img_name `.elf` ) {
                                        : String t2 ( string_substr img_name 0 - ( string_len img_name ) 4 )
                                        = img_name t2
                                    } {}
                                    ( string_push_str img_name `.Image` )
                                    : String img_path ( path_join ( string_data build_dir ) ( string_data img_name ) )
                                    ? ( file_exists ( string_data img_path ) ) {
                                        : !i IoErr isz ( file_size ( string_data img_path ) )
                                        ( json_obj_set res `image_artifact`
                                        ( make_artifact_json ( string_data img_name )
                                        ?? isz { T sz → sz F _ → 0 } ( string_data build_id ) ) )
                                        = have_image T
                                    } {}
                                } {}
                                // How to run it: the plain command, and the
                                // networked variant for a program that serves
                                // (virtio-net + a host port forward).
                                : Json boot ( json_obj_new )
                                : String bc ( __uk_boot_cmd arch ( string_data elf_name ) uargs F )
                                : String bn ( __uk_boot_cmd arch ( string_data elf_name ) uargs T )
                                ( json_obj_set boot `qemu` ( json_str_lit ( string_data bc ) ) )
                                ( json_obj_set boot `qemu_net` ( json_str_lit ( string_data bn ) ) )
                                // The AArch64 notes come in two spellings,
                                // and which one is true depends on whether
                                // llvm-objcopy was on the builder's PATH.
                                // The build says so in its stderr ("no
                                // llvm-objcopy — skipped the flat Image")
                                // and then the notes told the reader to use
                                // an .Image that is not in the response —
                                // advice for a file that was never produced.
                                // `have_image` is the same fact the artifact
                                // list was already built from.
                                ( json_obj_set boot `notes` ( json_str_lit ? ( __uk_is_arm arch )
                                ? have_image
                                `Use -accel tcg on a machine without /dev/kvm. The hostfwd in qemu_net forwards host 127.0.0.1:8080 to guest port 8080 — edit both to your program's port. QEMU takes the .elf shown here; Firecracker and cloud-hypervisor take the .Image beside it (the flat container this architecture uses, where x86 uses the ELF's PVH note) and need an AArch64 host.`
                                `Use -accel tcg on a machine without /dev/kvm. The hostfwd in qemu_net forwards host 127.0.0.1:8080 to guest port 8080 — edit both to your program's port. QEMU takes the .elf shown here. This build produced NO flat .Image — llvm-objcopy was not on the builder's PATH (the build stderr says so) — so Firecracker and cloud-hypervisor, which take the .Image on this architecture, have nothing to boot from here: rebuild where llvm-objcopy exists, or objcopy -O binary the .elf yourself.`
                                `Use -accel tcg on a machine without /dev/kvm. Memory floor: a hello answers on -m 3, an HTTPS server on -m 4; -m 64 leaves headroom. The hostfwd in qemu_net forwards host 127.0.0.1:8080 to guest port 8080 — edit both to your program's port. The same .elf boots under Firecracker and cloud-hypervisor unchanged — all three read its PVH note.` ) )
                                ( json_obj_set res `boot` boot )
                            } {}
                            : String body ( json_stringify res )
                            : HttpResponse hr ( response_text 200 ( string_data body ) )
                            ( response_set_header hr `Content-Type` `application/json` )
                            ^ hr
                        }
                        F _ → { ^ ( response_text 500 `{"error":"unikernel build process failed to start"}\n` ) }
                    }
                }
                F _ → { ^ ( response_text 500 `{"error":"could not create build dir"}\n` ) }
            }
        }
        F err → { ^ ( response_text 400 `{"error":"invalid json"}\n` ) }
    }
}

// ═════════════════════════════════════════════════════════════════════
//
//   MCP (Model Context Protocol) — POST /mcp Streamable HTTP transport
//
// ═════════════════════════════════════════════════════════════════════
//
// Design notes — addressing the two reliability gaps the Python
// playground hit in production:
//
// 1. **Session persistence across container restarts.** Claude WebUI
//    connector lost its session every time the Cloudflare deployment
//    rolled, even when nothing playground-related changed. Root cause
//    was the Python MCP server validating Mcp-Session-Id against a
//    per-process in-memory set — a fresh pod = a fresh set = every
//    previously-issued sid rejected.
//
//    NURL approach: the session ID is **opaque to the server**. On the
//    first request (no Mcp-Session-Id header) we generate one and
//    return it in the response header; on every subsequent request we
//    echo whatever sid the client sends back, no validation. Clients
//    that connected before the restart keep working — their sid is
//    accepted verbatim. This is a deliberate trade against fully
//    stateful sessions (which MCP allows but doesn't require); for a
//    request/response RPC server with no per-session state to lose,
//    statelessness IS the correctness property.
//
// 2. **Burst handling.** Python MCP stalled under tightly-clustered
//    requests because the asyncio event loop serialised them through
//    one task. NURL piggybacks on `server_run_pool`'s 16 pthread
//    workers — each POST /mcp dispatches on its own thread, no
//    serialisation. JSON-RPC batches (top-level arrays) are also
//    supported by `stdlib/ext/mcp_http.nu`'s handler, routing each
//    sub-request through the dispatch and collecting non-notification
//    replies into an array response.
//
// Surface:
//   POST   /mcp  — single JSON-RPC request or batch array
//   GET    /mcp  — single-event SSE stub (`event: ready`) so clients
//                  detect the protocol. Continuous server-initiated
//                  notifications need a queue + chunked writer; v2.
//   DELETE /mcp  — 204 No Content (stateless tear-down).
//   OPTIONS /mcp — auto-handled by `http_router.nu` since the HEAD/
//                  OPTIONS support commit.
//
// 15 tools, 7 resources, 1 prompt — full Python parity.

// ── Helpers for tool argument extraction (borrowed `s`) ────────────

@ __mcp_args_get s key Json args s default → s {
    : ?Json v ( json_obj_get args key )
    ?? v {
        T j → {
            ^ ?? j {
                JStr s → ( string_data s )
                _ → default
            }
        }
        F _ → { ^ default }
    }
}

// Integer tool argument: JNum → i; absent / non-numeric → default.
@ __mcp_args_get_int s key Json args i default → i {
    : ?Json v ( json_obj_get args key )
    ?? v {
        T j → { ^ ?? ( json_num_as_i j ) { T n → n F _ → default } }
        F _ → { ^ default }
    }
}

// ── Tool schemas — small helpers keep the descriptor table terse.

// Schema: { source: string (required), filename: string (optional) }
@ __mcp_schema_source_filename → Json {
    : Json sc ( mcp_schema_obj )
    ( mcp_schema_prop sc `source` `string` `NURL source code (full file contents)` T )
    ( mcp_schema_prop sc `filename` `string` `The name diagnostics give the program (main.nu:6:12: …) and the stem of the built artifacts: one plain file name, [A-Za-z0-9._-]. Default main.nu.` F )
    ( mcp_schema_prop sc `flags` `string` `Space-separated nurlc flags, allow-listed: --lint (report an allocation nothing owns — the findings arrive in the compiler stderr of an otherwise normal build), --strict-borrowck, --no-strict-arity, --no-cpu-dispatch. Anything else is a 400, not a silent drop.` F )
    ^ sc
}

@ __mcp_schema_build_target → Json {
    : Json sc ( mcp_schema_obj )
    ( mcp_schema_prop sc `source` `string` `NURL source code (full file contents)` T )
    : Json __target_vals ( json_arr_new )
    ( json_arr_push __target_vals ( json_str_lit `linux-x64-musl` ) )
    ( json_arr_push __target_vals ( json_str_lit `linux-arm64-musl` ) )
    ( json_arr_push __target_vals ( json_str_lit `linux-arm64-gnu` ) )
    ( json_arr_push __target_vals ( json_str_lit `linux-riscv64-musl` ) )
    ( json_arr_push __target_vals ( json_str_lit `macos-x64` ) )
    ( json_arr_push __target_vals ( json_str_lit `macos-arm64` ) )
    ( mcp_schema_prop_enum sc `target` `string` `Cross-compile target id` __target_vals T )
    ( mcp_schema_prop sc `filename` `string` `The name diagnostics give the program (main.nu:6:12: …) and the stem of the built artifacts: one plain file name, [A-Za-z0-9._-]. Default main.nu.` F )
    ( mcp_schema_prop sc `flags` `string` `Space-separated nurlc flags, allow-listed: --lint (report an allocation nothing owns — the findings arrive in the compiler stderr of an otherwise normal build), --strict-borrowck, --no-strict-arity, --no-cpu-dispatch. Anything else is a 400, not a silent drop.` F )
    ^ sc
}

@ __mcp_schema_name → Json {
    : Json sc ( mcp_schema_obj )
    ( mcp_schema_prop sc `name` `string` `Relative path under the catalogue root (e.g. core/string.nu)` T )
    ^ sc
}

@ __mcp_schema_empty → Json { ^ ( mcp_schema_empty ) }

// ── Tool result helpers ─────────────────────────────────────────────

// Wrap raw text (or stringified JSON) as a single text-content tool
// result. The Claude UI renders text content monospace + verbatim,
// which is exactly what we want for source listings and JSON blobs.
@ __mcp_result_text s text → Json { ^ ( mcp_tool_result_text text ) }

@ __mcp_result_error s message → Json { ^ ( mcp_tool_result_error message ) }

// Read a file and return its content as a tool result. Captures
// large reads as one big text block — Claude's per-message size
// cap is the real bound here (~200 KB at time of writing).
@ __mcp_read_file_result s fpath → Json {
    : !( Vec u ) IoErr rd ( read_file_bytes fpath )
    ?? rd {
        T body → {
            : String s_body ( bytes_to_str body )
            : Json result ( __mcp_result_text ( string_data s_body ) )
            ^ result
        }
        F _ → { ^ ( __mcp_result_error `file not found` ) }
    }
}

// Recursively list every .nu file under `dir`, return as a JSON array
// of {name, path, bytes}. Reuses the same walker /stdlib + /tests use.
@ __mcp_list_files_result s dir → Json {
    : Json arr ( json_arr_new )
    ( msearch_walk_nu_files arr dir `` )
    : String body ( json_stringify arr )
    : Json result ( __mcp_result_text ( string_data body ) )
    ^ result
}

// ── Loopback HTTP for the 5 build tools ────────────────────────────
//
// Each build tool builds a {source, filename, [target]} body, POSTs
// it to its own HTTP endpoint on `NURL_MCP_LOOPBACK_URL` (default:
// this server's own port, get_mcp_loopback_url) and returns the response body verbatim as
// the tool result. Goes through the SAME handler the HTTP API
// uses — one canonical implementation, two interfaces. Each call
// crosses the worker-pool boundary (MCP request thread + /build
// thread), which the 16-worker default of server_run_pool handles
// trivially.

@ __mcp_build_endpoint s endpoint Json body → Json {
    : String body_s ( json_stringify body )
    : String url_base ( get_mcp_loopback_url )
    : String url ( string_with_cap + 64 ( string_len url_base ) )
    ( string_push_str url ( string_data url_base ) )
    ( string_push_str url endpoint )
    : !Response HttpErr r ( http_post ( string_data url ) ( string_data body_s ) `application/json` )
    ?? r {
        T resp → {
            : s text ( http_body_str resp )
            // A refused request (bad flag, bad filename, oversized body)
            // is a tool error, not a result the model should read as a
            // build that happened.
            ? >= ( http_status resp ) 400 { ^ ( __mcp_result_error text ) } {}
            : Json result ( __mcp_result_text text )
            ^ result
        }
        F e → {
            : String msg ( string_with_cap 64 )
            ( string_push_str msg `loopback build call failed: ` )
            ( string_push_str msg ( http_err_name e ) )
            : Json result ( __mcp_result_error ( string_data msg ) )
            ^ result
        }
    }
}

// `links_only` — set by the wasm tool: the handler then answers with
// wasm_artifact/ll_artifact download URLs and no inline base64 module,
// which would otherwise land verbatim in the calling model's context.
@ __mcp_tool_build_source_filename s endpoint b links_only Json args → Json {
    : s source ( __mcp_args_get `source` args `` )
    : s filename ( __mcp_args_get `filename` args `main.nu` )
    ? == ( nurl_str_len source ) 0 {
        ^ ( __mcp_result_error `argument 'source' is required` )
    } {}
    : Json body ( json_obj_new )
    ( json_obj_set body `source` ( json_str_lit source ) )
    ( json_obj_set body `filename` ( json_str_lit filename ) )
    ? ( __mcp_args_get_bool `run` args F ) { ( json_obj_set body `run` ( json_bool T ) ) } {}
    : s __flags ( __mcp_args_get `flags` args `` )
    ? != 0 ( nurl_str_len __flags ) { ( json_obj_set body `flags` ( json_str_lit __flags ) ) } {}
    ? links_only { ( json_obj_set body `links_only` ( json_bool T ) ) } {}
    : Json result ( __mcp_build_endpoint endpoint body )
    ^ result
}

// The native build tool's schema, with the opt-in `run`.
@ __mcp_schema_build_native → Json {
    : Json sc ( mcp_schema_obj )
    ( mcp_schema_prop sc `source` `string` `NURL source code (full file contents)` T )
    ( mcp_schema_prop sc `filename` `string` `The name diagnostics give the program (main.nu:6:12: …) and the stem of the built artifacts: one plain file name, [A-Za-z0-9._-]. Default main.nu.` F )
    ( mcp_schema_prop sc `run` `boolean` `Also run the compiled binary and return exit code, stdout, stderr. Unsandboxed code execution — disabled unless the operator set NURL_ALLOW_RUN=1 (asking while off returns an error, not a silent build). nurl_build_unikernel is the sandboxed alternative.` F )
    ( mcp_schema_prop sc `flags` `string` `Space-separated nurlc flags, allow-listed: --lint (report an allocation nothing owns — the findings arrive in the compiler stderr of an otherwise normal build), --strict-borrowck, --no-strict-arity, --no-cpu-dispatch. Anything else is a 400, not a silent drop.` F )
    ^ sc
}

@ __mcp_schema_build_unikernel → Json {
    : Json sc ( mcp_schema_obj )
    ( mcp_schema_prop sc `source` `string` `NURL source code (full file contents)` T )
    ( mcp_schema_prop sc `filename` `string` `The name diagnostics give the program (main.nu:6:12: …) and the stem of the built artifacts: one plain file name, [A-Za-z0-9._-]. Default main.nu.` F )
    ( mcp_schema_prop sc `args` `string` `The guest program's argv, passed on the kernel command line as args="…"` F )
    ( mcp_schema_prop sc `files` `object` `Optional read-only filesystem baked into the image: {"relative/path": "<base64>"} — no absolute paths, no ".." segments` F )
    ( mcp_schema_prop sc `boot` `boolean` `Boot the built image in the server (TCG, no network, ~20 s cap) and return the guest console. Default true — the boot log is the point of the tool.` F )
    : Json __arch_vals ( json_arr_new )
    ( json_arr_push __arch_vals ( json_str_lit `x86_64` ) )
    ( json_arr_push __arch_vals ( json_str_lit `aarch64` ) )
    ( mcp_schema_prop_enum sc `arch` `string` `Which machine: x86_64 (QEMU microvm / PVH) or aarch64 (QEMU virt). Default x86_64.` __arch_vals F )
    ^ sc
}

// The MCP twin of POST /build_unikernel. Boot defaults ON here — an
// agent cannot run qemu, so the guest console in the tool result is
// what turns "here is an ELF" into something it can iterate against.
@ __mcp_tool_build_unikernel_impl Json args → Json {
    : s source ( __mcp_args_get `source` args `` )
    : s filename ( __mcp_args_get `filename` args `main.nu` )
    : s uargs ( __mcp_args_get `args` args `` )
    ? == ( nurl_str_len source ) 0 { ^ ( __mcp_result_error `argument 'source' is required` ) } {}
    : Json body ( json_obj_new )
    ( json_obj_set body `source` ( json_str_lit source ) )
    ( json_obj_set body `filename` ( json_str_lit filename ) )
    ? > ( nurl_str_len uargs ) 0 { ( json_obj_set body `args` ( json_str_lit uargs ) ) } {}
    : s uarch ( __mcp_args_get `arch` args `x86_64` )
    ( json_obj_set body `arch` ( json_str_lit uarch ) )
    : ~ b boot T
    ?? ( json_obj_get args `boot` ) { T bj → { = boot ( json_as_bool bj ) } F → {} }
    ( json_obj_set body `boot` ( json_bool boot ) )
    // json_obj_get hands back a BORROW; the request body owns its
    // values, so the files object is cloned in.
    ?? ( json_obj_get args `files` ) { T fo → { ( json_obj_set body `files` ( json_clone fo ) ) } F → {} }
    : Json result ( __mcp_build_endpoint `/build_unikernel` body )
    ^ result
}

@ __mcp_tool_build_target_impl Json args → Json {
    : s source ( __mcp_args_get `source` args `` )
    : s target ( __mcp_args_get `target` args `` )
    : s filename ( __mcp_args_get `filename` args `main.nu` )
    ? == ( nurl_str_len source ) 0 { ^ ( __mcp_result_error `argument 'source' is required` ) } {}
    ? == ( nurl_str_len target ) 0 { ^ ( __mcp_result_error `argument 'target' is required` ) } {}
    : Json body ( json_obj_new )
    ( json_obj_set body `source` ( json_str_lit source ) )
    ( json_obj_set body `target` ( json_str_lit target ) )
    ( json_obj_set body `filename` ( json_str_lit filename ) )
    : s __flags ( __mcp_args_get `flags` args `` )
    ? != 0 ( nurl_str_len __flags ) { ( json_obj_set body `flags` ( json_str_lit __flags ) ) } {}
    : Json result ( __mcp_build_endpoint `/build_target` body )
    ^ result
}

// ── nurl_changelog — targeted CHANGELOG.md retrieval ────────────────
//
// CHANGELOG.md is ~240 KB and growing; dumping it whole into a model
// context to answer "when did X change?" wastes the window. This tool
// returns COMPLETE changelog entries — one top-level `- ` bullet plus a
// `[release] — date › category` provenance line — selected by
// AND-matched case-insensitive terms, optionally narrowed to one
// release. With no arguments it returns a compact index (releases +
// ent counts) so a model can orient itself with one cheap call.
// Output is byte-capped; a trailing note reports how many further
// matches were omitted so the model knows to refine, not re-read.

// Lowercase an owned copy of a borrowed `s`.
@ __lc_owned s raw → String {
    : String tmp ( string_from raw )
    : String lc ( string_to_lower tmp )
    ^ lc
}

@ __cl_is_ws i c → b { ^ | | | == c 10 == c 13 == c 32 == c 9 }

// True iff every non-empty term occurs in `hay_lc` (both lowercase).
@ __cl_terms_match String hay_lc ( Vec String ) terms → b {
    : i n ( vec_len [String] terms )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] terms k ) {
            T t → {
                ? & > ( string_len t ) 0 < ( nurl_str_find ( string_data hay_lc ) ( string_data t ) ) 0 { ^ F } {}
            }
            F _ → {}
        }
        = k + k 1
    }
    ^ T
}

// Total output cap (bytes) for one tool call. Entries average ~1-2 KB;
// 32 KB keeps even a generous `limit` from flooding the caller's
// context while still fitting ~15-25 full entries.
@ __cl_out_cap → i { ^ 32768 }

// Flush one accumulated ent: count it, run the release filter and the
// term match, and COLLECT matches (provenance, body, relevance score)
// into the m_* vectors — ranking and emission happen after the walk, so
// the byte cap keeps the most relevant entries, not merely the newest.
// `ctr` is the shared [total, matched] counter Vec (Vec is a shared
// boxed handle — mutations are visible to the caller). Clears `ent` so
// the caller can keep accumulating into the same String.
//
// Score: a term hitting the entry's TITLE (the bullet's first line)
// counts 3, anywhere else 1 — "when did csv quoting change" should
// surface the entry ABOUT csv quoting above every entry that merely
// mentions csv in passing.
@ __cl_flush String ent String cur_rel String cur_rel_lc String cur_cat
( Vec String ) terms String rel_lc ( Vec String ) m_prov ( Vec String ) m_body ( Vec i ) m_score ( Vec i ) ctr → v {
    ? > ( string_len ent ) 0 {
        // Trim trailing blank lines / whitespace off the body.
        : ~ i e ( string_len ent )
        ~ & > e 0 ( __cl_is_ws ( string_get ent - e 1 ) ) { = e - e 1 }
        : String body ( string_substr ent 0 e )

        : i total ?? ( vec_get [i] ctr 0 ) { T v → v F _ → 0 }
        ( vec_set [i] ctr 0 + total 1 )

        // Release filter: empty = all; else substring of the heading.
        : b rel_ok | == ( string_len rel_lc ) 0 >= ( nurl_str_find ( string_data cur_rel_lc ) ( string_data rel_lc ) ) 0
        ? rel_ok {
            // Provenance line, e.g. `[0.9.6] — 2026-06-08 › Fixed`.
            : String prov ( string_with_cap 64 )
            ( string_push_str prov ( string_data cur_rel ) )
            ? > ( string_len cur_cat ) 0 {
                ( string_push_str prov ` › ` )
                ( string_push_str prov ( string_data cur_cat ) )
            } {}
            // Match against provenance + body so terms like `fixed` or a
            // release date can hit the heading too.
            : String hay ( string_with_cap + + ( string_len prov ) ( string_len body ) 2 )
            ( string_push_str hay ( string_data prov ) )
            ( string_push_char hay 10 )
            ( string_push_str hay ( string_data body ) )
            : String hay_lc ( string_to_lower hay )
            ? ( __cl_terms_match hay_lc terms ) {
                : i matched ?? ( vec_get [i] ctr 1 ) { T v → v F _ → 0 }
                ( vec_set [i] ctr 1 + matched 1 )
                // Title = the body's first line.
                : ~ i te 0
                : i bn ( string_len body )
                ~ & < te bn != ( string_get body te ) 10 { = te + te 1 }
                : String title ( string_substr body 0 te )
                : String title_lc ( string_to_lower title )
                : ~ i score 0
                : i tn ( vec_len [String] terms )
                : ~ i tk 0
                ~ < tk tn {
                    ?? ( vec_get [String] terms tk ) {
                        T t → {
                            ? > ( string_len t ) 0 {
                                ? >= ( nurl_str_find ( string_data title_lc ) ( string_data t ) ) 0 {
                                    = score + score 3
                                } { = score + score 1 }
                            } {}
                        }
                        F _ → {}
                    }
                    = tk + tk 1
                }
                ( vec_push [String] m_prov ( string_from ( string_data prov ) ) )
                ( vec_push [String] m_body ( string_from ( string_data body ) ) )
                ( vec_push [i] m_score score )
            } {}
        } {}
        ( string_clear ent )
    } {}
}

// Walk the changelog line by line, accumulating top-level `- ` bullets.
// Continuation lines are indented or blank; a non-indented line that is
// not a bullet or heading (intro prose, the link-reference definitions
// at the bottom) terminates the open ent without joining it.
@ __changelog_entries String src ( Vec String ) terms String rel_lc ( Vec String ) m_prov ( Vec String ) m_body ( Vec i ) m_score ( Vec i ) ctr → v {
    : ( Vec String ) lines ( string_split src `\n` )
    : i nl ( vec_len [String] lines )
    : ~ String cur_rel ( string_from `` )
    : ~ String cur_rel_lc ( string_from `` )
    : ~ String cur_cat ( string_from `` )
    : String ent ( string_new )
    : ~ i li 0
    ~ < li nl {
        ?? ( vec_get [String] lines li ) {
            T line → {
                : i ln ( string_len line )
                ? ( string_starts_with line `## ` ) {
                    ( __cl_flush ent cur_rel cur_rel_lc cur_cat terms rel_lc m_prov m_body m_score ctr )
                    = cur_rel ( string_substr line 3 - ln 3 )
                    = cur_rel_lc ( string_to_lower cur_rel )
                    = cur_cat ( string_from `` )
                } {
                    ? ( string_starts_with line `### ` ) {
                        ( __cl_flush ent cur_rel cur_rel_lc cur_cat terms rel_lc m_prov m_body m_score ctr )
                        = cur_cat ( string_substr line 4 - ln 4 )
                    } {
                        // Both bullet styles appear in the file: `- ` in the
                        // 0.9.1+ sections, `* ` in the older ones.
                        ? | ( string_starts_with line `- ` ) ( string_starts_with line `* ` ) {
                            ( __cl_flush ent cur_rel cur_rel_lc cur_cat terms rel_lc m_prov m_body m_score ctr )
                            ( string_push_str ent ( string_data line ) )
                            ( string_push_char ent 10 )
                        } {
                            : ~ b is_cont F
                            ? == ln 0 { = is_cont T } {
                                : i c0 ( string_get line 0 )
                                ? | == c0 32 == c0 9 { = is_cont T } {}
                            }
                            ? is_cont {
                                ? > ( string_len ent ) 0 {
                                    ( string_push_str ent ( string_data line ) )
                                    ( string_push_char ent 10 )
                                } {}
                            } {
                                ( __cl_flush ent cur_rel cur_rel_lc cur_cat terms rel_lc m_prov m_body m_score ctr )
                            }
                        }
                    }
                }
            }
            F _ → {}
        }
        = li + li 1
    }
    ( __cl_flush ent cur_rel cur_rel_lc cur_cat terms rel_lc m_prov m_body m_score ctr )
}

@ __cl_idx_line String idx String rel i count → v {
    ( string_push_str idx ( string_data rel ) )
    ( string_push_str idx ` — ` )
    ( string_push_int idx count )
    ( string_push_str idx ` entries\n` )
}

// Index mode (no query, no release): release headings + entry counts.
@ __changelog_index_result String src → Json {
    : ( Vec String ) lines ( string_split src `\n` )
    : i nl ( vec_len [String] lines )
    : String idx ( string_with_cap 1024 )
    : ~ String cur_rel ( string_from `` )
    : ~ i cur_count 0
    : ~ i total 0
    : ~ i releases 0
    : ~ i li 0
    ~ < li nl {
        ?? ( vec_get [String] lines li ) {
            T line → {
                : i ln ( string_len line )
                ? ( string_starts_with line `## ` ) {
                    ? > ( string_len cur_rel ) 0 { ( __cl_idx_line idx cur_rel cur_count ) } {}
                    = cur_rel ( string_substr line 3 - ln 3 )
                    = cur_count 0
                    = releases + releases 1
                } {
                    ? | ( string_starts_with line `- ` ) ( string_starts_with line `* ` ) {
                        = cur_count + cur_count 1
                        = total + total 1
                    } {}
                }
            }
            F _ → {}
        }
        = li + li 1
    }
    ? > ( string_len cur_rel ) 0 { ( __cl_idx_line idx cur_rel cur_count ) } {}

    : String hdr ( string_with_cap + ( string_len idx ) 256 )
    ( string_push_str hdr `CHANGELOG.md — ` )
    ( string_push_int hdr releases )
    ( string_push_str hdr ` releases, ` )
    ( string_push_int hdr total )
    ( string_push_str hdr ` entries. Call again with 'query' (space-separated terms, ALL must match, case-insensitive) and/or 'release' (e.g. 0.9.6 or Unreleased) to fetch full entries; 'limit' defaults to 10.\n\n` )
    ( string_push_str hdr ( string_data idx ) )
    : Json result ( __mcp_result_text ( string_data hdr ) )
    ^ result
}

@ __mcp_tool_changelog Json args → Json {
    : s query ( __mcp_args_get `query` args `` )
    : s release ( __mcp_args_get `release` args `` )
    : b compact ( __mcp_args_get_bool `compact` args F )
    : ~ i limit ( __mcp_args_get_int `limit` args 10 )
    ? < limit 1 { = limit 1 } {}
    ? > limit 50 { = limit 50 } {}

    : String fp ( get_changelog_path )
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T bytes → {
            : String src ( bytes_to_str bytes )
            ? & == ( nurl_str_len query ) 0 == ( nurl_str_len release ) 0 {
                : Json r ( __changelog_index_result src )
                ^ r
            } {}

            : String q_lc ( __lc_owned query )
            : ( Vec String ) terms ( string_split q_lc ` ` )
            : String rel_lc ( __lc_owned release )
            : ( Vec String ) m_prov ( vec_new [String] )
            : ( Vec String ) m_body ( vec_new [String] )
            : ( Vec i ) m_score ( vec_new [i] )
            : ( Vec i ) ctr ( vec_new [i] )
            ( vec_push [i] ctr 0 ) ( vec_push [i] ctr 0 )
            ( __changelog_entries src terms rel_lc m_prov m_body m_score ctr )
            : i total ?? ( vec_get [i] ctr 0 ) { T v → v F _ → 0 }
            : i matched ?? ( vec_get [i] ctr 1 ) { T v → v F _ → 0 }

            // Rank: score descending, walk order (newest-first) among
            // equals. Insertion sort over an index array — 650 entries max.
            : ( Vec i ) order ( vec_new [i] )
            : ~ i oi 0
            ~ < oi matched {
                ( vec_push [i] order oi )
                = oi + oi 1
            }
            : ~ i si 1
            ~ < si matched {
                : i cur ?? ( vec_get [i] order si ) { T v → v F _ → 0 }
                : i cur_sc ?? ( vec_get [i] m_score cur ) { T v → v F _ → 0 }
                : ~ i sj si
                : ~ b moving T
                ~ & moving > sj 0 {
                    : i prev ?? ( vec_get [i] order - sj 1 ) { T v → v F _ → 0 }
                    : i prev_sc ?? ( vec_get [i] m_score prev ) { T v → v F _ → 0 }
                    ? < prev_sc cur_sc {
                        ( vec_set [i] order sj prev )
                        = sj - sj 1
                    } { = moving F }
                }
                ( vec_set [i] order sj cur )
                = si + si 1
            }

            // Emit: full text for the top `limit` (byte-capped); the rest
            // as one-line provenance+title so nothing relevant is invisible.
            : String out ( string_with_cap 4096 )
            : ~ i emitted 0
            : ~ b other_hdr F
            : ~ i ek 0
            ~ < ek matched {
                : i idx ?? ( vec_get [i] order ek ) { T v → v F _ → 0 }
                : ~ String prov ( string_new )
                ?? ( vec_get [String] m_prov idx ) { T v → { = prov v } F _ → {} }
                : ~ String bod ( string_new )
                ?? ( vec_get [String] m_body idx ) { T v → { = bod v } F _ → {} }
                ? & & ! compact < emitted limit < ( string_len out ) ( __cl_out_cap ) {
                    ( string_push_str out ( string_data prov ) )
                    ( string_push_char out 10 )
                    ( string_push_str out ( string_data bod ) )
                    ( string_push_str out `\n\n` )
                    = emitted + emitted 1
                } {
                    // Compact line: provenance — title (first line, ≤120 b).
                    ? < ( string_len out ) ( __cl_out_cap ) {
                        ? & ! compact ! other_hdr {
                            ( string_push_str out `Other matches (title only — fetch one with a narrower query):\n` )
                            = other_hdr T
                        } {}
                        ( string_push_str out `  · ` )
                        ( string_push_str out ( string_data prov ) )
                        ( string_push_str out ` — ` )
                        : i bn ( string_len bod )
                        : ~ i te 0
                        ~ & & < te bn < te 120 != ( string_get bod te ) 10 { = te + te 1 }
                        : ~ i j 0
                        ~ < j te {
                            ( string_push_char out ( string_get bod j ) )
                            = j + j 1
                        }
                        ? & < te bn != ( string_get bod te ) 10 { ( string_push_str out `…` ) } {}
                        ( string_push_char out 10 )
                        = emitted + emitted 1
                    } {}
                }
                = ek + ek 1
            }

            : String hdr ( string_with_cap + ( string_len out ) 256 )
            ( string_push_int hdr matched )
            ( string_push_str hdr ` of ` )
            ( string_push_int hdr total )
            ( string_push_str hdr ` changelog entries match` )
            ? > ( nurl_str_len query ) 0 {
                ( string_push_str hdr ` query '` )
                ( string_push_str hdr query )
                ( string_push_str hdr `'` )
            } {}
            ? > ( nurl_str_len release ) 0 {
                ( string_push_str hdr ` in release '` )
                ( string_push_str hdr release )
                ( string_push_str hdr `'` )
            } {}
            ( string_push_str hdr ` (ranked: title hits first).\n\n` )
            ( string_push_str hdr ( string_data out ) )
            ? == matched 0 {
                ( string_push_str hdr `No matches — terms are AND-ed substrings; try fewer or shorter terms, or call without arguments for the release index.\n` )
            } {}
            ? > matched emitted {
                ( string_push_str hdr `… ` )
                ( string_push_int hdr - matched emitted )
                ( string_push_str hdr ` more matching entries omitted (byte cap) — narrow the query or filter by release.\n` )
            } {}
            : Json result ( __mcp_result_text ( string_data hdr ) )
            ^ result
        }
        F _ → { ^ ( __mcp_result_error `CHANGELOG.md not found` ) }
    }
}

@ __mcp_schema_changelog → Json {
    : Json sc ( mcp_schema_obj )
    ( mcp_schema_prop sc `query` `string` `Space-separated search terms; an entry matches only if EVERY term occurs in it (case-insensitive substring). Omit together with 'release' to get the release index.` F )
    ( mcp_schema_prop sc `release` `string` `Restrict to one release, e.g. '0.9.6' or 'Unreleased' (substring match on the release heading).` F )
    ( mcp_schema_prop sc `limit` `integer` `Maximum entries to return (default 10, max 50). Output is also byte-capped at 32 KB.` F )
    ^ sc
}

// Boolean tool argument: JSON true/false → b; absent / other → default.
@ __mcp_args_get_bool s key Json args b default → b {
    : ?Json v ( json_obj_get args key )
    ?? v {
        T j → { ^ ? ( json_is_bool j ) ( json_as_bool j ) default }
        F _ → { ^ default }
    }
}

// ── nurl_api — a module's API surface, or a search across all of them ─
//
// nurl_read_stdlib returns whole modules; ext/csv.nu is 63 KB of which
// an agent usually needs the ~11 KB doc surface — signatures, doc
// comments, full type definitions — or just the three declarations that
// match a question. `module` renders one module through nurldoc (no
// function bodies; `__`-private helpers omitted). `query` AND-matches
// terms against every stdlib module's declaration blocks (signature +
// doc comment + type definition) and returns the matching blocks.

// ── 0-hit widening: examples + the package registry ──────────────────
//
// A model asking "is there anything about X" should not need a second
// tool call when the stdlib has no declaration for X. On a 0-hit query
// any term that exactly names a stdlib module ('csv' → ext/csv.nu)
// returns that module's whole API surface first; otherwise the same
// AND-terms are matched against each example FILE (path + content —
// examples are whole programs, so file granularity is the useful one)
// and against the registry (per-term name/description search,
// de-duplicated), and whatever exists is appended to the reply.

@ __mcp_tool_api Json args → Json {
    : s module ( __mcp_args_get `module` args `` )
    : s query ( __mcp_args_get `query` args `` )
    : s package ( __mcp_args_get `package` args `` )
    : s version ( __mcp_args_get `version` args `` )
    // A PUBLISHED registry package's API surface — nurldoc over its src/*.nu,
    // streamed from the tarball, same engine as the stdlib `module` path.
    // Package function/type names are not otherwise searchable, so this is the
    // step after a registry hit (nurl_grep where='packages' / a 0-hit query).
    ? > ( nurl_str_len package ) 0 {
        : String rb0 ( msearch_default_registry )
        ?? ( msearch_api_package ( string_data rb0 ) package version module ) {
            T md0 → {
                // Prepend the import recipe: the module headings below are
                // '# <mod>.nu'; a program adds the package to its nurl.toml
                // [dependencies] and imports one as $ `deps/<name>/src/<module>`.
                // The bridge from reading the API to a working build.
                : String hint ( string_from `To USE this package: add it to your project's nurl.toml [dependencies] ({"` )
                ( string_push_str hint package )
                ( string_push_str hint `" = "^<version>"}), then import a module as  $ ` )
                ( string_push_char hint 96 )
                ( string_push_str hint `deps/` )
                ( string_push_str hint package )
                ( string_push_str hint `/src/<MODULE>` )
                ( string_push_char hint 96 )
                ( string_push_str hint `.\n\n` )
                ( string_push_str hint ( string_data md0 ) )
                : Json r0 ( __mcp_result_text ( string_data hint ) )
                ^ r0
            }
            F why → { ^ ( __mcp_result_error ( string_data why ) ) }
        }
    } {}
    ? > ( nurl_str_len module ) 0 {
        ? ! ( __user_rel_ok module ) { ^ ( __mcp_result_error `bad 'module'` ) } {}
        : String sd ( get_stdlib_dir )
        : String md ( msearch_api_module ( string_data sd ) module )
        ? == ( string_len md ) 0 {
            ^ ( __mcp_result_error `module not found — 'module' is a path from nurl_list_stdlib, e.g. ext/csv.nu` )
        } {}
        : Json r ( __mcp_result_text ( string_data md ) )
        ^ r
    } {}
    ? == ( nurl_str_len query ) 0 {
        ^ ( __mcp_result_error `pass one of: 'module' (a stdlib path, e.g. ext/csv.nu), 'package' (a registry package name, e.g. nn), or 'query' (search terms). To read what a registry package exposes, use package=<name> (from a nurl_grep hit).` )
    } {}
    : String sd ( get_stdlib_dir )
    : String ed ( get_examples_dir )
    : String rb ( msearch_default_registry )
    : String text ( msearch_api_query ( string_data sd ) ( string_data ed ) ( string_data rb ) query )
    : Json result ( __mcp_result_text ( string_data text ) )
    ^ result
}

// ── nurl_docs — the docs/ prose tree ─────────────────────────────────
//
// nurl_api answers "what is the signature", never "who frees this" or
// "which cipher suites ship" — those live in docs/MEMORY.md and
// docs/CRYPTO.md; without this tool they were invisible to an
// MCP-only agent, which then guessed.
// No 'name' lists the tree (path, size, title); a 'name' returns that
// document, matched forgivingly ('MEMORY', 'memory.md', 'docs/MEMORY.md'
// all land on the same file) and paged with 'offset' when it is large.

@ __mcp_tool_docs Json args → Json {
    : s name ( __mcp_args_get `name` args `` )
    : s section ( __mcp_args_get `section` args `` )
    : s query ( __mcp_args_get `query` args `` )
    : b outline ( __mcp_args_get_bool `outline` args F )
    : i offset ( __mcp_args_get_int `offset` args 0 )
    : String dd ( get_docs_dir )
    ?? ( msearch_docs_tool ( string_data dd ) name section query outline offset ) {
        T text → { ^ ( __mcp_result_text ( string_data text ) ) }
        F why → { ^ ( __mcp_result_error ( string_data why ) ) }
    }
}

// ── nurl_read_roadmap — ROADMAP.md by heading ──────────────────────
//
// The same outline/section/query engine as nurl_docs, so "is X
// planned?" reads one section; no arguments returns the whole file.
@ __mcp_tool_roadmap Json args → Json {
    : String fp ( get_roadmap_path )
    ?? ( msearch_file_tool ( string_data fp ) `ROADMAP.md`
    ( __mcp_args_get `section` args `` ) ( __mcp_args_get `query` args `` )
    ( __mcp_args_get_bool `outline` args F ) ( __mcp_args_get_int `offset` args 0 ) ) {
        T text → { ^ ( __mcp_result_text ( string_data text ) ) }
        F why → { ^ ( __mcp_result_error ( string_data why ) ) }
    }
}

@ __mcp_schema_roadmap → Json {
    : Json sc ( mcp_schema_obj )
    ( mcp_schema_prop sc `outline` `boolean` `Return the heading map (section titles + byte sizes) instead of the text — the cheap first call.` F )
    ( mcp_schema_prop sc `section` `string` `Return ONE section — by heading words ('soundness', 'release readiness', 'non-goals') or number. A miss replies with the outline.` F )
    ( mcp_schema_prop sc `query` `string` `Search the roadmap's sections (whole words, ranked; heading hits outrank body hits) and return the best with their section= keys — e.g. 'release signing'.` F )
    ( mcp_schema_prop sc `offset` `integer` `Byte offset for paging the whole file (no other argument).` F )
    ^ sc
}

@ __mcp_schema_docs → Json {
    : Json sc ( mcp_schema_obj )
    ( mcp_schema_prop sc `name` `string` `Which document, e.g. 'MEMORY.md', 'dev/COMPILER_INTERNALS.md' ('docs/' prefix and '.md' optional, case-insensitive), or the mechanized proof's: 'formal/CLAIM.md' (what is proved), 'formal/RULES.md' (formal rule ↔ compiler rule), 'formal/corpus/map.tsv' (hole probe → formal rule/phase → nurlc verdict; with query= it returns the matching rows). Omit to list every document.` F )
    ( mcp_schema_prop sc `section` `string` `Return ONE section of 'name' — by number ('7.4'; '2' includes its 2.x subsections) or by heading words ('move checking'). The cheap way to answer a specific question; a miss replies with the outline.` F )
    ( mcp_schema_prop sc `outline` `boolean` `With 'name': return that document's heading map (section titles + byte sizes) instead of its text, so you can pick a 'section' without reading the document first.` F )
    ( mcp_schema_prop sc `query` `string` `Search every section of every document (whole-word, ranked, heading hits outrank body hits); returns the best few with their 'section=' keys. Use when you know the question but not the document. With 'name': search that one document — the rows of a table (formal/corpus/map.tsv query='h274').` F )
    ( mcp_schema_prop sc `offset` `integer` `Byte offset for paging (default 0; replies cap at 48 KB and print the next offset). Prefer 'section' or 'query'.` F )
    ^ sc
}

@ __mcp_schema_api → Json {
    : Json sc ( mcp_schema_obj )
    ( mcp_schema_prop sc `module` `string` `Render ONE installed-stdlib module's API surface (signatures, doc comments, full type definitions — no function bodies). A nurl_list_stdlib path, e.g. 'ext/csv.nu'. With 'package': which of the package's modules to render — 'txn', or several as 'txn,db' (the package reply's index lists them).` F )
    ( mcp_schema_prop sc `package` `string` `A published registry package's API surface, rendered from its tarball — the step after a registry hit, since package symbol names are not otherwise searchable. E.g. 'nn'. The reply opens with the package's module index (each module's surface size and opening line); a package too large for one reply answers with the index alone — then pass 'module'.` F )
    ( mcp_schema_prop sc `version` `string` `Optional package version (e.g. '0.1.1'); defaults to the latest. Only meaningful with 'package'.` F )
    ( mcp_schema_prop sc `query` `string` `Declaration search: space- or comma-separated terms, ALL must occur (case-insensitive) in signature + doc comment + module path. Keep one call to ONE concept (2–4 related terms, e.g. 'string lowercase'). Zero-hit fallbacks run in order: a term that exactly names a module ('csv', 'csv.nu', 'ext/csv.nu') returns that whole surface — never cut mid-module, and the reply ends by listing any term it did not search; then a whole-word OR ranked by coverage; then examples + registry. Ignored when 'module' or 'package' is set.` F )
    ^ sc
}

// ── nurl_grep — substring search across the corpora an agent has ──────
//
// grep for the toolchain's source surfaces: stdlib modules, examples,
// compiler tests — `path:line: text` per hit, per-file and total caps —
// plus the package registry (name + description via /api/v1/search), so
// "is there already a package for X" is one cheap call instead of a
// catalogue crawl.

@ __mcp_tool_grep Json args → Json {
    : s pattern ( __mcp_args_get `pattern` args `` )
    : s where_s ( __mcp_args_get `where` args `all` )
    ? == ( nurl_str_len pattern ) 0 {
        ^ ( __mcp_result_error `missing 'pattern'` )
    } {}
    : b word ( __mcp_args_get_bool `word` args F )
    : b all != 0 ( nurl_str_eq where_s `all` )
    : b w_stdlib | all >= ( nurl_str_find where_s `stdlib` ) 0
    : b w_examples | all >= ( nurl_str_find where_s `example` ) 0
    : b w_tests | all >= ( nurl_str_find where_s `test` ) 0
    : b w_packages | all >= ( nurl_str_find where_s `package` ) 0
    : ~ String sd ( string_new )
    ? w_stdlib { = sd ( get_stdlib_dir ) } {}
    : ~ String ed ( string_new )
    ? w_examples { = ed ( get_examples_dir ) } {}
    : ~ String td ( string_new )
    ? w_tests { = td ( get_tests_dir ) } {}
    : ~ String rb ( string_new )
    ? w_packages { = rb ( msearch_default_registry ) } {}
    : String text ( msearch_grep pattern word ( string_data sd ) ( string_data ed ) ( string_data td ) ( string_data rb ) )
    : Json result ( __mcp_result_text ( string_data text ) )
    ^ result
}

@ __mcp_schema_grep → Json {
    : Json sc ( mcp_schema_obj )
    ( mcp_schema_prop sc `pattern` `string` `Case-insensitive substring to find. Results are path:line: text.` T )
    ( mcp_schema_prop sc `where` `string` `Scope: 'stdlib', 'examples', 'tests', 'packages' (registry name+description search), or 'all' (default). Combine with commas, e.g. 'stdlib,examples'.` F )
    ( mcp_schema_prop sc `word` `boolean` `true = only word-boundary lines, in-word tail dropped (rarely needed — results already rank boundary-first). Local corpora only.` F )
    ^ sc
}

// ── Tool dispatch by name ──────────────────────────────────────────

// ── Tool helpers the registrations share ─────────────────────────────
//
// `dir` / `path` arrive OWNED from a get_*_dir / get_*_path call, so
// each helper frees what it was handed — the registration site is a
// one-line closure with nowhere to put a free.

@ __mcp_list_dir_result String dir → Json {
    : Json result ( __mcp_list_files_result ( string_data dir ) )
    ^ result
}

@ __mcp_read_owned_path String fp → Json {
    : Json result ( __mcp_read_file_result ( string_data fp ) )
    ^ result
}

// Read `args.name` under `dir`. Refuses `..` segments to stop
// directory traversal — the same defensive shape h_static* uses.
@ __mcp_read_under String dir Json args → Json {
    : s rel ( __mcp_args_get `name` args `` )
    ? ! ( __user_rel_ok rel ) {
        ^ ( __mcp_result_error `bad or missing 'name'` )
    } {}
    : String fp ( path_join ( string_data dir ) rel )
    : Json result ( __mcp_read_file_result ( string_data fp ) )
    ^ result
}

// ── Resources ────────────────────────────────────────────────────────
//
// The three catalogue LISTINGS are exact URIs; the three per-file
// families are TEMPLATES. Both halves were advertised on /mcp-info
// before this, but only the exact six were ever served: reading
// `nurl://stdlib/core/string.nu` returned `{"contents":[]}` — an empty
// success, which a client reads as "exists, and is empty". They are
// registered as templates now, so `resources/templates/list` announces
// them and a read reaches the same file the nurl_read_* tools do.

@ __mcp_res_text s mime String body → Json {
    : Json out ( json_obj_new )
    ( json_obj_set out `mimeType` ( json_str_lit mime ) )
    ( json_obj_set out `text` ( json_str_lit ( string_data body ) ) )
    ^ out
}

@ __mcp_res_file s mime String fp → Json {
    : !( Vec u ) IoErr rd ( read_file_bytes ( string_data fp ) )
    ?? rd {
        T body → {
            : String s_body ( bytes_to_str body )
            ^ ( __mcp_res_text mime s_body )
        }
        F _ → { ^ ( json_null ) }
    }
}

// A catalogue listing, as the JSON array /stdlib and /tests serve.
@ __mcp_res_listing String dir → Json {
    : Json arr ( json_arr_new )
    ( msearch_walk_nu_files arr ( string_data dir ) `` )
    : String body ( json_stringify arr )
    ^ ( __mcp_res_text `application/json` body )
}

// One file under `dir`, named by the template variable. A traversal
// attempt or a missing file returns a non-object, which the facade
// turns into -32002 rather than an empty success.
@ __mcp_res_under String dir Json arg → Json {
    : ~ s rel ``
    ?? ( json_obj_get arg `variable` ) {
        T v → { = rel ( json_as_str v ) }
        F _ → {}
    }
    ? ! ( __user_rel_ok rel ) {
        ^ ( json_null )
    } {}
    : String fp ( path_join ( string_data dir ) rel )
    ^ ( __mcp_res_file `text/plain` fp )
}

@ __mcp_register_resources McpServer srv → v {
    ( mcp_server_add_resource srv `nurl://readme` `README` `text/markdown`
    `Project overview + syntax cheat sheet.`
    \ → Json { ^ ( __mcp_res_file `text/markdown` ( get_readme_path ) ) } )
    ( mcp_server_add_resource srv `nurl://roadmap` `ROADMAP` `text/markdown`
    `Current development plan + ship log.`
    \ → Json { ^ ( __mcp_res_file `text/markdown` ( get_roadmap_path ) ) } )
    ( mcp_server_add_resource srv `nurl://grammar` `Grammar` `text/plain`
    `Current NURL grammar (EBNF).`
    \ → Json { ^ ( __mcp_res_file `text/plain` ( get_grammar_path ) ) } )
    ( mcp_server_add_resource srv `nurl://stdlib` `Stdlib` `application/json`
    `JSON listing of every stdlib module.`
    \ → Json { ^ ( __mcp_res_listing ( get_stdlib_dir ) ) } )
    ( mcp_server_add_resource srv `nurl://examples` `Examples` `application/json`
    `JSON listing of every bundled example.`
    \ → Json { ^ ( __mcp_res_listing ( get_examples_dir ) ) } )
    ( mcp_server_add_resource srv `nurl://tests` `Tests` `application/json`
    `JSON listing of every compiler test.`
    \ → Json { ^ ( __mcp_res_listing ( get_tests_dir ) ) } )

    ( mcp_server_add_resource_template srv `nurl://stdlib/{path}` `Stdlib module`
    `text/plain` `One stdlib module by path, e.g. nurl://stdlib/core/string.nu`
    \ Json a → Json { ^ ( __mcp_res_under ( get_stdlib_dir ) a ) } )
    ( mcp_server_add_resource_template srv `nurl://example/{name}` `Example`
    `text/plain` `One bundled example by name, e.g. nurl://example/hello.nu`
    \ Json a → Json { ^ ( __mcp_res_under ( get_examples_dir ) a ) } )
    ( mcp_server_add_resource_template srv `nurl://test/{name}` `Compiler test`
    `text/plain` `One compiler test by name, e.g. nurl://test/closures.nu`
    \ Json a → Json { ^ ( __mcp_res_under ( get_tests_dir ) a ) } )
}

@ __mcp_instructions_text → String {
    : String s ( string_with_cap 800 )
    : i bt 96
    ( string_push_str s `NURL language toolchain. Use ` )
    ( string_push_char s bt ) ( string_push_str s `nurl_build_native` ) ( string_push_char s bt )
    ( string_push_str s ` (Linux x86_64 ELF), ` )
    ( string_push_char s bt ) ( string_push_str s `nurl_build_windows` ) ( string_push_char s bt )
    ( string_push_str s ` (Windows .exe via mingw-w64), ` )
    ( string_push_char s bt ) ( string_push_str s `nurl_build_macos` ) ( string_push_char s bt )
    ( string_push_str s ` (macOS x86_64 Mach-O), ` )
    ( string_push_char s bt ) ( string_push_str s `nurl_build_target` ) ( string_push_char s bt )
    ( string_push_str s ` (cross-compile to RISC-V / ARM64 Linux or ARM64 macOS), ` )
    ( string_push_char s bt ) ( string_push_str s `nurl_build_unikernel` ) ( string_push_char s bt )
    ( string_push_str s ` (a bootable x86_64 unikernel image, booted server-side with the guest console returned), or ` )
    ( string_push_char s bt ) ( string_push_str s `nurl_build_wasm` ) ( string_push_char s bt )
    ( string_push_str s ` to compile source. The language uses a terse prefix notation: functions are declared with ` )
    ( string_push_char s bt ) ( string_push_str s `@ name → ret_ty { body }` ) ( string_push_char s bt )
    ( string_push_str s `, return via ` )
    ( string_push_char s bt ) ( string_push_str s `^ expr` ) ( string_push_char s bt )
    ( string_push_str s `, and call functions with parenthesised prefix form like ` )
    ( string_push_char s bt ) ( string_push_str s `( puts ` )
    ( string_push_char s bt ) ( string_push_str s `hello` ) ( string_push_char s bt )
    ( string_push_str s ` )` ) ( string_push_char s bt )
    ( string_push_str s `. Read ` )
    ( string_push_char s bt ) ( string_push_str s `nurl://grammar` ) ( string_push_char s bt )
    ( string_push_str s ` and ` )
    ( string_push_char s bt ) ( string_push_str s `nurl://readme` ) ( string_push_char s bt )
    ( string_push_str s ` for the full spec; fetch working examples via ` )
    ( string_push_char s bt ) ( string_push_str s `nurl_read_example` ) ( string_push_char s bt )
    ( string_push_str s `.` )
    ^ s
}

// ── The server ───────────────────────────────────────────────────────
//
// One registration per tool, resource, template and prompt. The
// dispatcher, the dual-era handshake, `server/discover`, the version
// gate, the `_meta` decorations, per-handler panic isolation and the
// CacheableResult stamping are `stdlib/ext/mcp_server.nu`'s — this file
// carried the fourth hand-written copy of all of it.
//
// Cache policy: this surface is public and fixed at build time, so an
// hour and `public` are honest. The facade's default (60 s, private)
// suits a server behind auth whose resources are live, and would cost
// every client a re-listing a minute for a list that cannot change.
//
// Annotation columns: read-only, destructive, idempotent, open-world.

@ __mcp_prompt_primer Json args → Json {
    : Json content ( json_obj_new )
    ( json_obj_set content `type` ( json_str_lit `text` ) )
    ( json_obj_set content `text` ( json_str_lit `You are about to read or write NURL source. NURL uses prefix notation: every operator comes before its arguments and arity is fixed. Calls require parentheses: ( fn arg1 arg2 ). Single-letter type keywords (i u f b s v), no semicolons. Functions: @ name params → ret { body }. Bindings: : type name expr (immutable) or : ~ type name expr (mutable). Pattern match: ?? expr { Variant payload → body ... }. Read README first via the tools — every common pitfall has a documented compiler diagnostic. When writing code, ALWAYS check examples for the closest shape before guessing syntax.` ) )
    : Json msg ( json_obj_new )
    ( json_obj_set msg `role` ( json_str_lit `user` ) )
    ( json_obj_set msg `content` content )
    : Json msgs ( json_arr_new )
    ( json_arr_push msgs msg )
    : Json out ( json_obj_new )
    ( json_obj_set out `description` ( json_str_lit `NURL coding primer` ) )
    ( json_obj_set out `messages` msgs )
    ^ out
}

@ nurlapi_mcp_server → McpServer {
    : String nm ( get_mcp_server_name )
    : String ver ( get_mcp_server_version )
    : McpServer srv ( mcp_server_new ( string_data nm ) ( string_data ver ) )
    : String instr ( __mcp_instructions_text )
    ( mcp_server_set_instructions srv ( string_data instr ) )
    ( mcp_server_set_cache_policy srv 3600000 3600000 `public` )

    ( mcp_server_add_tool_full srv `nurl_build_native`
    `Compile NURL source to an x86_64 Linux ELF. Returns status, compiler stderr, and download URLs for the binary + .ll. run=true also executes it and returns exit code + output (see the run parameter for when that is allowed).`
    ( __mcp_schema_build_native ) F F T F
    \ Json a → Json { ^ ( __mcp_tool_build_source_filename `/build` F a ) } )
    ( mcp_server_add_tool_full srv `nurl_build_wasm`
    `Compile NURL source to a wasm32-wasi module. Returns status, compile logs, and download URLs for the .wasm + .ll (no inline base64). The module runs in-browser via a WASI shim or with any WASI runtime (nwasm, wasmtime).`
    ( __mcp_schema_source_filename ) F F T F
    \ Json a → Json { ^ ( __mcp_tool_build_source_filename `/build_wasm` T a ) } )
    ( mcp_server_add_tool_full srv `nurl_build_windows`
    `Cross-compile NURL source to a Windows x86_64 .exe (mingw-w64; static libcurl + Schannel TLS). Returns status, stderr, and a download URL.`
    ( __mcp_schema_source_filename ) F F T F
    \ Json a → Json { ^ ( __mcp_tool_build_source_filename `/build_windows` F a ) } )
    ( mcp_server_add_tool_full srv `nurl_build_macos`
    `Cross-compile NURL source to an unsigned macOS x86_64 Mach-O (zig cc); clear the quarantine attribute before running.`
    ( __mcp_schema_source_filename ) F F T F
    \ Json a → Json { ^ ( __mcp_tool_build_source_filename `/build_macos` F a ) } )
    ( mcp_server_add_tool_full srv `nurl_build_target`
    `Cross-compile NURL source via zig cc; 'target' picks static musl ELFs (x86_64/arm64/riscv64 Linux), linux-arm64-gnu (glibc), or macos-x64/macos-arm64 Mach-O.`
    ( __mcp_schema_build_target ) F F T F
    \ Json a → Json { ^ ( __mcp_tool_build_target_impl a ) } )
    ( mcp_server_add_tool_full srv `nurl_build_unikernel`
    `Build NURL source into a bootable unikernel image (x86_64 PVH/microvm or aarch64 virt — no OS or libc: pure-NURL TCP/IP + TLS, no fork/exec). By default also boots it server-side (no network, ~20 s cap) and returns the guest console, an ELF download link, and ready-to-paste QEMU commands. The sandboxed way to run NURL here.`
    ( __mcp_schema_build_unikernel ) F F T F
    \ Json a → Json { ^ ( __mcp_tool_build_unikernel_impl a ) } )
    ( mcp_server_add_tool_full srv `nurl_list_examples`
    `List bundled NURL example programs. Returns a JSON array of {name, path, bytes} entries, sorted alphabetically.`
    ( __mcp_schema_empty ) T F T F
    \ Json a → Json { ^ ( __mcp_list_dir_result ( get_examples_dir ) ) } )
    ( mcp_server_add_tool_full srv `nurl_list_stdlib`
    `List bundled NURL stdlib modules. Returns a JSON array of {name, path, bytes} entries (recursive — core/, std/, ext/), sorted alphabetically.`
    ( __mcp_schema_empty ) T F T F
    \ Json a → Json { ^ ( __mcp_list_dir_result ( get_stdlib_dir ) ) } )
    ( mcp_server_add_tool_full srv `nurl_list_tests`
    `List bundled compiler tests. Returns a JSON array of {name, path, bytes} entries, sorted alphabetically.`
    ( __mcp_schema_empty ) T F T F
    \ Json a → Json { ^ ( __mcp_list_dir_result ( get_tests_dir ) ) } )
    ( mcp_server_add_tool_full srv `nurl_read_example`
    `Return the source of a bundled example. name is the relative path returned by nurl_list_examples.`
    ( __mcp_schema_name ) T F T F
    \ Json a → Json { ^ ( __mcp_read_under ( get_examples_dir ) a ) } )
    ( mcp_server_add_tool_full srv `nurl_read_stdlib`
    `Return the source of a stdlib module. name is the relative path returned by nurl_list_stdlib (e.g. core/string.nu).`
    ( __mcp_schema_name ) T F T F
    \ Json a → Json { ^ ( __mcp_read_under ( get_stdlib_dir ) a ) } )
    ( mcp_server_add_tool_full srv `nurl_read_test`
    `Return the source of a bundled compiler test. name is the relative path returned by nurl_list_tests.`
    ( __mcp_schema_name ) T F T F
    \ Json a → Json { ^ ( __mcp_read_under ( get_tests_dir ) a ) } )
    ( mcp_server_add_tool_full srv `nurl_read_grammar`
    `Return the current NURL grammar EBNF (spec/grammar.ebnf).`
    ( __mcp_schema_empty ) T F T F
    \ Json a → Json { ^ ( __mcp_read_owned_path ( get_grammar_path ) ) } )
    ( mcp_server_add_tool_full srv `nurl_read_readme`
    `Return README.md verbatim — project overview, syntax cheat sheet, build instructions.`
    ( __mcp_schema_empty ) T F T F
    \ Json a → Json { ^ ( __mcp_read_owned_path ( get_readme_path ) ) } )
    ( mcp_server_add_tool_full srv `nurl_read_roadmap`
    `ROADMAP.md — open work toward 1.0 and after (~10 KB). outline=true is the heading map; section= one section ('soundness', 'release readiness'); query= searches its sections. No arguments returns the whole file.`
    ( __mcp_schema_roadmap ) T F T F
    \ Json a → Json { ^ ( __mcp_tool_roadmap a ) } )
    ( mcp_server_add_tool_full srv `nurl_docs`
    `Search and read the shipped docs/ prose — MEMORY.md (ownership: who frees what), CRYPTO.md, ASYNC.md, spec.md (the full language reference), and ten more: the behaviour questions no API surface answers — plus formal/, the mechanized memory-safety proof (CLAIM.md, RULES.md, and the probe table corpus/map.tsv). Read this before guessing at memory, crypto, or platform behaviour. No arguments lists the documents; query= finds the sections that answer a question; name= with section=/outline=/query= reads pieces. Prefer query/section — whole documents run 40–60 KB.`
    ( __mcp_schema_docs ) T F T F
    \ Json a → Json { ^ ( __mcp_tool_docs a ) } )
    ( mcp_server_add_tool_full srv `nurl_changelog`
    `Find when/whether a feature, fix, or rename shipped — targeted retrieval from the 240+ KB CHANGELOG, never fetch it whole. No arguments returns the release index; query= and/or release= return the matching entries in full ('[release] — date › category' provenance, best matches first, the rest as one-line titles).`
    ( __mcp_schema_changelog ) T F T F
    \ Json a → Json { ^ ( __mcp_tool_changelog a ) } )
    ( mcp_server_add_tool_full srv `nurl_api`
    `A module's API surface (signatures + doc comments + full type definitions, no bodies), or a declaration search across the whole stdlib. Prefer this over nurl_read_stdlib — a surface is ~6× smaller than the source, one matching declaration ~0.3 KB. module='ext/csv.nu' or package='nn' renders one surface (C-runtime builtins are indexed as core/builtins.nu); query= searches declarations — one concept per call, 2–4 related terms. Every reply states what it searched and lists what it could not.`
    ( __mcp_schema_api ) T F T F
    \ Json a → Json { ^ ( __mcp_tool_api a ) } )
    ( mcp_server_add_tool_full srv `nurl_grep`
    `Case-insensitive substring search across stdlib, examples, and tests (path:line: text) plus the package registry (name + description) — "is there anything for X" over raw text. Word-boundary matches rank first; in-word hits follow in a labeled tail. Scope with where=.`
    ( __mcp_schema_grep ) T F T F
    \ Json a → Json { ^ ( __mcp_tool_grep a ) } )

    ( __mcp_register_resources srv )

    ( mcp_server_add_prompt srv `nurl_coding_assistant`
    `Compact NURL grammar + canonical-example primer so small models ground themselves before writing or reviewing NURL code.`
    ( mcp_schema_empty )
    \ Json a → Json { ^ ( __mcp_prompt_primer a ) } )
    ^ srv
}

// ── /mcp handler ─────────────────────────────────────────────────────
//
// The server is built once, in `main`, and the /mcp routes close over
// the handler: every McpServer field is a shared handle, so the
// captured copy IS the server. Building it per request would
// re-register nineteen tools on every call — and would abort on the
// second one, since the facade refuses a duplicate registration. The
// old code did rebuild its dispatch closures per request, and had to
// free three closure envs by hand at the end of every /mcp call to
// stop them leaking.
//
// `mcp_http_with_session` sets `Mcp-Session-Id: <random>` on the
// response whenever the client didn't send one. The base handler echoes
// back any sid the client did send — together that gives us:
//
//   - first request (no sid) → server picks one, returns it
//   - subsequent requests (with sid) → echoed verbatim
//   - container restart → client's sid still accepted (no whitelist)
//
// 64-bit hex sid = 16 chars; ample collision-resistance for an
// MCP session pool.

@ mcp_http_with_session ( @ HttpResponse HttpRequest ) base → ( @ HttpResponse HttpRequest ) {
    ^ \ HttpRequest req → HttpResponse {
        : HttpResponse resp ( base req )
        : ?String had_sid ( header_get . req headers `Mcp-Session-Id` )
        ?? had_sid {
            T s → {}
            F _ → {
                : String sid ( rand_hex_str 16 )
                ( response_set_header resp `Mcp-Session-Id` ( string_data sid ) )
            }
        }
        ^ resp
    }
}

// ── Compile-concurrency gate ──────────────────────────────────────────
//
// The worker pool (server_run_pool, NURL_WORKERS=16) lets up to 16
// requests run at once. A compile request spawns `clang -O2 -flto`, which
// can use hundreds of MB; 16 of those simultaneously can blow the
// container's memory cap and get the whole process OOM-killed (the
// "container is not listening" symptom). The accept pool stays wide so
// light requests (docs, examples, MCP tools/list, SSE) keep flowing, but
// the heavy COMPILE step is bounded by a counting semaphore. Default 4
// concurrent compiles; tune with NURL_COMPILE_SLOTS.
@ get_compile_slots → i {
    : String s ( env_var_or `NURL_COMPILE_SLOTS` `4` )
    : i n ?? ( int_parse ( string_data s ) ) { T v → v F _ → 4 }
    ^ ? > n 0 n 1
}

// The gate lives behind a module global, the way the rate limiter and the
// voice relay do, rather than as a `main` local: the middleware closure
// escapes `main`'s frame, and a closure that escapes may not carry a
// reference to a binding in the frame it escapes — the borrow checker
// says so, correctly. One heap box, installed at boot.
: SemBox { Semaphore s }

: ~ i g_compile_gate 0

unsafe @ gate_install i slots → v {
    : *SemBox b # *SemBox ( nurl_alloc Z SemBox )
    = . b s ( sem_new slots )
    = g_compile_gate # i b
}

unsafe @ __gate → Semaphore {
    : *SemBox b # *SemBox g_compile_gate
    ^ . b s
}

unsafe @ gate_free → v {
    ? == g_compile_gate 0 { ^ v } {}
    : *SemBox b # *SemBox g_compile_gate
    ( sem_free . b s )
    ( nurl_free # *u b )
    = g_compile_gate 0
}

// A request that triggers a compile: POST /build* (native/wasm/win/mac/
// target) or POST /mcp (the build_* MCP tools). GET /mcp is the light SSE
// drain and is deliberately NOT gated.
@ __is_compile_route HttpRequest req → b {
    : s m ( string_data . req method )
    ? == 0 ( nurl_str_eq m `POST` ) { ^ F } {}
    : s p ( string_data . req path )
    ? != 0 ( nurl_str_eq p `/mcp` ) { ^ T } {}
    : String ps ( string_from p )
    : b hit ( string_starts_with ps `/build` )
    ^ hit
}

// Dispatch a request, holding a compile permit across the handler for
// compile routes. The permit is released even if the handler panics
// (NURL `recover` would otherwise let the server-level recovery skip our
// release, leaking a permit and eventually deadlocking the gate). Kept a
// top-level fn — not a closure body — so the inner `recover` closure is
// not nested inside another closure.
// The access log, then the gate — one function rather than two nested
// closures. `with_access_log` would do the first half, but wrapping it
// around a closure built here means returning a closure that captures a
// closure built in the same frame, which the escape analysis refuses;
// and the composition is three lines to write out.
//
// The format is this file's own and the deployment reads it:
// `[req] POST /mcp → 200 906B 12ms`, one line per request with the size
// and the duration. The facade's `http_app_logging` prints two lines and
// neither number. Logging OUTSIDE the gate is deliberate — the duration
// then includes the wait for a compile permit, which is the figure that
// says whether the gate is the bottleneck.
@ __gated_logged ( @ HttpResponse HttpRequest ) inner HttpRequest req → HttpResponse {
    : i t0 ( monotonic_ns )
    : HttpResponse resp ( __gated_handle inner req )
    : i dt_ms / - ( monotonic_ns ) t0 1000000
    ( nurl_eprint `[req] ` )
    ( nurl_eprint ( string_data . req method ) )
    ( nurl_eprint ` ` )
    ( nurl_eprint ( string_data . req path ) )
    // Each nurl_str_int allocates and auto-drop only tracks what it saw
    // bound (spec §8.1) — inline, these three leak once per request in a
    // process expected to run for months.
    : s st ( nurl_str_int . resp status )
    : s sb ( nurl_str_int ( vec_len [u] . resp body ) )
    : s sd ( nurl_str_int dt_ms )
    ( nurl_eprint ` → ` )
    ( nurl_eprint st )
    ( nurl_eprint ` ` )
    ( nurl_eprint sb )
    ( nurl_eprint `B ` )
    ( nurl_eprint sd )
    ( nurl_eprint `ms\n` )
    ^ resp
}

@ __gated_handle ( @ HttpResponse HttpRequest ) inner HttpRequest req → HttpResponse {
    ? ( __is_compile_route req ) {
        // M11 hardening, before a compile permit is spent: explicit body
        // cap (source / wasm IR), per-IP rate limit, output-dir GC.
        ? > ( vec_len [u] . req body ) ( get_max_build_body ) {
            : HttpResponse r413 ( response_text 413 `{"error":"request body too large"}\n` )
            ( response_set_header r413 `Content-Type` `application/json` )
            ^ r413
        } {}
        : String ip ( __client_ip req )
        : b is_mcp != 0 ( nurl_str_eq ( string_data . req path ) `/mcp` )
        : String rkey ( string_from ? is_mcp `m:` `b:` )
        ( string_push_str rkey ( string_data ip ) )
        : b allowed ( rl_allow ( string_data rkey ) ? is_mcp ( get_mcp_per_min ) ( get_builds_per_min ) )
        ? ! allowed {
            : HttpResponse r429 ( response_text 429 `{"error":"rate_limited"}\n` )
            ( response_set_header r429 `Content-Type` `application/json` )
            ( response_set_header r429 `Retry-After` `60` )
            ^ r429
        } {}
        ( sweep_output_dir )
        : Semaphore gate ( __gate )
        ( sem_acquire gate )
        // The recover is not about turning a panic into a 500 — the
        // stdlib server already guarantees that. It is about the
        // `sem_release` below: without it a panicking compile keeps its
        // permit, and four of those wedge the gate for good.
        //
        // `placeholder` is returned only on panic; on success the closure
        // overwrote `resp`, so free the placeholder there (it leaked one
        // response per compile request before).
        : HttpResponse placeholder ( response_text 500 `internal error: handler panicked\n` )
        : ~ HttpResponse resp placeholder
        : !v PanicInfo pr ( recover \ → v { = resp ( inner req ) } )
        ( sem_release gate )
        ?? pr {
            T _ → {}
            F p → {}
        }
        ^ resp
    } {
        ^ ( inner req )
    }
}

@ main → i {
    // Anchor the process at NURL_WORK_ROOT so that nurlc subprocesses inherit
    // a cwd from which `$ "stdlib/std/time.nu"`-style imports resolve. NURL's
    // `process_run` doesn't yet support per-child cwd override (MVP scope),
    // so we set it once for the whole server. Static-file handlers explicitly
    // use the absolute NURL_STATIC_DIR path to compensate.
    : String wr ( get_work_root )
    : !v IoErr cdr ( env_chdir ( string_data wr ) )
    ?? cdr {
        T _ → {
            ( nurl_print `[boot] cwd → ` ) ( nurl_print ( string_data wr ) ) ( nurl_print `\n` )
        }
        F _ → {
            ( nurl_eprint `[boot] WARN: failed to chdir to ` ) ( nurl_eprint ( string_data wr ) )
            ( nurl_eprint ` — stdlib imports in nurlc may fail\n` )
        }
    }

    // Every compiler this server starts reads imports from the toolchain
    // tree only (nurlc --import-root / NURL_IMPORT_ROOTS, inherited by
    // each child and by the build scripts between it and nurlc). Without
    // it a request's `$ `/proc/self/environ`` was read and its first
    // line came back in the parse error — the server's environment, and
    // any file the server user can read. An operator who sets the
    // variable keeps theirs; a build that wrote sources of its own adds
    // its directory per request (import_roots_kv).
    ?? ( env_get `NURL_IMPORT_ROOTS` ) { T _ → {} F → {
            ?? ( env_set `NURL_IMPORT_ROOTS` ( string_data wr ) ) {
                T _ → {}
                F _ → { ( nurl_eprintln `[boot] FATAL: could not confine compiler imports (NURL_IMPORT_ROOTS)` ) ^ 1 }
            }
        } }

    // Registry answers (nurl_api's package footer, nurl_grep packages,
    // package=) are kept ten minutes — made here, before any worker runs.
    ( msearch_cache_init )
    // …and the registry's catalog is kept warm on a thread of its own, so
    // a registry search needs no round trip.
    ( msearch_registry_warm ( string_data ( msearch_default_registry ) ) )

    : i port ( get_port )
    : Router r ( router_new )
    ? T {
        ? T {
            ( router_post r `/build` \ HttpRequest req Params params → HttpResponse { ^ ( h_build req params ) } )
            ( router_post r `/build_wasm` \ HttpRequest req Params params → HttpResponse { ^ ( h_build_wasm req params ) } )
            ( router_post r `/build_windows` \ HttpRequest req Params params → HttpResponse { ^ ( h_build_windows req params ) } )
            ( router_post r `/build_macos` \ HttpRequest req Params params → HttpResponse { ^ ( h_build_macos req params ) } )
            ( router_post r `/build_target` \ HttpRequest req Params params → HttpResponse { ^ ( h_build_target req params ) } )
            ( router_post r `/build_unikernel` \ HttpRequest req Params params → HttpResponse { ^ ( h_build_unikernel req params ) } )
            ( router_get r `/download/:build_id/:filename` \ HttpRequest req Params params → HttpResponse { ^ ( h_download req params ) } )
            ( router_get r `/examples` \ HttpRequest req Params params → HttpResponse { ^ ( h_examples req params ) } )
            ( router_get r `/examples/*name` \ HttpRequest req Params params → HttpResponse { ^ ( h_get_example req params ) } )
            ( router_get r `/health` \ HttpRequest req Params params → HttpResponse { ^ ( h_health req params ) } )
            ( router_get r `/targets` \ HttpRequest req Params params → HttpResponse { ^ ( h_targets req params ) } )
            ( router_get r `/readme` \ HttpRequest req Params params → HttpResponse { ^ ( h_readme req params ) } )
            ( router_get r `/readme.md` \ HttpRequest req Params params → HttpResponse { ^ ( h_readme_md req params ) } )
            ( router_get r `/roadmap` \ HttpRequest req Params params → HttpResponse { ^ ( h_roadmap req params ) } )
            ( router_get r `/roadmap.md` \ HttpRequest req Params params → HttpResponse { ^ ( h_roadmap_md req params ) } )
            ( router_get r `/grammar` \ HttpRequest req Params params → HttpResponse { ^ ( h_grammar req params ) } )
            ( router_get r `/grammar.ebnf` \ HttpRequest req Params params → HttpResponse { ^ ( h_grammar_ebnf req params ) } )
            // Render repo docs by their natural path so relative links inside
            // README / docs resolve to a live rendered target (not a 404).
            ( router_get r `/docs/*path` \ HttpRequest req Params params → HttpResponse { ^ ( h_docs_file req params ) } )
            ( router_get r `/spec/*path` \ HttpRequest req Params params → HttpResponse { ^ ( h_spec_file req params ) } )
            ( router_get r `/bench/*path` \ HttpRequest req Params params → HttpResponse { ^ ( h_bench_file req params ) } )
            ( router_get r `/formal/*path` \ HttpRequest req Params params → HttpResponse { ^ ( h_formal_file req params ) } )
            ( router_get r `/README.md` \ HttpRequest req Params params → HttpResponse { ^ ( __serve_repo_doc `README.md` ) } )
            ( router_get r `/ROADMAP.md` \ HttpRequest req Params params → HttpResponse { ^ ( __serve_repo_doc `ROADMAP.md` ) } )
            ( router_get r `/CHANGELOG.md` \ HttpRequest req Params params → HttpResponse { ^ ( __serve_repo_doc `CHANGELOG.md` ) } )
            ( router_get r `/CONTRIBUTING.md` \ HttpRequest req Params params → HttpResponse { ^ ( __serve_repo_doc `CONTRIBUTING.md` ) } )
            ( router_get r `/license` \ HttpRequest req Params params → HttpResponse { ^ ( h_license req params ) } )
            ( router_get r `/license/mit` \ HttpRequest req Params params → HttpResponse { ^ ( h_license_mit req params ) } )
            ( router_get r `/license/apache` \ HttpRequest req Params params → HttpResponse { ^ ( h_license_apache req params ) } )
            ( router_get r `/LICENSE-MIT` \ HttpRequest req Params params → HttpResponse { ^ ( h_license_mit_raw req params ) } )
            ( router_get r `/LICENSE-APACHE` \ HttpRequest req Params params → HttpResponse { ^ ( h_license_apache_raw req params ) } )
            ( router_get r `/NOTICE` \ HttpRequest req Params params → HttpResponse { ^ ( h_notice_raw req params ) } )
            ( router_get r `/stdlib-viewer` \ HttpRequest req Params params → HttpResponse { ^ ( h_stdlib_viewer req params ) } )
            ( router_get r `/stdlib-docs` \ HttpRequest req Params params → HttpResponse { ^ ( h_stdlib_docs_index req params ) } )
            ( router_get r `/stdlib-docs/*path` \ HttpRequest req Params params → HttpResponse { ^ ( h_stdlib_docs req params ) } )
            ( router_get r `/tests-viewer` \ HttpRequest req Params params → HttpResponse { ^ ( h_tests_viewer req params ) } )
            ( router_get r `/gameboydemo` \ HttpRequest req Params params → HttpResponse { ^ ( __serve_gameboydemo ) } )
            ( router_get r `/c64demo` \ HttpRequest req Params params → HttpResponse { ^ ( __serve_c64demo ) } )
            ( router_get r `/objdetdemo` \ HttpRequest req Params params → HttpResponse { ^ ( __serve_objdetdemo ) } )
            ( router_get r `/pptchat` \ HttpRequest req Params params → HttpResponse { ^ ( __serve_pptchatdemo ) } )
            // Per-channel join URL (e.g. /pptchat/h747gh20z2f4t) — serves the
            // SAME page; the channel id is read client-side from the path.
            ( router_get r `/pptchat/*channel` \ HttpRequest req Params params → HttpResponse { ^ ( __serve_pptchatdemo ) } )
            ( router_get r `/stdlib` \ HttpRequest req Params params → HttpResponse { ^ ( h_stdlib_list req params ) } )
            ( router_get r `/tests` \ HttpRequest req Params params → HttpResponse { ^ ( h_tests_list req params ) } )
            ( router_get r `/stdlib/*path` \ HttpRequest req Params params → HttpResponse { ^ ( h_stdlib_file req params ) } )
            ( router_get r `/tests/*path` \ HttpRequest req Params params → HttpResponse { ^ ( h_tests_file req params ) } )
            ( router_get r `/mcp-info` \ HttpRequest req Params params → HttpResponse { ^ ( h_mcp_info req params ) } )
            // Built once here: see mcp_http_with_session above.
            : McpServer msrv ( nurlapi_mcp_server )
            : ( @ HttpResponse HttpRequest ) mcpbase
            ( mcp_http_handler ( mcp_server_http_dispatch msrv ) )
            : ( @ HttpResponse HttpRequest ) mcph ( mcp_http_with_session mcpbase )
            : ( @ HttpResponse HttpRequest ) mcplog \ HttpRequest req → HttpResponse {
                ( nurl_print `[srv] ` )
                ( nurl_print ( string_data . req method ) )
                ( nurl_print ` /mcp\n` )
                ^ ( mcph req )
            }
            ( router_post r `/mcp` \ HttpRequest req Params params → HttpResponse { ^ ( mcplog req ) } )
            ( router_get r `/mcp` \ HttpRequest req Params params → HttpResponse { ^ ( mcplog req ) } )
            ( router_get r `/.well-known/oauth-protected-resource` \ HttpRequest req Params params → HttpResponse { ^ ( h_oauth_protected_resource req params ) } )
            ( router_get r `/.well-known/oauth-protected-resource/mcp` \ HttpRequest req Params params → HttpResponse { ^ ( h_oauth_protected_resource req params ) } )
            ( router_get r `/.well-known/oauth-authorization-server` \ HttpRequest req Params params → HttpResponse { ^ ( h_oauth_auth_server req params ) } )
            ( router_get r `/.well-known/openid-configuration` \ HttpRequest req Params params → HttpResponse { ^ ( h_oauth_auth_server req params ) } )
            ( router_post r `/register` \ HttpRequest req Params params → HttpResponse { ^ ( h_oauth_register req params ) } )
            ( router_get r `/authorize` \ HttpRequest req Params params → HttpResponse { ^ ( h_oauth_authorize req params ) } )
            ( router_post r `/token` \ HttpRequest req Params params → HttpResponse { ^ ( h_oauth_token req params ) } )
            ( router_get r `/openapi.json` \ HttpRequest req Params params → HttpResponse { ^ ( h_openapi_json req params ) } )
            ( router_get r `/docs` \ HttpRequest req Params params → HttpResponse { ^ ( h_docs_html req params ) } )
            ( router_any r `DELETE` `/mcp` \ HttpRequest req Params params → HttpResponse { ^ ( mcplog req ) } )
            ( router_get r `/favicon.ico` \ HttpRequest req Params params → HttpResponse { ^ ( h_favicon req params ) } )
            ( router_get r `/favicon.svg` \ HttpRequest req Params params → HttpResponse { ^ ( h_favicon req params ) } )
            ( router_get r `/static/*path` \ HttpRequest req Params params → HttpResponse { ^ ( h_static_prefixed req params ) } )
            ( router_get r `/` \ HttpRequest req Params params → HttpResponse { ^ ( h_static req params ) } )
            ( router_get r `/*path` \ HttpRequest req Params params → HttpResponse { ^ ( h_static req params ) } )

            // Compile-concurrency gate: bound how many `clang` compiles run
            // at once so a wide worker pool can't OOM the container.
            : i compile_slots ( get_compile_slots )
            ( gate_install compile_slots )

            // Worker count is overridable so we can A/B test threading vs sequential.
            : String wkstr ( env_var_or `NURL_WORKERS` `16` )
            : i workers ?? ( int_parse ( string_data wkstr ) ) { T n → n F _ → 16 }

            // The whole serve path is `packages/http`: bind, adopt the
            // router, install the shutdown signal, run the keep-alive
            // worker pool, stop cleanly. What used to be forty lines of
            // that glue here is now five configuration calls — and the
            // one thing the facade cannot know about, the compile gate,
            // goes in through `http_app_use`.
            //
            : HttpApp app ( http_app_new )
            ( http_app_use_router app r )
            ( http_app_workers app workers )
            ( http_app_idle_ms app 5000 )
            ( http_app_quiet app )
            : ( @ ( @ HttpResponse HttpRequest ) ( @ HttpResponse HttpRequest ) ) mw
            \ ( @ HttpResponse HttpRequest ) inner → ( @ HttpResponse HttpRequest ) {
                ^ \ HttpRequest rq → HttpResponse {
                    ^ ( __gated_logged inner rq )
                }
            }
            ( http_app_use app mw )

            ( nurl_print `[boot] registered routes: ` ) ( nurl_print ( nurl_str_int ( router_count r ) ) ) ( nurl_print `\n` )
            : String sbs ( sandbox_status )
            ( nurl_print `[boot] build sandbox: ` ) ( nurl_print ( string_data sbs ) ) ( nurl_print `\n` )
            ( nurl_print `NURL API listening on http://0.0.0.0:` )
            ( nurl_print ( nurl_str_int port ) )
            ( nurl_print `/ (workers=` )
            ( nurl_print ( nurl_str_int workers ) )
            ( nurl_print `, compile_slots=` )
            ( nurl_print ( nurl_str_int compile_slots ) )
            ( nurl_print `, idle=5000ms)\n` )
            ( rl_install )  // per-IP build rate limiter (M11)
            ( ppt_install )  // /pptws/<channel> WebSocket voice relay (upgrade hook)
            : i rc ( http_app_listen app `0.0.0.0` port )
            ^ rc
        }
        {}
    }
    {}
    ^ 1
}

// stdlib/core/builtins.nu — the compiler's pre-registered runtime
// surface, as a documented module.
//
// Every function below is callable from ANY NURL program with no
// import at all: the compiler pre-registers these C-runtime symbols
// (they live in stdlib/runtime_core.c / runtime_ffi.c) and emits
// their `declare` lines into every module it compiles. This file
// exists so that surface is *discoverable* — nurldoc renders it,
// nurl_api indexes it, nurl_grep and nurl_read_stdlib see it — and a
// newcomer doesn't have to know which surface a symbol lives on.
//
// Importing this file is allowed and harmless (the compiler skips a
// duplicate `declare` for a symbol its preamble already carries), but
// it is never necessary.
//
// HAND-SYNCED with the preamble list in compiler/nurlc.nu;
// tools/check_builtins_doc.sh gates the two against each other in CI.
//
// Most of these have a friendlier, Result-typed stdlib wrapper — each
// section names it. Prefer the wrapper unless you need the raw call.
//
// Two contracts ride on the preamble's declarations. A raw-memory
// primitive — one that reads or writes as far as its caller says (a
// length, a buffer), takes a C `FILE*` or a format string, allocates or
// frees, or is the runtime's own machinery — is marked `"nurl.raw"` and
// only an `unsafe` function may call it (each is noted below). A C string
// parameter is marked `"nurl.cstr"`: C reads it to its NUL, and a null
// `s` (`# s 0`, an unset getenv) arrives as the empty string.

// ── Printing ────────────────────────────────────────────────────────
// Formatted templates live in stdlib/std/fmt.nu (println_fmt1…4);
// leveled logging in stdlib/std/log.nu.

// Print a string to stdout with NO trailing newline. Flushes.
& `c` @ nurl_print s text → v

// nurl_print when the length is already measured: `count` must be the
// text's strlen. Every module's inline nurl_print calls it, so a
// literal's length is folded where it is printed.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_print_n s text i count → v

// Print a string to stdout followed by a newline.
& `c` @ nurl_println s text → v

// Print a string to stderr with NO trailing newline. Flushes.
& `c` @ nurl_eprint s text → v

// Print a string to stderr followed by a newline.
& `c` @ nurl_eprintln s text → v

// Print an integer to stdout with NO trailing newline.
& `c` @ nurl_print_int i n → v

// Print an integer to stdout followed by a newline.
& `c` @ nurl_println_int i n → v

// The same two on stderr. Without them a diagnostic that prints a number
// had to build a string first — `( nurl_eprint ( nurl_str_int n ) )` —
// which allocates, and leaks unless the caller binds and frees it.
& `c` @ nurl_eprint_int i n → v

& `c` @ nurl_eprintln_int i n → v

// Flush buffered stdout / stderr explicitly.
& `c` @ nurl_flush_stdout → v

& `c` @ nurl_flush_stderr → v

// ── Reading stdin ───────────────────────────────────────────────────
// Buffered line/byte readers with error handling live in
// stdlib/std/bufio.nu.

// Read one integer from stdin (skips leading whitespace); 0 at EOF —
// check nurl_stdin_eof to tell the two apart.
& `c` @ nurl_read_int → i

// Read one line from stdin WITHOUT the trailing newline. Returns an
// owned string; "" at EOF (check nurl_stdin_eof).
& `c` @ nurl_read_line → s

// Read all remaining stdin bytes into an owned string, preserving newlines.
// Exits with a diagnostic on an I/O error; for recoverable I/O use bufio.
& `c` @ nurl_read_stdin → s

// 1 once a previous read hit end-of-file on stdin, else 0.
& `c` @ nurl_stdin_eof → i

// ── Number ↔ string conversion ─────────────────────────────────────
// String-typed helpers (string_from, string_push_int, parse_int with
// a Result) live in stdlib/core/string.nu and stdlib/std/float.nu.

// Convert an integer to its decimal string form. Owned result.
& `c` @ nurl_str_int i n → s

// Convert a float (double) to its string form — shortest text that
// round-trips back to the same double. Owned result.
& `c` @ nurl_str_float f x → s

// The same two texts written at `p`, which has room for 20 bytes (32 for the
// float), with no NUL: the answer is how many bytes there are. What appends a
// number to a buffer (string_push_int, string_push_float) writes it where it
// goes.
// (Raw memory: only an `unsafe` function may call them.)
& `c` @ nurl_put_int s p i n → i

& `c` @ nurl_put_float s p f x → i

// Parse a float from the first `len` bytes at `p`. Correctly rounded
// (the same double `strtod` returns, ties to even), no locale, no
// leading space, no hex. Recognises `inf` / `infinity` / `nan`
// case-insensitively, because `nurl_str_float` prints them.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_fast_atof s p i len → f

// The same parser, answering the two questions a validating caller
// also needs. `out` is a 16-byte block: slot 0 receives the number of
// bytes consumed (0 = there was no number here), slot 1 receives 1 when
// the value is out of range — overflow to ±inf, or an underflow below
// the smallest normal, which is what libc reports as ERANGE.
// stdlib/std/float.nu's `float_parse` is built on this.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_fast_atof_ex s p i len *u out → f

// libc: parse an integer from a NUL-terminated string.
// No error reporting — 0 on garbage. Prefer string.nu.
& `c` @ atoll s text → i

// libc `atof` — declared for programs that want libc's exact
// behaviour (locale, hex floats, `nan(payload)`). The stdlib itself
// does not call it: `nurl_str_to_float` and `float_parse` go through
// nurl_fast_atof, which is locale-independent, correctly rounded, and
// available on a target with no libc at all.
& `c` @ atof s text → f

// ── Byte scanning (SIMD hot paths) ─────────────────────────────────
// stdlib/std/bytes.nu and core/string.nu build on these.

// Offset of the first byte in p[0..len) equal to b0, b1, or b2, else
// `len`. SSE2-vectorised; duplicate a byte to scan for fewer targets.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_scan_byte3 s p i len i b0 i b1 i b2 → i

// First-occurrence offset of needle[0..nlen) in hay[0..hlen), or -1.
// Empty needle returns 0.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_byte_substr s hay i hlen s needle i nlen → i

// Count occurrences of byte `target` in p[0..len). memchr loop.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_count_byte s p i len i target → i

// 1 when a[0..n) and b[0..n) hold the same bytes, else 0. A short pair (up
// to 16 bytes, most keys and words) is compared in place, with no call to the
// C library. string_eq and slice_bytes_eq are this behind a length check.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_bytes_same s a s b i n → i

// libc string primitives (NUL-terminated).
& `c` @ strlen s text → i

// Length of `text`, measuring at most `maxlen` bytes: a clamp that only
// needs to know whether the string reaches some length stops there.
& `c` @ strnlen s text i maxlen → i

& `c` @ strcmp s a s b → i32

& `c` @ strncmp s a s b i n → i32

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ memcmp s a s b i n → i32

& `c` @ strstr s hay s needle → s

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ memmem s hay i hlen s needle i nlen → s

& `c` @ strdup s text → s

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ memcpy s dst s src i n → s

// ── Files & directories ────────────────────────────────────────────
// The real file API — Result-typed read/write/append, path checks,
// mkdir, glob — is stdlib/std/fs.nu. These are the raw calls.

// Read an entire file into an owned NUL-terminated string.
// EXITS THE PROCESS on open failure — use std/fs.nu's read_file for a
// Result instead.
& `c` @ nurl_read_file in s path → s

// Directory listing, one entry per call: open returns a handle (0 on
// failure), next returns the entry name — a copy the caller owns — or
// null when done, close frees. Prefer std/fs.nu's dir_list (Vec of
// names, Result-typed).
& `c` @ nurl_dir_list_open in s path → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_dir_list_next i handle → sink s

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_dir_list_close i handle → v

// libc stdio pass-throughs (FILE* carried as `s`).
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ fopen in s path in s mode → s

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ fclose s handle → i32

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ fputs s text s handle → i32

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ fwrite s buf i size i count s handle → i

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ fputc i32 ch s handle → i32

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ fread s buf i size i count s handle → i

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ feof s handle → i32

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ fseek s handle i offset i32 whence → i32

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ ftell s handle → i

& `c` @ access in s path i32 mode → i32

// ── Process, arguments, environment ────────────────────────────────
// stdlib/std/args.nu parses flags on top of these.

// Terminate the process with an exit code.
& `c` @ nurl_exit i code → v

// Command-line argument count / accessor (argv[0] = program path).
// Out-of-range index returns "". Results are owned copies.
& `c` @ nurl_argc → i

& `c` @ nurl_argv i idx → s

& `c` @ nurl_argv_count → i

& `c` @ nurl_argv_get i idx → s

// Toolchain version string, e.g. `0.28.0`.
& `c` @ nurl_version → s

// libc: environment variable value, or null. stdlib/ext/env.nu wraps
// this with defaults (env_var_or).
& `c` @ getenv in s name → s

// libc: canonical absolute path (symlinks/.. resolved); null on
// failure. Pass null (`# *u 0`) as `resolved` to get a malloc'd result.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ realpath s path s resolved → s

// ── Output capture ──────────────────────────────────────────────────

// Redirect nurl_print/nurl_println into an in-memory buffer (stackable);
// stop returns the captured text (owned) and pops, reset clears all.
& `c` @ nurl_print_buf_start → v

& `c` @ nurl_print_buf_stop → s

& `c` @ nurl_print_buf_reset → v

// ── Memory allocation ───────────────────────────────────────────────
// Typed containers (Vec, String, Box, arena) in core/vec.nu,
// core/string.nu, core/box.nu, core/mem.nu are the normal API; these
// are the raw allocators beneath them.

// Allocate `bytes` (small sizes hit a freelist cache) / zero-filled /
// resize / free. nurl_malloc is the uncached variant.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_alloc i bytes → s

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_zalloc i bytes → s

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_realloc s ptr i bytes → s

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_free s ptr → v

// nurl_free for a block whose contents end with it (a scratch block, a
// container's buffer): the optimiser may leave out what was written to it
// last and nothing read. A secret's wipe is such a write, so memory that
// held one is released with nurl_free. Each module defines it itself, as
// it does nurl_free.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_block_free s ptr → v

// nurl_alloc and nurl_zalloc for such a block: the optimiser leaves the whole
// block out where all that is written to it is read from registers. A little
// slower than nurl_alloc for one it keeps. Each module defines them itself.
// (Raw memory: only an `unsafe` function may call them.)
& `c` @ nurl_block_alloc i bytes → s

& `c` @ nurl_block_zalloc i bytes → s

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_malloc i bytes → s

// Closure environments (docs/MEMORY.md §7.4). A capturing closure's env
// is released with nurl_closure_drop, which also releases the envs of any
// closures it captured; nurl_closure_clone makes an independent copy. The
// compiler emits both itself — every closure a program binds, stores or
// passes is dropped automatically — so these are for code that hands a
// closure's raw `( # *u f 1 )` env to C and must keep it past the call:
// keep a clone, and drop the clone when C is done with it. Both accept
// the null env of a closure that captures nothing.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_closure_drop *u env → v

// The release nurl_closure_drop makes past its NULL test, for an env
// known not to be null: each module defines nurl_closure_drop itself as
// that test inline in front of this call (AGORA-1277), so a binding lent
// its closure, released empty at its scope's end, costs no call.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_closure_drop_nonnull *u env → v

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_closure_clone in *u env → *u

// Copy a NUL-terminated string onto a fresh block from the same
// freelist cache — strdup, but recyclable by nurl_free. The copy is an
// ordinary heap block, so plain free() releases it too.
& `c` @ nurl_strdup s src → s

// nurl_strdup when the caller already knows the source's length: copies
// the first `n` bytes and appends a NUL, with no strlen.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_strdup_n s src i n → s

// Raw byte moves/fill over possibly-overlapping regions.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_memcpy s dst s src i n → v

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_memmove s dst s src i n → v

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_memset s dst i byte i n → v

// libc allocator (prefer nurl_alloc/nurl_free, which the leak tooling
// tracks).
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ malloc i bytes → s

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ free s ptr → v

// ── Floats ──────────────────────────────────────────────────────────
// Full float toolkit (bits, formatting, checked parse) in
// stdlib/std/float.nu and std/floatbits.nu.

// 1 when x is NaN / infinite, else 0.
& `c` @ nurl_is_nan f x → i

& `c` @ nurl_is_inf f x → i

// ── HTTP (raw) ─────────────────────────────────────────────────────
// USE stdlib/ext/http.nu — http_get/http_post and friends wrap these
// handles with headers, TLS, redirects, and streaming.

// One full request: returns a response handle (0 on failure). The _to
// variant takes connect/total timeouts (ms).
& `c` @ nurl_http_perform_full in s method in s url in s headers in s body → i

& `c` @ nurl_http_perform_full_to in s method in s url in s headers in s body i connect_ms i total_ms → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_http_response_free i handle → v

// Streaming body: open a handle, pump headers, then read chunks until
// "" (check EOF via the stream API in ext/http.nu).
& `c` @ nurl_http_stream_open_to in s method in s url in s headers in s body i connect_ms i total_ms → i

& `c` @ nurl_http_stream_next i handle → s

& `c` @ nurl_http_stream_close i handle → v

& `c` @ nurl_http_stream_pump_headers i handle → i

// ── Subprocesses (raw) ─────────────────────────────────────────────
// USE stdlib/std/process.nu — proc_run/proc_spawn wrap these with
// Result types and owned output.

// Run to completion: argv is NUL-joined, returns a handle; exit code,
// captured stdout/stderr (+ byte lengths) via accessors; free releases.
// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_proc_run in s argv in s stdin_data i stdin_len in s cwd → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_exit_code i handle → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_err_kind i handle → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_stdout i handle → s

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_stderr i handle → s

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_stdout_len i handle → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_stderr_len i handle → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_free i handle → v

// Long-lived child with piped stdin/stdout: spawn, write, read lines,
// wait/kill, free. err_kind/last_io_err report failures; eof is 1 when
// the child's stdout closed.
& `c` @ nurl_proc_spawn in s argv in s cwd i merge_stderr → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_err_kind i handle → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_pid i handle → i

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_write i handle in s data i len → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_close_stdin i handle → v

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_read_line i handle i timeout_ms → s

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_read_line_len i handle → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_eof i handle → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_last_io_err i handle → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_wait i handle → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_try_wait i handle → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_kill i handle i sig → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_proc_spawn_free i handle → v

// ── TCP / TLS sockets (raw) ────────────────────────────────────────
// USE stdlib/std/net.nu (+ ext/http_server.nu, std/tls.nu) — typed
// listeners, accept loops, and the pure-NURL TLS 1.3 stack sit on top
// of these.

// Listen on host:port (backlog third); returns a socket handle or <0.
// The _tls variants add PEM cert/key (and an ALPN protocol list).
& `c` @ nurl_tcp_listen in s host i port i backlog → i

& `c` @ nurl_tcp_listen_tls in s host i port i backlog in s cert_pem in s key_pem → i

& `c` @ nurl_tcp_listen_tls_alpn in s host i port i backlog in s cert_pem in s key_pem in s alpn → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_alpn_selected i conn → s

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_tls_add_sni i listener in s host in s cert_pem in s key_pem → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_tls_reload i listener in s host in s cert_pem in s key_pem → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_tls_require_client_cert i listener in s ca_pem i require → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_peer_cert_subject i conn → s

// Accept a connection; read/write raw bytes (return byte count, <0 on
// error); close/shutdown; error kind, peer address, IO timeout (ms).
// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_accept i listener → i

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_read i conn s buf i cap → i

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_write i conn in s buf i len → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_close i conn → v

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_shutdown i conn → v

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_err_kind i conn → i

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_peer_addr i conn → s

// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_tcp_set_timeout i conn i ms → v

// ── Signals, panic, recover ────────────────────────────────────────

// Install a SIGINT/SIGTERM handler that flips a shutdown flag servers
// poll (std/net.nu accept loops honor it); trigger fires it manually.
// (A runtime handle: only an `unsafe` function may call it.)
& `c` @ nurl_signal_install_shutdown i mode → v

& `c` @ nurl_signal_trigger_shutdown → v

// Abort with a message and unwind (destructors run, allocation journal
// reclaims). Catch with the `recover` language form — these are its
// runtime entry points; nurl_panic_last_msg returns the message inside
// a recover arm.
& `c` @ nurl_panic s msg → v

// (Raw memory: only an `unsafe` function may call it.)
& `c` @ nurl_recover s fn_ptr s env_ptr → i

& `c` @ nurl_panic_last_msg → s

// Stop with an index-out-of-range error: `what` names the bound
// (`slice length`), `at` the source place (or ``). The compiler emits a
// call to it for every slice index and store of a signed index it cannot
// prove in range (an unsigned index goes to nurl_panic_index_u, which
// prints it unsigned); the library's checked accessors call it too.
& `c` @ nurl_panic_index i idx i len in s what in s at → v

// ── CPU features ───────────────────────────────────────────────────

// Does this CPU have the x86-64-v3 feature set — AVX2, BMI2 and FMA,
// with an OS that preserves the wide registers across a context switch?
// 1 or 0, resolved once at startup and cached.
//
// This is the predicate behind the `simd` prefix on a function
// declaration (docs/spec.md §3.3b): nurlc emits a marked function twice
// and generates a dispatcher that calls this to choose. Call it
// directly when you have written two kernels by hand and want to pick
// between them yourself.
//
// Always 0 off x86-64, and compiled as that constant there: the x86
// path drops out and the fallback is the code.
& `c` @ nurl_cpu_x86_v3 → i32

// Does the CPU have x86-64-v4 (AVX-512 F/BW/CD/DQ/VL, its state saved by
// the OS)? What a `simd v4` dispatcher asks first. Always 0 off x86-64,
// where nurlc compiles it as the constant; NURL_CPU_V4=0 (or
// NURL_CPU_V3=0) makes it 0 here too.
& `c` @ nurl_cpu_x86_v4 → i32

// libc: print a string + newline to stdout.
& `c` @ puts s text → i32

// ── The end of a program ───────────────────────────────────────────

// 1 while `main`, on its way out, drops what it still holds and the drop
// can do nothing but release memory (nurlc marks those drops, "The drops main
// ends with"). A container that walks its own entries to drop them asks this
// first and leaves them: the process gives the memory back itself.
& `c` @ nurl_exiting → i

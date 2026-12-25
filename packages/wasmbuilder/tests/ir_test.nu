// tests/ir_test.nu — wb_prepare_ir_for_wasi as a pure string rewrite:
// code symbols get retargeted, `c"…"` string-constant DATA does not.
//
// The interesting case is a program whose data contains the rewriter's
// own masking sentinel. Every program that embeds wasmbuilder does
// (swarm-mcp compiles kernels through this package), and an unmask that
// mapped the sentinel back to `@` unconditionally rewrote such a
// constant's contents without touching its `[N x i8]` length — clang
// then rejected the module with "constant expression type mismatch".

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `src/wasi_ir.nu`

@ __want String hay s needle s what → i {
    ? ( string_contains hay needle ) { ^ 0 } {}
    : String m ( string_from `FAIL: ` )
    ( string_push_str m what )
    ( string_push_str m ` — missing: ` )
    ( string_push_str m needle )
    ( nurl_eprintln ( string_data m ) )
    ^ 1
}

@ __want_not String hay s needle s what → i {
    ? ( string_contains hay needle ) {} { ^ 0 }
    : String m ( string_from `FAIL: ` )
    ( string_push_str m what )
    ( string_push_str m ` — leftover: ` )
    ( string_push_str m needle )
    ( nurl_eprintln ( string_data m ) )
    ^ 1
}

// Exercise type preservation through the public rewriter. This synthetic
// declaration probes parsing, not the platform ABI of pthread_create.
@ __test_param_types → i {
    : String line ( string_from `declare i32 @pthread_create({ i8*, i64 } byval({ i8*, i64 }), [2 x i64]* nofree, <2 x float>, void (i8*, i64)* nocapture, %"quoted type,(x)"* nocapture, i8* dereferenceable(4), ptr addrspace(1) nofree, ...) "custom"="(,)"\n` )
    : String out ( wb_prepare_ir_for_wasi line )
    : ~ i bad ( __want out `@__nurl_pthread_create_stub({ i8*, i64 }, [2 x i64]*, <2 x float>, void (i8*, i64)*, %"quoted type,(x)"*, i8*, ptr addrspace(1))` `nested types survive; attributes and varargs do not` )
    : String empty ( string_from `declare i32 @pthread_join() allocsize(0)\n` )
    : String empty_out ( wb_prepare_ir_for_wasi empty )
    = bad + bad ( __want empty_out `@__nurl_pthread_join_stub()` `empty parameters stop before function attributes` )
    ^ bad
}

@ main → i {
    : String ir ( string_new )
    // A constant holding the sentinel itself, at its true byte length.
    ( string_push_str ir `@.str.0 = private unnamed_addr constant [24 x i8] c"__NURL_IR_AT_SENTINEL__\00", align 1\n` )
    // A constant holding IR text — the case the mask exists for.
    ( string_push_str ir `@.str.1 = private unnamed_addr constant [22 x i8] c"define i32 @main(i32)\00", align 1\n` )
    // Drop glue's tail call, as code and as a compiler's own data.
    ( string_push_str ir `@.str.2 = private unnamed_addr constant [23 x i8] c"  musttail call void @\00", align 1\n` )
    ( string_push_str ir `declare void @glue.from1(i8*)\n` )
    ( string_push_str ir `define void @glue(i8* %p) {\n  musttail call void @glue.from1(i8* %p)\n  ret void\n}\n` )
    // An allocator: what its declaration says is said at its calls.
    ( string_push_str ir `declare noalias i8*  @nurl_alloc(i64) allockind("alloc") allocsize(0) "alloc-family"="nurl" "alloc-variant-zeroed"="nurl_zalloc"\n` )
    ( string_push_str ir `declare noalias i8*  @nurl_zalloc(i64) allockind("alloc,zeroed") allocsize(0) "alloc-family"="nurl"\n` )
    ( string_push_str ir `define i8* @fresh(i64 %n) {\n  %a = call i8* @nurl_alloc(i64 %n), !nosanitize !{}\n  %b = tail call i8* @nurl_alloc(i64 8)\n  ret i8* %b\n}\n` )
    ( string_push_str ir `@.str.3 = private unnamed_addr constant [33 x i8] c"%a = call i8* @nurl_alloc(i64 8)\00", align 1\n` )
    // A field and a method, loaded or stored on the next line; one whose
    // address goes elsewhere, one stored as a value, a computed element.
    ( string_push_str ir `%T = type { i64, i64, { i64, i64 }, i64 }\ndeclare void @use(ptr)\n!0 = !{!1, !1, i64 0}\n!1 = !{!"field", !2, i64 0}\n!2 = !{!"root"}\n` )
    ( string_push_str ir `define i64 @fields(i8* %e, ptr %q, [4 x i8*]* %vt, ptr %slot, i32 %k) {\n  %r1 = bitcast i8* %e to { i64, i64 }*\n` )
    ( string_push_str ir `  %r2 = getelementptr { i64, i64 }, { i64, i64 }* %r1, i32 0, i32 1\n  %r3 = load i64, i64* %r2, !tbaa !0\n` )
    ( string_push_str ir `  %r4 = getelementptr %T, ptr %q, i32 0, i32 2, i32 1\n  store i64 %r3, ptr %r4\n` )
    ( string_push_str ir `  %r5 = getelementptr [4 x i8*], [4 x i8*]* %vt, i64 0, i64 2\n  %r6 = load i8*, i8** %r5\n` )
    ( string_push_str ir `  %r7 = getelementptr %T, ptr %q, i32 0, i32 2\n  call void @use(ptr %r7)\n` )
    ( string_push_str ir `  %r8 = getelementptr %T, ptr %q, i32 0, i32 3\n  store ptr %r8, ptr %slot\n` )
    ( string_push_str ir `  %r9 = getelementptr [4 x i64], ptr %q, i32 0, i32 %k\n  %r10 = load i64, ptr %r9\n  ret i64 %r10\n}\n` )
    // A POSIX-only symbol declared with the width the NURL source chose:
    // std/thread.nu says `→ i32`, and the stub has to say i32 too or
    // wasm-ld replaces the call with an `unreachable` trap stub.
    ( string_push_str ir `declare i32 @pthread_create(i8*, i8*, i8*, i8*)\n` )
    // Primitive ownership attributes are contracts, not LLVM value types.
    ( string_push_str ir `declare i64 @strlen(i8* nocapture nofree) readonly nofree\n` )
    ( string_push_str ir `declare i8* @memcpy(i8*, i8* nocapture nofree, i64) "nurl.value-only"="2"\n` )
    // Real code, which SHOULD be rewritten.
    ( string_push_str ir `define i32 @main(i32 %argc, i8** %argv) {\n` )
    ( string_push_str ir `  %t = call i32 @pthread_create(i8* null, i8* null, i8* null, i8* null)\n` )
    ( string_push_str ir `  ret i32 0\n` )
    ( string_push_str ir `}\n` )

    : String out ( wb_prepare_ir_for_wasi ir )

    : ~ i bad ( __test_param_types )
    = bad + bad ( __want out `%r2 = getelementptr inbounds { i64, i64 }, { i64, i64 }* %r1, i32 0, i32 1` `a field loaded next is in bounds` )
    = bad + bad ( __want out `%r4 = getelementptr inbounds %T, ptr %q, i32 0, i32 2, i32 1` `a nested field stored next is in bounds` )
    = bad + bad ( __want out `%r5 = getelementptr inbounds [4 x i8*], [4 x i8*]* %vt, i64 0, i64 2` `a method slot loaded next is in bounds` )
    = bad + bad ( __want out `%r7 = getelementptr %T,` `an address handed on is left alone` )
    = bad + bad ( __want out `%r8 = getelementptr %T,` `an address stored as a value is left alone` )
    = bad + bad ( __want out `%r9 = getelementptr [4 x i64],` `a computed index is left alone` )
    = bad + bad ( __want out `[24 x i8] c"__NURL_IR_AT_SENTINEL__\00"` `sentinel-in-data survives byte for byte` )
    = bad + bad ( __want out `[22 x i8] c"define i32 @main(i32)\00"` `IR text in data is not retargeted` )
    = bad + bad ( __want out `define i32 @__main_argc_argv(i32 %argc, i8** %argv)` `real @main is retargeted` )
    = bad + bad ( __want out `target triple = "wasm32-unknown-wasi"` `wasm32 triple prepended` )
    = bad + bad ( __want out `define internal i32 @__nurl_pthread_create_stub(i8*, i8*, i8*, i8*)` `POSIX stub mirrors the declared signature` )
    = bad + bad ( __want out `ret i32 -1` `POSIX stub returns the error sentinel at the declared width` )
    = bad + bad ( __want out `\n  tail call void @glue.from1(i8* %p)\n` `a guaranteed tail call becomes a hint` )
    = bad + bad ( __want out `c"  musttail call void @\00"` `the same text in data stays` )
    = bad + bad ( __want out `\n  %a = call noalias i8* @nurl_alloc(i64 %n) allockind("alloc") allocsize(0) "alloc-family"="nurl", !nosanitize !{}\n` `an allocator's attributes at its call` )
    = bad + bad ( __want out `\n  %b = tail call noalias i8* @nurl_alloc(i64 8) allockind("alloc") allocsize(0) "alloc-family"="nurl"\n` `… and at a tail call` )
    = bad + bad ( __want out `c"%a = call i8* @nurl_alloc(i64 8)\00"` `a call in data is text` )
    = bad + bad ( __want_not out `declare i32 @__nurl_pthread_create_stub` `the stubbed declare is dropped` )
    = bad + bad ( __want_not out `__NURL_IR_AT_SENTINEL__A` `no masked-@ marker survives` )
    = bad + bad ( __want_not out `__NURL_IR_AT_SENTINEL__E` `no escape marker survives` )
    = bad + bad ( __want out `define i64 @__nurl_strlen_shim(i8* %a0)` `parameter attributes do not enter value types` )
    = bad + bad ( __want out `define i8* @__nurl_memcpy_shim(i8* %a0, i8* %a1, i64 %a2)` `copy shim preserves pointer arguments` )
    = bad + bad ( __want_not out `inttoptr i8* nocapture` `pointer contracts are not integers` )
    // Optional output is assembled by the external LLVM verifier control.
    ? > ( nurl_argc ) 1 { ( nurl_print ( string_data out ) ) } {}

    ? > ( nurl_argc ) 1 { ^ bad } {}
    ? == bad 0 { ( nurl_print `PASS ir_test: string constants survive the wasm32 rewrite\n` ) ^ 0 } {}
    ^ 1
}

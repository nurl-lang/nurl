# nurlc internals

This is the document to read before changing `compiler/nurlc.nu`. It
states how the compiler is organised, which passes run in which order,
which process-global tables exist and who writes them, and the invariants
the single fused walk relies on. Why the compiler is one file is
[ADR 0003](../adr/0003-one-file-compiler.md); why ownership is decided by
an engine over a core IR is
[ADR 0004](../adr/0004-ownership-engine-over-core-ir.md). The core IR
itself is [CORE_IR.md](CORE_IR.md). Open compiler work is in
[ROADMAP.md](../../ROADMAP.md), "Compiler architecture".

## 1. Shape

`compiler/nurlc.nu` is the whole compiler in one file. It imports four
modules of the standard library (`stdlib/core/vec.nu`,
`stdlib/core/slice.nu`, `stdlib/core/mem.nu`, `stdlib/std/source.nu`) and defines everything else
itself: its strings, symbol tables, interning and lexer. The bootstrap
links the committed snapshot `compiler/nurlc_lastgood.ll` with clang
(stage 0), compiles `nurlc.nu` with it (stage 1) and with the result
again (stage 2), and requires stages 1 and 2 to emit the same IR
([BUILDING.md](../BUILDING.md), step 2).

There is no AST. Parsing, type checking, ownership checking and code
generation are one recursive descent (`parse_program` →
`parse_toplevel_decl` → `gen_stmt` / `gen_expr` / `gen_*`) that emits
LLVM IR text as it walks (`emit` → `nurl_print`, into the output buffer
of §2). The one IR data structure, the core IR, is built beside the walk
by hooks in the same functions ([CORE_IR.md §3](CORE_IR.md#3-how-nurlc-builds-it)).
What crosses statement and function boundaries is not a tree but the
global state of §3.

Consequences:

- A type rule usually lives at the `gen_*` site that lowers the construct,
  next to the IR it emits. Changing a rule means finding every gen-site
  that encodes it.
- Nothing can be re-walked. Anything needed later must be recorded in a
  table now; that is what most globals are.
- Output order is emission order. Deferred definitions (closures, generic
  instances, drop thunks, DWARF metadata) are queued in tables and flushed
  at safe points.
- A call to a function compiled later takes a different path from a call
  to one already compiled: its answer waits on a note settled at the end
  of the module (§2, "Module end"). Never infer an ABI or a summary from
  definition order.

### Where things are

The file is organised by its `// ──` section headers, in source order
(`grep -n '^// ──' compiler/nurlc.nu` lists them). In that order:

| area | sections |
|---|---|
| declarations used everywhere | token constants, abort helpers, owning handles; the core IR's and the ownership engine's globals; "The walk's ownership refusals" (`own_die*`) |
| types | "Type parsing", "A1: signedness lives IN the type representation" (`nurl_llty`, `ty_is_unsigned`) |
| emission state | emit helpers, string literals, file-private functions, borrow-checker state, DWARF state and helpers, lint helpers |
| expressions | "Expression generation" (`gen_expr`), owned answers, return-type agreement, redundant-free lint, nesting limit |
| core IR builder and ownership engine | "Core IR: the builder", its tables, "Values", then every "Ownership engine: …" section, then "Core IR: places …", "joins and loops", "the types it mentions", "try, closures, defers", "the printer" |
| operators and calls | short-circuit, binary, bitwise and dyn-dispatch operators; "Call" (`gen_call`), variadic FFI |
| the compiler's own runtime | codegen counters, the last-type sideband, the symbol table, interned strings, did-you-mean, the lexer and its public API, MMIO intrinsics |
| control flow | `?` (and its join, hand-up and aggregate merge), `??`, `~` loops, `;` defers, blocks |
| drops | "Memory ownership" and the owned-string, owned-field, defer-snapshot and cleanup sections (`mem_*`); closure-env reclamation; ownership transfer on assignment |
| the borrow walk | "Borrow checker — analysis substrate" through "Borrow checker — escape analysis" (`bck_*`), including the selected library, raw memory and `unsafe`, sealed representations and raw provenance |
| statements and other forms | "Statement" (`gen_stmt`), field store, cast, member, aggregate and slice literals, `\`, integer width coercion |
| closures and threads | closure call sites, env structs, closure expressions, `Send` / `Sync`, capture analysis, closure bodies, try-unwrap |
| generics | generic function helpers, the implication rounds, mutation summaries, template text, generic struct instantiation |
| backend shaping | entry-block allocas, narrowed masks, crypto tiers, wide vectors, large structs, CPU dispatch (`simd`) |
| declarations | functions (`gen_fn_decl_concrete`), lazy library functions, top-level constants and structs, FFI, enum drop glue, library handles, reference cycles, the crossing check, clone-on-store, enums, imports and the alias rewrite, the generic instantiation flush |
| module preamble | module header, builtin signatures, the v128 SIMD layer, the hardware crypto tier, pre-registered runtime functions |
| prepass | "Signature pre-scan" (`scan_fn_sigs`), keyword arguments |
| top level and module writer | "Top-level loop" (`parse_program`), dead-function elimination, versioned loops, late flag folding, journal elision, recover extents, type definitions first, partitioned emission, `simd` groups, "Entry point" (`__compile_pipeline`, `main`) |

## 2. Pipeline

```mermaid
flowchart TD
    main["main: flags, tables (nurl_sym_new)"] --> rec["__diag_recover"]
    rec --> pipe["__compile_pipeline"]
    pipe --> buf["nurl_print_buf_start: the module goes into a buffer"]
    buf --> pre["prepasses: scan_type_names, scan_generic_structs, scan_fn_sigs"]
    pre --> link["llvm_linkage_init, lazy_reach"]
    link --> lay["read_type_layouts, resolve_trait_impls"]
    lay --> hdr["emit_header, verify_super_obligations"]
    hdr --> dyn["scan_dyn_types, ensure_dyn_types_emitted"]
    dyn --> walk["parse_program: the fused walk"]
    walk --> err{"errors?"}
    err -- "no" --> mend["module end: lazy_flush, drop graphs, resolve_*, flag constants, engine (core_flush)"]
    err -- "yes" --> tail
    mend --> tail["main: walk_release"]
    tail --> chk{"--check, --emit-core or an error?"}
    chk -- "yes" --> unw["nurl_print_buf_unwind; core_flush prints the core IR"]
    chk -- "no" --> write["nurl_print_buf_stop; __types_first; __bsv_prepare"]
    write --> dce["dce_emit_module (or emit_coverage_modules)"]
```

`main` reads the flags (§2, "Ownership modes"), allocates the process's
tables, and runs `__compile_pipeline` under journalled recovery
(`__diag_recover`). Each table is fresh per process: the process compiles
exactly one program, and nothing survives between runs.

### Prepasses

The `scan_*` prepasses and the deferred trait resolution exist so the
fused walk never needs a second look at the source: by the time
`parse_program` runs, every type name, generic template, signature,
layout, trait contract and dyn-trait requirement is in a table.

- `scan_type_names`: struct and enum names into the kind table.
- `scan_generic_structs`: generic struct templates.
- `scan_fn_sigs`: explicit function and method signatures and trait
  contracts, following `$` imports. It records every `inout` parameter's
  position in `g_fn_inout`, as generic template registration does, so a
  forward call uses the same address ABI as a call after the definition.
- `llvm_linkage_init`: the LLVM names of source functions (below), and
  `--keep=` roots.
- `lazy_reach`: library functions (`stdlib/`, `deps/`) that nothing
  reaches are skipped by the walk; a type's drop, clone, share and trace
  hooks are reached with the type, and the functions a `select` calls with
  a body that has one. A `%` block that holds nothing (`% Sync T {}`)
  reaches nothing. Only for a module with `main`, and off
  under `--no-dce`, `--lint` and `-g`; `NURL_LAZY_TRACE` names what it
  keeps.
- `read_type_layouts`: declared fields and enum payload storage.
- `resolve_trait_impls`: associated bindings verified and defaults
  registered against the whole trait table, before any body or vtable is
  emitted.
- `emit_header`: the module preamble and runtime declarations;
  `verify_super_obligations` requires each implemented supertrait.
- `scan_dyn_types`, `ensure_dyn_types_emitted`: the `dyn` vtables the
  program needs.

### The fused walk

`parse_program` reads top-level declarations one at a time. Each runs
under its own recovery (`__diag_recover` around `parse_toplevel_decl`): a
diagnostic stops that declaration, discards its incomplete output and
restarts the IR buffer, and the walk goes on with the next declaration.
Deferred closures and generic instances are flushed between top-level
items.

A function body is parsed, typed, checked and lowered in one pass. Its
ownership is recorded for the engine as core IR, and, for a function
that may use raw memory (for every function under `--walk-decides`), as
borrow-walk rows (`bck_*`) analysed at the
function's end (`bck_analyze` → `bck_walk_seq` over a byte-per-binding
lattice array; names are interned to dense ids at `bck_explode`). The
walk's state string has a control-flow bottom value, `!`, meaning no
continuing path: `bck_walk_seq` produces it on a return, and
`bck_join_state` excludes it from a join, so a release followed by a
return cannot become a loop-carried move. The walk records a `defer`
block as a registration with a synthetic arming slot; it skips the body
on normal flow and checks definitely armed bodies, newest first, at each
return and at the function's exit (`bck_apply_defers`). Codegen builds a
child cleanup chain for cleanup registered inside a deferred body, so
nested cleanup runs before older defers.

### Module end

When the walk has finished without an error, every summary can be made
final. In order:

- `lazy_flush`: generic instances and lazy library functions demand each
  other; they are compiled until neither grows.
- `emit_pending_drop_graphs`: drop definitions, now that every layout is
  complete.
- the `resolve_*` passes: each settles what the walk parked until every
  summary is final (calls to functions compiled later, generic instances,
  recursion): summaries to their fixed points (mutation, drop, realloc,
  clone-hook and implication summaries; `resolve_pending_impls`), then the
  checks that read them (`resolve_send_checks`, `resolve_cc_checks`,
  `resolve_pending_escapes`, `resolve_deferred_borrowck`,
  `resolve_hold_routes`, `resolve_lit_handoffs`, …).
- the flag constants: ownership answers that are final only now
  (`emit_sink_flags`, `mem_emit_arg_flags`, `mem_emit_*_flags`,
  `mem_emit_view_flags`) are written as `@.__nurl_<kind>.<n>` constants
  that the code generated earlier loads. In a default compile this text
  is held back, the engine runs (`core_flush` → `eng_main`), and
  `eng_print_answered` writes the engine's answer where it gives one
  ([CORE_IR.md §7](CORE_IR.md#7-the-ownership-engine)).
- `lazy_check_complete`: a reference to a lazy function nothing compiled
  is a compiler bug.
- `dbg_flush` (queued `!DI*` metadata, `-g`), the `--lint` reports
  (`lint_report_unused_fns`, `lint_report_unused_imports`) and the
  `--unsafe-report` list.

The compile fails if `g_err_count` or `g_bck_errors` is non-zero.

### Writing the module

The module is emitted into one buffering frame (`nurl_print_buf_start`),
not straight to stdout. At the end `main` stops the buffer and the module
writer passes over the finished IR text:

- `__types_first` moves every type definition to the top of the module,
  each after the types its body names.
- `__bsv_prepare` finds large types; each function that names one is
  rewritten as it is written (`__ir_write_function`).
- `dce_emit_module` indexes every `define … }` block, marks the ones
  reachable from the roots (`main`, every function named at module scope,
  such as a `@__vt.…` vtable's thunks, and `--keep=` names), and writes
  the live sub-sequence. A module with no `main`, and `--no-dce`, keep
  everything. On the way it folds the ownership flag constants
  ("Late flag folding"), drops journal registrations nothing in between
  can panic through ("Journal elision"), inserts the ASan attribute under
  `--sanitize-address`, and with `--split=N` writes up to N modules
  ("Partitioned emission"). Dropping a function something still
  references fails at link time as an undefined symbol. In `main` it puts
  the drops before each return that can only release memory between
  `nurl_exit_begin` and `nurl_exit_end` ("The drops main ends with"); not
  under `--sanitize-address` or `-g`.
- under `-g`, `dbg_fix_module_locations` gives every call and every
  synthetic definition in the written module a debug location; with `--coverage=PREFIX`, `emit_coverage_modules` writes the
  module instead of `dce_emit_module`.

Working on the finished text keeps these passes indifferent to how a
function came to exist: closures, monomorphisations, drop glue and dyn
thunks are all `@name` references by then.

With `--check`, `--emit-core` and the other `--engine` print modes, the
complete walk and the module-end passes still run; `main` then unwinds the
buffer (`nurl_print_buf_unwind`) without writing a module, and, where the
core IR was asked for, `core_flush` prints it.

### Function names in LLVM

Semantic tables and diagnostics use source names. LLVM emission uses
`llvm_source_fn` for definitions and `llvm_call_fn` for references: in a
program (a module with `main`), an ordinary function is
`@__nurl_fn.<name>`, so names such as `open` and `strlen` cannot collide
with libc or take on its optimiser semantics, and `main` itself is
`@_nurl_main`, called by the C-ABI `main` wrapper. Explicit `&` external
declarations, `--keep=` roots and modules with no `main` keep their
external names. Calls, function addresses, methods, deferred drop bodies
and vtables all go through this boundary; diagnostics and DWARF keep
source names.

### What the emitted IR promises the optimiser

nurlc emits first-class aggregates (`%Point`, `%Shape`, `{ i1, T, E }`)
as SSA values. Two shapes LLVM cannot see through are never emitted
(`compiler/tests/agg_no_phi_ir.sh` holds both):

- **No `phi` that merges aggregates.** InstCombine folds an
  `extractvalue` into a phi only when it is the phi's one user, and an
  aggregate has a user per field: the tag of such a phi, or an option's
  flag, stays an `extractvalue` that no jump threading or value
  propagation reads. A value join (`?`, `??`) of an aggregate type
  therefore goes through a slot of the frame: each arm stores before its
  `br`, the join loads after its phis (`__agg_slot_new` /
  `__agg_slot_put` / `__agg_slot_get`; gen_cond's `c_jslot`, gen_match's
  `m_jslot`), and SROA and mem2reg give one scalar phi per field. A
  function or closure body whose result is an aggregate returns the same
  way: its `^` sites, the try's error exit and the fall-off value store
  into the result slot and branch to one exit block (`emit_ret_value`,
  `emit_agg_exit`, `__agg_ret__`), because SimplifyCFG merges several
  `ret %Agg` into exactly the phi this avoids. "Aggregate" here is
  `__ll_is_agg`: more than one word. A String, a Vec, a library handle, a
  struct of one such field and an enum of bare tags are one word, their
  phi folds, and they keep it.
- **No load of an immutable tag.** An enum variant is its place in the
  declaration, printed as that number (`<Variant>__tag`, `__variant_tag`;
  its `__global` mark is `=<tag>`). There is no `@Variant` global: a load
  of a global is opaque until LTO internalises it, after the pre-link
  inliner and jump threading have run.

An allocation is known to LLVM as one (`allockind`) while it is a call. The
common case of `nurl_alloc` is inlined at the link, and what is left of it is a
load from a freelist. A raw block's (`raw_block`, `nurl_block_alloc`) stays a
call for that reason: LLVM leaves such a block out, call and all, where
everything written to it is read back from registers.

What the runtime's allocator and the empty string are is said once, in the
module's header (`emit_header`): an allocation is never null (`nonnull` on
`nurl_alloc` and `nurl_zalloc`; the runtime aborts first), and
`@nurl_empty_blk` is the block of the one string every empty copy is, its
text 64 bytes in. The module's own `nurl_strdup` and `nurl_free` are short
inline definitions over `nurl_strdup_nonempty` and `nurl_free_nonnull` that
answer for null and for that string in place, so a slot that starts as a
copy of an empty literal and is never given another value costs nothing.

Three returns keep a `ret` of their own: a tail call's result
(`g_tail_reg`), which has to stand beside the call for the recursion to
become a loop; the body's last statement when no return before it took
the slot (`g_ret_top`, `g_ret_final`, `g_agg_ret_n`), the only exit of a
body that has no other; and any value that is no aggregate. The slot is
the function's result slot (`__ret_val__`, `__ret_slot`), the one a
return under a `;` defer leaves its value in; a closure body gets one from
its first return that needs it. A join one of whose arms returned keeps a
phi of its one remaining edge, which merges nothing. A temporary's drop
word carried past a `?` (`mem_join_drop_words`) is a phi of a one-word
handle beside its flag.

A new emission site that merges values of a possibly aggregate type takes
the slot (`__ll_is_agg` decides), never a hand-written `phi`.

One thing LLVM cannot work out is said by a constant: a mask leaves out the
low bits that its operand never has (`__mask_lower`;
`compiler/tests/mask_low_bits_ir.sh`). LLVM asks what a loop's variable can be
one step back, and `= g & + g 16 63` takes two: that `g` stays a multiple of 16
is lost, and with it the fold of each `& + g lane 63` to an `or`. nurlc works
out the low bits that an integer variable never has set, over all it is given,
and emits 48. A function is looked at only when it masks what an even step
gives, or has one that leaves 17 to 32 bits (`__mask_note` puts `;mask` behind
such a mask, and the pass takes it out), and a variable only when its address
goes nowhere.

The same pass works out the other end. `= s & + * s a c 0xffffffff` keeps `s`
below 2^32, and LLVM does not find that out either: its phi has 64 bits, and
x86 can split a chain of such steps, unrolled, into products of the first one
only where the constants fit in 32. So a variable of 64 bits whose every value is
below 2^32 (a masked one, another such variable, one widened from 32 bits or
fewer, a small constant, and what `&`, `|`, `^^` and `>>` make of these), and at
least one of them left by a constant mask, becomes an `alloca i32`: a store cuts
the value, a load widens it. Whatever is assumed of the variables together is
taken back until all of it holds.

### Ownership modes

In a default compile the ownership engine decides over the core IR, and
the borrow walk records rows only for functions that may use raw memory.
`--walk-decides` compiles with the walk alone and builds no core IR. The
other mode flags are listed in
[CORE_IR.md §7](CORE_IR.md#modes).

### Recovery and cleanup

The frontend pipeline runs inside journalled recovery. `main` owns its
source, codegen state and global tables outside that recovery extent and
releases them on success and on diagnostic failure alike. Lexers and
scoped symbol tables are also linked into the compilation context
(`g_live_lexers`, `g_live_symtables`): a normal release unlinks an
instance in constant time, and the final cleanup drains instances a
diagnostic abandoned. `walk_release` frees the walk's own state before
the module is written, where a compile holds the most at once. `tools/tests/test_compiler_cleanup.py`
checks under the sanitizers that a rejected compilation emits no IR and
leaks nothing.

## 3. Global state — families and owners

Globals fall into the families below. The generated appendix (§6) lists
every one with its writers; this section is the mental model. "Sym table"
below is the compiler's own scoped string→string map (`nurl_sym_new`,
`nurl_sym_def`, `nurl_sym_get`, `nurl_sym_push` / `nurl_sym_pop` for
scopes). Keys and values are interned: `nurl_sym_get` returns the interned
copy, a view that lives for the compile, or the empty string on a miss;
the caller releases nothing. Most keys are literals of the compiler's own
text. A literal's hash, length and interned copy are kept by its address
("Literal cells"), so a table asked for one compares an address instead of
bytes, and `__sym_lit_head` answers where the entry is the first of its
bucket. A key built at run time takes the general path.

| family | key globals | role and lifetime |
|---|---|---|
| input snapshots | `g_source_snapshots` | one snapshot of each source file per invocation, so every read (diagnostic excerpts, import replay) sees the same bytes; a `--stdin` overlay is the input path's snapshot (`__source_overlay`). `compiler_read_source` returns the snapshot, a view valid for the compile |
| diagnostics | `g_err_count`, `g_diag_recover_active` | error count and the recovery nesting depth; whole run |
| codegen cursor | `g_str_idx`, `g_did_ret`, `g_ret_forbidden`, `g_in_match_arm`, `g_defer_count`, `g_stmt_line`, `g_stmt_col`, `g_stmt_bare_*` | per-statement and per-function flags; reset on the boundaries that own them (grep their writers before trusting a reset) |
| last-type channel | `g_last_type` | the expression walk's implicit second result: `gen_expr` sets it through `nurl_set_last_type`; the caller reads it. Signedness is carried in the type string itself (`u8`/`u16`/… stay distinct from `i8`/`i16`/…); readers use `ty_is_unsigned`, emission normalises via `nurl_llty` |
| string literals | `g_str_syms`, `g_str_idx` | interned literal metadata, flushed as module constants |
| generics | `g_generic_syms`, `g_generic_struct_syms`, `g_struct_inst_syms` | stored templates (token streams) and the emitted-instance dedupe; whole run |
| traits/impls | `g_trait_syms`, `g_impl_ret_syms`, `g_impl_name_syms`, `g_impl_trait_syms`, `g_impl_pos_syms` | method dispatch keys `method##llvm_type` → return type / mangled name / owning trait / declaration site (coherence) |
| pending trait contracts | `g_trait_pending` | one record per source impl, with source snapshots and per-file diagnostic cursors, and the supertrait obligations `verify_super_obligations` proves; resolved by `resolve_trait_impls`, released before body emission |
| dyn traits | `g_dyn_needed`, `g_dyn_set`, `g_dyn_flat_out`, `g_dyn_flat_seen` | the traits used as objects (their names in order, and as a set), and the scratch strings in which a trait's methods, its supertraits' included, are listed |
| closures | `g_closure_defs`, `g_closure_types`, `g_func_count`, `g_type_count`, `g_closure_emit_base`, `g_type_emit_base` | deferred closure bodies and types; the `emit_base` watermarks make the between-items flush idempotent |
| result types | `g_res_type_syms` | `! T E` lowering metadata for try-propagation checking |
| borrow walk | `g_bck` (per-function rows), `g_bck_depth`, `g_bck_closure_depth`, `g_bck_errors`, `g_walk_raw_only` | rows recorded during the walk and analysed at the function's end (§2, "The fused walk") |
| escape analysis | `g_fn_inout`, `g_fn_sink`, `g_fn_escapes`, `g_fn_invoke_only`, `g_fn_ret_param`, `g_fn_unverified`, `g_pending_escape` and the other `g_fn_*` tables | interprocedural summaries per function; `g_pending_escape` holds checks parked on calls to functions compiled later, replayed by `resolve_pending_escapes`. The core IR prints them as `sum` lines |
| auto-drop | the `mem_*` journal, `g_auto_drop_strings` | owned-resource journal driving scope-exit releases |
| address origins | `origin_*`, `g_origin_functions`, `g_origin_returns` | the compilation's address-dependency graph (§4) |
| DWARF | `g_dbg_*` | metadata id allocator and queued `!DI*` blobs; only under `-g` |
| lint | `g_lint*` | usage recording; only under `--lint` |
| core IR | `g_core_*`, `g_ct_*` | the function being built: statement words, variables, places, the operand stack, the temporaries not yet released; the printed module. Built in a default compile; idle (`g_core_on` 0) under `--walk-decides` or `--walk-rows-off` |
| ownership engine | `g_eng_*`, `g_f_*`, `g_sm*`, `g_sx_*` | the engine's mode flags, the function it is reading, the module's summaries ([CORE_IR.md §7](CORE_IR.md#7-the-ownership-engine)) |
| visibility/modules | `g_vis_syms`, `g_pending_pub` | import graph and `pub` tracking for cross-file access checks |
| module emission | `g_dce_*`, `g_split_*`, `g_tf_*`, `g_sanitize_address` | the buffered module, the live-function index, type reordering, partitioning and the ASan attribute; written at the module's end |

Every table is allocated in `main()` or on first use, and the process
compiles exactly one program: there is no reuse between files except
through `$` imports walked in the same run. A new global is declared next
to its family and initialised where the family is; then regenerate the
appendix (§6).

## 4. Memory discipline

`tools/leakgate.sh` (CI, zero tolerance) requires the self-compile to leak
nothing; `tools/memgate.sh` (CI) holds its peak RSS to a budget. The
rules that keep both:

- `nurl_str_slice`, `nurl_str_cat`, `nurl_str_cat3` and `nurl_str_cat4`
  always return a fresh owned allocation. Emitted auto-drop frees a
  string temporary passed directly as a call argument, so a helper that
  returned a borrowed pointer (a suffix of its input) would be freed by
  its caller. `nurl_llty`'s comment documents the same hazard.
  `nurl_sym_get` and `compiler_read_source` return views that live for
  the compile (§3); the caller releases nothing.
- The compiler's own code is checked like any program's. Raw memory is in a
  few functions behind which the rest needs none, and each says in its
  `// SAFETY:` comment why it is sound for every argument
  (`tools/unsafe_ratchet.py --list compiler` lists them; CI lets their number
  only fall):
  - a table of numbers (`nt_new`, `nt_get`, `nt_set`, `nt_room`, `nt_free`) is
    known by its number, and an index past its end ends the compile;
  - a symbol table and a lexer are handles (`sy_at`, `lx_at`), whose word is
    masked to a place in one block;
  - the module's text is read and written through `ir_*`, and a pass gets
    another text for the length of a call (`__ir_use`);
  - a string global holds a text of the compile's pool: `= g ( __keep v )`.
- Memory is saved at call sites, by algorithm: walk a string by index
  through a view of it (`: ( Slice u ) txt_v ( slice_of_str txt )`, then
  `( slice_byte txt_v i )`, 0 past the end), which measures it once,
  instead of re-slicing remainders. `nurl_str_get`
  measures the string as far as the index on every call, except in a loop
  that walks a binding made outside it: there the call reads through a
  frame word that says how much of the string holds no NUL (`;swk`,
  `__swk_lower`). A store to the binding, or a call handed its address,
  starts the word over; an `inout` parameter, a binding whose address got
  out (a capture by its address) and `unsafe` code keep the plain call.
  Build outputs in
  one exact-size buffer instead of concatenating in a loop.
- A helper's result is collected because of its ownership summary. Three
  ways to lose it: returning `^ # s ( strdup … )`, where the cast hides
  freshness from return-site inference (add the function to
  `__own_fresh_fill`, the list of the compiler's own functions that hand
  back a fresh string on every path; it holds for `compiler/nurlc.nu` and
  the seed beside it in the tree the library is read from, and for no other
  program); losing a forward call's dynamic ownership proof before
  its consumer captures it; and a mixed join (a borrowed parameter on one
  arm, a tracked local on the other), which vetoes the marker for the
  whole function. A new string-returning helper is checked with
  `leakgate` first.
- If `memgate` fires, instrument first: per-site counters over the
  `nurl_str_slice` / `str_skip_word` call sites find the allocation that
  grew.

Address ownership has a compilation-owned dependency graph (`origin_*`).
Each binding has a stable node; assignments add edges, so a loop backedge
does not lose a dependency whose parameter origins are still unknown.
Calls add conditional edges gated by a callee's returned-root or consuming
parameter. A worklist propagates inline 64-bit sets, with sparse overflow
words for larger arities. Lifted closure parameters and hidden capture
inputs have their own index domain. Root-buffer identity is separate from
embedded-reference facts: releasing a new closure environment does not
release the objects it references. The graph's facts and the diagnostic
implications converge together before the private argument-drop constants
are emitted; LLVM folds those constants at normal optimisation levels.
`origin_free` releases the graph on successful and rejected compilations.

Temporary consumers have no helper-name whitelist. Each argument's sink,
returned-address, embedded-reference and unverified-call facts decide
whether the caller may release it. An aggregate result does not itself
retain its inputs; a scalar result does not prove that it discarded their
addresses. Unknown foreign and indirect calls propagate retention through
source wrappers in the lifetime-only `g_fn_unverified` summary,
independently of diagnostic escape contracts.

Primitive effects are read from the emitted LLVM declarations. Pointer
parameters need `nocapture` and `nofree`; a `readonly` function may
instead return an alias, which is recorded in the address graph. Terminal
calls such as `nurl_panic` use the unwind journal and do not promise
`nofree`. These attributes use the
[LLVM 15 contracts](https://releases.llvm.org/15.0.0/docs/LangRef.html#parameter-attributes).
The custom function attribute `"nurl.value-only"="1 3"` records zero-based
scalar argument positions whose audited primitive role is data, such as a
length or an allocation size. An integer type alone grants no such
contract: it can carry an address. Source definitions do not inherit a
same-named primitive's effects; user FFI declarations remain unverified
unless an actual primitive contract applies. This metadata adds no
source-language FFI syntax.

A mutable string initialised from a proved owned local receives its own
copy, so later assignments can release replacements and joins can keep
previous values. Borrowed parameters, guarded results and opaque casts
keep their identity; the spelling `s` alone does not authorise copying an
address as text.

## 5. Changing the compiler safely

1. `./check.sh compiler/nurlc.nu`: the frontend gate, with the compiler
   currently in `build/`.
2. Build and self-compare: the old binary and the new one must emit
   byte-identical IR for the same source unless the change is meant to
   alter codegen (then goldens move, and the change says why).
3. `./build.sh`: the bootstrap fixed point (stage 1 ≡ stage 2), a stage-2
   compile of `compiler/nurlc.nu` with no warnings, the golden corpus and
   the IR checks (`compiler/tests/*_ir.sh`, `core_ir.sh`, …). For
   ownership changes the `borrow_*` goldens are the behavioural spec, and
   a new expression form needs its core IR hook
   ([CORE_IR.md §4](CORE_IR.md#4-completeness-is-checked-not-assumed)).
   One that means to change no verdict, a merge into the engine included, is
   held to the compiler before it: `python3 tools/fuzz/owndiff.py --base REF`
   ([tools/fuzz](../../tools/fuzz/README.md#two-compilers-over-ownership-owndiffpy)).
4. `./tools/memgate.sh`: the peak-RSS budget.
5. `./tools/dcegate.sh`: the dead-function pass still drops unreachable
   code and still keeps the indirect routes (dyn vtable thunks, `% Drop`,
   closures, monomorphs). The corpus catches only the second half: a pass
   that kept everything would stay green.
6. `./tools/leakgate.sh`: the self-compile leaks nothing. Needs
   `./build.sh --san --no-tests` first; zero tolerance.
7. The sanitizers run in CI (`./build.sh --san` and
   `compiler/tests/run_san_tests.sh`); run them locally when touching drop
   or ownership codegen.

## 6. Appendix — every global and its writers (generated)

`python3 tools/gen_globals_map.py` regenerates this table from
`compiler/nurlc.nu`: every module-level `: ~` global, the line it is
declared on, the functions that assign it (`= g_x …`), and its
declaration comment (shortened, task references removed). It rewrites
everything from the table's header line to the end of this file; do not
edit the table by hand. Line numbers are those of the source the table was
generated from.

| global | declared | written by | holds |
|---|---|---|---|
| `g_ab_at` | :6040 | `__arg_blk_tail`, `__gen_call_kwargs_body`, `gen_call_body` | The argument being compiled is a block, and starts here: the literal it ends in, `( f { … @ T { p } } )`, is … |
| `g_ab_lend` | :6042 | `__gen_call_kwargs_body`, `gen_call_body` |  |
| `g_ab_lex` | :6041 | `__gen_call_kwargs_body`, `gen_call_body` |  |
| `g_ab_lit` | :6043 | `__arg_blk_tail`, `__gen_call_kwargs_body`, `gen_call_body` |  |
| `g_agg_arg_lend` | :6034 | `__arg_blk_tail`, `__gen_call_kwargs_body`, `gen_call_body` | 1 while the call argument being compiled is an aggregate literal its callee may hand back whole (gen_call); … |
| `g_agg_fpfx_st` | :5610 | `__gen_agg_lit_body`, `__gen_field_store_body` | Where a struct literal generated now goes (gen_agg_lit's agg_fpfx): 0 bound by a name, 1 a path not known, 2 … |
| `g_agg_lit_copied` | :698 | `__gen_agg_lit_body`, `gen_agg_lit` | the literal being built copied every field it was given lent, beside one of its own (CORE_VF_AGGCOPY) |
| `g_agg_lit_last` | :697 | `__gen_agg_lit_body`, `gen_agg_lit` | does the literal just built keep a field as a lend (g_agg_lit_lends, for the literal it is nested in) |
| `g_agg_lit_lends` | :706 | `__gen_agg_lit_body`, `gen_agg_lit`, `mem_udrop_alias_lend` | the literal being built keeps a field as the lend it is - no copy, the return answers per run … |
| `g_agg_regs` | :3400 | `__agg_field_journal_end`, `__agg_field_journal_flush`, `gen_fn_decl_concrete` |  |
| `g_agg_ret_n` | :3098 | `__gen_closure_expr`, `emit_ret_value`, `gen_fn_decl_concrete` | How the returns of the body being compiled reach its exit (emit_ret_value): how many stored an aggregate into … |
| `g_agg_tab` | :3401 | `__agg_note` |  |
| `g_agg_vals` | :3399 | `__gen_slice_literal_body`, `gen_fn_decl_concrete` | What the literals being compiled have put together so far, an entry each in g_agg_tab: the values of a slice … |
| `g_agg_wrap_named` | :6050 | `__arg_blk_tail`, `__gen_agg_lit_body`, `__gen_call_kwargs_body`, `gen_call_body` | 1: the option or result literal just built as an argument holds a binding's value that has no copy |
| `g_al_seen` | :1445 | `eng_fn_begin` | the alias sets av_make has met in this function (an im_ map: set → 1) |
| `g_alias_lends` | :699 | `mem_udrop_alias_lend` | how many times a name handed on was a second name of a parameter, lent with it (mem_udrop_alias_lend) |
| `g_alias_rewritten` | :621 | `alias_rewrite_source` | The files read as an import alias rewrote them (each of the module's own names prefixed, … |
| `g_alias_seconds` | :56030 | `__import_spelling` | `sp##` entries in it: modules a file spells its own way |
| `g_alias_tab` | :56031 | `__alias_tab` |  |
| `g_alp_n` | :5494 | `__arg_param_lend_root` |  |
| `g_alr_n` | :5487 | `__arg_lend_root`, `__lend_standin` |  |
| `g_am_cond` | :3461 | `gen_cond`, `gen_fn_decl_concrete` |  |
| `g_am_exited` | :3460 | `__rp_exit`, `gen_fn_decl_concrete` | For a raw string parameter the function may take over (its entry registration, __journal_sink_str_params): … |
| `g_amv_cur` | :89284 | `amv_close`, `amv_open` | Phase 2: an immutable `: T b a` whose RHS is a bare identifier naming a non-parameter heap binding moves `a` … |
| `g_amv_src` | :89285 | `amv_open` |  |
| `g_ao_names` | :6049 | `__gen_agg_lit_body` | How many fields of literals built as arguments hold a binding's own value: not the literal's to release. |
| `g_arcp_any` | :4286 | `__arcp_note` | Whether any callee takes an Arc (`arcp##`, §6.5), and whether the function being compiled has handled one … |
| `g_arg_at` | :59657 | `__arg_at` |  |
| `g_arg_boxed` | :6046 | `__gen_agg_lit_body` | 1: the literal about to be made, a field of one that is an argument, goes into a variant's box. |
| `g_arg_col` | :59656 | `__arg_at` |  |
| `g_arg_end` | :59660 | `__arg_at`, `__arg_at_nth` | …and the offset it ends before, where another argument was read after it. |
| `g_arg_ident_log` | :3304 | `gen_call_body`, `gen_ident` | --strict-borrowck only: every binding NAME read while generating the current call argument, including reads … |
| `g_arg_join_set` | :4011 | `__gen_call_kwargs_body`, `gen_call_body`, `mem_arg_temps` | Set when a `?` / `??` argument's ownership bit waits in `__argtmp_joinown__` for mem_arg_temps: the symbol is … |
| `g_arg_line` | :59655 | `__arg_at` | Where the argument being checked starts: the line, the column and the source offset (-1: its text is not in … |
| `g_arg_litown_set` | :4006 | `__gen_call_kwargs_body`, `gen_call_body`, `mem_arg_temps` | Set when a literal argument's owned fields wait in `__argtmp_litown__` for mem_arg_temps: the symbol is … |
| `g_argtmp_inert` | :686 | `mem_arg_temps` | the argument mem_arg_temps just read is an inert literal |
| `g_argtmp_set` | :685 | `mem_arg_temps` | which of `__argtmp_one__` (1), `__argtmp_part__` (2) and `__argtmp_owned__` (4) mem_arg_temps wrote for the … |
| `g_argtmp_udrop_n` | :4305 | `mem_arg_temps`, `mem_drop_arg_temps` | How many call temporaries mem_arg_temps listed for a release swept as a `% Drop` call (`__argtmp_udrop__`) … |
| `g_arm_call` | :5886 | `__arm_hown1`, `__gen_match`, `mem_arm_hown` | The call whose answer mem_arm_hown last handed back as the arm's bit (`callee`, a non-generic call's own … |
| `g_arm_cur` | :5840 | `__gen_match`, `gen_cond`, `parse_program` |  |
| `g_arm_curs` | :5790 | `__gen_match`, `gen_cond` | (-3: a call's argument, whose arms only lend a `sink` parameter of a type with no copy; what takes it over … |
| `g_arm_fresh` | :5878 | `__arm_hown1`, `mem_arm_hown` |  |
| `g_arm_join_at` | :4393 | `__gen_match`, `gen_cond` | Where the join whose arm is generated next starts, or -1 when it is no statement: gen_cond's and gen_match's, … |
| `g_arm_nc` | :5893 | `__arm_nc_is`, `mem_arm_hown` | Who answers for an arm that hands on a binding whose value a call made (mem_arm_hown: that call's … |
| `g_arm_place` | :5904 | `__gen_match`, `gen_cond`, `mem_arm_hown`, `parse_program` | (Is there one the arm just judged hands the value of on, and one the value of the join just ended may be in: … |
| `g_arm_qval` | :6058 | `__gen_match`, `gen_cond` | 1 from gen_match to the `?` / `??` that is an arm's whole value, in a match whose value is taken: that join's … |
| `g_arm_sure` | :5882 | `__arm_hown1`, `mem_arm_hown` | Did it hand on a binding that owned its value from where it was made? The arm's flag of it is then set, … |
| `g_arm_try` | :3422 | `__gen_match` | The arm whose value mem_arm_hown judges is that of a `\` (__try_arms). |
| `g_arm_val` | :4362 | `__gen_match`, `gen_block_expr`, `gen_cond` | Whether the arm about to be generated hands its value on (gen_cond / gen_match set it before each arm; the … |
| `g_arm_valu` | :6054 | `__gen_match`, `gen_cond` | 1 while mem_arm_hown asks about an arm of a join whose value is taken (gen_cond's c_valu, gen_match's m_val): … |
| `g_at` | :168181 | `__ext_compute` | i64[n]: 1 when function n's address is taken |
| `g_auto_drop_strings` | :5254 | `__main_run` | Phase 2B auto-drop-strings feature flag. Default ON. Compiler's own source uses patterns (strings stored via … |
| `g_av_all` | :1444 | `eng_fn_begin` | an AV → the loans it is or holds + 1 (a set), for this function |
| `g_av_key` | :1151 | `av_make` | av_make's key: an AV's four words, put in place |
| `g_av_none` | :1021 | `eng_fn_begin` | the AV of a value with nothing to follow, in this function's sequences |
| `g_backs_whole` | :51884 | `mem_fn_backs_whole` | 1 while mem_fn_backs_whole asks. |
| `g_bck` | :3424 | `__main_run` | sym handle for the borrow checker's per-function |
| `g_bck_ab_any` | :4336 | `bck_analyze`, `bck_borrow_begin`, `bck_walk_seq` | Whether any borrow of this function's walk is one of a payload (`ab_`). |
| `g_bck_abort_wait` | :3661 | `__compile_pipeline` | do not abort on the spot — every violation is surfaced in one run, the same as a C compiler; the diagnostic … |
| `g_bck_ah_any` | :4340 | `__ah_mark`, `bck_analyze` | …and whether any owner of its walk holds views of one (`ah_`): a Vec, a map, a struct a payload view was … |
| `g_bck_ajn` | :3968 | `__bck_arm_join` | The value `?`s whose arms' stores are kept apart (__bck_arm_join): a counter for their ids, and how many … |
| `g_bck_ajp` | :3972 | `__bck_arm_join`, `__bck_flush_arm_joins`, `bck_fn_begin` |  |
| `g_bck_ans_union` | :572 | `__bck_walk_scc` | 1 while a walk's answers add to the ones published (a component's fixed point) |
| `g_bck_bind_owns` | :85939 | `__rp_apply`, `bck_record_binding`, `gen_let_or_struct` | …and 1 while gen_let records a binding that owns its value — not one a call lent it (g_bck_rhs_lend), whose … |
| `g_bck_bind_scalar` | :85925 | `bck_record_binding` | Set by bck_record_binding for its row: 1 when the binding holds no heap value and no address (a scalar), so … |
| `g_bck_bind_sown` | :85956 | `bck_record_binding`, `gen_assign`, `gen_let_or_struct` | …and 1 when it is an `s` that owns the buffer it points at (field 5 `o`): a tracked owned string, every … |
| `g_bck_bind_udrop` | :85932 | `bck_record_binding` | …and 1 when an owner that may hold views (class 3) holds a value with a `% Drop` of the program's own that … |
| `g_bck_bind_wview` | :85927 | `bck_record_binding` | …and 1 when that view owns nothing (field 5 `w`, bck_record_binding). |
| `g_bck_br_next` | :5706 | `bck_walk_seq` | What the borrow a borrow row begins is a copy of (bck_byte_root), handed to bck_borrow_begin; -1 for none … |
| `g_bck_brev_id` | :5710 | `bck_analyze`, `bck_br_event` | The binding whose `let` / `=` row the walk is in, and what it was a copy of before that row (bck_br_event): … |
| `g_bck_brev_prev` | :5712 | `bck_br_event`, `bck_br_set` | (-2: not read yet — read at the event's first mark, bck_br_set.) |
| `g_bck_brw_on` | :3497 | `bck_note_borrow`, `bck_note_moved_field`, `bck_record` | Whether bck_note_borrow puts a source expression (g_bck's `brwsx`) on the borrow row it records (field 8), … |
| `g_bck_bty_any` | :5577 | `bck_analyze`, `bck_bind_row` | …and some owner that may hold views was bound with its struct type known (`bty_`, __bck_field_owns). |
| `g_bck_bvr_any` | :5664 | `__bck_enders_note`, `bck_analyze` | 1 once a call's row of the function walked ended a binding (`bvr_`, __bck_enders_note): only then is there … |
| `g_bck_bxf_any` | :5606 | `bck_analyze`, `bck_borrow_transfer`, `bck_walk_seq` | …and whether it has moved a borrow onto a field path (`bxf_`, bck_borrow_transfer's direct mode): its owner's … |
| `g_bck_cap_names` | :3327 | `__gen_closure_expr`, `bck_add_cap_name`, `bck_fn_begin` | Names of `:`-bound closures in the CURRENT function whose capture list is non-empty — the allocation-free … |
| `g_bck_cap_via` | :3338 | `__bck_walk_one`, `__cap_via_note`, `__gen_closure_expr`, `bck_fn_begin` | For the current function, which closure binding made a captured handle reachable at a use site: a map from … |
| `g_bck_close` | :92795 | `bck_index_closes` | i64[n]: close index + 1; 0 = unmatched |
| `g_bck_closure_depth` | :3645 | `__gen_closure_expr`, `parse_program` | >0 while parsing a closure body — the bck |
| `g_bck_cuo_any` | :6172 | `bck_analyze`, `bck_handle_match` | 1 once this walk recorded the owner of a `??` payload cursor (`cuo_`): bck_sx_name asks a name past its arm … |
| `g_bck_cuo_sweep` | :6174 | `bck_borrow_sweep` | 1 while a sweep goes on through a part's owner (bck_borrow_sweep). |
| `g_bck_cv_leaf` | :85978 | `bck_walk_seq` | Set while the walk asks what a value stored into a closure's capture views (bck_sx_name's `cv_` leaves), and … |
| `g_bck_cw0` | :5642 | `bck_cursor_watch` |  |
| `g_bck_cw1` | :5643 | `bck_cursor_watch` |  |
| `g_bck_cw2` | :5644 | `bck_cursor_watch` |  |
| `g_bck_cw3` | :5645 | `bck_cursor_watch` |  |
| `g_bck_cwn` | :5641 | `bck_cursor_watch` | …and the ids a row may concern them through (bck_cursor_watch): up to four in `g_bck_cw0`…`g_bck_cw3` … |
| `g_bck_dep_ret` | :6127 | `__gen_ret`, `bck_fn_begin` | (…and whether the function has any such return by dependencies — what bck_local_source asks of an owner a … |
| `g_bck_depth` | :3433 | `__bck_arm_block`, `__gen_closure_expr`, `__ret_blk_exit_flush`, `bck_block_enter` +2 | block-nesting depth during the statement walk |
| `g_bck_dg` | :3430 | `bck_add`, `bck_add_word`, `bck_put` | A digest of g_bck's content, kept while a loop is walked (bck_put): the XOR of one hash per key and value, so … |
| `g_bck_dlx_line` | :3591 | `bck_exit_maybe_defers` | …and its line |
| `g_bck_dlx_p` | :3590 | `bck_exit_maybe_defers` | while an exit's replay runs a defer further down a loop around it: the exit's row (bck_exit_maybe_defers) |
| `g_bck_dser` | :6234 | `bck_intern` |  |
| `g_bck_elx_any` | :5702 | `__bck_elx_note`, `bck_analyze` |  |
| `g_bck_end_elem` | :5661 | `__bck_cursor_views_end`, `bck_borrow_sweep0` | 1 while bck_view_end ends the views recorded of an owner for a buffer of one of its ELEMENTS moving (a view … |
| `g_bck_end_eonly` | :5649 | `__bck_fe_moved_out`, `bck_borrow_sweep0`, `bck_cursor_edit` | Set while a borrow end comes from elements dropped or replaced (not the value itself): an owner holding a … |
| `g_bck_end_fcx` | :5673 | `bck_borrow_sweep0` | …and the cursor of the `~` loop whose own element's buffer moves (`fcx_` of the element the change went … |
| `g_bck_end_hc` | :6157 | `bck_borrow_sweep0` | 1 while a copy of an owner's own handle grown ends the views through its elements: a `~` loop's cursor over … |
| `g_bck_end_predefer` | :85950 | `bck_end_post_defer` | While bck_end_post_defer ends what an exit releases before its defers: whether the caller's storage is left … |
| `g_bck_end_thru` | :5669 | `bck_borrow_sweep0` | 1 while bck_borrow_end ends the borrows of an owner for a change made THROUGH a borrow of one of its elements … |
| `g_bck_end_views` | :568 | `bck_root_end` | 1 while bck_root_end ends a field path's borrows: only its views |
| `g_bck_end_wid` | :5675 | `bck_borrow_sweep0` | …and that borrow itself (bck_br_survives): -1 for none. |
| `g_bck_end_wroot` | :5653 | `__bck_fe_moved_out`, `bck_borrow_sweep0` | …and, when the elements changed through a borrow, what that borrow's bytes are a copy of (bck_byte_root): a … |
| `g_bck_end_wroot_id` | :6169 | `bck_borrow_sweep0` | The binding a growth sweep went through, `wroot`. |
| `g_bck_ending` | :85942 | `bck_end_post_defer`, `bck_scope_drop` | The ids a scope's end has released so far, as it releases them (bck_scope_drop): dropped already, not after … |
| `g_bck_epy_any` | :5618 | `bck_handle_match` | A `??` arm's payload read in place out of a program enum's binding (`epy_` + owner: the payloads, … |
| `g_bck_err_note` | :85946 | `bck_check_moved_reads`, `bck_defers_release_ret`, `bck_emit_error_at`, `bck_walk_seq` | A sentence the next borrow-check error ends with (bck_emit_error): what the read it names is, where that is … |
| `g_bck_errors` | :3650 | `__ptr_stale_warn`, `__ptr_stale_warn_at`, `bck_emit_error_at` | count of borrow errors emitted so far. Errors |
| `g_bck_fall_sx` | :6063 | `__gen_match`, `gen_block_expr`, `gen_block_ret`, `gen_cond` | Set from a returning block (gen_block_ret / gen_block_expr) or a join arm to a statement-form `?` / `??` / `{ … |
| `g_bck_fdo_any` | :6154 | `__bck_fe_take_begin`, `__bck_fe_take_end`, `bck_analyze` | …and how many of those loops hold what they iterate now: g_bck's `fdo`, which no row of their bodies may read … |
| `g_bck_fdr_any` | :6151 | `__bck_fdr_add`, `bck_analyze` | Whether a `~` loop of that function moves its element out: the elements of those loops being walked are … |
| `g_bck_fe_live` | :5634 | `bck_analyze`, `bck_walk_seq` | …and how many `~` loops are being walked: only inside one can a borrow's end reach a loop's element (`feb_`, … |
| `g_bck_fep_any` | :5637 | `__fe_owner_note`, `bck_analyze` | …and whether one was filed under a path (`feoallp`, __fe_owner_note): the end of a binding holding that path … |
| `g_bck_fevar` | :3893 | `bck_block_enter`, `bck_fn_begin`, `gen_foreach` | A `~ x xs` loop's element binding is waiting for its body's block row (`pending_fevar` in g_bck names it). |
| `g_bck_fmv_any` | :6147 | `__bck_empties_mark`, `__bck_fe_take_end`, `__bck_unw_takes`, `bck_analyze` +2 | Whether a callee took a field path in the function being walked: its ids, one a word, are g_bck's `fmv`, … |
| `g_bck_fn` | :570 | `__bck_walk_one`, `__gen_closure_expr`, `borrowck_fn_end` | the function being walked, whose g_fn_vkeeps it decides (a closure body's: its literal's, `__closure_N`) |
| `g_bck_fq` | :5948 | `bck_walk_seq` | The order field readers were bound in, for bck_fview_take. |
| `g_bck_fv_any` | :5950 | `bck_analyze`, `bck_walk_seq` | Was a field viewer (`fb_`) bound in this function at all? |
| `g_bck_gen` | :3582 | `bck_analyze` | analyzed-function generation for the binding-name |
| `g_bck_gen_pfx` | :3581 | `bck_analyze` | …as a key spells it |
| `g_bck_has_borrow` | :91544 | `__bck_fe_cursor_bind`, `__fe_owner_note`, `bck_analyze`, `bck_borrow_begin` +2 | Set once a function records a borrow: only then does the walk compare states row by row to end borrows whose … |
| `g_bck_has_cursor` | :5592 | `bck_analyze`, `bck_handle_match` | …and whether it has bound a `??` arm's payload as a cursor over the option binding it matched … |
| `g_bck_has_cv` | :85979 | `bck_analyze`, `bck_walk_seq` |  |
| `g_bck_has_defers` | :3588 | `bck_analyze` | the function being walked has a `;` defer site (defer_blocks non-empty) |
| `g_bck_has_deps` | :5554 | `bck_analyze`, `bck_dep_add` | Whether this function's walk has recorded any view dependency (bck_dep_add), and statement `vpass` rows … |
| `g_bck_has_paths` | :91546 | `bck_analyze`, `bck_intern` | Set once a function interns a field path (`s.items`, bck_intern). |
| `g_bck_hc_any` | :5595 | `bck_analyze`, `bck_walk_seq` | …and whether it has marked a borrow a copy of an owner's own handle (`hc_`, bck_view_end_via): a `let` clears … |
| `g_bck_held_any` | :93694 | `__bck_seed_held`, `bck_analyze` | 1 once the function walked has a parameter's pseudo (__bck_seed_held): only then can a holder hold a copy of … |
| `g_bck_hn_any` | :93698 | `bck_analyze`, `bck_sx_handle_mark` | 1 once the function walked has a copy of an element's handle among its sources (`~^id`, bck_sx_handle_mark): … |
| `g_bck_ho_any` | :5599 | `bck_analyze`, `bck_xlate_row1` | …and whether codegen handed an owner's old value to a borrower for certain (`pendho` rows, bck_note_handover; … |
| `g_bck_hr_any` | :5615 | `__bck_hr_set`, `bck_analyze` | …and once a binding was marked a copy of another's handle or a part of one (`hr_`, __bck_hr_set): a `let` … |
| `g_bck_inew` | :6235 | `bck_intern` |  |
| `g_bck_inn` | :3586 | `bck_analyze`, `bck_intern` | next dense binding id within the current function |
| `g_bck_inp_any` | :6186 | `bck_analyze` | …and whether it has an `inout` parameter (g_bck's `inp`, their ids): each exit hands those back to the caller … |
| `g_bck_iter_live` | :6082 | `__gen_closure_expr`, `bck_fn_begin`, `bck_iter_enter`, `bck_iter_exit` | 1 while the code being compiled sits in a `~` loop over a container (`iter_containers` in g_bck is not … |
| `g_bck_jgb_any` | :5612 | `bck_analyze`, `bck_walk_seq` | Set once a `:` binding of a `?` / `??` took an owner (bck_join_giveback). |
| `g_bck_let_jv` | :3494 | `gen_assign`, `gen_let_or_struct` | …and whether that right-hand side was a join or a value block: a borrow of it is a copy of the handle an arm … |
| `g_bck_let_sx_last` | :3489 | `gen_assign`, `gen_let_or_struct` | The last `let`'s right-hand source expression (g_bck_rhs_sx), kept past its row: a join it bound is followed … |
| `g_bck_loop_defers` | :3589 | `bck_analyze` | …and one of them inside a `~` loop's body |
| `g_bck_lpa_any` | :6167 | `bck_analyze`, `bck_take_plend` | 1 once a binding was bound to what a borrow lent (`lpa_`). |
| `g_bck_match_sx` | :4342 | `__gen_match`, `bck_record` | The source expression of the call a `match` row matches (gen_match). |
| `g_bck_nch_any` | :93659 | `__src_mark_nc`, `bck_analyze` | …and whether any handle copy was marked one an owner cannot copy in (`nch_`, __src_mark_nc) — none: … |
| `g_bck_nosib` | :5584 | `bck_borrow_transfer` | …and whether bck_borrow_transfer is re-pointing a dependency this very row made at the value moved in (a … |
| `g_bck_nrows` | :91551 | `__bck_rows_drop`, `bck_row_put` |  |
| `g_bck_own_params` | :565 | `__bck_walk_one`, `__gen_closure_expr`, `borrowck_fn_end` | the parameters the function being walked owns (a safe `sink s`) |
| `g_bck_ownerless` | :3578 | `__bck_flush_ppends`, `bck_stash_store`, `bck_take_owner_stores` | owner-less `store` rows pending in this statement (bck_take_owner_stores) |
| `g_bck_pbo_any` | :6183 | `bck_analyze`, `bck_borrow_sweep0` | 1 once a walk saw a field of a borrowed copy taken by its reader (`pbo_`, bck_fview_take): its write-back is … |
| `g_bck_pcap` | :91557 | `bck_intern` |  |
| `g_bck_pm_slot` | :60113 | `bck_list_len` |  |
| `g_bck_pn` | :91556 | `bck_intern` |  |
| `g_bck_pr` | :91555 | `bck_intern` | Per id of the function analysed now: the binding it belongs to (itself unless a field path) and a path's … |
| `g_bck_pt_gen` | :3580 | `bck_partner_link` | g_bck_gen of the last function that linked two bindings (bck_partner_link) |
| `g_bck_pvpass_n` | :5713 | `__vself_place`, `bck_flush_vpass`, `bck_side_lists_put`, `bck_side_lists_take` +6 |  |
| `g_bck_pvt_any` | :5620 | `__pvt_note` | (`pvt_<name>@<line>` → `pvar_<id>`: a program enum payload's variant, gen_match.) |
| `g_bck_quiet` | :571 | `__bck_try_exit_after_call`, `__bck_walk_scc`, `resolve_unw_refills` | 1 while a walk only makes its answers: no diagnostic (__bck_walk_scc) |
| `g_bck_rcap` | :91552 | `bck_row_put` |  |
| `g_bck_rcf_any` | :5625 | `__bck_rcf_link`, `bck_analyze` | Some binding of this function is an `rc_clone` of another: their Rc is one value, a family (`rcr_` the … |
| `g_bck_rcf_busy` | :5630 | `bck_dep_add` |  |
| `g_bck_rcix` | :4320 | `__bck_rcix_sync`, `walk_release` | g_bck_rcty by key — `name=`, `name~=`, `name+=` — each the bar list of what was noted under it … |
| `g_bck_rcix_ok` | :4321 | `__bck_rcix_sync`, `__bck_walk_one`, `__gen_closure_expr`, `bck_fn_begin` |  |
| `g_bck_rcty` | :1558 | `__bck_rc_note`, `__bck_walk_one`, `__gen_closure_expr`, `bck_fn_begin` | The bindings and field paths of the function being walked that hold an `Rc` handle, as `name=type` words … |
| `g_bck_rd_slot` | :60112 | `bck_list_len` | Byte length of one of g_bck's statement lists (`reads`, `pmoves`) in O(1): g_bck is one flat scope that never … |
| `g_bck_rec_off` | :3603 | `__main_run`, `gen_fn_decl_concrete` | >0 while the borrow checker's capture hooks must not record. Used to be spelled `g_bck_closure_depth != 0`, … |
| `g_bck_ret_dep` | :6123 | `__bck_fall_ret_record`, `__gen_ret` |  |
| `g_bck_ret_guard` | :3587 | `bck_exit_maybe_defers`, `bck_walk_seq` | while a return's defers replay: the owner it hands back (bck_apply_defers) |
| `g_bck_ret_line` | :3592 | `bck_walk_seq` | …and that return's line |
| `g_bck_ret_sx` | :6122 | `__bck_fall_ret_record`, `__gen_ret` | The source expression of a returned view (field 8 of its `ret` row), and 1 when it is an owner returned by … |
| `g_bck_ret_whole` | :6143 | `__bck_fall_ret_record`, `__gen_ret` | The bare binding a `^` hands back whole (`^ h`, not `^ . h f`): the ret row's name field, so the walk can ask … |
| `g_bck_rhs_callee` | :85962 | `__rp_apply`, `gen_assign`, `gen_let_or_struct` | The call a `let` / `assign` binds the result of (field 6 of its row): a lend the walk learns from the … |
| `g_bck_rhs_fview` | :5943 | `__mem_udrop_bind_flag` | A field viewer's path a binding bound from it inherits. |
| `g_bck_rhs_ident` | :87401 | `__rp_apply`, `gen_assign`, `gen_let_or_struct` | …or whether it is a binding's name: a copy of that binding's own value (`= cur nxt`, a cursor pair swapped — … |
| `g_bck_rhs_lend` | :87390 | `__rp_apply`, `gen_assign`, `gen_let_or_struct` | Set by a binding whose right-hand side is a call: the sources a borrow of its result has … |
| `g_bck_rhs_path` | :5941 | `bck_note_borrow`, `gen_assign`, `gen_let_or_struct` | …and the path a binding's field-read right-hand side named (`: T n . h name` → `h.name`): what a borrow … |
| `g_bck_rhs_sx` | :85965 | `__rp_apply`, `gen_assign`, `gen_let_or_struct` | The source expression of a `let` / `assign`'s right-hand side (field 8 of a view's row, g_srcx_on): its … |
| `g_bck_rhs_whole` | :87398 | `__rp_apply`, `gen_assign`, `gen_let_or_struct` | …and whether that call hands back an argument whole, nothing read through it (mem_fn_lends_params): a borrow … |
| `g_bck_rk` | :91550 | `bck_row_put` | …and each row's kind code (bck_kind_code). |
| `g_bck_row_at` | :5561 | `bck_analyze`, `bck_walk_seq` | …and its index: whether a statement there runs on every path through the function — a row of the body's own … |
| `g_bck_row_ln` | :5557 | `bck_walk_seq` | The line of the row the walk is at, for a check that only one row's own events may make: bck_diag_self_view's. |
| `g_bck_rows` | :91548 | `bck_row_put` | The rows of the function being walked (bck_explode / bck_rec): copies. |
| `g_bck_rows_ix` | :569 | `__bck_walk_one`, `bck_analyze` | a parked function whose rows its walk reads in place, in g_deferred_bck (__bck_rows); `` = g_bck's own `stmts` |
| `g_bck_rva_any` | :93688 | `__bck_rva_add`, `__bck_rva_set`, `bck_analyze` | Whether a binding of this function's walk was bound to such an answer (`rva_`). |
| `g_bck_rvs_any` | :5629 | `bck_ret_view_check` | Some walk has answered that its function hands back a value viewing its own fields (`.rel` in g_fn_rviews): … |
| `g_bck_sc` | :6240 | `bck_scope_push` |  |
| `g_bck_sc_cap` | :6239 | `bck_scope_push` |  |
| `g_bck_sc_n` | :6238 | `bck_scope_push`, `bck_walk_seq` | The blocks the walk is in, innermost last (bck_scope_push): rows [lo, hi) of each, and whether it is a loop's … |
| `g_bck_self_asn` | :3500 | `gen_assign` | Set while gen_assign records `= j j`, a binding given its own value: no `assign` row (bck_record_binding). |
| `g_bck_sfo_any` | :5574 | `bck_analyze`, `bck_walk_seq` | Some store has put an owner into a field path whose id it knows (`sfo_`, bck_sx_name). |
| `g_bck_stmt_line` | :90851 | `gen_stmt` | The line of the statement being compiled, innermost — kept apart from g_stmt_line, which the diagnostics … |
| `g_bck_sva_root` | :5571 | `bck_borrow_sweep0` | The call row being swept now (bck_borrow_sweep0: a `pendcall`, `pendkeep` or `pendfield` row): its argument's … |
| `g_bck_sva_wid` | :5585 | `bck_borrow_sweep0` |  |
| `g_bck_svr_any` | :5580 | `__bck_sv_carry`, `bck_analyze` | …and one put a value that views its own fields into a container's element (`svr_`, __bck_sv_carry / … |
| `g_bck_sx_elem` | :5688 | `bck_sx_row_sweep` | (…and the sx sweep's root is an element of the binding, `^R` — a value lent out of it, `( vec_at vs 0 )` — … |
| `g_bck_sx_elix` | :5703 | `bck_sx_row_sweep` |  |
| `g_bck_sx_gen` | :3579 | `bck_walk_seq` | g_bck_gen of the last function that stored a value in a binding's value (bck_has_stored_in) |
| `g_bck_sx_part` | :5682 | `bck_borrow_sweep`, `bck_sx_row_sweep` |  |
| `g_bck_sx_wid` | :5681 | `bck_borrow_sweep`, `bck_sx_row_sweep` | While a row named by a source expression (`@sx`) is swept for one storage it is (bck_sx_row_sweep): that … |
| `g_bck_sxl_on` | :5696 | `bck_analyze`, `bck_xlate_row1` | …and whether the function walked has a pending row named by a source expression (`@sx`, set as its rows are … |
| `g_bck_udrop_any` | :85935 | `bck_analyze`, `bck_explode`, `bck_xlate_row1` | …and 1 once a row of the function being walked marks one (bck_xlate_row): only then does a return ask its … |
| `g_bck_unw_dtor` | :6196 | `__bck_dtor_unw_close`, `__bck_dtor_unw_open` | …T while that row is a release that runs a destructor of the program (its callee `drop__T`): every report … |
| `g_bck_unw_exit` | :6190 | `__bck_dtor_unw_state`, `__bck_unw_row`, `__bck_unw_takes` | T while a `unw` row (a call that may panic) asks the inout exit check: its report names the unwind. (The … |
| `g_bck_unw_only` | :6203 | `__bck_dtor_unw_close`, `__bck_dtor_unw_open`, `__bck_unw_row`, `__bck_unw_takes` | …and T while it asks of those paths alone: their report waits for the module's answer to whether the call may … |
| `g_bck_unw_park` | :6207 | `__bck_unw_row` | …and T while it asks of every other path at a call whose callee is named: a field an earlier statement took … |
| `g_bck_unw_take` | :6199 | `__bck_unw_takes` | …T when those paths are the fields the call itself takes (its report's words, bck_diag_inout_exit)… |
| `g_bck_vbk_any` | :5690 | `bck_analyze`, `bck_view_bind` | 1 once a view of a binding's own block alone was bound (`vbk_`). |
| `g_bck_vex_any` | :5701 | `bck_analyze`, `bck_view_bind` | …and once a view of one element of a binding, by a number literal, was (`vex_`, `R:K`; the ids in `vexids`), … |
| `g_bck_view_reads` | :85958 | `bck_record_binding` | What a view binding's right-hand side read (bck_record_binding). |
| `g_bck_vs_any` | :5564 | `__vk_note_self`, `__vk_note_self_panic`, `bck_analyze` | Whether this walk has noted a parameter left viewing its own storage (`vscand`, __vk_note_self). |
| `g_bck_vs_pend` | :5589 | `__gen_closure_expr`, `__vself_place`, `bck_flush_moves` | …and whether a call's `sK` rows wait, unflushed, on the statement's lists (__vself_place): a `?`'s condition, … |
| `g_bck_watch` | :3432 | `bck_analyze`, `bck_loop` | Loops being walked, nesting included; g_bck_dg follows writes only while > 0. |
| `g_bcls_memo` | :5515 | `__main_run` | A binding class per LLVM type (bck_bind_class), and the trusted-file answer for the current source file … |
| `g_be_cap` | :54187 | `__body_end_note`, `__sym_lit_head` |  |
| `g_be_n` | :54188 | `__body_end_note`, `__sym_lit_head` |  |
| `g_be_tab` | :54186 | `__body_end_note`, `__sym_lit_head` | The noted body ends of the interned texts (__body_end_known / _note): an open-addressed table of [text's … |
| `g_blit_after` | :3845 | `__gen_ret`, `gen_ret` | Where a `^ k` of a bound literal (__blit_ok) resumes once the literal it hands back has been read at its … |
| `g_blk_depth` | :4353 | `__blk_enter`, `__blk_leave`, `parse_program` |  |
| `g_blk_fall_value` | :4381 | `__gen_match`, `__gen_ret`, `gen_block_expr`, `gen_cond` | …and a bare `{ … }` block that is its function's fall-off value (gen_ret, from __is_fall_value_stmt): a value … |
| `g_blk_froot` | :5737 | `__blk_froot_set`, `gen_block_expr` |  |
| `g_blk_lets` | :4352 | `__blk_leave`, `__blk_log` | What the bindings declared in value-position blocks hold (h216): words `D:name=sx` (a `let` at block depth … |
| `g_blk_scalar_let` | :3896 | `gen_block_expr`, `gen_let_or_struct` | The `:` binding the next block initialises is a number or a flag (gen_let_or_struct → gen_block_expr, … |
| `g_blk_tail_eff` | :5740 | `gen_backslash_expr`, `gen_block_expr` | …and the first token of its tail statement, through a tail that is itself a block (`^ { … { … ( g x ) } }`: a … |
| `g_blk_tail_lit_col` | :14007 | `gen_block_expr`, `gen_block_ret` |  |
| `g_blk_tail_lit_line` | :14006 | `__gen_match`, `gen_block_expr`, `gen_block_ret`, `gen_block_stmts` +1 | g_blk_tail_lit_line/col — the dangling-literal exemption's escape hatch, closed. A bare literal as a value … |
| `g_blk_val_depth` | :4354 | `__blk_enter`, `__blk_leave`, `parse_program` |  |
| `g_body_ends` | :56046 | `body_ends_reset` | Where each brace block ends: "<text identity> <offset of a '{'>" → the offset just past its matching '}'. … |
| `g_body_pos` | :3643 | `__gen_closure_expr`, `gen_fn_decl_concrete` | where the body being compiled, a function's or a closure literal's, starts in its file |
| `g_borrowck` | :3355 | `__main_run` | 0 when --debug-no-borrowck passed on the CLI |
| `g_bsv_big` | :133698 | `__bsv_prepare` | the large types, name (no `%`) → `1` |
| `g_bsv_ext` | :133697 | `__bsv_prepare` | the module's declared functions |
| `g_bsv_hash` | :133700 | `__bsv_prepare` | the large types' name hashes (as text) → `1` |
| `g_bsv_in` | :133703 | `__ir_write_function` | a rewritten function is being written |
| `g_bsv_leaf` | :133696 | `__bsv_prepare` | type → its leaf count (memo) |
| `g_bsv_nbig` | :133699 | `__bsv_prepare`, `__bsv_types` |  |
| `g_bsv_on` | :133702 | `__bsv_prepare` | the module has a large type: each function is rewritten as it is written (__ir_write_function) |
| `g_call_backs` | :50600 | `__call_backs_note` | Which arguments of the call just emitted are strings made for it that the callee may hand back … |
| `g_call_cp` | :567 | `__main_run`, `walk_release` | `res` / `own`: the call just emitted copied its result `res`, owned by bit `own` (mem_own_lendback); `bind`: … |
| `g_call_hold_set` | :1535 | `__kw_call_facts`, `gen_call_body`, `gen_dyn_construct` | 1 while `__last_call_hold_ms__` holds the last call's holder members (what its result may hold of what its … |
| `g_call_jphi_set` | :3971 | `__kw_call_facts`, `gen_call_body`, `gen_fn_decl_concrete` | Whether the last call published a join argument's bindings (`__last_call_join_phi__`, gen_call), so the next … |
| `g_call_lend_roots` | :5498 | `__kw_call_facts`, `gen_call_body`, `gen_mem_dup` |  |
| `g_call_lend_unk` | :5505 | `__kw_call_facts`, `gen_call_body` | …or, for a callee not compiled yet, whether any argument is such a one (its lent positions are not known). |
| `g_call_lend_unnamed` | :5502 | `__kw_call_facts`, `gen_call_body` | What the call last generated said of itself (gen_call): one of the arguments it may lend is no bare name but … |
| `g_call_lroots` | :5486 | `__kw_call_facts`, `gen_call_body` | …and the same roster for the lend chain (__mem_payload_local_lend1): an argument that is itself a call that … |
| `g_call_may_lend` | :5506 | `__kw_call_facts`, `gen_call_body` |  |
| `g_call_mo` | :1139 | `eng_apply_call`, `eng_apply_call_do` | the call being applied: its consumed arguments that held views of their own parts or were viewed, (argument, … |
| `g_call_mo_at` | :1140 | `eng_apply_call`, `eng_apply_call_do` | …and where its result holds each whole, (argument, path, on every return): eng_call_mo |
| `g_call_nest` | :548 | `__gen_call_nested`, `parse_program` | how many calls deep the expression being compiled is (__gen_call_nested) |
| `g_call_plain` | :5476 | `__kw_call_facts`, `gen_call_body` | Was every argument of the call just generated a number? |
| `g_call_proots` | :5493 | `__kw_call_facts`, `gen_call_body` | …and the roster a return of the call reads for what this function lends back: an argument that is itself a … |
| `g_call_retms_mine` | :3575 | `gen_call`, `gen_call_body` | 1 once the call gen_call is compiling has reached its own `retclom` answer (gen_call drops the channel when … |
| `g_call_retms_set` | :3574 | `__kw_call_facts`, `gen_call`, `gen_call_body` | 1 while `__last_call_ret_ms__` holds the closures the last call hands back |
| `g_call_roots` | :5480 | `__kw_call_facts`, `gen_call_body`, `gen_mem_dup` | The call just generated, when one of its arguments was a field path (`. b items`): its arguments with that … |
| `g_call_sealed` | :3550 | `gen_call` |  |
| `g_calls_total` | :4152 | `gen_call` | …and every call completed so far, never reset: a call completed while a lent binding's own arguments were … |
| `g_canon_memo` | :159899 | `__canon_import_key` | path as written → its key |
| `g_cap_clos` | :3340 | `__cap_via_note` | (the names, interned, of the closures the maps of the compile name) |
| `g_cap_outer` | :5993 | `__pderiv_alias`, `gen_fn_decl_concrete`, `walk_release` | The enclosing binding's slot of each closure body capture slot made in the function compiling now … |
| `g_capty` | :1382 | `__eng_release`, `self_view_order` | While a value is released (eng_dtor_release): a closure's captures `^k` are typed from its body's own … |
| `g_cast_fresh_in` | :3627 | `__gen_cast_body`, `gen_cast` |  |
| `g_cc_seen` | :144014 | `__cc_walk` | The edges of a value of type `ty`: each type the walk reaches is asked once — g_cc_seen, the set of those … |
| `g_cedges` | :6026 | `__main_run`, `walk_release` | The summary edges such a read conditions, per function (g_rpg_me_self): `B:k:c` the elements of parameter k … |
| `g_cfx_any` | :123217 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_br` | :123220 | `__cfx_walk_begin` | the brackets opened since the walk began and still open, their opening characters |
| `g_cfx_end` | :123214 | `__cfx_reset`, `__cfx_use_index` |  |
| `g_cfx_esc` | :123218 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_flds` | :123221 | `__cfx_names`, `__cfx_past_type`, `__cfx_walk_begin` | the names still to come that `.`s read a field or an element by |
| `g_cfx_from` | :123216 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_hp` | :123213 | `__cfx_reset`, `__cfx_use_index` |  |
| `g_cfx_lex` | :123212 | `__cfx_reset`, `__cfx_use_index` | __clo_bind_escapes and __clo_detach_moves ask, for each closure literal, what the rest of the function names … |
| `g_cfx_root` | :123222 | `__cfx_names`, `__cfx_past_type`, `__cfx_walk_begin` | …after the one they read it of |
| `g_cfx_spawn` | :123219 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_walked` | :123215 | `__cfx_reset`, `__cfx_use_index` |  |
| `g_cg_blk_depth` | :3437 | `__gen_match`, `bck_block_enter`, `bck_block_exit`, `gen_block_expr` | …and the same as code generation sees it, whether or not the borrow walk records (bck_block_enter / exit): an … |
| `g_chain_kept` | :913 | `run_defers` | …the bindings kept, released after the chain |
| `g_chain_on` | :911 | `run_defers` | 1 while the `;` chain runs (run_defers): its blocks' bindings outlive the blocks |
| `g_chain_scopes` | :912 | `run_defers` | …the offsets their scopes start at (scope_end's `from`) |
| `g_cj_depth` | :85969 | `__bck_try_exit_after_call`, `__bck_try_exit_check`, `bck_analyze`, `bck_exit_maybe_defers` +2 | While a `?` / `??` join's arms are walked: how deep, and the borrow facts the arm walked now has changed, … |
| `g_cj_entry` | :85974 | `__bck_try_exit_after_call`, `__bck_try_exit_check`, `bck_analyze`, `bck_exit_maybe_defers` +2 | …and the state the innermost such join started from, by address — the join's own `state`, alive while its … |
| `g_cj_log` | :85970 | `__bck_try_exit_after_call`, `__bck_try_exit_check`, `__cj_note`, `__cj_set` +4 |  |
| `g_clo_adopts` | :1526 | `__clo_rets_own` | the closures (an im_ map: function → 1) whose results are given copies of what they only viewed: … |
| `g_clo_all_params` | :1529 | `__gen_closure_expr` | …and those of every closure it is nested in |
| `g_clo_assigned` | :3884 | `__gen_closure_expr` | The `: ~` scalars the closure being built assigns (simple_capture_analysis finds them; __gen_closure_expr … |
| `g_clo_bind_name` | :3937 | `__gen_closure_expr`, `gen_let_or_struct` |  |
| `g_clo_body_ret` | :4377 | `__gen_closure_expr`, `gen_block_expr` | The block about to be compiled is a closure body whose final value is handed back (gen_closure_expr → … |
| `g_clo_brf_asn` | :3774 | `__gen_stmt_level`, `gen_assign` | the number of the slot an assignment gives a value, its right-hand side done (gen_assign, __reg_no) |
| `g_clo_brf_n` | :3773 | `__gen_closure_expr` | The closure body being compiled has captures held by pointer with their binding's drop flag (`<ptr>__brf`: … |
| `g_clo_cap_set` | :3577 | `__kw_call_facts`, `gen_call_body` | …and `__last_call_clo_cap_idents__` (retcap) |
| `g_clo_caps_now` | :6086 | `__gen_closure_expr` | While a closure body is compiled: what it captured (g_clo_caps_now) and the calls it hands one of them — or a … |
| `g_clo_cla_list` | :1540 | `__clo_arg_note` | `node#p`: the closure calls that passed a closure argument (`cpm#node#p`) |
| `g_clo_closed` | :1542 | `__clo_nodes_close` |  |
| `g_clo_cond_off` | :6119 | `__clo_cond_off_note`, `__gen_closure_expr` | 1 once the body has given a new value to a handle local that reaches a capture under such a condition … |
| `g_clo_cond_ser` | :6115 | `__clo_eff_cond_k` | The conditions a closure's change of a capture waits on, numbered: `clocond##<n>` of g_pending_impl … |
| `g_clo_copied_val` | :4127 | `__clo_copied_set` | …and the last value __clo_tmp_settle copied: a copy, no lend of where it was read from (gen_ret's … |
| `g_clo_cur` | :1527 | `__gen_closure_expr` | the closure literal whose body compiles now, whose summary that body records |
| `g_clo_deriv` | :6094 | `__clo_deriv_add`, `__gen_closure_expr` | In the closure body compiling now, its handle locals read out of a capture — an element (`: ( Vec String ) e … |
| `g_clo_deriv_c` | :6100 | `__clo_deriv_cadd`, `__gen_closure_expr` | …and those it reaches only where a call's source expression lends out of what it names — a callee no summary … |
| `g_clo_detach` | :3926 | `__gen_closure_expr`, `gen_call_body` | Set by a call compiling a closure literal as the closure a thread or a fiber runs, or by a `:` binding of one … |
| `g_clo_detach_shared` | :3920 | `__clo_detach_moves`, `__gen_closure_expr` | The detached closure's captures taken by share (__clo_detach_moves); consumed by gen_closure_expr like the … |
| `g_clo_eff_co` | :6112 | `__clo_effect_note_lent`, `__clo_effect_note_lent_c`, `__gen_closure_expr` | The effects (g_closure_effects' `~cap:callee:k` words) the body has through such a read only: `<effect>#c` … |
| `g_clo_eff_set` | :3572 | `__clo_ret_member_note`, `__kw_call_facts`, `gen_call_body` | 1 while `__last_call_clo_effects__` holds the last call's answer |
| `g_clo_fld_roots` | :3907 | `__gen_closure_expr` | The outer bindings the closure being built stores a FIELD of (`= . w f …`, `= . . h w f …`): captured by … |
| `g_clo_gone_asked` | :3775 | `__clo_gone_check`, `__gen_closure_expr` |  |
| `g_clo_hold_n` | :1534 | `__clo_hold_add`, `__clo_hold_param` |  |
| `g_clo_inl_list` | :1541 | `gen_call_body` | `node\|f#p`: a closure binding handed to `f`'s inout parameter `p` |
| `g_clo_lend_set` | :3552 | `__kw_call_facts`, `gen_call_body` | 1 while `__last_call_clo_lend_idents__` holds the last call's answer (else it is empty) |
| `g_clo_lent_val` | :4124 | `__clo_lent_set` | …and the last such value kept lent at its call (`<register> <owned>`), which consumers do not clear: a … |
| `g_clo_lpnode_list` | :1539 | `__clo_node_of` | `lit#p`: the closure literals' closure parameters that have a node |
| `g_clo_makers` | :1525 | `make_closure` | closure literal → the function it is written in (an im_ map) |
| `g_clo_node_n` | :1533 | `__clo_node_mint` |  |
| `g_clo_nodes` | :1532 | `__clo_arg_note`, `__clo_node_mint`, `__clo_node_of`, `__clo_note_ret_effs` +4 | node → its members; `#name` a node's or a literal's arity; `nodes#` every node __clo_node_new made, in order |
| `g_clo_params` | :1528 | `__gen_closure_expr` | …and its parameter names |
| `g_clo_pnode_list` | :1538 | `__clo_node_of` | `f#p`: the named functions' closure parameters that have a node |
| `g_clo_priv` | :1144 | `eng_check_module` | per function: for a closure body, its captures that are such handles wherever it is made (a mask) + 1, 0 not … |
| `g_clo_read` | :3901 | `__gen_closure_expr` |  |
| `g_clo_ret_body` | :3865 | `__gen_closure_expr` | 1 while the body of a closure that is returned right here is compiled: its env owns its captures for every … |
| `g_clo_ret_n` | :3576 | `__clo_ret_member_note` | the call results given a node member of their own so far |
| `g_clo_rhs_at` | :4133 | `gen_let_or_struct` | Where the right-hand side of the `:` binding being compiled starts (its `(`), or -1: a closure-returning call … |
| `g_clo_run_asg` | :3890 | `__gen_closure_expr`, `bck_note_closure_caps` | …and the bindings the closures its body runs give a new value by name (their `__closure_assigns`): running it … |
| `g_clo_scan_assigned` | :3897 | `simple_capture_analysis` |  |
| `g_clo_scan_decl` | :3914 | `__clo_scan_skip_type` | The names the type the scan just skipped declares: a `:` binding's, or a nested closure's parameters … |
| `g_clo_scan_fld_roots` | :3908 | `simple_capture_analysis` |  |
| `g_clo_scan_read` | :3899 | `simple_capture_analysis` | …and the outer bindings it reads (not only stores into):. |
| `g_clo_scan_structs` | :3911 | `__clo_scan_skip_type`, `simple_capture_analysis` | The closure body's own bindings of a plain struct type, as the capture scan meets them: a name after `. <one … |
| `g_clo_tk_body` | :3767 | `__gen_closure_expr` | 1 while the body of a closure whose env may mark a capture taken is compiled: a use of such a capture checks … |
| `g_clo_tmp` | :4114 | `__clo_tmp_set` | The owned closure temporary most recently produced, as `<value> <env>` (docs/MEMORY.md §7.4): published by a … |
| `g_clo_tmp_own` | :4120 | `__clo_tmp_own_set`, `__clo_tmp_set` | …and, for a temporary a callee may have LENT (mem_retclo_take_call: a closure read out of a parameter's … |
| `g_clol_srcs` | :4157 | `__clol_srcs_set` | …and the Vecs each lend of this function was read out of (`name k` pairs): one moved away or handed to a … |
| `g_clolend_cur` | :4144 | `gen_call`, `gen_call_body` |  |
| `g_clolend_n` | :3536 | `mem_note_clo_bind_lend`, `mem_note_clo_lend` | bindings that recorded a `__clolend` (mem_check_ret_clo_lend skips idents while 0) |
| `g_clolk_n` | :4143 | `mem_retclo_take_call` | A closure a callee lent (mem_retclo_take_call) stays lent in its `:` binding only while that binding is used … |
| `g_closure_consumed` | :3316 | `__clo_frees_note`, `__clo_take_capture`, `__gen_closure_expr`, `bck_stash_move` | Names a closure BODY consumed. bck_stash_move drops its records while inside a closure — the body's … |
| `g_closure_defs` | :3341 | `__main_run` | Deferred closure function definitions |
| `g_closure_effects` | :6087 | `__clo_effect_note`, `__clo_effect_note_lent`, `__clo_effect_note_lent_c`, `__gen_closure_expr` |  |
| `g_closure_emit_base` | :3345 | `__main_run`, `emit_closure_globals` | Next func index to emit (watermark) |
| `g_closure_types` | :3342 | `__main_run` | Deferred closure type definitions |
| `g_coa_set` | :690 | `mem_own_lendback` | `__last_call_owns_all__` holds a callee (mem_own_lendback) |
| `g_comp_keys` | :56359 | `__main_run`, `__pkg_version_for`, `alias_rewrite_source` | Any source identifier that spells one of nurlc's own symbol-table keys (whole key, side-key suffix, or … |
| `g_cond_depth` | :3382 | `gen_cond`, `gen_loop`, `parse_program` | Nesting depth of "we are parsing an enclosing construct's CONDITION". The arity check above fires when a `{` … |
| `g_cond_in_else` | :45271 | `gen_cond` | the `?` read next is the else branch of a statement's |
| `g_cond_tail` | :45272 | `gen_cond` | where the else block of the last `?` read opens, -1 when it has none |
| `g_const_pred` | :5355 | `gen_cond`, `gen_mem_cyclic`, `gen_mem_drop_runs_code`, `gen_mem_rc_nested` +3 | Set by a type predicate that is a constant of the instance being generated (`( mem_cyclic [T] )`, `( … |
| `g_core_acks` | :679 | `core_agg`, `core_closure_end`, `core_try_fail` | bumped by the hooks of the constructs only a hook can lower (core_expr_exit) |
| `g_core_agg_ty` | :669 | `__gen_agg_lit_body`, `gen_agg_lit`, `gen_slice_literal` | the type of the literal being compiled, interned |
| `g_core_agg_var` | :670 | `__gen_agg_lit_body`, `gen_agg_lit`, `gen_slice_literal` | …and its variant (an enum's, `T` / `F` of an option or a result), 0 none |
| `g_core_asked` | :587 | `__main_run` |  |
| `g_core_asn_op` | :1472 | `core_assign` | the operand the last core_assign stored (core_cpcopy_mark) |
| `g_core_bin_aty` | :593 | `core_expr_exit`, `gen_binary`, `gen_bitwise_binary` | the type the last binary operator computed at, interned; 0 on floats, -1 none (binop codegen; read under … |
| `g_core_callee` | :662 | `__gen_call_nested`, `__gen_ret`, `core_call_begin`, `gen_call_body` | the callee of the call being compiled, interned (core_call) |
| `g_core_callee_n` | :719 | `core_flush`, `core_note_callee` |  |
| `g_core_callee_seen` | :720 | `core_note_callee`, `walk_release` |  |
| `g_core_cast_sty` | :591 | `__gen_cast_body` | the type the last cast converted from, interned (gen_cast; read under g_core_vals) |
| `g_core_code_n` | :641 | `core_fn_begin`, `core_fn_end`, `core_w` |  |
| `g_core_depth` | :652 | `core_fn_begin`, `core_fn_end`, `core_foreach`, `core_foreach_end` +2 | scopes open (SCOPE, an arm, a loop body) |
| `g_core_ffile` | :666 | `core_fn_begin`, `core_fn_end` | the file it is in, interned |
| `g_core_fflags` | :677 | `core_fn_begin`, `core_fn_end`, `core_note_panic_point`, `core_note_slice_check` +1 | the function being built: bit 0 its body may use raw memory (bck_unsafe_ctx); bit 3 it may start a panic … |
| `g_core_fline` | :657 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_flushed` | :746 | `core_flush` | 1 once core_flush has run |
| `g_core_fn_n` | :721 | `core_flush`, `core_note_fn` |  |
| `g_core_fname` | :655 | `core_fn_begin`, `core_fn_end` | the function's name, interned |
| `g_core_fname_memo` | :86472 | `bck_core_file_name` | path → its name |
| `g_core_fret` | :656 | `core_fn_begin`, `core_fn_end`, `core_fn_ret` | its return type, interned |
| `g_core_ftmpl` | :678 | `core_fn_begin`, `core_fn_end` | …and the generic it is an instance of, interned (`` none) |
| `g_core_guard_b` | :674 | `core_fn_begin`, `core_fn_end` | …where the function being built's own begin in it: a closure built inside a function reads none of its … |
| `g_core_guard_d` | :673 | `core_guard` | a wv handle: the depths of the guards' `if` scopes open, innermost last (core_guard, core_arm_end); -1 until … |
| `g_core_hookp` | :43966 | `core_print_fn` | The program's own `X_share` functions whose bodies only share what their handle holds. |
| `g_core_int_lit` | :682 | `gen_int_lit` | the value of the integer literal gen_int_lit read last |
| `g_core_kw_h` | :712 | `core_kw_note` | the call with named arguments just read: where its operands begin, and its arguments' parameter positions in … |
| `g_core_kw_slots` | :713 | `core_kw_note` |  |
| `g_core_last_agg` | :683 | `core_agg` | the temporary core_agg made last |
| `g_core_let_dup` | :1474 | `core_let`, `gen_let_or_struct` | 1: the `:` binding core_let makes next was given a copy of its value by codegen (a raw view a value block … |
| `g_core_let_op` | :1473 | `core_let` | …and the one the last core_let bound (__cursor_op_takes) |
| `g_core_let_own` | :1476 | `__core_let_rawown`, `core_let` | 1: the `:` binding core_let makes next gets CORE_VF_RAWOWN |
| `g_core_line` | :653 | `core_fn_begin`, `core_fn_end`, `core_line` | the line of the last LINE word |
| `g_core_lit_slot` | :680 | `gen_expr` | the operand-stack slot an integer literal was last left at, -1 none: an expression ending at that slot or … |
| `g_core_lit_val` | :681 | `gen_expr` | …and the literal's value |
| `g_core_lite_c0` | :599 | `core_fn_begin`, `core_fn_end` | …where the function being built's begin |
| `g_core_lite_calls` | :598 | `core_fn_begin` | the callees of the calls made while g_core_live is 2, interned, every builder's end to end |
| `g_core_lite_ok` | :597 | `core_closure_begin`, `core_fn_begin`, `core_fn_end` | the function being built is one whose body is not kept once it crosses the raw boundary (core_fn_begin, … |
| `g_core_live` | :596 | `core_fn_begin`, `core_fn_end`, `core_raw_use` | 1 while a function's IR is being built; 2 while only its calls are (core_raw_use: a body the engine will not … |
| `g_core_match_op` | :671 | `core_match_arm` | the scrutinee of the match arm being compiled, and its pattern (core_match_arm) |
| `g_core_match_var` | :672 | `core_match_arm` |  |
| `g_core_mb_elem` | :667 | `__gen_member_any`, `__gen_member_body`, `core_store_elem`, `gen_field_store` | the path element of the `. obj x` being compiled (core_member_elem), 0 not known yet |
| `g_core_mb_reltmp` | :647 | `__gen_member_any`, `__gen_member_body`, `__mb_opt_tmp_read`, `core_member` | 3: the field read, with no copy, left the temporary it was read out of; 2: …it is lent out of it, and the … |
| `g_core_nl_addr` | :668 | `core_store_elem`, `gen_nested_lvalue_addr` | 1: the object of the field store being compiled was walked by address (gen_nested_lvalue_addr) |
| `g_core_nparam` | :665 | `core_fn_begin`, `core_fn_end`, `core_param` | its parameters: variables 0 … n-1 |
| `g_core_on` | :583 | `__main_run` | 1: the walk builds the core IR (--emit-core) |
| `g_core_opix` | :588 | `__core_o_opv`, `core_print_fn` | the printer: operands printed of the statement being printed (values) |
| `g_core_os_n` | :644 | `__core_w_ops`, `core_agg`, `core_discard`, `core_expr_exit` +9 |  |
| `g_core_out` | :658 | `__core_o`, `core_flush` | the printed IR (bytes), written to stdout when the module is done |
| `g_core_out_cap` | :660 | `__core_o`, `core_flush` |  |
| `g_core_out_n` | :659 | `__core_o`, `core_flush` |  |
| `g_core_pann` | :589 | `__core_o_opv`, `core_print_fn` | the printer: the values of its `c` operands (`@<i>=…`), interned (0: none) |
| `g_core_pend_base` | :715 | `__gen_call_nested`, `gen_agg_lit`, `gen_slice_literal` | …the first of them that is the innermost call's own (__gen_call_nested) |
| `g_core_pend_n` | :714 | `__gen_call_nested`, `core_arg_read`, `gen_agg_lit`, `gen_slice_literal` |  |
| `g_core_pl_n` | :643 | `core_fn_begin`, `core_fn_end`, `core_place` |  |
| `g_core_ptys` | :43969 | `core_print_fn` | Each printed function's parameter types, one a line. |
| `g_core_quiet` | :586 | `__main_run` | 1 when --slot-names turned g_core_on on for its notes: the IR is built, and printed only where a flag asked … |
| `g_core_saved` | :654 | `core_fn_begin`, `core_fn_end` | the levels of enclosing builders set aside (a closure body or an instance is being built inside a function) |
| `g_core_serial` | :663 | `core_fn_begin`, `core_fn_end` | the function being built, numbered (a value block's tail is matched to its function by it) |
| `g_core_serial_next` | :664 | `core_fn_begin` |  |
| `g_core_slotget` | :1481 | `core_call`, `mem_note_vec_get` | 1: the call just generated read a slot nurlc can name (mem_note_vec_get); its temporary gets CORE_VF_SLOT … |
| `g_core_strlit` | :684 | `core_arm_end`, `core_expr_exit` | the expression that exited last is a string literal (core_arm_end) |
| `g_core_tmp_n` | :645 | `__core_tmp_gone`, `core_discard`, `core_fn_begin`, `core_fn_end` +1 |  |
| `g_core_ty_n` | :675 | `core_flush`, `core_note_ty` |  |
| `g_core_ty_seen` | :676 | `core_note_ty` | …and the table that says which are listed already |
| `g_core_unlowered` | :661 | `__core_gap` | constructs the walk compiled without saying what they are (core_expr_exit) |
| `g_core_vals` | :592 | `__main_run` | 1: the IR carries values: constants, operators, scalar results bound (--emit-core=values) |
| `g_core_var_n` | :642 | `core_fn_begin`, `core_fn_end`, `core_var_new` |  |
| `g_core_vb` | :707 | `core_fn_begin`, `core_fn_end`, `core_vblock_begin`, `core_vblock_end` +1 | the temporary of the innermost value block open, -1 none: what is bound inside is that block's |
| `g_core_vb_tail` | :708 | `core_let`, `core_vblock_end` | the operand a value block just ended stands for when it is a binding of its own (core_vblock_end), -1 none |
| `g_core_vb_tail_at` | :710 | `core_vblock_end` | …and the code length then, in function g_core_vb_tail_fs: the operand is that block's value only right there |
| `g_core_vb_tail_fs` | :711 | `core_vblock_end` |  |
| `g_core_vb_tail_t` | :709 | `core_vblock_end` | …that block's temporary |
| `g_core_virt_n` | :716 | `core_flush`, `core_note_virt` |  |
| `g_core_virt_seen` | :717 | `core_note_virt`, `walk_release` |  |
| `g_core_vstr` | :590 | `gen_str_lit` | the last string literal compiled, interned (gen_str_lit; read under g_core_vals) |
| `g_coverage_link_ir` | :4478 | `__main_run` | optional staged module; stdout stays reusable |
| `g_coverage_meta_id` | :4485 | `dbg_flush` |  |
| `g_coverage_notes` | :4477 | `__main_run` | optional staged .gcno path; data keeps final stem |
| `g_coverage_prefix` | :4476 | `__main_run` | --coverage=PREFIX: GCOV notes/data output stem |
| `g_cpu_dispatch` | :6304 | `__main_run` | Which wider ISA the `simd` prefix dispatches to. 1 = x86-64-v3 (AVX2 + BMI2 + FMA), 0 = no dispatch, emit the … |
| `g_crypto_defer` | :6271 | `__main_run` | Crypto-tier functions held back the same way (emit_fn_ir), and the ones among them that ask to be inlined … |
| `g_crypto_defer_n` | :6272 | `__emit_fn_ir`, `__main_run`, `flush_simd_deferred` |  |
| `g_crypto_fns` | :6260 | `__main_run` | Functions whose own IR uses a hardware crypto primitive, by IR name (emit_fn_ir) — what a deferred `simd` … |
| `g_crypto_inl` | :6273 | `__main_run` |  |
| `g_crypto_target` | :6314 | `__main_run` | Which hardware crypto tiers the module is built for: 1 x86-64 (AES-NI + PCLMULQDQ, and the VAES ones), 2 … |
| `g_cs_ix` | :751 | `__core_in` | …and an address's id |
| `g_cs_own` | :3900 | `simple_capture_analysis` | what the body being scanned gave a value of its own, a scope for each open block |
| `g_cs_tab` | :750 | `__core_in` | the IR's strings by id - 1: their interned copies' addresses (__core_in) |
| `g_ct_callees` | :608 | `__ct_is` |  |
| `g_ct_code` | :602 | `__ct_is` | The builder's tables, each a table of numbers (nt_*), 0 until it is written: one per CT_* number (__ct_get / … |
| `g_ct_fns` | :611 | `__ct_is` |  |
| `g_ct_os` | :605 | `__ct_is` |  |
| `g_ct_pend` | :609 | `__ct_is` |  |
| `g_ct_pl` | :604 | `__ct_is` |  |
| `g_ct_ret0` | :7197 | `__gen_closure_expr`, `__gen_ret` |  |
| `g_ct_saved` | :651 | `__ct_save_w` | The tables of the functions a closure body or an instance is being built inside, and their scalar state, … |
| `g_ct_tmps` | :606 | `__ct_is` |  |
| `g_ct_touch` | :7196 | `__ctext_back`, `__ctext_read`, `__gen_closure_expr` | The makers of each name of raw text that the closure's body has read, one after another (`__ctext_reads__`), … |
| `g_ct_tys` | :610 | `__ct_is` |  |
| `g_ct_vars` | :603 | `__ct_is` |  |
| `g_ct_virts` | :607 | `__ct_is` |  |
| `g_cur_lent_local` | :5603 | `__field_rhs`, `__gen_agg_lit_body` | 1 while mem_note_kept hands on a `: ~` cursor over a parameter that its store copied wherever it was the … |
| `g_cur_params` | :6003 | `gen_fn_decl_concrete` |  |
| `g_cur_rc` | :4240 | `gen_fn_decl_concrete` | …and whether a parameter of the function compiling now reaches an Rc (__fn_rc_param, set with g_cur_params): … |
| `g_cur_ret_llty` | :540 | `gen_fn_decl_concrete` | LLVM return type of the function whose body is currently being generated. Diagnostics-only: gen_field_store … |
| `g_dbg_blob_syms` | :4488 | `dbg_init` | sym handle holding queued !N = !DI… lines; |
| `g_dbg_cu_id` | :4491 | `dbg_init` | !DICompileUnit id |
| `g_dbg_current_file_id` | :4520 | `gen_fn_decl_concrete` | !DIFile id of the current subprogram's |
| `g_dbg_current_loc` | :4494 | `__gen_closure_expr`, `__gen_stmt_level`, `dbg_synth_begin`, `dbg_synth_end` +5 | current !DILocation id (0 = no location; |
| `g_dbg_current_subprogram` | :4492 | `__gen_closure_expr`, `dbg_synth_begin`, `dbg_synth_end`, `gen_fn_decl_concrete` | current function's !DISubprogram id |
| `g_dbg_enabled` | :4469 | `__main_run` | 1 when --g passed on the CLI |
| `g_dbg_file_id` | :4490 | `dbg_init` | !DIFile id (allocated once at startup) |
| `g_dbg_file_syms` | :4509 | `dbg_init`, `walk_release` | Phase 8 (critic A8): path → !DIFile id cache so |
| `g_dbg_next_id` | :4486 | `dbg_alloc_id` | metadata-id allocator; starts above any |
| `g_dbg_override_file` | :4514 | `__lazy_emit`, `emit_one_instantiation` | Phase 8: when non-empty, the template's |
| `g_dbg_override_line` | :4503 | `__lazy_emit`, `emit_one_instantiation` | Phase 7: when non-zero, gen_fn_decl_concrete |
| `g_dbg_placeholder_ty` | :4499 | `dbg_init` | shared !DIBasicType id (i64-signed) used as |
| `g_dbg_subroutine_ty` | :4496 | `dbg_init` | shared !DISubroutineType id; allocated by |
| `g_dbg_type_syms` | :4554 | `dbg_init` | Phase 6 type-id cache: LLVM type string |
| `g_dce` | :164152 | `__main_run` | 0 after --no-dce |
| `g_dce_at` | :164298 | `__dce_emit_module`, `dce_free` | i64[n]: 1 when the scan saw function n's address taken |
| `g_dce_defer_jrnl` | :164293 | `__dce_emit_module` | 1 while the reachability scan defers a journal push's thunk edge (__dce_scan, __dce_journal_edges). |
| `g_dce_dotfn` | :164300 | `__dce_emit_module`, `__dce_record_name` | some function's name starts with a `.` |
| `g_dce_end` | :164287 | `__dce_index`, `dce_free` | i64[n]: byte offset just past its closing `}` |
| `g_dce_idb` | :164301 | `__idb_drop`, `__idb_make` | u8[256]: 1 for each byte __dce_ident_byte accepts |
| `g_dce_jat` | :164294 | `__dce_jat_add`, `__dce_journal_edges` | i64[]: where each deferred journal thunk is named (its `@`) |
| `g_dce_jcap` | :164296 | `__dce_jat_add`, `__dce_journal_edges` |  |
| `g_dce_jn` | :164295 | `__dce_jat_add`, `__dce_journal_edges` |  |
| `g_dce_keep` | :164163 | `__main_run` | `--keep=a,b,c` — extra DCE roots. The pass's root set is `main` plus whatever module-scope constants name. … |
| `g_dce_live` | :164288 | `__dce_emit_module`, `dce_free` | i64[n]: 1 once reached |
| `g_dce_map` | :164299 | `__dce_emit_module`, `dce_free` | symtab: function name → its index, as decimal text |
| `g_dce_mod` | :164236 | `__bsv_fn_at`, `__import_src` | The module text, as an integer cast of a BORROWED `s`. Deliberately not a `: ~ s` global: a mutable string … |
| `g_dce_mod_len` | :164237 | `__bsv_fn_at`, `__import_src` | its length: no probe reads past the end |
| `g_dce_n` | :164297 | `__dce_emit_module` | how many `define`s there are |
| `g_dce_qn` | :164290 | `__dce_emit_module`, `__dce_mark` | worklist length |
| `g_dce_queue` | :164289 | `__dce_emit_module`, `dce_free` | i64[n]: worklist of reached-but-unscanned indices |
| `g_dce_start` | :164286 | `__dce_index`, `dce_free` | i64[n]: byte offset of each `define` |
| `g_dce_unw_pass` | :6192 | `dce_unw_resolve` | T while __dce_emit_module only answers resolve_unw_refills. |
| `g_dd_hold` | :1455 | `exit_drops` | the effect applied now leaves what it ends in the batch (exit_drops) |
| `g_dd_n` | :1454 | `__dd_add`, `__dd_flush` | how many loans the batch holds |
| `g_dd_new` | :1453 | `__dd_add` | the loans an effect ended, not yet in its state's set of ended loans (__dd_add) |
| `g_dead_arm` | :5344 | `gen_cond`, `parse_program` | `--unsafe-report`: what the program asks to be trusted (outside the standard library), one `file:line what` … |
| `g_dead_payload` | :115330 | `__gen_agg_lit_body`, `__gen_cast_body` | Set while the payload of a None literal is generated, when that payload is a cast (gen_agg_lit): the one cast … |
| `g_decl_ident` | :3191 | `emit_one_instantiation`, `gen_fn_decl` | The identity of the instance gen_fn_decl is about to read, where that is no word of the source it is read … |
| `g_defer_body_depth` | :3945 | `gen_defer`, `parse_program` | …and how many `;` defer bodies enclose the code being generated: an owner bound there may never be bound at … |
| `g_defer_count` | :3133 | `gen_defer`, `gen_fn_decl_concrete` | number of active defers in the current function |
| `g_deferred_bck` | :4202 | `__compile_pipeline`, `__main_run`, `walk_release` | Functions whose borrow-check walk is parked until the whole module has compiled (see borrowck_fn_end). `n` is … |
| `g_deriv_gen` | :6105 | `__clo_deriv_add`, `__clo_deriv_cadd`, `__pderiv_alias`, `__pderiv_cnote` +2 | A count of what the derivations above and a function's (g_pderiv, its `#pdc:` reads, g_pd_put) have grown by: … |
| `g_dfr_line` | :1346 | `run_defers` | the line of the `;` block being run at a way out (run_defers), 0 outside one: a read in it that outlives its … |
| `g_dfs_n` | :573 | `__bck_walk_deferred` | the parked walks numbered so far (__bck_walk_deferred, Tarjan's algorithm) |
| `g_diag_ctx` | :513 | `__impl_sig_check`, `dyn_subst_parts`, `emit_missing_defaults`, `emit_one_instantiation` +2 | Diagnostic context suffix, appended to every die/warn message while non-empty. Set (and saved/restored — … |
| `g_diag_cur_id` | :530 | `__diag_frame_id`, `emit_one_instantiation` |  |
| `g_diag_frame_n` | :531 | `__diag_frame_id` |  |
| `g_diag_inst_args` | :528 | `emit_one_instantiation` |  |
| `g_diag_notes` | :524 | `emit_one_instantiation` | …and what an instantiation adds after the diagnostic itself: `g_diag_notes` holds the note of the … |
| `g_diag_parent` | :529 | `emit_one_instantiation` |  |
| `g_diag_recover_active` | :491 | `__main_run`, `parse_program` |  |
| `g_did_ret` | :3088 | `__close_dead_block`, `__gen_closure_expr`, `__gen_match`, `__gen_ret` +9 | set to 1 by gen_ret; checked/reset by gen_cond |
| `g_dkeep_bind` | :3507 | `__gen_closure_expr`, `__gen_stmt_level`, `gen_fn_decl_concrete` | 1 while a `:` statement of a defer loop is compiled that a `;` further down its block keeps |
| `g_dkr_any` | :3508 | `gen_fn_decl_concrete`, `mem_dkeep_rebind`, `mem_dkeep_rebind_known` | 1 once this function left a `;dkr` marker (mem_dkeep_rebind) |
| `g_dkr_n` | :3509 | `__dkr_expand`, `__dkr_expand_closure`, `__dkr_expand_fields`, `__dkr_expand_text` | registers the late releases of kept loop bindings (`;dkr` markers) take |
| `g_dloop` | :3505 | `__dloop_close`, `__dloop_open`, `__gen_closure_expr`, `gen_fn_decl_concrete` | 1 inside the outermost loop whose body registers a `;` defer (a "defer loop") |
| `g_dloop_exit` | :3506 | `__dexit_top`, `__dloop_close`, `__dloop_open` | 1 once a way out inside the defer loop branched to its label (__dexit_top) |
| `g_dmrv_fin` | :141569 | `__type_questions_final`, `walk_release` | The answers that are kept past their question (type → 1, 0): from __type_questions_final on, once no fact … |
| `g_dmrv_memo` | :141562 | `__drop_may_read_view` | Does dropping a value of `ty` run a destructor that may read a view — a value somewhere inside it (as … |
| `g_dmrv_ofin` | :141574 | `__type_questions_final`, `walk_release` |  |
| `g_dmrv_own` | :141573 | `__own_drop_may_read_view` | …and the same question of the destructors a program wrote only: one of the library's reads nothing but what … |
| `g_dmrv_ring` | :141570 | `__drop_may_read_view` |  |
| `g_dr_bases` | :35172 | `__eng_release` | where in the value the closures are, and … |
| `g_dr_clos` | :35176 | `__dtor_capture`, `__eng_release` | only the closures of the value are released here (eng_closures_release): its type's destructors are another's … |
| `g_dr_met` | :35177 | `__eng_release` | the closures that are released, or about to be: each once, whatever ways there are to it |
| `g_dr_ran` | :35175 | `__dtor_closures`, `__dtor_release`, `__eng_release` | how many destructors ran |
| `g_dr_runs` | :35173 | `__eng_release` | …of those, the ones whose environment runs a destructor |
| `g_dr_types` | :35174 | `__eng_release` | the values released more than six steps in, by type and by what they hold: each once |
| `g_drain_n` | :5761 | `mem_drain_deferred` | How many function exits have emitted the deferred-drop list (mem_drain_deferred) so far: a slot parked after … |
| `g_drc_gen` | :141710 | `__drop_runs_code` | g_drop_gen when the question being answered was asked |
| `g_drc_kept` | :141707 | `__drop_runs_code`, `walk_release` | The answers kept past their question, 2 * g_drop_gen + the answer: good until a type is declared or a `% … |
| `g_drc_memo` | :141702 | `__drop_runs_code` | May dropping a value of `ty` run code of the program's own — and so panic? A `% Drop` impl anywhere inside … |
| `g_drc_ring` | :141708 | `__drop_runs_code` |  |
| `g_drc_unk` | :141709 | `__drc_walk`, `__drop_runs_code` |  |
| `g_drop_base` | :5970 | `__main_run` | Which parameters each safe function may drop or replace the elements of (bck_callee_drops_elems): witnessed … |
| `g_drop_edges` | :5972 | `__main_run` |  |
| `g_drop_gen` | :3473 | `__type_facts_changed`, `emit_dyn_drop_fn`, `scan_impl_decl` |  |
| `g_drop_glue_on` | :547 | `gen_closure_expr`, `gen_fn_decl_concrete`, `gen_trait_or_impl` | 1 while g_drop_glue_ty names a type: an int the hot paths can test first (a member read, a call argument). |
| `g_drop_glue_ty` | :544 | `gen_closure_expr`, `gen_fn_decl_concrete`, `gen_trait_or_impl` | The LLVM type of the value a `% Drop` impl's `drop` is being compiled for (`%R`), or `` — while set, every … |
| `g_dt_clo` | :1342 | `eng_select` | a type → 2 a value of it may hold a closure, 1 not (et_reaches_clo) |
| `g_dt_fn` | :1331 | `eng_select` | a type → the destructor of the program's own its release runs + 2, 1 none (et_dtor_fn) |
| `g_dt_reach` | :1341 | `eng_select` | a type → 2 its release may run one (in it, in a field, an element, a payload), 1 not |
| `g_dup_nest` | :555 | `__gen_expr_level`, `gen_dyn_construct`, `gen_mem_dup` | the call depth of the last `( mem_dup x )` copy made in this expression, -1: none |
| `g_dyn_box_cg` | :3957 | `gen_dyn_construct` |  |
| `g_dyn_box_reg` | :3956 | `__gen_call_kwargs_body`, `gen_assign`, `gen_call_body`, `gen_dyn_construct` +1 | The register number (`%r<N>`) of the `( dyn Trait v )` box that the right-hand side being bound, or the … |
| `g_dyn_dtout` | :3279 | `dyn_method_decltrait` | dyn_method_decltrait's result rides a global too: its callers sit ABOVE its definition, so an owned return … |
| `g_dyn_flat_out` | :3273 | `__dyn_flat_add`, `__dyn_flat_reset` | Scratch accumulators for dyn_flat_methods (a NURL fn returns one value, so the recursive supertrait walk … |
| `g_dyn_flat_seen` | :3274 | `__dyn_flat_add`, `__dyn_flat_reset` |  |
| `g_dyn_needed` | :3269 | `dyn_note_needed` | …their names, interned, in the order met (a wv; -1: none yet) |
| `g_dyn_set` | :3270 | `dyn_note_needed` | …and as a set (an im; -1: none yet) |
| `g_ec` | :780 | `__core_plain_words`, `__eng_calls_in`, `__eng_unw_own`, `eng_callees` +1 | the function the engine is reading: where its words begin in g_ef_code, and how many |
| `g_ec_f` | :782 | `eng_callees`, `eng_open` | …its number |
| `g_ec_line` | :1359 | `eng_link` | per word of the function being read: the line in effect there (eng_link) |
| `g_ec_link` | :785 | `eng_link` | per word of it: for a word that opens a block, where the block's next part begins (eng_link) |
| `g_ec_n` | :781 | `__eng_calls_in`, `__eng_unw_own`, `eng_callees`, `eng_open` |  |
| `g_ec_next` | :1406 | `eng_link` | per word of the function being read: for a statement's first word, where the next statement begins (eng_link) |
| `g_ec_pb` | :784 | `eng_callees`, `eng_open` |  |
| `g_ec_vb` | :783 | `eng_callees`, `eng_open` | …where its variables begin in g_ef_vars, and its places in g_ef_pl (ev, ep) |
| `g_ee` | :873 | `__ep_init` | path elements, 4 words each: the element (interned), its kind bits (EE_*), a payload's variant (interned) and … |
| `g_ee_ix` | :874 | `__ep_init` | an element (interned) → its number + 1 |
| `g_ee_pay` | :878 | `__ep_init` | (variant's name, payload's number) → its element + 1 (ee_pay) |
| `g_ef` | :747 | `eng_keep_fn` | the functions kept for it, EF_W words each, two to a slot (pk_push, eng_keep_fn); -1 none yet |
| `g_ef_calls` | :760 | `eng_keep_fn` | …the functions called by those whose statements are not kept (end to end) |
| `g_ef_cl` | :761 | `eng_keep_fn` | …per function: where its calls start in g_ef_calls, -1 for one whose statements are kept |
| `g_ef_cn` | :762 | `eng_keep_fn` | …per function: how many there are |
| `g_ef_code` | :749 | `eng_keep_fn`, `eng_release` | …their statements, end to end |
| `g_ef_code_n` | :757 | `__core_plain_words`, `eng_keep_fn`, `eng_release` | (g_ef_code, g_ef_vars and g_ef_pl hold two words in each of theirs - every word of the IR a small index, a … |
| `g_ef_count` | :1405 | `eng_keep_fn` | how many functions are kept (ef_n) |
| `g_ef_ix` | :763 | `eng_keep_fn` | a function's name (interned) → its number + 1 (an im_ map) |
| `g_ef_n` | :748 | `eng_keep_fn` | …its length in words |
| `g_ef_pl` | :753 | `eng_keep_fn`, `eng_release` | …their places, 3 words each |
| `g_ef_pl_n` | :759 | `eng_keep_fn`, `eng_release` |  |
| `g_ef_vars` | :752 | `eng_keep_fn`, `eng_release` | …their variables, CORE_VW words each |
| `g_ef_vars_n` | :758 | `eng_keep_fn`, `eng_release` |  |
| `g_eff_const` | :940 | `stmt_assign` | 1 while a store of a constant is applied: it puts no pointer anywhere (rawf_handover) |
| `g_eff_edit` | :1440 | `eng_apply_call_do` | 1 while the effects of a call that changes its argument as A2's `Edit` does are applied (__eng_ix_edit_callee) |
| `g_eff_first` | :1434 | `__eff_made` | per variable: that effect's number * 2^24 + its first entry in g_eff_seen + 1 |
| `g_eff_here` | :22336 | `__eng_own_part_goes`, `eng_effect` | 1: the next effect is on the binding's own part, not on what it names |
| `g_eff_ix` | :1429 | `eng_effect`, `eng_fn_begin` | the element index of the place the next eng_effect is made on, where it was reached through a lend of one … |
| `g_eff_keep` | :1379 | `__take_payload` | Loans an effect leaves alive (a sequence; 0 none): what a value taken whole out of its place holds of itself, … |
| `g_eff_rc_memo` | :3530 | `__eff_rc_note` | type → 1 when it reaches an Rc (__eff_rc_note) |
| `g_eff_scalar_pl` | :1428 | `stmt_assign` | the place a store of a value that owns nothing is made to (stmt_assign, g_eng_rawwalk): the effect from there … |
| `g_eff_seen` | :1432 | `__eff_made` | the places that effect was made at, past its first (__eff_made): the place, and the variable's next entry + 1 |
| `g_eff_seen_of` | :1433 | `__eff_made` | …the effect g_eff_seen is of |
| `g_eff_serial` | :1430 | `__eng_own_part_goes`, `eng_cop_release`, `eng_effect`, `eng_effect_in_views` | the number of the effect being applied, counted where one begins |
| `g_ek_arg` | :983 | `__eng_opaque_effect`, `__run_closures`, `clo_opaque_run`, `closure_arg_effects` +3 | …the argument (a place), for EC_CALL; 0 none |
| `g_ek_ctx` | :981 | `__eng_opaque_effect`, `__eng_own_part_goes`, `__run_closures`, `clo_opaque_run` +5 | EC_*: where the effects being applied come from |
| `g_ek_fn` | :982 | `eng_apply_call_do`, `eng_fn_begin` | …the callee (interned), for EC_CALL |
| `g_ek_ix` | :881 | `eff_keep` | (type, path) → how much of the path eff_keep keeps |
| `g_ek_line` | :985 | `__eng_own_part_goes`, `eng_cop_release`, `eng_effect_as` | the line what it ends is recorded to end at, if not the effect's (0) |
| `g_ek_opaque` | :970 | `__eng_opaque_effect` | …of a closure whose body nothing here knows (eng_opaque_changes) |
| `g_ek_told` | :969 | `__eng_opaque_effect` | …one this function was handed: its callers know it |
| `g_ek_top` | :984 | `__eng_own_part_goes`, `eng_call_mo`, `eng_cop_release`, `eng_effect` +1 | the place the effect being applied is on, before it is followed through what names it |
| `g_el` | :932 | `eng_fn_read` | the function's loans, 3 words each: place, kind, the key it was made under (a sequence) |
| `g_el_cap` | :1437 | `eng_fn_read` | per loan: 1 if a closure captured it (counted in g_fc_cap_n; as long as the last loan marked) |
| `g_el_count` | :1412 | `eng_fn_begin` | per variable (+ the pseudo ones): how many loans were made on it |
| `g_el_deep` | :1442 | `eng_fn_begin` | a loan whose place was cut short → what the cut left out: the payloads below it (cut_tails) |
| `g_el_depth` | :948 | `el_arm_begin`, `el_close`, `el_round_begin`, `eng_fn_begin` | the arms and loop rounds open around what runs: with none, no write can be undone or carried, and none is … |
| `g_el_end` | :946 | `eng_fn_begin` | where and why each loan ended, 3 words a loan: the line * 4096 + how (0: none recorded; how: EC_* + the … |
| `g_el_first` | :1408 | `eng_fn_begin` | per variable (+ the pseudo ones): its first loan + 1, 0 none |
| `g_el_hand` | :935 | `eng_fn_begin`, `eng_fn_read` | a stand-in → the loan it stands in for (rawf_handover, g_eng_rawwalk) |
| `g_el_handles` | :1413 | `__el_keyed`, `eng_fn_begin` | the places a handle of was ever lent in this function (an im_ map: place → 1) |
| `g_el_idx` | :1426 | `eng_fn_read` | per loan: the element of a Vec or a slice it lies inside, by a constant index read (`( vec_at v 1 )`): … |
| `g_el_ix` | :933 | `eng_fn_begin`, `eng_fn_read` | a key → the loan's number + 1 |
| `g_el_key` | :945 | `eng_fn_read`, `ph_part` | a key being put together |
| `g_el_loops` | :964 | `eng_fn_begin` | per loop being run, 5 words: g_el_undo's length when its round began, the records its `break`s and its … |
| `g_el_ndeep` | :1443 | `el_add_deep`, `eng_fn_begin` | how many loans g_el_deep names (0: none, and nothing to look up) |
| `g_el_newidx` | :1427 | `el_stale`, `el_twin`, `eng_effect`, `eng_loan_ix` +2 | the element index the loan being made gets (eng_loan_ix) |
| `g_el_next` | :1409 | `eng_fn_begin` | per loan: the next loan on the same variable + 1 |
| `g_el_rawf` | :934 | `eng_fn_begin`, `eng_fn_read` | a loan → the raw-pointer field whose read made it (rawf_handover, g_eng_rawwalk), -1 for one two fields' … |
| `g_el_rely` | :1438 | `eng_fn_read` | per loan: 1 if an effect inside another element was found to leave it by its index (A2 typed its borrow … |
| `g_el_shared` | :1441 | `eng_fn_begin` | the loans whose place reaches through a shared handle |
| `g_el_shr` | :1411 | `eng_fn_begin` | per loan: 1 if it is one of g_el_shared |
| `g_el_sib` | :939 | `eng_fn_begin`, `eng_fn_read` | a loan of a Vec's elements an element of that same Vec holds → 1 (store_sibling_view) |
| `g_el_slot` | :966 | `eng_fn_begin` | where in the list being made short each record stands (el_carry_short); never cleared: an entry counts only … |
| `g_el_slot_of` | :1410 | `eng_fn_begin` | per loan: the slot of g_el_first (and of g_ip_*) of the variable it is on, -1 for a closure's marker |
| `g_el_undo` | :947 | `eng_fn_begin` | each write to g_el_end, 4 words: the record's first word, its 3 words before - an arm no path leaves undoes … |
| `g_elemdrop_n` | :74346 | `emit_pending_elem_drops` | (Each emitted once: a slice drop emitted later in the module-end walk asks for more, g_elemdrop_n.) |
| `g_eng_ans` | :3617 | `__main_run` | 1 (`--engine-answers`): the engine runs before the module-end answers are written, and writes `@.__nurl_sink` … |
| `g_eng_dbg` | :872 | `__main_run` | 1: the engine names each function on stderr as it reads it (`--engine-trace`) |
| `g_eng_decide` | :744 | `__main_run` | 1: what the engine finds refuses the program, printed as diagnostics; no IR text is made (`--engine-decides`) |
| `g_eng_dtor_unw` | :1304 | `__eng_dtor_unw_init`, `eng_select` | 1: a destructor of the program may start a panic; -1 not asked yet (__eng_dtor_unw_init) |
| `g_eng_nref` | :745 | `eng_main` | …how many findings it reported |
| `g_eng_on` | :740 | `__main_run`, `core_flush` | 1: the ownership engine reads the module's IR and prints its answers (`--emit-core --engine`) |
| `g_eng_quiet` | :741 | `__main_run` | --emit-core: the engine runs for the summaries it makes (core_print_sum), and prints nothing of its own |
| `g_eng_rawwalk` | :743 | `__main_run` | 1: a raw function's body is the engine's to read too: a pointer is a view of what it was made from … |
| `g_eng_skip` | :1373 | `eng_skip_why`, `eng_skip_why_s` | why the module is not checked (interned), 0: it is |
| `g_eng_syms` | :786 | `eng_ready` | the symbol table the engine asks about types (the module's, at core_flush) |
| `g_env_join_views` | :3853 | `__gen_closure_expr` | The captures of the closure literal being built that its env only views although it is returned right here: … |
| `g_env_moved` | :3917 | `__gen_closure_expr` | …and, for one that a thread or a fiber will run, the captures it takes over from bindings the function no … |
| `g_env_nfields` | :3861 | `gen_env_struct_type` | The number of fields of the env struct type gen_env_struct_type built last. |
| `g_env_owns_handles` | :3815 | `__gen_closure_expr` | Set around a returned closure literal's env generation (1): its String / Vec / owning-struct captures move … |
| `g_env_released` | :3868 | `__gen_closure_expr` | …and, for a closure that releases some captures itself, which (their env field is not dropped again). |
| `g_env_shared` | :3922 | `__gen_closure_expr` | …and the same set while that closure's env is built and described. |
| `g_env_tk_p` | :3858 | `__gen_closure_expr` | The field of the env being built that holds one `i1` per capture, set when the body takes that capture over … |
| `g_ep` | :875 | `__ep_init` | paths, 4 words each: the path it extends, the element added, its length, what is among its elements (EPF_*); … |
| `g_ep_ix` | :887 | `__ep_init` | (path * 65536 + element) → the extended path + 1 |
| `g_ep_tmp` | :888 | `__ep_init` | a path's elements, while one is rebuilt |
| `g_epl_n` | :6074 | `__gen_match`, `emit_enum_payload_bind`, `gen_fn_decl_concrete` | Payload bindings of an enum (`__enum_pl`) in the function being compiled: while 0, nothing asks whether a … |
| `g_err_count` | :490 | `__diag_abort`, `err_pos` |  |
| `g_et` | :787 | `__et_names` | the types the engine has met, ET_W words each (et_of) |
| `g_et_ee` | :910 | `__et_enum_elem` | an enum type → its one container element type + 3 (__et_enum_elem) |
| `g_et_fx` | :790 | `__et_names` | a struct's field by name: (type number, field name) → its index + 1 (et_field) |
| `g_et_ix` | :789 | `__et_names` | a type (interned) → its number + 1 |
| `g_et_low` | :795 | `__et_in_seen`, `__et_low_close`, `__et_low_open` | …the lowest place on it a type met again was at (__et_low_open) |
| `g_et_names` | :796 | `__et_names` | 1 once the names below are interned |
| `g_et_seen` | :793 | `__et_names` | the named types a question about a type is inside of (a type that holds itself) |
| `g_et_seen_base` | :794 | `__et_ask`, `__et_asked` | …where the question being answered began in it |
| `g_et_vo` | :791 | `__et_names` | where each enum variant's words begin in g_et_w, a type's in a row from its ET_VO (__et_variant_at) |
| `g_et_vx` | :792 | `__et_names` | an enum's variant by name: (type number, variant name) → its number + 1 (__et_variant_named) |
| `g_et_w` | :788 | `__et_names` | …their lists: fields (name, type), variants (name, payload count, types), each word an interned string |
| `g_etake_n` | :6066 | `gen_fn_decl_concrete`, `mem_enum_take_note` | Payload bindings of an enum the function being compiled owns (mem_enum_take_note): while 0, nothing asks … |
| `g_etn_Arc` | :816 | `__et_names` |  |
| `g_etn_Box` | :813 | `__et_names` |  |
| `g_etn_Channel` | :818 | `__et_names` |  |
| `g_etn_Deque` | :821 | `__et_names` |  |
| `g_etn_F` | :825 | `__et_names` |  |
| `g_etn_Locked` | :819 | `__et_names` |  |
| `g_etn_Rc` | :815 | `__et_names` |  |
| `g_etn_RwLocked` | :820 | `__et_names` |  |
| `g_etn_Set` | :822 | `__et_names` |  |
| `g_etn_Shared` | :817 | `__et_names` |  |
| `g_etn_Slice` | :814 | `__et_names` |  |
| `g_etn_String` | :811 | `__et_names` |  |
| `g_etn_T` | :824 | `__et_names` |  |
| `g_etn_Vec` | :812 | `__et_names` |  |
| `g_etn_double` | :799 | `__et_names` |  |
| `g_etn_empty` | :802 | `__et_names` |  |
| `g_etn_float` | :800 | `__et_names` |  |
| `g_etn_i1` | :798 | `__et_names` |  |
| `g_etn_i16` | :805 | `__et_names` |  |
| `g_etn_i32` | :806 | `__et_names` |  |
| `g_etn_i64` | :797 | `__et_names` |  |
| `g_etn_i8` | :803 | `__et_names` |  |
| `g_etn_i8p` | :810 | `__et_names` |  |
| `g_etn_star` | :823 | `__et_names` |  |
| `g_etn_u16` | :807 | `__et_names` |  |
| `g_etn_u32` | :808 | `__et_names` |  |
| `g_etn_u64` | :809 | `__et_names` |  |
| `g_etn_u8` | :804 | `__et_names` |  |
| `g_etn_void` | :801 | `__et_names` |  |
| `g_ewl_memo` | :916 | `eng_ready`, `eng_walk_lends` | callee name → eng_walk_lends' answer + 1, for the module (the walk's tables are final) |
| `g_ext` | :168178 | `__ext_compute`, `__jrnl_elide` | i64[n]: 1 when function n may run inside a recover extent |
| `g_ext_all` | :168184 | `__ext_compute`, `__ext_mark_all` | every address-taken function already queued |
| `g_ext_cc` | :168397 | `__ext_compute`, `__ext_scan_fn` | Every collector table's functions (`@__nurl_ccops_<m> = … { trace, drop }`) are extent roots then: marked … |
| `g_ext_env` | :168400 | `__ext_compute`, `__ext_mark_env` | The kinds of env method (`__mp_fn_clo_kind`) already roots: a bit each. |
| `g_ext_glob` | :168186 | `__ext_compute` | symtab: module global → its line offset (`-` once scanned) |
| `g_ext_mlen` | :168187 | `__ext_compute` | module length |
| `g_ext_q` | :168182 | `__ext_compute` | worklist of g_ext functions |
| `g_ext_qn` | :168183 | `__ext_compute`, `__ext_mark` |  |
| `g_ext_sig` | :168185 | `__ext_by_sig`, `__ext_compute` | symtab: normalized signature → address-taken indices |
| `g_f_alias_over` | :1457 | `__av_note_alias`, `eng_fn_begin` | 1: a place's variable was out of that range - every variable counts as aliased |
| `g_f_aliased` | :1446 | `eng_fn_begin` | per variable (+ g_f_nv + 1): 1 if a place of it is in one of them (eng_handover) |
| `g_f_did` | :1013 | `eng_apply_call_do`, `eng_fn_begin`, `stmt_assign` | 1: a path of this function recorded something in ST_DID: the joins meet the sets |
| `g_f_gone_at` | :1447 | `eng_fn_begin`, `st_gone_add` | place -> the line of the statement that first took a part out of it in this function (st_gone_add) |
| `g_f_held_at` | :1451 | `__note_held`, `eng_fn_begin` | (vid, loan) -> the line of the statement that first gave parameter vid a view under that loan to hold: an … |
| `g_f_ix` | :1436 | `eng_fn_begin`, `eng_loan_ix`, `eng_loan_sm_ix` | 1: this function made a loan with an element index |
| `g_f_links` | :1456 | `eng_fn_begin` | (reader, variable) → the offset of the first statement codegen links the reader to the variable at: a `let`, … |
| `g_f_ncap` | :922 | `eng_fn_read` | …how many of them are a closure body's captures |
| `g_f_np` | :1012 | `eng_fn_begin`, `part_lent` | 1: this function has a TG_NP loan |
| `g_f_nv` | :924 | `eng_fn_read` | …how many variables it has |
| `g_f_ran` | :1389 | `__invokes_add`, `eng_fn_begin` | the marker + 1 that stands among the loans that ended where such a one may have run, 0: none has in this … |
| `g_f_reaching` | :882 | `__vars_reaching`, `__vars_reaching_drop` | shared handle type → the variables of the function whose type may reach its payload, a vector + 1 … |
| `g_f_reaching_wvs` | :883 | `__vars_reaching` | …those vectors, released at the next function's start |
| `g_f_readers` | :1452 | `eng_fn_begin` | per slot, as g_ip_holders: which variables a value naming a place of the variable was ever given to in this … |
| `g_f_ret` | :923 | `eng_fn_read` | …its return type |
| `g_f_scope_vars` | :877 | `scope_vars` | …the variables bound directly in each scope of this function (scope_vars) |
| `g_f_scopes` | :876 | `__scope_vars_drop`, `scope_vars` | where the statements of a scope that a `break` or a `continue` left begin → where its variables do in … |
| `g_f_took` | :1448 | `eng_fn_begin`, `eng_inout_taken` | vid -> src + 1: a call made vid the owner of what local src held, on some path of this function … |
| `g_f_unw_h` | :1152 | `eng_check_fn`, `unw_any_holder` | unw_any_holder's answer for the function being walked, -1 not asked yet |
| `g_fall_made` | :10214 | `__gen_closure_expr`, `gen_block_expr` | that copy was made at a closure body's end already |
| `g_fall_text` | :10215 | `__fall_text_site`, `__gen_closure_expr`, `gen_block_expr`, `gen_fn_decl_concrete` | the site of the raw text a body falls off with, from its `ret` to its way out (__fall_text_site) |
| `g_fc_arm_lends` | :1131 | `eng_apply_call_do`, `eng_check_fn` | the loans of a local that an arm of a call's argument lent, the call's result being that lend (a set) |
| `g_fc_callee` | :1214 | `eng_apply_call_do` | the callee of the call being applied (interned) |
| `g_fc_cap_n` | :1123 | `el_cap_add`, `eng_check_fn`, `eng_fn_begin` | how many loans closures captured: g_el_cap's marks |
| `g_fc_dbefore` | :1326 | `eng_check_fn` | an armed `;` block (its number) → the variables that had a value when it was armed + 1 (a set) |
| `g_fc_decl` | :1302 | `eng_select` | per function: 1 a library function of safe code the engine walks (its findings reported) whose callers read … |
| `g_fc_defers` | :1345 | `eng_check_fn` | the `;` blocks armed in this run, in order: each one's offset (a state names them by number) |
| `g_fc_dfe` | :1327 | `eng_check_fn` | …→ the `~ x xs` elements whose round armed it (a set, 0 for none) |
| `g_fc_dirty` | :1400 | `eng_check_module` | per function: 1 it is to be checked (again) |
| `g_fc_dtor` | :1330 | `eng_check_fn` | 1 while the function read is a `% Drop` method (`drop__T`): its receiver is its own |
| `g_fc_dvars` | :1325 | `eng_check_fn` | a `;` block (its offset) → the variables its body names + 1 (a set), for this function |
| `g_fc_errs` | :1057 | (init only) | the module's findings, 3 words each: function, line, message (all interned) |
| `g_fc_exit_held` | :17849 | `st_exit_copy` | pairs [root word, depth]: the trees g_fc_exit_trees holds, one count each |
| `g_fc_exit_trees` | :17848 | `__exit_trees_reset`, `st_exit_copy` | the parameters' values (a sequence) → where in g_fc_exit_held their tree is |
| `g_fc_exits` | :1350 | `eng_check_fn` | …and its exits with no value: the state there |
| `g_fc_explain` | :950 | `eng_check_module` | 1: the reporting run of a function made again because a finding of the first wanted to say how a variable … |
| `g_fc_final` | :1056 | `eng_check_fn`, `stmt_foreach`, `stmt_loop` | 1: the run that reports (the summaries have settled) |
| `g_fc_first` | :1353 | (init only) | the offset of the body's first statement |
| `g_fc_first_stmt` | :1360 | `eng_check_fn` | the offset of the body's first statement |
| `g_fc_in_make` | :1394 | `eng_check_fn` | 1 while eng_make_summary merges a walk's summary into the one kept |
| `g_fc_line` | :1059 | `eng_check_fn`, `eng_stmt` | the line of the statement being run |
| `g_fc_loophead` | :1384 | `eng_check_fn` | …→ what holds at its head once its rounds settled + 1: the run that reports starts there (loop_head_memo) |
| `g_fc_loopmemo` | :1383 | `eng_check_fn` | (a loop, the state it was entered in, the loops walked around it) → the state it left + 1, for this run of … |
| `g_fc_loops` | :1351 | `eng_check_fn` | the loops being run, three words each: how many scopes were open around it (g_fc_scopes), the states at its … |
| `g_fc_loopseen` | :1385 | `eng_check_fn` | a loop met outside every loop's rounds → 1 once it was met in this run of the function (loop_memo_key) |
| `g_fc_moved_own` | :1135 | `eng_apply_call_do`, `eng_check_fn`, `eng_transfer`, `move_out` +1 |  |
| `g_fc_moved_vid` | :1134 | `closure_takes_over`, `eng_apply_call_do`, `eng_check_fn`, `eng_own_views_leave` +6 | the last value moved that holds views of its own parts: the binding, and those loans (a set) |
| `g_fc_mv_want` | :951 | `el_end_line`, `eng_check_module`, `eng_gone_msg`, `eng_moved_at` | 1: a finding of this run wanted g_mv_end, which it did not keep (g_fc_explain 0) |
| `g_fc_order` | :1375 | `eng_select` | the functions the engine walks, in the order they were reached |
| `g_fc_priv` | :1142 | `eng_fn_begin` | per variable of this function: 1 a handle on a payload no other handle reaches (eng_mark_private) |
| `g_fc_priv_src` | :1143 | `eng_fn_begin` | …per variable: the temporary it was handed whole, -1 none |
| `g_fc_pself` | :1167 | `eng_check_fn` | …the `sink` parameters given an LK_PSELF stand-in at entry, (parameter, its stand-in) |
| `g_fc_reading` | :1391 | `eng_check_module` | the function being checked (its number), -1 none: whose reads of summaries are noted |
| `g_fc_ret_changed` | :1128 | `eng_check_fn`, `eng_effect`, `ret_watch_selected`, `stmt_ret` |  |
| `g_fc_ret_fresh` | :1132 | `eng_check_fn`, `stmt_ret` | some return hands back a value of the function's own that holds something |
| `g_fc_ret_held` | :1387 | `stmt_ret` | what the value handed back holds, while the frame's own are released at the way out |
| `g_fc_ret_pself` | :1166 | `eng_check_fn`, `eng_own_views_leave`, `eng_rmoves_ret` | …the return being made: where its value holds a `sink` parameter's value whole (where, parameter) |
| `g_fc_ret_sel` | :1129 | `stmt_ret` | the owners a `ret`'s join or value block moved out, each with its value before (a vector of pairs) |
| `g_fc_ret_watch` | :1127 | `eng_check_fn`, `stmt_ret` | the binding a `ret` handed back, while the `;` blocks run after it |
| `g_fc_ret_ws` | :1130 | `ret_watch_selected` | …the ones of them watched while the `;` blocks run (a set) |
| `g_fc_rets` | :1349 | `eng_check_fn` | the function's returns: the value handed back (an AV), and the state there (a vector) |
| `g_fc_rets_ln` | :1347 | `eng_check_fn` | per return in g_fc_rets: its line |
| `g_fc_scopes` | :1352 | `eng_check_fn` | the scopes being run, outermost first: where each stands in the IR |
| `g_fc_selfread` | :1395 | `eng_check_fn`, `sm_word` | 1: the walk of the function being checked read its own summary |
| `g_fc_tails` | :1141 | `eng_fn_begin` | a place → the shared handles it reaches through + 1 (shared_tails), for this function |
| `g_fc_trusted` | :1300 | `eng_select` | per function of the module: 1 a library function walked for its summary only (its findings are not reported) |
| `g_fc_twice` | :1133 | `eng_check_fn`, `stmt_ret` | some return hands back a literal naming a parameter twice (check.py's twice) |
| `g_fc_unsup` | :1058 | `eng_check_fn`, `eng_lowerable`, `eng_unsup`, `eng_unsup_s` | the function being checked holds something the engine has no rule for: why (interned), 0 none |
| `g_fc_unw` | :1303 | `eng_select` | per function: whether a call of it may unwind the caller's frame (__eng_unw) |
| `g_fc_virt_used` | :1396 | `eng_check_fn`, `eng_virt` | 1: …or asked for a `dyn` method's summary (eng_virt: a cached one notes no read) |
| `g_fc_walked` | :1301 | `eng_select` | per function: 1 the engine walks its body |
| `g_fc_walking` | :1126 | `el_twin`, `eng_check_fn`, `eng_loan_swap`, `stmt_foreach` | the loans of the loops being walked (a set) |
| `g_fc_wb_pairs` | :1124 | `eng_check_fn`, `eng_cursor_handover` | (the loan a place holds of a reader's value, the struct cursor whose field store handed it over: … |
| `g_fc_wbs` | :1125 | `eng_apply_call_do`, `eng_check_fn` | while a call's effects are applied: the cursors it writes back into the slots they were read from (a set) |
| `g_fc_weak` | :1376 | `__eng_opaque_effect`, `__run_closures`, `eng_apply_call_do`, `eng_check_fn` +1 | 1 while an effect that may not have happened is applied (eng_effect keeps what the place holds) |
| `g_fe` | :1401 | `eng_check_module` | per function: its findings (a vector of line, message pairs), -1 none |
| `g_fe_cur` | :1402 | `eng_check_module` | the findings of the function being checked |
| `g_fe_outside` | :1329 | `eng_check_fn`, `run_defers` | the elements a `;` block now running reads outside their rounds (a set) |
| `g_fe_rawonly` | :742 | `eng_check_module` | 1 while a program's own raw function is walked (g_eng_rawwalk): only a use of a view that ended or of a value … |
| `g_fe_reading` | :1075 | `eng_check_fn` | the places taken over by the `~` loops whose last round is walked: no statement of the body reads them |
| `g_fe_walking` | :1328 | `eng_check_fn` | the elements of the `~ x xs` loops a round of is being walked |
| `g_ff_any` | :3479 | `gen_fn_decl_concrete`, `mem_ff_slot` | 1 once this function made a field-owner flag |
| `g_ff_defer` | :3478 | `__field_rhs` | a field store's value is being settled: what mem_ff_orig_drops drops waits for the store |
| `g_ff_gen` | :3477 | `gen_fn_decl_concrete` | function counter keying the field-owner flags (mem_ff_slot) |
| `g_ff_mark` | :3510 | `mem_emit_gated_drop`, `mem_udrop_take_old` | 1 while a drop point may precede (in a loop) a field-owner flag's first store |
| `g_ff_same` | :5826 | `gen_assign` | Where the binding being assigned is given the value it holds: an i1, or `` (__ff_given_back, read by … |
| `g_ffa_from` | :3483 | `__ff_stores_ahead` |  |
| `g_ffa_lex` | :3482 | `__ff_stores_ahead` | …of this lexer, from here to there (__loop_ff_slots) |
| `g_ffa_list` | :3481 | `__ff_stores_ahead` | the field stores ahead, a line each: position, binding, fields |
| `g_ffa_to` | :3484 | `__ff_stores_ahead` |  |
| `g_ffc_n` | :3480 | `__ffc_note`, `gen_fn_decl_concrete` | bindings of this function that one may be made for (__ffc_note) |
| `g_ffi_host_imports` | :3362 | `__main_run` | g_ffi_host_imports is 1 when `--ffi-host-imports` is passed: external `&`-FFI libraries are then satisfied by … |
| `g_ffx_n` | :3511 | `__ffx_expand` | registers the late field-owner drops (`;ffx` markers) take |
| `g_fheldp_n` | :5771 | `__fheldp_add`, `__fsrc_set`, `gen_fn_decl_concrete`, `mem_note_field_part` | How many bindings of the function being compiled may hold a field of a parameter (__fsrc_set). |
| `g_fn_arcseen` | :4322 | `gen_call_body`, `gen_fn_decl_concrete` |  |
| `g_fn_bfpath` | :6165 | `__own_sink_str_params`, `bck_note_borrow` | 1 once this function has a binding that reads a field it may take over (`: b . h buf`, `__bfpath`): what a … |
| `g_fn_cloparams` | :4059 | `__main_run` | Per-callee CLOSURE-ARGUMENT map: the argument indices a call handed a closure at (gen_call), for … |
| `g_fn_compiled` | :4226 | `__main_run`, `walk_release` | Names of functions whose body has been compiled — the "is the inline summary trustworthy for this callee?" … |
| `g_fn_drops` | :5998 | `__main_run` |  |
| `g_fn_empties` | :4428 | `__main_run`, `walk_release` | `g_fn_empties[fname]`: the `inout` handle parameters the function may hand on to a `sink` (`( eat p )`), … |
| `g_fn_empties_n` | :4432 | `__empties_note`, `resolve_replaces` | …and how many entries it has been given: while none, a closure's replayed rows skip the question, with no … |
| `g_fn_eparams` | :4055 | `__main_run`, `walk_release` | `g_fn_eparams[fname]`: the parameters that are views of a container — a Slice, a struct of views, not an `s` … |
| `g_fn_escapes` | :4078 | `__main_run` | Per-function escaping-parameter map. `g_fn_escapes[fname]` is the space-separated list of 0-based indices of … |
| `g_fn_handkeeps` | :4032 | `__main_run` | The kept parameters whose value this function keeps ONLY in a struct the program manages by hand through a … |
| `g_fn_hparams` | :87587 | `gen_fn_decl_concrete` | fn → `k:lty` words: its by-value parameters of a named struct type (__fn_sync_params) |
| `g_fn_ifreallocs` | :5982 | `__main_run`, `walk_release` |  |
| `g_fn_inout` | :3669 | `__main_run` | Per-function inout-parameter map. `g_fn_inout[fname]` is the space-separated list of 0-based indices of … |
| `g_fn_invoke_only` | :4105 | `__main_run` | Per-function *invoke-only* parameter map (closure-env reclamation, docs/MEMORY.md §7.4). … |
| `g_fn_io_names` | :3961 | `__fn_io_add`, `__fn_io_reset` | The names of the `inout` parameters of the function being compiled (and of a closure body in it): gen_call's … |
| `g_fn_ioh_names` | :3964 | `__fn_io_reset`, `__note_ioh_params` | …and those of a handle type, which no summary makes a `sink` (__note_ioh_params). |
| `g_fn_ireallocs` | :5975 | `__main_run` |  |
| `g_fn_keeps` | :3687 | `__main_run` | Per-function KEPT-parameter map (docs/MEMORY.md §7.6): indices of parameters whose value the body stores … |
| `g_fn_kinds` | :3187 | `__compile_pipeline`, `__main_run`, `walk_release` |  |
| `g_fn_kinds_lib` | :3188 | `__compile_pipeline`, `scan_type_names` | the file scan_type_names is in is the library's |
| `g_fn_link_exports` | :3197 | `__main_run` | explicit & declarations and --keep C roots |
| `g_fn_link_program` | :3198 | `llvm_linkage_init` | no-main modules retain their external ABI |
| `g_fn_link_sources` | :3196 | `__main_run` | ordinary/instantiated source function names |
| `g_fn_mutates` | :4282 | `__main_run` | Per-function container-mutation summary (docs/MEMORY.md §2.5). `g_fn_mutates[fname]` lists the 0-based … |
| `g_fn_mutates_witness` | :4283 | `__gen_closure_expr`, `gen_call_body`, `gen_fn_decl_concrete` |  |
| `g_fn_noreturn` | :4448 | `__main_run`, `walk_release` | Noreturn registry. `g_fn_noreturn[fname]` is `1` when a call to fname never returns to its caller. Seeded … |
| `g_fn_ohandkeeps` | :4040 | `__main_run` | …those of them whose type owns what it holds (it needs a drop, and is no raw string): the memory managed by … |
| `g_fn_opens` | :4405 | `__main_run` | `g_fn_opens[fname]`: the shared handle types (`Rc__K`, `Shared__S`) a value of which the function's body has … |
| `g_fn_opens_n` | :4409 | `__opens_put` |  |
| `g_fn_pos_syms` | :3192 | `__main_run` | duplicate-fn check: fname → "file:line" of the first |
| `g_fn_rckeeps` | :3698 | `__main_run`, `__rck_publish` | Per-function SHARE-KEEP map: indices of the parameters a share of which the body puts where it outlives the … |
| `g_fn_rcp` | :3736 | `__main_run` | g_fn_rcp[f]: the Rc types whose payload the value f hands back may be read through (`:` and words, `%Rc__T` … |
| `g_fn_reallocs` | :4398 | `__main_run` | `g_fn_reallocs[fname]`: the parameters whose BUFFER the function may move or release (a reallocation, a free) … |
| `g_fn_reallocs_witness` | :4399 | `__gen_closure_expr`, `gen_fn_decl_concrete` |  |
| `g_fn_replaces` | :4419 | `__main_run` | `g_fn_replaces[fname]`: the `inout` parameters an owned field of which (or the whole value) the function may … |
| `g_fn_replaces_witness` | :4420 | `__gen_closure_expr`, `__replaces_note_io`, `gen_fn_decl_concrete` |  |
| `g_fn_ret_alias` | :4273 | `__main_run` | Per-function returned-HANDLE map — the ownership dual of g_fn_ret_param, and deliberately a separate map … |
| `g_fn_ret_count` | :4453 | `__gen_ret`, `gen_fn_decl_concrete` | Count of `^` statements seen while compiling the current function body (closure bodies included — that … |
| `g_fn_ret_param` | :4259 | `__main_run` | Per-function returned-parameter map. `g_fn_ret_param[fname]` is the space-separated list of 0-based indices … |
| `g_fn_ret_view` | :4091 | `__main_run` | Per-function RETURNS-A-VIEW map. `g_fn_ret_view[fname]` is set when the body builds an aggregate one of whose … |
| `g_fn_rviews` | :3728 | `__main_run` | Per-function RESULT answer (A2's `rholds`): `:` then the parameter indices whose own storage the value it … |
| `g_fn_safe` | :6002 | `__main_run` |  |
| `g_fn_semi` | :3504 | `gen_fn_decl_concrete` | the function being compiled has a `;` byte in its body: its loops are scanned for a defer |
| `g_fn_sink` | :3677 | `__main_run` | Per-function sink-parameter map: space-separated parameter indices from explicit signatures and consuming … |
| `g_fn_stores` | :4025 | `__main_run` | The kept parameters whose value ends up somewhere the compiler drops — a literal, a local struct, a container … |
| `g_fn_strp` | :560 | `__note_ioh_params`, `__own_sink_str_params`, `walk_release` | fn → its raw string params no summary may make a `sink` (__own_sink_str_params) |
| `g_fn_tdrops` | :6001 | `__thr_unsync_drop`, `__unsync_close` | …as the thread rules read them: the drops made with no synchronisation (__drops_close, built when one first … |
| `g_fn_twins` | :3186 | `__note_fn_kind`, `walk_release` | The names a plain function and a generic one share (`@ both i n`, `@ both [A] A x`): `f` where the plain … |
| `g_fn_unverified` | :4063 | `__main_run` | Retention through an unverified foreign or indirect call. Lifetime-only facts; kept separate from diagnostic … |
| `g_fn_unw` | :6161 | `__gen_closure_expr`, `__own_sink_str_params`, `gen_closure_expr` | 1 while the function being compiled has an `inout` parameter that can hold a view: its calls are recorded as … |
| `g_fn_vcopies` | :4049 | `__main_run` | The parameters whose elements' views a function copies into another container it was handed, or into its … |
| `g_fn_vholds` | :3754 | `__main_run` | Per-function HOLDER map of the values it keeps: `:` then `h>k` pairs, parameter h may be left holding (a view … |
| `g_fn_vkeeps` | :3713 | `__main_run` | Per-function BUFFER-VIEW map: indices of the parameters whose own storage — a String's buffer, a Vec's … |
| `g_fn_vkpend` | :3714 | `__main_run` |  |
| `g_fold_adirty` | :167721 | `__fold_commit_all`, `__fold_flag_line`, `__fold_know` | any flag may hold one (__fold_commit_all) |
| `g_fold_cap` | :167673 | `__fold_touch` |  |
| `g_fold_dep` | :167699 | `__fold_operand`, `__fold_scan_line` | the line being evaluated read an unknown register |
| `g_fold_dscap` | :167705 | `__fold_rec_dstore` |  |
| `g_fold_dstores` | :167703 | `__fold_rec_dstore` | i[3 * n]: flag (-1 while the store may be dead), value range of each store of an unknown value |
| `g_fold_end` | :167712 | `__fold_flag`, `__fold_reg` |  |
| `g_fold_eolcap` | :167724 | `__fold_rec_eol` |  |
| `g_fold_eols` | :167722 | `__fold_rec_eol` | i[n]: the line ends pass 1 found, for pass 2 |
| `g_fold_fcap` | :167682 | `__fold_add_flag` |  |
| `g_fold_flags` | :167661 | `__dce_emit_module`, `dce_free` | Whether a callee takes a parameter over (sink / store / keep), whether a call result is owned (retown), … |
| `g_fold_flist` | :167680 | `__fold_add_flag` |  |
| `g_fold_fn_end` | :167713 | `__fold_know` |  |
| `g_fold_fsave` | :167709 | `__fold_settle_flags` | i[2 * nf]: each flag's state and settled-from bits after the first round |
| `g_fold_fscap` | :167710 | `__fold_settle_flags` |  |
| `g_fold_grown` | :167711 | `__fold_rec2` | __fold_rec2's new capacity |
| `g_fold_jcap` | :167688 | `__fold_add_jflag` |  |
| `g_fold_jdirty` | :167720 | `__fold_add_jflag`, `__fold_commit_jflags`, `__fold_flag_line`, `__fold_know` | a registered flag may hold a pending store |
| `g_fold_jlist` | :167686 | `__fold_add_jflag` | The flags a journal registration reads (nurl_journal_push_drop2), this round: a call made while one is … |
| `g_fold_k` | :167714 | `__fold_operand` |  |
| `g_fold_ldcap` | :167708 | `__fold_rec_load` |  |
| `g_fold_loads` | :167706 | `__fold_rec_load` | i[2 * n]: register, flag of each load of a flag |
| `g_fold_map` | :167672 | `__fold_touch` | Six words per register: 0 kind (0 none, 1 i1 constant, 2 text alias), 1-2 the constant or the alias's byte … |
| `g_fold_nds` | :167704 | `__fold_know`, `__fold_rec_dstore`, `__fold_reset` |  |
| `g_fold_neol` | :167723 | `__fold_know`, `__fold_rec_eol` |  |
| `g_fold_nf` | :167681 | `__fold_add_flag`, `__fold_know`, `__fold_reset` |  |
| `g_fold_nj` | :167687 | `__fold_add_jflag`, `__fold_know`, `__fold_reset` |  |
| `g_fold_nld` | :167707 | `__fold_know`, `__fold_rec_load`, `__fold_reset` |  |
| `g_fold_noq` | :167717 | `__fold_know` | the function being folded has no `"` (__fold_next_pct) |
| `g_fold_nrl` | :167701 | `__fold_know`, `__fold_rec_line`, `__fold_reset` |  |
| `g_fold_nt` | :167675 | `__fold_reset`, `__fold_touch` |  |
| `g_fold_pc` | :167719 | `__fold_know`, `__fold_next_pct` |  |
| `g_fold_pc0` | :167718 | `__fold_next_pct` | no `%` in [g_fold_pc0, g_fold_pc) of that function |
| `g_fold_rec` | :167698 | `__fold_know` | recording: the first round |
| `g_fold_rlcap` | :167702 | `__fold_rec_line` |  |
| `g_fold_rlines` | :167700 | `__fold_rec_line` | i[2 * n]: [ls, le) of each line to re-evaluate |
| `g_fold_tcap` | :167679 | `__fold_touch` |  |
| `g_fold_touched` | :167674 | `__fold_touch` |  |
| `g_fold_wa` | :167725 | `__fold_flush`, `__fold_write` | [g_fold_wa, g_fold_wb): written, not yet printed (__fold_write) |
| `g_fold_wb` | :167726 | `__fold_flush`, `__fold_write` |  |
| `g_fold_x` | :167715 | `__fold_jrnl_regs`, `__fold_jt_at`, `__fold_last_arg`, `__fold_operand` +1 |  |
| `g_fold_y` | :167716 | `__fold_last_arg`, `__fold_operand`, `__fold_store_flag` |  |
| `g_fp` | :920 | `eng_fn_read` | …the parameters (captures first): the variable |
| `g_fp_mode` | :921 | `eng_fn_read` | …and how it is passed (PM_*) |
| `g_fr_arity` | :45278 | `__fr_args`, `__fr_read` | 1: a call on the line has not its callee's number of arguments |
| `g_fr_from` | :45279 | `__fr_decl`, `__fr_say`, `__fr_stmt` | where the text the message names starts on its line, 0-based |
| `g_fr_fuel` | :45280 | `__binding_unnamed`, `__die_foreign`, `__fr_bare_call`, `__fr_prim` +9 | how many more operands may be read: a line is no program (FR_FUEL) |
| `g_fr_oplen` | :45276 | `__fr_op` | the length of the operator __fr_op found, … |
| `g_fr_prec` | :45277 | `__fr_op` | …and how tightly it binds |
| `g_fr_syms` | :45274 | `parse_program` | the program's symbols, for the type or arity of a name on the line |
| `g_fr_what` | :45275 | `__fr_args`, `__fr_bare_call`, `__fr_bound`, `__fr_closure` +13 | what the text read so far has of another language (FR_*) |
| `g_frozen_impls` | :4291 | `scan_impl_decl` | Whether the program declares any `% Frozen` impl (gen_call asks only then). |
| `g_frz_memo` | :4293 | `__ty_lend_frozen`, `walk_release` | __ty_lend_frozen's answers, per lowered type (`0` / `1` / `2`). |
| `g_frzp_any` | :4289 | `__arcp_note` | Whether any callee takes a `% Frozen` handle (`frzp##`): what it lends is frozen as an Arc's payload is, and … |
| `g_fs_late_n` | :114891 | `__fs_late_add`, `__fs_late_emit` | A field's old value whose drop runs code of the program's own leaves the field before that code runs, as a … |
| `g_func_count` | :3344 | `__gen_call_kwargs_body`, `__gen_closure_expr`, `__main_run`, `store_closure_func` | Count of closure functions stored |
| `g_fv_pidx` | :919 | `eng_fn_read` | …its number among the parameters, -1 if it is none |
| `g_fv_ty` | :918 | `eng_fn_read` | the function being read: each variable's type |
| `g_fview_n` | :75802 | `__fview_note` | The viewers noted in this module so far (__fview_note). |
| `g_fx` | :1060 | `eng_check_fn` | per variable of the function: FX_* bits |
| `g_fx_agg` | :1066 | `eng_check_fn` | …a literal temporary: the bindings it shows and has not taken (a set of element * 2^32 + variable) |
| `g_fx_blkp` | :1068 | `eng_check_fn` | …a value block's temporary: the parts of the block's own locals it was given a copy of (a set of places), for … |
| `g_fx_copyof` | :1065 | `eng_check_fn` | …a copy of a struct of views (or an option of one): the variable it was copied of, + 1 (caller_views) |
| `g_fx_fetaken` | :1074 | `eng_check_fn` | per `~` loop element: the place its loop took over + 1, 0 none (check.py's fe_taken) |
| `g_fx_lent` | :1069 | `eng_check_fn` | …a call's temporary: the arguments the call may hand back whole (a sequence of operands) |
| `g_fx_litp` | :1067 | `eng_check_fn` | …a literal temporary: the parameters it names whole (a set) |
| `g_fx_nocopy` | :1061 | `eng_check_fn` | …a literal temporary: the field (1-based) it holds a borrowed value in that cannot be copied, 0 none; … |
| `g_fx_tail` | :1071 | `eng_check_fn` | …a value block's temporary: the variable its tail names + 1; a binding of a join: -1 |
| `g_fx_tmp_pays` | :25310 | `eng_check_fn`, `stmt_let` | Has the function being read a payload FX_TMP_PAY? |
| `g_fx_vpath` | :1073 | `eng_check_fn` | …and the path of that field |
| `g_fx_vsrc` | :1072 | `eng_check_fn` | …a binding read out of a field of another: that binding + 1 |
| `g_gc_open` | :6217 | `__gc_open_push` | a wv handle (0 is one): -1 until the first call needs it |
| `g_gc_seq` | :6218 | `__gc_open_push` |  |
| `g_generic_struct_syms` | :3135 | `__main_run` | generic struct templates (Group E-structs). |
| `g_generic_syms` | :3134 | `__main_run` | sym handle for stored generic function templates (Group E) |
| `g_hand_base` | :3392 | `__gen_closure_expr`, `gen_fn_decl_concrete` |  |
| `g_hand_n` | :3391 | `__gen_agg_lit_body`, `__gen_closure_expr`, `__gen_slice_literal_body`, `__hand_end` +2 | What an unfinished expression holds already: the arguments of a call and the fields of a literal made before … |
| `g_hand_tab` | :3393 | `__hand_push` |  |
| `g_hd_vis` | :52228 | `__hown_dyn_walk` | (The functions the last walk met, for __hown_dyn's memo.) |
| `g_hfb_memo` | :93691 | `resolve_deferred_borrowck`, `walk_release` | __held_fallback's answers while the parked walks run (every summary is final then); 0 otherwise. |
| `g_hmemo_depth` | :141215 | `__hmemo_close`, `__hmemo_open` |  |
| `g_hmemo_log` | :141214 | `__hmemo_open` | those answers' keys, interned (a wv; -1: not made yet) |
| `g_ho_bits` | :10224 | `eng_held_answer` |  |
| `g_ho_n` | :10222 | `__ho_ask` | How many answers codegen asked for on a binding that a store may hand the old value to (`@.__nurl_ho.<n>`: … |
| `g_ho_pend` | :10223 | `__ho_ask`, `core_held_flush` |  |
| `g_hrp_n` | :1536 | `__hroute_park` | parked holder routes (`hrp#n`), asked once every function's summary is final |
| `g_ht_memo` | :1332 | `eng_fn_read` | the function's: a set of held entries → what held_tidy makes of it, + 1 |
| `g_hud_below` | :141715 | `__holds_user_drop`, `walk_release` | the exact answers of the types a question passed: 2 * (g_drop_gen + g_reg_gen) + the answer |
| `g_hud_gen` | :141714 | `__holds_user_drop` | g_drop_gen + g_reg_gen when the question being answered was asked |
| `g_hud_memo` | :141712 | `__holds_user_drop` | …and __holds_user_drop's, the same way. |
| `g_hud_pmemo` | :3472 | `__holds_user_drop` | __holds_user_drop's answers across questions, `<generation>:<0\|1>` per type: a `% Drop` impl registered … |
| `g_hud_ring` | :141713 | `__holds_user_drop`, `__hud_walk` | 1 once the question being answered met a type in progress, or one with no layout yet: a no from then on is … |
| `g_hv_memo` | :104836 | `__hv_ty`, `walk_release` | Does a value of LLVM type `lty` hold views in its own storage that are no view of it itself - a `Vec` of … |
| `g_hw_memo` | :914 | `eng_fn_read` | held set → its widened form + 1, for the function being read (held_widen) |
| `g_ic_cap` | :129209 | `__ic_begin`, `__ic_free` |  |
| `g_ic_hi` | :129212 | `__ic_begin`, `__ic_free` | i[4]: one past its last |
| `g_ic_idx` | :129210 | `__ic_begin`, `__ic_free`, `walk_release` | symbol table: a callee name → its records' numbers |
| `g_ic_lo` | :129211 | `__ic_begin`, `__ic_free` | i[4]: the first record of list `s` `k` `e` `r` |
| `g_ic_n` | :129208 | `__ic_begin`, `__ic_free` |  |
| `g_ic_next` | :129213 | `__ic_word` | __ic_word: where the word after it starts |
| `g_ic_off` | :129207 | `__ic_begin`, `__ic_free` | i[g_ic_n]: where record k starts in its list, << 8, \| its marks: bit r set while rule r has it to read |
| `g_ic_rec` | :129206 | `__ic_begin`, `__ic_free` | i[3 * g_ic_n]: cn fn aidx, interned words |
| `g_ifr_edges` | :5981 | `__main_run`, `walk_release` | …those of the edges whose handle may be a field path of the parameter — not an element read out of a … |
| `g_imp_edges` | :5434 | `__imp_note` |  |
| `g_imp_files` | :5432 | `__imp_note` | which file imports which (__imp_note) |
| `g_imp_n` | :5433 | `__imp_key_id` |  |
| `g_impl_name_syms` | :3140 | `__main_run` | Group F: method##llvm_type → mangle_suffix string |
| `g_impl_pos_syms` | :3241 | `__main_run` | coherence: method##llvm_type → "file:line:column" of the |
| `g_impl_ret_syms` | :3139 | `__main_run`, `walk_release` | Group F: method##llvm_type → ret_type string |
| `g_impl_trait_syms` | :3141 | `__main_run` | coherence: method##llvm_type → owning trait name |
| `g_impl_unsafe` | :5402 | `scan_fn_sigs`, `scan_impl_decl` | 1 while scan_impl_decl reads an impl written `unsafe % Trait Type { }`. |
| `g_impls_final` | :144331 | `__compile_pipeline` | 1 once every impl of the program is registered (after the signature scan, verify_super_obligations): a `% … |
| `g_import_aliases` | :122572 | `__import_alias_check` | Generates a function pointer value that captures local variables NOTE: Expects backslash to already be … |
| `g_import_roots` | :4484 | `__import_root_add` | The directories an import may resolve into (--import-root=DIR, repeatable, else NURL_IMPORT_ROOTS=DIR:DIR…), … |
| `g_in_bases` | :54178 | `__sym_fold`, `__sym_lit_head` | the chunks' addresses in the order they were made: a slot names its chunk by its place here |
| `g_in_cap` | :54177 | `__in_grow`, `__sym_lit_head` |  |
| `g_in_chunk` | :54196 | `__sym_fold`, `__sym_lit_head` | the arena chunk being filled; its word 0 links the one before, word 1 is its end |
| `g_in_empty` | :54199 | `__in_grow`, `__sym_lit_head` | the entry of the empty string, once one is asked for |
| `g_in_end` | :54198 | `__sym_fold`, `__sym_lit_head` |  |
| `g_in_n` | :54181 | `__in_grow`, `__sym_lit_head` |  |
| `g_in_nb` | :54179 | `__sym_fold`, `__sym_lit_head` |  |
| `g_in_nbcap` | :54180 | `__sym_fold`, `__sym_lit_head` |  |
| `g_in_pos` | :54197 | `__sym_fold`, `__sym_lit_head` |  |
| `g_in_tab` | :54176 | `__in_grow`, `__sym_lit_head` | four bytes a slot: the string's place, its chunk and where in it (__in_slot; 0 = empty) |
| `g_in_unsafe` | :5405 | `gen_fn_decl_concrete` | 1 while the body of an `unsafe` function (or of a closure inside one) is being compiled. |
| `g_init_globals` | :3115 | `gen_const_decl` | Globals set once at program start (`: ( Locked T ) g ( make )`), as `<name> <function> <type>;` triples: the … |
| `g_init_terminated` | :6362 | `gen_let_or_struct` | g_init_terminated — 1 while a `:` binding's own INITIALISER terminated the block and the statement's … |
| `g_inl_wrap` | :6277 | `__main_run` | Inline-wanting functions that use no crypto primitive themselves, by emission order (emit_fn_ir): the … |
| `g_inl_wrap_n` | :6278 | `__emit_fn_ir`, `__main_run`, `flush_simd_deferred` |  |
| `g_inst_done` | :156189 | `flush_deferred_instantiations` | flush_deferred_instantiations: emit all queued generic instantiations. Re-reads count each iteration so … |
| `g_inst_fields` | :527 | `compute_generic_inout_sink`, `compute_generic_ret_ty`, `ensure_struct_instantiated`, `parse_toplevel_decl` | The fields of a generic struct's instance are being read: the template's lines, with the type arguments in … |
| `g_inst_tmpl` | :5474 | `emit_one_instantiation` | The template a generic instance is being compiled from (its unsafe-ness). |
| `g_io_copy_dst` | :3993 | `gen_let_or_struct` |  |
| `g_io_copy_src` | :3992 | `gen_let_or_struct` | A plain copy's source and destination while the right-hand side of `: dst src` compiles (gen_let_or_struct): … |
| `g_io_curlit` | :3983 | `__gen_closure_expr` | Invoke-only precision (docs/MEMORY.md §7.4): the closure literal whose body is compiling, and the candidate … |
| `g_io_curlit_caps` | :3984 | `__gen_closure_expr` |  |
| `g_io_defn` | :4002 | `gen_fn_decl_concrete`, `gen_let_or_struct` | How many plain copies of closure roots deferred in the function being compiled (reset with the per-function … |
| `g_io_fns` | :3996 | `gen_fn_decl_concrete` | Functions that parked invoke-only destination edges, walked by the module-end pass (__io_resolve). |
| `g_io_litcaps` | :3988 | `__gen_closure_expr` | The candidate captures of the literal being created, gathered at its capture loop (before the body scope is … |
| `g_io_took` | :30135 | `__eng_io_ask` | The bindings the call being judged made the owners of what they were a name of: codegen asks at the call … |
| `g_iogate_n` | :76064 | `__own_dropped_params` | `inout` parameters of this module that a drop flag tells of (`__iogate`). |
| `g_ioplace_n` | :5901 | `__ioplace_note` | `inout` parameters whose place in the caller is emptied where the function hands its value on … |
| `g_ioq_n` | :5851 | `__cursor_ask`, `__cursor_op_takes` | …on a name handed `inout` (`@.__nurl_iot.<n>`: __cursor_inout_takes) |
| `g_ip_asked` | :1423 | `loans_held_on`, `loans_in_play` |  |
| `g_ip_bits` | :18656 | `__ip_next` | of the pair __ip_next found: the variables whose value holds anything now, a bit each |
| `g_ip_ents` | :1417 | `__ip_begin` | the loans the statements being run made or took out of the state, three words each: the loan, the slot's … |
| `g_ip_first` | :1416 | `__ip_begin` | per slot: its newest entry in g_ip_ents + 1, 0 none |
| `g_ip_holders` | :1414 | `__ip_begin` | per slot (a variable's as g_el_first, then the shared payloads'): which variables a value with a loan on it … |
| `g_ip_holders_wvs` | :1415 | `__ip_begin` | …those vectors, and g_f_readers', released at the next function's start |
| `g_ip_kept` | :1420 | `__ip_begin` | the loans of the values that statements being run keep aside while others run inside them (ip_keep) |
| `g_ip_kmark` | :1421 | `__ip_begin`, `eng_run` | how many of those there were where the statement being run began |
| `g_ip_leaf` | :18657 | `__ip_next` | …and the leaf of the state that has those values |
| `g_ip_mark` | :1419 | `__ip_begin`, `eng_run` | how long g_ip_ents was where the statement being run began |
| `g_ip_n` | :1418 | `__ip_begin`, `__ip_push`, `ip_done` | how long g_ip_ents is |
| `g_ip_out` | :1424 | `__ip_begin` | the loans in play that loans_in_play found |
| `g_ip_seen` | :1422 | `__ip_begin` | per loan: the last question (g_ip_asked) it was an answer to |
| `g_ip_vars` | :1425 | `__ip_begin` | the variables ip_live_holders found |
| `g_ir_local` | :164190 | `__wp_write_function`, `split_emit_module` | …the function that is being written is `internal` |
| `g_irealloc_any` | :5997 | `resolve_irealloc_summaries` |  |
| `g_irealloc_edges` | :5974 | `__main_run` | g_fn_ireallocs and its call edges (resolve_irealloc_summaries). |
| `g_irealloc_fns` | :5996 | `__irealloc_fn_add` | …and the functions that have such an edge, and whether any function has such a summary (the walks ask … |
| `g_iter_byname` | :71754 | `__iter_byname_note`, `walk_release` | Where the by-name rule refused a change of a container a `~` loop iterates (`<file>:<line>` → `1`), or parked … |
| `g_iter_cur_pend` | :71759 | `__iter_emit_or_hold`, `resolve_pending_iter_mut`, `walk_release` | The walk's messages held back so: under `*recs` one a line, in order — `<file>:<line>` of the change, the … |
| `g_iter_refused` | :71746 | `__iter_refused_note`, `walk_release` | Where a closure that changes a container a `~` loop iterates was refused, run inside that loop … |
| `g_iter_resolved` | :71762 | `resolve_pending_iter_mut` | 1 once resolve_pending_iter_mut has run: the by-name answers are known, and a walk parked until the summaries … |
| `g_jlent_any` | :5828 | `__jlent_attach` | …or that its join lends its value on some path (__jlent_attach). |
| `g_jlit_at` | :121123 | `__num_join_note` |  |
| `g_jlit_reg` | :121122 | `__num_join_note` | its register; the numbers are in g_pending_impl, `jlit##` |
| `g_jmv_n` | :5852 | `__jpb_ask` | how many answers on a join's binding codegen asked of the engine (`@.__nurl_jmv.<n>`: __jpb_ask) |
| `g_jn_head` | :915 | `fe_round`, `stmt_loop` | 1: the join being made is a loop head's with a round (av_join, held_new) |
| `g_join_aat` | :5805 | `__join_arm_enter` | …where that join starts, when only its text says whether its value is taken (it heads a statement: … |
| `g_join_adepth` | :5800 | `__gen_match`, `__join_arm_enter`, `gen_block_expr`, `gen_cond` | The arm of a join the next `?` / `??` — or the block it ends — is the value of: `g_join_adepth` the depth … |
| `g_join_ascope` | :5801 | `__join_arm_enter` |  |
| `g_join_auser` | :5802 | `__join_arm_enter` |  |
| `g_join_calls` | :5889 | `__gen_match`, `gen_cond` | …and the calls (or `!`) of the `?` / `??` join last compiled, when each of its live arms answers by one; `` … |
| `g_join_cur` | :5839 | `__gen_match`, `__jpb_begin`, `gen_assign`, `gen_block_expr` +2 | The next `?` / `??`, or the one the next block ends in, gives its value to a `: ~` binding, or to one by `=`: … |
| `g_join_deep` | :5924 | `__gen_match`, `__gen_ret`, `gen_assign`, `gen_cond` | …and whether one of those arms lent what it bound there (a view, a field of one): the assignment copies the … |
| `g_join_droot` | :5926 | `__gen_match`, `gen_cond` | (…and the binding that arm read: what a refusal names.) |
| `g_join_fall` | :5808 | `__gen_match`, `gen_block_expr`, `gen_block_ret`, `gen_cond` | The next `?` / `??` heads a statement of a body whose value may fall off: what its arms hand over is the … |
| `g_join_flends` | :5736 | `__gen_match`, `__gen_ret`, `gen_cond` | Whether a lending arm of the last `?` / `??` lent a field of this frame's own value (`? c . p s ( mk )`, p a … |
| `g_join_frs` | :5935 | `__gen_match`, `gen_cond` | The bindings that arms of the join just made read a field of (words). |
| `g_join_ldepth` | :5933 | `__gen_match`, `__gen_ret`, `gen_assign`, `gen_cond` | …and, for a join bound by `:` (whose arms are no deeper than the binding, so nothing is copied there), how … |
| `g_join_ldroot` | :5936 | `__gen_match`, `gen_cond` |  |
| `g_join_lent` | :5921 | `__gen_match`, `__vb_tail_takes`, `gen_cond` | Did an arm of the join that last published its ownership (`__last_join_own__`) lend what it yields — the … |
| `g_join_nc` | :5898 | `__gen_match`, `gen_cond` | …and for the `?` / `??` join last compiled, of values with no copy: each live arm's answer in turn - a … |
| `g_join_pkept` | :6078 | `__arm_flends`, `__gen_ret`, `__mem_udrop_bind_flag`, `gen_fn_decl_concrete` | 1 once an arm of the join being compiled yielded such a payload (__arm_flends): the `:` binding the join's … |
| `g_join_place` | :5905 | `__gen_match`, `gen_cond`, `parse_program` |  |
| `g_join_rdepth` | :5786 | `__gen_match`, `__gen_ret`, `__jpb_begin`, `gen_assign` +3 | The scope depth of the binding the next `?` / `??` hands its value to, when that binding is assigned (`= t ? … |
| `g_join_sealed` | :3551 | `__gen_match`, `gen_cond` | the mark of the `?` / `??` just compiled: that of an arm that has one |
| `g_jpb_any` | :5850 | `__jpb_attach`, `__jpb_attach_cur`, `gen_fn_decl_concrete` | Did a `:` binding of a join take an owner over yet, in this function (__jpb_attach)? |
| `g_jpb_depth0` | :5843 | `__jpb_begin`, `gen_let_or_struct` |  |
| `g_jpb_last` | :5846 | `gen_let_or_struct` | What the `:` binding being made took over from its join, while it is registered: those owners are its own … |
| `g_jpb_list` | :5842 | `__jpb_begin`, `__jpb_note`, `gen_assign`, `gen_let_or_struct` |  |
| `g_jpb_on` | :5821 | `__jpb_begin`, `gen_let_or_struct`, `parse_program` | A `:` binding of a `?` / `??` (docs/MEMORY.md §2.2): the owner an arm selects moves into the binding on that … |
| `g_jpb_open` | :5841 | `__arm_hown1`, `__jpb_attach_cur`, `__jpb_begin`, `__jpb_lend` +2 | an arm of such a join named a parameter that has no slot |
| `g_jrnl_fn_end` | :168760 | `__jrnl_slot_elide` |  |
| `g_jrnl_fn_start` | :168759 | `__jrnl_slot_elide` | The function __jrnl_slot_elide is at, and whether its values are folded. |
| `g_jrnl_folded` | :168761 | `__jrnl_call_unmade`, `__jrnl_slot_elide` |  |
| `g_jsel_any` | :5823 | `__jsel_attach` | Whether a binding remembers which second name its join selected (__jsel_attach). |
| `g_jsel_final` | :5914 | `__jsel_settle`, `parse_program` | What a join's name `j` selected is stored where `j` was to go (__jsel_settle), so a name that only lends what … |
| `g_jsel_unless` | :5831 | `gen_call_body` | …and an argument of a type with a copy hands that one over, save on the runs this i1 says the callee is given … |
| `g_key2` | :54474 | `__keep`, `__sym_lit_head` | A two-part key put together: in one place, used again and again, and valid until the next one is asked for. … |
| `g_key2_cap` | :54477 | `__keep`, `__sym_lit_head` |  |
| `g_key2_own` | :54475 | `__keep`, `__sym_lit_head` |  |
| `g_kill_asked` | :1042 | `eng_kills`, `region_effect` | how many times an effect was asked whether it ends a loan, for the compile (NURL_ENGOPS) |
| `g_kill_ix` | :1435 | `eng_effect`, `eng_fn_begin` | …of the effect whose loans eng_kills is asked about |
| `g_kill_spared` | :1439 | `eng_effect`, `eng_kills` | set by eng_kills when it left a loan by its element index |
| `g_ko_eff` | :21689 | `eng_kill_of` | the effect, as kills_paths is asked of its place's type (eff_at) |
| `g_ko_from` | :21691 | `eng_kill_of` | …and the first of them that another handle may reach (priv_head) |
| `g_ko_none` | :21692 | `eng_kill_of` | a new value, a drop or a take of a place that releases nothing |
| `g_ko_tails` | :21690 | `eng_kill_of` | the shared payloads the place reaches through (shared_tails) |
| `g_last_alloc_reg` | :3626 | `gen_assign`, `gen_call_body`, `gen_cast`, `gen_closure_expr` +2 | The register a fresh allocation's address is in (nurl_alloc, nurl_zalloc, malloc, calloc, alloc, zalloc — … |
| `g_last_alloc_size` | :3632 | `gen_call_body`, `gen_cast`, `gen_closure_expr`, `gen_fn_decl_concrete` | …and its byte count, when that memory is not zeroed (nurl_alloc, nurl_malloc, malloc): a cast of it to a … |
| `g_last_cast_direct` | :3102 | `__gen_cast_body` | 1 when the last cast cast a binding (gen_cast; gen_agg_lit reads it) |
| `g_last_closure_cs` | :3306 | `__gen_closure_expr` | what the closure literal just built can capture (thread-shared cycles, __clo_cs_caps) |
| `g_last_closure_fn` | :1531 | `__gen_closure_expr` | the literal just built |
| `g_last_closure_nonsend` | :3289 | `__gen_closure_expr` | record per impl block, verified after scan_fn_sigs once every impl across the program (incl. imports) is … |
| `g_last_slice_elem` | :5747 | `__gen_member_body`, `__mb_slice_elem` | The member read just made is an element of a named slice: its slice still owns it (__mb_slice_elem, a call's … |
| `g_last_ty` | :2198 | `gen_call_body`, `gen_let_or_struct`, `parse_type`, `parse_type_opt` +2 | What the type parse_type last read is, by its outermost constructor: a result (1), whose parts are … |
| `g_last_type` | :53993 | `nurl_set_last_type` |  |
| `g_late_prims` | :564 | `mem_propagate_call_ret_markers` | the vector primitives called that are defined at module end, only then: a bit each (__late_prim) |
| `g_layout_col` | :627 | `compute_generic_inout_sink`, `compute_generic_ret_ty`, `ensure_struct_instantiated`, `read_type_layouts` | …and the column of that `{` in the text the compiler reads (__layout_brace_col: in the file) |
| `g_layout_line` | :626 | `compute_generic_inout_sink`, `compute_generic_ret_ty`, `ensure_struct_instantiated`, `read_type_layouts` | The line of the declaration read_type_layouts reparses: on it the reconstructed body starts at the … |
| `g_layout_reading` | :616 | `__compile_pipeline` | 1 while read_type_layouts reparses the layouts' reconstructed bodies: a type error found there is reported by … |
| `g_layouts_final` | :630 | `__compile_pipeline` | 1 once every named layout is read (read_type_layouts): an answer about a type's fields may be kept from then … |
| `g_lazy` | :136383 | `__compile_pipeline`, `walk_release` | symtab: name → its stored source (0: lazy compilation off) |
| `g_lazy_edges` | :136419 | `__compile_pipeline`, `lazy_reach`, `walk_release` | The program's reference graph, collected while scan_fn_sigs walks every file (0 when lazy compilation cannot … |
| `g_lazy_force` | :136385 | `__lazy_emit`, `emit_missing_defaults`, `emit_one_instantiation` | compiling one now: no laziness inside |
| `g_lazy_live` | :136421 | `lazy_reach`, `walk_release` | The functions lazy_reach found reachable from the roots: compiled in place. |
| `g_lazy_queue` | :136389 | `__lazy_scan_text`, `lazy_flush` | demanded, not yet compiled |
| `g_lazy_root` | :136384 | `__compile_pipeline` | the root file's current-src-file spelling |
| `g_lazy_scan` | :136386 | `__lazy_scan` | module bytes already scanned for references |
| `g_lazy_scan_simd` | :136387 | `__lazy_scan` | …and held-back bodies: of g_simd_defer |
| `g_lazy_scan_tier` | :136388 | `__lazy_scan` | …of g_crypto_defer |
| `g_lazy_trace` | :136390 | `__compile_pipeline` | NURL_LAZY_TRACE: report a late compile (a gap in lazy_reach) |
| `g_lc_at` | :5527 | `mem_lent_cond` |  |
| `g_lc_byflag` | :5537 | `mem_lent_cond` | the last mem_lent_cond answered by the binding's own drop flag (__lent_by_flag) |
| `g_lc_seq` | :5526 | `mem_lent_cond` | mem_lent_cond's calls, counted (`g_lc_seq`), and the one that last published which call its bit answers for … |
| `g_lc_want` | :5528 | `__gen_agg_lit_body`, `mem_lent_cond` |  |
| `g_left_col` | :46977 | `__left_behind`, `gen_loop` |  |
| `g_lefto_n` | :689 | `__lefto_note` | how many bindings that a call lent another's value were left it by an `=` of that one's (`lefto##<f>`, … |
| `g_len_reads` | :5452 | `__gen_member_body` | Where in the statement's read list a slice stands of which its length alone was read (`. v len`), after the … |
| `g_lend_arm` | :5535 | `__join_sel_goes` | 1 while what an arm of a join names is handed over (__join_sel_goes): lent back in part, __rec_lent_back |
| `g_lend_glob` | :687 | `mem_ret_local_lend` | mem_local_lend_of counts a global set at start too: asked for a return (mem_ret_local_lend) |
| `g_lend_np` | :3805 | `mem_note_assign_lend`, `mem_note_bound_lend` | 1: what the binding just made or assigned may be a lend of is not the caller's alone (mem_lent_state). |
| `g_lendcopy_any` | :87394 | `__lendcopy_note` | 1 once a `:` has bound a struct copy of a lend in this module (__lendcopy_note): only then do `:`, `=` and … |
| `g_lentvia_n` | :5768 | `__lentvia_note`, `gen_fn_decl_concrete` | How many cursors reach an owner through a binding that borrows from it (`__lentvia`, __lent_via). |
| `g_let_of_blk` | :5945 | `gen_let_or_struct` | the `:` binding being given its flag is one of a value block (__nc_cursor_slot) |
| `g_let_self_src` | :5946 | `gen_let_or_struct` |  |
| `g_lexers_made` | :56027 | `nurl_lex_new_at` |  |
| `g_lib_classes` | :5361 | `__main_run` | `--lib-classes` (tools/stdlib_eager.sh): 1 while each library function's class, safe code or raw … |
| `g_lib_fields` | :5431 | `__lib_gen_fields`, `gen_struct_decl` | The field names of the structs the standard library declares: field → the structs that have one so named … |
| `g_lib_kind_memo` | :5971 | `__main_run` |  |
| `g_lib_root` | :86067 | `__lib_root` | `` = the working directory, else the root as $NURL_STDLIB gave it |
| `g_lib_root_done` | :86066 | `__lib_root` | The library is one tree: `stdlib/` under one selected root. The root is $NURL_STDLIB when it is set and not … |
| `g_lib_safe` | :5419 | `gen_fn_decl_concrete` | 1 while a standard-library function whose body uses no raw memory is being compiled (__lib_body_raw): it is … |
| `g_lib_vec_get` | :87804 | `__is_vec_get`, `walk_release` | Is `cn` the standard library's `vec_get`, or an instance of it: the one call whose option is a lend of an … |
| `g_libraw_early` | :5426 | `__priv_helper_safe` | 1 while __priv_helper_safe reads a helper's body off its source, ahead of its compilation |
| `g_libraw_memo` | :5420 | `__priv_helper_safe`, `gen_fn_decl_concrete` | a standard-library function's raw answer, by its name: `0` safe code, `1` raw memory (__priv_helper_safe) |
| `g_lint` | :6347 | `__main_run` | Unused-symbol lint (opt-in via `--lint`). Default OFF so ordinary builds — and the compiler's own bootstrap, … |
| `g_lint_fpend` | :6353 | `lint_init`, `walk_release` | g_lint_fpend — the redundant-free lint's pending release calls (see lint_free_cand). |
| `g_lint_gen` | :6354 | `lint_fn_begin` |  |
| `g_lint_reads` | :6350 | `lint_init`, `walk_release` |  |
| `g_lint_recording` | :6371 | `__compile_pipeline` | 1 only during the main parse_program pass. Cleared before flush_deferred_instantiations so synthetic generic … |
| `g_lint_syms` | :6348 | `lint_init` |  |
| `g_lint_used` | :6349 | `lint_init` |  |
| `g_list_sources` | :164532 | `__main_run` | `--list-sources=TAG`: each source file the compile reads, once, on stderr, as a record source:TAG <length> … |
| `g_list_tag` | :164533 | `__main_run` |  |
| `g_lit_at` | :54411 | `__sym_lit_head`, `nurl_sym_new` |  |
| `g_lit_at_own` | :54412 | `__sym_lit_head`, `nurl_sym_new` |  |
| `g_lit_boxed` | :705 | `__gen_agg_lit_body` | The literal parsed next is a payload that a returned enum literal keeps in a box: the box is that enum's own, … |
| `g_lit_cap` | :54409 | `__keep`, `nurl_sym_new` |  |
| `g_lit_inert` | :692 | `__gen_agg_lit_body` | the literal just built holds nothing a drop releases: every field a value of a type with no drop. 2: it is an … |
| `g_lit_len` | :54415 | `__sym_lit_head`, `nurl_sym_new` |  |
| `g_lit_lo` | :54414 | `__sym_lit_head`, `nurl_sym_new` |  |
| `g_lit_n` | :54410 | `__keep`, `__sym_lit_head` |  |
| `g_lit_names` | :695 | `__gen_agg_lit_body`, `gen_agg_lit` | the names the fields of the literal being handed back took their values from, nested ones included: slot, and … |
| `g_lit_nested` | :696 | `__gen_agg_lit_body` | was the literal just built nested in one handed back |
| `g_lit_tab` | :54407 | `__keep`, `__sym_lit_head`, `nurl_sym_new` | Most of what the tables are asked is a literal of this file: `__arity`, `__last_call_guard__`, an empty … |
| `g_lit_tab_own` | :54408 | `__keep`, `__sym_lit_head`, `nurl_sym_new` | …and whose it is |
| `g_live_lexers` | :54751 | `nurl_lex_free`, `nurl_lex_new_at` |  |
| `g_live_symtables` | :54750 | `nurl_sym_free`, `nurl_sym_new` |  |
| `g_llh_set` | :688 | `mem_local_lend_of`, `mem_ret_local_lend` | `__last_local_hand__` holds a record (mem_local_lend_of) |
| `g_lm_calls` | :4211 | `__gen_agg_lit_body`, `gen_call_body` | While an aggregate literal is built (g_lm_depth > 0): every bare identifier a call in it hands to its callee, … |
| `g_lm_depth` | :4213 | `__gen_agg_lit_body` |  |
| `g_lm_inner` | :4212 | `__gen_agg_lit_body` |  |
| `g_lm_pend` | :4214 | `__lm_pair_handoffs`, `walk_release` |  |
| `g_lm_pend_n` | :4220 | `__lm_pair_handoffs` |  |
| `g_loop_args` | :6108 | `__loop_arg_note`, `walk_release` | …and those calls: `largs` in this table, `nest\|cdepth\|clo\|name\|callee\| aix\|gen` words (__loop_arg_note). |
| `g_loop_body_open` | :1537 | `gen_block_stmts`, `gen_foreach`, `gen_loop` | 1 from a loop's header to its body block's `{`: gen_block_stmts runs __loop_clo_replay at that block's close … |
| `g_loop_break_used` | :4464 | `__main_run`, `walk_release` | `g_loop_break_used[serial]` is `1` when a `break` targeting the loop numbered `serial` (g_loop_serial, which … |
| `g_loop_clo_depth` | :3642 | `gen_foreach`, `gen_loop` | The closure depth (g_bck_closure_depth) at which the innermost loop whose labels `__loop_exit__` / … |
| `g_loop_leaving` | :6138 | `gen_loop_jump` | A `break` or a `continue` releases what the body bound so far; the body goes on after it (__guard_end). |
| `g_loop_nest` | :3502 | `gen_foreach`, `gen_loop`, `parse_program` | loops open around the statement being compiled (gen_while / gen_for) |
| `g_loop_serial` | :3927 | `gen_foreach`, `gen_loop` |  |
| `g_lost_k` | :3644 | `__lost_note`, `__lost_store_check`, `gen_assign` | __fs_borrowed_copy_kind of the copy the field store just emitted went into (__lost_note), 0 none |
| `g_lsc_memo` | :141974 | `__lib_state_closed` | Does everything a value of `ty` holds belong to the standard library (`__core_lib_state`)? `lib`: the type … |
| `g_lsrc_imemo` | :5511 | `resolve_deferred_borrowck`, `walk_release` | …and as bits per callee (mem_fn_lends_arg). |
| `g_lsrc_memo` | :5509 | `resolve_deferred_borrowck` | What each callee lends (mem_fn_lend_sources), once every summary is final: the deferred walks' memo, 0 … |
| `g_lt_cache` | :54195 | `__pkg_version_for`, `__sym_lit_head` | The line indexes of interned texts, one per text: a list of [next, text, index, count] nodes. An interned … |
| `g_lview_n` | :5751 | `gen_fn_decl_concrete`, `mem_note_lview` | How many bindings of the function being compiled view a value held elsewhere (`__lview`, mem_note_lview): … |
| `g_lx` | :405 | `lx_take` |  |
| `g_lx_idle` | :407 | `lx_give`, `lx_take` |  |
| `g_lx_n` | :406 | `lx_take` |  |
| `g_m_heldcol` | :4328 | `__gen_match` |  |
| `g_m_heldtys` | :4327 | `__gen_match`, `gen_call_body` | The holders (lowered types, each ended by `\n`) that the calls of the `??` scrutinee being generated took as … |
| `g_mask_eq` | :170887 | `__mask_find` | Where in the module the text ends of the two masks of byte comparisons that every module has (__mask_ret), if … |
| `g_mask_lt` | :170888 | `__mask_find` |  |
| `g_mask_n` | :5872 | `__mask_lower`, `__mask_note` | the masks over an even step marked in functions not emitted yet (`;mask`, __mask_lower) |
| `g_mask_step` | :5873 | `__mask_note`, `gen_fn_decl_concrete` | the register the last even step went to |
| `g_match_ser` | :3501 | `__gen_match` | matches compiled so far (keys a match's payload provenance, mem_note_plend) |
| `g_max_nesting` | :499 | `__main_run` | The limit, 0 for none: --max-nesting / NURL_MAX_NESTING, else 1000 (nurlc_print_help says so too). |
| `g_max_nesting_set` | :502 | `__main_run` | Who set g_max_nesting: 0 the default or the variable, 1 a flag, 2 --max-nesting-fixed (then nothing changes … |
| `g_maybe_moved` | :3373 | `__main_run` | 0 with --no-maybe-moved: reading or consuming a maybe-moved binding is an error |
| `g_mb_nones` | :1449 | `eng_mark_blocks` | vid -> the run of statements that made it empty (eng_mark_blocks; words kept from an earlier function name … |
| `g_mb_root` | :646 | `__gen_member_body` | the token the object of the last field read begins with, through fields of fields, or a block's last value … |
| `g_mb_run` | :1450 | `eng_mark_blocks` | how many runs eng_mark_blocks has read |
| `g_member_len` | :3514 | `__gen_member_body` | the member read last is a slice's own length, a number (__len_member) |
| `g_member_obj` | :3513 | `__gen_member_body`, `gen_call_body`, `gen_ident` | 1 while gen_member reads its object (an ident there is not a whole value leaving) |
| `g_member_path` | :5727 | `__gen_match`, `__gen_member_body` |  |
| `g_member_path_on` | :5726 | `__field_rhs`, `__gen_agg_lit_body`, `__gen_match`, `__gen_ret` +7 | The field path the last member read named (`. . s a h` → `s.a.h`; an element read through a pointer is the … |
| `g_member_path_raw` | :5730 | `__gen_member_body` | …and 1 when that path stopped at a raw pointer (gen_member): the fields of an element read through it are the … |
| `g_mlent_n` | :5538 | `__lentf_note`, `__mlent_set`, `gen_fn_decl_concrete` | `=` marks __mlent_note recorded in the function compiled now (mlent##<f>); 0: none, and __mlent_of builds no … |
| `g_mo_own` | :1138 | `move_out` | …and the loans the value held of its own parts at that move |
| `g_mo_pre` | :1137 | `move_out` | …the loans that had ended before that move (st_dead just before it) |
| `g_mo_vid` | :1136 | `eng_check_fn`, `eng_stmt`, `move_out` | the binding the last move (move_out) moved, in this statement (eng_stmt): rehome_views |
| `g_mode_set` | :3620 | `__main_run` | 1: a flag on the command line chose how ownership is decided (--walk-decides, --emit-core, --engine…, … |
| `g_mono_tparam_tys` | :4537 | `emit_one_instantiation` | Space-separated list of the concrete type-arguments substituted for a generic function's type parameters in … |
| `g_most_n` | :5916 | `__most_init`, `gen_fn_decl_concrete` | The `: ~` bindings of the function being compiled whose `__most` is kept. |
| `g_mp` | :167789 | `__dce_emit_module`, `__jrnl_elide`, `__mp_compute` | i64[n]: 1 when function n may panic |
| `g_mp_cclone` | :167801 | `__mp_compute` |  |
| `g_mp_cdrop` | :167800 | `__mp_compute` | The runtime's closure-environment entries run a method of the env they are handed — its drop, its copy, its … |
| `g_mp_csend` | :167802 | `__mp_compute` |  |
| `g_mp_rt` | :167790 | `__dce_emit_module`, `__jrnl_elide`, `__mp_compute` | symtab: a runtime callee's name → 2 when it may panic, else 1 |
| `g_msealed` | :3541 | `__gen_member_body` | The last field read (gen_member) was out of a sealed representation, at any depth of its chain, or out of a … |
| `g_msealed_ty` | :3542 | `__gen_member_body` |  |
| `g_mv_end` | :949 | `eng_fn_begin` | where and why each variable lost its value, 3 words a variable: the line * 64 + MV_* (0: none recorded), and … |
| `g_mv_now` | :937 | `eng_stmt`, `rehome_plan`, `rr_mark` | how many loans g_rr_now and g_rh_now hold: nearly every statement makes none |
| `g_nc_flag_caps` | :3874 | `__gen_closure_expr` | The captures of the closure being built that cannot be copied, owned by a binding of the enclosing frame, in … |
| `g_nc_hand` | :694 | `__gen_ret` | the lend __park_nc_local_lend parks is handed over where it is whole (__ret_local_hand) |
| `g_nc_own_caps` | :3879 | `__gen_closure_expr` | …and those of a closure returned from the frame: the env owns them under a flag of its own, which the body … |
| `g_nc_who_at` | :5532 | `__nc_who_note` | the g_lc_seq of the mem_lent_cond that noted `__nc_who__` (__nc_who) |
| `g_nc_words` | :1615 | `__arm_hown1`, `__gen_ret` | What a return says of a lend it cannot copy, in the words of the place that finds it: kept, while … |
| `g_nc_words_n` | :1616 | `__nc_words_keep` |  |
| `g_nc_words_t` | :1617 | `__nc_words_keep` | record `k`: `line col file`, a line break, the words |
| `g_ncl_n` | :5744 | `__nc_bind_lend_note`, `gen_fn_decl_concrete` | How many bindings of the function being compiled hold a value that cannot be copied which a call may lend … |
| `g_ncl_thru` | :566 | `__park_nocopy_lend` | was a record of __park_nocopy_lend's told to a call's result (__ncl_through)? |
| `g_ncp_any` | :700 | `__gen_agg_lit_body`, `__ncp_close`, `__ncp_open` | does the literal of an argument being made name a parameter with no copy (`__agg_arg_ncp__`)? |
| `g_need_rawstr_drop` | :5869 | `emit_rawstr_release` | Did the arm mem_arm_hown last answered for take a payload out of an enum? 1 once a parked raw text's release … |
| `g_need_rawstr_dup_if` | :5877 | `gen_assign` | … and `__nurl_rawstr_dup_if`, a copy where the condition holds, else null. |
| `g_need_rawstr_handback` | :5871 | `emit_rawstr_exit_release` | … and `__nurl_rawstr_handback`, at an exit. |
| `g_need_swk` | :5875 | `__swk_call` | 1 once a marked call was rewritten: `@__nurl_str_walk` is due |
| `g_nest_abort` | :505 | `__nest_die` | 1 once a program passed the nesting limit: every parse_program walk stops at the declaration it is in, … |
| `g_nest_depth` | :496 | `__nest_enter`, `gen_expr`, `gen_stmt`, `parse_program` +1 | The nesting limit (see `── Nesting limit` above gen_expr): the gen_expr / gen_stmt / parse_type levels open … |
| `g_nl_buf` | :131372 | `__tb_pad` | Newlines, copied out of one buffer that only ever grows (doubling): a stored body's line breaks … |
| `g_noaddr_depth` | :3474 | `__ty_no_address` | how deep __ty_no_address is in the named types of one question |
| `g_noaddr_stamp` | :3475 | `__ty_no_address` | that question's visited set (__seen_begin) |
| `g_noaddr_vis` | :3476 | `__ty_no_address` | the named types it met, kept as yes when its answer is yes |
| `g_nparam_any` | :701 | `__nc_name_note` | has a binding been noted a second name of a parameter with no copy (`__nparam`)? |
| `g_nroots_memo` | :6029 | `__clo_cond_live`, `__cond_holds`, `resolve_cond_edges`, `walk_release` | (The names each source expression lends out of, asked by resolve_cond_edges: `:` and its words, per sx.) |
| `g_nt` | :155 | `nt_open` | A growing table of numbers is known by a number of its own: its place, in bytes, in the registry g_nt, whose … |
| `g_nt_idle` | :160 | `nt_free`, `nt_new` | The first free row, linked by their addresses' place; 0: none. |
| `g_nt_n` | :156 | `nt_new`, `nt_open` |  |
| `g_open_bind_col` | :3936 | `gen_let_or_struct` |  |
| `g_open_bind_line` | :3935 | `gen_let_or_struct`, `parse_program` |  |
| `g_open_bind_name` | :3934 | `gen_let_or_struct`, `parse_program` | The binding whose initialiser is being generated (name, and where its `:` statement starts), "" outside one. … |
| `g_open_op_line` | :554 | `gen_expr`, `parse_program` |  |
| `g_open_op_pos` | :553 | `gen_expr`, `parse_program` |  |
| `g_open_op_tt` | :552 | `gen_expr`, `parse_program` | The innermost construct still reading its operands (gen_expr): its token, the byte where it starts, and its … |
| `g_opens_new` | :4408 | `__opens_call`, `gen_expr`, `gen_ident` | (A handle just made, `( rc_new [K] x )`, or a `:` name of one, shares nothing that was there: it is none in … |
| `g_origin_arg_str` | :561 | `__gen_call_kwargs_body`, `gen_call_body` | the argument origin_call_arg records is one whose slot is emptied where it is handed over: a raw string the … |
| `g_origin_cap` | :127745 | `__origin_room`, `origin_free` |  |
| `g_origin_functions` | :127752 | `__main_run`, `walk_release` |  |
| `g_origin_last` | :127749 | `origin_edge` | The edge origin_edge made last, 0 where it made none. |
| `g_origin_n` | :127744 | `__origin_room`, `origin_free` | the first free place |
| `g_origin_named` | :127750 | `__origin_summary_node`, `origin_free` |  |
| `g_origin_names` | :127746 | `__origin_summary_node` | the summary nodes' names, a vector of word keys (word_at) |
| `g_origin_returns` | :127753 | `__main_run`, `walk_release` |  |
| `g_origin_tab` | :127743 | `__origin_room`, `origin_free` | Return-escape inference (docs/MEMORY.md §2.8): record that the enclosing function may RETURN this … |
| `g_origin_words` | :127747 | `__origin_summary_node`, `origin_free` | …which there is one of |
| `g_origin_work` | :127751 | `origin_free`, `origin_queue`, `origin_resolve` |  |
| `g_osc_drops` | :141840 | `__core_lib_opaque_drops` | __own_state_closed lets a `% Drop` of the program's own in (__core_lib_opaque_drops) |
| `g_osc_memo` | :141882 | `__own_state_closed` |  |
| `g_ost` | :5865 | `__main_run`, `walk_release` | What the function being compiled hands back when it answers "owned" (mem_ost_note) — per function, … |
| `g_outer_params` | :1530 | `gen_fn_decl_concrete` | the parameter names of the named function compiling now |
| `g_own_el` | :1337 | `eng_owned_elements`, `eng_sq_reset` | (a type, how many steps) → 1 + the places in it of elements that own memory (eng_owned_elements); a sequence … |
| `g_own_file` | :3199 | `__compile_pipeline` | the program's own file, which its imports are not |
| `g_own_first` | :3200 | `gen_fn_decl_concrete` | …and the first function in it, as the module names it (__sp_own) |
| `g_own_fresh` | :86227 | `__own_fresh_fill` | The functions of the compiler's own source that hand back a fresh string on every path, where a caller would … |
| `g_own_ret` | :1070 | `__owners_given_whole` | eng_param_names is asked for a value that is handed back |
| `g_own_string` | :5551 | `__note_own_string` | 1 when the program declares a type of its own named `String`, outside the library's core/string.nu … |
| `g_own_vec` | :5546 | `scan_type_names` | 1 when the program declares a generic struct of its own named `Vec`, outside the standard library's … |
| `g_owned_globals` | :3110 | `gen_const_decl` | Names of the mutable string globals that own their buffer (each has a compiler-emitted `<name>__nurlown` … |
| `g_ownflag_n` | :5531 | `__mark_ownflag` | How many owners __mark_ownflag has recorded in this module: none, and __is_ownflag answers without building a … |
| `g_part_n` | :5765 | `__llocal_note`, `__mem_udrop_bind_flag`, `gen_fn_decl_concrete` | How many bindings of the function being compiled are cursors over part of a value (`__alias_part`) or may … |
| `g_pay_full` | :88442 | `__pay_tree` |  |
| `g_pay_gen` | :88444 | `__pay_tree` |  |
| `g_pay_libopq` | :88440 | `__pay_tree`, `__pay_walk` |  |
| `g_pay_memo` | :88445 | `__pay_tree`, `walk_release` |  |
| `g_pay_nodes` | :88438 | `__pay_tree`, `__pay_walk` | A `??` payload lent by a call over a value that HOLDS an Arc — a struct with an Arc field, a Vec of such … |
| `g_pay_opq` | :88439 | `__pay_tree`, `__pay_walk` |  |
| `g_pay_seen` | :88443 | `__pay_tree`, `walk_release` |  |
| `g_pay_wv` | :88441 | `__pay_tree`, `__pay_walk` |  |
| `g_pd_ek` | :5990 | `__pd_ek_note`, `gen_fn_decl_concrete`, `walk_release` |  |
| `g_pd_let_mut` | :5985 | `gen_let_or_struct` | Whether the binding __pderiv_note is told of is being declared `: ~` (its `__mutable` is written after; … |
| `g_pd_loop_elem` | :5989 | `gen_foreach` | The function compiling now's slots read out of a parameter as an element (`e`: a `vec_at` / `slice_at` … |
| `g_pd_put` | :4236 | `__pderiv_alias`, `__pderiv_put_at`, `gen_fn_decl_concrete` | …and the slots of the locals parameters were PUT into that way, or by a literal (`: H x @ H { h 1 }`): the … |
| `g_pderiv` | :6008 | `__pderiv_alias`, `__pderiv_note`, `__pderiv_put_at`, `gen_fn_decl_concrete` | The handle bindings of the safe function compiling now that were read out of a parameter — an element (`( … |
| `g_pderiv_cn` | :6018 | `__pderiv_cnote`, `gen_fn_decl_concrete` | …and those read out of one only where a source expression lends out of what it names — a lend no name carries … |
| `g_pending_escape` | :4174 | `__main_run`, `walk_release` | Deferred interprocedural-escape checks (docs/MEMORY.md §3 forward / generic boundary). A stack reference … |
| `g_pending_impl` | :4196 | `__main_run` | Deferred summary IMPLICATIONS (docs/MEMORY.md §2.7 / §2.8). A summary is inferred as each body compiles, so a … |
| `g_pending_inline` | :5280 | `__lazy_emit`, `emit_one_instantiation`, `gen_fn_decl`, `gen_fn_decl_concrete` +3 | g_pending_inline is the `inline` prefix's counterpart to g_pending_simd: set when the parser consumes a … |
| `g_pending_pub` | :5269 | `parse_toplevel_decl`, `scan_fn_sigs`, `vis_take_pending_pub` | Visibility (grammar v2.0). Tracks the source-file of every @-defined function and per-file strict-mode … |
| `g_pending_raw` | :5289 | `scan_fn_sigs` |  |
| `g_pending_rawrep` | :5293 | `gen_struct_decl`, `parse_toplevel_decl` | `raw : Name { … }`: the struct's fields carry an invariant its API keeps (a device address that must stay … |
| `g_pending_simd` | :5275 | `__lazy_emit`, `gen_fn_decl`, `gen_fn_decl_concrete`, `gen_fn_decl_or_lazy` +2 | g_pending_simd is the `simd` prefix's counterpart to g_pending_pub: set when the parser consumes a TT_SIMD … |
| `g_pending_unsafe` | :5282 | `gen_ffi_decl`, `gen_fn_decl_concrete`, `parse_toplevel_decl`, `scan_fn_sigs` | The `unsafe` prefix parsed ahead of the next declaration. |
| `g_pfo_links` | :3809 | `__pfo_bind_lends`, `__pfo_links_set` | the calls a nested-call chain went through (`cn gn idx` each): the lend parks only where each of them may … |
| `g_pfo_via` | :3808 | `__mem_payload_local_lend1`, `__pfo_bind_lends`, `mem_join_local_lend`, `mem_ret_local_lend` | …asked of anything but the call the return (or a returned join's arm) hands back itself: through a binding's … |
| `g_ph_part` | :1333 | `eng_fn_read` | the function's: (a parameter's placeholder variable, a part of it) → the loan of what is there, + 1 (ph_moved) |
| `g_pick_line` | :3418 | `eng_fn_read`, `eng_rvalue` | The payload with no copy last read out of what a `?` or a `??` picked by name (eng_picks): its line, the … |
| `g_pick_set` | :3419 | `eng_rvalue` |  |
| `g_pick_var` | :3420 | `eng_rvalue` |  |
| `g_pk_cond_any` | :4243 | `__pk_note`, `__udrop_sink_params` | …and whether any `%K:callee:k` condition was made (__pk_note): only then are the keep summaries settled … |
| `g_pk_last` | :4231 | `gen_call_body` | The parameters a call keeps of its arguments (__pk_note): the value it hands back may hold them — read by … |
| `g_pkgver_memo` | :56600 | `__pkg_version_for` | manifest path → its version |
| `g_pl_chain_depth` | :3797 | `__pl_chain_sub` | How deep __mem_payload_local_lend1 follows a root that is itself a lend. |
| `g_pl_memo` | :3810 | `__pl_chain_sub` | its roots' answers, `<question>:<kind>:<root>` → `=<operand>\t<triples>` |
| `g_pl_mind` | :3802 | `mem_assign_settle` | Which owners a lend question counts (mem_local_lend_of): -1, every one this frame releases; else only those … |
| `g_pl_qid` | :3806 | `__pl_chain_sub` | the lend-chain question under way (__pl_chain_sub) |
| `g_pl_seen` | :4247 | `gen_fn_decl_concrete`, `gen_foreach`, `mem_note_plend`, `mem_note_plroot` | …and whether a `??` payload or a `~` loop element has been bound in it (`__plend` / `__plroot` / `__econt`): … |
| `g_place_got` | :3524 | `__gen_field_store_body`, `__gen_member_body`, `gen_ident` |  |
| `g_place_want` | :3523 | `__gen_field_store_body`, `__gen_member_body`, `gen_ident` | A field read or written in place (__gen_member_body, __gen_field_store_body): set just before the object is … |
| `g_plf_n` | :6070 | `__gen_match`, `gen_fn_decl_concrete` | Payload bindings of an option field in the function being compiled (`__plfsrc`, gen_match): while 0, no name … |
| `g_plp_n` | :5539 | `__mem_udrop_bind_flag` | bindings __call_lends_params_only marked `__plp` in this module; 0: __plp_of looks nothing up |
| `g_pmove_n` | :5775 | `__mem_udrop_bind_flag`, `gen_fn_decl_concrete` | How many bindings of the function being compiled took over a `% Drop` parameter's own value (`: R q p`, … |
| `g_pp` | :1246 | `__pp_init` | tuples kept for the module: pairs, 2 words each (a tuple of n is a pair of a tuple of n-1 and its last) |
| `g_pp_ix` | :1247 | `__pp_init` | (first * 2^32 + second) → the pair + 1 |
| `g_prelude_n` | :3178 | `__compile_pipeline` | the names below this index of the symbol table are the runtime's (init_syms) |
| `g_prim_print` | :594 | `core_print_prims` | 1 while core_print_prims prints the declared summaries (eng_prim) |
| `g_prim_used` | :595 | `core_print_fn`, `core_print_prims` | the functions the IR names, by name and template (core_print_fn, core_print_prims): whose summaries it prints |
| `g_priv_file_count` | :3175 | `priv_file_id` |  |
| `g_priv_file_ids` | :3174 | `__main_run`, `walk_release` | src-file path → private-scope id ("1", "2", …) |
| `g_priv_owner_files` | :3177 | `__main_run`, `walk_release` | bare __name → `', '`-joined owner paths (messages) |
| `g_priv_owner_ids` | :3176 | `__main_run`, `walk_release` | bare __name → space-separated owner file ids |
| `g_privglob` | :5425 | `scan_fn_sigs` | a trusted file's mutable globals, by name, as the signature scan meets them: __lib_body_raw takes one not … |
| `g_privsafe_assumed` | :5422 | `__priv_helper_safe` | …1 once one of them took a helper still being read for safe (`2` in g_libraw_memo) |
| `g_privsafe_depth` | :5421 | `__priv_helper_safe` | __priv_helper_safe's reads under way, one inside another |
| `g_privsafe_n` | :5424 | `__priv_helper_safe`, `__privsafe_withdraw` | …how many |
| `g_privsafe_tab` | :5423 | `__priv_helper_safe` | …the helpers they answered safe, by their order ("0", "1", …): withdrawn if an assumption fails |
| `g_privsrc` | :5427 | `__priv_src_note` | a trusted file's file-private functions' sources, by mangled name, as the signature scan meets them (`__src`, … |
| `g_psrc_n` | :5757 | `gen_fn_decl_concrete`, `gen_foreach` | `~` loops' elements bound in the function being compiled (`__psrc`). |
| `g_pt_star` | :2493 | `parse_type_paren`, `parse_type_ptr` | Raw-pointer types parse_type has read (`*T` anywhere but inside a closure type): a struct field whose type … |
| `g_ptr_own_n` | :3512 | `__ptr_own_set`, `gen_fn_decl_concrete` | 1 once this function recorded a pointer's owner (the pointer-owner scope check) |
| `g_ptrtab` | :3423 | `__main_run` | sym handle for the dangling-borrow tracker (unscoped) |
| `g_raw_fns` | :5288 | `scan_fn_sigs` | `raw @ f …` (grammar v2.9): f's body may use raw memory, as an `unsafe` one's may, and f's CALLER must vouch … |
| `g_raw_probe` | :718 | `__lib_body_raw`, `__raw_call_die`, `bck_check_raw_call` | 1 while the core IR asks whether a call crosses the raw boundary, 2 once a rule said yes (bck_check_raw_call) |
| `g_raw_view_set` | :50525 | `mem_arg_temps`, `mem_raw_view_defer` | A raw string temporary the result may view without being it: a struct over its bytes (`( slice_of_str ( mk ) … |
| `g_rawl_memo` | :87006 | `__rawl_bits`, `walk_release` | The raw-memory primitives: what they hand out or take is memory the checker cannot follow. The standard … |
| `g_rawlit_n` | :3526 | `gen_fn_decl_concrete`, `mem_note_rawlit` | bindings that recorded a `__rawlit` (gen_ident skips the lookup while 0) |
| `g_rawlit_pending` | :3525 | `__gen_agg_lit_body`, `gen_fn_decl_concrete`, `mem_note_rawlit`, `mem_rawlit_unclaimed` | 1 while `__lit_rawparams__` may be non-empty (gen_agg_lit parked a parameter) |
| `g_rawret_memo` | :87063 | `__fn_raw_ret`, `walk_release` | callee name → `1` / `0`: __fn_raw_ret's answer |
| `g_rbv_memo` | :98113 | `__main_run`, `walk_release` | __rv_bare_params' answers, per callee: a callee's declared parameter types do not change once known (one … |
| `g_rc_below` | :4297 | `__rc_reach`, `walk_release` | …and its answers a walk that meets the type may use, made at g_drop_gen g_rc_below_gen |
| `g_rc_below_gen` | :4298 | `__rc_reach` |  |
| `g_rc_dead` | :28800 | `run_begin`, `run_end` | …the loans that had ended before it, … |
| `g_rc_depth` | :28797 | `run_begin`, `run_end` | the runs under way, one in the other (run_begin) |
| `g_rc_direct_memo` | :4299 | `__rc_direct`, `walk_release` |  |
| `g_rc_idset` | :4314 | `__rc_set_id`, `walk_release` |  |
| `g_rc_met` | :28798 | `run_begin`, `run_end` | …the places whose closures ran in the run under way, each with what it held: once |
| `g_rc_nsets` | :4315 | `__rc_set_id` |  |
| `g_rc_ran` | :28799 | `run_begin`, `run_end` | …what each closure that ran in it holds, … |
| `g_rc_reach_memo` | :4296 | `__rc_reach`, `walk_release` | __rc_reach's answers, per lowered type (the bar list, `-` for none), and __rc_direct's. |
| `g_rc_said` | :28801 | `__run_closures`, `run_begin`, `run_end` | …and whether it was refused (run_end) |
| `g_rc_setid` | :4313 | `__rc_set_id`, `walk_release` | The Rc type sets the borrow walk notes, interned: each set is written once, and a note names it by its number … |
| `g_rc_stk` | :28802 | `run_begin` | the runs around it: those words of each |
| `g_rce_n` | :3571 | `bck_closure_effects_run` | `pendrce` rows made so far: a run of a closure whose builder had no answer yet |
| `g_rce_noclo` | :10643 | `__rce_pending`, `walk_release` | Does a call of `cn` hand back a closure whose effects no answer says yet: `cn` is compiled after its caller … |
| `g_rcfresh_n` | :3561 | `__rc_share_note` | The fresh Rc handles of this compile (__rc_share_note): a handle bound by `:` from `rc_new` / `rc_zero` is … |
| `g_rcfresh_okc` | :3570 | `__rcfresh_use`, `gen_call_body` |  |
| `g_rcfresh_okl` | :3569 | `__rcfresh_use`, `gen_call_body` | The place of the bare argument of such a call that the next gen_ident reads, line and column; 0 where none. |
| `g_rcfresh_on` | :3566 | `__rc_share_note`, `gen_fn_decl_concrete` | 1 while the function compiling now (its closure bodies included) has made a fresh handle: gen_ident asks only … |
| `g_rcfresh_tab` | :3562 | `__rc_share_note` |  |
| `g_rck_pend` | :3699 | `__main_run`, `__rck_publish` |  |
| `g_rcp_fall` | :3743 | `__main_run` | …and the functions a value of which falls off with no row (__bck_fall_ret_record). |
| `g_rcp_on` | :3741 | `gen_call_body` | …asked only once the module has read an Rc's payload (`rc_get`, gen_call): with none read, no value is read … |
| `g_rcv_n` | :90793 | `__udrop_release_tmp_at`, `bck_stash_rc_value` | …and a value no binding names, handed to `callee` — a call's result, a literal, a join or a block of such: … |
| `g_rd_at` | :1343 | `eng_select` | per function: where the paths of its first parameter its body names begin in g_rd_w + 1, 0 none |
| `g_rd_given_new` | :1215 | `eng_apply_call_do` | the argument eng_read reads is an `inout` one the callee gives a new value before it reads it … |
| `g_rd_w` | :1344 | `eng_select` | …a count, then the paths (0: the parameter whole) |
| `g_reg_gen` | :141716 | `__handle_drop_ensure`, `gen_enum_decl`, `read_type_layouts` | how many types have been registered as dropped by the compiler field by field (`synthdrop##`) or as an enum … |
| `g_res_type_syms` | :2193 | `__main_run` | g_res_type_syms is initialized to a new sym handle in main(). parse_type_res stores "__last_res_nurl__" and … |
| `g_ret_at` | :3158 | `__gen_ret` | Where the value of the `^` being compiled starts (ret_ty_agree), or -1: the value a body falls off its end … |
| `g_ret_bare_arm` | :3131 | `__gen_match`, `__gen_ret`, `gen_cond` | Set where an arm of a `?` or `??` with no braces starts with `^`: what follows its value on the line is the … |
| `g_ret_blk_exit` | :11287 | `__ret_blk_exit_flush`, `gen_block_expr`, `gen_ret` | (A lend a return hands back out of a parameter owned by its drop flag is parked while the return compiles … |
| `g_ret_call_at` | :3830 | `__gen_ret`, `gen_call_body` | The call at the start of a `^`'s value whose argument is being read (`^ ( id \ … )`), where it may hand a … |
| `g_ret_cc` | :10198 | `__gen_ret`, `mem_emit_clone_on`, `mem_ret_join_own` | …the condition such copies were made on, or-ed: register %r<n>, -1 none yet. |
| `g_ret_clo_share` | :3847 | `__gen_agg_lit_body`, `__gen_closure_expr` |  |
| `g_ret_const_bit` | :10227 | `__gen_ret` | the ownership bit of the `^` being compiled, where it is a constant of the module's end: does this function … |
| `g_ret_dist_at` | :3834 | `__gen_ret`, `__ret_dist_arm`, `parse_program` | The join, or the block that ends in one, whose value a `^` hands back starts here (__ret_dist_arm); how many … |
| `g_ret_dist_lex` | :3835 | `__ret_dist_arm`, `parse_program` |  |
| `g_ret_dist_lit` | :3837 | `__gen_expr_level`, `gen_cond`, `parse_program` |  |
| `g_ret_dist_n` | :3836 | `__gen_ret`, `__ret_dist_arm`, `parse_program` |  |
| `g_ret_ffc` | :10203 | `__gen_ret`, `mem_emit_clone_on` |  |
| `g_ret_ffw` | :10202 | `__gen_ret` | 1 while a `^` of a name that may own parts on its own (mem_ff_slot) is compiled, and the runs its value was … |
| `g_ret_final` | :3100 | `__gen_closure_expr`, `__gen_ret`, `emit_ret_value`, `gen_fn_decl_concrete` |  |
| `g_ret_forbidden` | :3126 | `__gen_stmt_level`, `gen_cond`, `gen_logical_or_bitwise_and`, `gen_logical_or_bitwise_or` +1 | Cascade guard: 1 while parsing a VALUE OPERAND (a binary/unary/cast/ member operand, a call argument, a … |
| `g_ret_fwd` | :7086 | `mem_save_return_proof` | --emit-core: the proof being stored is what one callee answered (mem_save_return_proof) |
| `g_ret_gate` | :10196 | `__gen_ret`, `mem_emit_clone_on`, `mem_ret_join_own`, `mem_ret_settle` | …and -1 at a `^` of a closure the engine does not read (`unsafe` code): codegen's own word holds |
| `g_ret_hold` | :10250 | `gen_ret_term` | Set while the drops of a return through the defer chain are emitted: the binding it hands back keeps its … |
| `g_ret_implicit` | :4374 | `__gen_expr_level`, `__gen_match`, `__gen_ret`, `__gen_stmt_level` +2 | The statement about to be compiled is a function body's final value — a name, a call or a field read the body … |
| `g_ret_judged` | :693 | `__gen_ret` | the `^` whose value is looked at, where the engine answers for it: what it lends is refused by that answer |
| `g_ret_lit_lend` | :702 | `__ret_call_joins_lend` | is the lend being noted a returned literal's (__ret_call_joins_lend)? |
| `g_ret_lit_lex` | :3846 | `__gen_ret`, `__ret_blk_tail` |  |
| `g_ret_lit_own` | :10191 | `__gen_ret`, `gen_fn_decl_concrete`, `gen_ret_term` | Emit the `ret` terminator (or branch to the defer chain) after owned- resource drops. Shared by the normal … |
| `g_ret_lit_pos` | :3842 | `__gen_ret`, `__ret_blk_tail` | Where the literal a `^` hands back starts (`^ @ H { … }`), and the names read in it after a closure literal … |
| `g_ret_lq` | :3807 | `gen_ret`, `parse_program` | inside a return (gen_ret): a lend out of a parameter owned by its flag is parked (__pfo_lend_note) |
| `g_ret_places` | :5910 | `__gen_ret`, `gen_ret`, `mem_arm_hown0`, `parse_program` | A `^` is handing a value back (__gen_ret, the arm of a join it returns): what is in the place of an `inout` … |
| `g_ret_raw_id` | :6135 | `__gen_closure_expr`, `__gen_ret`, `gen_fn_decl_concrete` |  |
| `g_ret_raw_n` | :6134 | `__guard_site_note` | A raw string handed back that may be one the function owns (__ret_raw_may_be_own) is told by its buffer where … |
| `g_ret_raw_own` | :10246 | `__gen_ret`, `gen_fn_decl_concrete`, `gen_ret_term` | A fresh raw string handed back (a call's own, gen_ret): journaled while the locals are dropped, as a guarded … |
| `g_ret_site` | :10212 | `__fall_text_site`, `__gen_ret`, `core_ret` | The site of the `^` being compiled (1, 2, …; 0 none): the engine answers for it at module end, one constant a … |
| `g_ret_sites` | :10213 | `__gen_ret`, `__ret_site_new` |  |
| `g_ret_sup` | :10206 | `__gen_ret`, `mem_emit_clone_on` | …and the condition a copy was asked for but not made, the site lending on: an answer that counts it as made … |
| `g_ret_tail_at` | :3824 | `__gen_ret`, `__ret_blk_tail` | The block that ends the one a `^` hands back starts here (__ret_blk_tail), and whether the block ended in a … |
| `g_ret_tail_lit` | :3825 | `__gen_ret`, `__ret_blk_tail` |  |
| `g_ret_top` | :3099 | `__gen_ret`, `gen_block_ret` |  |
| `g_ret_vlex` | :3821 | `__gen_ret` |  |
| `g_ret_vpos` | :3820 | `__gen_match`, `__gen_ret`, `gen_call_body`, `gen_cond` | Where the value a `^` hands back starts (a lexer and a token position): the return's operand, and through it … |
| `g_retcap_n` | :3528 | `gen_fn_decl_concrete` | …and with a `retcap##` one (a `sink` parameter the returned closure took over) |
| `g_retclo_n` | :3527 | `gen_fn_decl_concrete` | functions with a `retclo##` summary so far (gen_call skips the lookup while 0) |
| `g_retcloeff_n` | :3553 | `mem_note_ret_clo_effs` | functions with a `retcloeff##` summary so far (gen_call skips the lookup while 0) |
| `g_retclom_n` | :3573 | `__note_ret_clo_members` | functions with a `retclom##` record so far (gen_call skips the lookup while 0) |
| `g_retfwdc_n` | :5497 | `__retfwd_chain_note` | How many chained lend notes (`retfwdc##fn`) this module made: none, and the module-end passes ask none. |
| `g_rf_born` | :942 | `eng_fn_begin`, `eng_fn_read` | a loan a raw-pointer field's read made → when it was last made (g_rf_seq) |
| `g_rf_lt` | :943 | `eng_fn_begin`, `eng_fn_read` | such a loan → when a holder of it was last handed to code that may free what it points to |
| `g_rf_seq` | :941 | `eng_read`, `rawf_touch` | a count of the walk's field reads and hand-offs, in walk order (rawf_touch, g_eng_rawwalk) |
| `g_rf_vt` | :944 | `eng_fn_begin`, `eng_fn_read` | a variable → when it, or a pointer read out of its fields, was last handed so |
| `g_rh_now` | :938 | `eng_stmt` | the loans a move made in this statement, of a view another value holds of the moved value's buffer, where … |
| `g_root_syms` | :3758 | `__main_run` | The module's root symbol table, for the type questions asked where no table is at hand (__is_handle_ty on a … |
| `g_rp_calls` | :3444 | `gen_call_body`, `gen_fn_decl_concrete` |  |
| `g_rp_d0` | :3443 | `gen_fn_decl_concrete` | For the function being compiled: the block depth of its body's top-level statements (-1: none), and how many … |
| `g_rp_nstmt` | :3467 | `gen_fn_decl_concrete`, `gen_stmt` |  |
| `g_rp_rd` | :3466 | `__gen_closure_expr`, `bck_note_read`, `gen_fn_decl_concrete`, `gen_stmt` | …and how many reads the top-level statement being compiled has made so far, nested blocks, arms and joins … |
| `g_rp_rhs_lit` | :3447 | `__rp_rhs_set` | …and whether the right-hand side of the `=` being compiled is a literal of literals only (__rp_literal_only), … |
| `g_rp_sc` | :3452 | `gen_logical_and`, `gen_logical_or` | …and how many `&` / `\|` right operands enclose the code being compiled (__rp_apply), and how many statements … |
| `g_rpg_bw` | :5464 | `__gen_match`, `gen_block_expr`, `gen_block_stmts`, `gen_fn_decl_concrete` |  |
| `g_rpg_cur` | :87551 | `__rpg_enter` | the function recording now, its number and slot-key prefix |
| `g_rpg_cur_id` | :87552 | `__rpg_enter` |  |
| `g_rpg_cur_pfx` | :87553 | `__rpg_enter` |  |
| `g_rpg_dup_param` | :558 | `__gen_ret` | The parameter a returned value is a `( mem_dup … )` copy of (gen_ret → __rprov_bind_x), `` otherwise. |
| `g_rpg_e` | :87542 | `__rpg_push_fn`, `__rpg_slot` | …and what a slot reaches only through what it holds: a copy of a parameter (`( mem_dup p )`, record `11`) … |
| `g_rpg_ecap` | :87574 | `__rpg_edge_push` |  |
| `g_rpg_edge` | :87572 | `__rpg_edge_push` | i64[4 * g_rpg_nedge]: f, k, c, j |
| `g_rpg_f` | :87569 | `__rpg_fn_id` | A function's row, RPG_FW words: 0 its name (a copy), 1 1 when it has records, 2 what its other summaries say … |
| `g_rpg_fcap` | :87571 | `__rpg_fn_id` |  |
| `g_rpg_fid` | :87554 | `__rpg_fn_id` | function name → number |
| `g_rpg_list` | :129517 | `resolve_raw_provenance` | The records of function `f`, in order: g_rpg_list[ row 11 .. next ). |
| `g_rpg_litv` | :5465 | `__gen_agg_lit_body`, `gen_fn_decl_concrete` |  |
| `g_rpg_me_id` | :87589 | `__mut_edge_note`, `gen_fn_decl_concrete` |  |
| `g_rpg_me_self` | :87588 | `gen_fn_decl_concrete` | the function compiling now and its number (-1: not asked yet) |
| `g_rpg_names` | :87550 | `__rpg_enter`, `walk_release` | `<function>\|<name>` → slot |
| `g_rpg_nedge` | :87573 | `__rpg_edge_push` |  |
| `g_rpg_nfn` | :87570 | `__rpg_fn_id` |  |
| `g_rpg_nown` | :87582 | `resolve_mutation_summaries` |  |
| `g_rpg_nrec` | :87532 | `__rpg_push_fn` |  |
| `g_rpg_nslot` | :87548 | `__rpg_slot` |  |
| `g_rpg_nuns` | :87584 | `__unsync_close` |  |
| `g_rpg_on` | :5447 | `gen_fn_decl_concrete` | …and its graph is recorded (g_rpg): raw code with a parameter that can hold storage. Without one, nothing the … |
| `g_rpg_oret` | :5472 | `gen_fn_decl_concrete` | g_rpg_oret: the function compiling is raw code that hands back such a value — the only place what its values … |
| `g_rpg_ovreads` | :5469 | `__gen_ret`, `__rpg_ovreads_set`, `gen_block_expr`, `gen_fn_decl_concrete` | g_rpg_ovreads: g_rpg_vreads' twin where raw code is compiled, for a value that owns something — what it IS … |
| `g_rpg_own` | :87581 | `resolve_mutation_summaries` | i64[g_rpg_nown] |
| `g_rpg_r16` | :87595 | `__rpg_fn_id`, `__rpg_fset` | Row 16 — the pointer result's reach held only through what a copy holds — is kept apart from the 16-word … |
| `g_rpg_rcap` | :87533 | `__rpg_push_fn` |  |
| `g_rpg_rec` | :87531 | `__rpg_push_fn` | i[3 * g_rpg_nrec]: two 32-bit words of a record in each; every one is a kind, a number (function, slot) or an … |
| `g_rpg_scap` | :87549 | `__rpg_slot` |  |
| `g_rpg_sname` | :87543 | `__rpg_slot` | i64[g_rpg_nslot]: the slot's name (a copy), for NURL_RPG_TRACE |
| `g_rpg_swant` | :5463 | `__gen_stmt_level`, `gen_fn_decl_concrete` |  |
| `g_rpg_tmp` | :87962 | `__rpg_tmp_next`, `__rprov_lend_expr`, `__rprov_ret_bind` | A returned pointer (or a returned literal's pointer field) whose expression read `reads`: bound to a name of … |
| `g_rpg_tracing` | :87547 | `__rpg_slot` | …kept only when NURL_RPG_TRACE is set (1; 0 not, -1 not asked yet): the trace is all that reads them, and … |
| `g_rpg_u` | :87535 | `__rpg_slot` | …loosely, also through foreign calls (a write or a free counts) |
| `g_rpg_unsync` | :87583 | `__unsync_close` | i64[g_rpg_nuns]: the rows there were when it was built |
| `g_rpg_v` | :87534 | `__rpg_slot` | i64[g_rpg_nslot]: what a slot reaches strictly (a lend may name it) |
| `g_rpg_vreads` | :5461 | `__gen_ret`, `__gen_stmt_level`, `__rpg_vreads_set`, `gen_block_expr` +1 | What the value of the statement just compiled reaches, where the graph is recorded: noted when its consumer … |
| `g_rpg_want` | :5462 | `__gen_match`, `__gen_ret`, `__gen_stmt_level`, `gen_block_expr` +4 |  |
| `g_rprov_on` | :5438 | `gen_fn_decl_concrete` | Raw provenance is followed in this body (__rprov_note): it is raw code, an `unsafe` function or the trusted … |
| `g_rr_now` | :936 | `eng_stmt` | the loans a move made in this statement, of a moved value's own parts where it went (eng_reroot and its kin; … |
| `g_rs_bits` | :10216 | `eng_ret_site` | per site (an im_ map): RS_* of the last walk of its function |
| `g_rs_fn` | :10225 | `eng_ret_site` | per site: its function |
| `g_rs_ix` | :880 | `et_reaches_shared` | (type, shared handle type) → 2 if a value of the first may reach the second's payload, 1 if not … |
| `g_rs_of` | :10226 | `eng_sites_by_fn` | per function: what all its sites do, or-ed (eng_sites_by_fn) |
| `g_rs_stamp` | :10217 | `eng_check_fn` | …that walk's number, in the bits above RS_ALL |
| `g_rs_told` | :10228 | `mem_ret_settle` | the sites whose answer codegen has per run, from a join's arms or a drop flag (an im_ map) |
| `g_rs_used` | :10192 | `__ret_site_flag` | __ret_site_key → 1: that answer is read by the code emitted |
| `g_rv_acc` | :164831 | `__rv_conj`, `__rv_fn`, `__rv_loop`, `__rv_tabs_new` | the guard's test so far, `%rN`'s N (-1: none yet) |
| `g_rv_al` | :164830 | `__rv_tabs_free`, `__rv_tabs_new` | symtab: an access's line → its Vec's length ahead of the loop |
| `g_rv_ax` | :164829 | `__rv_tabs_free`, `__rv_tabs_new` | symtab: an access's line → its index register |
| `g_rv_be` | :164816 | `__rv_loop` | its back edge |
| `g_rv_blk` | :164828 | `__rv_tabs_free`, `__rv_tabs_new` | symtab: a body block's label → its index |
| `g_rv_bs` | :164815 | `__rv_loop` | its body's first line (the body's label) |
| `g_rv_cap` | :164832 | `__ir_write_function` | a function is being written into the buffer __rv_print reads |
| `g_rv_fc` | :164822 | `__rv_iv_phi`, `__rv_loop` | symtab: an access's facts, `#l` / `#h` + a key → a bound |
| `g_rv_fon` | :164823 | `__rv_iv_ctr`, `__rv_ivpoint`, `__rv_loop` | __rv_iv narrows by g_rv_fc |
| `g_rv_full` | :164834 | `__rv_nx_build` | the names do not fit the index (__rv_nx_build) |
| `g_rv_ic` | :164821 | `__rv_tabs_free`, `__rv_tabs_new` | symtab: an invariant → its value ahead of the loop |
| `g_rv_inner` | :164824 | `__rv_loop` | the loop has loops inside it |
| `g_rv_ivd` | :164817 | `__rv_loop` | the line defining its counter's slot |
| `g_rv_k` | :164814 | `__rv_loop` | the loop's head line |
| `g_rv_lc` | :164825 | `__rv_tabs_free`, `__rv_tabs_new` | symtab: a Vec → its length ahead of the loop |
| `g_rv_leaf` | :166999 | `__rv_leaf_note` | The leaves, by the name their callers call (`@__nurl_fn.NAME(`, whose `.ctl` the text is): name → the … |
| `g_rv_need` | :164833 | `__rv_fn`, `__rv_loop` | __rv_loop stopped where it needs the function's names |
| `g_rv_nr` | :164818 | `__rv_cmp`, `__rv_conj`, `__rv_fresh`, `__rv_inrange` +2 | the next fresh register number |
| `g_rv_rn` | :164826 | `__rv_tabs_free`, `__rv_tabs_new` | symtab: a loop register or label → its copy's name |
| `g_rv_rsl` | :164820 | `__rv_tabs_free`, `__rv_tabs_new` | symtab: a slot → the loop line storing it (its last) |
| `g_rv_rst` | :164819 | `__rv_tabs_free`, `__rv_tabs_new` | symtab: a slot → its stores in the loop (the step's not counted) |
| `g_rv_tyn` | :164827 | `__types_first` | symtab: the module's named types (`%T = type`), by name without `%` (__types_first) |
| `g_s3_on` | :3612 | `__main_run` | NURL_S3CMP set: the walk's module-end answers a call's result is compiled by (`@.__nurl_retown` / … |
| `g_s_after` | :1388 | `__loan_after`, `__note_after`, `eng_check_fn` | …the parameters it reads after a closure of its caller's has run (SM_AFTER) |
| `g_s_catches` | :1386 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_cloargs` | :1162 | `__text_handed`, `call_closure`, `eng_check_fn`, `eng_opaque_handed` +1 | …(closure parameter, its parameter, the parameter handed, path): a sequence each |
| `g_s_cloends` | :1161 | `__eng_left_ended`, `__eng_note_reached`, `eng_check_fn`, `eng_closure_ends` | …SM_CLOENDS |
| `g_s_consumes` | :1153 | `__eng_param_does`, `__run_closures`, `__take_payload`, `eng_apply_call_do` +2 | …the parameters it takes over (a set) |
| `g_s_credits` | :1160 | `eng_check_fn`, `stmt_assign` |  |
| `g_s_deep` | :1163 | `eng_check_fn`, `param_loan` | …(parameter, path, handle type, path below its `*`): SM_DEEP |
| `g_s_detaches` | :1157 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_effects` | :1145 | `__eng_opaque_effect`, `clo_opaque_run`, `eng_apply_call_do`, `eng_check_fn` +2 | the summary being made: what the body does to its parameters (a set of parameter * 2^36 + path * 16 + effect) |
| `g_s_elems` | :1155 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_gives` | :1147 | `__eng_param_does`, `eng_check_fn`, `eng_inout_lent`, `eng_unw_note` | …the captures by pointer it gives away (SM_GIVES) |
| `g_s_handkeeps` | :1154 | `eng_apply_call_do`, `eng_check_fn` | …the parameters it keeps by hand (a set, SM_HANDKEEPS) |
| `g_s_invokes` | :1156 | `__invokes_add`, `eng_check_fn` |  |
| `g_s_regions` | :1164 | `__eng_opaque_effect`, `eng_check_fn`, `eng_effect`, `region_effect` | …(shared handle type, tail, effect, parameter through + 1): a sequence each |
| `g_s_releases` | :1390 | `__args_released`, `eng_check_fn`, `eng_closures_release`, `eng_dtor_release` | …the parameters whose closures it may release (SM_RELEASES) |
| `g_s_rmoves` | :1165 | `eng_check_fn`, `eng_rmoves_ret` | …SM_RMOVES: per return, where the result holds each `sink` parameter whole (where + 2, parameter), (1, … |
| `g_s_selfholds` | :1168 | `eng_check_fn`, `eng_own_views_leave`, `part_selfholds` | …(where in the result, path, kind): a sequence each |
| `g_s_shares` | :1158 | `eng_apply_call_do`, `eng_check_fn` | …parameters handed (whole, or inside a value) to a callee that shares them across threads (SM_SHARES) |
| `g_s_stale` | :1159 | `eng_check_fn`, `eng_read`, `stale_capture_check` | …(capture * 2^32 + path): read before the body gave it a value |
| `g_s_unw_sclos` | :1146 | `eng_check_fn`, `eng_unw_note` | …and the closure bodies it holds there (SM_SCLOS; CodeRabbit on) |
| `g_s_unw_stores` | :1148 | `eng_check_fn`, `eng_unw_note` | …what an `inout` parameter or a capture by pointer holds where the body may unwind: a `recover` caller reads … |
| `g_sanitize_address` | :164507 | `__main_run` | Emission policy, set by main's --sanitize-address (1) and --sanitize-thread (2) flags: which sanitizer every … |
| `g_sc_base` | :1035 | `__st_leaf`, `__st_set` | …its first variable |
| `g_sc_ep` | :1034 | `__st_leaf`, `__st_set` | …g_st_ep when it was found |
| `g_sc_leaf` | :1036 | `__st_leaf`, `__st_set` | …its node |
| `g_sc_own` | :1037 | `__st_leaf`, `__st_set` | …1 if that state alone reaches every node on the way to it, 0 if not, -1 not asked yet |
| `g_sc_st` | :1033 | `__st_leaf`, `__st_set` | the state the leaf found last is of |
| `g_scalarp_n` | :691 | `__main_run`, `gen_fn_decl_concrete` | how many functions have a `scalarp##` (mem_fn_lent_params asks none before the first) |
| `g_scrut_depth` | :3384 | `__gen_match`, `parse_program` | …and of what a `??` matches: `?? ? c a b { … }`, whose `{` opens the arms. |
| `g_sealed_arg` | :3549 | `gen_call`, `gen_call_body` | The sealed type whose field a library function was handed in the call being compiled and may lend back a part … |
| `g_sealed_views` | :3537 | `__sealed_part`, `__sealed_view_bind`, `gen_assign` | bindings marked `__sealed_view` so far: none, no lookup |
| `g_seen_par` | :141725 | `__seen_parent` | …and who first queued a key in its walk (__seen_parent): the path back to the question a yes was found on. |
| `g_seen_stamp` | :141722 | `__seen_begin` |  |
| `g_seen_tab` | :141721 | `__seen_begin` | A visited set per question without a table per question: each walk takes a fresh stamp (__seen_begin), and a … |
| `g_sh_id` | :5755 | `__shadow_alias` |  |
| `g_sh_n` | :5754 | `__shadow_alias`, `gen_fn_decl_concrete` | Bindings of a name already bound made in the function being compiled, and the last number given to one … |
| `g_sh_pend` | :4218 | `__handed_pend`, `walk_release` | A sealed representation's field handed to a function of the program not compiled yet: whether it changes that … |
| `g_sh_pend_n` | :4219 | `__handed_pend` |  |
| `g_share_fe` | :1403 | `eng_err_r` | --emit-core: the findings (g_fe_cur) of each function that changes what an Arc shares or a `% Frozen` handle … |
| `g_share_gen` | :5534 | `__enum_share`, `__holds_share`, `__may_hold_share` | questions __holds_share and __enum_share asked: `shareq##<enum>` holds the last that met it |
| `g_simd_defer` | :6264 | `__main_run` | `simd` functions held back until the module is complete (defer_multiversion): `<k>.ir` / `.n` / `.r` / `.p` → … |
| `g_simd_defer_n` | :6265 | `__main_run`, `defer_multiversion`, `flush_simd_deferred` |  |
| `g_simd_fns` | :6246 | `emit_multiversion` | Every `simd` function emit_multiversion has written, by its IR name (`__nurl_fn.f`), space-separated. The … |
| `g_simd_plain` | :6256 | `__simd_plain_note` | The `simd` functions that choose between their clones by the CPU's level alone, no crypto tier and no wide … |
| `g_sk_seen` | :147373 | `__sk_needed` | Does a value of type `ty` reach such a handle, or a closure (whose captures its type does not name)? … |
| `g_skip_dead_block` | :5356 | `gen_block_expr`, `gen_cond` |  |
| `g_slicedrop_n` | :74460 | `emit_pending_slice_drops` | (Each emitted once: asked again — the drop glue walked to a fixpoint asks for more, a struct's slice field … |
| `g_slices_told` | :6266 | `__simd_slice_facts`, `flush_simd_deferred` | one of them says of its slices that they can be read (__simd_slice_facts) |
| `g_slot_names` | :4475 | `__main_run` | 1 under --slot-names: each binding's slot is named in a comment, `; nurl.slot %rN name line`, where --g … |
| `g_sm` | :1248 | `__pp_init` | the summaries, SM_W words a function (by its number); each set a place in g_sm_w, 0 the empty one |
| `g_sm_cur` | :1354 | (init only) | the summary record a call resolves to (eng_summary_of) |
| `g_sm_dyn` | :1305 | `eng_ready` | the name `dyn` (interned): boxing a value as a trait object |
| `g_sm_edges` | :1398 | `eng_check_module` | (function read * 2^20 + reader) → 1: the edges noted |
| `g_sm_inlchk` | :1308 | `core_note_panic_point`, `eng_ready` | the name `nurl_inline_check` (interned): a check codegen writes inline stands here (core_note_panic_point) |
| `g_sm_last_f` | :1393 | `eng_check_module`, `sm_note` | the summary sm_note noted last, and who read it (its stamp is set, where it notes a read: sm_note) |
| `g_sm_last_r` | :1397 | `eng_check_module`, `sm_note` |  |
| `g_sm_lend_at` | :1348 | `eng_check_fn` | (function, parameter) -> the line of a return that hands back what it lends of that parameter: a summary's … |
| `g_sm_memforget` | :1307 | `eng_ready` | the name `mem_forget` (interned): the core IR names the binding it gives up |
| `g_sm_memtake` | :1306 | `eng_ready` | the name `mem_take` (interned): a binding takes over what it read (g_eng_rawwalk) |
| `g_sm_rd_head` | :1407 | `eng_check_module` | per function: the first of the edges that read its summary + 1, 0 none (g_sm_readers: reader, next) |
| `g_sm_readers` | :1399 | `eng_check_module` | the edges, two words each: the function read, its reader |
| `g_sm_stamp` | :1392 | `eng_check_module` | per function: the last function that read its summary + 1 (so one check notes one edge once) |
| `g_sm_tmp` | :1250 | `__pp_init` |  |
| `g_sm_version` | :1370 | `eng_make_summary` | bumped when a walked function's summary changes |
| `g_sm_w` | :1249 | `__pp_init` | …their sets: a count, then the words in order |
| `g_snv_av` | :1040 | `__st_nextv`, `st_nextv` | …its value |
| `g_snv_ep` | :1041 | `__st_nextv`, `st_nextv` | …g_st_ep then |
| `g_snv_st` | :1038 | `__st_nextv`, `__st_set`, `st_nextv` | the state st_nextv answered last (st_nav): -1 none, or a value of it given since |
| `g_snv_v` | :1039 | `__st_nextv`, `st_nextv` | …the variable it answered |
| `g_source_snapshots` | :164519 | `__main_run`, `__source_snapshots` | Every source read (including deferred diagnostic excerpts and import replay) sees one snapshot of each file … |
| `g_sp_bsvh` | :171631 | `__sp_declare_fn`, `split_emit_module` | symtab: a function's index → its declaration's header as the byval pass writes it |
| `g_sp_bsvk` | :171630 | `split_emit_module` | i64[n]: 0 not yet asked, 1 declared as its `define` line, 2 from g_sp_bsvh (__sp_declare_fn) |
| `g_sp_buf` | :131367 | `__tb_pad` | The spaces that put the first token of a re-lexed template line at its SOURCE column (__tb_pad). Tokens are … |
| `g_sp_own` | :164202 | `__sp_own_free`, `__sp_own_set` | i64[n]: 1 a function of the program's own part, 2 one it has a copy of (__sp_own_set); 0 no such part |
| `g_sp_pin` | :171908 | `__sp_pin_free`, `__sp_pin_simd` | i64[n]: 1 when a simd function reaches the function |
| `g_sp_pq` | :171909 | `__sp_pin_free`, `__sp_pin_simd` | i64[n]: worklist of pinned-but-unscanned indices |
| `g_sp_pqn` | :171910 | `__sp_pin_at`, `__sp_pin_free`, `__sp_pin_simd` | worklist length |
| `g_split_callers` | :164230 | `__sp_find_callers`, `split_emit_module` | i64[n]: how many other functions name it (__sp_find_callers); 0 no such count |
| `g_split_cost` | :164208 | `__sp_find_cuts`, `split_emit_module` | i64[n + 1]: what a cut before each function costs (__sp_find_cuts) |
| `g_split_ext` | :164206 | `__sp_find_ext`, `split_emit_module` | i64[n]: 1 when another part than its own names the function (--whole-program) |
| `g_split_fh` | :164232 | `__sp_close`, `__sp_open` | FILE* of the part being written, as an integer |
| `g_split_fill` | :164203 | `split_emit_module` | i64[parts]: bytes assigned to each part so far |
| `g_split_max` | :164195 | `__main_run` | --split=N, the CEILING on the part count |
| `g_split_min` | :164197 | `__main_run` | --split-min=, the floor on a part's size |
| `g_split_n` | :164194 | `__dce_emit_module`, `__sp_compact`, `__sp_whole`, `split_emit_module` | parts requested; 0 = one module on stdout |
| `g_split_name` | :164199 | `__sp_open` | the part being written (for a write error) |
| `g_split_out` | :164198 | `__main_run` | --split-out= path prefix |
| `g_split_part` | :164201 | `split_emit_module` | i64[n]: which part each function went to |
| `g_split_rep` | :164204 | `split_emit_module` | i64[n]: 1 when a small function may be copied into other parts |
| `g_split_repmask` | :164205 | `split_emit_module` | i64[n]: bit k set when part k calls the small function (its copy goes there) |
| `g_split_size` | :164207 | `split_emit_module` | i64[n]: the bytes of its code (__sp_code_bytes) |
| `g_split_werr` | :164200 | `__sp_open`, `__sp_puts` | a write to it fell short |
| `g_sq` | :728 | `eng_sq_reset` | the sequences (this and the three below are nt_* tables), end to end: a length word, then the words (the id … |
| `g_sq_cap` | :730 | `__sq_intern`, `eng_sq_reset` |  |
| `g_sq_epoch` | :737 | `eng_sq_reset` | eng_sq_reset's count: a memo entry of an earlier one is stale |
| `g_sq_ht` | :731 | `__sq_ht_grow`, `eng_sq_reset` | id + 1 by the hash of the words, open addressing; 0 an empty slot |
| `g_sq_ht_cap` | :732 | `__sq_ht_grow`, `eng_sq_reset` | a power of two |
| `g_sq_ht_n` | :733 | `__sq_intern`, `eng_sq_reset` |  |
| `g_sq_memo` | :736 | `eng_sq_reset` | sq_union's answers, 4 words each: a + 1, b, the union, the reset it was made after; direct-mapped |
| `g_sq_n` | :729 | `__sq_intern`, `eng_sq_reset` |  |
| `g_sq_tmp` | :734 | `__sq_tmp_room` | where a sequence is put together before it is interned |
| `g_sq_tmp_cap` | :735 | `__sq_tmp_room` |  |
| `g_srcx_on` | :5963 | `gen_fn_decl_concrete` | Source expressions (srcx): where a view's value came from, as an expression the walk evaluates once every … |
| `g_st_ep` | :1032 | `__exit_trees_reset`, `__st_set`, `st_assign`, `st_clear_vars` +7 | counts the changes to which node holds what, in any state: a leaf found (g_sc_*) before the last is looked … |
| `g_st_flat` | :1025 | `__stn_init` | a state's words laid out flat (st_seq) |
| `g_st_free` | :1022 | `st_copy`, `st_new` | state vectors to use again |
| `g_st_ops` | :1043 | `__stn_eq`, `__stn_join`, `__stn_next_live`, `__stn_prev` +9 | the state words the engine copied, compared or walked past, for the compile (NURL_ENGOPS: a count that grows … |
| `g_stmt_bare_lit` | :13993 | `__gen_stmt_level` | g_stmt_bare_lit — set by gen_stmt to 1 when the statement it just parsed was a bare numeric/string LITERAL in … |
| `g_stmt_bare_value` | :14019 | `__gen_stmt_level` | g_stmt_bare_value — the literal flag's general sibling: set by gen_stmt to the statement's line when the … |
| `g_stmt_col` | :13802 | `__bck_fall_ret_record`, `__gen_match`, `__gen_stmt_level`, `gen_block_ret` +1 | g_stmt_col — column of the current statement's first token, captured alongside g_stmt_line. `die_stmt` … |
| `g_stmt_dead_col` | :14023 | `__gen_stmt_level` |  |
| `g_stmt_dead_line` | :14022 | `__gen_stmt_level` | Where the statement either flag speaks of starts. |
| `g_stmt_lex` | :13808 | `__gen_match`, `__gen_stmt_level`, `nurl_lex_free` | g_stmt_lex — the lexer that statement came from, so a check deep in codegen that has no lexer of its own … |
| `g_stmt_line` | :13795 | `__bck_fall_ret_record`, `__gen_match`, `__gen_stmt_level`, `gen_block_ret` +1 | g_stmt_line — source line of the statement gen_stmt is currently parsing. Read by gen_ident's "unexpected … |
| `g_stmt_line_done` | :90854 | `gen_stmt` | The line of the statement gen_stmt finished last: where what it discards is released (__udrop_release_tmp). |
| `g_stn_gen` | :1028 | `__exit_trees_reset` | counts the forgettings of the sequences (eng_sq_reset) |
| `g_stn_lm` | :1029 | `__stn_init` | per node, a bit a word, while g_stn_lmg says it is so: a leaf's values that are followed (__av_followed), an … |
| `g_stn_lmg` | :1030 | `__stn_init` | per node: the g_stn_gen its g_stn_lm was made in; -1 none |
| `g_stn_pool` | :1023 | `__stn_init` | tree node vectors to use again |
| `g_stn_rc` | :1024 | `__stn_init` | per node vector: how many states and inner nodes share it |
| `g_stn_sq` | :1026 | `__stn_init` | per leaf: the sequence of its words (st_seq), while g_stn_sqg says it is this function's |
| `g_stn_sqg` | :1027 | `__stn_init` | per leaf: the g_stn_gen its g_stn_sq was made in; -1 none |
| `g_stn_zero` | :1031 | `__stn_init` | a node of zeros, for the tests of a node's words against none |
| `g_str_idx` | :3086 | `emit_deferred_cstr`, `emit_str_global`, `gen_str_lit` |  |
| `g_str_syms` | :3087 | `__main_run`, `walk_release` | sym handle for string-literal metadata (never pushed/popped) |
| `g_strict_borrowck` | :3372 | `__main_run` | 1 when --strict-borrowck passed on the CLI |
| `g_struct_inst_syms` | :3138 | `__main_run` | dedupe marker — <mangled>__done → "1" once emitted |
| `g_struct_ll` | :6283 | `__main_run` | Every struct's LLVM field types, by IR name (`%` dropped), as its body lists them: what __ty_has_wide asks … |
| `g_struct_tmp` | :4162 | `__drop_discarded`, `__gen_closure_expr`, `gen_call_body`, `gen_fn_decl_concrete` | The struct temporary with owned fields most recently returned by a call, as `<value> <%Type> <owned-field … |
| `g_summaries_final` | :3485 | `mem_emit_arg_flags` | 1 once the module's functions are all compiled (mem_emit_arg_flags): __hown_dyn may memoize |
| `g_swk_n` | :5874 | `__swk_lower`, `gen_call_body` | the walks of a string marked in functions not emitted yet (`;swk`, __swk_lower) |
| `g_sx` | :6223 | `__sx_publish` |  |
| `g_sx_at` | :6222 | `__sx_publish` |  |
| `g_sx_cnt` | :1364 | `__sx_lookup`, `eng_prim`, `eng_prims_once` | eng_prim calls so far in this pass over eng_prims |
| `g_sx_ix` | :1361 | `sx_new` | a function's name (interned) → its summary record + 1, for the ones the engine does not walk (declared, … |
| `g_sx_mode` | :1363 | `__sx_lookup`, `eng_prims_once` | eng_prim: 0 reads its summary, 1 only notes the name (g_sx_pend), 2 reads only call g_sx_pick |
| `g_sx_n` | :6221 | `__sx_enter` |  |
| `g_sx_next` | :1366 | `eng_prims_once`, `sx_new` | the next record past the module's functions |
| `g_sx_none` | :1369 | `sx_new` | names with no summary at all (a set kept as a map) |
| `g_sx_one` | :1368 | `__sx_set` |  |
| `g_sx_pend` | :1362 | `eng_prims_once` | a declared summary's name (interned) → which eng_prim call in eng_prims declares it (1 the first), until it … |
| `g_sx_pick` | :1365 | `__sx_lookup` |  |
| `g_sx_tmp` | :1367 | `__sx_set` | __sx_set's vectors: the set's entries, and the words of one |
| `g_sx_virt` | :1371 | `sx_new` | a `dyn` method's virtual callee → the record of its impls' merged summaries + 1 … |
| `g_sx_virt_at` | :1372 | `sx_new` | …and the version it was merged at |
| `g_sxe_arc` | :4334 | `__ah_raise`, `__match_arc_mark`, `bck_arc_frozen_check`, `bck_borrow_begin` +4 | At the borrow walk: whether the value of the source expression being evaluated is a view of an Arc's payload … |
| `g_sxe_handover` | :93656 | `bck_ret_view_check` | …and whether the value is handed over (a return, bck_ret_view_check): an `s` that owns its buffer, handed … |
| `g_sxe_hctn` | :93672 | `__sx_elem_at`, `bck_sx_ev`, `bck_sx_held_sources` | …of a value known to be an owner of views (`%k` of an owner parameter, `mem_dup`'s operand, a `%K.H` row, a … |
| `g_sxe_held` | :93666 | `__sx_elem_at`, `bck_sx_ev`, `bck_sx_held_sources`, `bck_sx_held_view_sources` | …and whether it asks what a copy of the value holds (bck_sx_held_name): the views inside it, not the storage … |
| `g_sxe_hpaths` | :93676 | `bck_sx_hpaths` | …and whether __sx_hroots answers the leaves themselves, by their paths, leaving out what a call lends … |
| `g_sxe_inv_hit` | :6180 | `__bck_sxr_begin`, `bck_sx_name` | …and T once one was noted since __bck_sxr_begin began (nothing is written to g_bck on the rows that meet … |
| `g_sxe_inv_on` | :6177 | `__bck_sxr_begin` | 1 while __bck_sxr_begin evaluates a source expression: the released bindings (BCK_INVALID) it meets are … |
| `g_sxe_pos` | :93651 | `__sx_hroots`, `__sx_mut_roots`, `__sx_name_roots`, `__sx_nroots` +11 | The cursor of the evaluation in progress (bck_sx_sources), and whether it met something not modelled (`*`). |
| `g_sxe_rvn` | :93684 | `__rvsrc_add`, `bck_ret_view_check`, `bck_walk_seq` | …and the sources a callee's walk answered its result views only through their elements (`2`, __rv_ask) in the … |
| `g_sxe_rvtab` | :93685 | `__rvsrc_add`, `walk_release` |  |
| `g_sxe_unk` | :93652 | `__sx_mut_roots`, `bck_sx_arg_sources`, `bck_sx_elem_sources`, `bck_sx_ev` +4 |  |
| `g_sxe_vonly` | :93662 | `bck_sx_ev` | …and whether the leaf is an argument a callee stores (bck_sx_ev): only what a view points into, or the views … |
| `g_sxr_n` | :90968 | `__bck_sxr_note` | The lent arguments a call's walk reads where it runs: the arguments of `( two ( string_data s ) ( cz fs ) )` … |
| `g_sy` | :402 | `sy_take` | A symbol table or a lexer is known by a number: its place, in bytes, in one block that holds all of its kind. … |
| `g_sy_idle` | :404 | `sy_give`, `sy_take` |  |
| `g_sy_n` | :403 | `sy_take` |  |
| `g_sync_params_memo` | :87586 | `__fn_sync_params` |  |
| `g_syncrun_any` | :4345 | `__sync_req_params`, `resolve_send_checks` | Whether any parameter is run on several threads at once (`syncrun##`, resolve_send_checks): until one is, its … |
| `g_tail_inner` | :6364 | `gen_block_expr` | Is the binding the value block just made ends in (`__tail_ptr__`) its own? |
| `g_tail_reg` | :3092 | `__gen_closure_expr`, `emit_ret_value`, `gen_call_body`, `gen_fn_decl_concrete` | The register the last `tail call` put its result in (gen_call): a return of exactly that value keeps its own … |
| `g_target_x86` | :6322 | `__main_run` | Is the module for x86-64? The native default is the host's architecture, `--target=` names another, … |
| `g_tb_buf` | :131394 | `__tb_more` | A function body kept for later (a generic template, a lazily compiled function) is stored as its tokens' … |
| `g_tb_cap` | :131395 | `__tb_more` |  |
| `g_tb_top` | :131396 | `__tb_put`, `__tb_take`, `__tb_tok` |  |
| `g_text_fe` | :1404 | `eng_text_err` | --emit-core: the findings (g_fe_cur) of each function that writes a text, or hands one to what writes it … |
| `g_texts_n` | :995 | `clo_marker` | the markers of a text made so far in the module: none, nothing asked |
| `g_tf_body` | :171034 | `__types_first` | i64[n]: offset of its body (past ` = type `) |
| `g_tf_done` | :133701 | `__main_run` | main put the types first |
| `g_tf_en` | :171033 | `__types_first` | i64[n]: offset just past its newline |
| `g_tf_map` | :171036 | `__types_first` | symtab: type name → k |
| `g_tf_st` | :171032 | `__types_first` | i64[n]: offset of type line k |
| `g_tf_state` | :171035 | `__types_first` | i64[n]: 0 not yet written, 1 being written, 2 written |
| `g_thv_final` | :3533 | `__main_run` | …and its answers that are final: a named type's, asked once its layout and every layout it reaches are known … |
| `g_thv_memo` | :3532 | `__ty_holds_view` | __ty_holds_view's per-question memo of named types (2 in progress, 1 holds a view, 0 none); 0 between … |
| `g_thv_own` | :3531 | `__ty_own_view_p` | 1 while __ty_holds_view answers for a value's own storage: an Arc's or a shared cell's payload is no part of … |
| `g_thv_precise` | :3529 | `__gen_agg_lit_body`, `__held_fallback`, `__note_vcopy`, `__ret_may_hold_view` +6 | 1 while __ty_holds_view answers for a library handle by its type arguments |
| `g_thv_ring` | :3534 | `__ty_holds_view` | 1 once the question being answered met a type still in progress: what it answers from then on about a type … |
| `g_thv_unknown` | :3535 | `__thv_named`, `__ty_holds_view`, `__ty_may_hold_view` | 1 while the question being answered met a type whose layout is not known yet (its answer is then not kept in … |
| `g_tk` | :4387 | `__tk_enter` | Whether anything takes the value a block ends in, for each open block: two words, TK_NO, TK_YES or TK_ASK … |
| `g_tr_copied` | :10233 | `eng_transfer`, `ret_of_taken`, `stmt_ret` | what eng_transfer copied for a return: RS_COPY, RS_COPYIF, 0 |
| `g_tr_hand` | :10232 | `ret_local_hand`, `stmt_ret` | ret_local_hand handed a local over with what a call lent of it |
| `g_tr_selected` | :10229 | `eng_transfer`, `stmt_ret` | eng_transfer found a returned value to be, on some path, an owner of the frame's that holds something |
| `g_tr_sink_part` | :10231 | `eng_transfer`, `stmt_ret` | eng_transfer selected a payload out of a second name of a `sink` parameter |
| `g_tr_taken` | :10230 | `ret_of_taken` | the value handed back is, on some path, a parameter this function takes over |
| `g_trait_pending` | :3262 | `__main_run` | <Trait>__tparam → trait's generic type-var name (e.g. "T") <Trait>__defaults → space-separated method names … |
| `g_trait_syms` | :3248 | `__main_run` | Trait default implementations. |
| `g_trust_memo` | :86164 | `bck_trusted_file` | source path → `1` / `0`: bck_trusted_file's answer |
| `g_trust_roots` | :86165 | `bck_trusted_file` | the canonical stdlib root, ending in `/` and `\n` (none when it holds no core/vec.nu) |
| `g_try_col` | :1648 | `__gen_match`, `__try_arms` |  |
| `g_try_lex` | :1644 | `__gen_match`, `__try_arms`, `nurl_lex_free` | The arms of the `\` being compiled (__try_arms): their lexer, the type the function returns, and the `\` they … |
| `g_try_line` | :1647 | `__gen_match`, `__try_arms` |  |
| `g_try_out` | :1646 | `__gen_match`, `__try_arms` |  |
| `g_try_rt` | :1645 | `__try_arms` |  |
| `g_ts_all` | :144323 | `__may_hold_clo` | 1 while __may_hold_clo asks: every library handle's payload is followed, an Rc's and a Weak's too, as what a … |
| `g_ts_ix` | :879 | `eng_store_tshared` | a type + 3 → 2 if a value of it may hold a handle two threads share, 1 if not (eng_store_tshared) |
| `g_ts_seen` | :144319 | `__ts_walk` | The thread-shared nodes a value of type `ty` holds (`\|` list; `*` for a closure). (A question's walk: each … |
| `g_ts_taken` | :144324 | `__may_hold_clo` | …the types that walk took, interned (a wv; -1: not made yet) |
| `g_ts_unk` | :144325 | `__may_hold_clo`, `__ts_walk_r` | …1 once it met one whose answer may change: a library handle, whose state is registered as it is met, or a … |
| `g_ty_ix` | :884 | `__ep_init` | (type, path) → the type there + 3 (eng_ty_at) |
| `g_tyalign_unknown` | :6293 | `__ty_align`, `__ty_align_walk`, `gen_mem_align_at_most` | __ty_align's answers by LLVM type (`tyal##<type>` in g_impl_name_syms), kept only for a type whose every name … |
| `g_type_count` | :3343 | `__main_run`, `store_closure_type` | Count of closure types stored |
| `g_type_emit_base` | :3346 | `__main_run` | Next type index to emit |
| `g_type_layouts` | :4067 | `__main_run` | Type layout metadata precedes cleanup decisions; IR definitions retain their source ordering. This table owns … |
| `g_ud_flag_owned` | :75800 | `__mem_udrop_bind_flag`, `mem_udrop_flag_set` | Was the drop flag mem_udrop_flag_set wrote last set by a constant that says the binding owns its value? |
| `g_udargs_set` | :4308 | `__kw_call_facts`, `gen_call_body` | 1 while `__last_call_udargs__` holds the arguments of the call made last (gen_call), so the next call clears … |
| `g_udfn_memo` | :4301 | `__udrop_fns`, `walk_release` | __udrop_fns's answers, per lowered type (the bar list, `-` for none). |
| `g_udrop_noinit` | :3941 | `__gen_match`, `__mb_tmp_owner`, `gen_let_or_struct`, `mem_own_add_user_drop` | Set by a `:` binding just before registering its value: the binding rule stores the drop flag itself, so … |
| `g_udrop_tmpown` | :4017 | `__gen_match`, `__mb_tmp_owner`, `mem_own_add_user_drop` | Set by a call's temporary given an owner of its own (h233, h330) just before registering it: its journal … |
| `g_unc_bare` | :4370 | `__gen_match`, `gen_cond` | The expression made next is a bare `?` / `??` that is an arm of a join, not a block: whether its value is … |
| `g_unc_n` | :4367 | `__gen_closure_expr`, `__unc_add`, `gen_fn_decl_concrete` | Values of a `??` that leaves some scrutinee without an arm, not yet known to be used (`__unc_add`): how many, … |
| `g_unsafe_ask` | :5409 | `__unsafe_note`, `bck_check_raw_call`, `bck_raw_ok`, `gen_fn_decl_concrete` | 1 while the body of a function declared `unsafe` outside the standard library is compiled and nothing in it … |
| `g_unsafe_fns` | :5284 | `gen_trait_or_impl`, `scan_fn_sigs` | The functions declared `unsafe` (name → 1; 0 until the first one). |
| `g_unsafe_idle_n` | :5414 | `__unsafe_foreign`, `__unsafe_note` |  |
| `g_unsafe_need` | :5413 | `__unsafe_ask_of`, `__unsafe_foreign`, `__unsafe_needed`, `__unsafe_note` | The program's `unsafe` functions that were compiled, by name (a generic's instances by the generic's): … |
| `g_unsafe_report` | :5357 | `__main_run` |  |
| `g_unsafe_seen` | :5364 | `note_unsafe_item` | The report's lines so far, as keys - one asked twice is listed once - and under `` all of them, a line each. … |
| `g_unsync_want_td` | :87585 | `__unsync_round` | a handle went to a callee that drops: __unsync_close closes the drops with it |
| `g_unw_cn` | :6210 | `gen_call_body` | The callee gen_call_body resolved (`` for a closure value), and which call it was: the lexer and where the … |
| `g_unw_memo` | :1149 | `eng_check_fn` | per parameter, 2 words: the value and the ended loans eng_unw_note last read it with (the same twice: nothing … |
| `g_unw_rt` | :1150 | `__eng_unw` | a function with no body → whether it may start a panic + 1 (__eng_unw) |
| `g_unw_want` | :6213 | `gen_call` | …asked only of the call that starts at g_unw_want (one that may unwind; -1 none): gen_call sets it around its … |
| `g_unw_who` | :6219 | `gen_call`, `gen_call_body` |  |
| `g_unw_wlex` | :6220 | `gen_call_body` |  |
| `g_use_argxfer` | :3776 | `mem_emit_string_arg_transfers`, `mem_sink_str_arg` |  |
| `g_use_clear_if` | :3761 | `mem_udrop_flag_clear_if` | Whether this module calls the drop-flag helpers (emitted at module end). |
| `g_use_clo_cloneif` | :4135 | `__clo_tmp_settle`, `__gen_ret`, `mem_retclo_take_call` | Is __nurl_clo_cloneif used (emitted at module end)? |
| `g_use_clone_held` | :3780 | `gen_clone_for_type` | `nurl_vec_clone_held` called: its declaration (gen_clone_for_type) |
| `g_use_drop_range` | :3788 | `emit_pending_slice_drops`, `gen_mem_drop_range`, `gen_mem_move_drop` | A module that drops a range of elements (`mem_drop_range`), or a Vec whose elements may run a destructor of … |
| `g_use_hown` | :3777 | `emit_dyn_method_thunk`, `mem_capture_hown`, `mem_publish_hown` |  |
| `g_use_jdrop_rawstr` | :3794 | `mem_ret_guard_rawstr` | A fresh raw string result was journaled by its slot (mem_ret_guard_raw): `@__jdrop_rawstr`, its thunk, is … |
| `g_use_jslice` | :3791 | `mem_journal_push_slice_buf` | A slice that owns its elements was journaled with them (nurl_journal_push_slice): declared at module end. |
| `g_use_ownstr` | :562 | `__gen_ret`, `mem_clo_ret_own_str` | a return went through __nurl_ownstr (gen_ret) |
| `g_use_ownstr_if` | :563 | `__gen_ret`, `mem_ret_text_settle` | …or through __nurl_ownstr_if, its copy decided at module end (gen_ret) |
| `g_use_sinkstr` | :559 | `mem_sink_str_arg` | a call went through __nurl_sinkstr (mem_sink_str_arg) |
| `g_use_slot_take` | :3781 | `__emit_slot_take` |  |
| `g_use_taken_check` | :3764 | `__clo_gone_check`, `__clo_taken_check` | …and the taken-capture check (__clo_taken_check). |
| `g_use_vec_drop_dtor` | :3795 | `__vec_drop_fn` |  |
| `g_use_view_take` | :3762 | `__fs_viewers_take` | 1 once a field store asked a viewer to take the old value over (__fs_viewers_take): @__nurl_view_take is … |
| `g_user_drop_seen` | :1562 | `emit_dyn_drop_fn`, `scan_impl_decl` | 1 once the program declares a `% Drop` impl of its own (scan_impl_decl): until then no type has one, and the … |
| `g_ut_gen` | :5517 | `bck_unsafe_ctx` |  |
| `g_ut_res` | :5518 | `bck_unsafe_ctx` |  |
| `g_vabi_tab` | :6252 | `__dce_emit_module`, `__vabi_note` | The ordinary functions whose signature carries a wide value by value (__fn_vecsig, __vabi_sig), by IR name: a … |
| `g_val_at` | :3160 | `__gen_agg_lit_body`, `__gen_field_store_body`, `coerce_store_val`, `gen_assign` +1 |  |
| `g_vb_arm_pub` | :5813 | `__gen_match`, `gen_cond` | The next `?` / `??` is a bare arm of a join in a value block: it publishes what its arms lent for that join … |
| `g_vb_marks` | :4359 | `__vb_close`, `gen_fn_decl_concrete` |  |
| `g_vb_on` | :4357 | `gen_block_expr` | A value block's names end at its `}` (the helpers and the account are above gen_block_expr). |
| `g_vb_sd` | :4358 | `gen_block_expr` |  |
| `g_vcall` | :6284 | `__main_run` |  |
| `g_vcall_n` | :6285 | `__main_run`, `__vcall_thunk` |  |
| `g_vcall_site` | :6286 | `__vabi_wcall_line`, `__vcall_line` |  |
| `g_vctl_as` | :167678 | `__ir_write_function` | The line `F.ctl`'s body writes ahead of each branch into a loop, stating its blocks there (__vctl_assume); `` … |
| `g_vctl_seen` | :5312 | `gen_call_body`, `gen_fn_decl_concrete`, `mem_note_velem` | Set by a call to nurl_vctl_data; the let that binds its result marks the pointer `__velem` (its element … |
| `g_vis_file_gen` | :5516 | `vis_set_current_src_file` |  |
| `g_vis_inst_targs` | :4540 | `compute_generic_ret_ty`, `ensure_struct_instantiated` | The type arguments of the generic struct being instantiated (its field types are parsed in a pseudo-file); … |
| `g_vis_readback` | :4545 | `__libh_targ` | Nonzero while the compiler reads back a type it recorded itself (a library handle's type argument, … |
| `g_vis_syms` | :5270 | `__main_run` |  |
| `g_vk_assume_on` | :1550 | `__compile_pipeline`, `__vk_assumptions_check` | While the parked walks run (resolve_deferred_borrowck), a `dyn` impl whose walk has not answered yet is taken … |
| `g_vk_assumed` | :1551 | `__vk_assume_note`, `__vk_assume_reset`, `__vk_union_of` |  |
| `g_vk_assumptions` | :1552 | `__vk_assume_note`, `__vk_assumptions_check` | 1 once __clo_nodes_close has given every node its members: a node's answers are final |
| `g_void_insts` | :132123 | `__note_void_field`, `walk_release` | The instances of generic structs with such a field, `( Pair v i )`: each with the field's name. Refused where … |
| `g_void_reason` | :3161 | `__gen_match`, `__void_reason_clear`, `gen_cond` | why the last expression degraded to void (mixed-type |
| `g_vp_active` | :5721 | `gen_call_body` | …and the call whose arguments are being compiled now (0: none): a call nested in another's arguments keeps … |
| `g_vp_narrow` | :151201 | `__value_parts`, `__value_parts_request` | `g_vp_narrow`: one of them may be narrower than eight bytes, so there may be padding, and the table is … |
| `g_vp_seq` | :5718 | `gen_call_body` |  |
| `g_vp_tag` | :5717 | `gen_call_body` | The call whose own `vpass` rows are being stashed (0: none). Their line field is `LINE.SEQ` then: atoll reads … |
| `g_vw_as` | :1339 | `eng_sq_reset`, `et_viewed_as` | (those types, a type, how many steps) → 1 + where in it a view of one of them may be of (et_viewed_as) |
| `g_vw_at` | :1335 | `et_view_places` | …where they are, as they are found (et_view_places) |
| `g_vw_has` | :1334 | `eng_select` | (a type, a view type, how many steps) → how many parts of that type it has within them, + 1 (et_view_count) |
| `g_vw_opq` | :1340 | `eng_sq_reset`, `et_opaque_changes` | (a type, how many steps) → 1 + what a closure of unknown body may change in it (et_opaque_changes) |
| `g_vw_rooms` | :1338 | `eng_sq_reset`, `et_view_rooms` | …→ 1 + the types of the views it has room for (et_view_rooms) |
| `g_vw_wide` | :1336 | `__et_view_at`, `__paths_any` | a type with more than VIEW_PLACES_MAX of them was met: a place may end in EE_ANY |
| `g_walk_err_at` | :3649 | `walk_err_note` | the lines (`file:line`) a walk error was reported at: the engine's findings there are the same defect again … |
| `g_walk_owns` | :722 | `__main_run`, `resolve_owned_strings_kept`, `resolve_unw_refills` | 1: the fused walk makes its ownership refusals (own_die, bck_emit_error); 0 under --emit-core, where the IR's … |
| `g_walk_raw_only` | :3606 | `__main_run` | 1 (`--walk-raw-only`): g_bck_rec_off is set per function, rows recorded only in a body that may use raw … |
| `g_whole` | :3206 | `__main_run` | --whole-program: the module is compiled by itself to machine code and linked with objects that name nothing … |
| `g_whole_on` | :164189 | `__dce_emit_module`, `split_emit_module` | …and that is how it is being written |
| `g_wide_struct` | :6289 | `__note_struct_field`, `__udrop_regty` | Set once a struct field is itself a wide vector: from then on a type's name may stand for one (__ty_has_wide, … |
| `g_win_done` | :4146 | `__gen_closure_expr`, `bck_flush_moves`, `gen_call`, `gen_fn_decl_concrete` | Calls completed since the walk last recorded a statement's effects. |
| `g_wk_seen` | :1431 | `would_kill` | the places would_kill has asked, each with how many names it came by |
| `g_wl_n` | :130591 | `__wl_open` |  |
| `g_wl_syms` | :130590 | `__wl_open` | A list built in place: a scope of g_wl_syms whose one entry `l` grows in its own buffer, where a list rebuilt … |
| `g_word_sets` | :130553 | `sym_word_set` | The words of the value `base suffix` has in table `h` (a space-separated list: an enum's `__variants`) as a … |
| `g_wp_apart` | :164191 | `__dce_emit_module`, `split_emit_module` | …the function that is being written stays by itself (__wp_find_big) |
| `g_wp_big` | :170775 | `__dce_emit_module`, `__wp_find_big`, `split_emit_module` | i64[n]: 1 for each of those |
| `g_ws_syms` | :1374 | `eng_ready` |  |
| `g_xa_from` | :3405 | `__exit_ahead` |  |
| `g_xa_lex` | :3404 | `__exit_ahead` | Where no way out was found last, nor anything that may panic: from this position of that lexer to this. |
| `g_xa_to` | :3406 | `__exit_ahead` |  |
| `g_xd_in` | :170562 | `__ir_write_function` | main's marked text is being written |
| `g_xe_cuts` | :3412 | `__exit_ahead` | The closures that such a walk passed over, where each begins and ends. |
| `g_xe_groups` | :3415 | `__exit_ahead` | The brackets it went into and the closures, where each begins and ends, but for what is inside one that was … |
| `g_xe_known` | :3410 | `__exit_ahead` | The stretches of the source where it is known for a literal whether a way out follows, the nearest last: the … |
| `g_xl_cap` | :6232 | `bck_xl_room` |  |
| `g_xl_depth` | :6228 | `bck_xl_close`, `bck_xl_open`, `bck_xl_reset` | The frame depth and renames of the lexical scopes the borrow walk's rows are translated in … |
| `g_xl_nser` | :6233 | `bck_xl_open`, `bck_xl_reset` |  |
| `g_xl_op` | :6231 | `bck_xl_room` |  |
| `g_xl_ren` | :6229 | `bck_xl_declare_id`, `bck_xl_reset` |  |
| `g_xl_ss` | :6230 | `bck_xl_room` |  |
| `g_zdu_cut` | :1564 | `__zero_drops_user`, `__zero_drops_user_walk` | (__zero_drops_user: the walk now asked was cut short by its depth guard.) |
| `g_zq` | :5533 | `gen_call_body` | the call whose argument is being handed over: what empties a place waits for it (__zero_when_called) |
| `g_zq_seq` | :5536 | `gen_call_body` | calls so far; `zq##<n>` in g_impl_name_syms holds what waits for the n-th |

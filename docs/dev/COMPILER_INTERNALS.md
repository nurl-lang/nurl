# nurlc internals — the map of the fused walk and its global state

This is the document to read **before changing the compiler**. It states
how `compiler/nurlc.nu` is organised, which process-global tables exist,
who writes them, and which invariants keep the single fused pass honest.
The critique this answers (critic M2) was fair: the type rules live
inside the code generators, so without this map every change begins as
archaeology. The map is the pragmatic first step; a real AST/IR boundary
remains the long-term direction and is deliberately **not** attempted in
one leap — the bootstrap fixed point makes big-bang refactors expensive
and every incremental step here is gated (see §5).

## 1. Shape

`compiler/nurlc.nu` is **one self-contained file** (no `$`
imports — it defines its own string/symtab/lexer helpers so stage0 can
build it from `nurlc_lastgood.ll` with nothing but clang). Why it is not
split into modules of its own either:
[ADR 0003](../adr/0003-one-file-compiler.md). There is **no
AST**, and the one IR data structure, the core IR (below), is built beside
the walk; a default compile's ownership engine reads it, `--emit-core` prints it without running the engine, and `--walk-decides` builds none: parsing, type checking, borrow checking
and code generation are one recursive descent (`parse_program` →
`gen_stmt` / `gen_expr` / `gen_*`) that **emits LLVM IR text to stdout
as it walks** (`emit` = `nurl_print`). What crosses statement/function
boundaries is not a tree — it is the global state in §3.

Consequences to internalise before editing:

- A "type rule" usually lives at the `gen_*` site that lowers the
  construct, next to the IR it emits. Changing a rule = finding every
  gen-site that encodes it.
- Nothing can be re-walked. Anything needed *later* must be recorded in
  a table *now* (that is what most globals are).
- Output order is emission order. Deferred definitions (closures,
  generic instantiations, drop thunks, DWARF metadata) are queued in
  tables and flushed at safe points.

## 2. Pipeline

```
main()
 ├─ CLI flags → g_borrowck / g_strict_borrowck / g_dbg_enabled / g_lint …
 ├─ allocate ~20 sym tables (fresh per process; nothing survives runs)
 ├─ nurl_print_buf_start            — the whole module is emitted into
 │                                    one buffering frame, not straight
 │                                    to stdout (see dce_emit_module)
 ├─ scan_type_names      (prepass)  — struct/enum names → kind table
 ├─ scan_generic_structs (prepass)  — generic struct templates → tables
 ├─ scan_fn_sigs         (prepass)  — explicit fn/method signatures + trait
 │                                    contracts, follows `$` imports
 ├─ read_type_layouts              — declared fields and enum payload storage
 ├─ resolve_trait_impls            — verify associated bindings and register
 │                                    defaults against the complete trait table
 ├─ emit_header                     — module preamble, runtime declares
 ├─ verify_super_obligations       — require each implemented supertrait
 ├─ scan_dyn_types       (prepass)  — %Trait dyn-object vtables needed
 ├─ lazy_reach                      — library functions (stdlib/, deps/)
 │                                    nothing reaches are skipped by the
 │                                    walk below (off under --no-dce,
 │                                    --lint, -g; NURL_LAZY_TRACE)
 ├─ parse_program                   — THE fused walk (parse + typecheck
 │                                    + borrowck + memdrop + IR emit,
 │                                    one function at a time; deferred
 │                                    closures/generics flushed between
 │                                    top-level items)
 ├─ emit_pending_drop_graphs        — drop definitions after complete layouts
 ├─ resolve_sink_summaries           — fixed point of parameter consumption
 ├─ emit_sink_flags                 — static ownership decisions for LLVM
 ├─ resolve_pending_escapes         — replay escape checks parked on
 │                                    forward/generic calls
 ├─ dbg_flush                       — queued !DI* metadata (--g)
 ├─ lint_report_unused_*            — --lint reports
 ├─ exit non-zero if g_err_count / g_bck_errors
 └─ dce_emit_module                 — stop the buffer; write out the
                                      globals plus the functions `main`
                                      can reach (--no-dce: all of them)
```

The `scan_*` prepasses and deferred trait resolution exist so the fused walk
never needs a second look at the source: by the time `parse_program` runs,
every signature, type name, template and dyn-trait requirement is already in
a table.

The ordinary signature prepass records every `inout` parameter's position in
`g_fn_inout`, just as generic template registration does. Forward calls and
mutually recursive functions therefore use the same address ABI as calls after
a definition. Never infer that ABI from definition order.

Function identities in semantic tables remain source names. LLVM emission
uses `llvm_source_fn` for definitions and `llvm_call_fn` for references, after
the signature prepass has recorded source functions and external declarations.
Programs place ordinary functions in the `__nurl_fn.` namespace so names such
as `open` and `strlen` cannot collide with libc or acquire its optimizer
semantics. Explicit external declarations, `--keep` roots and no-main modules
retain their external ABI; the existing main wrapper remains unchanged.
Calls, function addresses, methods, deferred drop bodies and vtables must all
use this boundary. Diagnostics and DWARF keep readable source names.

The borrow-checker records a `defer` block as a registration, with a synthetic
arming slot in its existing ownership state. It skips the body on normal flow
and checks definitely armed bodies in reverse order at each return and normal
function exit. A consuming call in deferred cleanup must not mark its argument
moved at registration. As with conditional moves, the default checker does not
diagnose a cleanup whose arming state is uncertain after a branch join.
After each body, the checker revisits the newest armed site: nested cleanup
registered by that body runs before older defers. Code generation builds a
child cleanup chain against the previous top and restores the parent's entry
as the enclosing top; an unreached parent skips its entire child chain.

With `--check`, the complete fused walk and deferred checks still run; main
unwinds the output buffer without making the final module copy or invoking
DCE/splitting, then follows normal cleanup.

The frontend pipeline runs inside journalled recovery. Main owns its source,
codegen state and global tables outside that recovery extent and releases them
on both success and diagnostic failure. Lexers and scoped symbol tables are
also linked into the compilation context (`g_live_lexers`, `g_live_symtables`):
normal release unlinks an instance in constant time, and final cleanup drains
instances abandoned by a diagnostic. Per-declaration recovery restarts the IR
buffer after discarding incomplete output. Compiler error-path leak coverage
is still incomplete; the outstanding failures are recorded in
[`V1_HARDENING.md`](V1_HARDENING.md).

`dce_emit_module` is the only stage that looks at the emitted IR as
*text*. It indexes every `define … }` block, marks the ones reachable
from `main` (roots: `main`, plus anything named between blocks — a
`@__vt.…` vtable constant names its thunks at module scope), and prints
the live sub-sequence. Working on the finished text rather than a
source-level call graph is what keeps it indifferent to how a function
came to exist: closures, monomorphisations, drop glue and dyn thunks are
all just `@name` references by then. Normal output only drops unreachable
definitions. With `--sanitize-address`, `__ir_write_function` inserts the
ASan function attribute as each indexed range is written. The same boundary
writes split definitions, including replicas; it neither shifts the index
nor allocates another module buffer. Dropping something still referenced
surfaces as an undefined symbol at link time.

### What the emitted IR promises the optimiser

nurlc emits first-class aggregates (`%Point`, `%Shape`, `{ i1, T, E }`)
as SSA values, and LLVM is good at them along a straight line. Two shapes
it cannot see through, so nurlc does not emit them (AGORA-853;
`compiler/tests/agg_no_phi_ir.sh` holds both):

- **No `phi` that merges aggregates.** InstCombine folds an
  `extractvalue` into a phi only when it is the phi's one user, and an
  aggregate has a user per field: the tag of such a phi, or an option's
  flag, stays an `extractvalue` no jump threading or value propagation
  reads. A value join (`?`, `??`) of an aggregate type therefore goes
  through a slot of the frame — each arm stores before its `br`, the
  join loads after its phis (`__agg_slot_*`; gen_cond's `c_jslot`,
  gen_match's `m_jslot`) — and SROA + mem2reg give one scalar phi per
  field. A function or closure body whose result is an aggregate returns
  the same way: its `^` sites, the try's error exit and the fall-off
  value store into the result slot and branch to one exit block
  (`emit_ret_value`, `emit_agg_exit`, `__agg_ret__`), because several
  `ret %Agg` are merged by SimplifyCFG into exactly the phi this avoids.
  What "aggregate" means here is `__ll_is_agg`: more than one word. A
  String, a Vec, a library handle, a struct of one such field and an
  enum of bare tags are one word under another name, their phi folds,
  and they keep it.
- **No load of an immutable tag.** An enum variant is its place in the
  declaration, printed as that number (`<Variant>__tag`,
  `__variant_tag`; its `__global` mark is `=<tag>`, so reading one costs
  the lookup a global's read already made). There is no `@Variant`
  global: a load of a global is opaque until LTO internalises it — after
  the pre-link inliner and jump threading have run.

Three returns keep a `ret` of their own. A tail call's result
(`g_tail_reg`) has to stand beside the call for the recursion to become
a loop. The body's last statement, when no return before it took the
slot (`g_ret_top`, `g_ret_final`, `g_agg_ret_n`), is the only exit of a
body that has no other: it compiles to the IR it always did, with no
slot and no exit block. And anything that is no aggregate. The slot is
the function's result slot (`__ret_val__`, `__ret_slot`), the one a
return under a `;` defer already leaves its value in; a closure body,
which has no defers of its own, gets one from its first return that
needs it.

(A join one of whose arms returned keeps a phi of its one remaining
edge, which merges nothing and LLVM reads as its value. A temporary's
drop word carried past a `?`, `mem_join_drop_words`, is a phi of a
one-word handle beside its flag.)

A new emission site that merges values of a possibly-aggregate type takes
the slot (`__ll_is_agg` decides), never a hand-written `phi`.

### The core IR

The walk also builds, per function, the core IR of
[PROPOSAL_CORE_IR.md](PROPOSAL_CORE_IR.md): variables and statements in
evaluation order, every producer bound before its consumer
(`g_core_*`, the `core_*` functions). `--emit-core` prints it, and the
ownership engine reads it and decides (AGORA-877; `--walk-decides` leaves it to the walk). [CORE_IR.md](CORE_IR.md) says how it is built (an
operand stack `gen_expr` checks where it returns) and what a new
expression form owes it: a hook, or `compiler/tests/core_ir.sh` fails on
the `opaque` it leaves.

## 3. Global state — families and owners

Globals fall into the families below. The generated appendix (§6)
lists every one with its writers; this section is the mental model.
"Sym table" below = the compiler's own scoped string→string map
(`nurl_sym_new/def/get`, push/pop for scopes; `strdup` on both def and
get — returned values are owned copies).

| family | key globals | role & lifetime |
|---|---|---|
| input snapshots | `g_input_source`, `g_input_key`, `g_source_snapshots` | stdin overlay borrows main's live source/key; ordinary reads cache their first bytes by canonical path for this invocation; `compiler_read_source` returns owned copies to every replay/diagnostic reader, and main frees the cache |
| diagnostics | `g_err_count`, `g_diag_recover_active` | error count + multi-error recovery mode; whole run |
| codegen cursor | `g_str_idx`, `g_did_ret`, `g_ret_forbidden`, `g_in_match_arm`, `g_defer_count`, `g_stmt_line/col/bare_*` | per-statement/-function flags; must be reset on the boundaries that own them (grep their writers before trusting a reset) |
| **last-type channel** | `g_last_type_ptr` | the expression walk's implicit return value: every `gen_expr` sets it; the *caller* reads it. Signedness is carried **in the type string itself** (`u8`/`u16`/… stay distinct from `i8`/`i16`/… in this channel; readers use `ty_is_unsigned`, emission normalises via `nurl_llty`) — the former separate unsigned flag was removed in the A1 rework; see the comment at `nurl_set_last_type` |
| string literals | `g_str_syms`, `g_str_idx` | interned literal metadata, flushed as module constants |
| generics | `g_generic_syms`, `g_generic_struct_syms`, `g_struct_inst_syms` | stored templates (token streams) + emitted-instantiation dedupe; whole run |
| traits/impls | `g_trait_syms`, `g_impl_{ret,name,trait,pos}_syms` | method dispatch keys `method##llvm_type` → return type / mangle / owning trait / declaration site (coherence) |
| pending trait contracts | `g_trait_pending` | one record per source impl, effective source snapshots and per-file diagnostic cursors; resolved after `scan_fn_sigs`, snapshots/cursors released before body emission; seen keys dedupe import replay |
| dyn traits | `g_dyn_needed`, `g_dyn_flat_*`, `g_super_obligations` | accumulator strings (not tables): vtables to emit + supertrait proof obligations |
| closures | `g_closure_defs/types`, `g_func_count`, `g_type_count`, `g_*_emit_base` | deferred closure bodies/types; the `emit_base` watermarks make the between-items flush idempotent |
| result types | `g_res_type_syms` | `! T E` lowering metadata for try-propagation checking |
| borrow checker | `g_bck` (per-fn record list + `warnset` + `ml_*` lines), `g_bck_depth`, `g_bck_closure_depth`, `g_bck_errors` | statements are RECORDED during the walk, analysed at function end (`bck_analyze` → `bck_walk_seq` over a byte-per-binding lattice array; names are interned to dense ids at `bck_explode`, `rv_<id>` is the reverse map for diagnostics) |
| escape analysis | `g_fn_inout/sink/escapes/invoke_only/ret_param`, `g_pending_escape` | interprocedural summaries; `g_pending_escape` holds checks parked on forward/generic calls, replayed by `resolve_pending_escapes` |
| auto-drop | `mem_*` journal (function-local handles) + `g_auto_drop_strings` | owned-resource journal driving scope-exit frees |
| DWARF | `g_dbg_*` | metadata id allocator + queued `!DI*` blobs; only live under `--g` |
| lint | `g_lint*` | usage recording; only under `--lint` |
| core IR | `g_core_*` | the function being lowered: statement words, variables, places, the operand stack, the temporaries not yet released; the printed module. Built in a default compile, where the ownership engine reads it; idle (`g_core_on` 0) under `--walk-decides` or `--walk-rows-off` |
| visibility/modules | `g_vis_syms`, `g_pending_pub` | import graph + pub tracking for cross-file access checks |
| module emission | `g_dce_*`, `g_split_*`, `g_sanitize_address` | buffered module, live-function index, partitioning and ASan attribute policy; whole run, written at final emission |

Reset discipline: everything is initialised in `main()` and the process
compiles exactly one program — **there is no reuse between files**
except via `$` imports walked in the same run. If you add a global,
initialise it in `main()` next to its family and document the writer
set in the appendix (regenerate it — §6).

## 4. Memory discipline

Address ownership now has a compilation-owned dependency graph (`origin_*`).
Each binding has a stable node; assignments add edges, so a loop backedge does
not lose a dependency whose parameter origins are still unknown. Calls add
conditional edges gated by a callee's returned-root or consuming parameter.
A worklist propagates inline 64-bit sets with sparse overflow words for larger
arities. Lifted closure parameters and hidden capture inputs have their own
index domain. Root-buffer identity is separate from embedded-reference facts:
releasing a new closure environment does not release the objects it references.
The existing diagnostic implications and graph facts converge together before
emitting private argument-drop constants. LLVM folds those constants at normal
optimization levels. Graph nodes, edges and overflow words are released by the
compilation context on successful and rejected compilations.

Temporary consumers have no helper-name whitelist. Each argument's sink,
returned-address, embedded-reference and unverified-call facts decide whether
the caller may release it. An aggregate result does not itself retain its
inputs; a scalar result does not prove that it discarded their addresses.
Unknown foreign and indirect calls propagate retention through source wrappers
in the lifetime-only `g_fn_unverified` summary, independently of diagnostic
escape contracts.

Primitive effects are read from the actual emitted LLVM declarations. Pointer
parameters need `nocapture` and `nofree`; a `readonly` function may instead
return an alias, which is recorded in the address graph. Terminal calls such as
`nurl_panic` use the unwind journal and do not promise `nofree`. These attributes
use the [LLVM 15 contracts](https://releases.llvm.org/15.0.0/docs/LangRef.html#parameter-attributes).
The custom function attribute `"nurl.value-only"="1 3"` records zero-based scalar
argument positions whose audited primitive role is data, such as a length or
allocation size. An integer type alone grants no such contract: it can carry
an address. Source definitions do not inherit a same-named primitive's effects;
user FFI declarations remain unverified unless an actual primitive contract
applies. This metadata does not add source-language FFI syntax.

A mutable string initialized from a proved owned local receives its own copy,
so later assignments can release replacements and joins can preserve previous
values. Borrowed parameters, guarded results and opaque casts retain their
identity; the spelling `s` alone does not authorize copying an address as text.

The compiler used to allocate arena-style — temporaries were simply not
freed. As of 0.30.0 **the self-compile leaks nothing**, and
`tools/leakgate.sh` (CI, zero tolerance) is what holds that. The
invariant that made the arena era safe still holds and still must not
be broken:

- `nurl_str_slice` / `nurl_str_cat*` / `nurl_sym_get` **always return a
  fresh owned allocation**. Emitted auto-drop frees a string temp that
  is passed *directly as a call argument*, so returning a borrowed
  pointer (e.g. a suffix of the input) is a use-after-free / invalid
  free waiting to happen. This was measured, attempted and reverted —
  see the M1 commit; `nurl_llty`'s comment documents the same hazard.
- The way to save memory is still **algorithmic, at call sites**: walk
  strings by index instead of re-slicing remainders, through a pointer
  hoisted once and a length measured once (`: *u txt_p # *u txt`, then
  the compiler-local `( nurl_str_at txt_p n i )`, in an `unsafe`
  function; `__norm_int_lit` is the pattern). `nurl_str_get` in a loop
  re-measures the string from its start on every call, which is
  quadratic; nurlc warns when that string is a binding made outside the
  loop. Build outputs in one exact-size buffer instead of
  concat-accumulating.
- What the campaign changed is that a helper's result is now *collected*
  rather than abandoned, which is a property of its **ownership
  summary**. Three ways to lose it, all of which cost real memory
  before: returning `^ # s ( strdup … )` so the cast hides freshness
  from return-site inference (declare the function `__ret_owned`);
  losing a forward call's dynamic ownership proof before its consumer
  captures it; and a mixed join — a borrowed parameter on one arm, a
  tracked local on the other — which vetoes the marker for the whole
  function. If you add a string-returning helper, check `leakgate` before
  you check the clock.
- History (self-compile peak RSS): 13.6 GB → 366 MB (borrow-checker
  state-map rewrite) → 125 MB → 115.9 MB (lattice-array rewrite) →
  **18.5 MB** (ownership campaign) → 24 MB (the module buffer the
  dead-function pass needs). `tools/memgate.sh` (CI) keeps it from
  regressing; if the gate fires on your PR, instrument first —
  per-site counters over `nurl_str_slice`/`str_skip_word` call sites
  found the last one in two runs.

## 5. Changing the compiler safely

The ownership walk's dense state string also has a control-flow bottom value,
`!`, meaning no continuing path. `bck_walk_seq` produces it on a return and
stops that path. `bck_join_state` excludes it, so a release followed by return
cannot become a loop-carried move. Explicit conditional else edges and match
arm boundaries cover both bare expressions and brace blocks. Match ownership
remains isolated per arm to avoid conflating payload bindings; only all-arm
termination propagates to its caller.

1. `./check.sh compiler/nurlc.nu` — fast frontend syntax/type gate.
2. Build and self-compare: the OLD binary and your NEW binary must emit
   **byte-identical IR for the same source** unless your change is
   *supposed* to alter codegen (then goldens move and you explain why).
3. `./build.sh` — bootstrap fixed point (stage1 ≡ stage2) + the full
   golden corpus. Borrow-checker changes: the `borrow_*` goldens are
   the behavioural spec.
4. `./tools/memgate.sh` — the peak-RSS budget.
5. `./tools/dcegate.sh` — proves the dead-function pass still drops
   unreachable code AND still keeps the indirect routes (dyn vtable
   thunks, `% Drop`, closures, monomorphs). The corpus catches only the
   second half: a pass that kept everything would stay green.
6. `./tools/leakgate.sh` — the self-compile must leak nothing. Needs a
   `./build.sh --san --no-tests` first; zero tolerance, no budget.
7. Sanitizers run in CI (`build.sh --san` + `run_san_tests.sh`) — run
   locally when touching drop/ownership codegen.

## 6. Appendix — every global and its writers (generated)

Regenerate after adding/renaming globals:
`python3 tools/gen_globals_map.py` (rewrites this section in place).

| global | declared | written by | holds |
|---|---|---|---|
| `g_agg_arg_lend` | :4969 | `mem_arg_consumption` | 1 while the call argument being compiled is an aggregate literal its callee may hand back whole (gen_call); ge |
| `g_agg_fpfx_st` | :4643 | `__gen_field_store_body`, `__mb_slice_tmp_flag` | Where a struct literal generated now goes (gen_agg_lit's agg_fpfx): 0 bound by a name, 1 a path not known, 2 t |
| `g_agg_lit_lends` | :313 | `__mb_slice_tmp_flag`, `mem_udrop_alias_lend` |  |
| `g_agg_ret_n` | :2310 | `__csv_has`, `emit_ret_value`, `resolve_clone_hooks` | How the returns of the body being compiled reach its exit (emit_ret_value): how many stored an aggregate into  |
| `g_al_seen` | :913 | `eng_fn_begin` |  |
| `g_alias_tab` | :40484 | `__alias_tab` | The aliased imports' table (see __import_eff_src): the lexer reads a module's second spelling from it. 0 until |
| `g_alp_n` | :4538 | `__roots_have_param` |  |
| `g_alr_n` | :4531 | `__payload_of_frame` |  |
| `g_am_cond` | :2617 | `__sym_snapshot`, `resolve_clone_hooks` |  |
| `g_am_exited` | :2616 | `__rp_exit`, `resolve_clone_hooks` | For a raw string parameter the function may take over (its entry registration, __journal_sink_str_params): whe |
| `g_amv_cur` | :68599 | `amv_close`, `bck_is_heap_lty` | Phase 2: an immutable `: T b a` whose RHS is a bare identifier naming a non-parameter heap binding moves `a` — |
| `g_amv_src` | :68600 | `bck_is_heap_lty` |  |
| `g_arcp_any` | :3376 | `__arcp_note` | Whether any callee takes an Arc (`arcp##`, §6.5), and whether the function being compiled has handled one (gen |
| `g_arg_dyn_box` | :3053 | `gen_dyn_construct`, `mem_arg_consumption`, `mem_arg_temps` | An argument that is `( dyn Trait v )`: the box is a temporary of the call (mem_arg_temps); gen_dyn_construct s |
| `g_arg_ident_log` | :2492 | `__place_field_ok`, `mem_arg_consumption` | --strict-borrowck only: every binding NAME read while generating the current call argument, including reads ne |
| `g_arg_join_set` | :3089 | `mem_arg_consumption`, `mem_arg_temps` | Set when a `?` / `??` argument's ownership bit waits in `__argtmp_joinown__` for mem_arg_temps (agora #174): t |
| `g_arg_litown_set` | :3084 | `mem_arg_consumption`, `mem_arg_temps` | Set when a literal argument's owned fields wait in `__argtmp_litown__` for mem_arg_temps: the symbol is writte |
| `g_arg_slc_join` | :3101 | `mem_arg_consumption` |  |
| `g_arg_slc_set` | :3100 | `mem_arg_consumption` | …and that bit for the argument being collected, a `?` join's: set where its value is generated, read where its |
| `g_argtmp_inert` | :307 | `mem_arg_temps` |  |
| `g_argtmp_udrop_n` | :3393 | `mem_arg_temps`, `mem_drop_arg_temps` | How many call temporaries mem_arg_temps listed for a release swept as a `% Drop` call (`__argtmp_udrop__`) tha |
| `g_arm_call` | :4846 | `emit_or_chain`, `mem_arm_hown`, `mem_arm_hown0` | The call whose answer mem_arm_hown last handed back as the arm's bit (`callee`, a non-generic call's own `@.__ |
| `g_arm_fresh` | :4842 | `mem_arm_hown`, `mem_arm_hown0` |  |
| `g_arm_qval` | :4977 | `__sym_snapshot`, `emit_or_chain` | 1 from gen_match to the `?` / `??` that is an arm's whole value, in a match whose value is taken: that join's  |
| `g_arm_valu` | :4973 | `__sym_snapshot`, `emit_or_chain` | 1 while mem_arm_hown asks about an arm of a join whose value is taken (gen_cond's c_valu, gen_match's m_val):  |
| `g_at` | :137148 | `__ext_collects` | ── Which functions run inside a recover extent ───────────────── |
| `g_auto_drop_strings` | :4327 | `walk_release` | Phase 2B auto-drop-strings feature flag. Default ON. Compiler's own source uses patterns (strings stored via n |
| `g_av_all` | :912 | `eng_fn_begin` |  |
| `g_av_key` | :668 | `av_make` |  |
| `g_av_none` | :589 | `eng_fn_begin` |  |
| `g_bck` | :2580 | `walk_release` |  |
| `g_bck_ab_any` | :3424 | `bck_analyze`, `bck_borrow_begin`, `bck_walk_seq` | Whether any borrow of this function's walk is one of a payload (`ab_`). |
| `g_bck_ah_any` | :3428 | `__ah_mark`, `bck_analyze` | …and whether any owner of its walk holds views of one (`ah_`): a Vec, a map, a struct a payload view was store |
| `g_bck_ajn` | :3072 | `__bck_arm_join` | The value `?`s whose arms' stores are kept apart (agora #757, __bck_arm_join): a counter for their ids, and ho |
| `g_bck_ajp` | :3076 | `__bck_arm_join`, `__bck_flush_arm_joins`, `bck_fn_begin` |  |
| `g_bck_ans_union` | :213 | `__bck_rows` |  |
| `g_bck_bind_owns` | :65852 | `__blit_ok`, `__word_count`, `bck_flush_moves` | …and 1 while gen_let records a binding that owns its value — not one a call lent it (g_bck_rhs_lend), whose dr |
| `g_bck_bind_scalar` | :65838 | `bck_flush_moves` | Set by bck_record_binding for its row: 1 when the binding holds no heap value and no address (a scalar), so no |
| `g_bck_bind_sown` | :65869 | `__blit_ok`, `bck_flush_moves` | …and 1 when it is an `s` that owns the buffer it points at (field 5 `o`): a tracked owned string, every assign |
| `g_bck_bind_udrop` | :65845 | `bck_flush_moves` | …and 1 when an owner that may hold views (class 3) holds a value with a `% Drop` of the program's own that may |
| `g_bck_bind_wview` | :65840 | `bck_flush_moves` | …and 1 when that view owns nothing (field 5 `w`, bck_record_binding). |
| `g_bck_br_next` | :4739 | `bck_walk_seq` | What the borrow a borrow row begins is a copy of (bck_byte_root), handed to bck_borrow_begin; -1 for none know |
| `g_bck_brev_id` | :4743 | `bck_analyze`, `bck_br_event` | The binding whose `let` / `=` row the walk is in, and what it was a copy of before that row (bck_br_event): th |
| `g_bck_brev_prev` | :4745 | `bck_br_event`, `bck_br_set` | (-2: not read yet — read at the event's first mark, bck_br_set.) |
| `g_bck_brw_on` | :2650 | `bck_note_borrow`, `bck_note_moved_field`, `bck_record` | Whether bck_note_borrow puts a source expression (g_bck's `brwsx`) on the borrow row it records (field 8), for |
| `g_bck_bty_any` | :4610 | `bck_analyze`, `bck_bind_row` | …and some owner that may hold views was bound with its struct type known (`bty_`, __bck_field_owns). |
| `g_bck_bvr_any` | :4697 | `__bck_enders_note`, `bck_analyze` | 1 once a call's row of the function walked ended a binding (`bvr_`, __bck_enders_note): only then is there ano |
| `g_bck_bxf_any` | :4639 | `bck_analyze`, `bck_borrow_transfer`, `bck_walk_seq` | …and whether it has moved a borrow onto a field path (`bxf_`, bck_borrow_transfer's direct mode): its owner's  |
| `g_bck_cap_names` | :2514 | `__csv_has`, `bck_clear_cap_name`, `bck_fn_begin` | Names of `:`-bound closures in the CURRENT function whose capture list is non-empty — the allocation-free pre- |
| `g_bck_cap_via` | :2525 | `__bck_rows`, `__csv_has`, `bck_fn_begin`, `bck_opaque_param_run` | `<handle> <closure>` pairs for the current function: which closure binding made a captured handle reachable at |
| `g_bck_close` | :72127 | `bck_kill_stored_in_d` | The close marker of every open marker, found once per walk with a stack per bracket kind: the walk asks for th |
| `g_bck_closure_depth` | :2783 | `__csv_has` |  |
| `g_bck_cuo_any` | :5080 | `bck_analyze`, `bck_handle_match` | 1 once this walk recorded the owner of a `??` payload cursor (`cuo_`): bck_sx_name asks a name past its arm on |
| `g_bck_cuo_sweep` | :5082 | `bck_borrow_sweep` | 1 while a sweep goes on through a part's owner (bck_borrow_sweep). |
| `g_bck_cv_leaf` | :65891 | `bck_walk_seq` | Set while the walk asks what a value stored into a closure's capture views (bck_sx_name's `cv_` leaves; agora  |
| `g_bck_cw0` | :4675 | `bck_cursor_watch` |  |
| `g_bck_cw1` | :4676 | `bck_cursor_watch` |  |
| `g_bck_cw2` | :4677 | `bck_cursor_watch` |  |
| `g_bck_cw3` | :4678 | `bck_cursor_watch` |  |
| `g_bck_cwn` | :4674 | `bck_cursor_watch` | …and the ids a row may concern them through (bck_cursor_watch): up to four in `g_bck_cw0`…`g_bck_cw3` (`g_bck_ |
| `g_bck_dep_ret` | :5042 | `__ret_blk_exit_flush`, `bck_fn_begin` | (…and whether the function has any such return by dependencies — what bck_local_source asks of an owner a clos |
| `g_bck_depth` | :2589 | `__bck_arm_block`, `__csv_has`, `__ret_blk_exit_flush`, `bck_block_enter` +2 |  |
| `g_bck_dg` | :2586 | `bck_add`, `bck_add_word`, `bck_put` | A digest of g_bck's content, kept while a loop is walked (bck_put): the XOR of one hash per key and value, so  |
| `g_bck_dlx_line` | :2731 | `bck_join_giveback` |  |
| `g_bck_dlx_p` | :2730 | `bck_join_giveback` |  |
| `g_bck_dser` | :5142 | `bck_alias_step` |  |
| `g_bck_elx_any` | :4735 | `__bck_elx_note`, `bck_analyze` |  |
| `g_bck_end_elem` | :4694 | `__bck_cursor_views_end`, `bck_borrow_sweep0` | 1 while bck_view_end ends the views recorded of an owner for a buffer of one of its ELEMENTS moving (a view ta |
| `g_bck_end_eonly` | :4682 | `__bck_fe_moved_out`, `bck_borrow_sweep0`, `bck_cursor_edit` | Set while a borrow end comes from elements dropped or replaced (not the value itself): an owner holding a clos |
| `g_bck_end_fcx` | :4706 | `bck_borrow_sweep0` | …and the cursor of the `~` loop whose own element's buffer moves (`fcx_` of the element the change went throug |
| `g_bck_end_hc` | :5065 | `bck_borrow_sweep0` | 1 while a copy of an owner's own handle grown ends the views through its elements: a `~` loop's cursor over an |
| `g_bck_end_predefer` | :65863 | `bck_join_giveback` | While bck_end_post_defer ends what an exit releases before its defers: whether the caller's storage is left vi |
| `g_bck_end_thru` | :4702 | `bck_borrow_sweep0` | 1 while bck_borrow_end ends the borrows of an owner for a change made THROUGH a borrow of one of its elements  |
| `g_bck_end_views` | :209 | `bck_join_giveback` |  |
| `g_bck_end_wid` | :4708 | `bck_borrow_sweep0` | …and that borrow itself (bck_br_survives): -1 for none. |
| `g_bck_end_wroot` | :4686 | `__bck_fe_moved_out`, `bck_borrow_sweep0` | …and, when the elements changed through a borrow, what that borrow's bytes are a copy of (bck_byte_root): a bo |
| `g_bck_end_wroot_id` | :5077 | `bck_borrow_sweep0` | The binding a growth sweep went through, `wroot` (agora #580). |
| `g_bck_ending` | :65855 | `bck_join_giveback` | The ids a scope's end has released so far, as it releases them (bck_scope_drop): dropped already, not after wh |
| `g_bck_epy_any` | :4651 | `bck_handle_match` | A `??` arm's payload read in place out of a program enum's binding (`epy_` + owner: the payloads, bck_handle_m |
| `g_bck_err_note` | :65859 | `__bck_dlx_note`, `__bck_inv_src_read`, `bck_note_may_own`, `bck_walk_seq` | A sentence the next borrow-check error ends with (bck_emit_error): what the read it names is, where that is no |
| `g_bck_errors` | :2788 | `__ptr_stale_warn`, `__ptr_stale_warn_at`, `bck_note_may_own` |  |
| `g_bck_fdo_any` | :5062 | `__bck_fe_take_begin`, `__bck_fe_take_end`, `bck_analyze` | …and how many of those loops hold what they iterate now: g_bck's `fdo`, which no row of their bodies may read  |
| `g_bck_fdr_any` | :5059 | `__bck_fdr_add`, `bck_analyze` | Whether a `~` loop of that function moves its element out: the elements of those loops being walked are g_bck' |
| `g_bck_fe_live` | :4667 | `bck_analyze`, `bck_walk_seq` | …and how many `~` loops are being walked: only inside one can a borrow's end reach a loop's element (`feb_`, b |
| `g_bck_fep_any` | :4670 | `__fe_owner_note`, `bck_analyze` | …and whether one was filed under a path (`feoallp`, __fe_owner_note): the end of a binding holding that path e |
| `g_bck_fevar` | :2997 | `bck_block_enter`, `bck_fn_begin`, `gen_foreach` | A `~ x xs` loop's element binding is waiting for its body's block row (`pending_fevar` in g_bck names it). |
| `g_bck_fmv_any` | :5055 | `__bck_empties_mark`, `__bck_fe_take_end`, `__bck_unw_takes`, `bck_analyze` +2 | Whether a callee took a field path in the function being walked: its ids, one a word, are g_bck's `fmv`, asked |
| `g_bck_fn` | :211 | `__bck_answers`, `__bck_rows`, `__csv_has` |  |
| `g_bck_fq` | :4880 | `bck_walk_seq` | The order field readers were bound in, for bck_fview_take (agora #387). |
| `g_bck_fv_any` | :4882 | `bck_analyze`, `bck_walk_seq` | Was a field viewer (`fb_`) bound in this function at all? |
| `g_bck_gen` | :2722 | `bck_analyze` |  |
| `g_bck_has_borrow` | :70870 | `__bck_fe_cursor_bind`, `__fe_owner_note`, `bck_analyze`, `bck_borrow_begin` +2 | Set once a function records a borrow: only then does the walk compare states row by row to end borrows whose s |
| `g_bck_has_cursor` | :4625 | `bck_analyze`, `bck_handle_match` | …and whether it has bound a `??` arm's payload as a cursor over the option binding it matched (bck_handle_matc |
| `g_bck_has_cv` | :65892 | `bck_analyze`, `bck_walk_seq` |  |
| `g_bck_has_defers` | :2728 | `bck_analyze` |  |
| `g_bck_has_deps` | :4587 | `bck_analyze`, `bck_dep_add` | Whether this function's walk has recorded any view dependency (bck_dep_add), and statement `vpass` rows pendin |
| `g_bck_has_paths` | :70872 | `bck_alias_step`, `bck_analyze` | Set once a function interns a field path (`s.items`, bck_intern). |
| `g_bck_hc_any` | :4628 | `bck_analyze`, `bck_walk_seq` | …and whether it has marked a borrow a copy of an owner's own handle (`hc_`, bck_view_end_via): a `let` clears  |
| `g_bck_held_any` | :73022 | `__bck_seed_held`, `bck_analyze` | 1 once the function walked has a parameter's pseudo (__bck_seed_held): only then can a holder hold a copy of a |
| `g_bck_hn_any` | :73026 | `bck_analyze`, `bck_sx_handle_mark` | 1 once the function walked has a copy of an element's handle among its sources (`~^id`, bck_sx_handle_mark): o |
| `g_bck_ho_any` | :4632 | `bck_analyze`, `bck_xlate_row1` | …and whether codegen handed an owner's old value to a borrower for certain (`pendho` rows, bck_note_handover;  |
| `g_bck_hr_any` | :4648 | `__bck_hr_set`, `bck_analyze` | …and once a binding was marked a copy of another's handle or a part of one (`hr_`, __bck_hr_set): a `let` clea |
| `g_bck_inew` | :5143 | `bck_alias_step` |  |
| `g_bck_inn` | :2726 | `bck_alias_step`, `bck_analyze` | intern table — bumped per bck_analyze so entries from earlier functions read as misses without any table clear |
| `g_bck_inp_any` | :5094 | `bck_analyze` | …and whether it has an `inout` parameter (g_bck's `inp`, their ids): each exit hands those back to the caller  |
| `g_bck_iter_live` | :4997 | `__csv_has`, `bck_fn_begin`, `bck_iter_enter`, `bck_iter_exit` | 1 while the code being compiled sits in a `~` loop over a container (`iter_containers` in g_bck is not empty): |
| `g_bck_jgb_any` | :4645 | `bck_analyze`, `bck_walk_seq` | Set once a `:` binding of a `?` / `??` took an owner (bck_join_giveback). |
| `g_bck_let_jv` | :2647 | `__blit_ok` | …and whether that right-hand side was a join or a value block: a borrow of it is a copy of the handle an arm o |
| `g_bck_let_sx_last` | :2642 | `__blit_ok` | The last `let`'s right-hand source expression (g_bck_rhs_sx), kept past its row: a join it bound is followed b |
| `g_bck_loop_defers` | :2729 | `bck_analyze` |  |
| `g_bck_lpa_any` | :5075 | `bck_analyze`, `bck_take_plend` | 1 once a binding was bound to what a borrow lent (`lpa_`, agora #580). |
| `g_bck_match_sx` | :3430 | `bck_record`, `emit_or_chain` | The source expression of the call a `match` row matches (gen_match). |
| `g_bck_nch_any` | :72987 | `__src_mark_nc`, `bck_analyze` | …and whether any handle copy was marked one an owner cannot copy in (`nch_`, __src_mark_nc) — none: __src_drop |
| `g_bck_nosib` | :4617 | `bck_borrow_transfer` | …and whether bck_borrow_transfer is re-pointing a dependency this very row made at the value moved in (a value |
| `g_bck_nrows` | :70879 | `bck_kill_stored_in_d` |  |
| `g_bck_own_params` | :207 | `__bck_answers`, `__bck_rows`, `__csv_has` |  |
| `g_bck_ownerless` | :2720 | `__bck_flush_ppends`, `bck_stash_store`, `bck_take_owner_stores` |  |
| `g_bck_pbo_any` | :5091 | `bck_analyze`, `bck_borrow_sweep0` | 1 once a walk saw a field of a borrowed copy taken by its reader (`pbo_`, bck_fview_take): its write-back is o |
| `g_bck_pcap` | :70885 | `bck_alias_step` |  |
| `g_bck_pm_slot` | :43679 | `__strget_loop_warn` |  |
| `g_bck_pn` | :70884 | `bck_alias_step` |  |
| `g_bck_pr` | :70883 | `bck_alias_step` | Per id of the function analysed now: the binding it belongs to (itself unless a field path) and a path's spell |
| `g_bck_pvpass_n` | :4746 | `__vself_place`, `bck_flush_vpass`, `bck_side_lists_put`, `bck_side_lists_take` +6 |  |
| `g_bck_pvt_any` | :4653 | `__pvt_note` | (`pvt_<name>@<line>` → `pvar_<id>`: a program enum payload's variant, gen_match.) |
| `g_bck_quiet` | :212 | `__bck_hr_drop_owner`, `__bck_rows`, `resolve_unw_refills` |  |
| `g_bck_rcap` | :70880 | `bck_kill_stored_in_d` |  |
| `g_bck_rcf_any` | :4658 | `__bck_rcf_link`, `bck_analyze` | Some binding of this function is an `rc_clone` of another: their Rc is one value, a family (`rcr_` the family' |
| `g_bck_rcf_busy` | :4663 | `bck_dep_add` |  |
| `g_bck_rcix` | :3408 | `__dyn_impl_tys`, `walk_release` | g_bck_rcty by key — `name=`, `name~=`, `name+=` — each the bar list of what was noted under it (__bck_rc_note) |
| `g_bck_rcix_ok` | :3409 | `__bck_rows`, `__csv_has`, `__dyn_impl_tys`, `bck_fn_begin` |  |
| `g_bck_rcty` | :1014 | `__bck_rows`, `__csv_has`, `__udrop_fns`, `bck_fn_begin` | The bindings and field paths of the function being walked that hold an `Rc` handle, as `name=type` words (bck_ |
| `g_bck_rd_slot` | :43678 | `__strget_loop_warn` | Byte length of one of g_bck's statement lists (`reads`, `pmoves`) in O(1): g_bck is one flat scope that never  |
| `g_bck_rec_off` | :2743 | `resolve_clone_hooks`, `walk_release` | >0 while the borrow checker's capture hooks must not record. Used to be spelled `g_bck_closure_depth != 0`, wh |
| `g_bck_ret_dep` | :5038 | `__ret_blk_exit_flush`, `__skip_one_value` |  |
| `g_bck_ret_guard` | :2727 | `bck_join_giveback`, `bck_walk_seq` |  |
| `g_bck_ret_line` | :2732 | `bck_walk_seq` |  |
| `g_bck_ret_sx` | :5037 | `__ret_blk_exit_flush`, `__skip_one_value` | The source expression of a returned view (field 8 of its `ret` row), and 1 when it is an owner returned by nam |
| `g_bck_ret_whole` | :5051 | `__ret_blk_exit_flush`, `__skip_one_value` | The bare binding a `^` hands back whole (`^ h`, not `^ . h f`): the ret row's name field, so the walk can ask  |
| `g_bck_rhs_callee` | :65875 | `__blit_ok`, `__word_count` | The call a `let` / `assign` binds the result of (field 6 of its row): a lend the walk learns from the callee's |
| `g_bck_rhs_fview` | :4876 | `__mem_udrop_bind_flag` | A field viewer's path a binding bound from it inherits (agora #271). |
| `g_bck_rhs_lend` | :66807 | `__blit_ok`, `__word_count` | Set by a binding whose right-hand side is a call: the sources a borrow of its result has (bck_call_lend_srcs); |
| `g_bck_rhs_path` | :4874 | `__blit_ok`, `bck_note_borrow` | …and the path a binding's field-read right-hand side named (`: T n . h name` → `h.name`): what a borrow decide |
| `g_bck_rhs_sx` | :65878 | `__blit_ok`, `__word_count` | The source expression of a `let` / `assign`'s right-hand side (field 8 of a view's row, g_srcx_on): its source |
| `g_bck_rk` | :70878 | `bck_kill_stored_in_d` | …and each row's kind code (bck_kind_code). |
| `g_bck_rlen` | :70876 | `bck_kill_stored_in_d` |  |
| `g_bck_row_at` | :4594 | `bck_analyze`, `bck_walk_seq` | …and its index: whether a statement there runs on every path through the function — a row of the body's own se |
| `g_bck_row_ln` | :4590 | `bck_walk_seq` | The line of the row the walk is at, for a check that only one row's own events may make: bck_diag_self_view's. |
| `g_bck_rows` | :70875 | `bck_kill_stored_in_d` | The rows of the function being walked (bck_explode / bck_rec): copies and their lengths. |
| `g_bck_rows_ix` | :210 | `__bck_rows`, `bck_analyze` |  |
| `g_bck_rva_any` | :73016 | `__bck_rva_add`, `__bck_rva_set`, `bck_analyze` | Whether a binding of this function's walk was bound to such an answer (`rva_`). |
| `g_bck_rvs_any` | :4662 | `bck_ret_view_check` | Some walk has answered that its function hands back a value viewing its own fields (`.rel` in g_fn_rviews): on |
| `g_bck_sc` | :5148 | `__cursor_src_of` |  |
| `g_bck_sc_cap` | :5147 | `__cursor_src_of` |  |
| `g_bck_sc_n` | :5146 | `__cursor_src_of`, `bck_walk_seq` | The blocks the walk is in, innermost last (bck_scope_push): rows [lo, hi) of each, and whether it is a loop's  |
| `g_bck_sfo_any` | :4607 | `bck_analyze`, `bck_walk_seq` | Some store has put an owner into a field path whose id it knows (`sfo_`, bck_sx_name; agora #563). |
| `g_bck_stmt_line` | :70162 | `gen_stmt` | The line of the statement being compiled, innermost — kept apart from g_stmt_line, which the diagnostics ancho |
| `g_bck_sva_root` | :4604 | `bck_borrow_sweep0` | The call row being swept now (bck_borrow_sweep0: a `pendcall`, `pendkeep` or `pendfield` row): its argument's  |
| `g_bck_sva_wid` | :4618 | `bck_borrow_sweep0` |  |
| `g_bck_svr_any` | :4613 | `__bck_sv_carry`, `bck_analyze` | …and one put a value that views its own fields into a container's element (`svr_`, __bck_sv_carry / __bck_sv_i |
| `g_bck_sx_elix` | :4736 | `bck_sx_row_sweep` |  |
| `g_bck_sx_gen` | :2721 | `bck_walk_seq` |  |
| `g_bck_sx_wid` | :4714 | `bck_borrow_sweep`, `bck_sx_row_sweep` | While a row named by a source expression (`@sx`) is swept for one storage it is (bck_sx_row_sweep): that bindi |
| `g_bck_sxl_on` | :4729 | `bck_analyze`, `bck_xlate_row1` | …and whether the function walked has a pending row named by a source expression (`@sx`, set as its rows are tr |
| `g_bck_udrop_any` | :65848 | `bck_analyze`, `bck_kill_stored_in_d`, `bck_xlate_row1` | …and 1 once a row of the function being walked marks one (bck_xlate_row): only then does a return ask its drop |
| `g_bck_vbk_any` | :4723 | `bck_analyze`, `bck_view_bind` | 1 once a view of a binding's own block alone was bound (`vbk_`). |
| `g_bck_vex_any` | :4734 | `bck_analyze`, `bck_view_bind` | …and once a view of one element of a binding, by a number literal, was (`vex_`, `R:K`; the ids in `vexids`), a |
| `g_bck_view_reads` | :65871 | `bck_flush_moves` | What a view binding's right-hand side read (bck_record_binding). |
| `g_bck_vs_any` | :4597 | `__vk_note_self`, `__vk_note_self_panic`, `bck_analyze` | Whether this walk has noted a parameter left viewing its own storage (`vscand`, __vk_note_self; agora #584). |
| `g_bck_vs_pend` | :4622 | `__csv_has`, `__vself_place`, `bck_flush_moves` | …and whether a call's `sK` rows wait, unflushed, on the statement's lists (__vself_place): a `?`'s condition,  |
| `g_bck_watch` | :2588 | `bck_analyze`, `bck_loop` | Loops being walked, nesting included; g_bck_dg follows writes only while > 0. |
| `g_bcls_memo` | :4559 | `walk_release` | A binding class per LLVM type (bck_bind_class), and the trusted-file answer for the current source file (bck_u |
| `g_be_cap` | :39115 | `__sym_hash_n`, `body_ends_reset` |  |
| `g_be_n` | :39116 | `__sym_hash_n`, `body_ends_reset` |  |
| `g_be_tab` | :39114 | `__sym_hash_n`, `body_ends_reset` | The noted body ends of the interned texts (__body_end_known / _note): an open-addressed table of [text's addre |
| `g_blit_after` | :2949 | `__ret_blk_exit_flush` | Where a `^ k` of a bound literal (AGORA-1008, __blit_ok) resumes once the literal it hands back has been read  |
| `g_blk_depth` | :3441 | `__blk_enter` |  |
| `g_blk_froot` | :4770 | `gen_block_expr`, `mem_note_payload_part` |  |
| `g_blk_lets` | :3440 | `__blk_enter`, `__blk_tail_sx` | What the bindings declared in value-position blocks hold (h216): words `D:name=sx` (a `let` at block depth D), |
| `g_blk_scalar_let` | :3000 | `__blit_ok`, `gen_block_expr` | The `:` binding the next block initialises is a number or a flag (gen_let_or_struct → gen_block_expr, consumed |
| `g_blk_tail_eff` | :4773 | `gen_backslash_expr`, `gen_block_expr`, `gen_try_expr` | …and the first token of its tail statement, through a tail that is itself a block (`^ { … { … ( g x ) } }`: a  |
| `g_blk_tail_lit_col` | :11874 | `gen_block_expr`, `gen_block_ret` |  |
| `g_blk_tail_lit_line` | :11873 | `__sym_snapshot`, `emit_or_chain`, `gen_block_expr`, `gen_block_ret` +1 | g_blk_tail_lit_line/col — the dangling-literal exemption's escape hatch, closed. A bare literal as a value blo |
| `g_blk_val_depth` | :3442 | `__blk_enter` |  |
| `g_body_ends` | :40499 | `body_ends_reset` | Where each brace block ends: "<text identity> <offset of a '{'>" → the offset just past its matching '}'. Ever |
| `g_borrowck` | :2540 | `walk_release` | ── Borrow-checker state ───────────────────────────────────────── g_borrowck is 1 (ON) by default; `--no-borro |
| `g_bsv_big` | :109230 | `__bsv_prepare` |  |
| `g_bsv_ext` | :109229 | `__bsv_prepare` |  |
| `g_bsv_hash` | :109232 | `__bsv_prepare` |  |
| `g_bsv_leaf` | :109228 | `__bsv_prepare` |  |
| `g_bsv_nbig` | :109231 | `__bsv_prepare`, `__bsv_types` |  |
| `g_call_cp` | :208 | `walk_release` |  |
| `g_call_hold_set` | :991 | `gen_dyn_construct`, `mem_arg_consumption` |  |
| `g_call_jphi_set` | :3075 | `mem_arg_consumption`, `resolve_clone_hooks` | Whether the last call published a join argument's bindings (`__last_call_join_phi__`, gen_call), so the next o |
| `g_call_lend_roots` | :4542 | `gen_mem_dup`, `mem_arg_consumption` |  |
| `g_call_lroots` | :4530 | `mem_arg_consumption` | …and the same roster for the lend chain (__mem_payload_local_lend1): an argument that is itself a call that ma |
| `g_call_mo` | :657 | `eng_apply_call`, `eng_apply_call_do` |  |
| `g_call_mo_at` | :658 | `eng_apply_call`, `eng_apply_call_do` |  |
| `g_call_nest` | :196 | `__gen_call_nested` |  |
| `g_call_own_slc` | :37403 | `gen_mem_dup`, `mem_capture_hown`, `mem_clo_ret_own_slice`, `mem_clo_ret_own_slice_copy` +2 | The register (`%rN`, its N) of the own bit captured right after the last call, for a slice from a callee compi |
| `g_call_proots` | :4537 | `mem_arg_consumption` | …and the roster a return of the call reads for what this function lends back: an argument that is itself a cal |
| `g_call_retms_mine` | :2717 | `mem_arg_consumption` |  |
| `g_call_retms_set` | :2716 | `mem_arg_consumption` |  |
| `g_call_roots` | :4524 | `gen_mem_dup`, `mem_arg_consumption` | The call just generated, when one of its arguments was a field path (`. b items`): its arguments with that fie |
| `g_calls_total` | :3242 | `mem_arg_consumption` | …and every call completed so far, never reset: a call completed while a lent binding's own arguments were comp |
| `g_cap_outer` | :4925 | `__pderiv_cparams`, `resolve_clone_hooks`, `walk_release` | The enclosing binding's slot of each closure body capture slot made in the function compiling now (__pderiv_pu |
| `g_capty_f` | :874 | `eng_dtor_release` | While a closure's by-value captures are released (eng_dtor_release): the closure body whose captures `^k` are  |
| `g_capty_stk` | :878 | `eng_dtor_release` | …and, for nested environments, every closure being released: pairs of the path its captures sit under and its  |
| `g_cast_fresh_in` | :2767 | `__gen_cast_body`, `is_ptr_ty` |  |
| `g_cc_seen` | :117503 | `__cc_is_rc` | The edges of a value of type `ty`: each type the walk reaches is asked once — g_cc_seen, the set of those aske |
| `g_cedges` | :4958 | `walk_release` | The summary edges such a read conditions, per function (g_rpg_me_self): `B:k:c` the elements of parameter k dr |
| `g_cfx_any` | :100179 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_end` | :100176 | `__cfx_reset`, `__cfx_use_index` |  |
| `g_cfx_esc` | :100180 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_from` | :100178 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_hp` | :100175 | `__cfx_reset`, `__cfx_use_index` |  |
| `g_cfx_lex` | :100174 | `__cfx_reset`, `__cfx_use_index` | ── What the rest of a function names, for its closure literals ──────  __clo_bind_escapes and __clo_detach_mov |
| `g_cfx_spawn` | :100181 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_walked` | :100177 | `__cfx_reset`, `__cfx_use_index` |  |
| `g_cg_blk_depth` | :2593 | `bck_block_enter`, `bck_block_exit`, `emit_or_chain`, `gen_block_expr` | …and the same as code generation sees it, whether or not the borrow walk records (bck_block_enter / exit): an  |
| `g_chain_kept` | :500 | `run_defers` |  |
| `g_chain_on` | :498 | `run_defers` |  |
| `g_chain_scopes` | :499 | `run_defers` |  |
| `g_cj_depth` | :65882 | `__bck_hr_drop_owner`, `bck_analyze`, `bck_handle_cond`, `bck_handle_match` +1 | While a `?` / `??` join's arms are walked: how deep, and the borrow facts the arm walked now has changed, with |
| `g_cj_entry` | :65887 | `__bck_hr_drop_owner`, `bck_analyze`, `bck_handle_cond`, `bck_handle_match` +1 | …and the state the innermost such join started from, by address — the join's own `state`, alive while its arms |
| `g_cj_log` | :65883 | `__bck_hr_drop_owner`, `__cj_key_root`, `bck_analyze`, `bck_handle_cond` +2 |  |
| `g_clo_all_params` | :985 | `__csv_has` |  |
| `g_clo_assigned` | :2988 | `__csv_has` | The `: ~` scalars the closure being built assigns (simple_capture_analysis finds them; __gen_closure_expr publ |
| `g_clo_bind_name` | :3040 | `__blit_ok`, `__csv_has` |  |
| `g_clo_cap_set` | :2719 | `mem_arg_consumption` |  |
| `g_clo_caps_now` | :5001 | `__csv_has` | While a closure body is compiled: what it captured (g_clo_caps_now) and the calls it hands one of them — or a  |
| `g_clo_cla_list` | :996 | `__clo_node_ty` |  |
| `g_clo_closed` | :998 | `__clo_members_attr` |  |
| `g_clo_cond_off` | :5034 | `__clo_cond_off_note`, `__csv_has` | 1 once the body has given a new value to a handle local that reaches a capture under such a condition (__clo_c |
| `g_clo_cond_ser` | :5030 | `__clo_eff_cond_k` | The conditions a closure's change of a capture waits on, numbered: `clocond##<n>` of g_pending_impl (__clo_eff |
| `g_clo_copied_val` | :3217 | `mem_retclo_own_result` | …and the last value __clo_tmp_settle copied: a copy, no lend of where it was read from (gen_ret's ret_call_cop |
| `g_clo_cur` | :983 | `__csv_has` | A call through a closure value is a call of its summary node (agora #359, #403): `name__cloN`, whose members a |
| `g_clo_deriv` | :5009 | `__csv_has`, `__sx_bind_names` | In the closure body compiling now, its handle locals read out of a capture — an element (`: ( Vec String ) e ( |
| `g_clo_deriv_c` | :5015 | `__csv_has`, `__sx_bind_names` | …and those it reaches only where a call's source expression lends out of what it names — a callee no summary i |
| `g_clo_detach` | :3029 | `__csv_has`, `mem_arg_consumption` | Set by a call compiling a closure literal as the closure a thread or a fiber runs, or by a `:` binding of one  |
| `g_clo_detach_shared` | :3023 | `__csv_has` | The detached closure's captures taken by share (__clo_detach_moves); consumed by gen_closure_expr like the mov |
| `g_clo_eff_co` | :5027 | `__csv_has`, `bck_cap_via_of` | The effects (g_closure_effects' `~cap:callee:k` words) the body has through such a read only: `<effect>#c` per |
| `g_clo_eff_set` | :2714 | `__clo_ret_member_note`, `mem_arg_consumption` |  |
| `g_clo_fld_roots` | :3010 | `__csv_has` | The outer bindings the closure being built stores a FIELD of (`= . w f …`, `= . . h w f …`): captured by refer |
| `g_clo_hold_n` | :990 | `__bar_swap_sp`, `__indirect_members` |  |
| `g_clo_inl_list` | :997 | `mem_arg_consumption` |  |
| `g_clo_lend_set` | :2694 | `mem_arg_consumption` |  |
| `g_clo_lent_val` | :3214 | `mem_retclo_own_result` | …and the last such value kept lent at its call (`<register> <owned>`), which consumers do not clear: a binding |
| `g_clo_lpnode_list` | :995 | `__clo_cs_expr` |  |
| `g_clo_node_n` | :989 | `__clo_node_mint` |  |
| `g_clo_nodes` | :988 | `__clo_cs_expr`, `__clo_node_mint`, `__clo_node_ty`, `__clo_note_ret_effs` +4 |  |
| `g_clo_params` | :984 | `__csv_has` |  |
| `g_clo_pnode_list` | :994 | `__clo_cs_expr` |  |
| `g_clo_priv` | :662 | `eng_check_module` |  |
| `g_clo_read` | :3004 | `__csv_has` |  |
| `g_clo_ret_body` | :2969 | `__csv_has` | 1 while the body of a closure that is returned right here is compiled: its env owns its captures for every cal |
| `g_clo_ret_n` | :2718 | `__clo_ret_member_note` |  |
| `g_clo_rhs_at` | :3223 | `__blit_ok` | Where the right-hand side of the `:` binding being compiled starts (its `(`), or -1: a closure-returning call  |
| `g_clo_run_asg` | :2994 | `__csv_has`, `bck_opaque_param_run` | …and the bindings the closures its body runs give a new value by name (their `__closure_assigns`): running it  |
| `g_clo_scan_assigned` | :3001 | `__cs_outer` |  |
| `g_clo_scan_decl` | :3017 | `__clo_ctx_pop` | The names the type the scan just skipped declares: a `:` binding's, or a nested closure's parameters (__clo_sc |
| `g_clo_scan_fld_roots` | :3011 | `__cs_outer` |  |
| `g_clo_scan_read` | :3003 | `__cs_outer` | …and the outer bindings it reads (not only stores into): agora #358. |
| `g_clo_scan_structs` | :3014 | `__clo_ctx_pop`, `__cs_outer` | The closure body's own bindings of a plain struct type, as the capture scan meets them: a name after `. <one o |
| `g_clo_tk_body` | :2904 | `__csv_has` | 1 while the body of a closure whose env may mark a capture taken is compiled: a use of such a capture checks i |
| `g_clo_tmp` | :3204 | `mem_retclo_own_result` | The owned closure temporary most recently produced, as `<value> <env>` (docs/MEMORY.md §7.4): published by a c |
| `g_clo_tmp_own` | :3210 | `mem_retclo_own_result` | …and, for a temporary a callee may have LENT (mem_retclo_take_call: a closure read out of a parameter's contai |
| `g_clol_srcs` | :3247 | `__clolend_final` | …and the Vecs each lend of this function was read out of (`name k` pairs): one moved away or handed to a consu |
| `g_clolend_cur` | :3234 | `mem_arg_consumption` |  |
| `g_clolend_n` | :2687 | `mem_note_clo_bind_lend`, `mem_note_clo_lend` |  |
| `g_clolk_n` | :3233 | `mem_retclo_take_call` | A closure a callee lent (mem_retclo_take_call) stays lent in its `:` binding only while that binding is used a |
| `g_closure_consumed` | :2504 | `__clo_capture_gone`, `__csv_has`, `__sx_bind_names`, `bck_assign_alias` | Names a closure BODY consumed. bck_stash_move drops its records while inside a closure — the body's statements |
| `g_closure_defs` | :2526 | `walk_release` |  |
| `g_closure_effects` | :5002 | `__csv_has`, `bck_cap_via_of` |  |
| `g_closure_emit_base` | :2530 | `emit_closure_globals`, `walk_release` |  |
| `g_closure_types` | :2527 | `walk_release` |  |
| `g_coa_set` | :309 | `mem_own_lendback` |  |
| `g_cond_depth` | :2578 | `__sym_snapshot`, `gen_loop` | Nesting depth of "we are parsing an enclosing construct's CONDITION". The arity check above fires when a `{` f |
| `g_const_pred` | :4428 | `__sym_snapshot`, `gen_mem_cyclic`, `gen_mem_drop_runs_code`, `gen_mem_rc_nested` +3 | Set by a type predicate that is a constant of the instance being generated (`( mem_cyclic [T] )`, `( mem_drop_ |
| `g_core_acks` | :301 | `core_agg`, `core_closure_end`, `core_try` |  |
| `g_core_agg_ty` | :291 | `__mb_slice_tmp_flag` |  |
| `g_core_agg_var` | :292 | `__mb_slice_tmp_flag` |  |
| `g_core_asked` | :228 | `walk_release` |  |
| `g_core_asn_op` | :936 | `core_assign` |  |
| `g_core_bin_aty` | :234 | `core_expr_exit`, `gen_binary`, `gen_bitwise_binary` |  |
| `g_core_callee` | :284 | `__gen_call_nested`, `__mb_slice_tmp_flag`, `__ret_blk_exit_flush`, `core_call_begin` +2 |  |
| `g_core_callee_n` | :326 | `core_note_callee`, `core_print_unsafe` |  |
| `g_core_callee_seen` | :327 | `core_note_callee`, `walk_release` |  |
| `g_core_cast_sty` | :232 | `__gen_cast_body` |  |
| `g_core_code_n` | :264 | `__core_in`, `core_fn_begin`, `core_fn_end` |  |
| `g_core_depth` | :274 | `core_fn_begin`, `core_fn_end`, `core_foreach`, `core_foreach_end` +2 |  |
| `g_core_ffile` | :288 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_fflags` | :299 | `core_fn_begin`, `core_fn_end`, `core_note_panic_point`, `core_note_slice_check` +1 |  |
| `g_core_fline` | :279 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_flushed` | :357 | `core_print_unsafe` |  |
| `g_core_fn_n` | :328 | `core_note_fn`, `core_print_unsafe` |  |
| `g_core_fname` | :277 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_fname_memo` | :66157 | `bck_core_file_src` | The name a source file goes by in what a compile hands out about its files: the core IR's `fn` lines (file col |
| `g_core_fret` | :278 | `core_fn_begin`, `core_fn_end`, `core_fn_ret` |  |
| `g_core_ftmpl` | :300 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_guard_b` | :296 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_guard_d` | :295 | `core_guard` |  |
| `g_core_int_lit` | :304 | `gen_int_lit` |  |
| `g_core_kw_h` | :319 | `core_arg_how` |  |
| `g_core_kw_slots` | :320 | `core_arg_how` |  |
| `g_core_last_agg` | :305 | `core_agg` |  |
| `g_core_let_dup` | :937 | `__blit_ok`, `core_let` |  |
| `g_core_line` | :275 | `core_fn_begin`, `core_fn_end`, `core_line` |  |
| `g_core_lit_slot` | :302 | `gen_expr` |  |
| `g_core_lit_val` | :303 | `gen_expr` |  |
| `g_core_lite_c0` | :240 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_lite_calls` | :239 | `core_fn_begin` |  |
| `g_core_lite_ok` | :238 | `core_closure_begin`, `core_fn_begin`, `core_fn_end` |  |
| `g_core_live` | :237 | `core_fn_begin`, `core_fn_end`, `core_raw_use` |  |
| `g_core_match_op` | :293 | `core_match_arm` |  |
| `g_core_match_var` | :294 | `core_match_arm` |  |
| `g_core_mb_elem` | :289 | `__mb_slice_tmp_flag`, `__slice_buf_journal_if`, `core_store_elem` |  |
| `g_core_mb_reltmp` | :269 | `__mb_slice_tmp_flag`, `core_member` |  |
| `g_core_nl_addr` | :290 | `core_store_elem`, `gen_nested_lvalue_addr` |  |
| `g_core_nparam` | :287 | `core_fn_begin`, `core_fn_end`, `core_param` |  |
| `g_core_on` | :224 | `walk_release` | ── Core IR (docs/dev/PROPOSAL_CORE_IR.md §4.1, AGORA-858) ─────────── The statement language of formal/A2, bui |
| `g_core_opix` | :229 | `__core_o_opv`, `core_print_fn` |  |
| `g_core_os_n` | :267 | `__core_in`, `__core_w_ops`, `core_agg`, `core_discard` +8 |  |
| `g_core_out` | :280 | `core_defer_end`, `core_print_unsafe` |  |
| `g_core_out_cap` | :282 | `core_defer_end`, `core_print_unsafe` |  |
| `g_core_out_n` | :281 | `core_defer_end`, `core_print_unsafe` |  |
| `g_core_pann` | :230 | `__core_o_opv`, `core_print_fn` |  |
| `g_core_pend_base` | :322 | `__gen_call_nested` |  |
| `g_core_pend_n` | :321 | `__gen_call_nested`, `core_arg_read` |  |
| `g_core_pl_n` | :266 | `core_fn_begin`, `core_fn_end`, `core_place` |  |
| `g_core_quiet` | :227 | `walk_release` | 1 when --slot-names turned g_core_on on for its notes (AGORA-1195): the IR is built, and printed only where a  |
| `g_core_saved` | :276 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_serial` | :285 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_serial_next` | :286 | `core_fn_begin` |  |
| `g_core_slotget` | :940 | `core_call`, `mem_note_vec_get` |  |
| `g_core_strlit` | :306 | `core_arm_end`, `core_expr_exit` |  |
| `g_core_tmp_n` | :268 | `core_discard`, `core_fn_begin`, `core_fn_end`, `core_member` +1 |  |
| `g_core_ty_n` | :297 | `core_note_ty`, `core_print_unsafe` |  |
| `g_core_ty_seen` | :298 | `core_note_ty` |  |
| `g_core_unlowered` | :283 | `__core_gap` |  |
| `g_core_vals` | :233 | `walk_release` |  |
| `g_core_var_n` | :265 | `core_fn_begin`, `core_fn_end`, `core_var_new` |  |
| `g_core_vb` | :314 | `core_fn_begin`, `core_fn_end`, `core_vblock_begin`, `core_vblock_end` |  |
| `g_core_vb_tail` | :315 | `core_let`, `core_vblock_end` |  |
| `g_core_vb_tail_at` | :317 | `core_vblock_end` |  |
| `g_core_vb_tail_fs` | :318 | `core_vblock_end` |  |
| `g_core_vb_tail_t` | :316 | `core_vblock_end` |  |
| `g_core_virt_n` | :323 | `core_note_virt`, `core_print_unsafe` |  |
| `g_core_virt_seen` | :324 | `core_note_virt`, `walk_release` |  |
| `g_core_vstr` | :231 | `gen_str_lit` |  |
| `g_coverage_link_ir` | :3536 | `walk_release` |  |
| `g_coverage_meta_id` | :3543 | `dbg_flush` |  |
| `g_coverage_notes` | :3535 | `walk_release` |  |
| `g_coverage_prefix` | :3534 | `walk_release` |  |
| `g_cpu_dispatch` | :5216 | `walk_release` | Which wider ISA the `simd` prefix dispatches to. 1 = x86-64-v3 (AVX2 + BMI2 + FMA), 0 = no dispatch, emit the  |
| `g_crypto_defer` | :5174 | `walk_release` | Crypto-tier functions held back the same way (emit_fn_ir), and the ones among them that ask to be inlined (`in |
| `g_crypto_defer_n` | :5175 | `__emit_fn_ir`, `flush_simd_deferred`, `walk_release` |  |
| `g_crypto_fns` | :5164 | `walk_release` | Functions whose own IR uses a hardware crypto primitive, by IR name (emit_fn_ir) — what a deferred `simd` func |
| `g_crypto_inl` | :5176 | `walk_release` |  |
| `g_crypto_target` | :5226 | `walk_release` | Which hardware crypto tiers the module is built for: 1 x86-64 (AES-NI + PCLMULQDQ, and the VAES ones), 2 AArch |
| `g_cs_ix` | :362 | `__core_in` |  |
| `g_cs_tab` | :361 | `__core_in` |  |
| `g_cur_lent_local` | :4636 | `__mb_slice_tmp_flag`, `gen_field_rhs` | 1 while mem_note_kept hands on a `: ~` cursor over a parameter that its store copied wherever it was the param |
| `g_cur_params` | :4935 | `resolve_clone_hooks` |  |
| `g_cur_rc` | :3330 | `resolve_clone_hooks` | …and whether a parameter of the function compiling now reaches an Rc (__fn_rc_param, set with g_cur_params): o |
| `g_cur_ret_llty` | :188 | `resolve_clone_hooks` | LLVM return type of the function whose body is currently being generated. Diagnostics-only: gen_field_store co |
| `g_dbg_blob_syms` | :3546 | `dbg_init` | module-flag id we might add later |
| `g_dbg_cu_id` | :3549 | `dbg_init` |  |
| `g_dbg_current_file_id` | :3578 | `resolve_clone_hooks` | defining path for the mono being emitted (the mono's lexer filename is the synthetic `<generic …>`). Set/resto |
| `g_dbg_current_loc` | :3552 | `__csv_has`, `__gen_stmt_level`, `dbg_synth_begin`, `dbg_synth_end` +5 | (0 outside any function) |
| `g_dbg_current_subprogram` | :3550 | `__csv_has`, `dbg_synth_begin`, `dbg_synth_end`, `resolve_clone_hooks` |  |
| `g_dbg_enabled` | :3527 | `walk_release` | ── DWARF debug-info state ─────────────────────────────────────── All zero/empty when --g is OFF; emit helpers |
| `g_dbg_file_id` | :3548 | `dbg_init` | flushed at end-of-module by dbg_flush |
| `g_dbg_file_syms` | :3567 | `dbg_init`, `walk_release` | uses this instead of `nurl_lex_line` for the !DISubprogram source line. Set by emit_one_instantiation so per-m |
| `g_dbg_next_id` | :3544 | `dbg_alloc_id` |  |
| `g_dbg_override_file` | :3572 | `gen_fn_decl_or_lazy`, `gen_import_decl` | every source file gets its own !DIFile and a subprogram debug-attributes to the file that DEFINES it (imports, |
| `g_dbg_override_line` | :3561 | `gen_fn_decl_or_lazy`, `gen_import_decl` | the type for every local until Phase 6 lays down per-LLVM-type DIBasicType entries indexed by `vt`. |
| `g_dbg_placeholder_ty` | :3557 | `dbg_init` | dbg_init and reused for every fn. Phase 6 will replace with per-fn signature types. |
| `g_dbg_subroutine_ty` | :3554 | `dbg_init` | emit_dbg_eol then omits `, !dbg !N`) |
| `g_dbg_type_syms` | :3612 | `dbg_init` |  |
| `g_dce` | :133305 | `walk_release` |  |
| `g_dce_at` | :133430 | `__sp_parts`, `dce_unw_resolve` |  |
| `g_dce_defer_jrnl` | :133426 | `__sp_parts` | 1 while the reachability scan defers a journal push's thunk edge (__dce_scan, __dce_journal_edges). |
| `g_dce_end` | :133420 | `__dce_index_of`, `dce_unw_resolve` |  |
| `g_dce_idb` | :133433 | `__sp_parts`, `dce_unw_resolve` |  |
| `g_dce_jat` | :133427 | `__dce_index_of` |  |
| `g_dce_jcap` | :133429 | `__dce_index_of` |  |
| `g_dce_jn` | :133428 | `__dce_index_of` |  |
| `g_dce_keep` | :133316 | `walk_release` | `--keep=a,b,c` — extra DCE roots.  The pass's root set is `main` plus whatever module-scope constants name. Th |
| `g_dce_live` | :133421 | `__sp_parts`, `dce_unw_resolve` |  |
| `g_dce_map` | :133431 | `__sp_parts`, `dce_unw_resolve` |  |
| `g_dce_mod` | :133368 | `__sp_extern`, `__sp_parts`, `__vctl_assume`, `walk_release` | The module text, as an integer cast of a BORROWED `s`. Deliberately not a `: ~ s` global: a mutable string glo |
| `g_dce_mod_len` | :133369 | `__sp_extern`, `__sp_parts`, `__vctl_assume`, `walk_release` |  |
| `g_dce_qn` | :133423 | `__dce_ident_byte`, `__sp_parts` |  |
| `g_dce_queue` | :133422 | `__sp_parts`, `dce_unw_resolve` |  |
| `g_dce_start` | :133419 | `__dce_index_of`, `dce_unw_resolve` |  |
| `g_dd_aside` | :923 | `stmt_assign` |  |
| `g_dd_n` | :921 | `__dd_add`, `__dd_flush`, `__dd_keep_held` |  |
| `g_dd_new` | :920 | `__dd_add` |  |
| `g_dead_arm` | :4417 | `__ice_report`, `__sym_snapshot` | `--unsafe-report`: what the program asks to be trusted (outside the standard library), one `file:line what` pe |
| `g_dead_payload` | :93905 | `__gen_cast_body`, `__mb_slice_tmp_flag` | Set while the payload of a None literal is generated, when that payload is a cast (gen_agg_lit): the one cast  |
| `g_defer_body_depth` | :3048 | `gen_defer` | …and how many `;` defer bodies enclose the code being generated: an owner bound there may never be bound at al |
| `g_defer_count` | :2356 | `gen_defer`, `resolve_clone_hooks` |  |
| `g_deferred_bck` | :3292 | `nurlc_print_help`, `walk_release` | Functions whose borrow-check walk is parked until the whole module has compiled (see borrowck_fn_end). `n` is  |
| `g_deriv_gen` | :5020 | `__pd_holds_storage`, `__pderiv_cnote`, `__pderiv_cparams`, `__pderiv_params` +1 | A count of what the derivations above and a function's (g_pderiv, its `#pdc:` reads, g_pd_put) have grown by:  |
| `g_dfr_line` | :838 | `run_defers` |  |
| `g_dfs_n` | :214 | `bck_defer_fn` |  |
| `g_diag_ctx` | :164 | `dyn_sig_parts`, `emit_lit_check`, `gen_import_decl`, `scan_method_signature` +2 | Diagnostic context suffix, appended to every die/warn message while non-empty. Set (and saved/restored — insta |
| `g_diag_cur_id` | :178 | `__diag_frame_id`, `gen_import_decl` |  |
| `g_diag_frame_n` | :179 | `__diag_frame_id` |  |
| `g_diag_inst_args` | :176 | `gen_import_decl` |  |
| `g_diag_notes` | :175 | `gen_import_decl` | …and what an instantiation adds after the diagnostic itself (agora #751): `g_diag_notes` holds the note of the |
| `g_diag_parent` | :177 | `gen_import_decl` |  |
| `g_diag_recover_active` | :142 | `__ice_report`, `walk_release` |  |
| `g_did_ret` | :2300 | `__close_dead_block`, `__csv_has`, `__handle_unreachable_stmt`, `__ret_blk_exit_flush` +9 |  |
| `g_dkeep_bind` | :2660 | `__csv_has`, `__gen_stmt_level`, `resolve_clone_hooks` |  |
| `g_dkr_any` | :2661 | `mem_dkeep_rebind`, `mem_dkeep_rebind_known`, `resolve_clone_hooks` |  |
| `g_dkr_n` | :2662 | `__dkr_expand`, `__dkr_expand_closure`, `__dkr_expand_slice` |  |
| `g_dloop` | :2658 | `__csv_has`, `__dloop_close`, `__dloop_open`, `resolve_clone_hooks` |  |
| `g_dloop_exit` | :2659 | `__dexit_top`, `__dloop_close`, `__dloop_open` |  |
| `g_dmrv_memo` | :115598 | `__drop_may_read_view` | Does dropping a value of `ty` run a destructor that may read a view — a value somewhere inside it (as __holds_ |
| `g_drain_n` | :4785 | `mem_drain_deferred` | How many function exits have emitted the deferred-drop list (mem_drain_deferred) so far: a slot parked after o |
| `g_drc_memo` | :115712 | `__drop_runs_code` | May dropping a value of `ty` run code of the program's own — and so panic? A `% Drop` impl anywhere inside it; |
| `g_drop_base` | :4902 | `walk_release` | Which parameters each safe function may drop or replace the elements of (bck_callee_drops_elems): witnessed wh |
| `g_drop_edges` | :4904 | `walk_release` |  |
| `g_drop_gen` | :2629 | `__coherence_register`, `__vec_drop_fn`, `emit_dyn_drop_fn` |  |
| `g_drop_glue_on` | :195 | `__csv_has`, `gen_dyn_construct`, `resolve_clone_hooks` | 1 while g_drop_glue_ty names a type: an int the hot paths can test first (a member read, a call argument; agor |
| `g_drop_glue_ty` | :192 | `__csv_has`, `gen_dyn_construct`, `resolve_clone_hooks` | The LLVM type of the value a `% Drop` impl's `drop` is being compiled for (`%R`), or `` — while set, every exi |
| `g_dt_fn` | :833 | `eng_select` |  |
| `g_dt_reach` | :834 | `eng_select` |  |
| `g_dup_nest` | :197 | `__gen_expr_level`, `gen_mem_dup` |  |
| `g_dyn_box_reg` | :3061 | `__blit_ok`, `gen_dyn_construct` | The register number (`%r<N>`) of the `( dyn Trait v )` box that the right-hand side being bound made, or -1. T |
| `g_dyn_dtout` | :2466 | `dyn_method_slot` | dyn_method_decltrait's result rides a global too: its callers sit ABOVE its definition, so an owned return wou |
| `g_dyn_flat_out` | :2460 | `__dyn_flat_reset` | Scratch accumulators for dyn_flat_methods (a NURL fn returns one value, so the recursive supertrait walk threa |
| `g_dyn_flat_seen` | :2461 | `__dyn_flat_reset` |  |
| `g_dyn_needed` | :2457 | `__dyn_unslug` | Dynamic trait objects (`%Trait`, docs/spec.md §4.9). Space-separated set of trait names that appear as a `%Tra |
| `g_ec` | :391 | `__eng_calls_in`, `__eng_unw_own`, `eng_callees`, `eng_open` |  |
| `g_ec_f` | :393 | `eng_callees`, `eng_open` |  |
| `g_ec_line` | :850 | `eng_link` |  |
| `g_ec_link` | :396 | `eng_link` |  |
| `g_ec_n` | :392 | `__eng_calls_in`, `__eng_unw_own`, `eng_callees`, `eng_open` |  |
| `g_ec_next` | :895 | `eng_link` |  |
| `g_ec_pb` | :395 | `eng_callees`, `eng_open` |  |
| `g_ec_vb` | :394 | `eng_callees`, `eng_open` |  |
| `g_ee` | :483 | `__ep_init` |  |
| `g_ee_ix` | :484 | `__ep_init` |  |
| `g_ef` | :358 | `im_put` |  |
| `g_ef_calls` | :371 | `im_put` |  |
| `g_ef_cl` | :372 | `im_put` |  |
| `g_ef_cn` | :373 | `im_put` |  |
| `g_ef_code` | :360 | `eng_release`, `im_put` |  |
| `g_ef_code_n` | :368 | `eng_release`, `im_put` | (g_ef_code, g_ef_vars and g_ef_pl hold two words in each of theirs - every word of the IR a small index, a str |
| `g_ef_count` | :894 | `im_put` |  |
| `g_ef_ix` | :374 | `im_put` |  |
| `g_ef_n` | :359 | `im_put` |  |
| `g_ef_pl` | :364 | `eng_release`, `im_put` |  |
| `g_ef_pl_n` | :370 | `eng_release`, `im_put` |  |
| `g_ef_vars` | :363 | `eng_release`, `im_put` |  |
| `g_ef_vars_n` | :369 | `eng_release`, `im_put` |  |
| `g_eff_const` | :524 | `stmt_assign` |  |
| `g_eff_edit` | :908 | `eng_apply_call_do` |  |
| `g_eff_ix` | :902 | `eng_effect`, `eng_fn_begin` |  |
| `g_eff_keep` | :870 | `take_payload` | Loans an effect leaves alive (a sequence; 0 none): what a value taken whole out of its place holds of itself,  |
| `g_eff_rc_memo` | :2682 | `__eff_rc_note` |  |
| `g_eff_scalar_pl` | :901 | `stmt_assign` |  |
| `g_ek_arg` | :560 | `clo_opaque_run`, `closure_arg_effects`, `eng_apply_call_do`, `eng_effect_as` +2 |  |
| `g_ek_ctx` | :558 | `clo_opaque_run`, `closure_arg_effects`, `eng_apply_call_do`, `eng_cop_release` +3 |  |
| `g_ek_fn` | :559 | `eng_apply_call_do`, `eng_fn_begin` |  |
| `g_ek_line` | :562 | `eng_cop_release`, `eng_effect_as` |  |
| `g_ek_top` | :561 | `eng_call_mo`, `eng_cop_release`, `eng_effect`, `eng_fn_begin` |  |
| `g_el` | :518 | `eng_fn_read` |  |
| `g_el_cap` | :905 | `eng_fn_read` |  |
| `g_el_deep` | :910 | `eng_fn_begin` |  |
| `g_el_depth` | :532 | `el_arm_begin`, `el_close`, `el_round_begin`, `eng_fn_begin` |  |
| `g_el_end` | :530 | `eng_fn_begin` |  |
| `g_el_first` | :897 | `eng_fn_begin` |  |
| `g_el_hand` | :521 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_el_idx` | :899 | `eng_fn_read` |  |
| `g_el_ix` | :519 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_el_key` | :529 | `eng_fn_read` |  |
| `g_el_loops` | :547 | `eng_fn_begin` |  |
| `g_el_ndeep` | :911 | `el_add_deep`, `eng_fn_begin` |  |
| `g_el_newidx` | :900 | `el_twin`, `eng_effect`, `eng_loan_ix`, `eng_loan_revive` +1 |  |
| `g_el_next` | :898 | `eng_fn_begin` |  |
| `g_el_rawf` | :520 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_el_rely` | :906 | `eng_fn_read` |  |
| `g_el_shared` | :909 | `eng_fn_begin` |  |
| `g_el_sib` | :523 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_el_undo` | :531 | `eng_fn_begin` |  |
| `g_elemdrop_n` | :56703 | `emit_pending_elem_drops` | (Each emitted once: a slice drop emitted later in the module-end walk asks for more, g_elemdrop_n.) |
| `g_eng_ans` | :2757 | `walk_release` | 1 (`--engine-answers`): the engine runs before the module-end answers are written, and writes `@.__nurl_sink`  |
| `g_eng_dbg` | :482 | `walk_release` |  |
| `g_eng_decide` | :355 | `walk_release` |  |
| `g_eng_dtor_unw` | :814 | `__eng_dtor_unw_init`, `eng_select` |  |
| `g_eng_nref` | :356 | `eng_main` |  |
| `g_eng_on` | :352 | `core_print_unsafe`, `walk_release` |  |
| `g_eng_rawwalk` | :354 | `walk_release` |  |
| `g_eng_skip` | :864 | `eng_skip_why`, `eng_skip_why_s` |  |
| `g_eng_syms` | :397 | `eng_main` |  |
| `g_env_join_views` | :2957 | `__csv_has` | The captures of the closure literal being built that its env only views although it is returned right here: in |
| `g_env_moved` | :3020 | `__csv_has` | …and, for one that a thread or a fiber will run, the captures it takes over from bindings the function no long |
| `g_env_nfields` | :2965 | `gen_env_struct_type` | The number of fields of the env struct type gen_env_struct_type built last. |
| `g_env_owns_handles` | :2935 | `__csv_has` | Set around a returned closure literal's env generation (1): its String / Vec / owning-struct captures move int |
| `g_env_released` | :2972 | `__csv_has` | …and, for a closure that releases some captures itself, which (their env field is not dropped again). |
| `g_env_shared` | :3025 | `__csv_has` | …and the same set while that closure's env is built and described. |
| `g_env_tk_p` | :2962 | `__csv_has` | The field of the env being built that holds one `i1` per capture, set when the body takes that capture over (` |
| `g_ep` | :485 | `__ep_init` |  |
| `g_ep_ix` | :486 | `__ep_init` |  |
| `g_ep_tmp` | :487 | `__ep_init` |  |
| `g_epl_n` | :4989 | `emit_enum_payload_bind`, `emit_or_chain`, `resolve_clone_hooks` | Payload bindings of an enum (`__enum_pl`) in the function being compiled: while 0, nothing asks whether a valu |
| `g_err_count` | :141 | `__diag_abort`, `err_pos` |  |
| `g_et` | :398 | `__et_names` |  |
| `g_et_ee` | :497 | `__et_enum_elem` |  |
| `g_et_fx` | :401 | `__et_names` |  |
| `g_et_ix` | :400 | `__et_names` |  |
| `g_et_low` | :406 | `__et_in_seen`, `__et_low_close`, `__et_low_open` |  |
| `g_et_names` | :407 | `__et_names` |  |
| `g_et_seen` | :404 | `__et_names` |  |
| `g_et_seen_base` | :405 | `__et_ask`, `__et_asked` |  |
| `g_et_vo` | :402 | `__et_names` |  |
| `g_et_vx` | :403 | `__et_names` |  |
| `g_et_w` | :399 | `__et_names` |  |
| `g_etake_n` | :4985 | `mem_enum_take_note`, `resolve_clone_hooks` | Payload bindings of an enum the function being compiled owns (mem_enum_take_note): while 0, nothing asks wheth |
| `g_etn_Arc` | :427 | `__et_names` |  |
| `g_etn_Box` | :424 | `__et_names` |  |
| `g_etn_Channel` | :429 | `__et_names` |  |
| `g_etn_Deque` | :432 | `__et_names` |  |
| `g_etn_F` | :436 | `__et_names` |  |
| `g_etn_Locked` | :430 | `__et_names` |  |
| `g_etn_Rc` | :426 | `__et_names` |  |
| `g_etn_RwLocked` | :431 | `__et_names` |  |
| `g_etn_Set` | :433 | `__et_names` |  |
| `g_etn_Shared` | :428 | `__et_names` |  |
| `g_etn_Slice` | :425 | `__et_names` |  |
| `g_etn_String` | :422 | `__et_names` |  |
| `g_etn_T` | :435 | `__et_names` |  |
| `g_etn_Vec` | :423 | `__et_names` |  |
| `g_etn_double` | :410 | `__et_names` |  |
| `g_etn_empty` | :413 | `__et_names` |  |
| `g_etn_float` | :411 | `__et_names` |  |
| `g_etn_i1` | :409 | `__et_names` |  |
| `g_etn_i16` | :416 | `__et_names` |  |
| `g_etn_i32` | :417 | `__et_names` |  |
| `g_etn_i64` | :408 | `__et_names` |  |
| `g_etn_i8` | :414 | `__et_names` |  |
| `g_etn_i8p` | :421 | `__et_names` |  |
| `g_etn_star` | :434 | `__et_names` |  |
| `g_etn_u16` | :418 | `__et_names` |  |
| `g_etn_u32` | :419 | `__et_names` |  |
| `g_etn_u64` | :420 | `__et_names` |  |
| `g_etn_u8` | :415 | `__et_names` |  |
| `g_etn_void` | :412 | `__et_names` |  |
| `g_ewl_memo` | :502 | `eng_main`, `eng_walk_lends` |  |
| `g_ext` | :137145 | `__ext_collects` |  |
| `g_ext_glob` | :137153 | `__ext_collects` |  |
| `g_ext_mlen` | :137154 | `__ext_collects` |  |
| `g_ext_q` | :137149 | `__ext_collects` |  |
| `g_ext_qn` | :137150 | `__ext_collects`, `__mp_query` |  |
| `g_ext_sig` | :137152 | `__ext_collects`, `__ext_types` |  |
| `g_f_alias_over` | :926 | `__av_note_alias`, `eng_fn_begin` |  |
| `g_f_aliased` | :914 | `eng_fn_begin` |  |
| `g_f_gone_at` | :915 | `eng_fn_begin`, `st_gone_add` |  |
| `g_f_held_at` | :917 | `__note_held`, `eng_fn_begin` |  |
| `g_f_ix` | :904 | `eng_fn_begin`, `eng_loan_ix`, `eng_loan_sm_ix` |  |
| `g_f_links` | :925 | `eng_fn_begin` |  |
| `g_f_ncap` | :508 | `eng_fn_read` |  |
| `g_f_nv` | :510 | `eng_fn_read` |  |
| `g_f_pbd` | :586 | `eng_apply_call_do`, `eng_fn_begin` |  |
| `g_f_readers` | :918 | `eng_fn_begin` |  |
| `g_f_readers_over` | :924 | `__note_readers`, `eng_fn_begin` |  |
| `g_f_readers_wvs` | :919 | `eng_fn_begin` |  |
| `g_f_ret` | :509 | `eng_fn_read` |  |
| `g_f_took` | :916 | `eng_apply_call`, `eng_fn_begin` |  |
| `g_f_unw_h` | :669 | `eng_check_fn`, `unw_any_holder` |  |
| `g_fc_callee` | :728 | `eng_apply_call_do` |  |
| `g_fc_cap_n` | :642 | `el_cap_add`, `eng_check_fn`, `eng_fn_begin` |  |
| `g_fc_dbefore` | :828 | `eng_check_fn` |  |
| `g_fc_decl` | :812 | `eng_select` |  |
| `g_fc_defers` | :837 | `eng_check_fn` |  |
| `g_fc_dfe` | :829 | `eng_check_fn` |  |
| `g_fc_dirty` | :891 | `eng_check_module` |  |
| `g_fc_dtor` | :832 | `eng_check_fn` |  |
| `g_fc_dvars` | :827 | `eng_check_fn` |  |
| `g_fc_errs` | :603 | (init only) |  |
| `g_fc_exits` | :842 | `eng_check_fn` |  |
| `g_fc_explain` | :534 | `eng_check_module` |  |
| `g_fc_final` | :602 | `eng_check_fn`, `stmt_foreach`, `stmt_loop` |  |
| `g_fc_first` | :844 | (init only) |  |
| `g_fc_first_stmt` | :851 | `eng_check_fn` |  |
| `g_fc_in_make` | :885 | `eng_check_fn` |  |
| `g_fc_line` | :605 | `eng_check_fn`, `eng_stmt` |  |
| `g_fc_loophead` | :880 | `eng_check_fn` |  |
| `g_fc_loopmemo` | :879 | `eng_check_fn` |  |
| `g_fc_loops` | :843 | `eng_check_fn` |  |
| `g_fc_moved_own` | :653 | `eng_check_fn`, `move_out`, `stmt_assign` |  |
| `g_fc_moved_vid` | :652 | `closure_takes_over`, `eng_apply_call_do`, `eng_check_fn`, `eng_reroot` +5 |  |
| `g_fc_mv_want` | :535 | `eng_check_module`, `eng_gone_msg`, `eng_moved_at` |  |
| `g_fc_order` | :866 | `eng_select` |  |
| `g_fc_priv` | :660 | `eng_fn_begin` |  |
| `g_fc_priv_src` | :661 | `eng_fn_begin` |  |
| `g_fc_pself` | :683 | `eng_check_fn` |  |
| `g_fc_reading` | :882 | `eng_check_module` |  |
| `g_fc_ret_changed` | :647 | `eng_check_fn`, `eng_effect`, `ret_watch_selected`, `stmt_ret` |  |
| `g_fc_ret_fresh` | :650 | `eng_check_fn`, `stmt_ret` |  |
| `g_fc_ret_pself` | :682 | `eng_check_fn`, `eng_rmoves_ret`, `eng_transfer` |  |
| `g_fc_ret_sel` | :648 | `stmt_ret` |  |
| `g_fc_ret_watch` | :646 | `eng_check_fn`, `stmt_ret` |  |
| `g_fc_ret_ws` | :649 | `ret_watch_selected` |  |
| `g_fc_rets` | :841 | `eng_check_fn` |  |
| `g_fc_rets_ln` | :839 | `eng_check_fn` |  |
| `g_fc_selfread` | :886 | `eng_check_fn`, `sm_word` |  |
| `g_fc_tails` | :659 | `eng_fn_begin` |  |
| `g_fc_trusted` | :810 | `eng_select` |  |
| `g_fc_twice` | :651 | `eng_check_fn`, `stmt_ret` |  |
| `g_fc_unsup` | :604 | `eng_check_fn`, `eng_lowerable`, `eng_unsup`, `eng_unsup_s` |  |
| `g_fc_unw` | :813 | `eng_select` |  |
| `g_fc_virt_used` | :887 | `eng_check_fn`, `eng_virt` |  |
| `g_fc_walked` | :811 | `eng_select` |  |
| `g_fc_walking` | :645 | `el_twin`, `eng_check_fn`, `eng_loan_swap`, `stmt_foreach` |  |
| `g_fc_wb_pairs` | :643 | `eng_check_fn`, `eng_cursor_handover` |  |
| `g_fc_wbs` | :644 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_fc_weak` | :867 | `eng_apply_call_do`, `eng_check_fn`, `run_closures`, `stmt_assign` |  |
| `g_fe` | :892 | `eng_check_module` |  |
| `g_fe_cur` | :893 | `eng_check_module` |  |
| `g_fe_outside` | :831 | `eng_check_fn`, `run_defers` |  |
| `g_fe_rawonly` | :353 | `eng_check_module` |  |
| `g_fe_reading` | :614 | `eng_check_fn` |  |
| `g_fe_walking` | :830 | `eng_check_fn` |  |
| `g_ff_any` | :2637 | `mem_ff_slot`, `resolve_clone_hooks` |  |
| `g_ff_gen` | :2636 | `resolve_clone_hooks` |  |
| `g_ff_mark` | :2663 | `mem_emit_gated_drop`, `mem_udrop_take_old` |  |
| `g_ffi_host_imports` | :2547 | `walk_release` | g_ffi_host_imports is 1 when `--ffi-host-imports` is passed: external `&`-FFI libraries are then satisfied by  |
| `g_ffx_n` | :2664 | `__ffx_expand` |  |
| `g_fn_arcseen` | :3410 | `mem_arg_consumption`, `resolve_clone_hooks` |  |
| `g_fn_bfpath` | :5073 | `__own_sink_str_params`, `bck_note_borrow` | 1 once this function has a binding that reads a field it may take over (`: b . h buf`, `__bfpath`): what a sin |
| `g_fn_cloparams` | :3149 | `walk_release` | Per-callee CLOSURE-ARGUMENT map: the argument indices a call handed a closure at (gen_call), for __bck_param_c |
| `g_fn_compiled` | :3316 | `walk_release` | Names of functions whose body has been compiled — the "is the inline summary trustworthy for this callee?" tes |
| `g_fn_drops` | :4930 | `walk_release` |  |
| `g_fn_empties` | :3486 | `walk_release` | `g_fn_empties[fname]`: the `inout` handle parameters the function may hand on to a `sink` (`( eat p )`), direc |
| `g_fn_empties_n` | :3490 | `__empties_note`, `__repl_s_edge` | …and how many entries it has been given: while none, a closure's replayed rows skip the question, with no copy |
| `g_fn_eparams` | :3145 | `walk_release` | `g_fn_eparams[fname]`: the parameters that are views of a container — a Slice, a struct of views, not an `s` — |
| `g_fn_escapes` | :3168 | `walk_release` | Per-function escaping-parameter map. `g_fn_escapes[fname]` is the space-separated list of 0-based indices of p |
| `g_fn_handkeeps` | :3122 | `walk_release` | The kept parameters whose value this function keeps ONLY in a struct the program manages by hand through a poi |
| `g_fn_hparams` | :67004 | `resolve_clone_hooks` |  |
| `g_fn_ifreallocs` | :4914 | `walk_release` |  |
| `g_fn_inout` | :2807 | `walk_release` | Per-function inout-parameter map. `g_fn_inout[fname]` is the space-separated list of 0-based indices of `inout |
| `g_fn_invoke_only` | :3195 | `walk_release` | Per-function *invoke-only* parameter map (closure-env reclamation, docs/MEMORY.md §7.4). `g_fn_invoke_only[fna |
| `g_fn_io_names` | :3065 | `llvm_call_fn` | The names of the `inout` parameters of the function being compiled (and of a closure body in it): gen_call's h |
| `g_fn_ioh_names` | :3068 | `__auto_str_ctx`, `llvm_call_fn` | …and those of a handle type, which no summary makes a `sink` (__note_ioh_params, agora #776). |
| `g_fn_ireallocs` | :4907 | `walk_release` |  |
| `g_fn_keeps` | :2825 | `walk_release` | Per-function KEPT-parameter map (docs/MEMORY.md §7.6): indices of parameters whose value the body stores somew |
| `g_fn_link_exports` | :2405 | `walk_release` |  |
| `g_fn_link_sources` | :2404 | `walk_release` | Source identities stay unmangled in semantic tables and diagnostics. Only their LLVM linkage names enter the p |
| `g_fn_mutates` | :3372 | `walk_release` | Per-function container-mutation summary (docs/MEMORY.md §2.5). `g_fn_mutates[fname]` lists the 0-based paramet |
| `g_fn_mutates_witness` | :3373 | `__csv_has`, `mem_arg_consumption`, `resolve_clone_hooks` |  |
| `g_fn_noreturn` | :3506 | `walk_release` | Noreturn registry. `g_fn_noreturn[fname]` is `1` when a call to fname never returns to its caller. Seeded with |
| `g_fn_ohandkeeps` | :3130 | `walk_release` | …those of them whose type owns what it holds (it needs a drop, and is no raw string): the memory managed by ha |
| `g_fn_pos_syms` | :2400 | `walk_release` |  |
| `g_fn_rckeeps` | :2836 | `__rck_publish`, `walk_release` | Per-function SHARE-KEEP map (agora #793): indices of the parameters a share of which the body puts where it ou |
| `g_fn_rcp` | :2874 | `walk_release` | g_fn_rcp[f]: the Rc types whose payload the value f hands back may be read through (`:` and words, `%Rc__T` or |
| `g_fn_reallocs` | :3466 | `walk_release` | `g_fn_reallocs[fname]`: the parameters whose BUFFER the function may move or release (a reallocation, a free)  |
| `g_fn_reallocs_witness` | :3467 | `__csv_has`, `resolve_clone_hooks` |  |
| `g_fn_replaces` | :3477 | `walk_release` | `g_fn_replaces[fname]`: the `inout` parameters an owned field of which (or the whole value) the function may r |
| `g_fn_replaces_witness` | :3478 | `__csv_has`, `__empties_note`, `resolve_clone_hooks` |  |
| `g_fn_ret_alias` | :3363 | `walk_release` | Per-function returned-HANDLE map — the ownership dual of g_fn_ret_param, and deliberately a separate map rathe |
| `g_fn_ret_count` | :3511 | `__ret_blk_exit_flush`, `resolve_clone_hooks` | Count of `^` statements seen while compiling the current function body (closure bodies included — that over-co |
| `g_fn_ret_param` | :3349 | `walk_release` | Per-function returned-parameter map. `g_fn_ret_param[fname]` is the space-separated list of 0-based indices of |
| `g_fn_ret_view` | :3181 | `walk_release` | Per-function RETURNS-A-VIEW map. `g_fn_ret_view[fname]` is set when the body builds an aggregate one of whose  |
| `g_fn_rviews` | :2866 | `walk_release` | Per-function RESULT answer (A2's `rholds`, agora #422): `:` then the parameter indices whose own storage the v |
| `g_fn_safe` | :4934 | `walk_release` |  |
| `g_fn_semi` | :2657 | `resolve_clone_hooks` | A `;` defer inside a loop body (agora #655): see __dloop_open. |
| `g_fn_sink` | :2815 | `walk_release` | Per-function sink-parameter map: space-separated parameter indices from explicit signatures and consuming call |
| `g_fn_slice_decls` | :2354 | `mem_slice_decl_add`, `resolve_clone_hooks` | Cheap per-function gate for the Phase 2D slice machinery: most functions declare no owned slices at all, and t |
| `g_fn_stores` | :3115 | `walk_release` | The kept parameters whose value ends up somewhere the compiler drops — a literal, a local struct, a container  |
| `g_fn_strp` | :202 | `__auto_str_ctx`, `__own_sink_str_params`, `walk_release` |  |
| `g_fn_tdrops` | :4933 | `__fn_sync_params`, `__thr_unsync_drop` | …as the thread rules read them: the drops made with no synchronisation (__drops_close, built when one first as |
| `g_fn_unverified` | :3153 | `walk_release` | Retention through an unverified foreign or indirect call. Lifetime-only facts; kept separate from diagnostic e |
| `g_fn_unw` | :5069 | `__csv_has`, `__own_sink_str_params` | 1 while the function being compiled has an `inout` parameter that can hold a view: its calls are recorded as p |
| `g_fn_vcopies` | :3139 | `walk_release` | The parameters whose elements' views a function copies into another container it was handed, or into its resul |
| `g_fn_vholds` | :2892 | `walk_release` | Per-function HOLDER map of the values it keeps (agora #414): `:` then `h>k` pairs, parameter h may be left hol |
| `g_fn_vkeeps` | :2851 | `walk_release` | Per-function BUFFER-VIEW map (agora #301): indices of the parameters whose own storage — a String's buffer, a  |
| `g_fn_vkpend` | :2852 | `walk_release` |  |
| `g_fold_cap` | :136671 | `__fold_kind` |  |
| `g_fold_dscap` | :136703 | `__fold_kind` |  |
| `g_fold_dstores` | :136701 | `__fold_kind` |  |
| `g_fold_end` | :136710 | `__ext_collects`, `__fold_reg` |  |
| `g_fold_eolcap` | :136722 | `__fold_kind` |  |
| `g_fold_eols` | :136720 | `__fold_kind` |  |
| `g_fold_fcap` | :136680 | `__fold_jrnl_tok` |  |
| `g_fold_flags` | :136662 | `__sp_parts`, `dce_unw_resolve` | ── Late flag folding ────────────────────────────────────────────  Whether a callee takes a parameter over (si |
| `g_fold_flist` | :136678 | `__fold_jrnl_tok` |  |
| `g_fold_fn_end` | :136711 | `__vctl_write_range` |  |
| `g_fold_fsave` | :136707 | `__fold_flag_line` |  |
| `g_fold_fscap` | :136708 | `__fold_flag_line` |  |
| `g_fold_grown` | :136709 | `__fold_kind` |  |
| `g_fold_jcap` | :136686 | `__fold_kind` |  |
| `g_fold_jlist` | :136684 | `__fold_kind` | The flags a journal registration reads (nurl_journal_push_drop2), this round: a call made while one is registe |
| `g_fold_k` | :136712 | `__fold_operand` |  |
| `g_fold_ldcap` | :136706 | `__fold_kind` |  |
| `g_fold_loads` | :136704 | `__fold_kind` |  |
| `g_fold_map` | :136670 | `__fold_kind` | Six words per register: 0 kind (0 none, 1 i1 constant, 2 text alias), 1-2 the constant or the alias's byte ran |
| `g_fold_nds` | :136702 | `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_neol` | :136721 | `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_nf` | :136679 | `__fold_jrnl_tok`, `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_nj` | :136685 | `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_nld` | :136705 | `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_nrl` | :136699 | `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_nt` | :136673 | `__fold_kind` |  |
| `g_fold_pc` | :136717 | `__rv_fn`, `__vctl_write_range` |  |
| `g_fold_pc0` | :136716 | `__rv_fn` |  |
| `g_fold_rlcap` | :136700 | `__fold_kind` |  |
| `g_fold_rlines` | :136698 | `__fold_kind` |  |
| `g_fold_tcap` | :136677 | `__fold_kind` |  |
| `g_fold_touched` | :136672 | `__fold_kind` |  |
| `g_fold_wa` | :136723 | `__fold_flush`, `__fold_write` |  |
| `g_fold_wb` | :136724 | `__fold_flush`, `__fold_write` |  |
| `g_fold_x` | :136713 | `__fold_jrnl_regs`, `__fold_last_arg`, `__fold_operand`, `__fold_store_flag` |  |
| `g_fold_y` | :136714 | `__fold_last_arg`, `__fold_operand`, `__fold_store_flag` |  |
| `g_fp` | :506 | `eng_fn_read` |  |
| `g_fp_mode` | :507 | `eng_fn_read` |  |
| `g_frozen_impls` | :3381 | `__coherence_register` | Whether the program declares any `% Frozen` impl (gen_call asks only then). |
| `g_frz_memo` | :3383 | `__lty_frozen`, `walk_release` | __ty_lend_frozen's answers, per lowered type (`0` / `1` / `2`). |
| `g_frzp_any` | :3379 | `__arcp_note` | Whether any callee takes a `% Frozen` handle (`frzp##`): what it lends is frozen as an Arc's payload is, and r |
| `g_fs_late_n` | :93567 | `__fs_late_add`, `__fs_late_emit` | A field's old value whose drop runs code of the program's own leaves the field before that code runs, as a bin |
| `g_func_count` | :2529 | `__csv_has`, `__gen_call_kwargs_body`, `store_closure_func`, `walk_release` |  |
| `g_fv_pidx` | :505 | `eng_fn_read` |  |
| `g_fv_ty` | :504 | `eng_fn_read` |  |
| `g_fx` | :606 | `eng_check_fn` |  |
| `g_fx_agg` | :608 | `eng_check_fn` |  |
| `g_fx_fetaken` | :613 | `eng_check_fn` |  |
| `g_fx_lent` | :610 | `eng_check_fn` |  |
| `g_fx_litp` | :609 | `eng_check_fn` |  |
| `g_fx_nocopy` | :607 | `eng_check_fn` |  |
| `g_fx_vpath` | :612 | `eng_check_fn` |  |
| `g_fx_vsrc` | :611 | `eng_check_fn` |  |
| `g_gc_open` | :5125 | `__gc_open_push` | The calls still running, innermost last (gen_call's number for each, a vector, g_gc_seq the last number): a fi |
| `g_gc_seq` | :5126 | `__gc_open_push` |  |
| `g_generic_struct_syms` | :2358 | `walk_release` |  |
| `g_generic_syms` | :2357 | `walk_release` |  |
| `g_hd_vis` | :37397 | `__hown_dyn` | (The functions the last walk met, for __hown_dyn's memo.) |
| `g_hfb_memo` | :73019 | `__bck_answers`, `walk_release` | __held_fallback's answers while the parked walks run (every summary is final then); 0 otherwise. |
| `g_hmemo_depth` | :115256 | `__is_owned_struct_ty` |  |
| `g_hmemo_log` | :115255 | `__is_owned_struct_ty` | ── Coinductive memo for the handle predicates ─────────────────────  `__is_owned_struct_ty` and `__clone_suppo |
| `g_hrp_n` | :992 | `__hroute_park` |  |
| `g_hud_memo` | :115714 | `__seen_parent_of` | …and __holds_user_drop's, the same way. |
| `g_hud_pmemo` | :2628 | `__seen_parent_of` | __holds_user_drop's answers across questions, `<generation>:<0\|1>` per type: a `% Drop` impl registered later, |
| `g_hv_memo` | :83981 | `__hv_ty`, `walk_release` | Does a value of LLVM type `lty` hold views in its own storage that are no view of it itself - a `Vec` of slice |
| `g_hw_memo` | :501 | `eng_fn_read` |  |
| `g_ic_cap` | :105335 | `__resolve_handkeep_list` |  |
| `g_ic_dirty` | :105336 | `__resolve_handkeep_list` |  |
| `g_ic_hi` | :105339 | `__resolve_handkeep_list` |  |
| `g_ic_idx` | :105337 | `__resolve_handkeep_list`, `walk_release` |  |
| `g_ic_lo` | :105338 | `__resolve_handkeep_list` |  |
| `g_ic_n` | :105334 | `__resolve_handkeep_list` |  |
| `g_ic_next` | :105340 | `__resolve_handkeep_list` |  |
| `g_ic_off` | :105333 | `__resolve_handkeep_list` |  |
| `g_ic_rec` | :105332 | `__resolve_handkeep_list` | ── The implication rounds, semi-naively (agora #305) ────────────  The resolvers run their rounds until nothin |
| `g_ifr_edges` | :4913 | `walk_release` | …those of the edges whose handle may be a field path of the parameter — not an element read out of a container |
| `g_impl_name_syms` | :2363 | `walk_release` |  |
| `g_impl_pos_syms` | :2429 | `walk_release` | `@ fname` scan registration. Two files are free to each have a private `__get`-style helper IN THEIR OWN HEADS |
| `g_impl_ret_syms` | :2362 | `walk_release` |  |
| `g_impl_trait_syms` | :2364 | `walk_release` |  |
| `g_impl_unsafe` | :4469 | `__coherence_register`, `scan_fn_sigs` | 1 while scan_impl_decl reads an impl written `unsafe % Trait Type { }`. |
| `g_impls_final` | :117760 | `nurlc_print_help` | 1 once every impl of the program is registered (after the signature scan, verify_super_obligations): a `% Trai |
| `g_import_aliases` | :99539 | `__import_alias_check` | ── Closure expression \ param* → type { ... } ─────────────────── Generates a function pointer value that capt |
| `g_import_roots` | :3542 | `__alias_orig_name` | The directories an import may resolve into (--import-root=DIR, repeatable, else NURL_IMPORT_ROOTS=DIR:DIR…), c |
| `g_in_bases` | :39106 | `__sym_hash_n` |  |
| `g_in_cap` | :39105 | `__sym_hash_n` |  |
| `g_in_chunk` | :39124 | `__sym_hash_n` |  |
| `g_in_empty` | :39127 | `__sym_hash_n` |  |
| `g_in_end` | :39126 | `__sym_hash_n` |  |
| `g_in_match_arm` | :2344 | `emit_or_chain` | Non-zero while parsing a `??` match-arm body. The XOR-confusion warning in gen_ret keys off "a non-terminator  |
| `g_in_n` | :39109 | `__sym_hash_n` |  |
| `g_in_nb` | :39107 | `__sym_hash_n` |  |
| `g_in_nbcap` | :39108 | `__sym_hash_n` |  |
| `g_in_pos` | :39125 | `__sym_hash_n` |  |
| `g_in_tab` | :39104 | `__sym_hash_n` | ── Interned strings ────────────────────────────────────────────── Every key and every plain value the symbol  |
| `g_in_unsafe` | :4472 | `resolve_clone_hooks` | 1 while the body of an `unsafe` function (or of a closure inside one) is being compiled. |
| `g_init_globals` | :2327 | `const_eval_int` | Globals set once at program start (`: ( Locked T ) g ( make )`), as `<name> <function> <type>;` triples: the e |
| `g_init_terminated` | :5273 | `__blit_ok` | g_init_terminated — 1 while a `:` binding's own INITIALISER terminated the block and the statement's remaining |
| `g_inl_wrap` | :5180 | `walk_release` | Inline-wanting functions that use no crypto primitive themselves, by emission order (emit_fn_ir): the candidat |
| `g_inl_wrap_n` | :5181 | `__emit_fn_ir`, `flush_simd_deferred`, `walk_release` |  |
| `g_inst_done` | :126079 | `flush_deferred_instantiations` | flush_deferred_instantiations: emit all queued generic instantiations. Re-reads count each iteration so transi |
| `g_inst_tmpl` | :4520 | `gen_import_decl` | The template a generic instance is being compiled from (its unsafe-ness). |
| `g_irealloc_any` | :4929 | `__words_cond` |  |
| `g_irealloc_edges` | :4906 | `walk_release` | g_fn_ireallocs and its call edges (resolve_irealloc_summaries). |
| `g_irealloc_fns` | :4928 | `__words_cond` | …and the functions that have such an edge, and whether any function has such a summary (the walks ask g_fn_ire |
| `g_iter_byname` | :53862 | `__iter_byname_note`, `walk_release` | Where the by-name rule refused a change of a container a `~` loop iterates (`<file>:<line>` → `1`), or parked  |
| `g_iter_cur_pend` | :53867 | `__iter_emit_or_hold`, `resolve_pending_iter_mut`, `walk_release` | The walk's messages held back so: under `*recs` one a line, in order — `<file>:<line>` of the change, the line |
| `g_iter_refused` | :53854 | `__iter_refused_note`, `walk_release` | Where a closure that changes a container a `~` loop iterates was refused, run inside that loop (__iter_closure |
| `g_iter_resolved` | :53870 | `resolve_pending_iter_mut` | 1 once resolve_pending_iter_mut has run: the by-name answers are known, and a walk parked until the summaries  |
| `g_join_calls` | :4849 | `__sym_snapshot`, `emit_or_chain` | …and the calls (or `!`) of the `?` / `??` join last compiled, when each of its live arms answers by one; `` ot |
| `g_join_deep` | :4859 | `__blit_ok`, `__ret_blk_exit_flush`, `__sym_snapshot`, `emit_or_chain` | …and whether one of those arms lent what it bound there (a view, a field of one): the assignment copies the jo |
| `g_join_droot` | :4861 | `__sym_snapshot`, `emit_or_chain` | (…and the binding that arm read: what a refusal names.) |
| `g_join_flends` | :4769 | `__ret_blk_exit_flush`, `__sym_snapshot`, `emit_or_chain` | Whether a lending arm of the last `?` / `??` lent a field of this frame's own value (`? c . p s ( mk )`, p a l |
| `g_join_ldepth` | :4868 | `__blit_ok`, `__ret_blk_exit_flush`, `__sym_snapshot`, `emit_or_chain` | …and, for a join bound by `:` (whose arms are no deeper than the binding, so nothing is copied there), how dee |
| `g_join_ldroot` | :4869 | `__sym_snapshot`, `emit_or_chain` |  |
| `g_join_lent` | :4856 | `__sym_snapshot`, `__vb_tail_takes`, `emit_or_chain` | Did an arm of the join that last published its ownership (`__last_join_own__`) lend what it yields — the const |
| `g_join_pkept` | :4993 | `__arm_flends`, `__mem_udrop_bind_flag`, `__ret_blk_exit_flush`, `resolve_clone_hooks` | 1 once an arm of the join being compiled yielded such a payload (__arm_flends): the `:` binding the join's val |
| `g_join_rdepth` | :4806 | `__blit_ok`, `__blk_bind_tt`, `__ret_blk_exit_flush`, `__sym_snapshot` +1 | The scope depth of the binding the next `?` / `??` hands its value to, when that binding is assigned (`= t ? … |
| `g_jpb_depth0` | :4821 | `__blk_bind_tt` |  |
| `g_jpb_last` | :4824 | `__blit_ok` | What the `:` binding being made took over from its join, while it is registered: those owners are its own now, |
| `g_jpb_list` | :4820 | `__blit_ok`, `__blk_bind_tt`, `__jpb_jdepth` |  |
| `g_jpb_on` | :4819 | `__blit_ok`, `__blk_bind_tt` | A `:` binding of a `?` / `??` (docs/MEMORY.md §2.2): the owner an arm selects moves into the binding on that p |
| `g_kill_ix` | :903 | `eng_effect`, `eng_fn_begin` |  |
| `g_kill_spared` | :907 | `eng_effect`, `eng_kills` |  |
| `g_last_alloc_reg` | :2766 | `__blit_ok`, `__csv_has`, `is_ptr_ty`, `mem_arg_consumption` +1 | The register a fresh allocation's address is in (nurl_alloc, nurl_zalloc, malloc, calloc, alloc, zalloc — thro |
| `g_last_alloc_size` | :2772 | `__csv_has`, `is_ptr_ty`, `mem_arg_consumption`, `resolve_clone_hooks` | …and its byte count, when that memory is not zeroed (nurl_alloc, nurl_malloc, malloc): a cast of it to a struc |
| `g_last_cast_direct` | :2314 | `__gen_cast_body` | 1 when the last cast cast a binding (gen_cast; gen_agg_lit reads it) |
| `g_last_closure_cs` | :2494 | `__csv_has` |  |
| `g_last_closure_fn` | :987 | `__csv_has` |  |
| `g_last_closure_nonsend` | :2477 | `__csv_has` | record per impl block, verified after scan_fn_sigs once every impl across the program (incl. imports) is regis |
| `g_last_type_ptr` | :38932 | `nurl_str_cmp` |  |
| `g_layouts_final` | :2632 | `nurlc_print_help` | 1 once every named layout is read (read_type_layouts): an answer about a type's fields may be kept from then o |
| `g_lazy` | :111072 | `nurlc_print_help`, `walk_release` |  |
| `g_lazy_edges` | :111102 | `lazy_reach`, `nurlc_print_help`, `walk_release` | The program's reference graph, collected while scan_fn_sigs walks every file (0 when lazy compilation cannot r |
| `g_lazy_force` | :111074 | `gen_fn_decl_or_lazy`, `gen_import_decl`, `verify_super_obligations` |  |
| `g_lazy_live` | :111104 | `lazy_reach`, `walk_release` | The functions lazy_reach found reachable from the roots: compiled in place. |
| `g_lazy_queue` | :111076 | `gen_fn_decl_or_lazy` |  |
| `g_lazy_root` | :111073 | `nurlc_print_help` |  |
| `g_lazy_scan` | :111075 | `gen_fn_decl_or_lazy` |  |
| `g_lazy_trace` | :111077 | `nurlc_print_help` |  |
| `g_lc_at` | :4571 | `mem_lent_cond` |  |
| `g_lc_seq` | :4570 | `mem_lent_cond` | mem_lent_cond's calls, counted (`g_lc_seq`), and the one that last published which call its bit answers for (` |
| `g_lc_want` | :4572 | `__mb_slice_tmp_flag`, `mem_lent_cond` |  |
| `g_lendcopy_any` | :66811 | `__lendcopy_note` | 1 once a `:` has bound a struct copy of a lend in this module (__lendcopy_note, agora #798): only then do `:`, |
| `g_let_self_src` | :4878 | `__blit_ok` | `: T s s`: the slot of the binding the new one shadows (agora #792). |
| `g_lib_fields` | :4485 | `__lib_gen_fields`, `gen_struct_decl` | The field names of the structs the standard library declares: field → the structs that have one so named (__li |
| `g_lib_kind_memo` | :4903 | `walk_release` |  |
| `g_lib_root` | :65980 | `bck_record` |  |
| `g_lib_safe` | :4477 | `resolve_clone_hooks` | 1 while a standard-library function whose body uses no raw memory is being compiled (__lib_body_raw): it is sa |
| `g_libraw_memo` | :4478 | `__priv_helper_safe`, `resolve_clone_hooks` |  |
| `g_lint` | :5258 | `walk_release` | Unused-symbol lint (opt-in via `--lint`). Default OFF so ordinary builds — and the compiler's own bootstrap, w |
| `g_lint_fpend` | :5264 | `lint_init`, `walk_release` | g_lint_fpend — the redundant-free lint's pending release calls (see lint_free_cand). |
| `g_lint_gen` | :5265 | `lint_fn_begin` |  |
| `g_lint_reads` | :5261 | `lint_init`, `walk_release` |  |
| `g_lint_recording` | :5280 | `nurlc_print_help` | 1 only during the main parse_program pass. Cleared before flush_deferred_instantiations so synthetic generic m |
| `g_lint_syms` | :5259 | `lint_init` |  |
| `g_lint_used` | :5260 | `lint_init` |  |
| `g_list_sources` | :133674 | `walk_release` | `--list-sources=TAG`: each source file the compile reads, once, on stderr, as a record source:TAG <length> <na |
| `g_list_tag` | :133675 | `walk_release` |  |
| `g_lit_inert` | :311 | `__mb_slice_tmp_flag` |  |
| `g_live_lexers` | :39436 | `__lx_is_space` |  |
| `g_live_symtables` | :39435 | `__sym_n32` |  |
| `g_llh_set` | :308 | `mem_local_lend_of`, `mem_ret_local_lend` |  |
| `g_lm_calls` | :3301 | `__mb_slice_tmp_flag`, `mem_arg_consumption` | While an aggregate literal is built (g_lm_depth > 0): every bare identifier a call in it hands to its callee,  |
| `g_lm_depth` | :3303 | `__mb_slice_tmp_flag` |  |
| `g_lm_inner` | :3302 | `__mb_slice_tmp_flag` |  |
| `g_lm_pend` | :3304 | `__lm_moved_names`, `walk_release` |  |
| `g_lm_pend_n` | :3310 | `__lm_moved_names` |  |
| `g_loop_args` | :5023 | `__loop_clo_replay`, `walk_release` | …and those calls: `largs` in this table, `nest\|cdepth\|clo\|name\|callee\| aix\|gen` words (__loop_arg_note). |
| `g_loop_body_open` | :993 | `gen_block_stmts`, `gen_foreach`, `gen_loop` |  |
| `g_loop_break_used` | :3522 | `walk_release` | `g_loop_break_used[serial]` is `1` when a `break` targeting the loop numbered `serial` (g_loop_serial, which n |
| `g_loop_clo_depth` | :2782 | `gen_foreach`, `gen_loop` | The closure depth (g_bck_closure_depth) at which the innermost loop whose labels `__loop_exit__` / `__loop_che |
| `g_loop_nest` | :2655 | `gen_foreach`, `gen_loop` |  |
| `g_loop_serial` | :3030 | `gen_foreach`, `gen_loop` |  |
| `g_lsc_memo` | :115819 | `__lib_state_closed` | Does everything a value of `ty` holds belong to the standard library (`__core_lib_state`)? `lib`: the type was |
| `g_lsrc_imemo` | :4555 | `__bck_answers`, `walk_release` | …and as bits per callee (mem_fn_lends_arg). |
| `g_lsrc_memo` | :4553 | `__bck_answers` | What each callee lends (mem_fn_lend_sources), once every summary is final: the deferred walks' memo, 0 outside |
| `g_lt_cache` | :39123 | `__lx_is_space`, `__sym_hash_n` | The line indexes of interned texts, one per text: a list of [next, text, index, count] nodes. An interned text |
| `g_lview_n` | :4781 | `mem_note_lview`, `resolve_clone_hooks` | How many bindings of the function being compiled view a value held elsewhere (`__lview`, mem_note_lview): none |
| `g_m_heldcol` | :3416 | `emit_or_chain` |  |
| `g_m_heldtys` | :3415 | `emit_or_chain`, `mem_arg_consumption` | The holders (lowered types, each ended by `\n`) that the calls of the `??` scrutinee being generated took as a |
| `g_match_ser` | :2654 | `emit_or_chain` |  |
| `g_max_nesting` | :150 | `walk_release` | The limit, 0 for none: --max-nesting / NURL_MAX_NESTING, else 1000 (nurlc_print_help says so too). |
| `g_max_nesting_set` | :153 | `walk_release` | Who set g_max_nesting: 0 the default or the variable, 1 a flag, 2 --max-nesting-fixed (then nothing changes it |
| `g_maybe_moved` | :2558 | `walk_release` |  |
| `g_member_obj` | :2666 | `__mb_slice_tmp_flag`, `__place_field_ok`, `mem_arg_consumption` |  |
| `g_member_path` | :4760 | `__mb_slice_tmp_flag`, `emit_or_chain` |  |
| `g_member_path_on` | :4759 | `__blit_ok`, `__mb_slice_tmp_flag`, `__ret_blk_exit_flush`, `__sym_snapshot` +6 | The field path the last member read named (`. . s a h` → `s.a.h`; an element read through a pointer is the poi |
| `g_member_path_raw` | :4763 | `__mb_slice_tmp_flag` | …and 1 when that path stopped at a raw pointer (gen_member): the fields of an element read through it are the  |
| `g_mlent_n` | :4576 | `__mlent_note`, `resolve_clone_hooks` |  |
| `g_mo_own` | :656 | `move_out` |  |
| `g_mo_pre` | :655 | `move_out` |  |
| `g_mo_vid` | :654 | `eng_check_fn`, `eng_stmt`, `move_out` |  |
| `g_mode_set` | :2760 | `walk_release` | 1: a flag on the command line chose how ownership is decided (--walk-decides, --emit-core, --engine…, --walk-… |
| `g_mono_tparam_tys` | :3595 | `gen_import_decl` | Space-separated list of the concrete type-arguments substituted for a generic function's type parameters in th |
| `g_most_n` | :4851 | `__most_init`, `resolve_clone_hooks` | The `: ~` bindings of the function being compiled whose `__most` is kept. |
| `g_mp` | :136786 | `__ext_collects`, `__mp_query`, `__sp_parts` | ── Journal elision ───────────────────────────────────────────────── A temporary registered with the panic jou |
| `g_mp_cclone` | :136798 | `__mp_query` |  |
| `g_mp_cdrop` | :136797 | `__mp_query` | The runtime's closure-environment entries run a method of the env they are handed — its drop, its copy, its cr |
| `g_mp_csend` | :136799 | `__mp_query` |  |
| `g_mp_rt` | :136787 | `__ext_collects`, `__mp_query`, `__sp_parts` |  |
| `g_mplx` | :4964 | `emit_or_chain`, `resolve_clone_hooks` | The matches over a call whose lend no name carries, of the function compiling now: `ser=sx` words, its source  |
| `g_msealed` | :2692 | `__mb_slice_tmp_flag` | The last field read (gen_member) was out of a sealed representation, at any depth of its chain, or out of a bi |
| `g_msealed_ty` | :2693 | `__mb_slice_tmp_flag` |  |
| `g_mv_end` | :533 | `eng_fn_begin` |  |
| `g_nc_flag_caps` | :2978 | `__csv_has` | The captures of the closure being built that cannot be copied, owned by a binding of the enclosing frame, in a |
| `g_nc_hand` | :312 | `__ret_blk_exit_flush` |  |
| `g_nc_own_caps` | :2983 | `__csv_has` | …and those of a closure returned from the frame: the env owns them under a flag of its own, which the body cle |
| `g_ncl_n` | :4777 | `__nc_bind_lend_note`, `resolve_clone_hooks` | How many bindings of the function being compiled hold a value that cannot be copied which a call may lend (`__ |
| `g_need_rawstr_drop` | :4841 | `emit_rawstr_release` | Did the arm mem_arm_hown last answered for take a payload out of an enum? 1 once a parked raw text's release w |
| `g_nest_abort` | :156 | `__nest_die` | 1 once a program passed the nesting limit: every parse_program walk stops at the declaration it is in, without |
| `g_nest_depth` | :147 | `__ice_report`, `__nest_enter`, `gen_expr`, `gen_stmt` +1 | The nesting limit (see `── Nesting limit` above gen_expr): the gen_expr / gen_stmt / parse_type levels open no |
| `g_nl_buf` | :107177 | `__tb_mark` | Newlines, copied out of one buffer that only ever grows (doubling): a stored body's line breaks (collect_fn_bo |
| `g_noaddr_depth` | :2633 | `__ty_no_address_enum` |  |
| `g_noaddr_stamp` | :2634 | `__ty_no_address_enum` |  |
| `g_noaddr_vis` | :2635 | `__ty_no_address_enum` |  |
| `g_nroots_memo` | :4961 | `__clo_cond_live`, `__cond_holds`, `resolve_cond_edges`, `walk_release` | (The names each source expression lends out of, asked by resolve_cond_edges: `:` and its words, per sx.) |
| `g_open_bind_col` | :3039 | `__blit_ok` |  |
| `g_open_bind_line` | :3038 | `__blit_ok` |  |
| `g_open_bind_name` | :3037 | `__blit_ok` | The binding whose initialiser is being generated (name, and where its `:` statement starts), "" outside one. A |
| `g_origin_functions` | :103972 | `walk_release` |  |
| `g_origin_named` | :103970 | `__origin_pfx`, `origin_expr` |  |
| `g_origin_nodes` | :103969 | `bck_record_inferred_escape`, `origin_expr` | Return-escape inference (docs/MEMORY.md §2.8): record that the enclosing function may RETURN this bare-identif |
| `g_origin_returns` | :103973 | `walk_release` |  |
| `g_origin_work` | :103971 | `bck_record_inferred_escape`, `origin_expr` |  |
| `g_ost` | :4837 | `walk_release` | What the function being compiled hands back when it answers "owned" (agora #594, mem_ost_note) — per function, |
| `g_outer_params` | :986 | `resolve_clone_hooks` |  |
| `g_own_vec` | :4584 | `scan_type_names` | 1 when the program declares a generic struct of its own named `Vec`, outside the standard library's core/vec.n |
| `g_owned_globals` | :2322 | `const_eval_int` | Names of the mutable string globals that own their buffer (each has a compiler-emitted `<name>__nurlown` flag) |
| `g_ownflag_n` | :4575 | `__mark_ownflag` | How many owners __mark_ownflag has recorded in this module: none, and __is_ownflag answers without building a  |
| `g_part_n` | :4789 | `__mem_udrop_bind_flag`, `resolve_clone_hooks` | How many bindings of the function being compiled are cursors over part of a value (`__alias_part`) or may hold |
| `g_pay_full` | :67777 | `__ty_kids` |  |
| `g_pay_gen` | :67779 | `__ty_kids` |  |
| `g_pay_libopq` | :67775 | `__name_is_inst`, `__ty_kids` |  |
| `g_pay_memo` | :67780 | `__ty_kids`, `walk_release` |  |
| `g_pay_nodes` | :67773 | `__name_is_inst`, `__ty_kids` | ── What sits in an Arc's payload (agora #646) ─────────────────────  A `??` payload lent by a call over a valu |
| `g_pay_opq` | :67774 | `__name_is_inst`, `__ty_kids` |  |
| `g_pay_seen` | :67778 | `__ty_kids`, `walk_release` |  |
| `g_pay_wv` | :67776 | `__name_is_inst`, `__ty_kids` |  |
| `g_pd_ek` | :4922 | `__sx_elem_head`, `resolve_clone_hooks`, `walk_release` |  |
| `g_pd_put` | :3326 | `__pderiv_cparams`, `__pderiv_params`, `resolve_clone_hooks` | …and the slots of the locals parameters were PUT into that way, or by a literal (`: H x @ H { h 1 }`): the who |
| `g_pderiv` | :4940 | `__pd_holds_storage`, `__pderiv_cparams`, `__pderiv_params`, `resolve_clone_hooks` | The handle bindings of the safe function compiling now that were read out of a parameter — an element (`( vec_ |
| `g_pderiv_cn` | :4950 | `__pderiv_cnote`, `resolve_clone_hooks` | …and those read out of one only where a source expression lends out of what it names — a lend no name carries  |
| `g_pending_escape` | :3264 | `walk_release` | Deferred interprocedural-escape checks (docs/MEMORY.md §3 forward / generic boundary). A stack reference passe |
| `g_pending_impl` | :3286 | `walk_release` | Deferred summary IMPLICATIONS (docs/MEMORY.md §2.7 / §2.8). A summary is inferred as each body compiles, so a  |
| `g_pending_inline` | :4353 | `gen_fn_decl_or_lazy`, `parse_toplevel_decl`, `resolve_clone_hooks`, `scan_fn_sigs` | g_pending_inline is the `inline` prefix's counterpart to g_pending_simd: set when the parser consumes a TT_INL |
| `g_pending_pub` | :4342 | `parse_toplevel_decl`, `scan_fn_sigs`, `vis_take_pending_pub` | Visibility (grammar v2.0). Tracks the source-file of every @-defined function and per-file strict-mode opt-in. |
| `g_pending_raw` | :4362 | `scan_fn_sigs` |  |
| `g_pending_rawrep` | :4366 | `gen_struct_decl`, `parse_toplevel_decl` | `raw : Name { … }`: the struct's fields carry an invariant its API keeps (a device address that must stay insi |
| `g_pending_simd` | :4348 | `parse_toplevel_decl`, `resolve_clone_hooks`, `scan_fn_sigs` | g_pending_simd is the `simd` prefix's counterpart to g_pending_pub: set when the parser consumes a TT_SIMD ahe |
| `g_pending_unsafe` | :4355 | `gen_ffi_decl`, `parse_toplevel_decl`, `resolve_clone_hooks`, `scan_fn_sigs` | The `unsafe` prefix parsed ahead of the next declaration. |
| `g_pfo_links` | :2929 | `__param_consumed`, `__pfo_lend_note` |  |
| `g_pfo_via` | :2928 | `__mem_payload_local_lend1`, `__pfo_lend_note`, `mem_join_local_lend`, `mem_ret_local_lend` |  |
| `g_pk_cond_any` | :3333 | `__pderiv_params`, `__udrop_sink_params` | …and whether any `%K:callee:k` condition was made (__pk_note): only then are the keep summaries settled before |
| `g_pk_last` | :3321 | `mem_arg_consumption` | The parameters a call keeps of its arguments (__pk_note): the value it hands back may hold them — read by __pd |
| `g_pkgver_memo` | :40655 | `__lx_is_space` | ── `( pkg_version )` ───────────────────────────────────────────  `( pkg_version )` is the `version` of the pa |
| `g_pl_chain_depth` | :2925 | `__pl_chain_sub` | How deep __mem_payload_local_lend1 follows a root that is itself a lend. |
| `g_pl_memo` | :2930 | `__pl_chain_sub` |  |
| `g_pl_qid` | :2926 | `__pl_chain_sub` |  |
| `g_pl_seen` | :3337 | `gen_foreach`, `mem_note_plend`, `mem_note_plroot`, `resolve_clone_hooks` | …and whether a `??` payload or a `~` loop element has been bound in it (`__plend` / `__plroot` / `__econt`): o |
| `g_place_got` | :2676 | `__gen_field_store_body`, `__mb_slice_tmp_flag`, `__place_field_ok` |  |
| `g_place_want` | :2675 | `__gen_field_store_body`, `__mb_slice_tmp_flag`, `__place_field_ok` | A field read or written in place (__gen_member_body, __gen_field_store_body): set just before the object is ge |
| `g_plp_n` | :4577 | `__mem_udrop_bind_flag` |  |
| `g_pmove_n` | :4793 | `__mem_udrop_bind_flag`, `resolve_clone_hooks` | How many bindings of the function being compiled took over a `% Drop` parameter's own value (`: R q p`, `__pmo |
| `g_pp` | :760 | `__pp_init` |  |
| `g_pp_ix` | :761 | `__pp_init` |  |
| `g_prim_print` | :235 | `core_print_prims` |  |
| `g_prim_used` | :236 | `core_print_fn`, `core_print_prims` |  |
| `g_priv_file_count` | :2396 | `priv_file_id` |  |
| `g_priv_file_ids` | :2395 | `walk_release` | `??`/`?` arms). Consumers that NEED a value (a cast, a let/assign) die with this appended, so "produced no val |
| `g_priv_owner_files` | :2398 | `walk_release` |  |
| `g_priv_owner_ids` | :2397 | `walk_release` |  |
| `g_priv_warned` | :2399 | `walk_release` |  |
| `g_privglob` | :4479 | `scan_fn_sigs` |  |
| `g_privsrc` | :4481 | `__priv_src_note` |  |
| `g_pt_star` | :1791 | `parse_type_paren`, `parse_type_ptr` | Raw-pointer types parse_type has read (`*T` anywhere but inside a closure type): a struct field whose type mov |
| `g_ptr_own_n` | :2665 | `__ptr_own_set`, `resolve_clone_hooks` |  |
| `g_ptrtab` | :2579 | `walk_release` |  |
| `g_raw_fns` | :4361 | `scan_fn_sigs` | `raw @ f …` (grammar v2.9): f's body may use raw memory, as an `unsafe` one's may, and f's CALLER must vouch f |
| `g_raw_probe` | :325 | `__lib_body_raw`, `__raw_call_die`, `bck_check_raw_call` |  |
| `g_rawl_memo` | :66507 | `__rawl_bits`, `walk_release` | The raw-memory primitives: what they hand out or take is memory the checker cannot follow. The standard librar |
| `g_rawlit_n` | :2678 | `mem_note_rawlit`, `resolve_clone_hooks` |  |
| `g_rawlit_pending` | :2677 | `__mb_slice_tmp_flag`, `mem_note_rawlit`, `mem_rawlit_unclaimed`, `resolve_clone_hooks` |  |
| `g_rawret_memo` | :66564 | `__fn_raw_ret`, `walk_release` |  |
| `g_rbv_memo` | :77439 | `walk_release` | __rv_bare_params' answers, per callee: a callee's declared parameter types do not change once known (one whose |
| `g_rc_depth` | :21550 | `run_cap_invokes` | What a closure body runs of what its capture holds - a closure in a struct, an element, one a call handed back |
| `g_rc_direct_memo` | :3387 | `__dyn_impl_tys`, `walk_release` |  |
| `g_rc_idset` | :3402 | `__dyn_impl_tys`, `walk_release` |  |
| `g_rc_nsets` | :3403 | `__dyn_impl_tys` |  |
| `g_rc_reach_memo` | :3386 | `bck_elem_keeper`, `walk_release` | __rc_reach's answers, per lowered type (the bar list, `-` for none), and __rc_direct's. |
| `g_rc_setid` | :3401 | `__dyn_impl_tys`, `walk_release` | The Rc type sets the borrow walk notes, interned: each set is written once, and a note names it by its number  |
| `g_rce_n` | :2713 | `bck_closure_effects_run` |  |
| `g_rce_noclo` | :8807 | `__rce_pending`, `walk_release` | Does a call of `cn` hand back a closure whose effects no answer says yet: `cn` is compiled after its caller (d |
| `g_rcfresh_n` | :2703 | `__rc_share_note` | The fresh Rc handles of this compile (__rc_share_note): a handle bound by `:` from `rc_new` / `rc_zero` is pri |
| `g_rcfresh_okc` | :2712 | `__rcfresh_use`, `mem_arg_consumption` |  |
| `g_rcfresh_okl` | :2711 | `__rcfresh_use`, `mem_arg_consumption` | The place of the bare argument of such a call that the next gen_ident reads, line and column; 0 where none. |
| `g_rcfresh_on` | :2708 | `__rc_share_note`, `resolve_clone_hooks` | 1 while the function compiling now (its closure bodies included) has made a fresh handle: gen_ident asks only  |
| `g_rcfresh_tab` | :2704 | `__rc_share_note` |  |
| `g_rck_pend` | :2837 | `__rck_publish`, `walk_release` |  |
| `g_rcp_fall` | :2881 | `walk_release` | …and the functions a value of which falls off with no row (__bck_fall_ret_record). |
| `g_rcp_on` | :2879 | `mem_arg_consumption` | …asked only once the module has read an Rc's payload (`rc_get`, gen_call): with none read, no value is read th |
| `g_rcv_n` | :70104 | `__sva_ty`, `__udrop_release_tmp_at` | …and a value no binding names, handed to `callee` — a call's result, a literal, a join or a block of such: the |
| `g_rd_at` | :835 | `eng_select` |  |
| `g_rd_w` | :836 | `eng_select` |  |
| `g_res_type_syms` | :1530 | `walk_release` | ── Res-type NURL tracking (must be declared before parse_type_res) ── g_res_type_syms is initialized to a new  |
| `g_ret_blk_exit` | :9451 | `__ret_blk_exit_flush`, `gen_block_expr` | (A lend a return hands back out of a parameter owned by its drop flag is parked while the return compiles (g_r |
| `g_ret_clo_share` | :2951 | `__csv_has`, `__mb_slice_tmp_flag` |  |
| `g_ret_forbidden` | :2338 | `__gen_stmt_level`, `__sym_snapshot`, `gen_logical_or_bitwise_and`, `gen_logical_or_bitwise_or` +1 | Cascade guard: 1 while parsing a VALUE OPERAND (a binary/unary/cast/ member operand, a call argument, a `?`/`? |
| `g_ret_lit_lex` | :2950 | `__ret_blk_exit_flush` |  |
| `g_ret_lit_pos` | :2946 | `__ret_blk_exit_flush` | Where the literal a `^` hands back starts (`^ @ H { … }`), and the names read in it after a closure literal it |
| `g_ret_lq` | :2927 | `__ret_blk_exit_flush` |  |
| `g_ret_sl_ids` | :5045 | `__ret_blk_exit_flush` | The owned slices a returned join may hand back (their keys) and the value it hands back: mem_drop_owned releas |
| `g_ret_sl_val` | :5046 | `__ret_blk_exit_flush` |  |
| `g_ret_vlex` | :2941 | `__ret_blk_exit_flush` |  |
| `g_ret_vpos` | :2940 | `__ret_blk_exit_flush`, `__sym_snapshot`, `emit_or_chain` | Where the value a `^` hands back starts (a lexer and a token position): the return's operand, and through it a |
| `g_retcap_n` | :2680 | `resolve_clone_hooks` |  |
| `g_retclo_n` | :2679 | `resolve_clone_hooks` |  |
| `g_retcloeff_n` | :2695 | `__bck_rce_rows` |  |
| `g_retclom_n` | :2715 | `__bck_rce_rows` |  |
| `g_retfwdc_n` | :4541 | `__retfwd_chain_note` | How many chained lend notes (`retfwdc##fn`) this module made: none, and the module-end passes ask none (agora  |
| `g_rf_born` | :526 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_rf_lt` | :527 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_rf_seq` | :525 | `eng_read`, `rawf_touch` |  |
| `g_rf_vt` | :528 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_root_syms` | :2896 | `walk_release` | The module's root symbol table, for the type questions asked where no table is at hand (__is_handle_ty on a st |
| `g_rp_calls` | :2600 | `mem_arg_consumption`, `resolve_clone_hooks` |  |
| `g_rp_d0` | :2599 | `resolve_clone_hooks` | For the function being compiled (agora #386): the block depth of its body's top-level statements (-1: none), a |
| `g_rp_nstmt` | :2623 | `gen_stmt`, `resolve_clone_hooks` |  |
| `g_rp_rd` | :2622 | `__csv_has`, `bck_note_read`, `gen_stmt`, `resolve_clone_hooks` | …and how many reads the top-level statement being compiled has made so far, nested blocks, arms and joins incl |
| `g_rp_sc` | :2608 | `gen_logical_and`, `gen_logical_or` | …and how many `&` / `\|` right operands enclose the code being compiled (__rp_apply), and how many statements o |
| `g_rpg_bw` | :4510 | `emit_or_chain`, `gen_block_expr`, `gen_block_stmts`, `resolve_clone_hooks` |  |
| `g_rpg_cur` | :66968 | `__lend_pending` |  |
| `g_rpg_cur_id` | :66969 | `__lend_pending` |  |
| `g_rpg_cur_pfx` | :66970 | `__lend_pending` |  |
| `g_rpg_dup_param` | :200 | `__ret_blk_exit_flush` | The parameter a returned value is a `( mem_dup … )` copy of (gen_ret → __rprov_bind_x), `` otherwise (AGORA-94 |
| `g_rpg_e` | :66959 | `__lend_pending` | …and what a slot reaches only through what it holds: a copy of a parameter (`( mem_dup p )`, record `11`) hold |
| `g_rpg_ecap` | :66991 | `resolve_pending_ret_escapes` |  |
| `g_rpg_edge` | :66989 | `resolve_pending_ret_escapes` |  |
| `g_rpg_f` | :66986 | `__lend_pending` | A function's row, RPG_FW words: 0 its name (a copy), 1 1 when it has records, 2 what its other summaries say i |
| `g_rpg_fcap` | :66988 | `__lend_pending` |  |
| `g_rpg_fid` | :66971 | `__lend_pending` |  |
| `g_rpg_list` | :105634 | `__rpg_asks` | The records of function `f`, in order: g_rpg_list[ row 11 .. next ). |
| `g_rpg_litv` | :4511 | `__mb_slice_tmp_flag`, `resolve_clone_hooks` |  |
| `g_rpg_me_id` | :67006 | `resolve_clone_hooks`, `resolve_pending_ret_escapes` |  |
| `g_rpg_me_self` | :67005 | `resolve_clone_hooks` |  |
| `g_rpg_names` | :66967 | `__lend_pending`, `walk_release` |  |
| `g_rpg_nedge` | :66990 | `resolve_pending_ret_escapes` |  |
| `g_rpg_nfn` | :66987 | `__lend_pending` |  |
| `g_rpg_nown` | :66999 | `__rpg_asks` |  |
| `g_rpg_nrec` | :66949 | `__lend_pending` |  |
| `g_rpg_nslot` | :66965 | `__lend_pending` |  |
| `g_rpg_nuns` | :67001 | `__fn_sync_params` |  |
| `g_rpg_on` | :4498 | `resolve_clone_hooks` | …and its graph is recorded (g_rpg): raw code with a parameter that can hold storage. Without one, nothing the  |
| `g_rpg_oret` | :4518 | `resolve_clone_hooks` | g_rpg_oret: the function compiling is raw code that hands back such a value — the only place what its values A |
| `g_rpg_ovreads` | :4515 | `__ret_blk_exit_flush`, `__rpg_oname`, `gen_block_expr`, `resolve_clone_hooks` | g_rpg_ovreads: g_rpg_vreads' twin where raw code is compiled, for a value that owns something — what it IS (__ |
| `g_rpg_own` | :66998 | `__rpg_asks` | The thread rules' reading of rows 7 and 8 (__thr_unsync_change). What each function changes itself, before a c |
| `g_rpg_r16` | :67012 | `__lend_pending`, `bck_owning_reads` | Row 16 — the pointer result's reach held only through what a copy holds (AGORA-940) — is kept apart from the 1 |
| `g_rpg_rcap` | :66950 | `__lend_pending` |  |
| `g_rpg_rec` | :66948 | `__lend_pending` |  |
| `g_rpg_scap` | :66966 | `__lend_pending` |  |
| `g_rpg_sname` | :66960 | `__lend_pending` |  |
| `g_rpg_swant` | :4509 | `__gen_stmt_level`, `resolve_clone_hooks` |  |
| `g_rpg_tmp` | :67346 | `__rpg_tmp_next`, `__rprov_lend_expr`, `__rprov_ret_bind` | A returned pointer (or a returned literal's pointer field) whose expression read `reads`: bound to a name of i |
| `g_rpg_tracing` | :66964 | `__lend_pending` | …kept only when NURL_RPG_TRACE is set (1; 0 not, -1 not asked yet): the trace is all that reads them, and ever |
| `g_rpg_u` | :66952 | `__lend_pending` |  |
| `g_rpg_unsync` | :67000 | `__fn_sync_params` |  |
| `g_rpg_v` | :66951 | `__lend_pending` |  |
| `g_rpg_vreads` | :4507 | `__gen_stmt_level`, `__ret_blk_exit_flush`, `__rpg_call_summarised`, `gen_block_expr` +1 | What the value of the statement just compiled reaches, where the graph is recorded: noted when its consumer as |
| `g_rpg_want` | :4508 | `__gen_stmt_level`, `__ret_blk_exit_flush`, `__sym_snapshot`, `emit_or_chain` +4 |  |
| `g_rprov_on` | :4489 | `resolve_clone_hooks` | Raw provenance is followed in this body (__rprov_note): it is raw code, an `unsafe` function or the trusted st |
| `g_rr_now` | :522 | `eng_stmt` |  |
| `g_rv_acc` | :133839 | `__rv_conj`, `__rv_fn`, `__rv_loop`, `__rv_tabs_new` |  |
| `g_rv_al` | :133838 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_ax` | :133837 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_be` | :133824 | `__rv_loop` |  |
| `g_rv_blk` | :133836 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_bs` | :133823 | `__rv_loop` |  |
| `g_rv_fc` | :133830 | `__rv_iv_phi`, `__rv_loop` |  |
| `g_rv_ic` | :133829 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_ivd` | :133825 | `__rv_loop` |  |
| `g_rv_k` | :133822 | `__rv_loop` |  |
| `g_rv_lc` | :133833 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_leaf` | :136007 | `__rv_leaf_note` | The leaves, by the name their callers call (`@__nurl_fn.NAME(`, whose `.ctl` the text is): name → the function |
| `g_rv_nr` | :133826 | `__rv_cmp`, `__rv_conj`, `__rv_fresh`, `__rv_inrange` +2 |  |
| `g_rv_rn` | :133834 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_rsl` | :133828 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_rst` | :133827 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_tyn` | :133835 | `__vctl_assume` |  |
| `g_s3_on` | :2752 | `walk_release` | NURL_S3CMP set: the walk's module-end answers a call's result is compiled by (`@.__nurl_retown` / `__nurl_retd |
| `g_s_catches` | :881 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_cloargs` | :678 | `call_closure`, `eng_check_fn`, `run_cap_invokes` |  |
| `g_s_consumes` | :670 | `eng_check_fn`, `eng_make_summary`, `move_out`, `run_closures` +2 |  |
| `g_s_credits` | :677 | `eng_check_fn`, `stmt_assign` |  |
| `g_s_deep` | :679 | `eng_check_fn`, `param_loan` |  |
| `g_s_detaches` | :674 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_effects` | :663 | `clo_opaque_run`, `eng_apply_call_do`, `eng_check_fn`, `eng_effect` |  |
| `g_s_elems` | :672 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_handkeeps` | :671 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_invokes` | :673 | `call_closure`, `eng_apply_call_do`, `eng_check_fn`, `run_cap_invokes` |  |
| `g_s_regions` | :680 | `eng_check_fn`, `eng_effect`, `region_effect` |  |
| `g_s_rmoves` | :681 | `eng_check_fn`, `eng_rmoves_ret` |  |
| `g_s_selfholds` | :684 | `eng_check_fn`, `eng_transfer`, `part_selfholds` |  |
| `g_s_shares` | :675 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_stale` | :676 | `eng_check_fn`, `eng_read` |  |
| `g_s_unw_sclos` | :664 | `eng_check_fn`, `eng_unw_note` |  |
| `g_s_unw_stores` | :665 | `eng_check_fn`, `eng_unw_note` |  |
| `g_sanitize_address` | :133646 | `walk_release` | Emission policy, set by main's --sanitize-address flag. |
| `g_scalarp_n` | :310 | `resolve_clone_hooks`, `walk_release` |  |
| `g_sealed_views` | :2688 | `__sealed_view_bind` |  |
| `g_seen_par` | :115723 | `__vec_drop_fn` | …and who first queued a key in its walk (__seen_parent): the path back to the question a yes was found on. |
| `g_seen_stamp` | :115720 | `__vec_drop_fn` |  |
| `g_seen_tab` | :115719 | `__vec_drop_fn` | A visited set per question without a table per question: each walk takes a fresh stamp (__seen_begin), and a k |
| `g_sh_pend` | :3308 | `mem_arg_consumption`, `walk_release` | A sealed representation's field handed to a function of the program not compiled yet: whether it changes that  |
| `g_sh_pend_n` | :3309 | `mem_arg_consumption` |  |
| `g_simd_defer` | :5168 | `walk_release` | `simd` functions held back until the module is complete (defer_multiversion): `<k>.ir` / `.n` / `.r` / `.p` →  |
| `g_simd_defer_n` | :5169 | `defer_multiversion`, `flush_simd_deferred`, `walk_release` |  |
| `g_simd_fns` | :5154 | `__crypto_fn_ir` | Every `simd` function emit_multiversion has written, by its IR name (`__nurl_fn.f`), space-separated. The spli |
| `g_sk_seen` | :120484 | `emit_cc_trace_fn` | Does a value of type `ty` reach such a handle, or a closure (whose captures its type does not name)? Memoised; |
| `g_slice_join_own` | :3095 | `__sym_snapshot` | A slice `?` join's ownership bit, for the call it is handed to straight (mem_arg_temps) and for an outer join  |
| `g_slicedrop_n` | :56814 | `emit_pending_slice_drops` | (Each emitted once: asked again — the drop glue walked to a fixpoint asks for more, a struct's slice field amo |
| `g_slot_names` | :3533 | `walk_release` | 1 under --slot-names (AGORA-1100): each binding's slot is named in a comment, `; nurl.slot %rN name line`, whe |
| `g_sm` | :762 | `__pp_init` |  |
| `g_sm_cur` | :845 | (init only) |  |
| `g_sm_dyn` | :815 | `eng_main` |  |
| `g_sm_edges` | :889 | `eng_check_module` |  |
| `g_sm_inlchk` | :818 | `core_note_panic_point`, `eng_main` |  |
| `g_sm_last_f` | :884 | `eng_check_module`, `sm_note` |  |
| `g_sm_last_r` | :888 | `eng_check_module`, `sm_note` |  |
| `g_sm_lend_at` | :840 | `eng_check_fn` |  |
| `g_sm_memforget` | :817 | `eng_main` |  |
| `g_sm_memtake` | :816 | `eng_main` |  |
| `g_sm_rd_head` | :896 | `eng_check_module` |  |
| `g_sm_readers` | :890 | `eng_check_module` |  |
| `g_sm_stamp` | :883 | `eng_check_module` |  |
| `g_sm_tmp` | :764 | `__pp_init` |  |
| `g_sm_version` | :861 | `eng_make_summary` |  |
| `g_sm_w` | :763 | `__pp_init` |  |
| `g_sound` | :70854 | `bck_sound` | The sound-and-complete rules (docs/SOUND_COMPLETE_PLAN.md): moves and borrows. Under development they run when |
| `g_source_snapshots` | :133661 | `__source_snapshots`, `walk_release` | Every source read (including deferred diagnostic excerpts and import replay) sees one snapshot of each file pe |
| `g_sp_bsvh` | :140123 | `__sp_extern`, `__sp_target` |  |
| `g_sp_bsvk` | :140122 | `__sp_target` |  |
| `g_sp_buf` | :107172 | `__tb_mark` | The spaces that put the first token of a re-lexed template line at its SOURCE column (__tb_pad). Tokens are jo |
| `g_sp_pin` | :140258 | `__sp_whole` |  |
| `g_sp_pq` | :140259 | `__sp_whole` |  |
| `g_sp_pqn` | :140260 | `__sp_whole` |  |
| `g_sp_rchg` | :133346 | `__sp_whole` |  |
| `g_split_fh` | :133364 | `__sp_emit_global` |  |
| `g_split_fill` | :133342 | `__sp_target` |  |
| `g_split_max` | :133336 | `walk_release` |  |
| `g_split_min` | :133337 | `walk_release` |  |
| `g_split_n` | :133335 | `__sp_parts`, `__sp_target`, `__sp_whole` | Partitioned emission — see "Partitioned emission" below. |
| `g_split_name` | :133339 | `__sp_emit_global` |  |
| `g_split_out` | :133338 | `walk_release` |  |
| `g_split_part` | :133341 | `__sp_target` |  |
| `g_split_priv` | :133343 | `__sp_target` |  |
| `g_split_rep` | :133344 | `__sp_target` |  |
| `g_split_repmask` | :133345 | `__sp_target` |  |
| `g_sq` | :339 | `__eng_ice` |  |
| `g_sq_cap` | :341 | `__eng_ice` |  |
| `g_sq_epoch` | :349 | `__eng_ice` |  |
| `g_sq_ht` | :342 | `__eng_ice` |  |
| `g_sq_ht_cap` | :343 | `__eng_ice` |  |
| `g_sq_ht_n` | :344 | `__eng_ice` |  |
| `g_sq_memo` | :348 | `__eng_ice` |  |
| `g_sq_n` | :340 | `__eng_ice` |  |
| `g_sq_tmp` | :345 | `__sq_ok` |  |
| `g_sq_tmp_cap` | :347 | `__sq_ok` |  |
| `g_sq_tmp_n` | :346 | `__eng_ice` |  |
| `g_srcx_on` | :4895 | `resolve_clone_hooks` | Source expressions (srcx): where a view's value came from, as an expression the walk evaluates once every summ |
| `g_st_free` | :590 | `st_copy`, `st_new` |  |
| `g_stmt_bare_lit` | :11860 | `__gen_stmt_level` | g_stmt_bare_lit — set by gen_stmt to 1 when the statement it just parsed was a bare numeric/string LITERAL in  |
| `g_stmt_bare_value` | :11887 | `__gen_stmt_level` | g_stmt_bare_value — the literal flag's general sibling (critic A2, the last silent prefix-arity cascade): set  |
| `g_stmt_col` | :11691 | `__gen_stmt_level`, `__skip_one_value`, `gen_block_ret` | g_stmt_col — column of the current statement's first token, captured alongside g_stmt_line. `die_stmt` anchors |
| `g_stmt_lex` | :11697 | `__gen_stmt_level`, `__lx_is_space` | g_stmt_lex — the lexer that statement came from, so a check deep in codegen that has no lexer of its own (__nc |
| `g_stmt_line` | :11684 | `__gen_stmt_level`, `__skip_one_value`, `gen_block_ret` | g_stmt_line — source line of the statement gen_stmt is currently parsing. Read by gen_ident's "unexpected toke |
| `g_stmt_line_done` | :70165 | `gen_stmt` | The line of the statement gen_stmt finished last: where what it discards is released (__udrop_release_tmp). |
| `g_str_idx` | :2298 | `emit_deferred_cstr`, `emit_str_global`, `gen_str_lit` |  |
| `g_str_syms` | :2299 | `walk_release` |  |
| `g_strict_arity` | :2569 | `walk_release` | strict-arity: the n-ary `&`/`\|` arity trap is an ERROR by default. The trap is the language's one documented f |
| `g_strict_borrowck` | :2557 | `walk_release` | `--strict-borrowck` (off by default) enables three additional checks: (1) aliased mutation through `. obj fiel |
| `g_struct_inst_syms` | :2361 | `walk_release` | <sname>__stparams → space-separated type-var names (e.g. "T" or "K V") <sname>__sbody    → raw body source inc |
| `g_struct_ll` | :5186 | `walk_release` | Every struct's LLVM field types, by IR name (`%` dropped), as its body lists them: what __ty_has_wide asks whe |
| `g_struct_tmp` | :3252 | `__csv_has`, `mem_arg_consumption`, `mem_clo_drop_discarded`, `resolve_clone_hooks` | The struct temporary with owned fields most recently returned by a call, as `<value> <%Type> <owned-field toke |
| `g_summaries_final` | :2638 | `mem_emit_arg_flags` |  |
| `g_super_obligations` | :2467 | `__coherence_register` |  |
| `g_sx` | :5131 | `__sx_enter` |  |
| `g_sx_at` | :5130 | `__sx_enter` |  |
| `g_sx_cnt` | :855 | `__sx_lookup`, `eng_prim`, `eng_prims_once` |  |
| `g_sx_ix` | :852 | `sx_new` |  |
| `g_sx_mode` | :854 | `__sx_lookup`, `eng_prims_once` |  |
| `g_sx_n` | :5129 | `__sx_enter` |  |
| `g_sx_next` | :857 | `eng_prims_once`, `sx_new` |  |
| `g_sx_none` | :860 | `sx_new` |  |
| `g_sx_one` | :859 | `__sx_set` |  |
| `g_sx_pend` | :853 | `eng_prims_once` |  |
| `g_sx_pick` | :856 | `__sx_lookup` |  |
| `g_sx_tmp` | :858 | `__sx_set` |  |
| `g_sx_virt` | :862 | `sx_new` |  |
| `g_sx_virt_at` | :863 | `sx_new` |  |
| `g_sxe_arc` | :3422 | `__ah_raise`, `__match_arc_mark`, `bck_arc_frozen_check`, `bck_borrow_begin` +4 | At the borrow walk: whether the value of the source expression being evaluated is a view of an Arc's payload — |
| `g_sxe_pos` | :72979 | `__src_mark`, `__sx_name_roots`, `bck_sx_arg_held`, `bck_sx_arg_sources` +8 | ── Source expressions in the walk ── The cursor of the evaluation in progress (bck_sx_sources), and whether it |
| `g_sxe_rvn` | :73012 | `__rvsrc_add`, `bck_ret_view_check`, `bck_walk_seq` | …and the sources a callee's walk answered its result views only through their elements (`2`, __rv_ask) in the  |
| `g_sxe_rvtab` | :73013 | `__rvsrc_add`, `walk_release` |  |
| `g_sxr_n` | :70279 | `__bck_sxr_note` | The lent arguments a call's walk reads where it runs (agora #604): the arguments of `( two ( string_data s ) ( |
| `g_sync_params_memo` | :67003 | `__fn_sync_params` |  |
| `g_syncrun_any` | :3433 | `__sync_req_params`, `resolve_send_checks` | Whether any parameter is run on several threads at once (`syncrun##`, resolve_send_checks): until one is, its  |
| `g_tail_reg` | :2304 | `__csv_has`, `emit_ret_value`, `mem_arg_consumption`, `resolve_clone_hooks` | The register the last `tail call` put its result in (gen_call): a return of exactly that value keeps its own ` |
| `g_target_x86` | :5234 | `walk_release` | Is the module for x86-64? The native default is the host's architecture, `--target=` names another, `--cpu-dis |
| `g_tb_buf` | :107199 | `__tb_mark` | ── Template text, built in one buffer ───────────────────────────── A function body kept for later (a generic  |
| `g_tb_cap` | :107200 | `__tb_mark` |  |
| `g_tb_top` | :107201 | `__tb_mark` |  |
| `g_tf_body` | :139408 | `__vctl_assume` |  |
| `g_tf_en` | :139407 | `__vctl_assume` |  |
| `g_tf_map` | :139410 | `__vctl_assume` |  |
| `g_tf_olen` | :139412 | `__vctl_assume` |  |
| `g_tf_out` | :139411 | `__vctl_assume` |  |
| `g_tf_st` | :139406 | `__vctl_assume` | ── Type definitions first ──────────────────────────────────────────  A named struct is printed where the gene |
| `g_tf_state` | :139409 | `__vctl_assume` |  |
| `g_thv_final` | :2685 | `walk_release` |  |
| `g_thv_memo` | :2684 | `__ty_own_view_p` |  |
| `g_thv_own` | :2683 | `__ty_own_view_p` |  |
| `g_thv_precise` | :2681 | `__held_fallback`, `__is_clo_capture`, `__mb_slice_tmp_flag`, `__note_vcopy` +6 |  |
| `g_thv_unknown` | :2686 | `__thv_named`, `__ty_own_view_p` |  |
| `g_trait_pending` | :2450 | `walk_release` | <Trait>__tparam           → trait's generic type-var name (e.g. "T") <Trait>__defaults         → space-separat |
| `g_trait_syms` | :2436 | `walk_release` | first registration. A `$`-imported impl is scanned once per importer, so the SAME (method, type) is registered |
| `g_trust_memo` | :66094 | `__trust_root` | ── Raw memory and `unsafe` (docs/SOUND_COMPLETE_PLAN.md, P1) ───────  The stdlib is the vouched-for base: its  |
| `g_trust_roots` | :66095 | `__trust_root` |  |
| `g_ts_all` | :117754 | `__may_hold_clo` | 1 while __may_hold_clo asks: every library handle's payload is followed, an Rc's and a Weak's too, as what a v |
| `g_ts_seen` | :117750 | `__res_children` | The thread-shared nodes a value of type `ty` holds (`\|` list; `*` for a closure). (A question's walk: each typ |
| `g_tyalign_unknown` | :5205 | `__ty_align`, `__ty_align_walk`, `gen_mem_align_at_most` | __ty_align's answers by LLVM type (`tyal##<type>` in g_impl_name_syms), kept only for a type whose every name  |
| `g_tyhw_gen` | :5200 | `__note_struct_field` | __ty_has_wide's answers by type (`tyhw##<type>` in g_impl_name_syms: no table of their own to allocate). A yes |
| `g_type_count` | :2528 | `store_closure_type`, `walk_release` |  |
| `g_type_emit_base` | :2531 | `walk_release` |  |
| `g_type_layouts` | :3157 | `walk_release` | Type layout metadata precedes cleanup decisions; IR definitions retain their source ordering. This table owns  |
| `g_udargs_set` | :3396 | `mem_arg_consumption` | 1 while `__last_call_udargs__` holds the arguments of the call made last (gen_call), so the next call clears i |
| `g_udfn_memo` | :3389 | `__udrop_fns`, `walk_release` | __udrop_fns's answers, per lowered type (the bar list, `-` for none). |
| `g_udrop_noinit` | :3044 | `__blit_ok`, `__mb_slice_tmp_flag`, `__sb`, `emit_or_chain` | Set by a `:` binding just before registering its value: the binding rule stores the drop flag itself, so regis |
| `g_udrop_tmpown` | :3107 | `__mb_slice_tmp_flag`, `__sb`, `emit_or_chain` | Set by a call's temporary given an owner of its own (h233, h330) just before registering it: its journal regis |
| `g_unsafe_fns` | :4357 | `gen_dyn_construct`, `scan_fn_sigs` | The functions declared `unsafe` (name → 1; 0 until the first one). |
| `g_unsafe_list` | :4431 | `mem_velem_tag` |  |
| `g_unsafe_report` | :4430 | `walk_release` |  |
| `g_unsafe_seen` | :4433 | `mem_velem_tag`, `walk_release` | The report's lines so far, as keys: one asked twice is listed once. |
| `g_unw_cn` | :5118 | `mem_arg_consumption` | The callee gen_call_body resolved (`` for a closure value), and which call it was: the lexer and where the cal |
| `g_unw_memo` | :666 | `eng_check_fn` |  |
| `g_unw_rt` | :667 | `__eng_unw` |  |
| `g_unw_want` | :5121 | `mem_arg_consumption` | …asked only of the call that starts at g_unw_want (one that may unwind; -1 none): gen_call sets it around its  |
| `g_unw_who` | :5127 | `mem_arg_consumption` |  |
| `g_unw_wlex` | :5128 | `mem_arg_consumption` |  |
| `g_use_argxfer` | :2905 | `mem_emit_string_arg_transfers`, `mem_sink_str_arg` |  |
| `g_use_clear_if` | :2899 | `mem_udrop_flag_clear_if` | Whether this module calls the drop-flag helpers (emitted at module end). |
| `g_use_clo_cloneif` | :3225 | `__clo_tmp_settle`, `__ret_blk_exit_flush`, `mem_retclo_take_call` | Is __nurl_clo_cloneif used (emitted at module end)? |
| `g_use_drop_range` | :2916 | `emit_pending_slice_drops`, `gen_mem_drop_range`, `gen_mem_move_drop` | A module that drops a range of elements (`mem_drop_range`), or a Vec whose elements may run a destructor of th |
| `g_use_hown` | :2906 | `emit_dyn_method_thunk`, `mem_capture_hown`, `mem_publish_hown` |  |
| `g_use_jdrop_rawstr` | :2922 | `mem_ret_guard_rawstr` | A fresh raw string result was journaled by its slot (mem_ret_guard_raw): `@__jdrop_rawstr`, its thunk, is writ |
| `g_use_jslice` | :2919 | `mem_journal_push_slice_buf` | A slice that owns its elements was journaled with them (nurl_journal_push_slice, agora #509): declared at modu |
| `g_use_ownstr` | :204 | `__ret_blk_exit_flush`, `mem_clo_ret_own_str` |  |
| `g_use_ownstr_if` | :205 | `__ret_blk_exit_flush` |  |
| `g_use_sinkstr` | :201 | `mem_sink_str_arg` |  |
| `g_use_slot_take` | :2909 | `mem_vget_consume`, `mem_vget_field_consume` | A vec_get payload taken out by its own bytes (nurl_vec_slot_take_if): its declaration, emitted at module end o |
| `g_use_sltmask8` | :206 | `mem_propagate_call_ret_markers` |  |
| `g_use_taken_check` | :2901 | `__clo_taken_check` | …and the taken-capture check (__clo_taken_check, agora #463). |
| `g_use_vec_drop_dtor` | :2923 | `__vec_drop_fn` |  |
| `g_user_drop_seen` | :1018 | `__coherence_register`, `emit_dyn_drop_fn` | 1 once the program declares a `% Drop` impl of its own (scan_impl_decl): until then no type has one, and the q |
| `g_ut_gen` | :4561 | `bck_unsafe_ctx` |  |
| `g_vabi_tab` | :5160 | `__sp_parts`, `__vabi_note` | The ordinary functions whose signature carries a wide value by value (__fn_vecsig, __vabi_sig), by IR name: a  |
| `g_vb_arm_pub` | :4811 | `__sym_snapshot`, `emit_or_chain` | The next `?` / `??` is a bare arm of a join in a value block (agora #836): it publishes what its arms lent for |
| `g_vb_marks` | :3447 | `__vb_close`, `resolve_clone_hooks` |  |
| `g_vb_on` | :3445 | `gen_block_expr` | A value block's names end at its `}` (agora #575; the helpers and the account are above gen_block_expr). |
| `g_vb_sd` | :3446 | `gen_block_expr` |  |
| `g_vcall` | :5187 | `walk_release` |  |
| `g_vcall_n` | :5188 | `__vcall_thunk`, `walk_release` |  |
| `g_vcall_site` | :5189 | `__vabi_wcall_line`, `__vcall_thunk` |  |
| `g_vctl_as` | :136676 | `__vctl_assume` | The line `F.ctl`'s body (AGORA-1165) writes ahead of each branch into a loop, stating its blocks there (__vctl |
| `g_vctl_seen` | :4385 | `mem_arg_consumption`, `mem_note_velem`, `resolve_clone_hooks` | Set by a call to nurl_vctl_data; the let that binds its result marks the pointer `__velem` (its element access |
| `g_vis_file_gen` | :4560 | `vis_set_current_src_file` |  |
| `g_vis_inst_targs` | :3598 | `__inst_on_demand` | The type arguments of the generic struct being instantiated (its field types are parsed in a pseudo-file); see |
| `g_vis_readback` | :3603 | `__libh_targ` | Nonzero while the compiler reads back a type it recorded itself (a library handle's type argument, __libh_targ |
| `g_vis_syms` | :4343 | `walk_release` |  |
| `g_vk_assume_on` | :1006 | `bck_diag_vbuf_self`, `nurlc_print_help` | While the parked walks run (resolve_deferred_borrowck), a `dyn` impl whose walk has not answered yet is taken  |
| `g_vk_assumed` | :1007 | `__vk_of_d`, `bck_diag_vbuf_self` |  |
| `g_vk_assumptions` | :1008 | `bck_diag_vbuf_self` |  |
| `g_void_reason` | :2365 | `__sym_snapshot`, `__void_reason_clear`, `emit_or_chain`, `int_width` |  |
| `g_vp_active` | :4754 | `mem_arg_consumption` | …and the call whose arguments are being compiled now (0: none): a call nested in another's arguments keeps its |
| `g_vp_seq` | :4751 | `mem_arg_consumption` |  |
| `g_vp_tag` | :4750 | `mem_arg_consumption` | The call whose own `vpass` rows are being stashed (0: none). Their line field is `LINE.SEQ` then: atoll reads  |
| `g_walk_err_at` | :2787 | `walk_err_note` | capture hooks no-op so closure statements do not inline into the enclosing function's list (so closure scopes  |
| `g_walk_owns` | :329 | `resolve_unw_refills`, `walk_release` |  |
| `g_walk_raw_only` | :2746 | `walk_release` | 1 (`--walk-raw-only`): g_bck_rec_off is set per function, rows recorded only in a body that may use raw memory |
| `g_wide_struct` | :5192 | `__note_struct_field`, `__udrop_regty` | Set once a struct field is itself a wide vector: from then on every function is looked at for indirect calls p |
| `g_win_done` | :3236 | `__csv_has`, `bck_flush_moves`, `mem_arg_consumption`, `resolve_clone_hooks` | Calls completed since the walk last recorded a statement's effects. |
| `g_ws_syms` | :865 | `eng_main` |  |
| `g_wv` | :335 | `__eng_ice` | ── Ownership engine (docs/dev/CORE_IR.md §7, AGORA-863) ───────────── The rule table of tools/ncore/RULES.md o |
| `g_wv_cap` | :337 | `__eng_ice` |  |
| `g_wv_freed` | :338 | `__eng_ice` |  |
| `g_wv_n` | :336 | `__eng_ice` |  |
| `g_xl_cap` | :5140 | `bck_xl_resolve` |  |
| `g_xl_depth` | :5136 | `bck_xl_declare`, `bck_xl_resolve` | The frame depth and renames of the lexical scopes the borrow walk's rows are translated in (bck_xl_declare_id) |
| `g_xl_nser` | :5141 | `bck_xl_declare`, `bck_xl_resolve` |  |
| `g_xl_op` | :5139 | `bck_xl_resolve` |  |
| `g_xl_ren` | :5137 | `bck_xl_resolve` |  |
| `g_xl_ss` | :5138 | `bck_xl_resolve` |  |
| `g_zdu_cut` | :1020 | `__zero_drops_user`, `__zero_drops_user_walk` | (__zero_drops_user: the walk now asked was cut short by its depth guard.) |

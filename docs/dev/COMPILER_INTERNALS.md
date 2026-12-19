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
buffer after discarding incomplete output. `tools/tests/test_compiler_cleanup.py`
checks under the sanitizers that a rejected compilation emits no IR and leaks
nothing.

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
[ADR 0004](../adr/0004-ownership-engine-over-core-ir.md): variables and statements in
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
| `g_agg_arg_lend` | :5136 | `mem_arg_consumption` | 1 while the call argument being compiled is an aggregate literal its callee may hand back whole (gen_call); ge |
| `g_agg_fpfx_st` | :4810 | `__gen_field_store_body`, `__mb_slice_tmp_flag` | Where a struct literal generated now goes (gen_agg_lit's agg_fpfx): 0 bound by a name, 1 a path not known, 2 t |
| `g_agg_lit_lends` | :338 | `__mb_slice_tmp_flag`, `mem_udrop_alias_lend` |  |
| `g_agg_ret_n` | :2450 | `__csv_has`, `emit_ret_value`, `resolve_clone_hooks` | How the returns of the body being compiled reach its exit (emit_ret_value): how many stored an aggregate into  |
| `g_al_seen` | :939 | `eng_fn_begin` |  |
| `g_alias_rewritten` | :263 | `collect_alias_targets` | (AGORA-1372) The files read as an import alias rewrote them (each of the module's own names prefixed, alias_re |
| `g_alias_tab` | :40714 | `__alias_tab` | The aliased imports' table (see __import_eff_src): the lexer reads a module's second spelling from it. 0 until |
| `g_all_tparams` | :278 | `__note_tparams` | (AGORA-1371) Every name a generic declares as a type parameter - a generic function's, a generic struct's or e |
| `g_alp_n` | :4705 | `__roots_have_param` |  |
| `g_alr_n` | :4698 | `__payload_of_frame` |  |
| `g_am_cond` | :2757 | `__sym_snapshot`, `resolve_clone_hooks` |  |
| `g_am_exited` | :2756 | `__rp_exit`, `resolve_clone_hooks` | For a raw string parameter the function may take over (its entry registration, __journal_sink_str_params): whe |
| `g_amv_cur` | :69008 | `amv_close`, `bck_is_heap_lty` | Phase 2: an immutable `: T b a` whose RHS is a bare identifier naming a non-parameter heap binding moves `a` — |
| `g_amv_src` | :69009 | `bck_is_heap_lty` |  |
| `g_arcp_any` | :3539 | `__arcp_note` | Whether any callee takes an Arc (`arcp##`, §6.5), and whether the function being compiled has handled one (gen |
| `g_arg_dyn_box` | :3190 | `gen_dyn_construct`, `mem_arg_consumption`, `mem_arg_temps` | An argument that is `( dyn Trait v )`: the box is a temporary of the call (mem_arg_temps); gen_dyn_construct s |
| `g_arg_ident_log` | :2632 | `__place_field_ok`, `mem_arg_consumption` | --strict-borrowck only: every binding NAME read while generating the current call argument, including reads ne |
| `g_arg_join_set` | :3252 | `mem_arg_consumption`, `mem_arg_temps` | Set when a `?` / `??` argument's ownership bit waits in `__argtmp_joinown__` for mem_arg_temps (agora #174): t |
| `g_arg_litown_set` | :3247 | `mem_arg_consumption`, `mem_arg_temps` | Set when a literal argument's owned fields wait in `__argtmp_litown__` for mem_arg_temps: the symbol is writte |
| `g_arg_slc_join` | :3264 | `mem_arg_consumption` |  |
| `g_arg_slc_set` | :3263 | `mem_arg_consumption` | …and that bit for the argument being collected, a `?` join's: set where its value is generated, read where its |
| `g_argtmp_inert` | :332 | `mem_arg_temps` |  |
| `g_argtmp_udrop_n` | :3556 | `mem_arg_temps`, `mem_drop_arg_temps` | How many call temporaries mem_arg_temps listed for a release swept as a `% Drop` call (`__argtmp_udrop__`) tha |
| `g_arm_call` | :5013 | `emit_or_chain`, `mem_arm_hown`, `mem_arm_hown0` | The call whose answer mem_arm_hown last handed back as the arm's bit (`callee`, a non-generic call's own `@.__ |
| `g_arm_fresh` | :5009 | `mem_arm_hown`, `mem_arm_hown0` |  |
| `g_arm_qval` | :5144 | `__sym_snapshot`, `emit_or_chain` | 1 from gen_match to the `?` / `??` that is an arm's whole value, in a match whose value is taken: that join's  |
| `g_arm_valu` | :5140 | `__sym_snapshot`, `emit_or_chain` | 1 while mem_arm_hown asks about an arm of a join whose value is taken (gen_cond's c_valu, gen_match's m_val):  |
| `g_at` | :138015 | `__ext_collects` | ── Which functions run inside a recover extent ───────────────── |
| `g_auto_drop_strings` | :4490 | `walk_release` | Phase 2B auto-drop-strings feature flag. Default ON. Compiler's own source uses patterns (strings stored via n |
| `g_av_all` | :938 | `eng_fn_begin` |  |
| `g_av_key` | :694 | `av_make` |  |
| `g_av_none` | :615 | `eng_fn_begin` |  |
| `g_bck` | :2720 | `walk_release` |  |
| `g_bck_ab_any` | :3587 | `bck_analyze`, `bck_borrow_begin`, `bck_walk_seq` | Whether any borrow of this function's walk is one of a payload (`ab_`). |
| `g_bck_ah_any` | :3591 | `__ah_mark`, `bck_analyze` | …and whether any owner of its walk holds views of one (`ah_`): a Vec, a map, a struct a payload view was store |
| `g_bck_ajn` | :3209 | `__bck_arm_join` | The value `?`s whose arms' stores are kept apart (agora #757, __bck_arm_join): a counter for their ids, and ho |
| `g_bck_ajp` | :3213 | `__bck_arm_join`, `__bck_flush_arm_joins`, `bck_fn_begin` |  |
| `g_bck_ans_union` | :213 | `__bck_rows` |  |
| `g_bck_bind_owns` | :66172 | `__blit_ok`, `__word_count`, `bck_flush_moves` | …and 1 while gen_let records a binding that owns its value — not one a call lent it (g_bck_rhs_lend), whose dr |
| `g_bck_bind_scalar` | :66158 | `bck_flush_moves` | Set by bck_record_binding for its row: 1 when the binding holds no heap value and no address (a scalar), so no |
| `g_bck_bind_sown` | :66189 | `__blit_ok`, `bck_flush_moves` | …and 1 when it is an `s` that owns the buffer it points at (field 5 `o`): a tracked owned string, every assign |
| `g_bck_bind_udrop` | :66165 | `bck_flush_moves` | …and 1 when an owner that may hold views (class 3) holds a value with a `% Drop` of the program's own that may |
| `g_bck_bind_wview` | :66160 | `bck_flush_moves` | …and 1 when that view owns nothing (field 5 `w`, bck_record_binding). |
| `g_bck_br_next` | :4906 | `bck_walk_seq` | What the borrow a borrow row begins is a copy of (bck_byte_root), handed to bck_borrow_begin; -1 for none know |
| `g_bck_brev_id` | :4910 | `bck_analyze`, `bck_br_event` | The binding whose `let` / `=` row the walk is in, and what it was a copy of before that row (bck_br_event): th |
| `g_bck_brev_prev` | :4912 | `bck_br_event`, `bck_br_set` | (-2: not read yet — read at the event's first mark, bck_br_set.) |
| `g_bck_brw_on` | :2787 | `bck_note_borrow`, `bck_note_moved_field`, `bck_record` | Whether bck_note_borrow puts a source expression (g_bck's `brwsx`) on the borrow row it records (field 8), for |
| `g_bck_bty_any` | :4777 | `bck_analyze`, `bck_bind_row` | …and some owner that may hold views was bound with its struct type known (`bty_`, __bck_field_owns). |
| `g_bck_bvr_any` | :4864 | `__bck_enders_note`, `bck_analyze` | 1 once a call's row of the function walked ended a binding (`bvr_`, __bck_enders_note): only then is there ano |
| `g_bck_bxf_any` | :4806 | `bck_analyze`, `bck_borrow_transfer`, `bck_walk_seq` | …and whether it has moved a borrow onto a field path (`bxf_`, bck_borrow_transfer's direct mode): its owner's  |
| `g_bck_cap_names` | :2654 | `__csv_has`, `bck_clear_cap_name`, `bck_fn_begin` | Names of `:`-bound closures in the CURRENT function whose capture list is non-empty — the allocation-free pre- |
| `g_bck_cap_via` | :2665 | `__bck_rows`, `__csv_has`, `bck_fn_begin`, `bck_opaque_param_run` | `<handle> <closure>` pairs for the current function: which closure binding made a captured handle reachable at |
| `g_bck_close` | :72536 | `bck_kill_stored_in_d` | The close marker of every open marker, found once per walk with a stack per bracket kind: the walk asks for th |
| `g_bck_closure_depth` | :2920 | `__csv_has` |  |
| `g_bck_cuo_any` | :5247 | `bck_analyze`, `bck_handle_match` | 1 once this walk recorded the owner of a `??` payload cursor (`cuo_`): bck_sx_name asks a name past its arm on |
| `g_bck_cuo_sweep` | :5249 | `bck_borrow_sweep` | 1 while a sweep goes on through a part's owner (bck_borrow_sweep). |
| `g_bck_cv_leaf` | :66211 | `bck_walk_seq` | Set while the walk asks what a value stored into a closure's capture views (bck_sx_name's `cv_` leaves; agora  |
| `g_bck_cw0` | :4842 | `bck_cursor_watch` |  |
| `g_bck_cw1` | :4843 | `bck_cursor_watch` |  |
| `g_bck_cw2` | :4844 | `bck_cursor_watch` |  |
| `g_bck_cw3` | :4845 | `bck_cursor_watch` |  |
| `g_bck_cwn` | :4841 | `bck_cursor_watch` | …and the ids a row may concern them through (bck_cursor_watch): up to four in `g_bck_cw0`…`g_bck_cw3` (`g_bck_ |
| `g_bck_dep_ret` | :5209 | `__ret_blk_exit_flush`, `bck_fn_begin` | (…and whether the function has any such return by dependencies — what bck_local_source asks of an owner a clos |
| `g_bck_depth` | :2729 | `__bck_arm_block`, `__csv_has`, `__ret_blk_exit_flush`, `bck_block_enter` +2 |  |
| `g_bck_dg` | :2726 | `bck_add`, `bck_add_word`, `bck_put` | A digest of g_bck's content, kept while a loop is walked (bck_put): the XOR of one hash per key and value, so  |
| `g_bck_dlx_line` | :2868 | `bck_join_giveback` |  |
| `g_bck_dlx_p` | :2867 | `bck_join_giveback` |  |
| `g_bck_dser` | :5309 | `bck_alias_step` |  |
| `g_bck_elx_any` | :4902 | `__bck_elx_note`, `bck_analyze` |  |
| `g_bck_end_elem` | :4861 | `__bck_cursor_views_end`, `bck_borrow_sweep0` | 1 while bck_view_end ends the views recorded of an owner for a buffer of one of its ELEMENTS moving (a view ta |
| `g_bck_end_eonly` | :4849 | `__bck_fe_moved_out`, `bck_borrow_sweep0`, `bck_cursor_edit` | Set while a borrow end comes from elements dropped or replaced (not the value itself): an owner holding a clos |
| `g_bck_end_fcx` | :4873 | `bck_borrow_sweep0` | …and the cursor of the `~` loop whose own element's buffer moves (`fcx_` of the element the change went throug |
| `g_bck_end_hc` | :5232 | `bck_borrow_sweep0` | 1 while a copy of an owner's own handle grown ends the views through its elements: a `~` loop's cursor over an |
| `g_bck_end_predefer` | :66183 | `bck_join_giveback` | While bck_end_post_defer ends what an exit releases before its defers: whether the caller's storage is left vi |
| `g_bck_end_thru` | :4869 | `bck_borrow_sweep0` | 1 while bck_borrow_end ends the borrows of an owner for a change made THROUGH a borrow of one of its elements  |
| `g_bck_end_views` | :209 | `bck_join_giveback` |  |
| `g_bck_end_wid` | :4875 | `bck_borrow_sweep0` | …and that borrow itself (bck_br_survives): -1 for none. |
| `g_bck_end_wroot` | :4853 | `__bck_fe_moved_out`, `bck_borrow_sweep0` | …and, when the elements changed through a borrow, what that borrow's bytes are a copy of (bck_byte_root): a bo |
| `g_bck_end_wroot_id` | :5244 | `bck_borrow_sweep0` | The binding a growth sweep went through, `wroot` (agora #580). |
| `g_bck_ending` | :66175 | `bck_join_giveback` | The ids a scope's end has released so far, as it releases them (bck_scope_drop): dropped already, not after wh |
| `g_bck_epy_any` | :4818 | `bck_handle_match` | A `??` arm's payload read in place out of a program enum's binding (`epy_` + owner: the payloads, bck_handle_m |
| `g_bck_err_note` | :66179 | `__bck_dlx_note`, `__bck_inv_src_read`, `bck_note_may_own`, `bck_walk_seq` | A sentence the next borrow-check error ends with (bck_emit_error): what the read it names is, where that is no |
| `g_bck_errors` | :2925 | `__ptr_stale_warn`, `__ptr_stale_warn_at`, `bck_note_may_own` |  |
| `g_bck_fdo_any` | :5229 | `__bck_fe_take_begin`, `__bck_fe_take_end`, `bck_analyze` | …and how many of those loops hold what they iterate now: g_bck's `fdo`, which no row of their bodies may read  |
| `g_bck_fdr_any` | :5226 | `__bck_fdr_add`, `bck_analyze` | Whether a `~` loop of that function moves its element out: the elements of those loops being walked are g_bck' |
| `g_bck_fe_live` | :4834 | `bck_analyze`, `bck_walk_seq` | …and how many `~` loops are being walked: only inside one can a borrow's end reach a loop's element (`feb_`, b |
| `g_bck_fep_any` | :4837 | `__fe_owner_note`, `bck_analyze` | …and whether one was filed under a path (`feoallp`, __fe_owner_note): the end of a binding holding that path e |
| `g_bck_fevar` | :3134 | `bck_block_enter`, `bck_fn_begin`, `gen_foreach` | A `~ x xs` loop's element binding is waiting for its body's block row (`pending_fevar` in g_bck names it). |
| `g_bck_fmv_any` | :5222 | `__bck_empties_mark`, `__bck_fe_take_end`, `__bck_unw_takes`, `bck_analyze` +2 | Whether a callee took a field path in the function being walked: its ids, one a word, are g_bck's `fmv`, asked |
| `g_bck_fn` | :211 | `__bck_answers`, `__bck_rows`, `__csv_has` |  |
| `g_bck_fq` | :5047 | `bck_walk_seq` | The order field readers were bound in, for bck_fview_take (agora #387). |
| `g_bck_fv_any` | :5049 | `bck_analyze`, `bck_walk_seq` | Was a field viewer (`fb_`) bound in this function at all? |
| `g_bck_gen` | :2859 | `bck_analyze` |  |
| `g_bck_has_borrow` | :71279 | `__bck_fe_cursor_bind`, `__fe_owner_note`, `bck_analyze`, `bck_borrow_begin` +2 | Set once a function records a borrow: only then does the walk compare states row by row to end borrows whose s |
| `g_bck_has_cursor` | :4792 | `bck_analyze`, `bck_handle_match` | …and whether it has bound a `??` arm's payload as a cursor over the option binding it matched (bck_handle_matc |
| `g_bck_has_cv` | :66212 | `bck_analyze`, `bck_walk_seq` |  |
| `g_bck_has_defers` | :2865 | `bck_analyze` |  |
| `g_bck_has_deps` | :4754 | `bck_analyze`, `bck_dep_add` | Whether this function's walk has recorded any view dependency (bck_dep_add), and statement `vpass` rows pendin |
| `g_bck_has_paths` | :71281 | `bck_alias_step`, `bck_analyze` | Set once a function interns a field path (`s.items`, bck_intern). |
| `g_bck_hc_any` | :4795 | `bck_analyze`, `bck_walk_seq` | …and whether it has marked a borrow a copy of an owner's own handle (`hc_`, bck_view_end_via): a `let` clears  |
| `g_bck_held_any` | :73431 | `__bck_seed_held`, `bck_analyze` | 1 once the function walked has a parameter's pseudo (__bck_seed_held): only then can a holder hold a copy of a |
| `g_bck_hn_any` | :73435 | `bck_analyze`, `bck_sx_handle_mark` | 1 once the function walked has a copy of an element's handle among its sources (`~^id`, bck_sx_handle_mark): o |
| `g_bck_ho_any` | :4799 | `bck_analyze`, `bck_xlate_row1` | …and whether codegen handed an owner's old value to a borrower for certain (`pendho` rows, bck_note_handover;  |
| `g_bck_hr_any` | :4815 | `__bck_hr_set`, `bck_analyze` | …and once a binding was marked a copy of another's handle or a part of one (`hr_`, __bck_hr_set): a `let` clea |
| `g_bck_inew` | :5310 | `bck_alias_step` |  |
| `g_bck_inn` | :2863 | `bck_alias_step`, `bck_analyze` | intern table — bumped per bck_analyze so entries from earlier functions read as misses without any table clear |
| `g_bck_inp_any` | :5261 | `bck_analyze` | …and whether it has an `inout` parameter (g_bck's `inp`, their ids): each exit hands those back to the caller  |
| `g_bck_iter_live` | :5164 | `__csv_has`, `bck_fn_begin`, `bck_iter_enter`, `bck_iter_exit` | 1 while the code being compiled sits in a `~` loop over a container (`iter_containers` in g_bck is not empty): |
| `g_bck_jgb_any` | :4812 | `bck_analyze`, `bck_walk_seq` | Set once a `:` binding of a `?` / `??` took an owner (bck_join_giveback). |
| `g_bck_let_jv` | :2784 | `__blit_ok` | …and whether that right-hand side was a join or a value block: a borrow of it is a copy of the handle an arm o |
| `g_bck_let_sx_last` | :2779 | `__blit_ok` | The last `let`'s right-hand source expression (g_bck_rhs_sx), kept past its row: a join it bound is followed b |
| `g_bck_loop_defers` | :2866 | `bck_analyze` |  |
| `g_bck_lpa_any` | :5242 | `bck_analyze`, `bck_take_plend` | 1 once a binding was bound to what a borrow lent (`lpa_`, agora #580). |
| `g_bck_match_sx` | :3593 | `bck_record`, `emit_or_chain` | The source expression of the call a `match` row matches (gen_match). |
| `g_bck_nch_any` | :73396 | `__src_mark_nc`, `bck_analyze` | …and whether any handle copy was marked one an owner cannot copy in (`nch_`, __src_mark_nc) — none: __src_drop |
| `g_bck_nosib` | :4784 | `bck_borrow_transfer` | …and whether bck_borrow_transfer is re-pointing a dependency this very row made at the value moved in (a value |
| `g_bck_nrows` | :71288 | `bck_kill_stored_in_d` |  |
| `g_bck_own_params` | :207 | `__bck_answers`, `__bck_rows`, `__csv_has` |  |
| `g_bck_ownerless` | :2857 | `__bck_flush_ppends`, `bck_stash_store`, `bck_take_owner_stores` |  |
| `g_bck_pbo_any` | :5258 | `bck_analyze`, `bck_borrow_sweep0` | 1 once a walk saw a field of a borrowed copy taken by its reader (`pbo_`, bck_fview_take): its write-back is o |
| `g_bck_pcap` | :71294 | `bck_alias_step` |  |
| `g_bck_pm_slot` | :43935 | `__strget_loop_warn` |  |
| `g_bck_pn` | :71293 | `bck_alias_step` |  |
| `g_bck_pr` | :71292 | `bck_alias_step` | Per id of the function analysed now: the binding it belongs to (itself unless a field path) and a path's spell |
| `g_bck_pvpass_n` | :4913 | `__vself_place`, `bck_flush_vpass`, `bck_side_lists_put`, `bck_side_lists_take` +6 |  |
| `g_bck_pvt_any` | :4820 | `__pvt_note` | (`pvt_<name>@<line>` → `pvar_<id>`: a program enum payload's variant, gen_match.) |
| `g_bck_quiet` | :212 | `__bck_hr_drop_owner`, `__bck_rows`, `resolve_unw_refills` |  |
| `g_bck_rcap` | :71289 | `bck_kill_stored_in_d` |  |
| `g_bck_rcf_any` | :4825 | `__bck_rcf_link`, `bck_analyze` | Some binding of this function is an `rc_clone` of another: their Rc is one value, a family (`rcr_` the family' |
| `g_bck_rcf_busy` | :4830 | `bck_dep_add` |  |
| `g_bck_rcix` | :3571 | `__dyn_impl_tys`, `walk_release` | g_bck_rcty by key — `name=`, `name~=`, `name+=` — each the bar list of what was noted under it (__bck_rc_note) |
| `g_bck_rcix_ok` | :3572 | `__bck_rows`, `__csv_has`, `__dyn_impl_tys`, `bck_fn_begin` |  |
| `g_bck_rcty` | :1040 | `__bck_rows`, `__csv_has`, `__udrop_fns`, `bck_fn_begin` | The bindings and field paths of the function being walked that hold an `Rc` handle, as `name=type` words (bck_ |
| `g_bck_rd_slot` | :43934 | `__strget_loop_warn` | Byte length of one of g_bck's statement lists (`reads`, `pmoves`) in O(1): g_bck is one flat scope that never  |
| `g_bck_rec_off` | :2880 | `resolve_clone_hooks`, `walk_release` | >0 while the borrow checker's capture hooks must not record. Used to be spelled `g_bck_closure_depth != 0`, wh |
| `g_bck_ret_dep` | :5205 | `__ret_blk_exit_flush`, `__skip_one_value` |  |
| `g_bck_ret_guard` | :2864 | `bck_join_giveback`, `bck_walk_seq` |  |
| `g_bck_ret_line` | :2869 | `bck_walk_seq` |  |
| `g_bck_ret_sx` | :5204 | `__ret_blk_exit_flush`, `__skip_one_value` | The source expression of a returned view (field 8 of its `ret` row), and 1 when it is an owner returned by nam |
| `g_bck_ret_whole` | :5218 | `__ret_blk_exit_flush`, `__skip_one_value` | The bare binding a `^` hands back whole (`^ h`, not `^ . h f`): the ret row's name field, so the walk can ask  |
| `g_bck_rhs_callee` | :66195 | `__blit_ok`, `__word_count` | The call a `let` / `assign` binds the result of (field 6 of its row): a lend the walk learns from the callee's |
| `g_bck_rhs_fview` | :5043 | `__mem_udrop_bind_flag` | A field viewer's path a binding bound from it inherits (agora #271). |
| `g_bck_rhs_lend` | :67216 | `__blit_ok`, `__word_count` | Set by a binding whose right-hand side is a call: the sources a borrow of its result has (bck_call_lend_srcs); |
| `g_bck_rhs_path` | :5041 | `__blit_ok`, `bck_note_borrow` | …and the path a binding's field-read right-hand side named (`: T n . h name` → `h.name`): what a borrow decide |
| `g_bck_rhs_sx` | :66198 | `__blit_ok`, `__word_count` | The source expression of a `let` / `assign`'s right-hand side (field 8 of a view's row, g_srcx_on): its source |
| `g_bck_rk` | :71287 | `bck_kill_stored_in_d` | …and each row's kind code (bck_kind_code). |
| `g_bck_rlen` | :71285 | `bck_kill_stored_in_d` |  |
| `g_bck_row_at` | :4761 | `bck_analyze`, `bck_walk_seq` | …and its index: whether a statement there runs on every path through the function — a row of the body's own se |
| `g_bck_row_ln` | :4757 | `bck_walk_seq` | The line of the row the walk is at, for a check that only one row's own events may make: bck_diag_self_view's. |
| `g_bck_rows` | :71284 | `bck_kill_stored_in_d` | The rows of the function being walked (bck_explode / bck_rec): copies and their lengths. |
| `g_bck_rows_ix` | :210 | `__bck_rows`, `bck_analyze` |  |
| `g_bck_rva_any` | :73425 | `__bck_rva_add`, `__bck_rva_set`, `bck_analyze` | Whether a binding of this function's walk was bound to such an answer (`rva_`). |
| `g_bck_rvs_any` | :4829 | `bck_ret_view_check` | Some walk has answered that its function hands back a value viewing its own fields (`.rel` in g_fn_rviews): on |
| `g_bck_sc` | :5315 | `__cursor_src_of` |  |
| `g_bck_sc_cap` | :5314 | `__cursor_src_of` |  |
| `g_bck_sc_n` | :5313 | `__cursor_src_of`, `bck_walk_seq` | The blocks the walk is in, innermost last (bck_scope_push): rows [lo, hi) of each, and whether it is a loop's  |
| `g_bck_sfo_any` | :4774 | `bck_analyze`, `bck_walk_seq` | Some store has put an owner into a field path whose id it knows (`sfo_`, bck_sx_name; agora #563). |
| `g_bck_stmt_line` | :70571 | `gen_stmt` | The line of the statement being compiled, innermost — kept apart from g_stmt_line, which the diagnostics ancho |
| `g_bck_sva_root` | :4771 | `bck_borrow_sweep0` | The call row being swept now (bck_borrow_sweep0: a `pendcall`, `pendkeep` or `pendfield` row): its argument's  |
| `g_bck_sva_wid` | :4785 | `bck_borrow_sweep0` |  |
| `g_bck_svr_any` | :4780 | `__bck_sv_carry`, `bck_analyze` | …and one put a value that views its own fields into a container's element (`svr_`, __bck_sv_carry / __bck_sv_i |
| `g_bck_sx_elix` | :4903 | `bck_sx_row_sweep` |  |
| `g_bck_sx_gen` | :2858 | `bck_walk_seq` |  |
| `g_bck_sx_wid` | :4881 | `bck_borrow_sweep`, `bck_sx_row_sweep` | While a row named by a source expression (`@sx`) is swept for one storage it is (bck_sx_row_sweep): that bindi |
| `g_bck_sxl_on` | :4896 | `bck_analyze`, `bck_xlate_row1` | …and whether the function walked has a pending row named by a source expression (`@sx`, set as its rows are tr |
| `g_bck_udrop_any` | :66168 | `bck_analyze`, `bck_kill_stored_in_d`, `bck_xlate_row1` | …and 1 once a row of the function being walked marks one (bck_xlate_row): only then does a return ask its drop |
| `g_bck_vbk_any` | :4890 | `bck_analyze`, `bck_view_bind` | 1 once a view of a binding's own block alone was bound (`vbk_`). |
| `g_bck_vex_any` | :4901 | `bck_analyze`, `bck_view_bind` | …and once a view of one element of a binding, by a number literal, was (`vex_`, `R:K`; the ids in `vexids`), a |
| `g_bck_view_reads` | :66191 | `bck_flush_moves` | What a view binding's right-hand side read (bck_record_binding). |
| `g_bck_vs_any` | :4764 | `__vk_note_self`, `__vk_note_self_panic`, `bck_analyze` | Whether this walk has noted a parameter left viewing its own storage (`vscand`, __vk_note_self; agora #584). |
| `g_bck_vs_pend` | :4789 | `__csv_has`, `__vself_place`, `bck_flush_moves` | …and whether a call's `sK` rows wait, unflushed, on the statement's lists (__vself_place): a `?`'s condition,  |
| `g_bck_watch` | :2728 | `bck_analyze`, `bck_loop` | Loops being walked, nesting included; g_bck_dg follows writes only while > 0. |
| `g_bcls_memo` | :4726 | `walk_release` | A binding class per LLVM type (bck_bind_class), and the trusted-file answer for the current source file (bck_u |
| `g_be_cap` | :39345 | `__sym_hash_n`, `body_ends_reset` |  |
| `g_be_n` | :39346 | `__sym_hash_n`, `body_ends_reset` |  |
| `g_be_tab` | :39344 | `__sym_hash_n`, `body_ends_reset` | The noted body ends of the interned texts (__body_end_known / _note): an open-addressed table of [text's addre |
| `g_blit_after` | :3086 | `__ret_blk_exit_flush` | Where a `^ k` of a bound literal (AGORA-1008, __blit_ok) resumes once the literal it hands back has been read  |
| `g_blk_depth` | :3604 | `__blk_enter` |  |
| `g_blk_froot` | :4937 | `gen_block_expr`, `mem_note_payload_part` |  |
| `g_blk_lets` | :3603 | `__blk_enter`, `__blk_tail_sx` | What the bindings declared in value-position blocks hold (h216): words `D:name=sx` (a `let` at block depth D), |
| `g_blk_scalar_let` | :3137 | `__blit_ok`, `gen_block_expr` | The `:` binding the next block initialises is a number or a flag (gen_let_or_struct → gen_block_expr, consumed |
| `g_blk_tail_eff` | :4940 | `gen_backslash_expr`, `gen_block_expr`, `gen_try_expr` | …and the first token of its tail statement, through a tail that is itself a block (`^ { … { … ( g x ) } }`: a  |
| `g_blk_tail_lit_col` | :12041 | `gen_block_expr`, `gen_block_ret` |  |
| `g_blk_tail_lit_line` | :12040 | `__sym_snapshot`, `emit_or_chain`, `gen_block_expr`, `gen_block_ret` +1 | g_blk_tail_lit_line/col — the dangling-literal exemption's escape hatch, closed. A bare literal as a value blo |
| `g_blk_val_depth` | :3605 | `__blk_enter` |  |
| `g_body_ends` | :40729 | `body_ends_reset` | Where each brace block ends: "<text identity> <offset of a '{'>" → the offset just past its matching '}'. Ever |
| `g_borrowck` | :2680 | `walk_release` | ── Borrow-checker state ───────────────────────────────────────── g_borrowck is 1 (ON) by default; `--no-borro |
| `g_bsv_big` | :110046 | `__bsv_prepare` |  |
| `g_bsv_ext` | :110045 | `__bsv_prepare` |  |
| `g_bsv_hash` | :110048 | `__bsv_prepare` |  |
| `g_bsv_leaf` | :110044 | `__bsv_prepare` |  |
| `g_bsv_nbig` | :110047 | `__bsv_prepare`, `__bsv_types` |  |
| `g_call_cp` | :208 | `walk_release` |  |
| `g_call_hold_set` | :1017 | `gen_dyn_construct`, `mem_arg_consumption` |  |
| `g_call_jphi_set` | :3212 | `mem_arg_consumption`, `resolve_clone_hooks` | Whether the last call published a join argument's bindings (`__last_call_join_phi__`, gen_call), so the next o |
| `g_call_lend_roots` | :4709 | `gen_mem_dup`, `mem_arg_consumption` |  |
| `g_call_lroots` | :4697 | `mem_arg_consumption` | …and the same roster for the lend chain (__mem_payload_local_lend1): an argument that is itself a call that ma |
| `g_call_mo` | :683 | `eng_apply_call`, `eng_apply_call_do` |  |
| `g_call_mo_at` | :684 | `eng_apply_call`, `eng_apply_call_do` |  |
| `g_call_nest` | :196 | `__gen_call_nested` |  |
| `g_call_own_slc` | :37633 | `gen_mem_dup`, `mem_capture_hown`, `mem_clo_ret_own_slice`, `mem_clo_ret_own_slice_copy` +2 | The register (`%rN`, its N) of the own bit captured right after the last call, for a slice from a callee compi |
| `g_call_proots` | :4704 | `mem_arg_consumption` | …and the roster a return of the call reads for what this function lends back: an argument that is itself a cal |
| `g_call_retms_mine` | :2854 | `mem_arg_consumption` |  |
| `g_call_retms_set` | :2853 | `mem_arg_consumption` |  |
| `g_call_roots` | :4691 | `gen_mem_dup`, `mem_arg_consumption` | The call just generated, when one of its arguments was a field path (`. b items`): its arguments with that fie |
| `g_calls_total` | :3405 | `mem_arg_consumption` | …and every call completed so far, never reset: a call completed while a lent binding's own arguments were comp |
| `g_cap_outer` | :5092 | `__pderiv_cparams`, `resolve_clone_hooks`, `walk_release` | The enclosing binding's slot of each closure body capture slot made in the function compiling now (__pderiv_pu |
| `g_capty_f` | :900 | `eng_dtor_release` | While a closure's by-value captures are released (eng_dtor_release): the closure body whose captures `^k` are  |
| `g_capty_stk` | :904 | `eng_dtor_release` | …and, for nested environments, every closure being released: pairs of the path its captures sit under and its  |
| `g_cast_fresh_in` | :2904 | `__gen_cast_body`, `is_ptr_ty` |  |
| `g_cc_seen` | :118361 | `__cc_is_rc` | The edges of a value of type `ty`: each type the walk reaches is asked once — g_cc_seen, the set of those aske |
| `g_cedges` | :5125 | `walk_release` | The summary edges such a read conditions, per function (g_rpg_me_self): `B:k:c` the elements of parameter k dr |
| `g_cfx_any` | :100602 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_end` | :100599 | `__cfx_reset`, `__cfx_use_index` |  |
| `g_cfx_esc` | :100603 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_from` | :100601 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_hp` | :100598 | `__cfx_reset`, `__cfx_use_index` |  |
| `g_cfx_lex` | :100597 | `__cfx_reset`, `__cfx_use_index` | ── What the rest of a function names, for its closure literals ──────  __clo_bind_escapes and __clo_detach_mov |
| `g_cfx_spawn` | :100604 | `__cfx_drop_index`, `__cfx_use_index` |  |
| `g_cfx_walked` | :100600 | `__cfx_reset`, `__cfx_use_index` |  |
| `g_cg_blk_depth` | :2733 | `bck_block_enter`, `bck_block_exit`, `emit_or_chain`, `gen_block_expr` | …and the same as code generation sees it, whether or not the borrow walk records (bck_block_enter / exit): an  |
| `g_chain_kept` | :526 | `run_defers` |  |
| `g_chain_on` | :524 | `run_defers` |  |
| `g_chain_scopes` | :525 | `run_defers` |  |
| `g_cj_depth` | :66202 | `__bck_hr_drop_owner`, `bck_analyze`, `bck_handle_cond`, `bck_handle_match` +1 | While a `?` / `??` join's arms are walked: how deep, and the borrow facts the arm walked now has changed, with |
| `g_cj_entry` | :66207 | `__bck_hr_drop_owner`, `bck_analyze`, `bck_handle_cond`, `bck_handle_match` +1 | …and the state the innermost such join started from, by address — the join's own `state`, alive while its arms |
| `g_cj_log` | :66203 | `__bck_hr_drop_owner`, `__cj_key_root`, `bck_analyze`, `bck_handle_cond` +2 |  |
| `g_clo_all_params` | :1011 | `__csv_has` |  |
| `g_clo_assigned` | :3125 | `__csv_has` | The `: ~` scalars the closure being built assigns (simple_capture_analysis finds them; __gen_closure_expr publ |
| `g_clo_bind_name` | :3177 | `__blit_ok`, `__csv_has` |  |
| `g_clo_cap_set` | :2856 | `mem_arg_consumption` |  |
| `g_clo_caps_now` | :5168 | `__csv_has` | While a closure body is compiled: what it captured (g_clo_caps_now) and the calls it hands one of them — or a  |
| `g_clo_cla_list` | :1022 | `__clo_node_ty` |  |
| `g_clo_closed` | :1024 | `__clo_members_attr` |  |
| `g_clo_cond_off` | :5201 | `__clo_cond_off_note`, `__csv_has` | 1 once the body has given a new value to a handle local that reaches a capture under such a condition (__clo_c |
| `g_clo_cond_ser` | :5197 | `__clo_eff_cond_k` | The conditions a closure's change of a capture waits on, numbered: `clocond##<n>` of g_pending_impl (__clo_eff |
| `g_clo_copied_val` | :3380 | `mem_retclo_own_result` | …and the last value __clo_tmp_settle copied: a copy, no lend of where it was read from (gen_ret's ret_call_cop |
| `g_clo_cur` | :1009 | `__csv_has` | A call through a closure value is a call of its summary node (agora #359, #403): `name__cloN`, whose members a |
| `g_clo_deriv` | :5176 | `__csv_has`, `__sx_bind_names` | In the closure body compiling now, its handle locals read out of a capture — an element (`: ( Vec String ) e ( |
| `g_clo_deriv_c` | :5182 | `__csv_has`, `__sx_bind_names` | …and those it reaches only where a call's source expression lends out of what it names — a callee no summary i |
| `g_clo_detach` | :3166 | `__csv_has`, `mem_arg_consumption` | Set by a call compiling a closure literal as the closure a thread or a fiber runs, or by a `:` binding of one  |
| `g_clo_detach_shared` | :3160 | `__csv_has` | The detached closure's captures taken by share (__clo_detach_moves); consumed by gen_closure_expr like the mov |
| `g_clo_eff_co` | :5194 | `__csv_has`, `bck_cap_via_of` | The effects (g_closure_effects' `~cap:callee:k` words) the body has through such a read only: `<effect>#c` per |
| `g_clo_eff_set` | :2851 | `__clo_ret_member_note`, `mem_arg_consumption` |  |
| `g_clo_fld_roots` | :3147 | `__csv_has` | The outer bindings the closure being built stores a FIELD of (`= . w f …`, `= . . h w f …`): captured by refer |
| `g_clo_hold_n` | :1016 | `__bar_swap_sp`, `__indirect_members` |  |
| `g_clo_inl_list` | :1023 | `mem_arg_consumption` |  |
| `g_clo_lend_set` | :2831 | `mem_arg_consumption` |  |
| `g_clo_lent_val` | :3377 | `mem_retclo_own_result` | …and the last such value kept lent at its call (`<register> <owned>`), which consumers do not clear: a binding |
| `g_clo_lpnode_list` | :1021 | `__clo_cs_expr` |  |
| `g_clo_node_n` | :1015 | `__clo_node_mint` |  |
| `g_clo_nodes` | :1014 | `__clo_cs_expr`, `__clo_node_mint`, `__clo_node_ty`, `__clo_note_ret_effs` +4 |  |
| `g_clo_params` | :1010 | `__csv_has` |  |
| `g_clo_pnode_list` | :1020 | `__clo_cs_expr` |  |
| `g_clo_priv` | :688 | `eng_check_module` |  |
| `g_clo_read` | :3141 | `__csv_has` |  |
| `g_clo_ret_body` | :3106 | `__csv_has` | 1 while the body of a closure that is returned right here is compiled: its env owns its captures for every cal |
| `g_clo_ret_n` | :2855 | `__clo_ret_member_note` |  |
| `g_clo_rhs_at` | :3386 | `__blit_ok` | Where the right-hand side of the `:` binding being compiled starts (its `(`), or -1: a closure-returning call  |
| `g_clo_run_asg` | :3131 | `__csv_has`, `bck_opaque_param_run` | …and the bindings the closures its body runs give a new value by name (their `__closure_assigns`): running it  |
| `g_clo_scan_assigned` | :3138 | `__cs_outer` |  |
| `g_clo_scan_decl` | :3154 | `__clo_ctx_pop` | The names the type the scan just skipped declares: a `:` binding's, or a nested closure's parameters (__clo_sc |
| `g_clo_scan_fld_roots` | :3148 | `__cs_outer` |  |
| `g_clo_scan_read` | :3140 | `__cs_outer` | …and the outer bindings it reads (not only stores into): agora #358. |
| `g_clo_scan_structs` | :3151 | `__clo_ctx_pop`, `__cs_outer` | The closure body's own bindings of a plain struct type, as the capture scan meets them: a name after `. <one o |
| `g_clo_tk_body` | :3041 | `__csv_has` | 1 while the body of a closure whose env may mark a capture taken is compiled: a use of such a capture checks i |
| `g_clo_tmp` | :3367 | `mem_retclo_own_result` | The owned closure temporary most recently produced, as `<value> <env>` (docs/MEMORY.md §7.4): published by a c |
| `g_clo_tmp_own` | :3373 | `mem_retclo_own_result` | …and, for a temporary a callee may have LENT (mem_retclo_take_call: a closure read out of a parameter's contai |
| `g_clol_srcs` | :3410 | `__clolend_final` | …and the Vecs each lend of this function was read out of (`name k` pairs): one moved away or handed to a consu |
| `g_clolend_cur` | :3397 | `mem_arg_consumption` |  |
| `g_clolend_n` | :2824 | `mem_note_clo_bind_lend`, `mem_note_clo_lend` |  |
| `g_clolk_n` | :3396 | `mem_retclo_take_call` | A closure a callee lent (mem_retclo_take_call) stays lent in its `:` binding only while that binding is used a |
| `g_closure_consumed` | :2644 | `__clo_capture_gone`, `__csv_has`, `__sx_bind_names`, `bck_assign_alias` | Names a closure BODY consumed. bck_stash_move drops its records while inside a closure — the body's statements |
| `g_closure_defs` | :2666 | `walk_release` |  |
| `g_closure_effects` | :5169 | `__csv_has`, `bck_cap_via_of` |  |
| `g_closure_emit_base` | :2670 | `emit_closure_globals`, `walk_release` |  |
| `g_closure_types` | :2667 | `walk_release` |  |
| `g_coa_set` | :334 | `mem_own_lendback` |  |
| `g_cond_depth` | :2718 | `__sym_snapshot`, `gen_loop` | Nesting depth of "we are parsing an enclosing construct's CONDITION". The arity check above fires when a `{` f |
| `g_const_pred` | :4591 | `__sym_snapshot`, `gen_mem_cyclic`, `gen_mem_drop_runs_code`, `gen_mem_rc_nested` +3 | Set by a type predicate that is a constant of the instance being generated (`( mem_cyclic [T] )`, `( mem_drop_ |
| `g_core_acks` | :326 | `core_agg`, `core_closure_end`, `core_try` |  |
| `g_core_agg_ty` | :316 | `__mb_slice_tmp_flag` |  |
| `g_core_agg_var` | :317 | `__mb_slice_tmp_flag` |  |
| `g_core_asked` | :228 | `walk_release` |  |
| `g_core_asn_op` | :962 | `core_assign` |  |
| `g_core_bin_aty` | :234 | `core_expr_exit`, `gen_binary`, `gen_bitwise_binary` |  |
| `g_core_callee` | :309 | `__gen_call_nested`, `__mb_slice_tmp_flag`, `__ret_blk_exit_flush`, `core_call_begin` +2 |  |
| `g_core_callee_n` | :351 | `core_note_callee`, `core_print_unsafe` |  |
| `g_core_callee_seen` | :352 | `core_note_callee`, `walk_release` |  |
| `g_core_cast_sty` | :232 | `__gen_cast_body` |  |
| `g_core_code_n` | :289 | `__core_in`, `core_fn_begin`, `core_fn_end` |  |
| `g_core_depth` | :299 | `core_fn_begin`, `core_fn_end`, `core_foreach`, `core_foreach_end` +2 |  |
| `g_core_ffile` | :313 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_fflags` | :324 | `core_fn_begin`, `core_fn_end`, `core_note_panic_point`, `core_note_slice_check` +1 |  |
| `g_core_fline` | :304 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_flushed` | :382 | `core_print_unsafe` |  |
| `g_core_fn_n` | :353 | `core_note_fn`, `core_print_unsafe` |  |
| `g_core_fname` | :302 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_fname_memo` | :66477 | `bck_core_file_src` | The name a source file goes by in what a compile hands out about its files: the core IR's `fn` lines (file col |
| `g_core_fret` | :303 | `core_fn_begin`, `core_fn_end`, `core_fn_ret` |  |
| `g_core_ftmpl` | :325 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_guard_b` | :321 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_guard_d` | :320 | `core_guard` |  |
| `g_core_int_lit` | :329 | `gen_int_lit` |  |
| `g_core_kw_h` | :344 | `core_arg_how` |  |
| `g_core_kw_slots` | :345 | `core_arg_how` |  |
| `g_core_last_agg` | :330 | `core_agg` |  |
| `g_core_let_dup` | :963 | `__blit_ok`, `core_let` |  |
| `g_core_line` | :300 | `core_fn_begin`, `core_fn_end`, `core_line` |  |
| `g_core_lit_slot` | :327 | `gen_expr` |  |
| `g_core_lit_val` | :328 | `gen_expr` |  |
| `g_core_lite_c0` | :240 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_lite_calls` | :239 | `core_fn_begin` |  |
| `g_core_lite_ok` | :238 | `core_closure_begin`, `core_fn_begin`, `core_fn_end` |  |
| `g_core_live` | :237 | `core_fn_begin`, `core_fn_end`, `core_raw_use` |  |
| `g_core_match_op` | :318 | `core_match_arm` |  |
| `g_core_match_var` | :319 | `core_match_arm` |  |
| `g_core_mb_elem` | :314 | `__mb_slice_tmp_flag`, `__slice_buf_journal_if`, `core_store_elem` |  |
| `g_core_mb_reltmp` | :294 | `__mb_slice_tmp_flag`, `core_member` |  |
| `g_core_nl_addr` | :315 | `core_store_elem`, `gen_nested_lvalue_addr` |  |
| `g_core_nparam` | :312 | `core_fn_begin`, `core_fn_end`, `core_param` |  |
| `g_core_on` | :224 | `walk_release` | ── Core IR (docs/dev/CORE_IR.md) ───────────────────────────────────── The statement language of formal/A2, bu |
| `g_core_opix` | :229 | `__core_o_opv`, `core_print_fn` |  |
| `g_core_os_n` | :292 | `__core_in`, `__core_w_ops`, `core_agg`, `core_discard` +8 |  |
| `g_core_out` | :305 | `core_defer_end`, `core_print_unsafe` |  |
| `g_core_out_cap` | :307 | `core_defer_end`, `core_print_unsafe` |  |
| `g_core_out_n` | :306 | `core_defer_end`, `core_print_unsafe` |  |
| `g_core_pann` | :230 | `__core_o_opv`, `core_print_fn` |  |
| `g_core_pend_base` | :347 | `__gen_call_nested` |  |
| `g_core_pend_n` | :346 | `__gen_call_nested`, `core_arg_read` |  |
| `g_core_pl_n` | :291 | `core_fn_begin`, `core_fn_end`, `core_place` |  |
| `g_core_quiet` | :227 | `walk_release` | 1 when --slot-names turned g_core_on on for its notes (AGORA-1195): the IR is built, and printed only where a  |
| `g_core_saved` | :301 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_serial` | :310 | `core_fn_begin`, `core_fn_end` |  |
| `g_core_serial_next` | :311 | `core_fn_begin` |  |
| `g_core_slotget` | :966 | `core_call`, `mem_note_vec_get` |  |
| `g_core_strlit` | :331 | `core_arm_end`, `core_expr_exit` |  |
| `g_core_tmp_n` | :293 | `core_discard`, `core_fn_begin`, `core_fn_end`, `core_member` +1 |  |
| `g_core_ty_n` | :322 | `core_note_ty`, `core_print_unsafe` |  |
| `g_core_ty_seen` | :323 | `core_note_ty` |  |
| `g_core_unlowered` | :308 | `__core_gap` |  |
| `g_core_vals` | :233 | `walk_release` |  |
| `g_core_var_n` | :290 | `core_fn_begin`, `core_fn_end`, `core_var_new` |  |
| `g_core_vb` | :339 | `core_fn_begin`, `core_fn_end`, `core_vblock_begin`, `core_vblock_end` |  |
| `g_core_vb_tail` | :340 | `core_let`, `core_vblock_end` |  |
| `g_core_vb_tail_at` | :342 | `core_vblock_end` |  |
| `g_core_vb_tail_fs` | :343 | `core_vblock_end` |  |
| `g_core_vb_tail_t` | :341 | `core_vblock_end` |  |
| `g_core_virt_n` | :348 | `core_note_virt`, `core_print_unsafe` |  |
| `g_core_virt_seen` | :349 | `core_note_virt`, `walk_release` |  |
| `g_core_vstr` | :231 | `gen_str_lit` |  |
| `g_coverage_link_ir` | :3699 | `walk_release` |  |
| `g_coverage_meta_id` | :3706 | `dbg_flush` |  |
| `g_coverage_notes` | :3698 | `walk_release` |  |
| `g_coverage_prefix` | :3697 | `walk_release` |  |
| `g_cpu_dispatch` | :5383 | `walk_release` | Which wider ISA the `simd` prefix dispatches to. 1 = x86-64-v3 (AVX2 + BMI2 + FMA), 0 = no dispatch, emit the  |
| `g_crypto_defer` | :5341 | `walk_release` | Crypto-tier functions held back the same way (emit_fn_ir), and the ones among them that ask to be inlined (`in |
| `g_crypto_defer_n` | :5342 | `__emit_fn_ir`, `flush_simd_deferred`, `walk_release` |  |
| `g_crypto_fns` | :5331 | `walk_release` | Functions whose own IR uses a hardware crypto primitive, by IR name (emit_fn_ir) — what a deferred `simd` func |
| `g_crypto_inl` | :5343 | `walk_release` |  |
| `g_crypto_target` | :5393 | `walk_release` | Which hardware crypto tiers the module is built for: 1 x86-64 (AES-NI + PCLMULQDQ, and the VAES ones), 2 AArch |
| `g_cs_ix` | :387 | `__core_in` |  |
| `g_cs_tab` | :386 | `__core_in` |  |
| `g_cur_lent_local` | :4803 | `__mb_slice_tmp_flag`, `gen_field_rhs` | 1 while mem_note_kept hands on a `: ~` cursor over a parameter that its store copied wherever it was the param |
| `g_cur_params` | :5102 | `resolve_clone_hooks` |  |
| `g_cur_rc` | :3493 | `resolve_clone_hooks` | …and whether a parameter of the function compiling now reaches an Rc (__fn_rc_param, set with g_cur_params): o |
| `g_cur_ret_llty` | :188 | `resolve_clone_hooks` | LLVM return type of the function whose body is currently being generated. Diagnostics-only: gen_field_store co |
| `g_dbg_blob_syms` | :3709 | `dbg_init` | module-flag id we might add later |
| `g_dbg_cu_id` | :3712 | `dbg_init` |  |
| `g_dbg_current_file_id` | :3741 | `resolve_clone_hooks` | defining path for the mono being emitted (the mono's lexer filename is the synthetic `<generic …>`). Set/resto |
| `g_dbg_current_loc` | :3715 | `__csv_has`, `__gen_stmt_level`, `dbg_synth_begin`, `dbg_synth_end` +5 | (0 outside any function) |
| `g_dbg_current_subprogram` | :3713 | `__csv_has`, `dbg_synth_begin`, `dbg_synth_end`, `resolve_clone_hooks` |  |
| `g_dbg_enabled` | :3690 | `walk_release` | ── DWARF debug-info state ─────────────────────────────────────── All zero/empty when --g is OFF; emit helpers |
| `g_dbg_file_id` | :3711 | `dbg_init` | flushed at end-of-module by dbg_flush |
| `g_dbg_file_syms` | :3730 | `dbg_init`, `walk_release` | uses this instead of `nurl_lex_line` for the !DISubprogram source line. Set by emit_one_instantiation so per-m |
| `g_dbg_next_id` | :3707 | `dbg_alloc_id` |  |
| `g_dbg_override_file` | :3735 | `gen_fn_decl_or_lazy`, `gen_import_decl` | every source file gets its own !DIFile and a subprogram debug-attributes to the file that DEFINES it (imports, |
| `g_dbg_override_line` | :3724 | `gen_fn_decl_or_lazy`, `gen_import_decl` | the type for every local until Phase 6 lays down per-LLVM-type DIBasicType entries indexed by `vt`. |
| `g_dbg_placeholder_ty` | :3720 | `dbg_init` | dbg_init and reused for every fn. Phase 6 will replace with per-fn signature types. |
| `g_dbg_subroutine_ty` | :3717 | `dbg_init` | emit_dbg_eol then omits `, !dbg !N`) |
| `g_dbg_type_syms` | :3775 | `dbg_init` |  |
| `g_dce` | :134172 | `walk_release` |  |
| `g_dce_at` | :134297 | `__sp_parts`, `dce_unw_resolve` |  |
| `g_dce_defer_jrnl` | :134293 | `__sp_parts` | 1 while the reachability scan defers a journal push's thunk edge (__dce_scan, __dce_journal_edges). |
| `g_dce_end` | :134287 | `__dce_index_of`, `dce_unw_resolve` |  |
| `g_dce_idb` | :134300 | `__sp_parts`, `dce_unw_resolve` |  |
| `g_dce_jat` | :134294 | `__dce_index_of` |  |
| `g_dce_jcap` | :134296 | `__dce_index_of` |  |
| `g_dce_jn` | :134295 | `__dce_index_of` |  |
| `g_dce_keep` | :134183 | `walk_release` | `--keep=a,b,c` — extra DCE roots.  The pass's root set is `main` plus whatever module-scope constants name. Th |
| `g_dce_live` | :134288 | `__sp_parts`, `dce_unw_resolve` |  |
| `g_dce_map` | :134298 | `__sp_parts`, `dce_unw_resolve` |  |
| `g_dce_mod` | :134235 | `__sp_extern`, `__sp_parts`, `__vctl_assume`, `walk_release` | The module text, as an integer cast of a BORROWED `s`. Deliberately not a `: ~ s` global: a mutable string glo |
| `g_dce_mod_len` | :134236 | `__sp_extern`, `__sp_parts`, `__vctl_assume`, `walk_release` |  |
| `g_dce_qn` | :134290 | `__dce_ident_byte`, `__sp_parts` |  |
| `g_dce_queue` | :134289 | `__sp_parts`, `dce_unw_resolve` |  |
| `g_dce_start` | :134286 | `__dce_index_of`, `dce_unw_resolve` |  |
| `g_dd_aside` | :949 | `stmt_assign` |  |
| `g_dd_n` | :947 | `__dd_add`, `__dd_flush`, `__dd_keep_held` |  |
| `g_dd_new` | :946 | `__dd_add` |  |
| `g_dead_arm` | :4580 | `__ice_report`, `__sym_snapshot` | `--unsafe-report`: what the program asks to be trusted (outside the standard library), one `file:line what` pe |
| `g_dead_payload` | :94328 | `__gen_cast_body`, `__mb_slice_tmp_flag` | Set while the payload of a None literal is generated, when that payload is a cast (gen_agg_lit): the one cast  |
| `g_defer_body_depth` | :3185 | `gen_defer` | …and how many `;` defer bodies enclose the code being generated: an owner bound there may never be bound at al |
| `g_defer_count` | :2496 | `gen_defer`, `resolve_clone_hooks` |  |
| `g_deferred_bck` | :3455 | `nurlc_print_help`, `walk_release` | Functions whose borrow-check walk is parked until the whole module has compiled (see borrowck_fn_end). `n` is  |
| `g_deriv_gen` | :5187 | `__pd_holds_storage`, `__pderiv_cnote`, `__pderiv_cparams`, `__pderiv_params` +1 | A count of what the derivations above and a function's (g_pderiv, its `#pdc:` reads, g_pd_put) have grown by:  |
| `g_dfr_line` | :864 | `run_defers` |  |
| `g_dfs_n` | :214 | `bck_defer_fn` |  |
| `g_diag_ctx` | :164 | `dyn_sig_parts`, `emit_lit_check`, `gen_import_decl`, `scan_method_signature` +2 | Diagnostic context suffix, appended to every die/warn message while non-empty. Set (and saved/restored — insta |
| `g_diag_cur_id` | :178 | `__diag_frame_id`, `gen_import_decl` |  |
| `g_diag_frame_n` | :179 | `__diag_frame_id` |  |
| `g_diag_inst_args` | :176 | `gen_import_decl` |  |
| `g_diag_notes` | :175 | `gen_import_decl` | …and what an instantiation adds after the diagnostic itself (agora #751): `g_diag_notes` holds the note of the |
| `g_diag_parent` | :177 | `gen_import_decl` |  |
| `g_diag_recover_active` | :142 | `__ice_report`, `walk_release` |  |
| `g_did_ret` | :2440 | `__close_dead_block`, `__csv_has`, `__handle_unreachable_stmt`, `__ret_blk_exit_flush` +9 |  |
| `g_dkeep_bind` | :2797 | `__csv_has`, `__gen_stmt_level`, `resolve_clone_hooks` |  |
| `g_dkr_any` | :2798 | `mem_dkeep_rebind`, `mem_dkeep_rebind_known`, `resolve_clone_hooks` |  |
| `g_dkr_n` | :2799 | `__dkr_expand`, `__dkr_expand_closure`, `__dkr_expand_slice` |  |
| `g_dloop` | :2795 | `__csv_has`, `__dloop_close`, `__dloop_open`, `resolve_clone_hooks` |  |
| `g_dloop_exit` | :2796 | `__dexit_top`, `__dloop_close`, `__dloop_open` |  |
| `g_dmrv_memo` | :116456 | `__drop_may_read_view` | Does dropping a value of `ty` run a destructor that may read a view — a value somewhere inside it (as __holds_ |
| `g_drain_n` | :4952 | `mem_drain_deferred` | How many function exits have emitted the deferred-drop list (mem_drain_deferred) so far: a slot parked after o |
| `g_drc_memo` | :116570 | `__drop_runs_code` | May dropping a value of `ty` run code of the program's own — and so panic? A `% Drop` impl anywhere inside it; |
| `g_drop_base` | :5069 | `walk_release` | Which parameters each safe function may drop or replace the elements of (bck_callee_drops_elems): witnessed wh |
| `g_drop_edges` | :5071 | `walk_release` |  |
| `g_drop_gen` | :2769 | `__coherence_register`, `__vec_drop_fn`, `emit_dyn_drop_fn` |  |
| `g_drop_glue_on` | :195 | `__csv_has`, `gen_dyn_construct`, `resolve_clone_hooks` | 1 while g_drop_glue_ty names a type: an int the hot paths can test first (a member read, a call argument; agor |
| `g_drop_glue_ty` | :192 | `__csv_has`, `gen_dyn_construct`, `resolve_clone_hooks` | The LLVM type of the value a `% Drop` impl's `drop` is being compiled for (`%R`), or `` — while set, every exi |
| `g_dt_fn` | :859 | `eng_select` |  |
| `g_dt_reach` | :860 | `eng_select` |  |
| `g_dup_nest` | :197 | `__gen_expr_level`, `gen_mem_dup` |  |
| `g_dyn_box_reg` | :3198 | `__blit_ok`, `gen_dyn_construct` | The register number (`%r<N>`) of the `( dyn Trait v )` box that the right-hand side being bound made, or -1. T |
| `g_dyn_dtout` | :2606 | `dyn_method_slot` | dyn_method_decltrait's result rides a global too: its callers sit ABOVE its definition, so an owned return wou |
| `g_dyn_flat_out` | :2600 | `__dyn_flat_reset` | Scratch accumulators for dyn_flat_methods (a NURL fn returns one value, so the recursive supertrait walk threa |
| `g_dyn_flat_seen` | :2601 | `__dyn_flat_reset` |  |
| `g_dyn_needed` | :2597 | `__dyn_unslug` | Dynamic trait objects (`%Trait`, docs/spec.md §4.9). Space-separated set of trait names that appear as a `%Tra |
| `g_ec` | :416 | `__eng_calls_in`, `__eng_unw_own`, `eng_callees`, `eng_open` |  |
| `g_ec_f` | :418 | `eng_callees`, `eng_open` |  |
| `g_ec_line` | :876 | `eng_link` |  |
| `g_ec_link` | :421 | `eng_link` |  |
| `g_ec_n` | :417 | `__eng_calls_in`, `__eng_unw_own`, `eng_callees`, `eng_open` |  |
| `g_ec_next` | :921 | `eng_link` |  |
| `g_ec_pb` | :420 | `eng_callees`, `eng_open` |  |
| `g_ec_vb` | :419 | `eng_callees`, `eng_open` |  |
| `g_ee` | :509 | `__ep_init` |  |
| `g_ee_ix` | :510 | `__ep_init` |  |
| `g_ef` | :383 | `im_put` |  |
| `g_ef_calls` | :396 | `im_put` |  |
| `g_ef_cl` | :397 | `im_put` |  |
| `g_ef_cn` | :398 | `im_put` |  |
| `g_ef_code` | :385 | `eng_release`, `im_put` |  |
| `g_ef_code_n` | :393 | `eng_release`, `im_put` | (g_ef_code, g_ef_vars and g_ef_pl hold two words in each of theirs - every word of the IR a small index, a str |
| `g_ef_count` | :920 | `im_put` |  |
| `g_ef_ix` | :399 | `im_put` |  |
| `g_ef_n` | :384 | `im_put` |  |
| `g_ef_pl` | :389 | `eng_release`, `im_put` |  |
| `g_ef_pl_n` | :395 | `eng_release`, `im_put` |  |
| `g_ef_vars` | :388 | `eng_release`, `im_put` |  |
| `g_ef_vars_n` | :394 | `eng_release`, `im_put` |  |
| `g_eff_const` | :550 | `stmt_assign` |  |
| `g_eff_edit` | :934 | `eng_apply_call_do` |  |
| `g_eff_ix` | :928 | `eng_effect`, `eng_fn_begin` |  |
| `g_eff_keep` | :896 | `take_payload` | Loans an effect leaves alive (a sequence; 0 none): what a value taken whole out of its place holds of itself,  |
| `g_eff_rc_memo` | :2819 | `__eff_rc_note` |  |
| `g_eff_scalar_pl` | :927 | `stmt_assign` |  |
| `g_ek_arg` | :586 | `clo_opaque_run`, `closure_arg_effects`, `eng_apply_call_do`, `eng_effect_as` +2 |  |
| `g_ek_ctx` | :584 | `clo_opaque_run`, `closure_arg_effects`, `eng_apply_call_do`, `eng_cop_release` +3 |  |
| `g_ek_fn` | :585 | `eng_apply_call_do`, `eng_fn_begin` |  |
| `g_ek_line` | :588 | `eng_cop_release`, `eng_effect_as` |  |
| `g_ek_top` | :587 | `eng_call_mo`, `eng_cop_release`, `eng_effect`, `eng_fn_begin` |  |
| `g_el` | :544 | `eng_fn_read` |  |
| `g_el_cap` | :931 | `eng_fn_read` |  |
| `g_el_deep` | :936 | `eng_fn_begin` |  |
| `g_el_depth` | :558 | `el_arm_begin`, `el_close`, `el_round_begin`, `eng_fn_begin` |  |
| `g_el_end` | :556 | `eng_fn_begin` |  |
| `g_el_first` | :923 | `eng_fn_begin` |  |
| `g_el_hand` | :547 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_el_idx` | :925 | `eng_fn_read` |  |
| `g_el_ix` | :545 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_el_key` | :555 | `eng_fn_read` |  |
| `g_el_loops` | :573 | `eng_fn_begin` |  |
| `g_el_ndeep` | :937 | `el_add_deep`, `eng_fn_begin` |  |
| `g_el_newidx` | :926 | `el_twin`, `eng_effect`, `eng_loan_ix`, `eng_loan_revive` +1 |  |
| `g_el_next` | :924 | `eng_fn_begin` |  |
| `g_el_rawf` | :546 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_el_rely` | :932 | `eng_fn_read` |  |
| `g_el_shared` | :935 | `eng_fn_begin` |  |
| `g_el_sib` | :549 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_el_undo` | :557 | `eng_fn_begin` |  |
| `g_elemdrop_n` | :57023 | `emit_pending_elem_drops` | (Each emitted once: a slice drop emitted later in the module-end walk asks for more, g_elemdrop_n.) |
| `g_eng_ans` | :2894 | `walk_release` | 1 (`--engine-answers`): the engine runs before the module-end answers are written, and writes `@.__nurl_sink`  |
| `g_eng_dbg` | :508 | `walk_release` |  |
| `g_eng_decide` | :380 | `walk_release` |  |
| `g_eng_dtor_unw` | :840 | `__eng_dtor_unw_init`, `eng_select` |  |
| `g_eng_nref` | :381 | `eng_main` |  |
| `g_eng_on` | :377 | `core_print_unsafe`, `walk_release` |  |
| `g_eng_rawwalk` | :379 | `walk_release` |  |
| `g_eng_skip` | :890 | `eng_skip_why`, `eng_skip_why_s` |  |
| `g_eng_syms` | :422 | `eng_main` |  |
| `g_env_join_views` | :3094 | `__csv_has` | The captures of the closure literal being built that its env only views although it is returned right here: in |
| `g_env_moved` | :3157 | `__csv_has` | …and, for one that a thread or a fiber will run, the captures it takes over from bindings the function no long |
| `g_env_nfields` | :3102 | `gen_env_struct_type` | The number of fields of the env struct type gen_env_struct_type built last. |
| `g_env_owns_handles` | :3072 | `__csv_has` | Set around a returned closure literal's env generation (1): its String / Vec / owning-struct captures move int |
| `g_env_released` | :3109 | `__csv_has` | …and, for a closure that releases some captures itself, which (their env field is not dropped again). |
| `g_env_shared` | :3162 | `__csv_has` | …and the same set while that closure's env is built and described. |
| `g_env_tk_p` | :3099 | `__csv_has` | The field of the env being built that holds one `i1` per capture, set when the body takes that capture over (` |
| `g_ep` | :511 | `__ep_init` |  |
| `g_ep_ix` | :512 | `__ep_init` |  |
| `g_ep_tmp` | :513 | `__ep_init` |  |
| `g_epl_n` | :5156 | `emit_enum_payload_bind`, `emit_or_chain`, `resolve_clone_hooks` | Payload bindings of an enum (`__enum_pl`) in the function being compiled: while 0, nothing asks whether a valu |
| `g_err_count` | :141 | `__diag_abort`, `err_pos` |  |
| `g_et` | :423 | `__et_names` |  |
| `g_et_ee` | :523 | `__et_enum_elem` |  |
| `g_et_fx` | :426 | `__et_names` |  |
| `g_et_ix` | :425 | `__et_names` |  |
| `g_et_low` | :431 | `__et_in_seen`, `__et_low_close`, `__et_low_open` |  |
| `g_et_names` | :432 | `__et_names` |  |
| `g_et_seen` | :429 | `__et_names` |  |
| `g_et_seen_base` | :430 | `__et_ask`, `__et_asked` |  |
| `g_et_vo` | :427 | `__et_names` |  |
| `g_et_vx` | :428 | `__et_names` |  |
| `g_et_w` | :424 | `__et_names` |  |
| `g_etake_n` | :5152 | `mem_enum_take_note`, `resolve_clone_hooks` | Payload bindings of an enum the function being compiled owns (mem_enum_take_note): while 0, nothing asks wheth |
| `g_etn_Arc` | :452 | `__et_names` |  |
| `g_etn_Box` | :449 | `__et_names` |  |
| `g_etn_Channel` | :454 | `__et_names` |  |
| `g_etn_Deque` | :457 | `__et_names` |  |
| `g_etn_F` | :461 | `__et_names` |  |
| `g_etn_Locked` | :455 | `__et_names` |  |
| `g_etn_Rc` | :451 | `__et_names` |  |
| `g_etn_RwLocked` | :456 | `__et_names` |  |
| `g_etn_Set` | :458 | `__et_names` |  |
| `g_etn_Shared` | :453 | `__et_names` |  |
| `g_etn_Slice` | :450 | `__et_names` |  |
| `g_etn_String` | :447 | `__et_names` |  |
| `g_etn_T` | :460 | `__et_names` |  |
| `g_etn_Vec` | :448 | `__et_names` |  |
| `g_etn_double` | :435 | `__et_names` |  |
| `g_etn_empty` | :438 | `__et_names` |  |
| `g_etn_float` | :436 | `__et_names` |  |
| `g_etn_i1` | :434 | `__et_names` |  |
| `g_etn_i16` | :441 | `__et_names` |  |
| `g_etn_i32` | :442 | `__et_names` |  |
| `g_etn_i64` | :433 | `__et_names` |  |
| `g_etn_i8` | :439 | `__et_names` |  |
| `g_etn_i8p` | :446 | `__et_names` |  |
| `g_etn_star` | :459 | `__et_names` |  |
| `g_etn_u16` | :443 | `__et_names` |  |
| `g_etn_u32` | :444 | `__et_names` |  |
| `g_etn_u64` | :445 | `__et_names` |  |
| `g_etn_u8` | :440 | `__et_names` |  |
| `g_etn_void` | :437 | `__et_names` |  |
| `g_ewl_memo` | :528 | `eng_main`, `eng_walk_lends` |  |
| `g_ext` | :138012 | `__ext_collects` |  |
| `g_ext_glob` | :138020 | `__ext_collects` |  |
| `g_ext_mlen` | :138021 | `__ext_collects` |  |
| `g_ext_q` | :138016 | `__ext_collects` |  |
| `g_ext_qn` | :138017 | `__ext_collects`, `__mp_query` |  |
| `g_ext_sig` | :138019 | `__ext_collects`, `__ext_types` |  |
| `g_f_alias_over` | :952 | `__av_note_alias`, `eng_fn_begin` |  |
| `g_f_aliased` | :940 | `eng_fn_begin` |  |
| `g_f_gone_at` | :941 | `eng_fn_begin`, `st_gone_add` |  |
| `g_f_held_at` | :943 | `__note_held`, `eng_fn_begin` |  |
| `g_f_ix` | :930 | `eng_fn_begin`, `eng_loan_ix`, `eng_loan_sm_ix` |  |
| `g_f_links` | :951 | `eng_fn_begin` |  |
| `g_f_ncap` | :534 | `eng_fn_read` |  |
| `g_f_nv` | :536 | `eng_fn_read` |  |
| `g_f_pbd` | :612 | `eng_apply_call_do`, `eng_fn_begin` |  |
| `g_f_readers` | :944 | `eng_fn_begin` |  |
| `g_f_readers_over` | :950 | `__note_readers`, `eng_fn_begin` |  |
| `g_f_readers_wvs` | :945 | `eng_fn_begin` |  |
| `g_f_ret` | :535 | `eng_fn_read` |  |
| `g_f_took` | :942 | `eng_apply_call`, `eng_fn_begin` |  |
| `g_f_unw_h` | :695 | `eng_check_fn`, `unw_any_holder` |  |
| `g_fc_callee` | :754 | `eng_apply_call_do` |  |
| `g_fc_cap_n` | :668 | `el_cap_add`, `eng_check_fn`, `eng_fn_begin` |  |
| `g_fc_dbefore` | :854 | `eng_check_fn` |  |
| `g_fc_decl` | :838 | `eng_select` |  |
| `g_fc_defers` | :863 | `eng_check_fn` |  |
| `g_fc_dfe` | :855 | `eng_check_fn` |  |
| `g_fc_dirty` | :917 | `eng_check_module` |  |
| `g_fc_dtor` | :858 | `eng_check_fn` |  |
| `g_fc_dvars` | :853 | `eng_check_fn` |  |
| `g_fc_errs` | :629 | (init only) |  |
| `g_fc_exits` | :868 | `eng_check_fn` |  |
| `g_fc_explain` | :560 | `eng_check_module` |  |
| `g_fc_final` | :628 | `eng_check_fn`, `stmt_foreach`, `stmt_loop` |  |
| `g_fc_first` | :870 | (init only) |  |
| `g_fc_first_stmt` | :877 | `eng_check_fn` |  |
| `g_fc_in_make` | :911 | `eng_check_fn` |  |
| `g_fc_line` | :631 | `eng_check_fn`, `eng_stmt` |  |
| `g_fc_loophead` | :906 | `eng_check_fn` |  |
| `g_fc_loopmemo` | :905 | `eng_check_fn` |  |
| `g_fc_loops` | :869 | `eng_check_fn` |  |
| `g_fc_moved_own` | :679 | `eng_check_fn`, `move_out`, `stmt_assign` |  |
| `g_fc_moved_vid` | :678 | `closure_takes_over`, `eng_apply_call_do`, `eng_check_fn`, `eng_reroot` +5 |  |
| `g_fc_mv_want` | :561 | `eng_check_module`, `eng_gone_msg`, `eng_moved_at` |  |
| `g_fc_order` | :892 | `eng_select` |  |
| `g_fc_priv` | :686 | `eng_fn_begin` |  |
| `g_fc_priv_src` | :687 | `eng_fn_begin` |  |
| `g_fc_pself` | :709 | `eng_check_fn` |  |
| `g_fc_reading` | :908 | `eng_check_module` |  |
| `g_fc_ret_changed` | :673 | `eng_check_fn`, `eng_effect`, `ret_watch_selected`, `stmt_ret` |  |
| `g_fc_ret_fresh` | :676 | `eng_check_fn`, `stmt_ret` |  |
| `g_fc_ret_pself` | :708 | `eng_check_fn`, `eng_rmoves_ret`, `eng_transfer` |  |
| `g_fc_ret_sel` | :674 | `stmt_ret` |  |
| `g_fc_ret_watch` | :672 | `eng_check_fn`, `stmt_ret` |  |
| `g_fc_ret_ws` | :675 | `ret_watch_selected` |  |
| `g_fc_rets` | :867 | `eng_check_fn` |  |
| `g_fc_rets_ln` | :865 | `eng_check_fn` |  |
| `g_fc_selfread` | :912 | `eng_check_fn`, `sm_word` |  |
| `g_fc_tails` | :685 | `eng_fn_begin` |  |
| `g_fc_trusted` | :836 | `eng_select` |  |
| `g_fc_twice` | :677 | `eng_check_fn`, `stmt_ret` |  |
| `g_fc_unsup` | :630 | `eng_check_fn`, `eng_lowerable`, `eng_unsup`, `eng_unsup_s` |  |
| `g_fc_unw` | :839 | `eng_select` |  |
| `g_fc_virt_used` | :913 | `eng_check_fn`, `eng_virt` |  |
| `g_fc_walked` | :837 | `eng_select` |  |
| `g_fc_walking` | :671 | `el_twin`, `eng_check_fn`, `eng_loan_swap`, `stmt_foreach` |  |
| `g_fc_wb_pairs` | :669 | `eng_check_fn`, `eng_cursor_handover` |  |
| `g_fc_wbs` | :670 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_fc_weak` | :893 | `eng_apply_call_do`, `eng_check_fn`, `run_closures`, `stmt_assign` |  |
| `g_fe` | :918 | `eng_check_module` |  |
| `g_fe_cur` | :919 | `eng_check_module` |  |
| `g_fe_outside` | :857 | `eng_check_fn`, `run_defers` |  |
| `g_fe_rawonly` | :378 | `eng_check_module` |  |
| `g_fe_reading` | :640 | `eng_check_fn` |  |
| `g_fe_walking` | :856 | `eng_check_fn` |  |
| `g_ff_any` | :2774 | `mem_ff_slot`, `resolve_clone_hooks` |  |
| `g_ff_gen` | :2773 | `resolve_clone_hooks` |  |
| `g_ff_mark` | :2800 | `mem_emit_gated_drop`, `mem_udrop_take_old` |  |
| `g_ffi_host_imports` | :2687 | `walk_release` | g_ffi_host_imports is 1 when `--ffi-host-imports` is passed: external `&`-FFI libraries are then satisfied by  |
| `g_ffx_n` | :2801 | `__ffx_expand` |  |
| `g_fn_arcseen` | :3573 | `mem_arg_consumption`, `resolve_clone_hooks` |  |
| `g_fn_bfpath` | :5240 | `__own_sink_str_params`, `bck_note_borrow` | 1 once this function has a binding that reads a field it may take over (`: b . h buf`, `__bfpath`): what a sin |
| `g_fn_cloparams` | :3312 | `walk_release` | Per-callee CLOSURE-ARGUMENT map: the argument indices a call handed a closure at (gen_call), for __bck_param_c |
| `g_fn_compiled` | :3479 | `walk_release` | Names of functions whose body has been compiled — the "is the inline summary trustworthy for this callee?" tes |
| `g_fn_drops` | :5097 | `walk_release` |  |
| `g_fn_empties` | :3649 | `walk_release` | `g_fn_empties[fname]`: the `inout` handle parameters the function may hand on to a `sink` (`( eat p )`), direc |
| `g_fn_empties_n` | :3653 | `__empties_note`, `__repl_s_edge` | …and how many entries it has been given: while none, a closure's replayed rows skip the question, with no copy |
| `g_fn_eparams` | :3308 | `walk_release` | `g_fn_eparams[fname]`: the parameters that are views of a container — a Slice, a struct of views, not an `s` — |
| `g_fn_escapes` | :3331 | `walk_release` | Per-function escaping-parameter map. `g_fn_escapes[fname]` is the space-separated list of 0-based indices of p |
| `g_fn_handkeeps` | :3285 | `walk_release` | The kept parameters whose value this function keeps ONLY in a struct the program manages by hand through a poi |
| `g_fn_hparams` | :67413 | `resolve_clone_hooks` |  |
| `g_fn_ifreallocs` | :5081 | `walk_release` |  |
| `g_fn_inout` | :2944 | `walk_release` | Per-function inout-parameter map. `g_fn_inout[fname]` is the space-separated list of 0-based indices of `inout |
| `g_fn_invoke_only` | :3358 | `walk_release` | Per-function *invoke-only* parameter map (closure-env reclamation, docs/MEMORY.md §7.4). `g_fn_invoke_only[fna |
| `g_fn_io_names` | :3202 | `llvm_call_fn` | The names of the `inout` parameters of the function being compiled (and of a closure body in it): gen_call's h |
| `g_fn_ioh_names` | :3205 | `__auto_str_ctx`, `llvm_call_fn` | …and those of a handle type, which no summary makes a `sink` (__note_ioh_params, agora #776). |
| `g_fn_ireallocs` | :5074 | `walk_release` |  |
| `g_fn_keeps` | :2962 | `walk_release` | Per-function KEPT-parameter map (docs/MEMORY.md §7.6): indices of parameters whose value the body stores somew |
| `g_fn_link_exports` | :2545 | `walk_release` |  |
| `g_fn_link_sources` | :2544 | `walk_release` | Source identities stay unmangled in semantic tables and diagnostics. Only their LLVM linkage names enter the p |
| `g_fn_mutates` | :3535 | `walk_release` | Per-function container-mutation summary (docs/MEMORY.md §2.5). `g_fn_mutates[fname]` lists the 0-based paramet |
| `g_fn_mutates_witness` | :3536 | `__csv_has`, `mem_arg_consumption`, `resolve_clone_hooks` |  |
| `g_fn_noreturn` | :3669 | `walk_release` | Noreturn registry. `g_fn_noreturn[fname]` is `1` when a call to fname never returns to its caller. Seeded with |
| `g_fn_ohandkeeps` | :3293 | `walk_release` | …those of them whose type owns what it holds (it needs a drop, and is no raw string): the memory managed by ha |
| `g_fn_pos_syms` | :2540 | `walk_release` |  |
| `g_fn_rckeeps` | :2973 | `__rck_publish`, `walk_release` | Per-function SHARE-KEEP map (agora #793): indices of the parameters a share of which the body puts where it ou |
| `g_fn_rcp` | :3011 | `walk_release` | g_fn_rcp[f]: the Rc types whose payload the value f hands back may be read through (`:` and words, `%Rc__T` or |
| `g_fn_reallocs` | :3629 | `walk_release` | `g_fn_reallocs[fname]`: the parameters whose BUFFER the function may move or release (a reallocation, a free)  |
| `g_fn_reallocs_witness` | :3630 | `__csv_has`, `resolve_clone_hooks` |  |
| `g_fn_replaces` | :3640 | `walk_release` | `g_fn_replaces[fname]`: the `inout` parameters an owned field of which (or the whole value) the function may r |
| `g_fn_replaces_witness` | :3641 | `__csv_has`, `__empties_note`, `resolve_clone_hooks` |  |
| `g_fn_ret_alias` | :3526 | `walk_release` | Per-function returned-HANDLE map — the ownership dual of g_fn_ret_param, and deliberately a separate map rathe |
| `g_fn_ret_count` | :3674 | `__ret_blk_exit_flush`, `resolve_clone_hooks` | Count of `^` statements seen while compiling the current function body (closure bodies included — that over-co |
| `g_fn_ret_param` | :3512 | `walk_release` | Per-function returned-parameter map. `g_fn_ret_param[fname]` is the space-separated list of 0-based indices of |
| `g_fn_ret_view` | :3344 | `walk_release` | Per-function RETURNS-A-VIEW map. `g_fn_ret_view[fname]` is set when the body builds an aggregate one of whose  |
| `g_fn_rviews` | :3003 | `walk_release` | Per-function RESULT answer (A2's `rholds`, agora #422): `:` then the parameter indices whose own storage the v |
| `g_fn_safe` | :5101 | `walk_release` |  |
| `g_fn_semi` | :2794 | `resolve_clone_hooks` | A `;` defer inside a loop body (agora #655): see __dloop_open. |
| `g_fn_sink` | :2952 | `walk_release` | Per-function sink-parameter map: space-separated parameter indices from explicit signatures and consuming call |
| `g_fn_slice_decls` | :2494 | `mem_slice_decl_add`, `resolve_clone_hooks` | Cheap per-function gate for the Phase 2D slice machinery: most functions declare no owned slices at all, and t |
| `g_fn_stores` | :3278 | `walk_release` | The kept parameters whose value ends up somewhere the compiler drops — a literal, a local struct, a container  |
| `g_fn_strp` | :202 | `__auto_str_ctx`, `__own_sink_str_params`, `walk_release` |  |
| `g_fn_tdrops` | :5100 | `__fn_sync_params`, `__thr_unsync_drop` | …as the thread rules read them: the drops made with no synchronisation (__drops_close, built when one first as |
| `g_fn_unverified` | :3316 | `walk_release` | Retention through an unverified foreign or indirect call. Lifetime-only facts; kept separate from diagnostic e |
| `g_fn_unw` | :5236 | `__csv_has`, `__own_sink_str_params` | 1 while the function being compiled has an `inout` parameter that can hold a view: its calls are recorded as p |
| `g_fn_vcopies` | :3302 | `walk_release` | The parameters whose elements' views a function copies into another container it was handed, or into its resul |
| `g_fn_vholds` | :3029 | `walk_release` | Per-function HOLDER map of the values it keeps (agora #414): `:` then `h>k` pairs, parameter h may be left hol |
| `g_fn_vkeeps` | :2988 | `walk_release` | Per-function BUFFER-VIEW map (agora #301): indices of the parameters whose own storage — a String's buffer, a  |
| `g_fn_vkpend` | :2989 | `walk_release` |  |
| `g_fold_cap` | :137538 | `__fold_kind` |  |
| `g_fold_dscap` | :137570 | `__fold_kind` |  |
| `g_fold_dstores` | :137568 | `__fold_kind` |  |
| `g_fold_end` | :137577 | `__ext_collects`, `__fold_reg` |  |
| `g_fold_eolcap` | :137589 | `__fold_kind` |  |
| `g_fold_eols` | :137587 | `__fold_kind` |  |
| `g_fold_fcap` | :137547 | `__fold_jrnl_tok` |  |
| `g_fold_flags` | :137529 | `__sp_parts`, `dce_unw_resolve` | ── Late flag folding ────────────────────────────────────────────  Whether a callee takes a parameter over (si |
| `g_fold_flist` | :137545 | `__fold_jrnl_tok` |  |
| `g_fold_fn_end` | :137578 | `__vctl_write_range` |  |
| `g_fold_fsave` | :137574 | `__fold_flag_line` |  |
| `g_fold_fscap` | :137575 | `__fold_flag_line` |  |
| `g_fold_grown` | :137576 | `__fold_kind` |  |
| `g_fold_jcap` | :137553 | `__fold_kind` |  |
| `g_fold_jlist` | :137551 | `__fold_kind` | The flags a journal registration reads (nurl_journal_push_drop2), this round: a call made while one is registe |
| `g_fold_k` | :137579 | `__fold_operand` |  |
| `g_fold_ldcap` | :137573 | `__fold_kind` |  |
| `g_fold_loads` | :137571 | `__fold_kind` |  |
| `g_fold_map` | :137537 | `__fold_kind` | Six words per register: 0 kind (0 none, 1 i1 constant, 2 text alias), 1-2 the constant or the alias's byte ran |
| `g_fold_nds` | :137569 | `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_neol` | :137588 | `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_nf` | :137546 | `__fold_jrnl_tok`, `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_nj` | :137552 | `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_nld` | :137572 | `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_nrl` | :137566 | `__fold_kind`, `__vctl_write_range` |  |
| `g_fold_nt` | :137540 | `__fold_kind` |  |
| `g_fold_pc` | :137584 | `__rv_fn`, `__vctl_write_range` |  |
| `g_fold_pc0` | :137583 | `__rv_fn` |  |
| `g_fold_rlcap` | :137567 | `__fold_kind` |  |
| `g_fold_rlines` | :137565 | `__fold_kind` |  |
| `g_fold_tcap` | :137544 | `__fold_kind` |  |
| `g_fold_touched` | :137539 | `__fold_kind` |  |
| `g_fold_wa` | :137590 | `__fold_flush`, `__fold_write` |  |
| `g_fold_wb` | :137591 | `__fold_flush`, `__fold_write` |  |
| `g_fold_x` | :137580 | `__fold_jrnl_regs`, `__fold_last_arg`, `__fold_operand`, `__fold_store_flag` |  |
| `g_fold_y` | :137581 | `__fold_last_arg`, `__fold_operand`, `__fold_store_flag` |  |
| `g_fp` | :532 | `eng_fn_read` |  |
| `g_fp_mode` | :533 | `eng_fn_read` |  |
| `g_frozen_impls` | :3544 | `__coherence_register` | Whether the program declares any `% Frozen` impl (gen_call asks only then). |
| `g_frz_memo` | :3546 | `__lty_frozen`, `walk_release` | __ty_lend_frozen's answers, per lowered type (`0` / `1` / `2`). |
| `g_frzp_any` | :3542 | `__arcp_note` | Whether any callee takes a `% Frozen` handle (`frzp##`): what it lends is frozen as an Arc's payload is, and r |
| `g_fs_late_n` | :93990 | `__fs_late_add`, `__fs_late_emit` | A field's old value whose drop runs code of the program's own leaves the field before that code runs, as a bin |
| `g_func_count` | :2669 | `__csv_has`, `__gen_call_kwargs_body`, `store_closure_func`, `walk_release` |  |
| `g_fv_pidx` | :531 | `eng_fn_read` |  |
| `g_fv_ty` | :530 | `eng_fn_read` |  |
| `g_fx` | :632 | `eng_check_fn` |  |
| `g_fx_agg` | :634 | `eng_check_fn` |  |
| `g_fx_fetaken` | :639 | `eng_check_fn` |  |
| `g_fx_lent` | :636 | `eng_check_fn` |  |
| `g_fx_litp` | :635 | `eng_check_fn` |  |
| `g_fx_nocopy` | :633 | `eng_check_fn` |  |
| `g_fx_vpath` | :638 | `eng_check_fn` |  |
| `g_fx_vsrc` | :637 | `eng_check_fn` |  |
| `g_gc_open` | :5292 | `__gc_open_push` | The calls still running, innermost last (gen_call's number for each, a vector, g_gc_seq the last number): a fi |
| `g_gc_seq` | :5293 | `__gc_open_push` |  |
| `g_generic_struct_syms` | :2498 | `walk_release` |  |
| `g_generic_syms` | :2497 | `walk_release` |  |
| `g_hd_vis` | :37627 | `__hown_dyn` | (The functions the last walk met, for __hown_dyn's memo.) |
| `g_hfb_memo` | :73428 | `__bck_answers`, `walk_release` | __held_fallback's answers while the parked walks run (every summary is final then); 0 otherwise. |
| `g_hmemo_depth` | :116114 | `__is_owned_struct_ty` |  |
| `g_hmemo_log` | :116113 | `__is_owned_struct_ty` | ── Coinductive memo for the handle predicates ─────────────────────  `__is_owned_struct_ty` and `__clone_suppo |
| `g_hrp_n` | :1018 | `__hroute_park` |  |
| `g_hud_memo` | :116572 | `__seen_parent_of` | …and __holds_user_drop's, the same way. |
| `g_hud_pmemo` | :2768 | `__seen_parent_of` | __holds_user_drop's answers across questions, `<generation>:<0\|1>` per type: a `% Drop` impl registered later, |
| `g_hv_memo` | :84390 | `__hv_ty`, `walk_release` | Does a value of LLVM type `lty` hold views in its own storage that are no view of it itself - a `Vec` of slice |
| `g_hw_memo` | :527 | `eng_fn_read` |  |
| `g_ic_cap` | :106128 | `__resolve_handkeep_list` |  |
| `g_ic_dirty` | :106129 | `__resolve_handkeep_list` |  |
| `g_ic_hi` | :106132 | `__resolve_handkeep_list` |  |
| `g_ic_idx` | :106130 | `__resolve_handkeep_list`, `walk_release` |  |
| `g_ic_lo` | :106131 | `__resolve_handkeep_list` |  |
| `g_ic_n` | :106127 | `__resolve_handkeep_list` |  |
| `g_ic_next` | :106133 | `__resolve_handkeep_list` |  |
| `g_ic_off` | :106126 | `__resolve_handkeep_list` |  |
| `g_ic_rec` | :106125 | `__resolve_handkeep_list` | ── The implication rounds, semi-naively (agora #305) ────────────  The resolvers run their rounds until nothin |
| `g_ifr_edges` | :5080 | `walk_release` | …those of the edges whose handle may be a field path of the parameter — not an element read out of a container |
| `g_impl_name_syms` | :2503 | `walk_release` |  |
| `g_impl_pos_syms` | :2569 | `walk_release` | `@ fname` scan registration. Two files are free to each have a private `__get`-style helper IN THEIR OWN HEADS |
| `g_impl_ret_syms` | :2502 | `walk_release` |  |
| `g_impl_trait_syms` | :2504 | `walk_release` |  |
| `g_impl_unsafe` | :4632 | `__coherence_register`, `scan_fn_sigs` | 1 while scan_impl_decl reads an impl written `unsafe % Trait Type { }`. |
| `g_impls_final` | :118618 | `nurlc_print_help` | 1 once every impl of the program is registered (after the signature scan, verify_super_obligations): a `% Trai |
| `g_import_aliases` | :99962 | `__import_alias_check` | ── Closure expression \ param* → type { ... } ─────────────────── Generates a function pointer value that capt |
| `g_import_roots` | :3705 | `__alias_orig_name` | The directories an import may resolve into (--import-root=DIR, repeatable, else NURL_IMPORT_ROOTS=DIR:DIR…), c |
| `g_in_bases` | :39336 | `__sym_hash_n` |  |
| `g_in_cap` | :39335 | `__sym_hash_n` |  |
| `g_in_chunk` | :39354 | `__sym_hash_n` |  |
| `g_in_empty` | :39357 | `__sym_hash_n` |  |
| `g_in_end` | :39356 | `__sym_hash_n` |  |
| `g_in_match_arm` | :2484 | `emit_or_chain` | Non-zero while parsing a `??` match-arm body. The XOR-confusion warning in gen_ret keys off "a non-terminator  |
| `g_in_n` | :39339 | `__sym_hash_n` |  |
| `g_in_nb` | :39337 | `__sym_hash_n` |  |
| `g_in_nbcap` | :39338 | `__sym_hash_n` |  |
| `g_in_pos` | :39355 | `__sym_hash_n` |  |
| `g_in_tab` | :39334 | `__sym_hash_n` | ── Interned strings ────────────────────────────────────────────── Every key and every plain value the symbol  |
| `g_in_unsafe` | :4635 | `resolve_clone_hooks` | 1 while the body of an `unsafe` function (or of a closure inside one) is being compiled. |
| `g_init_globals` | :2467 | `const_eval_int` | Globals set once at program start (`: ( Locked T ) g ( make )`), as `<name> <function> <type>;` triples: the e |
| `g_init_terminated` | :5440 | `__blit_ok` | g_init_terminated — 1 while a `:` binding's own INITIALISER terminated the block and the statement's remaining |
| `g_inl_wrap` | :5347 | `walk_release` | Inline-wanting functions that use no crypto primitive themselves, by emission order (emit_fn_ir): the candidat |
| `g_inl_wrap_n` | :5348 | `__emit_fn_ir`, `flush_simd_deferred`, `walk_release` |  |
| `g_inst_done` | :126940 | `flush_deferred_instantiations` | flush_deferred_instantiations: emit all queued generic instantiations. Re-reads count each iteration so transi |
| `g_inst_tmpl` | :4687 | `gen_import_decl` | The template a generic instance is being compiled from (its unsafe-ness). |
| `g_io_copy_dst` | :3234 | `__blit_ok` |  |
| `g_io_copy_src` | :3233 | `__blit_ok` | A plain copy's source and destination while the right-hand side of `: dst src` compiles (gen_let_or_struct): t |
| `g_io_curlit` | :3224 | `__csv_has` | Invoke-only precision (AGORA-1359, docs/MEMORY.md §7.4): the closure literal whose body is compiling, and the  |
| `g_io_curlit_caps` | :3225 | `__csv_has` |  |
| `g_io_defn` | :3243 | `__blit_ok`, `resolve_clone_hooks` | How many plain copies of closure roots deferred in the function being compiled (reset with the per-function re |
| `g_io_fns` | :3237 | `resolve_clone_hooks` | Functions that parked invoke-only destination edges, walked by the module-end pass (__io_resolve). |
| `g_io_litcaps` | :3229 | `__csv_has` | The candidate captures of the literal being created, gathered at its capture loop (before the body scope is pu |
| `g_irealloc_any` | :5096 | `__words_cond` |  |
| `g_irealloc_edges` | :5073 | `walk_release` | g_fn_ireallocs and its call edges (resolve_irealloc_summaries). |
| `g_irealloc_fns` | :5095 | `__words_cond` | …and the functions that have such an edge, and whether any function has such a summary (the walks ask g_fn_ire |
| `g_iter_byname` | :54182 | `__iter_byname_note`, `walk_release` | Where the by-name rule refused a change of a container a `~` loop iterates (`<file>:<line>` → `1`), or parked  |
| `g_iter_cur_pend` | :54187 | `__iter_emit_or_hold`, `resolve_pending_iter_mut`, `walk_release` | The walk's messages held back so: under `*recs` one a line, in order — `<file>:<line>` of the change, the line |
| `g_iter_refused` | :54174 | `__iter_refused_note`, `walk_release` | Where a closure that changes a container a `~` loop iterates was refused, run inside that loop (__iter_closure |
| `g_iter_resolved` | :54190 | `resolve_pending_iter_mut` | 1 once resolve_pending_iter_mut has run: the by-name answers are known, and a walk parked until the summaries  |
| `g_join_calls` | :5016 | `__sym_snapshot`, `emit_or_chain` | …and the calls (or `!`) of the `?` / `??` join last compiled, when each of its live arms answers by one; `` ot |
| `g_join_deep` | :5026 | `__blit_ok`, `__ret_blk_exit_flush`, `__sym_snapshot`, `emit_or_chain` | …and whether one of those arms lent what it bound there (a view, a field of one): the assignment copies the jo |
| `g_join_droot` | :5028 | `__sym_snapshot`, `emit_or_chain` | (…and the binding that arm read: what a refusal names.) |
| `g_join_flends` | :4936 | `__ret_blk_exit_flush`, `__sym_snapshot`, `emit_or_chain` | Whether a lending arm of the last `?` / `??` lent a field of this frame's own value (`? c . p s ( mk )`, p a l |
| `g_join_ldepth` | :5035 | `__blit_ok`, `__ret_blk_exit_flush`, `__sym_snapshot`, `emit_or_chain` | …and, for a join bound by `:` (whose arms are no deeper than the binding, so nothing is copied there), how dee |
| `g_join_ldroot` | :5036 | `__sym_snapshot`, `emit_or_chain` |  |
| `g_join_lent` | :5023 | `__sym_snapshot`, `__vb_tail_takes`, `emit_or_chain` | Did an arm of the join that last published its ownership (`__last_join_own__`) lend what it yields — the const |
| `g_join_pkept` | :5160 | `__arm_flends`, `__mem_udrop_bind_flag`, `__ret_blk_exit_flush`, `resolve_clone_hooks` | 1 once an arm of the join being compiled yielded such a payload (__arm_flends): the `:` binding the join's val |
| `g_join_rdepth` | :4973 | `__blit_ok`, `__blk_bind_tt`, `__ret_blk_exit_flush`, `__sym_snapshot` +1 | The scope depth of the binding the next `?` / `??` hands its value to, when that binding is assigned (`= t ? … |
| `g_jpb_depth0` | :4988 | `__blk_bind_tt` |  |
| `g_jpb_last` | :4991 | `__blit_ok` | What the `:` binding being made took over from its join, while it is registered: those owners are its own now, |
| `g_jpb_list` | :4987 | `__blit_ok`, `__blk_bind_tt`, `__jpb_jdepth` |  |
| `g_jpb_on` | :4986 | `__blit_ok`, `__blk_bind_tt` | A `:` binding of a `?` / `??` (docs/MEMORY.md §2.2): the owner an arm selects moves into the binding on that p |
| `g_kill_ix` | :929 | `eng_effect`, `eng_fn_begin` |  |
| `g_kill_spared` | :933 | `eng_effect`, `eng_kills` |  |
| `g_last_alloc_reg` | :2903 | `__blit_ok`, `__csv_has`, `is_ptr_ty`, `mem_arg_consumption` +1 | The register a fresh allocation's address is in (nurl_alloc, nurl_zalloc, malloc, calloc, alloc, zalloc — thro |
| `g_last_alloc_size` | :2909 | `__csv_has`, `is_ptr_ty`, `mem_arg_consumption`, `resolve_clone_hooks` | …and its byte count, when that memory is not zeroed (nurl_alloc, nurl_malloc, malloc): a cast of it to a struc |
| `g_last_cast_direct` | :2454 | `__gen_cast_body` | 1 when the last cast cast a binding (gen_cast; gen_agg_lit reads it) |
| `g_last_closure_cs` | :2634 | `__csv_has` |  |
| `g_last_closure_fn` | :1013 | `__csv_has` |  |
| `g_last_closure_nonsend` | :2617 | `__csv_has` | record per impl block, verified after scan_fn_sigs once every impl across the program (incl. imports) is regis |
| `g_last_type_ptr` | :39162 | `nurl_str_cmp` |  |
| `g_layout_line` | :268 | `read_type_layouts` | (AGORA-1372) The line of the declaration read_type_layouts reparses: on it the reconstructed body starts at th |
| `g_layout_ord` | :269 | `read_type_layouts` |  |
| `g_layouts_final` | :272 | `nurlc_print_help` | 1 once every named layout is read (read_type_layouts): an answer about a type's fields may be kept from then o |
| `g_lazy` | :111888 | `nurlc_print_help`, `walk_release` |  |
| `g_lazy_edges` | :111918 | `lazy_reach`, `nurlc_print_help`, `walk_release` | The program's reference graph, collected while scan_fn_sigs walks every file (0 when lazy compilation cannot r |
| `g_lazy_force` | :111890 | `gen_fn_decl_or_lazy`, `gen_import_decl`, `verify_super_obligations` |  |
| `g_lazy_live` | :111920 | `lazy_reach`, `walk_release` | The functions lazy_reach found reachable from the roots: compiled in place. |
| `g_lazy_queue` | :111892 | `gen_fn_decl_or_lazy` |  |
| `g_lazy_root` | :111889 | `nurlc_print_help` |  |
| `g_lazy_scan` | :111891 | `gen_fn_decl_or_lazy` |  |
| `g_lazy_trace` | :111893 | `nurlc_print_help` |  |
| `g_lc_at` | :4738 | `mem_lent_cond` |  |
| `g_lc_seq` | :4737 | `mem_lent_cond` | mem_lent_cond's calls, counted (`g_lc_seq`), and the one that last published which call its bit answers for (` |
| `g_lc_want` | :4739 | `__mb_slice_tmp_flag`, `mem_lent_cond` |  |
| `g_lendcopy_any` | :67220 | `__lendcopy_note` | 1 once a `:` has bound a struct copy of a lend in this module (__lendcopy_note, agora #798): only then do `:`, |
| `g_let_self_src` | :5045 | `__blit_ok` | `: T s s`: the slot of the binding the new one shadows (agora #792). |
| `g_lib_fields` | :4652 | `__lib_gen_fields`, `gen_struct_decl` | The field names of the structs the standard library declares: field → the structs that have one so named (__li |
| `g_lib_kind_memo` | :5070 | `walk_release` |  |
| `g_lib_root` | :66300 | `bck_record` |  |
| `g_lib_safe` | :4640 | `resolve_clone_hooks` | 1 while a standard-library function whose body uses no raw memory is being compiled (__lib_body_raw): it is sa |
| `g_libraw_memo` | :4641 | `__priv_helper_safe`, `resolve_clone_hooks` |  |
| `g_lint` | :5425 | `walk_release` | Unused-symbol lint (opt-in via `--lint`). Default OFF so ordinary builds — and the compiler's own bootstrap, w |
| `g_lint_fpend` | :5431 | `lint_init`, `walk_release` | g_lint_fpend — the redundant-free lint's pending release calls (see lint_free_cand). |
| `g_lint_gen` | :5432 | `lint_fn_begin` |  |
| `g_lint_reads` | :5428 | `lint_init`, `walk_release` |  |
| `g_lint_recording` | :5447 | `nurlc_print_help` | 1 only during the main parse_program pass. Cleared before flush_deferred_instantiations so synthetic generic m |
| `g_lint_syms` | :5426 | `lint_init` |  |
| `g_lint_used` | :5427 | `lint_init` |  |
| `g_list_sources` | :134541 | `walk_release` | `--list-sources=TAG`: each source file the compile reads, once, on stderr, as a record source:TAG <length> <na |
| `g_list_tag` | :134542 | `walk_release` |  |
| `g_lit_inert` | :336 | `__mb_slice_tmp_flag` |  |
| `g_live_lexers` | :39666 | `__lx_is_space` |  |
| `g_live_symtables` | :39665 | `__sym_n32` |  |
| `g_llh_set` | :333 | `mem_local_lend_of`, `mem_ret_local_lend` |  |
| `g_lm_calls` | :3464 | `__mb_slice_tmp_flag`, `mem_arg_consumption` | While an aggregate literal is built (g_lm_depth > 0): every bare identifier a call in it hands to its callee,  |
| `g_lm_depth` | :3466 | `__mb_slice_tmp_flag` |  |
| `g_lm_inner` | :3465 | `__mb_slice_tmp_flag` |  |
| `g_lm_pend` | :3467 | `__lm_moved_names`, `walk_release` |  |
| `g_lm_pend_n` | :3473 | `__lm_moved_names` |  |
| `g_loop_args` | :5190 | `__loop_clo_replay`, `walk_release` | …and those calls: `largs` in this table, `nest\|cdepth\|clo\|name\|callee\| aix\|gen` words (__loop_arg_note). |
| `g_loop_body_open` | :1019 | `gen_block_stmts`, `gen_foreach`, `gen_loop` |  |
| `g_loop_break_used` | :3685 | `walk_release` | `g_loop_break_used[serial]` is `1` when a `break` targeting the loop numbered `serial` (g_loop_serial, which n |
| `g_loop_clo_depth` | :2919 | `gen_foreach`, `gen_loop` | The closure depth (g_bck_closure_depth) at which the innermost loop whose labels `__loop_exit__` / `__loop_che |
| `g_loop_nest` | :2792 | `gen_foreach`, `gen_loop` |  |
| `g_loop_serial` | :3167 | `gen_foreach`, `gen_loop` |  |
| `g_lsc_memo` | :116677 | `__lib_state_closed` | Does everything a value of `ty` holds belong to the standard library (`__core_lib_state`)? `lib`: the type was |
| `g_lsrc_imemo` | :4722 | `__bck_answers`, `walk_release` | …and as bits per callee (mem_fn_lends_arg). |
| `g_lsrc_memo` | :4720 | `__bck_answers` | What each callee lends (mem_fn_lend_sources), once every summary is final: the deferred walks' memo, 0 outside |
| `g_lt_cache` | :39353 | `__lx_is_space`, `__sym_hash_n` | The line indexes of interned texts, one per text: a list of [next, text, index, count] nodes. An interned text |
| `g_lview_n` | :4948 | `mem_note_lview`, `resolve_clone_hooks` | How many bindings of the function being compiled view a value held elsewhere (`__lview`, mem_note_lview): none |
| `g_m_heldcol` | :3579 | `emit_or_chain` |  |
| `g_m_heldtys` | :3578 | `emit_or_chain`, `mem_arg_consumption` | The holders (lowered types, each ended by `\n`) that the calls of the `??` scrutinee being generated took as a |
| `g_match_ser` | :2791 | `emit_or_chain` |  |
| `g_max_nesting` | :150 | `walk_release` | The limit, 0 for none: --max-nesting / NURL_MAX_NESTING, else 1000 (nurlc_print_help says so too). |
| `g_max_nesting_set` | :153 | `walk_release` | Who set g_max_nesting: 0 the default or the variable, 1 a flag, 2 --max-nesting-fixed (then nothing changes it |
| `g_maybe_moved` | :2698 | `walk_release` |  |
| `g_member_obj` | :2803 | `__mb_slice_tmp_flag`, `__place_field_ok`, `mem_arg_consumption` |  |
| `g_member_path` | :4927 | `__mb_slice_tmp_flag`, `emit_or_chain` |  |
| `g_member_path_on` | :4926 | `__blit_ok`, `__mb_slice_tmp_flag`, `__ret_blk_exit_flush`, `__sym_snapshot` +6 | The field path the last member read named (`. . s a h` → `s.a.h`; an element read through a pointer is the poi |
| `g_member_path_raw` | :4930 | `__mb_slice_tmp_flag` | …and 1 when that path stopped at a raw pointer (gen_member): the fields of an element read through it are the  |
| `g_mlent_n` | :4743 | `__mlent_note`, `resolve_clone_hooks` |  |
| `g_mo_own` | :682 | `move_out` |  |
| `g_mo_pre` | :681 | `move_out` |  |
| `g_mo_vid` | :680 | `eng_check_fn`, `eng_stmt`, `move_out` |  |
| `g_mode_set` | :2897 | `walk_release` | 1: a flag on the command line chose how ownership is decided (--walk-decides, --emit-core, --engine…, --walk-… |
| `g_mono_tparam_tys` | :3758 | `gen_import_decl` | Space-separated list of the concrete type-arguments substituted for a generic function's type parameters in th |
| `g_most_n` | :5018 | `__most_init`, `resolve_clone_hooks` | The `: ~` bindings of the function being compiled whose `__most` is kept. |
| `g_mp` | :137653 | `__ext_collects`, `__mp_query`, `__sp_parts` | ── Journal elision ───────────────────────────────────────────────── A temporary registered with the panic jou |
| `g_mp_cclone` | :137665 | `__mp_query` |  |
| `g_mp_cdrop` | :137664 | `__mp_query` | The runtime's closure-environment entries run a method of the env they are handed — its drop, its copy, its cr |
| `g_mp_csend` | :137666 | `__mp_query` |  |
| `g_mp_rt` | :137654 | `__ext_collects`, `__mp_query`, `__sp_parts` |  |
| `g_mplx` | :5131 | `emit_or_chain`, `resolve_clone_hooks` | The matches over a call whose lend no name carries, of the function compiling now: `ser=sx` words, its source  |
| `g_msealed` | :2829 | `__mb_slice_tmp_flag` | The last field read (gen_member) was out of a sealed representation, at any depth of its chain, or out of a bi |
| `g_msealed_ty` | :2830 | `__mb_slice_tmp_flag` |  |
| `g_mv_end` | :559 | `eng_fn_begin` |  |
| `g_nc_flag_caps` | :3115 | `__csv_has` | The captures of the closure being built that cannot be copied, owned by a binding of the enclosing frame, in a |
| `g_nc_hand` | :337 | `__ret_blk_exit_flush` |  |
| `g_nc_own_caps` | :3120 | `__csv_has` | …and those of a closure returned from the frame: the env owns them under a flag of its own, which the body cle |
| `g_ncl_n` | :4944 | `__nc_bind_lend_note`, `resolve_clone_hooks` | How many bindings of the function being compiled hold a value that cannot be copied which a call may lend (`__ |
| `g_need_rawstr_drop` | :5008 | `emit_rawstr_release` | Did the arm mem_arm_hown last answered for take a payload out of an enum? 1 once a parked raw text's release w |
| `g_nest_abort` | :156 | `__nest_die` | 1 once a program passed the nesting limit: every parse_program walk stops at the declaration it is in, without |
| `g_nest_depth` | :147 | `__ice_report`, `__nest_enter`, `gen_expr`, `gen_stmt` +1 | The nesting limit (see `── Nesting limit` above gen_expr): the gen_expr / gen_stmt / parse_type levels open no |
| `g_nl_buf` | :107970 | `__tb_mark` | Newlines, copied out of one buffer that only ever grows (doubling): a stored body's line breaks (collect_fn_bo |
| `g_noaddr_depth` | :2770 | `__ty_no_address_enum` |  |
| `g_noaddr_stamp` | :2771 | `__ty_no_address_enum` |  |
| `g_noaddr_vis` | :2772 | `__ty_no_address_enum` |  |
| `g_nroots_memo` | :5128 | `__clo_cond_live`, `__cond_holds`, `resolve_cond_edges`, `walk_release` | (The names each source expression lends out of, asked by resolve_cond_edges: `:` and its words, per sx.) |
| `g_open_bind_col` | :3176 | `__blit_ok` |  |
| `g_open_bind_line` | :3175 | `__blit_ok` |  |
| `g_open_bind_name` | :3174 | `__blit_ok` | The binding whose initialiser is being generated (name, and where its `:` statement starts), "" outside one. A |
| `g_origin_functions` | :104765 | `walk_release` |  |
| `g_origin_named` | :104763 | `__origin_pfx`, `origin_expr` |  |
| `g_origin_nodes` | :104762 | `bck_record_inferred_escape`, `origin_expr` | Return-escape inference (docs/MEMORY.md §2.8): record that the enclosing function may RETURN this bare-identif |
| `g_origin_returns` | :104766 | `walk_release` |  |
| `g_origin_work` | :104764 | `bck_record_inferred_escape`, `origin_expr` |  |
| `g_ost` | :5004 | `walk_release` | What the function being compiled hands back when it answers "owned" (agora #594, mem_ost_note) — per function, |
| `g_outer_params` | :1012 | `resolve_clone_hooks` |  |
| `g_own_vec` | :4751 | `scan_type_names` | 1 when the program declares a generic struct of its own named `Vec`, outside the standard library's core/vec.n |
| `g_owned_globals` | :2462 | `const_eval_int` | Names of the mutable string globals that own their buffer (each has a compiler-emitted `<name>__nurlown` flag) |
| `g_ownflag_n` | :4742 | `__mark_ownflag` | How many owners __mark_ownflag has recorded in this module: none, and __is_ownflag answers without building a  |
| `g_part_n` | :4956 | `__mem_udrop_bind_flag`, `resolve_clone_hooks` | How many bindings of the function being compiled are cursors over part of a value (`__alias_part`) or may hold |
| `g_pay_full` | :68186 | `__ty_kids` |  |
| `g_pay_gen` | :68188 | `__ty_kids` |  |
| `g_pay_libopq` | :68184 | `__name_is_inst`, `__ty_kids` |  |
| `g_pay_memo` | :68189 | `__ty_kids`, `walk_release` |  |
| `g_pay_nodes` | :68182 | `__name_is_inst`, `__ty_kids` | ── What sits in an Arc's payload (agora #646) ─────────────────────  A `??` payload lent by a call over a valu |
| `g_pay_opq` | :68183 | `__name_is_inst`, `__ty_kids` |  |
| `g_pay_seen` | :68187 | `__ty_kids`, `walk_release` |  |
| `g_pay_wv` | :68185 | `__name_is_inst`, `__ty_kids` |  |
| `g_pd_ek` | :5089 | `__sx_elem_head`, `resolve_clone_hooks`, `walk_release` |  |
| `g_pd_put` | :3489 | `__pderiv_cparams`, `__pderiv_params`, `resolve_clone_hooks` | …and the slots of the locals parameters were PUT into that way, or by a literal (`: H x @ H { h 1 }`): the who |
| `g_pderiv` | :5107 | `__pd_holds_storage`, `__pderiv_cparams`, `__pderiv_params`, `resolve_clone_hooks` | The handle bindings of the safe function compiling now that were read out of a parameter — an element (`( vec_ |
| `g_pderiv_cn` | :5117 | `__pderiv_cnote`, `resolve_clone_hooks` | …and those read out of one only where a source expression lends out of what it names — a lend no name carries  |
| `g_pending_escape` | :3427 | `walk_release` | Deferred interprocedural-escape checks (docs/MEMORY.md §3 forward / generic boundary). A stack reference passe |
| `g_pending_impl` | :3449 | `walk_release` | Deferred summary IMPLICATIONS (docs/MEMORY.md §2.7 / §2.8). A summary is inferred as each body compiles, so a  |
| `g_pending_inline` | :4516 | `gen_fn_decl_or_lazy`, `parse_toplevel_decl`, `resolve_clone_hooks`, `scan_fn_sigs` | g_pending_inline is the `inline` prefix's counterpart to g_pending_simd: set when the parser consumes a TT_INL |
| `g_pending_pub` | :4505 | `parse_toplevel_decl`, `scan_fn_sigs`, `vis_take_pending_pub` | Visibility (grammar v2.0). Tracks the source-file of every @-defined function and per-file strict-mode opt-in. |
| `g_pending_raw` | :4525 | `scan_fn_sigs` |  |
| `g_pending_rawrep` | :4529 | `gen_struct_decl`, `parse_toplevel_decl` | `raw : Name { … }`: the struct's fields carry an invariant its API keeps (a device address that must stay insi |
| `g_pending_simd` | :4511 | `parse_toplevel_decl`, `resolve_clone_hooks`, `scan_fn_sigs` | g_pending_simd is the `simd` prefix's counterpart to g_pending_pub: set when the parser consumes a TT_SIMD ahe |
| `g_pending_unsafe` | :4518 | `gen_ffi_decl`, `parse_toplevel_decl`, `resolve_clone_hooks`, `scan_fn_sigs` | The `unsafe` prefix parsed ahead of the next declaration. |
| `g_pfo_links` | :3066 | `__param_consumed`, `__pfo_lend_note` |  |
| `g_pfo_via` | :3065 | `__mem_payload_local_lend1`, `__pfo_lend_note`, `mem_join_local_lend`, `mem_ret_local_lend` |  |
| `g_pk_cond_any` | :3496 | `__pderiv_params`, `__udrop_sink_params` | …and whether any `%K:callee:k` condition was made (__pk_note): only then are the keep summaries settled before |
| `g_pk_last` | :3484 | `mem_arg_consumption` | The parameters a call keeps of its arguments (__pk_note): the value it hands back may hold them — read by __pd |
| `g_pkgver_memo` | :40885 | `__lx_is_space` | ── `( pkg_version )` ───────────────────────────────────────────  `( pkg_version )` is the `version` of the pa |
| `g_pl_chain_depth` | :3062 | `__pl_chain_sub` | How deep __mem_payload_local_lend1 follows a root that is itself a lend. |
| `g_pl_memo` | :3067 | `__pl_chain_sub` |  |
| `g_pl_qid` | :3063 | `__pl_chain_sub` |  |
| `g_pl_seen` | :3500 | `gen_foreach`, `mem_note_plend`, `mem_note_plroot`, `resolve_clone_hooks` | …and whether a `??` payload or a `~` loop element has been bound in it (`__plend` / `__plroot` / `__econt`): o |
| `g_place_got` | :2813 | `__gen_field_store_body`, `__mb_slice_tmp_flag`, `__place_field_ok` |  |
| `g_place_want` | :2812 | `__gen_field_store_body`, `__mb_slice_tmp_flag`, `__place_field_ok` | A field read or written in place (__gen_member_body, __gen_field_store_body): set just before the object is ge |
| `g_plp_n` | :4744 | `__mem_udrop_bind_flag` |  |
| `g_pmove_n` | :4960 | `__mem_udrop_bind_flag`, `resolve_clone_hooks` | How many bindings of the function being compiled took over a `% Drop` parameter's own value (`: R q p`, `__pmo |
| `g_pp` | :786 | `__pp_init` |  |
| `g_pp_ix` | :787 | `__pp_init` |  |
| `g_prim_print` | :235 | `core_print_prims` |  |
| `g_prim_used` | :236 | `core_print_fn`, `core_print_prims` |  |
| `g_priv_file_count` | :2536 | `priv_file_id` |  |
| `g_priv_file_ids` | :2535 | `walk_release` | `??`/`?` arms). Consumers that NEED a value (a cast, a let/assign) die with this appended, so "produced no val |
| `g_priv_owner_files` | :2538 | `walk_release` |  |
| `g_priv_owner_ids` | :2537 | `walk_release` |  |
| `g_priv_warned` | :2539 | `walk_release` |  |
| `g_privglob` | :4646 | `scan_fn_sigs` |  |
| `g_privsafe_assumed` | :4643 | `__priv_helper_safe` |  |
| `g_privsafe_depth` | :4642 | `__priv_helper_safe` |  |
| `g_privsafe_n` | :4645 | `__priv_helper_safe`, `__privsafe_withdraw` |  |
| `g_privsafe_tab` | :4644 | `__priv_helper_safe` |  |
| `g_privsrc` | :4648 | `__priv_src_note` |  |
| `g_pt_star` | :1842 | `parse_type_paren`, `parse_type_ptr` | Raw-pointer types parse_type has read (`*T` anywhere but inside a closure type): a struct field whose type mov |
| `g_ptr_own_n` | :2802 | `__ptr_own_set`, `resolve_clone_hooks` |  |
| `g_ptrtab` | :2719 | `walk_release` |  |
| `g_raw_fns` | :4524 | `scan_fn_sigs` | `raw @ f …` (grammar v2.9): f's body may use raw memory, as an `unsafe` one's may, and f's CALLER must vouch f |
| `g_raw_probe` | :350 | `__lib_body_raw`, `__raw_call_die`, `bck_check_raw_call` |  |
| `g_rawl_memo` | :66916 | `__rawl_bits`, `walk_release` | The raw-memory primitives: what they hand out or take is memory the checker cannot follow. The standard librar |
| `g_rawlit_n` | :2815 | `mem_note_rawlit`, `resolve_clone_hooks` |  |
| `g_rawlit_pending` | :2814 | `__mb_slice_tmp_flag`, `mem_note_rawlit`, `mem_rawlit_unclaimed`, `resolve_clone_hooks` |  |
| `g_rawret_memo` | :66973 | `__fn_raw_ret`, `walk_release` |  |
| `g_rbv_memo` | :77848 | `walk_release` | __rv_bare_params' answers, per callee: a callee's declared parameter types do not change once known (one whose |
| `g_rc_depth` | :21770 | `run_cap_invokes` | What a closure body runs of what its capture holds - a closure in a struct, an element, one a call handed back |
| `g_rc_direct_memo` | :3550 | `__dyn_impl_tys`, `walk_release` |  |
| `g_rc_idset` | :3565 | `__dyn_impl_tys`, `walk_release` |  |
| `g_rc_nsets` | :3566 | `__dyn_impl_tys` |  |
| `g_rc_reach_memo` | :3549 | `bck_elem_keeper`, `walk_release` | __rc_reach's answers, per lowered type (the bar list, `-` for none), and __rc_direct's. |
| `g_rc_setid` | :3564 | `__dyn_impl_tys`, `walk_release` | The Rc type sets the borrow walk notes, interned: each set is written once, and a note names it by its number  |
| `g_rce_n` | :2850 | `bck_closure_effects_run` |  |
| `g_rce_noclo` | :8974 | `__rce_pending`, `walk_release` | Does a call of `cn` hand back a closure whose effects no answer says yet: `cn` is compiled after its caller (d |
| `g_rcfresh_n` | :2840 | `__rc_share_note` | The fresh Rc handles of this compile (__rc_share_note): a handle bound by `:` from `rc_new` / `rc_zero` is pri |
| `g_rcfresh_okc` | :2849 | `__rcfresh_use`, `mem_arg_consumption` |  |
| `g_rcfresh_okl` | :2848 | `__rcfresh_use`, `mem_arg_consumption` | The place of the bare argument of such a call that the next gen_ident reads, line and column; 0 where none. |
| `g_rcfresh_on` | :2845 | `__rc_share_note`, `resolve_clone_hooks` | 1 while the function compiling now (its closure bodies included) has made a fresh handle: gen_ident asks only  |
| `g_rcfresh_tab` | :2841 | `__rc_share_note` |  |
| `g_rck_pend` | :2974 | `__rck_publish`, `walk_release` |  |
| `g_rcp_fall` | :3018 | `walk_release` | …and the functions a value of which falls off with no row (__bck_fall_ret_record). |
| `g_rcp_on` | :3016 | `mem_arg_consumption` | …asked only once the module has read an Rc's payload (`rc_get`, gen_call): with none read, no value is read th |
| `g_rcv_n` | :70513 | `__sva_ty`, `__udrop_release_tmp_at` | …and a value no binding names, handed to `callee` — a call's result, a literal, a join or a block of such: the |
| `g_rd_at` | :861 | `eng_select` |  |
| `g_rd_w` | :862 | `eng_select` |  |
| `g_res_type_syms` | :1581 | `walk_release` | ── Res-type NURL tracking (must be declared before parse_type_res) ── g_res_type_syms is initialized to a new  |
| `g_ret_blk_exit` | :9618 | `__ret_blk_exit_flush`, `gen_block_expr` | (A lend a return hands back out of a parameter owned by its drop flag is parked while the return compiles (g_r |
| `g_ret_clo_share` | :3088 | `__csv_has`, `__mb_slice_tmp_flag` |  |
| `g_ret_forbidden` | :2478 | `__gen_stmt_level`, `__sym_snapshot`, `gen_logical_or_bitwise_and`, `gen_logical_or_bitwise_or` +1 | Cascade guard: 1 while parsing a VALUE OPERAND (a binary/unary/cast/ member operand, a call argument, a `?`/`? |
| `g_ret_lit_lex` | :3087 | `__ret_blk_exit_flush` |  |
| `g_ret_lit_pos` | :3083 | `__ret_blk_exit_flush` | Where the literal a `^` hands back starts (`^ @ H { … }`), and the names read in it after a closure literal it |
| `g_ret_lq` | :3064 | `__ret_blk_exit_flush` |  |
| `g_ret_sl_ids` | :5212 | `__ret_blk_exit_flush` | The owned slices a returned join may hand back (their keys) and the value it hands back: mem_drop_owned releas |
| `g_ret_sl_val` | :5213 | `__ret_blk_exit_flush` |  |
| `g_ret_vlex` | :3078 | `__ret_blk_exit_flush` |  |
| `g_ret_vpos` | :3077 | `__ret_blk_exit_flush`, `__sym_snapshot`, `emit_or_chain` | Where the value a `^` hands back starts (a lexer and a token position): the return's operand, and through it a |
| `g_retcap_n` | :2817 | `resolve_clone_hooks` |  |
| `g_retclo_n` | :2816 | `resolve_clone_hooks` |  |
| `g_retcloeff_n` | :2832 | `__bck_rce_rows` |  |
| `g_retclom_n` | :2852 | `__bck_rce_rows` |  |
| `g_retfwdc_n` | :4708 | `__retfwd_chain_note` | How many chained lend notes (`retfwdc##fn`) this module made: none, and the module-end passes ask none (agora  |
| `g_rf_born` | :552 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_rf_lt` | :553 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_rf_seq` | :551 | `eng_read`, `rawf_touch` |  |
| `g_rf_vt` | :554 | `eng_fn_begin`, `eng_fn_read` |  |
| `g_root_syms` | :3033 | `walk_release` | The module's root symbol table, for the type questions asked where no table is at hand (__is_handle_ty on a st |
| `g_rp_calls` | :2740 | `mem_arg_consumption`, `resolve_clone_hooks` |  |
| `g_rp_d0` | :2739 | `resolve_clone_hooks` | For the function being compiled (agora #386): the block depth of its body's top-level statements (-1: none), a |
| `g_rp_nstmt` | :2763 | `gen_stmt`, `resolve_clone_hooks` |  |
| `g_rp_rd` | :2762 | `__csv_has`, `bck_note_read`, `gen_stmt`, `resolve_clone_hooks` | …and how many reads the top-level statement being compiled has made so far, nested blocks, arms and joins incl |
| `g_rp_sc` | :2748 | `gen_logical_and`, `gen_logical_or` | …and how many `&` / `\|` right operands enclose the code being compiled (__rp_apply), and how many statements o |
| `g_rpg_bw` | :4677 | `emit_or_chain`, `gen_block_expr`, `gen_block_stmts`, `resolve_clone_hooks` |  |
| `g_rpg_cur` | :67377 | `__lend_pending` |  |
| `g_rpg_cur_id` | :67378 | `__lend_pending` |  |
| `g_rpg_cur_pfx` | :67379 | `__lend_pending` |  |
| `g_rpg_dup_param` | :200 | `__ret_blk_exit_flush` | The parameter a returned value is a `( mem_dup … )` copy of (gen_ret → __rprov_bind_x), `` otherwise (AGORA-94 |
| `g_rpg_e` | :67368 | `__lend_pending` | …and what a slot reaches only through what it holds: a copy of a parameter (`( mem_dup p )`, record `11`) hold |
| `g_rpg_ecap` | :67400 | `resolve_pending_ret_escapes` |  |
| `g_rpg_edge` | :67398 | `resolve_pending_ret_escapes` |  |
| `g_rpg_f` | :67395 | `__lend_pending` | A function's row, RPG_FW words: 0 its name (a copy), 1 1 when it has records, 2 what its other summaries say i |
| `g_rpg_fcap` | :67397 | `__lend_pending` |  |
| `g_rpg_fid` | :67380 | `__lend_pending` |  |
| `g_rpg_list` | :106427 | `__rpg_asks` | The records of function `f`, in order: g_rpg_list[ row 11 .. next ). |
| `g_rpg_litv` | :4678 | `__mb_slice_tmp_flag`, `resolve_clone_hooks` |  |
| `g_rpg_me_id` | :67415 | `resolve_clone_hooks`, `resolve_pending_ret_escapes` |  |
| `g_rpg_me_self` | :67414 | `resolve_clone_hooks` |  |
| `g_rpg_names` | :67376 | `__lend_pending`, `walk_release` |  |
| `g_rpg_nedge` | :67399 | `resolve_pending_ret_escapes` |  |
| `g_rpg_nfn` | :67396 | `__lend_pending` |  |
| `g_rpg_nown` | :67408 | `__rpg_asks` |  |
| `g_rpg_nrec` | :67358 | `__lend_pending` |  |
| `g_rpg_nslot` | :67374 | `__lend_pending` |  |
| `g_rpg_nuns` | :67410 | `__fn_sync_params` |  |
| `g_rpg_on` | :4665 | `resolve_clone_hooks` | …and its graph is recorded (g_rpg): raw code with a parameter that can hold storage. Without one, nothing the  |
| `g_rpg_oret` | :4685 | `resolve_clone_hooks` | g_rpg_oret: the function compiling is raw code that hands back such a value — the only place what its values A |
| `g_rpg_ovreads` | :4682 | `__ret_blk_exit_flush`, `__rpg_oname`, `gen_block_expr`, `resolve_clone_hooks` | g_rpg_ovreads: g_rpg_vreads' twin where raw code is compiled, for a value that owns something — what it IS (__ |
| `g_rpg_own` | :67407 | `__rpg_asks` | The thread rules' reading of rows 7 and 8 (__thr_unsync_change). What each function changes itself, before a c |
| `g_rpg_r16` | :67421 | `__lend_pending`, `bck_owning_reads` | Row 16 — the pointer result's reach held only through what a copy holds (AGORA-940) — is kept apart from the 1 |
| `g_rpg_rcap` | :67359 | `__lend_pending` |  |
| `g_rpg_rec` | :67357 | `__lend_pending` |  |
| `g_rpg_scap` | :67375 | `__lend_pending` |  |
| `g_rpg_sname` | :67369 | `__lend_pending` |  |
| `g_rpg_swant` | :4676 | `__gen_stmt_level`, `resolve_clone_hooks` |  |
| `g_rpg_tmp` | :67755 | `__rpg_tmp_next`, `__rprov_lend_expr`, `__rprov_ret_bind` | A returned pointer (or a returned literal's pointer field) whose expression read `reads`: bound to a name of i |
| `g_rpg_tracing` | :67373 | `__lend_pending` | …kept only when NURL_RPG_TRACE is set (1; 0 not, -1 not asked yet): the trace is all that reads them, and ever |
| `g_rpg_u` | :67361 | `__lend_pending` |  |
| `g_rpg_unsync` | :67409 | `__fn_sync_params` |  |
| `g_rpg_v` | :67360 | `__lend_pending` |  |
| `g_rpg_vreads` | :4674 | `__gen_stmt_level`, `__ret_blk_exit_flush`, `__rpg_call_summarised`, `gen_block_expr` +1 | What the value of the statement just compiled reaches, where the graph is recorded: noted when its consumer as |
| `g_rpg_want` | :4675 | `__gen_stmt_level`, `__ret_blk_exit_flush`, `__sym_snapshot`, `emit_or_chain` +4 |  |
| `g_rprov_on` | :4656 | `resolve_clone_hooks` | Raw provenance is followed in this body (__rprov_note): it is raw code, an `unsafe` function or the trusted st |
| `g_rr_now` | :548 | `eng_stmt` |  |
| `g_rv_acc` | :134706 | `__rv_conj`, `__rv_fn`, `__rv_loop`, `__rv_tabs_new` |  |
| `g_rv_al` | :134705 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_ax` | :134704 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_be` | :134691 | `__rv_loop` |  |
| `g_rv_blk` | :134703 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_bs` | :134690 | `__rv_loop` |  |
| `g_rv_fc` | :134697 | `__rv_iv_phi`, `__rv_loop` |  |
| `g_rv_ic` | :134696 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_ivd` | :134692 | `__rv_loop` |  |
| `g_rv_k` | :134689 | `__rv_loop` |  |
| `g_rv_lc` | :134700 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_leaf` | :136874 | `__rv_leaf_note` | The leaves, by the name their callers call (`@__nurl_fn.NAME(`, whose `.ctl` the text is): name → the function |
| `g_rv_nr` | :134693 | `__rv_cmp`, `__rv_conj`, `__rv_fresh`, `__rv_inrange` +2 |  |
| `g_rv_rn` | :134701 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_rsl` | :134695 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_rst` | :134694 | `__rv_tabs_free`, `__rv_tabs_new` |  |
| `g_rv_tyn` | :134702 | `__vctl_assume` |  |
| `g_s3_on` | :2889 | `walk_release` | NURL_S3CMP set: the walk's module-end answers a call's result is compiled by (`@.__nurl_retown` / `__nurl_retd |
| `g_s_catches` | :907 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_cloargs` | :704 | `call_closure`, `eng_check_fn`, `run_cap_invokes` |  |
| `g_s_consumes` | :696 | `eng_check_fn`, `eng_make_summary`, `move_out`, `run_closures` +2 |  |
| `g_s_credits` | :703 | `eng_check_fn`, `stmt_assign` |  |
| `g_s_deep` | :705 | `eng_check_fn`, `param_loan` |  |
| `g_s_detaches` | :700 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_effects` | :689 | `clo_opaque_run`, `eng_apply_call_do`, `eng_check_fn`, `eng_effect` |  |
| `g_s_elems` | :698 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_handkeeps` | :697 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_invokes` | :699 | `call_closure`, `eng_apply_call_do`, `eng_check_fn`, `run_cap_invokes` |  |
| `g_s_regions` | :706 | `eng_check_fn`, `eng_effect`, `region_effect` |  |
| `g_s_rmoves` | :707 | `eng_check_fn`, `eng_rmoves_ret` |  |
| `g_s_selfholds` | :710 | `eng_check_fn`, `eng_transfer`, `part_selfholds` |  |
| `g_s_shares` | :701 | `eng_apply_call_do`, `eng_check_fn` |  |
| `g_s_stale` | :702 | `eng_check_fn`, `eng_read` |  |
| `g_s_unw_sclos` | :690 | `eng_check_fn`, `eng_unw_note` |  |
| `g_s_unw_stores` | :691 | `eng_check_fn`, `eng_unw_note` |  |
| `g_sanitize_address` | :134513 | `walk_release` | Emission policy, set by main's --sanitize-address flag. |
| `g_scalarp_n` | :335 | `resolve_clone_hooks`, `walk_release` |  |
| `g_sealed_views` | :2825 | `__sealed_view_bind` |  |
| `g_seen_par` | :116581 | `__vec_drop_fn` | …and who first queued a key in its walk (__seen_parent): the path back to the question a yes was found on. |
| `g_seen_stamp` | :116578 | `__vec_drop_fn` |  |
| `g_seen_tab` | :116577 | `__vec_drop_fn` | A visited set per question without a table per question: each walk takes a fresh stamp (__seen_begin), and a k |
| `g_sh_pend` | :3471 | `mem_arg_consumption`, `walk_release` | A sealed representation's field handed to a function of the program not compiled yet: whether it changes that  |
| `g_sh_pend_n` | :3472 | `mem_arg_consumption` |  |
| `g_simd_defer` | :5335 | `walk_release` | `simd` functions held back until the module is complete (defer_multiversion): `<k>.ir` / `.n` / `.r` / `.p` →  |
| `g_simd_defer_n` | :5336 | `defer_multiversion`, `flush_simd_deferred`, `walk_release` |  |
| `g_simd_fns` | :5321 | `__crypto_fn_ir` | Every `simd` function emit_multiversion has written, by its IR name (`__nurl_fn.f`), space-separated. The spli |
| `g_sk_seen` | :121342 | `emit_cc_trace_fn` | Does a value of type `ty` reach such a handle, or a closure (whose captures its type does not name)? Memoised; |
| `g_slice_join_own` | :3258 | `__sym_snapshot` | A slice `?` join's ownership bit, for the call it is handed to straight (mem_arg_temps) and for an outer join  |
| `g_slicedrop_n` | :57134 | `emit_pending_slice_drops` | (Each emitted once: asked again — the drop glue walked to a fixpoint asks for more, a struct's slice field amo |
| `g_slot_names` | :3696 | `walk_release` | 1 under --slot-names (AGORA-1100): each binding's slot is named in a comment, `; nurl.slot %rN name line`, whe |
| `g_sm` | :788 | `__pp_init` |  |
| `g_sm_cur` | :871 | (init only) |  |
| `g_sm_dyn` | :841 | `eng_main` |  |
| `g_sm_edges` | :915 | `eng_check_module` |  |
| `g_sm_inlchk` | :844 | `core_note_panic_point`, `eng_main` |  |
| `g_sm_last_f` | :910 | `eng_check_module`, `sm_note` |  |
| `g_sm_last_r` | :914 | `eng_check_module`, `sm_note` |  |
| `g_sm_lend_at` | :866 | `eng_check_fn` |  |
| `g_sm_memforget` | :843 | `eng_main` |  |
| `g_sm_memtake` | :842 | `eng_main` |  |
| `g_sm_rd_head` | :922 | `eng_check_module` |  |
| `g_sm_readers` | :916 | `eng_check_module` |  |
| `g_sm_stamp` | :909 | `eng_check_module` |  |
| `g_sm_tmp` | :790 | `__pp_init` |  |
| `g_sm_version` | :887 | `eng_make_summary` |  |
| `g_sm_w` | :789 | `__pp_init` |  |
| `g_sound` | :71263 | `bck_sound` | The ownership rules (docs/MEMORY.md §2): moves and borrows. Under development they run when NURL_SOUND is set; |
| `g_source_snapshots` | :134528 | `__source_snapshots`, `walk_release` | Every source read (including deferred diagnostic excerpts and import replay) sees one snapshot of each file pe |
| `g_sp_bsvh` | :140990 | `__sp_extern`, `__sp_target` |  |
| `g_sp_bsvk` | :140989 | `__sp_target` |  |
| `g_sp_buf` | :107965 | `__tb_mark` | The spaces that put the first token of a re-lexed template line at its SOURCE column (__tb_pad). Tokens are jo |
| `g_sp_pin` | :141125 | `__sp_whole` |  |
| `g_sp_pq` | :141126 | `__sp_whole` |  |
| `g_sp_pqn` | :141127 | `__sp_whole` |  |
| `g_sp_rchg` | :134213 | `__sp_whole` |  |
| `g_split_fh` | :134231 | `__sp_emit_global` |  |
| `g_split_fill` | :134209 | `__sp_target` |  |
| `g_split_max` | :134203 | `walk_release` |  |
| `g_split_min` | :134204 | `walk_release` |  |
| `g_split_n` | :134202 | `__sp_parts`, `__sp_target`, `__sp_whole` | Partitioned emission — see "Partitioned emission" below. |
| `g_split_name` | :134206 | `__sp_emit_global` |  |
| `g_split_out` | :134205 | `walk_release` |  |
| `g_split_part` | :134208 | `__sp_target` |  |
| `g_split_priv` | :134210 | `__sp_target` |  |
| `g_split_rep` | :134211 | `__sp_target` |  |
| `g_split_repmask` | :134212 | `__sp_target` |  |
| `g_sq` | :364 | `__eng_ice` |  |
| `g_sq_cap` | :366 | `__eng_ice` |  |
| `g_sq_epoch` | :374 | `__eng_ice` |  |
| `g_sq_ht` | :367 | `__eng_ice` |  |
| `g_sq_ht_cap` | :368 | `__eng_ice` |  |
| `g_sq_ht_n` | :369 | `__eng_ice` |  |
| `g_sq_memo` | :373 | `__eng_ice` |  |
| `g_sq_n` | :365 | `__eng_ice` |  |
| `g_sq_tmp` | :370 | `__sq_ok` |  |
| `g_sq_tmp_cap` | :372 | `__sq_ok` |  |
| `g_sq_tmp_n` | :371 | `__eng_ice` |  |
| `g_srcx_on` | :5062 | `resolve_clone_hooks` | Source expressions (srcx): where a view's value came from, as an expression the walk evaluates once every summ |
| `g_st_free` | :616 | `st_copy`, `st_new` |  |
| `g_stmt_bare_lit` | :12027 | `__gen_stmt_level` | g_stmt_bare_lit — set by gen_stmt to 1 when the statement it just parsed was a bare numeric/string LITERAL in  |
| `g_stmt_bare_value` | :12054 | `__gen_stmt_level` | g_stmt_bare_value — the literal flag's general sibling (critic A2, the last silent prefix-arity cascade): set  |
| `g_stmt_col` | :11858 | `__gen_stmt_level`, `__skip_one_value`, `gen_block_ret` | g_stmt_col — column of the current statement's first token, captured alongside g_stmt_line. `die_stmt` anchors |
| `g_stmt_lex` | :11864 | `__gen_stmt_level`, `__lx_is_space` | g_stmt_lex — the lexer that statement came from, so a check deep in codegen that has no lexer of its own (__nc |
| `g_stmt_line` | :11851 | `__gen_stmt_level`, `__skip_one_value`, `gen_block_ret` | g_stmt_line — source line of the statement gen_stmt is currently parsing. Read by gen_ident's "unexpected toke |
| `g_stmt_line_done` | :70574 | `gen_stmt` | The line of the statement gen_stmt finished last: where what it discards is released (__udrop_release_tmp). |
| `g_str_idx` | :2438 | `emit_deferred_cstr`, `emit_str_global`, `gen_str_lit` |  |
| `g_str_syms` | :2439 | `walk_release` |  |
| `g_strict_arity` | :2709 | `walk_release` | strict-arity: the n-ary `&`/`\|` arity trap is an ERROR by default. The trap is the language's one documented f |
| `g_strict_borrowck` | :2697 | `walk_release` | `--strict-borrowck` (off by default) enables three additional checks: (1) aliased mutation through `. obj fiel |
| `g_struct_inst_syms` | :2501 | `walk_release` | <sname>__stparams → space-separated type-var names (e.g. "T" or "K V") <sname>__sbody    → raw body source inc |
| `g_struct_ll` | :5353 | `walk_release` | Every struct's LLVM field types, by IR name (`%` dropped), as its body lists them: what __ty_has_wide asks whe |
| `g_struct_tmp` | :3415 | `__csv_has`, `mem_arg_consumption`, `mem_clo_drop_discarded`, `resolve_clone_hooks` | The struct temporary with owned fields most recently returned by a call, as `<value> <%Type> <owned-field toke |
| `g_summaries_final` | :2775 | `mem_emit_arg_flags` |  |
| `g_super_obligations` | :2607 | `__coherence_register` |  |
| `g_sx` | :5298 | `__sx_enter` |  |
| `g_sx_at` | :5297 | `__sx_enter` |  |
| `g_sx_cnt` | :881 | `__sx_lookup`, `eng_prim`, `eng_prims_once` |  |
| `g_sx_ix` | :878 | `sx_new` |  |
| `g_sx_mode` | :880 | `__sx_lookup`, `eng_prims_once` |  |
| `g_sx_n` | :5296 | `__sx_enter` |  |
| `g_sx_next` | :883 | `eng_prims_once`, `sx_new` |  |
| `g_sx_none` | :886 | `sx_new` |  |
| `g_sx_one` | :885 | `__sx_set` |  |
| `g_sx_pend` | :879 | `eng_prims_once` |  |
| `g_sx_pick` | :882 | `__sx_lookup` |  |
| `g_sx_tmp` | :884 | `__sx_set` |  |
| `g_sx_virt` | :888 | `sx_new` |  |
| `g_sx_virt_at` | :889 | `sx_new` |  |
| `g_sxe_arc` | :3585 | `__ah_raise`, `__match_arc_mark`, `bck_arc_frozen_check`, `bck_borrow_begin` +4 | At the borrow walk: whether the value of the source expression being evaluated is a view of an Arc's payload — |
| `g_sxe_pos` | :73388 | `__src_mark`, `__sx_name_roots`, `bck_sx_arg_held`, `bck_sx_arg_sources` +8 | ── Source expressions in the walk ── The cursor of the evaluation in progress (bck_sx_sources), and whether it |
| `g_sxe_rvn` | :73421 | `__rvsrc_add`, `bck_ret_view_check`, `bck_walk_seq` | …and the sources a callee's walk answered its result views only through their elements (`2`, __rv_ask) in the  |
| `g_sxe_rvtab` | :73422 | `__rvsrc_add`, `walk_release` |  |
| `g_sxr_n` | :70688 | `__bck_sxr_note` | The lent arguments a call's walk reads where it runs (agora #604): the arguments of `( two ( string_data s ) ( |
| `g_sync_params_memo` | :67412 | `__fn_sync_params` |  |
| `g_syncrun_any` | :3596 | `__sync_req_params`, `resolve_send_checks` | Whether any parameter is run on several threads at once (`syncrun##`, resolve_send_checks): until one is, its  |
| `g_tail_reg` | :2444 | `__csv_has`, `emit_ret_value`, `mem_arg_consumption`, `resolve_clone_hooks` | The register the last `tail call` put its result in (gen_call): a return of exactly that value keeps its own ` |
| `g_target_x86` | :5401 | `walk_release` | Is the module for x86-64? The native default is the host's architecture, `--target=` names another, `--cpu-dis |
| `g_tb_buf` | :107992 | `__tb_mark` | ── Template text, built in one buffer ───────────────────────────── A function body kept for later (a generic  |
| `g_tb_cap` | :107993 | `__tb_mark` |  |
| `g_tb_top` | :107994 | `__tb_mark` |  |
| `g_tf_body` | :140275 | `__vctl_assume` |  |
| `g_tf_en` | :140274 | `__vctl_assume` |  |
| `g_tf_map` | :140277 | `__vctl_assume` |  |
| `g_tf_olen` | :140279 | `__vctl_assume` |  |
| `g_tf_out` | :140278 | `__vctl_assume` |  |
| `g_tf_st` | :140273 | `__vctl_assume` | ── Type definitions first ──────────────────────────────────────────  A named struct is printed where the gene |
| `g_tf_state` | :140276 | `__vctl_assume` |  |
| `g_thv_final` | :2822 | `walk_release` |  |
| `g_thv_memo` | :2821 | `__ty_own_view_p` |  |
| `g_thv_own` | :2820 | `__ty_own_view_p` |  |
| `g_thv_precise` | :2818 | `__held_fallback`, `__is_clo_capture`, `__mb_slice_tmp_flag`, `__note_vcopy` +6 |  |
| `g_thv_unknown` | :2823 | `__thv_named`, `__ty_own_view_p` |  |
| `g_trait_pending` | :2590 | `walk_release` | <Trait>__tparam           → trait's generic type-var name (e.g. "T") <Trait>__defaults         → space-separat |
| `g_trait_syms` | :2576 | `walk_release` | first registration. A `$`-imported impl is scanned once per importer, so the SAME (method, type) is registered |
| `g_trust_memo` | :66414 | `__trust_root` | ── Raw memory and `unsafe` (docs/MEMORY.md §3) ──────────────────────  The stdlib is the vouched-for base: its |
| `g_trust_roots` | :66415 | `__trust_root` |  |
| `g_ts_all` | :118612 | `__may_hold_clo` | 1 while __may_hold_clo asks: every library handle's payload is followed, an Rc's and a Weak's too, as what a v |
| `g_ts_seen` | :118608 | `__res_children` | The thread-shared nodes a value of type `ty` holds (`\|` list; `*` for a closure). (A question's walk: each typ |
| `g_tyalign_unknown` | :5372 | `__ty_align`, `__ty_align_walk`, `gen_mem_align_at_most` | __ty_align's answers by LLVM type (`tyal##<type>` in g_impl_name_syms), kept only for a type whose every name  |
| `g_tyhw_gen` | :5367 | `__note_struct_field` | __ty_has_wide's answers by type (`tyhw##<type>` in g_impl_name_syms: no table of their own to allocate). A yes |
| `g_type_count` | :2668 | `store_closure_type`, `walk_release` |  |
| `g_type_emit_base` | :2671 | `walk_release` |  |
| `g_type_layouts` | :3320 | `walk_release` | Type layout metadata precedes cleanup decisions; IR definitions retain their source ordering. This table owns  |
| `g_udargs_set` | :3559 | `mem_arg_consumption` | 1 while `__last_call_udargs__` holds the arguments of the call made last (gen_call), so the next call clears i |
| `g_udfn_memo` | :3552 | `__udrop_fns`, `walk_release` | __udrop_fns's answers, per lowered type (the bar list, `-` for none). |
| `g_udrop_noinit` | :3181 | `__blit_ok`, `__mb_slice_tmp_flag`, `__sb`, `emit_or_chain` | Set by a `:` binding just before registering its value: the binding rule stores the drop flag itself, so regis |
| `g_udrop_tmpown` | :3270 | `__mb_slice_tmp_flag`, `__sb`, `emit_or_chain` | Set by a call's temporary given an owner of its own (h233, h330) just before registering it: its journal regis |
| `g_unsafe_fns` | :4520 | `gen_dyn_construct`, `scan_fn_sigs` | The functions declared `unsafe` (name → 1; 0 until the first one). |
| `g_unsafe_list` | :4594 | `mem_velem_tag` |  |
| `g_unsafe_report` | :4593 | `walk_release` |  |
| `g_unsafe_seen` | :4596 | `mem_velem_tag`, `walk_release` | The report's lines so far, as keys: one asked twice is listed once. |
| `g_unw_cn` | :5285 | `mem_arg_consumption` | The callee gen_call_body resolved (`` for a closure value), and which call it was: the lexer and where the cal |
| `g_unw_memo` | :692 | `eng_check_fn` |  |
| `g_unw_rt` | :693 | `__eng_unw` |  |
| `g_unw_want` | :5288 | `mem_arg_consumption` | …asked only of the call that starts at g_unw_want (one that may unwind; -1 none): gen_call sets it around its  |
| `g_unw_who` | :5294 | `mem_arg_consumption` |  |
| `g_unw_wlex` | :5295 | `mem_arg_consumption` |  |
| `g_use_argxfer` | :3042 | `mem_emit_string_arg_transfers`, `mem_sink_str_arg` |  |
| `g_use_clear_if` | :3036 | `mem_udrop_flag_clear_if` | Whether this module calls the drop-flag helpers (emitted at module end). |
| `g_use_clo_cloneif` | :3388 | `__clo_tmp_settle`, `__ret_blk_exit_flush`, `mem_retclo_take_call` | Is __nurl_clo_cloneif used (emitted at module end)? |
| `g_use_drop_range` | :3053 | `emit_pending_slice_drops`, `gen_mem_drop_range`, `gen_mem_move_drop` | A module that drops a range of elements (`mem_drop_range`), or a Vec whose elements may run a destructor of th |
| `g_use_hown` | :3043 | `emit_dyn_method_thunk`, `mem_capture_hown`, `mem_publish_hown` |  |
| `g_use_jdrop_rawstr` | :3059 | `mem_ret_guard_rawstr` | A fresh raw string result was journaled by its slot (mem_ret_guard_raw): `@__jdrop_rawstr`, its thunk, is writ |
| `g_use_jslice` | :3056 | `mem_journal_push_slice_buf` | A slice that owns its elements was journaled with them (nurl_journal_push_slice, agora #509): declared at modu |
| `g_use_ownstr` | :204 | `__ret_blk_exit_flush`, `mem_clo_ret_own_str` |  |
| `g_use_ownstr_if` | :205 | `__ret_blk_exit_flush` |  |
| `g_use_sinkstr` | :201 | `mem_sink_str_arg` |  |
| `g_use_slot_take` | :3046 | `mem_vget_consume`, `mem_vget_field_consume` | A vec_get payload taken out by its own bytes (nurl_vec_slot_take_if): its declaration, emitted at module end o |
| `g_use_sltmask8` | :206 | `mem_propagate_call_ret_markers` |  |
| `g_use_taken_check` | :3038 | `__clo_taken_check` | …and the taken-capture check (__clo_taken_check, agora #463). |
| `g_use_vec_drop_dtor` | :3060 | `__vec_drop_fn` |  |
| `g_user_drop_seen` | :1044 | `__coherence_register`, `emit_dyn_drop_fn` | 1 once the program declares a `% Drop` impl of its own (scan_impl_decl): until then no type has one, and the q |
| `g_ut_gen` | :4728 | `bck_unsafe_ctx` |  |
| `g_vabi_tab` | :5327 | `__sp_parts`, `__vabi_note` | The ordinary functions whose signature carries a wide value by value (__fn_vecsig, __vabi_sig), by IR name: a  |
| `g_vb_arm_pub` | :4978 | `__sym_snapshot`, `emit_or_chain` | The next `?` / `??` is a bare arm of a join in a value block (agora #836): it publishes what its arms lent for |
| `g_vb_marks` | :3610 | `__vb_close`, `resolve_clone_hooks` |  |
| `g_vb_on` | :3608 | `gen_block_expr` | A value block's names end at its `}` (agora #575; the helpers and the account are above gen_block_expr). |
| `g_vb_sd` | :3609 | `gen_block_expr` |  |
| `g_vcall` | :5354 | `walk_release` |  |
| `g_vcall_n` | :5355 | `__vcall_thunk`, `walk_release` |  |
| `g_vcall_site` | :5356 | `__vabi_wcall_line`, `__vcall_thunk` |  |
| `g_vctl_as` | :137543 | `__vctl_assume` | The line `F.ctl`'s body (AGORA-1165) writes ahead of each branch into a loop, stating its blocks there (__vctl |
| `g_vctl_seen` | :4548 | `mem_arg_consumption`, `mem_note_velem`, `resolve_clone_hooks` | Set by a call to nurl_vctl_data; the let that binds its result marks the pointer `__velem` (its element access |
| `g_vis_file_gen` | :4727 | `vis_set_current_src_file` |  |
| `g_vis_inst_targs` | :3761 | `__inst_on_demand` | The type arguments of the generic struct being instantiated (its field types are parsed in a pseudo-file); see |
| `g_vis_readback` | :3766 | `__libh_targ` | Nonzero while the compiler reads back a type it recorded itself (a library handle's type argument, __libh_targ |
| `g_vis_syms` | :4506 | `walk_release` |  |
| `g_vk_assume_on` | :1032 | `bck_diag_vbuf_self`, `nurlc_print_help` | While the parked walks run (resolve_deferred_borrowck), a `dyn` impl whose walk has not answered yet is taken  |
| `g_vk_assumed` | :1033 | `__vk_of_d`, `bck_diag_vbuf_self` |  |
| `g_vk_assumptions` | :1034 | `bck_diag_vbuf_self` |  |
| `g_void_reason` | :2505 | `__sym_snapshot`, `__void_reason_clear`, `emit_or_chain`, `int_width` |  |
| `g_vp_active` | :4921 | `mem_arg_consumption` | …and the call whose arguments are being compiled now (0: none): a call nested in another's arguments keeps its |
| `g_vp_seq` | :4918 | `mem_arg_consumption` |  |
| `g_vp_tag` | :4917 | `mem_arg_consumption` | The call whose own `vpass` rows are being stashed (0: none). Their line field is `LINE.SEQ` then: atoll reads  |
| `g_walk_err_at` | :2924 | `walk_err_note` | capture hooks no-op so closure statements do not inline into the enclosing function's list (so closure scopes  |
| `g_walk_owns` | :354 | `resolve_unw_refills`, `walk_release` |  |
| `g_walk_raw_only` | :2883 | `walk_release` | 1 (`--walk-raw-only`): g_bck_rec_off is set per function, rows recorded only in a body that may use raw memory |
| `g_wide_struct` | :5359 | `__note_struct_field`, `__udrop_regty` | Set once a struct field is itself a wide vector: from then on every function is looked at for indirect calls p |
| `g_win_done` | :3399 | `__csv_has`, `bck_flush_moves`, `mem_arg_consumption`, `resolve_clone_hooks` | Calls completed since the walk last recorded a statement's effects. |
| `g_ws_syms` | :891 | `eng_main` |  |
| `g_wv` | :360 | `__eng_ice` | ── Ownership engine (docs/dev/CORE_IR.md §7, AGORA-863) ───────────── The rule table of tools/ncore/RULES.md o |
| `g_wv_cap` | :362 | `__eng_ice` |  |
| `g_wv_freed` | :363 | `__eng_ice` |  |
| `g_wv_n` | :361 | `__eng_ice` |  |
| `g_xl_cap` | :5307 | `bck_xl_resolve` |  |
| `g_xl_depth` | :5303 | `bck_xl_declare`, `bck_xl_resolve` | The frame depth and renames of the lexical scopes the borrow walk's rows are translated in (bck_xl_declare_id) |
| `g_xl_nser` | :5308 | `bck_xl_declare`, `bck_xl_resolve` |  |
| `g_xl_op` | :5306 | `bck_xl_resolve` |  |
| `g_xl_ren` | :5304 | `bck_xl_resolve` |  |
| `g_xl_ss` | :5305 | `bck_xl_resolve` |  |
| `g_zdu_cut` | :1046 | `__zero_drops_user`, `__zero_drops_user_walk` | (__zero_drops_user: the walk now asked was cut short by its depth guard.) |

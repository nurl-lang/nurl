# The ownership engine as the authority: why it is blocked, and the options

Status of AGORA-869 (the core-IR plan's stage S2, [PROPOSAL_CORE_IR.md](PROPOSAL_CORE_IR.md) §9), measured on 2026-11-16 against main 3358873a.

## What is closed, and what one change would close

Closed in the default compile, with graduated probes: AGORA-689, AGORA-696, AGORA-762, AGORA-841, AGORA-848 and AGORA-868, plus the walk's `@bn` hand-over (github#1908).

Every other known open hole has the same remedy. For each shape that faults under ASan/LSan with the default compile, the ownership engine (`nurlc --engine-decides`) refuses it: AGORA-242, 280, 382, 384, 395, 428, 479, 481, 489, 495, 557, 563, 569, 580, 606, 766, 774, 789, 793, 811, 812, 813, 832, 838, 840, 842, 844, 851, 870 and 874. (The two-closure Rc shapes once listed here are closed in the walk too: AGORA-945, proposal D3.) **One change closes all of them: the engine's findings refuse the program in an ordinary compile.** That is the unified fix this plan wants. It is blocked, as explained below. The holes stay open until it lands, each still listed in `tools/fuzz/holes/open/t<N>.md`, with probes in `tools/ncore/openprobes/`.

The engine does not refuse three shapes yet, so those need a rule of their own whichever option is taken:

- AGORA-872: a closure local or parameter, picked into a captured String owner. The engine refuses the option and parameter spellings.
- AGORA-873: `= o ( id o )` drops what `o` borrowed. Codegen keeps the borrowed value by key, but the summary says "own value".
- AGORA-875: a part of `o` behind a `Box` field, handed back by a pick of `o` and that part.

## Why it is blocked

Hard rules 2 and 3: compile time and memory may not regress. Measured on the self-compile, the compiler compiling `compiler/nurlc.nu`, all builds -O2 with one-module links:

| mode | instructions | peak RSS | sound | diagnostics |
|---|---|---|---|---|
| main (walk decides) | 25.41 G | 277 MB | holes above | the walk's |
| A. walk and engine (`--engine-decides` as default) | 29.02 G (+14 %) | 296 MB (+7 %) | yes | the walk's, the engine's where the walk misses |
| B. engine decides; the walk runs only in `unsafe` and trusted-library bodies | 23.31 G (−8 %) | 257 MB (−7 %) | **no** (below) | the engine's |

Where the cost of A goes: building the IR is +0.36 G and the engine's walks +3.28 G, spread over many functions with no single hot spot. On ordinary programs A costs +1.7 % (examples/async_http_server) to +4.7 % (compiler/tests/dst_flagship). The walk itself is 7.1 G of the self-compile: 5.6 G of it is recording rows during codegen and 1.5 G is the analysis. Deferring the analysis in the same process therefore saves only the 1.5 G.

B is unsound as it stands. A function whose body crosses the raw boundary (raw memory, a raw callee, FFI: IR flags 2|4) is not walked by the engine. Its summary comes from the walk's tables (`eng_derive`). The walk builds that summary from the body *and from the walk summaries of the functions it calls*. In mode B the safe callees are not walked, so a raw function's summary loses their effects. In-tree example: `diag_stale_borrow_forward`, where an `unsafe` function calls a safe `grow` defined below, is accepted in B. Walking only the safe functions that raw ones reach is no way out: 2,621 of `compiler/nurlc.nu`'s 2,637 safe functions are reachable from its `unsafe` ones, so B's saving would be gone. Across the tree, B loses no refusal beyond the shapes still being moved into the engine, but the gap above is real.

## Options

1. **A as is.** Closes every hole above today. Costs +14 % instructions and +7 % RSS on the self-compile, +2–5 % on large programs. Refused by rules 2 and 3.
2. **A plus speed-ups elsewhere.** It needs 3.6 G. Tried: a length-aware symbol table, where the key length is folded for literals and buckets are compared by stored length, made it slower (+1.5 %). The walk's recording (`bck_put`, `bck_record`) is the largest single cost at about 1.5 G of reachable work. Not enough alone.
3. **B plus raw summaries the engine infers itself (recommended).** The engine walks a raw function's IR: a raw pointer derived from a parameter is a view of it, a store through it changes it, and a returned pointer lends it. Calls are judged by the callees' engine summaries. That needs no annotations (rule 4), removes the walk's tables from the engine's input, and gives B's numbers. Remaining work:
   - the raw-op rules in the engine and in `tools/ncore`, plus formal rows;
   - moving the walk's last refusals into the engine: raw pointers going stale, `nurl_free` of an auto-dropped binding, the unikernel handler race (`unikernel/k8s/server.nu`);
   - the shapes above;
   - the engine's diagnostics as the compiler's: end line and cause in "borrows from … which ended", with goldens updated and checked to error at the same place;
   - deleting the walk's refusal code.
4. **B plus summaries declared in source for `unsafe` functions** (the proposal's D2). It is simpler to implement, but every `unsafe` author has to write summaries: ceremony that rule 4 forbids, and an owner's decision. Not taken.

## What was tried and left out

- The #412 lift, which compared an option or result owner by its payload's key so that `= o ( pick o other k )` compiles. Made sound by itself, it opened new routes into AGORA-872, AGORA-873 and AGORA-874, which main blocked only by refusing #412's form. It returns after those three are fixed.
- An in-process rerun with the full walk on the error path, to keep the walk's diagnostics. `nurlc.wasm` (WASI) cannot re-execute itself, and an in-process rerun would cost the 5.6 G of recording anyway.

## Status on 2026-12-01 (AGORA-877 / AGORA-869, branch claude/kind-hamilton-7fefhn)

Every hole listed open above was closed in the walk between 2026-11-16 and 2026-12-01 (`tools/fuzz/holes/open/` holds no `t*.md`). What was left of the plan is the flip itself: the engine as the authority. It is a speed, memory and one-analysis change, and a soundness one too: the engine must refuse everything the walk refuses that is unsafe. Its gate is the engine's parity with the walk, its soundness first (shapes it accepts that fault under ASan or race, AGORA-1122).

**How parity is measured.** `nurlc --engine-only` is mode B's verdict with today's walk: the engine decides, the walk's ownership refusals are passed (as under `--emit-core`), and the program is still compiled, so a probe the engine accepts can be run under ASan. Over all 4,536 hole probes, with the walk silent (`--emit-core --engine-decides`):

| | main de98c1b7 | branch |
|---|---|---|
| probes the walk refuses and the engine accepts | 71 | 19 |
| …of those, faulting under ASan with `--engine-only` | 22 of the 38 tools/ncore also accepted | 3 |
| runs-clean probes the engine refuses | 11 | 10 |
| tools/ncore FALSE-ACCEPT / false-reject over all probes | 44 / 37 | 24 / 36 |
| tracked files the walk accepts and the engine refuses | 18 | 12 |

The 16 probes the engine accepts and that run clean under ASan are the walk's conservative refusals (guards): mode B would accept them, which is a precision gain only once each is proven safe and its `// map:` line moved to runs-clean.

**Root causes fixed on the branch**, each in the engine and in tools/ncore, each with a row in formal/rules/t877-engine-parity.md: the AGORA-1073 loop rule; AGORA-929/939's `inout` field rules and a closure call as an unwind point; a sink taking a field a destructor reads; releasing a handle, a result or an enum runs its payloads' destructors; D4c's bound join lent; an `inout` parameter consumed whole empties the caller's slot (it was modelled as a copy, against codegen's `__nurl_zero_if`); a by-pointer capture emptied by a callee; a local's field taken through a viewer; codegen's inferred sinks (`g_fn_sink`) consumed in the summary; a closure handing back a borrowed value with no copy; an unknown closure's result viewing its arguments; `dyn` owning its box; a join binding lending a local's field handed outward; a view inside an option parameter; an `inout` owned slice given a borrowed one; and one core IR fidelity fix (a temporary released at a number field read is dropped there, h232).

**Left before the flip:** the 3 faulting shapes (field_given_through_a_struct_cursor_released_at_its_repoint, option_of_a_vec_of_drop_values_lent_by_a_generic_out_of_a_temporary, payload_of_an_own_drop_enum_parameter_handed_back_and_the_parameter_sunk_on_another_path); the 10 false refusals of probes (one, the one-path AGORA-1003 hand-over, is tools/ncore's known disagreement: a join that ends a loan on one path ends it for a holder that does not hold it there) and 12 of tracked files (packages/template's payload of a call lend handed to a keeping callee beside its `inout` source is the largest); then raw summaries (option 3 above) and the diagnostics.

### What the walk costs, and what codegen still reads of it (measured 2026-12-02)

`nurlc --no-borrowck` (the walk off: no rows recorded, no analysis) compiles main's `compiler/nurlc.nu` in 3.85 s and 145 MB against 6.10 s and 191 MB with the walk (−37 % time, −24 % peak RSS); with the engine deciding as well, `--no-borrowck --engine-decides`, 4.36 s and 173 MB (−29 %, −10 %). That is mode B's prize, larger than the −8 % measured on 2026-11-16 with the walk's recording kept. The path had rotted: `g_bck` was made only with the walk on, and 283 of the hole probes crashed with `--no-borrowck`; it is made always now, and none crashes.

Codegen is not yet independent of the walk. Over the 2,037 tracked files that compile, the LLVM IR with and without the walk is byte-identical for 1,271 (the self-compile among them) and identical once unused globals are dropped (`opt -passes=globaldce,constmerge`) for 399 more; it differs in code that runs for 365: the module-end answers codegen reads off the walk's summaries - `@.__nurl_consume`, `__nurl_retown`, `__nurl_retdyn`, `__nurl_sink`, `__nurl_argtransfer`, `__nurl_store`, `__nurl_dtor`, `__nurl_lendone` / `__nurl_lendpart` - and the code that follows them (a result released or not, an argument handed over or copied). With the walk off they take their defaults, which is unsound. So the flip is stage S3 of [PROPOSAL_CORE_IR.md](PROPOSAL_CORE_IR.md) as much as S2c: those constants are written at the module's end, after the engine has run (`core_flush`), and each has to be read off the engine's summary (`SM_RES` / `SM_MIXED` for retown and retdyn, `SM_CONSUMES` for consume and sink, `SM_STORES` for store, …) instead of the walk's tables. The differential check is the one above: every file's LLVM identical with the walk on and with the engine answering.

`nurlc --walk-rows-off` keeps the walk's facts that codegen computes as it goes and records no rows (`g_bck_rec_off`, which nothing set): 4.32 s and 158 MB on the same input (−27 %, −17 %), and the self-compile's LLVM byte-identical. Over the tree, 1,714 of the 2,037 compiling files are identical after `globaldce`, and 323 differ: the answers codegen reads at the module's end come partly from the rows' analysis (the parked and deferred walks), so recording off is no shortcut past S3 either. Both flags are measurement tools, not modes to ship.

**The S3 differential.** `NURL_S3CMP=1 nurlc --engine-decides prog.nu` compares, for each call's result codegen compiled by the walk's answer (`@.__nurl_retown` / `__nurl_retdyn`), what the engine's summary of the callee says (`s3_compare`, at the end of `eng_main`), and prints `s3 retown <callee> walk=<lent><per-call> eng=<res><mixed>` where they differ. Over the 2,035 compiling tracked files: 271,998 answers, 27,905 differ, 15,926 with no engine summary (a callee the engine neither walks nor declares). By class:

| walk | engine | count | reading |
|---|---|---|---|
| owned, answered per call | owned | 20,577 | the walk answers per call for every option or result that may own (`__is_hown_ty`); a callee that always hands back its own value answers 1 each time - the engine's static answer is the same code with the flag folded |
| lent | owned | 3,076 → 35 | functions that hand back a global's or a shared table's value (`__nt`, `__sha256_k_shared`, …): `eng_derive` now says lent where the walk does and no parameter is lent (a static lend); 35 left to settle |
| lent, per call | lent | 2,364 | `vec_get` and its kind: the engine has no per-call answer for an option of a lend - needs `SM_MIXED`'s meaning extended |
| owned | lent | 1,144 | `string_data`, `string_from_vec`: a view type the walk does not count as lent - the engine is stricter |
| owned, per call | lent | 448 | |
| lent | none | 210 | |

The per-argument answers `@.__nurl_sink` (the callee takes or keeps the argument) and `@.__nurl_consume` are compared the same way (`s3 args`): the engine's answer is the argument in `SM_CONSUMES`, or kept itself - its handle in the result, or its value stored into another argument (`s3_keeps_value`; a view kept, or what a share holds, is no handover). Over the same files: 791,769 answers, 679 differ (0.09 %) - mostly `mem_put_back`'s write-back (`vec_put_back`, `__h2_set_stream`), which the engine says as `SM_PUTBACK` - and 2,087 have no engine summary. `@.__nurl_store` (the callee stores the argument somewhere) is compared as the argument's value or handle stored into another argument, or moved into a container it is consumed and held in: with it, 917,768 per-argument answers, 1,805 differ - 1,071 where the walk says stored and the engine does not, chiefly `box_new` and a few TLS / P-384 helpers: the walk's `stores` counts a value kept in the result for some library constructors and not for others (`shared_new`), so that answer wants the prim table made consistent before the engine writes it. The others (`argtransfer`, `dtor`, `lendone`, `lendpart`, `retslc`) want the same differential.

The default compile's +0.11 % against main (same input) is no added work: `nurl_sym_get` is called 22,024 times by both binaries with identical self cost, and the whole difference is libc `strcmp` on the symbol tables' keys, whose cost moves with the heap's alignment.

**The engine writing the answers (`--engine-answers`).** The engine runs before the module-end answers are written (`core_flush` ahead of `emit_sink_flags`) and writes `@.__nurl_sink` and `@.__nurl_consume` from its summaries - the argument taken over, or its handle or value kept, not written back (`SM_PUTBACK`) and not copied into a returned closure's env - falling back to the walk's where it has no summary. With `eng_derive` reading `ohandkeeps` (AGORA-1096, which it had not), the two answers disagree in 224 of about 790,000 places over the tree (most of them `__jp_fail`, which the walk takes over and the engine does not say), and the compiler's test suite compiled this way has no test failing at run time: what fails is the engine's own refusals (5 programs) and its diagnostics against the walk's goldens. The other answers (`retown` / `retdyn`, `store`, `argtransfer`, `dtor`, `lendone`, `lendpart`, `retslc`) follow the same way, each gated by the suite run and the LLVM differential.

**Mode B's walk: rows only in raw bodies (`--walk-raw-only`), 2026-12-02.** Turning the walk's rows off everywhere (`--walk-rows-off`) is not mode B: every standard-library function is a raw one (fn flag bit 0), and the engine derives their summaries from the walk's tables. With rows kept in bodies that may use raw memory and off in every other, the module-end answers codegen reads differ from the default build in 13 places across the tree (2,044 files), against about 1,400 with rows off everywhere. The 13 are: `view` (5 files: nurl-cert, `sink_slice_parameter_is_released_by_its_callee`), `lendone` / `lendpart` (`wide_struct_recursive_from_simd`) and `store` (wasmbuilder). Five files also gain one or two constants. `retown` matches on every file. With the engine also writing `retown` (a slice result that lends, or holds a view of, an argument the callee keeps: all 347 answers that flipped with rows off), 8 differ, all owned→lent (`vec_at_loc` of a slice element, `csv_table_view`). The self-compile in this mode emits byte-identical LLVM, takes 7% less time (7.30 s → 6.77 s over three runs) and 1.5% more peak memory (191.0 → 193.8 MB): the engine's tables, not yet offset by tables the walk no longer needs. Left before mode B can be the default: those 13 answers and the 8, the memory, the engine's false refusals, and diagnostics parity.

**What mode B still reads from the walk in safe bodies (2026-12-02).** With `--engine-answers --walk-raw-only`, the engine now also writes `@.__nurl_view` (a result that lends or holds the argument) and `retown` for slice results. Raw callees keep the walk's answers: their summaries are derived from mode B's walk (D2). A handle stored or carried along with a view is a share, not a handover. The module-end answers then differ from the default build in 52 places across the tree: `view` 21 (engine conservative), `sink` / `consume` 19, `store` 4, `lendone` / `lendpart` 4. Compiling the test suite this way gives 1767 passes and 242 failures. 234 of the failures are the walk's diagnostic goldens (the engine words its findings its own way; the walk's lint `redundant-free` runs on its rows and is gone). Five are the engine's false refusals, one is a timeout (`container_destructor_reenters`), and one fails at run time: `owners_rotated_by_assignment_in_a_loop`. The whole-LLVM differential (rows only in raw bodies, against the default) shows why. 17 accepted files differ in their bodies, not only in module-end constants: whether `= t a` or `: String s s` *moves* the binding it reads (agora #634, #792) is decided as codegen goes, from the walk's rows. With rows off there, codegen copies where it moved and leaves the source's release in place. Mode B therefore needs a second kind of engine answer: per statement, whether a read moves its binding. The engine computes this (the binding's state after the statement), but it does not yet hand it to codegen at the point codegen asks. Until it does, `--walk-raw-only` is a measurement flag, not a build mode.

**Mode B after the move fix and the memory fix (2026-12-02, later).** Two of the gaps above are closed:
- Owner rotation (`= t a  = a b  = b t`) and `: String s s` were not walk answers. Codegen's own move (`amv_open`, which reads the binding's drop slot) had been skipped under `g_bck_rec_off`, a flag that once meant "compiled a second time" and now means only "no rows". With that fixed, every accepted file in the tree but one compiles in mode B to byte-identical LLVM. The exception is `wide_struct_recursive_from_simd`, where `lendone`/`lendpart` pick a move of the temporary instead of a copy of its part; it is clean under ASan.
- The engine no longer keeps the statements of raw functions, which it never reads.

Self-compile, three runs each:

| mode | time | peak memory | LLVM |
|---|---|---|---|
| default | 6.9–7.3 s | 191.1 MB | — |
| `--engine-answers --walk-raw-only` | 6.2–6.8 s | 188.8 MB | identical |

The test suite compiled in mode B fails only on the walk's diagnostic goldens, the engine's 5 false refusals, and the `redundant-free` lint, which runs on the walk's rows; nothing fails at run time. An unbounded path below a shared payload (`eff_path_t`, no `PATH_MAX`) made the engine take 96 s on `container_destructor_reenters`. It is capped now (0.07 s). What stands between mode B and the default:
- the engine's diagnostics against the goldens (the wording of its findings);
- its 5 false refusals;
- the lint;
- the module-end answers that still differ (52, every one conservative or clean under ASan).

**Correction (2026-12-02, later still).** The change that kept no statements of raw functions (3968a926) was unsound and is reverted. The engine does check the library functions that do not cross the raw boundary themselves (fn flags 1 without 2 or 4). With their bodies dropped it summarised them from no statements: `json_obj_set` kept nothing, so a caller of `call_params` released a `Json` it had handed over (heap-use-after-free in `mcp_server_contract`, compiled in mode B). The engine's verdicts over the tree were unchanged; only the summaries behind them, and so the answers, were not. That is why the verdict differential did not catch it, and why ASan over the mode-B LLVM differential now gates every change here. Mode B's peak memory is +1.6% again (194.0 MB against 191.0 MB), still over the gate. Another known gap: under `--engine-answers` the engine runs before the walk's deferred walks (`resolve_deferred_borrowck`). A raw function parked there has no `vkeeps` answer yet, so its derived summary keeps everything its arguments hold; that is the http-client false refusal (`cookie_jar_set`). Running the deferred walks earlier was tried and gave a use-after-free: they need the module-end passes between.

**Mode B's memory, where it goes (2026-12-02).** Self-compile peak in mode B: 194.0 MB against the default build's 191.0 MB. The walk's rows in safe bodies cost 28.5 MB and are gone in mode B; the engine adds about 31 MB. Heap profile (massif) at the peak, engine side:
- the kept IR (`eng_keep_fn`): 1.30 M code words, 0.58 M variable words and 0.48 M place words, 8 bytes each, about 19 MB resident. The buffers' doubling slack is never touched, so growing them more tightly lowers no peak; that was measured and reverted.
- the engine's loop memo keys and loop heads, interned into the `sq` table that summaries share: 6.3 MB.
- integer maps and `wv_fill` tables: about 5 MB.

Not engine, and not removable in mode B: the `origin` graph (about 8 MB, codegen's root-buffer facts in the summary fixpoint, `origin_resolve`) and the raw provenance graph (`__rpg_*`, about 2 MB). Ways to a net reduction, in order of expected yield:
1. Pack the kept IR into 32-bit words. Every value is a small index or an interned id, and reading goes through three accessors (`ec`/`ev`/`ep`) plus four direct reads. It saves about 9.5 MB. It needs a word store narrower than `wv` without adding `unsafe`: `wv`'s own store generalised by an element width, not a second raw buffer.
2. Key the loop memo per function and release it when the function's check ends: it is read only inside one function's fixpoint.
3. Check a function's body when its callees are settled, outside a cycle, and release its statements then, instead of keeping every body to the end.

**Mode B against the baseline (2026-12-02, after 7edbe017).** The IR's strings are interned to small ids, and the engine keeps its IR two 32-bit words to a slot. The compiler compiling `main`'s own source (de98c1b7), three interleaved runs each:

| build | time | peak memory |
|---|---|---|
| `main` (baseline) | 7.19–8.10 s (mean 7.62) | 191.06 MB |
| this branch, default | 6.80–7.62 s (mean 7.24) | 191.28 MB |
| this branch, `--engine-answers --walk-raw-only` | 6.70–7.26 s (mean 6.92) | 190.64 MB |

Mode B is faster than the baseline (about 9%) and below it in memory (−0.2%). It emits byte-identical LLVM on the self-compile. Across the tree, every accepted file whose mode-B LLVM differs from the default build runs clean under ASan. The branch's default build is +0.1% in memory against `main` (the heap-alignment effect measured before); the default becomes mode B when the engine is the authority. Left: the engine's diagnostics against the walk's goldens, its false refusals (http-client before the deferred walks, `elem_lend_grow_keeps_other_views`, tokenizer `unigram`), the `redundant-free` lint, and making mode B the default.

**What mode B still differs on (2026-12-02, after 9ad8842e).** The engine runs after the walk's deferred walks, with its answers resolved into the module-end constants. On the tree, mode B's LLVM differs from the default build's (flag constants compared as a set) in 10 files:
- `tokenizer/unigram` and `elem_lend_grow_keeps_other_views`: the engine's two remaining false refusals. The second needs constant indices in the IR: `( vec_at vs 1 )` and `( vec_at vs 0 )` as distinct element paths, where the engine has one `*`, and the effect rules to keep `[0]`'s growth from ending views of `[1]`. That is a model change and needs its proof work with it.
- nurl-cert (3 files): `sink`/`consume` answers more conservative than the walk's, a closure that captures `in` parameters; ASan-clean.
- `wide_struct_recursive_from_simd`: `lendone`/`lendpart` pick a move where the default copies; ASan-clean.
- `borrow_closure_stored_capture_freed`, `borrow_owned_string_retained`, `borrow_ret_alias`, `borrow_ret_alias_forward`: tests the walk refuses and the engine accepts. In `borrow_ret_alias`, `( vec_free [i] c2 )` with `c2` maybe the argument's handle: codegen hands a `sink` a copy where one can be made, so the free releases a copy and the program runs clean under ASan. No memory hole, but a pointless free accepted silently, which the walk calls out. The engine should refuse a borrowed value handed to a function whose only effect is to release it. This belongs with diagnostics parity.

**Proof and gates on this branch (2026-12-02).** `formal/check.sh` passes in full, with its gate tests run separately (`gate_tests/run.sh`, also passing):
- every module builds and the kernel replays all six libraries;
- 29,420 constants rest on `propext`, `Classical.choice` and `Quot.sound` only;
- the 701 names that 466 documents cite, the change rows of `formal/rules/t877-engine-parity.md` among them, are the proof's own;
- the gate refuses everything its tests feed it.

Default build against `main` (the compiler compiling `main`'s own source): peak heap is lower, 85.7 MB against 86.6 MB (massif). Peak RSS is +0.1%: the larger binary (+53 KB of code, the engine's), not the heap.

**`tokenizer/unigram` (2026-12-02).** The engine refuses `( __uni_set . u lookup ( string_data pc ) k )`, which stores a view of an element of `u.pieces` into `u.lookup` while the call may unwind. This is the unwind rule for an `inout` parameter that views a part of itself (eng_apply_call_do, EG_UNWIND, agora #280's family): a `recover` caller would get `u` back viewing itself, and nothing it is handed back says so. The function's normal exit records the same self-view in its summary (SM_STORES), and the caller is checked against it. The refusal can be lifted only where the `recover` path applies that same summary fact to the caller. That has to be shown in the model (A2's unwind exits) before the rule changes; a false refusal is kept until then, not traded for an unproven accept.

**The default build's +0.1% peak RSS, pinned down (2026-12-02).** Five interleaved runs compiling `main`'s source: branch 191,168 KB mean (191,052–191,256) against `main` 190,945 KB (190,860–191,008), +223 KB. The same gap is there on an empty program (`@ main → i { ^ 0 }`: +170 to +350 KB), so it is a fixed per-process cost, not one that grows with the program. Heap is not the cause: massif puts the branch's heap below `main`'s at startup (3.41 MB against 3.57 MB) and at the peak (85.7 MB against 86.6 MB). What is left is the binary: 53 KB more code (the engine's, `size`) and the pages of it the loader maps and touches. Removing it means removing code: the walk's safe-code paths once mode B is the default, or the engine's development-only paths (the S3 differential, `NURL_ENGSUM`). Until then the default build is 0.1% over `main` in peak RSS and 0.8 MB under it in heap.

**AGORA-1118, the suite in mode B (2026-12-02).** 1777 pass, 232 fail:
- 187 are wording only: the engine refuses the golden's lines, worded its own way.
- 38 refuse at other lines.
- 1 is the known false refusal (`elem_lend_grow_keeps_other_views`).
- 6 are accepted where the golden refuses. All six run clean under ASan, but they are not all the same kind:
  - `borrow_ret_alias`, `borrow_owned_string_retained`, `borrow_closure_stored_capture_freed`, `diag_closure_read_from_vec_borrows_it` and `diag_lit_lent_kept`: codegen copies, and the walk refuses a hidden copy or an alias partner's release. Policy gaps, to settle against the walk's rules.
  - `diag_frozen_arc_twelve_structs_down` is a real false accept (AGORA-1122). A view lent from twelve fields down into an Arc's payload, then written through: summary lend paths are cut at three steps, so the caller's loan never says it points into an Arc payload, and EG_ARC never fires. A data race once the Arc is shared. ASan can't see it single-threaded; the walk refuses it. Fixed (AGORA-1122): the cut was wider than the summary's. Inside one function a loan's place is cut at PATH_MAX, five steps, and an `Arc` payload changed six structs down, or an `Rc` payload view six structs down read after a push through another handle (a use after free under `--engine-only`), were accepted too. A cut loan now keeps the shared payloads below its cut (`cut_tails`), and the summary keeps them for its lends (SM_DEEP). The model needed no change: it has no path cut.

**The fold-scan change is out of this branch (2026-12-02).** `__fold_scan_flags` misses a flag constant printed right after a body's `}` (its newline is outside the scanned gap), so calls reading it stay unfolded. The fix (ed84063b) is reverted here. certify's self-test (`tools/ncore/tv/selftest.sh`, AGORA-1106) tampers with exactly such a `select` on a sink key in `forward_enum_payload`, and the folded module leaves it nothing to tamper with. Under `--no-dce` the tampered module gives a refusal the Lean route has no run for. The fix belongs in its own change, together with certify's tests. With it out, mode B can fold calls the default build leaves unfolded: its answers are printed later, away from a body's end. So mode B's LLVM is no longer byte-identical to the default build's. Those folds differ, and so do the answer differences listed above (nurl-cert's conservative `sink`/`consume`, `wide_struct_recursive_from_simd`'s `lendone`/`lendpart`). The tree-wide comparison has not been rerun since the revert.

**`elem_lend_grow_keeps_other_views` (AGORA-1120, 2026-12-03).** No longer refused. The engine did not need element paths `[n]`: the index rides on the loan instead (`g_el_idx`, `eng_loan_ix`), so every path rule stays as it was, and only the kill rule (`eng_kills` → `ix_apart`), the forwarding of an effect through a lend of one element (`av_alias_ix`) and a change that may move elements between slots (`eng_ix_shift`) read it. The core IR carries the literal index of `vec_at` as `c<n>` (version 3). Formal A2 already had the model (AGORA-1037: `Kind.innerAt`, `Eff.dropInAt`, `RhsT.atIdx`), so the engine takes the index only where A2 types it, the walk's own restriction (`__vat_idx_ok`): a local owner of Strings or Vecs holding no views, a view by `string_data` / `string_bytes` / `slice_from_vec`, a change by the library's push, set or truncation. A loan kept by its index past a change inside another element is ended by a `realloc` of the Vec, as A2's `.innerAt` is; one not yet kept that way goes on as a loan at any element (A2's `.inner`). One shape the walk accepts is therefore refused by the engine: a view kept past a change inside another element, then past a push into the Vec (A2 types it with neither kind). The engine and tools/ncore agree on every probe written for this change; formal/rules/t1120.md has the row.

**`tokenizer/unigram` (AGORA-1121, 2026-12-03).** No longer refused. A point where the function may unwind is a way out to a `recover` caller, so what an `inout` parameter or a capture by pointer holds of the parameters there - before the call, and after it with the callee's stores applied - goes into the summary's stores as a normal exit's does (`eng_unw_note`, `g_s_unw_stores`; tools/ncore's `unw_note`). The self-view is then what every caller, the `recover` one too, is told; the refusal of a view of the frame's own values at an unwind stays. In formal A2 the question does not arise for the `recover` caller's own slots: the frame's body lends them all (`D.Tie.catchR_body`), so none is an `inout` argument inside it (`D.Tie.catchR_frozen_io`). NURL reaches them only through captures by pointer, which A2 does not type; for those the summary's unwind stores are what keeps the caller right (probe `recover_capture_views_itself_across_an_unwind_then_cleared_before_its_exit`).

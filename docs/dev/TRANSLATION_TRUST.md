# Taking the translation out of the trusted path

(2026-11-28, AGORA-1048: the Python prototype `tools/ncore/tolean.py` and its byte-parity check are retired — no Python mirror of a NURL component. The translator is `tolean.nu`; its term is compared with `elabIR` over the corpus, and a bundle with `Elab.lean` has the kernel-built term. The record below keeps the measurements as they were made.)

Status: **route (b) done, steps 1 to 11** (AGORA-1020 part 2, AGORA-1029):
`C.Elab.elabIR` builds the term in the kernel for a program in its subset
(every program of `tools/ncore/certify/` is in it), and a bundle with
`Elab.lean` rests on `core-ir-words` and the encodings' rows, not on
`translation`. A program outside the subset, or one whose `Cert.elab`
Lean does not prove, keeps the translator's term and its `translation`
row, so for it the translator is still trusted; what is left is under "Next".

Part 1 is done: the translator in NURL (`packages/nurl-cert/src/tolean.nu`,
byte-identical to tolean.py over 4300 core IRs) is what certificates are
made with. This note decides how the step from nurlc's core IR to the
Lean term stops being trusted.

## The problem

A certificate (docs/dev/CERTIFICATE.md) proves `M.safe` and `M.leak` about a
term `P` of formal/A2. Something makes `P` from the core IR text that nurlc
prints (`--emit-core`). Today that is a program outside the kernel: first
`tools/ncore/tolean.py`, now its NURL port. It is the bundle's `translation`
ledger row, and `verify` can re-run it (`--rebuild`), but nothing checks that
it is right. If it mistranslates, the theorem is true of a program nobody
runs.

The translator also chooses encodings that carry meaning, and each one could
let a must-reject program through if it were done wrongly (AGORA-994's
closing notes). The list is below.

## The two routes, measured

Both routes move the encodings into Lean definitions, which the kernel
evaluates. They differ in what the untrusted side hands to Lean.

**(a) `parseCore : String → Option Prog`.** The certificate holds the `.core`
text as a Lean string literal, and the kernel parses it.

- Measured on `vec_push_len.nu`'s core IR (9523 bytes, 17 functions;
  `tools/ncore/trust/measure.sh` reproduces it).
- `String.splitOn` and the rest of `String`'s library do not reduce in the
  kernel: `decide +kernel` gets stuck at the first split.
- A parser by structural recursion over `String.toList` reduces, but the
  kernel's recursion depth is fixed. One line split over 9.5 K characters
  fails with "(kernel) deep recursion detected", which `maxRecDepth` does
  not change.
- A tail-recursive scan in chunks would avoid that. It would still walk
  every character of every function the program imports: the core IR of a
  one-line program is 9.5 KB, because the library's functions come with it.

Verdict: not viable as the per-certificate path.

**(b) `elab : CoreIR → Option (Prog × Stmt)`.** The untrusted side prints the
core IR as plain Lean data, one entry per line, each line its list of words
(`List (List String)`). A Lean function builds the calculus term from it.

- Measured on the same program: the 1400-line data literal elaborates, and a
  kernel `decide` over it (a filter that compares words) checks, in 1.1 s
  wall in all, against 0.3 s for an empty file.
- Word comparison is `String` decidable equality on literals, which the
  kernel reduces.
- Reading a number out of a word (`v42`, `123`) has to use `elab`'s own
  structural functions over `String.toList`, which reduce. Lean's
  `String.toNat?` gets stuck in the kernel, as `splitOn` does.
- The only untrusted step left is printing the literal: splitting each line
  at tabs (header lines) or spaces (statements). `nurl verify` checks that by
  splitting the bundle's `Program.core` again and comparing with the
  literal. That step is a dozen lines, the same in the NURL printer and the
  verifier, and it makes no choices.

Verdict: **route (b)**.

| | (a) parseCore | (b) elab over words |
|---|---|---|
| trusted code left | none beyond the kernel, if it could run | the line/word split (≈ 12 lines), checked by verify |
| kernel time, `vec_push_len` | does not finish (stuck / depth) | ≈ 0.8 s over the empty-file baseline for the data, plus `elab` itself |
| where an encoding is reviewed | a Lean definition | a Lean definition |
| what phase D links to | the `.core` text | the same text, split into words (one-to-one) |

`elab`'s own kernel cost is not measured yet: it does what the NURL
translator does, on words. The NURL translator's output is a term of about
the same size as the data, and `certOK2B` over it already costs 0.39–1.05 s
per certify program. So `elab` is expected to stay in that range. It is to
be measured on the corpus when `elab` exists (AGORA-1020 part 2b).

## The certificate under route (b)

```lean
def ir : List (List String) := [...]        -- Program.lean: the core IR, as words
theorem verdict : C.certOK2B' ir 1 = true := by decide +kernel
-- certOK2B' ir nv := match elab ir with
--   | some (P, s) => certOK2B P s nv | none => false
theorem m_safe : ∀ P s, elab ir = some (P, s) → ∀ m' s', Steps P (emptyMem 1) s (.ok m' s') → ¬ Stuck P m' s'
```

The claims then say "the program `elab` makes of this core IR". The
`translation` row is replaced (step 11, done) by:
- `core-ir-words`: the printing, checked by `verify`;
- one row per encoding below the term uses (`enc-numbers`, `enc-raw-text`,
  `enc-shapes`, `enc-destructors`, `enc-closures`, `enc-threads`,
  `enc-channels`, `enc-cells`, `enc-summaries`), as Lean definitions with design notes,
  until the core IR has a semantics.

## The encodings, and where each is argued

The core IR has no semantics of its own. `CORE_IR.md` calls it formal/A2's
statement language, extended where NURL has more. Giving the extensions a
semantics, and proving each encoding against it, is the full answer: it is
also what phase D needs to link the LLVM validators to A2. Until then, each
encoding is a ledger row with a design note. The decisions:

| encoding (tolean.py / tolean.nu) | what it says | argued by |
|---|---|---|
| scalars → `.int`; an untracked number (`c`) → `Expr.any`; a computation over tracked operands `e` → `(.add .any (.lt e (.lit 0)))`, any number with `e` still read | a number's value is no part of the memory model, and the model's runs must include the program's whatever its numbers (AGORA-1030: `.lit 0` made the model take every if's else arm) | design note, A2's `Ty.int` and `Eval.any`; `C.ite_any_both` shows both arms are runs |
| a raw string bound from a fresh string, or from a literal by a mutable binding (nurlc's `nurl_strdup` copy) → `(.vec .int)`; bound from a literal by an immutable binding → the literal's static text, `.slit` (a `(.slice .int)` view that nothing owns or frees, as nurlc binds the constant, AGORA-1243); held in a value → `(.slice .int)`; a raw-text parameter the function borrows (neither `sink` nor `inout`, not changed through its handle) → `(.inp, (.slice .int))`, its caller handing it a view (of its own, of an owner's text, AGORA-1074, or a literal's static text, AGORA-1243); raw text held as a view handed to a `sink` parameter → a buffer of the call's own, made after a read of the view (nurlc's `__nurl_sinkstr` copy, AGORA-1243) | owned text vs a view (MEMORY.md §1, §2.13) | ledger row; needs the IR's own provenance flag to be proved |
| options → `sum int t` (not an option of raw text, `{ i1, i8* }`: a raw string held in a value is a view, AGORA-1045); structs → nested `prod`, one field = the field | layout-free shapes | design note (shapes only, no ownership choice) |
| results `!T E` (`{ i1, T, E }`) → `sum E T`, the error (`F`) the first variant; a match's payloads `.getr` / `.getl`; an enum whose variants carry only numbers and that has no destructor (`IoErr`, `NetErr`, `ThreadErr`) → `.int`, its tag; a result's literal → `.inr E x` (`T x`) or `.inl e T` (`F e`), each with its payload, read by the result's type first (with an integer `E` it would read like an option's, whose None has no payload; AGORA-1256); a variant literal of an enum of numbers → `.expr .any` (AGORA-1256); a result holding raw text is not translated (`i8*`, a view, as in a struct field) | layout-free shapes; an enum of numbers holds no memory | design note (shapes only, no ownership choice; AGORA-1044) + kernel witnesses, `formal/C/ResultWitness.lean`: the match typed, a payload's view read after the result moved refused; `C.Elab.elab_res` (`C.ElabWitness`): the kernel's term for both literals |
| destructor types → `.dtor f u`, a one-field struct padded with an int | `% Drop` runs `f` at the end of every value | design note + A2-drop's theorems |
| closures → `.fn [σ] .any`; captures by name vs in the environment (`CORE_VF_ENVOWN`, or a binding of the function's own that every literal moves in, AGORA-994: never raw text, whose pointer codegen copies, AGORA-1076), mode `inp` / `(.inout .drop)` / `(.inout .replace)` (AGORA-1095: the code gives the capture a new value); a raw-text argument of the type is lent text, the interface's `.inp` view, and a call through the closure hands it a literal's static text, a view, or a view of owned text (AGORA-1260); a raw-text result is a view of what the receiver and its raw-text arguments view, which the caller copies into owned text as nurlc's `__nurl_ownstr` does (AGORA-1187); an interface whose type has a code that changes elements through a borrow, or calls one that may, has a body (never run) that changes an empty buffer of its own through a borrow, so it is a through-changing function (`ThruFn`) as the code is, which `Implements` asks (AGORA-1187: tolean's `__thr_scan`, C.Elab's `thruIfaces`) | a capture by name is a dependency on the binding (MEMORY.md §2.11) | ledger row (the mode choice is precision, the code is checked against it, but by-name vs by-value is meaning) |
| a value holding a closure (a struct field, an enum payload, a Vec element of closure type) → `.fn [σ] .any` inside it, in a function that copies no closure into or out of a value: no `agg` with a closure operand but a literal that captures nothing, no field store of one, no read of one out of a value (a path, a payload), no Vec store of one (tolean's `__clo_copy_site`, `g_tl_cloval`, AGORA-1293); any other function with such a type is not translated (`__no_clo`) | nurlc copies a closure stored into or read out of a value (`mem_clo_into_store`, `nurl_closure_own_copy` / `nurl_closure_adopt`), a copy the core IR does not show; with no such site the value's closures are the packages the function was handed or made, moved, lent or dropped as A2 moves, lends or drops them | ledger row: the copy sites are read from the IR's lines and nurlc's engine's rule (a closure stored into a value is the value's own copy); `C.Elab` leaves such types out (stricter) |
| a spawned closure → an interface of class `.send`; the spawn → A3's spawn-only `letcall` of a wrapper `[(.sink, .fn [m] .send)] → .int` that calls it; the join → a read; `Thread` / `ThreadErr` → `.int`; `!T E` → `sum E T` | a spawn moves the closure to a new thread; its captures are held by value (no view, no name, no destructor value); `thread_spawn_owned` always succeeds | ledger row: the spawn's failure path is outside the model; the closure is moved, where nurlc copies its environment (a reuse after the spawn is unsupported, not refused) |
| a value clone (`nurl_strdup`) of a struct, or of a `Vec` of other than numbers (gen_ret's `mem_emit_cloneif`) → a deep copy (`__deep_copy`, C.Elab's `deepCopy`): a number read, a `Vec` copied element by element, a struct part by part through `.fst` / `.snd` lends, then `.pair`; a closure type's struct result → an interface whose never-run body makes a fresh one (`__made_let`, AGORA-1187) | nurlc copies on the runs the result was lent and hands the value over on the rest; the deep copy is the IR's `nurl_strdup` read as the copy it names, an owned value either way | ledger row (C.Elab mirrors it) |
| a closure type in a cell's payload (`Shared T`) → `.fn [σ] .send` (the type's `send` interface); a closure parameter of a standard-library function whose body calls no closure (no `callind`), and each closure value a call hands it (through its `use` copies back to its literal), → `.fn [σ] .send` (`__cell_scan`, AGORA-1293); a temporary closure literal handed to a `sink` parameter → moved (gen_call's `__clo_sink`); a capture of a library handle's share → its `cell` type (`__cap_ty`) | a library function that calls no closure only keeps or hands on what it is handed; what a cell keeps holds no view and nothing by name (`Cross.Fits`, checked at the pack) | ledger row (the library's keeping is its own; the class is checked where the literal is made) |
| channels → `lk (prod (vec A) int)`; `Channel_share` → `lockClone`; a channel bound from another binding → a move | A3.4's channel; one owner per handle (nurlc) | design note, `Ty.ChanOf` |
| the standard library's `Shared T` (`%Shared__T`, stdlib/core/rcbox.nu: base `Shared`, one argument, a library drop) → `cell T`, A3.5's cell share; a payload not built of numbers, buffers, pairs, sums, lock and cell shares (a view, a closure, a destructor value: no cell's `Ty.ok`) is left untranslated, "a payload a cell may not hold" (AGORA-1187, tolean's `__cell_pay_ok`); a type nurlc marks `s` (a library handle's state that holds nothing of the program's own: `Mutex`, `Response`, `Regex`, the `( Shared T )` inside each) → `.cell .int`, its payload not translated (`__lib_state`, `C.Elab.libStateB`, AGORA-1304) | every copy of the handle is one state, the counted block, which the library alone changes in place (`shared_ptr`, raw: the standard library's own) and the last owner's drop releases (`Shared_drop`); its `ctl` field is that block's pointer, no view of text | ledger row: read from the core IR's type (`CoreTy` base, arguments, drops); the library's calls on the handle are assumed functions, each a premise of the certificate; `C.Elab` reads it the same way (`sharedPay`, `cellPayB` in `tyR`), so the kernel builds the term where its subset reaches the payload (Cert.elab, tested: `shared_counter_is_a_cell`) |
| `sink=` / `keeps=` summaries → `sink`; a fresh raw string (a temporary an owning call made) handed to a parameter the callee keeps or lets escape and does not take as a `sink` → `unsupported`; a function that keeps a raw-text parameter (`keeps=`, no `sink=`) gets no stub | the callee owns what nurlc's caller does not drop (AGORA-994); a kept fresh raw string is owned by nothing and released by nothing (nurlc's `resolve_owned_strings_kept` refuses it), which A2 cannot say (AGORA-1076). For a *bound* raw string the code keeps a view and the caller's binding releases the text at its scope's end, where the `sink` reading has the callee take it over: the model frees earlier than the code, so a checked caller can only be refused more; a checked keeper cannot keep a view of a `sink` past its own end; and since a stub's signature cannot say what the function keeps, a keeper outside the translation gets none (AGORA-1091) | ledger row: it reads the walk's summary, which is nurlc's |
| a borrowed result (`rviews`) → `(.slice .int)` + `lends` | the result views its parameters | ledger row: it reads the walk's summary |
| a library function's raw-text result that views nothing it was handed (`ret_unowned=1`, no `ret_owned`, `rviews=:` answered by the walk) → its stub's result `(.slice .int)`, not owned, lending nothing; a caller's binding of it is a view of none of the call's arguments (AGORA-1270, `__static_view`, `C.Elab.staticViewB`) | a global is a constant from a literal, so text a function hands back without viewing a parameter is static text, which no run frees | ledger row: it reads the walk's summary; an unanswered `rviews` is not taken |
| a mutable cursor → a borrow; a loop element → `.view` / `.sat` | AGORA-994's families | ledger row; AGORA-1009 changes these |
| a `Vec` or `String` parameter the function does not take, or a `: ~` cursor over one (bound once, never given another value), named in a literal the function does not hand back as it is → a fresh `Vec` that a loop gives a copy of its elements (`.new`, then `.at` and `.push` per element; a `Vec` element copied in its turn), bound around the statement inside its temporaries (`t.cpv`, `C.Elab.fieldVarS`) | nurlc copies it there (`fld_param_copy`, `__cursor_lent_local`, agora #824): the literal owns its copy and the caller keeps its value. A literal marked `CORE_VF_AGGLEND` is read as copied only where a call takes it in the same statement (check.py's `lit_lendcopy`). The copy's contents are the source's, so the model's runs include the program's | ledger row: which literal nurlc copies is read from the IR's shape (the literal's temporary handed back or not, the cursor's one binding), not from a flag codegen sets; the kernel builds the same term (`elabIR`, AGORA-1009) |
| a `: ~` cursor of a `Vec` or `String` (bound once, `let y use vZ`, Z a parameter or a mutable binding) given a temporary's value by its only `assign`, in the same list as its `let` and captured by no closure literal → from the `assign` on, the rest of the list reads a fresh A2 variable bound to the value (`.letv x (.var t) …`; tolean's SPLIT frame, `C.Elab.splitS` / `asgTerm`) | nurlc's cursor owns what it is given from there and lends what it was over no more (check.py: "a cursor given an owner owns"); A2's `assign` has no rule for an owner given to a borrow | ledger row: the split is read from the IR's shape (one `let`, one `assign`, the lines between closing every block they open), not from a flag codegen sets; the kernel builds the same term (`elabIR`, AGORA-1009) |
| a `: ~` cursor of a `Vec` or `String` over a local owner (through cursors, each bound once; the owner bound once from a value of its own or a match's payload) stored by value (a literal it is not handed back in, a `vec_push`), every store in the cursor's own list → the first store moves the owner (its variable; a payload is taken out of its option, `.taker`), a later one stores a copy of what went there, read from the first literal's holder's field or the `Vec` it went into, where no line between names that holder (`__mv_operand`, `C.Elab.mvOperandS`) | nurlc hands the owner over through its cursor, and the cursor then reads the value where it went (check.py's `cm` hand-over, MEMORY.md §7.6, agora #840) | ledger row: read from the IR's shape (one binding per link, the store lines in order, the holder not named between), not from a flag codegen sets; the kernel builds the same term for literals (`elabIR`, AGORA-1009; a `Vec` of `Vec`s, which a push into needs, is outside its subset) |
| such a cursor over a local owner handed to a program function's parameter that the callee does not declare `inout` → the owner handed on (`__call`, `C.Elab.argVar`) | the cursor shares the owner's handle: what the callee does to the buffer (a push, a clear, a `sink`'s take) it does to the owner's. A parameter declared `inout` could put another value in the cursor's own slot, so there the cursor is handed on as the borrow it is | ledger row: read from the IR's shape and the callee's flags; the kernel builds the same term (`elabIR`, AGORA-1009) |
| `foreach x v` whose body changes its element (a changing library call on it or a `: ~` cursor over it, `x` handed to a program function, `x` released or taken over by a `sink`, a loop over it that changes its own element), `v` an owner of the function's (bound once from a value of its own, an element an outer loop hands over so, or a parameter it takes over, `sink`, given no other value) that the body does not name, and the element no number → A2's `withElem v i x …` each round, the element handed over to the body and given back after it, in place of the loop's view and `.sat` (tolean's FEW frame, `__we_ok`; the element is a root for the cursor rules above). A `break`, `continue` or `ret` in the body is the exit it is anywhere: A2 gives the element back on an exit through its frame (AGORA-1058, `Stmt.give`) | nurlc's loop element is the element in place: a change through it, or through a cursor over it, changes the container's element (agora #482) | ledger row: read from the IR's shape; outside `elabIR`'s subset (its loops are over numbers). A body that holds exits (a loop of its own, or a `break`, `continue` or `ret` that leaves the round) is checked by `C.checkXTc`'s `withElem` case: an exit that leaves the body must be able to give the element back (`oblGiveT`, AGORA-1009, AGORA-1058) |
| an element `withElem` hands over released (`string_free`, `vec_free`) or handed to a parameter its callee declares `sink`, or a loop over it that does so to its own element → the call (or that loop), then the element given a fresh empty buffer (`.assign x (.new t)`) for the rest of the round; and after a loop whose body does so, the container released (`.free v`), or, where the container is itself an element an outer loop hands over, released and given an empty buffer in its turn (tolean's `__we_refill`, `__elem_sunk`, `__elem_consumed`, the FEW frame; AGORA-1060). Only where nothing on a path after the release names the element and the release is in no loop of the body's own (`__consume_path_ok`, `__named_after`: a branch beside the releasing one runs instead of it); else the loop is no `withElem` and the checker refuses the release | nurlc empties the element's slot (`__fe_slot_now`, agora #587, MEMORY.md §7.6): the container keeps its length and holds a zero handle there, which reads as an empty buffer but faults on a write. The model's empty buffer is seen by nothing but the container's end: the body never names the element after its release, and the container ends with the loop (nurlc's codegen releases it at its scope's end, and what remains in it, its zero handles included, is released once either way), so a later read or write of it is refused. Not a `sink` only the walk infers, nor `vec_push`'s value: there nurlc may hand a copy and leave the element in its slot (`__nurl_cloneif`), so those stay refused | ledger row: read from the IR's shape and the callee's declared flags; outside `elabIR`'s subset (its loops are over numbers). The coverage guard (AGORA-1076) checks that no probe nurlc rejects gains a claim |
| a slot nurlc declares before its value (`let x none`, the join of a value-producing `?` or `??`): a number's → `.expr .any`; an owner's → `.undef T` (A2's `StmtT.letu`: a dead owner whose slot holds nothing until an arm's `assign` gives it its value, AGORA-1257); raw text's (`i8*`) is not translated, unless every arm is a literal (a row below) or each a literal or a view (a join of views: `__view_join`, `C.Elab.viewJoinB`, AGORA-1187) | the join holds nothing until every arm has given it its value | for `.undef` the checker refuses a read of it before then (its entry is dead), an arm that leaves it without a value, and a type that holds a view or a destructor value (`C.UndefWitness`) |
| a match on an enum whose variants carry nothing (no fields, no payloads, two or more variants: a number, its tag) → its arms nested in a chain of choices in variant order, `.ite .any`, the default arm run in place, where a variant's arms may all fail (AGORA-1339; tolean's `__plain_enum`, frame 18 with a negative scrutinee; AGORA-1187; `C.Elab` builds the same term, `goPmatch`) | nurlc runs exactly the arm of the tag's variant, or the default | design note: the choice of the arm is not modelled (any arm may run), which over-approximates the runs; nothing of the tag is read but its arm |
| a join of raw text whose every arm is a literal (nurlc's core IR shows each arm's, `assign vJ use c`, `core_arm_end`; tolean's `__lit_join`: declared `none`, given no other value, captured by no closure) → a view of static text: `.slit []` at its declaration, `.assign j (.slit bs)` in each arm, an immutable binding of it a view too, and handing it back lends nothing (AGORA-1187; `C.Elab` mirrors it: `litJoinB`, `staticJoinRefB`, `litOnlyB`, so the kernel builds the term, Cert.elab) | nurlc joins the literals' constants (a phi of their addresses) and copies none; its slot holds null until the join closes, and the join is read only after its arms (it is a temporary of the `?` / `??` no source names), each of which stores its literal's address | ledger row: `.slit []` is a live view of an empty static block, not a dead entry, so the checker does not itself enforce that an arm assigns before a read; that every arm gives the join its literal is the core IR's (each `?` / `??` arm ends in `core_arm_end`), read by `__lit_join`; any read of the initial view reads static memory no frame owns |
| a result nurlc answers per call (`retdyn=1`: lent on some calls, owned on others) whose owned answers hand over no storage (no `retost`, nurlc's `mem_ret_ost`: vec_get's and json_arr_get's `None`) → the lend it is on the other calls: `resOwn := false`, a borrow of the parameters `lkind` names (AGORA-1197). One with `retost` is refused ("a result owned or lent per call") unless it is read through an owner cell (next row, AGORA-1286; `C.Elab` refuses it still) | nurlc's summary: an owned answer of such a function holds nothing that owns, so the caller's release of it under the run-time bit frees nothing, and as a value it is one a lend may hold (A2's `ValOK` of a value with no handle or view is structural) | the `retost` answer is nurlc's walk (the summaries row below); the same rule in `C.Elab.lentSig` / `fnElab`, and nurlc's LLVM is unchanged by it (byte-identical); a function whose owned answer makes storage (`pick`'s fresh String) is refused by this rule and by `C.Elab`, and read through an owner cell by tolean (next row, tested: `owned_or_lent_per_call`) |
| a result nurlc answers per call (`retdyn=1`) whose owned answer hands over storage (`retost=1`) and that lends a parameter on other calls (a lend key, `lkind`), of a String or a Vec, no closure code → A2/DynCell.lean's owner cell: a last parameter `((.inout .replace), (.sum .int T))`, a fresh answer `(.assign cell (.inr .int x))` then `(.assign r (.getr cell))`, any other a lend; `resOwn := false`, `lends` the parameters `lkind` names and `(np, .inner)`; each caller binds a `none` cell (`.inl`) around the call and hands it last (tolean's `__dyncell_fn`, `__dc_lent`, AGORA-1286). A caller that moves the result is not translated (`__dc_moved`) | nurlc's run-time bit says whether the caller owns the answer; the cell is `some` exactly where the callee made a fresh one, and the caller's scope end releases it, as nurlc releases the result under the bit | ledger row: which `ret` hands over a fresh value is read from the IR (a parameter, or a `let … use` chain of one, is lent; one bound once by a call owning its result on every call, or by a literal, is fresh, `__dc_fresh`; any other is not translated); `C.Elab` leaves it out (stricter); the encoding is typed and proved safe in `A2/DynCell.lean` |
| a result nurlc answers per call (`retdyn=1`) whose owned answer may hand over storage (`retost=1`) and whose summary records no way it could come from a parameter (no lend key, no view of one: read_file_bytes' and json_parse's error literals beside their fresh value) → the owned result it is on the other calls: `resOwn := true`, lending nothing (AGORA-1284) | nurlc's summary: each answer not handed over holds nothing, so the model's release of it frees nothing, as nurlc's release under the bit frees nothing | the same rule in `C.Elab` (`dynOwnedB`); one that may both hand over storage and lend is refused by this rule and by `C.Elab`, and read through an owner cell by tolean (the owner-cell row, AGORA-1286; tested: `owned_or_lent_per_call`) |
| library calls → A2 primitives (`push`, `len`, `new`, …) | phase B's models | the `library-summaries` row (AGORA-1014) |

The rows that read nurlc's own summaries are the weakest. In them the
certificate trusts the compiler's walk, which it is meant not to need. The
engine computing those summaries itself (AGORA-877) is what removes them.

## Reproducing the measurements

```sh
tools/ncore/trust/measure.sh [prog.nu]   # default: tools/ncore/certify/vec_push_len.nu
```

The script writes the scratch files of both routes from the program's core
IR into a temporary directory and times each with `lake env lean` in
`formal/`:
- `E`, an empty file: the baseline;
- `A`, the text with `String.splitOn`;
- `A2`, the text with a structural scan;
- `B`, the IR as words.

It needs `build/nurlc`, `python3` (to write the scratch files only) and
`lake`, with `formal/` built. Measured here:

```
core IR: 9523 bytes, 17 functions
E:  0.28 s, 466 MB
A:  stuck: "(countFn irText).beq 17"                 0.32 s
A2: (kernel) deep recursion detected                2.43 s, 798 MB
B:  checks                                          1.10 s, 527 MB
```

## Threads (done, AGORA-1020)

A program that calls `thread_spawn_owned` is translated for A3 and gets
`M.race` with `M.safe` and `M.leak` (CERTIFICATE.md §1).
- The checker's closure literal now takes the class the literal's
  interface declares, where it fits (`C.packClass`, C8p). A spawned
  closure's interface is of class `send`; every other closure keeps
  `any`, so no verdict changed (all 4505 probes compared).
- One encoding was caught being wrong while this was built: a channel
  bound from another binding (`: ( Channel i ) tx ch`) had been read as a
  new share. nurlc moves it (one owner), and with the share reading a
  program nurlc rejects certified. It is a move again. The program is now
  a refused certify program (`thread_channel_read_after_an_alias_took_it_refused`).
  This is the class of error the per-encoding rows above exist for.

## Route (b), step 1 (AGORA-1029)

- `nurl-cert words prog.core` prints the core IR as `def ir : C.Elab.IR`:
  one list of words per line, header lines (`fn`, `v`, `ty`, `sum`) split
  at tabs, statements at spaces and tabs.
  `packages/nurl-cert/tests/translate_test.sh` checks that its output is
  exactly the lines' split for every certify program.
- `formal/C/Elab.lean` reads those words in the kernel. `natOf` and
  `varOf` work by structural recursion over the characters; `fnsOf` gives
  the functions, their variables and their statements, and fails closed on
  a function left open or an `endfn` with none open.
- Measured: `vec_push_len`'s whole IR (17 functions with the library's,
  588 lines of data) is read and checked by `decide +kernel` in 1.2 s.
- Next: the translator's rules as Lean definitions over `CoreFn` (step 2,
  the scalar subset first), then the claims stated about `elab ir`.

## Route (b), step 2: the scalar subset (AGORA-1029)

- `C.Elab.elabIR : IR → Option (Prog × Stmt)` (formal/C/Elab.lean; `elab`
  is a keyword of Lean) builds the term and the entry statement for the
  **scalar subset**: every function of the program (its file is not the
  standard library's, as tolean.nu selects them) has only number-typed
  variables, parameters and result (`__int_ty`: `i64` … `u8`, `void`,
  the floats), and statements among `scope` / `if` / `else` / `loop` /
  `loopcond` / `end`, `line`, `drop`, `break`, `continue`, `let k
  use|none|scalar …`, `eval scalar|use|none …`, `assign vK
  use|none|scalar …`, `ret c|-|vK`, and `let` / `eval` of `call f …` where
  `f` is a function of the program. Anything else is `none`.
- It is tolean.nu's rules for that subset, in tolean.nu's order: a `let`
  or an `eval` translates the rest of its list before its own right-hand
  side, a loop its body before its condition, so the fresh temporaries are
  numbered as tolean.nu numbers them. The statements are first read into a
  tree (blocks closed, fail closed otherwise); the translation is
  structural recursion over a fuel of 4 × the body's lines + 4 (the `ret`
  at a list's end rebuilds the list, as tolean.nu does).
- Stricter than tolean.nu, never laxer: a count or an id that is not plain
  digits, two program functions of one name, a program function named as
  a library call tolean.nu makes a construct of (`vec_push__…`,
  `nurl_println_int`, …), and any destructor type (a `ty` line whose drops
  say `d`, a `drop__` function) are refused. The `ty`, `virt` and `sum`
  lines are read only for that `d` and for the summary keys the subset
  needs (`sink`, `keeps`, `retdyn`, `retost`, `ret_owned`, `ret_unowned`, `rviews`).
- `C.Elab.elabIs ir P e` compares the result with a term (A2's `Stmt`
  has no decidable equality: its run-time forms hold a store);
  `elabIs_sound` makes a `true` the equation `elabIR ir = some (P, e)`.
  `elab_while` is one, by `decide +kernel`, against the term tolean.nu
  prints for `while_loop_summing`, written out.
- `tools/ncore/elab_parity.sh` compares `elabIR` with `nurl-cert
  translate` over every certify program, every hole probe and the 18
  scalar programs of `tools/ncore/elab/` (written for it: calls,
  `inout` and `sink` parameters, `void` functions, nested loops, `break`,
  `continue`, returns from inside loops and arms). A parity test, not a
  proof. Of 4527 programs nurlc makes a core IR of 4322; tolean.nu
  translates 247; `elabIR` answers a term for 21 (the 3 scalar certify
  programs, `while_loop_summing`, `int_recursion_early_return`,
  `loop_with_continue_and_break`, and the 18), every one exactly
  tolean.nu's term, each also checked by `decide +kernel`; it answers
  `none` for the other 4301, and a term for no program tolean.nu
  refuses. 90 s in all with 12 jobs (`elabIR` itself runs over every IR
  in one Lean process, from JSON: Lean takes ~10 s to elaborate an
  8000-line words literal).
- Kernel time, `decide +kernel` of `elabIs ir P entry` over the file that
  only defines the data and the translator's term (best of 5):
  `while_loop_summing` 0.19 s, `int_recursion_early_return` 0.27 s,
  `loop_with_continue_and_break` 0.31 s. Outside the subset `none` costs
  0.15 s for `vec_push_len` (588 lines) and 2.7 s for an 8087-line IR
  (`chacha20poly1305_open_in_offset_wraps_its_range_check`, mostly the
  library's functions, which step 1 reads too).
- What the kernel spends its time on is turning words into characters: a
  string literal's `toList` decodes its UTF-8 bytes at ~4 ms a character.
  The words are therefore read as bytes (`bytesOf`, a third of the cost;
  `natOf` and `varOf` of step 1 too), and the texts they are compared
  with are written as lists of byte values, each checked against its
  text. Before that the three programs took 0.47, 1.07 and 0.65 s, and
  the 8087-line IR 16 s. Printing the words as numbers rather than
  strings would take the rest of that cost away.
- Next: the subset widened rule by rule (strings and `Vec`s of numbers,
  options, structs, the library calls, closures), each with its rows of
  the table above; then the certificate's claims stated about `elabIR ir`.

## Route (b), step 3: the bundle's term checked by the kernel (AGORA-1029)

- For a program in the scalar subset, a certificate bundle no longer
  trusts the translator (`tolean.nu`). One more bundle file
  (docs/dev/CERTIFICATE.md §2), `Elab.lean`: Program.core as words
  (`nurl-cert words`, `noncomputable def Cert.ir`) and
  `theorem Cert.elab : C.Elab.elabIR ir = some (P, entry)`, by
  `elabIs_sound` and `decide +kernel`. It is a pure function of
  Program.core.
- The claims stay about `P` and `entry`, Program.lean's term. With
  `Cert.elab` that term is `elabIR`'s of the words: the claims are about
  "the program `elabIR` makes of this core IR", as the design above has
  it, without a second form of the claims.
- **What is out of the trusted path**, for those programs: the
  translator, and with it every encoding the subset uses (scalars as
  `.int`, untracked numbers as `.any`, calls, loops, `break`, `continue`,
  returns). They are now `C.Elab.elabIR`'s definitions, which the kernel
  runs.
- **What is still trusted**, the `translation` ledger row, reworded for
  such a bundle:
  - `nurlc --emit-core`: that the core IR is the source's;
  - the split into words (`words.nu`). `verify` makes Elab.lean again
    from the hashed Program.core and compares it byte for byte. Every word
    is a string literal (`"` and `\` escaped, bytes below 32 as `\x..`).
    A core IR that is not well-formed UTF-8 has no words, since Lean reads
    such a byte as U+FFFD;
  - that `elabIR`'s rules give a core IR its meaning. They are
    definitions in formal/, reviewed, not proved against a semantics of
    the core IR, which does not exist yet.
- **Which programs.** Lean decides. certify asks it for every program
  whose translated term can be `elabIR`'s at all: a term holding a
  constructor `elabIR` never builds, or `true`, cannot equal its term
  (`elabIs` compares constructor by constructor), so for it Lean is not
  asked. That skip is exact: it is read off `elabIR`'s codomain
  (`ELAB_CTORS` in packages/nurl-cert/src/claims.nu; formal/C/Elab.lean
  says above `elabIR` that a new constructor goes into that list too), not
  off its rules. The bundle keeps Elab.lean when the checker accepts the
  program and Lean proves `Cert.elab` on the standard axioms; otherwise
  it is deleted, and the bundle is as before. Of the 62 certify programs,
  3 get Elab.lean: `while_loop_summing`, `int_recursion_early_return` and
  `loop_with_continue_and_break`. The selftest's sweep requires exactly
  these 3, so a stale constructor list fails CI rather than silently
  dropping the stronger bundle.
- The manifest records the case by `hashes.elab_lean`, and the
  `translation` row's text follows it. That addition kept the schema at
  `nurl-cert/1` (later bumped to `nurl-cert/2` for conditional
  certificates, AGORA-1033): a bundle without `hashes.elab_lean` verifies
  with the translator's row. A bundle downgraded honestly (Elab.lean removed, its
  hash dropped, the row the translator's again) verifies too. That is
  expected: it claims less, and its ledger says so.
- **Tested** (`packages/nurl-cert/tests/nurl-cert_test.sh`, part 2b):
  another scalar program's Program.lean swapped into a subset bundle,
  with its hash updated, now fails a plain `verify`, on `Cert.elab` alone.
  Before, only `verify --rebuild` caught it. So do Elab.lean deleted with
  the manifest kept, and its words or its theorem edited. Part 2c holds
  the words to string literals: quotes, backslashes, `-/`, `/-`, a
  would-be `axiom`, control characters and non-ASCII read back as their
  bytes, and five byte sequences that are not UTF-8 have no words.
- **Cost.** Measured over the 62 certify programs, one at a time, best of 3,
  before and after run in turn on the same x86-64 host: certify takes
  79.2 s against 78.6 s before (+0.8 %, within the runs' spread of
  ±1.2 s). Three things keep it there:
  - the skip above: the 33 accepted programs outside the subset and every
    refused one get no Elab.lean and no Lean run of it;
  - one file, one Lean process: the words and the theorem are elaborated
    together (a separate words module cost another start-up, ≈ 0.25 s,
    and an olean written and read);
  - Elab.lean is checked by a second Lean process beside Claims.lean,
    against the same Program.olean, so the two overlap.
  For the 3 programs in the subset the check costs 0.6 s of Lean, most of
  it hidden behind the claims' check. Elaborating the words costs ≈ 1 ms
  per core IR line (the list literal itself: other spellings are no
  faster; `noncomputable` saves the code generator's 0.25 s on 600
  lines). Without the skip, certify took 72 % longer: most programs'
  core IR carries hundreds of lines of the library's functions.

## Route (b), step 4: buffers of numbers (AGORA-1029)

- `elabIR` covers the **Vec family** too: a variable, parameter or result
  may be a buffer of numbers, A2's `.vec .int`. That is raw text (`i8*`,
  owned: bound from a literal or a fresh string), a `String`, or a `Vec`
  of a number type (`bufTy`). The constructors it builds, beyond step 2's,
  are `.push .free` (Stmt), `.new .var .borrow .at` (Rhs), `.len` (Expr),
  `.vec` (Ty), `.drop .realloc .dropIn` (a parameter's `inout` bound) and
  `resOwn := true`. They are tolean.nu's rules for what it does with
  buffers:
  - a `use` of a buffer moves it (`.var`), or is a cursor's borrow
    (`.borrow`: a `: ~` binding of a binding or a parameter). A literal
    bound to raw text is a copy of its own (`.new .int`). A borrowed
    parameter assigned to an `inout` one is copied (its length read into a
    fresh variable, then `.new`);
  - the library calls `vec_new`, `vec_push`, `vec_len`, `vec_at` (a number
    element, `.at`), `vec_free` and `string_free` (`.free`), `string_from`,
    `string_len`, `nurl_str_cat` and `nurl_str_len`, in the translator's
    order of fresh numbers (`intrS`). A raw-text literal handed to a
    program function's `i8*` parameter is a buffer of the call's own;
  - a buffer's `ret` moves it into the result slot. A buffer parameter
    that is neither `sink` nor `inout` is `inout` at the bound the walk's
    summary gives (`drops`, `reallocs`, `ireallocs`, `mutates`), as
    `__mode` has it;
  - a buffer's `drop` is the end of its scope, as in the translator,
    which takes that to be so only if no line after the drop names the
    buffer or a variable that views it (`__views_of`). `elabIR` makes the
    same check, over the same lines (every word of every later line of
    the body, cut at its `/`s, the lines the translation passes over
    included), with the same closure of views (`viewsOf`: an element read
    out of the Vec by a `let … call vec_at…`).
- **Fail closed.** Each check the translator makes on these constructs is
  made too, with a kernel witness of its refusal and of its well-formed
  neighbour (formal/C/ElabWitness.lean, "step 4"): an owner given a borrowed
  parameter's value, raw text assigned from another binding, an owned
  result aliasing a parameter (`ret_alias`), a buffer or an element of it
  named after its `drop`. Where the translator reads more than the subset
  needs, `elabIR` refuses instead (stricter, never laxer):
  - a `Vec` of anything but numbers;
  - a `let` of a call whose result may be a view (its summary says
    `ret_unowned=1` or names `rviews`; `string_data…`, `slice_from_vec__…`,
    `slice_at__…`), but (AGORA-1270) one whose summary says it hands back
    static text (`ret_unowned=1`, `rviews=:`, `staticViewB`), a view of
    none of its arguments. So raw text in the subset is owned or static
    (`__view_vars` finds only those calls), and the only other views are
    `vec_at`'s number elements;
  - a field as an argument (`v3/a`), and a `let x` of a call the
    translator lowers by falling through to a call (`vec_push`,
    `vec_free`).
- **Which programs.** Over tools/ncore/certify, 19 programs are in the
  subset (3 at step 3): all 15 whose translated term uses, beyond step
  2's constructors, only `.new .push .len .vec`, and 4 more:
  `joins_each_freeing_a_different_vec` (`.free`), `cursor_over_a_vec`
  (`.borrow`), and the two that read an element (`.at`). All 19 match,
  each also by `decide +kernel`. 13 of them are accepted by the checker and get
  Elab.lean (the selftest requires exactly these 13); the 6 `*_refused`
  ones have no Claims.lean, so no Elab.lean.
- **Parity** (`tools/ncore/elab_parity.sh`, the fixtures now in
  `tools/ncore/elab/`: the 18 scalar ones and 13 new ones written for this
  step, among them a loop pushing to a Vec, a Vec lent read-only, `inout`,
  moved into a `sink`, returned, dropped on an early return, freed on a
  branch, two Vecs swapped, a Vec parameter changed through its handle, a
  borrowed Vec parameter copied into an `inout` one, strings made and
  measured, a literal handed to a raw-string parameter, elements read by
  index): of 4540 programs nurlc makes a core IR of 4335. tolean.nu
  translates 260 of those, and `elabIR` answers a term for 51 (the 19
  certify programs, the 31 fixtures, one hole probe), every one exactly
  tolean.nu's term (each also by `decide +kernel`). It answers `none` for
  the other 4284, and a term for no program tolean.nu refuses. 166 s in
  all with 12 jobs.
- **Kernel time**, `decide +kernel` of `elabIs ir P entry` (the file with
  the theorem minus the file without it, best of 5 each), on the 16
  certify programs new to the subset: 0.56–0.91 s for 15 of them
  (`use_after_move_refused` 0.56 s, `vec_push_len` 0.61 s, the raw-string
  ones 0.81–0.87 s, `owner_moved_in_a_loop_without_returning_refused`
  0.91 s), and 4.24 s for `joins_each_freeing_a_different_vec` (one
  function of 300 lines, 22 Vecs, 906 lines of IR).
- **The words leave out the library's statement lines** (step 5 leaves
  the whole function out, below). A function
  whose file starts with `stdlib/` keeps its `fn`, `v` and `endfn` lines
  in the words; its other lines are left out (`words.nu`). This is sound,
  read off both programs that read a core IR:
  - the translator's reader (coreir.nu, `core_read`) keeps a statement
    line inside a function as text (`body`, `words`, `wstart`) and checks
    nothing of it; its records are `fn`, `v`, `endfn` and, outside a
    function, `sum`, `ty` and `virt`;
  - the translator (tolean.nu) reads a function's lines only through
    `__cf m p`, a function of `prog` (`__nl`, `__nw`, `__wd` and every
    rule above them, `__wellformed`, `__moved_caps`, `__spawn_scan`,
    `__view_vars`, `__views_of`, `__changes`, `__lean`). `__flags` reads
    `prog`'s variables only, and `__emit`, the one loop over every
    function, reads each one's `name` and `file`. `prog` is the
    functions whose file does not start with `stdlib/` (`__emit`, "not
    bodies to check: their code is phase B's");
  - `elabIR` drops those functions by the same test (`startsB f.file
    stdlibB`, on the sixth word of the `fn` line, which is coreir.nu's
    column 5), and reads nothing of a function it drops but its
    variables' records, which the reader checks and the words keep. A line
    is left out by Lean's own reading of it (`readFns`: a first word `fn`
    opens a function, `endfn` closes it), so exactly the lines `readFns`
    would put in a library function's `body` go. A library function is
    never taken for an empty function of the program: its `fn` line,
    and so its file, stays.
  - Checked, not assumed. `tools/ncore/elab_parity.sh` runs `elabIR` on
    the words and on every line (`elab_parity_full.py`) for every
    program, and requires the two results equal (`progBeq`, `stmtBeq`):
    the same on all 4335 core IRs. translate_test 1c compares the words
    with an independent Python reading of the rule. 15 mutants (5
    programs, 3 library statement lines each, made ill-formed) leave the
    translator's term, the words and `elabIR`'s answer unchanged. The
    controls change them: a program statement edited changes the term
    and the words, and a library `v` line of kind 7 makes the translator
    stop and `elabIR` answer `none`.
  - `vec_push_len`'s words: 581 lines → 157. `raw_strings_literal_and_fresh`'s:
    1141 → 284.
- **One Lean process per program.** certify and verify check a bundle in
  one Lean file made in the work directory, one `lake env lean`: the
  imports (`C.Cert`, a threaded program's `C.Cert3`, `C.Elab` with an
  Elab.lean), then Program.lean's definitions inside `section` / `open A2
  C` / `end`, then Claims.lean's body and Elab.lean's body
  (`cert_lean_check`, packages/nurl-cert/src/lean.nu). The bundle keeps
  its three modules, which a person checks the module way.
  docs/dev/CERTIFICATE.md ("How Lean checks a bundle") says why the file
  means what they mean, and how each of Lean's messages is placed by its
  own line (`lean --json`). The selftest
  checks three bundles both ways (verdict, each claim's axioms,
  Cert.elab). Gone with it: the second, concurrent Lean process and the
  stop of it on a refusal, the `Program.olean` handed from one run to the
  next, and the environment dump of an earlier try (one `lake` a check
  is the point now).
- **A refused Cert.elab is cheap.** When the kernel refuses `elabIs ir P
  entry` (words whose term is not Program.lean's: a tampered bundle, or a
  bug of `elabIR`), `decide +kernel` explains the failure by reducing the
  instance again in the elaborator. On a real core IR that reduction took
  111 s and 28 GB before the OOM killer stopped it. That happened in the
  module way too: before this step, the selftest's swapped-term bundle
  was refused only because its Elab.lean process was killed. `elabIs` is
  now `@[irreducible]`. The kernel ignores that, so the proof is
  unchanged, and the elaborator stops at once: the same bundle is refused
  in 0.74 s, with a 460-byte message. (A `maxRecDepth` on the theorem was
  tried first. It also bounds the kernel's own recursion, so
  `joins_each_freeing_a_different_vec` needs more than 64, and a depth
  of 384 lets the explosion through.)
- **Certify time** over the 62 certify programs, one at a time, best of
  3, before and after run in turn on the same x86-64 host: 82.1 s
  against 83.9 s before (−2.1 %). Most programs take 0.3–0.4 s less: one
  Lean process, not a compile and then a check. The 9 accepted programs
  new to the subset take +0.4 to +0.8 s, and their refused neighbours
  about +0.5 s: their Elab.lean part now runs after the claims instead
  of beside them. `joins_each_freeing_a_different_vec` takes +4.6 s (16.6
  → 21.2 s): its 5 s Elab.lean part no longer hides behind its 16 s
  claims' check, and `-DElab.async=true` does not run the two side by
  side (20.9 s). Along the way: 101.5 s with the full words and a second
  process, 95.6 s with the stop on refusal, 88.5 s with the library's
  statement lines left out and one lake run.
- **Peak memory** (the summed RSS of certify's process tree, sampled
  every 5 ms), against the same baseline:
  - a program outside the subset: +7 MiB on average (44 programs within
    ±50 MiB);
  - a program in the subset: +78 to +110 MiB (`C.Elab` and the words in
    the one process);
  - the 3 scalar ones: 618–648 MiB less (they had two processes);
  - the largest peak: +18 MiB (`joins…`, 2566 → 2584 MiB);
  - the sum of the 62 peaks: −0.7 %.
- **Where the time goes now**, best of 5:

  | | vec_push_len | raw_strings… |
  |---|---|---|
  | words (lines) | 157 | 284 |
  | Lean's start and `import C.Elab` (an empty file) | 0.30 s | 0.30 s |
  | elaborating the words literal | 0.24 s | 0.41 s |
  | kernel: reading the functions (`fnsOf`) | 0.09 s | 0.14 s |
  | kernel: the top-level lines (`topLines`) | 0.05 s | 0.04 s |
  | kernel: one summary lookup by name | 0.08 s | 0.13 s |
  | kernel: `elabIs`, in all | 0.47 s | 0.58 s |

  (Before the elision: 0.56 / 1.13 s of literal, 0.55 / 0.81 s of kernel.)
  What is left in the kernel is mostly the summary lookups by name, two
  or three a program. Each compares the name with every `sum` line's, at
  the kernel's cost per character of a string literal.
- **Tried, not kept:**
  - names as numbers: each name's bytes as a `Nat` (base 257, a byte plus
    one a digit; injective, proved), every lookup a `Nat` comparison. No
    gain, because making the keys decodes every name once, which costs
    what the comparisons did: 0.63 / 0.90 s for `elabIs` against 0.61 /
    0.80 s. On 200 distinct 20-character strings the kernel spends ≈ 6 ms
    on a literal at first touch and ≈ 0.7 ms a character; repeated
    literals (`let`, `v1`) are decoded once;
  - the literal's syntax: a typed list per line, `::` chains,
    `@List.cons String …` with explicit types, the linters off. All
    0.39–0.49 s against 0.46 s on the 581 lines: the cost is the term
    elaborator's, ≈ 0.2 ms a list node, whatever the spelling (a flat list
    of the 2163 words, 0.42 s; `Nat` leaves, 1.01 s).

## Route (b), step 5: views, slices and changes through a borrow (AGORA-1029)

- `elabIR` covers the translator's **views** too. A variable, parameter or
  `Vec` element may now be a view (A2's `.slice .int`): a `Slice` of a
  number type, raw text bound from a view, or the element of a `Vec` of
  raw strings (`%Vec__str`, `.vec (.slice .int)`). The constructors it
  builds beyond step 4's are `.edit` (Stmt), `.view .sat` (Rhs), `.slen`
  (Expr), `.trunc` (Edit; `.push` was there) and `.slice` (Ty). They are
  tolean.nu's rules for:
  - `string_data` and `slice_from_vec` (`.view`), `slice_len` (`.slen`),
    and a read of raw text that holds a view (`__read`, `nurl_println`:
    `.slen`, an owner's `.len`);
  - **which raw text is a view** (`__view_vars`): bound from `string_data`
    or `vec_at__str`, or a `use` copy of such a binding. `viewVars` takes
    the same fixpoint over the whole body. The translator also counts a
    call whose summary says it lends its result (`__borrowed`); no other
    such call is in the subset (`letCallOk`), so that case is
    `string_data`'s, which both take by name;
  - raw text pushed into a `Vec` of raw strings: viewed first (`.view`,
    then `.push`), a view pushed as it is, a literal refused;
  - `foreach x v` over a `Vec` of numbers: a block holding a view of the
    `Vec` for the loop, each element lent through it (`.sat`), the index
    stepped before the body, `continue` and `break` leaving the blocks a
    loop's leave;
  - changes of a `Vec` through a borrow of it: `vec_clear` and
    `vec_truncate` (`.edit true b (.trunc i)`, a `let x` of it any
    number), `vec_reserve` and `vec_shrink_to_fit` (a push that may move
    the buffer and a cut back to its length read before it), and
    `string_push_str` (a push, then the read of the text it copies);
  - a drop's check (`__views_of`) follows views copied into a temporary
    (`let j use …` of a `j` that is a raw-text view), as the translator
    does, beside the calls that hand back a view.
- **Fail closed.** Each check the translator makes on these is made too,
  each with a kernel witness of the refusal and of its well-formed
  neighbour (formal/C/ElabWitness.lean, "step 5"): a slice of a `Vec` of views, a
  `foreach` over a `Vec` of views or over a `String`, a literal pushed into
  a `Vec` of raw strings, `vec_reserve` of a `Vec` of views,
  `string_push_str` of a number, a borrowed slice parameter copied into an
  `inout` one, a view copied into a temporary and read after its source's
  drop. Where the translator takes more, `elabIR` refuses (stricter,
  never laxer):
  - a `let x` of `vec_reserve`, `vec_shrink_to_fit`, `string_push_str` or
    `nurl_println`. The translator lowers it by falling through to
    `__call`, which tries the library call again without `x` and drops
    `x`;
  - a `slice_from_vec` (or `vec_at`) whose summary says it lends its
    result: the translator takes it and counts its result a view;
  - a slice handed back (the translator takes it as an owned result);
  - a change in place of a `foreach`'s element (the translator changes
    it through itself, without a borrow, `__edit_through`);
  - a `Vec` or `Slice` of anything but numbers and raw text, a `Slice` of
    raw text, `vec_reserve`/`vec_shrink_to_fit`/`slice_from_vec` of a
    non-number element, a `foreach` over a `Vec` of anything but numbers.
- **Which programs.** Over tools/ncore/certify, 32 programs are in the
  subset (19 at step 4), every one of the 13 this step aimed at:
  `view_taken_after_the_pushes`, `vec_cleared_then_pushed`,
  `vec_reserved_then_pushed`, `foreach_summing_a_vec`,
  `raw_strings_held_in_a_vec`, and 8 `*_refused` ones (a view kept across
  a realloc, across pushes in a loop, across a clear, across a reserve; a
  String copied from a view of a freed String; a String pushed its own
  view; a Vec pushed while iterated; raw text held in a Vec past its
  source). The 5 accepted ones get Elab.lean: 18 bundles in all (13
  before; the selftest requires exactly these 18). The refused ones have
  no Claims.lean, so no Elab.lean.
- **Parity** (`tools/ncore/elab_parity.sh`, 14 new fixtures in
  `tools/ncore/elab/`: a String viewed and the view copied and measured, a
  slice taken in each round of a loop, a slice handed to a function, a Vec
  truncated, reserved and shrunk in a loop, a String grown from a literal,
  another String and a view, `foreach` with `break` and `continue`,
  nested, returning early from a Vec parameter, text printed, a Vec of
  raw strings filled and read, and three the checker refuses: a view kept
  across a truncate, a view read after its String moved, a Vec cleared in
  a foreach over it): of 4554 programs nurlc makes a core IR of 4345.
  tolean.nu translates 274 of those, and `elabIR` answers a term for 101
  (the 32 certify programs, the 45 fixtures, 24 hole probes), every one
  exactly tolean.nu's term (each also by `decide +kernel`). It answers
  `none` for the other 4244, and a term for no program tolean.nu refuses.
  `elabIR` answers the same on the words and on every line for all 4345.
- **Verdicts unchanged.** Every program of the parity list (4554)
  certified by main's nurl-cert and formal/ and by this step's, 10 jobs:
  the same exit status for all 4554 (111 accepted, 163 refused, 4071
  unsupported, 209 not compiled). 27 more get Elab.lean (68 against 41),
  none loses it.
- **A drop's check reads the lines that can add a view once.** At step 4
  every non-number `drop` ran `__views_of`'s passes over the whole body.
  Now the lines that can add a variable (`viewEdges`: a `let` of a call
  that hands back a view, a `let … use` of a raw-text view into a
  temporary) are collected once per function, each with the variables its
  words name, and every drop's passes run over those
  (`viewsStep`/`viewsOf`, the same set, as `__views_of`'s). That saves
  `joins_each_freeing_a_different_vec` 1 s of kernel (44 drops in a
  300-line function: 5.22 → 4.16 s for its Elab.lean part).
- **The words leave out a library function whole.** At step 4 a library
  function kept its `fn`, `v` and `endfn` lines. The programs new to
  the subset import `slice.nu` and `string.nu` beside `vec.nu`, so those
  lines were most of their words (`vec_cleared_then_pushed`: 43 `fn` and
  210 `v` lines of 407 entries), and Lean spent most of their Elab.lean
  part reading them (0.60 s of literal, ≈ 0.5 s of kernel). `elabIR`
  drops a library function before it reads anything of it, so the only
  thing those lines decide is whether `readFns` accepts the IR at all: a
  parameter count that is not a number, or a `v` line `readVar` does not
  read (an id, kind or flags that is not a number, a kind above 3, fewer
  than six words), makes it refuse the whole IR. So `words.nu` leaves a
  library function out whole exactly when `readFns` would accept its
  records (`__wd_nat`, `__wd_var_ok`, the same tests on the same words
  as printed), and prints its `fn`, `v` and `endfn` lines when it would
  not, so that `readFns` refuses the words as it refuses every line. A
  function opened inside another, or left open, keeps its records too.
  `elabIR` answers the same on the words as on every line:
  - over the corpus, `tools/ncore/elab_parity.sh` (all 4345 core IRs);
  - over IRs the reader refuses, the selftest (section 2d: 11 core IRs, a
    clean library function, a kind written `0003`, a statement whose
    first word is `v`, and 8 the reader refuses: kind 4, a statement `v`
    of kind 9, flags `x`, a short `v` line, an empty parameter count, a
    function opened inside the library's, a library function opened
    inside `main`, one left open). Each compares `fnsOf` on the words
    with `fnsOf` on every line;
  - translate_test 1c checks the words against an independent Python
    reading of the rule.
  `vec_cleared_then_pushed`'s words: 407 entries → 119 (its 70 `sum` and
  12 `ty` lines stay: `elabIR` looks summaries up by name and checks every
  `ty` line; the `sum` lines cost ≈ 0.05 s). `vec_push_len`'s: 157 → 55.
  The combined Lean file of `vec_cleared_then_pushed`: 1.95 → 1.25 s,
  747 → 703 MB.
- **A called library function the translation leaves out is left out of
  the words too** (AGORA-1187). A conditional certificate takes in, as an
  assumed stub, each library function a function of the program's own
  calls, and leaves out one whose stub cannot be built (`__emit`'s first
  pass and `C.Elab.elabLTA`'s). Its records used to stay in the words, for
  `elabLTA`'s first pass to find it again. The words now keep the records
  of the translation's stubs only (`cert_words`'s `take`, from
  `cert_lib_names`; `verify` translates Program.core again and passes the
  same names). A library function left out is outside the program either
  way. A translated call of it is refused, because `callS` finds no such
  function. A stub's call of it is read off its summary (`stubRv`), as for
  any library function outside the program. So whichever library
  functions the words leave out, the term made from them treats each the
  way it treats every library function outside the program. A function
  the translation could have taken in is simply not taken in: a call of
  it from a translated body is refused, which makes that body assumed or
  the program unsupported, never a weaker claim. `transport`'s words went from 535 entries to 356, and its
  Elab.lean part from ≈ 3.6 s and 936 MB to ≈ 2.1 s and 790 MB.
- **The words leave out a function's `line` statements** (AGORA-1187).
  A `line` statement inside a function says which source line the next
  statement came from. Every reading of `elabIR` passes over it as it
  passes over nothing at all: `go`'s step, `takesNext`, `stubScan`, and
  the marks `markLine` and the literal's holder read past it. Its word, a
  number, names no variable for `maskAfter` and `lineIds`. Each index
  `elabIR` takes into a body is one it found in that same body. So the
  term is the same with or without them (`elab_parity.sh` compares the
  pruned words with the whole ones over the corpus). A `line` line
  outside every function is not touched. The words held one such line for
  every five to seven others, and the kernel read each one again in every
  pass over its function.
- **Certify time** over the 62 certify programs, one at a time, best of
  3, base (main's nurl-cert and formal/, 58545492) and branch run in turn
  on the same x86-64 host: 81.3 s against 80.8 s (+0.6 %; the sums of the
  per-program bests 79.2 s against 79.0 s). Before the library functions
  were left out whole this step was 91.6 s against 79.7 s (+14.9 %).
  - the 13 programs new to the subset: +0.32 to +0.82 s each
    (`vec_cleared_then_pushed` 0.77 → 1.59 s), the cost of their new
    Elab.lean part. 8 of them the checker refuses: they spend the same,
    and the bundle keeps no Elab.lean, since the verdict comes from the
    same Lean run and certify cannot leave the part out beforehand;
  - the other 49: −7.2 s in all. `joins_each_freeing_a_different_vec`
    −1.35 s (a drop's check, above), and the step 4 programs that import
    the library's text functions −0.46 to −0.50 s each
    (`raw_strings_literal_and_fresh` 1.59 → 1.11 s), since their words
    shrink too.
- **Tried, not kept:**
  - a summary table (one pass keeping the `sum` lines of the names
    looked up, then lookups in it; proved equal to `sumOf`). Within one
    `decide` the kernel already shares the decoded names between lookups
    (three lookups cost 0.29 s against 0.24 s for one), so the extra pass
    cost more than it saved (the same three lookups through the table:
    0.40 s);
  - skipping the Elab.lean part when the claims' part already failed. A
    command placed between the two parts sees no earlier error: Lean
    resets the messages per command, and a failed `decide` leaves no
    `sorry` declaration behind. A command of one's own also needs `import
    Lean`, ≈ 0.9 s more for every Elab.lean check. Stopping Lean from
    nurl-cert when the refusal is printed would need a process API that
    reads Lean's output as it comes (`nc_run` waits for the process).
- **Peak memory** (the summed RSS of certify's process tree, sampled
  every 5 ms), against the same base: the largest peak 2586 → 2584 MiB
  (`joins…`); the 13 new programs +46 to +105 MiB each (`C.Elab` and the
  kernel's work in the one process); the other 49 within −33 to +4 MiB;
  the sum of the 62 peaks +1.5 %.

## Route (b), step 6: closures (AGORA-1029)

- `elabIR` covers the translator's **closures**. A variable, parameter or
  result may be of a closure type `{ R (i8*, A…)*, i8* }`, A2's `.fn [σ]
  .any`, whose interface `σ` is one function per closure type after the
  program's own, in the order the translator first meets the type
  (`__clo_index`: each function's variables, then its result, in the
  program's order; `cloScan`). The constructors it builds beyond step 5's
  are `.callc` (Stmt), `.pack .pair .fst .snd` (Rhs) and `.prod .fn` (Ty;
  the class `.any`). They are tolean.nu's rules for:
  - a closure's code (`__closure_…`): a function of its environment (lent),
    its parameters, then its captures by name, then the result slot, its
    other variables after it in id order (`__fn_init`'s numbering, one
    number left out); the captures by value read out of the environment at
    the top of the body, one the environment, more its pairs' fields
    (`__read_caps`);
  - which captures are by name (`__named_cap`): a buffer the environment
    does not own (`CORE_VF_ENVOWN`), unless every literal of the code moves
    it in, the binding a local or a temporary its function drops nowhere
    and names no more after the literal (`__moved_caps`, `isMovedQ`, read
    over every function of the program); and a capture by name's mode
    (`__cap_mode`): read only, or `inout` at `drop` when the code takes it
    by pointer or changes it in place (`__changes`), or `inout` at `replace`
    when the code gives it a new value, a line `assign v<k> …`
    (`__replaces`, `C.Elab.replacesB`; AGORA-1095). Such code may move the
    capture's value out first (`= o p`): codegen hands `p`'s drop flag to
    `o` and sets `p`'s down, and the translation is a move out of an
    `inout .replace` parameter (`RhsT.moveOwn`), whose slot is dead until
    the code gives it a value again, as `FnOK` asks at the code's end;
  - (AGORA-1054) a closure code's parameters' modes and what they are left
    holding: per closure type (a code's type is its first literal's
    binding's), the union over the type's codes of what each one's summary
    says it does to parameter `j` (drops, reallocs, ireallocs, mutates:
    `__summary_change`'s rule on the union, for a buffer) and of their
    `vholds` pairs (`__clo_unions`, `cloUnions`: `litTys`, `cuTab`). Every
    code of a type and every interface of it (`ty`, `send:`, `take:`) take
    those modes, as A2's `Implements` asks; the outHolds are the pairs
    whose holder is `inout` and whose source is read only or `inout`, past
    the receiver (`__holds_of`, `holdsOf`);
  - (AGORA-1054) a closure's lending captures (`__lend_caps`, `lendCaps`):
    a capture flagged `CORE_VF_ENVOWN`, a String or a `Vec` of numbers,
    that every literal of the code takes from a parameter of its function
    the function does not take as `sink`. nurlc's environment holds the
    parameter's handle and never copies or releases it
    (`__capture_lends`), so the code reads the capture as a `.slice`, the
    literal packs `.view` of the parameter, and a function that returns
    the closure holds that view (`rholds`: each parameter its summary's
    `retclo` names, `__rholds`, `retHolds`). The flag alone does not mean
    the environment owns a copy;
  - (AGORA-1054) any function's `outHolds`: its summary's `vholds` pairs
    `h>k` (parameter `h` may be left holding a view in what `k` is), each
    as `(h, k, .view)` where `h` is `inout` and `k` read only or `inout`,
    ascending (`__out_holds`, `outHoldsOf`); a stub for a function the
    translation does not cover carries the same (`SameSig`). The checker
    verifies a body against them (`FnOK`), and a caller takes a call's
    views from them;
  - a literal (`let k closure f n caps…`): its captures by value copied into
    one value (none: a number; more: pairs nested to the right) and packed
    with the code and the interface of its variable's type (`.pack`), the
    other captures by name;
  - a call through a closure value (`callind`): `.callc` of method 0 of its
    type's interface; the interfaces themselves: the closure (lent), then
    the type's arguments, a result made fresh (a number or an empty buffer);
  - `nurl_println_int`: the read of a number.
- **Fail closed.** Each check the translator makes on closures is made too,
  each with a kernel witness of the refusal and of its well-formed
  neighbour (formal/C/ElabWitness.lean, "step 6"): a capture that is not a
  variable, a literal of fewer captures than its code has, a capture of a
  type other than a number or a buffer of numbers (a `Vec` of raw strings),
  a number capture taken by pointer, a closure parameter taken `inout`, a
  closure bound from another binding or given another value, a closure
  handed to a `sink` or `inout` parameter (nurlc copies it there, which the
  core IR does not show), a call through a number, a closure type whose
  result is a slice or that takes or hands back raw text, and a closure's
  code naming a variable it does not declare where the translation reads
  it. The checks run over the whole body and the whole program, as the
  translator's (`__wellformed`, `__moved_caps`, `__changes`, the captures'
  types and modes for every capture of every code, a literal or not).
  Where the translator takes more, `elabIR` refuses (stricter, never
  laxer):
  - a literal of a function not named as a closure's code (the translator
    packs any function of the program);
  - a closure's code that names a variable it does not declare anywhere,
    a `line` included (the translator stops only where it numbers one);
  - a program with closures whose variables are not in id order, each id
    once (the translator reads them by id; `elabIR` in the order of the `v`
    lines; nurlc prints them in id order: no program of the corpus differs);
  - a closure type's arguments spelled other than `, A` (the translator
    splits at each comma, trims, and skips an empty piece);
  - a closure copied from another binding where its value is handed back
    at once: the translator's check sits after that case. A move there is
    what the copy is modelled as anyway, so this is no hole of the
    translator's, only a case the subset leaves out;
  - a `let x` of `nurl_println_int` (the translator falls through to a call
    that drops `x`);
  - a closure's code in a program with no closure type. That makes a fact
    nurl-cert's skip can read: a term of `elabIR`'s that holds `.callc .pack
    .pair .fst .snd .prod` holds `.fn` too (`ELAB_CLO_CTORS`, below).
- **Which programs.** Over tools/ncore/certify, 45 programs are in the
  subset (32 at step 5): all 13 `clo_*` programs this step aimed at. 8 are
  accepted and get Elab.lean, 26 bundles in all (the selftest requires
  exactly these 26); the 5 `*_refused` ones (a closure called on, or with,
  a moved Vec; a closure that pushes onto a captured Vec under a slice of
  it; a closure over a parameter run after its argument is freed; a
  captured Vec given a new value, then the closure run) have no Claims.lean,
  so no Elab.lean. The four thread programs stay outside (A3, `C.Cert3`).
- **The skip before Lean.** The closures' constructors include `.prod
  .pair .fst`, which a struct's term holds too: with them in `ELAB_CTORS`
  alone, the 6 struct programs became candidates, and each paid an
  Elab.lean part `elabIR` refuses (+0.15 to +0.31 s). `cert_elab_candidate`
  now also skips a term that holds one of `ELAB_CLO_CTORS` (`callc pack
  pair fst snd prod`) but no `.fn`. That is exact: `elabIR` builds those
  only for a literal or a call (whose variable is of a closure type) or a
  closure's code (refused without a closure type), and every closure type
  has an interface whose first parameter is a `.fn`.
- **Parity** (`tools/ncore/elab_parity.sh`, 12 new fixtures in
  `tools/ncore/elab/`: three captures in nested pairs, a Vec moved into the
  environment, a Vec read by name, a closure taking a Vec, a closure
  parameter called in a loop, a closure with no result, a literal inside a
  closure's code, a closure handing back a String, and four the checker
  refuses: a Vec cleared by name, a captured Vec freed before the call, a
  captured String moved into a sink before the call, a push through a
  closure under a slice): of 4566 programs nurlc makes a core IR of 4357.
  tolean.nu translates 286 of those, and `elabIR` answers a term for 166
  (the 45 certify programs, the 57 fixtures, 64 hole probes; 101 at step
  5, none of them lost), every one exactly tolean.nu's term (each also by
  `decide +kernel`). It answers `none` for the other 4191, and a term for
  no program tolean.nu refuses. `elabIR` answers the same on the words and
  on every line for all 4357. Of the 52 translated programs with closures,
  the 4 thread programs and 3 hole probes over `Vec`s of `String`s stay
  outside. The new matches are the 13 certify programs, the 12 fixtures
  and 40 hole probes (8 of them without a closure, in the subset now for
  their `nurl_println_int`).
- **Verdicts unchanged.** Every program of step 5's parity list (4554)
  certified by main's nurl-cert and formal/ and by this step's, 10 jobs:
  the same exit status for all 4554 (111 accepted, 163 refused, 4071
  unsupported, 209 not compiled). 14 more get Elab.lean (82 against 68),
  none loses it. The 12 new fixtures, certified apart: the 8 accepted get
  Elab.lean, the 4 `*_refused` are refused.
- **Certify time, with the words still string literals**, over the 62
  certify programs, one at a time, best of 3, base (main's nurl-cert and
  formal/, 6e34f390) and branch run in turn on the same x86-64 host: 90.4 s
  against 82.3 s (+9.8 %; the sums of the
  per-program bests 88.2 s against 80.2 s). **A regression**, all of it the
  13 programs new to the subset: +0.45 to +0.87 s each (+8.4 s in all;
  `clo_number_capture_called` 0.59 → 1.06 s), the cost of their new
  Elab.lean part. 5 of them the checker refuses and spend it too (no
  Elab.lean is kept; the verdict comes from the same Lean run). The other
  49: −0.35 s in all, each within ±0.10 s. Before the skip of a struct's
  term (above), the 6 struct programs were +0.15 to +0.31 s each too.
- **Peak memory, with the words still string literals** (the summed RSS
  of certify's process tree, sampled every 5 ms), against the same base:
  the largest peak 2583 → 2584 MiB (`joins…`); the 13 new programs +35 to +109 MiB each (`C.Elab` and the
  kernel's work in the one process); the other 49 within −4 to +9 MiB; the
  sum of the 62 peaks +1.9 %.
- **Where the time went, with the words as string literals.** For a small program the Elab.lean part costs
  0.4 to 0.6 s (`clo_two_captures_passed_to_a_function`: Lean's start and
  `import C.Elab` +0.02 s over the claims alone, the words literal +0.04 s,
  `decide +kernel` of `elabIs` +0.5 s, of which `elabIR` 0.39 s and the
  comparison 0.11 s). No single pass of `elabIR` dominates: taking any one
  of the drop check, `__view_vars`, the `let` check, `opsOk`, the summary
  lookup or the variables' types out saves 0 to 0.08 s, since the next
  pass then decodes the same words. Decoding every word of the words to
  bytes, alone, costs 0.57 s (`clo_changes_a_captured_vec`, 92 lines) and
  0.81 s (`vec_cleared_then_pushed`, 133 lines), more than `elabIR` itself
  (0.53 and 0.63 s): most of the kernel's time is the first touch of a
  string literal. The 13 new programs paid that, and it made this step
  slower overall until the words became numbers (next section).
- **Won back by the next section**: the `sum` lines no other word names
  left out of the words, and the words printed as numbers. Both change
  `words.nu`, the trusted split. (Measured first by cutting the `sum` lines
  of the 26 bundles with Elab.lean: 28.2 s → 25.8 s over the 25 small
  ones.)

## Route (b): the words as numbers (AGORA-1029, with step 6)

- **The cause.** In Lean 4.35 `String` is a UTF-8 `ByteArray`, which the
  kernel builds from a literal by one `push` a byte: quadratic in the
  word's length. For 40 distinct words, `(bytesOf w).length` by `decide
  +kernel` costs 0.15 s at 8 bytes, 1.24 s at 32 and 17 s at 128;
  `toByteArray.size` and `utf8ByteSize` cost the same and `toList` more, so
  no decoder of a `String` avoids it. The long words are the file paths of
  the `fn` lines: every closure is a function, so a closure program holds
  several paths of ~70 bytes, ≈ 130 ms each.
- **The words.** `nurl-cert words` prints each word as a number:
  `nat_lit 0x1`, then the word's bytes from the last to the first, two hex
  digits each (256^k + Σ bᵢ·256^i; an empty word is `0x1`), in `def ir :
  C.Elab.IR := …` with `IR := List (List Nat)`. The split into lines and
  words is unchanged, and so are the blank lines, the library functions
  left out and the `sum` lines left out (below). The file is ASCII and
  needs no escaping. `C.Elab.wordOf` reads a number back into its bytes by
  `% 256` and `/ 256` (fuel: the number itself), and `wordOf_encB` proves
  that it inverts the printer's encoding for every list of bytes.
  `nat_lit` is a raw literal: Lean elaborates it without an `OfNat`
  instance, 0.39 s against 0.72 s for the 1544 words of
  `joins_each_freeing_a_different_vec` (the string literals took 0.49 s).
- **The UTF-8 rule goes.** Lean no longer reads the words' bytes as text,
  so a core IR that is not well-formed UTF-8 has words now, each read back
  as its bytes (selftest 2c: quotes, backslashes, comment openers, control
  bytes, CR, non-ASCII UTF-8 and five byte sequences that are not UTF-8).
  The NUL rule stays (`cert_words_ok`): the words are made from the text
  up to its first NUL, and the bundle hashes the whole file.
- **Keywords are compared as numbers.** `elabIR` keeps each word as its
  number and compares it with a keyword's number (`kLet`, `kCall`, …,
  `@[match_pattern]` constants, each checked against its text): one GMP
  comparison. It reads a word into its bytes (`wordOf`) only where its
  text is needed (a variable, a count, a type, a callee's name), and the
  kernel keeps what it reduced, so each distinct number is read once. The
  first try read every word into a byte list and matched the keywords as
  byte lists: on `joins_each_freeing_a_different_vec` that made `elabIR`'s
  kernel time 3.69 s against 2.95 s with the string literals, since a
  `match` on a byte-list keyword unfolds into a test a byte. Measured on
  one pass over that program's 470 lines (a count of the `let … call` and
  `eval call` lines): 191 ms with string literals, 314 ms with byte-list
  patterns (their reading included), 210 ms with byte lists compared by
  `==`, 86 ms with the numbers as patterns (one Lean run each, the host
  loaded by the verdict sweep). With the keywords as numbers `elabIR`
  takes 3.03 s there.
- **The `sum` lines no other word names are left out** (`words.nu`). A
  `sum` line outside every function (Lean's reader reads only those as
  summaries) whose name is none of the words of the kept lines but those
  `sum` lines is not printed; one inside a function is a statement of its
  body, which `elabIR` refuses, and is kept (selftest 2e). `elabIR` looks a summary up only by a
  function's own name, a callee's name, or the function a `let … call f`
  calls, each a word of a kept line, and a name's summary is its last
  `sum` line, which stays. A `sum` line with no name is kept (`topOk`
  refuses it). `tools/ncore/elab_parity.sh`'s full words keep every line,
  so its check that `elabIR` answers the same on both covers this rule too;
  translate_test 1c checks the words against a Python reading of both
  rules. ≈ 0.1 s on `clo_changes_a_captured_vec`.
- **Breaking:** Elab.lean's words are another text now, so a 0.3.0 bundle
  with Elab.lean does not verify with nurl-cert 0.4.0 (`verify` makes
  Elab.lean again from Program.core and compares it byte for byte).
  Migration: certify the program again. A bundle without Elab.lean
  verifies as before.
- **Parity** (`tools/ncore/elab_parity.sh`; its JSON handoff, its full
  words and its run now carry the numbers): the same as above, 166
  programs in the subset of 4357 core IRs, every one exactly tolean.nu's
  term (each also by `decide +kernel`), 0 DIFF, 0 LAX, 0 errors, and
  `elabIR` the same on the words as on every line for all 4357. Its
  kernel comparisons take 161 s with 12 jobs, against 221 s with the
  string literals.
- **Verdicts unchanged.** The 4554 programs of step 5's parity list,
  certified by main's nurl-cert and formal/ and by this one, 10 jobs: the
  same exit status for all 4554 (111 accepted, 163 refused, 4071
  unsupported, 209 not compiled); 82 get Elab.lean against 68, none loses
  it (the same as with the string literals).
- **Certify time** over the 62 certify programs, one at a time, best of
  3, base (main's nurl-cert and formal/) and branch run in turn on the
  same x86-64 host, measured again on the branch rebased onto f6e28704:
  **77.1 s against 77.8 s (−0.9 %)**; the sums of the per-program bests
  75.3 s against 75.9 s. (An earlier run on 6e34f390, on a less loaded
  host: 74.1 s against 77.7 s, −4.6 %; the per-program changes were the
  same, the totals' spread is the host's.) The 13 programs new to the
  subset: +0.19 to +0.63 s each, +4.9 s in all (+8.4 s with the string
  literals); the other 49: −5.6 s in all, each −0.40 to +0.13 s; of them
  the 18 with Elab.lean −3.3 s (`vec_cleared_then_pushed` 1.57 → 1.17 s;
  `joins_each_freeing_a_different_vec` 18.53 → 18.66 s, its time the
  checker's and `elabIR`'s drop checks, not its words). The same exit
  status for all 62 (36 accepted, 26 refused).
- **Peak memory** (the summed RSS of certify's process tree, sampled
  every 5 ms), against the same base: the largest peak 2581 → 2586 MiB
  (`joins…`); the 13 new programs +15 to +71 MiB each; the other 49
  within −51 to +5 MiB; the sum of the 62 peaks −1.1 %.

## Route (b), step 7: structs and options (AGORA-1029)

- `elabIR` covers the translator's **structs and options**. A variable,
  parameter or result may be of an option type `{ i1, T }` (A2's `.sum .int
  T`, `None` the first variant) or of a struct type `%S` whose `ty` line
  gives its fields (A2's `.prod`, the fields' types nested in pairs to the
  right; a struct of one field is its field's type), over any type of the
  subset, options and structs included (`tyR`, the translator's
  `__lean_ty` and `_struct_ty`). The constructors it builds beyond step
  6's are `.inl .inr .getr` (Rhs), `.isl` (Expr) and `.sum` (Ty); `.pair
  .fst .snd .prod` were step 6's. They are tolean.nu's rules for:
  - a struct's literal (`agg - n ops…`): its operands nested in pairs to the
    right, each inner pair bound first (one of one field: its operand's
    value, a number's or a moved buffer's); an option's (`agg F 0`: `.inl`
    of a temporary; `agg T 1 op`: `.inr .int` of its payload), into a
    variable of an option type, by `let` or `assign`;
  - a field read (`v3/f`, `__field_temp`): through the pairs into fresh
    temporaries (`.snd` as often as the field's place, then `.fst` unless it
    is the last), where a `scalar`'s operand, a `use` of a number field, an
    index or a length operand (`operandP`) or a library call's argument
    (`rdF`, `fpre`: its bindings around the call's construct, outside an
    operand's) names it; a field's A2 type where it is read (`__flean`) is
    its place in the struct's pairs (`fieldTy`);
  - an option's match (`match v` with arms `T` and `F`): `.ite (.isl v)`,
    the `None` arm first, and `payload v T 0`: the payload lent, `.getr`.
- **Fail closed.** Each check the translator makes on these is made too,
  each with a kernel witness of its refusal and of its well-formed
  neighbour (formal/C/ElabWitness.lean, "step 7"): a struct holding raw text (a
  field `i8*`), a closure inside a struct or an option, a struct inside
  itself, a struct of no fields or with no `ty` line, an owning field's
  value moved or copied (`use v/items` of a Vec), a nested field path, a
  field the struct does not have, an option's literal into a variable of
  another type or given none (`eval agg …`), a struct's literal of no
  operand, a payload other than `T 0` (a result's error, which the
  translator reads, `.getl`), a match whose arm names
  repeat or are not `T` and `F`. The type checks run for every variable
  and result of every function, as the translator's `__fn_init`. Where the
  translator takes more, `elabIR` refuses (stricter, never laxer):
  - a struct whose fields' names repeat (the translator reads a field by
    its first name in `__field_temp` and by its last in `__field_ix`);
  - a field of a type that is no struct of the subset (the translator reads
    the `ty` line of any type, a `Vec`'s or a `String`'s handle `ctl`
    included: `v/ctl` of a `%String` would be the whole String), and a field
    of a struct of one field named other than its field (the translator does
    not read the name there);
  - a struct named like a number behind its `%` (`%i64`: the translator
    takes it for a number) or like a channel, and a type nested deeper than
    `tyFuel` (32 types, the innermost counted: a number inside 31 options is
    read, inside 32 refused, both witnessed);
  - a field root other than `v` and digits, and a `match` of more than two
    arms (the translator takes repeated names, the last block of each).
  A program that spawns is outside the subset as before: its spawn is a
  call `intrS` has no rule for, so the translator's threaded readings
  (results, `%Thread`) never meet `elabIR`'s.
- **Closure types over structs.** A closure type's argument may be a
  struct of the subset (`cloArgTy`: step 6's `tyOfB`, else `tyR` through
  the program's `ty` lines, as the translator's `__lean_ty` reads it), so a
  closure taking a struct is in the subset; its interface takes the struct
  lent (`.inp`), as the translator's. A struct holding raw text, or a name
  with no `ty` line, is refused there as everywhere; so is a nested or
  pointer type (`nestedOrPtrB`: a `{`, a `(`, or a `*` other than `i8*`'s),
  which the translator refuses before it reads the type: a `%P*` is no
  struct, though the IR has a `ty %P*` line for it.
- **A struct of one number field** is A2's `.int`. Where the translator
  asks the IR type (`__is_int`: a `use`, a `ret`) it is no number and
  moves; where it asks the A2 type (`__lean_ty`: a `drop`, a `none` slot)
  it is one. `Ctx.obj` and the drop's and the slot's tests now read it so
  (for every type before this step the two readings agree).
- **The skip before Lean.** `ELAB_CTORS` takes `.inl .inr .getr .isl
  .sum`. `ELAB_CLO_CTORS`, step 6's skip of a term with a closure's
  constructor but no `.fn`, now holds `.callc .pack` only: `elabIR` builds
  those only for a call through, or a literal of, a variable of a closure
  type (`sigmaOf` of its type), and every closure type has an interface
  whose first parameter is a `.fn`. With `.pair .fst .snd .prod` in it, it
  skipped every struct program, now a term `elabIR` builds. It is still
  exact, and over tools/ncore/certify it skips none.
- **Which programs.** Over tools/ncore/certify, 51 programs are in the
  subset (45 at step 6): all 6 this step aimed at
  (`struct_field_handed_to_a_reader`,
  `struct_field_read_after_the_struct_moved_refused`, `struct_fields_read`,
  `vec_moved_into_a_struct`, `vec_moved_into_a_struct_then_pushed_refused`,
  `option_built_and_matched`). The 4 the checker accepts get Elab.lean, 30
  bundles in all (the selftest requires exactly these 30); the 2
  `*_refused` ones have no Claims.lean, so no Elab.lean. Outside stay the
  destructor programs (`.dtor .letd`), the channel and thread programs (A3)
  and nothing else. The selftest's tamper bundle, a program outside the
  subset, is a destructor program now
  (`destructor_frame_left_by_an_early_return`), and its outside-the-subset
  check names that one.
- **Parity** (`tools/ncore/elab_parity.sh`, 17 new fixtures in
  `tools/ncore/elab/`: three fields read through nested pairs, a struct
  made by a function and handed back, a struct of one field, a struct
  holding a String measured, viewed and grown through its field, a Vec
  field indexed, sliced and cut back, a struct inside a struct, a struct
  given a new literal in a loop, a struct handed `inout`, an option matched
  `None` first, an option holding a Vec, an option of a literal given
  another value, options made and matched in a loop, a closure taking a
  struct, and two the checker refuses: a Vec moved into an option then
  pushed, a struct read after it was handed to a sink): of 4583 programs nurlc makes a core IR of 4378.
  tolean.nu translates 303 of those, and `elabIR` answers a term for 224
  (the 51 certify programs, the 74 fixtures, 99 hole probes; 166 at step
  6, none of them lost), every one exactly tolean.nu's term (each also by
  `decide +kernel`). It answers `none` for the other 4154, and a term for
  no program tolean.nu refuses; the same on the words as on every line for
  all 4378. The new matches are the 6 certify programs, the 17 fixtures and
  35 hole probes (options and their payloads, struct literals, cursors in
  literals). The baseline run on main 986339c9 found 166 matches of 4356
  core IRs; 5 hole probes that import `stdlib/ext/sqlite.nu` had no core
  IR there (the baseline tree was a `git archive` copy), none of them in
  the subset on the branch.
- **Verdicts unchanged.** Every program of step 5's parity list (4554)
  certified by main's nurl-cert and formal/ and by this step's, 10 jobs:
  the same exit status for all 4554 (111 accepted, 163 refused, 4075
  unsupported, 205 not compiled). 10 more get Elab.lean (92 against 82):
  the 4 certify programs and 6 hole probes; none loses it. The 16 new
  fixtures, certified apart: the 14 accepted get Elab.lean, the 2
  `*_refused` are refused.
- **Certify time** over the 62 certify programs, one at a time, best of
  3, base (main's nurl-cert and formal/, 986339c9) and branch alternated
  (A1 B1 A2 B2 A3 B3) on the same x86-64 host: **80.0 s against 80.2 s
  (−0.2 %)**; the sums of the per-program bests 77.7 s against 77.7 s.
  The same exit status for all 62 (36 accepted, 26 refused).
  - the 6 programs new to the subset: +0.11 to +0.39 s each, +1.63 s in
    all (`option_built_and_matched` 0.64 → 1.03 s), the cost of their new
    Elab.lean part; the 2 the checker refuses spend it too (no Elab.lean is
    kept; the verdict comes from the same Lean run);
  - the other 56: −1.55 s in all. `joins_each_freeing_a_different_vec`
    19.90 → 18.71 s; the other 25 with Elab.lean +0.19 s in all, each
    within −0.06 to +0.07 s; the 30 without −0.55 s.
  - Before the four changes below, the same run gave 78.4 s against 76.3 s
    (+2.8 %): the 6 new programs +1.43 s, the other 56 +0.37 s.
- **What won it back**, each found by timing `decide +kernel` of `elabIs`
  on the bundles' words (the file with the theorem minus the one without,
  best of 3), and checked to change no answer by the parity run (the same
  223 matches, 0 DIFF, 0 LAX, words and full words the same):
  - a drop's check read every mention of every variable in the body (one
    list, `mentionsFrom`) for each drop. It now reads the lines after the
    drop, as bits of one number (`maskAfter`: bit `i` set where a line names
    `i`; `lineMask` of each line, `maskAfter` of each suffix of a body one
    term, so one pass serves every drop) and the drop's set as another;
    they share a bit exactly when a later line names a variable of the
    set. A set with a variable past `maskB` (4096) is read line by line as
    before (kernel witnesses of both). On a synthetic body of 50 Vecs (400
    lines) `elabIR` took 8.3 s, 5.1 s with the lines read per drop, 3.6 s
    with the bits, 3.8 s with no drop check at all;
  - `retSplit` (does a list end in `ret`?) reversed the rest of a list at
    every statement, quadratic in its length; it now runs once a list
    (`go`'s `fr`: a suffix of a list that does not end in `ret` does not
    either);
  - the literals' temporaries were counted on entry to a statement and cut
    off by `take`/`drop` on its exit. The kernel keeps a state's fields as
    terms, so each `drop` was one more step every later read took again
    (65 000 unfoldings of `List.drop` on `joins…`); they are now set aside
    on entry and given back (`M.saveLits`);
  - a variable's last `v` line: the first from the end (`find?` on the
    reversed list, one term per function) instead of a fold over all.
  `joins…`'s Elab.lean part took 3.30 s of kernel (3.11 s at base), 2.53 s
  with the lines read per drop and the next two changes; the bits then took
  it from 2.26 to 1.83 s (both measured on a build without the witnesses).
  The 26 bundles that had Elab.lean at base: 10.31 s of kernel at base,
  9.27 s with the lines read per drop and the next two changes.
- **Peak memory** (the summed RSS of certify's process tree, sampled every
  5 ms), against the same base: the largest peak 2585 → 2585 MiB
  (`joins…`); the 6 new programs +22 to +36 MiB each (`C.Elab` and the
  kernel's work in the one process); the other 56 within −17 to +8 MiB;
  the sum of the 62 peaks +0.2 %.
- **Where the rest goes.** The kernel's time is spread: no pass of
  `elabIR` but the drop's check costs more than ≈ 0.05 s alone on a small
  program, and `perf` on Lean shows term instantiation and the kernel's
  caches (hash lookups, freeing) on top, not any one definition. Of
  nurl-cert's own time (≈ 60–110 ms a program, built `-O0` by the
  selftest), 86 % is sha256 of formal/'s tree (7 MB of Lean sources, the
  manifest's `formal_tree`), and `lake env` adds ≈ 50 ms a run before
  Lean starts; neither is this step's, and both are the same for base and
  branch.
- A translator limit seen on the way: tolean.nu crashes (exit 139, stack)
  on a synthetic body of 50 such Vecs, which `elabIR` reads; certify has
  no term for such a program, so no Elab.lean either.

## Route (b), step 8: destructor frames (AGORA-1029)

- `elabIR` covers the translator's **destructor frames**. A type with a
  `% Drop` of the program's own (a function `drop__X` of the program,
  `%X` its type) is A2's `.dtor f u` (`__lean_ty`, `__dtor_of`; `dtorU`,
  `tyOf`): `f` the index of `drop__X` among the program's functions, `u`
  its struct, the fields' types nested in pairs to the right as a
  struct's, but raw text in a field a view (`.slice .int`,
  `__dtor_field_ty`), and a struct of one field padded with a number
  (`.prod u .int`: A2's destructor types are of a struct). The
  constructors it builds beyond step 7's are `.letd` (Stmt) and `.dtor`
  (Ty). They are tolean.nu's rules for:
  - a binding of a destructor type (`let x …`, a temporary or a local):
    `.letd x f r`, whose scope's end runs `f` on the value (the IR's
    `drop` lines are that end, as for every binding); its value is never
    returned at once (`let x r` then `ret vx` is a `letd` too);
  - a destructor struct's literal of one operand: the pair of the
    operand's value and a padding temporary (`.pair v t`); of more, a
    struct's pairs;
  - a field read through the pairs (`fieldAt`, `fieldTemp`, `rdTy`): of a
    destructor struct, its struct `u`, the padded struct of one field read
    as two (`__field_temp`'s `padded`: `.fst`), a raw text field's type a
    view (`__flean`);
  - the destructor itself, `drop__X`, a function of the program, its
    parameter read only (`.inp`, of `.dtor f u`).
- **The destructor types.** The translator's set is every `drop__X` of
  the program and every type whose `ty` line's drops say `d`
  (`__emit`); `__is_dtor t` asks `t` and `%t`. `elabIR` reads the set off
  the program's `drop__X` functions (`dtorsOf`), and refuses a `ty` line
  whose drops say `d` for any other type (`topOk`; the translator refuses
  a value of such a type, a destructor A2's translation does not see), so
  the two sets are the same. Stricter: `X` must be a name
  (`[A-Za-z0-9_]`, not empty) and `%X` a struct's name of the subset other
  than `%String` (`dtorKeyB`). With that, on every type `tyOf` takes the
  translator's `__is_dtor` is `CloTab.dtorF`'s lookup: the only such types
  without a `%` are the number types, and `%` and a number's name is no
  struct's. (The translator takes any name: a program's `drop__i64` makes
  it read every `i64` as a destructor value.)
- **Fail closed.** Each check the translator makes on these is made too,
  each with a kernel witness of its refusal and of its well-formed
  neighbour (formal/C/ElabWitness.lean, "step 8"): a destructor value a call hands
  back (`let x call …`, a library call included), a destructor binding
  assigned, a destructor value handed back (a function's result), a
  destructor parameter `sink` or `inout` (by its flags or the walk's
  summary, `Ctx.flags`), a destructor type with no fields or no `ty` line,
  and a field of a destructor type in a destructor struct. Where the
  translator takes more, `elabIR` refuses (stricter, never laxer):
  - a destructor type inside another type (a struct's field, an option's
    payload: the translator takes them, `.prod (.dtor …) …`; a `Vec` of
    them is no `Vec` of the subset either);
  - a closure in a destructor struct's field (the translator takes one in
    a struct of one field, and numbers its closure type as it goes);
  - a destructor value bound from a call through a closure (`let x
    callind …`; the translator binds it by `.callc`, no `letd`), and a
    closure type taking or handing back a destructor type (`cloArgTy`
    reads it through `tyR`, which takes none);
  - a closure's code with a variable of a destructor type (the translator
    checks only its parameters' modes);
  - the `drop__X` names above, and the padding's own name, `(padding)`,
    as a field (the translator reads it as the padding).
  The type checks run for every variable and result of every function, as
  the translator's `__fn_init`.
- **The skip before Lean.** `ELAB_CTORS` takes `.letd .dtor`; it is still
  read off `elabIR`'s codomain, so it stays exact. `ELAB_CLO_CTORS` is
  unchanged (`.callc .pack`).
- **Which programs.** Over tools/ncore/certify, 55 programs are in the
  subset (51 at step 7): all 4 destructor programs
  (`destructor_frame_left_by_an_early_return`,
  `destructor_frame_left_by_an_early_return_after_its_source_moved_refused`,
  `destructor_reads_a_view_of_a_live_source`,
  `destructor_reads_a_view_of_a_moved_source_refused`). The 2 the checker
  accepts get Elab.lean, 32 bundles in all (the selftest requires exactly
  these 32); the 2 `*_refused` ones have no Claims.lean, so no Elab.lean.
  Outside stay the channel and thread programs (A3) and nothing else. The
  selftest's tamper bundle, a program outside the subset, is a channel
  program now (`chan_int_sent_and_received`), and its outside-the-subset
  check names that one. `elab_dtor` (formal/C/ElabWitness.lean) builds
  `destructor_frame_left_by_an_early_return`'s term in the kernel.
- **Parity** (`tools/ncore/elab_parity.sh`, 10 new fixtures in
  `tools/ncore/elab/`, `dtor_*`: a destructor binding moved into another,
  a frame left by a `break`, one in an `if` arm, one lent to a reader, one
  made in each round of a loop, a struct of one number field padded, one
  owning a `String` field, one of two fields read, and two the checker
  refuses: a destructor reading a view of a source given a new value, and
  of a source freed in a loop): of 4593 programs nurlc makes a core IR of
  4388. tolean.nu translates 313 of those, and `elabIR` answers a term for
  243 (the 55 certify programs, the 84 fixtures, 104 hole probes; 224 at
  step 7, none of them lost), every one exactly tolean.nu's term (each also
  by `decide +kernel`). It answers `none` for the other 4145, and a term
  for no program tolean.nu refuses; the same on the words as on every line
  for all 4388. The new matches are the 4 destructor programs, the 10
  fixtures and 5 hole probes.
- **Cost** (certify over the 62 certify programs, best of 3 alternated
  runs, against step 7's tip; peak RSS of certify's process tree, the
  lower of 2 runs):
  - 77.2 s against 76.7 s (+0.7 %): the 4 destructor programs +1.39 s,
    +0.20 to +0.45 s each, their Elab.lean part (the 2 the checker refuses
    spend it too); the other 58 −0.83 s (the 30
    with Elab.lean −0.05 s, the 28 without −0.78 s, within noise);
    `joins_each_freeing_a_different_vec` 18.66 → 18.78 s.
  - The Elab.lean part of a small program is 0.2–0.3 s of kernel time,
    the destructor programs' within it (0.27–0.33 s against 0.23–0.26 s
    for a raw-text or a struct program of the same size): no rule of step
    8 is dear, they are 4 more bundles the kernel checks. Measured by
    splitting `elabIR` into its stages, each `decide +kernel` on its own:
    no stage dominates; each pass over the IR's lines costs the kernel
    20–30 ms, whatever it does.
  - Won back: `wordGo` reads a word's bytes lazily, first to last, each
    the head of a cons whose tail is not yet read, where it built them all
    in reverse and reversed them; a prefix test (`startsB f.file
    stdlibB`, on a file path's word of ≈ 100 bytes) reads 7 bytes, a
    comparison stops at the first byte that differs. `wordOf_encB` is
    unchanged; `wordGo_encB` loses its accumulator.
  - Peak RSS: the largest the same (2587.9 against 2587.1 MiB); the sum
    +0.03 %, the 4 new programs +23 to +47 MiB each, the other 58 −0.3 %.
  - AGORA-1029 as a whole, against main before step 6 (the earlier steps'
    measurements): certify time −0.9 % (step 6), ≈ 0 (step 7), +0.7 %
    (step 8); the sum of the peaks −1.1 %, +0.2 %, +0.03 %.
  - Measured on the way: certify's `lake env` costs ≈ 45 ms a Lean run
    before Lean starts (`lake env lean` against `lean` with the same
    `LEAN_PATH`), 2.8 s over the 62 programs; step 9 starts Lean without
    it.

## Route (b), step 9: channels (AGORA-1029)

- `elabIR` covers the translator's **channels**, in a program that spawns
  no thread (A2's checker; a program that spawns is A3's, next). A
  `Channel T` (`%Channel__T`) is A2's lock share whose payload is its
  queue and its closed flag, `.lk (.prod (.vec T) .int)` (`__lean_ty`,
  A3.4), its element a number, a `String` or a `Vec` of numbers
  (`chanElemB`, `__chan_elem`). The constructors it builds beyond step 8's
  are `.lockNew .lockClone .chanSend .chanRecv .chanClose` (Rhs) and `.lk`
  (Ty). They are tolean.nu's rules (`__intrinsic_`, `intrP`) for:
  - `chan_new__T` of no argument: a fresh queue (`.new T`), a 0 flag, their
    pair, and `.lockNew` of it into the call's variable;
  - `Channel_share__T`: `.lockClone` of the channel (a new share);
  - `chan_send__T`: `.chanSend` of the channel and the value, which moves
    into the queue (an untracked number a temporary of its own, as
    `vec_push`'s);
  - `chan_recv__T` and `chan_try_recv__T`: `.chanRecv` (`true`: it waits),
    the head moved out as an owned option;
  - `chan_close__T`: `.chanClose`.
  A channel is moved by `use` (`.var`, one owner: the alias rule of
  AGORA-1020), lent to a read-only parameter (`.inp`) and handed back
  owned, as any buffer.
- **The library's destructor types.** `stdlib/std/channel.nu` brings `ty`
  lines whose drops say `d` for library types (`%RawBlock`,
  `%MutexImpl`, `%RcBox__…`). Step 8 refused a program with any such
  line for a type with no destructor of the program's own, stricter than
  the translator, which refuses only a value of one ("with a destructor
  A2's translation does not see"); that kept every channel program out.
  Now each is a destructor type with none for its destructor (`dOnlyOf`,
  the `dts` table's `none`): `tyR` refuses a value of one wherever it
  meets it, a variable's type or a struct's field, as the translator does,
  and the line itself refuses nothing. Stricter: the name is `%` and a
  name (`identB`), a struct's name of the subset other than `%String`, so
  `__is_dtor`'s `%t` meets no type `tyOf` takes without its `%`.
- **Fail closed.** Each check the translator makes is made too, each with
  a kernel witness of its refusal and of its well-formed neighbour
  (formal/C/ElabWitness.lean, "step 9"): a channel of raw text, of a struct or of
  a channel (`__chan_elem`), a channel call on a literal (its rule needs a
  variable; no other rule takes the call), a `chan_new` given an
  argument, a send of an element type no channel holds. Where the
  translator takes more, `elabIR` refuses (stricter, never laxer): a
  channel inside another type (an option's payload, a struct's field) or
  a closure type, and an element named by one letter (`i`, `u`, `b`,
  which nurlc does not print there).
- **The skip before Lean.** `ELAB_CTORS` takes `.lockNew .lockClone
  .chanSend .chanRecv .chanClose .lk` (a `true` is no constructor); it is
  still read off `elabIR`'s codomain, so it stays exact.
- **Which programs.** Over tools/ncore/certify, 58 programs are in the
  subset (55 at step 8): all 3 channel programs
  (`chan_int_sent_and_received`, `chan_string_sent_and_received`,
  `chan_string_read_after_its_send_refused`). The 2 the checker accepts
  get Elab.lean, 34 bundles in all (the selftest requires exactly these
  34). Outside stay the 4 thread programs (A3) and nothing else; the
  selftest's tamper bundle, a program outside the subset, is a thread
  program now (`thread_spawned_with_a_number_capture`). `elab_chan`
  (formal/C/ElabWitness.lean) builds `chan_int_sent_and_received`'s term in the
  kernel, a library type's `d` line in its IR.
- **Parity** (`tools/ncore/elab_parity.sh`, 7 new fixtures in
  `tools/ncore/elab/`, `chan_*`: a channel of `Vec`s, a receive that does
  not wait on an empty channel, a channel lent to a sender, one made by a
  function and handed back, a share sent on, sends and receives in loops,
  and one the checker refuses: a `Vec` pushed after it was sent): of 4600
  programs nurlc makes a core IR of 4391. tolean.nu translates 320 of
  those, and `elabIR` answers a term for 254 (the 58 certify programs, the
  91 fixtures, 105 hole probes; 243 at step 8, none of them lost), every
  one exactly tolean.nu's term (each also by `decide +kernel`). It answers
  `none` for the other 4137, and a term for no program tolean.nu refuses;
  the same on the words as on every line for all 4391.
- **The selftest's program outside the subset** is its own now,
  `packages/nurl-cert/tests/outside_elab.nu` (a `Vec` of `String`s: the
  checker accepts it, `elabIR` refuses it): its tamper checks edit an A2
  bundle's claims, and every A2 certify program is in the subset.
- **Cost** (certify over the 62 certify programs, best of 3 alternated
  runs, against step 8's tip; peak RSS of certify's process tree, the
  lower of 2 runs; both `formal/` trees built from scratch: one built up
  incrementally takes ≈ 30 MB less on `import C.Cert`, with the same
  `.olean` sizes, which the first run here mistook for this step's):
  - 76.5 s against 76.8 s (−0.3 %): the 3 channel programs +1.86 s, +0.47
    to +0.75 s each, their Elab.lean part; the other 59 −2.09 s, 35 ms
    each: Lean starts without `lake env`.
  - **Lean without `lake`.** Certify and verify ran `lake env lean`; they
    run `env LEAN_PATH=<formal>/.lake/build/lib/lean lean --json …` inside
    `formal/` now, the same path, ≈ 45 ms less a run. elan's `lean`, run
    inside `formal/`, picks `formal/`'s toolchain as its `lake` did; an
    inherited `LEAN_PATH` is replaced. `--lake` is `--lean` (a breaking
    change of nurl-cert 0.4.0's command line, in its changelog).
  - The channel programs' Elab.lean part is dear because
    `stdlib/std/channel.nu` brings ≈ 56 `ty` lines, each pass of `elabIR`
    over them costing the kernel. `dOnlyOf` reads them in one pass, no
    accumulator: a fold whose accumulator is read twice a step cost the
    kernel ≈ 3× as much.
  - Peak RSS: the largest 2513 against 2618 MiB, the sum −12.8 %: `lake`
    no longer waits in the process tree while Lean runs; the channel
    programs −39 to −57 MiB each.
  - AGORA-1029 as a whole (each step against the one before): certify time
    −0.9 % (step 6), ≈ 0 (step 7), +0.7 % (step 8), −0.3 % (step 9); the
    sum of the peaks −1.1 %, +0.2 %, +0.03 %, −12.8 %.

## Route (b), step 10: threads (AGORA-1029)

- `elabIR3` (formal/C/Elab.lean) covers the translator's **programs that
  spawn** (`thread_spawn_owned` in a function of the program's own), A3's
  (`C.certOK3B P spawns entry 1`): the program, its spawn wrappers, and the
  entry, `elabIR3 ir = some (P, spawns, entry)` (`elabIs3_sound`).
  `elabIR`, A2's, answers none for such a program, so no A2 bundle's term
  changes. The constructors it builds beyond step 9's are `.getl` (Rhs)
  and the class `.send` (Cross). They are tolean.nu's rules (`__spawn_scan`,
  `__intrinsic_`, `__vlean`, `__lean_ty` and `__emit` in threaded mode):
  - **The spawn scan** (`spawnsGo`, `chainOf`): each spawn's operand
    followed back through its `let y use vX` copies to the closure literal
    that made it; the chain's bindings are the closure values the spawn
    takes, the literal's code a spawned code (`spawned`, in the order first
    met). A chain given another value, or one that ends elsewhere, adds
    nothing (that spawn is then not translated).
  - **A spawned closure** is of class `send`: its chain's bindings are of
    type `.fn [σ] .send` (`vlOf`), `σ` an interface of its own (the
    `send:` key, `__clo_index_send`; `cloScan3` places it after the
    function's own closure types, where the translator meets it), whose
    first parameter is `.fn [σ] .send`. Its code holds nothing by name, and
    may hold a channel's share by value (`capTyS`).
  - **A spawn** (`thread_spawn_owned`) is a call of the code's wrapper; the
    closure moves to it, and the result is the ok variant around a handle:
    `.letcall tt W [c] (.letv u (.expr (.lit 0)) (.letv x (.inr E u) …))`.
    A join (`thread_join`) reads the handle and answers a number.
  - **A result** `{ i1, T, E }` is `.sum E T` (the error the first variant);
    its match is an option's, its error `payload v F 0` is `.getl`, its
    literal refused. A thread's handle `%Thread` and its error `%ThreadErr`
    (an enum of numbers, `scalarEnumB`) are numbers.
  - **One wrapper per spawned code**, after the interfaces: it takes the
    closure over (`sink`, of class `send`) and calls it; `spawns` lists the
    wrappers. Its interface is the one every translated spawn of the code
    names (`wsigOf`, each spawn recorded in the state as it is translated):
    a code spawned at two closure types, or none translated (a spawn after
    a `ret`), is refused, as the translator refuses it.
- **Fail closed.** Each check the translator makes is made too: a spawned
  closure used again after its spawn, or a spawn repeated by a loop open
  between the literal and the spawn (`spawnUsesOk`), passed on or read in
  any other way; a spawned closure capturing anything by name; a
  `%ThreadErr` whose variants carry more than numbers; a result's literal.
  Each has a kernel witness of its refusal beside its well-formed
  neighbour (formal/C/ElabWitness.lean, "step 10"). Stricter: every word of every
  line is read for a use of the chain (the translator reads the operands);
  a function's spawned closures of two closure types; a result or a
  thread's handle inside another type (the translator nests them).
- **The certificate.** A threaded bundle's `Elab.lean` states
  `C.Elab.elabIR3 ir = some (P, spawns, entry)` (`cert_elab_lean`, the
  program's `threads`), checked by the kernel as A2's are; `verify` writes
  it again from Program.core and compares.
- **The skip before Lean.** `ELAB_CTORS` takes `.getl .send`; it is still
  read off `elabIR`'s and `elabIR3`'s codomain, so it stays exact.
- **Which programs.** Every one of the 62 certify programs is in the
  subset now (58 at step 9): the 4 thread programs. The 2 the checker
  accepts get Elab.lean, 36 bundles in all (the selftest requires exactly
  these 36, and that no accepted certify program keeps the translator's
  term). `elab_thread` (formal/C/ElabWitness.lean) builds
  `thread_spawned_with_a_number_capture`'s term in the kernel.
- **Parity** (`tools/ncore/elab_parity.sh`, 5 new fixtures in
  `tools/ncore/elab/`, `thread_*`: two closure codes spawned and joined (two
  wrappers), a spawn inside a function of the program's, a result matched
  with its error arm first, a String sent on a channel share a spawned
  closure owns, a spawned closure owning a `Vec` it captured): of 4605
  programs nurlc makes a core IR of 4396. tolean.nu translates 325 of
  those, and `elabIR` or `elabIR3` answers a term for 263 (the 62 certify
  programs, the 96 fixtures, 105 hole probes; 254 at step 9, none of them
  lost), every one exactly tolean.nu's term, spawns included (each also by
  `decide +kernel`). It answers `none` for the other 4133, and a term for
  no program tolean.nu refuses; the same on the words as on every line for
  all 4396 (the runner compares `elabIR3` too).
- **The axioms.** A first version counted the result split's bracket depth
  in an `Int`, whose arithmetic brought `Classical.choice` into every proof
  that reads a type, `Cert.elab` included (the selftest pins `Cert.elab` to
  `propext` and `Quot.sound`, and caught it). The depth is two numbers now,
  brackets opened and closed; `Cert.elab` rests on `propext` and
  `Quot.sound` again.
- **One pass over the top lines.** `dOnlyOf` makes `topOk`'s check of each
  line in the same pass (`dOnlyOf_topOk`: it refuses every program `topOk`
  refuses), so `elabLT` reads them once.
- **Cost** (certify over the 62 certify programs, best of 3 alternated
  runs, against step 9's tip; peak RSS of certify's process tree, the
  lower of 2 runs):
  - 80.9 s against 76.5 s (+5.7 %): the 4 thread programs +4.06 s, +0.85
    to +1.41 s each, their Elab.lean part; the other 58 the same (+0.34 s
    in all, within noise).
  - A thread program's Elab.lean part is ≈ 1 s of kernel time, twice a
    channel program's: `stdlib/std/thread.nu`'s ≈ 62 `ty` lines take ≈ 0.2 s
    of it (the IR with them filtered out: 0.83 s against 1.04 s); the rest
    is spread (`set_option diagnostics true`: `List.rec`, `Bool.rec`,
    `decide` at the top; no one definition dominates). Repeated reads are
    not it: the kernel caches them (ten traversals of every function's
    variables cost what one does, ≈ 40 ms), so the cost is the number of
    distinct reductions `elabIR` makes. (A first reading of the
    diagnostics, that the kernel reduced the `v` lines again on every
    read, was wrong; step 11 corrects it.)
  - Peak RSS: the largest 2487 against 2513 MiB; a thread program +18 to
    +70 MiB.
  - AGORA-1029 as a whole (each step against the one before): certify time
    −0.9 % (step 6), ≈ 0 (step 7), +0.7 % (step 8), −0.3 % (step 9),
    +5.7 % (step 10), for every certify bundle's term the kernel's; the
    sum of the peaks −1.1 %, +0.2 %, +0.03 %, −12.8 % (step 9, `lake`
    out of the process tree).

## Route (b), step 11: the ledger rows (AGORA-1029)

- A bundle with Elab.lean no longer has the `translation` row. In its
  place are `core-ir-words` (nurlc's core IR and its split into words,
  `words.nu`; verify makes the words again from Program.core) and one row
  per encoding of the table above that the term uses, each with its design
  note: `enc-numbers` (always), `enc-raw-text`, `enc-shapes`,
  `enc-destructors`, `enc-closures`, `enc-threads`, `enc-channels`,
  `enc-cells` (AGORA-1187), `enc-summaries` (`__ct_enc_row`, packages/nurl-cert/src/certify.nu).
  Each claim's premises name the same rows.
- Which rows: certify and verify read them off Program.lean's constructors
  (`cert_enc_ids`, claims.nu), generously: a row may be named where its
  encoding does not apply, never left out where it does (raw text on any
  `.slice .view .new`; the summaries on any `.sink .inout .borrow .sat
  .edit`; elabIR's results lend nothing). Verify writes the ledger and the
  premises again from the same reading and compares them.
- A bundle without Elab.lean keeps the translator's `translation` row. A
  bundle downgraded honestly (Elab.lean removed, its hash dropped, the
  kernel's rows the translator's row again, in the ledger and in the
  premises) verifies as the weaker bundle; with the kernel's rows kept,
  its ledger and its premises fail.

## The runtime's read-only calls (AGORA-1059)

- The subset's library calls gain the runtime's calls that only read.
  Before, `nurl_print` and its neighbours were known to the stub
  classifier alone (`stubExtraNonThru`), so a function that printed
  without a newline was outside the subset. Each is now the reads it
  makes, in the translator (`__intrinsic_`: `__rt_text_out`,
  `__rt_num_out`, `__rt_text_cmp`) and in `C.Elab.intrP` (`textOutP`,
  `numOutP`, `textCmpB`), rule for rule:
  - `nurl_print`, `nurl_eprint`, `nurl_eprintln`: as `nurl_println`, the
    read of the text (a view's length, an owner's);
  - `nurl_print_int`, `nurl_eprint_int`, `nurl_eprintln_int`: as
    `nurl_println_int`, the read of a number;
  - `nurl_str_eq`, `nurl_str_cmp`, `nurl_str_starts`, `nurl_str_ends`,
    `nurl_str_find` (two texts) and `nurl_str_to_int` (one): each text
    argument's read, the first innermost (`readsWrap`), and the answer a
    number the model does not track (`.expr .any`, AGORA-1030), so both
    arms of a test on it are checked;
  - `nurl_free_count`, `nurl_alloc_count`: such a number;
  - `nurl_str_int`: the number's read, then a fresh buffer (`.new .int`);
    `nurl_str_cat3` and `nurl_str_cat4` as `nurl_str_cat`; `nurl_strdup`
    as `string_from`.
- **The library boundary.** Each has a row in `B.summaryTable`, `assumed`
  (the C runtime, or the library's wrapper over libc's `strcmp`,
  `strncmp`, `strstr`, `atoll`), with its A2 form. `stubExtraNonThru` is
  gone: every name the stub classifier takes is an intrinsic
  (`stubNonThruB`), and `formal/Check.lean` now also proves that every
  row of the table names an intrinsic, so the table holds no stale row.
- **A program's own function named like a library call.** A program that
  does not import the library's module may define its own `string_len`
  or `nurl_str_eq`. The translator made the library's construct of a call
  by its name alone, so such a call was read as the library's (fail open,
  on the translator's path only: `elabIR` refuses such a program whole).
  The translator now refuses such a program whole too (`__emit`,
  `__lib_call_name`: `a function of the program named like the library
  call …`), called or not. The view a library call's result is and a
  spawn are told by the callee's name as well (`__view_vars`,
  `__spawn_scan`), so no function of the program may bear one; calling
  the program's function at the call alone would have left those two
  reading it as the library's.
- **Fail closed.** A call of one with another operand count, or a
  comparison handed a number where it reads text, is no construct
  (`unsupported`; `elabIR`: `none`), as before for `nurl_println`.
- **Cost: the library's names by family.** With more names in one list,
  every call's test grew (the first version of this change measured
  +0.8 % CPU and +1.0 % peak RSS over the 62 certify programs). The names
  are now kept by family, the first four bytes of the name as the number
  they are in a word (`intrinsicFam`: `vec_`, `nurl`, `stri`, `slic`,
  `chan`, `Chan`, `thre`). `intrinsicName` asks for the family by one
  remainder and at most seven comparisons of numbers and reads a word's
  bytes only against that family's names; `intrP` dispatches the same way
  to one function per family (`intrVecP`, `intrNurlP`, `intrStringP`,
  `intrSliceP`, `intrChanP`, `intrShareP`, `intrThreadP`). A call of a
  function of the program's own reads no byte, and a call's test no
  longer grows with the other families' names, which is what the next
  library calls need too. `intrinsicName_eq` proves the family test is the
  test of the bytes against every name, for every word (`prefixN_lo4`:
  four bytes a word starts with are its low 32 bits). Against main
  04964dbe3, per-program alternated runs, the minimum of 5: certify takes
  1.1 % less CPU time and 1.3 % less wall time over the 62 certify
  programs both trees have, and the sum of the peak RSS is 0.4 % lower.
- **Witness.** `formal/C/ElabWitness.lean`'s conditional witness named
  `nurl_print` as its construct outside the subset; it now uses raw text
  assigned from another binding (`= x a`), which is.

## The host's canvas and audio calls (AGORA-1187)

- The canvas and audio programs of `examples/` were certified only
  conditionally: their `main` called `canvas_open`, `canvas_sleep`,
  `canvas_present` and the audio reads, which are library functions with
  no construct, so `main` was assumed and every other function only
  `conditional`. These calls are now constructs, in the translator
  (`__intrinsic_`: `__host_num`, `__host_vec_read`) and in `C.Elab.intrP`
  (`intrHostP`: `hostNumB`, `numReadsS`, `textOutP`), rule for rule:
  - `canvas_sleep`, `canvas_should_close`, `canvas_close`,
    `canvas_mouse_x`, `canvas_mouse_y`, `canvas_mouse_btn`, `audio_level`,
    `audio_bin`, `audio_bin_count`, `audio_peak_bin`, `audio_centroid`,
    `audio_freq_of`, `audio_sample_rate`, `audio_is_silent`,
    `audio_ready`, `audio_out_open`: numbers in, a number or nothing out.
    Each is the read of each number it is handed, in order (a literal:
    nothing), then a number the model does not track (`.expr .any`);
  - `canvas_open`: its two numbers read, then a panic or nothing
    (`.ite .any .skip .panic`: the window cannot be opened, before anything
    changes), then a fresh `Vec` of numbers (`.new .int`, whose elements
    A2.NewEls leaves free);
  - `canvas_present`, `audio_out_push`: as `nurl_println`, the read of the
    `Vec` lent for the call (its length). The host reads the buffer during
    the call and keeps nothing (`stdlib/ext/canvas.nu`, `audio_out.nu`).
- **The library boundary.** Each has a row in `B.summaryTable`,
  `assumed` (the hosts: the canvas's is SDL2 natively and the playground's
  `<canvas>` in wasm; the audio calls' is the playground's Web Audio, wasm
  only), with its A2 form;
  `formal/Check.lean` keeps the table and the names one list.
- **Fail closed.** A call of one with another operand count is no
  construct (`unsupported`; `elabIR`: `none`).
- **Cost.** Two families, `canv` and `audi` (`intrinsicFam`): a call of
  another name pays two more comparisons of numbers and reads no byte of
  these names.

## Code the binary runs that no statement of the core IR shows (AGORA-1068)

The term's entry is a call of `main` from the empty store, and a function
is in the term because a statement of the core IR calls it. The compiler
also has the binary run code where the IR has no statement. For each kind,
either the core IR says it in a record the translator and `C.Elab.elabIR`
both read, or the program is refused; none is passed over. This is the
list. A new kind of generated call belongs here with its test before it
ships.

| what the binary runs | where the core IR says it | the certificate | held by |
|---|---|---|---|
| a module global's initialiser, before `main` (`: ( Channel i ) g ( make )`, `emit_global_inits`) | an `init <global> <function> <type>` record, in the order they run | refused: "the global g is set at start by make, which runs before main" (`__emit`; `C.Elab.topLineOk`). A3.6's `make` / `Rhs.glob` are where the start sequence becomes the term's | nurl-cert_test 3i (init); `C/ElabWitness.lean` (an `init` line beside `irRet`) |
| a `% Drop` type's destructor, where a value of the type is released | the type's `ty` line (its drop flag, `d`) and the IR's drops; the destructor is the function `drop__T` | the term's destructor type (`Ty.dtor`), its body a frame at each release (step 8, `enc-destructors`); a type whose destructor the term cannot hold is refused ("with a destructor A2's translation does not see") | nurl-cert_test 1 (the certify programs with a destructor), 3e (a print in a destructor is in N.cap) |
| a handle type's drop hook `X_drop` that does something, where a value of the type is released | the `ty` line's drop flag (`d`), with no `drop__X` of the program's | a function with a value of the type is not translated: "type %X, with a destructor A2's translation does not see" (`__dtor_of`; `C.Elab.dOnlyOf`) | nurl-cert_test 3i (drophook) |
| a handle type's copy, share, trace and thread-crossing hooks (`X_clone`, `X_share`, `X_trace`, `X_sendck`), where the compiler copies, traces or sends a value | the type's `ty` line: `k` in its flags, which nurlc sets from the predicate it calls the hook by (`__core_own_hooked`: a handle whose hook is in a file that is not the standard library's) | a function with a value of the type is not translated: "type %X, a handle of the program's own: a hook of it (copy, share, trace or crossing) runs where the core IR shows no call" (`__dtor_of`; `C.Elab.dName`, with `C.Elab.kName` for one that also had a destructor). The hooks take the type, so they have no stub: the program is `unsupported` | nurl-cert_test 3i (hook); `C/ElabWitness.lean` (the `k` examples beside `irDW`) |
| a closure's body, from a call through the closure value or from the thread a spawn starts | the `closure <function> …` literal and the `callind` or `thread_spawn_owned` call | the closure's code is a function of the term; a spawn is A3's spawn of a wrapper that calls it (steps 6 and 10, `enc-closures`, `enc-threads`). N.cap's list is closed under every closure literal's code (`C.capsOKB`) | nurl-cert_test 3d, 3e (a print behind a closure and in a thread) |
| a `dyn` method's implementation | a `virt <callee> <impl>…` record | a function that makes such a call is outside the subset (unsupported, or an assumed stub); N.cap's classes follow the `virt` record to every implementation | nurl-cert_test 3e |
| the body of an `unsafe` function of the program's own | the `fn` line's flags, bit 0 | never translated: an assumed stub of a conditional certificate, its `unsafe-<n>` row a premise of every claim (`__fn_lean_safe`; `C.Elab.unsafeOk`) | nurl-cert_test 3i (peek; its premise taken off; its row and premises taken off together) |
| the runtime's own start and exit (`nurl_init`, the C runtime's `main`, `atexit`) | nothing: it is not the program's code | trusted: the ledger's `c-runtime` and `os` rows | — |

The flags are read as a number of the program's own functions only
(`C.Elab.fnUnsafe`; flags that are no number refuse the program, where the
translator's reader reads 0: stricter). A library function's say nothing
the term asks, so `words.nu` still leaves it out of the words by its
parameter count and `v` lines alone (nurl-cert_test 2d).

**Cost.** The first version of this change found hooks by the functions'
names and read every header's flags, and the kernel paid for both: on a
thread program's `Cert.elab`, 112,094 kernel reductions before the change
became 112,372. Three things brought it under: the flags are read where
asked (`0`, nearly every function's, by one comparison); the hook is the
compiler's to state, on the `ty` line, so no name is read; and `readFns`
gathers an open function's lines in two lists and makes its record once,
at its `endfn`, where it rebuilt the record at every line. Now 111,804
(−0.26 %). A `ty` line's `d` and `k` are found in one pass of number
comparisons (`dkB`).

**What changed for existing bundles.** A program with an `unsafe`
function used to be `proved` where the function's body happened to be in
the subset; it is now a conditional certificate. A program with a global
set at start by a function, or with a handle's copy hook, is
`unsupported`. Each was a claim about a term that left out code the binary
runs. The M claims' premises gain the `unsafe-<n>` rows, which the ledger
already said they back.

## Next

**`elab` in Lean (route b)**, in formal/C/Elab.lean: the translator's
rules over words. Done: the claims rest on `elabIR` for the subset of
numbers (steps 2 and 3), buffers of numbers (step 4), views, slices,
`foreach` and changes through a borrow (step 5), closures (step 6),
structs and options (step 7), destructor frames (step 8), channels
(step 9) and threads (step 10, `elabIR3`): every certify program; and
`verify` checks the words against `Program.core`. A bundle with Elab.lean
rests on `core-ir-words` and the per-encoding rows, not on `translation`
(step 11). Kernel time is measured on the corpus (each step's "Cost"), and
`elab`'s parity with the NURL translator is shown over the sweep
(`tools/ncore/elab_parity.sh`, in CI). Then:
- the encodings proved against a semantics of the core IR, row by row
  (the full answer; phase D needs it too);
- the rows that read nurlc's own summaries (`enc-summaries`) removed by
  the engine computing them (AGORA-877);
- `elabIR`'s kernel cost (0.2–0.3 s a small bundle, ≈ 1 s a thread
  program's, step 10): fewer distinct reductions, since repeated ones are
  cached (fewer passes over the IR, cheaper tests of a word).

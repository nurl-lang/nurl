# The translation and how it is trusted

A certificate ([`CERTIFICATE.md`](CERTIFICATE.md)) proves its claims about a
term `P` of `formal/A2`'s calculus. Something makes `P` from the core IR
nurlc prints (`nurlc --emit-core`, [`CORE_IR.md`](CORE_IR.md)): if it
mistranslated, the theorems would be true of a program nobody runs. This
document says how that step is checked, what of it stays trusted, how each
part of the core IR is read as the calculus (the encodings), and which code
the binary runs that no statement of the core IR shows.

## Two builders of the term, one checked by the kernel

```mermaid
flowchart LR
  CORE["Program.core"] --> TOLEAN["tolean.nu (untrusted)"]
  TOLEAN --> PL["Program.lean: P, entry"]
  CORE --> WORDS["words.nu: def ir : C.Elab.IR"]
  WORDS --> ELAB["C.Elab.elabIR, run by the kernel"]
  ELAB --> EQ["Cert.elab: elabIR ir = some (P, entry)"]
  PL --> EQ
  PL --> CLAIMS["Claims.lean: the claims about P"]
```

- The translator (`packages/nurl-cert/src/tolean.nu`) makes `Program.lean`
  for every program it covers. On its own it is a trusted step, the
  bundle's `translation` ledger row; `verify --rebuild` re-runs it, but
  nothing checks that it is right.
- `C.Elab.elabIR` (`formal/C/Elab.lean`) is the same step as Lean
  definitions over the core IR's words. For a program in its subset the
  bundle's `Elab.lean` proves, by `decide +kernel`, that `elabIR` of the
  words is exactly `Program.lean`'s term (`Cert.elab`, through
  `C.Elab.elabIs_sound`). What the kernel evaluates is a second form of
  `elabIR` that `formal/K/` writes for it, proved equal to the first
  (`K.elabIs_eq`; [`CERTIFICATE.md`](CERTIFICATE.md)). The claims are then about the term the kernel
  built from Program.core, and the translator is out of the trusted path.
  Threads use `C.Elab.elabIR3`, conditional certificates
  `C.Elab.elabIRCond` and `C.Elab.elabIR3Cond`, which build the stubs from
  the assumed functions' records and read none of their statements.
  A term that says which lent parameters its functions change in place
  (`Fn.thru`, AGORA-1316) uses `C.Elab.elabIRMarked`: the term the words
  build, with those marks (`C.Elab.marksOf P`) put on it by `C.Elab.markFn`.
  The translator infers the marks (`packages/nurl-cert/src/marks.nu`), and
  nothing trusts them. A mark is taken only on a parameter the summary says
  the function changes in place, and both ways the callee gets the caller's
  handle; it says how the checker types the change, and a wrong one is
  refused.

What stays trusted with Elab.lean is what the ledger names in place of
`translation`:

- `core-ir-words`: that the core IR is the source's program
  (`nurlc --emit-core`), and the split of Program.core into words
  (`words.nu`), which makes no choice and which `verify` repeats from the
  hashed Program.core, byte for byte;
- one `enc-…` row per encoding the term uses: how a part of the core IR is
  read as the calculus. The encodings are `elabIR`'s definitions, which the
  kernel runs, but no theorem relates them to a meaning of the core IR,
  which has no semantics of its own. The table below argues each.

### The words

`nurl-cert words prog.core` prints the core IR as `def ir : C.Elab.IR`: one
list per line, each line its words. A header line (`fn`, `v`, `ty`, `sum`)
is split at its tabs (a name or a type may hold spaces or be empty), a
statement at spaces and tabs; blank lines are dropped. Each word is a
number: `nat_lit 0x1`, then the word's bytes from its last to its first,
two hex digits each, so 256^k + Σ bᵢ·256^i for its k bytes.
`C.Elab.wordOf` reads it back into the bytes (`C.Elab.wordOf_encB`, for
every list of bytes): there is no escaping, and the file is ASCII. A core
IR with a NUL byte has no words, and its bundle no Elab.lean.

Elab.lean has the same list written with names for lines of one to eight
words and for 32 lines (`K.l3 a b c` is `[a, b, c]`, `K.b32`:
`formal/K/Words.lean`), 32 lines a definition: with a pair of brackets and a
type for every word, Lean spent as long on the list as on its numbers.

The words leave out lines `elabIR` provably does not read, so that it
answers the same on the words as on every line:

- a library function (its file starts with `stdlib/`) whole, when Lean's
  reader (`C.Elab.readFns`) would accept its records; otherwise its `fn`,
  `v` and `endfn` lines are printed and the reader refuses the words as it
  refuses the whole IR. `elabIR` drops library functions by the same test
  before it reads anything of them but those records;
- except, in a conditional certificate, a library function a function of
  the program calls: the term takes it in as a stub, so its records are
  printed and its body is not; and, where the term reads library bodies
  (a term with nothing assumed), a library function taken in whose flags do
  not say raw memory is printed whole;
- a `sum` line outside every function whose name is none of the words of
  the other lines kept;
- a `prim` line outside every function (a runtime call's signature, which
  `elabIR` does not read);
- a `ty` line outside every function, of a type named `%…` or `{ … }`, that
  no printed line could name;
- a `line` statement inside a function.

`tools/ncore/elab_parity.sh` runs `elabIR` on the words and on every line
of each core IR of its corpus and requires the same answer;
`packages/nurl-cert/tests/translate_test.sh` checks the words against an
independent reading of these rules, and the selftest
(`packages/nurl-cert/tests/nurl-cert_test.sh`, sections 2c to 2e) checks
that every word decodes to its bytes and what the words leave out, core IRs
the reader refuses included.

### The subset

`elabIR` covers:

- numbers, and every number the IR does not track as `.any`;
- buffers of numbers: raw text, `String`s and `Vec`s of numbers; views:
  slices of `Vec`s of numbers, raw text viewed by `string_data`, `Vec`s of
  raw strings; `foreach` over a `Vec` of numbers; the changes of a `Vec`
  through a borrow (`vec_clear`, `vec_truncate`, `vec_reserve`,
  `vec_shrink_to_fit`, `string_push_str`) and a number stored at an index
  (`vec_set`, `vec_put`); stores to scalar globals;
- the runtime's calls that only read (`nurl_print` and the other printers,
  `nurl_str_eq`, `nurl_str_cmp`, `nurl_str_starts`, `nurl_str_ends`,
  `nurl_str_find`, `nurl_str_to_int`, `nurl_free_count`,
  `nurl_alloc_count`), `nurl_str_int`, `nurl_str_cat3`, `nurl_str_cat4`
  and `nurl_strdup`, and the host's canvas and audio calls, each as the
  reads it makes and a result the model does not track; each has a row in
  `B.summaryTable`;
- closures over numbers and buffers of numbers, their literals and calls
  through them;
- options and structs of those types, their literals, a struct's fields
  read through its pairs, an option's match;
- structs with a `% Drop` of the program's own whose fields are of those
  types (raw text in a field a view), each value bound by a destructor
  frame (`.letd`) in a function's body and not handed back, assigned,
  returned by a call, given to a `sink` or `inout` parameter or held in
  another value;
- channels of numbers, `String`s and `Vec`s of numbers;
- threads: spawned closures holding those by value, their spawns, joins
  and results;
- conditional certificates, with stubs at the assumed functions.

`formal/C/Elab.lean` is the definition. `elabIR` makes every check the
translator makes on these forms, and where the translator takes more it
refuses (stricter, never laxer); `formal/C/ElabWitness.lean` holds a
kernel witness of each refusal beside its well-formed neighbour. A call of
one of these library functions with another operand count, or with a
number where it reads text, is no construct (`unsupported`; `elabIR`
answers `none`). A program whose own function is named like a library call
`elabIR` makes a construct of is refused whole, by the translator too.

**When certify asks Lean.** certify writes Elab.lean for a translated term
that `elabIR` could build at all. A term holding a constructor `elabIR`
never builds (the list `ELAB_CTORS` in `packages/nurl-cert/src/claims.nu`,
read off `formal/C/Elab.lean`) cannot equal its term, nor can one that
holds `.callc`, `.pack` or `.callcE` (`ELAB_CLO_CTORS`) but no `.fn`, so
for it Lean is not asked; the skip is exact. For every other term Lean
decides. The selftest requires every accepted program of
`tools/ncore/certify/` to have Elab.lean, so a stale constructor list fails
CI rather than silently dropping the stronger bundle.

**Parity with the translator.** `tools/ncore/elab_parity.sh` (CI,
`certify.yml`) compares `elabIR`'s term with `nurl-cert translate`'s over
every certify program, every hole probe and the programs of
`tools/ncore/elab/`: `elabIR` answers a term exactly where it is the
translator's, and none for a program the translator refuses. It is a test,
not a proof.

## The encodings

Each row is a choice the translator (and, inside its subset, `elabIR`)
makes in reading the core IR as the calculus, and could let a program
nurlc must reject through if it were made wrongly. The column "argued by"
says what holds it.

| encoding (tolean.nu) | what it says | argued by |
|---|---|---|
| scalars → `.int`; an untracked number (`c`) → `Expr.any`; a computation over tracked operands `e` → `(.add .any (.lt e (.lit 0)))`, any number with `e` still read | a number's value is no part of the memory model, and the model's runs must include the program's whatever its numbers | A2's `Ty.int` and `Eval.any`; `C.ite_any_both` shows both arms are runs |
| a raw string bound from a fresh string, or from a literal by a mutable binding (nurlc's `nurl_strdup` copy) → `(.vec .int)`; bound from a literal by an immutable binding → the literal's static text, `.slit` (a `(.slice .int)` view that nothing owns or frees, as nurlc binds the constant); held in a value → `(.slice .int)`; a raw-text parameter the function borrows (neither `sink` nor `inout`, not changed through its handle) → `(.inp, (.slice .int))`, its caller handing it a view (of its own, of an owner's text, or a literal's static text); raw text held as a view handed to a `sink` parameter → a buffer of the call's own, made after a read of the view (nurlc's `__nurl_sinkstr` copy) | owned text vs a view (MEMORY.md §1, §2.13) | ledger row: which text is owned and which is a view is read from the IR's shapes (the binding, the call that made the text), not from a flag the IR carries |
| options → `sum int t` (not an option of raw text, `{ i1, i8* }`: a raw string held in a value is a view); structs → nested `prod`, one field = the field | layout-free shapes | shapes only, no ownership choice |
| results `!T E` (`{ i1, T, E }`) → `sum E T`, the error (`F`) the first variant; a match's payloads `.getr` / `.getl`; an enum whose variants carry only numbers and that has no destructor (`IoErr`, `NetErr`, `ThreadErr`) → `.int`, its tag; a result's literal → `.inr E x` (`T x`) or `.inl e T` (`F e`), each with its payload, read by the result's type first (with an integer `E` it would read like an option's, whose None has no payload); a variant literal of an enum of numbers → `.expr .any`; a result holding raw text is not translated (`i8*`, a view, as in a struct field) | layout-free shapes; an enum of numbers holds no memory | shapes only, no ownership choice; kernel witnesses, `formal/C/ResultWitness.lean`: the match typed, a payload's view read after the result moved refused; `C.Elab.elab_res` (`C.ElabWitness`): the kernel's term for both literals |
| destructor types → `.dtor f u`, a one-field struct padded with an int | `% Drop` runs `f` at the end of every value | A2's destructor frames and their theorems |
| closures → `.fn [σ] .any`; captures by name vs in the environment (`CORE_VF_ENVOWN`, or a binding of the function's own that every literal moves in: never raw text, whose pointer codegen copies), mode `inp` / `(.inout .drop)` / `(.inout .replace)` (the code gives the capture a new value); a raw-text argument of the type is lent text, the interface's `.inp` view, and a call through the closure hands it a literal's static text, a view, or a view of owned text; a raw-text result is a view of what the receiver and its raw-text arguments view, which the caller copies into owned text as nurlc's `__nurl_ownstr` does; an interface whose type has a code that changes elements through a borrow, or calls one that may, has a body (never run) that changes an empty buffer of its own through a borrow, so it is a through-changing function (`ThruFn`) as the code is, which `Implements` asks (tolean's `__thr_scan`, C.Elab's `thruIfaces`) | a capture by name is a dependency on the binding (MEMORY.md §2.11) | ledger row (the mode choice is precision, the code is checked against it, but by-name vs by-value is meaning) |
| a closure whose code gives a binding it captures by name a new value, in a function that does nothing with it but call it (tolean's `__direct_vals`, C.Elab's `directVals`) → no package: its variable holds the environment, and a call of it is a `letcall` of its code on the environment, the arguments and the bindings the literal captures by name | what `Step.callc` runs for a package of that code, environment and captures; each of the closure's variables is given a value once and named by nothing but those calls and the copies between them, so the code called is the literal's | ledger row |
| a value holding a closure (a struct field, an enum payload, a Vec element of closure type) → `.fn [σ] .any` inside it, in a function that copies no closure into or out of a value: no `agg` with a closure operand but a literal that captures nothing, no field store of one, no read of one out of a value (a path, a payload), no Vec store of one (tolean's `__clo_copy_site`, `g_tl_cloval`); any other function with such a type is not translated (`__no_clo`) | nurlc copies a closure stored into or read out of a value (`mem_clo_into_store`, `nurl_closure_own_copy` / `nurl_closure_adopt`), a copy the core IR does not show; with no such site the value's closures are the packages the function was handed or made, moved, lent or dropped as A2 moves, lends or drops them | ledger row: the copy sites are read from the IR's lines and nurlc's engine's rule (a closure stored into a value is the value's own copy); `C.Elab` leaves such types out (stricter) |
| a spawned closure → an interface of class `.send`; the spawn → A3's spawn-only `letcall` of a wrapper `[(.sink, .fn [m] .send)] → .int` that calls it; the join → a read; `Thread` / `ThreadErr` → `.int`; `!T E` → `sum E T` | a spawn moves the closure to a new thread; its captures are held by value (no view, no name, no destructor value); `thread_spawn_owned` always succeeds | ledger row: the spawn's failure path is outside the model; the closure is moved, where nurlc copies its environment (a reuse after the spawn is unsupported, not refused) |
| a value clone (`nurl_strdup`) of a struct, or of a `Vec` of other than numbers (gen_ret's `mem_emit_cloneif`) → a deep copy (`__deep_copy`, C.Elab's `deepCopy`): a number read, a `Vec` copied element by element, a struct part by part through `.fst` / `.snd` lends, then `.pair`; a closure type's struct result → an interface whose never-run body makes a fresh one (`__made_let`) | nurlc copies on the runs the result was lent and hands the value over on the rest; the deep copy is the IR's `nurl_strdup` read as the copy it names, an owned value either way | ledger row (C.Elab mirrors it) |
| a closure type in a cell's payload (`Shared T`) → `.fn [σ] .send` (the type's `send` interface); a closure parameter of a standard-library function whose body calls no closure (no `callind`), and each closure value a call hands it (through its `use` copies back to its literal), → `.fn [σ] .send` (`__cell_scan`); a temporary closure literal handed to a `sink` parameter → moved (gen_call's `__clo_sink`); a capture of a library handle's share → its `cell` type (`__cap_ty`) | a library function that calls no closure only keeps or hands on what it is handed; what a cell keeps holds no view and nothing by name (`Cross.Fits`, checked at the pack) | ledger row (the library's keeping is its own; the class is checked where the literal is made) |
| channels → `lk (prod (vec A) int)`; `Channel_share` → `lockClone`; a channel bound from another binding → a move | A3.4's channel; one owner per handle (nurlc) | A2's `Ty.ChanOf` |
| the standard library's `Shared T` (`%Shared__T`, stdlib/core/rcbox.nu: base `Shared`, one argument, a library drop) → `cell T`, A3.5's cell share; a payload not built of numbers, buffers, pairs, sums, lock and cell shares (a view, a closure, a destructor value: no cell's `Ty.ok`) is left untranslated, "a payload a cell may not hold" (tolean's `__cell_pay_ok`); a type nurlc marks `s` (a library handle's state that holds nothing of the program's own: `Response`, `Regex`, the `( Shared T )` inside each) → `.cell .int`, or, where it also marks `t` (two threads may use the shares at once: `Mutex`, `Locked T`, `Arc T`, `Atomic`), a lock block's share `.lk .int`, a type that synchronises itself (AGORA-1639); its payload not translated (`__lib_state`, `__lib_share_ty`, `C.Elab.libShareTy`) | every copy of the handle is one state, the counted block, which the library alone changes in place (`shared_ptr`, raw: the standard library's own) and the last owner's drop releases (`Shared_drop`); its `ctl` field is that block's pointer, no view of text | ledger row: read from the core IR's type (`CoreTy` base, arguments, drops); the library's calls on the handle are assumed functions, each a premise of the certificate; `C.Elab` reads it the same way (`sharedPay`, `cellPayB` in `tyR`), so the kernel builds the term where its subset reaches the payload (Cert.elab, tested: `shared_counter_is_a_cell`) |
| `sink=` / `keeps=` summaries → `sink`; a fresh raw string (a temporary an owning call made) handed to a parameter the callee keeps or lets escape and does not take as a `sink` → `unsupported`; a function that keeps a raw-text parameter (`keeps=`, no `sink=`) gets no stub | the callee owns what nurlc's caller does not drop; a kept fresh raw string is owned by nothing and released by nothing (nurlc's `resolve_owned_strings_kept` refuses it), which A2 cannot say. For a *bound* raw string the code keeps a view and the caller's binding releases the text at its scope's end, where the `sink` reading has the callee take it over: the model frees earlier than the code, so a checked caller can only be refused more; a checked keeper cannot keep a view of a `sink` past its own end; and since a stub's signature cannot say what the function keeps, a keeper outside the translation gets none | ledger row: it reads the walk's summary, which is nurlc's |
| a borrowed result (`rviews`) → `(.slice .int)` + `lends` | the result views its parameters | ledger row: it reads the walk's summary |
| a number, or a struct of numbers, taken `inout` → an `.inp` parameter; the body starts with a copy of its own that stands for the parameter from there on (`__nums_entry`, `C.Elab.numsEntryS`); after the call the caller's variable, or the field handed over, is any number (`.any`; `__nums_after`, `C.Elab.numsAfterS`). One with a choice of numbers in it (an option of a number) is not translated (AGORA-1674) | a number carries no address: what the callee writes reaches memory only through what the caller does with the number, and the term lets that be anything | certify `numbers_taken_inout` |
| in a program whose own functions store into a struct's field (`__field_stored`, `C.Elab.fieldStoredB`): every read of a number a field holds → the field read, then any number (`.any`); a store of one → the field reached, nothing changed; an `inout` struct of which the summary names no change, no other value and no view left in it (`__nums_changed`, `C.Elab.numsChangedB`) → `.inp` (AGORA-1676), but where its lines give the parameter a value whole, or hand it or a place under it to a function that takes such a one `inout`, a library function's among them (`__keeps_inout`, `C.Elab.keepsInout`, AGORA-1644) → `.inout .replace` | no read in the term gives a stored number back, so an old one cannot be seen; a number is no storage, so its store ends no view. Not in the values mode, whose term carries the numbers and which has no store into a field | certify `number_stored_beside_a_field_view`, `field_view_read_after_a_call_changed_its_owner_refused` |
| `ret` of raw text the term has as a view, in a function whose summary says `ret_owned=str` → a fresh buffer, after a read of the view (`__ret_copied`, `C.Elab.retCopyB`, AGORA-1669) | the caller releases what it is handed, so text someone else owns must be a copy: gen_ret's `nurl_strdup` | certify `text_of_a_local_handed_back`, `text_of_a_local_handed_back_after_its_move_refused` |
| `vec_push` into the `Vec` a struct's field holds → the field read through the pairs, a borrow of it, `Stmt.edit` with a push (`__push_field`, `C.Elab.pushAt`); not through a `: ~` cursor over the struct, nor of a value with a destructor; raw text only into a local's field (AGORA-1677) | the push changes the field's buffer in place, and ends every view of its elements | certify `fields_pushed_into_and_read_out`; nurl-cert_test, `field_view_bad` |
| `vec_at` of an element that is no number → `.at`, a borrow of the element, where the `Vec` is a variable, a field of one, or a field of an element so read (`__lent_taken` with `unl`, `C.Elab.lentTakenOk`, AGORA-1301, AGORA-1716): read by a callee that neither takes nor changes it, a number field read out of it; not stored, handed back or handed to a `sink`, nor where the function gives that place a new value | nurlc reads the element in place, and a copy would only end later | certify `elements_of_a_fields_vec_read`; nurl-cert_test, `elem_past` |
| a function that hands back a named struct whose `rviews` names parameters (`k`, or `%k`, what one views) → an owned result that holds a view of each (`rholds`; `__svr_ks`, `C.Elab.svrKs`, AGORA-1187, AGORA-1758); one that aliases, comes per call or is marked owned is not read so | the struct's own value is the caller's, and what it points into is the argument's | certify `cursor_over_a_vec_handed_back`; nurl-cert_test, `cur_grown`, `cur_gone` |
| a function that hands back a slice of numbers whose `rviews` names parameters only, each one `lkind` or `retptr` names too → a lent slice, a borrow of each (`lentSig`; `__lent_slice_fn`, `C.Elab.lentSliceB`, AGORA-1758) | the slice is a pointer into what the parameter holds, and owns nothing | nurl-cert_test.sh, a slice out of a parameter's field; read after the field changed: refused |
| a function that hands back a slice of numbers (`{ T*, i64 }`) and lends it on every call (`ret_borrow=1` and `lkind`, no `retdyn`, no `ret_owned`) → `(.slice .int)`, a borrow of the parameters `lkind` names; the local a call of it is bound to, and the one that moves into, a view (`__slice_lend_fn`, `__slice_lent`, `C.Elab.sliceLendB`, `sliceLentOf`, AGORA-1625), where each use reads it, hands it to one that reads it, or hands it back in a function that lends too | the result is the caller's own slice, pointer and length; nurlc releases nothing of it | certify `slices_of_numbers_lent_and_held`; nurl-cert_test, `sl_after` |
| a slice parameter handed whole to a function that takes it as a view (`__slice_handed_on`, `C.Elab.sliceHands`, four functions deep; the function itself at the same place) → still a view, AGORA-1625 | the callee neither takes, changes, keeps nor stores it | certify `slices_of_numbers_lent_and_held` |
| the length or an element of a slice of numbers that a struct holds, `v/f/length`, `v/f/*` → `.len`, or `.at` with its bounds check, of the field's buffer (`__slice_num_part`, `C.Elab.sliceFieldNumAt`, AGORA-1625) | the struct owns that buffer, a copy of what its literal was given | certify `slices_of_numbers_lent_and_held` |
| a lent slice named in a struct literal of the function's own → a copy, read through the view (`__copy_view_loop`, `C.Elab.copyViewLoop`, AGORA-1625); not one that is handed back as it is (CORE flag 1024), where nurlc copies nothing | `__nurl_clone_sl` in the binary | nurl-cert_test, `sl_copy`, `sl_held` |
| a slice of numbers as the payload of an option or a result → `.vec .int`, a buffer the enum owns; a temporary of the function's own put into one moves (`__payload_ty`, `__slice_into_opt`, `C.Elab.paySliceB`, `sliceIntoOpt`, AGORA-1625); the name a `match` gives it is a view (`payload`), read or handed to a reader, never moved. A parameter, or anything else lent, put into one has no term | nurlc copies nothing on the way in, and the enum's drop releases the buffer | certify `slices_of_numbers_in_options`; nurl-cert_test, `so_kept`, `so_lent` |
| a second name handed to a function that takes its parameter over (`: ~ T t s`, one over a `?` whose arm names a binding, a name given to a parameter that is no `sink`) → no term (`__second_name`, `C.Elab.secondName`, AGORA-2016) | nurlc makes such a name a borrow, its owner releases the value, and it refuses the hand-over; the core IR's `let t use s` is a move's too. A `:` name of a local, and a name given another value, are the value's owner | nurl-cert_test, `sn_*`; the hole sweep's guard in coverage.sh |
| a struct of numbers alone (`__nums_prod`, `C.Elab.numsProdB`) handed back, or given to another with `=` → its value read, then a struct of any numbers of the target's own (`__any_nums`, `C.Elab.anyNumsS`); a function's result of such a type is the caller's own, whatever the summary says it was read from (`lentSig`; AGORA-1644). The values IR keeps the numbers, and the value | numbers are copied, whoever holds the struct they were read from | certify `values_handed_on` |
| a slice's own length, `. v len`, `. . r text len` → `.slen` of the view, or `.len` of the buffer where the slice is one the function owns (`__field_temp`, `C.Elab.sliceLenAt`); its pointer (`. v data`) → not translated. A slice, a text or a buffer that a field holds, where nurlc computes with it (a bounds check) → its length (`__operand`, `C.Elab.fieldOperand`; AGORA-1644) | nurlc's `Slice` has the fields `data` and `len` | certify `buffers_beside_a_view` |
| a struct with a field that is a slice of values holding views → no A2 type: a function that names one has no term, nor a stub (`__deep_view`, `Ty.sliceFlat`; AGORA-1644) | A2's views are one level deep in a field (`Ty.ok`) | the checker would refuse it |
| raw text a function lends from its parameters on every call (`ret_borrow=1` and `lkind`) → `(.slice .int)`, a view as deep in each as its type goes; its callers bind it as a view (`__raw_lent`, `C.Elab.rawLentB`). Raw text that copies a view parameter on some calls and points into others on the rest (`retptr` beside `ret_alias`) → a view of all of them (`__vcopy_ptrs`, `C.Elab.vcopyPtrs`; AGORA-1644) | the caller frees none of it, and it ends with the first of them | nurl-cert_test.sh, values read out of what is lent |
| the payload of a local option or result taken over by a statement that is not the last to name it, where its block then leaves the function (`( taken s ) ^ …`), or after its fields were read → `.taker` / `.takel` (`__payload_taken`, `C.Elab.takenWalkB`); that of one a call lent, moved → not translated (`__enum_lent`, `C.Elab.enumLentB`; AGORA-1644) | nurlc moves the payload to its own slot, and sets its drop flag down on that path | certify `values_handed_on` |
| `: ~ String out head`, `head` a local that owns and that nothing else names, where the function hands `out` back → a move (`__moved_on`, `C.Elab.movedOnB`; AGORA-1644) | nurlc's flag goes with the value: it is one value under a second name | certify `values_handed_on` |
| a parameter whose summary says `ireallocs` alone, which the body changes through a cursor over it (`: ~ more v`) → `inout .drop` (`__cursor_of`, `C.Elab.cursorOfB`; AGORA-1644) | the buffer that moves is the parameter's own | certify `values_handed_on` |
| …or which the function hands on, whole, to one that takes it `inout .drop` for that reason, or to an assumed one, whose stub says so (AGORA-1678) → `inout .drop` (`__raise_modes`, `C.Elab.raiseOf`; AGORA-2103) | none is trusted for it: the mode is what the caller must allow, and `.drop` allows it no less than `.dropIn` | certify `param_handed_on_to_one_that_grows_it` |
| …or a part of which it hands on to one that may change more than an element's inside (a `thru` parameter, or one taken `inout .drop`) → `inout .drop` (marks.nu's `__mk_raise`, `C.Elab.raiseFix`, on the marked terms; AGORA-2101) | none is trusted for it, as above | certify 3z9 |
| a result lent from a parameter `Vec` and of the type of its elements, or an option of one (`vec_get`'s, `vec_at`'s) → lent from inside the elements, `(j, .inner)` (`__elem_lent`, `C.Elab.elemLends`; AGORA-2101) | the result is of neither the `Vec`'s type nor a view's, so it is neither the handle nor a view of the buffer. Of a function assumed, that it is lent from that parameter at all is still its summary's word | certify 3z9 |
| a change of what a field of the frame's own struct holds (a `sink` or `inout` parameter, or a local bound to a literal) → `.edit false`, one through a fresh borrow, which the function's callers need not treat as a change of what their arguments view (`__own_place`, `C.Elab.ownPlaceB`; AGORA-1644) | the checker allows it only where the borrow is fresh (A2's `FreshSrc`): a wrong answer here is refused | certify `buffers_beside_a_view`, `view_of_a_buffer_beside_a_view_kept_across_its_push_refused` |
| a call of one of the compiler's scalar instructions (`C.Elab.scalarPrimB`: `nurl_ctz`, the rotates, `nurl_umulhi`, …), whose `sum` line has no arity and says nothing → its numbers read, then a number the model does not track (`__scalar_prim`, `C.Elab.scalarPrimOfB`, AGORA-1644) | nurlc defines each in the module, over an LLVM intrinsic or wide arithmetic (`nurl_cpu_x86_v3`, `nurl_cpu_x86_v4`: the C runtime asks the CPU); a program's own function of that name has a body, so it is not taken for one | certify `scalar_instructions`; an `assumed` row each in `B.summaryTable` |
| the standard library's `Arc T` (`%Arc__T`: base `Arc`, one argument, `l`, `h` and `t`, no `k`) where all of T is written out in numbers, buffers, structs, enums, locks and `Arc`s of these → `arc T`, A3.1's share of a frozen payload (`__arc_pay`, `C.Elab.arcPay`, `arcPayB`, AGORA-1738); of any other T, or one that reaches itself through an `Arc`, an opaque share, the next row's | a question of T alone, so a type has one picture in every function; the payload is frozen in nurlc too (docs/MEMORY.md §6.5) | certify `arc_payload_read` |
| `arc_new`, `arc_clone`, `arc_get` of such an `Arc` → `arcNew`, `arcClone`, `arcGet`; `arc_get`'s result under the same conditions as `vec_at`'s element (`__lent_taken`); of an opaque one: not translated. A function that changes what an `Arc` it is handed shares (`arc_set`, in an `unsafe` function), other than, in safe code, through a handle that locks for itself, or by the Arc module's own release, has no stub (AGORA-1738) | `B.arc_new_refines`, `B.arc_clone_refines`, `B.arc_get_refines`, over B5's counted block | certify `arc_payload_read`; nurl-cert_test, `arc_gone_bad` |
| a function assumed: its stub (`Program.lean`'s `assumed`) says all its summary says of what the caller is left with, or is not made (AGORA-1678): a view left in a parameter (`vkeeps`) is one of its `outHolds`, unless the parameter's type holds no view; a closure handed back changes nothing the function was handed (no `retclomut`, which nurlc works out from `retcloeff`); `ireallocs` alone is `inout .drop`; no stub of a function that hands what a shared handle lends (an `Arc`'s payload) to a closure that changes it other than through a handle that locks for itself (`syncd`; `__stub_share_changed`, `C.Elab.shareChangedB`, AGORA-1674); a part released (`drops=0.p.rows`) is a change of the parameter (`__sum_drops`, `C.Elab.dropsB`, AGORA-1716) | no real body meets a premise that says less, and the certificate would then rest on a false one | ledger rows `assumed-fn:<name>`; the nightly run fails where the line nurlc rejects is in a translated function of an accepted probe (`coverage.sh`) |
| what a summary says of a function's parameters is what nurlc checks its callers by: `nurlc --emit-core` runs the ownership engine and joins its answers to the walk's (`sink`, `drops`, `reallocs`, `ireallocs`, `replaces`; AGORA-1830). `thru`: a parameter that is not `inout`, whose function changes something the caller lends through it → the stub changes through a borrow (`hasThru`). `capmut`: a capture the closure's body changes → captured `inout`. `rlend`: the result views a parameter, and no other word says so → no stub | a function is assumed only as its signature says, so a word left out is a premise the body does not meet: `serve`, which hands its parameter to a thread, read as a reader | ledger row: it reads the summary; nurl-cert_test.sh, a parameter handed to a thread in a closure, a closure over a parameter's payload handed back; a core IR below version 5 is refused |
| a standard library handle that holds values of the program's own (`ty` flag `o`: `( Arc State )`, `( HashMap String Entry )`) → a share, `.cell .int` or `.lk .int` as `s`'s, where a copy of it is one (`h`); else a buffer of shares, `.vec (.cell .int)`, released once (`__lib_opaque_ty`, `C.Elab.libShareTy`). What it holds is not in the term: the library's functions on it are assumed, and a result lent from its state (`rc_get`'s) has no stub (AGORA-1644) | nurlc says nothing of the program's own runs where such a value is copied or released, so a share or one release is all that happens to it outside the library | the `ty` line is nurlc's word, a ledger row as every flag of it; the enclosing checks refuse a use after the release |
| a `String` or a `Vec` of numbers captured by a closure from a parameter its function only borrows → a view of the parameter in the environment, `.slice .int` (`__lend_caps`, `C.Elab.lendCaps`; AGORA-1054 for a returned closure, AGORA-1644 for every other). Such a parameter of another type captured by name, and an option an environment holds its own copy of, are not translated | nurlc's environment holds the parameter's handle and releases nothing; A2 captures by name only a binding that owns its slot (`CapsOK`) | certify `closure_reads_a_borrowed_parameter` |
| a result that is a borrow on every call (`ret_borrow=1`: `rc_get`'s, `slice_at`'s) → `resOwn := false`, `lends` the parameters `lkind` names; an owned one whose type holds a view and whose summary names, by `lkind` alone, what it may lend (`slice_sub`'s option of a slice) → `rholds` a view of each. A stub that would say an owned result that lends and holds nothing, where `lkind` names a parameter, is not made (`__may_lend`, `C.Elab.mayLend`; AGORA-1664) | nurlc's own answer to whether a call's result is its caller's (`mem_fn_lends`) | ledger row: it reads the walk's summary; a probe nurlc rejects that is accepted with only library functions assumed fails the nightly run (`coverage.sh`) |
| a literal that a function whose result is a borrow on every call hands back as it is (`^ @ Answer { 200 body }`, `body` not taken) → a literal of lent parts, `Rhs.lent`, each named operand borrowed first (`__lent_lit`, `C.Elab.lentLitB`; AGORA-1644). A caller binds such a result as a view whatever its binding's `4096` flag, reads a field of it in place, and what a `match` binds of it as it is (`__lent_taken`'s `lit`) | nurlc builds the literal around the parameter's own handle, moves nothing into it and answers "not owned" at every return; the flag says only that a store replacing the owner hands the binding nothing (such a store ends the borrow, `__unlinked`; one of an owner that a binding is linked to is refused) | ledger row |
| a library function's raw-text result that views nothing it was handed (`ret_unowned=1`, no `ret_owned`, `rviews=:` answered by the walk) → its stub's result `(.slice .int)`, not owned, lending nothing; a caller's binding of it is a view of none of the call's arguments (`__static_view`, `C.Elab.staticViewB`) | a global is a constant from a literal, so text a function hands back without viewing a parameter is static text, which no run frees | ledger row: it reads the walk's summary; an unanswered `rviews` is not taken |
| a mutable cursor → a borrow; a loop element → `.view` / `.sat` | a cursor and a loop element lend what they range over | ledger row |
| a `Vec` or `String` parameter the function does not take, or a `: ~` cursor over one (bound once, never given another value), named in a literal the function does not hand back as it is → a fresh `Vec` that a loop gives a copy of its elements (`.new`, then `.at` and `.push` per element; a `Vec` element copied in its turn), bound around the statement inside its temporaries (`t.cpv`, `C.Elab.fieldVarS`) | nurlc copies it there (`fld_param_copy`, `__cursor_lent_local`): the literal owns its copy and the caller keeps its value. A literal marked `CORE_VF_AGGLEND` is read as copied only where a call takes it in the same statement (check.py's `lit_lendcopy`). The copy's contents are the source's, so the model's runs include the program's | ledger row: which literal nurlc copies is read from the IR's shape (the literal's temporary handed back or not, the cursor's one binding), not from a flag codegen sets; the kernel builds the same term (`elabIR`) |
| a struct or an enum parameter the function does not take, of a type nurlc's clone graph copies (`c` on its `ty` line) and that holds no view and no handle, named in a literal under the same conditions (`__copied_field`, `C.Elab.fieldCopyB`) → a variable declared before its value (`.undef`), then given a deep copy (`__deep_copy`); of a recursive type: not translated. A parameter's or a named binding's struct of numbers alone (`__nums_field`, `C.Elab.numsFieldB`) → a read of it, then a struct of any numbers (AGORA-1644) | nurlc copies it there (`fld_param_copy`); numbers are copied by value everywhere, and the plain IR does not carry them | nurl-cert_test 3w (`what_a_literal_keeps`) |
| `: ~ R r from`, a cursor over a parameter's or a binding's struct of numbers and views alone → a value of its own: each part read through the pairs, a view copied, a number read, the parts paired (`__view_copy`, `C.Elab.viewCopyS`; AGORA-1644) | such a struct owns nothing: nurlc copies its bytes, so a store into the one is none into the other. The copied views depend on what the source's do | certify `reader_of_its_own_over_a_parameters_view`, `reader_of_its_own_read_after_its_source_moved_refused` |
| a slice parameter that the walk saw the function keep, with no word `sink` (`__kept_view`, `C.Elab.keptViewB`) → `.inp`, and no stub; a `sink` struct of numbers alone → `.inp` (AGORA-1644) | a slice is a view, which nothing moves: the checker follows what keeps it. A stub has no body to follow, and its signature cannot say what it keeps | nurl-cert_test 3w (`what_a_literal_keeps`) |
| a value of another type given to a number (`# i x` of a handle or a text) → any number (`.any`) (AGORA-1644) | an address, which A2 has nothing of; it is no storage, and no safe code makes a pointer of it | nurl-cert_test 3w (`what_a_literal_keeps`) |
| `rc_clone` (`stdlib/std/rc.nu`), a library function taken in as a stub → no change through a borrow (`__lib_nothru`, `C.Elab.libNoThruB`); so is one that takes a struct of numbers and views `inout`, where its summary names no other change (AGORA-1644) | what changes is the count, which A2 keeps itself (`cellClone`); a write through a slice is in the summary (`mutates`), so no such one is there | nurl-cert_test 3w (`what_a_literal_keeps`, `a_reader_handed_on`) |
| a `: ~` cursor of a `Vec` or `String` (bound once, `let y use vZ`, Z a parameter or a mutable binding) given a temporary's value by its only `assign`, in the same list as its `let` and captured by no closure literal → from the `assign` on, the rest of the list reads a fresh A2 variable bound to the value (`.letv x (.var t) …`; tolean's SPLIT frame, `C.Elab.splitS` / `asgTerm`) | nurlc's cursor owns what it is given from there and lends what it was over no more (check.py: "a cursor given an owner owns"); A2's `assign` has no rule for an owner given to a borrow | ledger row: the split is read from the IR's shape (one `let`, one `assign`, the lines between closing every block they open), not from a flag codegen sets; the kernel builds the same term (`elabIR`) |
| a `: ~` cursor of a `Vec` or `String` over a local owner (through cursors, each bound once; the owner bound once from a value of its own or a match's payload) stored by value (a literal it is not handed back in, a `vec_push`), every store in the cursor's own list → the first store moves the owner (its variable; a payload is taken out of its option, `.taker`), a later one stores a copy of what went there, read from the first literal's holder's field or the `Vec` it went into, where no line between names that holder (`__mv_operand`, `C.Elab.mvOperandS`) | nurlc hands the owner over through its cursor, and the cursor then reads the value where it went (check.py's `cm` hand-over, MEMORY.md §7.6) | ledger row: read from the IR's shape (one binding per link, the store lines in order, the holder not named between), not from a flag codegen sets; the kernel builds the same term for literals (`elabIR`; a `Vec` of `Vec`s, which a push into needs, is outside its subset) |
| such a cursor over a local owner handed to a program function's parameter that the callee does not declare `inout` → the owner handed on (`__call`, `C.Elab.argVar`) | the cursor shares the owner's handle: what the callee does to the buffer (a push, a clear, a `sink`'s take) it does to the owner's. A parameter declared `inout` could put another value in the cursor's own slot, so there the cursor is handed on as the borrow it is | ledger row: read from the IR's shape and the callee's flags; the kernel builds the same term (`elabIR`) |
| `foreach x v` whose body changes its element (a changing library call on it or a `: ~` cursor over it, `x` handed to a program function, `x` released or taken over by a `sink`, a loop over it that changes its own element), `v` an owner of the function's (bound once from a value of its own, an element an outer loop hands over so, or a parameter it takes over, `sink`, given no other value) that the body does not name, and the element no number → A2's `withElem v i x …` each round, the element handed over to the body and given back after it, in place of the loop's view and `.sat` (tolean's FEW frame, `__we_ok`; the element is a root for the cursor rules above). A `break`, `continue` or `ret` in the body is the exit it is anywhere: A2 gives the element back on an exit through its frame (`Stmt.give`) | nurlc's loop element is the element in place: a change through it, or through a cursor over it, changes the container's element | ledger row: read from the IR's shape; outside `elabIR`'s subset (its loops are over numbers). A body that holds exits (a loop of its own, or a `break`, `continue` or `ret` that leaves the round) is checked by `C.checkXTc`'s `withElem` case: an exit that leaves the body must be able to give the element back (`oblGiveT`) |
| an element `withElem` hands over released (`string_free`, `vec_free`) or handed to a parameter its callee declares `sink`, or a loop over it that does so to its own element → the call (or that loop), then the element given a fresh empty buffer (`.assign x (.new t)`) for the rest of the round; and after a loop whose body does so, the container released (`.free v`), or, where the container is itself an element an outer loop hands over, released and given an empty buffer in its turn (tolean's `__we_refill`, `__elem_sunk`, `__elem_consumed`, the FEW frame). Only where nothing on a path after the release names the element and the release is in no loop of the body's own (`__consume_path_ok`, `__named_after`: a branch beside the releasing one runs instead of it); else the loop is no `withElem` and the checker refuses the release | nurlc empties the element's slot (`__fe_slot_now`, MEMORY.md §7.6): the container keeps its length and holds a zero handle there, which reads as an empty buffer but faults on a write. The model's empty buffer is seen by nothing but the container's end: the body never names the element after its release, and the container ends with the loop (nurlc's codegen releases it at its scope's end, and what remains in it, its zero handles included, is released once either way), so a later read or write of it is refused. Not a `sink` only the walk infers, nor `vec_push`'s value: there nurlc may hand a copy and leave the element in its slot (`__nurl_cloneif`), so those stay refused | ledger row: read from the IR's shape and the callee's declared flags; outside `elabIR`'s subset (its loops are over numbers). The coverage guard checks that no probe nurlc rejects gains a claim |
| a slot nurlc declares before its value (`let x none`, the join of a value-producing `?` or `??`): a number's → `.expr .any`; an owner's → `.undef T` (A2's `StmtT.letu`: a dead owner whose slot holds nothing until an arm's `assign` gives it its value); raw text's (`i8*`) is not translated, unless every arm is a literal (a row below) or each a literal or a view (a join of views: `__view_join`, `C.Elab.viewJoinB`) | the join holds nothing until every arm has given it its value | for `.undef` the checker refuses a read of it before then (its entry is dead), an arm that leaves it without a value, and a type that holds a view or a destructor value (`C.UndefWitness`) |
| a match on an enum whose variants carry nothing (no fields, no payloads, two or more variants: a number, its tag) → its arms nested in a chain of choices in variant order, `.ite .any`, the default arm run in place, where a variant's arms may all fail (tolean's `__plain_enum`, frame 18 with a negative scrutinee; `C.Elab` builds the same term, `goPmatch`) | nurlc runs exactly the arm of the tag's variant, or the default | the choice of the arm is not modelled (any arm may run), which over-approximates the runs; nothing of the tag is read but its arm |
| a join of raw text whose every arm is a literal (nurlc's core IR shows each arm's, `assign vJ use c`, `core_arm_end`; tolean's `__lit_join`: declared `none`, given no other value, captured by no closure) → a view of static text: `.slit []` at its declaration, `.assign j (.slit bs)` in each arm, an immutable binding of it a view too, and handing it back lends nothing (`C.Elab` mirrors it: `litJoinB`, `staticJoinRefB`, `litOnlyB`, so the kernel builds the term, Cert.elab) | nurlc joins the literals' constants (a phi of their addresses) and copies none; its slot holds null until the join closes, and the join is read only after its arms (it is a temporary of the `?` / `??` no source names), each of which stores its literal's address | ledger row: `.slit []` is a live view of an empty static block, not a dead entry, so the checker does not itself enforce that an arm assigns before a read; that every arm gives the join its literal is the core IR's (each `?` / `??` arm ends in `core_arm_end`), read by `__lit_join`; any read of the initial view reads static memory no frame owns |
| a result nurlc answers per call (`retdyn=1`: lent on some calls, owned on others) whose owned answers hand over no storage (no `retost`, nurlc's `mem_ret_ost`: vec_get's and json_arr_get's `None`) → the lend it is on the other calls: `resOwn := false`, a borrow of the parameters `lkind` names. One with `retost` is refused ("a result owned or lent per call") unless it is read through an owner cell (next row) | nurlc's summary: an owned answer of such a function holds nothing that owns, so the caller's release of it under the run-time bit frees nothing, and as a value it is one a lend may hold (A2's `ValOK` of a value with no handle or view is structural) | the `retost` answer is nurlc's walk (the summaries row below); the same rule in `C.Elab.lentSig` / `fnElab`, and nurlc's LLVM is unchanged by it (byte-identical); a function whose owned answer makes storage (`pick`'s fresh String) is refused by this rule, and read through an owner cell (next row, tested: `owned_or_lent_per_call`) |
| a result nurlc answers per call (`retdyn=1`) whose owned answer hands over storage (`retost=1`) and that lends a parameter on other calls (a lend key, `lkind`), of a String, a Vec, or (AGORA-2030) a struct, an enum, an option or a result of such parts that owns something (`__dc_plain`, `C.Elab.dcPlainB`: no handle, closure or destructor of the program's), or a slice of numbers (AGORA-1625: the cell its buffer's, `T` `.vec .int`, the result `.slice .int`, a view), no closure code → A2/DynCell.lean's owner cell: a last parameter `((.inout .replace), (.sum .int T))`, a fresh answer `(.assign cell (.inr .int x))` then `(.assign r (.getr cell))`, any other a lend; `resOwn := false`, `lends` the parameters `lkind` names (one a part of which is lent, digit 2, with its `.inner` too) and `(np, .inner)`; each caller binds a `none` cell (`.inl`) around the call and hands it last (tolean's `__dyncell_fn`, `__dc_lent`; `C.Elab.dynCellB`, `dcRetS`). A caller that moves the result is not translated (`__dc_moved`, `dcMoved`), but for one that answers so itself and does nothing with it but hand it back: the call gets its own cell (`__dc_passed`, `dcPassedB`, AGORA-1625) | nurlc's run-time bit says whether the caller owns the answer; the cell is `some` exactly where the callee made a fresh one, and the caller's scope end releases it, as nurlc releases the result under the bit | ledger row: which `ret` hands over a fresh value is read from the IR (a parameter, or a `let … use` chain of one, is lent, and so are a payload a `match` lends out of one and what a call lends, AGORA-2030; a call only where each parameter it may lend is given such a value, `__lk_args`; a literal that nurlc marks as holding its parts lent, `v` flag 1024, is a lend of them; one bound once by a call owning its result on every call, or by a literal without that mark, none of whose parts is lent, is fresh, `__dc_fresh`; or from a temporary that is, and given no other value, any other is not translated); the encoding is typed and proved safe in `A2/DynCell.lean` |
| a `String` or a `Vec` that a call makes in an arm of a `?` or `??` of raw text and that nurlc keeps past it (`v` flag 16), not one the call lends (`vec_at`'s element) → declared before the outermost such join, `.undef`, and given its value in the arm (`__arm_temps`, `C.Elab.armTemps`, AGORA-2030); not in the values layer | nurlc releases such a temporary at the end of the enclosing statement, where the arm ran; where it did not, there is nothing to release | certify `owner_of_an_arm_viewed_by_its_join`; nurl-cert_test, `ar` |
| a result nurlc answers per call (`retdyn=1`) whose owned answer may hand over storage (`retost=1`) and whose summary records no way it could come from a parameter (no lend key, no view of one: read_file_bytes' and json_parse's error literals beside their fresh value) → the owned result it is on the other calls: `resOwn := true`, lending nothing | nurlc's summary: each answer not handed over holds nothing, so the model's release of it frees nothing, as nurlc's release under the bit frees nothing | the same rule in `C.Elab` (`dynOwnedB`); one that may both hand over storage and lend is refused by this rule, and read through an owner cell (the owner-cell row; tested: `owned_or_lent_per_call`) |
| library calls → A2 primitives (`push`, `len`, `new`, …) | phase B's models | the `library-summaries` row |

The rows that read nurlc's own summaries (the walk's `sink=`, `keeps=`,
`rviews`, `retdyn`, `retost`) are the weakest: in them the certificate
trusts the compiler's analysis.

Which `enc-…` rows a bundle names is read off Program.lean's constructors
(`cert_enc_ids`, `packages/nurl-cert/src/claims.nu`), generously: a row may
be named where its encoding does not apply, never left out where it does.

| row | named when the term holds |
|---|---|
| `enc-numbers` | always |
| `enc-raw-text` | `.slice`, `.view` or `.new` |
| `enc-shapes` | `.sum`, `.prod`, `.pair`, `.fst`, `.snd`, `.inl`, `.inr`, `.isl`, `.getr` or `.getl` |
| `enc-destructors` | `.dtor` or `.letd` |
| `enc-closures` | `.fn`, `.pack` or `.callc` |
| `enc-threads` | `.send` |
| `enc-channels` | `.lk` of anything but `.int`, `.lockNew`, `.chanSend`, `.chanRecv` or `.chanClose` |
| `enc-cells` | `.cell` or `.lk .int` |
| `enc-globals` | `def globals` |
| `enc-summaries` | `.sink`, `.inout`, `.borrow`, `.sat`, `.edit` or `.self` |

Verify writes the ledger and the claims' premises again from the same
reading and compares them.

## Code the binary runs that no statement of the core IR shows

The term's entry is a call of `main` from the empty store, and a function
is in the term because a statement of the core IR calls it, or because one of
the records below says that the binary runs it: what neither reaches is cut
out of the text both builders read (`reach_cut`, coverage status
`unreached`, AGORA-1870; nurl-cert_test 3u). The compiler
also has the binary run code where the IR has no statement. For each kind,
either the core IR says it in a record the translator and `C.Elab.elabIR`
both read, or the program is refused; none is passed over. A new kind of
generated call belongs in this table, with its test.

| what the binary runs | where the core IR says it | the certificate | held by |
|---|---|---|---|
| a module global's initialiser, before `main` (`: ( Channel i ) g ( make )`, `emit_global_inits`) | an `init <global> <function> <type>` record, in the order they run | A3.6's declaration (`def globals`, `C.Elab.declsOf`), its use `Rhs.glob`; one that is a number (a `FiberLocal`'s key), a lock over it, made by a function that calls its `make` (`C.Elab.numMakes`), its use any number; the claims run each `make` before `main` (`C/CertG.lean`, AGORA-1639). `elabIR` and its like refuse an `init` line: only `elabIRG` reads one. A `make` that can start a thread is refused. `init <global> - -`, one that nurl-cert wrote for a maker with no term, is a hole: `(0, .rv)`, its place in `def holes` (`C.Elab.holesOf`; `C.certOKGHA_open`, AGORA-1644) | nurl-cert_test 3i (init), certify `thread_sends_on_a_global_channel`; `C/ElabWitness.lean` (an `init` line beside `irRet`) |
| a `% Drop` type's destructor, where a value of the type is released | the type's `ty` line (its drop flag, `d`) and the IR's drops; the destructor is the function `drop__T` | the term's destructor type (`Ty.dtor`), its body a frame at each release (`enc-destructors`); a type whose destructor the term cannot hold is refused ("with a destructor A2's translation does not see") | nurl-cert_test 1 (the certify programs with a destructor), 3e (a print in a destructor is in N.cap) |
| a handle type's drop hook `X_drop` that does something, where a value of the type is released | the `ty` line's drop flag (`d`), with no `drop__X` of the program's | a function with a value of the type is not translated: "type %X, with a destructor A2's translation does not see" (`__dtor_of`; `C.Elab.dOnlyOf`) | nurl-cert_test 3i (drophook) |
| a handle type's copy, share, trace and thread-crossing hooks (`X_clone`, `X_share`, `X_trace`, `X_sendck`), where the compiler copies, traces or sends a value | the type's `ty` line: `k` in its flags, which nurlc sets from the predicate it calls the hook by (`__core_own_hooked`: a handle whose hook is in a file that is not the standard library's) | a function with a value of the type is not translated: "type %X, a handle of the program's own: a hook of it (copy, share, trace or crossing) runs where the core IR shows no call" (`__dtor_of`; `C.Elab.dName`, with `C.Elab.kName` for one that also had a destructor). The hooks take the type, so they have no stub: they and what is above them have no term, and `main` is an open stub | nurl-cert_test 3i (hook); `C/ElabWitness.lean` (the `k` examples beside `irDW`) |
| a closure's body, from a call through the closure value or from the thread a spawn starts | the `closure <function> …` literal and the `callind` or `thread_spawn_owned` call | the closure's code is a function of the term; a spawn is A3's spawn of a wrapper that calls it (`enc-closures`, `enc-threads`). N.cap's list is closed under every closure literal's code (`C.capsOKB`) | nurl-cert_test 3d, 3e (a print behind a closure and in a thread) |
| a `dyn` method's implementation | a `virt <callee> <impl>…` record | a function that makes such a call is outside the subset (unsupported, or an assumed stub); N.cap's classes follow the `virt` record to every implementation | nurl-cert_test 3e |
| the body of an `unsafe` function of the program's own | the `fn` line's flags, bit 0 | never translated: an assumed stub of a conditional certificate, its `unsafe-<n>` row a premise of every claim (`__fn_lean_safe`; `C.Elab.unsafeOk`) | nurl-cert_test 3i (peek; its premise taken off; its row and premises taken off together) |
| the runtime's own start and exit (`nurl_init`, the C runtime's `main`, `atexit`) | nothing: it is not the program's code | trusted: the ledger's `c-runtime` and `os` rows | — |


`elabIR` reads the flags as a number of the program's own functions only
(`C.Elab.fnUnsafe`); flags that are no number refuse the program, where the
translator's reader reads 0. A library function's flags say nothing the
term asks, so `words.nu` leaves it out of the words by its parameter count
and `v` lines alone (nurl-cert_test 2d).

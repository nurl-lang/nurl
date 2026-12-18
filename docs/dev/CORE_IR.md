# The core IR

Status: **stage S1 of [PROPOSAL_CORE_IR.md](PROPOSAL_CORE_IR.md)** (AGORA-858),
and S2, which decides by default (AGORA-859, AGORA-863, AGORA-877). nurlc
builds the core IR as it compiles and `--emit-core` prints it. The
ownership engine in the compiler reads it, decides what to refuse and
answers codegen (§7); the borrow walk reads only raw functions, for their
summaries. `--walk-decides` compiles as before AGORA-877: the walk decides
and nothing reads the IR. This note says what the IR is, how the walk
builds it, how to keep it complete, and what the engine is. Read
[COMPILER_INTERNALS.md](COMPILER_INTERNALS.md) first.

## 1. What it is

Per function, closure bodies included: its variables and a list of
statements in evaluation order. It is the statement language of the formal
model (`formal/A2`), extended only where NURL has more.

- A **variable** is a parameter, a binding, a capture of a closure body, or
  a temporary. Names are resolved: two bindings of one name are two
  variables.
- A **place** is a variable and a path: field names, `*` (an element),
  `#n` (the n-th member of an option, a result or another inline
  aggregate). A global is a place of its own, `g:name`.
- An **operand** is a place, or `c`: a value with nothing to track (a
  number, a literal, a unit variant, a global of numbers). The index
  argument of an element read (`vec_at`, `vec_get`, `slice_at`,
  `slice_get`, any instance) that is a literal number n is `c<n>`: still
  nothing to track, but the engine reads which element the result lies
  inside (`( vec_at vs 1 )` is `call vec_at__String 2 v1 c1`; AGORA-1120).
- **Every producer is bound before anything consumes it.** A call's
  result, a literal, a join, a value block, a closure and a try each land
  in a temporary. A consumer only ever sees an operand. This is
  [ELABORATION.md](ELABORATION.md)'s rule, applied to every form.
- **A call's argument is read where it is evaluated.** Codegen loads an
  argument passed by value where it reads it, before the arguments after
  it run. When a later argument runs statements of its own (a call, a
  store, a literal), each earlier argument that is a place is read there
  (`core_arg_read`): one loaded as a word (a number, a raw string) is
  bound to a temporary, `let t use <place>`, and the call is handed `t`;
  an aggregate that owns nothing is read in place, `eval scalar 1
  <place>`, and the call still names the place (`use` of a whole binding
  would move it). An `inout` argument, and an owner the call is lent,
  stay places the call reads when it runs. So `( g . w v ( reset w ) )`
  is `let t use w/v`, `eval call reset 1 w`, `eval call g 2 t c`.

## 2. The text `--emit-core` prints

`nurlc --emit-core file.nu` checks the program as `--check` does - except
that the walk's ownership refusals are left to the IR's reader (§6) - and
prints the IR on stdout instead of LLVM IR. Tab-separated header lines, one
statement a line:

```
fn    <name> <return type> <parameters> <line> <file> <flags> <template>
v     <id> <kind> <depth> <flags> <line> <value block> <name> <type>
<statements>
endfn
ty    <type> <class> <drops> <base> A <n> <type arguments> F <n> (<field> <type>)… V <n> (<variant> <payloads> <type>…)…
virt  <virtual callee> <impl function>…
sum   <function> <parameters> (<key>=<words>)…
init  <global> <function> <type>
unsafe  <file:line what>
version 2
```

- `v` flags: 1 mutable, 2 `inout`, 4 `sink`, 8 a capture taken by pointer,
  16 a temporary made in an arm of a `?` join that the arm's value may view
  (`? c ( first ( text 1 ) ) …`). The walk hands such a temporary on past
  the join, for the call that consumes the join to release, so in the IR it
  is the enclosing statement's: of the join's depth, not ended where the
  arm's scope ends, and dropped where that statement drops its own.
  128: the literal a `\` try hands its failure on in (`let x agg F 1 e`
  in the try's `F` arm). Codegen hands a failure that cannot be copied
  on in it whole - a lend as the call lent it, the caller told per call
  whether it owns it (`mem_store_hown`), as `^` of the call's result
  would - where a literal written `@ !T E { F e }` copies its field.
  256: a call's temporary (an option) whose payload codegen reads from a
  slot it can name (`vec_get`: `mem_note_vec_get`), and takes out of that
  slot where a consumer takes the payload whole (`mem_vget_consume`) -
  the element leaves its container rather than going over as a copy.
  8192: a capture of a value its binding owns and that cannot be copied,
  by a closure that stays in the frame: the env carries the binding's drop
  flag (h236), so the body takes the value over only where it moves it
  out, the frame releases it otherwise, and releasing the closure releases
  nothing of it.
- `fn` flags: bit 0 the body may use raw memory (`unsafe`, or a function
  of the standard library whose signature or body holds a raw construct,
  `__lib_body_raw`: a library function with none is safe code, AGORA-1114);
  bit 1 it crosses the raw boundary itself (a read or a
  store through a pointer, a cast that makes an address, a call only
  `unsafe` code may make: `bck_check_raw_call`'s rules, asked of every
  call); bit 2 it calls a foreign function; bit 3 it may start a panic
  with no call the IR names - a check codegen writes inline (a division,
  a remainder or a shift checked at run time, a float-to-integer
  conversion, a closure capture's taken check; `core_note_panic_point`);
  bit 4 it checks a slice index inline, a read or a store past the end
  (`core_note_slice_check`, which sets bit 3 as well). Where the engine
  decides, the check also stands in the body as `eval call
  nurl_inline_check` with no operand, a point where the frame may unwind
  (`eng_unwind_point`); an IR that is printed has no such statement.
  `template` is the generic an instance was made from.
- `v` kind: 0 parameter, 1 binding, 2 temporary, 3 capture. Flags: 1
  mutable, 2 `inout`, 4 `sink`, 8 a capture taken by pointer (a `: ~`
  binding the closure assigns, MEMORY.md §2.3). `depth` counts the scopes
  open where it was made. `value block` is the temporary of the value
  block it was bound in, -1 for none.
- `ty` lists every type the IR mentions, and the types those hold: the
  borrow walk's binding class, whether it has something to release (`1`),
  whether a copy of it can be made (`c` after it, `-` if not), whether
  its drop may read the views it holds (`d`: a `% Drop` of the program's
  own, MEMORY.md §2.14), whether its copy is a share of one object (`h`)
  that two threads may use at once (`t`, MEMORY.md §6.5), whether a field
  of it moves whole into a returned literal (`z`), whether it is a handle
  of the program's own with a copy, share, trace or crossing hook (`k`:
  `S_clone`, `S_share`, `S_trace` or `S_sendck` beside its `S_drop`, in a
  file that is not the standard library's; the compiler calls the hook
  where a value is copied, traced or sent, at no call the IR shows, so a
  reader that follows the program by its calls must know the type,
  AGORA-1068), whether the standard library defines it (`l`: a named type
  whose base is declared in a file of the standard library, or one whose
  file nurlc does not know; the raw pointers among its fields - an `Rc`'s
  `ctl`, a `Cell`'s `ptr` into its sibling block - are the library's to
  manage, where a raw string field of a struct of the program's own is a
  view of text, MEMORY.md §2.13; AGORA-1101), whether it is a share of a
  standard library handle's state that holds and runs nothing of the
  program's own (`s`: a library handle whose copy is a share of one
  object, with no hook of the program's own, whose fields and type
  arguments reach only the library's types, numbers and pointers -
  `Mutex`, `Response`, `Regex`, the `( Shared T )` inside each;
  `__core_lib_state`, AGORA-1304), and its layout. The flags are nine
  letters, each its own or `-`. A type argument, a field and a
  payload are LLVM types, but an unsigned number keeps nurlc's own name,
  `u8`..`u64`, as a `v` line's type does: a division, a comparison or a
  widening of a `u64` field is unsigned (AGORA-1108).
- `virt` lists, for each `dyn` method the IR calls (`m__dyn__Trait`), the
  impl functions the call may run.
- `init` lists, in the order they run, the module globals set at start by
  a function (`: ( Channel i ) g ( make )`): the binary's `main` calls
  `<function>` and stores its result in `<global>` before the program's
  `main` runs (`emit_global_inits`). No statement of the IR shows that
  call, so a reader that takes `main` as the entry must read these lines
  too: nurl-cert refuses a program with one (AGORA-1068).
- `version` is the format's version: 2 has the `init` and `unsafe` records
  and seven flags on a `ty` line (AGORA-1068); 3 has the `c<n>` operand
  (AGORA-1120), which a reader of version 2 takes for no operand it knows,
  and the eighth flag `l` (AGORA-1101). Without it an IR that has no
  such records cannot be told from one of a program that needs none, so a
  reader that relies on them refuses an IR of an older version, as
  nurl-cert's certify and verify do.
- `unsafe` lists what the program asks to be trusted, one line for each
  line `--unsafe-report` prints and in its order, the line as it prints
  it: an `unsafe` function, an `unsafe % Send` / `% Sync` assertion, a
  foreign function's `in` / `sync` / `nocapture` claim, each at its file
  and line (`core_print_unsafe`). The standard library's are not listed.
  nurl-cert's `unsafe-<n>` ledger rows are these lines, and `verify` makes
  them again from Program.core (AGORA-1068, AGORA-1069 item 1). The
  elaboration reads nothing of them (`C.Elab.readFns` passes over a line
  outside every function that it does not know).
- `sum` lists what the fused walk's own summaries hold for a function once
  every one is final: the tables of
  [COMPILER_INTERNALS.md](COMPILER_INTERNALS.md) ("escape analysis") by
  name, an empty answer left out (`sink=1`, `reallocs=0`, `rviews=:%0`,
  `lkind=20`, …; `core_print_sum` is the list). One line for each function
  built, for the template of each instance, and for each function called
  that has no body here (a function of the runtime, an extern:
  `ret_owned`, `ffi`, `ffi_writes`). It is what answers for a function
  whose body crosses the raw boundary until its summary is declared in
  source (PROPOSAL_CORE_IR D2): the trust the compiler places in that
  function today, written down. `tools/ncore/derive.py` reads it.

Statements:

| statement | meaning |
|---|---|
| `let <v> <rvalue>` | the variable is bound; `none` leaves it empty (a join's or a value block's temporary) |
| `assign <place> <rvalue>` | a store |
| `eval <rvalue>` | evaluated for its effects; the result is a number or nothing |
| `if <op>` … `else` … `end` | `?`, and the operand of `\|` / `&` that may not run |
| `match <op>`, `arm <pattern>` …, `end` | `??`; a payload binding is `let <v> payload <op> <variant> <i>` in its arm. The pattern is a variant, `T` / `F`, a number or `_`; an or-pattern's variants, each a word. `arm <variant> =`: the arm is taken only where its literal payloads hold (`A 7 →`), which the IR does not show. `arm <variant> ?`: a guard decides it too (`A n ? > n 3 →`), and the IR shows it: the arm's `scope` holds the guard's computation and then `if <op>` around the arm's body, the `if` its last statement; where the guard is false the arms after it decide (literal payloads of a guarded arm are not shown). A reader that follows values refuses both (AGORA-1108); the certifier takes the arm as a choice between it and the arms after it (AGORA-1339). The mark is on the arm line only (after an or-pattern's last variant): the arm's `payload` lines name the variant alone |
| `loop` … `loopcond <op>` … `end` | `~ cond { }`: the condition's statements, the condition, the body. `loopcond T`: the condition is a literal that is true (`~ T {`, `~ 1 {`), so the loop is left only by a `break` or a `^` |
| `foreach <v> <op>` … `end` | `~ x xs { }` |
| `scope` … `end` | a scope: what is bound in it is released at its `end` |
| `defer` … `end` | `; { }`: runs at every exit from here on |
| `drop <v>` | a temporary's statement ended |
| `ret <op>` (`-`: no value), `break`, `continue` | exits |
| `line <n>` | the statements that follow are on that source line |

Rvalues:

| rvalue | meaning |
|---|---|
| `use <op>` | a value handed to a new holder |
| `call <function> <n> <op>…` | every argument an operand, in parameter order |
| `callind <n> <op>…` | a call through a closure value, the first operand |
| `agg <variant> <n> <op>…` ⇥ `<type>` | a struct, enum, option, result or slice literal (`-`: no variant) |
| `closure <function> <n> <op>…` | a closure literal: its body's function and what it captures |
| `payload <op> <variant> <i>` | payload `i` of the matched value |
| `scalar <n> <op>…` | a computation of numbers that reads the operands |
| `opaque <token> <n> <op>…` | **a construct the walk did not lower** (§4) |

A join (`?`, `??`), a value block and a try assign their arms' values to
one temporary declared before them. An arm is a scope: what it binds and
the temporaries it made are released at its `end`, after its value went to
the join's temporary.

## 3. How the walk builds it

The compiler has no tree: `gen_expr` and its callees parse, type and emit
in one pass. The IR is built by the same pass, on an **operand stack**:

- **Every expression leaves exactly one operand.** `gen_expr` records the
  stack's height when it starts and calls `core_expr_exit` when its
  dispatch returns.
- A construct **pops what it consumed and pushes its own**: `gen_ident`
  pushes the name's place, a call pops its arguments and pushes its
  result's temporary, `. obj f` replaces the object by its field.
- **A statement leaves one operand** (`core_stmt_exit`). The block that
  holds it discards it before the next statement (`core_discard`), which
  is also where the temporaries the statement made are released. A tail's
  operand is the block's value, and its temporaries ride on to the
  statement around the block.

So an argument, a field or an arm never has to be threaded through the
compiler's functions: whatever evaluated it left it on the stack, in
evaluation order. The hooks are few: one per construct, at the point where
the compiler itself has resolved what the construct is (which field, which
callee, which variant).

Functions with many ways out are lowered by a **wrapper**: the generator
keeps its name and becomes four lines around its old body
(`__gen_member_body`, `__gen_agg_lit_body`, `__gen_slice_literal_body`,
`__gen_field_store_body`, `__gen_call_kwargs_body`; a call's is
`__gen_call_nested`). The wrapper reads the operands the body left.

Variables are numbered per function. A binding's number is stored beside
its name in the scoped symbol table (`<name>__cv`), with the number of the
function being built above 2²⁰: a closure body tells its maker's bindings
(captures) from its own. A closure body is built as its own function
(`core_closure_begin` / `core_closure_end`), and the enclosing function's
builder is set aside while it is.

A default compile builds the core IR, because the ownership engine reads
it (AGORA-877). Where none is built (`g_core_on` 0, as under
`--walk-decides` or `--walk-rows-off`), every hook is one test of a global.

## 4. Completeness is checked, not assumed

A construct with no hook cannot leave the right operand by accident:

- `core_expr_exit` finds the stack one operand higher than at entry, or
  the construct is counted. A computation of numbers that left its
  operands on the stack is a `scalar` read of them. Anything else is an
  `opaque` rvalue and a `core-gap` line on stderr with the function and
  line.
- A closure literal, a try and a slice literal must be acknowledged by
  their own hook (`g_core_acks`): one operand left over is not their
  value.
- A name no hook bound is `core-gap name <name>`.
- The reader (`tools/ncore/fromnurlc.py`) checks every `call` of a
  compiled function against its parameter count.

`--emit-core` ends with the count of constructs not lowered. It is 0 over
the hole probes and the compiler's own source, and it has to stay 0: a new
expression form gets its hook in the PR that adds the form.

## 5. Reading it

`tools/ncore` is the reference checker of the proposal. `fromnurlc.py` runs
nurlc and reads the IR into the form `check.py` checks:

```
cd tools/ncore
PYTHONUTF8=1 python run.py --list subset.txt
PYTHONUTF8=1 python run.py <probe>.nu
```

The walk runs as it does in a compile, so its summaries are final where
the `sum` lines are printed, and its refusals are let through (§6).

## 6. The walk's ownership refusals go through one door

A program the walk refuses on an ownership rule has to reach the IR whole:
the checker that reads the IR is asked the same question, and a function
the walk stopped in would be missing. Every ownership refusal the fused
walk makes goes through one family of functions:

| the refusal | goes through |
|---|---|
| the borrow walk's (`bck_*`) | `bck_emit_error` |
| a die-level one in `gen_*` (`a fresh string stored here is owned by nothing`, `would have to be copied here`, `is given back what this call may lend`, …) | `own_die`, `own_die_stmt`, `own_die_pos`, `own_die_file_pos` |
| the literal hand-offs decided at the module's end | `resolve_lit_handoffs` |

Each asks `g_walk_owns`. It is 1 in every compile and 0 under
`--emit-core`: the refusal is passed, the walk goes on, and the function is
lowered. A refusal that is no ownership rule (typing, the raw boundary,
`Send` / `Sync`, visibility) still stops the program: those stay the
walk's. A new ownership refusal in the walk uses the door, or the probes
written for it never reach the reference checker.

## 7. The ownership engine

`nurlc --engine <file.nu>` is `--emit-core`, and after the IR what the
engine says of the module:

```
ety   <type> <kind> <container of> <error side> <flags> <answers>     how it reads each type
eng   err <function> <line> <message>                                  a finding
eng   verdict runs-clean | rejected | skip <why>                       one line, last
```

It is the rule table of [tools/ncore/RULES.md](../../tools/ncore/RULES.md)
— the reference checker `tools/ncore/check.py` — written in the compiler,
over the same IR. In an ordinary compile it decides
(`--engine-answers --walk-raw-only`, the default since AGORA-877): its
findings are the compile's errors, and its answers (what a call takes
over, what is written back, what a literal copies) are codegen's. It is
held to the reference's answers on every probe (`tools/ncore/engcmp.py`).

**Where it is.** One section of `compiler/nurlc.nu`, "Ownership engine",
before `core_fn_begin`:

| part | what |
|---|---|
| the kernel | word vectors named by a number (`wv_*`) and interned sequences (`sq_*`: a set is a sorted sequence, so it is one word, and a union is asked once). The engine's only raw memory: every index is checked here |
| maps, the functions kept | `im_*`; `eng_keep_fn` keeps a function's IR until the module is done; `eng_link` links its blocks |
| types | `et_of` reads a type once from the walk's own tables; the questions the rules ask of it (`et_scalar`, `et_copyable`, `et_owning`, …) |
| paths, places, loans, values, states | a place is a variable and an interned path; a value (AV) is four words — ownership, the loans it is, the places it names, what it holds — and a state is a vector of them |
| summaries | `tp2`…`tp5` (tuples kept for the module), `sm_*`; `eng_prims` (the declared summaries of raw library functions: the one table, which `--emit-core` prints as `prim` lines for tools/ncore, AGORA-1046, one for each function the IR calls or defines, by name or template), `eng_derive` (the walk's own tables for the rest, until summaries are declared in source: decision D2) |
| the rules | `eng_read`, `eng_effect`, `eng_transfer`, `eng_apply_call`, `call_closure`, `eng_rvalue`, `eng_stmt` …: each the function of `check.py` it is named after |
| the driver | `eng_select` (which functions are walked: a function of the program is walked and reported on, a library function it reaches is trusted), `eng_check_module`, `eng_main` |

Outside the kernel and five helpers that read the builder's own arrays
or a string's bytes, the engine is safe code: its rules name vectors,
sequences and tuples by number and never hold a pointer.

**How it runs.** At `core_flush`, on the whole module. Each walked
function is checked once, a callee before its callers; it is checked
again only if a summary it read has changed since (recursion, a closure's
body reached through a value). A loop is run until what holds at its
head stops changing, and a loop met again in the same state is not run
again. What a function's last check found is its findings.

**How it is compared.** `tools/ncore/engcmp.py`:

```
PYTHONUTF8=1 python tools/ncore/engcmp.py --verdicts --jobs 8      every hole probe: the engine's verdict against the reference's
PYTHONUTF8=1 python tools/ncore/engcmp.py --list files.txt         its reading of every type against the reference's
```

`compiler/tests/core_ir.sh` holds three of its answers in the build: the
shapes run clean, a use after a move is found on its line, and the
compiler's own source runs clean.

**What it is not yet.** The decider of drops (stage S3). It decides
what a default compile accepts and its diagnostics are the compiler's
(AGORA-877, AGORA-1118); the walk records rows only for raw code there (`g_walk_raw_only`), though a few of its checks still run on safe code before the engine does and may refuse it first (`bck_check_owned_fields_alias`, a copy of a struct with owned raw-string or slice fields). Other modes differ: under `--walk-decides` or `--walk-rows-off` given alone (no flag that turns the engine on) the engine is off and the walk decides, and under `--engine-decides` alone the engine decides beside the walk, which still owns (`g_walk_owns`) and may refuse a program before the engine's verdict. `--engine-trace` names each function on stderr as it is
read, and prints the summaries it made.

## 8. Values (`--emit-core=values`, AGORA-1021)

The IR above is built for ownership: it says that a number was computed,
not which. `--emit-core=values` prints the same IR with the values a
functional model needs (formal/F, AGORA-1022): what each computation of
numbers is, each constant's value, each string literal's bytes. Off (an
ordinary compile, and `--emit-core`), nothing changes: the builder takes
none of the paths below, and its output is byte for byte what it was.

### 8.1 The grammar

Every value is bound to a temporary before it is read, and the line that
binds it goes on after ` :: ` with its values:

```
let <t> scalar 0 :: const <type> <decimal>          a number constant (a literal, or one codegen folded)
let <t> scalar <n> <operands> :: <op> <type>        a computation: its operator and its result's type
let <t> call <f> <n> <operands>                     a call's number, bound (plain IR leaves it `c`)
… call <f> <n> <operands> :: ffi <f>                 a call of a foreign function: its C symbol
… c … :: @<i>=x<hex bytes>                          a string literal, operand <i> of its line: its bytes
```

A string literal stays `c` in the words, where the plain IR has it (the
ownership translation reads a literal argument as a literal, and a
temporary of `i8*` in its place would read as a raw text of its own); its
bytes go after ` :: ` as `@<i>=x<hex>`, `<i>` the operand's place among
the line's operands, counted from 0 in the order they are printed.

`<op>` is one of `add sub mul div rem shl shr and or xor eq ne lt le gt ge
not bnot conv` (`__core_val_op`, from the operator's token). The operands'
types are their places': a variable's (`v` lines), or a field's, through
its struct's `ty` line; signedness follows the type
(`u8`…`u64` unsigned, `i1` a `b`). A binary operator's operands are of the
type it computes at: codegen reads an integer constant at the other
operand's width and widens a `b` it adds to a number, and an `i8` beside a
`u8` computes unsigned, so an operand of another integer type is bound
first through `conv` to that type (`__core_val_coerce`). A field path
(`v5/a`, `v14/p/a`) is of the type at its end (`__core_place_ty`); an
operand already of the computation's type is left as it is.
`== . x a . x b` on an `i8` and a `u8` field is
`let t scalar 1 v5/a :: conv u8`, then `eq` of `t` and `v5/b`. A bitwise
`&` / `|` computes at its result's type, the operands' signedness joined.
So the two operands of a binary computation on numbers are of one type,
and it is the stated one but for a comparison's `i1`: `nurl-cert interp`
and `fmodel` refuse an IR where they are not.
`<< 1 count` on an `i8` count is `let t1 … :: const i64 1`,
`let t2 scalar 1 t1 :: conv i8`, then `shl i8` of `t2`, so
its limit is 8 on both paths. A float computation, including a comparison
of floats and a cast to a float, keeps the plain form (§8.3). A cast of a
float to an integer is `conv` to the integer type: codegen checks it
(out of range), and `nurl-cert panics` lists it by that statement. A join of numbers (`? c a b`, `?? … {}`)
is the temporary its arms assign, not `c`; so is a short-circuit `&` / `|`
of flags (`core_sc_begin`: `b`'s value in the arm `b` runs in, the
deciding constant in the other). A cast of a number, `!` and `~`
are bound too (`conv`, `not`, `bnot`: `__core_val_unary`), whatever their
operand is: a whole variable, a field or element read, a value. A cast's
source type is the one `gen_cast` recorded (`g_core_cast_sty`); a cast of
an address or an aggregate is not bound, and leaves its operand as in the
plain IR.

**The ownership readers read what they read.** The words after ` :: ` are
not among a statement's words: the shared reader
(`packages/nurl-cert/src/coreir.nu`) keeps them apart (`core_nvwords`,
`core_vword`). Beyond the ` :: ` the values IR differs from the plain IR
only in temporaries of numbers (bound where the plain IR said `c`), which
own nothing. Measured: over `tools/ncore/certify/` (77 programs) the
translation's outcome and the checker's verdict (`progOK2B` / `checkA2`)
are the same from both IRs for every program (`tools/ncore/values_parity.sh`,
in CI). It caught two designs that did not hold: binding a string literal
to a temporary, and a constant argument counted as a statement that runs.

### 8.2 Where values come from: the choice among (a), (b), (c)

* **(a) extend the core IR in place, behind a flag: chosen.** The builder's
  hooks already sit at every expression's exit (`core_expr_exit`) and every
  call (`core_call`); at that point codegen has the operator's token, the
  result's type and, for a constant, its LLVM operand, which is the
  constant's decimal text. Adding the values there cost about 150 lines of
  nurlc and nothing on the default path. It is principle P5's: one IR for
  every claim, the IR phase D links to LLVM, and the ownership facts and
  the values are of the same statements, so a claim about values is about
  the term the memory-safety certificate is about.
* **(b) lower from the AST a second time: refuted.** It repeats the
  elaboration `ELABORATION.md` does once (bindings of producers, argument
  order, joins), and two lowerings can disagree about exactly that: the
  argument-order rule (`core_arg_read`) would have to be written twice.
* **(c) lift from the emitted LLVM IR: refuted.** The values are there, but
  the structure (scopes, which binding a register is, moves and drops) is
  not, and neither are the ownership facts: the lift would need its own
  correspondence proof to the ownership term, which (a) gets for free.

What the prototype showed (a) needs that a plain hook does not give: a
constant argument must not count as a statement that runs
(`__core_ran_from`; otherwise binding it would move the earlier arguments'
reads, and the ownership reading would change), and a one-operand
computation leaves the operand it read on the stack, so it is bound
explicitly (`__core_val_unary`; found by the interpreter harness, where
`# i64 # i8 200` was `200`).

### 8.3 What stays unsaid

A computation the IR does not name keeps the plain form (`scalar n ops`
with no ` :: `): a float computation, a computation on a pointer, an
aggregate read in place for a call (`eval scalar 1 <place>`). An operand
that is still `c` (a unit variant, a float constant, a global of numbers)
carries no value. A reader of values treats each of these as *not
modelled*: the interpreter says so (`interp-unsupported: …`), and the
functional model marks the function `unsupported`. Nothing is guessed.
A join of raw text is not among them: each literal arm gives its value,
`assign vJ use c`, with the literal's bytes after the target in the
values IR (`core_arm_end`, AGORA-1187), and a reader takes the arm's
bytes. Whether a checked
operator (`div`, `rem`, `shl`, `shr`) panics is the operator's own row of
the table below, so every check point is named by the line that computes it.

### 8.4 What each operator means

The table is `docs/spec.md` §6.1, written once in Lean as
`formal/F/Ops.lean` (`F.BinOp.run`, `F.UnOp.run`, over `BitVec`, each rule
checked by `decide`) and once in NURL as the interpreter
(`packages/nurl-cert/src/interp.nu`, `__ix_compute`):

| op | meaning |
|---|---|
| `add` `sub` `mul` | wrap at the width |
| `div` `rem` | by zero: panic (`division by zero`, `remainder by zero`); signed `MIN / -1`, `MIN % -1`: panic (`… overflow`); signed truncates toward zero, the remainder takes the dividend's sign; unsigned for `u*` |
| `shl` `shr` | a count below 0 or not below the width panics (`shift amount out of range`), never masked; `shr` is arithmetic for a signed type, logical for an unsigned one |
| `and` `or` `xor` | bitwise (a `b` is one bit) |
| `eq` `ne` `lt` `le` `gt` `ge` | a `b`; signed or unsigned by the operands' type |
| `not` | `!`, of a `b` only (`xor 1`) |
| `bnot` | `~`: `xor -1` |
| `conv` | a cast: a widening extends by the source's sign, a narrowing truncates |

Floats are not in the table: their claims are `not-claimed`.

### 8.5 The interpreter and its harness

`nurl-cert interp <prog.core>` runs a values IR from `main`: its stdout,
and main's value as the process status, `nurl panic: …` and 134 for a
panic, `interp-unsupported: <why>` and 3 for what it does not run. It is a
test device, untrusted. `tools/ncore/interp.sh` runs it over the programs
of `compiler/tests/` the suite runs (their goldens are the binary's
output) and `examples/` (built and run), and compares: every program it
runs must agree with the binary, stdout and status; the rest are counted
by reason. A mismatch is an IR gap or a compiler bug. It runs integer
programs with calls (`inout` parameters written back), joins, loops,
`break` / `continue`, constants of strings and the runtime's printers;
structs, options, results and enums (`agg`, `payload`, places with
`/<field>`, `match` / `arm`), `foreach` over a Vec, and closures that
capture by value (`closure`, `callind`) (AGORA-1108). The library runs at
its API, not its raw code: `vec_new`, `vec_push`, `vec_at`, `vec_len`,
`vec_pop`, `vec_free` and their kin, `string_from`, `string_push_str`,
`string_len`, `string_data` and theirs, act on the interpreter's own Vec
or String as their rows in `formal/B/Summaries.lean` say, never through
`nurl_zalloc` (`_ix_api`); the runtime's raw-text functions (`strlen`,
`strcmp`, `nurl_str_int`) do what C says. A copy of an aggregate is its
own; a Vec or a String is moved or lent, never copied by a `use`. A
variable read before any statement gave it a value is not run (never read
as 0): the frame keeps, for each variable, whether it has one.

### 8.6 Cost

The flag is off in an ordinary compile, and none of its paths run there
(the values form is built only under `--emit-core=values`). Measured on the
finished change against the base it was made on, both built from source
on one machine, on the same input (`nurlc compiler/nurlc_lastgood.nu`):

* output: the LLVM IR of `examples/` and `nurlc_lastgood.nu`, and the
  `--emit-core` IR of `examples/` and of all 4536 hole probes (with their
  diagnostics and exit codes), the same bytes;
* compile time (median CPU of five): 6.24 s against 6.35 s;
* peak memory (median of nine): 188 096 KiB against 187 964 KiB. A control
  build, the base with one unused function added and nothing else, gives
  188 208 KiB: the difference is the binary's layout, which any change of
  its code moves, not work the change does.

With the flag on (reported, not gated): CPU +5.5 % over `--emit-core`, the
output 1.9 times as large, peak memory +10 MB on nurlc's own source.

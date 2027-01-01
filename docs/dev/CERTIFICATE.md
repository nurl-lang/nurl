# Certificates

A certificate states theorems about one program: that it is memory-safe
and leak-free (and, with threads, race-free), which of its functions a run
can enter, and, on request, what it computes. It does not ask to be
trusted: `nurl verify` checks it again, and every assumption it rests on is
a row of its trust ledger. What the Lean development proves in general,
its axioms and its trusted base are stated once, in
[`formal/CLAIM.md`](../../formal/CLAIM.md); this document is the format of
a certificate and how it is made and checked. How the term a certificate is
about is built from nurlc's core IR, and which parts of that step are
trusted, is [`TRANSLATION_TRUST.md`](TRANSLATION_TRUST.md).

The manifest's schema is `nurl-cert/3`,
[`certificate.schema.json`](certificate.schema.json).

## Making and checking a certificate

```sh
nurl --certify prog.nu prog          # build prog, then write prog.cert/
nurl verify prog.cert --binary prog  # check it again
```

`nurl --certify` builds the program as usual, then runs
`nurl-cert certify` (`packages/nurl-cert`, written in NURL); the build
itself is unchanged. `nurl verify` runs `nurl-cert verify`. `nurl.sh` finds
nurl-cert through `$NURL_CERT`, then `bin/nurl-cert` or `build/nurl-cert`
beside it, then `PATH`, and `formal/` through `$NURL_FORMAL`, then beside
`nurl.sh`.

```sh
nurl-cert certify prog.nu [--out DIR] [--profile kernel|fast] [--binary FILE] [--model]
nurl-cert verify prog.cert [--binary FILE] [--rebuild]
nurl-cert translate prog.core      # the Lean term of a core IR
nurl-cert words prog.core          # the core IR as Lean data (C.Elab.IR)
nurl-cert coverage DIR             # the coverage table of DIR/*.cert (Markdown)
```

Both commands also take `--formal DIR`, `--nurlc PATH`, `--lean PATH`,
`--stdlib DIR` and `--root DIR` (the program's root, below). `nurl-cert
--help` lists the rest (`tv`, `tvir`, `panics`, `interp`, `fmodel`, the
tools under the certificate).

| exit | `certify` | `verify` |
|---|---|---|
| 0 | the checker accepts the program and no M claim is `open` | every check passed |
| 1 | otherwise: an error (Lean did not run, or stopped with an error that is no refusal; a file could not be written), or an M claim left `open` | a check failed |
| 2 | the translation does not cover the program | usage, or no bundle |
| 3 | the checker refuses the program | |
| 4 | undecided: a signal stopped Lean before it had checked the program | |

**Profiles.** `kernel` (the default) has the Lean kernel decide every
verdict (`decide +kernel`); its claims rest on Lean's three standard
axioms. `fast` has compiled code decide them (`native_decide`); its claims
are `validated`, not `proved`, and the ledger gains the `lean-compiler`
row.

**What they need.** The toolchain's archives and installers bring
`nurl-cert` and `formal/`'s sources (`<prefix>/formal`), not Lean. `lean` on `PATH` (elan's, run inside `formal/`, picks
`formal/`'s toolchain), or `--lean PATH` / `$LEAN`; and `lake` (`$LAKE`,
else the one beside `lean`, else `lake` on `PATH`). Before each Lean run
they run `lake build` in `formal/` of exactly the modules that run
imports: a no-op when `formal/`'s build is its sources', a rebuild when a
source changed. A build lake cannot make fails closed: Lean does not run,
and nothing is proved. `certify` also needs `nurlc`; `verify` needs nurlc
only for `--rebuild`, and clang only to re-check a bound object file
(below).

**Exit 0** says that the program is `accepted`: a certificate was made, and
nothing that was checked is wrong. How much was checked is in the bundle, not in
the exit code. `certify` prints it, a claim is `proved` only where no function
is assumed, and one with an assumed function or with functions left out is
`assumed`. A script that needs the whole program checked reads the `status` of
`M.safe`, `M.leak` and, where the program has threads, `M.race` in the manifest
and asks for `proved`. (`M.unsafe`, the hand-vouched code, is `assumed` by what
it says: a person reads its list.)

**Fail closed.** A program the checker refuses (exit 3) or the translation
does not cover (exit 2) gets a bundle whose M claims are `open`, with the
reason in the manifest. A refusal names the functions that are refused, up to
three with their file and line. A bundle is replaced whole: certify writes it into
`<out>.new` and moves it into `<out>`'s place only when its manifest was
written whole. When Lean did not check the M claims (it could not run, or
stopped with an error that is no refusal) and `<out>` already holds a
bundle, that bundle is kept as it was, with its manifest and statuses, and
certify exits 1, or 4 where a signal stopped Lean, as a machine does that has
no memory left: the program is undecided, and the reason says so. A Model.lean run that fails
after the M claims were checked leaves `F.model` `open` in the new bundle,
which replaces the old one.

### What certify does

```mermaid
flowchart LR
  SRC["prog.nu"] --> CORE["nurlc --emit-core: Program.core"]
  SRC --> LL["nurlc: Program.ll"]
  CORE --> TERM["tolean.nu: Program.lean (P, entry)"]
  CORE --> WORDS["words.nu: Elab.lean (Cert.elab)"]
  TERM --> CLAIMS["Claims.lean (template)"]
  TERM --> CAPS["caps.nu + stdlib/caps.tsv: Caps.lean"]
  LL --> DROPS["llvm_ir.nu, tv.nu: Drops.lean"]
  SRC --> VCORE["nurlc --emit-core=values: Model.core"]
  VCORE --> MODEL["fmodel.nu: Model.lean (with --model)"]
  CLAIMS --> LEAN["one Lean run"]
  WORDS --> LEAN
  CAPS --> LEAN
  DROPS --> LEAN
  MODEL --> MLEAN["a Lean run of its own"]
  LEAN --> MAN["manifest.json: statuses from #print axioms"]
  MLEAN --> MAN
```

1. nurlc compiles the sources from the program's root and prints the core
   IR (`Program.core`) and the LLVM IR (`Program.ll`).
2. The translator (`packages/nurl-cert/src/tolean.nu`) makes the term
   (`Program.lean`). A construct it does not cover makes the function
   `unsupported` with its reason, never a guess.
3. certify writes `Claims.lean` from a template, `Elab.lean` (the core IR
   as words and the theorem that the term is the one the kernel builds from
   them), `Caps.lean`, `Drops.lean` and, with `--model`, `Model.lean`.
4. Lean checks them; each claim's status is read off what Lean reports.
5. certify writes the manifest and prints the verdict and each claim's
   status.

## The claims

A bundle's claims, in this order: `M.safe`, `M.leak`, `M.race` (a threaded
program only), `M.unsafe`, `N.cap`, `F.model`. Each claim in the manifest
names its theorem, its status, its sentence (English and Finnish), the
axioms Lean reports for it and its premises (ledger rows).

### M.safe and M.leak

For a program `P` (its term in `formal/A2`'s calculus) run from its entry
statement `entry` over the program's slots (`program.slots`, `n` below),
`Claims.lean` holds:

```lean
theorem Cert.verdict : C.certOK2B P entry n = true := K.certOK2B_of (by decide +kernel)

theorem Cert.m_safe :        -- M.safe
    ∀ m' s', A2.Steps P (A2.emptyMem n) entry (.ok m' s') → ¬ A2.Stuck P m' s'

theorem Cert.m_leak :        -- M.leak
    (∀ m', A2.Steps P (A2.emptyMem n) entry (.ok m' .skip) →
      (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none) ∧
    (∀ m', A2.Steps P (A2.emptyMem n) entry (.panic m') →
      (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none)
```

- `M.safe`: no run from the empty store gets stuck. A stuck state is an
  access to memory the program does not own: a use after free, a double
  free, a read through a dangling view, an access out of bounds
  (`A2.Stuck`).
- `M.leak`: a run that finishes has released every allocation and left no
  counted block (`Mem.blk`: an `Arc`, a lock, an atomic, a channel or a
  library handle is keyed in the model, not addressed). The second half is
  the model's run that an uncaught panic ends: the model unwinds to the top
  and releases what the scopes own. The binary does not: with no `recover`
  frame a panic ends the process before anything is released
  ([`docs/MEMORY.md`](../MEMORY.md) §7.2), and the operating system
  reclaims its memory. The unwinding the theorem proves is what a
  `recover` frame runs; `A2.no_leak_at` is the fact at every point of a
  run. The claim's sentence says "has released when it ends".

`C.certOK2B` is the verified checker's whole verdict: `progOK2B` (every
function), `checkA2` on the entry, `stmtCodesB`, `s.src` and the slot
bound. The proofs are one line each: `C.cert_safe`, `C.cert_leak_end` and
`C.cert_leak_panic` (`formal/C/Cert.lean`) give `A2.memory_safe`,
`A2.no_leak_end` and `A2.no_leak_panic` for any program whose verdict is
`true`. The statements use A2's semantics only (`Steps`, `Stuck`,
`emptyMem`, `Mem.alloc`, `Mem.blk`).

What the kernel runs is `K.certOK2B` (`formal/K/`), the same checker written
for its evaluator: a branch that does not run is one name and not its whole
text, and a fold's value is reduced once. `K.certOK2B_eq` says that the two
are equal, on the standard axioms, and `K.certOK2B_of` takes the second's
answer to the first. Every check of Claims.lean and Elab.lean under the
profile `kernel` is decided so; it takes about 60 % of the time and two thirds of the
memory (`formal/K/Pass.lean` says how the forms are made, and why nothing
there is trusted).

**Any run.** The core IR records what a program does with memory, not the
numbers it computes. The translation writes every number the IR does not
track (a condition, an index, a computed value) as `A2.Expr.any`, which
evaluates to any number. A step on such a condition can take either arm
(`C.ite_any_both`), so the runs a claim quantifies over include every run
the program can make, whatever its numbers.

### Threads: M.race

A program that calls `thread_spawn_owned` is certified against A3.
`Program.lean` then ends with `def spawns : List Nat := […]`, the spawned
functions, and `Claims.lean` imports `C.Cert3` and proves three claims over
every interleaving of its threads, from `C.certOK3B P spawns entry n`
(`formal/C/Cert3.lean`):

```lean
theorem Cert.m_safe : ∀ C, A3.Reach P (fun f => decide (f ∈ spawns)) (A3.Cfg.init entry n) C →
    ∀ (i : Nat) (t : A3.Thread), C.ths[i]? = some t → ¬ A2.Stuck P (C.view t) t.s
theorem Cert.m_leak : ∀ C, A3.Reach … C → (∀ t ∈ C.ths, t.s = .skip) →
    (∀ i, C.alloc i = false) ∧ ∀ k, C.blk k = none
theorem Cert.m_race : ∀ C, A3.Reach … C → ¬ A3.Race P C
```

- `M.race` rests on the ledger row `drf-sc`: the C11 / LLVM memory model's
  guarantee that a race-free program behaves sequentially consistently,
  cited, not mechanized.
- A spawn is A3's spawn-only call of a wrapper function, which takes the
  closure over (class `send`: its environment holds no view and no binding
  by name) and calls it. A join is a read.
- `thread_spawn_owned` gives the thread its own copy of the environment;
  the translation moves it instead. A spawned closure used again after its
  spawn, or passed to a function that takes the ordinary closure type, is
  `unsupported`.
- The claims take every `thread_spawn_owned` to succeed: a run in which
  creating a thread fails, and the code that handles `ThreadCreate`, is
  outside them. The sentences say so ("on any run in which every thread it
  spawns starts").
- `M.leak` for a threaded program is A3's leak clause: once every thread
  has finished, nothing is allocated. It says nothing of a run a panic
  ends.
- A module global set at start by a function (`: ( Channel i ) g ( make )`)
  is one of the term's `globals` (A3.6): the function that makes
  it and its type. Program.lean names `spawns` too then, empty where the
  program spawns nothing, and the claims come from `C.certOKGB`
  (`formal/C/CertG.lean`): each `make`, run in order before `main`, and
  `main` from every start they can leave. The binary never releases what
  such a global holds, nor does the model, and the leak claim says so ("but
  what its module globals hold"). A use of the global is a share of its own.
  A global that is a number, a `FiberLocal`'s key, owns nothing to share: the
  term declares a lock over it, made by a function of the term's own that calls
  the program's `make`, and a use of it is any number (`C.Elab.numMakes`).
  Not certified: a global whose type does not synchronise itself in the
  model, and one made by a function that can start a thread or a fiber
  (`cert_make_starts_thread`, asked again by `verify`): the model makes the
  globals on one thread. (A thread that may run the program's code: the
  runtime's own helpers, the name lookup's and the reactor's, run none.)

### M.unsafe

`M.unsafe` is `assumed`: it is what `nurlc --unsafe-report` says of the
program's own hand-vouched code (`unsafe` functions, `unsafe % Send` /
`% Sync` assertions, the `in`, `sync` and `nocapture` claims of foreign
declarations), as `Program.core`'s `unsafe` records hold it. Each line is
a ledger row `unsafe-<n>` and a premise of `M.safe`, `M.leak`, `M.race`
and `N.cap`: what they say of the binary holds only if what the program
vouches for holds. An `unsafe` function of the program's own is never
translated, whatever its body: nurlc marks it in the core IR (the `fn`
line's flags, bit 0), its coverage status is `unsupported` ("an unsafe
function, vouched for by the program and not proved"), and the bundle is a
conditional certificate assuming it (next section). `M.unsafe` is `open`
only when nurlc compiled no LLVM IR.

A program that nurlc refuses to compile has a core IR all the same, and the
checker may take its term: the model does not say, for one, that what an `Arc`
shares may not be written, which nurlc's own rules do. Such a program is
`unsupported`, with nurlc's first error for the reason: there is no binary that
a certificate could be of (AGORA-1983). Where the checker refuses it too, it is
`refused`. `certify --core-only` judges the core IR alone, for who tests the
checker; `verify` takes an accepted bundle without `hashes.llvm_ir` only with
the same option.

### Conditional certificates

A program with functions the translation does not cover still gets claims,
conditional on those functions. A program gets a conditional certificate
when at least one of its own functions is translated; otherwise it is
`unsupported`, and the reason names the first of its own functions that is
neither translated nor assumed, with why. Let `A` be the indices of the assumed
functions: the program's own functions the translation does not cover
(every `unsafe` one among them), and each library function a function of
the program calls that the translation can stub. `Program.lean` holds, at
each index in `A`, a **stub**: the function's signature, with a body
`.seq s .panic` in which `s` calls exactly the real body's callees and
changes elements through a borrow (`Stmt.hasThru`) exactly when the real
body does. Signature, callees and `hasThru` come from the core IR's `fn`,
`v` and `sum` lines, without translating the body. A call of a function the
program does not hold (a foreign one, or the library's with no stub of its
own) is one a completion runs in place: the closures it is
handed are among the callees, and it counts as a change through a borrow
unless its summary shows that it changes nothing but what the body itself
made. One that may call the program back in another way (a method through a
`dyn` value, an instance over a type whose traits the program implements)
is not answered for, and its caller is not assumed. `Program.lean` lists
`A` as `def assumed : List Nat := […]`.

This works because the typing of one function reads of the others only
their summaries: signatures (`params`, `resTy`, `resOwn`, `lends`,
`rholds`, `outHolds`, `recvMode`), whether a callee changes elements
through a borrow (`A2.ThruFn`, defined over `Stmt.hasThru` and
`Stmt.calls`), a callee's call list (`CallThruOK`), and the exact bodies of
drop glue (`GlueOK`, `EnumGlueOK`, `ImplGlueOK`, `ClosureGlueOK`). A glue
body has a glue predicate's shape, never a stub's, so a function whose body
a glue predicate fixes is never in `A`.

A program `P'` **completes** `P` at `A` (`C.Completes A P P'`) when it has
the same length, the same function at every index outside `A`, and at
every index in `A` a function with the stub's signature, the same set of
callees and the same `hasThru`. The claims are over every completion whose
assumed functions are well-typed (`C.AssumedOK A P'`: each has `FnOK P'`
and `codesOK P'`):

```lean
theorem Cert.verdict : C.certOK2BA P assumed entry n = true := K.certOK2BA_of (by decide +kernel)

theorem Cert.m_safe :
    ∀ P', C.Completes assumed P P' → C.AssumedOK assumed P' →
      ∀ m' s', A2.Steps P' (A2.emptyMem n) entry (.ok m' s') → ¬ A2.Stuck P' m' s'
```

`M.leak` takes the same form (`C.cert_leak_end_cond`,
`C.cert_leak_panic_cond`), and a threaded program's claims the same form
over `C.certOK3BA P spawns assumed entry n` and `C.AssumedOK3`
(`formal/C/Complete3.lean`). In words: whatever the assumed functions'
bodies are, if each calls the functions the core IR says it calls, changes
elements through a borrow when the core IR says so, and is well-typed
against its signature, the program never gets stuck and a run that ends has
released everything. The real program is one such `P'`. With `A = []`,
`Completes` forces `P' = P` and the claims are the plain ones.

- `C.certOK2BA` is `C.certOK2B` with the function checks skipped at the
  indices in `A`; it checks that every index in `A` names a function of
  `P` and holds a stub.
- The proof (`formal/C/Complete.lean`) is transfer: typing over `P` is
  typing over any completion (`C.StmtT.complete`), and `A2.ThruFn` agrees
  on `P` and every completion.
- `A` comes from the translator, which is not trusted for it: a larger `A`
  only adds hypotheses, and every assumed function is named in the
  manifest and the ledger. `C.Elab.elabIRCond` builds the stubs from the
  core IR's records and reads none of an assumed function's statements, so
  `Cert.elab` covers a conditional bundle too.
- Each assumed function has a ledger row `assumed-fn:<name>`, naming its
  completion obligations (signature, callees, `hasThru`) and its proof
  obligations (`FnOK`, `codesOK`), why it is assumed and where it is. The
  M claims and `N.cap` list it among their premises and are `assumed`.
- `coverage.functions` gives each assumed function of the program's own
  `unsupported` and every other one `conditional`.

#### Functions with no term

A function that can be neither translated nor assumed has no place in the
term: its signature names a type the calculus has no picture of, say. Nor
has a function that calls it, makes a closure of it or can dispatch to it,
since the term of each would name it; nor one that calls a closure of its
type, where it is a closure's code and changes an argument its type does not
say `inout` of, or leaves a value in one, since the type's interface says of its codes only what those in
the term do (`__rc_closure_callers`). So the term is of what is left, and
`main`, which is above all of them, is an **open stub**, `.seq .panic
.panic`: nothing is said of its body, not even whom it calls (AGORA-1644).
`reach_open` (`packages/nurl-cert/src/reach.nu`) cuts them out of the core
IR that both builders of the term read, and writes `open` in the place of
`main`'s statements (`open threads` where the code left out can start a
thread).

The claims are then over every program that **completes** `P` with more
functions of its own, past `P`'s end, which `main`'s body may call:

```lean
theorem Cert.m_safe :
    ∀ P', C.CompletesOpen assumed P P' → C.AssumedOK (C.openA assumed P P') P' →
      ∀ m' s', A2.Steps P' (A2.emptyMem n) entry (.ok m' s') → ¬ A2.Stuck P' m' s'
```

`C.openA assumed P P'` are the assumed functions and the ones past `P`'s
end: each is assumed well-typed, and nothing of them is checked. In words:
the functions that are checked keep the program safe whatever the others
do, as long as those keep the rules. No typing of `P` reads what a
completion adds, because no function of `P` calls an open stub or an index
past the end, and an open stub takes no parameters (`C.openOKB`, part of the
verdict). With threads the claims are also over whichever of the added
functions are spawned (`spawns ++ ex`).

- `coverage.functions` names each function left out, `unsupported`, with
  why: that it can be neither translated nor assumed, or the function with
  no term that it reaches.
- The ledger has a row for them, `left-out-functions`, beside
  `assumed-fn:main`; the premises of the claims name both, and the claims'
  sentences say that they are assumed.
- `N.cap` still counts what they do: the capabilities are read off the whole
  of `Program.core`.
- A fault in a function that is checked is refused as in any program.

A module global that such a function makes at start is a **hole** among the
term's `globals`: `(0, .rv)`, which says nothing, and its place in `def
holes` (`C.Elab.holesOf`, checked by the kernel as `Cert.holes_elab`).
`reach_open` writes its `init` line with `-` for the function and the type,
and leaves out every function that reads it, since the term has no type to
read it at; the checker refuses one that does (`C.declTyH`). The claims are
then `C.certOKGHA_open`'s (`formal/C/CertG.lean`): over every list of
declarations `D` that is the term's but at the holes (`C.Fills`), each hole
filled by one as A3.6 takes it, of a type that synchronises itself, whose
`make` enters no function that is spawned (`C.HolesOK`). The ledger's row
`left-out-globals` names those globals. A `make` that can start a thread is
refused as before, read off the whole core IR.

A certificate with no open stub has the statement above this section, as
before.

### N.cap: what the program can do

`N.cap` says what the program can do outside its own memory, and what it
never does. It has two halves, with two kinds of trust.

**Which of its functions a run can enter: a theorem.** `Caps.lean` states
a list of the program's function indices, `Cert.runs`, and proves:

```lean
theorem Cert.runs_closed : C.capsOKB P entry runs = true := by decide +kernel

theorem Cert.n_cap : ∀ (P' : A2.Prog), (∀ f ∈ runs, P'[f]? = P[f]?) →
    ∀ (nv : Nat) (r : A2.Res), A2.Steps P (A2.emptyMem nv) entry r ↔ A2.Steps P' (A2.emptyMem nv) entry r
```

`C.capsOKB` (`formal/C/Caps.lean`) decides that the list is closed: the
entry and every function of the list name only functions of the list. A
name is a call's callee, a `recover` target, a destructor a binding or a
block's type hands to a frame, a call's result frame, or a closure
literal's code. Any program with the same functions at the list's indices,
whatever it has elsewhere, has exactly this program's runs, so a function
outside the list never runs. A threaded program's `Cert.n_cap` says the
same of every interleaving (`C.caps3_runs`, `formal/C/Caps3.lean`).
certify makes the list by scanning the term from the entry (`cert_runs`,
`packages/nurl-cert/src/caps.nu`); the kernel does not trust the scan, and
a list that is not closed is no claim (`C.caps_witness_open`).

**What each of those functions may do: the core IR and a table.** The
term has no events: the library's calls are A2's constructs, and a write
to standard output is no step of the model. So the classes are read off
the core IR. For each function of the list, certify follows every call it
makes, through the library's bodies (and a `dyn` method's implementations,
from the `virt` records), down to the runtime's functions. Each runtime
function is classed by the capability table `stdlib/caps.tsv`, which the
bundle copies as `caps.tsv`; a table without the line `# table-version 3`
is refused, and `N.cap` stays open. A row gives a function every class it
has, joined by `+`: `nurl_read_file` is `fs.read+panic`, because it reads
a file and stops the process with an error when it cannot.
`tools/check_caps_stops.py` keeps that true: clang compiles the runtime to
LLVM IR, and every runtime function whose call graph reaches `exit`,
`abort` or `nurl_panic` must have `panic` in its row. Code of the
program's own that a runtime function calls back, a destructor or a copy
hook, is no class of that function: it is in the list itself, with what it
does. The exceptions are
`nurl_exit` and `_exit`, whose stop is the program's own request to end:
they are `exit` alone. The graph is the compiling host's, so CI runs the
check on Linux and on Windows; an `#ifdef` branch only another platform
compiles is not checked. A function that may
panic inline (the `fn` flags' bit 3) has `panic`. The claim's classes are
the union over the list.

The machine's resources running out is no class. A failed allocation
(`nurl__oom`), or the panic journal's 64-bit sequence running out, stops
any program with an error. Classing every allocating function `panic`
would put it in every claim, so `N.cap` states it as a premise instead,
in the `caps-table` row: "It never: stop with an error message" holds of
runs that do not exhaust the machine.

The classes outside the process are `stdio.out`, `stdio.err`, `stdio.in`,
`fs.read`, `fs.write`, `fs.meta`, `net.connect`, `net.listen`, `net.dns`,
`net.io`, `fd`, `fd.std`, `proc.exec`, `proc.signal`, `proc.user`, `sys.info`, `env`,
`args`, `clock`, `random`, `thread`, `device`, `exit` and `panic`, and
`ffi.unknown` for a runtime function the table has no row for. `compute`
and `mem` stay inside the process.

- A function of class `fd` works on a stream or descriptor the program was
  handed by the call that opened it (`fread` on what `fopen` returned):
  what it reaches is that call's class.
- A function of class `fd.std` takes a descriptor by its number (`read`,
  `write`, `dup2`) or makes a stream of one (`fdopen`); the number may be
  0, 1 or 2. A program that reaches one gets no "never" of standard input,
  output or error.
- A program that reaches an `ffi.unknown` function gets no "never" list:
  its sentence ends "Its effects outside its own memory are not bounded."

The sentence lists what the program can do and what it never does, from
fixed phrases:

> Outside its own memory it can only: write to standard output. It never:
> write to standard error; read standard input; …

For every class, `capabilities.classes` gives one shortest chain of calls
from a function of the list to the runtime function that has it, each step
`name (file:line)`.

The list is a theorem. The classes rest on the table (`caps-table`: the C
runtime and the operating system do what the table says) and on the core
IR's calls being what each function does (`caps-attribution`). Their
meaning for the binary rests on `M.safe` (`caps-binary`: a run that broke
memory could call anything) and on every hand-vouched place (`unsafe-<n>`).

In a conditional bundle, `Cert.n_cap` is about the program with its stubs,
and `N.cap` is `assumed` on each `assumed-fn:<name>` row. An assumed
function's own classes are read off its real calls in the core IR, so a
call the translation does not cover still gets its class.

### F.model: what the program computes

With `nurl-cert certify --model`, a bundle of a program the checker accepts
also says what `main` computes and prints, when the program is in the
functional model's subset (`formal/F`): numbers of every width, `Vec`s of
numbers at the library's interface, `if`, loops with `break` and
`continue`, early returns, calls, a function that calls itself (its model
takes a depth; mutual recursion is not modelled), the runtime's printers;
one thread, no assumed functions. Each write of its output is taken to
complete: a write the system cuts short or refuses is not modelled, and the
sentence says so.

certify compiles the sources again with `nurlc --emit-core=values`
(`Model.core`: the core IR that names every constant and operator,
[`CORE_IR.md`](CORE_IR.md) §8; the compile must read the same source bytes
as the first) and writes `Model.lean`, which Lean checks in a run of its
own:

```lean
def P : Prog := …                 -- the plain translation of Model.core
def VP : F.VProg := …             -- the same translation in its values mode
theorem vp_erase : F.VProg.erase VP = P := rfl
theorem pv_cert : C.certOK2B P entry 1 = true := by decide +kernel
def Model.«f» … : F.M Nat := do … -- one readable model per function main reaches
theorem Prog.model_main_eq :      -- F.run of VP from main ends as Model.main says
    F.retO (F.runO VP FUEL F.entryStore [] (F.callEntry m t)) t 0 = some Model.«main».go := by
  decide +kernel
```

- `vp_erase`: the program the value layer runs is the translation's term:
  `F.VProg.erase` forgets each constant and operator to A2's `.any` and
  puts a panic point before each checked operator (`div`, `rem`, `shl`,
  `shr`). So `F.run_agree` (every run `F.run` computes is a run of
  `A2.Steps` of `P`) is about this `P`.
- `pv_cert`: the verified checker accepts `P`, so `M.safe` and `M.leak`
  hold of the program the model runs. `Model.core` is a second IR of the
  same sources, and its plain translation is not `Program.lean`'s term
  word for word (it binds each constant to a name of its own, and has the
  panic points), so the claim states the checker's verdict on its own
  term.
- `Prog.model_main_eq`: the run of `main` ends as `Model.main` says, with
  the same result or the same panic, and the same bytes printed
  (`F.runO`, `F.runO_fst`). `Model.main` is Lean `do` code over F's
  operator table (`F.op2`, `F.op1`).

`F.model` is `proved` when Lean proves the three theorems on the standard
axioms, under either profile; otherwise it is `open`, with its reason (not
asked for, a construct the value layer does not run, threads or assumed
functions, Lean's first error). It rests on `lean-kernel` and
`functional-model`. That F's operator table is the runtime's arithmetic is
tested (`tools/ncore/interp.sh`), not proved.

### Code outside `main`

The term's entry is a call of `main`, and every claim is about its runs,
and about what runs before it: the functions that make the module globals
set at start (the core IR's `init` records), which the term declares in
`globals` and the claims run first, in order (`A3.Made`). Other code the
binary runs where the core IR shows no call refuses the program rather than
being passed over: a handle type of the program's own with a copy, share,
trace or thread-crossing hook (`X_clone`, `X_share`, `X_trace`,
`X_sendck`; nurlc marks the type's `ty` line `k`), which makes every
function with a value of the type `unsupported`.
[`TRANSLATION_TRUST.md`](TRANSLATION_TRUST.md#code-the-binary-runs-that-no-statement-of-the-core-ir-shows)
lists each such kind of code, where the core IR says it, and the test that
holds it.

## The bundle

```
prog.cert/
  manifest.json   statuses, coverage, hashes, versions, build, capabilities, the trust ledger
  Program.core    nurlc's core IR of the program (--emit-core), the translation's input
  Program.ll      nurlc's LLVM IR of the program, when nurlc compiled it
  Program.lean    the program as a term of formal/A2: fn0 … fnN, P, entry
  Claims.lean     the M claims, stated and proved; only when the checker accepts
  Elab.lean       Program.core as words, and Cert.elab: the term is the one the
                  kernel builds from them; only when Lean proves it
  Drops.lean      the drop-path graphs extracted from Program.ll and Cert.drops_safe;
                  only when the checker accepts and an own function validates
  Caps.lean       N.cap: Cert.runs, Cert.runs_closed, Cert.n_cap; only when Lean proves it
  caps.tsv        the capability table the classes were read with; beside Caps.lean
  Model.core      nurlc's value-carrying core IR (--emit-core=values); only when
                  F.model is proved
  Model.lean      F.model: P, VP, vp_erase, pv_cert, the model, Prog.model_main_eq;
                  only when F.model is proved
```

### Program.lean

Program.lean is made from Program.core by the translator
(`packages/nurl-cert/src/tolean.nu`, on the one reader of the core IR,
`coreir.nu`). `nurl-cert translate prog.core` prints the same term with
the checker's `#eval` frame. `packages/nurl-cert/tests/translate_test.sh`
holds the fail-closed cases: a core IR the translation cannot render is
`unsupported`, never a term.

Program.lean is held to the translator's grammar
(`packages/nurl-cert/src/shape.nu`):

- the lines `import C.Cert` and `open A2 C`;
- for a deep term only, a third line `set_option maxRecDepth <n>`, with `n`
  exactly 8 × the deepest nesting of parentheses + 128, where that is above
  Lean's default of 512 (`cert_rec_depth`). A2 nests each statement over
  the rest of its list, so a long body is a deep term. Any other value, any
  other option, or the line on a term that does not need it, is refused;
- `def fn<k> : Fn := …`, `def P : Prog := [fn0, …]` and
  `def entry : Stmt := .letcall 0 <k> [] .skip`;
- for a threaded program, `def spawns : List Nat := […]`; for a conditional
  certificate, `def assumed : List Nat := […]`;
- terms built from constructors (`.name`), numbers, `true` / `false`, the
  fields of `Fn` and the punctuation `( ) [ ] { } , :=`.

Nothing else passes: no comment, string, other name or non-ASCII
character, so the file cannot declare an axiom, a notation, a macro or an
instance that would change what the claims say.

### Claims.lean

Claims.lean is a pure function of the profile, the program's slot count,
whether it spawns, whether it assumes functions, and how long each function
is in Program.lean (`packages/nurl-cert/src/claims.nu`). `verify` writes it again and compares
the bundle's copy byte for byte, so a statement weakened, a proof replaced
by `sorry`, or an axiom added is a difference. It imports `Program` and
`K.Cert`, or `K.Cert3` for a program with threads or globals; under the
`fast` profile, the module of the checker itself (`C.Cert3`, `C.Complete`,
`C.Complete3`, `C.CertG`). It ends with `#print axioms` of each claim.

The kernel keeps what it has reduced until a declaration is done, so one
theorem about a large program takes the memory of all its functions. The
verdict of a program whose functions take more than 48 KB of Program.lean
is therefore stated a range of functions at a time, about 32 KB each
(`cert_parts`, `packages/nurl-cert/src/parts.nu`), and joined
(`formal/C/Parts.lean`). The theorem `verdict`, and the claims, say the
same:

```lean
theorem fns1 : C.AllTo (C.fnAtB P) 36 := C.AllTo.zero.step 36 (K.fnsB_of (by decide +kernel))
theorem fns2 : C.AllTo (C.fnAtB P) 56 := fns1.step 20 (K.fnsB_of (by decide +kernel))
theorem verdict : C.certOK2B P entry 1 = true := by
  rw [C.certOK2B, C.progOK2B_of fns2 (by decide +kernel)]
  decide +kernel
```

Under the `fast` profile it is one theorem: compiled code keeps nothing.

### Elab.lean

Elab.lean takes the translator out of the trusted path for the programs
`C.Elab.elabIR` covers. It is a pure function of Program.core and
Program.lean (`cert_elab_lean`, `packages/nurl-cert/src/claims.nu`):

```lean
import Program
import K.Elab
namespace Cert
noncomputable def ir1 : C.Elab.IR := [ … ]          -- nurl-cert words of Program.core,
noncomputable def ir : C.Elab.IR := K.b32 … ir1     -- 32 lines a definition
theorem «elab» : C.Elab.elabIR ir = some (P, entry) :=
  C.Elab.elabIs_sound _ _ _ (K.elabIs_of (by decide +kernel))
end Cert
#print axioms Cert.«elab»
```

A threaded program's theorem is about `C.Elab.elabIR3 ir = some (P,
spawns, entry)`, a conditional one's about `C.Elab.elabIRCond ir assumed`
(`C.Elab.elabIR3Cond` with threads). Where the term marks lent parameters
changed in place (`thru`) it is about `C.Elab.elabIRMarked ir
assumed cond (C.Elab.marksOf P) = some (threaded, P, spawns, entry)`, in
all four cases. A program whose functions take more than 288 KB of
Program.lean has the theorem in parts of about 192 KB
(`formal/C/ElabParts.lean`): `pieces1`, `pieces2`, … say that the words give
P's functions up to an index, and `elab` makes the rest from the last of
them. A part reads the whole program's words again, so it is larger than a
verdict's; a term with marked parameters is checked whole. (`elab` is a keyword of Lean, hence
`«elab»`; Lean prints the name `Cert.elab`.) With it, the M claims are
about the term the kernel built from Program.core's words, and the ledger's
`translation` row is replaced by `core-ir-words` and one `enc-…` row per
encoding the term uses. The words, the subset `elabIR` covers, and when
certify asks Lean for `Cert.elab` are in
[`TRANSLATION_TRUST.md`](TRANSLATION_TRUST.md).

The bundle keeps Elab.lean when the checker accepts the program, Lean exits
0, and `Cert.elab` rests on the standard axioms only. Otherwise it is
deleted, the bundle's term is the translator's, and certify prints why
(`Cert.elab not proved: …`).

### Drops.lean and the object file

For each of the program's own functions the extractor
(`packages/nurl-cert/src/llvm_ir.nu`, `tv_core.nu`, `tv.nu`) builds the
drop-path graph (`D.FnCFG`) of its LLVM definition in `Program.ll`, and
certify writes Drops.lean:

- `dropCFGs`, the graphs, and `drops_ok : D.checkCFGs dropCFGs = true`;
- `Cert.drops_safe`: every path of each graph from its entry to a return
  passes the path model's check (`D.checkCFGs_sound`), and no finite run
  takes a failing step (`D.checkCFGs_prefix_sound`); what the check
  excludes is stated in [`formal/CLAIM.md`](../../formal/CLAIM.md),
  phase D;
- `Cert.drops_lowered`: the same of each graph read through its map to A2's
  variables (`D.checkCFGs_lowered`), where every validated function has a
  map;
- `Cert.drops_embedded`: for each function whose body the embedding check
  places in its graph (`D.Tie.FnEmb.ok`, one decision per function), what
  `D.Tie.FnEmb.ok_sound` gives (phase D in CLAIM.md).

What the extractor decides with (which types own memory, each callee's
summary, which definitions an own function has: its `simd` tiers, and the
`.ctl` body of a function with a loop that borrows a `Vec` or `String`) it
reads from Program.core, never from the LLVM it checks. It reads only the
shapes nurlc writes; any other shape, an owned value it does not track at
a hand-on, or one passed to a callee whose modes it does not know, makes
the function `unsupported` with its reason. A call's result that nobody
binds is the function's from the call on, where its callee's summary says
it is the caller's on every call and the extractor reads every use of it
(released by value, handed to a call, a slice's length or an element's
address): a path to a return that does not let go of it is a leak, and the
function a mismatch. Two kinds are met only where they are released, so a
missing release of them is not seen: a result with another use (joined, or
handed to a call whose own result may hold it), and a struct or enum
literal nobody binds. A `dropCFGs` literal of more
than 2000 commas has `set_option maxRecDepth <n> in` before it, `n` = 4 ×
its commas + 512.

Each entry of `coverage.functions` records `binary` (`proved-path-model`,
`validated` or `unsupported`) and `binary_reason`; each M claim records
`binary_status` (the aggregate over the own functions a run can enter) and
`effective_status`: `assumed` for a claim that holds of the model, since
the path from the IR to the binary (`llvm`, `linker`, `os`, `c-runtime`)
is assumed, `open` for an open claim.

**The object file.** Built through `nurl --certify` with clang, `nurl.sh`
compiles the single LLVM IR module through stdin (`-x ir -`) to an object
file and passes it to certify, which records `hashes.object` and
`build: { cc, flags, nurlc_flags }`. `verify --binary` compiles Program.ll
again with those switches and checks that the object matches
`hashes.object` byte for byte. It runs the compiler only when `cc` is a
plain clang name (`clang`, `clang-<N>`, `cc`) and every switch is one of
`-O0`…`-O3`, `-Os`, `-Oz`, `-flto`, `-flto=thin`, `-Wno-override-module`,
`-mno-incremental-linker-compatible` (no time of day in a Windows object)
and the pair `-Xclang -opaque-pointers`; anything else fails the check
without running (and certify refuses it). nurl.sh passes nurlc's target
switch on to certify (`--nurlc-target aarch64` or `no-cpu-dispatch`,
recorded in `build.nurlc_flags`), so the IR certify compiles is the
build's. A build with the zig backend, `--debug`, coverage or `NURL_SAN=1`
binds no object: the bundle has no `hashes.object`, and `verify --binary`
checks the binary's hash only.

### How Lean checks a bundle

The bundle holds modules a person can check with lake the module way:
Program.lean compiled to its olean, then Claims.lean, Elab.lean, Caps.lean
and Drops.lean against it. certify and verify check them in one Lean process
instead, one file made in the work directory (`cert_lean_check`,
`packages/nurl-cert/src/lean.nu`): `module`, the imports; `section`,
`open A2 C`, Program.lean's definitions, `end`; then the other files'
bodies without their imports. The file means what the modules mean:

- Program.lean's grammar allows only its two first lines, the one
  `set_option maxRecDepth` its depth asks for, and definitions, so its
  definitions read the same inline as imported, and `section` ends its
  `open` before the claims as the end of its module does;
- Claims.lean, Elab.lean and Caps.lean are their templates, and Drops.lean
  the extractor's output, byte for byte (certify writes them; verify makes
  them again and compares before Lean runs);
- only lines checked to be exactly the expected imports are left out; any
  other shape is refused;
- no `.olean` passes from one process to the next;
- the file is a Lean module, so Lean loads only what `formal/`'s modules
  make public (their definitions, and their theorems' statements, not their
  proofs). The claims are the module's private declarations, so `#print
  axioms` may name `Cert.m_safe` `_private.All.0.Cert.m_safe`; certify
  reads either name.

Lean runs with `--json`, so every message comes with its file and line, and
a message is placed by its own line. A message from the line where the
Elab.lean part starts on is Elab.lean's; any other is the claims' part's.
Output that cannot be placed (not one of Lean's messages, another file's,
a message with no line, anything on stderr) counts as an error of the
claims' part. A report of axioms counts only in one of Lean's two forms
(`'<name>' does not depend on any axioms`, or `'<name>' depends on axioms:
[<list>]`, read to the message's end); any other form, or two reports of
one name that differ, is no report, and the claim is `open`. An error of
the Elab.lean part alone means only that `Cert.elab` is not proved. A run
that ends any other way (killed, out of memory) with no error in the
claims' part is run again once without the Elab.lean part: the claims
count if that run passes, and `Cert.elab` is not proved.

When the checker refuses a program, Lean's explanation of the failed
`decide +kernel` ("… is false") is the refusal. Where that explanation
fails too, on a term too deep for the elaborator, certify proves the
refusal in a Lean run of its own (`C.certOK2B P entry n = false`, or A3's,
by `decide +kernel`); the reason then reads `… is false, proved by the
kernel`, and without that proof the verdict is `error`.

## Statuses

| status | meaning |
|---|---|
| `proved` | a theorem about this program, kernel-checked, the three standard axioms only (profile `kernel`) |
| `validated` | decided by compiled code (profile `fast`: `native_decide`); its compiled-code axiom is listed |
| `assumed` | rests on a ledger row: `M.unsafe`; the claims of a conditional certificate |
| `open` | not proved: the program is refused or unsupported, or Lean did not check it |

A claim's status is read off the axioms `#print axioms` lists for it, never
written down from what was intended. Under `kernel`, a claim is `proved`
exactly when it rests on `propext`, `Classical.choice` and `Quot.sound`.
Under `fast`, it is `validated` when the rest is the axiom `native_decide`
adds (`Cert.verdict._native.native_decide.ax_…`), and that axiom is in the
list. Anything else is `open`. The schema also admits `refuted` and
`not-claimed`; certify writes neither.

Each claim names its premises, which are ledger rows, and its effective
status is the weakest on that chain. `M.safe proved` reads: proved for the
program's term in the model; the term's link to the source rests on the
translation rows, and the link to the binary on LLVM and the linker.

## manifest.json

```
schema        "nurl-cert/3"
tool          { name, version }
profile       "kernel" | "fast"
program       { source, verdict: accepted | refused | unsupported | error, reason, slots }
claims        [ { id, lean, status, binary_status?, effective_status?,
                  sentence { en, fi }, reason, axioms [..], premises [ledger ids] } ]
coverage      { functions: [ { name, file, line, lines, status, reason,
                               binary, binary_reason } ], <status>: count }
hashes        { sources: [ { path, sha256 } ], core_ir, llvm_ir?, program_lean?,
                claims_lean?, elab_lean?, drops_lean?, object?, caps_lean?, caps_tsv?,
                model_core?, model_lean?, binary?: { path, sha256 } }
capabilities? { runs [..], functions: [ { index, name, classes [..] } ],
                classes: [ { class, chain [..] } ] }
build?        { cc, flags [..], nurlc_flags [..]? }
versions      { nurlc, formal_tree, formal_commit, lean_toolchain }
ledger        [ { id, what, why, where, vouches, claims [..] } ]
```

- **Names, not paths.** A bundle names no file by a path of the machine it
  was made on. The program's root is the directory the build compiles from
  (`--root`, else the working directory): a package's root, whose
  `deps/<name>/` holds its dependencies. certify runs nurlc there, with
  `$NURL_STDLIB` set to `--stdlib`, so every import resolves as the build
  resolves it, and names every file as nurlc names it: a library file is
  `stdlib/…`; any other file is its path relative to the root, `/` between
  its parts (`src/main.nu`, `deps/<name>/src/x.nu`). The `stdlib/` prefix is
  how the translator, the words and `C.Elab.elabIR` tell the library's
  functions from the program's. A program, or a file it imports, outside
  the root certifies nothing; neither does a root that holds a `stdlib/` of
  its own other than the library's. The library's files are hashed from
  `--stdlib`. verify fails a bundle with a name that is absolute, holds a
  `\` or `:`, or climbs out with `..`, and reads the sources under its own
  root. `hashes.binary.path` is the binary's file name only.
- `hashes.sources`: every file the compile read, hashed as the bytes nurlc
  compiled. `nurlc --list-sources=TAG` prints each snapshot it reads on
  stderr (a line `source:TAG <length> <name>`, the bytes, a newline; TAG is
  fresh and random per run, so no line a diagnostic quotes can pass for a
  record). certify hashes those bytes and requires each file on disk to
  hold them still; a file changed during the run certifies nothing.
- `hashes.llvm_ir`: the sha256 of nurlc's LLVM IR for the program, absent
  when nurlc refuses to compile it. `hashes.elab_lean`, `drops_lean`,
  `caps_lean` with `caps_tsv`, and `model_core` with `model_lean` are
  present exactly when the bundle has those files; `hashes.object` and
  `build` when the object is bound; `hashes.binary` when `--binary` was
  given.
- `capabilities` is present exactly when `N.cap` is `proved` or
  `validated` (in a conditional bundle, `assumed`): `runs` is Caps.lean's list, `functions`
  each of the program's functions in it with the classes its calls reach,
  `classes` each class of the claim with its chain. Otherwise `N.cap` is
  `open`, its sentence says it is not claimed, and it rests on
  `claim-definitions` alone.
- `versions.formal_tree` is the sha256 of a listing with one line
  `<sha256>  <path>` per file of `formal/`, in byte order of the paths:
  every `.lean` file, plus `lakefile.toml`, `lean-toolchain` and
  `lake-manifest.json`, and not `.lake/`. verify refuses another tree.
  `.lake/` is bound to the tree through `lake build` (above), so no claim is
  checked against a build older than the tree the bundle names.
  `formal_commit` is informational.
- `coverage.functions`: the program's own functions in the core IR, each
  with its status. `lines` is the span from its first line to the next
  function's in the same file (the last one to the file's end), counted
  from the bytes nurlc compiled.
  - `unsupported`: the translation does not cover it, and `reason` says
    why. The translation goes on past it, so every such function is
    listed. One that is assumed, or that has no term (*Functions with no
    term*), leaves the program a conditional certificate.
  - `unreached`: no run of the program enters it, so it is no part of the
    term and costs the program nothing (AGORA-1870). A package's `main.nu`
    compiles its whole library, so most packages have some. The walk
    (`packages/nurl-cert/src/reach.nu`) starts at `main`, at what each
    `init` record runs and at every hook the compiler calls at no
    statement (a `% Drop`, a handle's `_drop`, `_clone`, `_share`, `_trace`
    and `_sendck`), and follows every call, every closure made and every
    implementation of a `dyn` call. verify walks again. Its drop paths are
    checked all the same: a mismatch in one fails the program.
  - `error`: the translation stopped on an internal error in it, or did not
    reach it after one (`reason` names the function it stopped in).
  - `open`: the translation covers it, but not the whole program
    (`reason`: `translated; the program is not: …`), or the checker refuses the
    program for another function (`reason`: the program's, which names it).
  - `refused`: the checker refuses it. (Where Lean could not say which
    function it is, every one of the program's.)
  - otherwise the program's: `proved` or `validated` when it is accepted,
    `conditional` when it is accepted conditionally.

  The counts beside `functions` are per status. `nurl-cert coverage DIR`
  sums the bundles `DIR/*.cert` into one Markdown table: the programs by
  verdict, the functions by status by count and by the source lines they
  span, and the reasons of the unsupported ones, most frequent first.

A bundle of an older schema (`nurl-cert/1`, `nurl-cert/2`) does not verify;
certify the program again.

### The trust ledger

One row per thing the claims rest on and do not prove, in this order:

| id | what |
|---|---|
| `lean-kernel` | the Lean 4 kernel and the toolchain `formal/lean-toolchain` pins |
| `functional-model` | `nurlc --emit-core=values` and the values-mode translation (`tolean.nu`, `fmodel.nu`) that make Model.lean's terms; the kernel proves their relation, not that the values IR is the program's. In every bundle; a premise of `F.model` |
| `lean-compiler` | (profile `fast`) the Lean compiler, which computes the verdicts |
| `claim-definitions` | the claims' definitions: A2's semantics (A3's over A2's for a threaded program); [`formal/CLAIM.md`](../../formal/CLAIM.md) is their review document |
| `translation` | (without Elab.lean) `nurlc --emit-core`, then the translator `tolean.nu` |
| `core-ir-words` | (with Elab.lean, in place of `translation`) `nurlc --emit-core` and the split of Program.core into words (`words.nu`); verify makes Elab.lean again from Program.core |
| `enc-…` | (with Elab.lean) one row per encoding the term uses, how a part of the core IR is read as the calculus: `enc-numbers` (always), `enc-raw-text`, `enc-shapes`, `enc-destructors`, `enc-closures`, `enc-threads`, `enc-channels`, `enc-cells`, `enc-summaries`, `enc-globals`. Read off Program.lean's constructors (`cert_enc_ids`), generously: a row may be named where its encoding is not used, never left out where it is ([`TRANSLATION_TRUST.md`](TRANSLATION_TRUST.md#the-encodings)) |
| `unreached-functions` | (where the coverage names one `unreached`) that no code but what the core IR shows calls a function left out of the term. A translated function that called one would have no term, and an assumed one's premise is all it does |
| `library-summaries` | the standard library as the term has it: A2 primitives and declared summaries |
| `lib-summary:<name>` | one row per library summary the program's non-assumed functions use, read from `formal/B/Summaries.lean`: `proved` (the row holds a refinement, `B.Refines`), `model` or `assumed`. An `assumed` or `model` row is also a premise of `M.safe`, `M.leak` and `M.race`. verify fails a summary with no row or a mismatched one |
| `llvm-path-extractor` | (with Drops.lean) the extractor from Program.ll to `D.FnCFG`, and that a function's graph is its A2 body's |
| `llvm`, `linker`, `os`, `c-runtime` | the path from the IR to a running binary |
| `drf-sc` | (a threaded program) the C11 / LLVM memory model's DRF-SC guarantee, for `M.race` |
| `caps-table`, `caps-attribution`, `caps-binary` | (`N.cap` claimed) the capability table and the machine's resources not running out, the core IR's calls as what a function does, and the binary doing only what its model does |
| `unsafe-report` | `M.unsafe` is what `nurlc --unsafe-report` says |
| `unsafe-<n>` | one row per line of that report, as Program.core's `unsafe` records hold it; a premise of the M claims and `N.cap` |
| `left-out-globals` | (with a hole) the module globals that such a function makes, by name: assumed made as the rules say, of a type that synchronises itself |
| `hidden-destructors` | (conditional; the program has a library handle that holds a value with a destructor of its own, `p` on a `ty` line) the program's destructors, by name: each runs where such a handle's last share ends, at no step of the term |
| `left-out-functions` | (with an open `main`) the functions the term has no place for: assumed well-typed, nothing of them checked |
| `assumed-fn:<name>` | (a conditional certificate) one row per assumed function, with its obligations |

A bundle with no `unsafe-<n>` row and no `assumed-fn:` row has no
hand-vouched or assumed code of its own: apart from the translation rows,
it rests only on the toolchain and the library.

## verify

`nurl verify prog.cert [--binary prog] [--rebuild]` checks, and prints `ok`
or `FAIL` for, each of the following:

- the schema, the profile and the manifest's shape: the schema's members
  and no others, every required field, the claims in the template's order
  with its ids, theorems, sentences and premises, and the trust ledger
  exactly as certify writes it for this profile and these records (a
  dropped or reworded row does not verify);
- that Program.core is of the core IR's format 6 (its `init` and `unsafe`
  records are there, and its summaries name what a function takes over,
  AGORA-1830, and which function writes a text, AGORA-2212), and the `unsafe-<n>` rows, the premises that name
  them and `M.unsafe`'s sentence made again from those records, not from
  the ledger; an `unsafe` record for every `unsafe` function of the
  program's own;
- the library summaries against `formal/B/Summaries.lean`;
- the hash of every source file, of Program.core, Program.ll, Program.lean
  and Claims.lean, and of every other file the manifest records; that a
  file the manifest records none of is not there;
- that the `formal/` tree is the pinned one;
- that the bundle names no machine's paths: every file relative to the
  program's root, and no `reason` with a word that starts `/`, `\` or a
  drive;
- the binary, when given; with `hashes.object`, that compiling Program.ll
  again with `build`'s switches reproduces the object byte for byte; and,
  when the binary is a WebAssembly module and `N.cap` is claimed, every
  function import of its import section against the classes `N.cap` names
  (the bundle's `caps.tsv` for `env` imports, and the mappings of the WASI,
  `nurl_net`, `canvas`, `audio` and `wasi` modules), failing closed on an
  unknown import or a malformed module;
- Program.lean's grammar and the slot count; Claims.lean against the
  template, byte for byte; Elab.lean against the one made from
  Program.core, byte for byte; Drops.lean against the one the extractor
  makes from Program.ll and Program.core;
- with `N.cap` claimed: the list, the classes and the chains made again from
  the bundle's own Program.lean, Program.core and caps.tsv, against
  `capabilities`; Caps.lean against the template over that list; `N.cap`'s
  sentences against the classes;
- with Model.lean: that it is the one `fmodel` writes of Model.core, byte
  for byte;
- that Lean, on `formal/`'s build of the tree's sources, checks the
  bundle's Lean files again and proves `Cert.elab`, `Cert.n_cap`,
  `Cert.drops_safe` and the F.model theorems again where the bundle has
  them. Lean runs only when every check above passed: it runs code while it
  elaborates, so a file the grammar, a template or a hash refused is never
  handed to it. A run counts only when Lean exits 0;
- for each claim, that the manifest's status and axioms are what Lean
  reports now; that `M.unsafe` is `assumed` (or `open` with no LLVM IR);
- `coverage.functions` and the M claims' `binary_status` and
  `effective_status`, made again from the verdict, the statuses Lean has
  just reported, Program.lean's assumed functions and the extraction, and
  the counts beside them;
- that `N.cap` follows `M.unsafe`, `F.model` follows `N.cap`, and nothing is
  claimed beyond `F.model`.

For a program the checker did not accept (refused, unsupported or error)
it checks instead that there is no Claims.lean, Caps.lean or Model.lean and
that no claim is above `open`.
The exit code is 0 only when every check passes.

**What `--rebuild` adds.** Without Elab.lean, a plain verify cannot tell
whether Program.lean is the source's term or a well-formed term of another
program with every hash updated: the translation is a ledger row. With
Elab.lean it can, for the step from Program.core on: the kernel refuses
any term but the one `C.Elab.elabIR` builds from Program.core's words.
Program.core itself is checked against the sources only by `--rebuild`:
it runs `nurlc --emit-core` on the recorded sources from the program's
root, and the translator on Program.core, and compares both byte for byte
(and, with Model.core, `nurlc --emit-core=values` too).

A bundle downgraded honestly verifies: Elab.lean removed, its hash
dropped, and the `core-ir-words` and `enc-…` rows the `translation` row
again, in the ledger and in each claim's premises. It is the weaker
bundle, and its ledger says so; with the kernel's rows kept, it does not
verify.

`packages/nurl-cert/tests/nurl-cert_test.sh` is the selftest, which CI runs
(`.github/workflows/certify.yml`) with every program of
`tools/ncore/certify/`. A fresh bundle verifies, and verify fails, naming
the check, on each of these edits:

- one source byte changed; a claim's status edited in the manifest; a
  theorem's statement weakened in Claims.lean; `sorry` put in Claims.lean,
  or an axiom added to Program.lean; the wrong binary given;
- in a bundle with Elab.lean: another program's Program.lean swapped in,
  with its hash updated (refused on `Cert.elab`); Elab.lean deleted with
  the manifest kept; its words or its theorem edited, its hash updated;
  code put in it (Lean never runs it); an `unsafe` record dropped from
  Program.core, its hash updated (refused on Elab.lean), and the same with
  Elab.lean made again and every hash updated (refused by `--rebuild`);
- in a bundle with `N.cap`: the list emptied in Caps.lean and the manifest;
  caps.tsv edited, its hash updated or not; a class dropped from
  `capabilities`; the sentence edited; Caps.lean removed with `N.cap` still
  claimed; Caps.lean's check weakened. Outside verify, the kernel refuses a
  list that leaves out a function the program calls (`Cert.runs_closed`);
- a claim's reason naming the machine's path of the bundle's Lean file, or
  a drive.

With a source of `formal/` changed after its build and lake unable to
rebuild it, certify proves nothing and says why (`formal/'s build of … is
not its sources' and lake could not make it`).

## Limits

What a certificate does not cover is what the theorems it instantiates do
not cover ([`formal/CLAIM.md`](../../formal/CLAIM.md), "Phase C", "Trusted
base"), and:

- The claims are about the term. That the term is the source's program
  rests on `nurlc --emit-core` and on how the core IR reads as the
  calculus (the `core-ir-words` and `enc-…` rows, or the `translation`
  row without Elab.lean). That the binary runs the term rests on LLVM, the
  linker, the operating system and the C runtime; Drops.lean checks the
  LLVM IR's drop paths only.
- A program that uses a form the translation does not cover is
  `unsupported`, or conditional on the functions that use it. A module
  global made by a function that can start a thread, a handle type of the program's own
  with a copy, share, trace or crossing hook, a spawned closure used again
  after its spawn, and the forms [`formal/CLAIM.md`](../../formal/CLAIM.md)
  lists as outside A2 and A3 are among them.
- The threaded claims take every spawn to succeed, and their leak claim
  says nothing of a run a panic ends.
- `N.cap`'s classes rest on the capability table and on the core IR's calls;
  nothing enforces them on the running process.
- `F.model` covers the functional model's subset only; a write is taken to
  complete; the values IR and its translation are trusted.
- Signing a bundle is out of scope.

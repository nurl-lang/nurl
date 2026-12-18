# The certificate bundle

Status: **S1, S3, M4 and M5 of the certified-programs work, and M2's
conditional certificates** (AGORA-1019; M4,
the translator in NURL and threaded programs, AGORA-1020; the term checked
by the kernel for the subset of numbers, buffers of numbers, views,
closures, options and structs, destructor frames, channels and threads,
and an owning result a function lends from its parameters (AGORA-1116),
AGORA-1029 steps 3 to 11; M2, a certificate for a program with assumed
functions, AGORA-1015, AGORA-1033; S3, what a program
can do outside its memory, `N.cap`, AGORA-1013; M5, Phase D LLVM drop-path
proofs `Drops.lean` and deterministic `B.bind` object binding, AGORA-1017;
part of AGORA-1010; spec in the agora notes `spec.program-cert`, `.2`, `.3`).
F.model, a program's functional model, with `--model`, AGORA-1022.
Schema **`nurl-cert/3`**, described here and in
[`certificate.schema.json`](certificate.schema.json).

A certificate states theorems about one program. It does not ask to be
trusted: `nurl verify` checks it again, and every assumption it rests on
is a row of its trust ledger.

```sh
nurl --certify prog.nu prog          # build prog, then write prog.cert/
nurl verify prog.cert --binary prog  # check it again: no compiler needed
```

`nurl --certify` builds the program as usual, then runs
`nurl-cert certify` (`packages/nurl-cert`, written in NURL). The build is
unchanged. The exit code is the certificate's: 0 when every claim is
proved, validated or conditionally assumed, 2 when the translation does not
cover the program, 3 when the checker refuses it. `nurl verify` runs
`nurl-cert verify`. Both find
`formal/` through `$NURL_FORMAL`, then next to `nurl.sh`. They need `lean`
on `PATH` (elan's: run inside `formal/`, it picks `formal/`'s toolchain;
or `--lean PATH` / `$LEAN`), and `lake` (`$LAKE`, else the one beside
`lean`, else `lake` on `PATH`). Before each Lean run they run `lake build`
of exactly the modules that run imports, in `formal/`. That is a no-op
(≈ 0.2 s) when `formal/`'s build is its sources', and builds the modules
again when a source changed since. A build lake cannot make fails closed:
Lean does not run, and nothing is proved (AGORA-1069). Building `formal/`
first (`lake build C.Cert C.Cert3 C.Elab C.Complete C.Complete3 C.Caps
C.Caps3 D.Drops D.Path D.Rename`) only saves that time.

The flag's and the subcommand's names are working names. The owner
confirms them before 1.0.

## 1. What is proved

For a program `P` (its term in `formal/A2`'s calculus) run from its entry
`entry` over one slot, `Claims.lean` holds:

```lean
theorem Cert.verdict : C.certOK2B P entry 1 = true := by decide +kernel

theorem Cert.m_safe :        -- M.safe
    ∀ m' s', A2.Steps P (A2.emptyMem 1) entry (.ok m' s') → ¬ A2.Stuck P m' s'

theorem Cert.m_leak :        -- M.leak
    (∀ m', A2.Steps P (A2.emptyMem 1) entry (.ok m' .skip) →
      (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none) ∧
    (∀ m', A2.Steps P (A2.emptyMem 1) entry (.panic m') →
      (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none)
```

- `M.safe`: no run from the empty store ever gets stuck. A stuck state is
  a read or write of memory the program does not own: a use after free, a
  double free, a dangling view, an access out of bounds (`A2.Stuck`,
  `formal/CLAIM.md`).
- `M.leak`: a run that finishes has freed every allocation, and so has, in
  the model, a run that ends in a panic nothing recovers: the model
  unwinds to the top and frees what the scopes own. The binary does not:
  with no `recover` frame a panic ends the process before anything is
  released (`docs/MEMORY.md` §7.2), and the operating system reclaims its
  memory. So the claim's sentence says "has released when it ends", and of
  an error that the process ends there; the theorem's second half is the
  model's fact, kept because the unwinding it proves is what a `recover`
  frame runs (`A2.no_leak_at`: nothing leaks at any point of a run, the
  time after a recovered panic included; AGORA-1071). No counted block is left
  (`Mem.blk`: an `Arc`, a lock, an atomic, a channel or a library handle's
  block takes a key in the model, not an address, so "nothing allocated"
  alone would say nothing of an atomic, an `Arc` of a number or an empty
  channel; AGORA-1071).

The statements use A2's semantics only (`Steps`, `Stuck`, `emptyMem`,
`Mem.alloc`, `Mem.blk`). `formal/CLAIM.md` is their review document.

**What "any run" means.** The core IR records what a program does with
memory, not the numbers it computes. The translation writes every number
the IR does not track (a condition, a loop condition, an index, a
computed value) as `Expr.any`, which evaluates to any number (AGORA-1030).
A model step on such a condition can take either arm (`C.ite_any_both`),
so the runs a claim quantifies over include every run the program can make,
whatever its numbers. Certificates made before this (nurl-cert 0.1.0, the
v0.95.0 release) wrote `.lit 0` there. Their model took only the else arm
of every `if`, so their claims covered that single run; the checker's
verdict, which types every arm, was the same. Certify such a bundle again.

The proofs are one line each. `formal/C/Cert.lean` (C13) gives
`cert_safe`, `cert_leak_end` and `cert_leak_panic`: A2's `memory_safe`,
`no_leak_end` and `no_leak_panic`, for any program whose checker verdict
`certOK2B` is `true`. That verdict is decided by the Lean kernel
(`decide +kernel`).

`certOK2B` is everything the verified checker decides about a program:
- `progOK2B`, every function;
- `checkA2` on the entry;
- `stmtCodesB`;
- `s.src`;
- the slot bound.

The kernel profile adds no axiom: `#print axioms` lists only `propext`,
`Classical.choice` and `Quot.sound`.

**A threaded program** (one that calls `thread_spawn_owned`) is certified
against A3, since A2 has no threads (AGORA-1020). Program.lean then ends
with `def spawns : List Nat := [...]`, the spawned functions, and
Claims.lean imports `C.Cert3` and proves three claims over every
interleaving of its threads, from `C.certOK3B P spawns entry 1`
(`formal/C/Cert3.lean`, C14):

```lean
theorem Cert.m_safe : ∀ C, A3.Reach P (fun f => decide (f ∈ spawns)) (A3.Cfg.init entry 1) C →
    ∀ (i : Nat) (t : A3.Thread), C.ths[i]? = some t → ¬ A2.Stuck P (C.view t) t.s
theorem Cert.m_leak : ∀ C, A3.Reach … C → (∀ t ∈ C.ths, t.s = .skip) →
    (∀ i, C.alloc i = false) ∧ ∀ k, C.blk k = none
theorem Cert.m_race : ∀ C, A3.Reach … C → ¬ A3.Race P C
```

- `M.race` rests on one more ledger row, `drf-sc`: the C11 / LLVM memory
  model's guarantee that a race-free program behaves sequentially
  consistently. It is cited, not mechanized.
- A spawn is A3's spawn-only call of a wrapper function. The wrapper takes
  the closure over (class `send`: its environment holds no view and no
  binding by name) and calls it.
- The join is a read. Modelling no join only adds interleavings, so the
  claims hold all the more with it.
- `thread_spawn_owned` gives the thread its own copy of the environment.
  The translation moves it instead, which is stricter: a program that uses
  the closure again after spawning it is refused. That is a precision gap,
  never a hole.
- Module globals are not translated yet: such a program is `unsupported`.
  That holds for a global nothing in `main` reads too: a global set at
  start by a function (`: ( Channel i ) g ( make )`) runs `make` before
  `main`, the core IR says so (its `init` record), and the translator and
  `C.Elab.elabIR` refuse the program (AGORA-1068).
- **What the threaded claims cover.** The translation takes every
  `thread_spawn_owned` to succeed. A run in which `pthread_create` fails,
  and the code that handles `ThreadCreate`, is outside the claims: that
  code is type-checked with the rest, but no theorem speaks of its runs.
  Modelling a failing spawn would need a nondeterministic outcome in A3.
  The sentences say so ("on any run in which every thread it spawns
  starts").
- `M.leak` for a threaded program is A3's leak clause: once every thread
  has finished, nothing is allocated. Unlike the single-threaded claim, it
  says nothing of a run that a panic ends.
- A spawned closure that is used again after its spawn, or passed to a
  function that takes the ordinary closure type, is `unsupported`. Not
  refused: `thread_spawn_owned` copies the environment, and the copy is not
  translated yet.

## 1b. What it can do: N.cap

`N.cap` says what the program can do outside its own memory, and what it
never does (AGORA-1013). It has two halves, apart in the bundle as they
are in the proof.

**Which of its functions a run can enter: a theorem.** `Caps.lean`
states a list of the program's function indices, `Cert.runs`, and proves
two things. First, the kernel checks that the list is closed: the entry
and every function of the list name only functions of the list
(`C.capsOKB`, `formal/C/Caps.lean`, C16). A name is a call's callee, a
`recover`'s, a destructor frame's (`letd`, `scopeD`, the destructor of a
block's type), a call's result frame, or a closure literal's code. Second,
from that check:

```lean
theorem Cert.n_cap : ∀ (P' : A2.Prog), (∀ f ∈ runs, P'[f]? = P[f]?) →
    ∀ (nv : Nat) (r : A2.Res), A2.Steps P (A2.emptyMem nv) entry r ↔ A2.Steps P' (A2.emptyMem nv) entry r
```

Any program with the same functions at the list's indices, whatever it
has elsewhere, has exactly this program's runs. So a function outside the
list never runs: its code could be anything, and no run would change. A
threaded program's `Cert.n_cap` says the same of every interleaving
(`A3.Reach`, `C.caps3_runs`, `formal/C/Caps3.lean`). The proof is
`formal/A2/Reach.lean` and `formal/A3/Reach.lean`: every step keeps a
configuration naming only such a list, in what is left to run and in what
memory holds (its packages' code, its blocks' destructors), and a step
reads the program only at a name it holds. Both are layers over A2 and
A3; no rule or theorem changed.

certify makes the list by scanning Program.lean's term for those names
from the entry (`cert_runs`, `packages/nurl-cert/src/caps.nu`). The scan
is generous: every `.dtor f` counts. The kernel does not trust it. A list
that is not closed is no claim, and `C.caps_witness_open` shows the check
refusing one.

**What each of those functions may do: the core IR and a table.** The
term has no events. The library's calls are A2's constructs, and a write
to standard output is no step of the model. So the classes are read off
the core IR. For each function of the program, certify follows every call
it makes, through the library's bodies (and a `dyn` method's impls, from
the `virt` lines), down to the runtime's functions. Each runtime function
is classed by the capability table `stdlib/caps.tsv`, which the bundle
copies as `caps.tsv`. A function that may panic inline (`fn` flag bit 3)
has `panic`. The claim's classes are the union over the list.

The classes outside the process are `stdio.out`, `stdio.err`, `stdio.in`,
`fs.read`, `fs.write`, `fs.meta`, `net.connect`, `net.listen`, `net.dns`,
`net.io`, `fd`, `fd.std`, `proc.exec`, `proc.signal`, `sys.info`, `env`, `args`,
`clock`, `random`, `thread`, `device`, `exit` and `panic`, plus
`ffi.unknown` for a runtime function the table has no row for. `compute`
and `mem` stay inside the process. The sentence lists what it can do and
what it never does, from fixed phrases:

> Outside its own memory it can only: write to standard output. It never:
> write to standard error; read standard input …; read files; …

A program that reaches an `ffi.unknown` function gets no "never" list:
that function could do anything, so its sentence lists what it can do and
ends "Its effects outside its own memory are not bounded."

`fd` and `fd.std` (AGORA-1068). A function of class `fd` works on a stream
or descriptor the program was handed by the call that opened it (`fread`
on what `fopen` returned): what it reaches is that call's class. A
function of class `fd.std` takes a descriptor by its number (`read`,
`write`, `dup2`) or makes a stream of one (`fdopen`), and the number may
be 0, 1 or 2, which the process was started with. A program that reaches
one gets no "never" of standard input, output or error, whatever its other
classes: the sentence says it can "read or write a descriptor by its
number, standard input, output and error among them". The table says
`# table-version 2`; one without that line, from before `fd.std`, is
refused, and N.cap stays open.

Two halves mean two kinds of trust, and the premises name both. The list
is a theorem. The classes rest on the table (`caps-table`: the C runtime
and the OS do what the table says) and on the core IR's calls being what
each function does (`caps-attribution`). Their meaning for the binary rests
on `M.safe` (`caps-binary`: a run that broke memory could call anything),
and on every hand-vouched place (`unsafe-<n>`: an `unsafe` function may
call anything). Enforcing a proved absence by the platform (seccomp,
Landlock, a wasm import list) is AGORA-1025.

**A conditional bundle** (AGORA-1033) holds a stub at each assumed
function, which names the functions the real one calls. `Cert.n_cap` is
then about the program with its stubs, and N.cap is `assumed`, as its M
claims are, on each assumed function's row (`assumed-fn:<name>`). The
assumed function's own classes are read off its real calls in the core
IR, as any other's are, so a program with a call the translation does not
cover (a file write) still gets the class of it.

**An `unsafe` function of the program's own is always assumed**
(AGORA-1068). nurlc marks it in the core IR (the `fn` line's flags, bit
0), and neither the translator nor `C.Elab.elabIR` reads its body as code
of the calculus, whatever the body is: the function vouches for itself
(`formal/CLAIM.md`, trusted base), so its coverage status is
`unsupported` ("an unsafe function, vouched for by the program and not
proved"), never `proved`, and the bundle is conditional on its
`assumed-fn:<name>` row. Its `unsafe-<n>` row, and every other
hand-vouched place's, is a premise of `M.safe`, `M.leak`, `M.race` and
N.cap: what they say of the binary holds only if what the program vouches
for holds.

**What runs outside `main`.** The term's entry is a call of `main`, and
every claim is about its runs. Code the compiler has the binary run where
the core IR shows no call is therefore refused, not passed over: a
global's start-up initialiser (the `init` record, above) refuses the
program, and a handle type of the program's own with a copy, share, trace
or thread-crossing hook (`X_clone`, `X_share`, `X_trace`, `X_sendck`
beside an `X_drop`; nurlc marks the type's `ty` line `k`) refuses every
function with a value of the type ("a hook of it … runs where the core
IR shows no call"), as a type whose drop runs a destructor the
translation does not see does.
`docs/dev/TRANSLATION_TRUST.md` ("Code the binary runs that no statement
of the core IR shows") lists each such kind of code, where the core IR
says it, and the test that holds it.

For every class, `capabilities.classes` gives one shortest chain of calls
from a function of the list to the runtime function that has it, each
step `name (file:line)` of its call, so a reader sees why a class is
there.

## 1c. What it computes: F.model

With `nurl-cert certify --model`, a bundle of a program the checker
accepts also says what `main` computes and prints, when the program is in
the functional model's subset (`formal/F`; numbers of every width, `Vec`s
of numbers at the library's interface, `if`, loops with `break` and
`continue`, early returns, calls, a function that calls itself (its
model takes a depth; mutual recursion is not modelled), the runtime's
printers; one thread, no assumed functions). Each write of its output is
taken to complete: a write the system cuts short or refuses is not
modelled, and the claim's sentence says so. certify compiles the
sources again with `nurlc --emit-core=values` (Model.core: the core IR
that names every constant and operator, `docs/dev/CORE_IR.md` §8; its
compile must read the same source bytes as the first) and writes
Model.lean, which Lean checks in a run of its own:

```lean
def P : Prog := …                 -- the translation of Model.core (tolean.nu)
def VP : F.VProg := …             -- the same translation in its values mode
theorem vp_erase : F.VProg.erase VP = P := rfl
theorem pv_cert : C.certOK2B P entry 1 = true := by decide +kernel
def Model.«f» … : F.M Nat := do … -- one readable model a function
theorem Prog.model_main_eq :      -- F.run of VP from main ends as Model.main says
    F.retO (F.runO VP FUEL F.entryStore [] (F.callEntry m t)) t 0 = some Model.«main».go := by
  decide +kernel
```

- `vp_erase`: the program the value layer runs is the translator's own
  term, value by value: `F.VProg.erase` forgets each constant and
  operator to A2's `.any` and puts F.guard's panic point before each
  checked operator (`div`, `rem`, `shl`, `shr`; a print is an event that
  erases to the reads it makes). So `F.run_agree` (every run `F.run`
  computes is a run of `A2.Steps` of `P`) is about this `P`.
- `pv_cert`: the verified checker accepts `P`, so C.Cert's M.safe and
  M.leak hold of the program the model runs, as Cert.verdict's do of
  Program.lean's term. Model.core is a second IR of the same sources:
  its plain translation is not Program.lean's term word for word (it
  binds each constant to a name of its own, and has the panic points),
  so the claim states the checker's verdict on its own term.
- `Prog.model_main_eq`: the run of main ends as `Model.main` says, with
  the same result or the same panic, and the same bytes printed
  (`F.runO`, `F.runO_fst`). `Model.main` is Lean `do` code over F's
  operator table (`F.op2`, `F.op1`): what a reader reads the program
  for.

The claim is `F.model` (`Prog.model_main_eq`), after N.cap: `proved` when
Lean proves the three theorems on the standard axioms (whatever the
profile), else `open`, its reason why (not asked for, a construct the
value layer does not run, a program with threads or assumed functions,
Lean's first error). It rests on `lean-kernel` and the `functional-model`
ledger row. F's operator table is NURL's arithmetic as the runtime
computes it; that is tested (`tools/ncore/interp.sh`), not proved.

## 2. The bundle

```
prog.cert/
  manifest.json   statuses, coverage, hashes, versions, optional build, the trust ledger
  Program.core    nurlc's core IR of the program (--emit-core), the translation's input
  Program.ll      nurlc's LLVM IR of the program (when nurlc compiled it), Phase D's input
  Program.lean    the program as a term of formal/A2: fn0 … fnN, P, entry
  Claims.lean     the claims above, stated and proved; only when the checker accepts
  Elab.lean       Program.core as Lean data (C.Elab.IR) and the proof that Program.lean's
                  term is the one the kernel builds from it (Cert.elab); only for a
                  program in C.Elab's subset
  Drops.lean      Phase D (AGORA-1017): extracted D.FnCFG drop-path CFGs from Program.ll
                  and the Lean proof `Cert.drops_safe` via `D.checkCFGs_sound`; only when
                  the checker accepts and at least one own function validates
  Caps.lean       N.cap: the functions a run can enter (Cert.runs), the kernel's check that
                  the list is closed, and Cert.n_cap; only when Lean proves it
  caps.tsv        the capability table the classes were read with (stdlib/caps.tsv);
                  beside Caps.lean
  Model.core      F.model: nurlc's value-carrying core IR of the program
                  (--emit-core=values), Model.lean's input; only when F.model
                  is proved (with --model; certify removes both files otherwise)
  Model.lean      F.model: P, VP, vp_erase, pv_cert, the model and
                  Prog.model_main_eq; only when Lean proves them
```

- **Phase D (`Program.ll`, `Drops.lean`, and `B.bind`):** `nurl-cert` extracts a
  `D.FnCFG` for each supported own function directly from `Program.ll` in pure NURL
  (`packages/nurl-cert/src/llvm_ir.nu`, `tv_core.nu`, `tv.nu`), emits `Drops.lean`,
  and discharges `Cert.drops_safe` in Lean (`formal/D/Path.lean`; `formal/D/Tie.lean`
  has per-operation lemmas relating the path model to A2's frame semantics, not yet
  composed with a function's graph, so that a function's graph is its A2 body's is the
  extractor's, trusted: AGORA-1072). A `dropCFGs` literal of more than 2000 commas has
  `set_option maxRecDepth <n> in` before it, n = 4 × its commas + 512: past about 2400
  elements that differ Lean's elaborator recurses about three deep an element and stops
  at its default bound; the line is the extractor's, so verify makes it again from
  `Program.ll` (AGORA-1082). What it decides with, which types own
  memory, each callee's summary and which definitions an own function has (its
  `simd` tiers, every one checked), it reads from `Program.core`, never from the LLVM
  it checks (AGORA-1067); every function is walked, and an owned value it does not
  track at a hand-on, or one passed to a callee whose modes it does not know, makes
  the function `unsupported` (`formal/CLAIM.md`, Phase D). A program function
  with a loop that borrows a Vec or String is two definitions (AGORA-1165): `F.ctl`,
  its body, which takes the handle's control block, and `F`, which hands it on. Both
  are read in the handle form: `F.ctl`'s parameter `i8* … %x.ctl` as `%T %x` with
  its three entry lines, and `F`'s `%vcN.e/.z/.s` lines and the argument
  `i8* %vcN.s` as the `%T V` they were made from. Where a loop of `F.ctl` is
  entered, it states its blocks 24 dereferenceable bytes (`llvm.assume`, a
  `dereferenceable` bundle per block, in the order the rebuilds begin), what each parameter's
  `dereferenceable(24)` states already. That line is dropped wherever it stands after
  the rebuild, if its contents are exactly those blocks and that size. Its place is
  not checked: it holds at every point of the body, whose blocks are borrowed for the
  whole call. `F.ctl` is
  a definition of `F`, checked and called with `F`'s summary, as a `simd` tier is;
  what the core IR says of `F` (its sinks, lends, forgets, protected temporaries and
  arm bindings) is looked up under `F` for each of its definitions (`tv_def_of`).
  `F.ctl` is called from `F` alone, under its bare name, handed
  each of `F`'s parameters exactly as `F`'s header writes it, attributes such as
  a large struct's `byval` included.
  A function whose body names a global as nurlc never writes one (quoted,
  `@"..."`, or a callee parted from its arguments by blanks) is `unsupported`:
  each check by name would read it as another symbol.
  The reading is strict: any other shape of those lines leaves the function
  `unsupported`. Each entry in `coverage.functions[]` records `binary`
  (`proved-path-model`, `validated`, or `unsupported`) and `binary_reason`, and each
  M claim records `binary_status` (the aggregate across own functions) and
  `effective_status` (`assumed` when model claims hold, reflecting the assumed LLVM,
  linker, OS, and C runtime rows in the ledger). When built through `nurl --certify`,
  `nurl.sh` compiles the single LLVM IR module deterministically via stdin (`-x ir -`)
  to an object file and records `hashes.object` and portable `build: { cc, flags }`;
  `nurl verify --binary` re-compiles `Program.ll` with those flags and checks that
  the resulting object matches `hashes.object` byte for byte. The compiler and its
  switches come from the bundle, so `verify` runs them only when they are what
  `nurl.sh` records: a clang by its plain name (`clang`, `clang-<N>`, `cc`) and the
  switches `-O0`…`-O3`, `-Os`, `-Oz`, `-flto`, `-flto=thin`, `-Wno-override-module`
  and `-Xclang -opaque-pointers`; anything else fails the check without running
  (and `certify --obj` refuses it). nurl.sh passes nurlc's target switch on to
  certify (`--nurlc-target aarch64` or `no-cpu-dispatch`, recorded in
  `build.nurlc_flags`), so the IR certify compiles is the build's and the object
  is bound on every host for a clang build. A build with the zig backend,
  `--debug`, coverage or `NURL_SAN=1` binds no object: the bundle has no
  `hashes.object`, and `verify --binary` checks the binary's hash only.
  `Cert.drops_safe` states both halves of D3: every path to a return is safe and
  leak-free (`D.checkCFGs_sound`), and no finite run takes a failing step
  (`D.checkCFGs_prefix_sound`).

- **Program.lean** is made from Program.core by nurl-cert's translator
  (`packages/nurl-cert/src/tolean.nu`, on the one reader of the core IR,
  `coreir.nu`), with no other program in between: `nurl-cert translate
  prog.core` prints the same term with the checker's `#eval` frame. It
  began as the NURL port of a Python prototype, held to it byte for byte;
  that prototype is retired (AGORA-1048, no Python mirror of a NURL
  component). Its term is compared with formal/C's own elaborator,
  `elabIR`, over the corpus (`tools/ncore/elab_parity.sh`), and a bundle
  with `Elab.lean` has the kernel-built term (Cert.elab).
  `packages/nurl-cert/tests/translate_test.sh` holds the
  fail-closed cases (a core IR the translation cannot render is
  `unsupported`, never a term).
- **Program.lean** is held to the translator's grammar:
  - the lines `import C.Cert` and `open A2 C`;
  - for a deep term only, a third line `set_option maxRecDepth <n>`, with
    `n` exactly the bound the term's own nesting depth asks for
    (`cert_rec_depth`: 8 × the deepest nesting of parentheses + 128, where
    that is above Lean's default of 512; a long body needs about 2.7 × its
    depth, AGORA-1052, and a chain of calls with literal arguments about
    5 ×, AGORA-1075). A2 nests each statement over the
    rest of its list, so a long body is a deep term, and Lean's elaborator
    stops at its default bound (AGORA-1034). The line bounds only the
    elaborator's recursion. It is a function of the term, and any other
    value, any other option, or the line on a term that does not need it,
    is refused;
  - `def fn<k> : Fn := …`;
  - `def P : Prog := [fn0, …]`;
  - `def entry : Stmt := .letcall 0 <k> [] .skip`;
  - for a threaded program, `def spawns : List Nat := […]`;
  - for a conditional certificate (AGORA-1033, AGORA-1035), `def assumed : List Nat := […]`
    (the indices of the assumed functions, each holding a stub `.seq s .panic`
    whose signature, callees and `hasThru` come from the core IR; `Claims.lean`
    imports `C.Complete`, decides `C.certOK2BA P assumed entry 1` — or, for a
    threaded program, imports `C.Complete3` and decides
    `C.certOK3BA P spawns assumed entry 1`; a single-threaded one loads no A3
    (AGORA-1040) — and states
    `M.safe` and `M.leak` (and `M.race` for a threaded program) over every
    completion `P'` satisfying `C.Completes` and `C.AssumedOK` / `C.AssumedOK3`;
    each assumed function has a trust-ledger row `assumed-fn:<name>` and the
    memory-safety claims take status `assumed`);
  - terms built from constructors (`.name`), numbers, `true`/`false`, the
    fields of `Fn` and the punctuation `( ) [ ] { } , :=`.

  Nothing else passes. There is no comment, string, other name or
  non-ASCII character. So the file cannot declare an axiom, a notation, a
  macro or an instance that would change what the claims say
  (`packages/nurl-cert/src/shape.nu`).
- **Claims.lean** is a pure function of the profile and the program's slot
  count (`packages/nurl-cert/src/claims.nu`). `verify` writes it again and
  compares the bundle's copy byte for byte. A statement weakened, a proof
  replaced by `sorry`, or an axiom added is a difference.
- **Elab.lean** takes the translator out of the trusted path, for the
  programs `C.Elab.elabIR` covers (numbers; buffers of numbers: raw
  text, `String`s and `Vec`s of numbers; views: slices of `Vec`s of
  numbers, raw text viewed by `string_data`, `Vec`s of raw strings; and
  `foreach` and the changes of a `Vec` through a borrow, `vec_clear`,
  `vec_truncate`, `vec_reserve`, `string_push_str`, and a number stored
  at an index, `vec_set` and `vec_put`; stores to scalar globals;
  closures over numbers
  and buffers of numbers, their literals and calls through them; options
  and structs of those types, their literals, a struct's fields read
  through its pairs, an option's match; and structs with a `% Drop` of
  the program's own whose fields are of those types (raw text in a field
  a view), each value bound by a destructor frame (`.letd`) in a
  function's body: not handed back, assigned, returned by a call, given to
  a `sink` or `inout` parameter or held in another value; channels of
  numbers, `String`s and `Vec`s of numbers; and threads, A3's programs:
  spawned closures holding those by value, their spawns, joins and
  results, `C.Elab.elabIR3`, which builds the spawn wrappers too; and
  conditional certificates with stubs at `assumed`, `C.Elab.elabIRCond` /
  `C.Elab.elabIR3Cond` (AGORA-1036);
  `docs/dev/TRANSLATION_TRUST.md`, route (b), steps 2 and 4 to 10). Every
  certify program is in it. It is a pure function of
  Program.core (`cert_elab_lean`, `packages/nurl-cert/src/claims.nu`):

  ```lean
  import Program
  import C.Elab
  namespace Cert
  noncomputable def ir : C.Elab.IR := [ … ]   -- nurl-cert words of Program.core
  theorem «elab» : C.Elab.elabIR ir = some (P, entry) :=
    C.Elab.elabIs_sound _ _ _ (by decide +kernel)
  end Cert
  #print axioms Cert.«elab»
  ```

  A threaded program's (its Program.lean names its `spawns`) is
  `theorem «elab» : C.Elab.elabIR3 ir = some (P, spawns, entry) :=
  C.Elab.elabIs3_sound _ _ _ _ (by decide +kernel)`.
  (`elab` is a keyword of Lean, hence `«elab»`; Lean prints the name
  `Cert.elab`.)
  - The words are `nurl-cert words` (`packages/nurl-cert/src/words.nu`).
    Every word is a number (nurl-cert 0.4.0): `nat_lit 0x1`, then the
    word's bytes from its last to its first, two hex digits each, so
    256^k + Σ bᵢ·256^i for its k bytes. `C.Elab.wordOf` reads it back into
    the bytes (`wordOf_encB`, for every list of bytes), whatever they are:
    there is no escaping, and the file is ASCII. A core IR with a NUL byte
    has no words (they are made from the text up to the first NUL), and
    its bundle no Elab.lean. Until 0.3.0 every word was a string literal,
    and a core IR that was not well-formed UTF-8 had none; the numbers
    cost the kernel far less (`docs/dev/TRANSLATION_TRUST.md`, "the words
    as numbers"). A 0.3.0 bundle with Elab.lean does not verify with
    0.4.0 (`verify` makes Elab.lean again, and it is another file now):
    certify the program again.
  - A `sum` line outside every function is left out of the words when its
    name is none of the words of the other lines kept (0.4.0): `elabIR`
    looks a summary up only by a function's name, a callee's name or the
    function a `let … call f` calls, all of them words of those lines. A
    `sum` line with no name is kept (the reader refuses it), and so is one
    inside a function (a statement of its body, which `elabIR` refuses).
  - A library function (its file starts with `stdlib/`) whose `fn` flags
    say raw memory (bit 1) is left out of the words whole, when Lean's reader (`C.Elab.readFns`) would accept
    its records: its `fn` line's parameter count and each of its `v`
    lines. When it would not, its `fn`, `v` and `endfn` lines are
    printed, and the reader refuses the words as it refuses the whole IR.
    Where the term reads library bodies (it assumes nothing), a library
    function it takes in whose flags do not say raw memory (bit 1) is
    printed whole, its statements too (`cert_words`'s `bodies`,
    AGORA-1305, AGORA-1307).
    The translator reads the program's own functions' bodies, and a
    library function's body only where the term then assumes nothing
    (AGORA-1305; a body whose foreign calls are all foreign functions of
    numbers alone is whole, AGORA-1307). `elabIR` drops the other
    library bodies by the same test before it reads anything of them
    but those records, so it answers the same on the
    words as on every line (`tools/ncore/elab_parity.sh` compares the two
    over the corpus; the selftest over IRs the reader refuses).
    This came with nurl-cert 0.3.0: a 0.2.0 bundle with Elab.lean whose
    core IR has library functions does not verify with it (`verify`
    makes Elab.lean again, and it is another file now). Certify the
    program again.
  - certify writes it for a translated term that can be `elabIR`'s at
    all, and Lean checks it in the same run as Claims.lean (below).
    A term with a constructor `elabIR` never builds (the list
    `ELAB_CTORS` in claims.nu, read off formal/C/Elab.lean) cannot equal
    `elabIR`'s, so Lean is not asked: that skip is exact. Neither can a
    term that holds `.callc` or `.pack` (`ELAB_CLO_CTORS`) but no `.fn`:
    `elabIR` builds those only for a variable of a closure type, and every
    closure type has an interface whose first parameter is a `.fn`. (Until
    step 7 the list also held `.pair .fst .snd .prod`, which skipped a
    struct's term; a struct's term is now one `elabIR` builds.) For every
    other term Lean decides.
  - The bundle keeps Elab.lean when the checker accepts the program, Lean
    exits 0, and `Cert.elab` rests on the standard axioms only. Otherwise
    it is deleted, and the bundle is as before, its term the translator's.
  - With it, `M.safe` and `M.leak` are about the term the kernel built
    from Program.core's words. The `translation` row is replaced by what
    is left of it: `core-ir-words` (nurlc's core IR and the split into
    words) and one row per encoding the term uses (`enc-…`, below).
- **How Lean checks a bundle.** The bundle holds the three modules, which
  a person can check with lake the module way: Program.lean compiled to
  its olean, then Claims.lean and Elab.lean against it. certify and
  verify check them in one Lean process instead, one file made in the
  work directory (`cert_lean_check`, packages/nurl-cert/src/lean.nu):
  `module`, then `import C.Cert` (and `import C.Cert3` for a threaded Claims.lean,
  `import C.Elab` with Elab.lean); `section`, `open A2 C`, Program.lean's
  definitions, `end`; Claims.lean without its imports; Elab.lean without
  its imports. The file means what the modules mean:
  - Program.lean's grammar (shape.nu) allows only its two first lines,
    `import C.Cert` and `open A2 C`, exactly, a deep term's
    `set_option maxRecDepth` with the one value its depth asks for, then
    definitions: no other option, notation, instance, namespace or
    attribute. So its definitions read
    the same inline as imported, and the `section` ends its `open` before
    the claims, as the end of its module does;
  - Claims.lean and Elab.lean are the templates byte for byte (certify
    writes them, verify compares them before Lean runs);
  - only lines checked to be exactly the expected ones are left out
    (Program.lean's two lines; Claims.lean's `import Program`, and a
    threaded one's `import C.Cert3`; Elab.lean's `import Program` and
    `import C.Elab`, each after nothing but comments); any other shape is
    refused;
  - no `.olean` passes from one process to the next, so a planted
    `Program.olean` is no longer an attack surface.
  - the file is a Lean module (AGORA-1043), as formal/'s are, so Lean
    loads only what formal/'s modules make public: their definitions,
    with their bodies (each file's `@[expose] public section`), and their
    theorems' statements, not their proofs, nor Lean's own private
    parts. The kernel checks the claims against the same definitions; a
    proof in formal/ is checked once, when formal/ builds. The claims
    are the module's private declarations, so `#print axioms` names
    `Cert.m_safe` `_private.All.0.Cert.m_safe`, and certify reads either
    name. Over the 62 certify programs, certify's peak memory fell by
    38.5 % (a program's median 649 → 386 MB) and its time by 3.6 %.

  Lean runs it with `--json`, so every message, `#print axioms` output
  included, comes with its file and line. A message is placed by its own
  line, not by where it comes in the output. A message from the line
  where the Elab.lean part starts on is Elab.lean's; any other is
  Program.lean's or Claims.lean's. Output that cannot be placed (not one
  of Lean's messages, another file's, a message with no line, anything
  on stderr) counts as an error of the claims' part, so it fails closed.
  A message is read whole. Lean breaks a list of axioms too long for 120
  columns after every comma (the name of a `native_decide` axiom alone
  makes it so), and a report counts only in one of Lean's two forms:
  `'<name>' does not depend on any axioms`, or `'<name>' depends on
  axioms: [<list>]`, the list closed by the message's end. A report in
  any other form, or two reports of one name that differ, is no report,
  and the claim is `open` (AGORA-1070: read by its first line, such a
  list was its first axiom, `propext`).
  An error of the claims' part is an error or a refusal, as with the
  modules. An error of the Elab.lean part alone means only that
  `Cert.elab` is not proved (no Elab.lean; the translation row the
  translator's). `Cert.elab` still counts only on
  an exit 0 and `#print axioms` listing the standard axioms. A run that
  ends any other way (killed, out of memory) with no error of Lean's in
  the claims' part is run again once without the Elab.lean part: the
  claims count if that run passes, and `Cert.elab` is not proved, so
  certify writes no Elab.lean and verify of a bundle that holds one fails.
  certify prints why a candidate has no `Cert.elab`
  (`Cert.elab not proved: …`). The selftest
  checks three bundles both ways (verdict, each claim's axioms,
  Cert.elab), a candidate whose Elab.lean part fails (accepted, no
  Elab.lean), the refused programs of the subset (their claims refused
  beside an Elab.lean part the kernel proves), and a refused program's
  term in a bundle with Elab.lean (verify fails on the claims). A refused `Cert.elab` costs little: `C.Elab.elabIs` is
  irreducible to the elaborator (not to the kernel), so `decide +kernel`
  does not re-reduce it to explain the failure, which on a real core IR
  took tens of GB.
- **Refused and unsupported programs** get a bundle with no Claims.lean,
  and their `M.safe` and `M.leak` are `open`. A bundle is written whole:
  certify first deletes the old Claims.lean, Elab.lean and manifest.

## 3. Claims and statuses

| status | meaning |
|---|---|
| `proved` | a theorem about this program, kernel-checked, standard axioms only (profile `kernel`) |
| `validated` | decided by compiled code (profile `fast`: `native_decide`); its compiled-code axiom is listed |
| `assumed` | rests on a ledger row, not on a theorem (`M.unsafe`: nurlc's `--unsafe-report`) |
| `open` | not proved: the program is refused or unsupported, or Lean did not check it; NOT PROVED |

A claim's status is read off what Lean reports for it: the axioms
`#print axioms` lists. It is never written down from what was intended.
Under `kernel`, a claim is `proved` exactly when it rests on the three
standard axioms. Under `fast`, it is `validated` when the rest is the
axiom `native_decide` adds (`Cert.verdict._native.native_decide.ax_…`),
and that axiom is in the list: the profile decides by compiled code, so
a list without it is not the list of that proof. Anything else is `open`.

Each claim names its premises, which are ledger rows. A claim's effective
status is the weakest on that chain. `M.safe proved` reads: proved for the
program's term in the model; the term's link to the source rests on the
translation, and the link to the binary on LLVM and the linker.

## 4. manifest.json

```
schema      "nurl-cert/3"
tool        { name, version }
profile     "kernel" | "fast"
program     { source, verdict: accepted | refused | unsupported | error, reason, slots }
claims      [ { id, lean, status, sentence { en, fi }, reason, axioms [..], premises [ledger ids] } ]
            M.safe, M.leak, (a threaded program) M.race, M.unsafe, N.cap, then F.model,
            in this order
coverage    { functions: [ { name, file, line, lines, status, reason } ], <status>: count }
hashes      { sources: [ { path, sha256 } ], core_ir, llvm_ir?, program_lean?, claims_lean?,
              elab_lean?, caps_lean?, caps_tsv?, model_core?, model_lean?,
              binary?: { path, sha256 } }
capabilities? { runs [..], functions: [ { index, name, classes [..] } ],
              classes: [ { class, chain [..] } ] }      (N.cap proved)
versions    { nurlc, formal_tree, formal_commit, lean_toolchain }
ledger      [ { id, what, why, where, vouches, claims [..] } ]
```

- `program.verdict` `refused`: the checker refuses the program. Lean says
  so when it explains a failed `decide +kernel` ("… is false"), by reducing
  the proposition again in the elaborator. Where that explanation fails
  too, on a term too deep for the elaborator, only the kernel's own
  mismatch is left, and it would also be what a reduction that got stuck
  leaves. So certify then proves the refusal in a Lean run of its own
  (`C.certOK2B P entry 1 = false`, or A3's, by `decide +kernel`). The
  reason then reads `… is false, proved by the kernel`, and without that
  proof the verdict is `error` (AGORA-1034).
- **Names, not paths** (AGORA-1032). A bundle is made on one machine and
  read on others, so it names no file by a path of the machine it was made
  on. The program's root is the directory the build compiles from, `--root`
  or the working directory: a package's root, whose `deps/<name>/` holds its
  dependencies. certify runs nurlc there, with `$NURL_STDLIB` set to
  `--stdlib`, so every import resolves as the build resolves it. Every
  file is then named as nurlc names it, in the core IR, its records and its
  unsafe report, and in `program.source`, `hashes.sources` and
  `coverage.functions`. A file of the library is `stdlib/…`. Any other file
  is its path relative to the root, `/` between its parts: `src/main.nu`,
  `deps/<name>/src/x.nu`. The `stdlib/` prefix is how the translator,
  `nurl-cert words` and `C.Elab.elabIR` tell the library's functions from
  the program's. A program, or a file it imports, that does not lie under
  the root certifies nothing. Neither does a root that holds a `stdlib/`
  of its own other than the library's. nurlc resolves `stdlib/…` in
  `$NURL_STDLIB` only and trusts no other tree (AGORA-1050), and it refuses
  to name a file outside the library `stdlib/…`. The refusal stays as
  defence in depth. The library's files
  are always hashed from `--stdlib`. verify fails a bundle with a name that is
  absolute, holds a `\` or `:`, or climbs out with `..`. So one package
  gives the same bundle wherever it lies on a machine. Across hosts, the
  names, Program.core and the Lean files depend on no machine either: for
  the 40 packages compared on Linux and Windows they were byte-identical,
  and the manifests differed only in `hashes.llvm_ir`, the hash of the host
  target's LLVM IR. `verify` reads the sources under its own root (`--root`, else
  the working directory), the library's from `--stdlib`.
  `hashes.binary.path` is the binary's file name only.
- `coverage.functions[].lines`: the lines a function spans, from its first
  line to the next function's in the same file, the last one to the
  file's end. certify counts it from the bytes nurlc compiled, so
  `nurl-cert coverage` makes the table from the bundles alone.
- `hashes.sources`: every file the compile read, hashed as the bytes
  nurlc compiled. `nurlc --list-sources=TAG` prints each snapshot it
  reads on stderr: a line `source:TAG <length> <name>`, then the
  bytes, then a newline. TAG is fresh and random per run, so no line a
  diagnostic quotes from a source can pass for a record. A path holding a
  newline stops the compile. certify hashes those bytes and requires each
  file on disk to hold them still; a file changed during the run
  certifies nothing. So the hashes are of exactly the bytes that made
  Program.core, and `verify`'s re-hash of the files checks those bytes.
- `hashes.llvm_ir` is the sha256 of nurlc's LLVM IR, with no flags, for
  the program. It is absent when nurlc refuses to compile the program.
- `hashes.binary` is present when `--binary` was given.
- `hashes.elab_lean` is present exactly when the bundle has Elab.lean,
  and records the case: with it, the ledger has `core-ir-words` and the
  encodings' rows in place of `translation` (below), and verify requires
  the file.
- **Schema.** `nurl-cert/3` (AGORA-1022) adds the claim `F.model` after
  N.cap, `hashes.model_core` and `hashes.model_lean` (present together,
  exactly when F.model is proved) and the `functional-model` ledger row
  (in every bundle; the `lean-kernel` row backs F.model too when it is
  proved). Bundles written under `nurl-cert/2` must be re-certified with
  `nurl-cert certify`; the repository holds none.
- `nurl-cert/2` (AGORA-1033) added conditional certificates
  (`def assumed : List Nat := […]` in `Program.lean`, `C.certOK2BA` and
  `C.Completes`/`C.AssumedOK` claims in `Claims.lean`, `assumed-fn:<name>`
  trust-ledger rows, and `assumed` status on `M.safe`/`M.leak` when any
  function is assumed), and (AGORA-1013) `N.cap` after `M.unsafe`, with
  `capabilities`, `hashes.caps_lean` and `hashes.caps_tsv`. Bundles written
  under `nurl-cert/1` must be re-certified with `nurl-cert certify`.
- `capabilities`, `hashes.caps_lean` and `hashes.caps_tsv` are present
  exactly when N.cap is proved (or, in a conditional bundle, `assumed`).
  Otherwise N.cap is `open`, its sentence says it is not claimed, and it
  rests on `claim-definitions` alone. `capabilities.runs` is Caps.lean's
  list; `functions` gives each of the program's functions in it with the
  classes its calls reach; `classes` gives each class of the claim with
  its chain.
- `versions.formal_tree` is the sha256 of a listing with one line
  `<sha256>  <path>` per file of `formal/`, in byte order of the paths:
  every `.lean` file, plus `lakefile.toml`, `lean-toolchain` and
  `lake-manifest.json`, and not `.lake/`. `verify` refuses another tree.
  `.lake/` is not hashed, but it is bound to the tree: Lean reads the
  modules only after `lake build` has made them from the sources hashed
  (see above). So neither certify nor verify checks claims against a build
  older than the tree the bundle names.
  `formal_commit` is informational.
- `coverage.functions`: the program's own functions in the core IR (not
  the standard library's), each with its own status (AGORA-1015):
  - `unsupported`: the translation does not cover it, and `reason` says
    why. The translation goes on past such a function, so every one of
    them is listed, not only the first. The program is still refused with
    the first one's reason: the claims of a program with an unsupported
    function are `open`.
  - `error`: the translation stopped on an internal error in it, or did not
    reach it after one (`reason` names the function it stopped in).
  - `open`: the translation covers it, but not the whole program, so no
    claim is proved for it (`reason`: `translated; the program is not: …`).
  - otherwise the program's: `proved` or `validated` when it is accepted,
    `conditional` when it is accepted conditionally (every M claim
    `assumed`: what is proved of the function holds only if the assumed
    functions follow their summaries; AGORA-1069), `refused` when the
    checker refuses it.

  The counts beside `functions` are per status. `verify` makes the
  statuses, the reasons and the counts again (see §5). `nurl-cert coverage
  DIR` sums the bundles `DIR/*.cert` into one Markdown table: the programs
  by verdict, the functions by status (`conditional` in a column of its
  own) by count and by the source lines they span, and the reasons of the
  unsupported ones, most frequent first.

### The trust ledger

One row per thing the claims rest on and do not prove:

| id | what |
|---|---|
| `lean-kernel` | the Lean 4 kernel and the pinned toolchain |
| `lean-compiler` | (profile `fast` only) the Lean compiler, which computes the verdict |
| `claim-definitions` | the claims' definitions, A2's semantics (`formal/CLAIM.md`) |
| `translation` | (without Elab.lean) the step from source to term, `nurlc --emit-core`, then nurl-cert's translator (`packages/nurl-cert/src/tolean.nu`) |
| `core-ir-words` | (with Elab.lean, in place of `translation`) `nurlc --emit-core` and the split of Program.core into words (`words.nu`; verify makes Elab.lean again from Program.core); the term itself is the kernel's (`Cert.elab`) |
| `enc-…` | (with Elab.lean) one row per encoding of `C.Elab.elabIR`'s the term uses, how a part of the core IR is read as the calculus, each argued by its design note (`docs/dev/TRANSLATION_TRUST.md`, "The encodings"): `enc-numbers` (always), `enc-raw-text`, `enc-shapes`, `enc-destructors`, `enc-closures`, `enc-threads`, `enc-channels`, `enc-cells`, `enc-summaries` (the walk's summaries read into the term). Certify and verify read which off Program.lean's constructors (`cert_enc_ids`), generously: a row may be named where its encoding is not used, never left out where it is |
| `library-summaries` | the standard library as the term has it, A2 primitives and declared summaries; each library summary used by the program has a refinement theorem in `formal/B/Summaries.lean` (`proved`), or is listed below as modelled without one (`model`) or as `assumed` (`formal/B/SUMMARIES.md`, AGORA-1014, AGORA-1072) |
| `lib-summary:<name>` | one row per standard-library summary used by the program's non-assumed functions, read mechanically from `formal/B/Summaries.lean` (status `proved`: the row holds a refinement, `B.Refines`: from related states the function's Phase B model does not go wrong, the A2 form the row shows in `B.summaryTable` steps, and the results are related; that the form shown is the one the translation writes for a call is the translator's, trusted, and `formal/Check.lean` does not check it; `model`: a Phase B model exists, its refinement to that form is not stated, which is no row today, AGORA-1072; or `assumed`); `assumed` and `model` rows are also named in the `premises` chain of `M.safe` and `M.leak`, and of `M.race` for a threaded program (not of `M.unsafe`), and `verify` fails closed if any summary has no row or mismatches (bundles issued before AGORA-1014 must be re-certified with `nurl-cert certify`) |
| `llvm`, `linker`, `os`, `c-runtime` | the path from the IR to a running binary |
| `drf-sc` | (a threaded program) the C11 / LLVM memory model's DRF-SC guarantee, for `M.race` |
| `unsafe-report` | `M.unsafe` is what nurlc's `--unsafe-report` says (Program.core's `unsafe` records are its lines) |
| `unsafe-<n>` | one row per line of that report, as Program.core's `unsafe` records hold it (certify refuses a nurlc whose records and report differ, one from before the records): each `unsafe` function, `unsafe % Send` / `% Sync` assertion and foreign-declaration claim of the program. Each is a premise of `M.safe`, `M.leak` and (a threaded program) `M.race`, and of N.cap where it is claimed (AGORA-1068); an `unsafe` function is an assumed function too, with its `assumed-fn:<name>` row |
| `caps-table` | (N.cap proved) the capability table, `stdlib/caps.tsv`: what each runtime function does |
| `caps-attribution` | (N.cap proved) the core IR's calls as what a function does, through the library's bodies |
| `caps-binary` | (N.cap proved) the binary does only what its model does, which rests on `M.safe` and the code generator |
| `functional-model` | (F.model proved) the program's functional model: `nurlc --emit-core=values` (Model.core) and nurl-cert's values-mode translator (`packages/nurl-cert/src/tolean.nu`, `packages/nurl-cert/src/fmodel.nu`) make Model.lean's term and the model `Prog.model_main_eq` relates it to; the kernel proves that relation, not that the values IR is the program's |

A bundle with no `unsafe-<n>` row and `M.unsafe` assumed has no
hand-vouched code of its own. Apart from the translation (its core IR,
words and encodings, with Elab.lean), it rests only on the toolchain and
the library. Each claim's premises name the same rows.

## 5. verify

`nurl verify prog.cert [--binary prog] [--rebuild]` checks, and prints
`ok` or `FAIL` for, each of the following:

- the schema and the profile;
- the manifest's shape:
  - the schema's top-level members, and no others;
  - every required field;
  - the claims in the template's order, with its ids, theorems, sentences
    and premises;
  - the trust ledger exactly as certify writes it for this profile and
    these unsafe rows. A dropped or reworded row does not verify;
  - that Program.core is of the core IR's format 2 (`version 2`: its
    `init` and `unsafe` records are there; certify refuses a nurlc that
    prints an older format);
  - the `unsafe-<n>` rows, the claims' premises that name them and
    M.unsafe's sentence made again from Program.core's `unsafe` records,
    not from the ledger (AGORA-1068, AGORA-1069 item 1): a bundle that
    lost a row together with its premises, or whose M.unsafe says "no
    hand-vouched code" over a program that has some, does not verify.
    Program.core is the hashed input the term is made of, and `--rebuild`
    makes it again from the sources;
  - an `unsafe` record for every `unsafe` function of the program's own
    that Program.core holds (the `fn` line's flags, which the elaboration
    reads: such a function is one of the term's assumed functions).
- the hash of every source file, of Program.core, Program.lean and
  Claims.lean, and of Elab.lean when the manifest records it;
- F.model: with `hashes.model_lean`, the hashes of Model.core and
  Model.lean, that Model.lean is the one `fmodel` writes of Model.core,
  byte for byte (its term, model and statements made again), and that
  Lean proves pv_cert, vp_erase and Prog.model_main_eq again on the
  standard axioms, the ones the claim lists (Lean is not run on a
  Model.lean that failed one of the checks before it); without it, that
  neither file is there and the claim is `open`;
- that the bundle has Elab.lean when the manifest records
  `hashes.elab_lean` (and the program is accepted), and none otherwise;
- that the `formal/` tree is the pinned one;
- that the bundle names no machine's paths: every file relative to the
  program's root, and no `reason` (the program's, a claim's, a function's)
  with a word that starts `/`, `\` or a drive. Lean's messages name the
  combined file `.build/All.lean`, relative to the bundle;
- the binary, when given; and when that binary is a WebAssembly module
  (`\0asm`) and the bundle has N.cap, its import section (section id 2) is
  parsed and every function import is checked against the classes N.cap
  names (using the bundle's `caps.tsv` for `env` imports and the WASI /
  `nurl_net` / `canvas` / `audio` / `wasi` mappings, failing closed on
  unknown imports or malformed wasm; AGORA-1038);
- Program.lean's grammar and the slot count;
- Claims.lean against the template, byte for byte;
- with Elab.lean: Elab.lean against the one made from Program.core
  (its words and the template), byte for byte;
- with N.cap proved: the hashes of Caps.lean and caps.tsv; the list, the
  classes and the chains made again from the bundle's own Program.lean,
  Program.core and caps.tsv, against `capabilities`; Caps.lean against
  the template over that list, byte for byte; N.cap's sentences against
  the classes made again. Without it: no Caps.lean and no `capabilities`,
  and N.cap open;
- that Lean, on `formal/`'s build of the tree's sources (`lake build`
  first), checks Program.lean and Claims.lean again, and, with
  Elab.lean, that it proves `Cert.elab` again with the standard axioms
  only, and, with Caps.lean, that it proves `Cert.n_cap` again. Lean is run only when every check above passed: it runs code
  while it elaborates a file, so a file the grammar, the template or a
  hash refused is never handed to it. A run counts only when Lean exits
  0;
- for each claim, that the manifest's status and axioms are what Lean
  reports now;
- that `M.unsafe` is `assumed` (or `open` with no LLVM IR);
- `coverage.functions`, made again from the verdict, the M claims'
  statuses Lean has just reported and Program.lean's assumed functions:
  in an accepted program every function has the program's status and
  reason (a conditional program's assumed ones `unsupported`); in one not
  accepted none is above `open` (a refused one's are `refused`). The
  counts beside them are exactly what the functions add up to;
- that N.cap follows M.unsafe, that F.model follows N.cap (open or
  not), and that nothing is claimed beyond F.model.

For a refused or unsupported program it checks instead that there is no
Claims.lean and that no claim is above `open`. The exit code is 0 only
when every check passes.

`packages/nurl-cert/tests/nurl-cert_test.sh` is the selftest, and CI runs
it (`certify.yml`). A fresh bundle verifies, and `verify`
fails, naming the check, on each of these edits:
- one source byte changed;
- a claim's status edited in the manifest;
- a theorem's statement weakened in Claims.lean;
- `sorry` put in Claims.lean, or an axiom added to Program.lean;
- the wrong binary given;
- in a bundle with Elab.lean: another scalar program's Program.lean
  swapped in, with its hash updated (on `Cert.elab`); Elab.lean
  deleted with the manifest kept; its words or its theorem edited, its
  hash updated; code put in it (Lean never runs it);
- in a bundle with N.cap: the list emptied in Caps.lean and the manifest;
  caps.tsv edited (a print called pure), its hash updated or not; a class
  dropped from `capabilities`; the sentence edited; Caps.lean removed
  with N.cap still proved; Caps.lean's check weakened. And, outside verify,
  the kernel itself refuses a list that leaves out a function the program
  calls (`Cert.runs_closed`);
- a claim's reason naming the machine's path of the bundle's Lean file,
  or a drive.

And with a source of `formal/` changed after its build (a theorem that
does not hold appended to `C/Cert.lean`, no rebuild), certify proves
nothing and says why (`formal/'s build of … is not its sources' and lake
could not make it`), where it used to check the claims against the old
build. Its reasons name no machine's path.

Seeded programs get exactly the classes their reachable calls have: a
print in `main`, behind a closure, in a destructor and in a spawned
thread is claimed, and a print in a function nothing calls is not (the
function is not in the list).

A bundle downgraded honestly verifies: Elab.lean removed, its hash
dropped, and `core-ir-words` and the encodings' rows the translator's
`translation` row again, in the ledger and in each claim's premises.
That is expected. It is the weaker bundle, and its ledger says so. With
the kernel's rows kept, it does not verify.

Without Elab.lean, a plain `verify` cannot tell whether Program.lean is
the source's term or a well-formed term of some other program with every
hash updated: the translation is a ledger row. With Elab.lean it can, for
the step from Program.core on: the kernel refuses any term but the one
`C.Elab.elabIR` builds from Program.core's words. `verify --rebuild` checks
the whole step where nurlc and the translator are at hand: it runs
`nurlc --emit-core` on the recorded sources, from the program's root, and the translator on
Program.core again, and compares both byte for byte; with Model.core in
the bundle, it runs `nurlc --emit-core=values` on the same sources too
and compares its output with Model.core byte for byte. The selftest swaps
another program's term into a bundle without Elab.lean: plain verify
passes it, and `--rebuild` refuses it. The same holds of Program.core's own
records: what a plain `verify` checks against them (the `unsafe-<n>` rows,
M.unsafe's sentence, the refusal of an `init` record) is checked against
the Program.core the bundle carries. Its records are words of Elab.lean,
so one that lost a record, with its hash updated, is refused (the
selftest drops a `% Send` record); one with Elab.lean made again from it
too, and every hash updated, is refused by `--rebuild`, which makes
Program.core again from the sources (the selftest certifies the program
without its `% Send` assertion, puts it back in the source and the
source's hash in the manifest: plain `verify` passes that bundle,
`--rebuild` refuses it).
Signing a bundle (an in-toto statement) is out of scope.

## 6. Cost

Measured over the 58 programs of `tools/ncore/certify/` (34 accepted, 24
refused), one at a time, on an x86-64 Linux host (AGORA-1019):

- `nurl --certify` against the plain build (`nurl.sh`, the cache off), for
  the 34 accepted programs:
  - time: median 2.0×, range 1.4× to 38.2×;
  - peak RSS: median 6.7×, at most 27.2×.
- A whole certify takes 0.84–1.4 s per program. Most of its memory is
  Lean holding formal/'s A2 and C environment (about 0.6 GB), whatever the
  program.
- The kernel decides the verdict in 0.39–1.05 s for 57 of the programs.
- The stress program `joins_each_freeing_a_different_vec` (22 joins)
  takes 18.5 s and 2.4 GB under the kernel, against 1.6 s under `fast`.
  Splitting it per function would not help: it is one function.
- Plain `decide` (elaborator first) runs out of recursion depth on it.
  That is why the kernel profile uses `decide +kernel`, which is also the
  fastest kernel route on every other program (0.41 s against 0.62 s on a
  typical one).

Elab.lean costs little. At step 3 (AGORA-1029), over the 62 certify
programs, one at a time, best of 3, certify took 79.2 s against 78.6 s
before (+0.8 %). With step 4's larger subset and its one Lean process a
program it takes 82.1 s against 83.9 s (−2.1 %). Step 5 covers 13 more
of them, which now each have an Elab.lean part (+0.3 to +0.8 s a
program; 8 of them are refused, and spend it too), and leaves the
library's functions out of the words whole, which makes the other 49
7.2 s faster: 81.3 s against 80.8 s (+0.6 %). Step 6 covers the 13
closure programs, which now each have an Elab.lean part (+0.19 to +0.63 s
a program; 5 of them are refused, and spend it too), and prints the words
as numbers, not string literals (the kernel builds a string literal's
bytes one `push` at a time, quadratic in its length), and leaves out the
`sum` lines no other word names: the other 49 are 5.6 s faster, and in
all certify takes 77.1 s against 77.8 s (−0.9 %). Step 7 covers the 6
struct and option programs, which now each have an Elab.lean part (+0.11
to +0.39 s a program; 2 of them are refused, and spend it too), and makes
`elabIR` cheaper (a drop's check read as bits, a list's `ret` looked for
once): the other 56 are 1.55 s faster, and in all certify takes 80.0 s
against 80.2 s (−0.2 %). Lean is asked only for a term that can be
`elabIR`'s; `docs/dev/TRANSLATION_TRUST.md` (steps 3 to 7 and "the words as
numbers") has the numbers, peak memory included.

N.cap costs certify neither time nor memory: over the 62 certify programs,
one at a time, best of 3 alternated runs against the nurl-cert and
`formal/` of main 011e9589d (each tree a fresh copy, so neither has its
build's page cache state), certify takes 64.56 s against 65.10 s (−0.8 %,
the median program 10 ms less; a second such run, after the last formal/
change: 58.98 s against 60.01 s, −1.7 %), and the sum of the peak RSS is
the same within the runs' noise (about ±0.1 %): −0.04 % and +0.02 %
(41.84 GB against 41.85 GB; the largest peak 2.532 GB against 2.532 GB),
−0.66 % and −0.50 % over the 7 threaded programs, +0.04 % and +0.09 % over
the 55 single-threaded ones. What N.cap adds, Lean's check of Caps.lean (about 20 ms a program,
the kernel's check of the list and elaborating `Cert.n_cap`) and the 4.3 MB of
`formal/`'s build its proof loads (`A2.Reach`, `C.Caps`; no wildcard case in
the definitions they unfold, whose equation lemma would negate every other
constructor), certify gets back:
nurlc's second compile (the LLVM IR and the unsafe report, which go only
into the manifest) runs on a thread while the translation and Lean run;
Lean runs with two worker threads, not one per core (a check's parallel
parts are few: alone, −3.0 % time and −0.34 % peak RSS); the core IR's
calls are read in one scan, and `formal/`'s commit from git's files, not a
`git` process; and a certificate's imports carry no witness program any
more (`C/ElabWitness.lean`, `A3/ClaimWitness.lean` and the others the
changelog names: an accepted program loads 1.7 MB less of `C.Elab`, a
threaded one 17 MB less in all). A single-threaded program's Caps.lean
loads no A3 (`C.Caps3` is apart).


F.model (AGORA-1021, AGORA-1022, AGORA-1111) costs certify nothing when it
is not asked for. The whole work was measured against its base de98c1b on
one machine. Both nurl-cert builds came from the same compiler and ran
against the same `formal/`, base first, then the change:

- nurlc: `docs/dev/CORE_IR.md` §8.6. An ordinary compile emits the same
  bytes (LLVM IR and `--emit-core`), so a program's binary runs exactly as
  before. Compile time 6.24 s against 6.35 s, the same peak memory.
- nurl-cert `translate` over the 77 certify programs' core IR: the same
  output bytes, 0.166 s CPU against 0.190 s (median of five), the same
  peak RSS (13.2 MB).
- `nurl-cert certify` without `--model`, over the 77 certify programs:
  98.7 s CPU against 102.2 s (median of three, −3.4 %), the same 44
  certified.
- `formal/`: F/Loop.lean and F/Call.lean add 2.9 s CPU to the build.
- `--model` costs what Lean's check of Model.lean costs, from 2 s
  (`while_loop_summing`) to 8 s (`int_recursion_early_return`, a recursive
  model run at depth `2 ^ 64`). The equations for every argument are not
  part of a bundle. `tools/ncore/fmodel.sh` proves them: 15 s to 140 s
  each.

Without `--certify`, nothing changes:
- `--list-sources=TAG` is off by default;
- 2120 programs compile byte-identical (compiler/tests, the certify
  programs, examples);
- the self-compile is neutral within codegen noise: +0.056 % instructions
  at -O2 (25.669 G → 25.683 G) and −0.07 % at -O0, where layout does not
  count (84.321 G → 84.261 G), with the same peak RSS (186 MB). Both
  compilers were built by the same compiler and link.

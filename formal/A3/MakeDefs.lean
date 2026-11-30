module

public import A3.Defs

@[expose] public section

/-! A3.6 — the make phase: the definitions.

What `Make.lean` proves of a program's module globals is stated with
these: a global's declaration (`Decl`, `declTy`, `DeclsOK`), the thread its
`make` runs on (`makeStmt`), the make phase run so far (`Made`), and the
right-hand side a statement's next step evaluates (`NextRhs`).

They are a module of their own (AGORA-1058) so that a threaded program's
certificate check (`C.Cert3`) loads what its claims say — these and
`Defs.lean` — without the modules their proof reads. -/

namespace A3

open A2

/-- A right-hand side a statement's next step evaluates: a binding's, an
    assignment's or a destructor binding's, at the redex. -/
def NextRhs (s : Stmt) (r : Rhs) : Prop :=
  ∃ K x k, Redex s K (.letv x r k) ∨ Redex s K (.assign x r) ∨ ∃ f, Redex s K (.letd x f r k)

/-- A3.6: a module global's declaration, `: T g ( make )`: its `make`, a
    function of the program, and its declared type. -/
structure Decl where
  make : Nat
  ty   : Ty

/-- The declarations' global type environment: global `g` is the `g`-th
    declaration. -/
def declTy (D : List Decl) : GTy := fun g => (D[g]?).map Decl.ty

/-- Each declaration's `make` takes no parameter and hands back an owned
    value of a type that synchronises itself (`Ty.sync`: a `Locked`, an
    `RwLocked`, a `Mutex`, an `Atomic`, a `Channel`, or an `Arc` of no library
    handle). -/
def DeclsOK (P : Prog) (D : List Decl) : Prop :=
  ∀ (g : Nat) (d : Decl), D[g]? = some d → d.ty.sync = true ∧
    ∃ fn, P[d.make]? = some fn ∧ fn.params = [] ∧ fn.resTy = d.ty ∧ fn.resOwn = true

/-- The thread global `g`'s `make` runs on: the call, its result into
    variable 0, then the hand-over point, which never runs: the make phase
    stops the thread there and moves the result into the global (`Made`).
    The hand-over point is an assignment to 0 of a read of the global at its
    declared type, so the thread's typing there says that 0 owns a value of
    that type (`handOver_inv`). -/
def makeStmt (g : Nat) (d : Decl) : Stmt := .letcall 0 d.make [] (.assign 0 (.glob g d.ty))

/-- **The make phase**, run so far: the first `i` globals are made.  Global
    `i`'s `make` runs on its own thread from the store the earlier ones left
    (`Cfg.start G`), the program's thread steps and sweeps, up to the
    hand-over point; its result moves into global `i`, and the next one runs
    on that store.  (A `make` that spawns a thread never reaches a
    configuration of one thread at the hand-over point: the phase models
    single-threaded `make`s.) -/
inductive Made (P : Prog) (spawn : Nat → Bool) (D : List Decl) : Nat → Globs → Prop
  | nil : Made P spawn D 0 Globs.empty
  | make {i : Nat} {d : Decl} {G : Globs} {C : Cfg} {st : Var → Option Slot} {nv : Nat} {o : Bool} {v : Val} :
      Made P spawn D i G → D[i]? = some d → Reach P spawn (Cfg.start G (makeStmt i d) 1) C →
      C.ths = [⟨st, nv, .scope 0 (.assign 0 (.glob i d.ty))⟩] → st 0 = some ⟨o, some v⟩ →
      Made P spawn D (i + 1) ⟨C.alloc, C.nid, C.blk, upd C.gl i (some v), C.taken⟩

end A3

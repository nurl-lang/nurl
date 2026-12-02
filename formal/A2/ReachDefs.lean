module

public import A2.Invariant

@[expose] public section

/-! A2 — the functions a run can name: the definitions (AGORA-1013).

What `Reach.lean` proves is stated with these: the names of a value, of
the blocks and of the store (`PkgFns`, `DeadFns`, `BlkFns`, `MemFns`), of
a right-hand side, a statement and a function (`Rhs.fnsIn`, `Stmt.fnsIn`,
`Fn.fnsIn`), a set closed under the program's names (`ProgFns`), and two
programs that agree on a set (`Agree`).

They are a module of their own (AGORA-1058) so that a certificate's check
of `N.cap` (`C.Caps`) loads what its claim says — these and the
semantics — without the modules its proof reads. -/

namespace A2

/-! ### Values, blocks and the store -/

/-- Every package inside `v` names code in `A`. -/
def PkgFns (A : Nat → Prop) (v : Val) : Prop :=
  ∀ fs te ms e cs, Sub (.pkg fs te ms e cs) v → ∀ f ∈ fs, A f

/-- The destructor a block of each type would hand to a reap (`Ty.Reaps`)
    is in `A`. -/
def DeadFns (A : Nat → Prop) (B : Nat → Option Blk) : Prop :=
  ∀ k bl, B k = some bl → ∀ f u, bl.ty.Reaps f u → A f

/-- The blocks: the packages in what each owns and in what its holders read,
    and the destructors of their types. -/
def BlkFns (A : Nat → Prop) (B : Nat → Option Blk) : Prop :=
  (∀ k bl, B k = some bl → PkgFns A bl.tree ∧ PkgFns A bl.rd) ∧ DeadFns A B

/-- The store names only functions in `A`: its slots' packages, and its
    blocks'. -/
def MemFns (A : Nat → Prop) (m : Mem) : Prop :=
  (∀ x o V, m.st x = some ⟨o, some V⟩ → PkgFns A V) ∧ BlkFns A m.blk

/-! ### Statements -/

/-- The functions a right-hand side names: a package's code, and the
    destructor of the type of a block it makes. -/
def Rhs.fnsIn (A : Nat → Prop) : Rhs → Prop
  | .pack fs _ _ _ _ => ∀ f ∈ fs, A f
  | .arcNew t _ => ∀ f u, t.Reaps f u → A f
  | .lockNew t _ => ∀ f u, t.Reaps f u → A f
  | .cellNew t _ => ∀ f u, t.Reaps f u → A f
  | _ => True

/-- The functions a statement names: its calls, its `recover`s, its
    destructor frames, a lock scope's payload type's destructor, and what its
    right-hand sides name. -/
def Stmt.fnsIn (A : Nat → Prop) : Stmt → Prop
  | .seq a b => a.fnsIn A ∧ b.fnsIn A
  | .letv _ r s => r.fnsIn A ∧ s.fnsIn A
  | .letcall _ f _ s => A f ∧ s.fnsIn A
  | .assign _ r => r.fnsIn A
  | .ite _ a b => a.fnsIn A ∧ b.fnsIn A
  | .while _ s => s.fnsIn A
  | .scope _ s => s.fnsIn A
  | .rbind _ s => s.fnsIn A
  | .frozen _ _ s => s.fnsIn A
  | .letrec _ f s => A f ∧ s.fnsIn A
  | .catchR _ _ s => s.fnsIn A
  | .unpair _ _ _ s => s.fnsIn A
  | .callc _ _ _ _ _ s => s.fnsIn A
  | .letd _ f r s => A f ∧ r.fnsIn A ∧ s.fnsIn A
  | .scopeD _ f s => A f ∧ s.fnsIn A
  | .withLock _ _ s => s.fnsIn A
  | .scopeL _ t _ s => (∀ f u, t.Reaps f u → A f) ∧ s.fnsIn A
  | .withElem _ _ _ s => s.fnsIn A
  | .callcE _ _ _ _ s => s.fnsIn A
  | .block s => s.fnsIn A
  | .give _ _ _ s => s.fnsIn A
  | .loop s => s.fnsIn A
  | .takeB _ _ _ s => s.fnsIn A
  -- (each constructor written out: a wildcard's equation lemma negates all
  -- the others, and every certificate that imports this module loads it)
  | .skip | .push _ _ | .free _ | .panic | .edit _ _ _ | .insert _ _ _ | .exit _ => True

/-- A function names only functions in `A`: its body, and the destructor of
    its result type (its call's result frame, `resFrame`). -/
def Fn.fnsIn (A : Nat → Prop) (fn : Fn) : Prop :=
  fn.body.fnsIn A ∧ ∀ g, fn.resTy.dhead = some g → A g

/-- **`A` is closed under the program's names**: every function of `A` the
    program has names only functions of `A`. -/
def ProgFns (A : Nat → Prop) (P : Prog) : Prop :=
  ∀ f fn, P[f]? = some fn → A f → fn.fnsIn A

/-- Two programs agree on `A`: the same function at every index of `A`. -/
def Agree (A : Nat → Prop) (P P' : Prog) : Prop := ∀ f, A f → P'[f]? = P[f]?

end A2

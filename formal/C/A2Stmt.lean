module

public import C.Look
public import C.A2Panic
public import C.A2Weaker
public import C.Dedup
import A2.Ctx

@[expose] public section

/-!
# C7: A2's statements, decided (AGORA-970)

`checkStmt2` computes A2's `StmtT`, whatever the exits `ξ` are, for every
statement form a function body can hold except `exit` (below):

* `skip`, `seq`, `letv`, `letcall`, `letrec`, `assign`, `unpair`, `ite`,
  `while`, `block`, `loop`, `panic`, `frozen`, `scope`, `rbind`, `scopeL`;
* `push`, `insert`, `free`; `withLock`, `withElem`;
* `letd` and `scopeD`, of a destructor type or a `Vec` nest of one;
* `takeB`, `editB` (view-free elements) and `editBV` (elements that hold
  views, closures among them; an `edit false` through a fresh borrow that
  is not held-fresh);
* `callc` and `callcE` (`¬ ThruFn` by a checked-closed set, `noThruB`).

The rules pass `ξ` on and never look at it. A scope's end asks `EndOK`
(`NoPin`, `DtorSafe` and `DbindSafe`), decided over the finite domain
(`endOK2B_sound`). Contexts stay inside the domain as in C1, so joins are
finite comparisons. `checkStmt2_sound` gives `StmtT`.

A `letd`'s or a `scopeD`'s destructor is decided as `DropFnOK`
(`dropFnOKB_sound`): a destructor that takes the value lent, or a struct's,
an enum's, an impl's or a closure's glue (`GlueOK`, `EnumGlueOK`,
`ImplGlueOK`, `ClosureGlueOK`), each one body shape over the glue
signature, with `ThruFn`'s premise from the thru-free set where the value
holds views. A value of another destructor type rebound under its parts'
glue is `LetdFn`'s second case (`letdFnB_sound`).

Out of the checker's domain: `catchR`, a run-time form only (`src = false`,
made by stepping, `recStmt`), whose premise is the heap invariant over a
concrete memory; no function body holds one. `sub` is subsumption, used by
the joins.

`exit n` is not decided here: its premise `ξ.up n Γ` asks the exits `ξ` to
take the context at the exit, and `checkStmt2` is sound for every `ξ`
without looking at it. `C/A2Exit.lean` (`checkX`) decides it, carrying the
exits as obligations on `ξ`, over `checkStmt2`.
-/

namespace C

open A2

theorem supported2_kill {Γ : Ctx} {D : List Var} (h : Supported2 Γ D) (e : Eff) (hv : Bool) (x : Var) :
    Supported2 (kill e hv x Γ) D := fun v hv' => by simp [kill, h v hv']

theorem supported2_setE {Γ : Ctx} {D : List Var} (h : Supported2 Γ D) {x : Var} (hx : x ∈ D) (E : Entry) :
    Supported2 (setE Γ x E) D := fun v hv => by
  have : v ≠ x := fun e => hv (e ▸ hx)
  simp [setE, upd, this, h v hv]

theorem supported2_exitScope {Γ : Ctx} {D : List Var} (h : Supported2 Γ D) (x : Var) :
    Supported2 (exitScope x Γ) D := fun v hv => by
  unfold exitScope; simp only [upd]; split
  · rfl
  · exact supported2_kill h .replace false x v hv

theorem eq_of_agree2 {Γ Δ : Ctx} {D : List Var} (h1 : Supported2 Γ D) (h2 : Supported2 Δ D)
    (h : D.all (fun v => Γ v == Δ v) = true) : Γ = Δ := by
  funext v
  by_cases hv : v ∈ D
  · have := List.all_eq_true.mp h v hv; simpa using this
  · rw [h1 v hv, h2 v hv]

theorem inferRhs2_supported {D : List Var} {Γ : Ctx} {F : List Var} {r : Rhs} {E : Entry} {Γ1 : Ctx}
    (hs : Supported2 Γ D) (hD : ∀ v ∈ r.vars, v ∈ D) (h : inferRhs2 D Γ F r = some (E, Γ1)) : Supported2 Γ1 D := by
  cases r with
  | var y =>
    simp only [inferRhs2] at h
    split at h
    · split at h
      · split at h
        · cases h; exact supported2_setE (supported2_kill hs _ _ _) (hD y (by simp [Rhs.vars])) _
        · cases h
      · cases h; exact hs
      · cases h; exact hs
      · split at h
        · cases h; exact supported2_setE (supported2_kill hs _ _ _) (hD y (by simp [Rhs.vars])) _
        · cases h
      · cases h
    · cases h
  | pop y =>
    simp only [inferRhs2] at h; split at h <;> (try split at h) <;> (try split at h) <;> cases h
    exact supported2_kill hs _ _ _
  | remove y i =>
    simp only [inferRhs2] at h; split at h <;> (try split at h) <;> (try split at h) <;> cases h
    exact supported2_kill hs _ _ _
  | splitOff y i =>
    simp only [inferRhs2] at h; split at h <;> (try split at h) <;> (try split at h) <;> cases h
    exact supported2_kill hs _ _ _
  | expr e => simp only [inferRhs2] at h; split at h <;> cases h; exact hs
  | new t => simp only [inferRhs2] at h; split at h <;> cases h; exact hs
  | borrow y =>
    simp only [inferRhs2] at h; split at h
    · split at h
      · cases h; exact hs
      · split at h <;> cases h; exact hs
    · cases h
  | «at» y i =>
    simp only [inferRhs2] at h; split at h
    · split at h
      · split at h
        · cases h; exact hs
        · cases h
      · cases h
    · cases h
  | view y =>
    simp only [inferRhs2] at h; split at h
    · split at h
      · split at h
        · cases h
        · cases h; exact hs
      · cases h
    · cases h
  | sat y i =>
    simp only [inferRhs2] at h; split at h
    · split at h
      · split at h
        · cases h; exact hs
        · cases h
      · cases h
    · cases h
  | slit n => simp only [inferRhs2] at h; cases h; exact hs
  | lent k y z =>
    simp only [inferRhs2] at h; split at h
    · split at h
      · split at h
        · cases h; exact hs
        · cases h
      · cases h
    · cases h
  | fold y σ =>
    simp only [inferRhs2] at h; split at h
    · split at h
      · cases h; exact supported2_setE (supported2_kill hs _ _ _) (hD y (by simp [Rhs.vars])) _
      · cases h
    · cases h
  | dup y =>
    simp only [inferRhs2] at h; split at h
    · split at h
      · split at h
        · cases h; exact hs
        · cases h
      · cases h
    · cases h
  | _ => simp [inferRhs2] at h

/-- `DbindSafe`, decided over the domain. -/
def dbindSafeB (D : List Var) (Γ : Ctx) (x : Var) : Bool :=
  D.all fun v => match Γ v with
    | some E => !E.dbind || !E.mode.ownSlot || !(decide (E.ty ≠ .int ∨ E.mode = .rootb)) ||
        E.vdeps.all (fun d => d.kind.isName || decide (d.root ≠ x))
    | none => true

theorem dbindSafeB_sound {D : List Var} {Γ : Ctx} {x : Var} (hs : Supported2 Γ D) (h : dbindSafeB D Γ x = true) :
    DbindSafe Γ x := by
  intro v E hE hd ho hk d hdd hn
  have := List.all_eq_true.mp h v (mem_of_some2 hs hE)
  rw [hE] at this
  simp only [hd, ho, Bool.not_true, Bool.false_or, Bool.or_eq_true, Bool.not_eq_true',
    decide_eq_false_iff_not] at this
  rcases this with h0 | h0
  · exact absurd hk h0
  · have := List.all_eq_true.mp h0 d hdd
    simp only [hn, Bool.false_or, decide_eq_true_eq] at this
    exact this

/-- `EndOK`, decided over the domain. -/
def endOK2B (D : List Var) (Γ : Ctx) (x : Var) : Bool :=
  noPinB D Γ x && dtorSafeB D Γ .replace false x && dbindSafeB D Γ x

theorem endOK2B_sound {D : List Var} {Γ : Ctx} {x : Var} (hs : Supported2 Γ D) (h : endOK2B D Γ x = true) :
    EndOK Γ x := by
  simp only [endOK2B, Bool.and_eq_true] at h
  exact ⟨noPinB_sound hs h.1.1, dtorSafeB_sound hs h.1.2, dbindSafeB_sound hs h.2⟩

/-- AGORA-1051: does `E` depend on `x` at all (a dependency rooted at `x`)?
    Every per-entry test of ending, moving or replacing `x` (`endOKEntry`,
    `moveOKEntry`, `hits`, `NoPin`'s) holds of an entry that does not, so the
    context walks ask this first: one look at the entry's dependency list
    instead of the whole test, for the entries (most of them) that do not
    name `x`. -/
def rootIn (x : Var) (E : Entry) : Bool := E.vdeps.any (fun d => d.root == x)

theorem rootIn_false {x : Var} {E : Entry} (h : rootIn x E = false) : ∀ d ∈ E.vdeps, d.root ≠ x := by
  intro d hd hr
  have := List.any_eq_false.mp h d hd
  simp [hr] at this

theorem hits_of_rootIn {e : Eff} {hv : Bool} {x : Var} {E : Entry} (h : rootIn x E = false) :
    hits e hv x E = false := by
  have hn := rootIn_false h
  simp only [hits, Bool.and_eq_false_iff]
  right
  exact List.any_eq_false.mpr fun d hd => by simp [hn d hd]

theorem hitsMem_of_rootIn {e : Eff} {hv : Bool} {x : Var} {E : Entry} (h : rootIn x E = false) :
    hitsMem e hv x E = false := by
  have hn := rootIn_false h
  simp only [hitsMem, Bool.and_eq_false_iff]
  right
  exact List.any_eq_false.mpr fun d hd => by simp [hn d hd]

/-- AGORA-1052: the roots an entry's dependencies name, as a bit set, and
    those of every entry of a `CtxT`. A walk for `x` passes over a subtree
    whose set lacks `x`: no entry in it names `x` (`rootsT_rootIn`). The set is
    a function of the subtree alone, so the kernel computes it once for each
    subtree and reuses it while that subtree is part of the context, and a
    statement's walk costs the part of the context it changed or that names
    `x`, not the whole context. -/
noncomputable def rootsL (ds : List Dep) : Nat :=
  List.rec (motive := fun _ => Nat) 0 (fun d _ m => Nat.lor (Nat.shiftLeft 1 d.root) m) ds

theorem rootsL_cons (d : Dep) (ds : List Dep) : rootsL (d :: ds) = (1 <<< d.root) ||| rootsL ds := rfl

def rootsLC : List Dep → Nat
  | [] => 0
  | d :: ds => (1 <<< d.root) ||| rootsLC ds

@[csimp] theorem rootsL_eq : @rootsL = @rootsLC := by
  funext ds
  induction ds with
  | nil => rfl
  | cons d ds ih => rw [rootsL_cons, rootsLC, ih]

noncomputable def rootsT (T : CtxT Entry) : Nat :=
  CtxT.rec (motive := fun _ => Nat) 0
    (fun val _ _ ml mr => Nat.lor (Nat.lor
      (Option.rec (motive := fun _ => Nat) 0 (fun E => rootsL E.vdeps) val) ml) mr) T

theorem rootsT_node (val : Option Entry) (l r : CtxT Entry) : rootsT (.node val l r) =
    (match val with | some E => rootsL E.vdeps | none => 0) ||| rootsT l ||| rootsT r := by cases val <;> rfl

def rootsTC : CtxT Entry → Nat
  | .empty => 0
  | .node val l r => (match val with | some E => rootsL E.vdeps | none => 0) ||| rootsTC l ||| rootsTC r

@[csimp] theorem rootsT_eq : @rootsT = @rootsTC := by
  funext T
  induction T with
  | empty => rfl
  | node val l r hl hr => rw [rootsT_node, hl, hr]; rfl

theorem rootsL_bit {x : Var} : ∀ {ds : List Dep}, ds.any (fun d => d.root == x) = true → (rootsL ds).testBit x = true
  | [], h => by simp at h
  | d :: ds, h => by
    simp only [List.any_cons, Bool.or_eq_true, beq_iff_eq] at h
    simp only [rootsL_cons, Nat.testBit_or, Bool.or_eq_true]
    rcases h with h | h
    · left; subst h; simp [Nat.one_shiftLeft]
    · right; exact rootsL_bit h

theorem rootsT_bit {x : Var} : ∀ {T : CtxT Entry} {v : Nat} {E : Entry}, T.get v = some E → rootIn x E = true →
    (rootsT T).testBit x = true
  | .empty, _, _, hE, _ => by simp [CtxT.get_empty] at hE
  | .node val l r, v, E, hE, hx => by
    simp only [rootsT_node, Nat.testBit_or, Bool.or_eq_true]
    simp only [CtxT.get_node] at hE
    split at hE
    · subst hE; left; left; exact rootsL_bit hx
    · split at hE
      · left; right; exact rootsT_bit hE hx
      · right; exact rootsT_bit hE hx

/-- A subtree whose root set lacks `x` has no entry that names `x`. -/
theorem rootsT_rootIn {x : Var} {T : CtxT Entry} (h : (rootsT T).testBit x = false) :
    ∀ v E, T.get v = some E → rootIn x E = false := by
  intro v E hE
  cases hr : rootIn x E with
  | false => rfl
  | true => rw [rootsT_bit hE hr] at h; cases h

/-- `NoPin`'s test of one entry for `x`. -/
def noPinEntry (x : Var) (E : Entry) : Bool :=
  !(decide (E.mode = .rootb)) || E.vdeps.all (fun d => decide (d.kind.bound = .none) || decide (d.root ≠ x))

theorem noPinEntry_of_rootIn {x : Var} {E : Entry} (h : rootIn x E = false) : noPinEntry x E = true := by
  have hn := rootIn_false h
  simp only [noPinEntry, Bool.or_eq_true, Bool.not_eq_true', List.all_eq_true]
  exact Or.inr fun d hd => by simp [hn d hd]

/-- AGORA-1051: `NoPin` decided on a `CtxT` by a walk of its entries, not by
    a lookup of every variable of the domain (`noPinB D T.get x`): each
    lookup walked the tree from its root, so a statement's check cost the
    domain's size times the tree's depth. -/
def noPinT (x : Var) : CtxT Entry → Bool
  | .empty => true
  | .node val l r =>
    -- (AGORA-1052: a subtree no entry of which names `x` holds no pin of it)
    !(rootsT (.node val l r)).testBit x ||
    ((match val with
     | some E => !rootIn x E || noPinEntry x E
     | none => true) && noPinT x l && noPinT x r)

theorem noPinT_get {x : Var} : ∀ {T : CtxT Entry}, noPinT x T = true →
    ∀ p E, T.get p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none → d.root ≠ x
  | .empty, _, p, E, hE => by simp [CtxT.get_empty] at hE
  | .node val l r, h, p, E, hE => by
    simp only [noPinT, Bool.or_eq_true, Bool.not_eq_true', Bool.and_eq_true] at h
    rcases h with hsk | ⟨⟨hv, hl⟩, hr⟩
    · intro _ d hd _
      exact rootIn_false (rootsT_rootIn hsk p E hE) d hd
    simp only [CtxT.get_node] at hE
    split at hE
    · subst hE
      intro hm d hd hb
      simp only [Bool.or_eq_true, Bool.not_eq_true'] at hv
      rcases hv with h0 | h0
      · exact rootIn_false h0 d hd
      · simp only [noPinEntry, hm, decide_true, Bool.not_true, Bool.false_or, List.all_eq_true] at h0
        have := h0 d hd
        simp only [hb, decide_false, Bool.false_or, decide_eq_true_eq] at this
        exact this
    · split at hE
      · exact noPinT_get hl _ _ hE
      · exact noPinT_get hr _ _ hE

theorem noPinT_sound {x : Var} {T : CtxT Entry} (h : noPinT x T = true) : NoPin T.get x :=
  fun p E hE hm d hd hb => noPinT_get h p E hE hm d hd hb

/-- AGORA-1078: a walk for `x` of a test that every entry which does not
    name `x` passes: a subtree whose root set lacks `x` is passed over, as
    `noPinT` passes it, so the walk costs the part of the context that names
    `x`. -/
def allNaming (x : Var) (p : Entry → Bool) : CtxT Entry → Bool
  | .empty => true
  | .node val l r =>
    !(rootsT (.node val l r)).testBit x ||
    ((match val with
     | some E => !rootIn x E || p E
     | none => true) && allNaming x p l && allNaming x p r)

theorem allNaming_sound {x : Var} {p : Entry → Bool} (hp : ∀ E, rootIn x E = false → p E = true) :
    ∀ {T : CtxT Entry}, allNaming x p T = true → ∀ v E, T.get v = some E → p E = true
  | .empty, _, v, E, hE => by simp [CtxT.get_empty] at hE
  | .node val l r, h, v, E, hE => by
    simp only [allNaming, Bool.or_eq_true, Bool.not_eq_true', Bool.and_eq_true] at h
    rcases h with hsk | ⟨⟨hv, hl⟩, hr⟩
    · exact hp E (rootsT_rootIn hsk v E hE)
    simp only [CtxT.get_node] at hE
    split at hE
    · subst hE
      simp only [Bool.or_eq_true, Bool.not_eq_true'] at hv
      rcases hv with h0 | h0
      · exact hp E h0
      · exact h0
    · split at hE
      · exact allNaming_sound hp hl _ _ hE
      · exact allNaming_sound hp hr _ _ hE

/-- `dtorSafeB`, walked over the context's tree (AGORA-1078), as `noPinT`
    walks it: a scan of the domain reads each variable from the root, which
    through a tree a kill has just mapped costs the kernel several times a
    walk. No domain is needed: the walk meets every entry the tree has. -/
def dtorSafeT (T : CtxT Entry) (e : Eff) (hv : Bool) (x : Var) : Bool :=
  allNaming x (fun E => !E.dtor || !E.mode.ownSlot || !hitsMem e hv x E) T

theorem dtorSafeT_sound {T : CtxT Entry} {e : Eff} {hv : Bool} {x : Var} (h : dtorSafeT T e hv x = true) :
    DtorSafe T.get e hv x := by
  intro v E hE hd ho
  have := allNaming_sound (fun E hr => by simp [hitsMem_of_rootIn hr]) h v E hE
  simp only [hd, ho, Bool.not_true, Bool.false_or, Bool.not_eq_true'] at this
  exact this

/-- Single-entry `EndOK` check for variable `x`. -/
def endOKEntry (x : Var) (E : Entry) : Bool :=
  (!(decide (E.mode = .rootb)) || E.vdeps.all (fun d => decide (d.kind.bound = .none) || decide (d.root ≠ x))) &&
  (!E.dtor || !E.mode.ownSlot || !hitsMem .replace false x E) &&
  (!E.dbind || !E.mode.ownSlot || !(decide (E.ty ≠ .int ∨ E.mode = .rootb)) ||
    E.vdeps.all (fun d => d.kind.isName || decide (d.root ≠ x)))

theorem endOKEntry_of_rootIn {x : Var} {E : Entry} (h : rootIn x E = false) : endOKEntry x E = true := by
  have hn := rootIn_false h
  have hm := hitsMem_of_rootIn (e := .replace) (hv := false) h
  simp only [endOKEntry, hm, Bool.not_false, Bool.or_true, Bool.and_true, Bool.and_eq_true, Bool.or_eq_true,
    Bool.not_eq_true', List.all_eq_true]
  exact ⟨Or.inr fun d hd => by simp [hn d hd], Or.inr fun d hd => by simp [hn d hd]⟩

/-- Single-pass `EndOK` check that also tracks whether any entry in `D` is hit
    by `kill .replace false x`. Returns `none` if `EndOK` fails, `some true` if
    `EndOK` holds and no entry is hit (so `exitScope x Γ = upd Γ x none`), or
    `some false` if `EndOK` holds and some entry may be hit. -/
def endOK2Go (Γ : Ctx) (x : Var) : List Var → Bool → Option Bool
  | [], noHit => some noHit
  | v :: D, noHit =>
    match Γ v with
    | none => endOK2Go Γ x D noHit
    | some E =>
      if endOKEntry x E then
        endOK2Go Γ x D (noHit && !hits .replace false x E)
      else none

theorem endOK2Go_sound {Γ : Ctx} {x : Var} : ∀ {D : List Var} {acc res : Bool},
    endOK2Go Γ x D acc = some res →
    (∀ v ∈ D, ∀ E, Γ v = some E → endOKEntry x E = true) ∧
    (res = true → acc = true ∧ ∀ v ∈ D, ∀ E, Γ v = some E → hits .replace false x E = false)
  | [], acc, res, h => by
    simp only [endOK2Go, Option.some.injEq] at h; subst h
    exact ⟨fun _ hv _ _ => (by cases hv), fun hr => ⟨hr, fun _ hv _ _ => (by cases hv)⟩⟩
  | w :: D, acc, res, h => by
    unfold endOK2Go at h
    cases hΓ : Γ w with
    | none =>
      simp only [hΓ] at h
      obtain ⟨hok, hnh⟩ := endOK2Go_sound h
      refine ⟨fun v hv E hE => ?_, fun hr => ?_⟩
      · rcases List.mem_cons.mp hv with rfl | hv'
        · rw [hΓ] at hE; cases hE
        · exact hok v hv' E hE
      · obtain ⟨ha, hall⟩ := hnh hr
        refine ⟨ha, fun v hv E hE => ?_⟩
        rcases List.mem_cons.mp hv with rfl | hv'
        · rw [hΓ] at hE; cases hE
        · exact hall v hv' E hE
    | some Ew =>
      simp only [hΓ] at h
      split at h
      · rename_i hew
        obtain ⟨hok, hnh⟩ := endOK2Go_sound h
        refine ⟨fun v hv E hE => ?_, fun hr => ?_⟩
        · rcases List.mem_cons.mp hv with rfl | hv'
          · rw [hΓ] at hE; cases hE; exact hew
          · exact hok v hv' E hE
        · obtain ⟨ha, hall⟩ := hnh hr
          simp only [Bool.and_eq_true, Bool.not_eq_true'] at ha
          refine ⟨ha.1, fun v hv E hE => ?_⟩
          rcases List.mem_cons.mp hv with rfl | hv'
          · rw [hΓ] at hE; cases hE; exact ha.2
          · exact hall v hv' E hE
      · cases h

theorem endOK_of_all_entry {Γ : Ctx} {x : Var}
    (h : ∀ v E, Γ v = some E → endOKEntry x E = true) : EndOK Γ x := by
  refine ⟨fun p E hE hm d hd hb => ?_, fun v E hE hd ho => ?_, fun v E hE hd ho hk d hdd hn => ?_⟩
  · have := h p E hE
    simp only [endOKEntry, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true',
      decide_eq_false_iff_not] at this
    rcases this.1.1 with h0 | h0
    · exact absurd hm h0
    · have := List.all_eq_true.mp h0 d hd
      simp only [Bool.or_eq_true, decide_eq_true_eq] at this
      exact this.resolve_left hb
  · have := h v E hE
    simp only [endOKEntry, hd, ho, Bool.and_eq_true, Bool.not_true, Bool.false_or,
      Bool.not_eq_true'] at this
    exact this.1.2
  · have := h v E hE
    simp only [endOKEntry, hd, ho, Bool.and_eq_true, Bool.not_true, Bool.false_or,
      Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
    rcases this.2 with h0 | h0
    · exact absurd hk h0
    · have := List.all_eq_true.mp h0 d hdd
      simp only [hn, Bool.false_or, decide_eq_true_eq] at this
      exact this

theorem endOK_of_entry {D : List Var} {Γ : Ctx} {x : Var} (hs : Supported2 Γ D)
    (h : ∀ v ∈ D, ∀ E, Γ v = some E → endOKEntry x E = true) : EndOK Γ x :=
  endOK_of_all_entry fun v E hE => h v (mem_of_some2 hs hE) E hE

theorem exitScope_eq_upd {D : List Var} {Γ : Ctx} {x : Var} (hs : Supported2 Γ D)
    (h : ∀ v ∈ D, ∀ E, Γ v = some E → hits .replace false x E = false) :
    exitScope x Γ = upd Γ x none := by
  funext v
  unfold exitScope upd kill
  split
  · rfl
  · cases hΓ : Γ v with
    | none => rfl
    | some E =>
      simp [Option.map, killE, h v (mem_of_some2 hs hΓ) E hΓ]

/-- Check `EndOK` and leave `x`'s scope in one pass, omitting the `kill`
    wrapper when no entry in `D` is hit by `x`. -/
def exitScopeStep (D : List Var) (Γ : Ctx) (x : Var) : Option Ctx :=
  match endOK2Go Γ x D true with
  | some true => some (upd Γ x none)
  | some false => some (exitScope x Γ)
  | none => none

theorem exitScopeStep_sound {D : List Var} {Γ Δ' : Ctx} {x : Var} (hs : Supported2 Γ D)
    (h : exitScopeStep D Γ x = some Δ') : EndOK Γ x ∧ Δ' = exitScope x Γ := by
  unfold exitScopeStep at h
  split at h
  · rename_i hg
    simp only [Option.some.injEq] at h; subst h
    obtain ⟨hok, hnh⟩ := endOK2Go_sound hg
    exact ⟨endOK_of_entry hs hok, (exitScope_eq_upd hs (hnh rfl).2).symm⟩
  · rename_i hg
    simp only [Option.some.injEq] at h; subst h
    obtain ⟨hok, _⟩ := endOK2Go_sound hg
    exact ⟨endOK_of_entry hs hok, rfl⟩
  · cases h

/-- Single-walk `EndOK` check on a `CtxT`, tracking whether any entry is hit by
    `kill .replace false x`. -/
def endOK2TreeGo (x : Var) : CtxT Entry → Bool → Option Bool
  | .empty, noHit => some noHit
  | .node val l r, noHit =>
    -- (AGORA-1052: a subtree no entry of which names `x` passes, and is not hit)
    if !(rootsT (.node val l r)).testBit x then some noHit else
    match val with
    | none =>
      match endOK2TreeGo x l noHit with
      | some nh1 => endOK2TreeGo x r nh1
      | none => none
    | some E =>
      -- (AGORA-1051: an entry that does not name `x` passes and is not hit)
      if !rootIn x E then
        match endOK2TreeGo x l noHit with
        | some nh1 => endOK2TreeGo x r nh1
        | none => none
      else if endOKEntry x E then
        match endOK2TreeGo x l (noHit && !hits .replace false x E) with
        | some nh1 => endOK2TreeGo x r nh1
        | none => none
      else none

theorem endOK2TreeGo_sound {x : Var} : ∀ {T : CtxT Entry} {acc res : Bool},
    endOK2TreeGo x T acc = some res →
    (∀ v E, T.get v = some E → endOKEntry x E = true) ∧
    (res = true → acc = true ∧ ∀ v E, T.get v = some E → hits .replace false x E = false)
  | .empty, acc, res, h => by
    simp only [endOK2TreeGo, Option.some.injEq] at h; subst h
    exact ⟨fun _ _ hE => (by cases hE), fun hr => ⟨hr, fun _ _ hE => (by cases hE)⟩⟩
  | .node val l r, acc, res, h => by
    unfold endOK2TreeGo at h
    split at h
    · rename_i hsk
      have hr := rootsT_rootIn (x := x) (by simpa using hsk)
      simp only [Option.some.injEq] at h; subst h
      exact ⟨fun v E hE => endOKEntry_of_rootIn (hr v E hE), fun hres => ⟨hres, fun v E hE => hits_of_rootIn (hr v E hE)⟩⟩
    · cases val with
      | none =>
        simp only at h
        split at h
        · rename_i nh1 hl
          obtain ⟨hokL, hnhL⟩ := endOK2TreeGo_sound hl
          obtain ⟨hokR, hnhR⟩ := endOK2TreeGo_sound h
          refine ⟨fun v E hE => ?_, fun hr => ?_⟩
          · simp only [CtxT.get_node] at hE
            split at hE
            · cases hE
            · split at hE
              · exact hokL _ E hE
              · exact hokR _ E hE
          · obtain ⟨h1, hallR⟩ := hnhR hr
            obtain ⟨ha, hallL⟩ := hnhL h1
            refine ⟨ha, fun v E hE => ?_⟩
            simp only [CtxT.get_node] at hE
            split at hE
            · cases hE
            · split at hE
              · exact hallL _ E hE
              · exact hallR _ E hE
        · cases h
      | some E0 =>
        simp only at h
        split at h
        · rename_i hr0
          have hr : rootIn x E0 = false := by simpa using hr0
          split at h
          · rename_i nh1 hl
            obtain ⟨hokL, hnhL⟩ := endOK2TreeGo_sound hl
            obtain ⟨hokR, hnhR⟩ := endOK2TreeGo_sound h
            refine ⟨fun v E hE => ?_, fun hr' => ?_⟩
            · simp only [CtxT.get_node] at hE
              split at hE
              · cases hE; exact endOKEntry_of_rootIn hr
              · split at hE
                · exact hokL _ E hE
                · exact hokR _ E hE
            · obtain ⟨h1, hallR⟩ := hnhR hr'
              obtain ⟨ha, hallL⟩ := hnhL h1
              refine ⟨ha, fun v E hE => ?_⟩
              simp only [CtxT.get_node] at hE
              split at hE
              · cases hE; exact hits_of_rootIn hr
              · split at hE
                · exact hallL _ E hE
                · exact hallR _ E hE
          · cases h
        · split at h
          · rename_i he0
            split at h
            · rename_i nh1 hl
              obtain ⟨hokL, hnhL⟩ := endOK2TreeGo_sound hl
              obtain ⟨hokR, hnhR⟩ := endOK2TreeGo_sound h
              refine ⟨fun v E hE => ?_, fun hr => ?_⟩
              · simp only [CtxT.get_node] at hE
                split at hE
                · cases hE; exact he0
                · split at hE
                  · exact hokL _ E hE
                  · exact hokR _ E hE
              · obtain ⟨h1, hallR⟩ := hnhR hr
                obtain ⟨ha, hallL⟩ := hnhL h1
                simp only [Bool.and_eq_true, Bool.not_eq_true'] at ha
                refine ⟨ha.1, fun v E hE => ?_⟩
                simp only [CtxT.get_node] at hE
                split at hE
                · cases hE; exact ha.2
                · split at hE
                  · exact hallL _ E hE
                  · exact hallR _ E hE
            · cases h
          · cases h

theorem kill_eq_self_of_noHits {Γ : Ctx} {e : Eff} {hv : Bool} {x : Var}
    (h : ∀ v E, Γ v = some E → hits e hv x E = false) : kill e hv x Γ = Γ := by
  funext v
  unfold kill
  cases hΓ : Γ v with
  | none => rfl
  | some E => simp [Option.map, killE, h v E hΓ]

theorem set_get_eq_upd {T : CtxT Entry} {x : Var} {v : Option Entry} :
    (T.set x v).get = upd T.get x v := by
  funext y; simp [CtxT.get_set, upd]

theorem map_killE_get {T : CtxT Entry} {e : Eff} {hv : Bool} {x : Var} :
    (T.map (killE e hv x)).get = kill e hv x T.get := by
  funext y; simp [CtxT.get_map, kill]

/-- AGORA-1078: `kill` on the tree. A walk for `x` first asks whether any
    entry is hit; if none is, the tree is the answer as it stands: its
    subtrees stay the terms they were, so what the kernel knows of them (their
    root sets, their earlier walks) still holds. Only a kill that ends
    something maps the tree. -/
def killT (e : Eff) (hv : Bool) (x : Var) (T : CtxT Entry) : CtxT Entry :=
  if allNaming x (fun E => !hits e hv x E) T then T else T.map (killE e hv x)

theorem killT_get {e : Eff} {hv : Bool} {x : Var} {T : CtxT Entry} :
    (killT e hv x T).get = kill e hv x T.get := by
  unfold killT
  split
  · rename_i h
    have hn : ∀ v E, T.get v = some E → hits e hv x E = false := fun v E hE => by
      have := allNaming_sound (fun E hr => by simp [hits_of_rootIn hr]) h v E hE
      simpa using this
    exact (kill_eq_self_of_noHits hn).symm
  · exact map_killE_get

/-- Check `EndOK` and leave `x`'s scope directly on a `CtxT`, shrinking empty
    branches and omitting `kill` when no entry is hit. -/
def exitScopeTree (T : CtxT Entry) (x : Var) : Option (CtxT Entry) :=
  match endOK2TreeGo x T true with
  | some true => some (T.set x none)
  | some false => some ((T.map (killE .replace false x)).set x none)
  | none => none

theorem exitScopeTree_sound {T T' : CtxT Entry} {x : Var}
    (h : exitScopeTree T x = some T') : EndOK T.get x ∧ T'.get = exitScope x T.get := by
  unfold exitScopeTree at h
  split at h
  · rename_i hg
    simp only [Option.some.injEq] at h; subst h
    obtain ⟨hok, hnh⟩ := endOK2TreeGo_sound hg
    refine ⟨endOK_of_all_entry hok, ?_⟩
    rw [set_get_eq_upd, exitScope, kill_eq_self_of_noHits (hnh rfl).2]
  · rename_i hg
    simp only [Option.some.injEq] at h; subst h
    obtain ⟨hok, _⟩ := endOK2TreeGo_sound hg
    refine ⟨endOK_of_all_entry hok, ?_⟩
    rw [set_get_eq_upd, map_killE_get, exitScope]
  · cases h

/-- Single-walk `NoPin ∧ DtorSafe` check on a `CtxT` for moving `y`, also
    tracking whether any entry is hit by `kill .replace false y`. -/
def moveOKEntry (y : Var) (E : Entry) : Bool :=
  (!(decide (E.mode = .rootb)) || E.vdeps.all (fun d => decide (d.kind.bound = .none) || decide (d.root ≠ y))) &&
  (!E.dtor || !E.mode.ownSlot || !hitsMem .replace false y E)

theorem moveOKEntry_of_rootIn {y : Var} {E : Entry} (h : rootIn y E = false) : moveOKEntry y E = true := by
  have hn := rootIn_false h
  have hm := hitsMem_of_rootIn (e := .replace) (hv := false) h
  simp only [moveOKEntry, hm, Bool.not_false, Bool.or_true, Bool.and_true, Bool.or_eq_true,
    Bool.not_eq_true', List.all_eq_true]
  exact Or.inr fun d hd => by simp [hn d hd]

def moveOKTreeGo (y : Var) : CtxT Entry → Bool → Option Bool
  | .empty, noHit => some noHit
  | .node val l r, noHit =>
    -- (AGORA-1052: a subtree no entry of which names `y` passes, and is not hit)
    if !(rootsT (.node val l r)).testBit y then some noHit else
    match val with
    | none =>
      match moveOKTreeGo y l noHit with
      | some nh1 => moveOKTreeGo y r nh1
      | none => none
    | some E =>
      -- (AGORA-1051: an entry that does not name `y` passes and is not hit)
      if !rootIn y E then
        match moveOKTreeGo y l noHit with
        | some nh1 => moveOKTreeGo y r nh1
        | none => none
      else if moveOKEntry y E then
        match moveOKTreeGo y l (noHit && !hits .replace false y E) with
        | some nh1 => moveOKTreeGo y r nh1
        | none => none
      else none

theorem moveOKTreeGo_sound {y : Var} : ∀ {T : CtxT Entry} {acc res : Bool},
    moveOKTreeGo y T acc = some res →
    (∀ v E, T.get v = some E → moveOKEntry y E = true) ∧
    (res = true → acc = true ∧ ∀ v E, T.get v = some E → hits .replace false y E = false)
  | .empty, acc, res, h => by
    simp only [moveOKTreeGo, Option.some.injEq] at h; subst h
    exact ⟨fun _ _ hE => (by cases hE), fun hr => ⟨hr, fun _ _ hE => (by cases hE)⟩⟩
  | .node val l r, acc, res, h => by
    unfold moveOKTreeGo at h
    split at h
    · rename_i hsk
      have hr := rootsT_rootIn (x := y) (by simpa using hsk)
      simp only [Option.some.injEq] at h; subst h
      exact ⟨fun v E hE => moveOKEntry_of_rootIn (hr v E hE), fun hres => ⟨hres, fun v E hE => hits_of_rootIn (hr v E hE)⟩⟩
    · cases val with
      | none =>
        simp only at h
        split at h
        · rename_i nh1 hl
          obtain ⟨hokL, hnhL⟩ := moveOKTreeGo_sound hl
          obtain ⟨hokR, hnhR⟩ := moveOKTreeGo_sound h
          refine ⟨fun v E hE => ?_, fun hr => ?_⟩
          · simp only [CtxT.get_node] at hE
            split at hE
            · cases hE
            · split at hE
              · exact hokL _ E hE
              · exact hokR _ E hE
          · obtain ⟨h1, hallR⟩ := hnhR hr
            obtain ⟨ha, hallL⟩ := hnhL h1
            refine ⟨ha, fun v E hE => ?_⟩
            simp only [CtxT.get_node] at hE
            split at hE
            · cases hE
            · split at hE
              · exact hallL _ E hE
              · exact hallR _ E hE
        · cases h
      | some E0 =>
        simp only at h
        split at h
        · rename_i hr0
          have hr : rootIn y E0 = false := by simpa using hr0
          split at h
          · rename_i nh1 hl
            obtain ⟨hokL, hnhL⟩ := moveOKTreeGo_sound hl
            obtain ⟨hokR, hnhR⟩ := moveOKTreeGo_sound h
            refine ⟨fun v E hE => ?_, fun hr' => ?_⟩
            · simp only [CtxT.get_node] at hE
              split at hE
              · cases hE; exact moveOKEntry_of_rootIn hr
              · split at hE
                · exact hokL _ E hE
                · exact hokR _ E hE
            · obtain ⟨h1, hallR⟩ := hnhR hr'
              obtain ⟨ha, hallL⟩ := hnhL h1
              refine ⟨ha, fun v E hE => ?_⟩
              simp only [CtxT.get_node] at hE
              split at hE
              · cases hE; exact hits_of_rootIn hr
              · split at hE
                · exact hallL _ E hE
                · exact hallR _ E hE
          · cases h
        · split at h
          · rename_i he0
            split at h
            · rename_i nh1 hl
              obtain ⟨hokL, hnhL⟩ := moveOKTreeGo_sound hl
              obtain ⟨hokR, hnhR⟩ := moveOKTreeGo_sound h
              refine ⟨fun v E hE => ?_, fun hr => ?_⟩
              · simp only [CtxT.get_node] at hE
                split at hE
                · cases hE; exact he0
                · split at hE
                  · exact hokL _ E hE
                  · exact hokR _ E hE
              · obtain ⟨h1, hallR⟩ := hnhR hr
                obtain ⟨ha, hallL⟩ := hnhL h1
                simp only [Bool.and_eq_true, Bool.not_eq_true'] at ha
                refine ⟨ha.1, fun v E hE => ?_⟩
                simp only [CtxT.get_node] at hE
                split at hE
                · cases hE; exact ha.2
                · split at hE
                  · exact hallL _ E hE
                  · exact hallR _ E hE
            · cases h
          · cases h

theorem moveOK_of_all_entry {Γ : Ctx} {y : Var}
    (h : ∀ v E, Γ v = some E → moveOKEntry y E = true) : NoPin Γ y ∧ DtorSafe Γ .replace false y := by
  refine ⟨fun p E hE hm d hd hb => ?_, fun v E hE hd ho => ?_⟩
  · have := h p E hE
    simp only [moveOKEntry, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true',
      decide_eq_false_iff_not] at this
    rcases this.1 with h0 | h0
    · exact absurd hm h0
    · have := List.all_eq_true.mp h0 d hd
      simp only [Bool.or_eq_true, decide_eq_true_eq] at this
      exact this.resolve_left hb
  · have := h v E hE
    simp only [moveOKEntry, hd, ho, Bool.and_eq_true, Bool.not_true, Bool.false_or,
      Bool.not_eq_true'] at this
    exact this.2

/-- A2's `PushArg`, computed. -/
def pushArg2 (D : List Var) (Γ : Ctx) (F : List Var) (y : Var) (E : Entry) (t : Ty) : Option (List Dep × Ctx) :=
  if t.owning then
    if decide (E.mode = .own) && decide (y ∉ F) && noPinB D Γ y && dtorSafeB D Γ .replace false y &&
        ownFreeB y E then
      some (E.held, setE (kill .replace false y Γ) y { E with live := false, dtor := false })
    else none
  else match t with
    | .int => some ([], Γ)
    | .slice _ => if decide (E.mode = .bor ∨ E.mode = .rootb) then some (derive y E .self ++ E.held, Γ) else none
    | _ => none

theorem pushArg2_sound {D : List Var} {Γ : Ctx} {F : List Var} {y : Var} {E : Entry} {t : Ty} {Ds : List Dep}
    {Γ1 : Ctx} (hs : Supported2 Γ D) (h : pushArg2 D Γ F y E t = some (Ds, Γ1)) :
    PushArg Γ F y E t Ds Γ1 ∧ (y ∈ D → Supported2 Γ1 D) := by
  unfold pushArg2 at h
  split at h
  · rename_i ho
    split at h
    · rename_i hc
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
      obtain ⟨⟨⟨⟨hm, hF⟩, hp⟩, hd⟩, hof⟩ := hc
      cases h
      exact ⟨.move ho hm hF (noPinB_sound hs hp) (dtorSafeB_sound hs hd) (ownFreeB_sound hof),
        fun hy => supported2_setE (supported2_kill hs _ _ _) hy _⟩
    · cases h
  · split at h
    · cases h; exact ⟨.int, fun _ => hs⟩
    · split at h
      · rename_i hc; cases h; exact ⟨.slice (of_decide_eq_true hc), fun _ => hs⟩
      · cases h
    · cases h

/-- `pushArg2` on the context's tree (AGORA-1078): the checks walk the tree,
    and the context after is built on it: the element moved out is a map
    (its kill) and a set; a number or a view leaves the tree as it is. -/
def pushArgT (T : CtxT Entry) (F : List Var) (y : Var) (E : Entry) (t : Ty) : Option (List Dep × CtxT Entry) :=
  if t.owning then
    if decide (E.mode = .own) && decide (y ∉ F) && noPinT y T && dtorSafeT T .replace false y &&
        ownFreeB y E then
      some (E.held, (killT .replace false y T).set y (some { E with live := false, dtor := false }))
    else none
  else match t with
    | .int => some ([], T)
    | .slice _ => if decide (E.mode = .bor ∨ E.mode = .rootb) then some (derive y E .self ++ E.held, T) else none
    | _ => none

theorem pushArgT_sound {D : List Var} {T : CtxT Entry} {F : List Var} {y : Var} {E : Entry} {t : Ty}
    {Ds : List Dep} {T1 : CtxT Entry} (hs : Supported2 T.get D) (h : pushArgT T F y E t = some (Ds, T1)) :
    PushArg T.get F y E t Ds T1.get ∧ (y ∈ D → Supported2 T1.get D) := by
  unfold pushArgT at h
  split at h
  · rename_i ho
    split at h
    · rename_i hc
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
      obtain ⟨⟨⟨⟨hm, hF⟩, hp⟩, hd⟩, hof⟩ := hc
      cases h
      have hget : ((killT .replace false y T).set y (some { E with live := false, dtor := false })).get =
          setE (kill .replace false y T.get) y { E with live := false, dtor := false } := by
        rw [set_get_eq_upd, killT_get]; rfl
      rw [hget]
      exact ⟨.move ho hm hF (noPinT_sound hp) (dtorSafeT_sound hd) (ownFreeB_sound hof),
        fun hy => supported2_setE (supported2_kill hs _ _ _) hy _⟩
    · cases h
  · split at h
    · cases h; exact ⟨.int, fun _ => hs⟩
    · split at h
      · rename_i hc; cases h; exact ⟨.slice (of_decide_eq_true hc), fun _ => hs⟩
      · cases h
    · cases h

def subB2 (a b : List Dep) : Bool := a.all (fun d => decide (d ∈ b))

theorem subB2_sound {a b : List Dep} (h : subB2 a b = true) : a ⊆ b := fun d hd =>
  of_decide_eq_true (List.all_eq_true.mp h d hd)

/-- A decider for right-hand sides, and one for calls: the statement
    checker takes them as parameters, so C6's, C8's and C9's plug in. -/
abbrev RhsDec := Ctx → List Var → Rhs → Option (Entry × Ctx)
/-- A call's decider reads the context as a tree and answers the context
    after the call as a tree (AGORA-1075): a call that changes no binding
    hands the tree back as it is, where a decider over function contexts
    made the statement checker read the answer back into a tree over the
    whole domain, every variable of the function, at every call. The flag says
    whether the call is a direct one (`letcall`), which writes its arguments
    at part parameters back and may be typed from a weaker context
    (`CallPre`), or one through a closure. -/
abbrev CallDec := Bool → CtxT Entry → List Var → Nat → List Var → Option (Entry × CtxT Entry)

/-- The decider's contract: sound and keeping the domain. -/
def RhsDec.OK (D : List Var) (R : RhsDec) : Prop :=
  ∀ Γ F r E Γ1, Supported2 Γ D → (∀ v ∈ r.vars, v ∈ D) → R Γ F r = some (E, Γ1) →
    RhsT Γ F r E Γ1 ∧ Supported2 Γ1 D

/-- AGORA-1316 (stage 4c): the context a call is typed from: the caller's own,
    or a weaker one, in which the borrows the callee's change through a borrow
    ends have ended already (`preThruT`). What the arguments hold by name is
    the same. -/
def CallPre (Γ Γ0 : Ctx) (args : List Var) : Prop :=
  Γ0 = Γ ∨ (Weaker Γ Γ0 ∧ mutNames Γ0 args = mutNames Γ args)

def CallDec.OK (P : Prog) (D : List Var) (C : CallDec) : Prop :=
  ∀ pre T F f args E T1, Supported2 T.get D → (∀ a ∈ args, a ∈ D) → C pre T F f args = some (E, T1) →
    ∃ Γ0, CallPre T.get Γ0 args ∧ (pre = false → Γ0 = T.get ∧ CallT P Γ0 F f args E T1.get) ∧
      -- (AGORA-1528: a direct call, with the arguments it writes back)
      (pre = true → CallBT P Γ0 F f args E T1.get) ∧ Supported2 T1.get D

/-- A call typed from the caller's own context. -/
theorem CallDec.OK.plain {P : Prog} {D : List Var} {C : CallDec} (hC : C.OK P D) {T : CtxT Entry} {F : List Var}
    {f : Nat} {args : List Var} {E : Entry} {T1 : CtxT Entry} (hs : Supported2 T.get D) (ha : ∀ a ∈ args, a ∈ D)
    (h : C false T F f args = some (E, T1)) : CallT P T.get F f args E T1.get ∧ Supported2 T1.get D := by
  obtain ⟨Γ0, _, h1, _, h2⟩ := hC _ T F f args E T1 hs ha h
  obtain ⟨h0, h1⟩ := h1 rfl
  cases h0; exact ⟨h1, h2⟩

/-- `StmtT.letcall`, from the context the call was typed from. -/
theorem stmtT_letcallPre {P : Prog} {ξ : Exits} {Γ Γ0 Γ1 Δ : Ctx} {F : List Var} {x : Var} {f : Nat}
    {args : List Var} {s : Stmt} {E : Entry} (hp : CallPre Γ Γ0 args) (h1 : s.src = true) (h2 : Γ x = none)
    (h3 : x ∉ F) (h4 : CallBT P Γ0 F f args E Γ1) (h5 : StmtT P (ξ.under x) (setE Γ1 x E) F s Δ) (h6 : EndOK Δ x)
    (hdk : ∀ fn, P[f]? = some fn → fn.resOwn = true → fn.resTy.holdsDtor = true → x ∈ s.movedFirst ∧ x ∉ s.assigns)
    (hnr : NoRepl Γ args) : StmtT P ξ Γ F (.letcall x f args s) (exitScope x Δ) := by
  rcases hp with rfl | ⟨hw, hm⟩
  · exact .letcall h1 h2 h3 h4 h5 h6 hdk hnr
  · exact .sub hw (.letcall h1 ((hw.1 x).1.mp h2) h3 h4 h5 h6 hdk (by unfold NoRepl; rw [hm]; exact hnr)) (Or.inl rfl)

theorem inferRhs2_OK (D : List Var) : RhsDec.OK D (inferRhs2 D) :=
  fun _ _ _ _ _ hs hD h => ⟨inferRhs2_sound hs h, inferRhs2_supported hs hD h⟩

/-- Tree-backed RHS decider used by `checkStmt2T`. -/
abbrev RhsTreeDec := CtxT Entry → List Var → Rhs → Option (Entry × CtxT Entry)

def RhsTreeDec.OK (D : List Var) (RT : RhsTreeDec) : Prop :=
  ∀ T F r E T1, Supported2 T.get D → (∀ v ∈ r.vars, v ∈ D) →
    RT T F r = some (E, T1) → RhsT T.get F r E T1.get ∧ Supported2 T1.get D

/-- Wrap an arbitrary `RhsDec` into a `RhsTreeDec`, always delegating to `R`. -/
def rhsTreeOf (D : List Var) (R : RhsDec) : RhsTreeDec := fun T F r =>
  match R T.get F r with
  | some (E, Γ1) => some (E, tblOf D Γ1)
  | none => none

theorem rhsTreeOf_OK {D : List Var} {R : RhsDec} (hR : R.OK D) : RhsTreeDec.OK D (rhsTreeOf D R) := by
  intro T F r E T1 hs hD h
  unfold rhsTreeOf at h
  split at h
  · rename_i E0 Γ1 hr
    simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
    obtain ⟨hrt, hs1⟩ := hR T.get F r E0 Γ1 hs hD hr
    have hself : (tblOf D Γ1).get = Γ1 := ctxOfTbl_self hs1
    rw [hself]
    exact ⟨hrt, hs1⟩
  · cases h

/-- The right-hand sides whose typing leaves the context as it is: a
    borrow, an element or a part lent, a view, an `Arc`'s payload, a share
    (`RhsT.keeps_ctx`). -/
def _root_.A2.Rhs.keeps : Rhs → Bool
  | .borrow _ | .at _ _ | .view _ | .sat _ _ | .fst _ | .snd _ | .field _ _ | .getl _ | .getr _ => true
  -- (AGORA-1738: an `Arc`'s payload lent, a new share of one)
  | .arcGet _ | .arcClone _ => true
  -- (AGORA-1644: a literal of lent parts)
  | .lent _ _ _ => true
  | _ => false

/-- AGORA-1075: such a right-hand side's context after is the context
    before, whatever decides it: every rule of `RhsT` for these forms ends
    in the context it began in. -/
theorem _root_.A2.RhsT.keeps_ctx {Γ : Ctx} {F : List Var} {r : Rhs} {E : Entry} {Γ1 : Ctx}
    (h : RhsT Γ F r E Γ1) (hk : r.keeps = true) : Γ1 = Γ := by
  cases h <;> first | rfl | (simp [Rhs.keeps] at hk)

/-- A move out of `y` (entry `E`, an owner or an `inout .replace`
    parameter), on the tree: `RhsT.moveOwn`, computed. -/
def moveTree (y : Var) (E : Entry) (T : CtxT Entry) (F : List Var) : Option (Entry × CtxT Entry) :=
  if decide (y ∉ F) && ownFreeB y E then
    match moveOKTreeGo y T true with
    | some true => some (⟨E.ty, .own, true, [], E.held, false, false, false, false⟩,
        T.set y (some { E with live := false, dtor := false }))
    | some false => some (⟨E.ty, .own, true, [], E.held, false, false, false, false⟩,
        (T.map (killE .replace false y)).set y (some { E with live := false, dtor := false }))
    | none => none
  else none

/-- A struct literal on the context's tree (AGORA-1599): `inferRhs2d`'s
    `.pair`, each field through `pushArgT`. -/
def pairT (T : CtxT Entry) (F : List Var) (y z : Var) : Option (Entry × CtxT Entry) :=
  match liveE2 T.get y with
  | some Ey => match pushArgT T F y Ey Ey.ty with
    | some (Dy, T1) => match liveE2 T1.get z with
      | some Ez => match pushArgT T1 F z Ez Ez.ty with
        | some (Dz, T2) =>
          if (!Ez.mode.ownSlot || !(decide (z ∈ roots Dy))) && Ey.ty.sliceFlat && Ez.ty.sliceFlat then
            some (⟨.prod Ey.ty Ez.ty, .own, true, [], Dy ++ Dz, false, false, false, false⟩, T2)
          else none
        | none => none
      | none => none
    | none => none
  | none => none

theorem pairT_OK {D : List Var} {T : CtxT Entry} {F : List Var} {y z : Var} {E : Entry} {T1 : CtxT Entry}
    (hs : Supported2 T.get D) (hD : ∀ v ∈ (Rhs.pair y z).vars, v ∈ D) (h : pairT T F y z = some (E, T1)) :
    RhsT T.get F (.pair y z) E T1.get ∧ Supported2 T1.get D := by
  unfold pairT at h
  split at h
  · rename_i Ey hEy
    obtain ⟨hy, hyl⟩ := liveE2_some hEy
    split at h
    · rename_i Dy Ta hpa
      obtain ⟨pa, sa⟩ := pushArgT_sound hs hpa
      have sa' := sa (hD y (by simp [Rhs.vars]))
      split at h
      · rename_i Ez hEz
        obtain ⟨hz, hzl⟩ := liveE2_some hEz
        split at h
        · rename_i Dz Tb hpb
          obtain ⟨pb, sb⟩ := pushArgT_sound sa' hpb
          split at h
          · rename_i hc
            simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
            simp only [Bool.and_eq_true] at hc
            obtain ⟨⟨hc, hfy⟩, hfz⟩ := hc
            refine ⟨.pair hy hyl pa hz hzl pb (fun ho => ?_) ⟨hfy, hfz⟩, sb (hD z (by simp [Rhs.vars]))⟩
            simp only [Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at hc
            rcases hc with h0 | h0
            · rw [ho] at h0; cases h0
            · exact h0
          · cases h
        · cases h
      · cases h
    · cases h
  · cases h

/-- An enum literal on the context's tree (AGORA-1599): its payload `y`
    through `pushArgT`, `b` the type of the other payload, `mk` the enum of
    the payload's type (`inferRhs2d`'s `.inl` and `.inr`). -/
def sumT (T : CtxT Entry) (F : List Var) (y : Var) (b : Ty) (mk : Ty → Ty) : Option (Entry × CtxT Entry) :=
  match liveE2 T.get y with
  | some Ey =>
    if b.ok && Ey.ty.sliceFlat && b.sliceFlat then
      match pushArgT T F y Ey Ey.ty with
      | some (Ds, T1) => some (⟨mk Ey.ty, .own, true, [], Ds, false, false, false, false⟩, T1)
      | none => none
    else none
  | none => none

theorem sumT_OK {D : List Var} {T : CtxT Entry} {F : List Var} {y : Var} {b : Ty} {mk : Ty → Ty} {E : Entry}
    {T1 : CtxT Entry} (hs : Supported2 T.get D) (hD : y ∈ D) (h : sumT T F y b mk = some (E, T1)) :
    ∃ Ey Ds, T.get y = some Ey ∧ Ey.live = true ∧ PushArg T.get F y Ey Ey.ty Ds T1.get ∧ b.ok = true ∧
      (Ey.ty.sliceFlat = true ∧ b.sliceFlat = true) ∧
      E = ⟨mk Ey.ty, .own, true, [], Ds, false, false, false, false⟩ ∧ Supported2 T1.get D := by
  unfold sumT at h
  split at h
  · rename_i Ey hEy
    obtain ⟨hy, hyl⟩ := liveE2_some hEy
    split at h
    · rename_i hb
      split at h
      · rename_i Ds Ta hpa
        obtain ⟨pa, sa⟩ := pushArgT_sound hs hpa
        simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
        simp only [Bool.and_eq_true] at hb
        exact ⟨Ey, Ds, hy, hyl, pa, hb.1.1, ⟨hb.1.2, hb.2⟩, rfl, sa hD⟩
      · cases h
    · cases h
  · cases h

/-- Opt-in tree-preserving RHS decider for deciders extending `inferRhs2` on
    core forms (`expr`, `new`, `slit`, `var`); a form that keeps the context
    (`Rhs.keeps`: `borrow`, `at`, `view`, `sat`, `fst`, `snd`, `getl`,
    `getr`) is decided by `R` on the tree's reads and keeps the tree, where
    it was read back into a table over the whole domain (AGORA-1075: 80
    `vec_at`s in one function cost the kernel 33 s and 2.7 GB), and so do
    a struct and an enum literal (`pairT`, `sumT`, AGORA-1599: each store to
    a struct's field makes the struct again); other forms delegate to `R`. -/
def rhsTreeFast (D : List Var) (R : RhsDec) : RhsTreeDec := fun T F r =>
  match r with
  | .expr e => if checkExpr2 T.get e then some (intE, T) else none
  | .new t => if (Ty.vec t).ok then some (⟨.vec t, .own, true, [], [], false, false, false, false⟩, T) else none
  | .slit _ => some (⟨.slice .int, .bor, true, [], [], false, false, false, false⟩, T)
  | .var y =>
    match liveE2 T.get y with
    | some E =>
      match E.mode with
      | .own => moveTree y E T F
      -- AGORA-1095: a move out of an `inout .replace` parameter, the caller's own binding
      | .inout .replace => moveTree y E T F
      | .rootb => some (⟨E.ty, .bor, true, derive y E .self, E.held, false, false, false, false⟩, T)
      | .bor => some ({ E with dtor := false, dbind := false }, T)
      | _ => none
    | none => none
  | .pair y z => pairT T F y z
  | .inl y b => sumT T F y b fun t => .sum t b
  | .inr a y => sumT T F y a fun t => .sum a t
  | _ =>
    if r.keeps then
      match R T.get F r with
      | some (E, _) => some (E, T)
      | none => none
    else rhsTreeOf D R T F r

theorem moveTree_OK {D : List Var} {T : CtxT Entry} {F : List Var} {y : Var} {E0 E : Entry} {T1 : CtxT Entry}
    (hs : Supported2 T.get D) (hD : ∀ v ∈ (Rhs.var y).vars, v ∈ D) (hy : T.get y = some E0) (hl : E0.live = true)
    (hcan : canDo E0.mode .replace) (h : moveTree y E0 T F = some (E, T1)) :
    RhsT T.get F (.var y) E T1.get ∧ Supported2 T1.get D := by
  unfold moveTree at h
  split at h
  · rename_i hF
    simp only [Bool.and_eq_true] at hF
    obtain ⟨hF, hof⟩ := hF
    split at h
    · rename_i hg
      simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
      obtain ⟨hok, hnh⟩ := moveOKTreeGo_sound hg
      obtain ⟨hnp, hdt⟩ := moveOK_of_all_entry hok
      have hk : kill .replace false y T.get = T.get := kill_eq_self_of_noHits (hnh rfl).2
      have heq : (T.set y (some { E0 with live := false, dtor := false })).get =
          setE (kill .replace false y T.get) y { E0 with live := false, dtor := false } := by
        rw [set_get_eq_upd, hk]; rfl
      rw [heq]
      exact ⟨.moveOwn hy hl hcan (of_decide_eq_true hF) hnp hdt (ownFreeB_sound hof),
        supported2_setE (supported2_kill hs _ _ _) (hD y (by simp [Rhs.vars])) _⟩
    · rename_i hg
      simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
      obtain ⟨hok, _⟩ := moveOKTreeGo_sound hg
      obtain ⟨hnp, hdt⟩ := moveOK_of_all_entry hok
      have heq : ((T.map (killE .replace false y)).set y (some { E0 with live := false, dtor := false })).get =
          setE (kill .replace false y T.get) y { E0 with live := false, dtor := false } := by
        rw [set_get_eq_upd, map_killE_get]; rfl
      rw [heq]
      exact ⟨.moveOwn hy hl hcan (of_decide_eq_true hF) hnp hdt (ownFreeB_sound hof),
        supported2_setE (supported2_kill hs _ _ _) (hD y (by simp [Rhs.vars])) _⟩
    · cases h
  · cases h

theorem rhsTreeFast_OK {D : List Var} {R : RhsDec} (hR : R.OK D) : RhsTreeDec.OK D (rhsTreeFast D R) := by
  intro T F r E T1 hs hD h
  cases r with
  | expr e =>
    simp only [rhsTreeFast] at h; split at h
    · rename_i he; simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
      exact ⟨.expr (checkExpr2_sound he), hs⟩
    · cases h
  | new t =>
    simp only [rhsTreeFast] at h; split at h
    · rename_i ht; simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
      exact ⟨.new ht, hs⟩
    · cases h
  | slit n =>
    simp only [rhsTreeFast, Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
    exact ⟨.slit, hs⟩
  | var y =>
    simp only [rhsTreeFast] at h
    split at h
    · rename_i E0 hE0
      obtain ⟨hy, hl⟩ := liveE2_some hE0
      split at h
      · rename_i hm; exact moveTree_OK hs hD hy hl (Or.inl hm) h
      · rename_i hm; exact moveTree_OK hs hD hy hl (Or.inr ⟨_, hm, Eff.le_refl _⟩) h
      · rename_i hm; simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
        exact ⟨.copyRoot hy hl hm, hs⟩
      · rename_i hm; simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
        exact ⟨.copyBor hy hl hm, hs⟩
      · cases h
    · cases h
  | pair y z =>
    simp only [rhsTreeFast] at h
    exact pairT_OK hs hD h
  | inl y b =>
    simp only [rhsTreeFast] at h
    obtain ⟨Ey, Ds, hy, hyl, pa, hb, hf, rfl, s1⟩ := sumT_OK hs (hD y (by simp [Rhs.vars])) h
    exact ⟨.inl hy hyl pa hb hf, s1⟩
  | inr a y =>
    simp only [rhsTreeFast] at h
    obtain ⟨Ey, Ds, hy, hyl, pa, ha, hf, rfl, s1⟩ := sumT_OK hs (hD y (by simp [Rhs.vars])) h
    exact ⟨.inr hy hyl pa ha hf, s1⟩
  | _ =>
    simp only [rhsTreeFast] at h
    split at h
    · rename_i hk
      split at h
      · rename_i E0 Γ1 hr
        simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
        obtain ⟨hrt, _⟩ := hR T.get F _ E0 Γ1 hs hD hr
        have hΓ := hrt.keeps_ctx hk
        subst hΓ
        exact ⟨hrt, hs⟩
      · cases h
    · exact rhsTreeOf_OK hR T F _ E T1 hs hD h

/-- `letcall`'s destructor premise: a call handing back an owned value of a
    destructor type binds it to a `letd` first thing, and assigns it nothing. -/
def dtorHeadB (P : Prog) (f : Nat) (x : Var) (s : Stmt) : Bool :=
  match fnOf P f with
  | some fn => !(fn.resOwn && fn.resTy.holdsDtor) || (decide (x ∈ s.movedFirst) && decide (x ∉ s.assigns))
  | none => true

theorem dtorHeadB_sound {P : Prog} {f : Nat} {x : Var} {s : Stmt} (h : dtorHeadB P f x s = true) :
    ∀ fn, P[f]? = some fn → fn.resOwn = true → fn.resTy.holdsDtor = true → x ∈ s.movedFirst ∧ x ∉ s.assigns := by
  intro fn hf ho hd
  unfold dtorHeadB at h
  rw [fnOf_eq, hf] at h
  simp only [ho, hd, Bool.and_self, Bool.not_true, Bool.false_or, Bool.and_eq_true, decide_eq_true_eq] at h
  exact h

def prodOf2 : Ty → Option (Ty × Ty)
  | .prod a b => some (a, b)
  | _ => none

theorem prodOf2_some {t a b : Ty} (h : prodOf2 t = some (a, b)) : t = .prod a b := by
  cases t <;> simp [prodOf2] at h; obtain ⟨rfl, rfl⟩ := h; rfl

def isPanic : Stmt → Bool
  | .panic => true
  | _ => false

theorem isPanic_eq {s : Stmt} (h : isPanic s = true) : s = .panic := by
  cases s <;> simp_all [isPanic]

/-- The modes an assignment may join. -/
def assignModes2 (Ex E : Entry) : Bool :=
  decide (Ex.mode = .own ∧ E.mode = .own ∨ Ex.mode = .inout .replace ∧ E.mode = .own ∨
    Ex.mode = .bor ∧ E.mode = .bor)

/-- A2's `StmtT` for the core statements and calls, computed. -/
theorem supported2_exitRoot {Γ : Ctx} {D : List Var} (h : Supported2 Γ D) (p : Var) (Ds : List Dep) :
    Supported2 (exitRoot p Ds Γ) D := fun v hv => by
  unfold exitRoot; simp only [upd]; split <;> simp [h v hv]

/-- `Anchored`, decided: every unbound dependency's root is frozen. -/
def anchoredB (E : Entry) (F : List Var) : Bool :=
  E.vdeps.all fun d => !(decide (d.kind.bound = .none)) || decide (d.root ∈ F)

theorem anchoredB_sound {E : Entry} {F : List Var} (h : anchoredB E F = true) : Anchored E F := by
  intro d hd hb
  simp only [anchoredB, List.all_eq_true] at h
  have := h d hd
  simp only [hb, decide_true, Bool.not_true, Bool.false_or, decide_eq_true_eq] at this
  exact this

/-- `rbind`'s end condition, decided: what the borrowed binding may change
    by name is another root, still bound as a root at the scope's end. -/
def rbindKeptB (Δ : Ctx) (p : Var) (Ds : List Dep) : Bool :=
  Ds.all fun d => decide (d.kind.bound = .none) ||
    (decide (d.root ≠ p) && match Δ d.root with | some Er => Er.mode.isRoot | none => false)

theorem rbindKeptB_sound {Δ : Ctx} {p : Var} {Ds : List Dep} (h : rbindKeptB Δ p Ds = true) :
    ∀ d ∈ Ds, d.kind.bound ≠ .none → d.root ≠ p ∧ ∃ Er, Δ d.root = some Er ∧ Er.mode.isRoot = true := by
  intro d hd hb
  simp only [rbindKeptB, List.all_eq_true] at h
  have := h d hd
  simp only [hb, decide_false, Bool.false_or, Bool.and_eq_true, decide_eq_true_eq] at this
  obtain ⟨h1, h2⟩ := this
  refine ⟨h1, ?_⟩
  revert h2
  cases hΔ : Δ d.root with
  | none => intro h2; cases h2
  | some Er => intro h2; exact ⟨Er, rfl, h2⟩

/-- `KeepOut`, decided over the domain: a name off the spine keeps its
    mode and type (a borrowed root its whole entry), and the end binds only
    names off the spine that were bound before. -/
def keepOutB (D : List Var) (Γ Δ : Ctx) (sp : List Var) : Bool :=
  D.all (fun v => match Γ v with
    | some E => decide (v ∈ sp) || (match Δ v with
      | some E' => decide (E'.mode = E.mode) && decide (E'.ty = E.ty) &&
          (!(decide (E.mode = .rootb)) || decide (E' = E))
      | none => false)
    | none => true) &&
  D.all (fun v => match Δ v with
    | some _ => decide (v ∉ sp) && (Γ v).isSome
    | none => true)

theorem keepOutB_sound {D : List Var} {Γ Δ : Ctx} {sp : List Var} (hs : Supported2 Γ D)
    (hsΔ : Supported2 Δ D) (h : keepOutB D Γ Δ sp = true) : KeepOut Γ Δ sp := by
  simp only [keepOutB, Bool.and_eq_true, List.all_eq_true] at h
  obtain ⟨h1, h2⟩ := h
  refine ⟨fun v E hE hv => ?_, fun v E' hE' => ?_⟩
  · have := h1 v (mem_of_some2 hs hE)
    rw [hE] at this
    simp only [hv, decide_false, Bool.false_or] at this
    revert this
    cases hΔ : Δ v with
    | none => intro h; cases h
    | some E' =>
      intro h
      simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', decide_eq_true_eq,
        decide_eq_false_iff_not] at h
      obtain ⟨⟨hm, ht⟩, hr⟩ := h
      exact ⟨E', rfl, hm, ht, fun hb => hr.resolve_left (fun hn => hn hb)⟩
  · have := h2 v (mem_of_some2 hsΔ hE')
    rw [hE'] at this
    simp only [Bool.and_eq_true, decide_eq_true_eq, Option.isSome_iff_exists] at this
    exact ⟨this.1, this.2⟩

/-- `x` is bound and live in `Γ`. -/
def liveAtB (Γ : Ctx) (x : Var) : Bool :=
  match Γ x with | some E => E.live | none => false

theorem liveAtB_sound {Γ : Ctx} {x : Var} (h : liveAtB Γ x = true) : ∃ E, Γ x = some E ∧ E.live = true := by
  unfold liveAtB at h
  revert h
  cases hx : Γ x with
  | none => intro h; cases h
  | some E => intro h; exact ⟨E, rfl, h⟩

/-! ### Duplicate dependencies dropped (AGORA-988)

A push appends what the pushed value depends on to what the `Vec` holds,
and a call appends what its arguments hold; repeated, the lists grow
geometrically (github#2242's review). `Entry.dedup2` drops the
duplicates. The entry says what it said (`EntryWeaker.dedup2`: every
clause of `EntryWeaker` is stated by membership), so a context with some
entries deduplicated is `Weaker` than the one it came from once it is well
formed, which the checker decides. The drop is then one `sub` step: on the
context a call's continuation starts from (`settleT`), or on the context
a push ends in (`settleOutT`, which also needs the start well formed).
Either way only the entries the statement built are touched: the context
stays the tree it was (AGORA-1075, AGORA-1078; before, it was read into a
table over the whole domain). Where a check fails, the tree is the exact
context, so no program is refused for it. -/

/-- An entry with duplicates dropped from both lists. A fixed entry stays
    as it is: `EntryWeaker` keeps one exactly. -/
def _root_.A2.Entry.dedup2 (E : Entry) : Entry :=
  if fixedB E then E else { E with path := dedupL E.path, held := dedupL E.held }

theorem EntryWeaker.dedup2 (E : Entry) : EntryWeaker E E.dedup2 := by
  unfold Entry.dedup2
  cases hf : fixedB E
  · have hnf := fixedB_sound hf
    simp only [Bool.false_eq_true, ite_false]
    exact ⟨rfl, rfl, fun h => absurd h hnf, fun hl => ⟨hl, fun _ => sub_dedupL, sub_dedupL⟩,
      fun hd => ⟨hd, sub_dedupL⟩, rfl, fun hd => Or.inl hd, fun _ _ _ _ _ => mem_dedupL,
      fun _ _ _ hfr => ⟨hfr, dedupL_sub⟩, fun _ _ h => h⟩
  · simp only [ite_true]; exact EntryWeaker.refl E

/-- ... and the other way: the original is weaker than its deduplicated
    entry, so the two say the same (AGORA-988's `Weaker.dedup`, both ways). -/
theorem EntryWeaker.of_dedup2 (E : Entry) : EntryWeaker E.dedup2 E := by
  unfold Entry.dedup2
  cases hf : fixedB E
  · have hnf := fixedB_sound hf
    simp only [Bool.false_eq_true, ite_false]
    exact ⟨rfl, rfl, fun h => absurd h hnf, fun hl => ⟨hl, fun _ => dedupL_sub, dedupL_sub⟩,
      fun hd => ⟨hd, dedupL_sub⟩, rfl, fun hd => Or.inl hd, fun _ _ _ _ _ => mem_dedupL.symm,
      fun _ _ _ hfr => ⟨hfr, sub_dedupL⟩, fun _ _ h => h⟩
  · simp only [ite_true]; exact EntryWeaker.refl E

/-- AGORA-1077: a deduplicated entry holds what it held. -/
theorem Entry.dedup2_vdeps (E : Entry) (d : Dep) : d ∈ E.dedup2.vdeps ↔ d ∈ E.vdeps := by
  unfold Entry.dedup2
  split
  · exact Iff.rfl
  · simp only [Entry.vdeps, List.mem_append]
    split <;> simp [mem_dedupL]

/-- Does dropping duplicates change one of the entries of `vs`? -/
def dupsAt2 (vs : List Var) (Γ : Ctx) : Bool :=
  vs.any fun v => match Γ v with
    | some E => decide (E.dedup2 ≠ E)
    | none => false

/-- `Γ` with the entries of `vs` deduplicated, read into a table over `D`. -/
def dedupTbl2 (D vs : List Var) (Γ : Ctx) : CtxT Entry := tblOf D (mapAt Entry.dedup2 vs Γ)

theorem supported2_tbl {D : List Var} (L : Var → Option Entry) : Supported2 (ctxOfTbl (tblOf D L)) D :=
  fun _ hv => ctxOfTbl_none _ hv

/-- The deduplicated context is weaker, once it is well formed. -/
theorem weaker_dedup2 {Γ : Ctx} {D : List Var} (hs : Supported2 Γ D) (vs : List Var)
    (hw : CtxWF (ctxOfTbl (dedupTbl2 D vs Γ))) (hn : NameWF (ctxOfTbl (dedupTbl2 D vs Γ))) :
    Weaker Γ (ctxOfTbl (dedupTbl2 D vs Γ)) := by
  refine ⟨fun v => ?_, hw, hn, NewNoReach.of_le fun v E' hv => ?_⟩
  rotate_left
  · unfold dedupTbl2 at hv
    rcases ctxOfTbl_mapAt hs Entry.dedup2 vs v with e | e <;> rw [e] at hv
    · exact ⟨E', hv, fun _ hd => hd⟩
    · obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp hv
      exact ⟨E, hE, fun d hd => (Entry.dedup2_vdeps E d).mp hd⟩
  unfold dedupTbl2
  rcases ctxOfTbl_mapAt hs Entry.dedup2 vs v with e | e <;> rw [e]
  · exact ⟨Iff.rfl, fun E E' h1 h2 => by rw [h1] at h2; cases h2; exact EntryWeaker.refl E⟩
  · refine ⟨by cases Γ v <;> simp, fun E E' h1 h2 => ?_⟩
    rw [h1] at h2; cases h2; exact EntryWeaker.dedup2 E

/-- ... and the other way, once the context it came from is well formed:
    the context and its deduplicated table are `Weaker` of each other. -/
theorem weaker_of_dedup2 {Γ : Ctx} {D : List Var} (hs : Supported2 Γ D) (vs : List Var)
    (hw : CtxWF Γ) (hn : NameWF Γ) : Weaker (ctxOfTbl (dedupTbl2 D vs Γ)) Γ := by
  refine ⟨fun v => ?_, hw, hn, NewNoReach.of_le fun v E hv => ?_⟩
  rotate_left
  · unfold dedupTbl2
    rcases ctxOfTbl_mapAt hs Entry.dedup2 vs v with e | e <;> rw [e]
    · exact ⟨E, hv, fun _ hd => hd⟩
    · rw [hv]; exact ⟨E.dedup2, rfl, fun d hd => (Entry.dedup2_vdeps E d).mpr hd⟩
  unfold dedupTbl2
  rcases ctxOfTbl_mapAt hs Entry.dedup2 vs v with e | e <;> rw [e]
  · exact ⟨Iff.rfl, fun E E' h1 h2 => by rw [h1] at h2; cases h2; exact EntryWeaker.refl E⟩
  · refine ⟨by cases Γ v <;> simp, fun E E' h1 h2 => ?_⟩
    cases hv : Γ v with
    | none => rw [hv] at h1; cases h1
    | some E0 => rw [hv] at h1 h2; cases h1; cases h2; exact EntryWeaker.of_dedup2 _

/-- The tree with the entries of `vs` deduplicated, each set in place: the
    rest of the tree is shared, not rebuilt. -/
def dedupAtT (vs : List Var) (T : CtxT Entry) : CtxT Entry :=
  vs.foldr (fun v T => match T.get v with
    | some E => T.set v (some E.dedup2)
    | none => T) T

/-- Each entry of the deduplicated tree is weaker than the tree's own, and
    an absent slot stays absent. -/
theorem dedupAtT_rel (vs : List Var) (T : CtxT Entry) (v : Var) :
    ((dedupAtT vs T).get v = none ↔ T.get v = none) ∧
    ∀ E E', T.get v = some E → (dedupAtT vs T).get v = some E' → EntryWeaker E E' := by
  induction vs with
  | nil => exact ⟨Iff.rfl, fun E E' h1 h2 => by simp only [dedupAtT, List.foldr_nil] at h2; rw [h1] at h2; cases h2; exact EntryWeaker.refl E⟩
  | cons a vs ih =>
    have hstep : dedupAtT (a :: vs) T = (match (dedupAtT vs T).get a with
        | some E => (dedupAtT vs T).set a (some E.dedup2)
        | none => dedupAtT vs T) := rfl
    rw [hstep]
    cases ha : (dedupAtT vs T).get a with
    | none => exact ih
    | some Ea =>
      show (((dedupAtT vs T).set a (some Ea.dedup2)).get v = none ↔ T.get v = none) ∧
        ∀ E E', T.get v = some E → ((dedupAtT vs T).set a (some Ea.dedup2)).get v = some E' → EntryWeaker E E'
      rw [CtxT.get_set]
      by_cases hv : v = a
      · subst hv
        simp only [↓reduceIte]
        have hne : T.get v ≠ none := fun hn => by rw [ih.1.mpr hn] at ha; cases ha
        constructor
        · exact ⟨fun h => (by cases h), fun h => absurd h hne⟩
        · intro E E' h1 h2
          cases h2
          exact (ih.2 E Ea h1 ha).trans (EntryWeaker.dedup2 Ea)
      · simp only [hv, ↓reduceIte]; exact ih

/-- AGORA-1077: ... and holds what the tree's own held. -/
theorem dedupAtT_mem (vs : List Var) (T : CtxT Entry) (v : Var) :
    ∀ E', (dedupAtT vs T).get v = some E' → ∃ E, T.get v = some E ∧ ∀ d, d ∈ E'.vdeps ↔ d ∈ E.vdeps := by
  induction vs with
  | nil => intro E' h; exact ⟨E', by simpa [dedupAtT] using h, fun _ => Iff.rfl⟩
  | cons a vs ih =>
    have hstep : dedupAtT (a :: vs) T = (match (dedupAtT vs T).get a with
        | some E => (dedupAtT vs T).set a (some E.dedup2)
        | none => dedupAtT vs T) := rfl
    rw [hstep]
    cases ha : (dedupAtT vs T).get a with
    | none => exact ih
    | some Ea =>
      intro E' h
      change ((dedupAtT vs T).set a (some Ea.dedup2)).get v = some E' at h
      rw [CtxT.get_set] at h
      by_cases hv : v = a
      · subst hv
        simp only [↓reduceIte, Option.some.injEq] at h; subst h
        obtain ⟨E, hE, hi⟩ := ih Ea ha
        exact ⟨E, hE, fun d => (Entry.dedup2_vdeps Ea d).trans (hi d)⟩
      · simp only [hv, ↓reduceIte] at h; exact ih E' h

/-- The tree a call answers, settled (AGORA-1075): its duplicates dropped
    at the entries of `vs`, the call's result and its arguments, if that
    changes them and keeps the context well formed; else the tree itself. No
    slot outside `vs` is read: the tree is not rebuilt over the domain. -/
def settleT (vs : List Var) (T : CtxT Entry) : CtxT Entry :=
  if dupsAt2 vs T.get then
    let L := dedupAtT vs T
    if ctxWF2BTree L && nameWFBTree L then L else T
  else T

theorem settleT_supported {T : CtxT Entry} {D : List Var} (hs : Supported2 T.get D) (vs : List Var) :
    Supported2 (settleT vs T).get D := by
  unfold settleT
  split
  · simp only; split
    · exact fun v hv => (dedupAtT_rel vs T v).1.mpr (hs v hv)
    · exact hs
  · exact hs

theorem settleT_weaker (T : CtxT Entry) (vs : List Var) :
    (settleT vs T).get = T.get ∨ Weaker T.get (settleT vs T).get := by
  unfold settleT
  split
  · simp only; split
    · rename_i hc
      simp only [Bool.and_eq_true] at hc
      exact Or.inr ⟨fun v => ⟨(dedupAtT_rel vs T v).1.symm, (dedupAtT_rel vs T v).2⟩,
        ctxWF2BTree_sound hc.1, nameWFBTree_sound hc.2, NewNoReach.of_le fun v E' hv => by
          obtain ⟨E, hE, hi⟩ := dedupAtT_mem vs T v E' hv
          exact ⟨E, hE, fun d hd => (hi d).mp hd⟩⟩
    · exact Or.inl rfl
  · exact Or.inl rfl

/-- A statement typed from the settled tree is typed from the tree itself:
    one `sub` step. -/
theorem stmtT_settleT {P : Prog} {ξ : Exits} {T : CtxT Entry} {F : List Var} {s : Stmt} {Δ : Ctx}
    (vs : List Var) (ht : StmtT P ξ (settleT vs T).get F s Δ) : StmtT P ξ T.get F s Δ := by
  rcases settleT_weaker T vs with e | w
  · rw [e] at ht; exact ht
  · exact .sub w ht (Or.inl rfl)
/-! ### A context handed on in constructor form (AGORA-1599)

A context a statement ends in is a term: a table settled, set and mapped.
The kernel hands it to the next statement as it is, unreduced, and reduces it
again for each path that reads it (its cache answers for one term, and the
reads below a call ask through many), so a statement's check cost the
statements before it. `forceT` builds the tree it stands for once, node by
node, each entry's lists and flags too, and hands that on: what reads it then
finds constructors. An entry's type is handed on as it is: it is a type of the
program, or a part of one. It is the idea of `C.Elab.headNF`, for a value
that is needed whole. -/

/-- `k b`, with `b` reduced first. -/
def forceB {α : Type} (b : Bool) (k : Bool → α) : α :=
  Bool.casesOn b (k false) (k true)

def forceKind {α : Type} (x : Kind) (k : Kind → α) : α :=
  match x with
  | .self => k .self
  | .inner => k .inner
  | .innerAt i => k (.innerAt i)
  | .fld p => k (.fld p)
  | .view => k .view
  | .name b t => k (.name b t)
  | .share => k .share
  | .own => k .own

def forceDeps {α : Type} : List Dep → (List Dep → α) → α
  | [], k => k []
  | ⟨r, x⟩ :: ds, k => forceKind x fun x => forceDeps ds fun ds => k (⟨r, x⟩ :: ds)

def forceMode {α : Type} (m : Mode) (k : Mode → α) : α :=
  match m with
  | .own => k .own
  | .inout b => k (.inout b)
  | .rootb => k .rootb
  | .bor => k .bor
  | .region => k .region
  | .dyn => k .dyn

def forceE {α : Type} (E : Entry) (k : Entry → α) : α :=
  match E with
  | ⟨t, m, l, p, h, d, db, fr, hf⟩ =>
    forceMode m fun m => forceB l fun l => forceDeps p fun p => forceDeps h fun h => forceB d fun d =>
    forceB db fun db => forceB fr fun fr => forceB hf fun hf => k ⟨t, m, l, p, h, d, db, fr, hf⟩

def forceO {α : Type} (o : Option Entry) (k : Option Entry → α) : α :=
  match o with
  | none => k none
  | some E => forceE E fun E => k (some E)

/-- `k T`, with the tree `T` built first. -/
def forceT {α : Type} : CtxT Entry → (CtxT Entry → α) → α
  | .empty, k => k .empty
  | .node v l r, k => forceO v fun v => forceT l fun l => forceT r fun r => k (.node v l r)

theorem forceB_eq {α : Type} (b : Bool) (k : Bool → α) : forceB b k = k b := by cases b <;> rfl

theorem forceKind_eq {α : Type} (x : Kind) (k : Kind → α) : forceKind x k = k x := by cases x <;> rfl

theorem forceDeps_eq {α : Type} : ∀ (ds : List Dep) (k : List Dep → α), forceDeps ds k = k ds
  | [], _ => rfl
  | ⟨r, x⟩ :: ds, k => by simp only [forceDeps, forceKind_eq, forceDeps_eq ds]

theorem forceMode_eq {α : Type} (m : Mode) (k : Mode → α) : forceMode m k = k m := by cases m <;> rfl

theorem forceE_eq {α : Type} (E : Entry) (k : Entry → α) : forceE E k = k E := by
  cases E; simp only [forceE, forceMode_eq, forceB_eq, forceDeps_eq]

theorem forceO_eq {α : Type} (o : Option Entry) (k : Option Entry → α) : forceO o k = k o := by
  cases o with
  | none => rfl
  | some E => simp only [forceO, forceE_eq]

/-- A forced context is the context: what is checked is what was. -/
theorem forceT_eq {α : Type} : ∀ (T : CtxT Entry) (k : CtxT Entry → α), forceT T k = k T
  | .empty, _ => rfl
  | .node v l r, k => by simp only [forceT, forceO_eq, forceT_eq l, forceT_eq r]

/-- What a call answers, handed on. Where the call may have changed the
    context (`changes`), its result's entry and the context after it are
    built first. A call that changes nothing hands back the caller's own
    tree, which is built already: building it again would cost each plain
    call a walk of the context. -/
def forceAns (changes : Bool) (r : Option (Entry × CtxT Entry)) : Option (Entry × CtxT Entry) :=
  if changes then
    match r with
    | some (E, T1) => forceE E fun E => forceT T1 fun T1 => some (E, T1)
    | none => none
  else r

theorem forceAns_eq (changes : Bool) (r : Option (Entry × CtxT Entry)) : forceAns changes r = r := by
  cases changes with
  | false => rfl
  | true =>
    cases r with
    | none => rfl
    | some p => simp only [forceAns, forceE_eq, forceT_eq, ite_true]

/-- The tree a push ends in, settled (AGORA-1078): its duplicates dropped
    at the entries of `vs` (`settleT`), where the tree the push started from
    is well formed (the `sub` step needs both ends weaker than themselves).
    Neither tree is read into a table over the domain. -/
def settleOutT (vs : List Var) (T TΔ : CtxT Entry) : CtxT Entry :=
  if dupsAt2 vs TΔ.get && (ctxWF2BTree T && nameWFBTree T) then settleT vs TΔ else TΔ

theorem settleOutT_supported {T TΔ : CtxT Entry} {D : List Var} (hs : Supported2 TΔ.get D) (vs : List Var) :
    Supported2 (settleOutT vs T TΔ).get D := by
  unfold settleOutT
  split
  · exact settleT_supported hs vs
  · exact hs

theorem settleOutT_out (T TΔ : CtxT Entry) (vs : List Var) :
    TΔ.get = (settleOutT vs T TΔ).get ∨ (Weaker T.get T.get ∧ Weaker TΔ.get (settleOutT vs T TΔ).get) := by
  unfold settleOutT
  split
  · rename_i hc
    simp only [Bool.and_eq_true] at hc
    rcases settleT_weaker TΔ vs with e | w
    · exact Or.inl e.symm
    · exact Or.inr ⟨Weaker.refl (ctxWF2BTree_sound hc.2.1) (nameWFBTree_sound hc.2.2), w⟩
  · exact Or.inl rfl

/-- The push, decided on the context's tree (AGORA-1078): the verdict is read
    off the tree's entries, and the context after is built on the tree: the
    element's hand-over (`pushArg2T`), the reallocation's kill as a map, the
    vector's entry as a set, its duplicates dropped at that entry
    (`settleOutT`). -/
def pushBT (T : CtxT Entry) (F : List Var) (x y : Var) : Option (CtxT Entry) :=
  match liveE2 T.get x, liveE2 T.get y with
  | some Ex, some Ey =>
    match vecElem2 Ex.ty with
    | some t =>
      if canDoB2 Ex.mode .realloc ∧ x ∉ F ∧ Ey.ty = t ∧ y ≠ x ∧ ownFreeB x Ex = true then
        match pushArgT T F y Ey t with
        | some (Ds, T1) =>
          if x ∈ roots Ds then none else
          match liveE2 T1.get x with
          | some Ex1 =>
            if dtorSafeT T1 .realloc t.holdsView x && (!Ex1.dbind || subB2 (ownHeld true t Ds) Ex1.held) then
              some (settleOutT [x] T
                ((killT .realloc t.holdsView x T1).set x
                  (some (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t Ds, heldFresh := Ex1.heldFresh && !t.holdsView }))))
            else none
          | none => none
        | none => none
      else none
    | none => none
  | _, _ => none

/-- AGORA-1058: `pushBT`'s answer, as the push rule's premises (`PushT`)
    and the weakening its settling makes: what an exits context asks of an
    element's give-back (`Exits.give`). -/
theorem pushBT_soundP {D : List Var} {T : CtxT Entry} {F : List Var} {x y : Var} {TΔ : CtxT Entry}
    (hs : Supported2 T.get D) (hD : ∀ v ∈ (Stmt.push x y).vars, v ∈ D) (h : pushBT T F x y = some TΔ) :
    ∃ Δ0, PushT T.get F x y Δ0 ∧ (Δ0 = TΔ.get ∨ (Weaker T.get T.get ∧ Weaker Δ0 TΔ.get)) ∧
      Supported2 TΔ.get D := by
  simp only [pushBT] at h
  split at h
  · rename_i Ex Ey hEx hEy
    obtain ⟨hx, hxl⟩ := liveE2_some hEx
    obtain ⟨hy, hyl⟩ := liveE2_some hEy
    split at h
    · rename_i t ht
      split at h
      · rename_i hc
        obtain ⟨hcd, hF, hty, hne, hofx⟩ := hc
        split at h
        · rename_i Ds T1 hpa
          obtain ⟨hpa', hs1⟩ := pushArgT_sound hs hpa
          have hs1' := hs1 (hD y (by simp [Stmt.vars]))
          split at h
          · cases h
          · rename_i hroot
            split at h
            · rename_i Ex1 hEx1
              obtain ⟨hx1, hx1l⟩ := liveE2_some hEx1
              split at h
              · rename_i hc2
                simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true'] at hc2
                obtain ⟨hds, hdb⟩ := hc2
                simp only [Option.some.injEq] at h; subst h
                have hsΔ := supported2_setE (supported2_kill hs1' .realloc t.holdsView x) (hD x (by simp [Stmt.vars]))
                  (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t Ds, heldFresh := Ex1.heldFresh && !t.holdsView })
                have hget : ((killT .realloc t.holdsView x T1).set x
                      (some (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t Ds, heldFresh := Ex1.heldFresh && !t.holdsView }))).get =
                    setE (kill .realloc t.holdsView x T1.get) x
                      (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t Ds, heldFresh := Ex1.heldFresh && !t.holdsView }) := by
                  rw [set_get_eq_upd, killT_get]; rfl
                rw [← hget] at hsΔ
                refine ⟨_, ⟨T1.get, Ex, Ey, Ex1, t, Ds, hx, hxl, vecElem2_some ht, canDoB2_sound hcd, hF, hy, hyl,
                  hty, hne, hpa', hroot, hx1, hx1l, dtorSafeT_sound hds, fun hdb' => ?_, ownFreeB_sound hofx, rfl⟩,
                  hget ▸ settleOutT_out T _ [x], settleOutT_supported hsΔ [x]⟩
                rcases hdb with h0 | h0
                · rw [hdb'] at h0; cases h0
                · exact subB2_sound h0
              · cases h
            · cases h
        · cases h
      · cases h
    · cases h
  · cases h

theorem pushBT_sound {P : Prog} {D : List Var} {ξ : Exits} {T : CtxT Entry} {F : List Var} {x y : Var}
    {TΔ : CtxT Entry}
    (hs : Supported2 T.get D) (hD : ∀ v ∈ (Stmt.push x y).vars, v ∈ D) (h : pushBT T F x y = some TΔ) :
    StmtT P ξ T.get F (.push x y) TΔ.get ∧ Supported2 TΔ.get D := by
  obtain ⟨Δ0, hp, ho, hsup⟩ := pushBT_soundP hs hD h
  obtain ⟨Γ1, Ex, Ey, Ex1, t, Ds, h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13, h14, h15, h16, rfl⟩ := hp
  have ht := StmtT.push (P := P) (ξ := ξ) h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 h14 h15 h16
  rcases ho with e | ⟨wΓ, w⟩
  · rw [← e]; exact ⟨ht, e ▸ hsup⟩
  · exact ⟨.sub wΓ ht (Or.inr w), hsup⟩

/-- The payload type of a lock or cell type. -/
def lockPay : Ty → Option Ty
  | .lk t => some t
  | .cell t => some t
  | _ => none

theorem lockPay_sound {E : Entry} {t : Ty} (h : lockPay E.ty = some t) : E.lockOf t := by
  unfold Entry.lockOf
  revert h
  cases E.ty <;> simp [lockPay]

/-- No function of the program changes elements through a borrow by itself:
    then none does through a call either (`ThruFn.none`). Most programs have
    no such function, and this asks each body once. -/
def thruNoneB (P : Prog) : Bool := P.all fun fn => !fn.body.hasThru

theorem ThruFn.none {P : Prog} (h : thruNoneB P = true) {f : Nat} : ¬ ThruFn P f := by
  intro ht
  induction ht with
  | here hP hb =>
    have := List.all_eq_true.mp h _ (List.mem_of_getElem? hP)
    rw [hb] at this; cases this
  | call _ _ _ ih => exact ih

/-- What a body says of the through-changing set, as one number: bit 0 where
    it changes elements through a borrow (`hasThru`), bit `g + 1` where it
    calls function `g` (`calls`). The kernel works it out once a body, whatever
    set it is asked against: the rounds that grow the set (`thruIter`) and the
    check that it is closed each read the number, not the body. (On a program
    of 1326 functions, whose verdict is 77 theorems that each need the set, it
    took 16 s and 3.5 GB of each read off the bodies, and takes 2 s and 0.4 GB.) -/
def _root_.A2.Stmt.thruMask : Stmt → Nat
  | .seq a b => Nat.lor a.thruMask b.thruMask
  | .ite _ a b => Nat.lor a.thruMask b.thruMask
  | .letv _ _ s => s.thruMask
  | .letcall _ f _ s => Nat.lor (Nat.shiftLeft 2 f) s.thruMask
  | .while _ s => s.thruMask
  | .scope _ s => s.thruMask
  | .rbind _ s => s.thruMask
  | .frozen _ _ s => s.thruMask
  | .letrec _ f s => Nat.lor (Nat.shiftLeft 2 f) s.thruMask
  | .catchR _ _ s => s.thruMask
  | .unpair _ _ _ s => s.thruMask
  | .callc _ _ _ f _ s => Nat.lor (Nat.shiftLeft 2 f) s.thruMask
  | .letd _ f _ s => Nat.lor (Nat.shiftLeft 2 f) s.thruMask
  | .scopeD _ f s => Nat.lor (Nat.shiftLeft 2 f) s.thruMask
  | .withLock _ _ s => s.thruMask
  | .scopeL _ _ _ s => s.thruMask
  | .withElem _ _ _ s => s.thruMask
  | .callcE _ _ _ _ s => s.thruMask
  | .block s => s.thruMask
  | .give _ _ _ s => s.thruMask
  | .loop s => s.thruMask
  | .takeB _ _ _ s => Nat.lor 1 s.thruMask
  | .edit b _ _ => match b with
    | true => 1
    | false => 0
  | .skip | .assign _ _ | .push _ _ | .free _ | .panic | .insert _ _ _ | .exit _ => 0

theorem testBit_two_shift (f i : Nat) : (Nat.shiftLeft 2 f).testBit i = decide (i = f + 1) := by
  show (2 <<< f).testBit i = _
  have : 2 <<< f = 2 ^ (f + 1) := by rw [Nat.shiftLeft_eq, Nat.pow_succ, Nat.mul_comm]
  rw [this, Nat.testBit_two_pow]
  exact decide_eq_decide.mpr eq_comm

theorem one_testBit : ∀ i, Nat.testBit 1 i = decide (i = 0)
  | 0 => rfl
  | i + 1 => by rw [Nat.testBit_succ]; simp

/-- Bit `i` of a body's mask, said of the body. -/
def thruBit (s : Stmt) : Nat → Bool
  | 0 => s.hasThru
  | g + 1 => decide (g ∈ s.calls)

theorem _root_.A2.Stmt.thruMask_bit (s : Stmt) : ∀ i, s.thruMask.testBit i = thruBit s i := by
  have two : ∀ (a b : Stmt) (i : Nat), (∀ i, a.thruMask.testBit i = thruBit a i) → (∀ i, b.thruMask.testBit i = thruBit b i) →
      (Nat.lor a.thruMask b.thruMask).testBit i = (thruBit a i || thruBit b i) := fun a b i ha hb => by
    show (a.thruMask ||| b.thruMask).testBit i = _
    rw [Nat.testBit_or, ha, hb]
  have call : ∀ (f : Nat) (a : Stmt) (i : Nat), (∀ i, a.thruMask.testBit i = thruBit a i) →
      (Nat.lor (Nat.shiftLeft 2 f) a.thruMask).testBit i = (decide (i = f + 1) || thruBit a i) := fun f a i ha => by
    show (Nat.shiftLeft 2 f ||| a.thruMask).testBit i = _
    rw [Nat.testBit_or, ha, testBit_two_shift]
  induction s with
  | seq a b ha hb => intro i; rw [Stmt.thruMask, two a b i ha hb]; cases i <;> simp [thruBit, Stmt.hasThru, Stmt.calls]
  | ite _ a b ha hb => intro i; rw [Stmt.thruMask, two a b i ha hb]; cases i <;> simp [thruBit, Stmt.hasThru, Stmt.calls]
  | letcall _ f _ a ha => intro i; rw [Stmt.thruMask, call f a i ha]; cases i <;> simp [thruBit, Stmt.hasThru, Stmt.calls]
  | letrec _ f a ha => intro i; rw [Stmt.thruMask, call f a i ha]; cases i <;> simp [thruBit, Stmt.hasThru, Stmt.calls]
  | callc _ _ _ f _ a ha => intro i; rw [Stmt.thruMask, call f a i ha]; cases i <;> simp [thruBit, Stmt.hasThru, Stmt.calls]
  | letd _ f _ a ha => intro i; rw [Stmt.thruMask, call f a i ha]; cases i <;> simp [thruBit, Stmt.hasThru, Stmt.calls]
  | scopeD _ f a ha => intro i; rw [Stmt.thruMask, call f a i ha]; cases i <;> simp [thruBit, Stmt.hasThru, Stmt.calls]
  | takeB _ _ _ a ha =>
    intro i
    show (1 ||| a.thruMask).testBit i = _
    rw [Nat.testBit_or, ha, one_testBit]
    cases i with
    | zero => rfl
    | succ g => rw [decide_eq_false (Nat.succ_ne_zero g), Bool.false_or]; rfl
  | edit b _ _ => intro i; cases b <;> cases i <;> simp [thruBit, Stmt.thruMask, Stmt.hasThru, Stmt.calls, one_testBit]
  | _ => first
    | (rename_i ha; intro i; exact (ha i).trans (by cases i <;> rfl))
    | (intro i; cases i <;> simp [thruBit, Stmt.thruMask, Stmt.hasThru, Stmt.calls])

/-- `Stmt.thruMask` on the recursor itself, which the kernel steps through
    without the tables that structural recursion compiles to (as
    `CtxT.get`, `C/Dedup.lean`). -/
noncomputable def thruMaskR (s : Stmt) : Nat :=
  let call := fun (f ih : Nat) => Nat.lor (Nat.shiftLeft 2 f) ih
  Stmt.rec (motive := fun _ => Nat)
    (skip := 0)
    (seq := fun _ _ x y => Nat.lor x y)
    (letv := fun _ _ _ x => x)
    (letcall := fun _ f _ _ x => call f x)
    (assign := fun _ _ => 0)
    (ite := fun _ _ _ x y => Nat.lor x y)
    («while» := fun _ _ x => x)
    (push := fun _ _ => 0)
    (free := fun _ => 0)
    (scope := fun _ _ x => x)
    (rbind := fun _ _ x => x)
    (frozen := fun _ _ _ x => x)
    (panic := 0)
    (letrec := fun _ f _ x => call f x)
    (catchR := fun _ _ _ x => x)
    (unpair := fun _ _ _ _ x => x)
    (callc := fun _ _ _ f _ _ x => call f x)
    (letd := fun _ f _ _ x => call f x)
    (scopeD := fun _ f _ x => call f x)
    (edit := fun b _ _ => Bool.rec (motive := fun _ => Nat) 0 1 b)
    (withLock := fun _ _ _ x => x)
    (scopeL := fun _ _ _ _ x => x)
    (insert := fun _ _ _ => 0)
    (withElem := fun _ _ _ _ x => x)
    (callcE := fun _ _ _ _ _ x => x)
    (block := fun _ x => x)
    (exit := fun _ => 0)
    (loop := fun _ x => x)
    (takeB := fun _ _ _ _ x => Nat.lor 1 x)
    (give := fun _ _ _ _ x => x) s

@[csimp] theorem thruMaskR_eq : thruMaskR = Stmt.thruMask := by
  funext s
  induction s with
  | seq _ _ ha hb => exact (congrArg (Nat.lor · _) ha).trans (congrArg (Nat.lor _) hb)
  | ite _ _ _ ha hb => exact (congrArg (Nat.lor · _) ha).trans (congrArg (Nat.lor _) hb)
  | letcall _ f _ _ h => exact congrArg (Nat.lor (Nat.shiftLeft 2 f)) h
  | letrec _ f _ h => exact congrArg (Nat.lor (Nat.shiftLeft 2 f)) h
  | callc _ _ _ f _ _ h => exact congrArg (Nat.lor (Nat.shiftLeft 2 f)) h
  | letd _ f _ _ h => exact congrArg (Nat.lor (Nat.shiftLeft 2 f)) h
  | scopeD _ f _ h => exact congrArg (Nat.lor (Nat.shiftLeft 2 f)) h
  | takeB _ _ _ _ h => exact congrArg (Nat.lor 1) h
  | edit b _ _ => cases b <;> rfl
  | _ => first | rfl | (rename_i h; exact h)

/-- Does `fn` change elements through a borrow, or call a function of the
    set `S` (`bitB`)? -/
def thruIn (S : Nat) (fn : Fn) : Bool := !Nat.beq (Nat.land (thruMaskR fn.body) (Nat.lor (Nat.shiftLeft S 1) 1)) 0

theorem thruIn_eq (S : Nat) (fn : Fn) : thruIn S fn = (fn.body.hasThru || fn.body.calls.any (bitB S)) := by
  have key : thruIn S fn = true ↔ ∃ i, fn.body.thruMask.testBit i = true ∧ ((S <<< 1) ||| 1).testBit i = true := by
    unfold thruIn
    rw [thruMaskR_eq, Bool.not_eq_true', ← Bool.not_eq_true, Nat.beq_eq]
    show ¬ (fn.body.thruMask &&& ((S <<< 1) ||| 1)) = 0 ↔ _
    constructor
    · intro h
      obtain ⟨i, hi⟩ := Nat.exists_testBit_of_ne_zero h
      rw [Nat.testBit_and, Bool.and_eq_true] at hi
      exact ⟨i, hi⟩
    · rintro ⟨i, h1, h2⟩ h0
      have := Nat.testBit_and fn.body.thruMask ((S <<< 1) ||| 1) i
      rw [h0, h1, h2, Nat.zero_testBit] at this; cases this
  rw [Bool.eq_iff_iff, key, Bool.or_eq_true, List.any_eq_true]
  constructor
  · rintro ⟨i, h1, h2⟩
    rw [Stmt.thruMask_bit] at h1
    cases i with
    | zero => exact Or.inl h1
    | succ g =>
      refine Or.inr ⟨g, of_decide_eq_true h1, ?_⟩
      rw [bitB_eq]
      simpa [Nat.testBit_or, Nat.testBit_shiftLeft, one_testBit] using h2
  · rintro (h | ⟨g, hg, hS⟩)
    · exact ⟨0, by rw [Stmt.thruMask_bit]; exact h, by simp⟩
    · refine ⟨g + 1, by rw [Stmt.thruMask_bit]; exact decide_eq_true hg, ?_⟩
      rw [bitB_eq] at hS
      simpa [Nat.testBit_or, Nat.testBit_shiftLeft, one_testBit] using hS

/-- One round of the through-changing set: `S` and every function of `fns`
    (the program's from index `f` on) that is `thruIn` what the round has
    found so far. A function mostly calls functions before it, so that one
    round finds nearly all; a chain of calls to functions after it takes a
    round a call. -/
def thruStep : List Fn → Nat → Nat → Nat
  | [], _, S => S
  | fn :: fns, f, S => match bitB S f || !thruIn S fn with
    | true => thruStep fns (f + 1) S
    | false => thruStep fns (f + 1) (bitSet S f)

/-- The through-changing set, grown round by round from nothing until a
    round adds nothing (at most one round per function). A search of every
    call chain (`n` calls deep from each function) was exponential in the
    depth. -/
def thruIter (P : Prog) : Nat → Nat → Nat
  | 0, S => S
  | n + 1, S => let S' := thruStep P 0 S; match Nat.beq S' S with
    | true => S
    | false => thruIter P n S'

/-- The functions that change elements through a borrow, directly or through
    a call, as a set (`bitB`). -/
def thruSet (P : Prog) : Nat := thruIter P P.length 0

theorem thruStep_sound {P : Prog} : ∀ {fns : List Fn} {f S : Nat},
    (∀ i fn, fns[i]? = some fn → P[f + i]? = some fn) → (∀ g, bitB S g = true → ThruFn P g) →
    ∀ g, bitB (thruStep fns f S) g = true → ThruFn P g
  | [], _, _, _, hS => hS
  | fn :: fns, f, S, hP, hS => by
    have hP' : ∀ i fn', fns[i]? = some fn' → P[f + 1 + i]? = some fn' := fun i fn' h => by
      have := hP (i + 1) fn' (by simpa using h)
      rwa [← Nat.add_assoc, Nat.add_right_comm] at this
    simp only [thruStep]
    split
    · exact thruStep_sound hP' hS
    · rename_i hc
      refine thruStep_sound hP' fun g hg => ?_
      rw [bitB_set, Bool.or_eq_true, decide_eq_true_eq] at hg
      rcases hg with hg | rfl
      · exact hS g hg
      · simp only [thruIn_eq, Bool.or_eq_false_iff, Bool.not_eq_false', Bool.or_eq_true, List.any_eq_true] at hc
        rcases hc.2 with h | ⟨g', hg', hgS⟩
        · exact .here (hP 0 fn rfl) h
        · exact .call (hP 0 fn rfl) hg' (hS g' hgS)

theorem thruIter_sound {P : Prog} : ∀ {n S : Nat}, (∀ g, bitB S g = true → ThruFn P g) →
    ∀ f, bitB (thruIter P n S) f = true → ThruFn P f
  | 0, _, hS => hS
  | n + 1, S, hS => by
    simp only [thruIter]
    split
    · exact hS
    · exact thruIter_sound (thruStep_sound (fun i fn h => by simpa using h) hS)

/-- `ThruFn P f`, found: `f` is in the through-changing set. -/
theorem thruSet_sound {P : Prog} {f : Nat} (h : bitB (thruSet P) f = true) : ThruFn P f :=
  thruIter_sound (fun g h => by rw [bitB_zero] at h; cases h) f h

/-- `S` misses no function: one of `fns` (from index `f` on) that is
    `thruIn S` is in it. -/
def thruClosedB (S : Nat) : List Fn → Nat → Bool
  | [], _ => true
  | fn :: fns, f => (bitB S f || !thruIn S fn) && thruClosedB S fns (f + 1)

theorem thruClosedB_at {S : Nat} : ∀ {fns : List Fn} {f i : Nat} {fn : Fn}, thruClosedB S fns f = true →
    fns[i]? = some fn → thruIn S fn = true → bitB S (f + i) = true
  | [], _, _, _, _, h, _ => by simp at h
  | fn0 :: fns, f, 0, fn, hc, h, ht => by
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h
    subst h
    simp only [thruClosedB, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true'] at hc
    rcases hc.1 with h | h
    · exact h
    · rw [ht] at h; cases h
  | fn0 :: fns, f, i + 1, fn, hc, h, ht => by
    simp only [thruClosedB, Bool.and_eq_true] at hc
    have := thruClosedB_at hc.2 (by simpa using h) ht
    rwa [Nat.add_assoc, Nat.add_comm 1 i] at this

/-- Such a set holds every function that changes elements through a borrow,
    directly or through a call. -/
theorem thruClosedB_sound {P : Prog} {S : Nat} (hc : thruClosedB S P 0 = true) :
    ∀ {f : Nat}, ThruFn P f → bitB S f = true := by
  intro f ht
  induction ht with
  | here hP hb =>
    have := thruClosedB_at hc hP (by rw [thruIn_eq, hb]; rfl)
    rwa [Nat.zero_add] at this
  | call hP hg _ ih =>
    have := thruClosedB_at hc hP (by
      rw [thruIn_eq, Bool.or_eq_true]; exact Or.inr (List.any_eq_true.mpr ⟨_, hg, ih⟩))
    rwa [Nat.zero_add] at this

/-- `¬ ThruFn P σ`, decided: no function is one, or `σ` is outside the
    through-changing set and that set misses none (checked, so that this need
    not be proved of how it is grown). -/
def noThruB (P : Prog) (σ : Nat) : Bool :=
  thruNoneB P || (!bitB (thruSet P) σ && thruClosedB (thruSet P) P 0)

theorem noThruB_sound {P : Prog} {σ : Nat} (h : noThruB P σ = true) : ¬ ThruFn P σ := by
  simp only [noThruB, Bool.or_eq_true, Bool.and_eq_true, Bool.not_eq_true'] at h
  rcases h with h | ⟨h, hc⟩
  · exact ThruFn.none h
  · exact fun ht => by rw [thruClosedB_sound hc ht] at h; cases h

/-- `ThruFn P f → t.holdsView = false`, decided: `t` holds no views, or `f`
    is in the closed thru-free set. -/
def thruViewB (P : Prog) (f : Nat) (t : Ty) : Bool := !t.holdsView || noThruB P f

theorem thruViewB_sound {P : Prog} {f : Nat} {t : Ty} (h : thruViewB P f t = true) :
    ThruFn P f → t.holdsView = false := by
  intro ht
  simp only [thruViewB, Bool.or_eq_true, Bool.not_eq_true'] at h
  rcases h with h | h
  · exact h
  · exact absurd ht (noThruB_sound h)

/-- `DtorOK`, decided: the destructor's signature, and `ThruFn`'s premise
    (`thruViewB`: the payload holds no views, or `f` is thru-free). -/
def dtorOKB (P : Prog) (f : Nat) (ty : Ty) : Bool :=
  match fnOf P f with
  | some fn => decide (fn.params = [(.inp, ty)]) && decide (fn.resTy = .int) && !fn.resOwn &&
      decide (fn.lends = []) && decide (fn.rholds = []) && decide (fn.outHolds = []) && thruViewB P f ty &&
      decide (fn.thruOn = [])
  | none => false

theorem dtorOKB_sound {P : Prog} {f : Nat} {ty : Ty} (h : dtorOKB P f ty = true) : DtorOK P f ty := by
  unfold dtorOKB at h
  rw [fnOf_eq] at h
  revert h
  cases hf : P[f]? with
  | none => intro h; cases h
  | some fn =>
    intro h
    simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at h
    obtain ⟨⟨⟨⟨⟨⟨⟨hp, hr⟩, ho⟩, hl⟩, hh⟩, hoh⟩, hv⟩, hton⟩ := h
    exact ⟨fn, hf, hp, hr, ho, hl, hh, hoh, thruViewB_sound hv, hton⟩

/-- A nest of `Vec`s around `f`'s destructor type: its depth and struct. -/
def nestDtor (f : Nat) : Ty → Option (Nat × Ty)
  | .dtor g t => if g = f then some (0, t) else none
  | .vec u => (nestDtor f u).map fun p => (p.1 + 1, p.2)
  | _ => none

theorem nestDtor_sound {f : Nat} {u : Ty} : ∀ {n : Nat} {t : Ty}, nestDtor f u = some (n, t) →
    u = Ty.nest n (.dtor f t) := by
  induction u with
  | dtor g t' _ =>
    intro n t h
    simp only [nestDtor] at h
    split at h
    · rename_i hg; simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h; subst hg; rfl
    · cases h
  | vec u ih =>
    intro n t h
    simp only [nestDtor, Option.map_eq_some_iff] at h
    obtain ⟨⟨m, t'⟩, hm, he⟩ := h
    simp only [Prod.mk.injEq] at he; obtain ⟨rfl, rfl⟩ := he
    rw [ih hm]; rfl
  | _ => intro n t h; simp [nestDtor] at h

/-- `letd`'s types, for a value that is the struct itself or of a
    destructor type over it (its struct `t`, the binding's type `.dtor f t`;
    a destructor type other than `f`'s is `LetdFn`'s to allow, `letdFnB`),
    or a `Vec` nest of `f`'s destructor values (bound at its own type). -/
def letdTys (f : Nat) : Ty → Option (Ty × Ty)
  | .dtor _ t => some (t, .dtor f t)
  | .vec u => match nestDtor f u with
    | some (_, t) => some (t, .vec u)
    | none => none
  | a => some (a, .dtor f a)

theorem letdTys_sound {f : Nat} {a t τ : Ty} (h : letdTys f a = some (t, τ)) : LetdTy f t a τ := by
  cases a with
  | dtor g u =>
    simp only [letdTys, Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
    exact Or.inl ⟨rfl, Or.inr ⟨g, rfl⟩⟩
  | vec u =>
    simp only [letdTys] at h
    split at h
    · rename_i n t' hn
      simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
      exact Or.inr ⟨n, by rw [nestDtor_sound hn], rfl⟩
    · cases h
  | _ =>
    simp only [letdTys, Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
    exact Or.inl ⟨rfl, Or.inl rfl⟩

/-- `DSelf`, decided on `x`'s entry `E`: a destructor binding with its own
    slot depends on itself by no view. -/
def dSelfB (E : Entry) (x : Var) : Bool :=
  !(E.dbind && E.mode.ownSlot && (decide (E.ty ≠ .int) || decide (E.mode = .rootb))) ||
    E.vdeps.all fun d => d.kind.isName || decide (d.root ≠ x)

theorem dSelfB_sound {Γ : Ctx} {x : Var} {E : Entry} (hE : Γ x = some E) (h : dSelfB E x = true) :
    DSelf Γ x := by
  intro E' hE' hdb hos hty d hd hn
  rw [hE] at hE'; cases hE'
  simp only [dSelfB, hdb, hos, Bool.true_and, Bool.or_eq_true, Bool.not_eq_true', List.all_eq_true,
    decide_eq_true_eq] at h
  rcases h with h | h
  · rcases hty with hty | hty
    · simp [hty] at h
    · simp [hty] at h
  · have := h d hd
    simp only [hn] at this
    exact this.resolve_left (by simp)

/-- At the end, `x`, if it holds views, is still a destructor binding. -/
def viewDbindB (Δ : Ctx) (x : Var) : Bool :=
  match Δ x with | some E => !E.ty.holdsView || E.dbind | none => true

theorem viewDbindB_sound {Δ : Ctx} {x : Var} (h : viewDbindB Δ x = true) :
    ∀ E, Δ x = some E → E.ty.holdsView = true → E.dbind = true := by
  intro E hE hv
  simp only [viewDbindB, hE, hv, Bool.not_true, Bool.false_or] at h
  exact h

/-- `scopeD`'s struct, for a binding of `f`'s destructor type or a `Vec`
    nest of its values. -/
def scopeDTy (f : Nat) : Ty → Option Ty
  | .dtor g t => if g = f then some t else none
  | .vec u => (nestDtor f u).map (·.2)
  | _ => none

theorem scopeDTy_sound {f : Nat} {a t : Ty} (h : scopeDTy f a = some t) : ScopeDTy f t a := by
  cases a with
  | dtor g u =>
    simp only [scopeDTy] at h
    split at h
    · rename_i hg; simp only [Option.some.injEq] at h; subst hg; subst h; exact Or.inl rfl
    · cases h
  | vec u =>
    simp only [scopeDTy, Option.map_eq_some_iff] at h
    obtain ⟨⟨n, t'⟩, hn, he⟩ := h
    simp only at he; subst he
    exact Or.inr ⟨n, by rw [nestDtor_sound hn]⟩
  | _ => simp [scopeDTy] at h

theorem supported2_killNames {Γ : Ctx} {D : List Var} (h : Supported2 Γ D) (ds : List Dep) :
    Supported2 (killNames ds Γ) D := by
  unfold killNames
  induction ds with
  | nil => exact h
  | cons d ds ih => exact supported2_kill ih _ false _

theorem supported2_killThru {Γ : Ctx} {D : List Var} (h : Supported2 Γ D) (op : Edit) (tx : Ty)
    (P : List Dep) : Supported2 (killThru op tx P Γ) D :=
  supported2_killNames h _

/-- `HeldOK`, decided by a walk of the context's tree: no borrowed root
    holds a view or a handle of `r` that the effect `e` ends. -/
def heldOKB (T : CtxT Entry) (e : Eff) (r : Var) : Bool :=
  allNaming r (fun E => !(decide (E.mode = .rootb)) || E.held.all fun d =>
    !(decide (d.root = r) && (decide (d.kind = .view) || decide (d.kind = .self))) || !(e.kills false d.kind)) T

theorem heldOKB_sound {T : CtxT Entry} {e : Eff} {r : Var}
    (h : heldOKB T e r = true) : HeldOK T.get e r := by
  intro p E hE hm d hd hr hk
  have := allNaming_sound (fun E hri => by
    simp only [Bool.or_eq_true, Bool.not_eq_true', List.all_eq_true, Bool.and_eq_false_iff]
    exact Or.inr fun d hd => Or.inl (Or.inl (by
      have := rootIn_false hri d (by simp [Entry.vdeps, hd])
      simpa using this))) h p E hE
  simp only [hm, decide_true, Bool.not_true, Bool.false_or, List.all_eq_true] at this
  have := this d hd
  simp only [hr, decide_true, Bool.true_and, Bool.or_eq_true, Bool.not_eq_true'] at this
  rcases hk with hk | hk <;> simp [hk] at this ⊢ <;> exact this

/-- `ThruOKR`, decided: every root the path reaches in memory is not
    frozen, not what is stored, bound, live or a region, allows the change's
    effect there, is viewed by no destructor it ends, is no share, and is
    held by no borrowed root it ends. -/
def thruOKRB (T1 : CtxT Entry) (F : List Var) (op : Edit) (tx : Ty) (Ps : List Dep) : Bool :=
  (memDeps Ps).all fun d => decide (d.root ∉ F) &&
    (match op.stored with | some y => decide (d.root ≠ y) | none => true) &&
    match T1.get d.root with
    | some Er =>
      (Er.live || decide (Er.mode = .region)) &&
      (canDoB2 Er.mode (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) ||
        (decide (Er.mode = .region) && decide (Er.ty = .int) &&
          decide (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec = .dropIn)) ||
        -- (AGORA-1316 stage 5: a `thru` parameter's region, of its owning type)
        (decide (Er.mode = .region) && Er.ty.owning &&
          decide ((op.effAt d.kind (decide (Er.ty = tx)) Er.rvec).le .drop) &&
          (match op.effAt d.kind (decide (Er.ty = tx)) Er.rvec with | .dropInAt _ => false | .dropFld _ => false | _ => true))) &&
      dtorSafeT T1 (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) false d.root &&
      decide (d.kind.viaPay ≠ true) &&
      heldOKB T1 (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) d.root &&
      ownFreeB d.root Er &&
      -- (... through which a change ends every dependency on it: none is a
      -- borrowed parameter's, none a destructor's view, `ThruFree`)
      (!(decide (Er.mode = .region) && decide (Er.ty ≠ .int)) ||
        (allNaming d.root (fun E => !rootIn d.root E || !decide (E.mode = .rootb)) T1 &&
          dtorSafeT T1 .replace false d.root))
    | none => false

theorem thruOKRB_sound {T1 : CtxT Entry} {F : List Var} {op : Edit} {tx : Ty} {Ps : List Dep}
    (h : thruOKRB T1 F op tx Ps = true) : ThruOKR T1.get F op tx Ps := by
  intro d hd
  simp only [thruOKRB, List.all_eq_true] at h
  have h := h d hd
  simp only [Bool.and_eq_true, decide_eq_true_eq] at h
  obtain ⟨⟨hF, hst⟩, hr⟩ := h
  refine ⟨hF, fun y hy => by rw [hy] at hst; simpa using hst, ?_⟩
  revert hr
  cases hE : T1.get d.root with
  | none => intro hr; cases hr
  | some Er =>
    intro hr
    simp only [Bool.and_eq_true, Bool.or_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at hr
    obtain ⟨⟨⟨⟨⟨⟨hl, hc⟩, hds⟩, hsh⟩, hho⟩, hof⟩, hfree⟩ := hr
    refine ⟨Er, rfl, hl, ?_, dtorSafeT_sound hds, hsh, heldOKB_sound hho, ownFreeB_sound hof,
      fun hm ht => ?_⟩
    · rcases hc with (hc | hc) | hc
      · exact Or.inl (canDoB2_sound hc)
      · exact Or.inr (Or.inl ⟨hc.1.1, hc.1.2, hc.2⟩)
      · refine Or.inr (Or.inr ⟨hc.1.1.1, hc.1.1.2, hc.1.2, ?_⟩)
        have := hc.2; revert this; cases op.effAt d.kind (decide (Er.ty = tx)) Er.rvec <;> simp [Eff.isAt]
    · rcases hfree with hf | ⟨hnr, hdr⟩
      · simp only [decide_eq_false_iff_not, Bool.and_eq_false_iff] at hf
        rcases hf with hf | hf
        · exact absurd hm (by simpa using hf)
        · exact absurd ht (by simpa using hf)
      · refine ⟨fun q E hq hrb d' hd' hdr => ?_, dtorSafeT_sound hdr⟩
        have hp := allNaming_sound (fun E hr => by simp [hr]) hnr q E hq
        have hri : rootIn d.root E = true := List.any_eq_true.mpr ⟨d', hd', by simp [hdr]⟩
        simp [hrb, hri] at hp

/-- `EditArg`, decided: a push or an element set stores a live `y` of the
    element type, taken as `PushArg` takes it; a truncation takes an
    expression. -/
def editArgB (T : CtxT Entry) (F : List Var) (t : Ty) : Edit → Option (List Dep × CtxT Entry)
  | .push y =>
    match liveE2 T.get y with
    | some Ey => if Ey.ty = t then pushArgT T F y Ey t else none
    | none => none
  | .trunc i => if checkExpr2 T.get i then some ([], T) else none
  | .set i y =>
    if checkExpr2 T.get i then
      match liveE2 T.get y with
      | some Ey => if Ey.ty = t then pushArgT T F y Ey t else none
      | none => none
    else none

theorem editArgB_sound {D : List Var} {T : CtxT Entry} {F : List Var} {t : Ty} {op : Edit} {Ds : List Dep}
    {T1 : CtxT Entry} (hs : Supported2 T.get D) (hD : ∀ v ∈ op.vars, v ∈ D)
    (h : editArgB T F t op = some (Ds, T1)) :
    EditArg T.get F op t Ds T1.get ∧ Supported2 T1.get D := by
  cases op with
  | push y =>
    simp only [editArgB] at h
    split at h
    · rename_i Ey hEy
      split at h
      · rename_i hty
        obtain ⟨hy, hyl⟩ := liveE2_some hEy
        obtain ⟨hpa, hsp⟩ := pushArgT_sound hs h
        exact ⟨.push hy hyl hty hpa, hsp (hD y (by simp [Edit.vars]))⟩
      · cases h
    · cases h
  | trunc i =>
    simp only [editArgB] at h
    split at h
    · rename_i hi
      simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
      exact ⟨.trunc (checkExpr2_sound hi), hs⟩
    · cases h
  | set i y =>
    simp only [editArgB] at h
    split at h
    · rename_i hi
      split at h
      · rename_i Ey hEy
        split at h
        · rename_i hty
          obtain ⟨hy, hyl⟩ := liveE2_some hEy
          obtain ⟨hpa, hsp⟩ := pushArgT_sound hs h
          exact ⟨.set (checkExpr2_sound hi) hy hyl hty hpa, hsp (hD y (by simp [Edit.vars]))⟩
        · cases h
      · cases h
    · cases h

/-- What the edit stores is not `x`. -/
def storedNeB (op : Edit) (x : Var) : Bool :=
  match op.stored with | some y => decide (y ≠ x) | none => true

theorem storedNeB_sound {op : Edit} {x : Var} (h : storedNeB op x = true) :
    ∀ y, op.stored = some y → y ≠ x := by
  intro y hy; simp only [storedNeB, hy, decide_eq_true_eq] at h; exact h

/-- `killNames` on the tree: one kill of it (`killT`) for each name. -/
def killNamesT (ds : List Dep) (T : CtxT Entry) : CtxT Entry :=
  ds.foldr (fun d T => killT d.kind.bound false d.root T) T

theorem killNamesT_get (ds : List Dep) (T : CtxT Entry) :
    (killNamesT ds T).get = killNames ds T.get := by
  induction ds with
  | nil => rfl
  | cons d ds ih =>
    simp only [killNamesT, killNames, List.foldr_cons]
    rw [killT_get]
    exact congrArg _ ih

/-- `killHv` on the tree: one kill of it (`killT`) for each root's effect. -/
def killHvT : List (Eff × Bool × Var) → CtxT Entry → CtxT Entry
  | [], T => T
  | (e, hv, r) :: ks, T => killT e hv r (killHvT ks T)

theorem killHvT_get : ∀ (ks : List (Eff × Bool × Var)) (T : CtxT Entry),
    (killHvT ks T).get = killHv ks T.get
  | [], _ => rfl
  | (e, hv, r) :: ks, T => by
    simp only [killHvT, killHv]
    rw [killT_get, killHvT_get ks T]

/-- `holdOn` on the tree: each root's entry, read off the tree it began
    with, set once (a root named twice holds `D` once, as `holdOn`'s does). -/
def holdOnT (rs : List Var) (D : List Dep) (T : CtxT Entry) : CtxT Entry :=
  rs.foldr (fun r A => match T.get r with
    | some E => A.set r (some (E.hold D))
    | none => A) T

theorem holdOnT_get (rs : List Var) (D : List Dep) (T : CtxT Entry) :
    (holdOnT rs D T).get = holdOn rs D T.get := by
  funext v
  have key : ∀ rs : List Var, (holdOnT rs D T).get v =
      if v ∈ rs then (T.get v).map (fun E => E.hold D) else T.get v := by
    intro rs
    induction rs with
    | nil => simp [holdOnT]
    | cons r rs ih =>
      have hstep : holdOnT (r :: rs) D T = (match T.get r with
          | some E => (holdOnT rs D T).set r (some (E.hold D))
          | none => holdOnT rs D T) := rfl
      rw [hstep]
      cases hr : T.get r with
      | none =>
        show (holdOnT rs D T).get v = _
        rw [ih]
        by_cases hv : v = r
        · subst hv; simp [hr]
        · simp [hv]
      | some E =>
        show ((holdOnT rs D T).set r (some (E.hold D))).get v = _
        rw [CtxT.get_set]
        by_cases hv : v = r
        · subst hv; simp [hr]
        · simp only [hv, ↓reduceIte, List.mem_cons, false_or]; exact ih
  rw [key rs]
  unfold holdOn
  cases T.get v with
  | none => simp
  | some E => by_cases hv : v ∈ rs <;> simp [hv]

/-- A change through a borrow, decided on the context's tree (AGORA-1078):
    the verdict is read off the tree's entries, and the context after is
    built on the tree (`editArgB`, the kills as maps, the borrow's entry a
    set). -/
def editBB (T : CtxT Entry) (F : List Var) (b : Bool) (x : Var) (op : Edit) :
    Option (CtxT Entry) :=
  match T.get x with
  | some Ex =>
    match vecElem2 Ex.ty with
    | some t =>
      if decide (Ex.mode = .bor) && Ex.live && !t.holdsView && decide (x ∉ F) && storedNeB op x &&
          (!op.drops || t.dtorFree) && (b || Ex.fresh) then
        match editArgB T F t op with
        | some (_, T1) =>
          match liveE2 T1.get x with
          | some Ex1 =>
            if thruOKRB T1 F op Ex.ty Ex1.path then
              some ((killNamesT (thruDeps op T1.get Ex.ty Ex1.path) T1).set x (some Ex1))
            else none
          | none => none
        | none => none
      else none
    | none => none
  | none => none

theorem editBB_sound {P : Prog} {D : List Var} {ξ : Exits} {T : CtxT Entry} {F : List Var} {b : Bool}
    {x : Var} {op : Edit} {TΔ : CtxT Entry} (hs : Supported2 T.get D)
    (hD : ∀ v ∈ (Stmt.edit b x op).vars, v ∈ D)
    (h : editBB T F b x op = some TΔ) : StmtT P ξ T.get F (.edit b x op) TΔ.get ∧ Supported2 TΔ.get D := by
  simp only [editBB] at h
  split at h
  · rename_i Ex hEx
    split at h
    · rename_i t ht
      split at h
      · rename_i hc
        simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true', Bool.or_eq_true] at hc
        obtain ⟨⟨⟨⟨⟨⟨hm, hl⟩, hv⟩, hxF⟩, hst⟩, hdr⟩, hbf⟩ := hc
        split at h
        · rename_i Ds T1 hea
          split at h
          · rename_i Ex1 hEx1
            split at h
            · rename_i hto
              simp only [Option.some.injEq] at h; subst h
              have hget : ((killNamesT (thruDeps op T1.get Ex.ty Ex1.path) T1).set x (some Ex1)).get =
                  setE (killThru op Ex.ty Ex1.path T1.get) x Ex1 := by
                rw [set_get_eq_upd, killNamesT_get]; rfl
              rw [hget]
              obtain ⟨hargs, hs1⟩ := editArgB_sound hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hea
              obtain ⟨hx1, hx1l⟩ := liveE2_some hEx1
              refine ⟨.editB hEx hm hl (vecElem2_some ht) hv hxF hargs (storedNeB_sound hst) hx1 hx1l
                (thruOKRB_sound hto) (fun hd => ?_) (fun hb => ?_),
                supported2_setE (supported2_killThru hs1 _ _ _) (hD x (by simp [Stmt.vars])) _⟩
              · rcases hdr with h0 | h0
                · rw [hd] at h0; cases h0
                · exact h0
              · rcases hbf with h0 | h0
                · rw [hb] at h0; cases h0
                · exact h0
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  · cases h

theorem supported2_killHv {Γ : Ctx} {D : List Var} (h : Supported2 Γ D) :
    ∀ ks : List (Eff × Bool × Var), Supported2 (killHv ks Γ) D
  | [] => h
  | (_, _, _) :: ks => supported2_kill (supported2_killHv h ks) _ _ _

theorem supported2_holdOn {Γ : Ctx} {D : List Var} (h : Supported2 Γ D) (rs : List Var) (Ds : List Dep) :
    Supported2 (holdOn rs Ds Γ) D := fun v hv => by simp [holdOn, h v hv]

/-- `ThruOK`, decided: `ThruOKR` with every root live and an owner that
    allows the effect. -/
def thruOKB (T1 : CtxT Entry) (F : List Var) (op : Edit) (tx : Ty) (Ps : List Dep) : Bool :=
  (memDeps Ps).all fun d => decide (d.root ∉ F) &&
    (match op.stored with | some y => decide (d.root ≠ y) | none => true) &&
    match T1.get d.root with
    | some Er =>
      Er.live && canDoB2 Er.mode (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) &&
      dtorSafeT T1 (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) false d.root &&
      decide (d.kind.viaPay ≠ true) &&
      heldOKB T1 (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) d.root &&
      ownFreeB d.root Er
    | none => false

theorem thruOKB_sound {T1 : CtxT Entry} {F : List Var} {op : Edit} {tx : Ty} {Ps : List Dep}
    (h : thruOKB T1 F op tx Ps = true) : ThruOK T1.get F op tx Ps := by
  intro d hd
  simp only [thruOKB, List.all_eq_true] at h
  have h := h d hd
  simp only [Bool.and_eq_true, decide_eq_true_eq] at h
  obtain ⟨⟨hF, hst⟩, hr⟩ := h
  refine ⟨hF, fun y hy => by rw [hy] at hst; simpa using hst, ?_⟩
  revert hr
  cases hE : T1.get d.root with
  | none => intro hr; cases hr
  | some Er =>
    intro hr
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hr
    obtain ⟨⟨⟨⟨⟨hl, hc⟩, hds⟩, hsh⟩, hho⟩, hof⟩ := hr
    exact ⟨Er, rfl, hl, canDoB2_sound hc, dtorSafeT_sound hds, hsh, heldOKB_sound hho, ownFreeB_sound hof⟩

/-- `ThruV`, decided: each memory root of the path is viewed by no
    destructor its effect ends, is no destructor binding, and is not a root
    of what is stored. -/
def thruVB (T1 : CtxT Entry) (op : Edit) (tx : Ty) (Ps Ds : List Dep) : Bool :=
  (memDeps Ps).all fun d =>
    dtorSafeT T1 (op.effAt d.kind (decide ((argE T1.get d.root).ty = tx)) (argE T1.get d.root).rvec)
      (argE T1.get d.root).ty.holdsView d.root &&
    !(argE T1.get d.root).dbind && decide (d.root ∉ roots Ds)

theorem thruVB_sound {T1 : CtxT Entry} {op : Edit} {tx : Ty} {Ps Ds : List Dep}
    (h : thruVB T1 op tx Ps Ds = true) : ThruV T1.get op tx Ps Ds := by
  intro d hd
  simp only [thruVB, List.all_eq_true] at h
  have h := h d hd
  simp only [Bool.and_eq_true, Bool.not_eq_true', decide_eq_true_eq] at h
  exact ⟨dtorSafeT_sound h.1.1, h.1.2, h.2⟩

/-- What a closure element stores by name is held by `x` and by every
    memory root of its path whose type holds views. -/
def closureHeldB (Γ1 : Ctx) (Ex1 : Entry) (Ds : List Dep) : Bool :=
  Ds.all fun d => !d.kind.isName || (decide (d ∈ Ex1.held) &&
    (roots (memDeps Ex1.path)).all fun r => !(argE Γ1 r).ty.holdsView || decide (d ∈ (argE Γ1 r).held))

theorem closureHeldB_sound {Γ1 : Ctx} {Ex1 : Entry} {Ds : List Dep} (h : closureHeldB Γ1 Ex1 Ds = true) :
    ∀ d ∈ Ds, d.kind.isName = true → d ∈ Ex1.held ∧ ∀ r ∈ roots (memDeps Ex1.path),
      (argE Γ1 r).ty.holdsView = true → d ∈ (argE Γ1 r).held := by
  intro d hd hn
  have := List.all_eq_true.mp h d hd
  simp only [hn, Bool.not_true, Bool.false_or, Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at this
  refine ⟨this.1, fun r hr hv => ?_⟩
  have := this.2 r hr
  simp only [hv, Bool.not_true, Bool.false_or, decide_eq_true_eq] at this
  exact this

/-- `editBV`, decided for an element type that holds views: an element
    with a closure stores only what `x` and its memory roots hold already
    (`closureHeldB`); an `edit false` goes through a fresh borrow that is
    not held-fresh. -/
def editBVB (T : CtxT Entry) (F : List Var) (b : Bool) (x : Var) (op : Edit) :
    Option (CtxT Entry) :=
  match T.get x with
  | some Ex =>
    match vecElem2 Ex.ty with
    | some t =>
      if decide (Ex.mode = .bor) && Ex.live && t.holdsView && decide (x ∉ F) && storedNeB op x &&
          (!op.drops || t.dtorFree) && (b || (Ex.fresh && !Ex.heldFresh)) then
        match editArgB T F t op with
        | some (Ds, T1) =>
          match liveE2 T1.get x with
          | some Ex1 =>
            if !(memDeps Ex1.path).isEmpty && thruOKB T1 F op Ex.ty Ex1.path &&
                thruVB T1 op Ex.ty Ex1.path (memDeps Ds ++ memDeps Ex1.held) &&
                (!t.hasFn || closureHeldB T1.get Ex1 Ds) then
              some ((holdOnT (roots (memDeps Ex1.path)) (memDeps Ds)
                  (killHvT (thruKills op T1.get Ex.ty Ex1.path) T1)).set x
                (some { Ex1 with held := Ex1.held ++ memDeps Ds }))
            else none
          | none => none
        | none => none
      else none
    | none => none
  | none => none

theorem editBVB_sound {P : Prog} {D : List Var} {ξ : Exits} {T : CtxT Entry} {F : List Var} {b : Bool}
    {x : Var} {op : Edit} {TΔ : CtxT Entry} (hs : Supported2 T.get D)
    (hD : ∀ v ∈ (Stmt.edit b x op).vars, v ∈ D)
    (h : editBVB T F b x op = some TΔ) : StmtT P ξ T.get F (.edit b x op) TΔ.get ∧ Supported2 TΔ.get D := by
  simp only [editBVB] at h
  split at h
  · rename_i Ex hEx
    split at h
    · rename_i t ht
      split at h
      · rename_i hc
        simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true', Bool.or_eq_true] at hc
        obtain ⟨⟨⟨⟨⟨⟨hm, hl⟩, hv⟩, hxF⟩, hst⟩, hdr⟩, hb⟩ := hc
        split at h
        · rename_i Ds T1 hea
          split at h
          · rename_i Ex1 hEx1
            split at h
            · rename_i hto
              simp only [Bool.and_eq_true, Bool.not_eq_true', List.isEmpty_eq_false_iff, Bool.or_eq_true] at hto
              obtain ⟨⟨⟨hne, hok⟩, hvv⟩, hcl⟩ := hto
              simp only [Option.some.injEq] at h; subst h
              have hget : ((holdOnT (roots (memDeps Ex1.path)) (memDeps Ds)
                    (killHvT (thruKills op T1.get Ex.ty Ex1.path) T1)).set x
                    (some { Ex1 with held := Ex1.held ++ memDeps Ds })).get =
                  setE (holdThru (memDeps Ds) Ex1.path (killThruV op Ex.ty Ex1.path T1.get)) x
                    { Ex1 with held := Ex1.held ++ memDeps Ds } := by
                rw [set_get_eq_upd, holdOnT_get, killHvT_get]; rfl
              rw [hget]
              obtain ⟨hargs, hs1⟩ := editArgB_sound hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hea
              obtain ⟨hx1, hx1l⟩ := liveE2_some hEx1
              have hfnc : t.hasFn = false ∨ ∀ d ∈ Ds, d.kind.isName = true →
                  d ∈ Ex1.held ∧ ∀ r ∈ roots (memDeps Ex1.path), (argE T1.get r).ty.holdsView = true →
                    d ∈ (argE T1.get r).held := by
                rcases hcl with h0 | h0
                · exact Or.inl h0
                · exact Or.inr (closureHeldB_sound h0)
              refine ⟨.editBV hEx hm hl (vecElem2_some ht) hv hfnc hxF hargs (storedNeB_sound hst) hx1 hx1l
                hne (thruOKB_sound hok) (thruVB_sound hvv) (fun hd => ?_) (fun hb' => ?_)
                (fun hb' => ?_),
                supported2_setE (supported2_holdOn (supported2_killHv hs1 _) _ _) (hD x (by simp [Stmt.vars])) _⟩
              · rcases hdr with h0 | h0
                · rw [hd] at h0; cases h0
                · exact h0
              · rcases hb with h0 | ⟨h0, _⟩
                · rw [hb'] at h0; cases h0
                · exact h0
              · rcases hb with h0 | ⟨_, h0⟩
                · rw [hb'] at h0; cases h0
                · exact Or.inl h0
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  · cases h

/-- A closure type's method table. -/
def fnTysOf : Ty → Option (List Nat × Cross)
  | .fn ms q => some (ms, q)
  | _ => none

theorem fnTysOf_some {ty : Ty} {ms : List Nat} {q : Cross} (h : fnTysOf ty = some (ms, q)) :
    ty = .fn ms q := by
  cases ty <;> simp [fnTysOf] at h; obtain ⟨rfl, rfl⟩ := h; rfl

/-- What the receiver may change by name is none of the other arguments. -/
def recvApartB (zs : List Var) (Ec : Entry) : Bool :=
  zs.all fun z => Ec.vdeps.all fun d => decide (d.kind.bound = .none) || decide (d.root ≠ z)

theorem recvApartB_sound {zs : List Var} {Ec : Entry} (h : recvApartB zs Ec = true) :
    ∀ z ∈ zs, ∀ d ∈ Ec.vdeps, d.kind.bound ≠ .none → d.root ≠ z := by
  intro z hz d hd hb
  simp only [recvApartB, List.all_eq_true] at h
  have := h z hz d hd
  simp only [Bool.or_eq_true, decide_eq_true_eq] at this
  exact this.resolve_left hb


/-! ### The glue destructors (`DropFnOK`), decided

Each glue is one fixed body shape over a fixed signature, so each is decided
by matching the function's body; the `ThruFn` premise by the thru-free set
where the value holds views (`noThruB`). -/


/-- The signature every glue has: one value of `Ty.dtor f t`, taken owned,
    and a plain integer result. -/
def glueSigB (P : Prog) (f : Nat) (t : Ty) (fn : Fn) : Bool :=
  decide (fn.params = [(.sink, .dtor f t)]) && decide (fn.resTy = .int) && !fn.resOwn &&
    decide (fn.lends = []) && decide (fn.rholds = []) && decide (fn.outHolds = []) && thruViewB P f t

theorem glueSigB_sound {P : Prog} {f : Nat} {t : Ty} {fn : Fn} (h : glueSigB P f t fn = true) :
    fn.params = [(.sink, .dtor f t)] ∧ fn.resTy = .int ∧ fn.resOwn = false ∧ fn.lends = [] ∧
      fn.rholds = [] ∧ fn.outHolds = [] ∧ (ThruFn P f → t.holdsView = false) := by
  simp only [glueSigB, Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at h
  obtain ⟨⟨⟨⟨⟨⟨hp, hr⟩, ho⟩, hl⟩, hh⟩, hoh⟩, hv⟩ := h
  exact ⟨hp, hr, ho, hl, hh, hoh, thruViewB_sound hv⟩

/-- A struct's glue: its body takes the value apart first thing, and does
    nothing else (`GlueOK`). -/
def glueOKB (P : Prog) (f : Nat) (t : Ty) : Bool :=
  match fnOf P f, prodOf2 t with
  | some fn, some _ =>
    glueSigB P f t fn && (match fn.body with
      | .unpair y _ _ s => decide (y = 0) && s.pureGlue
      | _ => false)
  | _, _ => false

theorem glueOKB_sound {P : Prog} {f : Nat} {t : Ty} (h : glueOKB P f t = true) : GlueOK P f t := by
  unfold glueOKB at h
  split at h
  · rename_i fn ab hf ht
    obtain ⟨a, b⟩ := ab
    simp only [Bool.and_eq_true] at h
    obtain ⟨hs, hb⟩ := h
    obtain ⟨hp, hr, ho, hl, hh, hoh, hv⟩ := glueSigB_sound hs
    split at hb
    · rename_i y x z s hbody
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hb
      obtain ⟨rfl, hg⟩ := hb
      exact ⟨fn, a, b, fnOf_eq P f ▸ hf, prodOf2_some ht, hp, hr, ho, hl, hh, hoh, hv, x, z, s, hbody, hg⟩
    · cases hb
  · cases h

/-- The two payloads of an enum type. -/
def sumOf2 : Ty → Option (Ty × Ty)
  | .sum a b => some (a, b)
  | _ => none

theorem sumOf2_some {t a b : Ty} (h : sumOf2 t = some (a, b)) : t = .sum a b := by
  cases t <;> simp [sumOf2] at h; obtain ⟨rfl, rfl⟩ := h; rfl

/-- An enum's arm that moves its payload out to a `letd` first thing
    (`takel 0` for the first variant, `taker 0` for the second). -/
def takesPayB (left : Bool) : Stmt → Bool
  | .letd _ _ (.takel y) _ => left && decide (y = 0)
  | .letd _ _ (.taker y) _ => !left && decide (y = 0)
  | _ => false

theorem takesPayB_left {s : Stmt} (h : takesPayB true s = true) : ∃ y g k, s = .letd y g (.takel 0) k := by
  unfold takesPayB at h
  split at h
  · rename_i y g w k
    simp only [Bool.true_and, decide_eq_true_eq] at h; subst h; exact ⟨y, g, k, rfl⟩
  · simp at h
  · cases h

theorem takesPayB_right {s : Stmt} (h : takesPayB false s = true) : ∃ y g k, s = .letd y g (.taker 0) k := by
  unfold takesPayB at h
  split at h
  · simp at h
  · rename_i y g w k
    simp only [Bool.not_false, Bool.true_and, decide_eq_true_eq] at h; subst h; exact ⟨y, g, k, rfl⟩
  · cases h

/-- An enum's glue: its body matches on the tag, and each arm only moves a
    payload that holds a destructor value out to its `letd` (`EnumGlueOK`). -/
def enumGlueOKB (P : Prog) (f : Nat) (t : Ty) : Bool :=
  match fnOf P f, sumOf2 t with
  | some fn, some (a, b) =>
    glueSigB P f t fn && (match fn.body with
      | .ite c sa sb => decide (c = .isl 0) && sa.pureGlue && sb.pureGlue &&
          (!a.holdsDtor || takesPayB true sa) && (!b.holdsDtor || takesPayB false sb)
      | _ => false)
  | _, _ => false

theorem enumGlueOKB_sound {P : Prog} {f : Nat} {t : Ty} (h : enumGlueOKB P f t = true) :
    EnumGlueOK P f t := by
  unfold enumGlueOKB at h
  split at h
  · rename_i fn a b hf ht
    simp only [Bool.and_eq_true] at h
    obtain ⟨hs, hb⟩ := h
    obtain ⟨hp, hr, ho, hl, hh, hoh, hv⟩ := glueSigB_sound hs
    split at hb
    · rename_i c sa sb hbody
      simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.or_eq_true, Bool.not_eq_true'] at hb
      obtain ⟨⟨⟨⟨rfl, hga⟩, hgb⟩, hta⟩, htb⟩ := hb
      refine ⟨fn, a, b, sa, sb, fnOf_eq P f ▸ hf, sumOf2_some ht, hp, hr, ho, hl, hh, hoh, hv, hbody, hga, hgb, ?_, ?_⟩
      · intro hd; rcases hta with h0 | h0
        · rw [hd] at h0; cases h0
        · exact takesPayB_left h0
      · intro hd; rcases htb with h0 | h0
        · rw [hd] at h0; cases h0
        · exact takesPayB_right h0
    · cases hb
  · cases h

/-- What `unpair` may take apart, decided: a struct, or a destructor type
    whose destructor is the struct's glue (`StmtT.unpair`'s `h5`; github#2242's
    review: the second case was refused). -/
def unpairTyB (P : Prog) : Ty → Option (Ty × Ty)
  | .prod a b => some (a, b)
  | .dtor f (.prod a b) => if glueOKB P f (.prod a b) then some (a, b) else none
  | _ => none

theorem unpairTyB_some {P : Prog} {t a b : Ty} (h : unpairTyB P t = some (a, b)) :
    t = .prod a b ∨ ∃ f, t = .dtor f (.prod a b) ∧ GlueOK P f (.prod a b) := by
  unfold unpairTyB at h
  split at h
  · simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h; exact Or.inl rfl
  · rename_i f a' b'
    split at h
    · rename_i hg
      simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h
      exact Or.inr ⟨f, rfl, glueOKB_sound hg⟩
    · cases h
  · cases h

/-- `TakeOK`, decided: a payload taken out of an enum of a destructor type
    is allowed when that destructor is the enum's glue (`enumGlueOKB`;
    github#2242's review: it was refused outright). -/
def takeOKB (P : Prog) (Γ : Ctx) (r : Rhs) : Bool :=
  match r with
  | .takel y | .taker y => match Γ y with
    | some Ey => (match Ey.ty with | .dtor g u => enumGlueOKB P g u | _ => true)
    | none => true
  | _ => true

theorem takeOKB_sound {P : Prog} {Γ : Ctx} {r : Rhs} (h : takeOKB P Γ r = true) : TakeOK P Γ r := by
  intro y Ey g u hr hEy hty
  rcases hr with rfl | rfl <;> simp only [takeOKB, hEy, hty] at h <;> exact enumGlueOKB_sound h

/-- A struct's or an enum's glue with an impl, for the parts' glue `h` and
    the impl `i` its body names (`ImplGlueOK`). -/
def implGlueAtB (P : Prog) (f : Nat) (t : Ty) (h i : Nat) : Bool :=
  match fnOf P f with
  | some fn =>
    t.isStruct && glueSigB P f t fn && (glueOKB P h t || enumGlueOKB P h t) && dtorOKB P i (.dtor h t) &&
      (match fn.body with
        | .letd w h' (.var y) (.letcall _ i' args (.assign v (.expr _))) =>
          decide (h' = h) && decide (y = 0) && decide (i' = i) && decide (args = [w]) && decide (v = 1)
        | _ => false)
  | none => false

theorem implGlueAtB_sound {P : Prog} {f : Nat} {t : Ty} {h i : Nat} (hc : implGlueAtB P f t h i = true) :
    ImplGlueOK P f t h i := by
  unfold implGlueAtB at hc
  split at hc
  · rename_i fn hf
    simp only [Bool.and_eq_true, Bool.or_eq_true] at hc
    obtain ⟨⟨⟨⟨hst, hs⟩, hg⟩, hd⟩, hb⟩ := hc
    obtain ⟨hp, hr, ho, hl, hh, hoh, hv⟩ := glueSigB_sound hs
    split at hb
    · rename_i w h' y r i' args v e hbody
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hb
      obtain ⟨⟨⟨⟨rfl, rfl⟩, rfl⟩, rfl⟩, rfl⟩ := hb
      refine ⟨fn, w, r, e, fnOf_eq P f ▸ hf, hst, hp, hr, ho, hl, hh, hoh, hv, ?_, dtorOKB_sound hd, hbody⟩
      rcases hg with hg | hg
      · exact Or.inl (glueOKB_sound hg)
      · exact Or.inr (enumGlueOKB_sound hg)
    · cases hb
  · cases hc

/-- The glue with an impl, its parts' glue and impl read off its body. -/
def implGlueOKB (P : Prog) (f : Nat) (t : Ty) : Bool :=
  match fnOf P f with
  | some fn =>
    match fn.body with
    | .letd _ h (.var _) (.letcall _ i _ _) => implGlueAtB P f t h i
    | _ => false
  | none => false

theorem implGlueOKB_sound {P : Prog} {f : Nat} {t : Ty} (hc : implGlueOKB P f t = true) :
    ∃ h i, ImplGlueOK P f t h i := by
  unfold implGlueOKB at hc
  split at hc
  · split at hc
    · exact ⟨_, _, implGlueAtB_sound hc⟩
    · cases hc
  · cases hc

/-- A closure's glue: its body calls the closure's drop method on it, owned,
    first thing, and then only sets its result (`ClosureGlueOK`). -/
def closureGlueOKB (P : Prog) (f : Nat) (t : Ty) : Bool :=
  match fnOf P f, t with
  | some fn, .fn ms q =>
    decide (q = .dropd) && glueSigB P f t fn &&
      (match fn.body with
        | .callcE _ c j zs (.assign v (.expr _)) =>
          decide (c = 0) && decide (zs = []) && decide (v = 1) &&
            (match ms[j]? with
              | some σ => (match fnOf P σ with
                  | some sig => decide (sig.params = [(.sink, .dtor f t)])
                  | none => false)
              | none => false)
        | _ => false)
  | _, _ => false

theorem closureGlueOKB_sound {P : Prog} {f : Nat} {t : Ty} (hc : closureGlueOKB P f t = true) :
    ClosureGlueOK P f t := by
  unfold closureGlueOKB at hc
  split at hc
  · rename_i fn ms q hf
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
    obtain ⟨⟨rfl, hs⟩, hb⟩ := hc
    obtain ⟨hp, hr, ho, hl, hh, hoh, hv⟩ := glueSigB_sound hs
    split at hb
    · rename_i r c j zs v e hbody
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hb
      obtain ⟨⟨⟨rfl, rfl⟩, rfl⟩, hm⟩ := hb
      split at hm
      · rename_i σ hσ
        split at hm
        · rename_i sig hsig
          exact ⟨fn, ms, j, σ, sig, r, e, fnOf_eq P f ▸ hf, rfl, hp, hr, ho, hl, hh, hoh, hv, hσ, fnOf_eq P σ ▸ hsig,
            of_decide_eq_true hm, hbody⟩
        · cases hm
      · cases hm
    · cases hb
  · cases hc

/-- `DropFnOK`, decided: a destructor that takes the value lent (`DtorOK`,
    for a payload that holds no views), or one of the glues. -/
def dropFnOKB (P : Prog) (f : Nat) (t : Ty) : Bool :=
  (dtorOKB P f (.dtor f t) && !t.holdsDtor) || glueOKB P f t || implGlueOKB P f t ||
    enumGlueOKB P f t || closureGlueOKB P f t

theorem dropFnOKB_sound {P : Prog} {f : Nat} {t : Ty} (h : dropFnOKB P f t = true) : DropFnOK P f t := by
  simp only [dropFnOKB, Bool.or_eq_true, Bool.and_eq_true, Bool.not_eq_true'] at h
  rcases h with (((⟨hd, hh⟩ | h) | h) | h) | h
  · exact Or.inl ⟨dtorOKB_sound hd, hh⟩
  · exact Or.inr (Or.inl (glueOKB_sound h))
  · exact Or.inr (Or.inr (Or.inl (implGlueOKB_sound h)))
  · exact Or.inr (Or.inr (Or.inr (Or.inl (enumGlueOKB_sound h))))
  · exact Or.inr (Or.inr (Or.inr (Or.inr (closureGlueOKB_sound h))))

/-- A struct's glue (`unpair` first thing, then only its result) and an
    enum's (a tag match whose arms only set the result), at function 0: the
    deciders accept them, and refuse a struct glue whose body does more. -/
def glueEx (body : Stmt) (t : Ty) : Prog :=
  [{ params := [(.sink, .dtor 0 t)], resTy := .int, resOwn := false, lends := [], rholds := [],
     outHolds := [], body := body, nvars := 4 }]

example : dropFnOKB (glueEx (.unpair 0 1 2 (.assign 1 (.expr (.lit 0)))) (.prod .int .int)) 0 (.prod .int .int) = true := by
  decide
example : dropFnOKB (glueEx (.ite (.isl 0) (.assign 1 (.expr (.lit 0))) .skip) (.sum .int .int)) 0 (.sum .int .int) = true := by
  decide
example : glueOKB (glueEx (.unpair 0 1 2 (.free 1)) (.prod .int .int)) 0 (.prod .int .int) = false := by decide

/-- `LetdFn`, decided: `f` is a destructor or a glue of `t` (`dropFnOKB`),
    and a value of another destructor type `.dtor g t` is rebound under `f`
    only where `g` is the glue with an impl whose parts' glue is `f`, and the
    body calls that impl on the binding next (Agora #616). -/
def letdFnB (P : Prog) (f : Nat) (t a : Ty) (x : Var) (s : Stmt) : Bool :=
  dropFnOKB P f t && (match a with
    | .dtor g _ => decide (g = f) || (match s with
        | .letcall _ i args _ => decide (args = [x]) && implGlueAtB P g t f i
        | _ => false)
    | _ => true)

theorem letdFnB_sound {P : Prog} {f : Nat} {t a : Ty} {x : Var} {s : Stmt} (h : letdFnB P f t a x s = true) :
    LetdFn P f t a x s := by
  simp only [letdFnB, Bool.and_eq_true] at h
  obtain ⟨hd, hm⟩ := h
  refine ⟨dropFnOKB_sound hd, fun g hg hne => ?_⟩
  subst hg
  simp only [Bool.or_eq_true, decide_eq_true_eq] at hm
  rcases hm with hm | hm
  · exact absurd hm hne
  · split at hm
    · rename_i r i args k
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hm
      obtain ⟨rfl, hi⟩ := hm
      exact ⟨i, r, k, implGlueAtB_sound hi, rfl⟩
    · cases hm

/-- `Cross.send.Le q`, decided. -/
def sendLeB (q : Cross) : Bool :=
  decide (Cross.send.rank ≤ q.rank) && decide (Cross.send.tag = q.tag)

theorem sendLeB_sound {q : Cross} (h : sendLeB q = true) : Cross.send.Le q := by
  simp only [sendLeB, Bool.and_eq_true, decide_eq_true_eq] at h; exact h

/-- `callcE`'s receiver: the method takes the environment `inout` at some
    bound (returned), the receiver is the closure itself, at least `send`,
    and the other arguments depend only on bound names; or it takes the
    receiver as its one `sink` argument, a dropping closure with nothing
    held, owned and live, returning nothing owned. -/
def callcEArgB (Γ : Ctx) (Ec : Entry) (ms : List Nat) (q : Cross) (sig : Fn) (zs : List Var) : Option Eff :=
  match sig.params with
  | (.inout b, .fn ms' q') :: _ =>
    if decide (ms' = ms) && decide (q' = q) && decide (Ec.ty = .fn ms q) && sendLeB q &&
        zs.all (fun z => (argE Γ z).vdeps.all fun d => (Γ d.root).isSome) then some b else none
  | [(.sink, t)] =>
    if decide (t = Ec.ty) && zs.isEmpty && Ec.vdeps.isEmpty && decide (Ec.mode = .own) && Ec.live &&
        q.drops && !sig.resOwn then some .none else none
  | _ => none

theorem callcEArgB_sound {Γ : Ctx} {Ec : Entry} {ms : List Nat} {q : Cross} {sig : Fn} {zs : List Var}
    {b : Eff} (h : callcEArgB Γ Ec ms q sig zs = some b) :
    (∃ ps, sig.params = (.inout b, .fn ms q) :: ps ∧ Ec.ty = .fn ms q ∧ Cross.send.Le q ∧
        ∀ z ∈ zs, ∀ d ∈ (argE Γ z).vdeps, (Γ d.root).isSome) ∨
      (sig.params = [(.sink, Ec.ty)] ∧ zs = [] ∧ Ec.vdeps = [] ∧ Ec.mode = .own ∧ Ec.live = true ∧
        q.drops = true ∧ sig.resOwn = false) := by
  unfold callcEArgB at h
  split at h
  · rename_i b0 ms' q' ps hp
    split at h
    · rename_i hc
      simp only [Option.some.injEq] at h; subst h
      simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at hc
      obtain ⟨⟨⟨⟨hm, hq⟩, hty⟩, hle⟩, hz⟩ := hc
      subst hm; subst hq
      exact Or.inl ⟨ps, hp, hty, sendLeB_sound hle, fun z hz' d hd => hz z hz' d hd⟩
    · cases h
  · rename_i t hp
    split at h
    · rename_i hc
      simp only [Bool.and_eq_true, decide_eq_true_eq, List.isEmpty_iff, Bool.not_eq_true'] at hc
      obtain ⟨⟨⟨⟨⟨⟨ht, hzs⟩, hv⟩, hm⟩, hl⟩, hd⟩, ho⟩ := hc
      subst ht
      exact Or.inr ⟨hp, hzs, hv, hm, hl, hd, ho⟩
    · cases h
  · cases h

/-- AGORA-1052: the `src` a part of a statement inherits (`checkStmt2Tc`). -/
theorem srcInh {chk a b : Bool} (h : chk = true ∨ a = true) (hab : a = true → b = true) : chk = true ∨ b = true :=
  h.imp_right hab

theorem chkSrc {chk b : Bool} (h : (!chk || b) = true) (hc : chk = true ∨ b = true) : b = true := by
  cases chk <;> simp_all

theorem chkSrc' {chk b : Bool} (h : chk = false ∨ b = true) (hc : chk = true ∨ b = true) : b = true := by
  cases chk <;> simp_all

/-- AGORA-1257: the type of an owner declared before its value
    (`Rhs.undef`), for any other right-hand side none. -/
def _root_.A2.Rhs.undefTy : Rhs → Option Ty
  | .undef t => some t
  | _ => none

theorem _root_.A2.Rhs.undefTy_some {r : Rhs} {t : Ty} (h : r.undefTy = some t) : r = .undef t := by
  cases r <;> simp_all [Rhs.undefTy]

def checkStmt2Tc (chk : Bool) (P : Prog) (RT : RhsTreeDec) (C : CallDec) (D : List Var) : CtxT Entry → List Var → Stmt → Option (CtxT Entry)
  | T, _, .skip => some T
  | T, F, .seq a b =>
    if (!chk || b.src) then (match checkStmt2Tc chk P RT C D T F a with
      | some T1 => checkStmt2Tc chk P RT C D T1 F b
      | none => none) else none
  | T, F, .letv x r s =>
    if (!chk || s.src) ∧ T.get x = none ∧ x ∉ F then
      match r.undefTy with
      | some t =>
        -- AGORA-1257: an owner declared before its value (`StmtT.letu`)
        if decide (t.ok = true ∧ (t.owning = true ∧ t.holdsView = false) ∧ t.holdsDtor = false) then
          match checkStmt2Tc chk P RT C D (T.set x (some ⟨t, .own, false, [], [], false, false, false, false⟩)) F s with
          | some TΔ => exitScopeTree TΔ x
          | none => none
        else none
      | none =>
      match RT T F r with
      | some (E, T1) =>
        if decide (E.mode = .own → E.ty.holdsDtor = false) then
          match checkStmt2Tc chk P RT C D (T1.set x (some (r.bindE x E))) F s with
          | some TΔ => exitScopeTree TΔ x
          | none => none
        else none
      | none => none
    else none
  | T, F, .letcall x f args s =>
    if (!chk || s.src) ∧ T.get x = none ∧ x ∉ F ∧ dtorHeadB P f x s ∧ noReplB T.get args then
      match C true T F f args with
      | some (E, T1) =>
        match checkStmt2Tc chk P RT C D (settleT (x :: args) (T1.set x (some E))) F s with
        | some TΔ => exitScopeTree TΔ x
        | none => none
      | none => none
    else none
  | T, F, .assign x r =>
    match T.get x with
    | some Ex =>
      if x ∈ F then none else
      match RT T F r with
      | some (E, T1) =>
        if assignModes2 Ex E && decide (E.ty = Ex.ty) && decide (x ∉ roots E.vdeps) && (T1.get x).isSome &&
            noPinT x T && !Ex.dbind && takeOKB P T.get r then
          match moveOKTreeGo x T1 true with
          | some true => some (T1.set x (some { r.bindE x E with mode := Ex.mode }))
          | some false => some ((T1.map (killE .replace false x)).set x (some { r.bindE x E with mode := Ex.mode }))
          | none =>
            if dtorSafeT T1 .replace false x then
              some ((T1.map (killE .replace false x)).set x (some { r.bindE x E with mode := Ex.mode }))
            else none
        else none
      | none => none
    | none => none
  | T, F, .ite c a b =>
    if (!chk || a.src) ∧ (!chk || b.src) ∧ checkExpr2 T.get c then
      match checkStmt2Tc chk P RT C D T F a, checkStmt2Tc chk P RT C D T F b with
      | some Ta, some Tb =>
        if Ta.eq Tb then some Ta
        else if isPanic a && panicToB D T.get Tb.get then some Tb
        else if isPanic b && panicToB D T.get Ta.get then some Ta
        else joinIte2Tree T Ta Tb
      | _, _ => none
    else none
  | T, F, .while c s =>
    if (!chk || s.src) ∧ checkExpr2 T.get c then
      match checkStmt2Tc chk P RT C D T F s with
      | some TΔ => if TΔ.eq T then some T else none
      | none => none
    else none
  | T, F, .push x y => pushBT T F x y
  | T, F, .insert x i y =>
    if checkExpr2 T.get i && decide (x ∉ F) then
      match pushBT T F x y with
      | some TΔ => if noIdxB D TΔ.get x then some TΔ else none
      | none => none
    else none
  | T, F, .free x =>
    match liveE2 T.get x with
    | some E =>
      match vecElem2 E.ty with
      | some t =>
        if decide (E.mode = .own) && decide (x ∉ F) && t.dtorFree then
          match endOK2TreeGo x T true with
          | some true => some (T.set x (some { E with live := false, dtor := false }))
          | some false => some ((T.map (killE .replace false x)).set x (some { E with live := false, dtor := false }))
          | none => none
        else none
      | none => none
    | none => none
  -- AGORA-1100: a run-time frozen node of a call, whose `inout` arguments
  -- end owning-live, is never a checked program's: the checker takes only
  -- the frozen nodes that record none (`io = []`)
  | T, F, .frozen z io s => if io = [] then checkStmt2Tc chk P RT C D T (F ++ z) s else none
  | T, F, .rbind p s =>
    match T.get p with
    | some E =>
      if decide (E.mode = .rootb) && E.live && anchoredB E F && decide (p ∉ F) then
        match checkStmt2Tc chk P RT C D T F s with
        | some TΔ => if rbindKeptB TΔ.get p E.vdeps then some (tblOf D (exitRoot p (E.path ++ E.held) TΔ.get)) else none
        | none => none
      else none
    | none => none
  | T, F, .scopeL _ t x s =>
    match T.get x with
    | some E =>
      if decide (E.mode ≠ .rootb) && decide (E.ty = t) && decide (t ≠ .int → E.mode = .own) &&
          decide (x ∉ F) then
        match checkStmt2Tc chk P RT C D T F s with
        | some TΔ =>
          if liveAtB TΔ.get x && keepOutB D T.get TΔ.get s.spine && wfTree TΔ && freshOKB D TΔ.get &&
              noSelfDepTree TΔ then
            exitScopeTree TΔ x
          else none
        | none => none
      else none
    | none => none
  | T, F, .letrec x f s =>
    match fnOf P f with
    | some fn =>
      if (!chk || s.src) ∧ T.get x = none ∧ x ∉ F ∧ fn.params = [] ∧ fn.resTy = .int ∧ fn.resOwn = false then
        match C false T F f [] with
        | some (E, T1) =>
          match checkStmt2Tc chk P RT C D (T1.set x (some E)) F s with
          | some TΔ => exitScopeTree TΔ x
          | none => none
        | none => none
      else none
    | none => none
  | T, F, .withLock a x s =>
    match T.get a with
    | some Ea =>
      match lockPay Ea.ty with
      | some t =>
        if (!chk || s.src) ∧ T.get x = none ∧ x ∉ F ∧ Ea.live = true ∧ Ea.mode.isRoot = true ∧ a ∉ s.vars ∧
            (t.holdsDtor = true → x ∉ s.assigns) then
          match checkStmt2Tc chk P RT C D (T.set x (some (lockE t))) F s with
          | some TΔ => if liveAtB TΔ.get x then exitScopeTree TΔ x else none
          | none => none
        else none
      | none => none
    | none => none
  | T, F, .withElem v i x s =>
    match T.get v with
    | some Ev =>
      if (!chk || s.src) ∧ T.get x = none ∧ x ∉ F ∧ Ev.mode = .own ∧ v ∉ s.vars then
        if checkExpr2 T.get i && noPinT v T && dtorSafeT T .replace false v then
          match RT (killT .replace false v T) F (.pop v) with
          | some (E, T1) =>
            if E.ty.dtorFree then
              match checkStmt2Tc chk P RT C D (T1.set x (some E)) F s with
              | some TΔ1 =>
                match pushBT TΔ1 F v x with
                | some TΔ => if noIdxB D TΔ.get v then exitScopeTree TΔ x else none
                | none => none
              | none => none
            else none
          | none => none
        else none
      else none
    | none => none
  | T, F, .letd x f r s =>
    if (!chk || s.src) ∧ T.get x = none ∧ x ∉ F ∧ x ∉ s.assigns then
      match RT T F r with
      | some (E, T1) =>
        match letdTys f E.ty with
        | some (t, τ) =>
          if decide (E.mode = .own) && t.isStruct && !t.hasFn &&
              letdFnB P f t E.ty x s && takeOKB P T.get r then
            match checkStmt2Tc chk P RT C D (T1.set x (some (Entry.arm { E with ty := τ, held := E.held }))) F s with
            | some TΔ => exitScopeTree TΔ x
            | none => none
          else none
        | none => none
      | none => none
    else none
  | T, F, .scopeD x f s =>
    match T.get x with
    | some E =>
      match scopeDTy f E.ty with
      | some t =>
        if decide (E.mode = .own) && !E.ty.hasFn && dropFnOKB P f t &&
            t.isStruct && decide (x ∉ F) && dSelfB E x then
          match checkStmt2Tc chk P RT C D T F s with
          | some TΔ =>
            if keepOutB D T.get TΔ.get s.spine && wfTree TΔ &&
                viewDbindB TΔ.get x && freshOKB D TΔ.get && noSelfDepTree TΔ then exitScopeTree TΔ x else none
          | none => none
        else none
      | none => none
    | none => none
  | T, F, .takeB x i y s =>
    match T.get x with
    | some Ex =>
      match vecElem2 Ex.ty with
      | some t =>
        if (!chk || s.src) ∧ T.get y = none ∧ y ∉ F ∧ Ex.mode = .bor ∧ Ex.live = true ∧ t.holdsView = false ∧ x ∉ F ∧
            (t.holdsDtor = true → y ∈ s.movedFirst ∧ y ∉ s.assigns) then
          if checkExpr2 T.get i && thruOKRB T F (.trunc i) Ex.ty Ex.path then
            match checkStmt2Tc chk P RT C D (tblOf D (setE (setE (killThru (.trunc i) Ex.ty Ex.path T.get) x Ex) y (compE Ex t))) F s with
            | some TΔ => exitScopeTree TΔ y
            | none => none
          else none
        else none
      | none => none
    | none => none
  | T, F, .edit b x op =>
    match editBB T F b x op with
    | some TΔ => some TΔ
    | none => editBVB T F b x op
  | T, F, .callc x c j σ zs k =>
    match T.get c with
    | some Ec =>
      match fnTysOf Ec.ty.undtor with
      | some (ms, _) =>
        match fnOf P σ with
        | some sig =>
          if (!chk || k.src) ∧ T.get x = none ∧ x ∉ F ∧ ms[j]? = some σ ∧ sig.params.head? = some (.inp, Ec.ty) ∧
              (∀ o ∈ sig.outHolds, o.2.1 ≠ 0) ∧
              (sig.resOwn = true → sig.resTy.holdsDtor = true → x ∈ k.movedFirst ∧ x ∉ k.assigns) then
            if recvApartB zs Ec && noReplB T.get zs then
              match C false T F σ (c :: zs) with
              | some (E, T1) =>
                match checkStmt2Tc chk P RT C D (settleT (x :: c :: zs) (T1.set x (some (recvRes c Ec E)))) F k with
                | some TΔ => exitScopeTree TΔ x
                | none => none
              | none => none
            else none
          else none
        | none => none
      | none => none
    | none => none
  | T, F, .callcE x c j zs k =>
    match T.get c with
    | some Ec =>
      match fnTysOf Ec.ty.undtor with
      | some (ms, q) =>
        match ms[j]? with
        | some σ =>
          match fnOf P σ with
          | some sig =>
            if (!chk || k.src) ∧ T.get x = none ∧ x ∉ F ∧ sig.lends = [] ∧ sig.rholds = [] ∧ sig.outHolds = [] ∧
                (sig.resOwn = true → sig.resTy.holdsDtor = true → x ∈ k.movedFirst ∧ x ∉ k.assigns) then
              if (sendLeB q || q.drops) && canDoB2 Ec.mode .replace && noPinT c T &&
                  dtorSafeT T .replace false c && noThruB P σ &&
                  noReplB (killT .replace false c T).get (c :: zs) && ownFreeB c Ec then
                match callcEArgB T.get Ec ms q sig zs with
                | some _ =>
                  match C false (killT .replace false c T) F σ (c :: zs) with
                  | some (E, T1) =>
                    match checkStmt2Tc chk P RT C D (settleT (x :: zs) (killT .replace false c (T1.set x (some E)))) F k with
                    | some TΔ => exitScopeTree TΔ x
                    | none => none
                  | none => none
                | none => none
              else none
            else none
          | none => none
        | none => none
      | none => none
    | none => none
  | T, F, .scope x s =>
    match T.get x with
    | some E =>
      if decide (E.mode ≠ .rootb) && decide (x ∉ F) then
        match checkStmt2Tc chk P RT C D T F s with
        | some TΔ => exitScopeTree TΔ x
        | none => none
      else none
    | none => none
  | T, _, .panic => if wfTree T then some T else none
  | T, F, .block s => checkStmt2Tc chk P RT C D T F s
  | T, F, .loop s =>
    if (!chk || s.src) then
      match checkStmt2Tc chk P RT C D T F s with
      | some TΔ => if TΔ.eq T && panicToB D T.get T.get then some T else none
      | none => none
    else none
  | T, F, .unpair y x z s =>
    match T.get y with
    | some E =>
      match unpairTyB P E.ty with
      | some (a, b) =>
        if (!chk || s.src) && E.live && canDoB2 E.mode .replace && decide (y ∉ F) && decide (T.get x = none) &&
            decide (T.get z = none) && decide (x ≠ z) && decide (x ∉ F) && decide (z ∉ F) &&
            noPinT y T && dtorSafeT T .replace false y &&
            (!a.holdsDtor || (decide (x ∈ s.movedFirst) && decide (x ∉ s.assigns))) &&
            (!b.holdsDtor || (decide (z ∈ s.movedFirst) && decide (z ∉ s.assigns))) && ownFreeB y E then
          match forceT ((((killT .replace false y T).set y (some { E with live := false, dtor := false })).set
              x (some ((Rhs.var y).bindE x (compE E a)))).set z (some ((Rhs.var y).bindE z (compE E b))))
              (fun T2 => checkStmt2Tc chk P RT C D T2 F s) with
          | some TΔ =>
            match exitScopeTree TΔ z with
            | some T1 => exitScopeTree T1 x
            | none => none
          | none => none
        else none
      | none => none
    | none => none
  | _, _, _ => none

/-- AGORA-1052: the checker, with the statement's `src` checked once. A
    statement that is source as a whole has only source parts (`Stmt.src` is
    the conjunction of its parts'), so its walk does not ask it again at every
    binding and sequence (`chk` false): asked of each node's rest, that is a
    walk of the rest, and the kernel's check of a long body was quadratic in
    its length. Any other statement is checked as before (`chk` true). -/
def checkStmt2T (P : Prog) (RT : RhsTreeDec) (C : CallDec) (D : List Var) (T : CtxT Entry) (F : List Var)
    (s : Stmt) : Option (CtxT Entry) :=
  checkStmt2Tc (!s.src) P RT C D T F s

def checkStmt2 (P : Prog) (R : RhsDec) (C : CallDec) (D : List Var) (Γ : Ctx) (F : List Var) (s : Stmt) : Option Ctx :=
  (checkStmt2T P (rhsTreeOf D R) C D (tblOf D Γ) F s).map CtxT.get

theorem checkStmt2Tc_sound {chk : Bool} {P : Prog} {RT : RhsTreeDec} {C : CallDec} {D : List Var}
    (hRT : RT.OK D) (hC : C.OK P D) :
    ∀ {s : Stmt} {ξ : Exits} {T : CtxT Entry} {F : List Var} {TΔ : CtxT Entry},
    (chk = true ∨ s.src = true) → Supported2 T.get D → (∀ v ∈ s.vars, v ∈ D) →
      checkStmt2Tc chk P RT C D T F s = some TΔ → StmtT P ξ T.get F s TΔ.get ∧ Supported2 TΔ.get D := by
  intro s
  induction s with
  | skip => intro ξ T F TΔ hck hs hD h; simp [checkStmt2Tc] at h; subst h; exact ⟨.skip, hs⟩
  | seq a b iha ihb =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i hb
      have hb := chkSrc hb (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
      split at h
      · rename_i T1 ha
        obtain ⟨ta, sa⟩ := iha (ξ := ξ) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) ha
        obtain ⟨tb, sb⟩ := ihb (ξ := ξ) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) sa (fun v hv => hD v (by simp [Stmt.vars, hv])) h
        exact ⟨.seq hb ta tb, sb⟩
      · cases h
    · cases h
  | letv x r s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i hc
      obtain ⟨hsrc, hx, hF⟩ := hc
      have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
      split at h
      · -- AGORA-1257: an owner declared before its value
        rename_i t hu
        obtain rfl := Rhs.undefTy_some hu
        split at h
        · rename_i ht
          obtain ⟨hok, ⟨how, hnv⟩, hnd⟩ := of_decide_eq_true ht
          split at h
          · rename_i T0 h0
            have hset : (T.set x (some ⟨t, .own, false, [], [], false, false, false, false⟩)).get =
                setE T.get x ⟨t, .own, false, [], [], false, false, false, false⟩ := set_get_eq_upd
            have hs2 : Supported2 (T.set x (some ⟨t, .own, false, [], [], false, false, false, false⟩)).get D := by
              rw [hset]; exact supported2_setE hs (hD x (by simp [Stmt.vars])) _
            obtain ⟨t0, s0⟩ := ih (ξ := ξ.under x) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs2 (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
            rw [hset] at t0
            obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
            rw [hΔ]
            exact ⟨.letu hsrc hx hF hok ⟨how, hnv⟩ hnd t0 he, supported2_exitScope s0 x⟩
          · cases h
        · cases h
      split at h
      · rename_i E T1 hr
        split at h
        · rename_i hnd
          split at h
          · rename_i T0 h0
            obtain ⟨hrt, hs1⟩ := hRT T F r E T1 hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hr
            have hset : (T1.set x (some (r.bindE x E))).get = setE T1.get x (r.bindE x E) := set_get_eq_upd
            have hs2 : Supported2 (T1.set x (some (r.bindE x E))).get D := by
              rw [hset]; exact supported2_setE hs1 (hD x (by simp [Stmt.vars])) (r.bindE x E)
            obtain ⟨t0, s0⟩ := ih (ξ := ξ.under x) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs2 (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
            rw [hset] at t0
            obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
            rw [hΔ]
            exact ⟨.letv hsrc hx hF hrt t0 he (of_decide_eq_true hnd),
              supported2_exitScope s0 x⟩
          · cases h
        · cases h
      · cases h
    · cases h
  | letcall x f args s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i hc
      obtain ⟨hsrc, hx, hF, hdk, hnrB⟩ := hc
      have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
      split at h
      · rename_i E T1 hcall
        split at h
        · rename_i T0 h0
          obtain ⟨Γ0, hpre, _, hct, hs1⟩ := hC true T F f args E T1 hs (fun a ha => hD a (by simp [Stmt.vars, ha])) hcall
          replace hct := hct rfl
          have hself : (T1.set x (some E)).get = setE T1.get x E := set_get_eq_upd
          have hs2 : Supported2 (T1.set x (some E)).get D := by
            rw [hself]; exact supported2_setE hs1 (hD x (by simp [Stmt.vars])) E
          obtain ⟨t0, s0⟩ := ih (ξ := ξ.under x) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) (settleT_supported hs2 _)
            (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
          have t1 := stmtT_settleT _ t0
          rw [hself] at t1
          obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
          rw [hΔ]
          exact ⟨stmtT_letcallPre hpre hsrc hx hF hct t1 he (dtorHeadB_sound hdk) (noReplB_sound hnrB),
            supported2_exitScope s0 x⟩
        · cases h
      · cases h
    · cases h
  | assign x r =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i Ex hx
      split at h
      · cases h
      · rename_i hF
        split at h
        · rename_i E T1 hr
          split at h
          · rename_i hc
            simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at hc
            obtain ⟨⟨⟨⟨⟨⟨hm, hty⟩, hroot⟩, hsome⟩, hp⟩, hdb⟩, htk⟩ := hc
            obtain ⟨hrt, hs1⟩ := hRT T F r E T1 hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hr
            split at h
            · rename_i hg
              simp only [Option.some.injEq] at h; subst h
              obtain ⟨hok, hnh⟩ := moveOKTreeGo_sound hg
              obtain ⟨_, hds⟩ := moveOK_of_all_entry hok
              have hk : kill .replace false x T1.get = T1.get := kill_eq_self_of_noHits (hnh rfl).2
              have heq : (T1.set x (some { r.bindE x E with mode := Ex.mode })).get =
                  setE (kill .replace false x T1.get) x { r.bindE x E with mode := Ex.mode } := by
                rw [set_get_eq_upd, hk]; rfl
              rw [heq]
              exact ⟨.assign hx hF (of_decide_eq_true hm) hrt hty hroot hsome (noPinT_sound hp)
                hds hdb (takeOKB_sound htk),
                supported2_setE (supported2_kill hs1 _ _ _) (hD x (by simp [Stmt.vars])) _⟩
            · rename_i hg
              simp only [Option.some.injEq] at h; subst h
              obtain ⟨hok, _⟩ := moveOKTreeGo_sound hg
              obtain ⟨_, hds⟩ := moveOK_of_all_entry hok
              have heq : ((T1.map (killE .replace false x)).set x (some { r.bindE x E with mode := Ex.mode })).get =
                  setE (kill .replace false x T1.get) x { r.bindE x E with mode := Ex.mode } := by
                rw [set_get_eq_upd, map_killE_get]; rfl
              rw [heq]
              exact ⟨.assign hx hF (of_decide_eq_true hm) hrt hty hroot hsome (noPinT_sound hp)
                hds hdb (takeOKB_sound htk),
                supported2_setE (supported2_kill hs1 _ _ _) (hD x (by simp [Stmt.vars])) _⟩
            · split at h
              · rename_i hds
                simp only [Option.some.injEq] at h; subst h
                have heq : ((T1.map (killE .replace false x)).set x (some { r.bindE x E with mode := Ex.mode })).get =
                    setE (kill .replace false x T1.get) x { r.bindE x E with mode := Ex.mode } := by
                  rw [set_get_eq_upd, map_killE_get]; rfl
                rw [heq]
                exact ⟨.assign hx hF (of_decide_eq_true hm) hrt hty hroot hsome (noPinT_sound hp)
                  (dtorSafeT_sound hds) hdb (takeOKB_sound htk),
                  supported2_setE (supported2_kill hs1 _ _ _) (hD x (by simp [Stmt.vars])) _⟩
              · cases h
          · cases h
        · cases h
    · cases h
  | ite c a b iha ihb =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i hc
      obtain ⟨ha, hb, hce⟩ := hc
      have ha := chkSrc ha (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
      have hb := chkSrc hb (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
      split at h
      · rename_i Ta Tb hca hcb
        obtain ⟨ta, sa⟩ := iha (ξ := ξ) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hca
        obtain ⟨tb, sb⟩ := ihb (ξ := ξ) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hcb
        split at h
        · rename_i hag
          simp only [Option.some.injEq] at h; subst h
          have heq := CtxT.eq_sound hag
          rw [← heq] at tb
          exact ⟨.ite ha hb (checkExpr2_sound hce) ta tb, sa⟩
        · split at h
          · rename_i hp
            simp only [Bool.and_eq_true] at hp
            simp only [Option.some.injEq] at h; subst h
            have hap := isPanic_eq hp.1
            subst hap
            exact ⟨.ite ha hb (checkExpr2_sound hce) (panicToB_sound hs sb hp.2) tb, sb⟩
          · split at h
            · rename_i _ hp
              simp only [Bool.and_eq_true] at hp
              simp only [Option.some.injEq] at h; subst h
              have hbp := isPanic_eq hp.1
              subst hbp
              exact ⟨.ite ha hb (checkExpr2_sound hce) ta (panicToB_sound hs sa hp.2), sa⟩
            · obtain ⟨sj, wΓ, wa, wb⟩ := joinIte2Tree_sound sa h
              exact ⟨.ite ha hb (checkExpr2_sound hce)
                (.sub wΓ ta (Or.inr wa))
                (.sub wΓ tb (Or.inr wb)), sj⟩
      · cases h
    · cases h
  | «while» c s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i hc
      obtain ⟨hsrc, hce⟩ := hc
      have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
      split at h
      · rename_i T0 h0
        split at h
        · rename_i hag
          simp only [Option.some.injEq] at h; subst h
          obtain ⟨t0, _⟩ := ih (ξ := ξ) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
          have heq := CtxT.eq_sound hag
          rw [heq] at t0
          exact ⟨.while hsrc (checkExpr2_sound hce) t0, hs⟩
        · cases h
      · cases h
    · cases h
  | push x y =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    exact pushBT_sound hs hD h
  | insert x i y =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i hc
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
      split at h
      · rename_i T0 h0
        split at h
        · rename_i hnx
          simp only [Option.some.injEq] at h; subst h
          obtain ⟨t0, s0⟩ := pushBT_sound (P := P) (ξ := .none) hs
            (fun v hv => hD v (by simp [Stmt.vars] at hv ⊢; rcases hv with h | h <;> simp [h])) h0
          exact ⟨.insert (checkExpr2_sound hc.1) hc.2 t0 (noIdxB_sound s0 hnx), s0⟩
        · cases h
      · cases h
    · cases h
  | free x =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i E hE
      obtain ⟨hx, hl⟩ := liveE2_some hE
      split at h
      · rename_i t ht
        split at h
        · rename_i hc
          simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
          obtain ⟨⟨hm, hF⟩, hdf⟩ := hc
          split at h
          · rename_i hg
            simp only [Option.some.injEq] at h; subst h
            obtain ⟨hok, hnh⟩ := endOK2TreeGo_sound hg
            have hk : kill .replace false x T.get = T.get := kill_eq_self_of_noHits (hnh rfl).2
            have heq : (T.set x (some { E with live := false, dtor := false })).get =
                setE (kill .replace false x T.get) x { E with live := false, dtor := false } := by
              rw [set_get_eq_upd, hk]; rfl
            rw [heq]
            exact ⟨.free hx hl hm (vecElem2_some ht) hF (endOK_of_all_entry hok) hdf,
              supported2_setE (supported2_kill hs _ _ _) (hD x (by simp [Stmt.vars])) _⟩
          · rename_i hg
            simp only [Option.some.injEq] at h; subst h
            obtain ⟨hok, _⟩ := endOK2TreeGo_sound hg
            have heq : ((T.map (killE .replace false x)).set x (some { E with live := false, dtor := false })).get =
                setE (kill .replace false x T.get) x { E with live := false, dtor := false } := by
              rw [set_get_eq_upd, map_killE_get]; rfl
            rw [heq]
            exact ⟨.free hx hl hm (vecElem2_some ht) hF (endOK_of_all_entry hok) hdf,
              supported2_setE (supported2_kill hs _ _ _) (hD x (by simp [Stmt.vars])) _⟩
          · cases h
        · cases h
      · cases h
    · cases h
  | frozen z io s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i hio
      subst hio
      obtain ⟨t0, s0⟩ := ih (ξ := .none) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) h
      exact ⟨.frozen t0 (fun v hv => hv) (fun _ h => by cases h) (fun _ h => by cases h), s0⟩
    · cases h
  | panic =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i hc
      simp only [Option.some.injEq] at h; subst h
      obtain ⟨hwf, hnw⟩ := wfTree_sound hc
      exact ⟨.panic hwf hnw (fun _ => rfl) (fun _ E hE => ⟨E, hE, rfl, rfl, fun _ => rfl⟩)
        (DKeep.refl _ []) (DStay.refl _ []) id id, hs⟩
    · cases h
  | rbind p s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i E hE
      split at h
      · rename_i hc
        simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
        obtain ⟨⟨⟨hm, hl⟩, ha⟩, hpF⟩ := hc
        split at h
        · rename_i T0 h0
          split at h
          · rename_i hk
            simp only [Option.some.injEq] at h; subst h
            obtain ⟨t0, s0⟩ := ih (ξ := .none) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
            have ser := supported2_exitRoot s0 p (E.path ++ E.held)
            have hself : (tblOf D (exitRoot p (E.path ++ E.held) T0.get)).get =
                exitRoot p (E.path ++ E.held) T0.get := ctxOfTbl_self ser
            rw [hself]
            exact ⟨.rbind hE hm hl ((anchoredB_sound ha).toS _ _) hpF t0 (rbindKeptB_sound hk), ser⟩
          · cases h
        · cases h
      · cases h
    · cases h
  | scopeL k t x s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i E hE
      split at h
      · rename_i hc
        simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
        obtain ⟨⟨⟨hm, ht⟩, hti⟩, hxF⟩ := hc
        split at h
        · rename_i T0 h0
          split at h
          · rename_i he
            simp only [Bool.and_eq_true] at he
            obtain ⟨⟨⟨⟨hl, hko⟩, hwf⟩, hfr⟩, hsd⟩ := he
            obtain ⟨t0, s0⟩ := ih (ξ := .none) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
            obtain ⟨hend, hΔ⟩ := exitScopeTree_sound h
            obtain ⟨hw, hn⟩ := wfTree_sound hwf
            rw [hΔ]
            exact ⟨.scopeL ⟨E, hE, hm, ht, hti, liveAtB_sound hl⟩ hxF t0 hend
              (keepOutB_sound hs s0 hko) hw hn (freshOKB_sound s0 hfr) (noSelfDepTree_sound hsd),
              supported2_exitScope s0 x⟩
          · cases h
        · cases h
      · cases h
    · cases h
  | letrec x f s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i fn hfn
      split at h
      · rename_i hc
        obtain ⟨hsrc, hx, hF, hp, hr, ho⟩ := hc
        have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
        split at h
        · rename_i E T1 hcall
          split at h
          · rename_i T0 h0
            obtain ⟨hct, hs1⟩ := hC.plain hs (fun a ha => by simp at ha) hcall
            have hs2 := supported2_setE hs1 (hD x (by simp [Stmt.vars])) E
            have hself : (T1.set x (some E)).get = setE T1.get x E := set_get_eq_upd
            obtain ⟨t0, s0⟩ := ih (ξ := ξ.under x) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) (by rwa [hself])
              (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
            rw [hself] at t0
            obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
            rw [hΔ]
            exact ⟨.letrec hsrc hx hF (fnOf_eq P _ ▸ hfn) hp hr ho hct t0 he, supported2_exitScope s0 x⟩
          · cases h
        · cases h
      · cases h
    · cases h
  | withLock a x s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i Ea hEa
      split at h
      · rename_i t ht
        split at h
        · rename_i hc
          obtain ⟨hsrc, hx, hF, hl, hr, ha, hna⟩ := hc
          have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
          split at h
          · rename_i T0 h0
            split at h
            · rename_i hlv
              have hset : (T.set x (some (lockE t))).get = setE T.get x (lockE t) := set_get_eq_upd
              have hs1 : Supported2 (T.set x (some (lockE t))).get D := by
                rw [hset]; exact supported2_setE hs (hD x (by simp [Stmt.vars])) (lockE t)
              obtain ⟨t0, s0⟩ := ih (ξ := .none) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs1 (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
              rw [hset] at t0
              obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
              rw [hΔ]
              exact ⟨.withLock hsrc hx hF hEa hl (lockPay_sound ht) t0 he hr ha
                (liveAtB_sound hlv) hna, supported2_exitScope s0 x⟩
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | withElem v i x s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i Ev hEv
      split at h
      · rename_i hc
        obtain ⟨hsrc, hx, hF, hm, hvs⟩ := hc
        have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
        split at h
        · rename_i hc2
          simp only [Bool.and_eq_true] at hc2
          obtain ⟨⟨hi, hnp⟩, hds⟩ := hc2
          split at h
          · rename_i E T1 hpop
            split at h
            · rename_i hdf
              split at h
              · rename_i TΔ1 h1
                split at h
                · rename_i T0 h0
                  split at h
                  · rename_i hnx
                    have hvD : v ∈ D := hD v (by simp [Stmt.vars])
                    have hxD : x ∈ D := hD x (by simp [Stmt.vars])
                    have hkm : (killT .replace false v T).get = kill .replace false v T.get := killT_get
                    obtain ⟨hrt, hs1⟩ := hRT (killT .replace false v T) F (.pop v) E T1
                      (by rw [hkm]; exact supported2_kill hs .replace false v)
                      (fun w hw => by simp [Rhs.vars] at hw; subst hw; exact hvD) hpop
                    rw [hkm] at hrt
                    have hset : (T1.set x (some E)).get = setE T1.get x E := set_get_eq_upd
                    obtain ⟨t1, s1⟩ := ih (ξ := (ξ.under x).give F v x) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) (by rw [hset]; exact supported2_setE hs1 hxD E)
                      (fun w hw => hD w (by simp [Stmt.vars, hw])) h1
                    rw [hset] at t1
                    obtain ⟨t2, s2⟩ := pushBT_sound (P := P) (ξ := .none) s1
                      (fun w hw => by simp [Stmt.vars] at hw; rcases hw with hw | hw <;> subst hw <;> assumption) h0
                    obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
                    rw [hΔ]
                    exact ⟨.withElem hsrc hx hF hEv hm (checkExpr2_sound hi) (noPinT_sound hnp)
                      (dtorSafeT_sound hds) hrt t1 t2 (noIdxB_sound s2 hnx) he hvs hdf,
                      supported2_exitScope s2 x⟩
                  · cases h
                · cases h
              · cases h
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | letd x f r s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i hc
      obtain ⟨hsrc, hx, hF, hna⟩ := hc
      have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
      split at h
      · rename_i E T1 hr
        split at h
        · rename_i t τ hty
          split at h
          · rename_i hc2
            simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at hc2
            obtain ⟨⟨⟨⟨hm, hst⟩, hfn⟩, hdt⟩, htk⟩ := hc2
            split at h
            · rename_i T0 h0
              obtain ⟨hrt, hs1⟩ := hRT T F r E T1 hs (fun v hv => hD v (by simp [Stmt.vars, hv])) hr
              have hlt := letdTys_sound hty
              have hset : (T1.set x (some (Entry.arm { E with ty := τ, held := E.held }))).get =
                  setE T1.get x (Entry.arm { E with ty := τ, held := E.held }) := set_get_eq_upd
              have hs2 : Supported2 (T1.set x (some (Entry.arm { E with ty := τ, held := E.held }))).get D := by
                rw [hset]; exact supported2_setE hs1 (hD x (by simp [Stmt.vars])) _
              obtain ⟨t0, s0⟩ := ih (ξ := ξ.underD x) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs2 (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
              rw [hset] at t0
              obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
              rw [hΔ]
              exact ⟨.letd hsrc hx hF hrt hm hlt hst hfn
                ⟨letdFnB_sound hdt, takeOKB_sound htk⟩
                (HeldUp.refl T1.get E) t0 he hna, supported2_exitScope s0 x⟩
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | scopeD x f s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i E hE
      split at h
      · rename_i t ht
        split at h
        · rename_i hc
          simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at hc
          obtain ⟨⟨⟨⟨⟨hm, hfn⟩, hdt⟩, hst⟩, hxF⟩, hds⟩ := hc
          split at h
          · rename_i T0 h0
            split at h
            · rename_i he
              simp only [Bool.and_eq_true] at he
              obtain ⟨⟨⟨⟨hko, hwf⟩, hvd⟩, hfr⟩, hsd⟩ := he
              obtain ⟨t0, s0⟩ := ih (ξ := ξ.underD x) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
              obtain ⟨hend, hΔ⟩ := exitScopeTree_sound h
              obtain ⟨hw, hn⟩ := wfTree_sound hwf
              have hty := scopeDTy_sound ht
              rw [hΔ]
              exact ⟨.scopeD ⟨E, t, hE, hm, hty, hfn, dropFnOKB_sound hdt, hst⟩ hxF t0
                hend (keepOutB_sound hs s0 hko) hw hn (viewDbindB_sound hvd)
                (dSelfB_sound hE hds) (freshOKB_sound s0 hfr) (noSelfDepTree_sound hsd), supported2_exitScope s0 x⟩
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | takeB x i y s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i Ex hEx
      split at h
      · rename_i t ht
        split at h
        · rename_i hc
          obtain ⟨hsrc, hy, hyF, hm, hl, hv, hxF, hdt⟩ := hc
          have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
          split at h
          · rename_i hc2
            simp only [Bool.and_eq_true] at hc2
            split at h
            · rename_i T0 h0
              have hxD : x ∈ D := hD x (by simp [Stmt.vars])
              have hyD : y ∈ D := hD y (by simp [Stmt.vars])
              have hs1 := supported2_setE (supported2_setE (supported2_killThru hs (.trunc i) Ex.ty Ex.path) hxD Ex) hyD (compE Ex t)
              have hself : (tblOf D (setE (setE (killThru (.trunc i) Ex.ty Ex.path T.get) x Ex) y (compE Ex t))).get =
                  setE (setE (killThru (.trunc i) Ex.ty Ex.path T.get) x Ex) y (compE Ex t) := ctxOfTbl_self hs1
              obtain ⟨t0, s0⟩ := ih (ξ := ξ.under y) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) (by rwa [hself])
                (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
              rw [hself] at t0
              obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
              rw [hΔ]
              exact ⟨.takeB hsrc hy hyF hEx hm hl (vecElem2_some ht) hv hxF (checkExpr2_sound hc2.1)
                (thruOKRB_sound hc2.2) hdt t0 he, supported2_exitScope s0 y⟩
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | edit b x op =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i TΔ0 h0
      simp only [Option.some.injEq] at h; subst h
      exact editBB_sound hs hD h0
    · exact editBVB_sound hs hD h
  | callc x c j σ zs k ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i Ec hEc
      split at h
      · rename_i ms q hms
        split at h
        · rename_i sig hsig
          split at h
          · rename_i hc
            obtain ⟨hsrc, hx, hF, hj, hhd, hout, hdk⟩ := hc
            have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
            split at h
            · rename_i hap0
              simp only [Bool.and_eq_true] at hap0
              obtain ⟨hap, hnrB⟩ := hap0
              split at h
              · rename_i E T1 hcall
                split at h
                · rename_i T0 h0
                  obtain ⟨hct, hs1⟩ := hC.plain hs
                    (fun a ha => hD a (by simp [Stmt.vars] at ha ⊢; rcases ha with ha | ha <;> simp [ha])) hcall
                  have hself : (T1.set x (some (recvRes c Ec E))).get = setE T1.get x (recvRes c Ec E) :=
                    set_get_eq_upd
                  have hs2 : Supported2 (T1.set x (some (recvRes c Ec E))).get D := by
                    rw [hself]; exact supported2_setE hs1 (hD x (by simp [Stmt.vars])) (recvRes c Ec E)
                  obtain ⟨t0, s0⟩ := ih (ξ := ξ.under x) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) (settleT_supported hs2 _)
                    (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
                  have t1 := stmtT_settleT _ t0
                  rw [hself] at t1
                  obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
                  rw [hΔ]
                  exact ⟨.callc hsrc hx hF hEc (fnTysOf_some hms) hj (fnOf_eq P _ ▸ hsig) hhd hout hct (recvApartB_sound hap)
                    t1 he hdk (noReplB_sound hnrB), supported2_exitScope s0 x⟩
                · cases h
              · cases h
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | callcE x c j zs k ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i Ec hEc
      split at h
      · rename_i ms q hms
        split at h
        · rename_i σ hj
          split at h
          · rename_i sig hsig
            split at h
            · rename_i hc
              obtain ⟨hsrc, hx, hF, hle, hrh, hoh, hdk⟩ := hc
              have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
              split at h
              · rename_i hc2
                simp only [Bool.and_eq_true, Bool.or_eq_true] at hc2
                obtain ⟨⟨⟨⟨⟨⟨hq, hcd⟩, hnp⟩, hds⟩, hnt⟩, hnrB⟩, hofc⟩ := hc2
                split at h
                · rename_i b0 harg
                  split at h
                  · rename_i E T1 hcall
                    split at h
                    · rename_i T0 h0
                      have hcD : c ∈ D := hD c (by simp [Stmt.vars])
                      have hxD : x ∈ D := hD x (by simp [Stmt.vars])
                      have hk : (killT .replace false c T).get = kill .replace false c T.get := killT_get
                      obtain ⟨hct, hs1⟩ := hC.plain (by rw [hk]; exact supported2_kill hs .replace false c)
                        (fun a ha => hD a (by simp [Stmt.vars] at ha ⊢; rcases ha with ha | ha <;> simp [ha])) hcall
                      rw [hk] at hct
                      have hself : (killT .replace false c (T1.set x (some E))).get =
                          kill .replace false c (setE T1.get x E) := by
                        rw [killT_get, set_get_eq_upd]; rfl
                      have hs2 : Supported2 (killT .replace false c (T1.set x (some E))).get D := by
                        rw [hself]; exact supported2_kill (supported2_setE hs1 hxD E) .replace false c
                      obtain ⟨t0, s0⟩ := ih (ξ := ξ.under x) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) (settleT_supported hs2 _)
                        (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
                      have t0 := stmtT_settleT _ t0
                      rw [hself] at t0
                      obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
                      have hq' : Cross.send.Le q ∨ q.drops = true := by
                        rcases hq with hq | hq
                        · exact Or.inl (sendLeB_sound hq)
                        · exact Or.inr hq
                      rw [hΔ]
                      exact ⟨.callcE (b := b0) hsrc hx hF hEc (fnTysOf_some hms) (canDoB2_sound hcd) hq' hj
                        (fnOf_eq P _ ▸ hsig)
                        (callcEArgB_sound harg) hle hrh hoh (noPinT_sound hnp) (dtorSafeT_sound hds) hct t0
                        he (noThruB_sound hnt) hdk (by have := noReplB_sound hnrB; rwa [hk] at this)
                        (ownFreeB_sound hofc),
                        supported2_exitScope s0 x⟩
                    · cases h
                  · cases h
                · cases h
              · cases h
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | scope x s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i E hE
      split at h
      · rename_i hc
        simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
        split at h
        · rename_i T0 h0
          obtain ⟨t0, s0⟩ := ih (ξ := ξ.under x) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
          obtain ⟨he, hΔ⟩ := exitScopeTree_sound h
          rw [hΔ]
          exact ⟨.scope ⟨E, hE, hc.1⟩ hc.2 t0 he, supported2_exitScope s0 x⟩
        · cases h
      · cases h
    · cases h
  | block s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    obtain ⟨t0, s0⟩ := ih (ξ := ξ.blk TΔ.get) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) h
    exact ⟨.block t0, s0⟩
  | loop s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc] at h
    split at h
    · rename_i hsrc
      have hsrc := chkSrc hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
      split at h
      · rename_i T0 h0
        split at h
        · rename_i hc
          simp only [Bool.and_eq_true] at hc
          simp only [Option.some.injEq] at h; subst h
          obtain ⟨t0, _⟩ := ih (ξ := ξ) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) hs (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
          have heq := CtxT.eq_sound hc.1
          rw [heq] at t0
          obtain ⟨p1, p2, p3, p4, p5, p6, p7, p8⟩ := panicToB_prem hs hs hc.2
          exact ⟨.loop hsrc t0 p1 p2 p3 p4 p5 p6 p7 p8, hs⟩
        · cases h
      · cases h
    · cases h
  | unpair y x z s ih =>
    intro ξ T F TΔ hck hs hD h
    simp only [checkStmt2Tc, forceT_eq] at h
    split at h
    · rename_i E hE
      split at h
      · rename_i a b hp
        split at h
        · rename_i hc
          simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.or_eq_true, Bool.not_eq_true'] at hc
          obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨hsrc, hl⟩, hcd⟩, hyF⟩, hx⟩, hz⟩, hxz⟩, hxF⟩, hzF⟩, hp1⟩, hd1⟩, hdx⟩, hdz⟩, hofy⟩ := hc
          have hsrc := chkSrc' hsrc (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2))
          split at h
          · rename_i T0 h0
            split at h
            · rename_i T1 he1
              have hyD : y ∈ D := hD y (by simp [Stmt.vars])
              have hxD : x ∈ D := hD x (by simp [Stmt.vars])
              have hzD : z ∈ D := hD z (by simp [Stmt.vars])
              have hs1 := supported2_setE (supported2_setE (supported2_setE (supported2_kill hs .replace false y) hyD
                { E with live := false, dtor := false }) hxD ((Rhs.var y).bindE x (compE E a))) hzD ((Rhs.var y).bindE z (compE E b))
              have hself : ((((killT .replace false y T).set y (some { E with live := false, dtor := false })).set
                  x (some ((Rhs.var y).bindE x (compE E a)))).set z (some ((Rhs.var y).bindE z (compE E b)))).get =
                  setE (setE (setE (kill .replace false y T.get) y { E with live := false, dtor := false })
                    x ((Rhs.var y).bindE x (compE E a))) z ((Rhs.var y).bindE z (compE E b)) := by
                rw [set_get_eq_upd, set_get_eq_upd, set_get_eq_upd, killT_get]; rfl
              obtain ⟨t0, s0⟩ := ih (ξ := (ξ.under x).under z) (srcInh hck (fun h => by simp [Stmt.src] at h <;> first | exact h | exact h.1 | exact h.2)) (by rwa [hself])
                (fun v hv => hD v (by simp [Stmt.vars, hv])) h0
              rw [hself] at t0
              obtain ⟨hez, hT1⟩ := exitScopeTree_sound he1
              obtain ⟨hex, hΔ⟩ := exitScopeTree_sound h
              rw [hT1] at hex hΔ
              rw [hΔ]
              refine ⟨.unpair hsrc hE hl (canDoB2_sound hcd) (unpairTyB_some hp) hyF hx hz hxz hxF hzF t0
                (noPinT_sound hp1) (dtorSafeT_sound hd1) hez hex (fun hh => ?_) (fun hh => ?_) (ownFreeB_sound hofy),
                supported2_exitScope (supported2_exitScope s0 z) x⟩
              · rcases hdx with h0 | h0
                · rw [hh] at h0; cases h0
                · exact h0
              · rcases hdz with h0 | h0
                · rw [hh] at h0; cases h0
                · exact h0
            · cases h
          · cases h
        · cases h
      · cases h
    · cases h
  | _ => intro ξ T F TΔ hck hs hD h; simp [checkStmt2Tc] at h


theorem checkStmt2T_sound {P : Prog} {RT : RhsTreeDec} {C : CallDec} {D : List Var} (hRT : RT.OK D) (hC : C.OK P D)
    {s : Stmt} {ξ : Exits} {T : CtxT Entry} {F : List Var} {TΔ : CtxT Entry}
    (hs : Supported2 T.get D) (hD : ∀ v ∈ s.vars, v ∈ D) (h : checkStmt2T P RT C D T F s = some TΔ) :
    StmtT P ξ T.get F s TΔ.get ∧ Supported2 TΔ.get D :=
  checkStmt2Tc_sound hRT hC (by cases hb : s.src <;> simp) hs hD h

theorem checkStmt2_sound {P : Prog} {R : RhsDec} {C : CallDec} {D : List Var} (hR : R.OK D) (hC : C.OK P D) :
    ∀ {s : Stmt} {ξ : Exits} {Γ : Ctx} {F : List Var} {Δ : Ctx},
    Supported2 Γ D → (∀ v ∈ s.vars, v ∈ D) → checkStmt2 P R C D Γ F s = some Δ →
      StmtT P ξ Γ F s Δ ∧ Supported2 Δ D := by
  intro s ξ Γ F Δ hs hD h
  unfold checkStmt2 at h
  cases ht : checkStmt2T P (rhsTreeOf D R) C D (tblOf D Γ) F s with
  | none => rw [ht] at h; cases h
  | some TΔ =>
    rw [ht] at h; simp only [Option.map_some, Option.some.injEq] at h; subst h
    have hself : (tblOf D Γ).get = Γ := ctxOfTbl_self hs
    obtain ⟨h1, h2⟩ := checkStmt2T_sound (rhsTreeOf_OK hR) hC (by rwa [hself]) hD ht
    rw [hself] at h1
    exact ⟨h1, h2⟩

end C

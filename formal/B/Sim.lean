module

public import A2.Syntax
public import A2.Semantics
public import B.Vec

@[expose] public section

/-!
# B10: what "the model refines the A2 form" says (AGORA-1072)

A row of `B.summaryTable` that is `proved` holds a `B.Refines`: from related
states, the model's run of the library code succeeds, the A2 statement the
translation writes for the call runs, and the two results are related.  This
file has the pieces every such statement uses.

* `B.Run`: one or more of an A2 statement's own steps.
* `B.Refines`: the statement's shape.
* `B.Sim`: how a heap of the model and an A2 store are related.  The two do
  not have the same addresses.  A2 gives a `Vec` two addresses when it is
  made (its control block and its buffer); the runtime's control block is a
  value, not a heap block, and it allocates the buffer at the first push.
  So the relation is a partial map `ψ` from A2's addresses to the model's
  blocks: where it is defined the two are live together, no two addresses
  share a block, and every live block of the model stands for an address.
  The last is what carries A2's leak freedom over (`Sim.no_leak`): when
  every A2 address is freed, no block of the model is live.
* `B.VRel`: a `Vec`'s control block in the model stands for an A2 node.  Its
  data pointer is `ψ` of the node's buffer address: null exactly while the
  buffer address has no block yet.
-/

namespace B

open A1 (upd)

/-- One or more of a statement's own steps (no sweep between them: a library
    call's form runs inside one thread's step sequence). -/
inductive Run (P : A2.Prog) : A2.Mem → A2.Stmt → A2.Res → Prop
  | one {m : A2.Mem} {s : A2.Stmt} {r : A2.Res} : A2.Step P m s r → Run P m s r
  | more {m m' : A2.Mem} {s s' : A2.Stmt} {r : A2.Res} :
      A2.Step P m s (.ok m' s') → Run P m' s' r → Run P m s r

namespace Run

variable {P : A2.Prog}

/-- A run that ends at a statement, then a run from there. -/
theorem trans {m m' : A2.Mem} {s s' : A2.Stmt} {r : A2.Res}
    (h1 : Run P m s (.ok m' s')) (h2 : Run P m' s' r) : Run P m s r := by
  generalize hr : A2.Res.ok m' s' = r1 at h1
  induction h1 with
  | one hs => subst hr; exact .more hs h2
  | more hs _ ih => exact .more hs (ih hr)

/-- A run of a sequence's first statement is the sequence's. -/
theorem seqL {m m' : A2.Mem} {s s' b : A2.Stmt}
    (h : Run P m s (.ok m' s')) : Run P m (.seq s b) (.ok m' (.seq s' b)) := by
  generalize hr : A2.Res.ok m' s' = r1 at h
  induction h with
  | one hs => subst hr; exact .one (.seqL hs)
  | more hs _ ih => exact .more (.seqL hs) (ih hr)

/-- A run of a scope's body is the scope's. -/
theorem scopeIn {m m' : A2.Mem} {x : A2.Var} {s s' : A2.Stmt}
    (h : Run P m s (.ok m' s')) : Run P m (.scope x s) (.ok m' (.scope x s')) := by
  generalize hr : A2.Res.ok m' s' = r1 at h
  induction h with
  | one hs => subst hr; exact .one (.scopeIn hs)
  | more hs _ ih => exact .more (.scopeIn hs) (ih hr)

end Run

/-- The model of a library operation refines the A2 form of a call to it.

    `form a` is the A2 statement the translation writes for a call with the
    operands `a`.  `op a s` is the model's run of the library's code from
    the model's state `s`: `none` when the code would do something the heap
    refuses (a read or write outside a live block, a free of a dead one).
    `Pre` says which A2 stores and model states are related before the
    call, `Post` what holds of the two results.

    The statement: from related states the code does not go wrong, the A2
    form runs (one step or more), and the results are related.  What `Pre`
    asks and `Post` gives is each row's own, and is where to read what the
    row says: this structure fixes only that the row's theorem is about the
    row's own form and about A2's step. -/
structure Refines {A S R : Type} (form : A → A2.Stmt) (Pre : A → A2.Mem → S → Prop)
    (op : A → S → Option R) (Post : A → A2.Mem → S → R → A2.Res → Prop) : Prop where
  run : ∀ (P : A2.Prog) (a : A) (m : A2.Mem) (s : S), Pre a m s →
    ∃ r res, op a s = some r ∧ Run P m (form a) res ∧ Post a m s r res

/-- A model heap stands for an A2 allocation map (`alloc`, with the next
    fresh address `nid`) under `ψ`, the block that stands for an address. -/
structure Sim {α : Type} (ψ : Nat → Option Nat) (alloc : Nat → Bool) (nid : Nat) (h : Heap α) :
    Prop where
  /-- no two addresses share a block -/
  inj : ∀ a a' b, ψ a = some b → ψ a' = some b → a = a'
  /-- an address and its block are live together -/
  live : ∀ a b, ψ a = some b → alloc a = h.live b
  /-- every live block stands for an address -/
  onto : ∀ b, h.live b = true → ∃ a, ψ a = some b
  /-- addresses and blocks in use are below the next fresh ones -/
  low : ∀ a b, ψ a = some b → a < nid ∧ b < h.nid
  /-- a live address is below the next fresh one -/
  below : ∀ a, alloc a = true → a < nid

namespace Sim

variable {α : Type} {ψ : Nat → Option Nat} {alloc : Nat → Bool} {nid : Nat} {h : Heap α}

/-- No block at or past the heap's next fresh id is live. -/
theorem wf (hs : Sim ψ alloc nid h) : h.WF := by
  intro b hb
  cases hl : h.live b with
  | false => rfl
  | true =>
    obtain ⟨a, ha⟩ := hs.onto b hl
    have := (hs.low a b ha).2
    omega

/-- A2's leak freedom carries over: when every address is freed, no block
    of the model is live. -/
theorem no_leak (hs : Sim ψ alloc nid h) (hf : ∀ a, alloc a = false) : ∀ b, h.live b = false := by
  intro b
  cases hl : h.live b with
  | false => rfl
  | true =>
    obtain ⟨a, ha⟩ := hs.onto b hl
    have := hs.live a b ha
    rw [hf a, hl] at this
    cases this

/-- The empty heap stands for the empty map. -/
theorem empty (cell : Nat → Nat → Option α) (size : Nat → Nat) :
    Sim (fun _ => none) (fun _ => false) 0 (⟨fun _ => false, size, cell, 0⟩ : Heap α) :=
  ⟨fun _ _ _ e => (nomatch e), fun _ _ e => (nomatch e), fun _ e => (nomatch e),
   fun _ _ e => (nomatch e), fun _ e => (nomatch e)⟩

/-- A2 allocates fresh addresses the model has no block for (a `Vec`'s
    control block; its buffer before the first push). -/
theorem allocA (hs : Sim ψ alloc nid h) {alloc' : Nat → Bool} {nid' : Nat} (hn : nid ≤ nid')
    (hold : ∀ a, a < nid → alloc' a = alloc a) (hnew : ∀ a, alloc' a = true → a < nid') :
    Sim ψ alloc' nid' h :=
  ⟨hs.inj, fun a b e => by rw [hold a (hs.low a b e).1]; exact hs.live a b e, hs.onto,
   fun a b e => ⟨Nat.lt_of_lt_of_le (hs.low a b e).1 hn, (hs.low a b e).2⟩, hnew⟩

/-- `ψ` has nothing at or past the next fresh address. -/
theorem fresh (hs : Sim ψ alloc nid h) {a : Nat} (ha : nid ≤ a) : ψ a = none := by
  cases e : ψ a with
  | none => rfl
  | some b => have := (hs.low a b e).1; omega

/-- The model allocates a block for a live address that had none (a `Vec`'s
    first push; a string's buffer). -/
theorem allocB (hs : Sim ψ alloc nid h) {d : Nat} (hd : alloc d = true) (hpsi : ψ d = none)
    {h' : Heap α} (hl : h'.live = upd h.live h.nid true) (hn : h'.nid = h.nid + 1) :
    Sim (upd ψ d (some h.nid)) alloc nid h' := by
  refine ⟨?_, ?_, ?_, ?_, hs.below⟩
  · intro a a' b e e'
    simp only [upd] at e e'
    by_cases ha : a = d <;> by_cases ha' : a' = d
    · rw [ha, ha']
    · rw [ite_eq_left ha] at e; rw [ite_eq_right ha'] at e'
      injection e with e; subst e
      have := (hs.low a' _ e').2; omega
    · rw [ite_eq_right ha] at e; rw [ite_eq_left ha'] at e'
      injection e' with e'; subst e'
      have := (hs.low a _ e).2; omega
    · rw [ite_eq_right ha] at e; rw [ite_eq_right ha'] at e'
      exact hs.inj a a' b e e'
  · intro a b e
    simp only [upd] at e
    by_cases ha : a = d
    · rw [ite_eq_left ha] at e; injection e with e; subst e
      rw [ha, hd, hl]; simp [upd]
    · rw [ite_eq_right ha] at e
      have hb := (hs.low a b e).2
      rw [hl, hs.live a b e]
      simp only [upd]
      rw [ite_eq_right (show ¬ b = h.nid by omega)]
  · intro b hb
    rw [hl] at hb
    simp only [upd] at hb
    by_cases hbn : b = h.nid
    · exact ⟨d, by simp [upd, hbn]⟩
    · rw [ite_eq_right hbn] at hb
      obtain ⟨a, ha⟩ := hs.onto b hb
      refine ⟨a, ?_⟩
      have had : a ≠ d := fun e => by rw [e, hpsi] at ha; cases ha
      simp only [upd]; rw [ite_eq_right had]; exact ha
  · intro a b e
    simp only [upd] at e
    by_cases ha : a = d
    · rw [ite_eq_left ha] at e; injection e with e; subst e
      exact ⟨ha ▸ hs.below d hd, by omega⟩
    · rw [ite_eq_right ha] at e
      have := hs.low a b e
      exact ⟨this.1, by omega⟩

/-- Both sides reallocate: the address `d` and its block `b` end, a fresh
    address and a fresh block begin (`A2.Step.pushRealloc`, `Heap.realloc`). -/
theorem realloc (hs : Sim ψ alloc nid h) {d b : Nat} (hpsi : ψ d = some b)
    {h' : Heap α} (hl : h'.live = upd (upd h.live b false) h.nid true) (hn : h'.nid = h.nid + 1) :
    Sim (upd ψ nid (some h.nid)) (upd (upd alloc d false) nid true) (nid + 1) h' := by
  have hlow := hs.low d b hpsi
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · intro a a' b0 e e'
    simp only [upd] at e e'
    by_cases ha : a = nid <;> by_cases ha' : a' = nid
    · rw [ha, ha']
    · rw [ite_eq_left ha] at e; rw [ite_eq_right ha'] at e'
      injection e with e; subst e
      have := (hs.low a' _ e').2; omega
    · rw [ite_eq_right ha] at e; rw [ite_eq_left ha'] at e'
      injection e' with e'; subst e'
      have := (hs.low a _ e).2; omega
    · rw [ite_eq_right ha] at e; rw [ite_eq_right ha'] at e'
      exact hs.inj a a' b0 e e'
  · intro a b0 e
    simp only [upd] at e
    by_cases ha : a = nid
    · rw [ite_eq_left ha] at e; injection e with e; subst e
      rw [hl, ha]; simp [upd]
    · rw [ite_eq_right ha] at e
      have hb0 := (hs.low a b0 e).2
      rw [hl]
      simp only [upd]
      rw [ite_eq_right ha, ite_eq_right (show ¬ b0 = h.nid by omega)]
      by_cases had : a = d
      · have : b0 = b := by rw [had, hpsi] at e; injection e with e; exact e.symm
        rw [ite_eq_left had, ite_eq_left this]
      · have : b0 ≠ b := fun eb => had (hs.inj a d b0 e (eb ▸ hpsi))
        rw [ite_eq_right had, ite_eq_right this]
        exact hs.live a b0 e
  · intro b0 hb
    rw [hl] at hb
    simp only [upd] at hb
    by_cases hbn : b0 = h.nid
    · exact ⟨nid, by simp [upd, hbn]⟩
    · rw [ite_eq_right hbn] at hb
      by_cases hbb : b0 = b
      · rw [ite_eq_left hbb] at hb; cases hb
      · rw [ite_eq_right hbb] at hb
        obtain ⟨a, ha⟩ := hs.onto b0 hb
        refine ⟨a, ?_⟩
        have := (hs.low a b0 ha).1
        simp only [upd]; rw [ite_eq_right (show ¬ a = nid by omega)]; exact ha
  · intro a b0 e
    simp only [upd] at e
    by_cases ha : a = nid
    · rw [ite_eq_left ha] at e; injection e with e; subst e
      exact ⟨by omega, by omega⟩
    · rw [ite_eq_right ha] at e
      have := hs.low a b0 e
      exact ⟨by omega, by omega⟩
  · intro a ha
    simp only [upd] at ha
    by_cases han : a = nid
    · omega
    · rw [ite_eq_right han] at ha
      by_cases had : a = d
      · rw [ite_eq_left had] at ha; cases ha
      · rw [ite_eq_right had] at ha
        have := hs.below a ha; omega

/-- The model frees a block whose address stays live in A2 (a `Vec` shrunk
    to no buffer keeps its buffer address): the address has no block
    afterwards. -/
theorem unmap (hs : Sim ψ alloc nid h) {d b : Nat} (hpsi : ψ d = some b)
    {h' : Heap α} (hl : h'.live = upd h.live b false) (hn : h'.nid = h.nid) :
    Sim (upd ψ d none) alloc nid h' := by
  refine ⟨?_, ?_, ?_, ?_, hs.below⟩
  · intro a a' b0 e e'
    simp only [upd] at e e'
    by_cases ha : a = d
    · rw [ite_eq_left ha] at e; cases e
    · by_cases ha' : a' = d
      · rw [ite_eq_left ha'] at e'; cases e'
      · rw [ite_eq_right ha] at e; rw [ite_eq_right ha'] at e'
        exact hs.inj a a' b0 e e'
  · intro a b0 e
    simp only [upd] at e
    by_cases ha : a = d
    · rw [ite_eq_left ha] at e; cases e
    · rw [ite_eq_right ha] at e
      have hb : b0 ≠ b := fun eb => ha (hs.inj a d b0 e (eb ▸ hpsi))
      rw [hl]; simp only [upd]; rw [ite_eq_right hb]
      exact hs.live a b0 e
  · intro b0 hb0
    rw [hl] at hb0
    simp only [upd] at hb0
    by_cases hb : b0 = b
    · rw [ite_eq_left hb] at hb0; cases hb0
    · rw [ite_eq_right hb] at hb0
      obtain ⟨a, ha⟩ := hs.onto b0 hb0
      have had : a ≠ d := fun e => hb (by rw [e, hpsi] at ha; injection ha with ha; exact ha.symm)
      exact ⟨a, by simp only [upd]; rw [ite_eq_right had]; exact ha⟩
  · intro a b0 e
    simp only [upd] at e
    by_cases ha : a = d
    · rw [ite_eq_left ha] at e; cases e
    · rw [ite_eq_right ha] at e
      have := hs.low a b0 e
      exact ⟨this.1, by rw [hn]; exact this.2⟩

/-- The relation reads a heap's liveness and next id only. -/
theorem congr {β : Type} (hs : Sim ψ alloc nid h) {h' : Heap β} (hl : h'.live = h.live)
    (hn : h'.nid = h.nid) : Sim ψ alloc nid h' :=
  ⟨hs.inj, fun a b e => by rw [hl]; exact hs.live a b e, fun b hb => hs.onto b (hl ▸ hb),
   fun a b e => ⟨(hs.low a b e).1, by rw [hn]; exact (hs.low a b e).2⟩, hs.below⟩

/-- A2 frees an address that has no block. -/
theorem freeA (hs : Sim ψ alloc nid h) {a : Nat} (hpsi : ψ a = none) :
    Sim ψ (upd alloc a false) nid h := by
  refine ⟨hs.inj, ?_, hs.onto, hs.low, ?_⟩
  · intro a0 b e0
    have : a0 ≠ a := fun ea => by rw [ea, hpsi] at e0; cases e0
    simp only [upd]; rw [ite_eq_right this]; exact hs.live a0 b e0
  · intro a0 h0
    simp only [upd] at h0
    by_cases ea : a0 = a
    · rw [ite_eq_left ea] at h0; cases h0
    · rw [ite_eq_right ea] at h0; exact hs.below a0 h0

/-- Both sides free: the address and its block end. -/
theorem freeB {β : Type} (hs : Sim ψ alloc nid h) {a b : Nat} (hpsi : ψ a = some b)
    {h' : Heap β} (hl : h'.live = upd h.live b false) (hn : h'.nid = h.nid) :
    Sim ψ (upd alloc a false) nid h' := by
  refine ⟨hs.inj, ?_, ?_, fun a0 b0 e => ⟨(hs.low a0 b0 e).1, by rw [hn]; exact (hs.low a0 b0 e).2⟩, ?_⟩
  · intro a0 b0 e0
    rw [hl]
    simp only [upd]
    by_cases ea : a0 = a
    · have : b0 = b := by rw [ea, hpsi] at e0; injection e0 with e0; exact e0.symm
      rw [ite_eq_left ea, ite_eq_left this]
    · have : b0 ≠ b := fun eb => ea (hs.inj a0 a b0 e0 (eb ▸ hpsi))
      rw [ite_eq_right ea, ite_eq_right this]; exact hs.live a0 b0 e0
  · intro b0 hb0
    rw [hl] at hb0
    simp only [upd] at hb0
    by_cases eb : b0 = b
    · rw [ite_eq_left eb] at hb0; cases hb0
    · rw [ite_eq_right eb] at hb0; exact hs.onto b0 hb0
  · intro a0 h0
    simp only [upd] at h0
    by_cases ea : a0 = a
    · rw [ite_eq_left ea] at h0; cases h0
    · rw [ite_eq_right ea] at h0; exact hs.below a0 h0

end Sim

/-- The block that stands for an address is freed with it, when it has one
    (`none` when that block is not live: a double free). -/
def Heap.freeAt {α : Type} (ψ : Nat → Option Nat) (h : Heap α) (a : Nat) : Option (Heap α) :=
  match ψ a with
  | none => some h
  | some b => h.free b

/-- A2 frees a live address: the model frees its block, when it has one, and
    the two stay related. -/
theorem Sim.freeAt {α : Type} {ψ : Nat → Option Nat} {alloc : Nat → Bool} {nid : Nat} {h : Heap α}
    (hs : Sim ψ alloc nid h) {a : Nat} (ha : alloc a = true) :
    ∃ h', h.freeAt ψ a = some h' ∧ Sim ψ (upd alloc a false) nid h' ∧
      h'.cell = h.cell ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
      ∀ b, ψ a ≠ some b → h'.live b = h.live b := by
  cases e : ψ a with
  | none =>
    refine ⟨h, by simp [Heap.freeAt, e], ?_, rfl, rfl, rfl, fun _ _ => rfl⟩
    refine ⟨hs.inj, ?_, hs.onto, hs.low, ?_⟩
    · intro a0 b e0
      have : a0 ≠ a := fun ea => by rw [ea, e] at e0; cases e0
      simp only [upd]; rw [ite_eq_right this]; exact hs.live a0 b e0
    · intro a0 h0
      simp only [upd] at h0
      by_cases ea : a0 = a
      · rw [ite_eq_left ea] at h0; cases h0
      · rw [ite_eq_right ea] at h0; exact hs.below a0 h0
  | some b =>
    have hlb : h.live b = true := by rw [← hs.live a b e]; exact ha
    refine ⟨{ h with live := upd h.live b false }, by simp [Heap.freeAt, e, Heap.free, hlb], ?_,
      rfl, rfl, rfl, ?_⟩
    · refine ⟨hs.inj, ?_, ?_, hs.low, ?_⟩
      · intro a0 b0 e0
        show upd alloc a false a0 = upd h.live b false b0
        simp only [upd]
        by_cases ea : a0 = a
        · have : b0 = b := by rw [ea, e] at e0; injection e0 with e0; exact e0.symm
          rw [ite_eq_left ea, ite_eq_left this]
        · have : b0 ≠ b := fun eb => ea (hs.inj a0 a b0 e0 (eb ▸ e))
          rw [ite_eq_right ea, ite_eq_right this]; exact hs.live a0 b0 e0
      · intro b0 hb0
        have hb0' : upd h.live b false b0 = true := hb0
        simp only [upd] at hb0'
        by_cases eb : b0 = b
        · rw [ite_eq_left eb] at hb0'; cases hb0'
        · rw [ite_eq_right eb] at hb0'; exact hs.onto b0 hb0'
      · intro a0 h0
        simp only [upd] at h0
        by_cases ea : a0 = a
        · rw [ite_eq_left ea] at h0; cases h0
        · rw [ite_eq_right ea] at h0; exact hs.below a0 h0
    · intro b0 hb0
      have : b0 ≠ b := fun eb => hb0 (by rw [eb])
      show upd h.live b false b0 = h.live b0
      simp only [upd]; rw [ite_eq_right this]

/-- A `Vec`'s control block `rv` on the model's heap stands for the A2 node
    with control address `c`, buffer address `d` and elements `es`: it
    represents the list, its data pointer is the block of `d` (null while
    `d` has none), and the control address has no block (the runtime's
    control block is a value). -/
def VRel {α : Type} (ψ : Nat → Option Nat) (h : Heap α) (rv : RVec) (c d : Nat) (es : List α) : Prop :=
  Rep h rv es ∧ rv.data = ψ d ∧ ψ c = none ∧ c ≠ d

/-- A heap without the blocks in `st`: the model's static storage (a
    literal's bytes), which the code reads and never frees and which stands
    for no A2 address.  The relation `Sim` is stated of the heap without
    them. -/
def Heap.mask {α : Type} (st : Nat → Bool) (h : Heap α) : Heap α :=
  { h with live := fun b => h.live b && !st b }

end B

module

public import A2.Syntax
public import A2.Semantics
public import B.Vec
public import B.Sim
public import B.String
public import B.Rc
public import B.Arc
public import B.Channel
public import B.Size
public import B.StrRt
public import B.StrCmp
public import B.RtOut
public import B.StrToInt

@[expose] public section

/-!
# B10: Library-boundary summary refinements (AGORA-1014 / certify M3)

Every standard-library function that `nurl-cert`'s translator (`tolean.nu`)
and kernel elaborator (`C.Elab`) turn into an A2/A3 construct is a trust
boundary of a certificate.

This file:
1. States and proves, for each of the 22 modeled standard-library
   operations, that its Phase B operational model (`B.Vec`, `B.String`,
   `B.Rc`, `B.Channel`) refines the A2 form of a call (AGORA-1072):
   * a refinement is a `B.Refines` (`B/Sim.lean`): from related states the
     model's run of the code does not go wrong, the A2 form of the row
     runs (`A2.Step`), and the results are related.  All 22 rows are
     `proved`: the nine `Vec` operations (`vec_reserve__` and
     `vec_shrink_to_fit__` over the several steps their form runs), the two
     on a view (`slice_from_vec__`, `slice_len__`), the five `String`
     operations, and the six channel operations (`chan_new__` and
     `Channel_share__`, the counted block and a share of it; `chan_send__`,
     `chan_recv__`, `chan_try_recv__`, `chan_close__` under the lock).  A
     `proved` row holds its refinement (`Backing`): the table does not
     typecheck without one.
   * The model's heap and A2's allocation map do not have the same
     addresses.  A2 gives a `Vec` its control and buffer addresses when it
     is made; the runtime allocates the control block then (`vec_new`: 24
     bytes) and the buffer at the first push; and Phase B's model has the
     control block as a value (`B.RVec`), so its heap holds the buffers
     only.  They are related by a map from A2's addresses to the model's
     blocks, `B.Sim`, under which A2's leak freedom is the model's
     (`B.Sim.no_leak`): of the buffers and a channel's block, not of the
     control block, whose allocation and release are not in the model.  A
     string's source may be static storage (a literal's bytes), which
     stands for no address: the relation is stated of the heap without it
     (`Heap.mask`).
   * What a refinement does not say.  It is of one call: nothing composes
     it with the program's own steps, and the drop of elements a row hands
     back or releases is modelled by imitation of A2's `Frees`
     (`dropVals`; the drop glue's own correctness is Phase D's).  That the
     row's form is the one the translation writes is the translator's
     (`C.Elab`: the forms here were read off it, the changes through a
     borrow with their binding and scope end, `editForm`).  A form is the
     call's own statement: what the translation writes around it is not in
     it (the read of a text operand that is no literal, before
     `string_from` and after `string_push_str`; the statements that build
     `chan_new__`'s operand).  `seqS a rest` is the translation's own
     (`C.Elab.seqS`): the statement `a` alone when nothing follows, the
     sequence otherwise, and a refinement covers both.
     A refinement is of a call that returns: the models count in natural
     numbers, and `vec_reserve`'s panic when the count it is asked for
     does not fit (`alloc_count_add`, `alloc_size`) is in neither the
     model nor the A2 form.  The growth of a push or an append has no such
     check and no panic (`__vec_grow_to`: its count is of elements that
     exist).
     And A2 does not hold a `String`'s bytes: its node is a list of
     numbers that stands for no content, so `string_len`'s refinement does
     not relate the number A2 binds to the model's length, nor
     `string_data`'s the length of A2's view to the bytes' (a number of
     A2's is not the program's: `enc-numbers`).
   * A row with a model and no refinement is `model`, and a certificate
     that uses it lists it in its claims' premises: no row is today.  (A
     row with no model is `assumed`: the 24 runtime and OS primitives.)  The statements the rows had
     before, which keep the allocation map in step with an A2 store of the
     same addresses (`Agree2`), stay where a refinement's proof uses them
     (`vec_reserve_agree`, `string_from_agree`, …), and so do the two
     string reads for a node that holds the bytes (`string_data_bytes`,
     `string_len_bytes`).
   The operations:
   * Vec (11): `vec_new__`, `vec_push__`, `vec_len__`, `vec_at__`,
     `vec_free__`, `vec_clear__`, `vec_truncate__`, `vec_reserve__`,
     `vec_shrink_to_fit__`, `vec_set__`, `vec_put__`;
   * Slice (2): `slice_from_vec__`, `slice_len__`;
   * String (5): `string_from`, `string_data`, `string_len`,
     `string_push_str`, `string_free`;
   * Channel (6): `chan_new__`, `Channel_share__`, `chan_send__`,
     `chan_recv__`, `chan_try_recv__`, `chan_close__`;
   * Arc (3, AGORA-1738): `arc_new__`, `arc_clone__`, `arc_get__`.
2. Publishes the machine-readable `B.summaryTable` covering every library
   call of `C.Elab`'s subset, the runtime's read-only calls among them
   (that count is `formal/B/SUMMARIES.md`'s).
   `formal/Check.lean` proves by kernel reduction that every entry in
   `C.Elab.intrinsicExact` and `C.Elab.intrinsicPrefix` has a row in
   `B.summaryTable` and every row is one of them, so adding a new trusted
   library summary without a row fails `formal/check.sh`; and it checks, on
   the table's own term, that a `proved` row's theorem is the proof the row
   holds and that the form the row shows is the form the refinement is
   about.
-/

namespace B

open A1 (upd)

/-- The Phase B provenance heap agrees with A2's memory on allocation
    liveness and the next fresh block id: the two have the same addresses.
    (The `model` rows' theorems use it.  A store with a live `Vec` is not
    so related to the runtime's heap, which has no block for a control
    address; the refinements use `B.Sim`.) -/
def Agree2 (m : A2.Mem) (h : Heap α) : Prop :=
  m.alloc = h.live ∧ m.nid = h.nid

private theorem upd_eq_a2 {α : Type} (f : Nat → α) (k : Nat) (v : α) :
    A1.upd f k v = A2.upd f k v := rfl

/-! ### What a call's form and the model's state are made of (AGORA-1072) -/

/-- The operands of a call, by the names the forms in `summaryTable` use.
    A form reads the ones it names. -/
structure Operands where
  x : A2.Var
  v : A2.Var
  e : A2.Var
  b : A2.Var
  w : A2.Var
  c : A2.Var
  k : A2.Var
  p : A2.Var
  s : A2.Var
  i : A2.Expr
  T : A2.Ty
  rest : A2.Stmt
  /-- (AGORA-1298) the edit's mark: `false` for a change through a fresh
      borrow of the frame's own buffer (`edit false`), which A2's step reads
      as it reads `true` (`Step.edit` ignores it) -/
  thru : Bool := true

/-- The model's side of a call on a `Vec`: the heap, the block map (`Sim`),
    the control block, and the A2 node the control block stands for. -/
structure VecSt where
  ψ : Nat → Option Nat
  h : Heap A2.Val
  rv : RVec
  t : A2.Ty
  c : Nat
  d : Nat
  es : List A2.Val

/-- The model's side of a call on a view: the heap, the view (none for the
    view of a `Vec` with no buffer), and the A2 view it stands for. -/
structure ViewSt where
  h : Heap A2.Val
  vw : Option VView
  d : Nat
  o : Nat
  es : List A2.Val

private theorem takeVal_alloc {m m1 : A2.Mem} {y : A2.Var} {v : A2.Val} (h : A2.TakeVal m y v m1) :
    m1.alloc = m.alloc ∧ m1.nid = m.nid := by
  cases h with
  | own _ => exact ⟨rfl, rfl⟩
  | bor _ _ => exact ⟨rfl, rfl⟩

/-! ### Vec refinements (11) -/

/-- `vec_new__`: an empty `RVec` (`data = none, len = 0, cap = 0`), matching
    `stdlib/core/vec.nu`. -/
def vecNew : RVec := ⟨none, 0, 0⟩

def vecNewForm (a : Operands) : A2.Stmt := .letv a.x (.new a.T) a.rest

def vecNewPre (a : Operands) (m : A2.Mem) (s : (Nat → Option Nat) × Heap A2.Val) : Prop :=
  m.st a.x = none ∧ Sim s.1 m.alloc m.nid s.2

def vecNewOp (_ : Operands) (_ : (Nat → Option Nat) × Heap A2.Val) : Option RVec := some vecNew

def vecNewPost (a : Operands) (m : A2.Mem) (s : (Nat → Option Nat) × Heap A2.Val) (rv : RVec)
    (res : A2.Res) : Prop :=
  res = .ok (({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true,
                       nid := m.nid + 2 } : A2.Mem).set a.x
              ⟨true, some (.node a.T m.nid (m.nid + 1) [])⟩) (.scope a.x a.rest) ∧
  Sim s.1 (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2) s.2 ∧
  VRel s.1 s.2 rv m.nid (m.nid + 1) []

/-- `vec_new__`, against A2's step (AGORA-1072).  A2 gives the new node two
    fresh addresses, its control block's and its buffer's; the model
    allocates nothing (its control block is a value, and the buffer comes
    with the first push), so the block map is unchanged and has no block
    for either address.  The empty control block stands for the new node.
    (The runtime's `vec_new` allocates the 24-byte control block: that
    allocation, and its release, are not in the model.) -/
theorem vec_new_refines : Refines vecNewForm vecNewPre vecNewOp vecNewPost := by
  refine ⟨fun P a m s ⟨hx, hs⟩ => ⟨vecNew, _, rfl, .one (.letv hx (.new (Or.inl rfl))), rfl, ?_, ?_⟩⟩
  · refine hs.allocA (by omega) (fun i hi => ?_) (fun i hi => ?_)
    · simp only [A2.upd]
      rw [ite_eq_right (show ¬ i = m.nid + 1 by omega), ite_eq_right (show ¬ i = m.nid by omega)]
    · simp only [A2.upd] at hi
      by_cases h1 : i = m.nid + 1
      · omega
      · rw [ite_eq_right h1] at hi
        by_cases h0 : i = m.nid
        · omega
        · rw [ite_eq_right h0] at hi
          have := hs.below i hi; omega
  · exact ⟨⟨rfl, Nat.le_refl 0, by simp [vecNew]⟩, (hs.fresh (by omega)).symm, hs.fresh (Nat.le_refl _),
      by omega⟩

/-- The model moved the buffer: it had a block and has a fresh one in its
    place (the next block of the heap it began with).  Where an operation
    may reallocate, its post-condition says A2's buffer address moves
    exactly when this holds: the address stays where the model keeps the
    block, makes the first one or frees it. -/
def bufMoved {α : Type} (h : Heap α) (v v' : RVec) : Prop :=
  ∃ b, v.data = some b ∧ v'.data = some h.nid

def vecPushForm (a : Operands) : A2.Stmt := seqS (.push a.v a.e) a.rest

def vecPushPre (a : Operands) (m : A2.Mem) (s : VecSt × A2.Val) : Prop :=
  ∃ m1, A2.TakeVal m a.e s.2 m1 ∧
    m1.st a.v = some ⟨true, some (.node s.1.t s.1.c s.1.d s.1.es)⟩ ∧
    m1.alloc s.1.c = true ∧ m1.alloc s.1.d = true ∧
    Sim s.1.ψ m.alloc m.nid s.1.h ∧ VRel s.1.ψ s.1.h s.1.rv s.1.c s.1.d s.1.es

def vecPushOp (_ : Operands) (s : VecSt × A2.Val) : Option (Heap A2.Val × RVec) :=
  push s.1.h s.1.rv s.2

def vecPushPost (a : Operands) (m : A2.Mem) (s : VecSt × A2.Val) (r : Heap A2.Val × RVec)
    (res : A2.Res) : Prop :=
  (∃ m1, A2.TakeVal m a.e s.2 m1 ∧
    ((res = .ok (m1.set a.v ⟨true, some (.node s.1.t s.1.c s.1.d (s.1.es ++ [s.2]))⟩) a.rest ∧
      ¬ bufMoved s.1.h s.1.rv r.2 ∧
      ∃ ψ', Sim ψ' m.alloc m.nid r.1 ∧ VRel ψ' r.1 r.2 s.1.c s.1.d (s.1.es ++ [s.2]) ∧
        ∀ i, i ≠ s.1.d → ψ' i = s.1.ψ i) ∨
     (res = .ok (({ m1 with alloc := A2.upd (A2.upd m1.alloc s.1.d false) m1.nid true,
                            nid := m1.nid + 1 } : A2.Mem).set a.v
                  ⟨true, some (.node s.1.t s.1.c m1.nid (s.1.es ++ [s.2]))⟩) a.rest ∧
      bufMoved s.1.h s.1.rv r.2 ∧
      ∃ ψ', Sim ψ' (A2.upd (A2.upd m.alloc s.1.d false) m.nid true) (m.nid + 1) r.1 ∧
        VRel ψ' r.1 r.2 s.1.c m.nid (s.1.es ++ [s.2]) ∧ ∀ i, i ≠ m.nid → ψ' i = s.1.ψ i))) ∧
  ∀ b, b < s.1.h.nid → s.1.rv.data ≠ some b → r.1.cell b = s.1.h.cell b ∧ r.1.size b = s.1.h.size b

/-- `vec_push__`, against A2's step (AGORA-1072).  The model's push does not
    go wrong, and the A2 form steps with it, in one of three ways:
    * the buffer has room: neither side allocates (`A2.Step.push`);
    * the `Vec` has no buffer yet: the model allocates its first one, for
      the buffer address A2 gave the node when it was made, which stays
      (`A2.Step.push`; the block map gains that address);
    * the buffer is full: both reallocate, the old address and block end, a
      fresh address and a fresh block begin (`A2.Step.pushRealloc`).
    In each the heap and the allocation map stay related, the control block
    stands for the node with the value appended, and no other block's cells
    change.  The post-condition says which: A2's buffer address moves
    exactly when the model had a block and has a fresh one in its place
    (`bufMoved`). -/
theorem vec_push_refines : Refines vecPushForm vecPushPre vecPushOp vecPushPost := by
  refine ⟨fun P a m s ⟨m1, ht, hv, hc, hd, hs, hr, hdat, hpc, hcd⟩ => ?_⟩
  obtain ⟨hal, hnid⟩ := takeVal_alloc ht
  obtain ⟨h', v', he, hr', _, hbuf, hfr⟩ := push_ok s.2 hs.wf hr
  have hdm : m.alloc s.1.d = true := hal ▸ hd
  have hcm : m.alloc s.1.c = true := hal ▸ hc
  rcases hbuf with ⟨hd', hl, hn', _⟩ | ⟨hd', hn', hl⟩
  · -- in place
    have hkeep : ¬ bufMoved s.1.h s.1.rv v' := fun ⟨b, hb, hf⟩ => by
      have h1 : s.1.ψ s.1.d = some b := hdat.symm.trans hb
      have h2 := (hs.low s.1.d b h1).2
      have h3 : b = s.1.h.nid := Option.some.inj ((hb.symm.trans hd'.symm).trans hf)
      omega
    refine ⟨(h', v'), _, he, Run.withRest (.one (.push ht hv hc hd)),
      ⟨m1, ht, Or.inl ⟨rfl, hkeep, s.1.ψ, ?_, ?_, fun _ _ => rfl⟩⟩, hfr⟩
    · exact hs.congr hl hn'
    · exact ⟨hr', hd'.trans hdat, hpc, hcd⟩
  · cases hpsi : s.1.ψ s.1.d with
    | none =>
      -- the first buffer
      have hnone : s.1.rv.data = none := hdat.trans hpsi
      rw [hnone] at hl
      refine ⟨(h', v'), _, he, Run.withRest (.one (.push ht hv hc hd)),
        ⟨m1, ht, Or.inl ⟨rfl, (fun ⟨b, hb, _⟩ => by rw [hnone] at hb; cases hb),
          upd s.1.ψ s.1.d (some s.1.h.nid), hs.allocB hdm hpsi hl hn', ?_, ?_⟩⟩, hfr⟩
      · refine ⟨hr', by simp [upd, hd'], ?_, hcd⟩
        simp only [upd]; rw [ite_eq_right hcd]; exact hpc
      · intro i hi; simp only [upd]; rw [ite_eq_right hi]
    | some b =>
      -- both reallocate
      have hsome : s.1.rv.data = some b := hdat.trans hpsi
      rw [hsome] at hl
      have hstep : A2.Step P m (.push a.v a.e) _ := .pushRealloc ht hv hc hd
      rw [hal, hnid] at hstep
      refine ⟨(h', v'), _, he, Run.withRest (.one hstep),
        ⟨m1, ht, Or.inr ⟨by rw [hal, hnid], ⟨b, hsome, hd'⟩, upd s.1.ψ m.nid (some s.1.h.nid),
          hs.realloc hpsi hl hn', ?_, ?_⟩⟩, hfr⟩
      · have hcn : s.1.c ≠ m.nid := by have := hs.below _ hcm; omega
        refine ⟨hr', by simp [upd, hd'], ?_, hcn⟩
        simp only [upd]; rw [ite_eq_right hcn]; exact hpc
      · intro i hi; simp only [upd]; rw [ite_eq_right hi]

def vecLenForm (a : Operands) : A2.Stmt := .letv a.x (.expr (.len a.v)) a.rest

def vecLenPre (a : Operands) (m : A2.Mem) (s : VecSt) : Prop :=
  Rep s.h s.rv s.es ∧ m.st a.x = none ∧ A2.VecOf m a.v s.t s.c s.d s.es

def vecLenOp (_ : Operands) (s : VecSt) : Option Nat := some s.rv.len

def vecLenPost (a : Operands) (m : A2.Mem) (_ : VecSt) (n : Nat) (res : A2.Res) : Prop :=
  res = .ok (m.set a.x ⟨false, some (.int n)⟩) (.scope a.x a.rest)

/-- `vec_len__`, against A2's step (AGORA-1072): the A2 form of the row
    steps to the binding of the length the model's control block holds, and
    neither side changes memory. -/
theorem vec_len_refines : Refines vecLenForm vecLenPre vecLenOp vecLenPost := by
  refine ⟨fun P a m s ⟨hr, hx, hv⟩ => ⟨s.rv.len, _, rfl, .one (.letv hx (.expr (.len hv))), ?_⟩⟩
  show _ = A2.Res.ok (m.set a.x ⟨false, some (.int s.rv.len)⟩) (.scope a.x a.rest)
  rw [hr.1]

def vecAtForm (a : Operands) : A2.Stmt := .letv a.x (.at a.v a.i) a.rest

def vecAtPre (a : Operands) (m : A2.Mem) (s : VecSt × Nat) : Prop :=
  Rep s.1.h s.1.rv s.1.es ∧ m.st a.x = none ∧ A2.VecOf m a.v s.1.t s.1.c s.1.d s.1.es ∧
  A2.Eval m a.i s.2

def vecAtOp (_ : Operands) (s : VecSt × Nat) : Option (Option A2.Val) := get s.1.h s.1.rv s.2

def vecAtPost (a : Operands) (m : A2.Mem) (s : VecSt × Nat) (r : Option A2.Val) (res : A2.Res) :
    Prop :=
  r = s.1.es[s.2]? ∧
  match r with
  | some e => res = .ok (m.set a.x ⟨false, some (A2.lendOf e)⟩) (.scope a.x a.rest)
  | none => res = .panic m

/-- `vec_at__`, against A2's step (AGORA-1072): in bounds, the model's `get`
    loads the element the A2 form binds (lent, as A2 lends an element); out
    of bounds the model answers none, reading no cell, and the A2 form
    panics.  Neither side changes memory. -/
theorem vec_at_refines : Refines vecAtForm vecAtPre vecAtOp vecAtPost := by
  refine ⟨fun P a m s ⟨hr, hx, hv, he⟩ => ?_⟩
  have hg := get_ok hr s.2
  by_cases hn : s.2 < s.1.es.length
  · refine ⟨some s.1.es[s.2], _, by rw [vecAtOp, hg, List.getElem?_eq_getElem hn],
      .one (.letv hx (.at hn hv he)), (List.getElem?_eq_getElem hn).symm, rfl⟩
  · have hn' : s.1.es.length ≤ s.2 := Nat.le_of_not_lt hn
    refine ⟨none, _, by rw [vecAtOp, hg, List.getElem?_eq_none hn'],
      .one (.letvP (.atOOB hv he hn')), (List.getElem?_eq_none hn').symm, rfl⟩

/-- (AGORA-1329) `vec_get__T`'s form, `T` a number: the index bound, `None`
    made, and, in bounds, the element read (A2's `at`) put in `Some`. -/
def vecGetForm (a : Operands) : A2.Stmt :=
  .letv a.k (.expr a.i) (.letv a.c (.expr (.lit 0)) (.letv a.x (.inl a.c .int)
    (seqS (.ite (.lt (.var a.k) (.len a.v))
      (.letv a.e (.at a.v (.var a.k)) (.assign a.x (.inr .int a.e))) .skip) a.rest)))

/-- The form's four variables fresh and apart from the vector's; the
    vector's elements numbers. -/
def vecGetPre (a : Operands) (m : A2.Mem) (s : VecSt × Nat) : Prop :=
  vecAtPre a m s ∧ m.st a.k = none ∧ m.st a.c = none ∧ m.st a.e = none ∧
  a.k ≠ a.c ∧ a.k ≠ a.x ∧ a.k ≠ a.e ∧ a.c ≠ a.x ∧ a.c ≠ a.e ∧ a.x ≠ a.e ∧
  a.v ≠ a.k ∧ a.v ≠ a.c ∧ a.v ≠ a.x ∧ a.v ≠ a.e ∧
  ∀ e ∈ s.1.es, ∃ n, e = .int n

/-- The store the form leaves before `rest`: the index, the `0`, and the
    answer (the in-bounds store with the element's binding gone again). -/
def vecGetMem (a : Operands) (m : A2.Mem) (n : Nat) (r : Option A2.Val) : A2.Mem :=
  let m3 := ((m.set a.k ⟨false, some (.int n)⟩).set a.c ⟨false, some (.int 0)⟩).set a.x
    ⟨true, some (.inl (.int 0))⟩
  match r with
  | some e => ((m3.set a.e ⟨false, some (A2.lendOf e)⟩).set a.x ⟨true, some (.inr (A2.lendOf e))⟩).remove a.e
  | none => m3

def vecGetPost (a : Operands) (m : A2.Mem) (s : VecSt × Nat) (r : Option A2.Val) (res : A2.Res) :
    Prop :=
  r = s.1.es[s.2]? ∧
  res = .ok (vecGetMem a m s.2 r) (.scope a.k (.scope a.c (.scope a.x a.rest)))

private theorem vecOf_set {m : A2.Mem} {y z : A2.Var} {sl : A2.Slot} {t : A2.Ty} {c d : Nat}
    {es : List A2.Val} (h : A2.VecOf m y t c d es) (hz : m.st z = none) (hyz : y ≠ z) :
    A2.VecOf (m.set z sl) y t c d es := by
  obtain ⟨hc, hd, hv⟩ := h
  refine ⟨hc, hd, ?_⟩
  simp only [A2.Mem.set, A2.upd, ite_eq_right hyz]
  rcases hv with hv | ⟨hv, hn⟩
  · exact Or.inl hv
  · refine Or.inr ⟨hv, ?_⟩
    rcases hn with ⟨x, t', hx, hs, rest⟩ | ⟨k, bl, hb, hs, rest⟩
    · have hxz : x ≠ z := fun e => by rw [e, hz] at hx; cases hx
      exact Or.inl ⟨x, t', by simp [A2.Mem.set, A2.upd, hxz, hx], hs, rest⟩
    · exact Or.inr ⟨k, bl, hb, hs, rest⟩

/-- `vec_get__T` as the runtime runs it: the length read and, in bounds,
    the element read (`get`, `vec_at__`'s model); out of bounds no cell is
    read and the answer is `None`. -/
def vecGetOp (_ : Operands) (s : VecSt × Nat) : Option (Option A2.Val) := get s.1.h s.1.rv s.2

/-- `vec_get__T`, `T` a number, against A2's steps (AGORA-1329): the model
    reads the element where the index is in bounds and answers `None`
    otherwise, reading no cell; the A2 form binds the index and `None`, and
    in bounds reads the element (`at`, never out of bounds there) into
    `Some`. Neither side changes memory; the form's bindings stay in scope
    around `rest`. -/
theorem vec_get_refines : Refines vecGetForm vecGetPre vecGetOp vecGetPost := by
  refine ⟨fun P a m s ⟨⟨hr, hx, hv, he⟩, hk, hc, hev, hkc, hkx, hke, hcx, hce, hxe, hvk, hvc, hvx, hve, hint⟩ => ?_⟩
  have hg := get_ok hr s.2
  let m1 := m.set a.k ⟨false, some (.int s.2)⟩
  let m2 := m1.set a.c ⟨false, some (.int 0)⟩
  let m3 := m2.set a.x ⟨true, some (.inl (.int 0))⟩
  have hc1 : m1.st a.c = none := by simp [m1, A2.Mem.set, A2.upd, Ne.symm hkc, hc]
  have hx2 : m2.st a.x = none := by simp [m2, m1, A2.Mem.set, A2.upd, Ne.symm hkx, Ne.symm hcx, hx]
  have hcv2 : m2.st a.c = some ⟨false, some (.int 0)⟩ := by simp [m2, A2.Mem.set, A2.upd]
  have hv3 : A2.VecOf m3 a.v s.1.t s.1.c s.1.d s.1.es :=
    vecOf_set (vecOf_set (vecOf_set hv hk hvk) hc1 hvc) hx2 hvx
  have hk3 : m3.st a.k = some ⟨false, some (.int s.2)⟩ := by
    simp [m3, m2, m1, A2.Mem.set, A2.upd, hkc, hkx]
  -- the three bindings
  have r1 : Run P m (vecGetForm a) (.ok m3 (.scope a.k (.scope a.c (.scope a.x
      (seqS (.ite (.lt (.var a.k) (.len a.v))
        (.letv a.e (.at a.v (.var a.k)) (.assign a.x (.inr .int a.e))) .skip) a.rest))))) :=
    .more (.letv hk (.expr he)) (.more (.scopeIn (.letv hc1 (.expr .lit)))
      (.one (.scopeIn (.scopeIn (.letv hx2 (.inl (.bor hcv2 (fun k h => by cases h))))))))
  by_cases hn : s.2 < s.1.es.length
  · obtain ⟨n0, hn0⟩ := hint _ (List.getElem_mem hn)
    let m4 := m3.set a.e ⟨false, some (A2.lendOf s.1.es[s.2])⟩
    have he3 : m3.st a.e = none := by
      simp [m3, m2, m1, A2.Mem.set, A2.upd, hke, hce, hxe, hev, Ne.symm hke, Ne.symm hce, Ne.symm hxe]
    have hev4 : m4.st a.e = some ⟨false, some (A2.lendOf s.1.es[s.2])⟩ := by simp [m4, A2.Mem.set, A2.upd]
    have hx4 : m4.st a.x = some ⟨true, some (.inl (.int 0))⟩ := by
      simp [m4, m3, A2.Mem.set, A2.upd, hxe]
    have hstep : A2.Step P m4 (.assign a.x (.inr .int a.e))
        (.ok ({ m4 with alloc := m4.alloc }.set a.x ⟨true, some (.inr (A2.lendOf s.1.es[s.2]))⟩) .skip) :=
      .assign (by rw [hx4]; rfl) (.inr (.bor hev4 (fun k h => by rw [hn0] at h; cases h)))
        hx4 (.owned (.inl .int))
    have hite : Run P m3 (.ite (.lt (.var a.k) (.len a.v))
        (.letv a.e (.at a.v (.var a.k)) (.assign a.x (.inr .int a.e))) .skip)
        (.ok ((m4.set a.x ⟨true, some (.inr (A2.lendOf s.1.es[s.2]))⟩).remove a.e) .skip) := by
      refine .more (.iteT (.lt (.var hk3) (.len hv3)) (by simp [hn])) ?_
      refine .more (.letv he3 (.at hn hv3 (.var hk3))) ?_
      refine .more (.scopeIn hstep) ?_
      refine .one (.scopeSkip (sl := ⟨false, some (A2.lendOf s.1.es[s.2])⟩) ?_ .borrowed)
      simp [m4, A2.Mem.set, A2.upd, hxe, Ne.symm hxe]
    refine ⟨some s.1.es[s.2], _, by simp [vecGetOp, hg, hn], r1.trans
      (Run.scopeIn (Run.scopeIn (Run.scopeIn hite.withRest))), by simp [hn], ?_⟩
    rfl
  · refine ⟨none, _, by simp [vecGetOp, hg, Nat.le_of_not_lt hn], r1.trans
      (Run.scopeIn (Run.scopeIn (Run.scopeIn (Run.withRest (.one (.iteF ?_)))))), by
        simp [Nat.le_of_not_lt hn], rfl⟩
    have := A2.Eval.lt (A2.Eval.var hk3) (A2.Eval.len hv3)
    simpa [Nat.not_lt.mpr (Nat.le_of_not_lt hn)] using this

mutual
/-- The drop of a value's own addresses, on the model's heap: the block of
    each address A2's `Frees` frees is freed, where the address has one.
    This is the element drops' model by imitation (the drop glue's own
    correctness is Phase D's): it is what lets a row that hands elements to
    drop say the heap and the allocation map stay related. -/
def dropVal (ψ : Nat → Option Nat) (h : Heap A2.Val) : A2.Val → Option (Heap A2.Val)
  | .int _ | .view _ _ _ | .arc _ _ | .lk _ | .cell _ | .href _ => some h
  | .node _ c d es =>
    match h.freeAt ψ c with
    | none => none
    | some h1 =>
      match h1.freeAt ψ d with
      | none => none
      | some h2 => dropVals ψ h2 es
  | .pair v w => (dropVal ψ h v).bind fun h1 => dropVal ψ h1 w
  | .inl v => dropVal ψ h v
  | .inr v => dropVal ψ h v
  | .pkg _ _ _ v _ => dropVal ψ h v

def dropVals (ψ : Nat → Option Nat) (h : Heap A2.Val) : List A2.Val → Option (Heap A2.Val)
  | [] => some h
  | e :: rest => (dropVal ψ h e).bind fun h1 => dropVals ψ h1 rest
end

mutual
private theorem dropVal_frees {ψ : Nat → Option Nat} {alloc : Nat → Bool} {nid : Nat}
    {h : Heap A2.Val} {e : A2.Val} {a' : Nat → Bool}
    (hs : Sim ψ alloc nid h) (hfr : A2.Frees alloc e a') :
    ∃ h', dropVal ψ h e = some h' ∧ Sim ψ a' nid h' ∧ h'.cell = h.cell ∧ h'.size = h.size := by
  cases hfr with
  | int | view | arc | lk | cell => exact ⟨h, rfl, hs, rfl, rfl⟩
  | @node _ _ t c d es hc hd hrest =>
    obtain ⟨h1, hf1, hs1, hc1, hz1, _, _⟩ := hs.freeAt hc
    obtain ⟨h2, hf2, hs2, hc2, hz2, _, _⟩ := hs1.freeAt hd
    obtain ⟨h', hdv, hs', hc', hz'⟩ := dropVals_freesL hs2 hrest
    exact ⟨h', by simp [dropVal, hf1, hf2, hdv], hs', by rw [hc', hc2, hc1], by rw [hz', hz2, hz1]⟩
  | @pair _ a1 _ v w hv hw =>
    obtain ⟨h1, hd1, hs1, hc1, hz1⟩ := dropVal_frees hs hv
    obtain ⟨h2, hd2, hs2, hc2, hz2⟩ := dropVal_frees hs1 hw
    exact ⟨h2, by simp [dropVal, hd1, hd2], hs2, by rw [hc2, hc1], by rw [hz2, hz1]⟩
  | @inl _ _ v hv =>
    obtain ⟨h1, hd1, hs1, hc1, hz1⟩ := dropVal_frees hs hv
    exact ⟨h1, by simp [dropVal, hd1], hs1, hc1, hz1⟩
  | @inr _ _ v hv =>
    obtain ⟨h1, hd1, hs1, hc1, hz1⟩ := dropVal_frees hs hv
    exact ⟨h1, by simp [dropVal, hd1], hs1, hc1, hz1⟩
  | @pkg _ _ _ _ _ v _ hv =>
    obtain ⟨h1, hd1, hs1, hc1, hz1⟩ := dropVal_frees hs hv
    exact ⟨h1, by simp [dropVal, hd1], hs1, hc1, hz1⟩

private theorem dropVals_freesL {ψ : Nat → Option Nat} {alloc : Nat → Bool} {nid : Nat}
    {h : Heap A2.Val} {ds : List A2.Val} {a' : Nat → Bool}
    (hs : Sim ψ alloc nid h) (hfr : A2.FreesL alloc ds a') :
    ∃ h', dropVals ψ h ds = some h' ∧ Sim ψ a' nid h' ∧ h'.cell = h.cell ∧ h'.size = h.size := by
  cases hfr with
  | nil => exact ⟨h, rfl, hs, rfl, rfl⟩
  | @cons _ a1 _ e rest hf hrest =>
    obtain ⟨h1, hd1, hs1, hc1, hz1⟩ := dropVal_frees hs hf
    obtain ⟨h2, hd2, hs2, hc2, hz2⟩ := dropVals_freesL hs1 hrest
    exact ⟨h2, by simp [dropVals, hd1, hd2], hs2, by rw [hc2, hc1], by rw [hz2, hz1]⟩
end

/-- A control block stands for its node on a heap with the same cells and
    sizes, while the node's buffer address is live. -/
private theorem vrel_keep {ψ : Nat → Option Nat} {alloc : Nat → Bool} {nid : Nat}
    {h h' : Heap A2.Val} {rv : RVec} {c d : Nat} {es : List A2.Val}
    (hr : VRel ψ h rv c d es) (hs' : Sim ψ alloc nid h') (hc : h'.cell = h.cell)
    (hz : h'.size = h.size) (hd : alloc d = true) : VRel ψ h' rv c d es := by
  obtain ⟨⟨hl, hle, hrep⟩, hdat, hpc, hcd⟩ := hr
  refine ⟨⟨hl, hle, ?_⟩, hdat, hpc, hcd⟩
  cases e : rv.data with
  | none => rw [e] at hrep; exact hrep
  | some b =>
    rw [e] at hrep
    have hlb : h'.live b = true := by rw [← hs'.live d b (hdat ▸ e)]; exact hd
    exact ⟨hlb, by rw [hz]; exact hrep.2.1, fun i hi => by rw [hc]; exact hrep.2.2 i hi⟩

def vecFreeForm (a : Operands) : A2.Stmt := seqS (.free a.v) a.rest

def vecFreePre (a : Operands) (m : A2.Mem) (s : VecSt) : Prop :=
  m.st a.v = some ⟨true, some (.node s.t s.c s.d s.es)⟩ ∧
  (∃ a', A2.Frees m.alloc (.node s.t s.c s.d s.es) a') ∧
  Sim s.ψ m.alloc m.nid s.h ∧ VRel s.ψ s.h s.rv s.c s.d s.es

/-- `vec_free`: the buffer's block, then the elements' own (`dropVals`). -/
def vecFreeOp (_ : Operands) (s : VecSt) : Option (Heap A2.Val) :=
  (free s.h s.rv).bind fun h1 => dropVals s.ψ h1 s.es

def vecFreePost (a : Operands) (m : A2.Mem) (s : VecSt) (h' : Heap A2.Val) (res : A2.Res) : Prop :=
  ∃ a', A2.Frees m.alloc (.node s.t s.c s.d s.es) a' ∧
    res = .ok (({ m with alloc := a' } : A2.Mem).set a.v ⟨true, none⟩) a.rest ∧
    Sim s.ψ a' m.nid h'

/-- `vec_free__`, against A2's step (AGORA-1072).  A2's `free` releases the
    node's two addresses and its elements' own; the model frees the buffer's
    block (none while the `Vec` has no buffer: the control address has no
    block either), then the elements' (`dropVals`).  Neither goes wrong, and
    the heap stays related to the allocation map A2's step leaves.  (That a
    second `vec_free` of the same buffer is refused is `B.free_ok`.) -/
theorem vec_free_refines : Refines vecFreeForm vecFreePre vecFreeOp vecFreePost := by
  refine ⟨fun P a m s ⟨hv, ⟨a', hfr⟩, hs, hr, hdat, hpc, hcd⟩ => ?_⟩
  cases hfr with
  | @node _ _ _ _ _ _ hc hd hrest =>
    obtain ⟨h0, hf0, hs0, _, _, _, _⟩ := hs.freeAt hc
    have h0e : h0 = s.h := by
      simp only [Heap.freeAt, hpc] at hf0; injection hf0 with hf0; exact hf0.symm
    subst h0e
    obtain ⟨h1, hf1, hs1, _, _, _, _⟩ := hs0.freeAt hd
    have hfree : free s.h s.rv = some h1 := by
      rw [← hf1]; unfold free Heap.freeAt; rw [hdat]
      cases s.ψ s.d <;> rfl
    obtain ⟨h', hdv, hs', _, _⟩ := dropVals_freesL hs1 hrest
    exact ⟨h', _, by simp [vecFreeOp, hfree, hdv],
      Run.withRest (.one (.free hv (.node hc hd hrest))), a', .node hc hd hrest, rfl, hs'⟩

/-- A change of a `Vec` through a borrow, as the translation writes it
    (`C.Elab.editS`): `b` is bound to a handle to the node, the edit runs
    through it, and `b`'s scope ends. -/
def editForm (e : A2.Edit) (a : Operands) : A2.Stmt :=
  seqS (.letv a.b (.borrow a.v) (.edit a.thru a.b e)) a.rest

/-- The run of `editForm`: the binding, the edit's step (given, from the
    store with `b` bound, to `Ma` with the slot `o` owning `T'`), the
    scope's end.  The store it ends in is `Ma` with `b` gone again. -/
private theorem edit_borrow_run {P : A2.Prog} {a : Operands} {m Ma : A2.Mem} {e : A2.Edit}
    {c : Nat} {o : A2.Var} {T' : A2.Val}
    (hb : m.st a.b = none) (hob : o ≠ a.b)
    (hbor : A2.EvalR m (.borrow a.v) (.ok (.href c) false m))
    (hst : Ma.st = (m.set a.b ⟨false, some (.href c)⟩).st)
    (hstep : A2.Step P (m.set a.b ⟨false, some (.href c)⟩) (.edit a.thru a.b e)
      (.ok (Ma.set o ⟨true, some T'⟩) .skip)) :
    Run P m (editForm e a)
      (.ok { Ma with st := A2.upd m.st o (some ⟨true, some T'⟩) } a.rest) := by
  have hend := A2.Step.scopeSkip (P := P) (m := Ma.set o ⟨true, some T'⟩) (x := a.b)
    (sl := ⟨false, some (.href c)⟩) (by simp [A2.Mem.set, A2.upd, hst, Ne.symm hob]) .borrowed
  have hall := (Run.more (.letv hb hbor) (Run.trans (Run.scopeIn (.one hstep)) (.one hend))).withRest
    (b := a.rest)
  refine cast ?_ hall
  congr 2
  obtain ⟨al, ni, nv, st, bl, gl, tk⟩ := Ma
  simp only [A2.Mem.set, A2.Mem.remove] at hst ⊢
  subst hst
  congr 1
  funext y
  simp only [A2.upd]
  by_cases hyb : y = a.b
  · rw [ite_eq_left hyb, hyb, ite_eq_right (Ne.symm hob), hb]
  · rw [ite_eq_right hyb]
    by_cases hyo : y = o
    · simp [hyo]
    · simp [hyo, hyb]

def vecClearForm (a : Operands) : A2.Stmt := editForm (.trunc (.lit 0)) a

def vecTruncateForm (a : Operands) : A2.Stmt := editForm (.trunc a.i) a

/-- What a truncation asks: `b` is fresh and the borrow of `v` is a handle
    to the node at `c`; the index's value, read with `b` bound; the slot
    whose tree holds the node; and that the elements from `n` on can be
    released. -/
def vecTruncPre (i : A2.Expr) (a : Operands) (m : A2.Mem) (s : VecSt × Nat) : Prop :=
  m.st a.b = none ∧ A2.EvalR m (.borrow a.v) (.ok (.href s.1.c) false m) ∧
  A2.Eval (m.set a.b ⟨false, some (.href s.1.c)⟩) i s.2 ∧
  m.alloc s.1.c = true ∧ m.alloc s.1.d = true ∧
  (∃ o T T' a', m.st o = some ⟨true, some T⟩ ∧ A2.Sub (.node s.1.t s.1.c s.1.d s.1.es) T ∧
    A2.FreesL m.alloc (s.1.es.drop s.2) a' ∧
    A2.Repl (.node s.1.t s.1.c s.1.d s.1.es) (.node s.1.t s.1.c s.1.d (s.1.es.take s.2)) T T') ∧
  Sim s.1.ψ m.alloc m.nid s.1.h ∧ VRel s.1.ψ s.1.h s.1.rv s.1.c s.1.d s.1.es

/-- `vec_truncate` to `n`, then the drop of the elements it hands back. -/
def vecTruncOp (_ : Operands) (s : VecSt × Nat) : Option ((Bool × List A2.Val × RVec) × Heap A2.Val) :=
  (truncate s.1.h s.1.rv s.2).bind fun r => (dropVals s.1.ψ s.1.h r.2.1).map fun h' => (r, h')

def vecTruncPost (a : Operands) (m : A2.Mem) (s : VecSt × Nat)
    (r : (Bool × List A2.Val × RVec) × Heap A2.Val) (res : A2.Res) : Prop :=
  r.1.1 = decide (s.2 ≤ s.1.es.length) ∧ r.1.2.1 = s.1.es.drop s.2 ∧
  s.1.es.take s.2 ++ s.1.es.drop s.2 = s.1.es ∧
  ∃ o T T' a', m.st o = some ⟨true, some T⟩ ∧
    A2.FreesL m.alloc (s.1.es.drop s.2) a' ∧
    A2.Repl (.node s.1.t s.1.c s.1.d s.1.es) (.node s.1.t s.1.c s.1.d (s.1.es.take s.2)) T T' ∧
    res = .ok (({ m with alloc := a' } : A2.Mem).set o ⟨true, some T'⟩) a.rest ∧
    Sim s.1.ψ a' m.nid r.2 ∧
    (a' s.1.d = true → VRel s.1.ψ r.2 r.1.2.2 s.1.c s.1.d (s.1.es.take s.2))

private theorem vec_trunc_run {P : A2.Prog} {i : A2.Expr} {a : Operands} {m : A2.Mem} {s : VecSt × Nat}
    (hp : vecTruncPre i a m s) :
    ∃ r res, vecTruncOp a s = some r ∧
      Run P m (editForm (.trunc i) a) res ∧ vecTruncPost a m s r res := by
  obtain ⟨hb, hbor, he, hac, had, ⟨o, T, T', a', ho, hsub, hfr, hrepl⟩, hs, hr⟩ := hp
  have hob : o ≠ a.b := fun e => by rw [e, hb] at ho; cases ho
  obtain ⟨h', hdv, hs', hc', hz'⟩ := dropVals_freesL hs hfr
  have hno : A2.NodeOf (m.set a.b ⟨false, some (.href s.1.c)⟩) a.b o T s.1.t s.1.c s.1.d s.1.es :=
    ⟨hac, had, by simp [A2.Mem.set, A2.upd, hob, ho], Or.inr ⟨by simp [A2.Mem.set, A2.upd], hsub⟩⟩
  have hrun : Run P m (editForm (.trunc i) a)
      (.ok (({ m with alloc := a' } : A2.Mem).set o ⟨true, some T'⟩) a.rest) :=
    edit_borrow_run (Ma := { m.set a.b ⟨false, some (.href s.1.c)⟩ with alloc := a' }) hb hob hbor rfl
      (.editTrunc he hno hfr hrepl)
  by_cases hn : s.2 ≤ s.1.es.length
  · obtain ⟨v', ht, hr1, hd1, hsp⟩ := truncate_ok (n := s.2) hr.1 hn
    refine ⟨((true, s.1.es.drop s.2, v'), h'), _, by simp [vecTruncOp, ht, hdv], hrun,
      by simp [hn], rfl, hsp, o, T, T', a', ho, hfr, hrepl, rfl, hs', fun hd => ?_⟩
    exact vrel_keep ⟨hr1, hd1.trans hr.2.1, hr.2.2⟩ hs' hc' hz' hd
  · have hlen : s.1.rv.len = s.1.es.length := hr.1.1
    have ht : truncate s.1.h s.1.rv s.2 = some (false, [], s.1.rv) := by
      unfold truncate; rw [ite_eq_left (by omega)]
    have hdr : s.1.es.drop s.2 = [] := List.drop_eq_nil_of_le (by omega)
    have htk : s.1.es.take s.2 = s.1.es := List.take_of_length_le (by omega)
    have hdv0 : dropVals s.1.ψ s.1.h [] = some h' := by rw [← hdr]; exact hdv
    refine ⟨((false, [], s.1.rv), h'), _, by simp [vecTruncOp, ht, hdv0], hrun,
      by simp [hn], hdr.symm, List.take_append_drop _ _, o, T, T', a', ho, hfr, hrepl, rfl, hs',
      fun hd => ?_⟩
    rw [htk]
    exact vrel_keep hr hs' hc' hz' hd

/-- `vec_clear`: the model's truncation to 0. -/
def vecClearOp (a : Operands) (s : VecSt) :
    Option ((Bool × List A2.Val × RVec) × Heap A2.Val) := vecTruncOp a (s, 0)

/-- `vec_clear__`, against A2's step (AGORA-1072): `vec_truncate__` to 0. -/
theorem vec_clear_refines :
    Refines vecClearForm (fun a m (s : VecSt) => vecTruncPre (.lit 0) a m (s, 0))
      vecClearOp (fun a m (s : VecSt) => vecTruncPost a m (s, 0)) :=
  ⟨fun _ _ _ _ hp => vec_trunc_run hp⟩

/-- `vec_truncate__`, against A2's step (AGORA-1072).  The model's truncate
    keeps the first `n` elements and hands the others back, each once (the
    two lists make up the old one), and they are dropped (`dropVals`); the
    A2 form releases the same elements and rewrites the node where it lies
    in its owner's tree.  Past the length the model does nothing and the A2
    step changes nothing.  The heap stays related to the allocation map the
    step leaves, and the control block stands for the truncated node (while
    its buffer address is live, which the dropped elements do not own). -/
theorem vec_truncate_refines :
    Refines vecTruncateForm (fun a m (s : VecSt × Nat) => vecTruncPre a.i a m s) vecTruncOp
      vecTruncPost :=
  ⟨fun _ _ _ _ hp => vec_trunc_run hp⟩

/-! ### `vec_set__` and `vec_put__`: a store through a borrow (AGORA-1102) -/

/-- The run of `editForm` for an edit whose step leaves a store `M` that
    still lends `b`: the binding, the step, and the end of `b`'s scope,
    which only unbinds it. -/
private theorem edit_borrow_run' {P : A2.Prog} {a : Operands} {m M : A2.Mem} {e : A2.Edit}
    {c : Nat} (hb : m.st a.b = none)
    (hbor : A2.EvalR m (.borrow a.v) (.ok (.href c) false m))
    (hMb : M.st a.b = some ⟨false, some (.href c)⟩)
    (hstep : A2.Step P (m.set a.b ⟨false, some (.href c)⟩) (.edit a.thru a.b e) (.ok M .skip)) :
    Run P m (editForm e a) (.ok (M.remove a.b) a.rest) :=
  (Run.more (.letv hb hbor) (Run.trans (Run.scopeIn (.one hstep))
    (.one (A2.Step.scopeSkip hMb .borrowed)))).withRest

/-- Taking a value leaves every borrowed slot as it was. -/
private theorem takeVal_keeps_bor {m m1 : A2.Mem} {y x : A2.Var} {v : A2.Val} {w : Option A2.Val}
    (ht : A2.TakeVal m y v m1) (hx : m.st x = some ⟨false, w⟩) : m1.st x = some ⟨false, w⟩ := by
  cases ht with
  | own hy =>
    have hxy : x ≠ y := fun e => by rw [e, hy] at hx; cases hx
    simp [A2.Mem.set, A2.upd, hxy, hx]
  | bor _ _ => exact hx

def vecSetForm (a : Operands) : A2.Stmt := editForm (.set a.i a.e) a

/-- The value a `vec_set` drops: the element it replaces, or, at or past
    the length, the value it was handed (stored nowhere). -/
def setDropped (s : VecSt × Nat × A2.Val) : A2.Val := (s.1.es[s.2.1]?).getD s.2.2

/-- What a store asks: `b` is fresh and the borrow of `v` is a handle to
    the node at `c`; the index's value `n` and the stored value, taken, with
    `b` bound; the slot whose tree holds the node; that the dropped value
    can be released; and in range, the node rewritten where it lies. -/
def vecSetPre (a : Operands) (m : A2.Mem) (s : VecSt × Nat × A2.Val) : Prop :=
  m.st a.b = none ∧ A2.EvalR m (.borrow a.v) (.ok (.href s.1.c) false m) ∧
  A2.Eval (m.set a.b ⟨false, some (.href s.1.c)⟩) a.i s.2.1 ∧
  (∃ m1 o T a', A2.TakeVal (m.set a.b ⟨false, some (.href s.1.c)⟩) a.e s.2.2 m1 ∧
    A2.NodeOf m1 a.b o T s.1.t s.1.c s.1.d s.1.es ∧ A2.Frees m1.alloc (setDropped s) a' ∧
    (s.2.1 < s.1.es.length → ∃ T', A2.Repl (.node s.1.t s.1.c s.1.d s.1.es)
      (.node s.1.t s.1.c s.1.d (s.1.es.set s.2.1 s.2.2)) T T')) ∧
  Sim s.1.ψ m.alloc m.nid s.1.h ∧ VRel s.1.ψ s.1.h s.1.rv s.1.c s.1.d s.1.es

/-- `vec_set` as the runtime runs it (`setC`), then the drop of the value
    it lets go. -/
def vecSetOp (_ : Operands) (s : VecSt × Nat × A2.Val) : Option (Bool × Heap A2.Val) :=
  (setC s.1.h s.1.rv s.2.1 s.2.2).bind fun r =>
    (dropVal s.1.ψ r.2 (setDropped s)).map fun h' => (r.1, h')

def vecSetPost (a : Operands) (m : A2.Mem) (s : VecSt × Nat × A2.Val) (r : Bool × Heap A2.Val)
    (res : A2.Res) : Prop :=
  r.1 = decide (s.2.1 < s.1.es.length) ∧
  ∃ m1 o T a', A2.TakeVal (m.set a.b ⟨false, some (.href s.1.c)⟩) a.e s.2.2 m1 ∧
    m1.st o = some ⟨true, some T⟩ ∧ A2.Frees m1.alloc (setDropped s) a' ∧
    Sim s.1.ψ a' m.nid r.2 ∧
    ((s.2.1 < s.1.es.length ∧ ∃ T', A2.Repl (.node s.1.t s.1.c s.1.d s.1.es)
        (.node s.1.t s.1.c s.1.d (s.1.es.set s.2.1 s.2.2)) T T' ∧
      res = .ok ((({ m1 with alloc := a' } : A2.Mem).set o ⟨true, some T'⟩).remove a.b) a.rest ∧
      (a' s.1.d = true → VRel s.1.ψ r.2 s.1.rv s.1.c s.1.d (s.1.es.set s.2.1 s.2.2))) ∨
     (s.1.es.length ≤ s.2.1 ∧
      res = .ok (({ m1 with alloc := a' } : A2.Mem).remove a.b) a.rest ∧
      (a' s.1.d = true → VRel s.1.ψ r.2 s.1.rv s.1.c s.1.d s.1.es)))

private theorem vec_set_run {P : A2.Prog} {a : Operands} {m : A2.Mem} {s : VecSt × Nat × A2.Val}
    (hp : vecSetPre a m s) :
    ∃ r res, vecSetOp a s = some r ∧ Run P m (vecSetForm a) res ∧ vecSetPost a m s r res := by
  obtain ⟨hb, hbor, he, ⟨m1, o, T, a', ht, hno, hfr, hrepl⟩, hs, hr⟩ := hp
  obtain ⟨hal, hnid⟩ := takeVal_alloc ht
  have hal' : m1.alloc = m.alloc := by rw [hal]; rfl
  have hnid' : m1.nid = m.nid := by rw [hnid]; rfl
  have hbb : m1.st a.b = some ⟨false, some (.href s.1.c)⟩ :=
    takeVal_keeps_bor ht (by simp [A2.Mem.set, A2.upd])
  have hob : o ≠ a.b := fun e => by
    have h := hno.2.2.1; rw [e, hbb] at h; cases h
  have hs1 : Sim s.1.ψ m1.alloc m.nid s.1.h := hal' ▸ hs
  have hrep := hr.1
  obtain ⟨hin, hout⟩ := setC_ok s.2.2 hrep (i := s.2.1)
  by_cases hn : s.2.1 < s.1.es.length
  · obtain ⟨h1, hset, hrep1, hl1, hn1, hz1, _⟩ := hin hn
    have hs1' : Sim s.1.ψ m1.alloc m.nid h1 := hs1.congr hl1 hn1
    obtain ⟨h2, hdv, hs2, hc2, hz2⟩ := dropVal_frees hs1' hfr
    obtain ⟨T', hrp⟩ := hrepl hn
    have hdrop : setDropped s = s.1.es[s.2.1] := by
      simp [setDropped, List.getElem?_eq_getElem hn]
    have hfr' : A2.Frees m1.alloc s.1.es[s.2.1] a' := hdrop ▸ hfr
    have hstep := A2.Step.editSet (P := P) (b := a.thru) hn he ht hno hfr' hrp
    have hMb : ((({ m1 with alloc := a' } : A2.Mem).set o ⟨true, some T'⟩)).st a.b =
        some ⟨false, some (.href s.1.c)⟩ := by
      simp [A2.Mem.set, A2.upd, Ne.symm hob, hbb]
    refine ⟨(true, h2), _, by simp [vecSetOp, hset, hdv], edit_borrow_run' hb hbor hMb hstep,
      by simp [hn], m1, o, T, a', ht, hno.2.2.1, hfr, hs2, Or.inl ⟨hn, T', hrp, rfl, fun hd => ?_⟩⟩
    exact vrel_keep ⟨hrep1, hr.2.1, hr.2.2.1, hr.2.2.2⟩ hs2 hc2 hz2 hd
  · have hn' : s.1.es.length ≤ s.2.1 := by omega
    have hset := hout hn'
    obtain ⟨h2, hdv, hs2, hc2, hz2⟩ := dropVal_frees hs1 hfr
    have hdrop : setDropped s = s.2.2 := by
      simp [setDropped, List.getElem?_eq_none hn']
    have hfr' : A2.Frees m1.alloc s.2.2 a' := hdrop ▸ hfr
    have hstep := A2.Step.editSetOOB (P := P) (b := a.thru) he ht hno hn' hfr'
    have hMb : (({ m1 with alloc := a' } : A2.Mem)).st a.b = some ⟨false, some (.href s.1.c)⟩ := hbb
    refine ⟨(false, h2), _, by simp [vecSetOp, hset, hdv], edit_borrow_run' hb hbor hMb hstep,
      by simp [hn], m1, o, T, a', ht, hno.2.2.1, hfr, hs2, Or.inr ⟨hn', rfl, fun hd => ?_⟩⟩
    exact vrel_keep hr hs2 hc2 hz2 hd

/-- `vec_set__`, against A2's step (AGORA-1102).  In range the model's
    store replaces the element the node holds at `n` and drops the one it
    replaces; A2's step stores the value it takes there, frees the old one
    and rewrites the node where it lies in its owner's tree.  At or past the
    length the model stores nothing and drops the value it was handed, and
    A2's step frees it.  Either way the heap stays related to the allocation
    map the step leaves, the answer is whether `n` was in range, and the
    control block stands for the node (while its buffer address is live). -/
theorem vec_set_refines : Refines vecSetForm vecSetPre vecSetOp vecSetPost :=
  ⟨fun _ _ _ _ hp => vec_set_run hp⟩

/-! ### `vec_reserve__` and `vec_shrink_to_fit__`: one form, several steps (AGORA-1072)

Both may move the `Vec`'s buffer and change no element.  The translation
writes them as one form: through a borrow `b` of the `Vec`, read the length
into `k`, push a number, truncate back to `k`.  The push is where A2's
buffer address may change (`editPushRealloc`); the truncation drops the
number again.  The form runs seven steps of its own where nothing follows
the call (the two bindings, the push, the sequence's advance, the
truncation, and the two scopes' ends), and one more to reach a statement
that follows (`Run.withRest`). -/

def vecRegrowForm (a : Operands) : A2.Stmt :=
  seqS (.letv a.b (.borrow a.v) (.letv a.k (.expr (.len a.b))
    (.seq (.edit a.thru a.b (.push a.c)) (.edit a.thru a.b (.trunc (.var a.k)))))) a.rest

/-- What the form asks of the store: `b` and `k` are fresh, the borrow of
    `v` is a handle to the node at `c`, the slot `o` owns the tree `T` the
    node lies in, both of the node's addresses are live, and `c` (the
    operand) holds a number. -/
structure RegrowPre (a : Operands) (m : A2.Mem) (t : A2.Ty) (c d : Nat) (es : List A2.Val)
    (o : A2.Var) (T : A2.Val) (z : Nat) : Prop where
  hb : m.st a.b = none
  hk : m.st a.k = none
  hbk : a.b ≠ a.k
  hbor : A2.EvalR m (.borrow a.v) (.ok (.href c) false m)
  ho : m.st o = some ⟨true, some T⟩
  hsub : A2.Sub (.node t c d es) T
  hac : m.alloc c = true
  had : m.alloc d = true
  hcd : c ≠ d
  hc : m.st a.c = some ⟨false, some (.int z)⟩

private theorem repl_exists {n T : A2.Val} (h : A2.Sub n T) (n' : A2.Val) :
    ∃ T', A2.Repl n n' T T' := by
  induction h with
  | refl => exact ⟨n', .here⟩
  | child hm _ ih =>
    obtain ⟨e', he⟩ := ih
    obtain ⟨pre, post, rfl⟩ := List.append_of_mem hm
    exact ⟨_, .elem he⟩
  | fst _ ih => obtain ⟨x, hx⟩ := ih; exact ⟨_, .fst hx⟩
  | snd _ ih => obtain ⟨x, hx⟩ := ih; exact ⟨_, .snd hx⟩
  | inl _ ih => obtain ⟨x, hx⟩ := ih; exact ⟨_, .inl hx⟩
  | inr _ ih => obtain ⟨x, hx⟩ := ih; exact ⟨_, .inr hx⟩
  | pkg _ ih => obtain ⟨x, hx⟩ := ih; exact ⟨_, .pkg hx⟩

/-- A replacement, then another at the same place. -/
private theorem repl_again {n n' T T' : A2.Val} (h : A2.Repl n n' T T') (n'' : A2.Val) :
    ∃ T'', A2.Repl n' n'' T' T'' ∧ A2.Repl n n'' T T'' := by
  induction h with
  | here => exact ⟨n'', .here, .here⟩
  | elem _ ih => obtain ⟨x, h1, h2⟩ := ih; exact ⟨_, .elem h1, .elem h2⟩
  | fst _ ih => obtain ⟨x, h1, h2⟩ := ih; exact ⟨_, .fst h1, .fst h2⟩
  | snd _ ih => obtain ⟨x, h1, h2⟩ := ih; exact ⟨_, .snd h1, .snd h2⟩
  | inl _ ih => obtain ⟨x, h1, h2⟩ := ih; exact ⟨_, .inl h1, .inl h2⟩
  | inr _ ih => obtain ⟨x, h1, h2⟩ := ih; exact ⟨_, .inr h1, .inr h2⟩
  | pkg _ ih => obtain ⟨x, h1, h2⟩ := ih; exact ⟨_, .pkg h1, .pkg h2⟩

private theorem repl_sub {n n' T T' : A2.Val} (h : A2.Repl n n' T T') : A2.Sub n T := by
  induction h with
  | here => exact .refl _
  | elem _ ih => exact .child (by simp) ih
  | fst _ ih => exact .fst ih
  | snd _ ih => exact .snd ih
  | inl _ ih => exact .inl ih
  | inr _ ih => exact .inr ih
  | pkg _ ih => exact .pkg ih

/-- The form's steps after the push, whichever push it was: from the store
    `Ma.set o T1` the push left (the node holding the number), the
    truncation drops the number, both scopes end, and the store is `Ma`
    with `o` owning the tree whose node has the old elements. -/
private theorem regrow_tail {P : A2.Prog} {a : Operands} {m Ma : A2.Mem} {t : A2.Ty}
    {c d d' z : Nat} {es : List A2.Val} {o : A2.Var} {T T1 T2 : A2.Val}
    (hp : RegrowPre a m t c d es o T z)
    (hst : Ma.st = ((m.set a.b ⟨false, some (.href c)⟩).set a.k ⟨false, some (.int es.length)⟩).st)
    (hac' : Ma.alloc c = true) (had' : Ma.alloc d' = true)
    (hpush : A2.Step P ((m.set a.b ⟨false, some (.href c)⟩).set a.k ⟨false, some (.int es.length)⟩)
      (.edit a.thru a.b (.push a.c)) (.ok (Ma.set o ⟨true, some T1⟩) .skip))
    (hrepl2 : A2.Repl (.node t c d' (es ++ [.int z])) (.node t c d' es) T1 T2) :
    Run P m (vecRegrowForm a)
      (.ok { Ma with st := A2.upd m.st o (some ⟨true, some T2⟩) } a.rest) := by
  obtain ⟨hb, hk, hbk, hbor, ho, hsub, hac, had, hcd, hc⟩ := hp
  have hob : o ≠ a.b := fun e => by rw [e, hb] at ho; cases ho
  have hok : o ≠ a.k := fun e => by rw [e, hk] at ho; cases ho
  -- the store after the two bindings
  have hk1 : (m.set a.b ⟨false, some (.href c)⟩).st a.k = none := by
    simp [A2.Mem.set, A2.upd, Ne.symm hbk, hk]
  have hvec : A2.VecOf (m.set a.b ⟨false, some (.href c)⟩) a.b t c d es :=
    ⟨hac, had, Or.inr ⟨by simp [A2.Mem.set, A2.upd],
      Or.inl ⟨o, T, by simp [A2.Mem.set, A2.upd, hob, ho], hsub, t, d, es, rfl⟩⟩⟩
  -- the truncation, from the store the push left
  have hk3 : (Ma.set o ⟨true, some T1⟩).st a.k = some ⟨false, some (.int es.length)⟩ := by
    simp [A2.Mem.set, A2.upd, hst, Ne.symm hok]
  have hb3 : (Ma.set o ⟨true, some T1⟩).st a.b = some ⟨false, some (.href c)⟩ := by
    simp [A2.Mem.set, A2.upd, hst, Ne.symm hob, hbk]
  have hno3 : A2.NodeOf (Ma.set o ⟨true, some T1⟩) a.b o T1 t c d' (es ++ [.int z]) :=
    ⟨hac', had', by simp [A2.Mem.set, A2.upd], Or.inr ⟨hb3, repl_sub hrepl2⟩⟩
  have hfr : A2.FreesL (Ma.set o ⟨true, some T1⟩).alloc ((es ++ [A2.Val.int z]).drop es.length)
      (Ma.set o ⟨true, some T1⟩).alloc := by
    rw [List.drop_left]; exact .cons .int .nil
  have hrepl3 : A2.Repl (.node t c d' (es ++ [.int z]))
      (.node t c d' ((es ++ [A2.Val.int z]).take es.length)) T1 T2 := by
    rw [List.take_left]; exact hrepl2
  have htrunc := A2.Step.editTrunc (P := P) (b := a.thru) (.var hk3) hno3 hfr hrepl3
  -- the body of `k`'s scope: push, then truncate
  have hbody := (Run.more (.seqL hpush) (.one .seqSkip)).trans (.one htrunc)
  -- `k`'s scope ends, then `b`'s
  have hkend := hbody.scopeIn (x := a.k) |>.trans (.one (.scopeSkip
    (sl := ⟨false, some (.int es.length)⟩)
    (by simp [A2.Mem.set, A2.upd, hst, Ne.symm hok]) .borrowed))
  have hlet := Run.more (.letv hk1 (.expr (.len hvec))) hkend
  have hbend := hlet.scopeIn (x := a.b) |>.trans (.one (.scopeSkip
    (sl := ⟨false, some (.href c)⟩)
    (by simp [A2.Mem.set, A2.Mem.remove, A2.upd, hst, Ne.symm hob, hbk]) .borrowed))
  have hall := (Run.more (.letv hb hbor) hbend).withRest (b := a.rest)
  -- the store it ends in
  refine cast ?_ hall
  congr 2
  obtain ⟨al, ni, nv, st, bl, gl, tk⟩ := Ma
  simp only [A2.Mem.set, A2.Mem.remove] at hst ⊢
  subst hst
  congr 1
  funext y
  simp only [A2.upd]
  by_cases hyb : y = a.b
  · rw [ite_eq_left hyb, hyb, ite_eq_right (Ne.symm hob), hb]
  · rw [ite_eq_right hyb]
    by_cases hyk : y = a.k
    · rw [ite_eq_left hyk, hyk, ite_eq_right (Ne.symm hok), hk]
    · rw [ite_eq_right hyk]
      by_cases hyo : y = o
      · simp [hyo]
      · simp [hyo, hyk, hyb]

/-- The form's run.  With `re` the push reallocates: the buffer address
    ends and the next fresh one begins; without, the store's allocation map
    is unchanged.  Either way the slot `o` owns the tree with the node's
    elements as they were, at the buffer address `d'`. -/
private theorem regrow_run {P : A2.Prog} {a : Operands} {m : A2.Mem} {t : A2.Ty}
    {c d z : Nat} {es : List A2.Val} {o : A2.Var} {T : A2.Val}
    (hp : RegrowPre a m t c d es o T z) (re : Bool) :
    ∃ T' d' M, A2.Repl (.node t c d es) (.node t c d' es) T T' ∧
      Run P m (vecRegrowForm a) (.ok (M.set o ⟨true, some T'⟩) a.rest) ∧
      ((re = false ∧ d' = d ∧ M = m) ∨
       (re = true ∧ d' = m.nid ∧
        M = { m with alloc := A2.upd (A2.upd m.alloc d false) m.nid true, nid := m.nid + 1 })) := by
  have hob : o ≠ a.b := fun e => by have := hp.ho; rw [e, hp.hb] at this; cases this
  have hok : o ≠ a.k := fun e => by have := hp.ho; rw [e, hp.hk] at this; cases this
  have hcb : a.c ≠ a.b := fun e => by have := hp.hc; rw [e, hp.hb] at this; cases this
  have hck : a.c ≠ a.k := fun e => by have := hp.hc; rw [e, hp.hk] at this; cases this
  -- the store after the two bindings, and what the push reads of it
  have hc2 : ((m.set a.b ⟨false, some (.href c)⟩).set a.k ⟨false, some (.int es.length)⟩).st a.c
      = some ⟨false, some (.int z)⟩ := by
    simp [A2.Mem.set, A2.upd, hcb, hck, hp.hc]
  have htake := A2.TakeVal.bor hc2 (fun k hs => by cases hs)
  have hno : A2.NodeOf ((m.set a.b ⟨false, some (.href c)⟩).set a.k ⟨false, some (.int es.length)⟩)
      a.b o T t c d es :=
    ⟨hp.hac, hp.had, by simp [A2.Mem.set, A2.upd, hob, hok, hp.ho],
      Or.inr ⟨by simp [A2.Mem.set, A2.upd, hp.hbk], hp.hsub⟩⟩
  cases re with
  | false =>
    obtain ⟨T1, hr1⟩ := repl_exists hp.hsub (.node t c d (es ++ [.int z]))
    obtain ⟨T2, hr2, hr02⟩ := repl_again hr1 (.node t c d es)
    have hrun := regrow_tail (P := P) hp rfl hp.hac hp.had (.editPush htake hno hr1) hr2
    exact ⟨T2, d, m, hr02, hrun, Or.inl ⟨rfl, rfl, rfl⟩⟩
  | true =>
    obtain ⟨T1, hr1⟩ := repl_exists hp.hsub (.node t c m.nid (es ++ [.int z]))
    obtain ⟨T2, hr2, hr02⟩ := repl_again hr1 (.node t c m.nid es)
    have hac' : A2.upd (A2.upd m.alloc d false) m.nid true c = true := by
      simp only [A2.upd]
      by_cases h1 : c = m.nid
      · rw [ite_eq_left h1]
      · rw [ite_eq_right h1, ite_eq_right hp.hcd]; exact hp.hac
    have hrun := regrow_tail (P := P) (d' := m.nid)
      (Ma := { (m.set a.b ⟨false, some (.href c)⟩).set a.k ⟨false, some (.int es.length)⟩ with
                alloc := A2.upd (A2.upd m.alloc d false) m.nid true, nid := m.nid + 1 })
      hp rfl hac' (by simp [A2.upd]) (.editPushRealloc htake hno hr1) hr2
    exact ⟨T2, m.nid, { m with alloc := A2.upd (A2.upd m.alloc d false) m.nid true, nid := m.nid + 1 },
      hr02, hrun, Or.inr ⟨rfl, rfl, rfl⟩⟩

/-- What both rows give of the A2 side and of the relation: the slot that
    owned the node's tree owns it with the node at the buffer address `d'`,
    the old one or a fresh one, and the heap stands for the allocation map
    the run leaves, the control block for that node.  The map of that
    relation is the one the call began with at every address but the old
    buffer address and the new one: no other block changes what stands for
    it, so what another `Vec` was related by still relates it.  And A2's
    buffer address moves exactly when the model moves the buffer
    (`bufMoved`): the node keeps its address where the model keeps the
    block, makes the first one or frees it, and takes the fresh address,
    the old one retired, only where the model reallocated. -/
def vecRegrowPost (a : Operands) (m : A2.Mem) (s : VecSt) (r : Heap A2.Val × RVec)
    (res : A2.Res) : Prop :=
  ∃ o T T' d' M, m.st o = some ⟨true, some T⟩ ∧
    A2.Repl (.node s.t s.c s.d s.es) (.node s.t s.c d' s.es) T T' ∧
    res = .ok (M.set o ⟨true, some T'⟩) a.rest ∧
    ((d' = s.d ∧ M = m ∧ ¬ bufMoved s.h s.rv r.2) ∨
     (d' = m.nid ∧
      M = { m with alloc := A2.upd (A2.upd m.alloc s.d false) m.nid true, nid := m.nid + 1 } ∧
      bufMoved s.h s.rv r.2)) ∧
    ∃ ψ', Sim ψ' M.alloc M.nid r.1 ∧ (∀ i, i ≠ s.d → i ≠ d' → ψ' i = s.ψ i) ∧
      VRel ψ' r.1 r.2 s.c d' s.es

def vecRegrowPre (a : Operands) (m : A2.Mem) (s : VecSt) : Prop :=
  (∃ o T z, RegrowPre a m s.t s.c s.d s.es o T z) ∧
  Sim s.ψ m.alloc m.nid s.h ∧ VRel s.ψ s.h s.rv s.c s.d s.es

/-- The three ways a model operation leaves the buffer, each with the A2
    run that goes with it: kept (or none before and after); the first
    buffer, for the address the node has; or reallocated. -/
private theorem regrow_cases {P : A2.Prog} {a : Operands} {m : A2.Mem} {s : VecSt}
    {h' : Heap A2.Val} {v' : RVec} (hp : vecRegrowPre a m s) (hr' : Rep h' v' s.es)
    (hcase :
      (v'.data = s.rv.data ∧ h'.live = s.h.live ∧ h'.nid = s.h.nid) ∨
      (s.rv.data = none ∧ v'.data = some s.h.nid ∧
        h'.live = upd s.h.live s.h.nid true ∧ h'.nid = s.h.nid + 1) ∨
      (∃ b, s.rv.data = some b ∧ v'.data = none ∧
        h'.live = upd s.h.live b false ∧ h'.nid = s.h.nid) ∨
      (∃ b, s.rv.data = some b ∧ v'.data = some s.h.nid ∧
        h'.live = upd (upd s.h.live b false) s.h.nid true ∧ h'.nid = s.h.nid + 1)) :
    ∃ res, Run P m (vecRegrowForm a) res ∧ vecRegrowPost a m s (h', v') res := by
  obtain ⟨⟨o, T, z, hpre⟩, hs, hr, hdat, hpc, hcd⟩ := hp
  rcases hcase with ⟨hd', hl, hn⟩ | ⟨hnone, hd', hl, hn⟩ | ⟨b, hsome, hd', hl, hn⟩ |
      ⟨b, hsome, hd', hl, hn⟩
  · obtain ⟨T', d', M, hrepl, hrun, hM⟩ := regrow_run (P := P) hpre false
    rcases hM with ⟨_, rfl, rfl⟩ | ⟨hf, _, _⟩
    · have hkeep : ¬ bufMoved s.h s.rv v' := fun ⟨b, hb, hf⟩ => by
        -- the block the model keeps is one of the heap's, below the fresh one
        have h1 : s.ψ s.d = some b := hdat.symm.trans hb
        have h2 := (hs.low s.d b h1).2
        have h3 : b = s.h.nid := Option.some.inj ((hb.symm.trans hd'.symm).trans hf)
        omega
      exact ⟨_, hrun, o, T, T', _, _, hpre.ho, hrepl, rfl, Or.inl ⟨rfl, rfl, hkeep⟩, s.ψ,
        hs.congr hl hn, fun _ _ _ => rfl, hr', hd'.trans hdat, hpc, hcd⟩
    · cases hf
  · obtain ⟨T', d', M, hrepl, hrun, hM⟩ := regrow_run (P := P) hpre false
    rcases hM with ⟨_, rfl, rfl⟩ | ⟨hf, _, _⟩
    · have hpsi : s.ψ s.d = none := hdat.symm.trans hnone
      have hkeep : ¬ bufMoved s.h s.rv v' := fun ⟨b, hb, _⟩ => by rw [hnone] at hb; cases hb
      refine ⟨_, hrun, o, T, T', _, _, hpre.ho, hrepl, rfl, Or.inl ⟨rfl, rfl, hkeep⟩,
        upd s.ψ s.d (some s.h.nid), hs.allocB hpre.had hpsi hl hn,
        fun i hi _ => by simp [upd, hi], hr', by simp [upd, hd'], ?_, hcd⟩
      simp only [upd]; rw [ite_eq_right hcd]; exact hpc
    · cases hf
  · obtain ⟨T', d', M, hrepl, hrun, hM⟩ := regrow_run (P := P) hpre false
    rcases hM with ⟨_, rfl, rfl⟩ | ⟨hf, _, _⟩
    · have hpsi : s.ψ s.d = some b := hdat.symm.trans hsome
      have hkeep : ¬ bufMoved s.h s.rv v' := fun ⟨_, _, hf⟩ => by rw [hd'] at hf; cases hf
      refine ⟨_, hrun, o, T, T', _, _, hpre.ho, hrepl, rfl, Or.inl ⟨rfl, rfl, hkeep⟩,
        upd s.ψ s.d none, hs.unmap hpsi hl hn, fun i hi _ => by simp [upd, hi], hr',
        by simp [upd, hd'], ?_, hcd⟩
      simp only [upd]; rw [ite_eq_right hcd]; exact hpc
    · cases hf
  · obtain ⟨T', d', M, hrepl, hrun, hM⟩ := regrow_run (P := P) hpre true
    rcases hM with ⟨hf, _, _⟩ | ⟨_, rfl, rfl⟩
    · cases hf
    · have hpsi : s.ψ s.d = some b := hdat.symm.trans hsome
      have hcn : s.c ≠ m.nid := by have := hs.below _ hpre.hac; omega
      refine ⟨_, hrun, o, T, T', _, _, hpre.ho, hrepl, rfl, Or.inr ⟨rfl, rfl, b, hsome, hd'⟩,
        upd s.ψ m.nid (some s.h.nid), hs.realloc hpsi hl hn, fun i _ hi => by simp [upd, hi], hr',
        by simp [upd, hd'], ?_, hcn⟩
      simp only [upd]; rw [ite_eq_right hcn]; exact hpc

/-- `vec_reserve` keeps the allocation map in step with an A2 store of the
    same addresses (the model's three cases; `vec_reserve_refines` is the
    statement against A2's steps). -/
theorem vec_reserve_agree {m : A2.Mem} {h : Heap α} {v : RVec} {es : List α} (n : Nat)
    (ha : Agree2 m h) (hw : h.WF) (hr : Rep h v es) :
    ∃ h' v', reserveE h v n = some (h', v') ∧ Rep h' v' es ∧ h'.WF ∧
      v.len + n ≤ v'.cap ∧ v'.len = v.len ∧
      ((v'.data = v.data ∧ Agree2 m h') ∨
       (v.data = none ∧ v'.data = some m.nid ∧
        Agree2 { m with alloc := A2.upd m.alloc m.nid true, nid := m.nid + 1 } h') ∨
       (∃ d, v.data = some d ∧ v'.data = some m.nid ∧
        Agree2 { m with alloc := A2.upd (A2.upd m.alloc d false) m.nid true, nid := m.nid + 1 } h')) := by
  have hlc := hr.2.1
  unfold reserveE
  by_cases hc : n > 0 ∧ v.cap - v.len < n
  · rw [ite_eq_left hc]
    obtain ⟨h1, v1, he, hr1, hw1, hroom, hlen, hbuf⟩ := growToE_ok (need := v.len + n) hw hr
    refine ⟨h1, v1, he, hr1, hw1, hroom, hlen, ?_⟩
    obtain ⟨hal, hn⟩ := ha
    rcases hbuf with ⟨rfl, rfl⟩ | ⟨hd1, hn1, hl1, _⟩
    · exact Or.inl ⟨rfl, ⟨hal, hn⟩⟩
    · cases hd : v.data with
      | none =>
        rw [hd] at hl1
        refine Or.inr (Or.inl ⟨rfl, by rw [hd1, hn], ?_, ?_⟩)
        · show A2.upd m.alloc m.nid true = h1.live
          rw [hl1, hal, hn]; rfl
        · show m.nid + 1 = h1.nid
          rw [hn1, hn]
      | some d =>
        rw [hd] at hl1
        refine Or.inr (Or.inr ⟨d, rfl, by rw [hd1, hn], ?_, ?_⟩)
        · show A2.upd (A2.upd m.alloc d false) m.nid true = h1.live
          rw [hl1, hal, hn]; rfl
        · show m.nid + 1 = h1.nid
          rw [hn1, hn]
  · rw [ite_eq_right hc]
    exact ⟨h, v, rfl, hr, hw, by omega, rfl, Or.inl ⟨rfl, ha⟩⟩

/-- `vec_shrink_to_fit__`: keep the buffer when `len = cap`, free it when
    `len = 0`, otherwise reallocate to exact capacity `len`. -/
def shrinkToFit (h : Heap α) (v : RVec) : Option (Heap α × RVec) :=
  if v.len = v.cap then some (h, v)
  else if v.len = 0 then (free h v).map fun h' => (h', ⟨none, 0, 0⟩)
  else match v.data with
    | none => none
    | some d => (h.realloc d v.len).map fun (h', d') => (h', ⟨some d', v.len, v.len⟩)

theorem vec_shrink_to_fit_agree {m : A2.Mem} {h : Heap α} {v : RVec} {es : List α}
    (ha : Agree2 m h) (hw : h.WF) (hr : Rep h v es) :
    ∃ h' v', shrinkToFit h v = some (h', v') ∧ Rep h' v' es ∧ h'.WF ∧ v'.cap = v'.len ∧
      ((v'.data = v.data ∧ Agree2 m h') ∨
       (∃ d, v.data = some d ∧ v'.data = none ∧ es = [] ∧
        Agree2 { m with alloc := A2.upd m.alloc d false } h') ∨
       (∃ d, v.data = some d ∧ v'.data = some m.nid ∧
        Agree2 { m with alloc := A2.upd (A2.upd m.alloc d false) m.nid true, nid := m.nid + 1 } h')) := by
  have hl : v.len = es.length := hr.1
  have hlc : v.len ≤ v.cap := hr.2.1
  unfold shrinkToFit
  by_cases heq : v.len = v.cap
  · rw [ite_eq_left heq]
    exact ⟨h, v, rfl, hr, hw, heq.symm, Or.inl ⟨rfl, ha⟩⟩
  · rw [ite_eq_right heq]
    cases hd : v.data with
    | none =>
      have h0 := rep_none hr hd
      omega
    | some d =>
      obtain ⟨hld, hsz, hcell⟩ := rep_some hr hd
      by_cases hz : v.len = 0
      · rw [ite_eq_left hz]
        have hes : es = [] := List.eq_nil_of_length_eq_zero (by omega)
        subst hes
        refine ⟨{ h with live := upd h.live d false }, ⟨none, 0, 0⟩,
          by simp [free, hd, Heap.free, hld], ⟨rfl, Nat.le_refl 0, by simp⟩, ?_, rfl,
          Or.inr (Or.inl ⟨d, rfl, rfl, rfl, ?_, ha.2⟩)⟩
        · intro b hb
          show (upd h.live d false) b = false
          simp only [upd]
          split
          · rfl
          · exact hw b hb
        · show A2.upd m.alloc d false = upd h.live d false
          rw [ha.1]; rfl
      · rw [ite_eq_right hz]
        have hdn : d ≠ h.nid := fun e => by
          subst e; rw [hw h.nid (Nat.le_refl _)] at hld; exact absurd hld (by simp)
        refine ⟨{ live := upd (upd h.live d false) h.nid true,
                  size := upd h.size h.nid v.len,
                  cell := upd h.cell h.nid (fun i => if i < h.size d ∧ i < v.len then h.cell d i else none),
                  nid := h.nid + 1 },
                ⟨some h.nid, v.len, v.len⟩,
                by simp [Heap.realloc, hld], ?_, ?_, rfl, Or.inr (Or.inr ⟨d, rfl, by rw [ha.2], ?_, ?_⟩)⟩
        · refine ⟨hl, Nat.le_refl _, ?_⟩
          simp only [upd, ↓reduceIte, true_and]
          intro i hi
          rw [ite_eq_left (by omega)]
          exact hcell i hi
        · intro b hb
          dsimp only at hb
          show (upd (upd h.live d false) h.nid true) b = false
          simp only [upd]
          rw [ite_eq_right (by omega)]
          split
          · rfl
          · exact hw b (by omega)
        · show A2.upd (A2.upd m.alloc d false) m.nid true = upd (upd h.live d false) h.nid true
          rw [ha.1, ha.2]; rfl
        · show m.nid + 1 = h.nid + 1
          rw [ha.2]

/-- `vec_reserve__`'s form: the regrow, or the panic of the runtime's size
    checks. Which one runs is a number the model does not track (`.any`):
    the checks are on `i64` counts and byte sizes, which A2 does not have. -/
def vecReserveForm (a : Operands) : A2.Stmt :=
  seqS (.ite .any (.letv a.b (.borrow a.v) (.letv a.k (.expr (.len a.b))
    (.seq (.edit a.thru a.b (.push a.c)) (.edit a.thru a.b (.trunc (.var a.k)))))) .panic) a.rest

/-- A run of a call's statement is a run of it under `.ite .any … .panic`,
    one step on. -/
theorem Run.iteAny {P : A2.Prog} {m : A2.Mem} {X rest : A2.Stmt} {r : A2.Res}
    (h : Run P m (seqS X rest) r) : Run P m (seqS (.ite .any X .panic) rest) r := by
  cases rest <;> first
    | exact .more (.iteT (n := 1) .any Nat.one_ne_zero) h
    | exact .more (.seqL (.iteT (n := 1) .any Nat.one_ne_zero)) h

/-- …and its other arm panics with the store as it is. -/
theorem Run.itePanic {P : A2.Prog} {m : A2.Mem} {X rest : A2.Stmt} :
    Run P m (seqS (.ite .any X .panic) rest) (.panic m) := by
  cases rest <;> first
    | exact .more (.iteF .any) (.one .panic)
    | exact .more (.seqL (.iteF .any)) (.one (.seqP .panic))

/-- `vec_put`: `vec_set`'s store after the length check, whose failure is a
    panic before anything changes. -/
def vecPutForm (a : Operands) : A2.Stmt :=
  seqS (.ite .any (.letv a.b (.borrow a.v) (.edit a.thru a.b (.set a.i a.e))) .panic) a.rest

/-- `vec_put` as the runtime runs it: in range, `vec_set`'s run (`some`);
    out of range, the panic (`none`). -/
def vecPutOp (a : Operands) (s : VecSt × Nat × A2.Val) : Option (Option (Bool × Heap A2.Val)) :=
  if s.2.1 < s.1.rv.len then (vecSetOp a s).map some else some none

def vecPutPost (a : Operands) (m : A2.Mem) (s : VecSt × Nat × A2.Val)
    (r : Option (Bool × Heap A2.Val)) (res : A2.Res) : Prop :=
  match r with
  | some r => s.2.1 < s.1.es.length ∧ vecSetPost a m s r res
  | none => s.1.es.length ≤ s.2.1 ∧ res = .panic m

/-- `vec_put__`, against A2's step (AGORA-1102): in range it is
    `vec_set_refines`'s store, one step on (`.ite .any`); out of range the
    model panics where A2's other arm does, with the store as it was. -/
theorem vec_put_refines : Refines vecPutForm vecSetPre vecPutOp vecPutPost := by
  refine ⟨fun P a m s hp => ?_⟩
  have hl : s.1.rv.len = s.1.es.length := hp.2.2.2.2.2.1.1
  by_cases hn : s.2.1 < s.1.es.length
  · obtain ⟨r, res, he, hrun, hpost⟩ := vec_set_run (P := P) hp
    exact ⟨some r, res, by simp [vecPutOp, hl, hn, he], Run.iteAny hrun, hn, hpost⟩
  · exact ⟨none, .panic m, by simp [vecPutOp, hl, hn], Run.itePanic, by omega, rfl⟩

/-- Off the growth path, or with both checks passed, `reserveZ` is
    `reserveE`. -/
theorem reserveZ_eq {α : Type} {h : Heap α} {v : RVec} {n z : Nat}
    (hc : ¬ (n > 0 ∧ v.cap - v.len < n) ∨
      ((countAdd v.len n).isSome ∧ (allocSize z (growCapE v.cap (v.len + n))).isSome)) :
    reserveZ z h v n = reserveE h v n := by
  unfold reserveZ
  by_cases hg : n > 0 ∧ v.cap - v.len < n
  · rw [ite_eq_left hg]
    rcases hc with hc | ⟨h1, h2⟩
    · exact absurd hg hc
    obtain ⟨a, ha⟩ := Option.isSome_iff_exists.mp h1
    obtain ⟨b, hb⟩ := Option.isSome_iff_exists.mp h2
    rw [ha]
    generalize allocSize z (growCapE v.cap (v.len + n)) = A at hb
    subst hb; rfl
  · rw [ite_eq_right hg]

/-- `vec_reserve` for elements of `z` bytes, as the runtime runs it
    (B8's `reserveZ`): `none` inside is the panic of a size check. -/
def vecReserveOp (_ : Operands) (s : VecSt × Nat × Nat) : Option (Option (Heap A2.Val × RVec)) :=
  some (reserveZ s.2.2 s.1.h s.1.rv s.2.1)

/-- `vec_reserve__`, against A2's steps (AGORA-1072, AGORA-1081).  The
    model is the runtime's, size checks included (`reserveZ`, for elements
    of `z` bytes).  When a check refuses (the count `len + n` past `i64`,
    or the byte size of the capacity the growth rounds it to), the runtime
    panics before it changes anything, and so does the A2 form: its panic
    arm, from the same store.  Otherwise the model's reserve does not go
    wrong and leaves room for `n` more with the same elements; the A2 form
    runs its regrow, its push reallocating exactly when the model does.
    The buffer is kept, or is the first one (for the address the node
    has), or both sides reallocate.  (Of the growths here only this one
    checks a size: a push's and an append's, `vec_push__`, `string_from`,
    `string_push_str`, go through `__vec_grow_to`, whose count is of
    elements that exist, with no check and no panic: `growTo_bytes_fit`.) -/
theorem vec_reserve_refines :
    Refines vecReserveForm (fun a m (s : VecSt × Nat × Nat) => vecRegrowPre a m s.1) vecReserveOp
      (fun a m s r res => match r with
        | none => res = .panic m ∧ s.2.1 > 0 ∧ s.1.rv.cap - s.1.rv.len < s.2.1 ∧
            (countAdd s.1.rv.len s.2.1 = none ∨
              allocSize s.2.2 (growCapE s.1.rv.cap (s.1.rv.len + s.2.1)) = none)
        | some r => vecRegrowPost a m s.1 r res ∧ s.1.rv.len + s.2.1 ≤ r.2.cap ∧
            r.2.len = s.1.rv.len) := by
  refine ⟨fun P a m s hp => ?_⟩
  obtain ⟨vs, n, z⟩ := s
  by_cases hpan : n > 0 ∧ vs.rv.cap - vs.rv.len < n ∧
      (countAdd vs.rv.len n = none ∨ allocSize z (growCapE vs.rv.cap (vs.rv.len + n)) = none)
  · obtain ⟨hn, hroom, hck⟩ := hpan
    have hz : reserveZ z vs.h vs.rv n = none := by
      rcases hck with hc | hc
      · unfold reserveZ; rw [ite_eq_left ⟨hn, hroom⟩, hc]
      · exact reserveZ_size_overflow z ⟨hn, hroom⟩ hc
    exact ⟨none, .panic m, by simp [vecReserveOp, hz], Run.itePanic, rfl, hn, hroom, hck⟩
  · have heq : reserveZ z vs.h vs.rv n = reserveE vs.h vs.rv n := by
      apply reserveZ_eq
      by_cases hg : n > 0 ∧ vs.rv.cap - vs.rv.len < n
      · refine .inr ⟨?_, ?_⟩
        · cases hc : countAdd vs.rv.len n
          · exact absurd ⟨hg.1, hg.2, .inl hc⟩ hpan
          · rfl
        · cases hc : allocSize z (growCapE vs.rv.cap (vs.rv.len + n))
          · exact absurd ⟨hg.1, hg.2, .inr hc⟩ hpan
          · rfl
      · exact .inl hg
    obtain ⟨h', v', he, hr', _, hroom, hlen, hcase⟩ :=
      vec_reserve_agree (m := { m with alloc := vs.h.live, nid := vs.h.nid }) n ⟨rfl, rfl⟩
        hp.2.1.wf hp.2.2.1
    have hc : (v'.data = vs.rv.data ∧ h'.live = vs.h.live ∧ h'.nid = vs.h.nid) ∨
        (vs.rv.data = none ∧ v'.data = some vs.h.nid ∧
          h'.live = upd vs.h.live vs.h.nid true ∧ h'.nid = vs.h.nid + 1) ∨
        (∃ b, vs.rv.data = some b ∧ v'.data = none ∧
          h'.live = upd vs.h.live b false ∧ h'.nid = vs.h.nid) ∨
        (∃ b, vs.rv.data = some b ∧ v'.data = some vs.h.nid ∧
          h'.live = upd (upd vs.h.live b false) vs.h.nid true ∧ h'.nid = vs.h.nid + 1) := by
      rcases hcase with ⟨hd, hl, hn⟩ | ⟨hnone, hd, hl, hn⟩ | ⟨d, hsome, hd, hl, hn⟩
      · exact Or.inl ⟨hd, hl.symm, hn.symm⟩
      · exact Or.inr (Or.inl ⟨hnone, hd, hl.symm, hn.symm⟩)
      · exact Or.inr (Or.inr (Or.inr ⟨d, hsome, hd, hl.symm, hn.symm⟩))
    obtain ⟨res, hrun, hpost⟩ := regrow_cases (P := P) hp hr' hc
    exact ⟨some (h', v'), res, by simp [vecReserveOp, heq, he], Run.iteAny hrun, hpost, hroom, hlen⟩

/-- (AGORA-1187) `vec_with_cap` (`stdlib/core/vec.nu`): an empty control
    block, `vec_new`'s node, whose buffer is grown at once to hold `n`
    (`__vec_grow` of `n` on a block with no room: `vec_reserve`'s growth of
    an empty `Vec`, its size check included). The A2 form: the size check's
    panic first, else `vec_new`'s binding of `x` and `vec_reserve`'s regrow
    of it (a push through a borrow of `x`, then a cut back), in `x`'s scope.
    (The runtime allocates the 24-byte control block before the check, as
    `vec_new` does: that block is not in the model.) -/
def vecWithCapForm (a : Operands) : A2.Stmt :=
  .ite .any (.letv a.x (.new a.T) (vecRegrowForm { a with v := a.x })) .panic

/-- Before the call: `x`, `b` and `k` unbound and apart, the number `c`
    holds bound (the push's operand), and the model's heap standing for the
    store. `s` is the block map, the heap, the count `n` and the element's
    size `z`. -/
structure WithCapPre (a : Operands) (m : A2.Mem) (s : (Nat → Option Nat) × Heap A2.Val × Nat × Nat) :
    Prop where
  hx : m.st a.x = none
  hs : Sim s.1 m.alloc m.nid s.2.1
  hb : m.st a.b = none
  hk : m.st a.k = none
  hbk : a.b ≠ a.k
  hxb : a.x ≠ a.b
  hxk : a.x ≠ a.k
  hxc : a.x ≠ a.c
  hc : ∃ zc, m.st a.c = some ⟨false, some (.int zc)⟩

/-- `vec_with_cap` as the runtime runs it: `vec_reserve`'s growth of an
    empty control block (`reserveZ`); `none` inside is the size check's
    panic. -/
def vecWithCapOp (_ : Operands) (s : (Nat → Option Nat) × Heap A2.Val × Nat × Nat) :
    Option (Option (Heap A2.Val × RVec)) :=
  some (reserveZ s.2.2.2 s.2.1 vecNew s.2.2.1)

/-- The store `vec_new`'s binding of `x` leaves (`vecNewPost`'s). -/
def withCapMem (a : Operands) (m : A2.Mem) : A2.Mem :=
  ({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 } : A2.Mem).set
    a.x ⟨true, some (.node a.T m.nid (m.nid + 1) [])⟩

/-- After it: the panic, from the store as it was, where a size check
    refuses; else `vec_reserve`'s regrow of the new node, from the store
    `vec_new` leaves, its result inside `x`'s scope. -/
def WithCapPost (a : Operands) (m : A2.Mem) (s : (Nat → Option Nat) × Heap A2.Val × Nat × Nat)
    (r : Option (Heap A2.Val × RVec)) (res : A2.Res) : Prop :=
  match r with
  | none => res = .panic m ∧ s.2.2.1 > 0 ∧
      (countAdd 0 s.2.2.1 = none ∨ allocSize s.2.2.2 (growCapE 0 (0 + s.2.2.1)) = none)
  | some r => ∃ res2, vecRegrowPost { a with v := a.x } (withCapMem a m)
        ⟨s.1, s.2.1, vecNew, a.T, m.nid, m.nid + 1, []⟩ r res2 ∧
      (∀ M t, res2 = .ok M t → res = .ok M (.scope a.x t)) ∧ s.2.2.1 ≤ r.2.cap ∧ r.2.len = 0

/-- `vec_with_cap__`, against A2's steps (AGORA-1187): `vec_new_refines`'s
    binding, then `vec_reserve_refines`'s regrow of the new node, the
    reserve's model run on `vec_new`'s empty control block. Where a size
    check refuses, both sides panic before anything changes. -/
theorem vec_with_cap_refines : Refines vecWithCapForm WithCapPre vecWithCapOp WithCapPost := by
  refine ⟨fun P a m s hp => ?_⟩
  obtain ⟨ψ, h, n, z⟩ := s
  by_cases hpan : n > 0 ∧ (countAdd 0 n = none ∨ allocSize z (growCapE 0 (0 + n)) = none)
  · obtain ⟨hn, hck⟩ := hpan
    have hroom : vecNew.cap - vecNew.len < n := by simp [vecNew]; omega
    have hz : reserveZ z h vecNew n = none := by
      rcases hck with hc | hc
      · unfold reserveZ; rw [ite_eq_left ⟨hn, hroom⟩]; simp [vecNew, hc]
      · exact reserveZ_size_overflow z ⟨hn, hroom⟩ (by simpa [vecNew] using hc)
    exact ⟨none, .panic m, by simp [vecWithCapOp, hz], .more (.iteF .any) (.one .panic), rfl, hn, hck⟩
  · -- `vec_new`'s binding
    have hnew := vec_new_refines.run P { a with rest := vecRegrowForm { a with v := a.x } } m (ψ, h)
      ⟨hp.hx, hp.hs⟩
    obtain ⟨rv, res1, hop1, hrun1, hres1, hsim1, hvrel1⟩ := hnew
    simp only [vecNewOp, Option.some.injEq] at hop1
    subst hop1
    have hm1 : res1 = .ok (withCapMem a m) (.scope a.x (vecRegrowForm { a with v := a.x })) := by
      rw [hres1]; rfl
    obtain ⟨zc, hzc⟩ := hp.hc
    -- the regrow's precondition, on the new node
    have hpre : vecRegrowPre { a with v := a.x } (withCapMem a m)
        ⟨ψ, h, vecNew, a.T, m.nid, m.nid + 1, []⟩ := by
      refine ⟨⟨a.x, .node a.T m.nid (m.nid + 1) [], zc, ?_⟩, ?_, hvrel1⟩
      · refine ⟨?_, ?_, hp.hbk, ?_, ?_, .refl _, ?_, ?_, show m.nid ≠ m.nid + 1 by omega, ?_⟩
        · simp [withCapMem, A2.Mem.set, A2.upd, Ne.symm hp.hxb, hp.hb]
        · simp [withCapMem, A2.Mem.set, A2.upd, Ne.symm hp.hxk, hp.hk]
        · exact .borrowOwn (v := .node a.T m.nid (m.nid + 1) []) (by simp [withCapMem, A2.Mem.set, A2.upd])
        · simp [withCapMem, A2.Mem.set, A2.upd]
        · simp [withCapMem, A2.Mem.set, A2.upd]
        · simp [withCapMem, A2.Mem.set, A2.upd]
        · simp [withCapMem, A2.Mem.set, A2.upd, Ne.symm hp.hxc, hzc]
      · simpa [withCapMem, A2.Mem.set] using hsim1
    have heq : reserveZ z h vecNew n = reserveE h vecNew n := by
      apply reserveZ_eq
      by_cases hg : n > 0 ∧ vecNew.cap - vecNew.len < n
      · refine .inr ⟨?_, ?_⟩
        · cases hc : countAdd vecNew.len n
          · exact absurd ⟨hg.1, .inl (by simpa [vecNew] using hc)⟩ hpan
          · rfl
        · cases hc : allocSize z (growCapE vecNew.cap (vecNew.len + n))
          · exact absurd ⟨hg.1, .inr (by simpa [vecNew] using hc)⟩ hpan
          · rfl
      · exact .inl hg
    obtain ⟨h', v', he, hr', _, hroom, hlen, hcase⟩ :=
      vec_reserve_agree (m := { (withCapMem a m) with alloc := h.live, nid := h.nid }) n ⟨rfl, rfl⟩
        hpre.2.1.wf hpre.2.2.1
    have hc : (v'.data = vecNew.data ∧ h'.live = h.live ∧ h'.nid = h.nid) ∨
        (vecNew.data = none ∧ v'.data = some h.nid ∧
          h'.live = upd h.live h.nid true ∧ h'.nid = h.nid + 1) ∨
        (∃ b, vecNew.data = some b ∧ v'.data = none ∧
          h'.live = upd h.live b false ∧ h'.nid = h.nid) ∨
        (∃ b, vecNew.data = some b ∧ v'.data = some h.nid ∧
          h'.live = upd (upd h.live b false) h.nid true ∧ h'.nid = h.nid + 1) := by
      rcases hcase with ⟨hd, hl, hn⟩ | ⟨hnone, hd, hl, hn⟩ | ⟨d, hsome, hd, hl, hn⟩
      · exact Or.inl ⟨hd, hl.symm, hn.symm⟩
      · exact Or.inr (Or.inl ⟨hnone, hd, hl.symm, hn.symm⟩)
      · exact Or.inr (Or.inr (Or.inr ⟨d, hsome, hd, hl.symm, hn.symm⟩))
    obtain ⟨res2, hrun2, hpost2⟩ := regrow_cases (P := P) hpre hr' hc
    obtain ⟨o, T, T', d', M, _, _, hres2, _⟩ := id hpost2
    have hrun : Run P m (vecWithCapForm a) (.ok (M.set o ⟨true, some T'⟩) (.scope a.x a.rest)) := by
      have h1 := hm1 ▸ hrun1
      have h2 := (hres2 ▸ hrun2).scopeIn (x := a.x)
      exact .more (.iteT (n := 1) .any Nat.one_ne_zero) (h1.trans h2)
    refine ⟨some (h', v'), _, by simp [vecWithCapOp, heq, he], hrun, res2, hpost2, ?_, ?_, ?_⟩
    · intro M0 t hres; rw [hres2] at hres; cases hres; rfl
    · simpa [vecNew] using hroom
    · simpa [vecNew] using hlen

/-! ### `Box` (AGORA-1299): a one-value block, A2's `Vec` of one element

A `Box T` holds a pointer to a heap block of one `T` (`stdlib/core/box.nu`,
B13). Its block is what `Rep` says of a control block `⟨some p, 1, 1⟩`
with the one element: live, one cell, the value in it. So a `Box` stands
for an A2 node of one element, by the relation a `Vec` has (`VRel`).
`box_new` makes the node (`vec_new`'s binding) and puts the value in, its
block a fresh one of one cell; `box_get` lends element 0 (`vec_at`'s read);
`Box_drop` frees the block and drops the value (`vec_free`'s). A null box
(`box_null`, `box_zero`) is no such node: the translation does not take
them. -/

/-- `box_new x` as the runtime runs it: `nurl_alloc` of one cell, then the
    store of `x` (B13's `boxNew`, on the values the model holds). -/
def boxNewOp (_ : Operands) (s : (Nat → Option Nat) × Heap A2.Val × A2.Val) :
    Option (Heap A2.Val × RVec) :=
  ((s.2.1.alloc 1).1.store s.2.1.nid 0 s.2.2).map fun h2 => (h2, ⟨some s.2.1.nid, 1, 1⟩)

/-- The block `box_new` makes: one cell holding `x`, the only block that
    changes. -/
private theorem box_alloc_ok {h : Heap A2.Val} (x : A2.Val) (hw : h.WF) :
    ∃ h2, (h.alloc 1).1.store h.nid 0 x = some h2 ∧ Rep h2 ⟨some h.nid, 1, 1⟩ [x] ∧ h2.WF ∧
      h2.live = upd h.live h.nid true ∧ h2.nid = h.nid + 1 := by
  have hc : (h.alloc 1).1.live h.nid = true ∧ 0 < (h.alloc 1).1.size h.nid := by
    simp [Heap.alloc, upd]
  refine ⟨_, by unfold Heap.store; rw [if_pos hc], ?_, ?_, by simp [Heap.alloc], by simp [Heap.alloc]⟩
  · refine ⟨rfl, Nat.le_refl _, ?_, ?_, fun i hi => ?_⟩
    · simp [Heap.alloc, upd]
    · simp [Heap.alloc, upd]
    · simp at hi; subst hi; simp [Heap.alloc, upd]
  · intro b hb
    simp only [Heap.alloc] at hb ⊢
    simp only [upd]
    rw [ite_eq_right (by omega)]
    exact hw b (by omega)

def boxNewForm (a : Operands) : A2.Stmt := .letv a.x (.new a.T) (seqS (.push a.x a.e) a.rest)

/-- Before `box_new`: `x` unbound, the model's heap standing for the store,
    and the value `e` gives up (`TakeVal`) from the store `vec_new`'s binding
    of `x` leaves; `x` is not `e`. `s` is the block map, the heap and the
    value. -/
structure BoxNewPre (a : Operands) (m : A2.Mem) (s : (Nat → Option Nat) × Heap A2.Val × A2.Val) :
    Prop where
  hx : m.st a.x = none
  hs : Sim s.1 m.alloc m.nid s.2.1
  hxe : a.x ≠ a.e
  ht : ∃ m1, A2.TakeVal (withCapMem a m) a.e s.2.2 m1

/-- After it: `x` the node of the one value, inside `x`'s scope; its block
    the model's fresh one, for the node's buffer address. -/
def BoxNewPost (a : Operands) (m : A2.Mem) (s : (Nat → Option Nat) × Heap A2.Val × A2.Val)
    (r : Heap A2.Val × RVec) (res : A2.Res) : Prop :=
  ∃ m1, A2.TakeVal (withCapMem a m) a.e s.2.2 m1 ∧
    res = .ok (m1.set a.x ⟨true, some (.node a.T m.nid (m.nid + 1) [s.2.2])⟩) (.scope a.x a.rest) ∧
    r.2 = ⟨some s.2.1.nid, 1, 1⟩ ∧
    Sim (upd s.1 (m.nid + 1) (some s.2.1.nid)) m1.alloc m1.nid r.1 ∧
    VRel (upd s.1 (m.nid + 1) (some s.2.1.nid)) r.1 r.2 m.nid (m.nid + 1) [s.2.2]

/-- `box_new__`, against A2's steps (AGORA-1299): `vec_new_refines`'s
    binding, then A2's push of the value into the node, which has no buffer
    yet: the model's block of one cell stands for the node's buffer
    address (`Sim.allocB`), and holds the value. -/
theorem box_new_refines : Refines boxNewForm BoxNewPre boxNewOp BoxNewPost := by
  refine ⟨fun P a m s hp => ?_⟩
  obtain ⟨ψ, h, v⟩ := s
  obtain ⟨rv, res1, hop1, hrun1, hres1, hsim1, hvrel1⟩ :=
    vec_new_refines.run P { a with rest := seqS (.push a.x a.e) a.rest } m (ψ, h) ⟨hp.hx, hp.hs⟩
  simp only [vecNewOp, Option.some.injEq] at hop1
  subst hop1
  have hm1 : res1 = .ok (withCapMem a m) (.scope a.x (seqS (.push a.x a.e) a.rest)) := by
    rw [hres1]; rfl
  obtain ⟨m1, htk⟩ := hp.ht
  obtain ⟨hal, hnid⟩ := takeVal_alloc htk
  have hm1x : m1.st a.x = some ⟨true, some (.node a.T m.nid (m.nid + 1) [])⟩ := by
    cases htk with
    | own _ => simp [withCapMem, A2.Mem.set, A2.upd, hp.hxe]
    | bor _ _ => simp [withCapMem, A2.Mem.set, A2.upd]
  have hc : m1.alloc m.nid = true := by rw [hal]; simp [withCapMem, A2.Mem.set, A2.upd]
  have hd : m1.alloc (m.nid + 1) = true := by rw [hal]; simp [withCapMem, A2.Mem.set, A2.upd]
  have hstep := A2.Step.push (P := P) htk hm1x hc hd
  obtain ⟨h2, he, hr2, _, hl2, hn2⟩ := box_alloc_ok v hp.hs.wf
  have hd' : (withCapMem a m).alloc (m.nid + 1) = true := by simp [withCapMem, A2.Mem.set, A2.upd]
  have hpsi : ψ (m.nid + 1) = none := by
    have := hvrel1.2.1; simp [vecNew] at this; exact this.symm
  have hsim2 : Sim (upd ψ (m.nid + 1) (some h.nid)) (withCapMem a m).alloc (withCapMem a m).nid h2 := by
    have := (show Sim ψ (withCapMem a m).alloc (withCapMem a m).nid h by
      simpa [withCapMem, A2.Mem.set] using hsim1).allocB hd' hpsi hl2 hn2
    exact this
  refine ⟨(h2, ⟨some h.nid, 1, 1⟩), _, by simp [boxNewOp, he], ?_, m1, htk, rfl, rfl, ?_, ?_⟩
  · have h1 := hm1 ▸ hrun1
    have h2r := (Run.withRest (b := a.rest) (.one hstep)).scopeIn (x := a.x)
    exact h1.trans h2r
  · rw [hal, hnid]; exact hsim2
  · refine ⟨hr2, by simp [upd], ?_, by omega⟩
    simp only [upd]; rw [ite_eq_right (by omega)]
    have := hvrel1.2.2.1; exact this

/-- `box_get b` as the runtime runs it: the load of the block's one cell
    (B13's `boxGet`): `vec_at`'s read of element 0 of the `Vec` the box
    stands for (`get`, the bounds checked against its length, 1). -/
def boxGetOp (a : Operands) (s : VecSt × Nat) : Option (Option A2.Val) := vecAtOp a s

/-- `box_get__`, against A2's step (AGORA-1299): `vec_at_refines`, the box
    the `Vec` of its one element. -/
theorem box_get_refines : Refines vecAtForm vecAtPre boxGetOp vecAtPost := vec_at_refines

/-- `Box_drop b` as the runtime runs it: the value moved out and dropped,
    the block freed (B13's `boxInto`, then the drop): `vec_free`'s release
    of the `Vec` the box stands for and of its one element. -/
def boxDropOp (a : Operands) (s : VecSt) : Option (Heap A2.Val) := vecFreeOp a s

/-- `Box_drop__`, against A2's step (AGORA-1299): `vec_free_refines`. The
    translation calls no drop function: a `Box`'s binding ends at its
    scope's end, A2's release of a `Vec` there, so this is no row of
    `summaryTable` (whose rows are the calls C.Elab lowers). -/
theorem Box_drop_refines : Refines vecFreeForm vecFreePre boxDropOp vecFreePost := vec_free_refines

def vecShrinkOp (_ : Operands) (s : VecSt) : Option (Heap A2.Val × RVec) := shrinkToFit s.h s.rv

/-- `vec_shrink_to_fit__`, against A2's steps (AGORA-1072).  The model
    keeps a full buffer, frees the buffer of an empty `Vec` (A2 keeps the
    node's buffer address, which then has no block, as before the first
    push), or reallocates to the length, and the A2 form's push reallocates
    exactly in the last case.  The capacity is the length afterwards. -/
theorem vec_shrink_to_fit_refines :
    Refines vecRegrowForm vecRegrowPre vecShrinkOp
      (fun a m s r res => vecRegrowPost a m s r res ∧ r.2.cap = r.2.len) := by
  refine ⟨fun P a m s hp => ?_⟩
  obtain ⟨h', v', he, hr', _, hcap, hcase⟩ :=
    vec_shrink_to_fit_agree (m := { m with alloc := s.h.live, nid := s.h.nid }) ⟨rfl, rfl⟩
      hp.2.1.wf hp.2.2.1
  have hc : (v'.data = s.rv.data ∧ h'.live = s.h.live ∧ h'.nid = s.h.nid) ∨
      (s.rv.data = none ∧ v'.data = some s.h.nid ∧
        h'.live = upd s.h.live s.h.nid true ∧ h'.nid = s.h.nid + 1) ∨
      (∃ b, s.rv.data = some b ∧ v'.data = none ∧
        h'.live = upd s.h.live b false ∧ h'.nid = s.h.nid) ∨
      (∃ b, s.rv.data = some b ∧ v'.data = some s.h.nid ∧
        h'.live = upd (upd s.h.live b false) s.h.nid true ∧ h'.nid = s.h.nid + 1) := by
    rcases hcase with ⟨hd, hl, hn⟩ | ⟨d, hsome, hd, _, hl, hn⟩ | ⟨d, hsome, hd, hl, hn⟩
    · exact Or.inl ⟨hd, hl.symm, hn.symm⟩
    · exact Or.inr (Or.inr (Or.inl ⟨d, hsome, hd, hl.symm, hn.symm⟩))
    · exact Or.inr (Or.inr (Or.inr ⟨d, hsome, hd, hl.symm, hn.symm⟩))
  obtain ⟨res, hrun, hpost⟩ := regrow_cases (P := P) hp hr' hc
  exact ⟨(h', v'), res, he, hrun, hpost, hcap⟩

/-! ### Slice refinements (2) -/

/-- `slice_from_vec__`: a borrowed view over a `Vec`'s live buffer when
    allocated, or `none` (empty slice of length 0) when `v.data = none`. -/
def sliceFromVec (v : RVec) : Option VView :=
  v.data.map fun d => ⟨d, 0, v.len⟩

def sliceFromVecForm (a : Operands) : A2.Stmt := .letv a.x (.view a.v) a.rest

def sliceFromVecPre (a : Operands) (m : A2.Mem) (s : VecSt) : Prop :=
  VRel s.ψ s.h s.rv s.c s.d s.es ∧ m.st a.x = none ∧ A2.VecOf m a.v s.t s.c s.d s.es

def sliceFromVecOp (_ : Operands) (s : VecSt) : Option (Option VView) := some (sliceFromVec s.rv)

def sliceFromVecPost (a : Operands) (m : A2.Mem) (s : VecSt) (r : Option VView) (res : A2.Res) :
    Prop :=
  res = .ok (m.set a.x ⟨false, some (.view s.d 0 s.rv.len)⟩) (.scope a.x a.rest) ∧
  match r with
  | none => s.es = []
  | some w => s.ψ s.d = some w.blk ∧ w.off = 0 ∧ w.len = s.rv.len ∧ VRep s.h w s.es

/-- `slice_from_vec__`, against A2's step (AGORA-1072): the A2 form binds a
    view of the node's buffer over all its elements; the model's view is of
    the block that stands for that buffer address and sees the same list,
    and there is none for a `Vec` with no buffer yet, where the list is
    empty and the A2 view has length 0. -/
theorem slice_from_vec_refines :
    Refines sliceFromVecForm sliceFromVecPre sliceFromVecOp sliceFromVecPost := by
  refine ⟨fun P a m s ⟨⟨hr, hdat, _, _⟩, hx, hv⟩ => ⟨sliceFromVec s.rv, _, rfl,
    .one (.letv hx (.view hv)), by rw [hr.1], ?_⟩⟩
  cases hd : s.rv.data with
  | none =>
    have h0 := rep_none hr hd
    have hlc := hr.2.1
    have hl := hr.1
    have : sliceFromVec s.rv = none := by simp [sliceFromVec, hd]
    rw [this]
    exact List.eq_nil_of_length_eq_zero (by omega)
  | some b =>
    obtain ⟨hld, hsz, hcell⟩ := rep_some hr hd
    have hlc := hr.2.1
    have : sliceFromVec s.rv = some ⟨b, 0, s.rv.len⟩ := by simp [sliceFromVec, hd]
    rw [this]
    exact ⟨hdat ▸ hd, rfl, rfl, hr.1, hld, by show 0 + s.rv.len ≤ s.h.size b; omega, fun i hi => by
      show s.h.cell b (0 + i) = some s.es[i]; rw [Nat.zero_add]; exact hcell i hi⟩

def sliceLenForm (a : Operands) : A2.Stmt := .letv a.x (.expr (.slen a.w)) a.rest

/-- The model's view sees the A2 view's elements; or there is none (the
    view of a `Vec` with no buffer, `sliceFromVec`'s `none`), and the A2
    view is empty. -/
def sliceLenPre (a : Operands) (m : A2.Mem) (s : ViewSt) : Prop :=
  (match s.vw with
   | none => s.es = []
   | some w => VRep s.h w s.es) ∧
  m.st a.x = none ∧
  m.st a.w = some ⟨false, some (.view s.d s.o s.es.length)⟩

def sliceLenOp (_ : Operands) (s : ViewSt) : Option Nat :=
  some (match s.vw with
        | none => 0
        | some w => w.len)

def sliceLenPost (a : Operands) (m : A2.Mem) (_ : ViewSt) (n : Nat) (res : A2.Res) : Prop :=
  res = .ok (m.set a.x ⟨false, some (.int n)⟩) (.scope a.x a.rest)

/-- `slice_len__`, against A2's step (AGORA-1072): the A2 form binds the
    length the model's view holds, for a view that sees as many elements as
    the A2 view is long; and 0 for the view of a `Vec` with no buffer, as
    `slice_from_vec__` hands it out. -/
theorem slice_len_refines : Refines sliceLenForm sliceLenPre sliceLenOp sliceLenPost := by
  refine ⟨fun P a m s ⟨hr, hx, hs⟩ => ⟨_, _, rfl, .one (.letv hx (.expr (.slen hs))), ?_⟩⟩
  show _ = A2.Res.ok (m.set a.x ⟨false, some (.int (match s.vw with
        | none => 0
        | some w => w.len))⟩) (.scope a.x a.rest)
  cases hvw : s.vw with
  | none =>
    rw [hvw] at hr
    have hr' : s.es = [] := hr
    rw [hr']; rfl
  | some w =>
    rw [hvw] at hr
    have hr' : VRep s.h w s.es := hr
    show _ = A2.Res.ok (m.set a.x ⟨false, some (.int w.len)⟩) (.scope a.x a.rest)
    rw [hr'.1]

/-- `slice_byte` (AGORA-1015): the byte at `i` of the view (`& … 255`),
    `0` at or past its end and for the view of a `Vec` with no buffer. It
    never panics. -/
def sliceByte (h : Heap A2.Val) (vw : Option VView) (i : Nat) : Option Nat :=
  match vw with
  | none => some 0
  | some w =>
    if i < w.len then
      match h.load w.blk (w.off + i) with
      | some (.int n) => some (n % 256)
      | _ => none
    else some 0

/-- The view's read (checked live where it is typed), then a number A2
    does not track. -/
def sliceByteForm (a : Operands) : A2.Stmt :=
  .letv a.k (.expr (.slen a.w)) (.letv a.x (.expr .any) a.rest)

/-- `slice_len`'s, for a view of bytes, with `k` fresh beside `x`. -/
def sliceBytePre (a : Operands) (m : A2.Mem) (s : ViewSt × Nat) : Prop :=
  sliceLenPre a m s.1 ∧ m.st a.k = none ∧ a.k ≠ a.x ∧ (∀ e ∈ s.1.es, ∃ n, e = A2.Val.int n)

def sliceByteOp (_ : Operands) (s : ViewSt × Nat) : Option Nat := sliceByte s.1.h s.1.vw s.2

def sliceBytePost (a : Operands) (m : A2.Mem) (s : ViewSt × Nat) (n : Nat) (res : A2.Res) : Prop :=
  n < 256 ∧
  res = .ok ((m.set a.k ⟨false, some (.int s.1.es.length)⟩).set a.x ⟨false, some (.int n)⟩)
    (.scope a.k (.scope a.x a.rest))

/-- `slice_byte`, against A2's steps (AGORA-1015).  The model reads one
    cell inside the view's live block, or none, and does not go wrong; the
    A2 form reads the view and binds the byte the model answers. -/
theorem slice_byte_refines : Refines sliceByteForm sliceBytePre sliceByteOp sliceBytePost := by
  refine ⟨fun P a m s ⟨⟨hr, hx, hs⟩, hk, hkx, hint⟩ => ?_⟩
  have hkw : a.k ≠ a.w := fun e => by rw [e, hs] at hk; cases hk
  have hx' : (m.set a.k ⟨false, some (.int s.1.es.length)⟩).st a.x = none := by
    simp [A2.Mem.set, A2.upd, Ne.symm hkx, hx]
  -- what the model answers: a number below 256
  obtain ⟨n, hop, hn⟩ : ∃ n, sliceByteOp a s = some n ∧ n < 256 := by
    unfold sliceByteOp sliceByte
    cases hvw : s.1.vw with
    | none => exact ⟨0, rfl, by omega⟩
    | some w =>
      rw [hvw] at hr
      obtain ⟨hlen, hlive, hsz, hcell⟩ := (hr : VRep s.1.h w s.1.es)
      simp only
      by_cases hi : s.2 < w.len
      · rw [ite_eq_left hi]
        have hi' : s.2 < s.1.es.length := by omega
        obtain ⟨k, hk⟩ := hint _ (List.getElem_mem hi')
        have hld : s.1.h.load w.blk (w.off + s.2) = some (.int k) := by
          simp only [Heap.load, hlive, true_and]
          rw [ite_eq_left (by omega), hcell s.2 hi', hk]
        rw [hld]
        exact ⟨k % 256, rfl, Nat.mod_lt _ (by omega)⟩
      · rw [ite_eq_right hi]; exact ⟨0, rfl, by omega⟩
  refine ⟨n, _, hop, .more (.letv hk (.expr (.slen hs))) (.one (.scopeIn (.letv hx' (.expr .any)))), hn, rfl⟩

/-- (AGORA-1312) Is byte `b` one a quoted string's body cannot hold as it
    is: the quote `q` (its low byte), a backslash, or a control byte (below
    32, unsigned)? -/
def unqStop (q b : Nat) : Bool := b == q % 256 || b == 92 || b < 32

/-- `slice_index_unquoted`'s scan from index `k`, `f` steps at most: the
    first index whose byte stops it (`unqStop`), or -1 past the view's end.
    Each read is a cell of the view's live block (`Heap.load`). -/
def unqScan (h : Heap A2.Val) (w : VView) (q : Nat) : Nat → Nat → Option Int
  | 0, _ => some (-1)
  | f + 1, k =>
    if k < w.len then
      match h.load w.blk (w.off + k) with
      | some (.int n) => if unqStop q (n % 256) then some k else unqScan h w q f (k + 1)
      | _ => none
    else some (-1)

/-- `slice_index_unquoted` (`stdlib/core/slice.nu`, AGORA-1312): the first
    index at or past `fr` whose byte is the quote, a backslash or a control
    byte, or -1 (`fr` negative or at or past the end, every byte after it
    passing, the view of a `Vec` with no buffer). The model reads the cells
    one at a time. The library reads sixteen bytes a step (`nurl_v128_ldn`,
    which reads no byte past the view and pads with zeros, themselves
    control bytes). That those reads are these cells and give this answer is
    the library's SIMD contract: trusted, as the code of every row is, not
    proved here. -/
def sliceIndexUnquoted (h : Heap A2.Val) (vw : Option VView) (fr : Int) (q : Nat) : Option Int :=
  match vw with
  | none => some (-1)
  | some w => if fr < 0 then some (-1) else unqScan h w q w.len fr.toNat

def sliceIndexUnquotedOp (_ : Operands) (s : ViewSt × Int × Nat) : Option Int :=
  sliceIndexUnquoted s.1.h s.1.vw s.2.1 s.2.2

/-- `slice_byte`'s: the view's elements are numbers. -/
def sliceIndexUnquotedPre (a : Operands) (m : A2.Mem) (s : ViewSt × Int × Nat) : Prop :=
  sliceBytePre a m (s.1, 0)

/-- The answer is -1 or an index inside the view at or past `fr`; A2 reads
    the view and binds a number (`.expr .any`). -/
def sliceIndexUnquotedPost (a : Operands) (m : A2.Mem) (s : ViewSt × Int × Nat) (r : Int)
    (res : A2.Res) : Prop :=
  (r = -1 ∨ (s.2.1 ≤ r ∧ r < s.1.es.length)) ∧
  ∃ v : Nat, res = .ok ((m.set a.k ⟨false, some (.int s.1.es.length)⟩).set a.x ⟨false, some (.int v)⟩)
    (.scope a.k (.scope a.x a.rest))

/-- The scan reads only cells of the view, each a number, so it answers. -/
theorem unqScan_ok {h : Heap A2.Val} {w : VView} {es : List A2.Val} (q : Nat)
    (hr : VRep h w es) (hint : ∀ e ∈ es, ∃ n, e = A2.Val.int n) :
    ∀ f k, ∃ r, unqScan h w q f k = some r ∧ (r = -1 ∨ ((k : Int) ≤ r ∧ r < w.len)) := by
  obtain ⟨hlen, hlive, hsz, hcell⟩ := hr
  intro f
  induction f with
  | zero => intro k; exact ⟨-1, rfl, Or.inl rfl⟩
  | succ f ih =>
    intro k
    unfold unqScan
    by_cases hk : k < w.len
    · rw [if_pos hk]
      have hk' : k < es.length := by omega
      obtain ⟨n, hn⟩ := hint _ (List.getElem_mem hk')
      have hld : h.load w.blk (w.off + k) = some (.int n) := by
        simp only [Heap.load, hlive, true_and]
        rw [if_pos (by omega), hcell k hk', hn]
      rw [hld]
      simp only
      by_cases hs : unqStop q (n % 256) = true
      · rw [if_pos hs]; exact ⟨k, rfl, Or.inr ⟨Int.le_refl _, by omega⟩⟩
      · rw [if_neg hs]
        obtain ⟨r, hr, hb⟩ := ih (k + 1)
        refine ⟨r, hr, ?_⟩
        rcases hb with hb | ⟨h1, h2⟩
        · exact Or.inl hb
        · exact Or.inr ⟨by omega, h2⟩
    · rw [if_neg hk]; exact ⟨-1, rfl, Or.inl rfl⟩

/-- `slice_index_unquoted`, against A2's steps (AGORA-1312). The model
    reads cells inside the view's live block only, and does not go wrong;
    its answer is -1 or an index of the view at or past `fr`. The A2 form
    reads the view (live, where it is typed) and binds a number. -/
theorem slice_index_unquoted_refines :
    Refines sliceByteForm sliceIndexUnquotedPre sliceIndexUnquotedOp sliceIndexUnquotedPost := by
  refine ⟨fun P a m s ⟨⟨hr, hx, hs⟩, hk, hkx, hint⟩ => ?_⟩
  have hx' : (m.set a.k ⟨false, some (.int s.1.es.length)⟩).st a.x = none := by
    simp [A2.Mem.set, A2.upd, Ne.symm hkx, hx]
  obtain ⟨r, hop, hb⟩ : ∃ r, sliceIndexUnquotedOp a s = some r ∧
      (r = -1 ∨ (s.2.1 ≤ r ∧ r < s.1.es.length)) := by
    unfold sliceIndexUnquotedOp sliceIndexUnquoted
    cases hvw : s.1.vw with
    | none => exact ⟨-1, rfl, Or.inl rfl⟩
    | some w =>
      rw [hvw] at hr
      have hr' : VRep s.1.h w s.1.es := hr
      simp only
      by_cases hf : s.2.1 < 0
      · rw [if_pos hf]; exact ⟨-1, rfl, Or.inl rfl⟩
      · rw [if_neg hf]
        obtain ⟨r, hr2, hb⟩ := unqScan_ok s.2.2 hr' hint w.len s.2.1.toNat
        refine ⟨r, hr2, ?_⟩
        rcases hb with hb | ⟨h1, h2⟩
        · exact Or.inl hb
        · exact Or.inr ⟨by omega, by rw [← hr'.1]; exact h2⟩
  exact ⟨r, _, hop,
    .more (.letv hk (.expr (.slen hs))) (.one (.scopeIn (.letv hx' (.expr (A2.Eval.any (n := 0)))))),
    hb, 0, rfl⟩

/-! ### String refinements (5) -/

/-- `string_from`: a fresh buffer with room for `n + 1` bytes by the growth
    policy (the runtime's `_vec_with_room`, `__vec_grow_to` from an empty
    `Vec`: `growCap 0 (n + 1)` cells, which is at least `n + 1`), `n` bytes
    copied from `(sb, so)`, and a NUL at `n`. -/
def stringFrom (h : Heap Nat) (sb so n : Nat) : Option (Heap Nat × RVec) :=
  let (h1, d) := h.alloc (growCap 0 (n + 1))
  match copyAt h1 sb so d 0 n with
  | none => none
  | some h2 => (h2.store d n 0).map fun h3 => (h3, ⟨some d, n, growCap 0 (n + 1)⟩)

theorem string_from_agree {m : A2.Mem} {h : Heap Nat} {src : List Nat} {sb so : Nat}
    (ha : Agree2 m h) (hw : h.WF) (hsb : h.live sb = true)
    (hsz : so + src.length ≤ h.size sb)
    (hsc : ∀ i (hi : i < src.length), h.cell sb (so + i) = some src[i]) :
    ∃ h' v', stringFrom h sb so src.length = some (h', v') ∧ SRep h' v' src ∧ h'.WF ∧
      v'.data = some m.nid ∧
      Agree2 { m with alloc := A2.upd m.alloc m.nid true, nid := m.nid + 1 } h' ∧
      h'.live sb = true ∧ h'.cell sb = h.cell sb ∧ h'.size sb = h.size sb := by
  have hsbn : sb ≠ h.nid := fun e => by
    subst e; rw [hw h.nid (Nat.le_refl _)] at hsb; exact absurd hsb (by simp)
  have hC : src.length + 1 ≤ growCap 0 (src.length + 1) := growCap_ge 0 (src.length + 1)
  let h1 := (h.alloc (growCap 0 (src.length + 1))).1
  have h1_live_sb : h1.live sb = true := by simp [h1, Heap.alloc, upd, hsbn, hsb]
  have h1_live_d : h1.live h.nid = true := by simp [h1, Heap.alloc, upd]
  have h1_size_sb : h1.size sb = h.size sb := by simp [h1, Heap.alloc, upd, hsbn]
  have h1_size_d : h1.size h.nid = growCap 0 (src.length + 1) := by simp [h1, Heap.alloc, upd]
  have h1_cell_sb : h1.cell sb = h.cell sb := by simp [h1, Heap.alloc, upd, hsbn]
  have h1_wf : h1.WF := fun b hb => by
    simp only [h1, Heap.alloc, upd] at hb ⊢
    rw [ite_eq_right (by omega)]
    exact hw b (by omega)
  obtain ⟨h2, hc2, hlv2, hsz2, hn2, hoth2, hcell2⟩ := copyAt_ok (h := h1) (o := so) (p := 0)
    hsbn h1_live_sb h1_live_d src.length (by rw [h1_size_sb]; exact hsz) (by rw [h1_size_d]; omega)
    (fun k hk => by rw [h1_cell_sb, hsc k hk]; rfl)
  have hin : h2.live h.nid = true ∧ src.length < h2.size h.nid :=
    ⟨by rw [hlv2]; exact h1_live_d, by rw [hsz2, h1_size_d]; omega⟩
  let h3 : Heap Nat := { h2 with cell := upd h2.cell h.nid (upd (h2.cell h.nid) src.length (some 0)) }
  refine ⟨h3, ⟨some h.nid, src.length, growCap 0 (src.length + 1)⟩, ?_, ?_, ?_, by rw [ha.2], ?_, ?_, ?_, ?_⟩
  · unfold stringFrom
    show (match copyAt h1 sb so h.nid 0 src.length with
          | none => none
          | some h2 => (h2.store h.nid src.length 0).map fun h3 => (h3, (⟨some h.nid, src.length, growCap 0 (src.length + 1)⟩ : RVec))) = _
    rw [hc2]
    simp only [Heap.store, hin, and_self, ↓reduceIte, Option.map_some, h3]
  · refine ⟨⟨rfl, by show src.length ≤ growCap 0 (src.length + 1); omega, ?_⟩,
      by show src.length < growCap 0 (src.length + 1); omega, h.nid, rfl, ?_⟩
    · refine ⟨by show h2.live h.nid = true; rw [hlv2]; exact h1_live_d,
              by show h2.size h.nid = growCap 0 (src.length + 1); rw [hsz2]; exact h1_size_d, fun i hi => ?_⟩
      show (upd h2.cell h.nid _) h.nid i = some src[i]
      simp only [upd, ↓reduceIte]
      rw [ite_eq_right (by omega), hcell2 i]
      rw [ite_eq_left (by omega)]
      simp only [Nat.sub_zero, h1_cell_sb, hsc i hi]
    · show (upd h2.cell h.nid _) h.nid src.length = some 0
      simp [upd]
  · intro b hb
    show h2.live b = false
    rw [hlv2]; exact h1_wf b (by rw [← hn2]; exact hb)
  · refine ⟨?_, ?_⟩
    · show A2.upd m.alloc m.nid true = h2.live
      rw [hlv2]; show A2.upd m.alloc m.nid true = upd h.live h.nid true
      rw [ha.1, ha.2]; rfl
    · show m.nid + 1 = h2.nid
      rw [hn2]; show m.nid + 1 = h.nid + 1; rw [ha.2]
  · show h2.live sb = true; rw [hlv2]; exact h1_live_sb
  · show (upd h2.cell h.nid _) sb = h.cell sb
    simp only [upd, ite_eq_right hsbn]
    rw [hoth2 sb hsbn, h1_cell_sb]
  · show h2.size sb = h.size sb
    rw [hsz2, h1_size_sb]


/-- (AGORA-1312) `string_from`'s copy into a buffer of `cap` cells, `cap`
    exact: the packed layout's (`string_from_bytes_packed`: the control
    block and `n + 1` cells in one allocation, the model holding the cells
    only, as it holds every buffer's). -/
def stringFromCap (h : Heap Nat) (sb so n cap : Nat) : Option (Heap Nat × RVec) :=
  let (h1, d) := h.alloc cap
  match copyAt h1 sb so d 0 n with
  | none => none
  | some h2 => (h2.store d n 0).map fun h3 => (h3, ⟨some d, n, cap⟩)

/-- `string_from_agree`, for a buffer of any capacity with room for the
    bytes and the NUL. -/
theorem string_from_cap_agree {m : A2.Mem} {h : Heap Nat} {src : List Nat} {sb so cap : Nat}
    (ha : Agree2 m h) (hw : h.WF) (hsb : h.live sb = true)
    (hsz : so + src.length ≤ h.size sb)
    (hsc : ∀ i (hi : i < src.length), h.cell sb (so + i) = some src[i])
    (hC : src.length + 1 ≤ cap) :
    ∃ h' v', stringFromCap h sb so src.length cap = some (h', v') ∧ SRep h' v' src ∧ h'.WF ∧
      v'.data = some m.nid ∧
      Agree2 { m with alloc := A2.upd m.alloc m.nid true, nid := m.nid + 1 } h' ∧
      h'.live sb = true ∧ h'.cell sb = h.cell sb ∧ h'.size sb = h.size sb := by
  have hsbn : sb ≠ h.nid := fun e => by
    subst e; rw [hw h.nid (Nat.le_refl _)] at hsb; exact absurd hsb (by simp)
  let h1 := (h.alloc (cap)).1
  have h1_live_sb : h1.live sb = true := by simp [h1, Heap.alloc, upd, hsbn, hsb]
  have h1_live_d : h1.live h.nid = true := by simp [h1, Heap.alloc, upd]
  have h1_size_sb : h1.size sb = h.size sb := by simp [h1, Heap.alloc, upd, hsbn]
  have h1_size_d : h1.size h.nid = cap := by simp [h1, Heap.alloc, upd]
  have h1_cell_sb : h1.cell sb = h.cell sb := by simp [h1, Heap.alloc, upd, hsbn]
  have h1_wf : h1.WF := fun b hb => by
    simp only [h1, Heap.alloc, upd] at hb ⊢
    rw [ite_eq_right (by omega)]
    exact hw b (by omega)
  obtain ⟨h2, hc2, hlv2, hsz2, hn2, hoth2, hcell2⟩ := copyAt_ok (h := h1) (o := so) (p := 0)
    hsbn h1_live_sb h1_live_d src.length (by rw [h1_size_sb]; exact hsz) (by rw [h1_size_d]; omega)
    (fun k hk => by rw [h1_cell_sb, hsc k hk]; rfl)
  have hin : h2.live h.nid = true ∧ src.length < h2.size h.nid :=
    ⟨by rw [hlv2]; exact h1_live_d, by rw [hsz2, h1_size_d]; omega⟩
  let h3 : Heap Nat := { h2 with cell := upd h2.cell h.nid (upd (h2.cell h.nid) src.length (some 0)) }
  refine ⟨h3, ⟨some h.nid, src.length, cap⟩, ?_, ?_, ?_, by rw [ha.2], ?_, ?_, ?_, ?_⟩
  · unfold stringFromCap
    show (match copyAt h1 sb so h.nid 0 src.length with
          | none => none
          | some h2 => (h2.store h.nid src.length 0).map fun h3 => (h3, (⟨some h.nid, src.length, cap⟩ : RVec))) = _
    rw [hc2]
    simp only [Heap.store, hin, and_self, ↓reduceIte, Option.map_some, h3]
  · refine ⟨⟨rfl, by show src.length ≤ cap; omega, ?_⟩,
      by show src.length < cap; omega, h.nid, rfl, ?_⟩
    · refine ⟨by show h2.live h.nid = true; rw [hlv2]; exact h1_live_d,
              by show h2.size h.nid = cap; rw [hsz2]; exact h1_size_d, fun i hi => ?_⟩
      show (upd h2.cell h.nid _) h.nid i = some src[i]
      simp only [upd, ↓reduceIte]
      rw [ite_eq_right (by omega), hcell2 i]
      rw [ite_eq_left (by omega)]
      simp only [Nat.sub_zero, h1_cell_sb, hsc i hi]
    · show (upd h2.cell h.nid _) h.nid src.length = some 0
      simp [upd]
  · intro b hb
    show h2.live b = false
    rw [hlv2]; exact h1_wf b (by rw [← hn2]; exact hb)
  · refine ⟨?_, ?_⟩
    · show A2.upd m.alloc m.nid true = h2.live
      rw [hlv2]; show A2.upd m.alloc m.nid true = upd h.live h.nid true
      rw [ha.1, ha.2]; rfl
    · show m.nid + 1 = h2.nid
      rw [hn2]; show m.nid + 1 = h.nid + 1; rw [ha.2]
  · show h2.live sb = true; rw [hlv2]; exact h1_live_sb
  · show (upd h2.cell h.nid _) sb = h.cell sb
    simp only [upd, ite_eq_right hsbn]
    rw [hoth2 sb hsbn, h1_cell_sb]
  · show h2.size sb = h.size sb
    rw [hsz2, h1_size_sb]

/-- `string_data`, against A2's step, **for a node that holds the bytes**
    (`es = bs.map .int`): the A2 form `letv x (.view s) rest` binds a view of
    the buffer over the bytes, and the model's buffer holds them,
    NUL-terminated.

    This is not the row's refinement (`string_data_refines`, which asks
    nothing of the node's elements): A2 does not track a `String`'s bytes.
    The form of `string_from` is `.new .int`, an empty node, and of
    `string_push_str` one push, so the node of a `String` the translation
    made does not hold its bytes and this premise is not met there. -/
theorem string_data_bytes {P : A2.Prog} {m : A2.Mem} {h : Heap Nat} {v : RVec} {bs : List Nat}
    {x s : A2.Var} {rest : A2.Stmt} {t : A2.Ty} {c d : Nat} {es : List A2.Val}
    (hr : SRep h v bs) (hes : es = bs.map A2.Val.int) (hd : v.data = some d) (hx : m.st x = none)
    (hv : A2.VecOf m s t c d es) :
    (∀ i (hi : i < (bs ++ [0]).length), h.load d i = some (bs ++ [0])[i]) ∧
    A2.Step P m (.letv x (.view s) rest)
      (.ok (m.set x ⟨false, some (.view d 0 v.len)⟩) (.scope x rest)) := by
  obtain ⟨d', hd', hld⟩ := data_ok hr
  rw [hd] at hd'; injection hd' with hdd; subst hdd
  refine ⟨hld, ?_⟩
  have hl : v.len = es.length := by rw [hes, List.length_map]; exact hr.1.1
  rw [hl]
  exact .letv hx (.view hv)

/-- `string_len`, against A2's step, for a node that holds the bytes (as
    `string_data_bytes`; no node the translation makes does): the
    A2 form `letv x (.expr (.len s)) rest` binds the length the model's
    control block holds. -/
theorem string_len_bytes {P : A2.Prog} {m : A2.Mem} {h : Heap Nat} {v : RVec} {bs : List Nat}
    {x s : A2.Var} {rest : A2.Stmt} {t : A2.Ty} {c d : Nat} {es : List A2.Val}
    (hr : SRep h v bs) (hes : es = bs.map A2.Val.int) (hx : m.st x = none)
    (hv : A2.VecOf m s t c d es) :
    A2.Step P m (.letv x (.expr (.len s)) rest)
      (.ok (m.set x ⟨false, some (.int v.len)⟩) (.scope x rest)) := by
  have hl : v.len = es.length := by rw [hes, List.length_map]; exact hr.1.1
  rw [hl]
  exact .letv hx (.expr (.len hv))

theorem string_push_str_agree {m : A2.Mem} {h : Heap Nat} {v : RVec} {bs src : List Nat}
    {sb so d0 : Nat} (ha : Agree2 m h) (hw : h.WF) (hr : SRep h v bs) (hd0 : v.data = some d0)
    (hsb : h.live sb = true) (hne : v.data ≠ some sb)
    (hsz : so + src.length ≤ h.size sb)
    (hsc : ∀ i (hi : i < src.length), h.cell sb (so + i) = some src[i]) :
    ∃ h' v', pushBytes h v sb so src.length = some (h', v') ∧ SRep h' v' (bs ++ src) ∧ h'.WF ∧
      h'.live sb = true ∧ h'.cell sb = h.cell sb ∧ h'.size sb = h.size sb ∧
      ((v'.data = some d0 ∧ Agree2 m h') ∨
       (v'.data = some m.nid ∧
        Agree2 { m with alloc := A2.upd (A2.upd m.alloc d0 false) m.nid true, nid := m.nid + 1 } h')) := by
  obtain ⟨hr0, hroom0, d, hd, hnul0⟩ := hr
  rw [hd0] at hd; injection hd with hdd; subst hdd
  have hl : v.len = bs.length := hr0.1
  have hsbn : sb < h.nid := by
    rcases Nat.lt_or_ge sb h.nid with e | e
    · exact e
    · rw [hw sb e] at hsb; exact absurd hsb (by simp)
  obtain ⟨hld0, hsz0, hcell0⟩ := rep_some hr0 hd0
  have hsbd0 : sb ≠ d0 := fun e => hne (by rw [hd0, e])
  by_cases hfast : src.length > 0 ∧ v.cap > v.len + src.length
  · obtain ⟨h1, hc1, hlv1, hsz1, hn1, hoth1, hcell1⟩ := copyAt_ok (o := so) (p := v.len) hsbd0 hsb hld0
      src.length hsz (by rw [hsz0]; omega) (fun k hk => by rw [hsc k hk]; rfl)
    have hin : h1.live d0 = true ∧ v.len + src.length < h1.size d0 :=
      ⟨by rw [hlv1]; exact hld0, by rw [hsz1, hsz0]; omega⟩
    refine ⟨{ h1 with cell := upd h1.cell d0 (upd (h1.cell d0) (v.len + src.length) (some 0)) },
      { v with len := v.len + src.length }, ?_, ⟨⟨by simp; omega, by show v.len + src.length ≤ v.cap; omega, ?_⟩,
      by show v.len + src.length < v.cap; omega, d0, hd0, ?_⟩, ?_, ?_, ?_, ?_, Or.inl ⟨hd0, ?_, ?_⟩⟩
    · unfold pushBytes; rw [ite_eq_left hfast]
      simp only [hd0, hc1, Heap.store, hin, and_self, ↓reduceIte, Option.map_some]
    · simp only [hd0]
      refine ⟨by rw [hlv1]; exact hld0, by rw [hsz1]; exact hsz0, fun i hi => ?_⟩
      show (upd h1.cell d0 _) d0 i = _
      simp only [upd, ↓reduceIte]; simp at hi
      rw [ite_eq_right (by omega), hcell1 i]
      by_cases hi1 : i < bs.length
      · rw [ite_eq_right (by omega), hcell0 i hi1, List.getElem_append_left hi1]
      · rw [ite_eq_left (by omega), hsc (i - v.len) (by omega), List.getElem_append_right (by omega)]
        simp only [hl]
    · show (upd h1.cell d0 _) d0 (v.len + src.length) = some 0; simp [upd]
    · intro b hb; show h1.live b = false; rw [hlv1]; exact hw b (by rw [← hn1]; exact hb)
    · show h1.live sb = true; rw [hlv1]; exact hsb
    · show (upd h1.cell d0 _) sb = h.cell sb; simp only [upd, ite_eq_right hsbd0]
      exact hoth1 sb hsbd0
    · show h1.size sb = h.size sb; rw [hsz1]
    · show m.alloc = h1.live; rw [hlv1, ha.1]
    · show m.nid = h1.nid; rw [hn1, ha.2]
  · have hn0 : src.length = 0 ∨ src.length > 0 := by omega
    rcases hn0 with hn0 | hpos
    · have : src = [] := List.eq_nil_of_length_eq_zero hn0
      subst this
      have hin : h.live d0 = true ∧ v.len < h.size d0 := ⟨hld0, by omega⟩
      let h2 : Heap Nat := { h with cell := upd h.cell d0 (upd (h.cell d0) v.len (some 0)) }
      refine ⟨h2, v, ?_, ?_, hw, hsb,
        (by show (upd h.cell d0 _) sb = h.cell sb; simp only [upd, ite_eq_right hsbd0]), rfl,
        Or.inl ⟨hd0, ha⟩⟩
      · unfold pushBytes; rw [ite_eq_right hfast]
        simp only [List.length_nil, Nat.lt_irrefl, ↓reduceIte, gt_iff_lt, strSeal, hroom0, hd0,
          Heap.store, hin, and_self, Option.map_some, h2]
      · simp only [List.append_nil]
        refine ⟨⟨hr0.1, hr0.2.1, ?_⟩, hroom0, d0, hd0, by show (upd h.cell d0 _) d0 v.len = some 0; simp [upd]⟩
        simp only [hd0]
        refine ⟨hld0, hsz0, fun i hi => ?_⟩
        show (upd h.cell d0 _) d0 i = some bs[i]
        simp only [upd, ↓reduceIte]
        rw [ite_eq_right (by omega)]
        exact hcell0 i hi
    · -- Slow path: v.cap ≤ v.len + src.length < v.len + (src.length + 1), so growTo ALWAYS grows!
      have hneed : ¬ v.len + (src.length + 1) ≤ v.cap := by omega
      obtain ⟨h1, v1, he1, hr1, hw1, hroom1, hlen1, hbuf1⟩ :=
        growTo_ok (need := v.len + (src.length + 1)) hw hr0
      have hl1 : v1.len = bs.length := hr1.1
      -- Since ¬ need ≤ v.cap, growTo took the realloc branch: v1.data = some h.nid
      rcases hbuf1 with ⟨rfl, rfl⟩ | ⟨hd1, hn1, hlv1, hfr1⟩
      · omega
      · obtain ⟨hld1, hsz1, hcell1⟩ := rep_some hr1 hd1
        have hsbd : sb ≠ h.nid := by omega
        obtain ⟨hc1sb, hs1sb⟩ := hfr1 sb hsbn hne
        have hl1sb : h1.live sb = true := by
          rw [hlv1, hd0]; simp only [upd, ite_eq_right hsbd, ite_eq_right hsbd0]; exact hsb
        obtain ⟨h2, hc2, hlv2, hsz2, hn2, hoth2, hcell2⟩ := copyAt_ok (o := so) (p := v1.len) hsbd
          hl1sb hld1 src.length (by rw [hs1sb]; exact hsz) (by rw [hsz1]; omega)
          (fun k hk => by rw [hc1sb, hsc k hk]; rfl)
        have hroom2 : v1.len + src.length < v1.cap := by omega
        have hin2 : h2.live h.nid = true ∧ v1.len + src.length < h2.size h.nid :=
          ⟨by rw [hlv2]; exact hld1, by rw [hsz2, hsz1]; omega⟩
        let h3 : Heap Nat := { h2 with cell := upd h2.cell h.nid (upd (h2.cell h.nid) (v1.len + src.length) (some 0)) }
        let v3 : RVec := { v1 with len := v1.len + src.length }
        refine ⟨h3, v3, ?_, ?_, ?_, ?_, ?_, ?_, Or.inr ⟨by show v1.data = some m.nid; rw [hd1, ha.2], ?_, ?_⟩⟩
        · unfold pushBytes; rw [ite_eq_right hfast]
          simp only [hpos, ↓reduceIte, ite_eq_right hneed, he1, hd1, hc2, Option.map_some]
          unfold strSeal
          simp only [hroom2, ↓reduceIte, Heap.store, hin2, and_self, Option.map_some, h3, v3, hd1]
        · refine ⟨⟨by show v1.len + src.length = (bs ++ src).length; simp; omega,
                   by show v1.len + src.length ≤ v1.cap; omega, ?_⟩,
                  hroom2, h.nid, hd1, by show (upd h2.cell h.nid _) h.nid (v1.len + src.length) = some 0; simp [upd]⟩
          simp only [v3, hd1]
          refine ⟨by show h2.live h.nid = true; rw [hlv2]; exact hld1,
                  by show h2.size h.nid = v1.cap; rw [hsz2]; exact hsz1, fun i hi => ?_⟩
          show (upd h2.cell h.nid _) h.nid i = _
          simp only [upd, ↓reduceIte]; simp at hi
          rw [ite_eq_right (by omega), hcell2 i]
          by_cases hi1 : i < bs.length
          · rw [ite_eq_right (by omega), hcell1 i hi1, List.getElem_append_left hi1]
          · rw [ite_eq_left (by omega), hc1sb, hsc (i - v1.len) (by omega), List.getElem_append_right (by omega)]
            simp only [hl1]
        · intro b hb; show h2.live b = false; rw [hlv2]; exact hw1 b (by rw [← hn2]; exact hb)
        · show h2.live sb = true; rw [hlv2]; exact hl1sb
        · show (upd h2.cell h.nid _) sb = h.cell sb; simp only [upd, ite_eq_right hsbd]
          rw [hoth2 sb hsbd, hc1sb]
        · show h2.size sb = h.size sb; rw [hsz2, hs1sb]
        · show A2.upd (A2.upd m.alloc d0 false) m.nid true = h2.live
          rw [hlv2, hlv1, hd0, ha.1, ha.2]; rfl
        · show m.nid + 1 = h2.nid
          rw [hn2, hn1, ha.2]

/-- `string_push_char` keeps the allocation map in step with an A2 store of
    the same addresses (AGORA-1015): the byte is appended and the string
    stays terminated, the buffer kept (the fast path) or moved once, to the
    heap's next fresh id (the slow path: the buffer is full but for the
    NUL, so the push writes in place and `_string_seal` grows). -/
theorem string_push_char_agree {m : A2.Mem} {h : Heap Nat} {v : RVec} {bs : List Nat} {d0 : Nat}
    (c : Nat) (ha : Agree2 m h) (hw : h.WF) (hr : SRep h v bs) (hd0 : v.data = some d0) :
    ∃ h' v', pushChar h v c = some (h', v') ∧ SRep h' v' (bs ++ [c % 256]) ∧ h'.WF ∧
      ((v'.data = some d0 ∧ Agree2 m h') ∨
       (v'.data = some m.nid ∧
        Agree2 { m with alloc := A2.upd (A2.upd m.alloc d0 false) m.nid true, nid := m.nid + 1 } h')) := by
  obtain ⟨hr0, hroom0, d, hd, hnul0⟩ := hr
  rw [hd0] at hd; injection hd with hdd; subst hdd
  have hl : v.len = bs.length := hr0.1
  obtain ⟨hld0, hsz0, hcell0⟩ := rep_some hr0 hd0
  -- the byte at `len`, in place
  have hin0 : h.live d0 = true ∧ v.len < h.size d0 := ⟨hld0, by omega⟩
  let h1 : Heap Nat := { h with cell := upd h.cell d0 (upd (h.cell d0) v.len (some (c % 256))) }
  have hs1 : h.store d0 v.len (c % 256) = some h1 := by simp only [Heap.store, hin0, and_self, ↓reduceIte]; rfl
  have hc1 : ∀ i, i < bs.length + 1 → h1.cell d0 i = some (bs ++ [c % 256])[i]! := by
    intro i hi
    show (upd h.cell d0 _) d0 i = _
    simp only [upd, ↓reduceIte]
    by_cases hi1 : i < bs.length
    · rw [ite_eq_right (by omega), hcell0 i hi1]
      simp [List.getElem!_eq_getElem?_getD, List.getElem?_append_left hi1, List.getElem?_eq_getElem hi1]
    · have : i = bs.length := by omega
      subst this
      rw [ite_eq_left hl.symm]; simp
  by_cases hfast : v.cap ≥ v.len + 2
  · have hin1 : h1.live d0 = true ∧ v.len + 1 < h1.size d0 := ⟨hld0, by show v.len + 1 < h.size d0; omega⟩
    refine ⟨{ h1 with cell := upd h1.cell d0 (upd (h1.cell d0) (v.len + 1) (some 0)) },
      { v with len := v.len + 1 }, ?_, ⟨⟨by simp; omega, by show v.len + 1 ≤ v.cap; omega, ?_⟩,
      by show v.len + 1 < v.cap; omega, d0, hd0, ?_⟩, ?_, Or.inl ⟨hd0, ha⟩⟩
    · unfold pushChar; rw [ite_eq_left hfast]
      simp only [hd0]; rw [hs1]
      simp only [Heap.store, hin1, and_self, ↓reduceIte, Option.map_some]
    · simp only [hd0]
      refine ⟨hld0, hsz0, fun i hi => ?_⟩
      show (upd h1.cell d0 _) d0 i = _
      simp only [upd, ↓reduceIte]; simp at hi
      rw [ite_eq_right (by omega), hc1 i (by omega)]
      simp [List.getElem!_eq_getElem?_getD, List.getElem?_eq_getElem (by simp; omega : i < (bs ++ [c % 256]).length)]
    · show (upd h1.cell d0 _) d0 (v.len + 1) = some 0; simp [upd]
    · exact hw
  · -- the buffer is full but for the NUL: the push writes in place, the seal grows
    have hcap : v.cap = v.len + 1 := by omega
    have hpush : push h v (c % 256) = some (h1, { v with len := v.len + 1 }) := by
      unfold push
      rw [ite_eq_right (by omega)]
      simp only [hd0, hs1, Option.map_some]
    have hrep1 : Rep h1 { v with len := v.len + 1 } (bs ++ [c % 256]) := by
      refine ⟨by simp; omega, by show v.len + 1 ≤ v.cap; omega, ?_⟩
      simp only [hd0]
      refine ⟨hld0, hsz0, fun i hi => ?_⟩
      simp at hi
      rw [hc1 i (by omega)]
      simp [List.getElem!_eq_getElem?_getD, List.getElem?_eq_getElem (by simp; omega : i < (bs ++ [c % 256]).length)]
    obtain ⟨h2, v2, he2, hr2, hw2, hroom2, hlen2, hbuf2⟩ :=
      growTo_ok (h := h1) (need := v.len + 1 + 1) (v := { v with len := v.len + 1 }) (fun b hb => hw b hb) hrep1
    rcases hbuf2 with ⟨hv2, _⟩ | ⟨hd2, hn2, hlv2, hfr2⟩
    · rw [hv2] at hroom2; exact absurd hroom2 (by simp; omega)
    · simp only [hd0] at hlv2
      obtain ⟨hld2, hsz2, hcell2⟩ := rep_some hr2 hd2
      have hl2 : v2.len = v.len + 1 := by rw [hlen2]
      have hin2 : h2.live h1.nid = true ∧ v2.len < h2.size h1.nid :=
        ⟨hld2, by rw [hsz2]; omega⟩
      refine ⟨{ h2 with cell := upd h2.cell h1.nid (upd (h2.cell h1.nid) v2.len (some 0)) }, v2, ?_,
        ⟨⟨hr2.1, hr2.2.1, ?_⟩, by omega, h1.nid, hd2, by simp [upd]⟩, ?_,
        Or.inr ⟨by rw [hd2, ha.2], ?_, ?_⟩⟩
      · unfold pushChar; rw [ite_eq_right hfast, hpush]
        unfold strSeal
        simp only [show ¬ (v.len + 1 < v.cap) by omega, ↓reduceIte, he2, hd2, Heap.store, hin2, and_self,
          Option.map_some]
      · simp only [hd2]
        refine ⟨hld2, hsz2, fun i hi => ?_⟩
        show (upd h2.cell h1.nid _) h1.nid i = _
        simp only [upd, ↓reduceIte]
        have : i < v2.len := by rw [hr2.1]; exact hi
        rw [ite_eq_right (by omega)]
        exact hcell2 i hi
      · intro b hb; show h2.live b = false; exact hw2 b hb
      · show A2.upd (A2.upd m.alloc d0 false) m.nid true = h2.live
        rw [hlv2, ha.1, ha.2]; rfl
      · show m.nid + 1 = h2.nid
        rw [hn2, ha.2]

/-- `vec_free` keeps the allocation map in step with an A2 store that has
    the same addresses (the statement `string_free`'s model theorem uses;
    `vec_free_refines` is the one against A2's step). -/
theorem vec_free_agree {m : A2.Mem} {h : Heap α} {v : RVec} {es : List α}
    (ha : Agree2 m h) (hw : h.WF) (hr : Rep h v es) :
    ∃ h', free h v = some h' ∧ h'.WF ∧
      (∀ d, v.data = some d → free h' v = none ∧
        Agree2 { m with alloc := A2.upd m.alloc d false } h') ∧
      (v.data = none → Agree2 m h') := by
  cases hd : v.data with
  | none =>
    exact ⟨h, by simp [free, hd], hw, (fun _ e => by cases e), (fun _ => ha)⟩
  | some d =>
    obtain ⟨hld, _, _⟩ := rep_some hr hd
    refine ⟨{ h with live := upd h.live d false }, by simp [free, hd, Heap.free, hld], ?_, ?_, (fun e => by cases e)⟩
    · intro b hb
      show (upd h.live d false) b = false
      simp only [upd]
      split
      · rfl
      · exact hw b hb
    · intro d' hd'
      injection hd' with hdd; subst hdd
      refine ⟨by simp [free, hd, Heap.free, upd], ?_, ha.2⟩
      show A2.upd m.alloc d false = upd h.live d false
      rw [ha.1]; rfl

theorem string_free_agree {m : A2.Mem} {h : Heap Nat} {v : RVec} {bs : List Nat}
    (ha : Agree2 m h) (hw : h.WF) (hr : SRep h v bs) :
    ∃ d h', v.data = some d ∧ free h v = some h' ∧ h'.WF ∧ free h' v = none ∧
      Agree2 { m with alloc := A2.upd m.alloc d false } h' := by
  obtain ⟨hr0, _, d, hd, _⟩ := hr
  obtain ⟨h', hf, hw', hsome, _⟩ := vec_free_agree ha hw hr0
  obtain ⟨hnone, ha'⟩ := hsome d hd
  exact ⟨d, h', hd, hf, hw', hnone, ha'⟩

/-! ### String refinements against A2's steps (AGORA-1072)

A2 has a `String` as a node of numbers and does not hold its bytes: the
model's bytes and the node's elements are not related.  What is related is
what a `Vec`'s refinement relates but the elements: the control block's data
pointer is the block of the node's buffer address, and the heap stands for
the allocation map (`B.Sim`).  A string's buffer is there from the start
(`string_from` allocates it), so the data pointer is never null.

The code copies from a source (`sb`, `so`): another string's bytes, or a
literal's, which is static storage and stands for no A2 address.  The
relation is stated of the heap without the static blocks (`Heap.mask`). -/

/-- The model's side of a call on a `String`: the heap, its static blocks,
    the block map, the control block, the A2 node it stands for, and the
    bytes it holds. -/
structure StrSt where
  ψ : Nat → Option Nat
  h : Heap Nat
  st : Nat → Bool
  rv : RVec
  t : A2.Ty
  c : Nat
  d : Nat
  es : List A2.Val
  bs : List Nat

/-- A source of bytes on the model's heap: `src` at cell `so` of block `sb`. -/
structure StrSrc where
  sb : Nat
  so : Nat
  src : List Nat

/-- The source's block is live and holds the text: `src` is its bytes up to
    the first NUL, which is in the block.  (The runtime takes the count
    from `nurl_str_len`, which stops there; the model's operations take
    `src.length`.) -/
def StrSrc.On (q : StrSrc) (h : Heap Nat) : Prop :=
  h.live q.sb = true ∧ q.so + q.src.length < h.size q.sb ∧
  (∀ i (hi : i < q.src.length), h.cell q.sb (q.so + i) = some q.src[i]) ∧
  (∀ b ∈ q.src, b ≠ 0) ∧ h.cell q.sb (q.so + q.src.length) = some 0

/-- The heap stands for the allocation map, its static blocks aside, and
    every static block is below the next fresh id. -/
def SimS (ψ : Nat → Option Nat) (alloc : Nat → Bool) (nid : Nat) (h : Heap Nat) (st : Nat → Bool) :
    Prop :=
  Sim ψ alloc nid (h.mask st) ∧ ∀ b, st b = true → b < h.nid

/-- The string's control block stands for the node at `c`, `d`. -/
def SRel (ψ : Nat → Option Nat) (h : Heap Nat) (rv : RVec) (c d : Nat) (bs : List Nat) : Prop :=
  SRep h rv bs ∧ rv.data = ψ d ∧ ψ c = none ∧ c ≠ d

private theorem simS_wf {ψ : Nat → Option Nat} {alloc : Nat → Bool} {nid : Nat} {h : Heap Nat}
    {st : Nat → Bool} (hs : SimS ψ alloc nid h st) : h.WF := by
  intro b hb
  have hm := hs.1.wf b hb
  have hst : st b = false := by
    cases e : st b with
    | false => rfl
    | true => have := hs.2 b e; omega
  have : (h.live b && !st b) = false := hm
  rw [hst] at this
  simpa using this

private theorem mask_alloc {h h' : Heap Nat} {st : Nat → Bool}
    (hst : st h.nid = false) (hl : h'.live = upd h.live h.nid true) :
    (h'.mask st).live = upd (h.mask st).live (h.mask st).nid true := by
  funext b
  show (h'.live b && !st b) = upd (fun b => h.live b && !st b) h.nid true b
  rw [hl]; simp only [upd]
  by_cases e : b = h.nid
  · rw [ite_eq_left e, ite_eq_left e, e, hst]; rfl
  · rw [ite_eq_right e, ite_eq_right e]

private theorem mask_free {h h' : Heap Nat} {st : Nat → Bool} {b0 : Nat}
    (hl : h'.live = upd h.live b0 false) :
    (h'.mask st).live = upd (h.mask st).live b0 false := by
  funext b
  show (h'.live b && !st b) = upd (fun b => h.live b && !st b) b0 false b
  rw [hl]; simp only [upd]
  by_cases e : b = b0
  · rw [ite_eq_left e, ite_eq_left e]; rfl
  · rw [ite_eq_right e, ite_eq_right e]

private theorem mask_realloc {h h' : Heap Nat} {st : Nat → Bool} {b0 : Nat}
    (hst : st h.nid = false) (hl : h'.live = upd (upd h.live b0 false) h.nid true) :
    (h'.mask st).live = upd (upd (h.mask st).live b0 false) (h.mask st).nid true := by
  funext b
  show (h'.live b && !st b) = upd (upd (fun b => h.live b && !st b) b0 false) h.nid true b
  rw [hl]; simp only [upd]
  by_cases e : b = h.nid
  · rw [ite_eq_left e, ite_eq_left e, e, hst]; rfl
  · rw [ite_eq_right e, ite_eq_right e]
    by_cases e0 : b = b0
    · rw [ite_eq_left e0, ite_eq_left e0]; rfl
    · rw [ite_eq_right e0, ite_eq_right e0]

private theorem st_fresh {h : Heap Nat} {st : Nat → Bool} (hst : ∀ b, st b = true → b < h.nid) :
    st h.nid = false := by
  cases e : st h.nid with
  | false => rfl
  | true => have := hst _ e; omega

def stringFromForm (a : Operands) : A2.Stmt := .letv a.x (.new .int) a.rest

def stringFromPre (a : Operands) (m : A2.Mem)
    (s : (Nat → Option Nat) × Heap Nat × (Nat → Bool) × StrSrc) : Prop :=
  m.st a.x = none ∧ SimS s.1 m.alloc m.nid s.2.1 s.2.2.1 ∧ s.2.2.2.On s.2.1

def stringFromOp (_ : Operands) (s : (Nat → Option Nat) × Heap Nat × (Nat → Bool) × StrSrc) :
    Option (Heap Nat × RVec) :=
  stringFrom s.2.1 s.2.2.2.sb s.2.2.2.so s.2.2.2.src.length

def stringFromPost (a : Operands) (m : A2.Mem)
    (s : (Nat → Option Nat) × Heap Nat × (Nat → Bool) × StrSrc) (r : Heap Nat × RVec)
    (res : A2.Res) : Prop :=
  res = .ok (({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true,
                       nid := m.nid + 2 } : A2.Mem).set a.x
              ⟨true, some (.node .int m.nid (m.nid + 1) [])⟩) (.scope a.x a.rest) ∧
  SimS (upd s.1 (m.nid + 1) (some s.2.1.nid))
    (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2) r.1 s.2.2.1 ∧
  SRel (upd s.1 (m.nid + 1) (some s.2.1.nid)) r.1 r.2 m.nid (m.nid + 1) s.2.2.2.src ∧
  s.2.2.2.On r.1

/-- `string_from`, against A2's step (AGORA-1072).  A2 makes an empty node
    of numbers with two fresh addresses; the model allocates the buffer,
    copies the source's bytes and seals them with a NUL.  The new block is
    the node's buffer address's, the control address has none, and the
    source is as it was: the whole of what was asked of it (`StrSrc.On`:
    live, in bounds, its bytes and the NUL after them) holds of the heap
    the call leaves, so it can be a source again. -/
theorem string_from_refines :
    Refines stringFromForm stringFromPre stringFromOp stringFromPost := by
  refine ⟨fun P a m s ⟨hx, hs, hsb, hsz, hsc, hnz, hnul⟩ => ?_⟩
  obtain ⟨h', v', he, hr', _, hd0, ⟨hl0, hn0⟩, hlsb, hcsb, hssb⟩ :=
    string_from_agree (m := { m with alloc := s.2.1.live, nid := s.2.1.nid }) ⟨rfl, rfl⟩
      (simS_wf hs) hsb (Nat.le_of_lt hsz) hsc
  have hd : v'.data = some s.2.1.nid := hd0
  have hl : h'.live = upd s.2.1.live s.2.1.nid true := hl0.symm
  have hn : h'.nid = s.2.1.nid + 1 := hn0.symm
  have hfresh := st_fresh hs.2
  -- A2's two addresses, then the model's block for the second
  have h1 : Sim s.1 (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2)
      (s.2.1.mask s.2.2.1) := by
    refine hs.1.allocA (by omega) (fun i hi => ?_) (fun i hi => ?_)
    · simp only [A2.upd]
      rw [ite_eq_right (show ¬ i = m.nid + 1 by omega), ite_eq_right (show ¬ i = m.nid by omega)]
    · simp only [A2.upd] at hi
      by_cases e1 : i = m.nid + 1
      · omega
      · rw [ite_eq_right e1] at hi
        by_cases e0 : i = m.nid
        · omega
        · rw [ite_eq_right e0] at hi
          have := hs.1.below i hi; omega
  have h2 := h1.allocB (d := m.nid + 1) (h' := h'.mask s.2.2.1) (by simp [A2.upd])
    (hs.1.fresh (by omega)) (mask_alloc hfresh hl) hn
  refine ⟨(h', v'), _, he, .one (.letv hx (.new (Or.inl rfl))), rfl, ⟨h2, fun b hb => ?_⟩, ⟨hr', ?_, ?_, by omega⟩,
    hlsb, (by rw [hssb]; exact hsz), (fun i hi => by rw [hcsb]; exact hsc i hi), hnz,
    (by rw [hcsb]; exact hnul)⟩
  · show b < h'.nid
    have := hs.2 b hb; omega
  · rw [hd]; simp [upd]
  · simp only [upd]; rw [ite_eq_right (by omega)]; exact hs.1.fresh (Nat.le_refl _)

def stringDataForm (a : Operands) : A2.Stmt := .letv a.x (.view a.s) a.rest

def stringDataPre (a : Operands) (m : A2.Mem) (s : StrSt) : Prop :=
  SRel s.ψ s.h s.rv s.c s.d s.bs ∧ m.st a.x = none ∧ A2.VecOf m a.s s.t s.c s.d s.es

/-- `string_data`: the data pointer, for C to read from cell 0 to the NUL. -/
def stringDataOp (_ : Operands) (s : StrSt) : Option Nat := s.rv.data

def stringDataPost (a : Operands) (m : A2.Mem) (s : StrSt) (b : Nat) (res : A2.Res) : Prop :=
  res = .ok (m.set a.x ⟨false, some (.view s.d 0 s.es.length)⟩) (.scope a.x a.rest) ∧
  s.ψ s.d = some b ∧
  ∀ i (hi : i < (s.bs ++ [0]).length), s.h.load b i = some (s.bs ++ [0])[i]

/-- `string_data`, against A2's step (AGORA-1072).  The model hands out the
    data pointer, and reading it by index gives every byte and then the
    NUL, all inside the live block.  The A2 form binds a view of the node's
    buffer address, which is that block's (`ψ`): while A2 has the view
    alive the block is the string's buffer.  Neither side changes memory.
    The view's length in A2 is the node's count of numbers, not the bytes':
    A2 does not hold a string's bytes, and a number of A2's is not the
    program's (`enc-numbers`: the translation gives a number the program
    reads any value). -/
theorem string_data_refines : Refines stringDataForm stringDataPre stringDataOp stringDataPost := by
  refine ⟨fun P a m s ⟨⟨hr, hdat, _, _⟩, hx, hv⟩ => ?_⟩
  obtain ⟨d', hd', hld⟩ := data_ok hr
  exact ⟨d', _, hd', .one (.letv hx (.view hv)), rfl, hdat.symm.trans hd', hld⟩

def stringLenForm (a : Operands) : A2.Stmt := .letv a.x (.expr (.len a.s)) a.rest

def stringLenPre (a : Operands) (m : A2.Mem) (s : StrSt) : Prop :=
  SRep s.h s.rv s.bs ∧ m.st a.x = none ∧ A2.VecOf m a.s s.t s.c s.d s.es

def stringLenOp (_ : Operands) (s : StrSt) : Option Nat := some s.rv.len

def stringLenPost (a : Operands) (m : A2.Mem) (s : StrSt) (n : Nat) (res : A2.Res) : Prop :=
  n = s.bs.length ∧
  res = .ok (m.set a.x ⟨false, some (.int s.es.length)⟩) (.scope a.x a.rest)

/-- `string_len`, against A2's step (AGORA-1072).  The model reads the
    length field, the number of bytes, and touches no heap cell; the A2
    form reads the node, which must be live, and binds a number.  Neither
    side changes memory.  The number A2 binds is the node's count of
    numbers, not the model's answer: A2 does not hold a string's bytes, and
    a number of A2's is not the program's (`enc-numbers`: the translation
    binds this read to a variable nothing reads and gives the program's own
    variable any value). -/
theorem string_len_refines : Refines stringLenForm stringLenPre stringLenOp stringLenPost := by
  refine ⟨fun P a m s ⟨hr, hx, hv⟩ => ⟨s.rv.len, _, rfl, .one (.letv hx (.expr (.len hv))), hr.1.1, rfl⟩⟩

private theorem mask_same {h h' : Heap Nat} {st : Nat → Bool} (hl : h'.live = h.live) :
    (h'.mask st).live = (h.mask st).live := by
  show (fun b => h'.live b && !st b) = fun b => h.live b && !st b
  rw [hl]

def stringPushStrForm (a : Operands) : A2.Stmt := editForm (.push a.c) a

/-- `b` is fresh and the borrow of `v` is a handle to the string's node,
    which lies in a tree a slot owns; the operand `c` holds a number (the
    A2 node gains it: A2 does not hold the bytes); the source is a text
    that is not the string's own buffer. -/
def stringPushStrPre (a : Operands) (m : A2.Mem) (s : StrSt × StrSrc × Nat) : Prop :=
  m.st a.b = none ∧ A2.EvalR m (.borrow a.v) (.ok (.href s.1.c) false m) ∧
  m.st a.c = some ⟨false, some (.int s.2.2)⟩ ∧
  m.alloc s.1.c = true ∧ m.alloc s.1.d = true ∧
  (∃ o T, m.st o = some ⟨true, some T⟩ ∧ A2.Sub (.node s.1.t s.1.c s.1.d s.1.es) T) ∧
  SimS s.1.ψ m.alloc m.nid s.1.h s.1.st ∧ SRel s.1.ψ s.1.h s.1.rv s.1.c s.1.d s.1.bs ∧
  s.2.1.On s.1.h ∧ s.1.rv.data ≠ some s.2.1.sb

def stringPushStrOp (_ : Operands) (s : StrSt × StrSrc × Nat) : Option (Heap Nat × RVec) :=
  pushBytes s.1.h s.1.rv s.2.1.sb s.2.1.so s.2.1.src.length

def stringPushStrPost (a : Operands) (m : A2.Mem) (s : StrSt × StrSrc × Nat)
    (r : Heap Nat × RVec) (res : A2.Res) : Prop :=
  ∃ o T T' d' M ψ', m.st o = some ⟨true, some T⟩ ∧
    A2.Repl (.node s.1.t s.1.c s.1.d s.1.es) (.node s.1.t s.1.c d' (s.1.es ++ [.int s.2.2])) T T' ∧
    res = .ok (M.set o ⟨true, some T'⟩) a.rest ∧
    ((d' = s.1.d ∧ M = m ∧ ¬ bufMoved s.1.h s.1.rv r.2) ∨
     (d' = m.nid ∧
      M = { m with alloc := A2.upd (A2.upd m.alloc s.1.d false) m.nid true, nid := m.nid + 1 } ∧
      bufMoved s.1.h s.1.rv r.2)) ∧
    SimS ψ' M.alloc M.nid r.1 s.1.st ∧ SRel ψ' r.1 r.2 s.1.c d' (s.1.bs ++ s.2.1.src) ∧
    s.2.1.On r.1

/-- `string_push_str`, against A2's steps (AGORA-1072).  The model appends
    the source's bytes and keeps the NUL, in place or with one
    reallocation; the A2 form, through a borrow of the string, appends a
    number to the node where it lies in its owner's tree, reallocating
    exactly when the model does (`editPush`, `editPushRealloc`; the
    post-condition says so, `bufMoved`), and the borrow's scope ends.  The
    source is as it was, the whole of what was asked of it (`StrSrc.On`).  (For a source that is
    no literal the translation reads the text after this statement, a
    statement of its own.) -/
theorem string_push_str_refines :
    Refines stringPushStrForm stringPushStrPre stringPushStrOp stringPushStrPost := by
  refine ⟨fun P a m s ⟨hb, hbor, hc, hac, had, ⟨o, T, ho, hsub⟩, hs, ⟨hr, hdat, hpc, hcd⟩,
    ⟨hsb, hsz, hsc, hnz, hnul⟩, hne⟩ => ?_⟩
  have hob : o ≠ a.b := fun e => by rw [e, hb] at ho; cases ho
  have hcb : a.c ≠ a.b := fun e => by rw [e, hb] at hc; cases hc
  obtain ⟨d0, hd0, _⟩ := hr.2.2
  obtain ⟨h', v', he, hr', _, hlsb, hcsb, hssb, hcase⟩ :=
    string_push_str_agree (m := { m with alloc := s.1.h.live, nid := s.1.h.nid }) ⟨rfl, rfl⟩
      (simS_wf hs) hr hd0 hsb hne (Nat.le_of_lt hsz) hsc
  have hpsi : s.1.ψ s.1.d = some d0 := hdat.symm.trans hd0
  have hsrc : s.2.1.On h' :=
    ⟨hlsb, (by rw [hssb]; exact hsz), (fun i hi => by rw [hcsb]; exact hsc i hi), hnz,
     (by rw [hcsb]; exact hnul)⟩
  -- the store with `b` bound, and what the push reads of it
  have hc1 : (m.set a.b ⟨false, some (.href s.1.c)⟩).st a.c = some ⟨false, some (.int s.2.2)⟩ := by
    simp [A2.Mem.set, A2.upd, hcb, hc]
  have htake := A2.TakeVal.bor hc1 (fun k hk => by cases hk)
  have hno : A2.NodeOf (m.set a.b ⟨false, some (.href s.1.c)⟩) a.b o T s.1.t s.1.c s.1.d s.1.es :=
    ⟨hac, had, by simp [A2.Mem.set, A2.upd, hob, ho], Or.inr ⟨by simp [A2.Mem.set, A2.upd], hsub⟩⟩
  rcases hcase with ⟨hd', hl0, hn0⟩ | ⟨hd', hl0, hn0⟩
  · -- in place
    have hl : h'.live = s.1.h.live := hl0.symm
    have hn : h'.nid = s.1.h.nid := hn0.symm
    obtain ⟨T', hrepl⟩ := repl_exists hsub (.node s.1.t s.1.c s.1.d (s.1.es ++ [.int s.2.2]))
    have hrun : Run P m (stringPushStrForm a) (.ok (m.set o ⟨true, some T'⟩) a.rest) :=
      edit_borrow_run (Ma := m.set a.b ⟨false, some (.href s.1.c)⟩) hb hob hbor rfl
        (.editPush htake hno hrepl)
    have hkeep : ¬ bufMoved s.1.h s.1.rv v' := fun ⟨_, _, hf⟩ => by
      -- the block the model keeps is one of the heap's, below the fresh one
      have h2 : d0 < s.1.h.nid := (hs.1.low s.1.d d0 hpsi).2
      have h3 : d0 = s.1.h.nid := Option.some.inj (hd'.symm.trans hf)
      omega
    refine ⟨(h', v'), _, he, hrun, o, T, T', s.1.d, m, s.1.ψ, ho, hrepl, rfl, Or.inl ⟨rfl, rfl, hkeep⟩,
      ⟨hs.1.congr (mask_same hl) hn, fun b hb => ?_⟩, ⟨hr', hd'.trans hpsi.symm, hpc, hcd⟩,
      hsrc⟩
    show b < h'.nid
    rw [hn]; exact hs.2 b hb
  · -- both reallocate
    have hd'' : v'.data = some s.1.h.nid := hd'
    have hl : h'.live = upd (upd s.1.h.live d0 false) s.1.h.nid true := hl0.symm
    have hn : h'.nid = s.1.h.nid + 1 := hn0.symm
    obtain ⟨T', hrepl⟩ := repl_exists hsub (.node s.1.t s.1.c m.nid (s.1.es ++ [.int s.2.2]))
    have hcn : s.1.c ≠ m.nid := by have := hs.1.below _ hac; omega
    have hsim := hs.1.realloc (h' := h'.mask s.1.st) hpsi (mask_realloc (st_fresh hs.2) hl) hn
    have hrun : Run P m (stringPushStrForm a)
        (.ok (({ m with alloc := A2.upd (A2.upd m.alloc s.1.d false) m.nid true,
                         nid := m.nid + 1 } : A2.Mem).set o ⟨true, some T'⟩) a.rest) :=
      edit_borrow_run
        (Ma := { m.set a.b ⟨false, some (.href s.1.c)⟩ with
                  alloc := A2.upd (A2.upd m.alloc s.1.d false) m.nid true, nid := m.nid + 1 })
        hb hob hbor rfl (.editPushRealloc htake hno hrepl)
    refine ⟨(h', v'), _, he, hrun, o, T, T', m.nid, _, upd s.1.ψ m.nid (some s.1.h.nid), ho, hrepl,
      rfl, Or.inr ⟨rfl, rfl, d0, hd0, hd''⟩, ⟨hsim, fun b hb => ?_⟩, ⟨hr', ?_, ?_, hcn⟩, hsrc⟩
    · show b < h'.nid
      have := hs.2 b hb; omega
    · rw [hd'']; simp [upd]
    · simp only [upd]; rw [ite_eq_right hcn]; exact hpc

def stringPushCharForm (a : Operands) : A2.Stmt := editForm (.push a.c) a

/-- `b` is fresh and the borrow of `v` is a handle to the string's node,
    which lies in a tree a slot owns; the operand `c` holds the byte's
    number (the A2 node gains it: A2 does not hold the bytes). -/
def stringPushCharPre (a : Operands) (m : A2.Mem) (s : StrSt × Nat) : Prop :=
  m.st a.b = none ∧ A2.EvalR m (.borrow a.v) (.ok (.href s.1.c) false m) ∧
  m.st a.c = some ⟨false, some (.int s.2)⟩ ∧
  m.alloc s.1.c = true ∧ m.alloc s.1.d = true ∧
  (∃ o T, m.st o = some ⟨true, some T⟩ ∧ A2.Sub (.node s.1.t s.1.c s.1.d s.1.es) T) ∧
  SimS s.1.ψ m.alloc m.nid s.1.h s.1.st ∧ SRel s.1.ψ s.1.h s.1.rv s.1.c s.1.d s.1.bs

def stringPushCharOp (_ : Operands) (s : StrSt × Nat) : Option (Heap Nat × RVec) :=
  pushChar s.1.h s.1.rv s.2

def stringPushCharPost (a : Operands) (m : A2.Mem) (s : StrSt × Nat)
    (r : Heap Nat × RVec) (res : A2.Res) : Prop :=
  ∃ o T T' d' M ψ', m.st o = some ⟨true, some T⟩ ∧
    A2.Repl (.node s.1.t s.1.c s.1.d s.1.es) (.node s.1.t s.1.c d' (s.1.es ++ [.int s.2])) T T' ∧
    res = .ok (M.set o ⟨true, some T'⟩) a.rest ∧
    ((d' = s.1.d ∧ M = m ∧ ¬ bufMoved s.1.h s.1.rv r.2) ∨
     (d' = m.nid ∧
      M = { m with alloc := A2.upd (A2.upd m.alloc s.1.d false) m.nid true, nid := m.nid + 1 } ∧
      bufMoved s.1.h s.1.rv r.2)) ∧
    SimS ψ' M.alloc M.nid r.1 s.1.st ∧ SRel ψ' r.1 r.2 s.1.c d' (s.1.bs ++ [s.2 % 256])

/-- `string_push_char`, against A2's steps (AGORA-1015).  The model appends
    the byte and keeps the NUL, in place or with one reallocation (the
    slow path's push writes in place, and `_string_seal` grows); the A2
    form, through a borrow of the string, appends a number to the node
    where it lies in its owner's tree, reallocating exactly when the model
    does, and the borrow's scope ends. -/
theorem string_push_char_refines :
    Refines stringPushCharForm stringPushCharPre stringPushCharOp stringPushCharPost := by
  refine ⟨fun P a m s ⟨hb, hbor, hc, hac, had, ⟨o, T, ho, hsub⟩, hs, ⟨hr, hdat, hpc, hcd⟩⟩ => ?_⟩
  have hob : o ≠ a.b := fun e => by rw [e, hb] at ho; cases ho
  have hcb : a.c ≠ a.b := fun e => by rw [e, hb] at hc; cases hc
  obtain ⟨d0, hd0, _⟩ := hr.2.2
  obtain ⟨h', v', he, hr', _, hcase⟩ :=
    string_push_char_agree (m := { m with alloc := s.1.h.live, nid := s.1.h.nid }) s.2 ⟨rfl, rfl⟩
      (simS_wf hs) hr hd0
  have hpsi : s.1.ψ s.1.d = some d0 := hdat.symm.trans hd0
  have hc1 : (m.set a.b ⟨false, some (.href s.1.c)⟩).st a.c = some ⟨false, some (.int s.2)⟩ := by
    simp [A2.Mem.set, A2.upd, hcb, hc]
  have htake := A2.TakeVal.bor hc1 (fun k hk => by cases hk)
  have hno : A2.NodeOf (m.set a.b ⟨false, some (.href s.1.c)⟩) a.b o T s.1.t s.1.c s.1.d s.1.es :=
    ⟨hac, had, by simp [A2.Mem.set, A2.upd, hob, ho], Or.inr ⟨by simp [A2.Mem.set, A2.upd], hsub⟩⟩
  rcases hcase with ⟨hd', hl0, hn0⟩ | ⟨hd', hl0, hn0⟩
  · -- in place
    have hl : h'.live = s.1.h.live := hl0.symm
    have hn : h'.nid = s.1.h.nid := hn0.symm
    obtain ⟨T', hrepl⟩ := repl_exists hsub (.node s.1.t s.1.c s.1.d (s.1.es ++ [.int s.2]))
    have hrun : Run P m (stringPushCharForm a) (.ok (m.set o ⟨true, some T'⟩) a.rest) :=
      edit_borrow_run (Ma := m.set a.b ⟨false, some (.href s.1.c)⟩) hb hob hbor rfl
        (.editPush htake hno hrepl)
    have hkeep : ¬ bufMoved s.1.h s.1.rv v' := fun ⟨_, _, hf⟩ => by
      have h2 : d0 < s.1.h.nid := (hs.1.low s.1.d d0 hpsi).2
      have h3 : d0 = s.1.h.nid := Option.some.inj (hd'.symm.trans hf)
      omega
    refine ⟨(h', v'), _, he, hrun, o, T, T', s.1.d, m, s.1.ψ, ho, hrepl, rfl, Or.inl ⟨rfl, rfl, hkeep⟩,
      ⟨hs.1.congr (mask_same hl) hn, fun b hb => ?_⟩, ⟨hr', hd'.trans hpsi.symm, hpc, hcd⟩⟩
    show b < h'.nid
    rw [hn]; exact hs.2 b hb
  · -- both reallocate
    have hd'' : v'.data = some s.1.h.nid := hd'
    have hl : h'.live = upd (upd s.1.h.live d0 false) s.1.h.nid true := hl0.symm
    have hn : h'.nid = s.1.h.nid + 1 := hn0.symm
    obtain ⟨T', hrepl⟩ := repl_exists hsub (.node s.1.t s.1.c m.nid (s.1.es ++ [.int s.2]))
    have hcn : s.1.c ≠ m.nid := by have := hs.1.below _ hac; omega
    have hsim := hs.1.realloc (h' := h'.mask s.1.st) hpsi (mask_realloc (st_fresh hs.2) hl) hn
    have hrun : Run P m (stringPushCharForm a)
        (.ok (({ m with alloc := A2.upd (A2.upd m.alloc s.1.d false) m.nid true,
                         nid := m.nid + 1 } : A2.Mem).set o ⟨true, some T'⟩) a.rest) :=
      edit_borrow_run
        (Ma := { m.set a.b ⟨false, some (.href s.1.c)⟩ with
                  alloc := A2.upd (A2.upd m.alloc s.1.d false) m.nid true, nid := m.nid + 1 })
        hb hob hbor rfl (.editPushRealloc htake hno hrepl)
    refine ⟨(h', v'), _, he, hrun, o, T, T', m.nid, _, upd s.1.ψ m.nid (some s.1.h.nid), ho, hrepl,
      rfl, Or.inr ⟨rfl, rfl, d0, hd0, hd''⟩, ⟨hsim, fun b hb => ?_⟩, ⟨hr', ?_, ?_, hcn⟩⟩
    · show b < h'.nid
      have := hs.2 b hb; omega
    · rw [hd'']; simp [upd]
    · simp only [upd]; rw [ite_eq_right hcn]; exact hpc

def stringFreeForm (a : Operands) : A2.Stmt := seqS (.free a.s) a.rest

def stringFreePre (a : Operands) (m : A2.Mem) (s : StrSt) : Prop :=
  m.st a.s = some ⟨true, some (.node s.t s.c s.d s.es)⟩ ∧ (∀ e ∈ s.es, ∃ n, e = A2.Val.int n) ∧
  m.alloc s.c = true ∧ m.alloc s.d = true ∧
  SimS s.ψ m.alloc m.nid s.h s.st ∧ SRel s.ψ s.h s.rv s.c s.d s.bs

def stringFreeOp (_ : Operands) (s : StrSt) : Option (Heap Nat) := free s.h s.rv

def stringFreePost (a : Operands) (m : A2.Mem) (s : StrSt) (h' : Heap Nat) (res : A2.Res) : Prop :=
  res = .ok (({ m with alloc := A2.upd (A2.upd m.alloc s.c false) s.d false } : A2.Mem).set a.s
              ⟨true, none⟩) a.rest ∧
  SimS s.ψ (A2.upd (A2.upd m.alloc s.c false) s.d false) m.nid h' s.st ∧ free h' s.rv = none

private theorem freesL_ints {al : Nat → Bool} :
    ∀ {es : List A2.Val}, (∀ e ∈ es, ∃ n, e = A2.Val.int n) → A2.FreesL al es al
  | [], _ => .nil
  | e :: es, h => by
    obtain ⟨n, rfl⟩ := h e (by simp)
    exact .cons .int (freesL_ints fun e he => h e (by simp [he]))

/-- `string_free`, against A2's step (AGORA-1072).  A2's `free` releases
    the node's two addresses (its elements are numbers and own nothing);
    the model frees the buffer's block.  The heap stands for the allocation
    map the step leaves, and a second free of the buffer is refused. -/
theorem string_free_refines : Refines stringFreeForm stringFreePre stringFreeOp stringFreePost := by
  refine ⟨fun P a m s ⟨hv, hints, hac, had, hs, hr, hdat, hpc, hcd⟩ => ?_⟩
  obtain ⟨d0, h', hd0, he, _, hnone, hl0, hn0⟩ :=
    string_free_agree (m := { m with alloc := s.h.live, nid := s.h.nid }) ⟨rfl, rfl⟩ (simS_wf hs) hr
  have hl : h'.live = upd s.h.live d0 false := hl0.symm
  have hn : h'.nid = s.h.nid := hn0.symm
  have hpsi : s.ψ s.d = some d0 := hdat.symm.trans hd0
  have hfrees : A2.Frees m.alloc (.node s.t s.c s.d s.es) (A2.upd (A2.upd m.alloc s.c false) s.d false) :=
    .node hac (by simp only [A2.upd]; rw [ite_eq_right (Ne.symm hcd)]; exact had) (freesL_ints hints)
  refine ⟨h', _, he, Run.withRest (.one (.free hv hfrees)), rfl, ⟨?_, fun b hb => ?_⟩, hnone⟩
  · exact (hs.1.freeA hpc).freeB hpsi (mask_free hl) hn
  · show b < h'.nid
    rw [hn]; exact hs.2 b hb

/-! ### Channel refinements (6) -/

/-- `chan_new`'s block keeps the allocation map in step with an A2 store of
    the same addresses (`chan_new_refines` is the statement against A2's
    step). -/
theorem chan_new_agree {A : Type} {m : A2.Mem} {h : Heap (RcCell (ChState A))} {hs : List Nat}
    (ha : Agree2 m h) (hw : h.WF) (hi : RcInv h hs) :
    let r := rcNew h (⟨[], false⟩ : ChState A)
    RcInv r.1 (r.2 :: hs) ∧ r.1.WF ∧ r.2 = m.nid ∧
      Agree2 { m with alloc := A2.upd m.alloc m.nid true, nid := m.nid + 1 } r.1 := by
  obtain ⟨hi', hw', hp, _⟩ := rcNew_ok (⟨[], false⟩ : ChState A) hw hi
  refine ⟨hi', hw', hp.trans ha.2.symm, ?_, ?_⟩
  · show A2.upd m.alloc m.nid true = upd h.live h.nid true
    rw [ha.1, ha.2]; rfl
  · show m.nid + 1 = h.nid + 1
    rw [ha.2]

theorem chan_share_agree {A : Type} {m : A2.Mem} {h : Heap (RcCell (ChState A))} {hs : List Nat}
    {p : Nat} (ha : Agree2 m h) (hw : h.WF) (hi : RcInv h hs) (hp : p ∈ hs) :
    ∃ h', rcShare h p = some h' ∧ RcInv h' (p :: hs) ∧ h'.WF ∧
      m.alloc p = true ∧ Agree2 m h' := by
  obtain ⟨h', hs', hi', hw', hl', _⟩ := rcShare_ok hw hi hp
  have hnid : h'.nid = h.nid := by
    obtain ⟨hl, hsz, hc, _, _⟩ := hi p hp
    have hload : h.load p 0 = some (.cnt (hs.count p)) := by
      simp only [Heap.load, hl, hsz, true_and]; rw [ite_eq_left (by omega)]; exact hc
    have hin : h.live p = true ∧ 0 < h.size p := ⟨hl, by omega⟩
    simp only [rcShare, hload, Heap.store, hin, and_self, ↓reduceIte] at hs'
    injection hs' with heq; subst heq; rfl
  exact ⟨h', hs', hi', hw', ha.1 ▸ (hi p hp).1, ⟨ha.1.trans hl'.symm, ha.2.trans hnid.symm⟩⟩

/-! ### Channel refinements against A2's steps (AGORA-1072)

A2 keeps a channel in a lock block whose payload is its queue (a `Vec`'s
node) and its closed flag; the model keeps the queue's list and the flag
(`ChState`, B6).  The two are related when the block's queue is the model's
and the flag is set exactly when the model's is (`ChRel`).  The queue's own
buffer is B1's `Vec`; the block and its count are `rcbox`'s (`chan_new__`
and `Channel_share__`, below).  A refinement here is of a call that
returns: `A2.SendCheck`, `A2.RecvCheck` and "no view of the block" are its
premises, not facts it proves of a store (a value that fails the crossing
check makes A2's send panic, and A2's receive panics on a queue whose head
shares a cell with the rest). -/

/-- The model's side of a call on a channel: the model's state, the lock
    block that is the channel, and what the block holds besides the queue's
    elements (its type, the queue's node, the flag). -/
structure ChanSt where
  cs : ChState A2.Val
  k : Nat
  t : A2.Ty
  u : A2.Ty
  c : Nat
  d : Nat
  f : Nat

/-- The lock block `s.k` of `m` is the channel `s.cs`. -/
def ChRel (m : A2.Mem) (s : ChanSt) : Prop :=
  m.blk s.k = some ⟨s.t, .lock, some (.pair (.node s.u s.c s.d s.cs.q) (.int s.f))⟩ ∧
  (s.cs.closed = true ↔ s.f ≠ 0)

/-- The store with the channel's block holding the queue `q` and the flag
    `f`. -/
def ChanSt.put (s : ChanSt) (m : A2.Mem) (q : List A2.Val) (f : Nat) : A2.Mem :=
  { m with blk := A2.upd m.blk s.k (some ⟨s.t, .lock, some (.pair (.node s.u s.c s.d q) (.int f))⟩) }

theorem ChanSt.put_rel (s : ChanSt) (m : A2.Mem) (cs : ChState A2.Val) (f : Nat)
    (hf : cs.closed = true ↔ f ≠ 0) : ChRel (s.put m cs.q f) { s with cs := cs, f := f } := by
  refine ⟨?_, hf⟩
  show A2.upd m.blk s.k _ s.k = _
  simp [A2.upd]

def chanSendForm (a : Operands) : A2.Stmt := .letv a.x (.chanSend a.c a.v) a.rest

def chanSendPre (a : Operands) (m : A2.Mem) (s : ChanSt × A2.Val) : Prop :=
  m.st a.x = none ∧
  ∃ o m1, m.st a.c = some ⟨o, some (.lk s.1.k)⟩ ∧ A2.TakeVal m a.v s.2 m1 ∧ ChRel m1 s.1 ∧
    A2.SendCheck m1.blk [s.2] m1.st ∧
    (s.1.cs.closed = false →
      m1.alloc s.1.c = true ∧ m1.alloc s.1.d = true ∧ ¬ A2.HasView m1.blk s.1.k) ∧
    (s.1.cs.closed = true → (∃ e, s.1.t.undtor = .prod (.vec e) .int) ∧ m1.blk m1.nid = none)

def chanSendOp (_ : Operands) (s : ChanSt × A2.Val) : Option (ChState A2.Val × ChOut A2.Val) :=
  chStep s.1.cs (.send s.2)

def chanSendPost (a : Operands) (m : A2.Mem) (s : ChanSt × A2.Val)
    (r : ChState A2.Val × ChOut A2.Val) (res : A2.Res) : Prop :=
  ∃ m1, A2.TakeVal m a.v s.2 m1 ∧
    ((s.1.cs.closed = false ∧ r = ({ s.1.cs with q := s.1.cs.q ++ [s.2] }, .nothing) ∧
      res = .ok ((s.1.put m1 (s.1.cs.q ++ [s.2]) 0).set a.x ⟨false, some (.int 1)⟩)
              (.scope a.x a.rest) ∧
      ChRel (s.1.put m1 (s.1.cs.q ++ [s.2]) 0) { s.1 with cs := r.1, f := 0 }) ∨
     (s.1.cs.closed = true ∧ r = (s.1.cs, .refused s.2) ∧
      ∃ e m', s.1.t.undtor = .prod (.vec e) .int ∧
        m' = { m1 with nid := m1.nid + 1, blk := A2.upd m1.blk m1.nid (some ⟨e, .lock, some s.2⟩) } ∧
        res = .ok (m'.set a.x ⟨false, some (.int 0)⟩) (.scope a.x a.rest) ∧ ChRel m' s.1))

/-- `chan_send__`, against A2's step (AGORA-1072).  On an open channel the
    model queues the value at the back and the A2 form does (`chanSend`: the
    answer 1); on a closed one the model hands the value back to be dropped
    and the A2 form puts it in a block no share names, which the sweep frees
    (`chanSendClosed`: the answer 0).  The block stays the model's channel.
    (For a value that passes the crossing check, which the rules' checker
    asks of every send.) -/
theorem chan_send_refines : Refines chanSendForm chanSendPre chanSendOp chanSendPost := by
  refine ⟨fun P a m s ⟨hx, o, m1, hc, ht, ⟨hb, hfl⟩, hsc, hopen, hclosed⟩ => ?_⟩
  cases hcl : s.1.cs.closed with
  | false =>
    obtain ⟨hac, had, hnv⟩ := hopen hcl
    have hf0 : s.1.f = 0 := by
      cases hf : s.1.f with
      | zero => rfl
      | succ n => have := hfl.2 (by omega); rw [hcl] at this; cases this
    rw [hf0] at hb
    have hop : chanSendOp a s = some ({ s.1.cs with q := s.1.cs.q ++ [s.2] }, .nothing) := by
      simp [chanSendOp, chStep, hcl]
    exact ⟨_, _, hop, .one (.letv hx (.chanSend hc ht hb hac had hnv hsc)), m1, ht,
      Or.inl ⟨hcl, rfl, rfl, s.1.put_rel m1 { s.1.cs with q := s.1.cs.q ++ [s.2] } 0 (by simp [hcl])⟩⟩
  | true =>
    obtain ⟨⟨e, he⟩, hfresh⟩ := hclosed hcl
    obtain ⟨n, hn⟩ : ∃ n, s.1.f = n + 1 := by
      cases hf : s.1.f with
      | zero => exact absurd hf (hfl.1 hcl)
      | succ n => exact ⟨n, rfl⟩
    rw [hn] at hb
    have hk : s.1.k ≠ m1.nid := fun e' => by rw [e', hfresh] at hb; cases hb
    have hop : chanSendOp a s = some (s.1.cs, .refused s.2) := by
      simp [chanSendOp, chStep, hcl]
    refine ⟨_, _, hop, .one (.letv hx (.chanSendClosed hc ht hb he hfresh hsc)), m1, ht,
      Or.inr ⟨hcl, rfl, e, _, he, rfl, rfl, ?_, hfl⟩⟩
    show A2.upd m1.blk m1.nid _ s.1.k = _
    simp only [A2.upd]; rw [ite_eq_right hk, hb, hn]

/-! ### The channel's block: `chan_new__` and `Channel_share__` (AGORA-1072)

A channel is a counted block (`rcbox`, B3) holding its state.  A2 has the
block (`Mem.blk`) and shares of it (`.lk k`), and does not count the shares:
a block lives while a share reaches it.  The model has the count, as the
list of handles given out (`RcInv`).  The two are related a call at a time:
A2's block keys stand for the model's blocks (`Sim`, over the keys in use),
and a call that makes a share on the A2 side adds the handle to the
model's list.  That the list is the store's shares, one handle each, along
a run is not stated here (the release of a share is A2's sweep, not a call
of the library). -/

/-- The model's side of a call that makes a share: the counted heap, the
    handles given out, and the block map from A2's block keys. -/
structure RcSt where
  κ : Nat → Option Nat
  h : Heap (RcCell (ChState A2.Val))
  hs : List Nat

/-- The block keys in use, as an allocation map. -/
def blkLive (m : A2.Mem) : Nat → Bool := fun k => (m.blk k).isSome

private theorem takeVal_blk {m m1 : A2.Mem} {y : A2.Var} {v : A2.Val} (h : A2.TakeVal m y v m1) :
    m1.blk = m.blk ∧ m1.nid = m.nid := by
  cases h with
  | own _ => exact ⟨rfl, rfl⟩
  | bor _ _ => exact ⟨rfl, rfl⟩

def chanNewForm (a : Operands) : A2.Stmt :=
  .letv a.x (.lockNew (.prod (.vec a.T) .int) a.p) a.rest

/-- The store with a new lock block of type `t` holding `v`, at the next
    key (`A2.EvalR.lockNew`'s). -/
def lockNewMem (m : A2.Mem) (t : A2.Ty) (v : A2.Val) : A2.Mem :=
  { m with nid := m.nid + 1, blk := A2.upd m.blk m.nid (some ⟨t, .lock, some v⟩) }

/-- The empty open channel's payload: an empty queue's node and the flag 0. -/
def chanEmpty (s : A2.Ty × Nat × Nat) : A2.Val := .pair (.node s.1 s.2.1 s.2.2 []) (.int 0)

/-- `chan_new`'s operand is the empty open channel's payload (its queue's
    node at `s.2`). -/
def chanNewPre (a : Operands) (m : A2.Mem) (s : RcSt × A2.Ty × Nat × Nat) : Prop :=
  m.st a.x = none ∧
  (∃ m1, A2.TakeVal m a.p (chanEmpty s.2) m1 ∧ m1.blk m1.nid = none ∧
    A2.SendCheck m1.blk [chanEmpty s.2] m1.st) ∧
  Sim s.1.κ (blkLive m) m.nid s.1.h ∧ RcInv s.1.h s.1.hs

def chanNewOp (_ : Operands) (s : RcSt × A2.Ty × Nat × Nat) :
    Option (Heap (RcCell (ChState A2.Val)) × Nat) :=
  some (rcNew s.1.h ⟨[], false⟩)

def chanNewPost (a : Operands) (m : A2.Mem) (s : RcSt × A2.Ty × Nat × Nat)
    (r : Heap (RcCell (ChState A2.Val)) × Nat) (res : A2.Res) : Prop :=
  ∃ m1, A2.TakeVal m a.p (chanEmpty s.2) m1 ∧
    res = .ok ((lockNewMem m1 (.prod (.vec a.T) .int) (chanEmpty s.2)).set a.x
                ⟨true, some (.lk m.nid)⟩) (.scope a.x a.rest) ∧
    Sim (upd s.1.κ m.nid (some r.2)) (blkLive (lockNewMem m1 (.prod (.vec a.T) .int) (chanEmpty s.2)))
      (m.nid + 1) r.1 ∧
    RcInv r.1 (r.2 :: s.1.hs) ∧
    ChRel (lockNewMem m1 (.prod (.vec a.T) .int) (chanEmpty s.2))
      ⟨⟨[], false⟩, m.nid, .prod (.vec a.T) .int, s.2.1, s.2.2.1, s.2.2.2, 0⟩

/-- `chan_new__`, against A2's step (AGORA-1072): A2 makes a lock block at
    the next key holding the empty queue and the flag 0, and answers its
    one share; the model allocates the counted block with count 1, the
    first handle.  The key stands for the block, and the A2 block is the
    empty open channel. -/
theorem chan_new_refines : Refines chanNewForm chanNewPre chanNewOp chanNewPost := by
  refine ⟨fun P a m s ⟨hx, ⟨m1, ht, hfresh, hsc⟩, hs, hi⟩ => ?_⟩
  obtain ⟨hblk, hnid⟩ := takeVal_blk ht
  obtain ⟨hi', _, hp0, hl0, hn0⟩ :=
    chan_new_agree (A := A2.Val) (m := { m with alloc := s.1.h.live, nid := s.1.h.nid })
      ⟨rfl, rfl⟩ hs.wf hi
  have hp : (rcNew s.1.h (⟨[], false⟩ : ChState A2.Val)).2 = s.1.h.nid := hp0
  have hl : (rcNew s.1.h (⟨[], false⟩ : ChState A2.Val)).1.live = upd s.1.h.live s.1.h.nid true :=
    hl0.symm
  have hn : (rcNew s.1.h (⟨[], false⟩ : ChState A2.Val)).1.nid = s.1.h.nid + 1 := hn0.symm
  have hstep : A2.Step P m (chanNewForm a)
      (.ok ((lockNewMem m1 (.prod (.vec a.T) .int) (chanEmpty s.2)).set a.x
              ⟨true, some (.lk m1.nid)⟩) (.scope a.x a.rest)) :=
    .letv hx (.lockNew ht hfresh hsc)
  rw [hnid] at hstep
  refine ⟨_, _, rfl, .one hstep, m1, ht, rfl, ?_, hi', ?_⟩
  · -- the key stands for the new block
    have h1 : Sim s.1.κ (blkLive (lockNewMem m1 (.prod (.vec a.T) .int) (chanEmpty s.2)))
        (m.nid + 1) s.1.h := by
      refine hs.allocA (by omega) (fun k hk => ?_) (fun k hk => ?_)
      · show (A2.upd m1.blk m1.nid _ k).isSome = (m.blk k).isSome
        simp only [A2.upd]; rw [ite_eq_right (by rw [hnid]; omega), hblk]
      · have hk' : (A2.upd m1.blk m1.nid _ k).isSome = true := hk
        simp only [A2.upd] at hk'
        by_cases e : k = m1.nid
        · rw [e, hnid]; omega
        · rw [ite_eq_right e, hblk] at hk'
          have := hs.below k hk'; omega
    have h2 := h1.allocB (d := m.nid) (h' := (rcNew s.1.h (⟨[], false⟩ : ChState A2.Val)).1)
      (by show (A2.upd m1.blk m1.nid _ m.nid).isSome = true
          simp [A2.upd, hnid])
      (hs.fresh (Nat.le_refl _)) hl hn
    show Sim (upd s.1.κ m.nid (some (rcNew s.1.h (⟨[], false⟩ : ChState A2.Val)).2)) _ _ _
    rw [hp]; exact h2
  · refine ⟨?_, by simp⟩
    show A2.upd m1.blk m1.nid _ m.nid = _
    simp [A2.upd, hnid, chanEmpty]

def chanShareForm (a : Operands) : A2.Stmt := .letv a.x (.lockClone a.c) a.rest

/-- The handle `c` names the block key `s.2.1`, which stands for the
    model's block `s.2.2`, a handle given out. -/
def chanSharePre (a : Operands) (m : A2.Mem) (s : RcSt × Nat × Nat) : Prop :=
  m.st a.x = none ∧ (∃ o, m.st a.c = some ⟨o, some (.lk s.2.1)⟩) ∧
  s.1.κ s.2.1 = some s.2.2 ∧ s.2.2 ∈ s.1.hs ∧
  Sim s.1.κ (blkLive m) m.nid s.1.h ∧ RcInv s.1.h s.1.hs

def chanShareOp (_ : Operands) (s : RcSt × Nat × Nat) : Option (Heap (RcCell (ChState A2.Val))) :=
  rcShare s.1.h s.2.2

def chanSharePost (a : Operands) (m : A2.Mem) (s : RcSt × Nat × Nat)
    (h' : Heap (RcCell (ChState A2.Val))) (res : A2.Res) : Prop :=
  res = .ok (m.set a.x ⟨true, some (.lk s.2.1)⟩) (.scope a.x a.rest) ∧
  Sim s.1.κ (blkLive m) m.nid h' ∧ RcInv h' (s.2.2 :: s.1.hs)

/-- `Channel_share__`, against A2's step (AGORA-1072): A2 binds another
    share of the block; the model's count goes up by one, the handle added
    to the ones given out, on a live block (the count's own read and write
    do not go wrong). -/
theorem chan_share_refines : Refines chanShareForm chanSharePre chanShareOp chanSharePost := by
  refine ⟨fun P a m s ⟨hx, ⟨o, hc⟩, _, hp, hs, hi⟩ => ?_⟩
  obtain ⟨h', he, hi', _, _, hl0, hn0⟩ :=
    chan_share_agree (A := A2.Val) (m := { m with alloc := s.1.h.live, nid := s.1.h.nid })
      ⟨rfl, rfl⟩ hs.wf hi hp
  have hl : h'.live = s.1.h.live := hl0.symm
  have hn : h'.nid = s.1.h.nid := hn0.symm
  exact ⟨h', _, he, .one (.letv hx (.lockClone hc)), rfl,
    hs.congr hl hn, hi'⟩

/-! ### The `Arc` (AGORA-1738): `arc_new__`, `arc_clone__`, `arc_get__`

An `Arc` is a counted block (B5) that holds its value from `arc_new` to the
release of the last strong handle.  A2 has the block (`Blk`, kind `arc`) and
its shares (`.arc k p`), and does not count them.  As for a channel, the two
are related a call at a time: A2's block keys stand for the model's blocks
(`Sim`), the handles given out are the model's lists (`ArcInv`: the strong
ones and the `Weak`s), and a block that is an `Arc` holds the value the
model's slot holds (`ArcCallRel`).  The release of a share is A2's sweep, not a
call of the library, and so no row here. -/

/-- The model's side of a call on an `Arc`: the counted heap, the strong
    handles and the weak ones given out, and the block map from A2's block
    keys. -/
structure ArcCallSt where
  κ : Nat → Option Nat
  h : Heap (RcCell A2.Val)
  hs : List Nat
  ws : List Nat

/-- The store and the model agree on the `Arc`s: key `k` stands for block `b`
    only where the store's block holds the value of `b`'s slot, frozen. -/
def ArcCallRel (m : A2.Mem) (s : ArcCallSt) : Prop :=
  ∀ k b, s.κ k = some b → b ∈ s.hs →
    ∃ t v, m.blk k = some ⟨t, .arc, some v⟩ ∧ s.h.cell b 2 = some (.val v)

def arcNewForm (a : Operands) : A2.Stmt := .letv a.x (.arcNew a.T a.v) a.rest

/-- The store with a new `Arc` block of type `t` holding `v`, at the next
    key (`A2.EvalR.arcNew`'s). -/
def arcNewMem (m : A2.Mem) (t : A2.Ty) (v : A2.Val) : A2.Mem :=
  { m with nid := m.nid + 1, blk := A2.upd m.blk m.nid (some ⟨t, .arc, some v⟩) }

/-- `arc_new`'s operand holds the value `s.2`. -/
def arcNewPre (a : Operands) (m : A2.Mem) (s : ArcCallSt × A2.Val) : Prop :=
  m.st a.x = none ∧
  (∃ m1, A2.TakeVal m a.v s.2 m1 ∧ m1.blk m1.nid = none) ∧
  Sim s.1.κ (blkLive m) m.nid s.1.h ∧ ArcInv s.1.h s.1.hs s.1.ws ∧ ArcCallRel m s.1

def arcNewOp (_ : Operands) (s : ArcCallSt × A2.Val) : Option (Heap (RcCell A2.Val) × Nat) :=
  some (arcNew s.1.h s.2)

def arcNewPost (a : Operands) (m : A2.Mem) (s : ArcCallSt × A2.Val)
    (r : Heap (RcCell A2.Val) × Nat) (res : A2.Res) : Prop :=
  ∃ m1, A2.TakeVal m a.v s.2 m1 ∧
    res = .ok ((arcNewMem m1 a.T s.2).set a.x ⟨true, some (.arc m.nid s.2)⟩) (.scope a.x a.rest) ∧
    Sim (upd s.1.κ m.nid (some r.2)) (blkLive (arcNewMem m1 a.T s.2)) (m.nid + 1) r.1 ∧
    ArcInv r.1 (r.2 :: s.1.hs) s.1.ws ∧
    ArcCallRel (arcNewMem m1 a.T s.2) ⟨upd s.1.κ m.nid (some r.2), r.1, r.2 :: s.1.hs, s.1.ws⟩

/-- `arc_new__`, against A2's step (AGORA-1738): A2 makes a block at the next
    key that holds the value, and answers its one share; the model allocates
    the counted block, both counts 1, with the value in its slot.  The key
    stands for the block, and the two hold the same value. -/
theorem arc_new_refines : Refines arcNewForm arcNewPre arcNewOp arcNewPost := by
  refine ⟨fun P a m s ⟨hx, ⟨m1, ht, hfresh⟩, hs, hi, hrel⟩ => ?_⟩
  obtain ⟨hblk, hnid⟩ := takeVal_blk ht
  obtain ⟨hi', _, hp⟩ := arcNew_ok s.2 hs.wf hi
  have hl : (arcNew s.1.h s.2).1.live = upd s.1.h.live s.1.h.nid true := rfl
  have hn : (arcNew s.1.h s.2).1.nid = s.1.h.nid + 1 := rfl
  have hstep : A2.Step P m (arcNewForm a)
      (.ok ((arcNewMem m1 a.T s.2).set a.x ⟨true, some (.arc m1.nid s.2)⟩) (.scope a.x a.rest)) :=
    .letv hx (.arcNew ht hfresh)
  rw [hnid] at hstep
  refine ⟨_, _, rfl, .one hstep, m1, ht, rfl, ?_, hi', ?_⟩
  · have h1 : Sim s.1.κ (blkLive (arcNewMem m1 a.T s.2)) (m.nid + 1) s.1.h := by
      refine hs.allocA (by omega) (fun k hk => ?_) (fun k hk => ?_)
      · show (A2.upd m1.blk m1.nid _ k).isSome = (m.blk k).isSome
        simp only [A2.upd]; rw [ite_eq_right (by rw [hnid]; omega), hblk]
      · have hk' : (A2.upd m1.blk m1.nid _ k).isSome = true := hk
        simp only [A2.upd] at hk'
        by_cases e : k = m1.nid
        · rw [e, hnid]; omega
        · rw [ite_eq_right e, hblk] at hk'
          have := hs.below k hk'; omega
    have h2 := h1.allocB (d := m.nid) (h' := (arcNew s.1.h s.2).1)
      (by show (A2.upd m1.blk m1.nid _ m.nid).isSome = true
          simp [A2.upd, hnid])
      (hs.fresh (Nat.le_refl _)) hl hn
    show Sim (upd s.1.κ m.nid (some (arcNew s.1.h s.2).2)) _ _ _
    rw [hp]; exact h2
  · intro k b hk hb
    show ∃ t v, A2.upd m1.blk m1.nid _ k = some _ ∧ upd s.1.h.cell s.1.h.nid _ b 2 = some _
    simp only [upd] at hk
    by_cases e : k = m.nid
    · rw [ite_eq_left e] at hk; injection hk with hk
      have hbn : b = s.1.h.nid := by rw [← hk, hp]
      exact ⟨a.T, s.2, by simp [A2.upd, hnid, e], by simp [upd, hbn]⟩
    · rw [ite_eq_right e] at hk
      have hbn : b ≠ s.1.h.nid := by have := (hs.low k b hk).2; omega
      have hb' : b ∈ s.1.hs := by
        rcases List.mem_cons.mp hb with h0 | h0
        · exact absurd (h0.trans hp) hbn
        · exact h0
      obtain ⟨t, v, h1, h2⟩ := hrel k b hk hb'
      exact ⟨t, v, by simp only [A2.upd]; rw [ite_eq_right (by rw [hnid]; exact e), hblk]; exact h1,
        by simp only [upd]; rw [ite_eq_right hbn]; exact h2⟩

def arcCloneForm (a : Operands) : A2.Stmt := .letv a.x (.arcClone a.c) a.rest

/-- The handle `c` names the block key `s.2.1` (its share made with the value
    `s.2.2.2`), which stands for the model's block `s.2.2.1`, a strong handle
    given out. -/
def arcClonePre (a : Operands) (m : A2.Mem) (s : ArcCallSt × Nat × Nat × A2.Val) : Prop :=
  m.st a.x = none ∧ (∃ o, m.st a.c = some ⟨o, some (.arc s.2.1 s.2.2.2)⟩) ∧
  s.1.κ s.2.1 = some s.2.2.1 ∧ s.2.2.1 ∈ s.1.hs ∧
  Sim s.1.κ (blkLive m) m.nid s.1.h ∧ ArcInv s.1.h s.1.hs s.1.ws

def arcCloneOp (_ : Operands) (s : ArcCallSt × Nat × Nat × A2.Val) : Option (Heap (RcCell A2.Val)) :=
  cntInc s.1.h s.2.2.1 0

def arcClonePost (a : Operands) (m : A2.Mem) (s : ArcCallSt × Nat × Nat × A2.Val)
    (h' : Heap (RcCell A2.Val)) (res : A2.Res) : Prop :=
  res = .ok (m.set a.x ⟨true, some (.arc s.2.1 s.2.2.2)⟩) (.scope a.x a.rest) ∧
  Sim s.1.κ (blkLive m) m.nid h' ∧ ArcInv h' (s.2.2.1 :: s.1.hs) s.1.ws

/-- `arc_clone__`, against A2's step (AGORA-1738): A2 binds another share of
    the block; the model's strong count goes up by one, on a live block, and
    the handle is added to the ones given out. -/
theorem arc_clone_refines : Refines arcCloneForm arcClonePre arcCloneOp arcClonePost := by
  refine ⟨fun P a m s ⟨hx, ⟨o, hc⟩, _, hp, hs, hi⟩ => ?_⟩
  obtain ⟨h', he, hi', _, hl⟩ := arcClone_ok hs.wf hi hp
  have hn : h'.nid = s.1.h.nid := by
    obtain ⟨hl0, hsz, hc0, _⟩ := hi _ (Or.inl hp)
    simp only [cntInc, load_of hl0 hsz (by omega : 0 < 3) hc0, store_of hl0 hsz (by omega : 0 < 3)] at he
    injection he with he; subst he; rfl
  exact ⟨h', _, he, .one (.letv hx (.arcClone hc)), rfl, hs.congr hl hn, hi'⟩

def arcGetForm (a : Operands) : A2.Stmt := .letv a.x (.arcGet a.c) a.rest

def arcGetPre (a : Operands) (m : A2.Mem) (s : ArcCallSt × Nat × Nat × A2.Val) : Prop :=
  arcClonePre a m s ∧ ArcCallRel m s.1

/-- `arc_get r` as the runtime runs it: the load of the block's value slot,
    where it lies. -/
def arcGetOp (_ : Operands) (s : ArcCallSt × Nat × Nat × A2.Val) : Option A2.Val :=
  match s.1.h.load s.2.2.1 2 with
  | some (.val v) => some v
  | _ => none

def arcGetPost (a : Operands) (m : A2.Mem) (_ : ArcCallSt × Nat × Nat × A2.Val) (v : A2.Val) (res : A2.Res) : Prop :=
  res = .ok (m.set a.x ⟨false, some (A2.lendOf v)⟩) (.scope a.x a.rest)

/-- `arc_get__`, against A2's step (AGORA-1738): through a strong handle the
    slot holds a value, the read of it does not go wrong, and what A2 lends
    is that value, not owned, the store as it was. -/
theorem arc_get_refines : Refines arcGetForm arcGetPre arcGetOp arcGetPost := by
  refine ⟨fun P a m s ⟨⟨hx, ⟨o, hc⟩, hk, hp, _, hi⟩, hrel⟩ => ?_⟩
  obtain ⟨t, v, hb, hv⟩ := hrel _ _ hk hp
  obtain ⟨hl, hsz, _⟩ := hi _ (Or.inl hp)
  exact ⟨v, _, by simp only [arcGetOp, load_of hl hsz (by omega : 2 < 3) hv],
    .one (.letv hx (.arcGet hc hb)), rfl⟩

/-- Non-blocking receive (`chan_try_recv__`): returns the front element if
    present, otherwise `.nothing` immediately without waiting. -/
def chTryRecv {A : Type} (c : ChState A) : ChState A × ChOut A :=
  match c.q with
  | x :: rest => ({ c with q := rest }, .got x)
  | [] => (c, .nothing)

/-- What a receive asks of the store: the channel's block, its queue's
    control address live, and for a queue with a head, its buffer address
    live, no view of the block, and a head that shares no cell with the
    rest (`A2.RecvCheck`: a state the runtime's channels do not leave). -/
def chanRecvPre (a : Operands) (m : A2.Mem) (s : ChanSt) : Prop :=
  m.st a.x = none ∧ (∃ o, m.st a.c = some ⟨o, some (.lk s.k)⟩) ∧ ChRel m s ∧ m.alloc s.c = true ∧
  ∀ v es, s.cs.q = v :: es → m.alloc s.d = true ∧ ¬ A2.HasView m.blk s.k ∧ A2.RecvCheck v es

def chanRecvPost (a : Operands) (m : A2.Mem) (s : ChanSt)
    (r : ChState A2.Val × ChOut A2.Val) (res : A2.Res) : Prop :=
  match s.cs.q with
  | v :: es => r = ({ s.cs with q := es }, .got v) ∧
      res = .ok ((s.put m es s.f).set a.x ⟨true, some (.inr v)⟩) (.scope a.x a.rest) ∧
      ChRel (s.put m es s.f) { s with cs := r.1 }
  | [] => r = (s.cs, .nothing) ∧
      res = .ok (m.set a.x ⟨true, some (.inl (.int 0))⟩) (.scope a.x a.rest)

private theorem chan_recv_run {P : A2.Prog} {w : Bool} {a : Operands} {m : A2.Mem} {s : ChanSt}
    (hp : chanRecvPre a m s) (hw : s.cs.q = [] → w = false ∨ s.cs.closed = true) :
    ∃ res, Run P m (.letv a.x (.chanRecv w a.c) a.rest) res ∧
      chanRecvPost a m s (chTryRecv s.cs) res := by
  obtain ⟨hx, ⟨o, hc⟩, ⟨hb, hfl⟩, hac, hq⟩ := hp
  unfold chanRecvPost chTryRecv
  cases hq' : s.cs.q with
  | nil =>
    rw [hq'] at hb
    have hwf : w = false ∨ s.f ≠ 0 := (hw hq').imp id hfl.1
    exact ⟨_, .one (.letv hx (.chanRecvNone hc hb hac hwf)), rfl, rfl⟩
  | cons v es =>
    rw [hq'] at hb
    obtain ⟨had, hnv, hrc⟩ := hq v es hq'
    exact ⟨_, .one (.letv hx (.chanRecv hc hb hac had hnv hrc)), rfl, rfl,
      s.put_rel m { s.cs with q := es } s.f hfl⟩

def chanRecvForm (a : Operands) : A2.Stmt := .letv a.x (.chanRecv true a.c) a.rest

def chanRecvOp (_ : Operands) (s : ChanSt) : Option (ChState A2.Val × ChOut A2.Val) :=
  chStep s.cs .recv

/-- `chan_recv__`, against A2's step (AGORA-1072).  With a value queued the
    model hands out the front and the A2 form binds it, the block's queue
    the rest (`chanRecv`); closed and empty, both answer none
    (`chanRecvNone`).  Open and empty the receive waits on both sides (the
    model has no step, `B.recv_steps`; A2's thread is blocked), which is not
    a call that returns: the premise leaves it out. -/
theorem chan_recv_refines :
    Refines chanRecvForm (fun a m s => chanRecvPre a m s ∧ (s.cs.q = [] → s.cs.closed = true))
      chanRecvOp chanRecvPost := by
  refine ⟨fun P a m s ⟨hp, hw⟩ => ?_⟩
  obtain ⟨res, hrun, hpost⟩ := chan_recv_run (P := P) (w := true) hp (fun h => Or.inr (hw h))
  refine ⟨chTryRecv s.cs, res, ?_, hrun, hpost⟩
  unfold chanRecvOp chTryRecv
  cases hq : s.cs.q with
  | nil => exact (recv_steps s.cs).2.1 hq (hw hq)
  | cons v es => exact (recv_steps s.cs).1 v es hq

def chanTryRecvForm (a : Operands) : A2.Stmt := .letv a.x (.chanRecv false a.c) a.rest

def chanTryRecvOp (_ : Operands) (s : ChanSt) : Option (ChState A2.Val × ChOut A2.Val) :=
  some (chTryRecv s.cs)

/-- `chan_try_recv__`, against A2's step (AGORA-1072): as `chan_recv__`
    with a value queued, and none at once on an empty queue, open or
    closed. -/
theorem chan_try_recv_refines :
    Refines chanTryRecvForm chanRecvPre chanTryRecvOp chanRecvPost := by
  refine ⟨fun P a m s hp => ?_⟩
  obtain ⟨res, hrun, hpost⟩ := chan_recv_run (P := P) (w := false) hp (fun _ => Or.inl rfl)
  exact ⟨chTryRecv s.cs, res, rfl, hrun, hpost⟩

def chanCloseForm (a : Operands) : A2.Stmt := .letv a.x (.chanClose a.c) a.rest

def chanClosePre (a : Operands) (m : A2.Mem) (s : ChanSt) : Prop :=
  m.st a.x = none ∧ (∃ o, m.st a.c = some ⟨o, some (.lk s.k)⟩) ∧ ChRel m s ∧
  ¬ A2.HasView m.blk s.k

def chanCloseOp (_ : Operands) (s : ChanSt) : Option (ChState A2.Val × ChOut A2.Val) :=
  chStep s.cs .close

def chanClosePost (a : Operands) (m : A2.Mem) (s : ChanSt)
    (r : ChState A2.Val × ChOut A2.Val) (res : A2.Res) : Prop :=
  r = ({ s.cs with closed := true }, .nothing) ∧
  res = .ok ((s.put m s.cs.q 1).set a.x ⟨false, some (.int 0)⟩) (.scope a.x a.rest) ∧
  ChRel (s.put m s.cs.q 1) { s with cs := r.1, f := 1 }

/-- `chan_close__`, against A2's step (AGORA-1072): the flag is set on both
    sides, the queue stays for receivers to drain. -/
theorem chan_close_refines : Refines chanCloseForm chanClosePre chanCloseOp chanClosePost := by
  refine ⟨fun P a m s ⟨hx, ⟨o, hc⟩, ⟨hb, _⟩, hnv⟩ => ?_⟩
  have hop : chanCloseOp a s = some ({ s.cs with closed := true }, .nothing) := by
    simp [chanCloseOp, chStep]
  exact ⟨_, _, hop, .one (.letv hx (.chanClose hc hb hnv)), rfl, rfl,
    s.put_rel m { s.cs with closed := true } 1 (by simp)⟩

/-! ### The runtime's text primitives (AGORA-1164)

`nurl_str_len`, `nurl_str_cat`, `nurl_str_cat3`, `nurl_str_cat4` and
`nurl_strdup`, against A2's steps. The model is `B/StrRt.lean`'s: libc's
`strlen` by its specification (`strlenM`), the copies `memcpy`'s
(`copyAt`), and an empty result the runtime's shared empty string, a static
block (`catM`). The A2 forms are the translation's (`C.Elab.intrNurlP`): the
reads of the arguments come first, as statements of their own, and the call
is a number read (`nurl_str_len`) or a fresh node (the others). -/

/-- A text primitive's state: the address map, the heap, its static
    blocks, the runtime's shared empty string (`nurl__empty_str`), and the
    texts the call reads. -/
structure TextSt where
  ψ : Nat → Option Nat
  h : Heap Nat
  st : Nat → Bool
  e : Nat
  qs : List Src

/-- The fresh text of `n` sources (`nurl_str_cat`: two, `nurl_str_cat3`:
    three, `nurl_str_cat4`: four, `nurl_strdup`: one): each a text in a
    live block, and the shared empty string a static block that holds the
    NUL. -/
def textNewPre (n : Nat) (a : Operands) (m : A2.Mem) (s : TextSt) : Prop :=
  m.st a.x = none ∧ SimS s.ψ m.alloc m.nid s.h s.st ∧ s.qs.length = n ∧
  (∀ q ∈ s.qs, TextAt s.h q.1.1 q.1.2 q.2) ∧ s.st s.e = true ∧ TextAt s.h s.e 0 []

/-- A2 binds an empty node with two fresh addresses (as `string_from`'s
    form). The model's result is a text of the sources' bytes one after the
    other: a fresh block that the node's buffer address stands for, or, when
    the result is empty, the shared empty string with nothing allocated, the
    address map as it was. The sources and the empty string are as they
    were, so each can be read again. -/
def textNewPost (a : Operands) (m : A2.Mem) (s : TextSt) (r : Heap Nat × Nat) (res : A2.Res) :
    Prop :=
  res = .ok (({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true,
                       nid := m.nid + 2 } : A2.Mem).set a.x
              ⟨true, some (.node .int m.nid (m.nid + 1) [])⟩) (.scope a.x a.rest) ∧
  ∃ ψ', SimS ψ' (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2) r.1 s.st ∧
    (ψ' = upd s.ψ (m.nid + 1) (some r.2) ∨ (ψ' = s.ψ ∧ r = (s.h, s.e))) ∧
    TextAt r.1 r.2 0 (srcBytes s.qs) ∧ (∀ q ∈ s.qs, TextAt r.1 q.1.1 q.1.2 q.2) ∧
    TextAt r.1 s.e 0 []

/-- `nurl_str_cat`: `strlen` of both, then the copies (`stdlib/core/string.nu`). -/
def nurlStrCatOp (_ : Operands) (s : TextSt) : Option (Heap Nat × Nat) := catM s.h s.e (s.qs.map (·.1))
/-- `nurl_str_cat3`: the same over three. -/
def nurlStrCat3Op (_ : Operands) (s : TextSt) : Option (Heap Nat × Nat) := catM s.h s.e (s.qs.map (·.1))
/-- `nurl_str_cat4`: the same over four. -/
def nurlStrCat4Op (_ : Operands) (s : TextSt) : Option (Heap Nat × Nat) := catM s.h s.e (s.qs.map (·.1))
/-- `nurl_strdup` (`runtime_core.c` §9a): `""` is the shared empty string;
    otherwise `strlen + 1` cells allocated and copied, the NUL with them. -/
def nurlStrdupOp (_ : Operands) (s : TextSt) : Option (Heap Nat × Nat) := catM s.h s.e (s.qs.map (·.1))

/-- The fresh text, for `n ≥ 1` sources: the model does not go wrong, A2's
    step runs, and the results are related (`textNewPost`). -/
theorem textNew_run {n : Nat} (hn : 0 < n) (P : A2.Prog) (a : Operands) (m : A2.Mem) (s : TextSt)
    (hp : textNewPre n a m s) :
    ∃ r res, catM s.h s.e (s.qs.map (·.1)) = some r ∧ Run P m (.letv a.x (.new .int) a.rest) res ∧
      textNewPost a m s r res := by
  obtain ⟨hx, hs, hlen, hon, hste, hte⟩ := hp
  have hq0 : s.qs ≠ [] := fun e => by rw [e] at hlen; simp at hlen; omega
  have hw := simS_wf hs
  obtain ⟨r, hr, hcase⟩ := catM_ok (e := s.e) hw hq0 hon
  have hfresh := st_fresh hs.2
  -- A2's two addresses, with no block yet
  have h1 : Sim s.ψ (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2)
      (s.h.mask s.st) := by
    refine hs.1.allocA (by omega) (fun i hi => ?_) (fun i hi => ?_)
    · simp only [A2.upd]
      rw [ite_eq_right (show ¬ i = m.nid + 1 by omega), ite_eq_right (show ¬ i = m.nid by omega)]
    · simp only [A2.upd] at hi
      by_cases e1 : i = m.nid + 1
      · omega
      · rw [ite_eq_right e1] at hi
        by_cases e0 : i = m.nid
        · omega
        · rw [ite_eq_right e0] at hi
          have := hs.1.below i hi; omega
  refine ⟨r, _, hr, .one (.letv hx (.new (Or.inl rfl))), rfl, ?_⟩
  rcases hcase with ⟨hnil, rfl⟩ | ⟨_, hr2, hl, hn, _, hoth, hres⟩
  · -- empty: the shared empty string, nothing allocated
    refine ⟨s.ψ, ⟨h1, hs.2⟩, Or.inr ⟨rfl, rfl⟩, by rw [hnil]; exact hte, hon, hte⟩
  · -- a fresh block, the node's buffer address's
    have hne : ∀ b, s.h.live b = true → b ≠ s.h.nid := fun b hb e => by
      rw [e, hw s.h.nid (Nat.le_refl _)] at hb; cases hb
    have hkeep : ∀ b o src, TextAt s.h b o src → TextAt r.1 b o src := fun b o src ht => by
      have hb := hne b ht.1
      exact ht.at_ (by rw [hl]; simp [upd, hb]) (hoth b hb).2 (hoth b hb).1
    have h2 := h1.allocB (d := m.nid + 1) (h' := r.1.mask s.st) (by simp [A2.upd])
      (hs.1.fresh (by omega)) (mask_alloc hfresh hl) hn
    refine ⟨upd s.ψ (m.nid + 1) (some r.2), ⟨by rw [hr2]; exact h2, fun b hb => ?_⟩, Or.inl rfl,
      by rw [hr2]; exact hres, fun q hq => hkeep _ _ _ (hon q hq), hkeep _ _ _ hte⟩
    show b < r.1.nid
    have := hs.2 b hb; omega

theorem nurl_str_cat_refines : Refines (fun a => .letv a.x (.new .int) a.rest) (textNewPre 2)
    nurlStrCatOp textNewPost :=
  ⟨fun P a m s hp => textNew_run (by omega) P a m s hp⟩

theorem nurl_str_cat3_refines : Refines (fun a => .letv a.x (.new .int) a.rest) (textNewPre 3)
    nurlStrCat3Op textNewPost :=
  ⟨fun P a m s hp => textNew_run (by omega) P a m s hp⟩

theorem nurl_str_cat4_refines : Refines (fun a => .letv a.x (.new .int) a.rest) (textNewPre 4)
    nurlStrCat4Op textNewPost :=
  ⟨fun P a m s hp => textNew_run (by omega) P a m s hp⟩

theorem nurl_strdup_refines : Refines (fun a => .letv a.x (.new .int) a.rest) (textNewPre 1)
    nurlStrdupOp textNewPost :=
  ⟨fun P a m s hp => textNew_run (by omega) P a m s hp⟩

/-- `nurl_str_len`'s state: the heap, the text it reads, and the number
    A2's read of the argument answers. -/
structure StrLenSt where
  h : Heap Nat
  q : Src
  l : Nat

/-- The argument is a text in a live block, and A2's read of it (a view's
    length or an owner's, `C.Elab.readP`) answers `l`. -/
def nurlStrLenPre (a : Operands) (m : A2.Mem) (s : StrLenSt) : Prop :=
  m.st a.x = none ∧ A2.Eval m a.i s.l ∧ TextAt s.h s.q.1.1 s.q.1.2 s.q.2

/-- `nurl_str_len`: libc's `strlen` (`stdlib/core/string.nu`). -/
def nurlStrLenOp (_ : Operands) (s : StrLenSt) : Option Nat := strlenM s.h s.q.1.1 s.q.1.2

def nurlStrLenPost (a : Operands) (m : A2.Mem) (s : StrLenSt) (n : Nat) (res : A2.Res) : Prop :=
  n = s.q.2.length ∧ res = .ok (m.set a.x ⟨false, some (.int s.l)⟩) (.scope a.x a.rest)

/-- `nurl_str_len`, against A2's step (AGORA-1164). The model counts the
    text's bytes, every read inside its block, and answers its length; the
    A2 form binds the number its read answers. Neither side changes memory.
    (The number A2 binds is its own, as for `string_len`: A2 does not hold
    a text's bytes.) -/
theorem nurl_str_len_refines : Refines (fun a => .letv a.x (.expr a.i) a.rest) nurlStrLenPre
    nurlStrLenOp nurlStrLenPost :=
  ⟨fun _ _ _ _ ⟨hx, he, ht⟩ => ⟨_, _, strlenM_ok ht, .one (.letv hx (.expr he)), rfl, rfl⟩⟩

/-- (AGORA-1187) `slice_of_str`'s state: the heap, the text it measures, and
    the view of it the argument holds. -/
structure SliceOfStrSt where
  h : Heap Nat
  q : Src
  v : A2.Val

/-- The argument is a view, of a text in a live block. (Owned text is handed
    to it as a view first, as to any parameter that only reads it.) -/
def sliceOfStrPre (a : Operands) (m : A2.Mem) (s : SliceOfStrSt) : Prop :=
  m.st a.x = none ∧ m.st a.s = some ⟨false, some s.v⟩ ∧ TextAt s.h s.q.1.1 s.q.1.2 s.q.2

/-- `slice_of_str` (`stdlib/core/slice.nu`): the text's pointer, and libc's
    `strlen` of it for the length. -/
def sliceOfStrOp (_ : Operands) (s : SliceOfStrSt) : Option Nat := strlenM s.h s.q.1.1 s.q.1.2

def sliceOfStrPost (a : Operands) (m : A2.Mem) (s : SliceOfStrSt) (n : Nat) (res : A2.Res) : Prop :=
  n = s.q.2.length ∧ res = .ok (m.set a.x ⟨false, some s.v⟩) (.scope a.x a.rest)

/-- `slice_of_str`, against A2's step: the model measures the text, every
    read inside its block, and answers the pointer it was handed with that
    length; the A2 form binds a copy of the view. Neither side changes
    memory. (The view's length in A2 is its own, as for `string_data`.) -/
theorem slice_of_str_refines : Refines (fun a => .letv a.x (.var a.s) a.rest) sliceOfStrPre
    sliceOfStrOp sliceOfStrPost :=
  ⟨fun _ _ _ _ ⟨hx, hv, ht⟩ => ⟨_, _, strlenM_ok ht, .one (.letv hx (.copy hv)), rfl, rfl⟩⟩

/-! ### The runtime's text comparisons (AGORA-1164)

`nurl_str_eq`, `nurl_str_cmp`, `nurl_str_starts`, `nurl_str_ends` and
`nurl_str_find` (`stdlib/core/string.nu`) against A2's step. The model is
`B/StrCmp.lean`'s: libc's `strcmp`, `strncmp`, `memcmp` and `strstr` by
their specifications, each read inside its block. The A2 form is the
translation's (`C.Elab.intrNurlP`): the texts' reads come first, as
statements of their own, and the call binds a number A2 does not track
(`.any`). -/

/-- A comparison's state: the heap and the two texts it reads. -/
structure CmpSt where
  h : Heap Nat
  q1 : Src
  q2 : Src

/-- Both arguments are texts in live blocks. -/
def textCmpPre (a : Operands) (m : A2.Mem) (s : CmpSt) : Prop :=
  m.st a.x = none ∧ TextAt s.h s.q1.1.1 s.q1.1.2 s.q1.2 ∧ TextAt s.h s.q2.1.1 s.q2.1.2 s.q2.2

/-- A2 binds the number (it does not track it), and memory is unchanged. -/
def anyBound (a : Operands) (m : A2.Mem) (res : A2.Res) : Prop :=
  ∃ k, res = .ok (m.set a.x ⟨false, some (.int k)⟩) (.scope a.x a.rest)

theorem anyBound_run (P : A2.Prog) (a : Operands) (m : A2.Mem) (hx : m.st a.x = none) (k : Nat) :
    Run P m (.letv a.x (.expr .any) a.rest) (.ok (m.set a.x ⟨false, some (.int k)⟩) (.scope a.x a.rest)) :=
  .one (.letv hx (.expr .any))

/-- `nurl_str_eq`: `strcmp`, then 1 for 0. -/
def nurlStrEqOp (_ : Operands) (s : CmpSt) : Option Nat :=
  (strcmpM s.h s.q1.1.1 s.q1.1.2 s.q2.1.1 s.q2.1.2).map fun c => if c = 0 then 1 else 0

def nurlStrEqPost (a : Operands) (m : A2.Mem) (s : CmpSt) (n : Nat) (res : A2.Res) : Prop :=
  (n = 1 ↔ s.q1.2 = s.q2.2) ∧ (n = 0 ∨ n = 1) ∧ anyBound a m res

/-- `nurl_str_eq`, against A2's step (AGORA-1164): 1 exactly when the texts
    are equal, every read inside their blocks; memory unchanged. -/
theorem nurl_str_eq_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) textCmpPre
    nurlStrEqOp nurlStrEqPost := by
  refine ⟨fun P a m s ⟨hx, t1, t2⟩ => ⟨_, _, by simp [nurlStrEqOp, strcmpM_ok t1 t2]; rfl,
    anyBound_run P a m hx 0, ?_, ?_, 0, rfl⟩⟩
  · rw [← lexCmp_eq_zero]; by_cases h : lexCmp s.q1.2 s.q2.2 = 0 <;> simp [h]
  · by_cases h : lexCmp s.q1.2 s.q2.2 = 0 <;> simp [h]

/-- `nurl_str_cmp`: `strcmp`'s sign, -1, 0 or 1. -/
def nurlStrCmpOp (_ : Operands) (s : CmpSt) : Option Int :=
  (strcmpM s.h s.q1.1.1 s.q1.1.2 s.q2.1.1 s.q2.1.2).map fun c =>
    if c < 0 then -1 else if 0 < c then 1 else 0

def nurlStrCmpPost (a : Operands) (m : A2.Mem) (s : CmpSt) (n : Int) (res : A2.Res) : Prop :=
  n = lexCmp s.q1.2 s.q2.2 ∧ anyBound a m res

theorem lexCmp_sign : ∀ (s1 s2 : List Nat), lexCmp s1 s2 = -1 ∨ lexCmp s1 s2 = 0 ∨ lexCmp s1 s2 = 1
  | [], [] => by simp [lexCmp]
  | [], _ :: _ => by simp [lexCmp]
  | _ :: _, [] => by simp [lexCmp]
  | x :: xs, y :: ys => by
    simp only [lexCmp]
    by_cases h1 : x < y
    · simp [h1]
    by_cases h2 : y < x
    · simp [h1, h2]
    · simp only [h1, h2, ↓reduceIte]; exact lexCmp_sign xs ys

/-- `nurl_str_cmp`, against A2's step (AGORA-1164): the texts' order, every
    read inside their blocks; memory unchanged. -/
theorem nurl_str_cmp_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) textCmpPre
    nurlStrCmpOp nurlStrCmpPost := by
  refine ⟨fun P a m s ⟨hx, t1, t2⟩ => ⟨lexCmp s.q1.2 s.q2.2, _, ?_, anyBound_run P a m hx 0, rfl, 0, rfl⟩⟩
  simp only [nurlStrCmpOp, strcmpM_ok t1 t2, Option.map_some]
  rcases lexCmp_sign s.q1.2 s.q2.2 with h | h | h <;> rw [h] <;> rfl

/-- `nurl_str_starts`: `strlen` of the prefix, `strncmp` over it, 1 for 0. -/
def nurlStrStartsOp (_ : Operands) (s : CmpSt) : Option Nat :=
  (strlenM s.h s.q2.1.1 s.q2.1.2).bind fun n =>
    (strncmpM s.h s.q1.1.1 s.q2.1.1 s.q1.1.2 s.q2.1.2 n).map fun c => if c = 0 then 1 else 0

def nurlStrStartsPost (a : Operands) (m : A2.Mem) (s : CmpSt) (n : Nat) (res : A2.Res) : Prop :=
  (n = 1 ↔ s.q2.2 <+: s.q1.2) ∧ (n = 0 ∨ n = 1) ∧ anyBound a m res

/-- `nurl_str_starts`, against A2's step (AGORA-1164): 1 exactly when the
    second text starts the first, every read inside their blocks. -/
theorem nurl_str_starts_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) textCmpPre
    nurlStrStartsOp nurlStrStartsPost := by
  refine ⟨fun P a m s ⟨hx, t1, t2⟩ => ?_⟩
  obtain ⟨c, hc, hiff⟩ := strncmpM_prefix s.q2.2 s.q1.2 s.q1.1.2 s.q2.1.2 t1.reads t2.reads
  refine ⟨if c = 0 then 1 else 0, _, by simp [nurlStrStartsOp, strlenM_ok t2, hc],
    anyBound_run P a m hx 0, ?_, by by_cases h : c = 0 <;> simp [h], 0, rfl⟩
  rw [← hiff]; by_cases h : c = 0 <;> simp [h]

/-- `nurl_str_ends` (`strEndsM`). -/
def nurlStrEndsOp (_ : Operands) (s : CmpSt) : Option Nat :=
  strEndsM s.h s.q1.1.1 s.q1.1.2 s.q2.1.1 s.q2.1.2

def nurlStrEndsPost (a : Operands) (m : A2.Mem) (s : CmpSt) (n : Nat) (res : A2.Res) : Prop :=
  (n = 1 ↔ s.q2.2 <:+ s.q1.2) ∧ anyBound a m res

/-- `nurl_str_ends`, against A2's step (AGORA-1164): 1 exactly when the
    second text ends the first, every read inside their blocks. -/
theorem nurl_str_ends_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) textCmpPre
    nurlStrEndsOp nurlStrEndsPost := by
  refine ⟨fun P a m s ⟨hx, t1, t2⟩ => ?_⟩
  obtain ⟨r, hr, hiff⟩ := strEndsM_ok t1 t2
  exact ⟨r, _, hr, anyBound_run P a m hx 0, hiff, 0, rfl⟩

/-- `nurl_str_find`: `strstr`, then the offset, or -1 for the null pointer. -/
def nurlStrFindOp (_ : Operands) (s : CmpSt) : Option Int :=
  (strstrM s.h s.q1.1.1 s.q1.1.2 s.q2.1.1 s.q2.1.2).map fun o =>
    match o with
    | none => -1
    | some i => (i : Int)

def nurlStrFindPost (a : Operands) (m : A2.Mem) (s : CmpSt) (n : Int) (res : A2.Res) : Prop :=
  n = (match firstAt s.q2.2 s.q1.2 0 with
       | none => -1
       | some i => (i : Int)) ∧ anyBound a m res

/-- `nurl_str_find`, against A2's step (AGORA-1164): the first offset at
    which the needle starts the haystack (`firstAt`, `firstAt_spec`), or -1,
    every read inside their blocks. -/
theorem nurl_str_find_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) textCmpPre
    nurlStrFindOp nurlStrFindPost := by
  refine ⟨fun P a m s ⟨hx, t1, t2⟩ => ⟨_, _, ?_, anyBound_run P a m hx 0, rfl, 0, rfl⟩⟩
  simp only [nurlStrFindOp, strstrM_ok t1 t2, Option.map_some]

/-! ### The runtime's printers and number texts (AGORA-1169)

`nurl_print`, `nurl_println`, `nurl_eprint`, `nurl_eprintln`, the four
`_int` printers and `nurl_str_int` (`stdlib/runtime_core.c`) against A2's
step. The model is `B/RtOut.lean`'s. The A2 forms are the translation's
(`C.Elab.textOutP`, `C.Elab.numOutP`, `C.Elab.intrNurlP`): a printer binds
its read of the argument to a fresh name (`i`: a view's length, an owner's,
a number), and a literal argument is no statement at all (the literal is a
static text of the module); `nurl_str_int` reads its number in a statement
of its own, then binds a fresh node. A printer writes into the output
capture buffer or a stream, neither a block of the program's heap. -/

/-- A text printer writes the text's bytes, then the newline for the `ln`
    ones; A2 binds its read of the argument, and memory is unchanged. -/
def textOutPost (nl : Bool) (a : Operands) (m : A2.Mem) (s : StrLenSt) (w : List Nat)
    (res : A2.Res) : Prop :=
  w = s.q.2 ++ (if nl then [10] else []) ∧
  res = .ok (m.set a.x ⟨false, some (.int s.l)⟩) (.scope a.x a.rest)

/-- `nurl_print`: `strlen`, then the bytes written. -/
def nurlPrintOp (_ : Operands) (s : StrLenSt) : Option (List Nat) := textOutM s.h s.q.1.1 s.q.1.2
/-- `nurl_println`: the same, then a newline. -/
def nurlPrintlnOp (_ : Operands) (s : StrLenSt) : Option (List Nat) :=
  (textOutM s.h s.q.1.1 s.q.1.2).map (· ++ [10])
/-- `nurl_eprint`: `nurl_print`'s write, on stderr. -/
def nurlEprintOp (_ : Operands) (s : StrLenSt) : Option (List Nat) := textOutM s.h s.q.1.1 s.q.1.2
/-- `nurl_eprintln`: `nurl_println`'s write, on stderr. -/
def nurlEprintlnOp (_ : Operands) (s : StrLenSt) : Option (List Nat) :=
  (textOutM s.h s.q.1.1 s.q.1.2).map (· ++ [10])

/-- `nurl_print`, against A2's step (AGORA-1169): exactly the text's bytes,
    every read inside its block; memory unchanged. -/
theorem nurl_print_refines : Refines (fun a => .letv a.x (.expr a.i) a.rest) nurlStrLenPre
    nurlPrintOp (textOutPost false) :=
  ⟨fun _ _ _ s ⟨hx, he, ht⟩ => ⟨s.q.2, _, textOutM_ok ht, .one (.letv hx (.expr he)), by simp, rfl⟩⟩

theorem nurl_println_refines : Refines (fun a => .letv a.x (.expr a.i) a.rest) nurlStrLenPre
    nurlPrintlnOp (textOutPost true) :=
  ⟨fun _ _ _ s ⟨hx, he, ht⟩ => ⟨s.q.2 ++ [10], _, by simp [nurlPrintlnOp, textOutM_ok ht],
    .one (.letv hx (.expr he)), by simp, rfl⟩⟩

/-- (AGORA-1187) libc's `puts`: the text's bytes, then a newline, on stdout,
    as `nurl_println`'s write. -/
def putsOp (_ : Operands) (s : StrLenSt) : Option (List Nat) :=
  (textOutM s.h s.q.1.1 s.q.1.2).map (· ++ [10])

theorem puts_refines : Refines (fun a => .letv a.x (.expr a.i) a.rest) nurlStrLenPre
    putsOp (textOutPost true) :=
  ⟨fun _ _ _ s ⟨hx, he, ht⟩ => ⟨s.q.2 ++ [10], _, by simp [putsOp, textOutM_ok ht],
    .one (.letv hx (.expr he)), by simp, rfl⟩⟩

theorem nurl_eprint_refines : Refines (fun a => .letv a.x (.expr a.i) a.rest) nurlStrLenPre
    nurlEprintOp (textOutPost false) :=
  ⟨fun _ _ _ s ⟨hx, he, ht⟩ => ⟨s.q.2, _, textOutM_ok ht, .one (.letv hx (.expr he)), by simp, rfl⟩⟩

theorem nurl_eprintln_refines : Refines (fun a => .letv a.x (.expr a.i) a.rest) nurlStrLenPre
    nurlEprintlnOp (textOutPost true) :=
  ⟨fun _ _ _ s ⟨hx, he, ht⟩ => ⟨s.q.2 ++ [10], _, by simp [nurlEprintlnOp, textOutM_ok ht],
    .one (.letv hx (.expr he)), by simp, rfl⟩⟩

/-- A number printer's state: the number it prints and the one A2's read of
    the argument answers. -/
structure NumSt where
  z : Int
  l : Nat

def numOutPre (a : Operands) (m : A2.Mem) (s : NumSt) : Prop :=
  m.st a.x = none ∧ A2.Eval m a.i s.l

/-- A number printer writes the number's decimal text, then the newline for
    the `ln` ones (from a buffer on the C stack); A2 binds its read of the
    argument, and memory is unchanged. -/
def numOutPost (nl : Bool) (a : Operands) (m : A2.Mem) (s : NumSt) (w : List Nat)
    (res : A2.Res) : Prop :=
  w = decText s.z ++ (if nl then [10] else []) ∧
  res = .ok (m.set a.x ⟨false, some (.int s.l)⟩) (.scope a.x a.rest)

/-- `nurl_print_int`: `nurl__int_digits`, then `nurl_print`. -/
def nurlPrintIntOp (_ : Operands) (s : NumSt) : Option (List Nat) := some (decText s.z)
/-- `nurl_println_int`: the digits and the newline, in one write. -/
def nurlPrintlnIntOp (_ : Operands) (s : NumSt) : Option (List Nat) := some (decText s.z ++ [10])
/-- `nurl_eprint_int`: `nurl_print_int`'s write, on stderr. -/
def nurlEprintIntOp (_ : Operands) (s : NumSt) : Option (List Nat) := some (decText s.z)
/-- `nurl_eprintln_int`: `nurl_println_int`'s write, on stderr. -/
def nurlEprintlnIntOp (_ : Operands) (s : NumSt) : Option (List Nat) := some (decText s.z ++ [10])

theorem nurl_print_int_refines : Refines (fun a => .letv a.x (.expr a.i) a.rest) numOutPre
    nurlPrintIntOp (numOutPost false) :=
  ⟨fun _ _ _ _ ⟨hx, he⟩ => ⟨_, _, rfl, .one (.letv hx (.expr he)), by simp, rfl⟩⟩

theorem nurl_println_int_refines : Refines (fun a => .letv a.x (.expr a.i) a.rest) numOutPre
    nurlPrintlnIntOp (numOutPost true) :=
  ⟨fun _ _ _ _ ⟨hx, he⟩ => ⟨_, _, rfl, .one (.letv hx (.expr he)), by simp, rfl⟩⟩

theorem nurl_eprint_int_refines : Refines (fun a => .letv a.x (.expr a.i) a.rest) numOutPre
    nurlEprintIntOp (numOutPost false) :=
  ⟨fun _ _ _ _ ⟨hx, he⟩ => ⟨_, _, rfl, .one (.letv hx (.expr he)), by simp, rfl⟩⟩

theorem nurl_eprintln_int_refines : Refines (fun a => .letv a.x (.expr a.i) a.rest) numOutPre
    nurlEprintlnIntOp (numOutPost true) :=
  ⟨fun _ _ _ _ ⟨hx, he⟩ => ⟨_, _, rfl, .one (.letv hx (.expr he)), by simp, rfl⟩⟩

/-- `nurl_str_int`'s state: the address map, the heap, its static blocks,
    and the number. -/
structure IntSt where
  ψ : Nat → Option Nat
  h : Heap Nat
  st : Nat → Bool
  z : Int

def intNewPre (a : Operands) (m : A2.Mem) (s : IntSt) : Prop :=
  m.st a.x = none ∧ SimS s.ψ m.alloc m.nid s.h s.st

/-- A2 binds an empty node with two fresh addresses (as `string_from`'s
    form); the model's result is a fresh block, the node's buffer address
    stands for it, and it holds the number's decimal text. Every text in
    the heap is as it was. -/
def intNewPost (a : Operands) (m : A2.Mem) (s : IntSt) (r : Heap Nat × Nat) (res : A2.Res) :
    Prop :=
  res = .ok (({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true,
                       nid := m.nid + 2 } : A2.Mem).set a.x
              ⟨true, some (.node .int m.nid (m.nid + 1) [])⟩) (.scope a.x a.rest) ∧
  ∃ ψ', SimS ψ' (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2) r.1 s.st ∧
    ψ' = upd s.ψ (m.nid + 1) (some r.2) ∧ TextAt r.1 r.2 0 (decText s.z) ∧
    ∀ b o src, TextAt s.h b o src → TextAt r.1 b o src

/-- `nurl_str_int` (`runtime_core.c` §2): `nurl_alloc` of the text's length
    plus one, the digits and the NUL stored. -/
def nurlStrIntOp (_ : Operands) (s : IntSt) : Option (Heap Nat × Nat) := intStrM s.h s.z

/-- `nurl_str_int`, against A2's step (AGORA-1169): one fresh block holding
    the number's decimal text and its NUL, which the node's buffer address
    stands for; every other block as it was. -/
theorem nurl_str_int_refines : Refines (fun a => .letv a.x (.new .int) a.rest) intNewPre
    nurlStrIntOp intNewPost := by
  refine ⟨fun P a m s ⟨hx, hs⟩ => ?_⟩
  have hw := simS_wf hs
  obtain ⟨r, hr, hr2, hl, hn, _, hoth, hres⟩ := intStrM_ok s.h s.z
  have hfresh := st_fresh hs.2
  have h1 : Sim s.ψ (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2)
      (s.h.mask s.st) := by
    refine hs.1.allocA (by omega) (fun i hi => ?_) (fun i hi => ?_)
    · simp only [A2.upd]
      rw [ite_eq_right (show ¬ i = m.nid + 1 by omega), ite_eq_right (show ¬ i = m.nid by omega)]
    · simp only [A2.upd] at hi
      by_cases e1 : i = m.nid + 1
      · omega
      · rw [ite_eq_right e1] at hi
        by_cases e0 : i = m.nid
        · omega
        · rw [ite_eq_right e0] at hi
          have := hs.1.below i hi; omega
  refine ⟨r, _, hr, .one (.letv hx (.new (Or.inl rfl))), rfl, ?_⟩
  have hne : ∀ b, s.h.live b = true → b ≠ s.h.nid := fun b hb e => by
    rw [e, hw s.h.nid (Nat.le_refl _)] at hb; cases hb
  have hkeep : ∀ b o src, TextAt s.h b o src → TextAt r.1 b o src := fun b o src ht => by
    have hb := hne b ht.1
    exact ht.at_ (by rw [hl]; simp [upd, hb]) (hoth b hb).2 (hoth b hb).1
  have h2 := h1.allocB (d := m.nid + 1) (h' := r.1.mask s.st) (by simp [A2.upd])
    (hs.1.fresh (by omega)) (mask_alloc hfresh hl) hn
  refine ⟨upd s.ψ (m.nid + 1) (some r.2), ⟨by rw [hr2]; exact h2, fun b hb => ?_⟩, rfl,
    by rw [hr2]; exact hres, hkeep⟩
  show b < r.1.nid
  have := hs.2 b hb; omega

/-! ### `nurl_str_float` (AGORA-1187)

`stdlib/runtime_core.c`'s `nurl_str_float`: the double's shortest
round-tripping decimal text (or `nan`, `inf`, `-inf`) in a fresh block, as
`nurl_str_int`'s number. The text the formatter makes is the state's `t`,
any text with no NUL (digits, a sign, `.`, `e` and the letters of the
non-finite spellings): the refinement holds of every such text, so it does
not depend on the formatter's digits. -/

/-- `nurl_str_float`'s state: the address map, the heap, its static blocks,
    and the text its formatter makes of the double. -/
structure FloatSt where
  ψ : Nat → Option Nat
  h : Heap Nat
  st : Nat → Bool
  t : List Nat

def floatNewPre (a : Operands) (m : A2.Mem) (s : FloatSt) : Prop :=
  m.st a.x = none ∧ SimS s.ψ m.alloc m.nid s.h s.st ∧ ∀ x ∈ s.t, x ≠ 0

/-- A2 binds an empty node with two fresh addresses (as `nurl_str_int`'s
    form); the model's result is a fresh block, the node's buffer address
    stands for it, and it holds the text. Every text in the heap is as it
    was. -/
def floatNewPost (a : Operands) (m : A2.Mem) (s : FloatSt) (r : Heap Nat × Nat) (res : A2.Res) :
    Prop :=
  res = .ok (({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true,
                       nid := m.nid + 2 } : A2.Mem).set a.x
              ⟨true, some (.node .int m.nid (m.nid + 1) [])⟩) (.scope a.x a.rest) ∧
  ∃ ψ', SimS ψ' (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2) r.1 s.st ∧
    ψ' = upd s.ψ (m.nid + 1) (some r.2) ∧ TextAt r.1 r.2 0 s.t ∧
    ∀ b o src, TextAt s.h b o src → TextAt r.1 b o src

/-- `nurl_str_float` (`runtime_core.c`): `nurl_alloc` of the text's length
    plus one, the text and the NUL stored (`textStrM`). -/
def nurlStrFloatOp (_ : Operands) (s : FloatSt) : Option (Heap Nat × Nat) := textStrM s.h s.t

/-- `nurl_str_float`, against A2's step: one fresh block holding the
    double's text and its NUL, which the node's buffer address stands for;
    every other block as it was. -/
theorem nurl_str_float_refines : Refines (fun a => .letv a.x (.new .int) a.rest) floatNewPre
    nurlStrFloatOp floatNewPost := by
  refine ⟨fun P a m s ⟨hx, hs, hnz⟩ => ?_⟩
  have hw := simS_wf hs
  obtain ⟨r, hr, hr2, hl, hn, _, hoth, hres⟩ := textStrM_ok s.h s.t hnz
  have hfresh := st_fresh hs.2
  have h1 : Sim s.ψ (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2)
      (s.h.mask s.st) := by
    refine hs.1.allocA (by omega) (fun i hi => ?_) (fun i hi => ?_)
    · simp only [A2.upd]
      rw [ite_eq_right (show ¬ i = m.nid + 1 by omega), ite_eq_right (show ¬ i = m.nid by omega)]
    · simp only [A2.upd] at hi
      by_cases e1 : i = m.nid + 1
      · omega
      · rw [ite_eq_right e1] at hi
        by_cases e0 : i = m.nid
        · omega
        · rw [ite_eq_right e0] at hi
          have := hs.1.below i hi; omega
  refine ⟨r, _, hr, .one (.letv hx (.new (Or.inl rfl))), rfl, ?_⟩
  have hne : ∀ b, s.h.live b = true → b ≠ s.h.nid := fun b hb e => by
    rw [e, hw s.h.nid (Nat.le_refl _)] at hb; cases hb
  have hkeep : ∀ b o src, TextAt s.h b o src → TextAt r.1 b o src := fun b o src ht => by
    have hb := hne b ht.1
    exact ht.at_ (by rw [hl]; simp [upd, hb]) (hoth b hb).2 (hoth b hb).1
  have h2 := h1.allocB (d := m.nid + 1) (h' := r.1.mask s.st) (by simp [A2.upd])
    (hs.1.fresh (by omega)) (mask_alloc hfresh hl) hn
  refine ⟨upd s.ψ (m.nid + 1) (some r.2), ⟨by rw [hr2]; exact h2, fun b hb => ?_⟩, rfl,
    by rw [hr2]; exact hres, hkeep⟩
  show b < r.1.nid
  have := hs.2 b hb; omega

/-- `nurl_argv_get` (`runtime_core.c` §4): a fresh block of `nurl_alloc`
    holding the argument's text (C's, with no NUL) and its NUL, the empty
    text out of range: the state's `t` (AGORA-1187). -/
def nurlArgvGetOp (_ : Operands) (s : FloatSt) : Option (Heap Nat × Nat) := textStrM s.h s.t

/-- `nurl_argv_get`, against A2's step: as `nurl_str_float`'s, of any text
    with no NUL the process was given. -/
theorem nurl_argv_get_refines : Refines (fun a => .letv a.x (.new .int) a.rest) floatNewPre
    nurlArgvGetOp floatNewPost := nurl_str_float_refines

/-- (AGORA-1187) `nurl_read_file` (`runtime_core.c` §4): the file read whole
    into a fresh block through `nurl_alloc` (`nurl__read_all`), its bytes
    and then a NUL. A text is its bytes up to the first NUL, so the model's
    text is that prefix, and the block holds the rest after it (`textJunkM`;
    the state is `nurl_str_float`'s and that rest). On an error opening or
    reading the file the runtime ends the process (`exit(1)`): a run that
    goes on past the call is one where the call returned. (Its path is
    read by a statement before this one.) -/
def readFilePre (a : Operands) (m : A2.Mem) (s : FloatSt × List Nat) : Prop := floatNewPre a m s.1

def nurlReadFileOp (_ : Operands) (s : FloatSt × List Nat) : Option (Heap Nat × Nat) :=
  textJunkM s.1.h s.1.t s.2

def readFilePost (a : Operands) (m : A2.Mem) (s : FloatSt × List Nat) (r : Heap Nat × Nat)
    (res : A2.Res) : Prop :=
  floatNewPost a m s.1 r res

/-- `nurl_read_file`, against A2's step: one fresh block holding the file's
    text and its NUL, and what follows, which the node's buffer address
    stands for; every other block as it was. -/
theorem nurl_read_file_refines : Refines (fun a => .letv a.x (.new .int) a.rest) readFilePre
    nurlReadFileOp readFilePost := by
  refine ⟨fun P a m s ⟨hx, hs, hnz⟩ => ?_⟩
  have hw := simS_wf hs
  obtain ⟨r, hr, hr2, hl, hn, _, hoth, hres⟩ := textJunkM_ok s.1.h s.1.t s.2 hnz
  have hfresh := st_fresh hs.2
  have h1 : Sim s.1.ψ (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2)
      (s.1.h.mask s.1.st) := by
    refine hs.1.allocA (by omega) (fun i hi => ?_) (fun i hi => ?_)
    · simp only [A2.upd]
      rw [ite_eq_right (show ¬ i = m.nid + 1 by omega), ite_eq_right (show ¬ i = m.nid by omega)]
    · simp only [A2.upd] at hi
      by_cases e1 : i = m.nid + 1
      · omega
      · rw [ite_eq_right e1] at hi
        by_cases e0 : i = m.nid
        · omega
        · rw [ite_eq_right e0] at hi
          have := hs.1.below i hi; omega
  refine ⟨r, _, hr, .one (.letv hx (.new (Or.inl rfl))), rfl, ?_⟩
  have hne : ∀ b, s.1.h.live b = true → b ≠ s.1.h.nid := fun b hb e => by
    rw [e, hw s.1.h.nid (Nat.le_refl _)] at hb; cases hb
  have hkeep : ∀ b o src, TextAt s.1.h b o src → TextAt r.1 b o src := fun b o src ht => by
    have hb := hne b ht.1
    exact ht.at_ (by rw [hl]; simp [upd, hb]) (hoth b hb).2 (hoth b hb).1
  have h2 := h1.allocB (d := m.nid + 1) (h' := r.1.mask s.1.st) (by simp [A2.upd])
    (hs.1.fresh (by omega)) (mask_alloc hfresh hl) hn
  refine ⟨upd s.1.ψ (m.nid + 1) (some r.2), ⟨by rw [hr2]; exact h2, fun b hb => ?_⟩, rfl,
    by rw [hr2]; exact hres, hkeep⟩
  show b < r.1.nid
  have := hs.2 b hb; omega

/-- (AGORA-1187) `nurl_read_line` (`runtime_core.c`): a line of stdin read
    into a fresh block through `nurl_alloc` (grown through `nurl_realloc`),
    its bytes and then a NUL; at the end of input a block holding only its
    NUL. The text is its bytes up to the first NUL, the block may hold more
    after it, as `nurl_read_file`'s (`textJunkM`). -/
def nurlReadLineOp (_ : Operands) (s : FloatSt × List Nat) : Option (Heap Nat × Nat) :=
  textJunkM s.1.h s.1.t s.2

/-- `nurl_read_line`, against A2's step: as `nurl_read_file`'s. -/
theorem nurl_read_line_refines : Refines (fun a => .letv a.x (.new .int) a.rest) readFilePre
    nurlReadLineOp readFilePost := nurl_read_file_refines

/-- (AGORA-1187) `nurl_argv_count` (`runtime_core.c` §4): the number of
    arguments the process was given, `g_argc`, read; nothing of the heap read
    or changed. Its state is that number. -/
def argcPre (a : Operands) (m : A2.Mem) (_ : Nat) : Prop := m.st a.x = none

def nurlArgvCountOp (_ : Operands) (n : Nat) : Option Nat := some n

def argcPost (a : Operands) (m : A2.Mem) (_ : Nat) (_ : Nat) (res : A2.Res) : Prop :=
  anyBound a m res

/-- `nurl_argv_count`, against A2's step: a number A2 does not track, the
    heap unchanged. -/
theorem nurl_argv_count_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) argcPre
    nurlArgvCountOp argcPost :=
  ⟨fun P a m n hx => ⟨n, _, rfl, anyBound_run P a m hx 0, 0, rfl⟩⟩

/-- (AGORA-1310) `nurl_is_nan` / `nurl_is_inf` (`runtime_core.c`): `isnan` /
    `isinf` of the double it is handed, 1 or 0; nothing of the heap read or
    changed. Its state is that answer. -/
def nurlIsNanOp (_ : Operands) (n : Nat) : Option Nat := some n
def nurlIsInfOp (_ : Operands) (n : Nat) : Option Nat := some n

/-- `nurl_is_nan`, against A2's step: a number A2 does not track, the heap
    unchanged (its operand read by a statement before this one). -/
theorem nurl_is_nan_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) argcPre
    nurlIsNanOp argcPost :=
  ⟨fun P a m n hx => ⟨n, _, rfl, anyBound_run P a m hx 0, 0, rfl⟩⟩

/-- `nurl_is_inf`, against A2's step: as `nurl_is_nan`'s. -/
theorem nurl_is_inf_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) argcPre
    nurlIsInfOp argcPost :=
  ⟨fun P a m n hx => ⟨n, _, rfl, anyBound_run P a m hx 0, 0, rfl⟩⟩

/-! ### `nurl_str_to_int` (AGORA-1170)

`stdlib/core/string.nu`'s `nurl_str_to_int`, NURL code since AGORA-1170 (it
was libc's `atoll`), against A2's step. The model is `B/StrToInt.lean`'s, its
code read for read. The A2 form is the translation's: the text's read comes
first, as a statement of its own, and the call binds a number A2 does not
track (`.any`). -/

/-- `nurl_str_to_int`'s state: the heap and the text it reads. -/
structure ToIntSt where
  h : Heap Nat
  q : Src

def toIntPre (a : Operands) (m : A2.Mem) (s : ToIntSt) : Prop :=
  m.st a.x = none ∧ TextAt s.h s.q.1.1 s.q.1.2 s.q.2

/-- `nurl_str_to_int`: white space, a sign, the digits, saturated. -/
def nurlStrToIntOp (_ : Operands) (s : ToIntSt) : Option Int := strToIntM s.h s.q.1.1 s.q.1.2

def toIntPost (a : Operands) (m : A2.Mem) (_ : ToIntSt) (_ : Int) (res : A2.Res) : Prop :=
  anyBound a m res

/-- `nurl_str_to_int`, against A2's step (AGORA-1170): it does not go wrong,
    every read inside the text's block, at or before its NUL; memory
    unchanged. -/
theorem nurl_str_to_int_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) toIntPre
    nurlStrToIntOp toIntPost := by
  refine ⟨fun P a m s ⟨hx, ht⟩ => ?_⟩
  obtain ⟨r, hr⟩ := strToIntM_ok ht
  exact ⟨r, _, hr, anyBound_run P a m hx 0, 0, rfl⟩

/-! ### `nurl_str_get` (AGORA-1337)

`stdlib/core/string.nu`'s `nurl_str_get s str i idx → i`, against A2's step.
It answers 0 for a negative index. Otherwise it measures the text with
libc's `strnlen` up to `idx + 1` bytes, answers 0 when the NUL comes at or
before `idx`, and else reads the byte at `idx` (`& … 255`). The model is that
code read for read: a bounded scan (`scanCap`) and one load. Inside a text,
every read stays in its block, at or before its NUL. The A2 form is
`nurl_str_to_int`'s: its operands are read by statements of their own before
this one, and the call binds a number A2 does not track (`.any`). -/

/-- libc's `strnlen` from cell `o` of block `b`, reading at most `c` cells:
    the cells before the first 0, at most `c` of them; `none` where a read
    would leave the block. -/
def scanCap (h : Heap Nat) (b : Nat) : Nat → Nat → Option Nat
  | _, 0 => some 0
  | o, c + 1 =>
    match h.load b o with
    | none => none
    | some 0 => some 0
    | some (_ + 1) => (scanCap h b (o + 1) c).map (· + 1)

/-- `strnlen` of a text, bounded by `c`, answers the lesser of `c` and the
    text's length, reading inside its block. -/
theorem scanCap_ok {h : Heap Nat} {b : Nat} : ∀ (c o : Nat) (src : List Nat), TextAt h b o src →
    scanCap h b o c = some (min c src.length) := by
  intro c
  induction c with
  | zero => intro o src _; simp [scanCap]
  | succ c ih =>
    intro o src ht
    have hld : h.load b o = h.cell b o := by
      obtain ⟨hl, hlt, _⟩ := ht
      simp only [Heap.load, hl, true_and]
      rw [ite_eq_left (by omega)]
    cases src with
    | nil =>
      have h0 : h.cell b o = some 0 := by simpa using ht.2.2.2.2
      simp [scanCap, hld, h0]
    | cons x s =>
      have hx : h.cell b o = some x := by
        have := ht.2.2.1 0 (by simp)
        rw [Nat.add_zero, List.getElem_cons_zero] at this; exact this
      have hne : x ≠ 0 := ht.2.2.2.1 x (by simp)
      obtain ⟨y, rfl⟩ : ∃ y, x = y + 1 := ⟨x - 1, by omega⟩
      have hr := ih (o + 1) s ht.tail
      simp only [scanCap, hld, hx, hr, Option.map_some, List.length_cons]
      congr 1; omega

/-- `nurl_str_get`: 0 for a negative index, else `strnlen` up to `idx + 1`,
    then the byte at `idx` before the NUL, else 0. -/
def strGetM (h : Heap Nat) (b o : Nat) (i : Int) : Option Int :=
  if i < 0 then some 0 else
  match scanCap h b o (i.toNat + 1) with
  | none => none
  | some n => if i.toNat < n then (h.load b (o + i.toNat)).map fun c => ((c % 256 : Nat) : Int)
    else some 0

/-- Inside a text, `nurl_str_get` does not go wrong, whatever the index. -/
theorem strGetM_ok {h : Heap Nat} {b o : Nat} {src : List Nat} (ht : TextAt h b o src) (i : Int) :
    ∃ r, strGetM h b o i = some r := by
  unfold strGetM
  by_cases hi : i < 0
  · exact ⟨0, by simp [hi]⟩
  · simp only [hi, ↓reduceIte, scanCap_ok _ _ _ ht]
    by_cases hk : i.toNat < min (i.toNat + 1) src.length
    · simp only [hk, ↓reduceIte]
      have hk' : i.toNat < src.length := by omega
      have hld : h.load b (o + i.toNat) = some src[i.toNat] := by
        obtain ⟨hl, hlt, hc, _⟩ := ht
        simp only [Heap.load, hl, true_and]
        rw [ite_eq_left (by omega), hc _ hk']
      rw [hld]
      exact ⟨_, rfl⟩
    · simp only [hk, ↓reduceIte]; exact ⟨0, rfl⟩

/-- `nurl_str_get`'s state: the heap, the text it reads, and the index. -/
structure StrGetSt where
  h : Heap Nat
  q : Src
  i : Int

def strGetPre (a : Operands) (m : A2.Mem) (s : StrGetSt) : Prop :=
  m.st a.x = none ∧ TextAt s.h s.q.1.1 s.q.1.2 s.q.2

def nurlStrGetOp (_ : Operands) (s : StrGetSt) : Option Int := strGetM s.h s.q.1.1 s.q.1.2 s.i

def strGetPost (a : Operands) (m : A2.Mem) (_ : StrGetSt) (_ : Int) (res : A2.Res) : Prop :=
  anyBound a m res

/-- `nurl_str_get`, against A2's step (AGORA-1337): it does not go wrong,
    every read inside the text's block, at or before its NUL; memory
    unchanged. -/
theorem nurl_str_get_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) strGetPre
    nurlStrGetOp strGetPost := by
  refine ⟨fun P a m s ⟨hx, ht⟩ => ?_⟩
  obtain ⟨r, hr⟩ := strGetM_ok ht s.i
  exact ⟨r, _, hr, anyBound_run P a m hx 0, 0, rfl⟩

/-! ### `string_get` (AGORA-1327)

`stdlib/core/string.nu`'s `string_get String str i idx → i`: `vec_get` of
the string's buffer (`__sbuf str`, the control block the `String` holds),
the byte at `idx` where it is inside the length, else 0. The model is that
read: `get` of the buffer (`vec_get`'s model, `B.vec_get_refines`), a
negative index answering 0 as nurlc's `vec_get` does (its index is not below
0 there). Inside the buffer the read stays in its block; past the length it
reads no cell. The A2 form is `nurl_str_get`'s: the string's length read
and the index read by statements before this one, and the call binds a
number A2 does not track (`.any`). -/

/-- `string_get`'s state: the heap, the buffer's control block and its
    bytes, and the index. -/
structure StrByteSt where
  h : Heap Nat
  rv : RVec
  es : List Nat
  i : Int

def stringGetPre (a : Operands) (m : A2.Mem) (s : StrByteSt) : Prop :=
  m.st a.x = none ∧ Rep s.h s.rv s.es

/-- `string_get`: 0 for a negative index, else `get` of the buffer: the
    byte where the index is inside the length, 0 past it. -/
def stringGetOp (_ : Operands) (s : StrByteSt) : Option Int :=
  if s.i < 0 then some 0 else
  (get s.h s.rv s.i.toNat).map fun r => match r with
    | some c => ((c % 256 : Nat) : Int)
    | none => 0

/-- The answer is the byte at the index, 0 outside the buffer; A2 binds a
    number it does not track, and memory is unchanged. -/
def stringGetPost (a : Operands) (m : A2.Mem) (s : StrByteSt) (r : Int) (res : A2.Res) : Prop :=
  r = (if s.i < 0 then 0 else match s.es[s.i.toNat]? with
    | some c => ((c % 256 : Nat) : Int)
    | none => 0) ∧ anyBound a m res

/-- `string_get`, against A2's step (AGORA-1327): it does not go wrong, it
    answers the byte at the index (0 outside the buffer), every read inside
    the buffer's block; memory unchanged. -/
theorem string_get_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) stringGetPre
    stringGetOp stringGetPost := by
  refine ⟨fun P a m s ⟨hx, hr⟩ => ?_⟩
  by_cases hi : s.i < 0
  · exact ⟨0, _, by simp [stringGetOp, hi], anyBound_run P a m hx 0, by simp [hi], 0, rfl⟩
  · refine ⟨_, _, by simp only [stringGetOp, hi, ↓reduceIte, get_ok hr, Option.map_some]; rfl,
      anyBound_run P a m hx 0, ?_, 0, rfl⟩
    simp only [hi, ↓reduceIte]

/-! ### `string_new`, `string_with_cap` and `string_eq` (AGORA-1306)

An empty string's fresh buffer

`string_new` and `string_with_cap` make a `String` that holds nothing: a
fresh buffer of some capacity, the NUL in its first cell. -/

/-- A fresh empty string's buffer: a block of `cap` cells from `nurl_alloc`,
    the NUL at cell 0, the control block's length 0. -/
def strFresh (h : Heap Nat) (cap : Nat) : Option (Heap Nat × RVec) :=
  let (h1, d) := h.alloc cap
  (h1.store d 0 0).map fun h2 => (h2, ⟨some d, 0, cap⟩)

theorem str_fresh_agree {m : A2.Mem} {h : Heap Nat} {cap : Nat}
    (ha : Agree2 m h) (hw : h.WF) (hc : 0 < cap) :
    ∃ h' v', strFresh h cap = some (h', v') ∧ SRep h' v' [] ∧ h'.WF ∧
      v'.data = some m.nid ∧ v'.cap = cap ∧
      Agree2 { m with alloc := A2.upd m.alloc m.nid true, nid := m.nid + 1 } h' := by
  let h1 := (h.alloc cap).1
  have h1_live_d : h1.live h.nid = true := by simp [h1, Heap.alloc, upd]
  have h1_size_d : h1.size h.nid = cap := by simp [h1, Heap.alloc, upd]
  let h2 : Heap Nat := { h1 with cell := upd h1.cell h.nid (upd (h1.cell h.nid) 0 (some 0)) }
  refine ⟨h2, ⟨some h.nid, 0, cap⟩, ?_, ?_, ?_, by rw [ha.2], rfl, ?_⟩
  · unfold strFresh
    show (h1.store h.nid 0 0).map (fun h2 => (h2, (⟨some h.nid, 0, cap⟩ : RVec))) = _
    simp only [Heap.store, h1_live_d, h1_size_d, hc, and_self, ↓reduceIte, Option.map_some, h2]
  · refine ⟨⟨rfl, Nat.zero_le _, ?_⟩, hc, h.nid, rfl, ?_⟩
    · exact ⟨h1_live_d, h1_size_d, fun i hi => absurd hi (by simp)⟩
    · show (upd h1.cell h.nid _) h.nid 0 = some 0
      simp [upd]
  · intro b hb
    have hb' : h.nid + 1 ≤ b := hb
    show (h.alloc cap).1.live b = false
    simp only [Heap.alloc, upd]
    rw [ite_eq_right (by omega)]
    exact hw b (by omega)
  · refine ⟨?_, ?_⟩
    · show A2.upd m.alloc m.nid true = upd h.live h.nid true
      rw [ha.1, ha.2]; rfl
    · show m.nid + 1 = h.nid + 1; rw [ha.2]

/-- The state of a call that makes an empty string: the block map, the
    heap and its static blocks. -/
abbrev FreshSt := (Nat → Option Nat) × Heap Nat × (Nat → Bool)

def freshPre (a : Operands) (m : A2.Mem) (s : FreshSt) : Prop :=
  m.st a.x = none ∧ SimS s.1 m.alloc m.nid s.2.1 s.2.2

/-- The store A2's `.new .int` binding of `x` leaves: two fresh addresses,
    `x` the empty node over them (`stringFromPost`'s). -/
def freshMem (a : Operands) (m : A2.Mem) : A2.Mem :=
  ({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true,
             nid := m.nid + 2 } : A2.Mem).set a.x ⟨true, some (.node .int m.nid (m.nid + 1) [])⟩

/-- After an empty string is made (A2: `.new .int`, two fresh addresses):
    the block map takes the buffer address to the new block, and the string
    holds no bytes. -/
def freshPost (a : Operands) (m : A2.Mem) (s : FreshSt) (r : Heap Nat × RVec) (res : A2.Res) :
    Prop :=
  res = .ok (freshMem a m) (.scope a.x a.rest) ∧
  SimS (upd s.1 (m.nid + 1) (some s.2.1.nid))
    (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2) r.1 s.2.2 ∧
  SRel (upd s.1 (m.nid + 1) (some s.2.1.nid)) r.1 r.2 m.nid (m.nid + 1) []

/-- An empty string made, against A2's step: as `string_from`'s, with no
    source. -/
theorem str_fresh_run (P : A2.Prog) (a : Operands) (m : A2.Mem) (s : FreshSt) {cap : Nat}
    (hc : 0 < cap) (hp : freshPre a m s) :
    ∃ r, strFresh s.2.1 cap = some r ∧ r.2.cap = cap ∧
      Run P m (.letv a.x (.new .int) a.rest) (.ok (freshMem a m) (.scope a.x a.rest)) ∧
      freshPost a m s r (.ok (freshMem a m) (.scope a.x a.rest)) := by
  obtain ⟨hx, hs⟩ := hp
  obtain ⟨h', v', he, hr', _, hd0, hcap, ⟨hl0, hn0⟩⟩ :=
    str_fresh_agree (m := { m with alloc := s.2.1.live, nid := s.2.1.nid }) ⟨rfl, rfl⟩
      (simS_wf hs) hc
  have hd : v'.data = some s.2.1.nid := hd0
  have hl : h'.live = upd s.2.1.live s.2.1.nid true := hl0.symm
  have hn : h'.nid = s.2.1.nid + 1 := hn0.symm
  have hfresh := st_fresh hs.2
  have h1 : Sim s.1 (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2)
      (s.2.1.mask s.2.2) := by
    refine hs.1.allocA (by omega) (fun i hi => ?_) (fun i hi => ?_)
    · simp only [A2.upd]
      rw [ite_eq_right (show ¬ i = m.nid + 1 by omega), ite_eq_right (show ¬ i = m.nid by omega)]
    · simp only [A2.upd] at hi
      by_cases e1 : i = m.nid + 1
      · omega
      · rw [ite_eq_right e1] at hi
        by_cases e0 : i = m.nid
        · omega
        · rw [ite_eq_right e0] at hi
          have := hs.1.below i hi; omega
  have h2 := h1.allocB (d := m.nid + 1) (h' := h'.mask s.2.2) (by simp [A2.upd])
    (hs.1.fresh (by omega)) (mask_alloc hfresh hl) hn
  refine ⟨(h', v'), he, hcap, .one (.letv hx (.new (Or.inl rfl))), rfl, ⟨h2, fun b hb => ?_⟩,
    ⟨hr', ?_, ?_, by omega⟩⟩
  · show b < h'.nid
    have := hs.2 b hb; omega
  · rw [hd]; simp [upd]
  · simp only [upd]; rw [ite_eq_right (by omega)]; exact hs.1.fresh (Nat.le_refl _)

/-- (AGORA-1306) `string_new` (`stdlib/core/string.nu`): `_vec_with_room` of
    one byte, a first buffer of `growCap 0 1` cells from `nurl_alloc`
    (`__vec_grow_to` from an empty `Vec`), then the NUL at cell 0.  (The
    24-byte control block from `nurl_zalloc` is not in the model, as for
    `string_from`.) -/
def stringNewOp (_ : Operands) (s : FreshSt) : Option (Heap Nat × RVec) :=
  strFresh s.2.1 (growCap 0 1)

/-- `string_new`, against A2's step (AGORA-1306): A2 makes an empty node of
    numbers with two fresh addresses; the model allocates the buffer and
    seals it with a NUL. The new block is the buffer address's. -/
theorem string_new_refines : Refines (fun a => .letv a.x (.new .int) a.rest) freshPre
    stringNewOp freshPost := by
  refine ⟨fun P a m s hp => ?_⟩
  obtain ⟨r, he, _, hrun, hpost⟩ :=
    str_fresh_run P a m s (Nat.lt_of_lt_of_le (Nat.succ_pos 0) (growCap_ge 0 1)) hp
  exact ⟨r, _, he, hrun, hpost⟩

/-- `vec_reserve`'s growth of an empty control block (`vec_with_cap`'s), past
    its size checks: a first buffer of `growCapE 0 n` cells, the heap's next
    fresh block. -/
theorem reserveZ_vecNew {α : Type} {z : Nat} {h : Heap α} {n : Nat} {r : Heap α × RVec}
    (hn : 0 < n) (hz : reserveZ z h vecNew n = some r) :
    r = ((h.alloc (growCapE 0 n)).1, ⟨some h.nid, 0, growCapE 0 n⟩) := by
  have hg : n > 0 ∧ vecNew.cap - vecNew.len < n := by simp [vecNew]; omega
  have hE : reserveE h vecNew n =
      some ((h.alloc (growCapE 0 n)).1, ⟨some h.nid, 0, growCapE 0 n⟩) := by
    unfold reserveE growToE
    rw [ite_eq_left hg]
    have hc : vecNew.cap < vecNew.len + n := by simp [vecNew]; omega
    rw [ite_eq_left hc]
    simp only [vecNew, Nat.zero_add]
    rfl
  have hck : (countAdd vecNew.len n).isSome ∧
      (allocSize z (growCapE vecNew.cap (vecNew.len + n))).isSome := by
    unfold reserveZ at hz
    rw [ite_eq_left hg] at hz
    revert hz
    cases countAdd (vecNew.len : Int) (n : Int) with
    | none => intro hz; cases hz
    | some _ =>
      cases allocSize z (growCapE vecNew.cap (vecNew.len + n)) with
      | none => intro hz; cases hz
      | some _ => intro _; exact ⟨rfl, rfl⟩
  rw [reserveZ_eq (.inr hck), hE] at hz
  exact (Option.some.inj hz).symm

/-- (AGORA-1306) `string_with_cap n` (`stdlib/core/string.nu`): room for `n`
    bytes and the NUL. The count `n + 1` (`alloc_count_add`, whose panic is
    the `none` inside; 1 for `n ≤ 0`), then `vec_with_cap [u]` of it:
    `vec_reserve`'s growth of an empty control block of one-byte elements
    (`reserveZ`: a first buffer of `growCapE 0` of the count, at least 4, or
    the size check's panic), then the NUL at cell 0. (The 24-byte control
    block from `nurl_zalloc` is not in the model, as for `vec_with_cap`.) -/
def stringWithCapOp (_ : Operands) (s : FreshSt × Int) : Option (Option (Heap Nat × RVec)) :=
  match (if s.2 > 0 then countAdd s.2 1 else some 1) with
  | none => some none
  | some want =>
    match reserveZ 1 s.1.2.1 vecNew want.toNat with
    | none => some none
    | some (h1, v1) =>
      match v1.data with
      | none => none
      | some d => (h1.store d 0 0).map fun h2 => some (h2, v1)

def stringWithCapPre (a : Operands) (m : A2.Mem) (s : FreshSt × Int) : Prop := freshPre a m s.1

/-- After it: the panic, from the store as it was, where a count or size
    check refuses; else an empty string, as `string_new`'s, with room for
    `n` bytes and the NUL. -/
def stringWithCapPost (a : Operands) (m : A2.Mem) (s : FreshSt × Int)
    (r : Option (Heap Nat × RVec)) (res : A2.Res) : Prop :=
  match r with
  | none => res = .panic m
  | some r => freshPost a m s.1 r res ∧ s.2.toNat + 1 ≤ r.2.cap

/-- `string_with_cap`, against A2's steps (AGORA-1306): the checks' panic
    before anything the model sees, else `string_new`'s binding with a
    buffer of the asked room. -/
theorem string_with_cap_refines :
    Refines (fun a => .ite .any (.letv a.x (.new .int) a.rest) .panic) stringWithCapPre
      stringWithCapOp stringWithCapPost := by
  refine ⟨fun P a m s hp => ?_⟩
  obtain ⟨⟨ψ, h, st⟩, n⟩ := s
  cases hw : (if n > 0 then countAdd n 1 else some 1) with
  | none =>
    exact ⟨none, .panic m, by simp only [stringWithCapOp, hw], .more (.iteF .any) (.one .panic), rfl⟩
  | some want =>
    have hwant : 0 < want.toNat ∧ n.toNat + 1 ≤ want.toNat := by
      by_cases hn : n > 0
      · rw [ite_eq_left hn] at hw
        unfold countAdd at hw
        split at hw
        · cases hw
        · injection hw with hw; subst hw; omega
      · rw [ite_eq_right hn] at hw
        injection hw with hw; subst hw; omega
    cases hz : reserveZ 1 h vecNew want.toNat with
    | none =>
      exact ⟨none, .panic m, by simp only [stringWithCapOp, hw, hz], .more (.iteF .any) (.one .panic), rfl⟩
    | some r1 =>
      have hr1 := reserveZ_vecNew hwant.1 hz
      subst hr1
      have hcap : 0 < growCapE 0 want.toNat :=
        Nat.lt_of_lt_of_le hwant.1 (growCapE_ge 0 want.toNat)
      obtain ⟨r, he, hrc, hrun, hpost⟩ := str_fresh_run P a m (ψ, h, st) hcap hp
      refine ⟨some r, _, ?_, .more (.iteT (n := 1) .any Nat.one_ne_zero) hrun, hpost, ?_⟩
      · have he' : Option.map (fun h2 => (h2, (⟨some h.nid, 0, growCapE 0 want.toNat⟩ : RVec)))
            ((h.alloc (growCapE 0 want.toNat)).1.store h.nid 0 0) = some r := he
        simp only [stringWithCapOp, hw, hz]
        revert he'
        cases ((h.alloc (growCapE 0 want.toNat)).1.store h.nid 0 0) with
        | none => intro e; cases e
        | some h2 => intro e; simp only [Option.map_some, Option.some.injEq] at e ⊢; rw [← e]
      · rw [hrc]; exact Nat.le_trans hwant.2 (growCapE_ge 0 want.toNat)

/-! ### `string_eq` (AGORA-1306) -/

/-- `memcmp` of `n` cells of two blocks that hold two lists of one length, any
    bytes (a `String` holds NULs as it holds any byte): 0 exactly when they
    are equal. -/
theorem memcmpM_cells {h : Heap Nat} {b1 b2 : Nat} : ∀ (s1 s2 : List Nat) (o1 o2 : Nat),
    s1.length = s2.length →
    (∀ i (hi : i < s1.length), h.load b1 (o1 + i) = some s1[i]) →
    (∀ i (hi : i < s2.length), h.load b2 (o2 + i) = some s2[i]) →
    ∃ r, memcmpM h b1 b2 o1 o2 s2.length = some r ∧ (r = 0 ↔ s1 = s2) := by
  intro s1
  induction s1 with
  | nil => intro s2 o1 o2 hl _ _; cases s2 with
    | nil => exact ⟨0, rfl, by simp⟩
    | cons _ _ => simp at hl
  | cons x xs ih =>
    intro s2 o1 o2 hl r1 r2
    cases s2 with
    | nil => simp at hl
    | cons y ys =>
      have hx : h.load b1 o1 = some x := r1 0 (by simp)
      have hy : h.load b2 o2 = some y := r2 0 (by simp)
      obtain ⟨r, hr, hiff⟩ := ih ys (o1 + 1) (o2 + 1) (by simpa using hl)
        (fun i hi => by
          have := r1 (i + 1) (by simp; omega)
          simpa [Nat.add_assoc, Nat.add_comm 1 i] using this)
        (fun i hi => by
          have := r2 (i + 1) (by simp; omega)
          simpa [Nat.add_assoc, Nat.add_comm 1 i] using this)
      simp only [List.length_cons, memcmpM, hx, hy, List.cons.injEq]
      by_cases h1 : x < y
      · exact ⟨-1, by simp [h1], fun h => by simp at h, fun ⟨e, _⟩ => by omega⟩
      by_cases h2 : y < x
      · exact ⟨1, by simp [h1, h2], fun h => by simp at h, fun ⟨e, _⟩ => by omega⟩
      · exact ⟨r, by simp [h1, h2, hr], by rw [hiff]; exact ⟨fun h => ⟨by omega, h⟩, fun h => h.2⟩⟩

/-- The state of `string_eq`: the heap, and the two strings' control blocks
    and bytes. -/
structure EqSt where
  h : Heap Nat
  v1 : RVec
  v2 : RVec
  bs1 : List Nat
  bs2 : List Nat

/-- Both arguments are strings on the heap (A2 reads each by a statement
    before this one). -/
def stringEqPre (a : Operands) (m : A2.Mem) (s : EqSt) : Prop :=
  m.st a.x = none ∧ SRep s.h s.v1 s.bs1 ∧ SRep s.h s.v2 s.bs2

/-- `string_eq` (`stdlib/core/string.nu`): the two lengths compared, equal
    and empty is equal, else libc's `memcmp` of that many bytes from the two
    buffers (`vec_data`); 1 for equal, 0 not. -/
def stringEqOp (_ : Operands) (s : EqSt) : Option Nat :=
  if s.v1.len ≠ s.v2.len then some 0
  else if s.v1.len = 0 then some 1
  else match s.v1.data, s.v2.data with
    | some d1, some d2 => (memcmpM s.h d1 d2 0 0 s.v1.len).map fun c => if c = 0 then 1 else 0
    | _, _ => none

def stringEqPost (a : Operands) (m : A2.Mem) (s : EqSt) (n : Nat) (res : A2.Res) : Prop :=
  (n = 1 ↔ s.bs1 = s.bs2) ∧ (n = 0 ∨ n = 1) ∧ anyBound a m res

/-- A string's bytes, each read inside its block. -/
theorem srep_loads {h : Heap Nat} {v : RVec} {bs : List Nat} {d : Nat} (hr : SRep h v bs)
    (hd : v.data = some d) : ∀ i (hi : i < bs.length), h.load d (0 + i) = some bs[i] := by
  obtain ⟨⟨hl, hlc, hrep⟩, _, _⟩ := hr
  rw [hd] at hrep
  obtain ⟨hlive, hsz, hcell⟩ := hrep
  intro i hi
  simp only [Nat.zero_add, Heap.load, hlive, true_and]
  rw [ite_eq_left (by omega)]
  exact hcell i hi

/-- `string_eq`, against A2's step (AGORA-1306): 1 exactly when the strings
    hold the same bytes, every read inside their buffers; memory unchanged. -/
theorem string_eq_refines : Refines (fun a => .letv a.x (.expr .any) a.rest) stringEqPre
    stringEqOp stringEqPost := by
  refine ⟨fun P a m s ⟨hx, r1, r2⟩ => ?_⟩
  have hl1 : s.v1.len = s.bs1.length := r1.1.1
  have hl2 : s.v2.len = s.bs2.length := r2.1.1
  by_cases hne : s.v1.len ≠ s.v2.len
  · refine ⟨0, _, by simp [stringEqOp, hne], anyBound_run P a m hx 0, ?_, Or.inl rfl, 0, rfl⟩
    exact ⟨fun h => (by cases h), fun e => absurd (by rw [hl1, hl2, e] : s.v1.len = s.v2.len) hne⟩
  have heq : s.v1.len = s.v2.len := Classical.not_not.mp hne
  by_cases h0 : s.v1.len = 0
  · have h0' : s.v2.len = 0 := by omega
    refine ⟨1, _, by simp [stringEqOp, heq, h0'], anyBound_run P a m hx 0, ?_, Or.inr rfl, 0, rfl⟩
    have e1 : s.bs1 = [] := List.eq_nil_of_length_eq_zero (by omega)
    have e2 : s.bs2 = [] := List.eq_nil_of_length_eq_zero (by omega)
    simp [e1, e2]
  obtain ⟨d1, hd1, _⟩ := r1.2.2
  obtain ⟨d2, hd2, _⟩ := r2.2.2
  obtain ⟨c, hc, hiff⟩ := memcmpM_cells (h := s.h) (b1 := d1) (b2 := d2) s.bs1 s.bs2 0 0
    (by omega) (srep_loads r1 hd1) (srep_loads r2 hd2)
  have h0' : ¬ s.v2.len = 0 := by omega
  have hop : stringEqOp a s = some (if c = 0 then 1 else 0) := by
    simp only [stringEqOp, heq, ne_eq, not_true_eq_false, ↓reduceIte, h0', hd1, hd2]
    rw [hl2, hc]; rfl
  refine ⟨_, _, hop, anyBound_run P a m hx 0, ?_, ?_, 0, rfl⟩
  · rw [← hiff]; by_cases e : c = 0 <;> simp [e]
  · by_cases e : c = 0 <;> simp [e]

/-! ### `string_push_int` (AGORA-1306)

`nurl_str_int` writes the number's decimal text into a fresh block, which
`string_push_str` appends to the string (in place, or with one reallocation
to the heap's next fresh block, past the text's), and the text is released.
The model's heap ends with one block more that is not live, and A2's
allocation map with none: the map from A2's addresses to the model's blocks
(`Sim`) asks nothing of a block that is not live. -/

/-- `Sim.congr` for a heap whose next fresh id moved on past blocks that are
    not live (a temporary allocated and released). -/
theorem Sim.congrLe {α β : Type} {ψ : Nat → Option Nat} {alloc : Nat → Bool} {nid : Nat}
    {h : Heap α} (hs : Sim ψ alloc nid h) {h' : Heap β} (hl : h'.live = h.live)
    (hn : h.nid ≤ h'.nid) : Sim ψ alloc nid h' :=
  ⟨hs.inj, fun a b e => by rw [hl]; exact hs.live a b e, fun b hb => hs.onto b (hl ▸ hb),
   fun a b e => ⟨(hs.low a b e).1, Nat.lt_of_lt_of_le (hs.low a b e).2 hn⟩, hs.below⟩

/-- A string's representation depends on its buffer's block alone. -/
theorem srep_congr {h h' : Heap Nat} {v : RVec} {bs : List Nat} {d : Nat} (hr : SRep h v bs)
    (hd : v.data = some d) (hl : h'.live d = h.live d) (hsz : h'.size d = h.size d)
    (hc : h'.cell d = h.cell d) : SRep h' v bs := by
  obtain ⟨⟨hlen, hlc, hrep⟩, hroom, d', hd', hnul⟩ := hr
  have e : d' = d := by rw [hd] at hd'; injection hd' with e; exact e.symm
  rw [e] at hnul
  simp only [hd] at hrep
  obtain ⟨hlive, hsize, hcell⟩ := hrep
  refine ⟨⟨hlen, hlc, ?_⟩, hroom, d, hd, by rw [hc]; exact hnul⟩
  simp only [hd]
  exact ⟨by rw [hl]; exact hlive, by rw [hsz]; exact hsize, fun i hi => by rw [hc]; exact hcell i hi⟩

def stringPushIntForm (a : Operands) : A2.Stmt := editForm (.push a.c) a

/-- As `string_push_char`'s: `b` is fresh and the borrow of `v` is a handle
    to the string's node, which lies in a tree a slot owns; the operand `c`
    holds a number (the A2 node gains it: A2 does not hold the bytes). The
    state's `Int` is the number whose text is appended. -/
def stringPushIntPre (a : Operands) (m : A2.Mem) (s : StrSt × Int × Nat) : Prop :=
  m.st a.b = none ∧ A2.EvalR m (.borrow a.v) (.ok (.href s.1.c) false m) ∧
  m.st a.c = some ⟨false, some (.int s.2.2)⟩ ∧
  m.alloc s.1.c = true ∧ m.alloc s.1.d = true ∧
  (∃ o T, m.st o = some ⟨true, some T⟩ ∧ A2.Sub (.node s.1.t s.1.c s.1.d s.1.es) T) ∧
  SimS s.1.ψ m.alloc m.nid s.1.h s.1.st ∧ SRel s.1.ψ s.1.h s.1.rv s.1.c s.1.d s.1.bs

/-- `string_push_int` (`stdlib/core/string.nu`): `nurl_str_int`'s fresh
    block of the number's decimal text and its NUL (`intStrM`), then
    `string_push_str` of it (`pushBytes` of the text's bytes, the count its
    `nurl_str_len`), then the text's release (`nurl_free`, at the end of its
    binding's scope). -/
def stringPushIntOp (_ : Operands) (s : StrSt × Int × Nat) : Option (Heap Nat × RVec) :=
  match intStrM s.1.h s.2.1 with
  | none => none
  | some (h1, t) =>
    match pushBytes h1 s.1.rv t 0 (decText s.2.1).length with
    | none => none
    | some (h2, v2) => (h2.free t).map fun h3 => (h3, v2)

/-- After it: the node gains a number where it lies in its owner's tree;
    the string holds its bytes and the number's text, its buffer kept or
    moved once (to the block past the text's), A2 reallocating exactly when
    the model does. -/
def stringPushIntPost (a : Operands) (m : A2.Mem) (s : StrSt × Int × Nat)
    (r : Heap Nat × RVec) (res : A2.Res) : Prop :=
  ∃ o T T' d' M ψ', m.st o = some ⟨true, some T⟩ ∧
    A2.Repl (.node s.1.t s.1.c s.1.d s.1.es) (.node s.1.t s.1.c d' (s.1.es ++ [.int s.2.2])) T T' ∧
    res = .ok (M.set o ⟨true, some T'⟩) a.rest ∧
    ((d' = s.1.d ∧ M = m ∧ r.2.data = s.1.rv.data) ∨
     (d' = m.nid ∧
      M = { m with alloc := A2.upd (A2.upd m.alloc s.1.d false) m.nid true, nid := m.nid + 1 } ∧
      r.2.data = some (s.1.h.nid + 1))) ∧
    SimS ψ' M.alloc M.nid r.1 s.1.st ∧ SRel ψ' r.1 r.2 s.1.c d' (s.1.bs ++ decText s.2.1)

/-- `string_push_int`, against A2's steps (AGORA-1306): `nurl_str_int`'s
    text, `string_push_str_agree`'s append of it, and its release; the A2
    form, through a borrow of the string, appends a number to the node,
    reallocating exactly when the model does, and the borrow's scope ends. -/
theorem string_push_int_refines :
    Refines stringPushIntForm stringPushIntPre stringPushIntOp stringPushIntPost := by
  refine ⟨fun P a m s ⟨hb, hbor, hc, hac, had, ⟨o, T, ho, hsub⟩, hs, ⟨hr, hdat, hpc, hcd⟩⟩ => ?_⟩
  have hob : o ≠ a.b := fun e => by rw [e, hb] at ho; cases ho
  have hcb : a.c ≠ a.b := fun e => by rw [e, hb] at hc; cases hc
  obtain ⟨d0, hd0, _⟩ := hr.2.2
  have hw := simS_wf hs
  have hpsi : s.1.ψ s.1.d = some d0 := hdat.symm.trans hd0
  have hd0n : d0 < s.1.h.nid := (hs.1.low s.1.d d0 hpsi).2
  have hd0t : d0 ≠ s.1.h.nid := by omega
  have hlt0 : s.1.h.live s.1.h.nid = false := hw _ (Nat.le_refl _)
  -- `nurl_str_int`'s block of the digits, the heap's next fresh one
  obtain ⟨⟨h1, t⟩, hi, ht, hl1, hn1, _, hoth1, htext⟩ := intStrM_ok s.1.h s.2.1
  simp only at ht hl1 hn1 hoth1 htext
  subst ht
  have hw1 : h1.WF := fun b hb => by
    rw [hl1]; simp only [upd]; rw [ite_eq_right (by omega)]; exact hw b (by omega)
  have hr1 : SRep h1 s.1.rv s.1.bs :=
    srep_congr hr hd0 (by rw [hl1]; simp [upd, hd0t]) (hoth1 d0 hd0t).2 (hoth1 d0 hd0t).1
  obtain ⟨hlt, hszt, hct, _, _⟩ := htext
  -- `string_push_str`'s append of the text
  obtain ⟨h2, v2, hpb, hr2, _, hl2t, _, _, hcase⟩ :=
    string_push_str_agree (m := { m with alloc := h1.live, nid := h1.nid }) (so := 0) ⟨rfl, rfl⟩
      hw1 hr1 hd0 hlt (by rw [hd0]; intro e; injection e with e; exact hd0t e)
      (by simp only [Nat.zero_add] at hszt ⊢; omega) (fun i hi => hct i hi)
  -- the text's release
  let h3 : Heap Nat := { h2 with live := upd h2.live s.1.h.nid false }
  have hop : stringPushIntOp a s = some (h3, v2) := by
    simp only [stringPushIntOp, hi, hpb, Heap.free, hl2t, ↓reduceIte, Option.map_some]; rfl
  have hc1 : (m.set a.b ⟨false, some (.href s.1.c)⟩).st a.c = some ⟨false, some (.int s.2.2)⟩ := by
    simp [A2.Mem.set, A2.upd, hcb, hc]
  have htake := A2.TakeVal.bor hc1 (fun k hk => by cases hk)
  have hno : A2.NodeOf (m.set a.b ⟨false, some (.href s.1.c)⟩) a.b o T s.1.t s.1.c s.1.d s.1.es :=
    ⟨hac, had, by simp [A2.Mem.set, A2.upd, hob, ho], Or.inr ⟨by simp [A2.Mem.set, A2.upd], hsub⟩⟩
  rcases hcase with ⟨hd', hl2, hn2⟩ | ⟨hd', hl2, hn2⟩
  · -- in place: the heap's live blocks as they were
    have hl3 : h3.live = s.1.h.live := by
      funext b
      show upd h2.live s.1.h.nid false b = s.1.h.live b
      rw [← hl2, hl1]; simp only [upd]
      by_cases e : b = s.1.h.nid
      · rw [ite_eq_left e, e, hlt0]
      · rw [ite_eq_right e, ite_eq_right e]
    have hn3 : h3.nid = s.1.h.nid + 1 := by show h2.nid = _; rw [← hn2, hn1]
    have hr3 : SRep h3 v2 (s.1.bs ++ decText s.2.1) :=
      srep_congr hr2 hd' (by show upd h2.live s.1.h.nid false d0 = _; simp [upd, hd0t]) rfl rfl
    obtain ⟨T', hrepl⟩ := repl_exists hsub (.node s.1.t s.1.c s.1.d (s.1.es ++ [.int s.2.2]))
    have hrun : Run P m (stringPushIntForm a) (.ok (m.set o ⟨true, some T'⟩) a.rest) :=
      edit_borrow_run (Ma := m.set a.b ⟨false, some (.href s.1.c)⟩) hb hob hbor rfl
        (.editPush htake hno hrepl)
    refine ⟨(h3, v2), _, hop, hrun, o, T, T', s.1.d, m, s.1.ψ, ho, hrepl, rfl,
      Or.inl ⟨rfl, rfl, hd'.trans hd0.symm⟩,
      ⟨hs.1.congrLe (mask_same hl3) (by show s.1.h.nid ≤ h3.nid; omega), fun b hb => ?_⟩,
      ⟨hr3, hd'.trans hpsi.symm, hpc, hcd⟩⟩
    show b < h3.nid
    have := hs.2 b hb; omega
  · -- both reallocate: the string's new block is the one past the text's
    have hd'' : v2.data = some (s.1.h.nid + 1) := by rw [hd']; simp [hn1]
    have hfst := st_fresh hs.2
    have hst1 : s.1.st (s.1.h.nid + 1) = false := by
      cases e : s.1.st (s.1.h.nid + 1) with
      | false => rfl
      | true => have := hs.2 _ e; omega
    have hl3 : h3.live = upd (upd s.1.h.live d0 false) (s.1.h.nid + 1) true := by
      funext b
      show upd h2.live s.1.h.nid false b = _
      rw [← hl2, hl1, hn1]; simp only [upd]
      by_cases e : b = s.1.h.nid
      · rw [ite_eq_left e, ite_eq_right (by omega), ite_eq_right (show ¬ b = d0 by omega), e, hlt0]
      · simp only [A2.upd, upd, e, ↓reduceIte]
    have hn3 : h3.nid = s.1.h.nid + 2 := by show h2.nid = _; rw [← hn2, hn1]
    have hr3 : SRep h3 v2 (s.1.bs ++ decText s.2.1) :=
      srep_congr hr2 hd'' (by show upd h2.live s.1.h.nid false _ = _; simp [upd]) rfl rfl
    -- the model's heap with the text's block counted and not live, then `Sim.realloc`
    let h0 : Heap Nat := { s.1.h.mask s.1.st with nid := s.1.h.nid + 1 }
    have hs0 : Sim s.1.ψ m.alloc m.nid h0 := hs.1.congrLe rfl (by show s.1.h.nid ≤ s.1.h.nid + 1; omega)
    have hml : (h3.mask s.1.st).live = upd (upd h0.live d0 false) h0.nid true := by
      funext b
      show (h3.live b && !s.1.st b) = upd (upd (fun b => s.1.h.live b && !s.1.st b) d0 false) (s.1.h.nid + 1) true b
      rw [hl3]; simp only [upd]
      by_cases e : b = s.1.h.nid + 1
      · rw [ite_eq_left e, ite_eq_left e, e, hst1]; rfl
      · rw [ite_eq_right e, ite_eq_right e]
        by_cases e0 : b = d0
        · rw [ite_eq_left e0, ite_eq_left e0]; rfl
        · rw [ite_eq_right e0, ite_eq_right e0]
    have hsim := hs0.realloc (h' := h3.mask s.1.st) hpsi hml (by show h3.nid = _; rw [hn3])
    obtain ⟨T', hrepl⟩ := repl_exists hsub (.node s.1.t s.1.c m.nid (s.1.es ++ [.int s.2.2]))
    have hcn : s.1.c ≠ m.nid := by have := hs.1.below _ hac; omega
    have hrun : Run P m (stringPushIntForm a)
        (.ok (({ m with alloc := A2.upd (A2.upd m.alloc s.1.d false) m.nid true,
                         nid := m.nid + 1 } : A2.Mem).set o ⟨true, some T'⟩) a.rest) :=
      edit_borrow_run
        (Ma := { m.set a.b ⟨false, some (.href s.1.c)⟩ with
                  alloc := A2.upd (A2.upd m.alloc s.1.d false) m.nid true, nid := m.nid + 1 })
        hb hob hbor rfl (.editPushRealloc htake hno hrepl)
    refine ⟨(h3, v2), _, hop, hrun, o, T, T', m.nid, _, upd s.1.ψ m.nid (some (s.1.h.nid + 1)), ho,
      hrepl, rfl, Or.inr ⟨rfl, rfl, hd''⟩, ⟨hsim, fun b hb => ?_⟩, ⟨hr3, ?_, ?_, hcn⟩⟩
    · show b < h3.nid
      have := hs.2 b hb; omega
    · rw [hd'']; simp [upd]
    · simp only [upd]; rw [ite_eq_right hcn]; exact hpc

/-! ### `string_substr` (AGORA-1187) -/

/-- Where `string_substr` starts its copy (`stdlib/core/string.nu`): `from`
    held into `[0, slen]`. -/
def substrStart (slen : Nat) (fr : Int) : Nat := min (max fr 0).toNat slen

/-- How many bytes `string_substr` copies: `len` held into
    `[0, slen - start]` (the room left after the start, so `start + n`
    never passes the length). -/
def substrLen (slen : Nat) (fr ln : Int) : Nat := min (max ln 0).toNat (slen - substrStart slen fr)

theorem substr_fits (slen : Nat) (fr ln : Int) :
    substrStart slen fr + substrLen slen fr ln ≤ slen := by
  unfold substrLen substrStart; omega

/-- The state of `string_substr`: the source string (its heap, block map,
    control block and bytes) and the two numbers its caller hands it. -/
structure SubstrSt where
  str : StrSt
  fr : Int
  ln : Int

/-- The bytes `string_substr` copies. -/
def SubstrSt.part (s : SubstrSt) : List Nat :=
  (s.str.bs.drop (substrStart s.str.bs.length s.fr)).take (substrLen s.str.bs.length s.fr s.ln)

/-- The window's `i`-th byte is the string's byte at the start plus `i`. -/
theorem part_get (s : SubstrSt) (i : Nat) (hi : i < s.part.length) :
    s.part[i] = s.str.bs[substrStart s.str.bs.length s.fr + i]'(by
      have := substr_fits s.str.bs.length s.fr s.ln
      have : s.part.length ≤ substrLen s.str.bs.length s.fr s.ln := by
        unfold SubstrSt.part; simp only [List.length_take]; omega
      omega) := by
  simp only [SubstrSt.part, List.getElem_take, List.getElem_drop]

def stringSubstrPre (a : Operands) (m : A2.Mem) (s : SubstrSt) : Prop :=
  m.st a.x = none ∧ SimS s.str.ψ m.alloc m.nid s.str.h s.str.st ∧ SRep s.str.h s.str.rv s.str.bs

/-- `string_substr` (`stdlib/core/string.nu`): the window held into the
    string's length, then a fresh buffer with room for it and its NUL
    (`_vec_with_room`), its bytes copied from the string's buffer at the
    start (`nurl_memcpy`) and sealed: `string_from`'s run over the window
    (`stringFrom`). -/
def stringSubstrOp (_ : Operands) (s : SubstrSt) : Option (Heap Nat × RVec) :=
  match s.str.rv.data with
  | none => none
  | some d => stringFrom s.str.h d (substrStart s.str.bs.length s.fr)
      (substrLen s.str.bs.length s.fr s.ln)

def stringSubstrPost (a : Operands) (m : A2.Mem) (s : SubstrSt) (r : Heap Nat × RVec)
    (res : A2.Res) : Prop :=
  res = .ok (({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true,
                       nid := m.nid + 2 } : A2.Mem).set a.x
              ⟨true, some (.node .int m.nid (m.nid + 1) [])⟩) (.scope a.x a.rest) ∧
  SimS (upd s.str.ψ (m.nid + 1) (some s.str.h.nid))
    (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2) r.1 s.str.st ∧
  SRel (upd s.str.ψ (m.nid + 1) (some s.str.h.nid)) r.1 r.2 m.nid (m.nid + 1) s.part ∧
  SRep r.1 s.str.rv s.str.bs

/-- `string_substr`, against A2's step (AGORA-1187).  A2 makes an empty node
    of numbers with two fresh addresses, as for `string_from`; the model
    copies the window's bytes out of the string's buffer, every read inside
    it (the window ends at the length at most, below the capacity), into a
    fresh block sealed with a NUL.  The source string is as it was: what it
    represents (`SRep`) holds of the heap the call leaves. -/
theorem string_substr_refines :
    Refines (fun a => .letv a.x (.new .int) a.rest) stringSubstrPre stringSubstrOp
      stringSubstrPost := by
  refine ⟨fun P a m s ⟨hx, hs, hrep⟩ => ?_⟩
  obtain ⟨⟨hlen, hcap, hdat⟩, hlc, d, hdd, hnul⟩ := hrep
  rw [hdd] at hdat
  obtain ⟨hlive, hsize, hcell⟩ := hdat
  have hfit := substr_fits s.str.bs.length s.fr s.ln
  have hpl : s.part.length = substrLen s.str.bs.length s.fr s.ln := by
    unfold SubstrSt.part; simp only [List.length_take, List.length_drop]; omega
  obtain ⟨h', v', he, hr', _, hd0, ⟨hl0, hn0⟩, hlsb, hcsb, hssb⟩ :=
    string_from_agree (m := { m with alloc := s.str.h.live, nid := s.str.h.nid }) ⟨rfl, rfl⟩
      (src := s.part) (so := substrStart s.str.bs.length s.fr)
      (simS_wf hs) hlive (by rw [hpl, hsize]; omega)
      (fun i hi => by
        rw [hcell _ (by rw [hpl] at hi; omega), part_get s i hi])
  have hop : stringSubstrOp a s = some (h', v') := by
    unfold stringSubstrOp; rw [hdd]; rw [← hpl]; exact he
  have hd : v'.data = some s.str.h.nid := hd0
  have hl : h'.live = upd s.str.h.live s.str.h.nid true := hl0.symm
  have hn : h'.nid = s.str.h.nid + 1 := hn0.symm
  have hfresh := st_fresh hs.2
  -- A2's two addresses, then the model's block for the second
  have h1 : Sim s.str.ψ (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2)
      (s.str.h.mask s.str.st) := by
    refine hs.1.allocA (by omega) (fun i hi => ?_) (fun i hi => ?_)
    · simp only [A2.upd]
      rw [ite_eq_right (show ¬ i = m.nid + 1 by omega), ite_eq_right (show ¬ i = m.nid by omega)]
    · simp only [A2.upd] at hi
      by_cases e1 : i = m.nid + 1
      · omega
      · rw [ite_eq_right e1] at hi
        by_cases e0 : i = m.nid
        · omega
        · rw [ite_eq_right e0] at hi
          have := hs.1.below i hi; omega
  have h2 := h1.allocB (d := m.nid + 1) (h' := h'.mask s.str.st) (by simp [A2.upd])
    (hs.1.fresh (by omega)) (mask_alloc hfresh hl) hn
  refine ⟨(h', v'), _, hop, .one (.letv hx (.new (Or.inl rfl))), rfl, ⟨h2, fun b hb => ?_⟩,
    ⟨hr', ?_, ?_, by omega⟩, ⟨⟨hlen, hcap, ?_⟩, hlc, d, hdd, by rw [hcsb]; exact hnul⟩⟩
  · show b < h'.nid
    have := hs.2 b hb; omega
  · rw [hd]; simp [upd]
  · simp only [upd]; rw [ite_eq_right (by omega)]; exact hs.1.fresh (Nat.le_refl _)
  · rw [hdd]
    exact ⟨hlsb, by rw [hssb]; exact hsize, fun i hi => by rw [hcsb]; exact hcell i hi⟩


/-! ### `string_from_slice` (AGORA-1312) -/

/-- The state of `string_from_slice`: the model's heap (with its block map
    and static blocks), the view's bytes (`bs`, at cell `so` of block `sb`)
    and the two numbers its caller hands it. -/
structure SliceWinSt where
  ψ : Nat → Option Nat
  h : Heap Nat
  st : Nat → Bool
  sb : Nat
  so : Nat
  bs : List Nat
  fr : Int
  ln : Int

/-- The bytes `string_from_slice` copies: `string_substr`'s window, of the
    view. -/
def SliceWinSt.part (s : SliceWinSt) : List Nat :=
  (s.bs.drop (substrStart s.bs.length s.fr)).take (substrLen s.bs.length s.fr s.ln)

theorem win_part_get (s : SliceWinSt) (i : Nat) (hi : i < s.part.length) :
    s.part[i] = s.bs[substrStart s.bs.length s.fr + i]'(by
      have := substr_fits s.bs.length s.fr s.ln
      have : s.part.length ≤ substrLen s.bs.length s.fr s.ln := by
        unfold SliceWinSt.part; simp only [List.length_take]; omega
      omega) := by
  simp only [SliceWinSt.part, List.getElem_take, List.getElem_drop]

/-- The view's block is live and holds its bytes (`VRep`'s, of the byte
    heap): what `slice_of_str` and `slice_from_vec__` hand out. -/
def stringFromSlicePre (a : Operands) (m : A2.Mem) (s : SliceWinSt) : Prop :=
  m.st a.x = none ∧ SimS s.ψ m.alloc m.nid s.h s.st ∧ s.h.live s.sb = true ∧
  s.so + s.bs.length ≤ s.h.size s.sb ∧
  ∀ i (hi : i < s.bs.length), s.h.cell s.sb (s.so + i) = some s.bs[i]

/-- `string_from_slice` (`stdlib/core/string.nu`): the window held into the
    view's length as `string_substr` holds it, then `string_from`'s copy of
    it into a buffer of exactly its length and the NUL (the packed layout,
    `string_from_bytes_packed`: `stringFromCap`). -/
def stringFromSliceOp (_ : Operands) (s : SliceWinSt) : Option (Heap Nat × RVec) :=
  stringFromCap s.h s.sb (s.so + substrStart s.bs.length s.fr) (substrLen s.bs.length s.fr s.ln)
    (substrLen s.bs.length s.fr s.ln + 1)

def stringFromSlicePost (a : Operands) (m : A2.Mem) (s : SliceWinSt) (r : Heap Nat × RVec)
    (res : A2.Res) : Prop :=
  res = .ok (({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true,
                       nid := m.nid + 2 } : A2.Mem).set a.x
              ⟨true, some (.node .int m.nid (m.nid + 1) [])⟩) (.scope a.x a.rest) ∧
  SimS (upd s.ψ (m.nid + 1) (some s.h.nid))
    (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2) r.1 s.st ∧
  SRel (upd s.ψ (m.nid + 1) (some s.h.nid)) r.1 r.2 m.nid (m.nid + 1) s.part ∧
  r.1.live s.sb = true ∧ r.1.size s.sb = s.h.size s.sb ∧ r.1.cell s.sb = s.h.cell s.sb

/-- `string_from_slice`, against A2's step (AGORA-1312).  A2 makes an empty
    node of numbers with two fresh addresses, as for `string_from`; the
    model copies the window's bytes out of the view's block, every read
    inside the view (the window ends at its length at most), into a fresh
    block of exactly the window and its NUL, sealed.  The view's block is
    as it was. -/
theorem string_from_slice_refines :
    Refines stringFromForm stringFromSlicePre stringFromSliceOp stringFromSlicePost := by
  refine ⟨fun P a m s ⟨hx, hs, hsb, hsz, hsc⟩ => ?_⟩
  have hfit := substr_fits s.bs.length s.fr s.ln
  have hpl : s.part.length = substrLen s.bs.length s.fr s.ln := by
    unfold SliceWinSt.part; simp only [List.length_take, List.length_drop]; omega
  obtain ⟨h', v', he, hr', _, hd0, ⟨hl0, hn0⟩, hlsb, hcsb, hssb⟩ :=
    string_from_cap_agree (m := { m with alloc := s.h.live, nid := s.h.nid }) ⟨rfl, rfl⟩
      (src := s.part) (so := s.so + substrStart s.bs.length s.fr) (cap := s.part.length + 1)
      (simS_wf hs) hsb (by rw [hpl]; omega)
      (fun i hi => by
        rw [win_part_get s i hi, Nat.add_assoc]
        exact hsc _ _)
      (Nat.le_refl _)
  have hop : stringFromSliceOp a s = some (h', v') := by
    unfold stringFromSliceOp; rw [← hpl]; exact he
  have hd : v'.data = some s.h.nid := hd0
  have hl : h'.live = upd s.h.live s.h.nid true := hl0.symm
  have hn : h'.nid = s.h.nid + 1 := hn0.symm
  have hfresh := st_fresh hs.2
  have h1 : Sim s.ψ (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2)
      (s.h.mask s.st) := by
    refine hs.1.allocA (by omega) (fun i hi => ?_) (fun i hi => ?_)
    · simp only [A2.upd]
      rw [ite_eq_right (show ¬ i = m.nid + 1 by omega), ite_eq_right (show ¬ i = m.nid by omega)]
    · simp only [A2.upd] at hi
      by_cases e1 : i = m.nid + 1
      · omega
      · rw [ite_eq_right e1] at hi
        by_cases e0 : i = m.nid
        · omega
        · rw [ite_eq_right e0] at hi
          have := hs.1.below i hi; omega
  have h2 := h1.allocB (d := m.nid + 1) (h' := h'.mask s.st) (by simp [A2.upd])
    (hs.1.fresh (by omega)) (mask_alloc hfresh hl) hn
  refine ⟨(h', v'), _, hop, .one (.letv hx (.new (Or.inl rfl))), rfl, ⟨h2, fun b hb => ?_⟩,
    ⟨hr', ?_, ?_, by omega⟩, hlsb, hssb, hcsb⟩
  · show b < h'.nid
    have := hs.2 b hb; omega
  · rw [hd]; simp [upd]
  · simp only [upd]; rw [ite_eq_right (by omega)]; exact hs.1.fresh (Nat.le_refl _)

/-! ### `string_to_lower` and `string_to_upper` (AGORA-1187) -/

/-- `copyAt` with each byte mapped by `f` as it is stored. -/
def mapAt (f : Nat → Nat) (h : Heap Nat) (b o d p : Nat) : Nat → Option (Heap Nat)
  | 0 => some h
  | n + 1 =>
    match mapAt f h b o d p n with
    | none => none
    | some h1 =>
      match h1.load b (o + n) with
      | none => none
      | some y => h1.store d (p + n) (f y)

theorem mapAt_ok {f : Nat → Nat} {h : Heap Nat} {b o d p : Nat} (hbd : b ≠ d)
    (hlb : h.live b = true) (hld : h.live d = true) : ∀ n, o + n ≤ h.size b → p + n ≤ h.size d →
    (∀ k, k < n → (h.cell b (o + k)).isSome) →
    ∃ h', mapAt f h b o d p n = some h' ∧ h'.live = h.live ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
      (∀ c, c ≠ d → h'.cell c = h.cell c) ∧
      ∀ j, h'.cell d j = if p ≤ j ∧ j < p + n then (h.cell b (o + (j - p))).map f
        else h.cell d j := by
  intro n
  induction n with
  | zero =>
    intro _ _ _
    exact ⟨h, rfl, rfl, rfl, rfl, fun _ _ => rfl, fun j => by rw [ite_eq_right (by omega)]⟩
  | succ n ih =>
    intro hb hd hc
    obtain ⟨h1, he, hlv, hsz, hn, hoth, hcell⟩ := ih (by omega) (by omega) (fun k hk => hc k (by omega))
    obtain ⟨y, hy⟩ := Option.isSome_iff_exists.mp (hc n (by omega))
    have hy1 : h1.cell b (o + n) = some y := by rw [hoth b hbd]; exact hy
    have hload : h1.load b (o + n) = some y := by
      simp only [Heap.load, hlv, hsz, hlb, true_and]; rw [ite_eq_left (by omega)]; exact hy1
    have hin : h1.live d = true ∧ p + n < h1.size d := ⟨by rw [hlv]; exact hld, by rw [hsz]; omega⟩
    refine ⟨{ h1 with cell := upd h1.cell d (upd (h1.cell d) (p + n) (some (f y))) }, ?_, hlv, hsz,
      hn, ?_, ?_⟩
    · simp only [mapAt, he, hload, Heap.store, hin, and_self, ↓reduceIte]
    · intro c hc'
      show (upd h1.cell d _) c = h.cell c
      simp only [upd, ite_eq_right hc']; exact hoth c hc'
    · intro j
      show (upd h1.cell d (upd (h1.cell d) (p + n) (some (f y)))) d j = _
      simp only [upd, ↓reduceIte]
      by_cases hjn : j = p + n
      · subst hjn; rw [ite_eq_left rfl, ite_eq_left (by omega)]
        have : o + (p + n - p) = o + n := by omega
        rw [this, hy]; rfl
      · rw [ite_eq_right hjn, hcell j]
        by_cases hj : p ≤ j ∧ j < p + n
        · rw [ite_eq_left hj, ite_eq_left (by omega)]
        · rw [ite_eq_right hj, ite_eq_right (by omega)]

/-- `string_from`'s run with each byte mapped by `f`: a fresh buffer of
    `growCap 0 (n + 1)` cells, the `n` bytes at `(sb, so)` stored through
    `f`, and the NUL at `n`. -/
def stringMap (f : Nat → Nat) (h : Heap Nat) (sb so n : Nat) : Option (Heap Nat × RVec) :=
  let (h1, d) := h.alloc (growCap 0 (n + 1))
  match mapAt f h1 sb so d 0 n with
  | none => none
  | some h2 => (h2.store d n 0).map fun h3 => (h3, ⟨some d, n, growCap 0 (n + 1)⟩)

theorem string_map_agree {f : Nat → Nat} {m : A2.Mem} {h : Heap Nat} {src : List Nat} {sb so : Nat}
    (ha : Agree2 m h) (hw : h.WF) (hsb : h.live sb = true)
    (hsz : so + src.length ≤ h.size sb)
    (hsc : ∀ i (hi : i < src.length), h.cell sb (so + i) = some src[i]) :
    ∃ h' v', stringMap f h sb so src.length = some (h', v') ∧ SRep h' v' (src.map f) ∧ h'.WF ∧
      v'.data = some m.nid ∧
      Agree2 { m with alloc := A2.upd m.alloc m.nid true, nid := m.nid + 1 } h' ∧
      h'.live sb = true ∧ h'.cell sb = h.cell sb ∧ h'.size sb = h.size sb := by
  have hsbn : sb ≠ h.nid := fun e => by
    subst e; rw [hw h.nid (Nat.le_refl _)] at hsb; exact absurd hsb (by simp)
  have hC : src.length + 1 ≤ growCap 0 (src.length + 1) := growCap_ge 0 (src.length + 1)
  let h1 := (h.alloc (growCap 0 (src.length + 1))).1
  have h1_live_sb : h1.live sb = true := by simp [h1, Heap.alloc, upd, hsbn, hsb]
  have h1_live_d : h1.live h.nid = true := by simp [h1, Heap.alloc, upd]
  have h1_size_sb : h1.size sb = h.size sb := by simp [h1, Heap.alloc, upd, hsbn]
  have h1_size_d : h1.size h.nid = growCap 0 (src.length + 1) := by simp [h1, Heap.alloc, upd]
  have h1_cell_sb : h1.cell sb = h.cell sb := by simp [h1, Heap.alloc, upd, hsbn]
  have h1_wf : h1.WF := fun b hb => by
    simp only [h1, Heap.alloc, upd] at hb ⊢
    rw [ite_eq_right (by omega)]
    exact hw b (by omega)
  obtain ⟨h2, hc2, hlv2, hsz2, hn2, hoth2, hcell2⟩ := mapAt_ok (f := f) (h := h1) (o := so) (p := 0)
    hsbn h1_live_sb h1_live_d src.length (by rw [h1_size_sb]; exact hsz) (by rw [h1_size_d]; omega)
    (fun k hk => by rw [h1_cell_sb, hsc k hk]; rfl)
  have hin : h2.live h.nid = true ∧ src.length < h2.size h.nid :=
    ⟨by rw [hlv2]; exact h1_live_d, by rw [hsz2, h1_size_d]; omega⟩
  let h3 : Heap Nat := { h2 with cell := upd h2.cell h.nid (upd (h2.cell h.nid) src.length (some 0)) }
  refine ⟨h3, ⟨some h.nid, src.length, growCap 0 (src.length + 1)⟩, ?_, ?_, ?_, by rw [ha.2], ?_, ?_, ?_, ?_⟩
  · unfold stringMap
    show (match mapAt f h1 sb so h.nid 0 src.length with
          | none => none
          | some h2 => (h2.store h.nid src.length 0).map fun h3 => (h3, (⟨some h.nid, src.length, growCap 0 (src.length + 1)⟩ : RVec))) = _
    rw [hc2]
    simp only [Heap.store, hin, and_self, ↓reduceIte, Option.map_some, h3]
  · refine ⟨⟨(List.length_map f).symm, by show src.length ≤ growCap 0 (src.length + 1); omega, ?_⟩,
      by show src.length < growCap 0 (src.length + 1); omega, h.nid, rfl, ?_⟩
    · refine ⟨by show h2.live h.nid = true; rw [hlv2]; exact h1_live_d,
              by show h2.size h.nid = growCap 0 (src.length + 1); rw [hsz2]; exact h1_size_d, fun i hi => ?_⟩
      have hi' : i < src.length := by simpa using hi
      show (upd h2.cell h.nid _) h.nid i = some (src.map f)[i]
      simp only [upd, ↓reduceIte]
      rw [ite_eq_right (by omega), hcell2 i]
      rw [ite_eq_left (by omega)]
      simp only [Nat.sub_zero, h1_cell_sb, hsc i hi', Option.map_some, List.getElem_map]
    · show (upd h2.cell h.nid _) h.nid src.length = some 0
      simp [upd]
  · intro b hb
    show h2.live b = false
    rw [hlv2]; exact h1_wf b (by rw [← hn2]; exact hb)
  · refine ⟨?_, ?_⟩
    · show A2.upd m.alloc m.nid true = h2.live
      rw [hlv2]; show A2.upd m.alloc m.nid true = upd h.live h.nid true
      rw [ha.1, ha.2]; rfl
    · show m.nid + 1 = h2.nid
      rw [hn2]; show m.nid + 1 = h.nid + 1; rw [ha.2]
  · show h2.live sb = true; rw [hlv2]; exact h1_live_sb
  · show (upd h2.cell h.nid _) sb = h.cell sb
    simp only [upd, ite_eq_right hsbn]
    rw [hoth2 sb hsbn, h1_cell_sb]
  · show h2.size sb = h.size sb
    rw [hsz2, h1_size_sb]

/-- ASCII `A`..`Z` to `a`..`z`, on the byte's low eight bits (`& 255`). -/
def lowerByte (c : Nat) : Nat := if 65 ≤ c % 256 ∧ c % 256 ≤ 90 then c % 256 + 32 else c % 256

/-- ASCII `a`..`z` to `A`..`Z`, on the byte's low eight bits (`& 255`). -/
def upperByte (c : Nat) : Nat := if 97 ≤ c % 256 ∧ c % 256 ≤ 122 then c % 256 - 32 else c % 256

def stringCaseForm (a : Operands) : A2.Stmt := .letv a.x (.new .int) a.rest

def stringCasePre (a : Operands) (m : A2.Mem) (s : StrSt) : Prop :=
  m.st a.x = none ∧ SimS s.ψ m.alloc m.nid s.h s.st ∧ SRep s.h s.rv s.bs

/-- `string_to_lower` and `string_to_upper` (`stdlib/core/string.nu`): a
    fresh string with room for the length (`_string_with_room`), each byte
    of the string's buffer mapped as it is written through the reserved
    cursor (`string_reserve_at`, which finds the room there), then the
    length and the NUL set (`string_commit`).  (`_string_with_room`'s NUL at
    cell 0 is overwritten by the first byte, or is the NUL at a length of
    0: the heap is the one `stringMap` leaves.) -/
def stringCaseOp (f : Nat → Nat) (_ : Operands) (s : StrSt) : Option (Heap Nat × RVec) :=
  match s.rv.data with
  | none => none
  | some d => stringMap f s.h d 0 s.bs.length

def stringCasePost (f : Nat → Nat) (a : Operands) (m : A2.Mem) (s : StrSt)
    (r : Heap Nat × RVec) (res : A2.Res) : Prop :=
  res = .ok (({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true,
                       nid := m.nid + 2 } : A2.Mem).set a.x
              ⟨true, some (.node .int m.nid (m.nid + 1) [])⟩) (.scope a.x a.rest) ∧
  SimS (upd s.ψ (m.nid + 1) (some s.h.nid))
    (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2) r.1 s.st ∧
  SRel (upd s.ψ (m.nid + 1) (some s.h.nid)) r.1 r.2 m.nid (m.nid + 1) (s.bs.map f) ∧
  SRep r.1 s.rv s.bs

/-- A string's bytes mapped into a fresh one, against A2's step
    (AGORA-1187): as `string_from`'s, the source the string's buffer from
    cell 0 to its length, every read inside it; the string as it was. -/
theorem string_case_refines (f : Nat → Nat) :
    Refines stringCaseForm stringCasePre (stringCaseOp f) (stringCasePost f) := by
  refine ⟨fun P a m s ⟨hx, hs, hrep⟩ => ?_⟩
  obtain ⟨⟨hlen, hcap, hdat⟩, hlc, d, hdd, hnul⟩ := hrep
  rw [hdd] at hdat
  obtain ⟨hlive, hsize, hcell⟩ := hdat
  obtain ⟨h', v', he, hr', _, hd0, ⟨hl0, hn0⟩, hlsb, hcsb, hssb⟩ :=
    string_map_agree (f := f) (m := { m with alloc := s.h.live, nid := s.h.nid }) ⟨rfl, rfl⟩
      (src := s.bs) (so := 0) (simS_wf hs) hlive (by omega)
      (fun i hi => by rw [Nat.zero_add]; exact hcell i hi)
  have hop : stringCaseOp f a s = some (h', v') := by
    unfold stringCaseOp; rw [hdd]; exact he
  have hd : v'.data = some s.h.nid := hd0
  have hl : h'.live = upd s.h.live s.h.nid true := hl0.symm
  have hn : h'.nid = s.h.nid + 1 := hn0.symm
  have hfresh := st_fresh hs.2
  have h1 : Sim s.ψ (A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true) (m.nid + 2)
      (s.h.mask s.st) := by
    refine hs.1.allocA (by omega) (fun i hi => ?_) (fun i hi => ?_)
    · simp only [A2.upd]
      rw [ite_eq_right (show ¬ i = m.nid + 1 by omega), ite_eq_right (show ¬ i = m.nid by omega)]
    · simp only [A2.upd] at hi
      by_cases e1 : i = m.nid + 1
      · omega
      · rw [ite_eq_right e1] at hi
        by_cases e0 : i = m.nid
        · omega
        · rw [ite_eq_right e0] at hi
          have := hs.1.below i hi; omega
  have h2 := h1.allocB (d := m.nid + 1) (h' := h'.mask s.st) (by simp [A2.upd])
    (hs.1.fresh (by omega)) (mask_alloc hfresh hl) hn
  refine ⟨(h', v'), _, hop, .one (.letv hx (.new (Or.inl rfl))), rfl, ⟨h2, fun b hb => ?_⟩,
    ⟨hr', ?_, ?_, by omega⟩, ⟨⟨hlen, hcap, ?_⟩, hlc, d, hdd, by rw [hcsb]; exact hnul⟩⟩
  · show b < h'.nid
    have := hs.2 b hb; omega
  · rw [hd]; simp [upd]
  · simp only [upd]; rw [ite_eq_right (by omega)]; exact hs.1.fresh (Nat.le_refl _)
  · rw [hdd]
    exact ⟨hlsb, by rw [hssb]; exact hsize, fun i hi => by rw [hcsb]; exact hcell i hi⟩

def stringToLowerOp : Operands → StrSt → Option (Heap Nat × RVec) := stringCaseOp lowerByte
def stringToUpperOp : Operands → StrSt → Option (Heap Nat × RVec) := stringCaseOp upperByte

/-- `string_to_lower`, against A2's step (AGORA-1187). -/
theorem string_to_lower_refines :
    Refines stringCaseForm stringCasePre stringToLowerOp (stringCasePost lowerByte) :=
  string_case_refines lowerByte

/-- `string_to_upper`, against A2's step (AGORA-1187). -/
theorem string_to_upper_refines :
    Refines stringCaseForm stringCasePre stringToUpperOp (stringCasePost upperByte) :=
  string_case_refines upperByte



/-! ### Machine-readable library summary table (AGORA-1014) -/

inductive SummaryStatus where
  | proved
  | model
  | assumed
  deriving DecidableEq, Repr

def SummaryStatus.label : SummaryStatus → String
  | .proved => "proved"
  | .model => "model"
  | .assumed => "assumed"

/-- What stands behind a `proved` row: the A2 form of a call as a term, the
    model's operation, the two relations, and the proof that the model
    refines the form (`B.Refines`).  `Refinement.of` makes one from the
    theorem, so a row reads `.proved (.of vec_len_refines)`. -/
structure Refinement where
  {A S R : Type}
  form : A → A2.Stmt
  Pre : A → A2.Mem → S → Prop
  op : A → S → Option R
  Post : A → A2.Mem → S → R → A2.Res → Prop
  refines : Refines form Pre op Post

/-- The refinement a theorem states. -/
def Refinement.of {A S R : Type} {form : A → A2.Stmt} {Pre : A → A2.Mem → S → Prop}
    {op : A → S → Option R} {Post : A → A2.Mem → S → R → A2.Res → Prop}
    (h : Refines form Pre op Post) : Refinement := ⟨form, Pre, op, Post, h⟩

/-- What a row of a given status must hold: a `proved` row its refinement.
    A row cannot be written `proved` without one (the table does not
    typecheck), and the refinement is over A2's step by `B.Refines`'s own
    statement. -/
inductive Backing : SummaryStatus → Type 1 where
  | proved (r : Refinement) : Backing .proved
  | model : Backing .model
  | assumed : Backing .assumed

/-- A row: the callee's name (a prefix for a generic's instances), the A2
    form of a call as the certificate's documents show it, the theorem the
    row names, its status, a note, and what stands behind the status.
    `formal/Check.lean` checks that a `proved` row's text is its
    refinement's form (the text elaborates to that term over `Operands`),
    and that the theorem it names is the proof it holds. -/
structure SummaryRow where
  name : String
  isPrefix : Bool
  a2Form : String
  theoremName : String
  status : SummaryStatus
  note : String
  backing : Backing status

/-- Every standard-library function that `tolean.nu` / `C.Elab` translates as
    an A2/A3 construct (the runtime's read-only calls among them, AGORA-1059). -/
def summaryTable : List SummaryRow := [
  -- Vec (12 proved)
  ⟨"vec_new__", true, "(.letv x (.new T) rest)", "B.vec_new_refines", .proved,
    "stdlib/core/vec.nu: empty RVec (data=none, len=0, cap=0)", .proved (.of vec_new_refines)⟩,
  ⟨"vec_push__", true, "(seqS (.push v e) rest)", "B.vec_push_refines", .proved,
    "stdlib/core/vec.nu: push in place, first buffer, or realloc", .proved (.of vec_push_refines)⟩,
  ⟨"vec_len__", true, "(.letv x (.expr (.len v)) rest)", "B.vec_len_refines", .proved,
    "stdlib/core/vec.nu: reads live length, heap unchanged", .proved (.of vec_len_refines)⟩,
  ⟨"vec_at__", true, "(.letv x (.at v i) rest)", "B.vec_at_refines", .proved,
    "stdlib/core/vec.nu: live in-bounds element read, heap unchanged", .proved (.of vec_at_refines)⟩,
  ⟨"vec_get__", true, "(.letv k (.expr i) (.letv c (.expr (.lit 0)) (.letv x (.inl c .int) (seqS (.ite (.lt (.var k) (.len v)) (.letv e (.at v (.var k)) (.assign x (.inr .int e))) .skip) rest))))", "B.vec_get_refines", .proved,
    "stdlib/core/vec.nu, of numbers (AGORA-1329): reads live length, in-bounds element into Some, None out of bounds, heap unchanged", .proved (.of vec_get_refines)⟩,
  ⟨"vec_free__", true, "(seqS (.free v) rest)", "B.vec_free_refines", .proved,
    "stdlib/core/vec.nu: frees buffer once; double free refused", .proved (.of vec_free_refines)⟩,
  ⟨"vec_clear__", true, "(seqS (.letv b (.borrow v) (.edit thru b (.trunc (.lit 0)))) rest)", "B.vec_clear_refines", .proved,
    "stdlib/core/vec.nu: truncate to 0, drops elements once", .proved (.of vec_clear_refines)⟩,
  ⟨"vec_truncate__", true, "(seqS (.letv b (.borrow v) (.edit thru b (.trunc i))) rest)", "B.vec_truncate_refines", .proved,
    "stdlib/core/vec.nu: truncate to n, drops tail once", .proved (.of vec_truncate_refines)⟩,
  ⟨"vec_reserve__", true, "(seqS (.ite .any (.letv b (.borrow v) (.letv k (.expr (.len b)) (.seq (.edit thru b (.push c)) (.edit thru b (.trunc (.var k)))))) .panic) rest)", "B.vec_reserve_refines", .proved,
    "stdlib/core/vec.nu: keeps buffer, allocates from empty (the count itself, at least 4), or reallocates (doubled), to hold at least len+n; or the size checks' panic, before anything changes", .proved (.of vec_reserve_refines)⟩,
  ⟨"vec_with_cap__", true, "(.ite .any (.letv x (.new T) (seqS (.letv b (.borrow x) (.letv k (.expr (.len b)) (.seq (.edit thru b (.push c)) (.edit thru b (.trunc (.var k)))))) rest)) .panic)", "B.vec_with_cap_refines", .proved,
    "stdlib/core/vec.nu: vec_new's empty control block grown at once to hold n, a first buffer of n itself, at least 4 (vec_reserve's growth of an empty Vec); or the size check's panic, before anything the model sees", .proved (.of vec_with_cap_refines)⟩,
  -- Box (2 proved, AGORA-1299): a one-value block, A2's `Vec` of one element
  ⟨"box_new__", true, "(.letv x (.new T) (seqS (.push x e) rest))", "B.box_new_refines", .proved,
    "stdlib/core/box.nu: nurl_alloc of one cell, then the store of the value: vec_new's node with the value pushed, its buffer the one-cell block", .proved (.of box_new_refines)⟩,
  ⟨"box_get__", true, "(.letv x (.at v i) rest)", "B.box_get_refines", .proved,
    "stdlib/core/box.nu: the load of the block's one cell, lent: vec_at's read of element 0", .proved (.of box_get_refines)⟩,
  ⟨"vec_shrink_to_fit__", true, "(seqS (.letv b (.borrow v) (.letv k (.expr (.len b)) (.seq (.edit thru b (.push c)) (.edit thru b (.trunc (.var k)))))) rest)", "B.vec_shrink_to_fit_refines", .proved,
    "stdlib/core/vec.nu: keeps, frees (if empty), or reallocates to len", .proved (.of vec_shrink_to_fit_refines)⟩,
  ⟨"vec_set__", true, "(seqS (.letv b (.borrow v) (.edit thru b (.set i e))) rest)", "B.vec_set_refines", .proved,
    "stdlib/core/vec.nu: in range stores the value and drops the element it replaces once; past the length stores nothing and drops the value", .proved (.of vec_set_refines)⟩,
  ⟨"vec_put__", true, "(seqS (.ite .any (.letv b (.borrow v) (.edit thru b (.set i e))) .panic) rest)", "B.vec_put_refines", .proved,
    "stdlib/core/vec.nu: vec_set's store in range; out of range the length check's panic, before anything changes", .proved (.of vec_put_refines)⟩,
  -- Slice (2 proved)
  ⟨"slice_from_vec__", true, "(.letv x (.view v) rest)", "B.slice_from_vec_refines", .proved,
    "stdlib/core/slice.nu: borrowed VView over live Vec buffer", .proved (.of slice_from_vec_refines)⟩,
  ⟨"slice_len__", true, "(.letv x (.expr (.slen w)) rest)", "B.slice_len_refines", .proved,
    "stdlib/core/slice.nu: reads live view length, heap unchanged", .proved (.of slice_len_refines)⟩,
  -- String (15 proved)
  ⟨"string_from", false, "(.letv x (.new .int) rest)", "B.string_from_refines", .proved,
    "stdlib/core/string.nu: allocates fresh NUL-terminated copy; source intact (a source that is no literal is read by a statement before this one)", .proved (.of string_from_refines)⟩,
  ⟨"string_data", false, "(.letv x (.view s) rest)", "B.string_data_refines", .proved,
    "stdlib/core/string.nu: live NUL-terminated byte view, heap unchanged", .proved (.of string_data_refines)⟩,
  ⟨"string_len", false, "(.letv x (.expr (.len s)) rest)", "B.string_len_refines", .proved,
    "stdlib/core/string.nu: reads the length field, heap unchanged (the number A2 binds is its own)", .proved (.of string_len_refines)⟩,
  ⟨"string_push_str", false, "(seqS (.letv b (.borrow v) (.edit thru b (.push c))) rest)", "B.string_push_str_refines", .proved,
    "stdlib/core/string.nu: appends distinct source bytes, preserves NUL, at most one realloc (a source that is no literal is read by a statement after this one)", .proved (.of string_push_str_refines)⟩,
  ⟨"slice_byte", false, "(.letv k (.expr (.slen w)) (.letv x (.expr .any) rest))", "B.slice_byte_refines", .proved,
    "stdlib/core/slice.nu: the byte at idx inside the view, 0 outside [0, len); no panic", .proved (.of slice_byte_refines)⟩,
  ⟨"slice_index_unquoted", false, "(.letv k (.expr (.slen w)) (.letv x (.expr .any) rest))", "B.slice_index_unquoted_refines", .proved,
    "stdlib/core/slice.nu: the model: the first index at or past from holding the quote, a backslash or a control byte, or -1, read a cell at a time inside the view; no panic. The code's sixteen-byte nurl_v128_ldn reads (none past the view) are the library's SIMD contract, trusted, not proved", .proved (.of slice_index_unquoted_refines)⟩,
  ⟨"string_push_char", false, "(seqS (.letv b (.borrow v) (.edit thru b (.push c))) rest)", "B.string_push_char_refines", .proved,
    "stdlib/core/string.nu: appends one byte (c % 256), preserves NUL, in place or with one realloc", .proved (.of string_push_char_refines)⟩,
  ⟨"string_free", false, "(seqS (.free s) rest)", "B.string_free_refines", .proved,
    "stdlib/core/string.nu: frees buffer once; double free refused", .proved (.of string_free_refines)⟩,
  -- (AGORA-1306) an empty string made, two strings compared, a number's text appended
  ⟨"string_new", false, "(.letv x (.new .int) rest)", "B.string_new_refines", .proved,
    "stdlib/core/string.nu: a fresh buffer of growCap 0 1 cells, the NUL at cell 0 (string_from of no bytes)", .proved (.of string_new_refines)⟩,
  ⟨"string_with_cap", false, "(.ite .any (.letv x (.new .int) rest) .panic)", "B.string_with_cap_refines", .proved,
    "stdlib/core/string.nu: a fresh buffer with room for n bytes and the NUL (vec_with_cap's first buffer of n + 1, at least 4), the NUL at cell 0; or the count or size check's panic, before anything changes", .proved (.of string_with_cap_refines)⟩,
  ⟨"string_eq", false, "(.letv x (.expr .any) rest)", "B.string_eq_refines", .proved,
    "stdlib/core/string.nu over libc memcmp: 1 exactly when both strings hold the same bytes (NULs among them), every read inside their buffers, heap unchanged (each argument is read by a statement before this one)", .proved (.of string_eq_refines)⟩,
  ⟨"string_push_int", false, "(seqS (.letv b (.borrow v) (.edit thru b (.push c))) rest)", "B.string_push_int_refines", .proved,
    "stdlib/core/string.nu: nurl_str_int's fresh block of the number's decimal text, string_push_str of it (in place or with one realloc), the text released", .proved (.of string_push_int_refines)⟩,
  -- (AGORA-1187) a string's bytes mapped into a fresh one
  ⟨"string_to_lower", false, "(.letv x (.new .int) rest)", "B.string_to_lower_refines", .proved,
    "stdlib/core/string.nu: a fresh buffer of growCap 0 (n + 1) cells, each byte of the string's buffer (every read inside its length) written with A..Z mapped to a..z, then the length and the NUL; the string as it was (the string is read by a statement before this one)", .proved (.of string_to_lower_refines)⟩,
  ⟨"string_to_upper", false, "(.letv x (.new .int) rest)", "B.string_to_upper_refines", .proved,
    "stdlib/core/string.nu: a fresh buffer of growCap 0 (n + 1) cells, each byte of the string's buffer (every read inside its length) written with a..z mapped to A..Z, then the length and the NUL; the string as it was (the string is read by a statement before this one)", .proved (.of string_to_upper_refines)⟩,
  -- (AGORA-1187) a window of a string copied into a fresh one
  ⟨"string_substr", false, "(.letv x (.new .int) rest)", "B.string_substr_refines", .proved,
    "stdlib/core/string.nu: the window held into the string's length, a fresh buffer of growCap 0 (n + 1) cells, the window's bytes copied from the string's buffer (every read inside its length) and the NUL; the string as it was (the string and its two numbers are read by statements before this one)", .proved (.of string_substr_refines)⟩,
  ⟨"string_from_slice", false, "(.letv x (.new .int) rest)", "B.string_from_slice_refines", .proved,
    "stdlib/core/string.nu: the window held into the view's length, a fresh buffer of exactly n + 1 cells (the packed layout), the window's bytes copied from the view's block (every read inside its length) and the NUL; the view as it was (the view and its two numbers are read by statements before this one)", .proved (.of string_from_slice_refines)⟩,
  -- Arc (3 proved)
  ⟨"arc_new__", true, "(.letv x (.arcNew T v) rest)", "B.arc_new_refines", .proved,
    "stdlib/std/arc.nu: a counted block, both counts 1, the value moved into its slot", .proved (.of arc_new_refines)⟩,
  ⟨"arc_clone__", true, "(.letv x (.arcClone c) rest)", "B.arc_clone_refines", .proved,
    "stdlib/std/arc.nu: the strong count of a live block up by one", .proved (.of arc_clone_refines)⟩,
  ⟨"arc_get__", true, "(.letv x (.arcGet c) rest)", "B.arc_get_refines", .proved,
    "stdlib/std/arc.nu: the value in the block's slot, read where it lies: lent, not owned", .proved (.of arc_get_refines)⟩,
  -- Channel (6 proved)
  ⟨"chan_new__", true, "(.letv x (.lockNew (.prod (.vec T) .int) p) rest)", "B.chan_new_refines", .proved,
    "stdlib/std/channel.nu + rcbox: fresh empty open channel, refcount=1 (the operand p is the empty queue and flag 0 paired by statements before this one)", .proved (.of chan_new_refines)⟩,
  ⟨"Channel_share__", true, "(.letv x (.lockClone c) rest)", "B.chan_share_refines", .proved,
    "stdlib/std/channel.nu + rcbox: increments refcount on live handle", .proved (.of chan_share_refines)⟩,
  ⟨"chan_send__", true, "(.letv x (.chanSend c v) rest)", "B.chan_send_refines", .proved,
    "stdlib/std/channel.nu: queues the value if open, hands it back to drop if closed", .proved (.of chan_send_refines)⟩,
  ⟨"chan_recv__", true, "(.letv x (.chanRecv true c) rest)", "B.chan_recv_refines", .proved,
    "stdlib/std/channel.nu: hands out the front, or none when closed and empty", .proved (.of chan_recv_refines)⟩,
  ⟨"chan_try_recv__", true, "(.letv x (.chanRecv false c) rest)", "B.chan_try_recv_refines", .proved,
    "stdlib/std/channel.nu: non-blocking receive, pops front or .nothing", .proved (.of chan_try_recv_refines)⟩,
  ⟨"chan_close__", true, "(.letv x (.chanClose c) rest)", "B.chan_close_refines", .proved,
    "stdlib/std/channel.nu: marks channel closed, preserves queued values", .proved (.of chan_close_refines)⟩,
  -- Runtime & OS primitives (4 assumed; the text primitives nurl_str_len, _cat, _cat3, _cat4, nurl_strdup, nurl_str_eq, _cmp, _starts, _ends, _find proved, AGORA-1164; the printers nurl_print, _println, _eprint, _eprintln, their _int forms and nurl_str_int proved, AGORA-1169; nurl_str_float, nurl_argv_get, nurl_argv_count, nurl_read_file and nurl_read_line proved, AGORA-1187; nurl_str_to_int proved, AGORA-1170)
  ⟨"rand_hex_str", false, "(.ite .any (.letv x (.new .int) rest) .panic)", "—", .assumed,
    "stdlib/std/random.nu over the C runtime's CSPRNG (nurl_rand_fill, stdlib/caps.tsv: random): a fresh String of 2·min(n, 4096) hex digits, or a panic where the CSPRNG fails; it reads nothing of the program's memory and keeps nothing", .assumed⟩,
  ⟨"thread_spawn_owned", false, "(.letcall _ @W@ [c] rest)", "—", .assumed,
    "C runtime / OS thread spawn (stdlib/runtime.c)", .assumed⟩,
  ⟨"thread_join", false, "(.letv _ (.expr (.var h)) (.letv x (.expr .any) rest))", "—", .assumed,
    "C runtime / OS thread join (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_println", false, "(.letv x (.expr i) rest)", "B.nurl_println_refines", .proved,
    "C runtime stdout write (stdlib/runtime_core.c): exactly the text's bytes and a newline, every read inside its block, heap unchanged (i: the argument's read; a literal argument is no statement)", .proved (.of nurl_println_refines)⟩,
  ⟨"puts", false, "(.letv x (.expr i) rest)", "B.puts_refines", .proved,
    "libc stdout write: exactly the text's bytes and a newline, as nurl_println's, every read inside its block, heap unchanged (i: the argument's read; a literal argument is no statement)", .proved (.of puts_refines)⟩,
  ⟨"nurl_println_int", false, "(.letv x (.expr i) rest)", "B.nurl_println_int_refines", .proved,
    "C runtime stdout write (stdlib/runtime_core.c): the number's decimal text and a newline from a buffer on the C stack, heap unchanged (i: the argument's read)", .proved (.of nurl_println_int_refines)⟩,
  ⟨"nurl_str_cat", false, "(.letv x (.new .int) rest)", "B.nurl_str_cat_refines", .proved,
    "stdlib/core/string.nu over libc strlen/memcpy: both texts read in bounds; a fresh NUL-terminated block of both, or the shared empty string; sources intact (each argument is read by a statement before this one)", .proved (.of nurl_str_cat_refines)⟩,
  ⟨"nurl_str_len", false, "(.letv x (.expr i) rest)", "B.nurl_str_len_refines", .proved,
    "stdlib/core/string.nu over libc strlen: counts the text's bytes, every read inside its block, heap unchanged (i: the argument's read, a view's or an owner's length; the number A2 binds is its own)", .proved (.of nurl_str_len_refines)⟩,
  ⟨"nurl_print", false, "(.letv x (.expr i) rest)", "B.nurl_print_refines", .proved,
    "C runtime stdout write (stdlib/runtime_core.c): exactly the text's bytes, every read inside its block, heap unchanged (i: the argument's read; a literal argument is no statement)", .proved (.of nurl_print_refines)⟩,
  ⟨"nurl_print_int", false, "(.letv x (.expr i) rest)", "B.nurl_print_int_refines", .proved,
    "C runtime stdout write (stdlib/runtime_core.c): the number's decimal text from a buffer on the C stack, heap unchanged (i: the argument's read)", .proved (.of nurl_print_int_refines)⟩,
  ⟨"nurl_eprint", false, "(.letv x (.expr i) rest)", "B.nurl_eprint_refines", .proved,
    "C runtime stderr write (stdlib/runtime_core.c): exactly the text's bytes, every read inside its block, heap unchanged (i: the argument's read; a literal argument is no statement)", .proved (.of nurl_eprint_refines)⟩,
  ⟨"nurl_eprintln", false, "(.letv x (.expr i) rest)", "B.nurl_eprintln_refines", .proved,
    "C runtime stderr write (stdlib/runtime_core.c): exactly the text's bytes and a newline, every read inside its block, heap unchanged (i: the argument's read; a literal argument is no statement)", .proved (.of nurl_eprintln_refines)⟩,
  ⟨"nurl_eprint_int", false, "(.letv x (.expr i) rest)", "B.nurl_eprint_int_refines", .proved,
    "C runtime stderr write (stdlib/runtime_core.c): the number's decimal text from a buffer on the C stack, heap unchanged (i: the argument's read)", .proved (.of nurl_eprint_int_refines)⟩,
  ⟨"nurl_eprintln_int", false, "(.letv x (.expr i) rest)", "B.nurl_eprintln_int_refines", .proved,
    "C runtime stderr write (stdlib/runtime_core.c): the number's decimal text and a newline from a buffer on the C stack, heap unchanged (i: the argument's read)", .proved (.of nurl_eprintln_int_refines)⟩,
  ⟨"nurl_free_count", false, "(.letv x (.expr .any) rest)", "—", .assumed,
    "C runtime counter read (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_alloc_count", false, "(.letv x (.expr .any) rest)", "—", .assumed,
    "C runtime counter read (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_str_eq", false, "(.letv x (.expr .any) rest)", "B.nurl_str_eq_refines", .proved,
    "stdlib/core/string.nu over libc strcmp: 1 exactly when the texts are equal, every read inside their blocks, heap unchanged (each argument is read by a statement before this one)", .proved (.of nurl_str_eq_refines)⟩,
  ⟨"nurl_str_cmp", false, "(.letv x (.expr .any) rest)", "B.nurl_str_cmp_refines", .proved,
    "stdlib/core/string.nu over libc strcmp: the texts' order (-1, 0, 1), every read inside their blocks, heap unchanged (each argument is read by a statement before this one)", .proved (.of nurl_str_cmp_refines)⟩,
  ⟨"nurl_str_starts", false, "(.letv x (.expr .any) rest)", "B.nurl_str_starts_refines", .proved,
    "stdlib/core/string.nu over libc strlen/strncmp: 1 exactly when the second text starts the first, every read inside their blocks, heap unchanged (each argument is read by a statement before this one)", .proved (.of nurl_str_starts_refines)⟩,
  ⟨"nurl_str_ends", false, "(.letv x (.expr .any) rest)", "B.nurl_str_ends_refines", .proved,
    "stdlib/core/string.nu over libc strlen/memcmp: 1 exactly when the second text ends the first, every read inside their blocks, heap unchanged (each argument is read by a statement before this one)", .proved (.of nurl_str_ends_refines)⟩,
  ⟨"nurl_str_find", false, "(.letv x (.expr .any) rest)", "B.nurl_str_find_refines", .proved,
    "stdlib/core/string.nu over libc strstr: the first offset at which the needle starts the haystack, or -1, every read inside their blocks, heap unchanged (each argument is read by a statement before this one)", .proved (.of nurl_str_find_refines)⟩,
  ⟨"nurl_str_to_int", false, "(.letv x (.expr .any) rest)", "B.nurl_str_to_int_refines", .proved,
    "stdlib/core/string.nu (NURL since AGORA-1170, was libc atoll): white space, a sign, the digits, saturated to i64; every read inside the text's block, at or before its NUL, heap unchanged (its argument is read by a statement before this one)", .proved (.of nurl_str_to_int_refines)⟩,
  ⟨"nurl_str_get", false, "(.letv x (.expr .any) rest)", "B.nurl_str_get_refines", .proved,
    "stdlib/core/string.nu: 0 for a negative index, else strnlen up to idx + 1 and the byte at idx before the NUL, else 0; every read inside the text's block, at or before its NUL, heap unchanged (its operands are read by statements before this one)", .proved (.of nurl_str_get_refines)⟩,
  ⟨"string_get", false, "(.letv x (.expr .any) rest)", "B.string_get_refines", .proved,
    "stdlib/core/string.nu: vec_get of the string's buffer, the byte at idx inside its length, else 0; a negative index 0; every read inside the buffer's block, none past its length, heap unchanged (the string's length and the index are read by statements before this one)", .proved (.of string_get_refines)⟩,
  ⟨"nurl_str_int", false, "(.letv x (.new .int) rest)", "B.nurl_str_int_refines", .proved,
    "C runtime (stdlib/runtime_core.c): one fresh block of the number's decimal text and its NUL, every other block as it was (its number is read by a statement before this one)", .proved (.of nurl_str_int_refines)⟩,
  ⟨"nurl_str_float", false, "(.letv x (.new .int) rest)", "B.nurl_str_float_refines", .proved,
    "C runtime (stdlib/runtime_core.c): one fresh block of the double's shortest round-tripping decimal text and its NUL, every other block as it was (its number is read by a statement before this one)", .proved (.of nurl_str_float_refines)⟩,
  ⟨"nurl_argv_get", false, "(.letv x (.new .int) rest)", "B.nurl_argv_get_refines", .proved,
    "C runtime (stdlib/runtime_core.c): one fresh block of the argument's text (empty out of range) and its NUL, every other block as it was (its index is read by a statement before this one)", .proved (.of nurl_argv_get_refines)⟩,
  ⟨"slice_of_str", false, "(.letv x (.var s) rest)", "B.slice_of_str_refines", .proved,
    "stdlib/core/slice.nu over libc strlen: the text's pointer and its length, every read inside its block, heap unchanged (owned text is handed to it as a view first)", .proved (.of slice_of_str_refines)⟩,
  ⟨"nurl_read_file", false, "(.letv x (.new .int) rest)", "B.nurl_read_file_refines", .proved,
    "C runtime (stdlib/runtime_core.c): one fresh block, through nurl_alloc, of the file's bytes and a NUL, the text its bytes up to the first NUL; every other block as it was; on an open or read error the process ends (its path is read by a statement before this one)", .proved (.of nurl_read_file_refines)⟩,
  ⟨"nurl_read_line", false, "(.letv x (.new .int) rest)", "B.nurl_read_line_refines", .proved,
    "C runtime (stdlib/runtime_core.c): one fresh block, through nurl_alloc, of a line of stdin and a NUL (only the NUL at the end of input), the text its bytes up to the first NUL; every other block as it was", .proved (.of nurl_read_line_refines)⟩,
  ⟨"nurl_argv_count", false, "(.letv x (.expr .any) rest)", "B.nurl_argv_count_refines", .proved,
    "C runtime (stdlib/runtime_core.c): the number of arguments the process was given, heap unchanged", .proved (.of nurl_argv_count_refines)⟩,
  ⟨"nurl_is_nan", false, "(.letv x (.expr .any) rest)", "B.nurl_is_nan_refines", .proved,
    "C runtime (stdlib/runtime_core.c): isnan of the double it is handed, 1 or 0, heap unchanged (its operand read by a statement before this one)", .proved (.of nurl_is_nan_refines)⟩,
  ⟨"nurl_is_inf", false, "(.letv x (.expr .any) rest)", "B.nurl_is_inf_refines", .proved,
    "C runtime (stdlib/runtime_core.c): isinf of the double it is handed, 1 or 0, heap unchanged (its operand read by a statement before this one)", .proved (.of nurl_is_inf_refines)⟩,
  ⟨"nurl_str_cat3", false, "(.letv x (.new .int) rest)", "B.nurl_str_cat3_refines", .proved,
    "stdlib/core/string.nu over libc strlen/memcpy: three texts read in bounds; a fresh NUL-terminated block of all three, or the shared empty string; sources intact (each argument is read by a statement before this one)", .proved (.of nurl_str_cat3_refines)⟩,
  ⟨"nurl_str_cat4", false, "(.letv x (.new .int) rest)", "B.nurl_str_cat4_refines", .proved,
    "stdlib/core/string.nu over libc strlen/memcpy: four texts read in bounds; a fresh NUL-terminated block of all four, or the shared empty string; sources intact (each argument is read by a statement before this one)", .proved (.of nurl_str_cat4_refines)⟩,
  ⟨"nurl_strdup", false, "(.letv x (.new .int) rest)", "B.nurl_strdup_refines", .proved,
    "stdlib/runtime_core.c (9a) over libc strlen/memcpy: the text read in bounds; a fresh NUL-terminated copy, or the shared empty string for the empty text; source intact (the argument is read by a statement before this one)", .proved (.of nurl_strdup_refines)⟩,
  -- The host's canvas and audio calls (19 assumed, AGORA-1187)
  ⟨"canvas_sleep", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/canvas.nu over the C runtime's host device: sleeps for its number of milliseconds; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"canvas_should_close", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/canvas.nu over the C runtime's host device: reads the window's close flag; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"canvas_close", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/canvas.nu over the C runtime's host device: closes the window; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"canvas_mouse_x", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/canvas.nu over the C runtime's host device: reads the pointer's column; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"canvas_mouse_y", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/canvas.nu over the C runtime's host device: reads the pointer's row; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"canvas_mouse_btn", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/canvas.nu over the C runtime's host device: reads the pointer's button; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"audio_level", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/audio.nu over the C runtime's host device: reads the input level; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"audio_bin", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/audio.nu over the C runtime's host device: reads one spectrum bin; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"audio_bin_count", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/audio.nu over the C runtime's host device: reads the number of bins; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"audio_peak_bin", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/audio.nu over the C runtime's host device: reads the loudest bin; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"audio_centroid", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/audio.nu over the C runtime's host device: reads the spectral centroid; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"audio_freq_of", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/audio.nu over the C runtime's host device: reads a bin's frequency; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"audio_sample_rate", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/audio.nu over the C runtime's host device: reads the sample rate; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"audio_is_silent", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/audio.nu over the C runtime's host device: reads whether the input is below a level; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"audio_ready", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/audio.nu over the C runtime's host device: reads whether the input is open; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"audio_out_open", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/ext/audio_out.nu over the C runtime's host device: opens the output device; numbers in, a number or nothing out, nothing of the program's memory handed over", .assumed⟩,
  ⟨"canvas_open", false, "(.seq (.ite .any .skip .panic) (.letv x (.new .int) rest)) [reads its numbers]", "—", .assumed,
    "stdlib/ext/canvas.nu over the C runtime's window: a fresh Vec of the window's pixels (A2.NewEls), or a panic before anything changes when the window cannot be opened", .assumed⟩,
  ⟨"canvas_present", false, "(.letv _ (.expr (.len v)) rest)", "—", .assumed,
    "stdlib/ext/canvas.nu over the C runtime's host device: reads the Vec it is lent, for the call alone (the host keeps nothing)", .assumed⟩,
  ⟨"audio_out_push", false, "(.letv _ (.expr (.len v)) rest)", "—", .assumed,
    "stdlib/ext/audio_out.nu over the C runtime's host device: reads the Vec it is lent, for the call alone (the host keeps nothing)", .assumed⟩,
  -- The host by number (15 assumed, AGORA-1615): stdlib/std/hostio.nu over the C runtime's
  -- table of sockets and files (stdlib/runtime_ffi.c, 21b; C.Elab.hostCallB)
  ⟨"host_udp_open", false, "(.letv _ (.expr i) (.letv x (.expr .any) rest)) [reads its numbers]", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): binds a UDP socket to a numeric address and a port; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_tcp_open", false, "(.letv _ (.expr i) (.letv x (.expr .any) rest)) [reads its numbers]", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): binds a TCP listener to a numeric address and a port; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_port", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): the port a socket of the runtime's table is bound to; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_udp_recv", false, "(seqS (.letv b (.borrow w) (.edit thru b (.set .any e))) (seqS (.letv b (.borrow w) (.edit thru b (.set .any e))) (seqS (.letv b (.borrow w) (.edit thru b (.set .any e))) (.letv x (.expr .any) rest)))) [reads its numbers]", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): takes the datagrams a socket of the runtime's table has now: writes their bytes, lengths and senders over elements of its three Vecs, inside their lengths; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_udp_reply", false, "(.letv _ (.expr (.len r)) (.letv _ (.expr (.len r)) (.letv x (.expr .any) rest))) [reads its numbers]", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): sends answers to the senders of the socket's last batch, by position, and to nobody else: reads its two Vecs inside their lengths; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_accept", false, "(seqS (.letv b (.borrow w) (.edit thru b (.set .any e))) (.letv x (.expr .any) rest)) [reads its numbers]", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): takes a connection a listener of the runtime's table has waiting: writes its peer's address over the first 24 elements of its Vec; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_file_open", false, "(.letv _ (.expr i) (.letv x (.expr .any) rest))", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): opens a regular file to be read; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_read", false, "(seqS (.letv b (.borrow w) (.edit thru b (.set .any e))) (.letv x (.expr .any) rest)) [reads its numbers]", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): reads a connection or a file of the runtime's table: writes the bytes over elements of its Vec, inside its length; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_write", false, "(.letv _ (.expr (.len r)) (.letv x (.expr .any) rest)) [reads its numbers]", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): writes elements of its Vec, inside its length, to a connection of the runtime's table; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_close", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): closes a socket or a file of the runtime's table; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_poll", false, "(.letv _ (.expr (.len r)) (seqS (.letv b (.borrow w) (.edit thru b (.set .any e))) (.letv x (.expr .any) rest))) [reads its numbers]", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): waits on sockets of the runtime's table: reads their numbers, writes what came over the elements of its second Vec, inside the two lengths; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_catch_signals", false, "(.letv x (.expr .any) rest)", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): makes SIGINT, SIGTERM and SIGHUP set a flag of the runtime's, and ignores SIGPIPE; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_signal", false, "(.letv x (.expr .any) rest)", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): answers and clears the runtime's flag of a signal that came; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_run_as", false, "(.letv _ (.expr i) (.letv x (.expr .any) rest))", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): makes the process a user's for good: its group, its user; never root; it keeps nothing of what it is handed, and a number that names nothing open is an error", .assumed⟩,
  ⟨"host_random", false, "(.letv x (.expr .any) rest)", "—", .assumed,
    "stdlib/std/hostio.nu over the C runtime (stdlib/runtime_ffi.c, 21b): 63 bits from the system's CSPRNG, or an error; it is handed nothing", .assumed⟩,
  -- Foreign functions of numbers alone, and of a text and numbers (30 assumed, AGORA-1307, AGORA-1308, AGORA-1310: C.Elab.ffiNumB, C.Elab.ffiTextB), each a
  -- call of a function the program declares foreign (its summary's `ffi=1`)
  ⟨"sqrt", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the square root of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"fabs", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the absolute value of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"floor", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the floor of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"ceil", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the ceiling of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"round", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the nearest integer, halves away from zero of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"rint", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the nearest integer in the rounding mode of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"log", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the natural logarithm of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"exp", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the exponential of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"sin", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the sine of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"cos", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the cosine of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"tan", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the tangent of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"trunc", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the integer part of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"cbrt", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the cube root of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"log2", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the base-2 logarithm of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"log10", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the base-10 logarithm of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"erf", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the error function of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"erfc", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the complementary error function of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"pow", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the power of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"atan2", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the arc tangent of a quotient of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"hypot", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "libm (stdlib/std/float.nu declares it): the hypotenuse of its double(s); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_det_exp", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime: a deterministic exponential of its double (stdlib/runtime_core.c); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_det_log", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime: a deterministic natural logarithm of its double (stdlib/runtime_core.c); numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_monotonic_ns", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime: CLOCK_MONOTONIC in nanoseconds, 0 if the clock is missing; numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_cpu_x86_v3", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime: whether the CPU has the x86-64-v3 instructions (cpuid); no operand, a number out, no memory of the program's read or written", .assumed⟩,
  ⟨"nurl_cpu_x86_v4", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime: whether the CPU has the x86-64-v4 instructions (cpuid); no operand, a number out, no memory of the program's read or written", .assumed⟩,
  ⟨"nurl_ctz", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over llvm.cttz: the count of trailing zero bits, 64 of 0; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_clz", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over llvm.ctlz: the count of leading zero bits, 64 of 0; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_popcnt", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over llvm.ctpop: the count of bits set; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_bswap32", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over llvm.bswap of the low 32 bits; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_bswap64", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over llvm.bswap: the bytes in reverse; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_rotl32", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over llvm.fshl of the low 32 bits: a rotate to the left; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_rotr32", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over llvm.fshr of the low 32 bits: a rotate to the right; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_rotl64", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over llvm.fshl: a rotate to the left; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_rotr64", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over llvm.fshr: a rotate to the right; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_umulhi", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over wide integer arithmetic: the high 64 bits of the unsigned product; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_smulhi", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over wide integer arithmetic: the high 64 bits of the signed product; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_addc_lo", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over wide integer arithmetic: the sum with a carry, its low 64 bits; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_addc_hi", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over wide integer arithmetic: the sum with a carry, the carry out; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_subb_lo", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over wide integer arithmetic: the difference with a borrow, its low 64 bits; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_subb_hi", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over wide integer arithmetic: the difference with a borrow, the borrow out; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_mac_lo", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over wide integer arithmetic: the product and two addends, the low 64 bits; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_mac_hi", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "compiler/nurlc.nu defines it in the module, over wide integer arithmetic: the product and two addends, the high 64 bits; numbers in, a number out, no memory read or written", .assumed⟩,
  ⟨"nurl_sleep_blocking_ms", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime (stdlib/runtime_ffi.c, unikernel/runtime_bare.c): sleeps its number of milliseconds on this thread — nanosleep over timespecs of its own frame, retried on EINTR — and answers 0; numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_fiber_current", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime (stdlib/runtime_ffi.c, unikernel/runtime_bare.c): the running fiber's handle, 0 on a plain thread; a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_runtime_is_cooperative", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime (stdlib/runtime_ffi.c, unikernel/runtime_bare.c): 1 when every thread is a coroutine on one vCPU, else 0; a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_fiber_sleep_ms", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime (stdlib/runtime_ffi.c, unikernel/runtime_bare.c): parks the running fiber (or the cooperative main context) on the timer wheel for its number of milliseconds and answers 0; the scheduler runs other fibers meanwhile, each its own thread of the program; numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_float_scanned", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime (stdlib/runtime_core.c): the value the thread's last nurl_float_parse_strict read; numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_path_type", false, "(.letv x (.expr .any) rest) [reads its text]", "—", .assumed,
    "C runtime (stdlib/runtime_core.c): lstat(2) of its path, read up to its NUL and no further, classified: 0 missing (or a NULL path), 1 file, 2 directory, 3 symbolic link, 4 other; the stat buffer is the function's own stack; no memory of the program's written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_path_type_follow", false, "(.letv x (.expr .any) rest) [reads its text]", "—", .assumed,
    "C runtime (stdlib/runtime_core.c): nurl_path_type through stat(2), following symbolic links (never 3); the stat buffer is the function's own stack; no memory of the program's written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_float_parse_strict", false, "(.letv x (.expr .any) rest) [reads its text]", "—", .assumed,
    "C runtime (stdlib/runtime_core.c): float_parse's strict parse of its text, read up to its NUL and no further (spaces and tabs around the number allowed); answers 0, 1 (empty) or 2 (no number, garbage, out of range), the value kept in a slot of the thread's own; no memory of the program's written, nothing kept or allocated", .assumed⟩,
  ⟨"nurl_realtime_ns", false, "(.letv x (.expr .any) rest) [reads its numbers]", "—", .assumed,
    "C runtime: CLOCK_REALTIME in nanoseconds; numbers in, a number out, no memory of the program's read or written, nothing kept or allocated", .assumed⟩
]

end B

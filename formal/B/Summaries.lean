module

public import A2.Syntax
public import A2.Semantics
public import B.Vec
public import B.Sim
public import B.String
public import B.Rc
public import B.Channel

@[expose] public section

/-!
# B10: Library-boundary summary refinements (AGORA-1014 / certify M3)

Every standard-library function that `nurl-cert`'s translator (`tolean.nu`)
and kernel elaborator (`C.Elab`) turn into an A2/A3 construct is a trust
boundary of a certificate.

This file:
1. States, for each of the 22 modeled standard-library operations, a
   theorem about its Phase B operational model (`B.Vec`, `B.String`,
   `B.Rc`, `B.Channel`).  What the theorems say differs, and a row's status
   says which (AGORA-1072):
   * nine are refinements (`B.Refines`, `B/Sim.lean`): from related states
     the model's run of the code does not go wrong, the A2 form of the row
     runs (`A2.Step`), and the results are related.  These rows are
     `proved`: `vec_new__`, `vec_push__`, `vec_free__`, `vec_clear__`,
     `vec_truncate__`, and four that read a `Vec` or a view of one and
     change no memory (`vec_len__`, `vec_at__`, `slice_from_vec__`,
     `slice_len__`).  A `proved` row holds its refinement (`Backing`): the
     table does not typecheck without one.
     The model's heap and A2's allocation map do not have the same
     addresses (A2 gives a `Vec` its control and buffer addresses when it
     is made; the runtime's control block is a value, and the buffer is
     allocated at the first push), so they are related by a map from A2's
     addresses to the model's blocks, `B.Sim`, under which A2's leak
     freedom is the model's (`B.Sim.no_leak`).  The drop of elements a row
     hands back or releases is modelled by imitation of A2's `Frees`
     (`dropVals`): the drop glue's own correctness is Phase D's.
   * `string_data_refines` and `string_len_refines` are over `A2.Step`,
     for a node that holds the string's bytes.  A2 does not track a
     `String`'s bytes (`string_from`'s form is an empty node), so that
     premise is not met by what the translation makes, and the rows stay
     `model`;
   * seven say the B operation keeps the allocation map and the next id in
     step with an A2 store of the same addresses that someone supplies
     (`Agree2`, which lifts `B.Agree` to `A2.Mem`), with no A2 step in the
     statement; and the four channel theorems after `chan_new__` and
     `Channel_share__` are facts about B's own step function.  Nothing in
     them says the A2 form of the row steps to that store.
     These, with the two string rows, are the thirteen `model` rows: a
     model of the code is there, its refinement to the row's A2/A3 form is
     not stated yet, and a certificate that uses one lists it in its
     claims' premises.
   The operations:
   * Vec (9): `vec_new__`, `vec_push__`, `vec_len__`, `vec_at__`,
     `vec_free__`, `vec_clear__`, `vec_truncate__`, `vec_reserve__`,
     `vec_shrink_to_fit__`;
   * Slice (2): `slice_from_vec__`, `slice_len__`;
   * String (5): `string_from`, `string_data`, `string_len`,
     `string_push_str`, `string_free`;
   * Channel (6): `chan_new__`, `Channel_share__`, `chan_send__`,
     `chan_recv__`, `chan_try_recv__`, `chan_close__`.
2. Publishes the machine-readable `B.summaryTable` covering every library
   call of `C.Elab`'s subset, the runtime's read-only calls among them
   (9 `proved`, 13 `model`, 24 `assumed`).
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
  i : A2.Expr
  T : A2.Ty
  rest : A2.Stmt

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

/-- The model's side of a call on a view: the heap, the view, and the A2
    view it stands for. -/
structure ViewSt where
  h : Heap A2.Val
  vw : VView
  d : Nat
  o : Nat
  es : List A2.Val

private theorem takeVal_alloc {m m1 : A2.Mem} {y : A2.Var} {v : A2.Val} (h : A2.TakeVal m y v m1) :
    m1.alloc = m.alloc ∧ m1.nid = m.nid := by
  cases h with
  | own _ => exact ⟨rfl, rfl⟩
  | bor _ _ => exact ⟨rfl, rfl⟩

/-! ### Vec refinements (9) -/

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
    allocates nothing (the control block is a value, the buffer comes with
    the first push), so the block map is unchanged and has no block for
    either address.  The empty control block stands for the new node. -/
theorem vec_new_refines : Refines vecNewForm vecNewPre vecNewOp vecNewPost := by
  refine ⟨fun P a m s ⟨hx, hs⟩ => ⟨vecNew, _, rfl, .one (.letv hx .new), rfl, ?_, ?_⟩⟩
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

def vecPushForm (a : Operands) : A2.Stmt := .seq (.push a.v a.e) a.rest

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
      ∃ ψ', Sim ψ' m.alloc m.nid r.1 ∧ VRel ψ' r.1 r.2 s.1.c s.1.d (s.1.es ++ [s.2]) ∧
        ∀ i, i ≠ s.1.d → ψ' i = s.1.ψ i) ∨
     (res = .ok (({ m1 with alloc := A2.upd (A2.upd m1.alloc s.1.d false) m1.nid true,
                            nid := m1.nid + 1 } : A2.Mem).set a.v
                  ⟨true, some (.node s.1.t s.1.c m1.nid (s.1.es ++ [s.2]))⟩) a.rest ∧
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
    change. -/
theorem vec_push_refines : Refines vecPushForm vecPushPre vecPushOp vecPushPost := by
  refine ⟨fun P a m s ⟨m1, ht, hv, hc, hd, hs, hr, hdat, hpc, hcd⟩ => ?_⟩
  obtain ⟨hal, hnid⟩ := takeVal_alloc ht
  obtain ⟨h', v', he, hr', _, hbuf, hfr⟩ := push_ok s.2 hs.wf hr
  have hdm : m.alloc s.1.d = true := hal ▸ hd
  have hcm : m.alloc s.1.c = true := hal ▸ hc
  rcases hbuf with ⟨hd', hl, hn', _⟩ | ⟨hd', hn', hl⟩
  · -- in place
    refine ⟨(h', v'), _, he, .more (.seqL (.push ht hv hc hd)) (.one .seqSkip), ⟨m1, ht, Or.inl ⟨rfl, s.1.ψ, ?_, ?_, fun _ _ => rfl⟩⟩, hfr⟩
    · exact ⟨hs.inj, fun i b e => by rw [hl]; exact hs.live i b e, fun b hb => hs.onto b (hl ▸ hb),
        fun i b e => ⟨(hs.low i b e).1, by rw [hn']; exact (hs.low i b e).2⟩, hs.below⟩
    · exact ⟨hr', hd'.trans hdat, hpc, hcd⟩
  · cases hpsi : s.1.ψ s.1.d with
    | none =>
      -- the first buffer
      have hnone : s.1.rv.data = none := hdat.trans hpsi
      rw [hnone] at hl
      refine ⟨(h', v'), _, he, .more (.seqL (.push ht hv hc hd)) (.one .seqSkip),
        ⟨m1, ht, Or.inl ⟨rfl, upd s.1.ψ s.1.d (some s.1.h.nid), hs.allocB hdm hpsi hl hn', ?_, ?_⟩⟩, hfr⟩
      · refine ⟨hr', by simp [upd, hd'], ?_, hcd⟩
        simp only [upd]; rw [ite_eq_right hcd]; exact hpc
      · intro i hi; simp only [upd]; rw [ite_eq_right hi]
    | some b =>
      -- both reallocate
      have hsome : s.1.rv.data = some b := hdat.trans hpsi
      rw [hsome] at hl
      have hstep : A2.Step P m (.push a.v a.e) _ := .pushRealloc ht hv hc hd
      rw [hal, hnid] at hstep
      refine ⟨(h', v'), _, he, .more (.seqL hstep) (.one .seqSkip),
        ⟨m1, ht, Or.inr ⟨by rw [hal, hnid], upd s.1.ψ m.nid (some s.1.h.nid), hs.realloc hpsi hl hn', ?_, ?_⟩⟩, hfr⟩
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

def vecFreeForm (a : Operands) : A2.Stmt := .seq (.free a.v) a.rest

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
      .more (.seqL (.free hv (.node hc hd hrest))) (.one .seqSkip), a', .node hc hd hrest, rfl, hs'⟩

def vecClearForm (a : Operands) : A2.Stmt := .seq (.edit true a.b (.trunc (.lit 0))) a.rest

def vecTruncateForm (a : Operands) : A2.Stmt := .seq (.edit true a.b (.trunc a.i)) a.rest

/-- What a truncation asks: the index's value, the slot whose tree holds
    the node, and that the elements from `n` on can be released. -/
def vecTruncPre (i : A2.Expr) (a : Operands) (m : A2.Mem) (s : VecSt × Nat) : Prop :=
  A2.Eval m i s.2 ∧
  (∃ o T T' a', A2.NodeOf m a.b o T s.1.t s.1.c s.1.d s.1.es ∧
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
  ∃ o T T' a', A2.NodeOf m a.b o T s.1.t s.1.c s.1.d s.1.es ∧
    A2.FreesL m.alloc (s.1.es.drop s.2) a' ∧
    A2.Repl (.node s.1.t s.1.c s.1.d s.1.es) (.node s.1.t s.1.c s.1.d (s.1.es.take s.2)) T T' ∧
    res = .ok (({ m with alloc := a' } : A2.Mem).set o ⟨true, some T'⟩) a.rest ∧
    Sim s.1.ψ a' m.nid r.2 ∧
    (a' s.1.d = true → VRel s.1.ψ r.2 r.1.2.2 s.1.c s.1.d (s.1.es.take s.2))

private theorem vec_trunc_run {P : A2.Prog} {i : A2.Expr} {a : Operands} {m : A2.Mem} {s : VecSt × Nat}
    (hp : vecTruncPre i a m s) :
    ∃ r res, vecTruncOp a s = some r ∧
      Run P m (.seq (.edit true a.b (.trunc i)) a.rest) res ∧ vecTruncPost a m s r res := by
  obtain ⟨he, ⟨o, T, T', a', hno, hfr, hrepl⟩, hs, hr⟩ := hp
  obtain ⟨h', hdv, hs', hc', hz'⟩ := dropVals_freesL hs hfr
  have hrun : Run P m (.seq (.edit true a.b (.trunc i)) a.rest)
      (.ok (({ m with alloc := a' } : A2.Mem).set o ⟨true, some T'⟩) a.rest) :=
    .more (.seqL (.editTrunc he hno hfr hrepl)) (.one .seqSkip)
  by_cases hn : s.2 ≤ s.1.es.length
  · obtain ⟨v', ht, hr1, hd1, hsp⟩ := truncate_ok (n := s.2) hr.1 hn
    refine ⟨((true, s.1.es.drop s.2, v'), h'), _, by simp [vecTruncOp, ht, hdv], hrun,
      by simp [hn], rfl, hsp, o, T, T', a', hno, hfr, hrepl, rfl, hs', fun hd => ?_⟩
    exact vrel_keep ⟨hr1, hd1.trans hr.2.1, hr.2.2⟩ hs' hc' hz' hd
  · have hlen : s.1.rv.len = s.1.es.length := hr.1.1
    have ht : truncate s.1.h s.1.rv s.2 = some (false, [], s.1.rv) := by
      unfold truncate; rw [ite_eq_left (by omega)]
    have hdr : s.1.es.drop s.2 = [] := List.drop_eq_nil_of_le (by omega)
    have htk : s.1.es.take s.2 = s.1.es := List.take_of_length_le (by omega)
    have hdv0 : dropVals s.1.ψ s.1.h [] = some h' := by rw [← hdr]; exact hdv
    refine ⟨((false, [], s.1.rv), h'), _, by simp [vecTruncOp, ht, hdv0], hrun,
      by simp [hn], hdr.symm, List.take_append_drop _ _, o, T, T', a', hno, hfr, hrepl, rfl, hs',
      fun hd => ?_⟩
    rw [htk]
    exact vrel_keep hr hs' hc' hz' hd

/-- `vec_clear__`, against A2's step (AGORA-1072): `vec_truncate__` to 0. -/
theorem vec_clear_refines :
    Refines vecClearForm (fun a m (s : VecSt) => vecTruncPre (.lit 0) a m (s, 0))
      (fun a (s : VecSt) => vecTruncOp a (s, 0)) (fun a m (s : VecSt) => vecTruncPost a m (s, 0)) :=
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

theorem vec_reserve_refines {m : A2.Mem} {h : Heap α} {v : RVec} {es : List α} (n : Nat)
    (ha : Agree2 m h) (hw : h.WF) (hr : Rep h v es) :
    ∃ h' v', reserve h v n = some (h', v') ∧ Rep h' v' es ∧ h'.WF ∧
      v.len + n ≤ v'.cap ∧ v'.len = v.len ∧
      ((v'.data = v.data ∧ Agree2 m h') ∨
       (v.data = none ∧ v'.data = some m.nid ∧
        Agree2 { m with alloc := A2.upd m.alloc m.nid true, nid := m.nid + 1 } h') ∨
       (∃ d, v.data = some d ∧ v'.data = some m.nid ∧
        Agree2 { m with alloc := A2.upd (A2.upd m.alloc d false) m.nid true, nid := m.nid + 1 } h')) := by
  have hlc := hr.2.1
  unfold reserve
  by_cases hc : n > 0 ∧ v.cap - v.len < n
  · rw [ite_eq_left hc]
    obtain ⟨h1, v1, he, hr1, hw1, hroom, hlen, hbuf⟩ := growTo_ok (need := v.len + n) hw hr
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

theorem vec_shrink_to_fit_refines {m : A2.Mem} {h : Heap α} {v : RVec} {es : List α}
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

def sliceLenPre (a : Operands) (m : A2.Mem) (s : ViewSt) : Prop :=
  VRep s.h s.vw s.es ∧ m.st a.x = none ∧
  m.st a.w = some ⟨false, some (.view s.d s.o s.es.length)⟩

def sliceLenOp (_ : Operands) (s : ViewSt) : Option Nat := some s.vw.len

def sliceLenPost (a : Operands) (m : A2.Mem) (_ : ViewSt) (n : Nat) (res : A2.Res) : Prop :=
  res = .ok (m.set a.x ⟨false, some (.int n)⟩) (.scope a.x a.rest)

/-- `slice_len__`, against A2's step (AGORA-1072): the A2 form binds the
    length the model's view holds, for a view that sees as many elements as
    the A2 view is long. -/
theorem slice_len_refines : Refines sliceLenForm sliceLenPre sliceLenOp sliceLenPost := by
  refine ⟨fun P a m s ⟨hr, hx, hs⟩ => ⟨s.vw.len, _, rfl, .one (.letv hx (.expr (.slen hs))), ?_⟩⟩
  show _ = A2.Res.ok (m.set a.x ⟨false, some (.int s.vw.len)⟩) (.scope a.x a.rest)
  rw [hr.1]

/-! ### String refinements (5) -/

/-- `string_from`: allocate a fresh buffer of `n + 1` bytes, copy `n` bytes
    from `(sb, so)`, and seal with a NUL byte at `n`. -/
def stringFrom (h : Heap Nat) (sb so n : Nat) : Option (Heap Nat × RVec) :=
  let (h1, d) := h.alloc (n + 1)
  match copyAt h1 sb so d 0 n with
  | none => none
  | some h2 => (h2.store d n 0).map fun h3 => (h3, ⟨some d, n, n + 1⟩)

theorem string_from_refines {m : A2.Mem} {h : Heap Nat} {src : List Nat} {sb so : Nat}
    (ha : Agree2 m h) (hw : h.WF) (hsb : h.live sb = true)
    (hsz : so + src.length ≤ h.size sb)
    (hsc : ∀ i (hi : i < src.length), h.cell sb (so + i) = some src[i]) :
    ∃ h' v', stringFrom h sb so src.length = some (h', v') ∧ SRep h' v' src ∧ h'.WF ∧
      v'.data = some m.nid ∧
      Agree2 { m with alloc := A2.upd m.alloc m.nid true, nid := m.nid + 1 } h' ∧
      h'.live sb = true ∧ ∀ i (hi : i < src.length), h'.cell sb (so + i) = some src[i] := by
  have hsbn : sb ≠ h.nid := fun e => by
    subst e; rw [hw h.nid (Nat.le_refl _)] at hsb; exact absurd hsb (by simp)
  let h1 := (h.alloc (src.length + 1)).1
  have h1_live_sb : h1.live sb = true := by simp [h1, Heap.alloc, upd, hsbn, hsb]
  have h1_live_d : h1.live h.nid = true := by simp [h1, Heap.alloc, upd]
  have h1_size_sb : h1.size sb = h.size sb := by simp [h1, Heap.alloc, upd, hsbn]
  have h1_size_d : h1.size h.nid = src.length + 1 := by simp [h1, Heap.alloc, upd]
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
  refine ⟨h3, ⟨some h.nid, src.length, src.length + 1⟩, ?_, ?_, ?_, by rw [ha.2], ?_, ?_, ?_⟩
  · unfold stringFrom
    show (match copyAt h1 sb so h.nid 0 src.length with
          | none => none
          | some h2 => (h2.store h.nid src.length 0).map fun h3 => (h3, (⟨some h.nid, src.length, src.length + 1⟩ : RVec))) = _
    rw [hc2]
    simp only [Heap.store, hin, and_self, ↓reduceIte, Option.map_some, h3]
  · refine ⟨⟨rfl, Nat.le_succ _, ?_⟩, Nat.lt_succ_self _, h.nid, rfl, ?_⟩
    · refine ⟨by show h2.live h.nid = true; rw [hlv2]; exact h1_live_d,
              by show h2.size h.nid = src.length + 1; rw [hsz2]; exact h1_size_d, fun i hi => ?_⟩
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
  · intro i hi
    show (upd h2.cell h.nid _) sb (so + i) = some src[i]
    simp only [upd, ite_eq_right hsbn]
    rw [hoth2 sb hsbn, h1_cell_sb, hsc i hi]

/-- `string_data`, against A2's step, **for a node that holds the bytes**
    (`es = bs.map .int`): the A2 form `letv x (.view s) rest` binds a view of
    the buffer over the bytes, and the model's buffer holds them,
    NUL-terminated.

    The row stays `model` (AGORA-1072): A2 does not track a `String`'s bytes.
    The form of `string_from` is `.new .int`, an empty node, and of
    `string_push_str` one push, so the node of a `String` the translation
    made does not hold its bytes and this premise is not met there.  The
    refinement a `String` needs relates the two sides' buffers and no
    lengths; it is not stated yet. -/
theorem string_data_refines {P : A2.Prog} {m : A2.Mem} {h : Heap Nat} {v : RVec} {bs : List Nat}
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
    `string_data_refines`; the row stays `model` for the same reason): the
    A2 form `letv x (.expr (.len s)) rest` binds the length the model's
    control block holds. -/
theorem string_len_refines {P : A2.Prog} {m : A2.Mem} {h : Heap Nat} {v : RVec} {bs : List Nat}
    {x s : A2.Var} {rest : A2.Stmt} {t : A2.Ty} {c d : Nat} {es : List A2.Val}
    (hr : SRep h v bs) (hes : es = bs.map A2.Val.int) (hx : m.st x = none)
    (hv : A2.VecOf m s t c d es) :
    A2.Step P m (.letv x (.expr (.len s)) rest)
      (.ok (m.set x ⟨false, some (.int v.len)⟩) (.scope x rest)) := by
  have hl : v.len = es.length := by rw [hes, List.length_map]; exact hr.1.1
  rw [hl]
  exact .letv hx (.expr (.len hv))

theorem string_push_str_refines {m : A2.Mem} {h : Heap Nat} {v : RVec} {bs src : List Nat}
    {sb so d0 : Nat} (ha : Agree2 m h) (hw : h.WF) (hr : SRep h v bs) (hd0 : v.data = some d0)
    (hsb : h.live sb = true) (hne : v.data ≠ some sb)
    (hsz : so + src.length ≤ h.size sb)
    (hsc : ∀ i (hi : i < src.length), h.cell sb (so + i) = some src[i]) :
    ∃ h' v', pushBytes h v sb so src.length = some (h', v') ∧ SRep h' v' (bs ++ src) ∧ h'.WF ∧
      h'.live sb = true ∧ (∀ i (hi : i < src.length), h'.cell sb (so + i) = some src[i]) ∧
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
      by show v.len + src.length < v.cap; omega, d0, hd0, ?_⟩, ?_, ?_, ?_, Or.inl ⟨hd0, ?_, ?_⟩⟩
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
    · intro i hi; show (upd h1.cell d0 _) sb (so + i) = _; simp only [upd, ite_eq_right hsbd0]
      rw [hoth1 sb hsbd0, hsc i hi]
    · show m.alloc = h1.live; rw [hlv1, ha.1]
    · show m.nid = h1.nid; rw [hn1, ha.2]
  · have hn0 : src.length = 0 ∨ src.length > 0 := by omega
    rcases hn0 with hn0 | hpos
    · have : src = [] := List.eq_nil_of_length_eq_zero hn0
      subst this
      have hin : h.live d0 = true ∧ v.len < h.size d0 := ⟨hld0, by omega⟩
      let h2 : Heap Nat := { h with cell := upd h.cell d0 (upd (h.cell d0) v.len (some 0)) }
      refine ⟨h2, v, ?_, ?_, hw, hsb, fun i hi => by simp at hi, Or.inl ⟨hd0, ha⟩⟩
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
        refine ⟨h3, v3, ?_, ?_, ?_, ?_, ?_, Or.inr ⟨by show v1.data = some m.nid; rw [hd1, ha.2], ?_, ?_⟩⟩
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
        · intro i hi; show (upd h2.cell h.nid _) sb (so + i) = _; simp only [upd, ite_eq_right hsbd]
          rw [hoth2 sb hsbd, hc1sb, hsc i hi]
        · show A2.upd (A2.upd m.alloc d0 false) m.nid true = h2.live
          rw [hlv2, hlv1, hd0, ha.1, ha.2]; rfl
        · show m.nid + 1 = h2.nid
          rw [hn2, hn1, ha.2]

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

theorem string_free_refines {m : A2.Mem} {h : Heap Nat} {v : RVec} {bs : List Nat}
    (ha : Agree2 m h) (hw : h.WF) (hr : SRep h v bs) :
    ∃ d h', v.data = some d ∧ free h v = some h' ∧ h'.WF ∧ free h' v = none ∧
      Agree2 { m with alloc := A2.upd m.alloc d false } h' := by
  obtain ⟨hr0, _, d, hd, _⟩ := hr
  obtain ⟨h', hf, hw', hsome, _⟩ := vec_free_agree ha hw hr0
  obtain ⟨hnone, ha'⟩ := hsome d hd
  exact ⟨d, h', hd, hf, hw', hnone, ha'⟩

/-! ### Channel refinements (6) -/

theorem chan_new_refines {A : Type} {m : A2.Mem} {h : Heap (RcCell (ChState A))} {hs : List Nat}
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

theorem chan_share_refines {A : Type} {m : A2.Mem} {h : Heap (RcCell (ChState A))} {hs : List Nat}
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

theorem chan_send_refines {A : Type} (c : ChState A) (v : A) :
    (c.closed = false → chStep c (.send v) = some ({ c with q := c.q ++ [v] }, .nothing)) ∧
    (c.closed = true → chStep c (.send v) = some (c, .refused v)) :=
  ⟨fun h => by simp [chStep, h], fun h => by simp [chStep, h]⟩

theorem chan_recv_refines {A : Type} (c : ChState A) :
    (∀ x rest, c.q = x :: rest → chStep c .recv = some ({ c with q := rest }, .got x)) ∧
    (c.q = [] → c.closed = true → chStep c .recv = some (c, .nothing)) ∧
    (chStep c .recv = none ↔ c.q = [] ∧ c.closed = false) :=
  recv_steps c

/-- Non-blocking receive (`chan_try_recv__`): returns the front element if
    present, otherwise `.nothing` immediately without waiting. -/
def chTryRecv {A : Type} (c : ChState A) : ChState A × ChOut A :=
  match c.q with
  | x :: rest => ({ c with q := rest }, .got x)
  | [] => (c, .nothing)

theorem chan_try_recv_refines {A : Type} (c : ChState A) :
    (∀ x rest, c.q = x :: rest → chTryRecv c = ({ c with q := rest }, .got x)) ∧
    (c.q = [] → chTryRecv c = (c, .nothing)) :=
  ⟨fun x rest h => by simp [chTryRecv, h], fun h => by simp [chTryRecv, h]⟩

theorem chan_close_refines {A : Type} (c : ChState A) :
    chStep c .close = some ({ c with closed := true }, .nothing) := by
  simp [chStep]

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
  -- Vec (7 proved; `vec_reserve__` and `vec_shrink_to_fit__` are model)
  ⟨"vec_new__", true, "(.letv x (.new T) rest)", "B.vec_new_refines", .proved,
    "stdlib/core/vec.nu: empty RVec (data=none, len=0, cap=0)", .proved (.of vec_new_refines)⟩,
  ⟨"vec_push__", true, "(.seq (.push v e) rest)", "B.vec_push_refines", .proved,
    "stdlib/core/vec.nu: push in place, first buffer, or realloc", .proved (.of vec_push_refines)⟩,
  ⟨"vec_len__", true, "(.letv x (.expr (.len v)) rest)", "B.vec_len_refines", .proved,
    "stdlib/core/vec.nu: reads live length, heap unchanged", .proved (.of vec_len_refines)⟩,
  ⟨"vec_at__", true, "(.letv x (.at v i) rest)", "B.vec_at_refines", .proved,
    "stdlib/core/vec.nu: live in-bounds element read, heap unchanged", .proved (.of vec_at_refines)⟩,
  ⟨"vec_free__", true, "(.seq (.free v) rest)", "B.vec_free_refines", .proved,
    "stdlib/core/vec.nu: frees buffer once; double free refused", .proved (.of vec_free_refines)⟩,
  ⟨"vec_clear__", true, "(.seq (.edit true b (.trunc (.lit 0))) rest)", "B.vec_clear_refines", .proved,
    "stdlib/core/vec.nu: truncate to 0, drops elements once", .proved (.of vec_clear_refines)⟩,
  ⟨"vec_truncate__", true, "(.seq (.edit true b (.trunc i)) rest)", "B.vec_truncate_refines", .proved,
    "stdlib/core/vec.nu: truncate to n, drops tail once", .proved (.of vec_truncate_refines)⟩,
  ⟨"vec_reserve__", true, "(.seq (.letv b (.borrow v) (.letv k (.expr (.len b)) (.seq (.edit true b (.push c)) (.edit true b (.trunc (.var k)))))) rest)", "B.vec_reserve_refines", .model,
    "stdlib/core/vec.nu: keeps buffer, allocates from empty, or reallocates to len+n", .model⟩,
  ⟨"vec_shrink_to_fit__", true, "(.seq (.letv b (.borrow v) (.letv k (.expr (.len b)) (.seq (.edit true b (.push c)) (.edit true b (.trunc (.var k)))))) rest)", "B.vec_shrink_to_fit_refines", .model,
    "stdlib/core/vec.nu: keeps, frees (if empty), or reallocates to len", .model⟩,
  -- Slice (2 proved)
  ⟨"slice_from_vec__", true, "(.letv x (.view v) rest)", "B.slice_from_vec_refines", .proved,
    "stdlib/core/slice.nu: borrowed VView over live Vec buffer", .proved (.of slice_from_vec_refines)⟩,
  ⟨"slice_len__", true, "(.letv x (.expr (.slen w)) rest)", "B.slice_len_refines", .proved,
    "stdlib/core/slice.nu: reads live view length, heap unchanged", .proved (.of slice_len_refines)⟩,
  -- String (5 model)
  ⟨"string_from", false, "(.letv x (.new .int) rest)", "B.string_from_refines", .model,
    "stdlib/core/string.nu: allocates fresh NUL-terminated copy; source intact", .model⟩,
  ⟨"string_data", false, "(.letv x (.view s) rest)", "B.string_data_refines", .model,
    "stdlib/core/string.nu: live NUL-terminated byte view, heap unchanged", .model⟩,
  ⟨"string_len", false, "(.letv x (.expr (.len s)) rest)", "B.string_len_refines", .model,
    "stdlib/core/string.nu: reads live length, heap unchanged", .model⟩,
  ⟨"string_push_str", false, "(.seq (.edit true b (.push c)) rest)", "B.string_push_str_refines", .model,
    "stdlib/core/string.nu: appends distinct source bytes, preserves NUL, at most one realloc", .model⟩,
  ⟨"string_free", false, "(.seq (.free s) rest)", "B.string_free_refines", .model,
    "stdlib/core/string.nu: frees buffer once; double free refused", .model⟩,
  -- Channel (6 model)
  ⟨"chan_new__", true, "(.letv x (.lockNew (.prod (.vec T) .int) p) rest)", "B.chan_new_refines", .model,
    "stdlib/std/channel.nu + rcbox: fresh empty open channel, refcount=1", .model⟩,
  ⟨"Channel_share__", true, "(.letv x (.lockClone c) rest)", "B.chan_share_refines", .model,
    "stdlib/std/channel.nu + rcbox: increments refcount on live handle", .model⟩,
  ⟨"chan_send__", true, "(.letv x (.chanSend c v) rest)", "B.chan_send_refines", .model,
    "stdlib/std/channel.nu: moves value in if open, returns if closed (B.conservation)", .model⟩,
  ⟨"chan_recv__", true, "(.letv x (.chanRecv true c) rest)", "B.chan_recv_refines", .model,
    "stdlib/std/channel.nu: pops front or .nothing when closed+empty (B.recv_steps)", .model⟩,
  ⟨"chan_try_recv__", true, "(.letv x (.chanRecv false c) rest)", "B.chan_try_recv_refines", .model,
    "stdlib/std/channel.nu: non-blocking receive, pops front or .nothing", .model⟩,
  ⟨"chan_close__", true, "(.letv x (.chanClose c) rest)", "B.chan_close_refines", .model,
    "stdlib/std/channel.nu: marks channel closed, preserves queued values", .model⟩,
  -- Runtime & OS primitives (24 assumed)
  ⟨"thread_spawn_owned", false, "(.letcall _ @W@ [c] rest)", "—", .assumed,
    "C runtime / OS thread spawn (stdlib/runtime.c)", .assumed⟩,
  ⟨"thread_join", false, "(.letv _ (.expr (.var h)) (.letv x (.expr .any) rest))", "—", .assumed,
    "C runtime / OS thread join (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_println", false, "(.letv _ (.expr (.var/.len/.slen a)) rest)", "—", .assumed,
    "C runtime read-only stdout write (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_println_int", false, "(.letv _ (.expr a) rest)", "—", .assumed,
    "C runtime scalar stdout write (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_str_cat", false, "(.letv x (.new .int) rest) [reads both args]", "—", .assumed,
    "C runtime fresh string concatenation (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_str_len", false, "(.letv x (.expr (.slen/.len a)) rest)", "—", .assumed,
    "C runtime read-only strlen (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_print", false, "(.letv _ (.expr (.var/.len/.slen a)) rest)", "—", .assumed,
    "C runtime read-only stdout write (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_print_int", false, "(.letv _ (.expr a) rest)", "—", .assumed,
    "C runtime scalar stdout write (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_eprint", false, "(.letv _ (.expr (.var/.len/.slen a)) rest)", "—", .assumed,
    "C runtime read-only stderr write (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_eprintln", false, "(.letv _ (.expr (.var/.len/.slen a)) rest)", "—", .assumed,
    "C runtime read-only stderr write (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_eprint_int", false, "(.letv _ (.expr a) rest)", "—", .assumed,
    "C runtime scalar stderr write (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_eprintln_int", false, "(.letv _ (.expr a) rest)", "—", .assumed,
    "C runtime scalar stderr write (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_free_count", false, "(.letv x (.expr .any) rest)", "—", .assumed,
    "C runtime counter read (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_alloc_count", false, "(.letv x (.expr .any) rest)", "—", .assumed,
    "C runtime counter read (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_str_eq", false, "(.letv x (.expr .any) rest) [reads both args]", "—", .assumed,
    "stdlib/core/string.nu over libc strcmp: read-only string compare", .assumed⟩,
  ⟨"nurl_str_cmp", false, "(.letv x (.expr .any) rest) [reads both args]", "—", .assumed,
    "stdlib/core/string.nu over libc strcmp: read-only string compare", .assumed⟩,
  ⟨"nurl_str_starts", false, "(.letv x (.expr .any) rest) [reads both args]", "—", .assumed,
    "stdlib/core/string.nu over libc strncmp: read-only prefix check", .assumed⟩,
  ⟨"nurl_str_ends", false, "(.letv x (.expr .any) rest) [reads both args]", "—", .assumed,
    "stdlib/core/string.nu over libc strlen/strcmp: read-only suffix check", .assumed⟩,
  ⟨"nurl_str_find", false, "(.letv x (.expr .any) rest) [reads both args]", "—", .assumed,
    "stdlib/core/string.nu over libc strstr: read-only substring search", .assumed⟩,
  ⟨"nurl_str_to_int", false, "(.letv x (.expr .any) rest) [reads its arg]", "—", .assumed,
    "stdlib/core/string.nu over libc atoll: read-only integer parse; premise: the target's atoll returns for every NUL-terminated text (ISO C leaves a value out of range undefined; glibc, musl and the Windows CRT saturate, the unikernel's nolibc wraps)", .assumed⟩,
  ⟨"nurl_str_int", false, "(.letv x (.new .int) rest) [reads its number]", "—", .assumed,
    "C runtime fresh decimal text of a number (stdlib/runtime.c)", .assumed⟩,
  ⟨"nurl_str_cat3", false, "(.letv x (.new .int) rest) [reads its three args]", "—", .assumed,
    "stdlib/core/string.nu over the C runtime: fresh string concatenation", .assumed⟩,
  ⟨"nurl_str_cat4", false, "(.letv x (.new .int) rest) [reads its four args]", "—", .assumed,
    "stdlib/core/string.nu over the C runtime: fresh string concatenation", .assumed⟩,
  ⟨"nurl_strdup", false, "(.letv x (.new .int) rest) [reads its arg]", "—", .assumed,
    "C runtime fresh copy of a NUL-terminated text (stdlib/runtime.c)", .assumed⟩
]

end B

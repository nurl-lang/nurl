module

public import A2.Syntax
public import A2.Semantics
public import B.Vec
public import B.String
public import B.Rc
public import B.Channel

@[expose] public section

/-!
# B10: Library-boundary summary refinements (AGORA-1014 / certify M3)

Every standard-library function that `nurl-cert`'s translator (`tolean.nu`)
and kernel elaborator (`C.Elab`) turn into an A2/A3 construct — or classify
as a read-only runtime call in conditional stubs — is a trust boundary of a
certificate.

This file:
1. Lifts Phase B's heap-agreement predicate (`B.Agree` for `A1.Mem`) to
   `A2.Mem` (`B.Agree2`), since `A2.Mem` tracks the same allocation liveness
   map (`alloc : Nat → Bool`) and fresh-id counter (`nid : Nat`).
2. States and proves a theorem about the Phase B operational model
   (`B.Vec`, `B.String`, `B.Rc`, `B.Channel`) of each of the 22 modeled
   standard-library operations.  What the theorems say differs, and a row's
   status says which (AGORA-1072):
   * six relate the B operation to the A2 step of the row's form, over
     `A2.Step`: `vec_clear_refines`, `vec_truncate_refines`, and four
     operations on a `Vec` or a view of one that read and change no memory
     (`vec_len_refines`, `vec_at_refines`, `slice_from_vec_refines`,
     `slice_len_refines`).  These rows are `proved`, and `formal/Check.lean`
     checks that a `proved` row's theorem names `A2.Step`;
   * `string_data_refines` and `string_len_refines` are over `A2.Step` too,
     for a node that holds the string's bytes.  A2 does not track a
     `String`'s bytes (`string_from`'s form is an empty node), so that
     premise is not met by what the translation makes, and the rows stay
     `model`;
   * eight say the B operation keeps the allocation map and the next id in
     step with an A2 store someone supplies (`Agree2`), with no A2 step in
     the statement; and the four channel theorems after `chan_new__` and
     `Channel_share__` are facts about B's own step function.  Nothing in
     them says the A2 form of the row steps to that store.  (The operations
     that allocate need more than `Agree2`: A2 gives a `Vec` its buffer
     address at `new`, the runtime allocates the buffer at the first push,
     so the two sides' addresses are related by a renaming, not equal.)
     These, with the two string rows, are the sixteen `model` rows: a model of the code is there, its refinement to the
     row's A2/A3 form is not stated yet, and a certificate that uses one
     lists it in its claims' premises.
   The operations:
   * Vec (9): `vec_new__`, `vec_push__`, `vec_len__`, `vec_at__`,
     `vec_free__`, `vec_clear__`, `vec_truncate__`, `vec_reserve__`,
     `vec_shrink_to_fit__`;
   * Slice (2): `slice_from_vec__`, `slice_len__`;
   * String (5): `string_from`, `string_data`, `string_len`,
     `string_push_str`, `string_free`;
   * Channel (6): `chan_new__`, `Channel_share__`, `chan_send__`,
     `chan_recv__`, `chan_try_recv__`, `chan_close__`.
3. Publishes the machine-readable `B.summaryTable` covering every intrinsic
   and read-only runtime summary in `C.Elab` (6 `proved`, 16 `model`,
   18 `assumed`).
   `formal/Check.lean` proves by kernel reduction that every entry in
   `C.Elab.intrinsicExact`, `C.Elab.intrinsicPrefix`, and
   `C.Elab.stubExtraNonThru` has a row in `B.summaryTable`, so adding a new
   trusted library summary without a row fails `formal/check.sh`.
-/

namespace B

open A1 (upd)

/-- The Phase B provenance heap agrees with A2's memory on allocation
    liveness and the next fresh block id. -/
def Agree2 (m : A2.Mem) (h : Heap α) : Prop :=
  m.alloc = h.live ∧ m.nid = h.nid

private theorem upd_eq_a2 {α : Type} (f : Nat → α) (k : Nat) (v : α) :
    A1.upd f k v = A2.upd f k v := rfl

/-! ### Vec refinements (9) -/

/-- `vec_new__`: an empty `RVec` (`data = none, len = 0, cap = 0`), matching
    `stdlib/core/vec.nu`. -/
def vecNew : RVec := ⟨none, 0, 0⟩

theorem vec_new_refines {m : A2.Mem} {h : Heap α}
    (ha : Agree2 m h) (hw : h.WF) :
    Rep h vecNew ([] : List α) ∧ h.WF ∧ Agree2 m h :=
  ⟨⟨rfl, Nat.le_refl 0, by simp [vecNew]⟩, hw, ha⟩

theorem vec_push_refines {m : A2.Mem} {h : Heap α} {v : RVec} {es : List α} {d : Nat} (x : α)
    (ha : Agree2 m h) (hw : h.WF) (hr : Rep h v es) (hd : v.data = some d) :
    ∃ h' v', push h v x = some (h', v') ∧ Rep h' v' (es ++ [x]) ∧ h'.WF ∧
      ((v'.data = some d ∧ Agree2 m h') ∨
       (v'.data = some m.nid ∧
        Agree2 { m with alloc := A2.upd (A2.upd m.alloc d false) m.nid true, nid := m.nid + 1 } h')) := by
  obtain ⟨h', v', he, hr', hw', hbuf, _⟩ := push_ok x hw hr
  refine ⟨h', v', he, hr', hw', ?_⟩
  obtain ⟨hal, hn⟩ := ha
  rcases hbuf with ⟨hd', hl, hn', _⟩ | ⟨hd', hn', hl⟩
  · exact Or.inl ⟨hd' ▸ hd, ⟨hal.trans hl.symm, hn.trans hn'.symm⟩⟩
  · rw [hd] at hl
    refine Or.inr ⟨by rw [hd', hn], ?_, ?_⟩
    · show A2.upd (A2.upd m.alloc d false) m.nid true = h'.live
      rw [hl, hal, hn]; rfl
    · show m.nid + 1 = h'.nid
      rw [hn', hn]

theorem vec_push_empty_refines {m : A2.Mem} {h : Heap α} {v : RVec} {es : List α} (x : α)
    (ha : Agree2 m h) (hw : h.WF) (hr : Rep h v es) (hd : v.data = none) :
    ∃ h' v', push h v x = some (h', v') ∧ Rep h' v' (es ++ [x]) ∧ h'.WF ∧
      v'.data = some m.nid ∧
      Agree2 { m with alloc := A2.upd m.alloc m.nid true, nid := m.nid + 1 } h' := by
  obtain ⟨h', v', he, hr', hw', hbuf, _⟩ := push_ok x hw hr
  obtain ⟨hal, hn⟩ := ha
  rcases hbuf with ⟨hd', _, _, _⟩ | ⟨hd', hn', hl⟩
  · have hnone : v'.data = none := hd'.trans hd
    have h0 := rep_none hr' hnone
    have hle := hr'.2.1
    have hlen := hr'.1
    simp at hlen
    omega
  · rw [hd] at hl
    refine ⟨h', v', he, hr', hw', by rw [hd', hn], ?_, ?_⟩
    · show A2.upd m.alloc m.nid true = h'.live
      rw [hl, hal, hn]; rfl
    · show m.nid + 1 = h'.nid
      rw [hn', hn]

/-- `vec_len__`, against A2's step (AGORA-1072): the A2 form of the row,
    `letv x (.expr (.len v)) rest`, steps to the binding of the length the
    model's control block holds, and neither side changes memory. -/
theorem vec_len_refines {P : A2.Prog} {m : A2.Mem} {h : Heap A2.Val} {rv : RVec} {x v : A2.Var}
    {rest : A2.Stmt} {t : A2.Ty} {c d : Nat} {es : List A2.Val}
    (hr : Rep h rv es) (hx : m.st x = none) (hv : A2.VecOf m v t c d es) :
    A2.Step P m (.letv x (.expr (.len v)) rest)
      (.ok (m.set x ⟨false, some (.int rv.len)⟩) (.scope x rest)) := by
  rw [hr.1]
  exact .letv hx (.expr (.len hv))

/-- `vec_at__`, against A2's step (AGORA-1072): in bounds, the model's `get`
    loads the element the A2 form `letv x (.at v i) rest` binds (lent, as
    A2 lends an element); out of bounds the model answers none and the A2
    form panics.  Neither side changes memory. -/
theorem vec_at_refines {P : A2.Prog} {m : A2.Mem} {h : Heap A2.Val} {rv : RVec} {x v : A2.Var}
    {i : A2.Expr} {rest : A2.Stmt} {t : A2.Ty} {c d n : Nat} {es : List A2.Val}
    (hr : Rep h rv es) (hx : m.st x = none) (hv : A2.VecOf m v t c d es) (he : A2.Eval m i n) :
    (∀ hn : n < es.length, get h rv n = some (some es[n]) ∧
      A2.Step P m (.letv x (.at v i) rest)
        (.ok (m.set x ⟨false, some (A2.lendOf es[n])⟩) (.scope x rest))) ∧
    (es.length ≤ n → get h rv n = some none ∧ A2.Step P m (.letv x (.at v i) rest) (.panic m)) := by
  have hg := get_ok hr n
  refine ⟨fun hn => ⟨?_, .letv hx (.at hn hv he)⟩, fun hn => ⟨?_, .letvP (.atOOB hv he hn)⟩⟩
  · rw [hg, List.getElem?_eq_getElem hn]
  · rw [hg, List.getElem?_eq_none hn]

theorem vec_free_refines {m : A2.Mem} {h : Heap α} {v : RVec} {es : List α}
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

mutual
/-- Phase B element-drop pass over a heap: releases every allocation owned by
    a value (or list of values), mirroring `A2.Frees` / `A2.FreesL`. Used to
    drop the tail `es.drop n` handed back by `B.truncate`. -/
def dropVal (h : Heap A2.Val) : A2.Val → Option (Heap A2.Val)
  | .int _ | .view _ _ _ | .arc _ _ | .lk _ | .cell _ | .href _ => some h
  | .node _ c d es =>
    match h.free c with
    | none => none
    | some h1 =>
      match h1.free d with
      | none => none
      | some h2 => dropVals h2 es
  | .pair v w => (dropVal h v).bind fun h1 => dropVal h1 w
  | .inl v => dropVal h v
  | .inr v => dropVal h v
  | .pkg _ _ _ v _ => dropVal h v

def dropVals (h : Heap A2.Val) : List A2.Val → Option (Heap A2.Val)
  | [] => some h
  | e :: rest => (dropVal h e).bind fun h1 => dropVals h1 rest
end

mutual
private theorem dropVal_frees {h : Heap A2.Val} {e : A2.Val} {a' : Nat → Bool}
    (hfr : A2.Frees h.live e a') :
    ∃ h', dropVal h e = some h' ∧ h'.live = a' ∧ h'.nid = h.nid := by
  cases hfr with
  | int | view | arc | lk | cell => exact ⟨h, rfl, rfl, rfl⟩
  | @node _ _ t c d es hc hd hrest =>
    let h1 : Heap A2.Val := { h with live := upd h.live c false }
    let h2 : Heap A2.Val := { h1 with live := upd h1.live d false }
    have hfc : h.free c = some h1 := by simp [Heap.free, hc, h1]
    have hfd : h1.free d = some h2 := by
      have hd1 : h1.live d = true := hd
      simp [Heap.free, hd1, h2]
    obtain ⟨h', hdv, hlv, hnid⟩ := dropVals_freesL (h := h2) hrest
    exact ⟨h', by simp [dropVal, hfc, hfd, hdv], hlv, hnid⟩
  | @pair _ a1 _ v w hv hw =>
    obtain ⟨h1, hd1, hl1, hn1⟩ := dropVal_frees (h := h) hv
    subst hl1
    obtain ⟨h2, hd2, hl2, hn2⟩ := dropVal_frees (h := h1) hw
    exact ⟨h2, by simp [dropVal, hd1, hd2], hl2, hn2.trans hn1⟩
  | @inl _ _ v hv =>
    obtain ⟨h1, hd1, hl1, hn1⟩ := dropVal_frees (h := h) hv
    exact ⟨h1, by simp [dropVal, hd1], hl1, hn1⟩
  | @inr _ _ v hv =>
    obtain ⟨h1, hd1, hl1, hn1⟩ := dropVal_frees (h := h) hv
    exact ⟨h1, by simp [dropVal, hd1], hl1, hn1⟩
  | @pkg _ _ _ _ _ v _ hv =>
    obtain ⟨h1, hd1, hl1, hn1⟩ := dropVal_frees (h := h) hv
    exact ⟨h1, by simp [dropVal, hd1], hl1, hn1⟩

private theorem dropVals_freesL {h : Heap A2.Val} {ds : List A2.Val} {a' : Nat → Bool}
    (hfr : A2.FreesL h.live ds a') :
    ∃ h', dropVals h ds = some h' ∧ h'.live = a' ∧ h'.nid = h.nid := by
  cases hfr with
  | nil => exact ⟨h, rfl, rfl, rfl⟩
  | @cons _ a1 _ e rest hf hrest =>
    obtain ⟨h1, hd1, hl1, hn1⟩ := dropVal_frees (h := h) hf
    subst hl1
    obtain ⟨h2, hd2, hl2, hn2⟩ := dropVals_freesL (h := h1) hrest
    exact ⟨h2, by simp [dropVals, hd1, hd2], hl2, hn2.trans hn1⟩
end

theorem vec_clear_refines {P : A2.Prog} {m : A2.Mem} {h : Heap A2.Val} {v : RVec} {es : List A2.Val}
    {b : Bool} {x o : A2.Var} {T T' : A2.Val} {t : A2.Ty} {c d : Nat} {a' : Nat → Bool}
    (ha : Agree2 m h) (hr : Rep h v es)
    (hno : A2.NodeOf m x o T t c d es)
    (hfr : A2.FreesL m.alloc es a')
    (hrepl : A2.Repl (.node t c d es) (.node t c d []) T T') :
    ∃ v' h', truncate h v 0 = some (true, es, v') ∧ Rep h v' [] ∧ v'.data = v.data ∧
      dropVals h es = some h' ∧
      A2.Step P m (.edit b x (.trunc (.lit 0)))
        (.ok ({ m with alloc := a' }.set o ⟨true, some T'⟩) .skip) ∧
      Agree2 ({ m with alloc := a' }.set o ⟨true, some T'⟩) h' := by
  obtain ⟨v', ht, hr', hd, _⟩ := truncate_ok (n := 0) hr (Nat.zero_le _)
  have hfr' : A2.FreesL h.live es a' := ha.1 ▸ hfr
  obtain ⟨h', hdv, hlv, hnid⟩ := dropVals_freesL hfr'
  refine ⟨v', h', by simpa using ht, by simpa using hr', hd, hdv,
    A2.Step.editTrunc A2.Eval.lit hno (by simpa using hfr) (by simpa using hrepl),
    ⟨hlv.symm, ha.2.trans hnid.symm⟩⟩

theorem vec_truncate_refines {P : A2.Prog} {m : A2.Mem} {h : Heap A2.Val} {v : RVec} {es : List A2.Val}
    {b : Bool} {x o : A2.Var} {i : A2.Expr} {n : Nat} {T T' : A2.Val} {t : A2.Ty} {c d : Nat}
    {a' : Nat → Bool}
    (ha : Agree2 m h) (hr : Rep h v es) (hn : n ≤ es.length)
    (he : A2.Eval m i n)
    (hno : A2.NodeOf m x o T t c d es)
    (hfr : A2.FreesL m.alloc (es.drop n) a')
    (hrepl : A2.Repl (.node t c d es) (.node t c d (es.take n)) T T') :
    ∃ v' h', truncate h v n = some (true, es.drop n, v') ∧ Rep h v' (es.take n) ∧
      v'.data = v.data ∧ es.take n ++ es.drop n = es ∧
      dropVals h (es.drop n) = some h' ∧
      A2.Step P m (.edit b x (.trunc i))
        (.ok ({ m with alloc := a' }.set o ⟨true, some T'⟩) .skip) ∧
      Agree2 ({ m with alloc := a' }.set o ⟨true, some T'⟩) h' := by
  obtain ⟨v', ht, hr', hd, hsp⟩ := truncate_ok (n := n) hr hn
  have hfr' : A2.FreesL h.live (es.drop n) a' := ha.1 ▸ hfr
  obtain ⟨h', hdv, hlv, hnid⟩ := dropVals_freesL hfr'
  exact ⟨v', h', ht, hr', hd, hsp, hdv, A2.Step.editTrunc he hno hfr hrepl,
    ⟨hlv.symm, ha.2.trans hnid.symm⟩⟩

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

/-- `slice_from_vec__`, against A2's step (AGORA-1072): the A2 form
    `letv x (.view v) rest` binds a view of the node's buffer over all its
    elements; the model's view is that buffer's when the `Vec` has one (its
    block is the node's buffer address `d`), and none for an empty `Vec`
    with no buffer, where the A2 view has length 0. -/
theorem slice_from_vec_refines {P : A2.Prog} {m : A2.Mem} {h : Heap A2.Val} {rv : RVec} {x v : A2.Var}
    {rest : A2.Stmt} {t : A2.Ty} {c d : Nat} {es : List A2.Val}
    (hr : Rep h rv es) (hb : ∀ b, rv.data = some b → b = d) (hx : m.st x = none)
    (hv : A2.VecOf m v t c d es) :
    ((rv.data = none ∧ sliceFromVec rv = none ∧ es = []) ∨
     (sliceFromVec rv = some ⟨d, 0, rv.len⟩ ∧ VRep h ⟨d, 0, rv.len⟩ es)) ∧
    A2.Step P m (.letv x (.view v) rest)
      (.ok (m.set x ⟨false, some (.view d 0 rv.len)⟩) (.scope x rest)) := by
  refine ⟨?_, by rw [hr.1]; exact .letv hx (.view hv)⟩
  cases hd : rv.data with
  | none =>
    have h0 := rep_none hr hd
    have hlc := hr.2.1
    have hl := hr.1
    exact Or.inl ⟨rfl, by simp [sliceFromVec, hd], List.eq_nil_of_length_eq_zero (by omega)⟩
  | some b =>
    obtain rfl := hb b hd
    obtain ⟨hld, hsz, hcell⟩ := rep_some hr hd
    have hlc := hr.2.1
    exact Or.inr ⟨by simp [sliceFromVec, hd],
      ⟨hr.1, hld, by show 0 + rv.len ≤ h.size b; omega, fun i hi => by
        show h.cell b (0 + i) = some es[i]; rw [Nat.zero_add]; exact hcell i hi⟩⟩

/-- `slice_len__`, against A2's step (AGORA-1072): the A2 form
    `letv x (.expr (.slen s)) rest` binds the length the model's view holds,
    for a view that sees as many elements as the A2 view is long. -/
theorem slice_len_refines {P : A2.Prog} {m : A2.Mem} {h : Heap A2.Val} {w : VView} {x s : A2.Var}
    {rest : A2.Stmt} {d o : Nat} {es : List A2.Val}
    (hr : VRep h w es) (hx : m.st x = none)
    (hs : m.st s = some ⟨false, some (.view d o es.length)⟩) :
    A2.Step P m (.letv x (.expr (.slen s)) rest)
      (.ok (m.set x ⟨false, some (.int w.len)⟩) (.scope x rest)) := by
  rw [hr.1]
  exact .letv hx (.expr (.slen hs))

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

theorem string_free_refines {m : A2.Mem} {h : Heap Nat} {v : RVec} {bs : List Nat}
    (ha : Agree2 m h) (hw : h.WF) (hr : SRep h v bs) :
    ∃ d h', v.data = some d ∧ free h v = some h' ∧ h'.WF ∧ free h' v = none ∧
      Agree2 { m with alloc := A2.upd m.alloc d false } h' := by
  obtain ⟨hr0, _, d, hd, _⟩ := hr
  obtain ⟨h', hf, hw', hsome, _⟩ := vec_free_refines ha hw hr0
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

structure SummaryRow where
  name : String
  isPrefix : Bool
  a2Form : String
  theoremName : String
  status : SummaryStatus
  note : String
  deriving DecidableEq, Repr

/-- Every standard-library function that `tolean.nu` / `C.Elab` translates as
    an A2/A3 construct or classifies as a read-only runtime call in stubs. -/
def summaryTable : List SummaryRow := [
  -- Vec (4 proved: `vec_len__`, `vec_at__`, `vec_clear__`, `vec_truncate__`; 5 model)
  ⟨"vec_new__", true, "(.letv x (.new T) rest)", "B.vec_new_refines", .model,
    "stdlib/core/vec.nu: empty RVec (data=none, len=0, cap=0)"⟩,
  ⟨"vec_push__", true, "(.seq (.push v e) rest)", "B.vec_push_refines", .model,
    "stdlib/core/vec.nu: push or realloc; B.vec_push_empty_refines for initial alloc"⟩,
  ⟨"vec_len__", true, "(.letv x (.expr (.len v)) rest)", "B.vec_len_refines", .proved,
    "stdlib/core/vec.nu: reads live length, heap unchanged"⟩,
  ⟨"vec_at__", true, "(.letv x (.at v i) rest)", "B.vec_at_refines", .proved,
    "stdlib/core/vec.nu: live in-bounds element read, heap unchanged"⟩,
  ⟨"vec_free__", true, "(.seq (.free v) rest)", "B.vec_free_refines", .model,
    "stdlib/core/vec.nu: frees buffer once; double free refused"⟩,
  ⟨"vec_clear__", true, "(.seq (.edit true b (.trunc (.lit 0))) rest)", "B.vec_clear_refines", .proved,
    "stdlib/core/vec.nu: truncate to 0, drops elements once"⟩,
  ⟨"vec_truncate__", true, "(.seq (.edit true b (.trunc i)) rest)", "B.vec_truncate_refines", .proved,
    "stdlib/core/vec.nu: truncate to n, drops tail once"⟩,
  ⟨"vec_reserve__", true, "(.seq (.letv b (.borrow v) (.letv k (.expr (.len b)) (.seq (.edit true b (.push c)) (.edit true b (.trunc (.var k)))))) rest)", "B.vec_reserve_refines", .model,
    "stdlib/core/vec.nu: keeps buffer, allocates from empty, or reallocates to len+n"⟩,
  ⟨"vec_shrink_to_fit__", true, "(.seq (.letv b (.borrow v) (.letv k (.expr (.len b)) (.seq (.edit true b (.push c)) (.edit true b (.trunc (.var k)))))) rest)", "B.vec_shrink_to_fit_refines", .model,
    "stdlib/core/vec.nu: keeps, frees (if empty), or reallocates to len"⟩,
  -- Slice (2 proved)
  ⟨"slice_from_vec__", true, "(.letv x (.view v) rest)", "B.slice_from_vec_refines", .proved,
    "stdlib/core/slice.nu: borrowed VView over live Vec buffer"⟩,
  ⟨"slice_len__", true, "(.letv x (.expr (.slen w)) rest)", "B.slice_len_refines", .proved,
    "stdlib/core/slice.nu: reads live view length, heap unchanged"⟩,
  -- String (5 model)
  ⟨"string_from", false, "(.letv x (.new .int) rest)", "B.string_from_refines", .model,
    "stdlib/core/string.nu: allocates fresh NUL-terminated copy; source intact"⟩,
  ⟨"string_data", false, "(.letv x (.view s) rest)", "B.string_data_refines", .model,
    "stdlib/core/string.nu: live NUL-terminated byte view, heap unchanged"⟩,
  ⟨"string_len", false, "(.letv x (.expr (.len s)) rest)", "B.string_len_refines", .model,
    "stdlib/core/string.nu: reads live length, heap unchanged"⟩,
  ⟨"string_push_str", false, "(.seq (.edit true b (.push c)) rest)", "B.string_push_str_refines", .model,
    "stdlib/core/string.nu: appends distinct source bytes, preserves NUL, at most one realloc"⟩,
  ⟨"string_free", false, "(.seq (.free s) rest)", "B.string_free_refines", .model,
    "stdlib/core/string.nu: frees buffer once; double free refused"⟩,
  -- Channel (6 model)
  ⟨"chan_new__", true, "(.letv x (.lockNew (.prod (.vec T) .int) p) rest)", "B.chan_new_refines", .model,
    "stdlib/std/channel.nu + rcbox: fresh empty open channel, refcount=1"⟩,
  ⟨"Channel_share__", true, "(.letv x (.lockClone c) rest)", "B.chan_share_refines", .model,
    "stdlib/std/channel.nu + rcbox: increments refcount on live handle"⟩,
  ⟨"chan_send__", true, "(.letv x (.chanSend c v) rest)", "B.chan_send_refines", .model,
    "stdlib/std/channel.nu: moves value in if open, returns if closed (B.conservation)"⟩,
  ⟨"chan_recv__", true, "(.letv x (.chanRecv true c) rest)", "B.chan_recv_refines", .model,
    "stdlib/std/channel.nu: pops front or .nothing when closed+empty (B.recv_steps)"⟩,
  ⟨"chan_try_recv__", true, "(.letv x (.chanRecv false c) rest)", "B.chan_try_recv_refines", .model,
    "stdlib/std/channel.nu: non-blocking receive, pops front or .nothing"⟩,
  ⟨"chan_close__", true, "(.letv x (.chanClose c) rest)", "B.chan_close_refines", .model,
    "stdlib/std/channel.nu: marks channel closed, preserves queued values"⟩,
  -- Runtime & OS primitives (18 assumed)
  ⟨"thread_spawn_owned", false, "(.letcall _ @W@ [c] rest)", "—", .assumed,
    "C runtime / OS thread spawn (stdlib/runtime.c)"⟩,
  ⟨"thread_join", false, "(.letv _ (.expr (.var h)) (.letv x (.expr .any) rest))", "—", .assumed,
    "C runtime / OS thread join (stdlib/runtime.c)"⟩,
  ⟨"nurl_println", false, "(.letv _ (.expr (.var/.len/.slen a)) rest)", "—", .assumed,
    "C runtime read-only stdout write (stdlib/runtime.c)"⟩,
  ⟨"nurl_println_int", false, "(.letv _ (.expr a) rest)", "—", .assumed,
    "C runtime scalar stdout write (stdlib/runtime.c)"⟩,
  ⟨"nurl_str_cat", false, "(.letv x (.new .int) rest) [reads both args]", "—", .assumed,
    "C runtime fresh string concatenation (stdlib/runtime.c)"⟩,
  ⟨"nurl_str_len", false, "(.letv x (.expr (.slen/.len a)) rest)", "—", .assumed,
    "C runtime read-only strlen (stdlib/runtime.c)"⟩,
  ⟨"nurl_print", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime read-only stdout write (stdlib/runtime.c)"⟩,
  ⟨"nurl_print_int", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime scalar stdout write (stdlib/runtime.c)"⟩,
  ⟨"nurl_eprint", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime read-only stderr write (stdlib/runtime.c)"⟩,
  ⟨"nurl_eprintln", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime read-only stderr write (stdlib/runtime.c)"⟩,
  ⟨"nurl_free_count", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime counter read (stdlib/runtime.c)"⟩,
  ⟨"nurl_alloc_count", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime counter read (stdlib/runtime.c)"⟩,
  ⟨"nurl_str_eq", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime read-only string compare (stdlib/runtime.c)"⟩,
  ⟨"nurl_str_cmp", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime read-only string compare (stdlib/runtime.c)"⟩,
  ⟨"nurl_str_starts", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime read-only prefix check (stdlib/runtime.c)"⟩,
  ⟨"nurl_str_ends", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime read-only suffix check (stdlib/runtime.c)"⟩,
  ⟨"nurl_str_find", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime read-only substring search (stdlib/runtime.c)"⟩,
  ⟨"nurl_str_to_int", false, "stub read-only (non-thru)", "—", .assumed,
    "C runtime read-only integer parse (stdlib/runtime.c)"⟩
]

end B

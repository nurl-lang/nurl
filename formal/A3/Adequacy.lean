module

public import A3.Touch
public import A3.Keep

@[expose] public section

/-! A3 — the footprint is the step's (AGORA-1071).

`Race` says two threads' next steps touch one address, one of them writing,
and the addresses a step touches are `Touch`, an inductive written beside
A2's rules.  This file ties the two for the address map: a rule added to A2
that reads or changes `alloc` at an address its footprint does not hold
fails a proof here, where before `Race` was silent about that access.

What it does not check, and so what stays read off the rules by hand: a
read of other shared state (`arc_get` lends a block's payload without
asking `alloc`), and the write flag of an entry where no bit of the map
changes (a step that rewrites a node in its owner's tree, such as `takeB`,
changes bindings and no address bit: marked a read, it would pass here).
The write flag is tied to the step in `A3/NodeWrite.lean` (AGORA-1077):
a step that changes what a node's cells hold, unless the node's control
block is fresh, has that control block in its write footprint, and its
buffer too unless the buffer is fresh (`Step.node_writes`).  A read of a frozen payload, `arc_get`'s
among them, is tied to the step in `A3/PayRead.lean` (`Step.rep`).

A2's store keeps a thread's trees in its own slots; what threads share is
the address map (`alloc`: which addresses are live), the blocks and the
module globals.  A step's rule checks `alloc` at some addresses and changes
it at some.  **`Step.adequate`**: change `alloc` anywhere off the step's
footprint and the step is still a step, to the same outcome and the store
with the same change; the statement it leaves is the same but for the
address maps its `recover` frames remember (`AllocRel`: a frame entered by
the step keeps the changed map).  **`Step.writes`**: an address whose bit
the step changes is in its write footprint, or fresh.  Both ask that the
store's borrows hold no address (`BorFree`, which every thread of a typed
configuration meets).

Off the footprint means off `Touch`, off the fresh addresses (at or past
`nid`: allocation is the allocator's), and off the payload of every lock
block: a channel's queue, a lock's or a cell's payload is the block's, read
and changed under the runtime's mutex (no address; `A3/Defs.lean`), and its
addresses are freed only by the sweep (`CTouch.sweep`). -/

namespace A3
open A2

/-! ### An address map changed on a set -/

/-- `a`, but for the bits of `b` on `D`. -/
def patch (D b a : Nat → Bool) : Nat → Bool := fun i => if D i then b i else a i

theorem patch_off {D b a : Nat → Bool} {i : Nat} (h : D i = false) : patch D b a i = a i := by
  simp [patch, h]

theorem patch_on {D b a : Nat → Bool} {i : Nat} (h : D i = true) : patch D b a i = b i := by
  simp [patch, h]

/-- A write off the set commutes with the change. -/
theorem patch_upd {D b a : Nat → Bool} {k : Nat} (v : Bool) (hk : D k = false) :
    patch D b (upd a k v) = upd (patch D b a) k v := by
  funext i
  by_cases hi : i = k
  · subst hi; simp [patch, hk]
  · simp [patch, upd, hi]

/-! ### Each part of a step -/

theorem VecOf.mix {m : Mem} {x : Var} {t : Ty} {c d : Nat} {es : List Val} (h : VecOf m x t c d es)
    {D b : Nat → Bool} (hc : D c = false) (hd : D d = false) :
    VecOf { m with alloc := patch D b m.alloc } x t c d es :=
  ⟨(patch_off hc).trans h.1, (patch_off hd).trans h.2.1, h.2.2⟩

theorem NodeOf.mix {m : Mem} {x o : Var} {T : Val} {t : Ty} {c d : Nat} {es : List Val}
    (h : NodeOf m x o T t c d es) {D b : Nat → Bool} (hc : D c = false) (hd : D d = false) :
    NodeOf { m with alloc := patch D b m.alloc } x o T t c d es :=
  ⟨(patch_off hc).trans h.1, (patch_off hd).trans h.2.1, h.2.2.1, h.2.2.2⟩

/-- An expression reads the address map where `EReads` says. -/
theorem Eval.mix {m : Mem} {e : Expr} {n : Nat} (h : Eval m e n) {D b : Nat → Bool}
    (hD : ∀ i, EReads m e i → D i = false) : Eval { m with alloc := patch D b m.alloc } e n := by
  induction h with
  | lit => exact .lit
  | var hx => exact .var hx
  | add _ _ ih1 ih2 => exact .add (ih1 fun i hi => hD i (.addL hi)) (ih2 fun i hi => hD i (.addR hi))
  | lt _ _ ih1 ih2 => exact .lt (ih1 fun i hi => hD i (.ltL hi)) (ih2 fun i hi => hD i (.ltR hi))
  | dec _ ih => exact .dec (ih fun i hi => hD i (.dec hi))
  | len hv => exact .len (VecOf.mix hv (hD _ (.len hv)) (hD _ (.lenD hv)))
  | slen hx => exact .slen hx
  | isl hx => exact .isl hx
  | isr hx => exact .isr hx
  | any => exact .any

theorem TakeVal.mix {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) (D b : Nat → Bool) :
    TakeVal { m with alloc := patch D b m.alloc } y v { m1 with alloc := patch D b m1.alloc } := by
  cases h with
  | own hy => exact .own hy
  | bor hy hnc => exact .bor hy hnc

/-- A slot that holds a value after a hand-over held it before. -/
theorem TakeVal.st_back {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) {x : Var} {o : Bool}
    {T : Val} (hx : m1.st x = some ⟨o, some T⟩) : m.st x = some ⟨o, some T⟩ := by
  rcases h.st_of x with h1 | h1
  · rw [← h1]; exact hx
  · rw [h1] at hx; cases hx

/-- The node a binding names after a hand-over is the one it named before. -/
theorem NodeOf.of_take {m m1 : Mem} {y : Var} {v : Val} (ht : TakeVal m y v m1) {x o : Var} {T : Val}
    {t : Ty} {c d : Nat} {es : List Val} (h : NodeOf m1 x o T t c d es) : NodeOf m x o T t c d es := by
  obtain ⟨hc, hd, ho, hx⟩ := h
  rw [ht.alloc] at hc hd
  refine ⟨hc, hd, TakeVal.st_back ht ho, ?_⟩
  rcases hx with hx | ⟨hx, hs⟩
  · exact .inl hx
  · exact .inr ⟨TakeVal.st_back ht hx, hs⟩

mutual
/-- Freeing a tree none of whose addresses is in the set frees it in the
    changed map, to the same change. -/
theorem Frees.mix {a a' : Nat → Bool} {T : Val} (h : Frees a T a') {D b : Nat → Bool}
    (hT : ∀ i ∈ T.ids, D i = false) : Frees (patch D b a) T (patch D b a') := by
  match h with
  | .int => exact .int
  | .view => exact .view
  | .arc => exact .arc
  | .lk => exact .lk
  | .cell => exact .cell
  | @Frees.node _ _ _ c d _ hc hd hl =>
    have hdc : d ≠ c := by
      intro e; subst e; simp [upd] at hd
    refine .node ((patch_off (hT c (by simp))).trans hc) ?_ ?_
    · rw [upd_ne _ _ hdc] at hd ⊢
      exact (patch_off (hT d (by simp))).trans hd
    · have h1 := FreesL.mix hl (D := D) (b := b) fun i hi => hT i (by simp [hi])
      rwa [patch_upd false (hT d (by simp)), patch_upd false (hT c (by simp))] at h1
  | .pair h1 h2 =>
    exact .pair (Frees.mix h1 fun i hi => hT i (by simp [hi]))
      (Frees.mix h2 fun i hi => hT i (by simp [hi]))
  | .inl h1 => exact .inl (Frees.mix h1 fun i hi => hT i (by simpa using hi))
  | .inr h1 => exact .inr (Frees.mix h1 fun i hi => hT i (by simpa using hi))
  | .pkg h1 => exact .pkg (Frees.mix h1 fun i hi => hT i (by simpa using hi))
theorem FreesL.mix {a a' : Nat → Bool} {es : List Val} (h : FreesL a es a') {D b : Nat → Bool}
    (hT : ∀ i ∈ idsL es, D i = false) : FreesL (patch D b a) es (patch D b a') := by
  match h with
  | .nil => exact .nil
  | .cons h1 h2 =>
    exact .cons (Frees.mix h1 fun i hi => hT i (by simp [hi]))
      (FreesL.mix h2 fun i hi => hT i (by simp [hi]))
end

theorem DropSlot.mix {a a' : Nat → Bool} {sl : Slot} (h : DropSlot a sl a') {D b : Nat → Bool}
    (hT : ∀ t, sl = ⟨true, some t⟩ → ∀ i ∈ t.ids, D i = false) :
    DropSlot (patch D b a) sl (patch D b a') := by
  cases h with
  | owned hf => exact .owned (Frees.mix hf (hT _ rfl))
  | moved => exact .moved
  | borrowed => exact .borrowed

/-- Binding parameters reads and writes bindings only. -/
theorem BindParams.mix {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat}
    (h : BindParams m ps as base i m') (D b : Nat → Bool) :
    BindParams { m with alloc := patch D b m.alloc } ps as base i
      { m' with alloc := patch D b m'.alloc } := by
  induction h with
  | nil => exact .nil
  | inp ha hl _ ih => exact .inp ha hl ih
  | sink ha _ ih => exact .sink ha ih
  | inout _ ih => exact .inout ih

/-- `r1` is the evaluation `r` on the changed map: the same outcome, value
    and ownership, and the store with the same change. -/
def RResMix (D b : Nat → Bool) : RRes → RRes → Prop
  | .ok v o m, .ok v1 o1 m1 => v1 = v ∧ o1 = o ∧ m1 = { m with alloc := patch D b m.alloc }
  | .panic, .panic => True
  | _, _ => False

/-- **Evaluating a right-hand side** reads the address map where `RTouch`
    says, allocates fresh addresses, and (a channel's operations) reads its
    queue's, a lock block's payload. -/
theorem EvalR.mix {m : Mem} {r : Rhs} {res : RRes} (h : EvalR m r res) {D b : Nat → Bool}
    (hD : ∀ i w, RTouch m r i w → D i = false) (hfr : ∀ i, m.nid ≤ i → D i = false)
    (hpay : ∀ k bl, m.blk k = some bl → bl.kind = .lock → ∀ i ∈ bl.tree.ids, D i = false) :
    ∃ res1, EvalR { m with alloc := patch D b m.alloc } r res1 ∧ RResMix D b res res1 := by
  cases h with
  | expr he => exact ⟨_, .expr (Eval.mix he fun i hi => hD i false (.expr hi)), rfl, rfl, rfl⟩
  | @new t es hes =>
    have h1 : EvalR { m with alloc := patch D b m.alloc } (.new t)
        (.ok (.node t m.nid (m.nid + 1) es) true
          { m with alloc := upd (upd (patch D b m.alloc) m.nid true) (m.nid + 1) true,
                   nid := m.nid + 2 }) := .new hes
    rw [← patch_upd true (hfr m.nid (Nat.le_refl _)), ← patch_upd true (hfr (m.nid + 1) (by omega))] at h1
    exact ⟨_, h1, rfl, rfl, rfl⟩
  | @slit bs hfr' =>
    have h1 : EvalR { m with alloc := patch D b m.alloc } (.slit bs)
        (.ok (.view (m.nid + 1) 0 bs.length) false
          { m with alloc := upd (upd (patch D b m.alloc) m.nid true) (m.nid + 1) true, nid := m.nid + 3,
                   blk := upd m.blk (m.nid + 2)
                     (some ⟨.vec .int, .static, some (.node .int m.nid (m.nid + 1) (bs.map .int))⟩) }) :=
      .slit hfr'
    rw [← patch_upd true (hfr m.nid (Nat.le_refl _)), ← patch_upd true (hfr (m.nid + 1) (by omega))] at h1
    exact ⟨_, h1, rfl, rfl, rfl⟩
  | moveOwn hy => exact ⟨_, .moveOwn hy, rfl, rfl, rfl⟩
  | fold hy => exact ⟨_, .fold hy, rfl, rfl, rfl⟩
  | @take y t c d es hy =>
    have h1 : EvalR { m with alloc := patch D b m.alloc } (.take y)
        (.ok (.node t c d es) true
          (Mem.set { m with alloc := upd (upd (patch D b m.alloc) m.nid true) (m.nid + 1) true, nid := m.nid + 2 }
            y ⟨true, some (.node t m.nid (m.nid + 1) [])⟩)) := .take hy
    rw [← patch_upd true (hfr m.nid (Nat.le_refl _)), ← patch_upd true (hfr (m.nid + 1) (by omega))] at h1
    exact ⟨_, h1, rfl, rfl, rfl⟩
  | copy hy => exact ⟨_, .copy hy, rfl, rfl, rfl⟩
  | borrowOwn hy => exact ⟨_, .borrowOwn hy, rfl, rfl, rfl⟩
  | borrowBor hy => exact ⟨_, .borrowBor hy, rfl, rfl, rfl⟩
  | lent hy hz => exact ⟨_, .lent hy hz, rfl, rfl, rfl⟩
  | «at» hn hv he =>
    exact ⟨_, .at hn (VecOf.mix hv (hD _ false (.atC hv)) (hD _ false (.atD hv)))
      (Eval.mix he fun i hi => hD i false (.atI hi)), rfl, rfl, rfl⟩
  | atOOB hv he hn =>
    exact ⟨_, .atOOB (VecOf.mix hv (hD _ false (.atC hv)) (hD _ false (.atD hv)))
      (Eval.mix he fun i hi => hD i false (.atI hi)) hn, trivial⟩
  | view hv =>
    exact ⟨_, .view (VecOf.mix hv (hD _ false (.view hv)) (hD _ false (.viewD hv))), rfl, rfl, rfl⟩
  | @sat y i t d o l n c es hn hy he hl hd hda =>
    exact ⟨_, .sat hn hy (Eval.mix he fun i hi => hD i false (.satI hi)) hl
      ((patch_off (hD d false (.sat hy))).trans hd) hda, rfl, rfl, rfl⟩
  | satOOB hy he hn => exact ⟨_, .satOOB hy (Eval.mix he fun i hi => hD i false (.satI hi)) hn, trivial⟩
  | pop hy hc hd =>
    exact ⟨_, .pop hy ((patch_off (hD _ true (.popC hy))).trans hc)
      ((patch_off (hD _ true (.popD hy))).trans hd), rfl, rfl, rfl⟩
  | remove hn hy hc hd he =>
    exact ⟨_, .remove hn hy ((patch_off (hD _ true (.removeC hy))).trans hc)
      ((patch_off (hD _ true (.removeD hy))).trans hd)
      (Eval.mix he fun i hi => hD i false (.removeI hi)), rfl, rfl, rfl⟩
  | @splitOff y i t c d n es hy haC haD he =>
    have h1 : EvalR { m with alloc := patch D b m.alloc } (.splitOff y i)
        (.ok (.node t m.nid (m.nid + 1) (es.drop n)) true
          (({ { m with alloc := patch D b m.alloc } with
              alloc := upd (upd (patch D b m.alloc) m.nid true) (m.nid + 1) true,
              nid := m.nid + 2 } : Mem).set y
            ⟨true, some (.node t c d (es.take n))⟩)) :=
      .splitOff hy
        ((patch_off (hD _ true (.splitOffC hy))).trans haC)
        ((patch_off (hD _ true (.splitOffD hy))).trans haD)
        (Eval.mix he fun i hi => hD i false (.splitOffI hi))
    rw [← patch_upd true (hfr m.nid (Nat.le_refl _)), ← patch_upd true (hfr (m.nid + 1) (by omega))] at h1
    exact ⟨_, h1, rfl, rfl, rfl⟩
  | popEmpty hy => exact ⟨_, .popEmpty hy, trivial⟩
  | removeOOB hy he hl =>
    exact ⟨_, .removeOOB hy (Eval.mix he fun i hi => hD i false (.removeI hi)) hl, trivial⟩
  | pair h1 h2 => exact ⟨_, .pair (TakeVal.mix h1 D b) (TakeVal.mix h2 D b), rfl, rfl, rfl⟩
  | fst hy => exact ⟨_, .fst hy, rfl, rfl, rfl⟩
  | snd hy => exact ⟨_, .snd hy, rfl, rfl, rfl⟩
  | field hy hp hx => exact ⟨_, .field hy hp hx, rfl, rfl, rfl⟩
  | inl h1 => exact ⟨_, .inl (TakeVal.mix h1 D b), rfl, rfl, rfl⟩
  | inr h1 => exact ⟨_, .inr (TakeVal.mix h1 D b), rfl, rfl, rfl⟩
  | getl hy => exact ⟨_, .getl hy, rfl, rfl, rfl⟩
  | getlP hy => exact ⟨_, .getlP hy, trivial⟩
  | getr hy => exact ⟨_, .getr hy, rfl, rfl, rfl⟩
  | getrP hy => exact ⟨_, .getrP hy, trivial⟩
  | takel hy => exact ⟨_, .takel hy, rfl, rfl, rfl⟩
  | takelP hy => exact ⟨_, .takelP hy, trivial⟩
  | taker hy => exact ⟨_, .taker hy, rfl, rfl, rfl⟩
  | takerP hy => exact ⟨_, .takerP hy, trivial⟩
  | takeS hy => exact ⟨_, .takeS hy, rfl, rfl, rfl⟩
  | takeSP hy => exact ⟨_, .takeSP hy, trivial⟩
  | pack h1 => exact ⟨_, .pack (TakeVal.mix h1 D b), rfl, rfl, rfl⟩
  | arcNew h1 hfr' => exact ⟨_, .arcNew (TakeVal.mix h1 D b) hfr', rfl, rfl, rfl⟩
  | lockNew h1 hfr' hck => exact ⟨_, .lockNew (TakeVal.mix h1 D b) hfr' hck, rfl, rfl, rfl⟩
  | cellNew h1 hfr' hck => exact ⟨_, .cellNew (TakeVal.mix h1 D b) hfr' hck, rfl, rfl, rfl⟩
  | lockNewFail h1 hck => exact ⟨_, .lockNewFail (TakeVal.mix h1 D b) hck, trivial⟩
  | cellNewFail h1 hck => exact ⟨_, .cellNewFail (TakeVal.mix h1 D b) hck, trivial⟩
  | chanSendFail h1 hck => exact ⟨_, .chanSendFail (TakeVal.mix h1 D b) hck, trivial⟩
  | chanRecvFail hy hk hck => exact ⟨_, .chanRecvFail hy hk hck, trivial⟩
  | lockRestoreFail h1 hck => exact ⟨_, .lockRestoreFail (TakeVal.mix h1 D b) hck, trivial⟩
  | arcClone hy => exact ⟨_, .arcClone hy, rfl, rfl, rfl⟩
  | dup hy => exact ⟨_, .dup hy, rfl, rfl, rfl⟩
  | lockClone hy => exact ⟨_, .lockClone hy, rfl, rfl, rfl⟩
  | cellClone hy ho => exact ⟨_, .cellClone hy ho, rfl, rfl, rfl⟩
  | atomic hy hk h1 h2 hnv =>
    exact ⟨_, .atomic hy hk (Eval.mix h1 fun i hi => hD i false (.atomicL hi))
      (Eval.mix h2 fun i hi => hD i false (.atomicR hi)) hnv, rfl, rfl, rfl⟩
  -- A3.4: the queue's addresses are the channel's payload's, a lock block's
  | @chanSend _ _ _ k _ _ _ _ _ _ _ hy h1 hk hc hd hnv hck =>
    have hk0 := hk
    rw [TakeVal.blk h1] at hk0
    exact ⟨_, .chanSend hy (TakeVal.mix h1 D b) hk
      ((patch_off (hpay _ _ hk0 rfl _ (by simp [Blk.tree]))).trans hc)
      ((patch_off (hpay _ _ hk0 rfl _ (by simp [Blk.tree]))).trans hd) hnv hck, rfl, rfl, rfl⟩
  | chanSendClosed hy h1 hk ht hfr' hck =>
    exact ⟨_, .chanSendClosed hy (TakeVal.mix h1 D b) hk ht hfr' hck, rfl, rfl, rfl⟩
  | chanRecv hy hk hc hd hnv hck =>
    exact ⟨_, .chanRecv hy hk ((patch_off (hpay _ _ hk rfl _ (by simp [Blk.tree]))).trans hc)
      ((patch_off (hpay _ _ hk rfl _ (by simp [Blk.tree]))).trans hd) hnv hck, rfl, rfl, rfl⟩
  | chanRecvNone hy hk hc hw =>
    exact ⟨_, .chanRecvNone hy hk ((patch_off (hpay _ _ hk rfl _ (by simp [Blk.tree]))).trans hc) hw,
      rfl, rfl, rfl⟩
  | chanClose hy hk hnv => exact ⟨_, .chanClose hy hk hnv, rfl, rfl, rfl⟩
  | arcGet hy hk => exact ⟨_, .arcGet hy hk, rfl, rfl, rfl⟩
  | rwRead hy hk hfr' => exact ⟨_, .rwRead hy hk hfr', rfl, rfl, rfl⟩
  | rwTryRead hy hk hfr' => exact ⟨_, .rwTryRead hy hk hfr', rfl, rfl, rfl⟩
  | rwTryReadNone hy hk => exact ⟨_, .rwTryReadNone hy hk, rfl, rfl, rfl⟩
  | rwTryWrite hy hk hnv => exact ⟨_, .rwTryWrite hy hk hnv, rfl, rfl, rfl⟩
  | rwTryWriteNone hy hw => exact ⟨_, .rwTryWriteNone hy hw, rfl, rfl, rfl⟩
  | glob hg hf => exact ⟨_, .glob hg hf, rfl, rfl, rfl⟩
  | globP hg => exact ⟨_, .globP hg, trivial⟩
  | lockTake hy hk hnv => exact ⟨_, .lockTake hy hk hnv, rfl, rfl, rfl⟩
  | lockRestore hy h1 hk htk hck =>
    exact ⟨_, .lockRestore hy (TakeVal.mix h1 D b) hk htk hck, rfl, rfl, rfl⟩
  | lockRestoreP hy hk => exact ⟨_, .lockRestoreP hy hk, trivial⟩
  | lockRestoreHeld hy hk htk => exact ⟨_, .lockRestoreHeld hy hk htk, trivial⟩

theorem EvalR.mix_ok {m m1 : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m1))
    {D b : Nat → Bool} (hD : ∀ i w, RTouch m r i w → D i = false) (hfr : ∀ i, m.nid ≤ i → D i = false)
    (hpay : ∀ k bl, m.blk k = some bl → bl.kind = .lock → ∀ i ∈ bl.tree.ids, D i = false) :
    EvalR { m with alloc := patch D b m.alloc } r (.ok v o { m1 with alloc := patch D b m1.alloc }) := by
  obtain ⟨res1, h1, hd⟩ := EvalR.mix h hD hfr hpay
  cases res1 with
  | ok v1 o1 m2 => obtain ⟨rfl, rfl, rfl⟩ := hd; exact h1
  | panic => exact (hd : False).elim

theorem EvalR.mix_panic {m : Mem} {r : Rhs} (h : EvalR m r .panic) {D b : Nat → Bool}
    (hD : ∀ i w, RTouch m r i w → D i = false) (hfr : ∀ i, m.nid ≤ i → D i = false)
    (hpay : ∀ k bl, m.blk k = some bl → bl.kind = .lock → ∀ i ∈ bl.tree.ids, D i = false) :
    EvalR { m with alloc := patch D b m.alloc } r .panic := by
  obtain ⟨res1, h1, hd⟩ := EvalR.mix h hD hfr hpay
  cases res1 with
  | ok _ _ _ => exact (hd : False).elim
  | panic => exact h1

/-! ### A step -/

/-- Two statements equal but for the address maps their `recover` frames
    remember (a frame keeps the store it was entered in, `Step.letrec`; no
    rule reads its address map). -/
inductive AllocRel : Stmt → Stmt → Prop
  | refl (s : Stmt) : AllocRel s s
  | seq {a a' : Stmt} (b : Stmt) : AllocRel a a' → AllocRel (.seq a b) (.seq a' b)
  | scope (x : Var) {s s' : Stmt} : AllocRel s s' → AllocRel (.scope x s) (.scope x s')
  | scopeD (x : Var) (f : Nat) {s s' : Stmt} : AllocRel s s' → AllocRel (.scopeD x f s) (.scopeD x f s')
  | rbind (p : Var) {s s' : Stmt} : AllocRel s s' → AllocRel (.rbind p s) (.rbind p s')
  | frozen (z io : List Var) {s s' : Stmt} : AllocRel s s' → AllocRel (.frozen z io s) (.frozen z io s')
  | scopeL (k : Nat) (t : Ty) (x : Var) {s s' : Stmt} :
      AllocRel s s' → AllocRel (.scopeL k t x s) (.scopeL k t x s')
  | catchR (x : Var) (m0 : Mem) (a0 : Nat → Bool) {s s' : Stmt} :
      AllocRel s s' → AllocRel (.catchR x m0 s) (.catchR x { m0 with alloc := a0 } s')
  | catchIn (x : Var) (m0 : Mem) {s s' : Stmt} :
      AllocRel s s' → AllocRel (.catchR x m0 s) (.catchR x m0 s')
  | block {s s' : Stmt} : AllocRel s s' → AllocRel (.block s) (.block s')
  | give {v x : Var} {n : Nat} {s s' : Stmt} : AllocRel s s' → AllocRel (.give v n x s) (.give v n x s')

/-- `r1` is the step `r` on the changed map: the same outcome, the store
    with the same change, and the same statement but for what its `recover`
    frames remember of the address map. -/
def ResMix (D b : Nat → Bool) : Res → Res → Prop
  | .ok m s, .ok m1 s1 => m1 = { m with alloc := patch D b m.alloc } ∧ AllocRel s s1
  | .panic m, .panic m1 => m1 = { m with alloc := patch D b m.alloc }
  | _, _ => False

theorem ResMix.ok_inv {D b : Nat → Bool} {m : Mem} {s : Stmt} {r1 : Res} (h : ResMix D b (.ok m s) r1) :
    ∃ s1, r1 = .ok { m with alloc := patch D b m.alloc } s1 ∧ AllocRel s s1 := by
  cases r1 with
  | ok m1 s1 => obtain ⟨rfl, hg⟩ := h; exact ⟨s1, rfl, hg⟩
  | panic _ => exact (h : False).elim

theorem ResMix.panic_inv {D b : Nat → Bool} {m : Mem} {r1 : Res} (h : ResMix D b (.panic m) r1) :
    r1 = .panic { m with alloc := patch D b m.alloc } := by
  cases r1 with
  | ok _ _ => exact (h : False).elim
  | panic m1 => exact congrArg Res.panic h

/-- **The footprint is the step's, its reads.**  Change the address map
    anywhere off what the step touches (`Touch`), off the fresh addresses and
    off the lock blocks' payloads, and the step is still a step, to the same
    result with the same change.  So a step's rule reads the address map
    nowhere else: a rule that did would fail here. -/
theorem Step.mix {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) {D b : Nat → Bool}
    (hb : BorFree m) (hD : ∀ i w, Touch P m s i w → D i = false) (hfr : ∀ i, m.nid ≤ i → D i = false)
    (hpay : ∀ k bl, m.blk k = some bl → bl.kind = .lock → ∀ i ∈ bl.tree.ids, D i = false) :
    ∃ r1, Step P { m with alloc := patch D b m.alloc } s r1 ∧ ResMix D b r r1 := by
  induction h with
  | seqSkip => exact ⟨_, .seqSkip, rfl, .refl _⟩
  | seqL _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.seq hi)
    obtain ⟨s1, rfl, hg⟩ := ResMix.ok_inv hd
    exact ⟨_, .seqL h1, rfl, .seq _ hg⟩
  | seqP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.seq hi)
    obtain rfl := ResMix.panic_inv hd
    exact ⟨_, .seqP h1, rfl⟩
  | letv hx he =>
    exact ⟨_, .letv hx (EvalR.mix_ok he (fun i w hi => hD i w (.letv hi)) hfr hpay), rfl, .refl _⟩
  | letvP he => exact ⟨_, .letvP (EvalR.mix_panic he (fun i w hi => hD i w (.letv hi)) hfr hpay), rfl⟩
  | letvU hx => exact ⟨_, .letvU hx, rfl, .refl _⟩
  | letcall hP hx hbp => exact ⟨_, .letcall hP hx (BindParams.mix hbp D b), rfl, .refl _⟩
  | scopeSkip hx hd =>
    exact ⟨_, .scopeSkip hx (DropSlot.mix hd fun t ht i hi => hD i true (.scopeEnd (ht ▸ hx) hi)), rfl, .refl _⟩
  | scopeIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.scope hi)
    obtain ⟨s1, rfl, hg⟩ := ResMix.ok_inv hd
    exact ⟨_, .scopeIn h1, rfl, .scope _ hg⟩
  | scopeP hs hx hd ih =>
    obtain ⟨r1, h1, hd'⟩ := ih fun i w hi => hD i w (.scope hi)
    obtain rfl := ResMix.panic_inv hd'
    exact ⟨_, .scopeP h1 hx (DropSlot.mix hd fun t ht i hi => hD i true (.scopeUnwind hs (ht ▸ hx) hi)), rfl⟩
  | rbindSkip hp => exact ⟨_, .rbindSkip hp, rfl, .refl _⟩
  | rbindIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.rbind hi)
    obtain ⟨s1, rfl, hg⟩ := ResMix.ok_inv hd
    exact ⟨_, .rbindIn h1, rfl, .rbind _ hg⟩
  | rbindP _ hp ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.rbind hi)
    obtain rfl := ResMix.panic_inv hd
    exact ⟨_, .rbindP h1 hp, rfl⟩
  | frozenSkip => exact ⟨_, .frozenSkip, rfl, .refl _⟩
  | blockSkip => exact ⟨_, .blockSkip, rfl, .refl _⟩
  | blockExit he => exact ⟨_, .blockExit he, rfl, .refl _⟩
  | loop => exact ⟨_, .loop, rfl, .refl _⟩
  | frozenIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.frozen hi)
    obtain ⟨s1, rfl, hg⟩ := ResMix.ok_inv hd
    exact ⟨_, .frozenIn h1, rfl, .frozen _ _ hg⟩
  | blockIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.block hi)
    obtain ⟨s1, rfl, hg⟩ := ResMix.ok_inv hd
    exact ⟨_, .blockIn h1, rfl, .block hg⟩
  | frozenP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.frozen hi)
    obtain rfl := ResMix.panic_inv hd
    exact ⟨_, .frozenP h1, rfl⟩
  | blockP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.block hi)
    obtain rfl := ResMix.panic_inv hd
    exact ⟨_, .blockP h1, rfl⟩
  | giveIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.give hi)
    obtain ⟨s1, rfl, hg⟩ := ResMix.ok_inv hd
    exact ⟨_, .giveIn h1, rfl, .give hg⟩
  | giveSkip => exact ⟨_, .giveSkip, rfl, .refl _⟩
  | giveP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.give hi)
    obtain rfl := ResMix.panic_inv hd
    exact ⟨_, .giveP h1, rfl⟩
  | assign hx he hx1 hd =>
    refine ⟨_, .assign hx (EvalR.mix_ok he (fun i w hi => hD i w (.assign hi)) hfr hpay) hx1
      (DropSlot.mix hd fun t ht i hi => ?_), rfl, .refl _⟩
    -- what the binding owns once the right-hand side is evaluated: touched, or fresh
    by_cases hlt : i < m.nid
    · exact hD i true (.assignDropped he (ht ▸ hx1) hi hlt)
    · exact hfr i (by omega)
  | assignP he => exact ⟨_, .assignP (EvalR.mix_panic he (fun i w hi => hD i w (.assign hi)) hfr hpay), rfl⟩
  | iteT he hn => exact ⟨_, .iteT (Eval.mix he fun i hi => hD i false (.ite hi)) hn, rfl, .refl _⟩
  | iteF he => exact ⟨_, .iteF (Eval.mix he fun i hi => hD i false (.ite hi)), rfl, .refl _⟩
  | «while» => exact ⟨_, .while, rfl, .refl _⟩
  | push ht hx hc hd =>
    have hx0 := TakeVal.st_back ht hx
    exact ⟨_, .push (TakeVal.mix ht D b) hx ((patch_off (hD _ true (.pushC hx0))).trans hc)
      ((patch_off (hD _ true (.pushD hx0))).trans hd), rfl, .refl _⟩
  | withElem hn hv hc hd he hx =>
    exact ⟨_, .withElem hn hv ((patch_off (hD _ true (.withElemC hv))).trans hc)
      ((patch_off (hD _ true (.withElemD hv))).trans hd)
      (Eval.mix he fun i hi => hD i false (.withElemI hi)) hx, rfl, .refl _⟩
  | withElemOOB hv hc he hle =>
    exact ⟨_, .withElemOOB hv ((patch_off (hD _ true (.withElemC hv))).trans hc)
      (Eval.mix he fun i hi => hD i false (.withElemI hi)) hle, rfl⟩
  | takeB hlt he hn hy hr =>
    exact ⟨_, .takeB hlt (Eval.mix he fun i hi => hD i false (.takeBI hi))
      (NodeOf.mix hn (hD _ true (.takeBC hn)) (hD _ true (.takeBD hn))) hy hr, rfl, .refl _⟩
  | takeBOOB he hn hle =>
    exact ⟨_, .takeBOOB (Eval.mix he fun i hi => hD i false (.takeBI hi))
      (NodeOf.mix hn (hD _ true (.takeBC hn)) (hD _ true (.takeBD hn))) hle, rfl⟩
  | insert he ht hx hc hd =>
    have hx0 := TakeVal.st_back ht hx
    exact ⟨_, .insert (Eval.mix he fun i hi => hD i false (.insertI hi)) (TakeVal.mix ht D b) hx
      ((patch_off (hD _ true (.insertC hx0))).trans hc)
      ((patch_off (hD _ true (.insertD hx0))).trans hd), rfl, .refl _⟩
  | @pushRealloc m1 x y v t c d es ht hx hc hd =>
    have hx0 := TakeVal.st_back ht hx
    have h1 : Step P { m with alloc := patch D b m.alloc } (.push x y)
        (.ok ({ m1 with alloc := upd (upd (patch D b m1.alloc) d false) m1.nid true,
                        nid := m1.nid + 1 }.set x ⟨true, some (.node t c m1.nid (es ++ [v]))⟩) .skip) :=
      .pushRealloc (TakeVal.mix ht D b) hx ((patch_off (hD _ true (.pushC hx0))).trans hc)
        ((patch_off (hD _ true (.pushD hx0))).trans hd)
    rw [← patch_upd false (hD _ true (.pushD hx0)), ← patch_upd true (hfr m1.nid (TakeVal.grows ht).nid)] at h1
    exact ⟨_, h1, rfl, .refl _⟩
  | free hx hfr' =>
    exact ⟨_, .free hx (Frees.mix hfr' fun i hi => hD i true (.free hx hi)), rfl, .refl _⟩
  | editPush ht hn hr =>
    have hn0 := NodeOf.of_take ht hn
    exact ⟨_, .editPush (TakeVal.mix ht D b)
      (NodeOf.mix hn (hD _ true (.editC hn0)) (hD _ true (.editD hn0))) hr, rfl, .refl _⟩
  | @editPushRealloc m1 b' x y o v T T' t c d es ht hn hr =>
    have hn0 := NodeOf.of_take ht hn
    have h1 : Step P { m with alloc := patch D b m.alloc } (.edit b' x (.push y))
        (.ok ({ m1 with alloc := upd (upd (patch D b m1.alloc) d false) m1.nid true,
                        nid := m1.nid + 1 }.set o ⟨true, some T'⟩) .skip) :=
      .editPushRealloc (TakeVal.mix ht D b)
        (NodeOf.mix hn (hD _ true (.editC hn0)) (hD _ true (.editD hn0))) hr
    rw [← patch_upd false (hD _ true (.editD hn0)), ← patch_upd true (hfr m1.nid (TakeVal.grows ht).nid)] at h1
    exact ⟨_, h1, rfl, .refl _⟩
  | editTrunc he hn hfr' hr =>
    exact ⟨_, .editTrunc (Eval.mix he fun i hi => hD i false (.editI hi))
      (NodeOf.mix hn (hD _ true (.editC hn)) (hD _ true (.editD hn)))
      (FreesL.mix hfr' fun i hi => hD i true (.editFree hn he hi)) hr, rfl, .refl _⟩
  | editSet hlt he ht hn hfr' hr =>
    have hn0 := NodeOf.of_take ht hn
    exact ⟨_, .editSet hlt (Eval.mix he fun i hi => hD i false (.editSetI hi)) (TakeVal.mix ht D b)
      (NodeOf.mix hn (hD _ true (.editC hn0)) (hD _ true (.editD hn0)))
      (Frees.mix hfr' fun i hi => hD i true (.editSetFree hlt hn0 he hi)) hr, rfl, .refl _⟩
  | editSetOOB he ht hn hle hfr' =>
    have hn0 := NodeOf.of_take ht hn
    -- the value handed over is dropped: an owner's tree, or a borrow's, which holds no address
    refine ⟨_, .editSetOOB (Eval.mix he fun i hi => hD i false (.editSetI hi)) (TakeVal.mix ht D b)
      (NodeOf.mix hn (hD _ true (.editC hn0)) (hD _ true (.editD hn0))) hle
      (Frees.mix hfr' fun i hi => ?_), rfl, .refl _⟩
    rcases TakeVal.slot ht with ⟨o', hy⟩
    cases o' with
    | true => exact hD i true (.editSetDrop hn0 he hle hy hi)
    | false => rw [hb _ _ hy] at hi; cases hi
  | panic => exact ⟨_, .panic, rfl⟩
  | waitPanic hw => exact ⟨_, .waitPanic (Waits.of_eq rfl rfl hw), rfl⟩
  | letrec hP hps hx =>
    exact ⟨_, .letrec hP hps hx, rfl, .scope _ (.seq _ (.catchR _ _ _ (.refl _)))⟩
  | catchIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.catchR hi)
    obtain ⟨s1, rfl, hg⟩ := ResMix.ok_inv hd
    exact ⟨_, .catchIn h1, rfl, .catchIn _ _ hg⟩
  | catchSkip => exact ⟨_, .catchSkip, rfl, .refl _⟩
  | unpair hy hx hz hxz => exact ⟨_, .unpair hy hx hz hxz, rfl, .refl _⟩
  | callcE hc hj hP hx hns => exact ⟨_, .callcE hc hj hP hx hns, rfl, .refl _⟩
  | callcD hc hj hP hx hsk => exact ⟨_, .callcD hc hj hP hx hsk, rfl, .refl _⟩
  | callc hc hj hP hx hbp =>
    exact ⟨_, .callc hc hj hP hx (BindParams.mix hbp D b), rfl, .refl _⟩
  | catchP _ hx ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.catchR hi)
    obtain rfl := ResMix.panic_inv hd
    exact ⟨_, .catchP h1 hx, rfl, .refl _⟩
  | letd hx he =>
    exact ⟨_, .letd hx (EvalR.mix_ok he (fun i w hi => hD i w (.letd hi)) hfr hpay), rfl, .refl _⟩
  | letdP he => exact ⟨_, .letdP (EvalR.mix_panic he (fun i w hi => hD i w (.letd hi)) hfr hpay), rfl⟩
  | scopeDIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.scopeD hi)
    obtain ⟨s1, rfl, hg⟩ := ResMix.ok_inv hd
    exact ⟨_, .scopeDIn h1, rfl, .scopeD _ _ hg⟩
  | scopeDEnd hx hv => exact ⟨_, .scopeDEnd hx hv, rfl, .refl _⟩
  | scopeDDrain hx => exact ⟨_, .scopeDDrain hx, rfl, .refl _⟩
  | scopeDEmpty hx => exact ⟨_, .scopeDEmpty hx, rfl, .refl _⟩
  | scopeDMoved hx => exact ⟨_, .scopeDMoved hx, rfl, .refl _⟩
  | scopeDP _ hx hv ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.scopeD hi)
    obtain rfl := ResMix.panic_inv hd
    exact ⟨_, .scopeDP h1 hx hv, rfl, .refl _⟩
  | scopeDPDrain _ hx ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.scopeD hi)
    obtain rfl := ResMix.panic_inv hd
    exact ⟨_, .scopeDPDrain h1 hx, rfl, .refl _⟩
  | scopeDPMoved _ hx ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.scopeD hi)
    obtain rfl := ResMix.panic_inv hd
    exact ⟨_, .scopeDPMoved h1 hx, rfl⟩
  | scopeLPD _ hck ht hx hng ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.scopeL hi)
    obtain rfl := ResMix.panic_inv hd
    exact ⟨_, .scopeLPD h1 hck ht hx hng, rfl, .refl _⟩
  | withLock ha hk hx hnv => exact ⟨_, .withLock ha hk hx hnv, rfl, .refl _⟩
  | reap hs hk hnc => exact ⟨_, .reap hs hk hnc, rfl, .refl _⟩
  | scopeLIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih fun i w hi => hD i w (.scopeL hi)
    obtain ⟨s1, rfl, hg⟩ := ResMix.ok_inv hd
    exact ⟨_, .scopeLIn h1, rfl, .scopeL _ _ _ hg⟩
  | scopeLSkip hrl hck =>
    cases hrl with
    | put hx hg hk hck' => exact ⟨_, .scopeLSkip (.put hx hg hk hck') hck, rfl, .refl _⟩
    | drop hc hgc hx hd =>
      exact ⟨_, .scopeLSkip (.drop hc hgc hx
        (DropSlot.mix hd fun t ht i hi => hD i true (.scopeLEnd (ht ▸ hx) hi))) hck, rfl, .refl _⟩
  | scopeLFail hx hck => exact ⟨_, .scopeLFail hx hck, rfl, .refl _⟩
  | scopeLP hs hrl ih =>
    obtain ⟨r1, h1, hd'⟩ := ih fun i w hi => hD i w (.scopeL hi)
    obtain rfl := ResMix.panic_inv hd'
    cases hrl with
    | put hx hg hk hck => exact ⟨_, .scopeLP h1 (.put hx hg hk hck), rfl⟩
    | drop hc hgc hx hd =>
      exact ⟨_, .scopeLP h1 (.drop hc hgc hx
        (DropSlot.mix hd fun t ht i hi => hD i true (.scopeLUnwind hs (ht ▸ hx) hi))), rfl⟩

/-! ### What a step writes -/

theorem DropSlot.other {a a' : Nat → Bool} {sl : Slot} (h : DropSlot a sl a') {i : Nat}
    (hT : ∀ T, sl = ⟨true, some T⟩ → i ∉ T.ids) : a' i = a i := by
  cases h with
  | owned hf => exact Frees.other hf (hT _ rfl)
  | moved => rfl
  | borrowed => rfl

/-- Evaluating a right-hand side frees nothing: an address below `nid` is as
    it was. -/
theorem EvalR.below {m m1 : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m1)) :
    ∀ i, i < m.nid → m1.alloc i = m.alloc i := by
  intro i hi
  cases h with
  | new =>
    show upd (upd m.alloc m.nid true) (m.nid + 1) true i = m.alloc i
    have h1 : i ≠ m.nid + 1 := by omega
    have h2 : i ≠ m.nid := by omega
    simp only [upd, ite_eq_right h1, ite_eq_right h2]
  | slit _ =>
    show upd (upd m.alloc m.nid true) (m.nid + 1) true i = m.alloc i
    have h1 : i ≠ m.nid + 1 := by omega
    have h2 : i ≠ m.nid := by omega
    simp only [upd, ite_eq_right h1, ite_eq_right h2]
  | take _ =>
    show upd (upd m.alloc m.nid true) (m.nid + 1) true i = m.alloc i
    have h1 : i ≠ m.nid + 1 := by omega
    have h2 : i ≠ m.nid := by omega
    simp only [upd, ite_eq_right h1, ite_eq_right h2]
  | pair h1 h2 => rw [TakeVal.alloc h2, TakeVal.alloc h1]
  | inl h1 => rw [TakeVal.alloc h1]
  | inr h1 => rw [TakeVal.alloc h1]
  | pack h1 => rw [TakeVal.alloc h1]
  | arcNew h1 _ => exact congrFun (TakeVal.alloc h1) i
  | lockNew h1 _ => exact congrFun (TakeVal.alloc h1) i
  | cellNew h1 _ => exact congrFun (TakeVal.alloc h1) i
  | chanSend _ h1 _ _ _ => exact congrFun (TakeVal.alloc h1) i
  | lockRestore _ h1 _ => exact congrFun (TakeVal.alloc h1) i
  | chanSendClosed _ h1 _ _ _ _ => exact congrFun (TakeVal.alloc h1) i
  | splitOff _ _ _ _ =>
    show upd (upd m.alloc m.nid true) (m.nid + 1) true i = m.alloc i
    have h1 : i ≠ m.nid + 1 := by omega
    have h2 : i ≠ m.nid := by omega
    simp only [upd, ite_eq_right h1, ite_eq_right h2]
  | _ => rfl

/-- **The footprint is the step's, its writes**: an address below `nid` that
    the step's write footprint does not hold is, after the step, as it was.
    (At or past `nid` the step may allocate: a fresh address is no touch.) -/
theorem Step.unwritten {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) (hb : BorFree m) :
    ∀ i, i < m.nid → ¬ Touch P m s i true → r.mem.alloc i = m.alloc i := by
  induction h with
  | seqSkip => intro _ _ _; rfl
  | seqL _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.seq ht)
  | seqP _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.seq ht)
  | letv _ he => exact fun i hi _ => EvalR.below he i hi
  | letvP _ => intro _ _ _; rfl
  | letvU _ => intro _ _ _; rfl
  | letcall _ _ hbp => intro i _ _; exact congrFun (BindParams.alloc_eq hbp) i
  | scopeSkip hx hd =>
    exact fun i _ hnt => DropSlot.other hd fun T hT hm => hnt (.scopeEnd (hx.trans (congrArg some hT)) hm)
  | scopeIn _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.scope ht)
  | scopeP hs hx hd ih =>
    intro i hi hnt
    rw [← ih i hi fun ht => hnt (.scope ht)]
    exact DropSlot.other hd fun T hT hm => hnt (.scopeUnwind hs (hx.trans (congrArg some hT)) hm)
  | rbindSkip _ => intro _ _ _; rfl
  | rbindIn _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.rbind ht)
  | rbindP _ _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.rbind ht)
  | frozenSkip => intro _ _ _; rfl
  | blockSkip | blockExit _ | loop | giveSkip => intro _ _ _; rfl
  | frozenIn _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.frozen ht)
  | blockIn _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.block ht)
  | giveIn _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.give ht)
  | frozenP _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.frozen ht)
  | blockP _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.block ht)
  | giveP _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.give ht)
  | assign _ he hx hd =>
    intro i hi hnt
    show _ = m.alloc i
    rw [← EvalR.below he i hi]
    exact DropSlot.other hd fun T hT hm => hnt (.assignDropped he (hx.trans (congrArg some hT)) hm hi)
  | assignP _ => intro _ _ _; rfl
  | iteT _ _ => intro _ _ _; rfl
  | iteF _ => intro _ _ _; rfl
  | «while» => intro _ _ _; rfl
  | push ht _ _ _ => intro i _ _; exact congrFun (TakeVal.alloc ht) i
  | insert _ ht _ _ _ => intro i _ _; exact congrFun (TakeVal.alloc ht) i
  | withElem _ _ _ _ _ _ | takeB _ _ _ _ _ => intro _ _ _; rfl
  | withElemOOB _ _ _ _ | takeBOOB _ _ _ => intro _ _ _; rfl
  | @pushRealloc m1 x _ _ _ _ d _ ht hx _ _ =>
    intro i hi hnt
    have hn : m1.nid = m.nid := by cases ht <;> rfl
    show upd (upd m1.alloc d false) m1.nid true i = m.alloc i
    have h1 : i ≠ m1.nid := by omega
    have h2 : i ≠ d := fun he => hnt (he ▸ .pushD (TakeVal.st_back ht hx))
    simp only [upd, ite_eq_right h1, ite_eq_right h2]
    exact congrFun (TakeVal.alloc ht) i
  | free hx hf' => exact fun i _ hnt => Frees.other hf' fun hm => hnt (.free hx hm)
  | editPush ht _ _ => intro i _ _; exact congrFun (TakeVal.alloc ht) i
  | @editPushRealloc m1 _ x _ o _ T _ _ _ d _ ht hn _ =>
    intro i hi hnt
    have hn' : m1.nid = m.nid := by cases ht <;> rfl
    show upd (upd m1.alloc d false) m1.nid true i = m.alloc i
    have h1 : i ≠ m1.nid := by omega
    have h2 : i ≠ d := fun he => hnt (he ▸ .editD (NodeOf.of_take ht hn))
    simp only [upd, ite_eq_right h1, ite_eq_right h2]
    exact congrFun (TakeVal.alloc ht) i
  | editTrunc he hn hfr _ =>
    exact fun i _ hnt => FreesL.other hfr fun hm => hnt (.editFree hn he hm)
  | editSet hlt he ht hn hfr _ =>
    exact fun i _ hnt => (Frees.other hfr fun hm =>
      hnt (.editSetFree hlt (NodeOf.of_take ht hn) he hm)).trans (congrFun (TakeVal.alloc ht) i)
  | editSetOOB he ht hn hle hfr =>
    intro i _ hnt
    refine (Frees.other hfr fun hm => ?_).trans (congrFun (TakeVal.alloc ht) i)
    rcases TakeVal.slot ht with ⟨o', hy⟩
    cases o' with
    | true => exact hnt (.editSetDrop (NodeOf.of_take ht hn) he hle hy hm)
    | false => rw [hb _ _ hy] at hm; cases hm
  | panic => intro _ _ _; rfl
  | waitPanic _ => intro _ _ _; rfl
  | letrec _ _ _ => intro _ _ _; rfl
  | catchIn _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.catchR ht)
  | catchSkip => intro _ _ _; rfl
  | unpair _ _ _ _ => intro _ _ _; rfl
  | callcE _ _ _ _ => intro _ _ _; rfl
  | callcD _ _ _ _ _ => intro _ _ _; rfl
  | callc _ _ _ _ hbp => intro i _ _; exact congrFun (BindParams.alloc_eq hbp) i
  | catchP _ _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.catchR ht)
  | letd _ he => exact fun i hi _ => EvalR.below he i hi
  | letdP _ => intro _ _ _; rfl
  | scopeDIn _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.scopeD ht)
  | scopeDEnd _ _ | scopeDDrain _ | scopeDEmpty _ => intro _ _ _; rfl
  | scopeDMoved _ => intro _ _ _; rfl
  | scopeDP _ _ _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.scopeD ht)
  | scopeDPDrain _ _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.scopeD ht)
  | scopeLPD _ _ _ _ _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.scopeL ht)
  | scopeDPMoved _ _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.scopeD ht)
  | withLock _ _ _ => intro _ _ _; rfl
  | reap _ _ _ => intro _ _ _; rfl
  | scopeLIn _ ih => exact fun i hi hnt => ih i hi fun ht => hnt (.scopeL ht)
  | scopeLSkip hrl =>
    cases hrl with
    | put _ _ _ => intro _ _ _; rfl
    | drop _ _ hx hd =>
      exact fun i _ hnt => DropSlot.other hd fun T hT hm => hnt (.scopeLEnd (hx.trans (congrArg some hT)) hm)
  | scopeLFail _ _ => intro _ _ _; rfl
  | scopeLP hs hrl ih =>
    intro i hi hnt
    rw [← ih i hi fun ht => hnt (.scopeL ht)]
    cases hrl with
    | put _ _ _ => rfl
    | drop _ _ hx hd =>
      exact DropSlot.other hd fun T hT hm => hnt (.scopeLUnwind hs (hx.trans (congrArg some hT)) hm)

/-! ### The statement -/

/-- **A step's footprint is the step's** (AGORA-1071).  `a'` is another
    address map that agrees with the store's on what the step touches
    (`Touch`), on the fresh addresses and on the lock blocks' payloads.  Then
    the step is a step from `a'` too, to the same result: the same outcome
    and bindings, and an address map that is the step's own where `a'`
    agreed and `a'` where it did not.  What happens at an address off the
    footprint does not reach the step. -/
theorem Step.adequate {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) (hb : BorFree m)
    {a' : Nat → Bool} (hfoot : ∀ i w, Touch P m s i w → a' i = m.alloc i)
    (hfresh : ∀ i, m.nid ≤ i → a' i = m.alloc i)
    (hpay : ∀ k bl, m.blk k = some bl → bl.kind = .lock → ∀ i ∈ bl.tree.ids, a' i = m.alloc i) :
    ∃ r1, Step P { m with alloc := a' } s r1 ∧ ResMix (fun i => a' i != m.alloc i) a' r r1 := by
  have hoff : ∀ {i : Nat}, a' i = m.alloc i → (fun i => a' i != m.alloc i) i = false := by
    intro i hi; simp [hi]
  have hpatch : patch (fun i => a' i != m.alloc i) a' m.alloc = a' := by
    funext i
    by_cases hi : a' i = m.alloc i
    · rw [patch_off (hoff hi), hi]
    · exact patch_on (by simp [hi])
  have := Step.mix (D := fun i => a' i != m.alloc i) (b := a') h hb
    (fun i w ht => hoff (hfoot i w ht)) (fun i hi => hoff (hfresh i hi))
    (fun k bl hk hl i hi => hoff (hpay k bl hk hl i hi))
  rwa [hpatch] at this

theorem ResMix.mem {D b : Nat → Bool} {r r1 : Res} (h : ResMix D b r r1) :
    r1.mem = { r.mem with alloc := patch D b r.mem.alloc } := by
  cases r <;> cases r1
  · exact h.1
  · exact (h : False).elim
  · exact (h : False).elim
  · exact h

/-- `Step.adequate`, said of the stores alone: the step from `a'` leaves the
    same bindings and blocks, and an address map that is the step's own
    where `a'` agreed with the store's and `a'` where it did not. -/
theorem Step.adequate_mem {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) (hb : BorFree m)
    {a' : Nat → Bool} (hfoot : ∀ i w, Touch P m s i w → a' i = m.alloc i)
    (hfresh : ∀ i, m.nid ≤ i → a' i = m.alloc i)
    (hpay : ∀ k bl, m.blk k = some bl → bl.kind = .lock → ∀ i ∈ bl.tree.ids, a' i = m.alloc i) :
    ∃ r1, Step P { m with alloc := a' } s r1 ∧ r1.mem.st = r.mem.st ∧ r1.mem.blk = r.mem.blk ∧
      (∀ i, a' i = m.alloc i → r1.mem.alloc i = r.mem.alloc i) ∧
      (∀ i, a' i ≠ m.alloc i → r1.mem.alloc i = a' i) := by
  obtain ⟨r1, h1, hm⟩ := Step.adequate h hb hfoot hfresh hpay
  have he := ResMix.mem hm
  refine ⟨r1, h1, by rw [he], by rw [he], fun i hi => ?_, fun i hi => ?_⟩
  · rw [he]; exact patch_off (D := fun i => a' i != m.alloc i) (by simp [hi])
  · rw [he]; exact patch_on (D := fun i => a' i != m.alloc i) (by simp [hi])

/-- ... and **what a step changes of the address map is in its write
    footprint, or fresh.** -/
theorem Step.writes {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) (hb : BorFree m) :
    ∀ i, r.mem.alloc i ≠ m.alloc i → Touch P m s i true ∨ m.nid ≤ i := by
  intro i hne
  by_cases hlt : i < m.nid
  · exact .inl (Classical.byContradiction fun hnt => hne (Step.unwritten h hb i hlt hnt))
  · exact .inr (by omega)

/-! ### Atomic words (AGORA-1071)

A scalar module global is an `Atomic` word (`StmtT.loadGlobal`,
`storeGlobal`), which the runtime reads and writes with relaxed atomics.
The model does not ask those accesses to be sequentially consistent: an
operation's answer is any number, and its word is no address. -/

/-- **An atomic operation answers any number**: if it has an answer, it has
    every other, to the same store.  So what is proved of the model's runs
    is proved for every value a load can return, an out-of-order one on a
    weakly ordered machine included. -/
theorem EvalR.atomic_any {m m' : Mem} {op : AOp} {a : Var} {e1 e2 : Expr} {v : Val} {o : Bool}
    (h : EvalR m (.atomic op a e1 e2) (.ok v o m')) (w : Nat) :
    EvalR m (.atomic op a e1 e2) (.ok (.int w) false m') := by
  cases h with
  | atomic hy hk h1 h2 hnv => exact .atomic hy hk h1 h2 hnv

/-- **An atomic operation touches no address but what its operands read**:
    the word it reads and writes is its block's, one atomic instruction of
    the runtime's (the trusted base), so it is in no `Race`. -/
theorem RTouch.atomic_inv {m : Mem} {op : AOp} {a : Var} {e1 e2 : Expr} {i : Nat} {w : Bool}
    (h : RTouch m (.atomic op a e1 e2) i w) : w = false ∧ (EReads m e1 i ∨ EReads m e2 i) := by
  cases h with
  | atomicL he => exact ⟨rfl, .inl he⟩
  | atomicR he => exact ⟨rfl, .inr he⟩

end A3

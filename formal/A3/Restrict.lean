module

public import A3.Owned

@[expose] public section

/-! A3.0 — the downward frame lemma: a step on the shared address space is
a step on the thread's own part of it.

Every check A2's step makes on `alloc` is on an address of a tree an owned
slot holds, or (A3.1) of a live block's payload: `VecOf` is a binding's own
node or a node `NodeAt` finds in an owned tree or a payload, `DataAt`
searches the same, `pop` and `push` read the binding's own node, and a drop
or a `free` releases an owned tree.  A part those trees avoid (`Avoids`) and
that holds no payload address (`PayOff`) holds none of these addresses, so
taking it out of `alloc` changes no check.  The addresses a step allocates are past
every address of the part (`FreshFrom`), so allocating commutes with taking
it out.  The result is the full step's without the part: the same bindings,
`nid` and `nv`, and the same statement but for the one store a step keeps,
a `recover` frame's (`Step.letrec`), which remembers the smaller address
space (`GhostRel`). -/

namespace A3
open A2

/-! ### The address space without a part -/

theorem minus_true {a a2 : Nat → Bool} {i : Nat} (h : a i = true) (h2 : a2 i = false) :
    minus a a2 i = true := by
  simp [minus, h, h2]

theorem of_minus_true {a a2 : Nat → Bool} {i : Nat} (h : minus a a2 i = true) : a i = true := by
  simp only [minus, Bool.and_eq_true] at h
  exact h.1

/-- Freeing an address commutes with taking a part out. -/
theorem minus_upd_false (a a2 : Nat → Bool) (k : Nat) :
    minus (upd a k false) a2 = upd (minus a a2) k false := by
  funext i
  by_cases hi : i = k
  · subst hi; simp [minus, upd]
  · simp [minus, upd, hi]

/-- Allocating an address outside the part commutes with taking it out. -/
theorem minus_upd_true {a a2 : Nat → Bool} {k : Nat} (hk : a2 k = false) :
    minus (upd a k true) a2 = upd (minus a a2) k true := by
  funext i
  by_cases hi : i = k
  · subst hi; simp [minus, upd, hk]
  · simp [minus, upd, hi]

/-! ### Each part of a step -/

/-- The vector a binding names is in an owned tree: both of its addresses
    are live on the own part. -/
theorem VecOf.restrict {m : Mem} {x : Var} {t : Ty} {c d : Nat} {es : List Val}
    (h : VecOf m x t c d es) {a2 : Nat → Bool} (hav : Avoids m a2) (hp : PayOff m a2) :
    VecOf { m with alloc := minus m.alloc a2 } x t c d es := by
  obtain ⟨hc, hd, hx⟩ := h
  have ho : a2 c = false ∧ a2 d = false := by
    rcases hx with hx | ⟨_, ⟨y, u, hy, hs, _⟩ | ⟨k, bl, hk, hs, _⟩⟩
    · exact ⟨hav c (OwnedId.of_slot hx (by simp)), hav d (OwnedId.of_slot hx (by simp))⟩
    · exact ⟨hav c (OwnedId.of_slot hy (hs.ids c (by simp))), hav d (OwnedId.of_slot hy (hs.ids d (by simp)))⟩
    · exact ⟨hp c (.inr ⟨k, bl, hk, hs.ids c (by simp)⟩), hp d (.inr ⟨k, bl, hk, hs.ids d (by simp)⟩)⟩
  exact ⟨minus_true hc ho.1, minus_true hd ho.2, hx⟩

/-- The node a binding names is in an owned tree: its addresses are live
    on the own part. -/
theorem NodeOf.restrict {m : Mem} {x o : Var} {T : Val} {t : Ty} {c d : Nat} {es : List Val}
    (h : NodeOf m x o T t c d es) {a2 : Nat → Bool} (hav : Avoids m a2) :
    NodeOf { m with alloc := minus m.alloc a2 } x o T t c d es :=
  ⟨minus_true h.1 (hav c (OwnedId.of_slot h.2.2.1 (h.sub.ids c (by simp)))),
   minus_true h.2.1 (hav d (OwnedId.of_slot h.2.2.1 (h.sub.ids d (by simp)))), h.2.2.1, h.2.2.2⟩

theorem Eval.restrict {m : Mem} {e : Expr} {n : Nat} (h : Eval m e n) {a2 : Nat → Bool}
    (hav : Avoids m a2) (hp : PayOff m a2) : Eval { m with alloc := minus m.alloc a2 } e n := by
  induction h with
  | lit => exact .lit
  | var hx => exact .var hx
  | add _ _ ih1 ih2 => exact .add ih1 ih2
  | lt _ _ ih1 ih2 => exact .lt ih1 ih2
  | dec _ ih => exact .dec ih
  | len hv => exact .len (VecOf.restrict hv hav hp)
  | slen hx => exact .slen hx
  | isl hx => exact .isl hx
  | isr hx => exact .isr hx
  | any => exact .any

theorem TakeVal.restrict {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) (a2 : Nat → Bool) :
    TakeVal { m with alloc := minus m.alloc a2 } y v { m1 with alloc := minus m1.alloc a2 } := by
  cases h with
  | own hy => exact .own hy
  | bor hy hnc => exact .bor hy hnc

mutual
/-- Freeing a tree none of whose addresses is in the part frees it on the
    own part. -/
theorem Frees.restrict {a a' : Nat → Bool} {T : Val} (h : Frees a T a') {a2 : Nat → Bool}
    (hT : ∀ i ∈ T.ids, a2 i = false) : Frees (minus a a2) T (minus a' a2) := by
  match h with
  | .int => exact .int
  | .view => exact .view
  | .arc => exact .arc
  | .lk => exact .lk
  | .cell => exact .cell
  | @Frees.node _ _ _ c d _ hc hd hl =>
    have hdc : d ≠ c := by
      intro e; subst e; simp [upd] at hd
    refine .node (minus_true hc (hT c (by simp))) ?_ ?_
    · rw [upd_ne _ _ hdc] at hd ⊢
      exact minus_true hd (hT d (by simp))
    · have h1 := FreesL.restrict hl (a2 := a2) fun i hi => hT i (by simp [hi])
      rwa [minus_upd_false, minus_upd_false] at h1
  | .pair h1 h2 =>
    exact .pair (Frees.restrict h1 fun i hi => hT i (by simp [hi]))
      (Frees.restrict h2 fun i hi => hT i (by simp [hi]))
  | .inl h1 => exact .inl (Frees.restrict h1 fun i hi => hT i (by simpa using hi))
  | .inr h1 => exact .inr (Frees.restrict h1 fun i hi => hT i (by simpa using hi))
  | .pkg h1 => exact .pkg (Frees.restrict h1 fun i hi => hT i (by simpa using hi))
theorem FreesL.restrict {a a' : Nat → Bool} {es : List Val} (h : FreesL a es a') {a2 : Nat → Bool}
    (hT : ∀ i ∈ idsL es, a2 i = false) : FreesL (minus a a2) es (minus a' a2) := by
  match h with
  | .nil => exact .nil
  | .cons h1 h2 =>
    exact .cons (Frees.restrict h1 fun i hi => hT i (by simp [hi]))
      (FreesL.restrict h2 fun i hi => hT i (by simp [hi]))
end

/-- `r1` is the evaluation `r` on the thread's own part: the same outcome,
    value and ownership, and the store without the addresses of `a2`. -/
def RResDown (a2 : Nat → Bool) : RRes → RRes → Prop
  | .ok v o m, .ok v1 o1 m1 => v1 = v ∧ o1 = o ∧ m1 = { m with alloc := minus m.alloc a2 }
  | .panic, .panic => True
  | _, _ => False

/-- **Evaluating a right-hand side** on the own part: every address it
    checks is owned, and `new` allocates past the part. -/
theorem EvalR.restrict {m : Mem} {r : Rhs} {res : RRes} (h : EvalR m r res) {a2 : Nat → Bool}
    (hav : Avoids m a2) (_hb : BorFree m) (hp : PayOff m a2) (hf : FreshFrom a2 m.nid) :
    ∃ res1, EvalR { m with alloc := minus m.alloc a2 } r res1 ∧ RResDown a2 res res1 := by
  cases h with
  | expr he => exact ⟨_, .expr (Eval.restrict he hav hp), rfl, rfl, rfl⟩
  | @new t es hes =>
    have h1 : EvalR { m with alloc := minus m.alloc a2 } (.new t)
        (.ok (.node t m.nid (m.nid + 1) es) true
          { m with alloc := upd (upd (minus m.alloc a2) m.nid true) (m.nid + 1) true,
                   nid := m.nid + 2 }) := .new hes
    rw [← minus_upd_true (hf m.nid (Nat.le_refl _)), ← minus_upd_true (hf (m.nid + 1) (by omega))]
      at h1
    exact ⟨_, h1, rfl, rfl, rfl⟩
  | @slit bs hfr =>
    -- AGORA-980: a static literal's node is past the part, as `new`'s
    have h1 : EvalR { m with alloc := minus m.alloc a2 } (.slit bs)
        (.ok (.view (m.nid + 1) 0 bs.length) false
          { m with alloc := upd (upd (minus m.alloc a2) m.nid true) (m.nid + 1) true, nid := m.nid + 3,
                   blk := upd m.blk (m.nid + 2)
                     (some ⟨.vec .int, .static, some (.node .int m.nid (m.nid + 1) (bs.map .int))⟩) }) :=
      .slit hfr
    rw [← minus_upd_true (hf m.nid (Nat.le_refl _)), ← minus_upd_true (hf (m.nid + 1) (by omega))]
      at h1
    exact ⟨_, h1, rfl, rfl, rfl⟩
  | moveOwn hy => exact ⟨_, .moveOwn hy, rfl, rfl, rfl⟩
  | fold hy => exact ⟨_, .fold hy, rfl, rfl, rfl⟩
  | @take y t c d es hy =>
    -- Agora #826: the fresh empty `Vec` is past the part, as `new`'s
    have h1 : EvalR { m with alloc := minus m.alloc a2 } (.take y)
        (.ok (.node t c d es) true
          (Mem.set { m with alloc := upd (upd (minus m.alloc a2) m.nid true) (m.nid + 1) true, nid := m.nid + 2 }
            y ⟨true, some (.node t m.nid (m.nid + 1) [])⟩)) := .take hy
    rw [← minus_upd_true (hf m.nid (Nat.le_refl _)), ← minus_upd_true (hf (m.nid + 1) (by omega))]
      at h1
    exact ⟨_, h1, rfl, rfl, rfl⟩
  | copy hy => exact ⟨_, .copy hy, rfl, rfl, rfl⟩
  | borrowOwn hy => exact ⟨_, .borrowOwn hy, rfl, rfl, rfl⟩
  | borrowBor hy => exact ⟨_, .borrowBor hy, rfl, rfl, rfl⟩
  | lent hy hz => exact ⟨_, .lent hy hz, rfl, rfl, rfl⟩
  | «at» hn hv he => exact ⟨_, .at hn (VecOf.restrict hv hav hp) (Eval.restrict he hav hp), rfl, rfl, rfl⟩
  | atOOB hv he hn => exact ⟨_, .atOOB (VecOf.restrict hv hav hp) (Eval.restrict he hav hp) hn, trivial⟩
  | view hv => exact ⟨_, .view (VecOf.restrict hv hav hp), rfl, rfl, rfl⟩
  | @sat y i t d o l n c es hn hy he hl hd hda =>
    have ho : a2 d = false := by
      rcases hda with ⟨x, u, hx, hs, _⟩ | ⟨k, bl, hk, hs, _⟩
      · exact hav d (OwnedId.of_slot hx (hs.ids d (by simp)))
      · exact hp d (.inr ⟨k, bl, hk, hs.ids d (by simp)⟩)
    exact ⟨_, .sat hn hy (Eval.restrict he hav hp) hl (minus_true hd ho) hda, rfl, rfl, rfl⟩
  | satOOB hy he hn => exact ⟨_, .satOOB hy (Eval.restrict he hav hp) hn, trivial⟩
  | pop hy hc hd =>
    exact ⟨_, .pop hy (minus_true hc (hav _ (OwnedId.of_slot hy (by simp))))
      (minus_true hd (hav _ (OwnedId.of_slot hy (by simp)))), rfl, rfl, rfl⟩
  | remove hn hy hc hd he =>
    exact ⟨_, .remove hn hy (minus_true hc (hav _ (OwnedId.of_slot hy (by simp))))
      (minus_true hd (hav _ (OwnedId.of_slot hy (by simp)))) (Eval.restrict he hav hp), rfl, rfl, rfl⟩
  | @splitOff y idx t c d n es hT hac had hn =>
    have h1 : EvalR { m with alloc := minus m.alloc a2 } (.splitOff y idx)
        (.ok (.node t m.nid (m.nid + 1) (es.drop n)) true
          (Mem.set { m with alloc := upd (upd (minus m.alloc a2) m.nid true) (m.nid + 1) true, nid := m.nid + 2 }
            y ⟨true, some (.node t c d (es.take n))⟩)) :=
      .splitOff hT (minus_true hac (hav _ (OwnedId.of_slot hT (by simp [ids_node]))))
        (minus_true had (hav _ (OwnedId.of_slot hT (by simp [ids_node])))) (Eval.restrict hn hav hp)
    rw [← minus_upd_true (hf m.nid (Nat.le_refl _)), ← minus_upd_true (hf (m.nid + 1) (by omega))]
      at h1
    exact ⟨_, h1, rfl, rfl, rfl⟩
  | popEmpty hy => exact ⟨_, .popEmpty hy, trivial⟩
  | removeOOB hy he hl => exact ⟨_, .removeOOB hy (Eval.restrict he hav hp) hl, trivial⟩
  | pair h1 h2 => exact ⟨_, .pair (TakeVal.restrict h1 a2) (TakeVal.restrict h2 a2), rfl, rfl, rfl⟩
  | fst hy => exact ⟨_, .fst hy, rfl, rfl, rfl⟩
  | snd hy => exact ⟨_, .snd hy, rfl, rfl, rfl⟩
  | field hy hp hx => exact ⟨_, .field hy hp hx, rfl, rfl, rfl⟩
  | inl h1 => exact ⟨_, .inl (TakeVal.restrict h1 a2), rfl, rfl, rfl⟩
  | inr h1 => exact ⟨_, .inr (TakeVal.restrict h1 a2), rfl, rfl, rfl⟩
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
  | pack h1 => exact ⟨_, .pack (TakeVal.restrict h1 a2), rfl, rfl, rfl⟩
  | arcNew h1 hfr => exact ⟨_, .arcNew (TakeVal.restrict h1 a2) hfr, rfl, rfl, rfl⟩
  | lockNew h1 hfr hck => exact ⟨_, .lockNew (TakeVal.restrict h1 a2) hfr hck, rfl, rfl, rfl⟩
  | cellNew h1 hfr hck => exact ⟨_, .cellNew (TakeVal.restrict h1 a2) hfr hck, rfl, rfl, rfl⟩
  -- A3.5's second cut: the crossing check reads the slots only
  | lockNewFail h1 hck => exact ⟨_, .lockNewFail (TakeVal.restrict h1 a2) hck, trivial⟩
  | cellNewFail h1 hck => exact ⟨_, .cellNewFail (TakeVal.restrict h1 a2) hck, trivial⟩
  | chanSendFail h1 hck => exact ⟨_, .chanSendFail (TakeVal.restrict h1 a2) hck, trivial⟩
  | chanRecvFail hy hk hck => exact ⟨_, .chanRecvFail hy hk hck, trivial⟩
  | lockRestoreFail h1 hck => exact ⟨_, .lockRestoreFail (TakeVal.restrict h1 a2) hck, trivial⟩
  | arcClone hy => exact ⟨_, .arcClone hy, rfl, rfl, rfl⟩
  | dup hy => exact ⟨_, .dup hy, rfl, rfl, rfl⟩
  | lockClone hy => exact ⟨_, .lockClone hy, rfl, rfl, rfl⟩
  | cellClone hy ho => exact ⟨_, .cellClone hy ho, rfl, rfl, rfl⟩
  | atomic hy hk h1 h2 hnv =>
    exact ⟨_, .atomic hy hk (Eval.restrict h1 hav hp) (Eval.restrict h2 hav hp) hnv, rfl, rfl, rfl⟩
  -- A3.4: the queue's addresses are the channel's payload's; what a send to a
  -- closed channel drops is the thread's own
  | @chanSend _ _ _ k _ _ _ _ _ _ _ hy h1 hk hc hd hnv hck =>
    have hk0 := hk
    rw [TakeVal.blk h1] at hk0
    exact ⟨_, .chanSend hy (TakeVal.restrict h1 a2) hk (minus_true hc (hp _ (.inl ⟨_, _, hk0, by simp [Blk.tree]⟩)))
      (minus_true hd (hp _ (.inl ⟨_, _, hk0, by simp [Blk.tree]⟩))) hnv hck, rfl, rfl, rfl⟩
  | chanSendClosed hy h1 hk ht hfr hck =>
    exact ⟨_, .chanSendClosed hy (TakeVal.restrict h1 a2) hk ht hfr hck, rfl, rfl, rfl⟩
  | chanRecv hy hk hc hd hnv hck =>
    exact ⟨_, .chanRecv hy hk (minus_true hc (hp _ (.inl ⟨_, _, hk, by simp [Blk.tree]⟩)))
      (minus_true hd (hp _ (.inl ⟨_, _, hk, by simp [Blk.tree]⟩))) hnv hck, rfl, rfl, rfl⟩
  | chanRecvNone hy hk hc hw =>
    exact ⟨_, .chanRecvNone hy hk (minus_true hc (hp _ (.inl ⟨_, _, hk, by simp [Blk.tree]⟩))) hw, rfl, rfl, rfl⟩
  | chanClose hy hk hnv => exact ⟨_, .chanClose hy hk hnv, rfl, rfl, rfl⟩
  | arcGet hy hk => exact ⟨_, .arcGet hy hk, rfl, rfl, rfl⟩
  | rwRead hy hk hfr => exact ⟨_, .rwRead hy hk hfr, rfl, rfl, rfl⟩
  | rwTryRead hy hk hfr => exact ⟨_, .rwTryRead hy hk hfr, rfl, rfl, rfl⟩
  | rwTryReadNone hy hk => exact ⟨_, .rwTryReadNone hy hk, rfl, rfl, rfl⟩
  | rwTryWrite hy hk hnv => exact ⟨_, .rwTryWrite hy hk hnv, rfl, rfl, rfl⟩
  | rwTryWriteNone hy hw => exact ⟨_, .rwTryWriteNone hy hw, rfl, rfl, rfl⟩
  | glob hg hf => exact ⟨_, .glob hg hf, rfl, rfl, rfl⟩
  | globP hg => exact ⟨_, .globP hg, trivial⟩
  -- A3.2's second cut: a take and a restore check no address
  | lockTake hy hk hnv => exact ⟨_, .lockTake hy hk hnv, rfl, rfl, rfl⟩
  | lockRestore hy h1 hk htk hck =>
    exact ⟨_, .lockRestore hy (TakeVal.restrict h1 a2) hk htk hck, rfl, rfl, rfl⟩
  | lockRestoreP hy hk => exact ⟨_, .lockRestoreP hy hk, trivial⟩
  | lockRestoreHeld hy hk htk => exact ⟨_, .lockRestoreHeld hy hk htk, trivial⟩

theorem EvalR.restrict_ok {m m1 : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m1))
    {a2 : Nat → Bool} (hav : Avoids m a2) (hb : BorFree m) (hp : PayOff m a2) (hf : FreshFrom a2 m.nid) :
    EvalR { m with alloc := minus m.alloc a2 } r (.ok v o { m1 with alloc := minus m1.alloc a2 }) := by
  obtain ⟨res1, h1, hd⟩ := EvalR.restrict h hav hb hp hf
  cases res1 with
  | ok v1 o1 m2 => obtain ⟨rfl, rfl, rfl⟩ := hd; exact h1
  | panic => exact (hd : False).elim

theorem EvalR.restrict_panic {m : Mem} {r : Rhs} (h : EvalR m r .panic) {a2 : Nat → Bool}
    (hav : Avoids m a2) (hb : BorFree m) (hp : PayOff m a2) (hf : FreshFrom a2 m.nid) :
    EvalR { m with alloc := minus m.alloc a2 } r .panic := by
  obtain ⟨res1, h1, hd⟩ := EvalR.restrict h hav hb hp hf
  cases res1 with
  | ok _ _ _ => exact (hd : False).elim
  | panic => exact h1

/-- Binding parameters reads and writes bindings only. -/
theorem BindParams.restrict {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat}
    (h : BindParams m ps as base i m') (a2 : Nat → Bool) :
    BindParams { m with alloc := minus m.alloc a2 } ps as base i
      { m' with alloc := minus m'.alloc a2 } := by
  induction h with
  | nil => exact .nil
  | inp ha hl _ ih => exact .inp ha hl ih
  | sink ha _ ih => exact .sink ha ih
  | inout _ ih => exact .inout ih

/-- Dropping a slot of `m`, on the own part: an owned slot's tree is one of
    `m`'s owned trees. -/
theorem DropSlot.restrict {m : Mem} {x : Var} {sl : Slot} {a' : Nat → Bool} (hx : m.st x = some sl)
    (h : DropSlot m.alloc sl a') {a2 : Nat → Bool} (hav : Avoids m a2) :
    DropSlot (minus m.alloc a2) sl (minus a' a2) := by
  cases h with
  | owned hf => exact .owned (Frees.restrict hf fun i hi => hav i (OwnedId.of_slot hx hi))
  | moved => exact .moved
  | borrowed => exact .borrowed

theorem ResDown.ok_inv {a2 : Nat → Bool} {m : Mem} {s : Stmt} {r1 : Res}
    (h : ResDown a2 (.ok m s) r1) :
    ∃ s1, r1 = .ok { m with alloc := minus m.alloc a2 } s1 ∧ GhostRel s1 s := by
  cases r1 with
  | ok m1 s1 => obtain ⟨rfl, hg⟩ := h; exact ⟨s1, rfl, hg⟩
  | panic _ => exact (h : False).elim

theorem ResDown.panic_inv {a2 : Nat → Bool} {m : Mem} {r1 : Res} (h : ResDown a2 (.panic m) r1) :
    r1 = .panic { m with alloc := minus m.alloc a2 } := by
  cases r1 with
  | ok _ _ => exact (h : False).elim
  | panic m1 => exact congrArg Res.panic h

/-! ### A step -/

/-- **The downward frame lemma**: take out of the address space a part that
    the store's owned trees avoid and that holds no fresh address, and a
    step is still a step, to the same result without the part. -/
theorem Step.restrict {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) {a2 : Nat → Bool}
    (hav : Avoids m a2) (hb : BorFree m) (hp : PayOff m a2) (hf : FreshFrom a2 m.nid) :
    ∃ r1, Step P { m with alloc := minus m.alloc a2 } s r1 ∧ ResDown a2 r r1 := by
  induction h with
  | seqSkip => exact ⟨_, .seqSkip, rfl, .refl _⟩
  | seqL _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain ⟨s1, rfl, hg⟩ := ResDown.ok_inv hd
    exact ⟨_, .seqL h1, rfl, .seq _ hg⟩
  | seqP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain rfl := ResDown.panic_inv hd
    exact ⟨_, .seqP h1, rfl⟩
  | letv hx he => exact ⟨_, .letv hx (EvalR.restrict_ok he hav hb hp hf), rfl, .refl _⟩
  | letvP he => exact ⟨_, .letvP (EvalR.restrict_panic he hav hb hp hf), rfl⟩
  | letvU hx => exact ⟨_, .letvU hx, rfl, .refl _⟩
  | letcall hP hx hbp => exact ⟨_, .letcall hP hx (BindParams.restrict hbp a2), rfl, .refl _⟩
  | scopeSkip hx hd => exact ⟨_, .scopeSkip hx (DropSlot.restrict hx hd hav), rfl, .refl _⟩
  | scopeIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain ⟨s1, rfl, hg⟩ := ResDown.ok_inv hd
    exact ⟨_, .scopeIn h1, rfl, .scope _ hg⟩
  | scopeP hs hx hd ih =>
    obtain ⟨r1, h1, hd'⟩ := ih
    obtain rfl := ResDown.panic_inv hd'
    exact ⟨_, .scopeP h1 hx (DropSlot.restrict hx hd (Step.avoids hs hb hav hf hp)), rfl⟩
  | rbindSkip hp => exact ⟨_, .rbindSkip hp, rfl, .refl _⟩
  | rbindIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain ⟨s1, rfl, hg⟩ := ResDown.ok_inv hd
    exact ⟨_, .rbindIn h1, rfl, .rbind _ hg⟩
  | rbindP _ hp ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain rfl := ResDown.panic_inv hd
    exact ⟨_, .rbindP h1 hp, rfl⟩
  | frozenSkip => exact ⟨_, .frozenSkip, rfl, .refl _⟩
  | blockSkip => exact ⟨_, .blockSkip, rfl, .refl _⟩
  | blockExit he => exact ⟨_, .blockExit he, rfl, .refl _⟩
  | loop => exact ⟨_, .loop, rfl, .refl _⟩
  | frozenIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain ⟨s1, rfl, hg⟩ := ResDown.ok_inv hd
    exact ⟨_, .frozenIn h1, rfl, .frozen _ _ hg⟩
  | blockIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain ⟨s1, rfl, hg⟩ := ResDown.ok_inv hd
    exact ⟨_, .blockIn h1, rfl, .block hg⟩
  | frozenP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain rfl := ResDown.panic_inv hd
    exact ⟨_, .frozenP h1, rfl⟩
  | blockP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain rfl := ResDown.panic_inv hd
    exact ⟨_, .blockP h1, rfl⟩
  | giveIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain ⟨s1, rfl, hg⟩ := ResDown.ok_inv hd
    exact ⟨_, .giveIn h1, rfl, .give hg⟩
  | giveSkip => exact ⟨_, .giveSkip, rfl, .refl _⟩
  | giveP _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain rfl := ResDown.panic_inv hd
    exact ⟨_, .giveP h1, rfl⟩
  | assign hx he hx1 hd =>
    exact ⟨_, .assign hx (EvalR.restrict_ok he hav hb hp hf) hx1
      (DropSlot.restrict hx1 hd (EvalR.avoids he hb hav hf).1), rfl, .refl _⟩
  | assignP he => exact ⟨_, .assignP (EvalR.restrict_panic he hav hb hp hf), rfl⟩
  | iteT he hn => exact ⟨_, .iteT (Eval.restrict he hav hp) hn, rfl, .refl _⟩
  | iteF he => exact ⟨_, .iteF (Eval.restrict he hav hp), rfl, .refl _⟩
  | «while» => exact ⟨_, .while, rfl, .refl _⟩
  | push ht hx hc hd =>
    have hav1 := (TakeVal.avoids ht hb hav).1
    exact ⟨_, .push (TakeVal.restrict ht a2) hx (minus_true hc (hav1 _ (OwnedId.of_slot hx (by simp))))
      (minus_true hd (hav1 _ (OwnedId.of_slot hx (by simp)))), rfl, .refl _⟩
  | withElem hn hv hc hd he hx =>
    exact ⟨_, .withElem hn hv (minus_true hc (hav _ (OwnedId.of_slot hv (by simp))))
      (minus_true hd (hav _ (OwnedId.of_slot hv (by simp)))) (Eval.restrict he hav hp) hx, rfl, .refl _⟩
  | withElemOOB hv hc he hle =>
    exact ⟨_, .withElemOOB hv (minus_true hc (hav _ (OwnedId.of_slot hv (by simp))))
      (Eval.restrict he hav hp) hle, rfl⟩
  | takeB hlt he hn hy hr =>
    exact ⟨_, .takeB hlt (Eval.restrict he hav hp) (NodeOf.restrict hn hav) hy hr, rfl, .refl _⟩
  | takeBOOB he hn hle =>
    exact ⟨_, .takeBOOB (Eval.restrict he hav hp) (NodeOf.restrict hn hav) hle, rfl⟩
  | insert he ht hx hc hd =>
    have hav1 := (TakeVal.avoids ht hb hav).1
    exact ⟨_, .insert (Eval.restrict he hav hp) (TakeVal.restrict ht a2) hx
      (minus_true hc (hav1 _ (OwnedId.of_slot hx (by simp))))
      (minus_true hd (hav1 _ (OwnedId.of_slot hx (by simp)))), rfl, .refl _⟩
  | @pushRealloc m1 x y v t c d es ht hx hc hd =>
    have hav1 := (TakeVal.avoids ht hb hav).1
    have h1 : Step P { m with alloc := minus m.alloc a2 } (.push x y)
        (.ok ({ m1 with alloc := upd (upd (minus m1.alloc a2) d false) m1.nid true,
                        nid := m1.nid + 1 }.set x ⟨true, some (.node t c m1.nid (es ++ [v]))⟩) .skip) :=
      .pushRealloc (TakeVal.restrict ht a2) hx (minus_true hc (hav1 _ (OwnedId.of_slot hx (by simp))))
        (minus_true hd (hav1 _ (OwnedId.of_slot hx (by simp))))
    rw [← minus_upd_false m1.alloc a2 d, ← minus_upd_true (hf m1.nid (TakeVal.grows ht).nid)] at h1
    exact ⟨_, h1, rfl, .refl _⟩
  | free hx hfr =>
    exact ⟨_, .free hx (Frees.restrict hfr fun i hi => hav i (OwnedId.of_slot hx hi)), rfl, .refl _⟩
  | editPush ht hn hr =>
    have hav1 := (TakeVal.avoids ht hb hav).1
    exact ⟨_, .editPush (TakeVal.restrict ht a2) (NodeOf.restrict hn hav1) hr, rfl, .refl _⟩
  | @editPushRealloc m1 b x y o v T T' t c d es ht hn hr =>
    have hav1 := (TakeVal.avoids ht hb hav).1
    have h1 : Step P { m with alloc := minus m.alloc a2 } (.edit b x (.push y))
        (.ok ({ m1 with alloc := upd (upd (minus m1.alloc a2) d false) m1.nid true,
                        nid := m1.nid + 1 }.set o ⟨true, some T'⟩) .skip) :=
      .editPushRealloc (TakeVal.restrict ht a2) (NodeOf.restrict hn hav1) hr
    rw [← minus_upd_false m1.alloc a2 d, ← minus_upd_true (hf m1.nid (TakeVal.grows ht).nid)] at h1
    exact ⟨_, h1, rfl, .refl _⟩
  | editTrunc he hn hfr hr =>
    exact ⟨_, .editTrunc (Eval.restrict he hav hp) (NodeOf.restrict hn hav)
      (FreesL.restrict hfr fun i hi => hav i (OwnedId.of_slot hn.2.2.1 (hn.sub.ids i (ids_drop_sub hi))))
      hr, rfl, .refl _⟩
  | editSet hlt he ht hn hfr hr =>
    have hav1 := (TakeVal.avoids ht hb hav).1
    exact ⟨_, .editSet hlt (Eval.restrict he hav hp) (TakeVal.restrict ht a2) (NodeOf.restrict hn hav1)
      (Frees.restrict hfr fun i hi => hav1 i (OwnedId.of_slot hn.2.2.1 (hn.sub.ids i (ids_get_sub hlt hi))))
      hr, rfl, .refl _⟩
  | editSetOOB he ht hn hle hfr =>
    have hav' := TakeVal.avoids ht hb hav
    exact ⟨_, .editSetOOB (Eval.restrict he hav hp) (TakeVal.restrict ht a2) (NodeOf.restrict hn hav'.1) hle
      (Frees.restrict hfr hav'.2), rfl, .refl _⟩
  | panic => exact ⟨_, .panic, rfl⟩
  | waitPanic hw => exact ⟨_, .waitPanic (Waits.of_eq rfl rfl hw), rfl⟩
  | letrec hP hps hx =>
    exact ⟨_, .letrec hP hps hx, rfl,
      .scope _ (.seq _ (.catchR _ rfl rfl rfl rfl (fun _ hi => of_minus_true hi) (.refl _)))⟩
  | catchIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain ⟨s1, rfl, hg⟩ := ResDown.ok_inv hd
    exact ⟨_, .catchIn h1, rfl, .catchR _ rfl rfl rfl rfl (fun _ hi => hi) hg⟩
  | catchSkip => exact ⟨_, .catchSkip, rfl, .refl _⟩
  | unpair hy hx hz hxz => exact ⟨_, .unpair hy hx hz hxz, rfl, .refl _⟩
  | callcE hc hj hP hx hns => exact ⟨_, .callcE hc hj hP hx hns, rfl, .refl _⟩
  | callcD hc hj hP hx hsk => exact ⟨_, .callcD hc hj hP hx hsk, rfl, .refl _⟩
  | callc hc hj hP hx hbp =>
    exact ⟨_, .callc hc hj hP hx (BindParams.restrict hbp a2), rfl, .refl _⟩
  | catchP _ hx ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain rfl := ResDown.panic_inv hd
    exact ⟨_, .catchP h1 hx, rfl, .refl _⟩
  | letd hx he => exact ⟨_, .letd hx (EvalR.restrict_ok he hav hb hp hf), rfl, .refl _⟩
  | letdP he => exact ⟨_, .letdP (EvalR.restrict_panic he hav hb hp hf), rfl⟩
  | scopeDIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain ⟨s1, rfl, hg⟩ := ResDown.ok_inv hd
    exact ⟨_, .scopeDIn h1, rfl, .scopeD _ _ hg⟩
  | scopeDEnd hx hv => exact ⟨_, .scopeDEnd hx hv, rfl, .refl _⟩
  | scopeDDrain hx => exact ⟨_, .scopeDDrain hx, rfl, .refl _⟩
  | scopeDEmpty hx => exact ⟨_, .scopeDEmpty hx, rfl, .refl _⟩
  | scopeDMoved hx => exact ⟨_, .scopeDMoved hx, rfl, .refl _⟩
  | scopeDP _ hx hv ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain rfl := ResDown.panic_inv hd
    exact ⟨_, .scopeDP h1 hx hv, rfl, .refl _⟩
  | scopeDPDrain _ hx ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain rfl := ResDown.panic_inv hd
    exact ⟨_, .scopeDPDrain h1 hx, rfl, .refl _⟩
  | scopeDPMoved _ hx ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain rfl := ResDown.panic_inv hd
    exact ⟨_, .scopeDPMoved h1 hx, rfl⟩
  | scopeLPD _ hck ht hx hng ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain rfl := ResDown.panic_inv hd
    exact ⟨_, .scopeLPD h1 hck ht hx hng, rfl, .refl _⟩
  -- A3.2: taking a lock and giving it back touch no address
  | withLock ha hk hx hnv => exact ⟨_, .withLock ha hk hx hnv, rfl, .refl _⟩
  -- Agora #610: so does reaping an orphan
  | reap hs hk hnc => exact ⟨_, .reap hs hk hnc, rfl, .refl _⟩
  | scopeLIn _ ih =>
    obtain ⟨r1, h1, hd⟩ := ih
    obtain ⟨s1, rfl, hg⟩ := ResDown.ok_inv hd
    exact ⟨_, .scopeLIn h1, rfl, .scopeL _ _ _ hg⟩
  | scopeLSkip hrl hck =>
    cases hrl with
    | put hx hg hk hck' => exact ⟨_, .scopeLSkip (.put hx hg hk hck') hck, rfl, .refl _⟩
    | drop hc hgc hx hd => exact ⟨_, .scopeLSkip (.drop hc hgc hx (DropSlot.restrict hx hd hav)) hck, rfl, .refl _⟩
  | scopeLFail hx hck => exact ⟨_, .scopeLFail hx hck, rfl, .refl _⟩
  | scopeLP hs hrl ih =>
    obtain ⟨r1, h1, hd'⟩ := ih
    obtain rfl := ResDown.panic_inv hd'
    -- A3.3: the payload goes back on the way out, or the slot is dropped
    cases hrl with
    | put hx hg hk hck => exact ⟨_, .scopeLP h1 (.put hx hg hk hck), rfl⟩
    | drop hc hgc hx hd => exact ⟨_, .scopeLP h1 (.drop hc hgc hx (DropSlot.restrict hx hd (Step.avoids hs hb hav hf hp))), rfl⟩

end A3

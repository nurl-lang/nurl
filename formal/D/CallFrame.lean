module

public import A2.Soundness
public import D.Tie
public import D.TieReg

@[expose] public section

/-!
# D9: a call's frame (AGORA-1100, step 2c-iii, first part)

A2 runs a call inline in one store (`A2.callStmt`): the callee's body runs
inside `.frozen z io …`, `z` the caller's variables but the `inout` arguments,
`io` those arguments.
The D graph of the caller is one frame, so the simulation composes a call by
its effect on the caller's frame. That needs to know which caller slots the
callee's run leaves as they were.

A2 proves it inside `A2.preserve` (`A2.Frz`: a typed step keeps every slot of
the list it lends out) but its `A2.preservation` drops it. Here it is kept
(`D.Tie.preservation_frz`) and composed over a run that ends without the
sweep (`A2.Steps0`, `D.Tie.steps0_frz`). A frozen body `.frozen z io s` is typed
with the frame list `F ++ z'` (`A2.StmtT.frozen`, `z'` the part of `z` the
derivation lends; for a call, `A2.Call` builds it with `z' = zN`: the caller's
variables but the `inout` arguments, the roots closures handed to the call may
change and those the callee changes through views). Applied to that typing,
`steps0_frz` keeps every slot of `z'` over the body's run; `steps_frz` does
the same for a run of `A2.Steps`, with the marking sweep after each step and
the reaps that settle it (`settle_frz`).
-/

namespace D.Tie

open A2
/-- Preservation keeping what `preserve` proves of the lent-out list: a typed
    step leaves every slot of `F` as it was (`Frz`). -/
theorem preservation_frz {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) {m m' : Mem} {s' : Stmt} (hcd : MemCodes P m) (hi : A2.Inv m Γ F s)
    (hst : Step P m s (.ok m' s')) (hz : HZ m Γ s) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ A2.Inv m' Γ' F s' ∧ Keep Γ Γ' s s' ∧ HZ m' Γ' s' ∧ Frz F m m' := by
  obtain ⟨Z, hz⟩ := hz
  obtain ⟨Γ', ht', hi', _, hk, hf, Z', hz', _⟩ :=
    preserve (callCase hP) (recCase hP) (cloCase hP) (handCase hP) (srcCase hP) (keptCase hP) ht hcd hi hst Z hz
  exact ⟨Γ', ht', hi', hk, ⟨Z', hz'⟩, hf⟩



/-- **A typed run leaves what is lent out as it was**: every step of a run
    (`Steps0`, the steps without the sweep) from a typed configuration keeps
    the slots of `F` (`preservation_frz`, composed). -/
theorem steps0_frz {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Steps0 P m s (.ok m' s')) : ∀ v ∈ F, m'.st v = m.st v := by
  generalize hr : (Res.ok m' s') = r at hs
  induction hs generalizing Γ with
  | refl => cases hr; exact fun _ _ => rfl
  | step hst _ ih =>
    obtain ⟨Γ', ht', hi', _, hz', hf⟩ := preservation_frz hP ht hcd hi hst hz
    obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
    intro v hv
    rw [ih ht' hcd' hsc' hi' hz' hr v hv, hf v hv]
  | panic _ => cases hr

/-- The reaps that end a step leave what is lent out as it was: each is a
    typed step (`preservation_frz`), and the marking sweep after it changes
    no slot (`Mem.sweepD_st`). The typing is kept too, as `A2.settle_ok`
    keeps it, here without its `Closed`. -/
theorem settle_frz {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Settle P m s m' s') :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ A2.Inv m' Γ' F s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' ∧
      ∀ v ∈ F, m'.st v = m.st v := by
  induction hs generalizing Γ with
  | done _ => exact ⟨Γ, ht, hi, hcd, hsc, hz, fun _ _ => rfl⟩
  | reap hst _ _ ih =>
    obtain ⟨Γ', ht', hi', _, hz', hf⟩ := preservation_frz hP ht hcd hi hst hz
    obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
    obtain ⟨Γ'', ht'', hi'', hcd'', hsc'', hz'', hf'⟩ :=
      ih ht' hcd'.sweepD hsc' hi'.sweepD hz'.sweepD
    refine ⟨Γ'', ht'', hi'', hcd'', hsc'', hz'', fun v hv => ?_⟩
    rw [hf' v hv, Mem.sweepD_st, hf v hv]

/-- **A typed run with the sweep leaves what is lent out as it was**: every
    step of an `A2.Steps` run keeps the slots of `F` (`preservation_frz`), the
    marking sweep after it changes no slot, and neither do the reaps that
    settle it (`settle_frz`). The run ends typed, as `A2.reach_ok` says,
    here without its `Closed`. -/
theorem steps_frz {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Steps P m s (.ok m' s')) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ A2.Inv m' Γ' F s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' ∧
      ∀ v ∈ F, m'.st v = m.st v := by
  generalize hr : (Res.ok m' s') = r at hs
  induction hs generalizing Γ with
  | refl => cases hr; exact ⟨Γ, ht, hi, hcd, hsc, hz, fun _ _ => rfl⟩
  | step hst hse _ ih =>
    obtain ⟨Γ', ht', hi', _, hz', hf⟩ := preservation_frz hP ht hcd hi hst hz
    obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
    obtain ⟨Γ'', ht'', hi'', hcd'', hsc'', hz'', hf'⟩ :=
      settle_frz hP hPc ht' hcd'.sweepD hsc' hi'.sweepD hz'.sweepD hse
    obtain ⟨Γ3, ht3, hi3, hcd3, hsc3, hz3, hf3⟩ := ih ht'' hcd'' hsc'' hi'' hz'' hr
    refine ⟨Γ3, ht3, hi3, hcd3, hsc3, hz3, fun v hv => ?_⟩
    rw [hf3 v hv, hf' v hv, Mem.sweepD_st, hf v hv]
  | panic _ => cases hr

/-! ## The caller's frame over a run that keeps its slots

`FrameRel` reads the store only through the slots of `S` and the liveness of
the addresses they own. A2's own invariant keeps every owned address live
(`HeapOK.alloc`), so a store that keeps the slots of `S` keeps the relation,
whatever it did to the rest of the heap: no lemma about where the callee
allocates or frees is needed. -/

/-- **The frame rule of `FrameRel`**: a store whose slots of `S` are as they
    were, and in which A2's heap invariant holds, relates to the same D
    frame. -/
theorem frameRel_frame {S : List Var} {m m' : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap) (hst : ∀ x ∈ S, m'.st x = m.st x)
    (hh : HeapOK m') : FrameRel S m' fr live ownMap where
  nodup := h.nodup
  liveMade := h.liveMade
  valMade := h.valMade
  outside := h.outside
  addrLive := fun b hb i hi => by
    obtain ⟨x, hx, v, hxv, _, _, hob⟩ := h.held b hb
    have hown : OwnedAt m' x v := by
      show m'.st x = _; rw [hst x hx]; exact hxv
    exact hh.alloc x v hown i (hob ▸ hi)
  addrDisj := h.addrDisj
  ownIff := fun x hx => by rw [hst x hx]; exact h.ownIff x hx
  held := fun b hb => by
    obtain ⟨x, hx, v, hxv, hv, hf, hob⟩ := h.held b hb
    exact ⟨x, hx, v, by rw [hst x hx]; exact hxv, hv, hf, hob⟩
  uniqOwner := h.uniqOwner

/-- **A typed run keeps the frame of what it lends out**: over a run of
    `A2.Steps` typed with the frame list `F`, a D frame related to the store
    on slots `S ⊆ F` stays related, unchanged. For a call's body, typed with
    `F ++ zN` (`A2.Call`), this is the caller's frame on the slots the call
    neither takes, writes nor lets a closure or view change. -/
theorem steps_frameRel {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Steps P m s (.ok m' s')) {S : List Var} (hSF : ∀ x ∈ S, x ∈ F) {fr : D.Fr}
    {live : List Nat} {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap) :
    FrameRel S m' fr live ownMap := by
  obtain ⟨_, _, hi', _, _, _, hf⟩ := steps_frz hP hPc ht hcd hsc hi hz hs
  exact frameRel_frame hr (fun x hx => hf x (hSF x hx)) hi'.heap

/-- A slot that owns a value. -/
def Owns (m : Mem) (x : Var) : Prop := ∃ v, m.st x = some ⟨true, some v⟩

theorem ownIff_split {m : Mem} {x : Var} {P : Val → Prop} {Q : Prop}
    (h1 : ∀ v, m.st x = some ⟨true, some v⟩ → P v) (h2 : ¬ Owns m x → Q) :
    match m.st x with
    | some ⟨true, some v⟩ => P v
    | _ => Q := by
  rcases hx : m.st x with _ | ⟨_ | _, _ | v⟩
  all_goals first
    | exact h1 _ hx
    | exact h2 (fun ⟨v, hv⟩ => by rw [hx] at hv; cases hv)

theorem ownIff_of {m : Mem} {x : Var} {P : Val → Prop} {Q : Prop}
    (h : match m.st x with
      | some ⟨true, some v⟩ => P v
      | _ => Q) :
    (∀ v, m.st x = some ⟨true, some v⟩ → P v) ∧ (¬ Owns m x → Q) := by
  split at h
  · rename_i v hx
    exact ⟨fun _ h' => by rw [hx] at h'; cases h'; exact h, fun hn => absurd ⟨v, hx⟩ hn⟩
  · rename_i hx
    exact ⟨fun v h' => absurd h' (hx v), fun _ => h⟩

/-- **`FrameRel` from its owners**: a D frame whose live blocks each have
    one owning slot of `S`, owning a value, and whose owning slots of `S` are
    exactly those that own a value, relates to a store A2's heap invariant
    holds of, each block standing for its owner's value's addresses. -/
theorem frameRel_mk {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    (hnd : live.Nodup) (hlm : ∀ b ∈ live, b < fr.next)
    (hvm : ∀ s b, fr.val s = some b → b < fr.next)
    (hout : ∀ x, x ∉ S → fr.val x = none ∧ fr.flg x = false)
    (huniq : ∀ x y b, x ∈ S → y ∈ S → b ∈ live →
      fr.val x = some b → fr.flg x = true → fr.val y = some b → fr.flg y = true → x = y)
    (hheld : ∀ b ∈ live, ∃ y ∈ S, fr.val y = some b ∧ fr.flg y = true ∧ Owns m y)
    (hown : ∀ y ∈ S, ∀ v, m.st y = some ⟨true, some v⟩ →
      (v.ids = [] ∧ fr.flg y = false) ∨ ∃ b ∈ live, fr.val y = some b ∧ fr.flg y = true)
    (hnown : ∀ y ∈ S, ¬ Owns m y → fr.flg y = false) (hh : HeapOK m) :
    ∃ ownMap, FrameRel S m fr live ownMap := by
  classical
  let ownMap : Nat → List Nat := fun b =>
    if hb : ∃ x ∈ S, fr.val x = some b ∧ fr.flg x = true then
      match m.st (Classical.choose hb) with
      | some ⟨true, some v⟩ => v.ids
      | _ => []
    else []
  have hmap : ∀ b ∈ live, ∀ x ∈ S, fr.val x = some b → fr.flg x = true →
      ∀ v, m.st x = some ⟨true, some v⟩ → ownMap b = v.ids := by
    intro b hb x hx hv hf v hxv
    have hex : ∃ x ∈ S, fr.val x = some b ∧ fr.flg x = true := ⟨x, hx, hv, hf⟩
    have hc := Classical.choose_spec hex
    have heq : Classical.choose hex = x := huniq _ _ _ hc.1 hx hb hc.2.1 hc.2.2 hv hf
    show (if hb : _ then _ else _) = _
    rw [dite_eq_left hex]
    simp only [heq, hxv]
  have hheld' : ∀ b ∈ live, ∃ x ∈ S, ∃ v, m.st x = some ⟨true, some v⟩ ∧
      fr.val x = some b ∧ fr.flg x = true ∧ ownMap b = v.ids := by
    intro b hb
    obtain ⟨y, hy, hv, hf, v, hyv⟩ := hheld b hb
    exact ⟨y, hy, v, hyv, hv, hf, hmap b hb y hy hv hf v hyv⟩
  refine ⟨ownMap, {
    nodup := hnd
    liveMade := hlm
    valMade := hvm
    outside := hout
    addrLive := fun b hb i hi => ?_
    addrDisj := fun b1 hb1 b2 hb2 hne i hi1 hi2 => ?_
    ownIff := fun x hx => ?_
    held := hheld'
    uniqOwner := huniq }⟩
  · obtain ⟨x, _, v, hxv, _, _, hob⟩ := hheld' b hb
    exact hh.alloc x v hxv i (hob ▸ hi)
  · obtain ⟨x1, _, v1, hx1, hv1, _, hob1⟩ := hheld' b1 hb1
    obtain ⟨x2, _, v2, hx2, hv2, _, hob2⟩ := hheld' b2 hb2
    have hne' : x1 ≠ x2 := fun he => by
      subst he; rw [hv1] at hv2; exact hne (Option.some.inj hv2)
    exact hh.disj x1 x2 v1 v2 hne' hx1 hx2 i (hob1 ▸ hi1) (hob2 ▸ hi2)
  · refine ownIff_split (fun v hxv => ?_) (hnown x hx)
    rcases hown x hx v hxv with ⟨hv0, hf⟩ | ⟨b, hb, hv, hf⟩
    · exact .inl ⟨hv0, hf⟩
    · exact .inr ⟨b, hb, hv, hf, hmap b hb x hx hv hf v hxv⟩

/-- **The frame rule of `FrameRel`, values changed in place**: a store in
    which every slot of `S` owns a value exactly when it did, unflagged slots
    remain heapless, and A2's heap invariant holds, relates to the same D frame,
    each block now standing for the addresses of the value its owner holds now. -/
theorem frameRel_reown {S : List Var} {m m' : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap)
    (hown : ∀ x ∈ S, Owns m x ↔ Owns m' x)
    (hhl : ∀ x ∈ S, fr.flg x = false → ∀ v, m'.st x = some ⟨true, some v⟩ → v.ids = [])
    (hh : HeapOK m') :
    ∃ ownMap', FrameRel S m' fr live ownMap' := by
  refine frameRel_mk h.nodup h.liveMade h.valMade h.outside h.uniqOwner (fun b hb => ?_)
    (fun y hy v hv' => ?_) (fun y hy hn => ?_) hh
  · obtain ⟨y, hy, v, hyv, hv, hf, _⟩ := h.held b hb
    exact ⟨y, hy, hv, hf, (hown y hy).mp ⟨v, hyv⟩⟩
  · obtain ⟨v0, hv0⟩ := (hown y hy).mpr ⟨v, hv'⟩
    rcases (ownIff_of (h.ownIff y hy)).1 v0 hv0 with ⟨_, hf⟩ | ⟨b, hb, hvb, hf, _⟩
    · exact .inl ⟨hhl y hy hf v hv', hf⟩
    · exact .inr ⟨b, hb, hvb, hf⟩
  · exact (ownIff_of (h.ownIff y hy)).2 (fun ho => hn ((hown y hy).mp ho))

/-- `frameRel_reown`, asking the ownership of each slot to stay only where
    its flag is set: an unflagged slot may come to own a value, one with no
    block (`hhl`) -- a heapless call result its binding takes unflagged
    (AGORA-1255). -/
theorem frameRel_reown' {S : List Var} {m m' : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap)
    (hown : ∀ x ∈ S, fr.flg x = true → (Owns m x ↔ Owns m' x))
    (hhl : ∀ x ∈ S, fr.flg x = false → ∀ v, m'.st x = some ⟨true, some v⟩ → v.ids = [])
    (hh : HeapOK m') :
    ∃ ownMap', FrameRel S m' fr live ownMap' := by
  have hflg : ∀ y ∈ S, fr.flg y = true → Owns m y := fun y hy hf =>
    Classical.byContradiction fun hno => by
      have := (ownIff_of (h.ownIff y hy)).2 hno
      rw [hf] at this; cases this
  refine frameRel_mk h.nodup h.liveMade h.valMade h.outside h.uniqOwner (fun b hb => ?_)
    (fun y hy v hv' => ?_) (fun y hy hn => ?_) hh
  · obtain ⟨y, hy, v, hyv, hv, hf, _⟩ := h.held b hb
    exact ⟨y, hy, hv, hf, (hown y hy hf).mp ⟨v, hyv⟩⟩
  · cases hfy : fr.flg y
    · exact .inl ⟨hhl y hy hfy v hv', rfl⟩
    · obtain ⟨v0, hv0⟩ := (hown y hy hfy).mpr ⟨v, hv'⟩
      rcases (ownIff_of (h.ownIff y hy)).1 v0 hv0 with ⟨_, hf⟩ | ⟨b, hb, hvb, hf, _⟩
      · rw [hfy] at hf; cases hf
      · exact .inr ⟨b, hb, hvb, rfl⟩
  · cases hfy : fr.flg y
    · rfl
    · exact absurd ((hown y hy hfy).mp (hflg y hy hfy)) hn

/-- The bridge from A2's typing to `Owns`: a binding whose entry owns and is
    live owns a value in a store A2's invariant holds of (`MInv.slot`,
    `SlotOK`). So `frameRel_reown`'s premise for a slot a call changes in
    place is read off the contexts before and after it. -/
theorem owns_of_entry {m : Mem} {Γ : Ctx} (hm : MInv m Γ) {x : Var} {E : Entry}
    (hx : Γ x = some E) (ho : E.mode.ownSlot = true) (hl : E.live = true) : Owns m x := by
  obtain ⟨sl, hsl, _, hok⟩ := hm.slotS x E hx (Mode.ne_dyn_of_ownSlot ho)
  obtain ⟨T, hT, _⟩ := (hok.2.1 ho).2.2 hl
  refine ⟨T, ?_⟩
  rw [hsl]
  obtain ⟨own, val⟩ := sl
  have h1 : own = true := hok.1.trans ho
  simp only at hT
  rw [hT, h1]

/-- A finished statement's typing only weakens its context: a binding the
    output context holds live is live, at the same mode, in the context
    `skip` is typed at (`StmtT.skip`, `StmtT.sub`; `EntryWeaker.live` goes
    from the weaker entry to the stronger). -/
theorem skipT_live {P : Prog} {ξ : Exits} {Γ : Ctx} {F : List Var} {Δ : Ctx}
    (ht : StmtT P ξ Γ F .skip Δ) {x : Var} {E : Entry} (hx : Δ x = some E) (hl : E.live = true) :
    ∃ E0, Γ x = some E0 ∧ E0.mode = E.mode ∧ E0.live = true := by
  generalize hs : (Stmt.skip) = s at ht
  induction ht generalizing E with
  | skip => exact ⟨E, hx, rfl, hl⟩
  | @sub _ Γ Γ0 Δ0 Δ _ _ hw _ hΔ ih =>
    have step : ∀ {E1 : Entry}, Δ0 x = some E1 → E1.live = true →
        ∃ E0, Γ x = some E0 ∧ E0.mode = E1.mode ∧ E0.live = true := by
      intro E1 h1 hl1
      obtain ⟨E2, h2, hm2, hl2⟩ := ih h1 hl1 hs
      obtain ⟨E0, h0⟩ : ∃ E0, Γ x = some E0 := Option.ne_none_iff_exists'.mp
        (fun hn => by rw [(hw.1 x).1.mp hn] at h2; cases h2)
      have hew := (hw.1 x).2 E0 E2 h0 h2
      exact ⟨E0, h0, hew.mode ▸ hm2, (hew.live hl2).1⟩
    rcases hΔ with rfl | hwΔ
    · exact step hx hl
    · obtain ⟨E1, h1⟩ : ∃ E1, Δ0 x = some E1 := Option.ne_none_iff_exists'.mp
        (fun hn => by rw [(hwΔ.1 x).1.mp hn] at hx; cases hx)
      have hew := (hwΔ.1 x).2 E1 E h1 hx
      obtain ⟨E0, h0, hm0, hl0⟩ := step h1 (hew.live hl).1
      exact ⟨E0, h0, hm0.trans hew.mode.symm, hl0⟩
  | _ => cases hs

/-- **A finished run owns what its typing says it owns**: a typed run of
    `A2.Steps` that ends (at `skip`) leaves every binding its output
    context holds owning and live owning a value. For a call's body, whose
    output context holds every `inout` parameter live (`A2.FnOK`), this is
    the store fact `frameRel_reown` needs of an `inout` argument. -/
theorem steps_owns_end {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem}
    (hs : Steps P m s (.ok m' .skip)) {x : Var} {E : Entry} (hx : Δ x = some E)
    (ho : E.mode.ownSlot = true) (hl : E.live = true) : Owns m' x := by
  obtain ⟨Γ', ht', hi', _, _, _, _⟩ := steps_frz hP hPc ht hcd hsc hi hz hs
  obtain ⟨E0, h0, hm0, hl0⟩ := skipT_live ht' hx hl
  exact owns_of_entry hi'.toMInv h0 (hm0 ▸ ho) hl0

/-- **A call's `inout` arguments own a value when its body ends.** A2's run-time
    frozen node of a call records its `inout` arguments (`io`), and its
    typing (`A2.StmtT.frozen`) holds them owning and live in the body's
    output context (`A2.CallH.inout_end_live`, from `A2.FnOK`). Once the
    body has ended (`.frozen z io .skip`), the context the store is typed at
    holds them live too (`skipT_live`), so each owns a value
    (`owns_of_entry`). This is the store fact `frameRel_reown` needs of an
    `inout` argument. -/
theorem frozen_io_owns' {P : Prog} {ξ : Exits} {Γ : Ctx} {F z io : List Var} {Δ : Ctx}
    (ht : StmtT P ξ Γ F (.frozen z io .skip) Δ) {m : Mem} (hi : MInv m Γ) :
    ∀ v ∈ io, Owns m v := by
  generalize hs : Stmt.frozen z io .skip = s0 at ht
  induction ht with
  | frozen hb _ hio =>
    cases hs
    intro v hv
    obtain ⟨E, hE, ho, hl⟩ := hio v hv
    obtain ⟨E0, h0, hm0, hl0⟩ := skipT_live hb hE hl
    exact owns_of_entry hi h0 (hm0 ▸ ho) hl0
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

/-- `frozen_io_owns'` from the whole invariant. -/
theorem frozen_io_owns {P : Prog} {ξ : Exits} {Γ : Ctx} {F z io : List Var} {Δ : Ctx}
    (ht : StmtT P ξ Γ F (.frozen z io .skip) Δ) {m : Mem} (hi : A2.Inv m Γ F (.frozen z io .skip)) :
    ∀ v ∈ io, Owns m v :=
  frozen_io_owns' ht hi.toMInv

/-! ## The call step: the `sink` arguments

A call's first step (`A2.Step.letcall`) binds the parameters above `base`
(`A2.BindParams`): each `sink` argument's value moves to the callee's slot,
leaving the argument's slot `⟨true, none⟩`; the result slot `x` is set
`⟨_, none⟩`. On the caller's D frame this is a `sink` and an `off` of each
`sink` argument (`tie_sink_jop`), and nothing else: the callee's slots are
none of the caller's. -/

/-- Setting a slot keeps the frame, when the slot is none of the frame's, or
    owns a value neither before nor after. -/
theorem frameRel_set {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap) {x : Var} {sl : A2.Slot}
    (hx : x ∉ S ∨ (¬ Owns m x ∧ ∀ v, sl ≠ ⟨true, some v⟩)) :
    FrameRel S (m.set x sl) fr live ownMap where
  nodup := h.nodup
  liveMade := h.liveMade
  valMade := h.valMade
  outside := h.outside
  addrLive := h.addrLive
  addrDisj := h.addrDisj
  ownIff := fun y hy => by
    by_cases hyx : y = x
    · subst hyx
      have hn : ¬ y ∉ S := fun h' => h' hy
      have hx' := hx.resolve_left hn
      obtain ⟨_, hnown⟩ := ownIff_of (h.ownIff y hy)
      have hf := hnown hx'.1
      refine ownIff_split (fun v hv => ?_) (fun _ => hf)
      simp only [Mem.set, upd_same, Option.some.injEq] at hv
      exact absurd hv (hx'.2 v)
    · have : (m.set x sl).st y = m.st y := by simp [Mem.set, upd_ne _ _ hyx]
      rw [this]; exact h.ownIff y hy
  held := fun b hb => by
    obtain ⟨y, hy, v, hyv, hv, hf, hob⟩ := h.held b hb
    have hyx : y ≠ x := fun e => by
      subst e
      rcases hx with h' | h'
      · exact h' hy
      · exact h'.1 ⟨v, hyv⟩
    exact ⟨y, hy, v, by simp [Mem.set, upd_ne _ _ hyx, hyv], hv, hf, hob⟩
  uniqOwner := h.uniqOwner

/-- Clearing a heapless owning slot (moving out an unflagged value via `TakeVal.own`)
    keeps `FrameRel` unchanged. -/
theorem frameRel_clear_heapless {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap) {x : Var}
    (hfx : fr.flg x = false) :
    FrameRel S (m.set x ⟨true, none⟩) fr live ownMap where
  nodup := h.nodup
  liveMade := h.liveMade
  valMade := h.valMade
  outside := h.outside
  addrLive := h.addrLive
  addrDisj := h.addrDisj
  ownIff := fun y hy => by
    by_cases hyx : y = x
    · subst hyx; simp [Mem.set, hfx]
    · simp only [Mem.set, upd_ne _ _ hyx]; exact h.ownIff y hy
  held := fun b hb => by
    obtain ⟨y, hy, v, hyv, hv, hf, hob⟩ := h.held b hb
    have hyx : y ≠ x := fun e => by subst e; rw [hfx] at hf; cases hf
    exact ⟨y, hy, v, by simp [Mem.set, upd_ne _ _ hyx, hyv], hv, hf, hob⟩
  uniqOwner := h.uniqOwner

/-- `FrameRel` does not read the next fresh variable. -/
theorem frameRel_nv {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap) (n : Nat) :
    FrameRel S { m with nv := n } fr live ownMap where
  nodup := h.nodup
  liveMade := h.liveMade
  valMade := h.valMade
  outside := h.outside
  addrLive := h.addrLive
  addrDisj := h.addrDisj
  ownIff := h.ownIff
  held := h.held
  uniqOwner := h.uniqOwner

/-- The D operations of a call's `sink` arguments, in parameter order: each
    hands its block over (`sink`) and clears its flag (`off`). -/
def sinkOps : List (PMode × Ty) → List Var → List D.JOp
  | (.sink, _) :: ps, a :: as => .sink a :: .off a :: sinkOps ps as
  | _ :: ps, _ :: as => sinkOps ps as
  | _, _ => []

/-- Every `sink` argument that `BindParams` binds owns a value in the starting store. -/
theorem bindParams_sink_owns :
    ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
      BindParams m ps as base i m' →
      ∀ p ∈ ps.zip as, p.1.1 = .sink → p.2 < base → Owns m p.2 := by
  intro m m' ps as base i hb
  induction hb with
  | nil => intro p hp; simp at hp
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro p hp hps hlt
    simp only [List.zip_cons_cons, List.mem_cons] at hp
    rcases hp with rfl | hp
    · cases hps
    · obtain ⟨w, hw⟩ := ih p hp hps hlt
      have hne : p.2 ≠ base + i := Nat.ne_of_lt (Nat.lt_of_lt_of_le hlt (Nat.le_add_right _ _))
      exact ⟨w, by simpa [Mem.set, upd_ne _ _ hne] using hw⟩
  | @sink m m' t ps a as base i v hav _ ih =>
    intro p hp hps hlt
    simp only [List.zip_cons_cons, List.mem_cons] at hp
    rcases hp with rfl | hp
    · exact ⟨v, hav⟩
    · obtain ⟨w, hw⟩ := ih p hp hps hlt
      have hne : p.2 ≠ base + i := Nat.ne_of_lt (Nat.lt_of_lt_of_le hlt (Nat.le_add_right _ _))
      by_cases hpa : p.2 = a
      · subst hpa; simp [Mem.set, upd_ne _ _ hne] at hw
      · exact ⟨w, by simpa [Mem.set, upd_ne _ _ hne, upd_ne _ _ hpa] using hw⟩
  | @inout m m' b t ps a as base i _ ih =>
    intro p hp hps hlt
    simp only [List.zip_cons_cons, List.mem_cons] at hp
    rcases hp with rfl | hp
    · cases hps
    · exact ih p hp hps hlt

/-- **Binding the parameters, on the caller's frame**: the `sink` arguments'
    hand-overs run on the D frame (`sinkOps`) and leave it related to the
    store the binding leaves; the callee's slots, at `base` and above, are
    none of the frame's. -/
theorem bindParams_frame {S : List Var} :
    ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
      BindParams m ps as base i m' → (∀ a ∈ as, a ∈ S) → (∀ y ∈ S, y < base) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, FrameRel S m st.fr st.live ownMap →
        (∀ p ∈ ps.zip as, p.1.1 = .sink → st.fr.flg p.2 = true) →
        ∃ st', runJOps (sinkOps ps as) st = some st' ∧ st'.lentB = st.lentB ∧ st'.jr = st.jr ∧
          FrameRel S m' st'.fr st'.live ownMap := by
  intro m m' ps as base i hb
  induction hb with
  | nil => intro _ _ st _ hr _; exact ⟨st, rfl, rfl, rfl, hr⟩
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro has hlt st ownMap hr hflg
    have hout : base + i ∉ S := fun h =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (hlt _ h))
    exact ih (fun a' h => has a' (List.mem_cons_of_mem _ h)) hlt (frameRel_set hr (Or.inl hout))
      (fun p hp => hflg p (List.mem_cons_of_mem _ hp))
  | @sink m m' t ps a as base i v hav hb' ih =>
    intro has hlt st ownMap hr hflg
    obtain ⟨fr, live, lentB, jr⟩ := st
    have haS : a ∈ S := has a List.mem_cons_self
    have hfa : fr.flg a = true := hflg ((.sink, t), a) List.mem_cons_self rfl
    obtain ⟨b, _, _, _, h1, h2, hr1⟩ := tie_sink_jop hr haS hav hfa lentB jr
    have hout : base + i ∉ S := fun h =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (hlt _ h))
    have hflg' : ∀ p ∈ ps.zip as, p.1.1 = .sink → D.upd fr.flg a false p.2 = true := by
      intro p hp hps
      have hne : p.2 ≠ a := fun e => by
        obtain ⟨w, hw⟩ := bindParams_sink_owns hb' p hp hps (hlt p.2 (has p.2 (List.mem_cons_of_mem _ (List.of_mem_zip hp).2)))
        have hltA : a < base + i := Nat.lt_of_lt_of_le (hlt a haS) (Nat.le_add_right _ _)
        rw [e] at hw
        simp [Mem.set, upd_ne _ _ (Nat.ne_of_lt hltA)] at hw
      simp only [D.upd, hne, ite_false]
      exact hflg p (List.mem_cons_of_mem _ hp) hps
    obtain ⟨st', hrun, hl, hj, hr'⟩ := ih (fun a' h => has a' (List.mem_cons_of_mem _ h)) hlt
      (st := ⟨⟨fr.val, D.upd fr.flg a false, fr.next⟩, live.erase b, lentB, jr⟩)
      (frameRel_set hr1 (Or.inl hout)) hflg'
    refine ⟨st', ?_, hl, hj, hr'⟩
    simp only [sinkOps, runJOps, h1, Option.bind_some, h2]
    exact hrun
  | @inout m m' b t ps a as base i _ ih =>
    intro has hlt st ownMap hr hflg
    exact ih (fun a' h => has a' (List.mem_cons_of_mem _ h)) hlt hr
      (fun p hp => hflg p (List.mem_cons_of_mem _ hp))

/-- Binding the parameters gives no caller slot a value it did not own. -/
theorem bindParams_owns : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y < base → Owns m' y → Owns m y := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ h => h
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro y hy ho
    obtain ⟨w, hw⟩ := ih hy ho
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    exact ⟨w, by simpa [Mem.set, upd_ne _ _ hne] using hw⟩
  | @sink m m' t ps a as base i v _ _ ih =>
    intro y hy ho
    obtain ⟨w, hw⟩ := ih hy ho
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    by_cases hya : y = a
    · subst hya; simp [Mem.set, upd_ne _ _ hne] at hw
    · exact ⟨w, by simpa [Mem.set, upd_ne _ _ hne, upd_ne _ _ hya] using hw⟩
  | inout _ ih => exact ih

/-- **A call's first step, on the caller's frame** (`A2.Step.letcall`): the
    `sink` arguments' hand-overs (`sinkOps`) take the D frame to one related
    to the store the step leaves, the result slot `x` bound and owning
    nothing yet. -/
theorem letcall_frame {S : List Var} {m m' : Mem} {fn : Fn} {args : List Var} {x : Var}
    (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m')
    (hargs : ∀ a ∈ args, a ∈ S) (hlt : ∀ y ∈ S, y < m.nv)
    {st : D.JState} {ownMap : Nat → List Nat} (hr : FrameRel S m st.fr st.live ownMap)
    (hflg : ∀ p ∈ fn.params.zip args, p.1.1 = .sink → st.fr.flg p.2 = true) :
    ∃ st', runJOps (sinkOps fn.params args) st = some st' ∧ st'.lentB = st.lentB ∧ st'.jr = st.jr ∧
      FrameRel S { (m'.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩
                    with nv := m.nv + fn.nvars } st'.fr st'.live ownMap := by
  obtain ⟨st', hrun, hl, hj, hr'⟩ := bindParams_frame hb hargs hlt hr hflg
  refine ⟨st', hrun, hl, hj, ?_⟩
  have h1 := frameRel_set hr' (x := x) (sl := ⟨fn.resOwn, none⟩) (by
    by_cases hxS : x ∈ S
    · refine Or.inr ⟨fun ho => ?_, fun v h => by injection h with _ h2; cases h2⟩
      obtain ⟨w, hw⟩ := bindParams_owns hb (hlt x hxS) ho; rw [hx] at hw; cases hw
    · exact Or.inl hxS)
  have hout : m.nv + fn.params.length ∉ S := fun h =>
    Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (hlt _ h))
  exact frameRel_nv (frameRel_set h1 (Or.inl hout)) _

/-! ## Building the frame from who owns what

`FrameRel` is determined, up to the addresses each block stands for, by
which slot owns which live block: given that, and A2's heap invariant, the
addresses are the owners' values'. -/

/-- **A binding that comes to own a value takes a fresh D block** (`new x`):
    the call's result moved to the caller's binding `x`, every other slot of
    the frame owning a value exactly when it did. -/
theorem frameRel_new_owner {S : List Var} {m m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRel S m st.fr st.live ownMap) {x : Var} (hxS : x ∈ S)
    (hnx : ¬ Owns m x) (hx' : Owns m' x) (hiff : ∀ y ∈ S, y ≠ x → (Owns m y ↔ Owns m' y))
    (hhl : ∀ y ∈ S, y ≠ x → st.fr.flg y = false → ∀ v, m'.st y = some ⟨true, some v⟩ → v.ids = [])
    (hh : HeapOK m') :
    ∃ st', D.stepJC st (.new x) = some st' ∧ st'.lentB = st.lentB ∧ st'.jr = st.jr ∧
      ∃ ownMap', FrameRel S m' st'.fr st'.live ownMap' := by
  obtain ⟨⟨val, flg, n⟩, live, lentB, jr⟩ := st
  simp only at hr
  refine ⟨_, rfl, rfl, rfl, ?_⟩
  have hfx : flg x = false := (ownIff_of (hr.ownIff x hxS)).2 hnx
  -- the old blocks are owned by slots other than `x`
  have hold : ∀ b ∈ live, ∃ y ∈ S, y ≠ x ∧ val y = some b ∧ flg y = true ∧ Owns m y := by
    intro b hb
    obtain ⟨y, hy, v, hyv, hv, hf, _⟩ := hr.held b hb
    simp only at hv hf
    have hyx : y ≠ x := fun e => by rw [e, hfx] at hf; cases hf
    exact ⟨y, hy, hyx, hv, hf, (⟨v, hyv⟩ : Owns m y)⟩
  apply frameRel_mk
  · exact List.nodup_cons.mpr ⟨fun h => Nat.lt_irrefl _ (hr.liveMade n h), hr.nodup⟩
  · intro b hb
    rcases List.mem_cons.mp hb with rfl | hb
    · exact Nat.lt_succ_self _
    · exact Nat.lt_succ_of_lt (hr.liveMade b hb)
  · intro s b hs
    by_cases hsx : s = x
    · subst hsx; simp [D.upd] at hs; subst hs; exact Nat.lt_succ_self _
    · simp only [D.upd, hsx, ite_false] at hs; exact Nat.lt_succ_of_lt (hr.valMade s b hs)
  · intro y hy
    have hyx : y ≠ x := fun e => hy (e ▸ hxS)
    simp only [D.upd, hyx, ite_false]; exact hr.outside y hy
  · intro y z b hy hz hb hvy hfy hvz hfz
    by_cases hyx : y = x
    · by_cases hzx : z = x
      · rw [hyx, hzx]
      · subst hyx
        simp [D.upd] at hvy; subst hvy
        simp only [D.upd, hzx, ite_false] at hvz
        exact absurd (hr.valMade z _ hvz) (Nat.lt_irrefl _)
    · by_cases hzx : z = x
      · subst hzx
        simp [D.upd] at hvz; subst hvz
        simp only [D.upd, hyx, ite_false] at hvy
        exact absurd (hr.valMade y _ hvy) (Nat.lt_irrefl _)
      · simp only [D.upd, hyx, ite_false, hzx, ite_false] at hvy hfy hvz hfz
        have hbl : b ∈ live := by
          rcases List.mem_cons.mp hb with rfl | hb
          · exact absurd (hr.valMade y _ hvy) (Nat.lt_irrefl _)
          · exact hb
        exact hr.uniqOwner y z b hy hz hbl hvy hfy hvz hfz
  · intro b hb
    rcases List.mem_cons.mp hb with rfl | hb
    · exact ⟨x, hxS, by simp [D.upd], by simp [D.upd], hx'⟩
    · obtain ⟨y, hy, hyx, hv, hf, ho⟩ := hold b hb
      exact ⟨y, hy, by simp [D.upd, hyx, hv], by simp [D.upd, hyx, hf],
        (hiff y hy hyx).mp ho⟩
  · intro y hy v hv'
    by_cases hyx : y = x
    · subst hyx; exact .inr ⟨n, List.mem_cons_self, by simp [D.upd], by simp [D.upd]⟩
    · obtain ⟨v0, hv0⟩ := (hiff y hy hyx).mpr ⟨v, hv'⟩
      rcases (ownIff_of (hr.ownIff y hy)).1 v0 hv0 with ⟨_, hf⟩ | ⟨b, hb, hv, hf, _⟩
      · simp only at hf
        exact .inl ⟨hhl y hy hyx hf v hv', by simp [D.upd, hyx, hf]⟩
      · simp only at hv hf
        exact .inr ⟨b, List.mem_cons_of_mem _ hb, by simp [D.upd, hyx, hv], by simp [D.upd, hyx, hf]⟩
  · intro y hy hn
    by_cases hyx : y = x
    · exact absurd (hyx ▸ hx') hn
    · simp only [D.upd, hyx, ite_false]
      exact (ownIff_of (hr.ownIff y hy)).2 (fun ho => hn ((hiff y hy hyx).mp ho))
  · exact hh

end D.Tie

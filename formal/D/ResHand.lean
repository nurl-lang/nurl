module

public import D.TieReg
public import D.Shadow
public import D.Sim
public import D.ShadowEmb
public import D.EmbCert

@[expose] public section

/-!
# An owned result handed to the caller (AGORA-1271)

A function whose result owns a heap block hands that block to its caller at
the `ret`: the binary's last operations are `sink RES` and `off`s, `RES` the
slot the map ties to the result variable `res`. At the end of the body the
frame relation (`stepsK_lowered_at`) still has `res` owning the block. The
lemma here runs the hand-over on the emitted state and relates the store to
what it leaves: the frame's slots without `res`, `res` wiped like a register,
and the block gone from the live ones.
-/

namespace D.Tie

open A2 A3

@[simp] theorem wipe_next (Dd : List D.Slot) (fr : D.Fr) : (wipe Dd fr).next = fr.next := rfl

/-- What the hand-over leaves of a state whose `res` holds block `blk`. -/
def handSt (blk : Nat) (offs : List D.Slot) (st : D.JState) : D.JState :=
  regsOff offs ⟨st.fr, st.live.erase blk, st.lentB, st.jr⟩

theorem runJOps_handOps {res : D.Slot} {offs : List D.Slot} {st : D.JState} {blk : Nat}
    (hv : st.fr.val res = some blk) (hl : blk ∈ st.live) :
    runJOps (handOps res offs) st = some (handSt blk offs st) := by
  simp only [handOps, handSt, runJOps, D.stepJC, hv, hl, ↓reduceIte, Option.bind_some]
  exact runJOps_offs offs _


/-- **The hand-over keeps the frame relation**, the result taken out of it.
    At the body's end every slot of the frame `S` but `res` has its flag off
    (`hoth`), and the emitted state's `res` holds a live block `blk`, as the
    hand-over's `sink res` needs to pass. The frame relation holds each live
    block by a flagged slot (`FrameRel.held`), so `blk` is `res`'s: `res`
    owns a value whose addresses are `blk`'s. The hand-over (`sink res`, then
    `off`s of `res` and registers) runs, and the store relates to what it
    leaves with `res` out of the frame and wiped like a register, and `blk`
    gone from the live blocks. -/
theorem frameRelR_handOver {S R Dd offs : List D.Slot} {m : Mem} {b' : D.JState}
    {ownMap : Nat → List Nat} {res : D.Slot} {blk : Nat}
    (hres : res ∈ S)
    (hrel : FrameRelR S R m (regsOff R (wipeSt Dd b')) ownMap)
    (hoth : ∀ x ∈ S, x ≠ res → (scrub R (regsOff R (wipeSt Dd b')).fr).flg x = false)
    (hval : b'.fr.val res = some blk) (hlive : blk ∈ b'.live)
    (hjr : ∀ p ∈ b'.jr, p.1 ≠ res) (hoffs : ∀ r ∈ offs, r = res ∨ r ∈ R) :
    (∃ v, m.st res = some ⟨true, some v⟩ ∧ ownMap blk = v.ids) ∧ res ∉ Dd ∧
      runJOps (handOps res offs) b' = some (handSt blk offs b') ∧
      blk ∉ (handSt blk offs b').live ∧
      FrameRelR (S.filter (· != res)) (res :: R) m (regsOff (res :: R) (wipeSt Dd (handSt blk offs b')))
        ownMap := by
  have hresR : res ∉ R := fun h => hrel.disj res h hres
  -- the live block `blk` is held by a flagged slot: `res`, the only one
  obtain ⟨x, hxS, v, hst, hvx, hfx, hmap⟩ := hrel.rel.held blk hlive
  have hxr : x = res := by
    by_cases h : x = res
    · exact h
    · rw [hoth x hxS h] at hfx
      cases hfx
  rw [hxr] at hst hvx hfx
  have hDd : res ∉ Dd := fun h => by simp [scrub, regsOff, wipeSt, wipe, hresR, h] at hvx
  have hflg : b'.fr.flg res = true := by
    simpa [scrub, regsOff, wipeSt, wipe, hresR, hDd] using hfx
  refine ⟨⟨v, hst, hmap⟩, hDd, runJOps_handOps hval hlive, ?_, ?_⟩
  · simp only [handSt, regsOff]
    exact List.Nodup.not_mem_erase hrel.rel.nodup
  have hnd : b'.live.Nodup := hrel.rel.nodup
  have hne : ∀ b ∈ b'.live.erase blk, b ≠ blk ∧ b ∈ b'.live := fun b hb =>
    ⟨fun e => (List.Nodup.not_mem_erase hnd) (e ▸ hb), List.mem_of_mem_erase hb⟩
  have hSe : ∀ x, x ∈ S.filter (· != res) ↔ x ≠ res ∧ x ∈ S := fun x => by
    simp [List.mem_filter, and_comm]
  have hoff : ∀ x, x ∉ res :: R → x ∉ offs := fun x hx ho => by
    rcases hoffs x ho with rfl | h
    · exact hx (List.mem_cons_self ..)
    · exact hx (List.mem_cons_of_mem _ h)
  refine
    { disj := fun r hr hrS => ?_
      regFlg := fun r hr => ?_
      regMade := fun r hr b hb => ?_
      lentMade := fun b hb => ?_
      jrIn := fun p hp => ?_
      jrNodup := hrel.jrNodup
      rel := ?_ }
  · rw [hSe] at hrS
    rcases List.mem_cons.mp hr with rfl | hr
    · exact hrS.1 rfl
    · exact hrel.disj r hr hrS.2
  · simp only [regsOff]; split <;> simp_all
  · simp only [regsOff, wipeSt, wipe, handSt] at hb ⊢
    by_cases hrD : r ∈ Dd
    · simp [hrD] at hb
    simp only [hrD, ↓reduceIte] at hb
    rcases List.mem_cons.mp hr with rfl | hr
    · rw [hval] at hb; cases hb
      have := hrel.rel.liveMade blk hlive
      simpa [scrub, regsOff, wipeSt] using this
    · have := hrel.regMade r hr b (by simp [regsOff, wipeSt, wipe, hrD, hb])
      simpa [regsOff, wipeSt] using this
  · simp only [regsOff, wipeSt, handSt] at hb ⊢
    obtain ⟨h1, h2⟩ := hrel.lentMade b (by simpa [regsOff, wipeSt] using hb)
    exact ⟨by simpa [regsOff, wipeSt, wipe] using h1, fun h => h2 (by simpa [regsOff, wipeSt] using (hne b h).2)⟩
  · simp only [regsOff, wipeSt, handSt] at hp
    obtain ⟨h1, h2⟩ := hrel.jrIn p (by simpa [regsOff, wipeSt] using hp)
    exact ⟨h1, (hSe _).mpr ⟨hjr p hp, h2⟩⟩
  have hR := hrel.rel
  have hv0 := hvx
  have hf0 := hfx
  have eV : ∀ x, (scrub (res :: R) (regsOff (res :: R) (wipeSt Dd (handSt blk offs b'))).fr).val x =
      if x = res then none else (scrub R (regsOff R (wipeSt Dd b')).fr).val x := by
    intro x
    by_cases h : x = res
    · subst h; simp [scrub]
    · simp [scrub, regsOff, wipeSt, wipe, handSt, h]
  have eF : ∀ x, (scrub (res :: R) (regsOff (res :: R) (wipeSt Dd (handSt blk offs b'))).fr).flg x =
      if x = res then false else (scrub R (regsOff R (wipeSt Dd b')).fr).flg x := by
    intro x
    by_cases h : x = res
    · subst h; simp [scrub, regsOff]
    · by_cases hxR : x ∈ R
      · simp [scrub, regsOff, h, hxR]
      · have hxo := hoff x (by simp [h, hxR])
        simp [scrub, regsOff, wipeSt, wipe, handSt, h, hxR, hxo]
  exact
    { nodup := hnd.erase blk
      liveMade := fun b hb => hR.liveMade b (hne b hb).2
      valMade := fun x b h => by
        rw [eV] at h
        split at h
        · cases h
        · exact hR.valMade x b h
      outside := fun x hx => by
        rw [eV, eF]
        by_cases h : x = res
        · simp [h]
        · rw [ite_eq_right h, ite_eq_right h]
          exact hR.outside x (fun hs => hx ((hSe x).mpr ⟨h, hs⟩))
      addrLive := fun b hb => hR.addrLive b (hne b hb).2
      addrDisj := fun b1 h1 b2 h2 hne' => hR.addrDisj b1 (hne b1 h1).2 b2 (hne b2 h2).2 hne'
      ownIff := fun x hx => by
        obtain ⟨hxr, hxS⟩ := (hSe x).mp hx
        have h0 := hR.ownIff x hxS
        rw [eV x, eF x, ite_eq_right hxr, ite_eq_right hxr]
        revert h0
        rcases m.st x with _ | ⟨o, ov⟩
        · exact id
        · rcases o with _ | _ <;> rcases ov with _ | w
          · exact id
          · exact id
          · exact id
          · intro h0
            rcases h0 with h | ⟨b, hb, hvb, hfb, hmb⟩
            · exact Or.inl h
            · refine Or.inr ⟨b, ?_, hvb, hfb, hmb⟩
              refine (List.Nodup.mem_erase_iff hnd).mpr ⟨fun e => ?_, hb⟩
              subst e
              exact hxr (hR.uniqOwner x res b hxS hres hb hvb hfb hv0 hf0)
      held := fun b hb => by
        obtain ⟨x, hxS, w, hw, hvb, hfb, hmb⟩ := hR.held b (hne b hb).2
        have hxr : x ≠ res := fun e => by
          subst e; rw [hv0] at hvb; exact (hne b hb).1 (Option.some.inj hvb).symm
        refine ⟨x, (hSe x).mpr ⟨hxr, hxS⟩, w, hw, ?_, ?_, hmb⟩
        · rw [eV, ite_eq_right hxr]; exact hvb
        · rw [eF, ite_eq_right hxr]; exact hfb
      uniqOwner := fun x y b hx hy hb hvx hfx hvy hfy => by
        obtain ⟨hxr, hxS⟩ := (hSe x).mp hx
        obtain ⟨hyr, hyS⟩ := (hSe y).mp hy
        rw [eV, ite_eq_right hxr] at hvx
        rw [eF, ite_eq_right hxr] at hfx
        rw [eV, ite_eq_right hyr] at hvy
        rw [eF, ite_eq_right hyr] at hfy
        exact hR.uniqOwner x y b hxS hyS (hne b hb).2 hvx hfx hvy hfy }

/-- **A whole run of the body, then the hand-over of its result.**
    `stepsK_emb_at` for a body whose owned result `res` is handed to the
    caller: from where the body ends a walk runs `handOps res offs` (`sink
    res`, then `off`s of `res` and registers), and every slot of the frame
    but `res` is promised off there (`KC.2`) or is one `own` drops nothing of. The journal is not compared and
    the graph registers nothing. Then the execution found is the arrival,
    the body's and the hand-over's; at the hand-over's `sink` the result
    owns a value whose addresses are the block it takes, which is no longer
    live after it; and the store is related to the state the hand-over
    leaves with `res` out of the frame, wiped like a register. -/
theorem stepsK_emb_hand {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2)
    {cfg : D.CFG} {b0 : D.Block} (hb0 : cfg[0]? = some b0)
    (hchk : ∀ ops, D.PathPre cfg 0 ops → D.runJCPreF ops D.JState.init = true)
    {pre : List D.JOp} {A : Nat × Nat} {st0 : D.JState} (hpre : Walk cfg (0, 0) pre A)
    (hst0 : runJOps pre D.JState.init = some st0)
    {s : SK} {C : Nat × Nat} {Z0 : List D.Slot} {KC : SZ} (hoff : Off Z0 st0)
    (he : EmbE false P cfg own rv [] s A ([], Z0) C KC) (hKC : ∀ x ∈ KC.1, x ∈ R ∨ x ∈ KC.2)
    (hJ : ∀ ops, D.PathPre cfg 0 ops → ∀ o ∈ ops, ∀ s f, o ≠ .jpush s f)
    {m m' : Mem} (hrun : Steps P m s.stmt (.ok m' .skip))
    (hIs : I m s) (hwf : s.WF) (hcl : s.Calls P S R own) (hS : ∀ x ∈ s.ovars P, x ∈ S)
    {a0 : D.JState} (hag : Ag false [] a0 st0)
    {ownMap : Nat → List Nat} (hr : RelK P own S R s m a0 ownMap)
    {res : Var} {offs : List D.Slot} {C' : Nat × Nat}
    (hw : Walk cfg C (handOps res offs) C') (hoffs : ∀ r ∈ offs, r = res ∨ r ∈ R)
    (hres : res ∈ S) (hoth : ∀ x ∈ S, x ≠ res → x ∈ KC.2 ∨ own x = false) :
    ∃ q b' blk v ownMap' Dd, D.PathPre cfg 0 (pre ++ q ++ handOps res offs) ∧
      runJOps (pre ++ q) D.JState.init = some b' ∧
      b'.fr.val res = some blk ∧ blk ∈ b'.live ∧
      m'.st res = some ⟨true, some v⟩ ∧ ownMap' blk = v.ids ∧
      runJOps (handOps res offs) b' = some (handSt blk offs b') ∧
      blk ∉ (handSt blk offs b').live ∧
      (∀ d ∈ Dd, d ∉ res :: R) ∧
      FrameRelR (S.filter (· != res)) (res :: R) m'
        (regsOff (res :: R) (wipeSt Dd (handSt blk offs b'))) ownMap' := by
  obtain ⟨p, a', ow', hlow, hpa, hra, hja⟩ :=
    stepsK_low hP hrv I hI hstep hpres hrun s rfl hIs hwf hcl hS hr
  obtain ⟨C1, q, hC1, hw1, hsh⟩ := EmbE.sound hlow he
  obtain ⟨C1', hw2, -⟩ := hw.atEq hC1
  have hpq0 : D.PathPre cfg 0 (pre ++ q) := (hpre.trans hw1).toPathPre hb0
  have hpq : D.PathPre cfg 0 (pre ++ q ++ handOps res offs) :=
    ((hpre.trans hw1).trans hw2).toPathPre hb0
  obtain ⟨bb, hbb⟩ := runJOps_of_runJCPreF (hchk _ hpq)
  obtain ⟨b', hb', hhand⟩ := runJOps_append_some.mp hbb
  obtain ⟨s1, h1, hq⟩ := runJOps_append_some.mp hb'
  have h1' : s1 = st0 := by rw [hst0] at h1; exact (Option.some.inj h1).symm
  rw [h1'] at hq
  have hf := (runJCPreF_append (hchk _ hpq0) hst0).2
  have hj : st0.jr = [] ∧ ∀ o ∈ q, ∀ s f, o ≠ .jpush s f :=
    ⟨runJOps_jr_nil (fun o ho => hJ _ hpq0 o (List.mem_append_left _ ho)) rfl hst0,
      fun o ho => hJ _ hpq0 o (List.mem_append_right _ ho)⟩
  have hz : Off Z0 a0 := fun x hx => (hag.flg x (List.not_mem_nil)).trans (hoff x hx)
  have hab := hsh _ _ _ _ hag hz hpa hq hf
  have hrel := frameRelR_shRun hsh hKC (runJOps_valsMade valsMade_init hst0) hag hz (.inr hj)
    hpa hq hf hra
  -- the hand-over's `sink res` passes: `res` holds a live block
  have hsink : ∃ blk, b'.fr.val res = some blk ∧ blk ∈ b'.live := by
    simp only [handOps, runJOps, Option.bind_eq_some_iff] at hhand
    obtain ⟨st1, hs1, -⟩ := hhand
    simp only [D.stepJC] at hs1
    split at hs1
    · rename_i blk hv
      by_cases hl : blk ∈ b'.live
      · exact ⟨blk, hv, hl⟩
      · simp [hl] at hs1
    · cases hs1
  obtain ⟨blk, hv, hl⟩ := hsink
  -- every other slot of the frame is off there
  have hoth' : ∀ x ∈ S, x ≠ res →
      (scrub R (regsOff R (wipeSt (dead R KC.1) b')).fr).flg x = false := by
    intro x hx hne
    by_cases hxR : x ∈ R
    · simp [scrub, regsOff, hxR]
    by_cases hxD : x ∈ dead R KC.1
    · simp [scrub, regsOff, wipeSt, wipe, hxR, hxD]
    have hxK : x ∉ KC.1 := fun hk => hxD (by simp [dead, List.mem_filter, hk, hxR])
    simp only [scrub, regsOff, wipeSt, wipe, hxR, hxD, ↓reduceIte]
    refine (hab.1.flg x hxK).symm.trans ((hoth x hx hne).elim (hab.2 x) fun ho => ?_)
    -- (a slot `own` does not drop has its flag down)
    cases hfl : a'.fr.flg x
    · rfl
    · have := ((hja x hx).2.mp hfl).2; rw [ho] at this; cases this
  have hjr : ∀ p ∈ b'.jr, p.1 ≠ res := by
    rw [runJOps_jr_nil (fun o ho => hJ _ hpq0 o ho) rfl hb']
    intro p hp; cases hp
  obtain ⟨⟨v, hst, hmap⟩, hDd, hrun', hnot, hrel'⟩ :=
    frameRelR_handOver hres hrel hoth' hv hl hjr hoffs
  refine ⟨q, b', blk, v, ow', dead R KC.1, hpq, hb', hv, hl, hst, hmap, hrun', hnot,
    fun d hd hm => ?_, hrel'⟩
  rcases List.mem_cons.mp hm with rfl | hm
  · exact hDd hd
  · exact (by simpa [dead] using (List.mem_filter.mp hd).2 : d ∉ R) hm

/-- **What a run with a hand-over leaves** (AGORA-1271), on graph `cfg` read
    through `ρ`: a path prefix from the entry, the body's run `o1` and then
    the hand-over `o2` (`sink res`, then `off`s). At the `sink` the result
    `res` holds a live block `blk` and owns a value of `m` whose addresses
    are `blk`'s; after it `blk` is no longer live, and `m` is related to
    the state the hand-over leaves, `res` out of the frame `S` and wiped like
    a register. -/
def HandRun (cfg : D.CFG) (ρ : D.Slot → D.Slot) (S R : List Var) (res : Var) (m : Mem) : Prop :=
  ∃ o1 o2 b' blk v ownMap' Dd offs, D.PathPre cfg 0 (o1 ++ o2) ∧
    runJOps (o1.map (D.JOp.ren ρ)) D.JState.init = some b' ∧
    o2.map (D.JOp.ren ρ) = handOps res offs ∧
    b'.fr.val res = some blk ∧ blk ∈ b'.live ∧
    m.st res = some ⟨true, some v⟩ ∧ ownMap' blk = v.ids ∧
    runJOps (handOps res offs) b' = some (handSt blk offs b') ∧
    blk ∉ (handSt blk offs b').live ∧
    (∀ d ∈ Dd, d ∉ res :: R) ∧
    FrameRelR (S.filter (· != res)) (res :: R) m
      (regsOff (res :: R) (wipeSt Dd (handSt blk offs b'))) ownMap'

end D.Tie

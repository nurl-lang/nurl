module

public import D.Tie
public import D.EmbDefs
public import D.EmbCheck

@[expose] public section

/-!
# D4b: the extractor's register slots in the tie (AGORA-1079, step 1)

`D.Tie.FrameRel` relates an A2 store to a D frame whose slots are the
function's A2 variables (`S`) and nothing else: every other slot holds no
block and no flag (`FrameRel.outside`).  The graphs nurl-cert extracts from
LLVM (`tv_core.nu`) also have *register* slots: at every tracked load the
extractor emits `copy r s`, a register `r` taking the slot's block and flag,
and the flag goes off again (`off r`) once the register is spent.  After that
`r` still names the block, so `FrameRel.outside` is false along every real
path, and the `tie_*` lemmas could not be chained through one.

This module relates the frame with its register slots wiped (`scrub R`) to
the A2 store instead (`FrameRelR`): a register may name any block it was
given, but between two A2 steps its flag is off.  Then

- `frameRelR_of_frameRel`: a frame related by `FrameRel` is related by
  `FrameRelR` for any set of registers disjoint from `S`;
- `runOpsC_scrub` / `tie_lift`: D ops that name no register commute with the
  wipe, so each `tie_*` lemma of `D.Tie` stated over a run of `D.Op`s (the
  `letv`, `assign`, `free`, `clr` handover, scope-end and exit ties) holds of
  `FrameRelR` as it is.  Not `tie_sink_jop`, whose `sink` is a `D.JOp` with no
  `D.Op` image (`tie_reg_sink` below is the extractor's form of it), nor the
  journal's drain (`tie_panic_journal`, `tie_panic_accepted`; here
  `tie_panicPt`);
- `tie_reg_read`: a read through a register (`read s; copy r s; read r;
  off r`), the extractor's shape of a load of an owned slot, changes nothing
  the relation sees: A2's read of `s` leaves its store as it is;
- `tie_reg_sink`: a handover through a register (`read s; copy r s; off s;
  sink r; off r`), the extractor's shape of a `sink` argument, is A2's
  `TakeVal.own` of `s` (`tie_sink_handover`'s `clr s`).

A borrowed parameter's block (`lent`) is made before it is named and is
never live (`FrameRelR.lentMade`); `tie_lent` binds one and `tie_reg_read_lent`
reads it through a register.  `tie_reg_drop` is the release at a scope's end
through a register (`dropForce`).  The panic journal: a registration of a
variable under its own flag (`tie_jpush`), its removal (`tie_jforget`), and
a call that may panic (`tie_panicPt`): where every variable that owns a
block is registered, the drain releases every live block exactly once.
-/

namespace D.Tie

open A2

/-- The frame with the register slots `R` wiped: no block in them. -/
def scrub (R : List D.Slot) (fr : D.Fr) : D.Fr :=
  ⟨fun x => if x ∈ R then none else fr.val x, fr.flg, fr.next⟩


/-- `FrameRelR S R m st ownMap`: the frame `st`, its registers `R` wiped,
    is related to the A2 store `m` by `FrameRel`; each register's flag is
    off (a register owns nothing between two A2 steps) and any block it
    names was made; a lent block (a borrowed parameter's, `lent`) was made
    and is not live; each panic-journal entry registers a variable under its
    own flag (`jpush x x`), once. -/
structure FrameRelR (S R : List Var) (m : Mem) (st : D.JState) (ownMap : Nat → List Nat) :
    Prop where
  disj : ∀ r ∈ R, r ∉ S
  regFlg : ∀ r ∈ R, st.fr.flg r = false
  regMade : ∀ r ∈ R, ∀ b, st.fr.val r = some b → b < st.fr.next
  lentMade : ∀ b ∈ st.lentB, b < st.fr.next ∧ b ∉ st.live
  jrIn : ∀ p ∈ st.jr, p.2 = p.1 ∧ p.1 ∈ S
  jrNodup : (st.jr.map Prod.fst).Nodup
  rel : FrameRel S m (scrub R st.fr) st.live ownMap

/-- A frame with no register in use is its own wipe. -/
theorem scrub_of_none {R : List D.Slot} {fr : D.Fr} (h : ∀ r ∈ R, fr.val r = none) :
    scrub R fr = fr := by
  cases fr with
  | mk val flg next =>
    simp only [scrub, D.Fr.mk.injEq, and_true]
    funext x
    by_cases hx : x ∈ R
    · have h1 := h x hx
      simp only at h1
      simp [hx, h1]
    · simp [hx]

/-- `FrameRel` gives `FrameRelR` for registers disjoint from the variables. -/
theorem frameRelR_of_frameRel {S R : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap) (hdisj : ∀ r ∈ R, r ∉ S) :
    FrameRelR S R m ⟨fr, live, [], []⟩ ownMap where
  disj := hdisj
  regFlg := fun r hr' => (hr.outside r (hdisj r hr')).2
  regMade := fun r hr' b hb => by
    rw [(hr.outside r (hdisj r hr')).1] at hb; cases hb
  lentMade := fun _ h => by cases h
  jrIn := fun _ h => by cases h
  jrNodup := List.nodup_nil
  rel := by
    rw [scrub_of_none (fun r hr' => (hr.outside r (hdisj r hr')).1)]
    exact hr

/-! ## D ops that name no register commute with the wipe -/

private theorem upd_scrub_val {R : List D.Slot} {f : D.Slot → Option Nat} {s : D.Slot}
    (hs : s ∉ R) (a : Option Nat) :
    (fun x => if x ∈ R then none else D.upd f s a x) =
      D.upd (fun x => if x ∈ R then none else f x) s a := by
  funext x
  by_cases hx : x ∈ R
  · have hxs : x ≠ s := fun e => hs (e ▸ hx)
    simp [D.upd, hx, hxs]
  · simp [D.upd, hx]

/-- One D op that names no register: the wipe commutes with it. -/
theorem stepC_scrub {R : List D.Slot} (fr : D.Fr) (live : List Nat) (o : D.Op)
    (ho : ∀ s ∈ o.slots, s ∉ R) :
    D.stepC (scrub R fr) live o = (D.stepC fr live o).map (fun p => (scrub R p.1, p.2)) := by
  cases o with
  | new s =>
    have hs := ho s (by simp [D.Op.slots])
    simp [D.stepC, scrub, upd_scrub_val hs]
  | put s =>
    have hs := ho s (by simp [D.Op.slots])
    simp [D.stepC, scrub, upd_scrub_val hs]
  | clr s =>
    have hs := ho s (by simp [D.Op.slots])
    simp only [D.stepC, scrub, hs, ite_false]
    by_cases hf : fr.flg s = true
    · simp only [hf, ite_true]
      cases hv : fr.val s with
      | none => rfl
      | some b => by_cases hb : b ∈ live <;> simp [hb]
    · simp [hf]
  | copy d s =>
    have hd := ho d (by simp [D.Op.slots])
    have hs := ho s (by simp [D.Op.slots])
    simp [D.stepC, scrub, hs, upd_scrub_val hd]
  | off s => simp [D.stepC, scrub]
  | drop s =>
    have hs := ho s (by simp [D.Op.slots])
    simp only [D.stepC, scrub, hs, ite_false]
    by_cases hf : fr.flg s = true
    · simp only [hf, ite_true]
      cases hv : fr.val s with
      | none => rfl
      | some b => by_cases hb : b ∈ live <;> simp [hb]
    · simp [hf]

/-- A run of D ops that name no register: the wipe commutes with it. -/
theorem runOpsC_scrub {R : List D.Slot} (os : List D.Op) (fr : D.Fr) (live : List Nat)
    (ho : ∀ o ∈ os, ∀ s ∈ o.slots, s ∉ R) :
    runOpsC os (scrub R fr) live = (runOpsC os fr live).map (fun p => (scrub R p.1, p.2)) := by
  induction os generalizing fr live with
  | nil => rfl
  | cons o os ih =>
    simp only [runOpsC]
    rw [stepC_scrub fr live o (ho o (by simp))]
    cases D.stepC fr live o with
    | none => rfl
    | some p =>
      simp only [Option.map_some]
      exact ih p.1 p.2 (fun o' h => ho o' (by simp [h]))

/-- A D op embedded as a `JOp` leaves the lent blocks and the journal as
    they are. -/
theorem stepJC_toJOp_gen (fr : D.Fr) (live lb : List Nat) (jr : List (D.Slot × D.Slot))
    (o : D.Op) :
    D.stepJC ⟨fr, live, lb, jr⟩ o.toJOp =
      (D.stepC fr live o).map (fun p => ⟨p.1, p.2, lb, jr⟩) := by
  cases o <;> simp only [D.Op.toJOp, D.stepJC, D.stepC]
  · rfl
  · rfl
  · cases fr.flg _ <;> cases fr.val _ <;> simp
  · rfl
  · rfl
  · cases fr.flg _ <;> cases fr.val _ <;> simp

/-- A run of D ops embedded as `JOp`s leaves the lent blocks and the journal
    as they are. -/
theorem runJOps_toJOp_gen (os : List D.Op) (fr : D.Fr) (live lb : List Nat)
    (jr : List (D.Slot × D.Slot)) :
    runJOps (os.map D.Op.toJOp) ⟨fr, live, lb, jr⟩ =
      (runOpsC os fr live).map (fun p => ⟨p.1, p.2, lb, jr⟩) := by
  induction os generalizing fr live with
  | nil => rfl
  | cons o os ih =>
    simp only [List.map_cons, runJOps, runOpsC]
    rw [stepJC_toJOp_gen]
    cases D.stepC fr live o with
    | none => rfl
    | some p => exact ih p.1 p.2

/-- A run of D ops makes blocks only from its frame's counter on: what is
    live after it was live before, or made by it; and the counter grows. -/
theorem runOpsC_fresh {os : List D.Op} {fr fr' : D.Fr} {live live' : List Nat}
    (h : runOpsC os fr live = some (fr', live')) :
    fr.next ≤ fr'.next ∧ ∀ b ∈ live', b ∈ live ∨ fr.next ≤ b := by
  induction os generalizing fr live with
  | nil =>
    simp only [runOpsC, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨Nat.le_refl _, fun b hb => .inl hb⟩
  | cons o os ih =>
    simp only [runOpsC] at h
    cases hs : D.stepC fr live o with
    | none => rw [hs] at h; cases h
    | some q =>
      rw [hs] at h
      obtain ⟨hn, hl⟩ := ih h
      have hq : fr.next ≤ q.1.next ∧ ∀ b ∈ q.2, b ∈ live ∨ fr.next ≤ b := by
        cases o <;> simp only [D.stepC] at hs
        · simp only [Option.some.injEq] at hs; subst hs
          refine ⟨Nat.le_succ _, fun b hb => ?_⟩
          rcases List.mem_cons.mp hb with rfl | hb
          · exact .inr (Nat.le_refl _)
          · exact .inl hb
        · simp only [Option.some.injEq] at hs; subst hs
          exact ⟨Nat.le_refl _, fun b hb => .inl hb⟩
        · split at hs
          · split at hs
            · split at hs
              · simp only [Option.some.injEq] at hs; subst hs
                exact ⟨Nat.le_refl _, fun b hb => .inl (List.mem_of_mem_erase hb)⟩
              · cases hs
            · cases hs
          · simp only [Option.some.injEq] at hs; subst hs
            exact ⟨Nat.le_refl _, fun b hb => .inl hb⟩
        · simp only [Option.some.injEq] at hs; subst hs
          exact ⟨Nat.le_refl _, fun b hb => .inl hb⟩
        · simp only [Option.some.injEq] at hs; subst hs
          exact ⟨Nat.le_refl _, fun b hb => .inl hb⟩
        · split at hs
          · split at hs
            · split at hs
              · simp only [Option.some.injEq] at hs; subst hs
                exact ⟨Nat.le_refl _, fun b hb => .inl (List.mem_of_mem_erase hb)⟩
              · cases hs
            · cases hs
          · simp only [Option.some.injEq] at hs; subst hs
            exact ⟨Nat.le_refl _, fun b hb => .inl hb⟩
      refine ⟨Nat.le_trans hq.1 hn, fun b hb => ?_⟩
      rcases hl b hb with hb | hb
      · exact hq.2 b hb
      · exact .inr (Nat.le_trans hq.1 hb)

/-- The journal-free, lent-free run of D ops embedded as `JOp`s. -/
theorem runJOps_toJOp (os : List D.Op) (fr : D.Fr) (live : List Nat) :
    runJOps (os.map D.Op.toJOp) ⟨fr, live, [], []⟩ =
      (runOpsC os fr live).map (fun p => ⟨p.1, p.2, [], []⟩) := by
  induction os generalizing fr live with
  | nil => rfl
  | cons o os ih =>
    simp only [List.map_cons, runJOps, runOpsC]
    rw [D.stepJC_toJOp]
    cases D.stepC fr live o with
    | none => rfl
    | some p => exact ih p.1 p.2

/-- **The `tie_*` lemmas over `D.Op` runs lift to `FrameRelR`**: where a run of D ops that
    names no register takes the wiped frame to a frame related to `m'`, the
    same run, as `JOp`s on the frame itself, ends in a state related to `m'`
    by `FrameRelR`.  The ownership map at the end is the caller's, the one
    `hrel` relates the run's end with (`ownMap'`); it may differ from the
    start's, as after an allocation (`tie_letv_new` / `tie_assign_new` give
    the fresh block its addresses).  No other part of `FrameRelR` names one. -/
theorem tie_lift {S R : List Var} {m m' : Mem} {st : D.JState} {ownMap ownMap' : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {os : List D.Op} (ho : ∀ o ∈ os, ∀ s ∈ o.slots, s ∉ R)
    {fr' : D.Fr} {live' : List Nat}
    (hrun : runOpsC os (scrub R st.fr) st.live = some (fr', live'))
    (hrel : FrameRel S m' fr' live' ownMap') :
    ∃ st', runJOps (os.map D.Op.toJOp) st = some st' ∧ st'.live = live' ∧
      FrameRelR S R m' st' ownMap' := by
  rw [runOpsC_scrub os st.fr st.live ho] at hrun
  cases hp : runOpsC os st.fr st.live with
  | none => rw [hp] at hrun; cases hrun
  | some p =>
    rw [hp] at hrun
    simp only [Option.map_some, Option.some.injEq, Prod.mk.injEq] at hrun
    obtain ⟨hfr, hlive⟩ := hrun
    obtain ⟨fr0, live0, lentB0, jr0⟩ := st
    simp only at hr hp hfr hlive ⊢
    refine ⟨⟨p.1, p.2, lentB0, jr0⟩, by rw [runJOps_toJOp_gen, hp]; rfl, hlive, ?_⟩
    have hfresh := runOpsC_fresh hp
    -- the registers: no op names one, so their flags and blocks are as before
    have hkeep : ∀ r ∈ R, p.1.flg r = fr0.flg r ∧ p.1.val r = fr0.val r ∧ fr0.next ≤ p.1.next := by
      intro r hrR
      clear hfr hlive hrel hr hfresh
      induction os generalizing fr0 live0 with
      | nil =>
        simp only [runOpsC, Option.some.injEq] at hp
        subst hp; exact ⟨rfl, rfl, Nat.le_refl _⟩
      | cons o os ih =>
        simp only [runOpsC] at hp
        cases hs : D.stepC fr0 live0 o with
        | none => rw [hs] at hp; cases hp
        | some q =>
          rw [hs] at hp
          have hor : ∀ s ∈ o.slots, s ≠ r := fun s hs' e => ho o (by simp) s hs' (e ▸ hrR)
          have hq : q.1.flg r = fr0.flg r ∧ q.1.val r = fr0.val r ∧ fr0.next ≤ q.1.next := by
            cases o <;> simp only [D.stepC] at hs
            · rename_i s; have := hor s (by simp [D.Op.slots])
              simp only [Option.some.injEq] at hs; subst hs
              simp [D.upd, Ne.symm this]
            · rename_i s; have := hor s (by simp [D.Op.slots])
              simp only [Option.some.injEq] at hs; subst hs
              simp [D.upd, Ne.symm this]
            · rename_i s
              split at hs
              · split at hs
                · split at hs
                  · simp only [Option.some.injEq] at hs; subst hs
                    simp [D.upd, Ne.symm (hor s (by simp [D.Op.slots]))]
                  · cases hs
                · cases hs
              · simp only [Option.some.injEq] at hs; subst hs; exact ⟨rfl, rfl, Nat.le_refl _⟩
            · rename_i d s; have := hor d (by simp [D.Op.slots])
              simp only [Option.some.injEq] at hs; subst hs
              simp [D.upd, Ne.symm this]
            · rename_i s; have := hor s (by simp [D.Op.slots])
              simp only [Option.some.injEq] at hs; subst hs
              simp [D.upd, Ne.symm this]
            · split at hs
              · split at hs
                · split at hs
                  · simp only [Option.some.injEq] at hs; subst hs; exact ⟨rfl, rfl, Nat.le_refl _⟩
                  · cases hs
                · cases hs
              · simp only [Option.some.injEq] at hs; subst hs; exact ⟨rfl, rfl, Nat.le_refl _⟩
          obtain ⟨h1, h2, h3⟩ := ih (fun o' h => ho o' (by simp [h])) q.1 q.2 hp
          exact ⟨h1.trans hq.1, h2.trans hq.2.1, Nat.le_trans hq.2.2 h3⟩
    exact
      { disj := hr.disj
        regFlg := fun r hrR => (hkeep r hrR).1.trans (hr.regFlg r hrR)
        regMade := fun r hrR b hb => by
          rw [(hkeep r hrR).2.1] at hb
          exact Nat.lt_of_lt_of_le (hr.regMade r hrR b hb) (hkeep r hrR).2.2
        lentMade := fun b hb => by
          obtain ⟨h1, h2⟩ := hr.lentMade b hb
          refine ⟨Nat.lt_of_lt_of_le h1 hfresh.1, fun hb' => ?_⟩
          rcases hfresh.2 b hb' with h | h
          · exact h2 h
          · exact absurd h1 (Nat.not_lt.mpr h)
        jrIn := hr.jrIn
        jrNodup := hr.jrNodup
        rel := by rw [← hfr, ← hlive] at hrel; exact hrel }

/-! ## Reads and handovers through a register -/

/-- **A read through a register** (`read s; copy r s; read r; off r`, the
    extractor's load of an owned slot): it fails nowhere, and the state it
    leaves is related to the same A2 store (a read changes no store). -/
theorem tie_reg_read {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {s r : Var} (hsS : s ∈ S) (hrR : r ∈ R) {v : Val}
    (hst : m.st s = some ⟨true, some v⟩) (hfs : st.fr.flg s = true) :
    ∃ st', runJOps [.read s, .copy r s, .read r, .off r] st = some st' ∧
      st'.live = st.live ∧ FrameRelR S R m st' ownMap := by
  have hsR : s ∉ R := fun h => hr.disj s h hsS
  have hrs : r ≠ s := fun e => hsR (e ▸ hrR)
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
  simp only at hfs
  have hown := hr.rel.ownIff s hsS
  rw [hst] at hown
  obtain ⟨b, hbL, hvs, hfs', -⟩ := hown.resolve_left (fun h => by simp [scrub] at h; rw [h.2] at hfs; cases hfs)
  simp only [scrub, hsR, ite_false] at hvs hfs' hbL
  have hfr : flg r = false := by have h1 := hr.regFlg r hrR; simpa using h1
  refine ⟨⟨⟨D.upd val r (some b), D.upd (D.upd flg r (flg s)) r false, next⟩, live, lentB, jr⟩,
    ?_, rfl, ?_⟩
  · simp [runJOps, D.stepJC, hvs, hbL, D.upd]
  · have hflg : D.upd (D.upd flg r (flg s)) r false = flg := by
      funext x; by_cases hx : x = r
      · subst hx; simp [D.upd, hfr]
      · simp [D.upd, hx]
    have hsc : scrub R ⟨D.upd val r (some b), flg, next⟩ = scrub R ⟨val, flg, next⟩ := by
      simp only [scrub, D.Fr.mk.injEq, and_true]
      funext x; by_cases hx : x ∈ R
      · simp [hx]
      · have hxr : x ≠ r := fun e => hx (e ▸ hrR)
        simp [hx, D.upd, hxr]
    rw [hflg]
    exact
      { disj := hr.disj
        regFlg := hr.regFlg
        regMade := fun r' hr' b' hb' => by
          by_cases h : r' = r
          · subst h; simp [D.upd] at hb'; subst hb'
            exact hr.rel.liveMade b hbL
          · simp [D.upd, h] at hb'; exact hr.regMade r' hr' b' hb'
        lentMade := hr.lentMade
        jrIn := hr.jrIn
        jrNodup := hr.jrNodup
        rel := by rw [hsc]; exact hr.rel }

/-- **A handover through a register** (`read s; copy r s; off s; sink r;
    off r`, the extractor's shape of a `sink` argument): it fails nowhere, it
    releases from the frame exactly the block `s` holds, and the state it
    leaves is related to A2's store with `s` moved out (`TakeVal.own`,
    `BindParams.sink`: the callee owns `ownMap b = v.ids` now). -/
theorem tie_reg_sink {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {s r : Var} (hsS : s ∈ S) (hrR : r ∈ R) {v : Val}
    (hst : m.st s = some ⟨true, some v⟩) (hfs : st.fr.flg s = true) :
    ∃ st' b, b ∈ st.live ∧ st.fr.val s = some b ∧ ownMap b = v.ids ∧
      runJOps [.read s, .copy r s, .off s, .sink r, .off r] st = some st' ∧
      st'.live = st.live.erase b ∧ FrameRelR S R (m.set s ⟨true, none⟩) st' ownMap := by
  have hsR : s ∉ R := fun h => hr.disj s h hsS
  have hrs : r ≠ s := fun e => hsR (e ▸ hrR)
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
  simp only at hfs
  obtain ⟨fr', live', b, hbL, hvs0, hids, hstep, hlive', hrel'⟩ :=
    tie_sink_handover hr.rel hsS hst (by simpa [scrub] using hfs)
  have hvs : val s = some b := by simpa [scrub, hsR] using hvs0
  have hfr : flg r = false := by have h1 := hr.regFlg r hrR; simpa using h1
  have hstep' : D.stepC (scrub R ⟨val, flg, next⟩) live (.clr s) =
      some (⟨(scrub R ⟨val, flg, next⟩).val, D.upd flg s false, next⟩, live.erase b) := by
    simp [D.stepC, scrub, hsR, hfs, hvs, hbL]
  simp only at hstep hbL hlive'
  rw [hstep'] at hstep
  simp only [Option.some.injEq, Prod.mk.injEq] at hstep
  obtain ⟨hfr', -⟩ := hstep
  refine ⟨⟨⟨D.upd val r (some b), D.upd (D.upd (D.upd flg r (flg s)) s false) r false, next⟩,
    live.erase b, lentB, jr⟩, b, hbL, hvs, hids, ?_, rfl, ?_⟩
  · simp [runJOps, D.stepJC, hvs, hbL, D.upd]
  · have hflg : D.upd (D.upd (D.upd flg r (flg s)) s false) r false = D.upd flg s false := by
      funext x; by_cases hx : x = r
      · subst hx; simp [D.upd, hrs, hfr]
      · simp [D.upd, hx]
    have hsc : scrub R ⟨D.upd val r (some b), D.upd flg s false, next⟩ = fr' := by
      rw [← hfr']
      simp only [scrub, D.Fr.mk.injEq, and_true, and_self]
      funext x; by_cases hx : x ∈ R
      · simp [hx]
      · have hxr : x ≠ r := fun e => hx (e ▸ hrR)
        simp [hx, D.upd, hxr]
    rw [hflg]
    exact
      { disj := hr.disj
        regFlg := fun r' hr' => by
          have hr's : r' ≠ s := fun e => hsR (e ▸ hr')
          have h1 := hr.regFlg r' hr'
          simp only at h1
          simp [D.upd, hr's, h1]
        regMade := fun r' hr' b' hb' => by
          by_cases h : r' = r
          · subst h; simp [D.upd] at hb'; subst hb'
            exact hr.rel.liveMade b hbL
          · simp [D.upd, h] at hb'; exact hr.regMade r' hr' b' hb'
        lentMade := fun c hc => by
          obtain ⟨h1, h2⟩ := hr.lentMade c hc
          exact ⟨h1, fun hm => h2 (List.mem_of_mem_erase hm)⟩
        jrIn := hr.jrIn
        jrNodup := hr.jrNodup
        rel := by simp only; rw [hsc, ← hlive']; exact hrel' }

/-! ## Borrowed parameters and the release at a scope's end -/

/-- **A borrowed parameter's block** (`lent s`, the extractor's binding of a
    parameter the function borrows): a fresh block, lent and not owned. It
    fails nowhere, and the state it leaves is related to the same A2 store,
    in which `s` owns nothing. -/
theorem tie_lent {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {s : Var} (hsS : s ∈ S)
    (hno : ∀ v, m.st s ≠ some ⟨true, some v⟩) :
    ∃ st', runJOps [.lent s] st = some st' ∧ st'.live = st.live ∧
      st'.fr.val s = some st.fr.next ∧ st.fr.next ∈ st'.lentB ∧ FrameRelR S R m st' ownMap := by
  have hsR : s ∉ R := fun h => hr.disj s h hsS
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
  refine ⟨⟨⟨D.upd val s (some next), D.upd flg s false, next + 1⟩, live, next :: lentB, jr⟩,
    rfl, rfl, by simp [D.upd], List.mem_cons_self .., ?_⟩
  have hr0 := hr.rel
  simp only [scrub] at hr0
  have hsc : scrub R ⟨D.upd val s (some next), D.upd flg s false, next + 1⟩ =
      ⟨D.upd (fun x => if x ∈ R then none else val x) s (some next), D.upd flg s false, next + 1⟩ := by
    simp only [scrub, D.Fr.mk.injEq, and_true]
    funext x; by_cases hx : x ∈ R
    · have hxs : x ≠ s := fun e => hsR (e ▸ hx)
      simp [hx, D.upd, hxs]
    · simp [hx, D.upd]
  have hflgs : flg s = false := by
    have h := hr0.ownIff s hsS
    cases hm : m.st s with
    | none => rw [hm] at h; simpa using h
    | some sl =>
      obtain ⟨o, vo⟩ := sl
      cases o <;> cases vo <;> rw [hm] at h <;> try simpa using h
      exact absurd hm (hno _)
  exact
    { disj := hr.disj
      regFlg := fun r hrR => by
        have hrs : r ≠ s := fun e => hsR (e ▸ hrR)
        have h1 := hr.regFlg r hrR; simp only at h1
        simp [D.upd, hrs, h1]
      regMade := fun r hrR b hb => by
        have hrs : r ≠ s := fun e => hsR (e ▸ hrR)
        simp only [D.upd, hrs, ite_false] at hb
        exact Nat.lt_succ_of_lt (hr.regMade r hrR b hb)
      lentMade := fun b hb => by
        rcases List.mem_cons.mp hb with rfl | hb
        · exact ⟨Nat.lt_succ_self _, fun hm => by have := hr0.liveMade _ hm; simp only at this; omega⟩
        · obtain ⟨h1, h2⟩ := hr.lentMade b hb
          exact ⟨Nat.lt_succ_of_lt h1, h2⟩
      jrIn := hr.jrIn
      jrNodup := hr.jrNodup
      rel := by
        rw [hsc]
        exact
          { nodup := hr0.nodup
            liveMade := fun b hb => Nat.lt_succ_of_lt (hr0.liveMade b hb)
            valMade := fun x b hb => by
              by_cases hx : x = s
              · subst hx; simp [D.upd] at hb; subst hb; simp
              · simp only [D.upd, hx, ite_false] at hb
                exact Nat.lt_succ_of_lt (hr0.valMade x b hb)
            outside := fun x hx => by
              have hxs : x ≠ s := fun e => hx (e ▸ hsS)
              simpa [D.upd, hxs] using hr0.outside x hx
            addrLive := hr0.addrLive
            addrDisj := hr0.addrDisj
            ownIff := fun x hx => by
              by_cases hxs : x = s
              · subst hxs
                cases hm : m.st x with
                | none => simp [D.upd]
                | some sl =>
                  obtain ⟨o, vo⟩ := sl
                  cases o <;> cases vo <;> simp [D.upd]
                  exact absurd hm (hno _)
              · have h := hr0.ownIff x hx
                simpa [D.upd, hxs] using h
            held := fun b hb => by
              obtain ⟨y, hyS, w, hmy, hvy, hfy, hids⟩ := hr0.held b hb
              have hys : y ≠ s := fun e => by subst e; exact hno w hmy
              exact ⟨y, hyS, w, hmy, by simpa [D.upd, hys] using hvy,
                by simpa [D.upd, hys] using hfy, hids⟩
            uniqOwner := fun x y b hx hy hb hvx hfx hvy hfy => by
              have hxs : x ≠ s := fun e => by subst e; simp [D.upd] at hfx
              have hys : y ≠ s := fun e => by subst e; simp [D.upd] at hfy
              simp only [D.upd, hxs, hys, ite_false] at hvx hfx hvy hfy
              exact hr0.uniqOwner x y b hx hy hb hvx hfx hvy hfy } }

/-- **A read of a borrowed slot through a register** (`read s; copy r s;
    read r; off r`, where `s` holds a lent block): it fails nowhere, and the
    state it leaves is related to the same A2 store. -/
theorem tie_reg_read_lent {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {s r : Var} (hsS : s ∈ S) (hrR : r ∈ R) {b : Nat}
    (hvs : st.fr.val s = some b) (hbL : b ∈ st.lentB) :
    ∃ st', runJOps [.read s, .copy r s, .read r, .off r] st = some st' ∧
      st'.live = st.live ∧ FrameRelR S R m st' ownMap := by
  have hsR : s ∉ R := fun h => hr.disj s h hsS
  have hrs : r ≠ s := fun e => hsR (e ▸ hrR)
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
  simp only at hvs hbL
  have hfr : flg r = false := by have h1 := hr.regFlg r hrR; simpa using h1
  refine ⟨⟨⟨D.upd val r (some b), D.upd (D.upd flg r (flg s)) r false, next⟩, live, lentB, jr⟩,
    ?_, rfl, ?_⟩
  · simp [runJOps, D.stepJC, hvs, hbL, D.upd]
  · have hflg : D.upd (D.upd flg r (flg s)) r false = flg := by
      funext x; by_cases hx : x = r
      · subst hx; simp [D.upd, hfr]
      · simp [D.upd, hx]
    have hsc : scrub R ⟨D.upd val r (some b), flg, next⟩ = scrub R ⟨val, flg, next⟩ := by
      simp only [scrub, D.Fr.mk.injEq, and_true]
      funext x; by_cases hx : x ∈ R
      · simp [hx]
      · have hxr : x ≠ r := fun e => hx (e ▸ hrR)
        simp [hx, D.upd, hxr]
    rw [hflg]
    exact
      { disj := hr.disj
        regFlg := hr.regFlg
        regMade := fun r' hr' b' hb' => by
          by_cases h : r' = r
          · subst h; simp [D.upd] at hb'; subst hb'
            exact (hr.lentMade b hbL).1
          · simp [D.upd, h] at hb'; exact hr.regMade r' hr' b' hb'
        lentMade := hr.lentMade
        jrIn := hr.jrIn
        jrNodup := hr.jrNodup
        rel := by rw [hsc]; exact hr.rel }

/-- **The release at a scope's end through a register** (`read s; copy r s;
    read r; dropForce s; off r`, the extractor's shape of `__dropif(true, s)`
    on an owned slot): it fails nowhere, it releases from the frame exactly
    the block `s` holds, whose addresses are the ones A2's `DropSlot` frees,
    and with `s`'s flag cleared (the `off` the return makes moot) the state
    is related to A2's store with `s` dropped (`Step.scopeSkip`).  The
    sequence itself leaves the flag set, so the state it returns is not
    chained into a next tie as it is: past a scope's end, `s` is a dead
    slot, which the relation has yet to drop from `S` (AGORA-1079, step 2). -/
theorem tie_reg_drop {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {s r : Var} (hsS : s ∈ S) (hrR : r ∈ R) {v : Val}
    {a' : Nat → Bool} (hst : m.st s = some ⟨true, some v⟩) (hfs : st.fr.flg s = true)
    (hf : A2.Frees m.alloc v a') :
    ∃ st' b, b ∈ st.live ∧ st.fr.val s = some b ∧ ownMap b = v.ids ∧
      a' = clearIds m.alloc (ownMap b) ∧
      runJOps [.read s, .copy r s, .read r, .dropForce s, .off r] st = some st' ∧
      st'.live = st.live.erase b ∧
      FrameRelR S R ({ m with alloc := a' }.remove s)
        ⟨⟨st'.fr.val, D.upd st'.fr.flg s false, st'.fr.next⟩, st'.live, st'.lentB, st'.jr⟩ ownMap := by
  have hsR : s ∉ R := fun h => hr.disj s h hsS
  have hrs : r ≠ s := fun e => hsR (e ▸ hrR)
  obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
  simp only at hfs
  obtain ⟨fr', live', hrun, hrel', hcase⟩ := tie_dropSlot hr.rel hsS hst (.owned hf)
  obtain ⟨b, hbL, hvs0, -, hids, hlive', haEq⟩ :=
    hcase.resolve_left (fun h => by simp [scrub] at h; rw [h.2.1] at hfs; cases hfs)
  have hvs : val s = some b := by simpa [scrub, hsR] using hvs0
  have hfr : flg r = false := by have h1 := hr.regFlg r hrR; simpa using h1
  simp only at hbL hlive' hrun
  have hrun' : runOpsC [.drop s, .off s] (scrub R ⟨val, flg, next⟩) live =
      some (⟨(scrub R ⟨val, flg, next⟩).val, D.upd flg s false, next⟩, live.erase b) := by
    simp [runOpsC, D.stepC, scrub, hsR, hfs, hvs, hbL]
  rw [hrun'] at hrun
  simp only [Option.some.injEq, Prod.mk.injEq] at hrun
  obtain ⟨hfr', -⟩ := hrun
  refine ⟨⟨⟨D.upd val r (some b), D.upd (D.upd flg r (flg s)) r false, next⟩,
    live.erase b, lentB, jr⟩, b, hbL, hvs, hids, haEq, ?_, rfl, ?_⟩
  · simp [runJOps, D.stepJC, hvs, hbL, D.upd]
  · have hflg : D.upd (D.upd (D.upd flg r (flg s)) r false) s false = D.upd flg s false := by
      funext x; by_cases hx : x = r
      · subst hx; simp [D.upd, hrs, hfr]
      · simp [D.upd, hx]
    have hsc : scrub R ⟨D.upd val r (some b), D.upd flg s false, next⟩ = fr' := by
      rw [← hfr']
      simp only [scrub, D.Fr.mk.injEq, and_true, and_self]
      funext x; by_cases hx : x ∈ R
      · simp [hx]
      · have hxr : x ≠ r := fun e => hx (e ▸ hrR)
        simp [hx, D.upd, hxr]
    simp only
    rw [hflg]
    exact
      { disj := hr.disj
        regFlg := fun r' hr' => by
          have hr's : r' ≠ s := fun e => hsR (e ▸ hr')
          have h1 := hr.regFlg r' hr'
          simp only at h1
          simp [D.upd, hr's, h1]
        regMade := fun r' hr' b' hb' => by
          by_cases h : r' = r
          · subst h; simp [D.upd] at hb'; subst hb'
            exact hr.rel.liveMade b hbL
          · simp [D.upd, h] at hb'; exact hr.regMade r' hr' b' hb'
        lentMade := fun c hc => by
          obtain ⟨h1, h2⟩ := hr.lentMade c hc
          exact ⟨h1, fun hm => h2 (List.mem_of_mem_erase hm)⟩
        jrIn := hr.jrIn
        jrNodup := hr.jrNodup
        rel := by rw [hsc, ← hlive']; exact hrel' }

/-! ## The panic journal -/

/-- A drain of entries that each register a slot under its own flag, where
    every flagged registered slot holds a live block and no two hold the same
    one: it succeeds, and releases exactly the blocks those slots hold. -/
theorem drainGo_self (fr : D.Fr) :
    ∀ (jr : List (D.Slot × D.Slot)) (live : List Nat), live.Nodup →
    (∀ p ∈ jr, p.2 = p.1) → (jr.map Prod.fst).Nodup →
    (∀ p ∈ jr, fr.flg p.1 = true → ∃ b, fr.val p.1 = some b ∧ b ∈ live) →
    (∀ p ∈ jr, ∀ q ∈ jr, fr.flg p.1 = true → fr.flg q.1 = true →
      fr.val p.1 = fr.val q.1 → p.1 = q.1) →
    ∃ live', D.drainGo fr jr live = some live' ∧ live'.Nodup ∧
      ∀ b, b ∈ live' ↔ (b ∈ live ∧ ∀ p ∈ jr, fr.flg p.1 = true → fr.val p.1 ≠ some b) := by
  intro jr
  induction jr with
  | nil =>
    intro live hnd _ _ _ _
    exact ⟨live, rfl, hnd, fun b => by simp⟩
  | cons e rest ih =>
    intro live hnd hsub hknd hown huniq
    obtain ⟨s, f⟩ := e
    have hf : f = s := hsub (s, f) (List.mem_cons_self ..)
    subst hf
    simp only [List.map_cons, List.nodup_cons] at hknd
    obtain ⟨hsnot, hknd'⟩ := hknd
    have hsub' : ∀ p ∈ rest, p.2 = p.1 := fun p hp => hsub p (List.mem_cons_of_mem _ hp)
    have huniq' : ∀ p ∈ rest, ∀ q ∈ rest, fr.flg p.1 = true → fr.flg q.1 = true →
        fr.val p.1 = fr.val q.1 → p.1 = q.1 := fun p hp q hq =>
      huniq p (List.mem_cons_of_mem _ hp) q (List.mem_cons_of_mem _ hq)
    -- a registered slot of the rest is not `f`
    have hne : ∀ p ∈ rest, p.1 ≠ f := fun p hp e => hsnot (e ▸ List.mem_map_of_mem hp)
    by_cases hfs : fr.flg f = true
    · obtain ⟨b, hvb, hbL⟩ := hown (f, f) (List.mem_cons_self ..) hfs
      have hown' : ∀ p ∈ rest, fr.flg p.1 = true → ∃ c, fr.val p.1 = some c ∧ c ∈ live.erase b := by
        intro p hp hfp
        obtain ⟨c, hvc, hcL⟩ := hown p (List.mem_cons_of_mem _ hp) hfp
        refine ⟨c, hvc, (hnd.mem_erase_iff).mpr ⟨fun hcb => ?_, hcL⟩⟩
        subst hcb
        exact hne p hp (huniq p (List.mem_cons_of_mem _ hp) (f, f) (List.mem_cons_self ..) hfp hfs
          (hvc.trans hvb.symm))
      obtain ⟨live', hdr, hnd', hmem⟩ := ih (live.erase b) (hnd.erase b) hsub' hknd' hown' huniq'
      refine ⟨live', ?_, hnd', fun c => ?_⟩
      · simp only [D.drainGo, hfs, ite_true, hvb, hbL]; exact hdr
      · rw [hmem c, hnd.mem_erase_iff]
        constructor
        · rintro ⟨⟨hcb, hcL⟩, hall⟩
          refine ⟨hcL, fun p hp hfp => ?_⟩
          rcases List.mem_cons.mp hp with rfl | hp
          · rw [hvb]; exact fun h => hcb (Option.some.inj h).symm
          · exact hall p hp hfp
        · rintro ⟨hcL, hall⟩
          refine ⟨⟨fun hcb => ?_, hcL⟩, fun p hp hfp => hall p (List.mem_cons_of_mem _ hp) hfp⟩
          subst hcb
          exact hall (f, f) (List.mem_cons_self ..) hfs hvb
    · have hfs' : fr.flg f = false := by simpa using hfs
      have hown' : ∀ p ∈ rest, fr.flg p.1 = true → ∃ c, fr.val p.1 = some c ∧ c ∈ live :=
        fun p hp => hown p (List.mem_cons_of_mem _ hp)
      obtain ⟨live', hdr, hnd', hmem⟩ := ih live hnd hsub' hknd' hown' huniq'
      refine ⟨live', ?_, hnd', fun c => ?_⟩
      · simp only [D.drainGo, hfs', Bool.false_eq_true, ite_false]; exact hdr
      · rw [hmem c]
        constructor
        · rintro ⟨hcL, hall⟩
          refine ⟨hcL, fun p hp hfp => ?_⟩
          rcases List.mem_cons.mp hp with rfl | hp
          · simp [hfs'] at hfp
          · exact hall p hp hfp
        · rintro ⟨hcL, hall⟩
          exact ⟨hcL, fun p hp hfp => hall p (List.mem_cons_of_mem _ hp) hfp⟩

/-- **A journal registration** (`jpush x x`, before a call that may panic):
    it fails nowhere for a variable not yet registered, and the state is
    related to the same A2 store. -/
theorem tie_jpush {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {s : Var} (hsS : s ∈ S) (hnew : s ∉ st.jr.map Prod.fst) :
    ∃ st', runJOps [.jpush s s] st = some st' ∧ st'.live = st.live ∧
      st'.jr = (s, s) :: st.jr ∧ FrameRelR S R m st' ownMap := by
  obtain ⟨fr, live, lentB, jr⟩ := st
  simp only at hnew
  have hany : jr.any (fun p => p.1 == s) = false := by
    rw [List.any_eq_false]
    intro p hp hps
    exact hnew (by simpa [beq_iff_eq.mp hps] using List.mem_map_of_mem (f := Prod.fst) hp)
  refine ⟨⟨fr, live, lentB, (s, s) :: jr⟩, by simp [runJOps, D.stepJC, hany], rfl, rfl, ?_⟩
  exact
    { disj := hr.disj
      regFlg := hr.regFlg
      regMade := hr.regMade
      lentMade := hr.lentMade
      jrIn := fun p hp => by
        rcases List.mem_cons.mp hp with rfl | hp
        · exact ⟨rfl, hsS⟩
        · exact hr.jrIn p hp
      jrNodup := by simp only [List.map_cons, List.nodup_cons]; exact ⟨hnew, hr.jrNodup⟩
      rel := hr.rel }

/-- **A journal removal** (`jforget x`, once the call returned or the slot
    was handed on): it fails nowhere, and the state is related to the same
    A2 store. -/
theorem tie_jforget {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) (s : Var) :
    ∃ st', runJOps [.jforget s] st = some st' ∧ st'.live = st.live ∧
      st'.jr = st.jr.filter (fun p => p.1 != s) ∧ FrameRelR S R m st' ownMap := by
  obtain ⟨fr, live, lentB, jr⟩ := st
  refine ⟨⟨fr, live, lentB, jr.filter (fun p => p.1 != s)⟩, rfl, rfl, rfl, ?_⟩
  exact
    { disj := hr.disj
      regFlg := hr.regFlg
      regMade := hr.regMade
      lentMade := hr.lentMade
      jrIn := fun p hp => hr.jrIn p (List.mem_filter.mp hp).1
      jrNodup := hr.jrNodup.sublist (List.filter_sublist.map Prod.fst)
      rel := hr.rel }

/-- **A call that may panic** (`panicPt`): where every variable that owns a
    block is registered in the journal, the drain the panic would run
    succeeds and releases every live block of the frame exactly once
    (`D.drainJ`), so the frame's run goes on past the call with nothing
    changed, still related to the same A2 store. -/
theorem tie_panicPt {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap)
    (hcomp : ∀ x ∈ S, st.fr.flg x = true → (x, x) ∈ st.jr) :
    D.drainJ st.fr st.jr st.live = true ∧ runJOps [.panicPt] st = some st ∧
      FrameRelR S R m st ownMap := by
  have hval : ∀ x ∈ S, (scrub R st.fr).val x = st.fr.val x := fun x hx => by
    have hxR : x ∉ R := fun h => hr.disj x h hx
    simp [scrub, hxR]
  have hown : ∀ p ∈ st.jr, st.fr.flg p.1 = true → ∃ b, st.fr.val p.1 = some b ∧ b ∈ st.live := by
    intro p hp hfp
    have hpS := (hr.jrIn p hp).2
    have h := hr.rel.ownIff p.1 hpS
    cases hm : m.st p.1 with
    | none => rw [hm] at h; simp [scrub] at h; rw [h] at hfp; cases hfp
    | some sl =>
      obtain ⟨o, vo⟩ := sl
      cases o <;> cases vo <;> rw [hm] at h
      · simp [scrub] at h; rw [h] at hfp; cases hfp
      · simp [scrub] at h; rw [h] at hfp; cases hfp
      · simp [scrub] at h; rw [h] at hfp; cases hfp
      · obtain ⟨b, hbL, hvb, -, -⟩ :=
          h.resolve_left (fun h0 => by simp [scrub] at h0; rw [h0.2] at hfp; cases hfp)
        exact ⟨b, by rw [← hval p.1 hpS]; exact hvb, hbL⟩
  have huniq : ∀ p ∈ st.jr, ∀ q ∈ st.jr, st.fr.flg p.1 = true → st.fr.flg q.1 = true →
      st.fr.val p.1 = st.fr.val q.1 → p.1 = q.1 := by
    intro p hp q hq hfp hfq hpq
    obtain ⟨b, hvb, hbL⟩ := hown p hp hfp
    have hpS := (hr.jrIn p hp).2
    have hqS := (hr.jrIn q hq).2
    exact hr.rel.uniqOwner p.1 q.1 b hpS hqS hbL (by rw [hval p.1 hpS]; exact hvb)
      (by simpa [scrub] using hfp) (by rw [hval q.1 hqS, ← hpq]; exact hvb) (by simpa [scrub] using hfq)
  obtain ⟨live', hdr, -, hmem⟩ := drainGo_self st.fr st.jr st.live hr.rel.nodup
    (fun p hp => (hr.jrIn p hp).1) hr.jrNodup hown huniq
  have hempty : live' = [] := by
    rw [List.eq_nil_iff_forall_not_mem]
    intro b hb
    obtain ⟨hbL, hall⟩ := (hmem b).mp hb
    obtain ⟨x, hxS, w, -, hvx, hfx, -⟩ := hr.rel.held b hbL
    have hfx' : st.fr.flg x = true := by simpa [scrub] using hfx
    exact hall (x, x) (hcomp x hxS hfx') hfx' (by rw [← hval x hxS]; exact hvx)
  have hdj : D.drainJ st.fr st.jr st.live = true := by simp [D.drainJ, hdr, hempty]
  exact ⟨hdj, by simp [runJOps, D.stepJC, hdj], hr⟩

/-! ## Witness: a path the extractor emits -/

/-- **Witness**: the path of `f` in the certify program
    `owner_moved_only_on_an_early_return_from_a_loop` that leaves the loop by
    `^ ( eat acc )`, as `Drops.lean` has it: `new 0` (`acc`'s buffer), a read
    of `acc` through register `2` (`vec_len`), and `acc` handed to `eat`'s
    `sink` parameter through register `3`. Each piece keeps `FrameRelR` with
    A2's store, and the frame ends with no live block, `acc` moved out. -/
theorem tie_witness_registers :
    let S : List Var := [0]
    let R : List Var := [1, 2, 3]
    ∃ (m : Mem) (st : D.JState) (ownMap : Nat → List Nat),
      runJOps ([.new 0] ++ [.read 0, .copy 2 0, .read 2, .off 2] ++
        [.read 0, .copy 3 0, .off 0, .sink 3, .off 3]) D.JState.init = some st ∧
      FrameRelR S R m st ownMap ∧ st.live = [] ∧ m.st 0 = some ⟨true, none⟩ := by
  intro S R
  have hdisj : ∀ r ∈ R, r ∉ S := by decide
  have hr0 := frameRel_empty S 2
  obtain ⟨fr1, live1, h1, hr1⟩ := tie_letv_new hr0 (x := 0) (by simp [S]) rfl .int (es := []) (Or.inl rfl)
  have hrr1 := frameRelR_of_frameRel (R := R) hr1 hdisj
  have hst1 : runJOps [.new 0] D.JState.init = some ⟨fr1, live1, [], []⟩ := by
    have := runJOps_toJOp [.new 0] D.Fr.init []
    simp only [List.map_cons, List.map_nil, D.Op.toJOp] at this
    rw [show D.JState.init = ⟨D.Fr.init, [], [], []⟩ from rfl, this]
    simp [runOpsC, h1]
  have hflg1 : fr1.flg 0 = true := by
    simp [D.stepC, D.Fr.init] at h1; rw [← h1.1]; simp [D.upd]
  obtain ⟨st2, h2, hlive2, hrr2⟩ :=
    tie_reg_read hrr1 (s := 0) (r := 2) (by simp [S]) (by simp [R]) (v := .node .int 0 1 [])
      (by simp [Mem.set, A2.upd]) hflg1
  have hflg2 : st2.fr.flg 0 = true := by
    have hv1 : fr1.val 0 = some 0 ∧ 0 ∈ live1 := by
      simp [D.stepC, D.Fr.init] at h1; rw [← h1.1, ← h1.2]; simp [D.upd]
    simp [runJOps, D.stepJC, hv1.1, hv1.2, D.upd] at h2
    rw [← h2]; simp [D.upd, hflg1]
  obtain ⟨st3, b, hb, -, -, h3, hlive3, hrr3⟩ :=
    tie_reg_sink hrr2 (s := 0) (r := 3) (by simp [S]) (by simp [R]) (v := .node .int 0 1 [])
      (by simp [Mem.set, A2.upd]) hflg2
  refine ⟨_, st3, _, ?_, hrr3, ?_, by simp [Mem.set, A2.upd]⟩
  · rw [runJOps_append, runJOps_append, hst1]
    simp only [Option.bind_some]
    rw [h2]; simp only [Option.bind_some]; exact h3
  · -- one block was made, and it is the one handed over
    simp [D.stepC, D.Fr.init] at h1
    obtain ⟨-, rfl⟩ := h1
    rw [hlive3, hlive2]
    simp only at hb ⊢
    rw [hlive2] at hb
    simp at hb; subst hb; simp

end D.Tie

module

public import A2.Rhs
public import A2.SweepD

@[expose] public section

/-! A2 — the memory side of each step. -/

namespace A2

/-- A slot that was there before keeps its contents: every root reaches the
    same memory. -/
theorem rootKeep_ext {m m' : Mem} (h : ∀ o, m.st o ≠ none → m'.st o = m.st o) (r : Var)
    (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) : RootKeep m m' r := by
  refine ⟨fun n hn => ?_, fun o ho => by rw [h r (by rw [ho]; simp)]; exact ho⟩
  have hown : ∀ o T, OwnedAt m o T → OwnedAt m' o T := fun o T hT => by
    unfold OwnedAt at *; rw [h o (by rw [hT]; simp)]; exact hT
  rcases hn with ⟨T0, hn, ht⟩ | ⟨v, c, hc, ht, hnode⟩ | ⟨v, d, o', l, hc, ht, hdata⟩ | ⟨v, k, q, hc, ht, hn⟩ |
    ⟨v, k, hc, ht, hn⟩
  · exact Or.inl ⟨T0, by rw [h r (by rw [hn]; simp)]; exact hn, ht⟩
  · exact Or.inr (Or.inl ⟨v, c, by rw [h r (by rw [hc]; simp)]; exact hc, ht, hnode.mono hown hb⟩)
  · exact Or.inr (Or.inr (Or.inl ⟨v, d, o', l, by rw [h r (by rw [hc]; simp)]; exact hc, ht, hdata.mono hown hb⟩))
  · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨v, k, q, by rw [h r (by rw [hc]; simp)]; exact hc, ht, hn⟩)))
  · exact Or.inr (Or.inr (Or.inr (Or.inr ⟨v, k, by rw [h r (by rw [hc]; simp)]; exact hc, ht, hn⟩)))

theorem SlotOK.ext {m m' : Mem} (h : ∀ o, m.st o ≠ none → m'.st o = m.st o) {E : Entry} {sl : Slot}
    (hs : SlotOK m E sl) (hb : m'.blk = m.blk := by rfl) : SlotOK m' E sl :=
  hs.keep (fun dep _ => ⟨(rootKeep_ext h dep.root (BlkLe.of_eq hb)).vkeep (BlkLe.of_eq hb),
    (rootKeep_ext h dep.root (BlkLe.of_eq hb)).hkeep⟩) hb

/-- Binding a fresh variable to what a right-hand side produced. -/
theorem MInv.add {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} (hx : Γ x = none) (hxn : x < m.nv)
    {E : Entry} {v : Val} {o : Bool} (hout : RhsOut m Γ E v o)
    (harm : E.dtor = true → E.dbind = true := by intro h; simp_all)
    (hview : E.dbind = true → E.ty.holdsView = true := by intro h; simp_all)
    (hfl : E.dbind = true → E.dtor = true := by intro h; simp_all)
    (hfe : FreshE Γ E := by fresh_e) :
    MInv (m.set x ⟨o, some v⟩) (setE Γ x E) := by
  have hmx : m.st x = none := by
    have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
  have hext : ∀ o', m.st o' ≠ none → (m.set x ⟨o, some v⟩).st o' = m.st o' := by
    intro o' ho'
    have : o' ≠ x := fun h => ho' (h ▸ hmx)
    simp [upd_ne _ _ this]
  have hroot : ∀ r Er, Γ r = some Er → r ≠ x := fun r Er h hr => by rw [hr, hx] at h; cases h
  -- AGORA-1077: a fresh binding is reached from nothing bound
  have hself : NoSelf (setE Γ x E) := by
    have hnr : E.mode ≠ .rootb := by rcases hout.mode with h | h <;> rw [h] <;> simp
    refine noSelf_upd hi.noSelf (fun h => absurd h hnr) fun hl hn d hdd hnm _ => ?_
    have hn' : E.ty ≠ .int := by
      rcases hn with h | h
      · exact h
      · exact absurd h hnr
    obtain ⟨Er, hEr, _⟩ := hout.wf hn' d.root (List.mem_map_of_mem hdd)
    refine ⟨hroot d.root Er hEr, fun Ep hp hm hpl hr => ?_⟩
    obtain ⟨Ex', hEx'⟩ := hi.wf.reach_bound hr Ep hp hm hpl
    rw [hx] at hEx'; cases hEx'
  constructor
  case noSelf => exact hself
  case selfOwn =>
    -- AGORA-1179: the new tree is the right-hand side's (`RhsOut.valOwn`)
    intro w Ew T hw hT ho
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      simp only [Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq] at hT
      obtain ⟨rfl, rfl⟩ := hT
      have hown : E.mode = .own := by
        rcases hout.mode with h | h
        · exact h
        · have := hout.own; rw [h] at this; cases this
      exact (hout.valOwn hown).2.2.2.2.2.2.1
    · simp only [setE, upd_ne _ _ hwx] at hw
      simp only [Mem.set_st, upd_ne _ _ hwx] at hT
      exact hi.selfOwn w Ew T hw hT ho
  · intro w
    by_cases hw : w = x
    · subst hw; simp [setE]
    · simp only [setE, upd_ne _ _ hw, Mem.set_st]; exact hi.dom w
  · intro w Ew hw
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      refine ⟨⟨o, some v⟩, by simp, hout.tyok, ?_⟩
      have hos : o = E.mode.ownSlot := hout.own
      refine SlotOK0.slotOK ⟨hos, fun hm => ?_, fun hm hl => ?_⟩
      · have hown : E.mode = .own := by
          rcases hout.mode with h | h
          · exact h
          · rw [h] at hm; cases hm
        obtain ⟨hvec, hwf, hvs, _⟩ := hout.valOwn hown
        exact ⟨hvec, fun T hT => by cases hT; exact hwf, fun _ => ⟨v, rfl, hvs.keep fun dep _ =>
          (rootKeep_ext hext dep.root).vkeep⟩⟩
      · have hbor : E.mode = .bor := by
          rcases hout.mode with h | h
          · rw [h] at hm; cases hm
          · exact h
        refine ⟨v, rfl, (hout.valBor hbor).keep (fun dep _ => ?_) (fun dep _ => ?_)⟩
        · exact ⟨(rootKeep_ext hext dep.root).vkeep, (rootKeep_ext hext dep.root).hkeep⟩
        · exact ⟨(rootKeep_ext hext dep.root).vkeep, (rootKeep_ext hext dep.root).hkeep⟩
    · simp only [setE, upd_ne _ _ hwx] at hw
      obtain ⟨sl, hsl, hok, hslot⟩ := hi.slot w Ew hw
      exact ⟨sl, by simp [upd_ne _ _ hwx, hsl], hok, hslot.ext hext⟩
  · cases o with
    | false =>
      exact { nodup := fun o' T hT => hi.heap.nodup o' T (by
                rcases ownedAt_set.mp hT with ⟨_, h⟩ | ⟨_, h⟩
                · cases h
                · exact h)
              disj := fun o1 o2 T U hne h1 h2 => by
                rcases ownedAt_set.mp h1 with ⟨_, h⟩ | ⟨_, h1⟩
                · cases h
                rcases ownedAt_set.mp h2 with ⟨_, h⟩ | ⟨_, h2⟩
                · cases h
                exact hi.heap.disj o1 o2 T U hne h1 h2
              alloc := fun o' T hT => hi.heap.alloc o' T (by
                rcases ownedAt_set.mp hT with ⟨_, h⟩ | ⟨_, h⟩
                · cases h
                · exact h)
              blk := hi.heap.blk.frame rfl (Nat.le_refl _) (fun _ _ => rfl) (fun o' T hT i hi' =>
                hi.heap.notPay (by
                  rcases ownedAt_set.mp hT with ⟨_, h⟩ | ⟨_, h⟩
                  · cases h
                  · exact h) hi')
              views := hi.heap.views }
    | true =>
      have hown : E.mode = .own := by
        rcases hout.mode with h | h
        · exact h
        · have := hout.own; rw [h] at this; cases this
      obtain ⟨_, _, _, hnd, hal, hdis, hsf, hnp⟩ := hout.valOwn hown
      refine hi.heap.put (x := x) (T := v) _ (fun o' U hU => ?_) (fun U hU => by
          unfold OwnedAt at hU; rw [hmx] at hU; cases hU) hnd hal hdis (fun _ _ _ _ _ => rfl)
        (Nat.le_refl _) hnp (fun _ _ => rfl)
      rcases ownedAt_set.mp hU with ⟨h1, h2⟩ | h
      · cases h2; exact Or.inl ⟨h1, rfl⟩
      · exact Or.inr h
  · intro w hw
    by_cases hwx : w = x
    · subst hwx; exact hxn
    · simp only [Mem.set_st, upd_ne _ _ hwx] at hw; exact hi.nvSt w hw
  · intro w Ew b hw
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      rcases hout.mode with h | h <;> rw [h] <;> simp
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.noInout w Ew b hw
  · intro w Ew hw
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      rcases hout.mode with h | h <;> rw [h] <;> simp
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.noRegion w Ew hw
  · intro w Ew hw
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      rcases hout.mode with h | h <;> rw [h] <;> simp
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.noDyn w Ew hw
  · refine ⟨?live, ?dtorc, ?armc, ?viewc⟩
    case armc =>
      intro w Ew hw hd
      by_cases hwx : w = x
      · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; exact harm hd
      · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.wf.arm w Ew hw hd
    case viewc =>
      intro w Ew hw hd
      by_cases hwx : w = x
      · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; exact hview hd
      · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.wf.view w Ew hw hd
    case dtorc =>
      intro w Ew hw hd hos hn d hdd hnm
      by_cases hwx : w = x
      · subst hwx
        simp only [setE, upd_same, Option.some.injEq] at hw
        subst hw
        have hn' : E.ty ≠ .int := by
          rcases hn with h | h
          · exact h
          · rcases hout.mode with h' | h' <;> rw [h'] at h <;> cases h
        obtain ⟨Er, hEr, hro⟩ := hout.wf hn' d.root (List.mem_map_of_mem hdd)
        exact ⟨Er, by simp [setE, upd_ne _ _ (hroot d.root Er hEr), hEr], hro⟩
      · simp only [setE, upd_ne _ _ hwx] at hw
        obtain ⟨Er, hEr, hro⟩ := hi.wf.dtor w Ew hw hd hos hn d hdd hnm
        exact ⟨Er, by simp [setE, upd_ne _ _ (hroot d.root Er hEr), hEr], hro⟩
    intro w Ew hw hl hn r hr
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      have hn' : E.ty ≠ .int := by
        rcases hn with h | h
        · exact h
        · rcases hout.mode with h' | h' <;> rw [h'] at h <;> cases h
      obtain ⟨Er, hEr, hro⟩ := hout.wf hn' r hr
      exact ⟨Er, by simp [setE, upd_ne _ _ (hroot r Er hEr), hEr], hro⟩
    · simp only [setE, upd_ne _ _ hwx] at hw
      obtain ⟨Er, hEr, hro⟩ := hi.wf w Ew hw hl hn r hr
      exact ⟨Er, by simp [setE, upd_ne _ _ (hroot r Er hEr), hEr], hro⟩
  · intro p Ep hp hm
    by_cases hpx : p = x
    · subst hpx
      simp only [setE, upd_same, Option.some.injEq] at hp
      subst hp
      rcases hout.mode with h | h <;> rw [h] at hm <;> cases hm
    · simp only [setE, upd_ne _ _ hpx] at hp; exact hi.rootbLive p Ep hp hm
  · intro p Ep hp hm
    by_cases hpx : p = x
    · subst hpx
      simp only [setE, upd_same, Option.some.injEq] at hp
      subst hp
      rcases hout.mode with h | h <;> rw [h] at hm <;> cases hm
    · simp only [setE, upd_ne _ _ hpx] at hp; exact hi.rootbLt p Ep hp hm
  · have hΓ : ∀ r Er, Γ r = some Er → Er.live = true → Er.held = [] → Er.mode.ownSlot = true →
        ∃ Er', setE Γ x E r = some Er' ∧ Er'.live = true ∧ Er'.held = [] ∧ Er'.ty = Er.ty ∧ Er'.mode = Er.mode :=
      fun r Er hEr hl hh _ => ⟨Er, by simp [setE, upd_ne _ _ (hroot r Er hEr), hEr], hl, hh, rfl, rfl⟩
    intro w Ew hw hl hn
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      exact (hout.names hn).transport (fun r Er _ => hΓ r Er) (List.Subset.refl _)
    · simp only [setE, upd_ne _ _ hwx] at hw
      exact (hi.names w Ew hw hl hn).transport (fun r Er _ => hΓ r Er) (List.Subset.refl _)
  · exact hi.fresh.bind hx hfe
  · intro w Ew sl T hw hl hsl hT
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      simp only [Mem.set_st, upd_same, Option.some.injEq] at hsl
      subst hsl; cases hT; exact hout.held
    · simp only [setE, upd_ne _ _ hwx] at hw
      simp only [Mem.set_st, upd_ne _ _ hwx] at hsl
      exact hi.held w Ew sl T hw hl hsl hT
  · intro w sl T hsl hT
    by_cases hwx : w = x
    · subst hwx
      simp only [Mem.set_st, upd_same, Option.some.injEq] at hsl
      subst hsl; cases hT; exact hout.pkgs
    · simp only [Mem.set_st, upd_ne _ _ hwx] at hsl
      exact hi.pkgs w sl T hsl hT
  · -- AGORA-937: the new binding's value is the right-hand side's
    intro w Ew sl T hw hsl hT hfn
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      simp only [Mem.set_st, upd_same, Option.some.injEq] at hsl
      subst hsl; cases hT
      exact fun _ _ _ _ _ hs => hout.noPkg hfn hs
    · simp only [setE, upd_ne _ _ hwx] at hw
      simp only [Mem.set_st, upd_ne _ _ hwx] at hsl
      exact hi.noPkg w Ew sl T hw hsl hT hfn
  · -- A2-drop.2: an armed binding's value, the new one's from the right-hand side
    intro w Ew sl hw hsl
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      simp only [Mem.set_st, upd_same, Option.some.injEq] at hsl
      subst hsl
      intro hd hos T hT
      cases hT
      have hown : E.mode = .own := by
        rcases hout.mode with h | h
        · exact h
        · rw [h] at hos; cases hos
      obtain ⟨_, _, hvs, _⟩ := hout.valOwn hown
      exact ⟨hfl hd, hvs.keep fun dep _ => (rootKeep_ext hext dep.root).vkeep⟩
    · simp only [setE, upd_ne _ _ hwx] at hw
      have hsl0 : m.st w = some sl := by simpa [Mem.set_st, upd_ne _ _ hwx] using hsl
      exact (hi.armed w Ew sl hw hsl0).keep fun _ _ _ dep _ => (rootKeep_ext hext dep.root).vkeep
  · -- A3.1: the new binding's shares are the right-hand side's; the others' as they were
    intro w Ew sl T hw hsl hown hT
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      simp only [Mem.set_st, upd_same, Option.some.injEq] at hsl
      subst hsl
      cases hT
      exact (hout.shares (by rw [← hout.own]; exact hown)).of_blk rfl
    · simp only [setE, upd_ne _ _ hwx] at hw
      have hsl0 : m.st w = some sl := by simpa [Mem.set_st, upd_ne _ _ hwx] using hsl
      exact (hi.shares w Ew sl T hw hsl0 hown hT).of_blk rfl
  · intro k bl hk
    obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k bl hk
    exact ⟨h1, h2.of_blk rfl, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.of_blk rfl⟩, h4⟩
  · -- AGORA-901: what the fresh binding names, the right-hand side named
    have hownE : o = true → E.mode = .own := fun ho => by
      rcases hout.mode with h | h
      · exact h
      · rw [hout.own, h] at ho; cases ho
    have hfresh : o = true → ∀ i ∈ v.ids, (∀ r U, m.st r = some ⟨true, some U⟩ → i ∉ U.ids) ∧ ¬ PayAddr m i :=
      fun ho i hiv => by
        obtain ⟨_, _, _, _, _, hdisj, _, hnp⟩ := hout.valOwn (hownE ho)
        exact ⟨fun r U hU hiU => hdisj r U hU i hiv hiU, hnp i hiv⟩
    refine hi.pkgFree_add hx hfresh (fun i hn => ?_)
    have hst : ∀ r, r ≠ x → (m.set x ⟨o, some v⟩).st r = m.st r := fun r hr => by simp [upd_ne _ _ hr]
    -- the right-hand side's value names something only if it holds memory
    have hint : E.ty ≠ .int := by
      intro ht
      rcases hout.mode with h | h
      · have := (hout.valOwn h).1; rw [ht] at this; simp [Ty.owning] at this
      · have hok := hout.valBor h; rw [ht] at hok
        obtain ⟨k, rfl⟩ := valOK_int.mp hok
        exact PkgNames.none_int hn
    have hvd : ∀ D, D ⊆ E.vdeps → ∀ d ∈ memDeps D, (Γ d.root).isSome := fun D hD d hd => by
      obtain ⟨Er, hEr, _⟩ := hout.wf hint d.root (List.mem_map_of_mem (hD (List.mem_filter.mp hd).1))
      rw [hEr]; rfl
    have hpv : (E.mode = .bor ∨ E.mode = .rootb) → E.path ⊆ E.vdeps := fun hm d hd => by
      have hos : E.mode.ownSlot = false := by rcases hm with h | h <;> rw [h] <;> rfl
      simp [Entry.vdeps, hos, hd]
    have hhv : E.held ⊆ E.vdeps := fun d hd => by simp [Entry.vdeps, hd]
    have hwf := hi.rootb_bound
    have hn0 : PkgNames m Γ E v i := by
      rcases hn with ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, c, r, T, t, d, es, hb, hT, hsn, hvn⟩ | ⟨hm, hc, hv⟩
      · exact Or.inl ⟨hm, hc.of_setE hx hwf (hvd _ (hpv hm)), hv⟩
      · exact Or.inr (Or.inl ⟨hm, hc.of_setE hx hwf (hvd _ fun d hd => by
          rcases List.mem_append.mp hd with h | h
          · exact hpv hm h
          · exact hhv h), hv⟩)
      · refine Or.inr (Or.inr (Or.inl ⟨hm, hc.of_setE hx hwf (hvd _ hhv), c, r, T, t, d, es, hb, ?_, hsn, hvn⟩))
        by_cases hrx : r = x
        · exfalso
          subst hrx
          simp only [Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq] at hT
          have hos : E.mode.ownSlot = false := by rcases hm with h | h <;> rw [h] <;> rfl
          rw [hout.own, hos] at hT; cases hT.1
        · rw [hst r hrx] at hT; exact hT
      · exact Or.inr (Or.inr (Or.inr ⟨hm, hc.of_setE hx hwf (hvd _ hhv), hv⟩))
    have hf0 := hout.pkgFree i hn0
    intro r T hT fs te ms ev cs hP t c d es hN
    by_cases hrx : r = x
    · subst hrx
      simp only [Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq] at hT
      obtain ⟨ho, rfl⟩ := hT
      have hown := hownE ho
      have hos : E.mode.ownSlot = true := by rw [hown]; rfl
      obtain ⟨_, hwv, hvsv, _, _, hdisj, _, hnp⟩ := hout.valOwn hown
      obtain ⟨_, o', l, hvi⟩ := hn0.own hos
      obtain ⟨s', hin⟩ := hwv.viewIn hvi
      obtain ⟨d0, o0, l0, hvv, hvo⟩ := hvsv s' _ hin
      cases hvv
      have hsT := hN.trans ((Sub.pkg (Sub.refl _)).trans hP)
      have hfr : i ∉ v.ids := fun hiv => by
        rcases viewOr_home hi.heap hvo with ⟨r', U, hU, hiU⟩ | hp
        · exact hdisj r' U hU i hiv hiU
        · exact hnp i hiv hp
      exact ⟨fun h1 => hfr (h1 ▸ hsT.ids c (by simp [Val.ids])), fun h2 => hfr (h2 ▸ hsT.ids d (by simp [Val.ids]))⟩
    · rw [hst r hrx] at hT; exact hf0 r T hT fs te ms ev cs hP t c d es hN

/-- AGORA-1158: an empty owned slot reaches no node ... -/
theorem RootNode.of_empty {m : Mem} {y : Var} (hy : m.st y = some ⟨true, Option.none⟩) {n : Val}
    (h : RootNode m y n) : False := by
  rcases h with ⟨T, hT, _⟩ | ⟨v, c', hc, _⟩ | ⟨v, d', o', l', hc, _⟩ | ⟨v, k', q, hc, _⟩ | ⟨v, k', hc, _⟩ <;>
    rw [hy] at * <;> simp at *

/-- ... so no block through shares. -/
theorem ShReach.of_empty {m : Mem} {y : Var} (hy : m.st y = some ⟨true, Option.none⟩) {k : Nat}
    (h : ShReach m y k) : False := by
  induction h with
  | node hn0 _ => exact hn0.of_empty hy
  | pay _ _ _ ih => exact ih

/-- S2a (AGORA-1077, AGORA-1158): **no view is valid through `y` once `y`'s
    owned slot is empty**: an empty owned slot reaches no node
    (`RootNode`), and no payload through shares (`ShReach`). -/
theorem ViewAt.of_empty {m : Mem} {y : Var} {k : Kind} {d o l : Nat} {t : Ty}
    (h : ViewAt m ⟨y, k⟩ d o l t) (hy : m.st y = some ⟨true, Option.none⟩) : False := by
  obtain ⟨c, es, _, hl, _, _⟩ := h
  rcases hl with ⟨n0, hn0, _⟩ | ⟨_, _, _, _, _, _, hr⟩
  · exact hn0.node.of_empty hy
  · exact ShReach.of_empty hy hr

/-- S2a: ... so the views a moved value stores stay valid, its dependencies
    on `y` rooted at `x` (`rootTo`): none of them is through `y`. -/
theorem ViewsOK.rootTo {m : Mem} {τ : Ty} {T : Val} {H : List Dep} {y x : Var} (h : ViewsOK m τ T H)
    (hy : m.st y = some ⟨true, Option.none⟩) : ViewsOK m τ T (A2.rootTo y x H) := by
  intro s w hv
  obtain ⟨d, o, l, rfl, hvo⟩ := h s w hv
  refine ⟨d, o, l, rfl, ?_⟩
  rcases hvo with ⟨dep, hdep, hva⟩ | hs
  · left
    rcases Dep.moveTo_cases y x dep with ⟨he, _⟩ | ⟨he, hr, _⟩
    · exact ⟨dep, he ▸ mem_rootTo_of hdep, hva⟩
    · obtain ⟨r, k⟩ := dep
      simp only at hr; subst hr
      exact (hva.of_empty hy).elim
  · exact Or.inr hs

/-- S2a: **the invariant holds of an owner `x` holding what it holds rooted at
    `y` moved to `x`**, where `y`'s owned slot is empty: its views stay valid
    (`ViewsOK.rootTo`), its names are kept, and what it names is named
    through roots as clean as before (`x` and `y` own their slots). -/
theorem MInv.rootTo {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x y : Var} {E : Entry}
    (hx : Γ x = some E) (hos : E.mode.ownSlot = true) (hy : m.st y = some ⟨true, Option.none⟩)
    (hyo : ∃ Ey, Γ y = some Ey ∧ Ey.mode.ownSlot = true)
    (hyE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ d ∈ E.held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    MInv m (setE Γ x (E.rootTo y x)) := by
  have hrb : E.mode ≠ .rootb := fun h => by rw [h] at hos; cases hos
  obtain ⟨slx, hslx, hokx, hsx⟩ := hi.slotS x E hx (hi.noDyn x E hx)
  have hxm : RootMem m x := by
    refine Or.inl ⟨slx.val, ?_⟩
    rw [hslx]; obtain ⟨so, sv⟩ := slx
    have : so = true := hsx.1.trans hos
    subst this; rfl
  have hΓ : setE Γ x E = Γ := funext fun v => by
    by_cases hvx : v = x
    · subst hvx; simp [setE, hx]
    · simp [setE, upd_ne _ _ hvx]
  have hget : ∀ v Ev, setE Γ x (E.rootTo y x) v = some Ev →
      (v = x ∧ Ev = E.rootTo y x) ∨ (v ≠ x ∧ Γ v = some Ev) := by
    intro v Ev hv
    by_cases hvx : v = x
    · subst hvx; simp only [setE, upd_same, Option.some.injEq] at hv; exact Or.inl ⟨rfl, hv.symm⟩
    · simp only [setE, upd_ne _ _ hvx] at hv; exact Or.inr ⟨hvx, hv⟩
  have hviews : ∀ T, ViewsOK m E.ty T E.held → ViewsOK m E.ty T (E.rootTo y x).held :=
    fun T hv => hv.rootTo hy
  -- what an entry names is named through roots as clean, in the context before
  have hcle : CleanLe (setE Γ x (E.rootTo y x)) Γ := CleanLe.of_entries fun v Ev hv => by
    rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · exact ⟨E, hx, rfl, fun h => absurd h hrb⟩
    · exact ⟨Ev, hv, rfl, fun _ => ⟨rfl, rfl⟩⟩
  have hclean : CleanDeps Γ (E.rootTo y x).held → CleanDeps Γ E.held := by
    intro hc d hd
    obtain ⟨hd1, hd2⟩ := List.mem_filter.mp hd
    rcases Dep.moveTo_cases y x d with ⟨he, _⟩ | ⟨he, hr, hnm⟩
    · exact hc d (List.mem_filter.mpr ⟨he ▸ mem_rootTo_of hd1, hd2⟩)
    · have hm' : (⟨x, d.kind⟩ : Dep) ∈ memDeps (E.rootTo y x).held :=
        List.mem_filter.mpr ⟨he ▸ mem_rootTo_of hd1, by simp [hnm]⟩
      obtain ⟨hsh, _⟩ := hc _ hm'
      refine ⟨Or.inl fun hk => ?_, ?_⟩
      · rcases hsh with hsh | hsh
        · exact hsh hk
        · cases hsh with
          | rootb hp hm _ => rw [hx] at hp; cases hp; exact hrb hm
      · obtain ⟨Ey, hEy, hyos⟩ := hyo
        rw [hr]; exact .own hEy hyos
  refine
    { dom := fun v => ?_
      slot := fun v Ev hv => ?_
      heap := hi.heap
      nvSt := hi.nvSt
      noInout := fun v Ev b hv => ?_
      noRegion := fun v Ev hv => ?_
      noDyn := fun v Ev hv => ?_
      wf := (show CtxWF (setE Γ x E) by rw [hΓ]; exact hi.wf).rootTo hos y
      noSelf := (show NoSelf (setE Γ x E) by rw [hΓ]; exact hi.noSelf).rootTo hos y hyE
      rootbLive := fun p Ep hp hm => ?_
      rootbLt := fun p Ep hp hm => ?_
      names := (show NameWF (setE Γ x E) by rw [hΓ]; exact hi.names).rootTo y
      fresh := (show FreshOK (setE Γ x E) by rw [hΓ]; exact hi.fresh).rootTo y
      held := fun v Ev sl T hv hl hsl hT => ?_
      pkgs := hi.pkgs
      noPkg := fun v Ev sl T hv hsl hT => ?_
      armed := fun v Ev sl hv hsl => ?_
      shares := fun v Ev sl T hv hsl hown hT => ?_
      blocks := hi.blocks
      pkgFree := fun v Ev o w hv hl hs i hn => ?_
      selfOwn := fun v Ev T hv hT ho => ?_ }
  · by_cases hvx : v = x
    · subst hvx; rw [← hi.dom v]; simp [setE, hx]
    · simp only [setE, upd_ne _ _ hvx]; exact hi.dom v
  · rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · refine ⟨slx, hslx, hokx, SlotOK0.slotOK ⟨hsx.1, fun ho => ?_, fun ho => absurd hos (by simp only [Entry.rootTo_mode] at ho; rw [ho]; simp)⟩⟩
      obtain ⟨h1, h2, h3⟩ := hsx.2.1 ho
      exact ⟨h1, h2, fun hl => by obtain ⟨T, hT, hv⟩ := h3 hl; exact ⟨T, hT, hviews T hv⟩⟩
    · exact hi.slot v Ev hv
  · rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · exact hi.noInout v E b hx
    · exact hi.noInout v Ev b hv
  · rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · exact hi.noRegion v E hx
    · exact hi.noRegion v Ev hv
  · rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · exact hi.noDyn v E hx
    · exact hi.noDyn v Ev hv
  · rcases hget p Ep hp with ⟨rfl, rfl⟩ | ⟨_, hp⟩
    · exact hi.rootbLive p E hx hm
    · exact hi.rootbLive p Ep hp hm
  · rcases hget p Ep hp with ⟨rfl, rfl⟩ | ⟨_, hp⟩
    · exact absurd hm hrb
    · exact hi.rootbLt p Ep hp hm
  · rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · intro c hc
      exact (rootTo_name_iff rfl).mpr (hi.held v E sl T hx hl hsl hT c hc)
    · exact hi.held v Ev sl T hv hl hsl hT
  · rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · exact hi.noPkg v E sl T hx hsl hT
    · exact hi.noPkg v Ev sl T hv hsl hT
  · rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · intro hd ho T hT
      obtain ⟨h1, h2⟩ := hi.armed v E sl hx hsl hd ho T hT
      exact ⟨h1, hviews T h2⟩
    · exact hi.armed v Ev sl hv hsl
  · rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · exact hi.shares v E sl T hx hsl hown hT
    · exact hi.shares v Ev sl T hv hsl hown hT
  · have hn0 := hn.mono hcle
    rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · refine hi.pkgFree v E o w hx hl hs i ?_
      rcases hn0 with ⟨hm, _⟩ | ⟨hm, _⟩ | ⟨hm, _⟩ | ⟨hm, hc, hw⟩
      · exfalso; rcases hm with hm | hm <;> rw [Entry.rootTo_mode] at hm <;> rw [hm] at hos <;> cases hos
      · exfalso; rcases hm with hm | hm <;> rw [Entry.rootTo_mode] at hm <;> rw [hm] at hos <;> cases hos
      · exfalso; rcases hm with hm | hm <;> rw [Entry.rootTo_mode] at hm <;> rw [hm] at hos <;> cases hos
      · exact Or.inr (Or.inr (Or.inr ⟨hm, hclean hc, hw⟩))
    · exact hi.pkgFree v Ev o w hv hl hs i hn0
  · -- AGORA-1179: a view of `x`'s own tree held is one held before, `y`'s
    -- slot being empty
    rcases hget v Ev hv with ⟨rfl, rfl⟩ | ⟨_, hv⟩
    · refine hi.selfOwn v E T hx hT ?_
      rcases ho with ⟨hl, hof⟩ | hdb
      · refine Or.inl ⟨hl, fun d hd hk hr => ?_⟩
        rcases Dep.moveTo_cases y v d with ⟨he, _⟩ | ⟨_, hry, _⟩
        · exact hof _ (he ▸ mem_rootTo_of hd) hk hr
        · rw [hr] at hry; subst hry; rw [hy] at hT; cases hT
      · exact Or.inr hdb
    · exact hi.selfOwn v Ev T hv hT ho

/-- S2a: an owner moved out of `y` (a right-hand side `.var y` typed as an
    owner; S2b: or a payload taken out of `y`, `.takel y`, `.taker y`) leaves
    `y`'s owned slot empty, `y` bound in an owned slot. -/
theorem RhsT.moveSlot {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {y : Var} {E : Entry} {v : Val}
    {o : Bool} (hi : MInv m Γ) (hr : RhsT Γ F r E Γ1) (he : EvalR m r (.ok v o m1)) (hry : r.movesFrom = some y)
    (hmo : E.mode = .own) :
    m1.st y = some ⟨true, Option.none⟩ ∧ ∃ Ey, Γ1 y = some Ey ∧ Ey.mode.ownSlot = true := by
  cases r <;> simp only [Rhs.movesFrom, Option.some.injEq, reduceCtorEq] at hry
  rotate_left
  · subst hry
    cases hr with
    | @takel _ Ey _ _ _ hl hmo' =>
      cases he with
      | takel _ => exact ⟨by simp, { Ey with live := false, dtor := false }, by simp [setE],
          show Ey.mode.ownSlot = true by rw [hmo']; rfl⟩
  · subst hry
    cases hr with
    | @taker _ Ey _ _ _ hl hmo' =>
      cases he with
      | taker _ => exact ⟨by simp, { Ey with live := false, dtor := false }, by simp [setE],
          show Ey.mode.ownSlot = true by rw [hmo']; rfl⟩
  · subst hry
    cases hr with
    | @fold _ Ey _ hy hl hcan _ _ _ _ _ _ =>
      cases he with
      | fold _ => exact ⟨by simp, { Ey with live := false, dtor := false }, by simp [setE], hcan.ownSlot⟩
  subst hry
  cases hr with
  | @moveOwn _ Ey hy hl hcan _ _ _ =>
    cases he with
    | moveOwn _ => exact ⟨by simp, { Ey with live := false, dtor := false }, by simp [setE], hcan.ownSlot⟩
    | copy hv =>
      obtain ⟨T, hT, _⟩ := hi.own_val hy hl hcan.ownSlot
      rw [hT] at hv; cases hv
  | @moveUp _ Ey _ _ _ hy hl hm' _ _ _ _ _ =>
    cases he with
    | moveOwn _ => exact ⟨by simp, { Ey with live := false, dtor := false }, by simp [setE],
        show Ey.mode.ownSlot = true by rw [hm']; rfl⟩
    | copy hv =>
      obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [hm']; rfl)
      rw [hT] at hv; cases hv
  | copyRoot => cases hmo
  | copyBor _ _ hm' => simp only at hmo; rw [hm'] at hmo; cases hmo
  | copyUp _ _ hm' => simp only at hmo; rw [hm'] at hmo; cases hmo

theorem setE_setE_same (Γ : Ctx) (x : Var) (A B : Entry) : setE (setE Γ x A) x B = setE Γ x B :=
  funext fun w => by
    by_cases hwx : w = x
    · subst hwx; simp [setE]
    · simp [setE, upd_ne _ _ hwx]

/-- S2b (AGORA-1077): **an owner `x` holding a value moved out of `y`, whose
    owned slot is empty, may hold what it held rooted at `y` as rooted at
    itself** (`(Rhs.var y).bindE`; anything not an owner as it is). -/
theorem MInv.bindEvar {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x y : Var} {E : Entry} (hx : Γ x = some E)
    (hy : m.st y = some ⟨true, Option.none⟩) (hyo : ∃ Ey, Γ y = some Ey ∧ Ey.mode.ownSlot = true)
    (hyE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ d ∈ E.held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    MInv m (setE Γ x ((Rhs.var y).bindE x E)) := by
  by_cases hmo : E.mode = .own
  · rw [Rhs.bindE_var_own hmo]; exact hi.rootTo hx (by rw [hmo]; rfl) hy hyo hyE
  · rw [Rhs.bindE_var_not hmo]
    have hΓ : setE Γ x E = Γ := funext fun v => by
      by_cases hvx : v = x
      · subst hvx; simp [setE, hx]
      · simp [setE, upd_ne _ _ hvx]
    rw [hΓ]; exact hi

/-- S2b (AGORA-1077): **a container that took an element moved out of `y`,
    whose owned slot the move emptied, may hold what it held rooted at `y`
    as rooted at itself** (`pushE`). -/
theorem MInv.pushE {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x y : Var} {Ey E : Entry} (hx : Γ x = some E)
    (hos : E.mode.ownSlot = true)
    (hy : Ey.ty.owning = true → m.st y = some ⟨true, Option.none⟩ ∧ ∃ Ey', Γ y = some Ey' ∧ Ey'.mode.ownSlot = true)
    (hyE : Ey.ty.owning = true → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ d ∈ E.held,
      d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    MInv m (setE Γ x (pushE y x Ey E)) := by
  rcases pushE_cases y x Ey E with he | ⟨ho, _, he⟩ <;> rw [he]
  · have hΓ : setE Γ x E = Γ := funext fun v => by
      by_cases hvx : v = x
      · subst hvx; simp [setE, hx]
      · simp [setE, upd_ne _ _ hvx]
    rw [hΓ]; exact hi
  · obtain ⟨h1, h2⟩ := hy ho
    exact hi.rootTo hx hos h1 h2 (hyE ho)

/-- AGORA-1077: what the owner of a push holds, and what a moved element
    held, is rooted at no binding the move emptied: a move ends every
    borrow of its value (`.replace`), and the value held nothing rooted at
    itself (`NoSelf`). -/
theorem PushArg.noRootY {Γ Γ1 : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty} {D : List Dep}
    (hw : NoSelfDep Γ) (hy : Γ y = some Ey) (hl : Ey.live = true) (hty : Ey.ty = t)
    (hpa : PushArg Γ F y Ey t D Γ1) (ho : t.owning = true) {x : Var} {Ex1 : Entry} (hx1 : Γ1 x = some Ex1)
    (hxy : x ≠ y) (hl1 : Ex1.live = true) (hn1 : Ex1.ty ≠ .int ∨ Ex1.mode = .rootb) :
    ∀ d ∈ Ex1.held ++ D, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y := by
  cases hpa with
  | move _ _ _ _ _ _ =>
    intro d hd hnm hko he
    simp only [setE, upd_ne _ _ hxy, A2.kill] at hx1
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hx1
    rcases List.mem_append.mp hd with hd | hd
    · rw [killE_held] at hd
      have hk := (killE_live_dep hl1 (by rwa [killE_ty, killE_mode] at hn1)).2 d
        (List.mem_append_right _ hd) he
      cases hkd : d.kind <;> simp_all [Eff.kills, Kind.isName]
    · exact hw _ _ hy hl (Or.inl (by rw [hty]; intro h; rw [h] at ho; cases ho)) d
        (List.mem_append_right _ hd) hnm hko he
  | int => cases ho
  | slice => cases ho

/-- S2b: an element of a type that owns memory is pushed by a move: the
    take empties `y`'s owned slot, `y` stays bound in an owned slot. -/
theorem PushArg.moveSlot {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty}
    {D : List Dep} {v : Val} (hi : MInv m Γ) (hy : Γ y = some Ey) (hl : Ey.live = true)
    (hpa : PushArg Γ F y Ey t D Γ1) (htk : TakeVal m y v m1) (ho : t.owning = true) :
    m1.st y = some ⟨true, Option.none⟩ ∧ ∃ Ey', Γ1 y = some Ey' ∧ Ey'.mode.ownSlot = true := by
  cases hpa with
  | move _ hm _ _ _ =>
    cases htk with
    | own _ => exact ⟨by simp, { Ey with live := false, dtor := false }, by simp [setE], by
        show Ey.mode.ownSlot = true; rw [hm]; rfl⟩
    | bor hv _ =>
      obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [hm]; rfl)
      rw [hT] at hv; cases hv
  | int => cases ho
  | slice => cases ho

/-- S2a: **binding a right-hand side's value as `letv` binds it**
    (`Rhs.bindE`): an owner moved out of `y`, whose slot the move emptied,
    holds what was rooted at `y` as rooted at `x`. -/
theorem MInv.bindE {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} {v : Val} {o : Bool}
    (hi : MInv m Γ) (hr : RhsT Γ F r E Γ1) (he : EvalR m r (.ok v o m1)) {x : Var} (hx1 : Γ1 x = none)
    (hm : MInv (m1.set x ⟨o, some v⟩) (setE Γ1 x E)) :
    MInv (m1.set x ⟨o, some v⟩) (setE Γ1 x (r.bindE x E)) := by
  rcases r.bindE_cases x E with hb | ⟨y, hry, hmo, hb⟩
  · rw [hb]; exact hm
  rw [hb]
  -- the value moved out of `y`, whose owned slot is now empty
  obtain ⟨hyst, Ey, hEy, hyos⟩ := hr.moveSlot hi he hry hmo
  have hyx : y ≠ x := fun h => by rw [h, hx1] at hEy; cases hEy
  have h2 := hm.rootTo (x := x) (y := y) (E := E) (by simp [setE]) (by rw [hmo]; rfl)
    (by simp [Mem.set, upd_ne _ _ hyx]; exact hyst) ⟨Ey, by simp [setE, upd_ne _ _ hyx, hEy], hyos⟩
    (hr.noRootFrom hi.noSelf.noSelfDep hry)
  rwa [setE_setE_same] at h2

theorem hanch_of {Γ Γ1 : Ctx} {F : List Var}
    (hanch : RootbAnch Γ F)
    (hcm : ∀ x E1, Γ1 x = some E1 → ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode ∧ E1.ty = E0.ty)
    (hrb : ∀ p Ep, Γ p = some Ep → Ep.mode = .rootb → Γ1 p = some Ep) :
    RootbAnch Γ1 F := by
  intro p E hp hm
  obtain ⟨E0, h0, hm0, _⟩ := hcm p E hp
  have h1 := hrb p E0 h0 (hm0 ▸ hm)
  rw [hp] at h1
  cases h1
  exact hanch p _ h0 hm

/-- Releasing the tree a slot held (a drop, `vec_free`) and putting `ov` in
    its place. -/
theorem HeapOK.release {m : Mem} (hh : HeapOK m) {x : Var} {sl : Slot} (hx : m.st x = some sl)
    {a' : Nat → Bool} (hd : DropSlot m.alloc sl a') (ov : Slot)
    (hput : ov.own = true → ∀ T, ov.val = some T →
      T.ids.Nodup ∧ (∀ i ∈ T.ids, m.alloc i = true ∧ i < m.nid) ∧
      (∀ o U, OwnedAt m o U → ∀ i ∈ T.ids, i ∉ U.ids) ∧ (∀ i ∈ T.ids, ¬ PayAddr m i)) :
    HeapOK ({ m with alloc := a' }.set x ov) := by
  -- the addresses the drop changed are those of the tree it released
  have hfr : ∀ i, (∀ T, sl = ⟨true, some T⟩ → i ∉ T.ids) → a' i = m.alloc i := by
    intro i hi
    cases hd with
    | owned hf => exact hf.other (hi _ rfl)
    | moved => rfl
    | borrowed => rfl
  have hown : ∀ o U, OwnedAt ({ m with alloc := a' }.set x ov) o U →
      (o = x ∧ ov = ⟨true, some U⟩) ∨ (o ≠ x ∧ OwnedAt m o U) := fun o U h => ownedAt_set.mp h
  have hsep : ∀ o U, o ≠ x → OwnedAt m o U → ∀ i ∈ U.ids, a' i = m.alloc i := by
    intro o U hox hU i hi
    refine hfr i fun T hT => ?_
    subst hT
    exact fun h => hh.disj o x U T hox hU hx i hi h
  refine ⟨fun o U hU => ?_, fun o1 o2 U1 U2 hne h1 h2 => ?_, fun o U hU => ?_,
    hh.blk.frame rfl (Nat.le_refl _) (fun i hi => hfr i fun T hT => by
        subst hT; obtain ⟨k, bl, hk, hik⟩ := hi
        exact fun hiT => ((hh.blk k bl hk).2.2 i hik).2.2.1 x T hx hiT)
      (fun o U hU i hi => by
        rcases hown o U hU with ⟨_, rfl⟩ | ⟨_, h⟩
        · exact (hput rfl U rfl).2.2.2 i hi
        · exact hh.notPay h hi), hh.views⟩
  · rcases hown o U hU with ⟨_, rfl⟩ | ⟨_, h⟩
    · exact (hput rfl U rfl).1
    · exact hh.nodup o U h
  · rcases hown o1 U1 h1 with ⟨rfl, rfl⟩ | ⟨ho1, h1'⟩ <;> rcases hown o2 U2 h2 with ⟨rfl, h2e⟩ | ⟨ho2, h2'⟩
    · exact absurd rfl hne
    · exact (hput rfl U1 rfl).2.2.1 o2 U2 h2'
    · cases h2e; exact fun i hi hi' => (hput rfl U2 rfl).2.2.1 o1 U1 h1' i hi' hi
    · exact hh.disj o1 o2 U1 U2 hne h1' h2'
  · intro i hi
    rcases hown o U hU with ⟨rfl, rfl⟩ | ⟨ho, h⟩
    · obtain ⟨_, hal, hdis, _⟩ := hput rfl U rfl
      refine ⟨?_, (hal i hi).2⟩
      show a' i = true
      rw [hfr i fun T hT => ?_]
      · exact (hal i hi).1
      · subst hT; exact hdis o T hx i hi
    · obtain ⟨ha, hlt⟩ := hh.alloc o U h i hi
      exact ⟨by show a' i = true; rw [hsep o U ho h i hi]; exact ha, hlt⟩

theorem keep_notx {m m' : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {x : Var} (hxF : x ∉ F) (hst : ∀ o, o ≠ x → m'.st o = m.st o) {dep : Dep}
    (hr : ∃ Er, Γ dep.root = some Er ∧ Er.mode.isRoot = true) (hne : dep.root ≠ x)
    (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) :
    VKeep m m' dep ∧ HKeep m m' dep := by
  obtain ⟨Er, hEr, hroot⟩ := hr
  have hk := rootKeep_frame hi hanch (fun o ho => hst o (fun h => hxF (h ▸ ho))) hEr hroot (hst _ hne) hb
  exact ⟨hk.vkeep hb, hk.hkeep⟩

/-- AGORA-937 (3d, route F): `keep_notx` where `x` may be frozen, no
    borrowed parameter's memory lying in its tree. -/
theorem keep_notx_ne {m m' : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F) {x : Var}
    (hxa : ∀ p E, Γ p = some E → E.mode = .rootb →
      (∀ d ∈ E.path, d.root = x → d.kind.bound ≠ .none) ∧
      ((∀ t, E.ty ≠ .vec t) → ∀ d ∈ E.held, d.root = x → d.kind.bound ≠ .none))
    (hst : ∀ o, o ≠ x → m'.st o = m.st o) {dep : Dep}
    (hr : ∃ Er, Γ dep.root = some Er ∧ Er.mode.isRoot = true) (hne : dep.root ≠ x)
    (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) :
    VKeep m m' dep ∧ HKeep m m' dep := by
  obtain ⟨Er, hEr, hroot⟩ := hr
  have hk := rootKeep_frame_ne hi hanch hxa (fun o _ hox => hst o hox) hEr hroot (hst _ hne) hb
  exact ⟨hk.vkeep hb, hk.hkeep⟩

theorem vdeps_mode {E : Entry} {md : Mode} (h : md.ownSlot = E.mode.ownSlot) :
    ({ E with mode := md } : Entry).vdeps = E.vdeps := by
  simp [Entry.vdeps, h]

/-- The pushed element: valid where it is going, and not part of any tree
    an owner still has. -/
structure PushedN (m1 : Mem) (Γ1 : Ctx) (t : Ty) (v : Val) (D N : List Dep) : Prop where
  wf   : WFv t v
  vs   : ViewsOK m1 t v D
  nd   : v.ids.Nodup
  al   : ∀ i ∈ v.ids, m1.alloc i = true ∧ i < m1.nid
  dis  : ∀ o U, OwnedAt m1 o U → ∀ i ∈ v.ids, i ∉ U.ids
  root : ∀ r ∈ roots D, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true
  sf   : SelfFree v
  /-- What it captures by name is held in `N` (`D` itself, but for a value
      stored through a borrow, AGORA-901: there `D` is what it depends on in
      memory, and what it captures by name the owners hold already). -/
  nin  : NamesIn v N
  pk   : PkgsOK v
  nok  : DepsNamed Γ1 D
  /-- A3.1: its shares name live blocks. -/
  sh   : SharesOK m1 t v
  /-- A3.1: no block's payload holds its addresses. -/
  np   : ∀ i ∈ v.ids, ¬ PayAddr m1 i
  /-- AGORA-901: what its views read, through clean roots only, no package
      holds. -/
  pf   : CleanDeps Γ1 D → ∀ i o l, Sub (.view i o l) v → PkgFreeId m1 i

/-- The pushed element, what it captures by name held in what it depends on. -/
abbrev Pushed (m1 : Mem) (Γ1 : Ctx) (t : Ty) (v : Val) (D : List Dep) : Prop := PushedN m1 Γ1 t v D D

/-- What an element of a type that holds no views holds is nothing. -/
theorem Pushed.ownHeld {m1 : Mem} {Γ1 : Ctx} {t : Ty} {v : Val} {D : List Dep} (h : Pushed m1 Γ1 t v D) :
    Pushed m1 Γ1 t v (ownHeld true t D) :=
  ⟨h.wf, h.vs.ownHeld true, h.nd, h.al, h.dis, fun r hr => h.root r (ownHeld_roots hr), h.sf,
    h.nin.ownHeld h.wf true, h.pk, fun d hd => h.nok d (ownHeld_sub _ _ _ hd), h.sh, h.np,
    fun hc i o l hv => by
      cases hhv : t.holdsView
      · exact absurd hv (h.wf.noView hhv)
      · rw [ownHeld_views true hhv] at hc; exact h.pf hc i o l hv⟩

/-- Taking the value `vec_push` stores: an element `Vec` moves out of its
    binding, anything else is copied. -/
theorem push_take {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {y : Var} {Ey : Entry} {t : Ty} {D : List Dep} (hy : Γ y = some Ey) (hl : Ey.live = true)
    (hty : Ey.ty = t) (hno : y ∉ F → NoHeld Γ y) (hpa : PushArg Γ F y Ey t D Γ1) {v : Val} (htk : TakeVal m y v m1) :
    RhsPost m m1 Γ Γ1 F ∧ Pushed m1 Γ1 t v D := by
  cases hpa with
  | move ho hm hyF hpin hds hof =>
    cases htk with
    | own hv =>
      obtain ⟨post, out⟩ := rhs_move hi hanch hy hl hm hyF hpin (HeldSpared.of_none (hno hyF) _ _) hv hds hof
      obtain ⟨_, hwf, hvs, hnd, hal, hdis, hsf, hnp⟩ := out.valOwn rfl
      have hnint : Ey.ty ≠ .int := fun h => by rw [hty] at h; rw [h] at ho; cases ho
      refine ⟨post, PushedN.mk (hty ▸ hwf) (hty ▸ hvs) hnd hal hdis (fun r hr => ?_) hsf out.held out.pkgs
        (by have := out.names (Or.inl hnint); simpa [NameOK, Entry.vdeps, Mode.ownSlot] using this)
        (hty ▸ out.shares rfl) hnp
        (fun hc i o l hv => out.pkgFree i (Or.inr (Or.inr (Or.inr ⟨rfl, hc, o, l, hv⟩))))⟩
      exact out.wf hnint r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
    | bor hv =>
      obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [hm]; rfl)
      rw [hT] at hv; cases hv
  | int =>
    have hnown : Ey.mode.ownSlot = false := by
      cases h : Ey.mode.ownSlot with
      | false => rfl
      | true =>
        obtain ⟨_, _, _, _, hown, _⟩ := hi.slotS y Ey hy (hi.noDyn y Ey hy)
        obtain ⟨ht', _⟩ := hown h
        rw [hty] at ht'; cases ht'
    obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl hnown (hi.noDyn _ _ hy)
    cases htk with
    | own hv => rw [hw] at hv; cases hv
    | bor hv =>
      rw [hw] at hv; cases hv
      rw [hty] at hok
      obtain ⟨n, rfl⟩ := valOK_int.mp hok
      exact ⟨RhsPost.same hi, PushedN.mk WFv.int (fun _ _ h => (by cases h)) (by simp) (by simp)
        (by simp) (by simp [roots]) (selfFree_int n) (NamesIn.nil _ rfl)
        (PkgsOK.leaf (fun _ h => by cases h) (fun _ _ _ _ _ h => by cases h)) (DepsNamed.nil _)
        (SharesOK.of_noArc rfl) (fun _ h => (by simp at h)) (fun _ _ _ _ h => by cases h)⟩
  | slice hm =>
    rename_i s
    have hnown : Ey.mode.ownSlot = false := by rcases hm with h | h <;> rw [h] <;> rfl
    obtain ⟨w, hw, _⟩ := hi.bor_val hy hl hnown (hi.noDyn _ _ hy)
    cases htk with
    | own hv => rw [hw] at hv; cases hv
    | bor hv =>
      have hok : ValOK m (.slice s) v (derive y Ey .self) Ey.held := by
        rcases hm with h | h
        · have hder : derive y Ey .self = Ey.path := by
            unfold derive
            simp only [h, Mode.isRoot, Bool.false_eq_true, ↓reduceIte]
            conv => rhs; rw [← List.map_id Ey.path]
            congr; funext dep; cases dep with | mk r k => cases k <;> rfl
          rw [hder, ← hty]; exact (out_copyBor hi hy hl h hv).valBor h
        · rw [← hty]
          exact (out_borrowWhole hi hy hl (Or.inl hnown) (Or.inl hv) (Or.inl h)).valBor rfl
      obtain ⟨d, o, l, rfl, hvo⟩ := valOK_slice.mp hok
      have hnint : Ey.ty ≠ .int := by rw [hty]; simp
      have hN := hi.names y Ey hy hl (Or.inl hnint)
      refine ⟨RhsPost.same hi, PushedN.mk WFv.view (fun s' v' hin => ?_) (by simp) (by simp)
        (by simp) ?_ (selfFree_view d o l) (NamesIn.nil _ rfl)
        (PkgsOK.leaf (fun _ h => by cases h) (fun _ _ _ _ _ h => by cases h))
        ((derive_named hN rfl).append hN.held) (fun _ _ _ h => by cases h) (fun _ h => (by simp at h))
        (fun hc i o' l' hv' => ?_)⟩
      · cases hin
        exact ⟨d, o, l, rfl, hvo.imp_left fun ⟨⟨dep, hd, ha⟩, _⟩ => ⟨dep, List.mem_append_left _ hd, ha⟩⟩
      · exact wf_append (wf_derive hi hy hl hnint _) (wf_held hi hy hl hnint)
      · cases hv'
        have hos := hi.bor_mode hy hv
        exact hi.pkgFree y Ey false _ hy (Or.inl hl) hv d (PkgNames.view hos (derive_clean_path hy hos rfl hc.left) d o l)

/-- A3.1, `arc_new`: the tree taken from `y`, of a type that holds no view
    and no closure, moves into a fresh block, whose key no share names yet:
    its addresses leave the owned trees (`y`'s slot is empty) and become the
    block's payload, which owns them (`BlkOwn`: they were in no other owned
    tree and no payload, `Pushed`); every slot is as it was. -/
theorem rhs_arcNewG {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {t : Ty} {v : Val}
    (post : RhsPost m m1 Γ Γ1 F) (hwf : WFv t v) (hnd : v.ids.Nodup)
    (hal : ∀ i ∈ v.ids, m1.alloc i = true ∧ i < m1.nid)
    (hdis : ∀ o U, OwnedAt m1 o U → ∀ i ∈ v.ids, i ∉ U.ids) (hnp : ∀ i ∈ v.ids, ¬ PayAddr m1 i)
    (hsh : SharesOK m1 t v) (hpv : t.PayViews)
    -- (AGORA-1179: what the payload views, while the blocks are kept)
    (hvk : ∀ B, BlkLe m1.blk B → Blk.ViewsOK B ⟨t, .arc, some v⟩)
    (hnc : t.hasCell = false) (hvd : t.dtorFree = true ∨ t.dnest = true) (hng : t.hasGuard = false)
    (htok : t.ok = true) (hfr : m1.blk m1.nid = none) (hfl : t.viewsFlat = true) :
    RhsPost m { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .arc, some v⟩) } Γ Γ1 F ∧
    RhsOut { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .arc, some v⟩) } Γ1
      ⟨.arc t, .own, true, [], [], false, false, false, false⟩ (.arc m1.nid v) true := by
  let m2 : Mem := { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .arc, some v⟩) }
  have hb : BlkLe m1.blk m2.blk := by
    refine BlkLe.of_le fun k bl hk => ?_
    have hne : k ≠ m1.nid := fun h => by rw [h, hfr] at hk; cases hk
    show upd m1.blk m1.nid _ k = some bl
    rw [upd_ne _ _ hne]; exact hk
  have hnew : m2.blk m1.nid = some ⟨t, .arc, some v⟩ := by simp [m2]
  have hcases : ∀ k bl, m2.blk k = some bl →
      (k = m1.nid ∧ bl = ⟨t, .arc, some v⟩) ∨ (k ≠ m1.nid ∧ m1.blk k = some bl) := by
    intro k bl hk
    by_cases hkn : k = m1.nid
    · subst hkn; rw [hnew] at hk; cases hk; exact Or.inl ⟨rfl, rfl⟩
    · refine Or.inr ⟨hkn, ?_⟩
      have : m2.blk k = m1.blk k := by simp [m2, upd_ne _ _ hkn]
      rw [← this]; exact hk
  -- the new block owns the tree moved in: it was in no owned tree and in no payload
  have hbo : BlkOwn m2 := by
    intro k bl hk
    rcases hcases k bl hk with ⟨rfl, rfl⟩ | ⟨hkn, h⟩
    · refine ⟨Nat.lt_succ_self _, hnd, fun i hi => ⟨(hal i hi).1, Nat.lt_succ_of_lt (hal i hi).2,
        fun x T hT => hdis x T hT i hi, fun k' bl' hk' hk'' => ?_⟩⟩
      rcases hcases k' bl' hk'' with ⟨rfl, _⟩ | ⟨_, h'⟩
      · exact absurd rfl hk'
      · exact fun hi' => hnp i hi ⟨k', bl', h', hi'⟩
    · obtain ⟨hkey, hnd, hall⟩ := post.inv.heap.blk k bl h
      refine ⟨Nat.lt_succ_of_lt hkey, hnd, fun i hi => ?_⟩
      obtain ⟨ha, hlt, hsl, hoth⟩ := hall i hi
      refine ⟨ha, Nat.lt_succ_of_lt hlt, hsl, fun k' bl' hk' hk'' => ?_⟩
      rcases hcases k' bl' hk'' with ⟨rfl, rfl⟩ | ⟨_, h'⟩
      · exact fun hi' => hnp i hi' ⟨k, bl, h, hi⟩
      · exact hoth k' bl' hk' h'
  have hheap : HeapOK m2 := HeapOK.mono post.inv.heap rfl (fun _ h => h) (Nat.le_succ _) hbo (post.inv.heap.views.fresh hfr (by simp))
  have hB : BlocksIn m2 := fun k bl hk => by
    rcases hcases k bl hk with ⟨rfl, rfl⟩ | ⟨_, h⟩
    · refine ⟨htok, hvk _ hb, fun p hp => ?_, Or.inr hnc, arcDtorOK hvd hpv.1, hng⟩
      obtain rfl : v = p := Option.some.inj hp
      exact ⟨hwf, hsh.grow hb⟩
    · obtain ⟨h1, h2, h3, h4⟩ := post.inv.blocks k bl h
      exact ⟨h1, h2.blkLe hb, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.grow hb⟩, h4⟩
  refine ⟨⟨post.inv.grow rfl hheap (Nat.le_refl _) hb hB, post.nv, Nat.le_trans post.nid (Nat.le_succ _),
    post.dom, post.frz, post.rootb, post.cdom, post.cmode, post.dkeep, post.blk.trans hb⟩, ?_⟩
  exact out_share htok hvd hng hpv hfl hwf (ArcBlk.of_arc (Ty.isGuard_of_hasGuard hng) hnew)

theorem rhs_arcNew {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {t : Ty} {v : Val} {D : List Dep}
    (post : RhsPost m m1 Γ Γ1 F) (pu : Pushed m1 Γ1 t v D) (hpl : t.holdsView = false ∧ t.hasFn = false)
    (hnc : t.hasCell = false) (hvd : t.dtorFree = true ∨ t.dnest = true) (hng : t.hasGuard = false)
    (htok : t.ok = true) (hfr : m1.blk m1.nid = none) :
    RhsPost m { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .arc, some v⟩) } Γ Γ1 F ∧
    RhsOut { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .arc, some v⟩) } Γ1
      ⟨.arc t, .own, true, [], [], false, false, false, false⟩ (.arc m1.nid v) true :=
  rhs_arcNewG post pu.wf pu.nd pu.al pu.dis pu.np pu.sh (.of_noView hpl.1) (fun _ _ => Or.inl hpl.1)
    hnc hvd hng htok hfr (Ty.viewsFlat_of_noView hpl.1)

/-- AGORA-1179, `arc_new` of an owner whose tree views itself (`ArcSelf`):
    the tree moves into the block as `rhs_arcNew` moves it. What it views it
    views through `⟨y, .own⟩`, so a node of itself, or a static literal's
    text: the payload views only itself (`PaySelf`). -/
theorem rhs_arcNewS {m m1 : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    {y : Var} {Ey : Entry} {t : Ty} {v : Val} (hy : Γ y = some Ey) (hl : Ey.live = true) (hty : Ey.ty = t)
    (hm : Ey.mode = .own) (hyF : y ∉ F) (hmn : NoPin Γ y) (hhs : HeldSpared Γ .replace false y)
    (hds : DtorSafe Γ .replace false y) (hdf : t.dtorFree = true) (hfn : t.hasFn = false)
    (hnc : t.hasCell = false) (hng : t.hasGuard = false) (hna : t.hasArc = false) (has : ArcSelf y Ey)
    (hv : m.st y = some ⟨true, some v⟩) (hm1 : m.set y ⟨true, none⟩ = m1) (hfr : m1.blk m1.nid = none) :
    RhsPost m { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .arc, some v⟩) } Γ
        (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) F ∧
    RhsOut { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .arc, some v⟩) }
      (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false })
      ⟨.arc t, .own, true, [], [], false, false, false, false⟩ (.arc m1.nid v) true := by
  subst hm1
  have hos : Ey.mode.ownSlot = true := by rw [hm]; rfl
  have post := rhs_move_post hi hanch hy hl hos hyF hmn hhs hv hds
  obtain ⟨T, hT, hwT, hvsT⟩ := hi.own_val hy hl hos
  rw [hT] at hv; cases hv
  -- (AGORA-1408: an owner's type is flat: no slice owns)
  have hfl : t.viewsFlat = true := by
    refine Ty.ok_viewsFlat (hty ▸ hi.tyok hy) (fun s hs => ?_)
    obtain ⟨sl, hsl, _, hso, hown, _⟩ := hi.slotS y Ey hy (hi.noDyn y Ey hy)
    rw [hT] at hsl; cases hsl
    have := (hown hso.symm).1; rw [hty, hs] at this; simp [Ty.owning] at this
  subst hty
  refine rhs_arcNewG post hwT (hi.heap.nodup y v hT) (fun i hi' => hi.heap.alloc y v hT i hi') ?_
    (fun i hi' => hi.heap.notPay hT hi') ((hi.shares y Ey _ v hy hT rfl rfl).of_blk rfl) ⟨hfn, Or.inr hdf⟩ ?_
    hnc (Or.inl hdf) hng (hi.tyok hy) hfr hfl
  · intro x U hU i hi' hiU
    rcases ownedAt_set.mp hU with ⟨_, h⟩ | ⟨hxy, h⟩
    · cases h
    · exact hi.heap.disj y x v U (Ne.symm hxy) hT h i hi' hiU
  · intro B hb
    refine Or.inr ⟨rfl, hfn, hdf, fun p hp => ?_⟩
    cases hp
    intro s w hin
    obtain ⟨d, o, l, rfl, hvw⟩ := hvsT s w hin
    refine ⟨d, o, l, rfl, ?_⟩
    rcases hvw with ⟨dep, hdep, c, es, hks, hland, hlen, hwv⟩ | hsv
    · rcases has.2.2 dep hdep with hnm | rfl
      · rw [Landed.notName hland] at hnm; cases hnm
      · refine Or.inl ⟨c, es, ?_, hlen, hwv⟩
        rcases hland with ⟨n0, hrn, hld⟩ | ⟨_, _, hin'⟩
        · rcases hrn with ⟨T', hT', htop⟩ | ⟨_, _, h, _⟩ | ⟨_, _, _, _, h, _⟩ | ⟨_, _, _, h, _⟩ | ⟨_, _, h, _⟩
          · rw [hT] at hT'; cases hT'
            rcases hld with ⟨h, _⟩ | ⟨h, _⟩ | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨_, hb'⟩ | ⟨_, _, h, _⟩
            · cases h
            · cases h
            · cases h
            · cases h
            · exact hb'.sub.trans htop.sub
            · cases h
          all_goals (rw [hT] at h; cases h)
        · -- AGORA-1180: a tree that holds no share reaches no payload
          exact (hin'.noArc hT hwT hna).elim
    · obtain ⟨ht, k, bl, c, es, hk, hks, hs, hl', hw⟩ := hsv.blkLe (m' := { m with blk := B }) hb
      exact Or.inr ⟨ht, k, bl, c, es, hk, hks, hs, hl', hw⟩

/-- A3.2, `locked_new`: as `arc_new` (`rhs_arcNew`), into a lock block: the tree taken from `y`, of a type that holds no view
    and no closure, moves into a fresh block, whose key no share names yet:
    its addresses leave the owned trees (`y`'s slot is empty) and become the
    block's payload, which owns them (`BlkOwn`: they were in no other owned
    tree and no payload, `Pushed`); every slot is as it was. -/
theorem rhs_lockBlk_post {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {t : Ty} {v : Val} {D : List Dep}
    (post : RhsPost m m1 Γ Γ1 F) (pu : Pushed m1 Γ1 t v D)
    (hvf : t.holdsView = false) (hdk : Blk.DtorOK ⟨t, .lock, some v⟩) (hng : t.hasGuard = false)
    (htok : t.ok = true) (hfr : m1.blk m1.nid = none) :
    RhsPost m { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .lock, some v⟩) } Γ Γ1 F := by
  let m2 : Mem := { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .lock, some v⟩) }
  have hb : BlkLe m1.blk m2.blk := by
    refine BlkLe.of_le fun k bl hk => ?_
    have hne : k ≠ m1.nid := fun h => by rw [h, hfr] at hk; cases hk
    show upd m1.blk m1.nid _ k = some bl
    rw [upd_ne _ _ hne]; exact hk
  have hnew : m2.blk m1.nid = some ⟨t, .lock, some v⟩ := by simp [m2]
  have hcases : ∀ k bl, m2.blk k = some bl →
      (k = m1.nid ∧ bl = ⟨t, .lock, some v⟩) ∨ (k ≠ m1.nid ∧ m1.blk k = some bl) := by
    intro k bl hk
    by_cases hkn : k = m1.nid
    · subst hkn; rw [hnew] at hk; cases hk; exact Or.inl ⟨rfl, rfl⟩
    · refine Or.inr ⟨hkn, ?_⟩
      have : m2.blk k = m1.blk k := by simp [m2, upd_ne _ _ hkn]
      rw [← this]; exact hk
  -- the new block owns the tree moved in: it was in no owned tree and in no payload
  have hbo : BlkOwn m2 := by
    intro k bl hk
    rcases hcases k bl hk with ⟨rfl, rfl⟩ | ⟨hkn, h⟩
    · refine ⟨Nat.lt_succ_self _, pu.nd, fun i hi => ⟨(pu.al i hi).1, Nat.lt_succ_of_lt (pu.al i hi).2,
        fun x T hT => pu.dis x T hT i hi, fun k' bl' hk' hk'' => ?_⟩⟩
      rcases hcases k' bl' hk'' with ⟨rfl, _⟩ | ⟨_, h'⟩
      · exact absurd rfl hk'
      · exact fun hi' => pu.np i hi ⟨k', bl', h', hi'⟩
    · obtain ⟨hkey, hnd, hall⟩ := post.inv.heap.blk k bl h
      refine ⟨Nat.lt_succ_of_lt hkey, hnd, fun i hi => ?_⟩
      obtain ⟨ha, hlt, hsl, hoth⟩ := hall i hi
      refine ⟨ha, Nat.lt_succ_of_lt hlt, hsl, fun k' bl' hk' hk'' => ?_⟩
      rcases hcases k' bl' hk'' with ⟨rfl, rfl⟩ | ⟨_, h'⟩
      · exact fun hi' => pu.np i hi' ⟨k, bl, h, hi⟩
      · exact hoth k' bl' hk' h'
  have hheap : HeapOK m2 := HeapOK.mono post.inv.heap rfl (fun _ h => h) (Nat.le_succ _) hbo (post.inv.heap.views.fresh hfr (by simp))
  have hB : BlocksIn m2 := fun k bl hk => by
    rcases hcases k bl hk with ⟨rfl, rfl⟩ | ⟨_, h⟩
    · refine ⟨htok, Or.inl hvf, fun p hp => ?_, Or.inl rfl, hdk, hng⟩
      obtain rfl : v = p := Option.some.inj hp
      exact ⟨pu.wf, pu.sh.grow hb⟩
    · obtain ⟨h1, h2, h3, h4⟩ := post.inv.blocks k bl h
      exact ⟨h1, h2.blkLe hb, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.grow hb⟩, h4⟩
  exact ⟨post.inv.grow rfl hheap (Nat.le_refl _) hb hB, post.nv, Nat.le_trans post.nid (Nat.le_succ _),
    post.dom, post.frz, post.rootb, post.cdom, post.cmode, post.dkeep, post.blk.trans hb⟩

theorem rhs_lockNew_post {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {t : Ty} {v : Val} {D : List Dep}
    (post : RhsPost m m1 Γ Γ1 F) (pu : Pushed m1 Γ1 t v D)
    (hpl : t.holdsView = false ∧ t.hasFn = false) (hvd : t.lkPay = true) (hng : t.hasGuard = false)
    (htok : t.ok = true) (hfr : m1.blk m1.nid = none) :
    RhsPost m { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .lock, some v⟩) } Γ Γ1 F :=
  rhs_lockBlk_post post pu hpl.1 (lockDtorOK hvd hpl.2) hng htok hfr

theorem rhs_lockNew {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {t : Ty} {v : Val} {D : List Dep}
    (post : RhsPost m m1 Γ Γ1 F) (pu : Pushed m1 Γ1 t v D)
    (hpl : t.holdsView = false ∧ t.hasFn = false)
    (hvd : t.lkPay = true) (hng : t.hasGuard = false) (htok : t.ok = true) (hfr : m1.blk m1.nid = none) :
    RhsPost m { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .lock, some v⟩) } Γ Γ1 F ∧
    RhsOut { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .lock, some v⟩) } Γ1
      ⟨.lk t, .own, true, [], [], false, false, false, false⟩ (.lk m1.nid) true :=
  ⟨rhs_lockNew_post post pu hpl hvd hng htok hfr, out_lkShare htok hvd hng hpl.1 ⟨some v, by simp⟩⟩

/-- A3.5: a library handle's constructor: `locked_new`'s store, and its one
    share a cell share. -/
theorem rhs_cellNew {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {t : Ty} {v : Val} {D : List Dep}
    (post : RhsPost m m1 Γ Γ1 F) (pu : Pushed m1 Γ1 t v D)
    (hpl : t.holdsView = false ∧ t.hasFn = false)
    (hvd : t.lkPay = true) (hng : t.hasGuard = false) (htok : t.ok = true) (hfr : m1.blk m1.nid = none) :
    RhsPost m { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .lock, some v⟩) } Γ Γ1 F ∧
    RhsOut { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨t, .lock, some v⟩) } Γ1
      ⟨.cell t, .own, true, [], [], false, false, false, false⟩ (.cell m1.nid) true :=
  ⟨rhs_lockNew_post post pu hpl hvd hng htok hfr, out_cellShare htok hvd hng hpl.1 ⟨some v, by simp⟩⟩

/-- **A3.3, `rw_read`**: a new view of the lock block `k`, whose payload `p`
    is in, at the fresh key `nid`: it owns nothing, and reads the block's
    payload as the block holds it (`ViewsAt`); its payload, a share of the
    block and `p`, is well formed, of a read guard's view type (`Ty.rview`;
    Agora #804: `p` may be a destructor value, which the view lends and
    never drops: `viewDtorOK`).  The result is the view's one share, the
    read guard, owned and holding nothing.  Every slot is as it was. -/
theorem rhs_rwRead {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {k : Nat} {t : Ty} {p : Val}
    (hk : m.blk k = some ⟨t, .lock, some p⟩) (hfr : m.blk m.nid = none) (hnc : t.hasCell = false) :
    RhsPost m { m with nid := m.nid + 1, blk := upd m.blk m.nid (some ⟨.prod (.lk t) t, .view, some (.pair (.lk k) p)⟩) } Γ Γ F ∧
    RhsOut { m with nid := m.nid + 1, blk := upd m.blk m.nid (some ⟨.prod (.lk t) t, .view, some (.pair (.lk k) p)⟩) } Γ
      ⟨.rguard t, .own, true, [], [], false, false, false, false⟩ (.arc m.nid (.pair (.lk k) p)) true := by
  let m2 : Mem := { m with nid := m.nid + 1, blk := upd m.blk m.nid (some ⟨.prod (.lk t) t, .view, some (.pair (.lk k) p)⟩) }
  have hb : BlkLe m.blk m2.blk := BlkLe.fresh hfr _
  have hnew : m2.blk m.nid = some ⟨.prod (.lk t) t, .view, some (.pair (.lk k) p)⟩ := by simp [m2]
  have hkn : k ≠ m.nid := fun e => by rw [e, hfr] at hk; cases hk
  have hk2 : m2.blk k = some ⟨t, .lock, some p⟩ := by simp [m2, upd_ne _ _ hkn, hk]
  have hcases : ∀ k' bl, m2.blk k' = some bl →
      (k' = m.nid ∧ bl = ⟨.prod (.lk t) t, .view, some (.pair (.lk k) p)⟩) ∨ (k' ≠ m.nid ∧ m.blk k' = some bl) := by
    intro k' bl h
    by_cases he : k' = m.nid
    · subst he; rw [hnew] at h; cases h; exact Or.inl ⟨rfl, rfl⟩
    · exact Or.inr ⟨he, by simpa [m2, upd_ne _ _ he] using h⟩
  -- the view owns nothing
  have hbo : BlkOwn m2 := by
    intro k' bl hk'
    rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨_, h⟩
    · exact ⟨Nat.lt_succ_self _, by simp, fun i hi => by simp at hi⟩
    · obtain ⟨hkey, hnd, hall⟩ := hi.heap.blk k' bl h
      refine ⟨Nat.lt_succ_of_lt hkey, hnd, fun i hi' => ?_⟩
      obtain ⟨ha, hlt, hsl, hoth⟩ := hall i hi'
      refine ⟨ha, Nat.lt_succ_of_lt hlt, hsl, fun k'' bl'' hk'' h'' => ?_⟩
      rcases hcases k'' bl'' h'' with ⟨rfl, rfl⟩ | ⟨_, h2⟩
      · simp
      · exact hoth k'' bl'' hk'' h2
  -- the new view reads `k`'s payload; the old ones read what they did
  have hv : ViewsAt m2.blk := by
    intro k' bl hk' hvk
    rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨_, h⟩
    · exact ⟨k, t, p, rfl, hk2⟩
    · obtain ⟨k0, t0, q, rfl, hk0⟩ := hi.heap.views k' _ h hvk
      have hkn0 : k0 ≠ m.nid := fun e => by rw [e, hfr] at hk0; cases hk0
      exact ⟨k0, t0, q, rfl, by simp [m2, upd_ne _ _ hkn0, hk0]⟩
  have hheap : HeapOK m2 := HeapOK.mono hi.heap rfl (fun _ h => h) (Nat.le_succ _) hbo hv
  obtain ⟨htok, hvf, hpay, _, hdk, hng⟩ := hi.blocks k _ hk
  replace hvf := hvf.noView (by simp)
  obtain ⟨hwp, hshp⟩ := hpay p rfl
  -- (Agora #804: the payload is a lock's, `Ty.lkPay`, whatever destructor
  -- value it is: the view reads it in place and owns none of it)
  have hlp : t.lkPay = true := by
    rcases hdk.1 (by simp) (by simp) with h | ⟨_, h⟩ | ⟨h, _⟩
    · exact Ty.lkPay_of_free h
    · exact h
    · cases h
  have hrv : (Ty.prod (.lk t) t).rview = true := Ty.rview_mk hlp hnc
  have hok : (Ty.prod (.lk t) t).ok = true := by
    simp [Ty.ok, htok, hvf, hlp, hng, Ty.sliceFlat_of_flat (Ty.viewsFlat_of_noView hvf)]
  have hgok : (Ty.rguard t).ok = true := by
    simp [Ty.ok, htok, hvf, hlp, hng, hnc]
  have hvf' : (Ty.prod (.lk t) t).holdsView = false := by simp [Ty.holdsView, hvf]
  have hwv : WFv (.prod (.lk t) t) (.pair (.lk k) p) := .pair .lk hwp
  -- A3.2's second cut: the view's payload, the lock's read in place, holds the payload's shares
  have hsh : SharesOK m2 (.prod (.lk t) t) (.pair (.lk k) p) := fun u k' q ha => by
    cases ha with
    | fst ha => cases ha; exact ⟨_, hk2⟩
    | snd ha => exact (hshp.grow hb) u k' q ha
  have hB : BlocksIn m2 := fun k' bl hk' => by
    rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨_, h⟩
    · exact ⟨hok, Or.inl hvf', fun q hq => by cases hq; exact ⟨hwv, hsh⟩, Or.inr (by simp [Ty.hasCell, hnc]), viewDtorOK hrv,
        by simp [Ty.hasGuard, hng]⟩
    · obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k' bl h
      exact ⟨h1, h2.blkLe hb, fun q hq => ⟨(h3 q hq).1, (h3 q hq).2.grow hb⟩, h4⟩
  refine ⟨⟨hi.grow rfl hheap (Nat.le_refl _) hb hB, rfl, Nat.le_succ _, fun _ => rfl, fun _ _ => rfl,
    fun _ _ h _ => h, fun _ => rfl, fun _ E1 h => ⟨E1, h, rfl, rfl⟩, DKeep.refl _ _, hb⟩, ?_⟩
  exact out_guard hgok hvf' hwv (Or.inr ⟨t, k, p, rfl, rfl, hnew⟩)

theorem RhsPost.trans {m m1 m2 : Mem} {Γ Γ1 Γ2 : Ctx} {F : List Var} (h1 : RhsPost m m1 Γ Γ1 F)
    (h2 : RhsPost m1 m2 Γ1 Γ2 F) : RhsPost m m2 Γ Γ2 F where
  inv := h2.inv
  nv := h2.nv.trans h1.nv
  nid := Nat.le_trans h1.nid h2.nid
  dom x := (h2.dom x).trans (h1.dom x)
  frz x hx := (h2.frz x hx).trans (h1.frz x hx)
  rootb p Ep hp hm := h2.rootb p Ep (h1.rootb p Ep hp hm) hm
  cdom x := (h2.cdom x).trans (h1.cdom x)
  cmode x E2 h := by
    obtain ⟨E1, h1', hm1, ht1⟩ := h2.cmode x E2 h
    obtain ⟨E0, h0, hm0, ht0⟩ := h1.cmode x E1 h1'
    exact ⟨E0, h0, hm1.trans hm0, ht1.trans ht0⟩
  blk := h1.blk.trans h2.blk
  dkeep := h1.dkeep.trans h2.dkeep (fun _ h => h)

theorem RhsPost.root {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} (h : RhsPost m m1 Γ Γ1 F) {r : Var}
    (hr : ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) : ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true := by
  obtain ⟨Er, hEr, hro⟩ := hr
  have hd := h.cdom r; rw [hEr] at hd
  obtain ⟨E1, h1⟩ := Option.isSome_iff_exists.mp hd
  obtain ⟨E0, h0, hm, _⟩ := h.cmode r E1 h1
  rw [hEr] at h0; cases h0
  exact ⟨E1, h1, by rw [hm]; exact hro⟩

theorem RhsPost.fwd {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} (h : RhsPost m m1 Γ Γ1 F) {r : Var}
    {Er : Entry} (hr : Γ r = some Er) : ∃ E1, Γ1 r = some E1 ∧ E1.ty = Er.ty ∧ E1.mode = Er.mode := by
  have hd := h.cdom r; rw [hr] at hd
  obtain ⟨E1, h1⟩ := Option.isSome_iff_exists.mp hd
  obtain ⟨E0, h0, hm, ht⟩ := h.cmode r E1 h1
  rw [hr] at h0; cases h0
  exact ⟨E1, h1, ht, hm⟩

/-- What `D` holds by name stays so past an argument taken from `z`, when it
    names no `z` that moves. -/
theorem DepsNamed.pushArg {Γ Γ1 : Ctx} {F : List Var} {D : List Dep} (hd : DepsNamed Γ D)
    {z : Var} {Ez : Entry} {b : Ty} {Dz : List Dep} (hpa : PushArg Γ F z Ez b Dz Γ1)
    (hzd : Ez.mode.ownSlot = true → z ∉ roots D) : DepsNamed Γ1 D := by
  cases hpa with
  | int => exact hd
  | slice => exact hd
  | move _ hm _ _ =>
    intro d hdD b t hk
    obtain ⟨Er, hEr, hl, hh, ht, ho, hc⟩ := hd d hdD b t hk
    have hne : d.root ≠ z := fun h => hzd (by rw [hm]; rfl) (h ▸ List.mem_map_of_mem hdD)
    exact ⟨Er, by simp [setE, upd_ne _ _ hne, kill, hEr, killE_nil (root_vdeps ho hh)], hl, hh, ht, ho, hc⟩

/-- A stored view is a `ViewIn` of its tree. -/
theorem WFv.sub_view {τ : Ty} {T : Val} (hw : WFv τ T) {d o l : Nat} (hs : Sub (.view d o l) T) :
    ∃ s, ViewIn τ T s (.view d o l) := by
  induction hw with
  | int => cases hs
  | @view t d' o' l' => cases hs; exact ⟨t, ViewIn.here⟩
  | arc => cases hs
  | rguard => cases hs
  | lk => cases hs
  | cell => cases hs
  | node hes ih =>
    rcases hs.cases' with h | ⟨e, hc, hs'⟩
    · cases h
    · cases hc with
      | elem he => obtain ⟨s, h⟩ := ih e he hs'; exact ⟨s, ViewIn.child he h⟩
  | pair _ _ iha ihb =>
    rcases hs.cases' with h | ⟨e, hc, hs'⟩
    · cases h
    · cases hc with
      | fst => obtain ⟨s, h⟩ := iha hs'; exact ⟨s, ViewIn.fst h⟩
      | snd => obtain ⟨s, h⟩ := ihb hs'; exact ⟨s, ViewIn.snd h⟩
  | inl _ ih =>
    rcases hs.cases' with h | ⟨e, hc, hs'⟩
    · cases h
    · cases hc with
      | inl => obtain ⟨s, h⟩ := ih hs'; exact ⟨s, ViewIn.inl h⟩
  | inr _ ih =>
    rcases hs.cases' with h | ⟨e, hc, hs'⟩
    · cases h
    · cases hc with
      | inr => obtain ⟨s, h⟩ := ih hs'; exact ⟨s, ViewIn.inr h⟩
  | @pkg fs te ms q _ cs _ hq ih =>
    rcases hs.cases' with h | ⟨e, hc, hs'⟩
    · cases h
    · cases hc with
      | pkg =>
        obtain ⟨s, h⟩ := ih hs'
        cases q with
        | any => exact ⟨s, ViewIn.pkg h rfl⟩
        | lent => exact ⟨s, ViewIn.pkg h rfl⟩
        | _ => have := h.holdsView; rw [(hq.send rfl).1] at this; cases this
  | dtor _ _ ih => obtain ⟨s, h⟩ := ih hs; exact ⟨s, ViewIn.dtor h⟩
  | mus _ ih => mu_ih; obtain ⟨s, h⟩ := ih hs; exact ⟨s, ViewIn.mus h⟩
  | mup _ ih => mu_ih; obtain ⟨s, h⟩ := ih hs; exact ⟨s, ViewIn.mup h⟩

/-- A share a well-formed tree holds is an `ArcIn` of it (a closure's
    environment holds one only when its class may, `Cross.Fits`). -/
theorem WFv.sub_share {τ : Ty} {T : Val} (hw : WFv τ T) {k : Nat} {s : Val}
    (hsh : (∃ p, s = Val.share k p) ∨ s = .cell k) (hs : Sub s T) : ∃ u p, ArcIn τ T u k p := by
  have hne : ∀ {v : Val}, s = v → (∀ k' p', v ≠ .arc k' p') → (∀ k', v ≠ .lk k') → (∀ k', v ≠ .cell k') →
      False := by
    intro v hv h1 h2 h3
    rcases hsh with ⟨p, h⟩ | h
    · cases p with
      | some p => exact h1 k p (hv ▸ h)
      | none => exact h2 k (hv ▸ h)
    · exact h3 k (hv ▸ h)
  induction hw with
  | int => cases hs; exact (hne rfl (by simp) (by simp) (by simp)).elim
  | view => cases hs; exact (hne rfl (by simp) (by simp) (by simp)).elim
  | @arc t k' p' _ _ _ =>
    cases hs
    rcases hsh with ⟨p, h⟩ | h
    · cases p with
      | some p => cases h; exact ⟨_, _, ArcIn.here⟩
      | none => cases h
    · cases h
  | @rguard t k' p' _ _ _ =>
    cases hs
    rcases hsh with ⟨p, h⟩ | h
    · cases p with
      | some p => cases h; exact ⟨_, _, ArcIn.rguard⟩
      | none => cases h
    · cases h
  | @lk t k' =>
    cases hs
    rcases hsh with ⟨p, h⟩ | h
    · cases p with
      | some p => cases h
      | none => cases h; exact ⟨_, _, ArcIn.lk⟩
    · cases h
  | @cell t k' =>
    cases hs
    rcases hsh with ⟨p, h⟩ | h
    · cases p with
      | some p => cases h
      | none => cases h
    · cases h; exact ⟨_, _, ArcIn.cell⟩
  | node hes ih =>
    rcases hs.cases' with h | ⟨e, hc, hs'⟩
    · exact (hne h (by simp) (by simp) (by simp)).elim
    · cases hc with
      | elem he => obtain ⟨u, p, h⟩ := ih e he hs'; exact ⟨u, p, ArcIn.child he h⟩
  | pair _ _ iha ihb =>
    rcases hs.cases' with h | ⟨e, hc, hs'⟩
    · exact (hne h (by simp) (by simp) (by simp)).elim
    · cases hc with
      | fst => obtain ⟨u, p, h⟩ := iha hs'; exact ⟨u, p, ArcIn.fst h⟩
      | snd => obtain ⟨u, p, h⟩ := ihb hs'; exact ⟨u, p, ArcIn.snd h⟩
  | inl _ ih =>
    rcases hs.cases' with h | ⟨e, hc, hs'⟩
    · exact (hne h (by simp) (by simp) (by simp)).elim
    · cases hc with
      | inl => obtain ⟨u, p, h⟩ := ih hs'; exact ⟨u, p, ArcIn.inl h⟩
  | inr _ ih =>
    rcases hs.cases' with h | ⟨e, hc, hs'⟩
    · exact (hne h (by simp) (by simp) (by simp)).elim
    · cases hc with
      | inr => obtain ⟨u, p, h⟩ := ih hs'; exact ⟨u, p, ArcIn.inr h⟩
  | @pkg fs te ms q _ cs _ hq ih =>
    rcases hs.cases' with h | ⟨e, hc, hs'⟩
    · exact (hne h (by simp) (by simp) (by simp)).elim
    · cases hc with
      | pkg =>
        obtain ⟨u, p, h⟩ := ih hs'
        cases hqs : q.shares with
        | true => exact ⟨u, p, ArcIn.pkg h hqs⟩
        | false => have := h.hasArc; rw [hq.2.2.1 hqs] at this; cases this
  | dtor _ _ ih => obtain ⟨u, p, h⟩ := ih hs; exact ⟨u, p, ArcIn.dtor h⟩
  | mus _ ih => mu_ih; obtain ⟨u, p, h⟩ := ih hs; exact ⟨u, p, ArcIn.mus h⟩
  | mup _ ih => mu_ih; obtain ⟨u, p, h⟩ := ih hs; exact ⟨u, p, ArcIn.mup h⟩

/-- Agora #610: **nothing refers to a `dead` block**: a share a well-formed
    tree holds names an `arc` block, a view or a lock block (`SharesIn`), and
    no handle points into a payload no one reads (`Blk.rd`). -/
theorem Refers.not_dead {B : Nat → Option Blk} {τ : Ty} {v : Val} (hw : WFv τ v) (hsh : SharesIn B τ v)
    {k : Nat} (hr : Refers B v k) {bl : Blk} (hk : B k = some bl) : bl.kind ≠ .dead := by
  intro hd
  rcases hr with hs | ⟨bl', hk', hh⟩
  · obtain ⟨u, p, ha⟩ : ∃ u p, ArcIn τ v u k p := by
      rcases hs with ⟨p, hs⟩ | hs
      · exact hw.sub_share (Or.inl ⟨p, rfl⟩) hs
      · exact hw.sub_share (Or.inr rfl) hs
    have hf := hsh u k p ha
    rw [hk] at hf
    cases p with
    | some p => rcases hf with ⟨_, h⟩ | ⟨_, _, _, _, _, h⟩ <;> (cases h; cases hd)
    | none => obtain ⟨o, h⟩ := hf; cases h; cases hd
  · rw [hk] at hk'; cases hk'
    obtain ⟨t, kd, p⟩ := bl
    simp only at hd; subst hd
    rcases hh with ⟨c, _, hc⟩ | ⟨d, o, l, _, hc⟩ <;> simp at hc

/-- Agora #610: ... so **no block the roots reach is `dead`**, when the roots
    and the payloads are well-formed trees whose shares name blocks: an
    orphan is reached by nothing. -/
theorem Reached.not_dead {R : Val → Prop} {B : Nat → Option Blk}
    (hR : ∀ v, R v → ∃ τ, WFv τ v ∧ SharesIn B τ v)
    (hB : ∀ k bl p, B k = some bl → bl.pay = some p → WFv bl.ty p ∧ SharesIn B bl.ty p)
    {k : Nat} (h : Reached R B k) {bl : Blk} (hk : B k = some bl) : bl.kind ≠ .dead := by
  cases h with
  | root hv hr =>
    obtain ⟨τ, hw, hsh⟩ := hR _ hv
    exact Refers.not_dead hw hsh hr hk
  | @pay _ k' bl' _ hk' hr =>
    cases hp : bl'.pay with
    | none =>
      have hkp : bl'.keeps = .int 0 := by simp [Blk.keeps, hp]
      rw [hkp] at hr
      exact Refers.not_dead (τ := .int) WFv.int (fun u k p ha => (ArcIn.not_int ha).elim) hr hk
    | some p =>
      have hkp : bl'.keeps = p := by simp [Blk.keeps, hp]
      rw [hkp] at hr
      obtain ⟨hw, hsh⟩ := hB k' bl' p hk' hp
      exact Refers.not_dead hw hsh hr hk

/-- A valid view points into a buffer some owner holds, or (A3.1) into a
    live block's payload, one its holders read (A3.2). -/
theorem ViewAt.owned_rd {m : Mem} {dep : Dep} {d o l : Nat} {s : Ty} (h : ViewAt m dep d o l s) :
    (∃ x T, OwnedAt m x T ∧ d ∈ T.ids) ∨ ∃ k bl, m.blk k = some bl ∧ d ∈ bl.rd.ids := by
  obtain ⟨c, es, _, hla, _, _⟩ := h
  rcases hla.inMem with ⟨x, T, hT, hs⟩ | ⟨k, bl, hk, hs⟩
  · exact Or.inl ⟨x, T, hT, hs.ids d (by simp)⟩
  · exact Or.inr ⟨k, bl, hk, hs.ids d (by simp)⟩

/-- ... so a payload owns it. -/
theorem ViewAt.owned {m : Mem} {dep : Dep} {d o l : Nat} {s : Ty} (hh : HeapOK m) (h : ViewAt m dep d o l s) :
    (∃ x T, OwnedAt m x T ∧ d ∈ T.ids) ∨ PayAddr m d :=
  h.owned_rd.imp id fun ⟨_, _, hk, hd⟩ => hh.rd_ids hk hd

/-- A tree whose views all point into memory owners or payloads hold, put
    together with one whose addresses neither holds, does not view itself
    across them. -/
theorem selfFree_apart {m : Mem} (hh : HeapOK m) {τ : Ty} {v w : Val} (hw : WFv τ v) {H : List Dep}
    (hvs : ViewsOK m τ v H) (hdis : ∀ o U, OwnedAt m o U → ∀ i ∈ w.ids, i ∉ U.ids)
    (hnp : ∀ i ∈ w.ids, ¬ PayAddr m i) :
    ∀ d o l, Sub (.view d o l) v → ∀ u c es, ¬ Sub (.node u c d es) w := by
  intro d o l hv u c es hn
  obtain ⟨s, hin⟩ := hw.sub_view hv
  obtain ⟨d', o', l', hvv, hvo⟩ := hvs s _ hin
  cases hvv
  rcases hvo.elim (fun ⟨_, _, ha⟩ => ha.owned hh) (fun hsv => .inr hsv.payAddr) with ⟨x, T, hT, hd⟩ | hp
  · exact hdis x T hT d (hn.ids d (by simp)) hd
  · exact hnp d (hn.ids d (by simp)) hp

/-- A struct literal: its fields, taken from their bindings, owned by the
    struct. -/
theorem out_pair {m1 m2 : Mem} {Γ1 Γ2 : Ctx} {F : List Var} (hi1 : MInv m1 Γ1)
    (hanch1 : RootbAnch Γ1 F)
    {z : Var} {Ez : Entry} {a b : Ty} {Dy Dz : List Dep} {v w : Val}
    (pu1 : Pushed m1 Γ1 a v Dy) (post2 : RhsPost m1 m2 Γ1 Γ2 F) (pu2 : Pushed m2 Γ2 b w Dz)
    (hz : Γ1 z = some Ez) (hlz : Ez.live = true) (hbz : Ez.ty = b)
    (hpa2 : PushArg Γ1 F z Ez b Dz Γ2) (htk2 : TakeVal m1 z w m2)
    (hzd : Ez.mode.ownSlot = true → z ∉ roots Dy) (hok : a.ok = true ∧ b.ok = true)
    (hfl : a.viewsFlat = true ∧ b.viewsFlat = true) :
    RhsOut m2 Γ2 ⟨.prod a b, .own, true, [], Dy ++ Dz, false, false, false, false⟩ (.pair v w) true := by
  -- an owned slot holds a value of an owning type
  have own_ty : ∀ {x : Val}, m1.st z = some ⟨true, some x⟩ → b.owning = true := by
    intro x hx
    obtain ⟨sl, hsl, _, hso, hown, _⟩ := hi1.slotS z Ez hz (hi1.noDyn z Ez hz)
    rw [hx] at hsl; cases hsl
    rw [← hbz]; exact (hown hso.symm).1
  -- the second field moved out of its owner, or was copied and owns nothing
  have hcase : (z ∉ F ∧ Ez.mode = .own ∧ OwnedAt m1 z w ∧ m2 = m1.set z ⟨true, none⟩) ∨
      (w.ids = [] ∧ m2 = m1) := by
    cases hpa2 with
    | move _ hm hzF =>
      cases htk2 with
      | own hv => exact Or.inl ⟨hzF, hm, hv, rfl⟩
      | bor hv =>
        obtain ⟨T, hT, _⟩ := hi1.own_val hz hlz (by rw [hm]; rfl)
        rw [hT] at hv; cases hv
    | int =>
      cases htk2 with
      | own hv => exact absurd (own_ty hv) (by simp [Ty.owning])
      | bor _ => cases pu2.wf; exact Or.inr ⟨by simp, rfl⟩
    | slice _ =>
      cases htk2 with
      | own hv => exact absurd (own_ty hv) (by simp [Ty.owning])
      | bor _ => cases pu2.wf; exact Or.inr ⟨by simp, rfl⟩
  have hown21 : ∀ o U, OwnedAt m2 o U → OwnedAt m1 o U := by
    intro o U hU
    rcases hcase with ⟨_, _, _, rfl⟩ | ⟨_, rfl⟩
    · rcases ownedAt_set.mp hU with ⟨_, h⟩ | ⟨_, h⟩
      · cases h
      · exact h
    · exact hU
  have hal21 : m2.alloc = m1.alloc ∧ m2.nid = m1.nid := by
    rcases hcase with ⟨_, _, _, rfl⟩ | ⟨_, rfl⟩ <;> exact ⟨rfl, rfl⟩
  have hvkeep : ∀ dep ∈ Dy, VKeep m1 m2 dep := by
    intro dep hd
    rcases hcase with ⟨hzF, hm, _, rfl⟩ | ⟨_, rfl⟩
    · have hne : dep.root ≠ z := fun h => hzd (by rw [hm]; rfl) (h ▸ List.mem_map_of_mem hd)
      exact (keep_notx hi1 hanch1 hzF (fun o ho => by simp [upd_ne _ _ ho])
        (pu1.root dep.root (List.mem_map_of_mem hd)) hne).1
    · exact fun _ _ _ _ h => h
  have hvs1 : ViewsOK m2 a v Dy := by
    intro s x hin
    obtain ⟨d, o, l, rfl, ⟨dep, hd, ha⟩ | hsv⟩ := pu1.vs s x hin
    · exact ⟨d, o, l, rfl, .inl ⟨dep, hd, hvkeep dep hd d o l s ha⟩⟩
    · exact ⟨d, o, l, rfl, .inr (hsv.blkLe post2.blk)⟩
  refine ⟨rfl, Or.inl rfl, rfl, by simp [Ty.ok, hok.1, hok.2, Ty.sliceFlat_of_flat hfl.1, Ty.sliceFlat_of_flat hfl.2], fun _ r hr => ?_, fun _ => ⟨rfl,
    WFv.pair pu1.wf pu2.wf, ?_, ?_, ?_, ?_, ?_, ?_⟩, (fun h => by cases h),
    fun _ => own_named ((pu1.nok.pushArg hpa2 hzd).append pu2.nok), ?_, ?_,
    fun _ => SharesOK.mk_pair (pu1.sh.grow post2.blk) pu2.sh, fun i hn => ?_⟩
  · simp only [Entry.vdeps, Mode.ownSlot, ↓reduceIte, List.nil_append] at hr
    exact wf_append (fun r hr => post2.root (pu1.root r hr)) pu2.root r hr
  · intro s x hin
    cases hin with
    | fst h =>
      obtain ⟨d, o, l, rfl, ⟨dep, hd, ha⟩ | hsv⟩ := hvs1 s x h
      · exact ⟨d, o, l, rfl, .inl ⟨dep, List.mem_append_left _ hd, ha⟩⟩
      · exact ⟨d, o, l, rfl, .inr (by sview_keep hsv)⟩
    | snd h =>
      obtain ⟨d, o, l, rfl, ⟨dep, hd, ha⟩ | hsv⟩ := pu2.vs s x h
      · exact ⟨d, o, l, rfl, .inl ⟨dep, List.mem_append_right _ hd, ha⟩⟩
      · exact ⟨d, o, l, rfl, .inr (by sview_keep hsv)⟩
  · simp only [ids_pair, List.nodup_append]
    refine ⟨pu1.nd, pu2.nd, fun i hi j hj hij => ?_⟩
    subst hij
    rcases hcase with ⟨_, _, hzw, _⟩ | ⟨hw, _⟩
    · exact pu1.dis z w hzw i hi hj
    · rw [hw] at hj; cases hj
  · intro i hi
    simp only [ids_pair, List.mem_append] at hi
    rcases hi with hi | hi
    · rw [hal21.1, hal21.2]; exact pu1.al i hi
    · exact pu2.al i hi
  · intro o U hU i hi
    simp only [ids_pair, List.mem_append] at hi
    rcases hi with hi | hi
    · exact pu1.dis o U (hown21 o U hU) i hi
    · exact pu2.dis o U hU i hi
  · intro d o l hv u c es hn
    rcases hv.cases' with h | ⟨e1, hc1, hs1⟩
    · cases h
    rcases hn.cases' with h | ⟨e2, hc2, hs2⟩
    · cases h
    cases hc1 <;> cases hc2
    · exact pu1.sf d o l hs1 u c es hs2
    · exact selfFree_apart post2.inv.heap pu1.wf hvs1 pu2.dis pu2.np d o l hs1 u c es hs2
    · have hb21 : m2.blk = m1.blk := by rcases hcase with ⟨_, _, _, rfl⟩ | ⟨_, rfl⟩ <;> rfl
      exact selfFree_apart post2.inv.heap pu2.wf pu2.vs (fun o U hU i hi => pu1.dis o U (hown21 o U hU) i hi)
        (fun i hi ⟨k, bl, hk, hik⟩ => pu1.np i hi ⟨k, bl, by rw [← hb21]; exact hk, hik⟩)
        d o l hs1 u c es hs2
    · exact pu2.sf d o l hs1 u c es hs2
  · intro i hi hp
    have hb21 : m2.blk = m1.blk := by rcases hcase with ⟨_, _, _, rfl⟩ | ⟨_, rfl⟩ <;> rfl
    simp only [ids_pair, List.mem_append] at hi
    rcases hi with hi | hi
    · obtain ⟨k, bl, hk, hik⟩ := hp; exact pu1.np i hi ⟨k, bl, by rw [← hb21]; exact hk, hik⟩
    · exact pu2.np i hi hp
  · intro c hc
    simp only [Val.names, List.mem_append] at hc
    rcases hc with h | h
    · exact List.mem_append_left _ (pu1.nin c h)
    · exact List.mem_append_right _ (pu2.nin c h)
  · intro fs te ms e cs hs
    rcases hs.cases' with h | ⟨e', hc, hs'⟩
    · cases h
    · cases hc with
      | fst => exact pu1.pk _ _ _ _ _ hs'
      | snd => exact pu2.pk _ _ _ _ _ hs'
  · -- AGORA-901: what the struct's views read, each field's did
    obtain ⟨hc, o, l, hv⟩ := hn.own rfl
    rcases hv.cases' with h | ⟨e, hce, hse⟩
    · cases h
    · cases hce with
      | fst =>
        have h1 := pu1.pf (hc.left.mono post2.clean) i o l hse
        intro r T hT fs te ms ev cs hP
        have hT1 : m1.st r = some ⟨true, some T⟩ := by
          rcases hcase with ⟨_, _, _, rfl⟩ | ⟨_, rfl⟩
          · by_cases hrz : r = z
            · subst hrz; simp at hT
            · simpa [upd_ne _ _ hrz] using hT
          · exact hT
        exact h1 r T hT1 fs te ms ev cs hP
      | snd => exact pu2.pf hc.right i o l hse

/-- A field of a struct in flight, handed to the binding that takes it. -/
theorem out_part {m : Mem} {Γ : Ctx} {E : Entry} {τ t : Ty} {T x : Val}
    (hout : RhsOut m Γ ⟨τ, .own, true, [], E.held, false, false, false, false⟩ T true) (hτ : τ ≠ .int) (hwx : WFv t x)
    (hsub : Sub x T) (hvin : ∀ s v, ViewIn t x s v → ViewIn τ T s v) (hids : List.Sublist x.ids T.ids)
    (htok : t.ok = true) (hain : ∀ u k p, ArcIn t x u k p → ArcIn τ T u k p) (htf : t.viewsFlat = true)
    (hh : HeapOK m) :
    RhsOut m Γ (compE E t) x x.owns := by
  obtain ⟨_, _, hvsT, hnd, hal, hdis, hsf, hnp⟩ := hout.valOwn rfl
  have hshx : SharesOK m t x := fun u k p ha => hout.shares rfl u k p (hain u k p ha)
  have hwfH : ∀ r ∈ roots E.held, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := fun r hr =>
    hout.wf hτ r (by simpa [Entry.vdeps, Mode.ownSlot] using hr)
  have hH : DepsNamed Γ E.held := by
    have := hout.names (Or.inl hτ); simpa [NameOK, Entry.vdeps, Mode.ownSlot] using this
  have hnx : NamesIn x E.held := hout.held.sub (names_sub hsub)
  have hpx : PkgsOK x := hout.pkgs.sub hsub
  have hnx' : NamesIn x (ownHeld true t E.held) := NamesIn.ownHeld hwx true hnx
  have hH' : DepsNamed Γ (ownHeld true t E.held) := hH.sub (ownHeld_sub true t E.held)
  have hwfH' : ∀ r ∈ roots (ownHeld true t E.held), ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true :=
    fun r hr => hwfH r (ownHeld_roots hr)
  -- AGORA-901: what the part's views read, the whole's did
  have hpf : ∀ E' : Entry, (E'.mode.ownSlot = true ∨ E'.path = E'.held) →
      (E'.held = E.held ∨ E'.held = ownHeld true t E.held) → ∀ i, PkgNames m Γ E' x i → PkgFreeId m i := by
    intro E' hp hh' i hn
    -- (AGORA-1408: a slice part is flat: its buffer stores no views)
    have hnv : ∀ d o' l', x = .view d o' l' → ∀ r T1 t1 c1 es1, m.st r = some ⟨true, some T1⟩ →
        Sub (.node t1 c1 d es1) T1 → ∀ i o l, ¬ Sub (.view i o l) (.node t1 c1 d es1) := by
      intro d o' l' hxv r T1 t1 c1 es1 hT1 hsn i o l hv
      subst hxv
      cases hwx with
      | view =>
        obtain ⟨_, _, _, hvv, hvo⟩ := hvsT _ _ (hvin _ _ ViewIn.here)
        cases hvv
        exact hh.viewNode_noView hvo (by simpa [Ty.viewsFlat] using htf) hT1 hsn hv
      | dtor h1 h2 => cases h2 <;> simp_all [Ty.isStruct]
      | mus hw' => cases hw'
      | mup hw' => cases hw'
    obtain ⟨hc, o, l, hv⟩ := hn.views_of hp (fun _ => hwx.noHref) hnv
    have hc' : CleanDeps Γ E.held := by
      rcases hh' with hh' | hh'
      · rw [hh'] at hc; exact hc
      · cases hhv : t.holdsView
        · exact absurd hv (hwx.noView hhv)
        · rw [hh', ownHeld_views true hhv] at hc; exact hc
    exact hout.pkgFree i (Or.inr (Or.inr (Or.inr ⟨rfl, hc', o, l, hv.trans hsub⟩)))
  cases hwx with
  | int => exact intE_out _
  | @view s d o l =>
    refine ⟨rfl, Or.inr rfl, rfl, htok, fun _ => wf_append hwfH hwfH, fun h => (by cases h), fun _ => ?_,
      fun _ => hH.append hH, hnx, hpx, (fun h => nomatch h), hpf _ (Or.inr rfl) (Or.inl rfl)⟩
    obtain ⟨d', o', l', hv, hvo⟩ := hvsT s _ (hvin s _ ViewIn.here)
    cases hv
    exact ValOK.of_viewOr (hvo.imp_left fun h =>
      ⟨h, ElemViews.of_noView (by simpa [Ty.viewsFlat] using htf)⟩)
  | @node u c d es hes =>
    refine ⟨rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.node hes, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | @pair a b v w hwa hwb =>
    refine ⟨rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.pair hwa hwb, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | @inl a b v hwa =>
    refine ⟨rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.inl hwa, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | @inr a b v hwb =>
    refine ⟨rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.inr hwb, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | pkg hwb hq =>
    refine ⟨rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.pkg hwb hq, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | arc hwp hvf =>
    refine ⟨rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.arc hwp hvf, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | rguard hwp hvf =>
    refine ⟨rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.rguard hwp hvf, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | lk =>
    refine ⟨rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.lk, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | cell =>
    refine ⟨rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.cell, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | @dtor f a v ho hwa =>
    refine ⟨by rw [hwa.owns (Ty.owning_of_isStruct ho)]; rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.dtor ho hwa, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | @mus a b v hwa =>
    refine ⟨by rw [hwa.owns rfl]; rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.mus hwa, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩
  | @mup a b v hwa =>
    refine ⟨by rw [hwa.owns rfl]; rfl, Or.inl rfl, rfl, htok, fun _ r hr => hwfH' r (by simpa [Entry.vdeps, Mode.ownSlot,
      compE] using hr), fun _ => ⟨rfl, WFv.mup hwa, ViewsOK.ownHeld true (fun s v h => hvsT s v (hvin s v h)),
      hnd.sublist hids, fun i hi => hal i (hids.subset hi), fun o U hU i hi => hdis o U hU i (hids.subset hi),
      hsf.sub hsub, fun i hi => hnp i (hids.subset hi)⟩, (fun h => by cases h), fun _ => own_named hH', hnx',
      hpx, (fun _ => hshx), hpf _ (Or.inl rfl) (Or.inr rfl)⟩

/-- An enum value: its payload, taken from its binding, owned by the enum. -/
theorem ViewIn.inl_inv {a b s : Ty} {v x : Val} (h : ViewIn (.sum a b) (.inl v) s x) : ViewIn a v s x := by
  cases h with | inl h => exact h

theorem ViewIn.inr_inv {a b s : Ty} {v x : Val} (h : ViewIn (.sum a b) (.inr v) s x) : ViewIn b v s x := by
  cases h with | inr h => exact h

/-- A value wrapped around one taken from its binding (an enum's payload, a
    package's environment), owned by what wraps it. -/
theorem out_wrap {m1 : Mem} {Γ1 : Ctx} {a : Ty} {D : List Dep} {v : Val} (pu : Pushed m1 Γ1 a v D)
    {w : Val} {τ : Ty} (htok : τ.ok = true) (hown : τ.owning = true) (hwτ : WFv τ w)
    (hvin' : ∀ s x, ViewIn τ w s x → ViewIn a v s x) (hchild : ∀ e, Child e w → e = v)
    (hids : w.ids = v.ids) (hnv : ∀ d o l, w ≠ .view d o l) (hnn : ∀ u c d es, w ≠ .node u c d es)
    {D' : List Dep} (hDD : D ⊆ D')
    (hroot : ∀ r ∈ roots D', ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true)
    (hnok : DepsNamed Γ1 D') (hnin : NamesIn w D') (hpk : PkgsOK w)
    (hain' : ∀ u k p, ArcIn τ w u k p → ArcIn a v u k p) :
    RhsOut m1 Γ1 ⟨τ, .own, true, [], D', false, false, false, false⟩ w true := by
  have hsub : ∀ {n : Val}, Sub n w → n = w ∨ Sub n v := by
    intro n hn
    rcases hn.cases' with h | ⟨e, hc, hs⟩
    · exact Or.inl h
    · rw [hchild e hc] at hs; exact Or.inr hs
  refine ⟨rfl, Or.inl rfl, rfl, htok, fun _ r hr => ?_,
    fun _ => ⟨hown, hwτ, ViewsOK.mono hDD fun s x hin => pu.vs s x (hvin' s x hin), by
      rw [hids]; exact pu.nd, fun i hi => pu.al i (hids ▸ hi), fun o U hU i hi => pu.dis o U hU i (hids ▸ hi),
      fun d o l hv u c es hn => ?_, fun i hi => pu.np i (hids ▸ hi)⟩, (fun h => by cases h),
      fun _ => own_named hnok, hnin, hpk,
      fun _ u k p ha => pu.sh u k p (hain' u k p ha), fun i hn => ?_⟩
  · simp only [Entry.vdeps, Mode.ownSlot, ↓reduceIte, List.nil_append] at hr
    exact hroot r hr
  · rcases hsub hv with h | hv'
    · exact absurd h.symm (hnv d o l)
    rcases hsub hn with h | hn'
    · exact absurd h.symm (hnn u c d es)
    exact pu.sf d o l hv' u c es hn'
  · -- AGORA-901: what the wrapper's views read, the wrapped value's did
    obtain ⟨hc, o, l, hv⟩ := hn.own rfl
    rcases hsub hv with h | hv'
    · exact absurd h.symm (hnv i o l)
    · exact pu.pf (hc.sub hDD) i o l hv'

theorem out_inj {m1 : Mem} {Γ1 : Ctx} {a t : Ty} {D : List Dep} {v : Val} (pu : Pushed m1 Γ1 a v D)
    (ht : t.ok = true) {w : Val} (hwv : w = .inl v ∨ w = .inr v) {τ : Ty} (hτ : τ = .sum a t ∨ τ = .sum t a)
    (hwτ : WFv τ w) (hvin : ∀ s x, ViewIn a v s x → ViewIn τ w s x)
    (hvin' : ∀ s x, ViewIn τ w s x → ViewIn a v s x) (hok : a.ok = true)
    (hain' : ∀ u k p, ArcIn τ w u k p → ArcIn a v u k p) (hfl : a.viewsFlat = true ∧ t.viewsFlat = true) :
    RhsOut m1 Γ1 ⟨τ, .own, true, [], D, false, false, false, false⟩ w true := by
  have hsub : ∀ {n : Val}, Sub n w → n = w ∨ Sub n v := by
    intro n hn
    rcases hn.cases' with h | ⟨e, hc, hs⟩
    · exact Or.inl h
    · rcases hwv with rfl | rfl <;> cases hc <;> exact Or.inr hs
  have hids : w.ids = v.ids := by rcases hwv with rfl | rfl <;> simp
  refine ⟨rfl, Or.inl rfl, rfl, by rcases hτ with rfl | rfl <;> simp [Ty.ok, hok, ht, Ty.sliceFlat_of_flat hfl.1, Ty.sliceFlat_of_flat hfl.2], fun _ r hr => ?_,
    fun _ => ⟨by rcases hτ with rfl | rfl <;> rfl, hwτ, fun s x hin => pu.vs s x (hvin' s x hin), by
      rw [hids]; exact pu.nd, fun i hi => pu.al i (hids ▸ hi), fun o U hU i hi => pu.dis o U hU i (hids ▸ hi),
      fun d o l hv u c es hn => ?_, fun i hi => pu.np i (hids ▸ hi)⟩, (fun h => by cases h),
      fun _ => own_named pu.nok,
      fun c hc => pu.nin c (by rcases hwv with rfl | rfl <;> simpa [Val.names] using hc), ?_,
      fun _ u k p ha => pu.sh u k p (hain' u k p ha), fun i hn => ?_⟩
  · simp only [Entry.vdeps, Mode.ownSlot, ↓reduceIte, List.nil_append] at hr
    exact pu.root r hr
  · rcases hsub hv with h | hv'
    · rcases hwv with rfl | rfl <;> cases h
    rcases hsub hn with h | hn'
    · rcases hwv with rfl | rfl <;> cases h
    exact pu.sf d o l hv' u c es hn'
  · intro fs te ms e cs hs
    rcases hsub hs with h | hs'
    · rcases hwv with rfl | rfl <;> cases h
    · exact pu.pk _ _ _ _ _ hs'
  · obtain ⟨hc, o, l, hv⟩ := hn.own rfl
    rcases hsub hv with h | hv'
    · rcases hwv with rfl | rfl <;> cases h
    · exact pu.pf hc i o l hv'

theorem NoPin.of {Γ Γ1 : Ctx} {x : Var} (h : NoPin Γ x)
    (hcm : ∀ x E1, Γ1 x = some E1 → ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode ∧ E1.ty = E0.ty)
    (hrb : ∀ p Ep, Γ p = some Ep → Ep.mode = .rootb → Γ1 p = some Ep) : NoPin Γ1 x := by
  intro p E hp hm
  obtain ⟨E0, h0, hm0, _⟩ := hcm p E hp
  have h1 := hrb p E0 h0 (hm0 ▸ hm)
  rw [hp] at h1; cases h1
  exact h p _ h0 hm

theorem capDeps_mem {cs : List (Var × PMode × Ty)} {d : Dep} (h : d ∈ capDeps cs) :
    ∃ c ∈ cs, d = ⟨c.1, .name c.2.1.bound c.2.2⟩ := by
  obtain ⟨c, hc, rfl⟩ := List.mem_map.mp h
  exact ⟨c, hc, rfl⟩

theorem CapsOK.named {Γ : Ctx} {F : List Var} {D : List Dep} {cs : List (Var × PMode × Ty)}
    (h : CapsOK Γ F D cs) : DepsNamed Γ (capDeps cs) := by
  intro d hd b t hk
  obtain ⟨c, hc, rfl⟩ := capDeps_mem hd
  simp only [Kind.name.injEq] at hk
  obtain ⟨rfl, rfl⟩ := hk
  obtain ⟨Ev, hEv, hl, hh, ht, ho, hhv, hmode⟩ := h.2 c hc
  refine ⟨Ev, hEv, hl, hh, ht, ho, ?_, hhv⟩
  rcases hmode with ⟨hinp, _⟩ | ⟨b, s, hb, _, hcan, _⟩
  · exact Or.inl (by rw [hinp]; rfl)
  · exact Or.inr (by rw [hb]; exact hcan)

/-- A3.2: a lock block's payload checked out or back in: the block is kept
    as a lock block of its type. -/
theorem BlkLe.setLock {B : Nat → Option Blk} {k : Nat} {t : Ty} {o : Option Val} (h : B k = some ⟨t, .lock, o⟩)
    (o' : Option Val) : BlkLe B (upd B k (some ⟨t, .lock, o'⟩)) := by
  intro k' bl hk'
  by_cases he : k' = k
  · subst he; rw [h] at hk'; cases hk'
    exact ⟨⟨t, .lock, o'⟩, by simp [upd], rfl, rfl, fun h => nomatch h⟩
  · exact ⟨bl, by simp [upd, he, hk'], BlkKeep.refl _⟩

/-- Agora #610: a `dead` block is kept when its payload changes (it is moved
    out to its destructor's frame, `Step.reap`): no one reads it. -/
theorem BlkLe.setDead {B : Nat → Option Blk} {k : Nat} {t : Ty} {o : Option Val} (h : B k = some ⟨t, .dead, o⟩)
    (o' : Option Val) : BlkLe B (upd B k (some ⟨t, .dead, o'⟩)) := by
  intro k' bl hk'
  by_cases he : k' = k
  · subst he; rw [h] at hk'; cases hk'
    exact ⟨⟨t, .dead, o'⟩, by simp [upd], rfl, rfl, fun _ h => nomatch h⟩
  · exact ⟨bl, by simp [upd, he, hk'], BlkKeep.refl _⟩

/-- A3.4: **an atomic operation**: the word of the integer lock block `k`
    changes, an integer that owns no address before or after; the answer
    is a plain integer. -/
theorem atomic_pres {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {k n n' r : Nat}
    (hk : m.blk k = some ⟨.int, .lock, some (.int n)⟩) (hnv : ¬ HasView m.blk k) :
    RhsPost m { m with blk := upd m.blk k (some ⟨.int, .lock, some (.int n')⟩) } Γ Γ F ∧
    RhsOut { m with blk := upd m.blk k (some ⟨.int, .lock, some (.int n')⟩) } Γ intE (.int r) false := by
  obtain ⟨htok, hvf, _, _⟩ := hi.blocks k _ hk
  replace hvf := hvf.noView (by simp)
  have hb : BlkLe m.blk (upd m.blk k (some ⟨.int, .lock, some (.int n')⟩)) := BlkLe.setLock hk _
  obtain ⟨hkey, _, _⟩ := hi.heap.blk k _ hk
  have hcases : ∀ k' bl, upd m.blk k (some ⟨.int, .lock, some (.int n')⟩) k' = some bl →
      (k' = k ∧ bl = ⟨.int, .lock, some (.int n')⟩) ∨ (k' ≠ k ∧ m.blk k' = some bl) := by
    intro k' bl h
    by_cases he : k' = k
    · subst he; simp [upd] at h; exact Or.inl ⟨rfl, h.symm⟩
    · exact Or.inr ⟨he, by simpa [upd, he] using h⟩
  have hbo : BlkOwn { m with blk := upd m.blk k (some ⟨.int, .lock, some (.int n')⟩) } := by
    intro k' bl hk'
    rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨hne, h⟩
    · exact ⟨hkey, by simp [Blk.tree], fun i hi => by simp [Blk.tree] at hi⟩
    · obtain ⟨hkey', hnd', hall'⟩ := hi.heap.blk k' bl h
      refine ⟨hkey', hnd', fun i hi' => ?_⟩
      obtain ⟨ha, hlt, hsl, hoth⟩ := hall' i hi'
      refine ⟨ha, hlt, hsl, fun k'' bl'' hk'' h'' => ?_⟩
      rcases hcases k'' bl'' h'' with ⟨rfl, rfl⟩ | ⟨_, h2⟩
      · simp [Blk.tree]
      · exact hoth k'' bl'' hk'' h2
  have hheap : HeapOK { m with blk := upd m.blk k (some ⟨.int, .lock, some (.int n')⟩) } :=
    HeapOK.mono hi.heap rfl (fun _ h => h) (Nat.le_refl _) hbo (hi.heap.views.setLock hk hnv _)
  have hB : BlocksIn { m with blk := upd m.blk k (some ⟨.int, .lock, some (.int n')⟩) } := fun k' bl hk' => by
    rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨_, h⟩
    · exact ⟨htok, Or.inl hvf, fun p hp => (by cases hp; exact ⟨.int, SharesOK.of_noArc rfl⟩), Or.inl rfl, noDead (by simp) rfl, rfl⟩
    · obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k' bl h
      exact ⟨h1, h2.blkLe hb, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.grow hb⟩, h4⟩
  have hinv : MInv { m with blk := upd m.blk k (some ⟨.int, .lock, some (.int n')⟩) } Γ :=
    hi.grow rfl hheap (Nat.le_refl _) hb hB
  exact ⟨⟨hinv, rfl, Nat.le_refl _, fun _ => rfl, fun _ _ => rfl, fun _ _ h _ => h, fun _ => rfl,
    fun _ E1 h => ⟨E1, h, rfl, rfl⟩, DKeep.refl _ _, hb⟩, intE_out _⟩

/-! ### A3.4: channels

A `Channel s` is a lock block of type `prod (vec s) int`, or (Agora #755)
of that struct under its glue (`Ty.dtor g (prod (vec s) int)`, `Ty.ChanOf`;
a channel of destructor values): its payload is the queue and the closed
flag.  Each operation changes the payload in place, in one step. -/

/-- A tree of a type that holds no view views nothing, itself least. -/
theorem WFv.selfFree_noView {t : Ty} {v : Val} (hw : WFv t v) (hvf : t.holdsView = false) : SelfFree v :=
  fun d o l hs => by
    obtain ⟨s, hin⟩ := hw.sub_view hs
    have := hin.holdsView; rw [hvf] at this; cases this

/-- A channel's type is a lock's of a type that holds no view (A3.5's second
    cut: cell shares it may hold); Agora #755: its payload may be under its
    glue. -/
theorem chan_tyok {τ s : Ty} (hc : τ.ChanOf s) (h : τ.ok = true) :
    s.ok = true ∧ s.holdsView = false := by
  obtain ⟨t, rfl, ht⟩ := hc
  obtain ⟨h1, h2⟩ := Ty.ok_lk h
  have h1' := Ty.ok_undtor h1; rw [ht] at h1'
  have h2' := Ty.holdsView_undtor t; rw [ht, h2] at h2'
  exact ⟨Ty.ok_vec_elem (Ty.ok_prod h1').1, by simpa [Ty.holdsView] using h2'⟩

/-- Agora #755: a channel's lock block's facts give its queue's element type
    a lock block's (`EvalR.chanSendClosed` puts the value it does not queue
    in one): it is an A2 type that holds no view, and owns no destructor
    value, or is a destructor type or a drained `Vec` of them holding no
    cell share and no closure (`Ty.lkPay`: the channel's payload is then
    under its glue, a destructor type holding no cell share, Agora #803). -/
theorem chan_elem_blk {t s : Ty} {o o' : Option Val} (ht : t.undtor = .prod (.vec s) .int)
    (htok : t.ok = true) (hvf : t.holdsView = false) (hd : Blk.DtorOK ⟨t, .lock, o⟩) :
    s.ok = true ∧ s.holdsView = false ∧ Blk.DtorOK ⟨s, .lock, o'⟩ := by
  have h1' := Ty.ok_undtor htok; rw [ht] at h1'
  have hv : (Ty.vec s).ok = true := (Ty.ok_prod h1').1
  have hso := Ty.ok_vec_elem hv
  have hsv : s.holdsView = false := by
    have := Ty.holdsView_undtor t; rw [ht, hvf] at this; simpa [Ty.holdsView] using this
  refine ⟨hso, hsv, ?_⟩
  by_cases hsf : s.dtorFree = true
  · exact ⟨fun _ _ => Or.inl hsf, fun h => (by cases h), fun h _ => (by simp [hsf] at h)⟩
  -- `s` owns a destructor value, so `t` does: a destructor type at its top
  have htf : t.dtorFree = false := by
    cases t with
    | dtor => rfl
    | prod a b =>
      simp [Ty.undtor] at ht; obtain ⟨rfl, rfl⟩ := ht; simpa using hsf
    | mus => simp [Ty.undtor] at ht
    | mup a b =>
      simp only [Ty.undtor, Ty.prod.injEq] at ht
      have ha := Ty.dtorFree_inst_le a (.mup a b) (by rw [ht.1]; simpa using hsf)
      simp only [Ty.dtorFree, Bool.and_eq_false_iff] at ha ⊢
      rcases ha with ha | ha <;> simp_all
    | _ => simp [Ty.undtor] at ht
  obtain ⟨n, f, u, he, hfn⟩ := hd.2.2 htf (by simp)
  have hlk : t.lkPay = true := by
    rcases hd.1 (by simp) (by simp) with h | ⟨-, h⟩ | ⟨h, -⟩
    · rw [htf] at h; cases h
    · exact h
    · cases h
  obtain ⟨-, hna⟩ := Ty.lkPay_dtor hlk htf
  cases n with
  | succ n => subst he; simp [Ty.undtor] at ht
  | zero =>
    simp only [Ty.nest_zero] at he; subst he
    have hst : u.isStruct = true := by simp only [Ty.ok, Bool.and_eq_true] at htok; exact htok.1
    have hu : u = .prod (.vec s) .int := by
      have : u.undtor = u := by cases u <;> simp_all [Ty.isStruct, Ty.undtor]
      rw [← this]; simpa using ht
    subst hu
    have hsa : s.hasCell = false := by simpa [Ty.hasCell] using hna
    have hsfn : s.hasFn = false := by simpa [Ty.hasFn] using hfn
    have hdn : s.dnest = true := by
      rcases Ty.ok_vec_free hv with h | h
      · exact absurd h hsf
      · exact h
    refine ⟨fun _ _ => Or.inr (Or.inl ⟨rfl, by simp [Ty.lkPay, hdn, hsa]⟩), fun h => (by cases h), fun _ _ => ?_⟩
    obtain ⟨n', f', u', rfl⟩ := Ty.dnest_shape hdn
    exact ⟨n', f', u', rfl, by simpa [Ty.hasFn] using hsfn⟩


/-- An owned value of a type that holds no view, whose shares name blocks
    (A3.2's second cut: a payload's part may hold shares), and whose
    addresses are live, distinct, in no owned tree and in no payload: what a
    right-hand side hands over holding nothing. -/
theorem out_ownNoView {m : Mem} {Γ : Ctx} {t : Ty} {v : Val} (htok : t.ok = true)
    (hvf : t.holdsView = false) (hsh : SharesOK m t v) (ho : t.owning = true) (hw : WFv t v)
    (hnd : v.ids.Nodup) (hal : ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
    (hdis : ∀ x U, OwnedAt m x U → ∀ i ∈ v.ids, i ∉ U.ids) (hnp : ∀ i ∈ v.ids, ¬ PayAddr m i) :
    RhsOut m Γ ⟨t, .own, true, [], [], false, false, false, false⟩ v true where
  own := rfl
  mode := Or.inl rfl
  live := rfl
  pkgFree i hn := by obtain ⟨_, o, l, hv⟩ := hn.own rfl; exact absurd hv (hw.noView hvf)
  tyok := htok
  wf := fun _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr
  valOwn := fun _ => ⟨ho, hw, ViewsOK.none hvf _ _, hnd, hal, hdis, hw.selfFree_noView hvf, hnp⟩
  valBor := fun h => nomatch h
  names := fun _ => DepsNamed.nil _
  held := NamesIn.nil _ (hw.names_nil hvf)
  pkgs := hw.pkgsOK_noView hvf
  shares := fun _ => hsh

/-- A3.4: **a lock block's payload changed in place** to `p'`, a tree of its
    type whose every address was the payload's, or is taken in from no owned
    tree and no payload (`hin`), and (A3.2's second cut) whose shares name
    blocks: the block is kept as a lock block of its type (`BlkLe.setLock`),
    and the invariant holds over the new blocks. -/
theorem setPay_pres {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {k : Nat} {t : Ty} {o : Option Val}
    {p' : Val}
    (hk : m.blk k = some ⟨t, .lock, o⟩) (hnv : ¬ HasView m.blk k) (hw : WFv t p') (hnd : p'.ids.Nodup)
    (hin : ∀ i ∈ p'.ids, i ∈ (o.getD (.int 0)).ids ∨
      (m.alloc i = true ∧ i < m.nid ∧ (∀ x T, OwnedAt m x T → i ∉ T.ids) ∧ ¬ PayAddr m i))
    (hsh : SharesOK m t p') :
    RhsPost m { m with blk := upd m.blk k (some ⟨t, .lock, some p'⟩) } Γ Γ F := by
  obtain ⟨htok, hvf, _, _, hdfk⟩ := hi.blocks k _ hk
  replace hvf := hvf.noView (by simp)
  have hb : BlkLe m.blk (upd m.blk k (some ⟨t, .lock, some p'⟩)) := BlkLe.setLock hk _
  obtain ⟨hkey, _, hall⟩ := hi.heap.blk k _ hk
  have hcases : ∀ k' bl, upd m.blk k (some ⟨t, .lock, some p'⟩) k' = some bl →
      (k' = k ∧ bl = ⟨t, .lock, some p'⟩) ∨ (k' ≠ k ∧ m.blk k' = some bl) := by
    intro k' bl h
    by_cases he : k' = k
    · subst he; simp [upd] at h; exact Or.inl ⟨rfl, h.symm⟩
    · exact Or.inr ⟨he, by simpa [upd, he] using h⟩
  have hbo : BlkOwn { m with blk := upd m.blk k (some ⟨t, .lock, some p'⟩) } := by
    intro k' bl hk'
    rcases hcases k' bl hk' with ⟨hkk, hbl⟩ | ⟨hne, h⟩
    · subst hkk hbl
      refine ⟨hkey, hnd, fun i hi' => ?_⟩
      rcases hin i hi' with hip | ⟨ha, hlt, hown, hnp⟩
      · obtain ⟨ha, hlt, hown, hoth⟩ := hall i hip
        refine ⟨ha, hlt, hown, fun k'' bl'' hk'' h'' => ?_⟩
        rcases hcases k'' bl'' h'' with ⟨he, _⟩ | ⟨_, h2⟩
        · exact absurd he hk''
        · exact hoth k'' bl'' hk'' h2
      · refine ⟨ha, hlt, hown, fun k'' bl'' hk'' h'' => ?_⟩
        rcases hcases k'' bl'' h'' with ⟨he, _⟩ | ⟨_, h2⟩
        · exact absurd he hk''
        · exact fun hi2 => hnp ⟨k'', bl'', h2, hi2⟩
    · obtain ⟨hkey', hnd', hall'⟩ := hi.heap.blk k' bl h
      refine ⟨hkey', hnd', fun i hi' => ?_⟩
      obtain ⟨ha, hlt, hsl, hoth⟩ := hall' i hi'
      refine ⟨ha, hlt, hsl, fun k'' bl'' hk'' h'' => ?_⟩
      rcases hcases k'' bl'' h'' with ⟨he, hbl⟩ | ⟨_, h2⟩
      · subst he hbl
        intro hi2
        rcases hin i hi2 with hip | ⟨_, _, _, hnp⟩
        · exact hoth _ _ hk'' hk hip
        · exact hnp ⟨k', bl, h, hi'⟩
      · exact hoth k'' bl'' hk'' h2
  have hheap : HeapOK { m with blk := upd m.blk k (some ⟨t, .lock, some p'⟩) } :=
    HeapOK.mono hi.heap rfl (fun _ h => h) (Nat.le_refl _) hbo (hi.heap.views.setLock hk hnv _)
  have hB : BlocksIn { m with blk := upd m.blk k (some ⟨t, .lock, some p'⟩) } := fun k' bl hk' => by
    rcases hcases k' bl hk' with ⟨hkk, hbl⟩ | ⟨_, h⟩
    · subst hkk hbl
      exact ⟨htok, Or.inl hvf, fun q hq => (by cases hq; exact ⟨hw, hsh.grow hb⟩), Or.inl rfl, hdfk⟩
    · obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k' bl h
      exact ⟨h1, h2.blkLe hb, fun q hq => ⟨(h3 q hq).1, (h3 q hq).2.grow hb⟩, h4⟩
  exact ⟨hi.grow rfl hheap (Nat.le_refl _) hb hB, rfl, Nat.le_refl _, fun _ => rfl, fun _ _ => rfl,
    fun _ _ h _ => h, fun _ => rfl, fun _ E1 h => ⟨E1, h, rfl, rfl⟩, DKeep.refl _ _, hb⟩

/-- A3.4, **`chan_send`** on an open channel: the tree taken from `y`, of
    the queue's element type, moves to the back of the queue, as `vec_push`
    stores it (`Pushed`): its addresses leave the owned trees (`y`'s slot is
    empty) and join the channel's payload, which owns them (`BlkOwn`: they
    were in no other owned tree and no payload), as `locked_new`'s do
    (`rhs_lockNew`). -/
theorem chanSend_pres {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {k : Nat} {t s u : Ty} {c d : Nat}
    {es : List Val} {v : Val} {D : List Dep} (post : RhsPost m m1 Γ Γ1 F) (pu : Pushed m1 Γ1 s v D)
    (ht : t.undtor = .prod (.vec s) .int)
    (hk : m1.blk k = some ⟨t, .lock, some (.pair (.node u c d es) (.int 0))⟩)
    (hnv : ¬ HasView m1.blk k) :
    RhsPost m { m1 with blk := upd m1.blk k (some ⟨t, .lock,
      some (.pair (.node u c d (es ++ [v])) (.int 0))⟩) } Γ Γ1 F := by
  obtain ⟨_, _, hpay, _⟩ := post.inv.blocks k _ hk
  obtain ⟨hwp0, hshp0⟩ := hpay _ rfl
  have hwp : WFv (.prod (.vec s) .int) (.pair (.node u c d es) (.int 0)) := ht ▸ hwp0.undtor
  have hshp : SharesOK m1 (.prod (.vec s) .int) (.pair (.node u c d es) (.int 0)) :=
    ht ▸ SharesOK.undtor_iff.mpr hshp0
  obtain ⟨_, hnd, _⟩ := post.inv.heap.blk k _ hk
  have hnd0 : (c :: d :: idsL es).Nodup := by
    have : (Val.pair (.node u c d es) (.int 0)).ids.Nodup := hnd
    simpa using this
  have hold : ∀ i ∈ c :: d :: idsL es, PayAddr m1 i :=
    fun i hi' => ⟨k, _, hk, by simpa [Blk.tree] using hi'⟩
  have hw' : WFv (.prod (.vec s) .int) (.pair (.node u c d (es ++ [v])) (.int 0)) := by
    cases hwp with
    | pair hq hfl =>
      cases hq with
      | node hes =>
        refine .pair (.node fun e he => ?_) hfl
        rcases List.mem_append.mp he with he | he
        · exact hes e he
        · rw [List.mem_singleton.mp he]; exact pu.wf
  have hw : WFv t (.pair (.node u c d (es ++ [v])) (.int 0)) := hwp0.rewrap (ht ▸ hw')
  have hids : (Val.pair (.node u c d (es ++ [v])) (.int 0)).ids = (c :: d :: idsL es) ++ v.ids := by
    simp [idsL_append]
  have hnd' : (Val.pair (.node u c d (es ++ [v])) (.int 0)).ids.Nodup := by
    rw [hids]
    exact List.nodup_append.mpr ⟨hnd0, pu.nd, fun i hi' j hj he => by
      subst he; exact pu.np i hj (hold i hi')⟩
  -- A3.2's second cut: the value sent may hold shares, which name blocks
  have hsh' : SharesOK m1 (.prod (.vec s) .int) (.pair (.node u c d (es ++ [v])) (.int 0)) :=
    SharesOK.mk_pair (hshp.fst.node_push pu.sh rfl) hshp.snd
  have hsh : SharesOK m1 t (.pair (.node u c d (es ++ [v])) (.int 0)) :=
    SharesOK.undtor_iff.mp (ht ▸ hsh')
  refine post.trans (setPay_pres post.inv hk hnv hw hnd' (fun i hi' => ?_) hsh)
  rw [hids] at hi'
  rcases List.mem_append.mp hi' with hi' | hi'
  · exact .inl (by simpa using hi')
  · exact .inr ⟨(pu.al i hi').1, (pu.al i hi').2, fun x T hT => pu.dis x T hT i hi', pu.np i hi'⟩

/-- A3.4, `chan_send` on a closed channel: the value taken from `y`, which
    no owner holds and no payload owns (`Pushed`), moves into a fresh lock
    block of the queue's element type, which no share names (Agora #755:
    the marking sweep that ends the step frees it, or marks it for the
    thread to reap; `rhs_lockBlk_post`). -/
theorem chanSendClosed_pres {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {k : Nat} {t s : Ty} {o : Option Val}
    {v : Val} {D : List Dep}
    (post : RhsPost m m1 Γ Γ1 F) (pu : Pushed m1 Γ1 s v D) (ht : t.undtor = .prod (.vec s) .int)
    (hk : m1.blk k = some ⟨t, .lock, o⟩) (hfr : m1.blk m1.nid = none) :
    RhsPost m { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨s, .lock, some v⟩) } Γ Γ1 F := by
  obtain ⟨htok, hvf, _, _, hdk, hng⟩ := post.inv.blocks k _ hk
  replace hvf := hvf.noView (by simp)
  obtain ⟨hso, hsv, hdk'⟩ := chan_elem_blk (o' := some v) ht htok hvf hdk
  have hsg : s.hasGuard = false := by
    have := Ty.hasGuard_undtor t; rw [ht, hng] at this; simpa [Ty.hasGuard] using this
  exact rhs_lockBlk_post post pu hsv hdk' hsg hso hfr

/-- A3.4, **`chan_recv`**: the queue's head `v` moves out of the channel's
    payload, which keeps the rest; `v` is handed over owned, as `some`,
    holding nothing: its addresses were the payload's, and are in no owned
    tree and in no payload any more (`BlkOwn`), as a lock's payload checked
    out is (`acquire_pres`). -/
theorem chanRecv_pres {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {k : Nat} {t s u : Ty}
    {c d f : Nat} {v : Val} {es : List Val} (ht : t.undtor = .prod (.vec s) .int)
    (hk : m.blk k = some ⟨t, .lock, some (.pair (.node u c d (v :: es)) (.int f))⟩)
    (hnv : ¬ HasView m.blk k) :
    RhsPost m { m with blk := upd m.blk k (some ⟨t, .lock,
        some (.pair (.node u c d es) (.int f))⟩) } Γ Γ F ∧
    RhsOut { m with blk := upd m.blk k (some ⟨t, .lock,
        some (.pair (.node u c d es) (.int f))⟩) } Γ ⟨.sum .int s, .own, true, [], [], false, false, false, false⟩
      (.inr v) true := by
  obtain ⟨htok0, hvf0, hpay, _⟩ := hi.blocks k _ hk
  replace hvf0 := hvf0.noView (by simp)
  obtain ⟨hwp0, hshp0⟩ := hpay _ rfl
  have hwp : WFv (.prod (.vec s) .int) (.pair (.node u c d (v :: es)) (.int f)) := ht ▸ hwp0.undtor
  have hshp : SharesOK m (.prod (.vec s) .int) (.pair (.node u c d (v :: es)) (.int f)) :=
    ht ▸ SharesOK.undtor_iff.mpr hshp0
  have htok : (Ty.prod (.vec s) .int).ok = true := ht ▸ Ty.ok_undtor htok0
  have hvf : (Ty.prod (.vec s) .int).holdsView = false := by
    have := Ty.holdsView_undtor t; rw [ht, hvf0] at this; exact this
  obtain ⟨_, hnd, hall⟩ := hi.heap.blk k _ hk
  have hnd0 : (c :: d :: (v.ids ++ idsL es)).Nodup := by
    have : (Val.pair (.node u c d (v :: es)) (.int f)).ids.Nodup := hnd
    simpa using this
  have hall0 : ∀ i ∈ c :: d :: (v.ids ++ idsL es), m.alloc i = true ∧ i < m.nid ∧
      (∀ x T, OwnedAt m x T → i ∉ T.ids) ∧
      ∀ k' bl', k' ≠ k → m.blk k' = some bl' → i ∉ bl'.tree.ids :=
    fun i hi' => hall i (by simpa [Blk.tree] using hi')
  have hwv : WFv s v ∧ WFv (.prod (.vec s) .int) (.pair (.node u c d es) (.int f)) := by
    cases hwp with
    | pair hq hfl =>
      cases hq with
      | node hes =>
        exact ⟨hes v (List.mem_cons_self ..), .pair (.node fun e he => hes e (List.mem_cons_of_mem _ he)) hfl⟩
  have hsub : (c :: d :: idsL es).Sublist (c :: d :: (v.ids ++ idsL es)) :=
    ((List.sublist_append_right v.ids (idsL es)).cons_cons d).cons_cons c
  have hpost := setPay_pres (F := F) hi hk hnv (hwp0.rewrap (ht ▸ hwv.2)) (by simpa using hnd0.sublist hsub)
    (fun i hi' => Or.inl (by simpa using hsub.subset (by simpa using hi')))
    (SharesOK.undtor_iff.mp (ht ▸
      SharesOK.mk_pair (hshp.fst.node_sub (fun e he => List.mem_cons_of_mem _ he) rfl) hshp.snd))
  refine ⟨hpost, ?_⟩
  have hso : s.ok = true := by simp [Ty.ok] at htok; simp_all
  have hsv : s.holdsView = false := by simpa [Ty.holdsView] using hvf
  have hdv : (v.ids ++ idsL es).Nodup := (List.nodup_cons.mp (List.nodup_cons.mp hnd0).2).2
  have hin0 : ∀ i ∈ v.ids, i ∈ c :: d :: (v.ids ++ idsL es) := fun i hi' => by simp [hi']
  -- A3.2's second cut: the head may hold shares, which name blocks
  have hshv : SharesOK { m with blk := upd m.blk k (some ⟨t, .lock,
      some (.pair (.node u c d es) (.int f))⟩) } (.sum .int s) (.inr v) :=
    SharesOK.mk_inr ((hshp.fst.elem (List.mem_cons_self ..)).grow (BlkLe.setLock hk _))
  refine out_ownNoView (by simp [Ty.ok, hso, Ty.sliceFlat_of_flat (Ty.viewsFlat_of_noView hsv)]) (by simp [Ty.holdsView, hsv]) hshv rfl
    (.inr hwv.1) (by simpa using (List.nodup_append.mp hdv).1)
    (fun i hi' => ⟨(hall0 i (hin0 i (by simpa using hi'))).1, (hall0 i (hin0 i (by simpa using hi'))).2.1⟩)
    (fun x U hU i hi' => (hall0 i (hin0 i (by simpa using hi'))).2.2.1 x U hU) ?_
  intro i hi' ⟨k', bl, hk', hik⟩
  have hiv : i ∈ v.ids := by simpa using hi'
  by_cases he : k' = k
  · subst he
    simp only [upd, ite_true, Option.some.injEq] at hk'
    subst hk'
    have hik' : i ∈ c :: d :: idsL es := by simpa [Blk.tree] using hik
    simp only [List.nodup_cons, List.mem_cons, List.mem_append, not_or] at hnd0
    rcases List.mem_cons.mp hik' with rfl | hik'
    · exact hnd0.1.2.1 hiv
    rcases List.mem_cons.mp hik' with rfl | hik'
    · exact hnd0.2.1.1 hiv
    · exact (List.nodup_append.mp hdv).2.2 i hiv i hik' rfl
  · have hk'' : m.blk k' = some bl := by simpa [upd, he] using hk'
    exact (hall0 i (hin0 i hiv)).2.2.2 k' bl he hk'' hik

/-- A3.4, `chan_close`: the flag is set; the payload's addresses stay as
    they were (the flag owns none). -/
theorem chanClose_pres {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {k : Nat} {t : Ty} {q : Val}
    {f : Nat} (hk : m.blk k = some ⟨t, .lock, some (.pair q (.int f))⟩) (hnv : ¬ HasView m.blk k) :
    RhsPost m { m with blk := upd m.blk k (some ⟨t, .lock, some (.pair q (.int 1))⟩) } Γ Γ F ∧
    RhsOut { m with blk := upd m.blk k (some ⟨t, .lock, some (.pair q (.int 1))⟩) } Γ intE (.int 0) false := by
  obtain ⟨_, _, hpay, _⟩ := hi.blocks k _ hk
  obtain ⟨hwp, hshp⟩ := hpay _ rfl
  obtain ⟨_, hnd, _⟩ := hi.heap.blk k _ hk
  have hw : WFv t (.pair q (.int 1)) := by
    refine hwp.rewrap ?_
    have hwu := hwp.undtor; have hnd := Ty.undtor_ne t; have hnd_mu := Ty.undtor_notMu t
    generalize t.undtor = t' at hwu hnd hnd_mu ⊢
    cases hwu with
    | pair hq hfl => cases hfl.int_inv; exact .pair hq .int
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  have hnd' : (Val.pair q (.int 1)).ids.Nodup := by
    have : (Val.pair q (.int f)).ids.Nodup := hnd
    simpa using this
  -- the flag holds no share
  have hsh : SharesOK m t (.pair q (.int 1)) := fun u k' p ha => by
    rw [← ArcIn.undtor_iff] at ha
    have hshp' : SharesOK m t.undtor (.pair q (.int f)) := SharesOK.undtor_iff.mpr hshp
    have hnd := Ty.undtor_ne t; have hnd_mu := Ty.undtor_notMu t
    generalize t.undtor = t' at ha hshp' hnd hnd_mu
    cases ha with
    | fst ha => exact hshp' u k' p (.fst ha)
    | snd ha => exact ha.not_int.elim
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  exact ⟨setPay_pres hi hk hnv hw hnd' (fun i hi' => Or.inl (by simpa using hi')) hsh, intE_out _⟩

/-- A3.2's second cut, **`locked_restore`**: the tree taken from `y`, of the
    lock's payload type, moves back into the block, whose payload is out (so
    no view of it lives): its addresses leave the owned trees and become the
    block's payload, which owns them, as `chan_send`'s do (`chanSend_pres`);
    its shares name blocks (`Pushed`). -/
theorem lockRestore_pres {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {k : Nat} {t : Ty} {v : Val}
    {D : List Dep} (post : RhsPost m m1 Γ Γ1 F) (pu : Pushed m1 Γ1 t v D)
    (hk : m1.blk k = some ⟨t, .lock, none⟩) :
    RhsPost m { m1 with blk := upd m1.blk k (some ⟨t, .lock, some v⟩) } Γ Γ1 F :=
  post.trans (setPay_pres post.inv hk (post.inv.heap.views.noView hk) pu.wf pu.nd
    (fun i hi' => .inr ⟨(pu.al i hi').1, (pu.al i hi').2, fun x T hT => pu.dis x T hT i hi', pu.np i hi'⟩)
    pu.sh)

/-! ### A3.2: taking a lock -/

/-- A tree of a type that holds no view, other than an integer, is owned. -/
theorem Ty.owning_of {t : Ty} (ht : t ≠ .int) (hvf : t.holdsView = false) : t.owning = true := by
  cases t <;> simp_all [Ty.owning, Ty.holdsView]

theorem WFv.owns_of {t : Ty} {v : Val} (hw : WFv t v) (ht : t ≠ .int) (hvf : t.holdsView = false) :
    v.owns = true :=
  hw.owns (Ty.owning_of ht hvf)

/-- **Taking a lock** (`withLock`): block `k`'s payload `v`, a `t`, is
    checked out.  The block keeps no payload (it stays a lock block of its
    type), and `v` is handed over as `lockE t`'s value: owned (an integer is
    a plain integer), holding nothing (it views nothing), its addresses in
    no owned tree and in no payload any more (`BlkOwn`). -/
theorem acquire_pres {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {k : Nat} {t : Ty} {v : Val}
    (hk : m.blk k = some ⟨t, .lock, some v⟩) (hnv : ¬ HasView m.blk k) (T : Nat → Bool) :
    RhsPost m { m with blk := upd m.blk k (some ⟨t, .lock, none⟩), taken := T } Γ Γ F ∧
    RhsOut { m with blk := upd m.blk k (some ⟨t, .lock, none⟩), taken := T } Γ (lockE t) v v.owns := by
  obtain ⟨htok, hvf, hpay, _, hdfk⟩ := hi.blocks k _ hk
  replace hvf := hvf.noView (by simp)
  obtain ⟨hwv, hshv⟩ := hpay v rfl
  have hb : BlkLe m.blk (upd m.blk k (some ⟨t, .lock, none⟩)) := BlkLe.setLock hk none
  obtain ⟨hkey, hnd, hall⟩ := hi.heap.blk k _ hk
  have hcases : ∀ k' bl, upd m.blk k (some ⟨t, .lock, none⟩) k' = some bl →
      (k' = k ∧ bl = ⟨t, .lock, none⟩) ∨ (k' ≠ k ∧ m.blk k' = some bl) := by
    intro k' bl h
    by_cases he : k' = k
    · subst he; simp [upd] at h; exact Or.inl ⟨rfl, h.symm⟩
    · exact Or.inr ⟨he, by simpa [upd, he] using h⟩
  have hbo : BlkOwn { m with blk := upd m.blk k (some ⟨t, .lock, none⟩), taken := T } := by
    intro k' bl hk'
    rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨hne, h⟩
    · exact ⟨hkey, List.nodup_nil, fun i hi => by simp [Blk.tree] at hi⟩
    · obtain ⟨hkey', hnd', hall'⟩ := hi.heap.blk k' bl h
      refine ⟨hkey', hnd', fun i hi' => ?_⟩
      obtain ⟨ha, hlt, hsl, hoth⟩ := hall' i hi'
      refine ⟨ha, hlt, hsl, fun k'' bl'' hk'' h'' => ?_⟩
      rcases hcases k'' bl'' h'' with ⟨rfl, rfl⟩ | ⟨_, h2⟩
      · simp [Blk.tree]
      · exact hoth k'' bl'' hk'' h2
  have hheap : HeapOK { m with blk := upd m.blk k (some ⟨t, .lock, none⟩), taken := T } :=
    HeapOK.mono hi.heap rfl (fun _ h => h) (Nat.le_refl _) hbo (hi.heap.views.setLock hk hnv _)
  have hB : BlocksIn { m with blk := upd m.blk k (some ⟨t, .lock, none⟩), taken := T } := fun k' bl hk' => by
    rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨_, h⟩
    · exact ⟨htok, Or.inl hvf, fun p hp => (by cases hp), Or.inl rfl, hdfk⟩
    · obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k' bl h
      exact ⟨h1, h2.blkLe hb, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.grow hb⟩, h4⟩
  have hinv : MInv { m with blk := upd m.blk k (some ⟨t, .lock, none⟩), taken := T } Γ := hi.grow rfl hheap (Nat.le_refl _) hb hB
  refine ⟨⟨hinv, rfl, Nat.le_refl _, fun _ => rfl, fun _ _ => rfl, fun _ _ h _ => h, fun _ => rfl,
    fun _ E1 h => ⟨E1, h, rfl, rfl⟩, DKeep.refl _ _, hb⟩, ?_⟩
  by_cases hti : t = .int
  · subst hti
    cases hwv with
    | int =>
      have hE : lockE .int = intE := by simp [lockE]
      rw [hE]
      exact intE_out _
  · have hE : lockE t = ⟨t, .own, true, [], [], false, false, false, false⟩ := by simp [lockE, hti]
    rw [hE, WFv.owns_of hwv hti hvf]
    exact {
      own := rfl
      mode := Or.inl rfl
      live := rfl
      pkgFree i hn := by obtain ⟨_, o, l, hv⟩ := hn.own rfl; exact absurd hv (hwv.noView hvf)
      tyok := htok
      wf := fun _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr
      valOwn := fun _ => ⟨Ty.owning_of hti hvf, hwv, ViewsOK.none hvf _ _, hnd,
        fun i hi => ⟨(hall i hi).1, (hall i hi).2.1⟩, fun x U hU i hi => (hall i hi).2.2.1 x U hU,
        hwv.selfFree_noView hvf, fun i hi ⟨k', bl, hk', hik⟩ => by
          rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨hne, h⟩
          · simp [Blk.tree] at hik
          · exact (hall i hi).2.2.2 k' bl hne h hik⟩
      valBor := fun h => nomatch h
      names := fun _ => DepsNamed.nil _
      held := NamesIn.nil _ (hwv.names_nil hvf)
      pkgs := hwv.pkgsOK_noView hvf
      shares := fun _ => hshv.grow hb }

/-- Agora #610: a `dead` block's payload may be moved out: no view reads it
    (a view reads a lock block's). -/
theorem ViewsAt.setDead {B : Nat → Option Blk} (h : ViewsAt B) {k : Nat} {t : Ty} {o : Option Val}
    (hk : B k = some ⟨t, .dead, o⟩) (o' : Option Val) :
    ViewsAt (upd B k (some ⟨t, .dead, o'⟩)) := by
  intro k' b hk' hv
  by_cases he : k' = k
  · subst he; simp at hk'; subst hk'; cases hv
  · rw [upd_ne _ _ he] at hk'
    obtain ⟨k0, t0, p, rfl, hk0⟩ := h k' _ hk' hv
    have hkn : k0 ≠ k := fun e => by subst e; rw [hk] at hk0; cases hk0
    exact ⟨k0, t0, p, rfl, by rw [upd_ne _ _ hkn]; exact hk0⟩

/-- Agora #610, **reaping an orphan** (`Step.reap`): the `dead` block `k`'s
    payload `v`, of the destructor type `Ty.dtor f u` (Agora #755: or a
    drained `Vec` of such values, `Ty.nest n (.dtor f u)`), is moved out.  The
    block keeps no payload (it stays a `dead` block of its type), and `v` is
    handed over as an owned value of that type that holds nothing (it views
    nothing), its addresses in no owned tree and in no payload any more
    (`BlkOwn`): as a lock's payload is checked out (`acquire_pres`). -/
theorem reap_pres {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {k n f : Nat} {u : Ty} {v : Val}
    (hk : m.blk k = some ⟨Ty.nest n (.dtor f u), .dead, some v⟩) :
    RhsPost m { m with blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } Γ Γ F ∧
    RhsOut { m with blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } Γ
      ⟨Ty.nest n (.dtor f u), .own, true, [], [], false, false, false, false⟩ v true := by
  obtain ⟨htok, hvf, hpay, hcell, hdfk⟩ := hi.blocks k _ hk
  replace hvf := hvf.noView (by simp)
  obtain ⟨hwv, hshv⟩ := hpay v rfl
  have hb : BlkLe m.blk (upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩)) := BlkLe.setDead hk none
  obtain ⟨hkey, hnd, hall⟩ := hi.heap.blk k _ hk
  have hcases : ∀ k' bl, upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) k' = some bl →
      (k' = k ∧ bl = ⟨Ty.nest n (.dtor f u), .dead, none⟩) ∨ (k' ≠ k ∧ m.blk k' = some bl) := by
    intro k' bl h
    by_cases he : k' = k
    · subst he; simp [upd] at h; exact Or.inl ⟨rfl, h.symm⟩
    · exact Or.inr ⟨he, by simpa [upd, he] using h⟩
  have hbo : BlkOwn { m with blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } := by
    intro k' bl hk'
    rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨hne, h⟩
    · exact ⟨hkey, List.nodup_nil, fun i hi => by simp [Blk.tree] at hi⟩
    · obtain ⟨hkey', hnd', hall'⟩ := hi.heap.blk k' bl h
      refine ⟨hkey', hnd', fun i hi' => ?_⟩
      obtain ⟨ha, hlt, hsl, hoth⟩ := hall' i hi'
      refine ⟨ha, hlt, hsl, fun k'' bl'' hk'' h'' => ?_⟩
      rcases hcases k'' bl'' h'' with ⟨rfl, rfl⟩ | ⟨_, h2⟩
      · simp [Blk.tree]
      · exact hoth k'' bl'' hk'' h2
  have hheap : HeapOK { m with blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } :=
    HeapOK.mono hi.heap rfl (fun _ h => h) (Nat.le_refl _) hbo (hi.heap.views.setDead hk _)
  have hB : BlocksIn { m with blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } := fun k' bl hk' => by
    rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨_, h⟩
    · exact ⟨htok, Or.inl hvf, fun p hp => (by cases hp), hcell, hdfk⟩
    · obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k' bl h
      exact ⟨h1, h2.blkLe hb, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.grow hb⟩, h4⟩
  have hinv : MInv { m with blk := upd m.blk k (some ⟨Ty.nest n (.dtor f u), .dead, none⟩) } Γ :=
    hi.grow rfl hheap (Nat.le_refl _) hb hB
  refine ⟨⟨hinv, rfl, Nat.le_refl _, fun _ => rfl, fun _ _ => rfl, fun _ _ h _ => h, fun _ => rfl,
    fun _ E1 h => ⟨E1, h, rfl, rfl⟩, DKeep.refl _ _, hb⟩, ?_⟩
  have hti : Ty.nest n (.dtor f u) ≠ .int := Ty.nest_dtor_ne_int n f u
  exact {
    own := rfl
    mode := Or.inl rfl
    live := rfl
    pkgFree i hn := by obtain ⟨_, o, l, hv⟩ := hn.own rfl; exact absurd hv (hwv.noView hvf)
    tyok := htok
    wf := fun _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr
    valOwn := fun _ => ⟨Ty.owning_of hti hvf, hwv, ViewsOK.none hvf _ _, hnd,
      fun i hi => ⟨(hall i hi).1, (hall i hi).2.1⟩, fun x U hU i hi => (hall i hi).2.2.1 x U hU,
      hwv.selfFree_noView hvf, fun i hi ⟨k', bl, hk', hik⟩ => by
        rcases hcases k' bl hk' with ⟨rfl, rfl⟩ | ⟨hne, h⟩
        · simp [Blk.tree] at hik
        · exact (hall i hi).2.2.2 k' bl hne h hik⟩
    valBor := fun h => nomatch h
    names := fun _ => DepsNamed.nil _
    held := NamesIn.nil _ (hwv.names_nil hvf)
    pkgs := hwv.pkgsOK_noView hvf
    shares := fun _ => hshv.grow hb }

/-- A3.3: a read guard's type, `rguard t` (Agora #837; before,
    `arc (prod (lk t) t)`), is an A2 type that holds no view when its lock's
    is one (Agora #804: whatever destructor value the payload is, when it
    holds no cell share). -/
theorem guardTy_ok {t : Ty} (h : (Ty.lk t).ok = true) (h4 : t.hasCell = false) :
    (Ty.rguard t).ok = true ∧ (Ty.rguard t).holdsView = false :=
  ⟨Ty.ok_rguard_mk h h4, by simpa [Ty.holdsView] using (Ty.ok_lk h).2⟩

/-- Agora #632: what `takel` / `taker` take a payload out of: an enum, or
    one under its destructor type; the value's facts at its type are the
    enum's. -/
theorem take_facts {E : Entry} {a b : Ty} {G : Nat → Prop}
    (hty : E.ty = .sum a b ∨ ∃ f, E.ty = .dtor f (.sum a b) ∧ G f) (hok : E.ty.ok = true) :
    (a.ok = true ∧ b.ok = true) ∧ E.ty ≠ .int ∧ (∀ v, WFv E.ty v → WFv (.sum a b) v) ∧
      (∀ v s x, ViewIn (.sum a b) v s x → ViewIn E.ty v s x) ∧
      (∀ v u k p, ArcIn (.sum a b) v u k p → ArcIn E.ty v u k p) := by
  rcases hty with h | ⟨f, h, _⟩ <;> rw [h] at hok ⊢
  · exact ⟨Ty.ok_sum hok, by simp, fun _ h => h, fun _ _ _ h => h, fun _ _ _ _ h => h⟩
  · refine ⟨Ty.ok_sum (by simp [Ty.ok, Ty.isStruct] at hok; simpa [Ty.ok] using hok), by simp,
      fun _ h => (WFv.dtor_iff.mp h).2, fun _ _ _ h => ViewIn.dtor h, fun _ _ _ _ h => ArcIn.dtor h⟩

/-- AGORA-1408: ... and its payloads are of flat types. -/
theorem take_flat {E : Entry} {a b : Ty} {G : Nat → Prop}
    (hty : E.ty = .sum a b ∨ ∃ f, E.ty = .dtor f (.sum a b) ∧ G f) (hok : E.ty.ok = true) :
    a.viewsFlat = true ∧ b.viewsFlat = true := by
  rcases hty with h | ⟨f, h, _⟩ <;> rw [h] at hok
  · exact Ty.ok_sum_flat hok
  · exact Ty.ok_sum_flat (by simp [Ty.ok, Ty.isStruct] at hok; simpa [Ty.ok] using hok)

/-- `vec_remove y i` (A2-drop.3b: the drain's step, `i = 0`) is a
    `vec_pop` of element `n` moved to the end (`MInv.perm`). -/
theorem rhs_remove {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {t : Ty} (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t)
    (hcan : canDo E.mode .drop) (hyF : y ∉ F) (hno : NoHeld Γ y)
    {t' : Ty} {c d n : Nat} {es : List Val} (hn : n < es.length)
    (hT : m.st y = some ⟨true, some (.node t' c d es)⟩) (hds : DtorSafe Γ .drop t.holdsView y)
    (hof : OwnFree y E) :
    RhsPost m (m.set y ⟨true, some (.node t' c d (es.eraseIdx n))⟩) Γ (kill .drop t.holdsView y Γ) F ∧
    RhsOut (m.set y ⟨true, some (.node t' c d (es.eraseIdx n))⟩) (kill .drop t.holdsView y Γ)
      (popE y E t) es[n] es[n].owns := by
  have hp : es.Perm (es.eraseIdx n ++ [es[n]]) := perm_eraseIdx_append es n hn
  let m1 := m.set y ⟨true, some (.node t' c d (es.eraseIdx n ++ [es[n]]))⟩
  have hT1 : m1.st y = some ⟨true, some (.node t' c d (es.eraseIdx n ++ [es[n]]))⟩ := by simp [m1]
  have hst1 : ∀ o, o ≠ y → m1.st o = m.st o := fun o ho => by simp [m1, upd_ne _ _ ho]
  have hm : E.mode = .own := by
    rcases hcan with h | ⟨b, h, _⟩
    · exact h
    · exact absurd h (hi.noInout y E b hy)
  have popMn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none →
      Eff.drop.kills t.holdsView d.kind = true → d.root ≠ y := by
    intro _ _ _ _ ⟨r, k⟩ _ hb hk; cases k <;> simp_all [Kind.bound, Eff.kills]
  -- (AGORA-374: the reordering in the context the pop leaves, `y` kept: a
  -- dependency on `y` inside an element by its index, which the reordering
  -- would move, ends there.)
  let Γ1 := upd (kill .drop t.holdsView y Γ) y (some E)
  obtain ⟨Ey, hyE, hpg⟩ := hi.perm_gen hanch hyF hT hp (e := .drop) (hv := t.holdsView) popMn
    (HeldSpared.of_none hno .drop _) hds (fun k hk _ i h => by subst h; simp [Eff.kills] at hk)
  rw [hy] at hyE; cases hyE
  have hpm : RhsPost m m1 Γ Γ1 F :=
    ⟨hpg, rfl, Nat.le_refl _,
      fun o => by
        by_cases ho : o = y
        · subst ho; rw [hT1, hT]; rfl
        · rw [hst1 o ho],
      fun o ho => hst1 o (fun h => hyF (h ▸ ho)),
      fun p Ep hp' hrb => by
        have hpy : p ≠ y := fun h => by subst h; rw [hy] at hp'; cases hp'; rw [hm] at hrb; cases hrb
        simp only [Γ1, upd_ne _ _ hpy, A2.kill, hp', Option.map_some]
        rw [killE_rootb hanch hyF _ _ popMn (HeldSpared.of_none hno _ _) hp' hrb],
      fun o => by
        by_cases ho : o = y
        · subst ho; simp [Γ1, hy]
        · simp only [Γ1, upd_ne _ _ ho]; exact kill_dom _ _ _ _,
      fun o E1 h => by
        by_cases ho : o = y
        · subst ho; simp only [Γ1, upd_same, Option.some.injEq] at h; subst h; exact ⟨E, hy, rfl, rfl⟩
        · simp only [Γ1, upd_ne _ _ ho] at h; exact kill_cmode h,
      fun o E' h hd hos hn _ => by
        by_cases ho : o = y
        · subst ho; simp only [Γ1, upd_same, Option.some.injEq] at h; subst h
          exact ⟨_, hy, hd, hos, hn, fun _ h _ => h⟩
        · simp only [Γ1, upd_ne _ _ ho] at h
          exact (DKeep.refl Γ []).kill .drop t.holdsView y o E' h hd hos hn (by simp),
      BlkLe.refl _⟩
  have hy1 : Γ1 y = some E := by simp [Γ1]
  have hno1 : NoHeld Γ1 y := by
    intro p Ep hp' hrb d hd hdr
    have hpy : p ≠ y := fun h => by subst h; rw [hy1] at hp'; cases hp'; rw [hm] at hrb; cases hrb
    obtain ⟨E0, h0, hmo, _⟩ := hpm.cmode p Ep hp'
    have hEp : Ep = E0 := by
      have := hpm.rootb p E0 h0 (hmo ▸ hrb); rw [hp'] at this; cases this; rfl
    subst hEp
    exact hno p Ep h0 hrb d hd hdr
  have hds1 : DtorSafe Γ1 .drop t.holdsView y := by
    intro o Eo ho hd hos
    by_cases hoy : o = y
    · subst hoy; rw [hy1] at ho; cases ho; exact hds _ _ hy hd hos
    · simp only [Γ1, upd_ne _ _ hoy] at ho
      exact (hds.kill .drop t.holdsView y) o Eo ho hd hos
  have hanch1 : RootbAnch Γ1 F := fun p Ep hp' hrb => by
    obtain ⟨E0, h0, hmo, _⟩ := hpm.cmode p Ep hp'
    have := hpm.rootb p E0 h0 (hmo ▸ hrb); rw [hp'] at this; cases this
    exact hanch p _ h0 hrb
  obtain ⟨post, out⟩ := rhs_pop hpm.inv hanch1 hy1 hl hty hcan hyF
    (HeldSpared.of_none hno1 .drop) hT1 hds1 hof
  have hm2 : m1.set y ⟨true, some (.node t' c d (es.eraseIdx n))⟩ =
      m.set y ⟨true, some (.node t' c d (es.eraseIdx n))⟩ :=
    Mem.set_set _ _ _ _
  -- the pop's kill of `Γ1` is the pop's kill of `Γ`
  have hkk : kill .drop t.holdsView y Γ1 = kill .drop t.holdsView y Γ := by
    funext o
    by_cases ho : o = y
    · subst ho; simp [Γ1, A2.kill, hy]
    · simp only [Γ1, A2.kill, upd_ne _ _ ho]
      cases Γ o with
      | none => rfl
      | some Eo => simp only [Option.map_some, Option.some.injEq]; unfold killE; by_cases h : hits .drop t.holdsView y Eo <;> simp [h]
  rw [hkk] at post out
  exact ⟨hpm.trans (hm2 ▸ post), hm2 ▸ out⟩

/-- AGORA-1365: the RhsPost for a split-off: source truncation composed with
    fresh allocation. Returns the post-state memory and context. -/
theorem rhs_splitOff_post {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {t : Ty} (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t)
    (hcan : canDo E.mode .drop) (hyF : y ∉ F) (hhs : ∀ hv, HeldSpared Γ .drop hv y)
    {c d : Nat} {es : List Val} {n : Nat}
    (hT : m.st y = some ⟨true, some (.node t c d es)⟩) (hds : DtorSafe Γ .drop t.holdsView y)
    (hof : OwnFree y E) :
    let mF : Mem := ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c d (es.take n))⟩
    RhsPost m mF Γ (kill .drop t.holdsView y Γ) F := by
  intro mF
  have hsplit : es.take n ++ es.drop n = es := List.take_append_drop n es
  obtain ⟨post0, hwsuf, hsufNodup, hsep⟩ :=
    rhs_truncate_post hi hanch hy hl hty hcan hyF hhs (c := c) (d := d) (pre := es.take n) (suf := es.drop n)
      (by rw [hsplit]; exact hT) hds hof
  let mS : Mem := m.set y ⟨true, some (.node t c d (es.take n))⟩
  let Γ1 : Ctx := kill .drop t.holdsView y Γ
  let mF' : Mem := { mS with alloc := upd (upd mS.alloc mS.nid true) (mS.nid + 1) true, nid := mS.nid + 2 }
  have post1 : RhsPost mS mF' Γ1 Γ1 F := rhs_fresh_alloc_post post0
  have hmF_eq : mF' = mF := by
    simp [mF, mF', mS, Mem.set]
  have postFinal : RhsPost m mF' Γ Γ1 F := post0.trans post1
  simpa [hmF_eq] using postFinal

/-- AGORA-1365: the split-off memory preserves blocks exactly (record update
    changes only alloc/nid; Mem.set changes only st). -/
theorem splitOff_blk_eq {m : Mem} {y : Var} {t : Ty} {c d : Nat} {es : List Val} {n : Nat}
    (mF : Mem) (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c d (es.take n))⟩) : mF.blk = m.blk := by
  subst hmF; rfl

/-- AGORA-1365: for o ≠ y, the split-off memory has the same slot as the original. -/
theorem splitOff_st_ne {m : Mem} {y o : Var} {t : Ty} {c d : Nat} {es : List Val} {n : Nat}
    (mF : Mem) (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c d (es.take n))⟩) (ho : o ≠ y) : mF.st o = m.st o := by
  subst hmF; simp [Mem.set, upd_ne _ _ ho]

/-- AGORA-1365: at y, the split-off memory holds the prefix node. -/
theorem splitOff_st_y {m : Mem} {y : Var} {t : Ty} {c d : Nat} {es : List Val} {n : Nat}
    (mF : Mem) (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c d (es.take n))⟩) : mF.st y = some ⟨true, some (.node t c d (es.take n))⟩ := by
  subst hmF; simp [Mem.set]

/-- AGORA-1365: NamesIn for the fresh suffix node. Lifts from the old full node
    via `namesL_drop_subset`. -/
theorem splitOff_namesIn {m : Mem} {Γ : Ctx} {y : Var} {E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (hy : Γ y = some E) (hl : E.live = true)
    (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩) :
    NamesIn (Val.node t m.nid (m.nid + 1) (es.drop n)) E.held := by
  have hHeldOld : NamesIn (Val.node t c0 d0 es) E.held := hi.held y E _ _ hy hl hT rfl
  intro c hc
  simp [Val.names] at hc
  have hcOld : c ∈ namesL es := namesL_drop_subset hc
  simpa [Val.names] using hHeldOld c hcOld

/-- AGORA-1365: PkgsOK for the fresh suffix node. Lifts package subvalues from
    the suffix into the old full node via `List.mem_of_mem_drop`. -/
theorem splitOff_pkgsOK {m : Mem} {Γ : Ctx} {y : Var} {E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (_hy : Γ y = some E)
    (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩) :
    PkgsOK (Val.node t m.nid (m.nid + 1) (es.drop n)) := by
  have hPkOld : PkgsOK (Val.node t c0 d0 es) := hi.pkgs y _ _ hT rfl
  intro fs te ms e cs hs
  rcases hs.cases' with (h | ⟨e', hc, hs'⟩)
  · cases h
  · cases hc with
    | elem he =>
      have heOld : e' ∈ es := List.mem_of_mem_drop he
      apply hPkOld fs te ms e cs
      exact Sub.child heOld hs'

/-- AGORA-1365: SharesOK for the fresh suffix node. Uses `SharesOK.node_sub`
    with the exact block equality from the memory construction. -/
theorem splitOff_sharesOK {m mF : Mem} {Γ : Ctx} {y : Var} {E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (hy : Γ y = some E) (hty : E.ty = .vec t)
    (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩)
    (hblkEq : mF.blk = m.blk) :
    SharesOK mF (.vec t) (Val.node t m.nid (m.nid + 1) (es.drop n)) := by
  have hshT : SharesOK m (.vec t) (Val.node t c0 d0 es) := by
    have := hi.shares y E _ _ hy hT rfl rfl; rwa [hty] at this
  exact hshT.node_sub (t2 := t) (c' := m.nid) (d' := m.nid + 1) (es' := es.drop n)
    (fun x hx => List.mem_of_mem_drop hx) hblkEq

/-- AGORA-1365: WFv for the fresh suffix node. -/
theorem splitOff_wfv {m : Mem} {t : Ty} {es : List Val} {n : Nat}
    (hwsuf : ∀ x ∈ es.drop n, WFv t x) :
    WFv (.vec t) (Val.node t m.nid (m.nid + 1) (es.drop n)) :=
  WFv.node hwsuf

/-- AGORA-1365: ids.Nodup for the fresh suffix node. Fresh addresses m.nid and
    m.nid+1 are distinct from each other and from all suffix ids (which are
    bounded by m.nid from the old heap). -/
theorem splitOff_idsNodup {m : Mem} {Γ : Ctx} {y : Var} {_E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩)
    (hsufNodup : (idsL (es.drop n)).Nodup) :
    (Val.node t m.nid (m.nid + 1) (es.drop n)).ids.Nodup := by
  rw [ids_node]
  have hFreshNe : m.nid ≠ m.nid + 1 := by omega
  have hsplit : es.take n ++ es.drop n = es := List.take_append_drop n es
  have hNotMem1 : m.nid ∉ idsL (es.drop n) := by
    intro hmem
    have hmemOld : m.nid ∈ (Val.node t c0 d0 es).ids := by
      rw [ids_node, ← hsplit, idsL_append]
      exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_right _ hmem))
    have hlt := (hi.heap.alloc y _ hT _ hmemOld).2
    omega
  have hNotMem2 : m.nid + 1 ∉ idsL (es.drop n) := by
    intro hmem
    have hmemOld : m.nid + 1 ∈ (Val.node t c0 d0 es).ids := by
      rw [ids_node, ← hsplit, idsL_append]
      exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_right _ hmem))
    have hlt := (hi.heap.alloc y _ hT _ hmemOld).2
    omega
  exact List.nodup_cons.mpr ⟨by
    intro h; rcases List.mem_cons.mp h with (h1 | h2)
    · exact hFreshNe h1
    · exact hNotMem1 h2,
    List.nodup_cons.mpr ⟨hNotMem2, hsufNodup⟩⟩

/-- AGORA-1365: SelfFree for the fresh suffix node. Delegates to the committed
    `selfFree_fresh_suffix` lemma. -/
theorem splitOff_selfFree {m : Mem} {Γ : Ctx} {y : Var} {E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t)
    (hos : E.mode.ownSlot = true)
    (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩) (hof : OwnFree y E) :
    SelfFree (Val.node t m.nid (m.nid + 1) (es.drop n)) := by
  obtain ⟨T, hT', hwT, hvsT⟩ := hi.own_val hy hl hos
  rw [hT] at hT'; cases hT'
  rw [hty] at hwT hvsT
  have hwes : ∀ x ∈ es, WFv t x := fun x hx => hwT.elem rfl hx
  have hwOld : WFv (.vec t) (Val.node t c0 d0 es) := WFv.node hwes
  have hsfOld : SelfFree (Val.node t c0 d0 es) :=
    hi.selfOwn y E _ hy hT (Or.inl ⟨hl, hof⟩)
  exact selfFree_fresh_suffix hi hT hwOld hvsT hsfOld

/-- AGORA-1365: NameOK for the result entry `popE y E (.vec t)` in the killed
    context. Both the original entry and the result entry have `vdeps = E.held`
    (ownSlot = true, path = []), so `hi.names` + `.kill` applies directly. -/
theorem splitOff_nameOK {m : Mem} {Γ : Ctx} {y : Var} {E : Entry} {t : Ty}
    (hi : MInv m Γ) (hy : Γ y = some E) (hl : E.live = true) (hnint : E.ty ≠ .int)
    (hos : E.mode.ownSlot = true) :
    NameOK (kill .drop t.holdsView y Γ) (popE y E (.vec t)) := by
  have hNameOK : NameOK Γ E := hi.names y E hy hl (Or.inl hnint)
  have hkill : NameOK (kill .drop t.holdsView y Γ) (killE .drop t.holdsView y E) := hNameOK.kill _ _ _
  -- killE only changes `live`; vdeps unchanged. Both E and popE have vdeps = E.held.
  have hkill_vdeps : (killE .drop t.holdsView y E).vdeps = E.vdeps := by
    by_cases h : hits .drop t.holdsView y E
    · simp [killE, h, Entry.vdeps]
    · simp [killE, h, Entry.vdeps]
  have hpop_vdeps : (popE y E (.vec t)).vdeps = E.vdeps := by
    calc
      (popE y E (.vec t)).vdeps = E.held := by simp [Entry.vdeps, popE, Mode.ownSlot]
      _ = E.vdeps := by
        rw [Entry.vdeps, hos]
        simp
  rw [NameOK, hkill_vdeps] at hkill
  rw [NameOK, hpop_vdeps]
  exact hkill

/-- AGORA-1365: Every id in the fresh suffix node is allocated in mF and bounded
    by mF.nid. -/
theorem splitOff_allocBounds {m mF : Mem} {Γ : Ctx} {y : Var} {_E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩)
    (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c0 d0 (es.take n))⟩) :
    ∀ i ∈ (Val.node t m.nid (m.nid + 1) (es.drop n)).ids, mF.alloc i = true ∧ i < mF.nid := by
  have hmF_nid : mF.nid = m.nid + 2 := by rw [hmF]; rfl
  have hsplit : es.take n ++ es.drop n = es := List.take_append_drop n es
  have hids : (Val.node t m.nid (m.nid + 1) (es.drop n)).ids = m.nid :: (m.nid + 1) :: idsL (es.drop n) := by
    simp [ids_node]
  intro i hiMem
  rw [hids] at hiMem
  rcases List.mem_cons.mp hiMem with (rfl | hmem')
  · rw [hmF]; simp [Mem.set]
  · rcases List.mem_cons.mp hmem' with (rfl | hmem'')
    · rw [hmF]; simp [Mem.set]
    · have hmemOld : i ∈ (Val.node t c0 d0 es).ids := by
        rw [ids_node, ← hsplit, idsL_append]
        exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_right _ hmem''))
      obtain ⟨ha, hlt⟩ := hi.heap.alloc y _ hT i hmemOld
      have hallocEq : mF.alloc i = m.alloc i := by
        rw [hmF]; simp [Mem.set]
        rw [upd_ne _ _ (by omega), upd_ne _ _ (by omega)]
      rw [hallocEq, hmF_nid]
      exact ⟨ha, by omega⟩

/-- AGORA-1365: No id in the fresh suffix node is a pay address in mF.
    Transfers PayAddr mF to PayAddr m via block equality, then uses the old
    heap bound i < m.nid to contradict fresh addresses. -/
theorem splitOff_payAddr {m mF : Mem} {Γ : Ctx} {F : List Var} {y : Var} {_E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (_hpost : RhsPost m mF Γ (kill .drop t.holdsView y Γ) F)
    (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩)
    (_hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c0 d0 (es.take n))⟩)
    (hblkEq : mF.blk = m.blk) :
    ∀ i ∈ (Val.node t m.nid (m.nid + 1) (es.drop n)).ids, ¬ PayAddr mF i := by
  have hsplit : es.take n ++ es.drop n = es := List.take_append_drop n es
  have hids : (Val.node t m.nid (m.nid + 1) (es.drop n)).ids = m.nid :: (m.nid + 1) :: idsL (es.drop n) := by
    simp [ids_node]
  intro i hiMem
  rw [hids] at hiMem
  rcases List.mem_cons.mp hiMem with (rfl | hmem')
  · intro hp
    -- Transfer PayAddr mF (m.nid) to PayAddr m (m.nid) via block equality
    rw [PayAddr, hblkEq] at hp
    obtain ⟨k, bl, hk, hik⟩ := hp
    have hlt := ((hi.heap.blk k bl hk).2.2 (m.nid) hik).2.1
    omega
  · rcases List.mem_cons.mp hmem' with (rfl | hmem'')
    · intro hp
      rw [PayAddr, hblkEq] at hp
      obtain ⟨k, bl, hk, hik⟩ := hp
      have hlt := ((hi.heap.blk k bl hk).2.2 (m.nid + 1) hik).2.1
      omega
    · have hmemOld : i ∈ (Val.node t c0 d0 es).ids := by
        rw [ids_node, ← hsplit, idsL_append]
        exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_right _ hmem''))
      have hnotPay := hi.heap.notPay hT hmemOld
      intro hp
      apply hnotPay
      rw [PayAddr, hblkEq] at hp
      exact hp

/-- AGORA-1365: Characterizes `OwnedAt mF x U` in terms of the original memory. -/
theorem splitOff_ownedAt_cases {m mF : Mem} {y : Var} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c0 d0 (es.take n))⟩)
    {x : Var} {U : Val} (hU : OwnedAt mF x U) :
    (x = y ∧ U = Val.node t c0 d0 (es.take n)) ∨ (x ≠ y ∧ OwnedAt m x U) := by
  have hst_ne : ∀ o, o ≠ y → mF.st o = m.st o := by
    intro o ho; rw [hmF]; simp [Mem.set, upd_ne _ _ ho]
  have hst_y : mF.st y = some ⟨true, some (.node t c0 d0 (es.take n))⟩ := by
    rw [hmF]; simp [Mem.set]
  by_cases hxy : x = y
  · -- hU : OwnedAt mF x U, which is mF.st x = some ⟨true, some U⟩
    -- Using hxy and hst_y, this gives U = prefix node
    unfold OwnedAt at hU
    rw [hxy] at hU
    rw [hst_y] at hU
    simp at hU
    obtain ⟨_, rfl⟩ := hU
    exact Or.inl ⟨hxy, rfl⟩
  · have hstEq : mF.st x = m.st x := hst_ne x hxy
    unfold OwnedAt at hU
    rw [hstEq] at hU
    -- hU is now definitionally OwnedAt m x U again
    exact Or.inr ⟨hxy, hU⟩

/-- AGORA-1365: The fresh suffix node's ids are disjoint from all other owned
    trees in mF. Uses `splitOff_ownedAt_cases` for the case split. -/
theorem splitOff_disjoint {m mF : Mem} {Γ : Ctx} {y : Var} {_E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩)
    (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c0 d0 (es.take n))⟩)
    (hsep : ∀ i ∈ idsL (es.drop n), i ∉ (Val.node t c0 d0 (es.take n)).ids) :
    ∀ x U, OwnedAt mF x U → ∀ i ∈ (Val.node t m.nid (m.nid + 1) (es.drop n)).ids, i ∉ U.ids := by
  have hsplit : es.take n ++ es.drop n = es := List.take_append_drop n es
  have hids : (Val.node t m.nid (m.nid + 1) (es.drop n)).ids = m.nid :: (m.nid + 1) :: idsL (es.drop n) := by
    simp [ids_node]
  intro x U hU i hiMem
  rw [hids] at hiMem
  rcases splitOff_ownedAt_cases hmF hU with (⟨hxy, hUeq⟩ | ⟨hxne, hUold⟩)
  · -- hxy : x = y, hUeq : U = prefix node
    rw [hUeq]
    rcases List.mem_cons.mp hiMem with (rfl | hmem')
    · -- i = m.nid; show m.nid ∉ (prefix node).ids
      rw [ids_node]
      -- Goal: m.nid ∉ c0 :: d0 :: idsL (es.take n)
      simp only [List.mem_cons, not_or]
      refine ⟨?_, ?_, ?_⟩
      · -- m.nid ≠ c0
        intro heq; have hlt := (hi.heap.alloc y _ hT c0 (by simp [ids_node])).2; omega
      · -- m.nid ≠ d0
        intro heq; have hlt := (hi.heap.alloc y _ hT d0 (by simp [ids_node])).2; omega
      · -- m.nid ∉ idsL (es.take n)
        intro hmem
        have hmemOld : m.nid ∈ (Val.node t c0 d0 es).ids := by
          rw [ids_node, ← hsplit, idsL_append]
          exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_left _ hmem))
        have hlt := (hi.heap.alloc y _ hT _ hmemOld).2; omega
    · rcases List.mem_cons.mp hmem' with (rfl | hmem'')
      · -- i = m.nid + 1
        rw [ids_node]
        simp only [List.mem_cons, not_or]
        refine ⟨?_, ?_, ?_⟩
        · intro heq; have hlt := (hi.heap.alloc y _ hT c0 (by simp [ids_node])).2; omega
        · intro heq; have hlt := (hi.heap.alloc y _ hT d0 (by simp [ids_node])).2; omega
        · intro hmem
          have hmemOld : m.nid + 1 ∈ (Val.node t c0 d0 es).ids := by
            rw [ids_node, ← hsplit, idsL_append]
            exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_left _ hmem))
          have hlt := (hi.heap.alloc y _ hT _ hmemOld).2; omega
      · -- i ∈ idsL (es.drop n); use hsep
        rw [ids_node]
        simp only [List.mem_cons, not_or]
        refine ⟨?_, ?_, ?_⟩
        · intro heq
          have hcontra := hsep i hmem''
          rw [heq] at hcontra
          have hmem : c0 ∈ (Val.node t c0 d0 (es.take n)).ids := by simp [ids_node]
          exact hcontra hmem
        · intro heq
          have hcontra := hsep i hmem''
          rw [heq] at hcontra
          have hmem : d0 ∈ (Val.node t c0 d0 (es.take n)).ids := by simp [ids_node]
          exact hcontra hmem
        · intro hmem
          exact hsep i hmem'' (by simp [ids_node, hmem])
  · rcases List.mem_cons.mp hiMem with (rfl | hmem')
    · intro hmem
      have hlt := (hi.heap.alloc x U hUold m.nid hmem).2
      omega
    · rcases List.mem_cons.mp hmem' with (rfl | hmem'')
      · intro hmem
        have hlt := (hi.heap.alloc x U hUold (m.nid + 1) hmem).2
        omega
      · have hmemOld : i ∈ (Val.node t c0 d0 es).ids := by
          rw [ids_node, ← hsplit, idsL_append]
          exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_right _ hmem''))
        intro hmemU
        exact hi.heap.disj y x _ U (Ne.symm hxne) hT hUold i hmemOld hmemU

/-- AGORA-1365: ViewIn lift from the fresh suffix node to the old full node. -/
theorem splitOff_viewIn_lift {m : Mem} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat} (s : Ty) (v : Val)
    (hin : ViewIn (.vec t) (Val.node t m.nid (m.nid + 1) (es.drop n)) s v) :
    ViewIn (.vec t) (Val.node t c0 d0 es) s v := by
  cases hin with
  | child he hv => exact ViewIn.child (List.mem_of_mem_drop he) hv

/-- AGORA-1365: VKeep from m to mF for deps not rooted at y.
    Uses `rootKeep_frame` directly from m to mF with the slot relation. -/
theorem splitOff_vkeep {m mF : Mem} {Γ : Ctx} {F : List Var} {y : Var} {E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    (hpost : RhsPost m mF Γ (kill .drop t.holdsView y Γ) F)
    (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c0 d0 (es.take n))⟩)
    (hy : Γ y = some E) (hl : E.live = true) (hnint : E.ty ≠ .int)
    (dep : Dep) (hd : dep ∈ E.held) (hne : dep.root ≠ y) :
    VKeep m mF dep := by
  have hst_ne : ∀ o, o ≠ y → mF.st o = m.st o := by
    intro o ho; rw [hmF]; simp [Mem.set, upd_ne _ _ ho]
  have hroot : dep.root ∈ roots E.held := List.mem_map_of_mem hd
  obtain ⟨Er, hEr, hroot'⟩ := wf_held hi hy hl hnint dep.root hroot
  have hsame : mF.st dep.root = m.st dep.root := hst_ne _ hne
  have hrootKeep : RootKeep m mF dep.root := by
    refine rootKeep_frame (m' := mF) hi hanch hpost.frz hEr hroot' hsame ?_
    exact hpost.blk
  exact hrootKeep.vkeep hpost.blk

/-- AGORA-1365: ViewsOK for the fresh suffix node. -/
theorem splitOff_viewsOK {m mF : Mem} {Γ : Ctx} {F : List Var} {y : Var} {E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t) (hos : E.mode.ownSlot = true)
    (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩) (hof : OwnFree y E)
    (hpost : RhsPost m mF Γ (kill .drop t.holdsView y Γ) F)
    (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c0 d0 (es.take n))⟩) :
    ViewsOK mF (.vec t) (Val.node t m.nid (m.nid + 1) (es.drop n)) E.held := by
  have hnint : E.ty ≠ .int := by rw [hty]; simp
  obtain ⟨T, hT', hwT, hvsT⟩ := hi.own_val hy hl hos
  rw [hT] at hT'; cases hT'
  rw [hty] at hwT hvsT
  refine ViewsOK.keep_noSelf (x := y) (τ := .vec t) (τ' := .vec t)
    (T := Val.node t c0 d0 es) (U := Val.node t m.nid (m.nid + 1) (es.drop n)) (H := E.held)
    (splitOff_viewIn_lift (m := m) (t := t) (c0 := c0) (d0 := d0) (es := es) (n := n))
    (hi.held_ne hy hl hnint hof)
    (splitOff_vkeep hi hanch hpost hmF hy hl hnint)
    hvsT hpost.blk

/-- AGORA-1365: PkgFreeId frame from m to mF. -/
theorem splitOff_pkgFree_frame {m mF : Mem} {y : Var} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩)
    (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c0 d0 (es.take n))⟩)
    (i : Nat) (h : PkgFreeId m i) : PkgFreeId mF i := by
  have hst_ne : ∀ o, o ≠ y → mF.st o = m.st o := by
    intro o ho; rw [hmF]; simp [Mem.set, upd_ne _ _ ho]
  have hst_y : mF.st y = some ⟨true, some (.node t c0 d0 (es.take n))⟩ := by
    rw [hmF]; simp [Mem.set]
  apply PkgFreeId.frame (x := y) hst_ne ?_ h
  intro T' hT'y fs te ms ev cs hP
  rw [hst_y] at hT'y
  simp at hT'y
  obtain ⟨_, rfl⟩ := hT'y
  refine ⟨Val.node t c0 d0 es, hT, ?_⟩
  rcases hP.cases' with (htop | ⟨e', hc, hP'⟩)
  · cases htop
  · cases hc with
    | elem he =>
      have heOld : e' ∈ es := List.mem_of_mem_take he
      exact Sub.child heOld hP'

/-- AGORA-1365: pkgFree for the fresh suffix node. -/
theorem splitOff_pkgFree {m mF : Mem} {Γ : Ctx} {F : List Var} {y : Var} {E : Entry} {t : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hi : MInv m Γ) (_hanch : RootbAnch Γ F)
    (hy : Γ y = some E) (hl : E.live = true) (_hty : E.ty = .vec t) (hos : E.mode.ownSlot = true)
    (hT : m.st y = some ⟨true, some (.node t c0 d0 es)⟩) (_hof : OwnFree y E)
    (hpost : RhsPost m mF Γ (kill .drop t.holdsView y Γ) F)
    (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t c0 d0 (es.take n))⟩)
    (hwsuf : ∀ x ∈ es.drop n, WFv t x) :
    ∀ i, PkgNames mF (kill .drop t.holdsView y Γ) (popE y E (.vec t))
      (Val.node t m.nid (m.nid + 1) (es.drop n)) i → PkgFreeId mF i := by
  have hse : ∀ i o l, Sub (.view i o l) (Val.node t m.nid (m.nid + 1) (es.drop n)) →
      Sub (.view i o l) (Val.node t c0 d0 es) := by
    intro i o l hv
    rcases hv.cases' with (h | ⟨e', hc, hv'⟩)
    · cases h
    · cases hc with
      | elem he => exact Sub.child (List.mem_of_mem_drop he) hv'
  have hwe : ∀ c, ¬ Sub (.href c) (Val.node t m.nid (m.nid + 1) (es.drop n)) := by
    intro c hsub
    have hnoHref := (WFv.node (c := m.nid) (d := m.nid + 1) hwsuf).noHref (c := c)
    exact hnoHref hsub
  have hcl : CleanLe (kill .drop t.holdsView y Γ) Γ := hpost.clean
  have hfr : ∀ i, PkgFreeId m i → PkgFreeId mF i :=
    splitOff_pkgFree_frame hT hmF
  have hp : (popE y E (.vec t)).mode.ownSlot = true ∨ (popE y E (.vec t)).path = (popE y E (.vec t)).held :=
    Or.inl (by simp [popE, Mode.ownSlot])
  have hh : (popE y E (.vec t)).held = E.held := by simp [popE]
  exact out_views_pkgFree_lift hi hy hl hos hT hse hwe (fun _ _ _ h => by cases h) hcl hfr hp hh

/-- S2b (AGORA-1077): **what a right-hand side leaves, with `x`'s entry
    holding what it held rooted at `y` as rooted at `x`**, where `x` is in an
    owned slot, made by no `letd`, and `y`'s owned slot is empty
    (`MInv.rootTo`); the modes, types and blocks are as they were. -/
theorem RhsPost.rootTo {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} (post : RhsPost m m1 Γ Γ1 F)
    {x y : Var} {E : Entry} (hx : Γ1 x = some E) (hos : E.mode.ownSlot = true) (hdb : E.dbind = false)
    (hy : m1.st y = some ⟨true, Option.none⟩) (hyo : ∃ Ey, Γ1 y = some Ey ∧ Ey.mode.ownSlot = true)
    (hyE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ d ∈ E.held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    RhsPost m m1 Γ (setE Γ1 x (E.rootTo y x)) F := by
  have hrb : E.mode ≠ .rootb := fun h => by rw [h] at hos; cases hos
  refine ⟨post.inv.rootTo hx hos hy hyo hyE, post.nv, post.nid, post.dom, post.frz,
    fun p Ep hp hpm => ?_, fun v => ?_, fun v E1 hv => ?_, fun v E1 hv hd hos1 hn hvs => ?_, post.blk⟩
  · have h1 := post.rootb p Ep hp hpm
    by_cases hpx : p = x
    · subst hpx; rw [hx] at h1; cases h1; exact absurd hpm hrb
    · simp only [setE, upd_ne _ _ hpx]; exact h1
  · by_cases hvx : v = x
    · subst hvx; simp only [setE, upd_same]; rw [← post.cdom v, hx]; rfl
    · simp only [setE, upd_ne _ _ hvx]; exact post.cdom v
  · by_cases hvx : v = x
    · subst hvx; simp only [setE, upd_same, Option.some.injEq] at hv; subst hv
      exact post.cmode v E hx
    · simp only [setE, upd_ne _ _ hvx] at hv; exact post.cmode v E1 hv
  · by_cases hvx : v = x
    · subst hvx; simp only [setE, upd_same, Option.some.injEq] at hv; subst hv
      simp only [Entry.rootTo_dbind] at hd; rw [hdb] at hd; cases hd
    · simp only [setE, upd_ne _ _ hvx] at hv; exact post.dkeep v E1 hv hd hos1 hn hvs

/-- `= x r`'s store and context, from what the right-hand side left
    (`post`, `out`): `x`'s old value is dropped, and `x` takes the new one.
    (Agora #826: `take`'s fresh empty `Vec` goes into its place this way.) -/
theorem assign_post {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var}
    (hanch : RootbAnch Γ F)
    {x : Var} {Ex E : Entry} (hx : Γ x = some Ex) (hxF : x ∉ F) (hno : NoHeld Γ1 x)
    (hmodes : Ex.mode = .own ∧ E.mode = .own ∨ Ex.mode = .inout .replace ∧ E.mode = .own ∨
      Ex.mode = .bor ∧ E.mode = .bor)
    {v : Val} {o : Bool} (post : RhsPost m m1 Γ Γ1 F) (out : RhsOut m1 Γ1 E v o)
    (hdf : E.dtor = false ∧ E.dbind = false) (hty : E.ty = Ex.ty) (hxd : x ∉ roots E.vdeps)
    {sl : Slot} (hsl : m1.st x = some sl)
    {a' : Nat → Bool} (hd : DropSlot m1.alloc sl a') (hpin : NoPin Γ x)
    (hds1 : DtorSafe Γ1 .replace false x) (hfe : FreshE Γ1 E := by fresh_e) :
    RhsPost m ({ m1 with alloc := a' }.set x ⟨o, some v⟩) Γ
      (setE (kill .replace false x Γ1) x { E with mode := Ex.mode }) F := by
  have hanch1 := hanch_of hanch post.cmode post.rootb
  have hpin1 := hpin.of post.cmode post.rootb
  obtain ⟨Ex1, hx1, hm1, ht1⟩ : ∃ Ex1, Γ1 x = some Ex1 ∧ Ex1.mode = Ex.mode ∧ Ex1.ty = Ex.ty := by
    have := post.cdom x; rw [hx] at this
    cases h : Γ1 x with
    | none => rw [h] at this; cases this
    | some Ex1 =>
      obtain ⟨E0, h0, hm, ht⟩ := post.cmode x Ex1 h
      rw [hx] at h0; cases h0
      exact ⟨Ex1, rfl, hm, ht⟩
  have hos : Ex.mode.ownSlot = E.mode.ownSlot := by
    rcases hmodes with ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> rw [h1, h2] <;> rfl
  have hnrb : Ex1.mode ≠ .rootb := by
    rw [hm1]; rcases hmodes with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨h1, _⟩ <;> rw [h1] <;> simp
  let m' := { m1 with alloc := a' }.set x ⟨o, some v⟩
  have hst : ∀ o', o' ≠ x → m'.st o' = m1.st o' := fun o' ho => by simp [m', upd_ne _ _ ho]
  have hheap : HeapOK m' := post.inv.heap.release hsl hd ⟨o, some v⟩ (fun ho T hT => by
    cases hT
    have hown : E.mode = .own := by
      rcases out.mode with h | h
      · exact h
      · have := out.own; rw [h] at this; simp at ho; rw [ho] at this; cases this
    obtain ⟨_, _, _, hnd, hal, hdis, hsf⟩ := out.valOwn hown
    exact ⟨hnd, hal, hdis, hsf.2⟩)
  have hkeepE : E.ty ≠ .int → ∀ dep ∈ E.vdeps, VKeep m1 m' dep ∧ HKeep m1 m' dep := by
    intro hint dep hd'
    have hne : dep.root ≠ x := fun h => hxd (h ▸ List.mem_map_of_mem hd')
    exact keep_notx post.inv hanch1 hxF hst (out.wf hint dep.root (List.mem_map_of_mem hd')) hne
  have hslot : SlotOK m' { E with mode := Ex.mode } ⟨o, some v⟩ := by
    refine SlotOK0.slotOK ⟨by show o = Ex.mode.ownSlot; rw [hos]; exact out.own, fun hown => ?_, fun hbor hl => ?_⟩
    · have hE : E.mode = .own := by
        rcases out.mode with h | h
        · exact h
        · show E.mode = .own; simp only at hown; rw [hos, h] at hown; cases hown
      obtain ⟨ht, hwf, hvs, _⟩ := out.valOwn hE
      refine ⟨ht, fun T hT => by cases hT; exact hwf, fun _ => ⟨v, rfl, hvs.keep fun dep hd' => ?_⟩⟩
      refine (hkeepE (fun h => by rw [h] at ht; cases ht) dep ?_).1
      simp [Entry.vdeps, hE, Mode.ownSlot, hd']
    · have hE : E.mode = .bor := by
        rcases out.mode with h | h
        · simp only at hbor; rw [hos, h] at hbor; cases hbor
        · exact h
      refine ⟨v, rfl, ?_⟩
      show ValOK m' E.ty v E.path E.held
      by_cases hint : E.ty = .int
      · have := out.valBor hE; rw [hint] at this ⊢; obtain ⟨n, rfl⟩ := valOK_int.mp this; exact .int
      · refine (out.valBor hE).keep (fun dep hd' => hkeepE hint dep ?_) (fun dep hd' => hkeepE hint dep ?_)
        · simp [Entry.vdeps, hE, Mode.ownSlot, hd']
        · simp [Entry.vdeps, hE, Mode.ownSlot, hd']
  have hinv : MInv m' (setE (kill .replace false x Γ1) x { E with mode := Ex.mode }) := by
    refine post.inv.change (ox := some { E with mode := Ex.mode }) hanch1 hx1 hxF
      (hpin1.kills _ _) (HeldSpared.of_none hno _ _) hnrb hst hheap rfl
      (fun k hk => by cases k <;> simp [Eff.kills] at hk) ?_ hds1 (fun h => by cases h) (by simp)
      (fun h => absurd rfl h)
      ⟨fun y Ey o' vy hyx hEy hl hs i hn =>
        (post.inv.pkgFree_setFresh out.fresh y Ey o' vy hyx hEy hl.of_killE hs i (hn.ofSt rfl)).of_st rfl,
       fun Ex' o' v' hx' hl hs i hn => by
        cases hx'
        simp only [m', Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq] at hs
        obtain ⟨rfl, rfl⟩ := hs
        refine (out.pkgFree_set post.inv (x := x) i (PkgNames.remode (E' := { E with mode := Ex.mode })
          rfl rfl hos (fun hm => ?_) (hn.ofSt rfl))).of_st rfl
        rcases hmodes with ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> simp only [h1] at hm
        · rcases hm with h | h <;> cases h
        · rcases hm with h | h <;> cases h
        · exact Or.inl h2⟩
      (fun T hT _ => by
        -- AGORA-1179: the new tree is the right-hand side's (`RhsOut.valOwn`)
        simp only [m', Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq] at hT
        obtain ⟨rfl, rfl⟩ := hT
        have hown : E.mode = .own := by
          rcases out.mode with h | h
          · exact h
          · have := out.own; rw [h] at this; cases this
        exact (out.valOwn hown).2.2.2.2.2.2.1)
    refine ⟨⟨o, some v⟩, by simp [m'], out.tyok, hslot, hm1.symm, fun hl hn r hr' => Or.inr ?_,
      by rw [ht1]; exact hty, fun _ hn => ?_, fun _ T hT => ?_, fun T hT => ?_,
      fun _ _ hn d hdd _ => Or.inr ?_, fun hd => absurd hd (by simp [hdf.1]),
      fun hd => absurd hd (by simp [hdf.2]),
      ArmOK.of_dbind (by simp [hdf.2]),
      fun ho T hT => by cases hT; exact (out.shares (by rw [← out.own]; exact ho)).of_blk rfl,
      fun hl hn hb hf => by
        have hEb : E.mode = .bor := by
          rcases hmodes with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨_, h2⟩
          · simp only at hb; rw [h1] at hb; cases hb
          · simp only at hb; rw [h1] at hb; cases hb
          · exact h2
        refine (hfe.mono (fun r Er hr hm => ?_)) hl hn hEb hf
        by_cases hrx : r = x
        · subst hrx; rw [hx1] at hr; cases hr
          refine ⟨{ E with mode := Ex.mode }, by simp, ?_⟩
          show Ex.mode.frame; rw [← hm1]; exact hm
        · exact ⟨killE .replace false x Er, by simp [upd_ne _ _ hrx, A2.kill, hr],
            by rw [killE_mode]; exact hm⟩,
      out.noPkgS rfl, fun _ _ d hdd _ _ => by
        rw [vdeps_mode hos] at hdd
        refine NoReachX.le (ReachLe.kill _ _ _ _) ⟨fun h => hxd (h ▸ List.mem_map_of_mem (f := Dep.root) hdd), ?_⟩
        exact NoHeld.noReach hanch1 hxF hno d.root⟩
    rotate_right
    · rw [vdeps_mode hos] at hdd
      have hr' := List.mem_map_of_mem (f := Dep.root) hdd
      exact ⟨fun h => hxd (h ▸ hr'), kill_root (out.wf hn d.root hr').choose_spec.1
        (out.wf hn d.root hr').choose_spec.2⟩
    · rw [vdeps_mode hos] at hr'
      exact ⟨fun h => hxd (h ▸ hr'), kill_root (out.wf hn r hr').choose_spec.1
        (out.wf hn r hr').choose_spec.2⟩
    · have hnint : E.ty ≠ .int := by
        rcases hn with h | h
        · exact h
        · exact absurd (hm1.trans h) hnrb
      refine (out.names (Or.inl hnint)).transport (fun r Er hrE hr hl' hh' ho' => ?_)
        (by rw [vdeps_mode hos]; exact List.Subset.refl _)
      by_cases hrx : r = x
      · rw [vdeps_mode hos] at hrE; exact absurd (hrx ▸ hrE) hxd
      · exact ⟨Er, by simp [upd_ne _ _ hrx, kill, hr, killE_nil (root_vdeps ho' hh')], hl', hh', rfl, rfl⟩
    · cases hT; exact out.held
    · cases hT; exact out.pkgs
  refine ⟨hinv, post.nv, post.nid, fun y => ?_, fun y hy => ?_, fun p Ep hp hpm => ?_, fun y => ?_,
    fun y E1 h => ?_, (post.dkeep.kill .replace false x).setE
      (fun hd => absurd hd (by simp [hdf.2])), post.blk⟩
  · by_cases hyx : y = x
    · subst hyx; simp; rw [← post.dom y, hsl]; rfl
    · rw [hst y hyx]; exact post.dom y
  · rw [hst y (fun h => hxF (h ▸ hy))]; exact post.frz y hy
  · have hpx : p ≠ x := fun h => by
      subst h; rw [hx] at hp; cases hp
      rcases hmodes with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨h1, _⟩ <;> rw [h1] at hpm <;> cases hpm
    simp only [setE, upd_ne _ _ hpx, kill, post.rootb p Ep hp hpm, Option.map_some]
    rw [killE_rootb hanch1 hxF _ _ (hpin1.kills _ _) (HeldSpared.of_none hno _ _)
      (post.rootb p Ep hp hpm) hpm]
  · by_cases hyx : y = x
    · subst hyx; simp [setE, hx]
    · simp only [setE, upd_ne _ _ hyx]; rw [kill_dom, post.cdom]
  · by_cases hyx : y = x
    · subst hyx
      simp only [setE, upd_same, Option.some.injEq] at h
      subst h
      exact ⟨Ex, hx, rfl, hty⟩
    · simp only [setE, upd_ne _ _ hyx] at h
      obtain ⟨E0, h0, hm0, ht0⟩ := kill_cmode h
      obtain ⟨E00, h00, hm00, ht00⟩ := post.cmode y E0 h0
      exact ⟨E00, h00, hm0.trans hm00, ht0.trans ht00⟩

theorem killE_idem (e : Eff) (hv : Bool) (x : Var) (E : Entry) :
    killE e hv x (killE e hv x E) = killE e hv x E := by
  unfold killE; by_cases h : hits e hv x E <;> simp [h]

/-- Agora #826: the context a take leaves: `y` replaced (as a move kills
    it), then given its fresh empty `Vec`. -/
theorem take_ctx {Γ : Ctx} {y : Var} {E : Entry} {t : Ty} (hty : E.ty = .vec t) :
    setE (kill .replace false y (setE (kill .replace false y Γ) y { E with live := false, dtor := false })) y
        { (⟨.vec t, .own, true, [], [], false, false, false, false⟩ : Entry) with mode := E.mode } =
      setE (kill .replace false y Γ) y ⟨E.ty, E.mode, true, [], [], false, false, false, false⟩ := by
  funext v
  by_cases hv : v = y
  · subst hv; simp [setE, hty]
  · simp only [setE, upd_ne _ _ hv, kill]
    cases Γ v <;> simp [killE_idem]

/-- Agora #826: **a take out of `y`'s place** (`take y`): `y`'s `Vec` moves
    out (`rhs_move`), and a fresh empty `Vec` (`rhs_new`) goes into the
    emptied slot as `= y ( vec_new )` would put it (`assign_post`): one new
    owned tree, `y`'s.  What moved out stays as it was: its addresses are
    older than the fresh ones, and what it holds by name is no `y`. -/
theorem rhs_take {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {t : Ty} (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t)
    (hhv : t.holdsView = false)
    (hcan : canDo E.mode .replace) (hyF : y ∉ F) (hno : NoHeld Γ y) (hpin : NoPin Γ y) (hds : DtorSafe Γ .replace false y)
    (hof : OwnFree y E) {u : Ty} {c d : Nat} {es : List Val} (hT : m.st y = some ⟨true, some (.node u c d es)⟩) :
    RhsPost m (({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 } : Mem).set y
        ⟨true, some (.node u m.nid (m.nid + 1) [])⟩) Γ
      (setE (kill .replace false y Γ) y ⟨E.ty, E.mode, true, [], [], false, false, false, false⟩) F ∧
    RhsOut (({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 } : Mem).set y
        ⟨true, some (.node u m.nid (m.nid + 1) [])⟩)
      (setE (kill .replace false y Γ) y ⟨E.ty, E.mode, true, [], [], false, false, false, false⟩)
      ⟨E.ty, .own, true, [], E.held, false, false, false, false⟩ (.node u c d es) true := by
  have hm : E.mode = .own := by
    rcases hcan with h | ⟨b, h, _⟩
    · exact h
    · exact absurd h (hi.noInout y E b hy)
  -- the element type the slot's tree records is `t`
  have hu : u = t := by
    obtain ⟨T, hT', hw, _⟩ := hi.own_val hy hl (by rw [hm]; rfl)
    rw [hT] at hT'; cases hT'
    rw [hty] at hw; cases hw; rfl
  subst hu
  have hok : (Ty.vec u).ok = true := by have := hi.tyok hy; rwa [hty] at this
  -- the move
  obtain ⟨post1, out1⟩ := rhs_move hi hanch hy hl hm hyF hpin (HeldSpared.of_none hno _ _) hT hds hof
  let m1 := m.set y ⟨true, none⟩
  let Γ1 := setE (kill .replace false y Γ) y { E with live := false, dtor := false }
  have hy1 : Γ1 y = some { E with live := false, dtor := false } := by simp [Γ1, setE]
  have hanch1 : RootbAnch Γ1 F := hanch_of hanch post1.cmode post1.rootb
  -- the fresh `Vec`
  obtain ⟨post2, out2⟩ := rhs_new (F := F) post1.inv hok (es := []) (Or.inl rfl)
  have hds1 : DtorSafe Γ1 .replace false y := (hds.kill _ _ _).setE_off rfl
  have post3 := assign_post hanch1 hy1 hyF (NoHeld.of_rootb hno post1.cmode post1.rootb) (Or.inl ⟨hm, rfl⟩) post2 out2 ⟨rfl, rfl⟩
    (by rw [hty]) (by simp [roots, Entry.vdeps, Mode.ownSlot]) (by simp : _ = some ⟨true, none⟩)
    DropSlot.moved (hpin.of post1.cmode post1.rootb) hds1
  have hmem : ({ ({ m1 with alloc := upd (upd m1.alloc m1.nid true) (m1.nid + 1) true, nid := m1.nid + 2 } : Mem)
      with alloc := upd (upd m1.alloc m1.nid true) (m1.nid + 1) true }.set y ⟨true, some (.node u m1.nid (m1.nid + 1) [])⟩) =
      (({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 } : Mem).set y
        ⟨true, some (.node u m.nid (m.nid + 1) [])⟩) := by
    simp only [m1, Mem.set]; congr 1; funext v; simp only [upd]; split <;> simp [*]
  have hctx := take_ctx (Γ := Γ) (y := y) hty
  simp only at post3
  rw [hmem, hctx] at post3
  refine ⟨post1.trans post3, ?_⟩
  -- what moved out, where the fresh `Vec` now is
  let m3 := (({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 } : Mem).set y
        ⟨true, some (.node u m.nid (m.nid + 1) [])⟩)
  have hal : ∀ i, i < m.nid → m3.alloc i = m.alloc i := fun i hi' => by
    show upd (upd m.alloc m.nid true) (m.nid + 1) true i = m.alloc i
    rw [upd_ne _ _ (by omega), upd_ne _ _ (by omega)]
  have hb3 : m3.blk = m1.blk := rfl
  obtain ⟨_, hwv, _, hnd, hal1, hdis1, hsf, hnp1⟩ := out1.valOwn rfl
  have hnint : E.ty ≠ .int := by rw [hty]; simp
  refine ⟨rfl, Or.inl rfl, rfl, out1.tyok, fun hn r hr => post3.root (out1.wf hn r hr),
    fun _ => ⟨by rw [hty]; rfl, hwv, ViewsOK.none (by rw [hty]; simpa [Ty.holdsView] using hhv) _ _,
      hnd, fun i hi' => ?_, fun x U hU i hi' hiU => ?_, hsf, fun i hi' hp => hnp1 i hi' hp⟩,
    (fun h => by cases h), fun _ => ?_, out1.held, out1.pkgs, (fun _ => (out1.shares rfl).of_blk hb3),
    fun i hn => by
      obtain ⟨_, o, l, hv⟩ := hn.own rfl
      exact absurd hv (hwv.noView (by rw [hty]; simpa [Ty.holdsView] using hhv))⟩
  · obtain ⟨ha, hlt⟩ := hal1 i hi'
    exact ⟨by rw [hal i hlt]; exact ha, by show i < m.nid + 2; simp at hlt; omega⟩
  · rcases ownedAt_set.mp hU with ⟨_, h⟩ | ⟨hxy, h⟩
    · cases h
      have hlt := (hal1 i hi').2
      simp at hlt
      simp only [ids_node, idsL_nil, List.mem_cons, List.not_mem_nil, or_false] at hiU
      rcases hiU with rfl | rfl <;> omega
    · exact hdis1 x U (ownedAt_set.mpr (Or.inr ⟨hxy, h⟩)) i hi' hiU
  · refine (out1.names (Or.inl hnint)).transport (fun r Er hrE hr hl' hh' ho' => ?_) (fun _ h => h)
    by_cases hry : r = y
    · subst hry; simp [setE] at hr; rw [← hr] at hl'; simp at hl'
    · refine ⟨Er, ?_, hl', hh', rfl, rfl⟩
      simp only [setE, upd_ne _ _ hry, kill]
      simp only [setE, upd_ne _ _ hry, kill, Option.map_eq_some_iff] at hr
      obtain ⟨E0, h0, rfl⟩ := hr
      simp [h0]

/-- AGORA-1054: a take out of an option's place (`RhsT.takeS`,
    `EvalR.takeS`): the whole value moves out (`rhs_move`), `y` is given
    `none` (`inl 0`, a value that owns no address, `out_ownNoView`), and the
    payload is what `taker` makes of the moved value (`out_part`). -/
theorem rhs_takeS {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {b : Ty} (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .sum .int b)
    (hhv : b.holdsView = false)
    (hcan : canDo E.mode .replace) (hyF : y ∉ F) (hno : NoHeld Γ y) (hpin : NoPin Γ y)
    (hds : DtorSafe Γ .replace false y) (hof : OwnFree y E)
    {p : Val} (hT : m.st y = some ⟨true, some (.inr p)⟩) :
    RhsPost m (m.set y ⟨true, some (.inl (.int 0))⟩) Γ
      (setE (kill .replace false y Γ) y ⟨E.ty, E.mode, true, [], [], false, false, false, false⟩) F ∧
    RhsOut (m.set y ⟨true, some (.inl (.int 0))⟩)
      (setE (kill .replace false y Γ) y ⟨E.ty, E.mode, true, [], [], false, false, false, false⟩)
      (compE E b) p p.owns := by
  have hm : E.mode = .own := by
    rcases hcan with h | ⟨b', h, _⟩
    · exact h
    · exact absurd h (hi.noInout y E b' hy)
  have hok : (Ty.sum .int b).ok = true := by have := hi.tyok hy; rwa [hty] at this
  -- the move of the whole value
  obtain ⟨post1, out1⟩ := rhs_move hi hanch hy hl hm hyF hpin (HeldSpared.of_none hno _ _) hT hds hof
  let m1 := m.set y ⟨true, none⟩
  let Γ1 := setE (kill .replace false y Γ) y { E with live := false, dtor := false }
  have hy1 : Γ1 y = some { E with live := false, dtor := false } := by simp [Γ1, setE]
  have hanch1 : RootbAnch Γ1 F := hanch_of hanch post1.cmode post1.rootb
  -- `none`: an `inl 0`, which owns no address and holds no view
  have hvf0 : (Ty.sum .int b).holdsView = false := by simp [Ty.holdsView, hhv]
  have hw0 : WFv (Ty.sum .int b) (.inl (.int 0)) := WFv.inl WFv.int
  have out2 : RhsOut m1 Γ1 ⟨.sum .int b, .own, true, [], [], false, false, false, false⟩
      (.inl (.int 0)) true :=
    out_ownNoView hok hvf0 (fun u k q h => by cases h with | inl h => cases h) (by simp [Ty.owning]) hw0
      (by simp [Val.ids]) (by simp [Val.ids]) (by simp [Val.ids]) (by simp [Val.ids])
  have hds1 : DtorSafe Γ1 .replace false y := (hds.kill _ _ _).setE_off rfl
  have post3 := assign_post hanch1 hy1 hyF (NoHeld.of_rootb hno post1.cmode post1.rootb) (Or.inl ⟨hm, rfl⟩)
    (RhsPost.same post1.inv) out2 ⟨rfl, rfl⟩ (by rw [hty]) (by simp [roots, Entry.vdeps, Mode.ownSlot])
    (by simp [m1] : m1.st y = some ⟨true, none⟩) DropSlot.moved (hpin.of post1.cmode post1.rootb) hds1
  have hmem : ({ m1 with alloc := m1.alloc }.set y ⟨true, some (.inl (.int 0))⟩) =
      m.set y ⟨true, some (.inl (.int 0))⟩ := by
    simp only [m1, Mem.set]; congr 1; funext v; simp only [upd]; split <;> simp [*]
  have hctx : setE (kill .replace false y Γ1) y
        { (⟨.sum .int b, .own, true, [], [], false, false, false, false⟩ : Entry) with mode := E.mode } =
      setE (kill .replace false y Γ) y ⟨E.ty, E.mode, true, [], [], false, false, false, false⟩ := by
    funext v
    by_cases hv : v = y
    · subst hv; simp [Γ1, setE, hty]
    · simp only [Γ1, setE, upd_ne _ _ hv, kill]
      cases Γ v <;> simp [killE_idem]
  simp only at post3
  rw [hmem, hctx] at post3
  refine ⟨post1.trans post3, ?_⟩
  -- the moved value, where `y` holds `none` (the store is `m1`'s but at `y`)
  let m3 := m.set y ⟨true, some (.inl (.int 0))⟩
  have hb3 : m3.blk = m1.blk := rfl
  obtain ⟨_, hwv, _, hnd, hal1, hdis1, hsf, hnp1⟩ := out1.valOwn rfl
  have hnint : E.ty ≠ .int := by rw [hty]; simp
  have hvfE : E.ty.holdsView = false := by rw [hty]; exact hvf0
  have out3 : RhsOut m3 (setE (kill .replace false y Γ) y ⟨E.ty, E.mode, true, [], [], false, false, false, false⟩)
      ⟨E.ty, .own, true, [], E.held, false, false, false, false⟩ (.inr p) true := by
    refine ⟨rfl, Or.inl rfl, rfl, out1.tyok, fun hn r hr => post3.root (out1.wf hn r hr),
      fun _ => ⟨by rw [hty]; rfl, hwv, ViewsOK.none hvfE _ _,
        hnd, fun i hi' => hal1 i hi', fun x U hU i hi' hiU => ?_, hsf, fun i hi' hp => hnp1 i hi' hp⟩,
      (fun h => by cases h), fun _ => ?_, out1.held, out1.pkgs, (fun _ => (out1.shares rfl).of_blk hb3),
      fun i hn => by
        obtain ⟨_, o, l, hv⟩ := hn.own rfl
        exact absurd hv (hwv.noView hvfE)⟩
    · rcases ownedAt_set.mp hU with ⟨_, h⟩ | ⟨hxy, h⟩
      · cases h; simp [Val.ids] at hiU
      · exact hdis1 x U (ownedAt_set.mpr (Or.inr ⟨hxy, h⟩)) i hi' hiU
    · refine (out1.names (Or.inl hnint)).transport (fun r Er hrE hr hl' hh' ho' => ?_) (fun _ h => h)
      by_cases hry : r = y
      · subst hry; simp [setE] at hr; rw [← hr] at hl'; simp at hl'
      · refine ⟨Er, ?_, hl', hh', rfl, rfl⟩
        simp only [setE, upd_ne _ _ hry, kill]
        simp only [setE, upd_ne _ _ hry, kill, Option.map_eq_some_iff] at hr
        obtain ⟨E0, h0, rfl⟩ := hr
        simp [h0]
  -- the payload, as `taker` makes it
  obtain ⟨hok2, hne, hwf, hvi, hai⟩ := take_facts (G := fun _ => False) (Or.inl hty) (hi.tyok hy)
  have hw := hwf _ hwv
  cases hw with
  | inr hwb =>
    exact out_part out3 hne hwb (Sub.inr (Sub.refl _))
      (fun s x h => hvi _ s x (ViewIn.inr h)) (by simp) hok2.2
      (fun u k q h => hai _ u k q (ArcIn.inr h)) (take_flat (G := fun _ => False) (Or.inl hty) (hi.tyok hy)).2
      post3.inv.heap

theorem idsL_map_int (bs : List Nat) : idsL (bs.map Val.int) = [] :=
  idsL_ints (fun e he => by obtain ⟨k, _, rfl⟩ := List.mem_map.mp he; exact ⟨k, rfl⟩)

/-- The store `slit` leaves (`EvalR.slit`). -/
def slitMem (m : Mem) (bs : List Nat) : Mem :=
  { m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 3,
           blk := upd m.blk (m.nid + 2)
             (some ⟨.vec .int, .static, some (.node .int m.nid (m.nid + 1) (bs.map .int))⟩) }

/-- AGORA-980, `slit`: a literal's text, a node of integers at two fresh
    addresses, put in a fresh static block, and a view of it handed back,
    valid with no dependency (`ValOK.sview`).  The block owns the text: no
    owned tree, no other payload holds its addresses (they are fresh). -/
theorem rhs_slit {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {bs : List Nat}
    (hfr : m.blk (m.nid + 2) = none) :
    RhsPost m (slitMem m bs) Γ Γ F ∧
    RhsOut (slitMem m bs) Γ ⟨.slice .int, .bor, true, [], [], false, false, false, false⟩ (.view (m.nid + 1) 0 bs.length) false := by
  let N : Val := .node .int m.nid (m.nid + 1) (bs.map .int)
  let bl : Blk := ⟨.vec .int, .static, some N⟩
  let m1 : Mem := { m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 3 }
  let m2 : Mem := { m1 with blk := upd m.blk (m.nid + 2) (some bl) }
  show RhsPost m m2 Γ Γ F ∧ RhsOut m2 Γ _ _ false
  have hNids : N.ids = [m.nid, m.nid + 1] := by simp [N, ids_node, idsL_map_int]
  -- the text's addresses are fresh: no owned tree, no payload holds one
  have hold : ∀ i, i < m.nid → m1.alloc i = m.alloc i := fun i hi' => by
    show upd (upd m.alloc m.nid true) (m.nid + 1) true i = m.alloc i
    rw [upd_ne _ _ (by omega), upd_ne _ _ (by omega)]
  have hheap1 : HeapOK m1 :=
    { nodup := fun o U hU => hi.heap.nodup o U hU
      disj := fun o1 o2 U1 U2 hne h1 h2 => hi.heap.disj o1 o2 U1 U2 hne h1 h2
      alloc := fun o U hU i hi' => by
        obtain ⟨ha, hlt⟩ := hi.heap.alloc o U hU i hi'
        exact ⟨by rw [hold i hlt]; exact ha, by show i < m.nid + 3; omega⟩
      blk := hi.heap.blk.frame rfl (by show m.nid ≤ m.nid + 3; omega)
        (fun i hi' => hold i (hi.heap.payAlloc hi').2)
        (fun o U hU i hi' => hi.heap.notPay hU hi')
      views := hi.heap.views }
  have hi1 : MInv m1 Γ := hi.of_st rfl hheap1 (Nat.le_refl _)
  have hnew : m2.blk (m.nid + 2) = some bl := by simp [m2]
  have hcases : ∀ k b, m2.blk k = some b → (k = m.nid + 2 ∧ b = bl) ∨ (k ≠ m.nid + 2 ∧ m.blk k = some b) := by
    intro k b hk
    by_cases hkn : k = m.nid + 2
    · subst hkn; rw [hnew] at hk; cases hk; exact .inl ⟨rfl, rfl⟩
    · refine .inr ⟨hkn, ?_⟩
      have : m2.blk k = m.blk k := by simp [m2, upd_ne _ _ hkn]
      rw [← this]; exact hk
  have hb : BlkLe m1.blk m2.blk := by
    refine BlkLe.of_le fun k b hk => ?_
    have hne : k ≠ m.nid + 2 := fun h => by rw [h] at hk; exact absurd (hk.symm.trans hfr) (by simp)
    show upd m.blk (m.nid + 2) _ k = some b
    rw [upd_ne _ _ hne]; exact hk
  -- the new block owns its text
  have hbo : BlkOwn m2 := by
    intro k b hk
    rcases hcases k b hk with ⟨rfl, rfl⟩ | ⟨hkn, h⟩
    · refine ⟨by show m.nid + 2 < m.nid + 3; omega, by simp [bl, Blk.tree, hNids], fun i hi' => ?_⟩
      have hi2 : i = m.nid ∨ i = m.nid + 1 := by simpa [bl, Blk.tree, hNids] using hi'
      refine ⟨?_, by show i < m.nid + 3; omega, fun x T hT hiT => ?_, fun k' b' hk' hk'' hib => ?_⟩
      · show upd (upd m.alloc m.nid true) (m.nid + 1) true i = true
        rcases hi2 with rfl | rfl
        · rw [upd_ne _ _ (by omega)]; simp
        · simp
      · have := (hi.heap.alloc x T hT i hiT).2; omega
      · rcases hcases k' b' hk'' with ⟨rfl, _⟩ | ⟨_, h'⟩
        · exact hk' rfl
        · have := (hi.heap.payAlloc ⟨k', b', h', hib⟩).2; omega
    · obtain ⟨hkey, hnd, hall⟩ := hheap1.blk k b h
      refine ⟨hkey, hnd, fun i hi' => ?_⟩
      obtain ⟨ha, hlt, hsl, hoth⟩ := hall i hi'
      refine ⟨ha, hlt, hsl, fun k' b' hk' hk'' => ?_⟩
      rcases hcases k' b' hk'' with ⟨rfl, rfl⟩ | ⟨_, h'⟩
      · have := (hi.heap.payAlloc ⟨k, b, h, hi'⟩).2
        intro hib
        have : i = m.nid ∨ i = m.nid + 1 := by simpa [bl, Blk.tree, hNids] using hib
        omega
      · exact hoth k' b' hk' h'
  have hheap : HeapOK m2 :=
    HeapOK.mono hheap1 rfl (fun _ h => h) (Nat.le_refl _) hbo (hheap1.views.fresh hfr (by simp [bl]))
  have hwN : WFv (.vec .int) N :=
    WFv.node fun e he => by obtain ⟨_, _, rfl⟩ := List.mem_map.mp he; exact .int
  have hB : BlocksIn m2 := fun k b hk => by
    rcases hcases k b hk with ⟨rfl, rfl⟩ | ⟨_, h⟩
    · have hdt : bl.DtorOK := ⟨fun _ _ => Or.inl rfl, fun h => (by cases h), fun h => (by cases h)⟩
      refine ⟨rfl, Or.inl rfl, fun p hp => ?_, .inr rfl, hdt, rfl⟩
      cases hp
      exact ⟨hwN, SharesOK.of_noArc rfl⟩
    · obtain ⟨h1, h2, h3, h4⟩ := hi1.blocks k b h
      exact ⟨h1, h2.blkLe hb, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.grow hb⟩, h4⟩
  have hinv : MInv m2 Γ := hi1.grow rfl hheap (Nat.le_refl _) hb hB
  refine ⟨⟨hinv, rfl, by show m.nid ≤ m.nid + 3; omega, fun _ => rfl, fun _ _ => rfl,
    fun _ _ h _ => h, fun _ => rfl, fun x E1 h => ⟨E1, h, rfl, rfl⟩, DKeep.refl _ _, hb⟩, ?_⟩
  have hpay : PayAddr m2 (m.nid + 1) := ⟨m.nid + 2, bl, hnew, by simp [bl, Blk.tree, hNids]⟩
  refine
    { own := rfl
      mode := Or.inr rfl
      live := rfl
      tyok := rfl
      wf := fun _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr
      valOwn := fun h => by cases h
      valBor := fun _ => .sview ⟨rfl, m.nid + 2, bl, m.nid, _, hnew, rfl, Sub.refl _, by simp, hwN⟩
      names := fun _ d hd => by simp [Entry.vdeps, Mode.ownSlot] at hd
      held := NamesIn.nil _ rfl
      pkgs := PkgsOK.leaf (fun _ h => by cases h) (fun _ _ _ _ _ h => by cases h)
      shares := fun h => by cases h
      pkgFree := fun i hn => ?_ }
  -- what the view names is its text's buffer, an address the block owns
  have hieq : i = m.nid + 1 := by
    rcases hn with ⟨_, _, ⟨c, hb', _⟩ | ⟨o, l, h⟩⟩ | ⟨_, _, o, l, hb'⟩ |
        ⟨_, _, c, r, T, t, d, es, hb' | ⟨o', l', hvv⟩, hT, hsn, _⟩ | ⟨h, _⟩
    · have := hb'.of_leaf (fun _ _ h => by cases h) (fun _ h => by cases h) (fun _ h => by cases h)
      cases this
    · cases h; rfl
    · have := hb'.of_leaf (fun _ _ h => by cases h) (fun _ h => by cases h) (fun _ h => by cases h)
      cases this; rfl
    · have := hb'.of_leaf (fun _ _ h => by cases h) (fun _ h => by cases h) (fun _ h => by cases h)
      cases this
    · -- (AGORA-1408: the text's buffer is a payload's, in no owned tree)
      cases hvv
      exact (hheap.notPay hT (hsn.ids _ (by simp [Val.ids])) hpay).elim
    · cases h
  subst hieq
  exact hheap.pkgFree_of_pay hpay

/-- AGORA-1365: the full split-off: RhsPost + RhsOut for the fresh suffix node.
    Assembles the per-field helper lemmas. -/
theorem rhs_splitOff {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {t : Ty} (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t)
    (hcan : canDo E.mode .drop) (hyF : y ∉ F) (hhs : ∀ hv, HeldSpared Γ .drop hv y)
    {t' : Ty} {c0 d0 : Nat} {es : List Val} {n : Nat}
    (hT : m.st y = some ⟨true, some (.node t' c0 d0 es)⟩) (hds : DtorSafe Γ .drop t.holdsView y)
    (hof : OwnFree y E)
    {mF : Mem} (hmF : mF = ({ m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }).set y
      ⟨true, some (.node t' c0 d0 (es.take n))⟩) :
    RhsPost m mF Γ (kill .drop t.holdsView y Γ) F ∧
    RhsOut mF (kill .drop t.holdsView y Γ) (popE y E (.vec t)) (.node t' m.nid (m.nid + 1) (es.drop n)) true := by
  have hm : E.mode = .own := by
    rcases hcan with h | ⟨b, h, _⟩
    · exact h
    · exact absurd h (hi.noInout y E b hy)
  have hos : E.mode.ownSlot = true := by rw [hm]; rfl
  have hnint : E.ty ≠ .int := by rw [hty]; simp
  have hsplit : es.take n ++ es.drop n = es := List.take_append_drop n es
  have hblkEq : mF.blk = m.blk := by rw [hmF]; rfl
  -- Old node facts from MInv
  obtain ⟨T, hT', hwT, hvsT⟩ := hi.own_val hy hl hos
  rw [hT] at hT'; cases hT'
  rw [hty] at hwT hvsT
  have htt : t' = t := by cases hwT; rfl
  subst t'
  -- RhsPost from the committed lemma (after subst, hT uses t)
  have hpost : RhsPost m mF Γ (kill .drop t.holdsView y Γ) F := by
    rw [hmF]
    exact rhs_splitOff_post hi hanch hy hl hty hcan hyF hhs hT hds hof
  have hwes : ∀ x ∈ es, WFv t x := fun x hx => hwT.elem rfl hx
  have hwsuf : ∀ x ∈ es.drop n, WFv t x := fun x hx => hwes x (by
    rw [← hsplit]; exact List.mem_append_right _ hx)
  have hsufNodup : (idsL (es.drop n)).Nodup := by
    have hnT := hi.heap.nodup y _ hT
    rw [ids_node, ← hsplit, idsL_append] at hnT
    have h := List.nodup_append.mp (List.nodup_cons.mp (List.nodup_cons.mp hnT).2).2
    exact h.2.1
  have hsep : ∀ i ∈ idsL (es.drop n), i ∉ (Val.node t c0 d0 (es.take n)).ids := by
    intro i hiSuf hiPre
    have hnT := hi.heap.nodup y _ hT
    rw [ids_node, ← hsplit, idsL_append] at hnT
    have hnodup := List.nodup_append.mp (List.nodup_cons.mp (List.nodup_cons.mp hnT).2).2
    simp [ids_node] at hiPre
    rcases hiPre with (h1 | h2 | h3)
    · rw [h1] at hiSuf
      have hmem : c0 ∈ d0 :: (idsL (es.take n) ++ idsL (es.drop n)) :=
        List.mem_cons_of_mem _ (List.mem_append_right _ hiSuf)
      exact (List.nodup_cons.mp hnT).1 hmem
    · rw [h2] at hiSuf
      have hnodup' := (List.nodup_cons.mp hnT).2
      exact (List.nodup_cons.mp hnodup').1 (List.mem_append_right _ hiSuf)
    · exact hnodup.2.2 i h3 i hiSuf rfl
  -- Call helper lemmas for each RhsOut field
  have hwv := splitOff_wfv (m := m) hwsuf
  have hidsNodup := splitOff_idsNodup (_E := E) hi hT hsufNodup
  have hsfNew := splitOff_selfFree (n := n) hi hy hl hty hos hT hof
  have hallocBounds := splitOff_allocBounds (_E := E) hi hT hmF
  have hdisj := splitOff_disjoint (_E := E) hi hT hmF hsep
  have hpayAddr := splitOff_payAddr (_E := E) hi hpost hT hmF hblkEq
  have hNi := splitOff_namesIn (n := n) hi hy hl hT
  have hPk := splitOff_pkgsOK (n := n) hi hy hT
  have hshNew := splitOff_sharesOK (n := n) hi hy hty hT hblkEq
  have hNameOK := splitOff_nameOK (t := t) hi hy hl hnint hos
  have hvsNew := splitOff_viewsOK (n := n) hi hanch hy hl hty hos hT hof hpost hmF
  have hpkgFree := splitOff_pkgFree (n := n) hi hanch hy hl hty hos hT hof hpost hmF hwsuf
  -- tyok from MInv
  have htyok_vec : (Ty.vec t).ok = true := by
    have h := hi.tyok hy; rwa [hty] at h
  -- wf helper: roots of E.held stay roots after kill
  have hwfH : ∀ r ∈ roots E.held, ∃ Er, kill .drop t.holdsView y Γ r = some Er ∧ Er.mode.isRoot = true :=
    fun r hr => by
      obtain ⟨Er, hEr, hroot⟩ := wf_held hi hy hl hnint r hr
      exact kill_root hEr hroot
  -- Assemble RhsOut
  refine ⟨hpost, ?_⟩
  refine {
    own := ?_
    mode := ?_
    live := ?_
    tyok := ?_
    wf := ?_
    valOwn := ?_
    valBor := ?_
    names := ?_
    held := ?_
    pkgs := ?_
    shares := ?_
    pkgFree := ?_
  }
  · -- own: true = (popE y E (.vec t)).mode.ownSlot
    simp [popE, Mode.ownSlot]
  · -- mode: (popE y E (.vec t)).mode = .own ∨ ... = .bor
    simp [popE]
  · -- live: (popE y E (.vec t)).live = true
    simp [popE]
  · -- tyok: (popE y E (.vec t)).ty.ok = true
    simp [popE, htyok_vec]
  · -- wf: ty ≠ .int → ∀ r ∈ roots vdeps, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true
    intro hne
    have hpop_vdeps : (popE y E (.vec t)).vdeps = E.held := by
      simp [popE, Entry.vdeps, Mode.ownSlot]
    rw [hpop_vdeps]
    intro r hr
    exact hwfH r hr
  · -- valOwn: E.mode = .own → ... (8 sub-conditions)
    intro hmode
    have howning : (popE y E (.vec t)).ty.owning = true := by
      simp [popE, Ty.owning]
    have hviewsOK : ViewsOK mF (popE y E (.vec t)).ty (.node t m.nid (m.nid + 1) (es.drop n))
        (popE y E (.vec t)).held := by
      simpa [popE] using hvsNew
    refine ⟨howning, ?_, hviewsOK, hidsNodup, hallocBounds, hdisj, hsfNew, hpayAddr⟩
    simpa [popE] using hwv
  · -- valBor: E.mode = .bor → ValOK ...
    intro hmode
    simp [popE] at hmode
  · -- names: (ty ≠ .int ∨ mode = .rootb) → NameOK Γ1 E
    intro h
    rcases h with (hne | hroot)
    · exact hNameOK
    · simp [popE] at hroot
  · -- held: NamesIn v E.held
    simpa [popE] using hNi
  · -- pkgs: PkgsOK v
    exact hPk
  · -- shares: E.mode.ownSlot = true → SharesOK m1 E.ty v
    intro _
    simpa [popE] using hshNew
  · -- pkgFree: ∀ i, PkgNames m1 Γ1 E v i → PkgFreeId m1 i
    exact hpkgFree

theorem rhs_pres {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} {v : Val} {o : Bool}
    (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    (hr : RhsT Γ F r E Γ1) (he : EvalR m r (.ok v o m1)) (hno : ∀ y ∈ r.vars, y ∉ F → NoHeld Γ y) :
    RhsPost m m1 Γ Γ1 F ∧ RhsOut m1 Γ1 E v o := by
  cases hr with
  | expr hx =>
    cases he with
    | expr _ => exact ⟨RhsPost.same hi, intE_out _⟩
  | new ht =>
    cases he with
    | new hes => exact rhs_new hi ht hes
  | moveOwn hy hl hm hyF hpin hds hof =>
    cases he with
    | moveOwn hv => exact rhs_move' hi hanch hy hl hm.ownSlot hyF hpin (HeldSpared.of_none (hno _ (by simp [Rhs.vars]) hyF) _ _) hv hds hof
    | copy hv =>
      obtain ⟨T, hT, _⟩ := hi.own_val hy hl hm.ownSlot
      rw [hT] at hv; cases hv
  | fold hy hl hm hyF hpin hds hmu hok hu hof =>
    cases he with
    | fold hv =>
      have h := rhs_move' hi hanch hy hl hm.ownSlot hyF hpin (HeldSpared.of_none (hno _ (by simp [Rhs.vars]) hyF) _ _) hv hds hof
      exact ⟨h.1, h.2.fold hmu hok hu⟩
  | copyRoot hy hl hm =>
    cases he with
    | moveOwn hv =>
      obtain ⟨w, hw, _⟩ := hi.bor_val hy hl (by rw [hm]; rfl) (by rw [hm]; decide)
      rw [hw] at hv; cases hv
    | copy hv =>
      exact ⟨RhsPost.same hi, out_borrowWhole hi hy hl (Or.inl (by rw [hm]; rfl)) (Or.inl hv)
        (Or.inl hm)⟩
  | copyBor hy hl hm =>
    cases he with
    | moveOwn hv =>
      obtain ⟨w, hw, _⟩ := hi.bor_val hy hl (by rw [hm]; rfl) (by rw [hm]; decide)
      rw [hw] at hv; cases hv
    | copy hv => exact ⟨RhsPost.same hi, (out_copyBor hi hy hl hm hv).setDtor false false⟩
  | moveUp hy hl hm hyF hpin hds hty hle hof =>
    cases he with
    | moveOwn hv =>
      obtain ⟨hp, ho⟩ := rhs_move hi hanch hy hl hm hyF hpin (HeldSpared.of_none (hno _ (by simp [Rhs.vars]) hyF) _ _) hv hds hof
      exact ⟨hp, ho.up hty hle⟩
    | copy hv =>
      obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [hm]; rfl)
      rw [hT] at hv; cases hv
  | copyUp hy hl hm hty hle =>
    cases he with
    | moveOwn hv =>
      obtain ⟨w, hw, _⟩ := hi.bor_val hy hl (by rw [hm]; rfl) (by rw [hm]; decide)
      rw [hw] at hv; cases hv
    | copy hv => exact ⟨RhsPost.same hi, ((out_copyBor hi hy hl hm hv).setDtor false false).up hty hle⟩
  | borrow hy hl ht =>
    rename_i y E f _
    cases he with
    | borrowOwn hv =>
      have hos : E.mode.ownSlot = true := by
        rcases hi.mode_cases hy with h | h | h
        · rw [h]; rfl
        all_goals
          obtain ⟨w, hw, _⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
          rw [hw] at hv; cases hv
      refine ⟨RhsPost.same hi, ?_⟩
      rcases Ty.lendWhole_cases ht with ⟨t, ht⟩ | ⟨hown, hhv, _⟩
      · obtain ⟨T, hT, hwT, _⟩ := hi.own_val hy hl hos
        rw [hT] at hv; cases hv
        rw [ht] at hwT; cases hwT
        refine (out_borrowWhole hi hy hl (Or.inr ⟨t, ht⟩) (Or.inr ⟨_, _, _, _, hT, rfl⟩) ?_).setFresh f
        rcases hi.mode_cases hy with h | h | h
        · exact Or.inr ⟨h, t, ht⟩
        · exact Or.inl h
        · rw [h] at hos; cases hos
      · exact (out_borrowOwn hi hy hl hos hown hhv hv).setFresh f
    | borrowBor hv =>
      rcases hi.mode_cases hy with h | h | h
      · obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [h]; rfl)
        rw [hT] at hv; cases hv
      · exact ⟨RhsPost.same hi, (out_borrowWhole hi hy hl (Or.inl (by rw [h]; rfl)) (Or.inl hv)
          (Or.inl h)).setFresh f⟩
      · -- a borrow of a borrow passes on what it borrows from
        have hder : derive y E .self = E.path := by
          unfold derive
          simp only [h, Mode.isRoot, Bool.false_eq_true, ↓reduceIte]
          conv => rhs; rw [← List.map_id E.path]
          congr; funext dep; cases dep with | mk r k => cases k <;> rfl
        refine ⟨RhsPost.same hi, ?_⟩
        have hE : (⟨E.ty, .bor, true, derive y E .self, E.held, false, false, f, false⟩ : Entry) =
            { E with dtor := false, dbind := false, fresh := f, heldFresh := false } := by
          rw [hder]; cases E; simp_all
        rw [hE]; exact (((out_copyBor hi hy hl h hv).setDtor false false).setFresh f).setHeldFresh false
  | «at» hy hl ht hx =>
    cases he with
    | «at» hn hvec _ => exact ⟨RhsPost.same hi, (out_at hi hy hl ht hn hvec).setFresh _⟩
  | atIdx hy hl ht hmo =>
    cases he with
    | «at» hn hvec hev => cases hev; exact ⟨RhsPost.same hi, out_atIdx hi hy hl ht hmo hn hvec⟩
  | slit =>
    cases he with
    | slit hfr => exact rhs_slit hi hfr
  | lent hy hly hmy hz hlz hmz hfl hk =>
    cases he with
    | lent hv hw => exact ⟨RhsPost.same hi, out_lent hi hy hly hmy hz hlz hmz hfl hk hv hw⟩
  | view hy hl ht hhv =>
    cases he with
    | view hvec => exact ⟨RhsPost.same hi, ((out_view hi hy hl ht hhv hvec).setFresh _).setHeldFresh _⟩
  | sat hy hl ht hx =>
    cases he with
    | sat hn hv _ _ _ hda => exact ⟨RhsPost.same hi, (out_sat hi hy hl ht hn hv hda).setFresh _⟩
  | pop hy hl ht hcan hyF hds hof =>
    cases he with
    | pop hT _ _ => exact rhs_pop hi hanch hy hl ht hcan hyF (HeldSpared.of_none (hno _ (by simp [Rhs.vars]) hyF) .drop) hT hds hof
  | remove hy hl ht hcan hyF hds _ hof =>
    cases he with
    | remove hn hT _ _ _ => exact rhs_remove hi hanch hy hl ht hcan hyF (hno _ (by simp [Rhs.vars]) hyF) hn hT hds hof
  | @splitOff y i E t hy hl ht hcan hyF hds hi_expr hof =>
    cases he with
    | @splitOff _ _ t' c d n es hT hc hd hn =>
      have hhs : ∀ hv, HeldSpared Γ .drop hv y :=
        fun hv => HeldSpared.of_none (hno _ (by simp [Rhs.vars]) hyF) .drop hv
      apply rhs_splitOff hi hanch hy hl ht hcan hyF hhs hT hds hof
      rfl

  | @pair y z Ey Ez Γ1 Γ2 Dy Dz hy hly hpa1 hz hlz hpa2 hzd hfl =>
    cases he with
    | pair htk1 htk2 =>
      obtain ⟨post1, pu1⟩ := push_take hi hanch hy hly rfl (hno _ (by simp [Rhs.vars])) hpa1 htk1
      have hanch1 := hanch_of hanch post1.cmode post1.rootb
      obtain ⟨post2, pu2⟩ := push_take post1.inv hanch1 hz hlz rfl
        (fun h => NoHeld.of_rootb (hno _ (by simp [Rhs.vars]) h) post1.cmode post1.rootb) hpa2 htk2
      exact ⟨post1.trans post2, out_pair post1.inv hanch1 pu1 post2 pu2 hz hlz rfl hpa2 htk2 hzd
        ⟨hi.tyok hy, post1.inv.tyok hz⟩ ⟨Ty.ok_flat (hi.tyok hy) hfl.1, Ty.ok_flat (post1.inv.tyok hz) hfl.2⟩⟩
  | @fst _ _ _ _ f g hy hl hty =>
    cases he with
    | fst hv => exact ⟨RhsPost.same hi, ((out_fst hi hy hl hty hv).setFresh f).setHeldFresh g⟩
  | @snd _ _ _ _ f g hy hl hty =>
    cases he with
    | snd hv => exact ⟨RhsPost.same hi, ((out_snd hi hy hl hty hv).setFresh f).setHeldFresh g⟩
  | @field _ _ _ _ f g hy hl hp hty =>
    cases he with
    | field hv _ hx => exact ⟨RhsPost.same hi, ((out_field hi hy hl hp hty hv hx).setFresh f).setHeldFresh g⟩
  | @inl y b Ey Γ1 D hy hly hpa hb hfl =>
    cases he with
    | inl htk =>
      obtain ⟨post, pu⟩ := push_take hi hanch hy hly rfl (hno _ (by simp [Rhs.vars])) hpa htk 
      exact ⟨post, out_inj pu hb (Or.inl rfl) (Or.inl rfl) (WFv.inl pu.wf) (fun s x h => ViewIn.inl h)
        (fun s x h => ViewIn.inl_inv h) (hi.tyok hy) (fun u k p h => by cases h with | inl h => exact h)
        ⟨Ty.ok_flat (hi.tyok hy) hfl.1, Ty.ok_flat hb hfl.2⟩⟩
  | @inr a y Ey Γ1 D hy hly hpa ha hfl =>
    cases he with
    | inr htk =>
      obtain ⟨post, pu⟩ := push_take hi hanch hy hly rfl (hno _ (by simp [Rhs.vars])) hpa htk 
      exact ⟨post, out_inj pu ha (Or.inr rfl) (Or.inr rfl) (WFv.inr pu.wf) (fun s x h => ViewIn.inr h)
        (fun s x h => ViewIn.inr_inv h) (hi.tyok hy) (fun u k p h => by cases h with | inr h => exact h)
        ⟨Ty.ok_flat (hi.tyok hy) hfl.1, Ty.ok_flat ha hfl.2⟩⟩
  | @pack fs te ms q y cs Ey Γ1 D hy hly hte hpa hcaps hq =>
    cases he with
    | pack htk =>
      obtain ⟨post, pu⟩ := push_take hi hanch hy hly hte (hno _ (by simp [Rhs.vars])) hpa htk 
      refine ⟨post, out_wrap pu rfl rfl (WFv.pkg pu.wf hq)
        (fun s x h => by cases h with | pkg h => exact h) (fun e h => by cases h; rfl) (by simp)
        (fun _ _ _ h => by cases h) (fun _ _ _ _ h => by cases h) (List.subset_append_left _ _)
        ?_ (pu.nok.append hcaps.named) ?_ ?_ (fun u k p h => by cases h with | pkg h _ => exact h)⟩
      · intro r hr
        simp only [roots, List.map_append, List.mem_append] at hr
        rcases hr with hr | hr
        · exact pu.root r hr
        · obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
          obtain ⟨c, hc, rfl⟩ := capDeps_mem hd
          obtain ⟨Ev, hEv, _, _, _, ho, _⟩ := hcaps.2 c hc
          exact ⟨Ev, hEv, by cases hm : Ev.mode <;> simp_all [Mode.ownSlot, Mode.isRoot]⟩
      · intro c hc
        simp only [Val.names, List.mem_append] at hc
        rcases hc with hc | hc
        · exact List.mem_append_right _ (List.mem_map_of_mem hc)
        · exact List.mem_append_left _ (pu.nin c hc)
      · intro fs' te' ms' e' cs' hs
        rcases hs.cases' with h | ⟨e0, hc, hs'⟩
        · cases h
          refine ⟨hcaps.1.1, fun c hc => ?_, fun c hc c' hc' hcc => ?_,
            fun c' hc' => hcaps.1.2 _ (pu.nin c' hc')⟩
          · obtain ⟨_, _, _, _, _, _, _, hmode⟩ := hcaps.2 c hc
            rcases hmode with ⟨hinp, _⟩ | ⟨b, s, hb, hbn, _, _, hvec, _⟩
            · exact Or.inl hinp
            · exact Or.inr ⟨b, hb, hbn, s, hvec⟩
          · obtain ⟨_, _, _, _, _, _, _, hmode⟩ := hcaps.2 c hc
            have hd : (⟨c'.1, .name c'.2.1.bound c'.2.2⟩ : Dep) ∈ D := pu.nin c' hc'
            rcases hmode with ⟨hinp, hrd⟩ | ⟨b, s, _, _, _, _, _, _, hnD, _⟩
            · have hb := hrd _ hd hcc.symm rfl
              refine ⟨hinp, ?_⟩
              rcases pu.pk.mode hc' with h | ⟨b', hb', hbn'⟩
              · exact h
              · simp only [Kind.bound] at hb; rw [hb'] at hb; exact absurd hb hbn'
            · exact absurd hcc.symm (hnD _ hd)
        · cases hc with
          | pkg => exact pu.pk _ _ _ _ _ hs'
  | @getl _ _ _ _ f g hy hl hty =>
    cases he with
    | getl hv => exact ⟨RhsPost.same hi, ((out_getl hi hy hl hty hv).setFresh f).setHeldFresh g⟩
  | @getr _ _ _ _ f g hy hl hty =>
    cases he with
    | getr hv => exact ⟨RhsPost.same hi, ((out_getr hi hy hl hty hv).setFresh f).setHeldFresh g⟩
  | takel hy hl hm hty hyF hpin hds hof =>
    cases he with
    | takel hv =>
      obtain ⟨post, out⟩ := rhs_move hi hanch hy hl hm hyF hpin (HeldSpared.of_none (hno _ (by simp [Rhs.vars]) hyF) _ _) hv hds hof
      obtain ⟨hok, hne, hwf, hvi, hai⟩ := take_facts hty (hi.tyok hy)
      obtain ⟨_, hw, _⟩ := out.valOwn rfl
      have hw := hwf _ hw
      cases hw with
      | inl hwa =>
        exact ⟨post, out_part out hne hwa (Sub.inl (Sub.refl _))
          (fun s x h => hvi _ s x (ViewIn.inl h)) (by simp) hok.1
          (fun u k p h => hai _ u k p (ArcIn.inl h)) (take_flat hty (hi.tyok hy)).1 post.inv.heap⟩
  | taker hy hl hm hty hyF hpin hds hof =>
    cases he with
    | taker hv =>
      obtain ⟨post, out⟩ := rhs_move hi hanch hy hl hm hyF hpin (HeldSpared.of_none (hno _ (by simp [Rhs.vars]) hyF) _ _) hv hds hof
      obtain ⟨hok, hne, hwf, hvi, hai⟩ := take_facts hty (hi.tyok hy)
      obtain ⟨_, hw, _⟩ := out.valOwn rfl
      have hw := hwf _ hw
      cases hw with
      | inr hwb =>
        exact ⟨post, out_part out hne hwb (Sub.inr (Sub.refl _))
          (fun s x h => hvi _ s x (ViewIn.inr h)) (by simp) hok.2
          (fun u k p h => hai _ u k p (ArcIn.inr h)) (take_flat hty (hi.tyok hy)).2 post.inv.heap⟩
  | arcNew hy hly hty hvd hpl hnc hng hpa =>
    cases he with
    | arcNew htk hfr =>
      obtain ⟨post, pu⟩ := push_take hi hanch hy hly hty (hno _ (by simp [Rhs.vars])) hpa htk
      exact rhs_arcNew post pu hpl hnc hvd hng (hty ▸ hi.tyok hy) hfr
  | arcNewS hy hly hty hym _ hyF hpin hds hdf hfn hnc hng hna has =>
    cases he with
    | arcNew htk hfr =>
      cases htk with
      | own hv =>
        exact rhs_arcNewS hi hanch hy hly hty hym hyF hpin
          (HeldSpared.of_none (hno _ (by simp [Rhs.vars]) hyF) _ _) hds hdf hfn hnc hng hna has hv rfl hfr
      | bor hv =>
        obtain ⟨T, hT, _⟩ := hi.own_val hy hly (by rw [hym]; rfl)
        rw [hT] at hv; cases hv
  | arcClone ha hl hty =>
    cases he with
    | arcClone hv => exact ⟨RhsPost.same hi, out_arcClone hi ha hl hty hv⟩
  | dup hy hl hty hm =>
    cases he with
    | dup hv => exact ⟨RhsPost.same hi, out_dup hi hy hl hty hm hv⟩
  | lockNew hy hly hty hvd hpl hng hpa =>
    cases he with
    | lockNew htk hfr =>
      obtain ⟨post, pu⟩ := push_take hi hanch hy hly hty (hno _ (by simp [Rhs.vars])) hpa htk
      exact rhs_lockNew post pu hpl hvd hng (hty ▸ hi.tyok hy) hfr
  | lockClone ha hl hty =>
    cases he with
    | lockClone hv => exact ⟨RhsPost.same hi, out_lockClone hi ha hl hty hv⟩
  | cellNew hy hly hty hvd hpl hng hpa =>
    cases he with
    | cellNew htk hfr =>
      obtain ⟨post, pu⟩ := push_take hi hanch hy hly hty (hno _ (by simp [Rhs.vars])) hpa htk
      exact rhs_cellNew post pu hpl hvd hng (hty ▸ hi.tyok hy) hfr
  | cellClone ha hl hty =>
    cases he with
    | cellClone hv => exact ⟨RhsPost.same hi, out_cellClone hi ha hl hty hv⟩
  | glob _ htok =>
    cases he with
    | glob _ hf => exact ⟨RhsPost.same hi, out_glob hi htok hf⟩
  | rwRead ha hl hty hnc =>
    cases he with
    | rwRead hv hk hfr =>
      obtain ⟨_, hk'⟩ := hi.lk_val ha hl hty hv
      rw [hk] at hk'; cases hk'
      exact rhs_rwRead hi hk hfr hnc
  | @rwTryRead a E t ha hl hty hnc =>
    have hok : (Ty.lk t).ok = true := by rw [← hty]; exact hi.tyok ha
    obtain ⟨hgok, hgvf⟩ := guardTy_ok hok hnc
    cases he with
    | rwTryRead hv hk hfr =>
      -- A3.3: `rw_read`'s view and guard, the guard wrapped as `some`
      obtain ⟨_, hk'⟩ := hi.lk_val ha hl hty hv
      rw [hk] at hk'; cases hk'
      obtain ⟨post, out⟩ := rhs_rwRead (F := F) hi hk hfr hnc
      obtain ⟨_, hwv, _, _, _, _, _, _⟩ := out.valOwn rfl
      refine ⟨post, out_ownNoView (Ty.ok_sum_mk rfl hgok rfl rfl)
        (show (Ty.int.holdsView || _) = false by rw [hgvf]; rfl)
        (fun u k' q ha => by cases ha with | inr ha => exact out.shares rfl u k' q ha)
        rfl (.inr hwv) (by simp [Val.ids]) (by simp [Val.ids]) (by simp [Val.ids]) (by simp [Val.ids])⟩
    | rwTryReadNone _ _ =>
      exact ⟨RhsPost.same hi, out_ownNoView (Ty.ok_sum_mk rfl hgok rfl rfl)
        (show (Ty.int.holdsView || _) = false by rw [hgvf]; rfl)
        (fun u k' p ha => by cases ha with | inl ha => cases ha) rfl (.inl .int) (by simp) (by simp)
        (by simp) (by simp)⟩
  | rwTryWrite _ _ _ =>
    -- A3.3: the answer, `some 0` or `none`, the store as it was
    cases he with
    | rwTryWrite _ _ _ =>
      exact ⟨RhsPost.same hi, out_ownNoView rfl rfl
        (fun u k' p ha => by cases ha with | inr ha => cases ha) rfl (.inr .int) (by simp) (by simp)
        (by simp) (by simp)⟩
    | rwTryWriteNone _ _ =>
      exact ⟨RhsPost.same hi, out_ownNoView rfl rfl
        (fun u k' p ha => by cases ha with | inl ha => cases ha) rfl (.inl .int) (by simp) (by simp)
        (by simp) (by simp)⟩
  | atomic _ _ _ _ _ =>
    cases he with
    | atomic _ hk _ _ hnv => exact atomic_pres hi hk hnv
  | @chanSend _ _ _ _ s _ _ ha hl hty hy hly htyy hpa =>
    obtain ⟨t, hty', ht⟩ := hty
    cases he with
    | @chanSend _ _ _ _ _ _ _ _ _ _ mt hv htk hk _ _ hnv =>
      obtain ⟨post, pu⟩ := push_take hi hanch hy hly htyy (hno _ (by simp [Rhs.vars])) hpa htk
      obtain ⟨_, hk'⟩ := hi.lk_val ha hl hty' hv
      have hb1 : mt.blk = m.blk := by cases htk <;> rfl
      rw [← hb1, hk] at hk'; cases hk'
      exact ⟨chanSend_pres post pu ht hk hnv, intE_out _⟩
    | @chanSendClosed _ _ _ k _ _ _ _ _ mt hv htk hk ht' hfr _ =>
      obtain ⟨post, pu⟩ := push_take hi hanch hy hly htyy (hno _ (by simp [Rhs.vars])) hpa htk
      obtain ⟨_, hk'⟩ := hi.lk_val ha hl hty' hv
      have hb1 : mt.blk = m.blk := by cases htk <;> rfl
      rw [← hb1, hk] at hk'; cases hk'
      rw [ht] at ht'; cases ht'
      exact ⟨chanSendClosed_pres post pu ht hk hfr, intE_out _⟩
  | chanRecv ha hl hty =>
    cases he with
    | chanRecv hv hk _ _ hnv =>
      obtain ⟨t', hty', ht⟩ := hty
      obtain ⟨_, hk'⟩ := hi.lk_val ha hl hty' hv
      rw [hk] at hk'; cases hk'
      exact chanRecv_pres hi ht hk hnv
    | chanRecvNone _ _ _ _ =>
      obtain ⟨hso, hsv⟩ := chan_tyok hty (hi.tyok ha)
      exact ⟨RhsPost.same hi, out_ownNoView (by simp [Ty.ok, hso, Ty.sliceFlat_of_flat (Ty.viewsFlat_of_noView hsv)]) (by simp [Ty.holdsView, hsv])
        (fun u k' p ha => by cases ha with | inl ha => cases ha) rfl (.inl .int) (by simp) (by simp)
        (by simp) (by simp)⟩
  | chanClose _ _ _ =>
    cases he with
    | chanClose _ hk hnv => exact chanClose_pres hi hk hnv
  | lockTake ha hl hty =>
    cases he with
    | lockTake hv hk hnv =>
      obtain ⟨_, hk'⟩ := hi.lk_val ha hl hty hv
      rw [hk] at hk'; cases hk'
      exact acquire_pres hi hk hnv _
  | lockRestore ha hl hty hy hly htyy hpa =>
    cases he with
    | @lockRestore _ _ _ _ _ _ mt hv htk hk =>
      obtain ⟨post, pu⟩ := push_take hi hanch hy hly htyy (hno _ (by simp [Rhs.vars])) hpa htk
      obtain ⟨_, hk'⟩ := hi.lk_val ha hl hty hv
      have hb1 : mt.blk = m.blk := by cases htk <;> rfl
      rw [← hb1, hk] at hk'; cases hk'
      exact ⟨lockRestore_pres post pu hk, intE_out _⟩
  | arcGet ha hl hty hhv hfn =>
    cases he with
    | arcGet hv hbk =>
      obtain ⟨⟨bl', hbl', hrd⟩, _⟩ := hi.lends_val ha hl hty hv
      rw [hbl'] at hbk; cases hbk; rw [hrd]
      exact ⟨RhsPost.same hi, out_arcGet hi ha hl hty hhv hfn hv⟩
  | @take y E t hy hl hty hhv hcan _ hyF hpin hds hof =>
    cases he with
    | take hT => exact rhs_take hi hanch hy hl hty hhv hcan hyF (hno _ (by simp [Rhs.vars]) hyF) hpin hds hof hT
    | takeS hT => exact (hi.take_vec_inr hy hl hty hcan hT).elim
  | @takeS y E b hy hl hty hhv hcan _ hyF hpin hds hof =>
    cases he with
    | take hT => exact (hi.takeS_node hy hl hty hcan hT).elim
    | takeS hT => exact rhs_takeS hi hanch hy hl hty hhv hcan hyF (hno _ (by simp [Rhs.vars]) hyF) hpin hds hof hT

/-- `= x r`: the right-hand side runs, `x`'s old value is dropped, and `x`
    takes the new one. -/
theorem step_assign {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {x : Var} {r : Rhs} {Ex E : Entry} (hx : Γ x = some Ex) (hxF : x ∉ F) (hno : NoHeld Γ x) (hnoR : ∀ y ∈ r.vars, y ∉ F → NoHeld Γ y)
    (hmodes : Ex.mode = .own ∧ E.mode = .own ∨ Ex.mode = .inout .replace ∧ E.mode = .own ∨
      Ex.mode = .bor ∧ E.mode = .bor)
    (hr : RhsT Γ F r E Γ1) (hty : E.ty = Ex.ty) (hxd : x ∉ roots E.vdeps)
    {v : Val} {o : Bool} (he : EvalR m r (.ok v o m1)) {sl : Slot} (hsl : m1.st x = some sl)
    {a' : Nat → Bool} (hd : DropSlot m1.alloc sl a') (hpin : NoPin Γ x)
    (hds1 : DtorSafe Γ1 .replace false x) :
    RhsPost m ({ m1 with alloc := a' }.set x ⟨o, some v⟩) Γ
      (setE (kill .replace false x Γ1) x { r.bindE x E with mode := Ex.mode }) F := by
  have post := assign_post hanch hx hxF (NoHeld.of_rootb hno (rhs_pres hi hanch hr he hnoR).1.cmode
      (rhs_pres hi hanch hr he hnoR).1.rootb) hmodes (rhs_pres hi hanch hr he hnoR).1 (rhs_pres hi hanch hr he hnoR).2
    (RhsT.dtor_false hr) hty hxd hsl hd hpin hds1 (hr.freshOK hi.fresh).2.1
  -- S2b: an owner moved out of `y` holds what was rooted at `y` as rooted at `x`
  rcases r.bindE_casesM x E Ex.mode with hb | ⟨y, hry, hmo, hb⟩
  · rw [hb]; exact post
  rw [hb]
  by_cases hyx : y = x
  · subst hyx; rw [Entry.rootTo_self]; exact post
  obtain ⟨hyst, Ey, hEy, hyos⟩ := hr.moveSlot hi he hry hmo
  have h2 := post.rootTo (x := x) (y := y) (E := { E with mode := Ex.mode }) (by simp [setE])
    (by rcases hmodes with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨_, h2⟩
        · simp [h1, Mode.ownSlot]
        · simp [h1, Mode.ownSlot]
        · rw [hmo] at h2; cases h2)
    (RhsT.dtor_false hr).2 (by simp [Mem.set, upd_ne _ _ hyx]; exact hyst)
    ⟨killE .replace false x Ey, by simp [setE, upd_ne _ _ hyx, A2.kill, hEy], by rw [killE_mode]; exact hyos⟩
    (fun hl hn => hr.noRootFrom hi.noSelf.noSelfDep hry hl (by
      rcases hn with h | h
      · exact Or.inl h
      · exfalso; simp only at h
        rcases hmodes with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨h1, _⟩ <;> rw [h1] at h <;> cases h))
  rwa [setE_setE_same] at h2

/-- `vec_free x`: the tree is released, the slot's flag cleared. -/
theorem step_free {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {x : Var} {E : Entry} (hx : Γ x = some E) (hm : E.mode = .own) (hxF : x ∉ F) (hno : NoHeld Γ x)
    {t : Val} (ht : m.st x = some ⟨true, some t⟩) {a' : Nat → Bool} (hf : Frees m.alloc t a')
    (hpin : EndOK Γ x) :
    MInv ({ m with alloc := a' }.set x ⟨true, none⟩)
      (setE (kill .replace false x Γ) x { E with live := false, dtor := false }) := by
  obtain ⟨sl, hsl, hok, hslot⟩ := hi.slotS x E hx (hi.noDyn x E hx)
  rw [ht] at hsl; cases hsl
  have hos : E.mode.ownSlot = true := by rw [hm]; rfl
  obtain ⟨_, hown, _⟩ := hslot
  obtain ⟨hvec, _, _⟩ := hown hos
  refine hi.change hanch hx hxF (hpin.1.kills _ _) (HeldSpared.of_none hno _ _)
    (by rw [hm]; simp) (fun o ho => by simp [upd_ne _ _ ho])
    (hi.heap.release ht (DropSlot.owned hf) ⟨true, none⟩ (fun _ T hT => by cases hT)) rfl
    (fun k hk => by cases k <;> simp [Eff.kills] at hk) ?_ hpin.2.1 (fun h => by cases h) (by simp)
    (fun h => absurd rfl h) (PkgKeep.noval hi (fun o ho => by simp [upd_ne _ _ ho]) (by simp))
    (fun T h => by simp at h)
  have hs : SlotOK ({ m with alloc := a' }.set x ⟨true, none⟩) { E with live := false, dtor := false } ⟨true, none⟩ :=
    ⟨by simp [hos], fun _ => ⟨hvec, fun T h => (by cases h), fun h => (by simp at h)⟩,
      fun h => (by simp at h)⟩
  refine ⟨⟨true, none⟩, by simp, hok, hs, rfl, (fun h => by simp at h), rfl, (fun h => by simp at h),
    (fun h => by simp at h), (fun T h => by simp at h), fun hd _ hn dep hdd hnm => ?_, fun h => by simp at h,
    fun hd => hi.wf.view x E hx hd, ArmOK.of_none rfl, fun _ T h => by simp at h, FreshE.of_ownSlot hos,
    fun _ T h => by simp at h, fun h => by simp at h⟩
  obtain ⟨Er, hEr, hroot⟩ := hi.wf.dtor x E hx hd hos (Or.inl hn) dep hdd hnm
  by_cases hrx : dep.root = x
  · exact Or.inl ⟨hrx, Mode.isRoot_of_ownSlot hos⟩
  · exact Or.inr ⟨hrx, killE .replace false x Er, by simp [A2.kill, hEr], by rw [killE_mode]; exact hroot⟩

theorem HeapOK.remove {m : Mem} (hh : HeapOK m) {x : Var} {sl : Slot} (hx : m.st x = some sl)
    {a' : Nat → Bool} (hd : DropSlot m.alloc sl a') : HeapOK ({ m with alloc := a' }.remove x) := by
  have hown : ∀ o U, OwnedAt ({ m with alloc := a' }.remove x) o U → o ≠ x ∧ OwnedAt m o U :=
    fun o U h => ownedAt_remove.mp h
  cases hd with
  | owned hf => exact hh.without hx _ hown (fun i hi => hf.other hi) (Nat.le_refl _)
  | moved =>
    exact ⟨fun o U h => hh.nodup o U (hown o U h).2,
      fun o1 o2 U1 U2 hne h1 h2 => hh.disj o1 o2 U1 U2 hne (hown o1 U1 h1).2 (hown o2 U2 h2).2,
      fun o U h => hh.alloc o U (hown o U h).2,
      hh.blk.frame rfl (Nat.le_refl _) (fun _ _ => rfl) (fun o U h i hi => hh.notPay (hown o U h).2 hi),
      hh.views⟩
  | borrowed =>
    exact ⟨fun o U h => hh.nodup o U (hown o U h).2,
      fun o1 o2 U1 U2 hne h1 h2 => hh.disj o1 o2 U1 U2 hne (hown o1 U1 h1).2 (hown o2 U2 h2).2,
      fun o U h => hh.alloc o U (hown o U h).2,
      hh.blk.frame rfl (Nat.le_refl _) (fun _ _ => rfl) (fun o U h i hi => hh.notPay (hown o U h).2 hi),
      hh.views⟩

/-- The end of `x`'s scope: its value, if it owns one, is dropped. -/
theorem step_scopeExit {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {x : Var} {E : Entry} (hx : Γ x = some E) (hnrb : E.mode ≠ .rootb) (hxF : x ∉ F) (hno : NoHeld Γ x)
    {sl : Slot} (hsl : m.st x = some sl) {a' : Nat → Bool} (hd : DropSlot m.alloc sl a')
    (hpin : EndOK Γ x) :
    MInv ({ m with alloc := a' }.remove x) (exitScope x Γ) :=
  hi.change hanch hx hxF (hpin.1.kills _ _) (HeldSpared.of_none hno _ _) hnrb (fun o ho => by simp [upd_ne _ _ ho])
    (hi.heap.remove hsl hd) rfl
    (fun k hk => by cases k <;> simp [Eff.kills] at hk) (show _ = none by simp) hpin.2.1 (fun _ => hpin.2.2)
    (fun _ => rfl) (fun _ _ h => by cases h)
    (PkgKeep.noval hi (fun o ho => by simp [Mem.remove, upd_ne _ _ ho]) (by simp [Mem.remove])) trivial

/-- Growing a tree by one element, its buffer moving or not. -/
theorem HeapOK.grow {m : Mem} (hh : HeapOK m) {x : Var} {t : Ty} {c d : Nat} {es : List Val}
    (hT : m.st x = some ⟨true, some (.node t c d es)⟩) {v : Val} (hnd : v.ids.Nodup)
    (hal : ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
    (hdis : ∀ o U, OwnedAt m o U → ∀ i ∈ v.ids, i ∉ U.ids) (hnp : ∀ i ∈ v.ids, ¬ PayAddr m i)
    {d' : Nat} {A' : Nat → Bool} {N' : Nat}
    (hre : (d' = d ∧ A' = m.alloc ∧ N' = m.nid) ∨
      (d' = m.nid ∧ A' = upd (upd m.alloc d false) m.nid true ∧ N' = m.nid + 1)) :
    HeapOK ({ m with alloc := A', nid := N' }.set x ⟨true, some (.node t c d' (es ++ [v]))⟩) := by
  have hnT := hh.nodup x _ hT
  have halT := hh.alloc x _ hT
  have hvT : ∀ i ∈ v.ids, i ∉ (Val.node t c d es).ids := hdis x _ hT
  simp only [ids_node, List.nodup_cons, List.mem_cons, not_or] at hnT
  have hNle : m.nid ≤ N' := by rcases hre with ⟨_, _, rfl⟩ | ⟨_, _, rfl⟩ <;> omega
  -- addresses other than the moved buffer keep their liveness
  have hA : ∀ i, i ≠ d → i ≠ m.nid → A' i = m.alloc i := by
    intro i h1 h2
    rcases hre with ⟨_, rfl, _⟩ | ⟨_, rfl, _⟩
    · rfl
    · rw [upd_ne _ _ h2, upd_ne _ _ h1]
  have hown : ∀ o U, OwnedAt ({ m with alloc := A', nid := N' }.set x
      ⟨true, some (.node t c d' (es ++ [v]))⟩) o U →
      (o = x ∧ U = .node t c d' (es ++ [v])) ∨ (o ≠ x ∧ OwnedAt m o U) := by
    intro o U hU
    rcases ownedAt_set.mp hU with ⟨h1, h2⟩ | h
    · cases h2; exact Or.inl ⟨h1, rfl⟩
    · exact Or.inr h
  -- the new tree's addresses
  have hmem : ∀ i, i ∈ (Val.node t c d' (es ++ [v])).ids →
      i = c ∨ i = d' ∨ i ∈ idsL es ∨ i ∈ v.ids := by
    intro i hi
    simp only [ids_node, idsL_append, idsL_cons, idsL_nil, List.append_nil, List.mem_cons,
      List.mem_append] at hi
    rcases hi with h | h | h | h
    · exact Or.inl h
    · exact Or.inr (Or.inl h)
    · exact Or.inr (Or.inr (Or.inl h))
    · exact Or.inr (Or.inr (Or.inr h))
  have hTids : ∀ i, (i = c ∨ i = d ∨ i ∈ idsL es) → i ∈ (Val.node t c d es).ids := by
    intro i h; simp only [ids_node, List.mem_cons]; exact h
  have hlt : ∀ i, (i = c ∨ i = d ∨ i ∈ idsL es) → i < m.nid := fun i h => (halT i (hTids i h)).2
  have hd'cases : d' = d ∨ d' = m.nid := by rcases hre with ⟨h, _⟩ | ⟨h, _⟩ <;> simp [h]
  have hblk : BlkOwn ({ m with alloc := A', nid := N' }.set x ⟨true, some (.node t c d' (es ++ [v]))⟩) :=
    hh.blk.frame rfl hNle
      (fun i hi => hA i (fun h => hh.notPay hT (by rw [h]; simp) hi)
        (fun h => by have := (hh.payAlloc hi).2; omega))
      (fun o U hU i hi hp => by
        rcases hown o U hU with ⟨_, rfl⟩ | ⟨_, h⟩
        · rcases hmem i hi with h | h | h | h
          · exact hh.notPay hT (by rw [h]; simp) hp
          · rcases hd'cases with h' | h' <;> rw [h'] at h
            · exact hh.notPay hT (by rw [h]; simp) hp
            · have := (hh.payAlloc hp).2; omega
          · exact hh.notPay hT (by simp [h]) hp
          · exact hnp i h hp
        · exact hh.notPay h hi hp)
  refine ⟨fun o U hU => ?_, fun o1 o2 U1 U2 hne h1 h2 => ?_, fun o U hU i hi => ?_, hblk, hh.views⟩
  · rcases hown o U hU with ⟨_, rfl⟩ | ⟨_, h⟩
    · simp only [ids_node, idsL_append, idsL_cons, idsL_nil, List.append_nil, List.nodup_cons,
        List.mem_cons, List.mem_append, not_or, List.nodup_append]
      have hc_lt := hlt c (Or.inl rfl)
      refine ⟨⟨?_, ?_, ?_⟩, ⟨?_, ?_⟩, hnT.2.2, hnd, fun a ha b hb => ?_⟩
      · rcases hd'cases with rfl | rfl
        · exact hnT.1.1
        · omega
      · exact hnT.1.2
      · exact fun h => hvT c h (hTids c (Or.inl rfl))
      · rcases hd'cases with rfl | rfl
        · exact hnT.2.1
        · exact fun h => by have := hlt _ (Or.inr (Or.inr h)); omega
      · rcases hd'cases with rfl | rfl
        · exact fun h => hvT d' h (hTids d' (Or.inr (Or.inl rfl)))
        · exact fun h => by have := (hal _ h).2; omega
      · intro hab; subst hab; exact hvT a hb (hTids a (Or.inr (Or.inr ha)))
    · exact hh.nodup o U h
  · have key : ∀ o U, o ≠ x → OwnedAt m o U → ∀ i ∈ (Val.node t c d' (es ++ [v])).ids, i ∉ U.ids := by
      intro o U hox hU i hi hiU
      rcases hmem i hi with rfl | rfl | h | h
      · exact hh.disj x o _ U (Ne.symm hox) hT hU _ (hTids _ (Or.inl rfl)) hiU
      · rcases hd'cases with rfl | rfl
        · exact hh.disj x o _ U (Ne.symm hox) hT hU _ (hTids _ (Or.inr (Or.inl rfl))) hiU
        · have := (hh.alloc o U hU _ hiU).2; omega
      · exact hh.disj x o _ U (Ne.symm hox) hT hU _ (hTids _ (Or.inr (Or.inr h))) hiU
      · exact hdis o U hU i h hiU
    rcases hown o1 U1 h1 with ⟨rfl, rfl⟩ | ⟨ho1, h1'⟩ <;> rcases hown o2 U2 h2 with ⟨rfl, rfl⟩ | ⟨ho2, h2'⟩
    · exact absurd rfl hne
    · exact key o2 U2 ho2 h2'
    · exact fun i hi hi' => key o1 U1 ho1 h1' i hi' hi
    · exact hh.disj o1 o2 U1 U2 hne h1' h2'
  · rcases hown o U hU with ⟨_, rfl⟩ | ⟨hox, h⟩
    · show A' i = true ∧ i < N'
      rcases hmem i hi with rfl | rfl | h | h
      · have hcd : i ≠ d := hnT.1.1
        have hcn := hlt i (Or.inl rfl)
        exact ⟨by rw [hA i hcd (by omega)]; exact (halT i (hTids i (Or.inl rfl))).1, by omega⟩
      · rcases hre with ⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩
        · exact halT i (hTids i (Or.inr (Or.inl rfl)))
        · exact ⟨by simp, by omega⟩
      · have hid : i ≠ d := fun h' => hnT.2.1 (h' ▸ h)
        have hin := hlt i (Or.inr (Or.inr h))
        exact ⟨by rw [hA i hid (by omega)]; exact (halT i (hTids i (Or.inr (Or.inr h)))).1, by omega⟩
      · have hid : i ≠ d := fun h' => hvT i h (hTids i (Or.inr (Or.inl h')))
        have hin := (hal i h).2
        exact ⟨by rw [hA i hid (by omega)]; exact (hal i h).1, by omega⟩
    · obtain ⟨ha, hl'⟩ := hh.alloc o U h i hi
      have hid : i ≠ d := fun h' => hh.disj x o _ U (Ne.symm hox) hT h d
        (hTids d (Or.inr (Or.inl rfl))) (h' ▸ hi)
      exact ⟨by show A' i = true; rw [hA i hid (by omega)]; exact ha, by show i < N'; omega⟩

/-- A view valid through a root other than an owner `x` that is not lent
    out does not point into `x`'s tree. -/
theorem viewAt_not_in {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {x : Var} (hxF : x ∉ F) {T : Val} (hT : m.st x = some ⟨true, some T⟩) {dep : Dep}
    (hr : ∃ Er, Γ dep.root = some Er ∧ Er.mode.isRoot = true) (hne : dep.root ≠ x)
    {d o l : Nat} {s : Ty} (ha : ViewAt m dep d o l s) : ∀ u c es, ¬ Sub (.node u c d es) T := by
  intro u c es hsub
  obtain ⟨c', es', _, hla, _, _⟩ := ha
  rcases hla with ⟨n0, hrn, hk⟩ | ⟨_, _, k, bl, hk, hsP, _⟩
  case inr =>
    exact owned_pay_head hi.heap hT hk hsub hsP (i := d) (by simp [Val.head]) (by simp [Val.head])
  have hN : Sub (.node s c' d es') n0 := hk.sub
  obtain ⟨Er, hEr, hroot⟩ := hr
  rcases hrn.node with ⟨T0, hown, htop⟩ | ⟨w1, c1, hc, ht1, hnode⟩ | ⟨w1, d1, o1, l1, hc, ht1, hdata⟩ |
    ⟨w1, k1, q1, hc, ht1, rfl⟩ | ⟨w1, k1, hc, ht1, rfl⟩
  · exact hne (owned_unique hi.heap hown hT (hN.trans htop.sub) hsub (i := d) (by simp [Val.head])
      (by simp [Val.head])).1
  rotate_left 2
  · scases hN
  · cases hN
  all_goals
    obtain ⟨sl, hsl, _, hso, _, _⟩ := hi.slotS dep.root Er hEr (hi.noDyn dep.root Er hEr)
    have hrb : Er.mode = .rootb := by
      rw [hc] at hsl; cases hsl
      cases hme : Er.mode with
      | own => rw [hme] at hso; simp [Mode.ownSlot] at hso
      | inout b => exact absurd hme (hi.noInout _ Er b hEr)
      | region => exact absurd hme (hi.noRegion _ Er hEr)
      | dyn => exact absurd hme (hi.noDyn _ Er hEr)
      | rootb => rfl
      | bor => rw [hme] at hroot; simp [Mode.isRoot] at hroot
  · rcases rootb_anchor hi hanch dep.root Er n0 hEr hrb
      (Or.inr (Or.inl ⟨w1, c1, hc, ht1, hnode⟩))
      (by obtain ⟨_, _, _, h⟩ := hnode.eq; rw [h]; intro _ _ h'; scases h') with
      ⟨o', T', hoF, hoT, hsT⟩ | ⟨k, bl, hk, hsP⟩
    · have := (owned_unique hi.heap hoT hT (hN.trans hsT) hsub (i := d) (by simp [Val.head])
        (by simp [Val.head])).1
      subst this; exact hxF hoF
    · exact owned_pay_head hi.heap hT hk hsub (hN.trans hsP) (i := d) (by simp [Val.head])
        (by simp [Val.head])
  · rcases rootb_anchor hi hanch dep.root Er n0 hEr hrb
      (Or.inr (Or.inr (Or.inl ⟨w1, d1, o1, l1, hc, ht1, hdata⟩)))
      (by obtain ⟨_, _, _, h⟩ := hdata.eq; rw [h]; intro _ _ h'; scases h') with
      ⟨o', T', hoF, hoT, hsT⟩ | ⟨k, bl, hk, hsP⟩
    · have := (owned_unique hi.heap hoT hT (hN.trans hsT) hsub (i := d) (by simp [Val.head])
        (by simp [Val.head])).1
      subst this; exact hxF hoF
    · exact owned_pay_head hi.heap hT hk hsub (hN.trans hsP) (i := d) (by simp [Val.head])
        (by simp [Val.head])

theorem push_growN {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F)
    {x : Var} {Ex : Entry} (hx : Γ1 x = some Ex) (hl : Ex.live = true) (hcan : canDo Ex.mode .realloc)
    (hxF : x ∉ F) {t : Ty} (hty : Ex.ty = .vec t)
    {t' : Ty} {c d : Nat} {es : List Val} (hT : m1.st x = some ⟨true, some (.node t' c d es)⟩)
    {v : Val} {D N : List Dep} (hp : PushedN m1 Γ1 t v D N) (hxD : x ∉ roots D)
    (hD : t.holdsView = false → D = []) {d' : Nat} {A' : Nat → Bool} {N' : Nat}
    (hre : (d' = d ∧ A' = m1.alloc ∧ N' = m1.nid) ∨
      (d' = m1.nid ∧ A' = upd (upd m1.alloc d false) m1.nid true ∧ N' = m1.nid + 1))
    (hds : DtorSafe Γ1 .realloc t.holdsView x) (hhs : HeldSpared Γ1 .realloc t.holdsView x) (hnin : NamesIn v (Ex.held ++ D))
    (hof : OwnFree x Ex) {hf : Bool} :
    MInv ({ m1 with alloc := A', nid := N' }.set x ⟨true, some (.node t' c d' (es ++ [v]))⟩)
      (setE (kill .realloc t.holdsView x Γ1) x { Ex with held := Ex.held ++ D, heldFresh := hf }) := by
  have hm : Ex.mode = .own := by
    rcases hcan with h | ⟨b, h, _⟩
    · exact h
    · exact absurd h (hi.noInout x Ex b hx)
  have hos : Ex.mode.ownSlot = true := by rw [hm]; rfl
  obtain ⟨T, hT', hwT, hvsT⟩ := hi.own_val hx hl hos
  rw [hT] at hT'; cases hT'
  rw [hty] at hwT hvsT
  have htt : t' = t := by cases hwT; rfl
  subst htt
  let m' := { m1 with alloc := A', nid := N' }.set x ⟨true, some (.node t' c d' (es ++ [v]))⟩
  have hst : ∀ o, o ≠ x → m'.st o = m1.st o := fun o ho => by simp [m', upd_ne _ _ ho]
  have hwT' : WFv (.vec t') (.node t' c d' (es ++ [v])) := by
    refine WFv.node fun e he => ?_
    rcases List.mem_append.mp he with h | h
    · exact hwT.elem rfl h
    · simp at h; subst h; exact hp.wf
  have hnint : Ex.ty ≠ .int := by rw [hty]; simp
  have hrootH : ∀ dep ∈ Ex.held, ∃ Er, Γ1 dep.root = some Er ∧ Er.mode.isRoot = true :=
    fun dep hd => wf_held hi hx hl hnint dep.root (List.mem_map_of_mem hd)
  -- AGORA-1179: a push asks `OwnFree`, so the tree views none of itself
  have hsfT := hi.selfOwn x Ex _ hx hT (Or.inl ⟨hl, hof⟩)
  -- the grown tree views none of itself
  have hsfn : SelfFree (.node t' c d' (es ++ [v])) := by
    intro d0 o0 l0 hv u c0 es0 hn
    have split : ∀ {w : Val}, Sub w (.node t' c d' (es ++ [v])) →
        w = .node t' c d' (es ++ [v]) ∨ Sub w (.node t' c d es) ∨ Sub w v := by
      intro w hw
      rcases hw.cases' with h | ⟨e, hc, hs⟩
      · exact Or.inl h
      · cases hc with
        | elem he =>
          rcases List.mem_append.mp he with h | h
          · exact Or.inr (Or.inl (Sub.child h hs))
          · simp at h; subst h; exact Or.inr (Or.inr hs)
    -- a node of the new tree with buffer `d0` lies in the old tree, or in `v`, or is fresh
    have hnode : (d0 = m1.nid ∧ d' = m1.nid) ∨ (∃ u1 c1 es1, Sub (.node u1 c1 d0 es1) (.node t' c d es)) ∨
        Sub (.node u c0 d0 es0) v := by
      rcases split hn with h | h | h
      · cases h
        rcases hre with ⟨rfl, _⟩ | ⟨rfl, _⟩
        · exact Or.inr (Or.inl ⟨t', c, es, Sub.refl _⟩)
        · exact Or.inl ⟨rfl, rfl⟩
      · exact Or.inr (Or.inl ⟨_, _, _, h⟩)
      · exact Or.inr (Or.inr h)
    have hfresh : ∀ (U : Val) (ox : Var), OwnedAt m1 ox U → d0 ∈ U.ids → d0 ≠ m1.nid := by
      intro U ox hU hd heq
      have := (hi.heap.alloc ox U hU d0 hd).2; omega
    rcases split hv with h | h | h
    · cases h
    · obtain ⟨s, hin⟩ := hwT.sub_view h
      obtain ⟨d1, o1, l1, hv1, hvo⟩ := hvsT s _ hin
      cases hv1
      have hown' := hvo.elim (fun ⟨_, _, ha⟩ => ha.owned hi.heap) (fun hsv => .inr hsv.payAddr)
      rcases hnode with ⟨rfl, _⟩ | ⟨u', c', es', hs'⟩ | hs'
      · rcases hown' with ⟨ox, U, hU, hdU⟩ | hpa
        · exact hfresh U ox hU hdU rfl
        · have := (hi.heap.payAlloc hpa).2; omega
      · exact hsfT _ o0 l0 h u' c' es' hs'
      · rcases hown' with ⟨ox, U, hU, hdU⟩ | hpa
        · exact hp.dis ox U hU _ (hs'.ids _ (by simp)) hdU
        · exact hp.np _ (hs'.ids _ (by simp)) hpa
    · obtain ⟨s, hin⟩ := hp.wf.sub_view h
      obtain ⟨d1, o1, l1, hv1, hvo⟩ := hp.vs s _ hin
      cases hv1
      have hown' := hvo.elim (fun ⟨_, _, ha⟩ => ha.owned hi.heap) (fun hsv => .inr hsv.payAddr)
      rcases hnode with ⟨rfl, _⟩ | ⟨u', c', es', hs'⟩ | hs'
      · rcases hown' with ⟨ox, U, hU, hdU⟩ | hpa
        · exact hfresh U ox hU hdU rfl
        · have := (hi.heap.payAlloc hpa).2; omega
      · -- AGORA-980: a static literal's text is in no owned tree
        rcases hvo with ⟨dep, hd, ha⟩ | hsv
        · have hne : dep.root ≠ x := fun heq => hxD (heq ▸ List.mem_map_of_mem hd)
          exact viewAt_not_in hi hanch hxF hT (hp.root dep.root (List.mem_map_of_mem hd)) hne ha
            u' c' es' hs'
        · exact hi.heap.notPay hT ((hs'.trans (Sub.refl _)).ids _ (by simp)) hsv.payAddr
      · exact hp.sf _ o0 l0 h u c0 es0 hs'
  -- A3.1: the grown tree's shares are the old tree's and the pushed value's
  have hshN : SharesOK m' (.vec t') (.node t' c d' (es ++ [v])) := by
    have h0 := hi.shares x Ex _ _ hx hT rfl rfl
    rw [hty] at h0
    exact h0.node_push hp.sh rfl
  have hvsN : ViewsOK m' Ex.ty (.node t' c d' (es ++ [v])) (Ex.held ++ D) := by
    rw [hty]
    intro s w hin
    cases hin with
    | child he hin =>
      rename_i e
      rcases List.mem_append.mp he with h | h
      · obtain ⟨d0, o0, l0, rfl, hvo⟩ := hvsT s _ (ViewIn.child h hin)
        rcases hvo.symm with hsv | ⟨dep, hd, ha⟩
        · exact ⟨d0, o0, l0, rfl, .inr (by sview_keep hsv)⟩
        refine ⟨d0, o0, l0, rfl, .inl ⟨dep, List.mem_append_left _ hd, ?_⟩⟩
        obtain ⟨r, k⟩ := dep
        by_cases hne : r = x
        · subst hne
          by_cases hks : k = .share
          · -- (AGORA-1159: none of its views is through `x`, `MInv.noSelf`)
            subst hks; exact absurd rfl (hi.noSelf.noSelfDep _ Ex hx hl (Or.inl hnint) _ (List.mem_append_right _ hd) rfl (fun h => by cases h))
          · by_cases hko : k = .own
            · subst hko; exact absurd rfl (hof _ hd rfl)
            · exact (viewAt_not_self hT hsfT (ViewIn.child h hin)
                (fun h => (Kind.viaPay_cases h).elim hks hko) ha).elim
        exact (keep_notx hi hanch hxF hst (hrootH _ hd) hne).1 d0 o0 l0 s ha
      · simp at h; subst h
        obtain ⟨d0, o0, l0, rfl, hvo⟩ := hp.vs s _ hin
        rcases hvo.symm with hsv | ⟨dep, hd, ha⟩
        · exact ⟨d0, o0, l0, rfl, .inr (by sview_keep hsv)⟩
        refine ⟨d0, o0, l0, rfl, .inl ⟨dep, List.mem_append_right _ hd, ?_⟩⟩
        have hne : dep.root ≠ x := fun heq => hxD (heq ▸ List.mem_map_of_mem hd)
        exact (keep_notx hi hanch hxF hst (hp.root dep.root (List.mem_map_of_mem hd)) hne).1
          d0 o0 l0 s ha
  refine hi.change hanch hx hxF (fun _ _ _ _ ⟨r, k⟩ _ hb hk => by cases k <;> simp_all [Kind.bound, Eff.kills]) hhs
    (by rw [hm]; simp) hst (hi.heap.grow hT hp.nd hp.al hp.dis hp.np hre) rfl ?_ ?_ hds (fun h => by cases h) (by simp)
    (fun _ Ex' hx' hl0 hh0 hhv => by
      simp only [Option.some.injEq] at hx'; subst hx'
      rw [hty] at hhv
      exact ⟨hl0, by simp [hh0, hD hhv]⟩)
    (PkgKeep.of_edit hi hanch hx hxF hT hst
      (fun T' hT' fs te ms ev cs hP => by
        simp only [m', Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq, true_and] at hT'
        subst hT'
        rcases hP.cases' with h | ⟨e, hc, hs⟩
        · cases h
        · cases hc with
          | elem he =>
            rcases List.mem_append.mp he with h | h
            · exact Or.inl (Sub.child h hs)
            · simp at h; subst h
              exact Or.inr fun i hi' => ⟨fun r U hU hiU => hp.dis r U hU i (hs.ids i hi') hiU,
                hp.np i (hs.ids i hi')⟩)
      (fun T' hT' t1 c1 d1 es1 hs => by
        simp only [m', Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq, true_and] at hT'
        subst hT'
        rcases hs.cases' with h | ⟨e, hc, hs'⟩
        · cases h
          cases hhv : t'.holdsView
          · refine Or.inl ⟨t', d, es, Sub.refl _, Or.inr fun i o l hv' => hwT'.noView (by simpa [Ty.holdsView] using hhv) hv',
              fun i o l hv' => ?_⟩
            rcases hv'.cases' with h | ⟨e, hc, hsv⟩
            · cases h
            · cases hc with
              | elem he =>
                rcases List.mem_append.mp he with h | h
                · exact Sub.child h hsv
                · simp at h; subst h; exact absurd hsv (hp.wf.noView hhv)
          · refine Or.inr (Or.inr (Or.inl ⟨t', d, es, rfl, ?_, by simp [Eff.kills], by simp [Eff.kills]⟩))
            -- (AGORA-1408: the buffer kept, or a fresh one)
            rcases hre with ⟨rfl, _, _⟩ | ⟨rfl, _, _⟩
            · exact Or.inl rfl
            · exact Or.inr ⟨fun r U hU hiU => Nat.lt_irrefl _ (hi.heap.alloc r U hU _ hiU).2,
                fun hp' => Nat.lt_irrefl _ (hi.heap.payAlloc hp').2⟩
        · cases hc with
          | elem he =>
            rcases List.mem_append.mp he with h | h
            · exact Or.inl ⟨t1, d1, es1, Sub.child h hs', Or.inl rfl, fun _ _ _ h => h⟩
            · simp at h; subst h
              exact Or.inr (Or.inl ⟨⟨fun r U hU hiU => hp.dis r U hU c1 (hs'.ids c1 (by simp [Val.ids])) hiU,
                hp.np c1 (hs'.ids c1 (by simp [Val.ids]))⟩,
                ⟨fun r U hU hiU => hp.dis r U hU d1 (hs'.ids d1 (by simp [Val.ids])) hiU,
                hp.np d1 (hs'.ids d1 (by simp [Val.ids]))⟩⟩))
      (fun Ex' o w hx' hl' hs i hn => by
        simp only [Option.some.injEq] at hx'; subst hx'
        simp only [m', Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq] at hs
        obtain ⟨_, rfl⟩ := hs
        obtain ⟨hc, o', l, hvi⟩ := PkgNames.own (E := { Ex with held := Ex.held ++ D, heldFresh := hf }) hos hn
        have hnf : ∀ i, ((∃ r T, m1.st r = some ⟨true, some T⟩ ∧ i ∈ T.ids) ∨ PayAddr m1 i) →
            ¬ FreshAddr m1 i := by
          rintro i (⟨r, T, hT1, hiT⟩ | hpa) ⟨h1, h2⟩
          · exact h1 r T hT1 hiT
          · exact h2 hpa
        rcases hvi.cases' with h | ⟨e, hce, hse⟩
        · cases h
        · cases hce with
          | elem he =>
            rcases List.mem_append.mp he with h | h
            · have hn0 : PkgNames m1 Γ1 Ex (.node t' c d es) i :=
                Or.inr (Or.inr (Or.inr ⟨hos, hc.left, o', l, Sub.child h hse⟩))
              exact ⟨hi.pkgFree x Ex true _ hx (Or.inl hl) hT i hn0, hnf i (hi.named_home hx (Or.inl hl) hT hn0)⟩
            · simp at h; subst h
              refine ⟨hp.pf hc.right i o' l hse, hnf i ?_⟩
              obtain ⟨s', hin⟩ := hp.wf.viewIn hse
              obtain ⟨d0, o0, l0, hvv, hvo⟩ := hp.vs s' _ hin
              cases hvv
              exact viewOr_home hi.heap hvo))
    (fun T' hT' _ => by
      simp only [m', Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq, true_and] at hT'
      subst hT'; exact hsfn)
  · intro k hk _
    have hev : Evolve m1 m' x t' c d d' es (es ++ [v]) := ⟨hT, by simp [m'], hwT', rfl⟩
    have hpfx : ∀ (i : Nat) (e : Val), es[i]? = some e → (es ++ [v])[i]? = some e := fun i e h => by
      rw [List.getElem?_append_left (List.getElem?_eq_some_iff.mp h).1]; exact h
    have hkv : k ≠ .view := by intro h; subst h; simp [Eff.kills] at hk
    exact ⟨hev.grow_vkeep hpfx hkv, hev.grow_hkeep hpfx (fun h => by subst h; simpa [Eff.kills] using hk)
      hkv hshN⟩
  · refine ⟨⟨true, some (.node t' c d' (es ++ [v]))⟩, by simp [m'], by rw [hty]; exact hi.tyok hx ▸ (by
        rw [hty]), ⟨by simp [hos], fun _ => ⟨by rw [hty]; rfl, fun U hU => by cases hU; rw [hty]; exact hwT',
        fun _ => ⟨_, rfl, ?_⟩⟩, fun h => by simp at h⟩, rfl, fun hl' hn r hr => ?_, rfl,
        fun _ _ => ?_, fun _ T hT => ?_, fun T hT => ?_, fun _ _ _ dep hdd _ => ?_,
        fun hd => hi.wf.arm x Ex hx hd, fun hd => hi.wf.view x Ex hx hd,
        -- (Agora #782: a binding `letd` made stays armed, and the grown
        -- tree's views are valid)
        fun hd _ T hT0 => ⟨(hi.armed x Ex _ hx hT hd hos _ rfl).1, by
          simp only [Option.some.injEq] at hT0; subst hT0; exact hvsN⟩,
        fun _ T hT => by cases hT; rw [hty]; exact hshN, FreshE.of_ownSlot hos,
        NoPkgS.of_wfv fun U hU => by cases hU; rw [hty]; exact hwT',
        fun _ hn dd hdd' hnm' hko => by
          simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append, List.mem_append] at hdd'
          refine NoReachX.le (ReachLe.kill _ _ _ _) ?_
          rcases hdd' with h | h
          · exact noSelf_old hi.noSelf hx hl (Or.inl hn) (by simp [Entry.vdeps, hos, h]) hnm' hko
          · refine ⟨fun he => hxD (he ▸ List.mem_map_of_mem (f := Dep.root) h), ?_⟩
            refine NoHeld.noReach hanch hxF (fun p E hp hm d hd hdx hha => ?_) dd.root
            have hv : t'.holdsView = true := by
              cases hvw : t'.holdsView
              · rw [hD hvw] at h; cases h
              · rfl
            have := hhs p E hp hm d hd hdx hha
            rw [hv] at this
            rcases hha.2.2.2 with hk | hk <;> rw [hk] at this <;> simp [Eff.kills] at this⟩
    rotate_right
    · simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append, List.mem_append] at hdd
      by_cases hrx : dep.root = x
      · exact Or.inl ⟨hrx, by rw [hm]; rfl⟩
      · refine Or.inr ⟨hrx, ?_⟩
        rcases hdd with hd | hd
        · obtain ⟨Er, hEr, hro⟩ := hrootH dep hd
          exact kill_root hEr hro
        · obtain ⟨Er, hEr, hro⟩ := hp.root dep.root (List.mem_map_of_mem hd)
          exact kill_root hEr hro
    · exact hvsN
    · simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append, roots, List.map_append,
        List.mem_append] at hr
      by_cases hrx : r = x
      · exact Or.inl ⟨hrx, by rw [hm]; rfl⟩
      · refine Or.inr ⟨hrx, ?_⟩
        rcases hr with hr | hr
        · obtain ⟨dep, hd, rfl⟩ := List.mem_map.mp hr
          obtain ⟨Er, hEr, hro⟩ := hrootH dep hd
          exact kill_root hEr hro
        · obtain ⟨Er, hEr, hro⟩ := hp.root r hr
          exact kill_root hEr hro
    · have hN := hi.names x Ex hx hl (Or.inl (by rw [hty]; simp))
      refine NameOK.transport (Γ := Γ1) (E := { Ex with held := Ex.held ++ D, heldFresh := hf }) ?_
        (fun r Er hrE hr hl' hh' ho' => ?_)
        (List.Subset.refl _)
      · intro d hd
        simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append, List.mem_append] at hd
        rcases hd with hd | hd
        · exact hN d (List.mem_append_right _ hd)
        · exact hp.nok d hd
      · by_cases hrx : r = x
        · subst hrx; rw [hx] at hr; cases hr
          simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append, hh', roots] at hrE
          exact absurd hrE hxD
        · exact ⟨Er, by simp [upd_ne _ _ hrx, kill, hr, killE_nil (root_vdeps ho' hh')], hl', hh', rfl, rfl⟩
    · simp only [Option.some.injEq] at hT; subst hT
      intro c hc
      simp only [Val.names, namesL_append, List.mem_append] at hc
      rcases hc with hc | hc
      · exact List.mem_append_left _ (hi.held x Ex _ _ hx hl hT rfl c (by simpa [Val.names] using hc))
      · simp only [namesL, List.append_nil] at hc
        exact hnin c hc
    · simp only [Option.some.injEq] at hT; subst hT
      intro fs te ms e cs hs
      rcases hs.cases' with h | ⟨e', hc, hs'⟩
      · cases h
      · cases hc with
        | elem he =>
          rcases List.mem_append.mp he with he | he
          · exact (hi.pkgs x _ _ hT rfl) fs te ms e cs (Sub.child he hs')
          · simp only [List.mem_singleton] at he; subst he; exact hp.pk fs te ms e cs hs'

/-- The owner's own push of a value it holds what it captures by name for. -/
theorem push_grow {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F)
    {x : Var} {Ex : Entry} (hx : Γ1 x = some Ex) (hl : Ex.live = true) (hcan : canDo Ex.mode .realloc)
    (hxF : x ∉ F) {t : Ty} (hty : Ex.ty = .vec t)
    {t' : Ty} {c d : Nat} {es : List Val} (hT : m1.st x = some ⟨true, some (.node t' c d es)⟩)
    {v : Val} {D : List Dep} (hp : Pushed m1 Γ1 t v D) (hxD : x ∉ roots D)
    (hD : t.holdsView = false → D = []) {d' : Nat} {A' : Nat → Bool} {N' : Nat}
    (hre : (d' = d ∧ A' = m1.alloc ∧ N' = m1.nid) ∨
      (d' = m1.nid ∧ A' = upd (upd m1.alloc d false) m1.nid true ∧ N' = m1.nid + 1))
    (hds : DtorSafe Γ1 .realloc t.holdsView x) (hhs : HeldSpared Γ1 .realloc t.holdsView x)
    (hof : OwnFree x Ex) {hf : Bool} :
    MInv ({ m1 with alloc := A', nid := N' }.set x ⟨true, some (.node t' c d' (es ++ [v]))⟩)
      (setE (kill .realloc t.holdsView x Γ1) x { Ex with held := Ex.held ++ D, heldFresh := hf }) :=
  push_growN hi hanch hx hl hcan hxF hty hT hp hxD hD hre hds hhs (fun c hc => List.mem_append_right _ (hp.nin c hc))
    hof

/-- Removing a borrowed slot leaves every other root's memory as it was. -/
theorem rootKeep_rmbor {m : Mem} {p : Var} {w : Option Val} (hp : m.st p = some ⟨false, w⟩)
    {r : Var} (hr : r ≠ p) : RootKeep m (m.remove p) r := by
  have hown : ∀ o T, OwnedAt m o T → OwnedAt (m.remove p) o T := fun o T hT => by
    refine ownedAt_remove.mpr ⟨fun h => ?_, hT⟩
    subst h; unfold OwnedAt at hT; rw [hp] at hT; cases hT
  refine ⟨fun n hn => ?_, fun o ho => by simp [upd_ne _ _ hr, ho]⟩
  rcases hn with ⟨T0, hn, ht⟩ | ⟨v, c, hc, ht, hnode⟩ | ⟨v, d, o', l, hc, ht, hdata⟩ | ⟨v, k, q, hc, ht, hn⟩ |
    ⟨v, k, hc, ht, hn⟩
  · exact Or.inl ⟨T0, by simp [upd_ne _ _ hr, hn], ht⟩
  · exact Or.inr (Or.inl ⟨v, c, by simp [upd_ne _ _ hr, hc], ht, hnode.mono hown (BlkLe.refl _)⟩)
  · exact Or.inr (Or.inr (Or.inl ⟨v, d, o', l, by simp [upd_ne _ _ hr, hc], ht, hdata.mono hown (BlkLe.refl _)⟩))
  · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨v, k, q, by simp [upd_ne _ _ hr, hc], ht, hn⟩)))
  · exact Or.inr (Or.inr (Or.inr (Or.inr ⟨v, k, by simp [upd_ne _ _ hr, hc], ht, hn⟩)))

theorem mem_reroot_of_ne {p : Var} {D ds : List Dep} {dep : Dep} (hd : dep ∈ ds) (hne : dep.root ≠ p) :
    dep ∈ reroot p D ds := by
  unfold reroot
  exact List.mem_flatMap.mpr ⟨dep, hd, by simp [hne]⟩

theorem mem_reroot_of_eq {p : Var} {D ds : List Dep} {k : Kind} (hd : ⟨p, k⟩ ∈ ds) {d' : Dep}
    (hd' : d' ∈ D) : ⟨d'.root, comp d'.kind k⟩ ∈ reroot p D ds := by
  unfold reroot
  exact List.mem_flatMap.mpr ⟨⟨p, k⟩, hd, by simp; exact ⟨d', hd', rfl, rfl⟩⟩

theorem mem_reroot {p : Var} {D ds : List Dep} {dep : Dep} (h : dep ∈ reroot p D ds) :
    (dep ∈ ds ∧ dep.root ≠ p) ∨ ∃ k d', ⟨p, k⟩ ∈ ds ∧ d' ∈ D ∧ dep = ⟨d'.root, comp d'.kind k⟩ := by
  unfold reroot at h
  obtain ⟨d0, hd0, hin⟩ := List.mem_flatMap.mp h
  by_cases hr : d0.root = p
  · simp only [hr, ↓reduceIte, List.mem_map] at hin
    obtain ⟨d', hd', rfl⟩ := hin
    obtain ⟨r, k⟩ := d0; simp only at hr; subst hr
    exact Or.inr ⟨k, d', hd0, hd', rfl⟩
  · simp only [hr, ↓reduceIte, List.mem_singleton] at hin
    subst hin; exact Or.inl ⟨hd0, hr⟩

/-- What `p`'s slot reaches is reached through `p`'s own dependencies. -/
theorem rootb_lands {m : Mem} (hh : HeapOK m) {p : Var} {E : Entry} {w : Val}
    (hp : m.st p = some ⟨false, some w⟩) (hok : ValOK m E.ty w E.path E.held) {n0 : Val}
    (hr : RootNode m p n0) (hn0 : ∀ k q, n0 ≠ Val.share k q) : ∃ d' ∈ E.path ++ E.held, Landed m d' n0 :=
  bor_lands hh hp hok hr hn0

theorem NamesIn.reroot {T : Val} {H : List Dep} (h : NamesIn T H) {p : Var} (D : List Dep)
    (hnp : ∀ d ∈ H, d.kind.isName = true → d.root ≠ p) : NamesIn T (reroot p D H) :=
  fun c hc => mem_reroot_of_ne (h c hc) (hnp _ (h c hc) rfl)

/-- Nothing holds by name a binding that does not own its slot. -/
theorem DepsNamed.not_root {Γ : Ctx} {D : List Dep} (h : DepsNamed Γ D) {p : Var}
    (hp : ∀ Ep, Γ p = some Ep → Ep.mode.ownSlot = false) :
    ∀ d ∈ D, d.kind.isName = true → d.root ≠ p := by
  intro d hd hk e
  obtain ⟨b, t, hkd⟩ : ∃ b t, d.kind = .name b t := by
    cases hdk : d.kind <;> simp_all [Kind.isName]
  obtain ⟨Er, hEr, _, _, _, ho, _⟩ := h d hd b t hkd
  rw [e] at hEr; rw [hp _ hEr] at ho; cases ho

section rbind
variable {m : Mem} {p : Var} {Ep : Entry} {w : Val}

theorem reroot_sub {D D' ds : List Dep} (h : D ⊆ D') : reroot p D ds ⊆ reroot p D' ds := by
  intro d hd
  rcases mem_reroot hd with ⟨hd0, hne⟩ | ⟨k, d', hk, hd', rfl⟩
  · exact mem_reroot_of_ne hd0 hne
  · exact mem_reroot_of_eq hk (h hd')

theorem lands_notName {k : Kind} {n n0 : Val} (h : Lands k n n0) : k.isName = false := by
  rcases h with ⟨rfl, _⟩ | ⟨rfl, _⟩ | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> rfl

/-- What lands through `p`, a borrowed slot, lands through one of `p`'s own
    dependencies, composed: `p` reaches memory only through them. A3.1: so
    does what lands through a share dependency on `p`, since `p` then
    reaches memory (`RootMem`: a handle or a share at the top of its value),
    and a share composed with anything is a share. -/
theorem reroot_landed (hh : HeapOK m) (hp : m.st p = some ⟨false, some w⟩)
    (hok : ValOK m Ep.ty w Ep.path Ep.held) {k : Kind} {n : Val} (hn : ∀ k q, n ≠ Val.share k q)
    (hla : Landed m ⟨p, k⟩ n) :
    ∃ d' ∈ Ep.path ++ Ep.held, d'.kind.isName = false ∧ Landed m ⟨d'.root, comp d'.kind k⟩ n := by
  rcases hla with ⟨n0, hr, hl⟩ | ⟨hk, hro, hin⟩
  · have hn0 : ∀ k q, n0 ≠ Val.share k q := fun k q h => hn k q (lands_share (h ▸ hl))
    obtain ⟨d', hd', hla1⟩ := rootb_lands hh hp hok hr hn0
    exact ⟨d', hd', hla1.notName, hla1.comp hl (hr.ne_fld hp)⟩
  · simp only at hk
    -- AGORA-1158: the payload is reached through a share in a node `p`
    -- reaches, which lands through one of `p`'s dependencies
    obtain ⟨kb, bl, hkb, hsub, hsr⟩ := hin
    obtain ⟨n0, k1, hr, hs1, f⟩ := hsr.first
    obtain ⟨d', hd', hla1⟩ := bor_arcLanded hh hp hok hr
    refine ⟨d', hd', hla1.notName, Or.inr ⟨?_, hla1.rootMem, kb, bl, hkb, hsub, f _ (hla1.shReach hs1)⟩⟩
    show (comp d'.kind k).viaPay = true
    have := hla1.notName
    rcases Kind.viaPay_cases hk with rfl | rfl <;>
      cases hk : d'.kind <;> simp_all [comp, Kind.isName, Kind.viaPay]

/-- ... and so does a share (`ArcLanded`). -/
theorem reroot_arcLanded (hh : HeapOK m) (hp : m.st p = some ⟨false, some w⟩)
    (hok : ValOK m Ep.ty w Ep.path Ep.held) {k : Kind} {k0 : Nat} {q : Option Val}
    (hla : ArcLanded m ⟨p, k⟩ (Val.share k0 q)) :
    ∃ d' ∈ Ep.path ++ Ep.held, d'.kind.isName = false ∧ ArcLanded m ⟨d'.root, comp d'.kind k⟩ (Val.share k0 q) := by
  rcases hla with ⟨n0, hr, hl⟩ | ⟨hk, _, hsr⟩
  · obtain ⟨d', hd', hla1⟩ := bor_arcLanded hh hp hok hr.node
    exact ⟨d', hd', hla1.notName, hla1.comp hl (hr.ne_fld hp)⟩
  · simp only at hk
    -- AGORA-1158: the share's block is reached through a share in a node
    -- `p` reaches, which lands through one of `p`'s dependencies
    obtain ⟨n0, k1, hr, hs1, f⟩ := (hsr k0 (Or.inl ⟨q, Sub.refl _⟩)).first
    obtain ⟨d', hd', hla1⟩ := bor_arcLanded hh hp hok hr
    refine ⟨d', hd', hla1.notName, Or.inr ⟨?_, hla1.rootMem, fun k' hs' => ?_⟩⟩
    · show (comp d'.kind k).viaPay = true
      have := hla1.notName
      rcases Kind.viaPay_cases hk with rfl | rfl <;>
        cases hk : d'.kind <;> simp_all [comp, Kind.isName, Kind.viaPay]
    rw [hs'.share_eq]; exact f _ (hla1.shReach hs1)

/-- ... and so does a cell share (A3.5's third cut): off a payload, which holds
    none, it lands where `p`'s value puts it, a handle's node or a cell share
    at its top. -/
theorem reroot_cellLanded (hh : HeapOK m) (hp : m.st p = some ⟨false, some w⟩)
    (hok : ValOK m Ep.ty w Ep.path Ep.held) (hpc : ∀ c, ¬ InPay m (.cell c)) {k : Kind} {c : Nat}
    (hla : CellLanded m ⟨p, k⟩ c) :
    ∃ d' ∈ Ep.path ++ Ep.held, d'.kind.isName = false ∧ CellLanded m ⟨d'.root, comp d'.kind k⟩ c := by
  obtain ⟨n0, hr, hl⟩ := hla
  have hnf := hr.ne_fld hp
  simp only at hl
  by_cases hc0 : ∃ c', n0 = .cell c'
  · obtain ⟨c', rfl⟩ := hc0
    have he := lands_cell hl
    cases he
    rcases hr.node with ⟨T, h, _⟩ | ⟨_, _, _, _, hn⟩ | ⟨_, _, _, _, _, _, hn⟩ | ⟨_, _, _, _, _, he⟩ |
      ⟨v, k', hc, ht, he⟩
    · rw [hp] at h; cases h
    · obtain ⟨_, _, _, h⟩ := hn.eq; cases h
    · obtain ⟨_, _, _, h⟩ := hn.eq; cases h
    · scases he
    · rw [hp] at hc; cases hc; cases he
      obtain ⟨d', hd', hla1⟩ := valOK_cell hok ht
      obtain ⟨n1, hr1, hl1⟩ := hla1
      exact ⟨d', hd', CellLanded.notName ⟨n1, hr1, hl1⟩, n1, hr1.comp hnf, lands_comp' hl1 hl⟩
  · have hn0 : ∀ k q, n0 ≠ Val.share k q := fun k q h => by
      subst h; have := lands_share hl; scases this
    obtain ⟨d', hd', hla1⟩ := rootb_lands hh hp hok hr hn0
    exact ⟨d', hd', hla1.notName, CellLanded.of_landed (hla1.comp hl (hr.ne_fld hp)) (hpc c)⟩

/-- What depended on `p` in way `k` now depends on what `p` borrowed: of it,
    what `p` reaches in memory (`D`) is enough. -/
theorem reroot_vkeep (hh : HeapOK m) (hp : m.st p = some ⟨false, some w⟩)
    (hok : ValOK m Ep.ty w Ep.path Ep.held) {D : List Dep} (_hDs : D ⊆ Ep.path ++ Ep.held)
    (hDm : ∀ d ∈ Ep.path ++ Ep.held, d.kind.isName = false → d ∈ D) (hlt : ∀ d' ∈ D, d'.root ≠ p)
    {ds : List Dep} {dep : Dep} (hd : dep ∈ ds) {d o l : Nat} {s : Ty}
    (ha : ViewAt m dep d o l s) : ∃ dep' ∈ reroot p D ds, ViewAt (m.remove p) dep' d o l s := by
  obtain ⟨c, es, hk, hla, hlen, hw⟩ := ha
  by_cases hrp : dep.root = p
  · obtain ⟨r, k⟩ := dep
    simp only at hrp hk; subst hrp
    obtain ⟨d', hd', hnm, hla1⟩ := reroot_landed hh hp hok (by intro _ _ h; scases h) hla
    have hdD := hDm d' hd' hnm
    exact ⟨⟨d'.root, comp d'.kind k⟩, mem_reroot_of_eq hd hdD, c, es, comp_ne_self hk,
      hla1.keep (rootKeep_rmbor hp (hlt d' hdD)) (BlkLe.refl _), hlen, hw⟩
  · exact ⟨dep, mem_reroot_of_ne hd hrp, c, es, hk, hla.keep (rootKeep_rmbor hp hrp) (BlkLe.refl _),
      hlen, hw⟩

theorem reroot_views (hh : HeapOK m) (hp : m.st p = some ⟨false, some w⟩)
    (hok : ValOK m Ep.ty w Ep.path Ep.held) {D : List Dep} (hDs : D ⊆ Ep.path ++ Ep.held)
    (hDm : ∀ d ∈ Ep.path ++ Ep.held, d.kind.isName = false → d ∈ D) (hlt : ∀ d' ∈ D, d'.root ≠ p)
    {τ : Ty} {T : Val} {H : List Dep} (hv : ViewsOK m τ T H) :
    ViewsOK (m.remove p) τ T (reroot p D H) := by
  intro s v hin
  obtain ⟨d, o, l, rfl, ⟨dep, hd, ha⟩ | hsv⟩ := hv s v hin
  · obtain ⟨dep', hd', ha'⟩ := reroot_vkeep hh hp hok hDs hDm hlt hd ha
    exact ⟨d, o, l, rfl, .inl ⟨dep', hd', ha'⟩⟩
  · exact ⟨d, o, l, rfl, .inr (hsv.of_blk rfl)⟩

/-- A value valid before `p`'s scope ends is valid after, through what `p`
    borrowed.  A closure's environment, valid through what only reads, stays
    so: it is rerooted through what `p` reaches only reading, which keeps
    everything `p` reaches in memory. -/
theorem reroot_valOK_gen (hh : HeapOK m) (hp : m.st p = some ⟨false, some w⟩)
    (hok : ValOK m Ep.ty w Ep.path Ep.held) (hpc : ∀ c, ¬ InPay m (.cell c))
    {τ : Ty} {v : Val} {P H : List Dep} (hv : ValOK m τ v P H) :
    ∀ {D : List Dep}, D ⊆ Ep.path ++ Ep.held → (∀ d ∈ Ep.path ++ Ep.held, d.kind.isName = false → d ∈ D) →
      (∀ d' ∈ D, d'.root ≠ p) → (∀ d ∈ H, d.kind.isName = true → d.root ≠ p) →
      ValOK (m.remove p) τ v (reroot p D P) (reroot p D H) := by
  have happ : ∀ (D P H : List Dep), reroot p D (P ++ H) = reroot p D P ++ reroot p D H := by
    intro D P H; simp [reroot, List.flatMap_append]
  induction hv with
  | int => intro _ _ _ _ _; exact .int
  | arc h hw hv hl =>
    intro D hDs hDm hlt _
    obtain ⟨dep, hd, hla⟩ := hl
    by_cases hrp : dep.root = p
    · obtain ⟨r, k⟩ := dep
      simp only at hrp; subst hrp
      obtain ⟨d', hd', hnm, hla1⟩ := reroot_arcLanded hh hp hok (q := some _) hla
      have hdD := hDm d' hd' hnm
      exact .arc h hw hv ⟨_, mem_reroot_of_eq hd hdD, hla1.keep (rootKeep_rmbor hp (hlt d' hdD)) (BlkLe.of_le fun _ _ h => h)⟩
    · exact .arc h hw hv ⟨dep, mem_reroot_of_ne hd hrp, hla.keep (rootKeep_rmbor hp hrp) (BlkLe.of_le fun _ _ h => h)⟩
  | rguard h hw hv hl =>
    intro D hDs hDm hlt _
    obtain ⟨dep, hd, hla⟩ := hl
    by_cases hrp : dep.root = p
    · obtain ⟨r, k⟩ := dep
      simp only at hrp; subst hrp
      obtain ⟨d', hd', hnm, hla1⟩ := reroot_arcLanded hh hp hok (q := some _) hla
      have hdD := hDm d' hd' hnm
      exact .rguard h hw hv ⟨_, mem_reroot_of_eq hd hdD, hla1.keep (rootKeep_rmbor hp (hlt d' hdD)) (BlkLe.of_le fun _ _ h => h)⟩
    · exact .rguard h hw hv ⟨dep, mem_reroot_of_ne hd hrp, hla.keep (rootKeep_rmbor hp hrp) (BlkLe.of_le fun _ _ h => h)⟩
  | lk h hl =>
    intro D hDs hDm hlt _
    obtain ⟨dep, hd, hla⟩ := hl
    by_cases hrp : dep.root = p
    · obtain ⟨r, k⟩ := dep
      simp only at hrp; subst hrp
      obtain ⟨d', hd', hnm, hla1⟩ := reroot_arcLanded hh hp hok (q := none) hla
      have hdD := hDm d' hd' hnm
      exact .lk h ⟨_, mem_reroot_of_eq hd hdD, hla1.keep (rootKeep_rmbor hp (hlt d' hdD)) (BlkLe.of_le fun _ _ h => h)⟩
    · exact .lk h ⟨dep, mem_reroot_of_ne hd hrp, hla.keep (rootKeep_rmbor hp hrp) (BlkLe.of_le fun _ _ h => h)⟩
  | sview h => intro _ _ _ _ _; exact .sview (h.of_blk rfl)
  | cell h hl =>
    intro D hDs hDm hlt _
    obtain ⟨dep, hd, hla⟩ := hl
    by_cases hrp : dep.root = p
    · obtain ⟨r, k⟩ := dep
      simp only at hrp; subst hrp
      obtain ⟨d', hd', hnm, hla1⟩ := reroot_cellLanded hh hp hok hpc hla
      have hdD := hDm d' hd' hnm
      exact .cell h ⟨_, mem_reroot_of_eq hd hdD, hla1.keep (rootKeep_rmbor hp (hlt d' hdD))⟩
    · exact .cell h ⟨dep, mem_reroot_of_ne hd hrp, hla.keep (rootKeep_rmbor hp hrp)⟩
  | pair _ _ ihx ihy =>
    intro D hDs hDm hlt hnp
    have hx := ihx hDs hDm hlt hnp; have hy := ihy hDs hDm hlt hnp
    rw [happ, ← projHeld_comm _ (F := reroot p D) rfl] at hx hy; exact .pair hx hy
  | inl _ ih => intro D hDs hDm hlt hnp; have hx := ih hDs hDm hlt hnp; rw [happ, ← projHeld_comm _ (F := reroot p D) rfl] at hx; exact .inl hx
  | inr _ ih => intro D hDs hDm hlt hnp; have hx := ih hDs hDm hlt hnp; rw [happ, ← projHeld_comm _ (F := reroot p D) rfl] at hx; exact .inr hx
  | @pkg fs te ms q x cs P0 H0 _ hq ih =>
    intro D hDs hDm hlt hnp
    -- the environment is rerooted through what the parameter held but a
    -- change of one of this package's own captures; the parameter was not
    -- held by name, so what it held keeps its bound
    have hDr : envDeps cs D ⊆ Ep.path ++ Ep.held := fun d hd => hDs (envDeps_sub _ _ hd)
    have hDrm : ∀ d ∈ Ep.path ++ Ep.held, d.kind.isName = false → d ∈ envDeps cs D := by
      intro d hd hn
      refine mem_envDeps_of_mem (hDm d hd hn) ?_
      obtain ⟨r, k⟩ := d; cases k <;> simp_all [Kind.isName, Kind.bound]
    have hx := ih hDr hDrm (fun d hd => hlt d (envDeps_sub _ _ hd))
      (fun d hd hn => hnp d (envDeps_sub _ _ hd) hn)
    rw [happ] at hx
    have hH0 : ∀ d ∈ H0, d.root = p → d.kind.bound = .none := by
      intro d hd hdp
      have := hnp d hd
      obtain ⟨r, k⟩ := d; cases k <;> simp_all [Kind.isName, Kind.bound]
    have hr : reroot p (envDeps cs D) (envDeps cs H0) ⊆ envDeps cs (reroot p D H0) :=
      (reroot_envDeps (p := p) (H := H0) (fun d hd => (mem_envDeps.mp hd).2) hH0).trans
        (envDeps_mono (reroot_sub (envDeps_sub _ _)))
    exact .pkg (hx.mono (List.append_subset.mpr ⟨fun _ h => List.mem_append_left _
      (reroot_sub (envDeps_sub _ _) h), fun _ h => List.mem_append_right _ (hr h)⟩) hr) hq
  | view h he =>
    intro D hDs hDm hlt _
    obtain ⟨dep, hd, ha⟩ := h
    obtain ⟨dep', hd', ha'⟩ := reroot_vkeep hh hp hok hDs hDm hlt hd ha
    refine .view ⟨dep', hd', ha'⟩ (fun hv => ?_)
    -- AGORA-1408: the buffer the elements' views are kept through, rerooted
    -- as a borrowed `Vec`'s node is (`href`)
    obtain ⟨dep, hd, c, es, hla, hwn, hvs⟩ := he hv
    have hvs' := reroot_views hh hp hok hDs hDm hlt hvs
    by_cases hrp : dep.root = p
    · obtain ⟨r, k⟩ := dep
      simp only at hrp; subst hrp
      obtain ⟨d', hd', hnm, hla1⟩ := reroot_landed hh hp hok (by intro _ _ h; scases h) hla
      have hdD := hDm d' hd' hnm
      exact ⟨⟨d'.root, comp d'.kind k⟩, mem_reroot_of_eq hd hdD, c, es,
        hla1.keep (rootKeep_rmbor hp (hlt d' hdD)) (BlkLe.refl _), hwn, hvs'⟩
    · exact ⟨dep, mem_reroot_of_ne hd hrp, c, es, hla.keep (rootKeep_rmbor hp hrp) (BlkLe.refl _), hwn, hvs'⟩
  | @href t c P H h =>
    intro D hDs hDm hlt hnp
    obtain ⟨dep, hd, d, es, hla, hw, hvs, hns, hsh⟩ := h
    have hvs' := reroot_views hh hp hok hDs hDm hlt hvs
    have hns' := hns.reroot D hnp
    by_cases hrp : dep.root = p
    · obtain ⟨r, k⟩ := dep
      simp only at hrp; subst hrp
      obtain ⟨d', hd', hnm, hla1⟩ := reroot_landed hh hp hok (by intro _ _ h; scases h) hla
      have hdD := hDm d' hd' hnm
      exact .href ⟨⟨d'.root, comp d'.kind k⟩, mem_reroot_of_eq hd hdD, d, es,
        hla1.keep (rootKeep_rmbor hp (hlt d' hdD)) (BlkLe.refl _), hw, hvs', hns',
        hsh.of_blk rfl⟩
    · exact .href ⟨dep, mem_reroot_of_ne hd hrp, d, es, hla.keep (rootKeep_rmbor hp hrp) (BlkLe.refl _),
        hw, hvs', hns', hsh.of_blk rfl⟩
  | dtor _ ih => intro D hDs hDm hlt hH; exact .dtor (ih hDs hDm hlt hH)
  | mus _ ih => mu_ih; intro D hDs hDm hlt hH; exact .mus (ih hDs hDm hlt hH)
  | mup _ ih => mu_ih; intro D hDs hDm hlt hH; exact .mup (ih hDs hDm hlt hH)

theorem reroot_valOK (hh : HeapOK m) (hp : m.st p = some ⟨false, some w⟩)
    (hok : ValOK m Ep.ty w Ep.path Ep.held) (hpc : ∀ c, ¬ InPay m (.cell c))
    (hlt : ∀ d' ∈ Ep.path ++ Ep.held, d'.root ≠ p)
    {τ : Ty} {v : Val} {P H : List Dep} (hv : ValOK m τ v P H)
    (hnp : ∀ d ∈ H, d.kind.isName = true → d.root ≠ p) :
    ValOK (m.remove p) τ v (reroot p (Ep.path ++ Ep.held) P) (reroot p (Ep.path ++ Ep.held) H) :=
  reroot_valOK_gen hh hp hok hpc hv (List.Subset.refl _) (fun _ hd _ => hd) hlt hnp

end rbind

theorem reroot_id {p : Var} {D ds : List Dep} (h : ∀ d ∈ ds, d.root ≠ p) : reroot p D ds = ds := by
  induction ds with
  | nil => rfl
  | cons d ds ih =>
    unfold reroot at ih ⊢
    simp only [List.flatMap_cons, h d (by simp), ↓reduceIte, List.singleton_append]
    rw [ih (fun d' hd' => h d' (by simp [hd']))]

theorem vdeps_reroot {p : Var} {D : List Dep} {E : Entry} :
    (rerootE p D E).vdeps = reroot p D E.vdeps := by
  unfold Entry.vdeps rerootE reroot
  simp only
  split <;> simp [List.flatMap_append]

/-- At the end of a borrowed parameter's scope: nothing held it by name (it
    does not own its slot), and what it held by name is held instead. -/
theorem NameWF.exitRoot {Γ : Ctx} (h : NameWF Γ) (p : Var) (D : List Dep)
    (hp : ∀ Ep, Γ p = some Ep → Ep.mode.ownSlot = false)
    (hD : ∀ d ∈ D, d.root ≠ p) (hDn : DepsNamed Γ D) :
    NameWF (exitRoot p D Γ) := by
  intro v E' hv' hl hn
  have hvp : v ≠ p := fun e => by subst e; simp [A2.exitRoot] at hv'
  simp only [A2.exitRoot, upd_ne _ _ hvp] at hv'
  cases hE : Γ v with
  | none => rw [hE] at hv'; cases hv'
  | some E =>
    rw [hE] at hv'; simp only [Option.map_some, Option.some.injEq] at hv'; subst hv'
    have hNE := h v E hE hl hn
    have lift : ∀ r Er, Γ r = some Er → r ≠ p → A2.exitRoot p D Γ r = some (rerootE p D Er) :=
      fun r Er hEr hrp => by simp [A2.exitRoot, upd_ne _ _ hrp, hEr]
    intro d hd b t hk
    rw [vdeps_reroot] at hd
    rcases mem_reroot hd with ⟨hd0, hne⟩ | ⟨k, d', hk0, hd', rfl⟩
    · obtain ⟨Er, hEr, hl, hh, ht, ho, hc⟩ := hNE d hd0 b t hk
      exact ⟨_, lift _ _ hEr hne, hl, by simp [rerootE, hh, reroot], ht, ho, hc⟩
    · cases hkn : k.isName
      · obtain ⟨Er, hEr, hl, hh, ht, ho, hc⟩ := hDn d' hd' b t (comp_name hk hkn)
        exact ⟨_, lift _ _ hEr (hD d' hd'), hl, by simp [rerootE, hh, reroot], ht, ho, hc⟩
      · exact absurd rfl (hNE.not_root hp _ hk0 hkn)

/-- A borrowed parameter that does not depend on `p` is untouched by `p`'s
    rerooting. -/
theorem rerootE_rootb {Γ : Ctx} {F : List Var}
    (hanch : RootbAnch Γ F)
    {p : Var} (hpF : p ∉ F) (hno : NoHeld Γ p) (D : List Dep) {v : Var} {E : Entry} (hE : Γ v = some E)
    (hmE : E.mode = .rootb) (hpn : ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ p) :
    rerootE p D E = E := by
  have : ∀ d ∈ E.vdeps, d.root ≠ p := by
    intro d hd h
    by_cases hb : d.kind.bound = .none
    · rcases hanch v E hE hmE d hd hb with h' | ha
      · exact hpF (h ▸ h')
      · exact hno v E hE hmE d hd h ha
    · exact hpn d hd (by cases hk : d.kind <;> simp_all [Kind.bound, Kind.isName]) h
  have hos' : E.mode.ownSlot = false := by rw [hmE]; rfl
  have h1 : ∀ d ∈ E.path, d.root ≠ p := fun d hd => this d (by simp [Entry.vdeps, hos', hd])
  have h2 : ∀ d ∈ E.held, d.root ≠ p := fun d hd => this d (by simp [Entry.vdeps, hd])
  unfold rerootE
  rw [reroot_id h1, reroot_id h2]

theorem comp_share_right {k : Kind} (h : k.isName = false) : comp k .share = .share := by
  cases k <;> simp_all [comp, Kind.isName]

/-- AGORA-901: **what reaches memory through clean roots after a borrowed
    parameter's scope ends did before**: a dependency on `p` became one on
    each of what `p` depended on or held, of the composed kind. Every one
    of those is clean, so `p` was clean; and if the dependency was a share,
    each was one too, of a root that reaches no memory, so `p` reached none
    either. -/
theorem CleanDeps.of_reroot {Γ Γ' : Ctx} (hle : CleanLe Γ' Γ) {p : Var} {Ep : Entry} (hp : Γ p = some Ep)
    (hm : Ep.mode = .rootb) {X : List Dep} (hc : CleanDeps Γ' (reroot p (Ep.path ++ Ep.held) X)) :
    CleanDeps Γ X := by
  intro d hd
  obtain ⟨hdX, hdn⟩ := List.mem_filter.mp hd
  have hkn : d.kind.isName = false := by simpa using hdn
  by_cases hdp : d.root = p
  · -- each of what `p` depended on or held, composed with `d`'s kind
    have hcomp : ∀ d' ∈ memDeps (Ep.path ++ Ep.held),
        ShareOK Γ ⟨d'.root, comp d'.kind d.kind⟩ ∧ Clean Γ d'.root := fun d' hd' => by
      have hdX' : (⟨p, d.kind⟩ : Dep) ∈ X := by rw [← hdp]; exact hdX
      have hmem := mem_reroot_of_eq hdX' (List.mem_filter.mp hd').1
      have hkn' : d'.kind.isName = false := by simpa using (List.mem_filter.mp hd').2
      obtain ⟨h1, h2⟩ := hc _ (List.mem_filter.mpr ⟨hmem, by simp [comp_isName hkn' hkn]⟩)
      exact ⟨h1.mono hle, hle.clean _ h2⟩
    have hpath : ∀ d' ∈ memDeps Ep.path, d' ∈ memDeps (Ep.path ++ Ep.held) := fun d' hd' =>
      List.mem_filter.mpr ⟨List.mem_append_left _ (List.mem_filter.mp hd').1, (List.mem_filter.mp hd').2⟩
    have hcl : Clean Γ p := .rootb hp hm
      (fun d' hd' => (hcomp d' (hpath d' hd')).1.imp (comp_share hkn) id)
      (fun d' hd' => (hcomp d' (hpath d' hd')).2)
    refine ⟨?_, hdp ▸ hcl⟩
    by_cases hks : d.kind = .share
    · refine Or.inr (hdp ▸ .rootb hp hm fun d' hd' => ?_)
      have hkn' : d'.kind.isName = false := by simpa using (List.mem_filter.mp hd').2
      rcases (hcomp d' hd').1 with h | h
      · rw [hks, comp_share_right hkn'] at h; exact absurd rfl h
      · exact h
    · exact Or.inl hks
  · obtain ⟨h1, h2⟩ := hc d (List.mem_filter.mpr ⟨mem_reroot_of_ne hdX hdp, hdn⟩)
    exact ⟨h1.mono hle, hle.clean _ h2⟩

theorem comp_isName_false {a k : Kind} (h : (comp a k).isName = false) :
    a.isName = false ∧ k.isName = false := by
  cases a <;> cases k <;> simp_all [comp, Kind.isName]

/-- AGORA-1077: what a binding reaches once a borrowed parameter's scope
    ends it reached before: what depended on the parameter depends on what
    the parameter depended on, which the parameter reached. -/
theorem Reaches.exitRoot {Γ' : Ctx} {p : Var} {D : List Dep}
    (hR : ∀ d ∈ D, d.kind.isName = false → (d.kind = .own → d.root ≠ p) →
      ∃ Ep, Γ' p = some Ep ∧ Ep.mode = .rootb ∧ Ep.live = true ∧ Reaches Γ' p d.root)
    {v r : Var} (h : Reaches (A2.exitRoot p D Γ') v r) : Reaches Γ' v r := by
  induction h with
  | @dir w E d hw hd hnm ho =>
    have hwp : w ≠ p := fun h => by subst h; simp [A2.exitRoot] at hw
    simp only [A2.exitRoot, upd_ne _ _ hwp] at hw
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hw
    rw [vdeps_reroot] at hd
    rcases mem_reroot hd with ⟨hd0, _⟩ | ⟨k, d', hpk, hd', rfl⟩
    · exact .dir h0 hd0 hnm ho
    · obtain ⟨hk', hk⟩ := comp_isName_false hnm
      have hpw : (⟨p, k⟩ : Dep).kind = .own → (⟨p, k⟩ : Dep).root ≠ w := fun _ h => hwp h.symm
      -- (AGORA-1179: what views `p`'s own tree reaches `p` itself)
      by_cases hsp : d'.kind = .own ∧ d'.root = p
      · show Reaches Γ' w d'.root
        rw [hsp.2]; exact .dir h0 hpk hk hpw
      obtain ⟨Ep, hp, hm, hl, hr⟩ := hR d' hd' hk' fun hko hr => hsp ⟨hko, hr⟩
      exact .thru (.dir h0 hpk hk hpw) hp hm hl hr
  | @thru w q r' Eq _ hq hm hl _ ih1 ih2 =>
    have hqp : q ≠ p := fun h => by subst h; simp [A2.exitRoot] at hq
    simp only [A2.exitRoot, upd_ne _ _ hqp] at hq
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hq
    exact .thru ih1 h0 hm hl ih2

/-- AGORA-1077: the end of a live borrowed parameter `p`'s scope reaches no
    binding from itself where the context reached none: what depended on `p`
    depends on what `p` held, which the context reached through `p`. -/
theorem NoSelf.exitRoot {Γ : Ctx} (h : NoSelf Γ) {p : Var} {Ep : Entry} (hp : Γ p = some Ep)
    (hm : Ep.mode = .rootb) (hl : Ep.live = true) : NoSelf (A2.exitRoot p (Ep.path ++ Ep.held) Γ) := by
  have hos : Ep.mode.ownSlot = false := by rw [hm]; rfl
  intro v E' hv' hl' hn hr
  have hvp : v ≠ p := fun e => by subst e; simp [A2.exitRoot] at hv'
  simp only [A2.exitRoot, upd_ne _ _ hvp] at hv'
  obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp hv'
  refine h v E hE hl' hn (Reaches.exitRoot (fun d hd hnm ho => ?_) hr)
  exact ⟨Ep, hp, hm, hl, .dir hp (by simpa [Entry.vdeps, hos] using hd) hnm ho⟩

/-- The end of a borrowed parameter's scope. -/
theorem step_rbindExit {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {p : Var} {Ep : Entry} (hp : Γ p = some Ep) (hm : Ep.mode = .rootb) (hpF : p ∉ F) (hno : NoHeld Γ p) :
    MInv (m.remove p) (exitRoot p (Ep.path ++ Ep.held) Γ) := by
  have hlive := hi.rootbLive p Ep hp hm
  have hos : Ep.mode.ownSlot = false := by rw [hm]; rfl
  obtain ⟨w, hw, hok⟩ := hi.bor_val hp hlive hos (hi.noDyn _ _ hp)
  have hpath_vd : ∀ d' ∈ Ep.path ++ Ep.held, d'.root ∈ roots Ep.vdeps := by
    intro d' hd'
    simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_map]
    exact ⟨d', hd', rfl⟩
  have hlt : ∀ d' ∈ Ep.path ++ Ep.held, d'.root ≠ p := by
    intro d' hd' h
    have := hi.rootbLt p Ep hp hm d'.root (hpath_vd d' hd')
    rw [h] at this; exact Nat.lt_irrefl _ this
  have getE : ∀ v E', exitRoot p (Ep.path ++ Ep.held) Γ v = some E' → v ≠ p →
      ∃ E, Γ v = some E ∧ E' = rerootE p (Ep.path ++ Ep.held) E := by
    intro v E' h hvp
    simp only [exitRoot, upd_ne _ _ hvp] at h
    cases hE : Γ v with
    | none => rw [hE] at h; cases h
    | some E => rw [hE] at h; cases h; exact ⟨E, rfl, rfl⟩
  have hpo : ∀ Ep', Γ p = some Ep' → Ep'.mode.ownSlot = false := fun Ep' h => by
    rw [hp] at h; cases h; exact hos
  have hnpE : ∀ v E, Γ v = some E → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ p :=
    fun v E hE hl hn => (hi.names v E hE hl hn).not_root hpo
  have hnorb : ∀ v E, Γ v = some E → E.mode = .rootb → rerootE p (Ep.path ++ Ep.held) E = E :=
    fun v E hE hmE => rerootE_rootb hanch hpF hno _ hE hmE
      (hnpE v E hE (hi.rootbLive v E hE hmE) (Or.inr hmE))
  constructor
  case noSelf => exact hi.noSelf.exitRoot hp hm hlive
  case selfOwn =>
    -- AGORA-1179: a view of another's own tree is not rerooted
    intro v E' T hv' hT ho
    have hvp : v ≠ p := fun e => by subst e; simp [A2.exitRoot] at hv'
    simp only [A2.exitRoot, upd_ne _ _ hvp] at hv'
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp hv'
    simp only [Mem.remove, upd_ne _ _ hvp] at hT
    refine hi.selfOwn v E T hE hT ?_
    rcases ho with ⟨hl, hof⟩ | hdb
    · refine Or.inl ⟨hl, fun d hd hk hr => hof d ?_ hk hr⟩
      exact mem_reroot_of_ne hd (by rw [hr]; exact hvp)
    · exact Or.inr hdb
  · intro v
    by_cases hvp : v = p
    · subst hvp; simp [exitRoot]
    · simp only [exitRoot, upd_ne _ _ hvp, Mem.remove_st]
      rw [← hi.dom v]; cases Γ v <;> rfl
  · intro v E' hv'
    have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
    obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
    obtain ⟨sl, hsl, hok', hslot⟩ := hi.slot v E hE
    refine ⟨sl, by simp [upd_ne _ _ hvp, hsl], hok', ?_⟩
    obtain ⟨ho, hown, hbor⟩ := hslot
    refine ⟨ho, fun hos' => ?_, fun hos' hl => ?_⟩
    · obtain ⟨h1, h2, h3⟩ := hown hos'
      exact ⟨h1, h2, fun hl => by
        obtain ⟨T, hT, hv⟩ := h3 hl
        exact ⟨T, hT, reroot_views hi.heap hw hok (List.Subset.refl _) (fun d hd _ => hd) hlt hv⟩⟩
    · obtain ⟨u, hu, hv⟩ := hbor hos' hl
      refine ⟨u, hu, ?_⟩
      by_cases hint : E.ty = .int ∧ E.mode ≠ .rootb
      · show ValOK _ E.ty u _ _
        rw [hint.1] at hv ⊢; obtain ⟨n, rfl⟩ := valOK_int.mp hv; exact .int
      · have hn : E.ty ≠ .int ∨ E.mode = .rootb := by
          by_cases h : E.ty = .int
          · by_cases h' : E.mode = .rootb
            · exact Or.inr h'
            · exact absurd ⟨h, h'⟩ hint
          · exact Or.inl h
        exact reroot_valOK hi.heap hw hok hi.noCellPay hlt hv fun d hd => hnpE v E hE hl hn d
          (List.mem_append_right _ hd)
  · exact hi.heap.remove hw DropSlot.borrowed
  · intro v hv
    by_cases hvp : v = p
    · subst hvp; simp at hv
    · simp only [Mem.remove_st, upd_ne _ _ hvp] at hv; exact hi.nvSt v hv
  · intro v E' b hv'
    have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
    obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
    exact hi.noInout v E b hE
  · intro v E' hv'
    have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
    obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
    exact hi.noRegion v E hE
  · intro v E' hv'
    have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
    obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
    exact hi.noDyn v E hE
  · have hroot' : ∀ r, (∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) → r ≠ p →
        ∃ Er, exitRoot p (Ep.path ++ Ep.held) Γ r = some Er ∧ Er.mode.isRoot = true := by
      intro r ⟨Er, hEr, hro⟩ hrp
      exact ⟨rerootE p (Ep.path ++ Ep.held) Er, by simp [exitRoot, upd_ne _ _ hrp, hEr], hro⟩
    refine ⟨?live, ?dtorc, ?armc, ?viewc⟩
    case armc =>
      intro v E' hv' hd
      have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
      obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
      exact hi.wf.arm v E hE hd
    case viewc =>
      intro v E' hv' hd
      have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
      obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
      exact hi.wf.view v E hE hd
    case dtorc =>
      -- A2-drop.2: what depended on `p` depends on what `p` borrowed
      intro v E' hv' hd hos hn dep hdd hnm
      have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
      obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
      rw [vdeps_reroot] at hdd
      rcases mem_reroot hdd with ⟨hd0, hne⟩ | ⟨k, d', hpk, hd', rfl⟩
      · exact hroot' _ (hi.wf.dtor v E hE hd hos hn dep hd0 hnm) hne
      · exact hroot' _ (hi.wf p Ep hp hlive (Or.inr hm) _ (hpath_vd d' hd')) (hlt d' hd')
    intro v E' hv' hl hn r hr
    have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
    obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
    rw [vdeps_reroot] at hr
    obtain ⟨dep, hd, rfl⟩ := List.mem_map.mp hr
    rcases mem_reroot hd with ⟨hd0, hne⟩ | ⟨k, d', hpk, hd', rfl⟩
    · exact hroot' _ (hi.wf v E hE hl hn _ (List.mem_map_of_mem hd0)) hne
    · exact hroot' _ (hi.wf p Ep hp hlive (Or.inr hm) _ (hpath_vd d' hd')) (hlt d' hd')
  · intro q E' hq hmq
    have hqp : q ≠ p := fun h => by subst h; simp [exitRoot] at hq
    obtain ⟨E, hE, rfl⟩ := getE q E' hq hqp
    rw [hnorb q E hE hmq]
    exact hi.rootbLive q E hE hmq
  · intro q E' hq hmq
    have hqp : q ≠ p := fun h => by subst h; simp [exitRoot] at hq
    obtain ⟨E, hE, rfl⟩ := getE q E' hq hqp
    rw [hnorb q E hE hmq]
    exact hi.rootbLt q E hE hmq
  · exact hi.names.exitRoot p _ hpo hlt (by
      have := hi.names p Ep hp hlive (Or.inr hm)
      simpa [NameOK, Entry.vdeps, hos] using this)
  · exact hi.fresh.exitRoot _ (fun Ep' h' hfm => by
      rw [hp] at h'; cases h'; rw [hm] at hfm
      rcases hfm with h1 | ⟨b, h1⟩ <;> cases h1)
  · intro v E' sl T hv' hl hsl hT
    have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
    obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
    simp only [Mem.remove_st, upd_ne _ _ hvp] at hsl
    have hN := hi.held v E sl T hE hl hsl hT
    by_cases hint : E.ty = .int ∧ E.mode ≠ .rootb
    · obtain ⟨sl0, hsl0, _, hslot⟩ := hi.slot v E hE
      rw [hsl0] at hsl; cases hsl
      exact NamesIn.nil _ (names_nil_of_int hslot hint.1 hl hT)
    · have hn : E.ty ≠ .int ∨ E.mode = .rootb := by
        by_cases h : E.ty = .int
        · by_cases h' : E.mode = .rootb
          · exact Or.inr h'
          · exact absurd ⟨h, h'⟩ hint
        · exact Or.inl h
      exact hN.reroot _ fun d hd => hnpE v E hE hl hn d (List.mem_append_right _ hd)
  · intro v sl T hsl hT
    have hvp : v ≠ p := fun h => by subst h; simp at hsl
    simp only [Mem.remove_st, upd_ne _ _ hvp] at hsl
    exact hi.pkgs v sl T hsl hT
  · intro v E' sl T hv' hsl hT hfn
    have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
    obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
    simp only [Mem.remove_st, upd_ne _ _ hvp] at hsl
    exact hi.noPkg v E sl T hE hsl hT hfn
  · -- A2-drop.2: what an armed binding viewed through `p` it views through what `p` borrowed
    intro v E' sl hv' hsl
    have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
    obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
    have hsl0 : m.st v = some sl := by simpa [Mem.remove_st, upd_ne _ _ hvp] using hsl
    intro hd hos' T hT
    obtain ⟨hdt, hvs⟩ := hi.armed v E sl hE hsl0 hd hos' T hT
    exact ⟨hdt, reroot_views hi.heap hw hok (List.Subset.refl _) (fun d hd _ => hd) hlt hvs⟩
  · -- A3.1: the slots that own are as they were, and so are the blocks
    intro v E' sl T hv' hsl hown hT
    have hvp : v ≠ p := fun h => by subst h; simp [exitRoot] at hv'
    obtain ⟨E, hE, rfl⟩ := getE v E' hv' hvp
    have hsl0 : m.st v = some sl := by simpa [Mem.remove_st, upd_ne _ _ hvp] using hsl
    exact (hi.shares v E sl T hE hsl0 hown hT).of_blk rfl
  · intro k bl hk
    obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k bl hk
    exact ⟨h1, h2.of_blk rfl, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.of_blk rfl⟩, h4⟩
  · -- AGORA-901: what a binding names now, through clean roots, it named
    -- before (`CleanDeps.of_reroot`); the slot removed owned nothing
    intro y Ey' o v hy hal hs i hn
    have hyp : y ≠ p := fun h => by subst h; simp [exitRoot] at hy
    obtain ⟨E, hE, rfl⟩ := getE y Ey' hy hyp
    have hsub : ∀ r T, (m.remove p).st r = some ⟨true, some T⟩ → m.st r = some ⟨true, some T⟩ := by
      intro r T hT
      by_cases hrp : r = p
      · subst hrp; simp at hT
      · simpa [Mem.remove_st, upd_ne _ _ hrp] using hT
    have hs0 : m.st y = some ⟨o, some v⟩ := by simpa [Mem.remove_st, upd_ne _ _ hyp] using hs
    have hle : CleanLe (exitRoot p (Ep.path ++ Ep.held) Γ) Γ := CleanLe.of_entries fun w E' hw => by
      have hwp : w ≠ p := fun h => by subst h; simp [exitRoot] at hw
      obtain ⟨E0, h0, rfl⟩ := getE w E' hw hwp
      exact ⟨E0, h0, rfl, fun hrb => by rw [hnorb w E0 h0 hrb]; exact ⟨rfl, rfl⟩⟩
    have hal0 : Alive E := hal
    refine PkgFreeId.of_fewer hsub (hi.pkgFree y E o v hE hal0 hs0 i ?_)
    refine PkgNames.mapClean (E' := rerootE p (Ep.path ++ Ep.held) E) (fun h => h) (fun h => h)
      (fun hc => hc.of_reroot hle hp hm) (fun hc => ?_) (fun hc => hc.of_reroot hle hp hm)
      (PkgNames.of_fewer hsub hn)
    refine CleanDeps.of_reroot hle hp hm ?_
    simpa [rerootE, reroot, List.flatMap_append] using hc

/-! ### A3.1: the counted blocks only grow -/

theorem TakeVal.blk {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) : m1.blk = m.blk := by
  cases h <;> rfl

/-- Agora #810: nor which blocks are taken. -/
theorem TakeVal.taken {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) : m1.taken = m.taken := by
  cases h <;> rfl

theorem EvalR.blk {m m' : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m')) :
    BlkLe m.blk m'.blk := by
  cases h with
  | pair h1 h2 => exact BlkLe.of_eq ((TakeVal.blk h2).trans (TakeVal.blk h1))
  | inl h1 => exact BlkLe.of_eq (TakeVal.blk h1)
  | inr h1 => exact BlkLe.of_eq (TakeVal.blk h1)
  | pack h1 => exact BlkLe.of_eq (TakeVal.blk h1)
  | @arcNew t y v m1 htk hfr =>
    refine BlkLe.of_le fun k bl hk => ?_
    have hk1 : m1.blk k = some bl := by rw [TakeVal.blk htk]; exact hk
    have hne : k ≠ m1.nid := fun h => by rw [h, hfr] at hk1; cases hk1
    show upd m1.blk m1.nid _ k = some bl
    rw [upd_ne _ _ hne]; exact hk1
  | @lockNew t y v m1 htk hfr =>
    refine BlkLe.of_le fun k bl hk => ?_
    have hk1 : m1.blk k = some bl := by rw [TakeVal.blk htk]; exact hk
    have hne : k ≠ m1.nid := fun h => by rw [h, hfr] at hk1; cases hk1
    show upd m1.blk m1.nid _ k = some bl
    rw [upd_ne _ _ hne]; exact hk1
  | @cellNew t y v m1 htk hfr =>
    refine BlkLe.of_le fun k bl hk => ?_
    have hk1 : m1.blk k = some bl := by rw [TakeVal.blk htk]; exact hk
    have hne : k ≠ m1.nid := fun h => by rw [h, hfr] at hk1; cases hk1
    show upd m1.blk m1.nid _ k = some bl
    rw [upd_ne _ _ hne]; exact hk1
  | atomic _ hk _ _ => exact BlkLe.setLock hk _
  | chanSend _ h1 hk _ _ => exact (BlkLe.of_eq (TakeVal.blk h1)).trans (BlkLe.setLock hk _)
  | chanSendClosed _ h1 _ _ hfr _ => exact (BlkLe.of_eq (TakeVal.blk h1)).trans (BlkLe.fresh hfr _)
  | chanRecv _ hk _ _ => exact BlkLe.setLock hk _
  | chanClose _ hk => exact BlkLe.setLock hk _
  | rwRead _ _ hfr => exact BlkLe.fresh hfr _
  | rwTryRead _ _ hfr => exact BlkLe.fresh hfr _
  | lockTake _ hk _ => exact BlkLe.setLock hk _
  | lockRestore _ h1 hk => exact (BlkLe.of_eq (TakeVal.blk h1)).trans (BlkLe.setLock hk _)
  | slit hfr => exact BlkLe.fresh hfr _
  | _ => exact BlkLe.refl _

theorem BindParams.blk {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat}
    (h : BindParams m ps as base i m') : m'.blk = m.blk := by
  induction h with
  | nil => rfl
  | inp _ _ _ ih => exact ih
  | sink _ _ ih => exact ih
  | inout _ ih => exact ih

theorem Release.blk {m m' : Mem} {k : Nat} {t : Ty} {x : Var} (h : Release m k t x m') : BlkLe m.blk m'.blk := by
  cases h with
  | put _ _ hk => exact BlkLe.setLock hk.1 _
  | drop _ _ _ => exact BlkLe.refl _

theorem Step.blk {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) : BlkLe m.blk r.mem.blk := by
  induction h with
  | seqL _ ih | seqP _ ih | scopeIn _ ih | rbindIn _ ih | frozenIn _ ih | blockIn _ ih | giveIn _ ih | frozenP _ ih | blockP _ ih | giveP _ ih | catchIn _ ih
    | scopeDIn _ ih | scopeLIn _ ih => exact ih
  | withLock _ hk _ => exact BlkLe.setLock hk _
  | reap _ hk _ => exact BlkLe.setDead hk _
  | scopeLSkip hr => exact hr.blk
  | scopeLP _ hr ih => exact ih.trans hr.blk
  | scopeP _ _ _ ih | rbindP _ _ ih | catchP _ _ ih | scopeDP _ _ _ ih | scopeLPD _ _ _ _ _ ih | scopeDPDrain _ _ ih
    | scopeDPMoved _ _ ih => exact ih
  | letv _ he | letd _ he | assign _ he _ _ => have := EvalR.blk he; exact this
  | letcall _ _ hb => have := BlkLe.of_eq (BindParams.blk hb); exact this
  | callc _ _ _ _ hb => have := BlkLe.of_eq (BindParams.blk hb); exact this
  | push ht _ _ _ => have := BlkLe.of_eq (TakeVal.blk ht); exact this
  | pushRealloc ht _ _ _ => have := BlkLe.of_eq (TakeVal.blk ht); exact this
  | insert _ ht _ _ _ => have := BlkLe.of_eq (TakeVal.blk ht); exact this
  | editPush ht _ _ | editPushRealloc ht _ _ => have := BlkLe.of_eq (TakeVal.blk ht); exact this
  | editSet _ _ ht _ _ _ | editSetOOB _ ht _ _ _ => have := BlkLe.of_eq (TakeVal.blk ht); exact this
  | _ => exact BlkLe.refl _

/-! ### A3.2's second cut: where what a payload holds goes

A lock block's payload may hold shares, and keeps their blocks alive
(`Reached`).  A step changes a lock's payload only by taking a part of it
out to the stepping thread (a check-out, a received element), adding to it,
or changing what owns no address; so a share (or a view: `Val.leaf`) a
payload held is still in it afterwards, or at a root of the thread's slots
(`Step.leafKeep`).  A3 reads this to show that what another thread reached
through a lock it still reaches, or the stepping thread does. -/

/-- A value `Sub` does not look into and that is no tree: a share or a
    view, what `Refers` looks for (AGORA-1158: a handle refers to none). -/
def Val.leaf : Val → Prop
  | .view _ _ _ => True
  | .arc _ _ => True
  | .lk _ => True
  | .cell _ => True
  | _ => False

theorem Sub.leaf_int {w : Val} (hw : w.leaf) {n : Nat} (h : Sub w (.int n)) : False := by
  rw [h.int_eq] at hw; exact hw

theorem Sub.pair_inv {x a b : Val} (h : Sub x (.pair a b)) : x = .pair a b ∨ Sub x a ∨ Sub x b := by
  cases h with
  | refl => exact .inl rfl
  | fst h => exact .inr (.inl h)
  | snd h => exact .inr (.inr h)

theorem Sub.node_inv {x : Val} {t : Ty} {c d : Nat} {es : List Val} (h : Sub x (.node t c d es)) :
    x = .node t c d es ∨ ∃ e ∈ es, Sub x e := by
  cases h with
  | refl => exact .inl rfl
  | child he h => exact .inr ⟨_, he, h⟩

theorem Sub.leaf_pair {w a b : Val} (hw : w.leaf) (h : Sub w (.pair a b)) : Sub w a ∨ Sub w b := by
  rcases h.pair_inv with he | h | h
  · subst he; exact absurd hw id
  · exact .inl h
  · exact .inr h

theorem Sub.leaf_node {w : Val} (hw : w.leaf) {t : Ty} {c d : Nat} {es : List Val}
    (h : Sub w (.node t c d es)) : ∃ e ∈ es, Sub w e := by
  rcases h.node_inv with he | h
  · subst he; exact absurd hw id
  · exact h

/-- What refers to a block does so through one handle or share it holds. -/
theorem Refers.leaf {B : Nat → Option Blk} {v : Val} {k : Nat} (h : Refers B v k) :
    ∃ w, w.leaf ∧ Sub w v ∧ ∀ v', Sub w v' → Refers B v' k := by
  rcases h with (⟨p, hp⟩ | hp) | ⟨bl, hk, hst, d, o, l, hd, hdi⟩
  · refine ⟨Val.share k p, by cases p <;> trivial, hp, fun v' h => Or.inl (Or.inl ⟨p, h⟩)⟩
  · exact ⟨.cell k, trivial, hp, fun v' h => Or.inl (Or.inr h)⟩
  · exact ⟨.view d o l, trivial, hd, fun v' h => Or.inr ⟨bl, hk, hst, d, o, l, h, hdi⟩⟩

/-- AGORA-1158: a leaf of what a slot holds lies at a root of it: the slot
    owns its value, or the value owns nothing, so is a view. -/
theorem Slot.Root.of_leaf {o : Bool} {v w : Val} (hw : w.leaf) (hs : Sub w v) (ho : o = true ∨ v.owns = false) :
    ∃ v', Slot.Root ⟨o, some v⟩ v' ∧ Sub w v' := by
  cases o with
  | true => exact ⟨v, Or.inl rfl, hs⟩
  | false =>
    have hv : v.owns = false := by simpa using ho
    cases v with
    | int n => rw [hs.int_eq] at hw; exact absurd hw id
    | href c => cases hs; exact absurd hw id
    | view d o l => cases hs; exact ⟨.view d o l, Or.inr ⟨_, d, o, l, rfl, rfl, Sub.refl _⟩, Sub.refl _⟩
    | _ => simp [Val.owns] at hv

/-- A3.2's second cut: **a right-hand side keeps what a payload holds**: in
    the block's payload, or in the value it hands back (a received element,
    a taken payload). -/
theorem EvalR.leafKeep {m m' : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m'))
    {k : Nat} {bl : Blk} (hk : m.blk k = some bl) {w : Val} (hw : w.leaf) (hs : Sub w bl.keeps) :
    (∃ bl', m'.blk k = some bl' ∧ Sub w bl'.keeps) ∨ (Sub w v ∧ (o = true ∨ v.owns = false)) := by
  have same : ∀ {m1 : Mem}, m1.blk = m.blk → ∃ bl', m1.blk k = some bl' ∧ Sub w bl'.keeps :=
    fun he => ⟨bl, by rw [he]; exact hk, hs⟩
  -- a new block at a fresh key keeps the others
  have fresh : ∀ {m1 : Mem} (b : Blk), m1.blk = m.blk → m1.blk m1.nid = none →
      ∃ bl', upd m1.blk m1.nid (some b) k = some bl' ∧ Sub w bl'.keeps := by
    intro m1 b he hfr
    have hne : k ≠ m1.nid := fun e => by rw [← he, e, hfr] at hk; cases hk
    exact ⟨bl, by rw [upd_ne _ _ hne, he]; exact hk, hs⟩
  -- a lock's payload changed at `k0`: another block is as it was
  have other : ∀ {k0 : Nat} (b : Blk), k ≠ k0 → ∃ bl', upd m.blk k0 (some b) k = some bl' ∧ Sub w bl'.keeps :=
    fun b hne => ⟨bl, by rw [upd_ne _ _ hne]; exact hk, hs⟩
  cases h with
  | pair h1 h2 => exact .inl (same ((TakeVal.blk h2).trans (TakeVal.blk h1)))
  | inl h1 => exact .inl (same (TakeVal.blk h1))
  | inr h1 => exact .inl (same (TakeVal.blk h1))
  | pack h1 => exact .inl (same (TakeVal.blk h1))
  | arcNew h1 hfr => exact .inl (fresh _ (TakeVal.blk h1) hfr)
  | lockNew h1 hfr => exact .inl (fresh _ (TakeVal.blk h1) hfr)
  | cellNew h1 hfr => exact .inl (fresh _ (TakeVal.blk h1) hfr)
  | rwRead _ _ hfr => exact .inl (fresh (m1 := m) _ rfl hfr)
  | rwTryRead _ _ hfr => exact .inl (fresh (m1 := m) _ rfl hfr)
  | slit hfr =>
    have hne : k ≠ m.nid + 2 := fun e => by rw [e, hfr] at hk; cases hk
    exact .inl ⟨bl, by show upd m.blk (m.nid + 2) _ k = some bl; rw [upd_ne _ _ hne]; exact hk, hs⟩
  | @atomic op a e1 e2 o k0 n n1 n2 _ _ hk0 _ _ _ =>
    by_cases he : k = k0
    · subst he; rw [hk0] at hk; cases hk; exact absurd hs (Sub.leaf_int hw)
    · exact .inl (other _ he)
  | @chanSend a y o k0 t u c d es v1 m1 _ h1 hk0 _ _ _ =>
    have hk1 : m1.blk k = some bl := by rw [TakeVal.blk h1]; exact hk
    by_cases he : k = k0
    · subst he; rw [hk0] at hk1; cases hk1
      refine .inl ⟨⟨t, .lock, some (.pair (.node u c d (es ++ [v1])) (.int 0))⟩, by simp [upd], ?_⟩
      simp only [Blk.keeps_mk, Option.getD_some] at hs ⊢
      rcases Sub.leaf_pair hw hs with hs1 | hs1
      · obtain ⟨e, he, hs2⟩ := Sub.leaf_node hw hs1
        exact Sub.fst (Sub.child (List.mem_append_left _ he) hs2)
      · exact absurd hs1 (Sub.leaf_int hw)
    · exact .inl ⟨bl, by show upd m1.blk k0 _ k = some bl; rw [upd_ne _ _ he]; exact hk1, hs⟩
  | chanSendClosed _ h1 _ _ hfr _ => exact .inl (fresh _ (TakeVal.blk h1) hfr)
  | @chanRecv w' a o k0 t u c d f v1 es _ hk0 _ _ _ =>
    by_cases he : k = k0
    · subst he; rw [hk0] at hk; cases hk
      simp only [Blk.keeps_mk, Option.getD_some] at hs
      rcases Sub.leaf_pair hw hs with hs1 | hs1
      · obtain ⟨e, he, hs2⟩ := Sub.leaf_node hw hs1
        rcases List.mem_cons.mp he with he1 | he1
        · subst he1; exact .inr ⟨Sub.inr hs2, .inl rfl⟩
        · refine .inl ⟨⟨t, .lock, some (.pair (.node u c d es) (.int f))⟩, by simp [upd], ?_⟩
          simp only [Blk.keeps_mk, Option.getD_some]
          exact Sub.fst (Sub.child he1 hs2)
      · exact absurd hs1 (Sub.leaf_int hw)
    · exact .inl (other _ he)
  | @chanClose a o k0 t q f _ hk0 _ =>
    by_cases he : k = k0
    · subst he; rw [hk0] at hk; cases hk
      refine .inl ⟨⟨t, .lock, some (.pair q (.int 1))⟩, by simp [upd], ?_⟩
      simp only [Blk.keeps_mk, Option.getD_some] at hs ⊢
      rcases Sub.leaf_pair hw hs with hs1 | hs1
      · exact Sub.fst hs1
      · exact absurd hs1 (Sub.leaf_int hw)
    · exact .inl (other _ he)
  | @lockTake a o k0 t v1 _ hk0 _ =>
    by_cases he : k = k0
    · subst he; rw [hk0] at hk; cases hk; exact .inr ⟨by simpa using hs, (Bool.eq_false_or_eq_true _)⟩
    · exact .inl (other _ he)
  | @lockRestore a y o k0 t v1 m1 _ h1 hk0 =>
    have hk1 : m1.blk k = some bl := by rw [TakeVal.blk h1]; exact hk
    by_cases he : k = k0
    · subst he; rw [hk0] at hk1; cases hk1; exact absurd hs (Sub.leaf_int hw)
    · exact .inl ⟨bl, by show upd m1.blk k0 _ k = some bl; rw [upd_ne _ _ he]; exact hk1, hs⟩
  | _ => exact .inl (same rfl)

/-- A3.2's second cut: what a step's result says of what the stepping
    thread's slots hold afterwards (a panic's: nothing, its unwinding may drop
    it). -/
def Res.holds (r : Res) (w : Val) : Prop :=
  match r with
  | .ok m _ => ∃ v, m.vals v ∧ Sub w v
  | .panic _ => False

theorem Release.leafKeep {m m' : Mem} {k0 : Nat} {t : Ty} {x : Var} (h : Release m k0 t x m')
    {k : Nat} {bl : Blk} (hk : m.blk k = some bl) {w : Val} (hw : w.leaf) (hs : Sub w bl.keeps) :
    ∃ bl', m'.blk k = some bl' ∧ Sub w bl'.keeps := by
  cases h with
  | put _ _ hk0 =>
    by_cases he : k = k0
    · subst he; rw [hk0.1] at hk; cases hk; exact absurd hs (Sub.leaf_int hw)
    · exact ⟨bl, by show upd m.blk k0 _ k = some bl; rw [upd_ne _ _ he]; exact hk, hs⟩
  | drop _ _ _ => exact ⟨bl, hk, hs⟩

/-- A3.2's second cut: **a step keeps what a payload holds**: a share or a
    handle in a block's payload is in it afterwards, or (a step that does not
    panic) in one of the thread's slots — a checked-out payload, a received
    element, a taken one. -/
theorem Step.leafKeep {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {k : Nat} {bl : Blk}, m.blk k = some bl → ∀ {w : Val}, w.leaf → Sub w bl.keeps →
      (∃ bl', r.mem.blk k = some bl' ∧ Sub w bl'.keeps) ∨ r.holds w := by
  induction h with
  | seqL _ ih | seqP _ ih | scopeIn _ ih | rbindIn _ ih | frozenIn _ ih | blockIn _ ih | giveIn _ ih | frozenP _ ih | blockP _ ih | giveP _ ih | catchIn _ ih
    | scopeDIn _ ih | scopeLIn _ ih => exact ih
  | scopeP _ _ _ ih | rbindP _ _ ih | scopeDPMoved _ _ ih | catchP _ _ ih | scopeDP _ _ _ ih | scopeLPD _ _ _ _ _ ih
    | scopeDPDrain _ _ ih =>
    intro k bl hk w hw hs
    rcases ih hk hw hs with h | h
    · exact .inl h
    · exact absurd h id
  | scopeLP _ hr ih =>
    intro k bl hk w hw hs
    rcases ih hk hw hs with ⟨bl', hk', hs'⟩ | h
    · exact .inl (hr.leafKeep hk' hw hs')
    · exact absurd h id
  | scopeLSkip hr => intro k bl hk w hw hs; exact .inl (hr.leafKeep hk hw hs)
  | @letv m' x r s v o _ he =>
    intro k bl hk w hw hs
    rcases he.leafKeep hk hw hs with h | h
    · exact .inl h
    · obtain ⟨v', hro, hs'⟩ := Slot.Root.of_leaf hw h.1 h.2
      exact .inr ⟨v', ⟨x, _, by simp [Mem.set, upd], hro⟩, hs'⟩
  | @letd m' x f r s v o _ he =>
    intro k bl hk w hw hs
    rcases he.leafKeep hk hw hs with h | h
    · exact .inl h
    · obtain ⟨v', hro, hs'⟩ := Slot.Root.of_leaf hw h.1 h.2
      exact .inr ⟨v', ⟨x, _, by simp [Mem.set, upd], hro⟩, hs'⟩
  | @assign m1 x r v o sl a' _ he _ _ =>
    intro k bl hk w hw hs
    rcases he.leafKeep hk hw hs with h | h
    · exact .inl h
    · obtain ⟨v', hro, hs'⟩ := Slot.Root.of_leaf hw h.1 h.2
      exact .inr ⟨v', ⟨x, _, by simp [Mem.set, upd], hro⟩, hs'⟩
  | @withLock a x s0 k0 t v _ hk0 _ _ =>
    intro k bl hk w hw hs
    by_cases he : k = k0
    · subst he; rw [hk0] at hk; cases hk
      obtain ⟨v', hro, hs'⟩ := Slot.Root.of_leaf (o := v.owns) hw (by simpa using hs) (Bool.eq_false_or_eq_true _)
      exact .inr ⟨v', ⟨x, _, by simp [Mem.set, upd], hro⟩, hs'⟩
    · exact .inl ⟨bl, by show upd m.blk k0 _ k = some bl; rw [upd_ne _ _ he]; exact hk, hs⟩
  | @reap r0 k0 n f u p _ hk0 _ =>
    -- Agora #610: the reaped payload is in the fresh binding
    intro k bl hk w hw hs
    by_cases he : k = k0
    · subst he; rw [hk0] at hk; cases hk
      exact .inr ⟨p, ⟨m.nv, _, by simp [Mem.set, upd], Or.inl rfl⟩, by simpa using hs⟩
    · exact .inl ⟨bl, by show upd m.blk k0 _ k = some bl; rw [upd_ne _ _ he]; exact hk, hs⟩
  | letcall _ _ hb =>
    intro k bl hk w hw hs
    exact .inl ⟨bl, by rw [← BindParams.blk hb] at hk; exact hk, hs⟩
  | callc _ _ _ _ hb =>
    intro k bl hk w hw hs
    exact .inl ⟨bl, (congrFun (BindParams.blk hb) k).trans hk, hs⟩
  | push ht _ _ _ | pushRealloc ht _ _ _ | editPush ht _ _ | editPushRealloc ht _ _
    | editSet _ _ ht _ _ _ | editSetOOB _ ht _ _ _ | insert _ ht _ _ _ =>
    intro k bl hk w hw hs
    exact .inl ⟨bl, by rw [← TakeVal.blk ht] at hk; exact hk, hs⟩
  | _ => intro k bl hk w hw hs; exact .inl ⟨bl, hk, hs⟩

/-! ### Agora #610: only the marking sweep makes a block `dead`

No step makes a `dead` block: a right-hand side adds `arc`, lock and view
blocks, a step changes a lock block's payload (or, `Step.reap`, a `dead`
block's), and the sweep that ends an uncaught panic only removes blocks.
The marking sweep that ends every other step marks the top orphans
(`Mem.sweepD`), and the same thread reaps them before anything else runs
(`Settle`): so between the steps of a run no block is `dead`. -/

/-- No block of the store is `dead`. -/
def NoDead (m : Mem) : Prop := ∀ k bl, m.blk k = some bl → bl.kind ≠ .dead

theorem NoDead.of_blk {m m' : Mem} (h : NoDead m) (hb : m'.blk = m.blk) : NoDead m' :=
  fun k bl hk => h k bl (by rw [← hb]; exact hk)

theorem NoDead.upd {m : Mem} (h : NoDead m) {B : Nat → Option Blk} {k0 : Nat} {b : Blk} (hb : b.kind ≠ .dead)
    (hB : B = upd m.blk k0 (some b)) {m' : Mem} (hm : m'.blk = B) : NoDead m' := by
  intro k bl hk
  rw [hm, hB] at hk
  by_cases he : k = k0
  · subst he; simp at hk; subst hk; exact hb
  · rw [upd_ne _ _ he] at hk; exact h k bl hk

/-- With no `dead` block no orphan awaits its destructor. -/
theorem NoDead.noOrphan {m : Mem} (h : NoDead m) : ¬ Orphan m :=
  fun ⟨k, _, _, _, _, hk⟩ => h k _ hk rfl

theorem EvalR.noDead {m m' : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m'))
    (hn : NoDead m) : NoDead m' := by
  cases h
  case pair h1 h2 => exact hn.of_blk ((TakeVal.blk h2).trans (TakeVal.blk h1))
  case chanSendClosed h1 _ _ _ _ => exact (hn.of_blk (TakeVal.blk h1)).upd (by simp) rfl rfl
  all_goals first
    | exact hn
    | exact hn.of_blk rfl
    | exact hn.upd (by simp) rfl rfl
    | (rename_i h1; exact hn.of_blk (TakeVal.blk h1))
    | (rename_i h1 _; exact hn.of_blk (TakeVal.blk h1))
    | (rename_i h1 _ _; exact hn.of_blk (TakeVal.blk h1))
    | (rename_i h1 _ _ _; exact hn.of_blk (TakeVal.blk h1))
    | (rename_i m1 _ _ _ _ _ _ _; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ _ _ _ _ _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ _ _ _ _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ _ _ _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ _ _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)

theorem Release.noDead {m m' : Mem} {k : Nat} {t : Ty} {x : Var} (h : Release m k t x m') (hn : NoDead m) :
    NoDead m' := by
  cases h with
  | put _ _ _ => exact hn.upd (b := ⟨t, .lock, _⟩) (by simp) rfl rfl
  | drop _ _ _ => exact hn.of_blk rfl

/-- **No step makes a block `dead`.** -/
theorem Step.noDead {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    NoDead m → NoDead r.mem := by
  induction h with
  | seqL _ ih | seqP _ ih | scopeIn _ ih | rbindIn _ ih | frozenIn _ ih | blockIn _ ih | giveIn _ ih | frozenP _ ih | blockP _ ih | giveP _ ih | catchIn _ ih
    | scopeDIn _ ih | scopeLIn _ ih => exact ih
  | scopeP _ _ _ ih | rbindP _ _ ih | catchP _ _ ih | scopeDP _ _ _ ih | scopeLPD _ _ _ _ _ ih | scopeDPDrain _ _ ih
    | scopeDPMoved _ _ ih => exact fun hn => (ih hn).of_blk rfl
  | scopeLP _ hr ih => exact fun hn => hr.noDead (ih hn)
  | scopeLSkip hr => exact fun hn => hr.noDead hn
  | withLock _ _ _ => exact fun hn => hn.upd (b := ⟨_, .lock, none⟩) (by simp) rfl rfl
  | reap _ hk _ => exact fun hn => absurd rfl (hn _ _ hk)
  | letv _ he | letd _ he | assign _ he _ _ => exact fun hn => (he.noDead hn).of_blk rfl
  | letcall _ _ hb => exact fun hn => (hn.of_blk (BindParams.blk hb)).of_blk rfl
  | @callc m1 _ _ _ _ _ _ _ _ _ _ env _ _ _ _ _ _ _ hb =>
    exact fun hn => ((hn.of_blk (m' := envMem m env) rfl).of_blk (BindParams.blk hb)).of_blk rfl
  | push ht _ _ _ | pushRealloc ht _ _ _ | insert _ ht _ _ _ | editPush ht _ _ | editPushRealloc ht _ _
    | editSet _ _ ht _ _ _ | editSetOOB _ ht _ _ _ => exact fun hn => (hn.of_blk (TakeVal.blk ht)).of_blk rfl
  | _ => exact fun hn => hn.of_blk rfl

/-- The sweep makes none either: it only removes blocks. -/
theorem NoDead.sweep {m : Mem} (h : NoDead m) : NoDead m.sweep :=
  fun k bl hk => h k bl (Mem.sweep_blk.mp hk).1

/-- No orphan awaits its destructor. -/
def NoOrphan (m : Mem) : Prop := ¬ Orphan m

theorem NoOrphan.of_blk {m m' : Mem} (h : NoOrphan m) (hb : m'.blk = m.blk) : NoOrphan m' :=
  fun ⟨k, n, f, u, p, hk⟩ => h ⟨k, n, f, u, p, by rw [← hb]; exact hk⟩

theorem NoOrphan.upd {m : Mem} (h : NoOrphan m) {B : Nat → Option Blk} {k0 : Nat} {b : Blk} (hb : b.kind ≠ .dead)
    (hB : B = upd m.blk k0 (some b)) {m' : Mem} (hm : m'.blk = B) : NoOrphan m' := by
  rintro ⟨k, n, f, u, p, hk⟩
  rw [hm, hB] at hk
  by_cases he : k = k0
  · subst he; simp at hk; subst hk; exact hb rfl
  · rw [upd_ne _ _ he] at hk; exact h ⟨k, n, f, u, p, hk⟩

theorem EvalR.noOrphan {m m' : Mem} {r : Rhs} {v : Val} {o : Bool} (h : EvalR m r (.ok v o m'))
    (hn : NoOrphan m) : NoOrphan m' := by
  cases h
  case pair h1 h2 => exact hn.of_blk ((TakeVal.blk h2).trans (TakeVal.blk h1))
  case chanSendClosed h1 _ _ _ _ => exact (hn.of_blk (TakeVal.blk h1)).upd (by simp) rfl rfl
  all_goals first
    | exact hn
    | exact hn.of_blk rfl
    | exact hn.upd (by simp) rfl rfl
    | (rename_i h1; exact hn.of_blk (TakeVal.blk h1))
    | (rename_i h1 _; exact hn.of_blk (TakeVal.blk h1))
    | (rename_i h1 _ _; exact hn.of_blk (TakeVal.blk h1))
    | (rename_i h1 _ _ _; exact hn.of_blk (TakeVal.blk h1))
    | (rename_i m1 _ _ _ _ _ _ _; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ _ _ _ _ _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ _ _ _ _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ _ _ _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ _ _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)
    | (rename_i m1 _ ; exact (hn.of_blk (m' := m1) (TakeVal.blk (by assumption))).upd (by simp) rfl rfl)

theorem Release.noOrphan {m m' : Mem} {k : Nat} {t : Ty} {x : Var} (h : Release m k t x m') (hn : NoOrphan m) :
    NoOrphan m' := by
  cases h with
  | put _ _ _ => exact hn.upd (b := ⟨t, .lock, _⟩) (by simp) rfl rfl
  | drop _ _ _ => exact hn.of_blk rfl

/-- **No step leaves an orphan** in a store that had none: only `Step.reap`
    touches a `dead` block, and it needs one. -/
theorem Step.noOrphan {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    NoOrphan m → NoOrphan r.mem := by
  induction h with
  | seqL _ ih | seqP _ ih | scopeIn _ ih | rbindIn _ ih | frozenIn _ ih | blockIn _ ih | giveIn _ ih | frozenP _ ih | blockP _ ih | giveP _ ih | catchIn _ ih
    | scopeDIn _ ih | scopeLIn _ ih => exact ih
  | scopeP _ _ _ ih | rbindP _ _ ih | catchP _ _ ih | scopeDP _ _ _ ih | scopeLPD _ _ _ _ _ ih | scopeDPDrain _ _ ih
    | scopeDPMoved _ _ ih => exact fun hn => (ih hn).of_blk rfl
  | scopeLP _ hr ih => exact fun hn => hr.noOrphan (ih hn)
  | scopeLSkip hr => exact fun hn => hr.noOrphan hn
  | withLock _ _ _ => exact fun hn => hn.upd (b := ⟨_, .lock, none⟩) (by simp) rfl rfl
  | reap _ hk _ => exact fun hn => absurd ⟨_, _, _, _, _, hk⟩ hn
  | letv _ he | letd _ he | assign _ he _ _ => exact fun hn => (he.noOrphan hn).of_blk rfl
  | letcall _ _ hb => exact fun hn => (hn.of_blk (BindParams.blk hb)).of_blk rfl
  | @callc m1 _ _ _ _ _ _ _ _ _ _ env _ _ _ _ _ _ _ hb =>
    exact fun hn => ((hn.of_blk (m' := envMem m env) rfl).of_blk (BindParams.blk hb)).of_blk rfl
  | push ht _ _ _ | pushRealloc ht _ _ _ | insert _ ht _ _ _ | editPush ht _ _ | editPushRealloc ht _ _
    | editSet _ _ ht _ _ _ | editSetOOB _ ht _ _ _ => exact fun hn => (hn.of_blk (TakeVal.blk ht)).of_blk rfl
  | _ => exact fun hn => hn.of_blk rfl

/-- The sweep that ends an uncaught panic leaves none either: it only
    removes blocks. -/
theorem NoOrphan.sweep {m : Mem} (h : NoOrphan m) : NoOrphan m.sweep :=
  fun ⟨k, n, f, u, p, hk⟩ => h ⟨k, n, f, u, p, (Mem.sweep_blk.mp hk).1⟩

/-- Agora #610: the reaps that end a step leave no orphan. -/
theorem Settle.noOrphan {P : Prog} {m m' : Mem} {s s' : Stmt} (h : Settle P m s m' s') : NoOrphan m' := by
  induction h with
  | done hn => exact hn
  | reap _ _ _ ih => exact ih

/-- **A run from a store with no orphan has none at its every store**: the
    orphans a step's marking sweep leaves, the same thread reaps before
    anything else runs (`Settle`), and a panic no frame catches ends with
    the sweep that marks none (`Mem.sweep`).  So no step of the run but the
    reaps inside `Settle` is `Step.reap`'s. -/
theorem Steps.noOrphan {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Steps P m s r) (hn : NoOrphan m) :
    NoOrphan r.mem := by
  induction h with
  | refl => exact hn
  | step _ hse _ ih => exact ih hse.noOrphan
  | panic hst => exact (hst.noOrphan hn).sweep

/-! ### Binding a fresh variable, unset (AGORA-1257: here, where `letv`'s step for an owner declared
    before its value reads it too; from EnvHand) -/

/-- A slot set to hold nothing owns nothing. -/
theorem HeapOK.set_none {m : Mem} (hh : HeapOK m) (x : Var) (o : Bool) :
    HeapOK (m.set x ⟨o, none⟩) := by
  have hown : ∀ o' U, OwnedAt (m.set x ⟨o, none⟩) o' U → OwnedAt m o' U := fun o' U h => by
    rcases ownedAt_set.mp h with ⟨_, h⟩ | ⟨_, h⟩
    · cases h
    · exact h
  exact ⟨fun o' U h => hh.nodup o' U (hown o' U h),
    fun o1 o2 U1 U2 hne h1 h2 => hh.disj o1 o2 U1 U2 hne (hown o1 U1 h1) (hown o2 U2 h2),
    fun o' U h => hh.alloc o' U (hown o' U h),
    hh.blk.frame rfl (Nat.le_refl _) (fun _ _ => rfl) (fun o' U h i hi => hh.notPay (hown o' U h) hi),
    hh.views⟩

/-- **Binding a fresh variable, unset**: a dead entry that depends on
    nothing, over a slot that holds no value (a call's result binding before
    the call returns, `callX`). -/
theorem MInv.addUnset {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} (hx : Γ x = none) (hxn : x < m.nv)
    {E : Entry} (hl : E.live = false) (hp : E.path = []) (hh : E.held = []) (htok : E.ty.ok = true)
    (hm : E.mode = .own ∨ E.mode = .bor) (hown : E.mode = .own → E.ty.owning = true)
    (hdt : E.dtor = false) (hdb : E.dbind = false) :
    MInv (m.set x ⟨E.mode.ownSlot, none⟩) (setE Γ x E) := by
  have hmx : m.st x = none := by
    have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
  have hext : ∀ o', m.st o' ≠ none → (m.set x ⟨E.mode.ownSlot, none⟩).st o' = m.st o' := by
    intro o' ho'
    have : o' ≠ x := fun h => ho' (h ▸ hmx)
    simp [upd_ne _ _ this]
  have hroot : ∀ r Er, Γ r = some Er → r ≠ x := fun r Er h hr => by rw [hr, hx] at h; cases h
  have hrb : E.mode ≠ .rootb := by rcases hm with h | h <;> rw [h] <;> simp
  have hvd : E.vdeps = [] := by simp [Entry.vdeps, hp, hh]
  constructor
  · intro w
    by_cases hw : w = x
    · subst hw; simp [setE]
    · simp only [setE, upd_ne _ _ hw, Mem.set_st]; exact hi.dom w
  · intro w Ew hw
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      have hl' : ∀ {α : Prop}, E.live = true → α := fun h => by rw [hl] at h; cases h
      refine ⟨⟨E.mode.ownSlot, none⟩, by simp, htok, SlotOK0.slotOK ⟨rfl, fun hos => ⟨?_, fun T hT => (by cases hT),
        fun h => hl' h⟩, fun _ h => hl' h⟩⟩
      rcases hm with h | h
      · exact hown h
      · rw [h] at hos; cases hos
    · simp only [setE, upd_ne _ _ hwx] at hw
      obtain ⟨sl, hsl, hok, hslot⟩ := hi.slot w Ew hw
      exact ⟨sl, by simp [upd_ne _ _ hwx, hsl], hok, hslot.ext hext⟩
  · exact hi.heap.set_none x _
  · intro w hw
    by_cases hwx : w = x
    · subst hwx; exact hxn
    · simp only [Mem.set_st, upd_ne _ _ hwx] at hw; exact hi.nvSt w hw
  · intro w Ew b hw
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      rcases hm with h | h <;> rw [h] <;> simp
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.noInout w Ew b hw
  · intro w Ew hw
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      rcases hm with h | h <;> rw [h] <;> simp
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.noRegion w Ew hw
  · intro w Ew hw
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      rcases hm with h | h <;> rw [h] <;> simp
    · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.noDyn w Ew hw
  · refine ⟨?live, ?dtorc, ?armc, ?viewc⟩
    case armc =>
      intro w Ew hw hd
      by_cases hwx : w = x
      · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; rw [hdt] at hd; cases hd
      · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.wf.arm w Ew hw hd
    case viewc =>
      intro w Ew hw hd
      by_cases hwx : w = x
      · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; rw [hdb] at hd; cases hd
      · simp only [setE, upd_ne _ _ hwx] at hw; exact hi.wf.view w Ew hw hd
    case dtorc =>
      intro w Ew hw hd hos hn d hdd hnm
      by_cases hwx : w = x
      · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; rw [hdb] at hd; cases hd
      · simp only [setE, upd_ne _ _ hwx] at hw
        obtain ⟨Er, hEr, hro⟩ := hi.wf.dtor w Ew hw hd hos hn d hdd hnm
        exact ⟨Er, by simp [setE, upd_ne _ _ (hroot d.root Er hEr), hEr], hro⟩
    intro w Ew hw hlw hn r hr
    by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; rw [hl] at hlw; cases hlw
    · simp only [setE, upd_ne _ _ hwx] at hw
      obtain ⟨Er, hEr, hro⟩ := hi.wf w Ew hw hlw hn r hr
      exact ⟨Er, by simp [setE, upd_ne _ _ (hroot r Er hEr), hEr], hro⟩
  · exact noSelf_add hi.wf hi.noSelf hx (fun hl' => by rw [hl] at hl'; cases hl')
  · intro p Ep hp hmp
    by_cases hpx : p = x
    · subst hpx; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp; exact absurd hmp hrb
    · simp only [setE, upd_ne _ _ hpx] at hp; exact hi.rootbLive p Ep hp hmp
  · intro p Ep hp hmp
    by_cases hpx : p = x
    · subst hpx; simp only [setE, upd_same, Option.some.injEq] at hp; subst hp; exact absurd hmp hrb
    · simp only [setE, upd_ne _ _ hpx] at hp; exact hi.rootbLt p Ep hp hmp
  · have hΓ : ∀ r Er, Γ r = some Er → Er.live = true → Er.held = [] → Er.mode.ownSlot = true →
        ∃ Er', setE Γ x E r = some Er' ∧ Er'.live = true ∧ Er'.held = [] ∧ Er'.ty = Er.ty ∧ Er'.mode = Er.mode :=
      fun r Er hEr hl hh _ => ⟨Er, by simp [setE, upd_ne _ _ (hroot r Er hEr), hEr], hl, hh, rfl, rfl⟩
    intro w Ew hw hlw hn
    by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; rw [hl] at hlw; cases hlw
    · simp only [setE, upd_ne _ _ hwx] at hw
      exact (hi.names w Ew hw hlw hn).transport (fun r Er _ => hΓ r Er) (List.Subset.refl _)
  · exact hi.fresh.bind hx (FreshE.of_live hl)
  · intro w Ew sl T hw hlw hsl hT
    by_cases hwx : w = x
    · subst hwx; simp only [setE, upd_same, Option.some.injEq] at hw; subst hw; rw [hl] at hlw; cases hlw
    · simp only [setE, upd_ne _ _ hwx] at hw
      simp only [Mem.set_st, upd_ne _ _ hwx] at hsl
      exact hi.held w Ew sl T hw hlw hsl hT
  · intro w sl T hsl hT
    by_cases hwx : w = x
    · subst hwx; simp only [Mem.set_st, upd_same, Option.some.injEq] at hsl; subst hsl; exact (by cases hT)
    · simp only [Mem.set_st, upd_ne _ _ hwx] at hsl
      exact hi.pkgs w sl T hsl hT
  · intro w Ew sl T hw hsl hT hfn
    by_cases hwx : w = x
    · subst hwx; simp only [Mem.set_st, upd_same, Option.some.injEq] at hsl; subst hsl; exact (by cases hT)
    · simp only [setE, upd_ne _ _ hwx] at hw
      simp only [Mem.set_st, upd_ne _ _ hwx] at hsl
      exact hi.noPkg w Ew sl T hw hsl hT hfn
  · intro w Ew sl hw hsl
    by_cases hwx : w = x
    · subst hwx
      simp only [setE, upd_same, Option.some.injEq] at hw
      subst hw
      intro hd; rw [hdb] at hd; cases hd
    · simp only [setE, upd_ne _ _ hwx] at hw
      have hsl0 : m.st w = some sl := by simpa [Mem.set_st, upd_ne _ _ hwx] using hsl
      exact (hi.armed w Ew sl hw hsl0).keep fun _ _ _ dep _ => (rootKeep_ext hext dep.root).vkeep
  · intro w Ew sl T hw hsl hown' hT
    by_cases hwx : w = x
    · subst hwx; simp only [Mem.set_st, upd_same, Option.some.injEq] at hsl; subst hsl; cases hT
    · simp only [setE, upd_ne _ _ hwx] at hw
      have hsl0 : m.st w = some sl := by simpa [Mem.set_st, upd_ne _ _ hwx] using hsl
      exact (hi.shares w Ew sl T hw hsl0 hown' hT).of_blk rfl
  · intro k bl hk
    obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k bl hk
    exact ⟨h1, h2.of_blk rfl, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.of_blk rfl⟩, h4⟩
  · exact hi.pkgFree_addNone hx
  · intro w Ew T hw hT ho
    by_cases hwx : w = x
    · subst hwx; simp at hT
    · simp only [setE, upd_ne _ _ hwx] at hw
      rw [Mem.set_st, upd_ne _ _ hwx] at hT
      exact hi.selfOwn w Ew T hw hT ho

end A2

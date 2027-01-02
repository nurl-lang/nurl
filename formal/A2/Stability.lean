module

public import A2.Ctx

@[expose] public section

/-! A2 — what a change of memory leaves valid.

A borrow is valid through one of its dependencies.  If the memory that
dependency's root reaches is unchanged (`RootKeep`) — or changed only in a way
that does not end borrows of that kind (`push`/`pop` on the root) — the borrow
stays valid. -/

namespace A2

/-- `r` reaches in `m'` what it reached in `m`, and an owner stays one
    (A3.1: a share dependency on an owner lands in a payload while the
    owner's slot is there, `RootMem`), of the same tree (AGORA-2256: a
    dependency on a field says by its path where in that tree). -/
def RootKeep (m m' : Mem) (r : Var) : Prop :=
  (∀ n, RootNode m r n → RootNode m' r n) ∧ (∀ o, m.st r = some ⟨true, o⟩ → m'.st r = some ⟨true, o⟩)

/-- A slot that stays as it was keeps its owner. -/
theorem RootKeep.of_slot {m m' : Mem} {r : Var} (hs : m'.st r = m.st r)
    (hn : ∀ n, RootNode m r n → RootNode m' r n) : RootKeep m m' r :=
  ⟨hn, fun o ho => by rw [hs]; exact ho⟩

theorem RootAt.keep {m m' : Mem} {dep : Dep} (h : RootKeep m m' dep.root) {n0 : Val} (hr : RootAt m dep n0) :
    RootAt m' dep n0 := by
  obtain ⟨r, k⟩ := dep
  cases k <;> first | exact h.1 _ hr | exact h.2 _ hr

theorem RootKeep.rootMem {m m' : Mem} {r : Var} (h : RootKeep m m' r) (hr : RootMem m r) : RootMem m' r := by
  rcases hr with ⟨o, ho⟩ | ⟨n0, hn⟩
  · exact Or.inl ⟨o, h.2 o ho⟩
  · exact Or.inr ⟨n0, h.1 n0 hn⟩

def VKeep (m m' : Mem) (dep : Dep) : Prop :=
  ∀ d o l s, ViewAt m dep d o l s → ViewAt m' dep d o l s

/-- What a dependency of a borrowed value keeps: the `Vec` handles and (A3.1)
    the shares it lands, and (A3.5's third cut) the cell shares. -/
def HKeep (m m' : Mem) (dep : Dep) : Prop :=
  (∀ c t H, (∀ h ∈ H, VKeep m m' h) → m'.blk = m.blk → HrefAt m dep c t H → HrefAt m' dep c t H) ∧
  (∀ k q, m'.blk = m.blk → ArcLanded m dep (Val.share k q) → ArcLanded m' dep (Val.share k q)) ∧
  (∀ k, CellLanded m dep k → CellLanded m' dep k) ∧
  -- AGORA-1408: a buffer whose elements hold views stays landed, its
  -- elements' views valid (reordered, perhaps), so a slice of it keeps its
  -- elements' views (`ElemViews`); a change of such elements ends the
  -- slices instead
  ∀ s d H, s.holdsView = true → (∀ h ∈ H, VKeep m m' h) → m'.blk = m.blk →
    (∃ c es, Landed m dep (.node s c d es) ∧ WFv (.vec s) (.node s c d es) ∧
      ViewsOK m (.vec s) (.node s c d es) H) →
    ∃ c es, Landed m' dep (.node s c d es) ∧ WFv (.vec s) (.node s c d es) ∧
      ViewsOK m' (.vec s) (.node s c d es) H

/-- A dependency by name reaches no memory: nothing changes what it keeps. -/
theorem vkeep_name (m m' : Mem) (r : Var) (b : Eff) (t : Ty) : VKeep m m' ⟨r, .name b t⟩ := by
  intro d o l s ⟨_, _, _, hla, _⟩
  have := hla.notName; simp [Kind.isName] at this

theorem hkeep_name (m m' : Mem) (r : Var) (b : Eff) (t : Ty) : HKeep m m' ⟨r, .name b t⟩ := by
  refine ⟨fun c t H _ _ ⟨_, _, hla, _⟩ => ?_, fun k p _ hla => ?_, fun k hla => ?_,
    fun s d H _ _ _ ⟨c, es, hla, _, _⟩ => ?_⟩ <;>
  · have := hla.notName; simp [Kind.isName] at this

/-- AGORA-1158 (S2a): what a root reaches through shares it still reaches
    while each share its nodes hold stays reached and the blocks only grow
    (a block's payload as its holders read it stays as it was). -/
theorem ShReach.mono {m m' : Mem} {r : Var}
    (hn : ∀ n0 k, RootNode m r n0 → ShareIn k n0 → ShReach m' r k) (hb : BlkLe m.blk m'.blk) {k : Nat}
    (h : ShReach m r k) : ShReach m' r k := by
  induction h with
  | node h0 hs => exact hn _ _ h0 hs
  | pay _ hk hs ih =>
    obtain ⟨bl', hk', hrd⟩ := hb.rd hk
    exact .pay ih hk' (hrd ▸ hs)

/-- AGORA-1180: what `y` reaches through shares, `x` reaches, where every
    node `y`'s root reaches `x`'s does (a tree moved from `y` to `x`). -/
theorem ShReach.moveTo {m m' : Mem} {y x : Var}
    (hn : ∀ n0, RootNode m y n0 → RootNode m' x n0) (hb : BlkLe m.blk m'.blk) {k : Nat}
    (h : ShReach m y k) : ShReach m' x k := by
  induction h with
  | node h0 hs => exact .node (hn _ h0) hs
  | pay _ hk hs ih =>
    obtain ⟨bl', hk', hrd⟩ := hb.rd hk
    exact .pay ih hk' (hrd ▸ hs)

/-- AGORA-1158: where a reach through shares starts: a share in a node the
    root reaches, from whose block every root that reaches it reaches the
    rest of the way. -/
theorem ShReach.first {m : Mem} {r : Var} {k : Nat} (h : ShReach m r k) :
    ∃ n0 k1, RootNode m r n0 ∧ ShareIn k1 n0 ∧ ∀ r', ShReach m r' k1 → ShReach m r' k := by
  induction h with
  | node h0 hs => exact ⟨_, _, h0, hs, fun _ h => h⟩
  | pay _ hk hs ih =>
    obtain ⟨n0, k1, h0, hs1, f⟩ := ih
    exact ⟨n0, k1, h0, hs1, fun r' h => .pay (f r' h) hk hs⟩

/-- A share holds a share of its own block only. -/
theorem ShareIn.share_eq {k k0 : Nat} {q : Option Val} (h : ShareIn k (Val.share k0 q)) : k = k0 := by
  rcases h with ⟨p, hp⟩ | hc
  · cases p <;> cases q <;> cases hp <;> rfl
  · cases q <;> cases hc

theorem ShReach.keep {m m' : Mem} {r : Var} (hr : RootKeep m m' r) (hb : BlkLe m.blk m'.blk) {k : Nat}
    (h : ShReach m r k) : ShReach m' r k :=
  h.mono (fun _ _ h0 hs => .node (hr.1 _ h0) hs) hb

theorem InPayOf.mono {m m' : Mem} {r : Var} (hsr : ∀ k, ShReach m r k → ShReach m' r k)
    (hb : BlkLe m.blk m'.blk) {n : Val} (h : InPayOf m r n) : InPayOf m' r n := by
  obtain ⟨k, bl, hkb, hs, hr⟩ := h
  obtain ⟨bl', hk', hrd⟩ := hb.rd hkb
  exact ⟨k, bl', hk', hrd ▸ hs, hsr k hr⟩

/-- What lands through a dependency whose root reaches the same memory, the
    blocks only growing, still lands there. -/
theorem Landed.keep {m m' : Mem} {dep : Dep} {n : Val} (hr : RootKeep m m' dep.root)
    (hb : BlkLe m.blk m'.blk) (h : Landed m dep n) : Landed m' dep n := by
  rcases h with ⟨n0, h0, hl⟩ | ⟨hk, hro, hin⟩
  · exact Or.inl ⟨n0, h0.keep hr, hl⟩
  · exact Or.inr ⟨hk, hr.rootMem hro, hin.mono (fun _ => ShReach.keep hr hb) hb⟩

theorem CellLanded.keep {m m' : Mem} {dep : Dep} {k : Nat} (hr : RootKeep m m' dep.root)
    (h : CellLanded m dep k) : CellLanded m' dep k := by
  obtain ⟨n0, h0, hl⟩ := h
  exact ⟨n0, h0.keep hr, hl⟩

theorem ArcLanded.keep {m m' : Mem} {dep : Dep} {n : Val} (hr : RootKeep m m' dep.root)
    (hb : BlkLe m.blk m'.blk) (h : ArcLanded m dep n) : ArcLanded m' dep n := by
  rcases h with ⟨n0, h0, hl⟩ | ⟨hk, hro, hsr⟩
  · exact Or.inl ⟨n0, h0.keep hr, hl⟩
  · exact Or.inr ⟨hk, hr.rootMem hro, fun k hs => (hsr k hs).keep hr hb⟩

/-- A3.1: what lands in a payload stays while its block does, its root
    still reaches memory, and (AGORA-1158) still reaches through shares
    what it did. -/
theorem Landed.pay {m m' : Mem} {dep : Dep} {n : Val} (hb : BlkLe m.blk m'.blk)
    (hk : dep.kind = .share) (hro : RootMem m' dep.root)
    (hsr : ∀ k, ShReach m dep.root k → ShReach m' dep.root k) (h : Landed m dep n) : Landed m' dep n := by
  rcases h with ⟨n0, _, hl⟩ | ⟨hk, _, hin⟩
  · rcases hl with ⟨h, _⟩ | ⟨h, _⟩ | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨h, _⟩ | ⟨_, _, h, _⟩ <;> rw [hk] at h <;> cases h
  · exact Or.inr ⟨hk, hro, hin.mono hsr hb⟩

theorem RootKeep.vkeep {m m' : Mem} {dep : Dep} (h : RootKeep m m' dep.root)
    (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) : VKeep m m' dep := by
  intro d o l s ⟨c, es, hks, hla, hl, hw⟩
  exact ⟨c, es, hks, hla.keep h hb, hl, hw⟩

/-- A3.1: a dependency through a share keeps what it lands while the blocks
    only grow and its root still reaches memory (an owner whose slot stays
    owned), and (AGORA-1158) reaches through shares what it did. -/
theorem vkeep_share {m m' : Mem} (hb : BlkLe m.blk m'.blk) {r : Var} (hro : RootMem m' r)
    (hsr : ∀ k, ShReach m r k → ShReach m' r k) : VKeep m m' ⟨r, .share⟩ := by
  intro d o l s ⟨c, es, hks, hla, hl, hw⟩
  exact ⟨c, es, hks, hla.pay hb rfl hro hsr, hl, hw⟩

theorem ViewsOK.keep {m m' : Mem} {τ : Ty} {T : Val} {H : List Dep} (hk : ∀ h ∈ H, VKeep m m' h)
    (hv : ViewsOK m τ T H) (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) :
    ViewsOK m' τ T H := by
  intro s v hin
  obtain ⟨d, o, l, rfl, ⟨dep, hd, ha⟩ | hsv⟩ := hv s v hin
  · exact ⟨d, o, l, rfl, .inl ⟨dep, hd, hk dep hd d o l s ha⟩⟩
  · exact ⟨d, o, l, rfl, .inr (hsv.blkLe hb)⟩

/-- AGORA-1408: `HKeep`'s buffers, from a dependency that lands the same
    node after as before. -/
theorem elemKeep_same {m m' : Mem} {dep : Dep}
    (h : ∀ s c d es, s.holdsView = true → m'.blk = m.blk → Landed m dep (.node s c d es) →
      Landed m' dep (.node s c d es)) :
    ∀ s d H, s.holdsView = true → (∀ h ∈ H, VKeep m m' h) → m'.blk = m.blk →
      (∃ c es, Landed m dep (.node s c d es) ∧ WFv (.vec s) (.node s c d es) ∧
        ViewsOK m (.vec s) (.node s c d es) H) →
      ∃ c es, Landed m' dep (.node s c d es) ∧ WFv (.vec s) (.node s c d es) ∧
        ViewsOK m' (.vec s) (.node s c d es) H :=
  fun s d _ hs hH hb ⟨c, es, hla, hw, hvs⟩ => ⟨c, es, h s c d es hs hb hla, hw, hvs.keep hH (BlkLe.of_eq hb)⟩

/-- An armed binding's value stays valid where what it views in memory
    stays. -/
theorem ArmOK.keep {m m' : Mem} {E : Entry} {sl : Slot}
    (hk : E.dtor = true → E.dbind = true → E.mode.ownSlot = true → ∀ dep ∈ memDeps E.held, VKeep m m' dep)
    (h : ArmOK m E sl) (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) : ArmOK m' E sl := by
  intro hd hos T hT
  obtain ⟨h1, h2⟩ := h hd hos T hT
  exact ⟨h1, (h2.memDeps.keep (hk h1 hd hos) hb).mono (fun d hd => (List.mem_filter.mp hd).1)⟩

theorem RootKeep.hkeep {m m' : Mem} {dep : Dep} (h : RootKeep m m' dep.root) : HKeep m m' dep := by
  refine ⟨fun c t H hH hb ⟨d, es, hla, hw, hv, hn, hsh⟩ => ?_, fun k p hb hla => hla.keep h (BlkLe.of_eq hb),
    fun k hla => hla.keep h, elemKeep_same fun s c d es _ hb hla => hla.keep h (BlkLe.of_eq hb)⟩
  exact ⟨d, es, hla.keep h (BlkLe.of_eq hb), hw, hv.keep hH (BlkLe.of_eq hb), hn, hsh.of_blk hb⟩

theorem ValOK.keep {m m' : Mem} {τ : Ty} {v : Val} {P H : List Dep}
    (hp : ∀ dep ∈ P, VKeep m m' dep ∧ HKeep m m' dep) (hh : ∀ dep ∈ H, VKeep m m' dep ∧ HKeep m m' dep)
    (h : ValOK m τ v P H) (hb : m'.blk = m.blk := by rfl) : ValOK m' τ v P H := by
  induction h with
  | int => exact .int
  | arc h hw hv hl =>
    obtain ⟨dep, hd, hla⟩ := hl
    exact .arc (by rw [hb]; exact h) hw hv ⟨dep, hd, (hp dep hd).2.2.1 _ (some _) hb hla⟩
  | rguard h hw hv hl =>
    obtain ⟨dep, hd, hla⟩ := hl
    exact .rguard (by rw [hb]; exact h) hw hv ⟨dep, hd, (hp dep hd).2.2.1 _ (some _) hb hla⟩
  | lk h hl =>
    obtain ⟨dep, hd, hla⟩ := hl
    exact .lk (by rw [hb]; exact h) ⟨dep, hd, (hp dep hd).2.2.1 _ none hb hla⟩
  | cell h hl =>
    obtain ⟨dep, hd, hla⟩ := hl
    exact .cell (by rw [hb]; exact h) ⟨dep, hd, (hp dep hd).2.2.2.1 _ hla⟩
  | href h =>
    obtain ⟨dep, hd, ha⟩ := h
    exact .href ⟨dep, hd, (hp dep hd).2.1 _ _ _ (fun h hh' => (hh h hh').1) hb ha⟩
  | view h he =>
    obtain ⟨dep, hd, ha⟩ := h
    refine .view ⟨dep, hd, (hp dep hd).1 _ _ _ _ ha⟩ (fun hv => ?_)
    obtain ⟨dep', hd', hel⟩ := he hv
    exact ⟨dep', hd', (hp dep' hd').2.2.2.2 _ _ _ hv (fun h hh' => (hh h hh').1) hb hel⟩
  | sview h => exact .sview (h.of_blk hb)
  | pair _ _ ihx ihy =>
    exact .pair (ihx (projHeld_all hp hh) hh) (ihy (projHeld_all hp hh) hh)
  | inl _ ih =>
    exact .inl (ih (projHeld_all hp hh) hh)
  | inr _ ih =>
    exact .inr (ih (projHeld_all hp hh) hh)
  | @pkg fs te ms q x cs P H _ hq ih =>
    have hr : ∀ dep ∈ envDeps cs H, VKeep m m' dep ∧ HKeep m m' dep := fun dep hd => hh dep (envDeps_sub _ _ hd)
    have hph : ∀ dep ∈ P ++ envDeps cs H, VKeep m m' dep ∧ HKeep m m' dep := fun dep hd => by
      rcases List.mem_append.mp hd with hd | hd
      · exact hp dep hd
      · exact hr dep hd
    exact .pkg (ih hph hr) hq
  | dtor _ ih => exact .dtor (ih hp hh)
  | mus _ ih => mu_ih; exact .mus (ih hp hh)
  | mup _ ih => mu_ih; exact .mup (ih hp hh)

/-! ### Borrowed parameters reach only frozen owners -/

theorem ViewIn.holdsView {τ T s v} (h : ViewIn τ T s v) : τ.holdsView = true := by
  induction h with
  | here => rfl
  | child _ _ ih => simpa [Ty.holdsView] using ih
  | fst _ ih => simp [Ty.holdsView, ih]
  | snd _ ih => simp [Ty.holdsView, ih]
  | inl _ ih => simp [Ty.holdsView, ih]
  | inr _ ih => simp [Ty.holdsView, ih]
  | pkg _ hq _ => simpa [Ty.holdsView] using hq
  | dtor _ ih => exact ih
  | mus _ ih => mu_ih; exact ih
  | mup _ ih => mu_ih; exact ih

/-- AGORA-1408: a view reached inside a value of a flat type is of
    elements that hold no views (a closure's environment is flat,
    `Cross.Fits.flat`). -/
theorem ViewIn.flat {τ T s v} (h : ViewIn τ T s v) (hw : WFv τ T) (hf : τ.viewsFlat = true) :
    s.holdsView = false := by
  induction h with
  | here => simpa [Ty.viewsFlat] using hf
  | child he _ ih =>
    cases hw with
    | node h => exact ih (h _ he) (by simpa [Ty.viewsFlat] using hf)
  | fst _ ih =>
    cases hw with
    | pair ha _ => exact ih ha (by simp only [Ty.viewsFlat, Bool.and_eq_true] at hf; exact hf.1)
  | snd _ ih =>
    cases hw with
    | pair _ hb => exact ih hb (by simp only [Ty.viewsFlat, Bool.and_eq_true] at hf; exact hf.2)
  | inl _ ih =>
    cases hw with
    | inl ha => exact ih ha (by simp only [Ty.viewsFlat, Bool.and_eq_true] at hf; exact hf.1)
  | inr _ ih =>
    cases hw with
    | inr hb => exact ih hb (by simp only [Ty.viewsFlat, Bool.and_eq_true] at hf; exact hf.2)
  | pkg _ _ ih =>
    cases hw with
    | pkg hte hq => exact ih hte hq.flat
  | dtor _ ih =>
    cases hw with
    | dtor _ hw' => exact ih hw' (by simpa [Ty.viewsFlat] using hf)
  | @mus a b x s v hin _ =>
    have h0 : (Ty.mus a b).holdsView = false := by simpa [Ty.viewsFlat, Ty.holdsView] using hf
    have := hin.holdsView; rw [Ty.holdsView_undtor, h0] at this; cases this
  | @mup a b x s v hin _ =>
    have h0 : (Ty.mup a b).holdsView = false := by simpa [Ty.viewsFlat, Ty.holdsView] using hf
    have := hin.holdsView; rw [Ty.holdsView_undtor, h0] at this; cases this

theorem no_views {t : Ty} (ht : t.holdsView = false) (m : Mem) (T : Val) (H : List Dep) :
    ViewsOK m (.vec t) T H := by
  intro s v hin
  have := hin.holdsView
  simp [Ty.holdsView, ht] at this

theorem nodeAt_of_owned {m : Mem} {o : Var} {T n : Val} (ho : OwnedAt m o T) (hs : Sub n T)
    {t : Ty} {c d : Nat} {es : List Val} (hn : n = .node t c d es) : NodeAt m c n :=
  Or.inl ⟨o, T, ho, hs, t, d, es, hn⟩

theorem dataAt_of_owned {m : Mem} {o : Var} {T n : Val} (ho : OwnedAt m o T) (hs : Sub n T)
    {t : Ty} {c d : Nat} {es : List Val} (hn : n = .node t c d es) : DataAt m d n :=
  Or.inl ⟨o, T, ho, hs, t, c, es, hn⟩

/-- A3.1: a value lying in an owned tree, or in a live block's payload. -/
def InMem (m : Mem) (n : Val) : Prop :=
  (∃ o T, OwnedAt m o T ∧ Sub n T) ∨ ∃ k bl, m.blk k = some bl ∧ Sub n bl.rd

theorem InMem.sub {m : Mem} {n n' : Val} (h : InMem m n) (hs : Sub n' n) : InMem m n' := by
  rcases h with ⟨o, T, hT, h⟩ | ⟨k, bl, hk, h⟩
  · exact Or.inl ⟨o, T, hT, hs.trans h⟩
  · exact Or.inr ⟨k, bl, hk, hs.trans h⟩

theorem InMem.nodeAt {m : Mem} {n : Val} (h : InMem m n) {t : Ty} {c d : Nat} {es : List Val}
    (hn : n = .node t c d es) : NodeAt m c n := by
  rcases h with ⟨o, T, hT, h⟩ | ⟨k, bl, hk, h⟩
  · exact Or.inl ⟨o, T, hT, h, t, d, es, hn⟩
  · exact Or.inr ⟨k, bl, hk, h, t, d, es, hn⟩

theorem InMem.dataAt {m : Mem} {n : Val} (h : InMem m n) {t : Ty} {c d : Nat} {es : List Val}
    (hn : n = .node t c d es) : DataAt m d n := by
  rcases h with ⟨o, T, hT, h⟩ | ⟨k, bl, hk, h⟩
  · exact Or.inl ⟨o, T, hT, h, t, c, es, hn⟩
  · exact Or.inr ⟨k, bl, hk, h, t, c, es, hn⟩

theorem NodeAt.inMem {m : Mem} {c : Nat} {n : Val} (h : NodeAt m c n) : InMem m n := by
  rcases h with ⟨o, T, hT, h, _⟩ | ⟨k, bl, hk, h, _⟩
  · exact Or.inl ⟨o, T, hT, h⟩
  · exact Or.inr ⟨k, bl, hk, h⟩

theorem DataAt.inMem {m : Mem} {d : Nat} {n : Val} (h : DataAt m d n) : InMem m n := by
  rcases h with ⟨o, T, hT, h, _⟩ | ⟨k, bl, hk, h, _⟩
  · exact Or.inl ⟨o, T, hT, h⟩
  · exact Or.inr ⟨k, bl, hk, h⟩

theorem NodeAt.eq {m : Mem} {c : Nat} {n : Val} (h : NodeAt m c n) : ∃ ty d es, n = .node ty c d es := by
  rcases h with ⟨_, _, _, _, h⟩ | ⟨_, _, _, _, h⟩ <;> exact h

theorem DataAt.eq {m : Mem} {d : Nat} {n : Val} (h : DataAt m d n) : ∃ ty c es, n = .node ty c d es := by
  rcases h with ⟨_, _, _, _, h⟩ | ⟨_, _, _, _, h⟩ <;> exact h

/-- What lies in a live block's payload stays there while the block lives. -/
theorem InMem.grow_pay {m m' : Mem} (hb : BlkLe m.blk m'.blk) {n : Val} {k : Nat} {bl : Blk}
    (hk : m.blk k = some bl) (hs : Sub n bl.rd) : InMem m' n :=
  Or.inr (InPay.grow hb ⟨k, bl, hk, hs⟩)

theorem InMem.mono {m m' : Mem} (hown : ∀ o T, OwnedAt m o T → OwnedAt m' o T)
    (hb : BlkLe m.blk m'.blk) {n : Val} (h : InMem m n) : InMem m' n := by
  rcases h with ⟨o, T, hT, h⟩ | ⟨k, bl, hk, h⟩
  · exact Or.inl ⟨o, T, hown o T hT, h⟩
  · exact Or.inr (InPay.grow hb ⟨k, bl, hk, h⟩)

theorem NodeAt.mono {m m' : Mem} (hown : ∀ o T, OwnedAt m o T → OwnedAt m' o T)
    (hb : BlkLe m.blk m'.blk) {c : Nat} {n : Val} (h : NodeAt m c n) : NodeAt m' c n := by
  obtain ⟨t, d, es, rfl⟩ := h.eq
  exact (h.inMem.mono hown hb).nodeAt rfl

theorem DataAt.mono {m m' : Mem} (hown : ∀ o T, OwnedAt m o T → OwnedAt m' o T)
    (hb : BlkLe m.blk m'.blk) {d : Nat} {n : Val} (h : DataAt m d n) : DataAt m' d n := by
  obtain ⟨t, c, es, rfl⟩ := h.eq
  exact (h.inMem.mono hown hb).dataAt rfl

theorem DataAtM.inMem {m : Mem} {d : Nat} {n : Val} (h : DataAtM m d n) : InMem m n := h.dataAt.inMem

theorem DataAtM.eq {m : Mem} {d : Nat} {n : Val} (h : DataAtM m d n) : ∃ ty c es, n = .node ty c d es :=
  h.dataAt.eq

theorem DataAtM.mono {m m' : Mem} (hown : ∀ o T, OwnedAt m o T → OwnedAt m' o T)
    (hb : BlkLe m.blk m'.blk) {d : Nat} {n : Val} (h : DataAtM m d n) : DataAtM m' d n := by
  rcases h with ⟨o, T, hT, hs, he⟩ | ⟨k, bl, hk, hs, ty, c, es, he, hkd⟩
  · exact .inl ⟨o, T, hown o T hT, hs, he⟩
  · obtain ⟨bl', hk', hkp⟩ := hb k bl hk
    exact .inr ⟨k, bl', hk', by rw [hkp.rd]; exact hs, ty, c, es, he, by rw [hkp.2.1]; exact hkd⟩

/-- A node of memory stays one while every owned tree is still owned and the
    blocks are kept. -/
theorem DataAtM.move {m m' : Mem} (hown : ∀ o T, OwnedAt m o T → ∃ o', OwnedAt m' o' T)
    (hb : BlkLe m.blk m'.blk) {d : Nat} {n : Val} (h : DataAtM m d n) : DataAtM m' d n := by
  rcases h with ⟨o, T, hT, hs, he⟩ | ⟨k, bl, hk, hs, ty, c, es, he, hkd⟩
  · obtain ⟨o', h'⟩ := hown o T hT
    exact .inl ⟨o', T, h', hs, he⟩
  · obtain ⟨bl', hk', hkp⟩ := hb k bl hk
    exact .inr ⟨k, bl', hk', by rw [hkp.rd]; exact hs, ty, c, es, he, by rw [hkp.2.1]; exact hkd⟩

/-- A node in memory is one of memory (`DataAtM`), or a node of integers in
    a static literal's block. -/
theorem InMem.dataAtM_or {m : Mem} {n : Val} (h : InMem m n) {t : Ty} {c d : Nat} {es : List Val}
    (hn : n = .node t c d es) :
    DataAtM m d n ∨ t = .int ∧ ∃ k bl, m.blk k = some bl ∧ bl.kind = .static ∧ Sub n bl.rd := by
  rcases h with ⟨o, T, hT, h⟩ | ⟨k, bl, hk, h⟩
  · exact .inl (.inl ⟨o, T, hT, h, t, c, es, hn⟩)
  · by_cases hks : bl.kind = .static ∧ t = .int
    · exact .inr ⟨hks.2, k, bl, hk, hks.1, h⟩
    · exact .inl (.inr ⟨k, bl, hk, h, t, c, es, hn, by
        by_cases h1 : bl.kind = .static
        · exact .inr fun h2 => hks ⟨h1, h2⟩
        · exact .inl h1⟩)

/-- AGORA-980: **a static literal's text is no other memory**: its buffer
    lies in no owned tree and in no payload but its own block's. -/
theorem HeapOK.static_node {m : Mem} (hh : HeapOK m) {k : Nat} {bl : Blk} (hk : m.blk k = some bl)
    (hks : bl.kind = .static) {c d : Nat} {es : List Val} (hs : Sub (.node .int c d es) bl.rd)
    {n : Val} (hn : DataAtM m d n) : False := by
  -- the node at `d` is the literal's
  have hda : DataAt m d (.node .int c d es) := .inr ⟨k, bl, hk, hs, .int, c, es, rfl⟩
  have := dataAt_unique hh hn.dataAt hda
  subst this
  have hdr : d ∈ bl.rd.ids := hs.ids d (by simp [Val.ids])
  have hd' : d ∈ bl.tree.ids := by
    obtain ⟨t, kd, p⟩ := bl
    cases hks; exact hdr
  obtain ⟨_, _, hown⟩ := hh.blk k _ hk
  obtain ⟨_, _, hno, hnb⟩ := hown d hd'
  rcases hn with ⟨x, T, hx, hsT, _⟩ | ⟨k', bl', hk', hs', ty, c', es', he, hkd⟩
  · exact hno x T hx (hsT.ids d (by simp [Val.ids]))
  · cases he
    have hkd : bl'.kind ≠ .static := hkd.resolve_right (fun h => h rfl)
    have hdr' : d ∈ bl'.rd.ids := hs'.ids d (by simp [Val.ids])
    by_cases hkk : k' = k
    · subst hkk; rw [hk] at hk'; cases hk'; exact hkd hks
    obtain ⟨t', kd, p⟩ := bl'
    cases kd with
    | arc => exact hnb k' _ hkk hk' hdr'
    | static => exact hkd rfl
    | lock => simp [Blk.rd] at hdr'
    | dead => simp [Blk.rd] at hdr'
    | view =>
      obtain ⟨k0, t0, q, rfl, rfl, hk0⟩ := hh.views.view hk'
      have hk0k : k0 ≠ k := fun e => by subst e; rw [hk] at hk0; cases hk0; cases hks
      refine hnb k0 _ hk0k hk0 ?_
      simp only [Blk.rd_view, Option.getD_some, Val.ids, List.mem_append] at hdr'
      rcases hdr' with h | h
      · simp at h
      · simpa using h

theorem SViewAt.not_dataAtM {m : Mem} (hh : HeapOK m) {d o l : Nat} {t : Ty} (h : SViewAt m d o l t)
    {n : Val} (hn : DataAtM m d n) : False := by
  obtain ⟨_, k, bl, c, es, hk, hks, hs, _, _⟩ := h
  exact hh.static_node hk hks hs hn

/-- A static literal's buffer is an address its block's payload owns. -/
theorem SViewAt.payAddr {m : Mem} {d o l : Nat} {t : Ty} (h : SViewAt m d o l t) : PayAddr m d := by
  obtain ⟨_, k, bl, c, es, hk, hks, hs, _, _⟩ := h
  refine ⟨k, bl, hk, ?_⟩
  have hdr : d ∈ bl.rd.ids := hs.ids d (by simp [Val.ids])
  obtain ⟨t, kd, p⟩ := bl
  cases hks; exact hdr

/-- A node of memory found in a block is no static literal's text. -/
theorem DataAtM.kind_of {m : Mem} (hh : HeapOK m) {d : Nat} {n : Val} (h : DataAtM m d n) {k : Nat}
    {bl : Blk} (hk : m.blk k = some bl) (hs : Sub n bl.rd) {ty : Ty} {c : Nat} {es : List Val}
    (hn : n = .node ty c d es) : bl.kind ≠ .static ∨ ty ≠ .int := by
  by_cases hks : bl.kind = .static ∧ ty = .int
  · obtain ⟨hks, rfl⟩ := hks
    subst hn
    exact (hh.static_node hk hks hs h).elim
  · by_cases h1 : bl.kind = .static
    · exact .inr fun h2 => hks ⟨h1, h2⟩
    · exact .inl h1

theorem Lands.sub {k : Kind} {n n0 : Val} (h : Lands k n n0) : Sub n n0 := by
  rcases h with ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, hb⟩ | ⟨_, _, hb⟩ | ⟨_, hb⟩ | ⟨_, _, _, _, hv, hs⟩
  · exact Sub.refl _
  · exact Sub.refl _
  · exact hb.sub
  · exact hb.below.sub
  · exact hb.sub
  · exact hs.trans (fieldAt_sub hv)

theorem Top.sub {n v : Val} (h : Top n v) : Sub n v := by
  induction h with
  | refl => exact Sub.refl _
  | fst _ ih => exact Sub.fst ih
  | snd _ ih => exact Sub.snd ih
  | inl _ ih => exact Sub.inl ih
  | inr _ ih => exact Sub.inr ih
  | pkg _ ih => exact Sub.pkg ih

theorem Top.trans {a b c : Val} (h1 : Top a b) (h2 : Top b c) : Top a c := by
  induction h2 with
  | refl => exact h1
  | fst _ ih => exact Top.fst ih
  | snd _ ih => exact Top.snd ih
  | inl _ ih => exact Top.inl ih
  | inr _ ih => exact Top.inr ih
  | pkg _ ih => exact Top.pkg ih

theorem Top.node {n : Val} {t : Ty} {c d : Nat} {es : List Val} (h : Top n (.node t c d es)) :
    n = .node t c d es := by
  cases h; rfl

/-- Every node a root reaches is inside some owned tree, or (A3.1) in a live
    block's payload; what else it reaches is a share at the top of a
    borrowed slot. -/
theorem RootNode.owned {m : Mem} {r : Var} {n : Val} (h : RootNode m r n) :
    InMem m n ∨ (∃ k q, n = Val.share k q) ∨ ∃ k, n = .cell k := by
  rcases h with ⟨T, h, ht⟩ | ⟨_, c, _, _, hn⟩ | ⟨_, d, _, _, _, _, hn⟩ | ⟨_, k, q, _, _, rfl⟩ |
    ⟨_, k, _, _, rfl⟩
  · exact Or.inl (Or.inl ⟨r, T, h, ht.sub⟩)
  · exact Or.inl hn.inMem
  · exact Or.inl hn.inMem
  · exact Or.inr (Or.inl ⟨k, q, rfl⟩)
  · exact Or.inr (Or.inr ⟨k, rfl⟩)

/-- Nothing lies below a share: a payload is the block's, not the share's. -/
theorem lands_arc {kd : Kind} {n : Val} {k : Nat} {q : Val} (h : Lands kd n (.arc k q)) : n = .arc k q := by
  rcases h with ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, e, hc, _⟩ | ⟨_, _, _, _, _, _, _, hn, _⟩ | ⟨_, e, hc, _⟩ |
      ⟨p, _, _, hp, hv, _⟩
  · rfl
  · rfl
  · cases hc
  · cases hn
  · cases hc
  · obtain ⟨_, hc, _⟩ := fieldAt_below hp hv (Sub.refl _); cases hc

/-- AGORA-1077: a share names its block and payload. -/
theorem Val.share_inj {k k' : Nat} {q q' : Option Val} (h : Val.share k q = Val.share k' q') :
    k = k' ∧ q = q' := by
  cases q <;> cases q' <;> simp only [Val.share, Val.arc.injEq, Val.lk.injEq, reduceCtorEq] at h ⊢
  · exact ⟨h, trivial⟩
  · exact ⟨h.1, by rw [h.2]⟩

/-- AGORA-1077: nor below any share. -/
theorem lands_share {kd : Kind} {n : Val} {k : Nat} {q : Option Val} (h : Lands kd n (Val.share k q)) :
    n = Val.share k q := by
  cases q with
  | some p => exact lands_arc h
  | none =>
    rcases h with ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, e, hc, _⟩ | ⟨_, _, _, _, _, _, _, hn, _⟩ | ⟨_, e, hc, _⟩ |
      ⟨p, _, _, hp, hv, _⟩
    · rfl
    · rfl
    · cases hc
    · cases hn
    · cases hc
    · obtain ⟨_, hc, _⟩ := fieldAt_below hp hv (Sub.refl _); cases hc

/-- A3.5's third cut: nothing lies below a cell share either. -/
theorem lands_cell {kd : Kind} {n : Val} {k : Nat} (h : Lands kd n (.cell k)) : n = .cell k := by
  rcases h with ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, e, hc, _⟩ | ⟨_, _, _, _, _, _, _, hn, _⟩ | ⟨_, e, hc, _⟩ |
      ⟨p, _, _, hp, hv, _⟩
  · rfl
  · rfl
  · cases hc
  · cases hn
  · cases hc
  · obtain ⟨_, hc, _⟩ := fieldAt_below hp hv (Sub.refl _); cases hc

/-- What lands through a dependency is in an owned tree or a live payload,
    or is a share (A3.5's third cut: or a cell share) a borrowed root holds. -/
theorem Landed.inMem' {m : Mem} {dep : Dep} {n : Val} (h : Landed m dep n) :
    InMem m n ∨ (∃ k q, n = Val.share k q) ∨ ∃ k, n = .cell k := by
  rcases h with ⟨n0, hr, hl⟩ | ⟨_, _, k, bl, hk, hs, _⟩
  · rcases hr.node.owned with h | ⟨k, q, rfl⟩ | ⟨k, rfl⟩
    · exact Or.inl (h.sub hl.sub)
    · exact Or.inr (Or.inl ⟨k, q, lands_share hl⟩)
    · exact Or.inr (Or.inr ⟨k, lands_cell hl⟩)
  · exact Or.inl (Or.inr ⟨k, bl, hk, hs⟩)

/-- A node that lands through a dependency is in an owned tree or a live
    payload. -/
theorem Landed.inMem {m : Mem} {dep : Dep} {t : Ty} {c d : Nat} {es : List Val}
    (h : Landed m dep (.node t c d es)) : InMem m (.node t c d es) := by
  rcases h.inMem' with h | ⟨_, q, h⟩ | ⟨_, h⟩
  · exact h
  · cases q <;> cases h
  · cases h

/-- What lands through a dependency, its root reaches memory. -/
theorem Landed.rootMem {m : Mem} {dep : Dep} {n : Val} (h : Landed m dep n) : RootMem m dep.root := by
  rcases h with ⟨n0, hr, _⟩ | ⟨_, hro, _⟩
  · exact Or.inr ⟨n0, hr⟩
  · exact hro

theorem ArcLanded.rootMem {m : Mem} {dep : Dep} {n : Val} (h : ArcLanded m dep n) : RootMem m dep.root := by
  rcases h with ⟨n0, hr, _⟩ | ⟨_, hro, _⟩
  · exact Or.inr ⟨n0, hr⟩
  · exact hro

/-- AGORA-1158: a share that lands through a dependency is of a block its
    root reaches through shares. -/
theorem ArcLanded.shReach {m : Mem} {dep : Dep} {n : Val} (h : ArcLanded m dep n) {k : Nat}
    (hs : ShareIn k n) : ShReach m dep.root k := by
  rcases h with ⟨n0, hr, hl⟩ | ⟨_, _, hsr⟩
  · exact .node hr (hs.sub hl.sub)
  · exact hsr k hs

theorem ArcLanded.root {m : Mem} {dep : Dep} {n : Val} (h : ArcLanded m dep n) (hk : dep.kind.viaPay ≠ true) :
    ∃ n0, RootNode m dep.root n0 ∧ Lands dep.kind n n0 := by
  rcases h with ⟨n0, h, hl⟩ | ⟨h, _⟩
  · exact ⟨n0, h.node, hl⟩
  · exact absurd h hk

/-- An owner whose slot is there reaches memory. -/
theorem RootMem.own {m : Mem} {r : Var} {o : Option Val} (h : m.st r = some ⟨true, o⟩) : RootMem m r :=
  Or.inl ⟨o, h⟩

/-- Off a share, what lands does so through the root's node. -/
theorem Landed.root {m : Mem} {dep : Dep} {n : Val} (h : Landed m dep n) (hk : dep.kind.viaPay ≠ true) :
    ∃ n0, RootNode m dep.root n0 ∧ Lands dep.kind n n0 := by
  rcases h with ⟨n0, h, hl⟩ | ⟨h, _⟩
  · exact ⟨n0, h.node, hl⟩
  · exact absurd h hk

theorem append_assoc_sub {P H : List Dep} : (P ++ H) ++ H ⊆ P ++ H := by
  intro d hd
  rcases List.mem_append.mp hd with hd | hd
  · exact hd
  · exact List.mem_append_right _ hd

/-- What a part depends on or holds, the whole does. -/
theorem append_proj_sub {t : Ty} {P H : List Dep} : (P ++ projHeld t H) ++ H ⊆ P ++ H := by
  intro d hd
  rcases List.mem_append.mp hd with hd | hd
  · rcases List.mem_append.mp hd with hd | hd
    · exact List.mem_append_left _ hd
    · exact List.mem_append_right _ (projHeld_sub _ _ hd)
  · exact List.mem_append_right _ hd

theorem append_readers_sub {P H : List Dep} : (P ++ readers H) ++ readers H ⊆ P ++ H := by
  intro d hd
  simp only [List.mem_append] at hd ⊢
  rcases hd with (hd | hd) | hd
  · exact Or.inl hd
  · exact Or.inr (readers_sub _ hd)
  · exact Or.inr (readers_sub _ hd)

theorem append_envDeps_sub {cs : List (Var × PMode × Ty)} {P H : List Dep} :
    (P ++ envDeps cs H) ++ envDeps cs H ⊆ P ++ H := by
  intro d hd
  simp only [List.mem_append] at hd ⊢
  rcases hd with (hd | hd) | hd
  · exact Or.inl hd
  · exact Or.inr (envDeps_sub _ _ hd)
  · exact Or.inr (envDeps_sub _ _ hd)

/-- A `Vec` handle inside a borrowed value reaches its node through one of
    the value's dependencies. -/
theorem valOK_href {m : Mem} (hh : HeapOK m) {c : Nat} {n : Val} (hn : NodeAt m c n)
    {τ : Ty} {w : Val} {P H : List Dep} (hok : ValOK m τ w P H) (ht : Top (.href c) w) :
    ∃ dep ∈ P ++ H, Landed m dep n := by
  induction hok with
  | int => cases ht
  | arc _ _ _ _ => cases ht
  | rguard _ _ _ _ => cases ht
  | lk => cases ht
  | cell => cases ht
  | view _ => cases ht
  | sview _ => cases ht
  | @href t c' P H h =>
    obtain ⟨dep, hd, d, es, hla, _⟩ := h
    cases ht
    have := nodeAt_unique hh hn (hla.inMem.nodeAt rfl)
    subst this
    exact ⟨dep, List.mem_append_left _ hd, hla⟩
  | pair _ _ ihx ihy =>
    cases ht with
    | fst ht => obtain ⟨dep, hd, rest⟩ := ihx ht; exact ⟨dep, append_proj_sub hd, rest⟩
    | snd ht => obtain ⟨dep, hd, rest⟩ := ihy ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | inl _ ih =>
    cases ht with
    | inl ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | inr _ ih =>
    cases ht with
    | inr ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | pkg _ _ ih =>
    cases ht with
    | pkg ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_envDeps_sub hd, rest⟩
  | dtor _ ih => exact ih ht
  | mus _ ih => mu_ih; exact ih ht
  | mup _ ih => mu_ih; exact ih ht

/-- A view inside a borrowed value reaches its buffer through one of the
    value's dependencies, of a kind that ends views. -/
theorem valOK_view {m : Mem} (hh : HeapOK m) {d o l : Nat} {n : Val} (hn : DataAtM m d n)
    {τ : Ty} {w : Val} {P H : List Dep} (hok : ValOK m τ w P H) (ht : Top (.view d o l) w) :
    ∃ dep ∈ P ++ H, dep.kind ≠ .self ∧ Landed m dep n := by
  induction hok with
  | int => cases ht
  | arc _ _ _ _ => cases ht
  | rguard _ _ _ _ => cases ht
  | lk => cases ht
  | cell => cases ht
  | href _ => cases ht
  | @view t d' o' l' P H h =>
    obtain ⟨dep, hd, c, es, hks, hla, _, _⟩ := h
    cases ht
    have := dataAt_unique hh hn.dataAt (hla.inMem.dataAt rfl)
    subst this
    exact ⟨dep, List.mem_append_left _ hd, hks, hla⟩
  | sview h =>
    -- AGORA-980: a static literal's text is no node of memory
    cases ht
    exact (h.not_dataAtM hh hn).elim
  | pair _ _ ihx ihy =>
    cases ht with
    | fst ht => obtain ⟨dep, hd, rest⟩ := ihx ht; exact ⟨dep, append_proj_sub hd, rest⟩
    | snd ht => obtain ⟨dep, hd, rest⟩ := ihy ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | inl _ ih =>
    cases ht with
    | inl ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | inr _ ih =>
    cases ht with
    | inr ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | pkg _ _ ih =>
    cases ht with
    | pkg ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_envDeps_sub hd, rest⟩
  | dtor _ ih => exact ih ht
  | mus _ ih => mu_ih; exact ih ht
  | mup _ ih => mu_ih; exact ih ht

/-- A value held at the top of a borrowed slot `y` is valid through `y`
    itself: every handle in it is one `y` holds. -/
theorem valOK_via {m : Mem} {y : Var} {T : Val} (hy : m.st y = some ⟨false, some T⟩)
    {τ : Ty} {w : Val} {P H : List Dep} (hok : ValOK m τ w P H) :
    ∀ {Q : List Dep}, Top w T → ⟨y, .view⟩ ∈ Q → ValOK m τ w Q H := by
  induction hok with
  | int => intro _ _ _; exact .int
  | @arc t k p P H h hw hv _ =>
    intro Q ht hq
    exact .arc h hw hv ⟨_, hq, Or.inl ⟨_, Or.inr (Or.inr (Or.inr (Or.inl ⟨T, k, p, hy, ht, rfl⟩))), Or.inr (Or.inl ⟨rfl, rfl⟩)⟩⟩
  | @rguard t k p P H h hw hv _ =>
    intro Q ht hq
    exact .rguard h hw hv ⟨_, hq, Or.inl ⟨_, Or.inr (Or.inr (Or.inr (Or.inl ⟨T, k, p, hy, ht, rfl⟩))), Or.inr (Or.inl ⟨rfl, rfl⟩)⟩⟩
  | @lk t k P H h _ =>
    intro Q ht hq
    exact .lk h ⟨_, hq, Or.inl ⟨_, Or.inr (Or.inr (Or.inr (Or.inl ⟨T, k, none, hy, ht, rfl⟩))), Or.inr (Or.inl ⟨rfl, rfl⟩)⟩⟩
  | @cell t k P H h _ =>
    intro Q ht hq
    exact .cell h ⟨_, hq, _, Or.inr (Or.inr (Or.inr (Or.inr ⟨T, k, hy, ht, rfl⟩))), Or.inr (Or.inl ⟨rfl, rfl⟩)⟩
  | @href t c P H h =>
    intro Q ht hq
    obtain ⟨dep, hd, d, es, hla, hw, hv⟩ := h
    exact .href ⟨_, hq, d, es,
      Or.inl ⟨_, Or.inr (Or.inl ⟨T, c, hy, ht, hla.inMem.nodeAt rfl⟩), Or.inr (Or.inl ⟨rfl, rfl⟩)⟩, hw, hv⟩
  | @view t d o l P H h he =>
    intro Q ht hq
    obtain ⟨dep, hd, c, es, _, hla, hlen, hw⟩ := h
    -- AGORA-980: a view of a static literal's text needs no dependency
    rcases hla.inMem.dataAtM_or rfl with hdm | ⟨rfl, k, bl, hk, hks, hs⟩
    · refine .view ⟨_, hq, c, es, (by intro h; cases h),
        Or.inl ⟨_, Or.inr (Or.inr (Or.inl ⟨T, d, o, l, hy, ht, hdm⟩)), Or.inr (Or.inl ⟨rfl, rfl⟩)⟩,
        hlen, hw⟩ (fun hv => ?_)
      -- (AGORA-1408: the buffer a slice of view-holding elements views,
      -- reached through `y`'s view as the view itself is)
      obtain ⟨dep', hd', c', es', hla', hwn, hvs⟩ := he hv
      rcases hla'.inMem.dataAtM_or rfl with hdm' | ⟨hti, _⟩
      · exact ⟨_, hq, c', es',
          Or.inl ⟨_, Or.inr (Or.inr (Or.inl ⟨T, d, o, l, hy, ht, hdm'⟩)), Or.inr (Or.inl ⟨rfl, rfl⟩)⟩, hwn, hvs⟩
      · subst hti; simp [Ty.holdsView] at hv
    · exact .sview ⟨rfl, k, bl, c, es, hk, hks, hs, hlen, hw⟩
  | sview h => intro _ _ _; exact .sview h
  | pair _ _ ihx ihy =>
    intro Q ht hq
    exact .pair (ihx (Top.trans (Top.fst (Top.refl _)) ht) (List.mem_append_left _ hq))
      (ihy (Top.trans (Top.snd (Top.refl _)) ht) (List.mem_append_left _ hq))
  | inl _ ih =>
    intro Q ht hq
    exact .inl (ih (Top.trans (Top.inl (Top.refl _)) ht) (List.mem_append_left _ hq))
  | inr _ ih =>
    intro Q ht hq
    exact .inr (ih (Top.trans (Top.inr (Top.refl _)) ht) (List.mem_append_left _ hq))
  | pkg _ hfq ih =>
    intro Q ht hq
    exact .pkg (ih (Top.trans (Top.pkg (Top.refl _)) ht) (List.mem_append_left _ hq)) hfq
  | dtor _ ih => intro Q ht hq; exact .dtor (ih ht hq)
  | mus _ ih => mu_ih; intro Q ht hq; exact .mus (ih ht hq)
  | mup _ ih => mu_ih; intro Q ht hq; exact .mup (ih ht hq)

/-- A3.1: a share at the top of a borrowed value lands through one of the
    value's dependencies. -/
theorem valOK_arc {m : Mem} {k : Nat} {q : Val} {τ : Ty} {w : Val} {P H : List Dep}
    (hok : ValOK m τ w P H) (ht : Top (.arc k q) w) : ∃ dep ∈ P ++ H, ArcLanded m dep (.arc k q) := by
  induction hok with
  | int => cases ht
  | href _ => cases ht
  | view _ => cases ht
  | sview _ => cases ht
  | arc _ _ _ hl =>
    cases ht
    obtain ⟨dep, hd, hla⟩ := hl
    exact ⟨dep, List.mem_append_left _ hd, hla⟩
  | rguard _ _ _ hl =>
    cases ht
    obtain ⟨dep, hd, hla⟩ := hl
    exact ⟨dep, List.mem_append_left _ hd, hla⟩
  | lk _ _ => cases ht
  | cell _ _ => cases ht
  | pair _ _ ihx ihy =>
    cases ht with
    | fst ht => obtain ⟨dep, hd, rest⟩ := ihx ht; exact ⟨dep, append_proj_sub hd, rest⟩
    | snd ht => obtain ⟨dep, hd, rest⟩ := ihy ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | inl _ ih =>
    cases ht with
    | inl ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | inr _ ih =>
    cases ht with
    | inr ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | pkg _ _ ih =>
    cases ht with
    | pkg ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_envDeps_sub hd, rest⟩
  | dtor _ ih => exact ih ht
  | mus _ ih => mu_ih; exact ih ht
  | mup _ ih => mu_ih; exact ih ht

/-- AGORA-1077: so does a lock share. -/
theorem valOK_lk {m : Mem} {k : Nat} {τ : Ty} {w : Val} {P H : List Dep}
    (hok : ValOK m τ w P H) (ht : Top (.lk k) w) : ∃ dep ∈ P ++ H, ArcLanded m dep (.lk k) := by
  induction hok with
  | int => cases ht
  | href _ => cases ht
  | view _ => cases ht
  | sview _ => cases ht
  | arc _ _ _ _ => cases ht
  | rguard _ _ _ _ => cases ht
  | lk _ hl =>
    cases ht
    obtain ⟨dep, hd, hla⟩ := hl
    exact ⟨dep, List.mem_append_left _ hd, hla⟩
  | cell _ _ => cases ht
  | pair _ _ ihx ihy =>
    cases ht with
    | fst ht => obtain ⟨dep, hd, rest⟩ := ihx ht; exact ⟨dep, append_proj_sub hd, rest⟩
    | snd ht => obtain ⟨dep, hd, rest⟩ := ihy ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | inl _ ih =>
    cases ht with
    | inl ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | inr _ ih =>
    cases ht with
    | inr ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | pkg _ _ ih =>
    cases ht with
    | pkg ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_envDeps_sub hd, rest⟩
  | dtor _ ih => exact ih ht
  | mus _ ih => mu_ih; exact ih ht
  | mup _ ih => mu_ih; exact ih ht

/-- ... so does any share (`Val.share`). -/
theorem valOK_share {m : Mem} {k : Nat} {q : Option Val} {τ : Ty} {w : Val} {P H : List Dep}
    (hok : ValOK m τ w P H) (ht : Top (Val.share k q) w) : ∃ dep ∈ P ++ H, ArcLanded m dep (Val.share k q) := by
  cases q with
  | some p => exact valOK_arc hok ht
  | none => exact valOK_lk hok ht

/-- A3.5's third cut: a cell share at the top of a borrowed value lands
    through one of the value's dependencies. -/
theorem valOK_cell {m : Mem} {k : Nat} {τ : Ty} {w : Val} {P H : List Dep}
    (hok : ValOK m τ w P H) (ht : Top (.cell k) w) : ∃ dep ∈ P ++ H, CellLanded m dep k := by
  induction hok with
  | int => cases ht
  | href _ => cases ht
  | view _ => cases ht
  | sview _ => cases ht
  | arc _ _ _ _ => cases ht
  | rguard _ _ _ _ => cases ht
  | lk _ _ => cases ht
  | cell _ hl =>
    cases ht
    obtain ⟨dep, hd, hla⟩ := hl
    exact ⟨dep, List.mem_append_left _ hd, hla⟩
  | pair _ _ ihx ihy =>
    cases ht with
    | fst ht => obtain ⟨dep, hd, rest⟩ := ihx ht; exact ⟨dep, append_proj_sub hd, rest⟩
    | snd ht => obtain ⟨dep, hd, rest⟩ := ihy ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | inl _ ih =>
    cases ht with
    | inl ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | inr _ ih =>
    cases ht with
    | inr ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_proj_sub hd, rest⟩
  | pkg _ _ ih =>
    cases ht with
    | pkg ht => obtain ⟨dep, hd, rest⟩ := ih ht; exact ⟨dep, append_envDeps_sub hd, rest⟩
  | dtor _ ih => exact ih ht
  | mus _ ih => mu_ih; exact ih ht
  | mup _ ih => mu_ih; exact ih ht

/-- What a borrowed slot reaches, it reaches through the dependencies of the
    value it holds (a node; a share it holds lands as a share does,
    `bor_arcLanded`; A3.5's third cut: a cell share, `valOK_cell`). -/
theorem bor_lands {m : Mem} (hh : HeapOK m) {p : Var} {τ : Ty} {w : Val} {P H : List Dep}
    (hp : m.st p = some ⟨false, some w⟩) (hok : ValOK m τ w P H) {n0 : Val}
    (hr : RootNode m p n0) (hn0 : ∀ k q, n0 ≠ Val.share k q) : ∃ d' ∈ P ++ H, Landed m d' n0 := by
  rcases hr with ⟨T, h, _⟩ | ⟨v, c, hc, ht, hn⟩ | ⟨v, d, o, l, hc, ht, hn⟩ | ⟨v, k, q, hc, ht, rfl⟩ |
    ⟨v, k, hc, ht, rfl⟩
  · rw [hp] at h; cases h
  · rw [hp] at hc; cases hc
    exact valOK_href hh hn hok ht
  · rw [hp] at hc; cases hc
    obtain ⟨dep, hd, _, hla⟩ := valOK_view hh hn hok ht
    exact ⟨dep, hd, hla⟩
  · exact absurd rfl (hn0 k q)
  · rw [hp] at hc; cases hc
    obtain ⟨dep, hd, hla⟩ := valOK_cell hok ht
    exact ⟨dep, hd, hla.landed⟩

/-- AGORA-937 (3d): a borrowed `Vec` reaches its node through what it
    depends on, its path, not through what it holds: its handle lands through
    `P` (`ValOK.href`). What its elements view (`H`) locates no node of it. -/
theorem bor_lands_vec {m : Mem} (hh : HeapOK m) {p : Var} {t : Ty} {w : Val} {P H : List Dep}
    (hp : m.st p = some ⟨false, some w⟩) (hok : ValOK m (.vec t) w P H) {n0 : Val}
    (hr : RootNode m p n0) : ∃ d' ∈ P, Landed m d' n0 := by
  cases hok with
  | href h =>
    obtain ⟨dep, hd, d, es, hla, _⟩ := h
    rcases hr with ⟨T, h1, _⟩ | ⟨v, c, hc, ht, hn⟩ | ⟨v, d', o, l, hc, ht, _⟩ | ⟨v, k, q, hc, ht, _⟩ |
      ⟨v, k, hc, ht, _⟩
    · rw [hp] at h1; cases h1
    · rw [hp] at hc; cases hc; cases ht
      have := nodeAt_unique hh hn (hla.inMem.nodeAt rfl)
      subst this
      exact ⟨dep, hd, hla⟩
    · rw [hp] at hc; cases hc; cases ht
    · rw [hp] at hc; cases hc; cases q <;> cases ht
    · rw [hp] at hc; cases hc; cases ht

/-- A3.1: whatever a borrowed slot reaches, a node or a share at its top, it
    reaches through a dependency of the value it holds, whose root reaches
    memory. -/
theorem bor_arcLanded {m : Mem} (hh : HeapOK m) {p : Var} {τ : Ty} {w : Val} {P H : List Dep}
    (hp : m.st p = some ⟨false, some w⟩) (hok : ValOK m τ w P H) {n0 : Val}
    (hr : RootNode m p n0) : ∃ d' ∈ P ++ H, ArcLanded m d' n0 := by
  by_cases hn0 : ∃ k q, n0 = Val.share k q
  · obtain ⟨k, q, rfl⟩ := hn0
    rcases hr with ⟨T, h, _⟩ | ⟨v, c, hc, ht, hn⟩ | ⟨v, d, o, l, hc, ht, hn⟩ | ⟨v, k', q', hc, ht, he⟩ |
      ⟨v, k', hc, ht, he⟩
    · rw [hp] at h; cases h
    · obtain ⟨_, _, _, h⟩ := hn.eq; cases q <;> cases h
    · obtain ⟨_, _, _, h⟩ := hn.eq; cases q <;> cases h
    · rw [hp] at hc; cases hc; obtain ⟨rfl, rfl⟩ := Val.share_inj he
      exact valOK_share hok ht
    · cases q <;> cases he
  · obtain ⟨d', hd', hla⟩ := bor_lands hh hp hok hr (fun k q h => hn0 ⟨k, q, h⟩)
    exact ⟨d', hd', hla.arc⟩

/-- What a dependency reaches in memory is reached through one of the
    three kinds that reach memory. -/
theorem lands_bound {k : Kind} {n n0 : Val} (h : Lands k n n0) : k.bound = .none := by
  rcases h with ⟨rfl, _⟩ | ⟨rfl, _⟩ | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> rfl

/-- ... so what lands through a dependency lands through one of no bound. -/
theorem lands_bound' {m : Mem} {dep : Dep} {n : Val} (h : Landed m dep n) : dep.kind.bound = .none := by
  rcases h with ⟨_, _, hl⟩ | ⟨hk, _⟩
  · exact lands_bound hl
  · rcases Kind.viaPay_cases hk with hk | hk <;> rw [hk] <;> rfl

/-- AGORA-937 (3d, route U): what a borrowed slot's top lands through is no
    held anchor (`HeldAnch`): a `Vec` lands through its path
    (`bor_lands_vec`), and only a `Vec` has held anchors. -/
theorem bor_lands_anch {m : Mem} (hh : HeapOK m) {p : Var} {E : Entry} {w : Val}
    (hp : m.st p = some ⟨false, some w⟩) (hok : ValOK m E.ty w E.path E.held) {n0 : Val}
    (hr : RootNode m p n0) (hn0 : ∀ k q, n0 ≠ Val.share k q) :
    ∃ d' ∈ E.path ++ E.held, Landed m d' n0 ∧ ¬ HeldAnch E d' := by
  by_cases hvt : ∃ t, E.ty = .vec t
  · obtain ⟨t, ht⟩ := hvt
    rw [ht] at hok
    obtain ⟨dep, hd, hla⟩ := bor_lands_vec hh hp hok hr
    exact ⟨dep, List.mem_append_left _ hd, hla, fun ⟨hnp, _⟩ => hnp hd⟩
  · obtain ⟨dep, hd, hla⟩ := bor_lands hh hp hok hr hn0
    exact ⟨dep, hd, hla, fun ⟨_, _, hv, _⟩ => hvt hv⟩

/-- Every borrowed parameter reaches memory inside a frozen owner's tree. -/

theorem rootb_anchor {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F) :
    ∀ p E n, Γ p = some E → E.mode = .rootb → RootNode m p n → (∀ k q, n ≠ Val.share k q) →
      (∃ o T, o ∈ F ∧ OwnedAt m o T ∧ Sub n T) ∨ ∃ k bl, m.blk k = some bl ∧ Sub n bl.rd := by
  intro p
  induction p using Nat.strongRecOn with
  | _ p ih =>
  intro E n hp hm hrn hnn
  have hlive := hi.rootbLive p E hp hm
  obtain ⟨sl, hsl, _, hso0, _, hbor⟩ := hi.slotS p E hp (hi.noDyn p E hp)
  have hos : E.mode.ownSlot = false := by rw [hm]; rfl
  have hso : sl.own = E.mode.ownSlot := hso0
  obtain ⟨v, hv, hok⟩ := hbor hos hlive
  have hsl' : sl = ⟨false, some v⟩ := by
    obtain ⟨own, val⟩ := sl
    simp only at hv hso; subst hv; rw [hso, hos]
  rw [hsl'] at hsl
  obtain ⟨dep, hd, hla, hna⟩ := bor_lands_anch hi.heap hsl hok hrn hnn
  rcases hla with ⟨n0, hr, hl⟩ | ⟨_, _, k, bl, hk, hs, _⟩
  case inr => exact Or.inr ⟨k, bl, hk, hs⟩
  have hdv : dep.root ∈ roots E.vdeps := by
    simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_map]
    exact ⟨dep, hd, rfl⟩
  have hF : dep.root ∈ F := by
    refine (hanch p E hp hm dep ?_ (lands_bound hl)).resolve_right hna
    simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte]
    exact hd
  have hnint : E.ty ≠ .int := by
    intro h; rw [h] at hok; obtain ⟨k, rfl⟩ := hok
    rcases hrn with ⟨_, h1, _⟩ | ⟨_, c, h1, ht, _⟩ | ⟨_, d, o, l, h1, ht, _⟩ | ⟨_, k, q, h1, ht, _⟩ |
      ⟨_, k, h1, ht, _⟩ <;> rw [hsl] at h1 <;> cases h1 <;> (try cases q) <;> cases ht
  have hnn0 : ∀ k q, n0 ≠ Val.share k q := fun k q h => hnn k q (lands_share (h ▸ hl))
  obtain ⟨Er, hEr, hroot⟩ := hi.wf p E hp hlive (Or.inl hnint) dep.root hdv
  rcases hr.node with ⟨T, hown, ht⟩ | ⟨w, c, hc, ht, hn⟩ | ⟨w, d, o, l, hc, ht, hn⟩ | ⟨w, k, q, hc, ht, hn⟩ |
    ⟨w, k, hc, ht, hn⟩
  · exact Or.inl ⟨dep.root, T, hF, hown, hl.sub.trans ht.sub⟩
  all_goals
    have hlt := hi.rootbLt p E hp hm dep.root hdv
    obtain ⟨slr, hslr, _, hsor, _, _⟩ := hi.slotS dep.root Er hEr (hi.noDyn dep.root Er hEr)
    have hrb : Er.mode = .rootb := by
      rw [hc] at hslr; cases hslr
      cases hme : Er.mode with
      | own => rw [hme] at hsor; simp [Mode.ownSlot] at hsor
      | inout b => exact absurd hme (hi.noInout _ Er b hEr)
      | region => exact absurd hme (hi.noRegion _ Er hEr)
      | dyn => exact absurd hme (hi.noDyn _ Er hEr)
      | rootb => rfl
      | bor => rw [hme] at hroot; simp [Mode.isRoot] at hroot
  · rcases ih dep.root hlt Er n0 hEr hrb (Or.inr (Or.inl ⟨w, c, hc, ht, hn⟩)) hnn0 with
      ⟨o', T', hF', ho', hs'⟩ | ⟨k, bl, hk, hs'⟩
    · exact Or.inl ⟨o', T', hF', ho', hl.sub.trans hs'⟩
    · exact Or.inr ⟨k, bl, hk, hl.sub.trans hs'⟩
  · rcases ih dep.root hlt Er n0 hEr hrb (Or.inr (Or.inr (Or.inl ⟨w, d, o, l, hc, ht, hn⟩))) hnn0 with
      ⟨o', T', hF', ho', hs'⟩ | ⟨k, bl, hk, hs'⟩
    · exact Or.inl ⟨o', T', hF', ho', hl.sub.trans hs'⟩
    · exact Or.inr ⟨k, bl, hk, hl.sub.trans hs'⟩
  · exact absurd hn (hnn0 k q)
  · rcases ih dep.root hlt Er n0 hEr hrb (Or.inr (Or.inr (Or.inr (Or.inr ⟨w, k, hc, ht, hn⟩))))
        hnn0 with
      ⟨o', T', hF', ho', hs'⟩ | ⟨k, bl, hk, hs'⟩
    · exact Or.inl ⟨o', T', hF', ho', hl.sub.trans hs'⟩
    · exact Or.inr ⟨k, bl, hk, hl.sub.trans hs'⟩

/-- A root whose slot is unchanged, at a point where every slot that changes
    is outside the frozen owners, reaches the same memory. -/
theorem rootKeep_frame {m m' : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    (hF : ∀ o ∈ F, m'.st o = m.st o) {r : Var} {Er : Entry} (hr : Γ r = some Er)
    (hroot : Er.mode.isRoot = true) (hsame : m'.st r = m.st r)
    (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) : RootKeep m m' r := by
  refine RootKeep.of_slot hsame fun n hn => ?_
  rcases hn with ⟨T, hown, ht⟩ | ⟨w, c, hc, ht, hnode⟩ | ⟨w, d, o, l, hc, ht, hdata⟩ | ⟨w, k, q, hc, ht, hn⟩ |
    ⟨w, k, hc, ht, hn⟩
  · exact Or.inl ⟨T, by rw [hsame]; exact hown, ht⟩
  rotate_left 2
  · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨w, k, q, by rw [hsame]; exact hc, ht, hn⟩)))
  · exact Or.inr (Or.inr (Or.inr (Or.inr ⟨w, k, by rw [hsame]; exact hc, ht, hn⟩)))
  all_goals
    obtain ⟨sl, hsl, _, hso, _, _⟩ := hi.slotS r Er hr (hi.noDyn r Er hr)
    have hrb : Er.mode = .rootb := by
      rw [hc] at hsl; cases hsl
      cases hme : Er.mode with
      | own => rw [hme] at hso; simp [Mode.ownSlot] at hso
      | inout b => exact absurd hme (hi.noInout _ Er b hr)
      | region => exact absurd hme (hi.noRegion _ Er hr)
      | dyn => exact absurd hme (hi.noDyn _ Er hr)
      | rootb => rfl
      | bor => rw [hme] at hroot; simp [Mode.isRoot] at hroot
  · obtain ⟨ty, d, es, hneq⟩ := hnode.eq
    refine Or.inr (Or.inl ⟨w, c, by rw [hsame]; exact hc, ht, ?_⟩)
    rcases rootb_anchor hi hanch r Er n hr hrb (Or.inr (Or.inl ⟨w, c, hc, ht, hnode⟩))
        (by rw [hneq]; intro _ q h; cases q <;> cases h) with
      ⟨o', T, hoF, hoT, hsT⟩ | ⟨k, bl, hk, hs⟩
    · exact nodeAt_of_owned (by unfold OwnedAt; rw [hF o' hoF]; exact hoT) hsT hneq
    · exact (InMem.grow_pay hb hk hs).nodeAt hneq
  · obtain ⟨ty, c, es, hneq⟩ := hdata.eq
    refine Or.inr (Or.inr (Or.inl ⟨w, d, o, l, by rw [hsame]; exact hc, ht, ?_⟩))
    rcases rootb_anchor hi hanch r Er n hr hrb (Or.inr (Or.inr (Or.inl ⟨w, d, o, l, hc, ht, hdata⟩)))
        (by rw [hneq]; intro _ q h; cases q <;> cases h) with
      ⟨o', T, hoF, hoT, hsT⟩ | ⟨k, bl, hk, hs⟩
    · exact .inl ⟨o', T, by rw [hF o' hoF]; exact hoT, hsT, _, _, _, hneq⟩
    · -- AGORA-980: not a static literal's block, which holds no node of memory
      obtain ⟨bl', hk', hkp⟩ := hb k bl hk
      refine .inr ⟨k, bl', hk', by rw [hkp.rd]; exact hs, _, _, _, hneq, ?_⟩
      rw [hkp.2.1]
      exact DataAtM.kind_of hi.heap hdata hk hs hneq

/-- AGORA-937 (3d, route F): `rootb_anchor`, the owner not `x`, where no
    borrowed parameter reaches `x`'s memory by its path, nor, but for a
    `Vec`, by what it holds: a `Vec` lands through its path
    (`bor_lands_vec`). -/
theorem rootb_anchor_ne {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F) {x : Var}
    (hxr : ∀ p E, Γ p = some E → E.mode = .rootb →
      (∀ d ∈ E.path, d.root = x → d.kind.bound ≠ .none) ∧
      ((∀ t, E.ty ≠ .vec t) → ∀ d ∈ E.held, d.root = x → d.kind.bound ≠ .none)) :
    ∀ p E n, Γ p = some E → E.mode = .rootb → RootNode m p n → (∀ k q, n ≠ Val.share k q) →
      (∃ o T, o ∈ F ∧ o ≠ x ∧ OwnedAt m o T ∧ Sub n T) ∨ ∃ k bl, m.blk k = some bl ∧ Sub n bl.rd := by
  intro p
  induction p using Nat.strongRecOn with
  | _ p ih =>
  intro E n hp hm hrn hnn
  have hlive := hi.rootbLive p E hp hm
  obtain ⟨sl, hsl, _, hso0, _, hbor⟩ := hi.slotS p E hp (hi.noDyn p E hp)
  have hos : E.mode.ownSlot = false := by rw [hm]; rfl
  have hso : sl.own = E.mode.ownSlot := hso0
  obtain ⟨v, hv, hok⟩ := hbor hos hlive
  have hsl' : sl = ⟨false, some v⟩ := by
    obtain ⟨own, val⟩ := sl
    simp only at hv hso; subst hv; rw [hso, hos]
  rw [hsl'] at hsl
  obtain ⟨dep, hd, hla, hdx, hna⟩ : ∃ dep ∈ E.path ++ E.held, Landed m dep n ∧ dep.root ≠ x ∧
      ¬ HeldAnch E dep := by
    by_cases hvt : ∃ t, E.ty = .vec t
    · obtain ⟨t, ht⟩ := hvt
      rw [ht] at hok
      obtain ⟨dep, hd, hla⟩ := bor_lands_vec hi.heap hsl hok hrn
      exact ⟨dep, List.mem_append_left _ hd, hla, fun h => (hxr p E hp hm).1 dep hd h (lands_bound' hla),
        fun ⟨hnp, _⟩ => hnp hd⟩
    · obtain ⟨dep, hd, hla⟩ := bor_lands hi.heap hsl hok hrn hnn
      refine ⟨dep, hd, hla, fun h => ?_, fun ⟨_, _, hv, _⟩ => hvt hv⟩
      rcases List.mem_append.mp hd with hd | hd
      · exact (hxr p E hp hm).1 dep hd h (lands_bound' hla)
      · exact (hxr p E hp hm).2 (fun t ht => hvt ⟨t, ht⟩) dep hd h (lands_bound' hla)
  rcases hla with ⟨n0, hr, hl⟩ | ⟨_, _, k, bl, hk, hs, _⟩
  case inr => exact Or.inr ⟨k, bl, hk, hs⟩
  have hdv : dep.root ∈ roots E.vdeps := by
    simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_map]
    exact ⟨dep, hd, rfl⟩
  have hF : dep.root ∈ F := by
    refine (hanch p E hp hm dep ?_ (lands_bound hl)).resolve_right hna
    simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte]
    exact hd
  have hnint : E.ty ≠ .int := by
    intro h; rw [h] at hok; obtain ⟨k, rfl⟩ := hok
    rcases hrn with ⟨_, h1, _⟩ | ⟨_, c, h1, ht, _⟩ | ⟨_, d, o, l, h1, ht, _⟩ | ⟨_, k, q, h1, ht, _⟩ |
      ⟨_, k, h1, ht, _⟩ <;> rw [hsl] at h1 <;> cases h1 <;> (try cases q) <;> cases ht
  have hnn0 : ∀ k q, n0 ≠ Val.share k q := fun k q h => hnn k q (lands_share (h ▸ hl))
  obtain ⟨Er, hEr, hroot⟩ := hi.wf p E hp hlive (Or.inl hnint) dep.root hdv
  rcases hr.node with ⟨T, hown, ht⟩ | ⟨w, c, hc, ht, hn⟩ | ⟨w, d, o, l, hc, ht, hn⟩ | ⟨w, k, q, hc, ht, hn⟩ |
    ⟨w, k, hc, ht, hn⟩
  · exact Or.inl ⟨dep.root, T, hF, hdx, hown, hl.sub.trans ht.sub⟩
  all_goals
    have hlt := hi.rootbLt p E hp hm dep.root hdv
    obtain ⟨slr, hslr, _, hsor, _, _⟩ := hi.slotS dep.root Er hEr (hi.noDyn dep.root Er hEr)
    have hrb : Er.mode = .rootb := by
      rw [hc] at hslr; cases hslr
      cases hme : Er.mode with
      | own => rw [hme] at hsor; simp [Mode.ownSlot] at hsor
      | inout b => exact absurd hme (hi.noInout _ Er b hEr)
      | region => exact absurd hme (hi.noRegion _ Er hEr)
      | dyn => exact absurd hme (hi.noDyn _ Er hEr)
      | rootb => rfl
      | bor => rw [hme] at hroot; simp [Mode.isRoot] at hroot
  · rcases ih dep.root hlt Er n0 hEr hrb (Or.inr (Or.inl ⟨w, c, hc, ht, hn⟩)) hnn0 with
      ⟨o', T', hF', hx', ho', hs'⟩ | ⟨k, bl, hk, hs'⟩
    · exact Or.inl ⟨o', T', hF', hx', ho', hl.sub.trans hs'⟩
    · exact Or.inr ⟨k, bl, hk, hl.sub.trans hs'⟩
  · rcases ih dep.root hlt Er n0 hEr hrb (Or.inr (Or.inr (Or.inl ⟨w, d, o, l, hc, ht, hn⟩))) hnn0 with
      ⟨o', T', hF', hx', ho', hs'⟩ | ⟨k, bl, hk, hs'⟩
    · exact Or.inl ⟨o', T', hF', hx', ho', hl.sub.trans hs'⟩
    · exact Or.inr ⟨k, bl, hk, hl.sub.trans hs'⟩
  · exact absurd hn (hnn0 k q)
  · rcases ih dep.root hlt Er n0 hEr hrb (Or.inr (Or.inr (Or.inr (Or.inr ⟨w, k, hc, ht, hn⟩))))
        hnn0 with
      ⟨o', T', hF', hx', ho', hs'⟩ | ⟨k, bl, hk, hs'⟩
    · exact Or.inl ⟨o', T', hF', hx', ho', hl.sub.trans hs'⟩
    · exact Or.inr ⟨k, bl, hk, hl.sub.trans hs'⟩

/-- AGORA-937 (3d, route F): `rootKeep_frame` where a frozen owner `x`
    changes, which no borrowed parameter's memory lies in (`rootb_anchor_ne`). -/
theorem rootKeep_frame_ne {m m' : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F) {x : Var}
    (hxr : ∀ p E, Γ p = some E → E.mode = .rootb →
      (∀ d ∈ E.path, d.root = x → d.kind.bound ≠ .none) ∧
      ((∀ t, E.ty ≠ .vec t) → ∀ d ∈ E.held, d.root = x → d.kind.bound ≠ .none))
    (hF : ∀ o ∈ F, o ≠ x → m'.st o = m.st o) {r : Var} {Er : Entry} (hr : Γ r = some Er)
    (hroot : Er.mode.isRoot = true) (hsame : m'.st r = m.st r)
    (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) : RootKeep m m' r := by
  refine RootKeep.of_slot hsame fun n hn => ?_
  rcases hn with ⟨T, hown, ht⟩ | ⟨w, c, hc, ht, hnode⟩ | ⟨w, d, o, l, hc, ht, hdata⟩ | ⟨w, k, q, hc, ht, hn⟩ |
    ⟨w, k, hc, ht, hn⟩
  · exact Or.inl ⟨T, by rw [hsame]; exact hown, ht⟩
  rotate_left 2
  · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨w, k, q, by rw [hsame]; exact hc, ht, hn⟩)))
  · exact Or.inr (Or.inr (Or.inr (Or.inr ⟨w, k, by rw [hsame]; exact hc, ht, hn⟩)))
  all_goals
    obtain ⟨sl, hsl, _, hso, _, _⟩ := hi.slotS r Er hr (hi.noDyn r Er hr)
    have hrb : Er.mode = .rootb := by
      rw [hc] at hsl; cases hsl
      cases hme : Er.mode with
      | own => rw [hme] at hso; simp [Mode.ownSlot] at hso
      | inout b => exact absurd hme (hi.noInout _ Er b hr)
      | region => exact absurd hme (hi.noRegion _ Er hr)
      | dyn => exact absurd hme (hi.noDyn _ Er hr)
      | rootb => rfl
      | bor => rw [hme] at hroot; simp [Mode.isRoot] at hroot
  · obtain ⟨ty, d, es, hneq⟩ := hnode.eq
    refine Or.inr (Or.inl ⟨w, c, by rw [hsame]; exact hc, ht, ?_⟩)
    rcases rootb_anchor_ne hi hanch hxr r Er n hr hrb (Or.inr (Or.inl ⟨w, c, hc, ht, hnode⟩))
        (by rw [hneq]; intro _ q h; cases q <;> cases h) with
      ⟨o', T, hoF, hox, hoT, hsT⟩ | ⟨k, bl, hk, hs⟩
    · exact nodeAt_of_owned (by unfold OwnedAt; rw [hF o' hoF hox]; exact hoT) hsT hneq
    · exact (InMem.grow_pay hb hk hs).nodeAt hneq
  · obtain ⟨ty, c, es, hneq⟩ := hdata.eq
    refine Or.inr (Or.inr (Or.inl ⟨w, d, o, l, by rw [hsame]; exact hc, ht, ?_⟩))
    rcases rootb_anchor_ne hi hanch hxr r Er n hr hrb (Or.inr (Or.inr (Or.inl ⟨w, d, o, l, hc, ht, hdata⟩)))
        (by rw [hneq]; intro _ q h; cases q <;> cases h) with
      ⟨o', T, hoF, hox, hoT, hsT⟩ | ⟨k, bl, hk, hs⟩
    · exact .inl ⟨o', T, by rw [hF o' hoF hox]; exact hoT, hsT, _, _, _, hneq⟩
    · -- AGORA-980: not a static literal's block, which holds no node of memory
      obtain ⟨bl', hk', hkp⟩ := hb k bl hk
      refine .inr ⟨k, bl', hk', by rw [hkp.rd]; exact hs, _, _, _, hneq, ?_⟩
      rw [hkp.2.1]
      exact DataAtM.kind_of hi.heap hdata hk hs hneq

/-- `rootb_anchor` for the borrowed parameters outside the bindings `sp`. -/
theorem rootb_anchor_sp {m : Mem} {Γ : Ctx} {F sp : List Var} (hi : MInv m Γ)
    (hanch : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ sp → AnchoredH E F)
    (hpin : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ sp → ∀ r ∈ roots E.vdeps, r ∉ sp) :
    ∀ p E n, Γ p = some E → E.mode = .rootb → p ∉ sp → RootNode m p n → (∀ k q, n ≠ Val.share k q) →
      (∃ o T, o ∈ F ∧ OwnedAt m o T ∧ Sub n T) ∨ ∃ k bl, m.blk k = some bl ∧ Sub n bl.rd := by
  intro p
  induction p using Nat.strongRecOn with
  | _ p ih =>
  intro E n hp hm hps hrn hnn
  have hlive := hi.rootbLive p E hp hm
  obtain ⟨sl, hsl, _, hso0, _, hbor⟩ := hi.slotS p E hp (hi.noDyn p E hp)
  have hos : E.mode.ownSlot = false := by rw [hm]; rfl
  have hso : sl.own = E.mode.ownSlot := hso0
  obtain ⟨v, hv, hok⟩ := hbor hos hlive
  have hsl' : sl = ⟨false, some v⟩ := by
    obtain ⟨own, val⟩ := sl
    simp only at hv hso; subst hv; rw [hso, hos]
  rw [hsl'] at hsl
  obtain ⟨dep, hd, hla, hna⟩ := bor_lands_anch hi.heap hsl hok hrn hnn
  rcases hla with ⟨n0, hr, hl⟩ | ⟨_, _, k, bl, hk, hs, _⟩
  case inr => exact Or.inr ⟨k, bl, hk, hs⟩
  have hdv : dep.root ∈ roots E.vdeps := by
    simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_map]
    exact ⟨dep, hd, rfl⟩
  have hF : dep.root ∈ F := by
    refine (hanch p E hp hm hps dep ?_ (lands_bound hl)).resolve_right hna
    simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte]
    exact hd
  have hnint : E.ty ≠ .int := by
    intro h; rw [h] at hok; obtain ⟨k, rfl⟩ := hok
    rcases hrn with ⟨_, h1, _⟩ | ⟨_, c, h1, ht, _⟩ | ⟨_, d, o, l, h1, ht, _⟩ | ⟨_, k, q, h1, ht, _⟩ |
      ⟨_, k, h1, ht, _⟩ <;> rw [hsl] at h1 <;> cases h1 <;> (try cases q) <;> cases ht
  have hnn0 : ∀ k q, n0 ≠ Val.share k q := fun k q h => hnn k q (lands_share (h ▸ hl))
  obtain ⟨Er, hEr, hroot⟩ := hi.wf p E hp hlive (Or.inl hnint) dep.root hdv
  rcases hr.node with ⟨T, hown, ht⟩ | ⟨w, c, hc, ht, hn⟩ | ⟨w, d, o, l, hc, ht, hn⟩ | ⟨w, k, q, hc, ht, hn⟩ |
    ⟨w, k, hc, ht, hn⟩
  · exact Or.inl ⟨dep.root, T, hF, hown, hl.sub.trans ht.sub⟩
  all_goals
    have hlt := hi.rootbLt p E hp hm dep.root hdv
    obtain ⟨slr, hslr, _, hsor, _, _⟩ := hi.slotS dep.root Er hEr (hi.noDyn dep.root Er hEr)
    have hrb : Er.mode = .rootb := by
      rw [hc] at hslr; cases hslr
      cases hme : Er.mode with
      | own => rw [hme] at hsor; simp [Mode.ownSlot] at hsor
      | inout b => exact absurd hme (hi.noInout _ Er b hEr)
      | region => exact absurd hme (hi.noRegion _ Er hEr)
      | dyn => exact absurd hme (hi.noDyn _ Er hEr)
      | rootb => rfl
      | bor => rw [hme] at hroot; simp [Mode.isRoot] at hroot
  · rcases ih dep.root hlt Er n0 hEr hrb (hpin p E hp hm hps dep.root hdv) (Or.inr (Or.inl ⟨w, c, hc, ht, hn⟩))
        hnn0 with
      ⟨o', T', hF', ho', hs'⟩ | ⟨k, bl, hk, hs'⟩
    · exact Or.inl ⟨o', T', hF', ho', hl.sub.trans hs'⟩
    · exact Or.inr ⟨k, bl, hk, hl.sub.trans hs'⟩
  · rcases ih dep.root hlt Er n0 hEr hrb (hpin p E hp hm hps dep.root hdv) (Or.inr (Or.inr (Or.inl ⟨w, d, o, l, hc, ht, hn⟩)))
        hnn0 with
      ⟨o', T', hF', ho', hs'⟩ | ⟨k, bl, hk, hs'⟩
    · exact Or.inl ⟨o', T', hF', ho', hl.sub.trans hs'⟩
    · exact Or.inr ⟨k, bl, hk, hl.sub.trans hs'⟩
  · exact absurd hn (hnn0 k q)
  · rcases ih dep.root hlt Er n0 hEr hrb (hpin p E hp hm hps dep.root hdv)
        (Or.inr (Or.inr (Or.inr (Or.inr ⟨w, k, hc, ht, hn⟩)))) hnn0 with
      ⟨o', T', hF', ho', hs'⟩ | ⟨k, bl, hk, hs'⟩
    · exact Or.inl ⟨o', T', hF', ho', hl.sub.trans hs'⟩
    · exact Or.inr ⟨k, bl, hk, hl.sub.trans hs'⟩

/-- `rootKeep_frame` where only the borrowed parameters outside the bindings
    `sp` are anchored in `F`, and none of them depends on those bindings: what
    a panic leaves while it unwinds the scopes `sp`. -/
theorem rootKeep_frame_sp {m m' : Mem} {Γ : Ctx} {F sp : List Var} (hi : MInv m Γ)
    (hanch : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ sp → AnchoredH E F)
    (hpin : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ sp → ∀ r ∈ roots E.vdeps, r ∉ sp)
    (hF : ∀ o ∈ F, m'.st o = m.st o) {r : Var} {Er : Entry} (hr : Γ r = some Er) (hrs : r ∉ sp)
    (hroot : Er.mode.isRoot = true) (hsame : m'.st r = m.st r)
    (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) : RootKeep m m' r := by
  refine RootKeep.of_slot hsame fun n hn => ?_
  rcases hn with ⟨T, hown, ht⟩ | ⟨w, c, hc, ht, hnode⟩ | ⟨w, d, o, l, hc, ht, hdata⟩ | ⟨w, k, q, hc, ht, hn⟩ |
    ⟨w, k, hc, ht, hn⟩
  · exact Or.inl ⟨T, by rw [hsame]; exact hown, ht⟩
  rotate_left 2
  · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨w, k, q, by rw [hsame]; exact hc, ht, hn⟩)))
  · exact Or.inr (Or.inr (Or.inr (Or.inr ⟨w, k, by rw [hsame]; exact hc, ht, hn⟩)))
  all_goals
    obtain ⟨sl, hsl, _, hso, _, _⟩ := hi.slotS r Er hr (hi.noDyn r Er hr)
    have hrb : Er.mode = .rootb := by
      rw [hc] at hsl; cases hsl
      cases hme : Er.mode with
      | own => rw [hme] at hso; simp [Mode.ownSlot] at hso
      | inout b => exact absurd hme (hi.noInout _ Er b hr)
      | region => exact absurd hme (hi.noRegion _ Er hr)
      | dyn => exact absurd hme (hi.noDyn _ Er hr)
      | rootb => rfl
      | bor => rw [hme] at hroot; simp [Mode.isRoot] at hroot
  · obtain ⟨ty, d, es, hneq⟩ := hnode.eq
    refine Or.inr (Or.inl ⟨w, c, by rw [hsame]; exact hc, ht, ?_⟩)
    rcases rootb_anchor_sp hi hanch hpin r Er n hr hrb hrs (Or.inr (Or.inl ⟨w, c, hc, ht, hnode⟩))
        (by rw [hneq]; intro _ q h; cases q <;> cases h) with
      ⟨o', T, hoF, hoT, hsT⟩ | ⟨k, bl, hk, hs⟩
    · exact nodeAt_of_owned (by unfold OwnedAt; rw [hF o' hoF]; exact hoT) hsT hneq
    · exact (InMem.grow_pay hb hk hs).nodeAt hneq
  · obtain ⟨ty, c, es, hneq⟩ := hdata.eq
    refine Or.inr (Or.inr (Or.inl ⟨w, d, o, l, by rw [hsame]; exact hc, ht, ?_⟩))
    rcases rootb_anchor_sp hi hanch hpin r Er n hr hrb hrs (Or.inr (Or.inr (Or.inl ⟨w, d, o, l, hc, ht, hdata⟩)))
        (by rw [hneq]; intro _ q h; cases q <;> cases h) with
      ⟨o', T, hoF, hoT, hsT⟩ | ⟨k, bl, hk, hs⟩
    · exact .inl ⟨o', T, by rw [hF o' hoF]; exact hoT, hsT, _, _, _, hneq⟩
    · -- AGORA-980: not a static literal's block, which holds no node of memory
      obtain ⟨bl', hk', hkp⟩ := hb k bl hk
      refine .inr ⟨k, bl', hk', by rw [hkp.rd]; exact hs, _, _, _, hneq, ?_⟩
      rw [hkp.2.1]
      exact DataAtM.kind_of hi.heap hdata hk hs hneq

/-! ### A root that grows or shrinks in place -/

/-- `x`'s tree went from `node t c d es` to `node t c d' es'`. -/
structure Evolve (m m' : Mem) (x : Var) (t : Ty) (c d d' : Nat) (es es' : List Val) : Prop where
  before : m.st x = some ⟨true, some (.node t c d es)⟩
  after  : m'.st x = some ⟨true, some (.node t c d' es')⟩
  wf     : WFv (.vec t) (.node t c d' es')
  blk    : m'.blk = m.blk

theorem rootNode_own {m : Mem} {x : Var} {T n : Val} (h : m.st x = some ⟨true, some T⟩)
    (hn : RootNode m x n) : Top n T := by
  rcases hn with ⟨_, h', ht⟩ | ⟨_, c, h', _⟩ | ⟨_, d, o, l, h', _⟩ | ⟨_, k, q, h', _⟩ | ⟨_, k, h', _⟩ <;>
    rw [h] at h' <;> cases h'
  exact ht

theorem rootNode_node {m : Mem} {x : Var} {t : Ty} {c d : Nat} {es : List Val} {n : Val}
    (h : m.st x = some ⟨true, some (.node t c d es)⟩) (hn : RootNode m x n) : n = .node t c d es :=
  (rootNode_own h hn).node

theorem namesL_nil {es : List Val} (h : ∀ e ∈ es, e.names = []) : namesL es = [] := by
  induction es with
  | nil => rfl
  | cons e es ih =>
    simp only [namesL, h e (List.mem_cons_self ..), ih fun x hx => h x (List.mem_cons_of_mem _ hx),
      List.append_nil]

/-- A value of a type that holds no closure holds nothing by name. -/
theorem WFv.names_nil_fn {τ : Ty} {v : Val} (h : WFv τ v) (ht : τ.hasFn = false) : v.names = [] := by
  induction h with
  | int => rfl
  | view => rfl
  | arc => rfl
  | rguard => rfl
  | lk => rfl
  | cell => rfl
  | node _ ih => exact namesL_nil fun e he => ih e he ht
  | pair _ _ iha ihb =>
    simp only [Ty.hasFn, Bool.or_eq_false_iff] at ht
    simp [Val.names, iha ht.1, ihb ht.2]
  | inl _ ih => simp only [Ty.hasFn, Bool.or_eq_false_iff] at ht; exact ih ht.1
  | inr _ ih => simp only [Ty.hasFn, Bool.or_eq_false_iff] at ht; exact ih ht.2
  | pkg _ hq ih =>
    -- A3.5b: a Send closure captures nothing by name, and its environment
    -- holds no closure that does
    obtain ⟨hf, hcs⟩ := hq.noFn ht
    simp [Val.names, hcs, ih hf]
  | dtor _ _ ih => exact ih ht
  | mus _ ih => mu_ih; exact ih ht
  | mup _ ih => mu_ih; exact ih ht

/-- A value of a type that holds no closure is valid through its
    dependencies on memory alone: it holds nothing by name, and its handles
    and views land through memory. -/
theorem ValOK.memDeps {m : Mem} {τ : Ty} {v : Val} {P H : List Dep} (h : ValOK m τ v P H)
    (hf : τ.hasFn = false) : ValOK m τ v (A2.memDeps P) (A2.memDeps H) := by
  have app : ∀ (P H : List Dep), A2.memDeps (P ++ H) = A2.memDeps P ++ A2.memDeps H := fun _ _ =>
    List.filter_append _ _
  induction h with
  | int => exact .int
  | arc h hw hv hl =>
    obtain ⟨dep, hd, hla⟩ := hl
    exact .arc h hw hv ⟨dep, List.mem_filter.mpr ⟨hd, by simp [hla.notName]⟩, hla⟩
  | rguard h hw hv hl =>
    obtain ⟨dep, hd, hla⟩ := hl
    exact .rguard h hw hv ⟨dep, List.mem_filter.mpr ⟨hd, by simp [hla.notName]⟩, hla⟩
  | sview h => exact .sview h
  | lk h hl =>
    obtain ⟨dep, hd, hla⟩ := hl
    exact .lk h ⟨dep, List.mem_filter.mpr ⟨hd, by simp [hla.notName]⟩, hla⟩
  | cell h hl =>
    obtain ⟨dep, hd, hla⟩ := hl
    exact .cell h ⟨dep, List.mem_filter.mpr ⟨hd, by simp [hla.notName]⟩, hla⟩
  | @href t c P H h =>
    obtain ⟨dep, hd, d, es, hla, hw', hv, hn, hsh⟩ := h
    have hkm : (!dep.kind.isName) = true := by simp [hla.notName]
    refine .href ⟨dep, List.mem_filter.mpr ⟨hd, hkm⟩, d, es, hla, hw', hv.memDeps, ?_, hsh⟩
    intro c' hc'
    rw [hw'.names_nil_fn hf] at hc'; cases hc'
  | view h he =>
    obtain ⟨dep, hd, c0, es0, hks, hla, hrest⟩ := h
    refine .view ⟨dep, List.mem_filter.mpr ⟨hd, by simp [hla.notName]⟩, c0, es0, hks, hla, hrest⟩ (fun hv => ?_)
    obtain ⟨dep', hd', c', es', hla', hwn, hvs⟩ := he hv
    exact ⟨dep', List.mem_filter.mpr ⟨hd', by simp [hla'.notName]⟩, c', es', hla', hwn, hvs.memDeps⟩
  | pair _ _ ihx ihy =>
    simp only [Ty.hasFn, Bool.or_eq_false_iff] at hf
    have hx := ihx hf.1; have hy := ihy hf.2
    rw [app, ← projHeld_memDeps] at hx hy; exact .pair hx hy
  | inl _ ih =>
    simp only [Ty.hasFn, Bool.or_eq_false_iff] at hf
    have hx := ih hf.1; rw [app, ← projHeld_memDeps] at hx; exact .inl hx
  | inr _ ih =>
    simp only [Ty.hasFn, Bool.or_eq_false_iff] at hf
    have hx := ih hf.2; rw [app, ← projHeld_memDeps] at hx; exact .inr hx
  | @pkg fs te ms q x cs P H _ hq ih =>
    -- A3.5b: a Send closure captures nothing by name
    obtain ⟨hf', hcs⟩ := hq.noFn hf
    subst hcs
    have hx := ih hf'
    rw [app, memDeps_envDeps] at hx
    exact .pkg (by rw [envDeps_memDeps]; exact hx) hq
  | dtor _ ih => exact .dtor (ih hf)
  | mus _ ih => mu_ih; exact .mus (ih hf)
  | mup _ ih => mu_ih; exact .mup (ih hf)

/-- A borrowed value of a type that holds no closure holds nothing by name. -/
theorem ValOK.names_nil_fn {m : Mem} {τ : Ty} {v : Val} {P H : List Dep} (h : ValOK m τ v P H)
    (hf : τ.hasFn = false) : v.names = [] := by
  induction h with
  | int => rfl
  | arc => rfl
  | rguard => rfl
  | lk => rfl
  | cell => rfl
  | href => rfl
  | view => rfl
  | sview => rfl
  | pair _ _ iha ihb =>
    simp only [Ty.hasFn, Bool.or_eq_false_iff] at hf
    simp [Val.names, iha hf.1, ihb hf.2]
  | inl _ ih => simp only [Ty.hasFn, Bool.or_eq_false_iff] at hf; exact ih hf.1
  | inr _ ih => simp only [Ty.hasFn, Bool.or_eq_false_iff] at hf; exact ih hf.2
  | pkg _ hq ih =>
    obtain ⟨hf', hcs⟩ := hq.noFn hf
    simp [Val.names, hcs, ih hf']
  | dtor _ ih => exact ih hf
  | mus _ ih => mu_ih; exact ih hf
  | mup _ ih => mu_ih; exact ih hf

/-- A value whose type holds no views holds no closure, so captures nothing
    by name. -/
theorem WFv.names_nil {τ : Ty} {v : Val} (h : WFv τ v) (ht : τ.holdsView = false) : v.names = [] := by
  induction h with
  | int => rfl
  | view => rfl
  | arc => rfl
  | rguard => rfl
  | lk => rfl
  | cell => rfl
  | node _ ih => exact namesL_nil fun e he => ih e he ht
  | pair _ _ iha ihb =>
    simp only [Ty.holdsView, Bool.or_eq_false_iff] at ht
    simp [Val.names, iha ht.1, ihb ht.2]
  | inl _ ih => simp only [Ty.holdsView, Bool.or_eq_false_iff] at ht; exact ih ht.1
  | inr _ ih => simp only [Ty.holdsView, Bool.or_eq_false_iff] at ht; exact ih ht.2
  | pkg _ hq ih =>
    obtain ⟨hv, _, hcs⟩ := hq.send ht
    simp [Val.names, hcs, ih hv]
  | dtor _ _ ih => exact ih ht
  | mus _ ih => mu_ih; exact ih ht
  | mup _ ih => mu_ih; exact ih ht

theorem no_names {t : Ty} {T : Val} (hw : WFv (.vec t) T) (ht : t.holdsView = false) (H : List Dep) :
    NamesIn T H := by
  intro c hc
  rw [hw.names_nil (by simpa [Ty.holdsView] using ht)] at hc; cases hc

@[simp] theorem ownHeld_false (t : Ty) (H : List Dep) : ownHeld false t H = H := by simp [ownHeld]

theorem ownHeld_sub (o : Bool) (t : Ty) (H : List Dep) : ownHeld o t H ⊆ H := by
  unfold ownHeld; split
  · intro d hd; cases hd
  · exact List.Subset.refl _

theorem ownHeld_mono {t t' : Ty} (h : t.holdsView = true → t'.holdsView = true) (H : List Dep) :
    ownHeld true t H ⊆ ownHeld true t' H := by
  unfold ownHeld
  cases h1 : t.holdsView <;> cases h2 : t'.holdsView <;> simp_all

theorem ownHeld_roots {o : Bool} {t : Ty} {H : List Dep} {r : Var} (h : r ∈ roots (ownHeld o t H)) :
    r ∈ roots H := List.map_subset _ (ownHeld_sub o t H) h

theorem ownHeld_views (o : Bool) {t : Ty} (h : t.holdsView = true) (H : List Dep) : ownHeld o t H = H := by
  simp [ownHeld, h]

/-- Only a type that holds views has a view inside its values. -/
theorem viewIn_holds {t : Ty} {T : Val} {s : Ty} {v : Val} (h : ViewIn t T s v) : t.holdsView = true :=
  h.holdsView

theorem ViewsOK.ownHeld {m : Mem} {t : Ty} {T : Val} {H : List Dep} (o : Bool) (h : ViewsOK m t T H) :
    ViewsOK m t T (ownHeld o t H) := by
  unfold A2.ownHeld; split
  · rename_i hc
    intro s v hv
    have := viewIn_holds hv
    simp_all
  · exact h

theorem NamesIn.ownHeld {t : Ty} {T : Val} {H : List Dep} (hw : WFv t T) (o : Bool) (h : NamesIn T H) :
    NamesIn T (A2.ownHeld o t H) := by
  unfold A2.ownHeld; split
  · rename_i hc
    simp only [Bool.and_eq_true, Bool.not_eq_eq_eq_not, Bool.not_true] at hc
    intro c hc'; rw [hw.names_nil hc.2] at hc'; cases hc'
  · exact h

/-- AGORA-374: a list whose every element keeps its index in `es'` (a
    prefix of it) has its elements in `es'`. -/
theorem pfx_mem {es es' : List Val} (h : ∀ (i : Nat) (e : Val), es[i]? = some e → es'[i]? = some e) :
    ∀ e ∈ es, e ∈ es' := by
  intro e he
  obtain ⟨i, hi⟩ := List.mem_iff_getElem?.mp he
  exact List.mem_iff_getElem?.mpr ⟨i, h i e hi⟩

/-- AGORA-1158: a share in a node is in one of its elements. -/
theorem ShareIn.node_mono {k : Nat} {t : Ty} {c d d' : Nat} {es es' : List Val} (hpre : ∀ e ∈ es, e ∈ es')
    (h : ShareIn k (.node t c d es)) : ShareIn k (.node t c d' es') := by
  rcases h with ⟨p, hp⟩ | hc
  · cases p <;> cases hp with
    | child he hs => exact Or.inl ⟨_, .child (hpre _ he) hs⟩
  · cases hc with
    | child he hs => exact Or.inr (.child (hpre _ he) hs)

/-- AGORA-1158: a vector that only grows keeps the shares its elements hold. -/
theorem Evolve.shReach {m m' : Mem} {x : Var} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hev : Evolve m m' x t c d d' es es') (hpre : ∀ e ∈ es, e ∈ es') {k : Nat} (h : ShReach m x k) :
    ShReach m' x k :=
  h.mono (fun n0 _ h0 hs => by
    have := rootNode_node hev.before h0; subst this
    exact .node (Or.inl ⟨_, hev.after, Top.refl _⟩) (hs.node_mono hpre)) (BlkLe.of_eq hev.blk)

/-- Growing (`vec_push`): what is below the root stays below it, and what
    is inside element `i` stays inside element `i` (AGORA-374). -/
theorem Evolve.grow_vkeep {m m' : Mem} {x : Var} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hev : Evolve m m' x t c d d' es es') (hpfx : ∀ (i : Nat) (e : Val), es[i]? = some e → es'[i]? = some e) {k : Kind}
    (hk : k ≠ .view) : VKeep m m' ⟨x, k⟩ := by
  have hpre := pfx_mem hpfx
  intro dd o l s ⟨c', es2, hks, hla, hl, hw⟩
  rcases hla with ⟨n0, hr, hkk⟩ | ⟨hsk, _, k0, bl, hk0, hs⟩
  · have := rootNode_node hev.before hr.node
    subst this
    rcases hkk with ⟨hv, _⟩ | ⟨hv, _⟩ | ⟨hki, hb⟩ | hb | ⟨hko, hb⟩ |
      ⟨pf, vf, _, hpf, hvf, _⟩
    rotate_right
    · exact (fieldAt_node hpf hvf).elim
    · exact absurd hv hks
    · exact absurd hv hk
    · obtain ⟨e, hc, hs⟩ := hb
      cases hc with
      | elem he =>
        exact ⟨c', es2, hks, Or.inl ⟨_, RootAt.own hev.after _,
          Or.inr (Or.inr (Or.inl ⟨hki, e, Child.elem (hpre e he), hs⟩))⟩, hl, hw⟩
    · obtain ⟨i, hki, ty, c0, d0, es0, e, heq, hei, hs⟩ := hb
      cases heq
      exact ⟨c', es2, hks, Or.inl ⟨_, RootAt.own hev.after _,
        Or.inr (Or.inr (Or.inr (Or.inl ⟨i, hki, _, _, _, _, e, rfl, hpfx i e hei, hs⟩)))⟩, hl, hw⟩
    · obtain ⟨e, hc, hs⟩ := hb
      cases hc with
      | elem he =>
        exact ⟨c', es2, hks, Or.inl ⟨_, RootAt.own hev.after _,
          Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hko, e, Child.elem (hpre e he), hs⟩))))⟩, hl, hw⟩
  · exact ⟨c', es2, hks, Or.inr ⟨hsk, RootMem.own hev.after, k0, bl, by rw [hev.blk]; exact hk0, hs.1,
      hev.shReach hpre hs.2⟩, hl, hw⟩

theorem Evolve.grow_hkeep {m m' : Mem} {x : Var} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hev : Evolve m m' x t c d d' es es') (hpfx : ∀ (i : Nat) (e : Val), es[i]? = some e → es'[i]? = some e) {k : Kind}
    (hk : k = .self → t.holdsView = false) (hkv : k ≠ .view)
    (hsh' : SharesOK m' (.vec t) (.node t c d' es')) : HKeep m m' ⟨x, k⟩ := by
  have hpre := pfx_mem hpfx
  refine ⟨fun c2 t2 H hH hb ⟨d2, es2, hla, hw, hv, hn, hsh⟩ => ?_, fun k2 p2 hb hla => ?_,
    fun k2 hla => ?_, elemKeep_same fun s3 c3 d3 es3 hsv _ hla3 => ?_⟩
  rotate_left
  · rcases hla with ⟨n0, hr, hkk⟩ | ⟨hsk, _, hsr⟩
    · have := rootNode_node hev.before hr.node
      subst this
      rcases hkk with ⟨_, heq⟩ | ⟨_, heq⟩ | ⟨hin, hbl⟩ | ⟨i, hin, hbl⟩ | ⟨hio, hbo⟩ |
        ⟨pf, vf, _, hpf, hvf, _⟩
      rotate_right
      · exact (fieldAt_node hpf hvf).elim
      · cases p2 <;> cases heq
      · cases p2 <;> cases heq
      · obtain ⟨e, hc, hs⟩ := hbl
        cases hc with
        | elem he =>
          exact Or.inl ⟨_, RootAt.own hev.after _, Or.inr (Or.inr (Or.inl ⟨hin, e, Child.elem (hpre e he), hs⟩))⟩
      · obtain ⟨ty, c0, d0, es0, e, heq, hei, hs⟩ := hbl
        cases heq
        exact Or.inl ⟨_, RootAt.own hev.after _, Or.inr (Or.inr (Or.inr (Or.inl ⟨i, hin, _, _, _, _, e, rfl, hpfx i e hei, hs⟩)))⟩
      · obtain ⟨e, hc, hs⟩ := hbo
        cases hc with
        | elem he =>
          exact Or.inl ⟨_, RootAt.own hev.after _, Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hio, e, Child.elem (hpre e he), hs⟩))))⟩
    · exact Or.inr ⟨hsk, RootMem.own hev.after, fun k hs => hev.shReach hpre (hsr k hs)⟩
  · -- A3.5's third cut: a cell share in an element stays in the element
    obtain ⟨n0, hr, hkk⟩ := hla
    have := rootNode_node hev.before hr.node
    subst this
    rcases hkk with ⟨_, heq⟩ | ⟨_, heq⟩ | ⟨hin, hbl⟩ | ⟨i, hin, hbl⟩ | ⟨hio, hbo⟩ |
      ⟨pf, vf, _, hpf, hvf, _⟩
    rotate_right
    · exact (fieldAt_node hpf hvf).elim
    · cases heq
    · cases heq
    · obtain ⟨e, hc, hs⟩ := hbl
      cases hc with
      | elem he =>
        exact ⟨_, RootAt.own hev.after _, Or.inr (Or.inr (Or.inl ⟨hin, e, Child.elem (hpre e he), hs⟩))⟩
    · obtain ⟨ty, c0, d0, es0, e, heq, hei, hs⟩ := hbl
      cases heq
      exact ⟨_, RootAt.own hev.after _, Or.inr (Or.inr (Or.inr (Or.inl ⟨i, hin, _, _, _, _, e, rfl, hpfx i e hei, hs⟩)))⟩
    · obtain ⟨e, hc, hs⟩ := hbo
      cases hc with
      | elem he =>
        exact ⟨_, RootAt.own hev.after _, Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hio, e, Child.elem (hpre e he), hs⟩))))⟩
  · -- AGORA-1408: a buffer of view-holding elements below the root is kept;
    -- the root's own (`.self`) holds no views (`hk`)
    rcases hla3 with ⟨n0, hr, hkk⟩ | ⟨hsk, _, k0, bl, hk0, hs⟩
    · have := rootNode_node hev.before hr.node
      subst this
      rcases hkk with ⟨hv, heq⟩ | ⟨hv, _⟩ | ⟨hki, hb⟩ | hb | ⟨hko, hb⟩ |
        ⟨pf, vf, _, hpf, hvf, _⟩
      rotate_right
      · exact (fieldAt_node hpf hvf).elim
      · cases heq; rw [hk hv] at hsv; cases hsv
      · exact absurd hv hkv
      · obtain ⟨e, hc, hs⟩ := hb
        cases hc with
        | elem he =>
          exact Or.inl ⟨_, RootAt.own hev.after _,
            Or.inr (Or.inr (Or.inl ⟨hki, e, Child.elem (hpre e he), hs⟩))⟩
      · obtain ⟨i, hki, ty, c0, d0, es0, e, heq, hei, hs⟩ := hb
        cases heq
        exact Or.inl ⟨_, RootAt.own hev.after _,
          Or.inr (Or.inr (Or.inr (Or.inl ⟨i, hki, _, _, _, _, e, rfl, hpfx i e hei, hs⟩)))⟩
      · obtain ⟨e, hc, hs⟩ := hb
        cases hc with
        | elem he =>
          exact Or.inl ⟨_, RootAt.own hev.after _,
            Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hko, e, Child.elem (hpre e he), hs⟩))))⟩
    · exact Or.inr ⟨hsk, RootMem.own hev.after, k0, bl, by rw [hev.blk]; exact hk0, hs.1,
        hev.shReach hpre hs.2⟩
  rcases hla with ⟨n0, hr, hkk⟩ | ⟨hsk, _, k0, bl, hk0, hs⟩
  · have := rootNode_node hev.before hr.node
    subst this
    rcases hkk with ⟨hs, heq⟩ | ⟨hvw, _⟩ | ⟨hin, hbl⟩ | ⟨i, hin, hbl⟩ | ⟨hio, hbo⟩ |
      ⟨pf, vf, _, hpf, hvf, _⟩
    rotate_right
    · exact (fieldAt_node hpf hvf).elim
    · cases heq
      exact ⟨d', es', Or.inl ⟨_, RootAt.own hev.after _, Or.inl ⟨hs, rfl⟩⟩, hev.wf,
        no_views (hk hs) _ _ _, no_names hev.wf (hk hs) _, hsh'⟩
    · exact absurd hvw hkv
    · obtain ⟨e, hc, hs⟩ := hbl
      cases hc with
      | elem he =>
        exact ⟨d2, es2, Or.inl ⟨_, RootAt.own hev.after _,
          Or.inr (Or.inr (Or.inl ⟨hin, e, Child.elem (hpre e he), hs⟩))⟩, hw, hv.keep hH (BlkLe.of_eq hb), hn, hsh.of_blk hb⟩
    · obtain ⟨ty, c0, d0, es0, e, heq, hei, hs⟩ := hbl
      cases heq
      exact ⟨d2, es2, Or.inl ⟨_, RootAt.own hev.after _,
        Or.inr (Or.inr (Or.inr (Or.inl ⟨i, hin, _, _, _, _, e, rfl, hpfx i e hei, hs⟩)))⟩, hw, hv.keep hH (BlkLe.of_eq hb), hn, hsh.of_blk hb⟩
    · obtain ⟨e, hc, hs⟩ := hbo
      cases hc with
      | elem he =>
        exact ⟨d2, es2, Or.inl ⟨_, RootAt.own hev.after _,
          Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hio, e, Child.elem (hpre e he), hs⟩))))⟩, hw, hv.keep hH (BlkLe.of_eq hb), hn, hsh.of_blk hb⟩
  · exact ⟨d2, es2, Or.inr ⟨hsk, RootMem.own hev.after, k0, bl, by rw [hb]; exact hk0, hs.1, hev.shReach hpre hs.2⟩,
      hw, hv.keep hH (BlkLe.of_eq hb), hn,
      hsh.of_blk hb⟩

/-! ### AGORA-1037: what lies inside element `i` stays when element `i` does

A change strictly inside element `j` leaves every other element of the
root's node as it was (`es'[i]? = es[i]?`): a dependency inside element
`i ≠ j` lands where it landed. -/

section KeepAt
variable {m m' : Mem} {o : Var} {u : Ty} {c d d' : Nat} {es es' : List Val} {i : Nat}

theorem landsAt_keep (hei : es'[i]? = es[i]?) {N : Val}
    (h : Lands (.innerAt i) N (.node u c d es)) : Lands (.innerAt i) N (.node u c d' es') := by
  rcases h with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨i', hk, ty, c0, d0, es0, e, heq, he, hs⟩ | ⟨h1, _⟩ |
    ⟨_, _, h1, _⟩
  · cases h1
  · cases h1
  · cases h1
  · cases hk; cases heq
    exact Or.inr (Or.inr (Or.inr (Or.inl ⟨i, rfl, _, _, _, _, e, rfl, by rw [hei]; exact he, hs⟩)))
  · cases h1
  · cases h1

theorem landedAt_keep (hT : m.st o = some ⟨true, some (.node u c d es)⟩)
    (hT' : m'.st o = some ⟨true, some (.node u c d' es')⟩) (hei : es'[i]? = es[i]?) {N : Val}
    (h : Landed m ⟨o, .innerAt i⟩ N) : Landed m' ⟨o, .innerAt i⟩ N := by
  rcases h with ⟨n0, hr, hl⟩ | ⟨hk, _⟩
  · have := rootNode_node hT hr.node; subst this
    exact Or.inl ⟨_, Or.inl ⟨_, hT', Top.refl _⟩, landsAt_keep hei hl⟩
  · cases hk

theorem vkeepAt (hT : m.st o = some ⟨true, some (.node u c d es)⟩)
    (hT' : m'.st o = some ⟨true, some (.node u c d' es')⟩) (hei : es'[i]? = es[i]?) :
    VKeep m m' ⟨o, .innerAt i⟩ := by
  intro dd o' l s ⟨c', es2, hks, hla, hl, hw⟩
  exact ⟨c', es2, hks, landedAt_keep hT hT' hei hla, hl, hw⟩

theorem hkeepAt (hT : m.st o = some ⟨true, some (.node u c d es)⟩)
    (hT' : m'.st o = some ⟨true, some (.node u c d' es')⟩) (hei : es'[i]? = es[i]?) :
    HKeep m m' ⟨o, .innerAt i⟩ := by
  refine ⟨fun c2 t2 H hH hb ⟨d2, es2, hla, hw, hv, hn, hsh⟩ => ?_, fun k2 p2 _ hla => ?_,
    fun k2 hla => ?_, elemKeep_same fun _ _ _ _ _ _ hla => landedAt_keep hT hT' hei hla⟩
  · exact ⟨d2, es2, landedAt_keep hT hT' hei hla, hw, hv.keep hH (BlkLe.of_eq hb), hn, hsh.of_blk hb⟩
  · rcases hla with ⟨n0, hr, hl⟩ | ⟨hk, _⟩
    · have := rootNode_node hT hr.node; subst this
      exact Or.inl ⟨_, Or.inl ⟨_, hT', Top.refl _⟩, landsAt_keep hei hl⟩
    · cases hk
  · obtain ⟨n0, hr, hl⟩ := hla
    have := rootNode_node hT hr.node; subst this
    exact ⟨_, Or.inl ⟨_, hT', Top.refl _⟩, landsAt_keep hei hl⟩

end KeepAt

/-- Every index but the middle one sees the same element. -/
theorem getElem?_mid_ne {α : Type} (pre post : List α) (a b : α) {i : Nat} (h : i ≠ pre.length) :
    (pre ++ b :: post)[i]? = (pre ++ a :: post)[i]? := by
  rcases Nat.lt_or_gt_of_ne h with h | h
  · rw [List.getElem?_append_left h, List.getElem?_append_left h]
  · rw [List.getElem?_append_right (by omega), List.getElem?_append_right (by omega)]
    obtain ⟨k, hk⟩ : ∃ k, i - pre.length = k + 1 := ⟨i - pre.length - 1, by omega⟩
    rw [hk]; rfl

/-- Shrinking (`vec_pop`): only a borrow of the whole handle survives, and
    only of a container that holds no views. -/
theorem Evolve.self_hkeep {m m' : Mem} {x : Var} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hev : Evolve m m' x t c d d' es es') (ht : t.holdsView = false)
    (hsh' : SharesOK m' (.vec t) (.node t c d' es')) : HKeep m m' ⟨x, .self⟩ := by
  refine ⟨fun c2 t2 H hH _ ⟨d2, es2, hla, hw, hv, _⟩ => ?_, fun k2 p2 _ hla => ?_, fun k2 hla => ?_,
    elemKeep_same fun s3 c3 d3 es3 hsv _ hla3 => ?_⟩
  rotate_left
  · rcases hla with ⟨n0, hr, hkk⟩ | ⟨hsk, _⟩
    · have := rootNode_node hev.before hr.node
      subst this
      rcases hkk with ⟨_, heq⟩ | ⟨hin, _⟩ | ⟨hin, _⟩ | ⟨_, hin, _⟩ | ⟨hin, _⟩ | ⟨_, _, hin, _⟩
      · cases p2 <;> cases heq
      · cases hin
      · cases hin
      · cases hin
      · cases hin
      · cases hin
    · cases hsk
  · obtain ⟨n0, hr, hkk⟩ := hla
    have := rootNode_node hev.before hr.node
    subst this
    rcases hkk with ⟨_, heq⟩ | ⟨hin, _⟩ | ⟨hin, _⟩ | ⟨_, hin, _⟩ | ⟨hin, _⟩ | ⟨_, _, hin, _⟩
    · cases heq
    · cases hin
    · cases hin
    · cases hin
    · cases hin
    · cases hin
  · -- AGORA-1408: only the root's own node lands, and its elements hold no views
    rcases hla3 with ⟨n0, hr, hkk⟩ | ⟨hsk, _⟩
    · have := rootNode_node hev.before hr.node
      subst this
      rcases hkk with ⟨_, heq⟩ | ⟨hin, _⟩ | ⟨hin, _⟩ | ⟨_, hin, _⟩ | ⟨hin, _⟩ | ⟨_, _, hin, _⟩
      · cases heq; rw [ht] at hsv; cases hsv
      · cases hin
      · cases hin
      · cases hin
      · cases hin
      · cases hin
    · cases hsk
  rcases hla with ⟨n0, hr, hkk⟩ | ⟨hsk, _⟩
  · have := rootNode_node hev.before hr.node
    subst this
    rcases hkk with ⟨_, heq⟩ | ⟨hin, _⟩ | ⟨hin, _⟩ | ⟨_, hin, _⟩ | ⟨hin, _⟩ | ⟨_, _, hin, _⟩
    · cases heq
      exact ⟨d', es', Or.inl ⟨_, RootAt.own hev.after _, Or.inl ⟨rfl, rfl⟩⟩, hev.wf,
        no_views ht _ _ _, no_names hev.wf ht _, hsh'⟩
    · cases hin
    · cases hin
    · cases hin
    · cases hin
    · cases hin
  · cases hsk

/-! ### Rerooting at the end of a borrowed parameter's scope -/

theorem comp_self_left (k : Kind) : comp .self k = k := by cases k <;> rfl

/-- AGORA-374: what lies inside a value inside element `i` is inside element `i`. -/
theorem BelowAt.of_sub {i : Nat} {n t m : Val} (h : BelowAt i n t) (hs : Sub m n) : BelowAt i m t := by
  obtain ⟨ty, c, d, es, e, rfl, he, hn⟩ := h
  exact ⟨ty, c, d, es, e, rfl, he, Sub.trans hs hn⟩

/-- What lands in `p`'s node with kind `k` lands in the node `p` borrows
    from, with the composed kind. -/
theorem lands_comp {n0 n1 N : Val} {kp k : Kind} (hp : Lands kp n0 n1) (hk : Lands k N n0) :
    Lands (comp kp k) N n1 := by
  rcases hp with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, hb⟩ | ⟨i, rfl, hba⟩ | ⟨rfl, hbo⟩ |
    ⟨p, v, rfl, hp, hv, hsp⟩ <;>
    rcases hk with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, hb'⟩ | ⟨j, rfl, hba'⟩ | ⟨rfl, hbo'⟩ |
      ⟨q, w, rfl, hq, hw, hsq⟩
  all_goals first
    | exact Or.inl ⟨rfl, rfl⟩
    | exact Or.inr (Or.inl ⟨rfl, rfl⟩)
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, hb'⟩))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, hba'.below⟩))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, hb⟩))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hb'.sub hb⟩))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hba'.below.sub hb⟩))
    | exact Or.inr (Or.inr (Or.inr (Or.inl ⟨_, rfl, hba'⟩)))
    | exact Or.inr (Or.inr (Or.inr (Or.inl ⟨_, rfl, hba⟩)))
    | exact Or.inr (Or.inr (Or.inr (Or.inl ⟨_, rfl, hba.of_sub hb'.sub⟩)))
    | exact Or.inr (Or.inr (Or.inr (Or.inl ⟨_, rfl, hba.of_sub hba'.below.sub⟩)))
    -- (AGORA-1179: a view of the holder's own tree lands strictly inside it,
    -- as `.inner` does, and composed with anything but `.self` it is `.inner`)
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, hbo⟩))))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, hbo'⟩))))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, hbo⟩))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, hbo'⟩))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hb'.sub hbo⟩))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hba'.below.sub hbo⟩))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hbo'.sub hbo⟩))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hbo'.sub hb⟩))
    | exact Or.inr (Or.inr (Or.inr (Or.inl ⟨_, rfl, hba.of_sub hbo'.sub⟩)))
    -- (AGORA-1180: composed after it, the holder's own view stays `.own`)
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hb'.sub hbo⟩))))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hba'.below.sub hbo⟩))))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hbo'.sub hbo⟩))))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hbo'.sub hb⟩))))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hbo'.sub hba.below⟩))))
    -- (AGORA-2256: inside a field stays inside it, and a field of what lies
    -- inside something lies inside that)
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr ⟨_, _, rfl, hp, hv, hsp⟩))))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr ⟨_, _, rfl, hq, hw, hsq⟩))))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr ⟨_, _, rfl, hp, hv, hb'.sub.trans hsp⟩))))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr ⟨_, _, rfl, hp, hv, hba'.below.sub.trans hsp⟩))))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr ⟨_, _, rfl, hp, hv, (hsq.trans (fieldAt_sub hw)).trans hsp⟩))))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below hbo'.sub (fieldAt_below hp hv hsp)⟩))))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, fieldAt_below hq hw hsq⟩))
    | exact Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below (hsq.trans (fieldAt_sub hw)) hb⟩))
    | exact Or.inr (Or.inr (Or.inr (Or.inl ⟨_, rfl, hba.of_sub (hsq.trans (fieldAt_sub hw))⟩)))
    | exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, Below.of_sub_below (hsq.trans (fieldAt_sub hw)) hbo⟩))))

end A2

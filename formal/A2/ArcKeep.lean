module

public import A2.MoveKeep

@[expose] public section

/-! AGORA-1177 (item 2a): `arc_new` keeps the moved owner's views.

`StmtT.letak` types `letv x (arcNew t y) s` as `RhsT.arcNew` does, and keeps
what viewed `y`: it views the tree in the new block's payload through `x`'s
share (`arcKeepCtx`, `Dep.arcTo`). This file proves the context after the
move well formed (`CtxWF.arcKeep`, `NoSelf.arcKeep`, `NameWF.arcKeep`,
`FreshOK.arcKeep`) and the step that makes it keeps the memory invariant
(`MInv.arcKeep`, `MInv.arcKeepStep`). -/

namespace A2

section
variable {Γ : Ctx} {y x : Var} {t : Ty}

theorem arcKeepCtx_x : arcKeepCtx y x Γ t x = some (arcOwnE t) := by simp [arcKeepCtx, setE]

theorem arcKeepCtx_y (hyx : y ≠ x) :
    arcKeepCtx y x Γ t y = (Γ y).map (fun E => { E with live := false, dtor := false }) := by
  simp [arcKeepCtx, arcPre, setE, upd_ne _ _ hyx]

theorem arcKeepCtx_ne {v : Var} (hvx : v ≠ x) (hvy : v ≠ y) :
    arcKeepCtx y x Γ t v = (Γ v).map (Entry.arcTo y x) := by
  simp [arcKeepCtx, arcPre, setE, upd_ne _ _ hvx, hvy]

/-- What `arcKeepCtx` binds: `x`, the moved owner (dead), or another binding
    re-rooted. -/
theorem arcKeepCtx_get {v : Var} {E : Entry} (h : arcKeepCtx y x Γ t v = some E) :
    (v = x ∧ E = arcOwnE t) ∨
      (v ≠ x ∧ v = y ∧ ∃ E0, Γ v = some E0 ∧ E = { E0 with live := false, dtor := false }) ∨
      (v ≠ x ∧ v ≠ y ∧ ∃ E0, Γ v = some E0 ∧ E = E0.arcTo y x) := by
  by_cases hvx : v = x
  · subst hvx; rw [arcKeepCtx_x] at h; cases h; exact Or.inl ⟨rfl, rfl⟩
  by_cases hvy : v = y
  · subst hvy; rw [arcKeepCtx_y (Ne.symm (Ne.symm hvx))] at h
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
    exact Or.inr (Or.inl ⟨hvx, rfl, E0, h0, rfl⟩)
  · rw [arcKeepCtx_ne hvx hvy] at h
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
    exact Or.inr (Or.inr ⟨hvx, hvy, E0, h0, rfl⟩)

/-- A root bound in `Γ` is bound in `arcKeepCtx` in the same mode. -/
theorem arcKeepCtx_root (hx : Γ x = none) {r : Var} {Er : Entry}
    (hr : Γ r = some Er) : ∃ Er', arcKeepCtx y x Γ t r = some Er' ∧ Er'.mode = Er.mode := by
  have hrx : r ≠ x := fun h => by rw [h, hx] at hr; cases hr
  by_cases hry : r = y
  · subst hry; exact ⟨{ Er with live := false, dtor := false }, by simp [arcKeepCtx_y hrx, hr], rfl⟩
  · exact ⟨Er.arcTo y x, by simp [arcKeepCtx_ne hrx hry, hr], by simp⟩

theorem arcOwnE_vdeps (t : Ty) : (arcOwnE t).vdeps = [] := by
  simp [arcOwnE, Entry.vdeps, Mode.ownSlot]

/-- The context after the move is well formed: every root is bound as
    before, one at the moved owner now at `x`. -/
theorem CtxWF.arcKeep (hwf : CtxWF Γ) (hx : Γ x = none) : CtxWF (arcKeepCtx y x Γ t) := by
  have hroot : ∀ r Er, Γ r = some Er → Er.mode.isRoot = true →
      ∃ Er', arcKeepCtx y x Γ t r = some Er' ∧ Er'.mode.isRoot = true := fun r Er hr hm => by
    obtain ⟨Er', h1, h2⟩ := arcKeepCtx_root (y := y) (t := t) hx hr
    exact ⟨Er', h1, by rw [h2]; exact hm⟩
  have hxr : ∃ Er', arcKeepCtx y x Γ t x = some Er' ∧ Er'.mode.isRoot = true := ⟨_, arcKeepCtx_x, rfl⟩
  refine ⟨fun v E hv hl hn r hr => ?_, fun v E hv hdb hos hn d hd hnm => ?_, fun v E hv hd => ?_,
    fun v E hv hdb => ?_⟩
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, _, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · rw [arcOwnE_vdeps] at hr; cases hr
    · simp at hl
    · rw [Entry.arcTo_vdeps] at hr
      obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
      rcases arcTo_mem_cases hd with ⟨hd, _⟩ | ⟨rfl, _⟩
      · obtain ⟨Er, h1, h2⟩ := hwf.live v E0 h0 (by simpa using hl) (by simpa using hn) d.root
          (List.mem_map_of_mem hd)
        exact hroot _ Er h1 h2
      · exact hxr
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · rw [arcOwnE_vdeps] at hd; cases hd
    · obtain ⟨Er, h1, h2⟩ := hwf.dtor _ E0 h0 hdb hos hn d (by simpa [Entry.vdeps] using hd) hnm
      exact hroot _ Er h1 h2
    · rw [Entry.arcTo_vdeps] at hd
      rcases arcTo_mem_cases hd with ⟨hd, _⟩ | ⟨rfl, _⟩
      · obtain ⟨Er, h1, h2⟩ := hwf.dtor v E0 h0 (by simpa using hdb) (by simpa using hos)
          (by simpa using hn) d hd hnm
        exact hroot _ Er h1 h2
      · exact hxr
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [arcOwnE] at hd
    · simp at hd
    · simpa using hwf.arm v E0 h0 (by simpa using hd)
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [arcOwnE] at hdb
    · exact hwf.view _ E0 h0 hdb
    · simpa using hwf.view v E0 h0 (by simpa using hdb)

/-- A reach in the moved context from anything but `x` is one in `Γ`,
    ending at the moved owner where it ends at `x`. -/
theorem Reaches.ofArcKeep (hwf : CtxWF Γ) (hx : Γ x = none) {a b : Var}
    (h : Reaches (arcKeepCtx y x Γ t) a b)
    (ha : ∃ Ea, Γ a = some Ea ∧ Ea.live = true ∧ (Ea.ty ≠ .int ∨ Ea.mode = .rootb))
    (hax : a ≠ x) : ∃ b', Reaches Γ a b' ∧ (if b = x then b' = y else b' = b) := by
  induction h with
  | @dir a E d hv hd hnm ho =>
    obtain ⟨Ea, hEa, hal, han⟩ := ha
    rcases arcKeepCtx_get hv with ⟨h, _⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, hay, E0, h0, rfl⟩
    · exact absurd h hax
    · rw [h0] at hEa; cases hEa
      have hd' : d ∈ Ea.vdeps := by simpa [Entry.vdeps] using hd
      obtain ⟨Er, hr, _⟩ := hwf.live _ Ea h0 hal han d.root (List.mem_map_of_mem hd')
      have hrx : d.root ≠ x := fun h => by rw [h, hx] at hr; cases hr
      exact ⟨d.root, .dir h0 hd' hnm ho, by rw [ite_eq_right hrx]⟩
    · rw [h0] at hEa; cases hEa
      rw [Entry.arcTo_vdeps] at hd
      rcases arcTo_mem_cases hd with ⟨hd, _⟩ | ⟨rfl, e, he, her, hen⟩
      · obtain ⟨Er, hr, _⟩ := hwf.live _ _ h0 hal han d.root (List.mem_map_of_mem hd)
        have hrx : d.root ≠ x := fun h => by rw [h, hx] at hr; cases hr
        exact ⟨d.root, .dir h0 hd hnm ho, by rw [ite_eq_right hrx]⟩
      · exact ⟨y, her ▸ .dir h0 he hen (fun _ h => hay (h ▸ her)), by simp⟩
  | @thru a p b Ep h1 hp hm hl h2 ih1 ih2 =>
    have hpx : p ≠ x := fun h => by rw [h, arcKeepCtx_x] at hp; cases hp; simp [arcOwnE] at hm
    rcases arcKeepCtx_get hp with ⟨h, _⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · exact absurd h hpx
    · simp at hl
    · obtain ⟨b1, i1, hb1⟩ := ih1 ha hax
      rw [ite_eq_right hpx] at hb1; subst hb1
      simp only [Entry.arcTo_mode, Entry.arcTo_live] at hm hl
      obtain ⟨b2, i2, hb2⟩ := ih2 ⟨E0, h0, hl, Or.inr hm⟩ hpx
      exact ⟨b2, .thru i1 h0 hm hl i2, hb2⟩

/-- `x` reaches nothing: it holds nothing. -/
theorem Reaches.not_arcKeepX {a b : Var} (h : Reaches (arcKeepCtx y x Γ t) a b) (ha : a = x) : False := by
  induction h with
  | @dir a E d hv hd hnm =>
    subst ha; rw [arcKeepCtx_x] at hv; cases hv
    rw [arcOwnE_vdeps] at hd; cases hd
  | thru _ _ _ _ _ ih1 _ => exact ih1 ha

/-- No live binding reaches itself after the move: `x` reaches nothing,
    and any other reach is one in `Γ`. -/
theorem NoSelf.arcKeep (hns : NoSelf Γ) (hwf : CtxWF Γ) (hx : Γ x = none) (_hy : ∃ Ey, Γ y = some Ey) :
    NoSelf (arcKeepCtx y x Γ t) := by
  intro v E hv hl hn hr
  rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
  · exact Reaches.not_arcKeepX hr rfl
  · simp at hl
  · simp only [Entry.arcTo_live, Entry.arcTo_ty, Entry.arcTo_mode] at hl hn
    obtain ⟨b', h, hb⟩ := Reaches.ofArcKeep hwf hx hr ⟨E0, h0, hl, hn⟩ hvx
    rw [ite_eq_right hvx] at hb; subst hb
    exact hns _ E0 h0 hl hn h

theorem NoSelfDep.arcKeep (hns : NoSelfDep Γ) (_hy : ∃ Ey, Γ y = some Ey) :
    NoSelfDep (arcKeepCtx y x Γ t) := by
  intro v E hv hl hn d hd hnm hko
  rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
  · rw [arcOwnE_vdeps] at hd; cases hd
  · simp at hl
  · simp only [Entry.arcTo_live, Entry.arcTo_ty, Entry.arcTo_mode] at hl hn
    rw [Entry.arcTo_vdeps] at hd
    rcases arcTo_mem_cases hd with ⟨hd, _⟩ | ⟨rfl, _⟩
    · exact hns v E0 h0 hl hn d hd hnm hko
    · exact Ne.symm hvx

/-- What a live binding names it names after the move, where no live
    binding names the moved owner. -/
theorem NameWF.arcKeep (hnw : NameWF Γ) (hx : Γ x = none)
    (hyn : ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ y) :
    NameWF (arcKeepCtx y x Γ t) := by
  intro v E hv hl hn d hd b u hk
  have hdn : d.kind.isName = true := by rw [hk]; rfl
  rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · rw [arcOwnE_vdeps] at hd; cases hd
  · simp at hl
  · simp only [Entry.arcTo_live, Entry.arcTo_ty, Entry.arcTo_mode] at hl hn
    rw [Entry.arcTo_vdeps, arcTo_name_iff hdn] at hd
    obtain ⟨Er, hr, h1, h2, h3, h4, h5, h6⟩ := hnw v E0 h0 hl hn d hd b u hk
    have hry : d.root ≠ y := hyn v E0 h0 hl d hd hdn
    have hrx : d.root ≠ x := fun h => by rw [h, hx] at hr; cases hr
    refine ⟨Er.arcTo y x, by rw [arcKeepCtx_ne hrx hry, hr, Option.map_some], by simpa using h1,
      by rw [Entry.arcTo_held, h2]; rfl, by simpa using h3, by simpa using h4, by simpa using h5, h6⟩

/-- A fresh borrow is one that was fresh and depends on nothing moved. -/
theorem FreshOK.arcKeep (hfr : FreshOK Γ) (hx : Γ x = none) : FreshOK (arcKeepCtx y x Γ t) := by
  intro v E hv hl hnt hbor hf
  rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · simp [arcOwnE] at hbor
  · simp at hl
  · simp only [Entry.arcTo_live, Entry.arcTo_ty, Entry.arcTo_mode, Entry.arcTo_fresh] at hl hnt hbor hf
    obtain ⟨hne, hp⟩ := hfr v E0 h0 hl hnt hbor hf
    refine ⟨by rw [Entry.arcTo_path]; simpa using hne, fun d hd => ?_⟩
    rw [Entry.arcTo_path] at hd
    obtain ⟨d0, hd0, rfl⟩ := List.mem_map.mp hd
    obtain ⟨hk, Er, hr, hfm⟩ := hp d0 hd0
    unfold Dep.arcTo
    split
    · -- AGORA-1180: re-rooted to a share of the new owner, a frame binding
      exact ⟨Or.inr (Or.inr (Or.inr (Or.inl rfl))), arcOwnE t, arcKeepCtx_x, Or.inl rfl⟩
    · obtain ⟨Er', h1, h2⟩ := arcKeepCtx_root (y := y) (t := t) hx hr
      exact ⟨hk, Er', h1, by rw [h2]; exact hfm⟩

end

/-! ### The store after the move -/

/-- `m'` is `m` with `y`'s tree `V` moved into the fresh `arc` block `k`,
    whose share the fresh owner `w` holds: every other slot as it was, the
    old blocks kept. `V` holds no cell share (`RhsT.arcNew` asks it of the
    payload's type). -/
structure ArcMoved (m m' : Mem) (y w : Var) (k : Nat) (V : Val) (t : Ty) : Prop where
  blk : ∀ j bl, m.blk j = some bl → m'.blk j = some bl
  knew : m'.blk k = some ⟨t, .arc, some V⟩
  other : ∀ r, r ≠ y → r ≠ w → m'.st r = m.st r
  yne : w ≠ y
  wnone : m.st w = none
  yempty : m'.st y = some ⟨true, none⟩
  yval : m.st y = some ⟨true, some V⟩
  wval : m'.st w = some ⟨true, some (.arc k V)⟩
  nocell : ∀ c, ¬ Sub (.cell c) V

namespace ArcMoved
variable {m m' : Mem} {y w : Var} {k : Nat} {V : Val} {t : Ty}

theorem blkLe (h : ArcMoved m m' y w k V t) : BlkLe m.blk m'.blk := BlkLe.of_le h.blk

/-- An old block is as it was. -/
theorem blk_eq (h : ArcMoved m m' y w k V t) {j : Nat} {b : Option Blk} (hj : m.blk j = b) (hs : b.isSome) :
    m'.blk j = b := by
  cases b with
  | none => cases hs
  | some bl => exact h.blk j bl hj

theorem arcBlk (h : ArcMoved m m' y w k V t) {j : Nat} {u : Ty} {p : Val} (hb : ArcBlk (m.blk j) u p) :
    ArcBlk (m'.blk j) u p := by
  rcases hb with ⟨hg, hb⟩ | ⟨w0, k0, p0, hu, hp, hb⟩
  · exact .inl ⟨hg, h.blk _ _ hb⟩
  · exact .inr ⟨w0, k0, p0, hu, hp, h.blk _ _ hb⟩

/-- A node of an owned tree or a payload of `m` is one of `m'`: `y`'s in
    the new block. -/
theorem nodeAt (h : ArcMoved m m' y w k V t) {c : Nat} {n : Val} (hn : NodeAt m c n) : NodeAt m' c n := by
  rcases hn with ⟨r, T, hr, hs, he⟩ | ⟨j, bl, hj, hs, he⟩
  · by_cases hry : r = y
    · subst hry; rw [h.yval] at hr; cases hr
      exact .inr ⟨k, _, h.knew, hs, he⟩
    · have hrw : r ≠ w := fun e => by rw [e, h.wnone] at hr; cases hr
      exact .inl ⟨r, T, by rw [h.other r hry hrw]; exact hr, hs, he⟩
  · exact .inr ⟨j, bl, h.blk j bl hj, hs, he⟩

theorem dataAtM (h : ArcMoved m m' y w k V t) {d : Nat} {n : Val} (hn : DataAtM m d n) : DataAtM m' d n := by
  rcases hn with ⟨r, T, hr, hs, he⟩ | ⟨j, bl, hj, hs, he⟩
  · by_cases hry : r = y
    · subst hry; rw [h.yval] at hr; cases hr
      obtain ⟨ty, c, es, rfl⟩ := he
      exact .inr ⟨k, _, h.knew, hs, ty, c, es, rfl, Or.inl (fun e => by cases e)⟩
    · have hrw : r ≠ w := fun e => by rw [e, h.wnone] at hr; cases hr
      exact .inl ⟨r, T, by rw [h.other r hry hrw]; exact hr, hs, he⟩
  · exact .inr ⟨j, bl, h.blk j bl hj, hs, he⟩

/-- What a root other than `y` reaches, it reaches after the move. -/
theorem rootNode_ne (h : ArcMoved m m' y w k V t) {r : Var} {n : Val} (hn : RootNode m r n) (hry : r ≠ y) :
    RootNode m' r n := by
  have hrw : r ≠ w := by
    intro hrw; subst hrw
    rcases hn with ⟨T0, hT, _⟩ | ⟨v, c, hv, _⟩ | ⟨v, d, o, l, hv, _⟩ | ⟨v, k, q, hv, _⟩ | ⟨v, k, hv, _⟩ <;>
      simp_all [h.wnone]
  have hst := h.other r hry hrw
  rcases hn with ⟨T0, hT, htop⟩ | ⟨v, c, hv, ht, hn⟩ | ⟨v, d, o, l, hv, ht, hn⟩ | ⟨v, k, q, hv, ht, hn⟩ |
      ⟨v, k, hv, ht, hn⟩
  · exact .inl ⟨T0, by rw [hst]; exact hT, htop⟩
  · exact .inr (.inl ⟨v, c, by rw [hst]; exact hv, ht, h.nodeAt hn⟩)
  · exact .inr (.inr (.inl ⟨v, d, o, l, by rw [hst]; exact hv, ht, h.dataAtM hn⟩))
  · exact .inr (.inr (.inr (.inl ⟨v, k, q, by rw [hst]; exact hv, ht, hn⟩)))
  · exact .inr (.inr (.inr (.inr ⟨v, k, by rw [hst]; exact hv, ht, hn⟩)))

theorem rootAt_ne (h : ArcMoved m m' y w k V t) {d : Dep} {n : Val} (hn : RootAt m d n) (hry : d.root ≠ y) :
    RootAt m' d n := by
  obtain ⟨r, kd⟩ := d
  cases kd with
  | fld p =>
    have h2 : m.st r = some ⟨true, some n⟩ := hn
    have hrw : r ≠ w := by intro hrw; subst hrw; rw [h.wnone] at h2; cases h2
    show m'.st r = some ⟨true, some n⟩
    rw [h.other r hry hrw]; exact h2
  | _ => exact h.rootNode_ne hn hry

/-- What `y` reached is a part of its tree. -/
theorem rootNode_y (h : ArcMoved m m' y w k V t) {n : Val} (hn : RootNode m y n) : Top n V := by
  rcases hn with ⟨T0, hT, htop⟩ | ⟨v, c, hv, _⟩ | ⟨v, d, o, l, hv, _⟩ | ⟨v, k, q, hv, _⟩ | ⟨v, k, hv, _⟩
  · rw [h.yval] at hT; cases hT; exact htop
  all_goals (rw [h.yval] at hv; cases hv)

/-- `w` reaches the new block through its share. -/
theorem wreach (h : ArcMoved m m' y w k V t) : ShReach m' w k :=
  .node (.inl ⟨_, h.wval, .refl _⟩) (Or.inl ⟨some V, .refl _⟩)

/-- ... and every block the payload holds a share of. -/
theorem reachV (h : ArcMoved m m' y w k V t) {j : Nat} (hs : ShareIn j V) : ShReach m' w j :=
  .pay h.wreach h.knew hs

/-- A part of the moved tree lies in the payload `w` reaches. -/
theorem inPayV (h : ArcMoved m m' y w k V t) {n : Val} (hs : Sub n V) : InPayOf m' w n :=
  ⟨k, _, h.knew, hs, h.wreach⟩

theorem shReach (h : ArcMoved m m' y w k V t) {r : Var} {j : Nat} (hk : ShReach m r j) :
    ShReach m' (if r = y then w else r) j := by
  induction hk with
  | @node n0 j hn hs =>
    by_cases hry : r = y
    · subst hry; rw [ite_eq_left rfl]; exact h.reachV (hs.sub (h.rootNode_y hn).sub)
    · rw [ite_eq_right hry]; exact .node (h.rootNode_ne hn hry) hs
  | pay _ hb hs ih => exact .pay ih (h.blk _ _ hb) hs

theorem rootMem (h : ArcMoved m m' y w k V t) {r : Var} (hr : RootMem m r) :
    RootMem m' (if r = y then w else r) := by
  by_cases hry : r = y
  · rw [ite_eq_left hry]; exact Or.inl ⟨_, h.wval⟩
  · rw [ite_eq_right hry]
    rcases hr with ⟨o, ho⟩ | ⟨n0, hn⟩
    · have hrw : r ≠ w := by intro hrw; subst hrw; rw [h.wnone] at ho; cases ho
      exact Or.inl ⟨o, by rw [h.other r hry hrw]; exact ho⟩
    · exact Or.inr ⟨n0, h.rootNode_ne hn hry⟩

theorem inPayOf (h : ArcMoved m m' y w k V t) {r : Var} {n : Val} (hn : InPayOf m r n) :
    InPayOf m' (if r = y then w else r) n := by
  obtain ⟨j, bl, hj, hs, hr⟩ := hn
  exact ⟨j, bl, h.blk _ _ hj, hs, h.shReach hr⟩

/-- **What lands through a dependency lands through it re-rooted**: one at
    `y` lands in the payload `w`'s share reaches. -/
theorem landed (h : ArcMoved m m' y w k V t) {d : Dep} {n : Val} (hl : Landed m d n) :
    Landed m' (d.arcTo y w) n := by
  have hnm := hl.notName
  by_cases hry : d.root = y
  · rw [show d.arcTo y w = ⟨w, .share⟩ from ite_eq_left ⟨hry, hnm⟩]
    refine .inr ⟨rfl, Or.inl ⟨_, h.wval⟩, ?_⟩
    rcases hl with ⟨n0, hn, hla⟩ | ⟨_, _, hp⟩
    · have hn := hn.node; rw [hry] at hn; exact h.inPayV (hla.sub.trans (h.rootNode_y hn).sub)
    · have := h.inPayOf hp; rw [hry, ite_eq_left rfl] at this; exact this
  · rw [Dep.arcTo_root_ne hry]
    rcases hl with ⟨n0, hn, hla⟩ | ⟨hk, hr, hp⟩
    · exact .inl ⟨n0, h.rootAt_ne hn hry, hla⟩
    · have h1 := h.rootMem hr; have h2 := h.inPayOf hp
      rw [ite_eq_right hry] at h1 h2; exact .inr ⟨hk, h1, h2⟩

theorem arcLanded (h : ArcMoved m m' y w k V t) {d : Dep} {n : Val} (hl : ArcLanded m d n) :
    ArcLanded m' (d.arcTo y w) n := by
  have hnm := hl.notName
  by_cases hry : d.root = y
  · rw [show d.arcTo y w = ⟨w, .share⟩ from ite_eq_left ⟨hry, hnm⟩]
    refine .inr ⟨rfl, Or.inl ⟨_, h.wval⟩, fun j hs => ?_⟩
    rcases hl with ⟨n0, hn, hla⟩ | ⟨_, _, hp⟩
    · have hn := hn.node; rw [hry] at hn; exact h.reachV (hs.sub (hla.sub.trans (h.rootNode_y hn).sub))
    · have := h.shReach (hp j hs); rw [hry, ite_eq_left rfl] at this; exact this
  · rw [Dep.arcTo_root_ne hry]
    rcases hl with ⟨n0, hn, hla⟩ | ⟨hk, hr, hp⟩
    · exact .inl ⟨n0, h.rootAt_ne hn hry, hla⟩
    · have h1 := h.rootMem hr
      rw [ite_eq_right hry] at h1
      exact .inr ⟨hk, h1, fun j hs => by have := h.shReach (hp j hs); rwa [ite_eq_right hry] at this⟩

theorem cellLanded (h : ArcMoved m m' y w k V t) {d : Dep} {c : Nat} (hl : CellLanded m d c) :
    CellLanded m' (d.arcTo y w) c := by
  obtain ⟨n0, hn, hla⟩ := hl
  by_cases hry : d.root = y
  · have hn := hn.node; rw [hry] at hn; exact absurd (hla.sub.trans (h.rootNode_y hn).sub) (h.nocell c)
  · rw [Dep.arcTo_root_ne hry]; exact ⟨n0, h.rootAt_ne hn hry, hla⟩

theorem viewAt (h : ArcMoved m m' y w k V t) {d : Dep} {a o l : Nat} {u : Ty} (hv : ViewAt m d a o l u) :
    ViewAt m' (d.arcTo y w) a o l u := by
  obtain ⟨c, es, hk, hl, hle, hw⟩ := hv
  refine ⟨c, es, ?_, h.landed hl, hle, hw⟩
  rcases Dep.arcTo_cases y w d with ⟨he, _⟩ | ⟨_, _, he⟩ <;> rw [he]
  · exact hk
  · exact fun e => by cases e

theorem viewsOK (h : ArcMoved m m' y w k V t) {τ : Ty} {T : Val} {H : List Dep} (hv : ViewsOK m τ T H) :
    ViewsOK m' τ T (H.map (Dep.arcTo y w)) := by
  intro s v hin
  obtain ⟨a, o, l, rfl, hvo⟩ := hv s v hin
  refine ⟨a, o, l, rfl, ?_⟩
  rcases hvo with ⟨dep, hdep, hva⟩ | hs
  · exact .inl ⟨dep.arcTo y w, mem_arcTo_of hdep, h.viewAt hva⟩
  · exact .inr (hs.blkLe h.blkLe)

end ArcMoved

theorem NamesIn.arcTo {T : Val} {H : List Dep} (h : NamesIn T H) (y w : Var) :
    NamesIn T (H.map (Dep.arcTo y w)) := by
  intro c hc
  have := mem_arcTo_of (y := y) (x := w) (h c hc)
  rwa [Dep.arcTo_name (by rfl)] at this

theorem ownWriter_arcTo (cs : List (Var × PMode × Ty)) (y w : Var) (d : Dep) :
    ownWriter cs (d.arcTo y w) = ownWriter cs d := by
  rcases Dep.arcTo_cases y w d with ⟨he, _⟩ | ⟨_, hn, he⟩
  · rw [he]
  · rw [he]
    obtain ⟨r, k⟩ := d
    cases k <;> simp_all [ownWriter, Kind.bound, Kind.isName]

theorem arcTo_envDeps (cs : List (Var × PMode × Ty)) (y w : Var) (H : List Dep) :
    (envDeps cs H).map (Dep.arcTo y w) = envDeps cs (H.map (Dep.arcTo y w)) := by
  simp only [envDeps, List.filter_map]
  congr 1
  exact List.filter_congr (fun d _ => by simp [Function.comp, ownWriter_arcTo])

namespace ArcMoved
variable {m m' : Mem} {y w : Var} {k : Nat} {V : Val} {t : Ty}

theorem hrefAt (h : ArcMoved m m' y w k V t) {d : Dep} {c : Nat} {u : Ty} {H : List Dep}
    (hv : HrefAt m d c u H) : HrefAt m' (d.arcTo y w) c u (H.map (Dep.arcTo y w)) := by
  obtain ⟨a, es, hl, hw, hvs, hn, hs⟩ := hv
  exact ⟨a, es, h.landed hl, hw, h.viewsOK hvs, hn.arcTo y w, hs.grow h.blkLe⟩

/-- **A value valid through its dependencies is valid through them
    re-rooted** at the share the move went to. -/
theorem valOK (h : ArcMoved m m' y w k V t) {τ : Ty} {T : Val} {P H : List Dep} (hv : ValOK m τ T P H) :
    ValOK m' τ T (P.map (Dep.arcTo y w)) (H.map (Dep.arcTo y w)) := by
  induction hv with
  | int => exact .int
  | href hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .href ⟨_, mem_arcTo_of hd, h.hrefAt ha⟩
  | view hx he =>
    obtain ⟨dep, hd, ha⟩ := hx
    refine .view ⟨_, mem_arcTo_of hd, h.viewAt ha⟩ (fun hv => ?_)
    obtain ⟨dep, hd, c, es, hla, hwn, hvs⟩ := he hv
    exact ⟨_, mem_arcTo_of hd, c, es, h.landed hla, hwn, h.viewsOK hvs⟩
  | sview hs => exact .sview (hs.blkLe h.blkLe)
  | pair _ _ iha ihb => rw [List.map_append, ← projHeld_map] at iha ihb; exact .pair iha ihb
  | inl _ ih => rw [List.map_append, ← projHeld_map] at ih; exact .inl ih
  | inr _ ih => rw [List.map_append, ← projHeld_map] at ih; exact .inr ih
  | pkg _ hq ih =>
    rw [List.map_append, arcTo_envDeps] at ih; exact .pkg ih hq
  | arc hb hw hh hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .arc (h.arcBlk hb) hw hh ⟨_, mem_arcTo_of hd, h.arcLanded ha⟩
  | rguard hb hw hh hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .rguard (h.arcBlk hb) hw hh ⟨_, mem_arcTo_of hd, h.arcLanded ha⟩
  | lk hb hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .lk (let ⟨o, ho⟩ := hb; ⟨o, h.blk _ _ ho⟩) ⟨_, mem_arcTo_of hd, h.arcLanded ha⟩
  | cell hb hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .cell (let ⟨o, ho⟩ := hb; ⟨o, h.blk _ _ ho⟩) ⟨_, mem_arcTo_of hd, h.cellLanded ha⟩
  | dtor _ ih => exact .dtor ih
  | mus _ ih => exact .mus ih
  | mup _ ih => exact .mup ih

end ArcMoved

namespace ArcMoved
variable {m m' : Mem} {y w : Var} {k : Nat} {V : Val} {t : Ty}

/-- A slot valid for an entry is valid for it re-rooted. -/
theorem slotOK (h : ArcMoved m m' y w k V t) {E : Entry} {sl : Slot} (hso : SlotOK m E sl) :
    SlotOK m' (E.arcTo y w) sl := by
  unfold SlotOK at hso ⊢
  simp only [Entry.arcTo_mode, Entry.arcTo_ty, Entry.arcTo_live, Entry.arcTo_held, Entry.arcTo_path]
  refine ⟨hso.1, fun ho => ?_, fun ho hl => ?_⟩
  · obtain ⟨h1, h2, h3⟩ := hso.2.1 ho
    exact ⟨h1, h2, fun hl => by obtain ⟨T0, hT, hv⟩ := h3 hl; exact ⟨T0, hT, h.viewsOK hv⟩⟩
  · obtain ⟨v, hv, hok⟩ := hso.2.2 ho hl
    exact ⟨v, hv, h.valOK hok⟩

end ArcMoved

section
variable {Γ : Ctx} {y x : Var} {t : Ty}

/-- What is clean re-rooted at `x`'s share, `x` an owner, was clean: a
    re-rooted dependency is a share of an owner, which is not clean. -/
theorem CleanDeps.arcUnroot {Γ' : Ctx} {Ex : Entry} (hx : Γ' x = some Ex) (hxm : Ex.mode = .own)
    {D : List Dep} (h : CleanDeps Γ' (D.map (Dep.arcTo y x))) : CleanDeps Γ' D := by
  intro d hd
  obtain ⟨hd1, hd2⟩ := List.mem_filter.mp hd
  rcases Dep.arcTo_cases y x d with ⟨he, _⟩ | ⟨_, hnm, he⟩
  · exact h d (List.mem_filter.mpr ⟨he ▸ mem_arcTo_of hd1, hd2⟩)
  · obtain ⟨hs, _⟩ := h _ (List.mem_filter.mpr ⟨he ▸ mem_arcTo_of hd1, by simp [Kind.isName]⟩)
    rcases hs with hs | hs
    · exact absurd rfl hs
    · exact absurd hs (keep_hollow_x hx hxm)

/-- What names a package in the moved context, before it. -/
theorem PkgNames.arcUnroot {m1 m2 : Mem} {Γ1 Γ2 : Ctx} {E : Entry} {v : Val} {i : Nat}
    (hc : ∀ D, CleanDeps Γ1 (D.map (Dep.arcTo y x)) → CleanDeps Γ2 D)
    (hmem : ∀ r T t c d es, m1.st r = some ⟨true, some T⟩ → Sub (.node t c d es) T →
      ∃ r' T', m2.st r' = some ⟨true, some T'⟩ ∧ Sub (.node t c d es) T')
    (h : PkgNames m1 Γ1 (E.arcTo y x) v i) : PkgNames m2 Γ2 E v i := by
  simp only [PkgNames, Entry.arcTo_mode, Entry.arcTo_path, Entry.arcTo_held] at h
  rcases h with ⟨hm, hcl, hv⟩ | ⟨hm, hcl, hv⟩ | ⟨hm, hcl, c, r, T, t, d, es, hb, hT, hsn, hvn⟩ | ⟨hm, hcl, hv⟩
  · exact Or.inl ⟨hm, hc _ hcl, hv⟩
  · exact Or.inr (Or.inl ⟨hm, hc _ (by simpa [List.map_append] using hcl), hv⟩)
  · obtain ⟨r', T', h1, h2⟩ := hmem r T t c d es hT hsn
    exact Or.inr (Or.inr (Or.inl ⟨hm, hc _ hcl, c, r', T', t, d, es, hb, h1, h2, hvn⟩))
  · exact Or.inr (Or.inr (Or.inr ⟨hm, hc _ hcl, hv⟩))

/-- A hollow root after the move is hollow before: a borrowed parameter's
    entry is as it was. -/
theorem Hollow.ofArcKeep (hown : OwnersLive Γ [y])
    (hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.arcTo y x = E0) {r : Var}
    (h : Hollow (arcKeepCtx y x Γ t) r) : Hollow Γ r := by
  induction h with
  | @rootb p Ep hp hm _ ih =>
    rcases arcKeepCtx_get hp with ⟨_, rfl⟩ | ⟨_, hpy, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [arcOwnE] at hm
    · obtain ⟨Ew, h1, _, h3, _⟩ := hown y (by simp)
      rw [← hpy, h0] at h1; cases h1; simp [h3] at hm
    · have he := hrb p E0 h0 (by simpa using hm)
      rw [he] at ih hm
      exact .rootb h0 hm ih

/-- A clean root after the move, other than `x`, is clean before. -/
theorem Clean.ofArcKeep (hwf : CtxWF Γ) (hrl : ∀ p E, Γ p = some E → E.mode = .rootb → E.live = true)
    (hx : Γ x = none) (hown : OwnersLive Γ [y])
    (hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.arcTo y x = E0) {r : Var}
    (h : Clean (arcKeepCtx y x Γ t) r) (hrx : r ≠ x) : Clean Γ r := by
  induction h with
  | @own r Er hr ho =>
    rcases arcKeepCtx_get hr with ⟨h, _⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · exact absurd h hrx
    · exact .own h0 ho
    · exact .own h0 (by simpa using ho)
  | @rootb p Ep hp hm hsh _ ih =>
    rcases arcKeepCtx_get hp with ⟨_, rfl⟩ | ⟨_, hpy, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [arcOwnE] at hm
    · obtain ⟨Ew, h1, _, h3, _⟩ := hown y (by simp)
      rw [← hpy, h0] at h1; cases h1; simp [h3] at hm
    · have he := hrb p E0 h0 (by simpa using hm)
      rw [he] at ih hm hsh
      refine .rootb h0 hm (fun d hd => (hsh d hd).imp id (Hollow.ofArcKeep hown hrb)) (fun d hd => ih d hd ?_)
      obtain ⟨Er, hr, _⟩ := hwf.live p E0 h0 (hrl p E0 h0 hm) (Or.inr hm) d.root
        (List.mem_map_of_mem (by simp [Entry.vdeps, hm, Mode.ownSlot, (List.mem_filter.mp hd).1]))
      exact fun h => by rw [h, hx] at hr; cases hr

end

/-- AGORA-1177: **the invariant holds after `letv x (arcNew t y)` with every
    view of the moved owner kept, a share of `x` now**. `hk` is the
    invariant of the context the move-and-kill typing gives
    (`RhsT.arcNew`, `KillCtx`): the store's own facts, and `x`'s and `y`'s.
    Every other binding is as it was, its dependencies on `y` re-rooted at
    `x`'s share (`ArcMoved`): those the kills ended are live again, valid
    in the store after the move. -/
theorem MInv.arcKeep {m m' : Mem} {Γ K : Ctx} {y x : Var} {k : Nat} {V : Val} {t : Ty}
    (hi : MInv m Γ) (hK : KillCtx Γ K [y]) (hk : MInv m' (setE K x (arcOwnE t)))
    (hmv : ArcMoved m m' y x k V t) (hown : OwnersLive Γ [y])
    (hyn : ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ y) :
    MInv m' (arcKeepCtx y x Γ t) := by
  have hxy : x ≠ y := hmv.yne
  have hx : Γ x = none := by
    have := hi.dom x; rw [hmv.wnone] at this; cases h : Γ x <;> simp_all
  obtain ⟨Ey, hy, _, hym, _⟩ := hown y (by simp)
  have hkx : (setE K x (arcOwnE t)) x = some (arcOwnE t) := by simp [setE]
  have hkK : ∀ v, v ≠ x → (setE K x (arcOwnE t)) v = K v := fun v h => by simp [setE, upd_ne _ _ h]
  have hkw : (setE K x (arcOwnE t)) y = some { Ey with live := false, dtor := false } := by
    obtain ⟨Ew, h1, h2⟩ := hK.dead y (by simp)
    rw [hy] at h1; cases h1
    rw [hkK y (Ne.symm hxy), h2]
  have hkv : ∀ v E0, v ≠ x → v ≠ y → Γ v = some E0 →
      ∃ E, (setE K x (arcOwnE t)) v = some E ∧ KilledFrom [y] E0 E := by
    intro v E0 hvx hvy h0
    rcases hK.rest v (by simpa using hvy) with ⟨h1, _⟩ | ⟨E1, E, h1, h2, hkf⟩
    · rw [h0] at h1; cases h1
    · rw [h0] at h1; cases h1
      exact ⟨E, by rw [hkK v hvx, h2], hkf⟩
  have hst : ∀ v, v ≠ x → v ≠ y → m'.st v = m.st v := fun v h1 h2 => hmv.other v h2 h1
  have hkE : ∀ E0 E : Entry, KilledFrom [y] E0 E → E.ty = E0.ty ∧ E.mode = E0.mode ∧
      E.path = E0.path ∧ E.held = E0.held ∧ E.dbind = E0.dbind ∧ E.dtor = E0.dtor := by
    intro E0 E h; rcases h.1 with rfl | ⟨rfl, _⟩ <;> exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
  have hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.arcTo y x = E0 := by
    intro v E0 h0 hm
    have hvx : v ≠ x := fun h => by rw [h, hx] at h0; cases h0
    have hvy : v ≠ y := fun hv => by rw [hv, hy] at h0; cases h0; rw [hym] at hm; cases hm
    obtain ⟨E, hE, hkf⟩ := hkv v E0 hvx hvy h0
    have hl := hk.rootbLive v E hE (by rw [(hkE E0 E hkf).2.1]; exact hm)
    have hnd := hkf.2 hl (Or.inr hm)
    apply Entry.arcTo_of_not
    apply Entry.hitsMem_false
    intro d hd hr
    exfalso
    exact hnd d (by simpa [Entry.vdeps, hm, Mode.ownSlot] using hd) (by simp [hr])
  have hkwo : ∀ w ∈ [y], ∃ Ew, (setE K x (arcOwnE t)) w = some Ew ∧ Ew.mode.ownSlot = true := by
    intro w hw
    rw [List.mem_singleton] at hw; subst hw
    exact ⟨_, hkw, by simp [hym, Mode.ownSlot]⟩
  have hfree : ∀ i, PkgFreeId m i → PkgFreeId m' i := by
    intro i hf r T0 hr
    by_cases hrx : r = x
    · rw [hrx, hmv.wval] at hr; cases hr
      intro fs te ms ev cs hs; cases hs
    by_cases hry : r = y
    · rw [hry, hmv.yempty] at hr; cases hr
    · rw [hst r hrx hry] at hr; exact hf r T0 hr
  have hcle : CleanLe (arcKeepCtx y x Γ t) (setE K x (arcOwnE t)) :=
    CleanLe.of_entries fun v E' hv => by
      rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
      · exact ⟨_, hkx, rfl, fun _ => ⟨rfl, rfl⟩⟩
      · rw [hvy, hy] at h0; cases h0
        exact ⟨_, by rw [hvy]; exact hkw, rfl, fun _ => ⟨rfl, rfl⟩⟩
      · obtain ⟨E, hE, hkf⟩ := hkv v E0 hvx hvy h0
        refine ⟨_, hE, by simp [(hkE E0 E hkf).2.1], fun hm => ?_⟩
        rw [(hkE E0 E hkf).2.1] at hm
        rw [hrb v E0 h0 hm, (hkE E0 E hkf).2.2.1, (hkE E0 E hkf).2.2.2.1]; exact ⟨rfl, rfl⟩
  refine
    { dom := fun v => ?_
      slot := fun v E hv => ?_
      heap := hk.heap
      nvSt := hk.nvSt
      noInout := fun v E b hv => ?_
      noRegion := fun v E hv => ?_
      noDyn := fun v E hv => ?_
      wf := hi.wf.arcKeep hx
      noSelf := hi.noSelf.arcKeep hi.wf hx ⟨Ey, hy⟩
      rootbLive := fun p E hp hm => ?_
      rootbLt := fun p E hp hm => ?_
      names := hi.names.arcKeep hx hyn
      fresh := hi.fresh.arcKeep hx
      held := fun v E sl T0 hv hl hsl hT => ?_
      pkgs := hk.pkgs
      noPkg := fun v E sl T0 hv hsl hT => ?_
      armed := fun v E sl hv hsl => ?_
      shares := fun v E sl T0 hv hsl hso hT => ?_
      blocks := hk.blocks
      pkgFree := fun v E o vv hv hl hs i hn => ?_
      selfOwn := fun v E T hv hT ho => ?_ }
  · rw [← hk.dom v]
    by_cases hvx : v = x
    · rw [hvx, arcKeepCtx_x, hkx]
    by_cases hvy : v = y
    · rw [hvy, arcKeepCtx_y (Ne.symm hxy), hy, hkw]; rfl
    · rw [arcKeepCtx_ne hvx hvy]
      cases h0 : Γ v with
      | none =>
        rcases hK.rest v (by simpa using hvy) with ⟨_, h2⟩ | ⟨E1, _, h1, _⟩
        · rw [hkK v hvx, h2]; rfl
        · rw [h0] at h1; cases h1
      | some E0 => obtain ⟨E, hE, _⟩ := hkv v E0 hvx hvy h0; rw [hE]; rfl
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.slot _ _ hkx
    · subst hvy; rw [hy] at h0; cases h0; exact hk.slot _ _ hkw
    · obtain ⟨sl, hsl, hok, hso⟩ := hi.slot v E0 h0
      exact ⟨sl, by rw [hst v hvx hvy]; exact hsl, by simpa using hok, hmv.slotOK hso⟩
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noInout _ _ b hkx
    · subst hvy; rw [hy] at h0; cases h0; exact hk.noInout _ _ b hkw
    · simpa using hi.noInout v E0 b h0
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noRegion _ _ hkx
    · subst hvy; rw [hy] at h0; cases h0; exact hk.noRegion _ _ hkw
    · simpa using hi.noRegion v E0 h0
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noDyn _ _ hkx
    · subst hvy; rw [hy] at h0; cases h0; exact hk.noDyn _ _ hkw
    · simpa using hi.noDyn v E0 h0
  · rcases arcKeepCtx_get hp with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.rootbLive _ _ hkx hm
    · subst hvy; rw [hy] at h0; cases h0; exact hk.rootbLive _ _ hkw hm
    · simpa using hi.rootbLive p E0 h0 (by simpa using hm)
  · rcases arcKeepCtx_get hp with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.rootbLt _ _ hkx hm
    · subst hvy; rw [hy] at h0; cases h0; exact hk.rootbLt _ _ hkw hm
    · have hm' : E0.mode = .rootb := by simpa using hm
      rw [hrb p E0 h0 hm']; exact hi.rootbLt p E0 h0 hm'
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.held _ _ sl T0 hkx hl hsl hT
    · subst hvy; rw [hy] at h0; cases h0; exact hk.held _ _ sl T0 hkw hl hsl hT
    · rw [Entry.arcTo_held]
      exact (hi.held v E0 sl T0 h0 (by simpa using hl) (by rw [← hst v hvx hvy]; exact hsl) hT).arcTo y x
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noPkg _ _ sl T0 hkx hsl hT
    · subst hvy; rw [hy] at h0; cases h0; exact hk.noPkg _ _ sl T0 hkw hsl hT
    · intro hf; exact hi.noPkg v E0 sl T0 h0 (by rw [← hst v hvx hvy]; exact hsl) hT (by simpa using hf)
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.armed _ _ sl hkx hsl
    · subst hvy; rw [hy] at h0; cases h0; exact hk.armed _ _ sl hkw hsl
    · intro hdb ho T0 hT
      obtain ⟨h1, h2⟩ := hi.armed v E0 sl h0 (by rw [← hst v hvx hvy]; exact hsl) (by simpa using hdb)
        (by simpa using ho) T0 hT
      exact ⟨by simpa using h1, by rw [Entry.arcTo_held, Entry.arcTo_ty]; exact hmv.viewsOK h2⟩
  · rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.shares _ _ sl T0 hkx hsl hso hT
    · subst hvy; rw [hy] at h0; cases h0; exact hk.shares _ _ sl T0 hkw hsl hso hT
    · obtain ⟨E, hE, hkf⟩ := hkv v E0 hvx hvy h0
      have := hk.shares v E sl T0 hE hsl hso hT
      rw [(hkE E0 E hkf).1] at this; simpa using this
  · have hn0 := hn.mono hcle
    rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.pkgFree _ _ o vv hkx hl hs i hn0
    · subst hvy; rw [hy] at h0; cases h0; exact hk.pkgFree _ _ o vv hkw hl hs i hn0
    · obtain ⟨E, hE, hkf⟩ := hkv v E0 hvx hvy h0
      obtain ⟨hty, hmo, hpa, hhe, hdb, _⟩ := hkE E0 E hkf
      have hmem0 : ∀ r T t c d es, m'.st r = some ⟨true, some T⟩ → Sub (.node t c d es) T →
          ∃ r' T', m'.st r' = some ⟨true, some T'⟩ ∧ Sub (.node t c d es) T' :=
        fun r T _ _ _ _ hr hs => ⟨r, T, hr, hs⟩
      by_cases hal : Alive E
      · refine hk.pkgFree v _ o vv hE hal hs i ?_
        have hn1 : PkgNames m' _ E0 vv i :=
          PkgNames.arcUnroot (fun D hD => CleanDeps.arcUnroot hkx rfl hD) hmem0 hn0
        rcases hn1 with ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ <;>
          simp only [← hmo, ← hpa, ← hhe] at hm hc
        · exact Or.inl ⟨hm, hc, hv⟩
        · exact Or.inr (Or.inl ⟨hm, hc, hv⟩)
        · exact Or.inr (Or.inr (Or.inl ⟨hm, hc, hv⟩))
        · exact Or.inr (Or.inr (Or.inr ⟨hm, hc, hv⟩))
      · -- revived: live before, ended by a kill
        have hl0 : E0.live = true := by
          rcases hl with hl | ⟨hdb', hos⟩
          · simpa using hl
          · exact absurd (Or.inr ⟨by rw [hdb]; simpa using hdb', by rw [hmo]; simpa using hos⟩) hal
        have hkl : E.live = false := by
          cases h : E.live
          · rfl
          · exact absurd (Or.inl h) hal
        have hnt : E0.ty ≠ .int ∨ E0.mode = .rootb := by
          rcases hkf.1 with rfl | ⟨_, hn⟩
          · rw [hl0] at hkl; cases hkl
          · exact hn
        have hD : ∀ D, D ⊆ E0.vdeps → CleanDeps (arcKeepCtx y x Γ t) (D.map (Dep.arcTo y x)) →
            CleanDeps Γ D := by
          intro D hsub hc d hd
          obtain ⟨hd1, hd2⟩ := List.mem_filter.mp hd
          rcases Dep.arcTo_cases y x d with ⟨he, _⟩ | ⟨_, hnm, he⟩
          · obtain ⟨hs, hcl⟩ := hc d (List.mem_filter.mpr ⟨he ▸ mem_arcTo_of hd1, hd2⟩)
            obtain ⟨Er, hEr, _⟩ := hi.wf.live v E0 h0 hl0 hnt d.root (List.mem_map_of_mem (hsub hd1))
            have hrx : d.root ≠ x := fun h => by rw [h, hx] at hEr; cases hEr
            exact ⟨hs.imp id (Hollow.ofArcKeep hown hrb), Clean.ofArcKeep hi.wf hi.rootbLive hx hown hrb hcl hrx⟩
          · obtain ⟨hs, _⟩ := hc _ (List.mem_filter.mpr ⟨he ▸ mem_arcTo_of hd1, by simp [Kind.isName]⟩)
            rcases hs with hs | hs
            · exact absurd rfl hs
            · exact absurd hs (keep_hollow_x arcKeepCtx_x rfl)
        refine hfree i (hi.pkgFree v E0 o vv h0 (Or.inl hl0) (by rw [← hst v hvx hvy]; exact hs) i ?_)
        have hmem : ∀ r T0 t c d es, m'.st r = some ⟨true, some T0⟩ → Sub (.node t c d es) T0 →
            ∃ r' T', m.st r' = some ⟨true, some T'⟩ ∧ Sub (.node t c d es) T' := by
          intro r T0 t c d es hr hsn
          by_cases hrx : r = x
          · rw [hrx, hmv.wval] at hr; cases hr; cases hsn
          by_cases hry : r = y
          · rw [hry, hmv.yempty] at hr; cases hr
          · rw [hst r hrx hry] at hr; exact ⟨r, T0, hr, hsn⟩
        simp only [PkgNames, Entry.arcTo_mode, Entry.arcTo_path, Entry.arcTo_held] at hn
        rcases hn with ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, c, r, T0, t, d, es, hb, hT, hsn, hvn⟩ | ⟨hm, hc, hv⟩
        · have hnos : E0.mode.ownSlot = false := by rcases hm with h | h <;> simp [h, Mode.ownSlot]
          exact Or.inl ⟨hm, hD _ (fun d h => by simp [Entry.vdeps, hnos, h]) hc, hv⟩
        · have hnos : E0.mode.ownSlot = false := by rcases hm with h | h <;> simp [h, Mode.ownSlot]
          exact Or.inr (Or.inl ⟨hm, hD _ (fun d h => by simpa [Entry.vdeps, hnos] using h)
            (by simpa [List.map_append] using hc), hv⟩)
        · obtain ⟨r', T', h1, h2⟩ := hmem r T0 t c d es hT hsn
          exact Or.inr (Or.inr (Or.inl ⟨hm, hD _ (fun d h => by simp [Entry.vdeps, h]) hc, c, r', T', t, d,
            es, hb, h1, h2, hvn⟩))
        · exact Or.inr (Or.inr (Or.inr ⟨hm, hD _ (fun d h => by simp [Entry.vdeps, h]) hc, hv⟩))
  · -- AGORA-1179: `x`'s tree is the context's; `y` holds none; any other
    -- holds the views of its own tree it held
    rcases arcKeepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.selfOwn _ _ T hkx hT ho
    · rw [hvy, hmv.yempty] at hT; cases hT
    · rw [hst v hvx hvy] at hT
      refine hi.selfOwn v E0 T h0 hT ?_
      have hlv : (E0.arcTo y x).live = E0.live ∧ (E0.arcTo y x).dbind = E0.dbind := by
        unfold Entry.arcTo; split <;> exact ⟨rfl, rfl⟩
      rw [hlv.1, hlv.2] at ho
      rcases ho with ⟨hl, hof⟩ | hdb
      · refine Or.inl ⟨hl, fun d hd hk' hr => hof d ?_ hk' hr⟩
        unfold Entry.arcTo; split
        · exact List.mem_map.mpr ⟨d, hd, by unfold Dep.arcTo; rw [ite_eq_right (fun h => hvy (hr ▸ h.1))]⟩
        · exact hd
      · exact Or.inr hdb

/-- AGORA-1177: `letak`'s move and kill is `RhsT.arcNew`'s: `y` an owner
    moved whole into the block, its binding dead. -/
theorem RhsT.keepArc {Γ : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty}
    (hy : Γ y = some Ey) (hys : MoveOKs Γ F [y]) (hty : Ey.ty = t)
    (hpl : ArcPay y Ey t) (hnc : t.hasCell = false) (hng : t.hasGuard = false) :
    ∃ K, RhsT Γ F (.arcNew t y) (arcOwnE t) K ∧ KillCtx Γ K [y] := by
  obtain ⟨Ey', hy', hyl, hym, hyo, hyd, hyF, hyend, _⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  have hK1 : KillCtx Γ (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) [y] :=
    (KillCtx.nil Γ).snoc hy (by simp)
  refine ⟨_, ?_, hK1⟩
  have hdf : t.dtorFree = true := by
    have := Ty.holdsDtor_eq_not_free t; rw [← hty, hyd] at *; simpa using this.symm
  subst hty
  rcases hpl with ⟨hfn, ⟨hv, hyof⟩ | ⟨hdf', hna, has⟩⟩
  · exact RhsT.arcNew hy hyl rfl (Or.inl hdf) ⟨hv, hfn⟩ hnc hng (.move hyo hym hyF hyend.1 hyend.2.1 hyof)
  · exact RhsT.arcNewS hy hyl rfl hym hyo hyF hyend.1 hyend.2.1 hdf' hfn hnc hng hna has

/-- **The invariant after `letv x (arcNew t y)`, `y` an owner moved whole
    into a new block, with every view of `y` kept as a share of `x`.** -/
theorem MInv.arcKeepStep {m m1 : Mem} {Γ : Ctx} {F : List Var} {x y : Var} {Ey : Entry} {t : Ty}
    {v : Val} {o : Bool}
    (hi : MInv m Γ) (hanch : RootbAnch Γ F) (hno : ∀ w ∈ (Rhs.arcNew t y).vars, w ∉ F → NoHeld Γ w)
    (hy : Γ y = some Ey) (hys : MoveOKs Γ F [y]) (hty : Ey.ty = t)
    (hpl : ArcPay y Ey t) (hnc : t.hasCell = false) (hng : t.hasGuard = false)
    (hx : Γ x = none) (hxn : x < m.nv) (he : EvalR m (.arcNew t y) (.ok v o m1)) :
    MInv (m1.set x ⟨o, some v⟩) (arcKeepCtx y x Γ t) := by
  obtain ⟨Ey', hy', _, hym, _⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  obtain ⟨K, hr, hK⟩ := RhsT.keepArc hy hys hty hpl hnc hng
  obtain ⟨post, out⟩ := rhs_pres hi hanch hr he hno
  have hown := hys.owners
  have hxy : x ∉ [y] := hown.not_mem hx
  have hx1 : K x = none := by
    rcases hK.rest x hxy with ⟨_, h⟩ | ⟨E0, _, h0, _⟩
    · exact h
    · rw [hx] at h0; cases h0
  have hxn1 : x < m1.nv := by rw [post.nv]; exact hxn
  have hk := post.inv.add hx1 hxn1 out (fun h => by simp [arcOwnE] at h)
    (fun h => by simp [arcOwnE] at h) (fun h => by simp [arcOwnE] at h)
  have hyx : y ≠ x := fun h => hxy (by rw [← h]; simp)
  have hmx : m.st x = none := by
    have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
  obtain ⟨sly, hsly, _, hsoy⟩ := hi.slotS y Ey hy (hi.noDyn y Ey hy)
  have hyown : sly.own = true := by rw [hsoy.1, hym]; rfl
  cases he with
  | arcNew htk hfr =>
  cases htk with
  | bor hb => rw [hsly] at hb; cases hb; simp at hyown
  | own hb =>
  rename_i V
  rw [hsly] at hb; cases hb
  have hwf : WFv t _ := hty ▸ (hsoy.2.1 (by rw [hym]; rfl)).2.1 _ rfl
  refine MInv.arcKeep (k := (m.set y ⟨true, none⟩).nid) (V := V) hi hK hk ?_ hown (hys.names y (by simp))
  exact
    { blk := fun j bl hj => by
        have hne : j ≠ (m.set y ⟨true, none⟩).nid := fun h => by
          rw [h] at hj; simp only [Mem.set] at hfr hj; rw [hfr] at hj; cases hj
        simp only [Mem.set] at hne ⊢; rw [upd_ne _ _ hne]; exact hj
      knew := by simp [Mem.set]
      other := fun r h1 h2 => by simp [Mem.set, upd_ne _ _ h1, upd_ne _ _ h2]
      yne := fun h => hyx h.symm
      wnone := hmx
      yempty := by simp [Mem.set, upd_ne _ _ hyx]
      yval := hsly
      wval := by simp [Mem.set]
      nocell := fun c => hwf.noCell_hasCell hnc }

section
variable {Γ : Ctx} {y x : Var}

/-- `arcPre` gives no `letd` binding a new view in memory: one depending on
    `y` in memory is none (`DbindSafe`), so none is re-rooted. -/
theorem DKeep.arcPre (hds : DbindSafe Γ y) : DKeep Γ (arcPre y x Γ) [] := by
  intro v E' hv hdb hos hn _
  unfold A2.arcPre at hv
  by_cases hvy : v = y
  · rw [ite_eq_left hvy] at hv
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hv
    exact ⟨E0, h0, hdb, hos, hn, fun d hd _ => by simpa [Entry.vdeps] using hd⟩
  · rw [ite_eq_right hvy] at hv
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hv
    simp only [Entry.arcTo_dbind, Entry.arcTo_mode, Entry.arcTo_ty] at hdb hos hn
    refine ⟨E0, h0, hdb, hos, hn, fun d hd hnm => ?_⟩
    rw [Entry.arcTo_vdeps] at hd
    rcases arcTo_mem_cases hd with ⟨hd, _⟩ | ⟨_, e, he, hey, hen⟩
    · exact hd
    · exact absurd hey (hds v E0 h0 hdb hos hn e he hen)

/-- ... and keeps every one. -/
theorem DStay.arcPre : DStay Γ (arcPre y x Γ) [] := by
  intro v E hv hd hos _
  by_cases hvy : v = y
  · refine ⟨{ E with live := false, dtor := false }, ?_, hd, hos⟩
    show (if v = y then _ else _) = _
    rw [ite_eq_left hvy, hv]; rfl
  · refine ⟨E.arcTo y x, ?_, by simpa using hd, by simpa using hos⟩
    show (if v = y then _ else _) = _
    rw [ite_eq_right hvy, hv]; rfl

end

end A2

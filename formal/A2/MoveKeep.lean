module

public import A2.Steps

@[expose] public section

/-! # AGORA-1173: what a moved owner's views land in, after the move

A move of `y`'s owned value into a fresh owner `w`, as a part of `w`'s value
(a literal's field), keeps every block where it was. So whatever a
dependency rooted at `y` validated (a view, a handle, a share) is validated
by the same dependency rooted at `w` (`Dep.moveTo`): `RootNode` reads an
owned root through `Top`, which descends through a pair's fields. Every
other root reaches what it reached before. See `A2/MOVE_KEEP_DESIGN.md`. -/

namespace A2

/-- AGORA-1173: `m'` is `m` with `y`'s owned value moved into the fresh
    owner `w` as a part of its value (a literal's field): the blocks as they
    were, every other slot as it was. -/
structure MovedInto (m m' : Mem) (y w : Var) (T T' : Val) : Prop where
  blk : m'.blk = m.blk
  other : ∀ r, r ≠ y → r ≠ w → m'.st r = m.st r
  yne : y ≠ w
  wnone : m.st w = none
  yempty : m'.st y = some ⟨true, none⟩
  yval : m.st y = some ⟨true, some T⟩
  wval : m'.st w = some ⟨true, some T'⟩
  top : ∀ n, Top n T → Top n T'

theorem MovedInto.sub {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T') : Sub T T' :=
  (h.top _ (.refl _)).sub

/-- A node an owned tree of `m` holds is held by one of `m'`. -/
theorem MovedInto.owned {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T') {x : Var} {t n : Val}
    (hx : m.st x = some ⟨true, some t⟩) (hs : Sub n t) :
    ∃ x' t', m'.st x' = some ⟨true, some t'⟩ ∧ Sub n t' := by
  by_cases hxy : x = y
  · subst hxy; rw [h.yval] at hx; cases hx
    exact ⟨w, T', h.wval, hs.trans h.sub⟩
  · by_cases hxw : x = w
    · subst hxw; rw [h.wnone] at hx; cases hx
    · exact ⟨x, t, by rw [h.other x hxy hxw]; exact hx, hs⟩

theorem MovedInto.nodeAt {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T') {c : Nat} {n : Val}
    (hn : NodeAt m c n) : NodeAt m' c n := by
  rcases hn with ⟨x, t, hx, hs, he⟩ | ⟨k, bl, hk, hs, he⟩
  · obtain ⟨x', t', hx', hs'⟩ := h.owned hx hs
    exact .inl ⟨x', t', hx', hs', he⟩
  · exact .inr ⟨k, bl, by rw [h.blk]; exact hk, hs, he⟩

theorem MovedInto.dataAtM {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T') {d : Nat} {n : Val}
    (hn : DataAtM m d n) : DataAtM m' d n := by
  rcases hn with ⟨x, t, hx, hs, he⟩ | ⟨k, bl, hk, hs, he⟩
  · obtain ⟨x', t', hx', hs'⟩ := h.owned hx hs
    exact .inl ⟨x', t', hx', hs', he⟩
  · exact .inr ⟨k, bl, by rw [h.blk]; exact hk, hs, he⟩

/-- **What a root reaches, its new root reaches**: `y`'s nodes through `w`,
    any other root's as before. -/
theorem MovedInto.rootNode {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T') {r : Var} {n : Val}
    (hn : RootNode m r n) : RootNode m' (if r = y then w else r) n := by
  by_cases hry : r = y
  · subst hry
    simp only [↓reduceIte]
    rcases hn with ⟨T0, hT, htop⟩ | ⟨v, c, hv, _⟩ | ⟨v, d, o, l, hv, _⟩ | ⟨v, k, q, hv, _⟩ | ⟨v, k, hv, _⟩
    · rw [h.yval] at hT; cases hT
      exact .inl ⟨T', h.wval, h.top _ htop⟩
    all_goals (rw [h.yval] at hv; cases hv)
  · simp only [hry, ↓reduceIte]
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

theorem MovedInto.shReach {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T')
    {r : Var} {k : Nat} (hk : ShReach m r k) : ShReach m' (if r = y then w else r) k := by
  induction hk with
  | node hn hs => exact .node (h.rootNode hn) hs
  | pay _ hb hs ih => exact .pay ih (by rw [h.blk]; exact hb) hs

theorem MovedInto.rootMem {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T')
    {r : Var} (hr : RootMem m r) : RootMem m' (if r = y then w else r) := by
  rcases hr with ⟨o, ho⟩ | ⟨n0, hn⟩
  · by_cases hry : r = y
    · subst hry; simp only [↓reduceIte]; exact Or.inl ⟨_, h.wval⟩
    · simp only [hry, ↓reduceIte]
      have hrw : r ≠ w := by intro hrw; subst hrw; rw [h.wnone] at ho; cases ho
      exact Or.inl ⟨o, by rw [h.other r hry hrw]; exact ho⟩
  · exact Or.inr ⟨n0, h.rootNode hn⟩

theorem MovedInto.inPayOf {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T')
    {r : Var} {n : Val} (hn : InPayOf m r n) : InPayOf m' (if r = y then w else r) n := by
  obtain ⟨k, bl, hk, hs, hr⟩ := hn
  exact ⟨k, bl, by rw [h.blk]; exact hk, hs, h.shReach hr⟩

theorem Dep.moveTo_of_notName {y x : Var} {d : Dep} (h : d.kind.isName = false) :
    d.moveTo y x = ⟨if d.root = y then x else d.root, d.kind⟩ := by
  unfold Dep.moveTo
  by_cases hr : d.root = y <;> simp [hr, h]

/-- **What lands through a dependency lands through it re-rooted.** -/
theorem MovedInto.landed {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T')
    {d : Dep} {n : Val} (hl : Landed m d n) : Landed m' (d.moveTo y w) n := by
  rw [Dep.moveTo_of_notName hl.notName]
  rcases hl with ⟨n0, hn, hla⟩ | ⟨hk, hr, hp⟩
  · exact .inl ⟨n0, h.rootNode hn, hla⟩
  · exact .inr ⟨hk, h.rootMem hr, h.inPayOf hp⟩

theorem MovedInto.arcLanded {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T')
    {d : Dep} {n : Val} (hl : ArcLanded m d n) : ArcLanded m' (d.moveTo y w) n := by
  have hnm : d.kind.isName = false := by
    rcases hl with ⟨_, _, hla⟩ | ⟨hk, _, _⟩
    · exact lands_notName hla
    · rw [hk]; rfl
  rw [Dep.moveTo_of_notName hnm]
  rcases hl with ⟨n0, hn, hla⟩ | ⟨hk, hr, hp⟩
  · exact .inl ⟨n0, h.rootNode hn, hla⟩
  · exact .inr ⟨hk, h.rootMem hr, fun k hs => h.shReach (hp k hs)⟩

theorem MovedInto.viewAt {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T')
    {d : Dep} {a o l : Nat} {t : Ty} (hv : ViewAt m d a o l t) : ViewAt m' (d.moveTo y w) a o l t := by
  obtain ⟨c, es, hk, hl, hle, hw⟩ := hv
  refine ⟨c, es, ?_, h.landed hl, hle, hw⟩
  rw [Dep.moveTo_of_notName hl.notName]; exact hk

theorem MovedInto.viewsOK {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T')
    {τ : Ty} {V : Val} {H : List Dep} (hv : ViewsOK m τ V H) : ViewsOK m' τ V (rootTo y w H) := by
  intro s v hin
  obtain ⟨a, o, l, rfl, hvo⟩ := hv s v hin
  refine ⟨a, o, l, rfl, ?_⟩
  rcases hvo with ⟨dep, hdep, hva⟩ | hs
  · exact .inl ⟨dep.moveTo y w, mem_rootTo_of hdep, h.viewAt hva⟩
  · exact .inr (hs.of_blk h.blk)

theorem ownWriter_moveTo (cs : List (Var × PMode × Ty)) (y x : Var) (d : Dep) :
    ownWriter cs (d.moveTo y x) = ownWriter cs d := by
  unfold Dep.moveTo
  split
  · rename_i h
    obtain ⟨_, hn⟩ := h
    obtain ⟨r, k⟩ := d
    cases k <;> simp_all [ownWriter, Kind.bound, Kind.isName]
  · rfl

theorem rootTo_envDeps (cs : List (Var × PMode × Ty)) (y x : Var) (H : List Dep) :
    rootTo y x (envDeps cs H) = envDeps cs (rootTo y x H) := by
  simp only [rootTo, envDeps, List.filter_map]
  congr 1
  exact List.filter_congr (fun d _ => by simp [Function.comp, ownWriter_moveTo])

theorem NamesIn.rootTo {V : Val} {H : List Dep} (h : NamesIn V H) (y x : Var) : NamesIn V (A2.rootTo y x H) := by
  intro c hc
  have := mem_rootTo_of (y := y) (x := x) (h c hc)
  rwa [Dep.moveTo_name (by rfl)] at this

theorem MovedInto.hrefAt {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T')
    {d : Dep} {c : Nat} {t : Ty} {H : List Dep} (hv : HrefAt m d c t H) :
    HrefAt m' (d.moveTo y w) c t (rootTo y w H) := by
  obtain ⟨a, es, hl, hw, hvs, hn, hs⟩ := hv
  exact ⟨a, es, h.landed hl, hw, h.viewsOK hvs, hn.rootTo y w, by unfold SharesOK; rw [h.blk]; exact hs⟩

theorem MovedInto.cellLanded {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T')
    {d : Dep} {k : Nat} (hl : CellLanded m d k) : CellLanded m' (d.moveTo y w) k := by
  have := h.landed hl.landed
  obtain ⟨n0, hn, hla⟩ := hl
  rw [Dep.moveTo_of_notName (lands_notName hla)]
  exact ⟨n0, h.rootNode hn, hla⟩

/-- **A value valid through its dependencies is valid through them
    re-rooted** at the owner the move went to. -/
theorem MovedInto.valOK {m m' : Mem} {y w : Var} {T T' : Val} (h : MovedInto m m' y w T T')
    {τ : Ty} {V : Val} {P H : List Dep} (hv : ValOK m τ V P H) :
    ValOK m' τ V (rootTo y w P) (rootTo y w H) := by
  induction hv with
  | int => exact .int
  | href hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .href ⟨_, mem_rootTo_of hd, h.hrefAt ha⟩
  | view hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .view ⟨_, mem_rootTo_of hd, h.viewAt ha⟩
  | sview hs => exact .sview (hs.of_blk h.blk)
  | pair _ _ iha ihb => rw [rootTo_append] at iha ihb; exact .pair iha ihb
  | inl _ ih => rw [rootTo_append] at ih; exact .inl ih
  | inr _ ih => rw [rootTo_append] at ih; exact .inr ih
  | pkg _ hq ih =>
    rw [rootTo_append, rootTo_envDeps] at ih; exact .pkg ih hq
  | arc hb hw hh hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .arc (by rw [h.blk]; exact hb) hw hh ⟨_, mem_rootTo_of hd, h.arcLanded ha⟩
  | rguard hb hw hh hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .rguard (by rw [h.blk]; exact hb) hw hh ⟨_, mem_rootTo_of hd, h.arcLanded ha⟩
  | lk hb hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .lk (by rw [h.blk]; exact hb) ⟨_, mem_rootTo_of hd, h.arcLanded ha⟩
  | cell hb hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .cell (by rw [h.blk]; exact hb) ⟨_, mem_rootTo_of hd, h.cellLanded ha⟩
  | dtor _ ih => exact .dtor ih

/-! ### The context after the move, and the invariant (AGORA-1173, step 2) -/

section
variable {Γ : Ctx} {y x : Var} {Ey : Entry} {tz : Ty} {H : List Dep}

theorem keepCtx_x : keepCtx y x Γ Ey tz H x = some (keepE Ey tz H) := by simp [keepCtx, keepPre, setE]

theorem keepCtx_y (hyx : y ≠ x) : keepCtx y x Γ Ey tz H y = some { Ey with live := false, dtor := false } := by
  simp [keepCtx, keepPre, setE, upd_ne _ _ hyx]

theorem keepCtx_ne {v : Var} (hvx : v ≠ x) (hvy : v ≠ y) : keepCtx y x Γ Ey tz H v = (Γ v).map (Entry.moveAll y x) := by
  simp [keepCtx, keepPre, setE, upd_ne _ _ hvx, upd_ne _ _ hvy, moveCtx]

/-- What `keepCtx` binds: `x`, `y`, or another binding moved. -/
theorem keepCtx_get (hyx : y ≠ x) {v : Var} {E : Entry} (h : keepCtx y x Γ Ey tz H v = some E) :
    (v = x ∧ E = keepE Ey tz H) ∨ (v = y ∧ E = { Ey with live := false, dtor := false }) ∨
      (v ≠ x ∧ v ≠ y ∧ ∃ E0, Γ v = some E0 ∧ E = E0.moveAll y x) := by
  by_cases hvx : v = x
  · subst hvx; rw [keepCtx_x] at h; cases h; exact Or.inl ⟨rfl, rfl⟩
  by_cases hvy : v = y
  · subst hvy; rw [keepCtx_y hyx] at h; cases h; exact Or.inr (Or.inl ⟨rfl, rfl⟩)
  rw [keepCtx_ne hvx hvy] at h
  obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
  exact Or.inr (Or.inr ⟨hvx, hvy, E0, h0, rfl⟩)

/-- A root bound in `Γ` is bound in `keepCtx` in the same mode. -/
theorem keepCtx_root (hyx : y ≠ x) (hy : Γ y = some Ey) (hx : Γ x = none) {r : Var} {Er : Entry}
    (hr : Γ r = some Er) : ∃ Er', keepCtx y x Γ Ey tz H r = some Er' ∧ Er'.mode = Er.mode := by
  have hrx : r ≠ x := fun h => by rw [h, hx] at hr; cases hr
  by_cases hry : r = y
  · subst hry; rw [hy] at hr; cases hr; exact ⟨_, keepCtx_y hyx, rfl⟩
  · exact ⟨Er.moveAll y x, by rw [keepCtx_ne hrx hry, hr, Option.map_some], rfl⟩

end

section
variable {Γ : Ctx} {y x : Var} {Ey : Entry} {tz : Ty} {H : List Dep}

theorem keepE_vdeps (Ey : Entry) (tz : Ty) : (keepE Ey tz H).vdeps = Ey.held ++ H := by
  simp [keepE, Entry.vdeps, Mode.ownSlot]

theorem own_vdeps {E : Entry} (h : E.mode = .own) : E.vdeps = E.held := by
  simp [Entry.vdeps, h, Mode.ownSlot]


/-- AGORA-1173: the context after the move is well formed: every root is
    bound as before, a root at `y` now at `x`. -/
theorem CtxWF.keep (hwf : CtxWF Γ) (hyx : y ≠ x) (hy : Γ y = some Ey) (hx : Γ x = none)
    (hyl : Ey.live = true) (hym : Ey.mode = .own) (hyt : Ey.ty ≠ .int) (hH : KeepH Γ y H) :
    CtxWF (keepCtx y x Γ Ey tz H) := by
  have hroot : ∀ r Er, Γ r = some Er → Er.mode.isRoot = true →
      ∃ Er', keepCtx y x Γ Ey tz H r = some Er' ∧ Er'.mode.isRoot = true := fun r Er hr hm => by
    obtain ⟨Er', h1, h2⟩ := keepCtx_root (tz := tz) hyx hy hx hr
    exact ⟨Er', h1, by rw [h2]; exact hm⟩
  have hxr : ∃ Er', keepCtx y x Γ Ey tz H x = some Er' ∧ Er'.mode.isRoot = true :=
    ⟨_, keepCtx_x, rfl⟩
  refine ⟨fun v E hv hl hn r hr => ?_, fun v E hv hdb hos hn d hd hnm => ?_, fun v E hv hd => ?_,
    fun v E hv hdb => ?_⟩
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · rw [keepE_vdeps] at hr
      unfold roots at hr; rw [List.map_append, List.mem_append] at hr
      rcases hr with hr | hr
      · obtain ⟨Er, h1, h2⟩ := hwf.live y Ey hy hyl (Or.inl hyt) r (by rw [own_vdeps hym]; exact hr)
        exact hroot r Er h1 h2
      · obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
        obtain ⟨_, Er, h1, h2⟩ := hH.2 d hd
        exact hroot _ Er h1 h2
    · simp at hl
    · rw [Entry.moveAll_vdeps] at hr
      rcases roots_rootTo hr with hr | rfl
      · obtain ⟨Er, h1, h2⟩ := hwf.live v E0 h0 hl hn r hr
        exact hroot r Er h1 h2
      · exact hxr
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepE] at hdb
    · obtain ⟨Er, h1, h2⟩ := hwf.dtor _ Ey hy hdb hos hn d (by simpa [Entry.vdeps] using hd) hnm
      exact hroot _ Er h1 h2
    · rw [Entry.moveAll_vdeps] at hd
      rcases rootTo_mem_cases hd with ⟨hd, _⟩ | ⟨hr, _, _⟩
      · obtain ⟨Er, h1, h2⟩ := hwf.dtor v E0 h0 hdb hos hn d hd hnm
        exact hroot _ Er h1 h2
      · rw [hr]; exact hxr
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepE] at hd
    · simp at hd
    · exact hwf.arm v E0 h0 hd
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepE] at hdb
    · exact hwf.view _ Ey hy hdb
    · exact hwf.view v E0 h0 hdb

end

section
variable {Γ : Ctx} {y x : Var} {Ey : Entry} {tz : Ty} {H : List Dep}

/-- AGORA-1173: a reach in the moved context from anything but `x` is one
    in `Γ`, ending at `y` where it ends at `x`. -/
theorem Reaches.ofKeep (hwf : CtxWF Γ) (hyx : y ≠ x) (hy : Γ y = some Ey) (hx : Γ x = none)
    (hyl : Ey.live = true) (hyt : Ey.ty ≠ .int) {a b : Var}
    (h : Reaches (keepCtx y x Γ Ey tz H) a b)
    (ha : a = y ∨ ∃ Ea, Γ a = some Ea ∧ Ea.live = true ∧ (Ea.ty ≠ .int ∨ Ea.mode = .rootb))
    (hax : a ≠ x) : Reaches Γ a (if b = x then y else b) := by
  induction h with
  | @dir a E d hv hd hnm =>
    rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨_, hay, E0, h0, rfl⟩
    · exact absurd rfl hax
    · have hd' : d ∈ Ey.vdeps := by simpa [Entry.vdeps] using hd
      obtain ⟨Er, hr, _⟩ := hwf.live _ Ey hy hyl (Or.inl hyt) d.root (List.mem_map_of_mem hd')
      have hrx : d.root ≠ x := fun h => by rw [h, hx] at hr; cases hr
      rw [ite_eq_right hrx]; exact .dir hy hd' hnm
    · obtain ⟨Ea, hEa, hal, han⟩ := ha.resolve_left hay
      rw [h0] at hEa; cases hEa
      rw [Entry.moveAll_vdeps] at hd
      rcases rootTo_mem_cases hd with ⟨hd, _⟩ | ⟨hr, hnm', hdy⟩
      · obtain ⟨Er, hr, _⟩ := hwf.live _ _ h0 hal han d.root (List.mem_map_of_mem hd)
        have hrx : d.root ≠ x := fun h => by rw [h, hx] at hr; cases hr
        rw [ite_eq_right hrx]; exact .dir h0 hd hnm
      · rw [ite_eq_left hr]; exact .dir h0 hdy hnm'
  | @thru a p b Ep h1 hp hm hl h2 ih1 ih2 =>
    have hpx : p ≠ x := fun h => by rw [h, keepCtx_x] at hp; cases hp; simp [keepE] at hm
    rcases keepCtx_get hyx hp with ⟨h, _⟩ | ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · exact absurd h hpx
    · simp at hl
    · have i1 := ih1 ha hax
      rw [ite_eq_right hpx] at i1
      exact .thru i1 h0 hm hl (ih2 (Or.inr ⟨E0, h0, hl, Or.inr hm⟩) hpx)

/-- ... and `x` reaches only what `y`, dead in it, reaches, or (AGORA-1174)
    a root of the view the literal holds, or what that root reaches. -/
theorem Reaches.keepX (hyx : y ≠ x) {a b : Var} (h : Reaches (keepCtx y x Γ Ey tz H) a b) (ha : a = x) :
    Reaches (keepCtx y x Γ Ey tz H) y b ∨
      ∃ d ∈ H, d.root = b ∨ ∃ Ep, keepCtx y x Γ Ey tz H d.root = some Ep ∧ Ep.mode = .rootb ∧
        Ep.live = true ∧ Reaches (keepCtx y x Γ Ey tz H) d.root b := by
  induction h with
  | @dir a E d hv hd hnm =>
    subst ha; rw [keepCtx_x] at hv; cases hv
    rw [keepE_vdeps, List.mem_append] at hd
    rcases hd with hd | hd
    · exact .inl (.dir (keepCtx_y hyx) (by simp [Entry.vdeps, hd]) hnm)
    · exact .inr ⟨d, hd, .inl rfl⟩
  | thru h1 hp hm hl h2 ih1 _ =>
    rcases ih1 ha with i | ⟨d, hd, rfl | ⟨Eq, hq, hqm, hql, i⟩⟩
    · exact .inl (.thru i hp hm hl h2)
    · exact .inr ⟨d, hd, .inr ⟨_, hp, hm, hl, h2⟩⟩
    · exact .inr ⟨d, hd, .inr ⟨Eq, hq, hqm, hql, .thru i hp hm hl h2⟩⟩

/-- AGORA-1173: no live binding reaches itself after the move: a reach
    from `x` is `y`'s, and any other is one in `Γ`. -/
theorem NoSelf.keep (hns : NoSelf Γ) (hwf : CtxWF Γ) (hyx : y ≠ x) (hy : Γ y = some Ey) (hx : Γ x = none)
    (hyl : Ey.live = true) (hyt : Ey.ty ≠ .int) (hH : KeepH Γ y H) : NoSelf (keepCtx y x Γ Ey tz H) := by
  intro v E hv hl hn hr
  rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, _, E0, h0, rfl⟩
  · rcases Reaches.keepX hyx hr rfl with hr | ⟨d, hd, hr | hr⟩
    · have h := Reaches.ofKeep hwf hyx hy hx hyl hyt hr (Or.inl rfl) hyx
      rw [ite_eq_left rfl] at h
      exact hns _ Ey hy hyl (Or.inl hyt) h
    · obtain ⟨_, Er, h1, _⟩ := hH.2 d hd
      rw [hr, hx] at h1; cases h1
    · obtain ⟨Ep, hp, hpm, hpl, hr⟩ := hr
      obtain ⟨⟨hdy, hny⟩, Er, h1, _⟩ := hH.2 d hd
      have hdx : d.root ≠ v := fun e => by rw [e, hx] at h1; cases h1
      rw [keepCtx_ne hdx hdy, h1] at hp; cases hp
      have h := Reaches.ofKeep hwf hyx hy hx hyl hyt hr (Or.inr ⟨Er, h1, hpl, Or.inr hpm⟩) hdx
      rw [ite_eq_left rfl] at h
      exact hny Er h1 hpm hpl h
  · simp at hl
  · have h := Reaches.ofKeep hwf hyx hy hx hyl hyt hr (Or.inr ⟨E0, h0, hl, hn⟩) hvx
    rw [ite_eq_right hvx] at h
    exact hns v E0 h0 hl hn h

/-- AGORA-1173: no live binding holds a memory dependency rooted at itself
    after the move: `x` holds `y`'s, bound before `x` was; a re-rooted one is
    rooted at `x`, which is not the binding that holds it. -/
theorem NoSelfDep.keep (hns : NoSelfDep Γ) (hwf : CtxWF Γ) (hyx : y ≠ x) (hy : Γ y = some Ey)
    (hx : Γ x = none) (hyl : Ey.live = true) (hym : Ey.mode = .own) (hyt : Ey.ty ≠ .int) (hH : KeepH Γ y H) :
    NoSelfDep (keepCtx y x Γ Ey tz H) := by
  intro v E hv hl hn d hd hnm
  rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, _, E0, h0, rfl⟩
  · rw [keepE_vdeps, List.mem_append] at hd
    rcases hd with hd | hd
    · obtain ⟨Er, h1, _⟩ := hwf.live y Ey hy hyl (Or.inl hyt) d.root
        (by rw [own_vdeps hym]; exact List.mem_map_of_mem hd)
      intro e; rw [e, hx] at h1; cases h1
    · obtain ⟨_, Er, h1, _⟩ := hH.2 d hd
      intro e; rw [e, hx] at h1; cases h1
  · simp at hl
  · rw [Entry.moveAll_vdeps] at hd
    rcases rootTo_mem_cases hd with ⟨hd, _⟩ | ⟨hr, _, _⟩
    · exact hns v E0 h0 hl hn d hd hnm
    · rw [hr]; exact Ne.symm hvx

end

section
variable {Γ : Ctx} {y x : Var} {Ey : Entry} {tz : Ty} {H : List Dep}

/-- AGORA-1173: what a live binding names it names after the move, where no
    live binding names the moved `y` (the moved value's closures name none). -/
theorem NameWF.keep (hnw : NameWF Γ) (hyx : y ≠ x) (hy : Γ y = some Ey) (hx : Γ x = none)
    (hyl : Ey.live = true) (hym : Ey.mode = .own) (hyt : Ey.ty ≠ .int)
    (hyn : ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ y)
    (hH : KeepH Γ y H) : NameWF (keepCtx y x Γ Ey tz H) := by
  have hget : ∀ v E0 d, Γ v = some E0 → E0.live = true → (E0.ty ≠ .int ∨ E0.mode = .rootb) →
      d ∈ E0.vdeps → ∀ b t, d.kind = .name b t →
      ∃ Er, keepCtx y x Γ Ey tz H d.root = some Er ∧ Er.live = true ∧ Er.held = [] ∧ Er.ty = t ∧
        Er.mode.ownSlot = true ∧ (b = .none ∨ canDo Er.mode b) ∧ t.holdsView = false := by
    intro v E0 d h0 hl hn hd b t hk
    obtain ⟨Er, hr, h1, h2, h3, h4, h5, h6⟩ := hnw v E0 h0 hl hn d hd b t hk
    have hry : d.root ≠ y := hyn v E0 h0 hl d hd (by rw [hk]; rfl)
    have hrx : d.root ≠ x := fun h => by rw [h, hx] at hr; cases hr
    refine ⟨Er.moveAll y x, by rw [keepCtx_ne hrx hry, hr, Option.map_some], h1, by simp [h2, A2.rootTo],
      h3, h4, h5, h6⟩
  intro v E hv hl hn d hd b t hk
  rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · rw [keepE_vdeps, List.mem_append] at hd
    rcases hd with hd | hd
    · exact hget _ Ey d hy hyl (Or.inl hyt) (by rw [own_vdeps hym]; exact hd) b t hk
    · obtain ⟨Er, hr, h1, h2, h3, h4, h5, h6⟩ := hH.1 d hd b t hk
      obtain ⟨⟨hry, _⟩, _⟩ := hH.2 d hd
      have hrx : d.root ≠ v := fun h => by rw [h, hx] at hr; cases hr
      exact ⟨Er.moveAll y v, by rw [keepCtx_ne hrx hry, hr, Option.map_some], h1, by simp [h2, A2.rootTo],
        h3, h4, h5, h6⟩
  · simp at hl
  · rw [Entry.moveAll_vdeps, rootTo_name_iff (by rw [hk]; rfl)] at hd
    exact hget v E0 d h0 hl hn hd b t hk

/-- AGORA-1173: a fresh borrow stays fresh: what was rooted at `y`, the
    frame's own owner, is rooted at `x`, the frame's own owner too. -/
theorem FreshOK.keep (hfr : FreshOK Γ) (hyx : y ≠ x) (hy : Γ y = some Ey) (hx : Γ x = none) :
    FreshOK (keepCtx y x Γ Ey tz H) := by
  intro v E hv hl hnt hbor hf
  rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · simp [keepE] at hbor
  · simp at hl
  · obtain ⟨hne, hp⟩ := hfr v E0 h0 hl hnt hbor hf
    refine ⟨by simpa [A2.rootTo] using hne, fun d hd => ?_⟩
    rcases rootTo_mem_cases hd with ⟨hd, _⟩ | ⟨hr, _, hdy⟩
    · obtain ⟨hk, Er, hr, hfm⟩ := hp d hd
      obtain ⟨Er', h1, h2⟩ := keepCtx_root (tz := tz) hyx hy hx hr
      exact ⟨hk, Er', h1, by rw [h2]; exact hfm⟩
    · obtain ⟨hk, _⟩ := hp _ hdy
      exact ⟨hk, _, by rw [hr]; exact keepCtx_x, Or.inl rfl⟩

end

section
variable {Γ : Ctx} {y x : Var} {Ey : Entry} {tz : Ty} {H : List Dep}

/-- An entry a `.replace` of `y` leaves live depends on nothing rooted at `y`. -/
theorem killE_replace_live {E : Entry} (h : (killE .replace false y E).live = true)
    (hn : E.ty ≠ .int ∨ E.mode = .rootb) : ∀ d ∈ E.vdeps, d.root ≠ y := by
  intro d hd hr
  have hh : hits .replace false y E = true := by
    unfold hits
    have hg : (E.ty != .int || E.mode == .rootb) = true := by rcases hn with h | h <;> simp [h]
    rw [hg, Bool.true_and, List.any_eq_true]
    exact ⟨d, hd, by simp [hr, Eff.kills]⟩
  unfold killE at h; rw [ite_eq_left hh] at h; simp at h

/-- ... and one it ends did: it was live, of a type that holds memory. -/
theorem killE_replace_dead {E : Entry} (hl : E.live = true) (h : (killE .replace false y E).live = false) :
    E.ty ≠ .int ∨ E.mode = .rootb := by
  unfold killE at h; split at h
  · rename_i hh
    unfold hits at hh
    simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq] at hh
    exact hh.1
  · rw [hl] at h; cases h

/-- A dependency the move roots at `x`, an owner, is no share there. -/
theorem keep_hollow_x {Γ' : Ctx} {E : Entry} (hx : Γ' x = some E) (hm : E.mode = .own) : ¬ Hollow Γ' x := by
  intro h; cases h with | rootb hp hm' _ => rw [hx] at hp; cases hp; rw [hm] at hm'; cases hm'

/-- What is clean re-rooted at `x` was clean rooted at `y`, both owners. -/
theorem CleanDeps.unroot {Γ' : Ctx} {Ex Ey' : Entry} (hx : Γ' x = some Ex) (hxm : Ex.mode = .own)
    (hy : Γ' y = some Ey') (hym : Ey'.mode.ownSlot = true) {D : List Dep}
    (h : CleanDeps Γ' (A2.rootTo y x D)) : CleanDeps Γ' D := by
  intro d hd
  obtain ⟨hd1, hd2⟩ := List.mem_filter.mp hd
  rcases Dep.moveTo_cases y x d with ⟨he, _⟩ | ⟨he, hr, hnm⟩
  · exact h d (List.mem_filter.mpr ⟨he ▸ mem_rootTo_of hd1, hd2⟩)
  · obtain ⟨hs, _⟩ := h _ (List.mem_filter.mpr ⟨he ▸ mem_rootTo_of hd1, by simp [hnm]⟩)
    refine ⟨Or.inl fun hk => ?_, by rw [hr]; exact .own hy hym⟩
    rcases hs with hs | hs
    · exact hs hk
    · exact keep_hollow_x hx hxm hs

/-- AGORA-1173: what names a package in the moved context, before it. -/
theorem PkgNames.unroot {m1 m2 : Mem} {Γ1 Γ2 : Ctx} {E : Entry} {v : Val} {i : Nat}
    (hc : ∀ D, CleanDeps Γ1 (A2.rootTo y x D) → CleanDeps Γ2 D)
    (hmem : ∀ r T t c d es, m1.st r = some ⟨true, some T⟩ → Sub (.node t c d es) T →
      ∃ r' T', m2.st r' = some ⟨true, some T'⟩ ∧ Sub (.node t c d es) T')
    (h : PkgNames m1 Γ1 (E.moveAll y x) v i) : PkgNames m2 Γ2 E v i := by
  rcases h with ⟨hm, hcl, hv⟩ | ⟨hm, hcl, hv⟩ | ⟨hm, hcl, c, r, T, t, d, es, hb, hT, hsn, hvn⟩ | ⟨hm, hcl, hv⟩
  · exact Or.inl ⟨hm, hc _ hcl, hv⟩
  · exact Or.inr (Or.inl ⟨hm, hc _ (by simpa [rootTo_append] using hcl), hv⟩)
  · obtain ⟨r', T', h1, h2⟩ := hmem r T t c d es hT hsn
    exact Or.inr (Or.inr (Or.inl ⟨hm, hc _ hcl, c, r', T', t, d, es, hb, h1, h2, hvn⟩))
  · exact Or.inr (Or.inr (Or.inr ⟨hm, hc _ hcl, hv⟩))

end

section
variable {Γ : Ctx} {y x : Var} {Ey : Entry} {tz : Ty} {H : List Dep}

/-- A hollow root after the move is hollow before: a borrowed parameter's
    entry is as it was. -/
theorem Hollow.ofKeep (hyx : y ≠ x) (hym : Ey.mode = .own)
    (hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.moveAll y x = E0) {r : Var}
    (h : Hollow (keepCtx y x Γ Ey tz H) r) : Hollow Γ r := by
  induction h with
  | @rootb p Ep hp hm _ ih =>
    rcases keepCtx_get hyx hp with ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepE] at hm
    · simp [hym] at hm
    · have he := hrb p E0 h0 hm
      rw [he] at ih hm
      exact .rootb h0 hm ih

/-- A clean root after the move, other than `x`, is clean before. -/
theorem Clean.ofKeep (hwf : CtxWF Γ) (hrl : ∀ p E, Γ p = some E → E.mode = .rootb → E.live = true)
    (hyx : y ≠ x) (hy : Γ y = some Ey) (hx : Γ x = none) (hym : Ey.mode = .own)
    (hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.moveAll y x = E0) {r : Var}
    (h : Clean (keepCtx y x Γ Ey tz H) r) (hrx : r ≠ x) : Clean Γ r := by
  induction h with
  | @own r Er hr ho =>
    rcases keepCtx_get hyx hr with ⟨h, _⟩ | ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · exact absurd h hrx
    · exact .own hy (by rw [hym]; rfl)
    · exact .own h0 ho
  | @rootb p Ep hp hm hsh _ ih =>
    rcases keepCtx_get hyx hp with ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepE] at hm
    · simp [hym] at hm
    · have he := hrb p E0 h0 hm
      rw [he] at ih hm hsh
      refine .rootb h0 hm (fun d hd => (hsh d hd).imp id (Hollow.ofKeep hyx hym hrb)) (fun d hd => ih d hd ?_)
      obtain ⟨Er, hr, _⟩ := hwf.live p E0 h0 (hrl p E0 h0 hm) (Or.inr hm) d.root
        (List.mem_map_of_mem (by simp [Entry.vdeps, hm, Mode.ownSlot, (List.mem_filter.mp hd).1]))
      exact fun h => by rw [h, hx] at hr; cases hr

end

/-- AGORA-1173: **the invariant holds after `letv x (pair y z)` with every
    view of the moved `y` kept, re-rooted at `x`**. `hk` is the invariant of
    the context the move-and-kill typing gives (`RhsT.pair`): the store's
    own facts, and `x`'s and `y`'s. Every other binding is as it was, its
    dependencies on `y` rooted at `x` (`MovedInto`): those the kill ended are
    live again, valid in the store after the move. -/
theorem MInv.moveKeep {m m' : Mem} {Γ : Ctx} {y x : Var} {Ey : Entry} {tz : Ty} {T T' : Val}
    (hi : MInv m Γ)
    (hk : MInv m' (setE (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false })
      x (keepE Ey tz H)))
    (hmv : MovedInto m m' y x T T')
    (hsubT : ∀ t c d es, Sub (.node t c d es) T' → Sub (.node t c d es) T)
    (hpkgT : ∀ i, PkgFreeIn T i → PkgFreeIn T' i)
    (hy : Γ y = some Ey) (hyl : Ey.live = true) (hym : Ey.mode = .own) (hyt : Ey.ty ≠ .int)
    (hyn : ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ y)
    (hH : KeepH Γ y H) :
    MInv m' (keepCtx y x Γ Ey tz H) := by
  have hyx := hmv.yne
  have hx : Γ x = none := by
    have := hi.dom x; rw [hmv.wnone] at this; cases h : Γ x <;> simp_all
  have hkx : (setE (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) x
      (keepE Ey tz H)) x = some (keepE Ey tz H) := by simp [setE]
  have hky : (setE (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) x
      (keepE Ey tz H)) y = some { Ey with live := false, dtor := false } := by simp [setE, upd_ne _ _ hyx]
  have hkne : ∀ v, v ≠ x → v ≠ y → (setE (setE (kill .replace false y Γ) y
      { Ey with live := false, dtor := false }) x (keepE Ey tz H)) v = (Γ v).map (killE .replace false y) :=
    fun v h1 h2 => by simp [setE, upd_ne _ _ h1, upd_ne _ _ h2, A2.kill]
  have hst : ∀ v, v ≠ x → v ≠ y → m'.st v = m.st v := fun v h1 h2 => hmv.other v h2 h1
  have hkE : ∀ E0 : Entry, (killE .replace false y E0).ty = E0.ty ∧ (killE .replace false y E0).mode = E0.mode ∧
      (killE .replace false y E0).path = E0.path ∧ (killE .replace false y E0).held = E0.held ∧
      (killE .replace false y E0).dbind = E0.dbind ∧ (killE .replace false y E0).dtor = E0.dtor := by
    intro E0; unfold killE; split <;> simp
  have hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.moveAll y x = E0 := by
    intro v E0 h0 hm
    have hvx : v ≠ x := fun h => by rw [h, hx] at h0; cases h0
    have hvy : v ≠ y := fun h => by rw [h, hy] at h0; cases h0; rw [hym] at hm; cases hm
    have hl := hk.rootbLive v _ (by rw [hkne v hvx hvy, h0]; rfl) (by rw [(hkE E0).2.1]; exact hm)
    have hnd := killE_replace_live hl (Or.inr hm)
    have hpv : ∀ d ∈ E0.path, d.root ≠ y := fun d hd => hnd d (by simp [Entry.vdeps, hm, Mode.ownSlot, hd])
    have hhv : ∀ d ∈ E0.held, d.root ≠ y := fun d hd => hnd d (by simp [Entry.vdeps, hd])
    unfold Entry.moveAll; rw [rootTo_of_not hpv, rootTo_of_not hhv]
  have hfree : ∀ i, PkgFreeId m i → PkgFreeId m' i := by
    intro i hf r T0 hr
    by_cases hrx : r = x
    · subst hrx; rw [hmv.wval] at hr; cases hr; exact hpkgT i (hf y T hmv.yval)
    by_cases hry : r = y
    · subst hry; rw [hmv.yempty] at hr; cases hr
    · rw [hst r hrx hry] at hr; exact hf r T0 hr
  have hcle : CleanLe (keepCtx y x Γ Ey tz H) (setE (setE (kill .replace false y Γ) y
      { Ey with live := false, dtor := false }) x (keepE Ey tz H)) :=
    CleanLe.of_entries fun v E' hv => by
      rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
      · exact ⟨_, hkx, rfl, fun _ => ⟨rfl, rfl⟩⟩
      · exact ⟨_, hky, rfl, fun _ => ⟨rfl, rfl⟩⟩
      · refine ⟨_, by rw [hkne v hvx hvy, h0]; rfl, (hkE E0).2.1.symm, fun hm => ?_⟩
        rw [(hkE E0).2.1] at hm
        rw [hrb v E0 h0 hm, (hkE E0).2.2.1, (hkE E0).2.2.2.1]; exact ⟨rfl, rfl⟩
  refine
    { dom := fun v => ?_
      slot := fun v E hv => ?_
      heap := hk.heap
      nvSt := hk.nvSt
      noInout := fun v E b hv => ?_
      noRegion := fun v E hv => ?_
      wf := hi.wf.keep hyx hy hx hyl hym hyt hH
      noSelf := hi.noSelf.keep hi.wf hyx hy hx hyl hyt hH
      rootbLive := fun p E hp hm => ?_
      rootbLt := fun p E hp hm => ?_
      names := hi.names.keep hyx hy hx hyl hym hyt hyn hH
      fresh := hi.fresh.keep hyx hy hx
      held := fun v E sl T0 hv hl hsl hT => ?_
      pkgs := hk.pkgs
      noPkg := fun v E sl T0 hv hsl hT => ?_
      armed := fun v E sl hv hsl => ?_
      shares := fun v E sl T0 hv hsl hown hT => ?_
      blocks := hk.blocks
      pkgFree := fun v E o w hv hl hs i hn => ?_ }
  · rw [← hk.dom v]
    by_cases hvx : v = x
    · subst hvx; rw [keepCtx_x, hkx]
    by_cases hvy : v = y
    · subst hvy; rw [keepCtx_y hyx, hky]
    · rw [keepCtx_ne hvx hvy, hkne v hvx hvy]; cases Γ v <;> rfl
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.slot _ _ hkx
    · exact hk.slot _ _ hky
    · obtain ⟨sl, hsl, hok, hso⟩ := hi.slot v E0 h0
      refine ⟨sl, by rw [hst v hvx hvy]; exact hsl, hok, hso.1, fun ho => ?_, fun ho => ?_⟩
      · obtain ⟨h1, h2, h3⟩ := hso.2.1 ho
        exact ⟨h1, h2, fun hl => by obtain ⟨T0, hT, hv⟩ := h3 hl; exact ⟨T0, hT, hmv.viewsOK hv⟩⟩
      · intro hl
        obtain ⟨w, hw, hv⟩ := hso.2.2 ho hl
        exact ⟨w, hw, hmv.valOK hv⟩
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noInout _ _ b hkx
    · exact hk.noInout _ _ b hky
    · exact hi.noInout v E0 b h0
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noRegion _ _ hkx
    · exact hk.noRegion _ _ hky
    · exact hi.noRegion v E0 h0
  · rcases keepCtx_get hyx hp with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.rootbLive _ _ hkx hm
    · exact hk.rootbLive _ _ hky hm
    · exact hi.rootbLive p E0 h0 hm
  · rcases keepCtx_get hyx hp with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.rootbLt _ _ hkx hm
    · exact hk.rootbLt _ _ hky hm
    · rw [hrb p E0 h0 hm]; exact hi.rootbLt p E0 h0 hm
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.held _ _ sl T0 hkx hl hsl hT
    · exact hk.held _ _ sl T0 hky hl hsl hT
    · exact (hi.held v E0 sl T0 h0 hl (by rw [← hst v hvx hvy]; exact hsl) hT).rootTo y x
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noPkg _ _ sl T0 hkx hsl hT
    · exact hk.noPkg _ _ sl T0 hky hsl hT
    · exact hi.noPkg v E0 sl T0 h0 (by rw [← hst v hvx hvy]; exact hsl) hT
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.armed _ _ sl hkx hsl
    · exact hk.armed _ _ sl hky hsl
    · intro hdb ho T0 hT
      obtain ⟨h1, h2⟩ := hi.armed v E0 sl h0 (by rw [← hst v hvx hvy]; exact hsl) hdb ho T0 hT
      exact ⟨h1, hmv.viewsOK h2⟩
  · rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.shares _ _ sl T0 hkx hsl hown hT
    · exact hk.shares _ _ sl T0 hky hsl hown hT
    · have := hk.shares v _ sl T0 (by rw [hkne v hvx hvy, h0]; rfl) hsl hown hT
      rwa [(hkE E0).1] at this
  · have hn0 := hn.mono hcle
    rcases keepCtx_get hyx hv with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.pkgFree _ _ o w hkx hl hs i hn0
    · exact hk.pkgFree _ _ o w hky hl hs i hn0
    · by_cases hal : Alive (killE .replace false y E0)
      · refine hk.pkgFree v _ o w (by rw [hkne v hvx hvy, h0]; rfl) hal hs i ?_
        have hn1 : PkgNames m' _ E0 w i := PkgNames.unroot (fun D hD => CleanDeps.unroot hkx rfl hky
          (by rw [hym]; rfl) hD) (fun r T0 t c d es hr hs => ⟨r, T0, hr, hs⟩) hn0
        rcases hn1 with ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ <;>
          simp only [← (hkE E0).2.1, ← (hkE E0).2.2.1, ← (hkE E0).2.2.2.1] at hm hc
        · exact Or.inl ⟨hm, hc, hv⟩
        · exact Or.inr (Or.inl ⟨hm, hc, hv⟩)
        · exact Or.inr (Or.inr (Or.inl ⟨hm, hc, hv⟩))
        · exact Or.inr (Or.inr (Or.inr ⟨hm, hc, hv⟩))
      · -- revived: live before, ended by the kill
        have hl0 : E0.live = true := by
          rcases hl with hl | ⟨hdb, hos⟩
          · exact hl
          · exact absurd (Or.inr ⟨by rw [(hkE E0).2.2.2.2.1]; exact hdb, by rw [(hkE E0).2.1]; exact hos⟩) hal
        have hkl : (killE .replace false y E0).live = false := by
          cases h : (killE .replace false y E0).live
          · rfl
          · exact absurd (Or.inl h) hal
        have hnt := killE_replace_dead hl0 hkl
        have hD : ∀ D, D ⊆ E0.vdeps → CleanDeps (keepCtx y x Γ Ey tz H) (A2.rootTo y x D) → CleanDeps Γ D := by
          intro D hsub hc d hd
          obtain ⟨hd1, hd2⟩ := List.mem_filter.mp hd
          rcases Dep.moveTo_cases y x d with ⟨he, hne⟩ | ⟨he, hr, hnm⟩
          · obtain ⟨hs, hcl⟩ := hc d (List.mem_filter.mpr ⟨he ▸ mem_rootTo_of hd1, hd2⟩)
            obtain ⟨Er, hEr, _⟩ := hi.wf.live v E0 h0 hl0 hnt d.root (List.mem_map_of_mem (hsub hd1))
            have hrx : d.root ≠ x := fun h => by rw [h, hx] at hEr; cases hEr
            exact ⟨hs.imp id (Hollow.ofKeep hyx hym hrb),
              Clean.ofKeep hi.wf hi.rootbLive hyx hy hx hym hrb hcl hrx⟩
          · obtain ⟨hs, _⟩ := hc _ (List.mem_filter.mpr ⟨he ▸ mem_rootTo_of hd1, by simp [hnm]⟩)
            refine ⟨Or.inl fun hk' => ?_, by rw [hr]; exact .own hy (by rw [hym]; rfl)⟩
            rcases hs with hs | hs
            · exact hs hk'
            · exact keep_hollow_x keepCtx_x rfl hs
        refine hfree i (hi.pkgFree v E0 o w h0 (Or.inl hl0) (by rw [← hst v hvx hvy]; exact hs) i ?_)
        have hmem : ∀ r T0 t c d es, m'.st r = some ⟨true, some T0⟩ → Sub (.node t c d es) T0 →
            ∃ r' T', m.st r' = some ⟨true, some T'⟩ ∧ Sub (.node t c d es) T' := by
          intro r T0 t c d es hr hsn
          by_cases hrx : r = x
          · subst hrx; rw [hmv.wval] at hr; cases hr; exact ⟨y, T, hmv.yval, hsubT t c d es hsn⟩
          by_cases hry : r = y
          · subst hry; rw [hmv.yempty] at hr; cases hr
          · rw [hst r hrx hry] at hr; exact ⟨r, T0, hr, hsn⟩
        rcases hn with ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, c, r, T0, t, d, es, hb, hT, hsn, hvn⟩ | ⟨hm, hc, hv⟩
        · have hnos : E0.mode.ownSlot = false := by
            rcases hm with h | h <;> simp only [Entry.moveAll_mode] at h <;> simp [h, Mode.ownSlot]
          exact Or.inl ⟨hm, hD _ (fun d h => by simp [Entry.vdeps, hnos, h]) hc, hv⟩
        · have hnos : E0.mode.ownSlot = false := by
            rcases hm with h | h <;> simp only [Entry.moveAll_mode] at h <;> simp [h, Mode.ownSlot]
          exact Or.inr (Or.inl ⟨hm, hD _ (fun d h => by simpa [Entry.vdeps, hnos] using h)
            (by simpa [rootTo_append] using hc), hv⟩)
        · obtain ⟨r', T', h1, h2⟩ := hmem r T0 t c d es hT hsn
          exact Or.inr (Or.inr (Or.inl ⟨hm, hD _ (fun d h => by simp [Entry.vdeps, h]) hc, c, r', T', t, d,
            es, hb, h1, h2, hvn⟩))
        · exact Or.inr (Or.inr (Or.inr ⟨hm, hD _ (fun d h => by simp [Entry.vdeps, h]) hc, hv⟩))

/-- AGORA-1174: the second field is borrowed (an integer or a view). -/
theorem KeepZ.mode {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H) :
    Ez.mode = .bor ∨ Ez.mode = .rootb := by
  cases h with
  | int _ hm => exact .inl hm
  | slice _ hm _ => exact hm

theorem KeepZ.ownSlot {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H) :
    Ez.mode.ownSlot = false := by
  rcases h.mode with hm | hm <;> rw [hm] <;> rfl

/-- The kept component is not the moved owner. -/
theorem KeepZ.ne {Γ : Ctx} {y z : Var} {Ey Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H)
    (hy : Γ y = some Ey) (hym : Ey.mode = .own) (hz : Γ z = some Ez) : z ≠ y := fun e => by
  rw [e, hy] at hz; cases hz; rcases h.mode with hm | hm <;> rw [hym] at hm <;> cases hm

/-- The kept component is an integer or a slice. -/
theorem KeepZ.ty {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H) :
    Ez.ty = .int ∨ ∃ s, Ez.ty = .slice s := by
  cases h with
  | int ht _ => exact .inl ht
  | slice ht _ _ => exact .inr ⟨_, ht⟩

/-- ... and a `.replace` of `y` leaves it as it is. -/
theorem KeepZ.noHit {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H) :
    hits .replace false y Ez = false := by
  cases h with
  | int ht hm => simp [hits, ht, hm]
  | slice _ _ hn =>
    unfold hits
    have : Ez.vdeps.any (fun d => d.root == y && Eff.replace.kills false d.kind) = false := by
      rw [List.any_eq_false]; intro d hd; simp [hn d hd]
    rw [this, Bool.and_false]

/-- ... its value holds no node and no package. -/
theorem KeepZ.flat {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H) {m : Mem} {T : Val}
    {P D : List Dep} (hv : ValOK m Ez.ty T P D) :
    (∀ t c d es, ¬ Sub (.node t c d es) T) ∧ (∀ fs te ms ev cs, ¬ Sub (.pkg fs te ms ev cs) T) := by
  cases h with
  | int ht _ => rw [ht] at hv; cases hv; exact ⟨fun _ _ _ _ h => (by cases h), fun _ _ _ _ _ h => (by cases h)⟩
  | slice ht _ _ =>
    rw [ht] at hv
    cases hv <;> exact ⟨fun _ _ _ _ h => (by cases h), fun _ _ _ _ _ h => (by cases h)⟩

/-- ... each of what it adds to the literal is rooted at a root of `Γ` that
    one of the view's own dependencies names, or at the view itself, a
    borrowed parameter. -/
theorem KeepZ.cases_mem {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H) {d : Dep} (hd : d ∈ H) :
    Ez.ty ≠ .int ∧ ((d.root = z ∧ Ez.mode = .rootb) ∨ ∃ e ∈ Ez.vdeps, e.root = d.root) := by
  cases h with
  | int => cases hd
  | slice ht hm _ =>
    refine ⟨by rw [ht]; simp, ?_⟩
    rcases List.mem_append.mp hd with hd | hd
    · unfold derive at hd
      split at hd
      · rename_i hr
        rw [List.mem_singleton] at hd; subst hd
        rcases hm with hm | hm
        · rw [hm] at hr; cases hr
        · exact .inl ⟨rfl, hm⟩
      · rename_i hr
        obtain ⟨e, he, rfl⟩ := List.mem_map.mp hd
        have hos : Ez.mode.ownSlot = false := by rcases hm with hm | hm <;> rw [hm] <;> rfl
        exact .inr ⟨e, by simp [Entry.vdeps, hos, he], rfl⟩
    · exact .inr ⟨d, List.mem_append_right _ hd, rfl⟩

/-- ... so each is rooted at a root of `Γ`, ... -/
theorem KeepZ.roots {Γ : Ctx} {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H) (hwf : CtxWF Γ)
    (hz : Γ z = some Ez) (hzl : Ez.live = true) :
    ∀ d ∈ H, ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true := fun d hd => by
  obtain ⟨ht, ⟨hr, hm⟩ | ⟨e, he, hr⟩⟩ := h.cases_mem hd
  · exact ⟨Ez, by rw [hr]; exact hz, by rw [hm]; rfl⟩
  · rw [← hr]; exact hwf.live z Ez hz hzl (Or.inl ht) e.root (List.mem_map_of_mem he)

/-- ... not at `y`, ... -/
theorem KeepZ.root_ne {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H) (hzy : z ≠ y) :
    ∀ d ∈ H, d.root ≠ y := fun d hd => by
  have hn : ∀ e ∈ Ez.vdeps, e.root ≠ y := by
    cases h with
    | int => cases hd
    | slice _ _ hn => exact hn
  obtain ⟨_, ⟨hr, _⟩ | ⟨e, he, hr⟩⟩ := h.cases_mem hd
  · rw [hr]; exact hzy
  · rw [← hr]; exact hn e he

/-- ... and named as the view names them. -/
theorem KeepZ.named {Γ : Ctx} {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H) (hn : NameWF Γ)
    (hz : Γ z = some Ez) (hzl : Ez.live = true) : DepsNamed Γ H := by
  cases h with
  | int => exact DepsNamed.nil _
  | slice ht _ _ =>
    have hN := hn z Ez hz hzl (Or.inl (by rw [ht]; simp))
    exact (derive_named hN rfl).append hN.held

/-- So what the view adds is fit for the literal where no live borrowed
    parameter it is rooted at reaches `y`. -/
theorem KeepZ.keepH {Γ : Ctx} {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H) (hwf : CtxWF Γ)
    (hn : NameWF Γ) (hz : Γ z = some Ez) (hzl : Ez.live = true)
    (hnr : ∀ d ∈ H, ∀ Ep, Γ d.root = some Ep → Ep.mode = .rootb → Ep.live = true → ¬ Reaches Γ d.root y)
    (hzy : z ≠ y) : KeepH Γ y H :=
  ⟨h.named hn hz hzl, fun d hd => ⟨⟨h.root_ne hzy d hd, hnr d hd⟩, h.roots hwf hz hzl d hd⟩⟩

/-- AGORA-1173: what `pair y z` types as when `y`, an owner of a type that
    holds memory, is moved in and `z` copied: an integer, or (AGORA-1174) a
    view (`RhsT.pair`). -/
theorem RhsT.keepPair {Γ : Ctx} {F : List Var} {y z : Var} {Ey Ez : Entry} {H : List Dep}
    (hy : Γ y = some Ey) (hyl : Ey.live = true) (hym : Ey.mode = .own) (hyo : Ey.ty.owning = true)
    (hyF : y ∉ F) (hpin : NoPin Γ y) (hds : DtorSafe Γ .replace false y)
    (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzk : KeepZ y z Ez H) (hzy : z ≠ y) :
    RhsT Γ F (.pair y z) (keepE Ey Ez.ty H)
      (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) := by
  have hz1 : (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) z = some Ez := by
    simp [setE, upd_ne _ _ hzy, A2.kill, hz, killE, hzk.noHit]
  have hpa : PushArg (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) F z Ez
      Ez.ty H (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) := by
    cases hzk with
    | int ht _ => rw [ht]; exact PushArg.int
    | slice ht hm _ => rw [ht]; exact PushArg.slice hm
  have h := RhsT.pair (F := F) hy hyl (PushArg.move hyo hym hyF hpin hds) hz1 hzl hpa
    (fun h => by rw [hzk.ownSlot] at h; cases h)
  simpa [keepE] using h

theorem Sub.of_int {n : Nat} {v : Val} (h : Sub v (.int n)) : v = .int n := by
  cases h; rfl

/-- AGORA-1173: **the step of `letv x (pair y z)` keeps the invariant with
    every view of `y` kept, rooted at `x`** (`MInv.moveKeep`); AGORA-1174:
    with `z` an integer or a view. -/
theorem MInv.keepStep {m m1 : Mem} {Γ : Ctx} {F : List Var} {x y z : Var} {Ey Ez : Entry} {H : List Dep}
    {v : Val} {o : Bool}
    (hi : MInv m Γ) (hanch : RootbAnch Γ F) (hno : ∀ w ∈ (Rhs.pair y z).vars, w ∉ F → NoHeld Γ w)
    (hy : Γ y = some Ey) (hyl : Ey.live = true) (hym : Ey.mode = .own) (hyo : Ey.ty.owning = true)
    (hyF : y ∉ F) (hpin : NoPin Γ y) (hds : DtorSafe Γ .replace false y)
    (hyn : ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ y)
    (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzk : KeepZ y z Ez H) (hH : KeepH Γ y H)
    (hx : Γ x = none) (hxn : x < m.nv) (he : EvalR m (.pair y z) (.ok v o m1)) :
    MInv (m1.set x ⟨o, some v⟩) (keepCtx y x Γ Ey Ez.ty H) := by
  have hzy : z ≠ y := hzk.ne hy hym hz
  have hyx : y ≠ x := fun h => by rw [h, hx] at hy; cases hy
  have hr := RhsT.keepPair (F := F) hy hyl hym hyo hyF hpin hds hz hzl hzk hzy
  obtain ⟨post, out⟩ := rhs_pres hi hanch hr he hno
  have hx1 : (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) x = none := by
    simp [setE, upd_ne _ _ hyx.symm, A2.kill, hx]
  have hxn1 : x < m1.nv := by rw [post.nv]; exact hxn
  have hk := post.inv.add hx1 hxn1 out (fun h => by simp [keepE] at h) (fun h => by simp [keepE] at h)
    (fun h => by simp [keepE] at h) (hr.freshOK hi.fresh).2.1
  -- the store after the step: `y`'s value moved into `x`'s first field
  obtain ⟨sly, hsly, _, hsoy⟩ := hi.slot y Ey hy
  obtain ⟨slz, hslz, _, hsoz⟩ := hi.slot z Ez hz
  have hyown : sly.own = true := by rw [hsoy.1, hym]; rfl
  have hzown : slz.own = false := by rw [hsoz.1, hzk.ownSlot]
  obtain ⟨Tz, hTz, hvz⟩ := hsoz.2.2 hzk.ownSlot hzl
  obtain ⟨hnn, hnp⟩ := hzk.flat hvz
  cases he with
  | pair htk1 htk2 =>
    rename_i Ty Tz' m2
    cases htk1 with
    | bor hb _ => rw [hsly] at hb; cases hb; simp at hyown
    | own hb =>
    cases htk2 with
    | own hb2 =>
      simp only [Mem.set_st, upd_ne _ _ hzy] at hb2; rw [hslz] at hb2; cases hb2; simp at hzown
    | bor hb2 _ =>
    simp only [Mem.set_st, upd_ne _ _ hzy] at hb2
    rw [hslz] at hb2; cases hb2
    simp only [Option.some.injEq] at hTz; subst hTz
    have hmx : m.st x = none := by
      have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
    have hmv : MovedInto m (((m.set y ⟨true, none⟩)).set x ⟨true, some (.pair Ty Tz')⟩) y x Ty
        (.pair Ty Tz') :=
      { blk := by simp
        other := fun r h1 h2 => by simp [upd_ne _ _ h1, upd_ne _ _ h2]
        yne := hyx
        wnone := hmx
        yempty := by simp [upd_ne _ _ hyx]
        yval := hb
        wval := by simp
        top := fun n h => .fst h }
    refine MInv.moveKeep hi hk hmv (fun t c d es h => ?_) (fun i hf => ?_) hy hyl hym
      (fun h => by rw [h] at hyo; cases hyo) hyn hH
    · cases h with
      | fst h => exact h
      | snd h => exact absurd h (hnn _ _ _ _)
    · intro fs te ms ev cs hs
      cases hs with
      | fst h => exact hf fs te ms ev cs h
      | snd h => exact absurd h (hnp _ _ _ _ _)

section
variable {Γ : Ctx} {y x : Var} {Ey : Entry}

theorem keepPre_get {v : Var} {E : Entry} (h : keepPre y x Γ Ey v = some E) :
    (v = y ∧ E = { Ey with live := false, dtor := false }) ∨
      (v ≠ y ∧ ∃ E0, Γ v = some E0 ∧ E = E0.moveAll y x) := by
  by_cases hvy : v = y
  · subst hvy; simp only [keepPre, setE, upd_same, Option.some.injEq] at h; exact Or.inl ⟨rfl, h.symm⟩
  · simp only [keepPre, setE, upd_ne _ _ hvy, moveCtx] at h
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
    exact Or.inr ⟨hvy, E0, h0, rfl⟩

/-- AGORA-1173: the move gives no `letd` binding a new view: none views `y`
    in memory (`DbindSafe`), so none is re-rooted. -/
theorem DKeep.keepPre (hy : Γ y = some Ey) (hds : DbindSafe Γ y) : DKeep Γ (keepPre y x Γ Ey) [] := by
  intro v E' hv hdb hos hn _
  rcases keepPre_get hv with ⟨rfl, rfl⟩ | ⟨_, E0, h0, rfl⟩
  · exact ⟨Ey, hy, hdb, hos, hn, fun d hd _ => by simpa [Entry.vdeps] using hd⟩
  · refine ⟨E0, h0, hdb, hos, hn, fun d hd hnm => ?_⟩
    rw [Entry.moveAll_vdeps] at hd
    rcases rootTo_mem_cases hd with ⟨hd, _⟩ | ⟨_, hnm', hdy⟩
    · exact hd
    · exact absurd rfl (hds v E0 h0 hdb hos hn _ hdy hnm')

/-- ... and keeps every one. -/
theorem DStay.keepPre (hy : Γ y = some Ey) : DStay Γ (keepPre y x Γ Ey) [] := by
  intro v E hv hd hos _
  by_cases hvy : v = y
  · subst hvy; rw [hy] at hv; cases hv
    exact ⟨{ Ey with live := false, dtor := false }, by simp [A2.keepPre, A2.setE], hd, hos⟩
  · exact ⟨E.moveAll y x, by simp [A2.keepPre, A2.setE, upd_ne _ _ hvy, moveCtx, hv], hd, hos⟩

end

end A2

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

/-- AGORA-1173: `m'` is `m` with the owned values of `ys` moved into the
    fresh owner `w` as parts of its value (a literal's fields; AGORA-1174:
    one or two of them): the blocks as they were, every other slot as it
    was. -/
structure MovedInto (m m' : Mem) (ys : List Var) (w : Var) (T' : Val) : Prop where
  blk : m'.blk = m.blk
  other : ∀ r, r ∉ ys → r ≠ w → m'.st r = m.st r
  yne : w ∉ ys
  wnone : m.st w = none
  yempty : ∀ y ∈ ys, m'.st y = some ⟨true, none⟩
  yval : ∀ y ∈ ys, ∃ T, m.st y = some ⟨true, some T⟩ ∧ ∀ n, Top n T → Top n T'
  wval : m'.st w = some ⟨true, some T'⟩

/-- A node an owned tree of `m` holds is held by one of `m'`. -/
theorem MovedInto.owned {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {x : Var} {t n : Val} (hx : m.st x = some ⟨true, some t⟩) (hs : Sub n t) :
    ∃ x' t', m'.st x' = some ⟨true, some t'⟩ ∧ Sub n t' := by
  by_cases hxy : x ∈ ys
  · obtain ⟨T, hT, htop⟩ := h.yval x hxy
    rw [hT] at hx; cases hx
    exact ⟨w, T', h.wval, hs.trans (htop _ (.refl _)).sub⟩
  · by_cases hxw : x = w
    · subst hxw; rw [h.wnone] at hx; cases hx
    · exact ⟨x, t, by rw [h.other x hxy hxw]; exact hx, hs⟩

theorem MovedInto.nodeAt {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {c : Nat} {n : Val} (hn : NodeAt m c n) : NodeAt m' c n := by
  rcases hn with ⟨x, t, hx, hs, he⟩ | ⟨k, bl, hk, hs, he⟩
  · obtain ⟨x', t', hx', hs'⟩ := h.owned hx hs
    exact .inl ⟨x', t', hx', hs', he⟩
  · exact .inr ⟨k, bl, by rw [h.blk]; exact hk, hs, he⟩

theorem MovedInto.dataAtM {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {d : Nat} {n : Val} (hn : DataAtM m d n) : DataAtM m' d n := by
  rcases hn with ⟨x, t, hx, hs, he⟩ | ⟨k, bl, hk, hs, he⟩
  · obtain ⟨x', t', hx', hs'⟩ := h.owned hx hs
    exact .inl ⟨x', t', hx', hs', he⟩
  · exact .inr ⟨k, bl, by rw [h.blk]; exact hk, hs, he⟩

/-- **What a root reaches, its new root reaches**: a moved owner's nodes
    through `w`, any other root's as before. -/
theorem MovedInto.rootNode {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {r : Var} {n : Val} (hn : RootNode m r n) : RootNode m' (if r ∈ ys then w else r) n := by
  by_cases hry : r ∈ ys
  · simp only [hry, ↓reduceIte]
    obtain ⟨T, hT, htop⟩ := h.yval r hry
    rcases hn with ⟨T0, hT0, htop0⟩ | ⟨v, c, hv, _⟩ | ⟨v, d, o, l, hv, _⟩ | ⟨v, k, q, hv, _⟩ | ⟨v, k, hv, _⟩
    · rw [hT] at hT0; cases hT0
      exact .inl ⟨T', h.wval, htop _ htop0⟩
    all_goals (rw [hT] at hv; cases hv)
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

theorem MovedInto.shReach {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {r : Var} {k : Nat} (hk : ShReach m r k) : ShReach m' (if r ∈ ys then w else r) k := by
  induction hk with
  | node hn hs => exact .node (h.rootNode hn) hs
  | pay _ hb hs ih => exact .pay ih (by rw [h.blk]; exact hb) hs

theorem MovedInto.rootMem {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {r : Var} (hr : RootMem m r) : RootMem m' (if r ∈ ys then w else r) := by
  rcases hr with ⟨o, ho⟩ | ⟨n0, hn⟩
  · by_cases hry : r ∈ ys
    · simp only [hry, ↓reduceIte]; exact Or.inl ⟨_, h.wval⟩
    · simp only [hry, ↓reduceIte]
      have hrw : r ≠ w := by intro hrw; subst hrw; rw [h.wnone] at ho; cases ho
      exact Or.inl ⟨o, by rw [h.other r hry hrw]; exact ho⟩
  · exact Or.inr ⟨n0, h.rootNode hn⟩

theorem MovedInto.inPayOf {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {r : Var} {n : Val} (hn : InPayOf m r n) : InPayOf m' (if r ∈ ys then w else r) n := by
  obtain ⟨k, bl, hk, hs, hr⟩ := hn
  exact ⟨k, bl, by rw [h.blk]; exact hk, hs, h.shReach hr⟩

/-- AGORA-2256: what puts a dependency's value puts it re-rooted: a moved owner's
    nodes through `w`, in the ways an owner that became a part is reached. -/
theorem MovedInto.lands {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {d : Dep} {n n0 : Val} (hn : RootAt m d n0) (hl : Lands d.kind n n0) :
    RootAt m' ⟨if d.root ∈ ys then w else d.root, if d.root ∈ ys then d.kind.moved else d.kind⟩ n0 ∧
      Lands (if d.root ∈ ys then d.kind.moved else d.kind) n n0 := by
  obtain ⟨r, k⟩ := d
  by_cases hr : r ∈ ys
  · simp only [hr, ↓reduceIte]
    have h1 := h.rootNode hn.node
    simp only [hr, ↓reduceIte] at h1
    refine ⟨.of_ne h1 (by cases k <;> simp [Kind.moved]), ?_⟩
    cases k with
    | fld p => exact hl.coarse
    | _ => exact hl
  · simp only [hr, ↓reduceIte]
    refine ⟨?_, hl⟩
    have h1 := h.rootNode hn.node
    simp only [hr, ↓reduceIte] at h1
    cases k with
    | fld p =>
      have h2 : m.st r = some ⟨true, some n0⟩ := hn
      have hrw : r ≠ w := by intro hrw; subst hrw; rw [h.wnone] at h2; cases h2
      show m'.st r = some ⟨true, some n0⟩
      rw [h.other r hr hrw]; exact h2
    | _ => exact h1

/-- **What lands through a dependency lands through it re-rooted.** -/
theorem MovedInto.landed {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {d : Dep} {n : Val} (hl : Landed m d n) : Landed m' (d.moveToL ys w) n := by
  rw [Dep.moveToL_of_notName hl.notName]
  rcases hl with ⟨n0, hn, hla⟩ | ⟨hk, hr, hp⟩
  · exact .inl ⟨n0, h.lands hn hla⟩
  · refine .inr ⟨?_, h.rootMem hr, h.inPayOf hp⟩
    show (if d.root ∈ ys then d.kind.moved else d.kind).viaPay = true
    split
    · rw [Kind.moved_viaPay' _ (Kind.viaPay_cases hk)]; exact hk
    · exact hk

theorem MovedInto.arcLanded {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {d : Dep} {n : Val} (hl : ArcLanded m d n) : ArcLanded m' (d.moveToL ys w) n := by
  have hnm : d.kind.isName = false := by
    rcases hl with ⟨_, _, hla⟩ | ⟨hk, _, _⟩
    · exact lands_notName hla
    · rcases Kind.viaPay_cases hk with hk | hk <;> rw [hk] <;> rfl
  rw [Dep.moveToL_of_notName hnm]
  rcases hl with ⟨n0, hn, hla⟩ | ⟨hk, hr, hp⟩
  · exact .inl ⟨n0, h.lands hn hla⟩
  · refine .inr ⟨?_, h.rootMem hr, fun k hs => h.shReach (hp k hs)⟩
    show (if d.root ∈ ys then d.kind.moved else d.kind).viaPay = true
    split
    · rw [Kind.moved_viaPay' _ (Kind.viaPay_cases hk)]; exact hk
    · exact hk

theorem MovedInto.viewAt {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {d : Dep} {a o l : Nat} {t : Ty} (hv : ViewAt m d a o l t) : ViewAt m' (d.moveToL ys w) a o l t := by
  obtain ⟨c, es, hk, hl, hle, hw⟩ := hv
  refine ⟨c, es, ?_, h.landed hl, hle, hw⟩
  rw [Dep.moveToL_of_notName hl.notName]
  show (if d.root ∈ ys then d.kind.moved else d.kind) ≠ .self
  split
  · exact Kind.moved_ne_self hk
  · exact hk

theorem MovedInto.viewsOK {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {τ : Ty} {V : Val} {H : List Dep} (hv : ViewsOK m τ V H) : ViewsOK m' τ V (rootToL ys w H) := by
  intro s v hin
  obtain ⟨a, o, l, rfl, hvo⟩ := hv s v hin
  refine ⟨a, o, l, rfl, ?_⟩
  rcases hvo with ⟨dep, hdep, hva⟩ | hs
  · exact .inl ⟨dep.moveToL ys w, mem_rootToL_of hdep, h.viewAt hva⟩
  · exact .inr (hs.of_blk h.blk)

theorem ownWriter_moveToL (cs : List (Var × PMode × Ty)) (ys : List Var) (x : Var) (d : Dep) :
    ownWriter cs (d.moveToL ys x) = ownWriter cs d := by
  unfold Dep.moveToL
  split
  · rename_i h
    obtain ⟨_, hn⟩ := h
    obtain ⟨r, k⟩ := d
    cases k <;> simp_all [ownWriter, Kind.bound, Kind.isName, Kind.moved]
  · rfl

theorem rootToL_envDeps (cs : List (Var × PMode × Ty)) (ys : List Var) (x : Var) (H : List Dep) :
    rootToL ys x (envDeps cs H) = envDeps cs (rootToL ys x H) := by
  simp only [rootToL, envDeps, List.filter_map]
  congr 1
  exact List.filter_congr (fun d _ => by simp [Function.comp, ownWriter_moveToL])

theorem NamesIn.rootToL {V : Val} {H : List Dep} (h : NamesIn V H) (ys : List Var) (x : Var) :
    NamesIn V (A2.rootToL ys x H) := by
  intro c hc
  have := mem_rootToL_of (ys := ys) (x := x) (h c hc)
  rwa [Dep.moveToL_name (by rfl)] at this

theorem MovedInto.hrefAt {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {d : Dep} {c : Nat} {t : Ty} {H : List Dep} (hv : HrefAt m d c t H) :
    HrefAt m' (d.moveToL ys w) c t (rootToL ys w H) := by
  obtain ⟨a, es, hl, hw, hvs, hn, hs⟩ := hv
  exact ⟨a, es, h.landed hl, hw, h.viewsOK hvs, hn.rootToL ys w, by unfold SharesOK; rw [h.blk]; exact hs⟩

theorem MovedInto.cellLanded {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {d : Dep} {k : Nat} (hl : CellLanded m d k) : CellLanded m' (d.moveToL ys w) k := by
  obtain ⟨n0, hn, hla⟩ := hl
  rw [Dep.moveToL_of_notName (lands_notName hla)]
  exact ⟨n0, h.lands hn hla⟩

/-- **A value valid through its dependencies is valid through them
    re-rooted** at the owner the move went to. -/
theorem MovedInto.valOK {m m' : Mem} {ys : List Var} {w : Var} {T' : Val} (h : MovedInto m m' ys w T')
    {τ : Ty} {V : Val} {P H : List Dep} (hv : ValOK m τ V P H) :
    ValOK m' τ V (rootToL ys w P) (rootToL ys w H) := by
  induction hv with
  | int => exact .int
  | href hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .href ⟨_, mem_rootToL_of hd, h.hrefAt ha⟩
  | view hx he =>
    obtain ⟨dep, hd, ha⟩ := hx
    refine .view ⟨_, mem_rootToL_of hd, h.viewAt ha⟩ (fun hv => ?_)
    obtain ⟨dep, hd, c, es, hla, hwn, hvs⟩ := he hv
    exact ⟨_, mem_rootToL_of hd, c, es, h.landed hla, hwn, h.viewsOK hvs⟩
  | sview hs => exact .sview (hs.of_blk h.blk)
  | pair _ _ iha ihb => rw [rootToL_append, ← projHeld_comm _ (F := rootToL ys w) rfl] at iha ihb; exact .pair iha ihb
  | inl _ ih => rw [rootToL_append, ← projHeld_comm _ (F := rootToL ys w) rfl] at ih; exact .inl ih
  | inr _ ih => rw [rootToL_append, ← projHeld_comm _ (F := rootToL ys w) rfl] at ih; exact .inr ih
  | pkg _ hq ih =>
    rw [rootToL_append, rootToL_envDeps] at ih; exact .pkg ih hq
  | arc hb hw hh hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .arc (by rw [h.blk]; exact hb) hw hh ⟨_, mem_rootToL_of hd, h.arcLanded ha⟩
  | rguard hb hw hh hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .rguard (by rw [h.blk]; exact hb) hw hh ⟨_, mem_rootToL_of hd, h.arcLanded ha⟩
  | lk hb hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .lk (by rw [h.blk]; exact hb) ⟨_, mem_rootToL_of hd, h.arcLanded ha⟩
  | cell hb hx =>
    obtain ⟨dep, hd, ha⟩ := hx
    exact .cell (by rw [h.blk]; exact hb) ⟨_, mem_rootToL_of hd, h.cellLanded ha⟩
  | dtor _ ih => exact .dtor ih
  | mus _ ih => exact .mus ih
  | mup _ ih => exact .mup ih

/-! ### The context after the move, and the invariant (AGORA-1173, step 2;
AGORA-1174: the owners `ys` moved in) -/

/-- AGORA-1174: the owners the literal moves in: live owners of types that
    hold memory (`MoveOK` asks it of each). -/
def OwnersLive (Γ : Ctx) (ys : List Var) : Prop :=
  ∀ w ∈ ys, ∃ Ew, Γ w = some Ew ∧ Ew.live = true ∧ Ew.mode = .own ∧ Ew.ty ≠ .int

theorem OwnersLive.not_mem {Γ : Ctx} {ys : List Var} (h : OwnersLive Γ ys) {x : Var} (hx : Γ x = none) :
    x ∉ ys := fun hm => by obtain ⟨_, h1, _⟩ := h x hm; rw [hx] at h1; cases h1

theorem MoveOKd.owners {Γ : Ctx} {F ys : List Var} (h : MoveOKd Γ F ys) : OwnersLive Γ ys := fun w hw => by
  obtain ⟨Ew, h1, h2, h3, h4, _⟩ := h w hw
  exact ⟨Ew, h1, h2, h3, fun e => by rw [e] at h4; cases h4⟩

/-- ... and no live binding names one. -/
theorem MoveOKd.names {Γ : Ctx} {F ys : List Var} (h : MoveOKd Γ F ys) :
    ∀ w ∈ ys, ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ w :=
  fun w hw => by obtain ⟨_, _, _, _, _, _, _, hn⟩ := h w hw; exact hn.1

theorem MoveOKs.owners {Γ : Ctx} {F ys : List Var} (h : MoveOKs Γ F ys) : OwnersLive Γ ys := fun w hw => by
  obtain ⟨Ew, h1, h2, h3, h4, _⟩ := h w hw
  exact ⟨Ew, h1, h2, h3, fun e => by rw [e] at h4; cases h4⟩

theorem MoveOKs.names {Γ : Ctx} {F ys : List Var} (h : MoveOKs Γ F ys) :
    ∀ w ∈ ys, ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ w :=
  fun w hw => by obtain ⟨_, _, _, _, _, _, _, _, hn⟩ := h w hw; exact hn

theorem MoveOK.owners {Γ : Ctx} {F ys : List Var} (h : MoveOK Γ F ys) : OwnersLive Γ ys := h.d.owners

theorem MoveOK.names {Γ : Ctx} {F ys : List Var} (h : MoveOK Γ F ys) :
    ∀ w ∈ ys, ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ w :=
  h.d.names

section
variable {Γ : Ctx} {ys : List Var} {x : Var} {Ey : Entry} {tz : Ty} {H : List Dep}

theorem keepCtx_xB {hf : Bool} : keepCtxB ys x Γ Ey tz H hf x = some (keepEB Ey tz H hf) := by simp [keepCtxB, setE]

theorem keepCtx_memB {hf : Bool} {w : Var} (hwx : w ≠ x) (hw : w ∈ ys) :
    keepCtxB ys x Γ Ey tz H hf w = (Γ w).map (fun E => { E with live := false, dtor := false }) := by
  simp [keepCtxB, keepPre, setE, upd_ne _ _ hwx, hw]

theorem keepCtx_neB {hf : Bool} {v : Var} (hvx : v ≠ x) (hvy : v ∉ ys) :
    keepCtxB ys x Γ Ey tz H hf v = (Γ v).map (Entry.moveAllL ys x) := by
  simp [keepCtxB, keepPre, setE, upd_ne _ _ hvx, hvy]

/-- What `keepCtx` binds: `x`, a moved owner (dead), or another binding
    moved. -/
theorem keepCtx_getB {hf : Bool} {v : Var} {E : Entry} (h : keepCtxB ys x Γ Ey tz H hf v = some E) :
    (v = x ∧ E = keepEB Ey tz H hf) ∨
      (v ≠ x ∧ v ∈ ys ∧ ∃ E0, Γ v = some E0 ∧ E = { E0 with live := false, dtor := false }) ∨
      (v ≠ x ∧ v ∉ ys ∧ ∃ E0, Γ v = some E0 ∧ E = E0.moveAllL ys x) := by
  by_cases hvx : v = x
  · subst hvx; rw [keepCtx_xB] at h; cases h; exact Or.inl ⟨rfl, rfl⟩
  by_cases hvy : v ∈ ys
  · rw [keepCtx_memB hvx hvy] at h
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
    exact Or.inr (Or.inl ⟨hvx, hvy, E0, h0, rfl⟩)
  · rw [keepCtx_neB hvx hvy] at h
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
    exact Or.inr (Or.inr ⟨hvx, hvy, E0, h0, rfl⟩)

theorem keepCtx_x : keepCtx ys x Γ Ey tz H x = some (keepE Ey tz H) := keepCtx_xB (hf := false)

theorem keepCtx_mem {w : Var} (hwx : w ≠ x) (hw : w ∈ ys) :
    keepCtx ys x Γ Ey tz H w = (Γ w).map (fun E => { E with live := false, dtor := false }) :=
  keepCtx_memB (hf := false) hwx hw

theorem keepCtx_ne {v : Var} (hvx : v ≠ x) (hvy : v ∉ ys) :
    keepCtx ys x Γ Ey tz H v = (Γ v).map (Entry.moveAllL ys x) := keepCtx_neB (hf := false) hvx hvy

/-- What `keepCtx` binds: `x`, a moved owner (dead), or another binding
    moved. -/
theorem keepCtx_get {v : Var} {E : Entry} (h : keepCtx ys x Γ Ey tz H v = some E) :
    (v = x ∧ E = keepE Ey tz H) ∨
      (v ≠ x ∧ v ∈ ys ∧ ∃ E0, Γ v = some E0 ∧ E = { E0 with live := false, dtor := false }) ∨
      (v ≠ x ∧ v ∉ ys ∧ ∃ E0, Γ v = some E0 ∧ E = E0.moveAllL ys x) := keepCtx_getB (hf := false) h

/-- A root bound in `Γ` is bound in `keepCtx` in the same mode. -/
theorem keepCtx_rootB (hx : Γ x = none) {r : Var} {Er : Entry}
    (hr : Γ r = some Er) : ∃ Er', keepCtxB ys x Γ Ey tz H hf r = some Er' ∧ Er'.mode = Er.mode := by
  have hrx : r ≠ x := fun h => by rw [h, hx] at hr; cases hr
  by_cases hry : r ∈ ys
  · exact ⟨{ Er with live := false, dtor := false }, by simp [keepCtx_memB hrx hry, hr], rfl⟩
  · exact ⟨Er.moveAllL ys x, by simp [keepCtx_neB hrx hry, hr], rfl⟩

theorem keepCtx_root (hx : Γ x = none) {r : Var} {Er : Entry}
    (hr : Γ r = some Er) : ∃ Er', keepCtx ys x Γ Ey tz H r = some Er' ∧ Er'.mode = Er.mode :=
  keepCtx_rootB (hf := false) hx hr

theorem keepE_vdeps (Ey : Entry) (tz : Ty) : (keepE Ey tz H).vdeps = Ey.held ++ H := by
  simp [keepE, Entry.vdeps, Mode.ownSlot]

theorem own_vdeps {E : Entry} (h : E.mode = .own) : E.vdeps = E.held := by
  simp [Entry.vdeps, h, Mode.ownSlot]

/-- AGORA-1173: the context after the move is well formed: every root is
    bound as before, a root at a moved owner now at `x`. -/
theorem CtxWF.keep (hwf : CtxWF Γ) (hx : Γ x = none) (hH : KeepH Γ ys (Ey.held ++ H)) :
    CtxWF (keepCtx ys x Γ Ey tz H) := by
  have hroot : ∀ r Er, Γ r = some Er → Er.mode.isRoot = true →
      ∃ Er', keepCtx ys x Γ Ey tz H r = some Er' ∧ Er'.mode.isRoot = true := fun r Er hr hm => by
    obtain ⟨Er', h1, h2⟩ := keepCtx_root (ys := ys) (Ey := Ey) (tz := tz) (H := H) hx hr
    exact ⟨Er', h1, by rw [h2]; exact hm⟩
  have hxr : ∃ Er', keepCtx ys x Γ Ey tz H x = some Er' ∧ Er'.mode.isRoot = true :=
    ⟨_, keepCtx_x, rfl⟩
  refine ⟨fun v E hv hl hn r hr => ?_, fun v E hv hdb hos hn d hd hnm => ?_, fun v E hv hd => ?_,
    fun v E hv hdb => ?_⟩
  · rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, _, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · rw [keepE_vdeps] at hr
      unfold roots at hr
      obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
      obtain ⟨_, Er, h1, h2⟩ := hH.2 d hd
      exact hroot _ Er h1 h2
    · simp at hl
    · rw [Entry.moveAllL_vdeps] at hr
      rcases roots_rootToL hr with hr | rfl
      · obtain ⟨Er, h1, h2⟩ := hwf.live v E0 h0 hl hn r hr
        exact hroot r Er h1 h2
      · exact hxr
  · rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · rw [keepE_vdeps] at hd
      obtain ⟨_, Er, h1, h2⟩ := hH.2 d hd
      exact hroot _ Er h1 h2
    · obtain ⟨Er, h1, h2⟩ := hwf.dtor _ E0 h0 hdb hos hn d (by simpa [Entry.vdeps] using hd) hnm
      exact hroot _ Er h1 h2
    · rw [Entry.moveAllL_vdeps] at hd
      rcases rootToL_mem_cases hd with ⟨hd, _⟩ | ⟨hr, _, _⟩
      · obtain ⟨Er, h1, h2⟩ := hwf.dtor v E0 h0 hdb hos hn d hd hnm
        exact hroot _ Er h1 h2
      · rw [hr]; exact hxr
  · rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · exact hd
    · simp at hd
    · exact hwf.arm v E0 h0 hd
  · rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp only [keepE, Ty.dtorViews, Bool.and_eq_true] at hdb; exact hdb.2
    · exact hwf.view _ E0 h0 hdb
    · exact hwf.view v E0 h0 hdb

/-- AGORA-1173: a reach in the moved context from anything but `x` is one
    in `Γ`, ending at a moved owner where it ends at `x`. -/
theorem Reaches.ofKeep (hwf : CtxWF Γ) (hx : Γ x = none) {a b : Var}
    (h : Reaches (keepCtx ys x Γ Ey tz H) a b)
    (ha : ∃ Ea, Γ a = some Ea ∧ Ea.live = true ∧ (Ea.ty ≠ .int ∨ Ea.mode = .rootb))
    (hax : a ≠ x) : ∃ b', Reaches Γ a b' ∧ (if b = x then b' ∈ ys else b' = b) := by
  induction h with
  | @dir a E d hv hd hnm ho =>
    obtain ⟨Ea, hEa, hal, han⟩ := ha
    rcases keepCtx_get hv with ⟨h, _⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, hay, E0, h0, rfl⟩
    · exact absurd h hax
    · rw [h0] at hEa; cases hEa
      have hd' : d ∈ Ea.vdeps := by simpa [Entry.vdeps] using hd
      obtain ⟨Er, hr, _⟩ := hwf.live _ Ea h0 hal han d.root (List.mem_map_of_mem hd')
      have hrx : d.root ≠ x := fun h => by rw [h, hx] at hr; cases hr
      exact ⟨d.root, .dir h0 hd' hnm ho, by rw [ite_eq_right hrx]⟩
    · rw [h0] at hEa; cases hEa
      rw [Entry.moveAllL_vdeps] at hd
      rcases rootToL_mem_cases hd with ⟨hd, _⟩ | ⟨hr, hnm', w, hw, k, hkm, hdy⟩
      · obtain ⟨Er, hr, _⟩ := hwf.live _ _ h0 hal han d.root (List.mem_map_of_mem hd)
        have hrx : d.root ≠ x := fun h => by rw [h, hx] at hr; cases hr
        exact ⟨d.root, .dir h0 hd hnm ho, by rw [ite_eq_right hrx]⟩
      · exact ⟨w, .dir h0 hdy (by rw [hkm] at hnm'; simpa using hnm') (fun _ h => hay (h ▸ hw)), by rw [ite_eq_left hr]; exact hw⟩
  | @thru a p b Ep h1 hp hm hl h2 ih1 ih2 =>
    have hpx : p ≠ x := fun h => by rw [h, keepCtx_x] at hp; cases hp; simp [keepE] at hm
    rcases keepCtx_get hp with ⟨h, _⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · exact absurd h hpx
    · simp at hl
    · obtain ⟨b1, i1, hb1⟩ := ih1 ha hax
      rw [ite_eq_right hpx] at hb1; subst hb1
      obtain ⟨b2, i2, hb2⟩ := ih2 ⟨E0, h0, hl, Or.inr hm⟩ hpx
      exact ⟨b2, .thru i1 h0 hm hl i2, hb2⟩

/-- ... and `x` reaches only a root of what the literal holds, or what such
    a root, a live borrowed parameter, reaches. -/
theorem Reaches.keepX {a b : Var} (h : Reaches (keepCtx ys x Γ Ey tz H) a b) (ha : a = x) :
    ∃ d ∈ Ey.held ++ H, d.root = b ∨ ∃ Ep, keepCtx ys x Γ Ey tz H d.root = some Ep ∧ Ep.mode = .rootb ∧
        Ep.live = true ∧ Reaches (keepCtx ys x Γ Ey tz H) d.root b := by
  induction h with
  | @dir a E d hv hd hnm =>
    subst ha; rw [keepCtx_x] at hv; cases hv
    rw [keepE_vdeps] at hd
    exact ⟨d, hd, .inl rfl⟩
  | thru h1 hp hm hl h2 ih1 _ =>
    rcases ih1 ha with ⟨d, hd, rfl | ⟨Eq, hq, hqm, hql, i⟩⟩
    · exact ⟨d, hd, .inr ⟨_, hp, hm, hl, h2⟩⟩
    · exact ⟨d, hd, .inr ⟨Eq, hq, hqm, hql, .thru i hp hm hl h2⟩⟩

/-- AGORA-1173: no live binding reaches itself after the move: `x` reaches
    no moved owner through what it holds (`KeepH`), and any other reach is
    one in `Γ`. -/
theorem NoSelf.keep (hns : NoSelf Γ) (hwf : CtxWF Γ) (hx : Γ x = none) (hH : KeepH Γ ys (Ey.held ++ H)) :
    NoSelf (keepCtx ys x Γ Ey tz H) := by
  intro v E hv hl hn hr
  rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨hvx, _, E0, h0, rfl⟩
  · obtain ⟨d, hd, hr | ⟨Ep, hp, hpm, hpl, hr⟩⟩ := Reaches.keepX hr rfl
    · obtain ⟨_, Er, h1, _⟩ := hH.2 d hd
      rw [hr, hx] at h1; cases h1
    · obtain ⟨hnr, Er, h1, _⟩ := hH.2 d hd
      have hdx : d.root ≠ v := fun e => by rw [e, hx] at h1; cases h1
      have hdy : d.root ∉ ys := fun hm => (hnr _ hm).1 rfl
      rw [keepCtx_ne hdx hdy, h1] at hp; cases hp
      obtain ⟨b', h, hb⟩ := Reaches.ofKeep hwf hx hr ⟨Er, h1, hpl, Or.inr hpm⟩ hdx
      rw [ite_eq_left rfl] at hb
      exact (hnr b' hb).2 Er h1 hpm hpl h
  · simp at hl
  · obtain ⟨b', h, hb⟩ := Reaches.ofKeep hwf hx hr ⟨E0, h0, hl, hn⟩ hvx
    rw [ite_eq_right hvx] at hb; subst hb
    exact hns _ E0 h0 hl hn h

/-- AGORA-1173: no live binding holds a memory dependency rooted at itself
    after the move: what `x` holds is rooted at roots of `Γ`; a re-rooted
    one is rooted at `x`, which is not the binding that holds it. -/
theorem NoSelfDep.keep (hns : NoSelfDep Γ) (hx : Γ x = none) (hH : KeepH Γ ys (Ey.held ++ H)) :
    NoSelfDep (keepCtx ys x Γ Ey tz H) := by
  intro v E hv hl hn d hd hnm ho
  rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨hvx, _, E0, h0, rfl⟩
  · rw [keepE_vdeps] at hd
    obtain ⟨_, Er, h1, _⟩ := hH.2 d hd
    intro e; rw [e, hx] at h1; cases h1
  · simp at hl
  · rw [Entry.moveAllL_vdeps] at hd
    rcases rootToL_mem_cases hd with ⟨hd, _⟩ | ⟨hr, _, _⟩
    · exact hns v E0 h0 hl hn d hd hnm ho
    · rw [hr]; exact Ne.symm hvx

/-- AGORA-1173: what a live binding names it names after the move, where no
    live binding names a moved owner (the moved values' closures name none). -/
theorem NameWF.keep (hnw : NameWF Γ) (hx : Γ x = none)
    (hyn : ∀ w ∈ ys, ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ w)
    (hH : KeepH Γ ys (Ey.held ++ H)) : NameWF (keepCtx ys x Γ Ey tz H) := by
  have hget : ∀ v E0 d, Γ v = some E0 → E0.live = true → (E0.ty ≠ .int ∨ E0.mode = .rootb) →
      d ∈ E0.vdeps → ∀ b t, d.kind = .name b t →
      ∃ Er, keepCtx ys x Γ Ey tz H d.root = some Er ∧ Er.live = true ∧ Er.held = [] ∧ Er.ty = t ∧
        Er.mode.ownSlot = true ∧ (b = .none ∨ canDo Er.mode b) ∧ t.holdsView = false := by
    intro v E0 d h0 hl hn hd b t hk
    obtain ⟨Er, hr, h1, h2, h3, h4, h5, h6⟩ := hnw v E0 h0 hl hn d hd b t hk
    have hry : d.root ∉ ys := fun hm => hyn _ hm v E0 h0 hl d hd (by rw [hk]; rfl) rfl
    have hrx : d.root ≠ x := fun h => by rw [h, hx] at hr; cases hr
    exact ⟨Er.moveAllL ys x, by rw [keepCtx_ne hrx hry, hr, Option.map_some], h1,
      by simp [h2, rootToL_nil], h3, h4, h5, h6⟩
  intro v E hv hl hn d hd b t hk
  rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · rw [keepE_vdeps] at hd
    obtain ⟨Er, hr, h1, h2, h3, h4, h5, h6⟩ := hH.1 d hd b t hk
    obtain ⟨hnr, _⟩ := hH.2 d hd
    have hry : d.root ∉ ys := fun hm => (hnr _ hm).1 rfl
    have hrx : d.root ≠ v := fun h => by rw [h, hx] at hr; cases hr
    exact ⟨Er.moveAllL ys v, by rw [keepCtx_ne hrx hry, hr, Option.map_some], h1,
      by simp [h2, rootToL_nil], h3, h4, h5, h6⟩
  · simp at hl
  · rw [Entry.moveAllL_vdeps, rootToL_name_iff (by rw [hk]; rfl)] at hd
    exact hget v E0 d h0 hl hn hd b t hk

/-- AGORA-1173: a fresh borrow stays fresh: what was rooted at a moved
    owner, one of the frame's own, is rooted at `x`, the frame's own too. -/
theorem FreshOK.keepB {hf : Bool} (hfr : FreshOK Γ) (hx : Γ x = none) : FreshOK (keepCtxB ys x Γ Ey tz H hf) := by
  intro v E hv hl hnt hbor hf
  rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · simp [keepEB] at hbor
  · simp at hl
  · obtain ⟨hne, hp⟩ := hfr v E0 h0 hl hnt hbor hf
    refine ⟨by simpa [rootToL] using hne, fun d hd => ?_⟩
    rcases rootToL_mem_cases hd with ⟨hd, _⟩ | ⟨hr, _, w, _, k, hkm, hdy⟩
    · obtain ⟨hk, Er, hr, hfm⟩ := hp d hd
      obtain ⟨Er', h1, h2⟩ := keepCtx_rootB (ys := ys) (Ey := Ey) (tz := tz) (H := H) hx hr
      exact ⟨hk, Er', h1, by rw [h2]; exact hfm⟩
    · obtain ⟨hk, _⟩ := hp _ hdy
      exact ⟨by rw [hkm]; cases k <;> simp_all [Kind.moved], _, by rw [hr]; exact keepCtx_xB, Or.inl rfl⟩

theorem FreshOK.keep (hfr : FreshOK Γ) (hx : Γ x = none) : FreshOK (keepCtx ys x Γ Ey tz H) :=
  hfr.keepB (hf := false) hx

end

section
variable {y : Var}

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

end

/-- AGORA-1174: an entry as the kills of the moving `pair` leave it: as it
    was, or ended (`killE`, an entry of a type that holds memory); left
    live, it depends on none of the moved owners. -/
def KilledFrom (ys : List Var) (E0 E : Entry) : Prop :=
  (E = E0 ∨ (E = { E0 with live := false } ∧ (E0.ty ≠ .int ∨ E0.mode = .rootb))) ∧
    (E.live = true → (E0.ty ≠ .int ∨ E0.mode = .rootb) → ∀ d ∈ E0.vdeps, d.root ∉ ys)

/-- AGORA-1174: the context the typing of the moving `pair` leaves
    (`RhsT.pair`, `PushArg.move` for each owner moved): each of `ys` dead,
    each other binding ended where it views one. -/
structure KillCtx (Γ K : Ctx) (ys : List Var) : Prop where
  dead : ∀ w ∈ ys, ∃ Ew, Γ w = some Ew ∧ K w = some { Ew with live := false, dtor := false }
  rest : ∀ v, v ∉ ys → (Γ v = none ∧ K v = none) ∨
    ∃ E0 E, Γ v = some E0 ∧ K v = some E ∧ KilledFrom ys E0 E

theorem KillCtx.nil (Γ : Ctx) : KillCtx Γ Γ [] where
  dead := fun _ h => by cases h
  rest := fun v _ => by
    cases h : Γ v with
    | none => exact .inl ⟨rfl, rfl⟩
    | some E0 => exact .inr ⟨E0, E0, rfl, rfl, .inl rfl, fun _ _ _ _ h => by cases h⟩

theorem KilledFrom.kill {ys : List Var} {E0 E : Entry} (hk : KilledFrom ys E0 E) (z : Var) :
    KilledFrom (ys ++ [z]) E0 (killE .replace false z E) := by
  obtain ⟨h1, h2⟩ := hk
  have hsame : E.ty = E0.ty ∧ E.mode = E0.mode ∧ E.vdeps = E0.vdeps := by
    rcases h1 with rfl | ⟨rfl, _⟩ <;> exact ⟨rfl, rfl, rfl⟩
  by_cases hh : hits .replace false z E = true
  · have he : killE .replace false z E = { E with live := false } := by unfold killE; rw [ite_eq_left hh]
    rw [he]
    refine ⟨?_, fun h => by simp at h⟩
    rcases h1 with rfl | ⟨rfl, hn⟩
    · refine .inr ⟨rfl, ?_⟩
      unfold hits at hh
      simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq] at hh
      exact hh.1
    · exact .inr ⟨rfl, hn⟩
  · have he : killE .replace false z E = E := by unfold killE; rw [ite_eq_right hh]
    rw [he]
    refine ⟨h1, fun hl hn d hd hm => ?_⟩
    rcases List.mem_append.mp hm with hm | hm
    · exact h2 hl hn d hd hm
    · rw [List.mem_singleton] at hm
      exact killE_replace_live (E := E) (by rw [he]; exact hl) (by rw [hsame.1, hsame.2.1]; exact hn) d
        (by rw [hsame.2.2]; exact hd) hm

theorem KillCtx.snoc {Γ K : Ctx} {ys : List Var} (h : KillCtx Γ K ys) {z : Var} {Ez : Entry}
    (hz : K z = some Ez) (hzy : z ∉ ys) :
    KillCtx Γ (setE (kill .replace false z K) z { Ez with live := false, dtor := false }) (ys ++ [z]) where
  dead := fun w hw => by
    rcases List.mem_append.mp hw with hw | hw
    · obtain ⟨Ew, h1, h2⟩ := h.dead w hw
      have hwz : w ≠ z := fun e => hzy (e ▸ hw)
      refine ⟨Ew, h1, ?_⟩
      simp only [setE, upd_ne _ _ hwz, A2.kill, h2, Option.map_some, Option.some.injEq]
      unfold killE; split <;> rfl
    · rw [List.mem_singleton] at hw; subst hw
      rcases h.rest w hzy with ⟨_, h2⟩ | ⟨E0, E, h1, h2, hk, _⟩
      · rw [h2] at hz; cases hz
      · rw [h2] at hz; cases hz
        refine ⟨E0, h1, ?_⟩
        simp only [setE, upd_same]
        rcases hk with rfl | ⟨rfl, _⟩ <;> rfl
  rest := fun v hv => by
    have hv1 : v ∉ ys := fun h' => hv (List.mem_append_left _ h')
    have hvz : v ≠ z := fun e => hv (List.mem_append_right _ (by rw [e]; exact List.mem_singleton_self _))
    have hK : (setE (kill .replace false z K) z { Ez with live := false, dtor := false }) v =
        (K v).map (killE .replace false z) := by
      simp [setE, upd_ne _ _ hvz, A2.kill]
    rw [hK]
    rcases h.rest v hv1 with ⟨h1, h2⟩ | ⟨E0, E, h1, h2, hk⟩
    · exact .inl ⟨h1, by rw [h2]; rfl⟩
    · exact .inr ⟨E0, killE .replace false z E, h1, by rw [h2]; rfl, hk.kill z⟩

/-- A move kill keeps what ending another owner asks: it changes no mode,
    no dependency, no `letd` mark, and runs no new destructor. -/
theorem EndOK.moveKill {Γ : Ctx} {y z : Var} {Ey : Entry} (hy : Γ y = some Ey) (h : EndOK Γ z) :
    EndOK (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) z := by
  have hget : ∀ v E, setE (kill .replace false y Γ) y { Ey with live := false, dtor := false } v = some E →
      ∃ E0, Γ v = some E0 ∧ E.mode = E0.mode ∧ E.vdeps = E0.vdeps ∧ E.dbind = E0.dbind ∧ E.ty = E0.ty ∧
        (E.dtor = true → E0.dtor = true) := by
    intro v E hv
    by_cases hvy : v = y
    · subst hvy; simp only [setE, upd_same, Option.some.injEq] at hv; subst hv
      exact ⟨Ey, hy, rfl, rfl, rfl, rfl, fun h => by simp at h⟩
    · simp only [setE, upd_ne _ _ hvy, A2.kill] at hv
      obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hv
      refine ⟨E0, h0, ?_⟩
      unfold killE; split <;> exact ⟨rfl, rfl, rfl, rfl, id⟩
  obtain ⟨h1, h2, h3⟩ := h
  refine ⟨fun p E hp hm d hd hb => ?_, fun v E hv hd hos => ?_, fun v E hv hdb hos hn d hd hnm => ?_⟩
  · obtain ⟨E0, h0, hm', hv', _⟩ := hget p E hp
    exact h1 p E0 h0 (hm' ▸ hm) d (hv' ▸ hd) hb
  · obtain ⟨E0, h0, hm', hv', _, ht, hdt⟩ := hget v E hv
    have := h2 v E0 h0 (hdt hd) (hm' ▸ hos)
    unfold hitsMem at this ⊢; rw [hm', hv', ht]; exact this
  · obtain ⟨E0, h0, hm', hv', hdb', ht, _⟩ := hget v E hv
    exact h3 v E0 h0 (hdb' ▸ hdb) (hm' ▸ hos) (by rw [← ht, ← hm']; exact hn) d (hv' ▸ hd) hnm

section
variable {Γ : Ctx} {ys : List Var} {x : Var} {Ey : Entry} {tz : Ty} {H : List Dep}

/-- A dependency the move roots at `x`, an owner, is no share there. -/
theorem keep_hollow_x {Γ' : Ctx} {E : Entry} (hx : Γ' x = some E) (hm : E.mode = .own) : ¬ Hollow Γ' x := by
  intro h; cases h with | rootb hp hm' _ => rw [hx] at hp; cases hp; rw [hm] at hm'; cases hm'

/-- What is clean re-rooted at `x` was clean rooted at the moved owners. -/
theorem CleanDeps.unroot {Γ' : Ctx} {Ex : Entry} (hx : Γ' x = some Ex) (hxm : Ex.mode = .own)
    (hy : ∀ w ∈ ys, ∃ Ew, Γ' w = some Ew ∧ Ew.mode.ownSlot = true) {D : List Dep}
    (h : CleanDeps Γ' (rootToL ys x D)) : CleanDeps Γ' D := by
  intro d hd
  obtain ⟨hd1, hd2⟩ := List.mem_filter.mp hd
  rcases Dep.moveToL_cases ys x d with ⟨he, _⟩ | ⟨he, hr, hnm⟩
  · exact h d (List.mem_filter.mpr ⟨he ▸ mem_rootToL_of hd1, hd2⟩)
  · obtain ⟨hs, _⟩ := h _ (List.mem_filter.mpr ⟨he ▸ mem_rootToL_of hd1, by simp [hnm]⟩)
    obtain ⟨Ew, h1, h2⟩ := hy _ hr
    refine ⟨Or.inl fun hk => ?_, .own h1 h2⟩
    rcases hs with hs | hs
    · exact hs (by show d.kind.moved = .share; rw [Kind.moved_viaPay' _ (Or.inl hk)]; exact hk)
    · exact keep_hollow_x hx hxm hs

/-- AGORA-1173: what names a package in the moved context, before it. -/
theorem PkgNames.unroot {m1 m2 : Mem} {Γ1 Γ2 : Ctx} {E : Entry} {v : Val} {i : Nat}
    (hc : ∀ D, CleanDeps Γ1 (rootToL ys x D) → CleanDeps Γ2 D)
    (hmem : ∀ r T t c d es, m1.st r = some ⟨true, some T⟩ → Sub (.node t c d es) T →
      ∃ r' T', m2.st r' = some ⟨true, some T'⟩ ∧ Sub (.node t c d es) T')
    (h : PkgNames m1 Γ1 (E.moveAllL ys x) v i) : PkgNames m2 Γ2 E v i := by
  rcases h with ⟨hm, hcl, hv⟩ | ⟨hm, hcl, hv⟩ | ⟨hm, hcl, c, r, T, t, d, es, hb, hT, hsn, hvn⟩ | ⟨hm, hcl, hv⟩
  · exact Or.inl ⟨hm, hc _ hcl, hv⟩
  · exact Or.inr (Or.inl ⟨hm, hc _ (by simpa [rootToL_append] using hcl), hv⟩)
  · obtain ⟨r', T', h1, h2⟩ := hmem r T t c d es hT hsn
    exact Or.inr (Or.inr (Or.inl ⟨hm, hc _ hcl, c, r', T', t, d, es, hb, h1, h2, hvn⟩))
  · exact Or.inr (Or.inr (Or.inr ⟨hm, hc _ hcl, hv⟩))

/-- A hollow root after the move is hollow before: a borrowed parameter's
    entry is as it was. -/
theorem Hollow.ofKeepB (hown : OwnersLive Γ ys)
    (hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.moveAllL ys x = E0) {r : Var}
    (h : Hollow (keepCtxB ys x Γ Ey tz H hf) r) : Hollow Γ r := by
  induction h with
  | @rootb p Ep hp hm _ ih =>
    rcases keepCtx_getB hp with ⟨_, rfl⟩ | ⟨_, hpy, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepEB] at hm
    · obtain ⟨Ew, h1, _, h3, _⟩ := hown p hpy
      rw [h0] at h1; cases h1; simp [h3] at hm
    · have he := hrb p E0 h0 hm
      rw [he] at ih hm
      exact .rootb h0 hm ih

theorem Hollow.ofKeep (hown : OwnersLive Γ ys)
    (hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.moveAllL ys x = E0) {r : Var}
    (h : Hollow (keepCtx ys x Γ Ey tz H) r) : Hollow Γ r :=
  Hollow.ofKeepB (hf := false) hown hrb h

/-- A clean root after the move, other than `x`, is clean before. -/
theorem Clean.ofKeepB {hf : Bool} (hwf : CtxWF Γ) (hrl : ∀ p E, Γ p = some E → E.mode = .rootb → E.live = true)
    (hx : Γ x = none) (hown : OwnersLive Γ ys)
    (hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.moveAllL ys x = E0) {r : Var}
    (h : Clean (keepCtxB ys x Γ Ey tz H hf) r) (hrx : r ≠ x) : Clean Γ r := by
  induction h with
  | @own r Er hr ho =>
    rcases keepCtx_getB hr with ⟨h, _⟩ | ⟨_, _, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · exact absurd h hrx
    · exact .own h0 ho
    · exact .own h0 ho
  | @rootb p Ep hp hm hsh _ ih =>
    rcases keepCtx_getB hp with ⟨_, rfl⟩ | ⟨_, hpy, E0, h0, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · simp [keepEB] at hm
    · obtain ⟨Ew, h1, _, h3, _⟩ := hown p hpy
      rw [h0] at h1; cases h1; simp [h3] at hm
    · have he := hrb p E0 h0 hm
      rw [he] at ih hm hsh
      refine .rootb h0 hm (fun d hd => (hsh d hd).imp id (Hollow.ofKeepB hown hrb)) (fun d hd => ih d hd ?_)
      obtain ⟨Er, hr, _⟩ := hwf.live p E0 h0 (hrl p E0 h0 hm) (Or.inr hm) d.root
        (List.mem_map_of_mem (by simp [Entry.vdeps, hm, Mode.ownSlot, (List.mem_filter.mp hd).1]))
      exact fun h => by rw [h, hx] at hr; cases hr

theorem Clean.ofKeep (hwf : CtxWF Γ) (hrl : ∀ p E, Γ p = some E → E.mode = .rootb → E.live = true)
    (hx : Γ x = none) (hown : OwnersLive Γ ys)
    (hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.moveAllL ys x = E0) {r : Var}
    (h : Clean (keepCtx ys x Γ Ey tz H) r) (hrx : r ≠ x) : Clean Γ r :=
  Clean.ofKeepB (hf := false) hwf hrl hx hown hrb h hrx

end

/-- AGORA-1173: **the invariant holds after `letv x (pair y z)` with every
    view of the moved owners kept, re-rooted at `x`** (AGORA-1174: `ys`,
    one or two of them). `hk` is the invariant of the context the
    move-and-kill typing gives (`RhsT.pair`, `KillCtx`): the store's own
    facts, and `x`'s and the moved owners'. Every other binding is as it
    was, its dependencies on a moved owner rooted at `x` (`MovedInto`):
    those the kills ended are live again, valid in the store after the
    move. -/
theorem MInv.moveKeepWith {m m' : Mem} {Γ K : Ctx} {ys : List Var} {x : Var} {Ey : Entry} {tz : Ty}
    {H : List Dep} {T' : Val} {hf : Bool}
    (hi : MInv m Γ) (hK : KillCtx Γ K ys) (hk : MInv m' (setE K x (keepEB Ey tz H hf)))
    (hmv : MovedInto m m' ys x T')
    (hsubT : ∀ t c d es, Sub (.node t c d es) T' →
      ∃ r T, m.st r = some ⟨true, some T⟩ ∧ Sub (.node t c d es) T)
    (hpkgT : ∀ i, PkgFreeId m i → PkgFreeIn T' i)
    (hown : OwnersLive Γ ys)
    (_hyn : ∀ w ∈ ys, ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ w)
    (hwf : CtxWF (keepCtxB ys x Γ Ey tz H hf)) (hns : NoSelf (keepCtxB ys x Γ Ey tz H hf))
    (hnm : NameWF (keepCtxB ys x Γ Ey tz H hf)) :
    MInv m' (keepCtxB ys x Γ Ey tz H hf) := by
  have hxy := hmv.yne
  have hx : Γ x = none := by
    have := hi.dom x; rw [hmv.wnone] at this; cases h : Γ x <;> simp_all
  have hkx : (setE K x (keepEB Ey tz H hf)) x = some (keepEB Ey tz H hf) := by simp [setE]
  have hkK : ∀ v, v ≠ x → (setE K x (keepEB Ey tz H hf)) v = K v := fun v h => by simp [setE, upd_ne _ _ h]
  have hkw : ∀ w ∈ ys, ∀ E0, Γ w = some E0 →
      (setE K x (keepEB Ey tz H hf)) w = some { E0 with live := false, dtor := false } := by
    intro w hw E0 h0
    have hwx : w ≠ x := fun e => hxy (e ▸ hw)
    obtain ⟨Ew, h1, h2⟩ := hK.dead w hw
    rw [h0] at h1; cases h1
    rw [hkK w hwx, h2]
  have hkv : ∀ v E0, v ≠ x → v ∉ ys → Γ v = some E0 →
      ∃ E, (setE K x (keepEB Ey tz H hf)) v = some E ∧ KilledFrom ys E0 E := by
    intro v E0 hvx hvy h0
    rcases hK.rest v hvy with ⟨h1, _⟩ | ⟨E1, E, h1, h2, hkf⟩
    · rw [h0] at h1; cases h1
    · rw [h0] at h1; cases h1
      exact ⟨E, by rw [hkK v hvx, h2], hkf⟩
  have hst : ∀ v, v ≠ x → v ∉ ys → m'.st v = m.st v := fun v h1 h2 => hmv.other v h2 h1
  have hkE : ∀ E0 E : Entry, KilledFrom ys E0 E → E.ty = E0.ty ∧ E.mode = E0.mode ∧
      E.path = E0.path ∧ E.held = E0.held ∧ E.dbind = E0.dbind ∧ E.dtor = E0.dtor := by
    intro E0 E h; rcases h.1 with rfl | ⟨rfl, _⟩ <;> exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
  have hrb : ∀ v E0, Γ v = some E0 → E0.mode = .rootb → E0.moveAllL ys x = E0 := by
    intro v E0 h0 hm
    have hvx : v ≠ x := fun h => by rw [h, hx] at h0; cases h0
    have hvy : v ∉ ys := fun hv => by
      obtain ⟨Ew, h1, _, h3, _⟩ := hown v hv
      rw [h0] at h1; cases h1; rw [h3] at hm; cases hm
    obtain ⟨E, hE, hkf⟩ := hkv v E0 hvx hvy h0
    have hl := hk.rootbLive v E hE (by rw [(hkE E0 E hkf).2.1]; exact hm)
    have hnd := hkf.2 hl (Or.inr hm)
    have hpv : ∀ d ∈ E0.path, d.root ∉ ys := fun d hd => hnd d (by simp [Entry.vdeps, hm, Mode.ownSlot, hd])
    have hhv : ∀ d ∈ E0.held, d.root ∉ ys := fun d hd => hnd d (by simp [Entry.vdeps, hd])
    unfold Entry.moveAllL; rw [rootToL_of_not hpv, rootToL_of_not hhv]
  have hkwo : ∀ w ∈ ys, ∃ Ew, (setE K x (keepEB Ey tz H hf)) w = some Ew ∧ Ew.mode.ownSlot = true := by
    intro w hw
    obtain ⟨Ew, h1, _, h3, _⟩ := hown w hw
    exact ⟨_, hkw w hw Ew h1, by simp [h3, Mode.ownSlot]⟩
  have hfree : ∀ i, PkgFreeId m i → PkgFreeId m' i := by
    intro i hf r T0 hr
    by_cases hrx : r = x
    · subst hrx; rw [hmv.wval] at hr; cases hr; exact hpkgT i hf
    by_cases hry : r ∈ ys
    · rw [hmv.yempty r hry] at hr; cases hr
    · rw [hst r hrx hry] at hr; exact hf r T0 hr
  have hcle : CleanLe (keepCtxB ys x Γ Ey tz H hf) (setE K x (keepEB Ey tz H hf)) :=
    CleanLe.of_entries fun v E' hv => by
      rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
      · exact ⟨_, hkx, rfl, fun _ => ⟨rfl, rfl⟩⟩
      · exact ⟨_, hkw v hvy E0 h0, rfl, fun _ => ⟨rfl, rfl⟩⟩
      · obtain ⟨E, hE, hkf⟩ := hkv v E0 hvx hvy h0
        refine ⟨_, hE, (hkE E0 E hkf).2.1.symm, fun hm => ?_⟩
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
      wf := hwf
      noSelf := hns
      rootbLive := fun p E hp hm => ?_
      rootbLt := fun p E hp hm => ?_
      names := hnm
      fresh := hi.fresh.keepB hx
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
    · subst hvx; rw [keepCtx_xB, hkx]
    by_cases hvy : v ∈ ys
    · obtain ⟨Ew, h1, _⟩ := hown v hvy
      rw [keepCtx_memB hvx hvy, h1, hkw v hvy Ew h1]; rfl
    · rw [keepCtx_neB hvx hvy]
      cases h0 : Γ v with
      | none =>
        rcases hK.rest v hvy with ⟨_, h2⟩ | ⟨E1, _, h1, _⟩
        · rw [hkK v hvx, h2]; rfl
        · rw [h0] at h1; cases h1
      | some E0 => obtain ⟨E, hE, _⟩ := hkv v E0 hvx hvy h0; rw [hE]; rfl
  · rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.slot _ _ hkx
    · exact hk.slot _ _ (hkw v hvy E0 h0)
    · obtain ⟨sl, hsl, hok, hso⟩ := hi.slot v E0 h0
      refine ⟨sl, by rw [hst v hvx hvy]; exact hsl, hok, hso.1, fun ho => ?_, fun ho => ?_⟩
      · obtain ⟨h1, h2, h3⟩ := hso.2.1 ho
        exact ⟨h1, h2, fun hl => by obtain ⟨T0, hT, hv⟩ := h3 hl; exact ⟨T0, hT, hmv.viewsOK hv⟩⟩
      · intro hl
        obtain ⟨w, hw, hv⟩ := hso.2.2 ho hl
        exact ⟨w, hw, hmv.valOK hv⟩
  · rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noInout _ _ b hkx
    · exact hk.noInout _ _ b (hkw v hvy E0 h0)
    · exact hi.noInout v E0 b h0
  · rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noRegion _ _ hkx
    · exact hk.noRegion _ _ (hkw v hvy E0 h0)
    · exact hi.noRegion v E0 h0
  · rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noDyn _ _ hkx
    · exact hk.noDyn _ _ (hkw v hvy E0 h0)
    · exact hi.noDyn v E0 h0
  · rcases keepCtx_getB hp with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.rootbLive _ _ hkx hm
    · exact hk.rootbLive _ _ (hkw p hvy E0 h0) hm
    · exact hi.rootbLive p E0 h0 hm
  · rcases keepCtx_getB hp with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.rootbLt _ _ hkx hm
    · exact hk.rootbLt _ _ (hkw p hvy E0 h0) hm
    · rw [hrb p E0 h0 hm]; exact hi.rootbLt p E0 h0 hm
  · rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.held _ _ sl T0 hkx hl hsl hT
    · exact hk.held _ _ sl T0 (hkw v hvy E0 h0) hl hsl hT
    · exact (hi.held v E0 sl T0 h0 hl (by rw [← hst v hvx hvy]; exact hsl) hT).rootToL ys x
  · rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.noPkg _ _ sl T0 hkx hsl hT
    · exact hk.noPkg _ _ sl T0 (hkw v hvy E0 h0) hsl hT
    · exact hi.noPkg v E0 sl T0 h0 (by rw [← hst v hvx hvy]; exact hsl) hT
  · rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.armed _ _ sl hkx hsl
    · exact hk.armed _ _ sl (hkw v hvy E0 h0) hsl
    · intro hdb ho T0 hT
      obtain ⟨h1, h2⟩ := hi.armed v E0 sl h0 (by rw [← hst v hvx hvy]; exact hsl) hdb ho T0 hT
      exact ⟨h1, hmv.viewsOK h2⟩
  · rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.shares _ _ sl T0 hkx hsl hso hT
    · exact hk.shares _ _ sl T0 (hkw v hvy E0 h0) hsl hso hT
    · obtain ⟨E, hE, hkf⟩ := hkv v E0 hvx hvy h0
      have := hk.shares v E sl T0 hE hsl hso hT
      rwa [(hkE E0 E hkf).1] at this
  · have hn0 := hn.mono hcle
    rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.pkgFree _ _ o vv hkx hl hs i hn0
    · exact hk.pkgFree _ _ o vv (hkw v hvy E0 h0) hl hs i hn0
    · obtain ⟨E, hE, hkf⟩ := hkv v E0 hvx hvy h0
      obtain ⟨hty, hmo, hpa, hhe, hdb, _⟩ := hkE E0 E hkf
      by_cases hal : Alive E
      · refine hk.pkgFree v _ o vv hE hal hs i ?_
        have hn1 : PkgNames m' _ E0 vv i := PkgNames.unroot (fun D hD => CleanDeps.unroot hkx rfl hkwo hD)
          (fun r T0 t c d es hr hs => ⟨r, T0, hr, hs⟩) hn0
        rcases hn1 with ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ <;>
          simp only [← hmo, ← hpa, ← hhe] at hm hc
        · exact Or.inl ⟨hm, hc, hv⟩
        · exact Or.inr (Or.inl ⟨hm, hc, hv⟩)
        · exact Or.inr (Or.inr (Or.inl ⟨hm, hc, hv⟩))
        · exact Or.inr (Or.inr (Or.inr ⟨hm, hc, hv⟩))
      · -- revived: live before, ended by a kill
        have hl0 : E0.live = true := by
          rcases hl with hl | ⟨hdb', hos⟩
          · exact hl
          · exact absurd (Or.inr ⟨by rw [hdb]; exact hdb', by rw [hmo]; exact hos⟩) hal
        have hkl : E.live = false := by
          cases h : E.live
          · rfl
          · exact absurd (Or.inl h) hal
        have hnt : E0.ty ≠ .int ∨ E0.mode = .rootb := by
          rcases hkf.1 with rfl | ⟨_, hn⟩
          · rw [hl0] at hkl; cases hkl
          · exact hn
        have hD : ∀ D, D ⊆ E0.vdeps → CleanDeps (keepCtxB ys x Γ Ey tz H hf) (rootToL ys x D) →
            CleanDeps Γ D := by
          intro D hsub hc d hd
          obtain ⟨hd1, hd2⟩ := List.mem_filter.mp hd
          rcases Dep.moveToL_cases ys x d with ⟨he, _⟩ | ⟨he, hr, hnm⟩
          · obtain ⟨hs, hcl⟩ := hc d (List.mem_filter.mpr ⟨he ▸ mem_rootToL_of hd1, hd2⟩)
            obtain ⟨Er, hEr, _⟩ := hi.wf.live v E0 h0 hl0 hnt d.root (List.mem_map_of_mem (hsub hd1))
            have hrx : d.root ≠ x := fun h => by rw [h, hx] at hEr; cases hEr
            exact ⟨hs.imp id (Hollow.ofKeepB hown hrb), Clean.ofKeepB hi.wf hi.rootbLive hx hown hrb hcl hrx⟩
          · obtain ⟨hs, _⟩ := hc _ (List.mem_filter.mpr ⟨he ▸ mem_rootToL_of hd1, by simp [hnm]⟩)
            obtain ⟨Ew, h1, _, h3, _⟩ := hown _ hr
            refine ⟨Or.inl fun hk' => ?_, .own h1 (by rw [h3]; rfl)⟩
            rcases hs with hs | hs
            · exact hs (by show d.kind.moved = .share; rw [Kind.moved_viaPay' _ (Or.inl hk')]; exact hk')
            · exact keep_hollow_x keepCtx_xB rfl hs
        refine hfree i (hi.pkgFree v E0 o vv h0 (Or.inl hl0) (by rw [← hst v hvx hvy]; exact hs) i ?_)
        have hmem : ∀ r T0 t c d es, m'.st r = some ⟨true, some T0⟩ → Sub (.node t c d es) T0 →
            ∃ r' T', m.st r' = some ⟨true, some T'⟩ ∧ Sub (.node t c d es) T' := by
          intro r T0 t c d es hr hsn
          by_cases hrx : r = x
          · subst hrx; rw [hmv.wval] at hr; cases hr; exact hsubT t c d es hsn
          by_cases hry : r ∈ ys
          · rw [hmv.yempty r hry] at hr; cases hr
          · rw [hst r hrx hry] at hr; exact ⟨r, T0, hr, hsn⟩
        rcases hn with ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, c, r, T0, t, d, es, hb, hT, hsn, hvn⟩ | ⟨hm, hc, hv⟩
        · have hnos : E0.mode.ownSlot = false := by
            rcases hm with h | h <;> simp only [Entry.moveAllL_mode] at h <;> simp [h, Mode.ownSlot]
          exact Or.inl ⟨hm, hD _ (fun d h => by simp [Entry.vdeps, hnos, h]) hc, hv⟩
        · have hnos : E0.mode.ownSlot = false := by
            rcases hm with h | h <;> simp only [Entry.moveAllL_mode] at h <;> simp [h, Mode.ownSlot]
          exact Or.inr (Or.inl ⟨hm, hD _ (fun d h => by simpa [Entry.vdeps, hnos] using h)
            (by simpa [rootToL_append] using hc), hv⟩)
        · obtain ⟨r', T', h1, h2⟩ := hmem r T0 t c d es hT hsn
          exact Or.inr (Or.inr (Or.inl ⟨hm, hD _ (fun d h => by simp [Entry.vdeps, h]) hc, c, r', T', t, d,
            es, hb, h1, h2, hvn⟩))
        · exact Or.inr (Or.inr (Or.inr ⟨hm, hD _ (fun d h => by simp [Entry.vdeps, h]) hc, hv⟩))
  · -- AGORA-1179: `x`'s tree is the context's; a moved owner holds none; any
    -- other holds the views of its own tree it held
    rcases keepCtx_getB hv with ⟨rfl, rfl⟩ | ⟨_, hvy, E0, h0, rfl⟩ | ⟨hvx, hvy, E0, h0, rfl⟩
    · exact hk.selfOwn _ _ T hkx hT ho
    · rw [hmv.yempty v hvy] at hT; cases hT
    · rw [hst v hvx hvy] at hT
      refine hi.selfOwn v E0 T h0 hT ?_
      rcases ho with ⟨hl, hof⟩ | hdb
      · refine Or.inl ⟨hl, fun d hd hk' hr => hof d ?_ hk' hr⟩
        have he : d.moveToL ys x = d := by
          unfold Dep.moveToL; rw [ite_eq_right (fun h => hvy (hr ▸ h.1))]
        exact he ▸ mem_rootToL_of hd
      · exact Or.inr hdb

/-- `MInv.moveKeepWith`, the context facts the literal's recorded holdings
    give (`KeepH`). -/
theorem MInv.moveKeep {m m' : Mem} {Γ K : Ctx} {ys : List Var} {x : Var} {Ey : Entry} {tz : Ty}
    {H : List Dep} {T' : Val}
    (hi : MInv m Γ) (hK : KillCtx Γ K ys) (hk : MInv m' (setE K x (keepE Ey tz H)))
    (hmv : MovedInto m m' ys x T')
    (hsubT : ∀ t c d es, Sub (.node t c d es) T' →
      ∃ r T, m.st r = some ⟨true, some T⟩ ∧ Sub (.node t c d es) T)
    (hpkgT : ∀ i, PkgFreeId m i → PkgFreeIn T' i)
    (hown : OwnersLive Γ ys)
    (hyn : ∀ w ∈ ys, ∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ w)
    (hH : KeepH Γ ys (Ey.held ++ H)) :
    MInv m' (keepCtx ys x Γ Ey tz H) := by
  have hx : Γ x = none := by
    have := hi.dom x; rw [hmv.wnone] at this; cases h : Γ x <;> simp_all
  exact hi.moveKeepWith hK hk hmv hsubT hpkgT hown hyn (hi.wf.keep hx hH) (hi.noSelf.keep hi.wf hx hH)
    (hi.names.keep hx hyn hH)

/-! ### The second field (AGORA-1174) -/

/-- The kept second field is not the moved owner. -/
theorem KeepZ.ne {Γ : Ctx} {y z : Var} {Ey Ez : Entry} {H : List Dep} {zs : List Var} (h : KeepZ y z Ez H zs)
    (hy : Γ y = some Ey) (hym : Ey.mode = .own) (hz : Γ z = some Ez) : z ≠ y := by
  cases h with
  | int _ hm => intro e; rw [e, hy] at hz; cases hz; rw [hym] at hm; cases hm
  | slice _ hm _ => intro e; rw [e, hy] at hz; cases hz; rcases hm with hm | hm <;> rw [hym] at hm <;> cases hm
  | own _ hzy => exact hzy

/-- What the second field moves beside `y`: itself, or nothing. -/
theorem KeepZ.mem {y z : Var} {Ez : Entry} {H : List Dep} {zs : List Var} (h : KeepZ y z Ez H zs)
    {w : Var} (hw : w ∈ zs) : w = z := by
  cases h with
  | int => cases hw
  | slice => cases hw
  | own => simpa using hw

/-- A copied second field: an integer or a view, borrowed, no owner moved. -/
theorem KeepZ.bor_inv {y z : Var} {Ez : Entry} {H : List Dep} {zs : List Var} (h : KeepZ y z Ez H zs)
    (hzo : Ez.mode.ownSlot = false) : zs = [] := by
  cases h with
  | int => rfl
  | slice => rfl
  | own hm => rw [hm] at hzo; cases hzo

/-- A moved second field: an owner, moved beside `y`. -/
theorem KeepZ.own_inv {y z : Var} {Ez : Entry} {H : List Dep} {zs : List Var} (h : KeepZ y z Ez H zs)
    (hzo : Ez.mode.ownSlot = true) : Ez.mode = .own ∧ z ≠ y ∧ H = Ez.held ∧ zs = [z] := by
  cases h with
  | int _ hm => rw [hm] at hzo; cases hzo
  | slice _ hm _ => rcases hm with hm | hm <;> rw [hm] at hzo <;> cases hzo
  | own hm hzy => exact ⟨hm, hzy, rfl, rfl⟩

/-- The second field's type holds no destructor: an integer, a view, or a
    moved owner that holds none (`MoveOK`). -/
theorem KeepZ.noDtor {Γ : Ctx} {F : List Var} {y z : Var} {Ez : Entry} {H : List Dep} {zs : List Var}
    (h : KeepZ y z Ez H zs) (hys : MoveOK Γ F (y :: zs)) (hz : Γ z = some Ez) : Ez.ty.holdsDtor = false := by
  cases h with
  | int ht _ => rw [ht]; rfl
  | slice ht _ _ => rw [ht]; rfl
  | own _ _ =>
    obtain ⟨Ew, h1, _, _, _, h5, _⟩ := hys z (by simp)
    rw [hz] at h1; cases h1; exact h5

/-- ... a `.replace` of `y` leaves it as it is: it depends on nothing rooted
    at `y`. -/
theorem KeepZ.noHit {y z : Var} {Ez : Entry} {H : List Dep} {zs : List Var} (h : KeepZ y z Ez H zs)
    (hH : ∀ d ∈ H, d.root ≠ y) : hits .replace false y Ez = false := by
  have hn : Ez.ty = .int ∧ Ez.mode = .bor ∨ ∀ d ∈ Ez.vdeps, d.root ≠ y := by
    cases h with
    | int ht hm => exact .inl ⟨ht, hm⟩
    | slice _ _ hn => exact .inr hn
    | own hm _ => rw [own_vdeps hm]; exact .inr hH
  rcases hn with ⟨ht, hm⟩ | hn
  · simp [hits, ht, hm]
  unfold hits
  have : Ez.vdeps.any (fun d => d.root == y && Eff.replace.kills false d.kind) = false := by
    rw [List.any_eq_false]; intro d hd; simp [hn d hd]
  rw [this, Bool.and_false]

/-- ... a copied one's value holds no node and no package. -/
theorem KeepZ.flat {y z : Var} {Ez : Entry} {H : List Dep} {zs : List Var} (h : KeepZ y z Ez H zs)
    (hzo : Ez.mode.ownSlot = false) {m : Mem} {T : Val}
    {P D : List Dep} (hv : ValOK m Ez.ty T P D) :
    (∀ t c d es, ¬ Sub (.node t c d es) T) ∧ (∀ fs te ms ev cs, ¬ Sub (.pkg fs te ms ev cs) T) := by
  cases h with
  | int ht _ => rw [ht] at hv; cases hv; exact ⟨fun _ _ _ _ h => (by cases h), fun _ _ _ _ _ h => (by cases h)⟩
  | slice ht _ _ =>
    rw [ht] at hv
    cases hv <;> exact ⟨fun _ _ _ _ h => (by cases h), fun _ _ _ _ _ h => (by cases h)⟩
  | own hm => rw [hm] at hzo; cases hzo

/-- ... each of what a copied one adds to the literal is rooted at the view
    itself, a borrowed parameter, or at a root one of its own dependencies
    names. -/
theorem KeepZ.cases_mem {y z : Var} {Ez : Entry} {H : List Dep} {zs : List Var} (h : KeepZ y z Ez H zs)
    (hzo : Ez.mode.ownSlot = false) {d : Dep} (hd : d ∈ H) :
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
      · obtain ⟨e, he, rfl⟩ := List.mem_map.mp hd
        exact .inr ⟨e, by simp [Entry.vdeps, hzo, he], rfl⟩
    · exact .inr ⟨d, List.mem_append_right _ hd, rfl⟩
  | own hm => rw [hm] at hzo; cases hzo

/-- ... so what the second field adds is rooted at roots of `Γ`, ... -/
theorem KeepZ.roots {Γ : Ctx} {y z : Var} {Ez : Entry} {H : List Dep} {zs : List Var} (h : KeepZ y z Ez H zs)
    (hwf : CtxWF Γ) (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzt : ∀ w ∈ zs, Ez.ty ≠ .int) :
    ∀ d ∈ H, ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true := fun d hd => by
  by_cases hzo : Ez.mode.ownSlot = true
  · obtain ⟨hm, _, rfl, rfl⟩ := h.own_inv hzo
    exact hwf.live z Ez hz hzl (Or.inl (hzt z (by simp))) d.root
      (List.mem_map_of_mem (by rw [own_vdeps hm]; exact hd))
  · have hzo' : Ez.mode.ownSlot = false := by simpa using hzo
    obtain ⟨ht, ⟨hr, hm⟩ | ⟨e, he, hr⟩⟩ := h.cases_mem hzo' hd
    · exact ⟨Ez, by rw [hr]; exact hz, by rw [hm]; rfl⟩
    · rw [← hr]; exact hwf.live z Ez hz hzl (Or.inl ht) e.root (List.mem_map_of_mem he)

/-- ... and named as the second field names them. -/
theorem KeepZ.named {Γ : Ctx} {y z : Var} {Ez : Entry} {H : List Dep} {zs : List Var} (h : KeepZ y z Ez H zs)
    (hn : NameWF Γ) (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzt : ∀ w ∈ zs, Ez.ty ≠ .int) :
    DepsNamed Γ H := by
  cases h with
  | int => exact DepsNamed.nil _
  | slice ht _ _ =>
    have hN := hn z Ez hz hzl (Or.inl (by rw [ht]; simp))
    exact (derive_named hN rfl).append hN.held
  | own _ _ => exact (hn z Ez hz hzl (Or.inl (hzt z (by simp)))).held

/-- ... a view or integer second field holds nothing rooted at `y`, ... -/
theorem KeepZ.root_ne {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H []) (hzy : z ≠ y) :
    ∀ d ∈ H, d.root ≠ y := fun d hd => by
  cases h with
  | int => cases hd
  | slice ht hm hn hsv =>
    have hzo : Ez.mode.ownSlot = false := by rcases hm with hm | hm <;> rw [hm] <;> rfl
    obtain ⟨_, ⟨hr, _⟩ | ⟨e, he, hr⟩⟩ := (KeepZ.slice ht hm hn hsv).cases_mem hzo hd
    · rw [hr]; exact hzy
    · rw [← hr]; exact hn e he

/-- ... and (AGORA-1174) what such a field adds is a `KeepH` of the one
    moved owner, given the reach condition at a borrowed parameter. -/
theorem KeepZ.keepH {Γ : Ctx} {y z : Var} {Ez : Entry} {H : List Dep} (h : KeepZ y z Ez H []) (hwf : CtxWF Γ)
    (hn : NameWF Γ) (hz : Γ z = some Ez) (hzl : Ez.live = true)
    (hnr : ∀ d ∈ H, ∀ Ep, Γ d.root = some Ep → Ep.mode = .rootb → Ep.live = true → ¬ Reaches Γ d.root y)
    (hzy : z ≠ y) : KeepH Γ [y] H :=
  ⟨h.named hn hz hzl (by simp), fun d hd =>
    ⟨fun w hw => by
      rw [List.mem_singleton] at hw; subst hw; exact ⟨h.root_ne hzy d hd, hnr d hd⟩,
     h.roots hwf hz hzl (by simp) d hd⟩⟩

/-- AGORA-1173: what `pair y z` types as when `y`, an owner of a type that
    holds memory, is moved in, and `z` copied (an integer, or AGORA-1174 a
    view) or moved too (AGORA-1174, an owner): the context it leaves kills
    what views a moved owner (`KillCtx`). -/
theorem RhsT.keepPair0 {Γ : Ctx} {F : List Var} {y z : Var} {Ey Ez : Entry} {H : List Dep} {zs : List Var}
    (hy : Γ y = some Ey) (hys : MoveOKd Γ F (y :: zs))
    (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzk : KeepZ y z Ez H zs)
    (hH : KeepH Γ (y :: zs) (Ey.held ++ H)) :
    ∃ K, RhsT Γ F (.pair y z) (keepE Ey (.prod Ey.ty Ez.ty) H) K ∧ KillCtx Γ K (y :: zs) := by
  obtain ⟨Ey', hy', hyl, hym, hyo, hyF, hyend, _, hyof⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  have hzy : z ≠ y := hzk.ne hy hym hz
  have hHy : ∀ d ∈ H, d.root ≠ y := fun d hd => ((hH.2 d (List.mem_append_right _ hd)).1 y (by simp)).1
  have hK1 : KillCtx Γ (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) [y] :=
    (KillCtx.nil Γ).snoc hy (by simp)
  have hz1 : (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) z = some Ez := by
    simp [setE, upd_ne _ _ hzy, A2.kill, hz, killE, hzk.noHit hHy]
  have hmv := PushArg.move (F := F) (t := Ey.ty) hyo hym hyF hyend.1 hyend.2.1 hyof
  cases hzk with
  | int ht hm =>
    refine ⟨_, ?_, hK1⟩
    have h := RhsT.pair (F := F) hy hyl hmv hz1 hzl (by rw [ht]; exact PushArg.int)
      (fun h => by rw [hm] at h; cases h) ⟨Ty.sliceFlat_of_owning hyo, by rw [ht]; rfl⟩
    simpa [keepE, ht] using h
  | slice ht hm _ hsv =>
    refine ⟨_, ?_, hK1⟩
    have h := RhsT.pair (F := F) hy hyl hmv hz1 hzl (by rw [ht]; exact PushArg.slice hm)
      (fun h => by rcases hm with hm | hm <;> rw [hm] at h <;> cases h)
      ⟨Ty.sliceFlat_of_owning hyo, by rw [ht]; simpa [Ty.sliceFlat] using hsv⟩
    simpa [keepE] using h
  | own hzm _ =>
    obtain ⟨Ez', hz', _, _, hzo, hzF, hzend, _, hzof⟩ := hys z (by simp)
    rw [hz] at hz'; cases hz'
    have hend1 := EndOK.moveKill hy hzend
    have hK2 := hK1.snoc hz1 (by simp [hzy])
    refine ⟨_, ?_, hK2⟩
    have h := RhsT.pair (F := F) hy hyl hmv hz1 hzl
      (PushArg.move (F := F) (t := Ez.ty) hzo hzm hzF hend1.1 hend1.2.1 hzof)
      (fun _ hr => by
        obtain ⟨d, hd, hdr⟩ := List.mem_map.mp hr
        exact ((hH.2 d (List.mem_append_left _ hd)).1 z (by simp)).1 hdr)
      ⟨Ty.sliceFlat_of_owning hyo, Ty.sliceFlat_of_owning hzo⟩
    simpa [keepE] using h

/-- AGORA-1177: ... and the literal with the owner second (`SwapOK`), behind
    a field copied in: the same entry, as the owner holds nothing. -/
theorem RhsT.keepPair {Γ : Ctx} {F : List Var} {y z : Var} {Ey Ez : Entry} {H : List Dep} {zs : List Var}
    {sw : Bool} (hy : Γ y = some Ey) (hys : MoveOKd Γ F (y :: zs))
    (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzk : KeepZ y z Ez H zs)
    (hH : KeepH Γ (y :: zs) (Ey.held ++ H)) (hsw : SwapOK sw zs Ey) :
    ∃ K, RhsT Γ F (Rhs.kpair sw y z) (keepE Ey (Ty.kprod sw Ey.ty Ez.ty) H) K ∧ KillCtx Γ K (y :: zs) := by
  cases sw
  · exact RhsT.keepPair0 hy hys hz hzl hzk hH
  obtain ⟨rfl, hEh, -⟩ := hsw rfl
  obtain ⟨Ey', hy', hyl, hym, hyo, hyF, hyend, _, hyof⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  have hzy : z ≠ y := hzk.ne hy hym hz
  have hHy : ∀ d ∈ H, d.root ≠ y := fun d hd => ((hH.2 d (List.mem_append_right _ hd)).1 y (by simp)).1
  have hK1 : KillCtx Γ (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) [y] :=
    (KillCtx.nil Γ).snoc hy (by simp)
  have hmv := PushArg.move (F := F) (t := Ey.ty) hyo hym hyF hyend.1 hyend.2.1 hyof
  cases hzk with
  | int ht hm =>
    refine ⟨_, ?_, hK1⟩
    have h := RhsT.pair (F := F) hz hzl (by rw [ht]; exact PushArg.int) hy hyl hmv (fun _ h => by simp [roots] at h)
      ⟨by rw [ht]; rfl, Ty.sliceFlat_of_owning hyo⟩
    simpa [keepE, ht, hEh] using h
  | slice ht hm _ hsv =>
    refine ⟨_, ?_, hK1⟩
    have h := RhsT.pair (F := F) hz hzl (by rw [ht]; exact PushArg.slice hm) hy hyl hmv (fun _ hr => by
      obtain ⟨d, hd, hdr⟩ := List.mem_map.mp hr
      exact hHy d hd hdr) ⟨by rw [ht]; simpa [Ty.sliceFlat] using hsv, Ty.sliceFlat_of_owning hyo⟩
    simpa [keepE, hEh] using h

theorem Sub.of_int {n : Nat} {v : Val} (h : Sub v (.int n)) : v = .int n := by
  cases h; rfl

/-- AGORA-1174: what the literal is recorded as holding, beyond what its
    fields hold (`KeepUp`), is memory of roots bound in the context the
    moving `pair` leaves: they are bound before it, and the move keeps
    their modes (`KillCtx`). -/
theorem KillCtx.heldUp {Γ K : Ctx} {ys : List Var} (hK : KillCtx Γ K ys) {E : Entry} {Ey : Entry}
    {Hz H : List Dep} (hE : E.held = Ey.held ++ Hz) (hH : KeepH Γ ys (Ey.held ++ H)) (hup : KeepUp Hz H) :
    HeldUp K E (Ey.held ++ H) := by
  refine ⟨fun d hd => ?_, fun d hd => ?_⟩
  · rw [hE] at hd
    rcases List.mem_append.mp hd with h | h
    · exact List.mem_append_left _ h
    · exact List.mem_append_right _ (hup.1 h)
  · rcases List.mem_append.mp hd with h | h
    · exact Or.inl (by rw [hE]; exact List.mem_append_left _ h)
    rcases hup.2 d h with h' | hnm
    · exact Or.inl (by rw [hE]; exact List.mem_append_right _ h')
    refine Or.inr ⟨hnm, ?_⟩
    obtain ⟨Er, hEr, hro⟩ := (hH.2 d hd).2
    by_cases hw : d.root ∈ ys
    · obtain ⟨Ew, h1, h2⟩ := hK.dead _ hw
      rw [hEr] at h1; cases h1
      exact ⟨_, h2, hro⟩
    · rcases hK.rest _ hw with ⟨h1, _⟩ | ⟨E0, E1, h0, h1, hkf⟩
      · rw [hEr] at h1; cases h1
      · rw [hEr] at h0; cases h0
        refine ⟨E1, h1, ?_⟩
        rcases hkf.1 with rfl | ⟨rfl, _⟩
        · exact hro
        · exact hro

/-- AGORA-1180: what an enum literal of `y` types as, `y` moved in: the
    context it leaves kills what views `y` (`KillCtx`). -/
theorem RhsT.keepInj {Γ : Ctx} {F : List Var} {y : Var} {Ey : Entry} {a : Ty} {b : Bool}
    (hy : Γ y = some Ey) (hys : MoveOK Γ F [y]) (ha : a.ok = true) (had : a.holdsDtor = false)
    (haf : a.sliceFlat = true) :
    ∃ K, RhsT Γ F (Rhs.kinj b y a) (keepE Ey (Ty.ksum b Ey.ty a) []) K ∧ KillCtx Γ K [y] := by
  obtain ⟨Ey', hy', hyl, hym, hyo, hyd, hyF, hyend, _, hyof⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  have hK1 : KillCtx Γ (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) [y] :=
    (KillCtx.nil Γ).snoc hy (by simp)
  have hmv := PushArg.move (F := F) (t := Ey.ty) hyo hym hyF hyend.1 hyend.2.1 hyof
  refine ⟨_, ?_, hK1⟩
  have hdv : (Ty.ksum b Ey.ty a).dtorViews = false :=
    Ty.dtorViews_of_holdsDtor (by cases b <;> simp [Ty.ksum, Ty.holdsDtor, hyd, had])
  cases b
  · have h := RhsT.inl (F := F) hy hyl hmv ha ⟨Ty.sliceFlat_of_owning hyo, haf⟩
    simp only [Ty.ksum_false] at hdv
    simpa [keepE, hdv] using h
  · have h := RhsT.inr (F := F) hy hyl hmv ha ⟨Ty.sliceFlat_of_owning hyo, haf⟩
    simp only [Ty.ksum_true] at hdv
    simpa [keepE, hdv] using h

/-- AGORA-1180: **the step of `letv x (inl y _)` / `letv x (inr _ y)`
    keeps the invariant with every view of `y` kept, rooted at `x`**
    (`MInv.moveKeep`): `y`'s tree is `x`'s, under the variant. -/
theorem MInv.keepStepInj {m m1 : Mem} {Γ : Ctx} {F : List Var} {x y : Var} {Ey : Entry} {a : Ty} {b : Bool}
    {v : Val} {o : Bool}
    (hi : MInv m Γ) (hanch : RootbAnch Γ F) (hno : ∀ w ∈ (Rhs.kinj b y a).vars, w ∉ F → NoHeld Γ w)
    (hy : Γ y = some Ey) (hys : MoveOK Γ F [y]) (ha : a.ok = true) (had : a.holdsDtor = false)
    (haf : a.sliceFlat = true) (hH : KeepH Γ [y] Ey.held)
    (hx : Γ x = none) (hxn : x < m.nv) (he : EvalR m (Rhs.kinj b y a) (.ok v o m1)) :
    MInv (m1.set x ⟨o, some v⟩) (keepCtx [y] x Γ Ey (Ty.ksum b Ey.ty a) []) := by
  obtain ⟨K, hr, hK⟩ := RhsT.keepInj (b := b) hy hys ha had haf
  obtain ⟨post, out⟩ := rhs_pres hi hanch hr he hno
  obtain ⟨Ey', hy', hyl, hym, _, hyd, _⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  have hdv : (Ty.ksum b Ey.ty a).dtorViews = false :=
    Ty.dtorViews_of_holdsDtor (by cases b <;> simp [Ty.ksum, Ty.holdsDtor, hyd, had])
  have hown := hys.owners
  have hxy : x ∉ [y] := hown.not_mem hx
  have hx1 : K x = none := by
    rcases hK.rest x hxy with ⟨_, h⟩ | ⟨E0, _, h0, _⟩
    · exact h
    · rw [hx] at h0; cases h0
  have hxn1 : x < m1.nv := by rw [post.nv]; exact hxn
  have hk := post.inv.add hx1 hxn1 out (fun h => by simp [keepE, hdv] at h)
    (fun h => by simp [keepE, hdv] at h) (fun h => by simp [keepE, hdv] at h)
    (FreshE.of_ownSlot (by simp [keepE, Mode.ownSlot]))
  have hyx : y ≠ x := fun h => hxy (by rw [← h]; simp)
  have hmx : m.st x = none := by
    have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
  obtain ⟨sly, hsly, _, hsoy⟩ := hi.slotS y Ey hy (hi.noDyn y Ey hy)
  have hyown : sly.own = true := by rw [hsoy.1, hym]; rfl
  -- the run: `y`'s tree taken, under the variant
  obtain ⟨T, hT, rfl, rfl, rfl⟩ : ∃ T, m.st y = some ⟨true, some T⟩ ∧
      v = cond b (.inr T) (.inl T) ∧ o = true ∧ m1 = m.set y ⟨true, none⟩ := by
    cases b <;> simp only [Rhs.kinj, Bool.cond_false, Bool.cond_true] at he
    · cases he with
      | inl h1 =>
        cases h1 with
        | bor hb _ => rw [hsly] at hb; cases hb; simp at hyown
        | own hb => exact ⟨_, hb, rfl, rfl, rfl⟩
    · cases he with
      | inr h1 =>
        cases h1 with
        | bor hb _ => rw [hsly] at hb; cases hb; simp at hyown
        | own hb => exact ⟨_, hb, rfl, rfl, rfl⟩
  have hmv : MovedInto m ((m.set y ⟨true, none⟩).set x ⟨true, some (cond b (.inr T) (.inl T))⟩) [y] x
      (cond b (.inr T) (.inl T)) :=
    { blk := by simp
      other := fun r h1 h2 => by
        simp only [List.mem_singleton] at h1
        simp [upd_ne _ _ h1, upd_ne _ _ h2]
      yne := hxy
      wnone := hmx
      yempty := fun w hw => by
        rw [List.mem_singleton] at hw; subst hw; simp [upd_ne _ _ hyx]
      yval := fun w hw => by
        rw [List.mem_singleton] at hw; subst hw
        exact ⟨T, hT, fun n h => by cases b; exact .inl h; exact .inr h⟩
      wval := by simp }
  refine MInv.moveKeep hi hK hk hmv (fun t c d es h => ?_) (fun i hf => ?_) hown hys.names (by simpa using hH)
  · cases b
    · cases h with
      | inl h => exact ⟨y, T, hT, h⟩
    · cases h with
      | inr h => exact ⟨y, T, hT, h⟩
  · intro fs te ms ev cs hs
    cases b
    · cases hs with
      | inl h => exact hf y T hT fs te ms ev cs h
    · cases hs with
      | inr h => exact hf y T hT fs te ms ev cs h

/-- AGORA-1173: **the step of `letv x (pair y z)` keeps the invariant with
    every view of `y` kept, rooted at `x`** (`MInv.moveKeep`); AGORA-1174:
    with `z` an integer, a view, or an owner moved too, and as `letdk`
    has it: of a destructor type, recorded as holding more (`KeepUp`). -/
theorem MInv.keepStep {m m1 : Mem} {Γ : Ctx} {F : List Var} {x y z : Var} {Ey Ez : Entry} {H : List Dep}
    {zs : List Var} {v : Val} {o : Bool} {Hz : List Dep} {sw : Bool}
    (hi : MInv m Γ) (hanch : RootbAnch Γ F) (hno : ∀ w ∈ (Rhs.kpair sw y z).vars, w ∉ F → NoHeld Γ w)
    (hy : Γ y = some Ey) (hys : MoveOKd Γ F (y :: zs))
    (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzk : KeepZ y z Ez Hz zs)
    (hH : KeepH Γ (y :: zs) (Ey.held ++ H)) (hup : KeepUp Hz H) (hsw : SwapOK sw zs Ey)
    (hx : Γ x = none) (hxn : x < m.nv) (he : EvalR m (Rhs.kpair sw y z) (.ok v o m1))
    {t : Ty} (ht : t = Ty.kprod sw Ey.ty Ez.ty ∨ ∃ f, t = .dtor f (Ty.kprod sw Ey.ty Ez.ty)) :
    MInv (m1.set x ⟨o, some v⟩) (keepCtx (y :: zs) x Γ Ey t H) := by
  have hsub : Ey.held ++ Hz ⊆ Ey.held ++ H := fun d hd => by
    rcases List.mem_append.mp hd with h | h
    · exact List.mem_append_left _ h
    · exact List.mem_append_right _ (hup.1 h)
  obtain ⟨K, hr, hK⟩ := RhsT.keepPair hy hys hz hzl hzk (hH.mono hsub) hsw
  obtain ⟨post, out0⟩ := rhs_pres hi hanch hr he hno
  -- AGORA-1174: recorded as holding `H` (`KeepUp`)
  have outw := out0.widen rfl (hK.heldUp (E := keepE Ey (Ty.kprod sw Ey.ty Ez.ty) Hz) rfl hH hup)
  -- AGORA-1174: the literal of a destructor type (`letdk`) is the pair,
  -- retyped, and armed if it holds views
  have out : RhsOut m1 K (keepE Ey t H) v o := by
    rcases ht with rfl | ⟨f, rfl⟩
    · exact outw
    · have := (outw.retype (f := f) rfl (Or.inl rfl) (by cases sw <;> rfl)).setDtor
        (Ty.dtor f (Ty.kprod sw Ey.ty Ez.ty)).dtorViews (Ty.dtor f (Ty.kprod sw Ey.ty Ez.ty)).dtorViews
      simpa [keepE] using this
  have hown := hys.owners
  have hxy : x ∉ y :: zs := hown.not_mem hx
  have hx1 : K x = none := by
    rcases hK.rest x hxy with ⟨_, h⟩ | ⟨E0, _, h0, _⟩
    · exact h
    · rw [hx] at h0; cases h0
  have hxn1 : x < m1.nv := by rw [post.nv]; exact hxn
  have hk := post.inv.add hx1 hxn1 out (fun h => by simpa [keepE] using h)
    (fun h => by
      rcases ht with rfl | ⟨f, rfl⟩
      · simp [keepE] at h
      · simp only [keepE, Ty.dtorViews, Bool.and_eq_true] at h; exact h.2)
    (fun h => by simpa [keepE] using h) (FreshE.of_ownSlot (by simp [keepE, Mode.ownSlot]))
  obtain ⟨Ey', hy', hyl, hym, _⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  have hzy : z ≠ y := hzk.ne hy hym hz
  have hyx : y ≠ x := fun h => hxy (by rw [← h]; simp)
  have hmx : m.st x = none := by
    have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
  obtain ⟨sly, hsly, _, hsoy⟩ := hi.slotS y Ey hy (hi.noDyn y Ey hy)
  have hyown : sly.own = true := by rw [hsoy.1, hym]; rfl
  obtain ⟨slz, hslz, _, hsoz⟩ := hi.slotS z Ez hz (hi.noDyn z Ez hz)
  cases sw <;> simp only [Rhs.kpair, Bool.cond_false, Bool.cond_true] at he
  · -- the owner first
    cases he with
    | pair htk1 htk2 =>
      rename_i Ty Tz' m2
      cases htk1 with
      | bor hb _ => rw [hsly] at hb; cases hb; simp at hyown
      | own hb =>
      by_cases hzo : Ez.mode.ownSlot = true
      · -- `z` moved too
        obtain ⟨_, _, rfl, rfl⟩ := hzk.own_inv hzo
        have hzown : slz.own = true := by rw [hsoz.1, hzo]
        have hzx : z ≠ x := fun h => hxy (by rw [← h]; simp)
        cases htk2 with
        | bor hb2 _ =>
          simp only [Mem.set_st, upd_ne _ _ hzy] at hb2; rw [hslz] at hb2; cases hb2; simp at hzown
        | own hb2 =>
        simp only [Mem.set_st, upd_ne _ _ hzy] at hb2
        have hmv : MovedInto m ((((m.set y ⟨true, none⟩)).set z ⟨true, none⟩).set x
            ⟨true, some (.pair Ty Tz')⟩) [y, z] x (.pair Ty Tz') :=
          { blk := by simp
            other := fun r h1 h2 => by
              simp only [List.mem_cons, List.not_mem_nil, or_false, not_or] at h1
              simp [upd_ne _ _ h1.1, upd_ne _ _ h1.2, upd_ne _ _ h2]
            yne := hxy
            wnone := hmx
            yempty := fun w hw => by
              simp only [List.mem_cons, List.not_mem_nil, or_false] at hw
              rcases hw with rfl | rfl
              · simp [upd_ne _ _ hyx, upd_ne _ _ hzy.symm]
              · simp [upd_ne _ _ hzx]
            yval := fun w hw => by
              simp only [List.mem_cons, List.not_mem_nil, or_false] at hw
              rcases hw with rfl | rfl
              · exact ⟨Ty, hb, fun n h => .fst h⟩
              · exact ⟨Tz', hb2, fun n h => .snd h⟩
            wval := by simp }
        refine MInv.moveKeep hi hK hk hmv (fun t c d es h => ?_) (fun i hf => ?_) hown hys.names hH
        · cases h with
          | fst h => exact ⟨_, Ty, hb, h⟩
          | snd h => exact ⟨z, Tz', hb2, h⟩
        · intro fs te ms ev cs hs
          cases hs with
          | fst h => exact hf _ Ty hb fs te ms ev cs h
          | snd h => exact hf z Tz' hb2 fs te ms ev cs h
      · -- `z` copied: an integer or a view
        have hzo' : Ez.mode.ownSlot = false := by simpa using hzo
        have hzs := hzk.bor_inv hzo'; subst hzs
        have hzown : slz.own = false := by rw [hsoz.1, hzo']
        obtain ⟨Tz, hTz, hvz⟩ := hsoz.2.2 hzo' hzl
        obtain ⟨hnn, hnp⟩ := hzk.flat hzo' hvz
        cases htk2 with
        | own hb2 =>
          simp only [Mem.set_st, upd_ne _ _ hzy] at hb2; rw [hslz] at hb2; cases hb2; simp at hzown
        | bor hb2 _ =>
        simp only [Mem.set_st, upd_ne _ _ hzy] at hb2
        rw [hslz] at hb2; cases hb2
        simp only [Option.some.injEq] at hTz; subst hTz
        have hmv : MovedInto m (((m.set y ⟨true, none⟩)).set x ⟨true, some (.pair Ty Tz')⟩) [y] x
            (.pair Ty Tz') :=
          { blk := by simp
            other := fun r h1 h2 => by
              simp only [List.mem_singleton] at h1
              simp [upd_ne _ _ h1, upd_ne _ _ h2]
            yne := hxy
            wnone := hmx
            yempty := fun w hw => by
              rw [List.mem_singleton] at hw; subst hw; simp [upd_ne _ _ hyx]
            yval := fun w hw => by
              rw [List.mem_singleton] at hw; subst hw; exact ⟨Ty, hb, fun n h => .fst h⟩
            wval := by simp }
        refine MInv.moveKeep hi hK hk hmv (fun t c d es h => ?_) (fun i hf => ?_) hown hys.names hH
        · cases h with
          | fst h => exact ⟨_, Ty, hb, h⟩
          | snd h => exact absurd h (hnn _ _ _ _)
        · intro fs te ms ev cs hs
          cases hs with
          | fst h => exact hf _ Ty hb fs te ms ev cs h
          | snd h => exact absurd h (hnp _ _ _ _ _)
  · -- AGORA-1177: the owner second, behind a field copied in
    obtain ⟨rfl, -, -⟩ := hsw rfl
    have hzo' : Ez.mode.ownSlot = false := by
      cases hzk with
      | int _ hm => rw [hm]; rfl
      | slice _ hm _ => rcases hm with hm | hm <;> rw [hm] <;> rfl
    have hzown : slz.own = false := by rw [hsoz.1, hzo']
    obtain ⟨Tz, hTz, hvz⟩ := hsoz.2.2 hzo' hzl
    obtain ⟨hnn, hnp⟩ := hzk.flat hzo' hvz
    cases he with
    | pair htk1 htk2 =>
      rename_i Tz' Ty m2
      cases htk1 with
      | own hb => rw [hslz] at hb; cases hb; simp at hzown
      | bor hb _ =>
      rw [hslz] at hb; cases hb
      simp only [Option.some.injEq] at hTz; subst hTz
      cases htk2 with
      | bor hb2 _ => rw [hsly] at hb2; cases hb2; simp at hyown
      | own hb2 =>
      have hmv : MovedInto m ((m.set y ⟨true, none⟩).set x ⟨true, some (.pair Tz' Ty)⟩) [y] x
          (.pair Tz' Ty) :=
        { blk := by simp
          other := fun r h1 h2 => by
            simp only [List.mem_singleton] at h1
            simp [upd_ne _ _ h1, upd_ne _ _ h2]
          yne := hxy
          wnone := hmx
          yempty := fun w hw => by
            rw [List.mem_singleton] at hw; subst hw; simp [upd_ne _ _ hyx]
          yval := fun w hw => by
            rw [List.mem_singleton] at hw; subst hw; exact ⟨Ty, hb2, fun n h => .snd h⟩
          wval := by simp }
      refine MInv.moveKeep hi hK hk hmv (fun t c d es h => ?_) (fun i hf => ?_) hown hys.names hH
      · cases h with
        | fst h => exact absurd h (hnn _ _ _ _)
        | snd h => exact ⟨_, Ty, hb2, h⟩
      · intro fs te ms ev cs hs
        cases hs with
        | fst h => exact absurd h (hnp _ _ _ _ _)
        | snd h => exact hf _ Ty hb2 fs te ms ev cs h

section
variable {Γ : Ctx} {ys : List Var} {x : Var}

theorem keepPre_get {v : Var} {E : Entry} (h : keepPre ys x Γ v = some E) :
    (v ∈ ys ∧ ∃ E0, Γ v = some E0 ∧ E = { E0 with live := false, dtor := false }) ∨
      (v ∉ ys ∧ ∃ E0, Γ v = some E0 ∧ E = E0.moveAllL ys x) := by
  by_cases hvy : v ∈ ys
  · simp only [keepPre, ite_eq_left hvy] at h
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
    exact Or.inl ⟨hvy, E0, h0, rfl⟩
  · simp only [keepPre, ite_eq_right hvy] at h
    obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp h
    exact Or.inr ⟨hvy, E0, h0, rfl⟩

/-- AGORA-1173: the move gives no `letd` binding a new view: none views a
    moved owner in memory (`DbindSafe`), so none is re-rooted. -/
theorem DKeep.keepPre (hds : ∀ w ∈ ys, DbindSafe Γ w) : DKeep Γ (keepPre ys x Γ) [] := by
  intro v E' hv hdb hos hn _
  rcases keepPre_get hv with ⟨_, E0, h0, rfl⟩ | ⟨_, E0, h0, rfl⟩
  · exact ⟨E0, h0, hdb, hos, hn, fun d hd _ => by simpa [Entry.vdeps] using hd⟩
  · refine ⟨E0, h0, hdb, hos, hn, fun d hd hnm => ?_⟩
    rw [Entry.moveAllL_vdeps] at hd
    rcases rootToL_mem_cases hd with ⟨hd, _⟩ | ⟨_, hnm', w, hw, k, hkm, hdy⟩
    · exact hd
    · exact absurd rfl (hds w hw v E0 h0 hdb hos hn _ hdy (by rw [hkm] at hnm'; simpa using hnm'))

/-- ... and keeps every one. -/
theorem DStay.keepPre : DStay Γ (keepPre ys x Γ) [] := by
  intro v E hv hd hos _
  by_cases hvy : v ∈ ys
  · exact ⟨{ E with live := false, dtor := false }, by simp [A2.keepPre, hvy, hv], hd, hos⟩
  · exact ⟨E.moveAllL ys x, by simp [A2.keepPre, hvy, hv], hd, hos⟩

end

/-! ### AGORA-1174 (item 3): a literal assigned to a binding nothing depends on

`StmtT.assignk` binds the literal to `x`, which `Γ` binds already: owned,
holding nothing, and depended on by nothing. Taken out of `Γ`, that leaves
a context `letk` would bind `x` in (`upd Γ x none`), with the literal's
context the same (`keepCtx_unbind`), and every premise of `letk` holding
there (`MoveOK.unbind`, `KeepH.unbind`). -/

section
variable {Γ : Ctx} {x : Var}

theorem upd_none_get {v : Var} {E : Entry} (h : upd Γ x none v = some E) : Γ v = some E ∧ v ≠ x := by
  by_cases hvx : v = x
  · subst hvx; simp at h
  · rw [upd_ne _ _ hvx] at h; exact ⟨h, hvx⟩

theorem keepCtx_unbind (ys : List Var) (Ey : Entry) (tz : Ty) (H : List Dep) :
    keepCtx ys x (upd Γ x none) Ey tz H = keepCtx ys x Γ Ey tz H := by
  funext v
  by_cases hvx : v = x
  · subst hvx; simp [keepCtx, setE]
  · simp [keepCtx, keepPre, setE, upd_ne _ _ hvx]

/-- No live binding depends on `x`: a change of `x` kills nothing (a dead
    entry killed is as it was). -/
theorem kill_unref (hn : ∀ v E, Γ v = some E → E.live = true → x ∉ roots E.vdeps) (e : Eff) (hv : Bool) :
    A2.kill e hv x Γ = Γ := by
  funext v
  simp only [A2.kill]
  cases hg : Γ v with
  | none => rfl
  | some E =>
    simp only [Option.map_some, Option.some.injEq]
    unfold killE
    split
    · rename_i hh
      cases hl : E.live
      · cases E; simp_all
      · exfalso
        unfold hits at hh
        simp only [Bool.and_eq_true, List.any_eq_true, beq_iff_eq] at hh
        obtain ⟨_, d, hd, hdx, _⟩ := hh
        exact hn v E hg hl (by rw [← hdx]; exact List.mem_map_of_mem hd)
    · rfl

theorem exitScope_unref (hn : ∀ v E, Γ v = some E → E.live = true → x ∉ roots E.vdeps) :
    exitScope x Γ = upd Γ x none := by
  rw [exitScope, kill_unref hn]

theorem EndOK.unbind {w : Var} (h : EndOK Γ w) : EndOK (upd Γ x none) w :=
  ⟨fun p E hp => h.1 p E (upd_none_get hp).1, fun v E hv => h.2.1 v E (upd_none_get hv).1,
    fun v E hv => h.2.2 v E (upd_none_get hv).1⟩

theorem MoveOK.unbind {F ys : List Var} (h : MoveOK Γ F ys) (hx : x ∉ ys) : MoveOK (upd Γ x none) F ys :=
  fun w hw => by
    obtain ⟨Ew, h1, h2, h3, h4, h5, h6, h7, h8⟩ := h w hw
    have hwx : w ≠ x := fun e => hx (e ▸ hw)
    exact ⟨Ew, by rw [upd_ne _ _ hwx]; exact h1, h2, h3, h4, h5, h6, h7.unbind,
      fun v E hv => h8.1 v E (upd_none_get hv).1, h8.2⟩

theorem KeepH.unbind {ys : List Var} {D : List Dep} (h : KeepH Γ ys D) (hD : ∀ d ∈ D, d.root ≠ x) :
    KeepH (upd Γ x none) ys D := by
  refine ⟨fun d hd b t hk => ?_, fun d hd => ?_⟩
  · rw [upd_ne _ _ (hD d hd)]; exact h.1 d hd b t hk
  · obtain ⟨hr, Er, hEr, hm⟩ := h.2 d hd
    exact ⟨fun w hw => (hr w hw).le (ReachLe.remove _ _ (ReachLe.refl _) x),
      Er, by rw [upd_ne _ _ (hD d hd)]; exact hEr, hm⟩

/-- What the literal holds is rooted at no `x` nothing depends on: what the
    moved owner holds, and what the second field holds or is. -/
theorem keepH_root_ne (hn : ∀ v E, Γ v = some E → E.live = true → x ∉ roots E.vdeps)
    {y z : Var} {Ey Ez : Entry} {H : List Dep} {zs : List Var}
    (hy : Γ y = some Ey) (hyl : Ey.live = true) (hym : Ey.mode = .own) (hz : Γ z = some Ez)
    (hzl : Ez.live = true) (hzx : z ≠ x)
    (hzk : KeepZ y z Ez H zs) : ∀ d ∈ Ey.held ++ H, d.root ≠ x := by
  have hvd : ∀ {v : Var} {E : Entry} {d : Dep}, Γ v = some E → E.live = true → d ∈ E.vdeps → d.root ≠ x :=
    fun hv hl hd e => hn _ _ hv hl (by rw [← e]; exact List.mem_map_of_mem hd)
  intro d hd
  rcases List.mem_append.mp hd with hd | hd
  · exact hvd hy hyl (by rw [own_vdeps hym]; exact hd)
  cases hzk with
  | int => cases hd
  | slice _ hm _ =>
    have hzo : Ez.mode.ownSlot = false := by rcases hm with h | h <;> rw [h] <;> rfl
    rcases List.mem_append.mp hd with hd | hd
    · unfold derive at hd
      split at hd
      · simp only [List.mem_singleton] at hd; subst hd; exact hzx
      · obtain ⟨e, he, rfl⟩ := List.mem_map.mp hd
        exact hvd (d := e) hz hzl (by simp [Entry.vdeps, hzo, he])
    · exact hvd hz hzl (by unfold Entry.vdeps; exact List.mem_append_right _ hd)
  | own hm _ => exact hvd hz hzl (by rw [own_vdeps hm]; exact hd)

/-- `x` unbound, its value dropped: what the literal's evaluation sees,
    beside `x`, is as it was. -/
def Mem.unbind (m : Mem) (a : Nat → Bool) (x : Var) : Mem := { m with alloc := a }.remove x

theorem TakeVal.unbind {m m1 : Mem} {y x : Var} {v : Val} (h : TakeVal m y v m1) (hyx : y ≠ x)
    (a : Nat → Bool) : TakeVal (m.unbind a x) y v (m1.unbind a x) := by
  cases h with
  | own hy =>
    have h1 : (m.unbind a x).st y = some ⟨true, some v⟩ := by
      simp [Mem.unbind, Mem.remove, upd_ne _ _ hyx, hy]
    have h2 : (m.set y ⟨true, none⟩).unbind a x = (m.unbind a x).set y ⟨true, none⟩ := by
      simp only [Mem.unbind, Mem.remove, Mem.set, Mem.mk.injEq, and_true, true_and]
      funext w
      by_cases hwx : w = x
      · subst hwx; simp [upd, hyx.symm]
      · by_cases hwy : w = y
        · subst hwy; simp [upd, hwx]
        · simp [upd, hwx, hwy]
    rw [h2]; exact .own h1
  | bor hy hc =>
    exact .bor (by simp [Mem.unbind, Mem.remove, upd_ne _ _ hyx, hy]) hc

theorem TakeVal.st_alloc {m m1 : Mem} {y : Var} {v : Val} (h : TakeVal m y v m1) :
    m1.alloc = m.alloc ∧ ∀ w, w ≠ y → m1.st w = m.st w := by
  cases h with
  | own _ => exact ⟨rfl, fun w hw => by simp [Mem.set, upd_ne _ _ hw]⟩
  | bor _ _ => exact ⟨rfl, fun _ _ => rfl⟩

/-- **The literal's evaluation does not read `x`**: it is the same with `x`
    unbound and its value dropped first. -/
theorem EvalR.pair_unbind0 {m m1 : Mem} {y z x : Var} {v : Val} {o : Bool}
    (h : EvalR m (.pair y z) (.ok v o m1)) (hyx : y ≠ x) (hzx : z ≠ x) (a : Nat → Bool) :
    EvalR (m.unbind a x) (.pair y z) (.ok v o (m1.unbind a x)) := by
  cases h with
  | pair h1 h2 => exact .pair (h1.unbind hyx a) (h2.unbind hzx a)

theorem EvalR.pair_frame0 {m m1 : Mem} {y z x : Var} {v : Val} {o : Bool}
    (h : EvalR m (.pair y z) (.ok v o m1)) (hyx : y ≠ x) (hzx : z ≠ x) :
    m1.alloc = m.alloc ∧ m1.st x = m.st x := by
  cases h with
  | pair h1 h2 =>
    obtain ⟨a1, s1⟩ := h1.st_alloc
    obtain ⟨a2, s2⟩ := h2.st_alloc
    exact ⟨a2.trans a1, (s2 x hzx.symm).trans (s1 x hyx.symm)⟩

theorem EvalR.pair_unbind {m m1 : Mem} {y z x : Var} {v : Val} {o : Bool} {sw : Bool}
    (h : EvalR m (Rhs.kpair sw y z) (.ok v o m1)) (hyx : y ≠ x) (hzx : z ≠ x) (a : Nat → Bool) :
    EvalR (m.unbind a x) (Rhs.kpair sw y z) (.ok v o (m1.unbind a x)) := by
  cases sw
  · exact EvalR.pair_unbind0 h hyx hzx a
  · exact EvalR.pair_unbind0 h hzx hyx a

theorem EvalR.pair_frame {m m1 : Mem} {y z x : Var} {v : Val} {o : Bool} {sw : Bool}
    (h : EvalR m (Rhs.kpair sw y z) (.ok v o m1)) (hyx : y ≠ x) (hzx : z ≠ x) :
    m1.alloc = m.alloc ∧ m1.st x = m.st x := by
  cases sw
  · exact EvalR.pair_frame0 h hyx hzx
  · exact EvalR.pair_frame0 h hzx hyx

theorem Mem.unbind_set (m : Mem) (a : Nat → Bool) (x : Var) (sl : Slot) :
    (m.unbind a x).set x sl = { m with alloc := a }.set x sl := by
  simp only [Mem.unbind, Mem.remove, Mem.set, Mem.mk.injEq, and_true, true_and]
  funext w
  by_cases hwx : w = x
  · subst hwx; simp [upd]
  · simp [upd, hwx]

/-! ### AGORA-1174 (item 3): an owner moved whole into a binding (`assignm`)

`x := y`, `y` an owner, is `letk`'s move with the owner's value as the
whole of `x`'s (`Top` is the identity): the typing of the move and kill is
`RhsT.moveOwn`'s (`RhsT.keepVar`), and the views of `y` are rooted at `x`
(`MInv.moveKeep`). -/

theorem RhsT.keepVar {Γ : Ctx} {F : List Var} {y : Var} {Ey : Entry}
    (hy : Γ y = some Ey) (hys : MoveOK Γ F [y]) :
    ∃ K, RhsT Γ F (.var y) (keepE Ey Ey.ty []) K ∧ KillCtx Γ K [y] := by
  obtain ⟨Ey', hy', hyl, hym, _, hyd, hyF, hyend, _, hyof⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  have hK1 : KillCtx Γ (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false }) [y] :=
    (KillCtx.nil Γ).snoc hy (by simp)
  refine ⟨_, ?_, hK1⟩
  have h := RhsT.moveOwn (F := F) hy hyl (Or.inl hym) hyF hyend.1 hyend.2.1 hyof
  simpa [keepE, Ty.dtorViews_of_holdsDtor hyd] using h

theorem EvalR.var_unbind {m m1 : Mem} {y x : Var} {v : Val} {o : Bool}
    (h : EvalR m (.var y) (.ok v o m1)) (hyx : y ≠ x) (a : Nat → Bool) :
    EvalR (m.unbind a x) (.var y) (.ok v o (m1.unbind a x)) := by
  cases h with
  | moveOwn hy =>
    have h1 := (TakeVal.own hy).unbind hyx a
    have h2 : (m.set y ⟨true, none⟩).unbind a x = (m.unbind a x).set y ⟨true, none⟩ := by
      simp only [Mem.unbind, Mem.remove, Mem.set, Mem.mk.injEq, and_true, true_and]
      funext w
      by_cases hwx : w = x
      · subst hwx; simp [upd, hyx.symm]
      · by_cases hwy : w = y
        · subst hwy; simp [upd, hwx]
        · simp [upd, hwx, hwy]
    rw [h2]
    exact .moveOwn (by simp [Mem.unbind, Mem.remove, upd_ne _ _ hyx, hy])
  | copy hy => exact .copy (by simp [Mem.unbind, Mem.remove, upd_ne _ _ hyx, hy])

theorem EvalR.var_frame {m m1 : Mem} {y x : Var} {v : Val} {o : Bool}
    (h : EvalR m (.var y) (.ok v o m1)) (hyx : y ≠ x) :
    m1.alloc = m.alloc ∧ m1.st x = m.st x := by
  cases h with
  | moveOwn _ => exact ⟨rfl, by simp [Mem.set, upd_ne _ _ hyx.symm]⟩
  | copy _ => exact ⟨rfl, rfl⟩

/-- **The invariant after `x := y`, `y` an owner moved whole, with every
    view of `y` kept, re-rooted at `x`.** -/
theorem MInv.keepStepVar {m m1 : Mem} {Γ : Ctx} {F : List Var} {x y : Var} {Ey : Entry}
    {v : Val} {o : Bool}
    (hi : MInv m Γ) (hanch : RootbAnch Γ F) (hno : ∀ w ∈ (Rhs.var y).vars, w ∉ F → NoHeld Γ w)
    (hy : Γ y = some Ey) (hys : MoveOK Γ F [y]) (hH : KeepH Γ [y] (Ey.held ++ []))
    (hx : Γ x = none) (hxn : x < m.nv) (he : EvalR m (.var y) (.ok v o m1)) :
    MInv (m1.set x ⟨o, some v⟩) (keepCtx [y] x Γ Ey Ey.ty []) := by
  obtain ⟨Ey', hy', hyl, hym, _, hyd, _⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  obtain ⟨K, hr, hK⟩ := RhsT.keepVar hy hys
  obtain ⟨post, out⟩ := rhs_pres hi hanch hr he hno
  have hown := hys.owners
  have hxy : x ∉ [y] := hown.not_mem hx
  have hx1 : K x = none := by
    rcases hK.rest x hxy with ⟨_, h⟩ | ⟨E0, _, h0, _⟩
    · exact h
    · rw [hx] at h0; cases h0
  have hxn1 : x < m1.nv := by rw [post.nv]; exact hxn
  have hdv := Ty.dtorViews_of_holdsDtor hyd
  have hk := post.inv.add hx1 hxn1 out (fun h => by simp [keepE, hdv] at h)
    (fun h => by simp [keepE, hdv] at h) (fun h => by simp [keepE, hdv] at h)
    (FreshE.of_ownSlot (by simp [keepE, Mode.ownSlot]))
  have hyx : y ≠ x := fun h => hxy (by rw [← h]; simp)
  have hmx : m.st x = none := by
    have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
  obtain ⟨sly, hsly, _, hsoy⟩ := hi.slotS y Ey hy (hi.noDyn y Ey hy)
  have hyown : sly.own = true := by rw [hsoy.1, hym]; rfl
  cases he with
  | copy hb => rw [hsly] at hb; cases hb; simp at hyown
  | moveOwn hb =>
  have hmv : MovedInto m ((m.set y ⟨true, none⟩).set x ⟨true, some v⟩) [y] x v :=
    { blk := by simp
      other := fun r h1 h2 => by
        simp only [List.mem_singleton] at h1
        simp [upd_ne _ _ h1, upd_ne _ _ h2]
      yne := hxy
      wnone := hmx
      yempty := fun w hw => by
        rw [List.mem_singleton] at hw; subst hw; simp [upd_ne _ _ hyx]
      yval := fun w hw => by
        rw [List.mem_singleton] at hw; subst hw; exact ⟨v, hb, fun _ h => h⟩
      wval := by simp }
  exact MInv.moveKeep hi hK hk hmv (fun t c d es h => ⟨_, v, hb, h⟩)
    (fun i hf fs te ms ev cs hs => hf _ v hb fs te ms ev cs hs) hown hys.names hH

/-- What `keepPair` leaves depends on nothing `Γ`'s bindings did not. -/
theorem KillCtx.vdeps_of {Γ K : Ctx} {ys : List Var} (hK : KillCtx Γ K ys) {v : Var} {E : Entry}
    (hv : K v = some E) : ∃ E0, Γ v = some E0 ∧ E.vdeps = E0.vdeps := by
  by_cases hvy : v ∈ ys
  · obtain ⟨Ew, h1, h2⟩ := hK.dead v hvy
    rw [hv] at h2; cases h2
    exact ⟨Ew, h1, by simp [Entry.vdeps]⟩
  · rcases hK.rest v hvy with ⟨_, h⟩ | ⟨E0, E', h0, h', hk⟩
    · rw [hv] at h; cases h
    · rw [hv] at h'; cases h'
      refine ⟨E0, h0, ?_⟩
      rcases hk.1 with rfl | ⟨rfl, _⟩
      · rfl
      · simp [Entry.vdeps]

/-- What `keepPair` leaves runs no destructor viewing what `Γ`'s did not. -/
theorem KillCtx.dtorSafe {Γ K : Ctx} {ys : List Var} (hK : KillCtx Γ K ys) {x : Var} {e : Eff} {hv : Bool}
    (hd : DtorSafe Γ e hv x) : DtorSafe K e hv x := fun v E h hdt hos => by
  by_cases hvy : v ∈ ys
  · obtain ⟨Ew, _, h2⟩ := hK.dead v hvy
    rw [h] at h2; cases h2; simp at hdt
  · rcases hK.rest v hvy with ⟨_, h'⟩ | ⟨E0, E', h0, h', hk⟩
    · rw [h] at h'; cases h'
    · rw [h] at h'; cases h'
      rcases hk.1 with rfl | ⟨rfl, _⟩
      · exact hd v E h0 hdt hos
      · have := hd v E0 h0 hdt hos; simpa [hitsMem, Entry.vdeps] using this

/-- ... and no live binding of it depends on what none of `Γ`'s did. -/
theorem KillCtx.unref {Γ K : Ctx} {ys : List Var} (hK : KillCtx Γ K ys) {x : Var}
    (hn : ∀ v E, Γ v = some E → E.live = true → x ∉ roots E.vdeps) :
    ∀ v E, K v = some E → E.live = true → x ∉ roots E.vdeps := fun v E hv hl => by
  by_cases hvy : v ∈ ys
  · obtain ⟨Ew, _, h2⟩ := hK.dead v hvy
    rw [hv] at h2; cases h2; simp at hl
  · rcases hK.rest v hvy with ⟨_, h'⟩ | ⟨E0, E', h0, h', hk⟩
    · rw [hv] at h'; cases h'
    · rw [hv] at h'; cases h'
      rcases hk.1 with rfl | ⟨rfl, _⟩
      · exact hn v E h0 hl
      · simp at hl

/-- What `assignk`'s premises give: the binding is none of the moved owners
    nor the second field, and the literal holds nothing rooted at it. -/
theorem assignk_ne {Γ : Ctx} {F : List Var} {x y z : Var} {Ex Ey Ez : Entry} {H : List Dep} {zs : List Var}
    (hx : Γ x = some Ex) (hxl : Ex.live = false)
    (hxn : ∀ v E, Γ v = some E → E.live = true → x ∉ roots E.vdeps)
    (hy : Γ y = some Ey) (hys : MoveOK Γ F (y :: zs)) (hz : Γ z = some Ez) (hzl : Ez.live = true)
    (hzk : KeepZ y z Ez H zs) :
    y ≠ x ∧ z ≠ x ∧ x ∉ y :: zs ∧ ∀ d ∈ Ey.held ++ H, d.root ≠ x := by
  obtain ⟨Ey', hy', hyl, hym, _⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  have hzx : z ≠ x := fun h => by subst h; rw [hz] at hx; cases hx; rw [hzl] at hxl; cases hxl
  have hyx : y ≠ x := fun h => by subst h; rw [hy] at hx; cases hx; rw [hyl] at hxl; cases hxl
  refine ⟨hyx, hzx, fun hm => ?_, keepH_root_ne hxn hy hyl hym hz hzl hzx hzk⟩
  obtain ⟨Ew, h1, h2, _⟩ := hys x hm
  rw [hx] at h1; cases h1; rw [hxl] at h2; cases h2

/-- What `assignm`'s premises give: the binding is not the moved owner, and
    the owner holds nothing rooted at it. -/
theorem assignm_ne {Γ : Ctx} {F : List Var} {x y : Var} {Ex Ey : Entry}
    (hx : Γ x = some Ex) (hxl : Ex.live = false)
    (hxn : ∀ v E, Γ v = some E → E.live = true → x ∉ roots E.vdeps)
    (hy : Γ y = some Ey) (hys : MoveOK Γ F [y]) :
    y ≠ x ∧ x ∉ [y] ∧ ∀ d ∈ Ey.held ++ [], d.root ≠ x := by
  obtain ⟨Ey', hy', hyl, hym, _⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  have hyx : y ≠ x := fun h => by subst h; rw [hy] at hx; cases hx; rw [hyl] at hxl; cases hxl
  refine ⟨hyx, by simpa using hyx.symm, fun d hd e => hxn y Ey hy hyl ?_⟩
  rw [List.append_nil] at hd
  exact e ▸ List.mem_map_of_mem (by unfold Entry.vdeps; exact List.mem_append_right _ hd)

/-- A property `exitScope` keeps holds of `Γ` without `x`. -/
theorem unbind_of_exit {Γ : Ctx} {x : Var} (hxn : ∀ v E, Γ v = some E → E.live = true → x ∉ roots E.vdeps)
    {Q : Ctx → Prop}
    (h : Q (exitScope x Γ)) : Q (upd Γ x none) := by rwa [exitScope_unref hxn] at h

end

end A2

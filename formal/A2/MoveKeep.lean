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

end A2

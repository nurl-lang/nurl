module

public import A2.Frame

@[expose] public section

/-! A2 — evaluating a right-hand side keeps the invariant and yields a value
valid as its entry says. -/

namespace A2

theorem VecOf.unique {m : Mem} (hh : HeapOK m) {y : Var} {t t' : Ty} {c c' d d' : Nat}
    {es es' : List Val} (h1 : VecOf m y t c d es) (h2 : VecOf m y t' c' d' es') :
    Val.node t c d es = Val.node t' c' d' es' := by
  obtain ⟨_, _, h1⟩ := h1
  obtain ⟨_, _, h2⟩ := h2
  rcases h1 with h1 | ⟨h1, n1⟩ <;> rcases h2 with h2 | ⟨h2, n2⟩
  · rw [h1] at h2; cases h2; rfl
  · rw [h1] at h2; cases h2
  · rw [h1] at h2; cases h2
  · rw [h1] at h2; cases h2; exact nodeAt_unique hh n1 n2

theorem comp_ne_view {a b : Kind} (ha : a ≠ .view) (hb : b ≠ .view) : comp a b ≠ .view := by
  cases a <;> cases b <;> simp_all [comp]

theorem comp_ne_self {a b : Kind} (hb : b ≠ .self) : comp a b ≠ .self := by
  cases a <;> cases b <;> simp_all [comp]

/-- A borrowed `Vec` taken from `y` in way `k`. -/
theorem derive_hrefAt {m : Mem} {y : Var} {E : Entry} {N : Val}
    (hroot : E.mode.isRoot = true → RootNode m y N)
    {k : Kind}
    (hbor : E.mode = .bor → ∃ dep ∈ E.path, Landed m dep N)
    (hrk : rootKind E.ty k = k)
    {t : Ty} {c d : Nat} {es : List Val} (hl : Lands k (.node t c d es) N)
    (hw : WFv (.vec t) (.node t c d es)) {H : List Dep} (hv : ViewsOK m (.vec t) (.node t c d es) H)
    (hn : NamesIn (.node t c d es) H) (hsh : SharesOK m (.vec t) (.node t c d es))
    (hnf : ∀ p, k ≠ .fld p := by simp) :
    ∃ dep ∈ derive y E k, HrefAt m dep c t H := by
  unfold derive
  cases h : E.mode.isRoot with
  | true =>
    simp only [↓reduceIte]
    exact ⟨_, List.mem_cons_self, d, es, Or.inl ⟨N, .of_ne (hroot h) (by rw [hrk]; exact hnf), by rw [hrk]; exact hl⟩, hw, hv, hn, hsh⟩
  | false =>
    simp only [Bool.false_eq_true, ↓reduceIte, List.mem_map]
    have hb : E.mode = .bor := by cases hm : E.mode <;> simp_all [Mode.isRoot]
    obtain ⟨dep, hd, hld⟩ := hbor hb
    exact ⟨_, ⟨dep, hd, rfl⟩, d, es, hld.comp hl hnf, hw, hv, hn, hsh⟩

/-- A view taken from `y` in way `k`. -/
theorem derive_viewAt {m : Mem} {y : Var} {E : Entry} {N : Val}
    (hroot : E.mode.isRoot = true → RootNode m y N)
    (hbor : E.mode = .bor → ∃ dep ∈ E.path, Landed m dep N)
    {k : Kind} (hk : k ≠ .self) (hrk : rootKind E.ty k = k)
    {t : Ty} {c d : Nat} {es : List Val} (hl : Lands k (.node t c d es) N)
    {o l : Nat} (hlen : o + l ≤ es.length) (hw : WFv (.vec t) (.node t c d es))
    (hnf : ∀ p, k ≠ .fld p := by simp) :
    ∃ dep ∈ derive y E k, ViewAt m dep d o l t := by
  unfold derive
  cases h : E.mode.isRoot with
  | true =>
    simp only [↓reduceIte]
    exact ⟨_, List.mem_cons_self, c, es, by rw [hrk]; exact hk, Or.inl ⟨N, .of_ne (hroot h) (by rw [hrk]; exact hnf), by rw [hrk]; exact hl⟩, hlen, hw⟩
  | false =>
    simp only [Bool.false_eq_true, ↓reduceIte, List.mem_map]
    have hb : E.mode = .bor := by cases hm : E.mode <;> simp_all [Mode.isRoot]
    obtain ⟨dep, hd, hld⟩ := hbor hb
    exact ⟨_, ⟨dep, hd, rfl⟩, c, es, comp_ne_self hk, hld.comp hl hnf, hlen, hw⟩

theorem Lands.elem {t : Ty} {c d : Nat} {es : List Val} {e : Val} (he : e ∈ es) :
    Lands .inner e (.node t c d es) :=
  Or.inr (Or.inr (Or.inl ⟨rfl, e, Child.elem he, Sub.refl _⟩))

theorem WFv.elem {t : Ty} {T : Val} (hw : WFv (.vec t) T) {c d : Nat} {es : List Val}
    {u : Ty} (hT : T = .node u c d es) {e : Val} (he : e ∈ es) : WFv t e := by
  subst hT; cases hw with | node h => exact h e he

theorem ViewsOK.elem {m : Mem} {t u : Ty} {c d : Nat} {es : List Val} {H : List Dep}
    (hv : ViewsOK m (.vec t) (.node u c d es) H) {e : Val} (he : e ∈ es) : ViewsOK m t e H :=
  fun s v hin => hv s v (ViewIn.child he hin)

/-- AGORA-1179: a share stores no view (what its payload holds is in its
    block). -/
theorem ViewsOK.arc {m : Mem} (t : Ty) (T : Val) (H : List Dep) : ViewsOK m (.arc t) T H := by
  intro s v hin; cases hin

/-- Values that hold no views: nothing inside them can dangle. -/
theorem ViewsOK.none {m : Mem} {t : Ty} (ht : t.holdsView = false) (T : Val) (H : List Dep) :
    ViewsOK m t T H := by
  intro s v hin
  have := hin.holdsView
  rw [ht] at this; cases this

/-- A3.5b: the views a package's environment holds are the package's (a Send
    one's holds none). -/
theorem ViewsOK.pkg {m : Mem} {fs : List Nat} {te : Ty} {ms : List Nat} {q : Cross} {x : Val}
    {cs : List (Var × PMode × Ty)} {H : List Dep} (h : ViewsOK m (.fn ms q) (.pkg fs te ms x cs) H)
    (hq : q.Fits te cs) : ViewsOK m te x H := by
  cases q with
  | any => exact fun s v hin => h s v (ViewIn.pkg hin rfl)
  | lent => exact fun s v hin => h s v (ViewIn.pkg hin rfl)
  | send => exact ViewsOK.none (hq.send rfl).1 _ _
  | sync => exact ViewsOK.none (hq.send rfl).1 _ _
  | bare => exact ViewsOK.none (hq.send rfl).1 _ _
  | dropd => exact ViewsOK.none (hq.1 rfl).1 _ _

theorem rootNode_st {m m' : Mem} (h : m'.st = m.st) {r : Var} {n : Val} (hn : RootNode m r n)
    (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) : RootNode m' r n := by
  have hown : ∀ o T, OwnedAt m o T → OwnedAt m' o T := fun o T hT => by
    unfold OwnedAt at *; rw [h]; exact hT
  have hnode : ∀ c n, NodeAt m c n → NodeAt m' c n := fun c n hn => by
    rcases hn with ⟨x, T, hT, hs, hn⟩ | ⟨k, bl, hk, hs, hn⟩
    · exact Or.inl ⟨x, T, hown x T hT, hs, hn⟩
    · obtain ⟨bl', hk', hrd⟩ := hb.rd hk
      exact Or.inr ⟨k, bl', hk', hrd ▸ hs, hn⟩
  have hdata : ∀ d n, DataAt m d n → DataAt m' d n := fun d n hn => by
    rcases hn with ⟨x, T, hT, hs, hn⟩ | ⟨k, bl, hk, hs, hn⟩
    · exact Or.inl ⟨x, T, hown x T hT, hs, hn⟩
    · obtain ⟨bl', hk', hrd⟩ := hb.rd hk
      exact Or.inr ⟨k, bl', hk', hrd ▸ hs, hn⟩
  rcases hn with ⟨T, h1, ht⟩ | ⟨v, c, h1, ht, hn⟩ | ⟨v, d, o, l, h1, ht, hn⟩ | ⟨v, k, q, h1, ht, hn⟩ |
    ⟨v, k, h1, ht, hn⟩
  · exact Or.inl ⟨T, by rw [h]; exact h1, ht⟩
  · exact Or.inr (Or.inl ⟨v, c, by rw [h]; exact h1, ht, hnode c _ hn⟩)
  · exact Or.inr (Or.inr (Or.inl ⟨v, d, o, l, by rw [h]; exact h1, ht, hn.mono hown hb⟩))
  · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨v, k, q, by rw [h]; exact h1, ht, hn⟩)))
  · exact Or.inr (Or.inr (Or.inr (Or.inr ⟨v, k, by rw [h]; exact h1, ht, hn⟩)))

/-- The same slots, more blocks: every root reaches what it did. -/
theorem RootKeep.of_st {m m' : Mem} (h : m'.st = m.st) (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h)
    {r : Var} : RootKeep m m' r :=
  RootKeep.of_slot (by rw [h]) fun _ hn => rootNode_st h hn hb

theorem MInv.of_st {m m' : Mem} {Γ : Ctx} (hi : MInv m Γ) (h : m'.st = m.st) (hh : HeapOK m')
    (hnv : m.nv ≤ m'.nv) (hb : m'.blk = m.blk := by rfl) : MInv m' Γ where
  dom v := by rw [h]; exact hi.dom v
  slot v E hv := by
    obtain ⟨sl, hsl, hok, hslot⟩ := hi.slot v E hv
    refine ⟨sl, by rw [h]; exact hsl, hok, hslot.keep (fun dep _ => ?_) hb⟩
    have hk : RootKeep m m' dep.root := RootKeep.of_st h (BlkLe.of_eq hb)
    exact ⟨hk.vkeep (BlkLe.of_eq hb), hk.hkeep⟩
  heap := hh
  nvSt v hv := by rw [h] at hv; exact Nat.lt_of_lt_of_le (hi.nvSt v hv) hnv
  noInout := hi.noInout
  noRegion := hi.noRegion
  noDyn := hi.noDyn
  wf := hi.wf
  noSelf := hi.noSelf
  rootbLive := hi.rootbLive
  rootbLt := hi.rootbLt
  names := hi.names
  fresh := hi.fresh
  held v E sl T hE hl hsl hT := hi.held v E sl T hE hl (by rw [h] at hsl; exact hsl) hT
  pkgs v sl T hsl hT := hi.pkgs v sl T (by rw [h] at hsl; exact hsl) hT
  noPkg v E sl T hE hsl hT := hi.noPkg v E sl T hE (by rw [h] at hsl; exact hsl) hT
  armed v E sl hE hsl := (hi.armed v E sl hE (by rw [h] at hsl; exact hsl)).keep (hb := BlkLe.of_eq hb) fun _ _ _ dep _ =>
    (RootKeep.of_st (r := dep.root) h (BlkLe.of_eq hb)).vkeep (BlkLe.of_eq hb)
  shares v E sl T hE hsl hown hT := (hi.shares v E sl T hE (by rw [h] at hsl; exact hsl) hown hT).of_blk hb
  blocks k bl hk := by
    rw [hb] at hk
    obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k bl hk
    exact ⟨h1, h2.of_blk hb, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.of_blk hb⟩, h4⟩
  pkgFree x Ex o v hx hl hs i hn := (hi.pkgFree x Ex o v hx hl (by rw [← h]; exact hs) i (hn.ofSt h)).of_st h
  selfOwn v E T hv hT := hi.selfOwn v E T hv (by rw [← h]; exact hT)

/-! ### A3.1: more blocks

The counted blocks only grow (`arcNew`), and nothing but a share reads
them: what was valid stays valid over more blocks. -/

theorem HrefAt.grow {m m' : Mem} (hst : m'.st = m.st) (hb : BlkLe m.blk m'.blk) {dep : Dep} {c : Nat}
    {t : Ty} {H : List Dep} (h : HrefAt m dep c t H) : HrefAt m' dep c t H := by
  obtain ⟨d, es, hla, hw, hv, hn, hsh⟩ := h
  exact ⟨d, es, hla.keep (RootKeep.of_st hst hb) hb, hw,
    hv.keep (fun dep _ => (RootKeep.of_st (r := dep.root) hst hb).vkeep hb) hb, hn,
    hsh.grow hb⟩

theorem ValOK.grow {m m' : Mem} (hst : m'.st = m.st) (hb : BlkLe m.blk m'.blk) {τ : Ty} {v : Val}
    {P H : List Dep} (h : ValOK m τ v P H) : ValOK m' τ v P H := by
  induction h with
  | arc h hw hv hl =>
    obtain ⟨dep, hd, hla⟩ := hl
    exact .arc (ArcBlk.grow hb h) hw hv ⟨dep, hd, hla.keep (RootKeep.of_st hst hb) hb⟩
  | rguard h hw hv hl =>
    obtain ⟨dep, hd, hla⟩ := hl
    exact .rguard (ArcBlk.grow hb h) hw hv ⟨dep, hd, hla.keep (RootKeep.of_st hst hb) hb⟩
  | lk h hl =>
    obtain ⟨o, ho⟩ := h
    obtain ⟨dep, hd, hla⟩ := hl
    exact .lk (hb.lock ho) ⟨dep, hd, hla.keep (RootKeep.of_st hst hb) hb⟩
  | cell h hl =>
    obtain ⟨o, ho⟩ := h
    obtain ⟨dep, hd, hla⟩ := hl
    exact .cell (hb.lock ho) ⟨dep, hd, hla.keep (RootKeep.of_st hst hb)⟩
  | int => exact .int
  | href h =>
    obtain ⟨dep, hd, ha⟩ := h
    exact .href ⟨dep, hd, ha.grow hst hb⟩
  | view h he =>
    obtain ⟨dep, hd, ha⟩ := h
    refine .view ⟨dep, hd, (RootKeep.of_st (r := dep.root) hst hb).vkeep hb
      _ _ _ _ ha⟩ (fun hvw => ?_)
    -- (AGORA-1408: the viewed buffer and its elements' views, as a
    -- borrowed Vec's, `HrefAt.grow`)
    obtain ⟨dep', hd', c, es, hla, hwn, hvs⟩ := he hvw
    exact ⟨dep', hd', c, es, hla.keep (RootKeep.of_st hst hb) hb, hwn,
      hvs.keep (fun dep _ => (RootKeep.of_st (r := dep.root) hst hb).vkeep hb) hb⟩
  | sview h => exact .sview (h.blkLe hb)
  | pair _ _ ihx ihy => exact .pair ihx ihy
  | inl _ ih => exact .inl ih
  | inr _ ih => exact .inr ih
  | pkg _ hq ih => exact .pkg ih hq
  | dtor _ ih => exact .dtor ih
  | mus _ ih => mu_ih; exact .mus ih
  | mup _ ih => mu_ih; exact .mup ih

theorem SlotOK.grow {m m' : Mem} (hst : m'.st = m.st) (hb : BlkLe m.blk m'.blk) {E : Entry} {sl : Slot}
    (hs : SlotOK m E sl) : SlotOK m' E sl := by
  have hvk : ∀ dep, VKeep m m' dep := fun dep =>
    (RootKeep.of_st (r := dep.root) hst hb).vkeep hb
  obtain ⟨h1, h2, h3⟩ := hs
  refine ⟨h1, fun ho => ?_, fun ho hl => ?_⟩
  · obtain ⟨a, b, c⟩ := h2 ho
    exact ⟨a, b, fun hl => by obtain ⟨T, hT, hv⟩ := c hl; exact ⟨T, hT, hv.keep (fun dep _ => hvk dep) hb⟩⟩
  · obtain ⟨v, hv, hok⟩ := h3 ho hl
    exact ⟨v, hv, hok.grow hst hb⟩

/-- What the invariant asks of the blocks. -/
def BlocksIn (m : Mem) : Prop :=
  ∀ k bl, m.blk k = some bl → bl.ty.ok = true ∧ bl.ViewsOK m.blk ∧
    (∀ p, bl.pay = some p → WFv bl.ty p ∧ SharesOK m bl.ty p) ∧ (bl.kind = .lock ∨ bl.ty.hasCell = false) ∧
    -- A2-drop.3d, Agora #610: a view owns nothing (Agora #804: its payload,
    -- its lock block's, of a read guard's view type or owning none), a
    -- lock's none or (Agora #755) one at its top holding no cell share
    -- (Agora #803; before, no share); an `arc`
    -- block's may be one at its top, or (Agora #755) a drained `Vec` of them
    -- (`Blk.DtorOK`)
    bl.DtorOK ∧
    -- Agora #837: no block's type holds a read guard
    bl.ty.hasGuard = false

/-- A block that is not `dead`, of a type that owns no destructor value:
    what the invariant's last clause asks of it. -/
theorem noDead {bl : Blk} (hk : bl.kind ≠ .dead := by simp) (hd : bl.ty.dtorFree = true) : bl.DtorOK :=
  ⟨fun _ _ => Or.inl hd, fun h => absurd h hk, fun h _ => absurd hd (by rw [h]; simp)⟩

/-- Agora #804: a view, of a read guard's view type (`Ty.rview`): it owns
    nothing, whatever its payload's type owns. -/
theorem viewDtorOK {t : Ty} {o : Option Val} (hd : t.rview = true) : Blk.DtorOK ⟨t, .view, o⟩ :=
  ⟨fun _ _ => Or.inr (Or.inr ⟨rfl, hd⟩), fun h => by simp at h, fun _ h => absurd rfl h⟩

/-- Agora #610: an `arc` block whose payload owns no destructor value or is
    one at its top (Agora #755: or a drained `Vec` of them), of a type that
    holds no closure. -/
theorem arcDtorOK {t : Ty} {o : Option Val} (hd : t.dtorFree = true ∨ t.dnest = true) (hfn : t.hasFn = false) :
    Blk.DtorOK ⟨t, .arc, o⟩ := by
  refine ⟨fun _ h => absurd rfl h, fun h => by simp at h, fun hf _ => ?_⟩
  rcases hd with hd | hd
  · simp only at hf; rw [hd] at hf; cases hf
  · obtain ⟨n, f, u, rfl⟩ := Ty.dnest_shape hd
    exact ⟨n, f, u, rfl, by simpa [Ty.hasFn] using hfn⟩

/-- Agora #755 (`Locked D`, `Locked (Vec D)`): a lock block whose payload
    owns no destructor value or is one at its top, or a drained `Vec` of
    them, holding no cell share (`Ty.lkPay`; Agora #803: before, no share),
    of a type that holds no closure. -/
theorem lockDtorOK {t : Ty} {o : Option Val} (hd : t.lkPay = true) (hfn : t.hasFn = false) :
    Blk.DtorOK ⟨t, .lock, o⟩ := by
  refine ⟨fun _ _ => Or.inr (Or.inl ⟨rfl, hd⟩), fun h => by simp at h, fun hf _ => ?_⟩
  obtain ⟨hdt, -⟩ := Ty.lkPay_dtor hd hf
  obtain ⟨n, f, u, rfl⟩ := Ty.dnest_shape hdt
  exact ⟨n, f, u, rfl, by simpa [Ty.hasFn] using hfn⟩

/-- Agora #755: a lock block's facts are of its type: another lock block of
    the same type (its payload checked out, given back, changed) has them. -/
theorem Blk.DtorOK.lock {t : Ty} {o o' : Option Val} (h : Blk.DtorOK ⟨t, .lock, o⟩) :
    Blk.DtorOK ⟨t, .lock, o'⟩ := h.of_eq rfl rfl

/-- **More blocks**: the invariant holds over a store with the same slots and
    more blocks, each as the invariant asks. -/
theorem MInv.grow {m m' : Mem} {Γ : Ctx} (hi : MInv m Γ) (h : m'.st = m.st) (hh : HeapOK m')
    (hnv : m.nv ≤ m'.nv) (hb : BlkLe m.blk m'.blk) (hB : BlocksIn m') : MInv m' Γ where
  dom v := by rw [h]; exact hi.dom v
  slot v E hv := by
    obtain ⟨sl, hsl, hok, hslot⟩ := hi.slot v E hv
    exact ⟨sl, by rw [h]; exact hsl, hok, hslot.grow h hb⟩
  heap := hh
  nvSt v hv := by rw [h] at hv; exact Nat.lt_of_lt_of_le (hi.nvSt v hv) hnv
  noInout := hi.noInout
  noRegion := hi.noRegion
  noDyn := hi.noDyn
  wf := hi.wf
  noSelf := hi.noSelf
  rootbLive := hi.rootbLive
  rootbLt := hi.rootbLt
  names := hi.names
  fresh := hi.fresh
  held v E sl T hE hl hsl hT := hi.held v E sl T hE hl (by rw [h] at hsl; exact hsl) hT
  pkgs v sl T hsl hT := hi.pkgs v sl T (by rw [h] at hsl; exact hsl) hT
  noPkg v E sl T hE hsl hT := hi.noPkg v E sl T hE (by rw [h] at hsl; exact hsl) hT
  armed v E sl hE hsl := (hi.armed v E sl hE (by rw [h] at hsl; exact hsl)).keep (hb := hb) fun _ _ _ dep _ =>
    (RootKeep.of_st (r := dep.root) h hb).vkeep hb
  shares v E sl T hE hsl hown hT := (hi.shares v E sl T hE (by rw [h] at hsl; exact hsl) hown hT).grow hb
  blocks := hB
  pkgFree x Ex o v hx hl hs i hn := (hi.pkgFree x Ex o v hx hl (by rw [← h]; exact hs) i (hn.ofSt h)).of_st h
  selfOwn v E T hv hT := hi.selfOwn v E T hv (by rw [← h]; exact hT)

/-- A3.2's second cut: **the invariant of the slots over another store that
    keeps only the blocks the slots reach through payloads that are read**
    (`rdBlk`; what a lock's payload reaches may be gone).  The slots' facts
    read only those: they are carried to the store with every lock's payload
    left out, swept from the slots there, and grown to `m'`.  (`m` itself
    with the locks' payloads left out need not be a heap: a view reads its
    lock's payload.) -/
theorem MInv.regrow {m m' : Mem} {Γ : Ctx} (hi : MInv m Γ) (h : m'.st = m.st) (hh : HeapOK m')
    (hnv : m.nv ≤ m'.nv)
    (hb : ∀ k bl, m.blk k = some bl → Reached m.vals (rdBlk m.blk) k → ∃ bl', m'.blk k = some bl' ∧ BlkKeep bl bl')
    (hB : BlocksIn m') : MInv m' Γ := by
  let mb : Mem := { m with blk := rdBlk m.blk }
  let ms : Mem := mb.sweep
  have hb1 : BlkLe m.blk mb.blk := BlkLe.rdBlk m.blk
  have hst2 : m'.st = ms.st := h
  have hb2 : BlkLe ms.blk m'.blk := by
    intro k bl hk
    obtain ⟨hk1, hr⟩ := Mem.sweep_blk.mp hk
    obtain ⟨bl0, hk0, rfl⟩ := rdBlk_some.mp hk1
    obtain ⟨bl', h1, h2⟩ := hb k bl0 hk0 hr
    refine ⟨bl', h1, ?_⟩
    obtain ⟨hty, hkd, ha⟩ := h2
    refine ⟨by rw [hty, Blk.rdOnly_ty], by rw [hkd, Blk.rdOnly_kind], fun hl hd => ?_⟩
    rw [Blk.rdOnly_kind] at hl hd
    rw [ha hl hd]
    obtain ⟨t, kd, p⟩ := bl0
    cases kd with
    | lock => exact absurd rfl hl
    | dead => exact absurd rfl hd
    | arc => rfl
    | static => rfl
    | view => rfl
  have hR : ∀ v, mb.vals v → mb.vals v := fun _ h => h
  have hslot : ∀ x sl, m.st x = some sl → mb.st x = some sl := fun _ _ h => h
  have hu : StaticUniq mb.blk := hi.heap.staticUniq.rdBlk
  -- AGORA-1158: what is kept by counted shares in `m` is in `mb`
  have hsk : ∀ {r : Var} {Er : Entry}, Γ r = some Er → Er.mode.isRoot = true → RootSK mb r :=
    fun hr hro => (hi.rootSK _ hr hro).to_rdBlk (m := m) (m' := mb) rfl rfl
  exact {
    dom := fun v => by rw [h]; exact hi.dom v
    slot := fun v E hv => by
      obtain ⟨sl, hsl, hok, hs⟩ := hi.slot v E hv
      have hs2 := (hs.grow (m := m) (m' := mb) rfl hb1).sweep hR hu (hslot v sl hsl)
        (fun hl hn dep hd => by
          obtain ⟨Ed, hEd, hrd⟩ := hi.wf.live v E hv hl (Or.inl hn) dep.root (List.mem_map_of_mem hd)
          exact hsk hEd hrd)
        fun hl w hw k hk => (hi.borrow_sreached hv hl (hw ▸ hsl) hk).to_rdBlk (m := m) (m' := mb) rfl rfl
      exact ⟨sl, by rw [h]; exact hsl, hok, hs2.grow hst2 hb2⟩
    heap := hh
    nvSt := fun v hv => by rw [h] at hv; exact Nat.lt_of_lt_of_le (hi.nvSt v hv) hnv
    noInout := hi.noInout
    noRegion := hi.noRegion
    noDyn := hi.noDyn
    wf := hi.wf
    noSelf := hi.noSelf
    rootbLive := hi.rootbLive
    rootbLt := hi.rootbLt
    names := hi.names
    fresh := hi.fresh
    held := fun v E sl T hE hl hsl hT => hi.held v E sl T hE hl (by rw [h] at hsl; exact hsl) hT
    pkgs := fun v sl T hsl hT => hi.pkgs v sl T (by rw [h] at hsl; exact hsl) hT
    noPkg := fun v E sl T hE hsl hT => hi.noPkg v E sl T hE (by rw [h] at hsl; exact hsl) hT
    armed := fun v E sl hE hsl => by
      have hsl0 : m.st v = some sl := by rw [h] at hsl; exact hsl
      have h1 : ArmOK mb E sl := (hi.armed v E sl hE hsl0).keep (hb := hb1) fun _ _ _ dep _ =>
        (RootKeep.of_st (m := m) (m' := mb) (r := dep.root) rfl hb1).vkeep hb1
      obtain ⟨sl', hsl', _, hs⟩ := hi.slot v E hE
      rw [hsl0] at hsl'; cases hsl'
      have h2 := h1.sweep hR hu (hslot v sl hsl0) (hs.1 (hi.noDyn v E hE)) fun hdb hos hn dep hd hnm => by
        obtain ⟨Er, hEr, hro⟩ := hi.wf.dtor v E hE hdb hos (Or.inl hn) dep hd hnm
        exact hsk hEr hro
      exact h2.keep (hb := hb2) fun _ _ _ dep _ =>
        (RootKeep.of_st (r := dep.root) hst2 hb2).vkeep hb2
    shares := fun v E sl T hE hsl hown hT => by
      have hsl0 : m.st v = some sl := by rw [h] at hsl; exact hsl
      have hx : mb.st v = some ⟨true, some T⟩ := by
        obtain ⟨o, val⟩ := sl; simp only at hT hown; subst hT hown; exact hsl0
      exact (((hi.shares v E sl T hE hsl0 hown hT).grow (m' := mb) hb1).sweep
        (Kept.slot hR hx)).grow hb2
    blocks := hB
    pkgFree x Ex o v hx hl hs i hn := (hi.pkgFree x Ex o v hx hl (by rw [← h]; exact hs) i (hn.ofSt h)).of_st h
    selfOwn := fun v E T hv hT => hi.selfOwn v E T hv (by rw [← h]; exact hT) }

/-- What a right-hand side hands to the binding that takes it. -/
structure RhsOut (m1 : Mem) (Γ1 : Ctx) (E : Entry) (v : Val) (o : Bool) : Prop where
  own    : o = E.mode.ownSlot
  mode   : E.mode = .own ∨ E.mode = .bor
  live   : E.live = true
  tyok   : E.ty.ok = true
  wf     : E.ty ≠ .int → ∀ r ∈ roots E.vdeps, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true
  valOwn : E.mode = .own → E.ty.owning = true ∧ WFv E.ty v ∧ ViewsOK m1 E.ty v E.held ∧
             v.ids.Nodup ∧ (∀ i ∈ v.ids, m1.alloc i = true ∧ i < m1.nid) ∧
             (∀ x U, OwnedAt m1 x U → ∀ i ∈ v.ids, i ∉ U.ids) ∧ SelfFree v ∧
             -- A3.1: ... and no block's payload holds its addresses
             (∀ i ∈ v.ids, ¬ PayAddr m1 i)
  valBor : E.mode = .bor → ValOK m1 E.ty v E.path E.held
  names  : (E.ty ≠ .int ∨ E.mode = .rootb) → NameOK Γ1 E
  held   : NamesIn v E.held
  pkgs   : PkgsOK v
  /-- A3.1: an owned value's shares name live blocks. -/
  shares : E.mode.ownSlot = true → SharesOK m1 E.ty v
  /-- AGORA-901: a `Vec` handle lent names a node no package holds, when it
      reaches memory through clean roots only and no share (`MInv.pkgFree`). -/
  pkgFree : ∀ i, PkgNames m1 Γ1 E v i → PkgFreeId m1 i

/-- AGORA-937: a right-hand side's value of a type that holds no closure
    holding bindings by name holds only packages capturing nothing by name. -/
theorem RhsOut.noPkg {m1 : Mem} {Γ1 : Ctx} {E : Entry} {v : Val} {o : Bool}
    (hout : RhsOut m1 Γ1 E v o) (hf : E.ty.hasFn = false) {fs : List Nat} {te : Ty}
    {ms : List Nat} {e : Val} {cs : List (Var × PMode × Ty)} (hs : Sub (.pkg fs te ms e cs) v) : cs = [] := by
  rcases hout.mode with h | h
  · exact (hout.valOwn h).2.1.no_pkg hf hs
  · exact (hout.valBor h).no_pkg hf hs

/-- AGORA-937: so a slot holding it passes `NoPkgS` for an entry of its type. -/
theorem RhsOut.noPkgS {m1 : Mem} {Γ1 : Ctx} {E : Entry} {v : Val} {o : Bool}
    (hout : RhsOut m1 Γ1 E v o) {E' : Entry} (hty : E'.ty = E.ty) {o' : Bool} :
    NoPkgS E' ⟨o', some v⟩ :=
  fun hf T hT _ _ _ _ _ hs => by cases hT; exact hout.noPkg (by rw [← hty]; exact hf) hs

/-- The context and memory after a right-hand side, and how they relate to
    before. -/
structure RhsPost (m m1 : Mem) (Γ Γ1 : Ctx) (F : List Var) : Prop where
  inv   : MInv m1 Γ1
  nv    : m1.nv = m.nv
  nid   : m.nid ≤ m1.nid
  dom   : ∀ x, (m1.st x).isSome = (m.st x).isSome
  frz   : ∀ x ∈ F, m1.st x = m.st x
  rootb : ∀ p Ep, Γ p = some Ep → Ep.mode = .rootb → Γ1 p = some Ep
  cdom  : ∀ x, (Γ1 x).isSome = (Γ x).isSome
  cmode : ∀ x E1, Γ1 x = some E1 → ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode ∧ E1.ty = E0.ty
  /-- A2-drop.2: a right-hand side gives no `letd` binding a new view. -/
  dkeep : DKeep Γ Γ1 []
  /-- A3.1: a right-hand side keeps every block (`arcNew` adds one). -/
  blk   : BlkLe m.blk m1.blk

/-- AGORA-901: a right-hand side keeps the clean roots: modes are kept, and
    borrowed parameters stay as they were. -/
theorem RhsPost.clean {m m1 : Mem} {Γ Γ1 : Ctx} {F : List Var} (post : RhsPost m m1 Γ Γ1 F) :
    CleanLe Γ1 Γ :=
  CleanLe.of_entries fun v E' hv => by
    obtain ⟨E0, h0, hm, _⟩ := post.cmode v E' hv
    exact ⟨E0, h0, hm, fun hrb => by
      have := post.rootb v E0 h0 hrb; rw [hv] at this; cases this; exact ⟨rfl, rfl⟩⟩

/-- AGORA-901: **a right-hand side's value, put in a slot**, names only what
    no package holds: what it named before, of addresses its fresh tree does
    not hold. -/
theorem RhsOut.pkgFree_set {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {E : Entry} {v : Val} {o : Bool}
    (hout : RhsOut m Γ E v o) {x : Var} :
    ∀ i, PkgNames (m.set x ⟨o, some v⟩) Γ E v i → PkgFreeId (m.set x ⟨o, some v⟩) i := by
  intro i hn
  have hst : ∀ r, r ≠ x → (m.set x ⟨o, some v⟩).st r = m.st r := fun r hr => by simp [upd_ne _ _ hr]
  have hownE : o = true → E.mode = .own := fun ho => by
    rcases hout.mode with h | h
    · exact h
    · rw [hout.own, h] at ho; cases ho
  have hn0 : PkgNames m Γ E v i := by
    rcases hn with h1 | h2 | ⟨hm, hc, c, r, T, t, d, es, hb, hT, hsn, hvn⟩ | h4
    · exact Or.inl h1
    · exact Or.inr (Or.inl h2)
    · refine Or.inr (Or.inr (Or.inl ⟨hm, hc, c, r, T, t, d, es, hb, ?_, hsn, hvn⟩))
      by_cases hrx : r = x
      · exfalso
        subst hrx
        simp only [Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq] at hT
        have hos : E.mode.ownSlot = false := by rcases hm with h | h <;> rw [h] <;> rfl
        rw [hout.own, hos] at hT; cases hT.1
      · rw [hst r hrx] at hT; exact hT
    · exact Or.inr (Or.inr (Or.inr h4))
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

/-- AGORA-901: what a right-hand side's value names lies in memory (its
    validity: `ValOK`, `HrefAt`, `ViewsOK`). -/
theorem RhsOut.named_home {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {E : Entry} {v : Val} {o : Bool}
    (hout : RhsOut m Γ E v o) {i : Nat} (hn : PkgNames m Γ E v i) :
    (∃ r T, m.st r = some ⟨true, some T⟩ ∧ i ∈ T.ids) ∨ PayAddr m i := by
  have hbor : (E.mode = .bor ∨ E.mode = .rootb) → ValOK m E.ty v E.path E.held := fun hm => by
    rcases hout.mode with h | h
    · rw [h] at hm; rcases hm with h' | h' <;> cases h'
    · exact hout.valBor h
  rcases hn with ⟨hm, _, ⟨c, hb, rfl⟩ | ⟨o', l, rfl⟩⟩ | ⟨hm, _, o', l, hb⟩ |
      ⟨hm, _, c, r, T, t, d, es, hb | ⟨o0, l0, rfl⟩, hT, hsn, o', l, hv⟩ | ⟨hos, _, o', l, hv⟩
  · obtain ⟨dep, t', H', d', es', hlan, _⟩ := (hbor hm).bare_href _ hb
    rcases hlan.home with ⟨x, T, hT, hsT⟩ | hp
    · exact Or.inl ⟨x, T, hT, hsT.ids _ (by simp [Val.ids])⟩
    · exact Or.inr (hp.payAddr hi.heap _ (by simp [Val.ids]))
  · rcases (hbor hm).bare_view i o' l (.refl _) with ⟨dep, t, hva⟩ | ⟨t, hsv⟩
    · exact hva.home hi.heap
    · exact .inr hsv.payAddr
  · rcases (hbor hm).bare_view i o' l hb with ⟨dep, t, hva⟩ | ⟨t, hsv⟩
    · exact hva.home hi.heap
    · exact .inr hsv.payAddr
  · obtain ⟨dep, t', H', d', es', hlan, hwn, hvs, _⟩ := (hbor hm).bare_href c hb
    have heq : Val.node t' c d' es' = .node t c d es := by
      rcases hlan.home with ⟨x, T', hT', hsT'⟩ | hp
      · exact (owned_unique hi.heap hT' hT hsT' hsn (i := c) (by simp [Val.head]) (by simp [Val.head])).2
      · exact (hi.heap.notPay hT (hsn.ids c (by simp [Val.ids])) (hp.payAddr hi.heap c (by simp [Val.ids]))).elim
    rw [← heq] at hv
    obtain ⟨s, hin⟩ := hwn.viewIn hv
    obtain ⟨d0, o0, l0, hvv, hvo⟩ := hvs s _ hin
    cases hvv
    exact viewOr_home hi.heap hvo
  · exact hi.viewNode_home (hbor hm) hT hsn hv
  · have hown : E.mode = .own := by
      rcases hout.mode with h | h
      · exact h
      · rw [h] at hos; cases hos
    obtain ⟨_, hwv, hvsv, _⟩ := hout.valOwn hown
    obtain ⟨s, hin⟩ := hwv.viewIn hv
    obtain ⟨d0, o0, l0, hvv, hvo⟩ := hvsv s _ hin
    cases hvv
    exact viewOr_home hi.heap hvo

/-- The fresh value a right-hand side hands over has addresses no owned
    tree and no payload holds. -/
theorem RhsOut.fresh {m : Mem} {Γ : Ctx} {E : Entry} {v : Val} {o : Bool} (hout : RhsOut m Γ E v o) :
    o = true → ∀ i ∈ v.ids, (∀ r U, m.st r = some ⟨true, some U⟩ → i ∉ U.ids) ∧ ¬ PayAddr m i := by
  intro ho i hiv
  have hown : E.mode = .own := by
    rcases hout.mode with h | h
    · exact h
    · rw [hout.own, h] at ho; cases ho
  obtain ⟨_, _, _, _, _, hdisj, _, hnp⟩ := hout.valOwn hown
  exact ⟨fun r U hU hiU => hdisj r U hU i hiv hiU, hnp i hiv⟩

/-- What a right-hand side hands over does not depend on whether its
    entry runs a destructor (A2-drop.2). -/
theorem RhsOut.setDtor {m1 : Mem} {Γ1 : Ctx} {E : Entry} {v : Val} {o : Bool}
    (h : RhsOut m1 Γ1 E v o) (b c : Bool) : RhsOut m1 Γ1 { E with dtor := b, dbind := c } v o :=
  ⟨h.own, h.mode, h.live, h.tyok, h.wf, h.valOwn, h.valBor, h.names, h.held, h.pkgs, h.shares, h.pkgFree⟩

/-- ... nor on whether its entry is marked fresh (`Entry.fresh`). -/
theorem RhsOut.setFresh {m1 : Mem} {Γ1 : Ctx} {E : Entry} {v : Val} {o : Bool}
    (h : RhsOut m1 Γ1 E v o) (f : Bool) : RhsOut m1 Γ1 { E with fresh := f } v o :=
  ⟨h.own, h.mode, h.live, h.tyok, h.wf, h.valOwn, h.valBor, h.names, h.held, h.pkgs, h.shares, h.pkgFree⟩

/-- ... nor on the held-freshness bit (Agora #916). -/
theorem RhsOut.setHeldFresh {m1 : Mem} {Γ1 : Ctx} {E : Entry} {v : Val} {o : Bool}
    (h : RhsOut m1 Γ1 E v o) (f : Bool) : RhsOut m1 Γ1 { E with heldFresh := f } v o :=
  ⟨h.own, h.mode, h.live, h.tyok, h.wf, h.valOwn, h.valBor, h.names, h.held, h.pkgs, h.shares, h.pkgFree⟩

/-- ... nor on whether it records an owned value as viewing more memory, of
    bound roots, than the value does (`HeldUp`). -/
theorem RhsOut.widen {m1 : Mem} {Γ1 : Ctx} {E : Entry} {v : Val} {o : Bool}
    (h : RhsOut m1 Γ1 E v o) (hmo : E.mode = .own) {H : List Dep} (hH : HeldUp Γ1 E H) :
    RhsOut m1 Γ1 { E with held := H } v o := by
  have hos : E.mode.ownSlot = true := by rw [hmo]; rfl
  have hv1 : ({ E with held := H } : Entry).vdeps = H := by simp [Entry.vdeps, hos]
  refine ⟨h.own, h.mode, h.live, h.tyok, fun ht r hr => ?_, fun hm => ?_, fun hb => ?_,
    fun hn => (h.names hn).widen hmo hH, h.held.mono hH.1, h.pkgs, h.shares,
    fun i hn => h.pkgFree i (PkgNames.weaken (E' := { E with held := H }) rfl (fun _ _ h => h)
      (fun d hd => hH.1 (List.mem_filter.mp hd).1) hn)⟩
  · rw [hv1] at hr
    obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
    exact hH.root hmo (h.wf ht) d hd
  · obtain ⟨a, b, c, d, e, f, g⟩ := h.valOwn hm
    exact ⟨a, b, c.mono hH.1, d, e, f, g⟩
  · have hb' : E.mode = .bor := hb
    rw [hmo] at hb'; cases hb'

/-- A2-drop.3a: ... nor on whether its type carries a destructor: an owned
    struct or enum value, or one of a destructor type over it moved in, is a
    value of the destructor type `Ty.dtor f t` (`StmtT.letd`). -/
theorem RhsOut.retype {m1 : Mem} {Γ1 : Ctx} {E : Entry} {v : Val} {o : Bool}
    (h : RhsOut m1 Γ1 E v o) (hmo : E.mode = .own) {f : Nat} {t : Ty}
    (hty : E.ty = t ∨ ∃ g, E.ty = .dtor g t) (hst : t.isStruct = true) :
    RhsOut m1 Γ1 { E with ty := .dtor f t } v o := by
  have hok : t.ok = true := by
    rcases hty with h' | ⟨g, h'⟩ <;> have := h.tyok <;> rw [h'] at this
    · exact this
    · simp only [Ty.ok, Bool.and_eq_true] at this; exact this.2
  have hne : E.ty ≠ .int := by rcases hty with h' | ⟨g, h'⟩ <;> rw [h'] <;> cases t <;> simp_all [Ty.isStruct]
  refine ⟨h.own, h.mode, h.live, by simp [Ty.ok, hst, hok], fun _ => h.wf hne, fun hm => ?_,
    fun hb => ?_, fun _ => h.names (Or.inl hne), h.held, h.pkgs, fun ho => ?_, h.pkgFree⟩
  · obtain ⟨_, hw, hv, d, e, f', g, i⟩ := h.valOwn hm
    have hw' : WFv t v := by
      rcases hty with h' | ⟨g, h'⟩ <;> rw [h'] at hw
      · exact hw
      · exact (WFv.dtor_iff.mp hw).2
    have hv' : ViewsOK m1 t v E.held := by
      rcases hty with h' | ⟨g, h'⟩ <;> rw [h'] at hv
      · exact hv
      · exact ViewsOK.dtor_iff.mp hv
    exact ⟨rfl, WFv.dtor_iff.mpr ⟨hst, hw'⟩, ViewsOK.dtor_iff.mpr hv', d, e, f', g, i⟩
  · have hb' : E.mode = .bor := hb
    rw [hmo] at hb'; cases hb'
  · have hs := h.shares ho
    show SharesOK m1 (.dtor f t) v
    rcases hty with h' | ⟨g, h'⟩ <;> rw [h'] at hs
    · exact SharesOK.dtor_iff.mpr hs
    · exact SharesOK.dtor_iff.mpr (SharesOK.dtor_iff.mp hs)

/-- A2-drop.3b: ... or as the type `letd` binds it at: that destructor type,
    or the value's own, a `Vec` of destructor values. -/
theorem RhsOut.retypeL {m1 : Mem} {Γ1 : Ctx} {E : Entry} {v : Val} {o : Bool}
    (h : RhsOut m1 Γ1 E v o) (hmo : E.mode = .own) {f : Nat} {t τ : Ty}
    (hty : LetdTy f t E.ty τ) (hst : t.isStruct = true) :
    RhsOut m1 Γ1 { E with ty := τ } v o := by
  rcases hty with ⟨rfl, hty⟩ | ⟨_, _, he⟩
  · exact h.retype hmo hty hst
  · rw [← he]; exact h

/-! #### A3.5b: subsumption between closure classes

A closure taken at a class above its own (`RhsT.moveUp`, `RhsT.copyUp`) is the
value it was: what the invariant asks of it at the new class it had at the old
one.  The class is read only by `Cross.Fits` (monotone, `Cross.Fits.mono`) and
by where an environment may hold views (`ViewIn.pkg`: at `any` or, AGORA-1319, `lent` only) or shares
(`ArcIn.pkg`: where `q.shares`), and an environment that fits a class below holds
none of what that class excludes. -/

theorem WFv.up {ms : List Nat} {q q' : Cross} {v : Val} (h : WFv (.fn ms q) v) (hle : q.Le q') :
    WFv (.fn ms q') v := by
  cases h with | pkg hw hq => exact .pkg hw (hq.mono hle)

theorem ValOK.up {m : Mem} {ms : List Nat} {q q' : Cross} {v : Val} {P H : List Dep}
    (h : ValOK m (.fn ms q) v P H) (hle : q.Le q') : ValOK m (.fn ms q') v P H := by
  cases h with | pkg hx hq => exact .pkg hx (hq.mono hle)

theorem ViewsOK.up {m : Mem} {ms : List Nat} {q q' : Cross} {v : Val} {H : List Dep}
    (hw : WFv (.fn ms q) v) (h : ViewsOK m (.fn ms q) v H) : ViewsOK m (.fn ms q') v H := by
  intro s w hin
  cases hin with
  | pkg hin' =>
    cases q with
    | any => exact h s w (.pkg hin' rfl)
    | lent => exact h s w (.pkg hin' rfl)
    | _ =>
      cases hw with
      | pkg _ hq => exact absurd hin'.holdsView (by rw [(hq.1 rfl).1]; simp)

theorem SharesOK.up {m : Mem} {ms : List Nat} {q q' : Cross} {v : Val}
    (hw : WFv (.fn ms q) v) (h : SharesOK m (.fn ms q) v) : SharesOK m (.fn ms q') v := by
  cases hw with
  | pkg _ hq => exact SharesOK.mk_pkg (h.pkg' hq)

/-- What a right-hand side makes, taken at a class above its own. -/
theorem RhsOut.up {m1 : Mem} {Γ1 : Ctx} {E : Entry} {v : Val} {o : Bool} {ms : List Nat} {q q' : Cross}
    (h : RhsOut m1 Γ1 E v o) (hty : E.ty = .fn ms q) (hle : q.Le q') :
    RhsOut m1 Γ1 { E with ty := .fn ms q' } v o := by
  have hni : E.ty ≠ .int := by rw [hty]; simp
  refine ⟨h.own, h.mode, h.live, rfl, fun _ => h.wf hni, fun hm => ?_, fun hb => ?_,
    fun _ => h.names (Or.inl hni), h.held, h.pkgs, fun hos => ?_, h.pkgFree⟩
  · obtain ⟨_, hw, hv, h1, h2, h3, h4, h5⟩ := h.valOwn hm
    rw [hty] at hw hv
    exact ⟨rfl, hw.up hle, hv.up hw, h1, h2, h3, h4, h5⟩
  · have := h.valBor hb
    rw [hty] at this
    exact this.up hle
  · have hm : E.mode = .own := by
      rcases h.mode with hm | hm
      · exact hm
      · have : E.mode.ownSlot = true := hos
        rw [hm] at this; cases this
    have hw := (h.valOwn hm).2.1
    have hs := h.shares hos
    rw [hty] at hw hs
    exact hs.up hw

theorem RhsPost.same {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) : RhsPost m m Γ Γ F :=
  ⟨hi, rfl, Nat.le_refl _, fun _ => rfl, fun _ _ => rfl, fun _ _ h _ => h, fun _ => rfl,
    fun _ E1 h => ⟨E1, h, rfl, rfl⟩, DKeep.refl Γ [], BlkLe.refl _⟩

/-! ### What values capture by name -/

theorem namesL_append (es fs : List Val) : namesL (es ++ fs) = namesL es ++ namesL fs := by
  induction es with
  | nil => simp [namesL]
  | cons e es ih => simp [namesL, ih, List.append_assoc]

theorem names_elem {t : Ty} {c d : Nat} {es : List Val} {e : Val} (he : e ∈ es) :
    ∀ x ∈ e.names, x ∈ (Val.node t c d es).names := by
  intro x hx
  simp only [Val.names]
  induction es with
  | nil => cases he
  | cons a as ih =>
    simp only [namesL, List.mem_append]
    rcases List.mem_cons.mp he with rfl | h
    · exact Or.inl hx
    · exact Or.inr (ih h)

theorem names_lendOf : (v : Val) → ∀ x ∈ (lendOf v).names, x ∈ v.names
  | .int _ => fun _ h => h
  | .node .. => fun _ h => by simp [lendOf, Val.names] at h
  | .href _ => fun _ h => h
  | .view .. => fun _ h => h
  | .pair a b => fun x h => by
    simp only [lendOf, Val.names, List.mem_append] at h ⊢
    exact h.imp (names_lendOf a x) (names_lendOf b x)
  | .inl a => fun x h => by simp only [lendOf, Val.names] at h ⊢; exact names_lendOf a x h
  | .inr a => fun x h => by simp only [lendOf, Val.names] at h ⊢; exact names_lendOf a x h
  | .pkg fs te ms a cs => fun x h => by
    simp only [lendOf, Val.names, List.mem_append] at h ⊢
    exact h.imp id (names_lendOf a x)
  | .arc _ _ => fun _ h => h
  | .lk _ => fun _ h => h
  | .cell _ => fun _ h => by simp [lendOf, Val.names] at h

theorem sub_lendOf : (v : Val) → ∀ {w}, Sub w (lendOf v) → ∃ w0, Sub w0 v ∧ lendOf w0 = w
  | .int _, _, h => by
    rcases h.cases' with h | ⟨e, hc, _⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc; cases hc
  | .node .., w, h => by
    rcases h.cases' with h | ⟨e, hc, _⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc; cases hc
  | .href _, _, h => by
    rcases h.cases' with h | ⟨e, hc, _⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc; cases hc
  | .view .., _, h => by
    rcases h.cases' with h | ⟨e, hc, _⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc; cases hc
  | .arc _ _, _, h => by
    rcases h.cases' with h | ⟨e, hc, _⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc; cases hc
  | .lk _, _, h => by
    rcases h.cases' with h | ⟨e, hc, _⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc; cases hc
  | .cell _, _, h => by
    rcases h.cases' with h | ⟨e, hc, _⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc; cases hc
  | .pair a b, w, h => by
    rcases h.cases' with h | ⟨e, hc, hs⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc
      cases hc with
      | fst => obtain ⟨w0, h0, rfl⟩ := sub_lendOf a hs; exact ⟨w0, Sub.fst h0, rfl⟩
      | snd => obtain ⟨w0, h0, rfl⟩ := sub_lendOf b hs; exact ⟨w0, Sub.snd h0, rfl⟩
  | .inl a, w, h => by
    rcases h.cases' with h | ⟨e, hc, hs⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc
      cases hc with
      | inl => obtain ⟨w0, h0, rfl⟩ := sub_lendOf a hs; exact ⟨w0, Sub.inl h0, rfl⟩
  | .inr a, w, h => by
    rcases h.cases' with h | ⟨e, hc, hs⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc
      cases hc with
      | inr => obtain ⟨w0, h0, rfl⟩ := sub_lendOf a hs; exact ⟨w0, Sub.inr h0, rfl⟩
  | .pkg fs te ms a cs, w, h => by
    rcases h.cases' with h | ⟨e, hc, hs⟩
    · exact ⟨_, Sub.refl _, h.symm⟩
    · simp only [lendOf] at hc
      cases hc with
      | pkg => obtain ⟨w0, h0, rfl⟩ := sub_lendOf a hs; exact ⟨w0, Sub.pkg h0, rfl⟩

theorem NamesIn.sub {T T' : Val} {H : List Dep} (h : NamesIn T H)
    (hn : ∀ c ∈ T'.names, c ∈ T.names) : NamesIn T' H := fun c hc => h c (hn c hc)

theorem NamesIn.lendOf {T : Val} {H : List Dep} (h : NamesIn T H) : NamesIn (lendOf T) H :=
  h.sub (names_lendOf T)

theorem NamesIn.nil {T : Val} (H : List Dep) (hn : T.names = []) : NamesIn T H := by
  intro c hc; rw [hn] at hc; cases hc

theorem PkgsOK.sub {T T' : Val} (h : PkgsOK T) (hs : Sub T' T) : PkgsOK T' :=
  fun fs te ms e cs h' => h fs te ms e cs (h'.trans hs)

theorem PkgsOK.lendOf {T : Val} (h : PkgsOK T) : PkgsOK (lendOf T) := by
  intro fs te ms e cs hs
  obtain ⟨w0, h0, hw⟩ := sub_lendOf T hs
  cases w0 with
  | pkg fs0 te0 ms0 e0 cs0 =>
    simp only [A2.lendOf, Val.pkg.injEq] at hw
    obtain ⟨rfl, rfl, rfl, rfl, rfl⟩ := hw
    obtain ⟨hnd, hmd, hdis, hrep⟩ := h _ _ _ _ _ h0
    exact ⟨hnd, hmd, fun c hc c' hc' => hdis c hc c' (names_lendOf e0 c' hc'),
      fun c' hc' => hrep c' (names_lendOf e0 c' hc')⟩
  | _ => simp [A2.lendOf] at hw

/-- A value with no closure inside. -/
theorem PkgsOK.leaf {T : Val} (hT : ∀ e, ¬ Child e T) (hp : ∀ fs te ms e cs, T ≠ .pkg fs te ms e cs) :
    PkgsOK T := by
  intro fs te ms e cs hs
  rcases hs.cases' with h | ⟨e', hc, _⟩
  · exact absurd h.symm (hp _ _ _ _ _)
  · exact absurd hc (hT e')

theorem DepsNamed.sub {Γ : Ctx} {a b : List Dep} (h : DepsNamed Γ a) (hs : b ⊆ a) : DepsNamed Γ b :=
  fun d hd => h d (hs hd)

theorem DepsNamed.append {Γ : Ctx} {a b : List Dep} (h1 : DepsNamed Γ a) (h2 : DepsNamed Γ b) :
    DepsNamed Γ (a ++ b) := by
  intro d hd
  rcases List.mem_append.mp hd with h | h
  · exact h1 d h
  · exact h2 d h

theorem DepsNamed.nil (Γ : Ctx) : DepsNamed Γ [] := fun _ h => by cases h

theorem NameOK.mono {Γ : Ctx} {E E' : Entry} (h : NameOK Γ E) (hs : E'.vdeps ⊆ E.vdeps) : NameOK Γ E' :=
  fun d hd => h d (hs hd)

theorem NameOK.held {Γ : Ctx} {E : Entry} (h : NameOK Γ E) : DepsNamed Γ E.held :=
  h.sub fun _ hd => List.mem_append_right _ hd

theorem NameOK.path {Γ : Ctx} {E : Entry} (h : NameOK Γ E) (ho : E.mode.ownSlot = false) :
    DepsNamed Γ E.path :=
  h.sub fun _ hd => by simp only [Entry.vdeps, ho]; exact List.mem_append_left _ hd

/-- A borrow of `y` (other than by name) depends by name on what `y`'s own
    path does. -/
theorem derive_named {Γ : Ctx} {y : Var} {E : Entry} (h : NameOK Γ E) {k : Kind}
    (hk : k.isName = false) : DepsNamed Γ (derive y E k) := by
  intro d hd b t hkd
  rcases mem_derive hd with ⟨_, rfl⟩ | ⟨ho, d0, hd0, rfl⟩
  · exfalso
    rcases rootKind_cases E.ty k with h' | ⟨rfl, h'⟩ <;> simp_all [Kind.isName]
  · exact h.path ho d0 hd0 b t (comp_name hkd hk)


theorem elemE_named {Γ : Ctx} {y : Var} {E : Entry} (h : NameOK Γ E) (t : Ty) :
    NameOK Γ (elemE y E t) := by
  cases t with
  | int => show DepsNamed Γ ([] ++ []); exact DepsNamed.nil Γ
  | slice s => show DepsNamed Γ (E.held ++ E.held); exact h.held.append h.held
  | vec s => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | prod a b => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | sum a b => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | fn ms => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | arc a => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | rguard a => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | lk a => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | cell a => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | dtor f a => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | mus _ _ => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | mup _ _ => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held
  | rv => show DepsNamed Γ (derive y E .inner ++ E.held); exact (derive_named h rfl).append h.held

theorem projDeps_named {Γ : Ctx} {y : Var} {E : Entry} (h : NameOK Γ E)
    {k : Kind} (hk : k.isName = false := by rfl) : DepsNamed Γ (projDeps y E k) := by
  unfold projDeps
  split
  · intro d hd b t hkd; simp only [List.mem_singleton] at hd; subst hd; simp only at hkd; subst hkd; cases hk
  · split
    · intro d hd b t hkd; simp only [List.mem_singleton] at hd; subst hd; cases hkd
    · rename_i ho _; exact h.path (by simpa using ho)

/-- What an entry holds by name stays so in a context whose bindings keep
    their types and modes, and those that are live and hold nothing stay so. -/
theorem NameOK.transport {Γ Γ' : Ctx} {E E' : Entry} (h : NameOK Γ E)
    (hΓ : ∀ r Er, r ∈ roots E'.vdeps → Γ r = some Er → Er.live = true → Er.held = [] →
      Er.mode.ownSlot = true → ∃ Er', Γ' r = some Er' ∧ Er'.live = true ∧ Er'.held = [] ∧ Er'.ty = Er.ty ∧ Er'.mode = Er.mode)
    (hs : E'.vdeps ⊆ E.vdeps) : NameOK Γ' E' := by
  intro d hd b t hk
  obtain ⟨Er, hEr, hl, hh, ht, ho, hc⟩ := h d (hs hd) b t hk
  obtain ⟨Er', hEr', hl', hh', ht', hm'⟩ := hΓ _ _ (List.mem_map_of_mem hd) hEr hl hh ho
  exact ⟨Er', hEr', hl', hh', by rw [ht', ht], by rw [hm']; exact ho, by rw [hm']; exact hc⟩

theorem names_child {x T : Val} (h : Child x T) : ∀ c ∈ x.names, c ∈ T.names := by
  intro c hc
  cases h with
  | elem he => exact names_elem he c hc
  | fst => simp only [Val.names]; exact List.mem_append_left _ hc
  | snd => simp only [Val.names]; exact List.mem_append_right _ hc
  | inl => simp only [Val.names]; exact hc
  | inr => simp only [Val.names]; exact hc
  | pkg => simp only [Val.names]; exact List.mem_append_right _ hc

theorem names_sub {x T : Val} (h : Sub x T) : ∀ c ∈ x.names, c ∈ T.names := by
  induction h with
  | refl => exact fun c hc => hc
  | child he _ ih => exact fun c hc => names_elem he c (ih c hc)
  | fst _ ih => intro c hc; simp only [Val.names]; exact List.mem_append_left _ (ih c hc)
  | snd _ ih => intro c hc; simp only [Val.names]; exact List.mem_append_right _ (ih c hc)
  | inl _ ih => intro c hc; simp only [Val.names]; exact ih c hc
  | inr _ ih => intro c hc; simp only [Val.names]; exact ih c hc
  | pkg _ ih => intro c hc; simp only [Val.names]; exact List.mem_append_right _ (ih c hc)

theorem namesL_mem {es : List Val} {c : Var × PMode × Ty} (h : c ∈ namesL es) : ∃ e ∈ es, c ∈ e.names := by
  induction es with
  | nil => cases h
  | cons a as ih =>
    simp only [namesL, List.mem_append] at h
    rcases h with h | h
    · exact ⟨a, List.mem_cons_self .., h⟩
    · obtain ⟨e, he, hc⟩ := ih h; exact ⟨e, List.mem_cons_of_mem _ he, hc⟩

/-- A binding captured by name is captured by some closure in the value. -/
theorem names_pkg : (T : Val) → ∀ c ∈ T.names, ∃ fs te ms e cs, Sub (.pkg fs te ms e cs) T ∧ c ∈ cs
  | .int _, c, h => by simp [Val.names] at h
  | .href _, c, h => by simp [Val.names] at h
  | .view .., c, h => by simp [Val.names] at h
  | .node t c0 d es, c, h => by
    simp only [Val.names] at h
    obtain ⟨e, he, hc⟩ := namesL_mem h
    obtain ⟨fs, te, ms, e', cs, hs, hcs⟩ := names_pkg e c hc
    exact ⟨fs, te, ms, e', cs, Sub.child he hs, hcs⟩
  | .pair a b, c, h => by
    simp only [Val.names, List.mem_append] at h
    rcases h with h | h
    · obtain ⟨fs, te, ms, e', cs, hs, hcs⟩ := names_pkg a c h; exact ⟨fs, te, ms, e', cs, Sub.fst hs, hcs⟩
    · obtain ⟨fs, te, ms, e', cs, hs, hcs⟩ := names_pkg b c h; exact ⟨fs, te, ms, e', cs, Sub.snd hs, hcs⟩
  | .inl a, c, h => by
    simp only [Val.names] at h
    obtain ⟨fs, te, ms, e', cs, hs, hcs⟩ := names_pkg a c h; exact ⟨fs, te, ms, e', cs, Sub.inl hs, hcs⟩
  | .inr a, c, h => by
    simp only [Val.names] at h
    obtain ⟨fs, te, ms, e', cs, hs, hcs⟩ := names_pkg a c h; exact ⟨fs, te, ms, e', cs, Sub.inr hs, hcs⟩
  | .pkg fs te ms a cs, c, h => by
    simp only [Val.names, List.mem_append] at h
    rcases h with h | h
    · exact ⟨fs, te, ms, a, cs, Sub.refl _, h⟩
    · obtain ⟨fs', te', ms', e', cs', hs, hcs⟩ := names_pkg a c h
      exact ⟨fs', te', ms', e', cs', Sub.pkg hs, hcs⟩

/-- How a value's closures capture by name: each binding is read or changed. -/
theorem PkgsOK.mode {T : Val} (h : PkgsOK T) {c : Var × PMode × Ty} (hc : c ∈ T.names) :
    c.2.1 = .inp ∨ ∃ b, c.2.1 = .inout b ∧ b ≠ .none := by
  obtain ⟨fs, te, ms, e, cs, hs, hcs⟩ := names_pkg T c hc
  rcases (h fs te ms e cs hs).2.1 c hcs with h1 | ⟨b, hb, hbn, _⟩
  · exact .inl h1
  · exact .inr ⟨b, hb, hbn⟩

theorem own_named {Γ : Ctx} {t : Ty} {D : List Dep} (h : DepsNamed Γ D) :
    NameOK Γ ⟨t, .own, true, [], D, false, false, false, false⟩ :=
  fun d hd => h d (by simpa [Entry.vdeps, Mode.ownSlot] using hd)

theorem PkgsOK.elem {t : Ty} {c d : Nat} {es : List Val} {e : Val} (h : PkgsOK (.node t c d es))
    (he : e ∈ es) : PkgsOK e :=
  h.sub (Sub.child he (Sub.refl _))

/-- A3.5b: a value of a type that holds no view holds only Send packages,
    each capturing nothing by name (it used to hold none). -/
theorem WFv.noView_pkg {τ : Ty} {v : Val} (hw : WFv τ v) (hhv : τ.holdsView = false) {fs : List Nat}
    {te : Ty} {ms : List Nat} {e : Val} {cs : List (Var × PMode × Ty)} (hs : Sub (.pkg fs te ms e cs) v) :
    cs = [] := by
  induction hw with
  | int => cases hs
  | view => cases hs
  | node _ ih =>
    cases hs with
    | child he h => exact ih _ he (by simpa [Ty.holdsView] using hhv) h
  | pair _ _ iha ihb =>
    simp only [Ty.holdsView, Bool.or_eq_false_iff] at hhv
    cases hs with
    | fst h => exact iha hhv.1 h
    | snd h => exact ihb hhv.2 h
  | inl _ ih => simp only [Ty.holdsView, Bool.or_eq_false_iff] at hhv; cases hs with | inl h => exact ih hhv.1 h
  | inr _ ih => simp only [Ty.holdsView, Bool.or_eq_false_iff] at hhv; cases hs with | inr h => exact ih hhv.2 h
  | pkg _ hq ih =>
    obtain ⟨hv, _, hcs⟩ := hq.send hhv
    cases hs with
    | refl => exact hcs
    | pkg h => exact ih hv h
  | arc _ _ => cases hs
  | rguard _ _ => cases hs
  | lk => cases hs
  | cell => cases hs
  | dtor _ _ ih => exact ih hhv hs
  | mus _ ih => mu_ih; exact ih hhv hs
  | mup _ ih => mu_ih; exact ih hhv hs

/-- ... so its packages are well formed (`PkgsOK`): none captures anything. -/
theorem WFv.pkgsOK_noView {τ : Ty} {v : Val} (hw : WFv τ v) (hhv : τ.holdsView = false) : PkgsOK v := by
  intro fs te ms e cs hs
  rw [hw.noView_pkg hhv hs]
  refine ⟨by simp, by simp, by simp, fun c' hc' => ?_⟩
  obtain ⟨fs', te', ms', e', cs', hs', hc⟩ := names_pkg e c' hc'
  rw [hw.noView_pkg hhv ((Sub.pkg hs').trans hs)] at hc; cases hc

/-- AGORA-1179: ... and so does a value of a type that holds no closure
    that may hold views (`Ty.hasFn`): each of its packages is Send. -/
theorem WFv.noFn_pkg {τ : Ty} {v : Val} (hw : WFv τ v) (hhf : τ.hasFn = false) {fs : List Nat}
    {te : Ty} {ms : List Nat} {e : Val} {cs : List (Var × PMode × Ty)} (hs : Sub (.pkg fs te ms e cs) v) :
    cs = [] := by
  induction hw with
  | int => cases hs
  | view => cases hs
  | node _ ih =>
    cases hs with
    | child he h => exact ih _ he (by simpa [Ty.hasFn] using hhf) h
  | pair _ _ iha ihb =>
    simp only [Ty.hasFn, Bool.or_eq_false_iff] at hhf
    cases hs with
    | fst h => exact iha hhf.1 h
    | snd h => exact ihb hhf.2 h
  | inl _ ih => simp only [Ty.hasFn, Bool.or_eq_false_iff] at hhf; cases hs with | inl h => exact ih hhf.1 h
  | inr _ ih => simp only [Ty.hasFn, Bool.or_eq_false_iff] at hhf; cases hs with | inr h => exact ih hhf.2 h
  | pkg hw' hq ih =>
    -- (a Send package, or AGORA-1319 a `lent` one: it captures nothing by
    -- name, nor do the packages its environment holds)
    obtain ⟨hf', hcs⟩ := hq.noFn hhf
    cases hs with
    | refl => exact hcs
    | pkg h => exact ih hf' h
  | arc _ _ => cases hs
  | rguard _ _ => cases hs
  | lk => cases hs
  | cell => cases hs
  | dtor _ _ ih => exact ih (by simpa [Ty.hasFn] using hhf) hs
  | mus _ ih => mu_ih; exact ih hhf hs
  | mup _ ih => mu_ih; exact ih hhf hs

/-- ... so its packages are well formed. -/
theorem WFv.pkgsOK_noFn {τ : Ty} {v : Val} (hw : WFv τ v) (hhf : τ.hasFn = false) : PkgsOK v := by
  intro fs te ms e cs hs
  rw [hw.noFn_pkg hhf hs]
  refine ⟨by simp, by simp, by simp, fun c' hc' => ?_⟩
  obtain ⟨fs', te', ms', e', cs', hs', hc⟩ := names_pkg e c' hc'
  rw [hw.noFn_pkg hhf ((Sub.pkg hs').trans hs)] at hc; cases hc

/-- A3.1: a payload's packages are well formed (A3.5b: it holds Sync ones). -/
theorem MInv.pay_pkgs {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {k : Nat} {bl : Blk} (hk : m.blk k = some bl)
    {n : Val} (hs : Sub n bl.rd) : PkgsOK n := by
  obtain ⟨_, hhv, hw, _⟩ := hi.blocks k bl hk
  intro fs te ms e cs hp
  rcases Blk.sub_rd hs with ⟨_, q, hq, hs'⟩ | rfl
  · rcases hhv.noFnView with hhv | hhf
    · exact (hw q hq).1.pkgsOK_noView hhv _ _ _ _ _ (hp.trans hs')
    · exact (hw q hq).1.pkgsOK_noFn hhf _ _ _ _ _ (hp.trans hs')
  · cases hp

/-- A3.5's third cut: no payload its holders read holds a cell share: a lock
    block's is read by no one, and an `arc` block's and a view's are of a type
    that holds none (`MInv.blocks`).  So a cell share lent out of memory is
    lent out of a slot's tree. -/
theorem MInv.noCellPay {m : Mem} {Γ : Ctx} (hi : MInv m Γ) (k : Nat) : ¬ InPay m (.cell k) := by
  rintro ⟨k', bl, hk, hs⟩
  obtain ⟨_, _, hpay, hkind⟩ := hi.blocks k' bl hk
  have hrd : bl.rd = .int 0 ∨ ∃ p, bl.pay = some p ∧ bl.rd = p ∧ bl.kind ≠ .lock := by
    obtain ⟨ty, kd, pay⟩ := bl
    cases kd <;> cases pay <;> simp [Blk.rd, Blk.tree]
  rcases hrd with h | ⟨p, hp, h, hnl⟩
  · rw [h] at hs; cases hs
  · rw [h] at hs
    rcases hkind with hl | hnc
    · exact hnl hl
    · exact (hpay p hp).1.noCell_hasCell hnc hs

/-- AGORA-1077: every share the store counts names a block of the store: one
    in an owned slot's tree (live or not: a slot that owns holds a
    well-formed tree, `SlotOK`), and one in a block's payload (`blocks`).
    The easy half of "a block is in the store exactly when its count is above
    zero". -/
theorem MInv.counted_blk {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {k : Nat} :
    ((∃ x T, m.st x = some ⟨true, some T⟩ ∧ ShareIn k T) ∨
      (∃ k' bl p, m.blk k' = some bl ∧ bl.pay = some p ∧ ShareIn k p)) →
    ∃ bl, m.blk k = some bl := by
  rintro (⟨x, T, hT, hs⟩ | ⟨k', bl, p, hk', hp, hs⟩)
  · have hx : (Γ x).isSome = true := by rw [hi.dom x, hT]; rfl
    obtain ⟨E, hE⟩ := Option.isSome_iff_exists.mp hx
    obtain ⟨sl, hsl, _, hso, hown, _⟩ := hi.slotS x E hE (hi.noDyn x E hE)
    rw [hT] at hsl; cases hsl
    have hos : E.mode.ownSlot = true := by simpa using hso.symm
    have hw : WFv E.ty T := (hown hos).2.1 T rfl
    exact (hi.shares x E _ T hE hT rfl rfl).blk_of_shareIn hw hs
  · obtain ⟨hw, hsh⟩ := (hi.blocks k' bl hk').2.2.1 p hp
    exact hsh.blk_of_shareIn hw hs

/-- A3.5's third cut: a cell share a borrowed value holds lands through one of
    the value's dependencies (a borrowed value holds no node: its cell shares
    are at its top). -/
theorem valOK_cell_sub {m : Mem} {k : Nat} {τ : Ty} {w : Val} {P H : List Dep}
    (hok : ValOK m τ w P H) (hs : Sub (.cell k) w) : ∃ dep ∈ P ++ H, CellLanded m dep k := by
  induction hok with
  | int => cases hs
  | href _ => cases hs
  | view _ => cases hs
  | sview _ => cases hs
  | arc _ _ _ _ => cases hs
  | rguard _ _ _ _ => cases hs
  | lk _ => cases hs
  | cell _ hl =>
    cases hs
    obtain ⟨dep, hd, hla⟩ := hl
    exact ⟨dep, List.mem_append_left _ hd, hla⟩
  | pair _ _ ihx ihy =>
    cases hs with
    | fst hs => obtain ⟨dep, hd, rest⟩ := ihx hs; exact ⟨dep, append_proj_sub hd, rest⟩
    | snd hs => obtain ⟨dep, hd, rest⟩ := ihy hs; exact ⟨dep, append_proj_sub hd, rest⟩
  | inl _ ih =>
    cases hs with
    | inl hs => obtain ⟨dep, hd, rest⟩ := ih hs; exact ⟨dep, append_proj_sub hd, rest⟩
  | inr _ ih =>
    cases hs with
    | inr hs => obtain ⟨dep, hd, rest⟩ := ih hs; exact ⟨dep, append_proj_sub hd, rest⟩
  | pkg _ _ ih =>
    cases hs with
    | pkg hs => obtain ⟨dep, hd, rest⟩ := ih hs; exact ⟨dep, append_envDeps_sub hd, rest⟩
  | dtor _ ih => exact ih hs
  | mus _ ih => mu_ih; exact ih hs
  | mup _ ih => mu_ih; exact ih hs

/-- One step back along a live borrow's dependencies: the cell share it holds
    is in an owned slot's tree, or at the top of a borrowed parameter it
    depends on. -/
theorem MInv.cell_step {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {v : Var} {E : Entry} {w : Val} {k : Nat}
    (hv : Γ v = some E) (hl : E.live = true) (hsl : m.st v = some ⟨false, some w⟩) (hs : Sub (.cell k) w) :
    OwnedCell m k ∨ ∃ r Er u, r ∈ roots E.vdeps ∧ Γ r = some Er ∧ Er.mode = .rootb ∧
      m.st r = some ⟨false, some u⟩ ∧ Sub (.cell k) u := by
  obtain ⟨sl, hsl', _, hso, _, hbor⟩ := hi.slotS v E hv (hi.noDyn v E hv)
  rw [hsl] at hsl'; cases hsl'
  have hos : E.mode.ownSlot = false := by simpa using hso.symm
  obtain ⟨w', hw', hok⟩ := hbor hos hl
  cases hw'
  obtain ⟨dep, hd, n0, hr, hlk⟩ := valOK_cell_sub hok hs
  have hnint : E.ty ≠ .int := by
    intro h; rw [h] at hok; obtain ⟨_, rfl⟩ := valOK_int.mp hok; cases hs
  have hdv : dep.root ∈ roots E.vdeps := by
    simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_map]
    exact ⟨dep, hd, rfl⟩
  obtain ⟨Er, hEr, hroot⟩ := hi.wf.live v E hv hl (Or.inl hnint) dep.root hdv
  rcases hr.node with ⟨T, hT, ht⟩ | ⟨u, c, hu, ht, hn⟩ | ⟨u, d, o', l, hu, ht, hn⟩ | ⟨u, k', q, hu, ht, rfl⟩ |
    ⟨u, k', hu, ht, rfl⟩
  · exact .inl ⟨dep.root, T, hT, hlk.sub.trans ht.sub⟩
  · rcases hn with ⟨x, T, hx, hsx, _⟩ | ⟨kb, bl, hkb, hsb, _⟩
    · exact .inl ⟨x, T, hx, hlk.sub.trans hsx⟩
    · exact absurd ⟨kb, bl, hkb, hlk.sub.trans hsb⟩ (hi.noCellPay k)
  · rcases hn with ⟨x, T, hx, hsx, _⟩ | ⟨kb, bl, hkb, hsb, _⟩
    · exact .inl ⟨x, T, hx, hlk.sub.trans hsx⟩
    · exact absurd ⟨kb, bl, hkb, hlk.sub.trans hsb⟩ (hi.noCellPay k)
  · have := lands_share hlk; scases this
  · have he := lands_cell hlk
    cases he
    obtain ⟨slr, hslr, _, hsor, _, _⟩ := hi.slotS dep.root Er hEr (hi.noDyn dep.root Er hEr)
    have hrb : Er.mode = .rootb := by
      rw [hu] at hslr; cases hslr
      cases hme : Er.mode with
      | own => rw [hme] at hsor; simp [Mode.ownSlot] at hsor
      | inout b => exact absurd hme (hi.noInout _ Er b hEr)
      | region => exact absurd hme (hi.noRegion _ Er hEr)
      | dyn => exact absurd hme (hi.noDyn _ Er hEr)
      | rootb => rfl
      | bor => rw [hme] at hroot; simp [Mode.isRoot] at hroot
    exact .inr ⟨dep.root, Er, u, hdv, hEr, hrb, hu, ht.sub⟩

/-- A borrowed parameter that holds a cell share has an owner of it in the
    store: back along its dependencies, which are earlier bindings
    (`rootbLt`), to an owned tree. -/
theorem MInv.rootb_cell {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {k : Nat} :
    ∀ (r : Var) {Er : Entry} {u : Val}, Γ r = some Er → Er.mode = .rootb →
      m.st r = some ⟨false, some u⟩ → Sub (.cell k) u → OwnedCell m k := by
  intro r
  induction r using Nat.strongRecOn with
  | _ r ih =>
  intro Er u hr hrb hu hs
  rcases hi.cell_step hr (hi.rootbLive r Er hr hrb) hu hs with h | ⟨r', Er', u', hr'd, hr', hrb', hu', hs'⟩
  · exact h
  · exact ih r' (hi.rootbLt r Er hr hrb r' hr'd) hr' hrb' hu' hs'

/-- **A3.5's third cut: a live borrow of a library handle has an owner of it in
    the store.**  A borrow depends on its owner, and a move or a drop of the
    owner kills it, so while it is live its cell share lands, through its
    dependencies, in an owned slot's tree (`CellLanded`, the way `HrefAt`
    lands a lent `Vec`): the owner's, or the owner a borrowed parameter's
    argument is (frozen for the call).  So the crossing check counts owners
    only: a slot left behind that holds no owner holds no live borrow. -/
theorem MInv.cell_owned {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {v : Var} {E : Entry} {o : Bool} {w : Val}
    {k : Nat} (hv : Γ v = some E) (hl : E.live = true) (hsl : m.st v = some ⟨o, some w⟩)
    (hs : Sub (.cell k) w) : OwnedCell m k := by
  cases o with
  | true => exact ⟨v, w, hsl, hs⟩
  | false =>
    rcases hi.cell_step hv hl hsl hs with h | ⟨r, Er, u, _, hr, hrb, hu, hs'⟩
    · exact h
    · exact hi.rootb_cell r hr hrb hu hs'

theorem MInv.nodeAt_pkgs {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {c : Nat} {n : Val} (h : NodeAt m c n) :
    PkgsOK n := by
  rcases h with ⟨x, T, hx, hs, _⟩ | ⟨k, bl, hk, hs, _⟩
  · exact (hi.pkgs x _ T hx rfl).sub hs
  · exact hi.pay_pkgs hk hs

theorem MInv.dataAt_pkgs {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {d : Nat} {n : Val} (h : DataAt m d n) :
    PkgsOK n := by
  rcases h with ⟨x, T, hx, hs, _⟩ | ⟨k, bl, hk, hs, _⟩
  · exact (hi.pkgs x _ T hx rfl).sub hs
  · exact hi.pay_pkgs hk hs

theorem MInv.vecOf_pkgs {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {t : Ty} {c d : Nat}
    {es : List Val} (h : VecOf m y t c d es) : PkgsOK (.node t c d es) := by
  rcases h.2.2 with h | ⟨_, h⟩
  · exact hi.pkgs y _ _ h rfl
  · exact hi.nodeAt_pkgs h

theorem elemE_held_sub (y : Var) (E : Entry) (t : Ty) : (elemE y E t).held ⊆ E.held := by
  cases t <;> simp [elemE, intE]

theorem elemE_held (y : Var) (E : Entry) {t : Ty} (ht : t ≠ .int) : (elemE y E t).held = E.held := by
  cases t <;> simp_all [elemE]

/-- A value whose type holds no views captures nothing by name, lent or not. -/
theorem NamesIn.noView {t : Ty} {e : Val} (hw : WFv t e) (ht : t.holdsView = false) (H : List Dep) :
    NamesIn (A2.lendOf e) H := by
  intro x hx
  have := names_lendOf e x hx
  rw [hw.names_nil ht] at this; cases this

/-- AGORA-1408: a value of a type that holds no closure that captures by
    name holds nothing by name. -/
theorem NamesIn.noFn {t : Ty} {e : Val} (hw : WFv t e) (ht : t.hasFn = false) (H : List Dep) :
    NamesIn (A2.lendOf e) H := by
  intro x hx
  have := names_lendOf e x hx
  rw [hw.names_nil_fn ht] at this; cases this

theorem intE_out {m : Mem} {Γ : Ctx} (n : Nat) : RhsOut m Γ intE (.int n) false where
  shares _ := SharesOK.of_noArc rfl
  own := rfl
  mode := Or.inr rfl
  live := rfl
  tyok := rfl
  wf h := absurd rfl h
  valOwn h := by simp [intE] at h
  valBor _ := .int
  names h := by
    rcases h with h | h
    · exact absurd rfl h
    · cases h
  held := NamesIn.nil _ rfl
  pkgs := PkgsOK.leaf (fun _ h => by cases h) (fun _ _ _ _ _ h => by cases h)
  pkgFree _ hn := absurd hn PkgNames.none_int

theorem wf_held {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) (hnint : E.ty ≠ .int) : ∀ r ∈ roots E.held,
    ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
  intro r hr
  refine hi.wf y E hy hl (Or.inl hnint) r ?_
  simp only [roots, Entry.vdeps, List.map_append, List.mem_append] at hr ⊢
  exact Or.inr hr

theorem wf_path {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) (hnint : E.ty ≠ .int) (hm : E.mode.ownSlot = false) : ∀ r ∈ roots E.path,
    ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
  intro r hr
  refine hi.wf y E hy hl (Or.inl hnint) r ?_
  simp only [roots, Entry.vdeps, hm, Bool.false_eq_true, ↓reduceIte, List.map_append,
    List.mem_append] at hr ⊢
  exact Or.inl hr

theorem wf_derive {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) (hnint : E.ty ≠ .int) (k : Kind) : ∀ r ∈ roots (derive y E k),
    ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
  intro r hr
  rcases roots_derive hr with ⟨h, rfl⟩ | ⟨hm, hrp⟩
  · exact ⟨E, hy, h⟩
  · exact wf_path hi hy hl hnint hm r hrp

theorem wf_append {Γ : Ctx} {a b : List Dep}
    (ha : ∀ r ∈ roots a, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true)
    (hb : ∀ r ∈ roots b, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) :
    ∀ r ∈ roots (a ++ b), ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
  intro r hr
  simp only [roots, List.map_append, List.mem_append] at hr
  rcases hr with hr | hr
  · exact ha r hr
  · exact hb r hr

theorem slot_val_eq {m : Mem} {y : Var} {o : Bool} {v w : Val}
    (h1 : m.st y = some ⟨o, some v⟩) (h2 : m.st y = some ⟨o, some w⟩) : v = w := by
  rw [h1] at h2; cases h2; rfl

theorem out_copyBor {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} {v : Val}
    (hy : Γ y = some E) (hl : E.live = true) (hm : E.mode = .bor)
    (hv : m.st y = some ⟨false, some v⟩) : RhsOut m Γ E v false where
  shares h := by rw [hm] at h; cases h
  own := by rw [hm]; rfl
  mode := Or.inr hm
  live := hl
  tyok := hi.tyok hy
  wf hn := hi.wf y E hy hl (Or.inl hn)
  valOwn h := by rw [hm] at h; cases h
  valBor _ := by
    obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [hm]; rfl) (by rw [hm]; decide)
    rw [slot_val_eq hv hw]; exact hok
  names hn := hi.names y E hy hl hn
  held := hi.held y E _ v hy hl hv rfl
  pkgs := hi.pkgs y _ v hv rfl
  pkgFree i hn := hi.pkgFree y E _ _ hy (Or.inl hl) hv i hn

/-! AGORA-1644: a literal of lent parts (`RhsT.lent`). -/

theorem ValOK.lends {m : Mem} {E : Entry} {v : Val} (h : ValOK m E.ty v E.path E.held) :
    ValOK m E.ty v (E.lends E.path) (E.lends E.held) := by
  by_cases ht : E.ty = .int
  · rw [ht] at h ⊢; obtain ⟨n, rfl⟩ := valOK_int.mp h; exact .int
  · rw [Entry.lends_eq ht, Entry.lends_eq ht]; exact h

theorem Shape.bare {k : Shape} {v w x : Val} (h : Bare x (k.val v w))
    (h1 : ∀ a b, x ≠ .pair a b) (h2 : ∀ a, x ≠ .inl a) (h3 : ∀ a, x ≠ .inr a) :
    Bare x v ∨ (k = .pair ∧ Bare x w) := by
  cases k with
  | roll σ => exact Or.inl h
  | pair =>
    cases h
    · exact absurd rfl (h1 _ _)
    · exact Or.inl ‹_›
    · exact Or.inr ⟨rfl, ‹_›⟩
  | inl b =>
    cases h
    · exact absurd rfl (h2 _)
    · exact Or.inl ‹_›
  | inr a =>
    cases h
    · exact absurd rfl (h3 _)
    · exact Or.inl ‹_›

theorem out_lent {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {k : Shape} {y z : Var} {Ey Ez : Entry} {v w : Val}
    (hy : Γ y = some Ey) (hly : Ey.live = true) (hmy : Ey.mode = .bor)
    (hz : Γ z = some Ez) (hlz : Ez.live = true) (hmz : Ez.mode = .bor)
    (hfl : Ey.ty.sliceFlat = true ∧ Ez.ty.sliceFlat = true) (hk : k.okB Ey.ty = true)
    (hv : m.st y = some ⟨false, some v⟩) (hw : m.st z = some ⟨false, some w⟩) :
    RhsOut m Γ (lentE k Ey Ez) (k.val v w) false := by
  have oy := out_copyBor hi hy hly hmy hv
  have oz := out_copyBor hi hz hlz hmz hw
  have vy := (oy.valBor hmy).lends
  have vz := (oz.valBor hmz).lends
  -- a part with something in it that no number is, is of no number's type
  have ny : ∀ x, Sub x v → (∀ n, x ≠ .int n) → Ey.ty ≠ .int := by
    intro x hx hn ht
    have h := oy.valBor hmy; rw [ht] at h; obtain ⟨n, rfl⟩ := valOK_int.mp h
    cases hx; exact hn _ rfl
  have nz : ∀ x, Sub x w → (∀ n, x ≠ .int n) → Ez.ty ≠ .int := by
    intro x hx hn ht
    have h := oz.valBor hmz; rw [ht] at h; obtain ⟨n, rfl⟩ := valOK_int.mp h
    cases hx; exact hn _ rfl
  constructor
  case own => rfl
  case mode => exact Or.inr rfl
  case live => rfl
  case valOwn => intro h; cases h
  case shares => intro h; cases h
  case tyok => cases k <;> simp_all [lentE, Ty.ok, oy.tyok, oz.tyok]
  case wf =>
    intro _ r hr
    obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
    rcases mem_lentE_vdeps hmy hmz hd with ⟨hn, h⟩ | ⟨hn, h⟩
    · exact oy.wf hn _ (List.mem_map_of_mem h)
    · exact oz.wf hn _ (List.mem_map_of_mem h)
  case valBor =>
    intro _
    have sy : ∀ Z X : List Dep, Ey.lends Ey.path ⊆ (Ey.lends Ey.path ++ Z) ++ X :=
      fun _ X d h => List.mem_append_left _ (List.mem_append_left _ h)
    have sz : ∀ X : List Dep, Ez.lends Ez.path ⊆ (Ey.lends Ey.path ++ Ez.lends Ez.path) ++ X :=
      fun X d h => List.mem_append_left _ (List.mem_append_right _ h)
    have hyl : ∀ Z : List Dep, Ey.lends Ey.held ⊆ Ey.lends Ey.held ++ Z := fun _ => List.subset_append_left _ _
    have hzl : Ez.lends Ez.held ⊆ Ey.lends Ey.held ++ Ez.lends Ez.held := List.subset_append_right _ _
    cases k with
    | pair => exact .pair (vy.mono (sy _ _) (hyl _)) (vz.mono (sz _) hzl)
    | roll σ =>
      simp only [Shape.okB, Bool.and_eq_true, decide_eq_true_eq] at hk
      have := vy.mono (List.subset_append_left _ []) (hyl [])
      rw [← hk.2] at this; exact valOK_undtor.mp this
    | inl b => exact .inl (vy.mono (sy _ _) (hyl _))
    | inr a => exact .inr (vy.mono (sy _ _) (hyl _))
  case names =>
    intro _ d hd b t hdk
    rcases mem_lentE_vdeps hmy hmz hd with ⟨hn, h⟩ | ⟨hn, h⟩
    · exact oy.names (Or.inl hn) d h b t hdk
    · exact oz.names (Or.inl hn) d h b t hdk
  case held =>
    have hly' : NamesIn v (Ey.lends Ey.held) := by
      intro c hc
      by_cases ht : Ey.ty = .int
      · have h := oy.valBor hmy; rw [ht] at h; obtain ⟨n, rfl⟩ := valOK_int.mp h
        simp [Val.names] at hc
      · rw [Entry.lends_eq ht]; exact oy.held c hc
    have hlz' : NamesIn w (Ez.lends Ez.held) := by
      intro c hc
      by_cases ht : Ez.ty = .int
      · have h := oz.valBor hmz; rw [ht] at h; obtain ⟨n, rfl⟩ := valOK_int.mp h
        simp [Val.names] at hc
      · rw [Entry.lends_eq ht]; exact oz.held c hc
    intro c hc
    cases k with
    | pair =>
      rcases List.mem_append.mp (by simpa [Val.names] using hc : c ∈ v.names ++ w.names) with h | h
      · exact List.mem_append_left _ (hly' c h)
      · exact List.mem_append_right _ (hlz' c h)
    | roll σ => exact List.mem_append_left _ (hly' c hc)
    | inl b => exact List.mem_append_left _ (hly' c (by simpa [Val.names] using hc))
    | inr a => exact List.mem_append_left _ (hly' c (by simpa [Val.names] using hc))
  case pkgs =>
    intro fs te ms e cs hs
    cases k with
    | roll σ => exact oy.pkgs _ _ _ _ _ hs
    | pair =>
      cases hs
      · exact oy.pkgs _ _ _ _ _ ‹_›
      · exact oz.pkgs _ _ _ _ _ ‹_›
    | inl b => cases hs; exact oy.pkgs _ _ _ _ _ ‹_›
    | inr a => cases hs; exact oy.pkgs _ _ _ _ _ ‹_›
  case pkgFree =>
    intro i hn
    -- an address the literal names is named by a part of it that is no number,
    -- and is reached there through no more than through the literal
    have cy : ∀ {D : List Dep}, Ey.ty ≠ .int → (Ey.lends D) = D := Entry.lends_eq
    have cz : ∀ {D : List Dep}, Ez.ty ≠ .int → (Ez.lends D) = D := Entry.lends_eq
    have clean : ∀ {A B C D : List Dep}, CleanDeps Γ ((A ++ B) ++ (C ++ D)) → CleanDeps Γ (A ++ C) ∧ CleanDeps Γ (B ++ D) := by
      intro A B C D h
      exact ⟨h.sub (List.append_subset.mpr ⟨fun _ h => List.mem_append_left _ (List.mem_append_left _ h),
          fun _ h => List.mem_append_right _ (List.mem_append_left _ h)⟩),
        h.sub (List.append_subset.mpr ⟨fun _ h => List.mem_append_left _ (List.mem_append_right _ h),
          fun _ h => List.mem_append_right _ (List.mem_append_right _ h)⟩)⟩
    have noView : ∀ i o l, k.val v w ≠ .view i o l := by
      intro i o l
      cases k with
      | roll σ =>
        -- (what a recursive type unfolds to is a struct or an enum)
        intro he
        simp only [Shape.okB, Bool.and_eq_true, decide_eq_true_eq] at hk
        have hok := oy.valBor hmy
        rw [← hk.2, show v = .view i o l from he] at hok
        cases σ with
        | mus a b => simp only [Ty.undtor] at hok; cases hok
        | mup a b => simp only [Ty.undtor] at hok; cases hok
        | _ => simp [Ty.isMu] at hk
      | _ => simp
    rcases hn with ⟨_, hc, h⟩ | ⟨_, hc, o, l, h⟩ | ⟨_, hc, c, r, T, t, d, es, h, hr, hs, hvw⟩ | ⟨h, _⟩
    · rcases h with ⟨c, h0, rfl⟩ | ⟨o, l, h⟩
      · rcases Shape.bare h0 (by simp) (by simp) (by simp) with hb | ⟨rfl, hb⟩
        · have ht := ny _ hb.sub (by simp)
          exact oy.pkgFree _ (Or.inl ⟨Or.inl hmy, by have := hc.left; rwa [cy ht] at this, Or.inl ⟨_, hb, rfl⟩⟩)
        · have ht := nz _ hb.sub (by simp)
          exact oz.pkgFree _ (Or.inl ⟨Or.inl hmz, by have := hc.right; simp only [Shape.snd] at this; rwa [cz ht] at this, Or.inl ⟨_, hb, rfl⟩⟩)
      · exact absurd h (noView _ _ _)
    · rcases Shape.bare h (by simp) (by simp) (by simp) with hb | ⟨rfl, hb⟩
      · have ht := ny _ hb.sub (by simp)
        exact oy.pkgFree _ (Or.inr (Or.inl ⟨Or.inl hmy, by have := (clean hc).1; rwa [cy ht, cy ht] at this, o, l, hb⟩))
      · have ht := nz _ hb.sub (by simp)
        exact oz.pkgFree _ (Or.inr (Or.inl ⟨Or.inl hmz, by have := (clean hc).2; simp only [Shape.snd] at this; rwa [cz ht, cz ht] at this, o, l, hb⟩))
    · rcases h with h | ⟨o', l', h⟩
      · rcases Shape.bare h (by simp) (by simp) (by simp) with hb | ⟨rfl, hb⟩
        · have ht := ny _ hb.sub (by simp)
          exact oy.pkgFree _ (Or.inr (Or.inr (Or.inl ⟨Or.inl hmy, by have := hc.left; rwa [cy ht] at this,
            c, r, T, t, d, es, Or.inl hb, hr, hs, hvw⟩)))
        · have ht := nz _ hb.sub (by simp)
          exact oz.pkgFree _ (Or.inr (Or.inr (Or.inl ⟨Or.inl hmz, by have := hc.right; simp only [Shape.snd] at this; rwa [cz ht] at this,
            c, r, T, t, d, es, Or.inl hb, hr, hs, hvw⟩)))
      · exact absurd h (noView _ _ _)
    · cases h

/-- A borrow of a whole binding `y` (`var` of a borrowed parameter, or
    `borrow`): its handle, or its view if it is a slice. -/
theorem out_borrowWhole {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} {v : Val}
    (hy : Γ y = some E) (hl : E.live = true) (_hnown : E.mode.ownSlot = false ∨ ∃ t, E.ty = .vec t)
    (hv : m.st y = some ⟨false, some v⟩ ∨
      ∃ t c d es, m.st y = some ⟨true, some (.node t c d es)⟩ ∧ v = .href c)
    (hroot : E.mode = .rootb ∨ (E.mode = .own ∧ ∃ t, E.ty = .vec t)) :
    RhsOut m Γ ⟨E.ty, .bor, true, derive y E .self, E.held, false, false, false, false⟩ v false where
  shares h := nomatch h
  own := rfl
  mode := Or.inr rfl
  live := rfl
  tyok := hi.tyok (E := E) hy
  wf hn := by
    rw [bor_vdeps _ rfl]
    exact wf_append (wf_derive hi hy hl hn _) (wf_held (E := E) hi hy hl hn)
  valOwn h := by cases h
  valBor _ := by
    have hisroot : E.mode.isRoot = true := by
      rcases hroot with h | ⟨h, _⟩ <;> rw [h] <;> rfl
    have hnd : E.mode ≠ .dyn := by rcases hroot with h | ⟨h, _⟩ <;> rw [h] <;> simp
    show ValOK m E.ty v (derive y E .self) E.held
    cases hty : E.ty with
    | int =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]; rw [hty] at hok; obtain ⟨n, rfl⟩ := valOK_int.mp hok; exact .int
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | vec t =>
      obtain ⟨c, d, es, hvec, hw, hvs, hroot', _, hns, hshv⟩ := hi.vec_node hy hl hty
      have hvc : v = .href c := by
        obtain ⟨_, _, hvec⟩ := hvec
        rcases hv with hv | ⟨_, _, _, _, hv, rfl⟩ <;> rcases hvec with h | ⟨h, _⟩ <;>
          rw [hv] at h <;> cases h <;> rfl
      refine valOK_vec.mpr ⟨c, hvc, ?_⟩
      exact derive_hrefAt (hroot' ·) (fun h => by rw [h] at hisroot; cases hisroot)
        (by rw [hty]; rfl) (Or.inl ⟨rfl, rfl⟩) hw hvs hns hshv
    | slice t =>
      obtain ⟨d, o, l, c, es, hs, hda, _, hlen, hw, hstat, hev⟩ := hi.slice_node hy hl hty
      have hvv : v = .view d o l := by
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩ <;> rw [hv] at hs <;> cases hs; rfl
      refine valOK_slice.mpr ⟨d, o, l, hvv, ?_⟩
      -- AGORA-980: a static literal's view stays one
      rcases hstat with hsv | ⟨hroot', _⟩
      · exact .inr hsv
      have hder : derive y E .self = derive y E .view := by
        rw [derive_root hisroot hnd, derive_root hisroot hnd, hty]; rfl
      rw [hder]
      have hva := derive_viewAt (hroot' ·) (fun h => by rw [h] at hisroot; cases hisroot)
        (by decide) (by rw [hty]; rfl) (Or.inr (Or.inl ⟨rfl, rfl⟩)) hlen hw
      -- (AGORA-1408: the elements' views, of the node the slice views)
      refine .inl ⟨hva, fun hvw => ?_⟩
      obtain ⟨dep, hd, c', es', _, hla, _⟩ := hva
      have heq := dataAt_unique hi.heap (hla.inMem.dataAt rfl) hda
      cases heq
      exact ⟨dep, hd, c, es, hla, hw, hev hvw⟩
    | prod a b =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]
          have hd : derive y E .self = [⟨y, .view⟩] := by simp [derive, hisroot, hty, rootKind]
          rw [hd, ← hty]; exact valOK_via hw hok (Top.refl _) (by simp)
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | sum a b =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]
          have hd : derive y E .self = [⟨y, .view⟩] := by simp [derive, hisroot, hty, rootKind]
          rw [hd, ← hty]; exact valOK_via hw hok (Top.refl _) (by simp)
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | fn ms =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]
          have hd : derive y E .self = [⟨y, .view⟩] := by simp [derive, hisroot, hty, rootKind]
          rw [hd, ← hty]; exact valOK_via hw hok (Top.refl _) (by simp)
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | arc a =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]
          rw [hty] at hok
          cases hok with
          | arc h1 h2 h3 _ =>
            have hd : derive y E .self = [⟨y, .self⟩] := by simp [derive, hisroot, hty, rootKind]
            rw [hd]
            exact .arc h1 h2 h3 ⟨_, List.mem_singleton_self _,
              Or.inl ⟨_, Or.inr (Or.inr (Or.inr (Or.inl ⟨_, _, some _, hw, Top.refl _, rfl⟩))), Or.inl ⟨rfl, rfl⟩⟩⟩
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | rguard a =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]
          rw [hty] at hok
          cases hok with
          | rguard h1 h2 h3 _ =>
            have hd : derive y E .self = [⟨y, .self⟩] := by simp [derive, hisroot, hty, rootKind]
            rw [hd]
            exact .rguard h1 h2 h3 ⟨_, List.mem_singleton_self _,
              Or.inl ⟨_, Or.inr (Or.inr (Or.inr (Or.inl ⟨_, _, some _, hw, Top.refl _, rfl⟩))), Or.inl ⟨rfl, rfl⟩⟩⟩
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | lk a =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]; rw [hty] at hok
          cases hok with
          | lk h1 _ =>
            have hd : derive y E .self = [⟨y, .self⟩] := by simp [derive, hisroot, hty, rootKind]
            rw [hd]
            exact .lk h1 ⟨_, List.mem_singleton_self _,
              Or.inl ⟨_, Or.inr (Or.inr (Or.inr (Or.inl ⟨_, _, none, hw, Top.refl _, rfl⟩))), Or.inl ⟨rfl, rfl⟩⟩⟩
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | cell a =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]; rw [hty] at hok
          cases hok with
          | cell h1 _ =>
            have hd : derive y E .self = [⟨y, .self⟩] := by simp [derive, hisroot, hty, rootKind]
            rw [hd]
            exact .cell h1 ⟨_, List.mem_singleton_self _, _,
              Or.inr (Or.inr (Or.inr (Or.inr ⟨_, _, hw, Top.refl _, rfl⟩))), Or.inl ⟨rfl, rfl⟩⟩
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | dtor f a =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]
          have hd : derive y E .self = [⟨y, .view⟩] := by simp [derive, hisroot, hty, rootKind]
          rw [hd, ← hty]; exact valOK_via hw hok (Top.refl _) (by simp)
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | mus _ _ =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]
          have hd : derive y E .self = [⟨y, .view⟩] := by simp [derive, hisroot, hty, rootKind]
          rw [hd, ← hty]; exact valOK_via hw hok (Top.refl _) (by simp)
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | mup _ _ =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]
          have hd : derive y E .self = [⟨y, .view⟩] := by simp [derive, hisroot, hty, rootKind]
          rw [hd, ← hty]; exact valOK_via hw hok (Top.refl _) (by simp)
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
    | rv =>
      rcases hroot with h | ⟨_, t, ht⟩
      · obtain ⟨w, hw, hok⟩ := hi.bor_val hy hl (by rw [h]; rfl) (by rw [h]; decide)
        rcases hv with hv | ⟨_, _, _, _, hv, _⟩
        · rw [slot_val_eq hv hw]
          have hd : derive y E .self = [⟨y, .view⟩] := by simp [derive, hisroot, hty, rootKind]
          rw [hd, ← hty]; exact valOK_via hw hok (Top.refl _) (by simp)
        · rw [hv] at hw; cases hw
      · rw [ht] at hty; cases hty
  names hn := by
    have h := hi.names y E hy hl (hn.imp id fun h => by cases h)
    show DepsNamed Γ (derive y E .self ++ E.held); exact (derive_named h rfl).append h.held
  held := by
    rcases hv with hv | ⟨_, _, _, _, _, rfl⟩
    · exact hi.held y E _ v hy hl hv rfl
    · exact NamesIn.nil _ rfl
  pkgs := by
    rcases hv with hv | ⟨_, _, _, _, _, rfl⟩
    · exact hi.pkgs y _ v hv rfl
    · exact PkgsOK.leaf (fun _ h => by cases h) (fun _ _ _ _ _ h => by cases h)
  pkgFree i hn := by
    rcases hroot with hrb | ⟨hown, t, hty⟩
    · obtain ⟨w, hw, _⟩ := hi.bor_val hy hl (by rw [hrb]; rfl) (by rw [hrb]; decide)
      rcases hv with hv | ⟨_, _, _, _, hv, _⟩
      · have hcy : CleanDeps Γ (derive y E .self) → CleanDeps Γ E.path := fun h =>
          ((derive_clean rfl h).1 (by rw [hrb]; rfl)).rootb_inv hy hrb
        refine hi.pkgFree y E _ _ hy (Or.inl hl) hv i ?_
        rcases hn with ⟨_, hc, hv'⟩ | ⟨_, hc, hv'⟩ | ⟨_, hc, hv'⟩ | ⟨h, _⟩
        · exact Or.inl ⟨Or.inr hrb, hcy hc, hv'⟩
        · exact Or.inr (Or.inl ⟨Or.inr hrb, (hcy hc.left).append hc.right, hv'⟩)
        · exact Or.inr (Or.inr (Or.inl ⟨Or.inr hrb, hc, hv'⟩))
        · cases h
      · rw [hv] at hw; cases hw
    · obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [hown]; rfl)
      rcases hv with hv | ⟨t', c', d', es', hv, rfl⟩
      · rw [hv] at hT; cases hT
      · rcases hn with ⟨_, _, ⟨c, hb, hic⟩ | ⟨o, l, h⟩⟩ | ⟨_, _, o, l, hb⟩ |
          ⟨_, hc, c, r, T1, t1, d1, es1, hb | ⟨_, _, hb⟩, hT1, hs1, o, l, hvn⟩ | ⟨h, _⟩
        · have h2 := hb.href_eq
          subst hic; subst h2
          exact (PkgFreeAt.top hi.heap hv (i := i) (by simp [Val.ids])).toId hi.heap
            (Or.inl ⟨y, _, hv, Sub.refl _⟩) (by simp [Val.head])
        · cases h
        · cases hb
        · have h2 := hb.href_eq
          subst h2
          obtain ⟨_, heq⟩ := owned_unique hi.heap hT1 hv hs1 (Sub.refl _) (i := c) (by simp [Val.head])
            (by simp [Val.head])
          rw [heq] at hvn
          exact hi.pkgFree y E true _ hy (Or.inl hl) hv i (Or.inr (Or.inr (Or.inr ⟨by rw [hown]; rfl, hc, o, l, hvn⟩)))
        · cases hb
        · cases h

/-- A value stored in memory, lent out: every node at its top (the ones
    lending hands out) is reached through `P`, every view it stores is valid
    through `H`. (A3.1: so is every share at its top.) -/
theorem lend_valOK' {m : Mem} {H : List Dep} {τ : Ty} {e : Val} (hw : WFv τ e) (hpk : PkgsOK e) :
    ∀ {P : List Dep},
    (∀ t c d es, Top (.node t c d es) e →
      ∃ dep ∈ P, Landed m dep (.node t c d es)) →
    (∀ k q, Top (Val.share k q) e → ∃ dep ∈ P, ArcLanded m dep (Val.share k q)) →
    (∀ k, Top (.cell k) e → ∃ dep ∈ P, CellLanded m dep k) →
    ViewsOK m τ e H → NamesIn e H → SharesOK m τ e → (∀ s, τ = .slice s → ViewsOK m τ e P) →
    (∀ s d o l, ViewIn τ e s (.view d o l) → ElemViews m P d s H) →
    ValOK m τ (lendOf e) P H := by
  revert hpk
  -- what is reached through `P` is reached through `P ++ X`
  have up : ∀ {P X : List Dep} {n : Val}, (∃ dep ∈ P, Landed m dep n) → ∃ dep ∈ P ++ X, Landed m dep n :=
    fun ⟨dep, hd, rest⟩ => ⟨dep, List.mem_append_left _ hd, rest⟩
  have upa : ∀ {P X : List Dep} {n : Val}, (∃ dep ∈ P, ArcLanded m dep n) →
      ∃ dep ∈ P ++ X, ArcLanded m dep n :=
    fun ⟨dep, hd, rest⟩ => ⟨dep, List.mem_append_left _ hd, rest⟩
  have upc : ∀ {P X : List Dep} {k : Nat}, (∃ dep ∈ P, CellLanded m dep k) →
      ∃ dep ∈ P ++ X, CellLanded m dep k :=
    fun ⟨dep, hd, rest⟩ => ⟨dep, List.mem_append_left _ hd, rest⟩
  induction hw generalizing H with
  | int => intro _ P _ _ _ _ _ _ _ _; exact .int
  | arc hwp hvf _ => intro _ P _ ha _ _ _ hsh _ _; exact .arc hsh.here hwp hvf (ha _ (some _) (Top.refl _))
  | rguard hwp hvf _ => intro _ P _ ha _ _ _ hsh _ _; exact .rguard hsh.guard hwp hvf (ha _ (some _) (Top.refl _))
  | lk => intro _ P _ ha _ _ _ hsh _ _; exact .lk hsh.lk (ha _ none (Top.refl _))
  | cell => intro _ P _ _ hc _ _ hsh _ _; exact .cell hsh.cell (hc _ (Top.refl _))
  | @view t d o l =>
    intro _ P _ _ _ _ _ _ hs hev
    obtain ⟨d', o', l', hv, hvo⟩ := hs t rfl t _ ViewIn.here
    cases hv
    exact ValOK.of_viewOr (hvo.imp_left fun h => ⟨h, hev t d o l ViewIn.here⟩)
  | @node t c d es hes =>
    intro _ P hn _ _ hv hnm hsh _ _
    obtain ⟨dep, hd, hla⟩ := hn t c d es (Top.refl _)
    exact .href ⟨dep, hd, d, es, hla, WFv.node hes, hv, hnm, hsh⟩
  | @pair a b v w _ _ ihv ihw =>
    intro hpk P hn ha hc hvs hnm hsh _ hev
    refine .pair (ihv (hpk.sub (Sub.fst (Sub.refl _))) (fun t c d es hs => up (hn t c d es (Top.fst hs)))
      (fun k q hs => upa (ha k q (Top.fst hs))) (fun k hs => upc (hc k (Top.fst hs))) (fun s x hin => hvs s x
      (ViewIn.fst hin)) ((hnm.sub fun x hx => by simp only [Val.names]; exact List.mem_append_left _ hx)) hsh.fst (fun s hs => ?_)
      (fun s d o l hin => (hev s d o l (ViewIn.fst hin)).mono (List.subset_append_left _ _) (List.Subset.refl _)))
      (ihw (hpk.sub (Sub.snd (Sub.refl _))) (fun t c d es hs => up (hn t c d es (Top.snd hs)))
      (fun k q hs => upa (ha k q (Top.snd hs))) (fun k hs => upc (hc k (Top.snd hs)))
      (fun s x hin => hvs s x (ViewIn.snd hin))
      ((hnm.sub fun x hx => by simp only [Val.names]; exact List.mem_append_right _ hx)) hsh.snd (fun s hs => ?_)
      (fun s d o l hin => (hev s d o l (ViewIn.snd hin)).mono (List.subset_append_left _ _) (List.Subset.refl _)))
    · subst hs; exact ViewsOK.mono (List.subset_append_right _ _) (fun s x hin => hvs s x (ViewIn.fst hin))
    · subst hs; exact ViewsOK.mono (List.subset_append_right _ _) (fun s x hin => hvs s x (ViewIn.snd hin))
  | @inl a b v _ ihv =>
    intro hpk P hn ha hc hvs hnm hsh _ hev
    exact .inl (ihv (hpk.sub (Sub.inl (Sub.refl _))) (fun t c d es hs => up (hn t c d es (Top.inl hs)))
      (fun k q hs => upa (ha k q (Top.inl hs))) (fun k hs => upc (hc k (Top.inl hs))) (fun s x hin => hvs s x (ViewIn.inl hin))
      ((hnm.sub fun x hx => by simp only [Val.names]; exact hx)) hsh.inl
      (fun s hs => by subst hs; exact ViewsOK.mono (List.subset_append_right _ _) (fun s x hin => hvs s x (ViewIn.inl hin)))
      (fun s d o l hin => (hev s d o l (ViewIn.inl hin)).mono (List.subset_append_left _ _) (List.Subset.refl _)))
  | @inr a b v _ ihv =>
    intro hpk P hn ha hc hvs hnm hsh _ hev
    exact .inr (ihv (hpk.sub (Sub.inr (Sub.refl _))) (fun t c d es hs => up (hn t c d es (Top.inr hs)))
      (fun k q hs => upa (ha k q (Top.inr hs))) (fun k hs => upc (hc k (Top.inr hs))) (fun s x hin => hvs s x (ViewIn.inr hin))
      ((hnm.sub fun x hx => by simp only [Val.names]; exact hx)) hsh.inr
      (fun s hs => by subst hs; exact ViewsOK.mono (List.subset_append_right _ _) (fun s x hin => hvs s x (ViewIn.inr hin)))
      (fun s d o l hin => (hev s d o l (ViewIn.inr hin)).mono (List.subset_append_left _ _) (List.Subset.refl _)))
  | @pkg fs te ms q v cs _ hq ihv =>
    intro hpk P hn ha hc hvs hnm hsh _ hev
    -- what the environment holds by name is no change of one of this
    -- package's own captures (one captured again inside is only read)
    have hdis := (hpk fs te ms v cs (Sub.refl _)).2.2.1
    have hrep := (hpk fs te ms v cs (Sub.refl _)).2.2.2
    have hvr : ViewsOK m te v (envDeps cs H) :=
      ViewsOK.mono (readers_sub_envDeps cs H) (ViewsOK.readers (hvs.pkg hq))
    -- AGORA-1408: a view the environment holds is the package's, its
    -- elements' views held through what the environment holds
    have hev' : ∀ s d o l, ViewIn te v s (.view d o l) →
        ElemViews m (P ++ envDeps cs H) d s (envDeps cs H) := by
      intro s d o l hin hs
      have he : ElemViews m P d s H := by
        cases q with
        | any => exact hev s d o l (ViewIn.pkg hin rfl)
        | lent => exact hev s d o l (ViewIn.pkg hin rfl)
        | send => have := hin.holdsView; rw [(hq.send rfl).1] at this; cases this
        | sync => have := hin.holdsView; rw [(hq.send rfl).1] at this; cases this
        | bare => have := hin.holdsView; rw [(hq.send rfl).1] at this; cases this
        | dropd => have := hin.holdsView; rw [(hq.1 rfl).1] at this; cases this
      obtain ⟨dep, hd, c, es, hla, hwn, hvn⟩ := he hs
      exact ⟨dep, List.mem_append_left _ hd, c, es, hla, hwn,
        ViewsOK.mono (readers_sub_envDeps cs H) (ViewsOK.readers hvn)⟩
    have hown : ∀ c' ∈ v.names, ownWriter cs (⟨c'.1, .name c'.2.1.bound c'.2.2⟩ : Dep) = false := by
      intro c' hc'
      simp only [ownWriter, Bool.and_eq_false_iff, bne_eq_false_iff_eq, Kind.bound]
      by_cases hin : c'.1 ∈ capRootsW cs
      · left
        simp only [capRootsW, List.mem_map, List.mem_filter, bne_iff_ne, ne_eq] at hin
        obtain ⟨c, ⟨hc, hcn⟩, hcc⟩ := hin
        rw [(hdis c hc c' hc' hcc).2]; rfl
      · right; simpa [List.contains_iff_mem] using ⟨hin, hrep c' hc'⟩
    exact .pkg (ihv (hpk.sub (Sub.pkg (Sub.refl _))) (fun t c d es hs => up (hn t c d es (Top.pkg hs)))
      (fun k q hs => upa (ha k q (Top.pkg hs))) (fun k hs => upc (hc k (Top.pkg hs))) hvr
      (fun c' hc' => mem_envDeps.mpr ⟨hnm c' (by simp only [Val.names]; exact List.mem_append_right _ hc'), hown c' hc'⟩)
      (hsh.pkg' hq) (fun s _ => ViewsOK.mono (List.subset_append_right _ _) hvr) hev') hq
  | @dtor f t v ho _ ih =>
    intro hpk P hn ha hc hvs hnm hsh _ hev
    exact .dtor (ih hpk hn ha hc (ViewsOK.dtor_iff.mp hvs) hnm (SharesOK.dtor_iff.mp hsh)
      (fun s h => by subst h; simp [Ty.isStruct] at ho) (fun s d o l hin => hev s d o l (ViewIn.dtor hin)))
  | mus _ ih =>
    intro hpk P hn ha hc hvs hnm hsh _ hev
    exact .mus (ih hpk hn ha hc (ViewsOK.undtor_iff.mpr hvs) hnm (SharesOK.undtor_iff.mpr hsh)
      (fun s h => by simp [Ty.undtor] at h) (fun s d o l hin => hev s d o l (ViewIn.mus hin)))
  | mup _ ih =>
    intro hpk P hn ha hc hvs hnm hsh _ hev
    exact .mup (ih hpk hn ha hc (ViewsOK.undtor_iff.mpr hvs) hnm (SharesOK.undtor_iff.mpr hsh)
      (fun s h => by simp [Ty.undtor] at h) (fun s d o l hin => hev s d o l (ViewIn.mup hin)))

theorem lend_valOK {m : Mem} {H : List Dep} {τ : Ty} {e : Val} (hw : WFv τ e) (hpk : PkgsOK e) {P : List Dep}
    (hn : ∀ n, Sub n e → ∃ dep ∈ P, Landed m dep n)
    (hpc : ∀ k, ¬ InPay m (.cell k))
    (hv : ViewsOK m τ e H) (hnm : NamesIn e H) (hsh : SharesOK m τ e)
    (hs : ∀ s, τ = .slice s → ViewsOK m τ e P)
    (hev : ∀ s d o l, ViewIn τ e s (.view d o l) → ElemViews m P d s H) :
    ValOK m τ (lendOf e) P H :=
  lend_valOK' hw hpk (fun _ _ _ _ ht => hn _ ht.sub)
    (fun _ _ ht => let ⟨d, hd, h⟩ := hn _ ht.sub; ⟨d, hd, h.arc⟩)
    (fun k ht => let ⟨d, hd, h⟩ := hn _ ht.sub; ⟨d, hd, CellLanded.of_landed h (hpc k)⟩) hv hnm hsh hs hev

/-- AGORA-1408: what a value of a flat type holds asks nothing of the
    elements its views see. -/
theorem ElemViews.of_flat {m : Mem} {τ : Ty} {e : Val} {P H : List Dep} (hw : WFv τ e) (hf : τ.viewsFlat = true) :
    ∀ s d o l, ViewIn τ e s (.view d o l) → ElemViews m P d s H :=
  fun _ _ _ _ hin => ElemViews.of_noView (hin.flat hw hf)

theorem lands_rootKind_self (t : Ty) (n : Val) : Lands (rootKind t .self) n n := by
  rcases rootKind_cases t .self with h | ⟨_, h⟩ <;> rw [h]
  · exact Or.inl ⟨rfl, rfl⟩
  · exact Or.inr (Or.inl ⟨rfl, rfl⟩)

/-- What a borrowed struct holds is already lent: lending it again changes
    nothing. -/
theorem ValOK.lend {m : Mem} {τ : Ty} {v : Val} {P H : List Dep} (h : ValOK m τ v P H) : lendOf v = v := by
  induction h with
  | int => rfl
  | arc => rfl
  | rguard => rfl
  | lk => rfl
  | cell => rfl
  | href => rfl
  | view => rfl
  | sview => rfl
  | pair _ _ ihx ihy => simp [lendOf, ihx, ihy]
  | inl _ ih => simp [lendOf, ih]
  | inr _ ih => simp [lendOf, ih]
  | pkg _ _ ih => simp [lendOf, ih]
  | dtor _ ih => exact ih
  | mus _ ih => mu_ih; exact ih
  | mup _ ih => mu_ih; exact ih

theorem elemE_mode (y : Var) (E : Entry) (t : Ty) : (elemE y E t).mode = .bor := by
  cases t <;> rfl

/-- AGORA-901: an element `Vec` lent out of `y` through clean roots only is
    a node no package holds: `y`'s node is one (`MInv.vecOf_free`), and the
    element is a part of it but a package's environment. -/
theorem elem_pkgFree {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} {t : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t)
    {t' : Ty} {c d n : Nat} {es : List Val} (hn : n < es.length) (hvec : VecOf m y t' c d es) :
    ∀ i, PkgNames m Γ (elemE y E t) (lendOf es[n]) i → PkgFreeId m i := by
  obtain ⟨c0, d0, es0, hvec0, hw, hvs0, _⟩ := hi.vec_node hy hl hty
  have hfl : t.viewsFlat = true := Ty.ok_vec_flat (by have h := hi.tyok hy; rw [hty] at h; exact h)
  have heq := VecOf.unique hi.heap hvec0 hvec
  cases heq
  have hmem : es[n] ∈ es := List.getElem_mem hn
  have hwe : WFv t es[n] := hw.elem rfl hmem
  generalize es[n] = e at hmem hwe ⊢
  have hce : Child e (.node t c d es) := Child.elem hmem
  have hviews := hi.vecOf_views hy hl hvec
  have hf : CleanDeps Γ (elemE y E t).path → (∃ c', Bare (.href c') (lendOf e)) → PkgFreeAt m e := by
    rintro hcl ⟨c', hb⟩
    have hpath : (elemE y E t).path = derive y E .inner := by
      cases t with
      | int => cases hwe; simp [lendOf] at hb; cases hb
      | slice s => cases hwe; simp [lendOf] at hb; cases hb
      | _ => rfl
    rw [hpath] at hcl
    obtain ⟨hf, hhome⟩ := hi.vecOf_free hy hl hvec rfl hcl
    exact hf.child' hi.heap hhome (fun _ _ _ _ _ h => by cases h) hce
      (bare_lend_ids _ (fun _ => hwe.noHref) hb)
  have hvw : CleanDeps Γ (elemE y E t).held → ∀ i o l, Sub (.view i o l) e → PkgFreeId m i := by
    intro hc i o l hv
    have hh : (elemE y E t).held = E.held := by
      cases t with
      | int => cases hwe; cases hv
      | _ => rfl
    rw [hh] at hc
    exact hviews hc i o l (hv.trans (hce.sub (Sub.refl _)))
  have hvtop : CleanDeps Γ (elemE y E t).path → ∀ i o l, e = .view i o l → PkgFreeId m i := by
    intro hcl i o l he
    subst he
    cases t with
    | slice s => exact hviews hcl i o l (hce.sub (Sub.refl _))
    | dtor f a => cases hwe with | dtor hst hw' => cases hw' <;> simp [Ty.isStruct] at hst
    | mus _ _ => cases hwe with | mus hw' => cases hw'
    | mup _ _ => cases hwe with | mup hw' => cases hw'
    | _ => cases hwe
  -- (AGORA-1408: an element slice's buffer holds no views, its elements
  -- being of a flat type)
  have hvnode : CleanDeps Γ (elemE y E t).held → ∀ d1 o' l', e = .view d1 o' l' → ∀ r T t1 c1 es1,
      m.st r = some ⟨true, some T⟩ → Sub (.node t1 c1 d1 es1) T → ∀ i o l, Sub (.view i o l) (.node t1 c1 d1 es1) →
      PkgFreeId m i := by
    intro _ d1 o' l' he r T t1 c1 es1 hT hsub i o l hv
    exfalso; subst he
    cases t with
    | slice s =>
      obtain ⟨d2, o2, l2, hvv, hvo⟩ := hvs0 s _ (ViewIn.child hmem ViewIn.here)
      cases hvv
      exact hi.viewNode_noView hvo (by simpa [Ty.viewsFlat] using hfl) hT hsub hv
    | dtor f a => cases hwe with | dtor hst hw' => cases hw' <;> simp [Ty.isStruct] at hst
    | mus _ _ => cases hwe with | mus hw' => cases hw'
    | mup _ _ => cases hwe with | mup hw' => cases hw'
    | _ => cases hwe
  exact fun i hni => lend_pkgNames hi.heap (home_child hce hvec.home) (fun _ => hwe.noHref)
    (elemE_mode ..) hf hvw hvtop hvnode hni

theorem out_at {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} {t : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t)
    {t' : Ty} {c d n : Nat} {es : List Val} (hn : n < es.length) (hvec : VecOf m y t' c d es) :
    RhsOut m Γ (elemE y E t) (lendOf es[n]) false where
  shares h := by rw [elemE_mode] at h; cases h
  own := by rw [elemE_mode]; rfl
  mode := Or.inr (elemE_mode ..)
  live := by cases t <;> rfl
  tyok := by
    have := hi.tyok hy; rw [hty] at this
    cases t with
    | int => rfl
    | vec s => exact Ty.ok_vec_elem this
    | slice s => exact Ty.ok_vec_elem this
    | prod a b => exact Ty.ok_vec_elem this
    | sum a b => exact Ty.ok_vec_elem this
    | fn ms => exact Ty.ok_vec_elem this
    | arc a => exact Ty.ok_vec_elem this
    | rguard a => exact Ty.ok_vec_elem this
    | lk a => exact Ty.ok_vec_elem this
    | cell a => exact Ty.ok_vec_elem this
    | dtor f a => exact Ty.ok_vec_elem this
    | mus _ _ => exact Ty.ok_vec_elem this
    | mup _ _ => exact Ty.ok_vec_elem this
    | rv => exact Ty.ok_vec_elem this
  wf hn' := by
    rw [bor_vdeps _ (elemE_mode ..)]
    have hnint : E.ty ≠ .int := by rw [hty]; simp
    cases t with
    | int => exact absurd rfl hn'
    | slice s => exact wf_append (wf_held (E := E) hi hy hl hnint) (wf_held (E := E) hi hy hl hnint)
    | vec s => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | prod a b => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | sum a b => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | fn ms => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | arc a => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | rguard a => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | lk a => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | cell a => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | dtor f a => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | mus _ _ => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | mup _ _ => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | rv => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
  valOwn h := by rw [elemE_mode] at h; cases h
  valBor _ := by
    obtain ⟨c0, d0, es0, hvec0, hw, hvs, hroot, hbor, hns, hshv⟩ := hi.vec_node hy hl hty
    have heq := VecOf.unique hi.heap hvec0 hvec
    cases heq
    have hmem : es[n] ∈ es := List.getElem_mem hn
    have hwe : WFv t es[n] := hw.elem rfl hmem
    have hpke : PkgsOK es[n] := (hi.vecOf_pkgs hvec0).elem hmem
    have hfl : t.viewsFlat = true := Ty.ok_vec_flat (by have h := hi.tyok hy; rw [hty] at h; exact h)
    generalize es[n] = e at hmem hwe hpke ⊢
    cases t with
    | int =>
      cases hwe with | int => exact .int
    | slice s =>
      cases hwe with
      | view =>
        obtain ⟨d', o', l', hv', hvo⟩ := hvs s _ (ViewIn.child hmem ViewIn.here)
        cases hv'
        exact ValOK.of_viewOr (hvo.imp_left fun h =>
          ⟨h, ElemViews.of_noView (by simpa [Ty.viewsFlat] using hfl)⟩)
    | vec s =>
      cases hwe with
      | node hes =>
        rename_i c1 d1 es1
        exact .href (derive_hrefAt (hroot ·) hbor (by rw [hty]; rfl)
          (Lands.elem hmem) (WFv.node hes) (hvs.elem hmem) (hns.sub (names_elem hmem)) (hshv.elem hmem))
    | prod a b =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay (hvs.elem hmem) (hns.sub (names_elem hmem))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hfl)
      have hbor' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node (.prod a b) c d es) := fun h => hbor (by
        cases hm : E.mode <;> simp_all [Mode.isRoot])
      exact derive_lands (hroot ·) hbor' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | sum a b =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay (hvs.elem hmem) (hns.sub (names_elem hmem))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hfl)
      have hbor' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node (.sum a b) c d es) := fun h => hbor (by
        cases hm : E.mode <;> simp_all [Mode.isRoot])
      exact derive_lands (hroot ·) hbor' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | fn ms q =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay (hvs.elem hmem) (hns.sub (names_elem hmem))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hfl)
      have hbor' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node (.fn ms q) c d es) := fun h => hbor (by
        cases hm : E.mode <;> simp_all [Mode.isRoot])
      exact derive_lands (hroot ·) hbor' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | arc a =>
      cases hwe with
      | arc hwp hvf =>
        have hbor' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node (.arc a) c d es) := fun h => hbor (by
          cases hm : E.mode <;> simp_all [Mode.isRoot])
        obtain ⟨d', hd', hla'⟩ := derive_lands (hroot ·) hbor' (Lands.elem hmem) (by rw [hty]; rfl)
        exact .arc (hshv.elem hmem).here hwp hvf ⟨d', hd', hla'.arc⟩
    | rguard a =>
      cases hwe with
      | rguard hwp hvf =>
        have hbor' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node (.rguard a) c d es) := fun h => hbor (by
          cases hm : E.mode <;> simp_all [Mode.isRoot])
        obtain ⟨d', hd', hla'⟩ := derive_lands (hroot ·) hbor' (Lands.elem hmem) (by rw [hty]; rfl)
        exact .rguard (hshv.elem hmem).guard hwp hvf ⟨d', hd', hla'.arc⟩
    | lk a =>
      cases hwe with
      | lk =>
        have hbor' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node (.lk a) c d es) := fun h => hbor (by
          cases hm : E.mode <;> simp_all [Mode.isRoot])
        obtain ⟨d', hd', hla'⟩ := derive_lands (hroot ·) hbor' (Lands.elem hmem) (by rw [hty]; rfl)
        exact .lk (hshv.elem hmem).lk ⟨d', hd', hla'.arc⟩
    | cell a =>
      cases hwe with
      | cell =>
        have hbor' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node (.cell a) c d es) := fun h => hbor (by
          cases hm : E.mode <;> simp_all [Mode.isRoot])
        obtain ⟨d', hd', hla'⟩ := derive_lands (hroot ·) hbor' (Lands.elem hmem) (by rw [hty]; rfl)
        exact .cell (hshv.elem hmem).cell ⟨d', hd', CellLanded.of_landed hla' (hi.noCellPay _)⟩
    | dtor f a =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay (hvs.elem hmem) (hns.sub (names_elem hmem))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hfl)
      have hbor' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node (.dtor f a) c d es) := fun h => hbor (by
        cases hm : E.mode <;> simp_all [Mode.isRoot])
      exact derive_lands (hroot ·) hbor' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | mus f a =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay (hvs.elem hmem) (hns.sub (names_elem hmem))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hfl)
      have hbor' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node (.mus f a) c d es) := fun h => hbor (by
        cases hm : E.mode <;> simp_all [Mode.isRoot])
      exact derive_lands (hroot ·) hbor' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | mup f a =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay (hvs.elem hmem) (hns.sub (names_elem hmem))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hfl)
      have hbor' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node (.mup f a) c d es) := fun h => hbor (by
        cases hm : E.mode <;> simp_all [Mode.isRoot])
      exact derive_lands (hroot ·) hbor' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | rv => cases hwe
  names hn := elemE_named (hi.names y E hy hl (Or.inl (by rw [hty]; simp))) t
  held := by
    obtain ⟨c0, d0, es0, hvec0, hw, _, _, _, hns, hshv⟩ := hi.vec_node hy hl hty
    have heq := VecOf.unique hi.heap hvec0 hvec
    cases heq
    have hmem : es[n] ∈ es := List.getElem_mem hn
    by_cases ht : t = .int
    · subst ht; exact NamesIn.noView (hw.elem rfl hmem) rfl _
    · rw [elemE_held _ _ ht]; exact (hns.sub (names_elem hmem)).lendOf
  pkgs := ((hi.vecOf_pkgs hvec).elem (List.getElem_mem hn)).lendOf
  pkgFree := elem_pkgFree hi hy hl hty hn hvec

/-- AGORA-1037: element `n` of an owned `Vec` of `Vec`s, lent as lying
    inside element `n` (`RhsT.atIdx`): `out_at`'s value, its dependency at
    `.innerAt n` (the element is `es[n]`, so it lands there, `BelowAt n`). -/
theorem out_atIdx {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} {s : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec (.vec s)) (hmo : E.mode = .own)
    {t' : Ty} {c d n : Nat} {es : List Val} (hn : n < es.length) (hvec : VecOf m y t' c d es) :
    RhsOut m Γ ⟨.vec s, .bor, true, [⟨y, .innerAt n⟩], E.held, false, false, false, false⟩ (lendOf es[n]) false := by
  have h0 := out_at hi hy hl hty hn hvec
  have hder : ∀ k, derive y E k = [⟨y, k⟩] := fun k => by
    simp [derive, hmo, Mode.isRoot, hty, rootKind]
  have hclean : ∀ k, k ≠ .share → CleanDeps Γ [⟨y, .innerAt n⟩] → CleanDeps Γ [⟨y, k⟩] := by
    intro k hk hc d hd
    simp only [memDeps, List.filter_cons, List.filter_nil] at hd
    split at hd
    · simp only [List.mem_singleton] at hd; subst hd
      obtain ⟨_, hcl⟩ := hc ⟨y, .innerAt n⟩ (by simp [memDeps, Kind.isName])
      exact ⟨Or.inl hk, hcl⟩
    · cases hd
  refine ⟨h0.own, h0.mode, h0.live, h0.tyok, ?_, (fun h => by cases h), ?_, ?_, h0.held, h0.pkgs,
    (fun h => by cases h), ?_⟩
  · -- what it depends on is rooted at the owner, as `out_at`'s
    intro hn' r hr
    apply h0.wf hn' r
    simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, roots, List.map_append,
      List.map_cons, List.map_nil, List.mem_append, List.mem_cons] at hr ⊢
    rw [show (elemE y E (.vec s)).path = derive y E .inner from rfl, hder]
    simpa [elemE] using hr
  · -- the element's handle lands inside element `n`
    intro _
    obtain ⟨c0, d0, es0, hvec0, hw, hvs, hroot, hbor, hns, hshv⟩ := hi.vec_node hy hl hty
    have heq := VecOf.unique hi.heap hvec0 hvec
    cases heq
    have hmem : es[n] ∈ es := List.getElem_mem hn
    have hget : es[n]? = some es[n] := List.getElem?_eq_getElem hn
    have hwe : WFv (.vec s) es[n] := hw.elem rfl hmem
    generalize es[n] = e at hmem hwe hget ⊢
    cases hwe with
    | node hes =>
      rename_i c1 d1 es1
      have hlands : Lands (.innerAt n) (.node s c1 d1 es1) (.node (.vec s) c d es) :=
        Or.inr (Or.inr (Or.inr (Or.inl ⟨n, rfl, _, _, _, _, _, rfl, hget, Sub.refl _⟩)))
      have := derive_hrefAt (k := .innerAt n) (hroot ·) hbor (by rw [hty]; rfl) hlands (WFv.node hes)
        (hvs.elem hmem) (hns.sub (names_elem hmem)) (hshv.elem hmem)
      rw [hder] at this
      exact .href this
  · -- by name, only what the owner holds
    intro _
    have hE := hi.names y E hy hl (Or.inl (by rw [hty]; simp))
    show DepsNamed Γ ([⟨y, .innerAt n⟩] ++ E.held)
    have hp : DepsNamed Γ [⟨y, .innerAt n⟩] := fun d hd b t hk => by
      simp only [List.mem_singleton] at hd; subst hd; cases hk
    exact hp.append hE.held
  · -- what it names is `out_at`'s: the path's roots are the same, and none a share
    intro i hni
    refine h0.pkgFree i (PkgNames.mapClean
      (E' := ⟨.vec s, .bor, true, [⟨y, .innerAt n⟩], E.held, false, false, false, false⟩)
      (fun h => h) (fun h => h) ?_ ?_ (fun h => h) hni)
    · intro hc; rw [show (elemE y E (.vec s)).path = derive y E .inner from rfl, hder]
      exact hclean .inner (by decide) hc
    · intro hc
      rw [show (elemE y E (.vec s)).path = derive y E .inner from rfl, hder]
      exact (hclean .inner (by decide) (hc.sub (List.subset_append_left _ _))).append
        (hc.sub (List.subset_append_right _ _))

theorem out_view {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} {t : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t) (hnf : t.hasFn = false)
    {t' : Ty} {c d : Nat} {es : List Val} (hvec : VecOf m y t' c d es) :
    RhsOut m Γ ⟨.slice t, .bor, true, derive y E .view, E.held, false, false, false, false⟩ (.view d 0 es.length) false where
  shares h := nomatch h
  own := rfl
  mode := Or.inr rfl
  live := rfl
  tyok := by
    have := hi.tyok hy; rw [hty] at this
    simp [Ty.ok, Ty.ok_vec_elem this, Ty.sliceFlat_of_flat (Ty.ok_vec_flat this), hnf]
  wf hn' := by
    rw [bor_vdeps _ rfl]
    have hnint : E.ty ≠ .int := by rw [hty]; simp
    exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
  valOwn h := by cases h
  valBor _ := by
    obtain ⟨c0, d0, es0, hvec0, hw, hvs, hroot, hbor, hns, hshv⟩ := hi.vec_node hy hl hty
    have heq := VecOf.unique hi.heap hvec0 hvec
    cases heq
    have hva := derive_viewAt (hroot ·) (fun hb => hbor hb) (by decide) (by rw [hty]; rfl)
      (Or.inr (Or.inl ⟨rfl, rfl⟩)) (o := 0) (l := es.length) (by simp) hw
    -- AGORA-1408: the elements' views are the `Vec`'s, held as it holds them
    refine .view hva (fun _ => ?_)
    obtain ⟨dep, hd, c', es', _, hla, _, hwv⟩ := hva
    refine ⟨dep, hd, c', es', hla, hwv, ?_⟩
    have hda : DataAt m d (.node t c d es) := by
      rcases hvec0.home with ⟨o, T, hT, h⟩ | ⟨k, bl, hk, h⟩
      · exact Or.inl ⟨o, T, hT, h, t, c, es, rfl⟩
      · exact Or.inr ⟨k, bl, hk, h, t, c, es, rfl⟩
    have := dataAt_unique hi.heap (hla.inMem.dataAt rfl) hda
    cases this; exact hvs
  names hn := by
    have h := hi.names y E hy hl (Or.inl (by rw [hty]; simp))
    show DepsNamed Γ (derive y E .view ++ E.held); exact (derive_named h rfl).append h.held
  held := NamesIn.nil _ rfl
  pkgs := PkgsOK.leaf (fun _ h => by cases h) (fun _ _ _ _ _ h => by cases h)
  pkgFree i hn := by
    have key : CleanDeps Γ (derive y E .view) → PkgFreeId m d := fun hc => by
      obtain ⟨hf, hhome⟩ := hi.vecOf_free hy hl hvec (k := .view) rfl hc
      exact hf.toId hi.heap hhome (by simp [Val.head])
    rcases hn with ⟨_, hc, ⟨c', hb, _⟩ | ⟨o, l, hv⟩⟩ | ⟨_, hc, o, l, hb⟩ |
        ⟨_, hc, c', r, T, t1, d1, es1, hb | ⟨o', l', hv⟩, hT, hsn, o, l, hvn⟩ | ⟨h, _⟩
    · cases hb
    · cases hv; exact key hc
    · cases hb; exact key hc.left
    · cases hb
    · -- (AGORA-1408: the views the `Vec`'s node stores, through what it holds)
      cases hv
      have hda : DataAt m d (.node t1 c' d es1) := Or.inl ⟨r, T, hT, hsn, t1, c', es1, rfl⟩
      have hda' : DataAt m d (.node t' c d es) := by
        rcases hvec.home with ⟨o0, T0, hT0, h0⟩ | ⟨k, bl, hk, h0⟩
        · exact Or.inl ⟨o0, T0, hT0, h0, t', c, es, rfl⟩
        · exact Or.inr ⟨k, bl, hk, h0, t', c, es, rfl⟩
      have := dataAt_unique hi.heap hda hda'; cases this
      exact hi.vecOf_views hy hl hvec hc i o l hvn
    · cases h

/-- A3.1's slices of shares: the node a slice views, found in memory, holds
    the shares its type says (an owned tree's, `MInv.shares`, or a frozen
    payload's, `MInv.blocks`). -/
theorem MInv.dataAt_shares {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {t : Ty} {c d : Nat} {es : List Val}
    (h : DataAt m d (.node t c d es)) : SharesOK m (.vec t) (.node t c d es) := by
  rcases h with ⟨x, T, hx, hs, _⟩ | ⟨k, bl, hk, hs, _⟩
  · have hsome : (Γ x).isSome = true := by rw [hi.dom x, hx]; rfl
    obtain ⟨E, hE⟩ := Option.isSome_iff_exists.mp hsome
    obtain ⟨sl, hsl, _, hso⟩ := hi.slot x E hE
    rw [hx] at hsl; cases hsl
    obtain ⟨_, hwT, _⟩ := hso.2.1 rfl
    exact SharesOK.sub_node (hwT T rfl) (hi.shares x E _ T hE hx rfl rfl) hs
  · obtain ⟨_, _, hpay, _⟩ := hi.blocks k bl hk
    have hrd : bl.rd = .int 0 ∨ ∃ p, bl.pay = some p ∧ bl.rd = p := by
      obtain ⟨ty, kd, pay⟩ := bl
      cases kd <;> cases pay <;> simp [Blk.rd, Blk.tree]
    rcases hrd with h | ⟨p, hp, h⟩
    · rw [h] at hs; cases hs
    · rw [h] at hs
      exact SharesOK.sub_node (hpay p hp).1 (hpay p hp).2 hs

theorem out_sat {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} {t : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .slice t)
    {t' : Ty} {c d o l n : Nat} {es : List Val} (hn : o + n < es.length)
    (hv : m.st y = some ⟨false, some (.view d o l)⟩) (hda : DataAt m d (.node t' c d es)) :
    RhsOut m Γ (elemE y E t) (lendOf es[o + n]) false where
  shares h := by rw [elemE_mode] at h; cases h
  own := by rw [elemE_mode]; rfl
  mode := Or.inr (elemE_mode ..)
  live := by cases t <;> rfl
  tyok := by
    have := hi.tyok hy; rw [hty] at this
    replace this := Ty.ok_slice this
    cases t with
    | int => rfl
    | _ => exact this.1
  wf hn' := by
    rw [bor_vdeps _ (elemE_mode ..)]
    have hnint : E.ty ≠ .int := by rw [hty]; simp
    cases t with
    | int => exact absurd rfl hn'
    | slice s => exact wf_append (wf_held (E := E) hi hy hl hnint) (wf_held (E := E) hi hy hl hnint)
    | vec s => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | prod a b => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | sum a b => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | fn ms => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | arc a => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | rguard a => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | lk a => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | cell a => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | dtor f a => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | mus _ _ => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | mup _ _ => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
    | rv => exact wf_append (wf_derive hi hy hl hnint _) (wf_held (E := E) hi hy hl hnint)
  valOwn h := by rw [elemE_mode] at h; cases h
  valBor _ := by
    obtain ⟨d0, o0, l0, c0, es0, hs0, hda0, _, _, hw, hstat, hvw⟩ := hi.slice_node hy hl hty
    rw [hv] at hs0; cases hs0
    have heq := dataAt_unique hi.heap hda0 hda
    cases heq
    have hshv : SharesOK m (.vec t) (.node t c d es) := hi.dataAt_shares hda0
    have hok := hi.tyok hy; rw [hty] at hok
    have hnf : t.hasFn = false := Ty.ok_slice_noFn (by have h := hi.tyok hy; rw [hty] at h; exact h)
    replace hok := Ty.ok_slice hok
    -- AGORA-1408: the elements' views, held as the slice holds them
    have hvsN : ViewsOK m (.vec t) (.node t c d es) E.held := by
      cases hh : t.holdsView
      · exact ViewsOK.none (by simpa [Ty.holdsView] using hh) _ _
      · exact hvw hh
    have hmem : es[o + n] ∈ es := List.getElem_mem hn
    have hwe : WFv t es[o + n] := hw.elem rfl hmem
    have hpke : PkgsOK es[o + n] := (hi.dataAt_pkgs hda).elem hmem
    generalize es[o + n] = e at hmem hwe hpke ⊢
    -- AGORA-980: a static literal's element is an integer
    rcases hstat with ⟨rfl, -⟩ | ⟨hroot, hbor⟩
    · cases hwe with | int => exact .int
    have hbor'' : E.mode.isRoot = false → ∃ dep ∈ E.path, Landed m dep (.node t c d es) := fun h => by
      have hb : E.mode = .bor := by cases hm : E.mode <;> simp_all [Mode.isRoot]
      obtain ⟨dep, hd, _, hla⟩ := hbor hb
      exact ⟨dep, hd, hla⟩
    cases t with
    | int =>
      cases hwe with | int => exact .int
    | slice s =>
      cases hwe with
      | view =>
        obtain ⟨d', o', l', hv', hvo⟩ := hvsN s _ (ViewIn.child hmem ViewIn.here)
        cases hv'
        exact ValOK.of_viewOr (hvo.imp_left fun h =>
          ⟨h, ElemViews.of_noView (by simpa [Ty.viewsFlat] using hok.2)⟩)
    | vec s =>
      cases hwe with
      | node hes =>
        rename_i c1 d1 es1
        refine .href (derive_hrefAt (hroot ·) ?_ (by rw [hty]; rfl)
          (Lands.elem hmem) (WFv.node hes) (hvsN.elem hmem)
          (NamesIn.nil _ ((WFv.node hes).names_nil_fn hnf))
          (hshv.elem hmem))
        intro hb
        obtain ⟨dep, hd, _, hla⟩ := hbor hb
        exact ⟨dep, hd, hla⟩
    | prod a b =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay
        (hvsN.elem hmem)
        (NamesIn.nil _ (hwe.names_nil_fn hnf))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hok.2)
      exact derive_lands (hroot ·) hbor'' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | sum a b =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay
        (hvsN.elem hmem)
        (NamesIn.nil _ (hwe.names_nil_fn hnf))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hok.2)
      exact derive_lands (hroot ·) hbor'' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | fn ms q =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay
        (hvsN.elem hmem)
        (NamesIn.nil _ (hwe.names_nil_fn hnf))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hok.2)
      exact derive_lands (hroot ·) hbor'' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | arc a =>
      cases hwe with
      | arc hwp hvf =>
        obtain ⟨d', hd', hla'⟩ := derive_lands (hroot ·) hbor'' (Lands.elem hmem) (by rw [hty]; rfl)
        exact .arc (hshv.elem hmem).here hwp hvf ⟨d', hd', hla'.arc⟩
    | rguard a =>
      cases hwe with
      | rguard hwp hvf =>
        obtain ⟨d', hd', hla'⟩ := derive_lands (hroot ·) hbor'' (Lands.elem hmem) (by rw [hty]; rfl)
        exact .rguard (hshv.elem hmem).guard hwp hvf ⟨d', hd', hla'.arc⟩
    | lk a =>
      cases hwe with
      | lk =>
        obtain ⟨d', hd', hla'⟩ := derive_lands (hroot ·) hbor'' (Lands.elem hmem) (by rw [hty]; rfl)
        exact .lk (hshv.elem hmem).lk ⟨d', hd', hla'.arc⟩
    | cell a =>
      cases hwe with
      | cell =>
        obtain ⟨d', hd', hla'⟩ := derive_lands (hroot ·) hbor'' (Lands.elem hmem) (by rw [hty]; rfl)
        exact .cell (hshv.elem hmem).cell ⟨d', hd', CellLanded.of_landed hla' (hi.noCellPay _)⟩
    | dtor f a =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay
        (hvsN.elem hmem)
        (NamesIn.nil _ (hwe.names_nil_fn hnf))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hok.2)
      exact derive_lands (hroot ·) hbor'' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | mus _ _ =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay
        (hvsN.elem hmem)
        (NamesIn.nil _ (hwe.names_nil_fn hnf))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hok.2)
      exact derive_lands (hroot ·) hbor'' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | mup _ _ =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay
        (hvsN.elem hmem)
        (NamesIn.nil _ (hwe.names_nil_fn hnf))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hok.2)
      exact derive_lands (hroot ·) hbor'' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
    | rv =>
      refine lend_valOK hwe hpke (fun n' hs => ?_) hi.noCellPay
        (hvsN.elem hmem)
        (NamesIn.nil _ (hwe.names_nil_fn hnf))
        (hshv.elem hmem) (fun s h => by cases h) (ElemViews.of_flat hwe hok.2)
      exact derive_lands (hroot ·) hbor'' (Or.inr (Or.inr (Or.inl ⟨rfl, _, Child.elem hmem, hs⟩)))
        (by rw [hty]; rfl)
  names hn := elemE_named (hi.names y E hy hl (Or.inl (by rw [hty]; simp))) t
  held := by
    obtain ⟨d0, o0, l0, c0, es0, hs0, hda0, _, _, hw, _⟩ := hi.slice_node hy hl hty
    rw [hv] at hs0; cases hs0
    have heq := dataAt_unique hi.heap hda0 hda
    cases heq
    have hok := hi.tyok hy; rw [hty] at hok
    replace hok := Ty.ok_slice hok
    exact NamesIn.noFn (hw.elem rfl (List.getElem_mem hn)) (Ty.ok_slice_noFn (by have h := hi.tyok hy; rw [hty] at h; exact h)) _
  pkgs := ((hi.dataAt_pkgs hda).elem (List.getElem_mem hn)).lendOf
  pkgFree := by
    obtain ⟨d0, o0, l0, c0, es0, hs0, hda0, _, _, hw, _, hvwS⟩ := hi.slice_node hy hl hty
    rw [hv] at hs0; cases hs0
    have heq := dataAt_unique hi.heap hda0 hda
    cases heq
    have hok := hi.tyok hy; rw [hty] at hok
    replace hok := Ty.ok_slice hok
    have hvsN : ViewsOK m (.vec t) (.node t c d es) E.held := by
      cases hh : t.holdsView
      · exact ViewsOK.none (by simpa [Ty.holdsView] using hh) _ _
      · exact hvwS hh
    have hmem : es[o + n] ∈ es := List.getElem_mem hn
    have hwe : WFv t es[o + n] := hw.elem rfl hmem
    generalize es[o + n] = e at hmem hwe ⊢
    have hce : Child e (.node t c d es) := Child.elem hmem
    have hhome : Home m (.node t c d es) := by
      rcases hda0 with ⟨x, T, hx, hs, _⟩ | ⟨k, bl, hk, hs, _⟩
      · exact Or.inl ⟨x, T, hx, hs⟩
      · exact Or.inr ⟨k, bl, hk, hs⟩
    have hos := hi.bor_mode hy hv
    -- AGORA-1408: the views the slice's elements hold
    -- (the slice's own `MInv.pkgFree`: what its buffer stores, `PkgNames`)
    have hnode : CleanDeps Γ E.held → ∀ i o l, Sub (.view i o l) (.node t c d es) → PkgFreeId m i := by
      intro hc i o' l' hvn
      rcases hda0 with ⟨r, T, hT, hsT, _⟩ | ⟨k, bl, hk, hsb, _⟩
      · exact hi.pkgFree y E false _ hy (Or.inl hl) hv i
          (Or.inr (Or.inr (Or.inl ⟨hos, hc, c, r, T, t, d, es, Or.inr ⟨o, l, rfl⟩, hT, hsT, o', l', hvn⟩)))
      · exact hi.viewPay_free ⟨k, bl, hk, hvn.trans hsb⟩
    have hvw : CleanDeps Γ (elemE y E t).held → ∀ i o l, Sub (.view i o l) e → PkgFreeId m i := by
      intro hcl i o l hv'
      cases t with
      | int => cases hwe; cases hv'
      | _ => exact hnode hcl i o l (hce.sub hv')
    -- (an element view's buffer holds no views: the elements are flat)
    have hvnode : CleanDeps Γ (elemE y E t).held → ∀ d1 o' l', e = .view d1 o' l' → ∀ r T t1 c1 es1,
        m.st r = some ⟨true, some T⟩ → Sub (.node t1 c1 d1 es1) T → ∀ i o l, Sub (.view i o l) (.node t1 c1 d1 es1) →
        PkgFreeId m i := by
      intro _ d1 o' l' he r T t1 c1 es1 hT hsub i o2 l2 hv2
      exfalso; subst he
      cases t with
      | slice s =>
        obtain ⟨d2, o3, l3, hvv, hvo⟩ := hvsN s _ (ViewIn.child hmem ViewIn.here)
        cases hvv
        exact hi.viewNode_noView hvo (by simpa [Ty.viewsFlat] using hok.2) hT hsub hv2
      | dtor f a => cases hwe with | dtor hst hw' => cases hw' <;> simp [Ty.isStruct] at hst
      | mus _ _ => cases hwe with | mus hw' => cases hw'
      | mup _ _ => cases hwe with | mup hw' => cases hw'
      | _ => cases hwe
    intro i hni
    refine lend_pkgNames hi.heap (home_child hce hhome) (fun _ => hwe.noHref) (elemE_mode ..)
      (fun hcl ⟨c', hb⟩ => ?_) hvw (fun hcl i o l he => ?_) hvnode hni
    · have hpath : (elemE y E t).path = derive y E .inner := by
        cases t with
        | int => cases hwe; simp [lendOf] at hb; cases hb
        | slice s => cases hwe; simp [lendOf] at hb; cases hb
        | _ => rfl
      rw [hpath] at hcl
      have hd := hi.pkgFree y E false _ hy (Or.inl hl) hv d
        (PkgNames.view hos (derive_clean_path hy hos rfl hcl) d o l)
      exact (hd.at (by simp [Val.head] : d ∈ (Val.node t c d es).head)).child' hi.heap hhome
        (fun _ _ _ _ _ h => by cases h) hce (bare_lend_ids _ (fun _ => hwe.noHref) hb)
    · subst he
      cases t with
      | slice s => exact hnode hcl i o l (hce.sub (Sub.refl _))
      | dtor f a => cases hwe with | dtor hst hw' => cases hw' <;> simp [Ty.isStruct] at hst
      | mus _ _ => cases hwe with | mus hw' => cases hw'
      | mup _ _ => cases hwe with | mup hw' => cases hw'
      | _ => cases hwe

/-- AGORA-1528: a borrow of the whole of an owner `y` of a type that holds
    no view (`Ty.lendWhole`): its value, lent. Every node at the value's top
    is reached through `y`'s slot. -/
theorem out_borrowOwn {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) (hos : E.mode.ownSlot = true) (hown : E.ty.owning = true)
    (hhv : E.ty.holdsView = false) {T : Val} (hT : m.st y = some ⟨true, some T⟩) :
    RhsOut m Γ ⟨E.ty, .bor, true, derive y E .self, E.held, false, false, false, false⟩ (lendOf T) false := by
  have hnint : E.ty ≠ .int := fun h => by rw [h] at hown; cases hown
  have hrt : E.mode.isRoot = true := by cases hm : E.mode <;> simp_all [Mode.ownSlot, Mode.isRoot]
  have hnd : E.mode ≠ .dyn := Mode.ne_dyn_of_ownSlot hos
  obtain ⟨T', hT', hw, hvs⟩ := hi.own_val hy hl hos
  rw [hT] at hT'; cases hT'
  have hder : derive y E .self = [⟨y, rootKind E.ty .self⟩] := by simp [derive, hrt]
  have hland : ∀ n, Top n T → Landed m ⟨y, rootKind E.ty .self⟩ n := fun n ht =>
    Or.inl ⟨n, .of_ne (Or.inl ⟨T, hT, ht⟩) (by cases E.ty <;> simp [rootKind]), lands_rootKind_self _ _⟩
  refine ⟨rfl, Or.inr rfl, rfl, hi.tyok (E := E) hy, fun hn => ?_, fun h => (by cases h), fun _ => ?_, fun hn => ?_,
    (hi.held y E _ T hy hl hT rfl).lendOf, (hi.pkgs y _ T hT rfl).lendOf, (fun h => nomatch h), fun i hn => ?_⟩
  · rw [bor_vdeps _ rfl]
    exact wf_append (wf_derive hi hy hl hn _) (wf_held (E := E) hi hy hl hn)
  · show ValOK m E.ty (lendOf T) (derive y E .self) E.held
    rw [hder]
    exact lend_valOK' hw (hi.pkgs y _ T hT rfl)
      (fun _ _ _ _ ht => ⟨_, List.mem_singleton_self _, hland _ ht⟩)
      (fun _ _ ht => ⟨_, List.mem_singleton_self _, (hland _ ht).arc⟩)
      (fun k ht => ⟨_, List.mem_singleton_self _, CellLanded.of_landed (hland _ ht) (hi.noCellPay k)⟩)
      hvs (hi.held y E _ T hy hl hT rfl) (hi.shares y E _ T hy hT rfl rfl)
      (fun s h => by rw [h] at hown; cases hown) (fun s d o l hin => absurd hin.holdsView (by simp [hhv]))
  · have h := hi.names y E hy hl (hn.imp id fun h => by cases h)
    show DepsNamed Γ (derive y E .self ++ E.held); exact (derive_named h rfl).append h.held
  · -- AGORA-901: what the borrow names, the owner names
    have hnv : ∀ d o l, T ≠ .view d o l := fun d o l he => by
      subst he
      cases hE : E.ty with
      | slice s => rw [hE] at hown; cases hown
      | dtor f a => rw [hE] at hw; cases hw with | dtor hst hw' => cases hw' <;> simp [Ty.isStruct] at hst
      | mus _ _ => rw [hE] at hw; cases hw with | mus hw' => cases hw'
      | mup _ _ => rw [hE] at hw; cases hw with | mup hw' => cases hw'
      | _ => rw [hE] at hw; cases hw
    have hvw : CleanDeps Γ E.held → ∀ i o l, Sub (.view i o l) T → PkgFreeId m i := fun hcl i o l hv =>
      hi.pkgFree y E true T hy (Or.inl hl) hT i (Or.inr (Or.inr (Or.inr ⟨hos, hcl, o, l, hv⟩)))
    refine lend_pkgNames (E' := ⟨E.ty, .bor, true, derive y E .self, E.held, false, false, false, false⟩) hi.heap
      (Or.inl ⟨y, T, hT, Sub.refl _⟩) (fun _ => hw.noHref) rfl (fun _ ⟨c', hb⟩ => ?_) hvw
      (fun _ i o l he => absurd he (hnv _ _ _)) (fun _ d o l he => absurd he (hnv _ _ _)) hn
    exact PkgFreeAt.top hi.heap hT (bare_lend_ids T (fun _ => hw.noHref) hb)

/-- A field read out of the struct `y`: what the field holds, lent. (AGORA-2256:
    a part `x` of its tree, in way `k`.) -/
theorem out_lend {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) (hnint : E.ty ≠ .int) {o : Bool} {T x : Val} (hv : m.st y = some ⟨o, some T⟩)
    {k : Kind} (hkn : k.isName = false) (hc : Sub x T) (hnames : ∀ c ∈ x.names, c ∈ T.names)
    (hland : ∀ n', Sub n' x → ∀ T', m.st y = some ⟨true, some T'⟩ → Landed m ⟨y, k⟩ n')
    (hfree : m.st y = some ⟨true, some T⟩ → PkgFreeAt m T → ∀ i ∈ x.ids, PkgFreeAt m x) (htop : Top x T) (hbx : Bare x T)
    {t : Ty} (htok : t.ok = true) (htf : t.viewsFlat = true)
    (hown : WFv E.ty T → ViewsOK m E.ty T E.held → SharesOK m E.ty T →
      WFv t x ∧ ViewsOK m t x E.held ∧ SharesOK m t x)
    (hbor : ValOK m E.ty T E.path E.held → ValOK m t x (E.path ++ projHeld t E.held) E.held) :
    RhsOut m Γ (projE y E t k) (lendOf x) false := by
  have hint : t = .int ∨ projE y E t k =
      ⟨t, .bor, true, projDeps y E k ++ projHeld t E.held, E.held, false, false, false, false⟩ := by
    cases t <;> simp [projE]
  -- what the field holds, valid as a borrow through `P`
  have key : ValOK m t (lendOf x) (projDeps y E k ++ projHeld t E.held) E.held := by
    rcases hi.mode_cases hy with hm | hm | hm
    · have hos : E.mode.ownSlot = true := by rw [hm]; rfl
      obtain ⟨T', hT', hwT, hvsT⟩ := hi.own_val hy hl hos
      rw [hT'] at hv; cases hv
      obtain ⟨hwx, hvx, hshx⟩ := hown hwT hvsT (hi.shares y E _ T hy hT' rfl rfl)
      have hpd : projDeps y E k = [⟨y, k⟩] := by simp [projDeps, hos]
      refine lend_valOK hwx ((hi.pkgs y _ T hT' rfl).sub hc)
        (fun n' hs => ⟨⟨y, k⟩, by simp [hpd], hland n' hs T hT'⟩) hi.noCellPay hvx ((hi.held y E _ T hy hl hT' rfl).sub hnames)
        hshx (fun s hs => ?_) (ElemViews.of_flat hwx htf)
      subst hs
      exact ViewsOK.mono (List.subset_append_right _ _) hvx
    · have hos : E.mode.ownSlot = false := by rw [hm]; rfl
      obtain ⟨T', hT', hok⟩ := hi.bor_val hy hl hos (hi.noDyn _ _ hy)
      rw [hT'] at hv; cases hv
      have hpd : projDeps y E k = [⟨y, .view⟩] := by simp [projDeps, hm, Mode.ownSlot]
      have hx := hbor hok
      rw [hpd, hx.lend]; exact valOK_via hT' hx htop (by simp)
    · have hos : E.mode.ownSlot = false := by rw [hm]; rfl
      obtain ⟨T', hT', hok⟩ := hi.bor_val hy hl hos (hi.noDyn _ _ hy)
      rw [hT'] at hv; cases hv
      have hpd : projDeps y E k = E.path := by simp [projDeps, hm, Mode.ownSlot]
      have hx := hbor hok
      rw [hpd, hx.lend]; exact hx
  rcases hint with rfl | heq
  · obtain ⟨n, hn⟩ := valOK_int.mp key
    simp only [projE]; rw [hn]; exact intE_out n
  · rw [heq]
    refine ⟨rfl, Or.inr rfl, rfl, htok, fun _ r hr => ?_, fun h => (by cases h), fun _ => key,
      fun _ => by
        have h := hi.names y E hy hl (Or.inl hnint)
        show DepsNamed Γ ((projDeps y E k ++ projHeld t E.held) ++ E.held)
        exact ((projDeps_named h hkn).append (h.held.sub (projHeld_sub _ _))).append h.held,
      ((hi.held y E _ T hy hl hv rfl).sub hnames).lendOf,
      ((hi.pkgs y _ T hv rfl).sub hc).lendOf, (fun h => nomatch h), fun i hn => ?_⟩
    rotate_left
    · -- AGORA-901: what the field names, the struct names
      have hpd : CleanDeps Γ (projDeps y E k) → (E.mode.ownSlot = false → CleanDeps Γ E.path) := by
        intro hcl hos
        unfold projDeps at hcl
        rw [ite_eq_right (by simp [hos])] at hcl
        split at hcl
        · rename_i hrb
          exact ((hcl ⟨y, .view⟩ (by simp [memDeps, Kind.isName])).2).rootb_inv hy hrb
        · exact hcl
      rcases hi.mode_cases hy with hm | hm | hm
      · -- an owned struct's field: what is lent of a part of its tree
        have hos : E.mode.ownSlot = true := by rw [hm]; rfl
        obtain ⟨T', hT', hwT, hvsT⟩ := hi.own_val hy hl hos
        rw [hT'] at hv; cases hv
        obtain ⟨hwx, hvx, _⟩ := hown hwT hvsT (hi.shares y E _ T hy hT' rfl rfl)
        -- (AGORA-1408: a field slice's buffer holds no views, the field flat)
        have hvnode : CleanDeps Γ E.held → ∀ d1 o' l', x = .view d1 o' l' → ∀ r T1 t1 c1 es1,
            m.st r = some ⟨true, some T1⟩ → Sub (.node t1 c1 d1 es1) T1 → ∀ i o l,
            Sub (.view i o l) (.node t1 c1 d1 es1) → PkgFreeId m i := by
          intro _ d1 o' l' he r T1 t1 c1 es1 hT1 hsub i o l hv
          exfalso; subst he
          cases hwx with
          | view =>
            obtain ⟨_, _, _, hvv, hvo⟩ := hvx _ _ ViewIn.here
            cases hvv
            exact hi.viewNode_noView hvo (by simpa [Ty.viewsFlat] using htf) hT1 hsub hv
          | dtor hst hw' => cases hw' <;> simp [Ty.isStruct] at hst
          | mus hw' => cases hw'
          | mup hw' => cases hw'
        have hvw : CleanDeps Γ E.held → ∀ i o l, Sub (.view i o l) x → PkgFreeId m i := fun hcl i o l hv =>
          hi.pkgFree y E true T hy (Or.inl hl) hT' i (Or.inr (Or.inr (Or.inr ⟨hos, hcl, o, l, hv.trans hc⟩)))
        refine lend_pkgNames (E' := ⟨t, .bor, true, projDeps y E k ++ projHeld t E.held, E.held,
            false, false, false, false⟩) hi.heap
          (Or.inl ⟨y, T, hT', hc⟩) (fun _ => hwx.noHref) rfl
          (fun _ ⟨c', hb⟩ => ?_) hvw (fun hcl i o l he => hvw (by
            -- (the field is a view: a slice, which the path carries with
            -- what the struct holds)
            subst he
            have hsv : projHeld t E.held = E.held := by
              cases hwx with
              | dtor hst hw' => cases hw' <;> simp [Ty.isStruct] at hst
              | mus hw' => cases hw'
              | mup hw' => cases hw'
              | _ => rfl
            rw [← hsv]; exact hcl.right) i o l (he ▸ Sub.refl _))
          hvnode hn
        have hiT := Sub.ids hc c' (bare_lend_ids x (fun _ => hwx.noHref) hb)
        exact hfree hT' (PkgFreeAt.top hi.heap hT' hiT) c'
          (bare_lend_ids x (fun _ => hwx.noHref) hb)
      all_goals
        have hos : E.mode.ownSlot = false := by rw [hm]; rfl
        obtain ⟨T', hT', hok⟩ := hi.bor_val hy hl hos (hi.noDyn _ _ hy)
        rw [hT'] at hv; cases hv
        have hmb : E.mode = .bor ∨ E.mode = .rootb := by rw [hm]; simp
        rw [(hbor hok).lend] at hn
        refine hi.pkgFree y E false T hy (Or.inl hl) hT' i ?_
        rcases hn with ⟨_, hcl, ⟨c', hb, hic⟩ | ⟨o, l, hxv⟩⟩ | ⟨_, hcl, o, l, hb⟩ |
            ⟨_, hcl, c', r, T1, t1, d1, es1, hb | ⟨o1, l1, rfl⟩, hT1, hs1, o2, l2, hv1⟩ | ⟨h, _⟩
        · exact Or.inl ⟨hmb, hpd hcl.left hos, Or.inl ⟨c', hb.trans hbx, hic⟩⟩
        · subst hxv
          exact Or.inr (Or.inl ⟨hmb, (hpd hcl.left hos).append (by rw [← (hbor hok).view_projHeld rfl E.held]; exact hcl.right), o, l, hbx⟩)
        · exact Or.inr (Or.inl ⟨hmb, (hpd hcl.left.left hos).append hcl.right, o, l, hb.trans hbx⟩)
        · exact Or.inr (Or.inr (Or.inl ⟨hmb, hcl, c', r, T1, t1, d1, es1, Or.inl (hb.trans hbx), hT1, hs1, o2, l2, hv1⟩))
        · -- (AGORA-1408: a field slice's buffer holds no views, the field flat)
          exfalso
          obtain ⟨s, hsv, hvo⟩ := (hbor hok).view_flat htf rfl
          exact hi.viewNode_noView hvo hsv hT1 hs1 hv1
        · cases h
    rw [bor_vdeps _ rfl] at hr
    refine wf_append (wf_append ?_ (fun r hr => wf_held hi hy hl hnint r (by
      simp only [roots, List.mem_map] at hr ⊢
      obtain ⟨d, hd, rfl⟩ := hr; exact ⟨d, projHeld_sub _ _ hd, rfl⟩))) (wf_held hi hy hl hnint) r hr
    unfold projDeps
    split
    · intro r hr; simp [roots] at hr; subst hr
      exact ⟨E, hy, by cases hm : E.mode <;> simp_all [Mode.ownSlot, Mode.isRoot]⟩
    · split
      · intro r hr; simp [roots] at hr; subst hr
        exact ⟨E, hy, by simp_all [Mode.isRoot]⟩
      · rename_i hos _; exact wf_path hi hy hl hnint (by simpa using hos)

/-- ... of a field of a pair, a payload of an enum: a child of its tree. -/
theorem out_comp {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) (hnint : E.ty ≠ .int) {o : Bool} {T x : Val} (hv : m.st y = some ⟨o, some T⟩)
    (hc : Child x T) (htop : Top x T) (hbx : Bare x T) (hnp : ∀ fs te ms ev cs, T ≠ .pkg fs te ms ev cs)
    {t : Ty} (htok : t.ok = true) (htf : t.viewsFlat = true)
    (hown : WFv E.ty T → ViewsOK m E.ty T E.held → SharesOK m E.ty T →
      WFv t x ∧ ViewsOK m t x E.held ∧ SharesOK m t x)
    (hbor : ValOK m E.ty T E.path E.held → ValOK m t x (E.path ++ projHeld t E.held) E.held) :
    RhsOut m Γ (projE y E t) (lendOf x) false :=
  out_lend hi hy hl hnint hv rfl (hc.sub (Sub.refl _)) (names_child hc)
    (fun n' hs T' hT' => by
      rw [hT'] at hv; cases hv
      exact Or.inl ⟨T, Or.inl ⟨T, hT', Top.refl _⟩, Or.inr (Or.inr (Or.inl ⟨rfl, x, hc, hs⟩))⟩)
    (fun hT hf _ hi' => hf.child' hi.heap (Or.inl ⟨y, T, hT, Sub.refl _⟩) hnp hc hi')
    htop hbx htok htf hown hbor

/-! AGORA-2256: the field at a path. -/

theorem Ty.fieldAt_ok : ∀ {p : List Bool} {τ t : Ty}, Ty.fieldAt p τ = some t → p ≠ [] → τ.ok = true →
    t.ok = true ∧ t.viewsFlat = true
  | [], _, _, _, h, _ => absurd rfl h
  | b :: p, τ, t, hf, _, hok => by
    unfold Ty.fieldAt at hf
    have hok := Ty.ok_undtor hok
    split at hf
    · rename_i a c hp
      rw [hp] at hok
      have hfl := Ty.ok_prod_flat hok
      have hoc := Ty.ok_prod hok
      have hb : (if b then c else a).ok = true ∧ (if b then c else a).viewsFlat = true := by
        cases b
        · exact ⟨hoc.1, hfl.1⟩
        · exact ⟨hoc.2, hfl.2⟩
      cases p with
      | nil => cases hf; exact hb
      | cons b' p' => exact Ty.fieldAt_ok hf (by simp) hb.1
    · cases hf

theorem fieldAt_cons {b : Bool} {p : List Bool} {T x : Val} (h : A2.fieldAt (b :: p) T = some x) :
    ∃ u w, T = .pair u w ∧ A2.fieldAt p (if b then w else u) = some x := by
  cases T <;> cases b <;> first | (cases h; done) | exact ⟨_, _, rfl, h⟩

theorem fieldAt_top : ∀ {p : List Bool} {T x : Val}, A2.fieldAt p T = some x →
    Top x T ∧ Bare x T ∧ ∀ c ∈ x.names, c ∈ T.names
  | [], _, _, h => by cases h; exact ⟨.refl _, .refl _, fun _ h => h⟩
  | b :: p, T, x, h => by
    obtain ⟨u, w, rfl, h'⟩ := fieldAt_cons h
    cases b
    · obtain ⟨h1, h2, h3⟩ := fieldAt_top h'
      exact ⟨Top.fst h1, .fst h2, fun c hc => names_child Child.fst c (h3 c hc)⟩
    · obtain ⟨h1, h2, h3⟩ := fieldAt_top h'
      exact ⟨Top.snd h1, .snd h2, fun c hc => names_child Child.snd c (h3 c hc)⟩

theorem fieldAt_own {m : Mem} {H : List Dep} : ∀ {p : List Bool} {τ t : Ty} {T x : Val},
    A2.fieldAt p T = some x → Ty.fieldAt p τ = some t → WFv τ T → ViewsOK m τ T H → SharesOK m τ T →
      WFv t x ∧ ViewsOK m t x H ∧ SharesOK m t x
  | [], _, _, _, _, h, ht, hw, hvs, hsh => by cases h; cases ht; exact ⟨hw, hvs, hsh⟩
  | b :: p, τ, t, T, x, h, ht, hw, hvs, hsh => by
    obtain ⟨a, c, hty, ht'⟩ := Ty.fieldAt_undtor ht
    obtain ⟨u, w, rfl, h'⟩ := fieldAt_cons h
    have hw' := hw.undtor; rw [← ViewsOK.undtor_iff] at hvs; rw [← SharesOK.undtor_iff] at hsh
    rw [hty] at hw' hvs hsh
    cases hw' with
    | pair ha hb =>
      cases b
      · exact fieldAt_own h' ht' ha (fun s x hin => hvs s x (ViewIn.fst hin)) hsh.fst
      · exact fieldAt_own h' ht' hb (fun s x hin => hvs s x (ViewIn.snd hin)) hsh.snd

theorem fieldAt_bor {m : Mem} {H : List Dep} : ∀ {p : List Bool} {τ t : Ty} {T x : Val} {P : List Dep},
    A2.fieldAt p T = some x → Ty.fieldAt p τ = some t → p ≠ [] → ValOK m τ T P H →
      ValOK m t x (P ++ projHeld t H) H
  | [], _, _, _, _, _, _, _, hp, _ => absurd rfl hp
  | b :: p, τ, t, T, x, P, h, ht, _, hok => by
    obtain ⟨a, c, hty, ht'⟩ := Ty.fieldAt_undtor ht
    obtain ⟨u, w, rfl, h'⟩ := fieldAt_cons h
    rw [← valOK_undtor, hty] at hok
    obtain ⟨u', w', huw, hu, hw⟩ := valOK_prod.mp hok
    cases huw
    have hb : ValOK m (if b then c else a) (if b then w else u) (P ++ projHeld (if b then c else a) H) H := by
      cases b
      · exact hu
      · exact hw
    cases p with
    | nil => cases h'; cases ht'; exact hb
    | cons b' p' =>
      obtain ⟨a', c', hty', _⟩ := Ty.fieldAt_undtor ht'
      have hno : projHeld (if b then c else a) H = [] := by unfold projHeld; rw [hty']
      rw [hno, List.append_nil] at hb
      exact fieldAt_bor h' ht' (by simp) hb

theorem PkgFreeAt.fieldAt {m : Mem} (hh : HeapOK m) : ∀ {p : List Bool} {T x : Val},
    A2.fieldAt p T = some x → (∃ r0 T0, m.st r0 = some ⟨true, some T0⟩ ∧ Sub T T0) → PkgFreeAt m T →
      ∀ i ∈ x.ids, PkgFreeAt m x
  | [], _, _, h, _, hf, _, _ => by cases h; exact hf
  | b :: p, T, x, h, ⟨r0, T0, hT0, hs⟩, hf, i, hi => by
    obtain ⟨u, w, rfl, h'⟩ := fieldAt_cons h
    have hix := (fieldAt_sub h').ids i hi
    have hc : Child (if b then w else u) (.pair u w) := by
      cases b
      · exact Child.fst
      · exact Child.snd
    exact PkgFreeAt.fieldAt hh h' ⟨r0, T0, hT0, (hc.sub (Sub.refl _)).trans hs⟩
      (hf.child' hh (Or.inl ⟨r0, T0, hT0, hs⟩) (fun _ _ _ _ _ h => by cases h) hc hix) i hi

/-- The field at a path, read in one step: an owned struct lends what is in
    that field (`.fld p`). -/
theorem out_field {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {p : List Bool} (hp : p ≠ []) {t : Ty} (hty : Ty.fieldAt p E.ty = some t) {o : Bool}
    {T x : Val} (hv : m.st y = some ⟨o, some T⟩) (hx : A2.fieldAt p T = some x) :
    RhsOut m Γ (projE y E t (.fld p)) (lendOf x) false := by
  have hnint : E.ty ≠ .int := by
    obtain ⟨b, p', rfl⟩ := List.exists_cons_of_ne_nil hp
    obtain ⟨a, c, h, _⟩ := Ty.fieldAt_undtor hty
    exact Ty.undtor_ne_int_of h
  have hok := Ty.fieldAt_ok hty hp (hi.tyok hy)
  obtain ⟨h1, h2, h3⟩ := fieldAt_top hx
  exact out_lend hi hy hl hnint hv rfl (fieldAt_sub hx) h3
    (fun n' hs T' hT' => by
      rw [hT'] at hv; cases hv
      exact Or.inl ⟨T, hT', Or.inr (Or.inr (Or.inr (Or.inr (Or.inr ⟨p, x, rfl, hp, hx, hs⟩))))⟩)
    (fun hT hf => hf.fieldAt hi.heap hx ⟨y, T, hT, Sub.refl _⟩) h1 h2 hok.1 hok.2
    (fun hw hvs hsh => fieldAt_own hx hty hw hvs hsh) (fun h => fieldAt_bor hx hty hp h)

theorem out_fst {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {a b : Ty} (hty : E.ty.undtor = .prod a b) {o : Bool} {v w : Val}
    (hv : m.st y = some ⟨o, some (.pair v w)⟩) : RhsOut m Γ (projE y E a) (lendOf v) false := by
  -- (A2-drop.3a: a field of a destructor value is read as one of the struct
  -- it wraps; the destructor stays with the whole value.)
  have hok := Ty.ok_undtor (hi.tyok hy); rw [hty] at hok
  have hfl := Ty.ok_prod_flat hok
  replace hok := Ty.ok_prod hok
  refine out_comp hi hy hl (Ty.undtor_ne_int_of hty) hv Child.fst (Top.fst (Top.refl _)) (.fst (.refl _)) (fun _ _ _ _ _ h => by cases h) hok.1 hfl.1 (fun hw hvs hsh => ?_) (fun h => ?_)
  · have hw' := hw.undtor; rw [← ViewsOK.undtor_iff] at hvs; rw [← SharesOK.undtor_iff] at hsh
    rw [hty] at hw' hvs hsh; cases hw' with
    | pair ha _ => exact ⟨ha, fun s x hin => hvs s x (ViewIn.fst hin), hsh.fst⟩
  · rw [← valOK_undtor, hty] at h; obtain ⟨x, z, hxz, hx, _⟩ := valOK_prod.mp h; cases hxz; exact hx

theorem out_snd {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {a b : Ty} (hty : E.ty.undtor = .prod a b) {o : Bool} {v w : Val}
    (hv : m.st y = some ⟨o, some (.pair v w)⟩) : RhsOut m Γ (projE y E b) (lendOf w) false := by
  -- (A2-drop.3a: a field of a destructor value is read as one of the struct
  -- it wraps; the destructor stays with the whole value.)
  have hok := Ty.ok_undtor (hi.tyok hy); rw [hty] at hok
  have hfl := Ty.ok_prod_flat hok
  replace hok := Ty.ok_prod hok
  refine out_comp hi hy hl (Ty.undtor_ne_int_of hty) hv Child.snd (Top.snd (Top.refl _)) (.snd (.refl _)) (fun _ _ _ _ _ h => by cases h) hok.2 hfl.2 (fun hw hvs hsh => ?_) (fun h => ?_)
  · have hw' := hw.undtor; rw [← ViewsOK.undtor_iff] at hvs; rw [← SharesOK.undtor_iff] at hsh
    rw [hty] at hw' hvs hsh; cases hw' with
    | pair _ hb => exact ⟨hb, fun s x hin => hvs s x (ViewIn.snd hin), hsh.snd⟩
  · rw [← valOK_undtor, hty] at h; obtain ⟨x, z, hxz, _, hz⟩ := valOK_prod.mp h; cases hxz; exact hz

/-- A payload read out of the enum `y` (`getl`), lent; through a destructor
    type, as a field is (A2-drop.3a). -/
theorem out_getl {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {a b : Ty} (hty : E.ty.undtor = .sum a b) {o : Bool} {v : Val}
    (hv : m.st y = some ⟨o, some (.inl v)⟩) : RhsOut m Γ (projE y E a) (lendOf v) false := by
  have hok := Ty.ok_undtor (hi.tyok hy); rw [hty] at hok
  have hfl := Ty.ok_sum_flat hok
  replace hok := Ty.ok_sum hok
  refine out_comp hi hy hl (Ty.undtor_ne_int_of_sum hty) hv Child.inl (Top.inl (Top.refl _)) (.inl (.refl _)) (fun _ _ _ _ _ h => by cases h) hok.1 hfl.1
    (fun hw hvs hsh => ?_) (fun h => ?_)
  · have hw' := hw.undtor; rw [← ViewsOK.undtor_iff] at hvs; rw [← SharesOK.undtor_iff] at hsh
    rw [hty] at hw' hvs hsh; cases hw' with
    | inl ha => exact ⟨ha, fun s x hin => hvs s x (ViewIn.inl hin), hsh.inl⟩
  · rw [← valOK_undtor, hty] at h
    rcases valOK_sum.mp h with ⟨x, hx, h⟩ | ⟨x, hx, _⟩ <;> cases hx
    exact h

/-- …and `getr`. -/
theorem out_getr {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {a b : Ty} (hty : E.ty.undtor = .sum a b) {o : Bool} {v : Val}
    (hv : m.st y = some ⟨o, some (.inr v)⟩) : RhsOut m Γ (projE y E b) (lendOf v) false := by
  have hok := Ty.ok_undtor (hi.tyok hy); rw [hty] at hok
  have hfl := Ty.ok_sum_flat hok
  replace hok := Ty.ok_sum hok
  refine out_comp hi hy hl (Ty.undtor_ne_int_of_sum hty) hv Child.inr (Top.inr (Top.refl _)) (.inr (.refl _)) (fun _ _ _ _ _ h => by cases h) hok.2 hfl.2
    (fun hw hvs hsh => ?_) (fun h => ?_)
  · have hw' := hw.undtor; rw [← ViewsOK.undtor_iff] at hvs; rw [← SharesOK.undtor_iff] at hsh
    rw [hty] at hw' hvs hsh; cases hw' with
    | inr hb => exact ⟨hb, fun s x hin => hvs s x (ViewIn.inr hin), hsh.inr⟩
  · rw [← valOK_undtor, hty] at h
    rcases valOK_sum.mp h with ⟨x, hx, _⟩ | ⟨x, hx, h⟩ <;> cases hx
    exact h

/-! ### A3.1: shares

A share owns nothing: its payload is the block's, which owns its addresses
(`BlkOwn`). -/

/-- A3.1: an `arc` share's block (an `arc` block: Agora #837, only a read
    guard's names a view) holds the payload it carries, whose shares name
    blocks. -/
theorem MInv.arcBlk_shares {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {k : Nat} {t : Ty} {p : Val}
    (hk : ArcBlk (m.blk k) t p) (hw : WFv t p) : SharesOK m t p :=
  ((hi.blocks k _ (hk.arc_of_wfv hw)).2.2.1 p rfl).2

/-- A3.3, Agora #837: a read guard's block (a view, of the view's type) holds
    the payload it carries, whose shares name blocks. -/
theorem MInv.guardBlk_shares {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {k : Nat} {w : Ty} {p : Val}
    (hk : ArcBlk (m.blk k) (.rguard w) p) : SharesOK m (.prod (.lk w) w) p :=
  ((hi.blocks k _ hk.guard.1).2.2.1 p rfl).2

/-- A share's block, through the binding that holds the share (an owner, or
    a borrow of it). -/
theorem MInv.arc_val {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty = .arc t) {o : Bool} {k : Nat} {p : Val}
    (hv : m.st a = some ⟨o, some (.arc k p)⟩) :
    ArcBlk (m.blk k) t p ∧ WFv t p ∧ t.PayViews := by
  cases hos : E.mode.ownSlot with
  | true =>
    obtain ⟨T, hT, hwT, _⟩ := hi.own_val ha hl hos
    rw [hT] at hv; cases hv
    have hsh := hi.shares a E _ _ ha hT rfl rfl
    rw [hty] at hwT hsh
    cases hwT with
    | arc hwp hvf => exact ⟨hsh.here, hwp, hvf⟩
  | false =>
    obtain ⟨w, hw, hok⟩ := hi.bor_val ha hl hos (hi.noDyn _ _ ha)
    rw [hw] at hv; cases hv
    rw [hty] at hok
    cases hok with
    | arc hk hwp hvf => exact ⟨hk, hwp, hvf⟩

/-- A3.3, Agora #837: a read guard's block, through the binding that holds
    the guard (an owner, or a borrow of it): a view of the view's type. -/
theorem MInv.guard_val {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {w : Ty} (hty : E.ty = .rguard w) {o : Bool} {k : Nat} {p : Val}
    (hv : m.st a = some ⟨o, some (.arc k p)⟩) :
    ArcBlk (m.blk k) (.rguard w) p ∧ WFv (.prod (.lk w) w) p ∧ (Ty.prod (.lk w) w).holdsView = false := by
  cases hos : E.mode.ownSlot with
  | true =>
    obtain ⟨T, hT, hwT, _⟩ := hi.own_val ha hl hos
    rw [hT] at hv; cases hv
    have hsh := hi.shares a E _ _ ha hT rfl rfl
    rw [hty] at hwT hsh
    cases hwT with
    | rguard hwp hvf => exact ⟨hsh.guard, hwp, hvf⟩
  | false =>
    obtain ⟨w', hw, hok⟩ := hi.bor_val ha hl hos (hi.noDyn _ _ ha)
    rw [hw] at hv; cases hv
    rw [hty] at hok
    cases hok with
    | rguard hk hwp hvf => exact ⟨hk, hwp, hvf⟩

/-- A3.1, A3.3: what a share lends (`Ty.Lends`: an `Arc`'s payload, or a read
    guard's view), through the binding that holds the share: its block holds
    it, of its type, holding no view (AGORA-1179: or only its own), and its
    shares name blocks. -/
theorem MInv.lends_val {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty.Lends t) {o : Bool} {k : Nat} {p : Val}
    (hv : m.st a = some ⟨o, some (.arc k p)⟩) :
    (∃ bl, m.blk k = some bl ∧ bl.rd = p) ∧ SharesOK m t p ∧ WFv t p ∧ t.PayViews := by
  rcases hty with hty | ⟨w, hty, rfl⟩
  · obtain ⟨hk, hwp, hvf⟩ := hi.arc_val ha hl hty hv
    exact ⟨hk.rd, hi.arcBlk_shares hk hwp, hwp, hvf⟩
  · obtain ⟨hk, hwp, hvf⟩ := hi.guard_val ha hl hty hv
    exact ⟨hk.rd, hi.guardBlk_shares hk, hwp, .of_noView hvf⟩

/-- ... and the share itself: a live binding of type `arc t` holds one. -/
theorem MInv.arc_slot {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty = .arc t) :
    ∃ o k p, m.st a = some ⟨o, some (.arc k p)⟩ := by
  cases hos : E.mode.ownSlot with
  | true =>
    obtain ⟨T, hT, hwT, _⟩ := hi.own_val ha hl hos
    rw [hty] at hwT
    cases hwT; exact ⟨_, _, _, hT⟩
  | false =>
    obtain ⟨w, hw, hok⟩ := hi.bor_val ha hl hos (hi.noDyn _ _ ha)
    rw [hty] at hok
    cases hok; exact ⟨_, _, _, hw⟩

/-- A3.3, Agora #837: so does a live binding of a share that lends. -/
theorem MInv.lends_slot {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty.Lends t) :
    ∃ o k p, m.st a = some ⟨o, some (.arc k p)⟩ := by
  rcases hty with hty | ⟨w, hty, rfl⟩
  · exact hi.arc_slot ha hl hty
  · cases hos : E.mode.ownSlot with
    | true =>
      obtain ⟨T, hT, hwT, _⟩ := hi.own_val ha hl hos
      rw [hty] at hwT
      cases hwT; exact ⟨_, _, _, hT⟩
    | false =>
      obtain ⟨w, hw, hok⟩ := hi.bor_val ha hl hos (hi.noDyn _ _ ha)
      rw [hty] at hok
      cases hok; exact ⟨_, _, _, hw⟩

/-- A3.1: what lies in the payload of the share `a` holds lands through a
    share dependency of `a` (`derive a E .share`): `a`'s own if it is a
    root, which reaches memory (an owner, or a borrowed share, `RootNode`),
    or, for a borrow, one through what the share lands through. -/
theorem MInv.share_lands {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty.Lends t) {o : Bool} {k : Nat} {p : Val}
    (hv : m.st a = some ⟨o, some (.arc k p)⟩) (hk : ∃ bl, m.blk k = some bl ∧ bl.rd = p) {n : Val}
    (hs : Sub n p) :
    ∃ dep ∈ derive a E .share, Landed m dep n := by
  have hin : ∀ r, ShReach m r k → InPayOf m r n := by
    intro r hr; obtain ⟨bl, hbl, hrd⟩ := hk; exact ⟨k, bl, hbl, hrd ▸ hs, hr⟩
  have hsk : ShareIn k (.arc k p) := Or.inl ⟨some p, Sub.refl _⟩
  unfold derive
  cases hr : E.mode.isRoot with
  | true =>
    simp only [↓reduceIte, List.mem_singleton, exists_eq_left]
    have hrn : RootNode m a (.arc k p) := by
      cases o with
      | true => exact Or.inl ⟨_, hv, Top.refl _⟩
      | false => exact Or.inr (Or.inr (Or.inr (Or.inl ⟨_, k, some p, hv, Top.refl _, rfl⟩)))
    refine Or.inr ⟨by rcases hty with hty | ⟨_, hty, _⟩ <;> rw [hty] <;> rfl, ?_, hin a (.node hrn hsk)⟩
    cases o with
    | true => exact RootMem.own hv
    | false => exact Or.inr ⟨_, hrn⟩
  | false =>
    simp only [Bool.false_eq_true, ↓reduceIte, List.mem_map]
    have hm : E.mode = .bor := by cases hm : E.mode <;> simp_all [Mode.isRoot]
    obtain ⟨w, hw, hok⟩ := hi.bor_val ha hl (by rw [hm]; rfl) (by rw [hm]; decide)
    rw [hv] at hw; cases hw
    have hla : ∃ dep ∈ E.path, ArcLanded m dep (.arc k p) := by
      rcases hty with hty | ⟨_, hty, _⟩ <;> rw [hty] at hok
      · cases hok with
        | arc _ _ _ hla => exact hla
      · cases hok with
        | rguard _ _ _ hla => exact hla
    obtain ⟨dep, hd, hl'⟩ := hla
    refine ⟨_, ⟨dep, hd, rfl⟩, Or.inr ⟨?_, hl'.rootMem, hin dep.root (hl'.shReach hsk)⟩⟩
    show (comp dep.kind .share).viaPay = true
    have := hl'.notName
    cases hk : dep.kind <;> simp_all [comp, Kind.isName, Kind.viaPay]

/-- A share, owned: it holds nothing, and its block holds its payload. -/
theorem out_share {m : Mem} {Γ : Ctx} {t : Ty} {k : Nat} {p : Val} (htok : t.ok = true)
    (hvd : t.dtorFree = true ∨ t.dnest = true) (hng : t.hasGuard = false)
    (hvf : t.PayViews) (hfl : t.viewsFlat = true) (hwp : WFv t p) (hk : ArcBlk (m.blk k) t p) :
    RhsOut m Γ ⟨.arc t, .own, true, [], [], false, false, false, false⟩ (.arc k p) true where
  own := rfl
  mode := Or.inl rfl
  live := rfl
  tyok := by
    have h2 : (t.dtorFree || t.dnest) = true := by simpa [Bool.or_eq_true] using hvd
    obtain ⟨hf, hv | hd⟩ := hvf
    · simp [Ty.ok, htok, hf, hv, h2, hng, Ty.sliceFlat_of_flat hfl]
    · simp [Ty.ok, htok, hf, hd, hng, Ty.sliceFlat_of_flat hfl]
  wf _ r hr := by simp [roots, Entry.vdeps, Mode.ownSlot] at hr
  valOwn _ := ⟨rfl, .arc hwp hvf, ViewsOK.arc _ _ _,
    List.nodup_nil, fun _ h => (nomatch h), fun _ _ _ _ h => (nomatch h), fun _ _ _ h => (by cases h),
    fun _ h => (nomatch h)⟩
  valBor h := nomatch h
  names _ := DepsNamed.nil _
  held := NamesIn.nil _ rfl
  pkgs := PkgsOK.leaf (fun _ h => by cases h) (fun _ _ _ _ _ h => by cases h)
  shares _ u k' p' ha := by cases ha; exact hk
  pkgFree _ hn := absurd hn PkgNames.none_arc

/-- A3.3, Agora #837: a read guard, owned: it holds nothing, and its block
    (a view) holds its payload. -/
theorem out_guard {m : Mem} {Γ : Ctx} {w : Ty} {k : Nat} {p : Val} (htok : (Ty.rguard w).ok = true)
    (hvf : (Ty.prod (.lk w) w).holdsView = false) (hwp : WFv (.prod (.lk w) w) p)
    (hk : ArcBlk (m.blk k) (.rguard w) p) :
    RhsOut m Γ ⟨.rguard w, .own, true, [], [], false, false, false, false⟩ (.arc k p) true where
  own := rfl
  mode := Or.inl rfl
  live := rfl
  tyok := htok
  wf _ r hr := by simp [roots, Entry.vdeps, Mode.ownSlot] at hr
  valOwn _ := ⟨rfl, .rguard hwp hvf,
    ViewsOK.none (show (Ty.rguard w).holdsView = false by simpa [Ty.holdsView] using hvf) _ _,
    List.nodup_nil, fun _ h => (nomatch h), fun _ _ _ _ h => (nomatch h), fun _ _ _ h => (by cases h),
    fun _ h => (nomatch h)⟩
  valBor h := nomatch h
  names _ := DepsNamed.nil _
  held := NamesIn.nil _ rfl
  pkgs := PkgsOK.leaf (fun _ h => by cases h) (fun _ _ _ _ _ h => by cases h)
  shares _ u k' p' ha := by cases ha; exact hk
  pkgFree _ hn := absurd hn PkgNames.none_arc

/-- A3.2: a lock share, owned: it holds nothing, and its block is a lock
    block of its type. -/
theorem out_lkShare {m : Mem} {Γ : Ctx} {t : Ty} {k : Nat} (htok : t.ok = true)
    (hvd : t.lkPay = true) (hng : t.hasGuard = false)
    (hvf : t.holdsView = false) (hk : ∃ o, m.blk k = some ⟨t, .lock, o⟩) :
    RhsOut m Γ ⟨.lk t, .own, true, [], [], false, false, false, false⟩ (.lk k) true where
  own := rfl
  mode := Or.inl rfl
  live := rfl
  tyok := by simp [Ty.ok, htok, hvf, hvd, hng]
  wf _ r hr := by simp [roots, Entry.vdeps, Mode.ownSlot] at hr
  valOwn _ := ⟨rfl, .lk, ViewsOK.none (show (Ty.lk t).holdsView = false from hvf) _ _,
    List.nodup_nil, fun _ h => (nomatch h), fun _ _ _ _ h => (nomatch h), fun _ _ _ h => (by cases h),
    fun _ h => (nomatch h)⟩
  valBor h := nomatch h
  names _ := DepsNamed.nil _
  held := NamesIn.nil _ rfl
  pkgs := PkgsOK.leaf (fun _ h => by cases h) (fun _ _ _ _ _ h => by cases h)
  shares _ u k' p' ha := by cases ha; exact hk
  pkgFree _ hn := absurd hn PkgNames.none_lk

/-- A3.2: a lock share's block, through the binding that holds the share
    (an owner, or a borrow of it): a lock block of its type. -/
theorem MInv.lk_val {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty = .lk t) {o : Bool} {k : Nat}
    (hv : m.st a = some ⟨o, some (.lk k)⟩) : ∃ ob, m.blk k = some ⟨t, .lock, ob⟩ := by
  cases hos : E.mode.ownSlot with
  | true =>
    obtain ⟨T, hT, _, _⟩ := hi.own_val ha hl hos
    rw [hT] at hv; cases hv
    have hsh := hi.shares a E _ _ ha hT rfl rfl
    rw [hty] at hsh
    exact hsh.lk
  | false =>
    obtain ⟨w, hw, hok⟩ := hi.bor_val ha hl hos (hi.noDyn _ _ ha)
    rw [hw] at hv; cases hv
    rw [hty] at hok
    cases hok with
    | lk h => exact h

/-- ... and the share itself: a live binding of type `lk t` holds one. -/
theorem MInv.lk_slot {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty = .lk t) :
    ∃ o k, m.st a = some ⟨o, some (.lk k)⟩ := by
  cases hos : E.mode.ownSlot with
  | true =>
    obtain ⟨T, hT, hwT, _⟩ := hi.own_val ha hl hos
    rw [hty] at hwT
    cases hwT; exact ⟨_, _, hT⟩
  | false =>
    obtain ⟨w, hw, hok⟩ := hi.bor_val ha hl hos (hi.noDyn _ _ ha)
    rw [hty] at hok
    cases hok; exact ⟨_, _, hw⟩

/-- A3.2, `Locked_share a`: a new share of `a`'s lock block. -/
theorem out_lockClone {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty = .lk t) {o : Bool} {k : Nat}
    (hv : m.st a = some ⟨o, some (.lk k)⟩) :
    RhsOut m Γ ⟨.lk t, .own, true, [], [], false, false, false, false⟩ (.lk k) true := by
  have hk := hi.lk_val ha hl hty hv
  have hok := hi.tyok ha; rw [hty] at hok
  have hvd := Ty.ok_lk_pay hok
  have hng := Ty.ok_lk_guard hok
  replace hok := Ty.ok_lk hok
  exact out_lkShare hok.1 hvd hng (by simpa using hok.2) hk

/-- A3.5: a cell share, owned: it holds nothing, and names a lock block of
    its type. -/
theorem out_cellShare {m : Mem} {Γ : Ctx} {t : Ty} {k : Nat} (htok : t.ok = true)
    (hvd : t.lkPay = true) (hng : t.hasGuard = false)
    (hvf : t.holdsView = false) (hk : ∃ o, m.blk k = some ⟨t, .lock, o⟩) :
    RhsOut m Γ ⟨.cell t, .own, true, [], [], false, false, false, false⟩ (.cell k) true where
  own := rfl
  mode := Or.inl rfl
  live := rfl
  tyok := by simp [Ty.ok, htok, hvf, hvd, hng]
  wf _ r hr := by simp [roots, Entry.vdeps, Mode.ownSlot] at hr
  valOwn _ := ⟨rfl, .cell, ViewsOK.none (show (Ty.cell t).holdsView = false from hvf) _ _,
    List.nodup_nil, fun _ h => (nomatch h), fun _ _ _ _ h => (nomatch h), fun _ _ _ h => (by cases h),
    fun _ h => (nomatch h)⟩
  valBor h := nomatch h
  names _ := DepsNamed.nil _
  held := NamesIn.nil _ rfl
  pkgs := PkgsOK.leaf (fun _ h => by cases h) (fun _ _ _ _ _ h => by cases h)
  shares _ u k' p' ha := by cases ha; exact hk
  pkgFree _ hn := absurd hn PkgNames.none_cell

/-- A3.5: a cell share's block, through the binding that holds the share
    (A3.5's third cut: an owner, or a borrow of one, a lent cell share being
    the share): a lock block of its type. -/
theorem MInv.cell_val {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty = .cell t) {o : Bool} {k : Nat}
    (hv : m.st a = some ⟨o, some (.cell k)⟩) : ∃ ob, m.blk k = some ⟨t, .lock, ob⟩ := by
  cases hos : E.mode.ownSlot with
  | true =>
    obtain ⟨T, hT, _, _⟩ := hi.own_val ha hl hos
    rw [hT] at hv; cases hv
    have hsh := hi.shares a E _ _ ha hT rfl rfl
    rw [hty] at hsh
    exact hsh.cell
  | false =>
    obtain ⟨w, hw, hok⟩ := hi.bor_val ha hl hos (hi.noDyn _ _ ha)
    rw [hw] at hv; cases hv
    rw [hty] at hok
    cases hok with
    | cell h => exact h

/-- ... and the share itself: a live binding of type `cell t` holds one. -/
theorem MInv.cell_slot {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty = .cell t) :
    ∃ o k, m.st a = some ⟨o, some (.cell k)⟩ := by
  cases hos : E.mode.ownSlot with
  | true =>
    obtain ⟨T, hT, hwT, _⟩ := hi.own_val ha hl hos
    rw [hty] at hwT
    cases hwT; exact ⟨_, _, hT⟩
  | false =>
    obtain ⟨w, hw, hok⟩ := hi.bor_val ha hl hos (hi.noDyn _ _ ha)
    rw [hty] at hok
    cases hok; exact ⟨_, _, hw⟩

/-- A3.5, `PNCounter_share a`: a new share of `a`'s cell (A3.5's third cut:
    `a` an owner or a borrow, as the runtime copies a handle it was lent). -/
theorem out_cellClone {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty = .cell t) {o : Bool} {k : Nat}
    (hv : m.st a = some ⟨o, some (.cell k)⟩) :
    RhsOut m Γ ⟨.cell t, .own, true, [], [], false, false, false, false⟩ (.cell k) true := by
  have hk := hi.cell_val ha hl hty hv
  have hok := hi.tyok ha; rw [hty] at hok
  have hvd := Ty.ok_cell_pay hok
  have hng := Ty.ok_cell_guard hok
  replace hok := Ty.ok_cell hok
  exact out_cellShare hok.1 hvd hng (by simpa using hok.2) hk

/-- A3.6, a read of a module global: the share the store holds, of a block
    of the read's type (`GlobFits`); owned, it holds nothing. -/
theorem out_glob {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {t : Ty} (htok : t.ok = true) {v : Val}
    (hf : GlobFits m.blk t v) : RhsOut m Γ ⟨t, .own, true, [], [], false, false, false, false⟩ v true := by
  rcases hf with ⟨u, k, o, rfl, rfl, hk⟩ | ⟨u, k, p, rfl, rfl, hk⟩
  · have hvd := Ty.ok_lk_pay htok
    have hng := Ty.ok_lk_guard htok
    replace htok := Ty.ok_lk htok
    exact out_lkShare htok.1 hvd hng (by simpa using htok.2) ⟨o, hk⟩
  · have hng := Ty.ok_arc_guard htok
    have hk' := hk.arc (Ty.isGuard_of_hasGuard hng)
    obtain ⟨_, hvf, hpay, _⟩ := hi.blocks k _ hk'
    have hvd := Ty.ok_arc_dtor htok
    have hfl := Ty.ok_arc_flat htok
    replace htok := Ty.ok_arc htok
    exact out_share htok.1 hvd hng hvf.payViews hfl (hpay p rfl).1 hk

/-- A3.2/A3.5: the lock block a `withLock` checks out, through the share its
    binding holds (`Entry.lockOf`): a lock block of the payload's type. -/
theorem MInv.lockOf_val {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.lockOf t) {k : Nat} (hv : LockAt m a k) :
    ∃ ob, m.blk k = some ⟨t, .lock, ob⟩ := by
  obtain ⟨o, hv | hv⟩ := hv
  · rcases hty with hty | hty
    · exact hi.lk_val ha hl hty hv
    · obtain ⟨o', k', hk'⟩ := hi.cell_slot ha hl hty
      rw [hk'] at hv; cases hv
  · rcases hty with hty | hty
    · obtain ⟨o', k', hk'⟩ := hi.lk_slot ha hl hty
      rw [hk'] at hv; cases hv
    · exact hi.cell_val ha hl hty hv

/-- ... and the share: a live binding `lockOf t` holds one. -/
theorem MInv.lockOf_slot {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.lockOf t) : ∃ k, LockAt m a k := by
  rcases hty with hty | hty
  · obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    exact ⟨k, o, Or.inl hv⟩
  · obtain ⟨o, k, hv⟩ := hi.cell_slot ha hl hty
    exact ⟨k, o, Or.inr hv⟩

/-- `arc_clone a`: a new share of `a`'s block. -/
theorem out_arcClone {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty = .arc t) {o : Bool} {k : Nat} {p : Val}
    (hv : m.st a = some ⟨o, some (.arc k p)⟩) :
    RhsOut m Γ ⟨.arc t, .own, true, [], [], false, false, false, false⟩ (.arc k p) true := by
  obtain ⟨hk, hwp, hvf⟩ := hi.arc_val ha hl hty hv
  have hok := hi.tyok ha; rw [hty] at hok
  have hvd := Ty.ok_arc_dtor hok
  have hng := Ty.ok_arc_guard hok
  have hfl := Ty.ok_arc_flat hok
  replace hok := Ty.ok_arc hok
  exact out_share hok.1 hvd hng hvf hfl hwp hk

/-- AGORA-1319: a value of a `lent` type (`Ty.lentEnv`: numbers, views and
    `lent` packages, in structs and enums) holds no node: it owns no address. -/
theorem WFv.lent_noNode {τ : Ty} {v : Val} (h : WFv τ v) (hl : τ.lentEnv = true) :
    v.ids = [] ∧ ∀ u c d es, ¬ Sub (.node u c d es) v := by
  induction h with
  | int => exact ⟨rfl, fun _ _ _ _ hs => by cases hs⟩
  | view => exact ⟨rfl, fun _ _ _ _ hs => by cases hs⟩
  | node => simp [Ty.lentEnv] at hl
  | pair _ _ iha ihb =>
    simp only [Ty.lentEnv, Bool.and_eq_true] at hl
    obtain ⟨ha1, ha2⟩ := iha hl.1
    obtain ⟨hb1, hb2⟩ := ihb hl.2
    refine ⟨by simp [Val.ids, ha1, hb1], fun u c d es hs => ?_⟩
    cases hs with
    | fst hs => exact ha2 u c d es hs
    | snd hs => exact hb2 u c d es hs
  | inl _ ih =>
    simp only [Ty.lentEnv, Bool.and_eq_true] at hl
    obtain ⟨h1, h2⟩ := ih hl.1
    exact ⟨by simp [Val.ids, h1], fun u c d es hs => by cases hs with | inl hs => exact h2 u c d es hs⟩
  | inr _ ih =>
    simp only [Ty.lentEnv, Bool.and_eq_true] at hl
    obtain ⟨h1, h2⟩ := ih hl.2
    exact ⟨by simp [Val.ids, h1], fun u c d es hs => by cases hs with | inr hs => exact h2 u c d es hs⟩
  | @pkg fs te ms q v cs _ hq ih =>
    have hql : q = .lent := by simpa [Ty.lentEnv] using hl
    subst hql
    obtain ⟨h1, h2⟩ := ih hq.lent
    exact ⟨by simp [Val.ids, h1], fun u c d es hs => by cases hs with | pkg hs => exact h2 u c d es hs⟩
  | arc => simp [Ty.lentEnv] at hl
  | lk => simp [Ty.lentEnv] at hl
  | cell => simp [Ty.lentEnv] at hl
  | dtor => simp [Ty.lentEnv] at hl
  | rguard => simp [Ty.lentEnv] at hl
  | mus => simp [Ty.lentEnv] at hl
  | mup => simp [Ty.lentEnv] at hl

/-- AGORA-1319: `dup y`, a copy of the owned `lent` package `y`: an owner of
    the same value, which owns no address (`WFv.lent_noNode`), so no address
    gets a second owner; it holds what `y` holds, and every fact of `y`'s
    slot (its views, names, shares, packages) is the copy's. -/
theorem out_dup {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {ms : List Nat} (hty : E.ty = .fn ms .lent) (hm : E.mode = .own)
    {v : Val} (hv : m.st y = some ⟨true, some v⟩) :
    RhsOut m Γ ⟨.fn ms .lent, .own, true, [], E.held, false, false, false, false⟩ v true := by
  have hos : E.mode.ownSlot = true := by rw [hm]; rfl
  obtain ⟨T, hT, hw, hvok⟩ := hi.own_val hy hl hos
  rw [hT] at hv; cases hv
  rw [hty] at hw hvok
  obtain ⟨hids, hnode⟩ := hw.lent_noNode rfl
  have hnint : E.ty ≠ .int := by rw [hty]; simp
  have hvd : (⟨.fn ms .lent, .own, true, [], E.held, false, false, false, false⟩ : Entry).vdeps = E.vdeps := by
    simp [Entry.vdeps, hm, Mode.ownSlot]
  exact
    { own := rfl
      mode := .inl rfl
      live := rfl
      tyok := by have := hi.tyok hy; rwa [hty] at this
      wf := fun _ r hr => by
        rw [hvd] at hr; exact hi.wf y E hy hl (Or.inl hnint) r hr
      valOwn := fun _ => by
        refine ⟨rfl, hw, hvok, ?_, ?_, ?_, ?_, ?_⟩
        · rw [hids]; exact List.nodup_nil
        · intro i hi'; rw [hids] at hi'; cases hi'
        · intro _ _ _ i hi'; rw [hids] at hi'; cases hi'
        · intro _ _ _ _ _ _ _ hs; exact hnode _ _ _ _ hs
        · intro i hi'; rw [hids] at hi'; cases hi'
      valBor := fun h => by cases h
      names := fun _ => by
        have h := hi.names y E hy hl (Or.inl hnint)
        unfold NameOK at h ⊢; rw [hvd]; exact h
      held := hi.held y E _ v hy hl hT rfl
      pkgs := hi.pkgs y _ v hT rfl
      shares := fun _ => by
        have h := hi.shares y E _ v hy hT rfl rfl
        rwa [hty] at h
      pkgFree := fun i hn => by
        refine hi.pkgFree y E _ _ hy (Or.inl hl) hT i ?_
        rcases hn with ⟨hmo, _⟩ | ⟨hmo, _⟩ | ⟨hmo, _⟩ | ⟨_, hc, hsv⟩
        · rcases hmo with h | h <;> cases h
        · rcases hmo with h | h <;> cases h
        · rcases hmo with h | h <;> cases h
        · exact Or.inr (Or.inr (Or.inr ⟨hos, hc, hsv⟩)) }

/-- `arc_get a`: the payload, lent through a share of `a` (`getE`). Every
    handle in it lands in the block's payload through that share
    (`MInv.share_lands`); it holds no view and no closure. -/
theorem out_arcGet {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {a : Var} {E : Entry} (ha : Γ a = some E)
    (hl : E.live = true) {t : Ty} (hty : E.ty.Lends t) (hvf : t.holdsView = false) (_hfn : t.hasFn = false)
    {o : Bool} {k : Nat} {p : Val} (hv : m.st a = some ⟨o, some (.arc k p)⟩) :
    RhsOut m Γ (getE a E t) (lendOf p) false := by
  obtain ⟨hk, hsh, hwp, _⟩ := hi.lends_val ha hl hty hv
  have htok : t.ok = true := by
    have hok := hi.tyok ha
    rcases hty with hty | ⟨w, hty, rfl⟩ <;> rw [hty] at hok
    · exact (Ty.ok_arc hok).1
    · exact (Ty.ok_rguard_view hok).1
  have hnint : E.ty ≠ .int := by rcases hty with hty | ⟨_, hty, _⟩ <;> rw [hty] <;> simp
  have hpk : PkgsOK p := hwp.pkgsOK_noView hvf
  have key : ValOK m t (lendOf p) (derive a E .share) E.held :=
    lend_valOK hwp hpk (fun _ hs => hi.share_lands ha hl hty hv hk hs) hi.noCellPay
      (ViewsOK.none hvf _ _) (NamesIn.nil _ (hwp.names_nil hvf)) hsh
      (fun s hs => by rw [hs] at hvf; simp [Ty.holdsView] at hvf) (ElemViews.of_flat hwp (Ty.viewsFlat_of_noView hvf))
  have hint : t = .int ∨ getE a E t = ⟨t, .bor, true, derive a E .share, E.held, false, false, false, false⟩ := by
    cases t <;> simp [getE]
  rcases hint with rfl | heq
  · obtain ⟨n, hn⟩ := valOK_int.mp key
    simp only [getE]; rw [hn]; exact intE_out n
  · rw [heq]
    refine ⟨rfl, Or.inr rfl, rfl, htok, fun _ r hr => ?_, fun h => (by cases h), fun _ => key,
      fun _ => by
        have h := hi.names a E ha hl (Or.inl hnint)
        show DepsNamed Γ (derive a E .share ++ E.held)
        exact (derive_named h rfl).append h.held,
      NamesIn.noView hwp hvf _, hpk.lendOf, (fun h => nomatch h), fun i hn => ?_⟩
    rotate_left
    · -- AGORA-901: what is lent of a payload lies in no owned tree
      obtain ⟨bl, hbl, hrd⟩ := hk
      have hp : InPay m p := ⟨k, bl, hbl, hrd ▸ Sub.refl _⟩
      exact lend_pkgNames (E' := ⟨t, .bor, true, derive a E .share, E.held, false, false, false, false⟩) hi.heap
        (Or.inr hp) (fun _ => hwp.noHref) rfl
        (fun _ ⟨c', hb⟩ => PkgFreeAt.of_notOwned (bare_lend_ids p (fun _ => hwp.noHref) hb)
          fun r T hT hiT => hi.heap.notPay hT hiT
            (hp.payAddr hi.heap c' (bare_lend_ids p (fun _ => hwp.noHref) hb)))
        (fun _ i o l hv => absurd hv (hwp.noView hvf))
        (fun _ i o l he => by subst he; rw [hwp.view_holdsView] at hvf; cases hvf)
        (fun _ d1 o' l' he => by subst he; rw [hwp.view_holdsView] at hvf; cases hvf) hn
    rw [bor_vdeps _ rfl] at hr
    exact wf_append (wf_derive hi ha hl hnint _) (wf_held hi ha hl hnint) r hr

theorem rhs_new {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {t : Ty} (ht : (Ty.vec t).ok = true)
    {es : List Val} (hes : NewEls t es) :
    let m1 : Mem := { m with alloc := upd (upd m.alloc m.nid true) (m.nid + 1) true, nid := m.nid + 2 }
    RhsPost m m1 Γ Γ F ∧ RhsOut m1 Γ ⟨.vec t, .own, true, [], [], false, false, false, false⟩ (.node t m.nid (m.nid + 1) es) true := by
  intro m1
  have hids := hes.ids
  have hint : ∀ e ∈ es, ∃ k, e = .int k := fun e he => by
    rcases hes with rfl | ⟨_, h⟩
    · simp at he
    · exact h e he
  have hwfe : ∀ e ∈ es, WFv t e := fun e he => by
    rcases hes with rfl | ⟨rfl, h⟩
    · simp at he
    · obtain ⟨k, rfl⟩ := h e he; exact .int
  have hold : ∀ o U, OwnedAt m o U → ∀ i ∈ U.ids, m1.alloc i = m.alloc i := by
    intro o U hU i hi'
    have hlt := (hi.heap.alloc o U hU i hi').2
    show upd (upd m.alloc m.nid true) (m.nid + 1) true i = m.alloc i
    rw [upd_ne _ _ (by omega), upd_ne _ _ (by omega)]
  have hheap : HeapOK m1 :=
    { nodup := fun o U hU => hi.heap.nodup o U hU
      disj := fun o1 o2 U1 U2 hne h1 h2 => hi.heap.disj o1 o2 U1 U2 hne h1 h2
      alloc := fun o U hU i hi' => by
        obtain ⟨ha, hlt⟩ := hi.heap.alloc o U hU i hi'
        exact ⟨by rw [hold o U hU i hi']; exact ha, by show i < m.nid + 2; omega⟩
      blk := hi.heap.blk.frame rfl (by show m.nid ≤ m.nid + 2; omega) (fun i hi' => by
          have hlt := (hi.heap.payAlloc hi').2
          show upd (upd m.alloc m.nid true) (m.nid + 1) true i = m.alloc i
          rw [upd_ne _ _ (by omega), upd_ne _ _ (by omega)])
        (fun o U hU i hi' => hi.heap.notPay hU hi')
      views := hi.heap.views }
  refine ⟨⟨hi.of_st rfl hheap (Nat.le_refl _), rfl, by show m.nid ≤ m.nid + 2; omega, fun _ => rfl, fun _ _ => rfl,
    fun _ _ h _ => h, fun _ => rfl, fun x E1 h => ⟨E1, h, rfl, rfl⟩, DKeep.refl _ _, BlkLe.refl _⟩, ?_⟩
  refine ⟨rfl, Or.inl rfl, rfl, ht, fun _ r hr => by simp [roots, Entry.vdeps, Mode.ownSlot] at hr,
    fun _ => ⟨rfl, WFv.node hwfe, fun s v hin => ?_, ?_, ?_, ?_, ?_, ?_⟩,
    (fun h => by cases h), (fun _ _ hd => by cases hd), NamesIn.nil _ (by simp only [Val.names]; exact namesL_ints hint),
    (fun fs te ms e cs hs => by
      rcases hs.cases' with h | ⟨e', hc, hsub⟩
      · cases h
      · cases hc with
        | elem he =>
          obtain ⟨_, rfl⟩ := hint _ he
          rcases hsub.cases' with h2 | ⟨_, hc2, _⟩
          · cases h2
          · cases hc2),
    (fun _ u k p ha => by
      cases ha with
      | child he rest => obtain ⟨rfl, _, rfl⟩ := hes.elem he; cases rest),
    fun i hn => ?_⟩
  rotate_right
  · obtain ⟨_, o, l, hs⟩ := hn.own rfl
    cases hs with | child he hv => obtain ⟨rfl, _, rfl⟩ := hes.elem he; cases hv
  · cases hin with | child he hv => obtain ⟨rfl, _, rfl⟩ := hes.elem he; cases hv
  · simp [hids]
  · intro i hi'
    simp only [ids_node, hids, List.mem_cons, List.not_mem_nil, or_false] at hi'
    show upd (upd m.alloc m.nid true) (m.nid + 1) true i = true ∧ i < m.nid + 2
    rcases hi' with rfl | rfl
    · rw [upd_ne _ _ (by omega)]; simp
    · simp
  · intro x U hU i hi' hiU
    have hlt := (hi.heap.alloc x U hU i hiU).2
    simp only [ids_node, hids, List.mem_cons, List.not_mem_nil, or_false] at hi'
    rcases hi' with rfl | rfl <;> omega
  · intro d o l hs
    rcases hs.cases' with h | ⟨e, hc, _⟩
    · cases h
    · cases hc with
      | elem he =>
        obtain ⟨_, _, rfl⟩ := hes.elem he
        rename_i hsub
        rcases hsub.cases' with h2 | ⟨_, hc2, _⟩
        · cases h2
        · cases hc2
  · intro i hi' hp
    have hlt := (hi.heap.payAlloc hp).2
    simp only [ids_node, hids, List.mem_cons, List.not_mem_nil, or_false] at hi'
    rcases hi' with rfl | rfl <;> omega

/-- AGORA-901: a value moved out of its owner names what it named there:
    the views its tree stores, now through the new binding, which holds what
    the owner held. -/
theorem move_pkgFree {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {v : Val} (hy : Γ y = some E) (hl : E.live = true) (hos : E.mode.ownSlot = true)
    (hyF : y ∉ F)
    (hmn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none → d.root ≠ y)
    (hT : m.st y = some ⟨true, some v⟩) :
    ∀ i, PkgNames (m.set y ⟨true, none⟩) (setE (kill .replace false y Γ) y { E with live := false, dtor := false })
      ⟨E.ty, .own, true, [], E.held, false, false, false, false⟩ v i → PkgFreeId (m.set y ⟨true, none⟩) i := by
  intro i hn
  have hrb : E.mode ≠ .rootb := fun h => by rw [h] at hos; cases hos
  obtain ⟨hc, o, l, hs⟩ := hn.own rfl
  have hc0 : CleanDeps Γ E.held := hc.mono
    (Clean.of_change (e := .replace) (hv := false) (ox := some { E with live := false, dtor := false })
      hanch hy hyF (fun p E hp hpm d hd hb _ => hmn p E hp hpm d hd hb) hrb (fun E' h => by cases h; rfl))
  have h0 := hi.pkgFree y E true v hy (Or.inl hl) hT i (Or.inr (Or.inr (Or.inr ⟨hos, hc0, o, l, hs⟩)))
  exact h0.frame (x := y) (fun o ho => by simp [upd_ne _ _ ho]) (fun T' hT' => by simp at hT')

/-- AGORA-1187: what an owner's move gives, typed at the recursive type `σ`
    its type folds into: the same tree (`WFv.mus`), viewing and sharing
    what it did (`ViewsOK.undtor_iff`, `SharesOK.undtor_iff`). -/
theorem RhsOut.fold {m1 : Mem} {Γ1 : Ctx} {τ σ : Ty} {H : List Dep} {v : Val}
    (h : RhsOut m1 Γ1 ⟨τ, .own, true, [], H, false, false, false, false⟩ v true)
    (hmu : σ.isMu = true) (hok : σ.ok = true) (hu : σ.undtor = τ) :
    RhsOut m1 Γ1 ⟨σ, .own, true, [], H, false, false, false, false⟩ v true := by
  have hτ : τ ≠ .int := by
    cases σ <;> simp [Ty.isMu] at hmu <;> subst hu <;> simp [Ty.undtor]
  have hσ : σ ≠ .int := by cases σ <;> simp [Ty.isMu] at hmu ⊢
  have hw : ∀ {v : Val}, WFv τ v → WFv σ v := fun hw => by
    cases σ <;> simp [Ty.isMu] at hmu
    · exact .mus (hu ▸ hw)
    · exact .mup (hu ▸ hw)
  obtain ⟨hown, hmode, hlive, _, hwf, hval, _, hnames, hheld, hpkgs, hsh, hpf⟩ := h
  refine ⟨hown, hmode, hlive, hok, fun _ => hwf hτ, fun hm => ?_, fun hm => (by cases hm),
    fun _ => hnames (Or.inl hτ), hheld, hpkgs, fun ho => ?_, hpf⟩
  · obtain ⟨_, hwv, hvs, rest⟩ := hval hm
    refine ⟨by cases σ <;> simp_all [Ty.isMu, Ty.owning], hw hwv, ?_, rest⟩
    rw [← ViewsOK.undtor_iff, hu]; exact hvs
  · rw [← SharesOK.undtor_iff, hu]; exact hsh ho

/-- The move out of `y`: what holds after it, whatever `y`'s tree views
    (`OwnFree` is asked only of what is moved where it is read, `rhs_move'`). -/
theorem rhs_move_post {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {v : Val} (hy : Γ y = some E) (hl : E.live = true) (hos : E.mode.ownSlot = true)
    (hyF : y ∉ F)
    (hmn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none → d.root ≠ y)
    (hhs : HeldSpared Γ .replace false y) (hv : m.st y = some ⟨true, some v⟩)
    (hds : DtorSafe Γ .replace false y) :
    RhsPost m (m.set y ⟨true, none⟩) Γ (setE (kill .replace false y Γ) y { E with live := false, dtor := false }) F := by
  have hrb : E.mode ≠ .rootb := fun h => by rw [h] at hos; cases hos
  obtain ⟨T, hT, hwT, hvsT⟩ := hi.own_val hy hl hos
  rw [hT] at hv; cases hv
  obtain ⟨sl, hsl, hok, hslot⟩ := hi.slotS y E hy (hi.noDyn y E hy)
  obtain ⟨_, hown, _⟩ := hslot
  obtain ⟨hvec, _, _⟩ := hown hos
  have hst : ∀ o, o ≠ y → (m.set y ⟨true, none⟩).st o = m.st o := fun o ho => by simp [upd_ne _ _ ho]
  have hheap : HeapOK (m.set y ⟨true, none⟩) := hi.heap.without hT (m.set y ⟨true, none⟩) (fun o U hU => by
      rcases ownedAt_set.mp hU with ⟨_, h⟩ | h
      · cases h
      · exact h) (fun _ _ => rfl) (Nat.le_refl _)
  have hinv : MInv (m.set y ⟨true, none⟩) (setE (kill .replace false y Γ) y { E with live := false, dtor := false }) := by
    refine hi.change hanch hy hyF (fun p E hp hpm d hd hb _ => hmn p E hp hpm d hd hb) hhs
      hrb hst hheap rfl
      (fun k hk => by cases k <;> simp [Eff.kills] at hk) ?_ hds (fun h => by cases h) (by simp)
      (fun h => absurd rfl h) (PkgKeep.noval hi hst (by simp)) (fun T h => by simp at h)
    refine ⟨⟨true, none⟩, by simp, hok, ⟨by simp [hos], fun _ => ⟨hvec, fun T h => by simp at h,
      fun h => by simp at h⟩, fun h => by simp at h⟩, rfl, fun h => by simp at h, rfl,
      fun h => by simp at h, fun h => by simp at h, fun T h => by simp at h, fun hd _ hn dep hdd hnm => ?_,
      fun h => by simp at h, fun hd => hi.wf.view y E hy hd, ArmOK.of_none rfl, fun _ T h => by simp at h,
      FreshE.of_ownSlot hos, fun _ T h => by simp at h, fun h => by simp at h⟩
    obtain ⟨Er, hEr, hroot⟩ := hi.wf.dtor y E hy hd hos (Or.inl hn) dep hdd hnm
    by_cases hry : dep.root = y
    · exact Or.inl ⟨hry, Mode.isRoot_of_ownSlot hos⟩
    · exact Or.inr ⟨hry, killE .replace false y Er, by simp [A2.kill, hEr],
        by rw [killE_mode]; exact hroot⟩
  refine ⟨hinv, rfl, Nat.le_refl _, fun x => ?_, fun x hx => hst x (fun h => hyF (h ▸ hx)), ?_, ?_, ?_,
    ((DKeep.refl Γ []).kill .replace false y).setE (fun hd hos hn _ => ⟨E, hy, hd, hos, hn, fun _ h _ => h⟩),
    BlkLe.refl _⟩
  · by_cases hxy : x = y
    · subst hxy; simp [hT]
    · rw [hst x hxy]
  · intro p Ep hp hpm
    have hpy : p ≠ y := fun h => by subst h; rw [hy] at hp; cases hp; exact hrb hpm
    simp only [setE, upd_ne _ _ hpy, kill, hp, Option.map_some]
    rw [killE_rootb hanch hyF _ _ (fun p E hp hpm d hd hb _ => hmn p E hp hpm d hd hb) hhs hp hpm]
  · intro x
    by_cases hxy : x = y
    · subst hxy; simp [setE, hy]
    · simp only [setE, upd_ne _ _ hxy, kill]; cases Γ x <;> rfl
  · intro x E1 h
    by_cases hxy : x = y
    · subst hxy; simp only [setE, upd_same, Option.some.injEq] at h; subst h
      exact ⟨E, hy, rfl, rfl⟩
    · simp only [setE, upd_ne _ _ hxy, kill] at h
      cases hE : Γ x with
      | none => rw [hE] at h; cases h
      | some E0 => rw [hE] at h; cases h; exact ⟨E0, rfl, killE_mode .., killE_ty ..⟩

theorem rhs_move' {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {v : Val} (hy : Γ y = some E) (hl : E.live = true) (hos : E.mode.ownSlot = true)
    (hyF : y ∉ F)
    (hmn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none → d.root ≠ y)
    (hhs : HeldSpared Γ .replace false y) (hv : m.st y = some ⟨true, some v⟩)
    (hds : DtorSafe Γ .replace false y) (hof : OwnFree y E) :
    RhsPost m (m.set y ⟨true, none⟩) Γ (setE (kill .replace false y Γ) y { E with live := false, dtor := false }) F ∧
    RhsOut (m.set y ⟨true, none⟩) (setE (kill .replace false y Γ) y { E with live := false, dtor := false })
      ⟨E.ty, .own, true, [], E.held, false, false, false, false⟩ v true := by
  refine ⟨rhs_move_post hi hanch hy hl hos hyF hmn hhs hv hds, ?_⟩
  obtain ⟨T, hT, hwT, hvsT⟩ := hi.own_val hy hl hos
  rw [hT] at hv; cases hv
  obtain ⟨sl, hsl, hok, hslot⟩ := hi.slotS y E hy (hi.noDyn y E hy)
  obtain ⟨_, hown, _⟩ := hslot
  obtain ⟨hvec, _, _⟩ := hown hos
  have hst : ∀ o, o ≠ y → (m.set y ⟨true, none⟩).st o = m.st o := fun o ho => by simp [upd_ne _ _ ho]
  have hnint' : E.ty ≠ .int := fun h => by rw [h] at hvec; cases hvec
  refine ⟨rfl, Or.inl rfl, rfl, hi.tyok (E := E) hy, fun hn r hr => ?_, fun _ => ⟨hvec, hwT, ?_, ?_, ?_, ?_,
    hi.selfOwn y E v hy hT (Or.inl ⟨hl, hof⟩), fun i hi' => hi.heap.notPay hT hi'⟩, (fun h => by cases h),
    fun _ => (hi.names y E hy hl (Or.inl hnint')).transport (fun r Er hrE hr hl' hh' ho' => ?_)
      (fun _ hd => List.mem_append_right _ hd),
    hi.held y E _ v hy hl hT rfl, hi.pkgs y _ v hT rfl, fun _ => (hi.shares y E _ v hy hT rfl rfl).of_blk rfl,
    move_pkgFree hi hanch hy hl hos hyF hmn hT⟩
  rotate_left 5
  · by_cases hry : r = y
    · subst hry; rw [hy] at hr; cases hr
      simp [Entry.vdeps, roots, hh'] at hrE
    · exact ⟨Er, by simp [setE, upd_ne _ _ hry, kill, hr, killE_nil (root_vdeps ho' hh')], hl', hh', rfl, rfl⟩
  · have hr' : r ∈ roots E.held := by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr
    obtain ⟨Er, hEr, hroot⟩ := wf_held hi hy hl hn r hr'
    by_cases hry : r = y
    · subst hry; exact ⟨{ E with live := false, dtor := false }, by simp [setE], by
        show E.mode.isRoot = true; revert hos; cases E.mode <;> simp [Mode.isRoot, Mode.ownSlot]⟩
    · exact ⟨killE .replace false y Er, by simp [setE, upd_ne _ _ hry, kill, hEr],
        by rw [killE_mode]; exact hroot⟩
  · refine hvsT.keep_noSelf (fun s w h => h) (hi.held_ne (E := E) hy hl hnint' hof) (fun dep hd hne => ?_)
    obtain ⟨Er, hEr, hroot⟩ := wf_held hi hy hl hnint' dep.root (List.mem_map_of_mem hd)
    exact (rootKeep_frame hi hanch (fun o ho => hst o (fun h => hyF (h ▸ ho))) hEr hroot
      (hst _ hne)).vkeep
  · exact hi.heap.nodup y v hT
  · exact fun i hi' => hi.heap.alloc y v hT i hi'
  · intro x U hU i hi' hiU
    rcases ownedAt_set.mp hU with ⟨_, h⟩ | ⟨hxy, h⟩
    · cases h
    · exact hi.heap.disj y x v U (Ne.symm hxy) hT h i hi' hiU

theorem rhs_move {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {v : Val} (hy : Γ y = some E) (hl : E.live = true) (hm : E.mode = .own)
    (hyF : y ∉ F)
    (hmn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none → d.root ≠ y)
    (hhs : HeldSpared Γ .replace false y) (hv : m.st y = some ⟨true, some v⟩)
    (hds : DtorSafe Γ .replace false y) (hof : OwnFree y E) :
    RhsPost m (m.set y ⟨true, none⟩) Γ (setE (kill .replace false y Γ) y { E with live := false, dtor := false }) F ∧
    RhsOut (m.set y ⟨true, none⟩) (setE (kill .replace false y Γ) y { E with live := false, dtor := false })
      ⟨E.ty, .own, true, [], E.held, false, false, false, false⟩ v true :=
  rhs_move' hi hanch hy hl (by rw [hm]; rfl) hyF hmn hhs hv hds hof

theorem kill_eq_upd {Γ : Ctx} {y : Var} {E : Entry} (hy : Γ y = some E) (e : Eff) (hv : Bool) :
    kill e hv y Γ = upd (kill e hv y Γ) y (some (killE e hv y E)) := by
  funext v
  by_cases h : v = y
  · subst h; simp [kill, hy]
  · simp [upd_ne _ _ h]

theorem kill_dom {Γ : Ctx} (e : Eff) (hv : Bool) (y x : Var) :
    (kill e hv y Γ x).isSome = (Γ x).isSome := by
  simp only [kill]; cases Γ x <;> rfl

theorem kill_cmode {Γ : Ctx} {e : Eff} {hv : Bool} {y x : Var} {E1 : Entry}
    (h : kill e hv y Γ x = some E1) : ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode ∧ E1.ty = E0.ty := by
  simp only [kill] at h
  cases hE : Γ x with
  | none => rw [hE] at h; cases h
  | some E0 => rw [hE] at h; cases h; exact ⟨E0, rfl, killE_mode .., killE_ty ..⟩

theorem kill_root {Γ : Ctx} {e : Eff} {hv : Bool} {y r : Var} {Er : Entry} (h : Γ r = some Er)
    (hroot : Er.mode.isRoot = true) : ∃ E', kill e hv y Γ r = some E' ∧ E'.mode.isRoot = true :=
  ⟨killE e hv y Er, by simp [kill, h], by rw [killE_mode]; exact hroot⟩

/-- Dropping elements keeps a tree from viewing itself. -/
theorem SelfFree.shrink {t : Ty} {c d : Nat} {es es' : List Val} (hsf : SelfFree (.node t c d es'))
    (hsub : ∀ e ∈ es, e ∈ es') : SelfFree (.node t c d es) := by
  intro d0 o l hv u c0 es0 hn
  have lift : ∀ {w : Val}, Sub w (.node t c d es) → w = .node t c d es ∨ Sub w (.node t c d es') := by
    intro w hw
    rcases hw.cases' with h | ⟨e, hc, hs⟩
    · exact Or.inl h
    · cases hc with | elem he => exact Or.inr (Sub.child (hsub e he) hs)
  rcases lift hv with h | hv'
  · cases h
  rcases lift hn with h | hn'
  · cases h; exact hsf _ o l hv' t c es' (Sub.refl _)
  · exact hsf d0 o l hv' u c0 es0 hn'

/-! ### The elements of an owned `Vec` in another order

(Moved here from `A2/Elem.lean` for A2-drop.3b: the drain's `vec_remove v
0` is a `vec_pop` of element 0 moved to the end, `rhs_remove`.) An
owner's tree is read by membership, whatever the order of a node's
elements, so permuting them keeps `HeapOK`, `Covers` and `MInv`
(`MInv.perm`). -/

/-! ### Lists in another order -/

theorem idsL_perm {es es' : List Val} (h : es.Perm es') : (idsL es).Perm (idsL es') := by
  induction h with
  | nil => exact List.Perm.refl _
  | cons _ _ ih => simp only [idsL_cons]; exact ih.append_left _
  | swap a b l =>
    simp only [idsL_cons, ← List.append_assoc]
    exact List.perm_append_comm.append_right _
  | trans _ _ ih1 ih2 => exact ih1.trans ih2

theorem namesL_perm {es es' : List Val} (h : es.Perm es') : (namesL es).Perm (namesL es') := by
  induction h with
  | nil => exact List.Perm.refl _
  | cons _ _ ih => simp only [namesL]; exact ih.append_left _
  | swap a b l =>
    simp only [namesL, ← List.append_assoc]
    exact List.perm_append_comm.append_right _
  | trans _ _ ih1 ih2 => exact ih1.trans ih2

/-- What lies strictly inside a node lies inside it with its elements in any
    order. -/
theorem Sub.perm {t : Ty} {c d : Nat} {es es' : List Val} (h : es.Perm es') {w : Val}
    (hw : Sub w (.node t c d es')) : w = .node t c d es' ∨ Sub w (.node t c d es) := by
  rcases hw.cases' with h0 | ⟨e, hc, hs⟩
  · exact Or.inl h0
  · cases hc with | elem he => exact Or.inr (Sub.child (h.symm.subset he) hs)

theorem ViewIn.perm {τ t : Ty} {c d : Nat} {es es' : List Val} (h : es.Perm es') {s : Ty} {v : Val}
    (hv : ViewIn τ (.node t c d es') s v) : ViewIn τ (.node t c d es) s v := by
  generalize hn : Val.node t c d es' = n at hv
  induction hv with
  | child he hin => cases hn; exact ViewIn.child (h.symm.subset he) hin
  | dtor _ ih => exact .dtor (ih hn)
  | mus _ ih => mu_ih; exact .mus (ih hn)
  | mup _ ih => mu_ih; exact .mup (ih hn)
  | _ => cases hn

theorem ViewsOK.perm {m : Mem} {τ t : Ty} {c d : Nat} {es es' : List Val} {H : List Dep}
    (h : es.Perm es') (hv : ViewsOK m τ (.node t c d es) H) : ViewsOK m τ (.node t c d es') H :=
  fun s v hin => hv s v (hin.perm h)

theorem NamesIn.perm {t : Ty} {c d : Nat} {es es' : List Val} {H : List Dep} (h : es.Perm es')
    (hn : NamesIn (.node t c d es) H) : NamesIn (.node t c d es') H := fun c' hc => by
  simp only [Val.names] at hc
  exact hn c' (by simp only [Val.names]; exact (namesL_perm h).symm.subset hc)

theorem PkgsOK.perm {t : Ty} {c d : Nat} {es es' : List Val} (h : es.Perm es')
    (hp : PkgsOK (.node t c d es)) : PkgsOK (.node t c d es') := by
  intro fs te ms e cs hs
  rcases hs.perm h with h0 | h0
  · cases h0
  · exact hp fs te ms e cs h0

theorem SharesOK.perm {m m' : Mem} {τ t : Ty} {c d : Nat} {es es' : List Val} (h : es.Perm es')
    (hs : SharesOK m (.vec τ) (.node t c d es)) (hb : m'.blk = m.blk) :
    SharesOK m' (.vec τ) (.node t c d es') :=
  hs.node_mem (fun _ he => Or.inl (h.symm.subset he)) hb

theorem WFv.perm {τ t : Ty} {c d : Nat} {es es' : List Val} (h : es.Perm es')
    (hw : WFv τ (.node t c d es)) : WFv τ (.node t c d es') := by
  cases hw with
  | node hes => exact WFv.node fun e he => hes e (h.symm.subset he)
  | dtor hs hw' => cases hw' <;> cases hs
  | mus hw' => cases hw'
  | mup hw' => cases hw'

theorem SelfFree.perm {t : Ty} {c d : Nat} {es es' : List Val} (h : es.Perm es')
    (hs : SelfFree (.node t c d es)) : SelfFree (.node t c d es') := by
  intro d0 o l hv u c0 es0 hn
  rcases hv.perm h with h0 | hv'
  · cases h0
  rcases hn.perm h with h0 | hn'
  · cases h0; exact hs _ o l hv' t c es (Sub.refl _)
  · exact hs d0 o l hv' u c0 es0 hn'

theorem ids_perm {t : Ty} {c d : Nat} {es es' : List Val} (h : es.Perm es') :
    (Val.node t c d es').ids.Perm (Val.node t c d es).ids := by
  simp only [ids_node]; exact ((idsL_perm h).symm.cons d).cons c

theorem Mem.set_set (m : Mem) (x : Var) (a b : Slot) : (m.set x a).set x b = m.set x b := by
  unfold Mem.set; congr 1; funext v; simp only [upd]; split <;> simp [*]

/-- What `insert` puts back at index `n` is what a push puts at the end, in
    another order. -/
theorem perm_insert (es : List Val) (n : Nat) (v : Val) :
    (es ++ [v]).Perm (es.take n ++ v :: es.drop n) := by
  conv => lhs; rw [← List.take_append_drop n es, List.append_assoc]
  exact (List.perm_append_comm (l₁ := es.drop n) (l₂ := [v])).append_left _

/-- ... and what an element moved out of index `n` leaves, with it moved to
    the end. -/
theorem perm_erase {es : List Val} {n : Nat} (h : n < es.length) :
    es.Perm (es.take n ++ es.drop (n + 1) ++ [es[n]]) := by
  conv => lhs; rw [← List.take_append_drop n es, List.drop_eq_getElem_cons h]
  rw [List.append_assoc]
  exact (List.perm_append_comm (l₁ := [es[n]]) (l₂ := es.drop (n + 1))).append_left _

/-! ### The heap and the cover -/

theorem HeapOK.perm {m : Mem} (hh : HeapOK m) {x : Var} {t : Ty} {c d : Nat} {es es' : List Val}
    (hT : m.st x = some ⟨true, some (.node t c d es)⟩) (h : es.Perm es') :
    HeapOK (m.set x ⟨true, some (.node t c d es')⟩) := by
  have hp := ids_perm (t := t) (c := c) (d := d) h
  have hown : ∀ o U, OwnedAt (m.set x ⟨true, some (.node t c d es')⟩) o U →
      (o = x ∧ U = .node t c d es') ∨ (o ≠ x ∧ OwnedAt m o U) := by
    intro o U hU
    rcases ownedAt_set.mp hU with ⟨h1, h2⟩ | h'
    · cases h2; exact Or.inl ⟨h1, rfl⟩
    · exact Or.inr h'
  refine ⟨fun o U hU => ?_, fun o1 o2 U1 U2 hne h1 h2 => ?_, fun o U hU i hi => ?_,
    hh.blk.frame rfl (Nat.le_refl _) (fun _ _ => rfl) (fun o U hU i hi => ?_), hh.views⟩
  · rcases hown o U hU with ⟨_, rfl⟩ | ⟨_, h'⟩
    · exact hp.nodup_iff.mpr (hh.nodup x _ hT)
    · exact hh.nodup o U h'
  · rcases hown o1 U1 h1 with ⟨rfl, rfl⟩ | ⟨ho1, h1'⟩ <;> rcases hown o2 U2 h2 with ⟨rfl, rfl⟩ | ⟨ho2, h2'⟩
    · exact absurd rfl hne
    · exact fun i hi => hh.disj _ o2 _ U2 (Ne.symm ho2) hT h2' i (hp.subset hi)
    · exact fun i hi hi' => hh.disj _ o1 _ U1 (Ne.symm ho1) hT h1' i (hp.subset hi') hi
    · exact hh.disj o1 o2 U1 U2 hne h1' h2'
  · rcases hown o U hU with ⟨_, rfl⟩ | ⟨_, h'⟩
    · exact hh.alloc x _ hT i (hp.subset hi)
    · exact hh.alloc o U h' i hi
  · rcases hown o U hU with ⟨_, rfl⟩ | ⟨_, h'⟩
    · exact hh.notPay hT (hp.subset hi)
    · exact hh.notPay h' hi

theorem Covers.perm {m : Mem} (hc : Covers m) {x : Var} {t : Ty} {c d : Nat} {es es' : List Val}
    (hT : m.st x = some ⟨true, some (.node t c d es)⟩) (h : es.Perm es') :
    Covers (m.set x ⟨true, some (.node t c d es')⟩) := by
  intro i hi
  rcases hc i hi with ⟨y, U, hU, hiU⟩ | hpa
  · by_cases hyx : y = x
    · subst hyx; unfold OwnedAt at hU; rw [hT] at hU; cases hU
      exact Or.inl ⟨y, _, by simp [OwnedAt], (ids_perm h).symm.subset hiU⟩
    · exact Or.inl ⟨y, U, ownedAt_set.mpr (Or.inr ⟨hyx, hU⟩), hiU⟩
  · exact Or.inr hpa

/-! ### What depends on the owner -/

theorem Evolve.perm_vkeep {m m' : Mem} {x : Var} {t : Ty} {c d : Nat} {es es' : List Val}
    (hev : Evolve m m' x t c d d es es') (hp : es.Perm es') (k : Kind) (hnx : ∀ i, k ≠ .innerAt i) :
    VKeep m m' ⟨x, k⟩ := by
  intro dd o l s ⟨c', es2, hks, hla, hl, hw⟩
  rcases hla with ⟨n0, hr, hkk⟩ | ⟨hsk, _, k0, bl, hk0, hs⟩
  · have := rootNode_node hev.before hr.node
    subst this
    rcases hkk with ⟨hv, _⟩ | ⟨hv, heq⟩ | ⟨hki, hb⟩ | ⟨i, hia, _⟩ | ⟨hki_o, hb_o⟩ |
      ⟨_, _, _, hpf, hvf, _⟩
    rotate_right
    · exact (fieldAt_node hpf hvf).elim
    · exact absurd hv hks
    · cases heq
      exact ⟨c, es', hks, Or.inl ⟨_, RootAt.own hev.after _, Or.inr (Or.inl ⟨hv, rfl⟩)⟩,
        by rw [← hp.length_eq]; exact hl, hev.wf⟩
    · obtain ⟨e, hc, hs⟩ := hb
      cases hc with
      | elem he =>
        exact ⟨c', es2, hks, Or.inl ⟨_, RootAt.own hev.after _,
          Or.inr (Or.inr (Or.inl ⟨hki, e, Child.elem (hp.subset he), hs⟩))⟩, hl, hw⟩
    · exact absurd hia (hnx i)
    · obtain ⟨e, hc, hs⟩ := hb_o
      cases hc with
      | elem he =>
        exact ⟨c', es2, hks, Or.inl ⟨_, RootAt.own hev.after _,
          Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hki_o, e, Child.elem (hp.subset he), hs⟩))))⟩, hl, hw⟩
  · exact ⟨c', es2, hks, Or.inr ⟨hsk, RootMem.own hev.after, k0, bl, by rw [hev.blk]; exact hk0, hs.1,
      hev.shReach (fun _ h => hp.subset h) hs.2⟩, hl, hw⟩

theorem Evolve.perm_hkeep {m m' : Mem} {x : Var} {t : Ty} {c d : Nat} {es es' : List Val}
    (hev : Evolve m m' x t c d d es es') (hp : es.Perm es') (k : Kind) (hnx : ∀ i, k ≠ .innerAt i)
    (hsh' : SharesOK m' (.vec t) (.node t c d es')) : HKeep m m' ⟨x, k⟩ := by
  refine ⟨fun c2 t2 H hH hb ⟨d2, es2, hla, hw, hv, hn, hsh⟩ => ?_, fun k2 p2 hb hla => ?_,
    fun k2 hla => ?_, fun s3 d3 H3 _ hH3 hb3 ⟨c3, es3, hla3, hw3, hvs3⟩ => ?_⟩
  rotate_left
  · rcases hla with ⟨n0, hr, hkk⟩ | ⟨hsk, _, hsr⟩
    · have := rootNode_node hev.before hr.node
      subst this
      rcases hkk with ⟨_, heq⟩ | ⟨_, heq⟩ | ⟨hin, hbl⟩ | ⟨i, hia, _⟩ | ⟨hin_o, hbl_o⟩ |
        ⟨_, _, _, hpf, hvf, _⟩
      rotate_right
      · exact (fieldAt_node hpf hvf).elim
      · scases heq
      · scases heq
      · obtain ⟨e, hc, hs⟩ := hbl
        cases hc with
        | elem he =>
          exact Or.inl ⟨_, RootAt.own hev.after _,
            Or.inr (Or.inr (Or.inl ⟨hin, e, Child.elem (hp.subset he), hs⟩))⟩
      · exact absurd hia (hnx i)
      · obtain ⟨e, hc, hs⟩ := hbl_o
        cases hc with
        | elem he =>
          exact Or.inl ⟨_, RootAt.own hev.after _,
            Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hin_o, e, Child.elem (hp.subset he), hs⟩))))⟩
    · exact Or.inr ⟨hsk, RootMem.own hev.after, fun k hs => hev.shReach (fun _ h => hp.subset h) (hsr k hs)⟩
  · obtain ⟨n0, hr, hkk⟩ := hla
    have := rootNode_node hev.before hr.node
    subst this
    rcases hkk with ⟨_, heq⟩ | ⟨_, heq⟩ | ⟨hin, hbl⟩ | ⟨i, hia, _⟩ | ⟨hin_o, hbl_o⟩ |
      ⟨_, _, _, hpf, hvf, _⟩
    rotate_right
    · exact (fieldAt_node hpf hvf).elim
    · cases heq
    · cases heq
    · obtain ⟨e, hc, hs⟩ := hbl
      cases hc with
      | elem he =>
        exact ⟨_, RootAt.own hev.after _, Or.inr (Or.inr (Or.inl ⟨hin, e, Child.elem (hp.subset he), hs⟩))⟩
    · exact absurd hia (hnx i)
    · obtain ⟨e, hc, hs⟩ := hbl_o
      cases hc with
      | elem he =>
        exact ⟨_, RootAt.own hev.after _, Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hin_o, e, Child.elem (hp.subset he), hs⟩))))⟩
  · -- AGORA-1408: the owner's node reordered, its elements' views with it;
    -- a buffer below an element is kept as it was
    rcases hla3 with ⟨n0, hr, hkk⟩ | ⟨hsk, _, k0, bl, hk0, hs⟩
    · have := rootNode_node hev.before hr.node
      subst this
      rcases hkk with ⟨hs, heq⟩ | ⟨hvw, heq⟩ | ⟨hin, hbl⟩ | ⟨i, hia, _⟩ | ⟨hin_o, hbl_o⟩ |
        ⟨_, _, _, hpf, hvf, _⟩
      rotate_right
      · exact (fieldAt_node hpf hvf).elim
      · cases heq
        exact ⟨c, es', Or.inl ⟨_, RootAt.own hev.after _, Or.inl ⟨hs, rfl⟩⟩, hw3.perm hp,
          (hvs3.keep hH3 (BlkLe.of_eq hb3)).perm hp⟩
      · cases heq
        exact ⟨c, es', Or.inl ⟨_, RootAt.own hev.after _, Or.inr (Or.inl ⟨hvw, rfl⟩)⟩, hw3.perm hp,
          (hvs3.keep hH3 (BlkLe.of_eq hb3)).perm hp⟩
      · obtain ⟨e, hc, hs⟩ := hbl
        cases hc with
        | elem he =>
          exact ⟨c3, es3, Or.inl ⟨_, RootAt.own hev.after _,
            Or.inr (Or.inr (Or.inl ⟨hin, e, Child.elem (hp.subset he), hs⟩))⟩, hw3, hvs3.keep hH3 (BlkLe.of_eq hb3)⟩
      · exact absurd hia (hnx i)
      · obtain ⟨e, hc, hs⟩ := hbl_o
        cases hc with
        | elem he =>
          exact ⟨c3, es3, Or.inl ⟨_, RootAt.own hev.after _,
            Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hin_o, e, Child.elem (hp.subset he), hs⟩))))⟩, hw3,
            hvs3.keep hH3 (BlkLe.of_eq hb3)⟩
    · exact ⟨c3, es3, Or.inr ⟨hsk, RootMem.own hev.after, k0, bl, by rw [hb3]; exact hk0, hs.1,
        hev.shReach (fun _ h => hp.subset h) hs.2⟩, hw3, hvs3.keep hH3 (BlkLe.of_eq hb3)⟩
  rcases hla with ⟨n0, hr, hkk⟩ | ⟨hsk, _, k0, bl, hk0, hs⟩
  · have := rootNode_node hev.before hr.node
    subst this
    rcases hkk with ⟨hs, heq⟩ | ⟨hvw, heq⟩ | ⟨hin, hbl⟩ | ⟨i, hia, _⟩ | ⟨hin_o, hbl_o⟩ |
      ⟨_, _, _, hpf, hvf, _⟩
    rotate_right
    · exact (fieldAt_node hpf hvf).elim
    · cases heq
      exact ⟨d, es', Or.inl ⟨_, RootAt.own hev.after _, Or.inl ⟨hs, rfl⟩⟩, hw.perm hp,
        (hv.keep hH (BlkLe.of_eq hb)).perm hp, hn.perm hp, hsh'⟩
    · cases heq
      exact ⟨d, es', Or.inl ⟨_, RootAt.own hev.after _, Or.inr (Or.inl ⟨hvw, rfl⟩)⟩, hw.perm hp,
        (hv.keep hH (BlkLe.of_eq hb)).perm hp, hn.perm hp, hsh'⟩
    · obtain ⟨e, hc, hs⟩ := hbl
      cases hc with
      | elem he =>
        exact ⟨d2, es2, Or.inl ⟨_, RootAt.own hev.after _,
          Or.inr (Or.inr (Or.inl ⟨hin, e, Child.elem (hp.subset he), hs⟩))⟩, hw, hv.keep hH (BlkLe.of_eq hb), hn, hsh.of_blk hb⟩
    · exact absurd hia (hnx i)
    · obtain ⟨e, hc, hs⟩ := hbl_o
      cases hc with
      | elem he =>
        exact ⟨d2, es2, Or.inl ⟨_, RootAt.own hev.after _,
          Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hin_o, e, Child.elem (hp.subset he), hs⟩))))⟩, hw, hv.keep hH (BlkLe.of_eq hb), hn, hsh.of_blk hb⟩
  · exact ⟨d2, es2, Or.inr ⟨hsk, RootMem.own hev.after, k0, bl, by rw [hb]; exact hk0, hs.1,
      hev.shReach (fun _ h => hp.subset h) hs.2⟩, hw, hv.keep hH (BlkLe.of_eq hb), hn,
      hsh.of_blk hb⟩

theorem killE_none (hv : Bool) (x : Var) (E : Entry) : killE .none hv x E = E := by
  unfold killE hits; simp [Eff.kills]

theorem kill_none (hv : Bool) (x : Var) (Γ : Ctx) : kill .none hv x Γ = Γ := by
  funext v; simp only [kill]; cases Γ v <;> simp [killE_none]

theorem DtorSafe.none (Γ : Ctx) (hv : Bool) (x : Var) : DtorSafe Γ .none hv x :=
  fun _ _ _ _ _ => by unfold hitsMem; simp [Eff.kills]

/-- **The elements of an owned `Vec` in another order**: the invariant holds
    as it did. Every other binding keeps what it reaches; one that reaches
    into the owner's node reaches the same elements, and a view of its buffer
    the same length. -/
theorem MInv.perm_gen {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    {x : Var} (hxF : x ∉ F) {t : Ty} {c d : Nat} {es es' : List Val}
    (hT : m.st x = some ⟨true, some (.node t c d es)⟩) (hp : es.Perm es') {e : Eff} {hv : Bool}
    (hmn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none →
      e.kills hv d.kind = true → d.root ≠ x)
    (hhs : HeldSpared Γ e hv x) (hds : DtorSafe Γ e hv x)
    (hnix : ∀ k, e.kills hv k = false → KindUsed Γ x k → ∀ i, k ≠ .innerAt i) :
    ∃ Ex, Γ x = some Ex ∧ MInv (m.set x ⟨true, some (.node t c d es')⟩) (upd (kill e hv x Γ) x (some Ex)) := by
  obtain ⟨Ex, hx⟩ : ∃ Ex, Γ x = some Ex := by
    have := hi.dom x; rw [hT] at this
    cases h : Γ x with
    | none => rw [h] at this; cases this
    | some E => exact ⟨E, rfl⟩
  obtain ⟨sl, hsl, htok, hown, hownF, _⟩ := hi.slotS x Ex hx (hi.noDyn x Ex hx)
  rw [hT] at hsl; cases hsl
  have hos : Ex.mode.ownSlot = true := hown.symm
  obtain ⟨_, hwf, hlv⟩ := hownF hos
  have hwT := hwf _ rfl
  obtain ⟨t0, hty⟩ : ∃ t0, Ex.ty = .vec t0 := by
    cases h : Ex.ty <;> rw [h] at hwT <;> cases hwT
    · exact ⟨_, rfl⟩
    · rename_i hs hw'; cases hw' <;> cases hs
    · rename_i hw'; cases hw'
    · rename_i hw'; cases hw'
  rw [hty] at hwT
  have htt : t = t0 := by cases hwT; rfl
  subst htt
  have hnrb : Ex.mode ≠ .rootb := fun h => by rw [h] at hos; cases hos
  let m' := m.set x ⟨true, some (.node t c d es')⟩
  have hst : ∀ o, o ≠ x → m'.st o = m.st o := fun o ho => by simp [m', upd_ne _ _ ho]
  have hm'x : m'.st x = some ⟨true, some (.node t c d es')⟩ := by simp [m']
  have hwT' : WFv (.vec t) (.node t c d es') := hwT.perm hp
  have hev : Evolve m m' x t c d d es es' := ⟨hT, hm'x, hwT', rfl⟩
  have hshT : SharesOK m (.vec t) (.node t c d es) := by
    have := hi.shares x Ex _ _ hx hT rfl rfl; rwa [hty] at this
  have hshN : SharesOK m' (.vec t) (.node t c d es') := hshT.perm hp rfl
  -- AGORA-1179: an armed owner's tree views no part of itself (`MInv.selfOwn`)
  have hsfT : Ex.dbind = true → SelfFree (.node t c d es) := fun hd => hi.selfOwn x Ex _ hx hT (Or.inr hd)
  -- a view the owner holds, valid through another root, stays valid
  have hkeepR : ∀ dep ∈ Ex.held, dep.root ≠ x → (dep.kind.isName = false →
      ∃ Er, Γ dep.root = some Er ∧ Er.mode.isRoot = true) → VKeep m m' dep := by
    intro dep hd hne hr
    cases hnm : dep.kind.isName
    · obtain ⟨Er, hEr, hroot⟩ := hr hnm
      exact (rootKeep_frame hi hanch (fun o ho => hst o (fun h => hxF (h ▸ ho))) hEr hroot
        (hst _ hne)).vkeep
    · obtain ⟨r, k⟩ := dep
      cases k <;> simp [Kind.isName] at hnm
      exact vkeep_name _ _ _ _ _
  have hnint : Ex.ty ≠ .int := by rw [hty]; simp
  have hviews : ∀ H : List Dep, Ex.dbind = true → H = Ex.held → (∀ dep ∈ H, dep.root ≠ x → VKeep m m' dep) →
      ViewsOK m (.vec t) (.node t c d es) H → ViewsOK m' (.vec t) (.node t c d es') H :=
    fun H hd _ hk hv => hv.keep_except hT (hsfT hd) (fun s w h => h.perm hp) hk ⟨_, hm'x⟩
      (fun _ _ => hev.shReach (fun _ h => hp.subset h)) (hso := fun _ _ => hev.shReach (fun _ h => hp.subset h))
  refine ⟨Ex, hx, ?_⟩
  refine hi.change (e := e) (hv := hv) (ox := some Ex) hanch hx hxF hmn hhs hnrb hst (hi.heap.perm hT hp) rfl
    (fun k hk hu => ⟨hev.perm_vkeep hp k (hnix k hk hu), hev.perm_hkeep hp k (hnix k hk hu) hshN⟩) ?_ hds
    (fun h => by cases h) (fun h => by cases h)
    (fun _ Ex' hx' hl hh _ => by cases hx'; exact ⟨hl, hh⟩)
    (PkgKeep.of_pkgs hi hx hos (fun Ex' h => by cases h; exact ⟨rfl, fun _ h => h, id⟩) hT hst
      (fun T' hT' fs te ms ev cs hP => by
        rw [hm'x] at hT'; cases hT'
        rcases Sub.perm hp hP with h0 | h0
        · cases h0
        · exact h0)
      (fun o T' hT' i o' l hv => by
        rw [hm'x] at hT'; cases hT'
        rcases Sub.perm hp hv with h0 | h0
        · cases h0
        · exact Or.inl h0)
      (fun T' hT' t1 c1 d1 es1 hs => by
        rw [hm'x] at hT'; cases hT'
        rcases Sub.perm hp hs with h0 | h0
        · cases h0
          exact ⟨t, es, Sub.refl _, fun i o l hv => by
            rcases Sub.perm hp hv with h1 | h1
            · cases h1
            · exact Or.inl h1⟩
        · exact ⟨t1, es1, h0, fun _ _ _ h => Or.inl h⟩))
    (fun T' hT' ho => by rw [hm'x] at hT'; cases hT'; exact (hi.selfOwn x Ex _ hx hT ho).perm hp)
  · refine ⟨⟨true, some (.node t c d es')⟩, hm'x, htok,
      SlotOK0.slotOK ⟨by simp [hos], fun _ => ⟨by rw [hty]; rfl, fun U hU => by cases hU; rw [hty]; exact hwT',
        fun hl => ⟨_, rfl, ?_⟩⟩, fun h => by rw [hos] at h; cases h⟩, rfl,
      fun hl hn r hr => ?_, rfl, fun hl hn d hd b t0 hk => by
        obtain ⟨Er, hEr, hl', hh, ht, ho, hc⟩ := hi.names x Ex hx hl hn d hd b t0 hk
        by_cases hrx : d.root = x
        · rw [hrx] at hEr ⊢; rw [hx] at hEr; cases hEr; exact ⟨Ex, by simp, hl', hh, ht, ho, hc⟩
        · exact ⟨Er, by simp [upd_ne _ _ hrx, A2.kill, hEr, killE_nil (root_vdeps ho hh)], hl', hh, ht, ho, hc⟩,
      fun hl T hT' => ?_, fun T hT' => ?_, fun hd hos' hn dep hdd hnm => ?_,
      fun hd => hi.wf.arm x Ex hx hd, fun hd => hi.wf.view x Ex hx hd, ?_,
      fun _ T hT' => by cases hT'; rw [hty]; exact hshN, FreshE.of_ownSlot hos,
      NoPkgS.of_wfv fun U hU => by cases hU; rw [hty]; exact hwT',
      fun hl hn d hd hnm ho => (noSelf_old hi.noSelf hx hl (Or.inl hn) hd hnm ho).le (ReachLe.kill _ _ _ _)⟩
    · obtain ⟨T, hT0, hvs⟩ := hlv hl
      cases hT0; rw [hty] at hvs ⊢
      -- (AGORA-1159: none of its views is through `x`, `MInv.noSelf`)
      -- (AGORA-1179: one of its own tree stays valid, the elements reordered)
      exact hvs.keep_noSelfO (fun s w h => h.perm hp)
        (fun dep hd hnm hko => hi.noSelf.noSelfDep x Ex hx hl (Or.inl hnint) dep (List.mem_append_right _ hd) hnm hko)
        (fun dep hd hne => hkeepR dep hd hne fun _ => wf_held hi hx hl hnint dep.root (List.mem_map_of_mem hd))
        (hev.perm_vkeep hp .own (fun _ h => by cases h))
    · obtain ⟨Er, hEr, hroot⟩ := hi.wf x Ex hx hl (Or.inl hn) r hr
      by_cases hrx : r = x
      · exact Or.inl ⟨hrx, by rw [hrx, hx] at hEr; cases hEr; exact hroot⟩
      · exact Or.inr ⟨hrx, killE e hv x Er, by simp [A2.kill, hEr], by rw [killE_mode]; exact hroot⟩
    · cases hT'; exact (hi.held x Ex _ _ hx hl hT rfl).perm hp
    · cases hT'; exact (hi.pkgs x _ _ hT rfl).perm hp
    · obtain ⟨Er, hEr, hroot⟩ := hi.wf.dtor x Ex hx hd hos' (Or.inl hn) dep hdd hnm
      by_cases hrx : dep.root = x
      · exact Or.inl ⟨hrx, by rw [hrx, hx] at hEr; cases hEr; exact hroot⟩
      · exact Or.inr ⟨hrx, killE e hv x Er, by simp [A2.kill, hEr], by rw [killE_mode]; exact hroot⟩
    · intro hd hos' T hT'
      cases hT'
      obtain ⟨h1, h2⟩ := hi.armed x Ex _ hx hT hd hos' _ rfl
      refine ⟨h1, ?_⟩
      rw [hty] at h2 ⊢
      refine hviews _ hd rfl (fun dep hd' hne => hkeepR dep hd' hne fun hnm => ?_) h2
      exact hi.wf.dtor x Ex hx hd hos' (Or.inl hnint) dep
        (by simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append]; exact hd') hnm



/-- **The elements of an owned `Vec` in another order** (`MInv.perm_gen` with
    no effect): the invariant holds as it did, where nothing depends on the
    owner inside an element by its index (`NoIdx`; AGORA-374). -/
theorem MInv.perm {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    {x : Var} (hxF : x ∉ F) {t : Ty} {c d : Nat} {es es' : List Val}
    (hT : m.st x = some ⟨true, some (.node t c d es)⟩) (hp : es.Perm es') (hnix : NoIdx Γ x) :
    MInv (m.set x ⟨true, some (.node t c d es')⟩) Γ := by
  obtain ⟨Ex, hx, h⟩ := hi.perm_gen hanch hxF hT hp (e := .none) (hv := false)
    (fun _ _ _ _ _ _ _ hk => by simp [Eff.kills] at hk) (HeldSpared.of_kills _ rfl rfl) (DtorSafe.none _ _ _)
    (fun k _ hu => hnix k hu)
  have heq : upd (kill .none false x Γ) x (some Ex) = Γ := by
    rw [kill_none]; funext v
    by_cases hvx : v = x
    · subst hvx; simp [hx]
    · simp [upd_ne _ _ hvx]
  rwa [heq] at h

theorem idsL_sub_append (es : List Val) (e : Val) : List.Sublist (idsL es) (idsL (es ++ [e])) := by
  rw [idsL_append]; exact List.sublist_append_left _ _

/-- AGORA-1365: from the old node's `ids.Nodup`, the prefix and suffix
element ids are disjoint (they partition `idsL es` by `take_append_drop`). -/
theorem idsL_take_drop_disjoint {es : List Val} {n : Nat} (hn : (idsL es).Nodup) :
    ∀ i ∈ idsL (es.take n), i ∉ idsL (es.drop n) := by
  have hpartition : idsL (es.take n) ++ idsL (es.drop n) = idsL es := by
    rw [← idsL_append, List.take_append_drop n es]
  rw [← hpartition] at hn
  have hnodup := List.nodup_append.mp hn
  intro i hiTake hiDrop
  exact hnodup.2.2 i hiTake i hiDrop rfl

/-- AGORA-1365: the suffix element ids are disjoint from the prefix node's ids,
    given the original node's `ids.Nodup`. -/
theorem node_prefix_suffix_disjoint {t : Ty} {c d : Nat} {es : List Val} {n : Nat}
    (hn : (Val.node t c d es).ids.Nodup) :
    ∀ i ∈ idsL (es.drop n), i ∉ (Val.node t c d (es.take n)).ids := by
  simp only [ids_node] at hn ⊢
  -- hn : (c :: d :: idsL es).Nodup
  have hn1 := List.nodup_cons.mp hn
  -- hn1 : c ∉ (d :: idsL es) ∧ (d :: idsL es).Nodup
  obtain ⟨hnc, hn2⟩ := hn1
  have hn2' := List.nodup_cons.mp hn2
  -- hn2' : d ∉ idsL es ∧ (idsL es).Nodup
  obtain ⟨hnd, hnes⟩ := hn2'
  have hpartition : idsL (es.take n) ++ idsL (es.drop n) = idsL es := by
    rw [← idsL_append, List.take_append_drop n es]
  rw [← hpartition] at hnes
  have hnodup := List.nodup_append.mp hnes
  intro i hiDrop hiPrefix
  simp only [List.mem_cons] at hiPrefix
  rcases hiPrefix with (hiEq | hiEq | hiTake)
  · -- hiEq : i = c
    have hiEs : i ∈ idsL es := by
      rw [← hpartition]; exact List.mem_append_right _ hiDrop
    rw [hiEq] at hiEs
    simp only [List.mem_cons] at hnc
    exact hnc (Or.inr hiEs)
  · -- hiEq : i = d
    have hiEs : i ∈ idsL es := by
      rw [← hpartition]; exact List.mem_append_right _ hiDrop
    rw [hiEq] at hiEs
    exact hnd hiEs
  · -- hiTake : i ∈ idsL (es.take n)
    exact hnodup.2.2 i hiTake i hiDrop rfl

/-- AGORA-901: what an owner's part names, moved out of its tree: the views
    the part stores, which the owner's tree stored, through what it held.
    Generalized version: the view-Sub lift is given explicitly per view,
    so the result value `e` need not be a `Sub` of `T` (e.g. a fresh node
    heading whose stored views are lifted into the old tree). -/
theorem out_views_pkgFree_lift {m m1 : Mem} {Γ Γ1 : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} {T : Val}
    (hy : Γ y = some E) (hl : E.live = true) (hos : E.mode.ownSlot = true)
    (hT : m.st y = some ⟨true, some T⟩) {e : Val}
    (hse : ∀ i o l, Sub (.view i o l) e → Sub (.view i o l) T) (hwe : ∀ c, ¬ Sub (.href c) e)
    -- (AGORA-1408: a view moved out views a buffer that stores no views)
    (hnv : ∀ d o' l', e = .view d o' l' → ∀ r T t c es, m1.st r = some ⟨true, some T⟩ →
      Sub (.node t c d es) T → ∀ i o l, ¬ Sub (.view i o l) (.node t c d es))
    (hcl : CleanLe Γ1 Γ) (hfr : ∀ i, PkgFreeId m i → PkgFreeId m1 i)
    {E' : Entry} (hp : E'.mode.ownSlot = true ∨ E'.path = E'.held) (hh : E'.held = E.held) :
    ∀ i, PkgNames m1 Γ1 E' e i → PkgFreeId m1 i := by
  intro i hn
  obtain ⟨hc, o, l, hv⟩ := hn.views_of hp hwe hnv
  rw [hh] at hc
  exact hfr i (hi.pkgFree y E true T hy (Or.inl hl) hT i (Or.inr (Or.inr (Or.inr ⟨hos, hc.mono hcl, o, l, hse i o l hv⟩))))

/-- AGORA-901: what an owner's part names, moved out of its tree: the views
    the part stores, which the owner's tree stored, through what it held. -/
theorem out_views_pkgFree {m m1 : Mem} {Γ Γ1 : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} {T : Val}
    (hy : Γ y = some E) (hl : E.live = true) (hos : E.mode.ownSlot = true)
    (hT : m.st y = some ⟨true, some T⟩) {e : Val} (hse : Sub e T) (hwe : ∀ c, ¬ Sub (.href c) e)
    (hnv : ∀ d o' l', e = .view d o' l' → ∀ r T t c es, m1.st r = some ⟨true, some T⟩ →
      Sub (.node t c d es) T → ∀ i o l, ¬ Sub (.view i o l) (.node t c d es))
    (hcl : CleanLe Γ1 Γ) (hfr : ∀ i, PkgFreeId m i → PkgFreeId m1 i)
    {E' : Entry} (hp : E'.mode.ownSlot = true ∨ E'.path = E'.held) (hh : E'.held = E.held) :
    ∀ i, PkgNames m1 Γ1 E' e i → PkgFreeId m1 i :=
  out_views_pkgFree_lift hi hy hl hos hT (fun _i _o _l hv => hv.trans hse) hwe hnv hcl hfr hp hh

/-- AGORA-1365: **the source half of a split-off**: truncate `y`'s node from
    `pre ++ suf` to `pre`, killing the `.drop` context. Generalizes
    `rhs_pop`'s source half from `es ++ [e]` to an arbitrary prefix/suffix
    split. Returns the `RhsPost` plus the suffix facts needed by
    `rhs_fresh_suffix_out`. -/
theorem rhs_truncate_post {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {t : Ty} (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t)
    (hcan : canDo E.mode .drop) (hyF : y ∉ F) (hhs : ∀ hv, HeldSpared Γ .drop hv y)
    {c d : Nat} {pre suf : List Val}
    (hT : m.st y = some ⟨true, some (.node t c d (pre ++ suf))⟩)
    (hds : DtorSafe Γ .drop t.holdsView y) (hof : OwnFree y E) :
    RhsPost m (m.set y ⟨true, some (.node t c d pre)⟩) Γ (kill .drop t.holdsView y Γ) F ∧
    (∀ x ∈ suf, WFv t x) ∧
    (idsL suf).Nodup ∧
    (∀ i ∈ idsL suf, i ∉ (Val.node t c d pre).ids) := by
  have hm : E.mode = .own := by
    rcases hcan with h | ⟨b, h, _⟩
    · exact h
    · exact absurd h (hi.noInout y E b hy)
  have hos : E.mode.ownSlot = true := by rw [hm]; rfl
  have popMn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none →
      Eff.drop.kills t.holdsView d.kind = true → d.root ≠ y := by
    intro _ _ _ _ ⟨r, k⟩ _ hb hk; cases k <;> simp_all [Kind.bound, Eff.kills]
  obtain ⟨T, hT', hwT, hvsT⟩ := hi.own_val hy hl hos
  rw [hT] at hT'; cases hT'
  rw [hty] at hwT hvsT
  have hwes : ∀ x ∈ pre ++ suf, WFv t x := fun x hx => hwT.elem rfl hx
  have hwpre : ∀ x ∈ pre, WFv t x := fun x hx => hwes x (List.mem_append_left _ hx)
  have hwsuf : ∀ x ∈ suf, WFv t x := fun x hx => hwes x (List.mem_append_right _ hx)
  have hwS : WFv (.vec t) (.node t c d pre) :=
    WFv.node hwpre
  have hnT := hi.heap.nodup y _ hT
  -- sublist: pre node ids are a sublist of the original node ids
  have hsubIdsL : List.Sublist (idsL pre) (idsL (pre ++ suf)) := by
    rw [idsL_append]; exact List.sublist_append_left _ _
  have hsubl : List.Sublist (Val.node t c d pre).ids (Val.node t c d (pre ++ suf)).ids := by
    simp only [ids_node]
    exact (hsubIdsL.cons_cons d).cons_cons c
  -- suf ids are disjoint from pre node ids
  have hsep : ∀ i ∈ idsL suf, i ∉ (Val.node t c d pre).ids := by
    simp only [ids_node, idsL_append] at hnT ⊢
    have hnT' := List.nodup_cons.mp hnT
    obtain ⟨hnc, hnT''⟩ := hnT'
    have hnT''' := List.nodup_cons.mp hnT''
    obtain ⟨hnd, hnIds⟩ := hnT'''
    have hnodup := List.nodup_append.mp hnIds
    intro i hiSuf hiPre
    simp only [List.mem_cons] at hiPre
    rcases hiPre with (hiEq | hiEq | hiTake)
    · rw [hiEq] at hiSuf
      have : c ∈ idsL pre ++ idsL suf := List.mem_append_right _ hiSuf
      simp only [List.mem_cons] at hnc
      exact hnc (Or.inr this)
    · rw [hiEq] at hiSuf
      have : d ∈ idsL pre ++ idsL suf := List.mem_append_right _ hiSuf
      exact hnd this
    · exact hnodup.2.2 i hiTake i hiSuf rfl
  -- suf ids are nodup (from the original node's nodup)
  have hsufNodup : (idsL suf).Nodup := by
    simp only [ids_node, idsL_append] at hnT
    have hnT' := List.nodup_cons.mp hnT
    obtain ⟨_, hnT''⟩ := hnT'
    have hnT''' := List.nodup_cons.mp hnT''
    obtain ⟨_, hnIds⟩ := hnT'''
    exact (List.nodup_append.mp hnIds).2.1
  let m1 := m.set y ⟨true, some (.node t c d pre)⟩
  have hst : ∀ o, o ≠ y → m1.st o = m.st o := fun o ho => by simp [m1, upd_ne _ _ ho]
  have hm1y : m1.st y = some ⟨true, some (.node t c d pre)⟩ := by simp [m1]
  have hown1 : ∀ o U, OwnedAt m1 o U → (o = y ∧ U = .node t c d pre) ∨ (o ≠ y ∧ OwnedAt m o U) := by
    intro o U hU
    rcases ownedAt_set.mp hU with ⟨h1, h2⟩ | h
    · cases h2; exact Or.inl ⟨h1, rfl⟩
    · exact Or.inr h
  have hheap : HeapOK m1 :=
    { nodup := fun o U hU => by
        rcases hown1 o U hU with ⟨_, rfl⟩ | ⟨_, h⟩
        · exact hnT.sublist hsubl
        · exact hi.heap.nodup o U h
      disj := fun o1 o2 U1 U2 hne h1 h2 => by
        rcases hown1 o1 U1 h1 with ⟨rfl, rfl⟩ | ⟨ho1, h1'⟩ <;>
          rcases hown1 o2 U2 h2 with ⟨rfl, rfl⟩ | ⟨ho2, h2'⟩
        · exact absurd rfl hne
        · exact fun i hi' => hi.heap.disj _ o2 _ U2 (Ne.symm ho2) hT h2' i (hsubl.subset hi')
        · exact fun i hi' hi'' => hi.heap.disj _ o1 _ U1 (Ne.symm ho1) hT h1' i (hsubl.subset hi'') hi'
        · exact hi.heap.disj o1 o2 U1 U2 hne h1' h2'
      alloc := fun o U hU i hi' => by
        rcases hown1 o U hU with ⟨rfl, rfl⟩ | ⟨ho, h⟩
        · exact hi.heap.alloc _ _ hT i (hsubl.subset hi')
        · exact hi.heap.alloc o U h i hi'
      blk := hi.heap.blk.frame rfl (Nat.le_refl _) (fun _ _ => rfl) (fun o U hU i hi' => by
        rcases hown1 o U hU with ⟨rfl, rfl⟩ | ⟨ho, h⟩
        · exact hi.heap.notPay hT (hsubl.subset hi')
        · exact hi.heap.notPay h hi')
      views := hi.heap.views }
  have hsfT := hi.selfOwn y E _ hy hT (Or.inl ⟨hl, hof⟩)
  have hkeepF : ∀ dep ∈ E.held, dep.root ≠ y → VKeep m m1 dep := by
    intro dep hd hne
    have hnint : E.ty ≠ .int := by rw [hty]; simp
    obtain ⟨Er, hEr, hroot⟩ := wf_held hi hy hl hnint dep.root (List.mem_map_of_mem hd)
    exact (rootKeep_frame hi hanch (fun o ho => hst o (fun h => hyF (h ▸ ho))) hEr hroot
      (hst _ hne)).vkeep
  have hshT : SharesOK m (.vec t) (.node t c d (pre ++ suf)) := by
    have := hi.shares y E _ _ hy hT rfl rfl; rwa [hty] at this
  have hshS : SharesOK m1 (.vec t) (.node t c d pre) :=
    hshT.node_sub (fun x hx => List.mem_append_left _ hx) rfl
  have hinv : MInv m1 (kill .drop t.holdsView y Γ) := by
    rw [kill_eq_upd hy]
    refine hi.change hanch hy hyF popMn (hhs _) (by rw [hm]; simp) hst hheap rfl ?_ ?_ hds (fun h => by cases h) (by simp)
      (fun _ Ex' hx' hl0 hh0 _ => by
        simp only [Option.some.injEq] at hx'; subst hx'
        rw [killE_nil (root_vdeps (by rw [hm]; rfl) hh0)]; exact ⟨hl0, hh0⟩)
      (PkgKeep.of_pkgs hi hy hos (fun Ex' h => by
          cases h
          exact ⟨killE_mode .., by rw [killE_held]; exact fun _ h => h, fun hl' => hl'.of_killE⟩) hT hst
        (fun T' hT' _ _ _ _ _ hP => by
          simp [m1] at hT'; subst hT'
          rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hP with h | h
          · cases h
          · exact h)
        (fun o T' hT' i o' l hv => by
          simp [m1] at hT'; obtain ⟨_, rfl⟩ := hT'
          rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hv with h | h
          · cases h
          · exact Or.inl h)
        (fun T' hT' t1 c1 d1 es1 hs => by
          simp [m1] at hT'; subst hT'
          rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hs with h | h
          · cases h
            exact ⟨t, pre ++ suf, Sub.refl _, fun i o l hv => by
              rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hv with h1 | h1
              · cases h1
              · exact Or.inl h1⟩
          · exact ⟨t1, es1, h, fun _ _ _ h' => Or.inl h'⟩))
      (fun T' hT' _ => by
        rw [hm1y] at hT'; cases hT'; exact hsfT.shrink (fun x hx => List.mem_append_left _ hx))
    · intro k hk _
      by_cases hn : ∃ b t, k = .name b t
      · obtain ⟨b, t, rfl⟩ := hn; exact ⟨vkeep_name _ _ _ _ _, hkeep_name _ _ _ _ _⟩
      have hk' : k = .self ∧ t.holdsView = false := by
        cases k <;> cases hh : t.holdsView <;> simp_all [Eff.kills]
      obtain ⟨rfl, hhv⟩ := hk'
      refine ⟨fun d' o l s ⟨_, _, hks, _⟩ => absurd rfl hks, ?_⟩
      exact Evolve.self_hkeep ⟨hT, by simp [m1], hwS, rfl⟩ hhv hshS
    · refine ⟨⟨true, some (.node t c d pre)⟩, by simp [m1], by rw [killE_ty, hty]; exact hi.tyok (E := E) hy ▸ (by rw [hty]),
        SlotOK0.slotOK ⟨by rw [killE_mode, hm]; rfl, fun _ => ⟨by rw [killE_ty, hty]; rfl,
          fun U hU => by cases hU; rw [killE_ty, hty]; exact hwS,
          fun _ => ⟨_, rfl, by
            rw [killE_ty, killE_held, hty]
            exact hvsT.keep_noSelf (fun s w h => by
              cases h with
              | child hm' hin => exact ViewIn.child (List.mem_append_left _ hm') hin)
              (hi.held_ne (E := E) hy hl (by rw [hty]; simp) hof) hkeepF⟩⟩,
          fun h => by rw [killE_mode, hm] at h; cases h⟩,
        by rw [killE_mode], fun hl' hn r hr => ?_, killE_ty ..,
        (fun _ _ => by
          rw [← kill_eq_upd hy]; exact (hi.names y E hy hl (Or.inl (by rw [hty]; simp))).kill _ _ _),
        (fun _ T hT' => by
          simp only [Option.some.injEq] at hT'; subst hT'; rw [killE_held]
          exact (hi.held y E _ _ hy hl hT rfl).sub fun x hx => by
            simp only [Val.names, namesL_append] at hx ⊢; exact List.mem_append_left _ hx),
        (fun T hT' => by
          simp only [Option.some.injEq] at hT'; subst hT'
          intro fs te ms e0 cs hs
          rcases hs.cases' with h | ⟨e', hc, hs'⟩
          · cases h
          · cases hc with
            | elem he => exact (hi.pkgs y _ _ hT rfl) fs te ms e0 cs (Sub.child (List.mem_append_left _ he) hs')),
        (fun hd hos hn dep hdd hnm => by
          rw [killE_dbind] at hd; rw [killE_mode] at hos; rw [killE_ty] at hn; rw [killE_vdeps] at hdd
          obtain ⟨Er, hEr, hroot⟩ := hi.wf.dtor y E hy hd hos (Or.inl hn) dep hdd hnm
          by_cases hry : dep.root = y
          · exact Or.inl ⟨hry, by rw [killE_mode, hm]; rfl⟩
          · exact Or.inr ⟨hry, killE .drop t.holdsView y Er, by simp [A2.kill, hEr],
              by rw [killE_mode]; exact hroot⟩),
        (fun hd => by rw [killE_dtor] at hd; rw [killE_dbind]; exact hi.wf.arm y E hy hd),
        (fun hd => by rw [killE_dbind] at hd; rw [killE_ty]; exact hi.wf.view y E hy hd),
        (fun hd hos' T hT' => by
          rw [killE_dbind] at hd; rw [killE_mode] at hos'
          simp only [Option.some.injEq] at hT'; subst hT'
          refine ⟨by rw [killE_dtor]; exact (hi.armed y E _ hy hT hd hos' _ rfl).1, ?_⟩
          rw [killE_ty, killE_held, hty]
          have hdt := (hi.armed y E _ hy hT hd hos' _ rfl).1
          exact hvsT.keep_except hT hsfT (fun s w h => by
            cases h with
            | child hm' hin => exact ViewIn.child (List.mem_append_left _ hm') hin) hkeepF ⟨_, hm1y⟩
            (fun hmem => absurd (by simp only [Entry.vdeps, hos', ↓reduceIte]; exact hmem)
              (hds.no_share (by simp [Eff.kills]) hy hdt hos' (Or.inl (by rw [hty]; simp))))
            (hso := fun hmem => absurd rfl (hof _ hmem rfl))),
        fun _ T hT' => by
          simp only [Option.some.injEq] at hT'; subst hT'; rw [killE_ty, hty]; exact hshS,
        FreshE.of_ownSlot (by rw [killE_mode]; exact hos),
        NoPkgS.of_wfv fun U hU => by cases hU; rw [killE_ty, hty]; exact hwS,
        fun hl hn d hd hnm ho => by
          rw [killE_vdeps] at hd; rw [killE_ty] at hn
          exact (noSelf_old hi.noSelf hy (by rw [killE_live] at hl; simp only [Bool.and_eq_true] at hl; exact hl.1)
            (Or.inl hn) hd hnm ho).le (ReachLe.kill _ _ _ _)⟩
      rw [killE_vdeps] at hr
      rw [killE_ty] at hn
      obtain ⟨Er, hEr, hroot⟩ := hi.wf y E hy hl (Or.inl hn) r hr
      by_cases hry : r = y
      · exact Or.inl ⟨hry, by rw [killE_mode, hm]; rfl⟩
      · exact Or.inr ⟨hry, kill_root hEr hroot⟩
  have hnint : E.ty ≠ .int := by rw [hty]; simp
  refine ⟨⟨hinv, rfl, Nat.le_refl _, fun x => ?_, fun x hx => hst x (fun h => hyF (h ▸ hx)), ?_,
    fun x => kill_dom .., fun x E1 h => kill_cmode h, (DKeep.refl Γ []).kill _ _ _, BlkLe.refl _⟩,
    hwsuf, hsufNodup, hsep⟩
  · by_cases hxy : x = y
    · subst hxy; simp [hT]
    · rw [hst x hxy]
  · intro p Ep hp hpm
    simp only [kill, hp, Option.map_some]
    rw [killE_rootb hanch hyF _ _ popMn (hhs _) hp hpm]

/-- AGORA-1365: **fresh allocation step** after a source truncation. Given a
    `RhsPost` to `mS`, extend the memory with two fresh addresses (same slots,
    same context) and return the `RhsPost` for that step. Composes with the
    truncation post via `RhsPost.trans` in Steps.lean. -/
theorem rhs_fresh_alloc_post {m mS : Mem} {Γ Γ1 : Ctx} {F : List Var}
    (post0 : RhsPost m mS Γ Γ1 F) :
    let mF : Mem := { mS with alloc := upd (upd mS.alloc mS.nid true) (mS.nid + 1) true, nid := mS.nid + 2 }
    RhsPost mS mF Γ1 Γ1 F := by
  intro mF
  have hheapS : HeapOK mS := post0.inv.heap
  have hmF_st : mF.st = mS.st := rfl
  have hold : ∀ o U, OwnedAt mS o U → ∀ i ∈ U.ids, mF.alloc i = mS.alloc i := by
    intro o U hU i hi'
    have hlt := (hheapS.alloc o U hU i hi').2
    show upd (upd mS.alloc mS.nid true) (mS.nid + 1) true i = mS.alloc i
    rw [upd_ne _ _ (by omega), upd_ne _ _ (by omega)]
  have hheapF : HeapOK mF :=
    { nodup := fun o U hU => hheapS.nodup o U hU
      disj := fun o1 o2 U1 U2 hne h1 h2 => hheapS.disj o1 o2 U1 U2 hne h1 h2
      alloc := fun o U hU i hi' => by
        obtain ⟨ha, hlt⟩ := hheapS.alloc o U hU i hi'
        exact ⟨by rw [hold o U hU i hi']; exact ha, by
          show i < mS.nid + 2; omega⟩
      blk := hheapS.blk.frame rfl (by show mS.nid ≤ mS.nid + 2; omega) (fun i hi' => by
          have hlt := (hheapS.payAlloc hi').2
          show upd (upd mS.alloc mS.nid true) (mS.nid + 1) true i = mS.alloc i
          rw [upd_ne _ _ (by omega), upd_ne _ _ (by omega)])
        (fun o U hU i hi' => hheapS.notPay hU hi')
      views := hheapS.views }
  have hinvF : MInv mF Γ1 :=
    post0.inv.of_st hmF_st hheapF (by simp [mF])
  refine ⟨hinvF, rfl, by simp [mF], fun _ => rfl, fun _ _ => rfl,
    fun _ _ h _ => h, fun _ => rfl, fun x E1 h => ⟨E1, h, rfl, rfl⟩, DKeep.refl _ _, BlkLe.refl _⟩

/-- AGORA-1365: a fresh node at addresses `≥ m.nid` whose elements are the
drop-suffix of an old owned node is `SelfFree`. If the conflicting node is the
new top node, the view's target `d = m.nid+1` contradicts `HeapOK.alloc` /
`payAlloc` bounds via `WFv.viewIn` + `viewOr_home`. If the node is inside a
suffix element, lift both Sub proofs into the old full node and apply the old
`SelfFree`. -/
theorem selfFree_fresh_suffix {m : Mem} {Γ : Ctx} {t : Ty} {c d : Nat} {es : List Val} {n : Nat}
    {H : List Dep}
    (hi : MInv m Γ) {y : Var} (_hT : m.st y = some ⟨true, some (.node t c d es)⟩)
    (hwOld : WFv (.vec t) (.node t c d es))
    (hvsOld : ViewsOK m (.vec t) (.node t c d es) H)
    (hsfOld : SelfFree (.node t c d es)) :
    SelfFree (.node t m.nid (m.nid + 1) (es.drop n)) := by
  intro d' o l hv u c' es' hn
  rcases hn.cases' with (h | ⟨e, hc, hn'⟩)
  · -- node is the NEW top node; d' = m.nid+1
    cases h
    rcases hv.cases' with (hvTop | ⟨e', hc', hv'⟩)
    · cases hvTop
    cases hc' with
    | elem he =>
      -- lift the view into the OLD full node
      have hvOld : Sub (.view (m.nid + 1) o l) (.node t c d es) :=
        Sub.child (List.mem_of_mem_drop he) hv'
      obtain ⟨s, hvi⟩ := hwOld.viewIn hvOld
      obtain ⟨d'', o', l', hEq, hvo⟩ := hvsOld s (.view (m.nid + 1) o l) hvi
      -- hEq : .view (m.nid+1) o l = .view d'' o' l'
      have hd_eq : m.nid + 1 = d'' := by
        have := congrArg (fun v => match v with | .view dd _ _ => dd | _ => 0) hEq
        simpa using this
      subst hd_eq
      rcases viewOr_home hi.heap hvo with (⟨r, T, hT, hd⟩ | hp)
      · have hlt := (hi.heap.alloc r T hT (m.nid + 1) hd).2
        omega
      · have hlt := (hi.heap.payAlloc hp).2
        omega
  · cases hc with
    | elem he =>
      have hnOld : Sub (.node u c' d' es') (.node t c d es) :=
        Sub.child (List.mem_of_mem_drop he) hn'
      rcases hv.cases' with (hvTop | ⟨e', hc', hv'⟩)
      · cases hvTop
      cases hc' with
      | elem he' =>
        have hvOld : Sub (.view d' o l) (.node t c d es) :=
          Sub.child (List.mem_of_mem_drop he') hv'
        exact hsfOld d' o l hvOld u c' es' hnOld

/-- AGORA-1365: names in a dropped suffix are names in the original list. -/
theorem namesL_drop_subset {es : List Val} {n : Nat} {c : Var × PMode × Ty}
    (h : c ∈ namesL (es.drop n)) : c ∈ namesL es := by
  obtain ⟨e, he, hc⟩ := namesL_mem h
  have heOld : e ∈ es := List.mem_of_mem_drop he
  have hmem := names_elem (t := .int) (c := 0) (d := 0) heOld c hc
  simpa [Val.names] using hmem

theorem rhs_pop {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F)
    {y : Var} {E : Entry} {t : Ty} (hy : Γ y = some E) (hl : E.live = true) (hty : E.ty = .vec t)
    (hcan : canDo E.mode .drop) (hyF : y ∉ F) (hhs : ∀ hv, HeldSpared Γ .drop hv y)
    {t' : Ty} {c d : Nat} {es : List Val} {e : Val}
    (hT : m.st y = some ⟨true, some (.node t' c d (es ++ [e]))⟩) (hds : DtorSafe Γ .drop t.holdsView y)
    (hof : OwnFree y E) :
    RhsPost m (m.set y ⟨true, some (.node t' c d es)⟩) Γ (kill .drop t.holdsView y Γ) F ∧
    RhsOut (m.set y ⟨true, some (.node t' c d es)⟩) (kill .drop t.holdsView y Γ) (popE y E t) e
      e.owns := by
  have hm : E.mode = .own := by
    rcases hcan with h | ⟨b, h, _⟩
    · exact h
    · exact absurd h (hi.noInout y E b hy)
  have hos : E.mode.ownSlot = true := by rw [hm]; rfl
  have popMn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none →
      Eff.drop.kills t.holdsView d.kind = true → d.root ≠ y := by
    intro _ _ _ _ ⟨r, k⟩ _ hb hk; cases k <;> simp_all [Kind.bound, Eff.kills]
  obtain ⟨T, hT', hwT, hvsT⟩ := hi.own_val hy hl hos
  rw [hT] at hT'; cases hT'
  rw [hty] at hwT hvsT
  have htt : t' = t := by cases hwT; rfl
  subst htt
  have hwes : ∀ x ∈ es ++ [e], WFv t' x := fun x hx => hwT.elem rfl hx
  have hwS : WFv (.vec t') (.node t' c d es) := WFv.node (fun x hx => hwes x (by simp [hx]))
  have hemem : e ∈ es ++ [e] := by simp
  have hnT := hi.heap.nodup y _ hT
  have hsubl : List.Sublist (Val.node t' c d es).ids (Val.node t' c d (es ++ [e])).ids := by
    simp only [ids_node]; exact ((idsL_sub_append es e).cons_cons d).cons_cons c
  have hsube : List.Sublist e.ids (Val.node t' c d (es ++ [e])).ids := by
    simp only [ids_node, idsL_append, idsL_cons, idsL_nil, List.append_nil]
    exact ((List.sublist_append_right _ _).cons d).cons c
  -- the shrunk tree and the popped element do not overlap
  have hsep : ∀ i ∈ e.ids, i ∉ (Val.node t' c d es).ids := by
    intro i hie hiS
    simp only [ids_node, idsL_append, idsL_cons, idsL_nil, List.append_nil, List.nodup_cons,
      List.mem_cons, List.mem_append, List.nodup_append] at hnT hiS
    rcases hiS with rfl | rfl | hiS
    · exact hnT.1 (Or.inr (Or.inr hie))
    · exact hnT.2.1 (Or.inr hie)
    · exact hnT.2.2.2.2 i hiS i hie rfl
  let m1 := m.set y ⟨true, some (.node t' c d es)⟩
  have hst : ∀ o, o ≠ y → m1.st o = m.st o := fun o ho => by simp [m1, upd_ne _ _ ho]
  have hm1y : m1.st y = some ⟨true, some (.node t' c d es)⟩ := by simp [m1]
  -- A3.1: the shrunk tree's shares, and the popped element's, are the old tree's
  have hshT : SharesOK m (.vec t') (.node t' c d (es ++ [e])) := by
    have := hi.shares y E _ _ hy hT rfl rfl; rwa [hty] at this
  have hshS : SharesOK m1 (.vec t') (.node t' c d es) :=
    hshT.node_sub (fun x hx => List.mem_append_left _ hx) rfl
  have hown1 : ∀ o U, OwnedAt m1 o U → (o = y ∧ U = .node t' c d es) ∨ (o ≠ y ∧ OwnedAt m o U) := by
    intro o U hU
    rcases ownedAt_set.mp hU with ⟨h1, h2⟩ | h
    · cases h2; exact Or.inl ⟨h1, rfl⟩
    · exact Or.inr h
  have hheap : HeapOK m1 :=
    { nodup := fun o U hU => by
        rcases hown1 o U hU with ⟨_, rfl⟩ | ⟨_, h⟩
        · exact hnT.sublist hsubl
        · exact hi.heap.nodup o U h
      disj := fun o1 o2 U1 U2 hne h1 h2 => by
        rcases hown1 o1 U1 h1 with ⟨rfl, rfl⟩ | ⟨ho1, h1'⟩ <;>
          rcases hown1 o2 U2 h2 with ⟨rfl, rfl⟩ | ⟨ho2, h2'⟩
        · exact absurd rfl hne
        · exact fun i hi' => hi.heap.disj _ o2 _ U2 (Ne.symm ho2) hT h2' i (hsubl.subset hi')
        · exact fun i hi' hi'' => hi.heap.disj _ o1 _ U1 (Ne.symm ho1) hT h1' i (hsubl.subset hi'') hi'
        · exact hi.heap.disj o1 o2 U1 U2 hne h1' h2'
      alloc := fun o U hU i hi' => by
        rcases hown1 o U hU with ⟨_, rfl⟩ | ⟨_, h⟩
        · exact hi.heap.alloc y _ hT i (hsubl.subset hi')
        · exact hi.heap.alloc o U h i hi'
      blk := hi.heap.blk.frame rfl (Nat.le_refl _) (fun _ _ => rfl) (fun o U hU i hi' => by
        rcases hown1 o U hU with ⟨_, rfl⟩ | ⟨_, h⟩
        · exact hi.heap.notPay hT (hsubl.subset hi')
        · exact hi.heap.notPay h hi')
      views := hi.heap.views }
  -- AGORA-1179: pop asks `OwnFree`, so the tree views no part of itself
  have hsfT := hi.selfOwn y E _ hy hT (Or.inl ⟨hl, hof⟩)
  have hkeepF : ∀ dep ∈ E.held, dep.root ≠ y → VKeep m m1 dep := by
    intro dep hd hne
    have hnint : E.ty ≠ .int := by rw [hty]; simp
    obtain ⟨Er, hEr, hroot⟩ := wf_held hi hy hl hnint dep.root (List.mem_map_of_mem hd)
    exact (rootKeep_frame hi hanch (fun o ho => hst o (fun h => hyF (h ▸ ho))) hEr hroot
      (hst _ hne)).vkeep
  have hinv : MInv m1 (kill .drop t'.holdsView y Γ) := by
    rw [kill_eq_upd hy]
    refine hi.change hanch hy hyF popMn (hhs _) (by rw [hm]; simp) hst hheap rfl ?_ ?_ hds (fun h => by cases h) (by simp)
      (fun _ Ex' hx' hl0 hh0 _ => by
        simp only [Option.some.injEq] at hx'; subst hx'
        rw [killE_nil (root_vdeps (by rw [hm]; rfl) hh0)]; exact ⟨hl0, hh0⟩)
      (PkgKeep.of_pkgs hi hy hos (fun Ex' h => by
          cases h
          exact ⟨killE_mode .., by rw [killE_held]; exact fun _ h => h, fun hl' => hl'.of_killE⟩) hT hst
        (fun T' hT' _ _ _ _ _ hP => by
          simp [m1] at hT'; subst hT'
          rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hP with h | h
          · cases h
          · exact h)
        (fun o T' hT' i o' l hv => by
          simp [m1] at hT'; obtain ⟨_, rfl⟩ := hT'
          rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hv with h | h
          · cases h
          · exact Or.inl h)
        (fun T' hT' t1 c1 d1 es1 hs => by
          simp [m1] at hT'; subst hT'
          rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hs with h | h
          · cases h
            exact ⟨t', es ++ [e], Sub.refl _, fun i o l hv => by
              rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hv with h1 | h1
              · cases h1
              · exact Or.inl h1⟩
          · exact ⟨t1, es1, h, fun _ _ _ h' => Or.inl h'⟩))
      (fun T' hT' _ => by
        rw [hm1y] at hT'; cases hT'; exact hsfT.shrink (fun x hx => List.mem_append_left _ hx))
    · intro k hk _
      by_cases hn : ∃ b t, k = .name b t
      · obtain ⟨b, t, rfl⟩ := hn; exact ⟨vkeep_name _ _ _ _ _, hkeep_name _ _ _ _ _⟩
      have hk' : k = .self ∧ t'.holdsView = false := by
        cases k <;> cases hh : t'.holdsView <;> simp_all [Eff.kills]
      obtain ⟨rfl, hhv⟩ := hk'
      refine ⟨fun d' o l s ⟨_, _, hks, _⟩ => absurd rfl hks, ?_⟩
      exact Evolve.self_hkeep ⟨hT, by simp [m1], hwS, rfl⟩ hhv hshS
    · refine ⟨⟨true, some (.node t' c d es)⟩, by simp [m1], by rw [killE_ty, hty]; exact hi.tyok (E := E) hy ▸ (by rw [hty]),
        SlotOK0.slotOK ⟨by rw [killE_mode, hm]; rfl, fun _ => ⟨by rw [killE_ty, hty]; rfl,
          fun U hU => by cases hU; rw [killE_ty, hty]; exact hwS,
          fun _ => ⟨_, rfl, by
            rw [killE_ty, killE_held, hty]
            exact hvsT.keep_noSelf (fun s w h => by
              cases h with
              | child hm' hin => exact ViewIn.child (List.mem_append_left _ hm') hin)
              (hi.held_ne (E := E) hy hl (by rw [hty]; simp) hof) hkeepF⟩⟩,
          fun h => by rw [killE_mode, hm] at h; cases h⟩,
        by rw [killE_mode], fun hl' hn r hr => ?_, killE_ty ..,
        (fun _ _ => by
          rw [← kill_eq_upd hy]; exact (hi.names y E hy hl (Or.inl (by rw [hty]; simp))).kill _ _ _),
        (fun _ T hT' => by
          simp only [Option.some.injEq] at hT'; subst hT'; rw [killE_held]
          exact (hi.held y E _ _ hy hl hT rfl).sub fun x hx => by
            simp only [Val.names, namesL_append] at hx ⊢; exact List.mem_append_left _ hx),
        (fun T hT' => by
          simp only [Option.some.injEq] at hT'; subst hT'
          intro fs te ms e0 cs hs
          rcases hs.cases' with h | ⟨e', hc, hs'⟩
          · cases h
          · cases hc with
            | elem he => exact (hi.pkgs y _ _ hT rfl) fs te ms e0 cs (Sub.child (List.mem_append_left _ he) hs')),
        (fun hd hos hn dep hdd hnm => by
          rw [killE_dbind] at hd; rw [killE_mode] at hos; rw [killE_ty] at hn; rw [killE_vdeps] at hdd
          obtain ⟨Er, hEr, hroot⟩ := hi.wf.dtor y E hy hd hos (Or.inl hn) dep hdd hnm
          by_cases hry : dep.root = y
          · exact Or.inl ⟨hry, by rw [killE_mode, hm]; rfl⟩
          · exact Or.inr ⟨hry, killE .drop t'.holdsView y Er, by simp [A2.kill, hEr],
              by rw [killE_mode]; exact hroot⟩),
        (fun hd => by rw [killE_dtor] at hd; rw [killE_dbind]; exact hi.wf.arm y E hy hd),
        (fun hd => by rw [killE_dbind] at hd; rw [killE_ty]; exact hi.wf.view y E hy hd),
        (fun hd hos' T hT' => by
          rw [killE_dbind] at hd; rw [killE_mode] at hos'
          simp only [Option.some.injEq] at hT'; subst hT'
          refine ⟨by rw [killE_dtor]; exact (hi.armed y E _ hy hT hd hos' _ rfl).1, ?_⟩
          rw [killE_ty, killE_held, hty]
          have hdt := (hi.armed y E _ hy hT hd hos' _ rfl).1
          exact hvsT.keep_except hT hsfT (fun s w h => by
            cases h with
            | child hm' hin => exact ViewIn.child (List.mem_append_left _ hm') hin) hkeepF ⟨_, hm1y⟩
            -- AGORA-1158: the pop may drop a share, so no armed owner views through one of `y`
            (fun hmem => absurd (by simp only [Entry.vdeps, hos', ↓reduceIte]; exact hmem)
              (hds.no_share (by simp [Eff.kills]) hy hdt hos' (Or.inl (by rw [hty]; simp))))
            (hso := fun hmem => absurd rfl (hof _ hmem rfl))),
        fun _ T hT' => by
          simp only [Option.some.injEq] at hT'; subst hT'; rw [killE_ty, hty]; exact hshS,
        FreshE.of_ownSlot (by rw [killE_mode]; exact hos),
        NoPkgS.of_wfv fun U hU => by cases hU; rw [killE_ty, hty]; exact hwS,
        fun hl hn d hd hnm ho => by
          rw [killE_vdeps] at hd; rw [killE_ty] at hn
          exact (noSelf_old hi.noSelf hy (by rw [killE_live] at hl; simp only [Bool.and_eq_true] at hl; exact hl.1)
            (Or.inl hn) hd hnm ho).le (ReachLe.kill _ _ _ _)⟩
      rw [killE_vdeps] at hr
      rw [killE_ty] at hn
      obtain ⟨Er, hEr, hroot⟩ := hi.wf y E hy hl (Or.inl hn) r hr
      by_cases hry : r = y
      · exact Or.inl ⟨hry, by rw [killE_mode, hm]; rfl⟩
      · exact Or.inr ⟨hry, kill_root hEr hroot⟩
  have hnint : E.ty ≠ .int := by rw [hty]; simp
  have hNk : ∀ E' : Entry, E'.vdeps ⊆ E.vdeps → NameOK (kill .drop t'.holdsView y Γ) E' := fun E' hs =>
    ((hi.names y E hy hl (Or.inl hnint)).kill _ _ _).mono (by rw [killE_vdeps]; exact hs)
  have hHeld : ∀ D, D ⊆ E.held → D ⊆ E.vdeps := fun D hs _ hd => List.mem_append_right _ (hs hd)
  have hNi : NamesIn e E.held := (hi.held y E _ _ hy hl hT rfl).sub (names_elem hemem)
  have hPk : PkgsOK e := (hi.pkgs y _ _ hT rfl).elem hemem
  have hwfH : ∀ r ∈ roots E.held, ∃ Er, kill .drop t'.holdsView y Γ r = some Er ∧ Er.mode.isRoot = true :=
    fun r hr => by
      obtain ⟨Er, hEr, hroot⟩ := wf_held hi hy hl hnint r hr
      exact kill_root hEr hroot
  refine ⟨⟨hinv, rfl, Nat.le_refl _, fun x => ?_, fun x hx => hst x (fun h => hyF (h ▸ hx)), ?_,
    fun x => kill_dom .., fun x E1 h => kill_cmode h, (DKeep.refl Γ []).kill _ _ _, BlkLe.refl _⟩, ?_⟩
  · by_cases hxy : x = y
    · subst hxy; simp [hT]
    · rw [hst x hxy]
  · intro p Ep hp hpm
    simp only [kill, hp, Option.map_some]
    rw [killE_rootb hanch hyF _ _ popMn (hhs _) hp hpm]
  · have hwe : WFv t' e := hwes e hemem
    have hpf : ∀ E' : Entry, (E'.mode.ownSlot = true ∨ E'.path = E'.held) → E'.held = E.held →
        ∀ i, PkgNames (m.set y ⟨true, some (.node t' c d es)⟩) (kill .drop t'.holdsView y Γ) E' e i →
          PkgFreeId (m.set y ⟨true, some (.node t' c d es)⟩) i :=
      fun E' hp hh => out_views_pkgFree hi hy hl hos hT (Sub.child hemem (Sub.refl _)) (fun _ => hwe.noHref)
        (fun d1 o' l' he r T1 t1 c1 es1 hT1 hsub i o l hv => by
          -- (AGORA-1408: the element is flat: its buffer stores no views)
          subst he
          have hfl : t'.viewsFlat = true := Ty.ok_vec_flat (by have h := hi.tyok hy; rw [hty] at h; exact h)
          cases hwe with
          | view =>
            rename_i s
            obtain ⟨_, _, _, hvv, hvo⟩ := hvsT s _ (ViewIn.child hemem ViewIn.here)
            cases hvv
            have hsv : s.holdsView = false := by simpa [Ty.viewsFlat] using hfl
            by_cases hry : r = y
            · subst hry
              simp only [Mem.set_st, upd_same, Option.some.injEq, Slot.mk.injEq, true_and] at hT1
              subst hT1
              rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hsub with h0 | h0
              · cases h0
                rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hv with h1 | h1
                · cases h1
                · exact hi.viewNode_noView hvo hsv hT (Sub.refl _) h1
              · exact hi.viewNode_noView hvo hsv hT h0 hv
            · rw [Mem.set_st, upd_ne _ _ hry] at hT1
              exact hi.viewNode_noView hvo hsv hT1 hsub hv
          | dtor h1 h2 => cases h2 <;> simp_all [Ty.isStruct]
          | mus hw' => cases hw'
          | mup hw' => cases hw')
        (Clean.of_kill hanch hyF popMn)
        (fun i h => h.frame (x := y) (fun o ho => by simp [upd_ne _ _ ho]) fun T' hT' fs te ms ev cs hP => by
          simp at hT'; subst hT'
          refine ⟨_, hT, ?_⟩
          rcases node_sub_sub (fun x hx => List.mem_append_left _ hx) hP with h' | h'
          · cases h'
          · exact h') hp hh
    cases t' with
    | int =>
      cases hwe with | int => exact intE_out _
    | slice s =>
      cases hwe with
      | view =>
        rename_i dv ov lv
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.slice s, .bor, true, E.held, E.held, false, false, false, false⟩ _ false
        have htok : (Ty.slice s).ok = true := by simpa [Ty.ok] using hok
        refine RhsOut.mk rfl (Or.inr rfl) rfl htok (fun _ => ?_) (fun h => nomatch h) (fun _ => ?_)
          (fun _ => hNk _ (hHeld _ (List.append_subset.mpr ⟨List.Subset.refl _, List.Subset.refl _⟩))) hNi hPk
          (fun h => nomatch h) (hpf _ (Or.inr rfl) rfl)
        · show ∀ r ∈ roots (E.held ++ E.held), _
          exact wf_append hwfH hwfH
        · obtain ⟨d', o', l', hv', hvo⟩ := hvsT s _ (ViewIn.child hemem ViewIn.here)
          cases hv'
          -- AGORA-980: a static literal's view needs no dependency
          rcases hvo.symm with hsv | ⟨dep, hd, ha⟩
          · exact .sview (hsv.of_blk rfl)
          obtain ⟨r, k⟩ := dep
          by_cases hry : r = y
          · subst hry
            by_cases hks : k = .share
            · subst hks; exact absurd rfl (hi.held_ne hy hl hnint hof _ hd rfl)
            · by_cases hko : k = .own
              · subst hko; exact absurd rfl (hof _ hd rfl)
              · exact (viewAt_not_self hT hsfT (ViewIn.child hemem ViewIn.here)
                  (fun h => (Kind.viaPay_cases h).elim hks hko) ha).elim
          have hsn : s.holdsView = false := by
            have h := hi.tyok hy; rw [hty] at h; simpa [Ty.viewsFlat] using Ty.ok_vec_flat h
          exact .view ⟨_, hd, hkeepF _ hd hry _ _ _ s ha⟩ (ElemViews.of_noView hsn)
    | vec s =>
      cases hwe with
      | node hes =>
        rename_i c1 d1 es1
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.vec s, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, WFv.node hes, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact hnT.sublist hsube
        · exact fun i hi' => hi.heap.alloc y _ hT i (hsube.subset hi')
        · intro x U hU i hi' hiU
          rcases hown1 x U hU with ⟨_, rfl⟩ | ⟨hxy, h⟩
          · exact hsep i hi' hiU
          · exact hi.heap.disj y x _ U (Ne.symm hxy) hT h i (hsube.subset hi') hiU
    | prod a b =>
      cases hwe with
      | pair hwa hwb =>
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.prod a b, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, WFv.pair hwa hwb, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact hnT.sublist hsube
        · exact fun i hi' => hi.heap.alloc y _ hT i (hsube.subset hi')
        · intro x U hU i hi' hiU
          rcases hown1 x U hU with ⟨_, rfl⟩ | ⟨hxy, h⟩
          · exact hsep i hi' hiU
          · exact hi.heap.disj y x _ U (Ne.symm hxy) hT h i (hsube.subset hi') hiU
    | sum a b =>
      have hsumwf := hwe
      cases hwe with
      | inl _ | inr _ =>
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.sum a b, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, hsumwf, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact hnT.sublist hsube
        · exact fun i hi' => hi.heap.alloc y _ hT i (hsube.subset hi')
        · intro x U hU i hi' hiU
          rcases hown1 x U hU with ⟨_, rfl⟩ | ⟨hxy, h⟩
          · exact hsep i hi' hiU
          · exact hi.heap.disj y x _ U (Ne.symm hxy) hT h i (hsube.subset hi') hiU
    | fn ms q =>
      have hsumwf := hwe
      cases hwe with
      | pkg _ _ =>
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.fn ms q, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, hsumwf, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact hnT.sublist hsube
        · exact fun i hi' => hi.heap.alloc y _ hT i (hsube.subset hi')
        · intro x U hU i hi' hiU
          rcases hown1 x U hU with ⟨_, rfl⟩ | ⟨hxy, h⟩
          · exact hsep i hi' hiU
          · exact hi.heap.disj y x _ U (Ne.symm hxy) hT h i (hsube.subset hi') hiU
    | arc a =>
      have hsumwf := hwe
      cases hwe with
      | arc =>
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.arc a, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, hsumwf, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact List.nodup_nil
        · intro i hi'; nomatch hi'
        · intro x U hU i hi'; nomatch hi'
    | rguard a =>
      have hsumwf := hwe
      cases hwe with
      | rguard =>
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.rguard a, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, hsumwf, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact List.nodup_nil
        · intro i hi'; nomatch hi'
        · intro x U hU i hi'; nomatch hi'
    | lk a =>
      have hsumwf := hwe
      cases hwe with
      | lk =>
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.lk a, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, hsumwf, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact List.nodup_nil
        · intro i hi'; nomatch hi'
        · intro x U hU i hi'; nomatch hi'
    | cell a =>
      have hsumwf := hwe
      cases hwe with
      | cell =>
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.cell a, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, hsumwf, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact List.nodup_nil
        · intro i hi'; nomatch hi'
        · intro x U hU i hi'; nomatch hi'
    | dtor f a =>
      cases hwe with
      | dtor ho hwi =>
        rw [WFv.owns hwi (Ty.owning_of_isStruct ho)]
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.dtor f a, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, WFv.dtor ho hwi, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact hnT.sublist hsube
        · exact fun i hi' => hi.heap.alloc y _ hT i (hsube.subset hi')
        · intro x U hU i hi' hiU
          rcases hown1 x U hU with ⟨_, rfl⟩ | ⟨hxy, h⟩
          · exact hsep i hi' hiU
          · exact hi.heap.disj y x _ U (Ne.symm hxy) hT h i (hsube.subset hi') hiU
    | mus f a =>
      cases hwe with
      | mus hwi =>
        rw [WFv.owns hwi rfl]
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.mus f a, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, WFv.mus hwi, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact hnT.sublist hsube
        · exact fun i hi' => hi.heap.alloc y _ hT i (hsube.subset hi')
        · intro x U hU i hi' hiU
          rcases hown1 x U hU with ⟨_, rfl⟩ | ⟨hxy, h⟩
          · exact hsep i hi' hiU
          · exact hi.heap.disj y x _ U (Ne.symm hxy) hT h i (hsube.subset hi') hiU
    | mup f a =>
      cases hwe with
      | mup hwi =>
        rw [WFv.owns hwi rfl]
        have hok := Ty.ok_vec_elem (by have h := hi.tyok hy; rw [hty] at h; exact h)
        show RhsOut _ _ ⟨.mup f a, .own, true, [], E.held, false, false, false, false⟩ _ true
        refine ⟨rfl, Or.inl rfl, rfl, hok, fun _ r hr => ?_, fun _ => ⟨rfl, WFv.mup hwi, ?_, ?_,
          ?_, ?_, hsfT.sub (Sub.child hemem (Sub.refl _)),
          fun i hi' => hi.heap.notPay hT (hsube.subset hi')⟩, (fun h => by cases h),
          fun _ => hNk _ (hHeld _ (List.Subset.refl _)), hNi, hPk, fun _ => (hshT.elem hemem).of_blk rfl, hpf _ (Or.inl rfl) rfl⟩
        · exact hwfH r (by simpa [roots, Entry.vdeps, Mode.ownSlot] using hr)
        · exact hvsT.keep_noSelf (fun s' w h => ViewIn.child hemem h) (hi.held_ne (E := E) hy hl hnint hof) hkeepF
        · exact hnT.sublist hsube
        · exact fun i hi' => hi.heap.alloc y _ hT i (hsube.subset hi')
        · intro x U hU i hi' hiU
          rcases hown1 x U hU with ⟨_, rfl⟩ | ⟨hxy, h⟩
          · exact hsep i hi' hiU
          · exact hi.heap.disj y x _ U (Ne.symm hxy) hT h i (hsube.subset hi') hiU
    | rv => cases hwe


end A2

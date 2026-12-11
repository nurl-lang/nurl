module

public import A2.Heap

@[expose] public section

/-! A2 — AGORA-1158 (B): what the memory invariant names is reached through
counted shares.

A shares-only sweep (S0) roots at the owned slots and follows shares only,
so a block survives it when it is reached through counted shares
(`SReached`).  The memory invariant names blocks through borrowed slots
too: a borrowed parameter's handle, view or share, and, through the
dependencies of every live borrow, the nodes and shares those land in.
This file proves that all of them are so reached, or lie in an owned tree,
or (a view of a literal's text) in a `static` block:

* `RootSK m r`: every node root `r` reaches has its shares `SReached`, and
  every node inside it lies where counted shares keep it (`SLoc`);
* `MInv.rootSK`: every root of a context the invariant holds of is
  `RootSK`, by induction back along a borrowed parameter's dependencies,
  which are earlier bindings (`rootbLt`), the pattern of
  `MInv.rootb_cell`;
* hence `ShReach`, `Landed`, `ArcLanded` and `CellLanded` all land in kept
  places (`RootSK.shReach`, `Landed.sloc`, `ArcLanded.sreached`,
  `CellLanded.sreached`), and a live borrow's shares are `SReached`
  (`MInv.borrow_sreached`). -/

namespace A2

/-- **Reached through counted shares**: a block an owned slot's tree holds a
    share of, or one what holders read of a block so reached does (`Blk.rd`:
    a lock's payload, which no one reads, may change while a lock share is
    held, so what it reaches is no place a borrow lands). -/
inductive SReached (m : Mem) : Nat → Prop
  | root {x : Var} {T : Val} {k : Nat} : m.st x = some ⟨true, some T⟩ → ShareIn k T → SReached m k
  | pay {k k' : Nat} {bl : Blk} :
      SReached m k' → m.blk k' = some bl → ShareIn k bl.rd → SReached m k

/-- A block whose payload a view some slot holds reads (the sweep roots at
    every view a slot holds: a literal's text lives while one reads it). -/
def SViewed (m : Mem) (bl : Blk) : Prop :=
  ∃ x sl w d o l, m.st x = some sl ∧ sl.val = some w ∧ Sub (.view d o l) w ∧ d ∈ bl.rd.ids

/-- AGORA-1158 (B): `n` lies where counted shares keep it: in an owned
    slot's tree, or in what holders read of a block reached through
    counted shares, or of a `static` literal's block (when it holds no
    share: a literal's text holds integers). -/
def SLoc (m : Mem) (n : Val) : Prop :=
  (∃ x T, m.st x = some ⟨true, some T⟩ ∧ Sub n T) ∨
    ∃ k bl, m.blk k = some bl ∧ Sub n bl.rd ∧
      (SReached m k ∨ (bl.kind = .static ∧ (∀ k', ¬ ShareIn k' n) ∧ SViewed m bl))

theorem ShareIn.not_int {k j : Nat} : ¬ ShareIn k (.int j) := fun h => by
  rcases h with ⟨p, hp⟩ | hp
  · have := hp.int_eq; cases p <;> cases this
  · cases hp.int_eq

theorem ShareIn.self (k : Nat) (q : Option Val) : ShareIn k (Val.share k q) := Or.inl ⟨q, Sub.refl _⟩

/-- What holders read of a block holds a share only in a payload it has. -/
theorem ShareIn.rd_pay {k : Nat} {bl : Blk} (h : ShareIn k bl.rd) : ∃ p, bl.pay = some p ∧ ShareIn k p := by
  obtain ⟨ty, kd, pay⟩ := bl
  cases pay with
  | none => cases kd <;> exact absurd h ShareIn.not_int
  | some p =>
    refine ⟨p, rfl, ?_⟩
    cases kd
    all_goals first | exact h | exact absurd h ShareIn.not_int

/-- A node of a `Vec` of integers holds no share. -/
theorem ShareIn.not_intVec {k : Nat} {n : Val} (hw : WFv (.vec .int) n) : ¬ ShareIn k n := by
  cases hw with
  | @node _ c d es hes =>
    have hleaf : ∀ x, Sub x (.node .int c d es) → x = .node .int c d es ∨ ∃ j, x = .int j := by
      intro x hx
      cases hx with
      | refl => exact .inl rfl
      | child he hs =>
        cases hes _ he
        exact .inr ⟨_, hs.int_eq⟩
    rintro (⟨p, hp⟩ | hp)
    · rcases hleaf _ hp with h | ⟨j, h⟩ <;> cases p <;> cases h
    · rcases hleaf _ hp with h | ⟨j, h⟩ <;> cases h

section
variable {m : Mem}

theorem SLoc.sub {n w : Val} (h : SLoc m n) (hs : Sub w n) : SLoc m w := by
  rcases h with ⟨x, T, hx, h⟩ | ⟨k, bl, hk, h, hr | ⟨hst, hns, hvw⟩⟩
  · exact .inl ⟨x, T, hx, hs.trans h⟩
  · exact .inr ⟨k, bl, hk, hs.trans h, .inl hr⟩
  · exact .inr ⟨k, bl, hk, hs.trans h, .inr ⟨hst, fun k' h' => hns k' (h'.sub hs), hvw⟩⟩

/-- The shares of what lies where counted shares keep it are so reached. -/
theorem SLoc.share {n : Val} (h : SLoc m n) {k : Nat} (hs : ShareIn k n) : SReached m k := by
  rcases h with ⟨x, T, hx, h⟩ | ⟨kb, bl, hk, h, hr | ⟨_, hns, _⟩⟩
  · exact .root hx (hs.sub h)
  · exact .pay hr hk (hs.sub h)
  · exact absurd hs (hns k)

/-- AGORA-1158 (B): what root `r` reaches is kept by counted shares: each
    node it reaches has its shares so reached, and every node inside it
    lies where counted shares keep it. -/
def RootSK (m : Mem) (r : Var) : Prop :=
  ∀ n0, RootNode m r n0 → (∀ k, ShareIn k n0 → SReached m k) ∧
    ∀ t c d es, Sub (.node t c d es) n0 → SLoc m (.node t c d es)

/-- What a kept root reaches through shares is reached through counted
    shares. -/
theorem RootSK.shReach {r : Var} (h : RootSK m r) {k : Nat} (hr : ShReach m r k) : SReached m k := by
  induction hr with
  | node h0 hs => exact (h _ h0).1 _ hs
  | pay _ hk hs ih => exact .pay ih hk hs

theorem Landed.sloc {dep : Dep} {t : Ty} {c d : Nat} {es : List Val} (h : Landed m dep (.node t c d es))
    (hr : RootSK m dep.root) : SLoc m (.node t c d es) := by
  rcases h with ⟨n0, h0, hl⟩ | ⟨_, _, k, bl, hk, hs, hsr⟩
  · exact (hr n0 h0).2 t c d es hl.sub
  · exact .inr ⟨k, bl, hk, hs, .inl (hr.shReach hsr)⟩

theorem ArcLanded.sreached {dep : Dep} {n : Val} (h : ArcLanded m dep n) (hr : RootSK m dep.root)
    {k : Nat} (hs : ShareIn k n) : SReached m k := by
  rcases h with ⟨n0, h0, hl⟩ | ⟨_, _, hsr⟩
  · exact (hr n0 h0).1 k (hs.sub hl.sub)
  · exact hr.shReach (hsr k hs)

theorem CellLanded.sreached {dep : Dep} {k : Nat} (h : CellLanded m dep k) (hr : RootSK m dep.root) :
    SReached m k := by
  obtain ⟨n0, h0, hl⟩ := h
  exact (hr n0 h0).1 k (Or.inr hl.sub)

/-- What a leaf of a borrowed value asks, through dependencies `D`: a
    handle and a view land, a share lands, and a cell share lands. -/
def LeafOK (m : Mem) (D : List Dep) (x : Val) : Prop :=
  (∀ c, x = .href c → ∃ dep ∈ D, ∃ t H, HrefAt m dep c t H) ∧
  (∀ d o l, x = .view d o l → (∃ dep ∈ D, ∃ t, ViewAt m dep d o l t) ∨ ∃ t, SViewAt m d o l t) ∧
  (∀ k q, x = Val.share k q → ∃ dep ∈ D, ArcLanded m dep x) ∧
  (∀ k, x = .cell k → ∃ dep ∈ D, CellLanded m dep k)

theorem LeafOK.mono {D D' : List Dep} {x : Val} (h : LeafOK m D x) (hs : D ⊆ D') : LeafOK m D' x := by
  obtain ⟨h1, h2, h3, h4⟩ := h
  refine ⟨fun c hc => ?_, fun d o l hv => ?_, fun k q hq => ?_, fun k hc => ?_⟩
  · obtain ⟨dep, hd, r⟩ := h1 c hc; exact ⟨dep, hs hd, r⟩
  · rcases h2 d o l hv with ⟨dep, hd, r⟩ | r
    · exact .inl ⟨dep, hs hd, r⟩
    · exact .inr r
  · obtain ⟨dep, hd, r⟩ := h3 k q hq; exact ⟨dep, hs hd, r⟩
  · obtain ⟨dep, hd, r⟩ := h4 k hc; exact ⟨dep, hs hd, r⟩

/-- A value that is no leaf asks nothing of one. -/
theorem LeafOK.of_ne {D : List Dep} {x : Val} (h1 : ∀ c, x ≠ .href c) (h2 : ∀ d o l, x ≠ .view d o l)
    (h3 : ∀ k q, x ≠ Val.share k q) (h4 : ∀ k, x ≠ .cell k) : LeafOK m D x :=
  ⟨fun c hc => absurd hc (h1 c), fun d o l hv => absurd hv (h2 d o l), fun k q hq => absurd hq (h3 k q),
    fun k hc => absurd hc (h4 k)⟩

theorem app_app_sub {P H : List Dep} : (P ++ H) ++ H ⊆ P ++ H := fun _ hd => by
  rcases List.mem_append.mp hd with h | h
  · exact h
  · exact List.mem_append_right _ h

/-- **Every leaf inside a borrowed value lands**, through what the value
    depends on or holds. -/
theorem ValOK.leaf {τ : Ty} {w : Val} {P H : List Dep} (hok : ValOK m τ w P H) {x : Val} (hs : Sub x w) :
    LeafOK m (P ++ H) x := by
  induction hok generalizing x with
  | int => cases hs; exact LeafOK.of_ne (by simp) (by simp) (fun k q => by cases q <;> simp [Val.share]) (by simp)
  | href h =>
    cases hs
    obtain ⟨dep, hd, r⟩ := h
    exact ⟨fun c hc => by cases hc; exact ⟨dep, List.mem_append_left _ hd, _, _, r⟩, by simp,
      fun k q => by cases q <;> simp [Val.share], by simp⟩
  | view h =>
    cases hs
    obtain ⟨dep, hd, r⟩ := h
    exact ⟨by simp, fun d o l hv => by cases hv; exact .inl ⟨dep, List.mem_append_left _ hd, _, r⟩,
      fun k q => by cases q <;> simp [Val.share], by simp⟩
  | sview h =>
    cases hs
    exact ⟨by simp, fun d o l hv => by cases hv; exact .inr ⟨_, h⟩,
      fun k q => by cases q <;> simp [Val.share], by simp⟩
  | pair _ _ ih1 ih2 =>
    cases hs with
    | refl => exact LeafOK.of_ne (by simp) (by simp) (fun k q => by cases q <;> simp [Val.share]) (by simp)
    | fst hs => exact (ih1 hs).mono app_app_sub
    | snd hs => exact (ih2 hs).mono app_app_sub
  | inl _ ih =>
    cases hs with
    | refl => exact LeafOK.of_ne (by simp) (by simp) (fun k q => by cases q <;> simp [Val.share]) (by simp)
    | inl hs => exact (ih hs).mono app_app_sub
  | inr _ ih =>
    cases hs with
    | refl => exact LeafOK.of_ne (by simp) (by simp) (fun k q => by cases q <;> simp [Val.share]) (by simp)
    | inr hs => exact (ih hs).mono app_app_sub
  | pkg _ _ ih =>
    cases hs with
    | refl => exact LeafOK.of_ne (by simp) (by simp) (fun k q => by cases q <;> simp [Val.share]) (by simp)
    | pkg hs => exact (ih hs).mono append_envDeps_sub
  | arc _ _ _ h =>
    cases hs
    obtain ⟨dep, hd, r⟩ := h
    exact ⟨by simp, by simp, fun k q _ => ⟨dep, List.mem_append_left _ hd, r⟩, by simp⟩
  | rguard _ _ _ h =>
    cases hs
    obtain ⟨dep, hd, r⟩ := h
    exact ⟨by simp, by simp, fun k q _ => ⟨dep, List.mem_append_left _ hd, r⟩, by simp⟩
  | lk _ h =>
    cases hs
    obtain ⟨dep, hd, r⟩ := h
    exact ⟨by simp, by simp, fun k q _ => ⟨dep, List.mem_append_left _ hd, r⟩, by simp⟩
  | cell _ h =>
    cases hs
    obtain ⟨dep, hd, r⟩ := h
    exact ⟨by simp, by simp, fun k q => by cases q <;> simp [Val.share],
      fun k hk => by cases hk; exact ⟨dep, List.mem_append_left _ hd, r⟩⟩
  | dtor _ ih => exact ih hs
  | mus _ ih => exact ih hs
  | mup _ ih => exact ih hs

/-- **The shares inside a borrowed value are reached through counted
    shares**, given that the roots of what it depends on and holds are
    kept. -/
theorem ValOK.sreached {τ : Ty} {w : Val} {P H : List Dep} (hok : ValOK m τ w P H)
    (hr : ∀ dep ∈ P ++ H, RootSK m dep.root) {k : Nat} (hs : ShareIn k w) : SReached m k := by
  rcases hs with ⟨q, hq⟩ | hc
  · obtain ⟨dep, hd, hla⟩ := (hok.leaf hq).2.2.1 k q rfl
    exact hla.sreached (hr dep hd) (ShareIn.self k q)
  · obtain ⟨dep, hd, hla⟩ := (hok.leaf hc).2.2.2 k rfl
    exact hla.sreached (hr dep hd)

end

/-- **AGORA-1158 (B): every root the invariant holds of is kept by
    counted shares.**  An owned root's node lies in its own tree.  A
    borrowed parameter's lies where the handle, view or share at its top
    lands, through its dependencies, which are earlier bindings
    (`rootbLt`): by induction, kept too. -/
theorem MInv.rootSK {m : Mem} {Γ : Ctx} (hi : MInv m Γ) :
    ∀ (r : Var) {Er : Entry}, Γ r = some Er → Er.mode.isRoot = true → RootSK m r := by
  intro r
  induction r using Nat.strongRecOn with
  | _ r ih =>
  intro Er hr hroot n0 h0
  -- an owned slot: the node is in its tree
  have howned : ∀ T, m.st r = some ⟨true, some T⟩ → Top n0 T →
      (∀ k, ShareIn k n0 → SReached m k) ∧ ∀ t c d es, Sub (.node t c d es) n0 → SLoc m (.node t c d es) :=
    fun T hT ht => ⟨fun k hs => .root hT (hs.sub ht.sub), fun t c d es hs => .inl ⟨r, T, hT, hs.trans ht.sub⟩⟩
  -- a borrowed slot: `r` is a borrowed parameter, live, its value valid through earlier roots
  have hbor : ∀ v, m.st r = some ⟨false, some v⟩ →
      ValOK m Er.ty v Er.path Er.held ∧ ∀ dep ∈ Er.path ++ Er.held, RootSK m dep.root := by
    intro v hv
    obtain ⟨sl, hsl, _, hso, _, hb⟩ := hi.slotS r Er hr (hi.noDyn r Er hr)
    rw [hv] at hsl; cases hsl
    have hos : Er.mode.ownSlot = false := by simpa using hso.symm
    have hrb : Er.mode = .rootb := by
      cases hme : Er.mode with
      | own => rw [hme] at hos; cases hos
      | inout b => exact absurd hme (hi.noInout _ Er b hr)
      | region => exact absurd hme (hi.noRegion _ Er hr)
      | dyn => exact absurd hme (hi.noDyn _ Er hr)
      | rootb => rfl
      | bor => rw [hme] at hroot; cases hroot
    have hl := hi.rootbLive r Er hr hrb
    obtain ⟨w, hw, hok⟩ := hb hos hl
    cases hw
    refine ⟨hok, fun dep hd => ?_⟩
    have hdv : dep.root ∈ roots Er.vdeps := by
      simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_map]
      exact ⟨dep, hd, rfl⟩
    obtain ⟨Ed, hEd, hrd⟩ := hi.wf.live r Er hr hl (Or.inr hrb) dep.root hdv
    exact ih dep.root (hi.rootbLt r Er hr hrb dep.root hdv) hEd hrd
  rcases h0 with ⟨T, hT, ht⟩ | ⟨v, c, hv, ht, hn⟩ | ⟨v, d, o, l, hv, ht, hn⟩ | ⟨v, k, q, hv, ht, rfl⟩ |
    ⟨v, k, hv, ht, rfl⟩
  · exact howned T hT ht
  · -- a handle at the top: the node it names is the one its dependency lands
    obtain ⟨hok, hdeps⟩ := hbor v hv
    obtain ⟨dep, hd, t, H, d', es', hla, _⟩ := (hok.leaf ht.sub).1 c rfl
    have hloc := hla.sloc (hdeps dep hd)
    have heq := nodeAt_unique hi.heap hn (hla.inMem.nodeAt rfl)
    subst heq
    exact ⟨fun k hs => hloc.share hs, fun t c d es hs => hloc.sub hs⟩
  · -- a view at the top: the node whose buffer it reads is the one its
    -- dependency lands, or a literal's text
    obtain ⟨hok, hdeps⟩ := hbor v hv
    rcases (hok.leaf ht.sub).2.1 d o l rfl with ⟨dep, hd, t, c', es', _, hla, _⟩ | ⟨t, rfl, kb, bl, c', es', hkb, hst, hs, _, hw⟩
    · have hloc := hla.sloc (hdeps dep hd)
      have heq := dataAt_unique hi.heap hn.dataAt (hla.inMem.dataAt rfl)
      subst heq
      exact ⟨fun k hs => hloc.share hs, fun t c d es hs => hloc.sub hs⟩
    · have heq := dataAt_unique hi.heap hn.dataAt (Or.inr ⟨kb, bl, hkb, hs, .int, c', es', rfl⟩)
      subst heq
      have hloc : SLoc m (.node .int c' d es') :=
        .inr ⟨kb, bl, hkb, hs, .inr ⟨hst, fun k' => ShareIn.not_intVec hw,
          r, _, v, d, o, l, hv, rfl, ht.sub, hs.ids d (by simp [Val.ids])⟩⟩
      exact ⟨fun k hs => hloc.share hs, fun t c d es hs => hloc.sub hs⟩
  · -- a share at the top: it lands through a dependency
    obtain ⟨hok, hdeps⟩ := hbor v hv
    obtain ⟨dep, hd, hla⟩ := (hok.leaf ht.sub).2.2.1 k q rfl
    refine ⟨fun k' hs => ?_, fun t c d es hs => by cases q <;> cases hs⟩
    have := hs.share_eq; subst this
    exact hla.sreached (hdeps dep hd) hs
  · -- a cell share at the top: it lands through a dependency
    obtain ⟨hok, hdeps⟩ := hbor v hv
    obtain ⟨dep, hd, hla⟩ := (hok.leaf ht.sub).2.2.2 k rfl
    refine ⟨fun k' hs => ?_, fun t c d es hs => by cases hs⟩
    have : k' = k := by
      rcases hs with ⟨p, hp⟩ | hp
      · cases p <;> cases hp
      · cases hp; rfl
    subst this
    exact hla.sreached (hdeps dep hd)

/-- **AGORA-1158 (B): a live borrow's shares are reached through counted
    shares**: its value is valid through roots the invariant keeps. -/
theorem MInv.borrow_sreached {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {v : Var} {E : Entry} {w : Val}
    (hv : Γ v = some E) (hl : E.live = true) (hsl : m.st v = some ⟨false, some w⟩) {k : Nat}
    (hs : ShareIn k w) : SReached m k := by
  obtain ⟨sl, hsl', _, hso, _, hb⟩ := hi.slotS v E hv (hi.noDyn v E hv)
  rw [hsl] at hsl'; cases hsl'
  have hos : E.mode.ownSlot = false := by simpa using hso.symm
  obtain ⟨w', hw', hok⟩ := hb hos hl
  cases hw'
  by_cases hnint : E.ty = .int
  · rw [hnint] at hok
    obtain ⟨_, rfl⟩ := valOK_int.mp hok
    exact absurd hs ShareIn.not_int
  refine hok.sreached (fun dep hd => ?_) hs
  have hdv : dep.root ∈ roots E.vdeps := by
    simp only [roots, Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_map]
    exact ⟨dep, hd, rfl⟩
  obtain ⟨Ed, hEd, hrd⟩ := hi.wf.live v E hv hl (Or.inl hnint) dep.root hdv
  exact hi.rootSK dep.root hEd hrd

end A2

module

public import A2.Rhs

@[expose] public section

/-! A2 — Agora #610: the marking sweep (`Mem.sweepD`) keeps the invariant.

It differs from the sweep of `A2/Sweep.lean` from the roots `RootsD` (the
slots' values, the orphans' payloads and the top orphans' to be) only in
the blocks it pins: a top orphan, which it marks `dead`, and an orphan
whose payload is still in it.  Every block the roots reach it keeps as it
was, so what the sweep's lemmas give of `m.sweepR (RootsD ..)` grows to it
(`BlkLe`); of the pinned blocks the invariant is read off the store before
the sweep: a pinned block's payload is a root, so the blocks it reaches are
kept. -/

namespace A2

/-- A store's blocks grow over a later `nv` with the same slots: what a
    `recover` frame returns to is kept.  (From `A3/Nid.lean`.) -/
theorem CatchOK.of_st {m m' : Mem} (hst : m'.st = m.st) (hnv : m.nv ≤ m'.nv) (hb : BlkLe m.blk m'.blk) :
    ∀ {s : Stmt}, CatchOK m s → CatchOK m' s
  | .seq a _, h => CatchOK.of_st hst hnv hb (s := a) h
  | .scope _ k, h => CatchOK.of_st hst hnv hb (s := k) h
  | .scopeD _ _ k, h => CatchOK.of_st hst hnv hb (s := k) h
  | .rbind _ k, h => CatchOK.of_st hst hnv hb (s := k) h
  | .frozen _ _ k, h => CatchOK.of_st hst hnv hb (s := k) h
  | .catchR x m0 k, h => by
    obtain ⟨h1, h2, h3, h4, h5⟩ := h
    exact ⟨fun v hv hx => by rw [hst]; exact h1 v hv hx, h2, Nat.le_trans h3 hnv,
      fun k' bl hk hr => by
        obtain ⟨bl', h1', h2'⟩ := h4 k' bl hk hr
        obtain ⟨bl'', h3', h4'⟩ := hb k' bl' h1'
        exact ⟨bl'', h3', h2'.trans h4'⟩, CatchOK.of_st hst hnv hb (s := k) h5⟩
  | .skip, _ => trivial
  | .letv .., _ => trivial
  | .letcall .., _ => trivial
  | .assign .., _ => trivial
  | .ite .., _ => trivial
  | .while .., _ => trivial
  | .push .., _ => trivial
  | .free .., _ => trivial
  | .panic, _ => trivial
  | .letrec .., _ => trivial
  | .unpair .., _ => trivial
  | .callc .., _ => trivial
  | .letd .., _ => trivial
  | .edit .., _ => trivial
  | .withLock .., _ => trivial
  | .scopeL _ _ _ k, h => CatchOK.of_st hst hnv hb (s := k) h
  | .insert .., _ => trivial
  | .withElem .., _ => trivial
  | .callcE .., _ => trivial
  | .block k, h => CatchOK.of_st hst hnv hb (s := k) h
  | .give _ _ _ k, h => CatchOK.of_st hst hnv hb (s := k) h
  | .exit .., _ => trivial
  | .loop .., _ => trivial
  | .takeB .., _ => trivial

/-- The marking sweep from the roots `R` (which include the store's slots):
    `Mem.sweepD` is the one from the store's own slots (`Mem.sweepD_eq`), A3's
    the configuration's, from every thread's slots and the module globals
    (`A3.Cfg.sweepD`). -/
noncomputable def Mem.sweepDR (R : Val → Prop) (m : Mem) : Mem :=
  { m with alloc := sweepAllocD R m.blk m.alloc, blk := sweepBlkD R m.blk }

theorem Mem.sweepD_eq (m : Mem) : m.sweepD = m.sweepDR m.vals := rfl

@[simp] theorem Mem.sweepDR_st (R : Val → Prop) (m : Mem) : (m.sweepDR R).st = m.st := rfl
@[simp] theorem Mem.sweepDR_nv (R : Val → Prop) (m : Mem) : (m.sweepDR R).nv = m.nv := rfl
@[simp] theorem Mem.sweepDR_nid (R : Val → Prop) (m : Mem) : (m.sweepDR R).nid = m.nid := rfl
@[simp] theorem Mem.sweepDR_vals (R : Val → Prop) (m : Mem) : (m.sweepDR R).vals = m.vals := rfl

@[simp] theorem Mem.sweepD_st (m : Mem) : m.sweepD.st = m.st := rfl
@[simp] theorem Mem.sweepD_nv (m : Mem) : m.sweepD.nv = m.nv := rfl
@[simp] theorem Mem.sweepD_nid (m : Mem) : m.sweepD.nid = m.nid := rfl
@[simp] theorem Mem.sweepD_vals (m : Mem) : m.sweepD.vals = m.vals := rfl

@[simp] theorem Blk.mark_ty (bl : Blk) : bl.mark.ty = bl.ty := rfl
@[simp] theorem Blk.mark_kind (bl : Blk) : bl.mark.kind = .dead := rfl
@[simp] theorem Blk.mark_pay (bl : Blk) : bl.mark.pay = bl.pay := rfl
@[simp] theorem Blk.mark_rd (bl : Blk) : bl.mark.rd = .int 0 := rfl

/-- A pinned block is an `arc` block or (Agora #755) a lock block (a top
    orphan), or a `dead` one, of a destructor type, its payload in it. -/
theorem Pinned.shape {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Pinned R B k) {bl : Blk}
    (hk : B k = some bl) :
    ∃ n f u p kd, bl = ⟨Ty.nest n (.dtor f u), kd, some p⟩ ∧ (kd = .arc ∨ kd = .lock ∨ kd = .dead) := by
  rcases h with ⟨⟨⟨n, f, u, p, kd, hkd, hp⟩, _⟩, _⟩ | ⟨n, f, u, p, hp⟩
  · rw [hk] at hp; cases hp
    exact ⟨n, f, u, p, _, rfl, by rcases hkd with rfl | rfl <;> simp⟩
  · rw [hk] at hp; cases hp; exact ⟨n, f, u, p, _, rfl, Or.inr (Or.inr rfl)⟩

theorem Pinned.kind {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Pinned R B k) {bl : Blk}
    (hk : B k = some bl) : bl.kind = .arc ∨ bl.kind = .lock ∨ bl.kind = .dead := by
  obtain ⟨n, f, u, p, kd, rfl, hkd⟩ := h.shape hk; exact hkd

/-- ... marked, an orphan. -/
theorem Pinned.mark {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Pinned R B k) {bl : Blk}
    (hk : B k = some bl) : ∃ n f u p, bl.mark = ⟨Ty.nest n (.dtor f u), .dead, some p⟩ := by
  obtain ⟨n, f, u, p, kd, rfl, _⟩ := h.shape hk; exact ⟨n, f, u, p, rfl⟩

/-- ... whose payload is in it: a root of the marking sweep. -/
theorem Pinned.root {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Pinned R B k) {bl : Blk}
    (hk : B k = some bl) : ∃ p, bl.pay = some p ∧ RootsD R B p := by
  rcases h with ⟨hc, hnr⟩ | ⟨n, f, u, p, hp⟩
  · obtain ⟨n, f, u, p, kd, _, hp⟩ := hc.1
    rw [hk] at hp; cases hp
    exact ⟨p, rfl, Or.inr ⟨k, n, f, u, kd, ⟨hc, hnr⟩, hk⟩⟩
  · rw [hk] at hp; cases hp
    exact ⟨p, rfl, Or.inl (Or.inr ⟨k, n, f, u, hk⟩)⟩

/-- Marking leaves what a block owns. -/
theorem Pinned.tree {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Pinned R B k) {bl : Blk}
    (hk : B k = some bl) : bl.mark.tree = bl.tree := by
  obtain ⟨n, f, u, p, kd, rfl, hkd⟩ := h.shape hk
  rcases hkd with rfl | rfl | rfl <;> rfl

/-- The marking sweep's blocks: a reached one as it was, or a pinned one
    marked `dead`. -/
theorem sweepBlkD_some {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} {bl : Blk} :
    sweepBlkD R B k = some bl →
      (B k = some bl ∧ Reached (RootsD R B) B k) ∨
      (∃ bl0, B k = some bl0 ∧ ¬ Reached (RootsD R B) B k ∧ Pinned R B k ∧ bl = bl0.mark) := by
  unfold sweepBlkD
  split
  · next hr => exact fun h => Or.inl ⟨h, hr⟩
  · next hr =>
    split
    · next hp =>
      intro h
      cases hk : B k with
      | none => rw [hk] at h; cases h
      | some bl0 => rw [hk] at h; cases h; exact Or.inr ⟨bl0, rfl, hr, hp, rfl⟩
    · intro h; cases h

theorem sweepBlkD_reached {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} {bl : Blk}
    (hk : B k = some bl) (hr : Reached (RootsD R B) B k) : sweepBlkD R B k = some bl := by
  unfold sweepBlkD
  split
  · exact hk
  · next h => exact absurd hr h

theorem sweepBlkD_pinned {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} {bl : Blk}
    (hk : B k = some bl) (hr : ¬ Reached (RootsD R B) B k) (hp : Pinned R B k) :
    sweepBlkD R B k = some bl.mark := by
  unfold sweepBlkD; simp [hr, hp, hk]

theorem sweepAllocD_true {R : Val → Prop} {B : Nat → Option Blk} {a : Nat → Bool} {i : Nat} :
    sweepAllocD R B a i = true ↔ a i = true ∧ ¬ UnreachedD R B i := by
  unfold sweepAllocD
  by_cases h : UnreachedD R B i
  · simp [h]
  · simp [h]

section
variable {R : Val → Prop} {m : Mem}

/-- The slots' values are roots of the marking sweep. -/
theorem rootsD_vals : ∀ v, m.vals v → RootsD m.vals m.blk v := fun _ h => Or.inl (Or.inl h)

/-- ... and so are they of the marking sweep from more roots (A3's, from every
    thread's slots and the globals). -/
theorem rootsD_of (hR : ∀ v, m.vals v → R v) : ∀ v, m.vals v → RootsD R m.blk v :=
  fun v h => Or.inl (Or.inl (hR v h))

/-- The sweep from the marking sweep's roots keeps no block the marking
    sweep does not keep as it was. -/
theorem sweepDR_blkLe (R : Val → Prop) (m : Mem) : BlkLe (m.sweepR (RootsD R m.blk)).blk ((m.sweepDR R)).blk :=
  BlkLe.of_le fun _ _ h => by
    obtain ⟨hk, hr⟩ := Mem.sweepR_blk.mp h
    exact sweepBlkD_reached hk hr

/-- What a pinned block's payload refers to, the marking sweep's roots
    reach. -/
theorem Pinned.kept {k : Nat} (h : Pinned R m.blk k) {bl : Blk} (hk : m.blk k = some bl)
    {p : Val} (hp : bl.pay = some p) : Kept (RootsD R m.blk) m p := by
  obtain ⟨p', hp', hroot⟩ := h.root hk
  rw [hp] at hp'; cases hp'
  exact fun _ hr => .root hroot hr

/-- A marked orphan holds what its block's invariant says. -/
theorem Blk.DtorOK.mark {bl : Blk} (h : bl.DtorOK) (hd : bl.kind = .arc ∨ bl.kind = .lock ∨ bl.kind = .dead)
    (hfree : bl.kind ≠ .dead → bl.ty.dtorFree = false) : bl.mark.DtorOK := by
  refine ⟨fun h1 => absurd rfl h1, fun _ => ?_, fun h1 _ => h.2.2 h1 ?_⟩
  rotate_left
  · rcases hd with hd | hd | hd <;> rw [hd] <;> simp
  rcases hd with hd | hd | hd
  · exact hfree (by rw [hd]; simp)
  · exact hfree (by rw [hd]; simp)
  · exact h.2.1 hd

/-- A top orphan is not reached from the marking sweep's roots: they are
    the roots before marking and orphans' payloads. -/
theorem TopOrphan.not_reached {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : TopOrphan R B k) :
    ¬ Reached (RootsD R B) B k := fun hr =>
  h.2 (hr.roots fun _ hv => hv.elim Or.inl fun ⟨k1, n1, f1, u1, kd1, ht1, hk1⟩ =>
    Or.inr ⟨k1, n1, f1, u1, kd1, ht1.1, hk1⟩)

/-- A top orphan is of a destructor type. -/
theorem TopOrphan.ty {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : TopOrphan R B k) {bl : Blk}
    (hk : B k = some bl) : (bl.kind = .arc ∨ bl.kind = .lock) ∧ bl.ty.dtorFree = false := by
  obtain ⟨n, f, u, p, kd, hkd, hp⟩ := h.1.1
  rw [hk] at hp; cases hp; exact ⟨hkd, by simp⟩

/-- AGORA-1179: a marked block holds no views: a self-viewing payload owns
    no destructor value, so its block is never pinned. -/
theorem Blk.ViewsOK.mark {B B' : Nat → Option Blk} {bl : Blk} (h : bl.ViewsOK B)
    (hfree : bl.kind ≠ .dead → bl.ty.dtorFree = false) : bl.mark.ViewsOK B' := by
  rcases h with h | ⟨ha, _, hd, _⟩
  · exact Or.inl h
  · rw [hfree (by rw [ha]; simp)] at hd; cases hd

/-- A pinned block is of a destructor type. -/
theorem Pinned.arc_ty {R : Val → Prop} {B : Nat → Option Blk} {k : Nat} (h : Pinned R B k) {bl : Blk}
    (hk : B k = some bl) (_ : bl.kind ≠ .dead) : bl.ty.dtorFree = false := by
  obtain ⟨n, f, u, p, kd, rfl, _⟩ := h.shape hk; simp

/-- **The marking sweep keeps the heap's invariant**: it frees only what the
    payload of a block it removes owns. -/
theorem HeapOK.sweepDR (hh : HeapOK m) : HeapOK ((m.sweepDR R)) where
  nodup x t h := hh.nodup x t h
  disj x y t u hne h1 h2 := hh.disj x y t u hne h1 h2
  alloc x t h i hi := by
    obtain ⟨ha, hlt⟩ := hh.alloc x t h i hi
    refine ⟨sweepAllocD_true.mpr ⟨ha, ?_⟩, hlt⟩
    rintro ⟨k, bl, hk, _, _, hik⟩
    exact hh.notPay h hi ⟨k, bl, hk, hik⟩
  blk k bl hk := by
    -- the block it comes from, which owns the same addresses
    have hsrc : ∃ bl0, m.blk k = some bl0 ∧ bl.tree = bl0.tree ∧
        (Reached (RootsD R m.blk) m.blk k ∨ Pinned R m.blk k) := by
      rcases sweepBlkD_some hk with ⟨h0, hr⟩ | ⟨bl0, h0, _, hp, rfl⟩
      · exact ⟨bl, h0, rfl, Or.inl hr⟩
      · exact ⟨bl0, h0, hp.tree h0, Or.inr hp⟩
    obtain ⟨bl0, hk0, htr, hkeep⟩ := hsrc
    obtain ⟨hkey, hnd, hall⟩ := hh.blk k bl0 hk0
    rw [htr]
    refine ⟨hkey, hnd, fun i hi => ?_⟩
    obtain ⟨ha, hlt, hsl, hoth⟩ := hall i hi
    refine ⟨sweepAllocD_true.mpr ⟨ha, ?_⟩, hlt, hsl, fun k' bl' hk' hk'' => ?_⟩
    · rintro ⟨k', bl', hk', hnr, hnp, hik'⟩
      by_cases he : k' = k
      · subst he; rw [hk0] at hk'; cases hk'
        rcases hkeep with h | h
        · exact hnr h
        · exact hnp h
      · exact hoth k' bl' he hk' hik'
    · rcases sweepBlkD_some hk'' with ⟨h0, _⟩ | ⟨bl1, h0, _, hp, rfl⟩
      · exact hoth k' bl' hk' h0
      · rw [hp.tree h0]; exact hoth k' bl1 hk' h0
  views k' bl hk hv := by
    rcases sweepBlkD_some hk with ⟨hk0, hreach⟩ | ⟨bl0, _, _, _, rfl⟩
    · obtain ⟨k, t, p, rfl, hkb⟩ := hh.views k' _ hk0 hv
      exact ⟨k, t, p, rfl, sweepBlkD_reached hkb
        (.pay hreach hk0 (Or.inl (Or.inl ⟨none, Sub.fst (Sub.refl _)⟩)))⟩
    · cases hv

/-- **The marking sweep keeps the memory invariant.** -/
theorem MInv.sweepDR (hR : ∀ v, m.vals v → R v) {Γ : Ctx} (hi : MInv m Γ) : MInv ((m.sweepDR R)) Γ := by
  have hi1 := hi.sweepR (R := RootsD R m.blk) (rootsD_of hR)
  have hle := sweepDR_blkLe R m
  refine hi1.grow rfl hi.heap.sweepDR (Nat.le_refl _) hle fun k bl hk => ?_
  rcases sweepBlkD_some hk with ⟨hk0, hr⟩ | ⟨bl0, hk0, _, hp, rfl⟩
  · obtain ⟨h1, h2, h3, h4⟩ := hi1.blocks k bl (Mem.sweepR_blk.mpr ⟨hk0, hr⟩)
    exact ⟨h1, h2.blkLe hle, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.grow hle⟩, h4⟩
  · obtain ⟨h1, h2, h3, h4, h5, h6⟩ := hi.blocks k bl0 hk0
    have hkd := hp.kind hk0
    refine ⟨h1, h2.mark (hp.arc_ty hk0), fun p hpay => ⟨(h3 p hpay).1, ?_⟩, ?_, h5.mark hkd (hp.arc_ty hk0), h6⟩
    · exact (((h3 p hpay).2.sweep (hp.kept hk0 hpay))).grow hle
    · rcases h4 with h | h
      · -- Agora #755: a lock block marked holds a destructor value that
        -- holds no cell share (`Ty.lkPay`, Agora #803)
        right
        have hfree := hp.arc_ty hk0 (by rw [h]; simp)
        rcases h5.1 (by rw [h]; simp) (by rw [h]; simp) with h' | ⟨-, h'⟩ | ⟨h', -⟩
        · rw [hfree] at h'; cases h'
        · exact (Ty.lkPay_dtor h' hfree).2
        · rw [h] at h'; cases h'
      · exact Or.inr h

/-- **The marking sweep keeps `Covers`**: it frees exactly the payloads of
    the blocks it removes. -/
theorem Covers.sweepDR (hc : Covers m) : Covers ((m.sweepDR R)) := by
  intro i hi
  obtain ⟨ha, hnu⟩ := sweepAllocD_true.mp hi
  rcases hc i ha with ⟨x, T, hT, hiT⟩ | ⟨k, bl, hk, hik⟩
  · exact Or.inl ⟨x, T, hT, hiT⟩
  · by_cases hr : Reached (RootsD R m.blk) m.blk k
    · exact Or.inr ⟨k, bl, sweepBlkD_reached hk hr, hik⟩
    · by_cases hp : Pinned R m.blk k
      · exact Or.inr ⟨k, bl.mark, sweepBlkD_pinned hk hr hp, by rw [hp.tree hk]; exact hik⟩
      · exact absurd ⟨k, bl, hk, hr, hp, hik⟩ hnu

/-- **The marking sweep keeps the invariant** of a running configuration. -/
theorem Inv.sweepDR (hR : ∀ v, m.vals v → R v) {Γ : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s) :
    Inv ((m.sweepDR R)) Γ F s :=
  { toMInv := hi.toMInv.sweepDR hR
    nvS := hi.nvS
    nvF := hi.nvF
    anch := hi.anch
    spineNd := hi.spineNd
    spineDom := hi.spineDom
    catchOK := CatchOK.of_st (m := m.sweepR (RootsD R m.blk)) (m' := (m.sweepDR R)) rfl (Nat.le_refl _)
      (sweepDR_blkLe R m)
      (hi.catchOK.sweepR (R := RootsD R m.blk) (rootsD_of hR))
    cover := hi.cover.sweepDR
    pinOut := hi.pinOut
    pinIn := hi.pinIn
    dtorOut := hi.dtorOut
    dtorIn := hi.dtorIn }

/-- The packages in memory are the slots' and the blocks', which the marking
    sweep keeps or marks (a marked block owns what it owned and its holders
    read nothing of it); a marked block's destructor is its `arc` block's. -/
theorem MemCodes.sweepDR {P : Prog} (h : MemCodes P m) : MemCodes P ((m.sweepDR R)) := by
  refine ⟨h.1, fun k bl fs te ms e cs hk hs => ?_, fun k bl hk => ?_⟩
  · rcases sweepBlkD_some hk with ⟨hk0, _⟩ | ⟨bl0, hk0, _, hp, rfl⟩
    · exact h.2.1 k bl fs te ms e cs hk0 hs
    · rcases hs with hs | hs
      · rw [hp.tree hk0] at hs; exact h.2.1 k bl0 fs te ms e cs hk0 (.inl hs)
      · rw [Blk.mark_rd] at hs; cases hs
  · rcases sweepBlkD_some hk with ⟨hk0, _⟩ | ⟨bl0, hk0, _, hp, rfl⟩
    · exact h.2.2 k bl hk0
    · exact h.2.2 k bl0 hk0

/-! The marking sweep from the store's own slots (`Mem.sweepD`), A2's. -/

theorem sweepD_blkLe (m : Mem) : BlkLe (m.sweepR (RootsD m.vals m.blk)).blk m.sweepD.blk := sweepDR_blkLe m.vals m

theorem HeapOK.sweepD (hh : HeapOK m) : HeapOK m.sweepD := hh.sweepDR

/-- **The marking sweep keeps the memory invariant.** -/
theorem MInv.sweepD {Γ : Ctx} (hi : MInv m Γ) : MInv m.sweepD Γ := hi.sweepDR fun _ h => h

/-- **The marking sweep keeps `Covers`.** -/
theorem Covers.sweepD (hc : Covers m) : Covers m.sweepD := hc.sweepDR

/-- **The marking sweep keeps the invariant** of a running configuration. -/
theorem Inv.sweepD {Γ : Ctx} {F : List Var} {s : Stmt} (hi : Inv m Γ F s) : Inv m.sweepD Γ F s :=
  hi.sweepDR fun _ h => h

theorem MemCodes.sweepD {P : Prog} (h : MemCodes P m) : MemCodes P m.sweepD := h.sweepDR

/-- **When no slot holds a value and the marking sweep leaves no orphan, it
    leaves no block**: every block it keeps is reached from a pinned
    payload, whose block it leaves an orphan. -/
theorem Mem.sweepD_empty (h : ∀ x o v, m.st x ≠ some ⟨o, some v⟩) (hn : ¬ Orphan m.sweepD) (k : Nat) :
    m.sweepD.blk k = none := by
  -- a root of the marking sweep is a pinned block's payload, and that block is left an orphan
  have hroot : ∀ v, RootsD m.vals m.blk v → False := by
    rintro v ((⟨x, sl, hx, hro⟩ | ⟨k0, n, f, u, hk0⟩) | ⟨k0, n, f, u, kd, htop, hk0⟩)
    · rcases hro with rfl | ⟨w, _, _, _, rfl, _, _⟩ <;> exact h x _ _ hx
    · have hp : Pinned m.vals m.blk k0 := Or.inr ⟨n, f, u, v, hk0⟩
      by_cases hr : Reached (RootsD m.vals m.blk) m.blk k0
      · exact hn ⟨k0, n, f, u, v, sweepBlkD_reached hk0 hr⟩
      · exact hn ⟨k0, n, f, u, v, sweepBlkD_pinned hk0 hr hp⟩
    · have hp : Pinned m.vals m.blk k0 := Or.inl htop
      by_cases hr : Reached (RootsD m.vals m.blk) m.blk k0
      · exact htop.not_reached hr
      · exact hn ⟨k0, n, f, u, v, sweepBlkD_pinned hk0 hr hp⟩
  cases hk : m.sweepD.blk k with
  | none => rfl
  | some bl =>
    exfalso
    rcases sweepBlkD_some hk with ⟨_, hr⟩ | ⟨bl0, hk0, _, hp, rfl⟩
    · have : ∀ {k}, Reached (RootsD m.vals m.blk) m.blk k → False := by
        intro k hr
        induction hr with
        | root hv _ => exact hroot _ hv
        | pay _ _ _ ih => exact ih
      exact this hr
    · obtain ⟨n, f, u, p, he⟩ := hp.mark hk0
      exact hn ⟨k, n, f, u, p, by rw [← he]; exact hk⟩

/-- A block nothing refers to, from the roots nor from any block's payload,
    is reached from none. -/
theorem Reached.none_refers {R : Val → Prop} {B : Nat → Option Blk} {k : Nat}
    (hR : ∀ v, R v → ¬ Refers B v k) (hB : ∀ k' bl', B k' = some bl' → ¬ Refers B bl'.keeps k) :
    ¬ Reached R B k := by
  intro h
  cases h with
  | root hv hr => exact hR _ hv hr
  | pay _ hk hr => exact hB _ _ hk hr

/-- **A share a slot holds keeps its block as it was** (the witness's first
    drop: the clone's scope ends, the other share is still in a slot). -/
theorem Mem.sweepD_keeps {k : Nat} {bl : Blk} (hk : m.blk k = some bl) {x : Var} {v : Val}
    (hx : m.st x = some ⟨true, some v⟩) (hr : Refers m.blk v k) : m.sweepD.blk k = some bl :=
  sweepBlkD_reached hk (.root (Or.inl (Or.inl ⟨x, _, hx, Or.inl rfl⟩)) hr)

/-- Agora #831: a block whose payload the marking sweep reads as a root of
    its top-orphan test when no root reaches it: an `arc` or a lock block of
    a destructor type (an orphan to be, `CandPay`) or a `dead` one
    (`DeadPay`), its payload in it: the shape of a pinned block
    (`Pinned.shape`).  A view (Agora #804) is none. -/
def Blk.Pins (bl : Blk) : Prop :=
  ∃ n f u p kd, bl = ⟨Ty.nest n (.dtor f u), kd, some p⟩ ∧ (kd = .arc ∨ kd = .lock ∨ kd = .dead)

/-- Agora #831: **the blocks `U` are cut off from the roots `R`**: no root
    refers to one, and a block whose payload refers to one is in `U` itself
    and pins nothing (`Blk.Pins`: it is no orphan to be and no `dead`
    block, whose payload would be a root of the top-orphan test).  So no
    block of `U` is reached from the marking sweep's roots, nor from an
    orphan to be's payload (`CutOff.not_reached`).  `U = {k}` is "nothing
    refers to `k`" (`CutOff.one`); a lock block and the view a dropped read
    guard left (unreached, not yet swept, its payload a share of the lock)
    are cut off together. -/
def CutOff (R : Val → Prop) (B : Nat → Option Blk) (U : Nat → Prop) : Prop :=
  (∀ v, R v → ∀ j, U j → ¬ Refers B v j) ∧
    ∀ k' bl' j, B k' = some bl' → U j → Refers B bl'.keeps j → U k' ∧ ¬ bl'.Pins

/-- A block nothing refers to, from the roots nor from any block's payload,
    is cut off alone. -/
theorem CutOff.one {R : Val → Prop} {B : Nat → Option Blk} {k : Nat}
    (hv : ∀ v, R v → ¬ Refers B v k) (hb : ∀ k' bl', B k' = some bl' → ¬ Refers B bl'.keeps k) :
    CutOff R B (· = k) :=
  ⟨fun v hv' _ hj hr => hv v hv' (hj ▸ hr), fun k' bl' _ hk' hj hr => absurd (hj ▸ hr) (hb k' bl' hk')⟩

/-- **No block cut off is reached** from the roots of the marking sweep's
    top-orphan test: the roots, the `dead` blocks' payloads and the orphans
    to be's. -/
theorem CutOff.not_reached {R : Val → Prop} {B : Nat → Option Blk} {U : Nat → Prop} (h : CutOff R B U)
    {j : Nat} (hr : Reached (fun v => Roots0 R B v ∨ CandPay R B v) B j) : ¬ U j := by
  induction hr with
  | root hv hr =>
    rename_i v j
    intro hj
    rcases hv with (hv | ⟨k0, n, f, u, hk0⟩) | ⟨k0, n, f, u, kd, hc, hk0⟩
    · exact h.1 v hv j hj hr
    · exact (h.2 k0 _ j hk0 hj (by simpa [Blk.keeps] using hr)).2
        ⟨n, f, u, v, .dead, rfl, Or.inr (Or.inr rfl)⟩
    · obtain ⟨n', f', u', p', kd', hkd', hk'⟩ := hc.1
      rw [hk0] at hk'
      simp only [Option.some.injEq, Blk.mk.injEq] at hk'
      obtain ⟨-, rfl, -⟩ := hk'
      exact (h.2 k0 _ j hk0 hj (by simpa [Blk.keeps] using hr)).2
        ⟨n, f, u, v, kd, rfl, hkd'.elim Or.inl (fun e => Or.inr (Or.inl e))⟩
  | pay _ hk hr ih => exact fun hj => ih (h.2 _ _ _ hk hj hr).1

/-- **A cut-off `arc` or lock block of a destructor value, its payload in it,
    is a top orphan.** -/
theorem CutOff.top {R : Val → Prop} {B : Nat → Option Blk} {U : Nat → Prop} (h : CutOff R B U)
    {k n f : Nat} {u : Ty} {p : Val} {kd : BKind} (hkd : kd = .arc ∨ kd = .lock)
    (hk : B k = some ⟨Ty.nest n (.dtor f u), kd, some p⟩) (hU : U k) : TopOrphan R B k :=
  ⟨⟨⟨n, f, u, p, kd, hkd, hk⟩, fun hr => h.not_reached (hr.roots fun _ h => Or.inl h) hU⟩,
    fun hr => h.not_reached hr hU⟩

/-- **Agora #831: a cut-off `arc` or lock block of a destructor value is
    marked `dead` by the marking sweep**, its payload in it: blocks may still
    refer to it, so long as they are cut off too (a dropped read guard's
    view, not yet swept). -/
theorem sweepBlkD_marks {R : Val → Prop} {B : Nat → Option Blk} {U : Nat → Prop} (h : CutOff R B U)
    {k n f : Nat} {u : Ty} {p : Val} {kd : BKind} (hkd : kd = .arc ∨ kd = .lock)
    (hk : B k = some ⟨Ty.nest n (.dtor f u), kd, some p⟩) (hU : U k) :
    sweepBlkD R B k = some ⟨Ty.nest n (.dtor f u), .dead, some p⟩ := by
  have htop := h.top hkd hk hU
  exact sweepBlkD_pinned hk htop.not_reached (Or.inl htop)

/-- **An `arc` block of a destructor value (Agora #755: or of a drained
    `Vec` of them; or a lock block of a destructor value, `Locked D`, its
    payload in) that nothing refers to any more is marked `dead`, its
    payload in it** (the witness's last drop): no
    slot's value and no block's payload refers to it, so it is a top orphan.
    (Agora #831: the case `U = {k}` of `Mem.sweepD_marks_cut`.) -/
theorem Mem.sweepD_marks {k n f : Nat} {u : Ty} {p : Val} {kd : BKind} (hkd : kd = .arc ∨ kd = .lock)
    (hk : m.blk k = some ⟨Ty.nest n (.dtor f u), kd, some p⟩)
    (hv : ∀ x o v, m.st x = some ⟨o, some v⟩ → ¬ Refers m.blk v k)
    (hb : ∀ k' bl', m.blk k' = some bl' → ¬ Refers m.blk bl'.keeps k) :
    m.sweepD.blk k = some ⟨Ty.nest n (.dtor f u), .dead, some p⟩ :=
  sweepBlkD_marks (CutOff.one (fun _ ⟨x, sl, hx, hro⟩ hr => by
    obtain ⟨w, hw, hrw⟩ := hro.refers hr
    obtain ⟨o, val⟩ := sl; simp only at hw; subst hw
    exact hv x o w hx hrw) hb) hkd hk rfl

/-- **Agora #831: ... and so is one cut off from the slots together with
    blocks that still refer to it** (`CutOff`): a lock block whose last
    share is gone, and the view of it a read guard dropped after it left,
    unreached and not yet swept. -/
theorem Mem.sweepD_marks_cut {U : Nat → Prop} (hc : CutOff m.vals m.blk U) {k n f : Nat} {u : Ty} {p : Val}
    {kd : BKind} (hkd : kd = .arc ∨ kd = .lock)
    (hk : m.blk k = some ⟨Ty.nest n (.dtor f u), kd, some p⟩) (hU : U k) :
    m.sweepD.blk k = some ⟨Ty.nest n (.dtor f u), .dead, some p⟩ :=
  sweepBlkD_marks hc hkd hk hU

end

/-! ### Chains through the marked blocks -/

/-- What a value refers to among the marking sweep's blocks, it referred to
    before: a kept block is as it was, and a marked one is read by no one. -/
theorem Refers.of_sweepBlkD {R : Val → Prop} {B : Nat → Option Blk} {v : Val} {k : Nat}
    (h : Refers (sweepBlkD R B) v k) : Refers B v k := by
  rcases h with h | ⟨bl, hk, h⟩
  · exact .inl h
  · rcases sweepBlkD_some hk with ⟨hk0, _⟩ | ⟨bl0, _, _, _, rfl⟩
    · exact .inr ⟨bl, hk0, h⟩
    · exact absurd h.1 (by simp)

/-- ... so what a set of roots reaches among them, it reached before. -/
theorem Reached.of_sweepBlkD {R' R : Val → Prop} {B : Nat → Option Blk} {k : Nat}
    (h : Reached R' (sweepBlkD R B) k) : Reached R' B k := by
  induction h with
  | root hv hr => exact .root hv (Refers.of_sweepBlkD hr)
  | pay _ hk hr ih =>
    rcases sweepBlkD_some hk with ⟨hk0, _⟩ | ⟨bl0, hk0, _, _, rfl⟩
    · exact .pay ih hk0 (Refers.of_sweepBlkD hr)
    · exact .pay ih hk0 (by simpa [Blk.keeps] using Refers.of_sweepBlkD hr)

/-- What roots among the marking sweep's reach, they reach among its blocks:
    the chains run through blocks it keeps as they were. -/
theorem Reached.sweepBlkD {R' R : Val → Prop} {B : Nat → Option Blk} (hR : ∀ v, R' v → RootsD R B v)
    {k : Nat} (h : Reached R' B k) : Reached R' (sweepBlkD R B) k := by
  induction h with
  | root hv hr =>
    rename_i v k
    refine .root hv ?_
    rcases hr with h | ⟨bl, hk, h⟩
    · exact Or.inl h
    · exact Or.inr ⟨bl, sweepBlkD_reached hk (.root (hR _ hv) (Or.inr ⟨bl, hk, h⟩)), h⟩
  | pay hr' hk hr ih =>
    rename_i k k' bl
    refine .pay ih (sweepBlkD_reached hk (hr'.roots hR)) ?_
    rcases hr with h | ⟨bl', hk', h⟩
    · exact Or.inl h
    · exact Or.inr ⟨bl', sweepBlkD_reached hk' (.pay (hr'.roots hR) hk (Or.inr ⟨bl', hk', h⟩)), h⟩

end A2

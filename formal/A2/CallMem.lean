module

public import A2.Bind

@[expose] public section

/-! A2 — the memory side of the call step: the store after binding the
parameters satisfies the invariant in the context the call sets up. -/

namespace A2

/-- Owned trees that only change owner keep one owner per allocation. -/
theorem HeapOK.relabel {m m' : Mem} (hh : HeapOK m) (ha : m'.alloc = m.alloc) (hn : m'.nid = m.nid)
    (hsrc : ∀ o T, OwnedAt m' o T → ∃ p, OwnedAt m p T)
    (hinj : ∀ o1 o2 T1 T2, o1 ≠ o2 → OwnedAt m' o1 T1 → OwnedAt m' o2 T2 →
      ∃ p1 p2, p1 ≠ p2 ∧ OwnedAt m p1 T1 ∧ OwnedAt m p2 T2) (hb : m'.blk = m.blk := by rfl) : HeapOK m' where
  nodup o T hT := by obtain ⟨p, hp⟩ := hsrc o T hT; exact hh.nodup p T hp
  disj o1 o2 T1 T2 hne h1 h2 := by
    obtain ⟨p1, p2, hp, hp1, hp2⟩ := hinj o1 o2 T1 T2 hne h1 h2
    exact hh.disj p1 p2 T1 T2 hp hp1 hp2
  alloc o T hT i hi := by
    obtain ⟨p, hp⟩ := hsrc o T hT
    rw [ha, hn]; exact hh.alloc p T hp i hi
  blk := hh.blk.frame hb (by rw [hn]; exact Nat.le_refl _) (fun i _ => by rw [ha])
    (fun o T hT i hi => by obtain ⟨p, hp⟩ := hsrc o T hT; exact hh.notPay hp hi)
  views := by rw [hb]; exact hh.views

/-- A root whose slot is unchanged reaches the same memory, as long as every
    owned tree is still owned by someone. -/
theorem rootKeep_move {m m' : Mem} (hown : ∀ o T, OwnedAt m o T → ∃ o', OwnedAt m' o' T) {r : Var}
    (hr : m'.st r = m.st r) (hb : BlkLe m.blk m'.blk := by exact BlkLe.of_le fun _ _ h => h) : RootKeep m m' r := by
  have hin : ∀ n, InMem m n → InMem m' n := fun n h => by
    rcases h with ⟨o, T, hT, hs⟩ | ⟨k, bl, hk, hs⟩
    · obtain ⟨o2, h2⟩ := hown o T hT
      exact Or.inl ⟨o2, T, h2, hs⟩
    · exact Or.inr (InPay.grow hb ⟨k, bl, hk, hs⟩)
  refine RootKeep.of_slot hr fun n hn => ?_
  rcases hn with ⟨T0, hn, ht⟩ | ⟨v, c, hc, ht, hnode⟩ | ⟨v, d, o', l, hc, ht, hdata⟩ | ⟨v, k, q, hc, ht, hn⟩ |
    ⟨v, k, hc, ht, hn⟩
  · exact Or.inl ⟨T0, by rw [hr]; exact hn, ht⟩
  · obtain ⟨t, d, es, rfl⟩ := hnode.eq
    exact Or.inr (Or.inl ⟨v, c, by rw [hr]; exact hc, ht, (hin _ hnode.inMem).nodeAt rfl⟩)
  · exact Or.inr (Or.inr (Or.inl ⟨v, d, o', l, by rw [hr]; exact hc, ht, hdata.move hown hb⟩))
  · exact Or.inr (Or.inr (Or.inr (Or.inl ⟨v, k, q, by rw [hr]; exact hc, ht, hn⟩)))
  · exact Or.inr (Or.inr (Or.inr (Or.inr ⟨v, k, by rw [hr]; exact hc, ht, hn⟩)))

theorem SlotOK.clean {m : Mem} {E : Entry} {sl : Slot} (h : SlotOK m E sl) : SlotOK m E.clean sl := by
  unfold Entry.clean
  split
  · rename_i hc
    obtain ⟨ho, hown, hbor⟩ := h
    refine ⟨ho, fun hos => ?_, fun hos hl => ?_⟩
    · obtain ⟨ht, hw, hv⟩ := hown hos
      refine ⟨ht, hw, fun hl => ?_⟩
      rcases hc.2 with hi | hd
      · rw [hi] at ht; cases ht
      · simp only at hl; rw [hd] at hl; cases hl
    · simp only at hl
      rcases hc.2 with hi | hd
      · obtain ⟨v, hv, hok⟩ := hbor hos hl
        refine ⟨v, hv, ?_⟩
        simp only
        rw [hi] at hok ⊢
        exact hok.int_any
      · rw [hd] at hl; cases hl
  · exact h

theorem SlotOK.weakLive {m : Mem} {E0 E1 : Entry} {sl : Slot} (h : SlotOK m E0 sl) (ht : E1.ty = E0.ty)
    (hm : E1.mode = E0.mode) (hp : E1.path = E0.path) (hh : E1.held = E0.held)
    (hl : E1.live = true → E0.live = true) : SlotOK m E1 sl := by
  obtain ⟨ho, hown, hbor⟩ := h
  refine ⟨fun hd => by rw [hm]; exact ho (by rw [← hm]; exact hd), fun hos => ?_, fun hos hl1 => ?_⟩
  · obtain ⟨h1, h2, h3⟩ := hown hos
    exact ⟨by rw [ht]; exact h1, by rw [ht]; exact h2, fun hl1 => by rw [ht, hh]; exact h3 (hl hl1)⟩
  · obtain ⟨v, hv, hok⟩ := hbor hos (hl hl1)
    exact ⟨v, hv, by rw [ht, hp, hh]; exact hok⟩

/-- The store once the call step is taken. -/
def callMem (m m1 : Mem) (fn : Fn) (x : Var) : Mem :=
  { (m1.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩ with nv := m.nv + fn.nvars }

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {m : Mem} {base : Nat}

theorem args_lt (h : CallH P Γ F x fn args base) : ∀ a ∈ args, a < base := by
  intro a ha
  obtain ⟨i, hi, rfl⟩ := mem_args ha
  exact h.argLt (h.len ▸ hi)

theorem sink_distinct (h : CallH P Γ F x fn args base) :
    ∀ (k k' : Nat) (a : Var), k < k' → (∃ t, fn.params[k]? = some (PMode.sink, t)) → args[k]? = some a →
      args[k']? ≠ some a := by
  intro k k' a hkk ⟨t, hk⟩ ha ha'
  have hkl := lt_of_get hk
  have hk'l : k' < args.length := (List.getElem?_eq_some_iff.mp ha').1
  have he : args.getD k' 0 = args.getD k 0 := by simp [List.getD, ha, ha']
  have := h.moving hkl (h.len ▸ hk'l) (by rw [get_of hk]; rfl) he
  omega

theorem bind (h : CallH P Γ F x fn args m.nv) {m1 : Mem} (hb : BindParams m fn.params args m.nv 0 m1) :
    m1.alloc = m.alloc ∧ m1.nid = m.nid ∧ m1.nv = m.nv ∧ m1.st = bindSt m fn.params args m.nv 0 m.st :=
  bind_spec hb h.args_lt h.sink_distinct (fun _ _ => rfl)

theorem getD_of {k : Nat} (hk : k < args.length) : args[k]? = some (args.getD k 0) := by
  simp [List.getD, hk]

/-- The slots after the call step. -/
theorem st_x (h : CallH P Γ F x fn args m.nv) (m1 : Mem) :
    (callMem m m1 fn x).st x = some ⟨fn.resOwn, none⟩ := by
  have : x ≠ m.nv + fn.params.length := fun e => by have := vlt h.xlt; have := veq e; omega
  simp [callMem, upd_ne _ _ this]

theorem st_r (m1 : Mem) :
    (callMem m m1 fn x).st (m.nv + fn.params.length) = some ⟨fn.resOwn, none⟩ := by
  simp [callMem]

theorem st_bind (h : CallH P Γ F x fn args m.nv) {m1 : Mem} {y : Var} (hyx : y ≠ x)
    (hyr : y ≠ m.nv + fn.params.length) (hb : BindParams m fn.params args m.nv 0 m1) :
    (callMem m m1 fn x).st y = bindSt m fn.params args m.nv 0 m.st y := by
  simp [callMem, upd_ne _ _ hyx, upd_ne _ _ hyr, (h.bind hb).2.2.2]

theorem slot_ne (h : CallH P Γ F x fn args m.nv) {k : Nat} (hk : k < fn.params.length) :
    m.nv + 0 + k ≠ x ∧ m.nv + 0 + k ≠ m.nv + fn.params.length := by
  refine ⟨fun e => ?_, fun e => ?_⟩
  · have := vlt h.xlt; have := veq e; omega
  · have := veq e; omega

theorem arg_ne (h : CallH P Γ F x fn args m.nv) {k : Nat} (hk : k < fn.params.length) :
    args.getD k 0 ≠ x ∧ args.getD k 0 ≠ m.nv + fn.params.length := by
  obtain ⟨Ea, hEa, _⟩ := h.arg k hk
  refine ⟨fun e => (by rw [e, h.fresh] at hEa; cases hEa), fun e => ?_⟩
  have := vlt (h.argLt hk); have := veq e; omega

theorem st_inp (h : CallH P Γ F x fn args m.nv) {m1 : Mem} (hb : BindParams m fn.params args m.nv 0 m1)
    {k : Nat} {t : Ty} (hk : fn.params[k]? = some (.inp, t)) :
    (callMem m m1 fn x).st (m.nv + 0 + k) = some ⟨false, (m.st (args.getD k 0)).bind lendSlot⟩ := by
  have hkl := lt_of_get hk
  rw [h.st_bind (h.slot_ne hkl).1 (h.slot_ne hkl).2 hb]
  exact (bindSt_slot fn.params args m.nv 0 m.st h.args_lt k _ .inp t hk (getD_of (h.len ▸ hkl))).1 rfl

theorem st_sink (h : CallH P Γ F x fn args m.nv) {m1 : Mem} (hb : BindParams m fn.params args m.nv 0 m1)
    {k : Nat} {t : Ty} (hk : fn.params[k]? = some (.sink, t)) :
    (callMem m m1 fn x).st (m.nv + 0 + k) = some ⟨true, (m.st (args.getD k 0)).bind Slot.val⟩ := by
  have hkl := lt_of_get hk
  rw [h.st_bind (h.slot_ne hkl).1 (h.slot_ne hkl).2 hb]
  exact (bindSt_slot fn.params args m.nv 0 m.st h.args_lt k _ .sink t hk (getD_of (h.len ▸ hkl))).2 rfl

theorem st_sinkArg (h : CallH P Γ F x fn args m.nv) {m1 : Mem} (hb : BindParams m fn.params args m.nv 0 m1)
    {k : Nat} {t : Ty} (hk : fn.params[k]? = some (.sink, t)) :
    (callMem m m1 fn x).st (args.getD k 0) = some ⟨true, none⟩ := by
  have hkl := lt_of_get hk
  rw [h.st_bind (h.arg_ne hkl).1 (h.arg_ne hkl).2 hb]
  refine bindSt_arg fn.params args m.nv 0 m.st h.args_lt k _ t hk (getD_of (h.len ▸ hkl)) ?_
  intro k' t' hkk _ he
  exact h.sink_distinct k k' _ hkk ⟨t, hk⟩ (getD_of (h.len ▸ hkl)) he

/-- A binding the call step does not touch. -/
def Untouched (fn : Fn) (args : List Var) (base : Nat) (x y : Var) : Prop :=
  y ≠ x ∧ y ≠ base + fn.params.length ∧
  (∀ k (p : PMode × Ty), fn.params[k]? = some p → (∀ b, p.1 ≠ .inout b) → y ≠ base + 0 + k) ∧
  (∀ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) → args[k]? ≠ some y)

theorem st_other (h : CallH P Γ F x fn args m.nv) {m1 : Mem} (hb : BindParams m fn.params args m.nv 0 m1)
    {y : Var} (hu : Untouched fn args m.nv x y) : (callMem m m1 fn x).st y = m.st y := by
  obtain ⟨hyx, hyr, hs, ha⟩ := hu
  rw [h.st_bind hyx hyr hb]
  exact bindSt_other fn.params args m.nv 0 m.st y hs ha

theorem untouched_lt (h : CallH P Γ F x fn args m.nv) {y : Var} (hy : y < m.nv) (hyx : y ≠ x)
    (hs : ∀ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) → args.getD k 0 ≠ y) :
    Untouched fn args m.nv x y := by
  refine ⟨hyx, fun e => ?_, fun k p _ _ e => ?_, fun k t hk he => ?_⟩
  · have := vlt hy; have := veq e; omega
  · have := vlt hy; have := veq e; omega
  · have hkl := lt_of_get hk
    rw [getD_of (h.len ▸ hkl)] at he
    exact hs k t hk (Option.some.inj he)

theorem dom_lt (hi : MInv m Γ) {y : Var} {sl : Slot} (hy : m.st y = some sl) : y < m.nv :=
  hi.nvSt y (by rw [hy]; rfl)

theorem x_none (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) : m.st x = none := by
  have := hi.dom x; rw [h.fresh] at this; cases h' : m.st x <;> simp_all

/-- Every tree owned before the call is owned after it. -/
theorem own_dst (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {o : Var} {T : Val} (hT : OwnedAt m o T) :
    ∃ o', OwnedAt (callMem m m1 fn x) o' T := by
  by_cases hs : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = o
  · obtain ⟨k, t, hk, rfl⟩ := hs
    refine ⟨m.nv + 0 + k, ?_⟩
    unfold OwnedAt at hT ⊢
    rw [h.st_sink hb hk, hT]; rfl
  · have hox : o ≠ x := fun e => by unfold OwnedAt at hT; rw [e, h.x_none hi] at hT; cases hT
    refine ⟨o, ?_⟩
    unfold OwnedAt at hT ⊢
    rw [h.st_other hb (h.untouched_lt (dom_lt hi hT) hox (fun k t hk he => hs ⟨k, t, hk, he⟩)), hT]

/-- ... and every tree owned after it was owned before, by the argument a
    `sink` parameter took it from or by the same binding. -/
theorem own_src (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {o : Var} {T : Val} (hT : OwnedAt (callMem m m1 fn x) o T) :
    (∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ o = m.nv + 0 + k ∧
      OwnedAt m (args.getD k 0) T) ∨
    (OwnedAt m o T ∧ ∀ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) → args.getD k 0 ≠ o) := by
  unfold OwnedAt at hT
  by_cases hox : o = x
  · subst hox; rw [h.st_x] at hT; simp at hT
  by_cases hor : o = m.nv + fn.params.length
  · subst hor; rw [st_r] at hT; simp at hT
  by_cases hsl : ∃ (k : Nat) (p : PMode × Ty), fn.params[k]? = some p ∧ (∀ b, p.1 ≠ .inout b) ∧ o = m.nv + 0 + k
  · obtain ⟨k, ⟨pm, t⟩, hk, hp, rfl⟩ := hsl
    cases pm with
    | inp => rw [h.st_inp hb hk] at hT; cases hT
    | sink =>
      rw [h.st_sink hb hk] at hT
      refine Or.inl ⟨k, t, hk, rfl, ?_⟩
      unfold OwnedAt
      cases hs : m.st (args.getD k 0) with
      | none => rw [hs] at hT; cases hT
      | some sl =>
        rw [hs] at hT
        obtain ⟨Ea, hEa, _, hok, _⟩ := h.arg k (lt_of_get hk)
        obtain ⟨sl', hsl', _, hso, _⟩ := hi.slotS _ Ea hEa (hi.noDyn _ Ea hEa)
        rw [hs] at hsl'; cases hsl'
        rw [get_of hk] at hok
        obtain ⟨own, val⟩ := sl
        simp only [Option.bind_some, Option.some.injEq, Slot.mk.injEq, true_and] at hT
        have hown : own = true := by
          simp only at hso; rw [hso, hok.2.1]; rfl
        subst hT hown; rfl
    | inout b => exact absurd rfl (hp b)
  by_cases hsa : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = o
  · obtain ⟨k, t, hk, rfl⟩ := hsa
    rw [h.st_sinkArg hb hk] at hT; cases hT
  have hu : Untouched fn args m.nv x o := by
    refine ⟨hox, hor, fun k p hk hp he => hsl ⟨k, p, hk, hp, he⟩, fun k t hk he => ?_⟩
    have hkl := lt_of_get hk
    rw [getD_of (h.len ▸ hkl)] at he
    exact hsa ⟨k, t, hk, Option.some.inj he⟩
  rw [h.st_other hb hu] at hT
  exact Or.inr ⟨hT, fun k t hk he => hsa ⟨k, t, hk, he⟩⟩

theorem heap (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) : HeapOK (callMem m m1 fn x) := by
  obtain ⟨ha, hn, _, _⟩ := h.bind hb
  refine hi.heap.relabel (by simp [callMem, ha]) (by simp [callMem, hn]) (fun o T hT => ?_)
    (fun o1 o2 T1 T2 hne h1 h2 => ?_) hb.blk
  · rcases h.own_src hi hb hT with ⟨k, t, _, _, hT'⟩ | ⟨hT', _⟩
    · exact ⟨_, hT'⟩
    · exact ⟨_, hT'⟩
  · rcases h.own_src hi hb h1 with ⟨k1, t1, hk1, rfl, hT1⟩ | ⟨hT1, hn1⟩ <;>
    rcases h.own_src hi hb h2 with ⟨k2, t2, hk2, rfl, hT2⟩ | ⟨hT2, hn2⟩
    · refine ⟨_, _, fun e => hne ?_, hT1, hT2⟩
      have := h.moving (lt_of_get hk2) (lt_of_get hk1) (by rw [get_of hk2]; rfl) e
      rw [this]
    · exact ⟨_, _, hn2 k1 t1 hk1, hT1, hT2⟩
    · exact ⟨_, _, fun e => hn1 k2 t2 hk2 e.symm, hT1, hT2⟩
    · exact ⟨_, _, hne, hT1, hT2⟩

theorem rootKeep (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {r : Var} (hu : Untouched fn args m.nv x r) :
    RootKeep m (callMem m m1 fn x) r :=
  rootKeep_move (fun _ _ hT => h.own_dst hi hb hT) (h.st_other hb hu) (BlkLe.of_eq hb.blk)

theorem callPe_live (Γ : Ctx) (ps : List (PMode × Ty)) (args : List Var) (v : Var) :
    (callPe Γ ps args v).live = true := by
  unfold callPe; split
  · split <;> rfl
  · rfl

theorem with_live_true (E : Entry) (h : E.live = true) : { E with live := true } = E := by
  cases E; simp_all

theorem callPe_fresh (Γ : Ctx) (ps : List (PMode × Ty)) (args : List Var) (v : Var) :
    (callPe Γ ps args v).fresh = false := by
  unfold callPe; split
  · split <;> rfl
  · rfl

theorem callPe_heldFresh (Γ : Ctx) (ps : List (PMode × Ty)) (args : List Var) (v : Var) :
    (callPe Γ ps args v).heldFresh = false := by
  unfold callPe; split
  · split <;> rfl
  · rfl

theorem with_live_fresh (E : Entry) (h : E.live = true) (hf : E.fresh = false) (hh : E.heldFresh = false) :
    { E with live := true, fresh := false, heldFresh := false } = E := by
  cases E; simp_all

@[simp] theorem callS_R : (callS Γ F fn args base x).R = callR Γ args := rfl
theorem callS_pe (ht : fn.thruOn = []) : (callS Γ F fn args base x).pe = callPe Γ fn.params args :=
  thruPe_nil ht

/-- AGORA-937 (3d): a lent parameter where the call places it is its
    argument's entry, exactly (`canon_inp`: its region, substituted, gives
    back the argument's memory, and the lift keeps its names). -/
theorem canon_inp_eq (h : CallH P Γ F x fn args base) {k : Nat} {t : Ty}
    (hk : fn.params[k]? = some (.inp, t)) (hkt : k ∉ fn.thruOn) :
    (callS Γ F fn args base x).canon (sigCtx fn) ((callS Γ F fn args base x).ρ k) =
      some (callPe Γ fn.params args k) := by
  have hc : fn.thruOn.contains k = false := by simpa [List.contains_eq_mem] using hkt
  obtain ⟨E, hE, _, _, hvd⟩ := h.canon_inp hk hkt
  have hE' := h.canon_param hk
  rw [hE'] at hE; cases hE
  rw [hE']; congr 1
  have hlp : ((callS Γ F fn args base x).liftE k (paramE fn.params (.inp, t))).path =
      (callPe Γ fn.params args k).path := by simp [RSetup.liftE, paramE, h.pe_not hc]
  dsimp only at hvd
  rw [hlp] at hvd
  have hheld := List.append_cancel_left hvd
  rw [hheld]
  simp only [RSetup.liftE, paramE, ↓reduceIte, h.pe_not hc]
  exact with_live_fresh _ (callPe_live _ _ _ _) (callPe_fresh _ _ _ _) (callPe_heldFresh _ _ _ _)

/-- The bindings of the context the call sets up. -/
theorem ctx_cases (h : CallH P Γ F x fn args m.nv) (y : Var) (hy0 : ∀ k ∈ fn.thruOn, y ≠ m.nv + k) :
    (y = x ∧ (callS Γ F fn args m.nv x).canon (sigCtx fn) y = some (callX fn)) ∨
    (y = m.nv + fn.params.length ∧ (callS Γ F fn args m.nv x).canon (sigCtx fn) y =
      some ⟨fn.resTy, resMode fn, false, if (resMode fn).ownSlot then [] else (callS Γ F fn args m.nv x).A,
        ownHeld (resMode fn).ownSlot fn.resTy (callS Γ F fn args m.nv x).A, false, false, false, false⟩) ∨
    (∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.inp, t) ∧ y = m.nv + 0 + k ∧
      (callS Γ F fn args m.nv x).canon (sigCtx fn) y = some (callPe Γ fn.params args k)) ∨
    (∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ y = m.nv + 0 + k ∧
      (callS Γ F fn args m.nv x).canon (sigCtx fn) y =
        some ⟨t, .own, true, [], (if regioned (PMode.sink, t) then ((callS Γ F fn args m.nv x).σ (fn.nvars + k)).map
            (fun e => ⟨e.root, A2.comp e.kind .self⟩) else []) ++ (rds (callRen fn.params args m.nv) (if t.hasFn then symNames fn.params else []) ++
          ownHeld true t (callS Γ F fn args m.nv x).A), false, false, false, false⟩) ∨
    (∃ (k : Nat) (b : Eff) (t : Ty), fn.params[k]? = some (PMode.inout b, t) ∧ y = args.getD k 0 ∧
      (callS Γ F fn args m.nv x).canon (sigCtx fn) y =
        some ⟨t, .own, true, [], (if regioned (PMode.inout b, t) then ((callS Γ F fn args m.nv x).σ (fn.nvars + k)).map
            (fun e => ⟨e.root, A2.comp e.kind .self⟩) else []) ++ (rds (callRen fn.params args m.nv) (if t.hasFn then symNames fn.params else []) ++
          ownHeld true t (callS Γ F fn args m.nv x).A), false, false, false, false⟩) ∨
    ((∀ v, callRen fn.params args m.nv v ≠ y) ∧ y ≠ x ∧
      (callS Γ F fn args m.nv x).canon (sigCtx fn) y = (callPost Γ fn args y).map Entry.clean) ∨
    ((callS Γ F fn args m.nv x).canon (sigCtx fn) y = none ∧ ∃ v, fn.params.length < v ∧ y = m.nv + v) := by
  by_cases hyx : y = x
  · exact Or.inl ⟨hyx, by rw [hyx]; exact h.canon_x _⟩
  -- AGORA-937: a parameter holds, too, what its region stands for
  -- (`canon_param`); a region's index lies past the signature's, where the
  -- call binds nothing
  rcases RSetup.canon_cases_sub h.sOK (sigCtx fn) y with ⟨v, hv, hpv, hc⟩ | ⟨v, hv, hp, hc⟩ | ⟨hy, hc⟩
  · change callRen fn.params args m.nv v = y at hv
    rcases callRen_cases fn.params args m.nv v with ⟨b, t, hvp, hr⟩ | ⟨hnv, hr⟩
    · refine Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨v, b, t, hvp, by rw [← hv, hr], ?_⟩))))
      rw [← hv]; change (callS Γ F fn args m.nv x).canon (sigCtx fn) ((callS Γ F fn args m.nv x).ρ v) = _
      rw [h.canon_param hvp]; simp [RSetup.liftE, paramE, liftMode, Mode.ownSlot, callS, rds, PMode.isInp]
    · rw [hr] at hv; subst hv
      rcases Nat.lt_trichotomy v fn.params.length with hlt | heq | hgt
      · have hget : fn.params[v]? = some fn.params[v] := List.getElem?_eq_getElem hlt
        have hcp := h.canon_param hget
        change (callS Γ F fn args m.nv x).canon (sigCtx fn) (callRen fn.params args m.nv v) = _ at hcp
        rw [hr] at hcp; rw [hcp]
        generalize hp : fn.params[v] = p at hget
        obtain ⟨pm, t⟩ := p
        cases pm with
        | inp =>
          refine Or.inr (Or.inr (Or.inl ⟨v, t, hget, by simp, ?_⟩))
          have := h.canon_inp_eq hget (fun hm => hy0 v hm (by simp))
          change (callS Γ F fn args m.nv x).canon (sigCtx fn) (callRen fn.params args m.nv v) = _ at this
          rw [hr, hcp] at this
          -- (the goal reads the parameter as generalized)
          simpa only [hp] using this
        | sink =>
          refine Or.inr (Or.inr (Or.inr (Or.inl ⟨v, t, hget, by simp, ?_⟩)))
          simp [RSetup.liftE, paramE, liftMode, Mode.ownSlot, callS, rds, PMode.isInp]
        | inout b => exact absurd hget (hnv b t)
      · subst heq
        refine Or.inr (Or.inl ⟨rfl, ?_⟩)
        have hcr := h.canon_sig (sigCtx_res fn) (Nat.le_refl _) (fun hvl => absurd hvl (Nat.lt_irrefl _))
        change (callS Γ F fn args m.nv x).canon (sigCtx fn) (callRen fn.params args m.nv fn.params.length) = _
          at hcr
        rw [hr] at hcr; rw [hcr]
        simp [RSetup.liftE, resMode_ne' fn, RSetup.liftMode_resMode, rds]
      · refine Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr ⟨?_, v, hgt, rfl⟩)))))
        rw [hc, h.sigCtx_pi hgt, hpv]; rfl
  · have hgt : fn.params.length < v :=
      Nat.lt_of_not_le fun hle => by rw [h.isPi_sig hle] at hp; cases hp
    change callRen fn.params args m.nv v = y at hv
    rcases callRen_cases fn.params args m.nv v with ⟨b, t, hvp, _⟩ | ⟨_, hr⟩
    · exact absurd (lt_of_get hvp) (by omega)
    · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr ⟨hc, v, hgt, by rw [← hv, hr]⟩)))))
  · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨hy, hyx, by rw [hc, h.frame_of hy hyx]⟩)))))

theorem ctx_cases' (h : CallH P Γ F x fn args m.nv) (hton : fn.thruOn = []) (y : Var) :
    (y = x ∧ (callS Γ F fn args m.nv x).canon (sigCtx fn) y = some (callX fn)) ∨
    (y = m.nv + fn.params.length ∧ (callS Γ F fn args m.nv x).canon (sigCtx fn) y =
      some ⟨fn.resTy, resMode fn, false, if (resMode fn).ownSlot then [] else (callS Γ F fn args m.nv x).A,
        ownHeld (resMode fn).ownSlot fn.resTy (callS Γ F fn args m.nv x).A, false, false, false, false⟩) ∨
    (∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.inp, t) ∧ y = m.nv + 0 + k ∧
      (callS Γ F fn args m.nv x).canon (sigCtx fn) y = some (callPe Γ fn.params args k)) ∨
    (∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ y = m.nv + 0 + k ∧
      (callS Γ F fn args m.nv x).canon (sigCtx fn) y =
        some ⟨t, .own, true, [], (if regioned (PMode.sink, t) then ((callS Γ F fn args m.nv x).σ (fn.nvars + k)).map
            (fun e => ⟨e.root, A2.comp e.kind .self⟩) else []) ++ (rds (callRen fn.params args m.nv) (if t.hasFn then symNames fn.params else []) ++
          ownHeld true t (callS Γ F fn args m.nv x).A), false, false, false, false⟩) ∨
    (∃ (k : Nat) (b : Eff) (t : Ty), fn.params[k]? = some (PMode.inout b, t) ∧ y = args.getD k 0 ∧
      (callS Γ F fn args m.nv x).canon (sigCtx fn) y =
        some ⟨t, .own, true, [], (if regioned (PMode.inout b, t) then ((callS Γ F fn args m.nv x).σ (fn.nvars + k)).map
            (fun e => ⟨e.root, A2.comp e.kind .self⟩) else []) ++ (rds (callRen fn.params args m.nv) (if t.hasFn then symNames fn.params else []) ++
          ownHeld true t (callS Γ F fn args m.nv x).A), false, false, false, false⟩) ∨
    ((∀ v, callRen fn.params args m.nv v ≠ y) ∧ y ≠ x ∧
      (callS Γ F fn args m.nv x).canon (sigCtx fn) y = (callPost Γ fn args y).map Entry.clean) ∨
    ((callS Γ F fn args m.nv x).canon (sigCtx fn) y = none ∧ ∃ v, fn.params.length < v ∧ y = m.nv + v) :=
  h.ctx_cases y (fun k hk => by rw [hton] at hk; cases hk)

/-- AGORA-1316: the bindings of the context the call sets up with `thru`
    parameters: a `thru` parameter's slot, a borrow of its argument, or else
    as without them (`ctx_cases`). -/
theorem ctx_casesT (h : CallH P Γ F x fn args m.nv) (y : Var) :
    (∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.inp, t) ∧ k ∈ fn.thruOn ∧ y = m.nv + 0 + k ∧
      (callS Γ F fn args m.nv x).canon (sigCtxT fn) y =
        some ⟨t, .bor, true, ⟨argRootOf Γ (args.getD k 0), (argKindOf Γ (args.getD k 0)).coarse⟩ ::
          (callS Γ F fn args m.nv x).A, (callS Γ F fn args m.nv x).A, false, false, false, false⟩) ∨
    ((∀ k ∈ fn.thruOn, y ≠ m.nv + k) ∧ (callS Γ F fn args m.nv x).canon (sigCtxT fn) y = (callS Γ F fn args m.nv x).canon (sigCtx fn) y) := by
  have hρ : ∀ {k t}, fn.params[k]? = some (PMode.inp, t) → (callS Γ F fn args m.nv x).ρ k = m.nv + k := fun {k t} hk => by
    rw [h.ρ_le (Nat.le_of_lt (lt_of_get hk))]; unfold callRen; rw [hk]
  by_cases hy : ∃ k ∈ fn.thruOn, y = m.nv + k
  · obtain ⟨k, hk, rfl⟩ := hy
    obtain ⟨t, hkt⟩ := Fn.mem_thruOn hk
    refine Or.inl ⟨k, t, hkt, hk, by simp, ?_⟩
    rw [← hρ hkt]; exact h.canonT_thru_eq hk hkt
  · have hy0 : ∀ k ∈ fn.thruOn, y ≠ m.nv + k := fun k hk he => hy ⟨k, hk, he⟩
    refine Or.inr ⟨hy0, h.canonT_off fun q hq he => ?_⟩
    obtain ⟨tq, hqt⟩ := Fn.mem_thruOn hq
    rw [hρ hqt] at he; exact hy0 q hq he.symm

theorem frame_untouched (h : CallH P Γ F x fn args m.nv) {y : Var} (hy : ∀ v, callRen fn.params args m.nv v ≠ y)
    (hyx : y ≠ x) (hs : ∀ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) → args.getD k 0 ≠ y) :
    Untouched fn args m.nv x y := by
  refine ⟨hyx, fun e => hy fn.params.length (by rw [ren_res, e]), fun k p hk hp e => ?_, fun k t hk he => ?_⟩
  · apply hy k
    unfold callRen; rw [hk]
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inout b => exact absurd rfl (hp b)
    | _ => simpa using e.symm
  · have hkl := lt_of_get hk
    rw [getD_of (h.len ▸ hkl)] at he
    exact hs k t hk (Option.some.inj he)

theorem high_untouched (h : CallH P Γ F x fn args m.nv) {v : Nat} (hv : fn.params.length < v) :
    Untouched fn args m.nv x (m.nv + v) := by
  refine ⟨fun e => ?_, fun e => ?_, fun k p hk _ e => ?_, fun k t hk he => ?_⟩
  · have := vlt h.xlt; have := veq e; omega
  · have := veq e; omega
  · have := lt_of_get hk; have := veq e; omega
  · have := vlt (h.args_lt _ (List.mem_of_getElem? he)); omega

/-- A root reached from an argument in memory, other than a moved argument,
    is untouched. -/
theorem argRoot_untouched (h : CallH P Γ F x fn args m.nv) {j : Nat} (hj : j < fn.params.length)
    {r : Var} {Er : Entry} (hEr : Γ r = some Er) (hr : r ∈ roots (memDeps (argE Γ (args.getD j 0)).vdeps)) :
    Untouched fn args m.nv x r := by
  refine h.untouched_lt (h.domlt _ _ hEr) (fun e => by rw [e, h.fresh] at hEr; cases hEr) ?_
  intro k t hk he
  exact h.moving_root (lt_of_get hk) hj (by rw [get_of hk]; rfl) (he ▸ hr)

theorem R_untouched (h : CallH P Γ F x fn args m.nv) {r : Var} (hr : r ∈ callR Γ args) :
    Untouched fn args m.nv x r := by
  obtain ⟨a, ha, _, hrh⟩ := mem_callR.mp hr
  obtain ⟨j, hj, rfl⟩ := mem_args ha
  obtain ⟨_, Er, hEr, _⟩ := h.R_facts hr
  exact h.argRoot_untouched (h.len ▸ hj) hEr (held_memDeps_vdeps hrh)

theorem keep_R (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) :
    ∀ dep ∈ allKinds (callR Γ args), VKeep m (callMem m m1 fn x) dep ∧ HKeep m (callMem m m1 fn x) dep := by
  intro dep hd
  have hk := h.rootKeep hi hb (h.R_untouched (RSetup.mem_allKinds hd))
  exact ⟨hk.vkeep (BlkLe.of_eq hb.blk), hk.hkeep⟩

/-- What the arguments hold is lent out for the call (views), or held by name. -/
theorem keep_A (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) :
    ∀ dep ∈ (callS Γ F fn args m.nv x).A, VKeep m (callMem m m1 fn x) dep ∧ HKeep m (callMem m m1 fn x) dep := by
  intro dep hd
  rcases RSetup.mem_A.mp hd with hd | hd
  · exact h.keep_R hi hb dep ((callS Γ F fn args m.nv x).compAll_Rd_ak h.sOK
      ((callS Γ F fn args m.nv x).compAll_Rf h.sOK hd))
  · have hn := h.sOK.N_name dep hd
    obtain ⟨r, k⟩ := dep
    cases k with
    | name b t => exact ⟨vkeep_name _ _ r b t, hkeep_name _ _ r b t⟩
    | _ => simp [Kind.isName] at hn

/-- What an argument holds: views the call holds still, or names — of the
    frame, or of `inout` arguments by the callee's symbolic names. -/
theorem held_cases (h : CallH P Γ F x fn args m.nv) {j : Nat} (hj : j < fn.params.length) {Ea : Entry}
    (hEa : Γ (args.getD j 0) = some Ea) (hn : Ea.ty ≠ .int) :
    ∀ d ∈ Ea.held, d.kind.isName = true → d ∈ (callS Γ F fn args m.nv x).A ∨
      d ∈ rds (callRen fn.params args m.nv) (symNames fn.params) := by
  -- (AGORA-937 3d: by name; what it holds in memory its parameter's region stands for)
  intro d hd hk
  rcases h.argName_cases hj hEa hn (by unfold Entry.vdeps; exact List.mem_append_right _ hd) hk with hN | hs
  · exact Or.inl (List.mem_append_right _ hN)
  · exact Or.inr hs

/-- AGORA-937 (3d): what an argument holds in memory is what its
    parameter's region stands for, composed with its handle. -/
theorem σmap_mem (_h : CallH P Γ F x fn args m.nv) {j : Nat} (hj : j < fn.params.length) (hjt : j ∉ fn.thruOn) {Ea : Entry}
    (hEa : Γ (args.getD j 0) = some Ea) (hn : Ea.ty ≠ .int) {d : Dep} (hd : d ∈ coarseMem Ea.held) :
    d ∈ ((callS Γ F fn args m.nv x).σ (fn.nvars + j)).map (fun e => ⟨e.root, comp e.kind .self⟩) := by
  have hae : argE Γ (args.getD j 0) = Ea := by unfold argE; rw [hEa]; rfl
  have hσ : (callS Γ F fn args m.nv x).σ (fn.nvars + j) = coarseMem Ea.held := by
    rw [_h.σ_param hj hjt, hae, ite_eq_right hn]
  rw [hσ]; exact List.mem_map.mpr ⟨d, hd, by rw [comp_self_r]⟩

/-- A moved or changed argument's tree, now holding what the call may hold. -/
theorem slot_ownArg (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {j : Nat} (hj : j < fn.params.length) (hjt : j ∉ fn.thruOn)
    {Ea : Entry} (hEa : Γ (args.getD j 0) = some Ea) (hl : Ea.live = true) (hm : Ea.mode = .own) :
    ∃ T, m.st (args.getD j 0) = some ⟨true, some T⟩ ∧ WFv Ea.ty T ∧
      ViewsOK (callMem m m1 fn x) Ea.ty T (ownHeld true Ea.ty
        (((callS Γ F fn args m.nv x).σ (fn.nvars + j)).map (fun e => ⟨e.root, comp e.kind .self⟩) ++
          (callS Γ F fn args m.nv x).A)) ∧
      NamesIn T (rds (callRen fn.params args m.nv) (if Ea.ty.hasFn then symNames fn.params else []) ++
        ownHeld true Ea.ty (callS Γ F fn args m.nv x).A) := by
  obtain ⟨T, hT, hw, hv⟩ := hi.own_val hEa hl (by rw [hm]; rfl)
  have hn : Ea.ty ≠ .int := by
    obtain ⟨sl, hsl, _, _, hown, _⟩ := hi.slotS _ Ea hEa (hi.noDyn _ Ea hEa)
    obtain ⟨ht, _⟩ := hown (by rw [hm]; rfl)
    intro h0; rw [h0] at ht; cases ht
  -- AGORA-937 (3d): what it holds in memory is what its parameter's region stands for
  have hσm : ∀ d ∈ coarseMem Ea.held,
      d ∈ ((callS Γ F fn args m.nv x).σ (fn.nvars + j)).map (fun e => ⟨e.root, comp e.kind .self⟩) := by
    intro d hd
    have hae : argE Γ (args.getD j 0) = Ea := by unfold argE; rw [hEa]; rfl
    have hσ : (callS Γ F fn args m.nv x).σ (fn.nvars + j) = coarseMem Ea.held := by
      rw [h.σ_param hj hjt, hae, ite_eq_right hn]
    rw [hσ]; exact List.mem_map.mpr ⟨d, hd, by rw [comp_self_r]⟩
  have hkeep : ∀ dep ∈ ((callS Γ F fn args m.nv x).σ (fn.nvars + j)).map (fun e => ⟨e.root, comp e.kind .self⟩) ++
      (callS Γ F fn args m.nv x).A, VKeep m (callMem m m1 fn x) dep := by
    intro dep hd
    rcases List.mem_append.mp hd with hd | hd
    · obtain ⟨e, he, rfl⟩ := List.mem_map.mp hd
      rw [comp_self_r]
      have hrd := h.callS_σ_Rd _ (fun ⟨_, hm⟩ => hjt (by simpa using hm)) he
      exact (h.keep_R hi hb e ((callS Γ F fn args m.nv x).compAll_Rd_ak h.sOK
        (mem_compAll.mpr ⟨e, hrd, .self, Or.inl rfl, by rw [comp_self_r]⟩))).1
    · exact (h.keep_A hi hb dep hd).1
  refine ⟨T, hT, hw, ViewsOK.ownHeld true (((hv.memDeps.coarse).mono (fun d hd =>
    List.mem_append_left _ (hσm d hd))).keep hkeep (BlkLe.of_eq hb.blk)), ?_⟩
  cases hhv : Ea.ty.holdsView
  · exact NamesIn.nil _ (hw.names_nil hhv)
  · intro c hc
    have hd := hi.held _ Ea _ T hEa hl hT rfl c hc
    -- it holds a closure, so its type may: it carries the symbolic names
    have hf : Ea.ty.hasFn = true := by
      cases hf : Ea.ty.hasFn
      · rw [hw.names_nil_fn hf] at hc; cases hc
      · rfl
    have hoh : ownHeld true Ea.ty (callS Γ F fn args m.nv x).A = (callS Γ F fn args m.nv x).A := by
      simp [ownHeld, hhv]
    rw [hf, hoh]; simp only [↓reduceIte]
    rcases h.held_cases hj hEa hn _ hd rfl with hA | hs
    · exact List.mem_append_right _ hA
    · exact List.mem_append_left _ hs

/-- AGORA-937 (3d): a moved or changed parameter's entry holds what its
    region stands for (when it holds views) and what the lift adds. -/
theorem ownHeld_σA_sub {σm A L : List Dep} {t : Ty} {pm : PMode} :
    ownHeld true t (σm ++ A) ⊆ (if regioned (pm, t) then σm else []) ++ (L ++ ownHeld true t A) := by
  intro d hd
  unfold ownHeld at hd ⊢
  simp only [regioned]
  by_cases hv : t.holdsView = true
  · simp only [hv, Bool.not_true, Bool.and_false, Bool.false_eq_true, ↓reduceIte] at hd ⊢
    rcases List.mem_append.mp hd with hd | hd
    · exact List.mem_append_left _ hd
    · exact List.mem_append_right _ (List.mem_append_right _ hd)
  · simp only [Bool.not_eq_true] at hv
    simp only [hv, Bool.not_false, Bool.and_self, ↓reduceIte] at hd; cases hd

/-- AGORA-1316 (stages 3 and 4a): a `thru` parameter's argument: of a type
    holding no view and no closure; a live owner of the parameter's type, its
    slot owning its tree; or a live borrow of the whole of one (`argRootOf`),
    of that type, holding no memory, its value valid through its path. -/
theorem thru_arg (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {k : Nat} {t : Ty}
    (hk : fn.params[k]? = some (.inp, t)) (hkt : k ∈ fn.thruOn) :
    t.holdsView = false ∧ t.hasFn = false ∧
    ((∃ Ea V, Γ (args.getD k 0) = some Ea ∧ Ea.live = true ∧ Ea.mode = .own ∧ Ea.ty = t ∧
        m.st (args.getD k 0) = some ⟨true, some V⟩ ∧ WFv t V ∧ argRootOf Γ (args.getD k 0) = args.getD k 0) ∨
      (∃ Eb v, Γ (args.getD k 0) = some Eb ∧ Eb.live = true ∧ Eb.mode = .bor ∧ Eb.ty = t ∧
        memDeps Eb.path = [⟨argRootOf Γ (args.getD k 0), argKindOf Γ (args.getD k 0)⟩] ∧ memDeps Eb.held = [] ∧
        m.st (args.getD k 0) = some ⟨false, some v⟩ ∧ ValOK m t v Eb.path Eb.held)) := by
  have hkl := lt_of_get hk
  have hne : fn.thruOn ≠ [] := fun he => by rw [he] at hkt; cases hkt
  obtain ⟨t', ht', _, hhv, hfn⟩ := (h.thruCall.1 hne).1.1 k (List.mem_filter.mp hkt).1
  rw [hk] at ht'; cases ht'
  refine ⟨hhv, hfn, ?_⟩
  obtain ⟨Er, hEr, hl, hcan, _, _, _, _, _, _, _, _, _, _, hshape⟩ := h.thruArgs k hkt
  obtain ⟨Ea, hEa, hla, hok, _⟩ := h.arg k hkl
  rw [get_of hk] at hok
  simp only [paramOK] at hok
  have hae : argE Γ (args.getD k 0) = Ea := by unfold argE; rw [hEa]; rfl
  rcases argRootOf_cases Γ (args.getD k 0) with ⟨h1, _⟩ | ⟨hmb, hmd⟩
  · -- the argument is its own root: an owner
    left
    rw [h1] at hEr; rw [hEr] at hEa; cases hEa
    have hm : Er.mode = .own := by
      rcases hcan with hm | ⟨b, hm, _⟩
      · exact hm
      · exact absurd hm (h.noInout _ Er b hEr)
    obtain ⟨T, hT, hw, _⟩ := hi.own_val hEr hl (by rw [hm]; rfl)
    rw [hok] at hw
    exact ⟨Er, T, hEr, hl, hm, hok, hT, hw, h1⟩
  · -- a borrow of the whole of its root
    right
    rw [hae] at hmb hmd
    have hmh : memDeps Ea.held = [] := by
      rcases hshape with he | ⟨Eb, hEb, _, _, hmh, _⟩
      · exfalso
        rw [he.1, hEa] at hEr; cases hEr
        have := hcan.ownSlot; rw [hmb] at this; cases this
      · rw [hEa] at hEb; cases hEb; exact hmh
    obtain ⟨v, hv, _⟩ := hi.bor_val hEa hla (by rw [hmb]; rfl) (by rw [hmb]; decide)
    have hr := RhsT.copyBor (F := F) hEa hla hmb
    obtain ⟨_, hout⟩ := rhs_pres hi (h.anch.toS hi.noRegion).toH hr (EvalR.copy hv)
      (fun y hy hyF => NoHeld.of_anchS (h.anch.toS hi.noRegion) (by
        simp only [Rhs.vars, List.mem_singleton] at hy
        rw [hy]; exact RSetup.getD_mem' (h.len ▸ hkl)) hyF)
    exact ⟨Ea, v, hEa, hla, hmb, hok, hmd, hmh, hv, hok ▸ hout.valBor hmb⟩

/-- AGORA-1316: a `thru` parameter's slot holds its argument's value, lent,
    valid through the argument's root (a view-free tree: `thruOK`): an
    owner's tree, or what a borrow of the whole of it holds (stage 4a). -/
theorem slot_thru (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {k : Nat} {t : Ty} (hk : fn.params[k]? = some (.inp, t))
    (hkt : k ∈ fn.thruOn) :
    ∃ v, (m.st (args.getD k 0)).bind lendSlot = some v ∧
      ValOK (callMem m m1 fn x) t v (⟨argRootOf Γ (args.getD k 0), (argKindOf Γ (args.getD k 0)).coarse⟩ :: (callS Γ F fn args m.nv x).A)
        (callS Γ F fn args m.nv x).A := by
  have hkl := lt_of_get hk
  obtain ⟨hhv, hfn, hcase⟩ := h.thru_arg hi hk hkt
  -- the root: untouched by the call
  obtain ⟨Er, hEr, _, _, _, _, _, _, _, hne, _⟩ := h.thruArgs k hkt
  have hu : Untouched fn args m.nv x (argRootOf Γ (args.getD k 0)) :=
    h.untouched_lt (h.domlt _ _ hEr) (fun e => by rw [e, h.fresh] at hEr; cases hEr) fun k' t' hk' he => by
      have hk'l := lt_of_get hk'
      by_cases hkk : k' = k
      · subst hkk; rw [hk] at hk'; cases hk'
      · exact (hne k' (by rw [h.len]; exact hk'l) hkk).1 he
  -- the value, valid through the root before the call
  obtain ⟨v, hv, hv0⟩ : ∃ v, (m.st (args.getD k 0)).bind lendSlot = some v ∧
      ValOK m t v [⟨argRootOf Γ (args.getD k 0), (argKindOf Γ (args.getD k 0)).coarse⟩] (callS Γ F fn args m.nv x).A := by
    rcases hcase with ⟨Ea, T, hEa, hl, hm, hok, hT, hw, h1⟩ | ⟨Eb, v, hEb, hlb, hmb, htb, hmd, hmh, hst, hok⟩
    · rw [h1]
      have hks : argKindOf Γ (args.getD k 0) = .self := by
        rcases argRootOf_cases Γ (args.getD k 0) with ⟨_, h2⟩ | ⟨hmb, _⟩
        · exact h2
        · exfalso; unfold argE at hmb; rw [hEa] at hmb; simp only [Option.getD_some] at hmb
          rw [hm] at hmb; cases hmb
      rw [hks]
      have hnv : ∀ s v, ¬ ViewIn t T s v := fun s v hv => by
        have := hv.holdsView; rw [hhv] at this; cases this
      have hland : ∀ n, RootNode m (args.getD k 0) n → Landed m ⟨args.getD k 0, .self⟩ n :=
        fun n hn => Or.inl ⟨n, hn, Or.inl ⟨rfl, rfl⟩⟩
      refine ⟨lendOf T, by rw [hT]; rfl, ?_⟩
      exact lend_valOK' hw (hi.pkgs _ _ T hT rfl)
        (fun t c d es ht => ⟨_, List.mem_singleton_self _, hland _ (Or.inl ⟨T, hT, ht⟩)⟩)
        (fun k q ht => ⟨_, List.mem_singleton_self _, Or.inl ⟨_, Or.inl ⟨T, hT, ht⟩, Or.inl ⟨rfl, rfl⟩⟩⟩)
        (fun k ht => ⟨_, List.mem_singleton_self _, _, Or.inl ⟨T, hT, ht⟩, Or.inl ⟨rfl, rfl⟩⟩)
        (fun s v hv => absurd hv (hnv s v)) (fun c hc => by rw [hw.names_nil hhv] at hc; cases hc)
        (by rw [← hok]; exact hi.shares _ Ea _ T hEa hT rfl rfl)
        (fun s hs => by rw [hs] at hhv; cases hhv)
        (fun s d o l hv => absurd hv (hnv s _))
    · -- (stage 4a) a borrow of the whole of its root: what it holds, valid
      -- through its path, whose memory is the root by its handle
      refine ⟨v, by rw [hst]; rfl, ?_⟩
      have := (hok.memDeps hfn).coarse
      rw [hmd, hmh] at this
      exact this.mono (List.Subset.refl _) (List.nil_subset _)
  refine ⟨v, hv, ?_⟩
  -- the root is untouched by the call, and what the arguments hold is kept
  have hka := h.rootKeep hi hb hu
  have hkeep : ∀ dep ∈ [(⟨argRootOf Γ (args.getD k 0), (argKindOf Γ (args.getD k 0)).coarse⟩ : Dep)],
      VKeep m (callMem m m1 fn x) dep ∧ HKeep m (callMem m m1 fn x) dep := by
    intro dep hd; rw [List.mem_singleton] at hd; subst hd
    exact ⟨hka.vkeep (BlkLe.of_eq hb.blk), hka.hkeep⟩
  exact (hv0.keep hkeep (h.keep_A hi hb) hb.blk).mono (fun d hd => by
    rw [List.mem_singleton] at hd; subst hd; exact List.mem_cons_self) (List.Subset.refl _)

/-- The value an `in` parameter is bound to is valid through what its entry says. -/
theorem slot_inp (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {k : Nat} {t : Ty} (hk : fn.params[k]? = some (.inp, t)) :
    ∃ v, (m.st (args.getD k 0)).bind lendSlot = some v ∧
      ValOK (callMem m m1 fn x) (callPe Γ fn.params args k).ty v
        (callPe Γ fn.params args k).path (callPe Γ fn.params args k).held := by
  have hkl := lt_of_get hk
  obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hkl
  obtain ⟨_, h1, hl, hok, _⟩ := h.arg k hkl
  rw [hEa] at h1; cases h1
  rw [get_of hk] at hok
  -- the value, valid in the store before
  have hm0 : ∃ v, (m.st (args.getD k 0)).bind lendSlot = some v ∧
      ValOK m Ea.ty v (derive (args.getD k 0) Ea .self) Ea.held := by
    rcases hi.mode_cases hEa with hm | hm | hm
    · obtain ⟨T, hT, hw, hvs⟩ := hi.own_val hEa hl (by rw [hm]; rfl)
      obtain ⟨sl, hsl, _, _, hown, _⟩ := hi.slotS _ Ea hEa (hi.noDyn _ Ea hEa)
      obtain ⟨hown', _⟩ := hown (by rw [hm]; rfl)
      refine ⟨lendOf T, by rw [hT]; rfl, ?_⟩
      have hd : derive (args.getD k 0) Ea .self = [⟨args.getD k 0, rootKind Ea.ty .self⟩] := by
        simp [derive, hm, Mode.isRoot]
      rw [hd]
      refine lend_valOK' hw (hi.pkgs _ _ T hT rfl) (fun t c d es ht => ⟨_, List.mem_singleton_self _,
        Or.inl ⟨_, .of_ne (Or.inl ⟨T, hT, ht⟩) (by cases Ea.ty <;> simp [rootKind]), lands_rootKind_self _ _⟩⟩) (fun k q ht => ⟨_, List.mem_singleton_self _,
        Or.inl ⟨_, .of_ne (Or.inl ⟨T, hT, ht⟩) (by cases Ea.ty <;> simp [rootKind]), lands_rootKind_self _ _⟩⟩) (fun k ht => ⟨_, List.mem_singleton_self _,
        _, .of_ne (Or.inl ⟨T, hT, ht⟩) (by cases Ea.ty <;> simp [rootKind]), lands_rootKind_self _ _⟩) hvs (hi.held _ Ea _ T hEa hl hT rfl)
        (hi.shares _ Ea _ T hEa hT rfl rfl) (fun s hs => ?_)
        (ElemViews.of_flat hw (Ty.ok_flat (hi.tyok hEa) (Ty.sliceFlat_of_owning hown')))
      rw [hs] at hown'; cases hown'
    · obtain ⟨v, hv, _⟩ := hi.bor_val hEa hl (by rw [hm]; rfl) (by rw [hm]; decide)
      have hr := RhsT.copyRoot (F := F) hEa hl hm
      obtain ⟨_, hout⟩ := rhs_pres hi (h.anch.toS hi.noRegion).toH hr (EvalR.copy hv)
        (fun y hy hyF => NoHeld.of_anchS (h.anch.toS hi.noRegion) (by
          simp only [Rhs.vars, List.mem_singleton] at hy
          rw [hy]; exact RSetup.getD_mem' (h.len ▸ (List.getElem?_eq_some_iff.mp hk).1)) hyF)
      exact ⟨v, by rw [hv]; rfl, hout.valBor rfl⟩
    · obtain ⟨v, hv, _⟩ := hi.bor_val hEa hl (by rw [hm]; rfl) (by rw [hm]; decide)
      have hr := RhsT.copyBor (F := F) hEa hl hm
      obtain ⟨_, hout⟩ := rhs_pres hi (h.anch.toS hi.noRegion).toH hr (EvalR.copy hv)
        (fun y hy hyF => NoHeld.of_anchS (h.anch.toS hi.noRegion) (by
          simp only [Rhs.vars, List.mem_singleton] at hy
          rw [hy]; exact RSetup.getD_mem' (h.len ▸ (List.getElem?_eq_some_iff.mp hk).1)) hyF)
      have hd : derive (args.getD k 0) Ea .self = Ea.path := by
        simp [derive, hm, Mode.isRoot, comp_self_r]
      exact ⟨v, by rw [hv]; rfl, by rw [hd]; exact hout.valBor hm⟩
  obtain ⟨v, hv, hok0⟩ := hm0
  refine ⟨v, hv, ?_⟩
  unfold callPe; rw [hk]; simp only
  rw [hae]
  split
  · rename_i hn
    rw [hn] at hok0
    exact hok0.int_any
  · rename_i hn
    -- every root it is valid through in memory is untouched by the call;
    -- what it holds by name needs nothing kept
    have hu : ∀ r, (r = args.getD k 0 ∧ Ea.mode.isRoot = true) ∨ r ∈ roots (memDeps Ea.vdeps) →
        Untouched fn args m.nv x r := by
      intro r hr
      rcases hr with ⟨rfl, _⟩ | hr
      · refine h.untouched_lt (h.argLt hkl) (h.arg_ne hkl).1 fun k' t' hk' he => ?_
        have := h.moving (lt_of_get hk') hkl (by rw [get_of hk']; rfl) he.symm
        subst this; rw [hk] at hk'; cases hk'
      · obtain ⟨Er, hEr, _⟩ := hi.wf _ Ea hEa hl (Or.inl hn) r (roots_memDeps hr)
        exact h.argRoot_untouched hkl hEr (by rw [hae]; exact hr)
    have hkeep : ∀ dep, (dep.kind.isName = false → (dep.root = args.getD k 0 ∧ Ea.mode.isRoot = true) ∨
        dep.root ∈ roots (memDeps Ea.vdeps)) →
        VKeep m (callMem m m1 fn x) dep ∧ HKeep m (callMem m m1 fn x) dep := by
      intro dep hdep
      obtain ⟨r, kd⟩ := dep
      cases kd with
      | name b t => exact ⟨vkeep_name _ _ r b t, hkeep_name _ _ r b t⟩
      | _ =>
        have hk' := h.rootKeep hi hb (hu _ (hdep rfl))
        exact ⟨hk'.vkeep (BlkLe.of_eq hb.blk), hk'.hkeep⟩
    have hok1 := hok0.keep (fun dep hd => hkeep dep fun hdn => ?_) (fun dep hd => hkeep dep fun hdn => ?_)
      hb.blk
    · -- (AGORA-374: the parameter sees its argument coarsened, `ValOK.coarse`)
      cases hf : Ea.ty.hasFn
      · rw [typedDeps_noFn hf, typedDeps_noFn hf, memDeps_map_coarse, memDeps_map_coarse]
        exact (hok1.memDeps hf).coarse
      · rw [typedDeps_hasFn hf, typedDeps_hasFn hf]
        exact hok1.coarse.mono (fun _ hd => mem_memDeps_nameDeps.mpr hd) (fun _ hd => mem_memDeps_nameDeps.mpr hd)
    · rcases derive_roots_cases (List.mem_map_of_mem (f := Dep.root) hd) with h' | ⟨hnr, _⟩
      · exact Or.inl h'
      · -- a borrow: the handle passes on what it borrows from, kind for kind
        right
        unfold derive at hd
        rw [hnr] at hd; simp only [Bool.false_eq_true, ↓reduceIte, List.mem_map] at hd
        obtain ⟨d0, hd0, rfl⟩ := hd
        have hos : Ea.mode.ownSlot = false := by cases hm : Ea.mode <;> simp_all [Mode.isRoot, Mode.ownSlot]
        have hc : (⟨d0.root, comp d0.kind .self⟩ : Dep) = d0 := by obtain ⟨r0, k0⟩ := d0; cases k0 <;> rfl
        rw [hc] at hdn ⊢
        have hd0' : d0 ∈ Ea.vdeps := by
          simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte]
          exact List.mem_append_left _ hd0
        exact List.mem_map_of_mem (List.mem_filter.mpr ⟨hd0', by simp [hdn]⟩)
    · have hd' : dep ∈ Ea.vdeps := by unfold Entry.vdeps; exact List.mem_append_right _ hd
      exact Or.inr (List.mem_map_of_mem (List.mem_filter.mpr ⟨hd', by simp [hdn]⟩))

end CallH

theorem slot_empty {m : Mem} {E : Entry} {o : Bool} (ho : o = E.mode.ownSlot) (hl : E.live = false)
    (hv : E.mode.ownSlot = true → E.ty.owning = true) : SlotOK m E ⟨o, none⟩ := by
  refine SlotOK0.slotOK ⟨ho, fun hos => ⟨hv hos, fun T hT => ?_, fun hl' => ?_⟩, fun _ hl' => ?_⟩
  · cases hT
  · rw [hl] at hl'; cases hl'
  · rw [hl] at hl'; cases hl'

theorem resMode_ownSlot (fn : Fn) : (resMode fn).ownSlot = fn.resOwn := by
  unfold resMode; cases fn.resOwn <;> rfl

namespace CallH
variable {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {fn : Fn} {args : List Var} {m : Mem}

/-- A frame binding's slot agrees with its entry after the call step. -/
theorem slot_frame (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {y : Var} (hy : ∀ v, callRen fn.params args m.nv v ≠ y)
    (hyx : y ≠ x) {E1 : Entry} (h1 : callPost Γ fn args y = some E1) :
    ∃ sl, (callMem m m1 fn x).st y = some sl ∧ E1.clean.ty.ok = true ∧ SlotOK (callMem m m1 fn x) E1.clean sl := by
  by_cases hs : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = y
  · obtain ⟨k, t, hk, rfl⟩ := hs
    have hkl := lt_of_get hk
    obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hkl
    obtain ⟨_, h1', _, hok, _⟩ := h.arg k hkl
    rw [hEa] at h1'; cases h1'
    rw [get_of hk] at hok
    obtain ⟨hty, hm, hs⟩ := hok
    obtain ⟨E2, h2, ht2, hm2, _, _, hl2⟩ := killNames_get _ h1
    have hpost := callPostAux_at fn.params args 0 k Γ (getD_of (h.len ▸ hkl)) (fun k' hk' he => by
      have hk'l : k' < args.length := (List.getElem?_eq_some_iff.mp he).1
      have hge : args.getD k' 0 = args.getD k 0 := by simp [List.getD, he]
      exact hk' (h.moving hkl (h.len ▸ hk'l) (by rw [get_of hk]; rfl) hge)) hk rfl E2 h2
    simp only [postEnt, hae] at hpost
    obtain ⟨ht1, hm1, _, _, hl1⟩ := hpost
    rw [← ht2] at ht1; rw [← hm2] at hm1
    have hl : E1.live = false := by cases h' : E1.live; rfl; exact absurd (hl1 (hl2 h').1) (by simp)
    refine ⟨_, h.st_sinkArg hb hk, by rw [clean_ty, ht1]; exact hi.tyok hEa, slot_empty ?_ ?_ ?_⟩
    · rw [clean_mode, hm1, hm]; rfl
    · rw [clean_live]; exact hl
    · intro _; rw [clean_ty, ht1, hty]; exact hs
  · have hu := h.frame_untouched hy hyx (fun k t hk he => hs ⟨k, t, hk, he⟩)
    have hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y := by
      intro pa hpa hm he
      obtain ⟨k, hk, hka, rfl⟩ := RSetup.mem_zip_getD hpa
      simp only at hm he
      have hget : fn.params[k]? = some fn.params[k] := List.getElem?_eq_getElem hk
      generalize hp : fn.params[k] = p at hm hget
      obtain ⟨pm, t⟩ := p
      cases pm with
      | inp => cases hm
      | sink => exact hs ⟨k, t, hget, he⟩
      | inout b => exact hy k (by unfold callRen; rw [hget]; exact he)
    obtain ⟨E2, h2, ht2, hm2, hp2, hh2, hl2⟩ := killNames_get _ h1
    obtain ⟨E0, h0, ht0, hm0, hp0, hh0, hsv⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
    rw [← ht2] at ht0; rw [← hm2] at hm0; rw [← hp2] at hp0; rw [← hh2] at hh0
    obtain ⟨sl, hsl, hok, hslot⟩ := hi.slot y E0 h0
    refine ⟨sl, by rw [h.st_other hb hu, hsl], by rw [clean_ty, ht0]; exact hok, ?_⟩
    have hs1 := (hslot.weakLive ht0 hm0 hp0 hh0 (fun hl => (hsv (hl2 hl).1).1)).clean
    refine hs1.keepLive (fun hlv dep hd => ?_) hb.blk
    -- what it depends on is untouched: a dependency on a moved argument ended it
    -- (a dead binding `letd` made keeps its views, but reads no memory)
    unfold Entry.clean at hd hlv
    split at hd
    · simp [Entry.vdeps] at hd
      rename_i hcl
      rw [ite_eq_left hcl] at hlv
      rcases hcl.2 with ht | hl0
      · exact absurd ht hd.1.2.2
      · simp [hl0] at hlv
    · rename_i hcl
      have hrootb : E1.fixed → E1.mode = .rootb := by
        rintro hf
        rcases hf with hf | ⟨b, hb, _⟩
        · exact hf
        · obtain ⟨E0', h0', hm0', _⟩ := h.postdt.2 y E1 h1
          exact absurd (hm0' ▸ hb : E0'.mode = .inout b) (h.noio y E0' b h0')
      have hl : E1.live = true := by
        by_cases hrb : E1.fixed
        · exact h.post_live_rootb h1 (hrootb hrb)
        · cases hlv : E1.live
          · exact absurd ⟨hrb, Or.inr hlv⟩ hcl
          · rfl
      have hn : E0.ty ≠ .int ∨ E0.mode = .rootb := by
        by_cases hrb : E1.mode = .rootb
        · exact Or.inr (by rw [← hm0]; exact hrb)
        · exact Or.inl fun ht => hcl ⟨fun hf => hrb (hrootb hf), Or.inl (by rw [ht0]; exact ht)⟩
      have hd0 : dep ∈ E0.vdeps := by unfold Entry.vdeps at hd ⊢; rwa [← hm0, ← hp0, ← hh0]
      obtain ⟨Er, hEr, _⟩ := hi.wf y E0 h0 (hsv (hl2 hl).1).1 hn dep.root (List.mem_map_of_mem hd0)
      refine (fun hk => ⟨hk.vkeep (BlkLe.of_eq hb.blk), hk.hkeep⟩) (h.rootKeep hi hb ?_)
      refine h.untouched_lt (h.domlt _ _ hEr) (fun e => by rw [e, h.fresh] at hEr; cases hEr) ?_
      intro k t hk he
      have hsk := ((hsv (hl2 hl).1).2.1 ((.sink, t), args.getD k 0)
        (mem_zip_of hk (h.len ▸ lt_of_get hk))).1 rfl
      have := hits_false_dep hsk hn dep hd0 he.symm
      cases dep.kind <;> simp [Eff.kills] at this

/-- A live integer binding's value captures nothing. -/
theorem int_names (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E) (hl : E.live = true)
    (ht : E.ty = .int) {sl : Slot} (hst : m.st y = some sl) {T : Val} (hT : sl.val = some T) : T.names = [] := by
  -- (By the slot's own flag, for every mode, `.dyn` too: an integer is never
  -- an owning slot's, and a lend's value of type `int` is a number.)
  obtain ⟨sl', hsl', _, _, hown, hlend⟩ := hi.slot y E hy
  rw [hst] at hsl'; cases hsl'
  cases ho : sl.own
  · obtain ⟨v, hv, hok⟩ := hlend ho hl
    rw [hT] at hv; cases hv
    rw [ht] at hok
    cases hok; rfl
  · obtain ⟨hw, _⟩ := hown ho
    rw [ht] at hw; cases hw

theorem resTy_vec (h : CallH P Γ F x fn args m.nv) (ho : (resMode fn).ownSlot = true) : fn.resTy.owning = true := by
  obtain ⟨_, _, _, _, _, hv, _⟩ := h.fnok
  exact hv (by rw [← resMode_ownSlot]; exact ho)

theorem param_ok (h : CallH P Γ F x fn args m.nv) {k : Nat} {p : PMode × Ty} (hk : fn.params[k]? = some p) :
    p.2.ok = true ∧ (p.1 ≠ .inp → p.2.owning = true) := by
  obtain ⟨_, _, _, _, _, _, hpar, _⟩ := h.fnok
  obtain ⟨hok, hsink, hio⟩ := hpar p (List.mem_of_getElem? hk)
  refine ⟨hok, fun hne => ?_⟩
  obtain ⟨pm, t⟩ := p
  cases pm with
  | inp => exact absurd rfl hne
  | sink => exact hsink rfl
  | inout b => exact hio b rfl

theorem callPe_dbind (Γ : Ctx) (ps : List (PMode × Ty)) (args : List Var) (v : Var) :
    (callPe Γ ps args v).dbind = false := by
  unfold callPe; split
  · split <;> rfl
  · rfl

/-- A2-drop.2: the call's own bindings are none `letd` made: only a caller
    binding the call does not rename may be one. -/
theorem dbind_frame (h : CallH P Γ F x fn args m.nv) {y : Var} {E : Entry}
    (hy : (callS Γ F fn args m.nv x).canon (sigCtxT fn) y = some E) (hd : E.dbind = true) :
    (∀ v, callRen fn.params args m.nv v ≠ y) ∧ y ≠ x ∧
      ∃ E1, callPost Γ fn args y = some E1 ∧ E = E1.clean := by
  rcases h.ctx_casesT y with ⟨_, _, _, _, rfl, hcT⟩ | ⟨hy0, heT⟩
  · rw [hcT] at hy; cases hy; cases hd
  rw [heT] at hy
  rcases h.ctx_cases y hy0 with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k', t, hk', rfl, hc⟩ | ⟨k', t, hk', rfl, hc⟩ |
      ⟨k', b', t, hk', rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hy <;> (try cases hy)
  · simp [callX] at hd
  · simp at hd
  · rw [callPe_dbind] at hd; cases hd
  · simp at hd
  · simp at hd
  · obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hy
    exact ⟨hy', hyx, E1, h1, rfl⟩

/-- AGORA-1179: a caller binding the call leaves untouched owns the tree it
    owned, and holds what it held: free of views of itself as it was. -/
theorem selfOwn_frame (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {y : Var} (hy : ∀ v, callRen fn.params args m.nv v ≠ y)
    (hyx : y ≠ x) {E1 : Entry} (h1 : callPost Γ fn args y = some E1) {T : Val}
    (hT : (callMem m m1 fn x).st y = some ⟨true, some T⟩)
    (ho : E1.clean.live = true ∧ OwnFree y E1.clean ∨ E1.clean.dbind = true) : SelfFree T := by
  by_cases hs : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = y
  · obtain ⟨k, t, hk, rfl⟩ := hs
    rw [h.st_sinkArg hb hk] at hT; cases hT
  have hu := h.frame_untouched hy hyx (fun k t hk he => hs ⟨k, t, hk, he⟩)
  rw [h.st_other hb hu] at hT
  have hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y := by
    intro pa hpa hm he
    obtain ⟨k, hk, hka, rfl⟩ := RSetup.mem_zip_getD hpa
    simp only at hm he
    have hget : fn.params[k]? = some fn.params[k] := List.getElem?_eq_getElem hk
    generalize hp : fn.params[k] = p at hm hget
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inp => cases hm
    | sink => exact hs ⟨k, t, hget, he⟩
    | inout b => exact hy k (by unfold callRen; rw [hget]; exact he)
  obtain ⟨E0, h0, _, hdb0⟩ := h.post_frame_flags hmv h1
  obtain ⟨E2, h2, ht2, _, _, hh2, hl2⟩ := killNames_get _ h1
  obtain ⟨E0', h0', ht0, _, _, hh0, hl0⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
  rw [h0] at h0'; cases h0'
  rcases ho with ⟨hl, hof⟩ | hdb
  · rw [clean_live] at hl
    -- an owned slot is of a type that owns memory: no `int`
    obtain ⟨sl, hsl, _, hs0⟩ := hi.slot y E0 h0
    rw [hT] at hsl; cases hsl
    have hnint : E1.ty ≠ .int := by
      rw [ht2, ht0]; intro he
      have := (hs0.2.1 rfl).1; rw [he] at this; cases this
    rw [clean_id (Or.inl hnint) hl] at hof
    exact hi.selfOwn y E0 T h0 hT (Or.inl ⟨((hl0 (hl2 hl).1).1), fun d hd => hof d (by rw [hh2, hh0]; exact hd)⟩)
  · rw [Entry.clean_dbind, hdb0] at hdb
    exact hi.selfOwn y E0 T h0 hT (Or.inr hdb)

/-- A2-drop.2: an armed caller binding keeps its value's views: it views no
    moved argument in memory (`CallDtorSafe`), and the call leaves the rest. -/
theorem armed_frame (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {y : Var} (hy : ∀ v, callRen fn.params args m.nv v ≠ y)
    (hyx : y ≠ x) {E1 : Entry} (h1 : callPost Γ fn args y = some E1) {sl : Slot}
    (hsl : (callMem m m1 fn x).st y = some sl) : ArmOK (callMem m m1 fn x) E1.clean sl := by
  by_cases hs : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = y
  · obtain ⟨k, t, hk, rfl⟩ := hs
    rw [h.st_sinkArg hb hk] at hsl; cases hsl
    exact ArmOK.of_none rfl
  have hu := h.frame_untouched hy hyx (fun k t hk he => hs ⟨k, t, hk, he⟩)
  rw [h.st_other hb hu] at hsl
  have hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y := by
    intro pa hpa hm he
    obtain ⟨k, hk, hka, rfl⟩ := RSetup.mem_zip_getD hpa
    simp only at hm he
    have hget : fn.params[k]? = some fn.params[k] := List.getElem?_eq_getElem hk
    generalize hp : fn.params[k] = p at hm hget
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inp => cases hm
    | sink => exact hs ⟨k, t, hget, he⟩
    | inout b => exact hy k (by unfold callRen; rw [hget]; exact he)
  obtain ⟨E0, h0, hdt0, hdb0⟩ := h.post_frame_flags hmv h1
  obtain ⟨E2, h2, ht2, hm2, _, hh2, _⟩ := killNames_get _ h1
  obtain ⟨E0', h0', ht0, hm0, _, hh0, _⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
  rw [h0] at h0'; cases h0'
  intro hd hos T hT
  rw [Entry.clean_dbind, hdb0] at hd; rw [clean_mode, hm2, hm0] at hos
  obtain ⟨hdt, hvs⟩ := hi.armed y E0 sl h0 hsl hd hos T hT
  have hnint : E0.ty ≠ .int := fun h' => by have := hi.wf.view y E0 h0 hd; rw [h'] at this; cases this
  -- what it views in memory is untouched: no moved argument
  have hk : ∀ dep ∈ memDeps E0.held, VKeep m (callMem m m1 fn x) dep := by
    intro dep hdm
    have hdm' := List.mem_filter.mp hdm
    have hnm : dep.kind.isName = false := by simpa using hdm'.2
    have hdv : dep ∈ E0.vdeps := by unfold Entry.vdeps; exact List.mem_append_right _ hdm'.1
    obtain ⟨Er, hEr, _⟩ := hi.wf.dtor y E0 h0 hd hos (Or.inl hnint) dep hdv hnm
    refine (h.rootKeep hi hb ?_).vkeep (BlkLe.of_eq hb.blk)
    refine h.untouched_lt (h.domlt _ _ hEr) (fun e => by rw [e, h.fresh] at hEr; cases hEr) ?_
    intro k t hk he
    have hds := (h.dsafe.1 k (lt_of_get hk)).1 (by rw [get_of hk])
    exact DtorSafe.root_ne hds h0 hdt hos (Or.inl hnint) hdv hnm he.symm
  refine ⟨by rw [Entry.clean_dtor, hdt0]; exact hdt, ?_⟩
  have hdb1 : E1.dbind = true := by rw [hdb0]; exact hd
  have hos1 : E1.mode.ownSlot = true := by rw [hm2, hm0]; exact hos
  have hty1 : E1.ty = E0.ty := by rw [ht2, ht0]
  have hn1 : E1.ty ≠ .int ∨ E1.mode = .rootb := Or.inl (by rw [hty1]; exact hnint)
  rw [clean_ty, hty1]
  refine (hvs.memDeps.keep hk (BlkLe.of_eq hb.blk)).mono fun d hd' => ?_
  have hd'' := List.mem_filter.mp hd'
  have hnm : d.kind.isName = false := by simpa using hd''.2
  refine (Entry.clean_vdeps_mem hdb1 hos1 hn1 hnm).mpr ?_
  rw [hh2, hh0]; exact hd''.1

/-- AGORA-901: a caller binding hollow in the callee's context is hollow in
    the caller's: a borrowed parameter of the caller keeps its entry. -/
theorem hollow_back (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {r : Var}
    (hc : Hollow ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) r) (hr : (Γ r).isSome) : Hollow Γ r := by
  have hlow : ∀ {y : Var}, (Γ y).isSome → y < m.nv := fun hy =>
    hi.nvSt _ (by rw [← hi.dom]; exact hy)
  induction hc with
  | @rootb p Ep hEp hm _ ih =>
    obtain ⟨E0, h0⟩ := Option.isSome_iff_exists.mp hr
    rcases h.ctx_casesT p with ⟨_, _, _, _, rfl, _⟩ | ⟨hy0, heT⟩
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    rw [heT] at hEp
    rcases h.ctx_cases p hy0 with ⟨rfl, _⟩ | ⟨rfl, _⟩ | ⟨k, t, _, rfl, _⟩ | ⟨k, t, _, rfl, _⟩ |
        ⟨k, b, t, hk, rfl, hc⟩ | ⟨hy, hyx, hc⟩ | ⟨hc, _⟩
    · rw [h.fresh] at h0; cases h0
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    · rw [hc] at hEp; cases hEp; cases hm
    · rw [hc] at hEp
      obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hEp
      rw [clean_mode] at hm
      obtain ⟨E0', h0', hm0⟩ := h.postdm.2 p E1 h1
      rw [hm] at hm0
      have hpost := h.post_rootb h0' hm0.symm
      rw [h1] at hpost; cases hpost
      have hl := h.rbLive p E1 h0' hm
      rw [clean_id (Or.inr hm) hl] at ih
      have hos : E1.mode.ownSlot = false := by rw [hm]; rfl
      refine .rootb h0' hm fun d hd => ih d hd ?_
      obtain ⟨Er, hEr, _⟩ := hi.wf.live p E1 h0' hl (Or.inr hm) d.root (by
        simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte]
        exact List.mem_map.mpr ⟨d, (List.mem_filter.mp hd).1, rfl⟩)
      rw [hEr]; rfl
    · rw [hc] at hEp; cases hEp

/-- AGORA-901: a caller binding clean in the callee's context is clean in the
    caller's: the call keeps every frame binding's mode, an `inout` argument
    owns its slot, and a borrowed parameter of the caller keeps its entry. -/
theorem clean_back (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {r : Var}
    (hc : Clean ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) r) (hr : (Γ r).isSome) : Clean Γ r := by
  have hlow : ∀ {y : Var}, (Γ y).isSome → y < m.nv := fun hy =>
    hi.nvSt _ (by rw [← hi.dom]; exact hy)
  induction hc with
  | @own r Er hEr ho =>
    obtain ⟨E0, h0⟩ := Option.isSome_iff_exists.mp hr
    rcases h.ctx_casesT r with ⟨_, _, _, _, rfl, _⟩ | ⟨hy0, heT⟩
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    rw [heT] at hEr
    rcases h.ctx_cases r hy0 with ⟨rfl, _⟩ | ⟨rfl, _⟩ | ⟨k, t, _, rfl, _⟩ | ⟨k, t, _, rfl, _⟩ |
        ⟨k, b, t, hk, rfl, _⟩ | ⟨hy, hyx, hc⟩ | ⟨hc, _⟩
    · rw [h.fresh] at h0; cases h0
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    · obtain ⟨Ea, hEa, _, hok, _⟩ := h.arg k (lt_of_get hk)
      rw [get_of hk] at hok
      exact .own hEa hok.2.1.ownSlot
    · rw [hc] at hEr
      obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hEr
      obtain ⟨E0', h0', hm⟩ := h.postdm.2 r E1 h1
      exact .own h0' (by rw [← hm, ← clean_mode]; exact ho)
    · rw [hc] at hEr; cases hEr
  | @rootb p Ep hEp hm hns _ ih =>
    obtain ⟨E0, h0⟩ := Option.isSome_iff_exists.mp hr
    rcases h.ctx_casesT p with ⟨_, _, _, _, rfl, _⟩ | ⟨hy0, heT⟩
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    rw [heT] at hEp
    rcases h.ctx_cases p hy0 with ⟨rfl, _⟩ | ⟨rfl, _⟩ | ⟨k, t, _, rfl, _⟩ | ⟨k, t, _, rfl, _⟩ |
        ⟨k, b, t, hk, rfl, hc⟩ | ⟨hy, hyx, hc⟩ | ⟨hc, _⟩
    · rw [h.fresh] at h0; cases h0
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    · exact absurd (hlow hr) (Nat.not_lt.mpr (by simp))
    · rw [hc] at hEp; cases hEp; cases hm
    · rw [hc] at hEp
      obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp hEp
      rw [clean_mode] at hm
      obtain ⟨E0', h0', hm0⟩ := h.postdm.2 p E1 h1
      rw [hm] at hm0
      have hpost := h.post_rootb h0' hm0.symm
      rw [h1] at hpost; cases hpost
      have hl := h.rbLive p E1 h0' hm
      rw [clean_id (Or.inr hm) hl] at hns ih
      have hdom : ∀ d ∈ memDeps E1.path, (Γ d.root).isSome := fun d hd => by
        obtain ⟨Er, hEr, _⟩ := hi.wf.live p E1 h0' hl (Or.inr hm) d.root (by
          unfold Entry.vdeps; rw [hm]
          exact List.mem_map.mpr ⟨d, List.mem_append_left _ (List.mem_filter.mp hd).1, rfl⟩)
        rw [hEr]; rfl
      exact .rootb h0' hm (fun d hd => (hns d hd).imp id fun hh => h.hollow_back hi hh (hdom d hd))
        fun d hd => ih d hd (hdom d hd)
    · rw [hc] at hEp; cases hEp

theorem cleanDeps_back (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {D : List Dep}
    (hc : CleanDeps ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) D)
    (hr : ∀ d ∈ memDeps D, (Γ d.root).isSome) : CleanDeps Γ D :=
  fun d hd => ⟨(hc d hd).1.imp id fun hh => h.hollow_back hi hh (hr d hd), h.clean_back hi (hc d hd).2 (hr d hd)⟩

theorem cleanDeps_back' (h : CallH P Γ F x fn args m.nv) (hton : fn.thruOn = []) (hi : MInv m Γ) {D : List Dep}
    (hc : CleanDeps ((callS Γ F fn args m.nv x).canon (sigCtx fn)) D)
    (hr : ∀ d ∈ memDeps D, (Γ d.root).isSome) : CleanDeps Γ D :=
  h.cleanDeps_back hi (by rw [sigCtxT_nil hton]; exact hc) hr

/-- Every tree the call's store owns, the store before owned. -/
theorem own_back (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) :
    ∀ r T, (callMem m m1 fn x).st r = some ⟨true, some T⟩ → ∃ r', m.st r' = some ⟨true, some T⟩ := by
  intro r T hT
  rcases h.own_src hi hb hT with ⟨_, _, _, _, hT'⟩ | ⟨hT', _⟩ <;> exact ⟨_, hT'⟩

theorem _root_.A2.CleanDeps.typed {Γ : Ctx} {t : Ty} {D : List Dep} :
    CleanDeps Γ (typedDeps t D) ↔ CleanDeps Γ D := by
  have hm : ∀ d, d ∈ memDeps (typedDeps t D) ↔ d ∈ memDeps D := fun d => by
    unfold typedDeps; split
    · simp only [memDeps, List.mem_filter, List.mem_append, nameDeps]
      cases d.kind.isName <;> simp
    · simp [memDeps, List.mem_filter]
  exact ⟨fun h d hd => h d ((hm d).mpr hd), fun h d hd => h d ((hm d).mp hd)⟩

theorem _root_.A2.MInv.dom_roots {Γ : Ctx} {D : List Dep}
    (h : ∀ r ∈ roots D, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) :
    ∀ d ∈ memDeps D, (Γ d.root).isSome := fun d hd => by
  obtain ⟨Er, hEr, _⟩ := h d.root (List.mem_map.mpr ⟨d, (List.mem_filter.mp hd).1, rfl⟩)
  rw [hEr]; rfl

/-- An owned parameter's tree is an owned argument's: through clean roots no
    package holds what it views (AGORA-937 3d: its entry holds what the
    argument holds in memory, its region's; `cleanDeps_back`, `MInv.pkgFree`). -/
theorem own_param_free (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {j : Nat}
    (_hj : j < fn.params.length) {Ea : Entry} (hEa : Γ (args.getD j 0) = some Ea) (hl : Ea.live = true)
    (hm : Ea.mode = .own) {T : Val} (hT : m.st (args.getD j 0) = some ⟨true, some T⟩) {X : List Dep}
    (hc : CleanDeps ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) X)
    (hX : Ea.ty.holdsView = true → ∀ d ∈ memDeps Ea.held, d.coarse ∈ X)
    {i o l : Nat} (hv : Sub (.view i o l) T) : PkgFreeId m i := by
  have hos : Ea.mode.ownSlot = true := by rw [hm]; rfl
  obtain ⟨T', hT', hw, _⟩ := hi.own_val hEa hl hos
  rw [hT] at hT'; cases hT'
  cases hhv : Ea.ty.holdsView
  · exact absurd hv (hw.noView hhv)
  · have hn : Ea.ty ≠ .int := fun e => by rw [e] at hhv; cases hhv
    have hcl : CleanDeps Γ Ea.held := by
      -- (AGORA-374: what is clean reads a dependency's root and whether it is
      -- a share, which forgetting an index keeps)
      refine h.cleanDeps_back hi (D := Ea.held) (fun d hd => by
        obtain ⟨hs, hcl⟩ := hc d.coarse (List.mem_filter.mpr ⟨hX hhv d hd, by simpa using (List.mem_filter.mp hd).2⟩)
        refine ⟨?_, hcl⟩
        rcases hs with hs | hs
        · exact Or.inl fun e => hs (by simp [e, Kind.coarse])
        · exact Or.inr hs) (fun d hd => ?_)
      obtain ⟨Er, hEr, _⟩ := hi.wf.live _ Ea hEa hl (Or.inl hn) d.root (by
        unfold Entry.vdeps; exact List.mem_map.mpr ⟨d, List.mem_append_right _ (List.mem_filter.mp hd).1, rfl⟩)
      rw [hEr]; rfl
    exact hi.pkgFree _ Ea true T hEa (Or.inl hl) hT i (Or.inr (Or.inr (Or.inr ⟨hos, hcl, o, l, hv⟩)))

/-- Agora #909: at a call, the callee's view of the context keeps fresh
    borrows fresh: the caller's own entries are as they were, cleaned, and
    their roots are the caller's bindings, an `inout` argument among them
    owning its slot; the frame's own entries are not fresh. -/
theorem fresh_canon (h : CallH P Γ F x fn args m.nv) :
    FreshOK ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) := by
  have hpost := (callPost_fresh h.freshOK fn args).1
  have hlt : ∀ r Er, callPost Γ fn args r = some Er → r < m.nv := by
    intro r Er hr
    cases hg : Γ r with
    | none => have := h.postdm.1 r; rw [hg, hr] at this; cases this
    | some E => exact h.domlt r E hg
  have hk : KeepsFrame (callPost Γ fn args) ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) := by
    intro r Er hr hm
    rcases h.ctx_casesT r with ⟨_, _, _, _, rfl, _⟩ | ⟨hy0, heT⟩
    · exact absurd (hlt _ _ hr) (Nat.not_lt.mpr (by simp))
    rw [heT]
    rcases h.ctx_cases r hy0 with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b, t, hk, rfl, hc⟩ | ⟨_, _, hc⟩ | ⟨hc, v, hv, rfl⟩
    · exfalso; have := h.postdm.1 r; rw [h.fresh, hr] at this; cases this
    · exact absurd (hlt _ _ hr) (Nat.not_lt.mpr (by simp))
    · exact absurd (hlt _ _ hr) (Nat.not_lt.mpr (by simp))
    · exact absurd (hlt _ _ hr) (Nat.not_lt.mpr (by simp))
    · exact ⟨_, hc, Or.inl rfl⟩
    · rw [hr] at hc; exact ⟨_, hc, by rw [clean_mode]; exact hm⟩
    · exact absurd (hlt _ _ hr) (Nat.not_lt.mpr (by simp))
  intro y E hy
  rcases h.ctx_casesT y with ⟨_, _, _, _, rfl, hcT⟩ | ⟨hy0, heT⟩
  · rw [hcT] at hy; cases hy; exact FreshE.of_fresh rfl
  rw [heT] at hy
  rcases h.ctx_cases y hy0 with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk', rfl, hc⟩ | ⟨k, t, hk', rfl, hc⟩ |
      ⟨k, b, t, hk', rfl, hc⟩ | ⟨_, _, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hy
  · cases hy; exact FreshE.of_fresh rfl
  · cases hy; exact FreshE.of_fresh rfl
  · cases hy; exact FreshE.of_fresh (callPe_fresh _ _ _ _)
  · cases hy; exact FreshE.of_fresh rfl
  · cases hy; exact FreshE.of_fresh rfl
  · obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hy
    intro hl hn hb hf
    rw [clean_live] at hl
    have hn0 : E0.ty ≠ .int := by rwa [clean_ty] at hn
    rw [Entry.clean_eq hl hn0] at hb hf ⊢
    exact (hpost y E0 h0).mono hk hl hn0 hb hf
  · cases hy

/-- AGORA-937: a caller binding's slot, after the call is set up, holds what
    it held, of its type (or nothing, when it was moved into the call). -/
theorem noPkg_frame (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) {y : Var} (hy : ∀ v, callRen fn.params args m.nv v ≠ y)
    (hyx : y ≠ x) {E1 : Entry} (h1 : callPost Γ fn args y = some E1) {sl : Slot} {T : Val}
    (hst : (callMem m m1 fn x).st y = some sl) (hT : sl.val = some T) (hfn : E1.ty.hasFn = false)
    {fs : List Nat} {te : Ty} {ms : List Nat} {e : Val} {cs : List (Var × PMode × Ty)}
    (hs : Sub (.pkg fs te ms e cs) T) : cs = [] := by
  by_cases hsk : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = y
  · obtain ⟨k, t, hk, rfl⟩ := hsk
    rw [h.st_sinkArg hb hk] at hst; cases hst; cases hT
  have hu := h.frame_untouched hy hyx (fun k t hk he => hsk ⟨k, t, hk, he⟩)
  have hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y := by
    intro pa hpa hm he
    obtain ⟨k, hk, hka, rfl⟩ := RSetup.mem_zip_getD hpa
    simp only at hm he
    have hget : fn.params[k]? = some fn.params[k] := List.getElem?_eq_getElem hk
    generalize hp : fn.params[k] = p at hm hget
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inp => cases hm
    | sink => exact hsk ⟨k, t, hget, he⟩
    | inout b => exact hy k (by unfold callRen; rw [hget]; exact he)
  obtain ⟨E2, h2, ht2, _, _, _, _⟩ := killNames_get _ h1
  obtain ⟨E0, h0, ht0, _, _, _, _⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
  rw [← ht2] at ht0
  rw [h.st_other hb hu] at hst
  exact hi.noPkg y E0 sl T h0 hst hT (by rw [← ht0]; exact hfn) _ _ _ _ _ hs

/-- AGORA-1077: a borrowed parameter of the frame the call sets up is the
    caller's, holding what it held, or a lent parameter. -/
theorem canon_rootb (h : CallH P Γ F x fn args m.nv) {q : Var} {Eq : Entry}
    (hq : (callS Γ F fn args m.nv x).canon (sigCtxT fn) q = some Eq) (hm : Eq.mode = .rootb)
    (hl : Eq.live = true) :
    (∃ E0, Γ q = some E0 ∧ E0.mode = .rootb ∧ E0.live = true ∧ Eq.vdeps = E0.vdeps) ∨
    (∃ k t, fn.params[k]? = some (.inp, t) ∧ m.nv + 0 + k = q ∧ Eq = callPe Γ fn.params args k) := by
  rcases h.ctx_casesT q with ⟨_, _, _, _, rfl, hcT⟩ | ⟨hy0, heT⟩
  · rw [hcT, Option.some.injEq] at hq; subst hq; cases hm
  rw [heT] at hq
  rcases h.ctx_cases q hy0 with ⟨_, hc⟩ | ⟨_, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
      ⟨k, b, t, hk, rfl, hc⟩ | ⟨hy, hyx, hc⟩ | ⟨hc, w, hw, rfl⟩
  · rw [hc, Option.some.injEq] at hq; subst hq; exact absurd hl (by simp [callX])
  · rw [hc, Option.some.injEq] at hq; subst hq; exact absurd hl (by simp)
  · rw [hc, Option.some.injEq] at hq; exact Or.inr ⟨k, t, hk, rfl, hq.symm⟩
  · rw [hc, Option.some.injEq] at hq; subst hq; cases hm
  · rw [hc, Option.some.injEq] at hq; subst hq; cases hm
  · have hΦ : (callS Γ F fn args m.nv x).Φ q = some Eq := by rw [h.frame_of hy hyx, ← hc]; exact hq
    obtain ⟨E0, h0, hl0, _, hm0, hvd⟩ := h.frame_src hΦ hl
    exact Or.inl ⟨E0, h0, hm0 ▸ hm, hl0, (hvd (Or.inr hm)).1⟩
  · rw [hc] at hq; cases hq

/-- ... so a reach there from a borrowed parameter of the caller is the
    caller's: what it reaches is bound in the caller, never a lent one. -/
theorem canon_reach_frame (h : CallH P Γ F x fn args m.nv) {p r : Var}
    (hr : Reaches ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) p r) :
    ∀ Ep, (callS Γ F fn args m.nv x).canon (sigCtxT fn) p = some Ep → ∀ E0, Γ p = some E0 →
      E0.mode = .rootb → E0.live = true → Ep.vdeps = E0.vdeps → Reaches Γ p r := by
  induction hr with
  | dir hv hd hn ho =>
    intro Ep hp E0 h0 _ _ hvd
    rw [hv, Option.some.injEq] at hp; subst hp
    exact .dir h0 (hvd ▸ hd) hn ho
  | @thru w p' r' Ep' h1 hp hm hl h2 ih1 ih2 =>
    intro Ew hw E0 h0 hm0 hl0 hvd
    have hr1 := ih1 Ew hw E0 h0 hm0 hl0 hvd
    rcases h.canon_rootb hp hm hl with ⟨E1, h1', hm1, hl1, hvd1⟩ | ⟨k, t, hk, rfl, _⟩
    · exact .thru hr1 h1' hm1 hl1 (ih2 Ep' hp E1 h1' hm1 hl1 hvd1)
    · exfalso
      obtain ⟨q, Eq, hq, hqm, hql, d, hd, _, hdr⟩ := hr1.last E0 h0 hm0 hl0
      obtain ⟨Er, hEr, _⟩ := h.wf.live q Eq hq hql (Or.inr hqm) d.root (List.mem_map_of_mem hd)
      rw [hdr] at hEr
      have := vlt (h.domlt _ _ hEr)
      omega

/-- What a parameter the call moves or changes holds in memory, at its
    start: what the arguments hold. -/
theorem param_held (h : CallH P Γ F x fn args m.nv) {k : Nat} {pm : PMode} {t : Ty}
    (hk : fn.params[k]? = some (pm, t)) (hkt : k ∉ fn.thruOn) {d : Dep}
    (hd : d ∈ (if regioned (pm, t) then ((callS Γ F fn args m.nv x).σ (fn.nvars + k)).map
            (fun e => ⟨e.root, A2.comp e.kind .self⟩) else []) ++
          (rds (callRen fn.params args m.nv) (if t.hasFn then symNames fn.params else []) ++
          ownHeld true t (callS Γ F fn args m.nv x).A))
    (hnm : d.kind.isName = false) :
    ∃ i < fn.params.length, (argE Γ (args.getD i 0)).ty ≠ .int ∧
      d.root ∈ roots (memDeps (argE Γ (args.getD i 0)).vdeps) := by
  have hkl := lt_of_get hk
  rcases List.mem_append.mp hd with hd | hd
  · split at hd
    · obtain ⟨e, he, rfl⟩ := List.mem_map.mp hd
      have hσ : (callS Γ F fn args m.nv x).σ (fn.nvars + k) =
          if (argE Γ (args.getD k 0)).ty = .int then [] else coarseMem (argE Γ (args.getD k 0)).held := by
        exact h.σ_param hkl hkt
      rw [hσ] at he
      split at he
      · cases he
      · obtain ⟨e0, he0, rfl⟩ := mem_coarseMem.mp he
        exact ⟨k, hkl, by assumption, held_memDeps_vdeps (r := e0.root) (List.mem_map_of_mem he0)⟩
    · cases hd
  · rcases List.mem_append.mp hd with hd | hd
    · split at hd
      · obtain ⟨d0, hd0, rfl⟩ := List.mem_map.mp hd
        obtain ⟨w, b, t', rfl, _⟩ := mem_symNames' hd0
        simp [Dep.ren, Kind.isName] at hnm
      · cases hd
    · have hA := ownHeld_sub _ _ _ hd
      change d ∈ compAll (callS Γ F fn args m.nv x).Rf ++ (callS Γ F fn args m.nv x).N at hA
      rcases List.mem_append.mp hA with hA | hA
      · obtain ⟨d0, hd0, _, _, rfl⟩ := mem_compAll.mp hA
        obtain ⟨i, hi, _, hty, hd0'⟩ := mem_argMemF.mp hd0
        obtain ⟨e0, he0, rfl⟩ := mem_coarseMem.mp hd0'
        exact ⟨i, h.len ▸ hi, hty, held_memDeps_vdeps (r := e0.root) (List.mem_map_of_mem he0)⟩
      · have hn := ((h.mem_N).mp hA).1
        simp only [argNames, List.mem_flatMap] at hn
        obtain ⟨a, _, hn⟩ := hn
        split at hn
        · cases hn
        · simp [nameDeps, List.mem_filter, hnm] at hn

/-- AGORA-1077: an argument the call changes is reached in memory by no
    argument. -/
theorem inout_notMem (h : CallH P Γ F x fn args m.nv) {k : Nat} {b : Eff} {t : Ty}
    (hk : fn.params[k]? = some (.inout b, t)) {i : Nat} (hi : i < fn.params.length) :
    args.getD k 0 ∉ roots (memDeps (argE Γ (args.getD i 0)).vdeps) := by
  have hkl := lt_of_get hk
  obtain ⟨Ea, hEa, _, _, hmvs, _⟩ := h.arg k hkl
  have hmv := hmvs (by rw [get_of hk]; rfl)
  by_cases hik : i = k
  · subst hik
    have hae : argE Γ (args.getD i 0) = Ea := by unfold argE; rw [hEa]; rfl
    rw [hae]; exact hmv.2.1
  · exact (hmv.2.2.2.2 i hi hik).2.1

/-- AGORA-1077: the frame the call sets up reaches no binding from itself:
    the caller's did not, a lent parameter holds what its argument holds, and
    a parameter that is moved or changed holds what the arguments hold, none
    of which reaches it back. -/
theorem canon_noSelf (h : CallH P Γ F x fn args m.nv) :
    NoSelf ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) := by
  have hpe_m : ∀ k, (callPe Γ fn.params args k).mode = .rootb := by
    intro k; unfold callPe; split
    · split <;> rfl
    · rfl
  have hpe_dom : ∀ k d, d ∈ (callPe Γ fn.params args k).vdeps → (Γ d.root).isSome := fun k d hd =>
    h.pe_dom k d (by simpa [Entry.vdeps, hpe_m k, Mode.ownSlot] using hd)
  -- what a borrowed parameter there reaches in memory
  have hback : ∀ p Ep r, (callS Γ F fn args m.nv x).canon (sigCtxT fn) p = some Ep → Ep.mode = .rootb →
      Ep.live = true → Reaches ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) p r →
      (∃ q E0 d, Γ q = some E0 ∧ E0.mode = .rootb ∧ E0.live = true ∧ d ∈ E0.vdeps ∧
        d.kind.isName = false ∧ d.root = r) ∨
      (∃ k t, fn.params[k]? = some (.inp, t) ∧ ∃ d ∈ (callPe Γ fn.params args k).vdeps,
        d.kind.isName = false ∧ d.root = r) := by
    intro p Ep r hp hm hl hr
    obtain ⟨q, Eq, hq, hqm, hql, d, hd, hn, hdr⟩ := hr.last Ep hp hm hl
    rcases h.canon_rootb hq hqm hql with ⟨E0, h0, hm0, hl0, hvd⟩ | ⟨k, t, hk, _, rfl⟩
    · exact Or.inl ⟨q, E0, d, h0, hm0, hl0, hvd ▸ hd, hn, hdr⟩
    · exact Or.inr ⟨k, t, hk, d, hd, hn, hdr⟩
  have hbound : ∀ p Ep r, (callS Γ F fn args m.nv x).canon (sigCtxT fn) p = some Ep → Ep.mode = .rootb →
      Ep.live = true → Reaches ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) p r → (Γ r).isSome := by
    intro p Ep r hp hm hl hr
    rcases hback p Ep r hp hm hl hr with ⟨q, E0, d, h0, hm0, hl0, hd, _, rfl⟩ | ⟨k, t, _, d, hd, _, rfl⟩
    · obtain ⟨Er, hEr, _⟩ := h.wf.live q E0 h0 hl0 (Or.inr hm0) d.root (List.mem_map_of_mem hd)
      rw [hEr]; rfl
    · exact hpe_dom k d hd
  have hnone : ∀ v, Γ v = none → ∀ E, (callS Γ F fn args m.nv x).canon (sigCtxT fn) v = some E →
      ∀ d ∈ E.vdeps, d.kind.isName = false → (Γ d.root).isSome →
      (d.root = v ∨ ∃ Ep, (callS Γ F fn args m.nv x).canon (sigCtxT fn) d.root = some Ep ∧
        Ep.mode = .rootb ∧ Ep.live = true ∧ Reaches ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) d.root v) →
      False := by
    intro v hv0 E _ d _ _ hs hrd
    rcases hrd with hrd | ⟨Ep, hp, hm, hpl, hpr⟩
    · rw [hrd, hv0] at hs; cases hs
    · have := hbound _ Ep v hp hm hpl hpr; rw [hv0] at this; cases this
  have hbig : ∀ v, m.nv ≤ v → Γ v = none := fun v hv => by
    cases hg : Γ v with
    | none => rfl
    | some E => exact absurd (vlt (h.domlt _ _ hg)) (by omega)
  intro v E hv hl hn hr
  obtain ⟨E1, d, hv1, hd, hnm, hko, hrd⟩ := hr.first
  rw [hv, Option.some.injEq] at hv1; subst hv1
  have hnt : ∀ {k pm t}, fn.params[k]? = some (pm, t) → pm ≠ .inp → k ∉ fn.thruOn := fun hk hpm hm => by
    obtain ⟨t', ht'⟩ := Fn.mem_thruOn hm; rw [hk] at ht'; cases ht'; exact hpm rfl
  rcases h.ctx_casesT v with ⟨k, t, hk, hkt, rfl, hcT⟩ | ⟨hy0, heT⟩
  · -- AGORA-1316: a `thru` parameter: a borrow of its argument and of what the
    -- arguments hold, roots of the caller's
    rw [hcT, Option.some.injEq] at hv; subst hv
    have hdom : (Γ d.root).isSome := by
      simp only [Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ↓reduceIte, List.mem_append, List.mem_cons] at hd
      have hA : ∀ e ∈ (callS Γ F fn args m.nv x).A, (Γ e.root).isSome := fun e he => by
        rcases RSetup.mem_A.mp he with ha | ha
        · obtain ⟨_, Er, hEr, _⟩ := h.R_facts ((callS Γ F fn args m.nv x).compAll_Rd h.sOK
            ((callS Γ F fn args m.nv x).compAll_Rf h.sOK ha)).1
          rw [hEr]; rfl
        · obtain ⟨Er, hEr, _⟩ := h.argNames_rootE ((h.mem_N).mp ha).1
          rw [hEr]; rfl
      rcases hd with (rfl | hd) | hd
      · obtain ⟨_, Ea, hEa, _⟩ := h.thru_facts (thruArgsL_of (args := args) hkt)
        show (Γ (argRootOf Γ (args.getD k 0))).isSome = true; rw [hEa]; rfl
      · exact hA d hd
      · exact hA d hd
    exact hnone _ (hbig _ (by omega)) _ hcT d hd hnm hdom hrd
  rw [heT] at hv
  rcases h.ctx_cases v hy0 with ⟨_, hc⟩ | ⟨_, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
      ⟨k, b, t, hk, rfl, hc⟩ | ⟨hy, hyx, hc⟩ | ⟨hc, w, hw, rfl⟩
  · rw [hc, Option.some.injEq] at hv; subst hv; exact absurd hl (by simp [callX])
  · rw [hc, Option.some.injEq] at hv; subst hv; exact absurd hl (by simp)
  · -- a lent parameter: it holds roots of the caller's
    rw [hc, Option.some.injEq] at hv; subst hv
    exact hnone _ (hbig _ (by omega)) _ (by rw [heT]; exact hc) d hd hnm (hpe_dom k d hd) hrd
  · -- a moved parameter: it holds what the arguments hold
    rw [hc, Option.some.injEq] at hv; subst hv
    obtain ⟨i, hi, hty, hri⟩ := h.param_held hk (hnt hk (by simp)) (by simpa [Entry.vdeps, Mode.ownSlot] using hd) hnm
    obtain ⟨Ea, hEa, hla, _⟩ := h.arg i hi
    have hae : argE Γ (args.getD i 0) = Ea := by unfold argE; rw [hEa]; rfl
    rw [hae] at hty hri
    obtain ⟨Er, hEr, _⟩ := h.wf.live _ Ea hEa hla (Or.inl hty) d.root
      (by obtain ⟨d0, hd0, he⟩ := List.mem_map.mp hri; exact he ▸ List.mem_map_of_mem (List.mem_filter.mp hd0).1)
    exact hnone _ (hbig _ (by omega)) _ (by rw [heT]; exact hc) d hd hnm (by rw [hEr]; rfl) hrd
  · -- a changed argument: what it holds no argument reaches it back by
    rw [hc, Option.some.injEq] at hv; subst hv
    have hkl := lt_of_get hk
    obtain ⟨i, hi, _, hri⟩ := h.param_held hk (hnt hk (by simp)) (by simpa [Entry.vdeps, Mode.ownSlot] using hd) hnm
    rcases hrd with hrd | ⟨Ep, hp, hm, hpl, hpr⟩
    · exact h.inout_notMem hk hi (hrd ▸ hri)
    · rcases hback _ Ep _ hp hm hpl hpr with ⟨q, E0, d', h0, hm0, _, hd', hn', hr'⟩ |
          ⟨k', t', hk', d', hd', hn', hr'⟩
      · exact (h.anch_ne h0 hm0 hd' hn').2 k b t hk hr'.symm
      · have hkl' := lt_of_get hk'
        obtain ⟨Ea, _, hEa, _, _, hcase, _, hpk⟩ := h.pe_vdeps k' hd'
        rcases hcase with ⟨hra, _, _⟩ | ⟨d0, hd0, rfl⟩
        · have hne : k' ≠ k := fun e => by subst e; rw [hk] at hk'; cases hk'
          obtain ⟨_, _, _, _, hmvs, _⟩ := h.arg k hkl
          exact ((hmvs (by rw [get_of hk]; rfl)).2.2.2.2 k' hkl' hne).1 (hra ▸ hr')
        · have hae : argE Γ (args.getD k' 0) = Ea := by unfold argE; rw [hEa]; rfl
          apply h.inout_notMem hk hkl'
          rw [hae, ← hr']
          show d0.root ∈ _
          exact List.mem_map_of_mem (List.mem_filter.mpr ⟨hd0, by simpa using hn'⟩)
  · -- a binding of the caller's frame: as the caller had it
    have hΦ : (callS Γ F fn args m.nv x).Φ v = some E := by rw [h.frame_of hy hyx, ← hc]; exact hv
    obtain ⟨E0, h0, hl0, ht0, hm0, hvd⟩ := h.frame_src hΦ hl
    have hn0 : E0.ty ≠ .int ∨ E0.mode = .rootb := by rw [← ht0, ← hm0]; exact hn
    have hd0 : d ∈ E0.vdeps := (hvd hn).1 ▸ hd
    rcases hrd with hrd | ⟨Ep, hp, hm, hpl, hpr⟩
    · by_cases hk : d.kind = .own
      · exact hko hk hrd
      · exact h.noSelf.dir h0 hl0 hn0 hd0 hnm hk hrd
    · rcases h.canon_rootb hp hm hpl with ⟨Ep0, hp0, hmp0, hlp0, hvdp⟩ | ⟨k, t, _, hk, _⟩
      · exact h.noSelf v E0 h0 hl0 hn0
          (.thru (.dir h0 hd0 hnm hko) hp0 hmp0 hlp0 (h.canon_reach_frame hpr Ep hp Ep0 hp0 hmp0 hlp0 hvdp))
      · obtain ⟨Er, hEr, _⟩ := h.wf.live v E0 h0 hl0 hn0 d.root (List.mem_map_of_mem hd0)
        rw [← hk, hbig _ (by omega)] at hEr; cases hEr
  · rw [hc] at hv; cases hv

/-- AGORA-1316: the call's memory with `thru` parameters (`sigCtxT`). -/
theorem minvT (h : CallH P Γ F x fn args m.nv) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) :
    MInv (callMem m m1 fn x) ((callS Γ F fn args m.nv x).canon (sigCtxT fn)) where
  dom y := by
    rcases h.ctx_casesT y with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [hcT, h.st_inp hb hkT]; rfl
    rw [heT]
    rcases h.ctx_cases y hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b, t, hk, rfl, hc⟩ | ⟨hy, hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc]
    · rw [h.st_x]; rfl
    · rw [st_r]; rfl
    · rw [h.st_inp hb hk]; rfl
    · rw [h.st_sink hb hk]; rfl
    · have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, _⟩ := h.arg k hkl
      have hu := h.untouched_lt (h.argLt hkl) (h.arg_ne hkl).1 (fun k' t' hk' he => by
        have := h.moving (lt_of_get hk') hkl (by rw [get_of hk']; rfl) he.symm
        subst this; rw [hk] at hk'; cases hk')
      rw [h.st_other hb hu, ← hi.dom, hEa]; rfl
    · by_cases hs : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = y
      · obtain ⟨k, t, hk, rfl⟩ := hs
        obtain ⟨Ea, hEa, _⟩ := h.arg k (lt_of_get hk)
        obtain ⟨E1, h1, _⟩ := h.postdm.get hEa
        rw [h.st_sinkArg hb hk, h1]; rfl
      · rw [h.st_other hb (h.frame_untouched hy hyx (fun k t hk he => hs ⟨k, t, hk, he⟩)), ← hi.dom,
          ← h.postdm.1]
        cases callPost Γ fn args y <;> rfl
    · rw [h.st_other hb (h.high_untouched hv)]
      cases h' : m.st (m.nv + v) with
      | none => rfl
      | some sl => exact absurd (dom_lt hi h') (Nat.not_lt.mpr (Nat.le_add_right _ _))
  slot y E hy := by
    rcases h.ctx_casesT y with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [hcT] at hy; cases hy
      obtain ⟨vT, hvT, hokT⟩ := h.slot_thru hi hb hkT hktT
      have htok : tT.ok = true := (h.fnok.2.2.2.2.2.2.1 _ (List.mem_of_getElem? hkT)).1
      exact ⟨_, h.st_inp hb hkT, htok, SlotOK0.slotOK ⟨rfl, (by intro hos; cases hos), fun _ _ => ⟨vT, hvT, hokT⟩⟩⟩
    rw [heT] at hy
    rcases h.ctx_cases y hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b, t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hy <;> (try cases hy)
    · obtain ⟨_, _, _, hok, _⟩ := h.fnok
      exact ⟨_, h.st_x m1, hok, slot_empty (by simp [callX, resMode_ownSlot]) rfl
        (fun ho => h.resTy_vec ho)⟩
    · obtain ⟨_, _, _, hok, _⟩ := h.fnok
      exact ⟨_, st_r m1, hok, slot_empty (by simp [resMode_ownSlot]) rfl (fun ho => h.resTy_vec ho)⟩
    · obtain ⟨v, hv, hok⟩ := h.slot_inp hi hb hk
      have hpm : (callPe Γ fn.params args k).mode = .rootb := by rw [← h.pe_not (by cases hcK : fn.thruOn.contains k with | false => rfl | true => exact absurd (by simp) (hy0T k (by simpa [List.contains_eq_mem] using hcK)))]; exact h.sOK.pe_rb k
      refine ⟨_, h.st_inp hb hk, ?_, SlotOK0.slotOK ⟨by rw [hpm]; rfl, fun hos => ?_, fun _ _ => ⟨v, hv, hok⟩⟩⟩
      · have hkl := lt_of_get hk
        obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hkl
        unfold callPe; rw [hk]; simp only; rw [hae]
        split
        · rfl
        · show Ea.ty.ok = true; exact hi.tyok hEa
      · rw [hpm] at hos; cases hos
    · have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hl, hok, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hm, _⟩ := hok
      simp only at hty
      obtain ⟨T, hT, hw, hv, _⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hl hm
      refine ⟨_, h.st_sink hb hk, by show t.ok = true; rw [← hty]; exact hi.tyok hEa,
        SlotOK0.slotOK ⟨rfl, fun _ => ⟨?_, ?_, ?_⟩, ?_⟩⟩
      · obtain ⟨_, hs⟩ := h.param_ok hk; exact hs (by simp)
      · intro T' hT'; rw [hT] at hT'; cases hT'; show WFv t _; rw [← hty]; exact hw
      · intro _; exact ⟨T, by rw [hT]; rfl, by show ViewsOK _ t T _; rw [← hty]; exact hv.mono (fun _ hd => ownHeld_σA_sub hd)⟩
      · intro hos; cases hos
    · have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hl, hok, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hcan, _⟩ := hok
      simp only at hty
      have hm : Ea.mode = .own := by
        rcases hcan with hm | ⟨b', hm, _⟩
        · exact hm
        · exact absurd hm (h.noInout _ Ea b' hEa)
      obtain ⟨T, hT, hw, hv, _⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hl hm
      have hu := h.untouched_lt (h.argLt hkl) (h.arg_ne hkl).1 (fun k' t' hk' he => by
        have := h.moving (lt_of_get hk') hkl (by rw [get_of hk']; rfl) he.symm
        subst this; rw [hk] at hk'; cases hk')
      refine ⟨_, by rw [h.st_other hb hu, hT], by show t.ok = true; rw [← hty]; exact hi.tyok hEa,
        SlotOK0.slotOK ⟨rfl, fun _ => ⟨?_, ?_, ?_⟩, ?_⟩⟩
      · obtain ⟨_, hs⟩ := h.param_ok hk; exact hs (by simp)
      · intro T' hT'; cases hT'; show WFv t _; rw [← hty]; exact hw
      · intro _; exact ⟨T, rfl, by show ViewsOK _ t T _; rw [← hty]; exact hv.mono (fun _ hd => ownHeld_σA_sub hd)⟩
      · intro hos; cases hos
    · obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hy
      exact h.slot_frame hi hb hy' hyx h1'
  heap := h.heap hi hb
  nvSt y hy := by
    obtain ⟨_, hnv, _⟩ := h.fnok
    show y < m.nv + fn.nvars
    by_cases hyx : y = x
    · rw [hyx]; exact Nat.lt_of_lt_of_le h.xlt (Nat.le_add_right _ _)
    by_cases hyr : y = m.nv + fn.params.length
    · rw [hyr]; exact Nat.add_lt_add_left hnv _
    by_cases hsl : ∃ (k : Nat) (p : PMode × Ty), fn.params[k]? = some p ∧ (∀ b, p.1 ≠ .inout b) ∧
        y = m.nv + 0 + k
    · obtain ⟨k, p, hk, _, rfl⟩ := hsl
      rw [Nat.add_zero]; exact Nat.add_lt_add_left (Nat.lt_trans (lt_of_get hk) hnv) _
    by_cases hsa : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = y
    · obtain ⟨k, t, hk, rfl⟩ := hsa
      exact Nat.lt_of_lt_of_le (h.argLt (lt_of_get hk)) (Nat.le_add_right _ _)
    have hu : Untouched fn args m.nv x y := by
      refine ⟨hyx, hyr, fun k p hk hp he => hsl ⟨k, p, hk, hp, he⟩, fun k t hk he => ?_⟩
      have hkl := lt_of_get hk
      rw [getD_of (h.len ▸ hkl)] at he
      exact hsa ⟨k, t, hk, Option.some.inj he⟩
    rw [h.st_other hb hu] at hy
    exact Nat.lt_of_lt_of_le (hi.nvSt y hy) (Nat.le_add_right _ _)
  noInout y E b hy := by
    rcases h.ctx_casesT y with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [hcT] at hy; cases hy; intro he; cases he
    rw [heT] at hy
    rcases h.ctx_cases y hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b', t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hy <;> (try cases hy)
    · exact resMode_inout fn b
    · exact resMode_inout fn b
    · have := (h.sOK.pe_rb k); rw [h.pe_not (by cases hcK : fn.thruOn.contains k with | false => rfl | true => exact absurd (by simp) (hy0T k (by simpa [List.contains_eq_mem] using hcK)))] at this; rw [this]; simp
    · simp
    · simp
    · obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hy
      obtain ⟨E0, h0, hm⟩ := h.postdm.2 y E1' h1'
      rw [clean_mode, hm]; exact hi.noInout y E0 b h0
  noRegion y E hy := by
    rcases h.ctx_casesT y with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [hcT] at hy; cases hy; intro he; cases he
    rw [heT] at hy
    rcases h.ctx_cases y hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b', t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hy <;> (try cases hy)
    · exact resMode_region fn
    · exact resMode_region fn
    · have := (h.sOK.pe_rb k); rw [h.pe_not (by cases hcK : fn.thruOn.contains k with | false => rfl | true => exact absurd (by simp) (hy0T k (by simpa [List.contains_eq_mem] using hcK)))] at this; rw [this]; simp
    · simp
    · simp
    · obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hy
      obtain ⟨E0, h0, hm⟩ := h.postdm.2 y E1' h1'
      rw [clean_mode, hm]; exact hi.noRegion y E0 h0
  noDyn y E hy := by
    rcases h.ctx_casesT y with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [hcT] at hy; cases hy; intro he; cases he
    rw [heT] at hy
    rcases h.ctx_cases y hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b', t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hy <;> (try cases hy)
    · exact resMode_dyn fn
    · exact resMode_dyn fn
    · have := (h.sOK.pe_rb k); rw [h.pe_not (by cases hcK : fn.thruOn.contains k with | false => rfl | true => exact absurd (by simp) (hy0T k (by simpa [List.contains_eq_mem] using hcK)))] at this; rw [this]; simp
    · simp
    · simp
    · obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hy
      obtain ⟨E0, h0, hm⟩ := h.postdm.2 y E1' h1'
      rw [clean_mode, hm]; exact hi.noDyn y E0 h0
  wf := RSetup.canon_wf_sub h.sOK h.sigT_abs (sigCtxT_wf fn h.fnok.2.1) (sigCtxT_names fn)
  names := RSetup.canon_names_sub h.sOK h.sigT_abs (sigCtxT_names fn)
  fresh := h.fresh_canon
  noSelf := h.canon_noSelf
  held y E sl T hy hl hst hT := by
    rcases h.ctx_casesT y with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [hcT] at hy; cases hy
      rw [h.st_inp hb hkT] at hst; cases hst
      obtain ⟨hhv, hfn, hcase⟩ := h.thru_arg hi hkT hktT
      rcases hcase with ⟨Ea, V, hEa, _, _, _, hsa, hw, _⟩ | ⟨Eb, v, hEb, _, _, _, _, _, hsa, hok⟩
      · simp only [hsa, Option.bind, lendSlot, Option.some.injEq] at hT; subst hT
        intro c hc; have := names_lendOf V c hc; rw [hw.names_nil hhv] at this; cases this
      · -- (stage 4a) a borrow's value, of a type holding no closure: no name
        simp only [hsa, Option.bind, lendSlot, Option.some.injEq] at hT; subst hT
        intro c hc; rw [hok.names_nil_fn hfn] at hc; cases hc
    rw [heT] at hy
    rcases h.ctx_cases y hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b', t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hy <;> (try cases hy)
    · simp [callX] at hl
    · simp at hl
    · -- an `in` parameter: the argument's value, lent
      rw [h.st_inp hb hk] at hst; cases hst
      have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hkl
      obtain ⟨_, h1, hla, _⟩ := h.arg k hkl
      rw [hEa] at h1; cases h1
      cases hsa : m.st (args.getD k 0) with
      | none => rw [hsa] at hT; cases hT
      | some sa =>
        rw [hsa] at hT
        obtain ⟨o, val⟩ := sa
        cases val with
        | none => cases o <;> cases hT
        | some V =>
          have hV := hi.held _ Ea _ V hEa hla hsa rfl
          have hTV : NamesIn T Ea.held := by
            cases o
            · simp only [Option.bind, lendSlot, Option.some.injEq] at hT; subst hT; exact hV
            · simp only [Option.bind, lendSlot, Option.some.injEq] at hT; subst hT; exact hV.lendOf
          have hcp : (callPe Γ fn.params args k).held =
              if Ea.ty = .int then [] else typedDeps Ea.ty (Ea.held.map Dep.coarse) := by
            unfold callPe; rw [hk]; simp only; rw [hae]; split <;> rfl
          rw [hcp]
          split
          · rename_i hn
            have hVn := int_names hi hEa hla hn hsa rfl
            refine NamesIn.nil _ ?_
            cases o
            · simp only [Option.bind, lendSlot, Option.some.injEq] at hT; subst hT; exact hVn
            · simp only [Option.bind, lendSlot, Option.some.injEq] at hT; subst hT
              exact List.eq_nil_iff_forall_not_mem.mpr fun c hc => by
                have := names_lendOf V c hc; rw [hVn] at this; cases this
          · cases hf : Ea.ty.hasFn
            · -- its type holds no closure: nothing held by name
              rw [typedDeps_noFn hf]
              have hVn : V.names = [] := by
                obtain ⟨sl, hsl, _, hso, hown, hbor⟩ := hi.slotS _ Ea hEa (hi.noDyn _ Ea hEa)
                rw [hsa] at hsl; cases hsl
                cases o
                · obtain ⟨v, hv, hok⟩ := hbor (by simpa using hso.symm) hla
                  simp only [Option.some.injEq] at hv; subst hv
                  exact hok.names_nil_fn hf
                · exact ((hown (by simpa using hso.symm)).2.1 V rfl).names_nil_fn hf
              refine NamesIn.nil _ ?_
              cases o
              · simp only [Option.bind, lendSlot, Option.some.injEq] at hT; subst hT; exact hVn
              · simp only [Option.bind, lendSlot, Option.some.injEq] at hT; subst hT
                exact List.eq_nil_iff_forall_not_mem.mpr fun c hc => by
                  have := names_lendOf V c hc; rw [hVn] at this; cases this
            · rw [typedDeps_hasFn hf]; exact hTV.coarse.mono fun _ hd => mem_memDeps_nameDeps.mpr hd
    · -- a `sink` parameter: the argument's value, moved
      rw [h.st_sink hb hk] at hst; cases hst
      have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hla, hok, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hm, _⟩ := hok
      simp only at hty
      obtain ⟨T', hT', _, _, hn⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hla hm
      have hTT : T' = T := by rw [hT'] at hT; simpa using hT
      subst hTT
      refine NamesIn.mono (H := rds _ (if t.hasFn then _ else []) ++ ownHeld true t _) ?_
        (fun _ hd => List.mem_append_right _ hd)
      rw [← hty]; exact hn
    · -- an `inout` parameter: the argument itself
      have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hla, hok, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hcan, _⟩ := hok
      simp only at hty
      have hm : Ea.mode = .own := by
        rcases hcan with hm | ⟨b', hm, _⟩
        · exact hm
        · exact absurd hm (h.noInout _ Ea b' hEa)
      obtain ⟨T', hT', _, _, hn⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hla hm
      have hu := h.untouched_lt (h.argLt hkl) (h.arg_ne hkl).1 (fun k' t' hk' he => by
        have := h.moving (lt_of_get hk') hkl (by rw [get_of hk']; rfl) he.symm
        subst this; rw [hk] at hk'; cases hk')
      rw [h.st_other hb hu, hT'] at hst; cases hst
      simp only [Option.some.injEq] at hT; subst hT
      refine NamesIn.mono (H := rds _ (if t.hasFn then _ else []) ++ ownHeld true t _) ?_
        (fun _ hd => List.mem_append_right _ hd)
      rw [← hty]; exact hn
    · -- the frame: a live binding of the caller's, as it was
      obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hy
      obtain ⟨E0, h0, hl0, ht0, _, hvd0⟩ :=
        h.frame_src (y := y) (E := E1'.clean) (by rw [h.frame_of hy' hyx, h1']; rfl) hl
      by_cases hs : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = y
      · obtain ⟨k, t, hk, rfl⟩ := hs
        rw [h.st_sinkArg hb hk] at hst; cases hst; cases hT
      · rw [h.st_other hb (h.frame_untouched hy' hyx (fun k t hk he => hs ⟨k, t, hk, he⟩))] at hst
        have hN := hi.held y E0 sl T h0 hl0 hst hT
        by_cases hn : E1'.clean.ty ≠ .int ∨ E1'.clean.mode = .rootb
        · rw [(hvd0 hn).2]; exact hN
        · -- an integer: it captures nothing
          have hti : E0.ty = .int := by
            rw [← ht0]
            by_cases h' : E1'.clean.ty = .int
            · exact h'
            · exact absurd (Or.inl h') hn
          exact NamesIn.nil _ (int_names hi h0 hl0 hti hst hT)
  pkgs y sl T hst hT := by
    by_cases hyx : y = x
    · rw [hyx, h.st_x] at hst; cases hst; cases hT
    by_cases hyr : y = m.nv + fn.params.length
    · rw [hyr, st_r] at hst; cases hst; cases hT
    by_cases hsl : ∃ (k : Nat) (p : PMode × Ty), fn.params[k]? = some p ∧ (∀ b, p.1 ≠ .inout b) ∧
        y = m.nv + 0 + k
    · obtain ⟨k, ⟨pm, t⟩, hk, hp, rfl⟩ := hsl
      cases pm with
      | inp =>
        rw [h.st_inp hb hk] at hst; cases hst
        cases hsa : m.st (args.getD k 0) with
        | none => rw [hsa] at hT; cases hT
        | some sa =>
          rw [hsa] at hT
          obtain ⟨o, val⟩ := sa
          cases val with
          | none => cases o <;> cases hT
          | some V =>
            have hV := hi.pkgs _ _ V hsa rfl
            cases o
            · simp only [Option.bind, lendSlot, Option.some.injEq] at hT; subst hT; exact hV
            · simp only [Option.bind, lendSlot, Option.some.injEq] at hT; subst hT; exact hV.lendOf
      | sink =>
        rw [h.st_sink hb hk] at hst; cases hst
        cases hsa : m.st (args.getD k 0) with
        | none => rw [hsa] at hT; cases hT
        | some sa =>
          rw [hsa] at hT
          exact hi.pkgs _ sa T hsa hT
      | inout b => exact absurd rfl (hp b)
    by_cases hsa : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = y
    · obtain ⟨k, t, hk, rfl⟩ := hsa
      rw [h.st_sinkArg hb hk] at hst; cases hst; cases hT
    have hu : Untouched fn args m.nv x y := by
      refine ⟨hyx, hyr, fun k p hk hp he => hsl ⟨k, p, hk, hp, he⟩, fun k t hk he => ?_⟩
      have hkl := lt_of_get hk
      rw [getD_of (h.len ▸ hkl)] at he
      exact hsa ⟨k, t, hk, Option.some.inj he⟩
    rw [h.st_other hb hu] at hst
    exact hi.pkgs y sl T hst hT
  noPkg y E sl T hy hst hT hfn := by
    intro fs te ms e cs hs
    rcases h.ctx_casesT y with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [hcT] at hy; cases hy
      obtain ⟨vT, hvT, hokT⟩ := h.slot_thru hi hb hkT hktT
      rw [h.st_inp hb hkT] at hst; cases hst
      rw [hvT] at hT; cases hT
      exact hokT.no_pkg hfn hs
    rw [heT] at hy
    rcases h.ctx_cases y hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b, t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hy <;> (try cases hy)
    · rw [h.st_x m1] at hst; cases hst; cases hT
    · rw [st_r m1] at hst; cases hst; cases hT
    · obtain ⟨v, hv, hok⟩ := h.slot_inp hi hb hk
      rw [h.st_inp hb hk] at hst; cases hst
      rw [hv] at hT; cases hT
      exact hok.no_pkg hfn hs
    · have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hl, hok, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hm, _⟩ := hok
      simp only at hty
      obtain ⟨T0, hT0, hw, _, _⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hl hm
      rw [h.st_sink hb hk] at hst; cases hst
      simp only [hT0, Option.bind, Option.some.injEq] at hT; subst hT
      exact hw.no_pkg (by rw [hty]; exact hfn) hs
    · have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hl, hok, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hcan, _⟩ := hok
      simp only at hty
      have hm : Ea.mode = .own := by
        rcases hcan with hm | ⟨b', hm, _⟩
        · exact hm
        · exact absurd hm (h.noInout _ Ea b' hEa)
      obtain ⟨T0, hT0, hw, _, _⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hl hm
      have hu := h.untouched_lt (h.argLt hkl) (h.arg_ne hkl).1 (fun k' t' hk' he => by
        have := h.moving (lt_of_get hk') hkl (by rw [get_of hk']; rfl) he.symm
        subst this; rw [hk] at hk'; cases hk')
      rw [h.st_other hb hu, hT0] at hst; cases hst; cases hT
      exact hw.no_pkg (by rw [hty]; exact hfn) hs
    · obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hy
      exact h.noPkg_frame hi hb hy' hyx h1' hst hT (by rw [clean_ty] at hfn; exact hfn) hs
  selfOwn y E T hy hT ho := by
    rcases h.ctx_casesT y with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [h.st_inp hb hkT] at hT; cases hT
    rw [heT] at hy
    rcases h.ctx_cases y hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b, t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hy <;> (try cases hy)
    · rw [h.st_x] at hT; simp at hT
    · rw [st_r] at hT; simp at hT
    · rw [h.st_inp hb hk] at hT; cases hT
    · -- a `sink` argument's tree, moved in: its argument views nothing of itself
      have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hl, hok, hmvs, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hm, _⟩ := hok
      obtain ⟨T0, hT0, _, _, _⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hl hm
      rw [h.st_sink hb hk] at hT
      simp only [hT0, Option.bind, Option.some.injEq] at hT; cases hT
      obtain ⟨_, _, hns, _⟩ := hmvs (by rw [get_of hk]; rfl)
      refine hi.selfOwn _ Ea T hEa hT0 (Or.inl ⟨hl, fun d hd _ hr => hns (by rw [get_of hk]) ?_⟩)
      rw [← hr]; exact List.mem_map_of_mem (by rw [Entry.vdeps, hm]; exact List.mem_append_right _ hd)
    · have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hl, hok, hmvs, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hcan, _⟩ := hok
      have hm : Ea.mode = .own := by
        rcases hcan with hm | ⟨b', hm, _⟩
        · exact hm
        · exact absurd hm (h.noInout _ Ea b' hEa)
      obtain ⟨T0, hT0, _, _, _⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hl hm
      have hu := h.untouched_lt (h.argLt hkl) (h.arg_ne hkl).1 (fun k' t' hk' he => by
        have := h.moving (lt_of_get hk') hkl (by rw [get_of hk']; rfl) he.symm
        subst this; rw [hk] at hk'; cases hk')
      rw [h.st_other hb hu, hT0] at hT; cases hT
      -- an `inout` argument depends on itself only by name, of the parameter's bound
      obtain ⟨_, _, _, hio, _⟩ := hmvs (by rw [get_of hk]; rfl)
      refine hi.selfOwn _ Ea T hEa hT0 (Or.inl ⟨hl, fun d hd hk' hr => ?_⟩)
      have := (hio b (by rw [get_of hk]) d (by rw [Entry.vdeps, hm]; exact List.mem_append_right _ hd) hr).2
      exact this (by rw [← (hio b (by rw [get_of hk]) d (by rw [Entry.vdeps, hm]; exact List.mem_append_right _ hd) hr).1, hk']; rfl)
    · obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hy
      exact h.selfOwn_frame hi hb hy' hyx h1' hT ho
  armed y E sl hy hsl := by
    -- only a caller binding is one `letd` made
    cases hdb : E.dbind with
    | false => exact ArmOK.of_dbind hdb
    | true =>
      obtain ⟨hren, hyx, E1, h1, rfl⟩ := h.dbind_frame hy hdb
      exact h.armed_frame hi hb hren hyx h1 hsl
  shares y E sl T hy hst hown hT := by
    rcases h.ctx_casesT y with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [h.st_inp hb hkT] at hst; cases hst; cases hown
    rw [heT] at hy
    rcases h.ctx_cases y hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b', t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hy <;> (try cases hy)
    · rw [h.st_x] at hst; cases hst; cases hT
    · rw [st_r] at hst; cases hst; cases hT
    · rw [h.st_inp hb hk] at hst; cases hst; cases hown
    · -- a `sink` parameter: the argument's value, moved
      rw [h.st_sink hb hk] at hst; cases hst
      have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hla, hok, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hm, _⟩ := hok
      simp only at hty
      obtain ⟨T', hT', _⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hla hm
      rw [hT'] at hT; cases hT
      show SharesOK _ t _; rw [← hty]; exact (hi.shares _ Ea _ _ hEa hT' rfl rfl).of_blk hb.blk
    · -- an `inout` parameter: the argument itself
      have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hla, hok, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hcan, _⟩ := hok
      simp only at hty
      have hm : Ea.mode = .own := by
        rcases hcan with hm | ⟨b', hm, _⟩
        · exact hm
        · exact absurd hm (h.noInout _ Ea b' hEa)
      obtain ⟨T', hT', _⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hla hm
      have hu := h.untouched_lt (h.argLt hkl) (h.arg_ne hkl).1 (fun k' t' hk' he => by
        have := h.moving (lt_of_get hk') hkl (by rw [get_of hk']; rfl) he.symm
        subst this; rw [hk] at hk'; cases hk')
      rw [h.st_other hb hu, hT'] at hst; cases hst
      simp only [Option.some.injEq] at hT; subst hT
      show SharesOK _ t _; rw [← hty]; exact (hi.shares _ Ea _ _ hEa hT' rfl rfl).of_blk hb.blk
    · -- the frame: a caller binding's value, as it was
      obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hy
      obtain ⟨E0, h0, _, ht0⟩ := h.postdt.2 y E1' h1'
      by_cases hs : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = y
      · obtain ⟨k, t, hk, rfl⟩ := hs
        rw [h.st_sinkArg hb hk] at hst; cases hst; cases hT
      · rw [h.st_other hb (h.frame_untouched hy' hyx (fun k t hk he => hs ⟨k, t, hk, he⟩))] at hst
        rw [clean_ty, ht0]; exact (hi.shares y E0 sl T h0 hst hown hT).of_blk hb.blk
  blocks k bl hk := by
    rw [show (callMem m m1 fn x).blk = m.blk from hb.blk] at hk
    obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k bl hk
    exact ⟨h1, h2.of_blk hb.blk, fun p hp => ⟨(h3 p hp).1, (h3 p hp).2.of_blk hb.blk⟩, h4⟩
  rootbLive p E hp hrb := by
    rcases h.ctx_casesT p with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [hcT] at hp; cases hp; cases hrb
    rw [heT] at hp
    rcases h.ctx_cases p hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b', t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hp <;> (try cases hp)
    · exact absurd hrb (resMode_ne' fn)
    · exact absurd hrb (resMode_ne' fn)
    · exact callPe_live _ _ _ _
    · cases hrb
    · cases hrb
    · obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hp
      rw [clean_mode] at hrb
      rw [clean_live]; exact h.post_live_rootb h1' hrb
  rootbLt p E hp hrb r hr := by
    rcases h.ctx_casesT p with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · rw [hcT] at hp; cases hp; cases hrb
    rw [heT] at hp
    rcases h.ctx_cases p hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b', t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, v, hv, rfl⟩ <;> rw [hc] at hp <;> (try cases hp)
    · exact absurd hrb (resMode_ne' fn)
    · exact absurd hrb (resMode_ne' fn)
    · obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
      rcases RSetup.pe_dep h.sOK (by rw [h.pe_not (by cases hcK : fn.thruOn.contains k with | false => rfl | true => exact absurd (by simp) (hy0T k (by simpa [List.contains_eq_mem] using hcK)))]; exact hd) with ⟨_, Er, hEr, _⟩ | ⟨hs, _⟩
      · exact Nat.lt_of_lt_of_le (h.frame_lt hEr) (Nat.le_add_right _ _)
      · obtain ⟨w, b, t, rfl, hbw, _⟩ := RSetup.sym_ren h.sOK hs
        simp only [callS, bndOf] at hbw
        split at hbw
        · rename_i b' t' hwp
          show callRen fn.params args m.nv w < _
          simp only [callRen, hwp]
          exact Nat.lt_of_lt_of_le (h.argLt (lt_of_get hwp)) (Nat.le_add_right _ _)
        · cases hbw
    · cases hrb
    · cases hrb
    · obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hp
      rw [clean_mode] at hrb
      obtain ⟨E0, h0, hm⟩ := h.postdm.2 p E1' h1'
      have := h.post_rootb h0 (hm ▸ hrb)
      rw [h1'] at this; cases this
      rw [clean_id (Or.inr hrb) (h.post_live_rootb h1' hrb)] at hr
      exact hi.rootbLt p E1' h0 (hm ▸ hrb) r hr
  pkgFree y E o v hy hal hst i hn := by
    -- AGORA-901: what the callee names, the caller's bindings name
    have hfr := PkgFreeId.of_moved (h.own_back hi hb) (i := i)
    have hnm := PkgNames.of_moved (h.own_back hi hb) hn
    rcases h.ctx_casesT y with ⟨kT, tT, hkT, hktT, rfl, hcT⟩ | ⟨hy0T, heT⟩
    · -- AGORA-1316: a `thru` parameter: its argument's tree, lent
      rw [hcT] at hy; cases hy
      rw [h.st_inp hb hkT] at hst
      simp only [Option.some.injEq, Slot.mk.injEq] at hst
      obtain ⟨-, hsv⟩ := hst
      obtain ⟨hhv, hfn, hcase⟩ := h.thru_arg hi hkT hktT
      obtain ⟨Er, hEr, _⟩ := h.thruArgs kT hktT
      have hroots : ∀ d ∈ memDeps (⟨argRootOf Γ (args.getD kT 0), (argKindOf Γ (args.getD kT 0)).coarse⟩ :: (callS Γ F fn args m.nv x).A),
          (Γ d.root).isSome := by
        intro d hd
        rcases List.mem_cons.mp (List.mem_filter.mp hd).1 with rfl | ha
        · show (Γ (argRootOf Γ (args.getD kT 0))).isSome = true; rw [hEr]; rfl
        · rcases RSetup.mem_A.mp ha with ha | ha
          · obtain ⟨_, Er, hEr, _⟩ := h.R_facts ((callS Γ F fn args m.nv x).compAll_Rd h.sOK ((callS Γ F fn args m.nv x).compAll_Rf h.sOK ha)).1
            rw [hEr]; rfl
          · obtain ⟨Er, hEr, _⟩ := h.argNames_rootE ((h.mem_N).mp ha).1
            rw [hEr]; rfl
      have hrootsA : ∀ d ∈ memDeps (callS Γ F fn args m.nv x).A, (Γ d.root).isSome := fun d hd =>
        hroots d (List.mem_filter.mpr ⟨List.mem_cons_of_mem _ (List.mem_filter.mp hd).1, (List.mem_filter.mp hd).2⟩)
      rcases hcase with ⟨Ea, V, hEa, hla, hm, hty, hsa, hw, h1⟩ | ⟨Eb, v, hEb, hlb, hmb, htb, hmd, hmh, hsa, hok⟩
      · rw [hsa] at hsv; simp only [Option.bind, lendSlot, Option.some.injEq] at hsv; subst hsv
        have hks : argKindOf Γ (args.getD kT 0) = .self := by
          rcases argRootOf_cases Γ (args.getD kT 0) with ⟨_, h2⟩ | ⟨hmb', _⟩
          · exact h2
          · exfalso; unfold argE at hmb'; rw [hEa] at hmb'; simp only [Option.getD_some] at hmb'
            rw [hm] at hmb'; cases hmb'
        rw [h1, hks] at hroots
        rw [hks] at hnm
        have hnΓ : PkgNames m Γ ⟨tT, .bor, true, ⟨args.getD kT 0, .self⟩ :: (callS Γ F fn args m.nv x).A,
            (callS Γ F fn args m.nv x).A, false, false, false, false⟩ (lendOf V) i := by
          rw [h1] at hnm
          exact PkgNames.mapClean (fun h => by exact h) (fun h => by exact h)
            (fun hc => h.cleanDeps_back hi hc hroots)
            (fun hc => h.cleanDeps_back hi hc (fun d hd => by
              rcases List.mem_append.mp (List.mem_filter.mp hd).1 with hd' | hd'
              · exact hroots d (List.mem_filter.mpr ⟨hd', (List.mem_filter.mp hd).2⟩)
              · exact hrootsA d (List.mem_filter.mpr ⟨hd', (List.mem_filter.mp hd).2⟩)))
            (fun hc => h.cleanDeps_back hi hc hrootsA) hnm
        refine hfr ?_
        have hnh : ∀ c', ¬ Sub (.href c') V := fun _ => hw.noHref
        exact lend_pkgNames hi.heap (Or.inl ⟨_, V, hsa, Sub.refl _⟩) hnh rfl
          (fun _ ⟨_, hb'⟩ => PkgFreeAt.top hi.heap hsa (bare_lend_ids V hnh hb'))
          (fun _ i o l hv => absurd hv (hw.noView hhv))
          (fun _ i o l he => by subst he; exact absurd (Sub.refl _) (hw.noView hhv))
          (fun _ d1 o' l' he => by subst he; exact absurd (Sub.refl _) (hw.noView hhv))
          hnΓ
      · -- (stage 4a) a borrow of the whole of its root: what the slot names,
        -- the borrow names (its memory is the root by its handle, it holds
        -- none), and no package holds that (`pkgFree` of the borrow's)
        rw [hsa] at hsv; simp only [Option.bind, lendSlot, Option.some.injEq] at hsv; subst hsv
        -- (its memory is the root, the way it reaches it: coarse, in the slot)
        have hcm : ∀ D : List Dep, memDeps D = [⟨argRootOf Γ (args.getD kT 0), argKindOf Γ (args.getD kT 0)⟩] →
            ∀ d ∈ memDeps (D.map Dep.coarse), d ∈ ⟨argRootOf Γ (args.getD kT 0), (argKindOf Γ (args.getD kT 0)).coarse⟩ ::
              (callS Γ F fn args m.nv x).A := fun D hD d hd => by
          obtain ⟨hd1, hd2⟩ := List.mem_filter.mp hd
          obtain ⟨d0, hd0, rfl⟩ := List.mem_map.mp hd1
          have : d0 ∈ memDeps D := List.mem_filter.mpr ⟨hd0, by simpa [Dep.coarse_kind] using hd2⟩
          rw [hD, List.mem_singleton] at this; subst this; exact List.mem_cons_self
        have hsubP := hcm Eb.path hmd
        have hsubPH := hcm (Eb.path ++ Eb.held) (by
          have : memDeps (Eb.path ++ Eb.held) = memDeps Eb.path ++ memDeps Eb.held := List.filter_append _ _
          rw [this, hmh, List.append_nil, hmd])
        have hnΓ : PkgNames m Γ Eb v i :=
          PkgNames.mapClean (fun _ => Or.inl hmb) (fun hc => by simp [Mode.ownSlot] at hc)
            (fun hc => CleanDeps.of_map_coarse ((h.cleanDeps_back hi hc hroots).subMem hsubP))
            (fun hc => CleanDeps.of_map_coarse ((h.cleanDeps_back hi hc.left hroots).subMem hsubPH))
            (fun _ d hd => by rw [hmh] at hd; cases hd) hnm
        exact hfr (hi.pkgFree _ Eb false v hEb (by simp [Alive, hlb]) hsa i hnΓ)
    rw [heT] at hy
    rcases h.ctx_cases y hy0T with ⟨rfl, hc⟩ | ⟨rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ | ⟨k, t, hk, rfl, hc⟩ |
        ⟨k, b', t, hk, rfl, hc⟩ | ⟨hy', hyx, hc⟩ | ⟨hc, w, hw, rfl⟩ <;> rw [hc] at hy <;> (try cases hy)
    · rcases hal with h' | ⟨h', _⟩ <;> simp [callX] at h'
    · rcases hal with h' | ⟨h', _⟩ <;> simp at h'
    · -- an `in` parameter: the argument's value, lent
      rw [h.st_inp hb hk] at hst
      simp only [Option.some.injEq, Slot.mk.injEq] at hst
      obtain ⟨-, hsv⟩ := hst
      have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hae⟩ := h.argE_eq hkl
      obtain ⟨_, h1, hla, _⟩ := h.arg k hkl
      rw [hEa] at h1; cases h1
      obtain ⟨v', hv', hok⟩ := h.slot_inp hi hb hk
      rw [hsv] at hv'; cases hv'
      by_cases hint : Ea.ty = .int
      · have hcp : callPe Γ fn.params args k = ⟨.int, .rootb, true, [], [], false, false, false, false⟩ := by
          unfold callPe; rw [hk]; simp only; rw [hae]; simp [hint]
        rw [hcp] at hok
        obtain ⟨n, rfl⟩ := valOK_int.mp hok
        exact absurd hn PkgNames.none_int
      · have hcp : callPe Γ fn.params args k = ⟨Ea.ty, .rootb, true,
            typedDeps Ea.ty ((derive (args.getD k 0) Ea .self).map Dep.coarse),
            typedDeps Ea.ty (Ea.held.map Dep.coarse), false, false, false, false⟩ := by
          unfold callPe; rw [hk]; simp only; rw [hae]; simp [hint]
        rw [hcp] at hnm
        have hdD := MInv.dom_roots (wf_derive hi hEa hla hint .self)
        have hdH := MInv.dom_roots (wf_held hi hEa hla hint)
        have hnΓ : PkgNames m Γ ⟨Ea.ty, .rootb, true, derive (args.getD k 0) Ea .self, Ea.held, false, false, false, false⟩
            v i :=
          PkgNames.mapClean (fun h => by exact h) (fun h => by exact h)
            (fun hc => h.cleanDeps_back hi (CleanDeps.typed.mp hc).of_map_coarse hdD)
            (fun hc => (h.cleanDeps_back hi (CleanDeps.typed.mp hc.left).of_map_coarse hdD).append
              (h.cleanDeps_back hi (CleanDeps.typed.mp hc.right).of_map_coarse hdH))
            (fun hc => h.cleanDeps_back hi (CleanDeps.typed.mp hc).of_map_coarse hdH) hnm
        refine hfr ?_
        cases hsa : m.st (args.getD k 0) with
        | none => rw [hsa] at hsv; cases hsv
        | some sa =>
          rw [hsa] at hsv
          obtain ⟨o', val⟩ := sa
          cases val with
          | none => cases o' <;> cases hsv
          | some V =>
            obtain ⟨sl, hsl, _, hso, hown, _⟩ := hi.slotS _ Ea hEa (hi.noDyn _ Ea hEa)
            rw [hsa] at hsl; cases hsl
            cases o'
            · -- a borrow's value, as it is
              simp only [Option.bind, lendSlot, Option.some.injEq] at hsv; subst hsv
              have hos : Ea.mode.ownSlot = false := by simpa using hso.symm
              have hmb : Ea.mode = .bor ∨ Ea.mode = .rootb := by
                rcases hi.mode_cases hEa with hm | hm | hm <;> simp [hm, Mode.ownSlot] at hos ⊢
              have hcy := derive_clean_path hEa hmb (k := .self) rfl
              refine hi.pkgFree _ Ea false V hEa (Or.inl hla) hsa i ?_
              rcases hnΓ with ⟨_, hc, hv'⟩ | ⟨_, hc, hv'⟩ | ⟨_, hc, hv'⟩ | ⟨h', _⟩
              · exact Or.inl ⟨hmb, hcy hc, hv'⟩
              · exact Or.inr (Or.inl ⟨hmb, (hcy hc.left).append hc.right, hv'⟩)
              · exact Or.inr (Or.inr (Or.inl ⟨hmb, hc, hv'⟩))
              · cases h'
            · -- an owner's tree, lent: the projection lemma
              simp only [Option.bind, lendSlot, Option.some.injEq] at hsv; subst hsv
              have hos : Ea.mode.ownSlot = true := by simpa using hso.symm
              obtain ⟨T', hT', hw, _⟩ := hi.own_val hEa hla hos
              rw [hsa] at hT'; cases hT'
              have hnh : ∀ c', ¬ Sub (.href c') V := fun _ => hw.noHref
              have hvw : CleanDeps Γ Ea.held → ∀ i o l, Sub (.view i o l) V → PkgFreeId m i :=
                fun hcl i o l hv =>
                  hi.pkgFree _ Ea true V hEa (Or.inl hla) hsa i (Or.inr (Or.inr (Or.inr ⟨hos, hcl, o, l, hv⟩)))
              exact lend_pkgNames
                (E' := ⟨Ea.ty, .bor, true, derive (args.getD k 0) Ea .self, Ea.held, false, false, false, false⟩)
                hi.heap (Or.inl ⟨_, V, hsa, Sub.refl _⟩) hnh rfl
                (fun _ ⟨_, hb'⟩ => PkgFreeAt.top hi.heap hsa (bare_lend_ids V hnh hb'))
                hvw (fun _ i o l he => absurd he (hw.owning_noView (hown hos).1))
                (fun _ d1 o' l' he => absurd he (hw.owning_noView (hown hos).1))
                (PkgNames.remode (hn := hnΓ) (by rfl) (by rfl) (by rfl) (fun _ => by exact Or.inl rfl))
    · -- a `sink` parameter: the argument's tree, moved
      rw [h.st_sink hb hk] at hst
      simp only [Option.some.injEq, Slot.mk.injEq] at hst
      obtain ⟨-, hsv⟩ := hst
      have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hla, hok, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hm, _⟩ := hok
      simp only at hty
      obtain ⟨T', hT', _⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hla hm
      rw [hT'] at hsv
      change some T' = some v at hsv; cases hsv
      obtain ⟨hc, o', l', hv⟩ := hnm.own rfl
      subst hty
      exact hfr (h.own_param_free hi hkl hEa hla hm hT' hc (fun hhv d hd => List.mem_append_left _ (by
        rw [ite_eq_left (show regioned _ = true by simpa [regioned] using hhv)]
        exact h.σmap_mem hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa (fun e => by rw [e] at hhv; cases hhv) (mem_coarseMem.mpr ⟨d, hd, rfl⟩))) hv)
    · -- an `inout` parameter: the argument itself
      have hkl := lt_of_get hk
      obtain ⟨Ea, hEa, hla, hok, _⟩ := h.arg k hkl
      rw [get_of hk] at hok
      obtain ⟨hty, hcan, _⟩ := hok
      simp only at hty
      have hm : Ea.mode = .own := by
        rcases hcan with hm | ⟨b'', hm, _⟩
        · exact hm
        · exact absurd hm (h.noInout _ Ea b'' hEa)
      obtain ⟨T', hT', _⟩ := h.slot_ownArg hi hb hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa hla hm
      have hu := h.untouched_lt (h.argLt hkl) (h.arg_ne hkl).1 (fun k' t' hk' he => by
        have := h.moving (lt_of_get hk') hkl (by rw [get_of hk']; rfl) he.symm
        subst this; rw [hk] at hk'; cases hk')
      rw [h.st_other hb hu, hT'] at hst; cases hst
      obtain ⟨hc, o', l', hv⟩ := hnm.own rfl
      subst hty
      exact hfr (h.own_param_free hi hkl hEa hla hm hT' hc (fun hhv d hd => List.mem_append_left _ (by
        rw [ite_eq_left (show regioned _ = true by simpa [regioned] using hhv)]
        exact h.σmap_mem hkl (fun hm => by obtain ⟨_, h'⟩ := Fn.mem_thruOn hm; rw [hk] at h'; cases h') hEa (fun e => by rw [e] at hhv; cases hhv) (mem_coarseMem.mpr ⟨d, hd, rfl⟩))) hv)
    · -- the frame: as the caller has it
      obtain ⟨E1', h1', rfl⟩ := Option.map_eq_some_iff.mp hy
      by_cases hs : ∃ (k : Nat) (t : Ty), fn.params[k]? = some (PMode.sink, t) ∧ args.getD k 0 = y
      · obtain ⟨k, t, hk, rfl⟩ := hs
        rw [h.st_sinkArg hb hk] at hst; cases hst
      rw [h.st_other hb (h.frame_untouched hy' hyx (fun k t hk he => hs ⟨k, t, hk, he⟩))] at hst
      have hmv : ∀ pa ∈ fn.params.zip args, pa.1.1.moves = true → pa.2 ≠ y := by
        intro pa hpa hmo hpy
        obtain ⟨k, hk, _, rfl⟩ := RSetup.mem_zip_getD hpa
        simp only at hmo hpy
        have hget : fn.params[k]? = some fn.params[k] := List.getElem?_eq_getElem hk
        generalize hp : fn.params[k] = p at hmo hget
        obtain ⟨pm, t⟩ := p
        cases pm with
        | inp => cases hmo
        | sink => exact hs ⟨k, t, hget, hpy⟩
        | inout b => exact hy' k (by unfold callRen; rw [hget]; exact hpy)
      obtain ⟨E2, h2, ht2, hm2, hp2, hh2, hl2⟩ := killNames_get _ h1'
      obtain ⟨E0, h0, ht0, hm0, hp0, hh0, hl0⟩ := callPostAux_frame fn.params args 0 Γ hmv E2 h2
      obtain ⟨E0', h0', _, hdb0⟩ := h.post_frame_flags hmv h1'
      rw [h0] at h0'; cases h0'
      have hmE : E1'.mode = E0.mode := hm2.trans hm0
      have htE : E1'.ty = E0.ty := ht2.trans ht0
      have hpE : E1'.path = E0.path := hp2.trans hp0
      have hhE : E1'.held = E0.held := hh2.trans hh0
      have hlE : E1'.live = true → E0.live = true := fun hl => (hl0 (hl2 hl).1).1
      refine hfr ?_
      cases hos : E0.mode.ownSlot
      · -- a borrow: live, as the caller has it
        have hmb : E0.mode = .bor ∨ E0.mode = .rootb := by
          rcases hi.mode_cases h0 with hm | hm | hm <;> simp [hm, Mode.ownSlot] at hos ⊢
        have hl1 : E1'.live = true := by
          have := Alive.live_of_bor hal (by rw [clean_mode, hmE]; exact hmb)
          rwa [clean_live] at this
        have hl0' := hlE hl1
        obtain ⟨w, hw, hok⟩ := hi.bor_val h0 hl0' hos (hi.noDyn _ _ h0)
        rw [hst] at hw; cases hw
        by_cases hint : E0.ty = .int
        · rw [hint] at hok; obtain ⟨n, rfl⟩ := valOK_int.mp hok; exact absurd hn PkgNames.none_int
        rw [clean_id (Or.inl (by rw [htE]; exact hint)) hl1] at hnm
        have hdV := MInv.dom_roots (hi.wf y E0 h0 hl0' (Or.inl hint))
        have hvd : E0.vdeps = E0.path ++ E0.held := by simp [Entry.vdeps, hos]
        have hdom : ∀ D, D ⊆ E0.vdeps → ∀ d ∈ memDeps D, (Γ d.root).isSome := fun D hD d hd =>
          hdV d (List.mem_filter.mpr ⟨hD (List.mem_filter.mp hd).1, (List.mem_filter.mp hd).2⟩)
        refine hi.pkgFree y E0 _ _ h0 (Or.inl hl0') hst i (PkgNames.mapClean
          (by rw [hmE]; exact id) (by rw [hmE]; exact id)
          (fun hc => h.cleanDeps_back hi (D := E0.path) (by rw [← hpE]; exact hc)
            (hdom _ (hvd ▸ List.subset_append_left _ _)))
          (fun hc => h.cleanDeps_back hi (D := E0.path ++ E0.held) (by rw [← hpE, ← hhE]; exact hc)
            (hdom _ (hvd ▸ List.Subset.refl _)))
          (fun hc => h.cleanDeps_back hi (D := E0.held) (by rw [← hhE]; exact hc)
            (hdom _ (hvd ▸ List.subset_append_right _ _))) hnm)
      · -- an owner: what its tree stores, through what it holds
        have hos1 : E1'.clean.mode.ownSlot = true := by rw [clean_mode, hmE]; exact hos
        obtain ⟨hc, o', l', hv⟩ := hnm.own hos1
        have hint : E0.ty ≠ .int := by
          obtain ⟨sl, _, _, _, hown, _⟩ := hi.slotS y E0 h0 (Mode.ne_dyn_of_ownSlot hos)
          intro e; have := (hown hos).1; rw [e] at this; cases this
        have hal0 : Alive E0 := by
          rcases hal with hl | ⟨hd, _⟩
          · exact Or.inl (hlE (by rwa [clean_live] at hl))
          · exact Or.inr ⟨by rw [← hdb0]; simpa using hd, hos⟩
        have hheld : ∀ d ∈ memDeps E0.held, d ∈ E1'.clean.held := by
          intro d hd
          obtain ⟨hd', hnm'⟩ := List.mem_filter.mp hd
          have hk : d.kind.isName = false := by simpa using hnm'
          by_cases hl : E1'.live = true
          · rw [clean_id (Or.inl (by rw [htE]; exact hint)) hl, hhE]; exact hd'
          · have hd1 : E1'.dbind = true := by
              rcases hal with h' | ⟨h', _⟩
              · rw [clean_live] at h'; exact absurd h' hl
              · simpa using h'
            exact (Entry.clean_vdeps_mem hd1 (by rw [hmE]; exact hos) (Or.inl (by rw [htE]; exact hint)) hk).mpr
              (by rw [hhE]; exact hd')
        have hdom : ∀ d ∈ memDeps E0.held, (Γ d.root).isSome := by
          intro d hd
          have hdv : d ∈ E0.vdeps := by simp [Entry.vdeps, hos]; exact (List.mem_filter.mp hd).1
          rcases hal0 with hl | ⟨hdb, _⟩
          · obtain ⟨Er, hEr, _⟩ := hi.wf y E0 h0 hl (Or.inl hint) d.root (List.mem_map_of_mem hdv)
            rw [hEr]; rfl
          · obtain ⟨Er, hEr, _⟩ := hi.wf.dtor y E0 h0 hdb hos (Or.inl hint) d hdv
              (by simpa using (List.mem_filter.mp hd).2)
            rw [hEr]; rfl
        exact hi.pkgFree y E0 o v h0 hal0 hst i (Or.inr (Or.inr (Or.inr
          ⟨hos, h.cleanDeps_back hi (hc.subMem hheld) hdom, o', l', hv⟩)))


/-- The invariant of memory, in the context the call sets up. -/
theorem minv (h : CallH P Γ F x fn args m.nv) (hton : fn.thruOn = []) (hi : MInv m Γ) {m1 : Mem}
    (hb : BindParams m fn.params args m.nv 0 m1) :
    MInv (callMem m m1 fn x) ((callS Γ F fn args m.nv x).canon (sigCtx fn)) := by
  rw [← sigCtxT_nil hton]; exact h.minvT hi hb

end CallH

end A2

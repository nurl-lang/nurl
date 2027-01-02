module

public import A2.MoveKeep

@[expose] public section

/-! # AGORA-1179: a literal keeps a view of its moved owner as its own

`letv x (pair y z)` where `z` is a borrowed slice of `y`'s own tree: the
literal owns `y`'s tree as a field, and `z`'s view, copied into the other
field, views the literal's own tree. `x` records it as `⟨x, own⟩`
(`Entry.selfAt`): where a `Kind.own` dependency lands, strictly inside the
root's own tree (`Lands`), valid while `x`'s tree is unchanged (every change
of `x` ends it, `Eff.kills_own`), and never across a move of `x` (a move asks
`OwnFree`). It makes no edge of reach (`Reaches.dir`), so no binding reaches
itself through it.

The step is the move of `y` into `x` (`RhsT.keepVar`, `MInv.add`), then the
moved tree wrapped into the pair with the view beside it (`MInv.wrapSelf`),
then every view of `y` re-rooted at `x` (`MInv.moveKeep`). -/

namespace A2

/-- AGORA-1179: an owner's entry, of the type `τ`, that records a view of
    its own tree. -/
def Entry.selfAt (x : Var) (τ : Ty) (b : Bool) (E : Entry) : Entry :=
  { E with ty := τ, held := E.held ++ [⟨x, .own⟩], heldFresh := b }

@[simp] theorem Entry.selfAt_mode (x : Var) (τ : Ty) (b : Bool) (E : Entry) : (E.selfAt x τ b).mode = E.mode := rfl
@[simp] theorem Entry.selfAt_live (x : Var) (τ : Ty) (b : Bool) (E : Entry) : (E.selfAt x τ b).live = E.live := rfl
@[simp] theorem Entry.selfAt_path (x : Var) (τ : Ty) (b : Bool) (E : Entry) : (E.selfAt x τ b).path = E.path := rfl
@[simp] theorem Entry.selfAt_ty (x : Var) (τ : Ty) (b : Bool) (E : Entry) : (E.selfAt x τ b).ty = τ := rfl
@[simp] theorem Entry.selfAt_held (x : Var) (τ : Ty) (b : Bool) (E : Entry) :
    (E.selfAt x τ b).held = E.held ++ [⟨x, .own⟩] := rfl
@[simp] theorem Entry.selfAt_dbind (x : Var) (τ : Ty) (b : Bool) (E : Entry) : (E.selfAt x τ b).dbind = E.dbind := rfl
@[simp] theorem Entry.selfAt_dtor (x : Var) (τ : Ty) (b : Bool) (E : Entry) : (E.selfAt x τ b).dtor = E.dtor := rfl
@[simp] theorem Entry.selfAt_fresh (x : Var) (τ : Ty) (b : Bool) (E : Entry) : (E.selfAt x τ b).fresh = E.fresh := rfl

theorem Entry.selfAt_vdeps (x : Var) (τ : Ty) (b : Bool) (E : Entry) :
    (E.selfAt x τ b).vdeps = E.vdeps ++ [⟨x, .own⟩] := by
  unfold Entry.vdeps Entry.selfAt; simp only [List.append_assoc]

/-- ... which it does not hold free of (`OwnFree` fails). -/
theorem Entry.selfAt_not_ownFree (x : Var) (τ : Ty) (b : Bool) (E : Entry) : ¬ OwnFree x (E.selfAt x τ b) :=
  fun h => h ⟨x, .own⟩ (by simp) rfl rfl

/-- `letks`'s literal: `keepE` holding the view of its own tree. -/
theorem keepE_own (Ey : Entry) (t : Ty) (x : Var) (b : Bool) :
    keepEB Ey t [⟨x, .own⟩] b = (keepE Ey t []).selfAt x t b := by
  simp [keepE, keepEB, Entry.selfAt]

/-- ... and its context: `keepCtx`'s, `x`'s entry holding it. -/
theorem selfCtx_eq (y x : Var) (Γ : Ctx) (Ey : Entry) (t : Ty) :
    selfCtx y x Γ Ey t = setE (keepCtx [y] x Γ Ey t []) x ((keepE Ey t []).selfAt x t (!Ey.ty.holdsView)) := by
  simp only [selfCtx, keepCtxB, keepCtx, keepE_own, setE_setE_same]

section
variable {Γ : Ctx} {x : Var} {E : Entry} {τ : Ty} {bf : Bool}

theorem selfAt_get (hx : Γ x = some E) {v : Var} {E' : Entry} (h : setE Γ x (E.selfAt x τ bf) v = some E') :
    (v = x ∧ E' = E.selfAt x τ bf) ∨ (v ≠ x ∧ Γ v = some E') := by
  by_cases hv : v = x
  · subst hv; simp [setE] at h; exact Or.inl ⟨rfl, h.symm⟩
  · simp [setE, upd_ne _ _ hv] at h; exact Or.inr ⟨hv, h⟩

/-- **The view of its own tree makes no reach**: what reaches what in the
    context with it recorded, reached it before. -/
theorem Reaches.of_selfAt (hx : Γ x = some E) {a b : Var}
    (h : Reaches (setE Γ x (E.selfAt x τ bf)) a b) : Reaches Γ a b := by
  induction h with
  | @dir v E' d hv hd hnm ho =>
    rcases selfAt_get hx hv with ⟨rfl, rfl⟩ | ⟨_, hv'⟩
    · rw [Entry.selfAt_vdeps] at hd
      rcases List.mem_append.mp hd with hd | hd
      · exact .dir hx hd hnm ho
      · rw [List.mem_singleton] at hd; subst hd; exact absurd rfl (ho rfl)
    · exact .dir hv' hd hnm ho
  | @thru v p r Ep _ hp hm hl _ ih1 ih2 =>
    rcases selfAt_get hx hp with ⟨rfl, rfl⟩ | ⟨_, hp'⟩
    · exact .thru ih1 hx hm hl ih2
    · exact .thru ih1 hp' hm hl ih2

theorem NoSelf.selfAt (h : NoSelf Γ) (hx : Γ x = some E) (hEt : E.ty ≠ .int) :
    NoSelf (A2.setE Γ x (E.selfAt x τ bf)) := by
  intro v E' hv hl hn hr
  have hr' := Reaches.of_selfAt hx hr
  rcases selfAt_get hx hv with ⟨rfl, rfl⟩ | ⟨_, hv'⟩
  · exact h _ E hx hl (Or.inl hEt) hr'
  · exact h v E' hv' hl hn hr'

theorem NoSelfDep.selfAt (h : NoSelfDep Γ) (hx : Γ x = some E) (hEt : E.ty ≠ .int) :
    NoSelfDep (A2.setE Γ x (E.selfAt x τ bf)) := by
  intro v E' hv hl hn d hd hnm ho
  rcases selfAt_get hx hv with ⟨rfl, rfl⟩ | ⟨_, hv'⟩
  · rw [Entry.selfAt_vdeps] at hd
    rcases List.mem_append.mp hd with hd | hd
    · exact h _ E hx hl (Or.inl hEt) d hd hnm ho
    · rw [List.mem_singleton] at hd; subst hd; exact absurd rfl ho
  · exact h v E' hv' hl hn d hd hnm ho

theorem CtxWF.selfAt (h : CtxWF Γ) (hx : Γ x = some E) (hm : E.mode = .own) (hEt : E.ty ≠ .int)
    (hdb : E.dbind = false) : CtxWF (A2.setE Γ x (E.selfAt x τ bf)) := by
  have hget : ∀ r Er, Γ r = some Er → Er.mode.isRoot = true →
      ∃ Er', setE Γ x (E.selfAt x τ bf) r = some Er' ∧ Er'.mode.isRoot = true := by
    intro r Er hr hro
    by_cases hrx : r = x
    · subst hrx; rw [hx] at hr; cases hr; exact ⟨E.selfAt r τ bf, by simp [setE], by simpa using hro⟩
    · exact ⟨Er, by simp [setE, upd_ne _ _ hrx, hr], hro⟩
  have hxr : ∃ Er', setE Γ x (E.selfAt x τ bf) x = some Er' ∧ Er'.mode.isRoot = true :=
    ⟨E.selfAt x τ bf, by simp [setE], by simp [hm, Mode.isRoot]⟩
  refine ⟨fun v E' hv hl hn r hr => ?_, fun v E' hv hdb' hos hn d hd hnm => ?_,
    fun v E' hv hdt => ?_, fun v E' hv hdb' => ?_⟩
  · rcases selfAt_get hx hv with ⟨rfl, rfl⟩ | ⟨_, hv'⟩
    · rw [Entry.selfAt_vdeps] at hr
      obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
      rcases List.mem_append.mp hd with hd | hd
      · obtain ⟨Er, h1, h2⟩ := h.live _ E hx hl (Or.inl hEt) d.root (List.mem_map_of_mem hd)
        exact hget _ Er h1 h2
      · rw [List.mem_singleton] at hd; subst hd; exact hxr
    · obtain ⟨Er, h1, h2⟩ := h.live v E' hv' hl hn r hr
      exact hget r Er h1 h2
  · rcases selfAt_get hx hv with ⟨rfl, rfl⟩ | ⟨_, hv'⟩
    · simp [hdb] at hdb'
    · obtain ⟨Er, h1, h2⟩ := h.dtor v E' hv' hdb' hos hn d hd hnm
      exact hget _ Er h1 h2
  · rcases selfAt_get hx hv with ⟨rfl, rfl⟩ | ⟨_, hv'⟩
    · have := h.arm _ E hx hdt; rw [hdb] at this; cases this
    · exact h.arm v E' hv' hdt
  · rcases selfAt_get hx hv with ⟨rfl, rfl⟩ | ⟨_, hv'⟩
    · simp [hdb] at hdb'
    · exact h.view v E' hv' hdb'

/-- What names `x` by name would read an entry that holds nothing; `x`'s
    holds the view of its own tree, so nothing may name it. -/
theorem DepsNamed.selfAt (h : DepsNamed Γ D)
    (hnx : ∀ d ∈ D, d.kind.isName = true → d.root ≠ x) : DepsNamed (A2.setE Γ x (E.selfAt x τ bf)) D := by
  intro d hd b t hk
  obtain ⟨Er, h1, h2⟩ := h d hd b t hk
  have hrx : d.root ≠ x := hnx d hd (by rw [hk]; rfl)
  exact ⟨Er, by simp [setE, upd_ne _ _ hrx, h1], h2⟩

theorem NameWF.selfAt (h : NameWF Γ) (hx : Γ x = some E) (hEt : E.ty ≠ .int)
    (hnx : ∀ v E', Γ v = some E' → E'.live = true → (E'.ty ≠ .int ∨ E'.mode = .rootb) →
      ∀ d ∈ E'.vdeps, d.kind.isName = true → d.root ≠ x) :
    NameWF (A2.setE Γ x (E.selfAt x τ bf)) := by
  intro v E' hv hl hn
  rcases selfAt_get hx hv with ⟨rfl, rfl⟩ | ⟨_, hv'⟩
  · unfold NameOK; rw [Entry.selfAt_vdeps]
    intro d hd b t hk
    rcases List.mem_append.mp hd with hd | hd
    · exact (h _ E hx hl (Or.inl hEt)).selfAt (hnx _ E hx hl (Or.inl hEt)) d hd b t hk
    · rw [List.mem_singleton] at hd; subst hd; cases hk
  · exact (h v E' hv' hl hn).selfAt (hnx v E' hv' hl hn)

theorem FreshOK.selfAt (h : FreshOK Γ) (hx : Γ x = some E) (hm : E.mode = .own) :
    FreshOK (A2.setE Γ x (E.selfAt x τ bf)) := by
  intro v E' hv hl hne hbor hf
  rcases selfAt_get hx hv with ⟨rfl, rfl⟩ | ⟨hvx, hv'⟩
  · simp [hm] at hbor
  · obtain ⟨h1, h2⟩ := h v E' hv' hl hne hbor hf
    refine ⟨h1, fun d hd => ⟨(h2 d hd).1, ?_⟩⟩
    obtain ⟨Er, hEr, hfr⟩ := (h2 d hd).2
    by_cases hrx : d.root = x
    · rw [hrx] at hEr ⊢; rw [hx] at hEr; cases hEr; exact ⟨E.selfAt x τ bf, by simp [A2.setE], hfr⟩
    · exact ⟨Er, by simp [A2.setE, upd_ne _ _ hrx, hEr], hfr⟩

end

/-! ### The moved tree wrapped into the literal, the view beside it -/

/-- AGORA-1179: the literal's value: the moved tree `T` and the copied view
    `w`, where `Rhs.kpair sw` places them. -/
def Val.kpair (sw : Bool) (T w : Val) : Val := .pair (cond sw w T) (cond sw T w)

section
variable {sw : Bool} {T : Val} {d o l : Nat}

theorem Sub.kpair_inv {n : Val} (h : Sub n (Val.kpair sw T (.view d o l))) :
    n = Val.kpair sw T (.view d o l) ∨ n = .view d o l ∨ Sub n T := by
  have hv : ∀ n, Sub n (.view d o l) → n = .view d o l := fun n h => by cases h; rfl
  cases sw <;> simp only [Val.kpair, Bool.cond_false, Bool.cond_true] at h ⊢ <;> cases h with
  | refl => exact Or.inl rfl
  | fst h => first | exact Or.inr (Or.inr h) | exact Or.inr (Or.inl (hv _ h))
  | snd h => first | exact Or.inr (Or.inr h) | exact Or.inr (Or.inl (hv _ h))

theorem Sub.kpair_of {n : Val} (h : Sub n T) : Sub n (Val.kpair sw T (.view d o l)) := by
  cases sw
  · exact .fst h
  · exact .snd h

theorem Top.kpair_of {n : Val} (h : Top n T) : Top n (Val.kpair sw T (.view d o l)) := by
  cases sw
  · exact .fst h
  · exact .snd h

theorem Child.kpair : Child T (Val.kpair sw T (.view d o l)) := by
  cases sw
  · exact .fst
  · exact .snd

@[simp] theorem Val.kpair_ids : (Val.kpair sw T (.view d o l)).ids = T.ids := by
  cases sw <;> simp [Val.kpair, Val.ids]

@[simp] theorem Val.kpair_names : (Val.kpair sw T (.view d o l)).names = T.names := by
  cases sw <;> simp [Val.kpair, Val.names]

theorem ViewIn.kpair_inv {τ u s : Ty} {v : Val}
    (h : ViewIn (Ty.kprod sw τ (.slice u)) (Val.kpair sw T (.view d o l)) s v) :
    ViewIn τ T s v ∨ (s = u ∧ v = .view d o l) := by
  have hv : ∀ s v, ViewIn (.slice u) (.view d o l) s v → s = u ∧ v = .view d o l :=
    fun s v h => by cases h; exact ⟨rfl, rfl⟩
  cases sw <;> simp only [Ty.kprod, Val.kpair, Bool.cond_false, Bool.cond_true] at h <;> cases h with
  | fst h => first | exact Or.inl h | exact Or.inr (hv _ _ h)
  | snd h => first | exact Or.inl h | exact Or.inr (hv _ _ h)

theorem ArcIn.kpair_inv {τ u u' : Ty} {k : Nat} {p : Option Val}
    (h : ArcIn (Ty.kprod sw τ (.slice u)) (Val.kpair sw T (.view d o l)) u' k p) : ArcIn τ T u' k p := by
  cases sw <;> simp only [Ty.kprod, Val.kpair, Bool.cond_false, Bool.cond_true] at h <;> cases h with
  | fst h => first | exact h | cases h
  | snd h => first | exact h | cases h

theorem WFv.kpair {τ u : Ty} (h : WFv τ T) : WFv (Ty.kprod sw τ (.slice u)) (Val.kpair sw T (.view d o l)) := by
  cases sw
  · exact .pair h .view
  · exact .pair .view h

end

section
variable {m : Mem} {x : Var} {T T' : Val}

/-- **What a root reaches it still reaches** when `x`'s tree is put inside
    a larger one, each of its top nodes a top node of the new. -/
theorem RootNode.wrap (hT : m.st x = some ⟨true, some T⟩) (htop : ∀ n, Top n T → Top n T') (r : Var) :
    ∀ n, RootNode m r n → RootNode (m.set x ⟨true, some T'⟩) r n := by
  have hsub : ∀ n, Sub n T → Sub n T' := fun n h => h.trans (htop _ (.refl _)).sub
  have howned : ∀ y t n, m.st y = some ⟨true, some t⟩ → Sub n t →
      ∃ y' t', (m.set x ⟨true, some T'⟩).st y' = some ⟨true, some t'⟩ ∧ Sub n t' := by
    intro y t n hy hs
    by_cases hyx : y = x
    · subst hyx; rw [hT] at hy; cases hy; exact ⟨y, T', by simp, hsub n hs⟩
    · exact ⟨y, t, by simp [upd_ne _ _ hyx, hy], hs⟩
  intro n hn
  · by_cases hrx : r = x
    · subst hrx
      rcases hn with ⟨T0, hT0, ht0⟩ | ⟨v, c, hv, _⟩ | ⟨v, d, o, l, hv, _⟩ | ⟨v, k, q, hv, _⟩ | ⟨v, k, hv, _⟩
      · rw [hT] at hT0; cases hT0; exact .inl ⟨T', by simp, htop _ ht0⟩
      all_goals (rw [hT] at hv; cases hv)
    · have hst : (m.set x ⟨true, some T'⟩).st r = m.st r := by simp [upd_ne _ _ hrx]
      rcases hn with ⟨T0, hT0, ht0⟩ | ⟨v, c, hv, ht, hna⟩ | ⟨v, d, o, l, hv, ht, hda⟩ | ⟨v, k, q, hv, ht, hn⟩ |
          ⟨v, k, hv, ht, hn⟩
      · exact .inl ⟨T0, by rw [hst]; exact hT0, ht0⟩
      · refine .inr (.inl ⟨v, c, by rw [hst]; exact hv, ht, ?_⟩)
        rcases hna with ⟨y, t, hy, hs, he⟩ | ⟨k, bl, hk, hs, he⟩
        · obtain ⟨y', t', hy', hs'⟩ := howned y t _ hy hs; exact .inl ⟨y', t', hy', hs', he⟩
        · exact .inr ⟨k, bl, hk, hs, he⟩
      · refine .inr (.inr (.inl ⟨v, d, o, l, by rw [hst]; exact hv, ht, ?_⟩))
        rcases hda with ⟨y, t, hy, hs, he⟩ | ⟨k, bl, hk, hs, he⟩
        · obtain ⟨y', t', hy', hs'⟩ := howned y t _ hy hs; exact .inl ⟨y', t', hy', hs', he⟩
        · exact .inr ⟨k, bl, hk, hs, he⟩
      · exact .inr (.inr (.inr (.inl ⟨v, k, q, by rw [hst]; exact hv, ht, hn⟩)))
      · exact .inr (.inr (.inr (.inr ⟨v, k, by rw [hst]; exact hv, ht, hn⟩)))

/-- ... and every other root keeps its tree (AGORA-2256: `x`'s own tree is a
    field of the new one, so a field of it is at another path). -/
theorem RootKeep.wrap (hT : m.st x = some ⟨true, some T⟩) (htop : ∀ n, Top n T → Top n T') {r : Var}
    (hrx : r ≠ x) : RootKeep m (m.set x ⟨true, some T'⟩) r :=
  ⟨RootNode.wrap hT htop r, fun o ho => by simp [upd_ne _ _ hrx, ho]⟩

end

/-- **The moved tree wrapped into the literal**: `x`'s owned tree `T`
    becomes a field of the pair, beside a view `(d, o, l)` of memory inside
    `T` (or of a static literal's text), and `x`'s entry records the view of
    its own tree (`Entry.selfAt`). Every other binding reaches what it did;
    `x`'s tree holds the same addresses, packages and shares. -/
theorem MInv.wrapSelf {m : Mem} {Γ : Ctx} {x : Var} {E : Entry} {T : Val} {u : Ty} {d o l : Nat}
    {sw bf : Bool}
    (hi : MInv m Γ) (hx : Γ x = some E) (hm : E.mode = .own) (hl : E.live = true) (hdb : E.dbind = false)
    (hT : m.st x = some ⟨true, some T⟩) (hu : (Ty.slice u).ok = true) (huv : u.holdsView = false)
    (hv : (∃ c es, Sub (.node u c d es) T ∧ o + l ≤ es.length ∧ WFv (.vec u) (.node u c d es)) ∨
      SViewAt m d o l u ∨
      -- AGORA-1180: or of memory in a payload `T` reaches through its shares
      (∃ c es, InPayOf m x (.node u c d es) ∧ o + l ≤ es.length ∧ WFv (.vec u) (.node u c d es)))
    (hpf : PkgFreeId m d)
    (hnx : ∀ v E', Γ v = some E' → E'.live = true → (E'.ty ≠ .int ∨ E'.mode = .rootb) →
      ∀ dp ∈ E'.vdeps, dp.root ≠ x) (hdx : DbindSafe Γ x) :
    MInv (m.set x ⟨true, some (Val.kpair sw T (.view d o l))⟩)
      (A2.setE Γ x (E.selfAt x (Ty.kprod sw E.ty (.slice u)) bf)) := by
  have hrk : ∀ r, r ≠ x → RootKeep m (m.set x ⟨true, some (Val.kpair sw T (.view d o l))⟩) r := fun r => RootKeep.wrap hT (fun n h => Top.kpair_of h)
  have hbl : BlkLe m.blk (m.set x ⟨true, some (Val.kpair sw T (.view d o l))⟩).blk := BlkLe.of_le fun _ _ h => h
  have hvk : ∀ dep : Dep, dep.root ≠ x → VKeep m (m.set x ⟨true, some (Val.kpair sw T (.view d o l))⟩) dep := fun dep h => (hrk dep.root h).vkeep hbl
  have hhk : ∀ dep : Dep, dep.root ≠ x → VKeep m (m.set x ⟨true, some (Val.kpair sw T (.view d o l))⟩) dep ∧ HKeep m (m.set x ⟨true, some (Val.kpair sw T (.view d o l))⟩) dep := fun dep h => ⟨hvk dep h, (hrk dep.root h).hkeep⟩
  have hst : ∀ v, v ≠ x → (m.set x ⟨true, some (Val.kpair sw T (.view d o l))⟩).st v = m.st v := fun v hv => by simp [upd_ne _ _ hv]
  have hΓ'x : (A2.setE Γ x (E.selfAt x (Ty.kprod sw E.ty (.slice u)) bf)) x = some (E.selfAt x (Ty.kprod sw E.ty (.slice u)) bf) := by simp [A2.setE]
  have hΓ'v : ∀ v, v ≠ x → (A2.setE Γ x (E.selfAt x (Ty.kprod sw E.ty (.slice u)) bf)) v = Γ v := fun v hv => by simp [A2.setE, upd_ne _ _ hv]
  obtain ⟨sl, hsl, hok, hso⟩ := hi.slotS x E hx (hi.noDyn x E hx)
  rw [hT] at hsl; cases hsl
  have hos : E.mode.ownSlot = true := by rw [hm]; rfl
  obtain ⟨hown, hwf, hvs⟩ := hso.2.1 hos
  have hEt : E.ty ≠ .int := fun h => by rw [h] at hown; cases hown
  have hpk : ∀ fs te ms ev cs, Sub (.pkg fs te ms ev cs) (Val.kpair sw T (.view d o l)) → Sub (.pkg fs te ms ev cs) T := by
    intro fs te ms ev cs h
    rcases Sub.kpair_inv h with h | h | h
    · cases sw <;> simp [Val.kpair] at h
    · cases h
    · exact h
  have hfree : ∀ i, PkgFreeId m i → PkgFreeId (m.set x ⟨true, some (Val.kpair sw T (.view d o l))⟩) i := fun i h =>
    PkgFreeId.frame (fun o ho => hst o ho)
      (fun U hU fs te ms ev cs hs => by
        simp at hU; subst hU; exact ⟨T, hT, hpk fs te ms ev cs hs⟩) h
  have hcle : CleanLe (A2.setE Γ x (E.selfAt x (Ty.kprod sw E.ty (.slice u)) bf)) Γ := CleanLe.of_entries fun v E' hv => by
    by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv
      exact ⟨E, hx, rfl, fun h => by rw [hm] at h; cases h⟩
    · rw [hΓ'v v hvx] at hv; exact ⟨E', hv, rfl, fun _ => ⟨rfl, rfl⟩⟩
  have hsubT : ∀ n, Sub n (Val.kpair sw T (.view d o l)) → (∃ t c d' es, n = .node t c d' es) → Sub n T := by
    intro n h ⟨t, c, d', es, hn⟩
    rcases Sub.kpair_inv h with h | h | h
    · subst hn; cases sw <;> simp [Val.kpair] at h
    · subst hn; cases h
    · exact h
  refine
    { dom := fun v => ?_
      slot := fun v E' hv => ?_
      heap := ?_
      nvSt := fun v hv => ?_
      noInout := fun v E' b hv => ?_
      noRegion := fun v E' hv => ?_
      noDyn := fun v E' hv => ?_
      wf := hi.wf.selfAt hx hm hEt hdb
      noSelf := hi.noSelf.selfAt hx hEt
      rootbLive := fun p E' hp hmp => ?_
      rootbLt := fun p E' hp hmp => ?_
      names := hi.names.selfAt hx hEt (fun v E' h1 h2 h3 dp h4 _ => hnx v E' h1 h2 h3 dp h4)
      fresh := hi.fresh.selfAt hx hm
      held := fun v E' sl T0 hv hl' hsl hT0 => ?_
      pkgs := fun v sl T0 hsl hT0 => ?_
      noPkg := fun v E' sl T0 hv hsl hT0 hfn => ?_
      armed := fun v E' sl hv hsl => ?_
      shares := fun v E' sl T0 hv hsl hso' hT0 => ?_
      blocks := fun k bl hk => ?_
      pkgFree := fun v Ev o' vv hv hal hs i hn => ?_
      selfOwn := fun v E' T0 hv hT0 ho => ?_ }
  · by_cases hvx : v = x
    · subst v; rw [hΓ'x]; simp 
    · rw [hΓ'v v hvx, hst v hvx]; exact hi.dom v
  · by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv
      refine ⟨⟨true, some (Val.kpair sw T (.view d o l))⟩, by simp , ?_, ?_⟩
      · have hEf : E.ty.sliceFlat = true := Ty.sliceFlat_of_owning hown
        have hsf : (Ty.slice u).sliceFlat = true := by simp [huv]
        simp only [Entry.selfAt_ty]
        cases sw
        · exact Ty.ok_prod_mk hok hu hEf hsf
        · exact Ty.ok_prod_mk hu hok hsf hEf
      refine ⟨by simp [hm, Mode.ownSlot], fun _ => ⟨by cases sw <;> rfl, fun T0 h => ?_, fun _ => ?_⟩,
        fun h => by simp at h⟩
      · cases h; exact (hwf T rfl).kpair
      · refine ⟨(Val.kpair sw T (.view d o l)), rfl, fun s w hin => ?_⟩
        rcases ViewIn.kpair_inv hin with hin | ⟨rfl, rfl⟩
        · obtain ⟨T0, hT0, hvs0⟩ := hvs hl; cases hT0
          obtain ⟨d', o', l', rfl, hok'⟩ := ((hvs0.keep (fun h hh => hvk h (hnx x E hx hl (Or.inl hEt) h (by simp [Entry.vdeps, hos, hh]))) hbl).mono
            (List.subset_append_left _ _)) s w hin
          exact ⟨d', o', l', rfl, hok'⟩
        · refine ⟨d, o, l, rfl, ?_⟩
          rcases hv with ⟨c, es, hsn, hle, hw⟩ | hsv | ⟨c, es, hin, hle, hw⟩
          · refine .inl ⟨⟨x, .own⟩, by simp, c, es, by simp, ?_, hle, hw⟩
            refine .inl ⟨(Val.kpair sw T (.view d o l)), .inl ⟨(Val.kpair sw T (.view d o l)), by simp , .refl _⟩, ?_⟩
            exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, T, Child.kpair, hsn⟩))))
          · exact .inr (hsv.of_blk rfl)
          · -- AGORA-1180: in a payload `x`'s tree still reaches through its shares
            refine .inl ⟨⟨x, .own⟩, by simp, c, es, by simp, .inr ⟨rfl, RootMem.own (o := some (Val.kpair sw T (.view d o l))) (by simp), ?_⟩, hle, hw⟩
            exact hin.mono (fun _ hsr => hsr.mono (fun _ _ h0 hs => .node (RootNode.wrap hT (fun n h => Top.kpair_of h) x _ h0) hs) hbl) hbl
    · rw [hΓ'v v hvx] at hv
      obtain ⟨sl, hsl, hok', hso'⟩ := hi.slot v E' hv
      refine ⟨sl, by rw [hst v hvx]; exact hsl, hok', hso'.1, fun ho => ?_, fun ho hl' => ?_⟩
      · obtain ⟨h1, h2, h3⟩ := hso'.2.1 ho
        exact ⟨h1, h2, fun hl' => by
          obtain ⟨T0, hT0, hv0⟩ := h3 hl'; exact ⟨T0, hT0, hv0.keep (fun h hh => hvk h (hnx v E' hv hl' (Or.inl (fun h => by rw [h] at h1; cases h1)) h (by simp [Entry.vdeps, hh]))) hbl⟩⟩
      · obtain ⟨w, hw, hvw⟩ := hso'.2.2 ho hl'
        by_cases hint : E'.ty = .int ∧ E'.mode ≠ .rootb
        · obtain ⟨k, rfl⟩ := valOK_int.mp (hint.1 ▸ hvw)
          exact ⟨_, hw, by rw [hint.1]; exact .int⟩
        have hn' : E'.ty ≠ .int ∨ E'.mode = .rootb := by
          by_cases h1 : E'.ty = .int
          · exact Or.inr (Classical.byContradiction fun h2 => hint ⟨h1, h2⟩)
          · exact Or.inl h1
        have hom : E'.mode.ownSlot = false := by rw [← hso'.1 (hi.noDyn v E' hv)]; exact ho
        exact ⟨w, hw, hvw.keep
          (fun dep hd => hhk dep (hnx v E' hv hl' hn' dep (by simp [Entry.vdeps, hom, hd])))
          (fun dep hd => hhk dep (hnx v E' hv hl' hn' dep (by simp [Entry.vdeps, hom, hd])))⟩
  · refine ⟨fun r t ht => ?_, fun r r' t t' hne ht ht' => ?_, fun r t ht => ?_, ?_, by simpa using hi.heap.views⟩
    · by_cases hrx : r = x
      · subst r; unfold OwnedAt at ht; simp at ht; subst ht
        rw [Val.kpair_ids]; exact hi.heap.nodup _ T hT
      · exact hi.heap.nodup r t (by unfold OwnedAt at ht ⊢; rw [← hst r hrx]; exact ht)
    · have hget : ∀ r t, OwnedAt (m.set x ⟨true, some (Val.kpair sw T (.view d o l))⟩) r t → ∃ t0, OwnedAt m r t0 ∧ t.ids = t0.ids := by
        intro r t ht
        by_cases hrx : r = x
        · subst r; unfold OwnedAt at ht; simp at ht; subst ht
          exact ⟨T, hT, Val.kpair_ids⟩
        · exact ⟨t, by unfold OwnedAt at ht ⊢; rw [← hst r hrx]; exact ht, rfl⟩
      obtain ⟨t0, h0, he0⟩ := hget r t ht
      obtain ⟨t1, h1, he1⟩ := hget r' t' ht'
      intro i hi'; rw [he1]; rw [he0] at hi'
      exact hi.heap.disj r r' t0 t1 hne h0 h1 i hi'
    · by_cases hrx : r = x
      · subst r; unfold OwnedAt at ht; simp at ht; subst ht
        rw [Val.kpair_ids]; simpa using hi.heap.alloc _ T hT
      · simpa using hi.heap.alloc r t (by unfold OwnedAt at ht ⊢; rw [← hst r hrx]; exact ht)
    · refine BlkOwn.frame hi.heap.blk rfl (by simp ) (fun _ _ => by simp ) fun r t ht i hit => ?_
      by_cases hrx : r = x
      · subst r; unfold OwnedAt at ht; simp at ht; subst ht
        rw [Val.kpair_ids] at hit; exact hi.heap.notPay hT hit
      · exact hi.heap.notPay (by unfold OwnedAt at ht ⊢; rw [← hst r hrx]; exact ht) hit
  · by_cases hvx : v = x
    · subst v; simpa using hi.nvSt x (by rw [hT]; rfl)
    · rw [hst v hvx] at hv; simpa using hi.nvSt v hv
  · by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv; simp [hm]
    · rw [hΓ'v v hvx] at hv; exact hi.noInout v E' b hv
  · by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv; simp [hm]
    · rw [hΓ'v v hvx] at hv; exact hi.noRegion v E' hv
  · by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv; simp [hm]
    · rw [hΓ'v v hvx] at hv; exact hi.noDyn v E' hv
  · by_cases hpx : p = x
    · subst p; rw [hΓ'x] at hp; cases hp; simp [hm] at hmp
    · rw [hΓ'v p hpx] at hp; exact hi.rootbLive p E' hp hmp
  · by_cases hpx : p = x
    · subst p; rw [hΓ'x] at hp; cases hp; simp [hm] at hmp
    · rw [hΓ'v p hpx] at hp; exact hi.rootbLt p E' hp hmp
  · by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv; simp at hsl; subst hsl; cases hT0
      intro c hc; rw [Val.kpair_names] at hc
      exact List.subset_append_left _ _ ((hi.held x E _ T hx hl hT rfl) c hc)
    · rw [hΓ'v v hvx] at hv; rw [hst v hvx] at hsl; exact hi.held v E' sl T0 hv hl' hsl hT0
  · by_cases hvx : v = x
    · subst v; simp at hsl; subst hsl; cases hT0
      intro fs te ms e cs hs
      exact hi.pkgs x _ T hT rfl fs te ms e cs (hpk fs te ms e cs hs)
    · rw [hst v hvx] at hsl; exact hi.pkgs v sl T0 hsl hT0
  · by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv; simp at hsl; subst hsl; cases hT0
      intro fs te ms e cs hs
      have hfn' : E.ty.hasFn = false := by
        cases sw <;> simp [Ty.kprod, Ty.hasFn] at hfn <;> simp [hfn]
      exact hi.noPkg x E _ T hx hT rfl hfn' fs te ms e cs (hpk fs te ms e cs hs)
    · rw [hΓ'v v hvx] at hv; rw [hst v hvx] at hsl; exact hi.noPkg v E' sl T0 hv hsl hT0 hfn
  · by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv; intro h; simp [hdb] at h
    · rw [hΓ'v v hvx] at hv; rw [hst v hvx] at hsl
      exact (hi.armed v E' sl hv hsl).keep (fun _ h1 h2 dep hd => hvk dep (by
        have hE0 : E'.ty ≠ .int := fun h => by
          obtain ⟨_, _, _, hso'⟩ := hi.slot v E' hv
          have := (hso'.2.1 (by rw [hso'.1 (hi.noDyn v E' hv)]; exact h2)).1; rw [h] at this; cases this
        exact hdx v E' hv h1 h2 (Or.inl hE0) dep (List.mem_append_right _ (List.mem_filter.mp hd).1)
          (by simpa using (List.mem_filter.mp hd).2))) hbl
  · by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv; simp at hsl; subst hsl; cases hT0
      have h0 := hi.shares x E _ T hx hT rfl rfl
      intro u' k p ha
      exact h0 u' k p (ArcIn.kpair_inv ha)
    · rw [hΓ'v v hvx] at hv; rw [hst v hvx] at hsl
      exact hi.shares v E' sl T0 hv hsl hso' hT0
  · exact hi.blocks k bl hk
  · have hn0 := hn.mono hcle
    by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv; simp at hs; obtain ⟨rfl, rfl⟩ := hs
      rcases hn0 with ⟨hm0, _⟩ | ⟨hm0, _⟩ | ⟨hm0, _⟩ | ⟨_, hc, o1, l1, hsv⟩
      all_goals try (simp [hm] at hm0)
      rcases Sub.kpair_inv hsv with h | h | h
      · cases sw <;> simp [Val.kpair] at h
      · cases h; exact hfree _ hpf
      · refine hfree i (hi.pkgFree x E true T hx (Or.inl hl) hT i (Or.inr (Or.inr (Or.inr ⟨hos, ?_, o1, l1, h⟩))))
        exact hc.sub (List.subset_append_left _ _)
    · rw [hΓ'v v hvx] at hv; rw [hst v hvx] at hs
      refine hfree i (hi.pkgFree v Ev o' vv hv hal hs i ?_)
      rcases hn0 with h1 | h2 | ⟨hm0, hc, c, r, T0, t, d', es, hb, hT0, hsn, hvn⟩ | h4
      · exact Or.inl h1
      · exact Or.inr (Or.inl h2)
      · refine Or.inr (Or.inr (Or.inl ⟨hm0, hc, c, ?_⟩))
        by_cases hrx : r = x
        · subst r; simp at hT0; subst hT0
          exact ⟨x, T, t, d', es, hb, hT, hsubT _ hsn ⟨t, c, d', es, rfl⟩, hvn⟩
        · exact ⟨r, T0, t, d', es, hb, by rw [← hst r hrx]; exact hT0, hsn, hvn⟩
      · exact Or.inr (Or.inr (Or.inr h4))
  · by_cases hvx : v = x
    · subst v; rw [hΓ'x] at hv; cases hv
      rcases ho with ⟨_, hof⟩ | hdb'
      · exact absurd hof (Entry.selfAt_not_ownFree _ _ _ _)
      · simp [hdb] at hdb'
    · rw [hΓ'v v hvx] at hv; rw [hst v hvx] at hT0; exact hi.selfOwn v E' T0 hv hT0 ho


/-! ### The step of `letks` -/

/-- `letks`'s literal: the moved owner's `keepE`, retyped as the pair and
    holding the view of its own tree. Neither type arms it. -/
theorem keepE_self {Ey : Entry} (hdv : Ey.ty.dtorViews = false) (x : Var) (sw b : Bool) (u : Ty) :
    (keepE Ey Ey.ty []).selfAt x (Ty.kprod sw Ey.ty (.slice u)) b =
      keepEB Ey (Ty.kprod sw Ey.ty (.slice u)) [⟨x, .own⟩] b := by
  cases sw <;> simp [keepE, keepEB, Entry.selfAt, hdv]

/-- A live binding's dependencies are rooted at bindings of `Γ`. -/
theorem CtxWF.root_ne {Γ : Ctx} {x : Var} (h : CtxWF Γ) (hx : Γ x = none) {v : Var} {E : Entry}
    (hv : Γ v = some E) (hl : E.live = true) (hn : E.ty ≠ .int ∨ E.mode = .rootb) {d : Dep}
    (hd : d ∈ E.vdeps) : d.root ≠ x := fun he => by
  obtain ⟨Er, h1, _⟩ := h.live v E hv hl hn d.root (List.mem_map.mpr ⟨d, hd, rfl⟩)
  rw [he, hx] at h1; cases h1

/-! ### `letks`'s context -/

section
variable {Γ : Ctx} {F : List Var} {x y : Var} {Ey : Entry} {sw : Bool} {u : Ty}

theorem keepSelf_ty : (keepE Ey (Ty.kprod sw Ey.ty (.slice u)) []).ty ≠ .int := by cases sw <;> simp [keepE]

theorem CtxWF.keepSelf (h : CtxWF Γ) (hx : Γ x = none) (hH : KeepH Γ [y] Ey.held) :
    CtxWF (selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u))) := by
  rw [selfCtx_eq]
  exact (h.keep hx (by simpa using hH)).selfAt keepCtx_x rfl keepSelf_ty (by cases sw <;> simp [keepE])

theorem NoSelf.keepSelf (h : NoSelf Γ) (hwf : CtxWF Γ) (hx : Γ x = none) (hH : KeepH Γ [y] Ey.held) :
    NoSelf (selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u))) := by
  rw [selfCtx_eq]
  exact (h.keep hwf hx (by simpa using hH)).selfAt keepCtx_x keepSelf_ty

theorem NoSelfDep.keepSelf (h : NoSelfDep Γ) (hx : Γ x = none) (hH : KeepH Γ [y] Ey.held) :
    NoSelfDep (selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u))) := by
  rw [selfCtx_eq]
  exact (h.keep hx (by simpa using hH)).selfAt keepCtx_x keepSelf_ty

/-- A live binding's names are of bindings of `Γ`. -/
theorem NameWF.root_ne (h : NameWF Γ) (hx : Γ x = none) {v : Var} {E : Entry} (hv : Γ v = some E)
    (hl : E.live = true) (hn : E.ty ≠ .int ∨ E.mode = .rootb) {d : Dep} (hd : d ∈ E.vdeps)
    (hnm : d.kind.isName = true) : d.root ≠ x := fun he => by
  obtain ⟨r, k⟩ := d
  cases k <;> simp [Kind.isName] at hnm
  obtain ⟨Er, h1, _⟩ := h v E hv hl hn _ hd _ _ rfl
  simp only at he; rw [he, hx] at h1; cases h1

/-- No live binding of `letks`'s context names the literal (before its
    entry records the view of its own tree). -/
theorem keepSelf_unnamed (hnw : NameWF Γ) (hx : Γ x = none) (hy : Γ y = some Ey) (hys : MoveOK Γ F [y]) :
    ∀ v E', keepCtx [y] x Γ Ey (Ty.kprod sw Ey.ty (.slice u)) [] v = some E' → E'.live = true →
      (E'.ty ≠ .int ∨ E'.mode = .rootb) → ∀ dp ∈ E'.vdeps, dp.kind.isName = true → dp.root ≠ x := by
  obtain ⟨Ey', hy', hyl, _, hyo, _⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  have hyt : Ey.ty ≠ .int := fun h => by rw [h] at hyo; simp [Ty.owning] at hyo
  intro v E' hv hl hn dp hdp hnm
  rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, _, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
  · have : dp ∈ Ey.held := by simpa [Entry.vdeps, keepE, Mode.ownSlot] using hdp
    exact hnw.root_ne hx hy hyl (Or.inl hyt) (by simp [Entry.vdeps, this]) hnm
  · simp at hl
  · rw [Entry.moveAllL_vdeps] at hdp
    obtain ⟨d0, hd0, rfl⟩ := mem_rootToL.mp hdp
    have hn0 : d0.kind.isName = true := by
      unfold Dep.moveToL at hnm; split at hnm <;> simp_all
    rw [Dep.moveToL_name hn0]
    exact hnw.root_ne hx h0 (by simpa using hl) (by simpa using hn) hd0 hn0

theorem NameWF.keepSelf (h : NameWF Γ) (hx : Γ x = none) (hy : Γ y = some Ey)
    (hys : MoveOK Γ F [y]) (hH : KeepH Γ [y] Ey.held) :
    NameWF (selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u))) := by
  rw [selfCtx_eq]
  exact (h.keep hx hys.names (by simpa using hH)).selfAt keepCtx_x keepSelf_ty (keepSelf_unnamed h hx hy hys)

theorem FreshOK.keepSelf (h : FreshOK Γ) (hx : Γ x = none) :
    FreshOK (selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u))) := by
  rw [selfCtx_eq]
  exact (h.keep hx).selfAt keepCtx_x rfl

end

/-- AGORA-1179: **the step of `letv x (pair y z)` with `z` a view of `y`'s
    tree** (`letks`): `y`'s tree moves into `x` (`RhsT.keepVar`), is
    wrapped into the pair beside the view (`MInv.wrapSelf`), whose entry
    records it as a view of its own tree (`⟨x, .own⟩`), and every other
    view of `y` is re-rooted at `x` (`MInv.moveKeepWith`). -/
theorem MInv.keepStepSelf {m m1 : Mem} {Γ : Ctx} {F : List Var} {x y z : Var} {Ey Ez : Entry} {u : Ty}
    {sw : Bool} {v : Val} {o : Bool}
    (hi : MInv m Γ) (hanch : RootbAnch Γ F) (hno : ∀ w ∈ (Rhs.var y).vars, w ∉ F → NoHeld Γ w)
    (hy : Γ y = some Ey) (hys : MoveOK Γ F [y]) (hH : KeepH Γ [y] Ey.held)
    (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzv : SelfView y Ez u)
    (hx : Γ x = none) (hxn : x < m.nv) (he : EvalR m (Rhs.kpair sw y z) (.ok v o m1)) :
    ∃ K T d vo vl, KillCtx Γ K [y] ∧ RhsPost m m1 Γ K F ∧ m.st y = some ⟨true, some T⟩ ∧
      v = Val.kpair sw T (.view d vo vl) ∧ o = true ∧ m1 = m.set y ⟨true, none⟩ ∧
      MInv (m1.set x ⟨o, some v⟩) (setE K x (keepEB Ey (Ty.kprod sw Ey.ty (.slice u)) [⟨x, .own⟩] (!Ey.ty.holdsView))) ∧
      MInv (m1.set x ⟨o, some v⟩) (selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u))) := by
  obtain ⟨Ey', hy', hyl, hym, hyo, hyd, _⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  obtain ⟨hzt, hzm, _, _, _, hzuv, hzp, hzk⟩ := hzv
  have hyt : Ey.ty ≠ .int := fun h => by rw [h] at hyo; simp [Ty.owning] at hyo
  have hzy : z ≠ y := fun h => by rw [h, hy] at hz; cases hz; rw [hym] at hzm; cases hzm
  obtain ⟨sly, hsly, _, hsoy⟩ := hi.slotS y Ey hy (hi.noDyn y Ey hy)
  have hyown : sly.own = true := by rw [hsoy.1, hym]; rfl
  obtain ⟨⟨zo, zval⟩, hslz, hzok, hsoz⟩ := hi.slotS z Ez hz (hi.noDyn z Ez hz)
  have hzos : Ez.mode.ownSlot = false := by rw [hzm]; rfl
  have hzown : zo = false := by have := hsoz.1; rw [hzos] at this; exact this
  subst hzown
  obtain ⟨w, hzw, hzval⟩ := hsoz.2.2 hzos hzl
  cases hzw
  rw [hzt] at hzval
  obtain ⟨d, vo, vl, rfl, hvd⟩ : ∃ d vo vl, w = .view d vo vl ∧
      ((∃ dep ∈ Ez.path, ViewAt m dep d vo vl u) ∨ SViewAt m d vo vl u) := by
    cases hzval with
    | view h => exact ⟨_, _, _, rfl, .inl h⟩
    | sview h => exact ⟨_, _, _, rfl, .inr h⟩
  -- the run: `y`'s tree taken, `z`'s view copied
  obtain ⟨T, hT, rfl, rfl, rfl⟩ : ∃ T, m.st y = some ⟨true, some T⟩ ∧
      v = Val.kpair sw T (.view d vo vl) ∧ o = true ∧ m1 = m.set y ⟨true, none⟩ := by
    obtain ⟨yo, yv⟩ := sly
    cases sw <;> simp only [Rhs.kpair, Bool.cond_false, Bool.cond_true] at he
    · cases he with
      | pair h1 h2 =>
        cases h1 with
        | bor hb _ => rw [hsly] at hb; cases hb; simp at hyown
        | own hb =>
        cases h2 with
        | own hb2 => simp [upd_ne _ _ hzy] at hb2; rw [hslz] at hb2; cases hb2
        | bor hb2 _ =>
          simp [upd_ne _ _ hzy] at hb2; rw [hslz] at hb2; cases hb2
          exact ⟨_, hb, rfl, rfl, rfl⟩
    · cases he with
      | pair h1 h2 =>
        cases h1 with
        | own hb => rw [hslz] at hb; cases hb
        | bor hb _ =>
        rw [hslz] at hb; cases hb
        cases h2 with
        | bor hb2 _ => rw [hsly] at hb2; cases hb2; simp at hyown
        | own hb2 => exact ⟨_, hb2, rfl, rfl, rfl⟩
  -- `y`'s tree moved into `x`
  have hev : EvalR m (.var y) (.ok T true (m.set y ⟨true, none⟩)) := .moveOwn hT
  obtain ⟨K, hr, hK⟩ := RhsT.keepVar hy hys
  obtain ⟨post, out⟩ := rhs_pres hi hanch hr hev hno
  have hown := hys.owners
  have hxy : x ∉ [y] := hown.not_mem hx
  have hx1 : K x = none := by
    rcases hK.rest x hxy with ⟨_, h⟩ | ⟨E0, _, h0, _⟩
    · exact h
    · rw [hx] at h0; cases h0
  have hxn1 : x < (m.set y ⟨true, none⟩).nv := by rw [post.nv]; exact hxn
  have hdv := Ty.dtorViews_of_holdsDtor hyd
  have hk := post.inv.add hx1 hxn1 out (fun h => by simp [keepE, hdv] at h)
    (fun h => by simp [keepE, hdv] at h) (fun h => by simp [keepE, hdv] at h)
    (FreshE.of_ownSlot (by simp [keepE, Mode.ownSlot]))
  have hyx : y ≠ x := fun h => hxy (by rw [← h]; simp)
  have hmx : m.st x = none := by
    have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
  -- ... wrapped into the pair beside the view
  have hu : (Ty.slice u).ok = true := hzt ▸ hzok
  have hm1b : ((m.set y ⟨true, none⟩).set x ⟨true, some T⟩).blk = m.blk := by simp
  -- AGORA-1180: what `y`'s tree reaches through shares, `x`'s does
  have hpay : ∀ n, InPayOf m y n → InPayOf ((m.set y ⟨true, none⟩).set x ⟨true, some T⟩) x n := by
    intro n ⟨k, bl, hkb, hs, hsr⟩
    refine ⟨k, bl, by rw [hm1b]; exact hkb, hs, ShReach.moveTo (fun n0 hn0 => ?_) (by rw [hm1b]; exact BlkLe.refl _) hsr⟩
    rcases hn0 with ⟨T0, hT0, htop⟩ | ⟨_, _, h, _⟩ | ⟨_, _, _, _, h, _⟩ | ⟨_, _, _, h, _⟩ | ⟨_, _, h, _⟩
    · rw [hT] at hT0; cases hT0; exact .inl ⟨T, by simp, htop⟩
    all_goals (rw [hT] at h; cases h)
  have hv' : (∃ c es, Sub (.node u c d es) T ∧ vo + vl ≤ es.length ∧ WFv (.vec u) (.node u c d es)) ∨
      SViewAt ((m.set y ⟨true, none⟩).set x ⟨true, some T⟩) d vo vl u ∨
      (∃ c es, InPayOf ((m.set y ⟨true, none⟩).set x ⟨true, some T⟩) x (.node u c d es) ∧
        vo + vl ≤ es.length ∧ WFv (.vec u) (.node u c d es)) := by
    rcases hvd with ⟨dep, hdep, c, es, _, hl, hlen, hwf⟩ | hs
    · obtain ⟨hr, _⟩ := hzp dep hdep
      rcases hl with ⟨n0, hrn, hlands⟩ | ⟨_, _, hin⟩
      · left
        have hrn := hrn.node
        rw [hr] at hrn
        rcases hrn with ⟨T0, hT0, htop⟩ | ⟨_, _, h, _⟩ | ⟨_, _, _, _, h, _⟩ | ⟨_, _, _, h, _⟩ | ⟨_, _, h, _⟩
        · rw [hT] at hT0; cases hT0
          exact ⟨c, es, hlands.sub.trans htop.sub, hlen, hwf⟩
        all_goals (rw [hT] at h; cases h)
      · rw [hr] at hin
        exact .inr (.inr ⟨c, es, hpay _ hin, hlen, hwf⟩)
    · exact .inr (.inl (hs.of_blk (by simp)))
  -- no package of an owned tree holds the view's memory: as `z`'s entry says
  -- (AGORA-901), or (AGORA-1180) it lies in a payload, which no owned tree holds
  have hpf0 : PkgFreeId m d := by
    rcases hzk with hns | hsh
    · have hcd : CleanDeps Γ Ez.path := fun dp hdp => by
        obtain ⟨hr, _⟩ := hzp dp (List.mem_filter.mp hdp).1
        exact ⟨ShareOK.of_kind (hns dp (List.mem_filter.mp hdp).1), by rw [hr]; exact .own hy (by rw [hym]; rfl)⟩
      exact hi.pkgFree z Ez false _ hz (Or.inl hzl) hslz d (PkgNames.view (Or.inl hzm) hcd d vo vl)
    · rcases hvd with ⟨dep, hdep, c, es, _, hl, _, _⟩ | ⟨_, k, bl, c, es, hk, _, hs, _, _⟩
      · rcases hl with ⟨n0, _, hlands⟩ | ⟨_, _, ⟨k, bl, hk, hs, _⟩⟩
        · exfalso
          rw [hsh dep hdep] at hlands
          rcases hlands with ⟨h, _⟩ | ⟨h, _⟩ | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨h, _⟩ | ⟨_, _, h, _⟩ <;> cases h
        · exact PkgFreeId.of_pay hi.heap hk hs
      · exact PkgFreeId.of_pay hi.heap hk hs
  have hpf : PkgFreeId ((m.set y ⟨true, none⟩).set x ⟨true, some T⟩) d := by
    intro r T0 hr
    by_cases hrx : r = x
    · subst r; simp at hr; subst hr; exact hpf0 y _ hT
    · by_cases hry : r = y
      · subst r; simp [upd_ne _ _ hyx] at hr
      · simp [upd_ne _ _ hrx, upd_ne _ _ hry] at hr; exact hpf0 r T0 hr
  have hnxK : ∀ v E', (setE K x (keepE Ey Ey.ty [])) v = some E' → E'.live = true →
      (E'.ty ≠ .int ∨ E'.mode = .rootb) → ∀ dp ∈ E'.vdeps, dp.root ≠ x := by
    intro v E' hv hl hn dp hdp
    by_cases hvx : v = x
    · subst v; simp [setE] at hv; subst hv
      have : dp ∈ Ey.held := by simpa [Entry.vdeps, keepE, Mode.ownSlot] using hdp
      exact hi.wf.root_ne hx hy hyl (Or.inl hyt) (by simp [Entry.vdeps, this])
    · rw [show (setE K x (keepE Ey Ey.ty [])) v = K v by simp [setE, upd_ne _ _ hvx]] at hv
      by_cases hvy : v ∈ [y]
      · obtain ⟨Ew, _, h2⟩ := hK.dead v hvy
        rw [hv] at h2; cases h2; simp at hl
      · rcases hK.rest v hvy with ⟨_, h⟩ | ⟨E0, E1, h0, h1, hkf⟩
        · rw [hv] at h; cases h
        · rw [hv] at h1; cases h1
          rcases hkf.1 with rfl | ⟨rfl, _⟩
          · exact hi.wf.root_ne hx h0 hl hn hdp
          · simp at hl
  have hdxK : DbindSafe (setE K x (keepE Ey Ey.ty [])) x := by
    intro v E' hv hdb hos' hn dp hdp hnm he
    by_cases hvx : v = x
    · subst v; simp [setE] at hv; subst hv; simp [keepE, hdv] at hdb
    · rw [show (setE K x (keepE Ey Ey.ty [])) v = K v by simp [setE, upd_ne _ _ hvx]] at hv
      have hroot : ∀ E0, Γ v = some E0 → E0.dbind = E'.dbind → E0.mode = E'.mode → E0.ty = E'.ty →
          E0.vdeps = E'.vdeps → False := by
        intro E0 h0 h1 h2 h3 h4
        obtain ⟨Er, hEr, _⟩ := hi.wf.dtor v E0 h0 (by rw [h1]; exact hdb) (by rw [h2]; exact hos')
          (by rw [h3, h2]; exact hn) dp (by rw [h4]; exact hdp) hnm
        rw [he, hx] at hEr; cases hEr
      by_cases hvy : v ∈ [y]
      · obtain ⟨Ew, h1, h2⟩ := hK.dead v hvy
        rw [hv] at h2; cases h2; exact hroot Ew h1 rfl rfl rfl rfl
      · rcases hK.rest v hvy with ⟨_, h⟩ | ⟨E0, E1, h0, h1, hkf⟩
        · rw [hv] at h; cases h
        · rw [hv] at h1; cases h1
          rcases hkf.1 with rfl | ⟨rfl, _⟩ <;> exact hroot _ h0 rfl rfl rfl rfl
  have hw := hk.wrapSelf (sw := sw) (bf := !Ey.ty.holdsView) (E := keepE Ey Ey.ty []) (T := T) (by simp [setE]) rfl rfl (by simp [keepE, hdv]) (by simp) hu hzuv hv' hpf hnxK hdxK
  simp only [setE_setE_same, Mem.set_set] at hw
  rw [show (keepE Ey Ey.ty []).ty = Ey.ty from rfl, keepE_self hdv] at hw
  -- every other view of `y` re-rooted at `x`
  have hmv : MovedInto m ((m.set y ⟨true, none⟩).set x ⟨true, some (Val.kpair sw T (.view d vo vl))⟩) [y] x
      (Val.kpair sw T (.view d vo vl)) :=
    { blk := by simp
      other := fun r h1 h2 => by
        simp only [List.mem_singleton] at h1
        simp [upd_ne _ _ h1, upd_ne _ _ h2]
      yne := hxy
      wnone := hmx
      yempty := fun w hw => by
        rw [List.mem_singleton] at hw; subst hw; simp [upd_ne _ _ hyx]
      yval := fun w hw => by
        rw [List.mem_singleton] at hw; subst hw; exact ⟨T, hT, fun _ h => Top.kpair_of h⟩
      wval := by simp }
  have hsubT : ∀ t c d' es, Sub (.node t c d' es) (Val.kpair sw T (.view d vo vl)) →
      ∃ r T0, m.st r = some ⟨true, some T0⟩ ∧ Sub (.node t c d' es) T0 := by
    intro t c d' es h
    rcases Sub.kpair_inv h with h | h | h
    · cases sw <;> simp [Val.kpair] at h
    · cases h
    · exact ⟨y, T, hT, h⟩
  have hpkgT : ∀ i, PkgFreeId m i → PkgFreeIn (Val.kpair sw T (.view d vo vl)) i := by
    intro i hf fs te ms ev cs h
    rcases Sub.kpair_inv h with h | h | h
    · cases sw <;> simp [Val.kpair] at h
    · cases h
    · exact hf y T hT fs te ms ev cs h
  have hH0 : KeepH Γ [y] (Ey.held ++ []) := by simpa using hH
  have hEt : (keepE Ey (Ty.kprod sw Ey.ty (.slice u)) []).ty ≠ .int := by cases sw <;> simp [keepE]
  have hnxC : ∀ v E', keepCtx [y] x Γ Ey (Ty.kprod sw Ey.ty (.slice u)) [] v = some E' → E'.live = true →
      (E'.ty ≠ .int ∨ E'.mode = .rootb) → ∀ dp ∈ E'.vdeps, dp.kind.isName = true → dp.root ≠ x := by
    intro v E' hv hl hn dp hdp hnm
    rcases keepCtx_get hv with ⟨rfl, rfl⟩ | ⟨_, _, E0, _, rfl⟩ | ⟨_, _, E0, h0, rfl⟩
    · have : dp ∈ Ey.held := by simpa [Entry.vdeps, keepE, Mode.ownSlot] using hdp
      exact hi.wf.root_ne hx hy hyl (Or.inl hyt) (by simp [Entry.vdeps, this])
    · simp at hl
    · rw [Entry.moveAllL_vdeps] at hdp
      obtain ⟨d0, hd0, rfl⟩ := mem_rootToL.mp hdp
      have hn0 : d0.kind.isName = true := by
        unfold Dep.moveToL at hnm; split at hnm <;> simp_all
      rw [Dep.moveToL_name hn0]
      exact hi.wf.root_ne hx h0 (by simpa using hl) (by simpa using hn) hd0
  have hwf : CtxWF (selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u))) := by
    rw [selfCtx_eq]
    exact (hi.wf.keep hx hH0).selfAt keepCtx_x rfl hEt (by cases sw <;> simp [keepE])
  have hns : NoSelf (selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u))) := by
    rw [selfCtx_eq]
    exact (hi.noSelf.keep hi.wf hx hH0).selfAt keepCtx_x hEt
  have hnm : NameWF (selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u))) := by
    rw [selfCtx_eq]
    exact (hi.names.keep hx hys.names hH0).selfAt keepCtx_x hEt hnxC
  exact ⟨K, T, d, vo, vl, hK, post, hT, rfl, rfl, rfl, hw,
    hi.moveKeepWith hK hw hmv hsubT hpkgT hown hys.names hwf hns hnm⟩


/-- `letks`'s literal always runs: `y` owns its tree, `z` is a view. -/
theorem MInv.kpairSelf_eval {m : Mem} {Γ : Ctx} {F : List Var} {y z : Var} {Ey Ez : Entry} {u : Ty}
    (sw : Bool) (hi : MInv m Γ) (hy : Γ y = some Ey) (hys : MoveOK Γ F [y])
    (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzv : SelfView y Ez u) :
    ∃ v m1, EvalR m (Rhs.kpair sw y z) (.ok v true m1) := by
  obtain ⟨Ey', hy', hyl, hym, _⟩ := hys y (by simp)
  rw [hy] at hy'; cases hy'
  obtain ⟨hzt, hzm, _, _, _, _, _⟩ := hzv
  have hzy : z ≠ y := fun h => by rw [h, hy] at hz; cases hz; rw [hym] at hzm; cases hzm
  obtain ⟨⟨yo, yv⟩, hsly, _, hsoy⟩ := hi.slotS y Ey hy (hi.noDyn y Ey hy)
  have hyos : Ey.mode.ownSlot = true := by rw [hym]; rfl
  have hyo : yo = true := by have := hsoy.1; rw [hyos] at this; exact this
  subst hyo
  obtain ⟨_, _, hlv⟩ := hsoy.2.1 hyos
  obtain ⟨T, hTv, _⟩ := hlv hyl
  cases hTv
  obtain ⟨⟨zo, zval⟩, hslz, _, hsoz⟩ := hi.slotS z Ez hz (hi.noDyn z Ez hz)
  have hzos : Ez.mode.ownSlot = false := by rw [hzm]; rfl
  have hzo : zo = false := by have := hsoz.1; rw [hzos] at this; exact this
  subst hzo
  obtain ⟨w, hzw, hzval⟩ := hsoz.2.2 hzos hzl
  cases hzw
  rw [hzt] at hzval
  have hcell : ∀ k, ¬ Sub (.cell k) w := by
    intro k h
    cases hzval <;> cases h
  cases sw
  · exact ⟨_, _, .pair (.own hsly) (.bor (by simp [upd_ne _ _ hzy, hslz]) hcell)⟩
  · exact ⟨_, _, .pair (.bor hslz hcell) (.own hsly)⟩

end A2

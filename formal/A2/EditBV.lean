module

public import A2.EditB

@[expose] public section

/-! A2 — a view stored through a borrow (Agora #295, `StmtT.editBV`).

`StmtT.editB` changes a `Vec`'s elements through a borrow `x` when the
elements hold no views. `StmtT.editBV` takes elements that do (a slice, a
struct holding one, AGORA-901: or a closure, when what the stored value
captures by name the borrow and its view-holding owners hold already,
`NamesHeld`): a push or an element set may store a view, so the tree it lands in comes to hold a view of what
the stored value depends on (`D`, its memory dependencies). The typing cannot
tell which memory root of `x`'s path owns that tree (`MInv.thru_owner`), so
each of them holds `D` (`holdThru`, as the owner of a `push` holds what it
was handed, `StmtT.push`), and so does `x` itself, whose node now holds the
view. The kills are those of `editB`, with views among a root's elements when
its type holds them (`killThruV`): a root that may hold the view also ends
the borrows of its whole handle (`Eff.kills _ true .self`), which do not hold
`D`. The proof here follows `EditB.lean`:

* the owner's change of memory: `.realloc` for a push through a copy of a
  same-typed root's handle, the root's own push (`MInv.edit_growV`, from
  `push_grow`, which takes view-holding elements), `.drop` otherwise
  (`MInv.edit_dropV`: `MInv.change` with `NewSlot.editV`; every view of the
  rewritten tree is one of the old tree's or one of the stored value's,
  `NSE_viewIn'`, valid through `D`, none of whose roots is the owner, so it
  stays valid, `keepV`);
* every other root only ends what depends on it (`MInv.killHv_more`) and
  holds `D` too (`MInv.holdOn`: its tree is as it was, and what it holds
  only grows);
* `x` itself is set back live, holding `D` too: its node keeps its cell
  where it was (`editB_hrefAt'`), and the views of the new node are the old
  node's, valid through what `x` held, or the stored value's
  (`MInv.editBV_rest`). -/

namespace A2

/-! ### Kills with views, in any order, once -/

/-- An entry that depends on nothing no kill ends. -/
theorem killHv_nil' {Γ : Ctx} {v : Var} {E : Entry} (hv : Γ v = some E) (h : E.vdeps = []) :
    ∀ ks, A2.killHv ks Γ v = some E
  | [] => hv
  | (e, b, r) :: ks => by
    show (A2.killHv ks Γ v).map _ = _
    rw [killHv_nil' hv h ks]; simp [killE_nil h]

theorem killHv_kill (e : Eff) (hv : Bool) (r : Var) (Γ : Ctx) :
    ∀ ks, A2.killHv ks (A2.kill e hv r Γ) = A2.kill e hv r (A2.killHv ks Γ)
  | [] => rfl
  | (e', b, r') :: ks => by
    show A2.kill _ _ _ (A2.killHv ks (A2.kill e hv r Γ)) = A2.kill e hv r (A2.kill _ _ _ (A2.killHv ks Γ))
    rw [killHv_kill e hv r Γ ks, kill_comm]

/-- A kill among `killHv`'s, done again, changes nothing. -/
theorem kill_killHv_mem {Γ : Ctx} : ∀ {ks : List (Eff × Bool × Var)} {k : Eff × Bool × Var}, k ∈ ks →
    A2.kill k.1 k.2.1 k.2.2 (A2.killHv ks Γ) = A2.killHv ks Γ
  | (e, b, r) :: ks, k, hk => by
    show A2.kill _ _ _ (A2.kill e b r (A2.killHv ks Γ)) = A2.kill e b r (A2.killHv ks Γ)
    rcases List.mem_cons.mp hk with rfl | hk
    · exact kill_idem _ _ _ _
    · rw [kill_comm, kill_killHv_mem hk]

/-- ... so a kill already done is absorbed by `killHv`. -/
theorem killHv_absorb {Γ : Ctx} {ks : List (Eff × Bool × Var)} {k : Eff × Bool × Var} (hk : k ∈ ks) :
    A2.killHv ks (A2.kill k.1 k.2.1 k.2.2 Γ) = A2.killHv ks Γ := by
  rw [killHv_kill, kill_killHv_mem hk]

theorem RootbAnch.killHv {Γ : Ctx} {F : List Var} (h : RootbAnch Γ F) :
    ∀ ks, RootbAnch (A2.killHv ks Γ) F
  | [] => h
  | (_, _, _) :: ks => show RootbAnch (A2.kill _ _ _ (A2.killHv ks Γ)) F from (RootbAnch.killHv h ks).kill _ _ _

/-- AGORA-937 (3d, route U): a run of kills keeps `HeldSpared`. -/
theorem HeldSpared.of_killHv {Γ : Ctx} {e : Eff} {hv : Bool} {x : Var} (h : HeldSpared Γ e hv x) :
    ∀ ks, HeldSpared (A2.killHv ks Γ) e hv x
  | [] => h
  | (_, _, _) :: ks => show HeldSpared (A2.kill _ _ _ (A2.killHv ks Γ)) e hv x from
      (HeldSpared.of_killHv h ks).of_kill _ _ _

/-- ... and roots given more to hold, none a borrowed parameter. -/
theorem HeldSpared.of_holdOn {Γ : Ctx} {e : Eff} {hv : Bool} {x : Var} (h : HeldSpared Γ e hv x)
    {rs : List Var} {D : List Dep} (hrs : ∀ v ∈ rs, ∀ E, Γ v = some E → E.mode ≠ .rootb) :
    HeldSpared (A2.holdOn rs D Γ) e hv x := by
  intro p E hp hm d hd hr ha
  simp only [A2.holdOn] at hp
  obtain ⟨E0, h0, hE⟩ := Option.map_eq_some_iff.mp hp
  by_cases hpr : p ∈ rs
  · simp only [hpr, ↓reduceIte] at hE; subst hE
    exact absurd (by simpa [Entry.hold] using hm) (hrs p hpr E0 h0)
  · simp only [hpr, ↓reduceIte] at hE; subst hE
    exact h p _ h0 hm d hd hr ha

/-- Ending entries at roots not lent out, by effects below `replace`, with
    views or not, changes no memory and keeps the invariant. -/
theorem MInv.killHv_more {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F) :
    ∀ ks : List (Eff × Bool × Var), (∀ k ∈ ks, k.2.2 ∉ F ∧ k.1 ≠ .replace ∧ HeldSpared Γ k.1 k.2.1 k.2.2) →
      MInv m (A2.killHv ks Γ)
  | [], _ => hi
  | (e, b, r) :: ks, h => by
    have ih := MInv.killHv_more hi hanch ks (fun k hk => h k (List.mem_cons_of_mem _ hk))
    exact ih.kill_more (hanch.killHv ks) (h _ List.mem_cons_self).1 (h _ List.mem_cons_self).2.1 b
      ((h _ List.mem_cons_self).2.2.of_killHv ks)

/-! ### AGORA-937: `.dropIn` where the elements hold views

A change strictly inside the elements of a root whose elements hold views
ends what `.drop` ends (`Eff.kills`): what a borrow of the root's handle or
of its buffer may read out of it has changed. So here a `.dropIn` is a
`.drop`. -/

theorem Eff.kills_dropIn_true (k : Kind) : Eff.kills .dropIn true k = Eff.kills .drop true k := by
  cases k <;> rfl

theorem killE_dropIn_true (x : Var) (E : Entry) : killE .dropIn true x E = killE .drop true x E := by
  unfold killE hits; simp only [Eff.kills_dropIn_true]

theorem kill_dropIn_true (x : Var) (Γ : Ctx) : A2.kill .dropIn true x Γ = A2.kill .drop true x Γ := by
  have h : killE .dropIn true x = killE .drop true x := funext (killE_dropIn_true x)
  funext v; simp only [A2.kill, h]

theorem DtorSafe.of_dropIn_true {Γ : Ctx} {x : Var} (h : DtorSafe Γ .dropIn true x) : DtorSafe Γ .drop true x := by
  intro v E hE hd hos
  have := h v E hE hd hos
  simpa [hitsMem, Eff.kills_dropIn_true] using this

/-- AGORA-1037: where the elements hold views, a change inside one element
    ends what `.drop` ends, as `.dropIn` does. -/
theorem Eff.kills_dropInAt_true (j : Nat) (k : Kind) : Eff.kills (.dropInAt j) true k = Eff.kills .drop true k := by
  cases k <;> simp [Eff.kills]

theorem killE_dropInAt_true (j : Nat) (x : Var) (E : Entry) : killE (.dropInAt j) true x E = killE .drop true x E := by
  unfold killE hits; simp only [Eff.kills_dropInAt_true]

theorem kill_dropInAt_true (j : Nat) (x : Var) (Γ : Ctx) : A2.kill (.dropInAt j) true x Γ = A2.kill .drop true x Γ := by
  have h : killE (.dropInAt j) true x = killE .drop true x := funext (killE_dropInAt_true j x)
  funext v; simp only [A2.kill, h]

theorem DtorSafe.of_dropInAt_true {Γ : Ctx} {x : Var} {j : Nat} (h : DtorSafe Γ (.dropInAt j) true x) :
    DtorSafe Γ .drop true x := by
  intro v E hE hd hos
  have := h v E hE hd hos
  simpa [hitsMem, Eff.kills_dropInAt_true] using this

/-- A frame owner allows `.drop` if it allows any change: it is no
    `inout` parameter (`MInv.noInout`). -/
theorem MInv.canDo_drop {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {o : Var} {Eo : Entry} (ho : Γ o = some Eo)
    {e : Eff} (h : canDo Eo.mode e) : canDo Eo.mode .drop := by
  rcases h with h | ⟨b, h, _⟩
  · exact Or.inl h
  · exact absurd h (hi.noInout o Eo b ho)

/-- What a change that does not reallocate does where the elements hold
    views: as a `.drop`, or (AGORA-2256) one in a field, which spares what
    is lent of a field apart from it. -/
theorem effAt_dropV {op : Edit} {k : Kind} {s rv : Bool} {Γ : Ctx} {x : Var} {n n0 T : Val}
    (hre : op.effAt k s rv ≠ .realloc) (hfl : ∀ p, k = .fld p → n0 = T) (hla : Lands k n n0) :
    ∃ e, (e = .drop ∨ ∃ p v, e = .dropFld [p] ∧ fieldAt p T = some v ∧ Sub n v) ∧
      A2.kill (op.effAt k s rv) true x Γ = A2.kill e true x Γ ∧
      (DtorSafe Γ (op.effAt k s rv) true x → DtorSafe Γ e true x) := by
  rcases Edit.effAt_not_realloc hre with h | ⟨h, _⟩ | ⟨j, h, _⟩ | ⟨p, h, hk⟩ <;> rw [h]
  · exact ⟨_, .inl rfl, rfl, id⟩
  · exact ⟨_, .inl rfl, kill_dropIn_true x Γ, DtorSafe.of_dropIn_true⟩
  · exact ⟨_, .inl rfl, kill_dropInAt_true j x Γ, DtorSafe.of_dropInAt_true⟩
  · obtain rfl := hfl p hk
    rcases hla with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨_, h1, _⟩ | ⟨h1, _⟩ | ⟨p', v, h1, _, hv, hs⟩ <;>
      rw [hk] at h1 <;> cases h1
    exact ⟨_, .inr ⟨p, v, rfl, hv, hs⟩, rfl, id⟩

/-- The kills of a change through a borrow are below `.replace`, on roots
    the change allows (`ThruOK`), so none is lent out. -/
theorem thruKills_ok {Γ1 : Ctx} {F : List Var} {op : Edit} {tx : Ty} {P : List Dep}
    (hthru : ThruOK Γ1 F op tx P) : ∀ k ∈ thruKills op Γ1 tx P, k.2.2 ∉ F ∧ k.1 ≠ .replace := by
  intro k hk
  obtain ⟨d, hd, rfl⟩ := mem_thruKills.mp hk
  exact ⟨(hthru d hd).1, Edit.effAt_ne_replace _ _ _ _⟩

/-! ### Holding more, and kills -/

/-- A kill on a root that `D` does not depend on decides alike whether the
    binding holds `D` too or not. -/
theorem hits_hold {e : Eff} {hv : Bool} {r : Var} {D : List Dep} (hD : r ∉ roots D) (E : Entry) :
    hits e hv r (E.hold D) = hits e hv r E := by
  unfold hits
  rw [Entry.hold_vdeps, List.any_append]
  have : (ownHeld true E.ty D).any (fun d => d.root == r && e.kills hv d.kind) = false := by
    rw [List.any_eq_false]
    intro d hd hh
    simp only [Bool.and_eq_true, beq_iff_eq] at hh
    exact hD (hh.1 ▸ List.mem_map_of_mem (ownHeld_sub _ _ _ hd))
  rw [this, Bool.or_false]; rfl

theorem killE_hold {e : Eff} {hv : Bool} {r : Var} {D : List Dep} (hD : r ∉ roots D) (E : Entry) :
    killE e hv r (E.hold D) = (killE e hv r E).hold D := by
  unfold killE; rw [hits_hold hD]; split <;> rfl

theorem kill_holdOn {e : Eff} {hv : Bool} {r : Var} {D : List Dep} (hD : r ∉ roots D) (rs : List Var)
    (Γ : Ctx) : A2.kill e hv r (A2.holdOn rs D Γ) = A2.holdOn rs D (A2.kill e hv r Γ) := by
  funext v
  cases hE : Γ v with
  | none => simp [A2.kill, A2.holdOn, hE]
  | some E =>
    by_cases hv' : v ∈ rs
    · simp [A2.kill, A2.holdOn, hE, hv', killE_hold hD]
    · simp [A2.kill, A2.holdOn, hE, hv']

theorem killHv_holdOn {D : List Dep} (rs : List Var) (Γ : Ctx) :
    ∀ ks : List (Eff × Bool × Var), (∀ k ∈ ks, k.2.2 ∉ roots D) →
      A2.killHv ks (A2.holdOn rs D Γ) = A2.holdOn rs D (A2.killHv ks Γ)
  | [], _ => rfl
  | (e, b, r) :: ks, h => by
    show A2.kill e b r (A2.killHv ks (A2.holdOn rs D Γ)) = A2.holdOn rs D (A2.kill e b r (A2.killHv ks Γ))
    rw [killHv_holdOn rs Γ ks (fun k hk => h k (List.mem_cons_of_mem _ hk)),
      kill_holdOn (h _ List.mem_cons_self)]

/-- The owner holds `D` first, the other roots after: as all at once. -/
theorem holdOn_merge {o : Var} {rs : List Var} (ho : o ∈ rs) (D : List Dep) (Γ : Ctx) :
    A2.holdOn (rs.filter (· != o)) D (A2.holdOn [o] D Γ) = A2.holdOn rs D Γ := by
  funext v
  cases hE : Γ v with
  | none => simp [A2.holdOn, hE]
  | some E =>
    by_cases hvo : v = o
    · subst hvo; simp [A2.holdOn, hE, ho]
    · simp [A2.holdOn, hE, hvo]

theorem RootbAnch.holdOn {Γ : Ctx} {F : List Var} (h : RootbAnch Γ F) {rs : List Var} {D : List Dep}
    (hrs : ∀ v ∈ rs, ∀ E, Γ v = some E → E.mode ≠ .rootb) : RootbAnch (A2.holdOn rs D Γ) F := by
  intro p E' hp hm
  obtain ⟨E, hE, rfl⟩ := holdOn_get hp
  by_cases hpr : p ∈ rs
  · rw [ite_eq_left hpr] at hm; exact absurd hm (hrs p hpr E hE)
  · rw [ite_eq_right hpr] at hm ⊢; exact h p E hE hm

/-! ### Holding more keeps a context well-formed -/

/-- AGORA-1077: a reach where bindings that are no borrowed parameters hold
    more is one of before, or starts at one of them and takes a step through
    what it now holds. -/
theorem Reaches.holdOn {Γ : Ctx} {rs : List Var} {D : List Dep}
    (hrs : ∀ v ∈ rs, ∀ E, Γ v = some E → E.mode ≠ .rootb) {v r : Var}
    (h : Reaches (A2.holdOn rs D Γ) v r) :
    Reaches Γ v r ∨ (v ∈ rs ∧ ∃ E, Γ v = some E ∧ ∃ d ∈ ownHeld true E.ty D, d.kind.isName = false ∧
      (d.kind = .own → d.root ≠ v) ∧ (d.root = r ∨ ∃ Ep, Γ d.root = some Ep ∧ Ep.mode = .rootb ∧ Ep.live = true ∧ Reaches Γ d.root r)) := by
  induction h with
  | @dir v E d hv hd hnm hno =>
    obtain ⟨E0, hE0, rfl⟩ := holdOn_get hv
    by_cases hvr : v ∈ rs
    · rw [ite_eq_left hvr, Entry.hold_vdeps] at hd
      rcases List.mem_append.mp hd with hd | hd
      · exact Or.inl (.dir hE0 hd hnm hno)
      · exact Or.inr ⟨hvr, E0, hE0, d, hd, hnm, hno, Or.inl rfl⟩
    · rw [ite_eq_right hvr] at hd; exact Or.inl (.dir hE0 hd hnm hno)
  | @thru v p r Ep _ hp hm hl _ ih1 ih2 =>
    obtain ⟨Ep0, hEp0, rfl⟩ := holdOn_get hp
    have hpr : p ∉ rs := fun hpr => by
      rw [ite_eq_left hpr, Entry.hold_mode] at hm; exact hrs p hpr Ep0 hEp0 hm
    rw [ite_eq_right hpr] at hm hl
    have h2' : Reaches Γ p r := by
      rcases ih2 with h | ⟨hpr', _⟩
      · exact h
      · exact absurd hpr' hpr
    rcases ih1 with h | ⟨hvr, E, hE, d, hd, hnm, hno, hor⟩
    · exact Or.inl (.thru h hEp0 hm hl h2')
    · refine Or.inr ⟨hvr, E, hE, d, hd, hnm, hno, Or.inr ?_⟩
      rcases hor with he | ⟨Eq, hq, hqm, hql, hqr⟩
      · rw [he]; exact ⟨Ep0, hEp0, hm, hl, h2'⟩
      · exact ⟨Eq, hq, hqm, hql, .thru hqr hEp0 hm hl h2'⟩

/-- ... so what is reached from no borrowed parameter stays so. -/
theorem NoReachX.holdOn {Γ : Ctx} {rs : List Var} {D : List Dep}
    (hrs : ∀ v ∈ rs, ∀ E, Γ v = some E → E.mode ≠ .rootb) {x : Var} {d : Dep} (h : NoReachX Γ x d) :
    NoReachX (A2.holdOn rs D Γ) x d := by
  refine ⟨h.1, fun Ep hp hm hl hr => ?_⟩
  obtain ⟨E0, hE0, rfl⟩ := holdOn_get hp
  have hpr : d.root ∉ rs := fun hpr => by
    rw [ite_eq_left hpr, Entry.hold_mode] at hm; exact hrs _ hpr E0 hE0 hm
  rw [ite_eq_right hpr] at hm hl
  rcases Reaches.holdOn hrs hr with hr | ⟨hpr', _⟩
  · exact h.2 E0 hE0 hm hl hr
  · exact hpr hpr'

/-- AGORA-1077: holding more at bindings that are no borrowed parameters
    keeps every binding from reaching itself, if what each holds more is
    not itself and reaches it through no borrowed parameter. -/
theorem NoSelf.holdOn {Γ : Ctx} (h : NoSelf Γ) {rs : List Var} {D : List Dep}
    (hrs : ∀ v ∈ rs, ∀ E, Γ v = some E → E.mode ≠ .rootb)
    (hS : ∀ v ∈ rs, ∀ E, Γ v = some E → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ ownHeld true E.ty D, d.kind.isName = false → (d.kind = .own → d.root ≠ v) → NoReachX Γ v d) :
    NoSelf (A2.holdOn rs D Γ) := by
  intro v E' hv hl hn hr
  obtain ⟨E, hE, rfl⟩ := holdOn_get hv
  have hl0 : E.live = true := by split at hl <;> simpa using hl
  have hn0 : E.ty ≠ .int ∨ E.mode = .rootb := by split at hn <;> simpa using hn
  rcases Reaches.holdOn hrs hr with hr | ⟨hvr, E1, hE1, d, hd, hnm, hno, hor⟩
  · exact h v E hE hl0 hn0 hr
  · rw [hE] at hE1; cases hE1
    have hX := hS v hvr E hE hl0 hn0 d hd hnm hno
    rcases hor with he | ⟨Ep, hp, hpm, hpl, hpr⟩
    · exact hX.1 he
    · exact hX.2 Ep hp hpm hpl hpr

theorem CtxWF.holdOn {Γ : Ctx} (h : CtxWF Γ) {rs : List Var} {D : List Dep}
    (hroot : ∀ r ∈ roots D, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) : CtxWF (A2.holdOn rs D Γ) := by
  have hr : ∀ r, (∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
      ∃ Er, A2.holdOn rs D Γ r = some Er ∧ Er.mode.isRoot = true := by
    rintro r ⟨Er, hEr, hro⟩
    exact ⟨_, holdOn_some hEr, by split <;> exact hro⟩
  refine ⟨fun v E' hv hl hn r hrr => ?_, fun v E' hv hd hos hn d hdd hnm => ?_, fun v E' hv ha => ?_,
    fun v E' hv hd => ?_⟩
  · obtain ⟨E, hE, rfl⟩ := holdOn_get hv
    by_cases hvr : v ∈ rs
    · rw [ite_eq_left hvr] at hl hn hrr
      rw [Entry.hold_vdeps] at hrr
      simp only [roots, List.map_append, List.mem_append] at hrr
      rcases hrr with hrr | hrr
      · exact hr r (h v E hE hl hn r hrr)
      · exact hr r (hroot r (ownHeld_roots hrr))
    · rw [ite_eq_right hvr] at hl hn hrr
      exact hr r (h v E hE hl hn r hrr)
  · obtain ⟨E, hE, rfl⟩ := holdOn_get hv
    by_cases hvr : v ∈ rs
    · rw [ite_eq_left hvr] at hd hos hn hdd
      rw [Entry.hold_vdeps] at hdd
      rcases List.mem_append.mp hdd with hdd | hdd
      · exact hr d.root (h.dtor v E hE hd hos hn d hdd hnm)
      · exact hr d.root (hroot d.root (List.mem_map_of_mem (ownHeld_sub _ _ _ hdd)))
    · rw [ite_eq_right hvr] at hd hos hn hdd
      exact hr d.root (h.dtor v E hE hd hos hn d hdd hnm)
  · obtain ⟨E, hE, rfl⟩ := holdOn_get hv
    by_cases hvr : v ∈ rs
    · rw [ite_eq_left hvr] at ha ⊢; exact h.arm v E hE ha
    · rw [ite_eq_right hvr] at ha ⊢; exact h.arm v E hE ha
  · obtain ⟨E, hE, rfl⟩ := holdOn_get hv
    by_cases hvr : v ∈ rs
    · rw [ite_eq_left hvr] at hd ⊢; exact h.view v E hE hd
    · rw [ite_eq_right hvr] at hd ⊢; exact h.view v E hE hd

/-- Holding more memory keeps what is held by name named: a binding held by
    name has a type that holds no views, so it holds nothing more. -/
theorem DepsNamed.holdOn {Γ : Ctx} {D' : List Dep} (h : DepsNamed Γ D') (rs : List Var) (D : List Dep) :
    DepsNamed (A2.holdOn rs D Γ) D' := by
  intro d hd b t hk
  obtain ⟨Er, hEr, hl, hh, ht, ho, hc, hv⟩ := h d hd b t hk
  have hEq : (if d.root ∈ rs then Er.hold D else Er) = Er := by
    split
    · exact Er.hold_noView (by rw [ht]; exact hv) D
    · rfl
  refine ⟨Er, by rw [holdOn_some hEr, hEq], hl, hh, ht, ho, hc, hv⟩

theorem NameWF.holdOn {Γ : Ctx} (h : NameWF Γ) {rs : List Var} {D : List Dep}
    (hnm : ∀ d ∈ D, d.kind.isName = false) : NameWF (A2.holdOn rs D Γ) := by
  intro v E' hv hl hn
  obtain ⟨E, hE, rfl⟩ := holdOn_get hv
  by_cases hvr : v ∈ rs
  · rw [ite_eq_left hvr] at hl hn ⊢
    intro d hd b t hk
    rw [Entry.hold_vdeps] at hd
    rcases List.mem_append.mp hd with hd | hd
    · exact (h v E hE hl hn).holdOn rs D d hd b t hk
    · have := hnm d (ownHeld_sub _ _ _ hd); rw [hk] at this; cases this
  · rw [ite_eq_right hvr] at hl hn ⊢
    exact (h v E hE hl hn).holdOn rs D

/-! ### What the change finds and stores -/

/-- A tree holding a node whose elements may hold views is of a type that
    holds views. -/
theorem WFv.node_holdsView {τ : Ty} {T : Val} (hw : WFv τ T) {u : Ty} {c d : Nat} {es : List Val}
    (hs : Sub (.node u c d es) T) (hu : u.holdsView = true) : τ.holdsView = true := by
  induction hw with
  | int => cases hs
  | view => cases hs
  | arc => cases hs
  | rguard => cases hs
  | lk => cases hs
  | cell => cases hs
  | node hes ih =>
    rcases hs.cases' with h | ⟨x, hc, hsx⟩
    · cases h; simpa [Ty.holdsView] using hu
    · cases hc with
      | elem hx => simpa [Ty.holdsView] using ih x hx hsx
  | pair _ _ iha ihb =>
    rcases hs.cases' with h | ⟨x, hc, hsx⟩
    · cases h
    · cases hc with
      | fst => simp [Ty.holdsView, iha hsx]
      | snd => simp [Ty.holdsView, ihb hsx]
  | inl _ ih =>
    rcases hs.cases' with h | ⟨x, hc, hsx⟩
    · cases h
    · cases hc with
      | inl => simp [Ty.holdsView, ih hsx]
  | inr _ ih =>
    rcases hs.cases' with h | ⟨x, hc, hsx⟩
    · cases h
    · cases hc with
      | inr => simp [Ty.holdsView, ih hsx]
  | @pkg fs te ms q _ cs _ hq ih =>
    rcases hs.cases' with h | ⟨x, hc, hsx⟩
    · cases h
    · cases hc with
      | pkg =>
        cases q with
        | any => rfl
        | lent => rfl
        | _ => have := ih hsx; rw [(hq.send rfl).1] at this; cases this
  | dtor _ _ ih => exact ih hs
  | mus _ ih => mu_ih; exact ih hs
  | mup _ ih => mu_ih; exact ih hs

/-- A view the rewritten tree stores is one the old tree stored, or one that
    the replacement stores and the hole did not (`Q`). -/
theorem NSE_viewIn' {n n' T T' : Val} (hr : Repl n n' T T') {Q : Ty → Val → Prop} :
    ∀ {τ s : Ty} {v : Val}, WFv τ T →
      (∀ τ0, WFv τ0 n → ∀ s v, ViewIn τ0 n' s v → ViewIn τ0 n s v ∨ Q s v) →
      ViewIn τ T' s v → ViewIn τ T s v ∨ Q s v := by
  induction hr with
  | here => intro τ s v hw h hin; exact h τ hw s v hin
  | @elem t c d pre post e e' _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | node hes =>
      cases hin with
      | child hx hin' =>
        rcases List.mem_append.mp hx with hx | hx
        · exact Or.inl (ViewIn.child (List.mem_append_left _ hx) hin')
        · rcases List.mem_cons.mp hx with rfl | hx
          · rcases ih (hes e (List.mem_append_right _ (List.mem_cons_self ..))) h hin' with h1 | h1
            · exact Or.inl (ViewIn.child (List.mem_append_right _ (List.mem_cons_self ..)) h1)
            · exact Or.inr h1
          · exact Or.inl (ViewIn.child (List.mem_append_right _ (List.mem_cons_of_mem _ hx)) hin')
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | fst _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | pair ha hb =>
      cases hin with
      | fst hin' => exact (ih ha h hin').imp ViewIn.fst id
      | snd hin' => exact Or.inl (ViewIn.snd hin')
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | snd _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | pair ha hb =>
      cases hin with
      | fst hin' => exact Or.inl (ViewIn.fst hin')
      | snd hin' => exact (ih hb h hin').imp ViewIn.snd id
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inl _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | inl ha => cases hin with | inl hin' => exact (ih ha h hin').imp ViewIn.inl id
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inr _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | inr ha => cases hin with | inr hin' => exact (ih ha h hin').imp ViewIn.inr id
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | pkg _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | pkg ha => cases hin with | pkg hin' hqv => exact (ih ha h hin').imp (fun x => ViewIn.pkg x hqv) id
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu

/-- A view lying in an owned tree is not valid through that tree's owner
    but through a share of it (`viewAt_not_self`, of a part). -/
theorem viewAt_not_self' {m : Mem} {x : Var} {T : Val} (hT : m.st x = some ⟨true, some T⟩)
    (hsf : SelfFree T) {s : Ty} {d o l : Nat} (hs : Sub (.view d o l) T) {k : Kind}
    (hks : k.viaPay ≠ true) (ha : ViewAt m ⟨x, k⟩ d o l s) : False := by
  obtain ⟨c, es, _, hla, _, _⟩ := ha
  obtain ⟨n0, hr, hk⟩ := hla.root hks
  have ht := rootNode_own hT hr
  exact hsf d o l hs s c es (hk.sub.trans ht.sub)

/-- A view valid through a bound root stays valid when only the owner `o`'s
    tree changes, staying owned, the blocks as they were: through a root
    other than `o` (`keep_notx`), or through a share of `o`; a view that
    lies in `o`'s old tree is valid through `o` only so (`SelfFree`).
    AGORA-1158: none is through a share of `o`, which the change may drop. -/
theorem keepV {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1) (hanch : RootbAnch Γ1 F)
    {o : Var} (hoF : o ∉ F) {T : Val} (hT : m1.st o = some ⟨true, some T⟩)
    (hst : ∀ v, v ≠ o → m'.st v = m1.st v) {T' : Val} (hT' : m'.st o = some ⟨true, some T'⟩)
    (hblk : m'.blk = m1.blk) {dep : Dep} (hr : ∃ Er, Γ1 dep.root = some Er ∧ Er.mode.isRoot = true)
    {s : Ty} {d0 o0 l0 : Nat} (ha : ViewAt m1 dep d0 o0 l0 s)
    (hin : dep.root = o → dep.kind.viaPay ≠ true → Sub (.view d0 o0 l0) T)
    (hsh : dep.root = o → dep.kind.viaPay ≠ true) (hsf : SelfFree T) : ViewAt m' dep d0 o0 l0 s := by
  obtain ⟨r, k⟩ := dep
  by_cases hro : r = o
  · subst hro
    exact (viewAt_not_self' hT hsf (hin rfl (hsh rfl)) (hsh rfl) ha).elim
  · exact (keep_notx hi hanch hoF hst hr hro (BlkLe.of_eq hblk)).1 d0 o0 l0 s ha

/-- What a value is valid through: its memory dependencies alone; what it
    captures by name stays held where it was (AGORA-901). -/
theorem Pushed.mem {m1 : Mem} {Γ1 : Ctx} {t : Ty} {v : Val} {D : List Dep} (h : Pushed m1 Γ1 t v D) :
    PushedN m1 Γ1 t v (memDeps D) D :=
  ⟨h.wf, h.vs.memDeps, h.nd, h.al, h.dis, fun r hr => h.root r (by
      obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr; exact List.mem_map_of_mem (List.mem_filter.mp hd).1), h.sf,
    h.nin, h.pk, fun d hd => h.nok d (List.mem_filter.mp hd).1, h.sh,
    h.np, fun hc => h.pf fun d hd => hc d (List.mem_filter.mpr ⟨List.mem_filter.mpr ⟨(List.mem_filter.mp hd).1,
      (List.mem_filter.mp hd).2⟩, (List.mem_filter.mp hd).2⟩)⟩

/-- AGORA-901: a view a pushed value holds reads memory, no fresh address,
    and through clean roots only no package holds it. -/
theorem PushedN.view_free {m1 : Mem} {Γ1 : Ctx} (hi : MInv m1 Γ1) {t : Ty} {v : Val} {D N : List Dep}
    (h : PushedN m1 Γ1 t v D N) {i o l : Nat} (hv : Sub (.view i o l) v) :
    CleanDeps Γ1 D → PkgFreeId m1 i ∧ ¬ FreshAddr m1 i := fun hc => by
  refine ⟨h.pf hc i o l hv, fun ⟨h1, h2⟩ => ?_⟩
  obtain ⟨s, hin⟩ := h.wf.viewIn hv
  obtain ⟨d0, o0, l0, hvv, hvo⟩ := h.vs s _ hin
  cases hvv
  rcases viewOr_home hi.heap hvo with ⟨r, U, hU, hiU⟩ | hp
  · exact h1 r U hU hiU
  · exact h2 hp

theorem PushedN.fresh {m1 : Mem} {Γ1 : Ctx} {t : Ty} {v : Val} {D N : List Dep} (h : PushedN m1 Γ1 t v D N) :
    ∀ i ∈ v.ids, FreshAddr m1 i := fun i hi' => ⟨fun r U hU hiU => h.dis r U hU i hi' hiU, h.np i hi'⟩

/-! ### AGORA-901: what the borrow names after a store through it -/

/-- AGORA-901: **what the borrow names after a store of views through it** no
    package holds: its node (`PkgFreeId.of_repl`), and that node's views, the
    old node's (through what it held) or the stored values' (through `D`,
    `hvf`). -/
theorem MInv.editBV_names {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1) {x : Var}
    {Ex : Entry} (hx : Γ1 x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true) {op : Edit}
    (hthru : ThruOK Γ1 F op Ex.ty Ex.path) {c : Nat} (hxs : m1.st x = some ⟨false, some (.href c)⟩)
    {o : Var} {T T' : Val} {t : Ty} {d d' : Nat} {es es' : List Val}
    (hT0 : m1.st o = some ⟨true, some T⟩) (hst : ∀ w, w ≠ o → m'.st w = m1.st w)
    (hT' : m'.st o = some ⟨true, some T'⟩) (hr : Repl (.node t c d es) (.node t c d' es') T T')
    (hes : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i) {D : List Dep}
    (hvf : ∀ i o l, Sub (.view i o l) (.node t c d' es') → Sub (.view i o l) (.node t c d es) ∨
      (CleanDeps Γ1 D → PkgFreeId m1 i ∧ ¬ FreshAddr m1 i)) :
    PkgFreeIn T c ∧ ∀ i, PkgNames m' Γ1 { Ex with held := Ex.held ++ D } (.href c) i → PkgFreeId m' i := by
  have hf0 := hi.thru_free hx hmx hl hthru hxs
  have hfree : PkgFreeIn T c := hf0 o T hT0
  have hcT : c ∈ T.ids := hr.sub.ids c (by simp [Val.ids])
  have hnf : ¬ FreshAddr m1 c := fun ⟨h1, _⟩ => h1 o T hT0 hcT
  have htr : ∀ i, ¬ FreshAddr m1 i → PkgFreeId m1 i → PkgFreeId m' i := fun i hn h =>
    PkgFreeId.of_repl hst hT0 hT' hr hfree hes hn h
  have hos : Ex.mode.ownSlot = false := by rw [hmx]; rfl
  -- the old node's views, through what the borrow held
  have hold : CleanDeps Γ1 Ex.held → ∀ i o l, Sub (.view i o l) (.node t c d es) → PkgFreeId m' i := by
    intro hc i o' l hv
    have hn0 : PkgNames m1 Γ1 Ex (.href c) i :=
      Or.inr (Or.inr (Or.inl ⟨Or.inl hmx, hc, c, o, T, t, d, es, Or.inl (.refl _), hT0, hr.sub, o', l, hv⟩))
    exact htr i (fun hfa => by
      rcases hi.named_home hx (Or.inl hl) hxs hn0 with ⟨r, U, hU, hiU⟩ | hp
      · exact hfa.1 r U hU hiU
      · exact hfa.2 hp) (hi.pkgFree x Ex false _ hx (Or.inl hl) hxs i hn0)
  refine ⟨hfree, fun i hn => ?_⟩
  rcases hn with ⟨_, _, ⟨c', hb, rfl⟩ | ⟨o', l, h⟩⟩ | ⟨_, _, o', l, hb⟩ |
      ⟨_, hc, c', r, U, t1, d1, es1, hb | ⟨_, _, hb⟩, hU, hsU, o', l, hv⟩ | ⟨h, _⟩
  · obtain rfl := hb.href_eq
    exact htr _ hnf hf0
  · cases h
  · cases hb
  rotate_left
  · cases hb
  rotate_left
  · obtain rfl := hb.href_eq
    by_cases hro : r = o
    · subst hro
      rw [hT'] at hU; cases hU
      have hnd := hi.heap.nodup r T hT0
      have hn0 : ∀ {N : Val}, Sub N T → c' ∈ N.head → N = .node t c' d es := fun hN hh =>
        sub_unique hnd hN hr.sub hh (by simp [Val.head])
      have hnew : Sub (.view i o' l) (.node t c' d' es') → PkgFreeId m' i := fun hv' => by
        rcases hvf i o' l hv' with h1 | h1
        · exact hold hc.left i o' l h1
        · obtain ⟨h2, h3⟩ := h1 hc.right; exact htr i h3 h2
      rcases NSE_sub hr hsU with h1 | h1 | ⟨P0, hP0, hrP⟩
      · rcases h1.cases' with h2 | ⟨e', hc', hs'⟩
        · cases h2; exact hnew hv
        · cases hc' with
          | elem he =>
            rcases hes _ he with hold' | hfr
            · exact (head_not_below (hr.sub.nodup hnd) (Child.elem hold') hs' (i := c')
                (by simp [Val.head]) (by simp [Val.head])).elim
            · exact (hnf (hfr c' (hs'.ids c' (by simp [Val.ids])))).elim
      · rw [hn0 h1 (by simp [Val.head])] at hv; exact hold hc.left i o' l hv
      · obtain ⟨t0, d0, es0, rfl⟩ := hrP.node_inv
        rw [hn0 hP0 (by simp [Val.head])] at hrP
        rcases hrP.views (fun _ _ _ h => by cases h) hv with h2 | h2
        · exact hold hc.left i o' l h2
        · exact hnew h2
    · rw [hst r hro] at hU
      exact (hi.heap.disj r o U T hro hU hT0 c' (hsU.ids c' (by simp [Val.ids])) hcT).elim
  · rw [hmx] at h; cases h

/-! ### The owner's change -/

/-- AGORA-901: what a value stored through the borrow `E` captures by name,
    the borrow holds, and so does each memory root of its path whose type
    holds views (each owner the value may land in). -/
def NamesHeld (Γ : Ctx) (E : Entry) (v : Val) : Prop :=
  ∀ cc ∈ v.names, (⟨cc.1, .name cc.2.1.bound cc.2.2⟩ : Dep) ∈ E.held ∧
    ∀ r ∈ roots (memDeps E.path), (argE Γ r).ty.holdsView = true →
      (⟨cc.1, .name cc.2.1.bound cc.2.2⟩ : Dep) ∈ (argE Γ r).held

/-- A value whose type holds no closure captures nothing by name. -/
theorem NamesHeld.of_noFn {Γ : Ctx} {E : Entry} {t : Ty} {v : Val} (hw : WFv t v) (hf : t.hasFn = false) :
    NamesHeld Γ E v := fun cc hcc => by rw [hw.names_nil_fn hf] at hcc; cases hcc

/-- A node whose elements are among another's captures by name what that
    one does (AGORA-898: a truncation or a move-out keeps only old elements). -/
theorem node_names_sub {t : Ty} {c d d' : Nat} {es es' : List Val} (h : ∀ e ∈ es', e ∈ es) :
    ∀ x ∈ (Val.node t c d' es').names, x ∈ (Val.node t c d es).names := by
  intro x hx
  simp only [Val.names] at hx
  obtain ⟨e, he, hxe⟩ := namesL_mem hx
  exact names_elem (h e he) x hxe

/-- The owner's new slot, when the change lands in its tree by `.drop` and
    may store views: the tree is well-formed at its type, its views are the
    old tree's, valid through what the owner held, or the stored values',
    valid through `D` (`NSE_viewIn'`, `keepV`), what it captures by name is
    the old tree's or what the owner holds (`hnN`), its packages are the old
    tree's or the new node's (`hpkN`), and none of them holds the rewritten
    node (AGORA-901, `hfree`: no package's environment holds what a clean
    borrow reaches); and the owner, made by no `letd`, holds `D` too. -/
theorem NewSlot.editV {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {o : Var} {Eo : Entry} (ho : Γ1 o = some Eo) (hoF : o ∉ F)
    (hmo : Eo.mode = .own) (hdb : Eo.dbind = false) (hEv : Eo.ty.holdsView = true)
    {T T' : Val} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hT : m1.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hst : ∀ v, v ≠ o → m'.st v = m1.st v)
    (hnN : ∀ cc ∈ (Val.node t c d' es').names, cc ∈ (Val.node t c d es).names ∨
      (⟨cc.1, .name cc.2.1.bound cc.2.2⟩ : Dep) ∈ Eo.held)
    (hpkN : PkgsOK (.node t c d' es')) (hfree : PkgFreeIn T c)
    {D : List Dep} (hoD : o ∉ roots D) (hDn : ∀ d ∈ D, d.kind.isName = false)
    (hDr : ∀ r ∈ roots D, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true)
    (hr : Repl (.node t c d es) (.node t c d' es') T T') (hw' : WFv (.vec t) (.node t c d' es'))
    (hnew : ∀ s w, ViewIn (.vec t) (.node t c d' es') s w → ViewIn (.vec t) (.node t c d es) s w ∨
      ∃ d0 o0 l0, w = .view d0 o0 l0 ∧ ((∃ dep ∈ D, ViewAt m1 dep d0 o0 l0 s) ∨ SViewAt m1 d0 o0 l0 s))
    (hblk : m'.blk = m1.blk) (hsh' : SharesOK m' (.vec t) (.node t c d' es')) (hno : NoHeld Γ1 o)
    {e : Eff} (hnn : e ≠ .none) :
    NewSlot m' (A2.kill e true o Γ1) o Eo (some ((killE e true o Eo).hold D)) := by
  have hos : Eo.mode.ownSlot = true := by rw [hmo]; rfl
  obtain ⟨sl0, hsl0, hok0, hs0⟩ := hi.slot o Eo ho
  rw [hT] at hsl0; cases hsl0
  obtain ⟨_, hown0, _⟩ := hs0
  obtain ⟨howning, hwf0, hlv0⟩ := hown0 rfl
  have hwT : WFv Eo.ty T := hwf0 T rfl
  have hnint : Eo.ty ≠ .int := fun h => by rw [h] at howning; cases howning
  have hvd : Eo.vdeps = Eo.held := by simp [Entry.vdeps, hos]
  have hoh : ownHeld true Eo.ty D = D := ownHeld_views true hEv D
  -- the rewritten tree: well-formed, and its views are the old tree's or the stored values'
  have hwT' : WFv Eo.ty T' := NSE_wf hr hwT (fun τ0 h0 => h0.node_hole hw')
  have hvin : ∀ s w, ViewIn Eo.ty T' s w → ViewIn Eo.ty T s w ∨
      ∃ d0 o0 l0, w = .view d0 o0 l0 ∧ ((∃ dep ∈ D, ViewAt m1 dep d0 o0 l0 s) ∨ SViewAt m1 d0 o0 l0 s) := fun s w hin =>
    NSE_viewIn' hr hwT (fun τ0 h0 s w hin => by
      rw [← ViewIn.undtor_iff, h0.node_ty] at hin; rw [← ViewIn.undtor_iff, h0.node_ty]; exact hnew s w hin) hin
  have hlive : (killE e true o Eo).live = true → Eo.live = true := fun h => by
    rw [killE_live] at h; simp only [Bool.and_eq_true] at h; exact h.1
  -- the views of the live owner stay valid (`keepV`)
  have hviews : (killE e true o Eo).live = true → ViewsOK m' Eo.ty T' (Eo.held ++ D) := by
    intro hl'
    have hl := hlive hl'
    -- AGORA-1179: the owner lives on, so its tree views none of itself
    have hsf : SelfFree T := hi.selfOwn_killE ho hT hnn (Or.inl hl')
    obtain ⟨T1, hT1, hv1⟩ := hlv0 hl
    cases hT1
    intro s w hin
    rcases hvin s w hin with hin0 | ⟨d0, o0, l0, rfl, ⟨dep, hd, ha⟩ | hsv⟩
    rotate_right
    · exact ⟨d0, o0, l0, rfl, .inr (by sview_keep hsv)⟩
    · obtain ⟨d0, o0, l0, rfl, hvo⟩ := hv1 s w hin0
      rcases hvo.symm with hsv | ⟨dep, hd, ha⟩
      · exact ⟨d0, o0, l0, rfl, .inr (by sview_keep hsv)⟩
      exact ⟨d0, o0, l0, rfl, .inl ⟨dep, List.mem_append_left _ hd,
        keepV hi hanch hoF hT hst hT' hblk (wf_held hi ho hl hnint dep.root (List.mem_map_of_mem hd)) ha
          (fun _ _ => hin0.sub) (fun h hks => by
            rcases Kind.viaPay_cases hks with hk | hk
            · exact hi.noSelf.noSelfDep o Eo ho hl (Or.inl hnint) dep (List.mem_append_right _ hd)
                (by obtain ⟨_, _, _, hla, _⟩ := ha; exact hla.notName) (by rw [hk]; decide) h
            · exact killE_live_own_held hl' hnn (Or.inl hnint) dep hd hk h) hsf⟩⟩
    · refine ⟨d0, o0, l0, rfl, .inl ⟨dep, List.mem_append_right _ hd,
        keepV hi hanch hoF hT hst hT' hblk (hDr dep.root (List.mem_map_of_mem hd)) ha (fun h => ?_)
          (fun h _ => absurd (by rw [← h]; exact List.mem_map_of_mem hd) hoD) hsf⟩⟩
      exact absurd (by rw [← h]; exact List.mem_map_of_mem hd) hoD
  have hdb' : ((killE e true o Eo).hold D).dbind = false := by rw [Entry.hold_dbind, killE_dbind, hdb]
  have hm' : ((killE e true o Eo).hold D).mode = .own := by rw [Entry.hold_mode, killE_mode, hmo]
  have ht' : ((killE e true o Eo).hold D).ty = Eo.ty := by rw [Entry.hold_ty, killE_ty]
  refine ⟨⟨true, some T'⟩, hT', by rw [ht']; exact hok0,
    SlotOK0.slotOK ⟨by rw [hm']; rfl, fun _ => ⟨by rw [ht']; exact howning, fun U hU => ?_, fun hl' => ⟨T', rfl, ?_⟩⟩,
      fun h => by rw [hm'] at h; cases h⟩,
    by rw [Entry.hold_mode, killE_mode], fun hl' _ r hr' => ?_, ht', fun hl' _ => ?_, fun hl' U hU => ?_,
    fun U hU => ?_, fun h => absurd (h.symm.trans hdb') (by decide), fun h => ?_,
    fun h => absurd (h.symm.trans hdb') (by decide), fun h => absurd (h.symm.trans hdb') (by decide), ?_,
    FreshE.of_ownSlot (by simpa [killE_mode] using hos),
    NoPkgS.of_wfv fun U hU => by cases hU; rw [ht']; exact hwT', fun hl' hn' dd hdd hnm => ?_⟩
  · cases hU; rw [ht']; exact hwT'
  · -- the views of the live owner
    rw [Entry.hold_live] at hl'
    rw [ht', Entry.hold_held, killE_held, killE_ty, hoh]
    exact hviews hl'
  · -- its roots are bound
    simp only [Entry.hold_live] at hl'
    rw [Entry.hold_vdeps, killE_vdeps, killE_ty, hoh] at hr'
    simp only [roots, List.map_append, List.mem_append] at hr'
    obtain ⟨Er, hEr, hro⟩ : ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true := by
      rcases hr' with hr' | hr'
      · exact hi.wf o Eo ho (hlive hl') (Or.inl hnint) r hr'
      · exact hDr r hr'
    by_cases hrx : r = o
    · exact Or.inl ⟨hrx, by simp only [Entry.hold_mode, killE_mode, hmo]; rfl⟩
    · exact Or.inr ⟨hrx, kill_root hEr hro⟩
  · -- what it holds by name: what it held, not itself, which would then hold nothing
    simp only [Entry.hold_live] at hl'
    have hl := hlive hl'
    have hN := hi.names o Eo ho hl (Or.inl hnint)
    intro dd hdd b t0 hk
    rw [Entry.hold_vdeps, killE_vdeps] at hdd
    rcases List.mem_append.mp hdd with hdd | hdd
    · obtain ⟨Er, hEr, hlr, hhr, htr, hor, hcr⟩ := hN dd hdd b t0 hk
      by_cases hro : dd.root = o
      · rw [hro, ho] at hEr; cases hEr
        rw [hvd, hhr] at hdd; cases hdd
      · exact ⟨Er, by rw [upd_ne _ _ hro]; simp [A2.kill, hEr, killE_nil (root_vdeps hor hhr)],
          hlr, hhr, htr, hor, hcr⟩
    · have := hDn dd (ownHeld_sub _ _ _ hdd); rw [hk] at this; cases this
  · -- what the new tree captures by name, the old one did (`Repl.names_split`)
    cases hU
    simp only [Entry.hold_live] at hl'
    have hN0 := hi.held o Eo ⟨true, some T⟩ T ho (hlive hl') hT rfl
    obtain ⟨A, B, h1, h2⟩ := hr.names_split
    simp only [Entry.hold_held, killE_held]
    intro cc hcc
    rw [h2] at hcc
    apply List.mem_append_left
    simp only [List.mem_append] at hcc
    rcases hcc with (h | h) | h
    · exact hN0 cc (by rw [h1]; simp [h])
    · rcases hnN cc h with h' | h'
      · exact hN0 cc (by rw [h1]; simp [h'])
      · exact h'
    · exact hN0 cc (by rw [h1]; simp [h])
  · -- its packages: the old tree's, or an ancestor of the hole, capturing fewer names
    cases hU
    have hpk := hi.pkgs o ⟨true, some T⟩ T hT rfl
    intro fs te ms e cs hs
    rcases NSE_sub hr hs with h | h | ⟨P0, h0, h1⟩
    · exact hpkN fs te ms e cs h
    · exact hpk fs te ms e cs h
    · -- AGORA-901: no package of the tree holds the rewritten node (`hfree`)
      cases h1 with
      | pkg hr1 =>
        rename_i a
        exact absurd rfl (hfree fs te ms a cs h0 t c d es hr1.sub).1
  · -- only a binding `letd` made may run a destructor
    rw [Entry.hold_dtor, killE_dtor] at h; rw [Entry.hold_dbind, killE_dbind]; exact hi.wf.arm o Eo ho h
  · -- A3.1: its shares are the old tree's or the new node's, and the blocks are as they were
    intro _ U hU
    cases hU
    rw [ht']
    exact SharesOK.repl hsh' hr hwT ((hi.shares o Eo ⟨true, some T⟩ T ho hT rfl rfl).of_blk hblk)
  · -- AGORA-1077: it reaches itself through nothing, `D` being rooted at
    -- no binding a borrowed parameter reaches `o` from
    rw [Entry.hold_live] at hl'; rw [ht'] at hn'
    rw [Entry.hold_vdeps, killE_vdeps] at hdd
    intro hko
    refine NoReachX.le (ReachLe.kill _ _ _ _) ?_
    rcases List.mem_append.mp hdd with hdd | hdd
    · exact noSelf_old hi.noSelf ho (hlive hl') (Or.inl hn') hdd hnm hko
    · have hdD := ownHeld_sub _ _ _ hdd
      exact ⟨fun he => hoD (he ▸ List.mem_map_of_mem (f := Dep.root) hdD),
        NoHeld.noReach hanch hoF hno dd.root⟩

/-- AGORA-2256: two fields apart share no address. -/
theorem fieldAt_disj : ∀ {p q : List Bool} {T v w : Val} {a : Nat}, T.ids.Nodup → fieldAt p T = some v →
    fieldAt q T = some w → apart p q = true → a ∈ v.ids → a ∈ w.ids → False
  | [], _, _, _, _, _, _, _, _, h, _, _ => by simp [apart] at h
  | _ :: _, [], _, _, _, _, _, _, _, h, _, _ => by simp [apart] at h
  | b :: p, b' :: q, T, v, w, a, hnd, hv, hw, hpq, hav, haw => by
    obtain ⟨u, z, rfl, hv'⟩ := fieldAt_cons hv
    rw [ids_pair, List.nodup_append] at hnd
    obtain ⟨hu, hz, hdis⟩ := hnd
    have hv2 := (fieldAt_sub hv').ids a hav
    cases b <;> cases b'
    · exact fieldAt_disj (p := p) (q := q) hu hv' hw (by simpa [apart] using hpq) hav haw
    · exact hdis a hv2 a ((fieldAt_sub (p := q) (t := z) hw).ids a haw) rfl
    · exact hdis a ((fieldAt_sub (p := q) (t := u) hw).ids a haw) a hv2 rfl
    · exact fieldAt_disj (p := p) (q := q) hz hv' hw (by simpa [apart] using hpq) hav haw

/-- The owner's change by `.drop`, storing views: one node of its tree
    rewritten in place (`MInv.change`, with `NewSlot.editV`); its elements
    hold views, so the `.drop` ends the borrows of its handle too, and spares
    only what holds it by name. -/
theorem MInv.edit_dropV {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {o : Var} {Eo : Entry} (ho : Γ1 o = some Eo) (hoF : o ∉ F)
    (hcan : Eo.mode.ownSlot = true) {e : Eff} (hds : DtorSafe Γ1 e true o) (hhs : HeldSpared Γ1 e true o) (hdb : Eo.dbind = false)
    (hEv : Eo.ty.holdsView = true) {T T' : Val} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hT : m1.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hst : ∀ v, v ≠ o → m'.st v = m1.st v) (hheap : HeapOK m') (hsfT' : SelfFree T → SelfFree T')
    (hnv : m'.nv = m1.nv)
    (hnN : ∀ cc ∈ (Val.node t c d' es').names, cc ∈ (Val.node t c d es).names ∨
      (⟨cc.1, .name cc.2.1.bound cc.2.2⟩ : Dep) ∈ Eo.held)
    (hpkN : PkgsOK (.node t c d' es')) {D : List Dep} (hoD : o ∉ roots D)
    (hDn : ∀ d ∈ D, d.kind.isName = false)
    (hDr : ∀ r ∈ roots D, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true)
    (hr : Repl (.node t c d es) (.node t c d' es') T T') (hw' : WFv (.vec t) (.node t c d' es'))
    (hnew : ∀ s w, ViewIn (.vec t) (.node t c d' es') s w → ViewIn (.vec t) (.node t c d es) s w ∨
      ∃ d0 o0 l0, w = .view d0 o0 l0 ∧ ((∃ dep ∈ D, ViewAt m1 dep d0 o0 l0 s) ∨ SViewAt m1 d0 o0 l0 s))
    (hblk : m'.blk = m1.blk) (hsh' : SharesOK m' (.vec t) (.node t c d' es'))
    (hfree : PkgFreeIn T c) (hes : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i)
    (hvf : ∀ i o l, Sub (.view i o l) (.node t c d' es') → Sub (.view i o l) (.node t c d es) ∨
      (CleanDeps Γ1 D → PkgFreeId m1 i ∧ ¬ FreshAddr m1 i))
    -- (AGORA-1408: the node's buffer kept, or a fresh one)
    (hd' : d' = d ∨ FreshAddr m1 d')
    (he : e = .drop ∨ ∃ p v, e = .dropFld [p] ∧ fieldAt p T = some v ∧ Sub (.node t c d es) v) :
    MInv m' (A2.holdOn [o] D (A2.kill e true o Γ1)) := by
  have hmo : Eo.mode = .own := by
    cases hm : Eo.mode with
    | own => rfl
    | inout b => exact absurd hm (hi.noInout o Eo b ho)
    | _ => rw [hm] at hcan; first | cases hcan | exact absurd hm (hi.noRegion o Eo ho)
  have hnr : e ≠ .replace := by rcases he with rfl | ⟨_, _, rfl, _⟩ <;> simp
  have hnn : e ≠ .none := by rcases he with rfl | ⟨_, _, rfl, _⟩ <;> simp
  have hc : c ∈ (Val.node t c d es).ids := by simp
  -- (AGORA-2256: a field whose loans live on is apart from the changed one)
  have hap : ∀ q, e.kills true (.fld q) = false → ∃ p v, fieldAt p T = some v ∧ Sub (.node t c d es) v ∧
      apart p q = true := by
    intro q hk
    rcases he with rfl | ⟨p, v, rfl, hv, hs⟩
    · simp [Eff.kills] at hk
    · exact ⟨p, v, hv, hs, by simpa [Eff.kills] using hk⟩
  have hkeep : ∀ k, Eff.kills e true k = false → VKeep m1 m' ⟨o, k⟩ ∧ HKeep m1 m' ⟨o, k⟩ := by
    intro k hk
    cases k with
    | name b t => exact ⟨vkeep_name _ _ _ _ _, hkeep_name _ _ _ _ _⟩
    | fld q =>
      obtain ⟨p, v, hv, hs, hpq⟩ := hap q hk
      have hq := (repl_fieldAt hc hr (hi.heap.nodup o T hT) hv hs).2 q hpq
      exact ⟨vkeepFld hT hT' hq, hkeepFld hT hT' hq⟩
    | _ => rcases he with rfl | ⟨_, _, rfl, _⟩ <;> simp [Eff.kills] at hk
  have h := hi.change hanch ho hoF (hmn_of_ne_replace true hnr o) hhs (by rw [hmo]; simp) hst hheap
    hnv (fun k hk _ => hkeep k hk) (NewSlot.editV hi hanch ho hoF hmo hdb hEv hT hT' hst hnN hpkN hfree hoD hDn hDr hr hw' hnew hblk hsh' (hhs.noHeld (by rcases he with rfl | ⟨_, _, rfl, _⟩ <;> exact ⟨rfl, rfl⟩)) hnn)
    hds (fun h => by cases h) (fun h => by cases h)
    (fun _ _ _ _ _ hhv => absurd hEv (by rw [hhv]; decide))
    (PkgKeep.of_repl hi hanch ho hoF hT hT' hst hr hfree hes (Or.inr ⟨⟨by rcases he with rfl | ⟨_, _, rfl, _⟩ <;> rfl, by rcases he with rfl | ⟨_, _, rfl, _⟩ <;> rfl,
        by rcases he with rfl | ⟨_, _, rfl, _⟩ <;> rfl, by rcases he with rfl | ⟨_, _, rfl, _⟩ <;> exact fun _ => rfl,
        fun q v0 hk hq hcv => by
          obtain ⟨p, v, hv, hs, hpq⟩ := hap q hk
          exact fieldAt_disj (hi.heap.nodup o T hT) hv hq hpq (hs.ids c hc) hcv⟩, hd'⟩)
      (fun Ex' o' w hx' hl' hs i hn => by
        simp only [Option.some.injEq] at hx'; subst hx'
        rw [hT'] at hs; cases hs
        have hos : Eo.mode.ownSlot = true := by rw [hmo]; rfl
        obtain ⟨hc, o2, l, hv⟩ := PkgNames.own (E := (killE e true o Eo).hold D)
          (by rw [Entry.hold_mode, killE_mode]; exact hos) hn
        rw [Entry.hold_held, killE_held, killE_ty, ownHeld_views true hEv] at hc
        have hl0 : Alive Eo := (show Alive (killE e true o Eo) from hl').of_killE
        have hold : Sub (.view i o2 l) T → PkgFreeId m1 i ∧ ¬ FreshAddr m1 i := fun hv0 => by
          have hn0 : PkgNames m1 Γ1 Eo T i := Or.inr (Or.inr (Or.inr ⟨hos, hc.left, o2, l, hv0⟩))
          refine ⟨hi.pkgFree o Eo true T ho hl0 hT i hn0, fun ⟨h1, h2⟩ => ?_⟩
          rcases hi.named_home ho hl0 hT hn0 with ⟨r, U, hU, hiU⟩ | hp
          · exact h1 r U hU hiU
          · exact h2 hp
        rcases hr.views (fun _ _ _ h => by cases h) hv with h | h
        · exact hold h
        · rcases hvf i o2 l h with h' | h'
          · exact hold (h'.trans hr.sub)
          · exact h' hc.right))
    (fun T0 hT0 ho' => by
      rw [hT'] at hT0; cases hT0
      refine hsfT' (hi.selfOwn_killE (e := e) (hv := true) ho hT hnn ?_)
      rcases ho' with ⟨hl', _⟩ | hdb
      · rw [Entry.hold_live] at hl'; exact Or.inl hl'
      · rw [Entry.hold_dbind, killE_dbind] at hdb; exact Or.inr hdb)
    hblk
  have heq : upd (A2.kill e true o Γ1) o (some ((killE e true o Eo).hold D)) =
      A2.holdOn [o] D (A2.kill e true o Γ1) := by
    funext v
    by_cases hv : v = o
    · subst hv; simp [upd, A2.holdOn, A2.kill, ho]
    · rw [upd_ne _ _ hv]
      cases hE : A2.kill e true o Γ1 v with
      | none => rw [holdOn_none hE]
      | some E => rw [holdOn_some hE, ite_eq_right (by simpa using hv)]
  rw [heq] at h; exact h

/-- The owner's change by `.realloc`, storing views: a push through a copy
    of the handle of a root of the borrow's own type is the root's own push
    (`push_grow`), and the root holds what was pushed. -/
theorem MInv.edit_growV {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {o : Var} {Eo : Entry} (ho : Γ1 o = some Eo) (hl : Eo.live = true)
    (hoF : o ∉ F) (hcan : canDo Eo.mode .realloc) {t : Ty} (hty : Eo.ty = .vec t)
    (hhv : t.holdsView = true) (hds : DtorSafe Γ1 .realloc true o) (hhs : HeldSpared Γ1 .realloc true o)
    (_hdb : Eo.dbind = false)
    {t' : Ty} {c d : Nat} {es : List Val} (hT : m1.st o = some ⟨true, some (.node t' c d es)⟩)
    {v : Val} {D N : List Dep} (hp : PushedN m1 Γ1 t v D N) (hoD : o ∉ roots D) {d' : Nat} {A' : Nat → Bool}
    {N' : Nat} (hre : (d' = d ∧ A' = m1.alloc ∧ N' = m1.nid) ∨
      (d' = m1.nid ∧ A' = upd (upd m1.alloc d false) m1.nid true ∧ N' = m1.nid + 1))
    (hnin : NamesIn v (Eo.held ++ D)) (hof : OwnFree o Eo) :
    MInv ({ m1 with alloc := A', nid := N' }.set o ⟨true, some (.node t' c d' (es ++ [v]))⟩)
      (A2.holdOn [o] D (A2.kill .realloc true o Γ1)) := by
  have hmo : Eo.mode = .own := by
    rcases hcan with h | ⟨b, h, _⟩
    · exact h
    · exact absurd h (hi.noInout o Eo b ho)
  have h := push_growN hi hanch ho hl hcan hoF hty hT hp hoD (fun h => by rw [hhv] at h; cases h) hre
    (by rw [hhv]; exact hds) (by rw [hhv]; exact hhs) hnin hof (hf := Eo.heldFresh && !Eo.ty.holdsView)
  rw [hhv] at h
  have hanch2 : RootbAnch (A2.setE (A2.kill .realloc true o Γ1) o { Eo with held := Eo.held ++ D, heldFresh := Eo.heldFresh && !Eo.ty.holdsView }) F :=
    fun p Ep hp hm => by
      by_cases hpo : p = o
      · subst hpo; simp only [A2.setE, upd_same, Option.some.injEq] at hp; subst hp
        rw [hmo] at hm; cases hm
      · simp only [A2.setE, upd_ne _ _ hpo] at hp; exact hanch.kill _ _ _ p Ep hp hm
  have h2 := h.kill_more hanch2 hoF (by decide : Eff.realloc ≠ .replace) true
    ((hhs.of_kill _ _ _).of_setE (by rw [hmo]; simp))
  have hEv : Eo.ty.holdsView = true := by rw [hty]; exact hhv
  have hhold : ({ Eo with held := Eo.held ++ D, heldFresh := Eo.heldFresh && !Eo.ty.holdsView } : Entry) = Eo.hold D := by
    simp [Entry.hold, ownHeld_views true hEv D]
  have heq : A2.kill .realloc true o (A2.setE (A2.kill .realloc true o Γ1) o { Eo with held := Eo.held ++ D, heldFresh := Eo.heldFresh && !Eo.ty.holdsView }) =
      A2.holdOn [o] D (A2.kill .realloc true o Γ1) := by
    funext w
    by_cases hw : w = o
    · subst hw; simp [A2.setE, A2.kill, A2.holdOn, ho, hhold, killE_hold hoD]
    · rw [A2.kill, A2.setE, upd_ne _ _ hw]
      cases hE : Γ1 w with
      | none => simp [A2.kill, A2.holdOn, hE]
      | some E => simp [A2.kill, A2.holdOn, hE, hw, killE_idem]
  rw [heq] at h2; exact h2

/-! ### The other roots, and the borrow -/

/-- Holding more memory, at owners not made by `letd`, keeps the invariant:
    what each one's tree views stays valid through what it held, and more;
    nothing it holds is by name. -/
theorem MInv.holdOn {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {rs : List Var} {D : List Dep}
    (hrs : ∀ v ∈ rs, ∀ E, Γ v = some E → E.mode.ownSlot = true ∧ E.dbind = false)
    (hnm : ∀ d ∈ D, d.kind.isName = false)
    (hroot : ∀ r ∈ roots D, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true)
    (hS : ∀ v ∈ rs, ∀ E, Γ v = some E → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ ownHeld true E.ty D, d.kind.isName = false → (d.kind = .own → d.root ≠ v) → NoReachX Γ v d) :
    MInv m (A2.holdOn rs D Γ) where
  dom v := by rw [holdOn_isSome]; exact hi.dom v
  slot v E' h := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    by_cases hvr : v ∈ rs
    · rw [ite_eq_left hvr]
      obtain ⟨sl, hsl, hok, hs⟩ := hi.slotS v E hE (hi.noDyn v E hE)
      obtain ⟨hos, _⟩ := hrs v hvr E hE
      obtain ⟨h1, h2, _⟩ := hs
      obtain ⟨how, hwf, hlv⟩ := h2 hos
      refine ⟨sl, hsl, hok, SlotOK0.slotOK ⟨h1, fun _ => ⟨how, hwf, fun hl => ?_⟩,
        fun h => by rw [Entry.hold_mode, hos] at h; cases h⟩⟩
      obtain ⟨T, hT, hv⟩ := hlv hl
      exact ⟨T, hT, hv.mono (List.subset_append_left _ _)⟩
    · rw [ite_eq_right hvr]; exact hi.slot v E hE
  heap := hi.heap
  nvSt := hi.nvSt
  noInout v E' b h := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    split <;> exact hi.noInout v E b hE
  noRegion v E' h := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    split <;> exact hi.noRegion v E hE
  noDyn v E' h := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    split <;> exact hi.noDyn v E hE
  wf := hi.wf.holdOn hroot
  noSelf := hi.noSelf.holdOn (fun v hv E hE hm => by
    have := (hrs v hv E hE).1; rw [hm] at this; cases this) hS
  rootbLive p E' h hm := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    by_cases hpr : p ∈ rs
    · rw [ite_eq_left hpr, Entry.hold_mode] at hm
      have := (hrs p hpr E hE).1; rw [hm] at this; cases this
    · rw [ite_eq_right hpr] at hm ⊢; exact hi.rootbLive p E hE hm
  rootbLt p E' h hm := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    by_cases hpr : p ∈ rs
    · rw [ite_eq_left hpr, Entry.hold_mode] at hm
      have := (hrs p hpr E hE).1; rw [hm] at this; cases this
    · rw [ite_eq_right hpr] at hm ⊢; exact hi.rootbLt p E hE hm
  names := hi.names.holdOn hnm
  fresh := hi.fresh.of_le (FreshLe.holdOn _ _ _) (KeepsFrame.holdOn _ _ _)
  held v E' sl T h hl hsl hT := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    by_cases hvr : v ∈ rs
    · rw [ite_eq_left hvr] at hl ⊢
      exact (hi.held v E sl T hE hl hsl hT).mono (List.subset_append_left _ _)
    · rw [ite_eq_right hvr] at hl ⊢; exact hi.held v E sl T hE hl hsl hT
  pkgs := hi.pkgs
  noPkg v E' sl T h hsl hT hfn := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    refine hi.noPkg v E sl T hE hsl hT ?_
    by_cases hvr : v ∈ rs
    · rw [ite_eq_left hvr, Entry.hold_ty] at hfn; exact hfn
    · rw [ite_eq_right hvr] at hfn; exact hfn
  armed v E' sl h hsl := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    by_cases hvr : v ∈ rs
    · rw [ite_eq_left hvr]; intro hd; rw [Entry.hold_dbind, (hrs v hvr E hE).2] at hd; cases hd
    · rw [ite_eq_right hvr]; exact hi.armed v E sl hE hsl
  shares v E' sl T h hsl hown hT := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    have := hi.shares v E sl T hE hsl hown hT
    split <;> exact this
  blocks := hi.blocks
  pkgFree y E' o v hy hl hs i hn := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get hy
    have hcl : CleanLe (A2.holdOn rs D Γ) Γ := CleanLe.of_entries' fun w Ew hw => by
      obtain ⟨E0, h0, rfl⟩ := holdOn_get hw
      refine ⟨E0, h0, by split <;> rfl, fun _ => ⟨by split <;> rfl, fun d hd => ?_⟩⟩
      split
      · exact List.mem_append_left _ (List.mem_filter.mp hd).1
      · exact (List.mem_filter.mp hd).1
    have hn' := hn.mono hcl
    by_cases hyr : y ∈ rs
    · rw [ite_eq_left hyr] at hl hn'
      exact hi.pkgFree y E o v hE hl hs i
        (PkgNames.weaken (E' := E.hold D) rfl (fun _ _ h => h)
          (fun _ h => List.mem_append_left _ (List.mem_filter.mp h).1) hn')
    · rw [ite_eq_right hyr] at hl hn'
      exact hi.pkgFree y E o v hE hl hs i hn'
  selfOwn v E' T h hT ho := by
    obtain ⟨E, hE, rfl⟩ := holdOn_get h
    refine hi.selfOwn v E T hE hT ?_
    split at ho
    · rcases ho with ⟨hl, hof⟩ | hdb
      · exact Or.inl ⟨hl, fun d hd => hof d (List.mem_append_left _ hd)⟩
      · exact Or.inr hdb
    · exact ho

/-- The rest of a change through a borrow that may store a view, once its
    owner's tree is changed and the owner holds what was stored (`hown`):
    every memory root of `x`'s path ends what its effect ends
    (`MInv.killHv_more`; the owner's own kill is absorbed), the others hold
    `D` too (`MInv.holdOn`), and `x` is live again, holding `D` too, valid
    through the dependency that reached the changed node. -/
theorem MInv.editBV_rest {m' : Mem} {Γ1 : Ctx} {F : List Var} (hw : CtxWF Γ1) (hn : NameWF Γ1)
    (hfr : FreshOK Γ1)
    (hanch : RootbAnch Γ1 F) {x : Var} {op : Edit} {Ex : Entry} {t : Ty}
    (hx : Γ1 x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t)
    (hthru : ThruOK Γ1 F op Ex.ty Ex.path) (hnoV : NoHeldV Γ1 Ex.path) {D : List Dep} (hV : ThruV Γ1 op Ex.ty Ex.path D)
    (hDn : ∀ d ∈ D, d.kind.isName = false)
    (hDr : ∀ r ∈ roots D, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true)
    {dep : Dep} (hdep : dep ∈ memDeps Ex.path)
    (hown : MInv m' (A2.holdOn [dep.root] D (A2.kill (op.effAt dep.kind (decide ((argE Γ1 dep.root).ty = Ex.ty)) (argE Γ1 dep.root).rvec)
      (argE Γ1 dep.root).ty.holdsView dep.root Γ1)))
    {c : Nat} (hxs : m'.st x = some ⟨false, some (.href c)⟩) (hhref : HrefAt m' dep c t (Ex.held ++ D))
    (hpf : ∀ i, PkgNames m' Γ1 { Ex with held := Ex.held ++ D } (.href c) i → PkgFreeId m' i) :
    MInv m' (A2.setE (holdThru D Ex.path (killThruV op Ex.ty Ex.path Γ1)) x
      { Ex with held := Ex.held ++ D }) := by
  have hk0 : (op.effAt dep.kind (decide ((argE Γ1 dep.root).ty = Ex.ty)) (argE Γ1 dep.root).rvec, (argE Γ1 dep.root).ty.holdsView,
      dep.root) ∈ thruKills op Γ1 Ex.ty Ex.path := mem_thruKills.mpr ⟨dep, hdep, rfl⟩
  have hdr : dep.root ∈ roots (memDeps Ex.path) := List.mem_map_of_mem hdep
  -- the roots own their slots, were made by no `letd`, and are none of `D`'s
  have hroot : ∀ r ∈ roots (memDeps Ex.path), ∃ Er, Γ1 r = some Er ∧ Er.mode.ownSlot = true ∧
      Er.dbind = false ∧ r ∉ roots D := by
    intro r hr
    obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
    obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
    obtain ⟨_, hdb, hrD⟩ := hV d hd
    have hae : argE Γ1 d.root = Er := by unfold argE; rw [hEr]; rfl
    exact ⟨Er, hEr, hcan.ownSlot, by rw [← hae]; exact hdb, hrD⟩
  have hLD : ∀ k ∈ thruKills op Γ1 Ex.ty Ex.path, k.2.2 ∉ roots D := by
    intro k hk
    obtain ⟨d, hd, rfl⟩ := mem_thruKills.mp hk
    exact (hV d hd).2.2
  -- what is bound and a root stays so
  have hbound : ∀ Γ' : Ctx, (∀ v, (∃ E, Γ1 v = some E ∧ E.mode.isRoot = true) →
      ∃ E', Γ' v = some E' ∧ E'.mode.isRoot = true) → True := fun _ _ => trivial
  clear hbound
  have hbK : ∀ r, (∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true) →
      ∃ Er, A2.killHv (thruKills op Γ1 Ex.ty Ex.path) Γ1 r = some Er ∧ Er.mode.isRoot = true := by
    rintro r ⟨Er, hEr, hro⟩
    obtain ⟨E', hE', hc⟩ := killHv_entry (thruKills op Γ1 Ex.ty Ex.path) hEr
    exact ⟨E', hE', by rcases hc with rfl | rfl <;> exact hro⟩
  have hbH : ∀ (rs : List Var) (Γ' : Ctx) (r : Var), (∃ Er, Γ' r = some Er ∧ Er.mode.isRoot = true) →
      ∃ Er, A2.holdOn rs D Γ' r = some Er ∧ Er.mode.isRoot = true := by
    rintro rs Γ' r ⟨Er, hEr, hro⟩
    exact ⟨_, holdOn_some hEr, by split <;> exact hro⟩
  have hanch1 : RootbAnch (A2.holdOn [dep.root] D (A2.kill (op.effAt dep.kind
      (decide ((argE Γ1 dep.root).ty = Ex.ty)) (argE Γ1 dep.root).rvec) (argE Γ1 dep.root).ty.holdsView dep.root Γ1)) F :=
    (hanch.kill _ _ _).holdOn (fun v hv E hE => by
      simp only [List.mem_singleton] at hv; subst hv
      obtain ⟨E0, h0, hm0, _⟩ := kill_cmode hE
      obtain ⟨Er, hEr, hos, _⟩ := hroot dep.root hdr
      rw [hEr] at h0; cases h0; rw [hm0]; intro h; rw [h] at hos; cases hos)
  have hnrb : ∀ v ∈ [dep.root], ∀ E, A2.kill (op.effAt dep.kind (decide ((argE Γ1 dep.root).ty = Ex.ty))
      (argE Γ1 dep.root).rvec) (argE Γ1 dep.root).ty.holdsView dep.root Γ1 v = some E → E.mode ≠ .rootb := by
    intro v hv E hE
    simp only [List.mem_singleton] at hv; subst hv
    obtain ⟨E0, h0, hm0, _⟩ := kill_cmode hE
    obtain ⟨Er, hEr, hos, _⟩ := hroot dep.root hdr
    rw [hEr] at h0; cases h0; rw [hm0]; intro h; rw [h] at hos; cases hos
  have h1 := hown.killHv_more hanch1 _ (fun k hk => ⟨(thruKills_ok hthru k hk).1, (thruKills_ok hthru k hk).2, by
      obtain ⟨d0, hd0, rfl⟩ := mem_thruKills.mp hk
      exact ((HeldSpared.of_thru hthru hnoV hd0).of_kill _ _ _).of_holdOn hnrb⟩)
  rw [killHv_holdOn _ _ _ hLD, killHv_absorb hk0] at h1
  -- the other roots hold `D` too
  have hrs : ∀ v ∈ (roots (memDeps Ex.path)).filter (· != dep.root), ∀ E,
      A2.holdOn [dep.root] D (A2.killHv (thruKills op Γ1 Ex.ty Ex.path) Γ1) v = some E →
        E.mode.ownSlot = true ∧ E.dbind = false := by
    intro v hv E hE
    have hv' := List.mem_filter.mp hv
    have hvo : v ≠ dep.root := by simpa using hv'.2
    obtain ⟨E1, hE1, rfl⟩ := holdOn_get hE
    rw [ite_eq_right (by simpa using hvo)]
    obtain ⟨E0, h0, hm0, _, _, _, _, hb0, _⟩ := killHv_same hE1
    obtain ⟨Er, hEr, hos, hdb, _⟩ := hroot v hv'.1
    rw [hEr] at h0; cases h0
    exact ⟨by rw [hm0]; exact hos, by rw [hb0]; exact hdb⟩
  have hnrb' : ∀ v ∈ [dep.root], ∀ E, A2.killHv (thruKills op Γ1 Ex.ty Ex.path) Γ1 v = some E →
      E.mode ≠ .rootb := by
    intro v hv E hE
    simp only [List.mem_singleton] at hv; subst hv
    obtain ⟨E0, h0, hm0, _⟩ := killHv_same hE
    obtain ⟨Er, hEr, hos, _⟩ := hroot dep.root hdr
    rw [hEr] at h0; cases h0; rw [hm0]; intro h; rw [h] at hos; cases hos
  -- AGORA-1077: no borrowed parameter reaches a root not lent out that is
  -- no held anchor (`NoHeldV`), and none is a root of `D` (`ThruV`)
  have h2 := h1.holdOn hrs hDn (fun r hr => hbH _ _ r (hbK r (hDr r hr))) (fun v hv E hE _ _ d hd hnm _ => by
    have hv' := List.mem_filter.mp hv
    have hvo : v ≠ dep.root := by simpa using hv'.2
    obtain ⟨E1, hE1, h1e⟩ := holdOn_get hE
    rw [ite_eq_right (by simpa using hvo)] at h1e; subst h1e
    obtain ⟨E0, h0, _, ht0, _⟩ := killHv_same hE1
    obtain ⟨Er, hEr, _, _, hrD⟩ := hroot v hv'.1
    rw [hEr] at h0; cases h0
    have hdD := ownHeld_sub _ _ _ hd
    have hhv : E.ty.holdsView = true := by
      cases hh : E.ty.holdsView
      · simp [ownHeld, hh] at hd
      · rfl
    obtain ⟨d', hd', hd're⟩ := List.mem_map.mp hv'.1
    have hae : argE Γ1 v = E0 := by unfold argE; rw [hEr]; rfl
    have hno := hnoV d' hd' (by rw [hd're, hae, ← ht0]; exact hhv)
    rw [hd're] at hno
    have hvF : v ∉ F := hd're ▸ (hthru d' hd').1
    exact NoReachX.holdOn hnrb' (NoReachX.le (ReachLe.killHv _ _)
      ⟨fun he => hrD (he ▸ List.mem_map_of_mem (f := Dep.root) hdD), NoHeld.noReach hanch hvF hno d.root⟩))
  rw [holdOn_merge hdr] at h2
  -- `x`, live again, holding `D` too
  have hxr : x ∉ roots (memDeps Ex.path) := fun h => by
    obtain ⟨Er, hEr, hos, _⟩ := hroot x h; rw [hx] at hEr; cases hEr; rw [hmx] at hos; cases hos
  obtain ⟨E', hE', hE'c⟩ := killHv_entry (thruKills op Γ1 Ex.ty Ex.path) hx
  have hxE : A2.holdThru D Ex.path (A2.killThruV op Ex.ty Ex.path Γ1) x = some E' := by
    show A2.holdOn _ D (A2.killHv _ Γ1) x = some E'
    rw [holdOn_some hE', ite_eq_right hxr]
  have hnint : Ex.ty ≠ .int := by rw [hty]; simp
  have hos : Ex.mode.ownSlot = false := by rw [hmx]; rfl
  refine MInv.reset (Ex := { Ex with held := Ex.held ++ D }) (show MInv m' (A2.holdThru D Ex.path
      (A2.killThruV op Ex.ty Ex.path Γ1)) from h2) hxE
    (by rcases hE'c with rfl | rfl <;> rfl) (by rcases hE'c with rfl | rfl <;> rfl)
    (by rcases hE'c with rfl | rfl <;> rfl) (by rcases hE'c with rfl | rfl <;> rfl) hmx hxs
    (by show ValOK m' Ex.ty (.href c) Ex.path (Ex.held ++ D); rw [hty]
        exact .href ⟨dep, (List.mem_filter.mp hdep).1, hhref⟩) (fun _ r hr => ?_) (fun _ _ => ?_)
    (fun c' hc' => by simp [Val.names] at hc')
    (fun i hn' => hpf i (hn'.mono (CleanLe.of_entries' fun v E' hv => by
      obtain ⟨E1, hE1, h1⟩ := holdOn_get hv
      obtain ⟨E0, h0, hm0, _, hvd0, hh0, _⟩ := killHv_same hE1
      refine ⟨E0, h0, ?_, fun hrb => ⟨?_, fun d hd => ?_⟩⟩
      · rw [h1]; split <;> simp [Entry.hold, hm0]
      · have hos0 : E0.mode.ownSlot = false := by rw [hrb]; rfl
        have hos1 : E1.mode.ownSlot = false := by rw [hm0, hos0]
        have hp1 : E1.path = E0.path := by
          have := hvd0
          simp only [Entry.vdeps, hos0, hos1, Bool.false_eq_true, ↓reduceIte, hh0] at this
          exact List.append_cancel_right this
        rw [h1]; split <;> simp [Entry.hold, hp1]
      · have hd' : d ∈ E1.held := by rw [hh0]; exact (List.mem_filter.mp hd).1
        rw [h1]; split
        · exact List.mem_append_left _ hd'
        · exact hd')))
    (fun _ _ d hd _ _ => by
      -- AGORA-1077: `x`, a borrow, is no root, so nothing reaches it
      have hvd : ({ Ex with held := Ex.held ++ D } : Entry).vdeps = Ex.vdeps ++ D := by
        simp [Entry.vdeps, hos]
      rw [hvd] at hd
      refine h2.wf.noReachX_nonroot hxE (by rcases hE'c with rfl | rfl <;> simp [hmx, Mode.isRoot]) ?_
      intro he
      obtain ⟨Er, hEr, hro⟩ : ∃ Er, Γ1 d.root = some Er ∧ Er.mode.isRoot = true := by
        rcases List.mem_append.mp hd with hd | hd
        · exact hw x Ex hx hl (Or.inl hnint) d.root (List.mem_map_of_mem hd)
        · exact hDr d.root (List.mem_map_of_mem hd)
      rw [he, hx] at hEr; cases hEr; rw [hmx] at hro; cases hro)
    ((hfr x Ex hx).mono (((KeepsFrame.refl Γ1).killHv _).trans (KeepsFrame.holdOn _ _ _)))
  · -- its roots are bound: what it depended on, and what was stored
    have hr' : r ∈ roots Ex.vdeps ∨ r ∈ roots D := by
      simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, roots, List.map_append,
        List.mem_append] at hr ⊢
      rcases hr with hr | hr | hr
      · exact Or.inl (Or.inl hr)
      · exact Or.inl (Or.inr hr)
      · exact Or.inr hr
    rcases hr' with hr' | hr'
    · exact hbH _ _ r (hbK r (hw x Ex hx hl (Or.inl hnint) r hr'))
    · exact hbH _ _ r (hbK r (hDr r hr'))
  · -- what it holds by name, it held: bindings that hold nothing, untouched
    intro d hd b t' hk
    have hd' : d ∈ Ex.vdeps := by
      simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte, List.mem_append] at hd ⊢
      rcases hd with hd | hd | hd
      · exact Or.inl hd
      · exact Or.inr hd
      · have := hDn d hd; rw [hk] at this; cases this
    obtain ⟨Er, hEr, hlr, hh, ht, ho, hc, hvw⟩ := hn x Ex hx hl (Or.inl hnint) d hd' b t' hk
    refine ⟨Er, ?_, hlr, hh, ht, ho, hc, hvw⟩
    show A2.holdOn _ D (A2.killHv _ Γ1) d.root = some Er
    rw [holdOn_some (killHv_nil' hEr (root_vdeps ho hh) _), Er.hold_noView (by rw [ht]; exact hvw)]
    simp

/-! ### The steps -/

/-- What is left once the owner's tree is changed (`hown`): `x`'s node, at
    its cell, holds the old node's views, valid through what `x` held, and
    the stored values', valid through `D` (`keepV`). -/
theorem MInv.editBV_fin {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {x : Var} {op : Edit} {Ex : Entry} {t : Ty} (hx : Γ1 x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t)
    (hthru : ThruOK Γ1 F op Ex.ty Ex.path) (hnoV : NoHeldV Γ1 Ex.path) {D : List Dep} (hV : ThruV Γ1 op Ex.ty Ex.path D)
    (hDn : ∀ d ∈ D, d.kind.isName = false)
    (hDr : ∀ r ∈ roots D, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true)
    {dep : Dep} (hdep : dep ∈ memDeps Ex.path) {T n0 : Val} {c d : Nat} {es : List Val}
    (hxs : m1.st x = some ⟨false, some (.href c)⟩) (hT0 : m1.st dep.root = some ⟨true, some T⟩)
    (htop : Top n0 T) (hfl : ∀ p, dep.kind = .fld p → n0 = T)
    (hla : Lands dep.kind (.node t c d es) n0) (hhref0 : HrefAt m1 dep c t Ex.held)
    (hsub : Sub (.node t c d es) T)
    (hst : ∀ w, w ≠ dep.root → m'.st w = m1.st w) {T' : Val} (hT' : m'.st dep.root = some ⟨true, some T'⟩)
    (hblk : m'.blk = m1.blk) {d' : Nat} {es' : List Val}
    (hr : Repl (.node t c d es) (.node t c d' es') T T') (hw' : WFv (.vec t) (.node t c d' es'))
    (hnx : ∀ cc ∈ (Val.node t c d' es').names, cc ∈ (Val.node t c d es).names ∨
      (⟨cc.1, .name cc.2.1.bound cc.2.2⟩ : Dep) ∈ Ex.held)
    (hsh' : SharesOK m' (.vec t) (.node t c d' es'))
    (hnew : ∀ s w, ViewIn (.vec t) (.node t c d' es') s w → ViewIn (.vec t) (.node t c d es) s w ∨
      ∃ d0 o0 l0, w = .view d0 o0 l0 ∧ ((∃ dep ∈ D, ViewAt m1 dep d0 o0 l0 s) ∨ SViewAt m1 d0 o0 l0 s))
    (hown : MInv m' (A2.holdOn [dep.root] D (A2.kill (op.effAt dep.kind (decide ((argE Γ1 dep.root).ty = Ex.ty)) (argE Γ1 dep.root).rvec)
      (argE Γ1 dep.root).ty.holdsView dep.root Γ1)))
    (hes : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i)
    (hvf : ∀ i o l, Sub (.view i o l) (.node t c d' es') → Sub (.view i o l) (.node t c d es) ∨
      (CleanDeps Γ1 D → PkgFreeId m1 i ∧ ¬ FreshAddr m1 i))
    (hxh : ∀ d ∈ Ex.held, d.root = dep.root → d.kind.viaPay ≠ true) :
    MInv m' (A2.setE (holdThru D Ex.path (killThruV op Ex.ty Ex.path Γ1)) x
      { Ex with held := Ex.held ++ D }) := by
  have hoF := (hthru dep hdep).1
  have hoD := (hV dep hdep).2.2
  have hxo : x ≠ dep.root := fun e => by rw [e, hT0] at hxs; cases hxs
  have hnint : Ex.ty ≠ .int := by rw [hty]; simp
  -- the node `x` was valid through is the one found
  obtain ⟨d1, es1, hla1, _, hvs0, hns0, _⟩ := hhref0
  have hsame : (Val.node t c d1 es1) = .node t c d es := by
    obtain ⟨n1, hrn, hk⟩ := hla1.root (hthru.noShare dep hdep)
    exact (owned_unique hi.heap hT0 hT0 (hk.sub.trans (rootNode_own hT0 hrn).sub) hsub (i := c)
      (by simp [Val.head]) (by simp [Val.head])).2
  cases hsame
  -- AGORA-1179: the root holds no view of its own tree (`ThruOK`), so the
  -- tree views none of itself (`MInv.selfOwn`)
  have hsf : SelfFree T := by
    obtain ⟨Eo, hEo, hlo, hof⟩ := hthru.ownFree dep hdep
    exact hi.selfOwn _ Eo T hEo hT0 (Or.inl ⟨hlo, hof⟩)
  have hV' : ViewsOK m' (.vec t) (.node t c d' es') (Ex.held ++ D) := by
    intro s w hin
    rcases hnew s w hin with hin0 | ⟨d0, o0, l0, rfl, ⟨dp, hdp, ha⟩ | hsv⟩
    rotate_right
    · exact ⟨d0, o0, l0, rfl, .inr (by sview_keep hsv)⟩
    · obtain ⟨d0, o0, l0, rfl, hvo⟩ := hvs0 s w hin0
      rcases hvo.symm with hsv | ⟨dp, hdp, ha⟩
      · exact ⟨d0, o0, l0, rfl, .inr (by sview_keep hsv)⟩
      exact ⟨d0, o0, l0, rfl, .inl ⟨dp, List.mem_append_left _ hdp,
        keepV hi hanch hoF hT0 hst hT' hblk (wf_held hi hx hl hnint dp.root (List.mem_map_of_mem hdp)) ha
          (fun _ _ => hin0.sub.trans hsub) (fun h hk => hxh dp hdp h hk) hsf⟩⟩
    · refine ⟨d0, o0, l0, rfl, .inl ⟨dp, List.mem_append_right _ hdp,
        keepV hi hanch hoF hT0 hst hT' hblk (hDr dp.root (List.mem_map_of_mem hdp)) ha (fun h => ?_)
          (fun h _ => absurd (by rw [← h]; exact List.mem_map_of_mem hdp) hoD) hsf⟩⟩
      exact absurd (by rw [← h]; exact List.mem_map_of_mem hdp) hoD
  have hN' : NamesIn (.node t c d' es') (Ex.held ++ D) := fun cc hcc => List.mem_append_left _ (by
    rcases hnx cc hcc with h | h
    · exact hns0 cc h
    · exact h)
  obtain ⟨_, hpfx⟩ := hi.editBV_names hx hmx hl hthru hxs hT0 hst hT' hr hes hvf
  exact MInv.editBV_rest hi.wf hi.names hi.fresh hanch hx hmx hl hty hthru hnoV hV hDn hDr hdep hown
    (by rw [hst x hxo]; exact hxs)
    (editB_hrefAt' hT' (hi.heap.nodup _ _ hT0) htop hfl hla hr hw' hV' hN' hsh') hpfx

/-- A view the pushed value stores is valid through `D`, none of whose roots
    is the owner `o`: so it points into no node of `o`'s tree, and into
    memory below `nid`. -/
theorem PushedN.views_out {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1) (hanch : RootbAnch Γ1 F)
    {t : Ty} {v : Val} {D N : List Dep} (hp : PushedN m1 Γ1 t v D N) {o : Var} (hoF : o ∉ F)
    (hoD : o ∉ roots D) {T : Val} (hT : m1.st o = some ⟨true, some T⟩) :
    ∀ d0 o0 l0, Sub (.view d0 o0 l0) v → (∀ u c es, ¬ Sub (.node u c d0 es) T) ∧ d0 < m1.nid := by
  intro d0 o0 l0 hs
  obtain ⟨s, hin⟩ := hp.wf.sub_view hs
  obtain ⟨d1, o1, l1, hv1, hvo⟩ := hp.vs s _ hin
  cases hv1
  -- AGORA-980: a static literal's text is in no owned tree, and below `nid`
  rcases hvo.symm with hsv | ⟨dep, hd, ha⟩
  · exact ⟨fun u c es hn => hi.heap.notPay hT (hn.ids _ (by simp)) hsv.payAddr,
      (hi.heap.payAlloc hsv.payAddr).2⟩
  refine ⟨viewAt_not_in hi hanch hoF hT (hp.root dep.root (List.mem_map_of_mem hd))
    (fun e => hoD (by rw [← e]; exact List.mem_map_of_mem hd)) ha, ?_⟩
  rcases ha.owned hi.heap with ⟨ox, U, hU, hdU⟩ | hpa
  · exact (hi.heap.alloc ox U hU _ hdU).2
  · exact (hi.heap.payAlloc hpa).2

/-- What a tree owned in `m` views lies in memory an owner or a block holds. -/
theorem MInv.views_owned {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {o : Var} {Eo : Entry} (ho : Γ o = some Eo)
    (hl : Eo.live = true) (hos : Eo.mode.ownSlot = true) {T : Val} (hT : m.st o = some ⟨true, some T⟩) :
    ∀ d0 o0 l0, Sub (.view d0 o0 l0) T → (∃ o' U, OwnedAt m o' U ∧ d0 ∈ U.ids) ∨ PayAddr m d0 := by
  intro d0 o0 l0 hs
  obtain ⟨T1, h1, hwT, hvsT⟩ := hi.own_val ho hl hos
  rw [hT] at h1; cases h1
  obtain ⟨s, hin⟩ := hwT.sub_view hs
  obtain ⟨_, _, _, hv1, hvo⟩ := hvsT s _ hin
  cases hv1
  exact hvo.elim (fun ⟨_, _, ha⟩ => ha.owned hi.heap) (fun hsv => .inr hsv.payAddr)

/-- A push through a borrow, of a value that may hold views, its buffer
    kept or moved to a fresh one: through a copy of a same-typed root's
    handle it is that root's own push (`MInv.edit_growV`), otherwise one
    node of the root's tree rewritten (`MInv.edit_dropV`). -/
theorem MInv.editBV_push {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {x y : Var} {Ex : Entry} {t : Ty} (hx : Γ1 x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = true)
    (hthru : ThruOK Γ1 F (.push y) Ex.ty Ex.path) (hnoV : NoHeldV Γ1 Ex.path)
    {D : List Dep} (hVh : ThruV Γ1 (.push y) Ex.ty Ex.path (D ++ memDeps Ex.held)) (hDn : ∀ d ∈ D, d.kind.isName = false)
    {v : Val} {N : List Dep} (hp : PushedN m1 Γ1 t v D N) (hvn : NamesHeld Γ1 Ex v)
    {o : Var} {T T' : Val} {t' : Ty} {c d : Nat} {es : List Val} (hno : NodeOf m1 x o T t' c d es)
    {d' : Nat} {A' : Nat → Bool} {N' : Nat}
    (hre : (d' = d ∧ A' = m1.alloc ∧ N' = m1.nid) ∨
      (d' = m1.nid ∧ A' = upd (upd m1.alloc d false) m1.nid true ∧ N' = m1.nid + 1))
    (hr : Repl (.node t' c d es) (.node t' c d' (es ++ [v])) T T') :
    MInv ({ m1 with alloc := A', nid := N' }.set o ⟨true, some T'⟩)
      (A2.setE (holdThru D Ex.path (killThruV (.push y) Ex.ty Ex.path Γ1)) x
        { Ex with held := Ex.held ++ D }) := by
  have hV := hVh.mono (List.subset_append_left D (memDeps Ex.held))
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  obtain ⟨dep, hdm, T0, n0, c0, d0, es0, hxs, hT0, htop, hla, hhref0, hw0, _, huniq, hsh0, hfl⟩ :=
    hi.thru_owner hx hmx hl hty hro hthru.noShare
  obtain ⟨rfl, rfl, ht', rfl, rfl, rfl⟩ := huniq _ _ _ _ _ _ hno
  subst t'
  obtain ⟨hoF, _, Eo, hEo, hlo, hcan, _, _, _, hofo⟩ := hthru dep hdm
  obtain ⟨hdsV, hdbV, hoD⟩ := hV dep hdm
  have hargE : argE Γ1 dep.root = Eo := by unfold argE; rw [hEo]; rfl
  rw [hargE] at hdsV hdbV
  obtain ⟨T1, hT1, hwT, _⟩ := hi.own_val hEo hlo hcan.ownSlot
  rw [hT0] at hT1; cases hT1
  have hEv : Eo.ty.holdsView = true := hwT.node_holdsView hno.sub hhv
  rw [hEv] at hdsV
  let m' := { m1 with alloc := A', nid := N' }.set dep.root ⟨true, some T'⟩
  have hst : ∀ w, w ≠ dep.root → m'.st w = m1.st w := fun w hw => by simp [m', upd_ne _ _ hw]
  have hT' : m'.st dep.root = some ⟨true, some T'⟩ := by simp [m']
  have hw' : WFv (.vec t) (.node t c d' (es ++ [v])) := by
    cases hw0 with
    | node hes =>
      refine WFv.node fun e he => ?_
      rcases List.mem_append.mp he with h | h
      · exact hes e h
      · simp only [List.mem_singleton] at h; subst h; exact hp.wf
  have hsh' : SharesOK m' (.vec t) (.node t c d' (es ++ [v])) := hsh0.node_push hp.sh rfl
  have hnew : ∀ s w, ViewIn (.vec t) (.node t c d' (es ++ [v])) s w → ViewIn (.vec t) (.node t c d es) s w ∨
      ∃ d0 o0 l0, w = .view d0 o0 l0 ∧ ((∃ dep ∈ D, ViewAt m1 dep d0 o0 l0 s) ∨ SViewAt m1 d0 o0 l0 s) := by
    intro s w hin
    cases hin with
    | child he hin' =>
      rcases List.mem_append.mp he with h | h
      · exact Or.inl (ViewIn.child h hin')
      · simp only [List.mem_singleton] at h; subst h; exact Or.inr (hp.vs s w hin')
  -- AGORA-901: the stored element is fresh; its views no package holds, through clean roots only
  have hes' : ∀ e ∈ es ++ [v], e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i := fun e he => by
    rcases List.mem_append.mp he with h | h
    · exact Or.inl h
    · simp only [List.mem_singleton] at h; subst h; exact Or.inr hp.fresh
  have hvf : ∀ i o l, Sub (.view i o l) (.node t c d' (es ++ [v])) → Sub (.view i o l) (.node t c d es) ∨
      (CleanDeps Γ1 D → PkgFreeId m1 i ∧ ¬ FreshAddr m1 i) := by
    intro i o l hv'
    rcases hv'.cases' with h | ⟨e, hce, hse⟩
    · cases h
    · cases hce with
      | elem he =>
        rcases List.mem_append.mp he with h | h
        · exact Or.inl (Sub.child h hse)
        · simp only [List.mem_singleton] at h; subst h; exact Or.inr (hp.view_free hi hse)
  have hfree : PkgFreeIn T c := hi.thru_free hx hmx hl hthru hxs dep.root T hT0
  -- AGORA-901: what the stored value captures by name, the owner and `x` hold
  have hvo : ∀ cc ∈ v.names, (⟨cc.1, .name cc.2.1.bound cc.2.2⟩ : Dep) ∈ Eo.held := fun cc hcc => by
    have := (hvn cc hcc).2 dep.root (List.mem_map_of_mem (f := Dep.root) hdm) (by rw [hargE]; exact hEv)
    rwa [hargE] at this
  have hsplit : ∀ cc ∈ (Val.node t c d' (es ++ [v])).names, cc ∈ (Val.node t c d es).names ∨ cc ∈ v.names :=
    fun cc hcc => by
      simp only [Val.names, namesL_append, List.mem_append] at hcc
      rcases hcc with hcc | hcc
      · exact Or.inl (by simpa [Val.names] using hcc)
      · simp only [namesL, List.append_nil] at hcc; exact Or.inr hcc
  have hpkN : PkgsOK (.node t c d' (es ++ [v])) := by
    intro fs te ms e cs hs
    rcases hs.cases' with h | ⟨e', hc, hs'⟩
    · cases h
    · cases hc with
      | elem he =>
        rcases List.mem_append.mp he with he | he
        · exact (hi.pkgs dep.root _ T hT0 rfl) fs te ms e cs ((Sub.child he hs').trans hno.sub)
        · simp only [List.mem_singleton] at he; subst he; exact hp.pk fs te ms e cs hs'
  have hown : MInv m' (A2.holdOn [dep.root] D (A2.kill ((Edit.push y).effAt dep.kind
      (decide ((argE Γ1 dep.root).ty = Ex.ty)) (argE Γ1 dep.root).rvec) (argE Γ1 dep.root).ty.holdsView dep.root Γ1)) := by
    rw [hargE, hEv]
    by_cases hre' : (Edit.push y).effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec = .realloc
    · -- through a copy of the owner's handle, of its type: the owner's whole tree
      obtain ⟨_, hk, hs⟩ := Edit.effAt_realloc hre'
      have htyo : Eo.ty = .vec t := by rw [of_decide_eq_true hs, hty]
      rw [htyo] at hwT
      obtain ⟨cT, dT, esT, hTe⟩ : ∃ cT dT esT, T = .node t cT dT esT := by
        cases hwT with | node _ => exact ⟨_, _, _, rfl⟩
      have hTn : T = .node t c d es := by
        rcases hla with ⟨_, hnn⟩ | ⟨hkv, _⟩ | ⟨hki, _⟩ | ⟨_, hki, _⟩ | ⟨hki_o, _⟩ | ⟨_, _, hki_f, _⟩
        · rw [hnn]; rw [hTe] at htop ⊢; exact htop.node.symm
        · rw [hk] at hkv; cases hkv
        · rw [hk] at hki; cases hki
        · rw [hk] at hki; cases hki
        · rw [hk] at hki_o; cases hki_o
        · rw [hk] at hki_f; cases hki_f
      subst hTn
      have hT'n : T' = .node t c d' (es ++ [v]) := hr.here_inv
      subst hT'n
      have hcan' := hcan
      rw [hre'] at hcan' hdsV ⊢
      exact MInv.edit_growV hi hanch hEo hlo hoF hcan' htyo hhv hdsV (HeldSpared.of_none (hnoV dep hdm (by rw [hargE]; exact hEv)) _ _)
        hdbV hT0 hp hoD hre
        (fun cc hcc => List.mem_append_left _ (hvo cc hcc)) hofo
    · obtain ⟨e, he, hk', hds'⟩ := effAt_dropV (Γ := Γ1) (x := dep.root) hre' hfl hla
      have hcan' := hcan.ownSlot
      have hdsV := hds' hdsV
      rw [hk']
      exact MInv.edit_dropV hi hanch hEo hoF hcan' hdsV (HeldSpared.of_none (hnoV dep hdm (by rw [hargE]; exact hEv)) _ _) hdbV hEv hT0 hT' hst
        (HeapOK.editPush hi.heap hT0 hp.nd hp.al hp.dis hp.np (hp.views_out hi hanch hoF hoD hT0) hp.sf
          (hi.views_owned hEo hlo hcan.ownSlot hT0) hre hr)
        (SelfFree.editPush hi.heap hT0 hp.nd hp.al hp.dis hp.np (hp.views_out hi hanch hoF hoD hT0) hp.sf
          (hi.views_owned hEo hlo hcan.ownSlot hT0) hre hr)
        (by simp [m']) (fun cc hcc => (hsplit cc hcc).imp id (hvo cc)) hpkN hoD hDn hp.root hr hw' hnew rfl
        hsh' hfree hes' hvf (by
          rcases hre with ⟨h, _⟩ | ⟨h, _⟩
          · exact Or.inl h
          · subst h
            exact Or.inr ⟨fun r U hU hiU => Nat.lt_irrefl _ (hi.heap.alloc r U hU _ hiU).2,
              fun hp' => Nat.lt_irrefl _ (hi.heap.payAlloc hp').2⟩) he
  exact MInv.editBV_fin hi hanch hx hmx hl hty hthru hnoV hV hDn hp.root hdm hxs hT0 htop hfl hla hhref0
    hno.sub hst hT' rfl hr hw' (fun cc hcc => (hsplit cc hcc).imp id fun h => (hvn cc h).1) hsh' hnew hown
    hes' hvf (fun d hd hr hk => (hVh dep hdm).2.2 (List.mem_map.mpr ⟨d, List.mem_append_right _
      (List.mem_filter.mpr ⟨hd, by rcases Kind.viaPay_cases hk with hk | hk <;> simp [hk, Kind.isName]⟩), hr⟩))

/-- A change whose effect on every root is `.drop` (a truncation, an element
    set), its node rewritten in place to one of the same cell and buffer,
    its elements the old ones or values that may hold views, valid through
    `D` (`hes`), in a store whose heap stays valid (`hheap`, given what the
    owner is): as `MInv.editB_drops`, the owner and the other roots holding
    `D` too. -/
theorem MInv.editBV_drops {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {x : Var} {op : Edit} {Ex : Entry} {t : Ty} (hx : Γ1 x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = true)
    (hdrop : ∀ y, op ≠ .push y) (hthru : ThruOK Γ1 F op Ex.ty Ex.path) (hnoV : NoHeldV Γ1 Ex.path)
    {D : List Dep} (hVh : ThruV Γ1 op Ex.ty Ex.path (D ++ memDeps Ex.held)) (hDn : ∀ d ∈ D, d.kind.isName = false)
    (hDr : ∀ r ∈ roots D, ∃ Er, Γ1 r = some Er ∧ Er.mode.isRoot = true)
    {o : Var} {T T' : Val} {t' : Ty} {c d : Nat} {es es' : List Val} {a' : Nat → Bool}
    (hno : NodeOf m1 x o T t' c d es)
    (hheap : ∀ Eo, Γ1 o = some Eo → Eo.live = true → Eo.mode.ownSlot = true → o ∉ F → o ∉ roots D →
      HeapOK ({ m1 with alloc := a' }.set o ⟨true, some T'⟩))
    (hsfT' : ∀ Eo, Γ1 o = some Eo → Eo.live = true → Eo.mode.ownSlot = true → o ∉ F → o ∉ roots D →
      SelfFree T → SelfFree T')
    {N : List Dep} (hes : ∀ e ∈ es', e ∈ es ∨ (PushedN m1 Γ1 t' e D N ∧ NamesHeld Γ1 Ex e))
    (hr : Repl (.node t' c d es) (.node t' c d es') T T') :
    MInv ({ m1 with alloc := a' }.set o ⟨true, some T'⟩)
      (A2.setE (holdThru D Ex.path (killThruV op Ex.ty Ex.path Γ1)) x { Ex with held := Ex.held ++ D }) := by
  have hV := hVh.mono (List.subset_append_left D (memDeps Ex.held))
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  obtain ⟨dep, hdm, T0, n0, c0, d0, es0, hxs, hT0, htop, hla, hhref0, hw0, _, huniq, hsh0, hfl⟩ :=
    hi.thru_owner hx hmx hl hty hro hthru.noShare
  obtain ⟨rfl, rfl, ht', rfl, rfl, rfl⟩ := huniq _ _ _ _ _ _ hno
  subst t'
  obtain ⟨hoF, _, Eo, hEo, hlo, hcan, _, _⟩ := hthru dep hdm
  obtain ⟨hdsV, hdbV, hoD⟩ := hV dep hdm
  have hargE : argE Γ1 dep.root = Eo := by unfold argE; rw [hEo]; rfl
  rw [hargE] at hdsV hdbV
  have hos := hcan.ownSlot
  obtain ⟨T1, hT1, hwT, _⟩ := hi.own_val hEo hlo hos
  rw [hT0] at hT1; cases hT1
  have hEv : Eo.ty.holdsView = true := hwT.node_holdsView hno.sub hhv
  rw [hEv] at hdsV
  let m' := { m1 with alloc := a' }.set dep.root ⟨true, some T'⟩
  have hst : ∀ w, w ≠ dep.root → m'.st w = m1.st w := fun w hw => by simp [m', upd_ne _ _ hw]
  have hT' : m'.st dep.root = some ⟨true, some T'⟩ := by simp [m']
  have hw' : WFv (.vec t) (.node t c d es') := by
    cases hw0 with
    | node hes0 => exact WFv.node fun e he => (hes e he).elim (hes0 e) (fun h => h.1.wf)
  have hsh' : SharesOK m' (.vec t) (.node t c d es') :=
    hsh0.node_mem (fun e he => (hes e he).imp id (fun h => h.1.sh)) rfl
  have hnew : ∀ s w, ViewIn (.vec t) (.node t c d es') s w → ViewIn (.vec t) (.node t c d es) s w ∨
      ∃ d0 o0 l0, w = .view d0 o0 l0 ∧ ((∃ dep ∈ D, ViewAt m1 dep d0 o0 l0 s) ∨ SViewAt m1 d0 o0 l0 s) := by
    intro s w hin
    cases hin with
    | child he hin' =>
      rcases hes _ he with h | h
      · exact Or.inl (ViewIn.child h hin')
      · exact Or.inr (h.1.vs s w hin')
  have hes' : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i := fun e he =>
    (hes e he).imp id (fun h => h.1.fresh)
  have hvf : ∀ i o l, Sub (.view i o l) (.node t c d es') → Sub (.view i o l) (.node t c d es) ∨
      (CleanDeps Γ1 D → PkgFreeId m1 i ∧ ¬ FreshAddr m1 i) := by
    intro i o l hv'
    rcases hv'.cases' with h | ⟨e, hce, hse⟩
    · cases h
    · cases hce with
      | elem he =>
        rcases hes _ he with h | h
        · exact Or.inl (Sub.child h hse)
        · exact Or.inr (h.1.view_free hi hse)
  have hfree : PkgFreeIn T c := hi.thru_free hx hmx hl hthru hxs dep.root T hT0
  -- AGORA-901: what a stored value captures by name, the owner and `x` hold
  have hsplit : ∀ cc ∈ (Val.node t c d es').names, cc ∈ (Val.node t c d es).names ∨
      ((⟨cc.1, .name cc.2.1.bound cc.2.2⟩ : Dep) ∈ Ex.held ∧
        (⟨cc.1, .name cc.2.1.bound cc.2.2⟩ : Dep) ∈ Eo.held) := fun cc hcc => by
    obtain ⟨e, he, hce⟩ := namesL_mem (by simpa [Val.names] using hcc)
    rcases hes e he with h | h
    · exact Or.inl (names_elem h cc hce)
    · refine Or.inr ⟨(h.2 cc hce).1, ?_⟩
      have := (h.2 cc hce).2 dep.root (List.mem_map_of_mem (f := Dep.root) hdm) (by rw [hargE]; exact hEv)
      rwa [hargE] at this
  have hpkN : PkgsOK (.node t c d es') := by
    intro fs te ms e cs hs
    rcases hs.cases' with h | ⟨e', hc, hs'⟩
    · cases h
    · cases hc with
      | elem he =>
        rcases hes e' he with h | h
        · exact (hi.pkgs dep.root _ T hT0 rfl) fs te ms e cs ((Sub.child h hs').trans hno.sub)
        · exact h.1.pk fs te ms e cs hs'
  have hown : MInv m' (A2.holdOn [dep.root] D (A2.kill (op.effAt dep.kind
      (decide ((argE Γ1 dep.root).ty = Ex.ty)) (argE Γ1 dep.root).rvec) (argE Γ1 dep.root).ty.holdsView dep.root Γ1)) := by
    rw [hargE, hEv]
    obtain ⟨e, he, hk', hds'⟩ := effAt_dropV (Γ := Γ1) (x := dep.root)
      (Edit.effAt_ne_realloc hdrop dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec) hfl hla
    rw [hk']
    exact MInv.edit_dropV hi hanch hEo hoF hcan.ownSlot (hds' hdsV) (HeldSpared.of_none (hnoV dep hdm (by rw [hargE]; exact hEv)) _ _)
      hdbV hEv hT0 hT' hst
      (hheap Eo hEo hlo hos hoF hoD) (hsfT' Eo hEo hlo hos hoF hoD) (by simp [m']) (fun cc hcc => (hsplit cc hcc).imp id And.right) hpkN
      hoD hDn hDr hr hw' hnew rfl hsh' hfree hes' hvf (Or.inl rfl) he
  exact MInv.editBV_fin hi hanch hx hmx hl hty hthru hnoV hV hDn hDr hdm hxs hT0 htop hfl hla hhref0
    hno.sub hst hT' rfl hr hw' (fun cc hcc => (hsplit cc hcc).imp id And.left) hsh' hnew hown hes' hvf (fun d hd hr hk => (hVh dep hdm).2.2 (List.mem_map.mpr ⟨d, List.mem_append_right _
      (List.mem_filter.mpr ⟨hd, by rcases Kind.viaPay_cases hk with hk | hk <;> simp [hk, Kind.isName]⟩), hr⟩))

/-- `editTrunc` through a borrow of elements that hold views: the node's
    elements from the `n`-th on are freed; nothing is stored. -/
theorem MInv.editBV_trunc {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F) {x : Var} {i : Expr} {Ex : Entry} {t : Ty} (hx : Γ x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = true)
    (hthru : ThruOK Γ F (.trunc i) Ex.ty Ex.path) (hnoV : NoHeldV Γ Ex.path)
    (hV : ThruV Γ (.trunc i) Ex.ty Ex.path (memDeps Ex.held))
    {o : Var} {T T' : Val} {t' : Ty} {c d n : Nat} {es : List Val} {a' : Nat → Bool}
    (hno : NodeOf m x o T t' c d es) (hf : FreesL m.alloc (es.drop n) a')
    (hr : Repl (.node t' c d es) (.node t' c d (es.take n)) T T') :
    MInv ({ m with alloc := a' }.set o ⟨true, some T'⟩)
      (A2.setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x { Ex with held := Ex.held ++ [] }) :=
  MInv.editBV_drops hi hanch hx hmx hl hty hhv (fun _ h => Edit.noConfusion h) hthru hnoV
    (by rwa [List.nil_append]) (fun _ h => by cases h)
    (fun _ h => by cases h) hno (fun _ _ _ _ _ _ => HeapOK.editTrunc hi.heap hno.2.2.1 hf hr)
    (fun _ _ _ _ _ _ => HT_selfFree (fun e he => List.mem_of_mem_take he) hr)
    (N := []) (fun e he => Or.inl (List.mem_of_mem_take he)) hr

/-- `editSet` through a borrow: the node's `n`-th element is replaced by the
    value taken in, which may hold views, the old one freed. -/
theorem MInv.editBV_set {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {x y : Var} {i : Expr} {Ex : Entry} {t : Ty} (hx : Γ1 x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = true)
    (hthru : ThruOK Γ1 F (.set i y) Ex.ty Ex.path) (hnoV : NoHeldV Γ1 Ex.path)
    {D : List Dep} (hV : ThruV Γ1 (.set i y) Ex.ty Ex.path (D ++ memDeps Ex.held)) (hDn : ∀ d ∈ D, d.kind.isName = false)
    {v : Val} {N : List Dep} (hp : PushedN m1 Γ1 t v D N) (hvn : NamesHeld Γ1 Ex v)
    {o : Var} {T T' : Val} {t' : Ty} {c d n : Nat} {es : List Val} {a' : Nat → Bool}
    (hn : n < es.length) (hno : NodeOf m1 x o T t' c d es) (hf : Frees m1.alloc es[n] a')
    (hr : Repl (.node t' c d es) (.node t' c d (es.set n v)) T T') :
    MInv ({ m1 with alloc := a' }.set o ⟨true, some T'⟩)
      (A2.setE (holdThru D Ex.path (killThruV (.set i y) Ex.ty Ex.path Γ1)) x
        { Ex with held := Ex.held ++ D }) := by
  have ht' : t' = t := by
    have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.ownSlot = true :=
      fun d hd => by
        obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
        exact ⟨Er, hEr, hcan.ownSlot⟩
    obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, huniq, _⟩ :=
      hi.thru_owner hx hmx hl hty hro hthru.noShare
    exact (huniq _ _ _ _ _ _ hno).2.2.1
  subst ht'
  exact MInv.editBV_drops hi hanch hx hmx hl hty hhv (fun _ h => Edit.noConfusion h) hthru hnoV hV hDn hp.root hno
    (fun Eo hEo hlo hos hoF hoD => HeapOK.editSet hi.heap hno.2.2.1 hp.nd hp.al hp.dis hp.np
      (fun a b c h => (hp.views_out hi hanch hoF hoD hno.2.2.1 a b c h).1) hp.sf
      (hi.views_owned hEo hlo hos hno.2.2.1) hn hf hr)
    (fun Eo hEo hlo hos hoF hoD => SelfFree.editSet hi.heap hno.2.2.1 hp.nd hp.al hp.dis hp.np
      (fun a b c h => (hp.views_out hi hanch hoF hoD hno.2.2.1 a b c h).1) hp.sf
      (hi.views_owned hEo hlo hos hno.2.2.1) hn hf hr)
    (fun e he => (List.mem_or_eq_of_mem_set he).elim Or.inl fun h => by subst h; exact Or.inr ⟨hp, hvn⟩) hr

/-- `editSetOOB` through a borrow: out of range nothing is stored, and the
    value taken in, which no owner holds, is freed; the node is as it was
    (the roots and `x` hold `D` all the same: more than they need). -/
theorem MInv.editBV_setOOB {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {x y : Var} {i : Expr} {Ex : Entry} {t : Ty} (hx : Γ1 x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = true)
    (hthru : ThruOK Γ1 F (.set i y) Ex.ty Ex.path) (hnoV : NoHeldV Γ1 Ex.path)
    {D : List Dep} (hV : ThruV Γ1 (.set i y) Ex.ty Ex.path (D ++ memDeps Ex.held)) (hDn : ∀ d ∈ D, d.kind.isName = false)
    {v : Val} {N : List Dep} (hp : PushedN m1 Γ1 t v D N)
    {o : Var} {T : Val} {t' : Ty} {c d : Nat} {es : List Val} {a' : Nat → Bool}
    (hno : NodeOf m1 x o T t' c d es) (hf : Frees m1.alloc v a') :
    MInv { m1 with alloc := a' } (A2.setE (holdThru D Ex.path (killThruV (.set i y) Ex.ty Ex.path Γ1)) x
      { Ex with held := Ex.held ++ D }) := by
  have heq : ({ m1 with alloc := a' } : Mem).set o ⟨true, some T⟩ = { m1 with alloc := a' } :=
    Mem.set_same (m := { m1 with alloc := a' }) hno.2.2.1
  have hh : HeapOK (({ m1 with alloc := a' } : Mem).set o ⟨true, some T⟩) := by
    rw [heq]; exact HeapOK.freeV hi.heap hp.dis hp.np hf
  rw [← heq]
  exact MInv.editBV_drops hi hanch hx hmx hl hty hhv (fun _ h => Edit.noConfusion h) hthru hnoV hV hDn hp.root hno
    (fun _ _ _ _ _ _ => hh) (fun _ _ _ _ _ _ => id) (N := N) (fun e he => Or.inl he) (Repl.self hno.sub)

end A2

module

public import A2.HandOver
public import A2.EnvHand

@[expose] public section

/-!
  A2 — the hand-over of an owner's old value to the bindings that read it,
  in any program (`A2/HANDOVER_DESIGN.md`, AGORA-1670).

  `A2/HandOver.lean` types two programs that hand a value over. Here the
  hand-over is a typing rule of its own, for an owner of any type that owns
  something (a `String`, a `Vec`, a struct, an option, a result), whether or
  not it holds views, any number of readers, and any context that allows it
  (`HandOK`):

  - `hands_typed`: `x`'s value moves into the first reader's cell `c`, an
    option that owns what that reader owns, and every reader reads it there;
  - `handOverGive_typed`: … and `x` is given a new value: `= x n`.

  What the context says afterwards: the readers are live and read the cell
  (`give_reader`), `x` owns its new value (`give_owner`), and a binding that
  views none of them is as it was (`give_other`). A value that holds views
  takes them along: the cell and each reader hold what `x` held, and `x` what
  the new value did. They may be views of anything but the names of the
  hand-over itself. So `memory_safe` and `no_leak_end` hold of every program
  the calculus types with hand-overs anywhere in it: in a loop, under a
  condition, of several owners one after the other. A part of an owner's
  value: `A2/PartOver.lean`.
-/

namespace A2.HandOver

open A2.DynCell (NoRootb str)

variable {P : Prog} {ξ : Exits}

/-- An effect on a binding that `E` does not depend on leaves it as it is. -/
theorem killE_off {e : Eff} {hv : Bool} {v : Var} {E : Entry} (h : v ∉ roots E.vdeps) : killE e hv v E = E := by
  have hh : hits e hv v E = false := by
    unfold hits
    rw [Bool.and_eq_false_iff]; right
    rw [List.any_eq_false]
    intro d hd hc
    simp only [Bool.and_eq_true, beq_iff_eq] at hc
    exact h (hc.1 ▸ List.mem_map_of_mem hd)
  simp [killE, hh]

/-! ### The statements -/

/-- Each of `bs` reads what the cell `c` holds. -/
def readAll (c : Var) : List Var → Stmt
  | [] => .skip
  | b :: bs => .seq (.assign b (.getr c)) (readAll c bs)

/-- `x`'s value goes to the cell `c`, and `bs` read it there. -/
def hands (x c : Var) (bs : List Var) (a : Ty) : Stmt := .seq (.assign c (.inr a x)) (readAll c bs)

/-- `= x n` while `bs` read `x`'s value. -/
def handOverGive (x c : Var) (bs : List Var) (n : Var) (a : Ty) : Stmt :=
  .seq (hands x c bs a) (.assign x (.var n))

theorem readAll_src (c : Var) : ∀ bs, (readAll c bs).src = true
  | [] => rfl
  | _ :: bs => by simp [readAll, Stmt.src, readAll_src c bs]

/-! ### The entries and the contexts -/

/-- A live owner that holds the views `D`. -/
def ownE (τ : Ty) (D : List Dep) : Entry := ⟨τ, .own, true, [], D, false, false, false, false⟩
/-- The first reader's cell, with the old value. -/
def cellE (a τ : Ty) (D : List Dep) : Entry := ⟨.sum a τ, .own, true, [], D, false, false, false, false⟩
/-- A reader, which reads the cell. -/
def readE (c : Var) (τ : Ty) (D : List Dep) : Entry :=
  ⟨τ, .bor, true, ⟨c, .inner⟩ :: projHeld true τ D, D, false, false, false, false⟩
/-- A binding whose value moved away. -/
def goneE (E : Entry) : Entry := { E with live := false, dtor := false }

/-- `x`'s value in the cell. -/
def ctxC (Γ : Ctx) (x c : Var) (a τ : Ty) (Ex : Entry) : Ctx :=
  setE (kill .replace false c (setE (kill .replace false x Γ) x (goneE Ex))) c (cellE a τ Ex.held)
/-- `bs`, one after the other, pointed at the cell. -/
def ctxR (Γ : Ctx) (c : Var) (τ : Ty) (D : List Dep) : List Var → Ctx
  | [] => Γ
  | b :: bs => ctxR (setE (kill .replace false b Γ) b (readE c τ D)) c τ D bs

/-- What a hand-over of `x`'s value to `bs`, by the cell `c`, asks of the
    context it happens in. -/
structure HandOK (Γ : Ctx) (F : List Var) (x c : Var) (bs : List Var) (a τ : Ty) (Ex Ec : Entry) : Prop where
  hx : Γ x = some Ex
  xl : Ex.live = true
  xm : Ex.mode = .own
  xt : Ex.ty = τ
  /-- it views none of the names of the hand-over -/
  xh : ∀ v, v = x ∨ v = c ∨ v ∈ bs → v ∉ roots Ex.held
  xb : Ex.dbind = false
  /-- a value that owns something -/
  to : τ.owning = true
  hc : Γ c = some Ec
  cm : Ec.mode = .own
  ct : Ec.ty = .sum a τ
  cb : Ec.dbind = false
  aok : a.ok = true
  asf : a.sliceFlat = true
  /-- each reader is a borrow of a value of that type, live or not -/
  hb : ∀ b ∈ bs, ∃ Eb, Γ b = some Eb ∧ Eb.mode = .bor ∧ Eb.ty = τ ∧ Eb.dbind = false
  ne : x ≠ c ∧ x ∉ bs ∧ c ∉ bs
  nF : x ∉ F ∧ c ∉ F ∧ ∀ b ∈ bs, b ∉ F
  ok : ∀ v, v = x ∨ v = c ∨ v ∈ bs → EndOK Γ v
  /-- no borrowed parameter views them: it is older than they are -/
  rb : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ v, v = x ∨ v = c ∨ v ∈ bs → v ∉ roots E.vdeps

section
variable {Γ : Ctx} {F : List Var} {x c : Var} {bs : List Var} {a τ : Ty} {Ex Ec : Entry} {D : List Dep}

theorem ownE_vdeps (τ : Ty) (D : List Dep) : (ownE τ D).vdeps = D := by simp [ownE, Entry.vdeps, Mode.ownSlot]
theorem cellE_vdeps (a τ : Ty) (D : List Dep) : (cellE a τ D).vdeps = D := by simp [cellE, Entry.vdeps, Mode.ownSlot]

/-- What a reader depends on: the cell, and what the value views. -/
theorem readE_off {v : Var} (hc : v ≠ c) (hD : v ∉ roots D) : v ∉ roots (readE c τ D).vdeps := by
  intro hv
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hv
  simp only [readE, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ite_false, List.mem_append, List.mem_cons] at hd
  rcases hd with (rfl | hd) | hd
  · exact hc rfl
  · exact hD (List.mem_map_of_mem (projHeld_sub _ _ _ hd))
  · exact hD (List.mem_map_of_mem hd)

theorem ownFree_of {v : Var} {E : Entry} (h : v ∉ roots E.held) : OwnFree v E :=
  fun _ hd _ hr => h (hr ▸ List.mem_map_of_mem hd)

theorem owning_flat {τ : Ty} (h : τ.owning = true) : τ.sliceFlat = true := by
  cases τ <;> first | rfl | cases h

theorem projE_cell {c : Var} (h : τ.owning = true) : projE c (cellE a τ D) τ = readE c τ D := by
  cases τ <;> first
    | (cases h; done)
    | simp [projE, projDeps, cellE, readE, Mode.ownSlot]

theorem HandOK.killFrame (h : HandOK Γ F x c bs a τ Ex Ec) {Γ' : Ctx} (hf : FrameOK Γ Γ') {v : Var}
    (hv : v = x ∨ v = c ∨ v ∈ bs) : FrameOK Γ (kill .replace false v Γ') :=
  hf.kill _ _ _ (fun p E hp hm => killE_off (h.rb p E (hf.1 p E hp hm) hm v hv))

theorem HandOK.endOK (h : HandOK Γ F x c bs a τ Ex Ec) {Γ' : Ctx} (hf : FrameOK Γ Γ') {v : Var}
    (hv : v = x ∨ v = c ∨ v ∈ bs) : EndOK Γ' v :=
  ⟨hf.noPin (h.ok v hv).1, hf.dtorSafe (h.ok v hv).2.1, hf.dbindSafe (h.ok v hv).2.2⟩

theorem HandOK.frameX (h : HandOK Γ F x c bs a τ Ex Ec) :
    FrameOK Γ (setE (kill .replace false x Γ) x (goneE Ex)) :=
  (h.killFrame (.refl Γ) (Or.inl rfl)).setE (by simp [goneE, h.xm]) rfl (by simp [goneE, h.xb])

theorem HandOK.frameC (h : HandOK Γ F x c bs a τ Ex Ec) : FrameOK Γ (ctxC Γ x c a τ Ex) :=
  (h.killFrame h.frameX (by simp)).setE (by simp [cellE]) rfl rfl

/-- Pointing readers at a cell that holds a value is typed, whatever they read
    before, and leaves the frame what it was. -/
theorem readAll_typed (h : HandOK Γ F x c bs a τ Ex Ec) : ∀ (rs : List Var), (∀ b ∈ rs, b ∈ bs) →
    ∀ Γ', FrameOK Γ Γ' → Γ' c = some (cellE a τ Ex.held) →
      (∀ b ∈ rs, ∃ Eb, Γ' b = some Eb ∧ Eb.mode = .bor ∧ Eb.ty = τ ∧ Eb.dbind = false) →
      StmtT P ξ Γ' F (readAll c rs) (ctxR Γ' c τ Ex.held rs) ∧ FrameOK Γ (ctxR Γ' c τ Ex.held rs)
  | [], _, Γ', hf, _, _ => ⟨.skip, hf⟩
  | b :: rs, hin, Γ', hf, hc, hr => by
    have hbs := hin b (by simp)
    have hcb : c ≠ b := fun e => h.ne.2.2 (e ▸ hbs)
    have hbD := h.xh b (by simp [hbs])
    obtain ⟨Eb, hb, hbm, hbt, hbd⟩ := hr b (by simp)
    have hg : RhsT Γ' F (.getr c) (readE c τ Ex.held) Γ' := by
      rw [← projE_cell (a := a) h.to]; exact RhsT.getr_unfresh hc rfl rfl
    have ho := h.endOK hf (v := b) (by simp [hbs])
    have hs := StmtT.assign (P := P) (ξ := ξ) (Ex := Eb) (E := readE c τ Ex.held) hb (h.nF.2.2 b hbs)
      (Or.inr (Or.inr ⟨hbm, rfl⟩)) hg (by simp [readE, hbt])
      (readE_off (Ne.symm hcb) hbD) (by simp [hb]) ho.1 ho.2.1 hbd
      (.triv (fun _ => ⟨by simp, by simp⟩))
    rw [hbm] at hs
    have hf' : FrameOK Γ (setE (kill .replace false b Γ') b (readE c τ Ex.held)) :=
      (h.killFrame hf (by simp [hbs])).setE (by simp [readE]) rfl rfl
    have hc' : setE (kill .replace false b Γ') b (readE c τ Ex.held) c = some (cellE a τ Ex.held) := by
      have hn : killE .replace false b (cellE a τ Ex.held) = cellE a τ Ex.held :=
        killE_off (by rw [cellE_vdeps]; exact hbD)
      simp [setE, kill, hcb, hc, hn]
    have hr' : ∀ r ∈ rs, ∃ Er, setE (kill .replace false b Γ') b (readE c τ Ex.held) r = some Er ∧ Er.mode = .bor ∧
        Er.ty = τ ∧ Er.dbind = false := by
      intro r hrr
      by_cases hrb : r = b
      · subst hrb; exact ⟨readE c τ Ex.held, by simp [setE], rfl, rfl, rfl⟩
      · obtain ⟨Er, h1, h2, h3, h4⟩ := hr r (by simp [hrr])
        exact ⟨killE .replace false b Er, by simp [setE, kill, hrb, h1], by rw [killE_mode]; exact h2,
          by rw [killE_ty]; exact h3, by rw [killE_dbind]; exact h4⟩
    obtain ⟨ht, hfr⟩ := readAll_typed h rs (fun r hrr => hin r (by simp [hrr])) _ hf' hc' hr'
    exact ⟨.seq (readAll_src c rs) hs ht, hfr⟩

/-- A binding that depends on none of the readers, and is none, is as it was. -/
theorem ctxR_other {Γ' : Ctx} {v : Var} {E : Entry} : ∀ (rs : List Var), v ∉ rs →
    (∀ b ∈ rs, b ∉ roots E.vdeps) → Γ' v = some E → ctxR Γ' c τ D rs v = some E := by
  intro rs
  induction rs generalizing Γ' with
  | nil => intro _ _ h; exact h
  | cons b rs ih =>
    intro hv hd h
    simp only [List.mem_cons, not_or] at hv
    exact ih hv.2 (fun r hr => hd r (by simp [hr])) (by simp [setE, kill, hv.1, h, killE_off (hd b (by simp))])

theorem ctxR_reader {Γ' : Ctx} {b : Var} : ∀ (rs : List Var), c ∉ rs → (∀ r ∈ rs, r ∉ roots D) → b ∈ rs →
    ctxR Γ' c τ D rs b = some (readE c τ D) := by
  intro rs
  induction rs generalizing Γ' with
  | nil => intro _ _ h; cases h
  | cons r rs ih =>
    intro hc hD hb
    simp only [List.mem_cons, not_or] at hc
    have hD' : ∀ r ∈ rs, r ∉ roots D := fun s hs => hD s (by simp [hs])
    by_cases hbr : b ∈ rs
    · exact ih hc.2 hD' hbr
    · have : b = r := by simpa [hbr] using hb
      subst this
      exact ctxR_other rs hbr (fun s hs => readE_off (by rintro rfl; exact hc.2 hs) (hD' s hs)) (by simp [setE])

/-- What a hand-over leaves. -/
def handsCtx (Γ : Ctx) (x c : Var) (bs : List Var) (a τ : Ty) (Ex : Entry) : Ctx :=
  ctxR (ctxC Γ x c a τ Ex) c τ Ex.held bs

/-- **The hand-over is typed in every context that allows it.** -/
theorem hands_typed (h : HandOK Γ F x c bs a τ Ex Ec) :
    StmtT P ξ Γ F (hands x c bs a) (handsCtx Γ x c bs a τ Ex) ∧ FrameOK Γ (handsCtx Γ x c bs a τ Ex) := by
  obtain ⟨hxc, hxbs, hcbs⟩ := h.ne
  obtain ⟨hxF, hcF, hbF⟩ := h.nF
  have hX := h.endOK (.refl Γ) (v := x) (Or.inl rfl)
  have hp : PushArg Γ F x Ex Ex.ty Ex.held (setE (kill .replace false x Γ) x (goneE Ex)) :=
    PushArg.move (by rw [h.xt]; exact h.to) h.xm hxF hX.1 hX.2.1 (ownFree_of (h.xh x (by simp)))
  have hr : RhsT Γ F (.inr a x) (cellE a τ Ex.held) (setE (kill .replace false x Γ) x (goneE Ex)) := by
    have := RhsT.inr (a := a) h.hx h.xl hp h.aok ⟨by rw [h.xt]; exact owning_flat h.to, h.asf⟩
    rwa [h.xt] at this
  have hC := h.endOK h.frameX (v := c) (by simp)
  have hs := StmtT.assign (P := P) (ξ := ξ) (Ex := Ec) (E := cellE a τ Ex.held) h.hc hcF (Or.inl ⟨h.cm, rfl⟩) hr
    (by simp [cellE, h.ct]) (by rw [cellE_vdeps]; exact h.xh c (by simp))
    (by simp [setE, kill, Ne.symm hxc, h.hc]) (h.endOK (.refl Γ) (v := c) (by simp)).1 hC.2.1 h.cb
    (.triv (fun _ => ⟨by simp, by simp⟩))
  rw [h.cm] at hs
  have hR := readAll_typed (P := P) (ξ := ξ) h bs (fun _ hb => hb) _ h.frameC (by simp [ctxC, setE]) (fun b hb => by
    obtain ⟨Eb, h1, h2, h3, h4⟩ := h.hb b hb
    have hbx : b ≠ x := fun e => hxbs (e ▸ hb)
    have hbc : b ≠ c := fun e => hcbs (e ▸ hb)
    refine ⟨killE .replace false c (killE .replace false x Eb), by simp [ctxC, setE, kill, h1, hbc, hbx],
      by simp only [killE_mode]; exact h2, by simp only [killE_ty]; exact h3, by simp only [killE_dbind]; exact h4⟩)
  exact ⟨.seq (readAll_src c bs) hs hR.1, hR.2⟩

theorem hand_reader (h : HandOK Γ F x c bs a τ Ex Ec) {b : Var} (hb : b ∈ bs) :
    handsCtx Γ x c bs a τ Ex b = some (readE c τ Ex.held) :=
  ctxR_reader bs h.ne.2.2 (fun r hr => h.xh r (by simp [hr])) hb

theorem hand_cell (h : HandOK Γ F x c bs a τ Ex Ec) : handsCtx Γ x c bs a τ Ex c = some (cellE a τ Ex.held) :=
  ctxR_other bs h.ne.2.2 (fun b hb => by rw [cellE_vdeps]; exact h.xh b (by simp [hb])) (by simp [ctxC, setE])

/-- `x` is there, its value gone. -/
theorem hand_owner (h : HandOK Γ F x c bs a τ Ex Ec) : handsCtx Γ x c bs a τ Ex x = some (goneE Ex) := by
  have hv : (goneE Ex).vdeps = Ex.held := by simp [goneE, Entry.vdeps, h.xm, Mode.ownSlot]
  refine ctxR_other bs h.ne.2.1 (fun b hb => by rw [hv]; exact h.xh b (by simp [hb])) ?_
  simp [ctxC, setE, kill, h.ne.1, killE_off (hv ▸ h.xh c (by simp) : c ∉ roots (goneE Ex).vdeps)]

/-- A binding that depends on none of them is as it was. -/
theorem hand_other {v : Var} {E : Entry} (hv : Γ v = some E)
    (hne : v ≠ x ∧ v ≠ c ∧ v ∉ bs)
    (hd : x ∉ roots E.vdeps ∧ c ∉ roots E.vdeps ∧ ∀ b ∈ bs, b ∉ roots E.vdeps) :
    handsCtx Γ x c bs a τ Ex v = some E :=
  ctxR_other bs hne.2.2 hd.2.2 (by simp [ctxC, setE, kill, hne.1, hne.2.1, hv, killE_off hd.1, killE_off hd.2.1])

/-! ### … and the owner is given a new value -/

/-- The new value's binding: a live owner of its own, moved into `x`. -/
structure NewOK (Γ : Ctx) (F : List Var) (n : Var) (τ : Ty) (En : Entry) : Prop where
  hn : Γ n = some En
  nl : En.live = true
  nm : En.mode = .own
  nt : En.ty = τ
  nh : n ∉ roots En.held
  nd : En.dbind = false
  nF : n ∉ F
  ok : EndOK Γ n
  rb : ∀ p E, Γ p = some E → E.mode = .rootb → n ∉ roots E.vdeps

variable {n : Var} {En : Entry}

theorem NewOK.vdeps {n : Var} {En : Entry} (hn : NewOK Γ F n τ En) : En.vdeps = En.held := by
  simp [Entry.vdeps, hn.nm, Mode.ownSlot]

def giveCtx (Γ : Ctx) (x c : Var) (bs : List Var) (n : Var) (a τ : Ty) (Ex En : Entry) : Ctx :=
  setE (kill .replace false x (setE (kill .replace false n (handsCtx Γ x c bs a τ Ex)) n (goneE En))) x (ownE τ En.held)

/-- What the new value `n` is to the hand-over: another name, which views none
    of the others, and which the old value does not view. -/
structure ApartOK (x c : Var) (bs : List Var) (n : Var) (Ex En : Entry) : Prop where
  ne : n ≠ x ∧ n ≠ c ∧ n ∉ bs
  old : n ∉ roots Ex.held
  new : ∀ v, v = x ∨ v = c ∨ v ∈ bs → v ∉ roots En.held

theorem NewOK.gone {n : Var} {En : Entry} (hn : NewOK Γ F n τ En) {Γ' : Ctx} (hf : FrameOK Γ Γ') :
    FrameOK Γ (setE (kill .replace false n Γ') n (goneE En)) :=
  (hf.kill _ _ _ (fun p E hp hm => killE_off (hn.rb p E (hf.1 p E hp hm) hm))).setE
    (by simp [goneE, hn.nm]) rfl (by simp [goneE, hn.nd])

/-- **`= x n` with any number of names reading `x`'s old value.** -/
theorem handOverGive_typed (h : HandOK Γ F x c bs a τ Ex Ec) (hn : NewOK Γ F n τ En) (hA : ApartOK x c bs n Ex En) :
    StmtT P ξ Γ F (handOverGive x c bs n a) (giveCtx Γ x c bs n a τ Ex En) := by
  obtain ⟨hs, hf⟩ := hands_typed (P := P) (ξ := ξ) h
  have hN : handsCtx Γ x c bs a τ Ex n = some En := hand_other hn.hn hA.ne (by
    rw [hn.vdeps]; exact ⟨hA.new x (by simp), hA.new c (by simp), fun b hb => hA.new b (by simp [hb])⟩)
  have hr : RhsT (handsCtx Γ x c bs a τ Ex) F (.var n) (ownE τ En.held)
      (setE (kill .replace false n (handsCtx Γ x c bs a τ Ex)) n (goneE En)) := by
    have := RhsT.moveOwn (F := F) hN hn.nl (by rw [hn.nm]; exact Or.inl rfl) hn.nF (hf.noPin hn.ok.1)
      (hf.dtorSafe hn.ok.2.1) (ownFree_of hn.nh)
    have e : (⟨En.ty, .own, true, [], En.held, false, false, false, false⟩ : Entry) = ownE τ En.held := by
      simp [ownE, hn.nt]
    rw [e] at this; exact this
  have ha := StmtT.assign (P := P) (ξ := ξ) (Ex := goneE Ex) (E := ownE τ En.held) (hand_owner h) h.nF.1
    (Or.inl ⟨by simp [goneE, h.xm], rfl⟩) hr (by simp [ownE, goneE, h.xt])
    (by rw [ownE_vdeps]; exact hA.new x (by simp))
    (by simp [setE, kill, Ne.symm hA.ne.1, hand_owner h]) (h.endOK hf (v := x) (by simp)).1
    (h.endOK (hn.gone hf) (v := x) (by simp)).2.1 (by simp [goneE, h.xb]) (.triv (fun _ => ⟨by simp, by simp⟩))
  have hb : ({ (Rhs.var n).bindE x (ownE τ En.held) with mode := (goneE Ex).mode } : Entry) = ownE τ En.held := by
    have hm : A2.rootTo n x En.held = En.held :=
      rootTo_of_not (fun d hd e => hn.nh (e ▸ List.mem_map_of_mem hd))
    simp [Rhs.bindE, ownE, Entry.rootTo, hm, goneE, h.xm]
  rw [hb] at ha
  exact .seq rfl hs ha

theorem give_frame (h : HandOK Γ F x c bs a τ Ex Ec) (hn : NewOK Γ F n τ En) :
    FrameOK Γ (giveCtx Γ x c bs n a τ Ex En) :=
  (h.killFrame (hn.gone (hands_typed (P := []) (ξ := .none) h).2) (by simp)).setE (by simp [ownE]) rfl rfl

theorem give_owner : giveCtx Γ x c bs n a τ Ex En x = some (ownE τ En.held) := by simp [giveCtx, setE]

/-- Each reader is live, and reads the old value in the cell: the new value of
    `x` ended none of them. -/
theorem give_reader (h : HandOK Γ F x c bs a τ Ex Ec) (hA : ApartOK x c bs n Ex En) {b : Var} (hb : b ∈ bs) :
    giveCtx Γ x c bs n a τ Ex En b = some (readE c τ Ex.held) := by
  have hbx : b ≠ x := fun e => h.ne.2.1 (e ▸ hb)
  have hbn : b ≠ n := fun e => hA.ne.2.2 (e ▸ hb)
  simp [giveCtx, setE, kill, hbx, hbn, hand_reader h hb, killE_off (readE_off (τ := τ) h.ne.1 (h.xh x (by simp))),
    killE_off (readE_off (τ := τ) hA.ne.2.1 hA.old)]

theorem give_other {v : Var} {E : Entry} (hv : Γ v = some E)
    (hne : v ≠ x ∧ v ≠ c ∧ v ∉ bs ∧ v ≠ n)
    (hd : x ∉ roots E.vdeps ∧ c ∉ roots E.vdeps ∧ (∀ b ∈ bs, b ∉ roots E.vdeps) ∧ n ∉ roots E.vdeps) :
    giveCtx Γ x c bs n a τ Ex En v = some E := by
  have h1 := hand_other (Ex := Ex) (a := a) (τ := τ) hv ⟨hne.1, hne.2.1, hne.2.2.1⟩ ⟨hd.1, hd.2.1, hd.2.2.1⟩
  simp [giveCtx, setE, kill, hne.1, hne.2.2.2, h1, killE_off hd.1, killE_off hd.2.2.2]

end

/-! ### It applies

    `: ~ String other ( mk )`, `o` and `p` read it by name, `= other n`. The
    cell is 3, the new value 7. -/

/-- `other` 1, its cell 3, `o` 4 and `p` 6, the new value 7. -/
def ctxW : Ctx
  | 1 => some (ownE str [])
  | 3 => some Enone
  | 4 => some Eoth
  | 6 => some Eoth
  | 7 => some (ownE str [])
  | _ => none

theorem ctxW_noRootb : NoRootb ctxW := by
  intro v E h
  match v with
  | 0 | 2 | 5 | (n + 8) => cases h
  | 1 | 3 | 4 | 6 | 7 => cases h; exact ⟨by decide, rfl, rfl⟩

theorem ctxW_new : NewOK ctxW [] 7 str (ownE str []) where
  hn := rfl
  nl := rfl
  nm := rfl
  nt := rfl
  nh := by simp [ownE, roots]
  nd := rfl
  nF := by simp
  ok := ctxW_noRootb.endOK 7
  rb := fun p E hp hm => absurd hm (ctxW_noRootb p E hp).1

theorem ctxW_ok : HandOK ctxW [] 1 3 [4, 6] .int str (ownE str []) Enone where
  hx := rfl
  xl := rfl
  xm := rfl
  xt := rfl
  xh := fun _ _ => by simp [ownE, roots]
  xb := rfl
  to := rfl
  hc := rfl
  cm := rfl
  ct := rfl
  cb := rfl
  aok := rfl
  asf := rfl
  hb := by
    intro b hb
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hb
    rcases hb with rfl | rfl <;> exact ⟨Eoth, rfl, rfl, rfl, rfl⟩
  ne := by decide
  nF := by simp
  ok := fun v _ => ctxW_noRootb.endOK v
  rb := fun p E hp hm => absurd hm (ctxW_noRootb p E hp).1

/-- Two readers of a whole owner: both read its old value after it is given
    another. -/
theorem two_readers : ∃ Δ, StmtT P .none ctxW [] (handOverGive 1 3 [4, 6] 7 .int) Δ ∧
    Δ 4 = some (readE 3 str []) ∧ Δ 6 = some (readE 3 str []) ∧ Δ 1 = some (ownE str []) :=
  have hA : ApartOK 1 3 [4, 6] 7 (ownE str []) (ownE str []) :=
    ⟨by decide, by simp [ownE, roots], fun _ _ => by simp [ownE, roots]⟩
  ⟨_, handOverGive_typed ctxW_ok ctxW_new hA, give_reader ctxW_ok hA (by simp), give_reader ctxW_ok hA (by simp),
    give_owner⟩

end A2.HandOver

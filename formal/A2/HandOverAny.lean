module

public import A2.HandOver
public import A2.EnvHand

@[expose] public section

/-!
  A2 — the hand-over of an owner's old value to the bindings that read it,
  in any program (`A2/HANDOVER_DESIGN.md`, AGORA-1670).

  `A2/HandOver.lean` types two programs that hand a value over. Here the
  hand-over is a typing rule of its own, for an owner of any type that owns
  something and holds no view (a `String`, a `Vec`, a struct, an option, a
  result), any number of readers, and any context that allows it (`HandOK`):

  - `hands_typed`: `x`'s value moves into the first reader's cell `c`, an
    option that owns what that reader owns, and every reader reads it there;
  - `handOverGive_typed`: … and `x` is given a new value: `= x n`;
  - `fieldOver_typed`: the same of the first field of a struct, replaced in
    place: `= . o f n`, the struct taken apart and put together again.

  What the context says afterwards: the readers are live and read the cell
  (`give_reader`, `field_reader`), `x` or the struct owns its new value
  (`give_owner`, `field_owner`), and a binding that views none of them is as
  it was (`give_other`, `field_other`). So `memory_safe` and `no_leak_end`
  hold of every program the calculus types with hand-overs anywhere in it: in
  a loop, under a condition, of several owners one after the other.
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

/-- `= . o f n` while `bs` read that field: `o` is taken apart into it, `y`,
    and the rest, `z`, and put together again with `n`. -/
def fieldOver (o c : Var) (bs : List Var) (y z n : Var) (a : Ty) : Stmt :=
  .unpair o y z (.seq (hands y c bs a) (.assign o (.pair n z)))

theorem readAll_src (c : Var) : ∀ bs, (readAll c bs).src = true
  | [] => rfl
  | _ :: bs => by simp [readAll, Stmt.src, readAll_src c bs]

/-! ### The entries and the contexts -/

/-- A live owner that holds no view. -/
def ownE (τ : Ty) : Entry := ⟨τ, .own, true, [], [], false, false, false, false⟩
/-- The first reader's cell, with the old value. -/
def cellE (a τ : Ty) : Entry := ⟨.sum a τ, .own, true, [], [], false, false, false, false⟩
/-- A reader, which reads the cell. -/
def readE (c : Var) (τ : Ty) : Entry := ⟨τ, .bor, true, [⟨c, .inner⟩], [], false, false, false, false⟩
/-- A binding whose value moved away. -/
def goneE (E : Entry) : Entry := { E with live := false, dtor := false }

/-- `x`'s value in the cell. -/
def ctxC (Γ : Ctx) (x c : Var) (a τ : Ty) (Ex : Entry) : Ctx :=
  setE (kill .replace false c (setE (kill .replace false x Γ) x (goneE Ex))) c (cellE a τ)
/-- `bs`, one after the other, pointed at the cell. -/
def ctxR (Γ : Ctx) (c : Var) (τ : Ty) : List Var → Ctx
  | [] => Γ
  | b :: bs => ctxR (setE (kill .replace false b Γ) b (readE c τ)) c τ bs

/-- What a hand-over of `x`'s value to `bs`, by the cell `c`, asks of the
    context it happens in. -/
structure HandOK (Γ : Ctx) (F : List Var) (x c : Var) (bs : List Var) (a τ : Ty) (Ex Ec : Entry) : Prop where
  hx : Γ x = some Ex
  xl : Ex.live = true
  xm : Ex.mode = .own
  xt : Ex.ty = τ
  xh : Ex.held = []
  xb : Ex.dbind = false
  /-- a value that owns something; one that holds a view is not covered -/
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
variable {Γ : Ctx} {F : List Var} {x c : Var} {bs : List Var} {a τ : Ty} {Ex Ec : Entry}

theorem owning_flat {τ : Ty} (h : τ.owning = true) : τ.sliceFlat = true := by
  cases τ <;> first | rfl | cases h

theorem projE_cell {c : Var} (h : τ.owning = true) : projE c (cellE a τ) τ = readE c τ := by
  cases τ <;> first
    | (cases h; done)
    | simp [projE, projDeps, projHeld, cellE, readE, Mode.ownSlot]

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
    ∀ Γ', FrameOK Γ Γ' → Γ' c = some (cellE a τ) →
      (∀ b ∈ rs, ∃ Eb, Γ' b = some Eb ∧ Eb.mode = .bor ∧ Eb.ty = τ ∧ Eb.dbind = false) →
      StmtT P ξ Γ' F (readAll c rs) (ctxR Γ' c τ rs) ∧ FrameOK Γ (ctxR Γ' c τ rs)
  | [], _, Γ', hf, _, _ => ⟨.skip, hf⟩
  | b :: rs, hin, Γ', hf, hc, hr => by
    have hbs := hin b (by simp)
    have hcb : c ≠ b := fun e => h.ne.2.2 (e ▸ hbs)
    obtain ⟨Eb, hb, hbm, hbt, hbd⟩ := hr b (by simp)
    have hg : RhsT Γ' F (.getr c) (readE c τ) Γ' := by
      rw [← projE_cell (a := a) h.to]; exact RhsT.getr_unfresh hc rfl rfl
    have ho := h.endOK hf (v := b) (by simp [hbs])
    have hs := StmtT.assign (P := P) (ξ := ξ) (Ex := Eb) (E := readE c τ) hb (h.nF.2.2 b hbs)
      (Or.inr (Or.inr ⟨hbm, rfl⟩)) hg (by simp [readE, hbt])
      (by simp [readE, Entry.vdeps, Mode.ownSlot, roots, Ne.symm hcb]) (by simp [hb]) ho.1 ho.2.1 hbd
      (.triv (fun _ => ⟨by simp, by simp⟩))
    rw [hbm] at hs
    have hf' : FrameOK Γ (setE (kill .replace false b Γ') b (readE c τ)) :=
      (h.killFrame hf (by simp [hbs])).setE (by simp [readE]) rfl rfl
    have hc' : setE (kill .replace false b Γ') b (readE c τ) c = some (cellE a τ) := by
      have hn : killE .replace false b (cellE a τ) = cellE a τ := killE_nil rfl _ _ _
      simp [setE, kill, hcb, hc, hn]
    have hr' : ∀ r ∈ rs, ∃ Er, setE (kill .replace false b Γ') b (readE c τ) r = some Er ∧ Er.mode = .bor ∧
        Er.ty = τ ∧ Er.dbind = false := by
      intro r hrr
      by_cases hrb : r = b
      · subst hrb; exact ⟨readE c τ, by simp [setE], rfl, rfl, rfl⟩
      · obtain ⟨Er, h1, h2, h3, h4⟩ := hr r (by simp [hrr])
        exact ⟨killE .replace false b Er, by simp [setE, kill, hrb, h1], by rw [killE_mode]; exact h2,
          by rw [killE_ty]; exact h3, by rw [killE_dbind]; exact h4⟩
    obtain ⟨ht, hfr⟩ := readAll_typed h rs (fun r hrr => hin r (by simp [hrr])) _ hf' hc' hr'
    exact ⟨.seq (readAll_src c rs) hs ht, hfr⟩

theorem ctxR_cell {Γ' : Ctx} : ∀ (rs : List Var), c ∉ rs → Γ' c = some (cellE a τ) →
    ctxR Γ' c τ rs c = some (cellE a τ) := by
  intro rs
  induction rs generalizing Γ' with
  | nil => intro _ h; exact h
  | cons b rs ih =>
    intro hc h
    simp only [List.mem_cons, not_or] at hc
    exact ih hc.2 (by simp [setE, kill, hc.1, h, killE_nil (E := cellE a τ) rfl])

/-- A binding that depends on none of the readers, and is none, is as it was. -/
theorem ctxR_other {Γ' : Ctx} {v : Var} {E : Entry} : ∀ (rs : List Var), v ∉ rs →
    (∀ b ∈ rs, b ∉ roots E.vdeps) → Γ' v = some E → ctxR Γ' c τ rs v = some E := by
  intro rs
  induction rs generalizing Γ' with
  | nil => intro _ _ h; exact h
  | cons b rs ih =>
    intro hv hd h
    simp only [List.mem_cons, not_or] at hv
    exact ih hv.2 (fun r hr => hd r (by simp [hr])) (by simp [setE, kill, hv.1, h, killE_off (hd b (by simp))])

theorem ctxR_reader {Γ' : Ctx} {b : Var} : ∀ (rs : List Var), c ∉ rs → b ∈ rs →
    ctxR Γ' c τ rs b = some (readE c τ) := by
  intro rs
  induction rs generalizing Γ' with
  | nil => intro _ h; cases h
  | cons r rs ih =>
    intro hc hb
    simp only [List.mem_cons, not_or] at hc
    by_cases hbr : b ∈ rs
    · exact ih hc.2 hbr
    · have : b = r := by simpa [hbr] using hb
      subst this
      exact ctxR_other rs hbr (fun s hs => by
        simp only [readE, Entry.vdeps, Mode.ownSlot, roots, List.append_nil, List.map_cons, List.map_nil,
          List.mem_singleton, Bool.false_eq_true, ite_false]
        rintro rfl; exact hc.2 hs) (by simp [setE])

/-- What a hand-over leaves. -/
def handsCtx (Γ : Ctx) (x c : Var) (bs : List Var) (a τ : Ty) (Ex : Entry) : Ctx :=
  ctxR (ctxC Γ x c a τ Ex) c τ bs

/-- **The hand-over is typed in every context that allows it.** -/
theorem hands_typed (h : HandOK Γ F x c bs a τ Ex Ec) :
    StmtT P ξ Γ F (hands x c bs a) (handsCtx Γ x c bs a τ Ex) ∧ FrameOK Γ (handsCtx Γ x c bs a τ Ex) := by
  obtain ⟨hxc, hxbs, hcbs⟩ := h.ne
  obtain ⟨hxF, hcF, hbF⟩ := h.nF
  have hX := h.endOK (.refl Γ) (v := x) (Or.inl rfl)
  have hp : PushArg Γ F x Ex Ex.ty [] (setE (kill .replace false x Γ) x (goneE Ex)) := by
    have : PushArg Γ F x Ex Ex.ty Ex.held (setE (kill .replace false x Γ) x (goneE Ex)) :=
      PushArg.move (by rw [h.xt]; exact h.to) h.xm hxF hX.1 hX.2.1 (fun d hd => by rw [h.xh] at hd; cases hd)
    exact Eq.mp (congrArg (fun D => PushArg Γ F x Ex Ex.ty D _) h.xh) this
  have hr : RhsT Γ F (.inr a x) (cellE a τ) (setE (kill .replace false x Γ) x (goneE Ex)) := by
    have := RhsT.inr (a := a) h.hx h.xl hp h.aok ⟨by rw [h.xt]; exact owning_flat h.to, h.asf⟩
    rwa [h.xt] at this
  have hC := h.endOK h.frameX (v := c) (by simp)
  have hs := StmtT.assign (P := P) (ξ := ξ) (Ex := Ec) (E := cellE a τ) h.hc hcF (Or.inl ⟨h.cm, rfl⟩) hr
    (by simp [cellE, h.ct]) (by simp [cellE, Entry.vdeps, Mode.ownSlot, roots])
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
    handsCtx Γ x c bs a τ Ex b = some (readE c τ) := ctxR_reader bs h.ne.2.2 hb

theorem hand_cell (h : HandOK Γ F x c bs a τ Ex Ec) : handsCtx Γ x c bs a τ Ex c = some (cellE a τ) :=
  ctxR_cell bs h.ne.2.2 (by simp [ctxC, setE])

/-- `x` is there, its value gone. -/
theorem hand_owner (h : HandOK Γ F x c bs a τ Ex Ec) : handsCtx Γ x c bs a τ Ex x = some (goneE Ex) := by
  have hv : (goneE Ex).vdeps = [] := by simp [goneE, Entry.vdeps, h.xm, Mode.ownSlot, h.xh]
  refine ctxR_other bs h.ne.2.1 (by simp [hv, roots]) ?_
  simp [ctxC, setE, kill, h.ne.1, killE_nil hv]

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
  nh : En.held = []
  nd : En.dbind = false
  nF : n ∉ F
  ok : EndOK Γ n
  rb : ∀ p E, Γ p = some E → E.mode = .rootb → n ∉ roots E.vdeps

variable {n : Var} {En : Entry}

theorem NewOK.vdeps {n : Var} {En : Entry} (hn : NewOK Γ F n τ En) : En.vdeps = [] := by
  simp [Entry.vdeps, hn.nm, Mode.ownSlot, hn.nh]

def giveCtx (Γ : Ctx) (x c : Var) (bs : List Var) (n : Var) (a τ : Ty) (Ex En : Entry) : Ctx :=
  setE (kill .replace false x (setE (kill .replace false n (handsCtx Γ x c bs a τ Ex)) n (goneE En))) x (ownE τ)

/-- **`= x n` with any number of names reading `x`'s old value.** -/
theorem handOverGive_typed (h : HandOK Γ F x c bs a τ Ex Ec) (hn : NewOK Γ F n τ En)
    (hne : n ≠ x ∧ n ≠ c ∧ n ∉ bs) :
    StmtT P ξ Γ F (handOverGive x c bs n a) (giveCtx Γ x c bs n a τ Ex En) := by
  obtain ⟨hs, hf⟩ := hands_typed (P := P) (ξ := ξ) h
  have hN : handsCtx Γ x c bs a τ Ex n = some En := hand_other hn.hn hne (by simp [hn.vdeps, roots])
  have hr : RhsT (handsCtx Γ x c bs a τ Ex) F (.var n) (ownE τ)
      (setE (kill .replace false n (handsCtx Γ x c bs a τ Ex)) n (goneE En)) := by
    have := RhsT.moveOwn (F := F) hN hn.nl (by rw [hn.nm]; exact Or.inl rfl) hn.nF (hf.noPin hn.ok.1)
      (hf.dtorSafe hn.ok.2.1) (fun d hd => by rw [hn.nh] at hd; cases hd)
    have e : (⟨En.ty, .own, true, [], En.held, false, false, false, false⟩ : Entry) = ownE τ := by
      simp [ownE, hn.nt, hn.nh]
    rw [e] at this; exact this
  have hf' : FrameOK Γ (setE (kill .replace false n (handsCtx Γ x c bs a τ Ex)) n (goneE En)) :=
    (hf.kill _ _ _ (fun p E hp hm => killE_off (hn.rb p E (hf.1 p E hp hm) hm))).setE
      (by simp [goneE, hn.nm]) rfl (by simp [goneE, hn.nd])
  have ha := StmtT.assign (P := P) (ξ := ξ) (Ex := goneE Ex) (E := ownE τ) (hand_owner h) h.nF.1
    (Or.inl ⟨by simp [goneE, h.xm], rfl⟩) hr (by simp [ownE, goneE, h.xt])
    (by simp [ownE, Entry.vdeps, Mode.ownSlot, roots])
    (by simp [setE, kill, Ne.symm hne.1, hand_owner h]) (h.endOK hf (v := x) (by simp)).1
    (h.endOK hf' (v := x) (by simp)).2.1 (by simp [goneE, h.xb]) (.triv (fun _ => ⟨by simp, by simp⟩))
  have hb : ({ (Rhs.var n).bindE x (ownE τ) with mode := (goneE Ex).mode } : Entry) = ownE τ := by
    simp [Rhs.bindE, ownE, Entry.rootTo, A2.rootTo, goneE, h.xm]
  rw [hb] at ha
  exact .seq rfl hs ha

theorem give_owner : giveCtx Γ x c bs n a τ Ex En x = some (ownE τ) := by simp [giveCtx, setE]

/-- Each reader is live, and reads the old value in the cell: the new value of
    `x` ended none of them. -/
theorem give_reader (h : HandOK Γ F x c bs a τ Ex Ec) (hne : n ≠ x ∧ n ≠ c ∧ n ∉ bs) {b : Var} (hb : b ∈ bs) :
    giveCtx Γ x c bs n a τ Ex En b = some (readE c τ) := by
  have hbx : b ≠ x := fun e => h.ne.2.1 (e ▸ hb)
  have hbn : b ≠ n := fun e => hne.2.2 (e ▸ hb)
  have hk : ∀ v, v ≠ c → killE .replace false v (readE c τ) = readE c τ := fun v hv =>
    killE_off (by simp [readE, Entry.vdeps, Mode.ownSlot, roots, hv])
  simp [giveCtx, setE, kill, hbx, hbn, hand_reader h hb, hk x h.ne.1, hk n hne.2.1]

theorem give_other {v : Var} {E : Entry} (hv : Γ v = some E)
    (hne : v ≠ x ∧ v ≠ c ∧ v ∉ bs ∧ v ≠ n)
    (hd : x ∉ roots E.vdeps ∧ c ∉ roots E.vdeps ∧ (∀ b ∈ bs, b ∉ roots E.vdeps) ∧ n ∉ roots E.vdeps) :
    giveCtx Γ x c bs n a τ Ex En v = some E := by
  have h1 := hand_other (Ex := Ex) (a := a) (τ := τ) hv ⟨hne.1, hne.2.1, hne.2.2.1⟩ ⟨hd.1, hd.2.1, hd.2.2.1⟩
  simp [giveCtx, setE, kill, hne.1, hne.2.2.2, h1, killE_off hd.1, killE_off hd.2.2.2]

/-! ### A field replaced in place -/

variable {o y z : Var} {u : Ty} {Eo : Entry}

/-- What replacing the first field of the struct `o` asks: `o` is a live owner
    that holds no view, `y` and `z` are names for its two fields, and the
    cell, the readers and the new value are as they were. The rest of the
    struct, a `u`, is a number or owns something. -/
structure FieldOK (Γ : Ctx) (F : List Var) (o c : Var) (bs : List Var) (y z n : Var) (a τ u : Ty)
    (Eo Ec En : Entry) : Prop where
  ho : Γ o = some Eo
  ol : Eo.live = true
  om : Eo.mode = .own
  ot : Eo.ty = .prod τ u
  oh : Eo.held = []
  od : Eo.dbind = false
  to : τ.owning = true
  hu : u = .int ∨ u.owning = true
  /-- a value whose destructor runs is bound by `letd` -/
  td : τ.holdsDtor = false ∧ u.holdsDtor = false
  hc : Γ c = some Ec
  cm : Ec.mode = .own
  ct : Ec.ty = .sum a τ
  cb : Ec.dbind = false
  aok : a.ok = true
  asf : a.sliceFlat = true
  hb : ∀ b ∈ bs, ∃ Eb, Γ b = some Eb ∧ Eb.mode = .bor ∧ Eb.ty = τ ∧ Eb.dbind = false
  hn : NewOK Γ F n τ En
  hy : Γ y = none
  hz : Γ z = none
  yz : y ≠ z
  ne : o ≠ c ∧ o ∉ bs ∧ c ∉ bs ∧ n ≠ o ∧ n ≠ c ∧ n ∉ bs
  nF : o ∉ F ∧ c ∉ F ∧ y ∉ F ∧ z ∉ F ∧ ∀ b ∈ bs, b ∉ F
  ok : ∀ v, v = o ∨ v = c ∨ v ∈ bs ∨ v = y ∨ v = z → EndOK Γ v
  rb : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ v, v = o ∨ v = c ∨ v ∈ bs ∨ v = y ∨ v = z → v ∉ roots E.vdeps

/-- The rest of the struct, taken out of it. -/
def restE : Ty → Entry
  | .int => intE
  | u => ownE u

/-- The struct taken apart. -/
def ctxU (Γ : Ctx) (o y z : Var) (τ u : Ty) (Eo : Entry) : Ctx :=
  setE (setE (setE (kill .replace false o Γ) o (goneE Eo)) y (ownE τ)) z (restE u)

theorem restE_plain (u : Ty) : (restE u).mode ≠ .rootb ∧ (restE u).dtor = false ∧ (restE u).dbind = false ∧
    (restE u).live = true ∧ (restE u).ty = u ∧ (restE u).vdeps = [] := by
  cases u <;> simp [restE, ownE, intE, Entry.vdeps, Mode.ownSlot]

theorem bind_part {o v : Var} {t : Ty} {E : Entry} (hh : E.held = []) (h : t = .int ∨ t.owning = true) :
    (Rhs.var o).bindE v (compE E t) = restE t := by
  cases t <;> simp_all [Rhs.bindE, compE, restE, ownE, intE, Entry.rootTo, A2.rootTo, ownHeld, Ty.owning]

theorem restE_owning {t : Ty} (h : t.owning = true) : restE t = ownE t := by
  cases t <;> first | rfl | cases h

theorem FieldOK.frameU (h : FieldOK Γ F o c bs y z n a τ u Eo Ec En) : FrameOK Γ (ctxU Γ o y z τ u Eo) := by
  have h1 := (FrameOK.refl Γ).kill .replace false o
    (fun p E hp hm => killE_off (h.rb p E hp hm o (by simp)))
  exact ((h1.setE (w := o) (E := goneE Eo) (by simp [goneE, h.om]) rfl (by simp [goneE, h.od])).setE (w := y)
    (E := ownE τ) (by simp [ownE]) rfl rfl).setE (restE_plain u).1 (restE_plain u).2.1 (restE_plain u).2.2.1

theorem FieldOK.ends (h : FieldOK Γ F o c bs y z n a τ u Eo Ec En) {Γ' : Ctx} (hf : FrameOK Γ Γ') {v : Var}
    (hv : v = o ∨ v = c ∨ v ∈ bs ∨ v = y ∨ v = z) : EndOK Γ' v :=
  ⟨hf.noPin (h.ok v hv).1, hf.dtorSafe (h.ok v hv).2.1, hf.dbindSafe (h.ok v hv).2.2⟩

/-- Names not bound are none of the bindings. -/
theorem FieldOK.fresh (h : FieldOK Γ F o c bs y z n a τ u Eo Ec En) :
    (y ≠ o ∧ y ≠ c ∧ y ∉ bs ∧ y ≠ n) ∧ (z ≠ o ∧ z ≠ c ∧ z ∉ bs ∧ z ≠ n) := by
  have key : ∀ w, Γ w = none → w ≠ o ∧ w ≠ c ∧ w ∉ bs ∧ w ≠ n := fun w hw =>
    ⟨(by rintro rfl; rw [h.ho] at hw; cases hw), (by rintro rfl; rw [h.hc] at hw; cases hw),
      fun hb => (by obtain ⟨_, h1, _⟩ := h.hb w hb; rw [hw] at h1; cases h1),
      (by rintro rfl; rw [h.hn.hn] at hw; cases hw)⟩
  exact ⟨key y h.hy, key z h.hz⟩

/-- Inside, the field's own binding hands its value over. -/
theorem FieldOK.inner (h : FieldOK Γ F o c bs y z n a τ u Eo Ec En) :
    ∃ Ec', HandOK (ctxU Γ o y z τ u Eo) F y c bs a τ (ownE τ) Ec' := by
  obtain ⟨⟨hyo, hyc, hybs, hyn⟩, ⟨hzo, hzc, hzbs, hzn⟩⟩ := h.fresh
  obtain ⟨hoc, hobs, hcbs, hno, hnc, hnbs⟩ := h.ne
  refine ⟨killE .replace false o Ec, ?_⟩
  exact {
    hx := by simp [ctxU, setE, h.yz]
    xl := rfl
    xm := rfl
    xt := rfl
    xh := rfl
    xb := rfl
    to := h.to
    hc := by simp [ctxU, setE, kill, h.hc, Ne.symm hyc, Ne.symm hzc, Ne.symm hoc]
    cm := by rw [killE_mode]; exact h.cm
    ct := by rw [killE_ty]; exact h.ct
    cb := by rw [killE_dbind]; exact h.cb
    aok := h.aok
    asf := h.asf
    hb := fun b hb => by
      obtain ⟨Eb, h1, h2, h3, h4⟩ := h.hb b hb
      have e1 : b ≠ o := fun e => hobs (e ▸ hb)
      have e2 : b ≠ y := fun e => hybs (e ▸ hb)
      have e3 : b ≠ z := fun e => hzbs (e ▸ hb)
      exact ⟨killE .replace false o Eb, by simp [ctxU, setE, kill, h1, e1, e2, e3], by rw [killE_mode]; exact h2,
        by rw [killE_ty]; exact h3, by rw [killE_dbind]; exact h4⟩
    ne := ⟨hyc, hybs, hcbs⟩
    nF := ⟨h.nF.2.2.1, h.nF.2.1, h.nF.2.2.2.2⟩
    ok := fun v hv => h.ends h.frameU (by rcases hv with r | r | r <;> simp [r])
    rb := fun p E hp hm v hv => h.rb p E (h.frameU.1 p E hp hm) hm v (by rcases hv with r | r | r <;> simp [r]) }

/-- The contexts after the hand-over, and with the struct put together. -/
def fieldCtx (Γ : Ctx) (o c : Var) (bs : List Var) (y z n : Var) (a τ u : Ty) (Eo En : Entry) : Ctx :=
  let Γ1 := handsCtx (ctxU Γ o y z τ u Eo) y c bs a τ (ownE τ)
  let Γ2 := setE (kill .replace false n Γ1) n (goneE En)
  let Γ3 := if u = .int then Γ2 else setE (kill .replace false z Γ2) z (goneE (restE u))
  exitScope y (exitScope z (setE (kill .replace false o Γ3) o (ownE (.prod τ u))))

theorem NewOK.gone {n : Var} {En : Entry} (hn : NewOK Γ F n τ En) {Γ' : Ctx} (hf : FrameOK Γ Γ') :
    FrameOK Γ (setE (kill .replace false n Γ') n (goneE En)) :=
  (hf.kill _ _ _ (fun p E hp hm => killE_off (hn.rb p E (hf.1 p E hp hm) hm))).setE
    (by simp [goneE, hn.nm]) rfl (by simp [goneE, hn.nd])

/-- A live owner that holds no view, moved into a literal's field. -/
theorem push_own {Γ' : Ctx} {v : Var} {E : Entry} (ho : E.ty.owning = true) (hm : E.mode = .own) (hh : E.held = [])
    (hF : v ∉ F) (he : EndOK Γ' v) :
    PushArg Γ' F v E E.ty [] (setE (kill .replace false v Γ') v (goneE E)) := by
  have : PushArg Γ' F v E E.ty E.held (setE (kill .replace false v Γ') v (goneE E)) :=
    PushArg.move ho hm hF he.1 he.2.1 (fun d hd => by rw [hh] at hd; cases hd)
  exact Eq.mp (congrArg (fun D => PushArg Γ' F v E E.ty D _) hh) this

/-- **`= . o f n` with any number of names reading the field's old value.** -/
theorem fieldOver_typed (h : FieldOK Γ F o c bs y z n a τ u Eo Ec En) :
    StmtT P ξ Γ F (fieldOver o c bs y z n a) (fieldCtx Γ o c bs y z n a τ u Eo En) := by
  obtain ⟨⟨hyo, hyc, hybs, hyn⟩, ⟨hzo, hzc, hzbs, hzn⟩⟩ := h.fresh
  obtain ⟨hoc, hobs, hcbs, hno, hnc, hnbs⟩ := h.ne
  obtain ⟨hoF, hcF, hyF, hzF, hbF⟩ := h.nF
  obtain ⟨Ec', hi⟩ := h.inner
  have hO := h.ends (.refl Γ) (v := o) (by simp)
  have hgv : (goneE Eo).vdeps = [] := by simp [goneE, Entry.vdeps, h.om, Mode.ownSlot, h.oh]
  -- the hand-over, inside
  obtain ⟨hs, hf0⟩ := hands_typed (P := P) (ξ := (ξ.under y).under z) hi
  have hf1 : FrameOK Γ (handsCtx (ctxU Γ o y z τ u Eo) y c bs a τ (ownE τ)) :=
    ⟨fun p E hp hm => h.frameU.1 p E (hf0.1 p E hp hm) hm,
     fun v E hv hd => by
      obtain ⟨E1, h1, h2, h3, h4, h5⟩ := hf0.2.1 v E hv hd
      obtain ⟨E2, k1, k2, k3, k4, k5⟩ := h.frameU.2.1 v E1 h1 h2
      exact ⟨E2, k1, k2, k3.trans h3, k4.trans h4, k5.trans h5⟩,
     fun v E hv hd => by
      obtain ⟨E1, h1, h2, h3, h4, h5⟩ := hf0.2.2 v E hv hd
      obtain ⟨E2, k1, k2, k3, k4, k5⟩ := h.frameU.2.2 v E1 h1 h2
      exact ⟨E2, k1, k2, k3.trans h3, k4.trans h4, k5.trans h5⟩⟩
  have hn1 : handsCtx (ctxU Γ o y z τ u Eo) y c bs a τ (ownE τ) n = some En :=
    hand_other (by simp [ctxU, setE, kill, h.hn.hn, hno, Ne.symm hyn, Ne.symm hzn, killE_nil h.hn.vdeps])
      ⟨Ne.symm hyn, hnc, hnbs⟩ (by simp [h.hn.vdeps, roots])
  have hz1 : handsCtx (ctxU Γ o y z τ u Eo) y c bs a τ (ownE τ) z = some (restE u) :=
    hand_other (by simp [ctxU, setE]) ⟨Ne.symm h.yz, hzc, hzbs⟩ (by simp [(restE_plain u).2.2.2.2.2, roots])
  have ho1 : handsCtx (ctxU Γ o y z τ u Eo) y c bs a τ (ownE τ) o = some (goneE Eo) :=
    hand_other (by simp [ctxU, setE, Ne.symm hyo, Ne.symm hzo]) ⟨Ne.symm hyo, hoc, hobs⟩ (by simp [hgv, roots])
  -- the literal of the new value and the rest
  have hf2 := h.hn.gone hf1
  have hpn : PushArg (handsCtx (ctxU Γ o y z τ u Eo) y c bs a τ (ownE τ)) F n En En.ty [] _ :=
    push_own (by rw [h.hn.nt]; exact h.to) h.hn.nm h.hn.nh h.hn.nF
      ⟨hf1.noPin h.hn.ok.1, hf1.dtorSafe h.hn.ok.2.1, hf1.dbindSafe h.hn.ok.2.2⟩
  generalize hG1 : handsCtx (ctxU Γ o y z τ u Eo) y c bs a τ (ownE τ) = Γ1 at *
  have hz2 : setE (kill .replace false n Γ1) n (goneE En) z = some (restE u) := by
    simp [setE, kill, hzn, hz1, killE_nil (restE_plain u).2.2.2.2.2]
  have ho2 : setE (kill .replace false n Γ1) n (goneE En) o = some (goneE Eo) := by
    simp [setE, kill, Ne.symm hno, ho1, killE_nil hgv]
  generalize hG2 : setE (kill .replace false n Γ1) n (goneE En) = Γ2 at *
  have hpz : ∃ Γ3, PushArg Γ2 F z (restE u) (restE u).ty [] Γ3 ∧ FrameOK Γ Γ3 ∧ Γ3 o = some (goneE Eo) ∧
      Γ3 = (if u = .int then Γ2 else setE (kill .replace false z Γ2) z (goneE (restE u))) := by
    by_cases hu : u = .int
    · subst hu; exact ⟨Γ2, .int, hf2, ho2, by simp⟩
    · have huo := h.hu.resolve_left hu
      refine ⟨_, push_own (by rw [(restE_plain u).2.2.2.2.1]; exact huo) (by rw [restE_owning huo]; rfl)
        (by rw [restE_owning huo]; rfl) hzF (h.ends hf2 (by simp)), ?_, ?_, by simp [hu]⟩
      · exact (hf2.kill _ _ _ (fun p E hp hm => killE_off (h.rb p E (hf2.1 p E hp hm) hm z (by simp)))).setE
          (by rw [restE_owning huo]; simp [goneE, ownE]) rfl (by rw [restE_owning huo]; rfl)
      · simp [setE, kill, Ne.symm hzo, ho2, killE_nil hgv]
  obtain ⟨Γ3, hpz, hf3, ho3, hG3⟩ := hpz
  have hr : RhsT Γ1 F (.pair n z) (ownE (.prod τ u)) Γ3 := by
    have hrs : (restE u).ty.sliceFlat = true := by
      rw [(restE_plain u).2.2.2.2.1]
      rcases h.hu with rfl | hu
      · rfl
      · exact owning_flat hu
    have := RhsT.pair hn1 h.hn.nl hpn hz2 (restE_plain u).2.2.2.1 hpz (by simp [roots])
      ⟨by rw [h.hn.nt]; exact owning_flat h.to, hrs⟩
    rw [h.hn.nt, (restE_plain u).2.2.2.2.1] at this; exact this
  have hoe := h.ends hf3 (v := o) (by simp)
  have ha := StmtT.assign (P := P) (ξ := (ξ.under y).under z) (Ex := goneE Eo) (E := ownE (.prod τ u)) ho1 hoF
    (Or.inl ⟨by simp [goneE, h.om], rfl⟩) hr (by simp [ownE, goneE, h.ot])
    (by simp [ownE, Entry.vdeps, Mode.ownSlot, roots]) (by simp [ho3])
    (h.ends hf1 (v := o) (by simp)).1 hoe.2.1 (by simp [goneE, h.od]) (.triv (fun _ => ⟨by simp, by simp⟩))
  have hb : ({ (Rhs.pair n z).bindE o (ownE (.prod τ u)) with mode := (goneE Eo).mode } : Entry) =
      ownE (.prod τ u) := by simp [Rhs.bindE, ownE, goneE, h.om]
  rw [hb] at ha
  have hf4 : FrameOK Γ (setE (kill .replace false o Γ3) o (ownE (.prod τ u))) :=
    (hf3.kill _ _ _ (fun p E hp hm => killE_off (h.rb p E (hf3.1 p E hp hm) hm o (by simp)))).setE
      (by simp [ownE]) rfl rfl
  have hf5 : FrameOK Γ (exitScope z (setE (kill .replace false o Γ3) o (ownE (.prod τ u)))) :=
    (hf4.kill _ _ _ (fun p E hp hm => killE_off (h.rb p E (hf4.1 p E hp hm) hm z (by simp)))).upd_none z
  have hU : setE (setE (setE (kill .replace false o Γ) o { Eo with live := false, dtor := false }) y
      ((Rhs.var o).bindE y (compE Eo τ))) z ((Rhs.var o).bindE z (compE Eo u)) = ctxU Γ o y z τ u Eo := by
    rw [bind_part h.oh (Or.inr h.to), bind_part h.oh h.hu, restE_owning h.to]; rfl
  have := StmtT.unpair (P := P) (ξ := ξ) (F := F) (y := o) (x := y) (z := z)
    (s := .seq (hands y c bs a) (.assign o (.pair n z))) (Δ := setE (kill .replace false o Γ3) o (ownE (.prod τ u)))
    (by simp [hands, Stmt.src, readAll_src]) h.ho h.ol (by rw [h.om]; exact Or.inl rfl) (Or.inl h.ot) hoF h.hy h.hz
    h.yz hyF hzF (by rw [hU]; exact .seq rfl hs ha) hO.1 hO.2.1 (h.ends hf4 (by simp)) (h.ends hf5 (by simp))
    (fun e => by rw [h.td.1] at e; cases e) (fun e => by rw [h.td.2] at e; cases e)
    (fun d hd => by rw [h.oh] at hd; cases hd)
  have hE : fieldCtx Γ o c bs y z n a τ u Eo En =
      exitScope y (exitScope z (setE (kill .replace false o Γ3) o (ownE (.prod τ u)))) := by
    simp only [fieldCtx, hG1, hG2, hG3]
  rw [hE]; exact this

/-- What the struct put together leaves alone: an entry that depends on none of
    the names it was built from. -/
theorem field_keep {v : Var} {E : Entry} (hv : handsCtx (ctxU Γ o y z τ u Eo) y c bs a τ (ownE τ) v = some E)
    (hne : v ≠ o ∧ v ≠ y ∧ v ≠ z ∧ v ≠ n)
    (hd : o ∉ roots E.vdeps ∧ y ∉ roots E.vdeps ∧ z ∉ roots E.vdeps ∧ n ∉ roots E.vdeps) :
    fieldCtx Γ o c bs y z n a τ u Eo En v = some E := by
  by_cases hu : u = .int
  · subst hu
    simp [fieldCtx, exitScope, setE, kill, hne.1, hne.2.1, hne.2.2.1, hne.2.2.2, hv, killE_off hd.1,
      killE_off hd.2.1, killE_off hd.2.2.1, killE_off hd.2.2.2]
  · simp [fieldCtx, hu, exitScope, setE, kill, hne.1, hne.2.1, hne.2.2.1, hne.2.2.2, hv, killE_off hd.1,
      killE_off hd.2.1, killE_off hd.2.2.1, killE_off hd.2.2.2]

/-- The struct owns its new value whole. -/
theorem field_owner (h : FieldOK Γ F o c bs y z n a τ u Eo Ec En) :
    fieldCtx Γ o c bs y z n a τ u Eo En o = some (ownE (.prod τ u)) := by
  obtain ⟨⟨hyo, _⟩, ⟨hzo, _⟩⟩ := h.fresh
  have hn : ∀ v, killE .replace false v (ownE (.prod τ u)) = ownE (.prod τ u) := fun v => killE_nil rfl _ _ _
  by_cases hu : u = .int <;> simp [fieldCtx, hu, exitScope, setE, kill, Ne.symm hyo, Ne.symm hzo] <;>
    simp_all

/-- Each reader is live, and reads the field's old value in the cell. -/
theorem field_reader (h : FieldOK Γ F o c bs y z n a τ u Eo Ec En) {b : Var} (hb : b ∈ bs) :
    fieldCtx Γ o c bs y z n a τ u Eo En b = some (readE c τ) := by
  obtain ⟨⟨hyo, hyc, hybs, hyn⟩, ⟨hzo, hzc, hzbs, hzn⟩⟩ := h.fresh
  obtain ⟨hoc, hobs, hcbs, hno, hnc, hnbs⟩ := h.ne
  obtain ⟨_, hi⟩ := h.inner
  refine field_keep (hand_reader hi hb)
    ⟨fun e => hobs (e ▸ hb), fun e => hybs (e ▸ hb), fun e => hzbs (e ▸ hb), fun e => hnbs (e ▸ hb)⟩ ?_
  simp [readE, Entry.vdeps, Mode.ownSlot, roots, hoc, hyc, hzc, hnc]

/-- A binding that depends on none of them is as it was. -/
theorem field_other (h : FieldOK Γ F o c bs y z n a τ u Eo Ec En) {v : Var} {E : Entry} (hv : Γ v = some E)
    (hne : v ≠ o ∧ v ≠ c ∧ v ∉ bs ∧ v ≠ n)
    (hd : o ∉ roots E.vdeps ∧ c ∉ roots E.vdeps ∧ (∀ b ∈ bs, b ∉ roots E.vdeps) ∧ n ∉ roots E.vdeps ∧
      y ∉ roots E.vdeps ∧ z ∉ roots E.vdeps) :
    fieldCtx Γ o c bs y z n a τ u Eo En v = some E := by
  have hvy : v ≠ y := by rintro rfl; rw [h.hy] at hv; cases hv
  have hvz : v ≠ z := by rintro rfl; rw [h.hz] at hv; cases hv
  refine field_keep ?_ ⟨hne.1, hvy, hvz, hne.2.2.2⟩ ⟨hd.1, hd.2.2.2.2.1, hd.2.2.2.2.2, hd.2.2.2.1⟩
  exact hand_other (by simp [ctxU, setE, kill, hvy, hvz, hne.1, hv, killE_off hd.1]) ⟨hvy, hne.2.1, hne.2.2.1⟩
    ⟨hd.2.2.2.2.1, hd.2.1, hd.2.2.1⟩

end

/-! ### It applies

    `: ~ String other ( mk )`, `o` and `p` read it by name, `= other n`; and
    `: ~ P s @ P { ( mk ) 1 }`, `: String g . s f`, `= . s f n`. The cell is 3,
    the new value 7. -/

/-- `other` 1, its cell 3, `o` 4 and `p` 6, the new value 7. -/
def ctxW : Ctx
  | 1 => some (ownE str)
  | 3 => some Enone
  | 4 => some Eoth
  | 6 => some Eoth
  | 7 => some (ownE str)
  | _ => none

theorem ctxW_noRootb : NoRootb ctxW := by
  intro v E h
  match v with
  | 0 | 2 | 5 | (n + 8) => cases h
  | 1 | 3 | 4 | 6 | 7 => cases h; exact ⟨by decide, rfl, rfl⟩

theorem ctxW_new : NewOK ctxW [] 7 str (ownE str) where
  hn := rfl
  nl := rfl
  nm := rfl
  nt := rfl
  nh := rfl
  nd := rfl
  nF := by simp
  ok := ctxW_noRootb.endOK 7
  rb := fun p E hp hm => absurd hm (ctxW_noRootb p E hp).1

theorem ctxW_ok : HandOK ctxW [] 1 3 [4, 6] .int str (ownE str) Enone where
  hx := rfl
  xl := rfl
  xm := rfl
  xt := rfl
  xh := rfl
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
    Δ 4 = some (readE 3 str) ∧ Δ 6 = some (readE 3 str) ∧ Δ 1 = some (ownE str) :=
  ⟨_, handOverGive_typed ctxW_ok ctxW_new (by decide), give_reader ctxW_ok (by decide) (by simp),
    give_reader ctxW_ok (by decide) (by simp), give_owner⟩

/-- The struct 1, its reader 4 and the cell 3, the new value 7. -/
def ctxF : Ctx
  | 1 => some (ownE (.prod str .int))
  | 3 => some Enone
  | 4 => some ⟨str, .bor, true, [⟨1, .inner⟩], [], false, false, false, false⟩
  | 7 => some (ownE str)
  | _ => none

theorem ctxF_noRootb : NoRootb ctxF := by
  intro v E h
  match v with
  | 0 | 2 | 5 | 6 | (n + 8) => cases h
  | 1 | 3 | 4 | 7 => cases h; exact ⟨by decide, rfl, rfl⟩

theorem ctxF_ok : FieldOK ctxF [] 1 3 [4] 5 6 7 .int str .int (ownE (.prod str .int)) Enone (ownE str) where
  ho := rfl
  ol := rfl
  om := rfl
  ot := rfl
  oh := rfl
  od := rfl
  to := rfl
  hu := Or.inl rfl
  td := ⟨rfl, rfl⟩
  hc := rfl
  cm := rfl
  ct := rfl
  cb := rfl
  aok := rfl
  asf := rfl
  hb := by
    intro b hb
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hb
    subst hb; exact ⟨_, rfl, rfl, rfl, rfl⟩
  hn := {
    hn := rfl
    nl := rfl
    nm := rfl
    nt := rfl
    nh := rfl
    nd := rfl
    nF := by simp
    ok := ctxF_noRootb.endOK 7
    rb := fun p E hp hm => absurd hm (ctxF_noRootb p E hp).1 }
  hy := rfl
  hz := rfl
  yz := by decide
  ne := by decide
  nF := by simp
  ok := fun v _ => ctxF_noRootb.endOK v
  rb := fun p E hp hm => absurd hm (ctxF_noRootb p E hp).1

/-- A field's reader: it reads the old value after the field is replaced. -/
theorem field_read_on : ∃ Δ, StmtT P .none ctxF [] (fieldOver 1 3 [4] 5 6 7 .int) Δ ∧
    Δ 4 = some (readE 3 str) ∧ Δ 1 = some (ownE (.prod str .int)) :=
  ⟨_, fieldOver_typed ctxF_ok, field_reader ctxF_ok (by simp), field_owner ctxF_ok⟩

end A2.HandOver

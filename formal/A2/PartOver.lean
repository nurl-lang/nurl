module

public import A2.HandOverAny

@[expose] public section

/-!
  A2 — the hand-over of any part of an owner's value to the bindings that read
  it, in any program (`A2/HANDOVER_DESIGN.md`, AGORA-1670).

  `A2/HandOverAny.lean` types `= x n`, of a whole owner. This is `= . o f n`.
  A struct of the program's is a nest of pairs, and a part of it stands at a
  path: into the first or the second component, any number of times. Here

  - `close_typed`: a struct taken apart, changed inside and put together again
    is the struct, live and whole, whatever was done inside, as long as both
    components are there again at the end, neither a view of the other;
  - `partOver_typed`: so a part at any path is given a new value while any
    number of names read its old one. Every reader reads on in the cell, the
    struct owns its new value whole, and a binding that depends on none of the
    names is as it was. The struct and the new value may hold views, of
    anything but the names of the hand-over.
-/

namespace A2.HandOver

open A2.DynCell (NoRootb str)

variable {P : Prog} {ξ : Exits}

theorem frame_trans {Γ Γ' Γ'' : Ctx} (h : FrameOK Γ Γ') (k : FrameOK Γ' Γ'') : FrameOK Γ Γ'' :=
  ⟨fun p E hp hm => h.1 p E (k.1 p E hp hm) hm,
   fun v E hv hd => by
    obtain ⟨E1, h1, h2, h3, h4, h5⟩ := k.2.1 v E hv hd
    obtain ⟨E2, k1, k2, k3, k4, k5⟩ := h.2.1 v E1 h1 h2
    exact ⟨E2, k1, k2, k3.trans h3, k4.trans h4, k5.trans h5⟩,
   fun v E hv hd => by
    obtain ⟨E1, h1, h2, h3, h4, h5⟩ := k.2.2 v E hv hd
    obtain ⟨E2, k1, k2, k3, k4, k5⟩ := h.2.2 v E1 h1 h2
    exact ⟨E2, k1, k2, k3.trans h3, k4.trans h4, k5.trans h5⟩⟩

theorem endOK_frame {Γ Γ' : Ctx} {v : Var} (h : EndOK Γ v) (hf : FrameOK Γ Γ') : EndOK Γ' v :=
  ⟨hf.noPin h.1, hf.dtorSafe h.2.1, hf.dbindSafe h.2.2⟩

/-- No borrowed parameter views `v`: it is older than `v` is. -/
def NoRb (Γ : Ctx) (v : Var) : Prop := ∀ p E, Γ p = some E → E.mode = .rootb → v ∉ roots E.vdeps

theorem NoRb.frame {Γ Γ' : Ctx} {v : Var} (h : NoRb Γ v) (hf : FrameOK Γ Γ') : NoRb Γ' v :=
  fun p E hp hm => h p E (hf.1 p E hp hm) hm

theorem NoRb.killFrame {Γ Γ' : Ctx} {v : Var} (h : NoRb Γ v) (hf : FrameOK Γ Γ') :
    FrameOK Γ (kill .replace false v Γ') :=
  hf.kill _ _ _ (fun p E hp hm => killE_off (h.frame hf p E hp hm))

/-- `x` is a live owner of a `T`. -/
structure OwnOK (Γ : Ctx) (F : List Var) (x : Var) (T : Ty) (Ex : Entry) : Prop where
  hx : Γ x = some Ex
  live : Ex.live = true
  mode : Ex.mode = .own
  ty : Ex.ty = T
  dbind : Ex.dbind = false
  nF : x ∉ F
  ok : EndOK Γ x
  rb : NoRb Γ x

/-- `v` is a name free to be bound. -/
structure FreshOK (Γ : Ctx) (F : List Var) (v : Var) : Prop where
  hv : Γ v = none
  nF : v ∉ F
  ok : EndOK Γ v
  rb : NoRb Γ v

/-- A type a component of a struct may have here: a number, one that owns
    something, or a slice; one whose destructor runs is bound by `letd`. -/
def PartTy (t : Ty) : Prop :=
  (t = .int ∨ t.owning = true ∨ ∃ s, t = .slice s ∧ s.holdsView = false) ∧ t.holdsDtor = false

/-- A slice that views what `H` says. -/
def viewE (s : Ty) (H : List Dep) : Entry := ⟨.slice s, .bor, true, H, H, false, false, false, false⟩

/-- A component of a struct, by itself: a number, an owner or a slice. -/
inductive IsPart : Ty → Entry → Prop
  | int : IsPart .int intE
  | own {t : Ty} {H : List Dep} : t.owning = true → IsPart t (ownE t H)
  | view {s : Ty} {H : List Dep} : s.holdsView = false → IsPart (.slice s) (viewE s H)

theorem IsPart.plain {t : Ty} {E : Entry} (h : IsPart t E) :
    E.mode ≠ .rootb ∧ E.dtor = false ∧ E.dbind = false ∧ E.live = true ∧ E.ty = t := by
  cases h <;> simp [intE, ownE, viewE]

theorem IsPart.flat {t : Ty} {E : Entry} (h : IsPart t E) : t.sliceFlat = true := by
  cases h with
  | int => rfl
  | own h => exact owning_flat h
  | view h => simp [h]

/-- What is taken out of a struct is a component, … -/
theorem compE_part {E : Entry} {t : Ty} (h : PartTy t) : IsPart t (compE E t) := by
  rcases h.1 with rfl | h | ⟨s, rfl, hs⟩
  · exact .int
  · have : compE E t = ownE t (ownHeld true t E.held) := by
      cases t <;> first | rfl | cases h
    rw [this]; exact .own h
  · exact .view hs

theorem compE_owns {E : Entry} {t : Ty} (h : t.owning = true) : compE E t = ownE t (ownHeld true t E.held) := by
  cases t <;> first | rfl | cases h

/-- … and views what the struct did. -/
theorem compE_roots {E : Entry} {t : Ty} {v : Var} (h : v ∉ roots E.held) : v ∉ roots (compE E t).vdeps := by
  intro hv
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hv
  refine h (List.mem_map_of_mem ?_)
  unfold Entry.vdeps at hd
  rcases List.mem_append.mp hd with hd | hd
  · split at hd
    · cases hd
    · rename_i hm
      cases t <;> simp_all [compE, intE, Mode.ownSlot]
  · exact compE_held_sub hd

theorem bind_comp {o v : Var} {t : Ty} {E : Entry} (h : o ∉ roots E.held) :
    (Rhs.var o).bindE v (compE E t) = compE E t := by
  have hm : A2.rootTo o v (compE E t).held = (compE E t).held :=
    rootTo_of_not (fun d hd e => h (e ▸ List.mem_map_of_mem (compE_held_sub hd)))
  unfold Rhs.bindE
  split
  · split
    · rename_i h1 _
      cases h1
      rename_i hm'
      cases t <;> first | (cases hm'; done) | simp_all [compE, Entry.rootTo]
    · rfl
  · rfl

theorem goneE_vdeps {F : List Var} {Γ : Ctx} {x : Var} {T : Ty} {Ex : Entry} (h : OwnOK Γ F x T Ex) :
    (goneE Ex).vdeps = Ex.held := by
  simp [goneE, Entry.vdeps, h.mode, Mode.ownSlot]

/-! ### Taken apart, and together again -/

section
variable {Γ : Ctx} {F : List Var} {o y z : Var} {t u : Ty} {Eo : Entry}

/-- `o` taken apart into `y` and `z`. -/
def openCtx (Γ : Ctx) (o y z : Var) (t u : Ty) (Eo : Entry) : Ctx :=
  setE (setE (setE (kill .replace false o Γ) o (goneE Eo)) y (compE Eo t)) z (compE Eo u)

theorem open_frame (h : OwnOK Γ F o (.prod t u) Eo) (ht : PartTy t) (hu : PartTy u) :
    FrameOK Γ (openCtx Γ o y z t u Eo) := by
  have h1 := h.rb.killFrame (.refl Γ)
  have pt := (compE_part (E := Eo) ht).plain
  have pu := (compE_part (E := Eo) hu).plain
  exact ((h1.setE (w := o) (E := goneE Eo) (by simp [goneE, h.mode]) rfl (by simp [goneE, h.dbind])).setE
    pt.1 pt.2.1 pt.2.2.1).setE pu.1 pu.2.1 pu.2.2.1

theorem open_other {v : Var} {E : Entry} (hv : Γ v = some E) (hne : v ≠ o ∧ v ≠ y ∧ v ≠ z) :
    openCtx Γ o y z t u Eo v = some (killE .replace false o E) := by
  simp [openCtx, setE, kill, hv, hne]

/-- A component moved, or copied, into a literal. -/
theorem push_part {Γ' : Ctx} {v : Var} {E : Entry} (ht : IsPart t E) (hF : v ∉ F) (hf : FrameOK Γ Γ')
    (hok : EndOK Γ v) (hrb : NoRb Γ v) (hv : v ∉ roots E.vdeps) :
    ∃ D Γ3, PushArg Γ' F v E t D Γ3 ∧ FrameOK Γ Γ3 ∧ (∀ w ∈ roots D, w ∈ roots E.vdeps) ∧
      ∀ w E', w ≠ v → Γ' w = some E' → v ∉ roots E'.vdeps → Γ3 w = some E' := by
  cases ht with
  | int => exact ⟨[], Γ', .int, hf, (fun _ h => by simp [roots] at h), fun _ _ _ h _ => h⟩
  | @own _ H ho =>
    rw [ownE_vdeps] at hv ⊢
    refine ⟨H, setE (kill .replace false v Γ') v (goneE (ownE t H)),
      PushArg.move ho rfl hF (endOK_frame hok hf).1 (endOK_frame hok hf).2.1 (ownFree_of hv), ?_, fun _ h => h, ?_⟩
    · exact (hrb.killFrame hf).setE (by simp [goneE, ownE]) rfl rfl
    · intro w E' hw h hd
      simp [setE, kill, hw, h, killE_off hd]
  | @view s H _ =>
    refine ⟨_, Γ', .slice (Or.inl rfl), hf, fun w hw => ?_, fun _ _ _ h _ => h⟩
    have hvd : (viewE s H).vdeps = H ++ H := by simp [viewE, Entry.vdeps, Mode.ownSlot]
    obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hw
    rw [hvd]
    rcases List.mem_append.mp hd with hd | hd
    · rcases mem_derive hd with ⟨hr, _⟩ | ⟨_, e, he, rfl⟩
      · cases hr
      · exact List.mem_map.mpr ⟨e, by simp [show e ∈ H from he], rfl⟩
    · exact List.mem_map_of_mem (List.mem_append_right _ hd)

/-- **A struct taken apart, changed inside and put together is the struct.**
    `s` may be any statement, as long as both components are there again when
    it ends, and view none of the three names. -/
theorem close_typed {s : Stmt} {Γ1 : Ctx} {Ey Ez : Entry} (h : OwnOK Γ F o (.prod t u) Eo) (hy : FreshOK Γ F y)
    (hz : FreshOK Γ F z) (hyz : y ≠ z) (ht : PartTy t) (hu : PartTy u) (hsrc : s.src = true)
    (hs : StmtT P ((ξ.under y).under z) (openCtx Γ o y z t u Eo) F s Γ1) (hf : FrameOK Γ Γ1)
    (h1y : Γ1 y = some Ey) (h1z : Γ1 z = some Ez) (h1o : Γ1 o = some (goneE Eo)) (py : IsPart t Ey) (pz : IsPart u Ez)
    (hv : ∀ v, v = o ∨ v = y ∨ v = z → v ∉ roots Eo.held ∧ v ∉ roots Ey.vdeps ∧ v ∉ roots Ez.vdeps) :
    ∃ Δ H, StmtT P ξ Γ F (.unpair o y z (.seq s (.assign o (.pair y z)))) Δ ∧ FrameOK Γ Δ ∧
      Δ o = some (ownE (.prod t u) H) ∧ (∀ v ∈ roots H, v ∈ roots Ey.vdeps ∨ v ∈ roots Ez.vdeps) ∧
      ∀ v E, Γ1 v = some E → v ≠ o → v ≠ y → v ≠ z →
        o ∉ roots E.vdeps → y ∉ roots E.vdeps → z ∉ roots E.vdeps → Δ v = some E := by
  have hoy : o ≠ y := by rintro rfl; have := hy.hv; rw [h.hx] at this; cases this
  have hoz : o ≠ z := by rintro rfl; have := hz.hv; rw [h.hx] at this; cases this
  obtain ⟨hvo, hvy, hvz⟩ : _ ∧ _ ∧ _ := ⟨hv o (by simp), hv y (by simp), hv z (by simp)⟩
  have hgv := goneE_vdeps h
  obtain ⟨Dy, Γ2, hp1, hf2, hDy, hk2⟩ := push_part (Γ := Γ) (F := F) (Γ' := Γ1) py hy.nF hf hy.ok hy.rb hvy.2.1
  have h2z := hk2 z _ (Ne.symm hyz) h1z hvy.2.2
  have h2o := hk2 o _ hoy h1o (by rw [hgv]; exact hvy.1)
  obtain ⟨Dz, Γ3, hp2, hf3, hDz, hk3⟩ := push_part (Γ := Γ) (F := F) (Γ' := Γ2) pz hz.nF hf2 hz.ok hz.rb hvz.2.2
  have h3o := hk3 o _ hoz h2o (by rw [hgv]; exact hvz.1)
  have hD : ∀ v ∈ roots (Dy ++ Dz), v ∈ roots Ey.vdeps ∨ v ∈ roots Ez.vdeps := by
    intro v hv
    obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hv
    rcases List.mem_append.mp hd with hd | hd
    · exact Or.inl (hDy _ (List.mem_map_of_mem hd))
    · exact Or.inr (hDz _ (List.mem_map_of_mem hd))
  have hDn : ∀ v, v = o ∨ v = y ∨ v = z → v ∉ roots (Dy ++ Dz) := fun v h1 h2 =>
    (hD v h2).elim (hv v h1).2.1 (hv v h1).2.2
  have hr : RhsT Γ1 F (.pair y z) (ownE (.prod t u) (Dy ++ Dz)) Γ3 := by
    have := RhsT.pair (Ey := Ey) (Ez := Ez) h1y py.plain.2.2.2.1 (by rw [py.plain.2.2.2.2]; exact hp1) h2z
      pz.plain.2.2.2.1 (by rw [pz.plain.2.2.2.2]; exact hp2) (fun _ hz' => hvz.2.1 (hDy z hz'))
      ⟨by rw [py.plain.2.2.2.2]; exact py.flat, by rw [pz.plain.2.2.2.2]; exact pz.flat⟩
    rw [py.plain.2.2.2.2, pz.plain.2.2.2.2] at this; exact this
  have ha := StmtT.assign (P := P) (ξ := (ξ.under y).under z) (Ex := goneE Eo) (E := ownE (.prod t u) (Dy ++ Dz))
    h1o h.nF (Or.inl ⟨by simp [goneE, h.mode], rfl⟩) hr (by simp [ownE, goneE, h.ty])
    (by rw [ownE_vdeps]; exact hDn o (by simp)) (by simp [h3o])
    (endOK_frame h.ok hf).1 (endOK_frame h.ok hf3).2.1 (by simp [goneE, h.dbind])
    (.triv (fun _ => ⟨by simp, by simp⟩))
  have hb : ({ (Rhs.pair y z).bindE o (ownE (.prod t u) (Dy ++ Dz)) with mode := (goneE Eo).mode } : Entry) =
      ownE (.prod t u) (Dy ++ Dz) := by simp [Rhs.bindE, ownE, goneE, h.mode]
  rw [hb] at ha
  have hf4 : FrameOK Γ (setE (kill .replace false o Γ3) o (ownE (.prod t u) (Dy ++ Dz))) :=
    (h.rb.killFrame hf3).setE (by simp [ownE]) rfl rfl
  have hf5 : FrameOK Γ (exitScope z (setE (kill .replace false o Γ3) o (ownE (.prod t u) (Dy ++ Dz)))) :=
    (hz.rb.killFrame hf4).upd_none z
  have hf6 := (hy.rb.killFrame hf5).upd_none y
  have hU : setE (setE (setE (kill .replace false o Γ) o { Eo with live := false, dtor := false }) y
      ((Rhs.var o).bindE y (compE Eo t))) z ((Rhs.var o).bindE z (compE Eo u)) = openCtx Γ o y z t u Eo := by
    rw [bind_comp hvo.1, bind_comp hvo.1]; rfl
  have hn : ∀ v, v = o ∨ v = y ∨ v = z →
      killE .replace false v (ownE (.prod t u) (Dy ++ Dz)) = ownE (.prod t u) (Dy ++ Dz) := fun v h1 =>
    killE_off (by rw [ownE_vdeps]; exact hDn v h1)
  refine ⟨_, Dy ++ Dz, StmtT.unpair (P := P) (ξ := ξ) (F := F) (y := o) (x := y) (z := z)
    (s := .seq s (.assign o (.pair y z))) (by simp [Stmt.src, hsrc]) h.hx h.live
    (by rw [h.mode]; exact Or.inl rfl) (Or.inl h.ty) h.nF hy.hv hz.hv hyz hy.nF hz.nF
    (by rw [hU]; exact .seq rfl hs ha) h.ok.1 h.ok.2.1 (endOK_frame hz.ok hf4) (endOK_frame hy.ok hf5)
    (fun e => by rw [ht.2] at e; cases e) (fun e => by rw [hu.2] at e; cases e)
    (ownFree_of hvo.1), hf6, ?_, hD, ?_⟩
  · simp [exitScope, setE, kill, hoy, hoz, hn]
  · intro v E hv h1 h2 h3 d1 d2 d3
    have := hk3 v E h3 (hk2 v E h2 hv d2) d3
    simp [exitScope, setE, kill, h1, h2, h3, this, killE_off d1, killE_off d2, killE_off d3]

end

/-! ### The part at a path -/

/-- One step into a struct: into its first component (`snd = false`) or its
    second, the names of the two, and the type of the one left aside. -/
structure Into where
  snd : Bool
  y : Var
  z : Var
  side : Ty

/-- The type of a struct whose part at the path is a `τ`. -/
def partTy : List Into → Ty → Ty
  | [], τ => τ
  | i :: p, τ => if i.snd then .prod i.side (partTy p τ) else .prod (partTy p τ) i.side

/-- The names a path binds. -/
def pathVars : List Into → List Var
  | [] => []
  | i :: p => i.y :: i.z :: pathVars p

/-- The part of `o` at the path is given the value of `n` while `bs` read its
    old one: `= . . o f g n`. -/
def partOver (c : Var) (bs : List Var) (n : Var) (a : Ty) : List Into → Var → Stmt
  | [], o => handOverGive o c bs n a
  | i :: p, o => .unpair o i.y i.z
      (.seq (partOver c bs n a p (if i.snd then i.z else i.y)) (.assign o (.pair i.y i.z)))

theorem hands_src (x c : Var) (bs : List Var) (a : Ty) : (hands x c bs a).src = true := by
  simp [hands, Stmt.src, readAll_src]

theorem partOver_src (c : Var) (bs : List Var) (n : Var) (a : Ty) : ∀ p o, (partOver c bs n a p o).src = true
  | [], o => by simp [partOver, handOverGive, Stmt.src, hands_src]
  | i :: p, o => by simp [partOver, Stmt.src, partOver_src c bs n a p]

/-- The cell `c`, the readers `bs` and the new value `n`. -/
structure ReadOK (Γ : Ctx) (F : List Var) (c : Var) (bs : List Var) (n : Var) (a τ : Ty) (En : Entry) : Prop where
  hc : ∃ Ec, Γ c = some Ec ∧ Ec.mode = .own ∧ Ec.ty = .sum a τ ∧ Ec.dbind = false
  aok : a.ok = true
  asf : a.sliceFlat = true
  /-- each reader is a borrow of a value of that type, live or not -/
  hb : ∀ b ∈ bs, ∃ Eb, Γ b = some Eb ∧ Eb.mode = .bor ∧ Eb.ty = τ ∧ Eb.dbind = false
  hn : NewOK Γ F n τ En
  ne : c ∉ bs ∧ n ≠ c ∧ n ∉ bs
  nF : c ∉ F ∧ ∀ b ∈ bs, b ∉ F
  ok : ∀ v, v = c ∨ v ∈ bs → EndOK Γ v
  rb : ∀ v, v = c ∨ v ∈ bs → NoRb Γ v

/-- What giving `x` a new value leaves: `x` owns it, each reader reads the old
    one in the cell, and what depends on none of the names `W` is as it was.
    `x` views no more than the old value (`Hx`) and the new one (`Hn`) did, a
    reader no more than the old one. -/
structure Given (Γ Δ : Ctx) (x : Var) (T : Ty) (c : Var) (bs : List Var) (τ : Ty) (Hx Hn : List Dep)
    (W : List Var) : Prop where
  fr : FrameOK Γ Δ
  owner : ∃ H, Δ x = some (ownE T H) ∧ ∀ v ∈ roots H, v ∈ roots Hx ∨ v ∈ roots Hn
  reader : ∀ b ∈ bs, ∃ H, Δ b = some (readE c τ H) ∧ ∀ v ∈ roots H, v ∈ roots Hx
  other : ∀ v E, Γ v = some E → v ≠ x → v ∉ W → x ∉ roots E.vdeps → (∀ w ∈ W, w ∉ roots E.vdeps) → Δ v = some E

section
variable {F : List Var} {c n : Var} {bs : List Var} {a τ : Ty} {En : Entry}

theorem ReadOK.bound {Γ : Ctx} (h : ReadOK Γ F c bs n a τ En) {v : Var} (hv : Γ v = none) :
    v ≠ c ∧ v ≠ n ∧ v ∉ bs := by
  obtain ⟨Ec, hc, _⟩ := h.hc
  refine ⟨?_, ?_, fun hb => ?_⟩
  · rintro rfl; rw [hc] at hv; cases hv
  · rintro rfl; rw [h.hn.hn] at hv; cases hv
  · obtain ⟨_, h1, _⟩ := h.hb v hb; rw [hv] at h1; cases h1

/-- The whole value, an empty path. -/
theorem wholeOver_given {Γ : Ctx} {x : Var} {Ex : Entry} (hx : OwnOK Γ F x τ Ex) (hr : ReadOK Γ F c bs n a τ En)
    (hto : τ.owning = true) (hW : x ≠ c ∧ x ≠ n ∧ x ∉ bs)
    (hv : ∀ v ∈ x :: c :: n :: bs, v ∉ roots Ex.held ∧ v ∉ roots En.held) :
    ∃ Δ, StmtT P ξ Γ F (handOverGive x c bs n a) Δ ∧ Given Γ Δ x τ c bs τ Ex.held En.held (c :: n :: bs) := by
  obtain ⟨Ec, hc, cm, ct, cb⟩ := hr.hc
  have hin : ∀ v, v = x ∨ v = c ∨ v ∈ bs → v ∈ x :: c :: n :: bs := by
    intro v h; rcases h with h | h | h <;> simp [h]
  have h : HandOK Γ F x c bs a τ Ex Ec := {
    hx := hx.hx, xl := hx.live, xm := hx.mode, xt := hx.ty, xb := hx.dbind, to := hto
    xh := fun v h => (hv v (hin v h)).1
    hc := hc, cm := cm, ct := ct, cb := cb, aok := hr.aok, asf := hr.asf, hb := hr.hb
    ne := ⟨hW.1, hW.2.2, hr.ne.1⟩, nF := ⟨hx.nF, hr.nF.1, hr.nF.2⟩
    ok := fun v hv => by
      rcases hv with rfl | hv
      · exact hx.ok
      · exact hr.ok v hv
    rb := fun p E hp hm v hv => by
      rcases hv with rfl | hv
      · exact hx.rb p E hp hm
      · exact hr.rb v hv p E hp hm }
  have hA : ApartOK x c bs n Ex En :=
    ⟨⟨Ne.symm hW.2.1, hr.ne.2.1, hr.ne.2.2⟩, (hv n (by simp)).1, fun v h => (hv v (hin v h)).2⟩
  refine ⟨_, handOverGive_typed h hr.hn hA, give_frame h hr.hn, ⟨_, give_owner, fun _ h => Or.inr h⟩,
    fun b hb => ⟨_, give_reader h hA hb, fun _ h => h⟩, ?_⟩
  intro v E hv h1 h2 h3 h4
  simp only [List.mem_cons, not_or] at h2
  exact give_other hv ⟨h1, h2.1, h2.2.2, h2.2.1⟩
    ⟨h3, h4 c (by simp), fun b hb => h4 b (by simp [hb]), h4 n (by simp)⟩

theorem partTy_owning (hto : τ.owning = true) : ∀ p, (partTy p τ).owning = true
  | [] => hto
  | i :: p => by unfold partTy; split <;> rfl

theorem partTy_part (hτ : PartTy τ) : ∀ p, (∀ i ∈ p, PartTy i.side) → PartTy (partTy p τ)
  | [], _ => hτ
  | i :: p, hp => by
    have h1 := partTy_part hτ p (fun j hj => hp j (by simp [hj]))
    have h2 := hp i (by simp)
    unfold partTy
    split <;> exact ⟨Or.inr (Or.inl rfl), by simp [Ty.holdsDtor, h1.2, h2.2]⟩

/-- **The part of an owner's value at any path is given a new value while any
    number of names read its old one**, in every context that allows it. -/
theorem partOver_typed (hto : τ.owning = true) (htd : τ.holdsDtor = false) :
    ∀ (p : List Into) (ξ : Exits) (Γ : Ctx) (o : Var) (Eo : Entry),
      OwnOK Γ F o (partTy p τ) Eo → ReadOK Γ F c bs n a τ En → (o ≠ c ∧ o ≠ n ∧ o ∉ bs) →
      (∀ i ∈ p, PartTy i.side) → (pathVars p).Nodup → (∀ v ∈ pathVars p, FreshOK Γ F v) →
      (∀ v ∈ o :: c :: n :: bs ++ pathVars p, v ∉ roots Eo.held ∧ v ∉ roots En.held) →
      ∃ Δ, StmtT P ξ Γ F (partOver c bs n a p o) Δ ∧
        Given Γ Δ o (partTy p τ) c bs τ Eo.held En.held (c :: n :: bs ++ pathVars p)
  | [], ξ, Γ, o, Eo, ho, hr, hW, _, _, _, hv => by
    simpa [partOver, partTy, pathVars] using
      wholeOver_given (P := P) (ξ := ξ) ho hr hto hW (fun v h => hv v (by simpa [pathVars] using h))
  | i :: p, ξ, Γ, o, Eo, ho, hr, hW, hside, hnd, hfr, hv => by
    have hy := hfr i.y (by simp [pathVars])
    have hz := hfr i.z (by simp [pathVars])
    simp only [pathVars, List.nodup_cons, List.mem_cons, not_or] at hnd
    obtain ⟨⟨hyz, hyp⟩, hzp, hndp⟩ := hnd
    have hs := hside i (by simp)
    have hsp : ∀ j ∈ p, PartTy j.side := fun j hj => hside j (by simp [hj])
    have hp := partTy_part ⟨Or.inr (Or.inl hto), htd⟩ p hsp
    have hpo := partTy_owning hto p
    -- no name is viewed by the struct or by the new value
    have hvw : ∀ w, w = o ∨ w = i.y ∨ w = i.z ∨ w = c ∨ w = n ∨ w ∈ bs ∨ w ∈ pathVars p →
        w ∉ roots Eo.held ∧ w ∉ roots En.held := fun w hw => hv w (by
      simp only [pathVars, List.mem_append, List.mem_cons]
      rcases hw with h | h | h | h | h | h | h <;> simp [h])
    -- the types of the two components
    obtain ⟨t, u, hT, ht, hu, htx⟩ : ∃ t u, partTy (i :: p) τ = .prod t u ∧ PartTy t ∧ PartTy u ∧
        (if i.snd then u else t) = partTy p τ := by
      by_cases h : i.snd = true
      · exact ⟨i.side, partTy p τ, by simp [partTy, h], hs, hp, by simp [h]⟩
      · exact ⟨partTy p τ, i.side, by simp [partTy, h], hp, hs, by simp [h]⟩
    rw [hT] at ho ⊢
    have hoB : ∀ v, Γ v = none → o ≠ v := by rintro v hv rfl; rw [ho.hx] at hv; cases hv
    have hoy := hoB _ hy.hv
    have hoz := hoB _ hz.hv
    have hf := open_frame (y := i.y) (z := i.z) ho ht hu
    obtain ⟨yc, yn, yb⟩ := hr.bound hy.hv
    obtain ⟨zc, zn, zb⟩ := hr.bound hz.hv
    -- the component gone into
    let x := if i.snd then i.z else i.y
    have hxy : x = i.y ∨ x = i.z := by by_cases h : i.snd = true <;> simp [x, h]
    have hΓy : openCtx Γ o i.y i.z t u Eo i.y = some (compE Eo t) := by simp [openCtx, setE, hyz]
    have hΓz : openCtx Γ o i.y i.z t u Eo i.z = some (compE Eo u) := by simp [openCtx, setE]
    have hΓo : openCtx Γ o i.y i.z t u Eo o = some (goneE Eo) := by simp [openCtx, setE, hoy, hoz]
    have hxv : openCtx Γ o i.y i.z t u Eo x = some (compE Eo (partTy p τ)) := by
      rw [← htx]
      by_cases h : i.snd = true
      · simp only [x, h, ite_true]; exact hΓz
      · simp only [x, h]; exact hΓy
    have hxE : compE Eo (partTy p τ) = ownE (partTy p τ) (ownHeld true (partTy p τ) Eo.held) := compE_owns hpo
    have hxH : ∀ w, w ∉ roots Eo.held → w ∉ roots (compE Eo (partTy p τ)).held := fun w h hw => by
      obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hw
      exact h (List.mem_map_of_mem (compE_held_sub hd))
    have hxf : FreshOK Γ F x := by rcases hxy with h | h <;> rw [h] <;> assumption
    have hx : OwnOK (openCtx Γ o i.y i.z t u Eo) F x (partTy p τ) (compE Eo (partTy p τ)) :=
      ⟨hxv, by rw [hxE]; rfl, by rw [hxE]; rfl, by rw [hxE]; rfl, by rw [hxE]; rfl, hxf.nF, endOK_frame hxf.ok hf,
        hxf.rb.frame hf⟩
    have hopen : ∀ v E, Γ v = some E → v ≠ o →
        openCtx Γ o i.y i.z t u Eo v = some (killE .replace false o E) := fun v E hv hvo =>
      open_other hv ⟨hvo, (by rintro rfl; rw [hy.hv] at hv; cases hv), (by rintro rfl; rw [hz.hv] at hv; cases hv)⟩
    have hr' : ReadOK (openCtx Γ o i.y i.z t u Eo) F c bs n a τ En := by
      obtain ⟨Ec, hc, cm, ct, cb⟩ := hr.hc
      refine ⟨⟨_, hopen c Ec hc (Ne.symm hW.1), by rw [killE_mode]; exact cm, by rw [killE_ty]; exact ct,
        by rw [killE_dbind]; exact cb⟩, hr.aok, hr.asf, fun b hb => ?_, ?_, hr.ne, hr.nF,
        fun v hv => endOK_frame (hr.ok v hv) hf, fun v hv => (hr.rb v hv).frame hf⟩
      · obtain ⟨Eb, h1, h2, h3, h4⟩ := hr.hb b hb
        exact ⟨_, hopen b Eb h1 (fun e => hW.2.2 (e ▸ hb)), by rw [killE_mode]; exact h2,
          by rw [killE_ty]; exact h3, by rw [killE_dbind]; exact h4⟩
      · have h1 := hopen n En hr.hn.hn (Ne.symm hW.2.1)
        rw [killE_off (by rw [hr.hn.vdeps]; exact (hvw o (by simp)).2)] at h1
        exact ⟨h1, hr.hn.nl, hr.hn.nm, hr.hn.nt, hr.hn.nh, hr.hn.nd, hr.hn.nF, endOK_frame hr.hn.ok hf,
          (show NoRb Γ n from hr.hn.rb).frame hf⟩
    have hW' : x ≠ c ∧ x ≠ n ∧ x ∉ bs := by
      rcases hxy with h | h <;> rw [h]
      · exact ⟨yc, yn, yb⟩
      · exact ⟨zc, zn, zb⟩
    have hfr' : ∀ v ∈ pathVars p, FreshOK (openCtx Γ o i.y i.z t u Eo) F v := fun v hv => by
      have h1 := hfr v (by simp [pathVars, hv])
      have h2 : v ≠ i.y := fun e => hyp (e ▸ hv)
      have h3 : v ≠ i.z := fun e => hzp (e ▸ hv)
      exact ⟨by simp [openCtx, setE, kill, Ne.symm (hoB v h1.hv), h2, h3, h1.hv], h1.nF, endOK_frame h1.ok hf,
        h1.rb.frame hf⟩
    have hv' : ∀ v ∈ x :: c :: n :: bs ++ pathVars p,
        v ∉ roots (compE Eo (partTy p τ)).held ∧ v ∉ roots En.held := fun v hvm => by
      have : v ∉ roots Eo.held ∧ v ∉ roots En.held := hvw v (by
        simp only [List.cons_append, List.mem_cons, List.mem_append] at hvm
        rcases hvm with h | h | h | h | h
        · rcases hxy with h' | h' <;> rw [h'] at h <;> simp [h]
        all_goals simp [h])
      exact ⟨hxH v this.1, this.2⟩
    obtain ⟨Γ1, hst, hg⟩ :=
      partOver_typed hto htd p ((ξ.under i.y).under i.z) _ x _ hx hr' hW' hsp hndp hfr' hv'
    -- what the change inside left of `o` and the two components
    have hkeep : ∀ v E, openCtx Γ o i.y i.z t u Eo v = some E → (∀ w, w ∉ roots Eo.held → w ∉ roots E.vdeps) →
        v ≠ x → v ∉ pathVars p → v ≠ c → v ≠ n → v ∉ bs → Γ1 v = some E := fun v E hv hd h1 h2 h3 h4 h5 =>
      hg.other v E hv h1 (by simp [h2, h3, h4, h5]) (hd x (by rcases hxy with h | h <;> rw [h] <;> exact (hvw _ (by simp)).1))
        (fun w hw => hd w (hvw w (by
          simp only [List.cons_append, List.mem_cons, List.mem_append] at hw
          rcases hw with h | h | h | h <;> simp [h])).1)
    have hop : o ∉ pathVars p := fun e => hoB o (hfr o (by simp [pathVars, e])).hv rfl
    have h1o : Γ1 o = some (goneE Eo) := hkeep o _ hΓo (fun w h => by rw [goneE_vdeps ho]; exact h)
      (by rcases hxy with h | h <;> rw [h] <;> assumption) hop hW.1 hW.2.1 hW.2.2
    -- both components are there again, and view what the struct and the new value viewed
    obtain ⟨Hc, hcE, hcH⟩ := hg.owner
    have hcR : ∀ w ∈ roots (ownE (partTy p τ) Hc).vdeps, w ∈ roots Eo.held ∨ w ∈ roots En.held := fun w hw => by
      rw [ownE_vdeps] at hw
      refine (hcH w hw).imp (fun h => ?_) id
      exact Classical.byContradiction (fun hn => hxH w hn h)
    have hsR : ∀ t w, w ∈ roots (compE Eo t).vdeps → w ∈ roots Eo.held ∨ w ∈ roots En.held := fun t w hw =>
      Or.inl (Classical.byContradiction (fun hn => compE_roots hn hw))
    obtain ⟨Ey, Ez, h1y, h1z, py, pz, ry, rz⟩ : ∃ Ey Ez, Γ1 i.y = some Ey ∧ Γ1 i.z = some Ez ∧ IsPart t Ey ∧
        IsPart u Ez ∧ (∀ w ∈ roots Ey.vdeps, w ∈ roots Eo.held ∨ w ∈ roots En.held) ∧
        (∀ w ∈ roots Ez.vdeps, w ∈ roots Eo.held ∨ w ∈ roots En.held) := by
      by_cases h : i.snd = true
      · simp only [h, ite_true] at htx
        refine ⟨_, _, hkeep _ _ hΓy (fun w hw => compE_roots hw) (by simp [x, h, hyz]) hyp yc yn yb,
          by simpa [x, h] using hcE, compE_part ht, by rw [htx]; exact .own hpo, hsR t, hcR⟩
      · simp only [h, Bool.false_eq_true, ite_false] at htx
        refine ⟨_, _, by simpa [x, h] using hcE, hkeep _ _ hΓz (fun w hw => compE_roots hw)
          (by simp [x, h, Ne.symm hyz]) hzp zc zn zb, by rw [htx]; exact .own hpo, compE_part hu, hcR, hsR u⟩
    have hoff : ∀ v, v = o ∨ v = i.y ∨ v = i.z → v ∉ roots Eo.held ∧ v ∉ roots Ey.vdeps ∧ v ∉ roots Ez.vdeps :=
      fun v hv => by
        have h := hvw v (by rcases hv with h | h | h <;> simp [h])
        exact ⟨h.1, fun e => (ry v e).elim h.1 h.2, fun e => (rz v e).elim h.1 h.2⟩
    obtain ⟨Δ, H, hd, hfd, hdo, hdH, hdk⟩ := close_typed (P := P) (ξ := ξ) ho hy hz hyz ht hu
      (partOver_src c bs n a p x) hst (frame_trans hf hg.fr) h1y h1z h1o py pz hoff
    refine ⟨Δ, hd, hfd, ⟨H, hdo, fun w hw => (hdH w hw).elim (ry w) (rz w)⟩, fun b hb => ?_,
      fun v E hv h1 h2 h3 h4 => ?_⟩
    · obtain ⟨Hb, hbE, hbH⟩ := hg.reader b hb
      have hbO : ∀ w ∈ roots Hb, w ∈ roots Eo.held := fun w hw =>
        Classical.byContradiction (fun hn => hxH w hn (hbH w hw))
      have hq : ∀ w, w = o ∨ w = i.y ∨ w = i.z → w ≠ c → w ∉ roots (readE c τ Hb).vdeps := fun w h hc =>
        readE_off hc (fun e => (hoff w h).1 (hbO w e))
      exact ⟨Hb, hdk b _ hbE (fun e => hW.2.2 (e ▸ hb)) (fun e => yb (e ▸ hb)) (fun e => zb (e ▸ hb))
        (hq o (by simp) hW.1) (hq _ (by simp) yc) (hq _ (by simp) zc), hbO⟩
    · simp only [pathVars, List.mem_append, List.mem_cons, not_or] at h2
      have h4' : ∀ w, w = c ∨ w = n ∨ w ∈ bs ∨ w = i.y ∨ w = i.z ∨ w ∈ pathVars p → w ∉ roots E.vdeps := fun w hw =>
        h4 w (by
          simp only [pathVars, List.mem_append, List.mem_cons]
          rcases hw with h | h | h | h | h | h <;> simp [h])
      have hxd : x ∉ roots E.vdeps := by rcases hxy with h | h <;> rw [h] <;> exact h4' _ (by simp)
      have hvx : v ≠ x := by
        rcases hxy with h | h <;> rw [h]
        · exact h2.2.1
        · exact h2.2.2.1
      have hv1 := hopen v E hv h1
      rw [killE_off h3] at hv1
      refine hdk v E (hg.other v E hv1 hvx ?_ hxd ?_) h1 h2.2.1 h2.2.2.1 h3 (h4' _ (by simp)) (h4' _ (by simp))
      · simp only [List.mem_append, List.mem_cons, not_or]; exact ⟨h2.1, h2.2.2.2⟩
      · intro w hw
        simp only [List.mem_append, List.mem_cons] at hw
        rcases hw with (h | h | h) | h <;> exact h4' w (by simp [h])

end

/-! ### It applies

    `: Out { s v In g }`, `: In { String t i n }`, `v` a view of another
    `String`: `: String r . . o g t`, `= . . o g t n`. -/

/-- The struct 1, which views 2, its reader 4 and the cell 3, the new value 7. -/
def ctxP : Ctx
  | 1 => some (ownE (.prod (.slice .int) (.prod str .int)) [⟨2, .inner⟩])
  | 2 => some (ownE str [])
  | 3 => some Enone
  | 4 => some ⟨str, .bor, true, [⟨1, .inner⟩], [], false, false, false, false⟩
  | 7 => some (ownE str [])
  | _ => none

theorem ctxP_noRootb : NoRootb ctxP := by
  intro v E h
  match v with
  | 0 | 5 | 6 | (n + 8) => cases h
  | 1 | 2 | 3 | 4 | 7 => cases h; exact ⟨by decide, rfl, rfl⟩

theorem ctxP_rb (v : Var) : NoRb ctxP v := fun p E hp hm => absurd hm (ctxP_noRootb p E hp).1

/-- Into the second component, then into the first of that. -/
def pathP : List Into := [⟨true, 5, 6, .slice .int⟩, ⟨false, 8, 9, .int⟩]

theorem ctxP_read : ReadOK ctxP [] 3 [4] 7 .int str (ownE str []) where
  hc := ⟨_, rfl, rfl, rfl, rfl⟩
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
    nh := by simp [ownE, roots]
    nd := rfl
    nF := by simp
    ok := ctxP_noRootb.endOK 7
    rb := ctxP_rb 7 }
  ne := by decide
  nF := by simp
  ok := fun v _ => ctxP_noRootb.endOK v
  rb := fun v _ => ctxP_rb v

/-- The reader of a field of a field reads the old value after the field is
    replaced, in a struct that holds a view, and the struct is whole. -/
theorem part_read_on : ∃ Δ, StmtT P ξ ctxP [] (partOver 3 [4] 7 .int pathP 1) Δ ∧
    (∃ H, Δ 4 = some (readE 3 str H)) ∧ ∃ H, Δ 1 = some (ownE (.prod (.slice .int) (.prod str .int)) H) := by
  have hn : (pathVars pathP) = [5, 6, 8, 9] := rfl
  obtain ⟨Δ, h, g⟩ := partOver_typed (P := P) (F := []) (c := 3) (n := 7) (bs := [4]) (a := .int) (τ := str)
    (En := ownE str []) rfl rfl pathP ξ ctxP 1 (ownE (.prod (.slice .int) (.prod str .int)) [⟨2, .inner⟩])
    ⟨rfl, rfl, rfl, rfl, rfl, List.not_mem_nil, ctxP_noRootb.endOK 1, ctxP_rb 1⟩ ctxP_read (by decide)
    (by intro i hi; simp only [pathP, List.mem_cons, List.not_mem_nil, or_false] at hi
        rcases hi with rfl | rfl
        · exact ⟨Or.inr (Or.inr ⟨.int, rfl, rfl⟩), rfl⟩
        · exact ⟨Or.inl rfl, rfl⟩)
    (by decide)
    (by intro v hv; simp only [hn, List.mem_cons, List.not_mem_nil, or_false] at hv
        rcases hv with rfl | rfl | rfl | rfl <;> exact ⟨rfl, List.not_mem_nil, ctxP_noRootb.endOK _, ctxP_rb _⟩)
    (by rw [hn]; decide)
  obtain ⟨H, h1, _⟩ := g.owner
  obtain ⟨H', h2, _⟩ := g.reader 4 (by simp)
  exact ⟨Δ, h, ⟨H', h2⟩, H, h1⟩

end A2.HandOver

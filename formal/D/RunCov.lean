module

public import D.RunCover
public import D.CallFrame

@[expose] public section

/-!
# A caller slot across a call's run (AGORA-1100, step 2c-iii)

A caller slot `y`, owned when a call starts (memory `M`), is covered in the
call's run (`Cov M y m t`, along the spine of the call's inside `t`): the spine
goes through a frozen node that records `y` (whose end hands it back owned,
`D.Tie.owns_at_frozen_end`), or reaches a waiting panic (`Pend`: the run has
no normal end), or a `recover` frame whose start kept `y` owned (`A2.CatchOK`:
the frame's body keeps `y` as it was then), or else `y` is still owned
(`KO`) in the current memory.

A typed step keeps it (`Step.cov`), and so does a typed run (`steps_cov`); a
run that ends normally ends with `y` owned (`steps_cov_end`). So a call that
returns leaves every caller slot it found owned, owned
(`callIn_keeps_owned`), whichever way its inside reached it: as an `inout`
argument, or through a closure that captures it by name.
-/

namespace D.Tie

open A2 A3

/-- The slot `y`, owned in `M`, is covered along the statement's spine in
    memory `m`. -/
def Cov (M : Mem) (y : Var) (m : Mem) : Stmt → Prop
  | .seq a b => (Pend b ∧ a.noex = true) ∨ Cov M y m a
  | .scope _ s => Cov M y m s
  | .scopeD _ _ s => Cov M y m s
  | .rbind _ s => Cov M y m s
  | .scopeL _ _ _ s => Cov M y m s
  | .block s => Cov M y m s
  | .give _ _ _ s => Cov M y m s
  | .frozen _ io s => y ∈ io ∨ Cov M y m s
  | .catchR _ m0 _ => KO (M.st y) (m0.st y)
  | .panic => True
  | _ => KO (M.st y) (m.st y)

theorem cov_of_src {M m : Mem} {y : Var} {s : Stmt} (hs : s.src = true)
    (hk : KO (M.st y) (m.st y)) : Cov M y m s := by
  induction s <;> simp_all [Cov, Stmt.src]

theorem cov_src_inv {M m : Mem} {y : Var} {s : Stmt} (hs : s.src = true)
    (hc : Cov M y m s) : KO (M.st y) (m.st y) ∨ Pend s := by
  induction s with
  | seq a b iha _ =>
    simp only [Cov, Pend, Stmt.src, Bool.and_eq_true] at hc hs ⊢
    rcases hc with h | h
    · exact .inr (.inr h)
    · exact (iha hs.1 h).imp id .inl
  | panic => exact .inr trivial
  | block _ ih => exact ih hs hc
  | _ => simp_all [Cov, Stmt.src]

theorem cov_of_pend {M m : Mem} {y : Var} {s : Stmt} (hp : Pend s) : Cov M y m s := by
  induction s with
  | seq a b iha _ =>
    rcases hp with h | h
    · exact .inr (iha h)
    · exact .inl h
  | _ => simp_all [Cov, Pend]

theorem cov_wrap {M m : Mem} {y : Var} (s : Stmt) :
    ∀ (ps : List (PMode × Ty)) (base i : Nat), Cov M y m s → Cov M y m (wrapParams ps base i s)
  | [], _, _, h => h
  | (.inp, _) :: ps, base, i, h => cov_wrap s ps base (i + 1) h
  | (.sink, _) :: ps, base, i, h => cov_wrap s ps base (i + 1) h
  | (.inout _, _) :: ps, base, i, h => cov_wrap s ps base (i + 1) h

/-- A call's inside covers a slot still owned. -/
theorem cov_callIn {M m : Mem} {y : Var} {fn : Fn} (hb : fn.body.src = true) (args : List Var)
    (base : Nat) (x : Var) (hk : KO (M.st y) (m.st y)) : Cov M y m (callIn fn args base x) := by
  have h : Cov M y m (.seq (.frozen ((List.range base).filter
      (fun v => !(inoutArgs fn.params args).contains v)) (inoutArgs fn.params args)
      (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base))))
      (.assign x (.var (base + fn.params.length)))) :=
    .inr (.inr (cov_wrap _ _ _ _ (cov_of_src (by rw [RSetup.src_rename]; exact hb) hk)))
  unfold callIn resFrame; split <;> exact h

/-- An exit's way along a covered spine meets no record nor waiting panic:
    the slot is owned. -/
theorem _root_.A2.ExitAt.cov_ko {M m : Mem} {y : Var} {s e : Stmt} {n : Nat} (h : ExitAt s n e)
    (hc : Cov M y m s) : KO (M.st y) (m.st y) := by
  induction h with
  | exit => exact hc
  | seq hx ih =>
    rcases hc with ⟨_, hn⟩ | hc
    · rw [hx.noex] at hn; cases hn
    · exact ih hc
  | scope _ ih | scopeD _ ih | block _ ih | give _ ih => exact ih hc

/-- What an exit leaves covers a slot still owned. -/
theorem _root_.A2.ExitAt.cov_e {M m : Mem} {y : Var} {s e : Stmt} {n : Nat} (h : ExitAt s n e)
    (hk : KO (M.st y) (m.st y)) : Cov M y m e := by
  induction h with
  | exit => exact hk
  | seq _ ih | scope _ ih | scopeD _ ih | block _ ih | give _ ih => exact ih

/-- A binding form of a typed statement is source code. -/
def _root_.A2.Stmt.binder : Stmt → Bool
  | .letv _ _ _ | .letcall _ _ _ _ | .ite _ _ _ | .while _ _ | .letrec _ _ _ | .unpair _ _ _ _
  | .callc _ _ _ _ _ _ | .letd _ _ _ _ | .withLock _ _ _ | .withElem _ _ _ _ | .callcE _ _ _ _ _
  | .loop _ | .takeB _ _ _ _ => true
  | _ => false

theorem _root_.A2.StmtT.binder_src {P : Prog} {ξ : Exits} {Γ Δ : Ctx} {F : List Var} {s : Stmt}
    (ht : StmtT P ξ Γ F s Δ) (hb : s.binder = true) : s.src = true := by
  induction ht <;> simp_all [Stmt.binder, Stmt.src]

/-- A slot on the spine is held there, or recorded by a frozen node on it. -/
theorem spine_sub {v : Var} {s : Stmt} (h : v ∈ s.spine) :
    v ∈ s.nmx ∨ ∃ K z io b, Redex s K (.frozen z io b) ∧ v ∈ io := by
  induction s with
  | seq a _ iha _ =>
    rcases iha h with h | ⟨K, z, io, b, hr, hv⟩
    · exact .inl (List.mem_append_left _ h)
    · exact .inr ⟨_, z, io, b, .seq hr, hv⟩
  | scope x _ ih | scopeD x _ _ ih | rbind x _ ih | scopeL _ _ x _ ih =>
    simp only [Stmt.spine, List.mem_cons] at h
    rcases h with rfl | h
    · exact .inl (by simp [Stmt.nmx])
    · rcases ih h with h | ⟨K, z, io, b, hr, hv⟩
      · exact .inl (by simp [Stmt.nmx, h])
      · first
        | exact .inr ⟨_, z, io, b, .scope hr, hv⟩
        | exact .inr ⟨_, z, io, b, .scopeD hr, hv⟩
        | exact .inr ⟨_, z, io, b, .rbind hr, hv⟩
        | exact .inr ⟨_, z, io, b, .scopeL hr, hv⟩
  | frozen z io _ ih =>
    by_cases hio : v ∈ io
    · exact .inr ⟨_, z, io, _, .here, hio⟩
    rcases ih h with h | ⟨K, z', io', b, hr, hv⟩
    · exact .inl (List.mem_filter.mpr ⟨h, by simpa using hio⟩)
    · exact .inr ⟨_, z', io', b, .frozen hr, hv⟩
  | catchR x _ _ ih =>
    rcases ih h with h | ⟨K, z, io, b, hr, hv⟩
    · exact .inl (List.mem_cons_of_mem _ h)
    · exact .inr ⟨_, z, io, b, .catchR hr, hv⟩
  | block _ ih =>
    rcases ih h with h | ⟨K, z, io, b, hr, hv⟩
    · exact .inl h
    · exact .inr ⟨_, z, io, b, .block hr, hv⟩
  | give _ _ _ _ ih =>
    rcases ih h with h | ⟨K, z, io, b, hr, hv⟩
    · exact .inl (by simp [Stmt.nmx, h])
    · exact .inr ⟨_, z, io, b, .give hr, hv⟩
  | _ => simp [Stmt.spine] at h

theorem noRec_of_src {y : Var} {s : Stmt} (hs : s.src = true) : NoRec y s := by
  induction s <;> simp_all [NoRec, Stmt.src]

theorem ko_of_owns {M m : Mem} {y : Var} (hM : Owns M y) (h : Owns m y) : KO (M.st y) (m.st y) := by
  obtain ⟨T, hT⟩ := hM; obtain ⟨T', hT'⟩ := h
  exact .inr ⟨T, T', hT, hT'⟩

/-- **A step keeps a caller slot covered** (`Cov`), given that it keeps the
    slot owned while no record on the spine holds it (`Step.koKeep`). -/
theorem Step.covAux {P : Prog} (hP : ProgOK P) {M : Mem} {y : Var} (hM : Owns M y)
    {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {m' : Mem} {s' : Stmt}, r = .ok m' s' → (NoRec y s → KO (m.st y) (m'.st y)) →
      TypedAt P m s → CatchOK m s → y ∉ s.nmx → Cov M y m s → Cov M y m' s' := by
  induction h with
  | seqSkip =>
    intro m' s' he _ ht _ _ hco; cases he
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    rcases hco with ⟨hp, _⟩ | hk
    · exact cov_of_pend hp
    · exact cov_of_src ht'.seq_src hk
  | seqL hst ih =>
    intro m' s' he hK ht hck hy hco; cases he
    rcases hco with ⟨hp, hn⟩ | hco
    · exact Or.inl ⟨hp, Step.noex_keep hst rfl hn⟩
    · exact Or.inr (ih rfl hK ht.seq hck (fun h => hy (List.mem_append_left _ h)) hco)
  | scopeIn _ ih =>
    intro m' s' he hK ht hck hy hco; cases he
    have := ih rfl hK ht.scope hck (fun h => hy (List.mem_cons_of_mem _ h)) hco; exact this
  | rbindIn _ ih =>
    intro m' s' he hK ht hck hy hco; cases he
    have := ih rfl hK ht.rbind hck (fun h => hy (List.mem_cons_of_mem _ h)) hco; exact this
  | scopeDIn _ ih =>
    intro m' s' he hK ht hck hy hco; cases he
    have := ih rfl hK ht.scopeD hck (fun h => hy (List.mem_cons_of_mem _ h)) hco; exact this
  | scopeLIn _ ih =>
    intro m' s' he hK ht hck hy hco; cases he
    have := ih rfl hK ht.scopeL hck (fun h => hy (List.mem_cons_of_mem _ h)) hco; exact this
  | blockIn _ ih =>
    intro m' s' he hK ht hck hy hco; cases he
    have := ih rfl hK ht.block hck hy hco; exact this
  | giveIn _ ih =>
    intro m' s' he hK ht hck hy hco; cases he
    have := ih rfl hK ht.give hck
      (fun h => hy (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ h))) hco; exact this
  | @frozenIn _ z io _ _ _ ih =>
    intro m' s' he hK ht hck hy hco; cases he
    by_cases hio : y ∈ io
    · exact Or.inl hio
    rcases hco with hio' | hco
    · exact absurd hio' hio
    · exact Or.inr (ih rfl (fun hr => hK ⟨hio, hr⟩) ht.frozen hck
        (fun h => hy (List.mem_filter.mpr ⟨h, by simpa using hio⟩)) hco)
  | catchIn => intro m' s' he _ _ _ _ hco; cases he; exact hco
  | catchP => intro m' s' he _ _ _ _ hco; cases he; exact hco
  | @catchSkip x m0 =>
    intro m' s' he _ _ hck hy hco; cases he
    have hyx : y ≠ x := fun e => hy (by simp [Stmt.nmx, e])
    show KO _ _
    rw [hck.1 y (by simp [Stmt.spine]) hyx]; exact hco
  | @frozenSkip z io =>
    intro m' s' he _ ht _ _ hco; cases he
    rcases hco with hio | hk
    · exact ko_of_owns hM (owns_at_frozen_end ht .here y hio)
    · exact hk
  | blockExit hx =>
    intro m' s' he _ _ _ _ hco; cases he
    exact hx.cov_e (hx.cov_ko hco)
  | scopeDP | scopeDPDrain | scopeLPD =>
    intro m' s' he _ _ _ _ _; cases he; exact Or.inl ⟨trivial, rfl⟩
  | @letrec x =>
    intro m' s' he _ _ _ hy hco; cases he
    have hyx : y ≠ x := fun e => hy (by simp [Stmt.nmx, e])
    refine Or.inr ?_
    show KO _ _
    simp only [Mem.set_st]; rw [upd_ne _ _ hyx]; exact hco
  | reap hsrc =>
    intro m' s' he hK _ _ _ hco; cases he
    rcases cov_src_inv hsrc hco with hk | hp
    · exact Or.inr (hk.trans (hK (noRec_of_src hsrc)))
    · exact Or.inl ⟨hp, rfl⟩
  | letcall hf =>
    intro m' s' he hK _ _ _ hco; cases he
    exact Or.inr (cov_callIn (body_src hP hf) _ _ _ (KO.trans hco (hK trivial)))
  | callc _ _ hf =>
    intro m' s' he hK _ _ _ hco; cases he
    exact Or.inr (Or.inr (cov_callIn (body_src hP hf) _ _ _ (KO.trans hco (hK trivial))))
  | callcE | callcD =>
    intro m' s' he hK _ _ _ hco; cases he
    first
      | exact Or.inr (Or.inr (KO.trans hco (hK trivial)))
      | exact Or.inr (KO.trans hco (hK trivial))
  | _ =>
    intro m' s' he hK ht _ _ hco; cases he <;>
    first
      | trivial
      | exact KO.trans hco (hK (by simp [NoRec]))
      | (obtain ⟨_, _, _, _, ht', _⟩ := ht
         have hsrc := ht'.binder_src rfl
         have hk := KO.trans hco (hK trivial)
         simp only [Stmt.src, Bool.and_eq_true] at hsrc
         first
           | (have := cov_of_src (M := M) hsrc hk; first | exact this | exact Or.inr this)
           | (have := cov_of_src (M := M) hsrc.1 hk; exact this)
           | (have := cov_of_src (M := M) hsrc.2 hk; exact this))

/-- **A step keeps a caller slot covered.** -/
theorem Step.cov {P : Prog} (hP : ProgOK P) {M : Mem} {y : Var} (hM : Owns M y)
    {m m' : Mem} {s s' : Stmt} (h : Step P m s (.ok m' s')) (hcd : MemCodes P m)
    (ht : TypedAt P m s) (hck : CatchOK m s) (hy : y ∉ s.nmx) (hlt : y < m.nv)
    (hco : Cov M y m s) : Cov M y m' s' ∧ y ∉ s'.nmx :=
  ⟨Step.covAux hP hM h rfl (fun hr => Step.koKeep h (TypedAt.capS hcd y ht) hy hr hlt) ht hck hy hco,
    Step.nmx_keep h rfl hy hlt⟩

/-- A typed step only adds bindings (`A2.preserve`). -/
theorem preservation_nv {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) {m m' : Mem} {s' : Stmt} (hcd : MemCodes P m) (hi : A2.Inv m Γ F s)
    (hst : Step P m s (.ok m' s')) (hz : HZ m Γ s) : m.nv ≤ m'.nv := by
  obtain ⟨Z, hz⟩ := hz
  obtain ⟨_, _, _, hnv, _⟩ :=
    preserve (callCase hP) (recCase hP) (cloCase hP) (handCase hP) (srcCase hP) ht hcd hi hst Z hz
  exact hnv

/-- Coverage reads the memory only at the slot. -/
theorem cov_st {M m m' : Mem} {y : Var} {s : Stmt} (h : m'.st y = m.st y) (hc : Cov M y m s) :
    Cov M y m' s := by
  induction s with
  | seq _ _ iha _ => exact hc.imp id iha
  | frozen _ _ _ ih => exact hc.imp id ih
  | _ => simp_all [Cov]

/-- A typed step keeps a caller slot covered, with the typing. -/
theorem step_cov {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hst : Step P m s (.ok m' s')) {M : Mem} {y : Var} (hM : Owns M y) (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : Cov M y m s) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ A2.Inv m' Γ' F s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' ∧
      Cov M y m' s' ∧ y ∉ s'.nmx ∧ y < m'.nv := by
  obtain ⟨Γ', ht', hi', _, hz', _⟩ := preservation_frz hP ht hcd hi hst hz
  obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
  obtain ⟨hc', hy'⟩ := Step.cov hP hM hst hcd ⟨_, Γ, F, Δ, ht, hi.toMInv⟩ hi.catchOK hy hlt hco
  exact ⟨Γ', ht', hi', hcd', hsc', hz', hc', hy',
    Nat.lt_of_lt_of_le hlt (preservation_nv hP ht hcd hi hst hz)⟩

theorem settle_cov {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Settle P m s m' s') {M : Mem} {y : Var} (hM : Owns M y) (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : Cov M y m s) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ A2.Inv m' Γ' F s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' ∧
      Cov M y m' s' ∧ y ∉ s'.nmx ∧ y < m'.nv := by
  induction hs generalizing Γ with
  | done _ => exact ⟨Γ, ht, hi, hcd, hsc, hz, hco, hy, hlt⟩
  | reap hst _ _ ih =>
    obtain ⟨Γ', ht', hi', hcd', hsc', hz', hc', hy', hlt'⟩ :=
      step_cov hP hPc ht hcd hsc hi hz hst hM hy hlt hco
    exact ih ht' hcd'.sweepD hsc' hi'.sweepD hz'.sweepD hy' (by simpa using hlt')
      (cov_st (by rw [Mem.sweepD_st]) hc')

/-- **A typed run keeps a caller slot covered.** -/
theorem steps_cov {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Steps P m s (.ok m' s')) {M : Mem} {y : Var} (hM : Owns M y) (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : Cov M y m s) : Cov M y m' s' ∧ y ∉ s'.nmx := by
  generalize hr : (Res.ok m' s') = r at hs
  induction hs generalizing Γ with
  | refl => cases hr; exact ⟨hco, hy⟩
  | step hst hse _ ih =>
    obtain ⟨Γ', ht', hi', hcd', hsc', hz', hc', hy', hlt'⟩ :=
      step_cov hP hPc ht hcd hsc hi hz hst hM hy hlt hco
    obtain ⟨Γ'', ht'', hi'', hcd'', hsc'', hz'', hc'', hy'', hlt''⟩ :=
      settle_cov hP hPc ht' hcd'.sweepD hsc' hi'.sweepD hz'.sweepD hse hM hy' (by simpa using hlt')
        (cov_st (by rw [Mem.sweepD_st]) hc')
    exact ih ht'' hcd'' hsc'' hi'' hz'' hy'' hlt'' hc'' hr
  | panic _ => cases hr

/-- **A call's inside that ends normally leaves a caller slot it holds
    nowhere outside a record, and that was owned, owned** (`KO`). -/
theorem steps_cov_end {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem}
    (hs : Steps P m s (.ok m' .skip)) {M : Mem} {y : Var} (hM : Owns M y) (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : Cov M y m s) : KO (M.st y) (m'.st y) :=
  (steps_cov hP hPc ht hcd hsc hi hz hs hM hy hlt hco).1

/-- **A call that returns leaves every caller slot it found owned, owned**
    (`KO`: as it was, or, a `Vec` changed in place, still owning one): an
    `inout` argument is handed back at its frozen node's end, a slot a
    closure captures by name at the end of the node of the call through it,
    and every other slot is kept. -/
theorem callIn_keeps_owned {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {fn : Fn}
    (hb : fn.body.src = true) {args : List Var} {base : Nat} {x : Var} {Γ : Ctx} {F : List Var}
    {Δ : Ctx} (ht : StmtT P ξ Γ F (callIn fn args base x) Δ) {M : Mem} (hcd : MemCodes P M)
    (hsc : (callIn fn args base x).codesOK P) (hi : A2.Inv M Γ F (callIn fn args base x))
    (hz : HZ M Γ (callIn fn args base x)) {m' : Mem}
    (hs : Steps P M (callIn fn args base x) (.ok m' .skip)) {y : Var} (hM : Owns M y)
    (hyb : y < base) (hyx : y ≠ x) (hbase : base ≤ M.nv) : KO (M.st y) (m'.st y) :=
  steps_cov_end hP hPc ht hcd hsc hi hz hs hM
    (fun h => (nmx_callIn h).elim (fun h => absurd hyb (Nat.not_lt.mpr h)) hyx)
    (Nat.lt_of_lt_of_le hyb hbase) (cov_callIn hb _ _ _ (Or.inl rfl))

end D.Tie

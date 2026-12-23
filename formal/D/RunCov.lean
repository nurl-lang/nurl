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

/-- The slot `y`, in `M`, is covered along the statement's spine in memory
    `m`. With `any = false` (a heapless slot), `KOA false` rules out in-place
    replacement of a heapless value, and a frozen node only records slots that
    already owned heap addresses. -/
def CovA (any : Bool) (M : Mem) (y : Var) (m : Mem) : Stmt → Prop
  | .seq a b => (Pend b ∧ a.noex = true) ∨ CovA any M y m a
  | .scope _ s => CovA any M y m s
  | .scopeD _ _ s => CovA any M y m s
  | .rbind _ s => CovA any M y m s
  | .scopeL _ _ _ s => CovA any M y m s
  | .block s => CovA any M y m s
  | .give _ _ _ s => CovA any M y m s
  | .frozen _ io s =>
      (y ∈ io → ∃ T, M.st y = some ⟨true, some T⟩ ∧ (any = true ∨ T.ids ≠ [])) ∧
      (y ∈ io ∨ CovA any M y m s)
  | .catchR _ m0 _ => KOA any (M.st y) (m0.st y)
  | .panic => True
  | _ => KOA any (M.st y) (m.st y)

abbrev Cov := CovA true

theorem covA_of_src {any : Bool} {M m : Mem} {y : Var} {s : Stmt} (hs : s.src = true)
    (hk : KOA any (M.st y) (m.st y)) : CovA any M y m s := by
  induction s <;> simp_all [CovA, Stmt.src]

theorem cov_of_src {M m : Mem} {y : Var} {s : Stmt} (hs : s.src = true)
    (hk : KOA true (M.st y) (m.st y)) : Cov M y m s := covA_of_src hs hk

theorem covA_src_inv {any : Bool} {M m : Mem} {y : Var} {s : Stmt} (hs : s.src = true)
    (hc : CovA any M y m s) : KOA any (M.st y) (m.st y) ∨ Pend s := by
  induction s with
  | seq a b iha _ =>
    simp only [CovA, Pend, Stmt.src, Bool.and_eq_true] at hc hs ⊢
    rcases hc with h | h
    · exact .inr (.inr h)
    · exact (iha hs.1 h).imp id .inl
  | panic => exact .inr trivial
  | block _ ih => exact ih hs hc
  | _ => simp_all [CovA, Stmt.src]

theorem cov_src_inv {M m : Mem} {y : Var} {s : Stmt} (hs : s.src = true)
    (hc : Cov M y m s) : KOA true (M.st y) (m.st y) ∨ Pend s := covA_src_inv hs hc

theorem covA_of_pend {any : Bool} {M m : Mem} {y : Var} {s : Stmt} (hs : s.src = true)
    (hp : Pend s) : CovA any M y m s := by
  induction s with
  | seq a b iha _ =>
    simp only [Stmt.src, Bool.and_eq_true] at hs
    rcases hp with h | h
    · exact .inr (iha hs.1 h)
    · exact .inl h
  | _ => simp_all [CovA, Pend, Stmt.src]

theorem cov_of_pend {M m : Mem} {y : Var} {s : Stmt} (hs : s.src = true) (hp : Pend s) :
    Cov M y m s := covA_of_pend hs hp

theorem covA_wrap {any : Bool} {M m : Mem} {y : Var} (s : Stmt) :
    ∀ (ps : List (PMode × Ty)) (base i : Nat), CovA any M y m s →
      CovA any M y m (wrapParams ps base i s)
  | [], _, _, h => h
  | (.inp, _) :: ps, base, i, h => covA_wrap s ps base (i + 1) h
  | (.sink, _) :: ps, base, i, h => covA_wrap s ps base (i + 1) h
  | (.inout _, _) :: ps, base, i, h => covA_wrap s ps base (i + 1) h

theorem cov_wrap {M m : Mem} {y : Var} (s : Stmt) :
    ∀ (ps : List (PMode × Ty)) (base i : Nat), Cov M y m s → Cov M y m (wrapParams ps base i s) :=
  covA_wrap s

/-- A call's inside covers a slot still owned. -/
theorem covA_callIn {any : Bool} {M m : Mem} {y : Var} {fn : Fn} (hb : fn.body.src = true)
    (args : List Var) (base : Nat) (x : Var)
    (hio : y ∈ inoutArgs fn.params args → ∃ T, M.st y = some ⟨true, some T⟩ ∧ (any = true ∨ T.ids ≠ []))
    (hk : KOA any (M.st y) (m.st y)) : CovA any M y m (callIn fn args base x) := by
  have h : CovA any M y m (.seq (.frozen ((List.range base).filter
      (fun v => !(fn.ownArgs args).contains v)) (inoutArgs fn.params args)
      (wrapParams fn.wps base 0 (fn.inB args base)))
      (.assign x (.var (base + fn.params.length)))) :=
    .inr ⟨hio, .inr (covA_wrap _ _ _ _ (covA_of_src (fn.src_inB _ _ hb) hk))⟩
  unfold callIn resFrame; split <;> exact h

theorem cov_callIn {M m : Mem} {y : Var} {fn : Fn} (hb : fn.body.src = true) (args : List Var)
    (base : Nat) (x : Var) (hio : y ∈ inoutArgs fn.params args → Owns M y)
    (hk : KOA true (M.st y) (m.st y)) : Cov M y m (callIn fn args base x) :=
  covA_callIn hb args base x (fun hv => let ⟨T, hT⟩ := hio hv; ⟨T, hT, .inl rfl⟩) hk

/-- An exit's way along a covered spine meets no record nor waiting panic:
    the slot is owned. -/
theorem _root_.A2.ExitAt.covA_ko {any : Bool} {M m : Mem} {y : Var} {s e : Stmt} {n : Nat}
    (h : ExitAt s n e) (hc : CovA any M y m s) : KOA any (M.st y) (m.st y) := by
  induction h with
  | exit => exact hc
  | seq hx ih =>
    rcases hc with ⟨_, hn⟩ | hc
    · rw [hx.noex] at hn; cases hn
    · exact ih hc
  | scope _ ih | scopeD _ ih | block _ ih | give _ ih => exact ih hc

theorem _root_.A2.ExitAt.cov_ko {M m : Mem} {y : Var} {s e : Stmt} {n : Nat} (h : ExitAt s n e)
    (hc : Cov M y m s) : KOA true (M.st y) (m.st y) := h.covA_ko hc

/-- What an exit leaves covers a slot still owned. -/
theorem _root_.A2.ExitAt.covA_e {any : Bool} {M m : Mem} {y : Var} {s e : Stmt} {n : Nat}
    (h : ExitAt s n e) (hk : KOA any (M.st y) (m.st y)) : CovA any M y m e := by
  induction h with
  | exit => exact hk
  | seq _ ih | scope _ ih | scopeD _ ih | block _ ih | give _ ih => exact ih

theorem _root_.A2.ExitAt.cov_e {M m : Mem} {y : Var} {s e : Stmt} {n : Nat} (h : ExitAt s n e)
    (hk : KOA true (M.st y) (m.st y)) : Cov M y m e := h.covA_e hk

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

theorem koa_of_owns {any : Bool} {M m : Mem} {y : Var}
    (hM : ∃ T, M.st y = some ⟨true, some T⟩ ∧ (any = true ∨ T.ids ≠ [])) (h : Owns m y) :
    KOA any (M.st y) (m.st y) := by
  obtain ⟨T, hT, hany⟩ := hM; obtain ⟨T', hT'⟩ := h
  exact .inr ⟨T, T', hT, hT', hany⟩

theorem ko_of_owns {M m : Mem} {y : Var} (hM : Owns M y) (h : Owns m y) :
    KOA true (M.st y) (m.st y) := by
  obtain ⟨T, hT⟩ := hM
  exact koa_of_owns ⟨T, hT, .inl rfl⟩ h

theorem inoutArgs_mem_iff {ps : List (PMode × Ty)} {args : List Var} {v : Var}
    (h : v ∈ inoutArgs ps args) : ∃ i b t, ps[i]? = some (.inout b, t) ∧ args.getD i 0 = v := by
  simp only [inoutArgs, List.mem_map, List.mem_filter, List.mem_range] at h
  obtain ⟨i, ⟨hi, hm⟩, rfl⟩ := h
  rw [List.getElem?_eq_getElem hi] at hm
  rcases hp : ps[i] with ⟨pm, t⟩
  rw [hp] at hm
  cases pm with
  | inout b => exact ⟨i, b, t, by rw [List.getElem?_eq_getElem hi, hp], rfl⟩
  | _ => simp at hm

/-- A call's `inout` arguments own a value, read off its `CallT` in a
    context the store holds (`MInv`): the form `letcall_inout_owns` and a
    closure call's, opened (`A2.open_pkg`), both take (AGORA-1244). -/
theorem callT_inout_owns {P : Prog} {m : Mem} {Γ Γ1 : Ctx} {F : List Var} {f : Nat}
    {args : List Var} {E : Entry} {fn : Fn} (hi : MInv m Γ) (hcT : CallT P Γ F f args E Γ1)
    (hf : P[f]? = some fn) : ∀ v ∈ inoutArgs fn.params args, Owns m v := by
  obtain ⟨fn', hf', _, harg, -⟩ := hcT
  rw [hf] at hf'; cases hf'
  intro v hv
  obtain ⟨i, b, t, hp, rfl⟩ := inoutArgs_mem_iff hv
  have hil : i < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
  obtain ⟨Ea, hEa, hl, hpo, -⟩ := harg i hil
  rw [List.getElem?_eq_some_iff.mp hp |>.2] at hpo
  exact owns_of_entry hi hEa hpo.2.1.ownSlot hl

/-- A typed call's `inout` arguments own a value. -/
theorem letcall_inout_owns {P : Prog} {m : Mem} {x : Var} {f : Nat} {args : List Var} {k : Stmt}
    {fn : Fn} (ht : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) :
    ∀ v ∈ inoutArgs fn.params args, Owns m v := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  generalize hs : Stmt.letcall x f args k = s0 at ht
  induction ht with
  | letcall _ _ _ h4 => cases hs; obtain ⟨_, _, _, h4, _⟩ := h4; exact callT_inout_owns hi h4 hf
  | letcallk _ _ _ h4 => cases hs; exact callT_inout_owns hi h4 hf
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

/-- Every `inout` argument of a typed call is one of the call's arguments. -/
theorem letcall_inout_mem_args {P : Prog} {m : Mem} {x : Var} {f : Nat} {args : List Var} {k : Stmt}
    {fn : Fn} (ht : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) :
    ∀ v ∈ inoutArgs fn.params args, v ∈ args := by
  have hlen : args.length = fn.params.length := by
    obtain ⟨_, Γ, F, Δ, ht, -⟩ := ht
    generalize hs : Stmt.letcall x f args k = s0 at ht
    induction ht with
    | letcall _ _ _ h4 =>
      cases hs; obtain ⟨_, _, _, h4, _⟩ := h4; obtain ⟨fn', hf', hlen, -⟩ := h4; rw [hf] at hf'; cases hf'; exact hlen
    | letcallk _ _ _ h4 =>
      cases hs; obtain ⟨fn', hf', hlen, -⟩ := h4; rw [hf] at hf'; cases hf'; exact hlen
    | sub _ _ _ ih => exact ih hs
    | _ => cases hs
  intro v hv
  obtain ⟨i, _, _, hp, rfl⟩ := inoutArgs_mem_iff hv
  have hil : i < fn.params.length := (List.getElem?_eq_some_iff.mp hp).1
  rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem (hlen ▸ hil)]
  exact List.getElem_mem _

/-- A typed call through a package: an `inout` parameter's argument is the
    fresh environment slot, one of the call's own arguments, or a by-name
    capture of a `Vec` (whose value carries heap addresses, `PkgsOK`). -/
theorem callc_inout_owns {P : Prog} {m : Mem} (hcd : MemCodes P m) {x c : Var} {j σ : Nat}
    {zs : List Var} {k : Stmt} (ht : TypedAt P m (.callc x c j σ zs k)) {o : Bool} {fs : List Nat}
    {te : Ty} {ms : List Nat} {env : Val} {cs : List (Var × PMode × Ty)} {f : Nat} {fn : Fn}
    (hc : m.st c = some ⟨o, some (.pkg fs te ms env cs)⟩) (hfs : fs[j]? = some f)
    (hf : P[f]? = some fn) :
    ∀ p ∈ fn.params.zip (m.nv :: zs ++ cs.map (·.1)), (∃ b, p.1.1 = .inout b) →
      p.2 = m.nv ∨ p.2 ∈ zs ∨ ∃ T, m.st p.2 = some ⟨true, some T⟩ ∧ T.ids ≠ [] := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  generalize hs : Stmt.callc x c j σ zs k = s0 at ht
  induction ht with
  | callc _ _ _ h4 h5 h6 h7 h8 _ h10 =>
    cases hs
    intro p hp hpi
    have hlc := callT_recv_live h10 h4
    obtain ⟨o0, fs0, te0, env0, cs0, hslot0⟩ := pkg_slot hi h4 hlc h5
    rw [hc] at hslot0; cases hslot0
    obtain ⟨f', fn', hfs', hf', hps, _⟩ := pkg_code hcd hc h6 h7 h8
    rw [hfs] at hfs'; cases hfs'; rw [hf] at hf'; cases hf'
    obtain ⟨sig', hσ', hlen, _, _⟩ := h10
    have heq : sig' = _ := Option.some.inj (hσ'.symm.trans h7)
    subst heq
    have hzl : ((PMode.inp, te) :: sig'.params.tail).length = (m.nv :: zs).length := by
      cases h : sig'.params with
      | nil => rw [h] at h8; cases h8
      | cons p0 rest => rw [h] at hlen; simp only [List.length_cons] at hlen; simp [hlen]
    rw [hps, List.zip_append hzl] at hp
    rcases List.mem_append.mp hp with hp | hp
    · simp only [List.zip_cons_cons, List.mem_cons] at hp
      rcases hp with rfl | hp
      · exact .inl rfl
      · obtain ⟨i, hi', rfl⟩ := List.mem_iff_getElem.mp hp
        simp only [List.getElem_zip, List.length_zip] at hi' ⊢
        have hzi : i < zs.length := by simp at hi'; omega
        exact .inr (.inl (List.getElem_mem hzi))
    · obtain ⟨ci, hci, rfl⟩ := mem_zip_map hp
      right; right
      obtain ⟨b, hb⟩ := hpi
      have hpk := (hi.pkgs c _ _ hc rfl fs te ms env cs (Sub.refl _)).2.1 ci hci
      rcases hpk with h | ⟨_, _, _, s, hty⟩
      · rw [hb] at h; cases h
      · obtain ⟨Ev, hEv, hlv, -, hEvty, hown, -⟩ := (pkg_caps hi h4 hlc h5 hc).2.2 ci hci
        obtain ⟨sl, hsl, -, hok⟩ := hi.slotS ci.1 Ev hEv (Mode.ne_dyn_of_ownSlot hown)
        have hsl_own : sl.own = true := hok.1.trans hown
        obtain ⟨T, hT, -⟩ := (hok.2.1 hown).2.2 hlv
        have hwf : WFv Ev.ty T := (hok.2.1 hown).2.1 T hT
        rw [hEvty, hty] at hwf
        cases hwf with
        | @node _ c' d' es' _ =>
          refine ⟨Val.node s c' d' es', ?_, by simp [Val.ids]⟩
          rcases sl with ⟨o', v'⟩
          simp only at hsl_own hT
          rw [hsl, hsl_own, hT]
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

/-- A slot owning after a change that keeps it owned was owning before. -/
theorem owns_of_koa {any : Bool} {M m : Mem} {y : Var} (hk : KOA any (M.st y) (m.st y))
    (h : Owns m y) : Owns M y := by
  rcases hk with hk | ⟨T, _, hT, _, _⟩
  · obtain ⟨v, hv⟩ := h; exact ⟨v, by rw [← hk, hv]⟩
  · exact ⟨T, hT⟩

theorem owns_of_ko {M m : Mem} {y : Var} (hk : KOA false (M.st y) (m.st y)) (h : Owns m y) :
    Owns M y := owns_of_koa hk h

/-- A change that keeps a slot owned keeps whether it owns. -/
theorem owns_iff_of_koa {any : Bool} {M m : Mem} {y : Var} (hk : KOA any (M.st y) (m.st y)) :
    Owns M y ↔ Owns m y := by
  refine ⟨fun h => ?_, owns_of_koa hk⟩
  rcases hk with hk | ⟨_, T', _, hT', _⟩
  · obtain ⟨v, hv⟩ := h; exact ⟨v, by rw [hk, hv]⟩
  · exact ⟨T', hT'⟩

theorem owns_iff_of_ko {M m : Mem} {y : Var} (hk : KOA false (M.st y) (m.st y)) :
    Owns M y ↔ Owns m y := owns_iff_of_koa hk

/-- **A step keeps a caller slot covered** (`CovA`), given that it keeps the
    slot owned while no record on the spine holds it (`Step.koKeep`). -/
theorem Step.covAAux {P : Prog} (hP : ProgOK P) {any : Bool} {M : Mem} {y : Var}
    {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {m' : Mem} {s' : Stmt}, r = .ok m' s' → MemCodes P m → (NoRec y s → KO (m.st y) (m'.st y)) →
      TypedAt P m s → CatchOK m s → y ∉ s.nmx → y < m.nv → CovA any M y m s →
      CovA any M y m' s' := by
  induction h with
  | seqSkip =>
    intro m' s' he hcd _ ht _ _ hlt hco; cases he
    obtain ⟨_, _, _, _, ht', _⟩ := ht
    rcases hco with ⟨hp, _⟩ | hk
    · exact covA_of_pend ht'.seq_src hp
    · exact covA_of_src ht'.seq_src hk
  | seqL hst ih =>
    intro m' s' he hcd hK ht hck hy hlt hco; cases he
    rcases hco with ⟨hp, hn⟩ | hco
    · exact Or.inl ⟨hp, Step.noex_keep hst rfl hn⟩
    · exact Or.inr (ih rfl hcd hK ht.seq hck (fun h => hy (List.mem_append_left _ h)) hlt hco)
  | scopeIn _ ih =>
    intro m' s' he hcd hK ht hck hy hlt hco; cases he
    have := ih rfl hcd hK ht.scope hck (fun h => hy (List.mem_cons_of_mem _ h)) hlt hco; exact this
  | rbindIn _ ih =>
    intro m' s' he hcd hK ht hck hy hlt hco; cases he
    have := ih rfl hcd hK ht.rbind hck (fun h => hy (List.mem_cons_of_mem _ h)) hlt hco; exact this
  | scopeDIn _ ih =>
    intro m' s' he hcd hK ht hck hy hlt hco; cases he
    have := ih rfl hcd hK ht.scopeD hck (fun h => hy (List.mem_cons_of_mem _ h)) hlt hco; exact this
  | scopeLIn _ ih =>
    intro m' s' he hcd hK ht hck hy hlt hco; cases he
    have := ih rfl hcd hK ht.scopeL hck (fun h => hy (List.mem_cons_of_mem _ h)) hlt hco; exact this
  | blockIn _ ih =>
    intro m' s' he hcd hK ht hck hy hlt hco; cases he
    have := ih rfl hcd hK ht.block hck hy hlt hco; exact this
  | giveIn _ ih =>
    intro m' s' he hcd hK ht hck hy hlt hco; cases he
    have := ih rfl hcd hK ht.give hck
      (fun h => hy (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ h))) hlt hco; exact this
  | @frozenIn _ z io _ _ _ ih =>
    intro m' s' he hcd hK ht hck hy hlt hco; cases he
    obtain ⟨hown, hco⟩ := hco
    refine ⟨hown, ?_⟩
    by_cases hio : y ∈ io
    · exact Or.inl hio
    rcases hco with hio' | hco
    · exact absurd hio' hio
    · exact Or.inr (ih rfl hcd (fun hr => hK ⟨hio, hr⟩) ht.frozen hck
        (fun h => hy (List.mem_filter.mpr ⟨h, by simpa using hio⟩)) hlt hco)
  | catchIn => intro m' s' he hcd _ _ _ _ hlt hco; cases he; exact hco
  | catchP => intro m' s' he hcd _ _ _ _ hlt hco; cases he; exact hco
  | @catchSkip x m0 =>
    intro m' s' he hcd _ _ hck hy hlt hco; cases he
    have hyx : y ≠ x := fun e => hy (by simp [Stmt.nmx, e])
    show KOA any _ _
    rw [hck.1 y (by simp [Stmt.spine]) hyx]; exact hco
  | @frozenSkip z io =>
    intro m' s' he hcd _ ht _ _ hlt hco; cases he
    obtain ⟨hown, hio | hk⟩ := hco
    · exact koa_of_owns (hown hio) (owns_at_frozen_end ht .here y hio)
    · exact hk
  | blockExit hx =>
    intro m' s' he hcd _ _ _ _ hlt hco; cases he
    exact hx.covA_e (hx.covA_ko hco)
  | scopeDP | scopeDPDrain | scopeLPD =>
    intro m' s' he hcd _ _ _ _ hlt _; cases he; exact Or.inl ⟨trivial, rfl⟩
  | @letrec x =>
    intro m' s' he hcd _ _ _ hy hlt hco; cases he
    have hyx : y ≠ x := fun e => hy (by simp [Stmt.nmx, e])
    refine Or.inr ?_
    show KOA any _ _
    simp only [Mem.set_st]; rw [upd_ne _ _ hyx]; exact hco
  | reap hsrc =>
    intro m' s' he hcd hK _ _ _ hlt hco; cases he
    rcases covA_src_inv hsrc hco with hk | hp
    · exact Or.inr (KOA.trans hk (hK (noRec_of_src hsrc)).to_any)
    · exact Or.inl ⟨hp, rfl⟩
  | letcall hf =>
    intro m' s' he hcd hK ht _ hy _ hco; cases he
    exact Or.inr (covA_callIn (body_src hP hf) _ _ _
      (fun hv => absurd (letcall_inout_mem_args ht hf y hv) (fun h => hy (by simp [Stmt.nmx, h])))
      (KOA.trans hco (hK trivial).to_any))
  | @callc m1 x c j σc zs k o0 fs te ms env cs f fn hc hfs hf hx hb =>
    intro m' s' he hcd hK ht _ hy hlt hco; cases he
    refine Or.inr (And.intro (fun hv => (List.not_mem_nil hv).elim) (Or.inr ?_))
    refine covA_callIn (body_src hP hf) _ _ _ (fun hv => ?_) (KOA.trans hco (hK trivial).to_any)
    obtain ⟨i, b, t, hp, he⟩ := inoutArgs_mem_iff hv
    have hz := mem_zip_of_getElem? (BindParams.len hb) hp
    rw [he] at hz
    rcases callc_inout_owns hcd ht hc hfs hf _ hz ⟨b, rfl⟩ with h | h | ⟨T, hT, hne⟩
    · exact absurd h (Nat.ne_of_lt hlt)
    · exact absurd h (fun h' => hy (by simp [Stmt.nmx, h']))
    · rcases hco with heq | ⟨T0, _, hT0, _, hany⟩
      · exact ⟨T, heq ▸ hT, .inr hne⟩
      · exact ⟨T0, hT0, hany⟩
  | callcE | callcD =>
    intro m' s' he hcd hK _ _ _ hlt hco; cases he
    first
      | exact Or.inr (Or.inr (KOA.trans hco (hK trivial).to_any))
      | exact Or.inr (KOA.trans hco (hK trivial).to_any)
  | _ =>
    intro m' s' he hcd hK ht _ _ hlt hco; cases he <;>
    first
      | trivial
      | exact KOA.trans hco (hK (by simp [NoRec])).to_any
      | (obtain ⟨_, _, _, _, ht', _⟩ := ht
         have hsrc := ht'.binder_src rfl
         have hk := KOA.trans hco (hK trivial).to_any
         simp only [Stmt.src, Bool.and_eq_true] at hsrc
         first
           | (have := covA_of_src (M := M) hsrc hk; first | exact this | exact Or.inr this)
           | (have := covA_of_src (M := M) hsrc.1 hk; exact this)
           | (have := covA_of_src (M := M) hsrc.2 hk; exact this))

/-- **A step keeps a caller slot covered.** -/
theorem Step.covA {P : Prog} (hP : ProgOK P) {any : Bool} {M : Mem} {y : Var}
    {m m' : Mem} {s s' : Stmt} (h : Step P m s (.ok m' s')) (hcd : MemCodes P m)
    (ht : TypedAt P m s) (hck : CatchOK m s) (hy : y ∉ s.nmx) (hlt : y < m.nv)
    (hco : CovA any M y m s) : CovA any M y m' s' ∧ y ∉ s'.nmx :=
  ⟨Step.covAAux hP h rfl hcd (fun hr => Step.koKeep h (TypedAt.capS hcd y ht) hy hr hlt) ht hck hy hlt hco,
    Step.nmx_keep h rfl (TypedAt.capS hcd y ht) hy hlt⟩

theorem Step.cov {P : Prog} (hP : ProgOK P) {M : Mem} {y : Var}
    {m m' : Mem} {s s' : Stmt} (h : Step P m s (.ok m' s')) (hcd : MemCodes P m)
    (ht : TypedAt P m s) (hck : CatchOK m s) (hy : y ∉ s.nmx) (hlt : y < m.nv)
    (hco : Cov M y m s) : Cov M y m' s' ∧ y ∉ s'.nmx :=
  Step.covA hP h hcd ht hck hy hlt hco

/-- A typed step only adds bindings (`A2.preserve`). -/
theorem preservation_nv {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F s Δ) {m m' : Mem} {s' : Stmt} (hcd : MemCodes P m) (hi : A2.Inv m Γ F s)
    (hst : Step P m s (.ok m' s')) (hz : HZ m Γ s) : m.nv ≤ m'.nv := by
  obtain ⟨Z, hz⟩ := hz
  obtain ⟨_, _, _, hnv, _⟩ :=
    preserve (callCase hP) (recCase hP) (cloCase hP) (handCase hP) (srcCase hP) (keptCase hP) ht hcd hi hst Z hz
  exact hnv

/-- Coverage reads the memory only at the slot. -/
theorem covA_st {any : Bool} {M m m' : Mem} {y : Var} {s : Stmt} (h : m'.st y = m.st y)
    (hc : CovA any M y m s) : CovA any M y m' s := by
  induction s with
  | seq _ _ iha _ => exact hc.imp id iha
  | frozen _ _ _ ih => exact ⟨hc.1, hc.2.imp id ih⟩
  | _ => simp_all [CovA]

theorem cov_st {M m m' : Mem} {y : Var} {s : Stmt} (h : m'.st y = m.st y) (hc : Cov M y m s) :
    Cov M y m' s := covA_st h hc

/-- A typed step keeps a caller slot covered, with the typing. -/
theorem step_covA {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {any : Bool} {Γ : Ctx}
    {F : List Var} {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hst : Step P m s (.ok m' s')) {M : Mem} {y : Var} (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : CovA any M y m s) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ A2.Inv m' Γ' F s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' ∧
      CovA any M y m' s' ∧ y ∉ s'.nmx ∧ y < m'.nv := by
  obtain ⟨Γ', ht', hi', _, hz', _⟩ := preservation_frz hP ht hcd hi hst hz
  obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
  obtain ⟨hc', hy'⟩ := Step.covA hP hst hcd ⟨_, Γ, F, Δ, ht, hi.toMInv⟩ hi.catchOK hy hlt hco
  exact ⟨Γ', ht', hi', hcd', hsc', hz', hc', hy',
    Nat.lt_of_lt_of_le hlt (preservation_nv hP ht hcd hi hst hz)⟩

theorem step_cov {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hst : Step P m s (.ok m' s')) {M : Mem} {y : Var} (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : Cov M y m s) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ A2.Inv m' Γ' F s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' ∧
      Cov M y m' s' ∧ y ∉ s'.nmx ∧ y < m'.nv :=
  step_covA hP hPc ht hcd hsc hi hz hst hy hlt hco

theorem settle_covA {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {any : Bool} {Γ : Ctx}
    {F : List Var} {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Settle P m s m' s') {M : Mem} {y : Var} (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : CovA any M y m s) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ A2.Inv m' Γ' F s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' ∧
      CovA any M y m' s' ∧ y ∉ s'.nmx ∧ y < m'.nv := by
  induction hs generalizing Γ with
  | done _ => exact ⟨Γ, ht, hi, hcd, hsc, hz, hco, hy, hlt⟩
  | reap hst _ _ ih =>
    obtain ⟨Γ', ht', hi', hcd', hsc', hz', hc', hy', hlt'⟩ :=
      step_covA hP hPc ht hcd hsc hi hz hst hy hlt hco
    exact ih ht' hcd'.sweepD hsc' hi'.sweepD hz'.sweepD hy' (by simpa using hlt')
      (covA_st (by rw [Mem.sweepD_st]) hc')

theorem settle_cov {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Settle P m s m' s') {M : Mem} {y : Var} (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : Cov M y m s) :
    ∃ Γ', StmtT P ξ Γ' F s' Δ ∧ A2.Inv m' Γ' F s' ∧ MemCodes P m' ∧ s'.codesOK P ∧ HZ m' Γ' s' ∧
      Cov M y m' s' ∧ y ∉ s'.nmx ∧ y < m'.nv :=
  settle_covA hP hPc ht hcd hsc hi hz hs hy hlt hco

/-- **A typed run keeps a caller slot covered.** -/
theorem steps_covA {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {any : Bool} {Γ : Ctx}
    {F : List Var} {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Steps P m s (.ok m' s')) {M : Mem} {y : Var} (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : CovA any M y m s) : CovA any M y m' s' ∧ y ∉ s'.nmx := by
  generalize hr : (Res.ok m' s') = r at hs
  induction hs generalizing Γ with
  | refl => cases hr; exact ⟨hco, hy⟩
  | step hst hse _ ih =>
    obtain ⟨Γ', ht', hi', hcd', hsc', hz', hc', hy', hlt'⟩ :=
      step_covA hP hPc ht hcd hsc hi hz hst hy hlt hco
    obtain ⟨Γ'', ht'', hi'', hcd'', hsc'', hz'', hc'', hy'', hlt''⟩ :=
      settle_covA hP hPc ht' hcd'.sweepD hsc' hi'.sweepD hz'.sweepD hse hy' (by simpa using hlt')
        (covA_st (by rw [Mem.sweepD_st]) hc')
    exact ih ht'' hcd'' hsc'' hi'' hz'' hy'' hlt'' hc'' hr
  | panic _ => cases hr

theorem steps_cov {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem} {s' : Stmt}
    (hs : Steps P m s (.ok m' s')) {M : Mem} {y : Var} (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : Cov M y m s) : Cov M y m' s' ∧ y ∉ s'.nmx :=
  steps_covA hP hPc ht hcd hsc hi hz hs hy hlt hco

/-- **A call's inside that ends normally leaves a caller slot it holds
    nowhere outside a record, and that was owned, owned** (`KOA`). -/
theorem steps_covA_end {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {any : Bool} {Γ : Ctx}
    {F : List Var} {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem}
    (hs : Steps P m s (.ok m' .skip)) {M : Mem} {y : Var} (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : CovA any M y m s) : KOA any (M.st y) (m'.st y) :=
  (steps_covA hP hPc ht hcd hsc hi hz hs hy hlt hco).1

theorem steps_cov_end {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) {m : Mem} (hcd : MemCodes P m)
    (hsc : s.codesOK P) (hi : A2.Inv m Γ F s) (hz : HZ m Γ s) {m' : Mem}
    (hs : Steps P m s (.ok m' .skip)) {M : Mem} {y : Var} (hy : y ∉ s.nmx)
    (hlt : y < m.nv) (hco : Cov M y m s) : KOA true (M.st y) (m'.st y) :=
  steps_covA_end hP hPc ht hcd hsc hi hz hs hy hlt hco

theorem callIn_keeps_ownedA {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {any : Bool} {fn : Fn}
    (hb : fn.body.src = true) {args : List Var} {base : Nat} {x : Var} {Γ : Ctx} {F : List Var}
    {Δ : Ctx} (ht : StmtT P ξ Γ F (callIn fn args base x) Δ) {M : Mem} (hcd : MemCodes P M)
    (hsc : (callIn fn args base x).codesOK P) (hi : A2.Inv M Γ F (callIn fn args base x))
    (hz : HZ M Γ (callIn fn args base x))
    (hio : ∀ v ∈ inoutArgs fn.params args,
      ∃ T, M.st v = some ⟨true, some T⟩ ∧ (any = true ∨ T.ids ≠ []))
    {m' : Mem} (hs : Steps P M (callIn fn args base x) (.ok m' .skip)) {y : Var}
    (hyb : y < base) (hyx : y ≠ x) (hyk : y ∉ fn.bkArgs args) (hbase : base ≤ M.nv) : KOA any (M.st y) (m'.st y) :=
  steps_covA_end hP hPc ht hcd hsc hi hz hs
    (fun h => (nmx_callIn h).elim (fun h => absurd hyb (Nat.not_lt.mpr h)) fun h => h.elim hyx fun ⟨p, hp, he⟩ =>
      hyk (List.mem_map.mpr ⟨p, hp, he⟩))
    (Nat.lt_of_lt_of_le hyb hbase) (covA_callIn hb _ _ _ (hio y) (Or.inl rfl))

/-- **A call that returns leaves every caller slot as it found it, or, one it
    found owned, still owned** (`KOA true`: a `Vec` changed in place still owns
    one). An `inout` argument is handed back at its frozen node's end, a slot
    a closure captures by name at the end of the node of the call through it,
    and every other slot is kept, but for an argument the call writes back
    (AGORA-1528), a borrow, which is given its slot's value. The call's `inout` arguments own a value at
    its start (`letcall_inout_owns`). -/
theorem callIn_keeps_owned {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {fn : Fn}
    (hb : fn.body.src = true) {args : List Var} {base : Nat} {x : Var} {Γ : Ctx} {F : List Var}
    {Δ : Ctx} (ht : StmtT P ξ Γ F (callIn fn args base x) Δ) {M : Mem} (hcd : MemCodes P M)
    (hsc : (callIn fn args base x).codesOK P) (hi : A2.Inv M Γ F (callIn fn args base x))
    (hz : HZ M Γ (callIn fn args base x)) (hio : ∀ v ∈ inoutArgs fn.params args, Owns M v)
    {m' : Mem} (hs : Steps P M (callIn fn args base x) (.ok m' .skip)) {y : Var}
    (hyb : y < base) (hyx : y ≠ x) (hyk : y ∉ fn.bkArgs args) (hbase : base ≤ M.nv) : KOA true (M.st y) (m'.st y) :=
  callIn_keeps_ownedA hP hPc hb ht hcd hsc hi hz
    (fun v hv => let ⟨T, hT⟩ := hio v hv; ⟨T, hT, .inl rfl⟩) hs hyb hyx hyk hbase

/-- **... so it keeps which of them own a value.** -/
theorem callIn_owns_iff {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {fn : Fn}
    (hb : fn.body.src = true) {args : List Var} {base : Nat} {x : Var} {Γ : Ctx} {F : List Var}
    {Δ : Ctx} (ht : StmtT P ξ Γ F (callIn fn args base x) Δ) {M : Mem} (hcd : MemCodes P M)
    (hsc : (callIn fn args base x).codesOK P) (hi : A2.Inv M Γ F (callIn fn args base x))
    (hz : HZ M Γ (callIn fn args base x)) (hio : ∀ v ∈ inoutArgs fn.params args, Owns M v)
    {m' : Mem} (hs : Steps P M (callIn fn args base x) (.ok m' .skip)) {y : Var}
    (hyb : y < base) (hyx : y ≠ x) (hyk : y ∉ fn.bkArgs args) (hbase : base ≤ M.nv) : Owns M y ↔ Owns m' y :=
  owns_iff_of_koa (callIn_keeps_owned hP hPc hb ht hcd hsc hi hz hio hs hyb hyx hyk hbase)

end D.Tie

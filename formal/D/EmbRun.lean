module

public import D.EmbSim
public import A2.Soundness

@[expose] public section

/-!
# A certificate's record, run on a typed store (AGORA-1199, step a)

`FnEmb.ok_tied` takes an invariant of the run with its preservation (`I`,
what `stepsK_low` asks of each state: the body's variables made, the store's
code, the statement typed and its catch frames in order; of each step: `nv`
kept or grown and the heap in order; and that a step, its sweep and the
settling keep it). That invariant is A2's own: what `A2.reach_ok` carries
along a run (the statement typed, `Inv`, `Closed`, the code, `HZ`), which
`A2.preserve`, `A2.preservation` and `A2.codes_step` keep, with the body's
variables below `nv`, which a step only grows (`RunInv`).

So `FnEmb.ok_run`: from what a certificate decides, every run of a function's
body from a store A2's soundness theorem starts from (the body typed, `Inv`,
`Closed`, the code and `HZ`, as `A2.soundness` assumes) matches a path of its
extracted graph, the start relation as `ok_tied` gives it. The run's
invariant is not assumed. -/

namespace D.Tie

open A2 A3

/-- A body's variables are its statement's. -/
theorem SK.vars_sub : ∀ (s : SK), ∀ v ∈ s.vars, v ∈ s.stmt.vars := by
  intro s
  induction s with
  | skip | exit | panic => intro v hv; exact hv
  | seq a b iha ihb | ite _ a b iha ihb =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_append] at hv ⊢
    rcases hv with h | h
    · first | exact Or.inl (iha v h) | exact Or.inl (Or.inr (iha v h))
    · exact Or.inr (ihb v h)
  | letNew x _ k ih | letUndef x _ k ih | letExpr x _ k ih | letLend x _ k ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_append, List.mem_cons] at hv ⊢
    exact hv.elim (fun h => Or.inl (Or.inl h)) (fun h => Or.inr (ih v h))
  | letMake x mk k ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_append, List.mem_cons] at hv ⊢
    rcases hv with h | h | h
    · exact Or.inl (Or.inl h)
    · exact Or.inl (Or.inr (by cases mk <;> simp [Make.args, Make.rhs, Rhs.vars] at h ⊢ <;> simp_all))
    · exact Or.inr (ih v h)
  | letVar x y k ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, Rhs.vars, List.mem_append, List.mem_cons] at hv ⊢
    rcases hv with h | h | h
    · exact Or.inl (Or.inl h)
    · exact Or.inl (Or.inr (Or.inl h))
    · exact Or.inr (ih v h)
  | scope x k ih | rbind x k ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_cons] at hv ⊢
    exact hv.imp id (ih v)
  | «while» _ k ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_append] at hv ⊢
    exact Or.inr (ih v hv)
  | block k ih | loop k ih => intro v hv; exact ih v hv
  | letcall x _ args _ k ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_append, List.mem_cons] at hv ⊢
    rcases hv with h | h | h
    · exact Or.inl (Or.inl h)
    · exact Or.inl (Or.inr h)
    · exact Or.inr (ih v h)
  | callc x c _ _ zs _ k ih =>
    intro v hv
    have h4 : v = x ∨ v = c ∨ v ∈ zs ∨ v ∈ k.vars := by simpa [SK.vars, or_assoc] using hv
    have hk : v ∈ k.vars → v ∈ k.stmt.vars := ih v
    simp only [SK.stmt, Stmt.vars, List.mem_append, List.mem_cons]
    rcases h4 with h | h | h | h <;> simp [h, hk]
  | wrapEnd hd rb b ih =>
    intro v hv
    have hb := ih v hv
    cases rb <;> simp [SK.stmt, Stmt.vars, hb]
  | mid x _ _ _ c k ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_append, List.mem_cons] at hv ⊢
    exact hv.imp id (fun h => Or.inr (ih v h))
  | dtor _ c k ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_append] at hv ⊢
    exact Or.inr (ih v hv)
  | assignExpr x _ =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_cons, List.not_mem_nil, or_false] at hv ⊢
    exact Or.inl hv
  | assignVar x y =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, Rhs.vars, List.mem_cons, List.not_mem_nil,
      or_false] at hv ⊢
    exact hv
  | push x y | edit _ x _ => intro v hv; exact hv
  | free x _ => intro v hv; exact hv
  | letChanNew q k p x _ s ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, Rhs.vars, List.mem_cons, List.mem_append] at hv ⊢
    rcases hv with rfl | rfl | rfl | rfl | hs
    · exact .inl (.inl rfl)
    · exact .inr (.inl (.inl rfl))
    · exact .inr (.inr (.inl (.inl rfl)))
    · exact .inr (.inr (.inr (.inl (.inl rfl))))
    · exact .inr (.inr (.inr (.inr (ih v hs))))
  | chanNewMid stg q k p x _ _ c s ih =>
    intro v hv
    have fold_sub : ∀ (cs : List Stmt) (r : Stmt), v ∈ r.vars → v ∈ (cs.foldr Stmt.seq r).vars := by
      intro cs r hr
      induction cs with
      | nil => exact hr
      | cons d ds ihd => exact List.mem_append_right _ ihd
    simp only [SK.vars, List.mem_cons] at hv
    cases stg with
    | zero =>
      simp only [SK.stmt, Stmt.vars, List.mem_cons]
      rcases hv with rfl | rfl | rfl | rfl | hs
      · exact .inl rfl
      · exact .inr (.inl rfl)
      · exact .inr (.inr (.inl rfl))
      · exact .inr (.inr (.inr (fold_sub c _ (by simp [Stmt.vars]))))
      · exact .inr (.inr (.inr (fold_sub c _ (by simp [Stmt.vars, ih v hs]))))
    | succ n =>
      cases n with
      | zero =>
        simp only [SK.stmt, Stmt.vars, List.mem_cons]
        rcases hv with rfl | rfl | rfl | rfl | hs
        · exact .inl rfl
        · exact .inr (fold_sub c _ (by simp [Stmt.vars]))
        · exact .inr (fold_sub c _ (by simp [Stmt.vars]))
        · exact .inr (fold_sub c _ (by simp [Stmt.vars]))
        · exact .inr (fold_sub c _ (by simp [Stmt.vars, ih v hs]))
      | succ n' =>
        cases n' with
        | zero =>
          simp only [SK.stmt, Stmt.vars, List.mem_cons]
          rcases hv with rfl | rfl | rfl | rfl | hs
          · exact .inl rfl
          · exact .inr (.inl rfl)
          · exact .inr (.inr (fold_sub c _ (by simp [Stmt.vars])))
          · exact .inr (.inr (fold_sub c _ (by simp [Stmt.vars])))
          · exact .inr (.inr (fold_sub c _ (by simp [Stmt.vars, ih v hs])))
        | succ _ =>
          simp only [SK.stmt, Stmt.vars, List.mem_cons]
          rcases hv with rfl | rfl | rfl | rfl | hs
          · exact .inl rfl
          · exact .inr (.inl rfl)
          · exact .inr (.inr (.inl rfl))
          · exact .inr (.inr (.inr (fold_sub c _ (by simp [Stmt.vars]))))
          · exact .inr (.inr (.inr (fold_sub c _ (by simp [Stmt.vars, ih v hs]))))
  | letChanSend x a y s ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, Rhs.vars, List.mem_cons, List.mem_append] at hv ⊢
    rcases hv with rfl | rfl | rfl | hs
    · exact .inl (.inl rfl)
    · exact .inl (.inr (.inl rfl))
    · exact .inl (.inr (.inr (.inl rfl)))
    · exact .inr (ih v hs)
  | letChanRecv x _ a s ih | letChanClose x a s ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, Rhs.vars, List.mem_cons, List.mem_append] at hv ⊢
    rcases hv with rfl | rfl | hs
    · exact .inl (.inl rfl)
    · exact .inl (.inr (.inl rfl))
    · exact .inr (ih v hs)
  | letdMake x _ mk s ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_cons, List.mem_append] at hv ⊢
    rcases hv with rfl | hmk | hs
    · exact .inl (.inl rfl)
    · exact .inl (.inr (by cases mk <;> simp [Make.args, Make.rhs, Rhs.vars] at hmk ⊢ <;> simp [hmk]))
    · exact .inr (ih v hs)
  | letdVar x _ y s ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, Rhs.vars, List.mem_cons, List.mem_append] at hv ⊢
    rcases hv with rfl | rfl | hs
    · exact .inl (.inl rfl)
    · exact .inl (.inr (.inl rfl))
    · exact .inr (ih v hs)
  | scopeD x _ s ih =>
    intro v hv
    simp only [SK.vars, SK.stmt, Stmt.vars, List.mem_cons] at hv ⊢
    exact hv.imp id (ih v)
  | dtorEnd _ _ _ => intro _ h; cases h

/-- The invariant of a run that `stepsK_low` takes, A2's: the statement
    typed, `Inv`, `Closed`, the store's code and the statement's, `HZ`
    (what `A2.reach_ok` carries), and the slots `S` made. -/
def RunInv (P : Prog) (S : List Var) (m : Mem) (s : SK) : Prop :=
  ∃ ξ Γ F Δ, StmtT P ξ Γ F s.stmt Δ ∧ A2.Inv m Γ F s.stmt ∧ Closed Γ s.stmt ∧ MemCodes P m ∧
    s.stmt.codesOK P ∧ HZ m Γ s.stmt ∧ ∀ y ∈ S, y < m.nv

/-- What `stepsK_low` reads of each state. -/
theorem RunInv.facts {P : Prog} {S : List Var} {m : Mem} {s : SK} (h : RunInv P S m s) :
    (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧ CatchOK m s.stmt := by
  obtain ⟨ξ, Γ, F, Δ, ht, hi, -, hcd, -, hz, hS⟩ := h
  exact ⟨hS, hcd, ⟨ξ, Γ, F, Δ, ht, hi, hz⟩, hi.catchOK⟩

/-- What `stepsK_low` reads of each step: `nv` kept or grown, the heap in
    order after it (`A2.preserve`). -/
theorem RunInv.step {P : Prog} (hP : ProgOK P) {S : List Var} {m m' : Mem} {s : SK} {s' : Stmt}
    (h : RunInv P S m s) (hst : Step P m s.stmt (.ok m' s')) : m.nv ≤ m'.nv ∧ HeapOK m' := by
  obtain ⟨ξ, Γ, F, Δ, ht, hi, -, hcd, -, ⟨Z, hz⟩, -⟩ := h
  obtain ⟨Γ', -, hi', hnv, -⟩ :=
    preserve (callCase hP) (recCase hP) (cloCase hP) (handCase hP) (srcCase hP) (keptCase hP)
      ht hcd hi hst Z hz
  exact ⟨hnv, hi'.heap⟩

/-- A step and its sweep keep it (`A2.preservation`, `A2.codes_step`). -/
theorem RunInv.pres {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {S : List Var} {m m' : Mem}
    {s s2 : SK} (h : RunInv P S m s) (hst : Step P m s.stmt (.ok m' s2.stmt)) :
    RunInv P S m'.sweepD s2 := by
  have hnv := (h.step hP hst).1
  obtain ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz, hS⟩ := h
  obtain ⟨Γ', ht', hi', hk, hz'⟩ := preservation hP ht hcd hi hst hz
  obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
  exact ⟨ξ, Γ', F, Δ, ht', hi'.sweepD, hc.step hk, hcd'.sweepD, hsc', hz'.sweepD,
    fun y hy => Nat.lt_of_lt_of_le (hS y hy) hnv⟩

/-- **A certificate's record, run on a typed store.** What a certificate
    decides of one function (`FnEmb.ok`, its graphs' and maps' checks) gives
    the body read off its term, its graph and map, and its parameters' arrival
    (`as`): every run of the body that ends, from a store A2's soundness
    starts from (the body typed, `Inv`, `Closed`, the store's and the body's
    code, `HZ`) in which each moved-in parameter owns a value (ids allocated,
    no two sharing one) that `own` drops, and in which each other variable of
    its frame (`ovars`: the body's variables but the call's non-sink
    arguments, which stay the caller's) owns as `own` says, holding no value
    where it does (nothing under `J`), has a path prefix of the extracted
    graph from the entry whose operations, read through the map, run to a
    state the end store is related to, the registers off and the dead slots
    wiped. The run's invariant is A2's (`RunInv`), not a hypothesis. -/
theorem FnEmb.ok_run {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (hok : E.ok P cfgs maps ix fn = true) (hchk : D.checkCFGs cfgs = true)
    (hl : maps.all D.Lowers = true) :
    ∃ s f sm as, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some s ∧ s.stmt = E.run fn ∧
      cfgs[ix]? = some f ∧ maps[ix]? = some sm ∧
      (∃ b, (f.cfg.ren sm.φ)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps) ∧
      ∀ (_hP : ProgOK P) (_hPc : ProgCodes P) {ξ Γ F Δ} {m m' : Mem}
        (_ht : StmtT P ξ Γ F (E.run fn) Δ) (_hi : A2.Inv m Γ F (E.run fn)) (_hc : Closed Γ (E.run fn))
        (_hcd : MemCodes P m) (_hsc : (E.run fn).codesOK P) (_hz : HZ m Γ (E.run fn))
        (_hrun : Steps P m (E.run fn) (.ok m' .skip))
        (_hsk : ∀ p ∈ sinksOf as, ∃ v, m.st p = some ⟨true, some v⟩ ∧ ownOf E.own p = true ∧
          ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
        (_hdj : ∀ p ∈ sinksOf as, ∀ q ∈ sinksOf as, p ≠ q → ∀ i ∈ idsAt m p, i ∉ idsAt m q)
        (_hm : ∀ y ∈ s.ovars P, y ∉ sinksOf as → ∀ sl, m.st y = some sl →
          (ownOf E.own y = true → sl.own = true) ∧ (sl.own = true → sl.val = none))
        (_hJ : E.J = false ∨ ∀ y ∈ s.ovars P, y ∉ sinksOf as → (m.st y).isSome = true →
          ownOf E.own y = false),
        ∃ o b' ownMap' Dd, D.PathPre f.cfg 0 o ∧
          runJOps (o.map (D.JOp.ren sm.φ)) D.JState.init = some b' ∧
          (∀ d ∈ Dd, d ∉ E.R) ∧
          FrameRelR (s.ovars P) E.R m' (regsOff E.R (wipeSt Dd b')) ownMap' := by
  obtain ⟨s, f, sm, as, hs, hst, hf, hsm, hb, hrun⟩ := FnEmb.ok_tied hok hchk hl
  refine ⟨s, f, sm, as, hs, hst, hf, hsm, hb, ?_⟩
  intro hP hPc ξ Γ F Δ m m' ht hi hc hcd hsc hz hr hsk hdj hm hJ
  refine hrun hP (RunInv P (s.ovars P)) (fun _ _ h => h.facts)
    (fun _ _ _ _ h hst => h.step hP hst) (fun _ _ _ _ h hst => h.pres hP hPc hst) hr ?_ hsk hdj
    hm hJ
  rw [← hst] at ht hi hc hsc hz
  exact ⟨ξ, Γ, F, Δ, ht, hi, hc, hcd, hsc, hz,
    fun y hy => hi.nvS y (SK.vars_sub s y (SK.ovars_sub P s y hy))⟩

end D.Tie

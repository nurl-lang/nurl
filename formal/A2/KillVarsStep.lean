module

public import A2.Invariant

@[expose] public section

namespace A2

/-! AGORA-937 (3d, route U, PR B2): a step's new killable names
(`Stmt.killVars`) are old ones, fresh ones (`≥ m.nv`), or the `inout`
captures of a closure the step calls (`CapInout`). By claude-expert
(AGORA-962). -/

theorem Stmt.killVars_rename (ρ : Var → Var) (s : Stmt) :
    (s.rename ρ).killVars = s.killVars.map ρ := by
  induction s <;> simp_all [Stmt.rename, Stmt.killVars, Rhs.vars_rename, Expr.vars_rename, Edit.vars_rename]

theorem ExitAt.killVars_sub {s e : Stmt} {n : Nat} (h : ExitAt s n e) :
    ∀ v ∈ e.killVars, v ∈ s.killVars := by
  induction h with
  | exit => simp [Stmt.killVars]
  | seq _ ih => intro v hv; simp only [Stmt.killVars, List.mem_append]; exact Or.inl (ih v hv)
  | scope _ ih => intro v hv; simp only [Stmt.killVars, List.mem_cons] at hv ⊢; rcases hv with h | h; exact Or.inl h; exact Or.inr (ih v h)
  | scopeD _ ih => intro v hv; simp only [Stmt.killVars, List.mem_cons] at hv ⊢; rcases hv with h | h; exact Or.inl h; exact Or.inr (ih v h)
  | block _ ih => intro v hv; simp only [Stmt.killVars]; exact ih v hv
  | give _ ih =>
    intro v hv; simp only [Stmt.killVars, List.mem_cons] at hv ⊢
    rcases hv with h | h | h
    · exact Or.inl h
    · exact Or.inr (Or.inl h)
    · exact Or.inr (Or.inr (ih v h))

theorem killVars_wrap (ps : List (PMode × Ty)) (base i : Nat) (s : Stmt) :
    ∀ v ∈ (wrapParams ps base i s).killVars, base ≤ v ∨ v ∈ s.killVars := by
  induction ps generalizing i with
  | nil => intro v hv; exact Or.inr hv
  | cons p ps ih =>
    obtain ⟨pm, t⟩ := p
    intro v hv
    cases pm with
    | inp =>
      simp only [wrapParams, Stmt.killVars, List.mem_cons] at hv
      rcases hv with rfl | hv
      · exact Or.inl (Nat.le_add_right _ _)
      · exact ih (i + 1) v hv
    | sink =>
      simp only [wrapParams, Stmt.killVars, List.mem_cons] at hv
      rcases hv with rfl | hv
      · exact Or.inl (Nat.le_add_right _ _)
      · exact ih (i + 1) v hv
    | inout b => exact ih (i + 1) v hv

theorem callRen_mem (ps : List (PMode × Ty)) (args : List Var) (base v : Var) :
    base ≤ callRen ps args base v ∨ callRen ps args base v ∈ inoutArgs ps args := by
  unfold callRen
  split
  · rename_i b t h
    right
    unfold inoutArgs
    refine List.mem_map.mpr ⟨v, ?_, rfl⟩
    have hlt : v < ps.length := by
      rcases Nat.lt_or_ge v ps.length with h' | h'
      · exact h'
      · rw [List.getElem?_eq_none h'] at h; cases h
    have he : ps[v] = (.inout b, t) := by simpa [List.getElem?_eq_getElem hlt] using h
    simp [List.mem_filter, List.mem_range, hlt, List.getElem?_eq_getElem hlt, he]
  · exact Or.inl (Nat.le_add_right _ _)

/-- What it changes: what `s` does, the arguments and their slots. -/
theorem killVars_backS : ∀ (l : List (Var × Var)) (s : Stmt),
    ∀ v ∈ (backS l s).killVars, v ∈ s.killVars ∨ ∃ q ∈ l, v = q.1 ∨ v = q.2
  | [], _, _, h => Or.inl h
  | (a, p) :: l, s, v, h => by
    rcases killVars_backS l _ v h with h | ⟨q, hq, h⟩
    · simp only [Stmt.killVars, Rhs.vars, Expr.vars, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at h
      rcases h with h | rfl | rfl
      · exact Or.inl h
      · exact Or.inr ⟨_, List.mem_cons_self, Or.inl rfl⟩
      · exact Or.inr ⟨_, List.mem_cons_self, Or.inr rfl⟩
    · exact Or.inr ⟨q, List.mem_cons_of_mem _ hq, h⟩

theorem Fn.mem_bks {fn : Fn} {args : List Var} {base : Nat} {q : Var × Var} :
    q ∈ fn.bks args base ↔ ∃ p ∈ fn.thruBk, (args.getD p 0, base + p) = q := by
  simp [Fn.bks]

theorem Fn.killVars_inB (fn : Fn) (args : List Var) (base : Nat) :
    ∀ v ∈ (fn.inB args base).killVars,
      v ∈ (fn.body.rename (callRen fn.params args base)).killVars ∨ base ≤ v ∨ v ∈ fn.ownArgs args := by
  intro v hv
  rcases killVars_backS _ _ v hv with h | ⟨q, hq, h⟩
  · exact Or.inl h
  · obtain ⟨p, hp, rfl⟩ := Fn.mem_bks.mp hq
    rcases h with rfl | rfl
    · exact Or.inr (Or.inr (List.mem_append_right _ (List.mem_map.mpr ⟨p, hp, rfl⟩)))
    · exact Or.inr (Or.inl (Nat.le_add_right _ _))

theorem killVars_resFrame (fn : Fn) (r : Var) (s : Stmt) :
    ∀ v ∈ (resFrame fn r s).killVars, v = r ∨ v ∈ s.killVars := by
  intro v hv
  unfold resFrame at hv
  split at hv <;> simpa [Stmt.killVars] using hv

theorem killVars_callIn (fn : Fn) (args : List Var) (base : Nat) (x : Var) :
    ∀ v ∈ (callIn fn args base x).killVars, v = x ∨ base ≤ v ∨ v ∈ fn.ownArgs args := by
  intro v hv
  unfold callIn at hv
  rcases killVars_resFrame _ _ _ v hv with rfl | hv
  · exact Or.inr (Or.inl (Nat.le_add_right _ _))
  simp only [Stmt.killVars, List.mem_append, List.mem_cons, Rhs.vars, List.not_mem_nil, or_false] at hv
  rcases hv with hv | rfl | rfl
  · rcases killVars_wrap _ _ _ _ v hv with h | hv
    · exact Or.inr (Or.inl h)
    rcases Fn.killVars_inB _ _ _ v hv with hv | hv
    · rw [Stmt.killVars_rename] at hv
      obtain ⟨w, -, rfl⟩ := List.mem_map.mp hv
      rcases callRen_mem fn.params args base w with h | h
      · exact Or.inr (Or.inl h)
      · exact Or.inr (Or.inr (List.mem_append_left _ h))
    · exact Or.inr hv
  · exact Or.inl rfl
  · exact Or.inr (Or.inl (Nat.le_add_right _ _))

theorem BindParams.length_eq {m m' : Mem} {ps : List (PMode × Ty)} {args : List Var} {base i : Nat}
    (h : BindParams m ps args base i m') : args.length = ps.length := by
  induction h <;> simp_all

theorem inoutArgs_sub (ps : List (PMode × Ty)) (args : List Var) (hl : args.length = ps.length) :
    ∀ v ∈ inoutArgs ps args, v ∈ args := by
  intro v hv
  unfold inoutArgs at hv
  obtain ⟨i, hi, rfl⟩ := List.mem_map.mp hv
  have hlt : i < args.length := by
    rw [hl]; exact List.mem_range.mp (List.mem_filter.mp hi).1
  simp [List.getD, List.getElem?_eq_getElem hlt]

/-- AGORA-1528: ... and so is an argument a call writes back. -/
theorem Fn.ownArgs_sub (fn : Fn) (args : List Var) (hl : args.length = fn.params.length) :
    ∀ v ∈ fn.ownArgs args, v ∈ args := by
  intro v hv
  rcases List.mem_append.mp hv with hv | hv
  · exact inoutArgs_sub _ _ hl v hv
  · obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hv
    obtain ⟨t, ht⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
    have hlt : p < args.length := by rw [hl]; exact (List.getElem?_eq_some_iff.mp ht).1
    simp [List.getD, List.getElem?_eq_getElem hlt]

/-- The parameters whose argument a call changes under its own name: an
    `inout` one, and (AGORA-1528) a part parameter, whose slot it writes
    back. (The code of a closure has none of the second: `CodeOK`.) -/
def Fn.ownPos (fn : Fn) (i : Nat) : Prop :=
  (∃ (b : Eff) (t : Ty), fn.params[i]? = some (PMode.inout b, t)) ∨ i ∈ fn.thruBk

/-- A step's new killable name that is a closure's capture handed to a
    parameter its code changes under its own name (`callc`). -/
def CapInout (P : Prog) (m : Mem) (v : Var) : Prop :=
  ∃ (c : Var) (o : Bool) (fs : List Nat) (te : Ty) (ms : List Nat) (env : Val)
    (cs : List (Var × PMode × Ty)) (j f : Nat) (fn : Fn) (zs : List Var) (i : Nat),
    m.st c = some ⟨o, some (.pkg fs te ms env cs)⟩ ∧ fs[j]? = some f ∧ P[f]? = some fn ∧
    (m.nv :: zs ++ cs.map (·.1)).length = fn.params.length ∧
    zs.length + 1 ≤ i ∧ (m.nv :: zs ++ cs.map (·.1))[i]? = some v ∧
    fn.ownPos i

/-- AGORA-937 B4: the package slot a statement calls first, if it calls one
    (`callc`, `callcE`), through the running scopes. -/
def Stmt.headCallc : Stmt → List Var
  | .seq a _ => a.headCallc
  | .scope _ s => s.headCallc
  | .rbind _ s => s.headCallc
  | .scopeD _ _ s => s.headCallc
  | .scopeL _ _ _ s => s.headCallc
  | .catchR _ _ s => s.headCallc
  | .frozen _ _ s => s.headCallc
  | .block s => s.headCallc
  | .give _ _ _ s => s.headCallc
  | .callc _ c _ _ _ _ => [c]
  | .callcE _ c _ _ _ => [c]
  | _ => []

/-- `CapInout` at a given package slot `c`. -/
def CapInoutAt (P : Prog) (m : Mem) (c : Var) (v : Var) : Prop :=
  ∃ (o : Bool) (fs : List Nat) (te : Ty) (ms : List Nat) (env : Val)
    (cs : List (Var × PMode × Ty)) (j f : Nat) (fn : Fn) (zs : List Var) (i : Nat),
    m.st c = some ⟨o, some (.pkg fs te ms env cs)⟩ ∧ fs[j]? = some f ∧ P[f]? = some fn ∧
    (m.nv :: zs ++ cs.map (·.1)).length = fn.params.length ∧
    zs.length + 1 ≤ i ∧ (m.nv :: zs ++ cs.map (·.1))[i]? = some v ∧
    fn.ownPos i

/-- ... at the slot the statement calls first. -/
def CapInoutH (P : Prog) (m : Mem) (s : Stmt) (v : Var) : Prop :=
  ∃ c ∈ s.headCallc, CapInoutAt P m c v

theorem inoutArgs_pos (ps : List (PMode × Ty)) (args : List Var) (hl : args.length = ps.length) :
    ∀ v ∈ inoutArgs ps args, ∃ (i : Nat) (b : Eff) (t : Ty), ps[i]? = some (PMode.inout b, t) ∧ args[i]? = some v := by
  intro v hv
  unfold inoutArgs at hv
  obtain ⟨i, hi, rfl⟩ := List.mem_map.mp hv
  obtain ⟨hir, hin⟩ := List.mem_filter.mp hi
  have hlt : i < ps.length := List.mem_range.mp hir
  have hla : i < args.length := by rw [hl]; exact hlt
  revert hin
  cases hpi : ps[i]? with
  | none => intro h; simp at h
  | some pe =>
    obtain ⟨pm, t⟩ := pe
    cases pm with
    | inout b => intro _; exact ⟨i, b, t, hpi, by simp [List.getD, List.getElem?_eq_getElem hla]⟩
    | inp => intro h; simp at h
    | sink => intro h; simp at h

theorem Fn.ownArgs_pos (fn : Fn) (args : List Var) (hl : args.length = fn.params.length) :
    ∀ v ∈ fn.ownArgs args, ∃ i, fn.ownPos i ∧ args[i]? = some v := by
  intro v hv
  rcases List.mem_append.mp hv with hv | hv
  · obtain ⟨i, b, t, h1, h2⟩ := inoutArgs_pos _ _ hl v hv
    exact ⟨i, Or.inl ⟨b, t, h1⟩, h2⟩
  · obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hv
    obtain ⟨t, ht⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
    have hlt : p < args.length := by rw [hl]; exact (List.getElem?_eq_some_iff.mp ht).1
    exact ⟨p, Or.inr hp, by simp [List.getD, List.getElem?_eq_getElem hlt]⟩

/-- AGORA-937 B4: `Step.killVars_sub`, the captured name at the slot the
    statement calls first. -/
theorem Step.killVars_subH {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ m' s', r = .ok m' s' → ∀ v ∈ s'.killVars, v ∈ s.killVars ∨ m.nv ≤ v ∨ CapInoutH P m s v := by
  induction h with
  | seqL _ ih =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars, List.mem_append] at hv ⊢
    rcases hv with hv | hv
    · rcases ih _ _ rfl v hv with h | h | h
      · exact Or.inl (Or.inl h)
      · exact Or.inr (Or.inl h)
      · exact Or.inr (Or.inr h)
    · exact Or.inl (Or.inr hv)
  | @letcall m1 x f args k fn hf hx hb =>
    intro m' s' hr v hv; cases hr
    simp only [callStmt, Stmt.killVars, List.mem_cons, List.mem_append] at hv
    rcases hv with rfl | hv | hv
    · exact Or.inl (by simp [Stmt.killVars])
    · rcases killVars_callIn fn args m.nv x v hv with rfl | h | h
      · exact Or.inl (by simp [Stmt.killVars])
      · exact Or.inr (Or.inl h)
      · exact Or.inl (by simp [Stmt.killVars, fn.ownArgs_sub _ hb.length_eq v h])
    · exact Or.inl (by simp [Stmt.killVars, hv])
  | scopeIn _ ih =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars, List.mem_cons] at hv ⊢
    rcases hv with h | hv
    · exact Or.inl (Or.inl h)
    · rcases ih _ _ rfl v hv with h | h | h
      · exact Or.inl (Or.inr h)
      · exact Or.inr (Or.inl h)
      · exact Or.inr (Or.inr h)
  | rbindIn _ ih =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars, List.mem_cons] at hv ⊢
    rcases hv with h | hv
    · exact Or.inl (Or.inl h)
    · rcases ih _ _ rfl v hv with h | h | h
      · exact Or.inl (Or.inr h)
      · exact Or.inr (Or.inl h)
      · exact Or.inr (Or.inr h)
  | scopeDIn _ ih =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars, List.mem_cons] at hv ⊢
    rcases hv with h | hv
    · exact Or.inl (Or.inl h)
    · rcases ih _ _ rfl v hv with h | h | h
      · exact Or.inl (Or.inr h)
      · exact Or.inr (Or.inl h)
      · exact Or.inr (Or.inr h)
  | scopeLIn _ ih =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars, List.mem_cons] at hv ⊢
    rcases hv with h | hv
    · exact Or.inl (Or.inl h)
    · rcases ih _ _ rfl v hv with h | h | h
      · exact Or.inl (Or.inr h)
      · exact Or.inr (Or.inl h)
      · exact Or.inr (Or.inr h)
  | catchIn _ ih =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars, List.mem_cons] at hv ⊢
    rcases hv with h | hv
    · exact Or.inl (Or.inl h)
    · rcases ih _ _ rfl v hv with h | h | h
      · exact Or.inl (Or.inr h)
      · exact Or.inr (Or.inl h)
      · exact Or.inr (Or.inr h)
  | frozenIn _ ih =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars] at hv ⊢
    exact ih _ _ rfl v hv
  | blockIn _ ih =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars] at hv ⊢
    exact ih _ _ rfl v hv
  | blockExit he =>
    intro m' s' hr v hv; cases hr
    exact Or.inl (he.killVars_sub v hv)
  | giveIn _ ih =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars, List.mem_cons] at hv ⊢
    rcases hv with hv | hv | hv
    · exact Or.inl (Or.inl hv)
    · exact Or.inl (Or.inr (Or.inl hv))
    · rcases ih _ _ rfl v hv with h | h | h
      · exact Or.inl (Or.inr (Or.inr h))
      · exact Or.inr (Or.inl h)
      · exact Or.inr (Or.inr h)
  | giveSkip =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars, Expr.vars, List.mem_cons, List.not_mem_nil, or_false] at hv ⊢
    exact Or.inl hv
  | @letrec x f k fn hf hp hx =>
    intro m' s' hr v hv; cases hr
    simp only [recStmt, Stmt.killVars, List.mem_cons, List.mem_append] at hv
    rcases hv with rfl | (rfl | hv) | hv
    · exact Or.inl (by simp [Stmt.killVars])
    · exact Or.inl (by simp [Stmt.killVars])
    · rcases killVars_callIn fn [] m.nv x v hv with rfl | h | h
      · exact Or.inl (by simp [Stmt.killVars])
      · exact Or.inr (Or.inl h)
      · exact absurd (fn.ownArgs_sub _ (by rw [hp]; rfl) v h) (by simp)
    · exact Or.inl (by simp [Stmt.killVars, hv])
  | @callc m1 x c j σ zs k o fs te ms env cs f fn hc hj hf hx hb =>
    intro m' s' hr v hv; cases hr
    simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv
    rcases hv with rfl | (rfl | hv) | hv
    · exact Or.inl (by simp [Stmt.killVars])
    · exact Or.inr (Or.inl (Nat.le_refl _))
    · rcases killVars_callIn fn _ (m.nv + 1) x v hv with rfl | h | h
      · exact Or.inl (by simp [Stmt.killVars])
      · exact Or.inr (Or.inl (by omega))
      · have hl := hb.length_eq
        obtain ⟨i, hpi, hai⟩ := fn.ownArgs_pos _ hl v h
        rcases Nat.lt_or_ge i (zs.length + 1) with hi | hi
        · cases i with
          | zero =>
            simp at hai; subst hai; exact Or.inr (Or.inl (Nat.le_refl _))
          | succ k =>
            have hk : k < zs.length := by omega
            have hz : zs[k]? = some v := by
              simpa [List.getElem?_cons_succ, List.getElem?_append_left hk] using hai
            exact Or.inl (by simp [Stmt.killVars, List.mem_of_getElem? hz])
        · exact Or.inr (Or.inr ⟨c, by simp [Stmt.headCallc], o, fs, te, ms, env, cs, j, f, fn, zs, i, hc, hj, hf, hl, hi, hai, hpi⟩)
    · exact Or.inl (by simp [Stmt.killVars, hv])
  | _ =>
    intro m' s' hr v hv
    cases hr
    all_goals (simp only [Stmt.killVars, Rhs.vars, Expr.vars, handStmt, handStmtD, List.mem_cons, List.mem_append, List.not_mem_nil] at hv ⊢ <;> grind)


/-- ... dropping which package slot the statement calls. -/
theorem Step.killVars_sub {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ m' s', r = .ok m' s' → ∀ v ∈ s'.killVars, v ∈ s.killVars ∨ m.nv ≤ v ∨ CapInout P m v := by
  intro m' s' hr v hv
  rcases h.killVars_subH m' s' hr v hv with h1 | h1 | ⟨c, -, o, fs, te, ms, env, cs, j, f, fn, zs, i, b, t, hc⟩
  · exact Or.inl h1
  · exact Or.inr (Or.inl h1)
  · exact Or.inr (Or.inr ⟨c, o, fs, te, ms, env, cs, j, f, fn, zs, i, b, t, hc⟩)

end A2

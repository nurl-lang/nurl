module

public import D.RunCov

@[expose] public section

/-!
# A whole call, on the caller's frame (AGORA-1100, step 2c-iii)

A call that returns, seen from the caller's D frame on slots `S`:

* its first step (`A2.Step.letcall`) binds the parameters, and the D frame
  takes the `sink` hand-overs (`sinkOps`, `letcall_frame`);
* its inside then runs to its end and keeps which caller slots own a value
  (`callIn_owns_iff`), so the D frame stays related, each block now standing
  for what its owner holds after the call (`frameRel_reown`);
* the result binding `x` takes a fresh D block if it owns one
  (`frameRel_new_owner`).

`callIn_owns_iff` needs the call's `inout` arguments to own a value when the
inside starts. The caller's typing gives it before the first step
(`letcall_inout_owns`). Binding the parameters keeps it, because it changes
only `sink` arguments and fresh slots, and a typed call passes no `inout`
argument as a `sink` argument too (`CallT`: an argument that moves is no
other argument; `letcall_inout_start`).
-/

namespace D.Tie

open A2 A3

/-- Binding the parameters changes no caller slot but the `sink` arguments'. -/
theorem bindParams_keep : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y < base →
      (∀ p ∈ ps.zip as, p.1.1 = .sink → p.2 ≠ y) → m'.st y = m.st y := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ _ => rfl
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro y hy hs
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    rw [ih hy (fun p hp => hs p (List.mem_cons_of_mem _ hp))]
    simp [Mem.set, upd_ne _ _ hne]
  | @sink m m' t ps a as base i v _ _ ih =>
    intro y hy hs
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    have hya : y ≠ a := fun e => hs _ List.mem_cons_self rfl e.symm
    rw [ih hy (fun p hp => hs p (List.mem_cons_of_mem _ hp))]
    simp [Mem.set, upd_ne _ _ hne, upd_ne _ _ hya]
  | inout _ ih =>
    intro y hy hs
    exact ih hy (fun p hp => hs p (List.mem_cons_of_mem _ hp))

/-- A typed call passes no `inout` argument as a `sink` argument too: an
    argument that moves is no other argument (`CallT`). -/
theorem letcall_inout_not_sink {P : Prog} {m : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (ht : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) :
    ∀ v ∈ inoutArgs fn.params args, ∀ p ∈ fn.params.zip args, p.1.1 = .sink → p.2 ≠ v := by
  obtain ⟨_, Γ, F, Δ, ht, -⟩ := ht
  generalize hs : Stmt.letcall x f args k = s0 at ht
  induction ht with
  | letcall _ _ _ h4 =>
    cases hs
    obtain ⟨fn', hf', hlen, harg, -⟩ := h4
    rw [hf] at hf'; cases hf'
    intro v hv p hp hps hpv
    obtain ⟨i, b, t, hpi, rfl⟩ := inoutArgs_mem_iff hv
    obtain ⟨j, hj⟩ := List.mem_iff_getElem?.mp hp
    rw [List.getElem?_zip_eq_some] at hj
    obtain ⟨hpj, haj⟩ := hj
    have hil : i < fn.params.length := (List.getElem?_eq_some_iff.mp hpi).1
    have hjl : j < fn.params.length := (List.getElem?_eq_some_iff.mp hpj).1
    have hij : j ≠ i := fun e => by
      subst e; have h1 := Option.some.inj (hpi.symm.trans hpj); rw [← h1] at hps; cases hps
    obtain ⟨Ea, -, -, -, hmv, -⟩ := harg i hil
    have hmi : fn.params[i].1 = .inout b := by
      rw [List.getElem?_eq_some_iff.mp hpi |>.2]
    have hm : fn.params[i].1.moves = true := by rw [hmi]; rfl
    have hd := ((hmv hm).2.2.2.2 j hjl hij).1
    have hgj : args.getD j 0 = p.2 := by
      rw [List.getD_eq_getElem?_getD, haj]; rfl
    exact hd (hgj.trans hpv)
  | sub hw _ _ ih => exact ih hs
  | _ => cases hs

/-- **The call's `inout` arguments own a value when its inside starts**: the
    caller's typing gives it before the call (`letcall_inout_owns`), and
    binding the parameters keeps it (`bindParams_keep`,
    `letcall_inout_not_sink`). -/
theorem letcall_inout_start {P : Prog} {m m1 : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (ht : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn)
    (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    (hlt : ∀ a ∈ args, a < m.nv) :
    ∀ v ∈ inoutArgs fn.params args,
      Owns { (m1.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩
              with nv := m.nv + fn.nvars } v := by
  intro v hv
  have hva : v ∈ args := by
    obtain ⟨i, b, t, hpi, rfl⟩ := inoutArgs_mem_iff hv
    have hil : i < fn.params.length := (List.getElem?_eq_some_iff.mp hpi).1
    have hlen : args.length = fn.params.length := by
      obtain ⟨_, Γ, F, Δ, ht, -⟩ := ht
      generalize hs : Stmt.letcall x f args k = s0 at ht
      induction ht with
      | letcall _ _ _ h4 =>
        cases hs; obtain ⟨fn', hf', hlen, -⟩ := h4; rw [hf] at hf'; cases hf'; exact hlen
      | sub _ _ _ ih => exact ih hs
      | _ => cases hs
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem (hlen ▸ hil)]
    exact List.getElem_mem _
  have hvl := hlt v hva
  obtain ⟨w, hw⟩ := letcall_inout_owns ht hf v hv
  have hvx : v ≠ x := fun e => by rw [e, hx] at hw; cases hw
  have hvr : v ≠ m.nv + fn.params.length := fun e =>
    Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (e ▸ hvl))
  refine ⟨w, ?_⟩
  show ((m1.set x _).set _ _).st v = _
  simp only [Mem.set, upd_ne _ _ hvr, upd_ne _ _ hvx]
  rw [bindParams_keep hb hvl (letcall_inout_not_sink ht hf v hv)]
  exact hw

/-- The store a call's inside starts in: the parameters bound, the result
    binding `x` and the callee's result slot fresh (`A2.Step.letcall`). -/
def callStart (m m1 : Mem) (fn : Fn) (x : Var) : Mem :=
  { (m1.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩
      with nv := m.nv + fn.nvars }

/-- **A whole call, on the caller's frame.** A typed call `x := f(args)` that
    returns: its first step binds the parameters (`A2.Step.letcall`), and
    its inside then runs from `callStart` to its end. Seen from the caller's
    D frame on slots `S` (the arguments and `x` among them, all older than
    the call), the `sink` hand-overs (`sinkOps`) and then, if `x` comes to
    own a value, a fresh block for it (`new x`), take the frame to one
    related to the store after the call. Every other block stands for what
    its owner holds after the call (`callIn_owns_iff`, `frameRel_reown`). -/
theorem call_frame {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {m m1 : Mem} {x : Var}
    {f : Nat} {args : List Var} {k : Stmt} {fn : Fn}
    (htl : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) (hx : m.st x = none)
    (hb : BindParams m fn.params args m.nv 0 m1)
    {S : List Var} (hargs : ∀ a ∈ args, a ∈ S) (hlt : ∀ y ∈ S, y < m.nv) (hxS : x ∈ S)
    {st : D.JState} {ownMap : Nat → List Nat} (hr : FrameRel S m st.fr st.live ownMap)
    {Γ : Ctx} {F : List Var} {Δ : Ctx} (ht : StmtT P ξ Γ F (callIn fn args m.nv x) Δ)
    (hcd : MemCodes P (callStart m m1 fn x)) (hsc : (callIn fn args m.nv x).codesOK P)
    (hi : A2.Inv (callStart m m1 fn x) Γ F (callIn fn args m.nv x))
    (hz : HZ (callStart m m1 fn x) Γ (callIn fn args m.nv x))
    {m' : Mem} (hs : Steps P (callStart m m1 fn x) (callIn fn args m.nv x) (.ok m' .skip)) :
    ∃ st1, runJOps (sinkOps fn.params args) st = some st1 ∧
      ∃ st2, (st2 = st1 ∨ D.stepJC st1 (.new x) = some st2) ∧
        st2.lentB = st.lentB ∧ st2.jr = st.jr ∧
        ∃ ownMap', FrameRel S m' st2.fr st2.live ownMap' := by
  obtain ⟨st1, hrun, hl1, hj1, hr1⟩ := letcall_frame hx hb hargs hlt hr
  refine ⟨st1, hrun, ?_⟩
  have hh : HeapOK m' := by
    obtain ⟨_, _, hi', _⟩ := steps_frz hP hPc ht hcd hsc hi hz hs
    exact hi'.heap
  have hio := letcall_inout_start htl hf hx hb (fun a ha => hlt a (hargs a ha))
  have hiff : ∀ y ∈ S, y ≠ x → (Owns (callStart m m1 fn x) y ↔ Owns m' y) := fun y hy hyx =>
    callIn_owns_iff hP hPc (body_src hP hf) ht hcd hsc hi hz hio hs (hlt y hy) hyx
      (Nat.le_add_right _ _)
  have hnx : ¬ Owns (callStart m m1 fn x) x := by
    have hxr : x ≠ m.nv + fn.params.length := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (e ▸ hlt x hxS))
    rintro ⟨w, hw⟩
    simp [callStart, Mem.set, upd_ne _ _ hxr] at hw
  by_cases hox : Owns m' x
  · obtain ⟨st2, hnew, hl2, hj2, hr2⟩ := frameRel_new_owner hr1 hxS hnx hox hiff hh
    exact ⟨st2, .inr hnew, hl2.trans hl1, hj2.trans hj1, hr2⟩
  · refine ⟨st1, .inl rfl, hl1, hj1, frameRel_reown hr1 (fun y hy => ?_) hh⟩
    by_cases hyx : y = x
    · subst hyx; exact ⟨fun h => absurd h hnx, fun h => absurd h hox⟩
    · exact hiff y hy hyx

end D.Tie

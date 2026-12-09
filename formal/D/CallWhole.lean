module

public import D.RunCov
public import D.EmbDefs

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

In the caller's own run the inside runs as `scope x (seq c k)`. While `c` is
a frame, each caller step is a step of `c` (`callStmt_step`), so the
caller's simulation carries the cover on `c` from the start
(`callStart_cov`) step by step (`step_covE`), and reads the frame off it
once `c` is `skip`, whose cover is `KO` (`frame_of_ko`). `call_frame` is the
same for a run of the inside alone.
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
  | letcallk _ _ _ h4 =>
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

/-- A typed call's arguments are slots of the store: each is a binding of
    the context the call is typed in (`CallT`), whose slot the invariant
    holds (`MInv.slot`, `MInv.nvSt`). -/
theorem letcall_args_lt {P : Prog} {m : Mem} {x : Var} {f : Nat} {args : List Var} {k : Stmt}
    (ht : TypedAt P m (.letcall x f args k)) : ∀ a ∈ args, a < m.nv := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  have key : ∀ {Γ : Ctx}, MInv m Γ → (∃ fn : Fn, args.length = fn.params.length ∧
      ∀ i (h : i < fn.params.length), ∃ Ea, Γ (args.getD i 0) = some Ea) →
      ∀ a ∈ args, a < m.nv := by
    intro Γ hi ⟨fn, hlen, harg⟩ a ha
    obtain ⟨i, hi', rfl⟩ := List.mem_iff_getElem.mp ha
    obtain ⟨Ea, hEa⟩ := harg i (hlen ▸ hi')
    have hg : args.getD i 0 = args[i] := by simp [List.getD_eq_getElem?_getD, hi']
    rw [hg] at hEa
    obtain ⟨sl, hsl, -⟩ := hi.slot _ Ea hEa
    exact hi.nvSt _ (by rw [hsl]; rfl)
  generalize hs : Stmt.letcall x f args k = s0 at ht
  induction ht with
  | letcall _ _ _ h4 =>
    cases hs
    obtain ⟨fn', -, hlen, harg, -⟩ := h4
    exact key hi ⟨fn', hlen, fun i h => (harg i h).imp fun _ h => h.1⟩
  | letcallk _ _ _ h4 =>
    cases hs
    obtain ⟨fn', -, hlen, harg, -⟩ := h4
    exact key hi ⟨fn', hlen, fun i h => (harg i h).imp fun _ h => h.1⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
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
      | letcallk _ _ _ h4 =>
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

/-! ## The call inside the caller's run

In the caller's run the call's inside `c` runs as `scope x (seq c k)`
(`A2.callStmt`). While `c` is not source code (it is a frame, `scope` or
`scopeD`, until it closes), a step of the caller is a step of `c`: a `reap`
needs source code at its redex, and `seq c k` is not (`callStmt_step`). So
the caller's simulation keeps, at every state inside the call, a cover of
each caller slot on `c` itself (`step_covE`), and reads the D frame off it
when `c` has closed (`frame_of_ko`). -/

/-- A step of the caller inside a call is a step of the call's inside. -/
theorem callStmt_step {P : Prog} {m m' : Mem} {x : Var} {c k t : Stmt}
    (h : Step P m (.scope x (.seq c k)) (.ok m' t)) (hc : c.src = false) :
    ∃ c', t = .scope x (.seq c' k) ∧ Step P m c (.ok m' c') := by
  cases h with
  | scopeIn h1 =>
    cases h1 with
    | seqL h2 => exact ⟨_, rfl, h2⟩
    | seqSkip => simp [Stmt.src] at hc
    | reap hs _ _ => simp [Stmt.src, hc] at hs
  | reap hs _ _ => simp [Stmt.src] at hs

/-- **A typed step of the caller inside a call keeps the cover on the call's
    inside**: the caller stays typed, and each caller slot stays covered by
    `c` (`Step.cov` on the step of `c`, `callStmt_step`). -/
theorem step_covE {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {x : Var} {c k : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F (.scope x (.seq c k)) Δ) {m : Mem}
    (hcd : MemCodes P m) (hsc : (Stmt.scope x (.seq c k)).codesOK P)
    (hi : A2.Inv m Γ F (.scope x (.seq c k))) (hz : HZ m Γ (.scope x (.seq c k)))
    {m' : Mem} {t : Stmt} (hst : Step P m (.scope x (.seq c k)) (.ok m' t)) (hc : c.src = false)
    {M : Mem} {y : Var} (hy : y ∉ c.nmx) (hlt : y < m.nv) (hco : Cov M y m c) :
    ∃ c', t = .scope x (.seq c' k) ∧
      ∃ Γ', StmtT P ξ Γ' F t Δ ∧ A2.Inv m' Γ' F t ∧ MemCodes P m' ∧ t.codesOK P ∧ HZ m' Γ' t ∧
        Cov M y m' c' ∧ y ∉ c'.nmx ∧ y < m'.nv := by
  obtain ⟨c', rfl, hstc⟩ := callStmt_step hst hc
  have hta : TypedAt P m c := (TypedAt.scope ⟨_, Γ, F, Δ, ht, hi.toMInv⟩).seq
  obtain ⟨hc', hy'⟩ := Step.cov hP hstc hcd hta hi.catchOK hy hlt hco
  obtain ⟨Γ', ht', hi', _, hz', _⟩ := preservation_frz hP ht hcd hi hst hz
  obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
  exact ⟨c', rfl, Γ', ht', hi', hcd', hsc', hz', hc', hy',
    Nat.lt_of_lt_of_le hlt (preservation_nv hP ht hcd hi hst hz)⟩

/-- A call's inside is a frame, not source code. -/
theorem callIn_src (fn : Fn) (args : List Var) (base : Nat) (x : Var) :
    (callIn fn args base x).src = false := by
  unfold callIn resFrame; split <;> rfl

/-- **The cover at the call's start**: each caller slot older than the call
    but `x` is held by the call's inside only in its frozen node's record,
    and covered by it (`cov_callIn`; the `inout` arguments own a value,
    `letcall_inout_start`). -/
theorem callStart_cov {P : Prog} {m m1 : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (hP : ProgOK P) (htl : TypedAt P m (.letcall x f args k))
    (hf : P[f]? = some fn) (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    (hlt : ∀ a ∈ args, a < m.nv) {y : Var} (hyb : y < m.nv) (hyx : y ≠ x) :
    Cov (callStart m m1 fn x) y (callStart m m1 fn x) (callIn fn args m.nv x) ∧
      y ∉ (callIn fn args m.nv x).nmx :=
  ⟨cov_callIn (body_src hP hf) _ _ _ (letcall_inout_start htl hf hx hb hlt y) (Or.inl rfl),
    fun h => (nmx_callIn h).elim (fun h => absurd hyb (Nat.not_lt.mpr h)) hyx⟩

/-- The result binding owns nothing when the call's inside starts. -/
theorem callStart_x_not_owns {m m1 : Mem} {fn : Fn} {x : Var} (hx : x < m.nv) :
    ¬ Owns (callStart m m1 fn x) x := by
  have hxr : x ≠ m.nv + fn.params.length := fun e =>
    Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (e ▸ hx))
  rintro ⟨w, hw⟩
  simp [callStart, Mem.set, upd_ne _ _ hxr] at hw

/-- **The caller's frame once the call's inside has closed**: if every
    caller slot of `S` but `x` is kept (`KO`, which a cover of `skip` is)
    from the call's start `M` to `m'`, the `sink` hand-overs and then, if `x`
    comes to own a value, `new x` relate the frame to `m'`. -/
theorem frame_of_ko {m m1 m' : Mem} {x : Var} {args : List Var} {fn : Fn}
    (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    {S : List Var} (hargs : ∀ a ∈ args, a ∈ S) (hlt : ∀ y ∈ S, y < m.nv) (hxS : x ∈ S)
    {st : D.JState} {ownMap : Nat → List Nat} (hr : FrameRel S m st.fr st.live ownMap)
    (hko : ∀ y ∈ S, y ≠ x → KO ((callStart m m1 fn x).st y) (m'.st y)) (hh : HeapOK m') :
    ∃ st1, runJOps (sinkOps fn.params args) st = some st1 ∧
      ∃ st2, (st2 = st1 ∨ D.stepJC st1 (.new x) = some st2) ∧
        st2.lentB = st.lentB ∧ st2.jr = st.jr ∧
        ∃ ownMap', FrameRel S m' st2.fr st2.live ownMap' := by
  obtain ⟨st1, hrun, hl1, hj1, hr1⟩ := letcall_frame hx hb hargs hlt hr
  refine ⟨st1, hrun, ?_⟩
  have hiff : ∀ y ∈ S, y ≠ x → (Owns (callStart m m1 fn x) y ↔ Owns m' y) := fun y hy hyx =>
    owns_iff_of_ko (hko y hy hyx)
  have hnx := callStart_x_not_owns (m := m) (m1 := m1) (fn := fn) (hlt x hxS)
  by_cases hox : Owns m' x
  · obtain ⟨st2, hnew, hl2, hj2, hr2⟩ := frameRel_new_owner hr1 hxS hnx hox hiff hh
    exact ⟨st2, .inr hnew, hl2.trans hl1, hj2.trans hj1, hr2⟩
  · refine ⟨st1, .inl rfl, hl1, hj1, frameRel_reown hr1 (fun y hy => ?_) hh⟩
    by_cases hyx : y = x
    · subst hyx; exact ⟨fun h => absurd h hnx, fun h => absurd h hox⟩
    · exact hiff y hy hyx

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
  have hh : HeapOK m' := by
    obtain ⟨_, _, hi', _⟩ := steps_frz hP hPc ht hcd hsc hi hz hs
    exact hi'.heap
  have hio := letcall_inout_start htl hf hx hb (fun a ha => hlt a (hargs a ha))
  exact frame_of_ko hx hb hargs hlt hxS hr (fun y hy hyx =>
    callIn_keeps_owned hP hPc (body_src hP hf) ht hcd hsc hi hz hio hs (hlt y hy) hyx
      (Nat.le_add_right _ _)) hh

/-! ## The same, with the extractor's registers (`FrameRelR`)

The extractor hands a `sink` argument over through a register
(`tie_reg_sink`), so the caller's simulation runs on `FrameRelR`, the
relation with the register slots wiped. Its parts other than `rel` name
the D state alone, so a call's end, which changes only the store and then
runs `new x` on a variable, keeps them. -/

/-- `frameRel_reown` on `FrameRelR`. -/
theorem frameRelR_reown {S R : List Var} {m m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (h : FrameRelR S R m st ownMap)
    (hown : ∀ x ∈ S, Owns m x ↔ Owns m' x) (hh : HeapOK m') :
    ∃ ownMap', FrameRelR S R m' st ownMap' := by
  obtain ⟨ownMap', hr'⟩ := frameRel_reown h.rel hown hh
  exact ⟨ownMap', h.disj, h.regFlg, h.regMade, h.lentMade, h.jrIn, h.jrNodup, hr'⟩

/-- `new x` on a variable commutes with wiping the registers. -/
theorem scrub_new {R : List Var} {st st' : D.JState} {x : Var} (hxR : x ∉ R)
    (h : D.stepJC st (.new x) = some st') :
    D.stepJC ⟨scrub R st.fr, st.live, st.lentB, st.jr⟩ (.new x) =
      some ⟨scrub R st'.fr, st'.live, st'.lentB, st'.jr⟩ := by
  obtain ⟨⟨val, flg, n⟩, live, lentB, jr⟩ := st
  simp only [D.stepJC, Option.some.injEq] at h ⊢
  subst h
  simp only [scrub, D.JState.mk.injEq, D.Fr.mk.injEq, and_true]
  funext y
  by_cases hyR : y ∈ R
  · have hyx : y ≠ x := fun e => hxR (e ▸ hyR)
    simp [D.upd, hyR, hyx]
  · by_cases hyx : y = x <;> simp [D.upd, hyR, hyx, hxR]

/-- `frameRel_new_owner` on `FrameRelR`. -/
theorem frameRelR_new_owner {S R : List Var} {m m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) {x : Var} (hxS : x ∈ S)
    (hnx : ¬ Owns m x) (hx' : Owns m' x) (hiff : ∀ y ∈ S, y ≠ x → (Owns m y ↔ Owns m' y))
    (hh : HeapOK m') :
    ∃ st', D.stepJC st (.new x) = some st' ∧ st'.lentB = st.lentB ∧ st'.jr = st.jr ∧
      ∃ ownMap', FrameRelR S R m' st' ownMap' := by
  have hxR : x ∉ R := fun h => hr.disj x h hxS
  obtain ⟨⟨val, flg, n⟩, live, lentB, jr⟩ := st
  obtain ⟨st2, hnew, -, -, ownMap', hr2⟩ :=
    frameRel_new_owner (st := ⟨scrub R ⟨val, flg, n⟩, live, lentB, jr⟩) hr.rel hxS hnx hx' hiff hh
  have hst : D.stepJC ⟨⟨val, flg, n⟩, live, lentB, jr⟩ (.new x) =
      some ⟨⟨D.upd val x (some n), D.upd flg x true, n + 1⟩, n :: live, lentB, jr⟩ := rfl
  have hsc := scrub_new hxR hst
  rw [hnew] at hsc; cases hsc
  refine ⟨_, hst, rfl, rfl, ownMap', ?_⟩
  refine ⟨hr.disj, fun r hrR => ?_, fun r hrR b hb => ?_, fun b hb => ?_, hr.jrIn, hr.jrNodup, hr2⟩
  · have hrx : r ≠ x := fun e => hxR (e ▸ hrR)
    simpa [D.upd, hrx] using hr.regFlg r hrR
  · have hrx : r ≠ x := fun e => hxR (e ▸ hrR)
    simp only [D.upd, hrx, ite_false] at hb
    exact Nat.lt_succ_of_lt (hr.regMade r hrR b hb)
  · obtain ⟨hlt, hnl⟩ := hr.lentMade b hb
    refine ⟨Nat.lt_succ_of_lt hlt, fun hm => ?_⟩
    rcases List.mem_cons.mp hm with rfl | hm
    · exact Nat.lt_irrefl _ hlt
    · exact hnl hm

/-- **The caller's frame at the call's end, with registers**: the frame
    related to the call's start `M` (after the `sink` hand-overs) is related
    to the store `m'` after it, through `new x` if `x` comes to own a value,
    when every other variable is kept (`KO`) and `x` owned nothing at the
    start. -/
theorem frameR_of_ko {S R : List Var} {M m' : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R M st ownMap) {x : Var} (hxS : x ∈ S) (hnx : ¬ Owns M x)
    (hko : ∀ y ∈ S, y ≠ x → KO (M.st y) (m'.st y)) (hh : HeapOK m') :
    ∃ st2, (st2 = st ∨ D.stepJC st (.new x) = some st2) ∧
      st2.lentB = st.lentB ∧ st2.jr = st.jr ∧ ∃ ownMap', FrameRelR S R m' st2 ownMap' := by
  have hiff : ∀ y ∈ S, y ≠ x → (Owns M y ↔ Owns m' y) := fun y hy hyx =>
    owns_iff_of_ko (hko y hy hyx)
  by_cases hox : Owns m' x
  · obtain ⟨st2, hnew, hl, hj, hr2⟩ := frameRelR_new_owner hr hxS hnx hox hiff hh
    exact ⟨st2, .inr hnew, hl, hj, hr2⟩
  · refine ⟨st, .inl rfl, rfl, rfl, frameRelR_reown hr (fun y hy => ?_) hh⟩
    by_cases hyx : y = x
    · subst hyx; exact ⟨fun h => absurd h hnx, fun h => absurd h hox⟩
    · exact hiff y hy hyx

/-! ## The caller inside a call: one invariant for every caller slot

`MidCall S x M m c`: at the store `m`, the call's inside `c` (started at
`M`) covers every caller slot of `S` but the result binding `x`, holds it
nowhere outside a record, and the slot is older than `m`'s fresh ones. The
caller's simulation carries it from the call's start (`midCall_start`)
over each step (`midCall_step`) and the sweep after it (`midCall_sweepD`),
and reads the frame off it when `c` is `skip` (`midCall_end`). -/

def MidCall (S : List Var) (x : Var) (M m : Mem) (c : Stmt) : Prop :=
  ∀ y ∈ S, y ≠ x → Cov M y m c ∧ y ∉ c.nmx ∧ y < m.nv

/-- At the call's start. -/
theorem midCall_start {P : Prog} {m m1 : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (hP : ProgOK P) (htl : TypedAt P m (.letcall x f args k))
    (hf : P[f]? = some fn) (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    {S : List Var} (hlt : ∀ y ∈ S, y < m.nv) :
    MidCall S x (callStart m m1 fn x) (callStart m m1 fn x) (callIn fn args m.nv x) := by
  intro y hy hyx
  obtain ⟨hc, hn⟩ := callStart_cov hP htl hf hx hb (letcall_args_lt htl) (hlt y hy) hyx
  exact ⟨hc, hn, Nat.lt_of_lt_of_le (hlt y hy) (Nat.le_add_right _ _)⟩

/-- **Over a typed step of the caller**, while the inside is a frame. -/
theorem midCall_step {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {x : Var} {c k : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F (.scope x (.seq c k)) Δ) {m : Mem}
    (hcd : MemCodes P m) (hsc : (Stmt.scope x (.seq c k)).codesOK P)
    (hi : A2.Inv m Γ F (.scope x (.seq c k))) (hz : HZ m Γ (.scope x (.seq c k)))
    {m' : Mem} {t : Stmt} (hst : Step P m (.scope x (.seq c k)) (.ok m' t)) (hc : c.src = false)
    {S : List Var} {M : Mem} (hmc : MidCall S x M m c) :
    ∃ c', t = .scope x (.seq c' k) ∧
      ∃ Γ', StmtT P ξ Γ' F t Δ ∧ A2.Inv m' Γ' F t ∧ MemCodes P m' ∧ t.codesOK P ∧ HZ m' Γ' t ∧
        MidCall S x M m' c' := by
  obtain ⟨c', rfl, hstc⟩ := callStmt_step hst hc
  obtain ⟨Γ', ht', hi', _, hz', _⟩ := preservation_frz hP ht hcd hi hst hz
  obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
  refine ⟨c', rfl, Γ', ht', hi', hcd', hsc', hz', fun y hy hyx => ?_⟩
  obtain ⟨hco, hyn, hlt⟩ := hmc y hy hyx
  obtain ⟨c'', he, -, -, -, -, -, -, hc', hy', hlt'⟩ :=
    step_covE hP hPc ht hcd hsc hi hz hst hc hyn hlt hco
  cases he
  exact ⟨hc', hy', hlt'⟩

/-- **Over the sweep** after a step: it keeps every slot. -/
theorem midCall_sweepD {S : List Var} {x : Var} {M m : Mem} {c : Stmt}
    (h : MidCall S x M m c) : MidCall S x M m.sweepD c := fun y hy hyx =>
  have ⟨hc, hn, hl⟩ := h y hy hyx
  ⟨cov_st (by rw [Mem.sweepD_st]) hc, hn, by simpa using hl⟩

/-- **At the call's end** (the inside is `skip`): the caller's frame, related
    at the call's start, is related after it, through `new x` if `x` comes to
    own a value. -/
theorem midCall_end {S R : List Var} {M m' : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R M st ownMap) {x : Var} (hxS : x ∈ S) (hnx : ¬ Owns M x)
    (hmc : MidCall S x M m' .skip) (hh : HeapOK m') :
    ∃ st2, (st2 = st ∨ D.stepJC st (.new x) = some st2) ∧
      st2.lentB = st.lentB ∧ st2.jr = st.jr ∧ ∃ ownMap', FrameRelR S R m' st2 ownMap' :=
  frameR_of_ko hr hxS hnx (fun y hy hyx => (hmc y hy hyx).1) hh

/-! ## The call's first step with the extractor's registers

The extractor hands each `sink` argument `a` over through a register `r`:
`read a; copy r a; off a; sink r; off r` (`tie_reg_sink`). `sinkOpsR` is a
model of those hand-overs: it lists them in parameter order, a register for
each argument, each hand-over whole before the next. The extracted graph
interleaves them differently (copies at the loads, sinks at the call);
relating it to this list is step 2c-iv's. -/

/-- `frameRel_set` on `FrameRelR`. -/
theorem frameRelR_set {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelR S R m st ownMap) {x : Var} {sl : A2.Slot}
    (hx : x ∉ S ∨ (¬ Owns m x ∧ ∀ v, sl ≠ ⟨true, some v⟩)) :
    FrameRelR S R (m.set x sl) st ownMap :=
  ⟨h.disj, h.regFlg, h.regMade, h.lentMade, h.jrIn, h.jrNodup, frameRel_set h.rel hx⟩

/-- `frameRel_nv` on `FrameRelR`. -/
theorem frameRelR_nv {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelR S R m st ownMap) (n : Nat) : FrameRelR S R { m with nv := n } st ownMap :=
  ⟨h.disj, h.regFlg, h.regMade, h.lentMade, h.jrIn, h.jrNodup, frameRel_nv h.rel n⟩

/-- The `sink` hand-overs of a call through registers, in parameter order. -/
def sinkOpsR : List (PMode × Ty) → List Var → List Var → List D.JOp
  | (.sink, _) :: ps, a :: as, r :: rs =>
      [.read a, .copy r a, .off a, .sink r, .off r] ++ sinkOpsR ps as rs
  | _ :: ps, _ :: as, _ :: rs => sinkOpsR ps as rs
  | _, _, _ => []

/-- **Binding the parameters, with registers**: the hand-overs of the `sink`
    arguments through their registers take a frame related to the caller's
    store to one related to the store with the parameters bound. -/
theorem bindParams_frameR {S R : List Var} :
    ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
      BindParams m ps as base i m' → ∀ {rs : List Var}, rs.length = as.length →
      (∀ r ∈ rs, r ∈ R) → (∀ a ∈ sinkArgs ps as, a ∈ S) → (∀ y ∈ S, y < base) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, FrameRelR S R m st ownMap →
        ∃ st', runJOps (sinkOpsR ps as rs) st = some st' ∧ FrameRelR S R m' st' ownMap := by
  intro m m' ps as base i hb
  induction hb with
  | nil => intro rs _ _ _ _ st _ hr; exact ⟨st, by cases rs <;> rfl, hr⟩
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro rs hlen hrR has hlt st ownMap hr
    obtain _ | ⟨r, rs⟩ := rs
    · cases hlen
    have hout : base + i ∉ S := fun h =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (hlt _ h))
    exact ih (Nat.succ.inj hlen) (fun r' h => hrR r' (List.mem_cons_of_mem _ h))
      (fun a' h => has a' (by simpa [sinkArgs] using h)) hlt (frameRelR_set hr (Or.inl hout))
  | @sink m m' t ps a as base i v hav _ ih =>
    intro rs hlen hrR has hlt st ownMap hr
    obtain _ | ⟨r, rs⟩ := rs
    · cases hlen
    have haS : a ∈ S := has a (by simp [sinkArgs])
    obtain ⟨st1, -, -, -, -, hrun1, -, hr1⟩ :=
      tie_reg_sink hr haS (hrR r List.mem_cons_self) hav
    have hout : base + i ∉ S := fun h =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (hlt _ h))
    obtain ⟨st', hrun, hr'⟩ := ih (Nat.succ.inj hlen) (fun r' h => hrR r' (List.mem_cons_of_mem _ h))
      (fun a' h => has a' (by simp [sinkArgs, h])) hlt (frameRelR_set hr1 (Or.inl hout))
    refine ⟨st', ?_, hr'⟩
    simp only [sinkOpsR]
    rw [runJOps_append, hrun1]
    exact hrun
  | @inout m m' b t ps a as base i _ ih =>
    intro rs hlen hrR has hlt st ownMap hr
    obtain _ | ⟨r, rs⟩ := rs
    · cases hlen
    exact ih (Nat.succ.inj hlen) (fun r' h => hrR r' (List.mem_cons_of_mem _ h))
      (fun a' h => has a' (by simpa [sinkArgs] using h)) hlt hr

/-- **A call's first step, with registers** (`letcall_frame` on
    `FrameRelR`): the caller's frame after the register hand-overs is related
    to the call's start. -/
theorem letcall_frameR {S R : List Var} {m m1 : Mem} {fn : Fn} {args : List Var} {x : Var}
    (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    {rs : List Var} (hlen : rs.length = args.length) (hrR : ∀ r ∈ rs, r ∈ R)
    (hargs : ∀ a ∈ sinkArgs fn.params args, a ∈ S) (hlt : ∀ y ∈ S, y < m.nv)
    {st : D.JState} {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) :
    ∃ st', runJOps (sinkOpsR fn.params args rs) st = some st' ∧
      FrameRelR S R (callStart m m1 fn x) st' ownMap := by
  obtain ⟨st', hrun, hr'⟩ := bindParams_frameR hb hlen hrR hargs hlt hr
  refine ⟨st', hrun, ?_⟩
  have h1 := frameRelR_set hr' (x := x) (sl := ⟨fn.resOwn, none⟩) (by
    by_cases hxS : x ∈ S
    · refine Or.inr ⟨fun ho => ?_, fun v h => by injection h with _ h2; cases h2⟩
      obtain ⟨w, hw⟩ := bindParams_owns hb (hlt x hxS) ho; rw [hx] at hw; cases hw
    · exact Or.inl hxS)
  have hout : m.nv + fn.params.length ∉ S := fun h =>
    Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (hlt _ h))
  exact frameRelR_nv (frameRelR_set h1 (Or.inl hout)) _

/-! ## A call inside the caller's evaluation context

In a body, a call runs under the frames and sequences around it: the
caller's state is `C[scope x (seq c k)]` for a context `C` of `seq _ b`
and `scope y _`. Every step of it is still a step of `c` while `c` is a
frame (`ctx_call_step`), and the cover on `c` uses `c`'s own typing and
`CatchOK`, both read off the whole state's (`ECtx.typedAt`, `ECtx.catchOK`,
`midCall_stepC`); the whole state's are kept by A2's preservation as for
any step. -/

/-- An evaluation context of `seq _ b` and `scope y _` frames. -/
inductive ECtx where
  | hole
  | seqL (C : ECtx) (b : Stmt)
  | scope (y : Var) (C : ECtx)

def ECtx.plug : ECtx → Stmt → Stmt
  | .hole, s => s
  | .seqL C b, s => .seq (C.plug s) b
  | .scope y C, s => .scope y (C.plug s)

/-- A plugged frame is not source code. -/
theorem ECtx.plug_src {x : Var} {c k : Stmt} :
    ∀ C : ECtx, (C.plug (.scope x (.seq c k))).src = false
  | .hole => rfl
  | .seqL C b => by simp [ECtx.plug, Stmt.src, ECtx.plug_src C]
  | .scope _ _ => rfl

/-- A plugged frame is not `skip`. -/
theorem ECtx.plug_ne_skip {x : Var} {c k : Stmt} :
    ∀ C : ECtx, C.plug (.scope x (.seq c k)) ≠ .skip
  | .hole => by simp [ECtx.plug]
  | .seqL _ _ => by simp [ECtx.plug]
  | .scope _ _ => by simp [ECtx.plug]

/-- **A caller step inside a context, while a call runs, is a step of the
    call's inside.** -/
theorem ctx_call_step {P : Prog} {x : Var} {c k : Stmt} (hc : c.src = false) :
    ∀ (C : ECtx) {m m' : Mem} {t : Stmt}, Step P m (C.plug (.scope x (.seq c k))) (.ok m' t) →
      ∃ c', t = C.plug (.scope x (.seq c' k)) ∧ Step P m c (.ok m' c')
  | .hole, _, _, _, h => callStmt_step h hc
  | .seqL C b, m, m', t, h => by
    simp only [ECtx.plug] at h
    generalize hA : C.plug (.scope x (.seq c k)) = A at h
    cases h with
    | seqL h1 =>
      subst hA
      obtain ⟨c', rfl, h2⟩ := ctx_call_step hc C h1
      exact ⟨c', rfl, h2⟩
    | seqSkip => exact absurd hA (ECtx.plug_ne_skip C)
    | reap hs _ _ => subst hA; simp [Stmt.src, ECtx.plug_src C] at hs
  | .scope y C, m, m', t, h => by
    simp only [ECtx.plug] at h
    generalize hA : C.plug (.scope x (.seq c k)) = A at h
    cases h with
    | scopeIn h1 =>
      subst hA
      obtain ⟨c', rfl, h2⟩ := ctx_call_step hc C h1
      exact ⟨c', rfl, h2⟩
    | scopeSkip => exact absurd hA (ECtx.plug_ne_skip C)
    | reap hs _ _ => simp [Stmt.src] at hs

/-- The plugged statement's typing gives its hole's. -/
theorem ECtx.typedAt {P : Prog} {m : Mem} {s : Stmt} :
    ∀ C : ECtx, TypedAt P m (C.plug s) → TypedAt P m s
  | .hole, h => h
  | .seqL C _, h => ECtx.typedAt C h.seq
  | .scope _ C, h => ECtx.typedAt C h.scope

/-- `CatchOK` of the plugged statement is its hole's. -/
theorem ECtx.catchOK {m : Mem} {s : Stmt} : ∀ C : ECtx, CatchOK m (C.plug s) → CatchOK m s
  | .hole, h => h
  | .seqL C _, h => ECtx.catchOK C h
  | .scope _ C, h => ECtx.catchOK C h

/-- **`MidCall` over a caller step inside a context.** -/
theorem midCall_stepC {P : Prog} (hP : ProgOK P) {x : Var} {c k : Stmt} (C : ECtx) {m : Mem}
    (hcd : MemCodes P m) (ht : TypedAt P m (C.plug (.scope x (.seq c k))))
    (hck : CatchOK m (C.plug (.scope x (.seq c k))))
    {m' : Mem} {t : Stmt} (hst : Step P m (C.plug (.scope x (.seq c k))) (.ok m' t))
    (hc : c.src = false) (hnv : m.nv ≤ m'.nv) {S : List Var} {M : Mem} (hmc : MidCall S x M m c) :
    ∃ c', t = C.plug (.scope x (.seq c' k)) ∧ MidCall S x M m' c' := by
  obtain ⟨c', rfl, hstc⟩ := ctx_call_step hc C hst
  have hta : TypedAt P m c := ((ECtx.typedAt C ht).scope).seq
  have hckc : CatchOK m c := ECtx.catchOK (s := .scope x (.seq c k)) C hck
  refine ⟨c', rfl, fun y hy hyx => ?_⟩
  obtain ⟨hco, hyn, hlt⟩ := hmc y hy hyx
  obtain ⟨hc', hy'⟩ := Step.cov hP hstc hcd hta hckc hyn hlt hco
  exact ⟨hc', hy', Nat.lt_of_lt_of_le hlt hnv⟩


/-- **The call's end, with a static result op**: when `x` owns a value after
    the call exactly when the callee hands an owned result back
    (`hres`, AGORA-1124's `call_res_owns`), the frame after it runs
    `resOps fn.resOwn x`, decided by the callee's signature. (The
    extractor may emit that `new` later, on a virtual slot, for a result
    it holds in a register; relating the two is step 2c-iv's.) -/
theorem midCall_end_res {S R : List Var} {M m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R M st ownMap) {x : Var} (hxS : x ∈ S)
    (hnx : ¬ Owns M x) (hmc : MidCall S x M m' .skip) (hh : HeapOK m') {resOwn : Bool}
    (hres : Owns m' x ↔ resOwn = true) :
    ∃ st2, runJOps (resOps resOwn x) st = some st2 ∧
      st2.lentB = st.lentB ∧ st2.jr = st.jr ∧ ∃ ownMap', FrameRelR S R m' st2 ownMap' := by
  have hiff : ∀ y ∈ S, y ≠ x → (Owns M y ↔ Owns m' y) := fun y hy hyx =>
    owns_iff_of_ko (hmc y hy hyx).1
  cases ho : resOwn
  · have hox : ¬ Owns m' x := fun h => by rw [ho] at hres; exact absurd (hres.mp h) (by simp)
    refine ⟨st, rfl, rfl, rfl, frameRelR_reown hr (fun y hy => ?_) hh⟩
    by_cases hyx : y = x
    · subst hyx; exact ⟨fun h => absurd h hnx, fun h => absurd h hox⟩
    · exact hiff y hy hyx
  · have hox : Owns m' x := hres.mpr ho
    obtain ⟨st2, hnew, hl, hj, hr2⟩ := frameRelR_new_owner hr hxS hnx hox hiff hh
    refine ⟨st2, ?_, hl, hj, hr2⟩
    simp only [resOps, ite_true, runJOps, hnew, Option.bind_some]

/-! ## A call that may panic, from the checker's verdict (Option B)

`tie_panicPt` asks that every slot owning a block be in the journal. The
certificate's checker already decides more: `D.checkCFG_prefix_sound` says
every finite execution of the lowered graph, one cut off at a panicking call
included, runs without a failing step (`runJCPre`). So where the frame's
operations so far are a prefix of such an execution and the next one is the
call's `panicPt`, the drain succeeds there, and the step leaves the state,
and so the frame relation, as they are. -/

/-- A prefix run the checker accepts goes on accepting after any part of it
    that ran. -/
theorem runJCPre_after {a b : List D.JOp} {st st' : D.JState}
    (h : D.runJCPre (a ++ b) st = true) (ha : runJOps a st = some st') :
    D.runJCPre b st' = true := by
  induction a generalizing st with
  | nil => cases ha; simpa using h
  | cons o os ih =>
    simp only [List.cons_append, D.runJCPre] at h
    simp only [runJOps] at ha
    cases hs : D.stepJC st o with
    | none => rw [hs] at ha; cases ha
    | some s1 =>
      rw [hs] at h ha
      exact ih h ha

/-- **A call that may panic, by the checker**: where the checker accepts the
    run `pre ++ panicPt :: rest` and `pre` took the frame to `st`, the drain
    at the call succeeds, the `panicPt` step keeps `st`, and the frame stays
    related to the same A2 store. No journal-completeness premise is needed. -/
theorem panicPt_of_pre {S R : List Var} {m : Mem} {st0 st : D.JState}
    {ownMap : Nat → List Nat} {pre rest : List D.JOp}
    (hpre : D.runJCPre (pre ++ .panicPt :: rest) st0 = true)
    (hrun : runJOps pre st0 = some st) (hr : FrameRelR S R m st ownMap) :
    D.drainJ st.fr st.jr st.live = true ∧ runJOps [.panicPt] st = some st ∧
      FrameRelR S R m st ownMap := by
  have h := runJCPre_after hpre hrun
  simp only [D.runJCPre, D.stepJC] at h
  by_cases hd : D.drainJ st.fr st.jr st.live = true
  · refine ⟨hd, ?_, hr⟩
    simp [runJOps, D.stepJC, hd]
  · simp [hd] at h

end D.Tie

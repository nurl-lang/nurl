module

public import D.OwnBorrow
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
    obtain ⟨_, _, _, h4, _⟩ := h4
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
    obtain ⟨_, _, _, h4, _⟩ := h4
    obtain ⟨fn', -, hlen, harg, -⟩ := h4
    exact key hi ⟨fn', hlen, fun i h => (harg i h).imp fun _ h => h.1⟩
  | letcallk _ _ _ h4 =>
    cases hs
    obtain ⟨fn', -, hlen, harg, -⟩ := h4
    exact key hi ⟨fn', hlen, fun i h => (harg i h).imp fun _ h => h.1⟩
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

/-- A typed closure call's arguments — the package `c` the call goes
    through, then `zs` — are slots of the store, as `letcall_args_lt`'s:
    `callc`'s `CallT` types them against the interface (AGORA-1244). -/
theorem callc_args_lt {P : Prog} {m : Mem} {x c : Var} {j σ : Nat} {zs : List Var} {k : Stmt}
    (ht : TypedAt P m (.callc x c j σ zs k)) : ∀ a ∈ c :: zs, a < m.nv := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  have key : ∀ {Γ : Ctx}, MInv m Γ → (∃ fn : Fn, (c :: zs).length = fn.params.length ∧
      ∀ i (h : i < fn.params.length), ∃ Ea, Γ ((c :: zs).getD i 0) = some Ea) →
      ∀ a ∈ c :: zs, a < m.nv := by
    intro Γ hi ⟨fn, hlen, harg⟩ a ha
    obtain ⟨i, hi', rfl⟩ := List.mem_iff_getElem.mp ha
    obtain ⟨Ea, hEa⟩ := harg i (hlen ▸ hi')
    have hg : (c :: zs).getD i 0 = (c :: zs)[i] := by
      rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hi']; rfl
    rw [hg] at hEa
    obtain ⟨sl, hsl, -⟩ := hi.slot _ Ea hEa
    exact hi.nvSt _ (by rw [hsl]; rfl)
  generalize hs : Stmt.callc x c j σ zs k = s0 at ht
  induction ht with
  | callc _ _ _ _ _ _ _ _ _ h10 =>
    cases hs
    obtain ⟨fn', -, hlen, harg, -⟩ := h10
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
        cases hs; obtain ⟨_, _, _, h4, _⟩ := h4; obtain ⟨fn', hf', hlen, -⟩ := h4; rw [hf] at hf'; cases hf'; exact hlen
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
    `c` (`Step.covA` on the step of `c`, `callStmt_step`). -/
theorem step_covEA {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {any : Bool} {Γ : Ctx}
    {F : List Var} {x : Var} {c k : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F (.scope x (.seq c k)) Δ)
    {m : Mem} (hcd : MemCodes P m) (hsc : (Stmt.scope x (.seq c k)).codesOK P)
    (hi : A2.Inv m Γ F (.scope x (.seq c k))) (hz : HZ m Γ (.scope x (.seq c k)))
    {m' : Mem} {t : Stmt} (hst : Step P m (.scope x (.seq c k)) (.ok m' t)) (hc : c.src = false)
    {M : Mem} {y : Var} (hy : y ∉ c.nmx) (hlt : y < m.nv) (hco : CovA any M y m c) :
    ∃ c', t = .scope x (.seq c' k) ∧
      ∃ Γ', StmtT P ξ Γ' F t Δ ∧ A2.Inv m' Γ' F t ∧ MemCodes P m' ∧ t.codesOK P ∧ HZ m' Γ' t ∧
        CovA any M y m' c' ∧ y ∉ c'.nmx ∧ y < m'.nv := by
  obtain ⟨c', rfl, hstc⟩ := callStmt_step hst hc
  have hta : TypedAt P m c := (TypedAt.scope ⟨_, Γ, F, Δ, ht, hi.toMInv⟩).seq
  obtain ⟨hc', hy'⟩ := Step.covA hP hstc hcd hta hi.catchOK hy hlt hco
  obtain ⟨Γ', ht', hi', _, hz', _⟩ := preservation_frz hP ht hcd hi hst hz
  obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
  exact ⟨c', rfl, Γ', ht', hi', hcd', hsc', hz', hc', hy',
    Nat.lt_of_lt_of_le hlt (preservation_nv hP ht hcd hi hst hz)⟩

theorem step_covE {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {Γ : Ctx} {F : List Var}
    {x : Var} {c k : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F (.scope x (.seq c k)) Δ) {m : Mem}
    (hcd : MemCodes P m) (hsc : (Stmt.scope x (.seq c k)).codesOK P)
    (hi : A2.Inv m Γ F (.scope x (.seq c k))) (hz : HZ m Γ (.scope x (.seq c k)))
    {m' : Mem} {t : Stmt} (hst : Step P m (.scope x (.seq c k)) (.ok m' t)) (hc : c.src = false)
    {M : Mem} {y : Var} (hy : y ∉ c.nmx) (hlt : y < m.nv) (hco : Cov M y m c) :
    ∃ c', t = .scope x (.seq c' k) ∧
      ∃ Γ', StmtT P ξ Γ' F t Δ ∧ A2.Inv m' Γ' F t ∧ MemCodes P m' ∧ t.codesOK P ∧ HZ m' Γ' t ∧
        Cov M y m' c' ∧ y ∉ c'.nmx ∧ y < m'.nv :=
  step_covEA hP hPc ht hcd hsc hi hz hst hc hy hlt hco

/-- A call's inside is a frame, not source code. -/
theorem callIn_src (fn : Fn) (args : List Var) (base : Nat) (x : Var) :
    (callIn fn args base x).src = false := by
  unfold callIn resFrame; split <;> rfl

/-- **The cover at the call's start**: each caller slot older than the call
    but `x` is held by the call's inside only in its frozen node's record,
    and covered by it (`covA_callIn`). -/
theorem callStart_covA {P : Prog} {any : Bool} {m m1 : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (hP : ProgOK P) (htl : TypedAt P m (.letcall x f args k))
    (hf : P[f]? = some fn) (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    (hlt : ∀ a ∈ args, a < m.nv) {y : Var} (hyb : y < m.nv) (hyx : y ≠ x)
    -- (AGORA-1528: but for an argument the call writes back, `letcall_bk_bor`)
    (hyk : y ∉ fn.bkArgs args)
    (hio : y ∈ inoutArgs fn.params args → any = true) :
    CovA any (callStart m m1 fn x) y (callStart m m1 fn x) (callIn fn args m.nv x) ∧
      y ∉ (callIn fn args m.nv x).nmx :=
  ⟨covA_callIn (body_src hP hf) _ _ _
    (fun hv => let ⟨T, hT⟩ := letcall_inout_start htl hf hx hb hlt y hv; ⟨T, hT, .inl (hio hv)⟩)
    (Or.inl rfl),
    fun h => (nmx_callIn h).elim (fun h => absurd hyb (Nat.not_lt.mpr h)) fun h => h.elim hyx fun ⟨p, hp, he⟩ =>
      hyk (List.mem_map.mpr ⟨p, hp, he⟩)⟩

/-- **The cover at a closure call's start** (AGORA-1244): A2's `Step.callc`
    runs the callee's inside `callIn` under the environment's binding
    (`rbind base`) in a frozen node that lends nothing (`io = []`). A caller
    slot older than the call but `x` is covered by the inside as by an
    ordinary call's (`covA_callIn`), and named by it nowhere: the frozen
    node keeps every name, the environment's binding is `base`, and
    `callIn` names only `x` and slots from `base + 1`. -/
theorem callcIn_covA {any : Bool} {M m : Mem} {y : Var} {fn : Fn} (hb : fn.body.src = true)
    (held args : List Var) (base : Nat) (x : Var)
    (hio : y ∈ inoutArgs fn.params args → ∃ T, M.st y = some ⟨true, some T⟩ ∧ (any = true ∨ T.ids ≠ []))
    (hk : KOA any (M.st y) (m.st y)) (hyb : y < base) (hyx : y ≠ x) (hyk : y ∉ fn.bkArgs args) :
    CovA any M y m (.frozen held [] (.rbind base (callIn fn args (base + 1) x))) ∧
      y ∉ (Stmt.frozen held [] (.rbind base (callIn fn args (base + 1) x))).nmx := by
  refine ⟨⟨fun h => absurd h List.not_mem_nil, .inr (covA_callIn hb args (base + 1) x hio hk)⟩,
    fun h => ?_⟩
  simp only [Stmt.nmx, List.mem_filter, List.contains_nil, Bool.not_false, and_true,
    List.mem_cons] at h
  rcases h with h | h
  · exact Nat.lt_irrefl _ (h ▸ hyb)
  · rcases nmx_callIn h with h' | h' | ⟨p, hp, he⟩
    · exact Nat.lt_asymm hyb (Nat.lt_of_succ_le h')
    · exact hyx h'
    · exact hyk (List.mem_map.mpr ⟨p, hp, he⟩)

theorem callStart_cov {P : Prog} {m m1 : Mem} {x : Var} {f : Nat} {args : List Var}
    {k : Stmt} {fn : Fn} (hP : ProgOK P) (htl : TypedAt P m (.letcall x f args k))
    (hf : P[f]? = some fn) (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    (hlt : ∀ a ∈ args, a < m.nv) {y : Var} (hyb : y < m.nv) (hyx : y ≠ x) (hyk : y ∉ fn.bkArgs args) :
    Cov (callStart m m1 fn x) y (callStart m m1 fn x) (callIn fn args m.nv x) ∧
      y ∉ (callIn fn args m.nv x).nmx :=
  callStart_covA hP htl hf hx hb hlt hyb hyx hyk (fun _ => rfl)

/-- The result binding owns nothing when the call's inside starts. -/
theorem callStart_x_not_owns {m m1 : Mem} {fn : Fn} {x : Var} (hx : x < m.nv) :
    ¬ Owns (callStart m m1 fn x) x := by
  have hxr : x ≠ m.nv + fn.params.length := fun e =>
    Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (e ▸ hx))
  rintro ⟨w, hw⟩
  simp [callStart, Mem.set, upd_ne _ _ hxr] at hw

/-- An unflagged owning slot kept by `KOA false` remains heapless. -/
theorem heapless_of_koa {S : List Var} {M m' : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S M fr live ownMap) {y : Var} (hy : y ∈ S)
    (hfy : fr.flg y = false) (hk : KOA false (M.st y) (m'.st y))
    {v : Val} (hv : m'.st y = some ⟨true, some v⟩) : v.ids = [] := by
  rcases hk with heq | ⟨T, _, hT, _, hne⟩
  · rcases (ownIff_of (hr.ownIff y hy)).1 v (heq ▸ hv) with ⟨h0, _⟩ | ⟨_, _, _, ht, _⟩
    · exact h0
    · rw [hfy] at ht; cases ht
  · rcases (ownIff_of (hr.ownIff y hy)).1 T hT with ⟨h0, _⟩ | ⟨_, _, _, ht, _⟩
    · exact absurd h0 (by simpa using hne)
    · rw [hfy] at ht; cases ht

/-- **The caller's frame once the call's inside has closed**: if every
    caller slot of `S` but `x` is kept (`KOA`), from the call's start `M` to
    `m'`, and unflagged slots remain heapless, the `sink` hand-overs and then,
    if `x` comes to own a value, `new x` relate the frame to `m'`. -/
theorem frame_of_ko {m m1 m' : Mem} {x : Var} {args : List Var} {fn : Fn}
    (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    {S : List Var} (hargs : ∀ a ∈ args, a ∈ S) (hlt : ∀ y ∈ S, y < m.nv) (hxS : x ∈ S)
    {st : D.JState} {ownMap : Nat → List Nat} (hr : FrameRel S m st.fr st.live ownMap)
    (hflg : ∀ p ∈ fn.params.zip args, p.1.1 = .sink → st.fr.flg p.2 = true)
    (hko : ∀ y ∈ S, y ≠ x → KOA true ((callStart m m1 fn x).st y) (m'.st y))
    (hhl : ∀ y ∈ S, y ≠ x → st.fr.flg y = false → ∀ v, m'.st y = some ⟨true, some v⟩ → v.ids = [])
    (hh : HeapOK m') :
    ∃ st1, runJOps (sinkOps fn.params args) st = some st1 ∧
      ∃ st2, (st2 = st1 ∨ D.stepJC st1 (.new x) = some st2) ∧
        st2.lentB = st.lentB ∧ st2.jr = st.jr ∧
        ∃ ownMap', FrameRel S m' st2.fr st2.live ownMap' := by
  obtain ⟨st1, hrun, hl1, hj1, hr1⟩ := letcall_frame hx hb hargs hlt hr hflg
  refine ⟨st1, hrun, ?_⟩
  have hiff : ∀ y ∈ S, y ≠ x → (Owns (callStart m m1 fn x) y ↔ Owns m' y) := fun y hy hyx =>
    owns_iff_of_koa (hko y hy hyx)
  have hnx := callStart_x_not_owns (m := m) (m1 := m1) (fn := fn) (hlt x hxS)
  have hhl1 : ∀ y ∈ S, y ≠ x → st1.fr.flg y = false → ∀ v, m'.st y = some ⟨true, some v⟩ → v.ids = [] := by
    intro y hy hyx hfy v hv
    have hownM : Owns (callStart m m1 fn x) y := (hiff y hy hyx).mpr ⟨v, hv⟩
    have hny_sink : ∀ p ∈ fn.params.zip args, p.1.1 = .sink → p.2 ≠ y := by
      intro p hp hps he
      subst he
      -- If y were a sink arg, BindParams cleared it to none, contradicting hownM
      obtain ⟨w, hw⟩ := hownM
      have hstM : (callStart m m1 fn x).st p.2 = m1.st p.2 := by
        have hpr : p.2 ≠ m.nv + fn.params.length := fun e =>
          Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (e ▸ hlt p.2 hy))
        simp [callStart, Mem.set, upd_ne _ _ hpr, upd_ne _ _ hyx]
      rw [hstM] at hw
      have hclr : ∀ {m0 m2 : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
          BindParams m0 ps as base i m2 → (∀ y ∈ S, y < base) → p ∈ ps.zip as → p.1.1 = .sink →
          ∀ w, m2.st p.2 ≠ some ⟨true, some w⟩ := by
        intro m0 m2 ps as base i hb0
        induction hb0 with
        | nil => intro _ hp0; cases hp0
        | inp _ _ _ ih =>
          intro hlt0 hp0 hps0 w0 hw0
          rcases List.mem_cons.mp hp0 with rfl | hp0
          · cases hps0
          · exact ih hlt0 hp0 hps0 w0 hw0
        | @sink m0 m2 t ps a as base i v0 _ hb' ih =>
          intro hlt0 hp0 hps0 w0 hw0
          rcases List.mem_cons.mp hp0 with rfl | hp0
          · obtain ⟨w1, hw1⟩ := bindParams_owns hb' (hlt0 a hy) ⟨w0, hw0⟩
            have hne : a ≠ base + i := fun e =>
              Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (e ▸ hlt0 a hy))
            simp [Mem.set, upd_ne _ _ hne] at hw1
          · exact ih hlt0 hp0 hps0 w0 hw0
        | inout _ ih =>
          intro hlt0 hp0 hps0 w0 hw0
          rcases List.mem_cons.mp hp0 with rfl | hp0
          · cases hps0
          · exact ih hlt0 hp0 hps0 w0 hw0
      exact hclr hb hlt hp hps w hw
    have hfy0 : st.fr.flg y = false := by
      have hkeep : ∀ {ps : List (PMode × Ty)} {as : List Var} {s0 s1 : D.JState},
          runJOps (sinkOps ps as) s0 = some s1 →
          (∀ p ∈ ps.zip as, p.1.1 = .sink → p.2 ≠ y) → s1.fr.flg y = s0.fr.flg y := by
        intro ps as
        induction ps generalizing as with
        | nil => intro s0 s1 hr0 _; cases hr0; rfl
        | cons p ps ih =>
          intro s0 s1 hr0 hne
          cases as with
          | nil => simp [sinkOps, runJOps] at hr0; subst hr0; rfl
          | cons a as =>
            cases p with
            | mk pm t =>
              cases pm with
              | sink =>
                simp only [sinkOps, runJOps] at hr0
                cases hs : D.stepJC s0 (.sink a) with
                | none => rw [hs] at hr0; cases hr0
                | some sa =>
                  rw [hs, Option.bind_some] at hr0
                  have hya : y ≠ a := (hne _ List.mem_cons_self rfl).symm
                  cases ho : D.stepJC sa (.off a) with
                  | none => rw [ho] at hr0; cases hr0
                  | some sb =>
                    rw [ho, Option.bind_some] at hr0
                    have h1 := ih hr0 (fun q hq => hne q (List.mem_cons_of_mem _ hq))
                    rw [h1]
                    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s0
                    simp only [D.stepJC] at hs
                    cases hv : val a with
                    | none => simp [hv] at hs
                    | some b =>
                      simp [hv] at hs; obtain ⟨-, rfl⟩ := hs
                      simp only [D.stepJC, Option.some.injEq] at ho; subst ho
                      simp [D.upd, hya]
              | inp | inout _ =>
                exact ih hr0 (fun q hq => hne q (List.mem_cons_of_mem _ hq))
      rw [← hkeep hrun hny_sink]; exact hfy
    exact hhl y hy hyx hfy0 v hv
  by_cases hox : Owns m' x
  · obtain ⟨st2, hnew, hl2, hj2, hr2⟩ := frameRel_new_owner hr1 hxS hnx hox hiff hhl1 hh
    exact ⟨st2, .inr hnew, hl2.trans hl1, hj2.trans hj1, hr2⟩
  · refine ⟨st1, .inl rfl, hl1, hj1, frameRel_reown hr1 (fun y hy => ?_) (fun y hy hfy v hv => ?_) hh⟩
    · by_cases hyx : y = x
      · subst hyx; exact ⟨fun h => absurd h hnx, fun h => absurd h hox⟩
      · exact hiff y hy hyx
    · by_cases hyx : y = x
      · subst hyx; exact absurd ⟨v, hv⟩ hox
      · exact hhl1 y hy hyx hfy v hv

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
    (hflg : ∀ p ∈ fn.params.zip args, p.1.1 = .sink → st.fr.flg p.2 = true)
    (hio_flg : ∀ y ∈ S, st.fr.flg y = false → y ∉ inoutArgs fn.params args)
    (hbk : ∀ y ∈ S, y ∉ fn.bkArgs args)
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
  refine frame_of_ko hx hb hargs hlt hxS hr hflg (fun y hy hyx =>
    callIn_keeps_owned hP hPc (body_src hP hf) ht hcd hsc hi hz hio hs (hlt y hy) hyx (hbk y hy)
      (Nat.le_add_right _ _)) (fun y hy hyx hfy v hv => ?_) hh
  have hk0 : KOA false ((callStart m m1 fn x).st y) (m'.st y) :=
    steps_covA_end (any := false) hP hPc ht hcd hsc hi hz hs
      (fun h => (nmx_callIn h).elim (fun h => absurd (hlt y hy) (Nat.not_lt.mpr h)) fun h => h.elim hyx fun ⟨p, hp, he⟩ =>
        hbk y hy (List.mem_map.mpr ⟨p, hp, he⟩))
      (Nat.lt_of_lt_of_le (hlt y hy) (Nat.le_add_right _ _))
      (covA_callIn (body_src hP hf) _ _ _ (fun hmem => absurd hmem (hio_flg y hy hfy)) (Or.inl rfl))
  have hstM : (callStart m m1 fn x).st y = m.st y := by
    have hyr : y ≠ m.nv + fn.params.length := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (e ▸ hlt y hy))
    simp only [callStart, Mem.set, upd_ne _ _ hyr, upd_ne _ _ hyx]
    exact bindParams_keep hb (hlt y hy) (fun p hp hps he => by
      subst he; have := hflg p hp hps; rw [hfy] at this; cases this)
  rw [hstM] at hk0
  exact heapless_of_koa hr hy hfy hk0 hv

/-! ## The same, with the extractor's registers (`FrameRelR`)

The extractor hands a `sink` argument over through a register
(`tie_reg_sink`), so the caller's simulation runs on `FrameRelR`, the
relation with the register slots wiped. Its parts other than `rel` name
the D state alone, so a call's end, which changes only the store and then
runs `new x` on a variable, keeps them. -/

/-- `frameRel_reown` on `FrameRelR`. -/
theorem frameRelR_reown {S R : List Var} {m m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (h : FrameRelR S R m st ownMap)
    (hown : ∀ x ∈ S, Owns m x ↔ Owns m' x)
    (hhl : ∀ x ∈ S, st.fr.flg x = false → ∀ v, m'.st x = some ⟨true, some v⟩ → v.ids = [])
    (hh : HeapOK m') :
    ∃ ownMap', FrameRelR S R m' st ownMap' := by
  obtain ⟨ownMap', hr'⟩ := frameRel_reown h.rel hown (fun x hx hfx =>
    hhl x hx (by have hxR : x ∉ R := fun hr => h.disj x hr hx; simpa [scrub, hxR] using hfx)) hh
  exact ⟨ownMap', h.disj, h.regFlg, h.regMade, h.lentMade, h.jrIn, h.jrNodup, hr'⟩

/-- `frameRelR_reown`, the ownership kept only where the flag is set
    (`frameRel_reown'`, AGORA-1255). -/
theorem frameRelR_reown' {S R : List Var} {m m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (h : FrameRelR S R m st ownMap)
    (hown : ∀ x ∈ S, st.fr.flg x = true → (Owns m x ↔ Owns m' x))
    (hhl : ∀ x ∈ S, st.fr.flg x = false → ∀ v, m'.st x = some ⟨true, some v⟩ → v.ids = [])
    (hh : HeapOK m') :
    ∃ ownMap', FrameRelR S R m' st ownMap' := by
  have hxR : ∀ x ∈ S, x ∉ R := fun x hx hr => h.disj x hr hx
  obtain ⟨ownMap', hr'⟩ := frameRel_reown' h.rel
    (fun x hx hfx => hown x hx (by simpa [scrub, hxR x hx] using hfx))
    (fun x hx hfx => hhl x hx (by simpa [scrub, hxR x hx] using hfx)) hh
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
    (hhl : ∀ y ∈ S, y ≠ x → st.fr.flg y = false → ∀ v, m'.st y = some ⟨true, some v⟩ → v.ids = [])
    (hh : HeapOK m') :
    ∃ st', D.stepJC st (.new x) = some st' ∧ st'.lentB = st.lentB ∧ st'.jr = st.jr ∧
      ∃ ownMap', FrameRelR S R m' st' ownMap' := by
  have hxR : x ∉ R := fun h => hr.disj x h hxS
  obtain ⟨⟨val, flg, n⟩, live, lentB, jr⟩ := st
  obtain ⟨st2, hnew, -, -, ownMap', hr2⟩ :=
    frameRel_new_owner (st := ⟨scrub R ⟨val, flg, n⟩, live, lentB, jr⟩) hr.rel hxS hnx hx' hiff
      (fun y hy hyx hfy => hhl y hy hyx (by
        have hyR : y ∉ R := fun h => hr.disj y h hy; simpa [scrub, hyR] using hfy)) hh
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
    when every other variable owns what it did and `x` owned nothing at the
    start. -/
theorem frameR_of_ko {S R : List Var} {M m' : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R M st ownMap) {x : Var} (hxS : x ∈ S) (hnx : ¬ Owns M x)
    (hiff : ∀ y ∈ S, y ≠ x → (Owns M y ↔ Owns m' y))
    (hhl : ∀ y ∈ S, y ≠ x → st.fr.flg y = false → ∀ v, m'.st y = some ⟨true, some v⟩ → v.ids = [])
    (hh : HeapOK m') :
    ∃ st2, (st2 = st ∨ D.stepJC st (.new x) = some st2) ∧
      st2.lentB = st.lentB ∧ st2.jr = st.jr ∧ ∃ ownMap', FrameRelR S R m' st2 ownMap' := by
  by_cases hox : Owns m' x
  · obtain ⟨st2, hnew, hl, hj, hr2⟩ := frameRelR_new_owner hr hxS hnx hox hiff hhl hh
    exact ⟨st2, .inr hnew, hl, hj, hr2⟩
  · refine ⟨st, .inl rfl, rfl, rfl, frameRelR_reown hr (fun y hy => ?_) (fun y hy hfy v hv => ?_) hh⟩
    · by_cases hyx : y = x
      · subst hyx; exact ⟨fun h => absurd h hnx, fun h => absurd h hox⟩
      · exact hiff y hy hyx
    · by_cases hyx : y = x
      · subst hyx; exact absurd ⟨v, hv⟩ hox
      · exact hhl y hy hyx hfy v hv

/-! ## The caller inside a call: one invariant for every caller slot

`MidCall own S x M m c`: at the store `m`, the call's inside `c` (started at
`M`) covers every caller slot of `S` but the result binding `x` (`CovA (own y)`),
holds it nowhere outside a record, and the slot is older than `m`'s fresh ones.
The caller's simulation carries it from the call's start (`midCall_start`) over
each step (`midCall_step`) and the sweep after it (`midCall_sweepD`),
and reads the frame off it when `c` is `skip` (`midCall_end`). -/

def MidCall (own : Var → Bool) (S : List Var) (x : Var) (M m : Mem) (c : Stmt) : Prop :=
  ∀ y ∈ S, y ≠ x → (CovA (own y) M y m c ∧ y ∉ c.nmx ∧ y < m.nv) ∨
    -- (AGORA-1528) or a borrow, at the start as now: an argument the call
    -- writes back, which its inside names (`Step.borKeep`)
    (BorSl (M.st y) ∧ BorSl (m.st y) ∧ y ∉ c.spine ∧ y < m.nv)

/-- ... with every slot covered: where the call writes none back. -/
def MidCov (own : Var → Bool) (S : List Var) (x : Var) (M m : Mem) (c : Stmt) : Prop :=
  ∀ y ∈ S, y ≠ x → CovA (own y) M y m c ∧ y ∉ c.nmx ∧ y < m.nv

theorem MidCov.toMid {own : Var → Bool} {S : List Var} {x : Var} {M m : Mem} {c : Stmt} (h : MidCov own S x M m c) :
    MidCall own S x M m c := fun y hy hyx => .inl (h y hy hyx)

/-- One step of the call's inside keeps it. -/
theorem MidCall.step {P : Prog} (hP : ProgOK P) {own : Var → Bool} {S : List Var} {x : Var} {M m m' : Mem} {c c' : Stmt}
    (hmc : MidCall own S x M m c) (hst : Step P m c (.ok m' c')) (hcd : MemCodes P m) (ht : TypedAt P m c)
    (hck : CatchOK m c) (hnv : m.nv ≤ m'.nv) : MidCall own S x M m' c' := by
  intro y hy hyx
  rcases hmc y hy hyx with ⟨hco, hyn, hlt⟩ | ⟨h1, h2, h3, hlt⟩
  · obtain ⟨hc', hy'⟩ := Step.covA hP hst hcd ht hck hyn hlt hco
    exact .inl ⟨hc', hy', Nat.lt_of_lt_of_le hlt hnv⟩
  · obtain ⟨h4, h5⟩ := Step.borKeep hP hst ht h2 h3 hlt
    exact .inr ⟨h1, h4, h5 _ _ rfl, Nat.lt_of_lt_of_le hlt hnv⟩

/-- At the call's end each slot owns what it did: the same value, one it
    still owns, or nothing, a borrow's. -/
theorem MidCall.end_kept {own : Var → Bool} {S : List Var} {x : Var} {M m : Mem}
    (h : MidCall own S x M m .skip) {y : Var} (hy : y ∈ S) (hyx : y ≠ x) :
    KOA (own y) (M.st y) (m.st y) ∨ BorSl (M.st y) ∧ BorSl (m.st y) :=
  (h y hy hyx).imp (·.1) fun h => ⟨h.1, h.2.1⟩

theorem MidCall.end_owns {own : Var → Bool} {S : List Var} {x : Var} {M m : Mem}
    (h : MidCall own S x M m .skip) {y : Var} (hy : y ∈ S) (hyx : y ≠ x) : Owns M y ↔ Owns m y := by
  rcases h.end_kept hy hyx with h | ⟨h1, h2⟩
  · exact owns_iff_of_koa h
  · exact ⟨fun ⟨_, h⟩ => (h1.not_owned h).elim, fun ⟨_, h⟩ => (h2.not_owned h).elim⟩

theorem MidCall.end_isSome {own : Var → Bool} {S : List Var} {x : Var} {M m : Mem}
    (h : MidCall own S x M m .skip) {y : Var} (hy : y ∈ S) (hyx : y ≠ x) :
    (M.st y).isSome ↔ (m.st y).isSome := by
  rcases h.end_kept hy hyx with h | ⟨⟨_, h1⟩, ⟨_, h2⟩⟩
  · rcases h with h | ⟨_, _, h1, h2, _⟩
    · rw [h]
    · rw [h1, h2]; simp
  · rw [h1, h2]; simp

/-- **An argument a typed call writes back is a borrow** (`BackOK`). -/
theorem letcall_bk_bor {P : Prog} {m : Mem} {x : Var} {f : Nat} {args : List Var} {k : Stmt} {fn : Fn}
    (htl : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) :
    ∀ y ∈ fn.bkArgs args, BorSl (m.st y) ∧ y < m.nv := by
  intro y hy
  have h0 : BorSl (m.st y) ∧ y < m.nv := by
    obtain ⟨_, Γ, F, Δ, ht, hi⟩ := htl
    generalize hs : Stmt.letcall x f args k = s0 at ht
    induction ht with
    | letcall _ _ _ h4 =>
      cases hs
      obtain ⟨fn', _, hf', hc, hbk, _⟩ := h4
      rw [hf] at hf'; cases hf'
      obtain ⟨_, _, Ea, _, _, _, _, _, _, hEa, hl, hm, _⟩ := hc.bk hf hbk hy
      obtain ⟨v, hv, _⟩ := hi.bor_val hEa hl (by rw [hm]; rfl) (by rw [hm]; simp)
      exact ⟨⟨_, hv⟩, hi.nvSt _ (by rw [hv]; rfl)⟩
    | letcallk _ _ _ h4 hkc =>
      -- (a call that keeps a view writes none back, `ThruCallOK`)
      cases hs
      exfalso
      obtain ⟨fn', hf', _, _, _, _, _, _, _, hton⟩ := h4
      rw [hf] at hf'; cases hf'
      obtain ⟨fnk, hfk, _, _, _, hjk, _⟩ := hkc
      rw [hf] at hfk; cases hfk
      obtain ⟨p, hp, _⟩ := List.mem_map.mp hy
      have := (hton.1 (List.ne_nil_of_mem (Fn.mem_thruBk.mp hp).1)).2.2.1
      rw [this] at hjk; cases hjk
    | sub hw _ _ ih => exact ih (hi.weaker hw) hs
    | _ => cases hs
  exact h0

/-- ... so its result's binding is none. -/
theorem letcall_bk_ne {P : Prog} {m : Mem} {x : Var} {f : Nat} {args : List Var} {k : Stmt} {fn : Fn}
    (htl : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) (hx : m.st x = none) :
    x ∉ fn.bkArgs args := fun h => by
  obtain ⟨⟨v, hv⟩, _⟩ := letcall_bk_bor htl hf x h; rw [hx] at hv; cases hv

/-- ... still when its inside starts. -/
theorem letcall_bk_start {P : Prog} {m m1 : Mem} {x : Var} {f : Nat} {args : List Var} {k : Stmt} {fn : Fn}
    (htl : TypedAt P m (.letcall x f args k)) (hf : P[f]? = some fn) (hx : m.st x = none)
    (hb : BindParams m fn.params args m.nv 0 m1) :
    ∀ y ∈ fn.bkArgs args, BorSl ((callStart m m1 fn x).st y) := by
  intro y hy
  obtain ⟨h0, hlt⟩ := letcall_bk_bor htl hf y hy
  show BorSl (((m1.set x _).set (m.nv + fn.params.length) _).st y)
  refine borSl_set (borSl_set (BindParams.borSl hb hlt h0) fun e => ?_) fun e => ?_
  · obtain ⟨v, hv⟩ := h0; rw [e, hx] at hv; cases hv
  · exact absurd hlt (Nat.not_lt.mpr (e ▸ Nat.le_add_right _ _))

/-- At the call's start. -/
theorem midCall_start {P : Prog} {own : Var → Bool} {m m1 : Mem} {x : Var} {f : Nat}
    {args : List Var} {k : Stmt} {fn : Fn} (hP : ProgOK P) (htl : TypedAt P m (.letcall x f args k))
    (hf : P[f]? = some fn) (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    {S : List Var} (hlt : ∀ y ∈ S, y < m.nv)
    (hio : ∀ y ∈ S, y ∈ inoutArgs fn.params args → own y = true) :
    MidCall own S x (callStart m m1 fn x) (callStart m m1 fn x) (callIn fn args m.nv x) := by
  intro y hy hyx
  have hnv := Nat.lt_of_lt_of_le (hlt y hy) (Nat.le_add_right m.nv fn.nvars)
  by_cases hyk : y ∈ fn.bkArgs args
  · have h1 := letcall_bk_start htl hf hx hb y hyk
    exact .inr ⟨h1, h1, fun h => absurd (hlt y hy) (Nat.not_lt.mpr (callIn_spine_ge (body_src hP hf) _ _ _ _ h)), hnv⟩
  · obtain ⟨hc, hn⟩ := callStart_covA hP htl hf hx hb (letcall_args_lt htl) (hlt y hy) hyx hyk (hio y hy)
    exact .inl ⟨hc, hn, hnv⟩

theorem midCov_start {P : Prog} {own : Var → Bool} {m m1 : Mem} {x : Var} {f : Nat}
    {args : List Var} {k : Stmt} {fn : Fn} (hP : ProgOK P) (htl : TypedAt P m (.letcall x f args k))
    (hf : P[f]? = some fn) (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    {S : List Var} (hlt : ∀ y ∈ S, y < m.nv) (hbk : ∀ y ∈ S, y ∉ fn.bkArgs args)
    (hio : ∀ y ∈ S, y ∈ inoutArgs fn.params args → own y = true) :
    MidCov own S x (callStart m m1 fn x) (callStart m m1 fn x) (callIn fn args m.nv x) := by
  intro y hy hyx
  obtain ⟨hc, hn⟩ := callStart_covA hP htl hf hx hb (letcall_args_lt htl) (hlt y hy) hyx (hbk y hy) (hio y hy)
  exact ⟨hc, hn, Nat.lt_of_lt_of_le (hlt y hy) (Nat.le_add_right _ _)⟩

/-- **Over a typed step of the caller**, while the inside is a frame. -/
theorem midCall_step {P : Prog} (hP : ProgOK P) (hPc : ProgCodes P) {own : Var → Bool}
    {Γ : Ctx} {F : List Var} {x : Var} {c k : Stmt} {Δ : Ctx}
    (ht : StmtT P ξ Γ F (.scope x (.seq c k)) Δ) {m : Mem}
    (hcd : MemCodes P m) (hsc : (Stmt.scope x (.seq c k)).codesOK P)
    (hi : A2.Inv m Γ F (.scope x (.seq c k))) (hz : HZ m Γ (.scope x (.seq c k)))
    {m' : Mem} {t : Stmt} (hst : Step P m (.scope x (.seq c k)) (.ok m' t)) (hc : c.src = false)
    {S : List Var} {M : Mem} (hmc : MidCall own S x M m c) :
    ∃ c', t = .scope x (.seq c' k) ∧
      ∃ Γ', StmtT P ξ Γ' F t Δ ∧ A2.Inv m' Γ' F t ∧ MemCodes P m' ∧ t.codesOK P ∧ HZ m' Γ' t ∧
        MidCall own S x M m' c' := by
  obtain ⟨c', rfl, hstc⟩ := callStmt_step hst hc
  have hta : TypedAt P m c := (TypedAt.scope ⟨_, Γ, F, Δ, ht, hi.toMInv⟩).seq
  have hmc' := hmc.step hP hstc hcd hta hi.catchOK (preservation_nv hP ht hcd hi hst hz)
  obtain ⟨Γ', ht', hi', _, hz', _⟩ := preservation_frz hP ht hcd hi hst hz
  obtain ⟨hcd', hsc'⟩ := (codes_step hPc hst hcd hcd.blk.1 hsc).1 _ _ rfl
  exact ⟨c', rfl, Γ', ht', hi', hcd', hsc', hz', hmc'⟩

theorem midCov_sweepD {own : Var → Bool} {S : List Var} {x : Var} {M m : Mem} {c : Stmt}
    (h : MidCov own S x M m c) : MidCov own S x M m.sweepD c := fun y hy hyx => by
  obtain ⟨hc, hn, hl⟩ := h y hy hyx
  exact ⟨covA_st (by rw [Mem.sweepD_st]) hc, hn, by simpa using hl⟩

/-- **Over the sweep** after a step: it keeps every slot. -/
theorem midCall_sweepD {own : Var → Bool} {S : List Var} {x : Var} {M m : Mem} {c : Stmt}
    (h : MidCall own S x M m c) : MidCall own S x M m.sweepD c := fun y hy hyx =>
  (h y hy hyx).imp (fun ⟨hc, hn, hl⟩ => ⟨covA_st (by rw [Mem.sweepD_st]) hc, hn, by simpa using hl⟩)
    fun ⟨h1, h2, h3, hl⟩ => ⟨h1, by rw [Mem.sweepD_st]; exact h2, h3, by simpa using hl⟩

/-- An unflagged caller slot in `S` kept by `MidCall` remains heapless at the
    call's end. -/
theorem midCall_end_heapless {own : Var → Bool} {S R : List Var} {M m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R M st ownMap) {x : Var}
    (hmc : MidCall own S x M m' .skip)
    (hownF : ∀ y ∈ S, y ≠ x → Owns M y → st.fr.flg y = false → own y = false) :
    ∀ y ∈ S, y ≠ x → st.fr.flg y = false → ∀ v, m'.st y = some ⟨true, some v⟩ → v.ids = [] := by
  intro y hy hyx hfy v hv
  have hk := (hmc.end_kept hy hyx).resolve_right fun h => h.2.not_owned hv
  have hownM := owns_of_koa hk ⟨v, hv⟩
  have hof := hownF y hy hyx hownM hfy
  rw [hof] at hk
  have hyR : y ∉ R := fun h => hr.disj y h hy
  exact heapless_of_koa hr.rel hy (by simpa [scrub, hyR] using hfy) hk hv

/-- **At the call's end** (the inside is `skip`): the caller's frame, related
    at the call's start, is related after it, through `new x` if `x` comes to
    own a value. -/
theorem midCall_end {own : Var → Bool} {S R : List Var} {M m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R M st ownMap) {x : Var} (hxS : x ∈ S)
    (hnx : ¬ Owns M x) (hmc : MidCall own S x M m' .skip)
    (hownF : ∀ y ∈ S, y ≠ x → Owns M y → st.fr.flg y = false → own y = false)
    (hh : HeapOK m') :
    ∃ st2, (st2 = st ∨ D.stepJC st (.new x) = some st2) ∧
      st2.lentB = st.lentB ∧ st2.jr = st.jr ∧ ∃ ownMap', FrameRelR S R m' st2 ownMap' :=
  frameR_of_ko hr hxS hnx (fun _y hy hyx => hmc.end_owns hy hyx)
    (midCall_end_heapless hr hmc hownF) hh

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

theorem reg_sink_flg {st st' : D.JState} {a r z : Var} (hza : z ≠ a) (hzr : z ≠ r)
    (h : runJOps [.read a, .copy r a, .off a, .sink r, .off r] st = some st') :
    st'.fr.flg z = st.fr.flg z := by
  simp only [runJOps, Option.bind_eq_some_iff] at h
  obtain ⟨s1, h1, s2, h2, s3, h3, s4, h4, s5, h5, he⟩ := h
  cases he
  have f1 : s1.fr.flg z = st.fr.flg z := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
    simp only [D.stepJC] at h1
    cases hv : val a <;> simp [hv] at h1
    · subst h1; rfl
    · obtain ⟨-, rfl⟩ := h1; rfl
  have f2 : s2.fr.flg z = s1.fr.flg z := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s1
    simp only [D.stepJC, Option.some.injEq] at h2; subst h2; simp [D.upd, hzr]
  have f3 : s3.fr.flg z = s2.fr.flg z := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s2
    simp only [D.stepJC, Option.some.injEq] at h3; subst h3; simp [D.upd, hza]
  have f4 : s4.fr.flg z = s3.fr.flg z := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s3
    simp only [D.stepJC] at h4
    cases hv : val r with
    | none => simp [hv] at h4
    | some b => simp [hv] at h4; obtain ⟨-, rfl⟩ := h4; rfl
  have f5 : st'.fr.flg z = s4.fr.flg z := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s4
    simp only [D.stepJC, Option.some.injEq] at h5; subst h5; simp [D.upd, hzr]
  rw [f5, f4, f3, f2, f1]

theorem mem_sinkArgs : ∀ {ps : List (PMode × Ty)} {as : List Var} {p : (PMode × Ty) × Var},
    p ∈ ps.zip as → p.1.1 = .sink → p.2 ∈ sinkArgs ps as
  | [], _, _, hp, _ => by simp at hp
  | _, [], _, hp, _ => by simp at hp
  | (pm, t) :: ps, a :: as, p, hp, hps => by
    simp only [List.zip_cons_cons, List.mem_cons] at hp
    rcases hp with rfl | hp
    · simp only at hps; subst hps; simp [sinkArgs]
    · cases pm <;> simp [sinkArgs, mem_sinkArgs hp hps]

/-- `bindParams_frameR` with registers that matter only where a parameter
    is `sink` (AGORA-1248): a closure call's receiver (`inp`) and captures
    (never `sink`) take a register position each and use none. -/
theorem bindParams_frameR' {S R : List Var} :
    ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
      BindParams m ps as base i m' → ∀ {rs : List Var}, rs.length = as.length →
      (∀ q ∈ ps.zip rs, q.1.1 = .sink → q.2 ∈ R) → (∀ a ∈ sinkArgs ps as, a ∈ S) → (∀ y ∈ S, y < base) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, FrameRelR S R m st ownMap →
      (∀ p ∈ ps.zip as, p.1.1 = .sink → st.fr.flg p.2 = true) →
        ∃ st', runJOps (sinkOpsR ps as rs) st = some st' ∧ FrameRelR S R m' st' ownMap := by
  intro m m' ps as base i hb
  induction hb with
  | nil => intro rs _ _ _ _ st _ hr _; exact ⟨st, by cases rs <;> rfl, hr⟩
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro rs hlen hrR has hlt st ownMap hr hflg
    obtain _ | ⟨r, rs⟩ := rs
    · cases hlen
    have hout : base + i ∉ S := fun h =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (hlt _ h))
    exact ih (Nat.succ.inj hlen) (fun q h => hrR q (List.mem_cons_of_mem _ h))
      (fun a' h => has a' (by simpa [sinkArgs] using h)) hlt (frameRelR_set hr (Or.inl hout))
      (fun p hp => hflg p (List.mem_cons_of_mem _ hp))
  | @sink m m' t ps a as base i v hav hb' ih =>
    intro rs hlen hrR has hlt st ownMap hr hflg
    obtain _ | ⟨r, rs⟩ := rs
    · cases hlen
    have haS : a ∈ S := has a (by simp [sinkArgs])
    have hfa : st.fr.flg a = true := hflg _ List.mem_cons_self rfl
    obtain ⟨st1, -, -, -, -, hrun1, -, hr1⟩ :=
      tie_reg_sink hr haS (hrR (_, r) List.mem_cons_self rfl) hav hfa
    have hout : base + i ∉ S := fun h =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (hlt _ h))
    have hflg1 : ∀ p ∈ ps.zip as, p.1.1 = .sink → st1.fr.flg p.2 = true := by
      intro p hp hps
      have hpS : p.2 ∈ S := has p.2 (by simp [sinkArgs, mem_sinkArgs hp hps])
      have hpr : p.2 ≠ r := fun e => hr.disj r (hrR (_, r) List.mem_cons_self rfl) (e ▸ hpS)
      have hpa : p.2 ≠ a := by
        intro he; subst he
        obtain ⟨w, hw⟩ := bindParams_sink_owns hb' p hp hps (hlt p.2 hpS)
        have hne : p.2 ≠ base + i := fun e =>
          Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hlt p.2 hpS))
        simp [Mem.set, upd_ne _ _ hne] at hw
      rw [reg_sink_flg hpa hpr hrun1]
      exact hflg p (List.mem_cons_of_mem _ hp) hps
    obtain ⟨st', hrun, hr'⟩ := ih (Nat.succ.inj hlen) (fun q h => hrR q (List.mem_cons_of_mem _ h))
      (fun a' h => has a' (by simp [sinkArgs, h])) hlt (frameRelR_set hr1 (Or.inl hout)) hflg1
    refine ⟨st', ?_, hr'⟩
    simp only [sinkOpsR]
    rw [runJOps_append, hrun1]
    exact hrun
  | @inout m m' b t ps a as base i _ ih =>
    intro rs hlen hrR has hlt st ownMap hr hflg
    obtain _ | ⟨r, rs⟩ := rs
    · cases hlen
    exact ih (Nat.succ.inj hlen) (fun q h => hrR q (List.mem_cons_of_mem _ h))
      (fun a' h => has a' (by simpa [sinkArgs] using h)) hlt hr
      (fun p hp => hflg p (List.mem_cons_of_mem _ hp))

/-- **Binding the parameters, with registers**: the hand-overs of the `sink`
    arguments through their registers take a frame related to the caller's
    store to one related to the store with the parameters bound. -/
theorem bindParams_frameR {S R : List Var} :
    ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
      BindParams m ps as base i m' → ∀ {rs : List Var}, rs.length = as.length →
      (∀ r ∈ rs, r ∈ R) → (∀ a ∈ sinkArgs ps as, a ∈ S) → (∀ y ∈ S, y < base) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, FrameRelR S R m st ownMap →
      (∀ p ∈ ps.zip as, p.1.1 = .sink → st.fr.flg p.2 = true) →
        ∃ st', runJOps (sinkOpsR ps as rs) st = some st' ∧ FrameRelR S R m' st' ownMap := by
  intro m m' ps as base i hb rs hlen hrR
  exact bindParams_frameR' hb hlen (fun q hq _ => hrR q.2 (List.of_mem_zip hq).2)

/-- **A call's first step, with registers** (`letcall_frame` on
    `FrameRelR`): the caller's frame after the register hand-overs is related
    to the call's start. -/
theorem letcall_frameR {S R : List Var} {m m1 : Mem} {fn : Fn} {args : List Var} {x : Var}
    (hx : m.st x = none) (hb : BindParams m fn.params args m.nv 0 m1)
    {rs : List Var} (hlen : rs.length = args.length) (hrR : ∀ r ∈ rs, r ∈ R)
    (hargs : ∀ a ∈ sinkArgs fn.params args, a ∈ S) (hlt : ∀ y ∈ S, y < m.nv)
    {st : D.JState} {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap)
    (hflg : ∀ p ∈ fn.params.zip args, p.1.1 = .sink → st.fr.flg p.2 = true) :
    ∃ st', runJOps (sinkOpsR fn.params args rs) st = some st' ∧
      FrameRelR S R (callStart m m1 fn x) st' ownMap := by
  obtain ⟨st', hrun, hr'⟩ := bindParams_frameR hb hlen hrR hargs hlt hr hflg
  refine ⟨st', hrun, ?_⟩
  have h1 := frameRelR_set hr' (x := x) (sl := ⟨fn.resOwn, none⟩) (by
    by_cases hxS : x ∈ S
    · refine Or.inr ⟨fun ho => ?_, fun v h => by injection h with _ h2; cases h2⟩
      obtain ⟨w, hw⟩ := bindParams_owns hb (hlt x hxS) ho; rw [hx] at hw; cases hw
    · exact Or.inl hxS)
  have hout : m.nv + fn.params.length ∉ S := fun h =>
    Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (hlt _ h))
  exact frameRelR_nv (frameRelR_set h1 (Or.inl hout)) _

/-! ## A closure call's start (AGORA-1244)

A2's `Step.callc` starts a call through a package as `letcall` starts one,
with two differences in the store: the package's environment is bound
first, at `m.nv`, as a view that owns nothing (`envMem`), and the
parameters are bound from `m.nv + 1`, the environment's binding first
among the arguments (`m.nv :: zs ++ captures`). The caller's frame
relation survives both: the environment's slot is above every caller
slot and owns nothing, and the binding is `BindParams` as for any call. -/

/-- Binding a package's environment for a call (`envMem`) keeps the
    caller's frame relation: the slot it takes, `m.nv`, is above every
    caller slot, and it owns nothing. -/
theorem envMem_frameR {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelR S R m st ownMap) (hlt : ∀ y ∈ S, y < m.nv) (env : Val) :
    FrameRelR S R (envMem m env) st ownMap := by
  have h1 := frameRelR_set h (x := m.nv) (sl := ⟨false, some (lendOf env)⟩)
    (Or.inl (fun hS => Nat.lt_irrefl _ (hlt _ hS)))
  exact frameRelR_nv h1 _

/-- `callc_frameR` with registers only at the `sink` positions. -/
theorem callc_frameR' {S R : List Var} {m m1 : Mem} {fn : Fn} {env : Val} {args : List Var}
    {x : Var} (hx : m.st x = none) (hxv : x ≠ m.nv)
    (hb : BindParams (envMem m env) fn.params (m.nv :: args) (m.nv + 1) 0 m1)
    {rs : List Var} (hlen : rs.length = (m.nv :: args).length)
    (hrR : ∀ q ∈ fn.params.zip rs, q.1.1 = .sink → q.2 ∈ R)
    (hargs : ∀ a ∈ sinkArgs fn.params (m.nv :: args), a ∈ S) (hlt : ∀ y ∈ S, y < m.nv)
    {st : D.JState} {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap)
    (hflg : ∀ p ∈ fn.params.zip (m.nv :: args), p.1.1 = .sink → st.fr.flg p.2 = true) :
    ∃ st', runJOps (sinkOpsR fn.params (m.nv :: args) rs) st = some st' ∧
      FrameRelR S R { (m1.set x ⟨fn.resOwn, none⟩).set (m.nv + 1 + fn.params.length)
          ⟨fn.resOwn, none⟩ with nv := m.nv + 1 + fn.nvars } st' ownMap := by
  have hlt1 : ∀ y ∈ S, y < m.nv + 1 := fun y hy => Nat.lt_succ_of_lt (hlt y hy)
  obtain ⟨st', hrun, hr'⟩ :=
    bindParams_frameR' hb hlen hrR hargs hlt1 (envMem_frameR hr hlt env) hflg
  refine ⟨st', hrun, ?_⟩
  -- (`x` is the caller's binding, not the environment's: `hxv`)
  have hxe : (envMem m env).st x = none := by simp [envMem, Mem.set, hxv, hx]
  have h1 := frameRelR_set hr' (x := x) (sl := ⟨fn.resOwn, none⟩) (by
    by_cases hxS : x ∈ S
    · refine Or.inr ⟨fun ho => ?_, fun v h => by injection h with _ h2; cases h2⟩
      obtain ⟨w, hw⟩ := bindParams_owns hb (hlt1 x hxS) ho
      rw [hxe] at hw; cases hw
    · exact Or.inl hxS)
  have hout : m.nv + 1 + fn.params.length ∉ S := fun h =>
    Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (hlt1 _ h))
  exact frameRelR_nv (frameRelR_set h1 (Or.inl hout)) _

/-- **A closure call's start** (`Step.callc`), as `letcall_frameR` for an
    ordinary call: the `sink` hand-overs through the registers `rs` run, and
    the frame relation holds for the store the call starts in — the
    environment bound at `m.nv`, the parameters from `m.nv + 1`, the result
    binding `x` and the callee's own result slot set. -/
theorem callc_frameR {S R : List Var} {m m1 : Mem} {fn : Fn} {env : Val} {args : List Var}
    {x : Var} (hx : m.st x = none) (hxv : x ≠ m.nv)
    (hb : BindParams (envMem m env) fn.params (m.nv :: args) (m.nv + 1) 0 m1)
    {rs : List Var} (hlen : rs.length = (m.nv :: args).length) (hrR : ∀ r ∈ rs, r ∈ R)
    (hargs : ∀ a ∈ sinkArgs fn.params (m.nv :: args), a ∈ S) (hlt : ∀ y ∈ S, y < m.nv)
    {st : D.JState} {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap)
    (hflg : ∀ p ∈ fn.params.zip (m.nv :: args), p.1.1 = .sink → st.fr.flg p.2 = true) :
    ∃ st', runJOps (sinkOpsR fn.params (m.nv :: args) rs) st = some st' ∧
      FrameRelR S R { (m1.set x ⟨fn.resOwn, none⟩).set (m.nv + 1 + fn.params.length)
          ⟨fn.resOwn, none⟩ with nv := m.nv + 1 + fn.nvars } st' ownMap :=
  callc_frameR' hx hxv hb hlen (fun q hq _ => hrR q.2 (List.of_mem_zip hq).2) hargs hlt hr hflg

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
theorem midCall_stepC {P : Prog} (hP : ProgOK P) {own : Var → Bool} {x : Var} {c k : Stmt}
    (C : ECtx) {m : Mem}
    (hcd : MemCodes P m) (ht : TypedAt P m (C.plug (.scope x (.seq c k))))
    (hck : CatchOK m (C.plug (.scope x (.seq c k))))
    {m' : Mem} {t : Stmt} (hst : Step P m (C.plug (.scope x (.seq c k))) (.ok m' t))
    (hc : c.src = false) (hnv : m.nv ≤ m'.nv) {S : List Var} {M : Mem}
    (hmc : MidCall own S x M m c) :
    ∃ c', t = C.plug (.scope x (.seq c' k)) ∧ MidCall own S x M m' c' := by
  obtain ⟨c', rfl, hstc⟩ := ctx_call_step hc C hst
  have hta : TypedAt P m c := ((ECtx.typedAt C ht).scope).seq
  have hckc : CatchOK m c := ECtx.catchOK (s := .scope x (.seq c k)) C hck
  exact ⟨c', rfl, hmc.step hP hstc hcd hta hckc hnv⟩


/-- **The call's end, with a static result op**: when `x` owns a value after
    the call exactly when the callee hands an owned result back
    (`hres`, AGORA-1124's `call_res_owns`), the frame after it runs
    `resOps fn.resOwn x`, decided by the callee's signature. (The
    extractor may emit that `new` later, on a virtual slot, for a result
    it holds in a register; relating the two is step 2c-iv's.) -/
theorem midCall_end_res {own : Var → Bool} {S R : List Var} {M m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R M st ownMap) {x : Var} (hxS : x ∈ S)
    (hnx : ¬ Owns M x) (hmc : MidCall own S x M m' .skip)
    (hownF : ∀ y ∈ S, y ≠ x → Owns M y → st.fr.flg y = false → own y = false)
    (hh : HeapOK m') {resOwn : Bool}
    (hres : Owns m' x ↔ resOwn = true) :
    ∃ st2, runJOps (resOps resOwn x) st = some st2 ∧
      st2.lentB = st.lentB ∧ st2.jr = st.jr ∧ ∃ ownMap', FrameRelR S R m' st2 ownMap' := by
  have hiff : ∀ y ∈ S, y ≠ x → (Owns M y ↔ Owns m' y) := fun y hy hyx =>
    hmc.end_owns hy hyx
  have hhl := midCall_end_heapless hr hmc hownF
  cases ho : resOwn
  · have hox : ¬ Owns m' x := fun h => by rw [ho] at hres; exact absurd (hres.mp h) (by simp)
    refine ⟨st, rfl, rfl, rfl, frameRelR_reown hr (fun y hy => ?_) (fun y hy hfy v hv => ?_) hh⟩
    · by_cases hyx : y = x
      · subst hyx; exact ⟨fun h => absurd h hnx, fun h => absurd h hox⟩
      · exact hiff y hy hyx
    · by_cases hyx : y = x
      · subst hyx; exact absurd ⟨v, hv⟩ hox
      · exact hhl y hy hyx hfy v hv
  · have hox : Owns m' x := hres.mpr ho
    obtain ⟨st2, hnew, hl, hj, hr2⟩ := frameRelR_new_owner hr hxS hnx hox hiff hhl hh
    refine ⟨st2, ?_, hl, hj, hr2⟩
    simp only [resOps, ite_true, runJOps, hnew, Option.bind_some]

/-- **A call's end whose owned result its binding takes unflagged**
    (AGORA-1255): no operation for the binding, its flag stays off, and the
    value it owns has no block (`hxhl`, a heapless result:
    `mid_end_ids_nil`), so the frame relates as it did, every other slot
    kept (`frameRelR_reown'`). -/
theorem midCall_end_unflagged {own : Var → Bool} {S R : List Var} {M m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R M st ownMap) {x : Var} (hxS : x ∈ S)
    (hnx : ¬ Owns M x) (hmc : MidCall own S x M m' .skip)
    (hownF : ∀ y ∈ S, y ≠ x → Owns M y → st.fr.flg y = false → own y = false)
    (hh : HeapOK m') (hxhl : ∀ v, m'.st x = some ⟨true, some v⟩ → v.ids = []) :
    ∃ ownMap', FrameRelR S R m' st ownMap' := by
  have hiff : ∀ y ∈ S, y ≠ x → (Owns M y ↔ Owns m' y) := fun y hy hyx =>
    hmc.end_owns hy hyx
  have hhl := midCall_end_heapless hr hmc hownF
  have hfx : st.fr.flg x = false := by
    have hxR : x ∉ R := fun h => hr.disj x h hxS
    have h0 := (ownIff_of (hr.rel.ownIff x hxS)).2 hnx
    simpa [scrub, hxR] using h0
  refine frameRelR_reown' hr (fun y hy hfy => ?_) (fun y hy hfy v hv => ?_) hh
  · by_cases hyx : y = x
    · subst hyx; rw [hfx] at hfy; cases hfy
    · exact hiff y hy hyx
  · by_cases hyx : y = x
    · subst hyx; exact hxhl v hv
    · exact hhl y hy hyx hfy v hv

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

/-! ### AGORA-1246: a closure call's hand-overs are its interface's -/

/-- No `sink` parameter: nothing is handed over. -/
theorem loadsR_noSink : ∀ {ps : List (PMode × Ty)} {as rs : List Var},
    (∀ p ∈ ps, p.1 ≠ .sink) → loadsR ps as rs = []
  | [], _, _, _ => by simp [loadsR]
  | _ :: _, [], _, _ => by simp [loadsR]
  | _ :: _, _ :: _, [], _ => by simp [loadsR]
  | (md, t) :: ps, a :: as, r :: rs, h => by
    have hmd : md ≠ .sink := h (md, t) List.mem_cons_self
    have ih := loadsR_noSink (as := as) (rs := rs) fun p hp => h p (List.mem_cons_of_mem _ hp)
    cases md with
    | sink => exact absurd rfl hmd
    | inp => simpa [loadsR] using ih
    | inout b => simpa [loadsR] using ih

theorem sinksR_noSink : ∀ {ps : List (PMode × Ty)} {as rs : List Var},
    (∀ p ∈ ps, p.1 ≠ .sink) → sinksR ps as rs = []
  | [], _, _, _ => by simp [sinksR]
  | _ :: _, [], _, _ => by simp [sinksR]
  | _ :: _, _ :: _, [], _ => by simp [sinksR]
  | (md, t) :: ps, a :: as, r :: rs, h => by
    have hmd : md ≠ .sink := h (md, t) List.mem_cons_self
    have ih := sinksR_noSink (as := as) (rs := rs) fun p hp => h p (List.mem_cons_of_mem _ hp)
    cases md with
    | sink => exact absurd rfl hmd
    | inp => simpa [sinksR] using ih
    | inout b => simpa [sinksR] using ih

theorem sinkArgs_noSink : ∀ {ps : List (PMode × Ty)} {as : List Var},
    (∀ p ∈ ps, p.1 ≠ .sink) → sinkArgs ps as = []
  | [], _, _ => by simp [sinkArgs]
  | _ :: _, [], _ => by simp [sinkArgs]
  | (md, t) :: ps, a :: as, h => by
    have hmd : md ≠ .sink := h (md, t) List.mem_cons_self
    have ih := sinkArgs_noSink (as := as) fun p hp => h p (List.mem_cons_of_mem _ hp)
    cases md with
    | sink => exact absurd rfl hmd
    | inp => simpa [sinkArgs] using ih
    | inout b => simpa [sinkArgs] using ih

theorem loadsR_append : ∀ {ps1 : List (PMode × Ty)} {as1 rs1 : List Var} (ps2 : List (PMode × Ty))
    (as2 rs2 : List Var), as1.length = ps1.length → rs1.length = ps1.length →
    loadsR (ps1 ++ ps2) (as1 ++ as2) (rs1 ++ rs2) = loadsR ps1 as1 rs1 ++ loadsR ps2 as2 rs2
  | [], [], [], _, _, _, _, _ => rfl
  | [], _ :: _, _, _, _, _, h, _ => by simp at h
  | [], [], _ :: _, _, _, _, _, h => by simp at h
  | _ :: _, [], _, _, _, _, h, _ => by simp at h
  | _ :: _, _ :: _, [], _, _, _, _, h => by simp at h
  | (md, t) :: ps1, a :: as1, r :: rs1, ps2, as2, rs2, h1, h2 => by
    have ih := loadsR_append (ps1 := ps1) (as1 := as1) (rs1 := rs1) ps2 as2 rs2
      (by simpa using h1) (by simpa using h2)
    cases md <;> simp [loadsR, ih]

theorem sinksR_append : ∀ {ps1 : List (PMode × Ty)} {as1 rs1 : List Var} (ps2 : List (PMode × Ty))
    (as2 rs2 : List Var), as1.length = ps1.length → rs1.length = ps1.length →
    sinksR (ps1 ++ ps2) (as1 ++ as2) (rs1 ++ rs2) = sinksR ps1 as1 rs1 ++ sinksR ps2 as2 rs2
  | [], [], [], _, _, _, _, _ => rfl
  | [], _ :: _, _, _, _, _, h, _ => by simp at h
  | [], [], _ :: _, _, _, _, _, h => by simp at h
  | _ :: _, [], _, _, _, _, h, _ => by simp at h
  | _ :: _, _ :: _, [], _, _, _, _, h => by simp at h
  | (md, t) :: ps1, a :: as1, r :: rs1, ps2, as2, rs2, h1, h2 => by
    have ih := sinksR_append (ps1 := ps1) (as1 := as1) (rs1 := rs1) ps2 as2 rs2
      (by simpa using h1) (by simpa using h2)
    cases md <;> simp [sinksR, ih]

theorem sinkArgs_append : ∀ {ps1 : List (PMode × Ty)} {as1 : List Var} (ps2 : List (PMode × Ty))
    (as2 : List Var), as1.length = ps1.length →
    sinkArgs (ps1 ++ ps2) (as1 ++ as2) = sinkArgs ps1 as1 ++ sinkArgs ps2 as2
  | [], [], _, _, _ => rfl
  | [], _ :: _, _, _, h => by simp at h
  | _ :: _, [], _, _, h => by simp at h
  | (md, t) :: ps1, a :: as1, ps2, as2, h1 => by
    have ih := sinkArgs_append (ps1 := ps1) (as1 := as1) ps2 as2 (by simpa using h1)
    cases md <;> simp [sinkArgs, ih]

theorem sinkOpsR_noSink : ∀ {ps : List (PMode × Ty)} {as rs : List Var},
    (∀ p ∈ ps, p.1 ≠ .sink) → sinkOpsR ps as rs = []
  | [], _, _, _ => by simp [sinkOpsR]
  | _ :: _, [], _, _ => by simp [sinkOpsR]
  | _ :: _, _ :: _, [], _ => by simp [sinkOpsR]
  | (md, t) :: ps, a :: as, r :: rs, h => by
    have hmd : md ≠ .sink := h (md, t) List.mem_cons_self
    have ih := sinkOpsR_noSink (as := as) (rs := rs) fun p hp => h p (List.mem_cons_of_mem _ hp)
    cases md with
    | sink => exact absurd rfl hmd
    | inp => simpa [sinkOpsR] using ih
    | inout b => simpa [sinkOpsR] using ih

theorem sinkOpsR_append : ∀ {ps1 : List (PMode × Ty)} {as1 rs1 : List Var} (ps2 : List (PMode × Ty))
    (as2 rs2 : List Var), as1.length = ps1.length → rs1.length = ps1.length →
    sinkOpsR (ps1 ++ ps2) (as1 ++ as2) (rs1 ++ rs2) = sinkOpsR ps1 as1 rs1 ++ sinkOpsR ps2 as2 rs2
  | [], [], [], _, _, _, _, _ => rfl
  | [], _ :: _, _, _, _, _, h, _ => by simp at h
  | [], [], _ :: _, _, _, _, _, h => by simp at h
  | _ :: _, [], _, _, _, _, h, _ => by simp at h
  | _ :: _, _ :: _, [], _, _, _, _, h => by simp at h
  | (md, t) :: ps1, a :: as1, r :: rs1, ps2, as2, rs2, h1, h2 => by
    have ih := sinkOpsR_append (ps1 := ps1) (as1 := as1) (rs1 := rs1) ps2 as2 rs2
      (by simpa using h1) (by simpa using h2)
    cases md <;> simp [sinkOpsR, ih]

/-- A package's captures are `in` or `inout`, never `sink` (`PkgsOK`, which
    the store keeps of every value in it, `MInv.pkgs`). -/
theorem pkgsOK_noSink {fs : List Nat} {te : Ty} {ms : List Nat} {e : Val} {cs : List (Var × PMode × Ty)}
    (h : PkgsOK (.pkg fs te ms e cs)) : ∀ c ∈ cs.map (·.2), c.1 ≠ .sink := by
  intro c hc
  obtain ⟨ci, hci, rfl⟩ := List.mem_map.mp hc
  rcases (h fs te ms e cs (.refl _)).2.1 ci hci with h1 | ⟨b, h1, -⟩ <;> rw [h1] <;> simp

/-- **A closure call hands over what its interface does.** The code's
    parameters are the receiver's (`inp`), the interface's after it, then the
    captures' (`Implements`), and no capture is `sink` (`PkgsOK`): the
    loads, sinks, moved arguments and register hand-overs over the code's argument list
    `n :: zs ++ caps` are the interface's over `zs`. -/
theorem callc_hand {te : Ty} {ps : List (PMode × Ty)} {cs : List (PMode × Ty)} {n r : Var}
    {zs rs ys rcs : List Var} (hz : zs.length = ps.length) (hr : rs.length = ps.length)
    (hcs : ∀ c ∈ cs, c.1 ≠ .sink) :
    loadsR ((.inp, te) :: (ps ++ cs)) (n :: (zs ++ ys)) (r :: (rs ++ rcs)) = loadsR ps zs rs ∧
    sinksR ((.inp, te) :: (ps ++ cs)) (n :: (zs ++ ys)) (r :: (rs ++ rcs)) = sinksR ps zs rs ∧
    sinkArgs ((.inp, te) :: (ps ++ cs)) (n :: (zs ++ ys)) = sinkArgs ps zs ∧
    sinkOpsR ((.inp, te) :: (ps ++ cs)) (n :: (zs ++ ys)) (r :: (rs ++ rcs)) = sinkOpsR ps zs rs := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · simp only [loadsR]; rw [loadsR_append cs ys rcs hz hr, loadsR_noSink hcs, List.append_nil]
  · simp only [sinksR]; rw [sinksR_append cs ys rcs hz hr, sinksR_noSink hcs, List.append_nil]
  · simp only [sinkArgs]; rw [sinkArgs_append cs ys hz, sinkArgs_noSink hcs, List.append_nil]
  · simp only [sinkOpsR]; rw [sinkOpsR_append cs ys rcs hz hr, sinkOpsR_noSink hcs, List.append_nil]

end D.Tie

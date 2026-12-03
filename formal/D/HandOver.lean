module

public import D.CallWhole

@[expose] public section

/-!
# A call's `sink` loads ahead of its sinks (AGORA-1100, step 2c-iv)

`sinkOpsR` (D/CallWhole.lean) hands each `sink` argument `a` over through
its register `r` in one go: `read a; copy r a; off a; sink r; off r`.
`loadsR` puts each argument's load (`read a; copy r a; off a`) ahead of the
call, as the IR loads it, and `sinksR` every sink (`sink r; off r`) at the
call.

A sink on `r` then a load on other slots may swap in one direction only: if
the sink then the load succeeds, so does the load then the sink, with the
same result. The load writes no slot the sink reads, the sink only removes a
block from the live list, and a `read` that passes on a smaller live list
passes on the larger one (`swap_step`). The other direction fails when two
slots hold the same block. So a run of `sinkOpsR` that succeeds is also a run
of `loadsR ++ sinksR` with the same result (`sinkOpsR_split`), when the
registers are distinct and none of them is an argument, as the extractor's
registers and the caller's slots are (`FrameRelR.disj`).

This is not yet the graph nurl-cert emits: there a call's sinks come back to
back and its registers are cleared later. Matching it is step 2c-iv
(AGORA-1130).
-/

namespace D.Tie

open A2 A3

/-- The loads of the `sink` arguments, ahead of the call. -/
def loadsR : List (PMode × Ty) → List Var → List Var → List D.JOp
  | (.sink, _) :: ps, a :: as, r :: rs => [.read a, .copy r a, .off a] ++ loadsR ps as rs
  | _ :: ps, _ :: as, _ :: rs => loadsR ps as rs
  | _, _, _ => []

/-- The sinks of the `sink` arguments' registers, at the call. -/
def sinksR : List (PMode × Ty) → List Var → List Var → List D.JOp
  | (.sink, _) :: ps, _ :: as, r :: rs => [.sink r, .off r] ++ sinksR ps as rs
  | _ :: ps, _ :: as, _ :: rs => sinksR ps as rs
  | _, _, _ => []

theorem runJOps_append_some {A B : List D.JOp} {st st' : D.JState} :
    runJOps (A ++ B) st = some st' ↔ ∃ s, runJOps A st = some s ∧ runJOps B s = some st' := by
  rw [runJOps_append, Option.bind_eq_some_iff]

theorem runJOps_cons_some {o : D.JOp} {os : List D.JOp} {st st' : D.JState} :
    runJOps (o :: os) st = some st' ↔ ∃ s, D.stepJC st o = some s ∧ runJOps os s = some st' := by
  simp [runJOps, Option.bind_eq_some_iff]

theorem runJOps_two {o1 o2 : D.JOp} {st st'' : D.JState} :
    runJOps [o1, o2] st = some st'' ↔ ∃ s, D.stepJC st o1 = some s ∧ D.stepJC s o2 = some st'' := by
  simp [runJOps, Option.bind_eq_some_iff]

theorem stepJC_sink {st s : D.JState} {r : D.Slot} :
    D.stepJC st (.sink r) = some s ↔
      ∃ b, st.fr.val r = some b ∧ b ∈ st.live ∧ s = ⟨st.fr, st.live.erase b, st.lentB, st.jr⟩ := by
  simp only [D.stepJC]
  cases hv : st.fr.val r with
  | none => simp
  | some b => by_cases hb : b ∈ st.live <;> simp [hb, eq_comm]

theorem stepJC_read {st s : D.JState} {a : D.Slot} :
    D.stepJC st (.read a) = some s ↔
      s = st ∧ ∀ b, st.fr.val a = some b → (b ∈ st.live ∨ b ∈ st.lentB) := by
  simp only [D.stepJC]
  cases hv : st.fr.val a with
  | none => simp [eq_comm]
  | some b =>
    by_cases hb : b ∈ st.live ∨ b ∈ st.lentB
    · have : (decide (b ∈ st.live) || decide (b ∈ st.lentB)) = true := by simpa using hb
      simp only [this, ite_true, Option.some.injEq]
      exact ⟨fun h => ⟨h.symm, fun b' hb' => by cases hb'; exact hb⟩, fun h => h.1.symm⟩
    · have : (decide (b ∈ st.live) || decide (b ∈ st.lentB)) = false := by simpa using hb
      simp only [this, Bool.false_eq_true, ite_false, reduceCtorEq, false_iff, not_and]
      exact fun _ h => hb (h b rfl)

/-- A sink-side operation on `r`. -/
def SinkOn (r : D.Slot) (o : D.JOp) : Prop := o = .sink r ∨ o = .off r

/-- A load-side operation on slots other than `r`. -/
def LoadOff (r : D.Slot) (o : D.JOp) : Prop :=
  (∃ a, o = .read a ∧ r ≠ a) ∨ (∃ d a, o = .copy d a ∧ r ≠ d ∧ r ≠ a) ∨ (∃ a, o = .off a ∧ r ≠ a)

/-- **One swap**: a sink-side operation on `r` then a load-side one on
    other slots succeed in the other order too, with the same result. -/
theorem swap_step {r : D.Slot} {o1 o2 : D.JOp} (h1 : SinkOn r o1) (h2 : LoadOff r o2)
    {st st'' : D.JState} (h : runJOps [o1, o2] st = some st'') :
    runJOps [o2, o1] st = some st'' := by
  rw [runJOps_two] at h ⊢
  obtain ⟨s, hs1, hs2⟩ := h
  rcases h1 with rfl | rfl <;>
    rcases h2 with ⟨a, rfl, hra⟩ | ⟨d, a, rfl, hrd, hra⟩ | ⟨a, rfl, hra⟩
  · obtain ⟨b, hv, hb, rfl⟩ := stepJC_sink.mp hs1
    obtain ⟨rfl, hok⟩ := stepJC_read.mp hs2
    exact ⟨st, stepJC_read.mpr ⟨rfl, fun b' hb' => (hok b' hb').imp_left List.mem_of_mem_erase⟩,
      stepJC_sink.mpr ⟨b, hv, hb, rfl⟩⟩
  · obtain ⟨b, hv, hb, rfl⟩ := stepJC_sink.mp hs1
    simp only [D.stepJC, Option.some.injEq] at hs2; subst hs2
    exact ⟨_, rfl, stepJC_sink.mpr ⟨b, by simp [D.upd, hrd, hv], hb, rfl⟩⟩
  · obtain ⟨b, hv, hb, rfl⟩ := stepJC_sink.mp hs1
    simp only [D.stepJC, Option.some.injEq] at hs2; subst hs2
    exact ⟨_, rfl, stepJC_sink.mpr ⟨b, hv, hb, rfl⟩⟩
  · simp only [D.stepJC, Option.some.injEq] at hs1; subst hs1
    obtain ⟨rfl, hok⟩ := stepJC_read.mp hs2
    exact ⟨st, stepJC_read.mpr ⟨rfl, hok⟩, rfl⟩
  · simp only [D.stepJC, Option.some.injEq] at hs1 hs2; subst hs1 hs2
    refine ⟨_, rfl, ?_⟩
    simp only [D.stepJC, Option.some.injEq, D.JState.mk.injEq, D.Fr.mk.injEq, true_and, and_true]
    funext t; simp only [D.upd]
    by_cases htd : t = d <;> by_cases htr : t = r <;> simp_all [Ne.symm hra]
  · simp only [D.stepJC, Option.some.injEq] at hs1 hs2; subst hs1 hs2
    refine ⟨_, rfl, ?_⟩
    simp only [D.stepJC, Option.some.injEq, D.JState.mk.injEq, D.Fr.mk.injEq, true_and, and_true]
    funext t; simp only [D.upd]
    by_cases hta : t = a <;> by_cases htr : t = r <;> simp_all

/-- One sink-side operation moves past a whole run of load-side ones. -/
theorem swap_one {r : D.Slot} {o : D.JOp} (ho : SinkOn r o) :
    ∀ {L : List D.JOp}, (∀ l ∈ L, LoadOff r l) → ∀ {rest : List D.JOp} {st st' : D.JState},
      runJOps (o :: (L ++ rest)) st = some st' → runJOps (L ++ o :: rest) st = some st'
  | [], _, _, _, _, h => h
  | l :: L, hL, rest, st, st', h => by
    obtain ⟨s1', h1, h'⟩ := runJOps_cons_some.mp h
    obtain ⟨s2, h2, hrest⟩ := runJOps_cons_some.mp h'
    have hsw := swap_step ho (hL l List.mem_cons_self)
      (runJOps_two.mpr ⟨s1', h1, h2⟩) (st'' := s2)
    obtain ⟨s1, hl, ho1⟩ := runJOps_two.mp hsw
    have ih := swap_one ho (L := L) (fun l' h'' => hL l' (List.mem_cons_of_mem _ h''))
      (runJOps_cons_some.mpr ⟨s2, ho1, hrest⟩)
    exact runJOps_cons_some.mpr ⟨s1, hl, ih⟩

/-- A whole run of sink-side operations, each on a register no load touches,
    moves past a run of load-side operations. -/
theorem swap_many :
    ∀ {X : List D.JOp} {L : List D.JOp}, (∀ x ∈ X, ∃ r, SinkOn r x ∧ ∀ l ∈ L, LoadOff r l) →
      ∀ {rest : List D.JOp} {st st' : D.JState},
        runJOps (X ++ (L ++ rest)) st = some st' → runJOps (L ++ (X ++ rest)) st = some st'
  | [], _, _, _, _, _, h => h
  | x :: X, L, hX, rest, st, st', h => by
    obtain ⟨r, hx, hL⟩ := hX x List.mem_cons_self
    obtain ⟨s1, hs, h'⟩ := runJOps_cons_some.mp h
    have h'' := swap_many (X := X) (L := L) (fun y hy => hX y (List.mem_cons_of_mem _ hy)) h'
    exact swap_one hx hL (runJOps_cons_some.mpr ⟨s1, hs, h''⟩)

theorem loadsR_slots : ∀ {ps : List (PMode × Ty)} {as rs : List Var} {l : D.JOp},
    l ∈ loadsR ps as rs → ∃ a r, a ∈ as ∧ r ∈ rs ∧ (l = .read a ∨ l = .copy r a ∨ l = .off a)
  | (.sink, _) :: ps, a :: as, r :: rs, l, h => by
    simp only [loadsR, List.cons_append, List.mem_cons, List.nil_append] at h
    rcases h with rfl | rfl | rfl | h
    · exact ⟨a, r, List.mem_cons_self, List.mem_cons_self, .inl rfl⟩
    · exact ⟨a, r, List.mem_cons_self, List.mem_cons_self, .inr (.inl rfl)⟩
    · exact ⟨a, r, List.mem_cons_self, List.mem_cons_self, .inr (.inr rfl)⟩
    · obtain ⟨a', r', ha, hr, ho⟩ := loadsR_slots h
      exact ⟨a', r', List.mem_cons_of_mem _ ha, List.mem_cons_of_mem _ hr, ho⟩
  | (.inp, _) :: ps, _ :: as, _ :: rs, l, h
  | (.inout _, _) :: ps, _ :: as, _ :: rs, l, h => by
    simp only [loadsR] at h
    obtain ⟨a', r', ha, hr, ho⟩ := loadsR_slots h
    exact ⟨a', r', List.mem_cons_of_mem _ ha, List.mem_cons_of_mem _ hr, ho⟩
  | [], _, _, _, h | _ :: _, [], _, _, h | _ :: _, _ :: _, [], _, h => by simp [loadsR] at h

theorem sinksR_slots : ∀ {ps : List (PMode × Ty)} {as rs : List Var} {x : D.JOp},
    x ∈ sinksR ps as rs → ∃ r ∈ rs, SinkOn r x
  | (.sink, _) :: ps, a :: as, r :: rs, x, h => by
    simp only [sinksR, List.cons_append, List.mem_cons, List.nil_append] at h
    rcases h with rfl | rfl | h
    · exact ⟨r, List.mem_cons_self, .inl rfl⟩
    · exact ⟨r, List.mem_cons_self, .inr rfl⟩
    · obtain ⟨r', hr, ho⟩ := sinksR_slots h
      exact ⟨r', List.mem_cons_of_mem _ hr, ho⟩
  | (.inp, _) :: ps, _ :: as, _ :: rs, x, h
  | (.inout _, _) :: ps, _ :: as, _ :: rs, x, h => by
    simp only [sinksR] at h
    obtain ⟨r', hr, ho⟩ := sinksR_slots h
    exact ⟨r', List.mem_cons_of_mem _ hr, ho⟩
  | [], _, _, _, h | _ :: _, [], _, _, h | _ :: _, _ :: _, [], _, h => by simp [sinksR] at h

/-- **The loads ahead of the sinks**: a run of `sinkOpsR` that
    succeeds is a run of the loads then the sinks, with the same result,
    when the registers are distinct and none of them is an argument. -/
theorem sinkOpsR_split :
    ∀ {ps : List (PMode × Ty)} {as rs : List Var}, rs.Nodup → (∀ r ∈ rs, r ∉ as) →
      ∀ {st st' : D.JState}, runJOps (sinkOpsR ps as rs) st = some st' →
        runJOps (loadsR ps as rs ++ sinksR ps as rs) st = some st'
  | (.sink, _) :: ps, a :: as, r :: rs, hnd, hdis, st, st', h => by
    have hnd' := (List.nodup_cons.mp hnd)
    have hdis' : ∀ r' ∈ rs, r' ∉ as := fun r' hr' ha =>
      hdis r' (List.mem_cons_of_mem _ hr') (List.mem_cons_of_mem _ ha)
    have h' : runJOps ([.read a, .copy r a, .off a] ++ ([.sink r, .off r] ++ sinkOpsR ps as rs)) st
        = some st' := by simpa [sinkOpsR] using h
    obtain ⟨s1, h1, h2'⟩ := runJOps_append_some.mp h'
    obtain ⟨s2, h2, h3⟩ := runJOps_append_some.mp h2'
    have ih := sinkOpsR_split hnd'.2 hdis' h3
    have hX : runJOps ([.sink r, .off r] ++ (loadsR ps as rs ++ sinksR ps as rs)) s1 =
        some st' := by rw [runJOps_append, h2]; exact ih
    have hsw := swap_many (X := [.sink r, .off r]) (L := loadsR ps as rs)
      (fun x hx => ⟨r, by
          simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
          rcases hx with rfl | rfl
          · exact .inl rfl
          · exact .inr rfl,
        fun l hl => by
          obtain ⟨a', r', ha', hr', ho⟩ := loadsR_slots hl
          have hra : r ≠ a' := fun e =>
            hdis r List.mem_cons_self (List.mem_cons_of_mem _ (e ▸ ha'))
          have hrr : r ≠ r' := fun e => hnd'.1 (e ▸ hr')
          rcases ho with rfl | rfl | rfl
          · exact .inl ⟨a', rfl, hra⟩
          · exact .inr (.inl ⟨r', a', rfl, hrr, hra⟩)
          · exact .inr (.inr ⟨a', rfl, hra⟩)⟩) hX
    show runJOps (([.read a, .copy r a, .off a] ++ loadsR ps as rs) ++
      ([.sink r, .off r] ++ sinksR ps as rs)) st = some st'
    rw [List.append_assoc, runJOps_append, h1]
    exact hsw
  | (.inp, _) :: ps, _ :: as, r :: rs, hnd, hdis, st, st', h
  | (.inout _, _) :: ps, _ :: as, r :: rs, hnd, hdis, st, st', h => by
    simp only [sinkOpsR, loadsR, sinksR] at h ⊢
    exact sinkOpsR_split (List.nodup_cons.mp hnd).2
      (fun r' hr' ha => hdis r' (List.mem_cons_of_mem _ hr') (List.mem_cons_of_mem _ ha)) h
  | [], _, _, _, _, _, _, h | _ :: _, [], _, _, _, _, _, h | _ :: _, _ :: _, [], _, _, _, _, h => by
    simpa [sinkOpsR, loadsR, sinksR] using h

/-- The extractor's shape for an owned call result put into a binding: a
    block made on the register `v`, copied into `x`, the register's flag
    then off. -/
def resOpsV (resOwn : Bool) (x v : Var) : List D.JOp :=
  if resOwn then [.new v, .copy x v, .off v] else []

/-- **An owned result through a register** leaves the frame as the result's
    `new` on its binding does, up to the register, which `FrameRelR` wipes. -/
theorem resOpsV_run {S R : List Var} {m : Mem} {st st1 : D.JState} {ownMap : Nat → List Nat}
    {resOwn : Bool} {x v : Var} (hv : v ∈ R)
    (h1 : runJOps (resOps resOwn x) st = some st1) (hr1 : FrameRelR S R m st1 ownMap)
    (hxv : x ≠ v) :
    ∃ st2, runJOps (resOpsV resOwn x v) st = some st2 ∧ st2.jr = st1.jr ∧
      st2.lentB = st1.lentB ∧ FrameRelR S R m st2 ownMap := by
  cases hro : resOwn
  · simp only [resOps, resOpsV, hro, Bool.false_eq_true, ite_false, runJOps,
      Option.some.injEq] at h1 ⊢
    subst h1; exact ⟨st, rfl, rfl, rfl, hr1⟩
  · simp only [resOps, resOpsV, hro, ite_true, runJOps, D.stepJC, Option.bind_some,
      Option.some.injEq] at h1 ⊢
    subst h1
    obtain ⟨⟨val, flg, next⟩, live, lentB, jr⟩ := st
    have hfv : flg v = false := by
      have := hr1.regFlg v hv
      simpa [D.upd, Ne.symm hxv] using this
    refine ⟨_, rfl, rfl, rfl, ?_⟩
    have hfl : D.upd (D.upd (D.upd flg v true) x (D.upd flg v true v)) v false =
        D.upd flg x true := by
      funext t; simp only [D.upd]
      by_cases htv : t = v <;> by_cases htx : t = x <;> simp_all
    have hsc : scrub R ⟨D.upd (D.upd val v (some next)) x (D.upd val v (some next) v),
        D.upd (D.upd (D.upd flg v true) x (D.upd flg v true v)) v false, next + 1⟩ =
        scrub R ⟨D.upd val x (some next), D.upd flg x true, next + 1⟩ := by
      simp only [scrub, hfl, D.Fr.mk.injEq, and_true]
      funext t
      by_cases htR : t ∈ R
      · simp [htR]
      · have htv : t ≠ v := fun e => htR (e ▸ hv)
        simp only [htR, ite_false, D.upd]
        by_cases htx : t = x <;> simp [htx, htv]
    exact
      { disj := hr1.disj
        regFlg := fun r hr => by
          simp only at hr1 ⊢; rw [hfl]; exact hr1.regFlg r hr
        regMade := fun r hr b hb => by
          simp only [D.upd] at hb ⊢
          by_cases hrx : r = x
          · subst hrx; simp at hb; omega
          · by_cases hrv : r = v
            · subst hrv; simp [hrx] at hb; omega
            · have := hr1.regMade r hr b (by simpa [D.upd, hrx, hrv] using hb)
              simpa using this
        lentMade := hr1.lentMade
        jrIn := hr1.jrIn
        jrNodup := hr1.jrNodup
        rel := by simp only at hr1 ⊢; rw [hsc]; exact hr1.rel }

/-- A call's result operations: on the binding, or through the register
    `rv x` names. -/
def resOpsO (rv : Var → Option Var) (resOwn : Bool) (x : Var) : List D.JOp :=
  match rv x with
  | none => resOps resOwn x
  | some v => resOpsV resOwn x v

/-- Either shape of a call's result operations leaves the frame as `resOps`
    does, when the register is one of `R` and not the binding. -/
theorem resOpsO_run {S R : List Var} {m : Mem} {st st1 : D.JState} {ownMap : Nat → List Nat}
    {rv : Var → Option Var} {resOwn : Bool} {x : Var}
    (hv : ∀ v, rv x = some v → v ∈ R ∧ x ≠ v)
    (h1 : runJOps (resOps resOwn x) st = some st1) (hr1 : FrameRelR S R m st1 ownMap) :
    ∃ st2, runJOps (resOpsO rv resOwn x) st = some st2 ∧ st2.jr = st1.jr ∧
      st2.lentB = st1.lentB ∧ FrameRelR S R m st2 ownMap := by
  unfold resOpsO
  cases hx : rv x with
  | none => exact ⟨st1, h1, rfl, rfl, hr1⟩
  | some v =>
    obtain ⟨hvR, hxv⟩ := hv v hx
    exact resOpsV_run hvR h1 hr1 hxv

end D.Tie

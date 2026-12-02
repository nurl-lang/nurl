module

public import D.OwnStep

@[expose] public section

/-!
# A `recover` frame records none of its caller's slots (AGORA-1100, step 2c-iii)

A call's frozen node records its `inout` arguments (`io`), and none of them
is lent: `A2.StmtT.frozen` asks `∀ v ∈ io, v ∉ F`, which a call's typing
gives (`A2.CallA.inout_notF`). The frame list only grows inward: a frozen
body is typed with `F ++ z'`, a `recover` frame's body with every slot older
than the frame but its result (`F ++ (range m0.nv).filter (· ≠ x)`), and
every other wrapper keeps `F` (`frame_redex`).

So a frozen node anywhere inside a `recover` frame records no slot older
than the frame but its result (`catchR_frozen_io`). A caught panic
(`Step.catchP`) abandons only such nodes, and none of them holds a slot of
the frame's caller.
-/

namespace D.Tie

open A2 A3

/-- A statement typed with frame list `F`. -/
def TypedF (P : Prog) (F : List Var) (s : Stmt) : Prop := ∃ ξ Γ Δ, StmtT P ξ Γ F s Δ

/-- Every wrapper's body is typed with a frame list that holds the
    wrapper's. -/
theorem frame_redex {P : Prog} {s r : Stmt} {K : Stmt → Stmt} (h : Redex s K r) :
    ∀ {F : List Var}, TypedF P F s → ∃ F', (∀ v ∈ F, v ∈ F') ∧ TypedF P F' r := by
  induction h with
  | here => exact fun hs => ⟨_, fun _ h => h, hs⟩
  | seq _ ih =>
    rintro F ⟨_, Γ, Δ, ht⟩
    generalize hs : Stmt.seq _ _ = s0 at ht
    induction ht with
    | seq _ ha _ _ _ => cases hs; exact ih ⟨_, _, _, ha⟩
    | sub _ _ _ ih' => exact ih' hs
    | _ => cases hs
  | scope _ ih =>
    rintro F ⟨_, Γ, Δ, ht⟩
    generalize hs : Stmt.scope _ _ = s0 at ht
    induction ht with
    | scope _ _ hb _ _ => cases hs; exact ih ⟨_, _, _, hb⟩
    | sub _ _ _ ih' => exact ih' hs
    | _ => cases hs
  | rbind _ ih =>
    rintro F ⟨_, Γ, Δ, ht⟩
    generalize hs : Stmt.rbind _ _ = s0 at ht
    induction ht with
    | rbind _ _ _ _ _ hb _ _ => cases hs; exact ih ⟨_, _, _, hb⟩
    | sub _ _ _ ih' => exact ih' hs
    | _ => cases hs
  | frozen _ ih =>
    rintro F ⟨_, Γ, Δ, ht⟩
    generalize hs : Stmt.frozen _ _ _ = s0 at ht
    induction ht with
    | frozen hb _ _ _ _ =>
      cases hs
      obtain ⟨F', hF', h'⟩ := ih ⟨_, _, _, hb⟩
      exact ⟨F', fun v hv => hF' v (List.mem_append_left _ hv), h'⟩
    | sub _ _ _ ih' => exact ih' hs
    | _ => cases hs
  | catchR _ ih =>
    rintro F ⟨_, Γ, Δ, ht⟩
    generalize hs : Stmt.catchR _ _ _ = s0 at ht
    induction ht with
    | catchR _ hb _ _ _ _ =>
      cases hs
      obtain ⟨F', hF', h'⟩ := ih ⟨_, _, _, hb⟩
      exact ⟨F', fun v hv => hF' v (List.mem_append_left _ hv), h'⟩
    | sub _ _ _ ih' => exact ih' hs
    | _ => cases hs
  | scopeD _ ih =>
    rintro F ⟨_, Γ, Δ, ht⟩
    generalize hs : Stmt.scopeD _ _ _ = s0 at ht
    induction ht with
    | scopeD _ _ hb _ _ _ _ _ _ => cases hs; exact ih ⟨_, _, _, hb⟩
    | sub _ _ _ ih' => exact ih' hs
    | _ => cases hs
  | scopeL _ ih =>
    rintro F ⟨_, Γ, Δ, ht⟩
    generalize hs : Stmt.scopeL _ _ _ _ = s0 at ht
    induction ht with
    | scopeL _ _ hb _ _ => cases hs; exact ih ⟨_, _, _, hb⟩
    | sub _ _ _ ih' => exact ih' hs
    | _ => cases hs
  | block _ ih =>
    rintro F ⟨_, Γ, Δ, ht⟩
    generalize hs : Stmt.block _ = s0 at ht
    induction ht with
    | block hb _ => cases hs; exact ih ⟨_, _, _, hb⟩
    | sub _ _ _ ih' => exact ih' hs
    | _ => cases hs
  | give _ ih =>
    rintro F ⟨_, Γ, Δ, ht⟩
    generalize hs : Stmt.give _ _ _ _ = s0 at ht
    induction ht with
    | give _ hb _ _ _ _ => cases hs; exact ih ⟨_, _, _, hb⟩
    | sub _ _ _ ih' => exact ih' hs
    | _ => cases hs

/-- A frozen node records none of the slots its typing lends. -/
theorem frozen_io_notF {P : Prog} {F : List Var} {z io : List Var} {b : Stmt}
    (h : TypedF P F (.frozen z io b)) : ∀ v ∈ io, v ∉ F := by
  obtain ⟨_, Γ, Δ, ht⟩ := h
  generalize hs : Stmt.frozen z io b = s0 at ht
  induction ht with
  | frozen _ _ _ hioF _ => cases hs; exact hioF
  | sub _ _ _ ih => exact ih hs
  | _ => cases hs

/-- A frozen node reached through a typed statement records none of the
    slots the statement's typing lends. -/
theorem redex_frozen_io {P : Prog} {F : List Var} {s : Stmt} {K : Stmt → Stmt}
    {z io : List Var} {b : Stmt} (hr : Redex s K (.frozen z io b)) (h : TypedF P F s) :
    ∀ v ∈ io, v ∉ F := by
  obtain ⟨F', hF', h'⟩ := frame_redex hr h
  exact fun v hv hvF => frozen_io_notF h' v hv (hF' v hvF)

/-- A `recover` frame's body lends every slot older than the frame but its
    result. -/
theorem catchR_body {P : Prog} {F : List Var} {x : Var} {m0 : Mem} {t : Stmt}
    (h : TypedF P F (.catchR x m0 t)) :
    TypedF P (F ++ (List.range m0.nv).filter (· ≠ x)) t := by
  obtain ⟨_, Γ, Δ, ht⟩ := h
  generalize hs : Stmt.catchR x m0 t = s0 at ht
  induction ht with
  | catchR _ hb _ _ _ _ => cases hs; exact ⟨_, _, _, hb⟩
  | sub _ _ _ ih => exact ih hs
  | _ => cases hs

/-- **A frozen node inside a `recover` frame records no slot older than the
    frame but its result.** -/
theorem catchR_frozen_io {P : Prog} {F : List Var} {s t : Stmt} {K K' : Stmt → Stmt}
    {x : Var} {m0 : Mem} {z io : List Var} {b : Stmt}
    (hc : Redex s K (.catchR x m0 t)) (hr : Redex t K' (.frozen z io b)) (h : TypedF P F s) :
    ∀ v ∈ io, v < m0.nv → v = x := by
  obtain ⟨F', -, h'⟩ := frame_redex hc h
  intro v hv hlt
  by_cases hvx : v = x
  · exact hvx
  exact absurd (List.mem_append_right _ (List.mem_filter.mpr ⟨List.mem_range.mpr hlt, by simpa using hvx⟩))
    (redex_frozen_io hr (catchR_body h') v hv)

end D.Tie

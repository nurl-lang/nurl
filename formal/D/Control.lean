module

public import D.Straight

@[expose] public section

/-!
# D8: the simulation of a body with control flow (AGORA-1100, step 2c-ii)

`D.Tie.SL` (D7) adds `ite` and `while` (`SC`). A body with branches has one
lowering per path, not one list: `Low s p` says `p` is the D operations of
one way through `s` (an `ite` either arm, a `while` any number of rounds and
then its exit), as `D.PathIn` reads a graph's paths. One A2 step consumes a
prefix of a path (`stepC_low`); a whole run that ends runs one whole path of
its body between related frames (`stepsC0_low`, `stepsC_low`).
-/

namespace D.Tie

open A2

/-- The straight-line fragment with branches and loops. -/
inductive SC where
  | skip
  | seq (a b : SC)
  | letNew (x : Var) (t : Ty) (body : SC)
  | letExpr (x : Var) (e : Expr) (body : SC)
  | letVar (x y : Var) (body : SC)
  | scope (x : Var) (body : SC)
  | ite (c : Expr) (a b : SC)
  | while (c : Expr) (body : SC)

def SC.stmt : SC → Stmt
  | .skip => .skip
  | .seq a b => .seq a.stmt b.stmt
  | .letNew x t s => .letv x (.new t) s.stmt
  | .letExpr x e s => .letv x (.expr e) s.stmt
  | .letVar x y s => .letv x (.var y) s.stmt
  | .scope x s => .scope x s.stmt
  | .ite c a b => .ite c a.stmt b.stmt
  | .while c s => .while c s.stmt

def SC.vars : SC → List Var
  | .skip => []
  | .seq a b => a.vars ++ b.vars
  | .letNew x _ s => x :: s.vars
  | .letExpr x _ s => x :: s.vars
  | .letVar x y s => x :: y :: s.vars
  | .scope x s => x :: s.vars
  | .ite _ a b => a.vars ++ b.vars
  | .while _ s => s.vars

/-- `p` is the D operations of one way through `s`. -/
inductive Low : SC → List D.Op → Prop
  | skip : Low .skip []
  | seq {a b : SC} {p q : List D.Op} : Low a p → Low b q → Low (.seq a b) (p ++ q)
  | letNew {x : Var} {t : Ty} {s : SC} {p : List D.Op} :
      Low s p → Low (.letNew x t s) (.new x :: (p ++ [.drop x, .off x]))
  | letExpr {x : Var} {e : Expr} {s : SC} {p : List D.Op} :
      Low s p → Low (.letExpr x e s) (.put x :: (p ++ [.drop x, .off x]))
  | letVar {x y : Var} {s : SC} {p : List D.Op} :
      Low s p → Low (.letVar x y s) (.copy x y :: .off y :: (p ++ [.drop x, .off x]))
  | scope {x : Var} {s : SC} {p : List D.Op} :
      Low s p → Low (.scope x s) (p ++ [.drop x, .off x])
  | iteT {c : Expr} {a b : SC} {p : List D.Op} : Low a p → Low (.ite c a b) p
  | iteF {c : Expr} {a b : SC} {p : List D.Op} : Low b p → Low (.ite c a b) p
  | whileExit {c : Expr} {s : SC} : Low (.while c s) []
  | whileRound {c : Expr} {s : SC} {p q : List D.Op} :
      Low s p → Low (.while c s) q → Low (.while c s) (p ++ q)

theorem SC.stmt_skip {s : SC} (h : s.stmt = .skip) : s = .skip := by
  cases s <;> simp [SC.stmt] at h ⊢

/-- One A2 step of a body with branches and loops runs a prefix `ops` of one
    of its paths, from a related frame into a related frame: every path of the
    body it steps to, behind `ops`, is a path of the body it stepped from. -/
theorem stepC_low {P : Prog} {S : List Var} :
    ∀ (s : SC) {m m' : Mem} {s' : Stmt} {fr : D.Fr} {live : List Nat}
      {ownMap : Nat → List Nat},
      Step P m s.stmt (.ok m' s') → (∀ x ∈ s.vars, x ∈ S) → ¬ Orphan m →
      FrameRel S m fr live ownMap →
      ∃ s2 : SC, s2.stmt = s' ∧ (∀ x ∈ s2.vars, x ∈ S) ∧
        ∃ ops fr' live' ownMap', (∀ p2, Low s2 p2 → Low s (ops ++ p2)) ∧
          runOpsC ops fr live = some (fr', live') ∧ FrameRel S m' fr' live' ownMap'
  | .skip, _, _, _, _, _, _, h, _, hno, _ => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
  | .seq a b, m, m', s', fr, live, ownMap, h, hS, hno, hr => by
    have hSa : ∀ x ∈ a.vars, x ∈ S := fun x hx => hS x (by simp [SC.vars, hx])
    have hSb : ∀ x ∈ b.vars, x ∈ S := fun x hx => hS x (by simp [SC.vars, hx])
    simp only [SC.stmt] at h
    generalize hA : a.stmt = A at h
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | seqSkip =>
      obtain rfl := SC.stmt_skip hA
      exact ⟨b, rfl, hSb, [], fr, live, ownMap, fun p2 h2 => .seq .skip h2, rfl, hr⟩
    | seqL ha' =>
      subst hA
      obtain ⟨a2, rfl, hS2, ops, fr', live', ow', hlow, hrun, hr'⟩ := stepC_low a ha' hSa hno hr
      refine ⟨.seq a2 b, rfl, ?_, ops, fr', live', ow', ?_, hrun, hr'⟩
      · intro x hx
        simp only [SC.vars, List.mem_append] at hx
        exact hx.elim (hS2 x) (hSb x)
      · intro p2 h2
        cases h2 with
        | seq hpa hpb => rw [← List.append_assoc]; exact .seq (hlow _ hpa) hpb
  | .letNew x t body, m, m', s', fr, live, ownMap, h, hS, hno, hr => by
    have hx : x ∈ S := hS x (by simp [SC.vars])
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | letv hnone hev =>
      cases hev with
      | new hes =>
        obtain ⟨fr', live', hst, hr'⟩ := tie_letv_new hr hx hnone t hes
        refine ⟨.scope x body, rfl, fun y hy => hS y (by simpa [SC.vars] using hy),
          [.new x], fr', live', _, ?_, by rw [runOpsC_one]; exact hst, hr'⟩
        intro p2 h2
        cases h2 with
        | scope hb => exact .letNew hb
  | .letExpr x e body, m, m', s', fr, live, ownMap, h, hS, hno, hr => by
    have hx : x ∈ S := hS x (by simp [SC.vars])
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | letv hnone hev =>
      cases hev
      obtain ⟨fr', live', hst, hr'⟩ := tie_letv_unowned hr hx hnone _
      refine ⟨.scope x body, rfl, fun y hy => hS y (by simpa [SC.vars] using hy),
        [.put x], fr', live', ownMap, ?_, by rw [runOpsC_one]; exact hst, hr'⟩
      intro p2 h2
      cases h2 with
      | scope hb => exact .letExpr hb
  | .letVar x y body, m, m', s', fr, live, ownMap, h, hS, hno, hr => by
    have hx : x ∈ S := hS x (by simp [SC.vars])
    have hy : y ∈ S := hS y (by simp [SC.vars])
    have hSc : ∀ z ∈ (SC.scope x body).vars, z ∈ S := fun z hz => hS z (by
      simp only [SC.vars, List.mem_cons] at hz ⊢
      rcases hz with h | h
      · exact Or.inl h
      · exact Or.inr (Or.inr h))
    have hlow : ∀ p2, Low (.scope x body) p2 → Low (.letVar x y body) ([.copy x y, .off y] ++ p2) :=
      fun p2 h2 => by cases h2 with | scope hb => exact .letVar hb
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | letv hnone hev =>
      cases hev with
      | moveOwn hyv =>
        have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
        obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_move hr hx hy hne hnone hyv
        exact ⟨.scope x body, rfl, hSc, _, fr', live', ownMap, hlow, hrun, hr'⟩
      | copy hyv =>
        have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
        obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_copy hr hx hy hne hnone hyv
        exact ⟨.scope x body, rfl, hSc, _, fr', live', ownMap, hlow, hrun, hr'⟩
  | .scope x body, m, m', s', fr, live, ownMap, h, hS, hno, hr => by
    have hx : x ∈ S := hS x (by simp [SC.vars])
    have hSb : ∀ z ∈ body.vars, z ∈ S := fun z hz => hS z (by simp [SC.vars, hz])
    simp only [SC.stmt] at h
    generalize hB : body.stmt = B at h
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | scopeSkip hst hd =>
      obtain rfl := SC.stmt_skip hB
      obtain ⟨fr', live', hrun, hr', _⟩ := tie_dropSlot hr hx hst hd
      refine ⟨.skip, rfl, by simp [SC.vars], [.drop x, .off x], fr', live', ownMap, ?_, hrun, hr'⟩
      intro p2 h2
      cases h2
      exact .scope .skip
    | scopeIn hb =>
      subst hB
      obtain ⟨b2, rfl, hS2, ops, fr', live', ow', hlow, hrun, hr'⟩ := stepC_low body hb hSb hno hr
      refine ⟨.scope x b2, rfl, ?_, ops, fr', live', ow', ?_, hrun, hr'⟩
      · intro z hz
        simp only [SC.vars, List.mem_cons] at hz
        exact hz.elim (fun e => e ▸ hx) (hS2 z)
      · intro p2 h2
        cases h2 with
        | scope hb2 => rw [← List.append_assoc]; exact .scope (hlow _ hb2)
  | .ite c a b, m, m', s', fr, live, ownMap, h, hS, hno, hr => by
    have hSa : ∀ x ∈ a.vars, x ∈ S := fun x hx => hS x (by simp [SC.vars, hx])
    have hSb : ∀ x ∈ b.vars, x ∈ S := fun x hx => hS x (by simp [SC.vars, hx])
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | iteT _ _ => exact ⟨a, rfl, hSa, [], fr, live, ownMap, fun p2 h2 => .iteT h2, rfl, hr⟩
    | iteF _ => exact ⟨b, rfl, hSb, [], fr, live, ownMap, fun p2 h2 => .iteF h2, rfl, hr⟩
  | .while c body, m, m', s', fr, live, ownMap, h, hS, hno, hr => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | «while» =>
      refine ⟨.ite c (.seq body (.while c body)) .skip, rfl, ?_, [], fr, live, ownMap, ?_, rfl, hr⟩
      · intro x hx
        simp only [SC.vars, List.mem_append, List.not_mem_nil, or_false] at hx
        exact hS x (by simp only [SC.vars]; exact hx.elim id id)
      · intro p2 h2
        cases h2 with
        | iteT h2 =>
          cases h2 with
          | seq hp hq => rw [List.nil_append]; exact .whileRound hp hq
        | iteF h2 => cases h2; exact .whileExit

/-- A whole run that ends (`Steps0`) of a body with branches and loops runs
    one whole path of its lowering between related frames. `I`, kept by each
    step, says no orphan waits. -/
theorem stepsC0_low {P : Prog} {S : List Var} (I : Mem → SC → Prop)
    (hI : ∀ m s, I m s → ¬ Orphan m)
    (hpres : ∀ m s m' (s2 : SC), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m' s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps0 P m t (.ok m' .skip) →
      ∀ (s : SC), s.stmt = t → I m s → (∀ x ∈ s.vars, x ∈ S) →
      ∀ {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat},
      FrameRel S m fr live ownMap →
      ∃ p fr' live' ownMap', Low s p ∧ runOpsC p fr live = some (fr', live') ∧
        FrameRel S m' fr' live' ownMap' := by
  intro m m' t h
  generalize hR : (Res.ok m' Stmt.skip) = R at h
  induction h with
  | refl =>
    intro s hs _ _ fr live ownMap hr
    cases hR
    obtain rfl := SC.stmt_skip hs
    exact ⟨[], fr, live, ownMap, .skip, rfl, hr⟩
  | step hst _ ih =>
    intro s hs hIs hS fr live ownMap hr
    subst hs
    obtain ⟨s2, rfl, hS2, ops, fr1, live1, ow1, hlow, hrun, hr1⟩ :=
      stepC_low s hst hS (hI _ _ hIs) hr
    obtain ⟨p2, fr', live', ow', hp2, hrun2, hr'⟩ :=
      ih hR s2 rfl (hpres _ _ _ _ hIs hst) hS2 hr1
    refine ⟨ops ++ p2, fr', live', ow', hlow _ hp2, ?_, hr'⟩
    rw [runOpsC_append, hrun]
    exact hrun2
  | panic => cases hR

/-- With the sweep: a whole run of `A2.Steps` of a body with branches and
    loops runs one whole path of its lowering between related frames. `I`
    says no orphan waits; after each step the sweep keeps the relation and the
    swept store keeps `I`. -/
theorem stepsC_low {P : Prog} {S : List Var} (I : Mem → SC → Prop)
    (hI : ∀ m s, I m s → ¬ Orphan m)
    (hpres : ∀ m s m' (s2 : SC), I m s → Step P m s.stmt (.ok m' s2.stmt) →
      (∀ {fr live ownMap}, FrameRel S m' fr live ownMap → FrameRel S m'.sweepD fr live ownMap) ∧
      I m'.sweepD s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps P m t (.ok m' .skip) →
      ∀ (s : SC), s.stmt = t → I m s → (∀ x ∈ s.vars, x ∈ S) →
      ∀ {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat},
      FrameRel S m fr live ownMap →
      ∃ p fr' live' ownMap', Low s p ∧ runOpsC p fr live = some (fr', live') ∧
        FrameRel S m' fr' live' ownMap' := by
  intro m m' t h
  generalize hR : (Res.ok m' Stmt.skip) = R at h
  induction h with
  | refl =>
    intro s hs _ _ fr live ownMap hr
    cases hR
    obtain rfl := SC.stmt_skip hs
    exact ⟨[], fr, live, ownMap, .skip, rfl, hr⟩
  | step hst hset _ ih =>
    intro s hs hIs hS fr live ownMap hr
    subst hs
    obtain ⟨s2, rfl, hS2, ops, fr1, live1, ow1, hlow, hrun, hr1⟩ :=
      stepC_low s hst hS (hI _ _ hIs) hr
    obtain ⟨hsw, hI2⟩ := hpres _ _ _ _ hIs hst
    obtain ⟨rfl, rfl⟩ := settle_of_noOrphan hset (hI _ _ hI2)
    obtain ⟨p2, fr', live', ow', hp2, hrun2, hr'⟩ := ih hR s2 rfl hI2 hS2 (hsw hr1)
    refine ⟨ops ++ p2, fr', live', ow', hlow _ hp2, ?_, hr'⟩
    rw [runOpsC_append, hrun]
    exact hrun2
  | panic => cases hR

/-- A step of a body with branches and loops, from a store with no orphan,
    leaves the blocks as they are. (From a store with an orphan, A2's `reap`
    may step any statement and empty a dead block; `¬ Orphan m` rules it out.) -/
theorem stepC_blk {P : Prog} :
    ∀ (s : SC) {m m' : Mem} {t : Stmt}, Step P m s.stmt (.ok m' t) → ¬ Orphan m →
      m'.blk = m.blk
  | .skip, _, _, _, h, hno => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
  | .seq a b, m, m', t, h, hno => by
    simp only [SC.stmt] at h
    generalize hA : a.stmt = A at h
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | seqSkip => rfl
    | seqL ha' => subst hA; exact stepC_blk a ha' hno
  | .letNew _ _ _, m, m', t, h, hno => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | letv _ hev => cases hev; rfl
  | .letExpr _ _ _, m, m', t, h, hno => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | letv _ hev => cases hev; rfl
  | .letVar _ _ _, m, m', t, h, hno => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | letv _ hev => cases hev <;> rfl
  | .scope x body, m, m', t, h, hno => by
    simp only [SC.stmt] at h
    generalize hB : body.stmt = B at h
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | scopeSkip _ _ => rfl
    | scopeIn hb => subst hB; exact stepC_blk body hb hno
  | .ite _ _ _, m, m', t, h, hno => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | iteT _ _ => rfl
    | iteF _ => rfl
  | .while _ _, m, m', t, h, hno => by
    cases h with
    | reap _ hb _ => exact absurd ⟨_, _, _, _, _, hb⟩ hno
    | «while» => rfl

/-- From a store with no block, with the sweep: a whole run of a body with
    branches and loops runs one whole path of its lowering between related
    frames, without the caller supplying a run invariant (it still gives the
    completed run, that `S` covers the body's variables, and the initial
    `FrameRel`; `NoBlk` speaks of `Mem.blk` only, not of the frame's live D
    blocks, which the relation tracks). -/
theorem stepsC_low_noBlk {P : Prog} {S : List Var} {m m' : Mem} (s : SC)
    (h : Steps P m s.stmt (.ok m' .skip)) (hnb : NoBlk m)
    (hS : ∀ x ∈ s.vars, x ∈ S) {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat}
    (hr : FrameRel S m fr live ownMap) :
    ∃ p fr' live' ownMap', Low s p ∧ runOpsC p fr live = some (fr', live') ∧
      FrameRel S m' fr' live' ownMap' := by
  refine stepsC_low (fun m _ => NoBlk m) (fun _ _ h => h.noOrphan) ?_ h s rfl hnb hS hr
  intro m s m' s2 hI hst
  have hnb' : NoBlk m' := fun k => by rw [stepC_blk s hst hI.noOrphan]; exact hI k
  rw [sweepD_of_noBlk hnb']
  exact ⟨fun hr => hr, hnb'⟩

/-- **A well-typed body with branches and loops**: a run that reaps nothing,
    from a configuration A2's invariant holds of, runs one whole path of its
    lowering between related frames; the stores the sweep sees are in order by
    A2's preservation. -/
theorem stepsNRC_low_typed {P : Prog} {S : List Var} (hP : ProgOK P) (hPc : ProgCodes P) :
    ∀ {m m' : Mem} {t t' : Stmt}, StepsNR P m t m' t' → t' = .skip →
    ∀ (s : SC) {ξ : Exits} {Γ : Ctx} {F : List Var} {Δ : Ctx}, s.stmt = t →
      StmtT P ξ Γ F t Δ → MemCodes P m → t.codesOK P → A2.Inv m Γ F t → A2.Closed Γ t →
      A2.HZ m Γ t → ¬ Orphan m → (∀ x ∈ s.vars, x ∈ S) →
      ∀ {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat},
      FrameRel S m fr live ownMap →
      ∃ p fr' live' ownMap', Low s p ∧ runOpsC p fr live = some (fr', live') ∧
        FrameRel S m' fr' live' ownMap' := by
  intro m m' t t' h
  induction h with
  | refl =>
    intro ht' s _ _ _ _ hs _ _ _ _ _ _ _ _ fr live ownMap hr
    subst ht'
    obtain rfl := SC.stmt_skip hs
    exact ⟨[], fr, live, ownMap, .skip, rfl, hr⟩
  | step hst hno' _ ih =>
    intro ht' s ξ Γ F Δ hs ht hcd hsc hi hc hz hno hS fr live ownMap hr
    subst hs
    obtain ⟨s2, rfl, hS2, ops, fr1, live1, ow1, hlow, hrun, hr1⟩ :=
      stepC_low s hst hS hno hr
    obtain ⟨_, _, hi1, _, _⟩ := A2.preservation hP ht hcd hi hst hz
    obtain ⟨Γ'', ht'', hi'', hc'', hcd'', hsc'', hz''⟩ :=
      A2.reach_ok hP hPc ht hcd hsc hi hc hz (.step hst (.done hno') .refl)
    obtain ⟨p2, fr', live', ow', hp2, hrun2, hr'⟩ :=
      ih ht' s2 rfl ht'' hcd'' hsc'' hi'' hc'' hz'' hno' hS2 (frameRel_sweepD hr1 hi1.heap)
    refine ⟨ops ++ p2, fr', live', ow', hlow _ hp2, ?_, hr'⟩
    rw [runOpsC_append, hrun]
    exact hrun2

/-- A witness through a branch: A2 runs `? 1 { : 0 vec_new } {}` from the
    empty store, with the sweep, and a path of its lowering runs from
    `D.Fr.init` into a frame related to the store the run ends in, with no
    block left live. -/
theorem control_witness (P : Prog) (t : Ty) :
    let m0 : Mem := ⟨fun _ => false, 0, 1, fun _ => none, fun _ => none, fun _ => none,
      fun _ => false⟩
    ∃ m2 p fr' live' ownMap',
      Steps P m0 (SC.ite (.lit 1) (.letNew 0 t .skip) .skip).stmt (.ok m2 .skip) ∧
      Low (.ite (.lit 1) (.letNew 0 t .skip) .skip) p ∧
      runOpsC p D.Fr.init [] = some (fr', live') ∧ FrameRel [0] m2 fr' live' ownMap' ∧
      live' = [] := by
  intro m0
  let m1 : Mem := ({ m0 with alloc := A2.upd (A2.upd m0.alloc 0 true) 1 true, nid := 2 }).set 0
    ⟨true, some (.node t 0 1 [])⟩
  let m2 : Mem := { m1 with alloc := A2.upd (A2.upd m1.alloc 0 false) 1 false }.remove 0
  have hnb0 : NoBlk m0 := fun _ => rfl
  have hnb1 : NoBlk m1 := fun _ => rfl
  have hnb2 : NoBlk m2 := fun _ => rfl
  have hfree : A2.Frees m1.alloc (.node t 0 1 [])
      (A2.upd (A2.upd m1.alloc 0 false) 1 false) :=
    .node (by simp [m1, m0, Mem.set, A2.upd]) (by simp [m1, m0, Mem.set, A2.upd]) .nil
  have h2 : Steps P m1 (Stmt.scope 0 .skip) (.ok m2 .skip) := by
    have : Steps P m1 (Stmt.scope 0 .skip) (.ok m2.sweepD .skip) := by
      refine .step (.scopeSkip rfl (.owned hfree)) (.done ?_) .refl
      rw [sweepD_of_noBlk hnb2]; exact hnb2.noOrphan
    rwa [sweepD_of_noBlk hnb2] at this
  have h1 : Steps P m0 (Stmt.letv 0 (.new t) .skip) (.ok m2 .skip) := by
    refine .step (.letv rfl (.new (es := []) (Or.inl rfl))) (.done ?_) ?_
    · rw [sweepD_of_noBlk hnb1]; exact hnb1.noOrphan
    · rw [sweepD_of_noBlk hnb1]; exact h2
  have hrun : Steps P m0 (SC.ite (.lit 1) (.letNew 0 t .skip) .skip).stmt (.ok m2 .skip) := by
    refine .step (.iteT .lit (by decide)) (.done ?_) ?_
    · rw [sweepD_of_noBlk hnb0]; exact hnb0.noOrphan
    · rw [sweepD_of_noBlk hnb0]; exact h1
  obtain ⟨p, fr', live', ow', hp, hops, hr'⟩ :=
    stepsC_low_noBlk (SC.ite (.lit 1) (.letNew 0 t .skip) .skip) hrun hnb0
      (by simp [SC.vars]) (frameRel_empty [0] 1)
  refine ⟨m2, p, fr', live', ow', hrun, hp, hops, hr', ?_⟩
  cases hl : live' with
  | nil => rfl
  | cons b bs =>
    obtain ⟨x, hx, v, hxv, _⟩ := hr'.held b (by simp [hl])
    simp at hx
    subst hx
    simp [m2, Mem.remove, A2.upd] at hxv

end D.Tie

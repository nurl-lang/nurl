module

public import D.EmbDefs
import D.EmbCheck

@[expose] public section

/-!
# The write-back in a record (AGORA-1528)

A direct call's inside ends, within its parameters' scopes, with the slots of
the callee's part parameters written back to their arguments (`A2.backS`).
A borrow's slot has no drop flag and no journal entry, so the machine code
runs nothing for it, and a record says nothing of it: `FnEmb.ok` checks the
body as it is. What the simulation runs is the body with the write-back, each
argument a slot of its own (`FnEmb.run`). The embedding checked is one of it
too: each assignment sits where the body ends, with no operation (`emb_back`).
-/

namespace D.Tie

open A2

/-- `backS` on what is read off a body. -/
def SK.backK : List (Var × Var) → SK → SK
  | [], s => s
  | (a, p) :: l, s => SK.backK l (.seq s (.assignVar a p))

/-- `wrapParams` on what is read off a body. -/
def SK.wrapK : List (PMode × Ty) → Nat → Nat → SK → SK
  | [], _, _, s => s
  | (.inp, _) :: ps, base, i, s => .rbind (base + i) (SK.wrapK ps base (i + 1) s)
  | (.sink, _) :: ps, base, i, s => .scope (base + i) (SK.wrapK ps base (i + 1) s)
  | (.inout _, _) :: ps, base, i, s => SK.wrapK ps base (i + 1) s

theorem ofStmt_wrap {rg : Var → List Var} {fr : Var → Option Var} :
    ∀ (ps : List (PMode × Ty)) (b i : Nat) (s : Stmt),
      SK.ofStmt rg fr (wrapParams ps b i s) = (SK.ofStmt rg fr s).map (SK.wrapK ps b i)
  | [], _, _, s => by cases h : SK.ofStmt rg fr s <;> simp [wrapParams, h, SK.wrapK]
  | (.inp, _) :: ps, b, i, s => by
    simp only [wrapParams, SK.ofStmt, ofStmt_wrap ps b (i + 1) s, Option.map_map]; rfl
  | (.sink, _) :: ps, b, i, s => by
    simp only [wrapParams, SK.ofStmt, ofStmt_wrap ps b (i + 1) s, Option.map_map]; rfl
  | (.inout _, _) :: ps, b, i, s => by
    simp only [wrapParams, ofStmt_wrap ps b (i + 1) s]; rfl

theorem ofStmt_back {rg : Var → List Var} {fr : Var → Option Var} :
    ∀ (l : List (Var × Var)) {s : Stmt} {k : SK}, SK.ofStmt rg fr s = some k →
      SK.ofStmt rg fr (backS l s) = some (SK.backK l k)
  | [], _, _, h => h
  | (_, _) :: l, _, _, h => ofStmt_back l (by simp [SK.ofStmt, h])

variable {J : Bool} {P : Prog} {cfg : D.CFG} {own : Var → Bool} {rv : Var → Option Var}

theorem backK_noNormal : ∀ (l : List (Var × Var)) {k : SK}, k.noNormal = true → (SK.backK l k).noNormal = true
  | [], _, h => h
  | (_, _) :: l, _, h => backK_noNormal l (by simp [SK.noNormal, h])

/-- The write-back sits where the body ends. -/
theorem emb_back : ∀ (l : List (Var × Var)) {Γ : XS} {k : SK} {A C : Nat × Nat} {KA KC : SZ},
    (∀ q ∈ l, own q.1 = false) → EmbE J P cfg own rv Γ k A KA C KC →
      EmbE J P cfg own rv Γ (SK.backK l k) A KA C KC
  | [], _, _, _, _, _, _, _, h => h
  | (a, p) :: l, _, _, _, _, _, _, hl, h =>
    emb_back l (fun q hq => hl q (List.mem_cons_of_mem _ hq))
      (.seq h (.assignVar .refl (by
        have := hl (a, p) List.mem_cons_self
        simp only [asgOps, this]; exact ShRun.nil _ _)))

theorem wrapK_noNormal {k k' : SK} (hn : k.noNormal = true → k'.noNormal = true) :
    ∀ (ps : List (PMode × Ty)) (b i : Nat), (SK.wrapK ps b i k).noNormal = true → (SK.wrapK ps b i k').noNormal = true
  | [], _, _, h => hn h
  | (.inp, _) :: _, _, _, h => by simp [SK.wrapK, SK.noNormal] at h
  | (.sink, _) :: ps, b, i, h => wrapK_noNormal hn ps b (i + 1) h
  | (.inout _, _) :: ps, b, i, h => wrapK_noNormal hn ps b (i + 1) h

/-- What embeds as a body embeds in its place inside the parameters' scopes. -/
theorem emb_wrap {k k' : SK} (hn : k.noNormal = true → k'.noNormal = true)
    (he : ∀ {Γ : XS} {A C : Nat × Nat} {KA KC : SZ}, EmbE J P cfg own rv Γ k A KA C KC → EmbE J P cfg own rv Γ k' A KA C KC) :
    ∀ (ps : List (PMode × Ty)) (b i : Nat) {Γ : XS} {A C : Nat × Nat} {KA KC : SZ},
      EmbE J P cfg own rv Γ (SK.wrapK ps b i k) A KA C KC → EmbE J P cfg own rv Γ (SK.wrapK ps b i k') A KA C KC
  | [], _, _, _, _, _, _, _, h => he h
  | (.inp, _) :: ps, b, i, _, _, _, _, _, h => by
    cases h with | rbind h1 h2 h3 => exact .rbind (emb_wrap hn he ps b (i + 1) h1) h2 h3
  | (.sink, _) :: ps, b, i, _, _, _, _, _, h => by
    cases h with
    | scope h1 h2 h3 => exact .scope (emb_wrap hn he ps b (i + 1) h1) h2 h3
    | scopeX h1 h2 => exact .scopeX (wrapK_noNormal hn ps b (i + 1) h1) (emb_wrap hn he ps b (i + 1) h2)
  | (.inout _, _) :: ps, b, i, _, _, _, _, _, h => emb_wrap hn he ps b (i + 1) h

/-! ### Its variables and its calls -/

theorem backK_vars : ∀ (l : List (Var × Var)) (k : SK) (v : Var),
    v ∈ (SK.backK l k).vars ↔ v ∈ k.vars ∨ ∃ q ∈ l, v = q.1 ∨ v = q.2
  | [], _, _ => by simp [SK.backK]
  | (a, p) :: l, k, v => by
    rw [SK.backK, backK_vars l]; simp [SK.vars, or_assoc]

theorem backK_ovars : ∀ (l : List (Var × Var)) (k : SK) (v : Var),
    v ∈ (SK.backK l k).ovars P ↔ v ∈ k.ovars P ∨ ∃ q ∈ l, v = q.1 ∨ v = q.2
  | [], _, _ => by simp [SK.backK]
  | (a, p) :: l, k, v => by
    rw [SK.backK, backK_ovars l]; simp [SK.ovars, or_assoc]

/-- The parameters whose slots the callee's scopes bind. -/
def wrapV : List (PMode × Ty) → Nat → Nat → List Var
  | [], _, _ => []
  | (.inout _, _) :: ps, b, i => wrapV ps b (i + 1)
  | (_, _) :: ps, b, i => (b + i) :: wrapV ps b (i + 1)

theorem wrapK_vars (k : SK) : ∀ (ps : List (PMode × Ty)) (b i : Nat),
    (SK.wrapK ps b i k).vars = wrapV ps b i ++ k.vars
  | [], _, _ => rfl
  | (.inp, _) :: ps, b, i | (.sink, _) :: ps, b, i => by simp [SK.wrapK, SK.vars, wrapV, wrapK_vars k ps b (i + 1)]
  | (.inout _, _) :: ps, b, i => by simp [SK.wrapK, wrapV, wrapK_vars k ps b (i + 1)]

theorem wrapK_ovars (k : SK) : ∀ (ps : List (PMode × Ty)) (b i : Nat),
    (SK.wrapK ps b i k).ovars P = wrapV ps b i ++ k.ovars P
  | [], _, _ => rfl
  | (.inp, _) :: ps, b, i | (.sink, _) :: ps, b, i => by simp [SK.wrapK, SK.ovars, wrapV, wrapK_ovars k ps b (i + 1)]
  | (.inout _, _) :: ps, b, i => by simp [SK.wrapK, wrapV, wrapK_ovars k ps b (i + 1)]

theorem mem_wrapV : ∀ (ps : List (PMode × Ty)) (b i j : Nat) {t : Ty} {md : PMode}, ps[j]? = some (md, t) →
    (∀ e, md ≠ .inout e) → b + (i + j) ∈ wrapV ps b i
  | [], _, _, _, _, _, h, _ => by simp at h
  | (m0, _) :: ps, b, i, 0, _, _, h, hm => by
    simp only [List.getElem?_cons_zero, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    cases m0 with
    | inout e => exact absurd rfl (hm e)
    | _ => simp [wrapV]
  | (m0, _) :: ps, b, i, j + 1, _, _, h, hm => by
    have h1 := mem_wrapV ps b (i + 1) j (by simpa using h) hm
    rw [show i + (j + 1) = i + 1 + j by omega]
    cases m0 with
    | inout e => exact h1
    | _ => exact List.mem_cons_of_mem _ h1

theorem wrapK_hlVars (k : SK) : ∀ (ps : List (PMode × Ty)) (b i : Nat), (SK.wrapK ps b i k).hlVars = k.hlVars
  | [], _, _ => rfl
  | (.inp, _) :: ps, b, i | (.sink, _) :: ps, b, i | (.inout _, _) :: ps, b, i => wrapK_hlVars k ps b (i + 1)

theorem hlVars_vars : ∀ (k : SK), ∀ v ∈ k.hlVars, v ∈ k.vars := by
  intro k
  induction k with
  | seq _ _ iha ihb | ite _ _ _ iha ihb =>
    intro v h
    simp only [SK.hlVars, SK.vars, List.mem_append] at h ⊢
    exact h.imp (iha v) (ihb v)
  | letChanNew _ _ _ x el s ih | chanNewMid _ _ _ _ x el _ _ s ih =>
    intro v h
    simp only [SK.hlVars] at h
    split at h
    · rcases List.mem_cons.mp h with rfl | h
      · simp [SK.vars]
      · simp [SK.vars, ih v h]
    · simp [SK.vars, ih v h]
  | _ =>
    intro v h
    first
      | (simp [SK.hlVars] at h; done)
      | (rename_i ih; have := ih v h; simp [SK.vars, this])

theorem wrapK_noMid (k : SK) : ∀ (ps : List (PMode × Ty)) (b i : Nat), (SK.wrapK ps b i k).noMid ↔ k.noMid
  | [], _, _ => Iff.rfl
  | (.inp, _) :: ps, b, i | (.sink, _) :: ps, b, i | (.inout _, _) :: ps, b, i => wrapK_noMid k ps b (i + 1)

theorem wrapK_calls {S R hl : List Var} (k : SK) : ∀ (ps : List (PMode × Ty)) (b i : Nat),
    (SK.wrapK ps b i k).callsHlB P S R own hl = k.callsHlB P S R own hl
  | [], _, _ => rfl
  | (.inp, _) :: ps, b, i | (.sink, _) :: ps, b, i | (.inout _, _) :: ps, b, i => wrapK_calls k ps b (i + 1)

theorem backK_calls {S R : List Var} : ∀ (l : List (Var × Var)) {k : SK}, k.callsHlB P S R own [] = true →
    (∀ q ∈ l, q.1 ≠ q.2 ∧ own q.1 = own q.2 ∧ q.1 ∉ k.hlVars ∧ q.2 ∉ k.hlVars) →
    (SK.backK l k).callsHlB P S R own [] = true
  | [], _, h, _ => h
  | (a, p) :: l, k, h, hl => by
    obtain ⟨h1, h2, h3, h4⟩ := hl (a, p) List.mem_cons_self
    simp only at h1 h2 h3 h4
    refine backK_calls l ?_ fun q hq => by
      simpa [SK.hlVars] using hl q (List.mem_cons_of_mem _ hq)
    simp only [SK.callsHlB, h, h2, SK.vars, Bool.true_and, Bool.and_eq_true, bne_iff_ne, ne_eq, beq_self_eq_true,
      List.all_eq_true, Bool.not_eq_true', List.contains_eq_mem, List.not_mem_nil, decide_false, Bool.not_false, and_true]
    refine ⟨h1, fun v hv => ?_⟩
    simp only [List.mem_cons, List.not_mem_nil, or_false, decide_eq_false_iff_not, not_or]
    exact ⟨fun e => h3 (e ▸ hv), fun e => h4 (e ▸ hv)⟩

/-- The calls' check asks of the frame's slots only at the body's own. -/
theorem calls_congrS {S S' R : List Var} : ∀ {k : SK} {hl : List Var}, k.noMid →
    (∀ v ∈ k.vars, v ∈ S' → v ∈ S) → k.callsHlB P S R own hl = true → k.callsHlB P S' R own hl = true := by
  have hin : ∀ {ps : List (PMode × Ty)} {args : List Var} {a : Var}, a ∈ inoutArgsK ps args → a ∈ args := by
    intro ps
    induction ps with
    | nil => intro args a h; simp [inoutArgsK] at h
    | cons p ps ih =>
      intro args a h
      rcases p with ⟨_ | _ | _, _⟩ <;> cases args with
      | nil => simp [inoutArgsK] at h
      | cons b bs =>
        simp only [inoutArgsK] at h
        first
          | exact List.mem_cons_of_mem _ (ih h)
          | (rcases List.mem_cons.mp h with rfl | h
             · exact List.mem_cons_self
             · exact List.mem_cons_of_mem _ (ih h))
  intro k
  induction k with
  | mid | wrapEnd | dtor | chanNewMid | dtorEnd => intro hl hm; simp [SK.noMid] at hm
  | seq a b iha ihb =>
    intro hl hm hS h
    simp only [SK.callsHlB, Bool.and_eq_true] at h ⊢
    exact ⟨⟨iha hm.1 (fun v hv => hS v (List.mem_append_left _ hv)) h.1.1,
      ihb hm.2 (fun v hv => hS v (List.mem_append_right _ hv)) h.1.2⟩, h.2⟩
  | ite _ a b iha ihb =>
    intro hl hm hS h
    simp only [SK.callsHlB, Bool.and_eq_true] at h ⊢
    exact ⟨iha hm.1 (fun v hv => hS v (List.mem_append_left _ hv)) h.1,
      ihb hm.2 (fun v hv => hS v (List.mem_append_right _ hv)) h.2⟩
  | letcall x f args rs k ih =>
    intro hl hm hS h
    simp only [SK.callsHlB, Bool.and_eq_true] at h ⊢
    obtain ⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩ := h
    refine ⟨⟨⟨⟨⟨h1, ?_⟩, h3⟩, h4⟩, h5⟩, ih hm (fun v hv => hS v (by simp [SK.vars, hv])) h6⟩
    cases hP : P[f]? with
    | none => rw [hP] at h2; exact h2
    | some fn =>
      rw [hP] at h2
      simp only [Bool.and_eq_true, List.all_eq_true, Bool.or_eq_true] at h2 ⊢
      refine ⟨⟨h2.1.1, fun a ha => ⟨?_, (h2.1.2 a ha).2⟩⟩, h2.2⟩
      refine (h2.1.2 a ha).1.imp (fun h0 => ?_) id
      simp only [List.contains_eq_mem, Bool.not_eq_true', decide_eq_false_iff_not] at h0 ⊢
      exact fun h' => h0 (hS a (by simp [SK.vars, hin ha]) h')
  | callc x c j σ zs rs k ih =>
    intro hl hm hS h
    simp only [SK.callsHlB, Bool.and_eq_true] at h ⊢
    obtain ⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩ := h
    refine ⟨⟨⟨⟨⟨h1, ?_⟩, h3⟩, h4⟩, h5⟩, ih hm (fun v hv => hS v (by simp [SK.vars, hv])) h6⟩
    cases hP : P[σ]? with
    | none => rw [hP] at h2; exact h2
    | some sig =>
      rw [hP] at h2
      simp only [Bool.and_eq_true, List.all_eq_true, Bool.or_eq_true] at h2 ⊢
      refine ⟨h2.1, fun a ha => ⟨?_, (h2.2 a ha).2⟩⟩
      refine (h2.2 a ha).1.imp (fun h0 => ?_) id
      simp only [List.contains_eq_mem, Bool.not_eq_true', decide_eq_false_iff_not] at h0 ⊢
      exact fun h' => h0 (hS a (by simp [SK.vars, hin ha]) h')
  | _ =>
    intro hl hm hS h
    first
      | exact h
      | (simp only [SK.callsHlB, Bool.and_eq_true] at h ⊢
         first
           | (refine ⟨h.1, ?_⟩; rename_i ih; exact ih hm (fun v hv => hS v (by simp [SK.vars, hv])) h.2)
           | (refine ⟨?_, h.2⟩; rename_i ih; exact ih hm (fun v hv => hS v (by simp [SK.vars, hv])) h.1)
           | (rename_i ih; exact ih hm (fun v hv => hS v (by simp [SK.vars, hv])) h))

/-- A number above every one of the list. -/
theorem lt_foldl_max : ∀ (l : List Nat) (n : Nat), n ≤ l.foldl max n ∧ ∀ x ∈ l, x ≤ l.foldl max n
  | [], n => ⟨Nat.le_refl _, by simp⟩
  | a :: l, n => by
    obtain ⟨h1, h2⟩ := lt_foldl_max l (max n a)
    refine ⟨Nat.le_trans (Nat.le_max_left _ _) h1, fun x hx => ?_⟩
    rcases List.mem_cons.mp hx with rfl | hx
    · exact Nat.le_trans (Nat.le_max_right _ _) h1
    · exact h2 x hx

end D.Tie

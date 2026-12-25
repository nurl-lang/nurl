module

public import C.Elab
public import C.Parts

@[expose] public section

/-!
# The term from the words, in parts (AGORA-1632)

`C.Elab.elabIR` builds a program's term from its words in three steps: the
plan (what the program says as a whole), each function's term, and the end
(the interfaces that follow the functions, the spawn wrappers and the
entry). `segB` checks the terms of a range of the functions and `restB` the
rest, each made from the words again, plan included; `elabLTG_of` joins
them. A certificate of a large program states them as theorems of their
own, so that the kernel holds one part's work at a time.

A function that spawns is left to `restB`: what a spawn wrapper runs is
asked of all of them at once. A program whose term has marked parameters
is checked whole: a mark changes the terms of the functions that call it.
-/

namespace C.Elab

open A2

/-- Does the function spawn? -/
def spawnsB (e : Nat × CoreFn × List (Nat × W) × List Nat) : Bool := e.2.1.body.anyK fun l => (spawnOp l).isSome

/-- The terms of the first `n` functions are `P`'s, but of those that
    spawn. -/
def PiecesTo (gl : Bool) (ls : Lines) (A : List Nat) (cond : Bool) (P : Prog) (n : Nat) : Prop :=
  ∀ p, elabPlan gl ls A cond = some p → ∀ i, i < n → ∀ e, p.items[i]? = some e → spawnsB e = false →
    ∃ f, P[i]? = some f ∧ elabPiece p A e = some (f, [])

/-- The functions `es`, but those that spawn, have the terms `fs`. -/
def segGo (p : Plan) (A : List Nat) : List (Nat × CoreFn × List (Nat × W) × List Nat) → Prog → Bool
  | [], _ => true
  | _ :: _, [] => false
  | e :: es, f :: fs =>
    (match spawnsB e with
      | true => true
      | false => match elabPiece p A e with
        | some (g, []) => fnBeq g f
        | _ => false) && segGo p A es fs

/-- The terms of the `n` functions from place `a` on are `P`'s, but of
    those that spawn. (Irreducible: `elabIs`'s reason.) -/
@[irreducible] def segB (gl : Bool) (ls : Lines) (A : List Nat) (cond : Bool) (P : Prog) (a n : Nat) : Bool :=
  match elabPlan gl ls A cond with
  | none => false
  | some p => segGo p A ((p.items.drop a).take n) (P.drop a)

/-- The functions' terms, the first `n` taken as given (`fs`) but of those
    that spawn, whose terms are compared with the given ones. -/
def restGo (p : Plan) (A : List Nat) : Nat → List (Nat × CoreFn × List (Nat × W) × List Nat) → Prog →
    Option (List (Fn × List (Nat × Nat)))
  | _, [], _ => some []
  | 0, e :: es, fs => match elabPiece p A e with
    | none => none
    | some x => (restGo p A 0 es fs).map (x :: ·)
  | _ + 1, _ :: _, [] => none
  | n + 1, e :: es, f :: fs => match spawnsB e with
    | false => (restGo p A n es fs).map ((f, []) :: ·)
    | true => match elabPiece p A e with
      | none => none
      | some x => match fnBeq x.1 f with
        | true => (restGo p A n es fs).map (x :: ·)
        | false => none

/-- Given the terms of the first `n` functions, `P`'s: the rest of the
    program is `P`'s too, and its globals, spawns and entry are `D`, `thr`,
    `sp`, `e`. (An `n` past the last function, into the interfaces that
    follow them in `P`, gives all the functions.) -/
@[irreducible] def restB (gl : Bool) (ls : Lines) (A : List Nat) (cond : Bool) (P : Prog) (n : Nat)
    (D : List (Nat × Ty)) (thr : Bool) (sp : List Nat) (e : Stmt) : Bool :=
  match elabPlan gl ls A cond with
  | none => false
  | some p => match restGo p A (min n p.items.length) p.items P with
    | none => false
    | some PW => match elabEnd gl p [] PW with
      | none => false
      | some (D', thr', Fs, R, sp', e') =>
        decide (D' = D) && thr' == thr &&
          progBeq (Fs.drop (min n p.items.length) ++ R) (P.drop (min n p.items.length)) && sp' == sp && stmtBeq e' e

theorem PiecesTo.zero {gl : Bool} {ls : Lines} {A : List Nat} {cond : Bool} {P : Prog} :
    PiecesTo gl ls A cond P 0 := fun _ _ _ h => absurd h (Nat.not_lt_zero _)

theorem segGo_at {p : Plan} {A : List Nat} : ∀ {es : List (Nat × CoreFn × List (Nat × W) × List Nat)} {fs : Prog},
    segGo p A es fs = true → ∀ (i : Nat) e, es[i]? = some e → spawnsB e = false →
      ∃ f, fs[i]? = some f ∧ elabPiece p A e = some (f, [])
  | [], _, _, _, _, h, _ => by simp at h
  | _ :: _, [], h, _, _, _, _ => by simp [segGo] at h
  | e0 :: es, f0 :: fs, h, i, e, he, hs => by
    simp only [segGo, Bool.and_eq_true] at h
    cases i with
    | zero =>
      simp only [List.getElem?_cons_zero, Option.some.injEq] at he
      subst he
      rw [hs] at h
      refine ⟨f0, rfl, ?_⟩
      have h1 := h.1
      simp only at h1
      split at h1
      · rename_i g hg
        rw [hg, fnBeq_sound _ _ h1]
      · cases h1
    | succ i =>
      simp only [List.getElem?_cons_succ] at he ⊢
      exact segGo_at h.2 i e he hs

/-- The next part. -/
theorem PiecesTo.step {gl : Bool} {ls : Lines} {A : List Nat} {cond : Bool} {P : Prog} {a : Nat}
    (h : PiecesTo gl ls A cond P a) (n : Nat) (hn : segB gl ls A cond P a n = true) :
    PiecesTo gl ls A cond P (a + n) := fun p hp i hi e he hs => by
  rcases Nat.lt_or_ge i a with hlt | hge
  · exact h p hp i hlt e he hs
  · unfold segB at hn
    rw [hp] at hn
    have hat := segGo_at hn (i - a) e (by
      rw [List.getElem?_take_of_lt (by omega), List.getElem?_drop, Nat.add_sub_cancel' hge]; exact he) hs
    rwa [List.getElem?_drop, Nat.add_sub_cancel' hge] at hat

/-- `restGo` is every function's own term, where the given ones are. -/
theorem restGo_eq {p : Plan} {A : List Nat} : ∀ {n : Nat} {es : List (Nat × CoreFn × List (Nat × W) × List Nat)}
    {fs : Prog} {PW : List (Fn × List (Nat × Nat))},
    (∀ i, i < n → ∀ e, es[i]? = some e → spawnsB e = false →
      ∃ f, fs[i]? = some f ∧ elabPiece p A e = some (f, [])) →
    restGo p A n es fs = some PW → es.mapM (elabPiece p A) = some PW ∧
      (n ≤ es.length → (PW.map (·.1)).take n = fs.take n)
  | n, [], fs, PW, _, h => by
    simp only [restGo, Option.some.injEq] at h; subst h
    refine ⟨rfl, fun hn => ?_⟩
    have : n = 0 := by simpa using hn
    subst this; rfl
  | 0, e :: es, fs, PW, _, h => by
    simp only [restGo] at h
    split at h
    · cases h
    · rename_i x hx
      obtain ⟨PW', h', rfl⟩ := Option.map_eq_some_iff.mp h
      have ih := (restGo_eq (n := 0) (fun i hi => absurd hi (Nat.not_lt_zero _)) h').1
      exact ⟨by rw [List.mapM_cons, hx, ih]; rfl, fun _ => rfl⟩
  | n + 1, e :: es, [], PW, _, h => by simp [restGo] at h
  | n + 1, e :: es, f :: fs, PW, hg, h => by
    have hg' : ∀ i, i < n → ∀ e, es[i]? = some e → spawnsB e = false →
        ∃ f, fs[i]? = some f ∧ elabPiece p A e = some (f, []) := fun i hi e' he' hs' => by
      have := hg (i + 1) (Nat.succ_lt_succ hi) e' (by simpa using he') hs'
      simpa using this
    simp only [restGo] at h
    split at h
    · rename_i hs
      obtain ⟨PW', h', rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨ih, ihn⟩ := restGo_eq hg' h'
      obtain ⟨f', hf', hx⟩ := hg 0 (Nat.succ_pos _) e rfl hs
      simp only [List.getElem?_cons_zero, Option.some.injEq] at hf'
      subst hf'
      refine ⟨by rw [List.mapM_cons, hx, ih]; rfl, fun hn => ?_⟩
      rw [List.map_cons, List.take_succ_cons, List.take_succ_cons, ihn (Nat.le_of_succ_le_succ hn)]
    · split at h
      · cases h
      · rename_i x hx
        split at h
        · rename_i hfx
          obtain ⟨PW', h', rfl⟩ := Option.map_eq_some_iff.mp h
          obtain ⟨ih, ihn⟩ := restGo_eq hg' h'
          refine ⟨by rw [List.mapM_cons, hx, ih]; rfl, fun hn => ?_⟩
          rw [List.map_cons, List.take_succ_cons, List.take_succ_cons, ihn (Nat.le_of_succ_le_succ hn),
            fnBeq_sound _ _ hfx]
        · cases h

theorem elabEnd_fns {gl : Bool} {p : Plan} {PW : List (Fn × List (Nat × Nat))} {D : List (Nat × Ty)} {thr : Bool}
    {Fs R : Prog} {sp : List Nat} {e : Stmt} (h : elabEnd gl p [] PW = some (D, thr, Fs, R, sp, e)) :
    Fs = PW.map (·.1) := by
  obtain ⟨tops, items, prog, thr0, cl, stubs⟩ := p
  simp only [elabEnd, Option.bind_eq_bind, Option.bind_eq_some_iff, markP, List.isEmpty_nil] at h
  obtain ⟨_, _, _, _, _, _, F, hF, h⟩ := h
  have hFs : F = Fs := by
    cases gl with
    | true =>
      obtain ⟨_, _, h⟩ := Option.bind_eq_some_iff.mp h
      simp only [Option.pure_def, Option.some.injEq, Prod.mk.injEq] at h
      exact h.2.2.1
    | false =>
      have h := (Option.bind_eq_some_iff (x := some ([] : List (Nat × Ty)))).mp h
      obtain ⟨_, _, h⟩ := h
      simp only [Option.pure_def, Option.some.injEq, Prod.mk.injEq] at h
      exact h.2.2.1
  simp only [Option.some.injEq] at hF
  rw [← hFs, ← hF, List.mapK_eq]

/-- The whole program from its parts. -/
theorem elabLTG_of {gl : Bool} {ls : Lines} {A : List Nat} {cond : Bool} {P : Prog} {n : Nat}
    {D : List (Nat × Ty)} {thr : Bool} {sp : List Nat} {e : Stmt}
    (h : PiecesTo gl ls A cond P n) (hr : restB gl ls A cond P n D thr sp e = true) :
    elabLTG gl ls A cond [] = some (D, thr, P, sp, e) := by
  unfold restB at hr
  unfold elabLTG
  split at hr
  · cases hr
  · rename_i p hp
    split at hr
    · cases hr
    · rename_i PW hPW
      split at hr
      · cases hr
      · rename_i D' thr' Fs R sp' e' hE
        simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at hr
        obtain ⟨⟨⟨⟨hD, ht⟩, hR⟩, hs⟩, he⟩ := hr
        generalize hm : min n p.items.length = m at hPW hR
        obtain ⟨hall, htake⟩ := restGo_eq (fun i hi => h p hp i (by omega)) hPW
        have hP : Fs ++ R = P := by
          have hR := progBeq_sound _ _ hR
          have hF := elabEnd_fns hE
          have htake := htake (by omega)
          rw [← hF] at htake
          calc Fs ++ R = (Fs.take m ++ Fs.drop m) ++ R := by rw [List.take_append_drop]
            _ = P.take m ++ P.drop m := by rw [List.append_assoc, hR, htake]
            _ = P := List.take_append_drop m P
        simp only [hp, hall, hE]
        rw [hD, ht, hs, stmtBeq_sound _ _ he, hP]

/-- `elabIR` from its parts. -/
theorem elabIR_of {ir : IR} {P : Prog} {n : Nat} {e : Stmt} (h : PiecesTo false ir [] false P n)
    (hr : restB false ir [] false P n [] false [] e = true) : elabIR ir = some (P, e) := by
  have := elabLTG_of h hr
  simp only [elabIR, elabL, elabLT, elabLTA, List.isEmpty_nil, Bool.not_true, this]

/-- `elabIRCond` from its parts. -/
theorem elabIRCond_of {ir : IR} {A : List Nat} {P : Prog} {n : Nat} {e : Stmt}
    (h : PiecesTo false ir A true P n) (hr : restB false ir A true P n [] false [] e = true) :
    elabIRCond ir A = some (P, e) := by
  have := elabLTG_of h hr
  simp only [elabIRCond, elabLCond, elabLTA, this]

/-- `elabIR3` from its parts. -/
theorem elabIR3_of {ir : IR} {P : Prog} {n : Nat} {sp : List Nat} {e : Stmt} (h : PiecesTo false ir [] false P n)
    (hr : restB false ir [] false P n [] true sp e = true) : elabIR3 ir = some (P, sp, e) := by
  have := elabLTG_of h hr
  simp only [elabIR3, elabL3, elabLT, elabLTA, List.isEmpty_nil, Bool.not_true, this]

/-- `elabIR3Cond` from its parts. -/
theorem elabIR3Cond_of {ir : IR} {A : List Nat} {P : Prog} {n : Nat} {sp : List Nat} {e : Stmt}
    (h : PiecesTo false ir A true P n) (hr : restB false ir A true P n [] true sp e = true) :
    elabIR3Cond ir A = some (P, sp, e) := by
  have := elabLTG_of h hr
  simp only [elabIR3Cond, elabL3Cond, elabLTA, this]

/-- `elabIRG` from its parts, of a term with no marked parameter. -/
theorem elabIRG_of {ir : IR} {A : List Nat} {cond : Bool} {P : Prog} {n : Nat} {D : List (Nat × Ty)} {thr : Bool}
    {sp : List Nat} {e : Stmt} (h : PiecesTo true ir A cond P n)
    (hr : ((marksOf P).isEmpty && restB true ir A cond P n D thr sp e) = true) :
    elabIRG ir A cond (marksOf P) = some (D, thr, P, sp, e) := by
  simp only [Bool.and_eq_true, List.isEmpty_iff] at hr
  rw [elabIRG, hr.1]
  exact elabLTG_of h hr.2

end C.Elab

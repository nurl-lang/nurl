module

public import C.Caps3
public import C.CertG

@[expose] public section

/-!
# C16 for a program with module globals set at start (AGORA-1639)

`C/Caps3.lean` for a program that runs functions before `main`: the list
`L` must hold each global's `make` too. Then no run of a `make`, on the
store the earlier ones left, and no run of the program from a start the make
phase can end in, names a function outside `L`.
-/

namespace C
open A2

/-- The whole check: the entry statement, each global's `make` and every
    function of `L` name only functions of `L`. -/
def capsOKGB (P : Prog) (D : List (Nat × Ty)) (s : Stmt) (L : List Nat) : Bool :=
  D.all (fun d => decide (d.1 ∈ L)) && capsOKB P s L

theorem capsOKGB_parts {P : Prog} {D : List (Nat × Ty)} {s : Stmt} {L : List Nat} (h : capsOKGB P D s L = true) :
    (∀ d ∈ decls D, d.make ∈ L) ∧ s.fnsIn (· ∈ L) ∧ ProgFns (· ∈ L) P := by
  simp only [capsOKGB, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  refine ⟨fun d hd => ?_, capsOKB_parts h.2⟩
  simp only [decls, List.mem_map] at hd
  obtain ⟨e, he, rfl⟩ := hd
  exact h.1 e he

/-- **`N.cap`'s theorem with globals**: a program with the same functions at
    the indices of `L` has the same runs of every `make`, and, from any start
    `P`'s make phase can end in, the same interleavings of the entry. -/
theorem capsG_runs {P : Prog} {D : List (Nat × Ty)} {s : Stmt} {L : List Nat} (h : capsOKGB P D s L = true) {P' : Prog}
    (hag : ∀ f ∈ L, P'[f]? = P[f]?) (spawn : Nat → Bool) (nv : Nat) (G : A3.Globs) :
    (∀ i d, A3.Made P spawn (decls D) i G → (decls D)[i]? = some d → ∀ C,
      (A3.Reach P spawn (A3.Cfg.start G (A3.makeStmt i d) 1) C ↔ A3.Reach P' spawn (A3.Cfg.start G (A3.makeStmt i d) 1) C)) ∧
    (A3.Made P spawn (decls D) (decls D).length G → ∀ C,
      (A3.Reach P spawn (A3.Cfg.start G s nv) C ↔ A3.Reach P' spawn (A3.Cfg.start G s nv) C)) := by
  obtain ⟨hD, hs, hP⟩ := capsOKGB_parts h
  refine ⟨fun i d hm hd C => ?_, fun hm C => ?_⟩
  · exact A3.reach_agree_iff hP hag
      (cfgFns_start (made_blkFns hP hD hm) (makeStmt_fnsIn (hD d (List.mem_of_getElem? hd))) 1)
  · exact A3.reach_agree_iff hP hag (cfgFns_start (made_blkFns hP hD hm) hs nv)

/-- The make phase itself is the same. -/
theorem capsG_made {P : Prog} {D : List (Nat × Ty)} {s : Stmt} {L : List Nat} (h : capsOKGB P D s L = true) {P' : Prog}
    (hag : ∀ f ∈ L, P'[f]? = P[f]?) (spawn : Nat → Bool) {i : Nat} {G : A3.Globs}
    (hm : A3.Made P spawn (decls D) i G) : A3.Made P' spawn (decls D) i G := by
  obtain ⟨hD, -, hP⟩ := capsOKGB_parts h
  induction hm with
  | nil => exact .nil
  | make hm hd hr hths hst ih =>
    exact .make ih hd (hr.agree hP hag
      (cfgFns_start (made_blkFns hP hD hm) (makeStmt_fnsIn (hD _ (List.mem_of_getElem? hd))) 1)) hths hst

end C

module

public import A3.LockRoot
public import A2.Count

@[expose] public section

/-! A3 — Agora #818: **the claim, in full.**

`A3.claim` concludes memory safety, race freedom and no leak.  Its race
freedom counts a step on a cell (`CellOp`) as a cell's race, and `CellOp` asks
a step inside a check-out of the cell's block to hold an owner's share of the
cell: so it is adequate only if no check-out of a cell's block is without one.
`A3.reach_frame_cellOp` (A3/LockRoot.lean, from `A3.reach_shareKind` and
`A3.reach_frame_cell_owner`) proves that of every configuration a typed start
reaches.  This file puts the two together, as the stated claim
(`ClaimFull`: `A3.claim_full`, and from the program's declarations
`A3.claim_made_full`), on the same premises.

They are stated beside `Claim` and `claim_made`, not in their place, because
of where the proofs sit: `A3.reach_frame_cellOp` rests on the frame
invariants of A3/LockExcl.lean and A3/LockRoot.lean, which build on
A3/Reap.lean and so on `A3.claim`, `A3.claim_made` and the witnesses that use
them. -/

namespace A3
open A2

/-- **The A3 claim, in full** (`ClaimFull`): a program A2 types, whose
    spawned functions take only view-free `sink` parameters, run from a start
    holding its module globals (`GlobsOK`), is memory-safe, race-free and
    leak-free on every interleaving of its threads (`A3.claim`), and its race
    freedom is adequate for cells: every check-out of a cell's block is a
    step on the cell (`CellAdequate`, `A3.reach_frame_cellOp`), so every two
    threads changing one cell's state are a `Race`. -/
theorem claim_full : ClaimFull := by
  intro P spawn G s Δ nv hP hPc hSp hG ht hs hsc hv
  obtain ⟨h1, h2, h3⟩ := claim P spawn G s Δ nv hP hPc hSp hG ht hs hsc hv
  exact ⟨h1, h2, h3, fun C hr i t K k u x b hi hK hc =>
    reach_frame_cellOp hP hPc hSp hG ht hs hsc hv hr hi hK hc⟩

/-- **Every `make`'s run is safe, in full**: `made_safe`, and race freedom
    adequate for cells on it (`CellAdequate`). -/
theorem made_safe_full {P : Prog} {spawn : Nat → Bool} (hP : ProgOK P) (hPc : ProgCodes P)
    (hSp : SpawnOK P spawn) {D : List Decl} (hD : DeclsOK P D) {i : Nat} {G : Globs}
    (h : Made P spawn D i G) {d : Decl} (hd : D[i]? = some d) :
    MemorySafe P spawn (Cfg.start G (makeStmt i d) 1) ∧ RaceFree P spawn (Cfg.start G (makeStmt i d) 1) ∧
      CellAdequate P spawn (Cfg.start G (makeStmt i d) 1) := by
  obtain ⟨Δ, ht⟩ := makeStmt_typed hP hD hd
  have hc := claim_full P spawn G (makeStmt i d) Δ 1 hP hPc hSp (made_ok hP hPc hSp hD h).1 ht rfl trivial
    (makeStmt_vars i d)
  exact ⟨hc.1, hc.2.1, hc.2.2.2⟩

/-- **A3.6, the claim from the program's declarations, in full**
    (`A3.claim_made`, with `CellAdequate`): a program A2 types, whose globals
    are declared with `make`s of no parameter and synchronising types
    (`DeclsOK`) and read at their declared types (`ProgGlobs`):
    - every `make`'s run before `main` is memory-safe and race-free, its race
      freedom adequate for cells;
    - once every global is made (`Made`), the program run from that start is
      memory-safe, race-free and leaves only what the globals reach, its race
      freedom adequate for cells (`A3.claim_full`, with `GlobsOK` derived),
      and no thread's read of a global ever panics (`EvalR.globP` is never
      taken). -/
theorem claim_made_full (P : Prog) (spawn : Nat → Bool) (D : List Decl) (s : Stmt) (Δ : Ctx) (nv : Nat)
    (hP : ProgOK P) (hPc : ProgCodes P) (hSp : SpawnOK P spawn) (hD : DeclsOK P D)
    (hPG : ProgGlobs P (declTy D))
    (ht : StmtT P .none (fun _ => none) [] s Δ) (hs : s.src = true) (hsc : s.codesOK P) (hsg : s.globsAt (declTy D))
    (hv : ∀ v ∈ s.vars, v < nv) :
    (∀ i G d, Made P spawn D i G → D[i]? = some d →
      MemorySafe P spawn (Cfg.start G (makeStmt i d) 1) ∧ RaceFree P spawn (Cfg.start G (makeStmt i d) 1) ∧
        CellAdequate P spawn (Cfg.start G (makeStmt i d) 1)) ∧
    ∀ G, Made P spawn D D.length G →
      MemorySafe P spawn (Cfg.start G s nv) ∧ RaceFree P spawn (Cfg.start G s nv) ∧
      NoLeak P spawn (Cfg.start G s nv) ∧ CellAdequate P spawn (Cfg.start G s nv) ∧
      ∀ C, Reach P spawn (Cfg.start G s nv) C →
        ∀ th ∈ C.ths, ∀ g t, NextRhs th.s (.glob g t) → ¬ EvalR (C.view th) (.glob g t) .panic := by
  refine ⟨fun i G d h hd => made_safe_full hP hPc hSp hD h hd, fun G h => ?_⟩
  obtain ⟨hG, hGa⟩ := made_globsAt hP hPc hSp hD h
  obtain ⟨h1, h2, h3, h4⟩ := claim_full P spawn G s Δ nv hP hPc hSp hG ht hs hsc hv
  exact ⟨h1, h2, h3, h4, fun C hr => Reach.glob_typed hPG hsg hGa hr⟩

/-! ### AGORA-1158 (S3): what is left is what the counts hold -/

/-- A share the runtime counts holds block `k`: one in a thread's owned
    slot, in a module global, or in a block's payload. -/
def Cfg.Counted (C : Cfg) (k : Nat) : Prop :=
  (∃ (j : Nat) (t : Thread) (x : Var) (T : Val), C.ths[j]? = some t ∧ t.st x = some ⟨true, some T⟩ ∧ ShareIn k T) ∨
    (∃ g v, C.gl g = some v ∧ ShareIn k v) ∨
    ∃ k' bl p, C.blk k' = some bl ∧ bl.pay = some p ∧ ShareIn k p

/-- **AGORA-1158 (S3): every block of a configuration that keeps the
    invariant is held by a share the runtime counts, or is a literal's**:
    the invariant has every block reached from the configuration's roots,
    and the sweep's last edge into a block is a counted share or a view of
    a literal's text (`A2.Reached.held`).  So the model frees a block when
    the runtime's count of it drops to zero, and keeps no other. -/
theorem CInv.counted {P : Prog} {C : Cfg} (h : CInv P C) {k : Nat} {bl : Blk} (hk : C.blk k = some bl) :
    C.Counted k ∨ bl.kind = .static := by
  obtain ⟨_, _, hr⟩ := h
  rcases (hr k bl hk).held with ⟨v, hv, hs⟩ | h | ⟨bl', hk', hst⟩
  · rcases hv with ⟨j, t, hj, x, sl, hx, hro⟩ | ⟨g, hg⟩
    · rcases hro with rfl | ⟨w, d, o, l, rfl, rfl, _⟩
      · exact .inl (.inl ⟨j, t, x, v, hj, hx, hs⟩)
      · exact absurd hs ShareIn.not_view
    · exact .inl (.inr (.inl ⟨g, v, hg, hs⟩))
  · exact .inl (.inr (.inr h))
  · rw [hk] at hk'; cases hk'; exact .inr hst

/-- **AGORA-1158 (S3), on every interleaving**: in every configuration a
    typed start reaches, every block is held by a share the runtime counts,
    or is a `static` literal's. -/
theorem reach_counted {P : Prog} {spawn : Nat → Bool} {G : Globs} {s : Stmt} {Δ : Ctx} {nv : Nat}
    (hP : ProgOK P) (hPc : ProgCodes P) (hSp : SpawnOK P spawn) (hG : GlobsOK P G)
    (ht : StmtT P .none (fun _ => none) [] s Δ) (hs : s.src = true) (hsc : s.codesOK P)
    (hv : ∀ v ∈ s.vars, v < nv) {C : Cfg} (hr : Reach P spawn (Cfg.start G s nv) C) {k : Nat} {bl : Blk}
    (hk : C.blk k = some bl) : C.Counted k ∨ bl.kind = .static :=
  (reach_inv hP hPc hSp hG ht hs hsc hv hr).1.counted hk

/-- A thread's step keeps every thread: its reaps rewrite its own entry. -/
theorem CSettle.ths_len {P : Prog} {i : Nat} {C C' : Cfg} (h : CSettle P i C C') :
    C'.ths.length = C.ths.length := by
  induction h with
  | done _ => rfl
  | reap _ _ _ _ ih => rw [ih]; simp [Cfg.put]

theorem TStep.ths_len {P : Prog} {spawn : Nat → Bool} {C C' : Cfg} (h : TStep P spawn C C') :
    C.ths.length ≤ C'.ths.length := by
  cases h with
  | thread _ _ _ hse => rw [hse.ths_len]; simp [Cfg.put]
  | spawn => simp
  | spawnFail => simp

theorem Reach.ths_len {P : Prog} {spawn : Nat → Bool} {C C' : Cfg} (h : Reach P spawn C C') :
    C.ths.length ≤ C'.ths.length := by
  induction h with
  | refl => exact Nat.le_refl _
  | step hst _ ih => exact Nat.le_trans hst.ths_len ih

theorem sub_arc_eq {n : Val} {k : Nat} {p : Val} (h : Sub n (.arc k p)) : n = .arc k p := by
  cases h; rfl

/-- What a global holds a share of is a block of the store: a global is a
    share of its own block (`GlobFits`). -/
theorem globFits_blk {B : Nat → Option Blk} {t : Ty} {v : Val} (h : GlobFits B t v) {k : Nat}
    (hs : ShareIn k v) : ∃ bl, B k = some bl := by
  rcases h with ⟨u, k', o, _, rfl, hk⟩ | ⟨u, k', p, _, rfl, hb⟩
  · rcases hs with ⟨q, hq⟩ | hq
    · have := hq.lk_eq; cases q <;> cases this; exact ⟨_, hk⟩
    · cases hq.lk_eq
  · have hk : ∃ bl, B k' = some bl := by
      rcases hb with ⟨_, hb⟩ | ⟨_, _, _, _, _, hb⟩ <;> exact ⟨_, hb⟩
    rcases hs with ⟨q, hq⟩ | hq
    · have := sub_arc_eq hq; cases q <;> cases this; exact hk
    · cases sub_arc_eq hq

/-- **Every share the runtime counts names a block of the configuration**:
    a thread's owned slot's and a payload's by the thread's invariant
    (`A2.MInv.counted_blk`, which needs a thread), a global's by its fit. -/
theorem CInv.counted_blk {P : Prog} {C : Cfg} (h : CInv P C) (hne : C.ths ≠ [])
    (hgl : ∀ g v, C.gl g = some v → ∃ t, GlobFits C.blk t v) {k : Nat} (hc : C.Counted k) :
    ∃ bl, C.blk k = some bl := by
  obtain ⟨ps, hp, _⟩ := h
  have hmi : ∀ (j : Nat) (t : Thread), C.ths[j]? = some t →
      ∃ (m : Mem) (Γ : Ctx), MInv m Γ ∧ m.st = t.st ∧ m.blk = C.blk := by
    intro j t hj
    obtain ⟨a, ha⟩ := part_of hp.len hj
    obtain ⟨Γ, F, Δ, _, hi, _⟩ := (hp.ok j t a hj ha).1
    exact ⟨_, Γ, hi.toMInv, rfl, rfl⟩
  rcases hc with ⟨j, t, x, T, hj, hx, hs⟩ | ⟨g, v, hg, hs⟩ | ⟨k', bl, p, hk, hpay, hs⟩
  · obtain ⟨m, Γ, hi, hst, hb⟩ := hmi j t hj
    rw [← hb]
    exact hi.counted_blk (.inl ⟨x, T, by rw [hst]; exact hx, hs⟩)
  · obtain ⟨t, hf⟩ := hgl g v hg
    exact globFits_blk hf hs
  · obtain ⟨t, ht⟩ : ∃ t, C.ths[0]? = some t := by
      cases hths : C.ths with
      | nil => exact absurd hths hne
      | cons t _ => exact ⟨t, rfl⟩
    obtain ⟨m, Γ, hi, _, hb⟩ := hmi 0 t ht
    rw [← hb]
    exact hi.counted_blk (.inr ⟨k', bl, p, by rw [hb]; exact hk, hpay, hs⟩)

/-- **AGORA-1077, item 1, on every interleaving: a block is in the store
    exactly when a share the runtime counts holds it, or it is a `static`
    literal's.**  So the model frees a counted block exactly when its count
    reaches zero, as the runtime does (outside a cycle of shares, which
    nurlc refuses: `formal/CLAIM.md`, "Cycles"). -/
theorem reach_count_iff {P : Prog} {spawn : Nat → Bool} {G : Globs} {s : Stmt} {Δ : Ctx} {nv : Nat}
    (hP : ProgOK P) (hPc : ProgCodes P) (hSp : SpawnOK P spawn) (hG : GlobsOK P G)
    (ht : StmtT P .none (fun _ => none) [] s Δ) (hs : s.src = true) (hsc : s.codesOK P)
    (hv : ∀ v ∈ s.vars, v < nv) {C : Cfg} (hr : Reach P spawn (Cfg.start G s nv) C) (k : Nat) :
    (∃ bl, C.blk k = some bl) ↔ C.Counted k ∨ ∃ bl, C.blk k = some bl ∧ bl.kind = .static := by
  have hinv := (reach_inv hP hPc hSp hG ht hs hsc hv hr).1
  constructor
  · rintro ⟨bl, hk⟩
    rcases reach_counted hP hPc hSp hG ht hs hsc hv hr hk with h | h
    · exact .inl h
    · exact .inr ⟨bl, hk, h⟩
  · rintro (h | ⟨bl, hk, _⟩)
    · refine hinv.counted_blk ?_ ?_ h
      · intro hn
        have := hr.ths_len
        rw [hn] at this
        simp [Cfg.start] at this
      · intro g v hg
        have hg0 : G.gl g = some v := by
          have hgl : C.gl = G.gl := Reach.gl hr
          rw [← hgl]; exact hg
        obtain ⟨t, _, _, hf⟩ := hG.sync g v hg0
        exact ⟨t, (hr.globFits (C := Cfg.start G s nv) hg0 hf).2⟩
    · exact ⟨bl, hk⟩

end A3

module

public import D.Path

@[expose] public section

/-!
# An unconditional release runs on a set flag (AGORA-1130, step 2c-iv)

The checker takes `dropForce s` only on a slot it knows owns a live block
(`stepAbs`: the slot's abstract state is `live g`), and its invariant ties that
state to the concrete one: a `live` slot's drop flag is set (`SlotAgrees`). So
on every finite execution of an accepted graph, each `dropForce` runs where the
slot's flag is set, where the flag-reading `drop` would free the same block.

`runJCPreF` is `runJCPre` that also asks this at every `dropForce`;
`checkCFG_prefix_flags` is `checkCFG_prefix_sound` for it. D/Shadow.lean uses
it to read the emitted graph's `dropForce` at a scope end against the ideal
lowering's `drop`.
-/

namespace D

/-- At a `dropForce`, the slot's flag is set; any other operation passes. -/
def forceOK (st : JState) : JOp → Bool
  | .dropForce s => st.fr.flg s
  | _ => true

/-- `runJCPre` that also asks, at every `dropForce`, that the slot's flag is
    set. -/
def runJCPreF : List JOp → JState → Bool
  | [], _ => true
  | o :: os, st =>
    forceOK st o &&
    match stepJC st o with
    | some st' => runJCPreF os st'
    | none => false

/-- **The checker's `dropForce` is on a set flag**: where the abstract step
    takes it, the invariant gives the slot's flag. -/
theorem stepAbs_dropForce_flag {abs abs' : Abs} {st : JState} {s : Slot}
    (hi : AbsInv abs st) (hs : stepAbs abs (.dropForce s) = some abs') : st.fr.flg s = true := by
  simp only [stepAbs] at hs
  split at hs
  · rename_i g hg
    obtain ⟨_, _, _, hf⟩ := hi.slots s (.live g) hg
    exact hf
  · cases hs

/-- `stepBlock_pre` for `runJCPreF`. -/
theorem stepBlock_preF {os : List JOp} {abs abs' : Abs} {st : JState}
    (hi : AbsInv abs st) (hs : stepBlock os abs = some abs') :
    (∀ pre, pre <+: os → runJCPreF pre st = true) ∧
    (∀ rest, (∀ st', AbsInv abs' st' → runJCPreF rest st' = true) →
      runJCPreF (os ++ rest) st = true) := by
  induction os generalizing abs st with
  | nil =>
    simp only [stepBlock, Option.some.injEq] at hs; subst hs
    refine ⟨fun pre hp => ?_, fun rest hrest => hrest st hi⟩
    rw [List.prefix_nil.mp hp]; rfl
  | cons o os ih =>
    simp only [stepBlock] at hs
    cases h1 : stepAbs abs o with
    | none => simp [h1] at hs
    | some abs1 =>
      simp only [h1] at hs
      obtain ⟨st1, hsc, ⟨hi1⟩⟩ := stepAbs_sound hi h1
      obtain ⟨ihp, ihr⟩ := ih hi1 hs
      have hflag : forceOK st o = true := by
        cases o with
        | dropForce s => exact stepAbs_dropForce_flag hi h1
        | _ => rfl
      refine ⟨fun pre hp => ?_, fun rest hrest => ?_⟩
      · cases pre with
        | nil => rfl
        | cons p ps =>
          obtain ⟨rfl, hps⟩ := List.cons_prefix_cons.mp hp
          simp only [runJCPreF, hsc]
          rw [hflag, Bool.true_and]
          exact ihp ps hps
      · simp only [List.cons_append, runJCPreF, hsc]
        rw [hflag, Bool.true_and]
        exact ihr rest hrest

/-- **Prefix safety with set flags**: `checkCFG_prefix_sound`, and every
    `dropForce` of a finite execution runs on a set flag. -/
theorem checkCFG_prefix_flags (n : Nat) (cfg : CFG) (invs : List Abs)
    (h : checkCFG n cfg invs = true) :
    ∀ ops, PathPre cfg 0 ops → runJCPreF ops JState.init = true := by
  obtain ⟨⟨inv0, h0, hsub0⟩, hblks⟩ := checkCFG_blocks h
  suffices key : ∀ {i : Nat} {ops : List JOp}, PathPre cfg i ops →
      ∀ {inv : Abs} {st : JState}, invs[i]? = some inv → AbsInv inv st →
        runJCPreF ops st = true from
    fun ops hp => key hp h0 (subAbs_sound (absInv_init n) hsub0)
  intro i ops hp
  induction hp with
  | @stop i blk pre hci hpre =>
    intro inv st hinv hi
    obtain ⟨blk', inv', post, hci', hinv', hsb, _, _⟩ :=
      hblks i (List.getElem?_eq_some_iff.mp hci).1
    rw [hci] at hci'; cases hci'
    rw [hinv] at hinv'; cases hinv'
    exact (stepBlock_preF hi hsb).1 pre hpre
  | @edge i j blk rest hci hj _ ih =>
    intro inv st hinv hi
    obtain ⟨blk', inv', post, hci', hinv', hsb, _, hsucc⟩ :=
      hblks i (List.getElem?_eq_some_iff.mp hci).1
    rw [hci] at hci'; cases hci'
    rw [hinv] at hinv'; cases hinv'
    obtain ⟨invJ, hinvJ, hsub⟩ := hsucc j hj
    exact (stepBlock_preF hi hsb).2 rest (fun st' hi' => ih hinvJ (subAbs_sound hi' hsub))

/-- `checkCFG_prefix_flags` for every function of a program's certificate. -/
theorem checkCFGs_prefix_flags (fns : List FnCFG) (h : checkCFGs fns = true) :
    ∀ f ∈ fns, ∀ ops, PathPre f.cfg 0 ops → runJCPreF ops JState.init = true := by
  intro f hf ops hp
  unfold checkCFGs at h
  exact checkCFG_prefix_flags f.slots f.cfg f.invs
    (checkCFGF_eq _ _ _ ▸ List.all_eq_true.mp h f hf) ops hp

end D

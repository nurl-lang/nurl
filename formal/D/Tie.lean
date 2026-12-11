module

public import A2.Semantics
public import D.Drops
public import D.Path

@[expose] public section

/-!
# D4: Tying D2/D3's path model to A2's semantics (AGORA-1017)

This module relates A2's operational semantics (`formal/A2/Semantics.lean`)
for the local frame of one function to D2/D3's path model (`D.Drops`,
`D.Path`), one operation at a time: from a frame related to an A2 store
(`FrameRel`), an A2 step that releases values at a scope end, at an early
exit (`exit n`, early `^`), at an overwrite by a fresh allocation
(`assign x (.new t)`), at an explicit `free`, or that moves (`letv` of
`.var` into a fresh slot, `sink` handover) is matched by one fixed sequence
of path operations (its stores, flag updates and `__dropif` calls), after
which the two are related again: `FrameRel` of the A2 store the step
leaves and the frame the sequence leaves.  That is a relation, not an
equality of stores: it says which slots own which live blocks and which
are not owners (after `free x` A2's slot is `⟨true, none⟩`, which the
frame sees as "not an owner", as it would a removed slot).

A panic is stated apart, and of less.  For a panic unwinding through
active scopes, from a related frame whose journal is assumed accepted
(`tie_panic_accepted`: the journal's registrations, `jpush`, have no lemma
here) and whose unwound scopes are assumed to hold every slot of the frame
that is flagged as an owner (its premise `hxsCov`: an owning slot outside
the scopes A2 unwinds is not dropped by the unwinding, and neither the
relation nor the journal's acceptance says there is none), the drain of
the journal succeeds and A2's unwinding frees every address the frame's
live blocks own.  No frame after the drain is given
and no `FrameRel` of one is concluded: the two release the same blocks,
and their order is not compared.

What it does not prove (AGORA-1072): a simulation of a function.  The
lemmas are not composed with a function's graph: no theorem here has both
`FrameRel` and `D.checkCFG` in its statement, `FrameRel` is established for
the empty frame and two hand-built witnesses, and it does not hold after
the register copies the extractor emits (`D/TieReg.lean` relates the frame
with its registers wiped, `FrameRelR`, and keeps it through each op shape
the extractor emits: loads, `sink` handovers and releases through a register,
lent parameter blocks, and the panic journal; AGORA-1079, step 1).  That an accepted graph's runs are
its A2 body's frame semantics is the extractor's, trusted.

## Covered A2 constructs

Within a single function frame whose local slots are `S : List A2.Var`:
- `letv x (.new t) s` (fresh owned allocation → `D.Op.new x`);
- `letv x r s` with `o = false` (`expr`, `borrow`, `view`, `slit`, `copy` →
  `D.Op.put x`);
- `letv x (.var y) s` moving an owned local `y` (`EvalR.moveOwn` →
  `[D.Op.copy x y, D.Op.off y]`);
- `assign x (.new t)` (overwrite with `DropSlot` of `x`'s old value + a fresh
  allocation → `[D.Op.drop x, D.Op.off x, D.Op.new x]`). An overwrite whose
  right-hand side is unowned or a `.var y` move is not stated here;
- `free x` (`Step.free` → `[D.Op.drop x, D.Op.off x]`);
- `scope x .skip` (`Step.scopeSkip` / `DropSlot` → `[D.Op.drop x, D.Op.off x]`);
- `block s` / `exit n` (`A2.ExitAt` / `Step.blockExit`, covering `break`,
  `continue`, and early `^`: unwinding plain scopes innermost-first →
  `(exitScopes e).flatMap (fun x => [.drop x, .off x])`);
- `panic` unwinding through active scopes (`Step.scopeP` innermost-first →
  `D.drainJ fr jr live` on the panic journal): `tie_panic_journal` drains the
  scope stack, `tie_panic_accepted` the journal D3 accepted; both release
  exactly the frame's live blocks, and the order of the release is not part
  of the claim (the blocks are distinct, so it cannot cause a double free);
- `sink` handover to a callee or caller (`TakeVal.own` / `BindParams.sink` →
  `D.Op.clr x`, `tie_sink_handover`; and D3's `JOp.sink x`, which leaves the
  flag set, `tie_sink_jop`, for `sink x; off x`: the frame after the `off` is
  A2's exactly. A continuation that keeps the stale flag is D3's own, not
  related to A2 here).

## Constructs left out (today's `unsupported` in phase D)

- Per-call ownership answers (`__nurl_clear_if` / `__nurl_hown*` with dynamic
  key not known statically);
- Captures by pointer (`callc` / `callcE` writing another frame's slot);
- `inout` slots of another frame (checked in the caller's frame);
- Destructor frames running arbitrary user code (`scopeD` / `letd`) and lock
  check-outs (`withLock` / `scopeL`).
-/

namespace D.Tie

open A2

/-! ## Helper: `A2.Frees` clears exactly `Val.ids` -/

/-- Clearing a list of addresses from an allocation map. -/
def clearIds (a : Nat → Bool) : List Nat → (Nat → Bool)
  | [] => a
  | i :: is => clearIds (A2.upd a i false) is

theorem clearIds_append (a : Nat → Bool) (xs ys : List Nat) :
    clearIds a (xs ++ ys) = clearIds (clearIds a xs) ys := by
  induction xs generalizing a with
  | nil => rfl
  | cons x xs ih => exact ih (A2.upd a x false)

theorem clearIds_apply (a : Nat → Bool) (xs : List Nat) (j : Nat) :
    clearIds a xs j = (a j && !(xs.contains j)) := by
  induction xs generalizing a with
  | nil => simp [clearIds]
  | cons x xs ih =>
    simp only [clearIds, ih, List.contains_cons]
    by_cases h : j = x
    · subst h; simp [A2.upd]
    · have hne : (j == x) = false := beq_false_of_ne h
      simp [A2.upd, h, hne]

mutual
private theorem frees_eq_clearIds_val {a a' : Nat → Bool} {v : Val} (h : A2.Frees a v a') :
    a' = clearIds a v.ids ∧ (∀ i ∈ v.ids, a i = true) ∧ v.ids.Nodup := by
  cases h with
  | int => exact ⟨rfl, (fun _ h => by cases h), List.nodup_nil⟩
  | view => exact ⟨rfl, (fun _ h => by cases h), List.nodup_nil⟩
  | arc => exact ⟨rfl, (fun _ h => by cases h), List.nodup_nil⟩
  | lk => exact ⟨rfl, (fun _ h => by cases h), List.nodup_nil⟩
  | cell => exact ⟨rfl, (fun _ h => by cases h), List.nodup_nil⟩
  | node hc hd hrest =>
    rename_i t c d es
    obtain ⟨heq, hall, hnd⟩ := frees_eq_clearIds_list hrest
    have hdc : d ≠ c := by
      intro h; subst h; simp [A2.upd] at hd
    have hcNotEs : c ∉ A2.idsL es := fun hm => by
      have := hall c hm; simp [A2.upd] at this
    have hdNotEs : d ∉ A2.idsL es := fun hm => by
      have := hall d hm; simp [A2.upd] at this
    refine ⟨by simpa [Val.ids, clearIds] using heq, ?_, ?_⟩
    · intro i hi
      simp only [Val.ids, List.mem_cons] at hi
      rcases hi with rfl | rfl | hi
      · exact hc
      · simpa [A2.upd, hdc] using hd
      · have h1 := hall i hi
        have hic : i ≠ c := fun h => hcNotEs (h ▸ hi)
        have hid : i ≠ d := fun h => hdNotEs (h ▸ hi)
        simpa [A2.upd, hic, hid] using h1
    · simp only [Val.ids]
      refine List.nodup_cons.mpr ⟨?_, List.nodup_cons.mpr ⟨hdNotEs, hnd⟩⟩
      intro hm; rcases List.mem_cons.mp hm with heq' | hm
      · exact hdc heq'.symm
      · exact hcNotEs hm
  | pair h1 h2 =>
    obtain ⟨heq1, hall1, hnd1⟩ := frees_eq_clearIds_val h1
    obtain ⟨heq2, hall2, hnd2⟩ := frees_eq_clearIds_val h2
    refine ⟨by rw [heq2, heq1, Val.ids, clearIds_append], ?_, ?_⟩
    · intro i hi
      simp only [Val.ids, List.mem_append] at hi
      rcases hi with hi | hi
      · exact hall1 i hi
      · have h3 := hall2 i hi
        rw [heq1, clearIds_apply] at h3
        exact (Bool.and_eq_true _ _ |>.mp h3).1
    · rw [Val.ids, List.nodup_append]
      refine ⟨hnd1, hnd2, fun i hi1 j hi2 heq => ?_⟩
      subst heq
      have h3 := hall2 i hi2
      rw [heq1, clearIds_apply] at h3
      have hnc := (Bool.and_eq_true _ _ |>.mp h3).2
      simp at hnc
      exact hnc hi1
  | inl h1 => simpa [Val.ids] using frees_eq_clearIds_val h1
  | inr h1 => simpa [Val.ids] using frees_eq_clearIds_val h1
  | pkg h1 => simpa [Val.ids] using frees_eq_clearIds_val h1

private theorem frees_eq_clearIds_list {a a' : Nat → Bool} {es : List Val} (h : A2.FreesL a es a') :
    a' = clearIds a (A2.idsL es) ∧ (∀ i ∈ A2.idsL es, a i = true) ∧ (A2.idsL es).Nodup := by
  cases h with
  | nil => exact ⟨rfl, (fun _ h => by cases h), List.nodup_nil⟩
  | cons h1 h2 =>
    obtain ⟨heq1, hall1, hnd1⟩ := frees_eq_clearIds_val h1
    obtain ⟨heq2, hall2, hnd2⟩ := frees_eq_clearIds_list h2
    refine ⟨by rw [heq2, heq1, A2.idsL, clearIds_append], ?_, ?_⟩
    · intro i hi
      simp only [A2.idsL, List.mem_append] at hi
      rcases hi with hi | hi
      · exact hall1 i hi
      · have h3 := hall2 i hi
        rw [heq1, clearIds_apply] at h3
        exact (Bool.and_eq_true _ _ |>.mp h3).1
    · rw [A2.idsL, List.nodup_append]
      refine ⟨hnd1, hnd2, fun i hi1 j hi2 heq => ?_⟩
      subst heq
      have h3 := hall2 i hi2
      rw [heq1, clearIds_apply] at h3
      have hnc := (Bool.and_eq_true _ _ |>.mp h3).2
      simp at hnc
      exact hnc hi1
end

/-- Every `A2.Frees a v a'` (and `A2.FreesL a es a'`) equals `clearIds a v.ids`,
    with every address in `v.ids` live before and `v.ids.Nodup`. -/
theorem frees_eq_clearIds :
    (∀ {a a' : Nat → Bool} {v : Val}, A2.Frees a v a' →
      a' = clearIds a v.ids ∧ (∀ i ∈ v.ids, a i = true) ∧ v.ids.Nodup) ∧
    (∀ {a a' : Nat → Bool} {es : List Val}, A2.FreesL a es a' →
      a' = clearIds a (A2.idsL es) ∧ (∀ i ∈ A2.idsL es, a i = true) ∧ (A2.idsL es).Nodup) :=
  ⟨frees_eq_clearIds_val, frees_eq_clearIds_list⟩

/-! ## Simulation relation between an A2 frame and a D concrete frame -/

/-- `FrameRel S m fr live ownMap`: relates an A2 memory `m` (restricted to the
    local slots `S` of one function frame) to a D2/D3 concrete frame `(fr, live)`.
    - Every live D block `b ∈ live` represents a disjoint set `ownMap b` of live
      A2 heap addresses (`< m.nid`).
    - Every owned A2 slot `x ∈ S` (`m.st x = some ⟨true, some v⟩`) either holds a
      heapless value (`v.ids = []`) with `fr.flg x = false`, or has `fr.flg x = true`
      and holds a live D block `b ∈ live` with `ownMap b = v.ids`.
    - Every non-owned A2 slot `x ∈ S` (moved `⟨true, none⟩`, borrowed `⟨false, _⟩`,
      or out of scope `none`) has `fr.flg x = false`.
    - Every live D block `b ∈ live` is owned by a unique slot `x ∈ S` with `fr.flg x = true`. -/
structure FrameRel (S : List Var) (m : Mem) (fr : D.Fr) (live : List Nat)
    (ownMap : Nat → List Nat) : Prop where
  nodup : live.Nodup
  liveMade : ∀ b ∈ live, b < fr.next
  valMade : ∀ s b, fr.val s = some b → b < fr.next
  outside : ∀ x, x ∉ S → fr.val x = none ∧ fr.flg x = false
  addrLive : ∀ b ∈ live, ∀ i ∈ ownMap b, m.alloc i = true ∧ i < m.nid
  addrDisj : ∀ b1 ∈ live, ∀ b2 ∈ live, b1 ≠ b2 → ∀ i ∈ ownMap b1, i ∉ ownMap b2
  ownIff : ∀ x ∈ S,
    match m.st x with
    | some ⟨true, some v⟩ =>
      (v.ids = [] ∧ fr.flg x = false) ∨
      ∃ b ∈ live, fr.val x = some b ∧ fr.flg x = true ∧ ownMap b = v.ids
    | _ => fr.flg x = false
  held : ∀ b ∈ live, ∃ x ∈ S, ∃ v, m.st x = some ⟨true, some v⟩ ∧
    fr.val x = some b ∧ fr.flg x = true ∧ ownMap b = v.ids
  uniqOwner : ∀ x y b, x ∈ S → y ∈ S → b ∈ live →
    fr.val x = some b → fr.flg x = true → fr.val y = some b → fr.flg y = true → x = y

/-- An empty A2 store relates to `D.Fr.init` with no live blocks. -/
theorem frameRel_empty (S : List Var) (nv : Nat) :
    FrameRel S ⟨fun _ => false, 0, nv, fun _ => none, fun _ => none, fun _ => none, fun _ => false⟩
      D.Fr.init [] (fun _ => []) where
  nodup := List.nodup_nil
  liveMade := fun _ h => by cases h
  valMade := fun _ _ h => by simp [D.Fr.init] at h
  outside := fun _ _ => ⟨rfl, rfl⟩
  addrLive := fun _ h => by cases h
  addrDisj := fun _ h => by cases h
  ownIff := fun _ _ => rfl
  held := fun _ h => by cases h
  uniqOwner := fun _ _ _ _ _ h => by cases h

/-- Executing a list of `D.Op`s step by step on `(fr, live)`. -/
def runOpsC : List D.Op → D.Fr → List Nat → Option (D.Fr × List Nat)
  | [], fr, live => some (fr, live)
  | o :: os, fr, live =>
    match D.stepC fr live o with
    | some (fr', live') => runOpsC os fr' live'
    | none => none

theorem runOpsC_append (os1 os2 : List D.Op) (fr : D.Fr) (live : List Nat) :
    runOpsC (os1 ++ os2) fr live =
      (runOpsC os1 fr live).bind (fun p => runOpsC os2 p.1 p.2) := by
  induction os1 generalizing fr live with
  | nil => rfl
  | cons o os ih =>
    simp only [List.cons_append, runOpsC]
    cases D.stepC fr live o with
    | none => rfl
    | some p => exact ih p.1 p.2

theorem runC_of_runOpsC {os : List D.Op} {fr fr' : D.Fr} {live live' : List Nat}
    (h : runOpsC os fr live = some (fr', live')) :
    D.runC os fr live = live'.isEmpty := by
  induction os generalizing fr live with
  | nil => simp [runOpsC] at h; obtain ⟨rfl, rfl⟩ := h; rfl
  | cons o os ih =>
    simp only [runOpsC] at h
    cases hs : D.stepC fr live o with
    | none => simp [hs] at h
    | some p =>
      simp only [hs] at h
      simp only [D.runC, hs]
      exact ih h

private theorem runOpsC_drop_off_fr {x : Var} {fr fr' : D.Fr} {live live' : List Nat}
    (h : runOpsC [.drop x, .off x] fr live = some (fr', live')) :
    fr' = ⟨fr.val, D.upd fr.flg x false, fr.next⟩ := by
  unfold runOpsC at h
  cases hs : D.stepC fr live (.drop x) with
  | none => rw [hs] at h; cases h
  | some p =>
    rw [hs] at h
    rcases p with ⟨fr1, live1⟩
    simp only [runOpsC, D.stepC, Option.some.injEq, Prod.mk.injEq] at h
    have hp1 : fr1 = fr := by
      simp only [D.stepC] at hs
      split at hs
      · cases hvx : fr.val x with
        | none => simp [hvx] at hs
        | some b =>
          simp only [hvx] at hs
          split at hs
          · simp only [Option.some.injEq, Prod.mk.injEq] at hs; exact hs.1.symm
          · cases hs
      · simp only [Option.some.injEq, Prod.mk.injEq] at hs; exact hs.1.symm
    rw [← h.1, hp1]

/-! ## Step-by-step ties between A2 and D -/

/-- **Tie 1 (Scope end / `DropSlot`)**: A2's `DropSlot m.alloc sl a'` on `x ∈ S`
    (with `x` removed or cleared) matches `[D.Op.drop x, D.Op.off x]`:
    - when `sl = ⟨true, some v⟩`, D releases `x`'s live block `b` and A2 frees the
      exact addresses `ownMap b = v.ids`;
    - when `sl = ⟨true, none⟩` (moved) or `sl = ⟨false, _⟩` (borrowed), D's `drop x`
      is a no-op and A2 frees nothing (`a' = m.alloc`). -/
theorem tie_dropSlot {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    {x : Var} (hxS : x ∈ S) {sl : A2.Slot} {a' : Nat → Bool}
    (hst : m.st x = some sl) (hd : A2.DropSlot m.alloc sl a') :
    ∃ fr' live',
      runOpsC [.drop x, .off x] fr live = some (fr', live') ∧
      FrameRel S ({ m with alloc := a' }.remove x) fr' live' ownMap ∧
      match sl with
      | ⟨true, some v⟩ =>
        (v.ids = [] ∧ fr.flg x = false ∧ live' = live ∧ a' = m.alloc) ∨
        (∃ b ∈ live, fr.val x = some b ∧ fr.flg x = true ∧ ownMap b = v.ids ∧
          live' = live.erase b ∧ a' = clearIds m.alloc (ownMap b))
      | _ => live' = live ∧ a' = m.alloc := by
  have hown := hr.ownIff x hxS
  rw [hst] at hown
  cases hd with
  | owned hf =>
    rename_i t
    obtain ⟨haEq, _, _⟩ := frees_eq_clearIds.1 hf
    rcases hown with ⟨hv0, hfx⟩ | ⟨b, hbL, hvx, hfx, hids⟩
    · have haId : a' = m.alloc := by rw [haEq, hv0]; rfl
      refine ⟨⟨fr.val, D.upd fr.flg x false, fr.next⟩, live,
        by simp [runOpsC, D.stepC, hfx], ?_, .inl ⟨hv0, hfx, rfl, haId⟩⟩
      have hflgEq : D.upd fr.flg x false = fr.flg := by
        funext u; simp only [D.upd]; split
        · rename_i h; subst h; exact hfx.symm
        · rfl
      rw [hflgEq, haId]
      exact
        { nodup := hr.nodup
          liveMade := hr.liveMade
          valMade := hr.valMade
          outside := hr.outside
          addrLive := hr.addrLive
          addrDisj := hr.addrDisj
          ownIff := fun y hyS => by
            by_cases hyx : y = x
            · subst hyx; simp [Mem.remove, A2.upd, hfx]
            · simp only [Mem.remove, A2.upd, hyx, ↓reduceIte]; exact hr.ownIff y hyS
          held := fun c hc => by
            obtain ⟨y, hyS, v, hmy, hvy, hfy, hcIds⟩ := hr.held c hc
            have hyx : y ≠ x := fun heq => by subst heq; rw [hfx] at hfy; cases hfy
            exact ⟨y, hyS, v, by simp [Mem.remove, A2.upd, hyx, hmy], hvy, hfy, hcIds⟩
          uniqOwner := hr.uniqOwner }
    · refine ⟨⟨fr.val, D.upd fr.flg x false, fr.next⟩, live.erase b,
        by simp [runOpsC, D.stepC, hfx, hvx, hbL], ?_,
        .inr ⟨b, hbL, hvx, hfx, hids, rfl, by rw [hids, haEq]⟩⟩
      refine
        { nodup := hr.nodup.erase b
          liveMade := fun c hc => hr.liveMade c (List.mem_of_mem_erase hc)
          valMade := hr.valMade
          outside := fun y hy => by
            have hne : y ≠ x := fun e => hy (e ▸ hxS)
            have ⟨h1, h2⟩ := hr.outside y hy
            exact ⟨h1, by simp [D.upd, hne, h2]⟩
          addrLive := fun c hc i hi => by
            rw [hr.nodup.mem_erase_iff] at hc
            have ⟨h1, h2⟩ := hr.addrLive c hc.2 i hi
            have hni : i ∉ t.ids := fun hm => hr.addrDisj c hc.2 b hbL hc.1 i hi (hids ▸ hm)
            exact ⟨by simp [Mem.remove, haEq, clearIds_apply, h1, hni], h2⟩
          addrDisj := fun c1 hc1 c2 hc2 hne =>
            hr.addrDisj c1 (List.mem_of_mem_erase hc1) c2 (List.mem_of_mem_erase hc2) hne
          ownIff := fun y hyS => by
            by_cases hyx : y = x
            · subst hyx; simp [Mem.remove, A2.upd, D.upd]
            · simp only [Mem.remove, A2.upd, hyx, ↓reduceIte]
              have hyOwn := hr.ownIff y hyS
              cases hmy : m.st y with
              | none => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
              | some sy =>
                cases sy with
                | mk oy vy =>
                  cases oy with
                  | false => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
                  | true =>
                    cases vy with
                    | none => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
                    | some v =>
                      simp only [hmy] at hyOwn
                      rcases hyOwn with ⟨hv0, hfy⟩ | ⟨c, hcL, hvy, hfy, hcIds⟩
                      · exact .inl ⟨hv0, by simp [D.upd, hyx, hfy]⟩
                      · have hcb : c ≠ b := fun heq => hyx (hr.uniqOwner y x b hyS hxS hbL (heq ▸ hvy) hfy hvx hfx)
                        exact .inr ⟨c, hr.nodup.mem_erase_iff.mpr ⟨hcb, hcL⟩, hvy, by simp [D.upd, hyx, hfy], hcIds⟩
          held := fun c hc => by
            rw [hr.nodup.mem_erase_iff] at hc
            obtain ⟨y, hyS, v, hmy, hvy, hfy, hcIds⟩ := hr.held c hc.2
            have hyx : y ≠ x := fun heq => hc.1 (by subst heq; rw [hvx] at hvy; cases hvy; rfl)
            exact ⟨y, hyS, v, by simp [Mem.remove, A2.upd, hyx, hmy], hvy, by simp [D.upd, hyx, hfy], hcIds⟩
          uniqOwner := fun y z c hyS hzS hc hvy hfy hvz hfz => by
            have hcL := List.mem_of_mem_erase hc
            have hyx : y ≠ x := fun e => by subst e; simp [D.upd] at hfy
            have hzx : z ≠ x := fun e => by subst e; simp [D.upd] at hfz
            simp only [D.upd, hyx, hzx, ↓reduceIte] at hfy hfz
            exact hr.uniqOwner y z c hyS hzS hcL hvy hfy hvz hfz }
  | moved =>
    refine ⟨⟨fr.val, D.upd fr.flg x false, fr.next⟩, live,
      by simp [runOpsC, D.stepC, hown], ?_, ⟨rfl, rfl⟩⟩
    have hflgEq : D.upd fr.flg x false = fr.flg := by
      funext u; simp only [D.upd]; split
      · rename_i h; subst h; exact hown.symm
      · rfl
    rw [hflgEq]
    exact
      { nodup := hr.nodup
        liveMade := hr.liveMade
        valMade := hr.valMade
        outside := hr.outside
        addrLive := hr.addrLive
        addrDisj := hr.addrDisj
        ownIff := fun y hyS => by
          by_cases hyx : y = x
          · subst hyx; simp [Mem.remove, A2.upd, hown]
          · simp only [Mem.remove, A2.upd, hyx, ↓reduceIte]; exact hr.ownIff y hyS
        held := fun c hc => by
          obtain ⟨y, hyS, v, hmy, hvy, hfy, hcIds⟩ := hr.held c hc
          have hyx : y ≠ x := fun heq => by subst heq; rw [hst] at hmy; cases hmy
          exact ⟨y, hyS, v, by simp [Mem.remove, A2.upd, hyx, hmy], hvy, hfy, hcIds⟩
        uniqOwner := hr.uniqOwner }
  | borrowed =>
    refine ⟨⟨fr.val, D.upd fr.flg x false, fr.next⟩, live,
      by simp [runOpsC, D.stepC, hown], ?_, ⟨rfl, rfl⟩⟩
    have hflgEq : D.upd fr.flg x false = fr.flg := by
      funext u; simp only [D.upd]; split
      · rename_i h; subst h; exact hown.symm
      · rfl
    rw [hflgEq]
    exact
      { nodup := hr.nodup
        liveMade := hr.liveMade
        valMade := hr.valMade
        outside := hr.outside
        addrLive := hr.addrLive
        addrDisj := hr.addrDisj
        ownIff := fun y hyS => by
          by_cases hyx : y = x
          · subst hyx; simp [Mem.remove, A2.upd, hown]
          · simp only [Mem.remove, A2.upd, hyx, ↓reduceIte]; exact hr.ownIff y hyS
        held := fun c hc => by
          obtain ⟨y, hyS, v, hmy, hvy, hfy, hcIds⟩ := hr.held c hc
          have hyx : y ≠ x := fun heq => by subst heq; rw [hst] at hmy; cases hmy
          exact ⟨y, hyS, v, by simp [Mem.remove, A2.upd, hyx, hmy], hvy, hfy, hcIds⟩
        uniqOwner := hr.uniqOwner }

/-- **Tie 2 (Fresh allocation: `letv x (.new t) s`)**: A2's `EvalR.new` + `Step.letv`
    matches `D.Op.new x` with the fresh D block `fr.next` mapped to `[m.nid, m.nid + 1]`. -/
theorem tie_letv_new {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    {x : Var} (hxS : x ∈ S) (hnone : m.st x = none) (t : Ty) {es : List Val} (hes : A2.NewEls t es) :
    let m' := ({ m with alloc := A2.upd (A2.upd m.alloc m.nid true) (m.nid + 1) true,
                        nid := m.nid + 2 } : Mem).set x ⟨true, some (.node t m.nid (m.nid + 1) es)⟩
    let ownMap' := fun b => if b = fr.next then [m.nid, m.nid + 1] else ownMap b
    ∃ fr' live',
      D.stepC fr live (.new x) = some (fr', live') ∧
      FrameRel S m' fr' live' ownMap' := by
  intro m' ownMap'
  refine ⟨_, _, rfl, ?_⟩
  refine
    { nodup := List.nodup_cons.mpr ⟨fun hm => by have := hr.liveMade _ hm; omega, hr.nodup⟩
      liveMade := fun b hb => by
        dsimp only
        rcases List.mem_cons.mp hb with rfl | hb
        · omega
        · have := hr.liveMade b hb; omega
      valMade := fun s b hv => by
        dsimp only [D.upd] at hv ⊢
        split at hv
        · cases hv; omega
        · have := hr.valMade s b hv; omega
      outside := fun y hy => by
        have hne : y ≠ x := fun e => hy (e ▸ hxS)
        have ⟨h1, h2⟩ := hr.outside y hy
        exact ⟨by simp [D.upd, hne, h1], by simp [D.upd, hne, h2]⟩
      addrLive := fun b hb i hi => by
        rcases List.mem_cons.mp hb with rfl | hb
        · simp only [ownMap', ↓reduceIte, List.mem_cons, List.not_mem_nil, or_false] at hi
          rcases hi with rfl | rfl
          · exact ⟨by simp [m', Mem.set, A2.upd], by dsimp [m', Mem.set]; omega⟩
          · exact ⟨by simp [m', Mem.set, A2.upd], by dsimp [m', Mem.set]; omega⟩
        · have hne : b ≠ fr.next := Nat.ne_of_lt (hr.liveMade b hb)
          simp only [ownMap', hne, ↓reduceIte] at hi
          have ⟨h1, h2⟩ := hr.addrLive b hb i hi
          have hne1 : i ≠ m.nid := by omega
          have hne2 : i ≠ m.nid + 1 := by omega
          exact ⟨by simp [m', Mem.set, A2.upd, hne1, hne2, h1], by dsimp [m', Mem.set]; omega⟩
      addrDisj := fun b1 hb1 b2 hb2 hne i hi1 hi2 => by
        rcases List.mem_cons.mp hb1 with rfl | hb1 <;> rcases List.mem_cons.mp hb2 with rfl | hb2
        · exact hne rfl
        · simp only [ownMap', ↓reduceIte, List.mem_cons, List.not_mem_nil, or_false] at hi1
          have hne2 : b2 ≠ fr.next := Nat.ne_of_lt (hr.liveMade b2 hb2)
          simp only [ownMap', hne2, ↓reduceIte] at hi2
          have := (hr.addrLive b2 hb2 i hi2).2
          rcases hi1 with rfl | rfl <;> omega
        · simp only [ownMap', ↓reduceIte, List.mem_cons, List.not_mem_nil, or_false] at hi2
          have hne1 : b1 ≠ fr.next := Nat.ne_of_lt (hr.liveMade b1 hb1)
          simp only [ownMap', hne1, ↓reduceIte] at hi1
          have := (hr.addrLive b1 hb1 i hi1).2
          rcases hi2 with rfl | rfl <;> omega
        · have hne1 : b1 ≠ fr.next := Nat.ne_of_lt (hr.liveMade b1 hb1)
          have hne2 : b2 ≠ fr.next := Nat.ne_of_lt (hr.liveMade b2 hb2)
          simp only [ownMap', hne1, hne2, ↓reduceIte] at hi1 hi2
          exact hr.addrDisj b1 hb1 b2 hb2 hne i hi1 hi2
      ownIff := fun y hyS => by
        by_cases hyx : y = x
        · subst hyx
          simp only [m', Mem.set, A2.upd, ↓reduceIte]
          exact .inr ⟨fr.next, List.mem_cons_self .., by simp [D.upd], by simp [D.upd], by simp [ownMap', Val.ids, A2.NewEls.ids hes]⟩
        · simp only [m', Mem.set, A2.upd, hyx, ↓reduceIte]
          have hyOwn := hr.ownIff y hyS
          cases hmy : m.st y with
          | none => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
          | some sy =>
            cases sy with
            | mk oy vy =>
              cases oy with
              | false => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
              | true =>
                cases vy with
                | none => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
                | some v =>
                  simp only [hmy] at hyOwn
                  rcases hyOwn with ⟨hv0, hfy⟩ | ⟨b, hbL, hvy, hfy, hbIds⟩
                  · exact .inl ⟨hv0, by simp [D.upd, hyx, hfy]⟩
                  · have hne : b ≠ fr.next := Nat.ne_of_lt (hr.liveMade b hbL)
                    exact .inr ⟨b, List.mem_cons_of_mem _ hbL, by simp [D.upd, hyx, hvy],
                      by simp [D.upd, hyx, hfy], by simp [ownMap', hne, hbIds]⟩
      held := fun b hb => by
        rcases List.mem_cons.mp hb with rfl | hb
        · exact ⟨x, hxS, .node t m.nid (m.nid + 1) es, by simp [m', Mem.set, A2.upd],
            by simp [D.upd], by simp [D.upd], by simp [ownMap', Val.ids, A2.NewEls.ids hes]⟩
        · obtain ⟨y, hyS, v, hmy, hvy, hfy, hbIds⟩ := hr.held b hb
          have hyx : y ≠ x := fun e => by subst e; rw [hnone] at hmy; cases hmy
          have hne : b ≠ fr.next := Nat.ne_of_lt (hr.liveMade b hb)
          exact ⟨y, hyS, v, by simp [m', Mem.set, A2.upd, hyx, hmy],
            by simp [D.upd, hyx, hvy], by simp [D.upd, hyx, hfy], by simp [ownMap', hne, hbIds]⟩
      uniqOwner := fun y z b hyS hzS hb hvy hfy hvz hfz => by
        rcases List.mem_cons.mp hb with rfl | hb
        · by_cases hyx : y = x <;> by_cases hzx : z = x
          · rw [hyx, hzx]
          · simp only [D.upd, hzx, ↓reduceIte] at hvz; have := hr.valMade z _ hvz; omega
          · simp only [D.upd, hyx, ↓reduceIte] at hvy; have := hr.valMade y _ hvy; omega
          · simp only [D.upd, hyx, ↓reduceIte] at hvy; have := hr.valMade y _ hvy; omega
        · have hne : b ≠ fr.next := Nat.ne_of_lt (hr.liveMade b hb)
          have hyx : y ≠ x := fun e => by subst e; simp [D.upd] at hvy; exact hne hvy.symm
          have hzx : z ≠ x := fun e => by subst e; simp [D.upd] at hvz; exact hne hvz.symm
          simp only [D.upd, hyx, hzx, ↓reduceIte] at hvy hfy hvz hfz
          exact hr.uniqOwner y z b hyS hzS hb hvy hfy hvz hfz }

/-- **Tie 3 (Unowned binding: `letv x r s` with `o = false`)**: matches `D.Op.put x`. -/
theorem tie_letv_unowned {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    {x : Var} (hxS : x ∈ S) (hnone : m.st x = none) (v : Val) :
    ∃ fr' live',
      D.stepC fr live (.put x) = some (fr', live') ∧
      FrameRel S (m.set x ⟨false, some v⟩) fr' live' ownMap := by
  refine ⟨_, _, rfl, ?_⟩
  exact
    { nodup := hr.nodup
      liveMade := hr.liveMade
      valMade := fun s b hv => by
        dsimp only [D.upd] at hv; split at hv; · cases hv
        exact hr.valMade s b hv
      outside := fun y hy => by
        have hne : y ≠ x := fun e => hy (e ▸ hxS)
        have ⟨h1, h2⟩ := hr.outside y hy
        exact ⟨by simp [D.upd, hne, h1], by simp [D.upd, hne, h2]⟩
      addrLive := hr.addrLive
      addrDisj := hr.addrDisj
      ownIff := fun y hyS => by
        by_cases hyx : y = x
        · subst hyx; simp [Mem.set, A2.upd, D.upd]
        · simp only [Mem.set, A2.upd, hyx, ↓reduceIte]
          have hyOwn := hr.ownIff y hyS
          cases hmy : m.st y with
          | none => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
          | some sy =>
            cases sy with
            | mk oy vy =>
              cases oy with
              | false => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
              | true =>
                cases vy with
                | none => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
                | some w =>
                  simp only [hmy] at hyOwn
                  rcases hyOwn with ⟨hv0, hfy⟩ | ⟨b, hbL, hvy, hfy, hbIds⟩
                  · exact .inl ⟨hv0, by simp [D.upd, hyx, hfy]⟩
                  · exact .inr ⟨b, hbL, by simp [D.upd, hyx, hvy], by simp [D.upd, hyx, hfy], hbIds⟩
      held := fun b hb => by
        obtain ⟨y, hyS, w, hmy, hvy, hfy, hbIds⟩ := hr.held b hb
        have hyx : y ≠ x := fun e => by subst e; rw [hnone] at hmy; cases hmy
        exact ⟨y, hyS, w, by simp [Mem.set, A2.upd, hyx, hmy],
          by simp [D.upd, hyx, hvy], by simp [D.upd, hyx, hfy], hbIds⟩
      uniqOwner := fun y z b hyS hzS hb hvy hfy hvz hfz => by
        have hyx : y ≠ x := fun e => by subst e; simp [D.upd] at hfy
        have hzx : z ≠ x := fun e => by subst e; simp [D.upd] at hfz
        simp only [D.upd, hyx, hzx, ↓reduceIte] at hvy hfy hvz hfz
        exact hr.uniqOwner y z b hyS hzS hb hvy hfy hvz hfz }

/-- **Tie 3b (Heapless owned binding: `letv x r s` with `o = true` and `v.ids = []`)**:
    matches `D.Op.put x`, leaving `x` unflagged with no live D block (AGORA-1194). -/
theorem tie_letv_heapless {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    {x : Var} (hxS : x ∈ S) (hnone : m.st x = none) {v : Val} (hids : v.ids = []) :
    ∃ fr' live',
      D.stepC fr live (.put x) = some (fr', live') ∧
      FrameRel S (m.set x ⟨true, some v⟩) fr' live' ownMap := by
  refine ⟨_, _, rfl, ?_⟩
  exact
    { nodup := hr.nodup
      liveMade := hr.liveMade
      valMade := fun s b hv => by
        dsimp only [D.upd] at hv; split at hv; · cases hv
        exact hr.valMade s b hv
      outside := fun y hy => by
        have hne : y ≠ x := fun e => hy (e ▸ hxS)
        have ⟨h1, h2⟩ := hr.outside y hy
        exact ⟨by simp [D.upd, hne, h1], by simp [D.upd, hne, h2]⟩
      addrLive := hr.addrLive
      addrDisj := hr.addrDisj
      ownIff := fun y hyS => by
        by_cases hyx : y = x
        · subst hyx; simp only [Mem.set, A2.upd, ↓reduceIte]; exact .inl ⟨hids, by simp [D.upd]⟩
        · simp only [Mem.set, A2.upd, hyx, ↓reduceIte]
          have hyOwn := hr.ownIff y hyS
          cases hmy : m.st y with
          | none => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
          | some sy =>
            cases sy with
            | mk oy vy =>
              cases oy with
              | false => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
              | true =>
                cases vy with
                | none => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
                | some w =>
                  simp only [hmy] at hyOwn
                  rcases hyOwn with ⟨hv0, hfy⟩ | ⟨b, hbL, hvy, hfy, hbIds⟩
                  · exact .inl ⟨hv0, by simp [D.upd, hyx, hfy]⟩
                  · exact .inr ⟨b, hbL, by simp [D.upd, hyx, hvy], by simp [D.upd, hyx, hfy], hbIds⟩
      held := fun b hb => by
        obtain ⟨y, hyS, w, hmy, hvy, hfy, hbIds⟩ := hr.held b hb
        have hyx : y ≠ x := fun e => by subst e; rw [hnone] at hmy; cases hmy
        exact ⟨y, hyS, w, by simp [Mem.set, A2.upd, hyx, hmy],
          by simp [D.upd, hyx, hvy], by simp [D.upd, hyx, hfy], hbIds⟩
      uniqOwner := fun y z b hyS hzS hb hvy hfy hvz hfz => by
        have hyx : y ≠ x := fun e => by subst e; simp [D.upd] at hfy
        have hzx : z ≠ x := fun e => by subst e; simp [D.upd] at hfz
        simp only [D.upd, hyx, hzx, ↓reduceIte] at hvy hfy hvz hfz
        exact hr.uniqOwner y z b hyS hzS hb hvy hfy hvz hfz }

/-- **Tie 4 (Move: `letv x (.var y) s` via `EvalR.moveOwn`)**: moving an owned
    local `y` into a fresh slot `x` matches `[D.Op.copy x y, D.Op.off y]`,
    transferring the exact D block `b` (and `ownMap b = v.ids`) from `y` to `x`. -/
theorem tie_letv_move {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    {x y : Var} (hxS : x ∈ S) (hyS : y ∈ S) (hne : x ≠ y)
    (hnone : m.st x = none) {v : Val} (hyv : m.st y = some ⟨true, some v⟩) :
    ∃ fr' live',
      runOpsC [.copy x y, .off y] fr live = some (fr', live') ∧
      live' = live ∧
      FrameRel S ((m.set y ⟨true, none⟩).set x ⟨true, some v⟩) fr' live' ownMap := by
  have hyOwn := hr.ownIff y hyS
  rw [hyv] at hyOwn
  refine ⟨⟨D.upd fr.val x (fr.val y), D.upd (D.upd fr.flg x (fr.flg y)) y false, fr.next⟩,
    live, rfl, rfl, ?_⟩
  refine
    { nodup := hr.nodup
      liveMade := hr.liveMade
      valMade := fun s b hv => by
        dsimp only [D.upd] at hv; split at hv
        · exact hr.valMade y b hv
        · exact hr.valMade s b hv
      outside := fun z hz => by
        have hzx : z ≠ x := fun e => hz (e ▸ hxS)
        have hzy : z ≠ y := fun e => hz (e ▸ hyS)
        have ⟨h1, h2⟩ := hr.outside z hz
        exact ⟨by simp [D.upd, hzx, h1], by simp [D.upd, hzx, hzy, h2]⟩
      addrLive := hr.addrLive
      addrDisj := hr.addrDisj
      ownIff := fun z hzS => by
        by_cases hzx : z = x
        · subst hzx
          simp only [Mem.set, A2.upd, ↓reduceIte]
          rcases hyOwn with ⟨hv0, hfy0⟩ | ⟨b0, hb0L, hvy0, hfy0, hb0Ids⟩
          · exact .inl ⟨hv0, by simp [D.upd, hne, hfy0]⟩
          · exact .inr ⟨b0, hb0L, by simp [D.upd, hvy0], by simp [D.upd, hne, hfy0], hb0Ids⟩
        · by_cases hzy : z = y
          · subst hzy
            simp only [Mem.set, A2.upd, hzx, ↓reduceIte, D.upd]
          · simp only [Mem.set, A2.upd, hzx, hzy, ↓reduceIte]
            have hzOwn := hr.ownIff z hzS
            cases hmz : m.st z with
            | none => simp [hmz] at hzOwn; simp [D.upd, hzx, hzy, hzOwn]
            | some sz =>
              cases sz with
              | mk oz vz =>
                cases oz with
                | false => simp [hmz] at hzOwn; simp [D.upd, hzx, hzy, hzOwn]
                | true =>
                  cases vz with
                  | none => simp [hmz] at hzOwn; simp [D.upd, hzx, hzy, hzOwn]
                  | some w =>
                    simp only [hmz] at hzOwn
                    rcases hzOwn with ⟨hv0, hfz⟩ | ⟨b, hbL, hvz, hfz, hbIds⟩
                    · exact .inl ⟨hv0, by simp [D.upd, hzx, hzy, hfz]⟩
                    · exact .inr ⟨b, hbL, by simp [D.upd, hzx, hvz], by simp [D.upd, hzx, hzy, hfz], hbIds⟩
      held := fun b hb => by
        rcases hyOwn with ⟨_, hfy0⟩ | ⟨b0, hb0L, hvy0, hfy0, hb0Ids⟩
        · obtain ⟨z, hzS, w, hmz, hvz, hfz, hbIds⟩ := hr.held b hb
          have hzx : z ≠ x := fun e => by subst e; rw [hnone] at hmz; cases hmz
          have hzy : z ≠ y := fun e => by subst e; rw [hfy0] at hfz; cases hfz
          exact ⟨z, hzS, w, by simp [Mem.set, A2.upd, hzx, hzy, hmz],
            by simp [D.upd, hzx, hvz], by simp [D.upd, hzx, hzy, hfz], hbIds⟩
        · by_cases hbb0 : b = b0
          · subst hbb0
            exact ⟨x, hxS, v, by simp [Mem.set, A2.upd], by simp [D.upd, hvy0],
              by simp [D.upd, hne, hfy0], hb0Ids⟩
          · obtain ⟨z, hzS, w, hmz, hvz, hfz, hbIds⟩ := hr.held b hb
            have hzx : z ≠ x := fun e => by subst e; rw [hnone] at hmz; cases hmz
            have hzy : z ≠ y := fun e => by subst e; rw [hvy0] at hvz; cases hvz; exact hbb0 rfl
            exact ⟨z, hzS, w, by simp [Mem.set, A2.upd, hzx, hzy, hmz],
              by simp [D.upd, hzx, hvz], by simp [D.upd, hzx, hzy, hfz], hbIds⟩
      uniqOwner := fun z1 z2 b hz1 hz2 hb hv1 hf1 hv2 hf2 => by
        have h1y : z1 ≠ y := fun e => by subst e; simp [D.upd] at hf1
        have h2y : z2 ≠ y := fun e => by subst e; simp [D.upd] at hf2
        simp only [D.upd, h1y, h2y, ↓reduceIte] at hf1 hf2
        by_cases h1x : z1 = x <;> by_cases h2x : z2 = x
        · rw [h1x, h2x]
        · subst h1x
          simp only [D.upd, ↓reduceIte, h2x] at hv1 hf1 hv2 hf2
          have hyEq := hr.uniqOwner y z2 b hyS hz2 hb hv1 hf1 hv2 hf2
          exact absurd hyEq.symm h2y
        · subst h2x
          simp only [D.upd, ↓reduceIte, h1x] at hv1 hf1 hv2 hf2
          have hyEq := hr.uniqOwner z1 y b hz1 hyS hb hv1 hf1 hv2 hf2
          exact absurd hyEq h1y
        · simp only [D.upd, h1x, h2x, ↓reduceIte] at hv1 hf1 hv2 hf2
          exact hr.uniqOwner z1 z2 b hz1 hz2 hb hv1 hf1 hv2 hf2 }

/-- **Tie 5 (Explicit `free x`)**: A2's `Step.free` matches `[D.Op.drop x, D.Op.off x]`,
    freeing the exact addresses `ownMap b = v.ids` and clearing `x`'s flag. -/
theorem tie_free {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    {x : Var} (hxS : x ∈ S) {v : Val} {a' : Nat → Bool}
    (hst : m.st x = some ⟨true, some v⟩) (hfx : fr.flg x = true) (hf : A2.Frees m.alloc v a') :
    ∃ fr' live' b,
      b ∈ live ∧ fr.val x = some b ∧ ownMap b = v.ids ∧
      runOpsC [.drop x, .off x] fr live = some (fr', live') ∧
      live' = live.erase b ∧ a' = clearIds m.alloc (ownMap b) ∧
      FrameRel S ({ m with alloc := a' }.set x ⟨true, none⟩) fr' live' ownMap := by
  obtain ⟨fr', live', hrun, hrel, hcase⟩ := tie_dropSlot hr hxS hst (.owned hf)
  obtain ⟨b, hbL, hvx, _, hids, rfl, haEq⟩ :=
    hcase.resolve_left (fun h => by rw [h.2.1] at hfx; cases hfx)
  refine ⟨fr', live.erase b, b, hbL, hvx, hids, hrun, rfl, haEq, ?_⟩
  -- `set x ⟨true, none⟩` vs `remove x`: both are non-owned (`fr'.flg x = false`)!
  have hfx' : fr'.flg x = false := by
    have := hrel.ownIff x hxS
    simpa [Mem.remove, A2.upd] using this
  exact
    { nodup := hrel.nodup
      liveMade := hrel.liveMade
      valMade := hrel.valMade
      outside := hrel.outside
      addrLive := hrel.addrLive
      addrDisj := hrel.addrDisj
      ownIff := fun y hyS => by
        by_cases hyx : y = x
        · subst hyx; simp [Mem.set, A2.upd, hfx']
        · have := hrel.ownIff y hyS
          simpa [Mem.set, Mem.remove, A2.upd, hyx] using this
      held := fun c hc => by
        obtain ⟨y, hyS, w, hmy, hvy, hfy, hcIds⟩ := hrel.held c hc
        have hyx : y ≠ x := fun e => by subst e; simp [Mem.remove, A2.upd] at hmy
        exact ⟨y, hyS, w, by simpa [Mem.set, Mem.remove, A2.upd, hyx] using hmy, hvy, hfy, hcIds⟩
      uniqOwner := hrel.uniqOwner }

/-- **Tie 6 (`sink` handover / `TakeVal.own` / `BindParams.sink`)**: moving `x`'s
    owned value out to a callee or caller matches `D.Op.clr x`, removing `b` from
    the frame's live set and clearing `x`'s flag (leaving `m.alloc` intact because
    the callee/caller now owns `ownMap b = v.ids`). -/
theorem tie_sink_handover {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    {x : Var} (hxS : x ∈ S) {v : Val} (hst : m.st x = some ⟨true, some v⟩)
    (hfx : fr.flg x = true) :
    ∃ fr' live' b,
      b ∈ live ∧ fr.val x = some b ∧ ownMap b = v.ids ∧
      D.stepC fr live (.clr x) = some (fr', live') ∧
      live' = live.erase b ∧
      FrameRel S (m.set x ⟨true, none⟩) fr' live' ownMap := by
  have hown := hr.ownIff x hxS
  rw [hst] at hown
  obtain ⟨b, hbL, hvx, hfx, hids⟩ := hown.resolve_left (fun h => by rw [h.2] at hfx; cases hfx)
  refine ⟨⟨fr.val, D.upd fr.flg x false, fr.next⟩, live.erase b, b, hbL, hvx, hids,
    by simp [D.stepC, hfx, hvx, hbL], rfl, ?_⟩
  refine
    { nodup := hr.nodup.erase b
      liveMade := fun c hc => hr.liveMade c (List.mem_of_mem_erase hc)
      valMade := hr.valMade
      outside := fun y hy => by
        have hne : y ≠ x := fun e => hy (e ▸ hxS)
        have ⟨h1, h2⟩ := hr.outside y hy
        exact ⟨h1, by simp [D.upd, hne, h2]⟩
      addrLive := fun c hc => hr.addrLive c (List.mem_of_mem_erase hc)
      addrDisj := fun c1 hc1 c2 hc2 =>
        hr.addrDisj c1 (List.mem_of_mem_erase hc1) c2 (List.mem_of_mem_erase hc2)
      ownIff := fun y hyS => by
        by_cases hyx : y = x
        · subst hyx; simp [Mem.set, A2.upd, D.upd]
        · simp only [Mem.set, A2.upd, hyx, ↓reduceIte]
          have hyOwn := hr.ownIff y hyS
          cases hmy : m.st y with
          | none => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
          | some sy =>
            cases sy with
            | mk oy vy =>
              cases oy with
              | false => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
              | true =>
                cases vy with
                | none => simp [hmy] at hyOwn; simp [D.upd, hyx, hyOwn]
                | some w =>
                  simp only [hmy] at hyOwn
                  rcases hyOwn with ⟨hv0, hfy⟩ | ⟨c, hcL, hvy, hfy, hcIds⟩
                  · exact .inl ⟨hv0, by simp [D.upd, hyx, hfy]⟩
                  · have hcb : c ≠ b := fun heq => hyx (hr.uniqOwner y x b hyS hxS hbL (heq ▸ hvy) hfy hvx hfx)
                    exact .inr ⟨c, hr.nodup.mem_erase_iff.mpr ⟨hcb, hcL⟩, hvy, by simp [D.upd, hyx, hfy], hcIds⟩
      held := fun c hc => by
        rw [hr.nodup.mem_erase_iff] at hc
        obtain ⟨y, hyS, w, hmy, hvy, hfy, hcIds⟩ := hr.held c hc.2
        have hyx : y ≠ x := fun heq => hc.1 (by subst heq; rw [hvx] at hvy; cases hvy; rfl)
        exact ⟨y, hyS, w, by simp [Mem.set, A2.upd, hyx, hmy], hvy, by simp [D.upd, hyx, hfy], hcIds⟩
      uniqOwner := fun y z c hyS hzS hc hvy hfy hvz hfz => by
        have hcL := List.mem_of_mem_erase hc
        have hyx : y ≠ x := fun e => by subst e; simp [D.upd] at hfy
        have hzx : z ≠ x := fun e => by subst e; simp [D.upd] at hfz
        simp only [D.upd, hyx, hzx, ↓reduceIte] at hfy hfz
        exact hr.uniqOwner y z c hyS hzS hcL hvy hfy hvz hfz }

/-- **Tie 6b (`D.JOp.sink`, the handover the extractor emits)**: D3's `sink x`
    releases the same block as `clr x` but leaves `x`'s flag set. This lemma
    states the `sink x; off x` case: the frame after `sink` differs from A2's
    (`FrameRel` after the move) only in `x`'s flag, and the `off x` that clears
    it yields A2's frame exactly. A path on which the stale flag stays (no
    `off`, or a `copy d x` that carries it to `d`) is not related to A2 by
    `FrameRel` here; its safety is D3's own (`checkCFG_sound`, where a stale
    flag is the abstract `SState.rel`, on which `drop`, `clr`, `dropForce`,
    `sink`, `read` and a journaled `panicPt` fail, and which `copy` carries
    to its target). -/
theorem tie_sink_jop {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    {x : Var} (hxS : x ∈ S) {v : Val} (hst : m.st x = some ⟨true, some v⟩)
    (hfx : fr.flg x = true)
    (lentB : List Nat) (jr : List (D.Slot × D.Slot)) :
    ∃ b, b ∈ live ∧ fr.val x = some b ∧ ownMap b = v.ids ∧
      D.stepJC ⟨fr, live, lentB, jr⟩ (.sink x) = some ⟨fr, live.erase b, lentB, jr⟩ ∧
      D.stepJC ⟨fr, live.erase b, lentB, jr⟩ (.off x) =
        some ⟨⟨fr.val, D.upd fr.flg x false, fr.next⟩, live.erase b, lentB, jr⟩ ∧
      FrameRel S (m.set x ⟨true, none⟩) ⟨fr.val, D.upd fr.flg x false, fr.next⟩
        (live.erase b) ownMap := by
  obtain ⟨fr', live', b, hbL, hvx, hids, hstep, hlive', hrel⟩ := tie_sink_handover hr hxS hst hfx
  have hfr' : fr' = ⟨fr.val, D.upd fr.flg x false, fr.next⟩ := by
    simp [D.stepC, hfx, hvx, hbL] at hstep
    exact hstep.1.symm
  subst hfr' hlive'
  exact ⟨b, hbL, hvx, hids, by simp [D.stepJC, hvx, hbL], by simp [D.stepJC], hrel⟩

/-- **Tie 7 (Overwrite: `assign x (.new t)`)**: A2's `Step.assign` (`DropSlot` of old
    value + `EvalR.new` + store) matches `[.drop x, .off x, .new x]`. -/
theorem tie_assign_new {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    {x : Var} (hxS : x ∈ S) {sl : A2.Slot} {a' : Nat → Bool}
    (hst : m.st x = some sl) (hd : A2.DropSlot m.alloc sl a') (t : Ty) :
    let m1 : Mem := { m with alloc := a' }
    let m2 : Mem := ({ m1 with alloc := A2.upd (A2.upd m1.alloc m1.nid true) (m1.nid + 1) true,
                               nid := m1.nid + 2 } : Mem).set x ⟨true, some (.node t m1.nid (m1.nid + 1) [])⟩
    let ownMap' := fun b => if b = fr.next then [m1.nid, m1.nid + 1] else ownMap b
    ∃ fr' live',
      runOpsC [.drop x, .off x, .new x] fr live = some (fr', live') ∧
      FrameRel S m2 fr' live' ownMap' := by
  intro m1 m2 ownMap'
  obtain ⟨fr1, live1, hrun1, hrel1, _⟩ := tie_dropSlot hr hxS hst hd
  have hnext1 : fr1.next = fr.next := by
    rw [runOpsC_drop_off_fr hrun1]
  have hnone1 : ({ m with alloc := a' }.remove x).st x = none := by simp [Mem.remove, A2.upd]
  obtain ⟨fr2, live2, hstep2, hrel2⟩ := tie_letv_new hrel1 hxS hnone1 t (es := []) (Or.inl rfl)
  have hrun : runOpsC [.drop x, .off x, .new x] fr live = some (fr2, live2) := by
    have hcat : ([D.Op.drop x, .off x, .new x]) = [.drop x, .off x] ++ [.new x] := rfl
    rw [hcat, runOpsC_append, hrun1]
    simp [runOpsC, hstep2]
  have hmEq :
      ({ { m with alloc := a' }.remove x with
          alloc := A2.upd (A2.upd ({ m with alloc := a' }.remove x).alloc ({ m with alloc := a' }.remove x).nid true)
                    (({ m with alloc := a' }.remove x).nid + 1) true,
          nid := ({ m with alloc := a' }.remove x).nid + 2 } : Mem).set x
        ⟨true, some (.node t ({ m with alloc := a' }.remove x).nid (({ m with alloc := a' }.remove x).nid + 1) [])⟩
      = m2 := by
    cases m; simp [m2, m1, Mem.set, Mem.remove]
    funext u; by_cases h : u = x <;> simp [A2.upd, h]
  refine ⟨fr2, live2, hrun, ?_⟩
  rw [hmEq, hnext1] at hrel2
  exact hrel2

/-! ## Tie 8: Early exits (`A2.ExitAt` / `Step.blockExit`, covering `break`, `continue`, early `^`) -/

/-- Plain-scope exit chains (no `scopeD` destructors, which are outside the
    covered fragment): extracts the exact list of scopes left behind,
    **innermost first** (`x₁ :: x₂ :: ... :: xₖ`). -/
def exitScopes? : Stmt → Option (List Var)
  | .skip => some []
  | .scope x e => (exitScopes? e).map (fun xs => xs ++ [x])
  | _ => none

/-- Wrapping a statement in plain scopes `xs` (head = innermost scope, tail = outermost). -/
def wrapScopes : List Var → Stmt → Stmt
  | [], s => s
  | x :: xs, s => wrapScopes xs (.scope x s)

theorem exitScopes?_wrapScopes (xs : List Var) :
    exitScopes? (wrapScopes xs .skip) = some xs := by
  suffices ∀ (ys acc : List Var) (s : Stmt), exitScopes? s = some acc →
      exitScopes? (wrapScopes ys s) = some (acc ++ ys) from
    this xs [] .skip rfl
  intro ys
  induction ys with
  | nil => intro acc s h; simpa [wrapScopes] using h
  | cons y ys ihy =>
    intro acc s h
    have h' : exitScopes? (.scope y s) = some (acc ++ [y]) := by simp [exitScopes?, h]
    simpa [wrapScopes, List.append_assoc] using ihy (acc ++ [y]) (.scope y s) h'

/-- Every plain-scope `A2.ExitAt s n e` produces a `wrapScopes xs .skip` chain,
    where `xs` is the exact innermost-first list of scopes crossed by the exit. -/
def PlainExit (e : Stmt) : Prop := ∃ xs, e = wrapScopes xs .skip

/-- Multi-step unwinding of plain scopes `wrapScopes xs .skip` via `A2.Step.scopeSkip`
    (no sweep, matching a single function frame's local drops). -/
inductive UnwindN (P : Prog) : List Var → Mem → Mem → Prop
  | nil {m : Mem} : UnwindN P [] m m
  | cons {x : Var} {xs : List Var} {m m' : Mem} {sl : A2.Slot} {a' : Nat → Bool} :
      m.st x = some sl → A2.DropSlot m.alloc sl a' →
      UnwindN P xs ({ m with alloc := a' }.remove x) m' →
      UnwindN P (x :: xs) m m'

/-- `UnwindN` corresponds step-for-step to `A2.Steps0` on `wrapScopes xs .skip`! -/
theorem steps0_of_unwindN {P : Prog} {xs : List Var} {m m' : Mem} (hu : UnwindN P xs m m') :
    A2.Steps0 P m (wrapScopes xs .skip) (.ok m' .skip) := by
  induction hu with
  | nil => exact .refl
  | @cons x xs m m' sl a' hst hd _ ih =>
    have hstep : A2.Step P m (wrapScopes xs (.scope x .skip))
        (.ok ({ m with alloc := a' }.remove x) (wrapScopes xs .skip)) := by
      clear ih
      suffices ∀ (ys : List Var) (s s' : Stmt) (m1 m2 : Mem),
          A2.Step P m1 s (.ok m2 s') →
          A2.Step P m1 (wrapScopes ys s) (.ok m2 (wrapScopes ys s')) from
        this xs (.scope x .skip) .skip m _ (.scopeSkip hst hd)
      intro ys
      induction ys with
      | nil => intro _ _ _ _ h; exact h
      | cons y ys ihy => intro s s' m1 m2 h; exact ihy (.scope y s) (.scope y s') m1 m2 (.scopeIn h)
    exact .step hstep ih

/-- **Tie 8 (Early exits: `exit n`, `break`, `continue`, early `^`)**:
    Unwinding the scopes `xs` left behind by `A2.ExitAt` (innermost first)
    releases the **exact same blocks in the exact same order** as the D path
    `xs.flatMap (fun x => [.drop x, .off x])` and preserves `FrameRel`. -/
theorem tie_exit_scopes {P : Prog} {S : List Var} {xs : List Var} {m m' : Mem}
    {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat}
    (hxs : ∀ x ∈ xs, x ∈ S)
    (hr : FrameRel S m fr live ownMap)
    (hu : UnwindN P xs m m') :
    ∃ fr' live',
      runOpsC (xs.flatMap fun x => [.drop x, .off x]) fr live = some (fr', live') ∧
      FrameRel S m' fr' live' ownMap := by
  induction hu generalizing fr live with
  | nil => exact ⟨fr, live, rfl, hr⟩
  | @cons x xs m m' sl a' hst hd _ ih =>
    have hxS : x ∈ S := hxs x (List.mem_cons_self ..)
    obtain ⟨fr1, live1, hrun1, hrel1, _⟩ := tie_dropSlot hr hxS hst hd
    obtain ⟨fr2, live2, hrun2, hrel2⟩ := ih (fun y hy => hxs y (List.mem_cons_of_mem _ hy)) hrel1
    refine ⟨fr2, live2, ?_, hrel2⟩
    simp only [List.flatMap_cons, runOpsC_append, hrun1, Option.bind_some]
    exact hrun2

/-! ## Tie 9: Panic unwinding through the journal (`A2.Step.scopeP` ↔ `D.drainJ`) -/

/-- A2's panic unwinding across a stack of active plain scopes `xs` (head =
    innermost scope, tail = outermost): each scope runs `A2.Step.scopeP`
    (`DropSlot` + `remove x`), innermost first. -/
inductive UnwindP (P : Prog) : List Var → Mem → Mem → Prop
  | nil {m : Mem} : UnwindP P [] m m
  | cons {x : Var} {xs : List Var} {m m' : Mem} {sl : A2.Slot} {a' : Nat → Bool} :
      m.st x = some sl → A2.DropSlot m.alloc sl a' →
      UnwindP P xs ({ m with alloc := a' }.remove x) m' →
      UnwindP P (x :: xs) m m'

/-- `UnwindP` is witnessed directly by `A2.Step.scopeP` on `wrapScopes xs s`
    whenever `s` panics to `m1`. -/
theorem step_panic_of_unwindP {P : Prog} {xs : List Var} {m0 m1 m2 : Mem} {s : Stmt}
    (hp : A2.Step P m0 s (.panic m1)) (hu : UnwindP P xs m1 m2) :
    A2.Step P m0 (wrapScopes xs s) (.panic m2) := by
  induction hu generalizing s m0 with
  | nil => exact hp
  | @cons x xs m1 m2 sl a' hst hd _ ih =>
    exact ih (.scopeP hp hst hd)

private theorem drainGo_upd_flg_ne (fr : D.Fr) (x : Var) (b0 : Bool) :
    ∀ (ys : List Var) (live : List Nat), x ∉ ys →
      D.drainGo fr (ys.map fun y => (y, y)) live =
      D.drainGo ⟨fr.val, D.upd fr.flg x b0, fr.next⟩ (ys.map fun y => (y, y)) live
  | [], _, _ => rfl
  | y :: ys, live, hnot => by
    have hyx : y ≠ x := fun e => hnot (e ▸ List.mem_cons_self ..)
    have hnot' : x ∉ ys := fun h => hnot (List.mem_cons_of_mem _ h)
    simp only [List.map_cons, D.drainGo, D.upd, hyx, ↓reduceIte]
    by_cases hfl : fr.flg y = true
    · simp only [hfl, ↓reduceIte]
      cases fr.val y with
      | none => rfl
      | some b =>
        by_cases hbl : b ∈ live
        · simp only [hbl, ↓reduceIte]; exact drainGo_upd_flg_ne fr x b0 ys (live.erase b) hnot'
        · simp only [hbl, ↓reduceIte]
    · simp only [hfl]; exact drainGo_upd_flg_ne fr x b0 ys live hnot'

/-- **Tie 9 (Panic journal drain ↔ A2 panic unwinding)**:
    When `xs` is the frame's active scope stack (all in `S`, and every
    currently owned slot of `S` is in `xs`), A2's panic unwinding (`UnwindP` /
    `Step.scopeP` across `xs`) frees the same blocks as a journal drain over
    that stack, `D.drainGo fr (xs.map fun x => (x, x)) live`. The journal D3
    accepted at the `panicPt` need not list the slots in the scope stack's
    order; `tie_panic_accepted` relates that journal to A2 by the blocks it
    releases. Here:
    1. `D.drainJ fr (xs.map fun x => (x, x)) live = true` (every live block of
       the frame is released exactly once, no double free, no leak);
    2. After A2's panic unwinding finishes at `m'`, EVERY address owned by any
       live block of the frame is freed (`∀ b ∈ live, ∀ i ∈ ownMap b, m'.alloc i = false`). -/
theorem tie_panic_journal {P : Prog} {S : List Var} {xs : List Var} {m m' : Mem}
    {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat}
    (hxsS : ∀ x ∈ xs, x ∈ S)
    (hxsCov : ∀ x ∈ S, fr.flg x = true → x ∈ xs)
    (hr : FrameRel S m fr live ownMap)
    (hu : UnwindP P xs m m') :
    D.drainJ fr (xs.map fun x => (x, x)) live = true ∧
    (∀ b ∈ live, ∀ i ∈ ownMap b, m'.alloc i = false) := by
  -- First prove the general drain lemma without requiring full coverage at intermediate steps.
  suffices ∀ (ys : List Var) (m1 m2 : Mem) (fr1 : D.Fr) (live1 : List Nat),
      (∀ x ∈ ys, x ∈ S) →
      FrameRel S m1 fr1 live1 ownMap →
      UnwindP P ys m1 m2 →
      ∃ rem,
        D.drainGo fr1 (ys.map fun x => (x, x)) live1 = some rem ∧
        FrameRel S m2 ⟨fr1.val, fun u => if u ∈ ys then false else fr1.flg u, fr1.next⟩ rem ownMap ∧
        (∀ b ∈ live1, b ∉ rem → ∀ i ∈ ownMap b, m2.alloc i = false) ∧
        (∀ b ∈ rem, ∃ x ∈ S, x ∉ ys ∧ fr1.flg x = true ∧ fr1.val x = some b) by
    obtain ⟨rem, hD, _, hFreed, hRem⟩ := this xs m m' fr live hxsS hr hu
    have hremNil : rem = [] := by
      apply List.eq_nil_iff_forall_not_mem.mpr
      intro b hb
      obtain ⟨x, hxS, hxNot, hfx, _⟩ := hRem b hb
      exact hxNot (hxsCov x hxS hfx)
    refine ⟨by simp [D.drainJ, hD, hremNil], fun b hb => hFreed b hb (by simp [hremNil])⟩
  intro ys m1 m2 fr1 live1 hysS hr1 hu1
  induction hu1 generalizing fr1 live1 with
  | @nil m1 =>
    refine ⟨live1, rfl, ?_, fun _ _ h => absurd ‹_› h, fun b hb => ?_⟩
    · simpa using hr1
    · obtain ⟨x, hxS, _, _, hvx, hfx, _⟩ := hr1.held b hb
      exact ⟨x, hxS, by simp, hfx, hvx⟩
  | @cons x ys m1 m2 sl a' hst hd hrest ih =>
    have hxS : x ∈ S := hysS x (List.mem_cons_self ..)
    obtain ⟨frMid, liveMid, hrun1, hrelMid, hcase⟩ := tie_dropSlot hr1 hxS hst hd
    have hfrMid : frMid = ⟨fr1.val, D.upd fr1.flg x false, fr1.next⟩ :=
      runOpsC_drop_off_fr hrun1
    obtain ⟨rem, hDrest, hrelEnd, hFreedRest, hRemRest⟩ :=
      ih frMid liveMid (fun y hy => hysS y (List.mem_cons_of_mem _ hy)) hrelMid
    -- Notice `drainGo` only reads `fr1` at slots `y ∈ ys`; if `x ∈ ys`, `UnwindP` would have
    -- `m1'.st x = none`, contradicting `m1'.st x = some sl'`!
    have hxNotYs : x ∉ ys := by
      clear ih hDrest hrelEnd hFreedRest hRemRest hrun1 hrelMid hcase hfrMid
      intro hmem
      suffices ∀ (zs : List Var) (ma mb : Mem), UnwindP P zs ma mb →
          ∀ z ∈ zs, ma.st z = none → False from
        this ys ({ m1 with alloc := a' }.remove x) m2 hrest x hmem (by simp [Mem.remove, A2.upd])
      intro zs ma mb hup
      induction hup with
      | nil => intro z hz; cases hz
      | @cons w ws ma mb sw aw hsw _ _ ihw =>
        intro z hz hnone
        rcases List.mem_cons.mp hz with rfl | hz
        · rw [hsw] at hnone; cases hnone
        · by_cases hzw : z = w
          · subst hzw; rw [hsw] at hnone; cases hnone
          · exact ihw z hz (by simp [Mem.remove, A2.upd, hzw, hnone])
    have hDagree : D.drainGo fr1 (ys.map fun y => (y, y)) liveMid =
        D.drainGo frMid (ys.map fun y => (y, y)) liveMid := by
      rw [hfrMid]; exact drainGo_upd_flg_ne fr1 x false ys liveMid hxNotYs
    have hflgEnd :
        (fun u => if u ∈ ys then false else frMid.flg u) =
        (fun u => if u ∈ x :: ys then false else fr1.flg u) := by
      funext u; rw [hfrMid]
      by_cases hux : u = x
      · subst hux; simp [D.upd]
      · simp [D.upd, hux]
    have hrelEnd' :
        FrameRel S m2 ⟨fr1.val, fun u => if u ∈ x :: ys then false else fr1.flg u, fr1.next⟩ rem ownMap := by
      rw [hflgEnd] at hrelEnd
      simpa [hfrMid] using hrelEnd
    -- Show `m2.alloc` only ever clears bits from `({ m1 with alloc := a' }.remove x).alloc = a'`.
    have hmono : ∀ (zs : List Var) (ma mb : Mem), UnwindP P zs ma mb →
        ∀ i, ma.alloc i = false → mb.alloc i = false := by
      intro zs ma mb hup
      induction hup with
      | nil => intro _ h; exact h
      | @cons w ws ma mb sw aw _ hdw _ ihw =>
        intro i hi
        apply ihw i
        cases hdw with
        | owned hf =>
          have ⟨haq, _, _⟩ := frees_eq_clearIds.1 hf
          simp [Mem.remove, haq, clearIds_apply, hi]
        | moved => simpa [Mem.remove] using hi
        | borrowed => simpa [Mem.remove] using hi
    have hown1 := hr1.ownIff x hxS
    rw [hst] at hown1
    cases sl with
    | mk ox vx =>
      cases ox with
      | false =>
        obtain ⟨rfl, rfl⟩ := hcase
        refine ⟨rem, ?_, hrelEnd', hFreedRest, ?_⟩
        · simp only [List.map_cons, D.drainGo, hown1, Bool.false_eq_true, ↓reduceIte]
          rw [hDagree]; exact hDrest
        · intro b hb
          obtain ⟨y, hyS, hyNot, hfyM, hvyM⟩ := hRemRest b hb
          rw [hfrMid] at hfyM hvyM
          have hyx : y ≠ x := fun e => by subst e; simp [D.upd] at hfyM
          simp only [D.upd, hyx, ↓reduceIte] at hfyM
          exact ⟨y, hyS, by simp [hyx, hyNot], hfyM, hvyM⟩
      | true =>
        cases vx with
        | none =>
          obtain ⟨rfl, rfl⟩ := hcase
          refine ⟨rem, ?_, hrelEnd', hFreedRest, ?_⟩
          · simp only [List.map_cons, D.drainGo, hown1, Bool.false_eq_true, ↓reduceIte]
            rw [hDagree]; exact hDrest
          · intro b hb
            obtain ⟨y, hyS, hyNot, hfyM, hvyM⟩ := hRemRest b hb
            rw [hfrMid] at hfyM hvyM
            have hyx : y ≠ x := fun e => by subst e; simp [D.upd] at hfyM
            simp only [D.upd, hyx, ↓reduceIte] at hfyM
            exact ⟨y, hyS, by simp [hyx, hyNot], hfyM, hvyM⟩
        | some v =>
          rcases hcase with ⟨_, hfx0, hliveMid, haEq0⟩ | ⟨b0, hb0L, hvx0, hfx0, hids0, hliveMid, haEq0⟩
          · rw [hliveMid] at hDagree hDrest hFreedRest
            refine ⟨rem, ?_, hrelEnd', hFreedRest, ?_⟩
            · simp only [List.map_cons, D.drainGo, hfx0, Bool.false_eq_true, ↓reduceIte]
              rw [hDagree]; exact hDrest
            · intro b hb
              obtain ⟨y, hyS, hyNot, hfyM, hvyM⟩ := hRemRest b hb
              rw [hfrMid] at hfyM hvyM
              have hyx : y ≠ x := fun e => by subst e; simp [D.upd] at hfyM
              simp only [D.upd, hyx, ↓reduceIte] at hfyM
              exact ⟨y, hyS, by simp [hyx, hyNot], hfyM, hvyM⟩
          · refine ⟨rem, ?_, hrelEnd', ?_, ?_⟩
            · simp only [List.map_cons, D.drainGo, hfx0, hvx0, hb0L, ↓reduceIte]
              rw [← hliveMid, hDagree]; exact hDrest
            · intro b hb hbn i hi
              by_cases hbb0 : b = b0
              · subst hbb0
                apply hmono ys ({ m1 with alloc := a' }.remove x) m2 hrest i
                simp [Mem.remove, haEq0, clearIds_apply, hi]
              · exact hFreedRest b (by rw [hliveMid]; exact hr1.nodup.mem_erase_iff.mpr ⟨hbb0, hb⟩) hbn i hi
            · intro b hb
              obtain ⟨y, hyS, hyNot, hfyM, hvyM⟩ := hRemRest b hb
              rw [hfrMid] at hfyM hvyM
              have hyx : y ≠ x := fun e => by subst e; simp [D.upd] at hfyM
              simp only [D.upd, hyx, ↓reduceIte] at hfyM
              exact ⟨y, hyS, by simp [hyx, hyNot], hfyM, hvyM⟩

/-- **Tie 9b (the accepted journal)**: at a `panicPt` D3 accepted (`panicOK`
    under `AbsInv`), draining the frame's recorded journal `st.jr` releases
    every live block exactly once (`panicOK_sound`), and A2's unwinding of the
    scope stack frees every address those same blocks own. The two release the
    same set of blocks, the frame's `live`; their order is not compared. -/
theorem tie_panic_accepted {P : Prog} {S : List Var} {xs : List Var} {m m' : Mem}
    {abs : D.Abs} {st : D.JState} {ownMap : Nat → List Nat}
    (hi : D.AbsInv abs st) (hp : D.panicOK abs = true)
    (hxsS : ∀ x ∈ xs, x ∈ S)
    (hxsCov : ∀ x ∈ S, st.fr.flg x = true → x ∈ xs)
    (hr : FrameRel S m st.fr st.live ownMap)
    (hu : UnwindP P xs m m') :
    D.drainJ st.fr st.jr st.live = true ∧
    (∀ b ∈ st.live, ∀ i ∈ ownMap b, m'.alloc i = false) :=
  ⟨D.panicOK_sound hi hp, (tie_panic_journal hxsS hxsCov hr hu).2⟩

/-! ## Tie 10: Frame-end leak freedom from D's acceptance -/

/-- **Tie 10 (No leak at return)**: Whenever a frame satisfies `FrameRel S m fr live ownMap`
    and D's return condition holds (`live.isEmpty = true`, as guaranteed by
    `D.validated_safe` / `D.checkCFG_sound`), no slot of `S` owns any live heap
    address in A2 (`v.ids = []`). -/
theorem tie_frame_end_no_leak {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    (hempty : live.isEmpty = true) :
    ∀ x ∈ S, ∀ v, m.st x = some ⟨true, some v⟩ → v.ids = [] := by
  intro x hxS v hst
  have hown := hr.ownIff x hxS
  rw [hst] at hown
  rcases hown with ⟨hv0, _⟩ | ⟨b, hbL, _, _, _⟩
  · exact hv0
  · have hnil : live = [] := List.isEmpty_iff.mp hempty
    rw [hnil] at hbL
    cases hbL

/-! ## Concrete witnesses applying the tie theorems -/

/-- Witness 1: allocate `x = new int`, move `y = x`, then exit scope `[y, x]`
    (innermost first): D's accepted path matches A2's exact steps and leaves
    no slot owning a value and all heap addresses freed. -/
theorem tie_witness_move_and_exit :
    let S : List Var := [0, 1]
    ∃ (m1 m2 m3 : Mem) (fr3 : D.Fr) (live3 : List Nat) (ownMap3 : Nat → List Nat),
      FrameRel S m3 fr3 live3 ownMap3 ∧
      live3 = [] ∧
      m1.st 0 = some ⟨true, some (.node .int 0 1 [])⟩ ∧
      m2.st 0 = some ⟨true, none⟩ ∧
      m2.st 1 = some ⟨true, some (.node .int 0 1 [])⟩ ∧
      (∀ x ∈ S, ∀ v, m3.st x ≠ some ⟨true, some v⟩) ∧
      (∀ i, m3.alloc i = false) := by
  intro S
  let m0 : Mem := ⟨fun _ => false, 0, 2, fun _ => none, fun _ => none, fun _ => none, fun _ => false⟩
  have hr0 := frameRel_empty S 2
  obtain ⟨fr1, live1, h1, hr1⟩ := tie_letv_new hr0 (x := 0) (by simp [S]) rfl .int (es := []) (Or.inl rfl)
  obtain ⟨fr2, live2, h2, hlive2, hr2⟩ :=
    tie_letv_move hr1 (x := 1) (y := 0) (v := .node .int 0 1 []) (by simp [S]) (by simp [S]) (by decide)
      (by simp [Mem.set, A2.upd]) (by simp [Mem.set, A2.upd])
  -- Unwind scopes `[1, 0]` (innermost `1` first, then `0`)
  let m1 : Mem := ({ m0 with alloc := A2.upd (A2.upd m0.alloc 0 true) 1 true, nid := 2 } : Mem).set 0
    ⟨true, some (.node .int 0 1 [])⟩
  let m2 : Mem := (m1.set 0 ⟨true, none⟩).set 1 ⟨true, some (.node .int 0 1 [])⟩
  have hf1 : A2.Frees m2.alloc (.node .int 0 1 []) (A2.upd (A2.upd m2.alloc 0 false) 1 false) :=
    .node (by simp [m2, m1, m0, Mem.set, A2.upd])
          (by simp [m2, m1, m0, Mem.set, A2.upd])
          .nil
  let m2a : Mem := ({ m2 with alloc := A2.upd (A2.upd m2.alloc 0 false) 1 false }.remove 1)
  let m3 : Mem := m2a.remove 0
  have hu : UnwindN [] [1, 0] m2 m3 :=
    .cons (x := 1) (by simp [m2, Mem.set, A2.upd]) (.owned hf1)
      (.cons (x := 0) (by simp [Mem.remove, m2, Mem.set, A2.upd]) .moved .nil)
  obtain ⟨fr3, live3, h3, hr3⟩ :=
    tie_exit_scopes (xs := [1, 0]) (by intro z hz; simp [S] at hz ⊢; exact hz.symm) hr2 hu
  have hlive3 : live3 = [] := by
    simp [D.stepC, D.Fr.init] at h1
    obtain ⟨rfl, rfl⟩ := h1
    simp [runOpsC, D.stepC, D.upd] at h2
    obtain ⟨rfl, rfl⟩ := h2
    simp [runOpsC, D.stepC, D.upd] at h3
    exact h3.2
  refine ⟨m1, m2, m3, fr3, live3, _, hr3, hlive3,
    by simp [m1, Mem.set, A2.upd],
    by simp [m2, Mem.set, A2.upd],
    by simp [m2, Mem.set, A2.upd],
    fun x hx v => by simp [S] at hx; rcases hx with rfl | rfl <;> simp [m3, m2a, Mem.remove, A2.upd], ?_⟩
  intro i
  by_cases h0 : i = 0 <;> by_cases h1i : i = 1 <;> simp [m3, m2a, m2, m1, m0, Mem.remove, Mem.set, A2.upd, h0, h1i]

/-- Witness 2: allocate `x = new int`, move `y = x`, then panic while scopes `[y, x]`
    are active: D3's panic journal drain `D.drainJ` succeeds and A2's `UnwindP`
    frees all owned heap addresses. -/
theorem tie_witness_panic_journal :
    ∃ (m2 m3 : Mem) (fr2 : D.Fr) (live2 : List Nat),
      UnwindP [] [1, 0] m2 m3 ∧
      D.drainJ fr2 [(1, 1), (0, 0)] live2 = true ∧
      (∀ i, m3.alloc i = false) := by
  let m0 : Mem := ⟨fun _ => false, 0, 2, fun _ => none, fun _ => none, fun _ => none, fun _ => false⟩
  let S : List Var := [0, 1]
  have hr0 := frameRel_empty S 2
  obtain ⟨fr1, live1, _, hr1⟩ := tie_letv_new hr0 (x := 0) (by simp [S]) rfl .int (es := []) (Or.inl rfl)
  obtain ⟨fr2, live2, _, _, hr2⟩ :=
    tie_letv_move hr1 (x := 1) (y := 0) (v := .node .int 0 1 []) (by simp [S]) (by simp [S]) (by decide)
      (by simp [Mem.set, A2.upd]) (by simp [Mem.set, A2.upd])
  let m1 : Mem := ({ m0 with alloc := A2.upd (A2.upd m0.alloc 0 true) 1 true, nid := 2 } : Mem).set 0
    ⟨true, some (.node .int 0 1 [])⟩
  let m2 : Mem := (m1.set 0 ⟨true, none⟩).set 1 ⟨true, some (.node .int 0 1 [])⟩
  have hf1 : A2.Frees m2.alloc (.node .int 0 1 []) (A2.upd (A2.upd m2.alloc 0 false) 1 false) :=
    .node (by simp [m2, m1, m0, Mem.set, A2.upd])
          (by simp [m2, m1, m0, Mem.set, A2.upd])
          .nil
  let m2a : Mem := ({ m2 with alloc := A2.upd (A2.upd m2.alloc 0 false) 1 false }.remove 1)
  let m3 : Mem := m2a.remove 0
  have hup : UnwindP [] [1, 0] m2 m3 :=
    .cons (x := 1) (by simp [m2, Mem.set, A2.upd]) (.owned hf1)
      (.cons (x := 0) (by simp [Mem.remove, m2, Mem.set, A2.upd]) .moved .nil)
  have ⟨hdrain, _⟩ := tie_panic_journal (xs := [1, 0])
    (by intro z hz; simp [S] at hz ⊢; exact hz.symm)
    (by intro z hz _; simp [S] at hz; simp [hz.symm])
    hr2 hup
  refine ⟨m2, m3, fr2, live2, hup, hdrain, ?_⟩
  intro i
  by_cases h0 : i = 0 <;> by_cases h1i : i = 1 <;> simp [m3, m2a, m2, m1, m0, Mem.remove, Mem.set, A2.upd, h0, h1i]

end D.Tie

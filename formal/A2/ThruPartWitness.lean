module

public import A2.ThruFwdWitness

@[expose] public section

/-! # AGORA-1316 (stage 4b): a part of an owner handed to a part parameter

    @ put ( Vec i ) a → i { ( vec_push [i] a 7 )  ^ 0 }
    : ( Vec ( Vec i ) ) t …   ( put arr )     -- `arr` a part lent out of `t`

`put` is `add` (`A2/ThruAddWitness.lean`) with its `thru` parameter a part
one (`Fn.thruPart = [0]`). Its body is `add`'s, typed the same way
(`put_ok`). The caller hands it `arr`, a live borrow of a part of `t`
(`⟨t, .inner⟩`, jira's `json_obj_get` result): `CallT` asks `ThruCallOK`,
met (`call_put`). The argument reaches its root `t` otherwise than whole
(`argKindOf = .inner`), so the parameter must be a part one, and no other
live binding is hit by a `.drop` of `t`. Where the call places the body, the
push through the region ends every dependency inside `t`, `arr` with them
(`post_arr`); the call then stores the parameter, the borrow of `t` it still
is, back to `arr`, which is live again (AGORA-1528: `post_direct`). A second live view of `t`'s elements beside
`arr` is refused (`refused`). Preservation (`A2.preserve`) covers such a call
(`CallInv.callCase`, through `RSetup.callT_ren`'s lift of `σ q = [⟨t, .inner⟩]`). -/

namespace A2.ThruPartWitness

open A2.ThruClosureWitness (R0)
open A2.ThruAddWitness (vi add add_thruOK body_typed)

/-- `put`: `add` with its `thru` parameter a part one. -/
def put : Fn := { add with thruPart := [0] }

def P : Prog := [put]

theorem put_thruOn : put.thruOn = [0] := rfl

/-- `put`'s body is `add`'s, in the same view (`sigCtxT put = sigCtxT add`). -/
theorem put_ok {Q : Prog} : FnOK Q put := by
  obtain ⟨Δ, hb, hfl, hr, h0⟩ := body_typed (Q := Q)
  refine ⟨rfl, by decide, by decide, rfl, KeepOK.nil rfl, by simp [put, add], ?_, by simp [put, add],
    by simp [put, add], by simp [put, add], by simp [put, add], by simp [put, add], ?_, Δ, hb, hfl, ?_, ?_⟩
  · intro pt hpt; simp [put, add] at hpt; subst hpt; simp [vi, Ty.ok]
  · exact dtorParamsOK_of (by simp [put, add, vi, Ty.holdsDtor]) (by simp [put, add])
  · exact ⟨{ intE with mode := R0.mode }, by simpa [put, add] using hr, rfl, rfl, by simp [R0, resMode, put, add],
      by simp [intE], by simp [intE], by simp [put, add]⟩
  · refine ⟨?_, fun p hp => by
      have : p = 0 := List.mem_singleton.mp (show p ∈ [0] from hp)
      subst this; exact h0.trans A2.ThruAddWitness.sig0.symm⟩
    intro i hi b hb; simp [put, add] at hi; subst hi; simp [put, add] at hb

theorem put_thruOK : thruOK put := add_thruOK

/-! ### The caller: `arr`, a part lent out of the owner `t` -/

def vvi : Ty := .vec vi

/-- `t`: a live owner of a vector of vectors. -/
def Et : Entry := ⟨vvi, .own, true, [], [], false, false, false, false⟩

/-- `arr`: a live borrow of a part of `t`. -/
def Earr : Entry := ⟨vi, .bor, true, [⟨0, .inner⟩], [], false, false, false, false⟩

def K : Ctx := fun w => if w = 0 then some Et else if w = 1 then some Earr else none

theorem argE_arr : argE K 1 = Earr := rfl
theorem argE_t : argE K 0 = Et := rfl

theorem K_cases : ∀ w E, K w = some E → (w = 0 ∧ E = Et) ∨ (w = 1 ∧ E = Earr) := fun w E hw => by
  simp only [K] at hw
  split at hw
  · cases hw; exact Or.inl ⟨by assumption, rfl⟩
  · split at hw
    · cases hw; exact Or.inr ⟨by assumption, rfl⟩
    · cases hw

/-- `arr`'s root is `t`, reached as a part. -/
theorem root_arr : argRootOf K ([1].getD 0 0) = 0 :=
  argRootOf_eq_of (k := .inner) (by simp [argE_arr, Earr]) (by simp [argE_arr, Earr, memDeps, Kind.isName])

theorem kind_arr : argKindOf K ([1].getD 0 0) = .inner :=
  argKindOf_eq_of (r := 0) (by simp [argE_arr, Earr]) (by simp [argE_arr, Earr, memDeps, Kind.isName])

theorem part_arr : argPart K ([1].getD 0 0) := Or.inl (by rw [kind_arr]; simp)

theorem thruEff_t : thruEff K 0 .drop = .drop := by simp [thruEff, argE_t, Et]

theorem mutNames_K : mutNames K [1] = [] := by
  simp [mutNames, argNames, argE_arr, Earr, Entry.vdeps, Mode.ownSlot, nameDeps, Kind.isName]

theorem callR_K : callR K [1] = [] := by
  simp [callR, argE_arr, Earr, memDeps, roots]

/-- What the call asks of `arr` and its root `t`: `t` a live owner no other live
    binding a `.drop` of it ends, `arr` a live borrow of a part of it, at a
    part parameter. -/
theorem thruArgs_put : ThruArgsOK K [] put [1] := by
  intro p hp
  rw [put_thruOn] at hp; simp at hp; subst hp
  rw [root_arr, thruEff_t]
  refine ⟨Et, rfl, Or.inl rfl, Or.inl ⟨Or.inl rfl, rfl, rfl, by simp [Et, vvi]⟩, by simp, rfl,
    DtorSafe.of_none (fun w E hw => by rcases K_cases w E hw with ⟨_, rfl⟩ | ⟨_, rfl⟩ <;> rfl) _ _ _,
    fun w E hw _ hex => ?_, fun j hj hjp _ _ => ?_, fun j hj hjp => ?_, fun i hi => ?_, fun d hd => ?_,
    by simp [argE_arr, Earr, roots], fun d hd _ => ?_,
    Or.inr ⟨Earr, rfl, rfl, fun h => absurd h (by rw [kind_arr]; simp), by simp [Earr, memDeps],
      by simp [Earr, vi], by rw [kind_arr]; simp [Kind.viaPay]⟩,
    fun _ => by simp [put], fun hm => by simp [Et] at hm⟩
  · rcases K_cases w E hw with ⟨_, rfl⟩ | ⟨rfl, rfl⟩
    · simp [hits, Et, Entry.vdeps, Mode.ownSlot]
    · rcases hex with hex | hex
      · exact absurd rfl hex
      · exact absurd part_arr hex
  · simp at hj; omega
  · simp at hj; omega
  · simp [put, add] at hi; subst hi; exact ⟨fun h => by simp [put, add] at h, fun b h => by simp [put, add] at h⟩
  · rw [mutNames_K] at hd; cases hd
  · simp [argE_arr, Earr] at hd; subst hd; rfl

/-- **`( put arr )` is well typed**: `CallT` meets a part of an owner at a
    part parameter. -/
theorem call_put : CallT P K [] 0 [1] (callRes K put [1]) (callPost K put [1]) := by
  refine ⟨put, rfl, rfl, fun i hi => ?_, ?_, ?_, rfl, rfl,
    fun _ => Or.inl (callR_regions_of_nil callR_K),
    fun _ => ⟨put_thruOK, ?_, rfl, by simp [put, add, Fn.thruOn], Or.inl rfl, argMemF_nil callR_K⟩, thruArgs_put⟩
  · simp [put, add] at hi; subst hi
    exact ⟨Earr, rfl, rfl, rfl, fun h => by simp [put, add, PMode.moves] at h, fun h => by simp [put, add] at h⟩
  · intro d hd; rw [mutNames_K] at hd; cases hd
  · refine ⟨fun i hi => ?_, fun d hd => (by rw [mutNames_K] at hd; cases hd), fun i hi b hb => ?_⟩
    · simp [put, add] at hi; subst hi; exact ⟨fun h => by simp [put, add] at h, fun b h => by simp [put, add] at h⟩
    · simp [put, add] at hi; subst hi; simp [put, add] at hb
  · intro g hg; simp [put, add, Stmt.calls] at hg

/-- **After the call `arr` is dead**: the change inside `t`'s elements where
    the call places the body ends it; `t` lives on. -/
theorem post_arr : callPost K put [1] 1 = some { Earr with live := false } ∧ callPost K put [1] 0 = some Et := by
  have hpost : callPost K put [1] = A2.kill .drop false 0 K := by
    unfold callPost
    rw [mutNames_K]
    show callPostAux K put [1] [(.inp, vi)] [1] 0 K = _
    have hr1 : argRootOf K 1 = 0 := root_arr
    simp only [callPostAux, put_thruOn, show put.thruPart = [0] from rfl, List.contains_cons, List.contains_nil,
      beq_self_eq_true, Bool.true_or, and_self, ↓reduceIte, hr1, thruEff_t]
  rw [hpost]
  refine ⟨?_, ?_⟩
  · simp [A2.kill, K, killE, hits, Earr, Entry.vdeps, Mode.ownSlot, Eff.kills, vi]
  · simp [A2.kill, K, killE, hits, Et, Entry.vdeps, Mode.ownSlot]

/-! ### A second live view of `t`'s elements beside `arr`: refused -/

def K' : Ctx := fun w => if w = 0 then some Et else if w = 1 then some Earr else if w = 2 then some Earr else none

/-- With another live part of `t` (`2`) beside `arr`, the call is refused: a
    `.drop` of `t` would end it. -/
theorem refused : ¬ ThruArgsOK K' [] put [1] := by
  intro h
  obtain ⟨_, _, _, _, _, _, _, hno, _⟩ := h 0 (by rw [put_thruOn]; simp)
  have hr : argRootOf K' ([1].getD 0 0) = 0 :=
    argRootOf_eq_of (k := .inner) (by simp [argE, K', Earr]) (by simp [argE, K', Earr, memDeps, Kind.isName])
  have hte : thruEff K' 0 .drop = .drop := by simp [thruEff, argE, K', Et]
  have := hno 2 Earr rfl rfl (Or.inl (by simp))
  rw [hr, hte] at this
  simp [hits, Earr, Entry.vdeps, Mode.ownSlot, Eff.kills, vi] at this

/-! ### AGORA-1528: `arr` is live again after the direct call

The call stores `put`'s parameter back to `arr` (`callIn`'s `backS`), so its
own context ends with `arr` the borrow of `t` it was: a second `( put arr )`,
or a read of `arr`, is typed as the first was. -/

theorem bk_put : put.bkArgs [1] = [1] := rfl

theorem back_put : BackOK K [] put [1] := by
  intro a ha; rw [bk_put] at ha; simp at ha; subst ha; exact ⟨rfl, by simp⟩

/-- The context after the direct call. -/
def K2 : Ctx := backC K [1] [1] (callPost K put [1])

theorem call_direct : CallBT P K [] 0 [1] (callRes K put [1]) K2 := ⟨put, _, rfl, call_put, back_put, rfl⟩

/-- **`arr` is live, the borrow it was, and `t` its owner still**: the
    direct call's context is the one it began in. -/
theorem post_direct : K2 1 = some Earr ∧ K2 0 = some Et := by
  refine ⟨?_, ?_⟩
  · rw [K2, backC_of_mem (by simp)]
    have hr : argRootOf K 1 = 0 := root_arr
    have hk : argKindOf K 1 = .inner := kind_arr
    simp [backE, hr, hk, argNames, argE_arr, Earr, Entry.vdeps, Mode.ownSlot, nameDeps, Kind.isName, Kind.coarse]
  · rw [K2, backC_of_not (by simp)]; exact post_arr.2

/-- An owner handed over as it is, not lent, is refused: the write-back
    stores a borrow. -/
theorem owner_refused : ¬ BackOK K [] put [0] := by
  intro h; have := (h 0 (show (0 : Nat) ∈ [0] from List.mem_singleton_self _)).1; simp [argE_t, Et] at this

end A2.ThruPartWitness

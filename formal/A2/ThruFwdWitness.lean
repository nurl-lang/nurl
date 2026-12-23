module

public import A2.ThruAddWitness

@[expose] public section

/-! # AGORA-1316 (stage 4a): a `thru` callee that passes its `thru` parameter on

    @ fwd ( Vec i ) t → i { : i _r ( add t )  ^ 0 }

`fwd`'s parameter `t` is `thru`, and `fwd` hands it on to `add`, itself a
`thru` function (`A2/ThruAddWitness.lean`). Where `fwd` is typed, `t` is a
borrow of the whole of its region `π 0 = 3` (`sigCtxT`), so the call's
`thru` argument has that region as its root (`argRootOf`, `ThruRootDo`'s
region case). The call passes no views (`callR = []`), and `fwd` calls
through-changing code only in `thru` functions (`ThruCallOK`). So `fwd` is
well typed (`fwd_ok`). Where a call places `fwd`'s body, the region stands
for the caller's root, and the call there is the owner case
(`RSetup.callT_ren`): preservation (`A2.preserve`) covers it. -/

namespace A2.ThruFwdWitness

open A2.ThruClosureWitness (Calm R0 assign_typed r0_exit r0_setE r0_killNames)
open A2.ThruAddWitness (vi add Ea Er sig0 sig1 sig2 sig3 sig_cases calm_sig add_thruOK add_ok add_thruOn
  K Ev callR_K mutNames_K thruArgs_ok)

/-- `fwd`: `t` is 0, the result 1, the call's result 2; `t`'s region is 3. -/
def fwd : Fn := { add with body := .letcall 2 0 [0] (.assign 1 (.expr (.lit 0))) }

def P : Prog := [add, fwd]

theorem fwd_thruOn : fwd.thruOn = [0] := rfl

/-- `fwd`'s view is `add`'s: the signatures agree. -/
theorem sigCtxT_fwd : sigCtxT fwd = sigCtxT add := rfl

/-- `t`'s root, where `fwd` is typed: its region. -/
theorem root_t : argRootOf (sigCtxT fwd) ([0].getD 0 0) = 3 := by
  rw [sigCtxT_fwd]
  exact argRootOf_eq_of (k := .self) (by simp [argE, sig0, Ea]) (by simp [argE, sig0, Ea, memDeps, Kind.isName])

theorem kind_t : argKindOf (sigCtxT fwd) ([0].getD 0 0) = .self := by
  rw [sigCtxT_fwd]
  exact argKindOf_eq_of (r := 3) (by simp [argE, sig0, Ea]) (by simp [argE, sig0, Ea, memDeps, Kind.isName])

theorem argE_t : argE (sigCtxT fwd) 0 = Ea := by simp [argE, sigCtxT_fwd, sig0]

theorem mutNames_t : mutNames (sigCtxT fwd) [0] = [] := by
  simp [mutNames, argNames, argE_t, Ea, Entry.vdeps, Mode.ownSlot, nameDeps, Kind.isName]

theorem callR_t : callR (sigCtxT fwd) [0] = [] := by
  simp [callR, argE_t, Ea, memDeps, roots]

/-- What the call asks of `t` and its root, the region: no live binding a
    `.drop` of the region ends (`t` depends on it by its handle alone), and
    `t` a live borrow of the whole of it, of its type, holding nothing. -/
theorem thruArgs_t : ThruArgsOK (sigCtxT fwd) [] add [0] := by
  intro p hp
  rw [add_thruOn] at hp; simp at hp; subst hp
  -- (`t` hands on its region, a `thru` region: a part where a call places
  -- `fwd`'s body, so the end at it takes no other binding along)
  have hpart : argPart (sigCtxT fwd) ([0].getD 0 0) :=
    Or.inr ⟨by rw [root_t, sigCtxT_fwd]; simp [argE, sig3, Er], by rw [root_t, sigCtxT_fwd]; simp [argE, sig3, Er, vi]⟩
  have hte : thruEff (sigCtxT add) 3 .drop = .replace := by simp [thruEff, argE, sig3, Er, vi]
  have hk := kind_t
  rw [root_t, sigCtxT_fwd, hte]
  refine ⟨Er, sig3, Or.inr rfl, Or.inr ⟨rfl, rfl⟩, by simp, rfl,
    fun w E hw _ _ => by have := calm_sig w E hw; simp_all, fun w E hw hl hex => ?_, fun j hj hjp _ _ => ?_,
    fun j hj hjp => ?_, fun i hi => ?_, fun d hd => ?_, ?_, ?_, ?_, fun h => absurd hk h, fun _ => ?_⟩
  · rcases sig_cases w with ⟨h, rfl⟩ | ⟨h, rfl⟩ | ⟨h, rfl⟩ | h <;> rw [h] at hw <;> cases hw
    · rcases hex with hex | hex
      · exact absurd rfl hex
      · exact absurd hpart hex
    · simp [hits, R0, Entry.vdeps, Mode.ownSlot]
    · simp [Er] at hl
  · simp at hj; omega
  · simp at hj; omega
  · simp [add] at hi; subst hi; exact ⟨fun h => by simp [add] at h, fun b h => by simp [add] at h⟩
  · rw [← sigCtxT_fwd, mutNames_t] at hd; cases hd
  · simp [argE, sig0, Ea, roots]
  · intro d hd hdr; simp [argE, sig0, Ea] at hd; subst hd; rfl
  · exact Or.inr ⟨Ea, sig0, rfl, fun _ => rfl, by simp [Ea, memDeps], by simp [Ea, vi],
      by rw [show argKindOf (sigCtxT add) ([0].getD 0 0) = .self from hk]; simp [Kind.viaPay]⟩
  · -- (no borrowed parameter in `add`'s view)
    intro q E hq hm
    rcases sig_cases q with ⟨h, rfl⟩ | ⟨h, rfl⟩ | ⟨h, rfl⟩ | h <;> rw [h] at hq <;> cases hq <;>
      simp [Ea, R0, Er] at hm

/-- **`( add t )`, inside `fwd`, is well typed**: a `thru` parameter passed
    on to a `thru` function. -/
theorem call_t : CallT P (sigCtxT fwd) [] 0 [0] (callRes (sigCtxT fwd) add [0]) (callPost (sigCtxT fwd) add [0]) := by
  refine ⟨add, rfl, rfl, fun i hi => ?_, ?_, ?_, rfl, rfl,
    fun _ => Or.inl (callR_regions_of_nil callR_t),
    fun _ => ⟨add_thruOK, ?_, rfl, by simp [add], Or.inl rfl, argMemF_nil callR_t⟩, thruArgs_t⟩
  · simp [add] at hi; subst hi
    exact ⟨Ea, by simp [sigCtxT_fwd, sig0], rfl, rfl, fun h => by simp [add, PMode.moves] at h,
      fun h => by simp [add] at h⟩
  · intro d hd; rw [mutNames_t] at hd; cases hd
  · refine ⟨fun i hi => ?_, fun d hd => (by rw [mutNames_t] at hd; cases hd), fun i hi b hb => ?_⟩
    · simp [add] at hi; subst hi; exact ⟨fun h => by simp [add] at h, fun b h => by simp [add] at h⟩
    · simp [add] at hi; subst hi; simp [add] at hb
  · intro g hg; simp [add, Stmt.calls] at hg

/-! ### `fwd` is well typed -/

/-- The call changes nothing `fwd` sees by name: its context after is its own. -/
theorem callPost_t : callPost (sigCtxT fwd) add [0] = sigCtxT fwd := by
  simp [callPost, callPostAux, add, mutNames_t, killNames]

theorem calm_fwd : Calm (sigCtxT fwd) := by rw [sigCtxT_fwd]; exact calm_sig

theorem body_fwd : ∃ Δ, StmtT P .none (sigCtxT fwd) [] fwd.body Δ ∧
    (∀ v E, Δ v = some E → E.dtor = false ∧ E.dbind = false) ∧
    Δ 1 = some { intE with mode := R0.mode } := by
  have hc2 : Calm (A2.setE (callPost (sigCtxT fwd) add [0]) 2 (callRes (sigCtxT fwd) add [0])) := by
    rw [callPost_t]; exact calm_fwd.setE (by simp [callRes, resMode, add])
  have h1 : (A2.setE (callPost (sigCtxT fwd) add [0]) 2 (callRes (sigCtxT fwd) add [0])) 1 = some R0 := by
    simp only [A2.setE, upd, callPost_t]; rw [sigCtxT_fwd]; simp [sig1]
  have hs := assign_typed (Q := P) hc2 h1
  have hD : Calm (A2.setE (kill .replace false 1
      (A2.setE (callPost (sigCtxT fwd) add [0]) 2 (callRes (sigCtxT fwd) add [0]))) 1 { intE with mode := R0.mode }) :=
    (hc2.kill _ _ _).setE (by simp [intE, R0])
  have hl := StmtT.letcall (P := P) (ξ := .none) (x := 2) (f := 0) (args := [0]) (F := [])
    (s := .assign 1 (.expr (.lit 0))) (Γ := sigCtxT fwd) rfl (by rw [sigCtxT_fwd]; exact sig2) (by simp) call_t.backWhole hs.ofNone
    (hD.endOK 2) (fun fn hf ho _ => by simp [P] at hf; subst hf; simp [add] at ho)
    (fun d hd => by rw [mutNames_t] at hd; cases hd)
  refine ⟨_, hl, fun v E hv => ?_, by
    simp [A2.exitScope, A2.setE, upd, A2.kill, killE, hits, intE, R0, Entry.vdeps, Mode.ownSlot]⟩
  exact (hD.exitScope 2 v E hv).2

theorem fwd_ok : FnOK P fwd := by
  obtain ⟨Δ, hb, hfl, hr⟩ := body_fwd
  refine ⟨rfl, by decide, by decide, rfl, KeepOK.nil rfl, by simp [fwd, add], ?_, by simp [fwd, add],
    by simp [fwd, add], by simp [fwd, add], by simp [fwd, add], by simp [fwd, add], ?_, Δ, hb, hfl, ?_, ?_⟩
  · intro pt hpt; simp [fwd, add] at hpt; subst hpt; simp [vi, Ty.ok]
  · exact dtorParamsOK_of (by simp [fwd, add, vi, Ty.holdsDtor]) (by simp [fwd, add])
  · exact ⟨{ intE with mode := R0.mode }, by simpa [fwd, add] using hr, rfl, rfl, by simp [R0, resMode, fwd, add],
      by simp [intE], by simp [intE], by simp [fwd, add]⟩
  · refine ⟨?_, fun _ hp => by cases hp⟩; intro i hi b hb; simp [fwd, add] at hi; subst hi; simp [fwd, add] at hb

/-- **The program is well typed**: `add`, and `fwd`, which hands its `thru`
    parameter on to `add`. -/
theorem prog_ok : ProgOK P := by
  intro fn hfn
  simp [P] at hfn
  rcases hfn with rfl | rfl
  · exact add_ok
  · exact fwd_ok

/-! ### `( fwd v )` on an owner -/

/-- `fwd` is well formed for a `thru` call, as `add` is. -/
theorem fwd_thruOK : thruOK fwd := add_thruOK

/-- **`( fwd v )` is well typed**: a `thru` callee that calls through-changing
    code only in a `thru` function (`add`), called on an owner. -/
theorem call_fwd : CallT P K [] 1 [0] (callRes K fwd [0]) (callPost K fwd [0]) := by
  refine ⟨fwd, rfl, rfl, fun i hi => ?_, ?_, ?_, rfl, rfl,
    fun _ => Or.inl (callR_regions_of_nil callR_K),
    fun _ => ⟨fwd_thruOK, fun g hg _ => ?_, rfl, by simp [fwd, add],
      Or.inr ⟨0, by simp [fwd, Stmt.calls], ThruFn.here rfl rfl⟩, argMemF_nil callR_K⟩,
    thruArgs_ok⟩
  · simp [fwd, add] at hi; subst hi
    exact ⟨Ev, rfl, rfl, rfl, fun h => by simp [fwd, add, PMode.moves] at h, fun h => by simp [fwd, add] at h⟩
  · intro d hd; rw [mutNames_K] at hd; cases hd
  · refine ⟨fun i hi => ?_, fun d hd => (by rw [mutNames_K] at hd; cases hd), fun i hi b hb => ?_⟩
    · simp [fwd, add] at hi; subst hi; exact ⟨fun h => by simp [fwd, add] at h, fun b h => by simp [fwd, add] at h⟩
    · simp [fwd, add] at hi; subst hi; simp [fwd, add] at hb
  · simp [fwd, Stmt.calls] at hg; subst hg
    exact ⟨add, rfl, by simp [add_thruOn], fun h => by simp [fwd, add] at h⟩

end A2.ThruFwdWitness

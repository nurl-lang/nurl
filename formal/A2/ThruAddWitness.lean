module

public import A2.ThruClosureWitness

@[expose] public section

/-! # AGORA-1316 (stage 3b): a call that hands an owner to a `thru` parameter

    @ add ( Vec i ) a → i { ( vec_push [i] a 7 )  ^ 0 }
    : ( Vec i ) v ( vec_new … )  ( add v )

`add`'s parameter `a` is lent, and `add` changes its tree in place: a push
through it. A2 declares it `thru` (`Fn.thru = [0]`). The callee sees `a` as
a live borrow of its region `π 0 = 3`, of `a`'s own type (`sigCtxT`), and the
push is a change through that borrow, at the region (`StmtT.editB`,
`ThruCanDo`'s case for a region of owning type). So `add` is well typed
(`add_ok`).

The caller hands it an owner `v`: `CallT` asks `ThruCallOK`, met
(`call_ok`). The callee is well formed for it (`thruOK`), calls nothing and
keeps no view, and `v` is a live owner that no other binding depends on
(`ThruArgsOK`). Preservation (`A2.preserve`) covers such a call
(`CallInv.callCase`). -/

namespace A2.ThruAddWitness

open A2.ThruClosureWitness (Calm R0 assign_typed r0_exit r0_setE r0_killNames)

def vi : Ty := .vec .int

/-- `add`: `a` is 0, the result 1, the pushed number 2; `a`'s region is 3. -/
def add : Fn where
  params   := [(.inp, vi)]
  resTy    := .int
  resOwn   := false
  lends    := []
  rholds   := []
  outHolds := []
  body     := .seq (.letv 2 (.expr (.lit 7)) (.edit true 0 (.push 2))) (.assign 1 (.expr (.lit 0)))
  nvars    := 3
  thru     := [0]

def P : Prog := [add]

theorem add_thruOn : add.thruOn = [0] := rfl

/-! ### The callee's view: `a` a borrow of its region -/

/-- `a`: a live borrow of its region, by its handle. -/
def Ea : Entry := ⟨vi, .bor, true, [⟨3, .self⟩], [], false, false, false, false⟩
/-- `a`'s region, of `a`'s type. -/
def Er : Entry := ⟨vi, .region, false, [], [], false, false, false, false⟩

theorem sig0 : sigCtxT add 0 = some Ea :=
  sigCtxT_thru (fn := add) (v := 0) (by decide) (by rw [add_thruOn]; simp)
theorem sig3 : sigCtxT add 3 = some Er :=
  sigCtxT_thruRegion (fn := add) (v := 0) (by decide) (by decide) (by rw [add_thruOn]; simp)
theorem sig_off {v : Var} (h0 : v ≠ 0) (h3 : v ≠ 3) : sigCtxT add v = sigCtx add v :=
  sigCtxT_off (fun hvl hm => by
      have : v = 0 := by simpa [add] using hvl
      exact h0 this)
    (Bool.eq_false_iff.mpr fun hr => by
      obtain ⟨hle, hvl, _⟩ := isRegionIdx_iff.mp hr
      have hle' : 3 ≤ v := hle
      have hvl' : v - 3 < 1 := hvl
      have h0 : v - 3 = 0 := Nat.lt_one_iff.mp hvl'
      exact h3 (Nat.le_antisymm (Nat.sub_eq_zero_iff_le.mp h0) hle'))
    (by decide)
theorem sig1 : sigCtxT add 1 = some R0 := by
  rw [sig_off (by decide) (by decide)]; simp [sigCtx, add, R0, resMode]
theorem sig2 : sigCtxT add 2 = none := by
  rw [sig_off (by decide) (by decide)]; simp [sigCtx, add, isRegionIdx]

theorem sig_cases (v : Var) : sigCtxT add v = some Ea ∧ v = 0 ∨ sigCtxT add v = some R0 ∧ v = 1 ∨
    sigCtxT add v = some Er ∧ v = 3 ∨ sigCtxT add v = none := by
  rcases v with _ | _ | _ | _ | v
  · exact Or.inl ⟨sig0, rfl⟩
  · exact Or.inr (Or.inl ⟨sig1, rfl⟩)
  · exact Or.inr (Or.inr (Or.inr sig2))
  · exact Or.inr (Or.inr (Or.inl ⟨sig3, rfl⟩))
  · refine Or.inr (Or.inr (Or.inr ?_))
    rw [sig_off (by intro h; simp at h) (by intro h; simp at h)]
    simp [sigCtx, add, isRegionIdx]

/-- No borrowed parameter in `add`'s view: it is calm. -/
theorem calm_sig : Calm (sigCtxT add) := by
  intro v E hv
  rcases sig_cases v with ⟨h, rfl⟩ | ⟨h, rfl⟩ | ⟨h, rfl⟩ | h <;> rw [h] at hv <;> cases hv <;>
    simp [Ea, R0, Er]

/-! ### `add` is well typed: the push through `a` lands at its region -/

/-- `: n 7`, the number pushed. -/
def G2 : Ctx := A2.setE (sigCtxT add) 2 intE

theorem calm_G2 : Calm G2 := calm_sig.setE (by simp [intE])

theorem G2_noRootb : ∀ v E, G2 v = some E → E.mode ≠ .rootb := by
  intro v E hv
  simp only [G2, A2.setE, upd] at hv
  split at hv
  · cases hv; simp [intE]
  · rcases sig_cases v with ⟨h, _⟩ | ⟨h, _⟩ | ⟨h, _⟩ | h <;> rw [h] at hv <;> cases hv <;> simp [Ea, R0, Er]

/-- What the push asks of the roots of `a`'s path: its region, of `a`'s own
    owning type, which the push may reallocate (`ThruCanDo`'s case for a
    `thru` region). -/
theorem push_ok : ThruOKR G2 [] (.push 2) vi [⟨3, .self⟩] := by
  intro d hd
  simp only [memDeps, Kind.isName, Bool.not_false, List.filter_cons_of_pos, List.filter_nil,
    List.mem_singleton] at hd
  subst hd
  have h3 : G2 3 = some Er := by simp [G2, A2.setE, upd, sig3]
  refine ⟨by simp, fun y hy => ?_, Er, h3, Or.inr rfl, ?_, calm_G2.dtor _ _ _, by decide,
    fun q E hq hm => absurd hm (G2_noRootb q E hq), fun d hd => by simp [Er] at hd,
    fun _ _ => ⟨fun q E hq hm => absurd hm (G2_noRootb q E hq), calm_G2.dtor _ _ _⟩⟩
  · simp [Edit.stored] at hy; subst hy; decide
  · refine Or.inr (Or.inr ⟨rfl, rfl, ?_, ?_⟩) <;> simp [Edit.effAt, Er, vi, Eff.le, Eff.leb]

theorem body_typed {Q : Prog} : ∃ Δ, StmtT Q .none (sigCtxT add) [] add.body Δ ∧
    (∀ v E, Δ v = some E → E.dtor = false ∧ E.dbind = false) ∧
    Δ 1 = some { intE with mode := R0.mode } ∧ Δ 0 = some Ea := by
  have hed := StmtT.editB (b := true) (P := Q) (ξ := .none) (Γ := G2) (Γ1 := G2) (F := []) (x := 0)
    (op := .push 2) (Ex := Ea) (Ex1 := Ea) (t := .int) (D := []) (by simp [G2, A2.setE, upd, sig0]) rfl rfl rfl rfl
    (by simp) (EditArg.push (Ey := intE) (by simp [G2, A2.setE]) rfl rfl PushArg.int)
    (fun y hy => by simp [Edit.stored] at hy; subst hy; decide) (by simp [G2, A2.setE, upd, sig0]) rfl
    push_ok (fun h => by simp [Edit.drops] at h)
  have hD : Calm (A2.setE (A2.killThru (.push 2) vi [⟨3, .self⟩] G2) 0 Ea) :=
    (calm_G2.killThru _ _ _).setE (by simp [Ea])
  have hl := StmtT.letv (P := Q) (ξ := .none) (x := 2) (Γ := sigCtxT add) (Γ1 := sigCtxT add) (F := [])
    (E := intE) (r := .expr (.lit 7)) (s := .edit true 0 (.push 2)) rfl sig2 (by simp) (RhsT.expr ExprT.lit) hed.ofNone (hD.endOK _)
    (fun h => by simp [intE] at h)
  have hG21 : G2 1 = some R0 := by simp [G2, A2.setE, upd, sig1]
  have h1 : (A2.exitScope 2 (A2.setE (A2.killThru (.push 2) vi [⟨3, .self⟩] G2) 0 Ea)) 1 = some R0 :=
    r0_exit (by decide) (r0_setE (by decide) (r0_killNames hG21 _))
  -- (the parameter is the borrow of its region still: the change ends what
  -- depends on the region, and the parameter itself is changed)
  have h0 : (A2.exitScope 2 (A2.setE (A2.killThru (.push 2) vi [⟨3, .self⟩] G2) 0 Ea)) 0 = some Ea := by
    simp [A2.exitScope, A2.setE, A2.kill, upd, killE, hits, Ea, Entry.vdeps, Mode.ownSlot]
  refine ⟨_, StmtT.seq rfl hl (assign_typed (hD.exitScope 2) h1), fun v E hv => ?_, by simp [A2.setE, upd], ?_⟩
  rotate_left
  · rw [A2.setE, upd_ne _ _ (show (0 : Nat) ≠ 1 by decide), A2.kill]
    show Option.map _ ((A2.exitScope 2 (A2.setE (A2.killThru (.push 2) vi [⟨3, .self⟩] G2) 0 Ea)) 0) = _
    rw [h0]
    simp [killE, hits, Ea, Entry.vdeps, Mode.ownSlot]
  exact (((hD.exitScope 2).kill _ _ _).setE (by simp [intE, R0]) v E hv).2

theorem add_ok {Q : Prog} : FnOK Q add := by
  obtain ⟨Δ, hb, hfl, hr, _⟩ := body_typed
  refine ⟨rfl, by decide, by decide, rfl, KeepOK.nil rfl, by simp [add], ?_, by simp [add], by simp [add],
    by simp [add], by simp [add], by simp [add], ?_, Δ, hb, hfl, ?_, ?_⟩
  · intro pt hpt; simp [add] at hpt; subst hpt; simp [vi, Ty.ok]
  · exact dtorParamsOK_of (by simp [add, vi, Ty.holdsDtor]) (by simp [add])
  · exact ⟨{ intE with mode := R0.mode }, by simpa [add] using hr, rfl, rfl, by simp [R0, resMode, add],
      by simp [intE], by simp [intE], by simp [add]⟩
  · refine ⟨?_, fun _ hp => by cases hp⟩; intro i hi b hb; simp [add] at hi; subst hi; simp [add] at hb

theorem prog_ok : ProgOK P := by
  intro fn hfn
  simp [P] at hfn; subst hfn; exact add_ok

/-! ### The call `( add v )` on an owner -/

/-- `v`: a live owned `Vec`, holding nothing. -/
def Ev : Entry := ⟨vi, .own, true, [], [], false, false, false, false⟩

def K : Ctx := fun w => if w = 0 then some Ev else none

theorem K0 : K 0 = some Ev := rfl
theorem argE_v : argE K 0 = Ev := rfl

theorem mutNames_K : mutNames K [0] = [] := by
  simp [mutNames, argNames, argE_v, Ev, Entry.vdeps, Mode.ownSlot, nameDeps]

theorem callR_K : callR K [0] = [] := by
  simp [callR, argE_v, Ev, memDeps, roots]

/-- `add` is well formed for a `thru` call: `a` is lent, of an owning type
    that holds no views, and nothing stores or lends it. -/
theorem add_thruOK : thruOK add :=
  ⟨fun p hp => by simp [add] at hp; subst hp; exact ⟨vi, rfl, rfl, rfl, rfl⟩,
    fun o ho => by simp [add] at ho, fun jk hjk => by simp [add] at hjk⟩

/-- What the call asks of `v` at the `thru` parameter: a live owner, not
    lent, unarmed, which no binding depends on. -/
theorem thruArgs_ok : ThruArgsOK K [] add [0] := by
  intro p hp
  rw [add_thruOn] at hp; simp at hp; subst hp
  -- (`v` is an owner: its own root)
  have hr0 : argRootOf K ([0].getD 0 0) = 0 := argRootOf_of_ne (by simp [argE_v, Ev])
  have hk0 : argKindOf K ([0].getD 0 0) = .self := argKindOf_of_ne (by simp [argE_v, Ev])
  have hte : thruEff K 0 .drop = .drop := by simp [thruEff, argE_v, Ev]
  rw [hr0, hte]
  have hno : ∀ w E, K w = some E → E = Ev := fun w E hw => by
    simp only [K] at hw; split at hw <;> cases hw; rfl
  refine ⟨Ev, rfl, Or.inl rfl, Or.inl ⟨Or.inl rfl, rfl, rfl, by simp [Ev, vi]⟩, by simp, rfl,
    DtorSafe.of_none (fun w E hw => by rw [hno w E hw]; rfl) _ _ _,
    fun w E hw _ _ => ?_, fun j hj hjp _ _ => ?_, fun j hj hjp => ?_, fun i hi => ?_, fun d hd => ?_,
    by simp [argE_v, Ev, roots], fun d hd => by simp [argE_v, Ev] at hd, Or.inl ⟨rfl, hk0⟩,
    fun h => absurd hk0 h, fun hm => by simp [Ev] at hm⟩
  · rw [hno w E hw]; simp [hits, Ev, Entry.vdeps, Mode.ownSlot]
  · simp at hj; omega
  · simp at hj; omega
  · simp [add] at hi; subst hi; exact ⟨fun h => by simp [add] at h, fun b h => by simp [add] at h⟩
  · rw [mutNames_K] at hd; cases hd

/-- **`( add v )` is well typed**: `CallT` meets an owner at a `thru`
    parameter (`ThruCallOK`). -/
theorem call_ok : CallT P K [] 0 [0] (callRes K add [0]) (callPost K add [0]) := by
  refine ⟨add, rfl, rfl, fun i hi => ?_, ?_, ?_, rfl, rfl,
    fun _ => Or.inl (callR_regions_of_nil callR_K),
    fun _ => ⟨add_thruOK, ?_, rfl, by simp [add], Or.inl rfl, argMemF_nil callR_K⟩, thruArgs_ok⟩
  · simp [add] at hi; subst hi
    exact ⟨Ev, rfl, rfl, rfl, fun h => by simp [add, PMode.moves] at h, fun h => by simp [add] at h⟩
  · intro d hd; rw [mutNames_K] at hd; cases hd
  · refine ⟨fun i hi => ?_, fun d hd => (by rw [mutNames_K] at hd; cases hd), fun i hi b hb => ?_⟩
    · simp [add] at hi; subst hi; exact ⟨fun h => by simp [add] at h, fun b h => by simp [add] at h⟩
    · simp [add] at hi; subst hi; simp [add] at hb
  · intro g hg; simp [add, Stmt.calls] at hg

/-! ### The call `( add b )` on a borrow of the whole of an owner (stage 4a) -/

/-- `b`: a live borrow of the whole of `v` (`⟨v, .self⟩`), holding nothing. -/
def Eb : Entry := ⟨vi, .bor, true, [⟨0, .self⟩], [], false, false, false, false⟩

def K2 : Ctx := fun w => if w = 0 then some Ev else if w = 1 then some Eb else none

theorem argE_b : argE K2 1 = Eb := rfl
theorem argE_v2 : argE K2 0 = Ev := rfl

/-- `b`'s root is `v` (`argRootOf`). -/
theorem root_b : argRootOf K2 ([1].getD 0 0) = 0 :=
  argRootOf_eq_of (k := .self) (by simp [argE_b, Eb]) (by simp [argE_b, Eb, memDeps, Kind.isName])

theorem mutNames_K2 : mutNames K2 [1] = [] := by
  simp [mutNames, argNames, argE_b, Eb, Entry.vdeps, Mode.ownSlot, nameDeps, Kind.isName]

theorem callR_K2 : callR K2 [1] = [] := by
  simp [callR, argE_b, Eb, memDeps, roots]

/-- What the call asks of `b` and its root `v`: `v` a live owner no live
    binding a `.drop` of it ends (`b` depends on it by its handle alone), `b`
    a live borrow of the whole of it, of its type, holding nothing. -/
theorem thruArgs_ok2 : ThruArgsOK K2 [] add [1] := by
  intro p hp
  rw [add_thruOn] at hp; simp at hp; subst hp
  have hkb : argKindOf K2 ([1].getD 0 0) = .self :=
    argKindOf_eq_of (r := 0) (by simp [argE_b, Eb]) (by simp [argE_b, Eb, memDeps, Kind.isName])
  have hte : thruEff K2 0 .drop = .drop := by simp [thruEff, argE_v2, Ev]
  rw [root_b, hte]
  have hcases : ∀ w E, K2 w = some E → E = Ev ∨ E = Eb := fun w E hw => by
    simp only [K2] at hw; split at hw
    · cases hw; exact Or.inl rfl
    · split at hw
      · cases hw; exact Or.inr rfl
      · cases hw
  refine ⟨Ev, rfl, Or.inl rfl, Or.inl ⟨Or.inl rfl, rfl, rfl, by simp [Ev, vi]⟩, by simp, rfl,
    DtorSafe.of_none (fun w E hw => by rcases hcases w E hw with rfl | rfl <;> rfl) _ _ _,
    fun w E hw _ _ => ?_, fun j hj hjp _ _ => ?_, fun j hj hjp => ?_, fun i hi => ?_, fun d hd => ?_,
    by simp [argE_b, Eb, roots], fun d hd hdr => ?_,
    Or.inr ⟨Eb, rfl, rfl, fun _ => rfl, by simp [Eb, memDeps], by simp [Eb, vi], by rw [hkb]; simp [Kind.viaPay]⟩,
    fun h => absurd hkb h, fun hm => by simp [Ev] at hm⟩
  · rcases hcases w E hw with rfl | rfl <;> simp [hits, Ev, Eb, Entry.vdeps, Mode.ownSlot, Eff.kills]
  · simp at hj; omega
  · simp at hj; omega
  · simp [add] at hi; subst hi; exact ⟨fun h => by simp [add] at h, fun b h => by simp [add] at h⟩
  · rw [mutNames_K2] at hd; cases hd
  · simp [argE_b, Eb] at hd; subst hd; rfl

/-- **`( add b )` is well typed**: `CallT` meets a borrow of the whole of an
    owner at a `thru` parameter, the call changing the owner through it. -/
theorem call_ok2 : CallT P K2 [] 0 [1] (callRes K2 add [1]) (callPost K2 add [1]) := by
  refine ⟨add, rfl, rfl, fun i hi => ?_, ?_, ?_, rfl, rfl,
    fun _ => Or.inl (callR_regions_of_nil callR_K2),
    fun _ => ⟨add_thruOK, ?_, rfl, by simp [add], Or.inl rfl, argMemF_nil callR_K2⟩, thruArgs_ok2⟩
  · simp [add] at hi; subst hi
    exact ⟨Eb, rfl, rfl, rfl, fun h => by simp [add, PMode.moves] at h, fun h => by simp [add] at h⟩
  · intro d hd; rw [mutNames_K2] at hd; cases hd
  · refine ⟨fun i hi => ?_, fun d hd => (by rw [mutNames_K2] at hd; cases hd), fun i hi b hb => ?_⟩
    · simp [add] at hi; subst hi; exact ⟨fun h => by simp [add] at h, fun b h => by simp [add] at h⟩
    · simp [add] at hi; subst hi; simp [add] at hb
  · intro g hg; simp [add, Stmt.calls] at hg

end A2.ThruAddWitness

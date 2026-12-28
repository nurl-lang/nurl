module

public import C.Cert
import A2.Soundness

@[expose] public section

/-!
# C14: completions of a program with assumed functions (AGORA-1015)

A certificate for a program whose translation leaves some functions out
(docs/dev/CERTIFICATE.md, "Conditional certificates"). `P` holds, at each index of `A`, a
*stub*: the function's signature, with a body `.seq s .panic` whose calls
and `hasThru` are the real body's. `Completes A P P'` says `P'` is a program
that agrees with `P` everywhere but in the bodies at `A`, and whose bodies
there have the same callees and the same `hasThru`.

This file proves that `ThruFn` (A2/Typing.lean) is the same over `P` and any
completion: the only body facts it reads are the ones a completion keeps.
-/

namespace C

open A2

/-- A function's signature: everything but its body and its slot count. -/
def _root_.A2.Fn.sig (f : Fn) : Fn := { f with body := .skip, nvars := 0 }

/-- Two functions with one signature. -/
def SameSig (f f' : Fn) : Prop := f.sig = f'.sig

theorem SameSig.params {f f' : Fn} (h : SameSig f f') : f.params = f'.params :=
  by have := congrArg Fn.params (show f.sig = f'.sig from h); exact this
theorem SameSig.thruPart {f f' : Fn} (h : SameSig f f') : f.thruPart = f'.thruPart :=
  by have := congrArg Fn.thruPart (show f.sig = f'.sig from h); exact this

theorem SameSig.thruOn {f f' : Fn} (h : SameSig f f') : f.thruOn = f'.thruOn := by
  have h1 := congrArg Fn.params (show f.sig = f'.sig from h)
  have h2 := congrArg Fn.thru (show f.sig = f'.sig from h)
  simp only [Fn.sig] at h1 h2
  unfold Fn.thruOn; rw [h1, h2]
theorem SameSig.resTy {f f' : Fn} (h : SameSig f f') : f.resTy = f'.resTy :=
  by have := congrArg Fn.resTy (show f.sig = f'.sig from h); exact this
theorem SameSig.resOwn {f f' : Fn} (h : SameSig f f') : f.resOwn = f'.resOwn :=
  by have := congrArg Fn.resOwn (show f.sig = f'.sig from h); exact this
theorem SameSig.lends {f f' : Fn} (h : SameSig f f') : f.lends = f'.lends :=
  by have := congrArg Fn.lends (show f.sig = f'.sig from h); exact this
theorem SameSig.rholds {f f' : Fn} (h : SameSig f f') : f.rholds = f'.rholds :=
  by have := congrArg Fn.rholds (show f.sig = f'.sig from h); exact this
theorem SameSig.outHolds {f f' : Fn} (h : SameSig f f') : f.outHolds = f'.outHolds :=
  by have := congrArg Fn.outHolds (show f.sig = f'.sig from h); exact this
theorem SameSig.keeps {f f' : Fn} (h : SameSig f f') : f.keeps = f'.keeps :=
  by have := congrArg Fn.keeps (show f.sig = f'.sig from h); exact this
theorem SameSig.resDyn {f f' : Fn} (h : SameSig f f') : f.resDyn = f'.resDyn :=
  by have := congrArg Fn.resDyn (show f.sig = f'.sig from h); exact this

/-- A function of `fn` that reads only its signature takes the same value
    at a function of the same signature. -/
theorem SameSig.eq_with {f f' : Fn} (h : SameSig f f') : f' = { f with body := f'.body, nvars := f'.nvars } := by
  cases f; cases f'
  simp only [SameSig, Fn.sig, Fn.mk.injEq] at h
  obtain ⟨h1, h2, h3, h4, h5, h6, -, -, h9, h10, h11, h12⟩ := h
  subst h1 h2 h3 h4 h5 h6 h9 h10 h11 h12; rfl

theorem callRes_sig {Γ : Ctx} {f f' : Fn} {args : List Var} (h : SameSig f f') :
    callRes Γ f' args = callRes Γ f args := by
  have hr : resArgs f' args = resArgs f args :=
    by
      have h1 : f'.resFree = f.resFree := by unfold Fn.resFree; rw [h.resTy, h.resOwn]
      unfold resArgs
      rw [h1, ← h.params, resArgsAux_congr (by funext i; unfold Fn.lendsAt; rw [h.lends, h.rholds]) f.params args 0]
  unfold callRes resMode
  rw [heldOfRes_eq, heldOfRes_eq, hr, h.resTy, h.resOwn, h.lends, h.rholds]

theorem outHeld_congr {Γ : Ctx} {f f' : Fn} {args : List Var} {i : Nat} (h : f.outHolds = f'.outHolds) :
    outHeld Γ f args i = outHeld Γ f' args i := by
  simp only [outHeld, h]

theorem callPostAux_congr {Γ0 : Ctx} {f f' : Fn} {args : List Var} (h : f.outHolds = f'.outHolds)
    (ht : f.thruOn = f'.thruOn) (hp : f.thruPart = f'.thruPart) :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx),
      callPostAux Γ0 f args ps as i Γ = callPostAux Γ0 f' args ps as i Γ := by
  intro ps
  induction ps with
  | nil => intro as i Γ; cases as <;> simp [callPostAux]
  | cons p ps ih =>
    intro as i Γ
    obtain ⟨m, t⟩ := p
    cases as with
    | nil => cases m <;> simp [callPostAux]
    | cons a as =>
      cases m with
      | sink => simp only [callPostAux]; exact ih _ _ _
      | inout b => simp only [callPostAux, outHeld_congr (Γ := Γ0) (args := args) (i := i) h]; exact ih _ _ _
      | inp => simp only [callPostAux, ht, hp]; exact ih _ _ _

theorem callPost_sig {Γ : Ctx} {f f' : Fn} {args : List Var} (h : SameSig f f') :
    callPost Γ f' args = callPost Γ f args := by
  simp only [callPost, h.params, callPostAux_congr (Γ0 := Γ) (args := args) h.outHolds.symm h.thruOn.symm
    h.thruPart.symm]

/-- The facts about a body that other functions' typing reads: whom it
    calls, and whether it changes elements through a borrow itself. -/
def SameCalls (s s' : Stmt) : Prop :=
  (∀ g, g ∈ s.calls ↔ g ∈ s'.calls) ∧ s.hasThru = s'.hasThru

/-- An *open* stub's body (AGORA-1644): one of which nothing is said, not
    even whom it calls. Its function calls code that has no place in the
    program (`CompletesOpen`). -/
def _root_.A2.Stmt.isOpenB : Stmt → Bool
  | .seq .panic .panic => true
  | _ => false

/-- Does the program hold an open stub? -/
def hasOpenB (P : Prog) : Bool := P.any (·.body.isOpenB)

/-- `P'` completes `P` at the assumed indices `A`. -/
structure Completes (A : List Nat) (P P' : Prog) : Prop where
  len : P'.length = P.length
  keep : ∀ i, i ∉ A → P'[i]? = P[i]?
  stub : ∀ i ∈ A, ∃ f f', P[i]? = some f ∧ P'[i]? = some f' ∧ SameSig f f' ∧
    SameCalls f.body f'.body ∧ ∃ s, f.body = .seq s .panic

/-- `P'` completes a program `P` some of whose code has no place in it
    (AGORA-1644): `Completes`, but an open stub fixes the signature alone, and
    where `P` has one, `P'` may hold more functions, past `P`'s own: the ones
    the open stub's real body calls, which `P` has no picture of. -/
structure CompletesOpen (A : List Nat) (P P' : Prog) : Prop where
  len : P'.length = P.length ∨ P.length ≤ P'.length ∧ hasOpenB P = true
  keep : ∀ i, i ∉ A → i < P.length → P'[i]? = P[i]?
  stub : ∀ i ∈ A, ∃ f f', P[i]? = some f ∧ P'[i]? = some f' ∧ SameSig f f' ∧
    (f.body.isOpenB = true ∨ SameCalls f.body f'.body) ∧ ∃ s, f.body = .seq s .panic

theorem Completes.toOpen {A : List Nat} {P P' : Prog} (h : Completes A P P') : CompletesOpen A P P' :=
  ⟨.inl h.len, fun i hi _ => h.keep i hi, fun i hi =>
    let ⟨f, f', h1, h2, h3, h4, h5⟩ := h.stub i hi; ⟨f, f', h1, h2, h3, .inr h4, h5⟩⟩

/-- `f` names no function of `P`, or one that is no open stub. -/
def NotOpen (P : Prog) (f : Nat) : Prop := ∀ fn, P[f]? = some fn → fn.body.isOpenB = false

/-- What a program with an open stub must be (`openOKB` decides it): an open
    stub takes no parameters, and no function calls one, nor an index past the
    program's end. So no typing of `P` reads what a completion adds. -/
def OpenOK (P : Prog) : Prop :=
  ∀ (f : Nat) (fn : Fn), P[f]? = some fn → (fn.body.isOpenB = true → fn.params = []) ∧
    ∀ g ∈ fn.body.calls, g < P.length ∧ NotOpen P g

/-- `CompletesOpen`, of a program whose open stubs are `OpenOK`. -/
structure CompletesO (A : List Nat) (P P' : Prog) : Prop extends CompletesOpen A P P' where
  opn : hasOpenB P = true → OpenOK P

theorem not_open_of {P : Prog} (h : hasOpenB P = false) (f : Nat) : NotOpen P f := by
  intro fn hf
  have := List.any_eq_false.mp h fn (List.mem_of_getElem? hf)
  simpa using this

/-- A function with a parameter is no open stub. -/
theorem CompletesO.not_open {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {fn : Fn}
    (hf : P[f]? = some fn) (hp : fn.params ≠ []) : NotOpen P f := by
  intro fn' hf'
  rw [hf] at hf'; cases hf'
  cases ho : fn.body.isOpenB with
  | false => rfl
  | true =>
    have hP : hasOpenB P = true := List.any_eq_true.mpr ⟨fn, List.mem_of_getElem? hf, ho⟩
    exact absurd ((hc.opn hP f fn hf).1 ho) hp

/-- A callee of a function of `P` is one of `P`'s and no open stub, but where
    no program with more functions is spoken of. -/
theorem CompletesO.callee {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f g : Nat} {fn : Fn}
    (hf : P[f]? = some fn) (hg : g ∈ fn.body.calls) : (g < P.length ∨ P'.length = P.length) ∧ NotOpen P g := by
  cases h : hasOpenB P with
  | false =>
    refine ⟨.inr ?_, not_open_of h g⟩
    rcases hc.len with h' | ⟨_, h'⟩
    · exact h'
    · rw [h] at h'; cases h'
  | true => exact ⟨.inl ((hc.opn h f fn hf).2 g hg).1, ((hc.opn h f fn hf).2 g hg).2⟩

/-- At every index of `P`, the two programs hold functions with the same
    callees and the same `hasThru`, but at an open stub. -/
theorem CompletesO.calls_at {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {i : Nat}
    (hi : i < P.length ∨ P'.length = P.length) (hn : NotOpen P i) :
    (P[i]? = none ∧ P'[i]? = none) ∨
      ∃ f f', P[i]? = some f ∧ P'[i]? = some f' ∧ SameCalls f.body f'.body := by
  rcases Nat.lt_or_ge i P.length with hlt | hge
  · by_cases hA : i ∈ A
    · obtain ⟨f, f', hf, hf', _, hs, _⟩ := hc.stub i hA
      rcases hs with ho | hs
      · rw [hn f hf] at ho; cases ho
      · exact Or.inr ⟨f, f', hf, hf', hs⟩
    · have hk := hc.keep i hA hlt
      have hf : P[i]? = some P[i] := List.getElem?_eq_getElem hlt
      exact Or.inr ⟨P[i], P[i], hf, by rw [hk, hf], fun _ => Iff.rfl, rfl⟩
  · refine Or.inl ⟨List.getElem?_eq_none hge, List.getElem?_eq_none ?_⟩
    rcases hi with h | h
    · omega
    · omega

/-- `ThruFn` carries over from `P` to a completion. -/
theorem ThruFn.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') :
    ∀ {g : Nat}, ThruFn P g → ThruFn P' g := by
  intro g h
  -- (an open stub changes nothing and calls nobody)
  have hno : ∀ {f : Nat} {fn : Fn}, P[f]? = some fn → (fn.body.hasThru = true ∨ ∃ g, g ∈ fn.body.calls) →
      NotOpen P f := by
    intro f fn hf h fn' hf'
    rw [hf] at hf'; cases hf'
    cases hb : fn.body with
    | seq a b =>
      cases a <;> cases b <;> simp_all [Stmt.isOpenB, Stmt.hasThru, Stmt.calls]
    | _ => rfl
  induction h with
  | @here f fn hf hb =>
    rcases hc.calls_at (.inl (List.getElem?_eq_some_iff.mp hf).1) (hno hf (.inl hb)) with ⟨h0, _⟩ | ⟨f1, f2, h1, h2, hs⟩
    · rw [h0] at hf; cases hf
    · rw [h1] at hf; cases hf
      exact .here h2 (by rw [← hs.2]; exact hb)
  | @call f g' fn hf hg _ ih =>
    rcases hc.calls_at (.inl (List.getElem?_eq_some_iff.mp hf).1) (hno hf (.inr ⟨g', hg⟩)) with
      ⟨h0, _⟩ | ⟨f1, f2, h1, h2, hs⟩
    · rw [h0] at hf; cases hf
    · rw [h1] at hf; cases hf
      exact .call h2 ((hs.1 g').mp hg) ih

/-- … and back from the completion to `P`, of a function of `P`'s that is no
    open stub. -/
theorem ThruFn.uncomplete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') :
    ∀ {g : Nat}, (g < P.length ∨ P'.length = P.length) → NotOpen P g → ThruFn P' g → ThruFn P g := by
  intro g hi hn h
  induction h with
  | @here f fn hf hb =>
    rcases hc.calls_at hi hn with ⟨_, h0⟩ | ⟨f1, f2, h1, h2, hs⟩
    · rw [h0] at hf; cases hf
    · rw [h2] at hf; cases hf
      exact .here h1 (by rw [hs.2]; exact hb)
  | @call f g' fn hf hg _ ih =>
    rcases hc.calls_at hi hn with ⟨_, h0⟩ | ⟨f1, f2, h1, h2, hs⟩
    · rw [h0] at hf; cases hf
    · rw [h2] at hf; cases hf
      have hg' := (hs.1 g').mpr hg
      obtain ⟨hi', hn'⟩ := hc.callee h1 hg'
      exact .call h1 hg' (ih hi' hn')

/-- … of one with a parameter. -/
theorem ThruFn.back {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {fn : Fn}
    (hf : P[f]? = some fn) (hp : fn.params ≠ []) (h : ThruFn P' f) : ThruFn P f :=
  ThruFn.uncomplete hc (.inl (List.getElem?_eq_some_iff.mp hf).1) (hc.not_open hf hp) h

theorem ThruFn.complete_iff {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {g : Nat}
    (hi : g < P.length) (hn : NotOpen P g) : ThruFn P' g ↔ ThruFn P g :=
  ⟨ThruFn.uncomplete hc (.inl hi) hn, ThruFn.complete hc⟩

end C

namespace C
open A2

/-- `CallThruOK` over `P` is `CallThruOK` over `P'` for a callee of the same
    signature that calls no more, when `P'` has no more `ThruFn`s. -/
theorem CallThruOK.transfer {P P' : Prog} {Γ : Ctx} {F : List Var} {fn fn' : Fn} {args : List Var}
    (hs : SameSig fn fn')
    (hcalls : ∀ g ∈ fn'.body.calls, g ∈ fn.body.calls ∧ (ThruFn P' g → ThruFn P g)) :
    CallThruOK P Γ F fn args → CallThruOK P' Γ F fn' args := by
  intro h
  obtain ⟨h1, rest⟩ := h
  refine ⟨fun g hg ht => h1 g (hcalls g hg).1 ((hcalls g hg).2 ht), ?_⟩
  rw [← hs.params, callPost_sig hs, ← hs.thruOn]
  exact rest

/-- A function of `P` has, at its index in a completion, one of the same
    signature, and of the same callees and `hasThru` unless it is an open
    stub, which takes no parameters. -/
theorem CompletesO.fn_at {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {fn : Fn}
    (hf : P[f]? = some fn) :
    ∃ fn', P'[f]? = some fn' ∧ SameSig fn fn' ∧
      (fn.params = [] ∧ fn.body.isOpenB = true ∨ NotOpen P f ∧ SameCalls fn.body fn'.body) := by
  have hlt : f < P.length := (List.getElem?_eq_some_iff.mp hf).1
  cases ho : fn.body.isOpenB with
  | false =>
    have hn : NotOpen P f := fun fn1 h1 => by rw [hf] at h1; cases h1; exact ho
    rcases hc.calls_at (.inl hlt) hn with ⟨h0, _⟩ | ⟨f1, f2, h1, h2, hs⟩
    · rw [h0] at hf; cases hf
    · rw [h1] at hf; cases hf
      refine ⟨f2, h2, ?_, .inr ⟨hn, hs⟩⟩
      by_cases hA : f ∈ A
      · obtain ⟨g1, g2, hg1, hg2, hsig, -⟩ := hc.stub f hA
        rw [h1] at hg1; rw [h2] at hg2; cases hg1; cases hg2; exact hsig
      · have := hc.keep f hA hlt; rw [h1, h2] at this; cases this; rfl
  | true =>
    have hP : hasOpenB P = true := List.any_eq_true.mpr ⟨fn, List.mem_of_getElem? hf, ho⟩
    have hp := (hc.opn hP f fn hf).1 ho
    by_cases hA : f ∈ A
    · obtain ⟨g1, g2, hg1, hg2, hsig, -⟩ := hc.stub f hA
      rw [hf] at hg1; cases hg1
      exact ⟨g2, hg2, hsig, .inl ⟨hp, rfl⟩⟩
    · exact ⟨fn, by rw [hc.keep f hA hlt, hf], rfl, .inl ⟨hp, rfl⟩⟩

/-- What a call asks of a callee's `thru` parameters reads its signature and
    the callees of its body, which a completion keeps. -/
theorem ThruCallOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f f' : Fn}
    {i : Nat} (hf : P[i]? = some f) (hs : SameSig f f') (hcl : SameCalls f.body f'.body) {Γ : Ctx} {F : List Var} {args : List Var}
    (h : ThruCallOK P Γ F f args) : ThruCallOK P' Γ F f' args := by
  have hsig : f.sig = f'.sig := hs
  have hth : f.thru = f'.thru := by have := congrArg Fn.thru hsig; simpa [Fn.sig] using this
  have hpar : f.params = f'.params := hs.params
  have ho : f.outHolds = f'.outHolds := by have := congrArg Fn.outHolds hsig; simpa [Fn.sig] using this
  refine ⟨fun hne => ?_, fun q hq => ?_⟩
  · obtain ⟨⟨h1, h2, h5⟩, h3, h4, hsub, h6⟩ := h.1 (by rw [hs.thruOn]; exact hne)
    have hk : f.keeps = f'.keeps := by have := congrArg Fn.keeps hsig; simpa [Fn.sig] using this
    have hl : f.lends = f'.lends := by have := congrArg Fn.lends hsig; simpa [Fn.sig] using this
    have hrh : f.rholds = f'.rholds := by have := congrArg Fn.rholds hsig; simpa [Fn.sig] using this
    refine ⟨⟨fun r hr => ?_, fun o ho' => ?_, fun jk hjk => ?_⟩,
      fun g hg hgt => ?_, by rw [← hk]; exact h4, by rw [← hs.thruPart, ← hs.thruOn]; exact hsub,
      h6.1.imp (fun ht => by rw [← hcl.2]; exact ht) (fun ⟨g, hg, hgt⟩ => ⟨g, (hcl.1 g).mp hg, ThruFn.complete hc hgt⟩),
      by rw [← hpar]; exact h6.2⟩
    · rw [← hpar]; exact h1 r (by rw [hth]; exact hr)
    · rw [← hth]; exact h2 o (by rw [ho]; exact ho')
    · rw [← hth]; exact h5 jk (by rw [hl, hrh]; exact hjk)
    · -- (a through-changing callee is a `thru` one, in the completion too)
      have hgc := (hcl.1 g).mpr hg
      have hge := hc.callee hf hgc
      obtain ⟨fg, hfg, hth⟩ := h3 g hgc (ThruFn.uncomplete hc hge.1 hge.2 hgt)
      have hlt : g < P.length := (List.getElem?_eq_some_iff.mp hfg).1
      by_cases hA : g ∈ A
      · obtain ⟨f1, f1', hf1, hf1', hs1, _, _⟩ := hc.stub g hA
        rw [hfg] at hf1; cases hf1
        exact ⟨f1', hf1', by rw [← hs1.thruOn]; exact hth.1, fun hne' => by
          rw [← hs1.thruPart, ← hs1.thruOn]; exact hth.2 (by rw [hs.thruPart]; exact hne')⟩
      · exact ⟨fg, by rw [hc.keep g hA hlt]; exact hfg, hth.1, fun hne' => hth.2 (by rw [hs.thruPart]; exact hne')⟩
  · obtain ⟨Ea, hEa, hl, hcan, hF, hdb, hds, hno, hargs, hne, hsurv, hmut, hsh, hsp, hshape, hpart, hnrb⟩ :=
      h.2 q (by rw [hs.thruOn]; exact hq)
    refine ⟨Ea, hEa, hl, hcan, hF, hdb, hds, hno, hargs, hne, fun i hi => ?_, hmut, hsh, hsp, hshape,
      fun hk => by rw [← hs.thruPart]; exact hpart hk, hnrb⟩
    have hi' : i < f.params.length := by rw [hpar]; exact hi
    have he : f'.params[i] = f.params[i] := List.getElem_of_eq hpar.symm hi
    rw [he]; exact hsurv i hi'

/-- A call typed over `P` is typed over a completion. -/
theorem CallT.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {Γ : Ctx} {F : List Var}
    {f : Nat} {args : List Var} {E : Entry} {Γ' : Ctx} :
    CallT P Γ F f args E Γ' → CallT P' Γ F f args E Γ' := by
  intro h
  obtain ⟨fn, hf, hlen, hargs, hnf, hds, hE, hΓ, hthru, hton⟩ := h
  obtain ⟨fn', hf', hs, hsc⟩ := hc.fn_at hf
  refine ⟨fn', hf', ?_⟩
  rw [← hs.params, callRes_sig hs, callPost_sig hs]
  rcases hsc with ⟨hp, -⟩ | ⟨hn, hsc⟩
  · -- (an open stub: called with nothing)
    have ha : args = [] := by rw [hp] at hlen; exact List.length_eq_zero_iff.mp hlen
    subst ha
    refine ⟨hlen, hargs, hnf, hds, hE, hΓ, fun _ => Or.inl fun r hr => ?_, ThruCallOK.nil ?_⟩
    · simp [callR] at hr
    · have h0 : fn'.params = [] := hs.params ▸ hp
      simp [Fn.thruOn, h0]
  refine ⟨hlen, hargs, hnf, hds, hE, hΓ, fun ht => ?_, ThruCallOK.complete hc hf hs hsc hton⟩
  rcases hthru (ThruFn.uncomplete hc (.inl (List.getElem?_eq_some_iff.mp hf).1) hn ht) with hr | hk
  · exact Or.inl hr
  · refine Or.inr (hk.imp (CallThruOK.transfer hs fun g hg => ?_) fun hne => by rw [← hs.thruOn]; exact hne)
    have hgc := (hsc.1 g).mpr hg
    have hge := hc.callee hf hgc
    exact ⟨hgc, ThruFn.uncomplete hc hge.1 hge.2⟩

/-- AGORA-1528: ... and what a direct call writes back is by the callee's
    signature. -/
theorem CallBT.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {Γ : Ctx} {F : List Var}
    {f : Nat} {args : List Var} {E : Entry} {Γ' : Ctx} :
    CallBT P Γ F f args E Γ' → CallBT P' Γ F f args E Γ' := by
  rintro ⟨fn, Γ1, hf, h, hb, rfl⟩
  obtain ⟨fn', hf', hs, _⟩ := hc.fn_at hf
  have hbk : fn'.bkArgs args = fn.bkArgs args := by simp only [Fn.bkArgs, Fn.thruBk, hs.thruOn, hs.thruPart]
  exact ⟨fn', Γ1, hf', CallT.complete hc h, fun a ha => hb a (hbk ▸ ha), by rw [hbk]⟩

/-- AGORA-1174: a kept call reads only its callee's signature. -/
theorem KeptCall.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {Γ : Ctx} {F : List Var}
    {x : Var} {f : Nat} {args : List Var} {j : Nat} {u : Ty} {sv : Var} :
    KeptCall P Γ F x f args j u sv → KeptCall P' Γ F x f args j u sv := by
  rintro ⟨fn, hf, hro, hrd, hu, hjk, hpj, rest⟩
  obtain ⟨fn', hf', hs, _⟩ := hc.fn_at hf
  exact ⟨fn', hf', by rw [← hs.resOwn]; exact hro, by rw [← hs.resTy]; exact hrd, hu,
    by rw [← hs.keeps]; exact hjk, by rw [← hs.params]; exact hpj, rest⟩

/-- A function whose body is no stub's (`.seq _ .panic`) is outside `A`:
    the completion holds the very same function. -/
theorem CompletesO.same_of_shape {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {fn : Fn}
    (hf : P[f]? = some fn) (hb : ∀ s, fn.body ≠ .seq s .panic) : P'[f]? = some fn := by
  by_cases hA : f ∈ A
  · obtain ⟨g1, _, hg1, _, _, _, s, hs⟩ := hc.stub f hA
    rw [hf] at hg1; cases hg1; exact absurd hs (hb s)
  · rw [hc.keep f hA (List.getElem?_eq_some_iff.mp hf).1, hf]

theorem DtorOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {t : Ty} :
    DtorOK P f t → DtorOK P' f t := by
  intro ⟨fn, hf, hp, hr, ho, hl, hrh, hoh, hth, hton⟩
  obtain ⟨fn', hf', hs, -⟩ := hc.fn_at hf
  exact ⟨fn', hf', hs.params ▸ hp, hs.resTy ▸ hr, hs.resOwn ▸ ho, hs.lends ▸ hl, hs.rholds ▸ hrh,
    hs.outHolds ▸ hoh, fun h => hth (ThruFn.back hc hf (by rw [hp]; exact List.cons_ne_nil _ _) h), hs.thruOn ▸ hton⟩

theorem GlueOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {t : Ty} :
    GlueOK P f t → GlueOK P' f t := by
  intro ⟨fn, a, b, hf, ht, hp, hr, ho, hl, hrh, hoh, hth, x, z, s, hb, hg⟩
  have hf' := hc.same_of_shape hf (by intro s' h; rw [hb] at h; cases h)
  exact ⟨fn, a, b, hf', ht, hp, hr, ho, hl, hrh, hoh, fun h => hth (ThruFn.back hc hf (by rw [hp]; exact List.cons_ne_nil _ _) h), x, z, s, hb, hg⟩

theorem EnumGlueOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {t : Ty} :
    EnumGlueOK P f t → EnumGlueOK P' f t := by
  intro ⟨fn, a, b, sa, sb, hf, ht, hp, hr, ho, hl, hrh, hoh, hth, hb, rest⟩
  have hf' := hc.same_of_shape hf (by intro s' h; rw [hb] at h; cases h)
  exact ⟨fn, a, b, sa, sb, hf', ht, hp, hr, ho, hl, hrh, hoh, fun h => hth (ThruFn.back hc hf (by rw [hp]; exact List.cons_ne_nil _ _) h), hb, rest⟩

theorem ImplGlueOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {t : Ty} {h i : Nat} :
    ImplGlueOK P f t h i → ImplGlueOK P' f t h i := by
  intro ⟨fn, w, r, e, hf, hst, hp, hr, ho, hl, hrh, hoh, hth, hg, hd, hb⟩
  have hf' := hc.same_of_shape hf (by intro s' h; rw [hb] at h; cases h)
  refine ⟨fn, w, r, e, hf', hst, hp, hr, ho, hl, hrh, hoh, fun h => hth (ThruFn.back hc hf (by rw [hp]; exact List.cons_ne_nil _ _) h), ?_,
    DtorOK.complete hc hd, hb⟩
  rcases hg with hg | hg
  · exact Or.inl (GlueOK.complete hc hg)
  · exact Or.inr (EnumGlueOK.complete hc hg)

theorem ClosureGlueOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {t : Ty} :
    ClosureGlueOK P f t → ClosureGlueOK P' f t := by
  intro ⟨fn, ms, j, σ, sig, r, e, hf, ht, hp, hr, ho, hl, hrh, hoh, hth, hj, hσ, hsp, hb⟩
  have hf' := hc.same_of_shape hf (by intro s' h; rw [hb] at h; cases h)
  obtain ⟨sig', hσ', hs, -⟩ := hc.fn_at hσ
  exact ⟨fn, ms, j, σ, sig', r, e, hf', ht, hp, hr, ho, hl, hrh, hoh, fun h => hth (ThruFn.back hc hf (by rw [hp]; exact List.cons_ne_nil _ _) h),
    hj, hσ', hs.params ▸ hsp, hb⟩

theorem DropFnOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {t : Ty} :
    DropFnOK P f t → DropFnOK P' f t := by
  rintro (⟨hd, hh⟩ | hg | ⟨h, i, hi⟩ | he | hcl)
  · exact Or.inl ⟨DtorOK.complete hc hd, hh⟩
  · exact Or.inr (Or.inl (GlueOK.complete hc hg))
  · exact Or.inr (Or.inr (Or.inl ⟨h, i, ImplGlueOK.complete hc hi⟩))
  · exact Or.inr (Or.inr (Or.inr (Or.inl (EnumGlueOK.complete hc he))))
  · exact Or.inr (Or.inr (Or.inr (Or.inr (ClosureGlueOK.complete hc hcl))))

theorem LetdFn.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {t a : Ty}
    {x : Var} {s : Stmt} : LetdFn P f t a x s → LetdFn P' f t a x s := by
  intro ⟨hd, hg⟩
  refine ⟨DropFnOK.complete hc hd, fun g ha hne => ?_⟩
  obtain ⟨i, r, k, hi, hs⟩ := hg g ha hne
  exact ⟨i, r, k, ImplGlueOK.complete hc hi, hs⟩

theorem TakeOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {Γ : Ctx} {r : Rhs} :
    TakeOK P Γ r → TakeOK P' Γ r :=
  fun h y Ey g u hr hy ht => EnumGlueOK.complete hc (h y Ey g u hr hy ht)

/-- What a completion holds at the index of a function of `P` has its
    signature. -/
theorem CompletesO.same_sig {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {fn fn' : Fn}
    (hf : P[f]? = some fn) (hf' : P'[f]? = some fn') : SameSig fn fn' := by
  obtain ⟨g, hg, hs, -⟩ := hc.fn_at hf
  rw [hf'] at hg; cases hg; exact hs

-- One premise of a `StmtT` rule over `P'`, from the same premise over `P`:
-- as it is, or by its transfer lemma (`hc : CompletesO A P P'`).
set_option hygiene false in
local macro "transfer_premise" : tactic =>
  `(tactic| (try (first
    | assumption
    | (exact CallT.complete hc ‹_›)
    | (exact CallBT.complete hc ‹_›)
    | (exact KeptCall.complete hc ‹_›)
    | (exact TakeOK.complete hc ‹_›)
    | (exact LetdFn.complete hc ‹_›)
    | (exact DropFnOK.complete hc ‹_›))))

theorem StmtT.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {ξ : Exits} {Γ : Ctx}
    {F : List Var} {s : Stmt} {Δ : Ctx} : StmtT P ξ Γ F s Δ → StmtT P' ξ Γ F s Δ := by
  intro h
  induction h
  case skip => apply StmtT.skip <;> transfer_premise
  case seq => apply StmtT.seq <;> transfer_premise
  case letv => apply StmtT.letv <;> transfer_premise
  case letu => apply StmtT.letu <;> transfer_premise
  case letk => apply StmtT.letk <;> transfer_premise
  case letks => apply StmtT.letks <;> transfer_premise
  case letki => apply StmtT.letki <;> transfer_premise
  case letdk => apply StmtT.letdk <;> transfer_premise
  case letak => apply StmtT.letak <;> transfer_premise
  case letcall =>
    rename_i h4 _ _ hdk _ _
    apply StmtT.letcall <;> transfer_premise
    exact fun fn' hf' hro hd => by
      obtain ⟨fn, _, hf, -⟩ := h4
      have hs := hc.same_sig hf hf'
      exact hdk fn hf (hs.resOwn.trans hro) (by rw [hs.resTy]; exact hd)
  case letcallk => apply StmtT.letcallk <;> transfer_premise
  case scope => apply StmtT.scope <;> transfer_premise
  case rbind => apply StmtT.rbind <;> transfer_premise
  case frozen => apply StmtT.frozen <;> transfer_premise
  case assign => apply StmtT.assign <;> transfer_premise
  case assignk => apply StmtT.assignk <;> transfer_premise
  case assignm => apply StmtT.assignm <;> transfer_premise
  case ite => apply StmtT.ite <;> transfer_premise
  case «while» => apply StmtT.«while» <;> transfer_premise
  case push => apply StmtT.push <;> transfer_premise
  case free => apply StmtT.free <;> transfer_premise
  case sub => apply StmtT.sub <;> transfer_premise
  case panic => apply StmtT.panic <;> transfer_premise
  case letrec =>
    rename_i h1 h2 h3 h4 h5 h6 h7 h8 _ h10 ih
    obtain ⟨fn', hf', hs, -⟩ := hc.fn_at h4
    exact StmtT.letrec h1 h2 h3 hf' (hs.params ▸ h5) (hs.resTy ▸ h6) (hs.resOwn ▸ h7) (CallT.complete hc h8) ih h10
  case unpair =>
    apply StmtT.unpair <;> transfer_premise
    rcases (‹_ ∨ ∃ f, _ ∧ GlueOK P f _›) with h | ⟨f, h1, h2⟩
    · exact Or.inl h
    · exact Or.inr ⟨f, h1, GlueOK.complete hc h2⟩
  case callc =>
    rename_i h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 _ h13 hdk hnr ih
    obtain ⟨sig', hσ', hs, -⟩ := hc.fn_at h7
    exact StmtT.callc h1 h2 h3 h4 h5 h6 hσ' (hs.params ▸ h8) (hs.outHolds ▸ h9) (CallT.complete hc h10) h11 ih h13
      (fun hro hd => hdk (hs.resOwn.trans hro) (by rw [hs.resTy]; exact hd)) hnr
  case catchR => apply StmtT.catchR <;> transfer_premise
  case letd =>
    apply StmtT.letd <;> transfer_premise
    obtain ⟨h1, h2⟩ := (‹LetdFn P _ _ _ _ _ ∧ TakeOK P _ _›)
    exact ⟨LetdFn.complete hc h1, TakeOK.complete hc h2⟩
  case withLock => apply StmtT.withLock <;> transfer_premise
  case scopeL => apply StmtT.scopeL <;> transfer_premise
  case insert => apply StmtT.insert <;> transfer_premise
  case withElem => apply StmtT.withElem <;> transfer_premise
  case give => apply StmtT.give <;> transfer_premise
  case callcE =>
    rename_i h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 h14 h15 h16 _ h18 h19 hdk hnr hofc ih
    obtain ⟨sig', hσ', hs, -⟩ := hc.fn_at h9
    exact StmtT.callcE h1 h2 h3 h4 h5 h6 h7 h8 hσ' (by rw [← hs.params, ← hs.resOwn]; exact h10)
      (hs.lends ▸ h11) (hs.rholds ▸ h12) (hs.outHolds ▸ h13) h14 h15 (CallT.complete hc h16) ih h18
      (fun h => h19 (ThruFn.back hc h9 (by
        rcases h10 with ⟨ps, h, -⟩ | ⟨h, -⟩ <;> rw [h] <;> exact List.cons_ne_nil _ _) h))
      (fun hro hd => hdk (hs.resOwn.trans hro) (by rw [hs.resTy]; exact hd)) hnr hofc
  case scopeD =>
    apply StmtT.scopeD <;> transfer_premise
    obtain ⟨E, t, h1, h2, h3, h4, h5, h6⟩ := (‹∃ E t, _ ∧ _ ∧ _ ∧ _ ∧ DropFnOK P _ t ∧ _›)
    exact ⟨E, t, h1, h2, h3, h4, DropFnOK.complete hc h5, h6⟩
  case editB => apply StmtT.editB <;> transfer_premise
  case editBV => apply StmtT.editBV <;> transfer_premise
  case takeB => apply StmtT.takeB <;> transfer_premise
  case takeBV => apply StmtT.takeBV <;> transfer_premise
  case exit => apply StmtT.exit <;> transfer_premise
  case block => apply StmtT.block <;> transfer_premise
  case loop => apply StmtT.loop <;> transfer_premise

theorem Implements.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {f : Nat} {te : Ty}
    {cs : List (Var × PMode × Ty)} {σ : Nat} : Implements P f te cs σ → Implements P' f te cs σ := by
  intro ⟨fn, sig, hf, hσ, hp, hrv, hr, ho, hl, hrh, hoh, hth, hton⟩
  obtain ⟨fn', hf', hs, -⟩ := hc.fn_at hf
  obtain ⟨sig', hσ', hs', -⟩ := hc.fn_at hσ
  have hrecv : sig.recvMode = sig'.recvMode := by simp only [Fn.recvMode, hs'.params]
  refine ⟨fn', sig', hf', hσ', ?_, ?_, ?_, ?_, ?_, ?_, ?_, fun h => ?_, hs.thruOn ▸ hton⟩
  · rw [← hs.params, ← hs'.params, ← hrecv]; exact hp
  · rw [← hrecv]; exact hrv
  · rw [← hs.resTy, ← hs'.resTy]; exact hr
  · rw [← hs.resOwn, ← hs'.resOwn]; exact ho
  · rw [← hs.lends, ← hs'.lends]; exact hl
  · rw [← hs.rholds, ← hs'.rholds]; exact hrh
  · rw [← hs.outHolds, ← hs'.outHolds]; exact hoh
  · obtain ⟨h1, h2, h3, h4⟩ := hth (ThruFn.back hc hf (by rw [hp]; exact List.cons_ne_nil _ _) h)
    exact ⟨ThruFn.complete hc h1, h2, hrecv ▸ h3, hs'.thruOn ▸ h4⟩

theorem CodeOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {fs : List Nat} {te : Ty}
    {ms : List Nat} {cs : List (Var × PMode × Ty)} : CodeOK P fs te ms cs → CodeOK P' fs te ms cs :=
  fun ⟨hl, h⟩ => ⟨hl, fun j f σ hf hσ => Implements.complete hc (h j f σ hf hσ)⟩

theorem Rhs.codeOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {r : Rhs} :
    r.codeOK P → r.codeOK P' := by
  intro h
  cases r with
  | pack fs te ms q cs => exact CodeOK.complete hc h
  | arcNew t q => exact fun f u hr => DropFnOK.complete hc (h f u hr)
  | lockNew t q => exact fun f u hr => DropFnOK.complete hc (h f u hr)
  | cellNew t q => exact fun f u hr => DropFnOK.complete hc (h f u hr)
  | _ => trivial

theorem Stmt.codesOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') :
    ∀ {s : Stmt}, s.codesOK P → s.codesOK P' := by
  intro s
  induction s <;> intro h <;> simp only [Stmt.codesOK] at h ⊢ <;>
    first
    | trivial
    | exact ⟨‹_ → _› h.1, ‹_ → _› h.2⟩
    | exact ⟨Rhs.codeOK.complete hc h.1, ‹_ → _› h.2⟩
    | exact Rhs.codeOK.complete hc h
    | exact ‹_ → _› h

theorem EnumGlueOK.not_stub {P : Prog} {f : Nat} {u : Ty} {fn : Fn} (hg : EnumGlueOK P f u)
    (hf : P[f]? = some fn) : ∀ s, fn.body ≠ .seq s .panic := by
  obtain ⟨fn0, _, _, _, _, hf0, _, _, _, _, _, _, _, _, hb, _⟩ := hg
  rw [hf] at hf0; cases hf0; intro s h; rw [hb] at h; cases h

theorem ClosureGlueOK.not_stub {P : Prog} {f : Nat} {u : Ty} {fn : Fn} (hg : ClosureGlueOK P f u)
    (hf : P[f]? = some fn) : ∀ s, fn.body ≠ .seq s .panic := by
  obtain ⟨fn0, _, _, _, _, _, _, hf0, _, _, _, _, _, _, _, _, _, _, _, hb⟩ := hg
  rw [hf] at hf0; cases hf0; intro s h; rw [hb] at h; cases h

theorem DtorParamsOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {fn : Fn} :
    DtorParamsOK P fn → DtorParamsOK P' fn := by
  intro ⟨h1, h2, h3⟩
  refine ⟨fun i hi hs hd => ?_, h2, fun ho hd => ?_⟩
  · obtain ⟨hm, ha⟩ := h1 i hi hs hd
    refine ⟨?_, ha⟩
    rcases hm with hm | ⟨f, u, hf, hg⟩
    · exact Or.inl hm
    · rcases hg with hg | hg
      · exact Or.inr ⟨f, u, hc.same_of_shape hf (EnumGlueOK.not_stub hg hf), Or.inl (EnumGlueOK.complete hc hg)⟩
      · exact Or.inr ⟨f, u, hc.same_of_shape hf (ClosureGlueOK.not_stub hg hf), Or.inr (ClosureGlueOK.complete hc hg)⟩
  · obtain ⟨hasg, g, t, hr, hv, hfn, hd'⟩ := h3 ho hd
    exact ⟨hasg, g, t, hr, hv, hfn, DropFnOK.complete hc hd'⟩

/-- AGORA-1174: a kept parameter over `P` is kept over a completion. -/
theorem KeepOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {fn : Fn} {j : Nat} :
    KeepOK P fn j → KeepOK P' fn j := by
  intro ⟨hj, u, hp, Δ, hb, rest⟩
  exact ⟨hj, u, hp, Δ, StmtT.complete hc hb, rest⟩

/-- A function typed over `P` is typed over a completion. -/
theorem FnOK.complete {A : List Nat} {P P' : Prog} (hc : CompletesO A P P') {fn : Fn} :
    FnOK P fn → FnOK P' fn := by
  intro ⟨h1, h2, h3, h4, hk, h5, h6, h7, h8, h9, h10, h11, h12, Δ, hb, rest⟩
  exact ⟨h1, h2, h3, h4, fun j hj => KeepOK.complete hc (hk j hj), h5, h6, h7, h8, h9, h10, h11,
    DtorParamsOK.complete hc h12, Δ, StmtT.complete hc hb, rest⟩

/-- The assumed functions of a completion are well-typed and keep their
    code invariant: the hypothesis a conditional certificate rests on, one
    ledger row per function. -/
def AssumedOK (A : List Nat) (P' : Prog) : Prop :=
  ∀ i ∈ A, ∃ fn, P'[i]? = some fn ∧ FnOK P' fn ∧ fn.body.codesOK P'

/-- A body of the stub's shape. -/
def _root_.A2.Stmt.isStubB : Stmt → Bool
  | .seq _ .panic => true
  | _ => false

theorem Stmt.isStubB_sound {s : Stmt} (h : s.isStubB = true) : ∃ s', s = .seq s' .panic := by
  cases s with
  | seq a b => cases b <;> simp [Stmt.isStubB] at h ⊢
  | _ => simp [Stmt.isStubB] at h

/-- `fnAtB`, and at an assumed index that `P` holds a stub. -/
def fnAtBA (P : Prog) (A : List Nat) (f : Nat) : Bool := match fnOf P f with
  | some fn => if f ∈ A then fn.body.isStubB else fnOK2B P f fn && stmtCodesB P fn.body
  | none => true

/-- `progOK2B` but at the assumed indices, where `P` holds a stub. -/
def progOK2BA (P : Prog) (A : List Nat) : Bool :=
  -- (every assumed index names a function: one past the end could never
  -- be completed)
  A.all (fun i => decide (i < P.length)) && (List.range P.length).all (fnAtBA P A)

/-- `progOK2BA` from its parts (`AllTo.step`). -/
theorem progOK2BA_of {P : Prog} {A : List Nat} {n : Nat} (h : AllTo (fnAtBA P A) n) (hn : P.length = n)
    (hA : A.all (fun i => decide (i < n)) = true) : progOK2BA P A = true := by
  rw [progOK2BA, hn, hA, h.all]; rfl

theorem progOK2BA_sound {P : Prog} {A : List Nat} (h : progOK2BA P A = true) :
    (∀ i, i ∉ A → ∀ fn, P[i]? = some fn → FnOK P fn ∧ fn.body.codesOK P) ∧
      (∀ i ∈ A, ∀ fn, P[i]? = some fn → ∃ s, fn.body = .seq s .panic) ∧ ∀ i ∈ A, i < P.length := by
  simp only [progOK2BA, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  obtain ⟨hA, h⟩ := h
  have hat : ∀ i fn, P[i]? = some fn →
      (if i ∈ A then fn.body.isStubB else fnOK2B P i fn && stmtCodesB P fn.body) = true := by
    intro i fn hf
    have hlt : i < P.length := by
      rcases Nat.lt_or_ge i P.length with h' | h'
      · exact h'
      · rw [List.getElem?_eq_none h'] at hf; cases hf
    have := h i (List.mem_range.mpr hlt)
    rw [fnAtBA, fnOf_eq, hf] at this; exact this
  refine ⟨fun i hA fn hf => ?_, fun i hA fn hf => ?_, hA⟩
  · have := hat i fn hf
    split at this
    · exact absurd ‹i ∈ A› hA
    · simp only [Bool.and_eq_true] at this
      exact ⟨fnOK2B_sound hf this.1, stmtCodesB_sound this.2⟩
  · have := hat i fn hf
    split at this
    · exact Stmt.isStubB_sound this
    · exact absurd hA ‹i ∉ A›

/-- `f` names no open stub, decided. -/
def notOpenB (P : Prog) (f : Nat) : Bool := match fnOf P f with
  | some fn => !fn.body.isOpenB
  | none => true

theorem notOpenB_sound {P : Prog} {f : Nat} (h : notOpenB P f = true) : NotOpen P f := by
  intro fn hf
  rw [notOpenB, fnOf_eq, hf] at h
  simpa using h

/-- What the checker asks of a program with an open stub (`OpenOK`): nothing
    of one without. -/
def openOKB (P : Prog) : Bool :=
  !hasOpenB P || P.all fun fn => (!fn.body.isOpenB || fn.params.isEmpty) &&
    fn.body.calls.all fun g => decide (g < P.length) && notOpenB P g

theorem openOKB_sound {P : Prog} (h : openOKB P = true) (ho : hasOpenB P = true) : OpenOK P := by
  intro f fn hf
  rw [openOKB, ho] at h
  simp only [Bool.not_true, Bool.false_or, List.all_eq_true, Bool.and_eq_true, Bool.or_eq_true,
    Bool.not_eq_true', decide_eq_true_eq] at h
  obtain ⟨h1, h2⟩ := h fn (List.mem_of_getElem? hf)
  refine ⟨fun hb => ?_, fun g hg => ⟨(h2 g hg).1, notOpenB_sound (h2 g hg).2⟩⟩
  rcases h1 with h1 | h1
  · rw [hb] at h1; cases h1
  · exact List.isEmpty_iff.mp h1

/-- The functions a completion's claim assumes: the program's own at `A`, and
    every one a completion holds past the program's end. -/
def openA (A : List Nat) (P P' : Prog) : List Nat :=
  A ++ (List.range P'.length).filter fun i => decide (P.length ≤ i)

theorem mem_openA {A : List Nat} {P P' : Prog} {i : Nat} :
    i ∈ openA A P P' ↔ i ∈ A ∨ i < P'.length ∧ P.length ≤ i := by
  simp [openA]

theorem not_openA {A : List Nat} {P P' : Prog} {i : Nat} (h : i ∉ openA A P P') (hi : i < P'.length) :
    i ∉ A ∧ i < P.length := by
  rw [mem_openA] at h
  exact ⟨fun hA => h (.inl hA), Nat.lt_of_not_le fun hP => h (.inr ⟨hi, hP⟩)⟩

/-- A completion with no function of its own adds nothing to assume. -/
theorem openA_same {A : List Nat} {P P' : Prog} (h : P'.length = P.length) : openA A P P' = A := by
  rw [openA, h, List.filter_eq_nil_iff.mpr, List.append_nil]
  intro i hi
  simpa using List.mem_range.mp hi

/-- The checker's verdict on a program with assumed functions `A`. -/
def certOK2BA (P : Prog) (A : List Nat) (s : Stmt) (nv : Nat) : Bool :=
  progOK2BA P A && (checkA2 P s.vars (fun _ => none) [] s).isSome && stmtCodesB P s && s.src &&
    s.vars.all (fun v => decide (v < nv)) && openOKB P

/-- A completion of an accepted program is typed. -/
theorem certOK2BA_open {P P' : Prog} {A : List Nat} {s : Stmt} {nv : Nat}
    (h : certOK2BA P A s nv = true) (hc : CompletesOpen A P P') (ha : AssumedOK (openA A P P') P') :
    CompletesO A P P' ∧ ProgOK P' ∧ ProgCodes P' ∧ (∃ Δ, StmtT P' .none (fun _ => none) [] s Δ) ∧
      s.src = true ∧ s.codesOK P' ∧ ∀ v ∈ s.vars, v < nv := by
  simp only [certOK2BA, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq,
    Option.isSome_iff_exists] at h
  obtain ⟨⟨⟨⟨⟨hP, ⟨Δ, hck⟩⟩, hsc⟩, hs⟩, hv⟩, ho⟩ := h
  have hc : CompletesO A P P' := ⟨hc, openOKB_sound ho⟩
  obtain ⟨hok, -, -⟩ := progOK2BA_sound hP
  obtain ⟨ht, _⟩ := checkA2_sound (ξ := .none) (fun _ _ => rfl) (fun v hv => hv) hck
  have hfn : ∀ fn ∈ P', FnOK P' fn ∧ fn.body.codesOK P' := by
    intro fn hfn
    obtain ⟨i, hlt, hget⟩ := List.mem_iff_getElem.mp hfn
    have hi : P'[i]? = some fn := by rw [List.getElem?_eq_getElem hlt, hget]
    by_cases hA : i ∈ openA A P P'
    · obtain ⟨fn', hf', hok', hc'⟩ := ha i hA
      rw [hi] at hf'; cases hf'; exact ⟨hok', hc'⟩
    · obtain ⟨hA, hlt'⟩ := not_openA hA hlt
      have hk := hc.keep i hA hlt'
      rw [hi] at hk
      obtain ⟨h1, h2⟩ := hok i hA fn hk.symm
      exact ⟨FnOK.complete hc h1, Stmt.codesOK.complete hc h2⟩
  exact ⟨hc, fun fn h => (hfn fn h).1, fun fn h => (hfn fn h).2, ⟨Δ, StmtT.complete hc ht⟩, hs,
    Stmt.codesOK.complete hc (stmtCodesB_sound hsc), fun v h => hv v h⟩

/-- … of a program of the same length, with the functions `A` alone assumed. -/
theorem certOK2BA_typed {P P' : Prog} {A : List Nat} {s : Stmt} {nv : Nat}
    (h : certOK2BA P A s nv = true) (hc : Completes A P P') (ha : AssumedOK A P') :
    ProgOK P' ∧ ProgCodes P' ∧ (∃ Δ, StmtT P' .none (fun _ => none) [] s Δ) ∧ s.src = true ∧
      s.codesOK P' ∧ ∀ v ∈ s.vars, v < nv :=
  (certOK2BA_open h hc.toOpen (openA_same hc.len ▸ ha)).2

/-- `M.safe`, conditional, of a program with an open stub (AGORA-1644): every
    completion in which the assumed functions, and the ones it has past the
    program's own, are well-typed never gets stuck. -/
theorem cert_safe_open {P : Prog} {A : List Nat} {s : Stmt} {nv : Nat} (h : certOK2BA P A s nv = true) :
    ∀ P', CompletesOpen A P P' → AssumedOK (openA A P P') P' →
      ∀ m' s', Steps P' (emptyMem nv) s (.ok m' s') → ¬ Stuck P' m' s' := by
  intro P' hc ha
  obtain ⟨-, hok, hcodes, ⟨_, ht⟩, hs, hsc, hv⟩ := certOK2BA_open h hc ha
  exact fun _ _ hr => memory_safe hok hcodes ht hs hsc hv hr

/-- `M.leak`, conditional, of a program with an open stub, a finished run. -/
theorem cert_leak_end_open {P : Prog} {A : List Nat} {s : Stmt} {nv : Nat} (h : certOK2BA P A s nv = true) :
    ∀ P', CompletesOpen A P P' → AssumedOK (openA A P P') P' →
      ∀ m', Steps P' (emptyMem nv) s (.ok m' .skip) →
        (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  intro P' hc ha
  obtain ⟨-, hok, hcodes, ⟨_, ht⟩, hs, hsc, hv⟩ := certOK2BA_open h hc ha
  exact fun _ hr => no_leak_end hok hcodes ht hs hsc hv hr

/-- `M.leak`, conditional, of a program with an open stub, a run ended by an
    uncaught panic. -/
theorem cert_leak_panic_open {P : Prog} {A : List Nat} {s : Stmt} {nv : Nat} (h : certOK2BA P A s nv = true) :
    ∀ P', CompletesOpen A P P' → AssumedOK (openA A P P') P' →
      ∀ m', Steps P' (emptyMem nv) s (.panic m') →
        (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  intro P' hc ha
  obtain ⟨-, hok, hcodes, ⟨_, ht⟩, hs, hsc, hv⟩ := certOK2BA_open h hc ha
  exact fun _ hr => no_leak_panic hok hcodes ht hs hsc hv hr

/-- `M.safe`, conditional: every completion of the program in which the
    assumed functions are well-typed never gets stuck. -/
theorem cert_safe_cond {P : Prog} {A : List Nat} {s : Stmt} {nv : Nat} (h : certOK2BA P A s nv = true) :
    ∀ P', Completes A P P' → AssumedOK A P' →
      ∀ m' s', Steps P' (emptyMem nv) s (.ok m' s') → ¬ Stuck P' m' s' := by
  intro P' hc ha
  obtain ⟨hok, hcodes, ⟨_, ht⟩, hs, hsc, hv⟩ := certOK2BA_typed h hc ha
  exact fun _ _ hr => memory_safe hok hcodes ht hs hsc hv hr

/-- `M.leak`, conditional, a finished run. -/
theorem cert_leak_end_cond {P : Prog} {A : List Nat} {s : Stmt} {nv : Nat} (h : certOK2BA P A s nv = true) :
    ∀ P', Completes A P P' → AssumedOK A P' →
      ∀ m', Steps P' (emptyMem nv) s (.ok m' .skip) →
        (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  intro P' hc ha
  obtain ⟨hok, hcodes, ⟨_, ht⟩, hs, hsc, hv⟩ := certOK2BA_typed h hc ha
  exact fun _ hr => no_leak_end hok hcodes ht hs hsc hv hr

/-- `M.leak`, conditional, a run ended by an uncaught panic. -/
theorem cert_leak_panic_cond {P : Prog} {A : List Nat} {s : Stmt} {nv : Nat} (h : certOK2BA P A s nv = true) :
    ∀ P', Completes A P P' → AssumedOK A P' →
      ∀ m', Steps P' (emptyMem nv) s (.panic m') →
        (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none := by
  intro P' hc ha
  obtain ⟨hok, hcodes, ⟨_, ht⟩, hs, hsc, hv⟩ := certOK2BA_typed h hc ha
  exact fun _ hr => no_leak_panic hok hcodes ht hs hsc hv hr

end C

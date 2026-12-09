module

public import C.A2Call
import A2.Call
import A2.Frame
import A2.Wf

@[expose] public section

/-!
# C7t: a scope whose body always leaves by an exit (AGORA-1055)

A body that never reaches its end (it ends in an `exit`, as a `break`
inside a `let` does) may be typed as ending in any context the exit's
rule allows (`PanicPrem` from the context the exit is taken in): that end
is never reached. `checkXTc` carries this as the result's `tail`. A scope
around such a body (`letv`, `scope`, `letcall`) never reaches its own end
either, so it may end in any context `PanicPrem` allows from the exit's
context with the scope left (`exitScope`): `tail_under` builds, for each
such context `Δ'`, the end context of the body (`tailCtx`, the binding
itself dead there) from which the scope's rule ends in exactly `Δ'`.
-/

namespace C

open A2

/-- The binding of a scope at its body's end, where that end is never
    reached: dead. -/
def tailE (E : Entry) : Entry := { E with live := false }

/-- The end context of a scope's body that always exits, for the end
    context `Δ'` asked of the scope: `Δ'`, with the binding `x` as the exit
    left it, dead. -/
def tailCtx (Te Δ' : Ctx) (x : Var) : Ctx := upd Δ' x ((Te x).map tailE)

@[simp] theorem tailE_vdeps (E : Entry) : (tailE E).vdeps = E.vdeps := rfl

theorem killE_fixed_iff {e : Eff} {hv : Bool} {x : Var} {E : Entry} :
    (killE e hv x E).fixed ↔ E.fixed := by
  simp only [Entry.fixed_def, killE_mode, killE_ty]

/-- A live entry of a well-formed context that lacks `x` is not hit by `x`. -/
theorem hits_false_of_unbound {Γ : Ctx} {x v : Var} {E : Entry} (hw : CtxWF Γ) (hx : Γ x = none)
    (hE : Γ v = some E) (hl : E.live = true) (e : Eff) (hv : Bool) : hits e hv x E = false := by
  cases hh : hits e hv x E with
  | false => rfl
  | true =>
    exfalso
    unfold hits at hh
    simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq,
      List.any_eq_true] at hh
    obtain ⟨hg, d, hd, hr, _⟩ := hh
    have hn : E.ty ≠ .int ∨ E.mode = .rootb := hg
    obtain ⟨Er, hEr, _⟩ := hw.live v E hE hl hn d.root (List.mem_map_of_mem hd)
    rw [hr, hx] at hEr; cases hEr

/-- ... so ending `x`'s scope changes nothing in it. -/
theorem kill_eq_of_unbound {Γ : Ctx} {x : Var} (hw : CtxWF Γ) (hx : Γ x = none) :
    kill .replace false x Γ = Γ := by
  funext v
  unfold kill
  cases hE : Γ v with
  | none => rfl
  | some E =>
    simp only [Option.map_some, Option.some.injEq]
    cases hl : E.live with
    | false => exact killE_dead hl
    | true => unfold killE; rw [hits_false_of_unbound hw hx hE hl]; rfl

/-- What `CtxWF Γ` says of the roots a binding `letd` made views in memory:
    they are bound, so none is a name `Γ` lacks. -/
theorem dbind_root_ne {Γ : Ctx} {x v : Var} {E : Entry} (hw : CtxWF Γ) (hx : Γ x = none)
    (hE : Γ v = some E) (hd : E.dbind = true) (hos : E.mode.ownSlot = true)
    (hn : E.ty ≠ .int ∨ E.mode = .rootb) {d : Dep} (hdd : d ∈ E.vdeps) (hnm : d.kind.isName = false) :
    d.root ≠ x := by
  intro hr
  obtain ⟨Er, hEr, _⟩ := hw.dtor v E hE hd hos hn d hdd hnm
  rw [hr, hx] at hEr; cases hEr

/-- AGORA-1055: a scope around a body that always exits ends in any context
    `Δ'` the exit's rule allows from the exit's context `Te` with the scope
    left: the body ends in `tailCtx Te Δ' x` (which the exit's rule allows
    from `Te`), the scope's end is allowed there (`EndOK`), and leaving the
    scope from it gives `Δ'`. (Asked: the binding is no fixed one, and the
    scope's end changes no live fixed entry.) -/
theorem tail_under {Te Δ' : Ctx} {x : Var} (hwf : CtxWF Te) (hend : EndOK Te x)
    (hxf : ∀ E, Te x = some E → ¬ E.fixed)
    (hfix : ∀ v E, Te v = some E → E.fixed → E.live = true → hits .replace false x E = false)
    (hp : PanicPrem (exitScope x Te) Δ') :
    PanicPrem Te (tailCtx Te Δ' x) ∧ EndOK (tailCtx Te Δ' x) x ∧ exitScope x (tailCtx Te Δ' x) = Δ' := by
  obtain ⟨hcw, hnw, hdom, hmt, hdk, hds, hfr, hsd⟩ := hp
  have hΔx : Δ' x = none := by
    have h1 := hdom x
    rw [exitScope_none] at h1
    cases h2 : Δ' x with
    | none => rfl
    | some _ => rw [h2] at h1; cases h1
  have hES : ∀ v, v ≠ x → exitScope x Te v = (Te v).map (killE .replace false x) := by
    intro v hv; simp [A2.exitScope, upd_ne _ _ hv, A2.kill]
  have hup : ∀ v, v ≠ x → tailCtx Te Δ' x v = Δ' v := fun v hv => by
    simp [tailCtx, upd_ne _ _ hv]
  have hupx : tailCtx Te Δ' x x = (Te x).map tailE := by simp [tailCtx]
  -- a name `Δ'` binds is not `x`
  have hne : ∀ r E, Δ' r = some E → r ≠ x := fun r E h e => by subst e; rw [hΔx] at h; cases h
  -- `Δ'`'s entry at `v ≠ x`, against `Te`'s
  have hat : ∀ v E, v ≠ x → Δ' v = some E → ∃ E0, Te v = some E0 ∧ E.mode = E0.mode ∧ E.ty = E0.ty ∧
      (E0.fixed → E = E0) := by
    intro v E hv hE
    obtain ⟨E1, h1, hm, ht, hf⟩ := hmt v E hE
    rw [hES v hv] at h1
    cases h0 : Te v with
    | none => rw [h0] at h1; cases h1
    | some E0 =>
      rw [h0] at h1
      simp only [Option.map_some, Option.some.injEq] at h1; subst h1
      refine ⟨E0, rfl, by rw [hm, killE_mode], by rw [ht, killE_ty], fun hfx => ?_⟩
      rw [hf (killE_fixed_iff.mpr hfx)]
      cases hl : E0.live with
      | false => exact killE_dead hl
      | true => unfold killE; rw [hfix v E0 h0 hfx hl]; rfl
  -- a root `Te` binds is bound in the scope's end context with the same mode
  have hroot : ∀ r Er, Te r = some Er → ∃ E1, tailCtx Te Δ' x r = some E1 ∧ E1.mode = Er.mode := by
    intro r Er hr
    by_cases hrx : r = x
    · subst hrx; exact ⟨tailE Er, by rw [hupx, hr]; rfl, rfl⟩
    · have h1 := hdom r
      rw [hES r hrx, hr] at h1
      cases h2 : Δ' r with
      | none => rw [h2] at h1; cases h1
      | some E1 =>
        obtain ⟨E0, h0, hm, _, _⟩ := hat r E1 hrx h2
        rw [hr] at h0; cases h0
        exact ⟨E1, by rw [hup r hrx, h2], hm⟩
  have hexit : exitScope x (tailCtx Te Δ' x) = Δ' := by
    funext v
    by_cases hvx : v = x
    · subst hvx; rw [exitScope_none, hΔx]
    · simp only [A2.exitScope, upd_ne _ _ hvx, A2.kill, hup v hvx]
      cases hE : Δ' v with
      | none => rfl
      | some E =>
        simp only [Option.map_some, Option.some.injEq]
        cases hl : E.live with
        | false => exact killE_dead hl
        | true => unfold killE; rw [hits_false_of_unbound hcw hΔx hE hl]; rfl
  -- `Te x`, at the scope's end
  have hx_cases : ∀ E, tailCtx Te Δ' x x = some E → ∃ E0, Te x = some E0 ∧ E = tailE E0 := by
    intro E h; rw [hupx] at h
    cases h0 : Te x with
    | none => rw [h0] at h; cases h
    | some E0 => rw [h0] at h; simp only [Option.map_some, Option.some.injEq] at h; exact ⟨E0, rfl, h.symm⟩
  refine ⟨⟨?wf, ?nw, ?dom, ?mt, ?dk, ?ds, ?fr, ?sd⟩, ⟨?np, ?dsafe, ?dbs⟩, hexit⟩
  case sd =>
    intro hs v E hv hl
    by_cases hvx : v = x
    · subst hvx; obtain ⟨E0, _, rfl⟩ := hx_cases E hv
      simp [tailE] at hl
    · rw [hup v hvx] at hv
      exact hsd (hs.exitScope x) v E hv hl
  case wf =>
    refine ⟨fun v E hv hl hn r hr => ?_, fun v E hv hd hos hn d hdd hnm => ?_, fun v E hv ha => ?_,
      fun v E hv hd => ?_⟩
    · by_cases hvx : v = x
      · subst hvx; obtain ⟨E0, _, rfl⟩ := hx_cases E hv; simp [tailE] at hl
      · rw [hup v hvx] at hv
        obtain ⟨Er, hEr, hro⟩ := hcw.live v E hv hl hn r hr
        exact ⟨Er, by rw [hup r (hne r Er hEr), hEr], hro⟩
    · by_cases hvx : v = x
      · subst hvx; obtain ⟨E0, h0, rfl⟩ := hx_cases E hv
        obtain ⟨Er, hEr, hro⟩ := hwf.dtor _ E0 h0 hd hos hn d hdd hnm
        obtain ⟨E1, h1, hm⟩ := hroot d.root Er hEr
        exact ⟨E1, h1, by rw [hm]; exact hro⟩
      · rw [hup v hvx] at hv
        obtain ⟨Er, hEr, hro⟩ := hcw.dtor v E hv hd hos hn d hdd hnm
        exact ⟨Er, by rw [hup _ (hne _ Er hEr), hEr], hro⟩
    · by_cases hvx : v = x
      · subst hvx; obtain ⟨E0, h0, rfl⟩ := hx_cases E hv; exact hwf.arm _ E0 h0 ha
      · rw [hup v hvx] at hv; exact hcw.arm v E hv ha
    · by_cases hvx : v = x
      · subst hvx; obtain ⟨E0, h0, rfl⟩ := hx_cases E hv; exact hwf.view _ E0 h0 hd
      · rw [hup v hvx] at hv; exact hcw.view v E hv hd
  case nw =>
    intro v E hv hl hn d hd b t hk
    by_cases hvx : v = x
    · subst hvx; obtain ⟨E0, _, rfl⟩ := hx_cases E hv; simp [tailE] at hl
    · rw [hup v hvx] at hv
      obtain ⟨Er, hEr, hrest⟩ := hnw v E hv hl hn d hd b t hk
      exact ⟨Er, by rw [hup _ (hne _ Er hEr), hEr], hrest⟩
  case dom =>
    intro v
    by_cases hvx : v = x
    · subst hvx; rw [hupx]; cases Te v <;> rfl
    · rw [hup v hvx, ← hdom v, hES v hvx]; cases Te v <;> rfl
  case mt =>
    intro v E hv
    by_cases hvx : v = x
    · subst hvx; obtain ⟨E0, h0, rfl⟩ := hx_cases E hv
      exact ⟨E0, h0, rfl, rfl, fun hf => absurd hf (hxf E0 h0)⟩
    · rw [hup v hvx] at hv; exact hat v E hvx hv
  case dk =>
    intro v E' hv hd hos hn _
    by_cases hvx : v = x
    · subst hvx; obtain ⟨E0, h0, rfl⟩ := hx_cases E' hv
      exact ⟨E0, h0, hd, hos, hn, fun d hdd _ => hdd⟩
    · rw [hup v hvx] at hv
      obtain ⟨E1, h1, hd1, hos1, hn1, hsub⟩ := hdk v E' hv hd hos hn (by simp)
      rw [hES v hvx] at h1
      cases h0 : Te v with
      | none => rw [h0] at h1; cases h1
      | some E0 =>
        rw [h0] at h1
        simp only [Option.map_some, Option.some.injEq] at h1; subst h1
        refine ⟨E0, rfl, by rw [← killE_dbind .replace false x]; exact hd1,
          by rw [← killE_mode .replace false x]; exact hos1, ?_, fun d hdd hnm => ?_⟩
        · rw [← killE_ty .replace false x, ← killE_mode .replace false x]; exact hn1
        · rw [← killE_vdeps .replace false x]; exact hsub d hdd hnm
  case ds =>
    intro v E hv hd hos _
    by_cases hvx : v = x
    · subst hvx; exact ⟨tailE E, by rw [hupx, hv]; rfl, hd, hos⟩
    · have h1 : exitScope x Te v = some (killE .replace false x E) := by rw [hES v hvx, hv]; rfl
      obtain ⟨E', h', hd', hos'⟩ := hds v _ h1 (by rw [killE_dbind]; exact hd)
        (by rw [killE_mode]; exact hos) (by simp)
      exact ⟨E', by rw [hup v hvx]; exact h', hd', hos'⟩
  case fr =>
    intro hf v E hv
    have hf' := hfr (FreshOK.exitScope hf x)
    by_cases hvx : v = x
    · subst hvx; obtain ⟨E0, _, rfl⟩ := hx_cases E hv
      intro hl; simp [tailE] at hl
    · rw [hup v hvx] at hv
      intro hl hn hm hfe
      obtain ⟨hne0, hall⟩ := hf' v E hv hl hn hm hfe
      refine ⟨hne0, fun d hd => ?_⟩
      obtain ⟨hk, Er, hEr, hfr'⟩ := hall d hd
      exact ⟨hk, Er, by rw [hup _ (hne _ Er hEr), hEr], hfr'⟩
  case np =>
    intro p E hp hrb d hd hb
    by_cases hpx : p = x
    · subst hpx; obtain ⟨E0, h0, rfl⟩ := hx_cases E hp
      exact hend.1 _ E0 h0 hrb d hd hb
    · rw [hup p hpx] at hp
      obtain ⟨E0, h0, hm, _, hf⟩ := hat p E hpx hp
      have hfx : E0.fixed := by rw [Entry.fixed_def, ← hm]; exact Or.inl hrb
      rw [hf hfx] at hd hrb
      exact hend.1 p E0 h0 hrb d hd hb
  case dsafe =>
    intro p E hp hd hos
    by_cases hpx : p = x
    · subst hpx; obtain ⟨E0, h0, rfl⟩ := hx_cases E hp
      exact hend.2.1 _ E0 h0 hd hos
    · rw [hup p hpx] at hp
      have hdb := hcw.arm p E hp hd
      cases hh : hitsMem .replace false x E with
      | false => rfl
      | true =>
        exfalso
        unfold hitsMem at hh
        simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, beq_iff_eq,
          List.any_eq_true, Bool.not_eq_true'] at hh
        obtain ⟨hg, d, hdd, ⟨hr, hnm⟩, _⟩ := hh
        exact dbind_root_ne hcw hΔx hp hdb hos hg hdd hnm hr
  case dbs =>
    intro p E hp hd hos hn d hdd hnm
    by_cases hpx : p = x
    · subst hpx; obtain ⟨E0, h0, rfl⟩ := hx_cases E hp
      exact hend.2.2 _ E0 h0 hd hos hn d hdd hnm
    · rw [hup p hpx] at hp
      exact dbind_root_ne hcw hΔx hp hd hos hn hdd hnm

end C

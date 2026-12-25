module

public import A2.Join
public import A2.HandOverAny

@[expose] public section

/-!
  A2 — a value handed over on some runs only (AGORA-1670).

  `? c { = x n }` while names read `x`: a condition with a hand-over in one arm
  and nothing in the other (`condOver`). After it each reader is live still, and
  reads the owner or the cell; the owner is live, with its old value or the new
  one (`condOver_typed`). Neither the values nor the readers may hold a closure
  by name.

  `= x ( f … x … )`, where the call may hand `x`'s own value back, is such a
  condition in nurlc: it asks which value it is, and only where it is another
  one is the old one handed over. The new value `n` is a binding of its own
  here; how the call's result, a borrow of `x` on some runs, becomes it is not
  typed.

  It rests on `Join.ite_join`: a condition whose two arms are typed is typed.
-/

namespace A2.Join

variable {P : Prog} {ξ : Exits} {Γ Δa Δb : Ctx} {F : List Var}

/-- **A condition whose arms are typed is typed**, to the join of what they
    leave. -/
theorem ite_join {c : Expr} {a b : Stmt} (hP : ProgOK P) (ha : a.src = true) (hb : b.src = true) (hc : ExprT Γ c)
    (ta : StmtT P ξ Γ F a Δa) (tb : StmtT P ξ Γ F b Δb) (hw : CtxWF Γ) (hn : NameWF Γ) (hA : Arms Δa Δb)
    (sa : NoSelf Δa) (sb : NoSelf Δb) : StmtT P ξ Γ F (.ite c a b) (joinCtx Δa Δb) := by
  obtain ⟨h1, h2⟩ := joinCtx_weaker hA (ta.wf hP hw) (tb.wf hP hw) (ta.names hP ha hn) (tb.names hP hb hn) sa sb
  exact .ite ha hb hc (.sub (.refl hw hn) ta (Or.inr h1)) (.sub (.refl hw hn) tb (Or.inr h2))

/-- Two arms of a context with no borrowed parameter, no binding of `letd`'s
    and no `inout` parameter of a narrower bound have what a join asks. -/
theorem arms_of (ra : CtxRel Γ Δa) (rb : CtxRel Γ Δb) (fa : FrameOK Γ Δa) (fb : FrameOK Γ Δb)
    (hd : ∀ v E, Γ v = some E → E.dbind = false) (hi : ∀ v E, Γ v = some E → ¬ E.fixed) : Arms Δa Δb where
  dom v := by
    have h1 := ra.dom v; have h2 := rb.dom v
    cases ha : Δa v <;> cases hb : Δb v <;> simp_all
  same v Ea Eb ha hb := by
    obtain ⟨E0, h0, m1, t1⟩ := ra.mode v Ea ha
    obtain ⟨E0', h0', m2, t2⟩ := rb.mode v Eb hb
    rw [h0] at h0'; cases h0'
    have da : Ea.dbind = false := by
      cases h : Ea.dbind with
      | false => rfl
      | true => obtain ⟨E1, h1, h2, _⟩ := fa.2.2 v Ea ha h; rw [hd v E1 h1] at h2; cases h2
    have db : Eb.dbind = false := by
      cases h : Eb.dbind with
      | false => rfl
      | true => obtain ⟨E1, h1, h2, _⟩ := fb.2.2 v Eb hb h; rw [hd v E1 h1] at h2; cases h2
    refine ⟨m2.trans m1.symm, t2.trans t1.symm, db.trans da.symm, fun hf => ?_, fun h => by rw [da] at h; cases h⟩
    exact absurd (by simpa only [Entry.fixed_def, m1, t1] using hf) (hi v E0 h0)

end A2.Join

namespace A2.HandOver

open A2.DynCell (NoRootb str)
open A2.Join

variable {P : Prog} {ξ : Exits} {Γ : Ctx} {F : List Var} {x c n : Var} {bs : List Var} {a τ : Ty} {Ex Ec En : Entry}

/-- `x`'s value goes to `bs` and `x` is given `n`'s, on the runs `e` says. -/
def condOver (e : Expr) (x c : Var) (bs : List Var) (n : Var) (a : Ty) : Stmt :=
  .ite e (handOverGive x c bs n a) .skip

theorem handOverGive_src (x c : Var) (bs : List Var) (n : Var) (a : Ty) : (handOverGive x c bs n a).src = true := by
  simp [handOverGive, hands, Stmt.src, readAll_src]

/-- What a function's context is here: no borrowed parameter, no destructor's
    binding, no `inout` parameter of a narrower bound, well formed. -/
structure PlainOK (Γ : Ctx) : Prop where
  rb : NoRootb Γ
  fx : ∀ v E, Γ v = some E → ¬ E.fixed
  wf : CtxWF Γ
  nm : NameWF Γ
  sd : NoSelfDep Γ

/-- **`? e { = x n }` with any number of names reading `x`**, where neither the
    values nor the readers hold a closure by name: typed, and each reader and
    `x` are live after it. -/
theorem condOver_typed {e : Expr} (hP : ProgOK P) (hΓ : PlainOK Γ) (he : ExprT Γ e)
    (h : HandOK Γ F x c bs a τ Ex Ec) (hn : NewOK Γ F n τ En) (hA : ApartOK x c bs n Ex En)
    (hx : ∀ d ∈ Ex.held ++ En.held, d.kind.isName = false)
    (hbs : ∀ b ∈ bs, ∀ Eb, Γ b = some Eb → Eb.live = true ∧ ∀ d ∈ Eb.vdeps, d.kind.isName = false) :
    ∃ Δ, StmtT P ξ Γ F (condOver e x c bs n a) Δ ∧ (∃ E, Δ x = some E ∧ E.live = true) ∧
      (∀ b ∈ bs, ∃ E, Δ b = some E ∧ E.live = true) ∧
      ∀ v E, Γ v = some E → v ≠ x ∧ v ≠ c ∧ v ∉ bs ∧ v ≠ n →
        x ∉ roots E.vdeps ∧ c ∉ roots E.vdeps ∧ (∀ b ∈ bs, b ∉ roots E.vdeps) ∧ n ∉ roots E.vdeps → Δ v = some E := by
  have ta := handOverGive_typed (P := P) (ξ := ξ) h hn hA
  have fa := give_frame h hn
  have hs := handOverGive_src x c bs n a
  have ra : CtxRel Γ (giveCtx Γ x c bs n a τ Ex En) :=
    ta.ctxRel hP hs (fun p E hp hm => absurd hm (hΓ.rb p E hp).1) hΓ.nm
  have hrbΔ : ∀ p E, giveCtx Γ x c bs n a τ Ex En p = some E → E.mode ≠ .rootb := fun p E hp hm =>
    (hΓ.rb p E (fa.1 p E hp hm)).1 hm
  have hA' := arms_of ra (CtxRel.refl Γ) fa (.refl Γ) (fun v E hv => (hΓ.rb v E hv).2.2) hΓ.fx
  have ht := ite_join (P := P) (ξ := ξ) (F := F) hP hs rfl he ta .skip hΓ.wf hΓ.nm hA'
    ((ta.noSelfDep hP hs hΓ.wf hΓ.sd).noSelf_of_noRootb hrbΔ)
    (hΓ.sd.noSelf_of_noRootb (fun p E hp => (hΓ.rb p E hp).1))
  have hxv : Ex.vdeps = Ex.held := by simp [Entry.vdeps, h.xm, Mode.ownSlot]
  refine ⟨_, ht, ?_, fun b hb => ?_, fun v E hv h1 h2 => joinCtx_same (give_other hv h1 h2) hv⟩
  · refine joinCtx_live give_owner h.hx rfl h.xl (fun d hd => hx d ?_)
    rw [ownE_vdeps, hxv] at hd
    rcases List.mem_append.mp hd with h | h <;> simp [h]
  · obtain ⟨Eb, hEb, _⟩ := h.hb b hb
    obtain ⟨hl, hv⟩ := hbs b hb Eb hEb
    refine joinCtx_live (give_reader h hA hb) hEb rfl hl (fun d hd => ?_)
    rcases List.mem_append.mp hd with hd | hd
    · simp only [readE, Entry.vdeps, Mode.ownSlot, Bool.false_eq_true, ite_false, List.mem_append,
        List.mem_cons] at hd
      rcases hd with (rfl | hd) | hd
      · rfl
      · exact hx d (by simp [projHeld_sub _ _ _ hd])
      · exact hx d (by simp [hd])
    · exact hv d hd

/-! ### It applies

    `other` 1, its cell 3, two readers 4 and 6, the new value 7 (`ctxW`), and
    what the condition reads: a number. -/

/-- `ctxW`, its readers reading `other`. -/
def ctxR2 : Ctx
  | 1 => some (ownE str [])
  | 3 => some Enone
  | 4 => some ⟨str, .bor, true, [⟨1, .inner⟩], [], false, false, false, false⟩
  | 6 => some ⟨str, .bor, true, [⟨1, .inner⟩], [], false, false, false, false⟩
  | 7 => some (ownE str [])
  | _ => none

theorem ctxR2_cases {v : Var} {E : Entry} (h : ctxR2 v = some E) :
    E.mode ≠ .rootb ∧ (¬ E.fixed) ∧ E.dtor = false ∧ E.dbind = false ∧ (v = 4 ∨ v = 6 ∨ E.vdeps = []) ∧
      ∀ d ∈ E.vdeps, d = ⟨1, .inner⟩ := by
  match v with
  | 0 | 2 | 5 | (n + 8) => cases h
  | 1 | 3 | 4 | 6 | 7 =>
    cases h
    simp [ownE, Enone, Entry.fixed_def, Entry.vdeps, Mode.ownSlot]

theorem ctxR2_noRootb : NoRootb ctxR2 := fun _ _ h =>
  have k := ctxR2_cases h; ⟨k.1, k.2.2.1, k.2.2.2.1⟩

theorem ctxR2_plain : PlainOK ctxR2 where
  rb := ctxR2_noRootb
  fx _ _ h := (ctxR2_cases h).2.1
  wf := {
    live := fun _ _ h _ _ r hr => by
      obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
      rw [(ctxR2_cases h).2.2.2.2.2 d hd]
      exact ⟨_, rfl, rfl⟩
    dtor := fun _ _ h hd => by rw [(ctxR2_cases h).2.2.2.1] at hd; cases hd
    arm := fun _ _ h hd => by rw [(ctxR2_cases h).2.2.1] at hd; cases hd
    view := fun _ _ h hd => by rw [(ctxR2_cases h).2.2.2.1] at hd; cases hd }
  nm := fun _ _ h _ _ d hd b t hk => by rw [(ctxR2_cases h).2.2.2.2.2 d hd] at hk; cases hk
  sd := fun v _ h _ _ d hd _ _ he => by
    have k := ctxR2_cases h
    rw [k.2.2.2.2.2 d hd] at he
    rcases k.2.2.2.2.1 with rfl | rfl | h0
    · cases he
    · cases he
    · rw [h0] at hd; cases hd

theorem ctxR2_ok : HandOK ctxR2 [] 1 3 [4, 6] .int str (ownE str []) Enone where
  hx := rfl
  xl := rfl
  xm := rfl
  xt := rfl
  xh := fun _ _ => by simp [ownE, roots]
  xb := rfl
  to := rfl
  hc := rfl
  cm := rfl
  ct := rfl
  cb := rfl
  aok := rfl
  asf := rfl
  hb := by
    intro b hb
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hb
    rcases hb with rfl | rfl <;> exact ⟨_, rfl, rfl, rfl, rfl⟩
  ne := by decide
  nF := by simp
  ok := fun v _ => ctxR2_noRootb.endOK v
  rb := fun p E hp hm => absurd hm (ctxR2_noRootb p E hp).1

/-- Two names read `other`, which is given another value on some runs only:
    both read on, whichever run it was. -/
theorem cond_read_on (hP : ProgOK P) (k : Nat) : ∃ Δ, StmtT P ξ ctxR2 [] (condOver (.lit k) 1 3 [4, 6] 7 .int) Δ ∧
    (∃ E, Δ 1 = some E ∧ E.live = true) ∧ ∀ b ∈ [4, 6], ∃ E, Δ b = some E ∧ E.live = true := by
  have hn : NewOK ctxR2 [] 7 str (ownE str []) :=
    ⟨rfl, rfl, rfl, rfl, by simp [ownE, roots], rfl, by simp, ctxR2_noRootb.endOK 7,
      fun p E hp hm => absurd hm (ctxR2_noRootb p E hp).1⟩
  obtain ⟨Δ, h1, h2, h3, _⟩ := condOver_typed (P := P) (ξ := ξ) (F := []) (e := .lit k) hP ctxR2_plain .lit ctxR2_ok hn
    ⟨by decide, by simp [ownE, roots], fun _ _ => by simp [ownE, roots]⟩ (by simp [ownE])
    (fun b hb Eb hE => ⟨by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hb
      rcases hb with rfl | rfl <;> cases hE <;> rfl,
      fun d hd => by rw [(ctxR2_cases hE).2.2.2.2.2 d hd]; rfl⟩)
  exact ⟨Δ, h1, h2, h3⟩

end A2.HandOver

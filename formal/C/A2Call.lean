module

public import C.A2Pack
import A2.Ctx

@[expose] public section

/-!
# C9: A2's calls, decided (AGORA-970)

`callB2` decides A2's `CallT` for a call with a known callee. Every
argument is live and of its parameter's type. One that moves or may
change is reached by no other argument in memory, a `sink` by nothing at
all, and an `inout` one only by names of its own bound; a replaced one is
not pinned. The closures among the arguments change only what `NamesFree`
allows. No armed destructor views what the call ends (`CallDtorSafe`). The
call's last premise is conditional on the callee changing elements through
a borrow (`ThruFn`, a reachability over the call graph). The checker asks
its conclusion unconditionally (the arguments hold views only of regions),
which is sound. The theorem is `callB2_sound`, and `callPost2_supported`
keeps the context in the domain.
-/

namespace C

open A2

def paramOKB2 : PMode → Ty → Entry → Bool
  | .inp, t, E => decide (E.ty = t)
  | .sink, t, E => decide (E.ty = t) && decide (E.mode = .own) && t.owning
  | .inout b, t, E => decide (E.ty = t) && canDoB2 E.mode b && t.owning

theorem paramOKB2_sound {m : PMode} {t : Ty} {E : Entry} (h : paramOKB2 m t E = true) : paramOK m t E := by
  cases m with
  | inp => simpa [paramOKB2, paramOK] using h
  | sink =>
    simp only [paramOKB2, Bool.and_eq_true, decide_eq_true_eq] at h
    exact ⟨h.1.1, h.1.2, h.2⟩
  | inout b =>
    simp only [paramOKB2, Bool.and_eq_true, decide_eq_true_eq] at h
    exact ⟨h.1.1, canDoB2_sound h.1.2, h.2⟩

/-- An `inout` argument `a` is reached in `ds` only by names of its own bound. -/
def inoutOK (m : PMode) (ds : List Dep) (a : Var) : Bool :=
  match m with
  | .inout b => ds.all fun d => d.root != a || (decide (d.kind.bound = b) && decide (b ≠ .none))
  | _ => true

theorem inoutOK_sound {m : PMode} {ds : List Dep} {a : Var} (h : inoutOK m ds a = true) :
    ∀ b, m = .inout b → ∀ d ∈ ds, d.root = a → d.kind.bound = b ∧ b ≠ .none := by
  intro b hb d hd hr
  subst hb
  have := List.all_eq_true.mp h d hd
  simp only [Bool.or_eq_true, bne_iff_ne, ne_eq, Bool.and_eq_true, decide_eq_true_eq] at this
  rcases this with h0 | h0
  · exact absurd hr h0
  · exact h0

/-- The checks on argument `i`. -/
def argOK2 (D : List Var) (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (i : Nat) : Bool :=
  match fn.params[i]?, Γ (args.getD i 0) with
  | some (m, t), some Ea =>
    Ea.live && paramOKB2 m t Ea &&
      (!m.moves || (decide (args.getD i 0 ∉ F) && decide (args.getD i 0 ∉ roots (memDeps Ea.vdeps)) &&
        decide (m = .sink → args.getD i 0 ∉ roots Ea.vdeps) && inoutOK m Ea.vdeps (args.getD i 0) &&
        (List.range fn.params.length).all fun j => j == i ||
          (decide (args.getD j 0 ≠ args.getD i 0) &&
           decide (args.getD i 0 ∉ roots (memDeps (argE Γ (args.getD j 0)).vdeps)) &&
           decide (m = .sink → args.getD i 0 ∉ roots (argE Γ (args.getD j 0)).vdeps) &&
           inoutOK m (argE Γ (args.getD j 0)).vdeps (args.getD i 0)))) &&
      (!(decide (m = .sink ∨ m = .inout .replace)) || noPinB D Γ (args.getD i 0))
  | _, _ => false

/-- `HeldAnch`, decided. -/
def heldAnchB (E : Entry) (d : Dep) : Bool :=
  decide (d ∉ E.path) && decide (d ∈ E.held) && (match E.ty with | .vec _ => true | _ => false) &&
    decide (d.kind = .view ∨ d.kind = .self)

theorem heldAnchB_of {E : Entry} {d : Dep} (h : HeldAnch E d) : heldAnchB E d = true := by
  obtain ⟨h1, h2, ⟨t, ht⟩, h4⟩ := h
  simp [heldAnchB, h1, h2, ht, h4]

/-- `NamesFree`, decided (its AGORA-937 B3 clause over the domain). -/
def namesFreeB (D : List Var) (Γ : Ctx) (F : List Var) (ps : List (PMode × Ty)) (args : List Var) : Bool :=
  (mutNames Γ args).all fun d =>
    canDoB2 (argE Γ d.root).mode d.kind.bound &&
    (match (argE Γ d.root).ty with | .vec s => !s.holdsView | _ => false) &&
    decide (d.root ∉ F) &&
    (decide (d.root ∉ args) || (List.range args.length).any fun i =>
      decide (args[i]? = some d.root) &&
        (match ps[i]? with | some (m, _) => decide (m = .inout d.kind.bound) | none => false)) &&
    (args.all fun a => !(decide ((argE Γ a).ty ≠ .int ∨ (argE Γ a).mode = .rootb)) ||
      (argE Γ a).vdeps.all fun d' => d'.root != d.root || decide (d'.kind.bound = d.kind.bound)) &&
    (D.all fun p => match Γ p with
      | some Ep => !(decide (Ep.mode = .rootb)) || Ep.vdeps.all fun d' =>
          d'.root != d.root || !heldAnchB Ep d' || !(d.kind.bound.kills false d'.kind)
      | none => true) &&
    -- (AGORA-1095: a name that may replace its binding pins no borrowed parameter)
    (!(decide (d.kind.bound = .replace)) || noPinB D Γ d.root)

theorem namesFreeB_sound {D : List Var} {Γ : Ctx} {F : List Var} {ps : List (PMode × Ty)} {args : List Var}
    (hs : Supported2 Γ D) (h : namesFreeB D Γ F ps args = true) : NamesFree Γ F ps args := by
  intro d hd
  have := List.all_eq_true.mp h d hd
  simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.or_eq_true, List.any_eq_true] at this
  obtain ⟨⟨⟨⟨⟨⟨hc, hv⟩, hF⟩, hin⟩, hall⟩, hanch⟩, hpinB⟩ := this
  refine ⟨canDoB2_sound hc, ?_, hF, ?_, fun a ha hk d' hd' hr => ?_, fun p Ep hEp hm d' hd' hr hh => ?_,
    fun hbr => ?_⟩
  rotate_right
  · rcases hpinB with h0 | h0
    · exact absurd hbr (by simpa using h0)
    · exact noPinB_sound hs h0
  · revert hv
    cases hty : (argE Γ d.root).ty with
    | vec s => intro hv; exact ⟨s, rfl, by simpa using hv⟩
    | _ => intro hv; simp at hv
  · rcases hin with h0 | ⟨i, _, hi, hm⟩
    · exact Or.inl h0
    · refine Or.inr ⟨i, ?_⟩
      revert hm
      cases hp : ps[i]? with
      | none => intro hm; simp at hm
      | some p =>
        obtain ⟨m, t⟩ := p
        intro hm
        simp only [decide_eq_true_eq] at hm
        exact ⟨t, hi, by rw [hm]⟩
  · have := List.all_eq_true.mp hall a ha
    simp only [Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
    rcases this with h0 | h0
    · exact absurd hk h0
    · have := List.all_eq_true.mp h0 d' hd'
      simp only [Bool.or_eq_true, bne_iff_ne, ne_eq, decide_eq_true_eq] at this
      rcases this with h1 | h1
      · exact absurd hr h1
      · exact h1
  · have := List.all_eq_true.mp hanch p (mem_of_some2 hs hEp)
    rw [hEp] at this
    simp only [Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
    rcases this with h0 | h0
    · exact absurd hm h0
    · have := List.all_eq_true.mp h0 d' hd'
      simp only [Bool.or_eq_true, bne_iff_ne, ne_eq, Bool.not_eq_true'] at this
      rcases this with (h1 | h1) | h1
      · exact absurd hr h1
      · rw [heldAnchB_of hh] at h1; cases h1
      · exact h1

/-- `CallDtorSafe`, decided over the domain. -/
def callDtorSafeB (D : List Var) (Γ : Ctx) (ps : List (PMode × Ty)) (args : List Var) : Bool :=
  ((List.range ps.length).all fun i => match ps[i]? with
    | some (.sink, _) => dtorSafeB D Γ .replace false (args.getD i 0)
    | some (.inout b, t) => dtorSafeB D Γ b t.elem.holdsView (args.getD i 0) &&
        (match Γ (args.getD i 0) with | some Ea => !Ea.dbind | none => true)
    | _ => true) &&
  (mutNames Γ args).all fun d => dtorSafeB D Γ d.kind.bound false d.root

theorem callDtorSafeB_sound {D : List Var} {Γ : Ctx} {ps : List (PMode × Ty)} {args : List Var}
    (hs : Supported2 Γ D) (h : callDtorSafeB D Γ ps args = true) : CallDtorSafe Γ ps args := by
  simp only [callDtorSafeB, Bool.and_eq_true] at h
  obtain ⟨h1, h2⟩ := h
  have key : ∀ i (hi : i < ps.length), _ := fun i (hi : i < ps.length) => by
    have := List.all_eq_true.mp h1 i (List.mem_range.mpr hi)
    rw [List.getElem?_eq_getElem hi] at this
    exact this
  refine ⟨fun i hi => ⟨fun hm => ?_, fun b hm => ?_⟩, fun d hd => dtorSafeB_sound hs (List.all_eq_true.mp h2 d hd),
    fun i hi b hm Ea hEa => ?_⟩
  · have := key i hi
    have hp : ps[i] = (.sink, ps[i].2) := by rw [← hm]
    rw [hp] at this; exact dtorSafeB_sound hs this
  · have := key i hi
    have hp : ps[i] = (.inout b, ps[i].2) := by rw [← hm]
    rw [hp] at this
    simp only [Bool.and_eq_true] at this
    exact dtorSafeB_sound hs this.1
  · have := key i hi
    have hp : ps[i] = (.inout b, ps[i].2) := by rw [← hm]
    rw [hp] at this
    simp only [Bool.and_eq_true, hEa, Bool.not_eq_true'] at this
    exact this.2

/-- The region premise, asked unconditionally. -/
def regionsB (Γ : Ctx) (args : List Var) : Bool :=
  (callR Γ args).all fun r => match Γ r with
    | some E => decide (E.mode = .region)
    | none => false

theorem regionsB_sound {Γ : Ctx} {args : List Var} (h : regionsB Γ args = true) :
    ∀ r ∈ callR Γ args, ∃ E, Γ r = some E ∧ E.mode = .region := by
  intro r hr
  have := List.all_eq_true.mp h r hr
  revert this
  cases hE : Γ r with
  | none => intro h; cases h
  | some E => intro h; exact ⟨E, rfl, of_decide_eq_true h⟩


/-! ### Route U, decided (AGORA-1316)

`CallThruOK` (A2/Typing.lean, AGORA-937 route U): a call into code that
changes elements through a borrow, passing views of real memory that the
callee changes only inside its elements. Each conjunct is a finite check
over the call's arguments, the callee's parameters and the context's domain
`D` (`Supported2`); `callThruOKB_sound` proves the decision sound. -/

/-- The argument for parameter `i` holds no views of memory unless the
    parameter's type does (CallThruOK's third conjunct). -/
def ctoNoViewB (Γ : Ctx) (fn : Fn) (args : List Var) (i : Nat) : Bool :=
  match fn.params[i]? with
  | some p => p.2.holdsView || decide ((argE Γ (args.getD i 0)).ty = .int) ||
      decide (memDeps (argE Γ (args.getD i 0)).held = [])
  | none => true

/-- A view-holding parameter's argument reaches memory at a view or its
    handle only, at roots no other view-holding argument reaches (the
    fourth). -/
def ctoViewB (Γ : Ctx) (fn : Fn) (args : List Var) (i : Nat) : Bool :=
  match fn.params[i]? with
  | some p => !p.2.holdsView || decide ((argE Γ (args.getD i 0)).ty = .int) ||
      (memDeps (argE Γ (args.getD i 0)).held).all fun e =>
        decide (e.kind = .view ∨ e.kind = .self) &&
        (List.range fn.params.length).all fun j => decide (j = i) ||
          match fn.params[j]? with
          | some q => !q.2.holdsView || decide ((argE Γ (args.getD j 0)).ty = .int) ||
              (memDeps (argE Γ (args.getD j 0)).held).all fun e' => decide (e'.root ≠ e.root)
          | none => true
  | none => true

/-- An `inout` parameter holds no view (the fifth). -/
def ctoInoutB (fn : Fn) : Bool :=
  fn.params.all fun p => match p.1 with
    | .inout _ => !p.2.holdsView
    | _ => true

/-- What a root `w` the call reaches asks (the last conjunct). -/
def ctoRootB (D : List Var) (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (w : Var) : Bool :=
  !args.contains w &&
  args.all (fun a => (argE Γ a).vdeps.all fun d => decide (d.root = w → d.kind = .view ∨ d.kind = .self)) &&
  args.all (fun a => (argE Γ a).path.all fun d => decide (d.root ≠ w)) &&
  (List.range fn.params.length).all (fun i => match fn.params[i]? with
    | some (.inp, t) => !(roots (memDeps (argE Γ (args.getD i 0)).held)).contains w ||
        (match t with | .vec _ => true | _ => false)
    | _ => true) &&
  D.all (fun y => match Γ y with
    | some E => !E.live || !hits .dropIn false w E
    | none => true) &&
  D.all (fun y => match Γ y with
    | some E => !E.dtor || !E.mode.ownSlot || !hitsMem .dropIn false w E
    | none => true) &&
  !F.contains w &&
  (match callPost Γ fn args w with
    | some Er => Er.live && decide (Er.mode = .own) &&
        (match Er.ty with | .vec t => !t.holdsView | _ => false) && ownFreeB w Er
    | none => false)

/-- `CallThruOK`, decided. -/
def callThruOKB (P : Prog) (D : List Var) (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) : Bool :=
  fn.body.calls.all (noThruB P) &&
  args.all (fun a => match (argE Γ a).ty.undtor with | .fn _ _ => false | _ => true) &&
  (List.range fn.params.length).all (ctoNoViewB Γ fn args) &&
  (List.range fn.params.length).all (ctoViewB Γ fn args) &&
  ctoInoutB fn &&
  (callR Γ args).all (ctoRootB D Γ F fn args) &&
  decide (fn.thruOn = [])

theorem callThruOKB_sound {P : Prog} {D : List Var} {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var}
    (hs : Supported2 Γ D) (h : callThruOKB P D Γ F fn args = true) : CallThruOK P Γ F fn args := by
  unfold callThruOKB at h
  simp only [Bool.and_eq_true, List.all_eq_true] at h
  obtain ⟨⟨⟨⟨⟨⟨hc, hf⟩, hnv⟩, hv⟩, hio⟩, hr⟩, hton⟩ := h
  refine ⟨fun g hg => noThruB_sound (hc g hg), fun a ha ms q he => ?_, fun i hi hhv => ?_,
    fun i hi hhv hint e he => ?_, fun i b t hp => ?_, fun w hw => ?_, by simpa using hton⟩
  · have := hf a ha; rw [he] at this; cases this
  · have := hnv i (List.mem_range.mpr hi)
    unfold ctoNoViewB at this; rw [List.getElem?_eq_getElem hi] at this
    simp only [hhv, Bool.false_or, Bool.or_eq_true, decide_eq_true_eq] at this
    exact this
  · have := hv i (List.mem_range.mpr hi)
    unfold ctoViewB at this; rw [List.getElem?_eq_getElem hi] at this
    simp only [hhv, Bool.not_true, Bool.false_or, Bool.or_eq_true, decide_eq_true_eq, hint,
      List.all_eq_true, Bool.and_eq_true, false_or] at this
    obtain ⟨hk, hj⟩ := this e he
    refine ⟨hk, fun j hj' hne hjv hjint e' he' => ?_⟩
    have := hj j (List.mem_range.mpr hj')
    rw [List.getElem?_eq_getElem hj'] at this
    simp only [Bool.or_eq_true, decide_eq_true_eq, hne, hjv, Bool.not_true, Bool.false_or, hjint,
      List.all_eq_true, false_or] at this
    exact this e' he'
  · unfold ctoInoutB at hio
    have hm : (PMode.inout b, t) ∈ fn.params := List.mem_of_getElem? hp
    have := List.all_eq_true.mp hio _ hm
    simpa using this
  · have h1 := hr w hw
    unfold ctoRootB at h1
    simp only [Bool.and_eq_true] at h1
    obtain ⟨⟨⟨⟨⟨⟨⟨hwa, hvd⟩, hpa⟩, hinp⟩, hlv⟩, hdt⟩, hwF⟩, hpost⟩ := h1
    simp only [List.all_eq_true, decide_eq_true_eq] at hvd hpa hinp hlv hdt
    refine ⟨by simpa using hwa, fun a ha d hd hdr => hvd a ha d hd hdr, fun a ha d hd => hpa a ha d hd,
      fun i hi hp hwr => ?_, fun y E hy hl => ?_, fun y E hy hd hos => ?_, by simpa using hwF, ?_⟩
    · have := hinp i (List.mem_range.mpr hi)
      rw [List.getElem?_eq_getElem hi] at this
      revert this hp
      obtain ⟨m, t⟩ := fn.params[i]
      intro hp this
      simp only at hp; subst hp
      simp only [Bool.or_eq_true] at this
      rcases this with h0 | h0
      · exact absurd (List.elem_iff.mpr hwr) (by simpa using h0)
      · cases t <;> simp_all
    · have := hlv y (mem_of_some2 hs hy); rw [hy] at this
      simpa [hl] using this
    · have := hdt y (mem_of_some2 hs hy); rw [hy] at this
      simpa [hd, hos] using this
    · revert hpost
      cases hc : callPost Γ fn args w with
      | none => intro h; cases h
      | some Er =>
        intro h
        simp only [Bool.and_eq_true, decide_eq_true_eq] at h
        obtain ⟨⟨⟨hl, hm⟩, ht⟩, ho⟩ := h
        revert ht
        cases hty : Er.ty with
        | vec t =>
          intro ht
          refine ⟨Er, t, rfl, hl, hm, hty, by simpa using ht, ?_⟩
          intro d hd hk; have := List.all_eq_true.mp ho d hd; simp only [decide_eq_true_eq] at this; exact this hk
        | _ => intro ht; cases ht

/-! ### AGORA-1316 (stage 5): a call into a function with `thru` parameters -/

/-- What a `thru` argument's root asks of its entry (`ThruLive`,
    `ThruRootDo`), decided. -/
def thruRootB (Ea : Entry) : Bool :=
  (Ea.live || decide (Ea.mode = .region)) &&
  ((canDoB2 Ea.mode .drop && Ea.held.isEmpty && !Ea.ty.holdsView && decide (Ea.ty ≠ .int)) ||
    (decide (Ea.mode = .region) && Ea.ty.owning))

theorem thruRootB_sound {Ea : Entry} (h : thruRootB Ea = true) : ThruLive Ea ∧ ThruRootDo Ea := by
  unfold thruRootB at h
  simp only [Bool.and_eq_true, Bool.or_eq_true, decide_eq_true_eq, List.isEmpty_iff, Bool.not_eq_true'] at h
  obtain ⟨hl, hd⟩ := h
  refine ⟨hl, ?_⟩
  rcases hd with ⟨⟨⟨hc, hh⟩, hv⟩, hi⟩ | h2
  · exact Or.inl ⟨canDoB2_sound hc, hh, hv, hi⟩
  · exact Or.inr h2

/-- `ThruArgsOK`'s clauses at one `thru` parameter `p`, decided over the
    context's domain `D`. -/
def thruArgB (D : List Var) (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) (p : Nat) : Bool :=
  let a := args.getD p 0
  let r := argRootOf Γ a
  let k := argKindOf Γ a
  let e := thruEff Γ r .drop
  match Γ r with
  | none => false
  | some Ea =>
    thruRootB Ea && !F.contains r && !Ea.dbind &&
    D.all (fun y => match Γ y with
      | some E => !E.dtor || !E.mode.ownSlot || !hitsMem e false r E
      | none => true) &&
    D.all (fun y => match Γ y with
      | some E => !E.live || (decide (y = a) && decide (argPart Γ a)) || !hits e false r E
      | none => true) &&
    (List.range args.length).all (fun j => decide (j = p) ||
      (match Γ (args.getD j 0) with
        | some Eb => !(roots Eb.vdeps).contains r
        | none => true) &&
      decide (args.getD j 0 ≠ r) && decide (args.getD j 0 ≠ a)) &&
    (List.range fn.params.length).all (fun i => match fn.params[i]? with
      | some (.sink, _) => !hits .replace false (args.getD i 0) Ea
      | some (.inout b, t) => !hits b t.elem.holdsView (args.getD i 0) Ea
      | _ => true) &&
    (mutNames Γ args).all (fun d => !hits d.kind.bound false d.root Ea) &&
    !(roots (argE Γ a).held).contains r &&
    (argE Γ a).path.all (fun d => decide (d.root = r → d.kind.isName = false)) &&
    ((decide (r = a) && decide (k = .self)) ||
      (match Γ a with
        | some Eb => Eb.live && decide (k = .self → Eb.ty = Ea.ty) && (memDeps Eb.held).isEmpty &&
            decide (Eb.ty ≠ .int) && decide (k.viaPay ≠ true)
        | none => false)) &&
    decide (k ≠ .self → p ∈ fn.thruPart) &&
    (!decide (Ea.mode = .region) || D.all (fun q => match Γ q with
      | some E => !decide (E.mode = .rootb) || E.vdeps.all (fun d => decide (d.root ≠ r))
      | none => true))

theorem thruArgB_sound {D : List Var} {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} {p : Nat}
    (hs : Supported2 Γ D) (h : thruArgB D Γ F fn args p = true) :
    ∃ Ea, Γ (argRootOf Γ (args.getD p 0)) = some Ea ∧ ThruLive Ea ∧ ThruRootDo Ea ∧
    argRootOf Γ (args.getD p 0) ∉ F ∧ Ea.dbind = false ∧
    DtorSafe Γ (thruEff Γ (argRootOf Γ (args.getD p 0)) .drop) false (argRootOf Γ (args.getD p 0)) ∧
    (∀ v E, Γ v = some E → E.live = true → (v ≠ args.getD p 0 ∨ ¬ argPart Γ (args.getD p 0)) →
      hits (thruEff Γ (argRootOf Γ (args.getD p 0)) .drop) false (argRootOf Γ (args.getD p 0)) E = false) ∧
    (∀ j < args.length, j ≠ p → ∀ Eb, Γ (args.getD j 0) = some Eb →
      argRootOf Γ (args.getD p 0) ∉ roots Eb.vdeps) ∧
    (∀ j < args.length, j ≠ p → args.getD j 0 ≠ argRootOf Γ (args.getD p 0) ∧
      args.getD j 0 ≠ args.getD p 0) ∧
    (∀ i (hi : i < fn.params.length),
      (fn.params[i].1 = .sink → hits .replace false (args.getD i 0) Ea = false) ∧
      ∀ b, fn.params[i].1 = .inout b → hits b fn.params[i].2.elem.holdsView (args.getD i 0) Ea = false) ∧
    (∀ d ∈ mutNames Γ args, hits d.kind.bound false d.root Ea = false) ∧
    argRootOf Γ (args.getD p 0) ∉ roots (argE Γ (args.getD p 0)).held ∧
    (∀ d ∈ (argE Γ (args.getD p 0)).path, d.root = argRootOf Γ (args.getD p 0) → d.kind.isName = false) ∧
    ((argRootOf Γ (args.getD p 0) = args.getD p 0 ∧ argKindOf Γ (args.getD p 0) = .self) ∨
      ∃ Eb, Γ (args.getD p 0) = some Eb ∧ Eb.live = true ∧
        (argKindOf Γ (args.getD p 0) = .self → Eb.ty = Ea.ty) ∧ memDeps Eb.held = [] ∧
        Eb.ty ≠ .int ∧ (argKindOf Γ (args.getD p 0)).viaPay ≠ true) ∧
    (argKindOf Γ (args.getD p 0) ≠ .self → p ∈ fn.thruPart) ∧
    (Ea.mode = .region → NoRootbOn Γ (argRootOf Γ (args.getD p 0))) := by
  unfold thruArgB at h
  simp only at h
  split at h
  · cases h
  rename_i Ea hEa
  simp only [Bool.and_eq_true, Bool.not_eq_true', List.all_eq_true, decide_eq_true_eq, Bool.or_eq_true,
    List.contains_eq_mem, decide_eq_false_iff_not] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨hrt, hF⟩, hdb⟩, hds⟩, hno⟩, h8⟩, h10⟩, hmut⟩, hheld⟩, hpath⟩, hshape⟩, hpart⟩, hnrb⟩ := h
  refine ⟨Ea, hEa, (thruRootB_sound hrt).1, (thruRootB_sound hrt).2, hF, hdb, fun v E hv hd hos => ?_,
    fun v E hv hl hex => ?_, fun j hj hjp Eb hEb => ?_, fun j hj hjp => ?_, fun i hi => ?_, hmut, hheld, hpath,
    ?_, hpart, fun hm => ?_⟩
  · have := hds v (mem_of_some2 hs hv); rw [hv] at this
    simpa [hd, hos] using this
  · have := hno v (mem_of_some2 hs hv); rw [hv] at this
    simp only [hl, Bool.not_true, Bool.false_or, Bool.or_eq_true, Bool.and_eq_true, decide_eq_true_eq,
      Bool.not_eq_true'] at this
    rcases this with ⟨h1, h2⟩ | h3
    · rcases hex with hex | hex
      · exact absurd h1 hex
      · exact absurd h2 hex
    · exact h3
  · rcases h8 j (List.mem_range.mpr hj) with h | ⟨⟨hm, _⟩, _⟩
    · exact absurd h hjp
    · rw [hEb] at hm; simpa using hm
  · rcases h8 j (List.mem_range.mpr hj) with h | ⟨⟨_, h1⟩, h2⟩
    · exact absurd h hjp
    · exact ⟨h1, h2⟩
  · have := h10 i (List.mem_range.mpr hi)
    rw [List.getElem?_eq_getElem hi] at this
    generalize fn.params[i] = q at this ⊢
    obtain ⟨pm, t⟩ := q
    cases pm with
    | inp => exact ⟨fun h => (by cases h), fun _ h => (by cases h)⟩
    | sink => exact ⟨fun _ => (by simpa using this), fun _ h => (by cases h)⟩
    | inout b => exact ⟨fun h => (by cases h), fun b' h => (by cases h; simpa using this)⟩
  · refine hshape.imp id fun h => ?_
    split at h
    · rename_i Eb hEb
      simp only [Bool.and_eq_true, decide_eq_true_eq, List.isEmpty_iff] at h
      obtain ⟨⟨⟨⟨hl, ht⟩, hm⟩, hi⟩, hv⟩ := h
      exact ⟨Eb, hEb, hl, ht, hm, hi, hv⟩
    · cases h
  · intro q E hq hrb d hd
    have := (hnrb.resolve_left (fun h => h hm)) q (mem_of_some2 hs hq)
    rw [hq] at this
    simp only [hrb, decide_true, Bool.not_true, Bool.false_or, List.all_eq_true, decide_eq_true_eq] at this
    exact this d hd

/-- `ThruArgsOK`, decided. -/
def thruArgsB (D : List Var) (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) : Bool :=
  fn.thruOn.all (thruArgB D Γ F fn args)

theorem thruArgsB_sound {D : List Var} {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var}
    (hs : Supported2 Γ D) (h : thruArgsB D Γ F fn args = true) : ThruArgsOK Γ F fn args :=
  fun p hp => thruArgB_sound hs (List.all_eq_true.mp h p hp)

/-- `thruOK`, decided. -/
def thruOKFnB (fn : Fn) : Bool :=
  fn.thru.all (fun p => match fn.params[p]? with
    | some (.inp, t) => t.owning && !t.holdsView && !t.hasFn
    | _ => false) &&
  fn.outHolds.all (fun o => !fn.thru.contains o.2.1) &&
  (fn.lends ++ fn.rholds).all (fun jk => !fn.thru.contains jk.1)

theorem thruOKFnB_sound {fn : Fn} (h : thruOKFnB fn = true) : thruOK fn := by
  unfold thruOKFnB at h
  simp only [Bool.and_eq_true, List.all_eq_true, Bool.not_eq_true', List.contains_eq_mem,
    decide_eq_false_iff_not] at h
  obtain ⟨⟨h1, h2⟩, h3⟩ := h
  refine ⟨fun p hp => ?_, h2, h3⟩
  have := h1 p hp
  split at this
  · rename_i t ht
    simp only [Bool.and_eq_true, Bool.not_eq_true'] at this
    exact ⟨t, ht, this.1.1, this.1.2, this.2⟩
  · cases this

/-- `ThruCallOK`, decided: the callee's `thru` list well formed, its body
    calling through-changing code only in `thru` functions (all of whose
    `thru` parameters are part ones, when the callee has one), keeping no view,
    changing something through a borrow (`thruSet`), the call handing views
    only to parameters with a region (`argMemF`); and each argument at a `thru` parameter as `ThruArgsOK` asks. -/
def thruCallB (P : Prog) (D : List Var) (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) : Bool :=
  (fn.thruOn.isEmpty ||
    (thruOKFnB fn &&
      fn.body.calls.all (fun g => noThruB P g || match fnOf P g with
        | some fg => !fg.thruOn.isEmpty && (fn.thruPart.isEmpty || decide (fg.thruPart = fg.thruOn))
        | none => false) &&
      fn.keeps.isEmpty && fn.thruPart.all (· ∈ fn.thruOn) &&
      (fn.body.hasThru || fn.body.calls.any (bitB (thruSet P))) && (argMemF Γ fn.params args).isEmpty)) &&
  thruArgsB D Γ F fn args

theorem thruCallB_sound {P : Prog} {D : List Var} {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var}
    (hs : Supported2 Γ D) (h : thruCallB P D Γ F fn args = true) : ThruCallOK P Γ F fn args := by
  unfold thruCallB at h
  simp only [Bool.and_eq_true, Bool.or_eq_true, List.isEmpty_iff] at h
  obtain ⟨h1, h2⟩ := h
  refine ⟨fun hne => ?_, thruArgsB_sound hs h2⟩
  rcases h1 with h1 | h1
  · exact absurd h1 hne
  obtain ⟨⟨⟨⟨⟨hok, hcalls⟩, hk⟩, hsub⟩, hth⟩, hR⟩ := h1
  refine ⟨thruOKFnB_sound hok, fun g hg hgt => ?_, by simpa using hk, fun p hp => ?_, ?_, hR⟩
  · have := List.all_eq_true.mp hcalls g hg
    simp only [Bool.or_eq_true] at this
    rcases this with h | h
    · exact absurd hgt (noThruB_sound h)
    · split at h
      · rename_i fg hfg
        simp only [Bool.and_eq_true, Bool.not_eq_true', List.isEmpty_iff, Bool.or_eq_true,
          decide_eq_true_eq] at h
        refine ⟨fg, fnOf_eq P g ▸ hfg, fun he => by rw [he] at h; exact absurd h.1 (by simp), fun hp => ?_⟩
        rcases h.2 with h' | h'
        · exact absurd h' hp
        · exact h'
      · cases h
  · simpa using List.all_eq_true.mp hsub p hp
  · simp only [Bool.or_eq_true, List.any_eq_true, decide_eq_true_eq] at hth
    rcases hth with h | ⟨g, hg, hgS⟩
    · exact Or.inl h
    · exact Or.inr ⟨g, hg, thruSet_sound hgS⟩


/-- What `CallT` asks of a call of `fn` (`P`'s function `f`), decided. -/
def callOKB (P : Prog) (D : List Var) (Γ : Ctx) (F : List Var) (f : Nat) (fn : Fn) (args : List Var) : Bool :=
  decide (args.length = fn.params.length) && (List.range fn.params.length).all (argOK2 D Γ F fn args) &&
    namesFreeB D Γ F fn.params args && callDtorSafeB D Γ fn.params args &&
    -- (CallT asks the region premise of a through-changing callee only:
    -- one that is not, `noThruB`, needs none)
    -- (AGORA-1316: or route U's CallThruOK, `callThruOKB`)
    -- (stage 4c: or a callee with `thru` parameters, whose regions are sealed)
    (noThruB P f || !fn.thruOn.isEmpty || regionsB Γ args || callThruOKB P D Γ F fn args) &&
    -- (AGORA-1316, A2/THRU_PARAM_DESIGN.md stage 5: a callee with `thru`
    -- parameters as `ThruCallOK` asks)
    (fn.thru.isEmpty || thruCallB P D Γ F fn args)

/-- A2's `CallT`, decided: the result entry and the context after. Sound,
    not complete. For a through-changing callee it checks the regions-only
    branch of the `ThruFn` premise or (AGORA-1316) route U's `CallThruOK`
    (`callThruOKB`). -/
def callB2 (P : Prog) (D : List Var) (Γ : Ctx) (F : List Var) (f : Nat) (args : List Var) : Option (Entry × Ctx) :=
  match fnOf P f with
  | some fn => if callOKB P D Γ F f fn args then some (callRes Γ fn args, callPost Γ fn args) else none
  | none => none

theorem callOKB_sound {P : Prog} {D : List Var} {Γ : Ctx} {F : List Var} {f : Nat} {fn : Fn} {args : List Var}
    (hfn : P[f]? = some fn) (hs : Supported2 Γ D) (hc : callOKB P D Γ F f fn args = true) :
    CallT P Γ F f args (callRes Γ fn args) (callPost Γ fn args) := by
  unfold callOKB at hc
  rw [Bool.and_eq_true, Bool.and_eq_true, Bool.and_eq_true, Bool.and_eq_true, Bool.and_eq_true, decide_eq_true_eq] at hc
  obtain ⟨⟨⟨⟨⟨hlen, hall⟩, hnf⟩, hcd⟩, hrg⟩, hton⟩ := hc
  refine ⟨fn, hfn, hlen, fun i hi => ?_, namesFreeB_sound hs hnf, callDtorSafeB_sound hs hcd, rfl, rfl,
    fun ht => (by
      simp only [Bool.or_eq_true] at hrg
      rcases hrg with ((h0 | h0) | h0) | h0
      · exact absurd ht (noThruB_sound h0)
      · exact Or.inr (Or.inr fun he => by rw [he] at h0; cases h0)
      · exact Or.inl (regionsB_sound h0)
      · exact Or.inr (Or.inl (callThruOKB_sound hs h0))), by
        simp only [Bool.or_eq_true, List.isEmpty_iff] at hton
        rcases hton with h0 | h0
        · exact ThruCallOK.nil (by simp only [Fn.thruOn, h0, List.filter_nil])
        · exact thruCallB_sound hs h0⟩
  have ha := List.all_eq_true.mp hall i (List.mem_range.mpr hi)
  unfold argOK2 at ha
  rw [List.getElem?_eq_getElem hi] at ha
  split at ha
  · rename_i m t Ea hp hEa
    simp only [Option.some.injEq] at hp
    simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not,
      decide_eq_true_eq] at ha
    obtain ⟨⟨⟨hl, hpo⟩, hmv⟩, hpin⟩ := ha
    refine ⟨Ea, hEa, hl, by rw [hp]; exact paramOKB2_sound hpo, fun hm => ?_, fun hsr => ?_⟩
    · rw [hp] at hm
      rcases hmv with hmv | ⟨⟨⟨⟨hF, hr⟩, hsk⟩, hio⟩, hj⟩
      · simp only at hm; rw [hm] at hmv; cases hmv
      · refine ⟨hF, hr, by rw [hp]; exact hsk, by rw [hp]; exact inoutOK_sound hio, fun j hj' hne => ?_⟩
        have := List.all_eq_true.mp hj j (List.mem_range.mpr hj')
        simp only [Bool.or_eq_true, beq_iff_eq, Bool.and_eq_true, decide_eq_true_eq] at this
        rcases this with e | ⟨⟨⟨h1, h2⟩, h3⟩, h4⟩
        · exact absurd e hne
        · exact ⟨h1, h2, by rw [hp]; exact h3, by rw [hp]; exact inoutOK_sound h4⟩
    · rw [hp] at hsr
      rcases hpin with h0 | h0
      · exact absurd hsr h0
      · exact noPinB_sound hs h0
  · cases ha

theorem callB2_sound {P : Prog} {D : List Var} {Γ : Ctx} {F : List Var} {f : Nat} {args : List Var}
    {E : Entry} {Γ' : Ctx} (hs : Supported2 Γ D) (h : callB2 P D Γ F f args = some (E, Γ')) :
    CallT P Γ F f args E Γ' := by
  unfold callB2 at h
  rw [fnOf_eq] at h
  split at h
  · rename_i fn hfn
    split at h
    · rename_i hc
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact callOKB_sound hfn hs hc
    · cases h
  · cases h

theorem callPostAux2_supported {Γ0 : Ctx} {fn : Fn} {args : List Var} {D : List Var} :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (Γ : Ctx), Supported2 Γ D → (∀ a ∈ as, a ∈ D) →
      Supported2 (callPostAux Γ0 fn args ps as i Γ) D := by
  intro ps
  induction ps with
  | nil => intro as i Γ hs _; cases as <;> simpa [callPostAux] using hs
  | cons p ps ih =>
    intro as i Γ hs hD
    cases as with
    | nil => obtain ⟨m, t⟩ := p; cases m <;> simpa [callPostAux] using hs
    | cons a as =>
      obtain ⟨m, t⟩ := p
      cases m with
      | inp =>
        simp only [callPostAux]; split
        · exact ih as (i + 1) _ (supported2_kill hs _ _ _) (fun x hx => hD x (by simp [hx]))
        · exact ih as (i + 1) Γ hs (fun x hx => hD x (by simp [hx]))
      | sink =>
        exact ih as (i + 1) _ (supported2_setE (supported2_kill hs _ _ _) (hD a (by simp)) _)
          (fun x hx => hD x (by simp [hx]))
      | inout b =>
        exact ih as (i + 1) _ (supported2_setE (supported2_kill hs _ _ _) (hD a (by simp)) _)
          (fun x hx => hD x (by simp [hx]))

theorem killNames_supported {D : List Var} : ∀ (ds : List Dep) (Γ : Ctx), Supported2 Γ D →
    Supported2 (killNames ds Γ) D := by
  intro ds
  induction ds with
  | nil => intro Γ hs; exact hs
  | cons d ds ih => intro Γ hs; exact supported2_kill (ih Γ hs) _ _ _

theorem callPost2_supported {Γ : Ctx} {fn : Fn} {args D : List Var} (hs : Supported2 Γ D)
    (hD : ∀ a ∈ args, a ∈ D) : Supported2 (callPost Γ fn args) D :=
  killNames_supported _ _ (callPostAux2_supported fn.params args 0 Γ hs hD)

/-! ### The statement checker with data forms and calls -/

theorem inferRhs2d_OK (D : List Var) : RhsDec.OK D (inferRhs2d D) :=
  fun _ _ _ _ _ hs hD h => inferRhs2d_ok hs hD h

/-- …and with A3.2's lock and A3.4's channel forms (C8c, `chanRhs`). -/
theorem inferRhs2c_OK (D : List Var) : RhsDec.OK D (inferRhs2c D) :=
  fun _ _ _ _ _ hs hD h => inferRhs2c_ok hs hD h

/-- …and with closure literals that capture nothing by name (C8p, `packRhs`). -/
theorem inferRhs2p_OK (P : Prog) (D : List Var) : RhsDec.OK D (inferRhs2p P D) :=
  fun _ _ _ _ _ hs hD h => inferRhs2p_ok hs hD h

/-! ### The call on the context's tree (AGORA-1075)

`callB2` decides a call on a function context and answers one, `callPost`:
the statement checker then read that answer back into a tree over the whole
domain, every variable of the function, at every call, each read through
`callPost`'s closures. A function of N calls cost the kernel about N^2.4 (80
plain calls of a function of two numbers: 95 s and 6.6 GB). `callB2T` asks
`callB2` its verdict on the tree's own reads and builds the context after
the call on the tree: an `inp` argument leaves it as it is, a `sink` or
`inout` one is a map and a set (`callPostT`, which is `callPost`:
`callPostT_get`). -/

/-- `callPostAux` on the tree: a `sink` or `inout` argument's kill is one map
    of the tree and its entry one set; an `inp` argument leaves the tree as
    it is, shared. -/
def callPostAuxT (Γ0 : Ctx) (fn : Fn) (args : List Var) :
    List (PMode × Ty) → List Var → Nat → CtxT Entry → CtxT Entry
  | (.sink, _) :: ps, a :: as, i, T =>
      callPostAuxT Γ0 fn args ps as (i + 1)
        ((killT .replace false a T).set a (some { argE Γ0 a with live := false, dtor := false }))
  | (.inout b, t) :: ps, a :: as, i, T =>
      callPostAuxT Γ0 fn args ps as (i + 1)
        ((killT b t.elem.holdsView a T).set a
          (some { argE Γ0 a with heldFresh := (if t.holdsView then false else (argE Γ0 a).heldFresh), held := if t.holdsView then
              (argE Γ0 a).held ++ outHeld Γ0 fn args i ++ heldOfArgs Γ0 args else (argE Γ0 a).held }))
  | (.inp, _) :: ps, a :: as, i, T =>
      callPostAuxT Γ0 fn args ps as (i + 1)
        (if fn.thruOn.contains i ∧ fn.thruPart.contains i then
            killT (thruEff Γ0 (argRootOf Γ0 a) .drop) false (argRootOf Γ0 a) T
          else T)
  | _, _, _, T => T

theorem callPostAuxT_get (Γ0 : Ctx) (fn : Fn) (args : List Var) :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat) (T : CtxT Entry),
      (callPostAuxT Γ0 fn args ps as i T).get = callPostAux Γ0 fn args ps as i T.get := by
  intro ps
  induction ps with
  | nil => intro as i T; cases as <;> rfl
  | cons p ps ih =>
    intro as i T
    cases as with
    | nil => obtain ⟨m, t⟩ := p; cases m <;> rfl
    | cons a as =>
      obtain ⟨m, t⟩ := p
      cases m with
      | inp =>
        simp only [callPostAuxT, callPostAux]; split
        · rw [ih, killT_get]
        · exact ih as (i + 1) T
      | sink =>
        simp only [callPostAuxT, callPostAux]
        rw [ih, set_get_eq_upd, killT_get]; rfl
      | inout b =>
        simp only [callPostAuxT, callPostAux]
        rw [ih, set_get_eq_upd, killT_get]; rfl

/-- The context after the call, on the tree. -/
def callPostT (T : CtxT Entry) (fn : Fn) (args : List Var) : CtxT Entry :=
  killNamesT (mutNames T.get args) (callPostAuxT T.get fn args fn.params args 0 T)

theorem callPostT_get (T : CtxT Entry) (fn : Fn) (args : List Var) :
    (callPostT T fn args).get = callPost T.get fn args := by
  unfold callPostT callPost
  rw [killNamesT_get, callPostAuxT_get]
/-! AGORA-1316 (stage 4c): a call that changes a value through a borrow ends
what the change ends *before* the call: a borrow into the value the caller
still has, but uses no more, is no reason to refuse it. It is a weakening of
the caller's context (`StmtT.sub`): a borrow it ends is dead, and nothing else
changes. One still used after the call is refused where it is used. -/

/-- What a change of `r` by `e` ends, ended: every live borrow it hits, but a
    parameter (`Entry.fixed`: `ThruArgsOK` refuses the call there) and the
    argument it goes through, `a`. -/
def preThruE (e : Eff) (r : Var) (E : Entry) : Entry :=
  match E.mode with
  | .rootb | .inout _ => E
  | _ => killE e false r E

def preThruStep (args : List Var) (T : CtxT Entry) (p : Nat) : CtxT Entry :=
  match T.get (args.getD p 0) with
  | none => T
  | some Ea => (T.map (preThruE (thruEff T.get (argRootOf T.get (args.getD p 0)) .drop) (argRootOf T.get (args.getD p 0)))).set
      (args.getD p 0) (some Ea)

/-- The tree a call is decided from. -/
def preThruT (T : CtxT Entry) (fn : Fn) (args : List Var) : CtxT Entry :=
  if fn.thru.isEmpty then T else
    let T' := fn.thruOn.foldl (preThruStep args) T
    if ctxWF2BTree T' && nameWFBTree T' then T' else T

/-- What the step leaves of an entry: itself, or itself dead. -/
def PreE (o o' : Option Entry) : Prop :=
  o' = o ∨ ∃ E, o = some E ∧ o' = some { E with live := false } ∧ ¬ E.fixed

theorem PreE.trans {o o' o'' : Option Entry} (h : PreE o o') (h' : PreE o' o'') : PreE o o'' := by
  rcases h with rfl | ⟨E, rfl, rfl, hf⟩
  · exact h'
  · rcases h' with rfl | ⟨E', he, rfl, _⟩
    · exact Or.inr ⟨E, rfl, rfl, hf⟩
    · simp only [Option.some.injEq] at he; subst he; exact Or.inr ⟨E, rfl, rfl, hf⟩

theorem preThruStep_pre (args : List Var) (T : CtxT Entry) (p : Nat) (v : Var) :
    PreE (T.get v) ((preThruStep args T p).get v) := by
  unfold preThruStep
  split
  · exact Or.inl rfl
  · rename_i Ea hEa
    rw [set_get_eq_upd]
    by_cases hv : v = args.getD p 0
    · subst hv; exact Or.inl (by simp only [upd, ite_true]; exact hEa.symm)
    · simp only [upd, if_neg hv]; rw [CtxT.get_map]
      cases h : T.get v with
      | none => exact Or.inl rfl
      | some E =>
        simp only [Option.map_some, preThruE]
        split
        · exact Or.inl rfl
        · exact Or.inl rfl
        · rename_i h1 h2
          unfold killE; split
          · exact Or.inr ⟨E, rfl, rfl, fun hf => hf.elim h1 fun ⟨b, hb, _⟩ => h2 b hb⟩
          · exact Or.inl rfl

theorem preThruFold_pre (args : List Var) : ∀ (ps : List Nat) (T : CtxT Entry) (v : Var),
    PreE (T.get v) ((ps.foldl (preThruStep args) T).get v)
  | [], _, _ => Or.inl rfl
  | p :: ps, T, v => (preThruStep_pre args T p v).trans (preThruFold_pre args ps _ v)

theorem PreE.weaker {E E' : Entry} (h : PreE (some E) (some E')) : EntryWeaker E E' := by
  rcases h with h | ⟨E0, h0, h1, hf⟩
  · cases h; exact EntryWeaker.refl E
  · cases h0; cases h1
    exact ⟨rfl, rfl, fun h => absurd h hf, fun h => by simp at h,
      fun h => ⟨h, List.Subset.refl _⟩, rfl, fun h => Or.inl h, fun _ _ _ _ _ => Iff.rfl,
      fun h => by simp at h, fun _ _ h => h⟩

/-- The tree a call is decided from is one it may be typed from. -/
theorem preThruT_pre (T : CtxT Entry) (fn : Fn) (args : List Var) : CallPre T.get (preThruT T fn args).get args := by
  unfold preThruT
  split
  · exact Or.inl rfl
  · simp only; split
    · rename_i _ hc
      simp only [Bool.and_eq_true] at hc
      have hp := preThruFold_pre args fn.thruOn T
      refine Or.inr ⟨⟨fun v => ⟨?_, fun E E' h h' => ?_⟩, ctxWF2BTree_sound hc.1, nameWFBTree_sound hc.2,
        NewNoReach.of_le fun v E' hv => ?_⟩, ?_⟩
      · rcases hp v with h | ⟨E, h, h', _⟩
        · rw [h]
        · rw [h, h']; simp
      · have := hp v; rw [h, h'] at this; exact this.weaker
      · rcases hp v with h | ⟨E, h, h', _⟩
        · exact ⟨E', by rw [← h]; exact hv, fun _ hd => hd⟩
        · rw [h'] at hv; cases hv; exact ⟨E, h, fun _ hd => hd⟩
      · have harg : ∀ a, (argE (fn.thruOn.foldl (preThruStep args) T).get a).ty = (argE T.get a).ty ∧
            (argE (fn.thruOn.foldl (preThruStep args) T).get a).vdeps = (argE T.get a).vdeps := fun a => by
          unfold argE
          rcases hp a with h | ⟨E, h, h', _⟩
          · rw [h]; exact ⟨rfl, rfl⟩
          · rw [h, h']; exact ⟨rfl, rfl⟩
        unfold mutNames argNames
        congr 2; funext a; rw [(harg a).1, (harg a).2]
    · exact Or.inl rfl

theorem CallPre.supported {Γ Γ0 : Ctx} {args D : List Var} (h : CallPre Γ Γ0 args) (hs : Supported2 Γ D) :
    Supported2 Γ0 D := by
  rcases h with rfl | ⟨hw, _⟩
  · exact hs
  · exact fun v hv => (hw.1 v).1.mp (hs v hv)

/-- `callRes` where no argument is left out (`Fn.resFree`): it holds what the
    arguments do. -/
def callResAll (Γ : Ctx) (fn : Fn) (args : List Var) : Entry :=
  ⟨fn.resTy, resMode fn, true,
   fn.lends.flatMap (argDeps Γ args) ++ heldOfArgs Γ args,
   ownHeld fn.resOwn fn.resTy (fn.rholds.flatMap (argDeps Γ args) ++ heldOfArgs Γ args), false, false, false, false⟩

/-- `callRes`, its case chosen once: the entry's fields are read many times. -/
def callResB (Γ : Ctx) (fn : Fn) (args : List Var) : Option Entry :=
  match fn.resFree with
  | false => some (callResAll Γ fn args)
  | true => some (callRes Γ fn args)

theorem callResB_eq (Γ : Ctx) (fn : Fn) (args : List Var) : callResB Γ fn args = some (callRes Γ fn args) := by
  unfold callResB
  split
  · rename_i h; unfold callRes callResAll heldOfRes; rw [h]; rfl
  · rfl

/-- `callB2` on the tree `T0`, of a callee already looked up. -/
def callB2At (P : Prog) (D : List Var) (T0 : CtxT Entry) (F : List Var) (f : Nat) (fn : Fn) (args : List Var) :
    Option (Entry × CtxT Entry) :=
  if callOKB P D T0.get F f fn args then
    match callResB T0.get fn args with
    | some E => some (E, callPostT T0 fn args)
    | none => none
  else none

theorem callB2At_sound {P : Prog} {D : List Var} {T0 : CtxT Entry} {F : List Var} {f : Nat} {fn : Fn} {args : List Var}
    {E : Entry} {T1 : CtxT Entry} (hfn : P[f]? = some fn) (hs : Supported2 T0.get D) (hD : ∀ a ∈ args, a ∈ D)
    (h : callB2At P D T0 F f fn args = some (E, T1)) : CallT P T0.get F f args E T1.get ∧ Supported2 T1.get D := by
  unfold callB2At at h
  split at h
  · rename_i hc
    rw [callResB_eq] at h
    simp only [Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨by rw [callPostT_get]; exact callOKB_sound hfn hs hc, by rw [callPostT_get]; exact callPost2_supported hs hD⟩
  · cases h

/-- AGORA-1528: the tree after a direct call, with each argument the call
    writes back live again (`backC`). -/
def backT (Γ : Ctx) (args : List Var) : List Var → CtxT Entry → CtxT Entry
  | [], T => T
  | a :: l, T => backT Γ args l (T.set a (some (backE Γ args a)))

theorem backT_get (Γ : Ctx) (args : List Var) : ∀ (l : List Var) (T : CtxT Entry),
    (backT Γ args l T).get = backC Γ args l T.get
  | [], _ => rfl
  | a :: l, T => by
    rw [backT, backT_get Γ args l, set_get_eq_upd]; rfl

/-- `BackOK`, decided. -/
def backOKB (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) : Bool :=
  (fn.bkArgs args).all fun a => decide ((argE Γ a).mode = .bor) && decide (a ∉ F)

theorem backOKB_sound {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} (h : backOKB Γ F fn args = true) :
    BackOK Γ F fn args := fun a ha => by
  have := List.all_eq_true.mp h a ha
  simpa only [Bool.and_eq_true, decide_eq_true_eq] using this

theorem bkArgs_sub {fn : Fn} {args : List Var} (hlen : args.length = fn.params.length) :
    ∀ a ∈ fn.bkArgs args, a ∈ args := fun a ha => by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨t, ht⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
  have hlt : p < args.length := by rw [hlen]; exact (List.getElem?_eq_some_iff.mp ht).1
  simp [List.getD, List.getElem?_eq_getElem hlt]

/-- A direct call of a function with `thru` parameters, on the tree `T0`:
    `callB2At`, and what it writes back. -/
def callBackAt (P : Prog) (D : List Var) (T0 : CtxT Entry) (F : List Var) (f : Nat) (fn : Fn) (args : List Var) :
    Option (Entry × CtxT Entry) :=
  match callB2At P D T0 F f fn args with
  | some (E, T1) => if backOKB T0.get F fn args then some (E, backT T0.get args (fn.bkArgs args) T1) else none
  | none => none

theorem callBackAt_sound {P : Prog} {D : List Var} {T0 : CtxT Entry} {F : List Var} {f : Nat} {fn : Fn} {args : List Var}
    {E : Entry} {T1 : CtxT Entry} (hfn : P[f]? = some fn) (hs : Supported2 T0.get D) (hD : ∀ a ∈ args, a ∈ D)
    (h : callBackAt P D T0 F f fn args = some (E, T1)) : CallBT P T0.get F f args E T1.get ∧ Supported2 T1.get D := by
  unfold callBackAt at h
  split at h
  · rename_i E' T' hc
    split at h
    · rename_i hb
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      obtain ⟨h1, h2⟩ := callB2At_sound hfn hs hD hc
      have hlen : args.length = fn.params.length := by
        obtain ⟨fn', hf', hlen, _⟩ := id h1; rw [hfn] at hf'; cases hf'; exact hlen
      refine ⟨⟨fn, _, hfn, h1, backOKB_sound hb, backT_get _ _ _ _⟩, ?_⟩
      rw [backT_get]
      exact backC_ind (Q := fun Γ2 => Supported2 Γ2 D) h2 fun a ha _ h3 =>
        supported2_setE h3 (hD a (bkArgs_sub hlen a ha)) _
    · cases h
  · cases h

/-- May the call change the caller's context (`callPostT`)? Where it takes an
    argument over or changes one, changes something through a borrow
    (`Fn.thru`), or is handed a closure that may change what it captured by
    name (`mutNames`). Any other hands back the caller's tree as it is. -/
def callChangesB (Γ : Ctx) (fn : Fn) (args : List Var) : Bool :=
  (fn.params.any fun p => match p.1 with
    | .inp => false
    | _ => true) || !fn.thru.isEmpty || !(mutNames Γ args).isEmpty

/-- A2's calls decided on the tree: `callB2`'s verdict and result, the
    context after the call as a tree. Only a direct call that changes something
    through a borrow is decided from another tree than the caller's: any
    other reads the caller's own, which the kernel has evaluated. -/
def callB2T (P : Prog) (D : List Var) : CallDec := fun pre T F f args =>
  match fnOf P f with
  | some fn =>
    if fn.thru.isEmpty || !pre then forceAns (callChangesB T.get fn args) (callB2At P D T F f fn args)
    else forceAns true (callBackAt P D (preThruT T fn args) F f fn args)
  | none => none

theorem callB2T_OK (P : Prog) (D : List Var) : CallDec.OK P D (callB2T P D) := by
  intro pre T F f args E T1 hs hD h
  unfold callB2T at h
  simp only [forceAns_eq, fnOf_eq] at h
  split at h
  · rename_i fn hfn
    split at h
    · rename_i hc
      obtain ⟨h1, h2⟩ := callB2At_sound hfn hs hD h
      refine ⟨_, Or.inl rfl, fun _ => ⟨rfl, h1⟩, fun hp => h1.back fun fn' hf' => ?_, h2⟩
      rw [hfn] at hf'; cases hf'
      subst hp
      have : fn.thru = [] := by simpa using hc
      simp [Fn.thruOn, this]
    · rename_i hc
      have hpre := preThruT_pre T fn args
      obtain ⟨h1, h2⟩ := callBackAt_sound hfn (hpre.supported hs) hD h
      exact ⟨_, hpre, fun h0 => by subst h0; simp at hc, fun _ => h1, h2⟩
  · cases h

/-- A2's checker so far: core, data, lock, channel and closure right-hand sides,
    calls, and the core statements, sound for any exits. -/
def checkA2 (P : Prog) (D : List Var) (Γ : Ctx) (F : List Var) (s : Stmt) : Option Ctx :=
  (checkStmt2T P (rhsTreeFast D (inferRhs2p P D)) (callB2T P D) D (tblOf D Γ) F s).map CtxT.get

theorem checkA2_sound {P : Prog} {D : List Var} {s : Stmt} {ξ : Exits} {Γ : Ctx} {F : List Var} {Δ : Ctx}
    (hs : Supported2 Γ D) (hD : ∀ v ∈ s.vars, v ∈ D) (h : checkA2 P D Γ F s = some Δ) :
    StmtT P ξ Γ F s Δ ∧ Supported2 Δ D := by
  unfold checkA2 at h
  cases ht : checkStmt2T P (rhsTreeFast D (inferRhs2p P D)) (callB2T P D) D (tblOf D Γ) F s with
  | none => rw [ht] at h; cases h
  | some TΔ =>
    rw [ht] at h; simp only [Option.map_some, Option.some.injEq] at h; subst h
    have hself : (tblOf D Γ).get = Γ := ctxOfTbl_self hs
    obtain ⟨h1, h2⟩ := checkStmt2T_sound (rhsTreeFast_OK (inferRhs2p_OK P D)) (callB2T_OK P D)
      (by rwa [hself]) hD ht
    rw [hself] at h1
    exact ⟨h1, h2⟩

end C

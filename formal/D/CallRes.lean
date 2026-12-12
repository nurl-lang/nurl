module

public import D.CallSim

@[expose] public section

/-!
# A call's result owns a value exactly when the callee's does (AGORA-1124)

A call `x := f(args)` ends with `assign x (var r)`: `x` takes `r`'s value
and `r`'s own flag (`EvalR.moveOwn`/`copy`). At the call's start
`A2.Step.letcall` sets `x`'s flag to `fn.resOwn`, and a typed `assign`
never changes the flag of the slot it writes: its target keeps its mode
(`StmtT.assign`), and the right-hand side's mode owns its slot exactly when
the target's does, which is the flag `r` carries (`SlotOK`). So the flag
`x` gets is the one it had: `fn.resOwn` (`assign_var_flag`).
-/

namespace D.Tie

open A2 A3

/-- **A typed `assign x (var r)` keeps `x`'s own flag**: the flag `r`
    hands over (`EvalR` on `var r`) is the one `x` has. -/
theorem assign_var_flag {P : Prog} {m m1 : Mem} {x r : Var} {v : Val} {o fx : Bool}
    {vx : Option Val} (ht : TypedAt P m (.assign x (.var r))) (hx : m.st x = some ⟨fx, vx⟩)
    (hev : EvalR m (.var r) (.ok v o m1)) : o = fx := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  generalize hs : Stmt.assign x (.var r) = s0 at ht
  induction ht with
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | @assign _ Γ Γ1 F x' r' Ex E hEx _ hpair hrt =>
    cases hs
    -- `x`'s flag is its mode's
    obtain ⟨sl, hsl, -, hok⟩ := hi.slotS x Ex hEx (hi.noDyn x Ex hEx)
    rw [hx] at hsl; cases hsl
    have hfx : fx = Ex.mode.ownSlot := hok.1
    -- the right-hand side's mode owns its slot exactly when `x`'s does
    have hE : E.mode.ownSlot = Ex.mode.ownSlot := by
      rcases hpair with ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> rw [h1, h2] <;> rfl
    -- and `r`'s flag, which `EvalR` hands over, is the right-hand side's mode's
    have hro : ∀ Er, Γ r = some Er → (∃ sl, m.st r = some sl ∧ sl.own = Er.mode.ownSlot) := by
      intro Er hEr
      obtain ⟨sl, h1, -, h2⟩ := hi.slotS r Er hEr (hi.noDyn r Er hEr)
      exact ⟨sl, h1, h2.1⟩
    have hflag : ∀ b, m.st r = some ⟨b, some v⟩ → o = b := by
      intro b hb
      cases hev with
      | moveOwn h => rw [hb] at h; cases h; rfl
      | copy h => rw [hb] at h; cases h; rfl
    have hrv : ∃ b, m.st r = some ⟨b, some v⟩ := by
      cases hev with
      | moveOwn h => exact ⟨_, h⟩
      | copy h => exact ⟨_, h⟩
    obtain ⟨b, hb⟩ := hrv
    rw [hflag b hb, hfx, ← hE]
    have hown : ∀ Er, Γ r = some Er → E.mode.ownSlot = Er.mode.ownSlot → b = E.mode.ownSlot := by
      intro Er hEr he
      obtain ⟨sl, h1, h2⟩ := hro Er hEr
      rw [hb] at h1; cases h1
      rw [he]; exact h2
    cases hrt with
    | moveOwn hEr _ hcan => exact hown _ hEr (by rw [hcan.ownSlot]; rfl)
    | copyRoot hEr _ hm => exact hown _ hEr (by rw [hm]; rfl)
    | copyBor hEr _ hm => exact hown _ hEr (by rw [hm])
    | moveUp hEr _ hm => exact hown _ hEr (by rw [hm])
    | copyUp hEr _ hm => exact hown _ hEr (by rw [hm])
  | @assignm _ Γ F x' y Ex Ey hEx _ hxm _ _ _ _ _ _ hy hys =>
    cases hs
    obtain ⟨sl, hsl, -, hok⟩ := hi.slotS x Ex hEx (hi.noDyn x Ex hEx)
    rw [hx] at hsl; cases hsl
    obtain ⟨Ey', hy', _, hym, _⟩ := hys r (by simp)
    rw [hy] at hy'; cases hy'
    obtain ⟨sly, hsly, -, hoky⟩ := hi.slotS r Ey hy (hi.noDyn r Ey hy)
    have h1 : fx = true := by have := hok.1; rw [hxm] at this; exact this
    have h2 : sly.own = true := by rw [hoky.1, hym]; rfl
    cases hev with
    | moveOwn h => exact h1.symm
    | copy h => rw [hsly] at h; cases h; simp at h2
  | _ => cases hs

/-! ## The result binding across the call

While a call runs, its result binding `x` is in one of three states:

* before the result's `assign` (`XP`): the inside is frames around the
  callee's run `F` followed by `assign x (var r)` (with destructor frames a
  `reap` put in front), `F` holds `x` nowhere and covers it (`Cov`), so
  when `F` ends `x` is as the call's start left it, `⟨fn.resOwn, none⟩`;
* after it: `x` holds a value with the flag `fn.resOwn` (`assign_var_flag`),
  and the inside, which no longer names it, covers it (`Cov`, `Step.cov`);
* a panic waits (`Pend`): the call does not return normally.

`XInv` is kept by every typed step of the inside (`XInv.step`). At the
call's end only the second is left, and it says `x` owns a value exactly
when `fn.resOwn` (`XInv.end_owns`). -/

/-- Before the result's `assign`. -/
inductive XP (M : Mem) (x : Var) : Mem → Stmt → Prop
  | assign {m : Mem} (r : Var) : m.st x = M.st x → XP M x m (.assign x (.var r))
  | seq {m : Mem} {F G : Stmt} : x ∉ F.nmx → Cov M x m F →
      (∀ m', m'.st x = M.st x → XP M x m' G) → XP M x m (.seq F G)
  | scope {m : Mem} {r : Var} {b : Stmt} : r ≠ x → XP M x m b → XP M x m (.scope r b)
  | scopeD {m : Mem} {r : Var} {g : Nat} {b : Stmt} : r ≠ x → XP M x m b →
      XP M x m (.scopeD r g b)

theorem XP.ne_skip {M : Mem} {x : Var} {m : Mem} {c : Stmt} (h : XP M x m c) : c ≠ .skip := by
  cases h <;> simp

/-- The result binding while a call runs. -/
def XInv (M : Mem) (x : Var) (fn : Fn) (m : Mem) (c : Stmt) : Prop :=
  XP M x m c ∨ (∃ M2 v, M2.st x = some ⟨fn.resOwn, some v⟩ ∧ Cov M2 x m c ∧ x ∉ c.nmx) ∨ Pend c

/-- A reap leaves every older slot as it was. -/
theorem reapMem_st {m m1 : Mem} (h : ReapMem m m1) {y : Var} (hy : y < m.nv) :
    m1.st y = m.st y := by
  obtain ⟨_, _, _, _, _, _, rfl⟩ := h
  simp [Mem.set, upd_ne _ _ (Nat.ne_of_lt hy)]

/-- The destructor frame a `reap` puts in front covers an older slot kept so far. -/
theorem covA_reap {any : Bool} {M m : Mem} {x : Var} {f : Nat} {p : Val} {bl : Nat → Option Blk}
    (hk : KOA any (M.st x) (m.st x)) (hlt : x < m.nv) :
    CovA any M x { (m.set m.nv ⟨true, some p⟩) with nv := m.nv + 1, blk := bl } (.scopeD m.nv f .skip) := by
  show KOA any (M.st x) ((m.set m.nv _).st x)
  simpa [Mem.set, upd_ne _ _ (Nat.ne_of_lt hlt)] using hk

theorem cov_reap {M m : Mem} {x : Var} {f : Nat} {p : Val} {bl : Nat → Option Blk}
    (hk : KOA true (M.st x) (m.st x)) (hlt : x < m.nv) :
    Cov M x { (m.set m.nv ⟨true, some p⟩) with nv := m.nv + 1, blk := bl } (.scopeD m.nv f .skip) :=
  covA_reap hk hlt

theorem nmx_reap {x n : Var} {f : Nat} (h : x < n) : x ∉ (Stmt.scopeD n f .skip).nmx := by
  simp only [Stmt.nmx, List.mem_cons, List.not_mem_nil, or_false]; exact Nat.ne_of_lt h

/-- `KOA` from a slot that owns nothing is equality. -/
theorem ko_none {any : Bool} {a b : Option A2.Slot} {o : Bool} (ha : a = some ⟨o, none⟩)
    (h : KOA any a b) : b = a := by
  rcases h with h | ⟨T, T', h1, -⟩
  · exact h
  · rw [ha] at h1; simp at h1

/-- Just after the result's `assign`. -/
theorem XInv.after {M : Mem} {x : Var} {fn : Fn} {v : Val} (m : Mem)
    (hx : m.st x = some ⟨fn.resOwn, some v⟩) : XInv M x fn m .skip :=
  .inr (.inl ⟨m, v, hx, Or.inl rfl, by simp [Stmt.nmx]⟩)

/-- **One step of the call's inside keeps `XInv`.** -/
theorem XInv.step {P : Prog} (hP : ProgOK P) {M : Mem} {x : Var} {fn : Fn}
    (hM : M.st x = some ⟨fn.resOwn, none⟩) :
    ∀ {m m' : Mem} {c c' : Stmt}, Step P m c (.ok m' c') → MemCodes P m → TypedAt P m c →
      CatchOK m c → x < m.nv → XInv M x fn m c → XInv M x fn m' c' := by
  intro hst hcd ht hck hlt hx
  rcases hx with hx | ⟨M2, v, hM2, hco, hxn⟩ | hp
  · exact XP.step hP hM hx hst hcd ht hck hlt
  · obtain ⟨hco', hxn'⟩ := Step.cov hP hst hcd ht hck hxn hlt hco
    exact .inr (.inl ⟨M2, v, hM2, hco', hxn'⟩)
  · exact .inr (.inr (Step.pend_keep hst rfl hp))
where
  XP.step {P : Prog} (hP : ProgOK P) {M : Mem} {x : Var} {fn : Fn}
      (hM : M.st x = some ⟨fn.resOwn, none⟩) {m : Mem} {c : Stmt} (hx : XP M x m c) :
      ∀ {m' : Mem} {c' : Stmt}, Step P m c (.ok m' c') → MemCodes P m → TypedAt P m c →
        CatchOK m c → x < m.nv → XInv M x fn m' c' := by
    induction hx with
    | @assign m r hxm =>
      intro m' c' hst hcd ht _ hlt
      have hxm' : m.st x = some ⟨fn.resOwn, none⟩ := hxm.trans hM
      cases hst with
      | assign _ hev _ _ =>
        have ho := assign_var_flag ht hxm' hev
        subst ho
        exact XInv.after _ (by simp; rfl)
      | reap _ _ _ =>
        exact .inl (.seq (nmx_reap hlt) (cov_reap (by rw [hxm]; exact Or.inl rfl) hlt)
          (fun m'' h => .assign r h))
    | @seq m F G hxn hco hG ih =>
      intro m' c' hst hcd ht hck hlt
      cases hst with
      | seqL h1 =>
        obtain ⟨hco', hxn'⟩ := Step.cov hP h1 hcd ht.seq hck hxn hlt hco
        exact .inl (.seq hxn' hco' hG)
      | seqSkip =>
        exact .inl (hG m (ko_none hM hco))
      | reap hs _ _ =>
        simp only [Stmt.src, Bool.and_eq_true] at hs
        rcases cov_src_inv hs.1 hco with hk | hpf
        · exact .inl (.seq (nmx_reap hlt) (cov_reap hk hlt)
            (fun m'' h => .seq hxn (cov_of_src hs.1 (by rw [h]; exact Or.inl rfl)) hG))
        · exact .inr (.inr (.inr ⟨.inl hpf, rfl⟩))
    | @scope m r b hrx _ ih =>
      intro m' c' hst hcd ht hck hlt
      cases hst with
      | scopeIn h1 =>
        rcases ih h1 hcd ht.scope hck hlt with h | ⟨M2, v, h1, h2, h3⟩ | h
        · exact .inl (.scope hrx h)
        · refine .inr (.inl ⟨M2, v, h1, h2, ?_⟩)
          simp only [Stmt.nmx, List.mem_cons, not_or]; exact ⟨Ne.symm hrx, h3⟩
        · exact .inr (.inr h)
      | scopeSkip _ _ => exact absurd rfl (XP.ne_skip (by assumption))
      | reap hs _ _ => simp [Stmt.src] at hs
    | @scopeD m r g b hrx hb ih =>
      intro m' c' hst hcd ht hck hlt
      cases hst with
      | scopeDIn h1 =>
        rcases ih h1 hcd ht.scopeD hck hlt with h | ⟨M2, v, h1, h2, h3⟩ | h
        · exact .inl (.scopeD hrx h)
        · refine .inr (.inl ⟨M2, v, h1, h2, ?_⟩)
          simp only [Stmt.nmx, List.mem_cons, not_or]; exact ⟨Ne.symm hrx, h3⟩
        · exact .inr (.inr h)
      | scopeDEnd _ _ => exact absurd rfl hb.ne_skip
      | scopeDMoved _ => exact absurd rfl hb.ne_skip
      | scopeDDrain _ => exact absurd rfl hb.ne_skip
      | scopeDEmpty _ => exact absurd rfl hb.ne_skip
      | scopeDP _ _ _ => exact .inr (.inr (.inr ⟨trivial, rfl⟩))
      | scopeDPDrain _ _ => exact .inr (.inr (.inr ⟨trivial, rfl⟩))
      | reap hs _ _ => simp [Stmt.src] at hs

/-- **At the call's end, `x` owns a value exactly when the callee's result
    is owned.** -/
theorem XInv.end_owns {M : Mem} {x : Var} {fn : Fn} {m : Mem} (h : XInv M x fn m .skip) :
    Owns m x ↔ fn.resOwn = true := by
  rcases h with h | ⟨M2, v, hM2, hco, -⟩ | h
  · exact absurd rfl h.ne_skip
  · have hk : KOA true (M2.st x) (m.st x) := hco
    rcases hk with h | ⟨T, T', h1, h2, _⟩
    · rw [hM2] at h
      constructor
      · rintro ⟨w, hw⟩; rw [h] at hw; simp only [Option.some.injEq, A2.Slot.mk.injEq] at hw; exact hw.1
      · intro ho; refine ⟨v, ?_⟩; rw [h, ho]
    · rw [hM2] at h1
      simp only [Option.some.injEq, A2.Slot.mk.injEq] at h1
      exact ⟨fun _ => h1.1, fun _ => ⟨T', h2⟩⟩
  · simp [Pend] at h

/-- **A lent result's binding is a view slot (AGORA-1126).**  A call whose
    callee's result is borrowed (`fn.resOwn = false`: a summary that lends
    an argument back whole, tolean.nu's `__lends_whole`) leaves its binding
    owning nothing once it ends (`XInv.end_owns`), so in a D frame related
    to the store (`FrameRel`) its drop flag is down.  The extractor reads
    the binary's slot for it as one with no drop flag, never a slot of the
    graph (nurl-cert `__tv_lent_call_view`); at the binding's scope end A2
    releases nothing for it (`tie_dropSlot`, its `borrowed` case), so no
    path of the graph has a release or a hand-on of it. -/
theorem XInv.end_flag_down {M : Mem} {x : Var} {fn : Fn} {m : Mem}
    {S : List Var} {fr : D.Fr} {live : List Nat} {ownMap : Nat → List Nat}
    (h : XInv M x fn m .skip) (hres : fn.resOwn = false)
    (hr : FrameRel S m fr live ownMap) (hxS : x ∈ S) : fr.flg x = false := by
  have hno : ¬ Owns m x := fun ho => by
    have := (h.end_owns).mp ho; rw [hres] at this; cases this
  have hi := hr.ownIff x hxS
  split at hi
  · rename_i v hv; exact absurd ⟨v, hv⟩ hno
  · exact hi

/-- What the callee's run holds outside its record is fresh. -/
theorem nmx_frozen_callIn {fn : Fn} {args : List Var} {base : Nat} {v : Var}
    (h : v ∈ (Stmt.frozen ((List.range base).filter
      (fun v => !(inoutArgs fn.params args).contains v)) (inoutArgs fn.params args)
      (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base)))).nmx) :
    base ≤ v := by
  simp only [Stmt.nmx, List.mem_filter, Bool.not_eq_true'] at h
  obtain ⟨h, hio⟩ := h
  rcases nm_wrap _ _ _ _ _ (nmx_sub_nm _ _ h) with h | h
  · omega
  · rw [nm_rename] at h
    obtain ⟨u, _, rfl⟩ := List.mem_map.mp h
    rcases A3.callRen_cases fn.params args base u with h | ⟨b, t, h1, h2⟩
    · exact h
    · have hm := h2 ▸ mem_inoutArgs (args := args) h1
      simp at hio; exact absurd hm hio

/-- **At the call's start**, before the result's `assign`. -/
theorem XInv.start {M : Mem} {x : Var} {fn : Fn} {args : List Var} {base : Nat}
    (hb : fn.body.src = true) (hx : x < base) (hio : x ∉ inoutArgs fn.params args) :
    XInv M x fn M (callIn fn args base x) := by
  have hrx : base + fn.params.length ≠ x := fun e =>
    Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hx (e ▸ Nat.le_add_right base fn.params.length))
  have hseq : XP M x M (.seq (.frozen ((List.range base).filter
      (fun v => !(inoutArgs fn.params args).contains v)) (inoutArgs fn.params args)
      (wrapParams fn.params base 0 (fn.body.rename (callRen fn.params args base))))
      (.assign x (.var (base + fn.params.length)))) :=
    .seq (fun h => absurd (nmx_frozen_callIn h) (Nat.not_le.mpr hx))
      ⟨fun h => absurd h hio, .inr (cov_wrap _ _ _ _
        (cov_of_src (by rw [RSetup.src_rename]; exact hb) (Or.inl rfl)))⟩
      (fun m' h => .assign _ h)
  refine .inl ?_
  unfold callIn resFrame; split
  · exact .scopeD hrx hseq
  · exact .scope hrx hseq

end D.Tie

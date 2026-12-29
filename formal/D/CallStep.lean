module

public import D.CallRes
public import D.ExitFree
public import D.HandOver
public import D.EmbDefs

@[expose] public section

/-!
# One step of a body with calls (AGORA-1100, step 2c-iii)

`SK` is a body with branches, loops and calls, `SC` with three more shapes:
`letcall x f args rs k`, a call whose `sink` arguments the extractor hands
over through the registers `rs`; `mid x fn M c k`, that call in flight: its
inside `c`, started at the store `M`, runs as `scope x (seq c k)`; and
`dtor M c k`, a destructor frame `c` that a reap at the store `M` put in
front of the source code `k`, running as `seq c k`. AGORA-1127 adds the
statement forms nurl-cert's `tolean.nu` builds a function body from: a
`block`, which an `exit n` leaves (an early return, a `break`, a
`continue`); the result's assignment, `assignExpr x e` into a borrowing
slot or `assignVar x y` from a variable; and a `loop` with no condition,
left only by an exit (`break` leaves the loop's block, `continue` the
round's), which is what `while T` is, and the control flow of a for loop.
These are forms, not every emitted body: a `void` function may also fall
off its block's end with its result's assignment as the last statement,
which a `block` covers, but a for loop binds its element through a view
(`.view`, `.sat`) or `withElem`, which `SK` does not have yet.

`LowK P own rv s o` is one way through it as journal operations, in an ideal
lowering's order, with each binding's own bit the compiler's drop flag `own`
gives it. The graph nurl-cert emits differs in order and in which operations
it has; relating the two is step 2c-iv (AGORA-1130). An owning slot registers in the panic journal as it
comes into scope (`jpush x x`) and is forgotten before its drop
(`jforget x`); a borrowing slot is never registered, as the compiler
registers drop-flagged slots only. A call loads each `sink` argument into
its register ahead of the call (`loadsR`), sinks them at the call
(`sinksR`), then runs its panic point, the result's operations on the
binding or through the register `rv x` (`resOpsO`) and its registration if
the callee hands back an owned value (`resJ`), then the rest and the drop
of `x`. `SK.Calls` asks that `own` agree with the body (a new value owns, an
expression's does not, a variable's is its source's, a call's result is the
callee's) and that a call's registers are distinct. The index `o` says how
the way ends: `none` normally, `some n` by an exit that leaves `n` blocks
around `s` besides the innermost, after the ends of the scopes inside `s`
that it leaves. A block ends normally when its body does, or when its body
exits it (`LowK.blockX0`). A `loop` never ends normally: each way through
it is rounds that end normally and a last one that exits
(`LowK.loopRound`, `LowK.loopX`). An assignment into an owning slot drops what the
slot held and moves the owner in; into a borrowing one it changes no slot's
block or flag.

`stepK_low` is the step of the caller's simulation. Off a call, a step runs
a prefix of a way through the body, as `stepC_low` does, with the registers
untouched (`tie_lift`). At a call it runs the hand-overs and leaves the frame
related to the call's start (`letcall_frameR`, `midCall_start`). While the
call runs, it runs nothing, and `MidCall` carries the caller's slots
(`midCall_stepK`), unless the call unwinds, at which step the body is lost
(`Lost`). At the call's end it runs the panic point and the result's operations
(`midCall_end_res`, `resOpsO_run`); the loads run ahead of the sinks
(`sinkOpsR_split`). `RelK` carries `OwnAgree`: each slot in scope has the own
bit `own` gives it, set at its binding, kept by a call (`KO`), so the scope's
end takes the path `own` names. The panic point is safe by the journal itself:
`RelK` carries `JReg`: a caller slot is registered exactly when its own
bit is set (`OwnBit`), so every slot that owns a value is, and the drain
releases every live block
(`tie_panicPt`), and a binding's `jpush` never finds its slot registered
already (`tie_jpush`).

An exit cannot reach into a call in flight or a destructor frame: `SK.WF`
asks their inside to be `exitFree` (D/ExitFree.lean), which every step
keeps (`Step.exitFree`). An exit that leaves a block ends the block's way
with the ends of the scopes it leaves (`SK.exitAt`).

At the call's end `x` owns a value exactly when the callee's result is
owned: `RelK` tracks `x` through the call (`XInv`, D/CallRes.lean;
AGORA-1124's `call_res_owns`).

A reap (A2's `Step.reap`, which runs an orphan's destructor) may step any
source code. Off a call it puts a destructor frame in flight (`reap_low`):
the caller's frame runs nothing, each caller slot is covered on the frame
(`DtRun`), and the frame closes when it returns (`close_ko`); one that
unwinds leaves the body lost (`Lost`). A call's inside and a destructor frame
close at the step they return, so no reap can come between their end and
the caller's next operation. The step takes no premise about orphans.

`stepsK0_low` chains the step over a run without the sweep (`Steps0`), and
`stepsK_low` over a run with it (`A2.Steps`), whose settling reaps each
orphan as a step of its own (`settleK`). Both cover a run that ends
normally, at `skip`; a run that panics is not one of them.
-/

namespace D.Tie

open A2 A3


/-- The element an edit takes in owns nothing. -/
def _root_.A2.Edit.Lends (own : Var → Bool) : Edit → Prop
  | .push y => own y = false
  | .trunc _ => True
  | .set _ y => own y = false

/-- **The step a body is lost at.** Its next step leaves, of what the body runs
    next, only a panic to raise, and what the run does from there is unwinding:

    * `call`: a callee's frames, in the scope of the binding `x` of its result,
      end with a panic one of them caught (`Unw`). They are no code of the
      body's: they name none of its slots `S` but `x`, and the borrows an
      `inout` argument is written back to, whose scopes are not among them;
    * `reap`: a destructor a reap put there ends so; it names no slot of `S`;
    * `own`: a destructor frame of the body's catches a panic its inside raises
      in this step.

    A body that is only bound to panic later (`DeadX`) is not lost. -/
inductive Lost (P : Prog) (S : List Var) (m : Mem) : Stmt → Stmt → Prop
  | call {x : Var} {w : Option (List Var × Var)} {c c' k : Stmt} {m' : Mem} : InCall c →
      Step P m c (.ok m' c') →
      (∀ y ∈ S, y ≠ x → y ∉ c.nmx ∨ BorSl (m.st y) ∧ y ∉ c.spine) → Unw c' →
      Lost P S m (.scope x (.seq (callWrap w c) k)) (.scope x (.seq (callWrap w c') k))
  | reap {c c' : Stmt} {m' : Mem} : InCall c → Step P m c (.ok m' c') →
      (∀ y ∈ S, y ∉ c.nmx) → Unw c' → Lost P S m c c'
  | own {x : Var} {f : Nat} {b : Stmt} {m1 : Mem} : Step P m b (.panic m1) →
      Lost P S m (.scopeD x f b) (.seq (.scopeD x f .skip) .panic)
  | seqL {a a' : Stmt} (b : Stmt) : Lost P S m a a' → Lost P S m (.seq a b) (.seq a' b)
  | scope {a a' : Stmt} (x : Var) : Lost P S m a a' → Lost P S m (.scope x a) (.scope x a')
  | rbind {a a' : Stmt} (p : Var) : Lost P S m a a' → Lost P S m (.rbind p a) (.rbind p a')
  | frozen {a a' : Stmt} (z io : List Var) : Lost P S m a a' →
      Lost P S m (.frozen z io a) (.frozen z io a')
  | scopeD {a a' : Stmt} (x : Var) (f : Nat) : Lost P S m a a' →
      Lost P S m (.scopeD x f a) (.scopeD x f a')
  | block {a a' : Stmt} : Lost P S m a a' → Lost P S m (.block a) (.block a')

/-- A lost body never ends normally. -/
theorem Lost.dead {P : Prog} {S : List Var} {m : Mem} {s s' : Stmt} (h : Lost P S m s s') :
    DeadX s' := by
  induction h with
  | @call _ w _ _ _ _ _ _ _ hu =>
    cases w with
    | none => exact .scope _ (.seqL _ hu.deadX)
    | some _ => exact .scope _ (.seqL _ (.frozen _ _ (.rbind _ hu.deadX)))
  | reap _ _ _ hu => exact hu.deadX
  | own _ => exact .seqR rfl .panic
  | seqL _ _ ih => exact .seqL _ ih
  | scope _ _ ih => exact .scope _ ih
  | rbind _ _ ih => exact .rbind _ ih
  | frozen _ _ _ ih => exact .frozen _ _ ih
  | scopeD _ _ _ ih => exact .scopeD _ _ ih
  | block _ ih => exact .block ih

/-- A run whose steps each end with the marking sweep: a run of `Steps`, and
    the settling between its steps (`Settle`), step by step. -/
inductive Go (P : Prog) : Mem → Stmt → Mem → Stmt → Prop
  | refl {m : Mem} {s : Stmt} : Go P m s m s
  | step {m m1 m2 : Mem} {s s1 s2 : Stmt} :
      Step P m s (.ok m1 s1) → Go P m1.sweepD s1 m2 s2 → Go P m s m2 s2

theorem Go.trans {P : Prog} {m m1 m2 : Mem} {s s1 s2 : Stmt} (h : Go P m s m1 s1)
    (h2 : Go P m1 s1 m2 s2) : Go P m s m2 s2 := by
  induction h with
  | refl => exact h2
  | step hst _ ih => exact .step hst (ih h2)

theorem Go.of_settle {P : Prog} {m m' : Mem} {s s' : Stmt} (h : Settle P m s m' s') :
    Go P m s m' s' := by
  induction h with
  | done _ => exact .refl
  | reap hst _ _ ih => exact .step hst ih

theorem Go.of_steps {P : Prog} {m m' : Mem} {s s' : Stmt} (h : Steps P m s (.ok m' s')) :
    Go P m s m' s' := by
  generalize hR : (Res.ok m' s') = R at h
  induction h with
  | refl => cases hR; exact .refl
  | step hst hset _ ih => exact .step hst ((Go.of_settle hset).trans (ih hR))
  | panic => cases hR

theorem DeadX.go {P : Prog} {m m' : Mem} {s s' : Stmt} (h : Go P m s m' s') (hd : DeadX s) :
    DeadX s' := by
  induction h with
  | refl => exact hd
  | step hst _ ih => exact ih (hd.step hst)

/-- **The run from `s` to `s'` unwinds a panic**: at one of its steps the body
    was lost (`Lost`). -/
def Unwinds (P : Prog) (S : List Var) (m : Mem) (s : Stmt) (m' : Mem) (s' : Stmt) : Prop :=
  ∃ m1 s1 m2 s2, Go P m s m1 s1 ∧ Step P m1 s1 (.ok m2 s2) ∧ Lost P S m1 s1 s2 ∧
    Go P m2.sweepD s2 m' s'

theorem Unwinds.dead {P : Prog} {S : List Var} {m m' : Mem} {s s' : Stmt}
    (h : Unwinds P S m s m' s') : DeadX s' := by
  obtain ⟨_, _, _, _, _, _, hl, hg⟩ := h
  exact hl.dead.go hg

theorem Unwinds.after {P : Prog} {S : List Var} {m m1 m' : Mem} {s s1 s' : Stmt}
    (hg : Go P m s m1 s1) (h : Unwinds P S m1 s1 m' s') : Unwinds P S m s m' s' := by
  obtain ⟨m2, s2, m3, s3, h1, h2, h3, h4⟩ := h
  exact ⟨m2, s2, m3, s3, hg.trans h1, h2, h3, h4⟩

/-- A call or a destructor is in flight only where execution is, and a
    destructor in flight is not source code. No exit reaches into either
    (`exitFree`). -/
def SK.WF : SK → Prop
  | .seq a b => a.WF ∧ b.noMid
  | .scope _ s => s.WF
  | .rbind _ s => s.WF
  | .block s => s.WF
  | .mid _ _ _ _ c k => exitFree c = true ∧ k.noMid
  | .wrapEnd _ _ b => b.WF
  | .dtor _ c k => c.src = false ∧ exitFree c = true ∧ k.noMid
  | .skip => True
  | .letNew _ _ s => s.noMid
  | .letUndef _ _ s => s.noMid
  | .letExpr _ _ s => s.noMid
  | .letLend _ _ s => s.noMid
  | .letMake _ _ s => s.noMid
  | .letVar _ _ s => s.noMid
  | .ite _ a b => a.noMid ∧ b.noMid
  | .while _ s => s.noMid
  | .letcall _ _ _ _ k => k.noMid
  | .callc _ _ _ _ _ _ k => k.noMid
  | .exit _ => True
  | .assignExpr _ _ => True
  | .assignVar _ _ => True
  | .loop s => s.noMid
  | .push _ _ => True
  | .free _ _ => True
  | .edit _ _ _ => True
  | .letChanNew _ _ _ _ _ s => s.noMid
  | .chanNewMid _ _ _ _ _ _ _ c s =>
      (∀ d ∈ c, exitFree d = true) ∧ s.noMid
  | .letChanSend _ _ _ s => s.noMid
  | .letChanRecv _ _ _ s => s.noMid
  | .letChanClose _ _ s => s.noMid
  | .letdMake _ _ _ s => s.noMid
  | .letdVar _ _ _ s => s.noMid
  | .scopeD _ _ s => s.WF
  | .dtorEnd _ _ c => exitFree c.stmt = true
  | .panic => True

/-- A wrapper adds no exit: `frozen` has none. -/
theorem callWrap_exitFree {c : Stmt} : ∀ (w : Option (List Var × Var)), exitFree c = true →
    exitFree (callWrap w c) = true
  | none, h => h
  | some _, _ => rfl

theorem SK.WF.of_noMid {s : SK} (h : s.noMid) : s.WF := by
  induction s with
  | seq _ _ iha _ => exact ⟨iha h.1, h.2⟩
  | scope _ _ ih => exact ih h
  | scopeD _ _ _ ih => exact ih h
  | rbind _ _ ih => exact ih h
  | block _ ih => exact ih h
  | mid => exact h.elim
  | wrapEnd => exact h.elim
  | dtor => exact h.elim
  | chanNewMid => exact h.elim
  | dtorEnd => exact h.elim
  | _ => exact h

/-- Each call names a function of `P` and a register per argument, among `R`,
    the registers distinct; each `sink` argument and each `inout` argument in
    `S` is drop-flagged (`own`); each binding's own bit is the one `own` gives
    it; and `hl` tracks variables known to hold heapless-element channels. -/
def SK.CallsHl (P : Prog) (S R : List Var) (own : Var → Bool) (hl : List Var) : SK → Prop
  | .skip => True
  | .seq a b => a.CallsHl P S R own hl ∧ b.CallsHl P S R own hl ∧ ∀ v ∈ a.hlVars, v ∉ b.vars
  | .letNew x _ s => own x = true ∧ x ∉ hl ∧ s.CallsHl P S R own hl
  | .letUndef x _ s => own x = true ∧ x ∉ hl ∧ s.CallsHl P S R own hl
  | .letExpr x _ s => own x = false ∧ x ∉ hl ∧ s.CallsHl P S R own hl
  | .letLend x _ s => own x = false ∧ x ∉ hl ∧ s.CallsHl P S R own hl
  | .letMake x mk s => own x = false ∧ x ∉ hl ∧ (∀ y ∈ mk.args, own y = false) ∧ s.CallsHl P S R own hl
  | .letVar x y s => own x = own y ∧ x ∉ hl ∧ s.CallsHl P S R own hl
  | .scope _ s => s.CallsHl P S R own hl
  | .rbind _ s => s.CallsHl P S R own hl
  | .ite _ a b => a.CallsHl P S R own hl ∧ b.CallsHl P S R own hl
  -- Heapless channels created inside a loop body are intentionally unsupported
  -- (`s.hlVars` disjoint from `s.vars`, mirrored in `tv_embed.nu`) so `hl`
  -- grows monotonically across steps.
  | .while _ s => s.CallsHl P S R own hl ∧ ∀ v ∈ s.hlVars, v ∉ s.vars
  | .letcall x f args rs k =>
      x ∉ hl ∧
      (∃ fn, P[f]? = some fn ∧
        -- a heapless result may go unflagged, whatever the callee gives it
        -- (AGORA-1255)
        (own x = fn.resOwn ∨ (own x = false ∧ fn.resTy.isHeapless = true)) ∧
        (∀ a ∈ sinkArgs fn.params args, own a = true) ∧
        (∀ a ∈ inoutArgsK fn.params args, (a ∈ S → own a = true) ∧ a ∉ hl) ∧
        -- (AGORA-1528: a channel no block tracks is no argument written back)
        (∀ p ∈ fn.thruBk, ∀ a, args[p]? = some a → a ∉ hl)) ∧
      rs.length = args.length ∧ rs.Nodup ∧ (∀ r ∈ rs, r ∈ R) ∧ k.CallsHl P S R own hl
  | .callc x _ _ σ zs rs k =>
      x ∉ hl ∧
      (∃ sig, P[σ]? = some sig ∧ own x = sig.resOwn ∧
        (∀ a ∈ sinkArgs sig.params.tail zs, own a = true) ∧
        (∀ a ∈ inoutArgsK sig.params.tail zs, (a ∈ S → own a = true) ∧ a ∉ hl)) ∧
      rs.length = zs.length ∧ rs.Nodup ∧ (∀ r ∈ rs, r ∈ R) ∧ k.CallsHl P S R own hl
  | .mid x fn _ w _ k =>
      (own x = fn.resOwn ∨ (own x = false ∧ fn.resTy.isHeapless = true)) ∧ x ∉ hl ∧
      k.CallsHl P S R own hl ∧
      -- a closure call's receiver binding is the call's own fresh slot
      (∀ hd q, w = some (hd, q) → q ∉ S)
  -- a closure call's receiver binding is the call's own fresh slot
  | .wrapEnd _ rb b => (∀ q, rb = some q → q ∉ S) ∧ b.CallsHl P S R own hl
  | .dtor _ _ k => k.CallsHl P S R own hl
  | .block s => s.CallsHl P S R own hl
  | .exit _ => True
  | .assignExpr x _ => own x = false ∧ x ∉ hl
  | .assignVar x y => x ≠ y ∧ own x = own y ∧ x ∉ hl
  | .loop s => s.CallsHl P S R own hl ∧ ∀ v ∈ s.hlVars, v ∉ s.vars
  -- the element owns no heap addresses: either borrowed or heapless owned
  | .push _ y => own y = false
  -- the slot freed owns its `Vec`; its block goes through a register
  | .free x r => own x = true ∧ r ∈ R
  | .edit _ _ e => e.Lends own
  | .letChanNew q k p x el s =>
      q ≠ k ∧ q ≠ p ∧ q ≠ x ∧ k ≠ p ∧ k ≠ x ∧ p ≠ x ∧
      q ∉ hl ∧ k ∉ hl ∧ p ∉ hl ∧ x ∉ hl ∧
      own q = false ∧ own k = false ∧ own p = false ∧ own x = true ∧
      s.CallsHl P S R own (if el.isHeapless then x :: hl else hl)
  | .chanNewMid _ q k p x el _ _ s =>
      q ≠ k ∧ q ≠ p ∧ q ≠ x ∧ k ≠ p ∧ k ≠ x ∧ p ≠ x ∧
      q ∉ hl ∧ k ∉ hl ∧ p ∉ hl ∧ x ∉ hl ∧
      own q = false ∧ own k = false ∧ own p = false ∧ own x = true ∧
      s.CallsHl P S R own (if el.isHeapless then x :: hl else hl)
  | .letChanSend x _ y s => own x = false ∧ own y = false ∧ x ∉ hl ∧ s.CallsHl P S R own hl
  | .letChanRecv x _ a s => (own x = true ∨ a ∈ hl) ∧ x ∉ hl ∧ s.CallsHl P S R own hl
  | .letChanClose x _ s => own x = false ∧ x ∉ hl ∧ s.CallsHl P S R own hl
  | .letdMake x _ mk s => x ∉ hl ∧ (∀ y ∈ mk.args, own y = false) ∧ s.CallsHl P S R own hl
  | .letdVar x _ y s => (own y = false ∨ own x = true) ∧ x ∉ hl ∧ s.CallsHl P S R own hl
  | .scopeD _ _ s => s.CallsHl P S R own hl
  | .dtorEnd _ _ _ => True
  | .panic => True

/-- `SK.Calls`: `SK.CallsHl` starting with no heapless-channel assumptions. -/
abbrev SK.Calls (P : Prog) (S R : List Var) (own : Var → Bool) (s : SK) : Prop :=
  s.CallsHl P S R own []

private theorem contains_eq_false_iff {l : List Var} {x : Var} :
    l.contains x = false ↔ x ∉ l := by
  simp

theorem SK.callsHlB_sound {P : Prog} {S R : List Var} {own : Var → Bool} :
    ∀ {s : SK} {hl : List Var}, s.callsHlB P S R own hl = true → s.CallsHl P S R own hl := by
  intro s
  induction s with
  | skip => intro _ _; trivial
  | seq a b iha ihb =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, List.all_eq_true, Bool.not_eq_true',
      contains_eq_false_iff] at h
    exact ⟨iha h.1.1, ihb h.1.2, h.2⟩
  | letNew x _ s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.not_eq_true', contains_eq_false_iff] at h
    exact ⟨h.1.1, h.1.2, ih h.2⟩
  | letUndef x _ s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.not_eq_true', contains_eq_false_iff] at h
    exact ⟨h.1.1, h.1.2, ih h.2⟩
  | letExpr x _ s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.not_eq_true', contains_eq_false_iff] at h
    exact ⟨h.1.1, h.1.2, ih h.2⟩
  | letLend x _ s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.not_eq_true', contains_eq_false_iff] at h
    exact ⟨h.1.1, h.1.2, ih h.2⟩
  | letMake x mk s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.not_eq_true', contains_eq_false_iff, List.all_eq_true] at h
    exact ⟨h.1.1.1, h.1.1.2, h.1.2, ih h.2⟩
  | letVar x y s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, beq_iff_eq, Bool.not_eq_true', contains_eq_false_iff] at h
    exact ⟨h.1.1, h.1.2, ih h.2⟩
  | scope _ s ih => intro hl h; exact ih h
  | rbind _ s ih => intro hl h; exact ih h
  | ite _ a b iha ihb =>
    intro hl h; simp only [SK.callsHlB, Bool.and_eq_true] at h; exact ⟨iha h.1, ihb h.2⟩
  | «while» _ s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, List.all_eq_true, Bool.not_eq_true',
      contains_eq_false_iff] at h
    exact ⟨ih h.1, h.2⟩
  | letcall x f args rs k ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq, List.all_eq_true,
      Bool.not_eq_true', contains_eq_false_iff, List.contains_iff_mem] at h
    obtain ⟨⟨⟨⟨⟨hxhl, hf⟩, hlen⟩, hn⟩, hr⟩, hk⟩ := h
    refine ⟨hxhl, ?_, hlen, hn, hr, ih hk⟩
    cases hP : P[f]? with
    | none => rw [hP] at hf; cases hf
    | some fn =>
      rw [hP] at hf
      simp only [Bool.and_eq_true, beq_iff_eq, List.all_eq_true, Bool.or_eq_true,
        Bool.not_eq_true', contains_eq_false_iff] at hf
      refine ⟨fn, rfl, hf.1.1.1, hf.1.1.2, fun a ha => ⟨fun haS => ?_, (hf.1.2 a ha).2⟩,
        fun p hp a ha => by have := hf.2 p hp; rw [ha] at this; simpa using this⟩
      rcases (hf.1.2 a ha).1 with hno | ho
      · exact absurd haS hno
      · exact ho
  | callc x c j σ zs rs k ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq, List.all_eq_true,
      Bool.not_eq_true', contains_eq_false_iff, List.contains_iff_mem] at h
    obtain ⟨⟨⟨⟨⟨hxhl, hf⟩, hlen⟩, hn⟩, hr⟩, hk⟩ := h
    refine ⟨hxhl, ?_, hlen, hn, hr, ih hk⟩
    cases hP : P[σ]? with
    | none => rw [hP] at hf; cases hf
    | some sig =>
      rw [hP] at hf
      simp only [Bool.and_eq_true, beq_iff_eq, List.all_eq_true, Bool.or_eq_true,
        Bool.not_eq_true', contains_eq_false_iff] at hf
      refine ⟨sig, rfl, hf.1.1, hf.1.2, fun a ha => ⟨fun haS => ?_, (hf.2 a ha).2⟩⟩
      rcases (hf.2 a ha).1 with hno | ho
      · exact absurd haS hno
      · exact ho
  | mid x fn _ w _ k ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, Bool.not_eq_true',
      contains_eq_false_iff] at h
    refine ⟨h.1.1.1, h.1.1.2, ih h.1.2, fun hd q hw => ?_⟩
    subst hw
    simp only [Bool.not_eq_true', contains_eq_false_iff] at h
    exact h.2
  | wrapEnd _ rb b ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true] at h
    refine ⟨fun q hq => ?_, ih h.2⟩
    subst hq
    simp only [Bool.not_eq_true', contains_eq_false_iff] at h
    exact h.1
  | dtor _ _ k ih => intro hl h; exact ih h
  | block s ih => intro hl h; exact ih h
  | exit _ => intro _ _; trivial
  | assignExpr x _ =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.not_eq_true', contains_eq_false_iff] at h
    exact h
  | assignVar x y =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, bne_iff_ne, beq_iff_eq, Bool.not_eq_true',
      contains_eq_false_iff] at h
    exact ⟨h.1.1, h.1.2, h.2⟩
  | loop s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, List.all_eq_true, Bool.not_eq_true',
      contains_eq_false_iff] at h
    exact ⟨ih h.1, h.2⟩
  | push _ y => intro _ h; simpa [SK.callsHlB, SK.CallsHl] using h
  | free x r => intro _ h; simpa [SK.callsHlB, SK.CallsHl] using h
  | edit _ _ e => intro _ h; cases e <;> simp_all [SK.callsHlB, SK.CallsHl, _root_.A2.Edit.Lends]
  | letChanNew q k p x el s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, bne_iff_ne, Bool.not_eq_true', contains_eq_false_iff] at h
    obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩, h10⟩, h11⟩, h12⟩, h13⟩, h14⟩, hs⟩ := h
    exact ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13, h14, ih hs⟩
  | chanNewMid _ q k p x el _ _ s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, bne_iff_ne, Bool.not_eq_true', contains_eq_false_iff] at h
    obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩, h10⟩, h11⟩, h12⟩, h13⟩, h14⟩, hs⟩ := h
    exact ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13, h14, ih hs⟩
  | letChanSend x _ y s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.not_eq_true', contains_eq_false_iff] at h
    exact ⟨h.1.1.1, h.1.1.2, h.1.2, ih h.2⟩
  | letChanRecv x _ a s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true',
      contains_eq_false_iff, List.contains_iff_mem] at h
    exact ⟨h.1.1, h.1.2, ih h.2⟩
  | letChanClose x _ s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.not_eq_true', contains_eq_false_iff] at h
    exact ⟨h.1.1, h.1.2, ih h.2⟩
  | letdMake x _ mk s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.not_eq_true', contains_eq_false_iff,
      List.all_eq_true] at h
    exact ⟨h.1.1, fun y hy => by simpa [Bool.not_eq_true'] using h.1.2 y hy, ih h.2⟩
  | letdVar x _ y s ih =>
    intro hl h
    simp only [SK.callsHlB, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true',
      contains_eq_false_iff] at h
    exact ⟨h.1.1, h.1.2, ih h.2⟩
  | scopeD _ _ s ih => intro hl h; exact ih h
  | dtorEnd _ _ _ => intro _ _; trivial
  | panic => intro _ _; trivial

theorem SK.callsB_sound {P : Prog} {S R : List Var} {own : Var → Bool}
    {s : SK} (h : s.callsB P S R own = true) : s.Calls P S R own :=
  SK.callsHlB_sound h

theorem inoutArgsK_sub {ps : List (PMode × Ty)} {args : List Var} {a : Var}
    (h : a ∈ inoutArgsK ps args) : a ∈ args := by
  induction ps generalizing args with
  | nil => cases h
  | cons p ps ih =>
    rcases p with ⟨pm, t⟩
    cases args with
    | nil => simp [inoutArgsK] at h
    | cons b bs =>
      cases pm with
      | inout _ =>
        simp only [inoutArgsK] at h
        rcases List.mem_cons.mp h with rfl | h
        · exact List.mem_cons_self
        · exact List.mem_cons_of_mem _ (ih h)
      | inp =>
        simp only [inoutArgsK] at h
        exact List.mem_cons_of_mem _ (ih h)
      | sink =>
        simp only [inoutArgsK] at h
        exact List.mem_cons_of_mem _ (ih h)

theorem SK.CallsHl.weaken {P : Prog} {S R : List Var} {own : Var → Bool} :
    ∀ {s : SK} {hl hl2 : List Var}, s.CallsHl P S R own hl →
      (∀ v ∈ hl, v ∈ hl2) → (∀ v ∈ hl2, v ∈ hl ∨ v ∉ s.vars) →
      s.CallsHl P S R own hl2 := by
  intro s
  induction s with
  | skip | exit _ | push _ _ | free _ _ | edit _ _ _ | panic =>
    intro _ _ h _ _; exact h
  | seq a b iha ihb =>
    intro hl hl2 ⟨ha, hb, hdis⟩ hsub hnew
    exact ⟨iha ha hsub (fun v hv => (hnew v hv).imp id fun hnv hv' => hnv (List.mem_append_left _ hv')),
      ihb hb hsub (fun v hv => (hnew v hv).imp id fun hnv hv' => hnv (List.mem_append_right _ hv')), hdis⟩
  | letNew x _ s ih | letUndef x _ s ih | letExpr x _ s ih | letLend x _ s ih =>
    intro hl hl2 ⟨h1, hxh, hs⟩ hsub hnew
    refine ⟨h1, fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self,
      ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' => hnv (List.mem_cons_of_mem _ hv'))⟩
  | letChanClose x _ s ih =>
    intro hl hl2 ⟨h1, hxh, hs⟩ hsub hnew
    refine ⟨h1, fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self,
      ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' =>
        hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hv')))⟩
  | letMake x mk s ih =>
    intro hl hl2 ⟨h1, hxh, hm, hs⟩ hsub hnew
    refine ⟨h1, fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self, hm,
      ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' =>
        hnv (List.mem_cons_of_mem _ (List.mem_append_right _ hv')))⟩
  | letVar x y s ih =>
    intro hl hl2 ⟨h1, hxh, hs⟩ hsub hnew
    refine ⟨h1, fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self,
      ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' =>
        hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hv')))⟩
  | scope _ s ih | rbind _ s ih =>
    intro hl hl2 hs hsub hnew
    exact ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' => hnv (List.mem_cons_of_mem _ hv'))
  | ite _ a b iha ihb =>
    intro hl hl2 ⟨ha, hb⟩ hsub hnew
    exact ⟨iha ha hsub (fun v hv => (hnew v hv).imp id fun hnv hv' => hnv (List.mem_append_left _ hv')),
      ihb hb hsub (fun v hv => (hnew v hv).imp id fun hnv hv' => hnv (List.mem_append_right _ hv'))⟩
  | «while» _ s ih | loop s ih =>
    intro hl hl2 ⟨hs, hdis⟩ hsub hnew
    exact ⟨ih hs hsub hnew, hdis⟩
  | letcall x f args rs k ih =>
    intro hl hl2 ⟨hxh, ⟨fn, hf, hro, hsk, hio, hbk⟩, hlen, hnd, hrR, hk⟩ hsub hnew
    refine ⟨fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self,
      ⟨fn, hf, hro, hsk, fun a ha => ⟨(hio a ha).1, fun h2 => (hnew a h2).elim (hio a ha).2 fun hnv =>
        hnv (List.mem_cons_of_mem _ (List.mem_append_left _ (inoutArgsK_sub ha)))⟩,
        fun p hp a ha h2 => (hnew a h2).elim (hbk p hp a ha) fun hnv =>
          hnv (List.mem_cons_of_mem _ (List.mem_append_left _ (List.mem_of_getElem? ha)))⟩,
      hlen, hnd, hrR,
      ih hk hsub (fun v hv => (hnew v hv).imp id fun hnv hv' =>
        hnv (List.mem_cons_of_mem _ (List.mem_append_right _ hv')))⟩
  | callc x c j σ zs rs k ih =>
    intro hl hl2 ⟨hxh, ⟨sig, hf, hro, hsk, hio⟩, hlen, hnd, hrR, hk⟩ hsub hnew
    refine ⟨fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self,
      ⟨sig, hf, hro, hsk, fun a ha => ⟨(hio a ha).1, fun h2 => (hnew a h2).elim (hio a ha).2 fun hnv =>
        hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_left _ (inoutArgsK_sub ha))))⟩⟩,
      hlen, hnd, hrR,
      ih hk hsub (fun v hv => (hnew v hv).imp id fun hnv hv' =>
        hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_right _ hv'))))⟩
  | wrapEnd _ _ b ih =>
    intro hl hl2 ⟨hq, hb⟩ hsub hnew
    exact ⟨hq, ih hb hsub hnew⟩
  | mid x fn _ _ _ k ih =>
    intro hl hl2 ⟨h1, hxh, hk, hrc⟩ hsub hnew
    refine ⟨h1, fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self,
      ih hk hsub (fun v hv => (hnew v hv).imp id fun hnv hv' => hnv (List.mem_cons_of_mem _ hv')), hrc⟩
  | dtor _ _ k ih | block k ih =>
    intro hl hl2 hk hsub hnew; exact ih hk hsub hnew
  | assignExpr x _ =>
    intro hl hl2 ⟨h1, hxh⟩ _ hnew
    exact ⟨h1, fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self⟩
  | assignVar x y =>
    intro hl hl2 ⟨h1, h2, hxh⟩ _ hnew
    exact ⟨h1, h2, fun h3 => (hnew x h3).elim hxh fun hnv => hnv List.mem_cons_self⟩
  | letChanNew q k p x el s ih | chanNewMid _ q k p x el _ _ s ih =>
    intro hl hl2 ⟨h1, h2, h3, h4, h5, h6, hq, hk, hp, hx, hoq, hok, hop, hox, hs⟩ hsub hnew
    refine ⟨h1, h2, h3, h4, h5, h6,
      fun h => (hnew q h).elim hq fun hnv => hnv List.mem_cons_self,
      fun h => (hnew k h).elim hk fun hnv => hnv (List.mem_cons_of_mem _ List.mem_cons_self),
      fun h => (hnew p h).elim hp fun hnv => hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self)),
      fun h => (hnew x h).elim hx fun hnv => hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))),
      hoq, hok, hop, hox, ?_⟩
    by_cases hel : el.isHeapless = true
    · simp only [hel, ite_true] at hs ⊢
      exact ih hs (fun v hv => (List.mem_cons.mp hv).elim (fun e => e ▸ List.mem_cons_self)
        (fun hm => List.mem_cons_of_mem _ (hsub v hm)))
        (fun v hv => (List.mem_cons.mp hv).elim (fun e => .inl (e ▸ List.mem_cons_self))
          (fun hm => (hnew v hm).imp (List.mem_cons_of_mem _) (fun hnv hv' =>
            hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hv')))))))
    · simp only [hel] at hs ⊢
      exact ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' =>
        hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hv')))))
  | letChanSend x a y s ih =>
    intro hl hl2 ⟨h1, h2, hxh, hs⟩ hsub hnew
    refine ⟨h1, h2, fun h3 => (hnew x h3).elim hxh fun hnv => hnv List.mem_cons_self,
      ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' =>
        hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hv'))))⟩
  | letChanRecv x _ a s ih =>
    intro hl hl2 ⟨h1, hxh, hs⟩ hsub hnew
    refine ⟨h1.imp id (hsub a), fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self,
      ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' =>
        hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hv')))⟩
  | letdMake x _ mk s ih =>
    intro hl hl2 ⟨hxh, hm, hs⟩ hsub hnew
    refine ⟨fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self, hm,
      ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' =>
        hnv (List.mem_cons_of_mem _ (List.mem_append_right _ hv')))⟩
  | letdVar x _ y s ih =>
    intro hl hl2 ⟨h1, hxh, hs⟩ hsub hnew
    refine ⟨h1, fun h2 => (hnew x h2).elim hxh fun hnv => hnv List.mem_cons_self,
      ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' =>
        hnv (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hv')))⟩
  | scopeD _ _ s ih =>
    intro hl hl2 hs hsub hnew
    exact ih hs hsub (fun v hv => (hnew v hv).imp id fun hnv hv' => hnv (List.mem_cons_of_mem _ hv'))
  | dtorEnd _ _ _ => intro _ _ _ _ _; trivial

/-- A new value owns; a call's registers are among `R`; a call names a
    function of the program. -/
example : (SK.letNew 0 (.vec .int) .skip).callsB [] [] [] (fun _ => true) = true := by decide
example : (SK.letNew 0 (.vec .int) .skip).callsB [] [] [] (fun _ => false) = false := by decide
example : (SK.letcall 0 0 [1] [5] .skip).callsB [] [] [5] (fun _ => false) = false := by decide

/-- The call in flight: its result binding, callee, start store and inside. -/
def SK.call? : SK → Option (Var × Fn × Mem × Stmt)
  | .seq a _ => a.call?
  | .scope _ s => s.call?
  | .scopeD _ _ s => s.call?
  | .rbind _ s => s.call?
  | .block s => s.call?
  | .mid x fn M _ c _ => some (x, fn, M, c)
  | .wrapEnd _ _ b => b.call?
  | _ => none

/-- The destructor in flight: the store it was reaped at and its frame. -/
def SK.dt? : SK → Option (Mem × Stmt)
  | .seq a _ => a.dt?
  | .scope _ s => s.dt?
  | .scopeD _ _ s => s.dt?
  | .rbind _ s => s.dt?
  | .block s => s.dt?
  | .dtor M c _ => some (M, c)
  | .wrapEnd _ _ b => b.dt?
  | _ => none

theorem SK.call?_of_noMid {s : SK} (h : s.noMid) : s.call? = none := by
  induction s with
  | seq _ _ iha _ => exact iha h.1
  | scope _ _ ih => exact ih h
  | scopeD _ _ _ ih => exact ih h
  | rbind _ _ ih => exact ih h
  | block _ ih => exact ih h
  | mid => exact h.elim
  | wrapEnd => exact h.elim
  | _ => rfl

theorem SK.dt?_of_noMid {s : SK} (h : s.noMid) : s.dt? = none := by
  induction s with
  | seq _ _ iha _ => exact iha h.1
  | scope _ _ ih => exact ih h
  | scopeD _ _ _ ih => exact ih h
  | rbind _ _ ih => exact ih h
  | block _ ih => exact ih h
  | dtor => exact h.elim
  | wrapEnd => exact h.elim
  | _ => rfl

/-- The `chan_new` in flight: stage (1/2/3), queue/flag/pair/channel vars,
    element type, and the snapshot store before the queue was allocated. -/
def SK.cn? : SK → Option (Nat × Var × Var × Var × Var × Ty × Mem × List Stmt)
  | .seq a _ => a.cn?
  | .scope _ s => s.cn?
  | .scopeD _ _ s => s.cn?
  | .rbind _ s => s.cn?
  | .block s => s.cn?
  | .chanNewMid stg q k p x el M c _ => some (stg, q, k, p, x, el, M, c)
  | .wrapEnd _ _ b => b.cn?
  | _ => none

theorem SK.cn?_of_noMid {s : SK} (h : s.noMid) : s.cn? = none := by
  induction s with
  | seq _ _ iha _ => exact iha h.1
  | scope _ _ ih => exact ih h
  | scopeD _ _ _ ih => exact ih h
  | rbind _ _ ih => exact ih h
  | block _ ih => exact ih h
  | chanNewMid => exact h.elim
  | wrapEnd => exact h.elim
  | _ => rfl

/-- The in-flight destructor cleanup of a `scopeD`: the variable being closed,
    the snapshot store before cleanup started, and the cleanup statement. -/
def SK.de? : SK → Option (Σ x : Var, Mem × DtorC x)
  | .seq a _ => a.de?
  | .scope _ s => s.de?
  | .scopeD _ _ s => s.de?
  | .rbind _ s => s.de?
  | .block s => s.de?
  | .dtorEnd x M c => some ⟨x, M, c⟩
  | .wrapEnd _ _ b => b.de?
  | _ => none

theorem SK.de?_of_noMid {s : SK} (h : s.noMid) : s.de? = none := by
  induction s with
  | seq _ _ iha _ => exact iha h.1
  | scope _ _ ih => exact ih h
  | scopeD _ _ _ ih => exact ih h
  | rbind _ _ ih => exact ih h
  | block _ ih => exact ih h
  | dtorEnd => exact h.elim
  | wrapEnd => exact h.elim
  | _ => rfl

theorem DtorC.src_false {x : Var} : ∀ c : DtorC x, c.stmt.src = false
  | .scope _ => rfl
  | .scopeD _ _ => rfl

/-- Source code has nothing in flight. -/
theorem SK.noMid_of_src : ∀ {s : SK}, s.WF → s.stmt.src = true → s.noMid := by
  intro s
  induction s with
  | seq a b iha _ =>
    intro h hs
    have hs : (a.stmt.src && b.stmt.src) = true := hs
    exact ⟨iha h.1 (Bool.and_eq_true_iff.mp hs).1, h.2⟩
  | scope => intro _ hs; exact (Bool.false_ne_true hs).elim
  | scopeD => intro _ hs; exact (Bool.false_ne_true hs).elim
  | rbind => intro _ hs; exact (Bool.false_ne_true hs).elim
  | mid => intro _ hs; exact (Bool.false_ne_true hs).elim
  | wrapEnd => intro _ hs; simp [SK.stmt, Stmt.src] at hs
  | dtor _ c k _ =>
    intro h hs
    have hs : (c.src && k.stmt.src) = true := hs
    rw [h.1] at hs; cases hs
  | chanNewMid stg _ _ _ _ _ _ _ _ =>
    intro _ hs
    cases stg with
    | zero => simp [SK.stmt, Stmt.src] at hs
    | succ n =>
      cases n with
      | zero => simp [SK.stmt, Stmt.src] at hs
      | succ n' => cases n' <;> simp [SK.stmt, Stmt.src] at hs
  | dtorEnd _ _ c => intro _ hs; rw [SK.stmt, c.src_false] at hs; cases hs
  | block _ ih => intro h hs; exact ih h hs
  | _ => intro h _; exact h

theorem SK.stmt_skip {s : SK} (h : s.stmt = .skip) : s = .skip := by
  cases s with
  | skip => rfl
  | chanNewMid stg =>
    cases stg with
    | zero => cases h
    | succ n =>
      cases n with
      | zero => cases h
      | succ n' => cases n' <;> cases h
  | dtorEnd _ _ c => cases c <;> cases h
  | _ => cases h


/-- How a way through a body ends: normally, by an exit that leaves `n`
    blocks around it besides the innermost, or not at all: a run stops
    part way. -/
inductive Ends where
  | fin
  | ex (n : Nat)
  | stop

/-- `p` is the journal operations of one way through `s`, in the ideal
    lowering's order (not yet the emitted graph's, AGORA-1130), with each binding's own bit the one `own` gives it (the
    compiler's drop flag). A way ends normally (`o = .fin`), or by an exit
    that leaves `n` blocks around `s` besides the innermost (`o = .ex n`),
    after the ends of the scopes inside `s` it leaves, innermost first; the rest of each sequence
    it is in does not run. An owning slot is registered in the panic journal
    as it comes into scope (`jpush x x`, its own flag) and forgotten as its
    scope ends (`jforget x`); a borrowing slot is neither. A call loads each
    `sink` argument into its register (`loadsR`), sinks them at the call
    (`sinksR`), then runs its panic point and its result's operations, on the
    binding or through the register `rv x` (`resOpsO`). An assignment to an
    owning slot drops what it holds, then moves the owner in; one to a
    borrowing slot changes no slot's block or flag.

    A way may also stop (`o = .stop`): in front of a statement that is
    about to run. It is the part of a way that a run has behind it there,
    whatever comes after, a panic or no end at all. No way stops with a call
    in flight, or at a scope's end. -/
inductive LowK (P : Prog) (own : Var → Bool) (rv : Var → Option Var) :
    SK → Ends → List D.JOp → Prop
  | skip : LowK P own rv .skip .fin []
  /-- a way stops in front of a statement ... -/
  | stopLetNew {x : Var} {t : Ty} {s : SK} : LowK P own rv (.letNew x t s) .stop []
  | stopLetUndef {x : Var} {t : Ty} {s : SK} : LowK P own rv (.letUndef x t s) .stop []
  | stopLetExpr {x : Var} {e : Expr} {s : SK} : LowK P own rv (.letExpr x e s) .stop []
  | stopLetLend {x : Var} {l : Lend} {s : SK} : LowK P own rv (.letLend x l s) .stop []
  | stopLetMake {x : Var} {mk : Make} {s : SK} : LowK P own rv (.letMake x mk s) .stop []
  | stopLetVar {x y : Var} {s : SK} : LowK P own rv (.letVar x y s) .stop []
  | stopIte {c : Expr} {a b : SK} : LowK P own rv (.ite c a b) .stop []
  | stopWhile {c : Expr} {s : SK} : LowK P own rv (.while c s) .stop []
  | stopLoop {s : SK} : LowK P own rv (.loop s) .stop []
  | stopLetcall {x : Var} {f : Nat} {args rs : List Var} {k : SK} : LowK P own rv (.letcall x f args rs k) .stop []
  | stopCallc {x c : Var} {j σ : Nat} {zs rs : List Var} {k : SK} : LowK P own rv (.callc x c j σ zs rs k) .stop []
  | stopExit {n : Nat} : LowK P own rv (.exit n) .stop []
  | stopPanic : LowK P own rv .panic .stop []
  | stopAssignExpr {x : Var} {e : Expr} : LowK P own rv (.assignExpr x e) .stop []
  | stopAssignVar {x y : Var} : LowK P own rv (.assignVar x y) .stop []
  | stopPush {x y : Var} : LowK P own rv (.push x y) .stop []
  | stopFree {x r : Var} : LowK P own rv (.free x r) .stop []
  | stopEdit {b : Bool} {x : Var} {e : Edit} : LowK P own rv (.edit b x e) .stop []
  | stopLetChanNew {q k p x : Var} {el : Ty} {s : SK} : LowK P own rv (.letChanNew q k p x el s) .stop []
  | stopLetChanSend {x a y : Var} {s : SK} : LowK P own rv (.letChanSend x a y s) .stop []
  | stopLetChanRecv {x : Var} {w : Bool} {a : Var} {s : SK} : LowK P own rv (.letChanRecv x w a s) .stop []
  | stopLetChanClose {x a : Var} {s : SK} : LowK P own rv (.letChanClose x a s) .stop []
  | stopLetdMake {x : Var} {f : Nat} {mk : Make} {s : SK} : LowK P own rv (.letdMake x f mk s) .stop []
  | stopLetdVar {x : Var} {f : Nat} {y : Var} {s : SK} : LowK P own rv (.letdVar x f y s) .stop []
  /-- ... inside the ones around it -/
  | seqS {a b : SK} {p : List D.JOp} : LowK P own rv a .stop p → LowK P own rv (.seq a b) .stop p
  | scopeS {x : Var} {s : SK} {p : List D.JOp} :
      LowK P own rv s .stop p → LowK P own rv (.scope x s) .stop p
  | scopeDS {x : Var} {f : Nat} {s : SK} {p : List D.JOp} :
      LowK P own rv s .stop p → LowK P own rv (.scopeD x f s) .stop p
  | rbindS {x : Var} {s : SK} {p : List D.JOp} :
      LowK P own rv s .stop p → LowK P own rv (.rbind x s) .stop p
  | whileS {c : Expr} {s : SK} {p : List D.JOp} :
      LowK P own rv s .stop p → LowK P own rv (.while c s) .stop p
  | loopS {s : SK} {p : List D.JOp} : LowK P own rv s .stop p → LowK P own rv (.loop s) .stop p
  | blockS {s : SK} {p : List D.JOp} : LowK P own rv s .stop p → LowK P own rv (.block s) .stop p
  | seq {a b : SK} {o : Ends} {p q : List D.JOp} :
      LowK P own rv a .fin p → LowK P own rv b o q → LowK P own rv (.seq a b) o (p ++ q)
  /-- an exit in the first part: the second does not run -/
  | seqX {a b : SK} {n : Nat} {p : List D.JOp} :
      LowK P own rv a (.ex n) p → LowK P own rv (.seq a b) (.ex n) p
  | letNew {x : Var} {t : Ty} {s : SK} {o : Ends} {q : List D.JOp} :
      LowK P own rv (.scope x s) o q → LowK P own rv (.letNew x t s) o (.new x :: .jpush x x :: q)
  /-- AGORA-1280: an owner declared before its value: registered, holding
      nothing -/
  | letUndef {x : Var} {t : Ty} {s : SK} {o : Ends} {q : List D.JOp} :
      LowK P own rv (.scope x s) o q → LowK P own rv (.letUndef x t s) o (.jpush x x :: q)
  | letExpr {x : Var} {e : Expr} {s : SK} {o : Ends} {q : List D.JOp} :
      LowK P own rv (.scope x s) o q → LowK P own rv (.letExpr x e s) o (.put x :: q)
  /-- a view: a borrowing slot, as an expression's -/
  | letLend {x : Var} {l : Lend} {s : SK} {o : Ends} {q : List D.JOp} :
      LowK P own rv (.scope x s) o q → LowK P own rv (.letLend x l s) o (.put x :: q)
  /-- a heapless compound value binding: no drop flag (`put x`) -/
  | letMake {x : Var} {mk : Make} {s : SK} {o : Ends} {q : List D.JOp} :
      LowK P own rv (.scope x s) o q → LowK P own rv (.letMake x mk s) o (.put x :: q)
  /-- a `let` that moves an owner in -/
  | letVar {x y : Var} {s : SK} {o : Ends} {q : List D.JOp} : own x = true →
      LowK P own rv (.scope x s) o q →
      LowK P own rv (.letVar x y s) o (.copy x y :: .off y :: .jpush x x :: q)
  /-- a `let` that copies a borrow -/
  | letVarB {x y : Var} {s : SK} {o : Ends} {q : List D.JOp} : own x = false →
      LowK P own rv (.scope x s) o q → LowK P own rv (.letVar x y s) o (.copy x y :: .off y :: q)
  /-- the end of an owning slot's scope, normally or on the way out of an exit -/
  | scope {x : Var} {s : SK} {o : Ends} {p : List D.JOp} : own x = true → o ≠ .stop →
      LowK P own rv s o p → LowK P own rv (.scope x s) o (p ++ [.jforget x, .drop x, .off x])
  /-- the end of a borrowing slot's scope -/
  | scopeB {x : Var} {s : SK} {o : Ends} {p : List D.JOp} : own x = false → o ≠ .stop →
      LowK P own rv s o p → LowK P own rv (.scope x s) o (p ++ [.drop x, .off x])
  /-- the end of an `in` parameter's scope, a borrowing slot's; no exit
      leaves it (A2 has none through it) -/
  | rbind {x : Var} {s : SK} {p : List D.JOp} : own x = false →
      LowK P own rv s .fin p → LowK P own rv (.rbind x s) .fin (p ++ [.drop x, .off x])
  /-- a branch's first arm, on a condition that may be true: on a literal,
      one not 0 (`Step.iteT` evaluates it) -/
  | iteT {c : Expr} {a b : SK} {o : Ends} {p : List D.JOp} : c.mayT = true →
      LowK P own rv a o p → LowK P own rv (.ite c a b) o p
  /-- …and its second, on one that may be false: on a literal, 0 -/
  | iteF {c : Expr} {a b : SK} {o : Ends} {p : List D.JOp} : c.mayF = true →
      LowK P own rv b o p → LowK P own rv (.ite c a b) o p
  | whileExit {c : Expr} {s : SK} : LowK P own rv (.while c s) .fin []
  | whileRound {c : Expr} {s : SK} {o : Ends} {p q : List D.JOp} :
      LowK P own rv s .fin p → LowK P own rv (.while c s) o q → LowK P own rv (.while c s) o (p ++ q)
  /-- an exit in a round -/
  | whileX {c : Expr} {s : SK} {n : Nat} {p : List D.JOp} :
      LowK P own rv s (.ex n) p → LowK P own rv (.while c s) (.ex n) p
  /-- a round of a loop with no condition, then the loop again: such a loop
      ends only by an exit in a round -/
  | loopRound {s : SK} {o : Ends} {p q : List D.JOp} :
      LowK P own rv s .fin p → LowK P own rv (.loop s) o q → LowK P own rv (.loop s) o (p ++ q)
  | loopX {s : SK} {n : Nat} {p : List D.JOp} :
      LowK P own rv s (.ex n) p → LowK P own rv (.loop s) (.ex n) p
  | letcall {x : Var} {f : Nat} {args rs : List Var} {k : SK} {fn : Fn} {o : Ends}
      {q : List D.JOp} :
      P[f]? = some fn → LowK P own rv (.scope x (.seq .skip k)) o q →
      LowK P own rv (.letcall x f args rs k) o
        (loadsR fn.params args rs ++ (sinksR fn.params args rs ++
          .panicPt :: (resOpsO rv (own x) x ++ (resJ (own x) x ++ q))))
  /-- a call through a closure package (AGORA-1248), keyed on its
      interface `P[σ]`: the `sink` arguments among `zs` are loaded and
      handed over as a direct call's are (the receiver is `inp`, a capture
      never `sink`), then the panic point and the result's operations -/
  | callc {x c : Var} {j σ : Nat} {zs rs : List Var} {k : SK} {sig : Fn} {o : Ends}
      {q : List D.JOp} :
      P[σ]? = some sig → LowK P own rv (.scope x (.seq .skip k)) o q →
      LowK P own rv (.callc x c j σ zs rs k) o
        (loadsR sig.params.tail zs rs ++ (sinksR sig.params.tail zs rs ++
          .panicPt :: (resOpsO rv sig.resOwn x ++ (resJ sig.resOwn x ++ q))))
  /-- a returned closure call's wrapper closing: nothing of its own -/
  | wrapEnd {hd : List Var} {rb : Option Var} {b : SK} {o : Ends} {q : List D.JOp} :
      LowK P own rv b o q → LowK P own rv (.wrapEnd hd rb b) o q
  | mid {x : Var} {fn : Fn} {M : Mem} {w : Option (List Var × Var)} {c : Stmt} {k : SK} {o : Ends} {q : List D.JOp} :
      LowK P own rv (.scope x (.seq .skip k)) o q →
      LowK P own rv (.mid x fn M w c k) o (.panicPt :: (resOpsO rv (own x) x ++ (resJ (own x) x ++ q)))
  | dtor {M : Mem} {c : Stmt} {k : SK} {o : Ends} {q : List D.JOp} :
      LowK P own rv k o q → LowK P own rv (.dtor M c k) o q
  /-- a block ends where its body does ... -/
  | block {s : SK} {p : List D.JOp} : LowK P own rv s .fin p → LowK P own rv (.block s) .fin p
  /-- ... or where an exit of it is taken ... -/
  | blockX0 {s : SK} {p : List D.JOp} : LowK P own rv s (.ex 0) p → LowK P own rv (.block s) .fin p
  /-- ... and an exit of a block around it leaves it too -/
  | blockX {s : SK} {n : Nat} {p : List D.JOp} :
      LowK P own rv s (.ex (n + 1)) p → LowK P own rv (.block s) (.ex n) p
  | exit {n : Nat} : LowK P own rv (.exit n) (.ex n) []
  /-- an expression's value into a borrowing slot -/
  | assignExpr {x : Var} {e : Expr} : LowK P own rv (.assignExpr x e) .fin []
  /-- an owner moved into an owning slot: what it held is dropped first -/
  | assignVar {x y : Var} : own x = true →
      LowK P own rv (.assignVar x y) .fin [.drop x, .off x, .copy x y, .off y]
  /-- a borrow copied into a borrowing slot -/
  | assignVarB {x y : Var} : own x = false → LowK P own rv (.assignVar x y) .fin []
  /-- a push of an element that owns nothing: the `Vec`'s block stays its
      owner's, only what it holds grows -/
  | push {x y : Var} : LowK P own rv (.push x y) .fin []
  /-- a free of an owning slot's `Vec`: its block is handed over through
      the register `r` and freed, and the slot owns nothing after it, as
      after a move out -/
  | free {x r : Var} : own x = true → LowK P own rv (.free x r) .fin (freeOps x r)
  | edit {b : Bool} {x : Var} {e : Edit} : LowK P own rv (.edit b x e) .fin []
  | letChanNew {q k p x : Var} {el : Ty} {s : SK} {o : Ends} {qs : List D.JOp} :
      LowK P own rv (.scope q (.scope k (.scope p (.scope x s)))) o qs →
      LowK P own rv (.letChanNew q k p x el s) o (.put q :: .put k :: .put p :: .new x :: .jpush x x :: qs)
  | chanNewMid {stg : Nat} {q k p x : Var} {el : Ty} {M : Mem} {c : List Stmt} {s : SK} {o : Ends} {qs : List D.JOp} :
      LowK P own rv (.scope q (.scope k (.scope p (.scope x s)))) o qs →
      LowK P own rv (.chanNewMid stg q k p x el M c s) o (.put q :: .put k :: .put p :: .new x :: .jpush x x :: qs)
  | letChanSend {x a y : Var} {s : SK} {o : Ends} {qs : List D.JOp} :
      LowK P own rv (.scope x s) o qs → LowK P own rv (.letChanSend x a y s) o (.put x :: qs)
  | letChanRecv {x : Var} {w : Bool} {a : Var} {s : SK} {o : Ends} {qs : List D.JOp} :
      LowK P own rv (.scope x s) o qs →
      LowK P own rv (.letChanRecv x w a s) o ((if own x then [.new x, .jpush x x] else [.put x]) ++ qs)
  | letChanClose {x a : Var} {s : SK} {o : Ends} {qs : List D.JOp} :
      LowK P own rv (.scope x s) o qs → LowK P own rv (.letChanClose x a s) o (.put x :: qs)
  | letdMake {x : Var} {f : Nat} {mk : Make} {s : SK} {o : Ends} {qs : List D.JOp} :
      LowK P own rv (.scopeD x f s) o qs →
      LowK P own rv (.letdMake x f mk s) o ((if own x then [.new x, .jpush x x] else [.put x]) ++ qs)
  | letdVar {x : Var} {f : Nat} {y : Var} {s : SK} {o : Ends} {qs : List D.JOp} :
      LowK P own rv (.scopeD x f s) o qs →
      LowK P own rv (.letdVar x f y s) o (dvarOps own x y ++ qs)
  | scopeD {x : Var} {f : Nat} {s : SK} {o : Ends} {qs : List D.JOp} :
      o ≠ .stop → LowK P own rv s o qs → LowK P own rv (.scopeD x f s) o (qs ++ endOps own x)
  | dtorEnd {x : Var} {M : Mem} {c : DtorC x} :
      LowK P own rv (.dtorEnd x M c) .fin (endOps own x)

/-- The slot `y` is an owning slot: its own bit is set, whether or not it
    holds a value now (an owner moved out keeps it). -/
def OwnBit (m : Mem) (y : Var) : Prop := ∃ v, m.st y = some ⟨true, v⟩

/-- `OwnBit` as a check. -/
def ownBitB (m : Mem) (y : Var) : Bool :=
  match m.st y with
  | some ⟨true, _⟩ => true
  | _ => false

theorem ownBitB_iff {m : Mem} {y : Var} : ownBitB m y = true ↔ OwnBit m y := by
  unfold ownBitB OwnBit
  split
  · rename_i v h; exact ⟨fun _ => ⟨v, h⟩, fun _ => rfl⟩
  · rename_i h
    exact ⟨fun e => (by cases e), fun ⟨v, hv⟩ => absurd hv (h v)⟩

/-- **The panic journal and drop flags against the store**: a slot of `S` is
    registered in the journal exactly when it is in scope and drop-flagged
    (`own y = true`), and its D drop flag is up exactly when it owns a value
    and is drop-flagged (`Owns m y ∧ own y = true`). -/
def JReg (own : Var → Bool) (S : List Var) (m : Mem) (st : D.JState) : Prop :=
  ∀ y ∈ S, (((m.st y).isSome ∧ own y = true) ↔ (y, y) ∈ st.jr) ∧
    (st.fr.flg y = true ↔ (Owns m y ∧ own y = true))

/-- `JReg` but for `x`, a call's result binding while the call runs. -/
def JRegX (own : Var → Bool) (S : List Var) (x : Var) (m : Mem) (st : D.JState) : Prop :=
  ∀ y ∈ S, y ≠ x → (((m.st y).isSome ∧ own y = true) ↔ (y, y) ∈ st.jr) ∧
    (st.fr.flg y = true ↔ (Owns m y ∧ own y = true))

/-- Each slot of `S` in scope agrees with `own`: a drop-flagged slot owns
    (`sl.own = true`), and a non-drop-flagged owning slot holds a heapless
    value (`v.ids = []`, AGORA-1194). -/
def OwnAgree (own : Var → Bool) (S : List Var) (m : Mem) : Prop :=
  ∀ y ∈ S, ∀ sl, m.st y = some sl →
    (own y = true → sl.own = true) ∧
    (own y = false → sl.own = true → ∀ v, sl.val = some v → v.ids = [])

/-- A kept slot keeps its `OwnAgree` property. -/
theorem OwnAgree.koa_at {own : Var → Bool} {S : List Var} {M m : Mem} (ho : OwnAgree own S M)
    {y : Var} (hy : y ∈ S) (hk : KOA (own y) (M.st y) (m.st y)) {sl : A2.Slot}
    (hsl : m.st y = some sl) :
    (own y = true → sl.own = true) ∧
    (own y = false → sl.own = true → ∀ v, sl.val = some v → v.ids = []) := by
  rcases hk with h | ⟨T, T', h1, h2, hne⟩
  · exact ho y hy sl (by rw [← h]; exact hsl)
  · rw [hsl] at h2; cases h2
    refine ⟨fun _ => rfl, fun hof _ _ _ => ?_⟩
    have h0 := (ho y hy _ h1).2 hof rfl T rfl
    rw [hof] at hne
    exact absurd h0 (by simpa using hne)

/-- Kept slots keep `OwnAgree`. -/
theorem OwnAgree.ko {own : Var → Bool} {S : List Var} {M m : Mem} (ho : OwnAgree own S M)
    (hko : ∀ y ∈ S, KOA false (M.st y) (m.st y)) : OwnAgree own S m :=
  fun y hy _ hsl => ho.koa_at hy (hko y hy).to_any hsl

/-- Setting a slot keeps `OwnAgree` when the new slot satisfies it. -/
theorem OwnAgree.set {own : Var → Bool} {S : List Var} {m : Mem} (ho : OwnAgree own S m)
    {x : Var} {sl : A2.Slot}
    (hx : (own x = true → sl.own = true) ∧
      (own x = false → sl.own = true → ∀ v, sl.val = some v → v.ids = [])) :
    OwnAgree own S (m.set x sl) := by
  intro y hy sl' h
  by_cases hyx : y = x
  · subst hyx; simp [Mem.set] at h; subst h; exact hx
  · exact ho y hy sl' (by simpa [Mem.set, upd_ne _ _ hyx] using h)

theorem OwnAgree.remove {own : Var → Bool} {S : List Var} {m : Mem} (ho : OwnAgree own S m)
    {x : Var} {a : Nat → Bool} : OwnAgree own S ({ m with alloc := a }.remove x) := by
  intro y hy sl' h
  by_cases hyx : y = x
  · subst hyx; simp [Mem.remove] at h
  · exact ho y hy sl' (by simpa [Mem.remove, upd_ne _ _ hyx] using h)

theorem ownBit_of_owns {m : Mem} {y : Var} (h : Owns m y) : OwnBit m y := by
  obtain ⟨v, hv⟩ := h; exact ⟨_, hv⟩

theorem isSome_iff_of_koa {any : Bool} {M m : Mem} {y : Var} (hk : KOA any (M.st y) (m.st y)) :
    (M.st y).isSome ↔ (m.st y).isSome := by
  rcases hk with hk | ⟨T, T', h1, h2, _⟩
  · rw [hk]
  · simp [h1, h2]

theorem ownBit_iff_of_koa {any : Bool} {M m : Mem} {y : Var} (hk : KOA any (M.st y) (m.st y)) :
    OwnBit M y ↔ OwnBit m y := by
  rcases hk with hk | ⟨T, T', h1, h2, _⟩
  · rw [OwnBit, OwnBit, hk]
  · exact ⟨fun _ => ⟨_, h2⟩, fun _ => ⟨_, h1⟩⟩

/-- A registration names a slot of `S`, itself as its flag. -/
theorem jr_mem {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {p : D.Slot × D.Slot} (hp : p ∈ st.jr) :
    p.1 ∈ S ∧ (p.1, p.1) ∈ st.jr := by
  obtain ⟨a, b⟩ := p
  obtain ⟨h1, h2⟩ := hr.jrIn _ hp
  simp only at h1 h2
  subst h1
  exact ⟨h2, hp⟩

/-- A slot out of scope is not registered. -/
theorem JReg.fresh {own : Var → Bool} {S R : List Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st) {x : Var}
    (hx : m.st x = none) : x ∉ st.jr.map Prod.fst := by
  intro h
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp h
  obtain ⟨hS, hm⟩ := jr_mem hr hp
  have hs := ((hj _ hS).1.mpr hm).1
  rw [hx] at hs; simp at hs

/-- Every flagged slot but `x`, which owns nothing, is registered:
    `tie_panicPt`'s premise. -/
theorem JRegX.comp {own : Var → Bool} {S R : List Var} {x : Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JRegX own S x m st)
    (hnx : ¬ Owns m x) : ∀ y ∈ S, st.fr.flg y = true → (y, y) ∈ st.jr := by
  intro y hy hf
  have hyR : y ∉ R := fun h => hr.disj y h hy
  have ho : Owns m y := by
    have h := hr.rel.ownIff y hy
    cases hm : m.st y with
    | none => rw [hm] at h; simp [scrub] at h; rw [h] at hf; cases hf
    | some sl =>
      obtain ⟨o, vo⟩ := sl
      cases o <;> cases vo <;> rw [hm] at h
      · simp [scrub] at h; rw [h] at hf; cases hf
      · simp [scrub] at h; rw [h] at hf; cases hf
      · simp [scrub] at h; rw [h] at hf; cases hf
      · exact ⟨_, hm⟩
  have hyx : y ≠ x := fun e => hnx (e ▸ ho)
  have ⟨_, hoy⟩ := (hj y hy hyx).2.mp hf
  obtain ⟨v, hv⟩ := ho
  exact (hj y hy hyx).1.mp ⟨by simp [hv], hoy⟩

theorem JReg.x {own : Var → Bool} {S : List Var} {x : Var} {m : Mem} {st : D.JState}
    (hj : JReg own S m st) : JRegX own S x m st := fun y hy _ => hj y hy

/-- A binding of `x`, fresh, keeps `JReg`: registered if `own x = true`, not if
    `own x = false`. -/
theorem JRegX.bind {own : Var → Bool} {S : List Var} {m m' : Mem} {st st' : D.JState} {x : Var}
    (hj : JRegX own S x m st) (hfresh : x ∉ st.jr.map Prod.fst)
    (hdom : ∀ z ∈ S, z ≠ x → ((m'.st z).isSome ↔ (m.st z).isSome))
    (hjr : (st'.jr = (x, x) :: st.jr ∧ (m'.st x).isSome ∧ own x = true) ∨
           (st'.jr = st.jr ∧ own x = false))
    (hflg : ∀ y ∈ S, st'.fr.flg y = true ↔ (Owns m' y ∧ own y = true)) :
    JReg own S m' st' := by
  intro y hy
  refine ⟨?_, hflg y hy⟩
  by_cases hyx : y = x
  · subst hyx
    rcases hjr with ⟨h, hs, ho⟩ | ⟨h, ho⟩ <;> rw [h]
    · exact ⟨fun _ => List.mem_cons_self, fun _ => ⟨hs, ho⟩⟩
    · exact ⟨fun h' => (by rw [ho] at h'; cases h'.2),
        fun hm => absurd (List.mem_map_of_mem (f := Prod.fst) hm) hfresh⟩
  · rw [hdom y hy hyx, (hj y hy hyx).1]
    rcases hjr with ⟨h, -⟩ | ⟨h, -⟩ <;> rw [h]
    simp [hyx]

/-- The end of `x`'s scope, with `x`'s registration gone, keeps `JReg`. -/
theorem JReg.unbind {own : Var → Bool} {S : List Var} {m m' : Mem} {st st' : D.JState} {x : Var}
    (hj : JReg own S m st) (hx : m'.st x = none) (hkeep : ∀ z, z ≠ x → m'.st z = m.st z)
    (hjr : ∀ y, y ≠ x → ((y, y) ∈ st'.jr ↔ (y, y) ∈ st.jr)) (hxj : (x, x) ∉ st'.jr)
    (hflg : ∀ y ∈ S, st'.fr.flg y = true ↔ (Owns m' y ∧ own y = true)) :
    JReg own S m' st' := by
  intro y hy
  refine ⟨?_, hflg y hy⟩
  by_cases hyx : y = x
  · subst hyx
    exact ⟨fun ⟨hs, _⟩ => by rw [hx] at hs; simp at hs, fun h => absurd h hxj⟩
  · rw [hjr y hyx, ← (hj y hy).1, hkeep y hyx]

/-- At the call's end the result binding is an owning slot exactly when
    the callee's result is owned. -/
theorem XInv.end_bit {M : Mem} {x : Var} {fn : Fn} {m : Mem} (h : XInv M x fn m .skip) :
    OwnBit m x ↔ fn.resOwn = true := by
  rcases h with h | ⟨M2, v, hM2, hco, -⟩ | h
  · exact absurd rfl h.ne_skip
  · have hk : KOA true (M2.st x) (m.st x) := hco
    rcases hk with h | ⟨T, T', h1, h2, _⟩
    · rw [hM2] at h
      constructor
      · rintro ⟨w, hw⟩; rw [h] at hw; simp only [Option.some.injEq, A2.Slot.mk.injEq] at hw; exact hw.1
      · intro ho; exact ⟨some v, by rw [h, ho]⟩
    · rw [hM2] at h1
      simp only [Option.some.injEq, A2.Slot.mk.injEq] at h1
      exact ⟨fun _ => h1.1, fun _ => ⟨_, h2⟩⟩
  · simp [Pend] at h

/-- At the call's end, the result binding is in scope (`isSome`). -/
theorem XInv.end_isSome {M : Mem} {x : Var} {fn : Fn} {m : Mem} (h : XInv M x fn m .skip) :
    (m.st x).isSome = true := by
  rcases h with h | ⟨M2, v, hM2, hco, -⟩ | h
  · exact absurd rfl h.ne_skip
  · have hk : KOA true (M2.st x) (m.st x) := hco
    rcases hk with h | ⟨T, T', _, h2, _⟩
    · rw [h, hM2]; rfl
    · rw [h2]; rfl
  · simp [Pend] at h

/-- No journal operation. -/
def jfree : D.JOp → Bool
  | .jpush _ _ => false
  | .jforget _ => false
  | _ => true

theorem stepJC_jr_free {st st' : D.JState} {o : D.JOp} (ho : jfree o = true)
    (h : D.stepJC st o = some st') : st'.jr = st.jr := by
  cases o <;> simp only [jfree] at ho <;> (try cases ho) <;> simp only [D.stepJC] at h <;>
    (repeat' split at h) <;> (first | (cases h; rfl) | cases h)

/-- A run with no journal operation keeps the registrations. -/
theorem runJOps_jr : ∀ {os : List D.JOp} {st st' : D.JState}, (∀ o ∈ os, jfree o = true) →
    runJOps os st = some st' → st'.jr = st.jr
  | [], _, _, _, h => by cases h; rfl
  | o :: os, st, st', ho, h => by
    simp only [runJOps] at h
    cases hs : D.stepJC st o with
    | none => rw [hs] at h; cases h
    | some s1 =>
      rw [hs] at h
      change runJOps os s1 = some st' at h
      rw [runJOps_jr (fun o' h' => ho o' (List.mem_cons_of_mem _ h')) h,
        stepJC_jr_free (ho o List.mem_cons_self) hs]

theorem sinkOpsR_jfree : ∀ {ps : List (PMode × Ty)} {as rs : List Var} {o : D.JOp},
    o ∈ sinkOpsR ps as rs → jfree o = true := by
  intro ps
  induction ps with
  | nil => intro as rs o h; cases as <;> cases rs <;> simp [sinkOpsR] at h
  | cons p ps ih =>
    intro as rs o h
    obtain ⟨md, t⟩ := p
    cases as with
    | nil => simp [sinkOpsR] at h
    | cons a as =>
      cases rs with
      | nil => simp [sinkOpsR] at h
      | cons r rs =>
        cases md with
        | sink =>
          simp only [sinkOpsR, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at h
          rcases h with ((rfl | rfl | rfl | rfl | rfl) | h)
          all_goals first | rfl | exact ih h
        | _ => exact ih h

/-- Binding the parameters keeps every caller slot's own bit. -/
theorem bindParams_ownBit : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y < base → (OwnBit m' y ↔ OwnBit m y) := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ => Iff.rfl
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro y hy
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    rw [ih hy]
    simp [OwnBit, Mem.set, upd_ne _ _ hne]
  | @sink m m' t ps a as base i v ha _ ih =>
    intro y hy
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    rw [ih hy]
    by_cases hya : y = a
    · subst hya
      exact ⟨fun _ => ⟨_, ha⟩, fun _ => ⟨none, by simp [Mem.set, upd_ne _ _ hne]⟩⟩
    · simp [OwnBit, Mem.set, upd_ne _ _ hne, upd_ne _ _ hya]
  | inout _ ih => exact fun hy => ih hy

/-- Binding the parameters keeps each older slot's presence in scope (`isSome`). -/
theorem bindParams_isSome : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y < base → ((m'.st y).isSome ↔ (m.st y).isSome) := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ => Iff.rfl
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro y hy
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    rw [ih hy]; simp [Mem.set, upd_ne _ _ hne]
  | @sink m m' t ps a as base i v ha _ ih =>
    intro y hy
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    rw [ih hy]
    by_cases hya : y = a
    · subst hya; simp [Mem.set, upd_ne _ _ hne, ha]
    · simp [Mem.set, upd_ne _ _ hne, upd_ne _ _ hya]
  | inout _ ih => exact fun hy => ih hy

/-- Binding the parameters keeps each older slot in scope, with its own bit and
    any remaining value. -/
theorem bindParams_own : ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
    BindParams m ps as base i m' → ∀ {y : Var}, y < base → ∀ {sl : A2.Slot}, m'.st y = some sl →
      ∃ sl0, m.st y = some sl0 ∧ sl0.own = sl.own ∧ (∀ v, sl.val = some v → sl0.val = some v) := by
  intro m m' ps as base i hb
  induction hb with
  | nil => exact fun _ _ h => ⟨_, h, rfl, fun _ hv => hv⟩
  | @inp m m' t ps a as base i sl v _ _ _ ih =>
    intro y hy sl' h
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    obtain ⟨sl0, h0, ho, hv⟩ := ih hy h
    exact ⟨sl0, by simpa [Mem.set, upd_ne _ _ hne] using h0, ho, hv⟩
  | @sink m m' t ps a as base i v ha _ ih =>
    intro y hy sl' h
    have hne : y ≠ base + i := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right base i) (e ▸ hy))
    obtain ⟨sl0, h0, ho, hv⟩ := ih hy h
    by_cases hya : y = a
    · subst hya
      simp [Mem.set, upd_ne _ _ hne] at h0
      subst h0
      exact ⟨_, ha, ho, fun w hw => by cases hv w hw⟩
    · exact ⟨sl0, by simpa [Mem.set, upd_ne _ _ hne, upd_ne _ _ hya] using h0, ho, hv⟩
  | inout _ ih => exact fun hy => ih hy

theorem callStart_st {m m1 : Mem} {fn : Fn} {x y : Var} (hyx : y ≠ x) (hy : y < m.nv) :
    (callStart m m1 fn x).st y = m1.st y := by
  have hyr : y ≠ m.nv + fn.params.length := fun e =>
    Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hy (e ▸ Nat.le_add_right _ _))
  simp [callStart, Mem.set, upd_ne _ _ hyr, upd_ne _ _ hyx]

theorem run1_new_flg {st st' : D.JState} {x z : Var} (h : runJOps [.new x] st = some st') :
    st'.fr.flg z = if z = x then true else st.fr.flg z := by
  obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
  simp only [runJOps, D.stepJC, Option.bind_some, Option.some.injEq] at h
  subst h; simp [D.upd]

theorem run1_put_flg {st st' : D.JState} {x z : Var} (h : runJOps [.put x] st = some st') :
    st'.fr.flg z = if z = x then false else st.fr.flg z := by
  obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
  simp only [runJOps, D.stepJC, Option.bind_some, Option.some.injEq] at h
  subst h; simp [D.upd]

theorem run2_drop_off_flg {st st' : D.JState} {x z : Var}
    (h : runJOps [.drop x, .off x] st = some st') :
    st'.fr.flg z = if z = x then false else st.fr.flg z := by
  simp only [runJOps, Option.bind_eq_some_iff] at h
  obtain ⟨s1, h1, s2, h2, he⟩ := h; cases he
  have f1 : s1.fr.flg z = st.fr.flg z := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
    simp only [D.stepJC] at h1
    cases hf : flg x with
    | false => simp [hf] at h1; subst h1; rfl
    | true =>
      cases hv : val x with
      | none => simp [hf, hv] at h1
      | some b => simp [hf, hv] at h1; obtain ⟨-, rfl⟩ := h1; rfl
  obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s1
  simp only [D.stepJC, Option.some.injEq] at h2; subst h2
  simp only [D.upd]; split <;> simp_all

theorem run2_copy_off_flg {st st' : D.JState} {x y z : Var} (hne : x ≠ y)
    (h : runJOps [.copy x y, .off y] st = some st') :
    st'.fr.flg z = if z = x then st.fr.flg y else if z = y then false else st.fr.flg z := by
  obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
  simp only [runJOps, D.stepJC, Option.bind_some, Option.some.injEq] at h
  subst h
  by_cases hzx : z = x
  · subst hzx; simp [D.upd, hne]
  · by_cases hzy : z = y
    · subst hzy; simp [D.upd, hzx]
    · simp [D.upd, hzx, hzy]

/-- A free's operations (`freeOps x r`) clear the slot's flag and the
    register's, and keep every other slot's. -/
theorem run_freeOps_flg {st st' : D.JState} {x r z : Var}
    (h : runJOps (freeOps x r) st = some st') :
    st'.fr.flg z = if z = x ∨ z = r then false else st.fr.flg z := by
  simp only [freeOps, runJOps, Option.bind_eq_some_iff] at h
  obtain ⟨s1, h1, s2, h2, s3, h3, s4, h4, s5, h5, he⟩ := h
  cases he
  have e1 : s1.fr = st.fr := by
    simp only [D.stepJC] at h1
    split at h1
    · split at h1
      · cases h1; rfl
      · cases h1
    · cases h1; rfl
  have e4 : s4.fr = s3.fr := by
    simp only [D.stepJC] at h4
    split at h4
    · split at h4
      · cases h4; rfl
      · cases h4
    · cases h4
  simp only [D.stepJC, Option.some.injEq] at h2 h3 h5
  subst h2 h3 h5
  simp only [e4, e1, D.upd]
  by_cases hzr : z = r
  · simp [hzr]
  · by_cases hzx : z = x <;> simp [hzr, hzx]

theorem run_jpush_flg {st st' : D.JState} {x f : Var} (h : runJOps [.jpush x f] st = some st') :
    st'.fr.flg = st.fr.flg := by
  obtain ⟨fr, live, lb, jr⟩ := st
  simp only [runJOps, D.stepJC] at h
  split at h
  · simp at h
  · simp only [Option.bind_some, Option.some.injEq] at h; subst h; rfl

theorem run_jforget_flg {st st' : D.JState} {x : Var} (h : runJOps [.jforget x] st = some st') :
    st'.fr.flg = st.fr.flg := by
  obtain ⟨fr, live, lb, jr⟩ := st
  simp only [runJOps, D.stepJC, Option.bind_some, Option.some.injEq] at h
  subst h; rfl

theorem resOpsO_flg {S R : List Var} {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R)
    (hdisj : ∀ r ∈ R, r ∉ S) {resOwn : Bool} {x : Var} {st st' : D.JState}
    (h : runJOps (resOpsO rv resOwn x) st = some st') {z : Var} (hz : z ∈ S) :
    st'.fr.flg z = if resOwn && z == x then true else st.fr.flg z := by
  unfold resOpsO at h
  cases hrvx : rv x with
  | none =>
    simp only [hrvx, resOps] at h
    cases resOwn with
    | false => simp [runJOps] at h; subst h; simp
    | true => rw [run1_new_flg h]; by_cases hzx : z = x <;> simp [hzx]
  | some v =>
    simp only [hrvx, resOpsV] at h
    cases resOwn with
    | false => simp [runJOps] at h; subst h; simp
    | true =>
      have hzv : z ≠ v := fun e => hdisj v (hrv x v hrvx) (e ▸ hz)
      obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := st
      simp only [ite_true, runJOps, D.stepJC, Option.bind_some, Option.some.injEq] at h
      subst h
      by_cases hzx : z = x
      · subst hzx; simp [D.upd, hzv]
      · simp [D.upd, hzv, hzx]

theorem reg_sink_flg_self {st st' : D.JState} {a r : Var}
    (h : runJOps [.read a, .copy r a, .off a, .sink r, .off r] st = some st') :
    st'.fr.flg a = false := by
  simp only [runJOps, Option.bind_eq_some_iff] at h
  obtain ⟨s1, h1, s2, h2, s3, h3, s4, h4, s5, h5, he⟩ := h; cases he
  have h3a : s3.fr.flg a = false := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s2
    simp only [D.stepJC, Option.some.injEq] at h3; subst h3; simp [D.upd]
  have h4a : s4.fr.flg a = false := by
    obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s3
    simp only [D.stepJC] at h4
    cases hv : val r with
    | none => simp [hv] at h4
    | some b => simp [hv] at h4; obtain ⟨-, rfl⟩ := h4; exact h3a
  obtain ⟨⟨val, flg, n⟩, live, lb, jr⟩ := s4
  simp only [D.stepJC, Option.some.injEq] at h5; subst h5
  by_cases har : a = r
  · simp [D.upd, har]
  · simp only [D.upd, har, ite_false]; exact h4a

theorem sinkOpsR_flg {R : List Var} :
    ∀ {ps : List (PMode × Ty)} {as rs : List Var} {st st' : D.JState},
      rs.length = as.length → (∀ r ∈ rs, r ∈ R) →
      runJOps (sinkOpsR ps as rs) st = some st' →
      ∀ {y : Var}, y ∉ R →
        st'.fr.flg y = if y ∈ sinkArgs ps as then false else st.fr.flg y := by
  intro ps
  induction ps with
  | nil =>
    intro as rs st st' _ _ h y _
    cases as <;> cases rs <;> simp [sinkOpsR, sinkArgs, runJOps] at h ⊢ <;> subst h <;> rfl
  | cons p ps ih =>
    intro as rs st st' hlen hrR h y hyR
    cases as with
    | nil =>
      cases rs with
      | nil => simp [sinkOpsR, sinkArgs, runJOps] at h ⊢; subst h; rfl
      | cons _ _ => cases hlen
    | cons a as =>
      cases rs with
      | nil => cases hlen
      | cons r rs =>
        obtain ⟨pm, t⟩ := p
        cases pm with
        | sink =>
          simp only [sinkOpsR] at h
          rw [runJOps_append] at h
          cases h1 : runJOps [.read a, .copy r a, .off a, .sink r, .off r] st with
          | none => rw [h1] at h; cases h
          | some s1 =>
            rw [h1, Option.bind_some] at h
            have h2 := ih (Nat.succ.inj hlen) (fun r' hr' => hrR r' (List.mem_cons_of_mem _ hr')) h hyR
            rw [h2]
            by_cases hys : y ∈ sinkArgs ps as
            · simp [sinkArgs, hys]
            · by_cases hya : y = a
              · subst hya; simp [sinkArgs, reg_sink_flg_self h1]
              · have hyr : y ≠ r := fun e => hyR (e ▸ hrR r List.mem_cons_self)
                simp only [sinkArgs, List.mem_cons, hya, hys, or_self, ite_false]
                exact reg_sink_flg hya hyr h1
        | inp | inout _ =>
          simp only [sinkArgs]
          exact ih (Nat.succ.inj hlen) (fun r' hr' => hrR r' (List.mem_cons_of_mem _ hr')) h hyR

theorem bindParams_sink_not_owns :
    ∀ {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat},
      BindParams m ps as base i m' → ∀ {y : Var}, y < base → y ∈ sinkArgs ps as → ¬ Owns m' y := by
  intro m m' ps as base i hb
  induction hb with
  | nil => intro y _ h; simp [sinkArgs] at h
  | inp _ _ _ ih => intro y hy h; exact ih hy (by simpa [sinkArgs] using h)
  | @sink m m' t ps a as base i v _ hb' ih =>
    intro y hy h
    simp only [sinkArgs, List.mem_cons] at h
    rcases h with rfl | h
    · intro ho
      obtain ⟨w, hw⟩ := bindParams_owns hb' hy ho
      have hne : y ≠ base + i := fun e =>
        Nat.lt_irrefl _ (Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (e ▸ hy))
      simp [Mem.set, upd_ne _ _ hne] at hw
    · exact ih hy h
  | inout _ ih => intro y hy h; exact ih hy (by simpa [sinkArgs] using h)

theorem inoutArgs_sub_inoutArgsK {ps : List (PMode × Ty)} {as : List Var}
    (hlen : as.length = ps.length) {v : Var} (hv : v ∈ inoutArgs ps as) :
    v ∈ inoutArgsK ps as := by
  obtain ⟨i, b, t, hp, rfl⟩ := inoutArgs_mem_iff hv
  clear hv
  induction ps generalizing as i with
  | nil => simp at hp
  | cons p ps ih =>
    cases as with
    | nil => cases hlen
    | cons a as =>
      cases i with
      | zero =>
        simp only [List.getElem?_cons_zero, Option.some.injEq] at hp
        subst hp; simp [inoutArgsK]
      | succ i' =>
        simp only [List.getElem?_cons_succ] at hp
        have hsub := ih (as := as) (i := i') (Nat.succ.inj hlen) hp
        simp only [List.getD_eq_getElem?_getD] at hsub
        obtain ⟨pm, _⟩ := p
        cases pm <;> simp [inoutArgsK, hsub]

/-- Setting a slot of `S` whose D flag is down to a heapless owned value keeps
    `FrameRel` with no D operation. -/
theorem frameRel_set_heapless {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap) {x : Var} (hx : x ∈ S)
    (hfx : fr.flg x = false) {v : Val} (hids : v.ids = []) :
    FrameRel S (m.set x ⟨true, some v⟩) fr live ownMap :=
  { nodup := hr.nodup
    liveMade := hr.liveMade
    valMade := hr.valMade
    outside := hr.outside
    addrLive := hr.addrLive
    addrDisj := hr.addrDisj
    ownIff := fun y hy => by
      by_cases hyx : y = x
      · subst hyx; refine ownIff_split (fun w hw => ?_) (fun hn => absurd ⟨v, by simp [Mem.set]⟩ hn)
        simp [Mem.set] at hw; subst hw; exact .inl ⟨hids, hfx⟩
      · simpa [Mem.set, upd_ne _ _ hyx] using hr.ownIff y hy
    held := fun b hb => by
      obtain ⟨y, hy, w, hmy, hvy, hfy, hids'⟩ := hr.held b hb
      have hyx : y ≠ x := fun e => by subst e; rw [hfx] at hfy; cases hfy
      exact ⟨y, hy, w, by simpa [Mem.set, upd_ne _ _ hyx] using hmy, hvy, hfy, hids'⟩
    uniqOwner := hr.uniqOwner }

theorem frameRelR_set_heapless {S R : List Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) {x : Var} (hx : x ∈ S)
    (hfx : st.fr.flg x = false) {v : Val} (hids : v.ids = []) :
    FrameRelR S R (m.set x ⟨true, some v⟩) st ownMap :=
  ⟨hr.disj, hr.regFlg, hr.regMade, hr.lentMade, hr.jrIn, hr.jrNodup,
    frameRel_set_heapless hr.rel hx (by have hxR : x ∉ R := fun h => hr.disj x h hx; simpa [scrub, hxR] using hfx) hids⟩

theorem frameRelR_clear_heapless {S R : List Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) {x : Var} (hx : x ∈ S)
    (hfx : st.fr.flg x = false) :
    FrameRelR S R (m.set x ⟨true, none⟩) st ownMap :=
  ⟨hr.disj, hr.regFlg, hr.regMade, hr.lentMade, hr.jrIn, hr.jrNodup,
    frameRel_clear_heapless hr.rel (by have hxR : x ∉ R := fun h => hr.disj x h hx; simpa [scrub, hxR] using hfx)⟩

/-- A destructor reaped at `M` runs as `c`: each caller slot of `S` is
    covered on it (`CovA false`), and older than the store. -/
def DtRun (S : List Var) (M m : Mem) (c : Stmt) : Prop :=
  ∀ y ∈ S, CovA false M y m c ∧ y ∉ c.nmx ∧ y < m.nv

/-- Block-type monotonicity from `m` to `m'`: `nid` never shrinks, and any block
    at key `k < m.nid` in `m'` already existed in `m` with the same `ty`. -/
def BlkTyLe (m m' : Mem) : Prop :=
  m.nid ≤ m'.nid ∧ ∀ k < m.nid, ∀ bl', m'.blk k = some bl' → ∃ bl, m.blk k = some bl ∧ bl'.ty = bl.ty

theorem BlkTyLe.refl (m : Mem) : BlkTyLe m m :=
  ⟨Nat.le_refl _, fun _ _ bl h => ⟨bl, h, rfl⟩⟩

theorem BlkTyLe.trans {m1 m2 m3 : Mem} (h1 : BlkTyLe m1 m2) (h2 : BlkTyLe m2 m3) : BlkTyLe m1 m3 :=
  ⟨Nat.le_trans h1.1 h2.1, fun k hk bl3 h3 => by
    obtain ⟨bl2, h2', ht2⟩ := h2.2 k (Nat.lt_of_lt_of_le hk h1.1) bl3 h3
    obtain ⟨bl1, h1', ht1⟩ := h1.2 k hk bl2 h2'
    exact ⟨bl1, h1', ht2.trans ht1⟩⟩

theorem BlkTyLe.of_eq {m m' : Mem} (hn : m.nid ≤ m'.nid) (hb : m'.blk = m.blk) : BlkTyLe m m' :=
  ⟨hn, fun _ _ bl h => ⟨bl, hb ▸ h, rfl⟩⟩

theorem BlkTyLe.fresh {m : Mem} {bl : Blk} {m' : Mem} (hn : m.nid ≤ m'.nid)
    (hb : m'.blk = A2.upd m.blk m.nid (some bl)) : BlkTyLe m m' :=
  ⟨hn, fun k hk bl' h => by
    rw [hb, A2.upd_apply, ite_eq_right (Nat.ne_of_lt hk)] at h
    exact ⟨bl', h, rfl⟩⟩

theorem BlkTyLe.upd_ty {m m' : Mem} {k0 : Nat} {bl0 bl1 : Blk} (hn : m.nid ≤ m'.nid)
    (h0 : m.blk k0 = some bl0) (hb : m'.blk = A2.upd m.blk k0 (some bl1)) (hty : bl1.ty = bl0.ty) :
    BlkTyLe m m' :=
  ⟨hn, fun k _ bl' h => by
    rw [hb, A2.upd_apply] at h
    by_cases hk : k = k0
    · subst hk; rw [ite_eq_left rfl] at h; cases h; exact ⟨bl0, h0, hty⟩
    · rw [ite_eq_right hk] at h; exact ⟨bl', h, rfl⟩⟩

theorem BlkTyLe.sweepD (m : Mem) : BlkTyLe m m.sweepD := by
  refine ⟨Nat.le_refl _, fun k _ bl' h => ?_⟩
  simp only [Mem.sweepD, sweepBlkD] at h
  split at h
  · exact ⟨bl', h, rfl⟩
  · split at h
    · obtain ⟨bl, hb, rfl⟩ := Option.map_eq_some_iff.mp h
      exact ⟨bl, hb, Blk.mark_ty bl⟩
    · cases h

theorem TakeVal.nid {m m' : Mem} {y : Var} {v : Val} (h : TakeVal m y v m') : m'.nid = m.nid := by
  cases h <;> rfl

theorem EvalR.blkTyLe {m m' : Mem} {r : Rhs} {v : Val} {o : Bool}
    (h : EvalR m r (.ok v o m')) : BlkTyLe m m' := by
  cases h with
  | new _ => exact BlkTyLe.of_eq (Nat.le_add_right _ _) rfl
  | pair h1 h2 =>
    exact BlkTyLe.of_eq (by rw [TakeVal.nid h2, TakeVal.nid h1]; exact Nat.le_refl _)
      ((TakeVal.blk h2).trans (TakeVal.blk h1))
  | pack h1 | inl h1 | inr h1 =>
    exact BlkTyLe.of_eq (by rw [TakeVal.nid h1]; exact Nat.le_refl _) (TakeVal.blk h1)
  | arcNew h1 _ | lockNew h1 _ _ | chanSendClosed _ h1 _ _ _ _ | cellNew h1 _ _ =>
    exact BlkTyLe.fresh (by dsimp; rw [TakeVal.nid h1]; exact Nat.le_succ _)
      (by dsimp; rw [TakeVal.blk h1, TakeVal.nid h1])
  | rwRead _ _ _ | rwTryRead _ _ _ =>
    exact BlkTyLe.fresh (Nat.le_succ _) rfl
  | slit _ =>
    refine ⟨Nat.le_add_right _ _, fun k hk bl' h => ?_⟩
    have hne : k ≠ m.nid + 2 := by omega
    simp only [A2.upd, hne, ite_false] at h
    exact ⟨bl', h, rfl⟩
  | atomic _ hk _ _ _ | chanRecv _ hk _ _ _ _ | chanClose _ hk _ | lockTake _ hk _ =>
    exact BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl
  | chanSend _ h1 hk _ _ _ _ | lockRestore _ h1 hk _ =>
    refine ⟨by dsimp; rw [TakeVal.nid h1]; exact Nat.le_refl _, fun k _ bl' h => ?_⟩
    dsimp only at h; rw [TakeVal.blk h1] at h; dsimp only [A2.upd] at h
    split at h
    · rename_i heq; subst heq; cases h; rw [TakeVal.blk h1] at hk; exact ⟨_, hk, rfl⟩
    · exact ⟨bl', h, rfl⟩
  | _ => exact BlkTyLe.of_eq (by simp [Mem.set]) (by simp [Mem.set])

theorem BindParams.nid {m m' : Mem} {ps : List (PMode × Ty)} {as : List Var} {base i : Nat}
    (h : BindParams m ps as base i m') : m'.nid = m.nid := by
  induction h with
  | nil => rfl
  | inp _ _ _ ih => exact ih
  | sink _ _ ih => exact ih
  | inout _ ih => exact ih

theorem Release.blkTyLe {m m' : Mem} {k : Nat} {t : Ty} {x : Var}
    (h : Release m k t x m') : BlkTyLe m m' := by
  cases h with
  | put _ _ hk => exact BlkTyLe.upd_ty (Nat.le_refl _) hk.1 rfl rfl
  | drop _ _ _ => exact BlkTyLe.refl _

theorem Step.blkTyLe {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    BlkTyLe m r.mem := by
  induction h with
  | seqL _ ih | seqP _ ih | scopeIn _ ih | rbindIn _ ih | frozenIn _ ih | blockIn _ ih
    | giveIn _ ih | frozenP _ ih | blockP _ ih | giveP _ ih | catchIn _ ih
    | scopeDIn _ ih | scopeLIn _ ih => exact ih
  | withLock _ hk _ => exact BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl
  | reap _ hk _ => exact BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl
  | scopeLSkip hr => exact Release.blkTyLe hr
  | scopeLP _ hr ih => exact ih.trans (Release.blkTyLe hr)
  | scopeP _ _ _ ih | rbindP _ _ ih | catchP _ _ ih | scopeDP _ _ _ ih
    | scopeLPD _ _ _ _ _ ih | scopeDPDrain _ _ ih | scopeDPMoved _ _ ih => exact ih
  | letv _ he | letd _ he | assign _ he _ _ =>
    exact (EvalR.blkTyLe he).trans (BlkTyLe.of_eq (Nat.le_refl _) rfl)
  | letcall _ _ hb =>
    exact BlkTyLe.of_eq (by dsimp [Res.mem, Mem.set]; rw [BindParams.nid hb]; exact Nat.le_refl _)
      (by dsimp [Res.mem, Mem.set]; exact BindParams.blk hb)
  | callc _ _ _ _ hb =>
    exact BlkTyLe.of_eq (by dsimp [Res.mem, Mem.set]; rw [BindParams.nid hb]; exact Nat.le_refl _)
      (by dsimp [Res.mem, Mem.set]; exact (BindParams.blk hb).trans rfl)
  | push ht _ _ _ =>
    exact BlkTyLe.of_eq (by dsimp [Res.mem, Mem.set]; rw [TakeVal.nid ht]; exact Nat.le_refl _)
      (by dsimp [Res.mem, Mem.set]; exact TakeVal.blk ht)
  | pushRealloc ht _ _ _ =>
    exact BlkTyLe.of_eq (by dsimp [Res.mem, Mem.set]; rw [TakeVal.nid ht]; exact Nat.le_succ _)
      (by dsimp [Res.mem, Mem.set]; exact TakeVal.blk ht)
  | insert _ ht _ _ _ =>
    exact BlkTyLe.of_eq (by dsimp [Res.mem, Mem.set]; rw [TakeVal.nid ht]; exact Nat.le_refl _)
      (by dsimp [Res.mem, Mem.set]; exact TakeVal.blk ht)
  | editPush ht _ _ =>
    exact BlkTyLe.of_eq (by dsimp [Res.mem, Mem.set]; rw [TakeVal.nid ht]; exact Nat.le_refl _)
      (by dsimp [Res.mem, Mem.set]; exact TakeVal.blk ht)
  | editPushRealloc ht _ _ =>
    exact BlkTyLe.of_eq (by dsimp [Res.mem, Mem.set]; rw [TakeVal.nid ht]; exact Nat.le_succ _)
      (by dsimp [Res.mem, Mem.set]; exact TakeVal.blk ht)
  | editSet _ _ ht _ _ _ | editSetOOB _ ht _ _ _ =>
    exact BlkTyLe.of_eq (by dsimp [Res.mem, Mem.set]; rw [TakeVal.nid ht]; exact Nat.le_refl _)
      (by dsimp [Res.mem, Mem.set]; exact TakeVal.blk ht)
  | _ => exact BlkTyLe.refl _

/-- Variables in `hl` carry no heap addresses (`T.ids = []`) and, whenever they
    hold a lock share, hold an owned share of a channel lock block whose element
    type is heapless (`el.isHeapless = true`). -/
def ChanHl (hl : List Var) (m : Mem) : Prop :=
  ∀ a ∈ hl,
    (∀ T, m.st a = some ⟨true, some T⟩ → T.ids = []) ∧
    ∀ o k, m.st a = some ⟨o, some (.lk k)⟩ →
      o = true ∧ k < m.nid ∧ ∃ el, el.isHeapless = true ∧
        ∀ bl, m.blk k = some bl → bl.ty.undtor = .prod (.vec el) .int

theorem ChanHl.nil (m : Mem) : ChanHl [] m := fun _ h => by cases h

theorem ChanHl.mono_ty {hl : List Var} {m m' : Mem} (h : ChanHl hl m) (hb : BlkTyLe m m')
    (hst : ∀ a ∈ hl, m'.st a = m.st a ∨ m'.st a = none ∨ ∃ o', m'.st a = some ⟨o', none⟩) :
    ChanHl hl m' := by
  intro a ha
  have hst' : ∀ o v, m'.st a = some ⟨o, some v⟩ → m.st a = some ⟨o, some v⟩ := by
    intro o v hv
    rcases hst a ha with he | hn | ⟨o', hn⟩
    · exact he.symm.trans hv
    · rw [hn] at hv; cases hv
    · rw [hn] at hv; cases hv
  refine ⟨fun T hT => (h a ha).1 T (hst' true T hT), fun o k hk0 => ?_⟩
  obtain ⟨rfl, hklt, el, hel, hty⟩ := (h a ha).2 o k (hst' o (.lk k) hk0)
  refine ⟨rfl, Nat.lt_of_lt_of_le hklt hb.1, el, hel, fun bl' hbl' => ?_⟩
  obtain ⟨bl, hbl, heq⟩ := hb.2 k hklt bl' hbl'
  rw [heq]; exact hty bl hbl

theorem ChanHl.sweepD {hl : List Var} {m : Mem} (h : ChanHl hl m) : ChanHl hl m.sweepD :=
  h.mono_ty (BlkTyLe.sweepD m) (fun _ _ => .inl rfl)

theorem ChanHl.eq_of_ko {hl : List Var} {m m' : Mem} (h : ChanHl hl m) {a : Var} (ha : a ∈ hl)
    (hko : KO (m.st a) (m'.st a)) : m'.st a = m.st a := by
  rcases hko with he | ⟨T, _, h1, _, hne⟩
  · exact he
  · exact hne.elim (fun e => by cases e) (fun hne => absurd ((h a ha).1 T h1) hne)

/-- `ChanHl` relation lifted over calls and destructors in flight: while a call
    or destructor runs, `ChanHl hl M` holds at the snapshot store `M` and
    `BlkTyLe M m` tracks block-type monotonicity; otherwise `ChanHl hl m`. -/
def RelChanHl (hl : List Var) (s : SK) (m : Mem) : Prop :=
  match s.call? with
  | some (x, _, M, c) => ChanHl hl M ∧ (hl ≠ [] → BlkTyLe M m) ∧ MidCov (fun _ => false) hl x M m c
  | none =>
    match s.dt? with
    | some (M, _) => ChanHl hl M ∧ (hl ≠ [] → BlkTyLe M m)
    | none =>
      match s.cn? with
      | some (_, _, _, _, _, _, M, _) => ChanHl hl M ∧ (hl ≠ [] → BlkTyLe M m)
      | none =>
        match s.de? with
        | some ⟨_, M, _⟩ => ChanHl hl M ∧ (hl ≠ [] → BlkTyLe M m)
        | none => ChanHl hl m

theorem RelChanHl.nil (s : SK) (m : Mem) : RelChanHl [] s m := by
  simp only [RelChanHl]
  cases s.call?
  · cases s.dt?
    · cases s.cn?
      · cases s.de?
        · exact ChanHl.nil m
        · exact ⟨ChanHl.nil _, fun h => (h rfl).elim⟩
      · exact ⟨ChanHl.nil _, fun h => (h rfl).elim⟩
    · exact ⟨ChanHl.nil _, fun h => (h rfl).elim⟩
  · exact ⟨ChanHl.nil _, fun h => (h rfl).elim, fun _ h => by cases h⟩

theorem RelChanHl.of_noMid {hl : List Var} {s : SK} {m : Mem} (h : s.noMid) :
    RelChanHl hl s m ↔ ChanHl hl m := by
  simp only [RelChanHl, SK.call?_of_noMid h, SK.dt?_of_noMid h, SK.cn?_of_noMid h, SK.de?_of_noMid h]

theorem RelChanHl.sweepD {hl : List Var} {s : SK} {m : Mem} (h : RelChanHl hl s m) :
    RelChanHl hl s m.sweepD := by
  cases hq : s.call? with
  | some q =>
    obtain ⟨_, _, M, _⟩ := q
    simp only [RelChanHl, hq] at h ⊢
    exact ⟨h.1, fun hne => (h.2.1 hne).trans (BlkTyLe.sweepD m), midCov_sweepD h.2.2⟩
  | none =>
    cases hd : s.dt? with
    | some q =>
      obtain ⟨M, _⟩ := q
      simp only [RelChanHl, hq, hd] at h ⊢
      exact ⟨h.1, fun hne => (h.2 hne).trans (BlkTyLe.sweepD m)⟩
    | none =>
      cases hcn : s.cn? with
      | some q =>
        obtain ⟨_, _, _, _, _, _, M, _⟩ := q
        simp only [RelChanHl, hq, hd, hcn] at h ⊢
        exact ⟨h.1, fun hne => (h.2 hne).trans (BlkTyLe.sweepD m)⟩
      | none =>
        cases hde : s.de? with
        | some q =>
          obtain ⟨_, M, _⟩ := q
          simp only [RelChanHl, hq, hd, hcn, hde] at h ⊢
          exact ⟨h.1, fun hne => (h.2 hne).trans (BlkTyLe.sweepD m)⟩
        | none =>
          simp only [RelChanHl, hq, hd, hcn, hde] at h ⊢
          exact h.sweepD

theorem KO.trans_ko {a b c : Option A2.Slot} (h1 : KO a b) (h2 : KO b c) : KO a c := by
  rcases h1 with rfl | ⟨T, T', ha, hb, hne⟩
  · exact h2
  · rcases h2 with rfl | ⟨T2, T3, hb2, hc, _⟩
    · exact .inr ⟨T, T', ha, hb, hne⟩
    · rw [hb] at hb2; cases hb2
      exact .inr ⟨T, T3, ha, hc, hne⟩

/-- In-flight invariant for `SK.chanNewMid` stages 1, 2, 3 (AGORA-1242). -/
def ChanNewInv (stg : Nat) (S : List Var) (q k p : Var) (M m : Mem) : Prop :=
  match stg with
  | 1 => M.st q = none ∧ (∀ z ∈ S, z ≠ q → KO (M.st z) (m.st z)) ∧
         (∃ vq, m.st q = some ⟨true, some vq⟩)
  | 2 => M.st q = none ∧ M.st k = none ∧ (∀ z ∈ S, z ≠ q → z ≠ k → KO (M.st z) (m.st z)) ∧
         (∃ vq, m.st q = some ⟨true, some vq⟩) ∧ m.st k = some ⟨false, some (.int 0)⟩
  | _ => M.st q = none ∧ M.st k = none ∧ M.st p = none ∧
         (∀ z ∈ S, z ≠ q → z ≠ k → z ≠ p → KO (M.st z) (m.st z)) ∧
         m.st q = some ⟨true, none⟩ ∧ m.st k = some ⟨false, some (.int 0)⟩ ∧
         (∃ vp, m.st p = some ⟨true, some vp⟩)

theorem ChanNewInv.ko_step {stg : Nat} {S : List Var} {q k p : Var} {M m m' : Mem}
    (hqS : q ∈ S) (hkS : k ∈ S) (hpS : p ∈ S)
    (h : ChanNewInv stg S q k p M m) (hko : ∀ z ∈ S, KO (m.st z) (m'.st z)) :
    ChanNewInv stg S q k p M m' := by
  have ko_own : ∀ {z : Var} {v : Val}, z ∈ S → m.st z = some ⟨true, some v⟩ →
      ∃ v', m'.st z = some ⟨true, some v'⟩ := by
    intro z v hz hst
    rcases hko z hz with he | ⟨_, T', h1, h2, _⟩
    · exact ⟨v, he.trans hst⟩
    · exact ⟨T', h2⟩
  have ko_eq_nonown : ∀ {z : Var} {sl : A2.Slot}, z ∈ S → m.st z = some sl →
      (sl.own = false ∨ sl.val = none) → m'.st z = some sl := by
    intro z sl hz hst hno
    rcases hko z hz with he | ⟨T, _, h1, _, _⟩
    · exact he.trans hst
    · rw [hst] at h1; cases h1; rcases hno with h0 | h0 <;> cases h0
  match stg with
  | 1 =>
    obtain ⟨hqM, hother, vq, hqm⟩ := h
    exact ⟨hqM, fun z hz hzq => (hother z hz hzq).trans_ko (hko z hz), ko_own hqS hqm⟩
  | 2 =>
    obtain ⟨hqM, hkM, hother, ⟨vq, hqm⟩, hkm⟩ := h
    exact ⟨hqM, hkM, fun z hz hzq hzk => (hother z hz hzq hzk).trans_ko (hko z hz),
      ko_own hqS hqm, ko_eq_nonown hkS hkm (.inl rfl)⟩
  | 0 =>
    obtain ⟨hqM, hkM, hpM, hother, hqm, hkm, vp, hpm⟩ := h
    exact ⟨hqM, hkM, hpM, fun z hz hzq hzk hzp => (hother z hz hzq hzk hzp).trans_ko (hko z hz),
      ko_eq_nonown hqS hqm (.inr rfl), ko_eq_nonown hkS hkm (.inl rfl), ko_own hpS hpm⟩
  | _ + 3 =>
    obtain ⟨hqM, hkM, hpM, hother, hqm, hkm, vp, hpm⟩ := h
    exact ⟨hqM, hkM, hpM, fun z hz hzq hzk hzp => (hother z hz hzq hzk hzp).trans_ko (hko z hz),
      ko_eq_nonown hqS hqm (.inr rfl), ko_eq_nonown hkS hkm (.inl rfl), ko_own hpS hpm⟩

/-- A destructor prefix tree pushed by `reap` during `chanNewMid`: `.skip`,
    an `InCall` destructor frame, or a sequence of them. -/
inductive DtorS : Stmt → Prop
  | skip : DtorS .skip
  | incall {d : Stmt} : InCall d → DtorS d
  | seq {d1 d2 : Stmt} : DtorS d1 → DtorS d2 → DtorS (.seq d1 d2)

theorem DtorS.not_pend_of_src {d : Stmt} (hd : DtorS d) (hs : d.src = true) : ¬ Pend d := by
  induction hd with
  | skip => simp [Pend]
  | incall hfc => rw [hfc.src] at hs; cases hs
  | seq _ _ ih1 ih2 =>
    simp only [Stmt.src, Bool.and_eq_true] at hs
    simp only [Pend, not_or, not_and]
    exact ⟨ih1 hs.1, fun hp _ => ih2 hs.2 hp⟩

theorem DtorS.ko_of_src {M m : Mem} {y : Var} {d : Stmt} (hd : DtorS d) (hs : d.src = true)
    (hc : CovA false M y m d) : KO (M.st y) (m.st y) := by
  induction hd with
  | skip => exact hc
  | incall hfc => rw [hfc.src] at hs; cases hs
  | seq hd1 hd2 ih1 _ =>
    simp only [Stmt.src, Bool.and_eq_true] at hs
    rcases hc with ⟨hp, _⟩ | hc1
    · exact (hd2.not_pend_of_src hs.2 hp).elim
    · exact ih1 hs.1 hc1

theorem covA_refl_tail {m : Mem} {y : Var} {d : Stmt}
    (ht : d.src = true ∨ ∃ r g, d = .scopeD r g .skip) : CovA false m y m d := by
  rcases ht with hs | ⟨r, g, rfl⟩
  · exact covA_of_src hs (.inl rfl)
  · exact .inl rfl

theorem DtorS.step {P : Prog} {S : List Var} {m m' : Mem} {d d' : Stmt}
    (hd : DtorS d) (hn : ∀ y ∈ S, y ∉ d.nmx) (h : Step P m d (.ok m' d')) :
    DtorS d' ∨ Lost P S m d d' := by
  induction hd generalizing d' with
  | skip =>
    cases h with
    | reap _ _ _ => exact .inl (.seq (.incall (.scopeD _ _ _)) .skip)
  | incall hfc =>
    have h0 := h
    rcases hfc.step h with h1 | rfl | hu
    · exact .inl (.incall h1)
    · exact .inl .skip
    · exact .inr (.reap hfc h0 hn hu)
  | seq hd1 hd2 ih1 _ =>
    cases h with
    | reap _ _ _ => exact .inl (.seq (.incall (.scopeD _ _ _)) (.seq hd1 hd2))
    | seqSkip => exact .inl hd2
    | seqL h1 =>
      rcases ih1 (fun y hy hc => hn y hy (List.mem_append_left _ hc)) h1 with hd1' | dead1
      · exact .inl (.seq hd1' hd2)
      · exact .inr (.seqL _ dead1)

theorem _root_.A2.WFv.ids_nil_of_isHeapless {t : Ty} {v : Val} (h : WFv t v)
    (hl : t.isHeapless = true) : v.ids = [] := by
  induction h with
  | int | view | arc | lk | cell | rguard => rfl
  | pair _ _ iha ihb =>
    simp only [Ty.isHeapless, Bool.and_eq_true] at hl
    simp [Val.ids, iha hl.1, ihb hl.2]
  | inl _ ih =>
    simp only [Ty.isHeapless, Bool.and_eq_true] at hl
    exact ih hl.1
  | inr _ ih =>
    simp only [Ty.isHeapless, Bool.and_eq_true] at hl
    exact ih hl.2
  | dtor _ _ ih => exact ih hl
  | _ => simp [Ty.isHeapless] at hl

/-- AGORA-1274: the callee frame `c` of a call whose result binding `x` is
    typed: a derivation of `c` with `Inv` and `HZ`, `x` on none of its
    scopes and typed by the callee's result type. `Keep` keeps `x`'s type
    through each of `c`'s steps, so at the call's end the value `x` holds is
    well formed at `fn.resTy` (`SlotOK`). -/
def CBund (P : Prog) (m : Mem) (x : Var) (fn : Fn) (c : Stmt) : Prop :=
  ∃ ξ Γ F Δ, StmtT P ξ Γ F c Δ ∧ A2.Inv m Γ F c ∧ A2.HZ m Γ c ∧ x ∉ c.spine ∧
    ∃ E, Γ x = some E ∧ E.ty = fn.resTy

/-- A step of the callee frame keeps its bundle: `x`, off its scopes, keeps
    its type (`Keep`), and stays off them. -/
theorem CBund.step {P : Prog} (hP : ProgOK P) {m m' : Mem} {x : Var} {fn : Fn} {c c' : Stmt}
    (h : CBund P m x fn c) (hcd : MemCodes P m) (hst : Step P m c (.ok m' c')) :
    CBund P m' x fn c' := by
  obtain ⟨ξ, Γ, F, Δ, ht, hi, hz, hxs, E, hE, hty⟩ := h
  obtain ⟨Γ', ht', hi', hk, hz', -⟩ := preservationC hP ht hcd hi hst hz
  obtain ⟨hxs', E', hE', -, hty', -⟩ := hk.1 x E hE hxs
  exact ⟨ξ, Γ', F, Δ, ht', hi', hz', hxs', E', hE', hty'.trans hty⟩

/-- …and the sweep after a step. -/
theorem CBund.sweepD {P : Prog} {m : Mem} {x : Var} {fn : Fn} {c : Stmt} (h : CBund P m x fn c) :
    CBund P m.sweepD x fn c := by
  obtain ⟨ξ, Γ, F, Δ, ht, hi, hz, hxs, E, hE, hty⟩ := h
  exact ⟨ξ, Γ, F, Δ, ht, hi.sweepD, hz.sweepD, hxs, E, hE, hty⟩

/-- **What the bundle gives**: a value `x` owns is well formed at the
    callee's result type (`SlotOK`), so a heapless one has no block
    (`WFv.ids_nil_of_isHeapless`). -/
theorem CBund.wfv {P : Prog} {m : Mem} {x : Var} {fn : Fn} {c : Stmt} (h : CBund P m x fn c)
    {v : Val} (hx : m.st x = some ⟨true, some v⟩) : WFv fn.resTy v := by
  obtain ⟨_, Γ, F, _, _, hi, _, _, E, hE, hty⟩ := h
  obtain ⟨sl, hsl, _, hok⟩ := hi.slot x E hE
  rw [hx] at hsl; cases hsl
  rw [← hty]; exact (hok.2.1 rfl).2.1 v rfl

/-- The callee frame's bundle from a derivation of `.seq c k` in which `x`,
    off `c`'s scopes, has the callee's result type: the first part's
    derivation, its context `x`'s type kept through weakening. -/
theorem CBund.of_seq {P : Prog} {ξ : Exits} {Γ : Ctx} {F : List Var} {Δ : Ctx} {m : Mem}
    {x : Var} {fn : Fn} {c k : Stmt} {E : Entry}
    (ht : StmtT P ξ Γ F (.seq c k) Δ) (hi : A2.Inv m Γ F (.seq c k)) (hz : A2.HZ m Γ (.seq c k))
    (hx : Γ x = some E) (hty : E.ty = fn.resTy) (hxs : x ∉ c.spine) : CBund P m x fn c := by
  obtain ⟨Z, hz⟩ := hz
  generalize hs : Stmt.seq c k = s0 at ht hi hz
  induction ht generalizing E with
  | seq _ ha _ _ _ => cases hs; exact ⟨_, _, _, _, ha, hi.seqIn, ⟨Z, hz.seqIn⟩, hxs, E, hx, hty⟩
  | sub hw _ _ ih =>
    obtain ⟨E0, h0, hw0⟩ := hw.get hx
    exact ih h0 (hw0.1.trans hty) hs (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
  | _ => cases hs

/-- …and from one of a call's start, `.scope x (.seq c k)`, `x` typed by the
    callee's result type (`A2.CallTy`): `x` is off `c`'s scopes, as the
    scope's own binding (`Inv.spineNd`). -/
theorem CBund.of_scope {P : Prog} {ξ : Exits} {Γ : Ctx} {F : List Var} {Δ : Ctx} {m : Mem}
    {x : Var} {fn : Fn} {c k : Stmt} {E : Entry}
    (ht : StmtT P ξ Γ F (.scope x (.seq c k)) Δ) (hi : A2.Inv m Γ F (.scope x (.seq c k)))
    (hz : A2.HZ m Γ (.scope x (.seq c k))) (hx : Γ x = some E) (hty : E.ty = fn.resTy) :
    CBund P m x fn c := by
  have hxs : x ∉ c.spine := by
    have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
  obtain ⟨Z, hz⟩ := hz
  generalize hs : Stmt.scope x (.seq c k) = s0 at ht hi hz
  induction ht generalizing E with
  | scope hE _ hb _ _ =>
    cases hs
    obtain ⟨E1, hx1, hnrb⟩ := hE
    rw [hx] at hx1; cases hx1
    exact CBund.of_seq hb (hi.scopeIn hx hnrb) ⟨Z, hz.scopeIn⟩ hx hty hxs
  | sub hw _ _ ih =>
    obtain ⟨E0, h0, hw0⟩ := hw.get hx
    exact ih h0 (hw0.1.trans hty) hs (hi.weaker hw) (hz.of_rootb hw.rootb_eq)
  | _ => cases hs

/-- Every caller slot other than `x` stays covered while `c` runs `x`'s
    destructor cleanup (AGORA-1245). -/
def DtEndRun (S : List Var) (x : Var) (M m : Mem) (c : Stmt) : Prop :=
  ∀ y ∈ S, y ≠ x → CovA false M y m c ∧ y ∉ c.nmx ∧ y < m.nv

/-- **The caller's relation to its frame**: off a call, `FrameRelR` and
    `JReg` at the store; while a call runs, both at the call's start, with
    the result binding not registered yet, and `MidCall` at the store, the
    result binding owning nothing at the start, and tracked through the
    call (`XInv`); while a destructor a reap put in front runs, both at the
    store it was reaped at, and `DtRun` at the store; while `chan_new`'s
    queue/flag/pair/lockNew steps run, both at the store before the queue
    was allocated, and `ChanNewInv` at the store; while a `scopeD`'s
    destructor cleanup runs, both at its snapshot store with `DtEndRun`. -/
def RelK (P : Prog) (own : Var → Bool) (S R : List Var) (s : SK) (m : Mem) (st : D.JState) (ownMap : Nat → List Nat) : Prop :=
  match s.call? with
  | some (x, fn, M, c) =>
      FrameRelR S R M st ownMap ∧ JRegX own S x M st ∧ x ∉ st.jr.map Prod.fst ∧
        MidCall own S x M m c ∧ ¬ Owns M x ∧ x ∈ S ∧ InCall c ∧
        M.st x = some ⟨fn.resOwn, none⟩ ∧ XInv M x fn m c ∧ OwnAgree own S M ∧
        -- (AGORA-1274) an owned result the binding takes unflagged: typed
        (own x = false → fn.resOwn = true → CBund P m x fn c)
  | none =>
    match s.dt? with
    | some (M, c) => FrameRelR S R M st ownMap ∧ JReg own S M st ∧ DtRun S M m c ∧ InCall c ∧
        OwnAgree own S M
    | none =>
      match s.cn? with
      | some (stg, q, k, p, _, _, M, c) =>
          FrameRelR S R M st ownMap ∧ JReg own S M st ∧ OwnAgree own S M ∧
          match c with
          | [] => ChanNewInv stg S q k p M m
          | d :: ds => (∀ d' ∈ d :: ds, DtorS d') ∧ (∀ d' ∈ ds, d'.src = true ∨ ∃ r g, d' = .scopeD r g .skip) ∧
              ∃ M0, ChanNewInv stg S q k p M M0 ∧
              ∀ y ∈ S, CovA false M0 y m d ∧ (∀ d' ∈ d :: ds, y ∉ d'.nmx) ∧ y < m.nv
      | none =>
        match s.de? with
        | some ⟨x, M, c⟩ =>
            FrameRelR S R M st ownMap ∧ JReg own S M st ∧ DtEndRun S x M m c.stmt ∧
            OwnAgree own S M ∧ x ∈ S ∧ M.st x ≠ none
        | none => FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m

theorem RelK.of_noMid {S R : List Var} {s : SK} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hs : s.noMid) :
    RelK P own S R s m st ownMap ↔ FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := by
  simp only [RelK, SK.call?_of_noMid hs, SK.dt?_of_noMid hs, SK.cn?_of_noMid hs, SK.de?_of_noMid hs]

/-- **A frame in flight closes**: if every caller slot is kept (`KO`) from
    the store `M` the frame is related at to `m`, it is related at `m`. -/
theorem close_ko {own : Var → Bool} {S R : List Var} {M m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R M st ownMap) (hj : JReg own S M st)
    (hko : ∀ y ∈ S, KO (M.st y) (m.st y)) (hh : HeapOK m) :
    ∃ ownMap', FrameRelR S R m st ownMap' ∧ JReg own S m st := by
  obtain ⟨ow', hr'⟩ := frameRelR_reown hr (fun y hy => owns_iff_of_ko (hko y hy))
    (fun y hy hfy v hv =>
      have hyR : y ∉ R := fun h => hr.disj y h hy
      heapless_of_koa hr.rel hy (by simpa [scrub, hyR] using hfy) (hko y hy) hv) hh
  refine ⟨ow', hr', fun y hy => ⟨?_, ?_⟩⟩
  · rw [← (isSome_iff_of_koa (hko y hy))]; exact (hj y hy).1
  · rw [← (owns_iff_of_ko (hko y hy))]; exact (hj y hy).2

/-- `tie_lift` for one operation on variables of the frame. -/
theorem lift1 {S R : List Var} {m m' : Mem} {st : D.JState} {ownMap ownMap' : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {o : D.Op} (ho : ∀ y ∈ o.slots, y ∈ S)
    {fr' : D.Fr} {live' : List Nat} (hst : D.stepC (scrub R st.fr) st.live o = some (fr', live'))
    (hrel : FrameRel S m' fr' live' ownMap') :
    ∃ st', runJOps [o.toJOp] st = some st' ∧ FrameRelR S R m' st' ownMap' := by
  obtain ⟨st', h1, -, h2⟩ := tie_lift hr (os := [o])
    (fun o' ho' y hy hyR => by
      simp only [List.mem_singleton] at ho'; subst ho'; exact hr.disj y hyR (ho y hy))
    (by rw [runOpsC_one]; exact hst) hrel
  exact ⟨st', h1, h2⟩

/-- `tie_lift` for two operations on variables of the frame. -/
theorem lift2 {S R : List Var} {m m' : Mem} {st : D.JState} {ownMap ownMap' : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) {o1 o2 : D.Op} (ho : ∀ o ∈ [o1, o2], ∀ y ∈ o.slots, y ∈ S)
    {fr' : D.Fr} {live' : List Nat}
    (hst : runOpsC [o1, o2] (scrub R st.fr) st.live = some (fr', live'))
    (hrel : FrameRel S m' fr' live' ownMap') :
    ∃ st', runJOps [o1.toJOp, o2.toJOp] st = some st' ∧ FrameRelR S R m' st' ownMap' := by
  obtain ⟨st', h1, -, h2⟩ := tie_lift hr (os := [o1, o2])
    (fun o' ho' y hy hyR => hr.disj y hyR (ho o' ho' y hy)) hst hrel
  exact ⟨st', h1, h2⟩

theorem some_of_set {m : Mem} {x z : Var} {sl : A2.Slot} (h : m.st z ≠ none) :
    (m.set x sl).st z ≠ none := by
  by_cases hzx : z = x
  · subst hzx; simp [Mem.set]
  · simpa [Mem.set, upd_ne _ _ hzx] using h

theorem set_some {m : Mem} {x : Var} {sl : A2.Slot} : (m.set x sl).st x ≠ none := by
  simp [Mem.set]

theorem ownBit_set_ne {m : Mem} {x z : Var} {sl : A2.Slot} (hzx : z ≠ x) :
    OwnBit (m.set x sl) z ↔ OwnBit m z := by
  simp [OwnBit, Mem.set, upd_ne _ _ hzx]

theorem ownBit_set {m : Mem} {x : Var} {v : Option Val} : OwnBit (m.set x ⟨true, v⟩) x :=
  ⟨v, by simp [Mem.set]⟩

theorem not_ownBit_set {m : Mem} {x : Var} {v : Option Val} :
    ¬ OwnBit (m.set x ⟨false, v⟩) x := fun ⟨w, hw⟩ => by simp [Mem.set] at hw

/-! ## What is in flight, and since when

A state is read as an `SK`, and a statement may be read as more than one. So
what is in flight is told by the run: the step it began at, and that all the
run has done since is what is in flight there. -/

/-- What is in flight in a body: the code around it, what it has to be while
    it runs, and itself. -/
def SK.flight : SK → Option ((Stmt → Stmt) × (Stmt → Prop) × Stmt)
  | .seq a b => a.flight.map fun o => (fun c => .seq (o.1 c) b.stmt, o.2)
  | .scope x s => s.flight.map fun o => (fun c => .scope x (o.1 c), o.2)
  | .rbind p s => s.flight.map fun o => (fun c => .rbind p (o.1 c), o.2)
  | .scopeD x f s => s.flight.map fun o => (fun c => .scopeD x f (o.1 c), o.2)
  | .block s => s.flight.map fun o => (fun c => .block (o.1 c), o.2)
  | .wrapEnd hd (some p) s => s.flight.map fun o => (fun c => .frozen hd [] (.rbind p (o.1 c)), o.2)
  | .wrapEnd hd none s => s.flight.map fun o => (fun c => .frozen hd [] (o.1 c), o.2)
  | .mid x _ _ w c k => some (fun c => .scope x (.seq (callWrap w c) k.stmt), InCall, c)
  | .dtor _ c k => some (fun c => .seq c k.stmt, InCall, c)
  | .dtorEnd _ _ c => some (fun c => c, InCall, c.stmt)
  | .chanNewMid stg q k p x el M c b =>
      some (fun c => c, fun c => ∃ stg M ds, c = (SK.chanNewMid stg q k p x el M ds b).stmt,
        (SK.chanNewMid stg q k p x el M c b).stmt)
  | _ => none

theorem SK.flight_stmt : ∀ {s : SK} {C : Stmt → Stmt} {K : Stmt → Prop} {c : Stmt},
    s.flight = some (C, K, c) → s.stmt = C c := by
  intro s
  induction s with
  | seq _ _ ih _ | scope _ _ ih | rbind _ _ ih | scopeD _ _ _ ih | block _ ih =>
    intro C K c h
    simp only [SK.flight, Option.map_eq_some_iff] at h
    obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := h
    cases h2
    simp only [SK.stmt, ih h1]
  | wrapEnd hd rb _ ih =>
    intro C K c h
    cases rb <;>
    · simp only [SK.flight, Option.map_eq_some_iff] at h
      obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := h
      cases h2
      simp only [SK.stmt, ih h1]
  | mid | dtor | dtorEnd | chanNewMid => intro C K c h; cases h; rfl
  | _ => intro C K c h; cases h

theorem SK.flight_of_noMid {s : SK} (h : s.noMid) : s.flight = none := by
  induction s with
  | seq _ _ ih _ => simp [SK.flight, ih h.1]
  | scope _ _ ih | rbind _ _ ih | scopeD _ _ _ ih | block _ ih => simp [SK.flight, ih h]
  | mid | dtor | dtorEnd | chanNewMid | wrapEnd => cases h
  | _ => rfl

/-- **Something begins**: the next statement of `t` is one that puts code `c`
    in flight, with `C` around it, and `K` is what it is while it runs:

    * a call: the callee, in the scope of the result's binding, ahead of the
      rest of the body;
    * a reap: the orphan's destructor, ahead of the source code `u`;
    * the end of a scope with a destructor: the destructor;
    * `chan_new`: its four bindings, which the compiled code makes in one call. -/
inductive Starts : Stmt → (Stmt → Stmt) → Stmt → (Stmt → Prop) → Prop
  | call {x : Var} {f : Nat} {args : List Var} {k c : Stmt} :
      Starts (.letcall x f args k) (fun c => .scope x (.seq c k)) c InCall
  | callc {x g : Var} {j σ : Nat} {zs hd : List Var} {p : Var} {k c : Stmt} :
      Starts (.callc x g j σ zs k) (fun c => .scope x (.seq (.frozen hd [] (.rbind p c)) k)) c InCall
  | reap {u : Stmt} {v : Var} {f : Nat} : u.src = true →
      Starts u (fun c => .seq c u) (.scopeD v f .skip) InCall
  | ends {x : Var} {f : Nat} {c : Stmt} : Starts (.scopeD x f .skip) (fun c => c) c InCall
  | chan {q k p x : Var} {el : Ty} {b : SK} {c : Stmt} :
      Starts (SK.letChanNew q k p x el b).stmt (fun c => c) c
        (fun c => ∃ stg M ds, c = (SK.chanNewMid stg q k p x el M ds b).stmt)
  | seqL {t : Stmt} {C : Stmt → Stmt} {c : Stmt} {K : Stmt → Prop} (b : Stmt) : Starts t C c K →
      Starts (.seq t b) (fun c => .seq (C c) b) c K
  | scope {t : Stmt} {C : Stmt → Stmt} {c : Stmt} {K : Stmt → Prop} (x : Var) : Starts t C c K →
      Starts (.scope x t) (fun c => .scope x (C c)) c K
  | rbind {t : Stmt} {C : Stmt → Stmt} {c : Stmt} {K : Stmt → Prop} (p : Var) : Starts t C c K →
      Starts (.rbind p t) (fun c => .rbind p (C c)) c K
  | frozen {t : Stmt} {C : Stmt → Stmt} {c : Stmt} {K : Stmt → Prop} (z io : List Var) :
      Starts t C c K → Starts (.frozen z io t) (fun c => .frozen z io (C c)) c K
  | scopeD {t : Stmt} {C : Stmt → Stmt} {c : Stmt} {K : Stmt → Prop} (x : Var) (f : Nat) :
      Starts t C c K → Starts (.scopeD x f t) (fun c => .scopeD x f (C c)) c K
  | block {t : Stmt} {C : Stmt → Stmt} {c : Stmt} {K : Stmt → Prop} : Starts t C c K →
      Starts (.block t) (fun c => .block (C c)) c K

/-- What is in flight after a step was before it, and the step is one of its
    own, or began in it. -/
def Took (P : Prog) (m : Mem) (s : SK) (m' : Mem) (s2 : SK) : Prop :=
  ∀ C K c, s2.flight = some (C, K, c) →
    (∃ c0, s.flight = some (C, K, c0) ∧ Step P m c0 (.ok m' c)) ∨ Starts s.stmt C c K

theorem Took.of_none {P : Prog} {m m' : Mem} {s s2 : SK} (h : s2.flight = none) :
    Took P m s m' s2 := fun C K c h2 => by rw [h] at h2; cases h2

theorem Took.of_noMid {P : Prog} {m m' : Mem} {s s2 : SK} (h : s2.noMid) : Took P m s m' s2 :=
  .of_none (SK.flight_of_noMid h)

theorem Took.reap {P : Prog} {m m' M : Mem} {s : SK} {v : Var} {f : Nat} (h : s.stmt.src = true) :
    Took P m s m' (.dtor M (.scopeD v f .skip) s) := fun C K c h2 => by cases h2; exact .inr (.reap h)

theorem Took.ends {P : Prog} {m m' M : Mem} {x : Var} {f : Nat} {c : DtorC x} :
    Took P m (.scopeD x f .skip) m' (.dtorEnd x M c) := fun C K c h2 => by cases h2; exact .inr .ends

theorem Took.seq {P : Prog} {m m' : Mem} {a a2 : SK} (h : Took P m a m' a2) (b : SK) :
    Took P m (.seq a b) m' (.seq a2 b) := fun C K c hf => by
  simp only [SK.flight, Option.map_eq_some_iff] at hf
  obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := hf
  cases h2
  rcases h _ _ _ h1 with ⟨c1, h3, h4⟩ | h3
  · exact .inl ⟨c1, by simp [SK.flight, h3], h4⟩
  · exact .inr (.seqL _ h3)

theorem Took.scope {P : Prog} {m m' : Mem} {a a2 : SK} (h : Took P m a m' a2) (x : Var) :
    Took P m (.scope x a) m' (.scope x a2) := fun C K c hf => by
  simp only [SK.flight, Option.map_eq_some_iff] at hf
  obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := hf
  cases h2
  rcases h _ _ _ h1 with ⟨c1, h3, h4⟩ | h3
  · exact .inl ⟨c1, by simp [SK.flight, h3], h4⟩
  · exact .inr (.scope _ h3)

theorem Took.rbind {P : Prog} {m m' : Mem} {a a2 : SK} (h : Took P m a m' a2) (x : Var) :
    Took P m (.rbind x a) m' (.rbind x a2) := fun C K c hf => by
  simp only [SK.flight, Option.map_eq_some_iff] at hf
  obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := hf
  cases h2
  rcases h _ _ _ h1 with ⟨c1, h3, h4⟩ | h3
  · exact .inl ⟨c1, by simp [SK.flight, h3], h4⟩
  · exact .inr (.rbind _ h3)

theorem Took.scopeD {P : Prog} {m m' : Mem} {a a2 : SK} (h : Took P m a m' a2) (x : Var) (f : Nat) :
    Took P m (.scopeD x f a) m' (.scopeD x f a2) := fun C K c hf => by
  simp only [SK.flight, Option.map_eq_some_iff] at hf
  obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := hf
  cases h2
  rcases h _ _ _ h1 with ⟨c1, h3, h4⟩ | h3
  · exact .inl ⟨c1, by simp [SK.flight, h3], h4⟩
  · exact .inr (.scopeD _ _ h3)

theorem Took.block {P : Prog} {m m' : Mem} {a a2 : SK} (h : Took P m a m' a2)  :
    Took P m (.block a) m' (.block a2) := fun C K c hf => by
  simp only [SK.flight, Option.map_eq_some_iff] at hf
  obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := hf
  cases h2
  rcases h _ _ _ h1 with ⟨c1, h3, h4⟩ | h3
  · exact .inl ⟨c1, by simp [SK.flight, h3], h4⟩
  · exact .inr (.block h3)

theorem Took.wrapS {P : Prog} {m m' : Mem} {a a2 : SK} (h : Took P m a m' a2) (hd : List Var) (p : Var) :
    Took P m (.wrapEnd hd (some p) a) m' (.wrapEnd hd (some p) a2) := fun C K c hf => by
  simp only [SK.flight, Option.map_eq_some_iff] at hf
  obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := hf
  cases h2
  rcases h _ _ _ h1 with ⟨c1, h3, h4⟩ | h3
  · exact .inl ⟨c1, by simp [SK.flight, h3], h4⟩
  · exact .inr (.frozen _ _ (.rbind _ h3))

theorem Took.wrapN {P : Prog} {m m' : Mem} {a a2 : SK} (h : Took P m a m' a2) (hd : List Var) :
    Took P m (.wrapEnd hd none a) m' (.wrapEnd hd none a2) := fun C K c hf => by
  simp only [SK.flight, Option.map_eq_some_iff] at hf
  obtain ⟨⟨C0, K0, c0⟩, h1, h2⟩ := hf
  cases h2
  rcases h _ _ _ h1 with ⟨c1, h3, h4⟩ | h3
  · exact .inl ⟨c1, by simp [SK.flight, h3], h4⟩
  · exact .inr (.frozen _ _ h3)

/-- **In flight since a step of the run**: from `t` the run came to a
    statement that begins it (`Starts`), took that step, and all its steps
    since are steps of what began, now `c`, with `C` around it. -/
def Began (P : Prog) (m : Mem) (t : Stmt) (m' : Mem) (C : Stmt → Stmt) (K : Stmt → Prop)
    (c : Stmt) : Prop :=
  ∃ m1 t1 c0 m2, Go P m t m1 t1 ∧ Starts t1 C c0 K ∧ Step P m1 t1 (.ok m2 (C c0)) ∧
    Go P m2.sweepD c0 m' c

/-- `Took` over a run. -/
def Since (P : Prog) (m : Mem) (s : SK) (m' : Mem) (s2 : SK) : Prop :=
  ∀ C K c, s2.flight = some (C, K, c) →
    (∃ c0, s.flight = some (C, K, c0) ∧ Go P m c0 m' c) ∨ Began P m s.stmt m' C K c

theorem Since.refl {P : Prog} {m : Mem} {s : SK} : Since P m s m s :=
  fun _ _ c h => .inl ⟨c, h, .refl⟩

theorem Took.since {P : Prog} {m m1 : Mem} {s s1 : SK} (h : Took P m s m1 s1)
    (hst : Step P m s.stmt (.ok m1 s1.stmt)) : Since P m s m1.sweepD s1 := fun C K c hf => by
  rcases h _ _ _ hf with ⟨c0, h1, h2⟩ | h1
  · exact .inl ⟨c0, h1, .step h2 .refl⟩
  · rw [SK.flight_stmt hf] at hst
    exact .inr ⟨m, s.stmt, c, m1, .refl, h1, hst, .refl⟩

theorem Since.trans {P : Prog} {m m1 m2 : Mem} {s s1 s2 : SK} (h : Since P m s m1 s1)
    (hg : Go P m s.stmt m1 s1.stmt) (h2 : Since P m1 s1 m2 s2) : Since P m s m2 s2 :=
  fun C K c hf => by
    rcases h2 _ _ _ hf with ⟨c1, h3, h4⟩ | ⟨m3, t3, c3, m4, h3, h4, h5, h6⟩
    · rcases h _ _ _ h3 with ⟨c0, h5, h6⟩ | ⟨m3, t3, c3, m4, h5, h6, h7, h8⟩
      · exact .inl ⟨c0, h5, h6.trans h4⟩
      · exact .inr ⟨m3, t3, c3, m4, h5, h6, h7, h8.trans h4⟩
    · exact .inr ⟨m3, t3, c3, m4, hg.trans h3, h4, h5, h6⟩

/-- **A reap off a call**: a destructor frame goes in front of source code
    `s`. The caller's frame runs nothing; it stays related at the store the
    reap left, each caller slot covered on the frame (`cov_reap`). -/
theorem reap_low {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var} {s : SK}
    {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hwf : s.WF) (hsrc : s.stmt.src = true) (hcl : s.CallsHl P S R own hl)
    (hS : ∀ x ∈ s.ovars P, x ∈ S) (hlt : ∀ y ∈ S, y < m.nv) (hr : FrameRelR S R m st ownMap)
    (hj : JReg own S m st) (ho : OwnAgree own S m) {p : Val} {f : Nat} {bl : Nat → Option Blk} :
    ∃ s2 : SK, s2.stmt = .seq (.scopeD m.nv f .skip) s.stmt ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧
      (∀ x ∈ s2.ovars P, x ∈ S) ∧ ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧
        RelK P own S R s2 { (m.set m.nv ⟨true, some p⟩) with nv := m.nv + 1, blk := bl } st' ownMap' := by
  have hn := SK.noMid_of_src hwf hsrc
  refine ⟨.dtor m (.scopeD m.nv f .skip) s, rfl, ⟨rfl, rfl, hn⟩, hcl, hS, [], st, ownMap,
    fun _ p2 h2 => by cases h2 with | dtor hq => exact hq, rfl, ?_⟩
  simp only [RelK, SK.call?, SK.dt?]
  refine ⟨hr, hj, fun y hy => ⟨covA_reap (any := false) (.inl rfl) (hlt y hy), nmx_reap (hlt y hy), ?_⟩,
    .scopeD _ _ _, ho⟩
  show y < m.nv + 1
  exact Nat.lt_succ_of_lt (hlt y hy)

theorem reap_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var} {s : SK}
    {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hwf : s.WF) (hsrc : s.stmt.src = true) (hcl : s.CallsHl P S R own hl)
    (hS : ∀ x ∈ s.ovars P, x ∈ S) (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R s m st ownMap)
    {p : Val} {f : Nat} {bl : Nat → Option Blk} :
    ∃ s2 : SK, s2.stmt = .seq (.scopeD m.nv f .skip) s.stmt ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧
      (∀ x ∈ s2.ovars P, x ∈ S) ∧ ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧
        RelK P own S R s2 { (m.set m.nv ⟨true, some p⟩) with nv := m.nv + 1, blk := bl } st' ownMap' :=
  have h := (RelK.of_noMid (SK.noMid_of_src hwf hsrc)).mp hr
  reap_low hwf hsrc hcl hS hlt h.1 h.2.1 h.2.2

/-- A step of a body behind a destructor frame in flight is a step of the
    frame. -/
theorem dtor_step {P : Prog} {m m' : Mem} {c k t : Stmt} (h : Step P m (.seq c k) (.ok m' t))
    (hc : InCall c) : ∃ c', t = .seq c' k ∧ Step P m c (.ok m' c') := by
  cases h with
  | seqL h1 => exact ⟨_, rfl, h1⟩
  | seqSkip => cases hc
  | reap hs _ _ => simp [Stmt.src, hc.src] at hs

/-! ## Blocks, exits and assignments (AGORA-1127)

A block runs its body in place (`blockIn`), ends with it, or is left by an
exit of it (`blockExit`). What an exit leaves behind is the ends of the
scopes it leaves, around `skip`: a body with nothing in flight, each of
whose ways is the rest of a way through the block's body that takes the
exit (`SK.exitAt`). No exit reaches into a call or a destructor in flight
(`SK.WF` asks their insides `exitFree`), so the frame stays as it was. An
exit itself has no step of its own: its block takes it.

An assignment drops what its slot held and puts the new value there
(`Step.assign`). A borrowing slot owns nothing before or after it, so the
frame and the journal stay (`relK_set_unowned`). An owning slot is
dropped, then the owner moves in (`tie_dropSlot`, `tie_letv_move`); its
own bit stays set, so its registration stays. -/

/-- **An exit of a body**: what an exit that leaves `n` blocks around `s`
    leaves behind is a body too, the ends of the scopes it leaves around
    `skip`, with nothing in flight; each way through it is the rest of a way
    through `s` that takes the exit. Nothing is in flight in `s`. -/
theorem SK.exitAt {P : Prog} {own : Var → Bool} {rv : Var → Option Var} {S R hl : List Var} :
    ∀ (s : SK) {n : Nat} {e : Stmt}, s.WF → s.CallsHl P S R own hl → ExitAt s.stmt n e →
      ∃ e' : SK, e'.stmt = e ∧ e'.noMid ∧ e'.CallsHl P S R own hl ∧ (∀ x ∈ e'.ovars P, x ∈ s.ovars P) ∧
        e'.hlVars = [] ∧ s.call? = none ∧ s.dt? = none ∧ s.cn? = none ∧ s.de? = none ∧
        ∀ o p, LowK P own rv e' o p → o = .fin ∧ LowK P own rv s (.ex n) p := by
  intro s
  induction s with
  | exit =>
    intro n e _ _ h
    cases h
    exact ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, rfl, rfl, rfl, rfl, rfl,
      fun o p hl => by cases hl; exact ⟨rfl, .exit⟩⟩
  | seq a b iha _ =>
    intro n e hwf hcl h
    cases h with
    | seq ha =>
      obtain ⟨e', h1, h2, h3, h4, hhl, h5, h6, h7, hde, h8⟩ := iha hwf.1 hcl.1 ha
      exact ⟨e', h1, h2, h3, fun x hx => List.mem_append_left _ (h4 x hx), hhl, h5, h6, h7, hde,
        fun o p hl => ⟨(h8 o p hl).1, .seqX (h8 o p hl).2⟩⟩
  | scope x s ih =>
    intro n e hwf hcl h
    cases h with
    | scope hs =>
      obtain ⟨e', h1, h2, h3, h4, hhl, h5, h6, h7, hde, h8⟩ := ih hwf hcl hs
      refine ⟨.scope x e', by rw [← h1]; rfl, h2, h3, fun y hy => ?_, hhl, h5, h6, h7, hde, fun o p hl => ?_⟩
      · rcases List.mem_cons.mp hy with rfl | hy
        · exact List.mem_cons_self
        · exact List.mem_cons_of_mem _ (h4 y hy)
      · cases hl with
        | scope ho _ hp => obtain ⟨rfl, hp'⟩ := h8 _ _ hp; exact ⟨rfl, .scope ho (by simp) hp'⟩
        | scopeB ho _ hp => obtain ⟨rfl, hp'⟩ := h8 _ _ hp; exact ⟨rfl, .scopeB ho (by simp) hp'⟩
        | scopeS hp => cases (h8 _ _ hp).1
  | scopeD x f s ih =>
    intro n e hwf hcl h
    cases h with
    | scopeD hs =>
      obtain ⟨e', h1, h2, h3, h4, hhl, h5, h6, h7, hde, h8⟩ := ih hwf hcl hs
      refine ⟨.scopeD x f e', by rw [← h1]; rfl, h2, h3, fun y hy => ?_, hhl, h5, h6, h7, hde, fun o p hl => ?_⟩
      · rcases List.mem_cons.mp hy with rfl | hy
        · exact List.mem_cons_self
        · exact List.mem_cons_of_mem _ (h4 y hy)
      · cases hl with
        | scopeD _ hp => obtain ⟨rfl, hp'⟩ := h8 _ _ hp; exact ⟨rfl, .scopeD (by simp) hp'⟩
        | scopeDS hp => cases (h8 _ _ hp).1
  | block s ih =>
    intro n e hwf hcl h
    cases h with
    | block hs =>
      obtain ⟨e', h1, h2, h3, h4, hhl, h5, h6, h7, hde, h8⟩ := ih hwf hcl hs
      exact ⟨e', h1, h2, h3, h4, hhl, h5, h6, h7, hde, fun o p hl => ⟨(h8 o p hl).1, .blockX (h8 o p hl).2⟩⟩
  | mid _ _ _ w _ _ =>
    intro n e hwf _ h
    cases h with
    | scope h =>
      cases h with
      | seq h =>
        have h1 := callWrap_exitFree w hwf.1
        rw [exitFree_not_exitAt h] at h1; cases h1
  | dtor =>
    intro n e hwf _ h
    cases h with
    | seq h =>
      have h1 := hwf.2.1
      rw [exitFree_not_exitAt h] at h1; cases h1
  | dtorEnd _ _ c =>
    intro n e hwf _ h
    have h1 : exitFree c.stmt = true := hwf
    have h2 := exitFree_not_exitAt h
    simp [SK.stmt] at h2
    rw [h2] at h1; cases h1
  | chanNewMid stg _ _ _ _ _ _ c _ =>
    intro n e hwf _ h
    have no_ex_wrap : ∀ {rest : Stmt} {n0 : Nat} {e0 : Stmt},
        (∀ n1 e1, ¬ ExitAt rest n1 e1) →
        ¬ ExitAt (c.foldr Stmt.seq rest) n0 e0 := by
      intro rest n0 e0 hno hx
      cases c with
      | nil => exact hno _ _ hx
      | cons d ds =>
        cases hx with
        | seq hd =>
          have h1 := hwf.1 d List.mem_cons_self
          rw [exitFree_not_exitAt hd] at h1; cases h1
    cases stg with
    | zero =>
      cases h with | scope h => cases h with | scope h => cases h with | scope h =>
        exact (no_ex_wrap (fun _ _ hx => by cases hx) h).elim
    | succ stg' =>
      cases stg' with
      | zero =>
        cases h with | scope h => exact (no_ex_wrap (fun _ _ hx => by cases hx) h).elim
      | succ stg'' =>
        cases stg'' with
        | zero =>
          cases h with | scope h => cases h with | scope h =>
            exact (no_ex_wrap (fun _ _ hx => by cases hx) h).elim
        | succ _ =>
          cases h with | scope h => cases h with | scope h => cases h with | scope h =>
            exact (no_ex_wrap (fun _ _ hx => by cases hx) h).elim
  | _ => intro _ _ _ _ h; cases h

/-- Slots that keep their presence in scope and ownership flags keep `JReg`. -/
theorem JReg.of_dom {own : Var → Bool} {S : List Var} {m m' : Mem} {st st' : D.JState}
    (hj : JReg own S m st)
    (hdom : ∀ z ∈ S, (m'.st z).isSome ↔ (m.st z).isSome) (hjr : st'.jr = st.jr)
    (hflg : ∀ z ∈ S, st'.fr.flg z = true ↔ (Owns m' z ∧ own z = true)) :
    JReg own S m' st' := by
  intro z hz
  refine ⟨?_, hflg z hz⟩
  rw [hdom z hz, hjr]
  exact (hj z hz).1

/-- **A borrowing slot given another value**: the frame, the journal and
    the own bits stay. -/
theorem relK_set_unowned {own : Var → Bool} {S R : List Var} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st)
    (ho : OwnAgree own S m) {x : Var} (hx : x ∈ S) {sl : A2.Slot} (hsl : m.st x = some sl)
    (hox : own x = false) (hnx : ¬ Owns m x) (w : Val) :
    FrameRelR S R (m.set x ⟨false, some w⟩) st ownMap ∧
      JReg own S (m.set x ⟨false, some w⟩) st ∧
      OwnAgree own S (m.set x ⟨false, some w⟩) := by
  refine ⟨frameRelR_set hr (.inr ⟨hnx, fun v h => by simp at h⟩),
    hj.of_dom (fun z _ => ?_) rfl (fun z hz => ?_),
    ho.set ⟨fun ht => (by rw [hox] at ht; cases ht), fun _ hf => by cases hf⟩⟩
  · by_cases hzx : z = x
    · subst hzx; simp [Mem.set, hsl]
    · simp [Mem.set, upd_ne _ _ hzx]
  · by_cases hzx : z = x
    · subst hzx; rw [(hj z hz).2]; simp [hox]
    · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]

theorem Mem.remove_set_set {m : Mem} {x y : Var} {a : Nat → Bool} {T V : A2.Slot} :
    ((({ m with alloc := a } : Mem).remove x).set y T).set x V =
      ({ (m.set y T) with alloc := a } : Mem).set x V := by
  simp only [Mem.set, Mem.remove]
  congr 1
  funext z
  simp only [A2.upd]
  by_cases hzx : z = x
  · simp [hzx]
  · by_cases hzy : z = y <;> simp [hzx, hzy]

/-- Dropping a slot with `own x = false` frees no heap addresses (`a' = m.alloc`). -/
theorem dropSlot_alloc_of_heapless {own : Var → Bool} {S : List Var} {m : Mem}
    (ho : OwnAgree own S m) {x : Var} (hx : x ∈ S) (hox : own x = false)
    {sl : A2.Slot} (hsl : m.st x = some sl) {a' : Nat → Bool} (hd : DropSlot m.alloc sl a') :
    a' = m.alloc := by
  cases hd with
  | owned hf =>
    have hids := (ho x hx _ hsl).2 hox rfl _ rfl
    rw [(frees_eq_clearIds.1 hf).1, hids]; rfl
  | moved => rfl
  | borrowed => rfl

/-- The step of an assignment from an expression into a borrowing slot: it
    runs no operation, and the slot owns nothing before or after. -/
theorem assignExpr_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {e : Expr} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.assignExpr x e).stmt (.ok m' s')) (hwf : (SK.assignExpr x e).WF)
    (hcl : (SK.assignExpr x e).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.assignExpr x e).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (.assignExpr x e) m st ownMap) :
    Lost P S m (SK.assignExpr x e).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.assignExpr x e) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | assign _ hev hsl hd =>
    cases hev
    rename_i n _
    have hox : own x = false := hcl.1
    have ha := dropSlot_alloc_of_heapless ho hx hox hsl hd
    have hfx : st.fr.flg x = false := by
      cases hf : st.fr.flg x
      · rfl
      · have := ((hj x hx).2.mp hf).2; rw [hox] at this; cases this
    have hnx : ¬ Owns (m.set x ⟨true, none⟩) x := fun ⟨v, hv⟩ => by simp [Mem.set] at hv
    cases hd with
    | owned _ =>
      have hr0 := frameRelR_clear_heapless hr hx hfx
      have hr1 := frameRelR_set hr0 (x := x) (sl := ⟨false, some (.int n)⟩) (.inr ⟨hnx, fun _ h => by simp at h⟩)
      rw [ha]
      have hmEq : ({ m with alloc := m.alloc } : Mem).set x ⟨false, some (.int n)⟩ =
          (m.set x ⟨true, none⟩).set x ⟨false, some (.int n)⟩ := by
        simp [Mem.set]; funext z; by_cases hzx : z = x <;> simp [A2.upd, hzx]
      rw [← hmEq] at hr1
      refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
        fun _ p2 h2 => by cases h2; exact .assignExpr, rfl, hr1,
        hj.of_dom (fun z _ => by by_cases hzx : z = x <;> simp [Mem.set, upd_ne, hzx, hsl]) rfl
          (fun z hz => by
            by_cases hzx : z = x
            · subst hzx; rw [(hj z hz).2]; simp [hox]
            · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]),
        by
          intro z hz sl' h'
          by_cases hzx : z = x
          · subst hzx; simp [Mem.set] at h'; subst h'
            exact ⟨fun ht => (by rw [hox] at ht; cases ht), fun _ hf => by cases hf⟩
          · exact ho z hz sl' (by simpa [Mem.set, upd_ne _ _ hzx] using h')⟩
    | moved =>
      have hnx0 : ¬ Owns m x := fun ⟨v, hv⟩ => by rw [hsl] at hv; cases hv
      obtain ⟨hr', hj', ho'⟩ := relK_set_unowned hr hj ho hx hsl hox hnx0 _
      exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
        fun _ p2 h2 => by cases h2; exact .assignExpr, rfl, hr', hj', ho'⟩
    | borrowed =>
      have hnx0 : ¬ Owns m x := fun ⟨v, hv⟩ => by rw [hsl] at hv; cases hv
      obtain ⟨hr', hj', ho'⟩ := relK_set_unowned hr hj ho hx hsl hox hnx0 _
      exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
        fun _ p2 h2 => by cases h2; exact .assignExpr, rfl, hr', hj', ho'⟩

/-- **An owning slot given a new value in place** (a push/edit into its `Vec`,
    whose value carries heap addresses `v.ids ≠ []`): every slot owns exactly
    when it did, so the frame relates to the same D state (`frameRelR_reown`),
    and the journal and `OwnAgree` stay. -/
theorem relK_reval {own : Var → Bool} {S R : List Var} {m m' : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st)
    (ho : OwnAgree own S m) {x : Var} {v v' : Val}
    (hx : m.st x = some ⟨true, some v⟩) (hv_ne : v.ids ≠ [])
    (hx' : m'.st x = some ⟨true, some v'⟩)
    (hz : ∀ z, z ≠ x → m'.st z = m.st z) (hh : HeapOK m') :
    ∃ ownMap', FrameRelR S R m' st ownMap' ∧ JReg own S m' st ∧ OwnAgree own S m' := by
  have hown : ∀ z ∈ S, Owns m z ↔ Owns m' z := by
    intro z _
    by_cases hzx : z = x
    · subst hzx; exact ⟨fun _ => ⟨v', hx'⟩, fun _ => ⟨v, hx⟩⟩
    · simp only [Owns, hz z hzx]
  have hhl : ∀ z ∈ S, st.fr.flg z = false → ∀ w, m'.st z = some ⟨true, some w⟩ → w.ids = [] := by
    intro z hzS hfz w hw
    by_cases hzx : z = x
    · subst hzx
      rcases (ownIff_of (hr.rel.ownIff z hzS)).1 v hx with ⟨h0, _⟩ | ⟨_, _, _, ht, _⟩
      · exact absurd h0 hv_ne
      · simp [scrub, hfz] at ht
    · rw [hz z hzx] at hw
      rcases (ownIff_of (hr.rel.ownIff z hzS)).1 w hw with ⟨h0, _⟩ | ⟨_, _, _, ht, _⟩
      · exact h0
      · simp [scrub, hfz] at ht
  obtain ⟨ow', hr'⟩ := frameRelR_reown hr hown hhl hh
  refine ⟨ow', hr', hj.of_dom (fun z _ => ?_) rfl (fun z hzS => ?_), fun z hz' sl h => ?_⟩
  · by_cases hzx : z = x
    · subst hzx; simp [hx, hx']
    · simp [hz z hzx]
  · rw [(hj z hzS).2, hown z hzS]
  · by_cases hzx : z = x
    · subst hzx; rw [hx'] at h; cases h
      refine ⟨fun _ => rfl, fun hof _ _ _ => ?_⟩
      exact absurd ((ho z hz' _ hx).2 hof rfl v rfl) hv_ne
    · rw [hz z hzx] at h; exact ho z hz' sl h

/-- Taking a heapless value from `y` (`own y = false`) leaves the D state,
    `FrameRelR`, `JReg`, and `OwnAgree` intact. -/
theorem takeVal_relK {own : Var → Bool} {S R : List Var} {m m1 : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st)
    (ho : OwnAgree own S m) {y : Var} (hy : y ∈ S) (hoy : own y = false) {w : Val}
    (ht : TakeVal m y w m1) :
    FrameRelR S R m1 st ownMap ∧ JReg own S m1 st ∧ OwnAgree own S m1 := by
  cases ht with
  | own hsl =>
    have hfy : st.fr.flg y = false := by
      cases hf : st.fr.flg y
      · rfl
      · have := ((hj y hy).2.mp hf).2; rw [hoy] at this; cases this
    refine ⟨frameRelR_clear_heapless hr hy hfy,
      hj.of_dom (fun z _ => by by_cases hzy : z = y <;> simp [Mem.set, upd_ne, hzy, hsl]) rfl
        (fun z hz => by
          by_cases hzy : z = y
          · subst hzy; rw [(hj z hz).2]; simp [hoy]
          · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzy]),
      ho.set ⟨fun _ => rfl, fun _ _ _ hv => by cases hv⟩⟩
  | bor _ _ => exact ⟨hr, hj, ho⟩

/-- The step of a push of an element that owns no heap addresses: it runs no
    operation; the `Vec`'s slot keeps its block, which now holds one more
    element, perhaps in a new buffer (`pushRealloc`). -/
theorem push_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x y : Var} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.push x y).stmt (.ok m' s')) (hwf : (SK.push x y).WF)
    (hcl : (SK.push x y).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.push x y).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hh : HeapOK m') (hr : RelK P own S R (.push x y) m st ownMap) :
    Lost P S m (SK.push x y).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.push x y) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hy : y ∈ S := hS y (by simp [SK.ovars])
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have hoy : own y = false := hcl
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | push ht hx _ _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho hy hoy ht
    obtain ⟨ow', hr', hj', ho'⟩ := relK_reval hr1 hj1 ho1 hx (by simp [Val.ids])
      (by simp [Mem.set]; exact rfl) (fun z hz => by simp [Mem.set, upd_ne _ _ hz]) hh
    exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ow',
      fun _ p2 h2 => by cases h2; exact .push, rfl, hr', hj', ho'⟩
  | pushRealloc ht hx _ _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho hy hoy ht
    obtain ⟨ow', hr', hj', ho'⟩ := relK_reval hr1 hj1 ho1 hx (by simp [Val.ids])
      (by simp [Mem.set]; exact rfl) (fun z hz => by simp [Mem.set, upd_ne _ _ hz]) hh
    exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ow',
      fun _ p2 h2 => by cases h2; exact .push, rfl, hr', hj', ho'⟩

/-- A store whose heap keeps every address a live block owns relates to the
    same frame. -/
theorem frameRelR_alloc {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelR S R m st ownMap) {a : Nat → Bool}
    (ha : ∀ b ∈ st.live, ∀ i ∈ ownMap b, a i = true) :
    FrameRelR S R { m with alloc := a } st ownMap :=
  ⟨h.disj, h.regFlg, h.regMade, h.lentMade, h.jrIn, h.jrNodup,
    { h.rel with addrLive := fun b hb i hi => ⟨ha b hb i hi, (h.rel.addrLive b hb i hi).2⟩ }⟩

/-- The step of a free of an owning slot's `Vec` (`Step.free`): what the slot
    held is handed over through the register `r` and freed
    (`read x; copy r x; off x; sink r; off r`, `tie_reg_sink`), as a `sink`
    argument is; the slot keeps its own bit, so its registration stays. -/
theorem free_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x r : Var} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.free x r).stmt (.ok m' s')) (hwf : (SK.free x r).WF)
    (hcl : (SK.free x r).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.free x r).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (.free x r) m st ownMap) :
    Lost P S m (SK.free x r).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.free x r) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have ⟨hox, hrR⟩ : own x = true ∧ r ∈ R := hcl
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | free hxv hf =>
    have hfx0 : st.fr.flg x = true := (hj x hx).2.mpr ⟨⟨_, hxv⟩, hox⟩
    obtain ⟨st1, b, hbL, -, hids, hrunJ1, hlive1, hr1⟩ := tie_reg_sink hr hx hrR hxv hfx0
    obtain ⟨haEq, _, _⟩ := frees_eq_clearIds.1 hf
    have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree]) hrunJ1
    refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim,
      freeOps x r, st1, _, fun _ p2 h2 => by cases h2; exact .free hox, hrunJ1,
      frameRelR_alloc hr1 (fun c hc i hi => ?_), ?_, ?_⟩
    · rw [hlive1, hr.rel.nodup.mem_erase_iff] at hc
      have hni : i ∉ _ := fun hm => hr.rel.addrDisj c hc.2 b hbL hc.1 i hi (hids ▸ hm)
      simp [haEq, clearIds_apply, (hr.rel.addrLive c hc.2 i hi).1, hni]
    · refine hj.of_dom (fun z _ => ?_) hjr1 (fun z hz => ?_)
      · by_cases hzx : z = x
        · subst hzx; simp [Mem.set, hxv]
        · simp [Mem.set, upd_ne _ _ hzx]
      · have hzr : z ≠ r := fun e => hr.disj r hrR (e ▸ hz)
        rw [run_freeOps_flg hrunJ1]
        by_cases hzx : z = x
        · subst hzx; simp [Owns, Mem.set]
        · simp only [hzx, hzr, or_self, ite_false]; rw [(hj z hz).2]
          simp [Owns, Mem.set, upd_ne _ _ hzx]
    · exact OwnAgree.set (m := ({ m with alloc := _ } : Mem)) ho
        ⟨fun _ => rfl, fun hof => by rw [hox] at hof; cases hof⟩

/-- The step of a change of a `Vec`'s elements through a borrow: it runs no
    operation. The owner's slot keeps its block, which now holds the new
    elements. -/
theorem edit_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {b : Bool} {x : Var} {e : Edit} {m m' : Mem} {s' : Stmt} {st : D.JState}
    {ownMap : Nat → List Nat}
    (h : Step P m (SK.edit b x e).stmt (.ok m' s')) (hwf : (SK.edit b x e).WF)
    (hcl : (SK.edit b x e).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.edit b x e).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hh : HeapOK m') (hr : RelK P own S R (.edit b x e) m st ownMap) :
    Lost P S m (SK.edit b x e).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.edit b x e) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have fin : ∀ {m1 M : Mem} {o : Var} {T T' : Val},
      FrameRelR S R m1 st ownMap → JReg own S m1 st → OwnAgree own S m1 →
      (∀ z, M.st z = m1.st z) → m1.st o = some ⟨true, some T⟩ → T.ids ≠ [] →
      HeapOK (M.set o ⟨true, some T'⟩) →
      Lost P S m (SK.edit b x e).stmt .skip ∨ ∃ s2 : SK, s2.stmt = .skip ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧
        (∀ z ∈ s2.ovars P, z ∈ S) ∧ ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
          LowK P own rv (.edit b x e) o (ops ++ p2)) ∧ runJOps ops st = some st' ∧
          RelK P own S R s2 (M.set o ⟨true, some T'⟩) st' ownMap' := by
    intro m1 M o T T' hr1 hj1 ho1 hM hx hne hh'
    obtain ⟨ow', hr', hj', ho'⟩ := relK_reval hr1 hj1 ho1 hx hne (by simp [Mem.set]; exact rfl)
      (fun z hz => by simp [Mem.set, upd_ne _ _ hz, hM]) hh'
    exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ow',
      fun _ p2 h2 => by cases h2; exact .edit, rfl, hr', hj', ho'⟩
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)
  | editPush ht hn _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho (hS _ (by simp [SK.ovars, Edit.vars])) hcl ht
    exact fin hr1 hj1 ho1 (fun _ => rfl) hn.2.2.1 (NodeOf.ids_ne_nil hn) hh
  | editPushRealloc ht hn _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho (hS _ (by simp [SK.ovars, Edit.vars])) hcl ht
    exact fin hr1 hj1 ho1 (fun _ => rfl) hn.2.2.1 (NodeOf.ids_ne_nil hn) hh
  | editTrunc _ hn _ _ => exact fin hr hj ho (fun _ => rfl) hn.2.2.1 (NodeOf.ids_ne_nil hn) hh
  | editSet _ _ ht hn _ _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho (hS _ (by simp [SK.ovars, Edit.vars])) hcl ht
    exact fin hr1 hj1 ho1 (fun _ => rfl) hn.2.2.1 (NodeOf.ids_ne_nil hn) hh
  | editSetOOB _ ht hn _ _ =>
    obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho (hS _ (by simp [SK.ovars, Edit.vars])) hcl ht
    have hne := NodeOf.ids_ne_nil hn
    obtain ⟨-, -, hx, -⟩ := hn
    obtain ⟨ow', hr', hj', ho'⟩ := relK_reval hr1 hj1 ho1 hx hne (by exact hx) (fun _ _ => by rfl) hh
    exact .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ow',
      fun _ p2 h2 => by cases h2; exact .edit, rfl, hr', hj', ho'⟩

/-- The step of a panic: none ends normally; only a reap goes in front of it. -/
theorem panic_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m SK.panic.stmt (.ok m' s')) (hwf : SK.panic.WF)
    (hcl : SK.panic.CallsHl P S R own hl) (hS : ∀ z ∈ SK.panic.ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R .panic m st ownMap) :
    Lost P S m SK.panic.stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv .panic o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl hS hlt hr hj ho)

/-- The step of an assignment from a variable: into an owning drop-flagged slot
    it drops what the slot held and moves the owner in (`drop x; off x; copy x
    y; off y`); into a non-drop-flagged slot (borrowed or heapless owner) it
    runs nothing. -/
theorem assignVar_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x y : Var} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.assignVar x y).stmt (.ok m' s')) (hwf : (SK.assignVar x y).WF)
    (hcl : (SK.assignVar x y).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.assignVar x y).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (.assignVar x y) m st ownMap) :
    Lost P S m (SK.assignVar x y).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.assignVar x y) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hy : y ∈ S := hS y (List.mem_cons_of_mem _ List.mem_cons_self)
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have hcl0 := hcl
  obtain ⟨hne, hoxy, _⟩ := hcl
  cases h with
  | reap hs _ _ => exact .inr (reap_low hwf hs hcl0 hS hlt hr hj ho)
  | @assign _ _ _ v _ sl a' _ hev hsl hd =>
    cases hev with
    | moveOwn hyv =>
      have hsl' : m.st x = some sl := by simpa [Mem.set, upd_ne _ _ hne] using hsl
      cases hox : own x with
      | true =>
        have hoy : own y = true := hoxy.symm.trans hox
        obtain ⟨fr1, live1, hrun1, hrel1, -⟩ := tie_dropSlot hr.rel hx hsl' hd
        obtain ⟨st1, hrunJ1, hr1⟩ := lift2 hr (o1 := .drop x) (o2 := .off x)
          (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun1 hrel1
        have hm0x : ((({ m with alloc := a' } : Mem).remove x)).st x = none := by
          simp [Mem.remove, A2.upd]
        have hm0y : ((({ m with alloc := a' } : Mem).remove x)).st y = some ⟨true, some v⟩ := by
          simpa [Mem.remove, upd_ne _ _ (Ne.symm hne)] using hyv
        obtain ⟨fr2, live2, hrun2, -, hrel2⟩ := tie_letv_move hr1.rel hx hy hne hm0x hm0y
        obtain ⟨st2, hrunJ2, hr2⟩ := lift2 hr1 (o1 := .copy x y) (o2 := .off y)
          (by
            intro o ho z hz
            simp only [List.mem_cons, List.not_mem_nil, or_false] at ho
            rcases ho with rfl | rfl <;> simp [D.Op.slots] at hz <;> rcases hz with rfl | rfl <;>
              assumption)
          hrun2 hrel2
        rw [Mem.remove_set_set] at hr2
        have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrunJ1
        have hjr2 : st2.jr = st1.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrunJ2
        have hfy0 : st.fr.flg y = true := (hj y hy).2.mpr ⟨⟨v, hyv⟩, hoy⟩
        refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim,
          [.drop x, .off x, .copy x y, .off y], st2, _,
          fun _ p2 h2 => by cases h2; exact .assignVar hox, ?_, hr2, ?_, ?_⟩
        · show runJOps ([D.Op.toJOp (.drop x), D.Op.toJOp (.off x)] ++
            [D.Op.toJOp (.copy x y), D.Op.toJOp (.off y)]) st = some st2
          rw [runJOps_append, hrunJ1]; exact hrunJ2
        · refine hj.of_dom (fun z _ => ?_) (hjr2.trans hjr1) (fun z hz => ?_)
          · by_cases hzx : z = x
            · subst hzx; simp [Mem.set, hsl']
            · by_cases hzy : z = y
              · subst hzy; simp [Mem.set, upd_ne _ _ hzx, hyv]
              · simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
          · simp only [run2_copy_off_flg hne hrunJ2, run2_drop_off_flg hrunJ1]
            by_cases hzx : z = x
            · subst hzx; simp [Ne.symm hne, hfy0, hox, Owns, Mem.set]
            · by_cases hzy : z = y
              · subst hzy; simp [hzx, Owns, Mem.set]
              · simp only [hzx, hzy, ite_false]; rw [(hj z hz).2]
                simp [Owns, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
        · exact OwnAgree.set (m := ({ (m.set y ⟨true, none⟩) with alloc := a' } : Mem))
            (OwnAgree.set (m := m) ho ⟨fun _ => rfl, fun _ _ _ hv => by cases hv⟩)
            ⟨fun _ => rfl, fun hof => by rw [hox] at hof; cases hof⟩
      | false =>
        have hoy : own y = false := hoxy.symm.trans hox
        have ha := dropSlot_alloc_of_heapless ho hx hox hsl' hd
        have hv0 : v.ids = [] := (ho y hy _ hyv).2 hoy rfl v rfl
        have hfx : st.fr.flg x = false := by
          cases hf : st.fr.flg x
          · rfl
          · have := ((hj x hx).2.mp hf).2; rw [hox] at this; cases this
        have hfy : st.fr.flg y = false := by
          cases hf : st.fr.flg y
          · rfl
          · have := ((hj y hy).2.mp hf).2; rw [hoy] at this; cases this
        have hr1 := frameRelR_clear_heapless hr hy hfy
        have hr2 := frameRelR_set_heapless hr1 hx hfx hv0
        have hmEq : ({ (m.set y ⟨true, none⟩) with alloc := a' } : Mem).set x ⟨true, some v⟩ =
            (m.set y ⟨true, none⟩).set x ⟨true, some v⟩ := by
          cases m; simp only [Mem.set]; congr 1
        rw [← hmEq] at hr2
        refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
          fun _ p2 h2 => by cases h2; exact .assignVarB hox, rfl, hr2, ?_, ?_⟩
        · refine hj.of_dom (fun z _ => ?_) rfl (fun z hz => ?_)
          · by_cases hzx : z = x
            · subst hzx; simp [Mem.set, hsl']
            · by_cases hzy : z = y
              · subst hzy; simp [Mem.set, upd_ne _ _ hzx, hyv]
              · simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
          · by_cases hzx : z = x
            · subst hzx; rw [(hj z hz).2]; simp [hox]
            · by_cases hzy : z = y
              · subst hzy; rw [(hj z hz).2]; simp [hoy]
              · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
        · exact OwnAgree.set (m := ({ (m.set y ⟨true, none⟩) with alloc := a' } : Mem))
            (OwnAgree.set (m := m) ho ⟨fun _ => rfl, fun _ _ _ hv => by cases hv⟩)
            ⟨fun _ => rfl, fun _ _ w hw => by cases hw; exact hv0⟩
    | copy hyv =>
      have hoy : own y = false := by
        cases h : own y
        · rfl
        · have := (ho y hy _ hyv).1 h; simp at this
      have hox : own x = false := hoxy.trans hoy
      have ha := dropSlot_alloc_of_heapless ho hx hox hsl hd
      have hfx : st.fr.flg x = false := by
        cases hf : st.fr.flg x
        · rfl
        · have := ((hj x hx).2.mp hf).2; rw [hox] at this; cases this
      have hnx : ¬ Owns (m.set x ⟨true, none⟩) x := fun ⟨w, hw⟩ => by simp [Mem.set] at hw
      have hr0 := frameRelR_clear_heapless hr hx hfx
      have hr1 := frameRelR_set hr0 (x := x) (sl := ⟨false, some v⟩) (.inr ⟨hnx, fun _ h => by simp at h⟩)
      have hmEq : ({ m with alloc := a' } : Mem).set x ⟨false, some v⟩ =
          (m.set x ⟨true, none⟩).set x ⟨false, some v⟩ := by
        rw [ha]; simp [Mem.set]; funext z; by_cases hzx : z = x <;> simp [A2.upd, hzx]
      rw [← hmEq] at hr1
      refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [], st, ownMap,
        fun _ p2 h2 => by cases h2; exact .assignVarB hox, rfl, hr1,
        hj.of_dom (fun z _ => by by_cases hzx : z = x <;> simp [Mem.set, upd_ne, hzx, hsl]) rfl
          (fun z hz => by
            by_cases hzx : z = x
            · subst hzx; rw [(hj z hz).2]; simp [hox]
            · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]),
        by
          intro z hz sl' h'
          by_cases hzx : z = x
          · subst hzx; simp [Mem.set] at h'; subst h'
            exact ⟨fun ht => (by rw [hox] at ht; cases ht), fun _ hf => by cases hf⟩
          · exact ho z hz sl' (by simpa [Mem.set, upd_ne _ _ hzx] using h')⟩

/-- The step of a binding to a new value: `new x; jpush x x`. -/
theorem letNew_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {t : Ty} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letNew x t body).stmt (.ok m' s')) (hwf : (SK.letNew x t body).WF)
    (hcl : (SK.letNew x t body).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.letNew x t body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (SK.letNew x t body) m st ownMap) :
    Lost P S m (SK.letNew x t body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      (s2.stmt = .scope x body.stmt → s2 = .scope x body) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letNew x t body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ =>
    obtain ⟨s2, hs2, hrest⟩ := reap_low hwf hs hcl hS hlt hr hj ho
    exact .inr ⟨s2, hs2, hrest.1, hrest.2.1, hrest.2.2.1, (fun h0 => by rw [hs2] at h0; cases h0), hrest.2.2.2⟩
  | letv hnone hev =>
    cases hev with
    | new hes =>
    obtain ⟨fr', live', hst, hr'⟩ := tie_letv_new hr.rel hx hnone t hes
    obtain ⟨st1, hrun1, hr1⟩ := lift1 hr (o := .new x) (by simp [D.Op.slots, hx]) hst hr'
    have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
    have hfr := JReg.fresh hr hj hnone
    obtain ⟨st2, hrun2, -, hjr2, hr2⟩ := tie_jpush hr1 hx (by rw [hjr1]; exact hfr)
    refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2.2,
      fun y hy => hS y hy, fun _ => rfl, [.new x, .jpush x x], st2, _,
      fun _ p2 h2 => .letNew h2,
      by show runJOps ([D.Op.toJOp (.new x)] ++ [.jpush x x]) st = some st2
         rw [runJOps_append, hrun1]; exact hrun2,
      by rw [RelK.of_noMid (s := .scope x body) hwf]
         refine ⟨hr2, hj.x.bind hfr (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx])
           (.inl ⟨by rw [hjr2, hjr1], by simp [Mem.set], hcl.1⟩) (fun z hz => ?_),
           ho.set ⟨fun _ => rfl, fun hof => by rw [hcl.1] at hof; cases hof⟩⟩
         rw [run_jpush_flg hrun2, run1_new_flg hrun1]
         by_cases hzx : z = x
         · subst hzx; simp [hcl.1, Owns, Mem.set]
         · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]⟩

/-- AGORA-1280: the step of an owner declared before its value (`Step.letvU`):
    its slot owns and holds nothing, so the frame is as it was, and the
    binding is registered (`jpush x x`), as an owner's. -/
theorem letUndef_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {t : Ty} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letUndef x t body).stmt (.ok m' s')) (hwf : (SK.letUndef x t body).WF)
    (hcl : (SK.letUndef x t body).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.letUndef x t body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (SK.letUndef x t body) m st ownMap) :
    Lost P S m (SK.letUndef x t body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      (s2.stmt = .scope x body.stmt → s2 = .scope x body) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letUndef x t body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ =>
    obtain ⟨s2, hs2, hrest⟩ := reap_low hwf hs hcl hS hlt hr hj ho
    exact .inr ⟨s2, hs2, hrest.1, hrest.2.1, hrest.2.2.1, (fun h0 => by rw [hs2] at h0; cases h0), hrest.2.2.2⟩
  | letv _ hev => cases hev
  | letvU hnone =>
    have hnown : ¬ Owns m x := fun ⟨_, hv⟩ => by rw [hnone] at hv; cases hv
    have hr1 : FrameRelR S R (m.set x ⟨true, none⟩) st ownMap :=
      { hr with rel := frameRel_set hr.rel (Or.inr ⟨hnown, fun v h => by cases h⟩) }
    have hfr := JReg.fresh hr hj hnone
    obtain ⟨st2, hrun2, -, hjr2, hr2⟩ := tie_jpush hr1 hx hfr
    -- (an unbound slot's flag is off: `ownIff`, through the register wipe,
    -- which keeps the flags)
    have hflg0 : st.fr.flg x = false := by
      have := hr.rel.ownIff x hx
      rw [hnone] at this
      exact this
    refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2.2,
      fun y hy => hS y hy, fun _ => rfl, [.jpush x x], st2, ownMap,
      fun _ p2 h2 => .letUndef h2, hrun2, ?_⟩
    rw [RelK.of_noMid (s := .scope x body) hwf]
    refine ⟨hr2, hj.x.bind hfr (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx])
      (.inl ⟨by rw [hjr2], by simp [Mem.set], hcl.1⟩) (fun z hz => ?_),
      ho.set ⟨fun _ => rfl, fun hof => by rw [hcl.1] at hof; cases hof⟩⟩
    rw [run_jpush_flg hrun2]
    by_cases hzx : z = x
    · subst hzx
      constructor
      · intro hf; rw [hflg0] at hf; cases hf
      · rintro ⟨⟨_, hv⟩, _⟩; simp [Mem.set] at hv
    · rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]

/-- The step of a binding to an expression's value: `put x`. -/
theorem letExpr_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {e : Expr} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letExpr x e body).stmt (.ok m' s')) (hwf : (SK.letExpr x e body).WF)
    (hcl : (SK.letExpr x e body).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.letExpr x e body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (SK.letExpr x e body) m st ownMap) :
    Lost P S m (SK.letExpr x e body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      (s2.stmt = .scope x body.stmt → s2 = .scope x body) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letExpr x e body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ =>
    obtain ⟨s2, hs2, hrest⟩ := reap_low hwf hs hcl hS hlt hr hj ho
    exact .inr ⟨s2, hs2, hrest.1, hrest.2.1, hrest.2.2.1, (fun h0 => by rw [hs2] at h0; cases h0), hrest.2.2.2⟩
  | letv hnone hev =>
    cases hev
    obtain ⟨fr', live', hst, hr'⟩ := tie_letv_unowned hr.rel hx hnone _
    obtain ⟨st', hrun, hr2⟩ := lift1 hr (o := .put x) (by simp [D.Op.slots, hx]) hst hr'
    have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
    refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2.2,
      fun y hy => hS y hy, fun _ => rfl, [.put x], st', _,
      fun _ p2 h2 => .letExpr h2, hrun,
      by rw [RelK.of_noMid (s := .scope x body) hwf]
         refine ⟨hr2, hj.x.bind (JReg.fresh hr hj hnone)
           (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx]) (.inr ⟨hjr, hcl.1⟩) (fun z hz => ?_),
           ho.set ⟨fun ht => (by rw [hcl.1] at ht; cases ht), fun _ hf => by cases hf⟩⟩
         rw [run1_put_flg hrun]
         by_cases hzx : z = x
         · subst hzx; simp [hcl.1]
         · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]⟩

/-- A lent binding's right-hand side evaluates to a value that owns nothing.
    Its slots and variables stay as they were, and it only adds fresh
    addresses: none, or (a literal's static text, `EvalR.slit`, AGORA-1243)
    the text's two and its static block. -/
theorem Lend.eval {m m1 : Mem} {l : Lend} {v : Val} {o : Bool}
    (h : EvalR m l.rhs (.ok v o m1)) : o = false ∧ m1.st = m.st ∧ m1.nv = m.nv ∧
      (∀ i, m.alloc i = true → m1.alloc i = true) ∧ BlkTyLe m m1 := by
  cases l <;> cases h
  case slit =>
    exact ⟨rfl, rfl, rfl, fun i hi => by simp only [A2.upd]; split <;> (try split) <;> simp_all,
      ⟨Nat.le_add_right _ _, fun k hk bl' h =>
        ⟨bl', by simp only [A2.upd] at h; rwa [ite_eq_right (by omega)] at h, rfl⟩⟩⟩
  all_goals exact ⟨rfl, rfl, rfl, fun _ hi => hi, BlkTyLe.refl _⟩

/-- `FrameRel` holds of a store that keeps the slots and only adds fresh
    addresses (AGORA-1243): it reads the slots, and of the addresses only
    that each a live block holds is allocated and below the next fresh one. -/
theorem FrameRel.grow {S : List Var} {m m1 : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap) (hst : m1.st = m.st)
    (ha : ∀ i, m.alloc i = true → m1.alloc i = true) (hn : m.nid ≤ m1.nid) :
    FrameRel S m1 fr live ownMap where
  nodup := hr.nodup
  liveMade := hr.liveMade
  valMade := hr.valMade
  outside := hr.outside
  addrLive := fun b hb i hi => ⟨ha i (hr.addrLive b hb i hi).1, by have := (hr.addrLive b hb i hi).2; omega⟩
  addrDisj := hr.addrDisj
  ownIff := fun x hx => by rw [hst]; exact hr.ownIff x hx
  held := fun b hb => by rw [hst]; exact hr.held b hb
  uniqOwner := hr.uniqOwner

theorem FrameRelR.grow {S R : List Var} {m m1 : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hr : FrameRelR S R m st ownMap) (hst : m1.st = m.st)
    (ha : ∀ i, m.alloc i = true → m1.alloc i = true) (hn : m.nid ≤ m1.nid) :
    FrameRelR S R m1 st ownMap :=
  { hr with rel := hr.rel.grow hst ha hn }

theorem JReg.grow {own : Var → Bool} {S : List Var} {m m1 : Mem} {st : D.JState}
    (hj : JReg own S m st) (hst : m1.st = m.st) : JReg own S m1 st := by
  simpa only [JReg, Owns, hst] using hj

theorem OwnAgree.grow {own : Var → Bool} {S : List Var} {m m1 : Mem}
    (ho : OwnAgree own S m) (hst : m1.st = m.st) : OwnAgree own S m1 := by
  simpa only [OwnAgree, hst] using ho

/-- The step of a lent binding (a view, a field read, a borrow): `put x`, as
    an expression's. Each evaluates without changing the store, to a value
    that owns nothing. -/
theorem letLend_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {l : Lend} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letLend x l body).stmt (.ok m' s')) (hwf : (SK.letLend x l body).WF)
    (hcl : (SK.letLend x l body).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.letLend x l body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (SK.letLend x l body) m st ownMap) :
    Lost P S m (SK.letLend x l body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      (s2.stmt = .scope x body.stmt → s2 = .scope x body) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letLend x l body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  -- (AGORA-1257: `l.rhs` is stuck on `l`: no step of an undefined
  -- owner's binding, `Step.letvU`, is ruled out before it is named)
  replace h : Step P m (.letv x l.rhs body.stmt) (.ok m' s') := h
  generalize hrr : l.rhs = rr at h
  cases h with
  | letvU _ => cases l <;> cases hrr
  | reap hs _ _ =>
    subst hrr
    obtain ⟨s2, hs2, hrest⟩ := reap_low hwf hs hcl hS hlt hr hj ho
    exact .inr ⟨s2, hs2, hrest.1, hrest.2.1, hrest.2.2.1, (fun h0 => by rw [hs2] at h0; cases h0), hrest.2.2.2⟩
  | letv hnone hev =>
    subst hrr
    obtain ⟨rfl, hsm, -, ha, hbt⟩ := Lend.eval hev
    replace hr := hr.grow hsm ha hbt.1
    replace hj := hj.grow hsm
    replace ho := ho.grow hsm
    replace hnone : _ = none := hsm ▸ hnone
    obtain ⟨fr', live', hst, hr'⟩ := tie_letv_unowned hr.rel hx hnone _
    obtain ⟨st', hrun, hr2⟩ := lift1 hr (o := .put x) (by simp [D.Op.slots, hx]) hst hr'
    have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
    refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2.2,
      fun y hy => hS y hy, fun _ => rfl, [.put x], st', _,
      fun _ p2 h2 => .letLend h2, hrun,
      by rw [RelK.of_noMid (s := .scope x body) hwf]
         refine ⟨hr2, hj.x.bind (JReg.fresh hr hj hnone)
           (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx]) (.inr ⟨hjr, hcl.1⟩) (fun z hz => ?_),
           ho.set ⟨fun ht => (by rw [hcl.1] at ht; cases ht), fun _ hf => by cases hf⟩⟩
         rw [run1_put_flg hrun]
         by_cases hzx : z = x
         · subst hzx; simp [hcl.1]
         · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]⟩

/-- Every valid borrowed value carries no heap addresses (`Val.ids = []`). -/
theorem _root_.A2.ValOK.ids_nil {m : Mem} {t : Ty} {v : Val} {P H : List Dep}
    (h : ValOK m t v P H) : v.ids = [] := by
  induction h <;> simp_all [Val.ids]

theorem bor_ids_nil {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry}
    (hE : Γ y = some E) (hl : E.live = true) {v : Val} (hv : m.st y = some ⟨false, some v⟩) :
    v.ids = [] := by
  obtain ⟨sl, hsl, -, hok⟩ := hi.slot y E hE
  rw [hv] at hsl; cases hsl
  obtain ⟨v', hv', hok'⟩ := hok.2.2 rfl hl
  simp only at hv'; cases hv'
  exact hok'.ids_nil

theorem pushArg_live_back {Γ Γ1 : Ctx} {F : List Var} {y : Var} {Ey : Entry} {t : Ty}
    {D : List Dep} (hp : PushArg Γ F y Ey t D Γ1) {z : Var} {Ez : Entry}
    (hEz : Γ1 z = some Ez) (hlz : Ez.live = true) : ∃ E0, Γ z = some E0 ∧ E0.live = true := by
  cases hp with
  | int => exact ⟨Ez, hEz, hlz⟩
  | slice _ => exact ⟨Ez, hEz, hlz⟩
  | move _ _ _ _ _ _ =>
    by_cases hzy : z = y
    · subst hzy; simp [A2.setE, A2.upd] at hEz; subst hEz; simp at hlz
    · simp only [A2.setE, A2.upd, hzy, ite_false, A2.kill, Option.map_eq_some_iff] at hEz
      obtain ⟨E0, h0, heq⟩ := hEz
      refine ⟨E0, h0, ?_⟩
      simp only [A2.killE] at heq
      split at heq <;> (subst heq; simp_all)

/-- Every operand of a typed `Make` RHS that holds a borrowed value carries no
    heap addresses (`v.ids = []`). -/
theorem make_args_live {m : Mem} {Γ Γ1 : Ctx} {F : List Var} {mk : Make} {E : Entry}
    (hi : MInv m Γ) (hrt : RhsT Γ F mk.rhs E Γ1) :
    ∀ y ∈ mk.args, ∀ v, m.st y = some ⟨false, some v⟩ → v.ids = [] := by
  cases mk with
  | pair y z =>
    cases hrt with
    | pair hEy hly hp1 hEz hlz _ _ =>
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      rcases ha with rfl | rfl
      · exact bor_ids_nil hi hEy hly hv
      · obtain ⟨Ez0, hEz0, hlz0⟩ := pushArg_live_back hp1 hEz hlz
        exact bor_ids_nil hi hEz0 hlz0 hv
  | pack fs te ms y cs =>
    cases hrt with
    | pack hEy hly _ _ _ _ =>
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      subst ha; exact bor_ids_nil hi hEy hly hv
  | inl y b =>
    cases hrt with
    | inl hEy hly _ _ =>
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      subst ha; exact bor_ids_nil hi hEy hly hv
  | inr a y =>
    cases hrt with
    | inr hEy hly _ _ =>
      intro u hu v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at hu
      subst hu; exact bor_ids_nil hi hEy hly hv

/-- Every operand of a typed `letv x mk.rhs b` that holds a borrowed value
    carries no heap addresses (`ValOK.ids_nil`). -/
theorem letMake_args_bor_ids_nil {P : Prog} {m : Mem} {x : Var} {mk : Make} {b : Stmt}
    (ht : TypedAt P m (.letv x mk.rhs b)) :
    ∀ y ∈ mk.args, ∀ v, m.st y = some ⟨false, some v⟩ → v.ids = [] := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  generalize hs : Stmt.letv x mk.rhs b = s0 at ht
  induction ht with
  | letv _ _ _ hrt _ _ _ => cases hs; exact make_args_live hi hrt
  | @letk _ Γ _ F _ y z _ Ey Ez _ zs sw _ _ _ hy hys hz hzl _ _ _ _ _ =>
    obtain ⟨Ey', hEy', hly, -⟩ := hys y List.mem_cons_self
    cases mk <;> cases sw <;> simp [Make.rhs, Rhs.kpair] at hs
    all_goals
      obtain ⟨_, ⟨rfl, rfl⟩, _⟩ := hs
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      rcases ha with rfl | rfl
      · first | exact bor_ids_nil hi hEy' hly hv | exact bor_ids_nil hi hz hzl hv
      · first | exact bor_ids_nil hi hEy' hly hv | exact bor_ids_nil hi hz hzl hv
  | @letks _ Γ _ F _ y z _ Ey Ez _ sw _ _ _ hy hys hz hzl _ _ _ _ =>
    obtain ⟨Ey', hEy', hly, -⟩ := hys y List.mem_cons_self
    cases mk <;> cases sw <;> simp [Make.rhs, Rhs.kpair] at hs
    all_goals
      obtain ⟨_, ⟨rfl, rfl⟩, _⟩ := hs
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      rcases ha with rfl | rfl
      · first | exact bor_ids_nil hi hEy' hly hv | exact bor_ids_nil hi hz hzl hv
      · first | exact bor_ids_nil hi hEy' hly hv | exact bor_ids_nil hi hz hzl hv
  | @letki _ Γ _ F _ y _ Ey a bk _ _ _ hy hys _ _ _ _ _ =>
    obtain ⟨Ey', hEy', hly, -⟩ := hys y List.mem_cons_self
    cases mk <;> cases bk <;> simp [Make.rhs, Rhs.kinj] at hs
    all_goals
      obtain ⟨_, ⟨rfl, rfl⟩, _⟩ := hs
      intro u hu v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at hu
      subst hu
      exact bor_ids_nil hi hEy' hly hv
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases mk <;> simp [Make.rhs] at hs

/-- Taking a heapless value from `y` (`own y = false`) yields `v.ids = []` and
    keeps `FrameRelR`, `JReg`, `OwnAgree`, `m.st x = none`, and borrowed slots. -/
theorem takeVal_heapless {own : Var → Bool} {S R : List Var} {m m1 : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (hr : FrameRelR S R m st ownMap) (hj : JReg own S m st)
    (ho : OwnAgree own S m) {y : Var} (hy : y ∈ S) (hoy : own y = false) {w : Val}
    (hbor : ∀ v', m.st y = some ⟨false, some v'⟩ → v'.ids = []) (ht : TakeVal m y w m1) :
    w.ids = [] ∧ FrameRelR S R m1 st ownMap ∧ JReg own S m1 st ∧ OwnAgree own S m1 ∧
      (∀ z, m.st z = none → m1.st z = none) ∧
      (∀ z v', m1.st z = some ⟨false, some v'⟩ → m.st z = some ⟨false, some v'⟩) := by
  obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho hy hoy ht
  cases ht with
  | own hsl =>
    refine ⟨(ho y hy _ hsl).2 hoy rfl w rfl, hr1, hj1, ho1, fun z hz => ?_, fun z v' hz => ?_⟩
    · have hzy : z ≠ y := fun e => by subst e; rw [hsl] at hz; cases hz
      simp [Mem.set, upd_ne _ _ hzy, hz]
    · by_cases hzy : z = y
      · subst hzy; simp [Mem.set] at hz
      · simpa [Mem.set, upd_ne _ _ hzy] using hz
  | bor hsl _ =>
    exact ⟨hbor w hsl, hr1, hj1, ho1, fun _ h => h, fun _ _ h => h⟩

/-- The step of a heapless compound value binding (`.pair`, `.pack`, `.inl`,
    `.inr` with `own = false` on result and operands): `put x` (AGORA-1194). -/
theorem letMake_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {mk : Make} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letMake x mk body).stmt (.ok m' s')) (hwf : (SK.letMake x mk body).WF)
    (hcl : (SK.letMake x mk body).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.letMake x mk body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (ht : TypedAt P m (SK.letMake x mk body).stmt)
    (hr : RelK P own S R (SK.letMake x mk body) m st ownMap) :
    Lost P S m (SK.letMake x mk body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      (s2.stmt = .scope x body.stmt → s2 = .scope x body) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letMake x mk body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hSc : ∀ z ∈ (SK.scope x body).ovars P, z ∈ S := fun z hz =>
    (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (fun h => hS z (List.mem_cons_of_mem _
      (List.mem_append_right _ h)))
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  -- (AGORA-1257: `mk.rhs` is stuck on `mk`: no step of an undefined
  -- owner's binding, `Step.letvU`, is ruled out before it is named)
  replace h : Step P m (.letv x mk.rhs body.stmt) (.ok m' s') := h
  generalize hrr : mk.rhs = rr at h
  cases h with
  | letvU _ => cases mk <;> cases hrr
  | reap hs _ _ =>
    subst hrr
    obtain ⟨s2, hs2, hrest⟩ := reap_low hwf hs hcl hS hlt hr hj ho
    exact .inr ⟨s2, hs2, hrest.1, hrest.2.1, hrest.2.2.1, (fun h0 => by rw [hs2] at h0; cases h0), hrest.2.2.2⟩
  | letv hnone hev =>
    subst hrr
    rename_i m2 v o
    have hbor := letMake_args_bor_ids_nil ht
    have hstep : o = true ∧ v.ids = [] ∧ FrameRelR S R m2 st ownMap ∧ JReg own S m2 st ∧
        OwnAgree own S m2 ∧ m2.st x = none := by
      cases mk with
      | pair y z =>
        cases hev with
        | pair ht1 ht2 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hz : z ∈ S := hS z (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hcl.2.2.1 y (by simp [Make.args])
          have hoz : own z = false := hcl.2.2.1 z (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, hb1⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          obtain ⟨hv2, hr2, hj2, ho2, hn2, _⟩ :=
            takeVal_heapless hr1 hj1 ho1 hz hoz
              (fun v' h' => hbor z (by simp [Make.args]) v' (hb1 z v' h')) ht2
          exact ⟨rfl, by simp [Val.ids, hv1, hv2], hr2, hj2, ho2, hn2 x (hn1 x hnone)⟩
      | pack fs te ms y cs =>
        cases hev with
        | pack ht1 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hcl.2.2.1 y (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, _⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          exact ⟨rfl, by simp [Val.ids, hv1], hr1, hj1, ho1, hn1 x hnone⟩
      | inl y b =>
        cases hev with
        | inl ht1 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hcl.2.2.1 y (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, _⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          exact ⟨rfl, by simp [Val.ids, hv1], hr1, hj1, ho1, hn1 x hnone⟩
      | inr a y =>
        cases hev with
        | inr ht1 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hcl.2.2.1 y (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, _⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          exact ⟨rfl, by simp [Val.ids, hv1], hr1, hj1, ho1, hn1 x hnone⟩
    obtain ⟨rfl, hids, hr2, hj2, ho2, hnone2⟩ := hstep
    obtain ⟨fr', live', hst, hr'⟩ := tie_letv_heapless hr2.rel hx hnone2 hids
    obtain ⟨st', hrun, hr3⟩ := lift1 hr2 (o := .put x) (by simp [D.Op.slots, hx]) hst hr'
    have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
    refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2.2.2, hSc, fun _ => rfl, [.put x], st', ownMap,
      fun _ p2 h2 => .letMake h2, hrun, ?_⟩
    rw [RelK.of_noMid (s := .scope x body) hwf]
    refine ⟨hr3, hj2.x.bind (JReg.fresh hr2 hj2 hnone2)
      (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx]) (.inr ⟨hjr, hcl.1⟩) (fun z hz => ?_),
      ho2.set ⟨fun _ => rfl, fun _ _ w hw => by cases hw; exact hids⟩⟩
    rw [run1_put_flg hrun]
    by_cases hzx : z = x
    · subst hzx; simp [hcl.1]
    · simp only [hzx, ite_false]; rw [(hj2 z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]

/-- The step of a binding to a variable: a drop-flagged owner moves in and is
    registered, or a borrow / heapless owner moves/copies without registration. -/
theorem letVar_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x y : Var} {body : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letVar x y body).stmt (.ok m' s')) (hwf : (SK.letVar x y body).WF)
    (hcl : (SK.letVar x y body).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.letVar x y body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (SK.letVar x y body) m st ownMap) :
    Lost P S m (SK.letVar x y body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      (s2.stmt = .scope x body.stmt → s2 = .scope x body) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letVar x y body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hy : y ∈ S := hS y (List.mem_cons_of_mem _ List.mem_cons_self)
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have hSc : ∀ z ∈ (SK.scope x body).ovars P, z ∈ S := fun z hz =>
    (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (fun h => hS z (List.mem_cons_of_mem _
      (List.mem_cons_of_mem _ h)))
  have hops : ∀ o ∈ [D.Op.copy x y, .off y], ∀ z ∈ o.slots, z ∈ S := by
    intro o ho z hz
    simp only [List.mem_cons, List.not_mem_nil, or_false] at ho
    rcases ho with rfl | rfl <;> simp [D.Op.slots] at hz <;> rcases hz with rfl | rfl <;> assumption
  cases h with
  | reap hs _ _ =>
    obtain ⟨s2, hs2, hrest⟩ := reap_low hwf hs hcl hS hlt hr hj ho
    exact .inr ⟨s2, hs2, hrest.1, hrest.2.1, hrest.2.2.1, (fun h0 => by rw [hs2] at h0; cases h0), hrest.2.2.2⟩
  | letv hnone hev =>
    have hfr := JReg.fresh hr hj hnone
    cases hev with
    | moveOwn hyv =>
      have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
      obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_move hr.rel hx hy hne hnone hyv
      obtain ⟨st1, hrun1, hr1⟩ := lift2 hr hops hrun hr'
      have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
      cases hox : own x with
      | true =>
        have hoy : own y = true := hcl.1.symm.trans hox
        have hfy0 : st.fr.flg y = true := (hj y hy).2.mpr ⟨⟨_, hyv⟩, hoy⟩
        obtain ⟨st2, hrun2, -, hjr2, hr2⟩ := tie_jpush hr1 hx (by rw [hjr1]; exact hfr)
        refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2.2, hSc, fun _ => rfl,
          [.copy x y, .off y, .jpush x x], st2, ownMap, fun _ p2 h2 => .letVar hox h2, ?_, ?_⟩
        · show runJOps ([D.Op.toJOp (.copy x y), D.Op.toJOp (.off y)] ++ [.jpush x x]) st = some st2
          rw [runJOps_append, hrun1]; exact hrun2
        · rw [RelK.of_noMid (s := .scope x body) hwf]
          refine ⟨hr2, hj.x.bind hfr (fun z _ hzx => ?_) (.inl ⟨by rw [hjr2, hjr1], by simp [Mem.set], hox⟩)
            (fun z hz => ?_),
            (ho.set ⟨fun _ => rfl, fun _ _ _ hv => by cases hv⟩).set
              ⟨fun _ => rfl, fun hof => by rw [hox] at hof; cases hof⟩⟩
          · by_cases hzy : z = y
            · subst hzy; simp [Mem.set, upd_ne _ _ hzx, hyv]
            · simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
          · rw [run_jpush_flg hrun2, run2_copy_off_flg hne hrun1]
            by_cases hzx : z = x
            · subst hzx; simp [hfy0, hox, Owns, Mem.set]
            · by_cases hzy : z = y
              · subst hzy; simp [hzx, Owns, Mem.set]
              · simp only [hzx, hzy, ite_false]; rw [(hj z hz).2]
                simp [Owns, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
      | false =>
        have hoy : own y = false := hcl.1.symm.trans hox
        have hv0 : _ := (ho y hy _ hyv).2 hoy rfl _ rfl
        have hfy0 : st.fr.flg y = false := by
          cases hf : st.fr.flg y
          · rfl
          · have := ((hj y hy).2.mp hf).2; rw [hoy] at this; cases this
        refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2.2, hSc, fun _ => rfl,
          [.copy x y, .off y], st1, ownMap, fun _ p2 h2 => .letVarB hox h2, hrun1, ?_⟩
        rw [RelK.of_noMid (s := .scope x body) hwf]
        refine ⟨hr1, hj.x.bind hfr (fun z _ hzx => ?_) (.inr ⟨hjr1, hox⟩) (fun z hz => ?_),
          (ho.set ⟨fun _ => rfl, fun _ _ _ hv => by cases hv⟩).set
            ⟨fun _ => rfl, fun _ _ w hw => by cases hw; exact hv0⟩⟩
        · by_cases hzy : z = y
          · subst hzy; simp [Mem.set, upd_ne _ _ hzx, hyv]
          · simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
        · rw [run2_copy_off_flg hne hrun1]
          by_cases hzx : z = x
          · subst hzx; simp [hfy0, hox]
          · by_cases hzy : z = y
            · subst hzy; simp [hzx, hoy]
            · simp only [hzx, hzy, ite_false]; rw [(hj z hz).2]
              simp [Owns, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
    | copy hyv =>
      have hne : x ≠ y := fun e => by subst e; simp [hnone] at hyv
      obtain ⟨fr', live', hrun, _, hr'⟩ := tie_letv_copy hr.rel hx hy hne hnone hyv
      obtain ⟨st1, hrun1, hr1⟩ := lift2 hr hops hrun hr'
      have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
      have hoy : own y = false := by
        cases h : own y
        · rfl
        · have := (ho y hy _ hyv).1 h; simp at this
      have hox : own x = false := hcl.1.trans hoy
      have hfy0 : st.fr.flg y = false := by
        cases hf : st.fr.flg y
        · rfl
        · have := ((hj y hy).2.mp hf).2; rw [hoy] at this; cases this
      refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, hcl.2.2, hSc, fun _ => rfl,
        [.copy x y, .off y], st1, ownMap, fun _ p2 h2 => .letVarB hox h2, hrun1, ?_⟩
      rw [RelK.of_noMid (s := .scope x body) hwf]
      refine ⟨hr1, hj.x.bind hfr (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx])
        (.inr ⟨hjr1, hox⟩) (fun z hz => ?_),
        ho.set ⟨fun ht => (by rw [hox] at ht; cases ht), fun _ hf => by cases hf⟩⟩
      rw [run2_copy_off_flg hne hrun1]
      by_cases hzx : z = x
      · subst hzx; simp [hfy0, hox]
      · by_cases hzy : z = y
        · subst hzy; simp [hzx, hoy]
        · simp only [hzx, hzy, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]

/-- A branch that A2 takes into its first arm is on a condition that may be
    true: a literal it evaluates is that literal. -/
theorem _root_.A2.Expr.mayT_of_eval {m : Mem} {c : Expr} {n : Nat} (h : Eval m c n) (hn : n ≠ 0) :
    c.mayT = true := by
  cases c with
  | lit k => cases h; simpa [Expr.mayT] using hn
  | _ => rfl

/-- …and into its second, on one that may be false. -/
theorem _root_.A2.Expr.mayF_of_eval {m : Mem} {c : Expr} (h : Eval m c 0) : c.mayF = true := by
  cases c with
  | lit k => cases h; rfl
  | _ => rfl

/-- The step of a branch: it runs no operation. -/
theorem ite_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {c : Expr} {a b : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.ite c a b).stmt (.ok m' s')) (hwf : (SK.ite c a b).WF)
    (hcl : (SK.ite c a b).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.ite c a b).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (SK.ite c a b) m st ownMap) :
    Lost P S m (SK.ite c a b).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.ite c a b) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have hSa : ∀ x ∈ a.ovars P, x ∈ S := fun x hx => hS x (List.mem_append_left _ hx)
  have hSb : ∀ x ∈ b.ovars P, x ∈ S := fun x hx => hS x (List.mem_append_right _ hx)
  cases h with
  | reap hs _ _ => exact .inr (reap_lowK hwf hs hcl hS hlt hr)
  | iteT he hn =>
    refine .inr ⟨a, rfl, SK.WF.of_noMid hwf.1, hcl.1, hSa, [], st, ownMap,
      fun _ p2 h2 => .iteT (Expr.mayT_of_eval he hn) h2, rfl, ?_⟩
    exact (RelK.of_noMid hwf.1).mpr ((RelK.of_noMid (s := .ite c a b) hwf).mp hr)
  | iteF he =>
    refine .inr ⟨b, rfl, SK.WF.of_noMid hwf.2, hcl.2, hSb, [], st, ownMap,
      fun _ p2 h2 => .iteF (Expr.mayF_of_eval he) h2, rfl, ?_⟩
    exact (RelK.of_noMid hwf.2).mpr ((RelK.of_noMid (s := .ite c a b) hwf).mp hr)

/-- The step of a loop with a condition: it unfolds one round and runs no
    operation. -/
theorem while_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {c : Expr} {body : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.while c body).stmt (.ok m' s')) (hwf : (SK.while c body).WF)
    (hcl : (SK.while c body).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.while c body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (SK.while c body) m st ownMap) :
    Lost P S m (SK.while c body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.while c body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  cases h with
  | reap hs _ _ => exact .inr (reap_lowK hwf hs hcl hS hlt hr)
  | «while» =>
    refine .inr ⟨.ite c (.seq body (.while c body)) .skip, rfl, ⟨⟨hwf, hwf⟩, trivial⟩,
      ⟨⟨hcl.1, hcl, hcl.2⟩, trivial⟩,
      ?_, [], st, ownMap, ?_, rfl, ?_⟩
    · intro x hx
      rcases List.mem_append.mp hx with hx | hx
      · exact (List.mem_append.mp hx).elim (hS x) (hS x)
      · exact (List.not_mem_nil hx).elim
    · intro _ p2 h2
      cases h2 with
      | iteT _ h2 =>
        cases h2 with
        | seq hp hq => rw [List.nil_append]; exact .whileRound hp hq
        | seqX hp => exact .whileX hp
        | seqS hp => exact .whileS hp
      | iteF _ h2 => cases h2; exact .whileExit
      | stopIte => exact .stopWhile
    · exact (RelK.of_noMid (s := .ite c (.seq body (.while c body)) .skip) ⟨⟨hwf, hwf⟩, trivial⟩).mpr
        ((RelK.of_noMid (s := .while c body) hwf).mp hr)

/-- The step of a loop with no condition: it unfolds one round and runs no
    operation. -/
theorem loop_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {body : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.loop body).stmt (.ok m' s')) (hwf : (SK.loop body).WF)
    (hcl : (SK.loop body).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.loop body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R (SK.loop body) m st ownMap) :
    Lost P S m (SK.loop body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.loop body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  cases h with
  | reap hs _ _ => exact .inr (reap_lowK hwf hs hcl hS hlt hr)
  | loop =>
    refine .inr ⟨.seq body (.loop body), rfl, ⟨SK.WF.of_noMid hwf, hwf⟩, ⟨hcl.1, hcl, hcl.2⟩,
      fun z hz => hS z ((List.mem_append.mp hz).elim id id), [], st, ownMap, ?_, rfl, ?_⟩
    · intro _ p2 h2
      cases h2 with
      | seq hp hq => rw [List.nil_append]; exact .loopRound hp hq
      | seqX hp => exact .loopX hp
      | seqS hp => exact .loopS hp
    · exact (RelK.of_noMid (s := .seq body (.loop body)) ⟨hwf, hwf⟩).mpr
        ((RelK.of_noMid (s := .loop body) hwf).mp hr)

/-- The step of a call: the hand-overs, into a frame related to the call's
    start. -/
theorem letcall_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {f : Nat} {args rs : List Var} {k : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (hP : ProgOK P) (h : Step P m (SK.letcall x f args rs k).stmt (.ok m' s'))
    (hwf : (SK.letcall x f args rs k).WF) (hcl : (SK.letcall x f args rs k).CallsHl P S R own hl)
    (hS : ∀ z ∈ (SK.letcall x f args rs k).ovars P, z ∈ S) (hlt : ∀ y ∈ S, y < m.nv)
    (hcd : MemCodes P m) (hiv : InvAt P m (SK.letcall x f args rs k).stmt)
    (hr : RelK P own S R (SK.letcall x f args rs k) m st ownMap) :
    Lost P S m (SK.letcall x f args rs k).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      (∀ fn, P[f]? = some fn → s2.stmt = callStmt fn args m.nv x k.stmt →
        s2 = .mid x fn m' .none (callIn fn args m.nv x) k) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letcall x f args rs k) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  have ht := hiv.typedAt
  -- (AGORA-1274) the call's start, typed: its result binding has the
  -- callee's result type (`CallTy`)
  obtain ⟨ξ0, Γ0, F0, Δ0, ht0, hi0, hz0⟩ := hiv
  obtain ⟨Γ', ht', hi', -, hz', hct⟩ := preservationC hP ht0 hcd hi0 h hz0
  have hcl0 := hcl
  have hx : x ∈ S := hS x List.mem_cons_self
  obtain ⟨hxhl, ⟨fn0, hf0, hown0, hsinkOwn, hioOwn⟩, hlen, hnd, hrR, hclk⟩ := hcl
  have hargs : ∀ a ∈ sinkArgs fn0.params args, a ∈ S := fun a ha =>
    hS a (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp only [hf0]; exact ha)))
  have hal := letcall_args_lt ht
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases h with
  | reap hs _ _ =>
    obtain ⟨s2, hs2, hrest⟩ := reap_low hwf hs hcl0 hS hlt hr hj ho
    exact .inr ⟨s2, hs2, hrest.1, hrest.2.1, hrest.2.2.1,
      (fun _ _ h0 => by rw [hs2] at h0; cases h0), hrest.2.2.2⟩
  | letcall hf hxn hb =>
    rename_i m1 fn
    obtain rfl := Option.some.inj (hf.symm.trans hf0)
    have hcb : CBund P (callStart m m1 fn x) x fn (callIn fn args m.nv x) := by
      simp only [SK.stmt, callStmt, CallTy] at hct
      obtain ⟨E, hE, hty⟩ := hct trivial fn hf
      exact CBund.of_scope ht' hi' hz' hE hty
    have hflg : ∀ p ∈ fn.params.zip args, p.1.1 = .sink → st.fr.flg p.2 = true := by
      intro p hp hps
      have hmS := mem_sinkArgs hp hps
      have hpS := hargs p.2 hmS
      have hownP := bindParams_sink_owns hb p hp hps (hlt p.2 hpS)
      exact (hj p.2 hpS).2.mpr ⟨hownP, hsinkOwn p.2 hmS⟩
    obtain ⟨st', hrun0, hr'⟩ := letcall_frameR hxn hb hlen hrR hargs hlt hr hflg
    have hrun := sinkOpsR_split hnd (fun r hrs ha => hr.disj r (hrR r hrs) (hargs r ha)) hrun0
    have hjr : st'.jr = st.jr := runJOps_jr (fun _ ho => sinkOpsR_jfree ho) hrun0
    have hnx := callStart_x_not_owns (m := m) (m1 := m1) (fn := fn) (hlt x hx)
    have hjM : JRegX own S x (callStart m m1 fn x) st' := fun y hy hyx => by
      have hyR : y ∉ R := fun h => hr.disj y h hy
      refine ⟨?_, ?_⟩
      · rw [hjr, callStart_st hyx (hlt y hy), bindParams_isSome hb (hlt y hy)]
        exact (hj y hy).1
      · rw [sinkOpsR_flg hlen hrR hrun0 hyR]
        by_cases hys : y ∈ sinkArgs fn.params args
        · simp only [hys, ite_true, Bool.false_eq_true, false_iff, not_and]
          intro hownM _
          have hown1 : Owns m1 y := by
            obtain ⟨w, hw⟩ := hownM; rw [callStart_st hyx (hlt y hy)] at hw; exact ⟨w, hw⟩
          exact bindParams_sink_not_owns hb (hlt y hy) hys hown1
        · simp only [hys, ite_false]
          rw [(hj y hy).2]
          have hst_eq : (callStart m m1 fn x).st y = m.st y := by
            rw [callStart_st hyx (hlt y hy)]
            exact bindParams_keep hb (hlt y hy) (fun p hp hps he => hys (he ▸ mem_sinkArgs hp hps))
          simp [Owns, hst_eq]
    have hioS : ∀ y ∈ S, y ∈ inoutArgs fn.params args → own y = true := fun y hy hv =>
      (hioOwn.1 y (inoutArgs_sub_inoutArgsK (BindParams.len hb).symm hv)).1 hy
    refine .inr ⟨.mid x fn (callStart m m1 fn x) .none (callIn fn args m.nv x) k, rfl, ⟨exitFree_callIn _ _ _ _, hwf⟩, ⟨hown0, hxhl, hclk, fun _ _ h => nomatch h⟩,
      fun y hy => (List.mem_cons.mp hy).elim (fun e => e ▸ hx)
        (fun h => hS y (List.mem_cons_of_mem _ (List.mem_append_right _ h))),
      (fun fn' hf' _ => by obtain rfl := Option.some.inj (hf.symm.trans hf'); rfl),
      loadsR fn.params args rs ++ sinksR fn.params args rs, st', ownMap, ?_, hrun, ?_⟩
    · intro _ p2 h2
      cases h2 with
      | mid hq => rw [List.append_assoc]; exact .letcall hf hq
    · have hxr : x ≠ m.nv + fn.params.length := fun e =>
        Nat.lt_irrefl _ (Nat.lt_of_lt_of_le (hlt x hx) (e ▸ Nat.le_add_right _ _))
      have hio : x ∉ inoutArgs fn.params args := fun hm =>
        hnx (letcall_inout_start ht hf hxn hb hal x hm)
      refine ⟨hr', hjM, by rw [hjr]; exact hj.fresh hr hxn, midCall_start hP ht hf hxn hb hlt hioS,
        hnx, hx, InCall.callIn _ _ _ _, by simp [callStart, Mem.set, upd_ne _ _ hxr],
        XInv.start (body_src hP hf) (hlt x hx) hio (letcall_bk_ne ht hf hxn), ⟨fun y hy sl hsl => ?_,
          fun _ _ => hcb⟩⟩
      by_cases hyx : y = x
      · subst hyx
        simp [callStart, Mem.set, upd_ne _ _ hxr] at hsl
        subst hsl
        refine ⟨fun ht => ?_, fun _ _ _ hv => by cases hv⟩
        rcases hown0 with h0 | h0
        · rw [← h0]; exact ht
        · rw [h0.1] at ht; cases ht
      · rw [callStart_st hyx (hlt y hy)] at hsl
        obtain ⟨sl0, h0, hso, hval⟩ := bindParams_own hb (hlt y hy) hsl
        obtain ⟨h1, h2⟩ := ho y hy sl0 h0
        exact ⟨fun ht => hso ▸ h1 ht, fun hf hown v hv => h2 hf (hso.symm ▸ hown) v (hval v hv)⟩

/-- **A step of a call in flight under a closure call's wrapper**
    (AGORA-1248) is a step of the callee's frames under the same wrapper:
    while they run (`c` is not `skip`) the wrapper cannot close, and no
    `reap` lands on it (it is not source code). -/
theorem callWrap_step {P : Prog} {m m' : Mem} {c d : Stmt} {hd : List Var} {p : Var}
    (h : Step P m (callWrap (some (hd, p)) c) (.ok m' d)) (hc : c ≠ .skip) :
    ∃ c', Step P m c (.ok m' c') ∧ d = callWrap (some (hd, p)) c' := by
  simp only [callWrap] at h ⊢
  cases h with
  | frozenIn hs =>
    cases hs with
    | rbindSkip => exact absurd rfl hc
    | rbindIn hs' => exact ⟨_, hs', rfl⟩
    | reap hs => simp [Stmt.src] at hs
  | reap hs => simp [Stmt.src] at hs

theorem callWrap_inj {w : Option (List Var × Var)} {a b : Stmt} (h : callWrap w a = callWrap w b) :
    a = b := by
  rcases w with _ | ⟨hd, p⟩
  · exact h
  · simp only [callWrap, Stmt.frozen.injEq, Stmt.rbind.injEq] at h; exact h.2.2.2

/-- A step of a call in flight is a step of the callee's frames, bare or
    under the closure call's wrapper (AGORA-1248). -/
theorem mid_inner_step {P : Prog} {x : Var} {fn : Fn} {M : Mem} {w : Option (List Var × Var)}
    {c : Stmt} {k : SK} {m m' : Mem} {s' : Stmt}
    (h : Step P m (SK.mid x fn M w c k).stmt (.ok m' s')) (hfc : InCall c)
    (ht : TypedAt P m (SK.mid x fn M w c k).stmt) (hck : CatchOK m (SK.mid x fn M w c k).stmt) :
    ∃ c', s' = .scope x (.seq (callWrap w c') k.stmt) ∧
      Step P m c (.ok m' c') ∧ TypedAt P m c ∧ CatchOK m c := by
  cases w with
  | none =>
    obtain ⟨c', he, hstc⟩ := callStmt_step h hfc.src
    exact ⟨c', he, hstc, ht.scope.seq, hck⟩
  | some hp =>
    obtain ⟨hd, p⟩ := hp
    have h1 : Step P m (.scope x (.seq (callWrap (some (hd, p)) c) k.stmt)) (.ok m' s') := h
    have ht1 : TypedAt P m (.scope x (.seq (callWrap (some (hd, p)) c) k.stmt)) := ht
    cases h1 with
    | scopeIn hs =>
      cases hs with
      | seqL hW =>
        obtain ⟨c', hstc, rfl⟩ := callWrap_step hW hfc.ne_skip
        exact ⟨c', rfl, hstc, ht1.scope.seq.frozen.rbind, hck⟩
      | reap hs => simp [callWrap, Stmt.src] at hs
    | reap hs => simp [Stmt.src] at hs

/-- What a returned call leaves to close (AGORA-1248): nothing for a
    direct call, the closure call's wrapper otherwise. -/
def SK.retOf : Option (List Var × Var) → SK
  | none => .skip
  | some (hd, p) => .wrapEnd hd (some p) .skip

theorem SK.retOf_stmt {x : Var} {k : SK} (w : Option (List Var × Var)) :
    (SK.scope x (.seq (SK.retOf w) k)).stmt = .scope x (.seq (callWrap w .skip) k.stmt) := by
  rcases w with _ | ⟨hd, p⟩ <;> rfl

theorem SK.retOf_wf (w : Option (List Var × Var)) : (SK.retOf w).WF := by
  rcases w with _ | ⟨hd, p⟩ <;> exact trivial

theorem SK.retOf_calls {P : Prog} {S R hl : List Var} {own : Var → Bool} {w : Option (List Var × Var)}
    (h : ∀ hd q, w = some (hd, q) → q ∉ S) : (SK.retOf w).CallsHl P S R own hl := by
  rcases w with _ | ⟨hd, p⟩
  · exact trivial
  · exact ⟨fun q hq => by cases hq; exact h hd _ rfl, trivial⟩

theorem SK.retOf_hlVars (w : Option (List Var × Var)) : (SK.retOf w).hlVars = [] := by
  rcases w with _ | ⟨hd, p⟩ <;> rfl

theorem SK.retOf_ovars {P : Prog} {x : Var} {fn : Fn} {M : Mem} {w : Option (List Var × Var)}
    {c : Stmt} {k : SK} {y : Var} (h : y ∈ (SK.scope x (.seq (SK.retOf w) k)).ovars P) :
    y ∈ (SK.mid x fn M w c k).ovars P := by
  rcases w with _ | ⟨hd, p⟩ <;> simpa [SK.ovars, SK.retOf] using h

theorem SK.retOf_lowK {P : Prog} {own : Var → Bool} {rv : Var → Option Var} {x : Var} {k : SK}
    {w : Option (List Var × Var)} {o : Ends} {q : List D.JOp}
    (h : LowK P own rv (.scope x (.seq (SK.retOf w) k)) o q) :
    LowK P own rv (.scope x (.seq .skip k)) o q := by
  rcases w with _ | ⟨hd, p⟩
  · exact h
  · cases h with
    | scope hx hn hs =>
      cases hs with
      | seq ha hb => cases ha with | wrapEnd hq => cases hq; exact .scope hx hn (.seq .skip hb)
      | seqX ha => cases ha with | wrapEnd hq => cases hq
      | seqS ha => exact absurd rfl hn
    | scopeB hx hn hs =>
      cases hs with
      | seq ha hb => cases ha with | wrapEnd hq => cases hq; exact .scopeB hx hn (.seq .skip hb)
      | seqX ha => cases ha with | wrapEnd hq => cases hq
      | seqS ha => exact absurd rfl hn
    | scopeS hs =>
      cases hs with
      | seq ha hb => cases ha with | wrapEnd hq => cases hq; exact .scopeS (.seq .skip hb)
      | seqS ha => cases ha with | wrapEnd hq => cases hq

theorem RelK.retOf {own : Var → Bool} {S R : List Var} {x : Var} {k : SK} {w : Option (List Var × Var)}
    {m : Mem} {st : D.JState} {ownMap : Nat → List Nat} (hk : k.noMid) :
    RelK P own S R (.scope x (.seq (SK.retOf w) k)) m st ownMap ↔
      FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := by
  rcases w with _ | ⟨hd, p⟩
  · exact RelK.of_noMid ⟨trivial, hk⟩
  · simp only [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?, SK.retOf]

theorem RelChanHl.retOf {hl : List Var} {x : Var} {k : SK} {w : Option (List Var × Var)} {m : Mem}
    (hk : k.noMid) : RelChanHl hl (.scope x (.seq (SK.retOf w) k)) m ↔ ChanHl hl m := by
  rcases w with _ | ⟨hd, p⟩
  · exact RelChanHl.of_noMid ⟨trivial, hk⟩
  · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?, SK.de?, SK.retOf]

/-- The step of a call in flight: it runs on, returns (its panic point and
    the result's operations), or unwinds. -/
theorem mid_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {fn : Fn} {M : Mem} {w : Option (List Var × Var)} {c : Stmt} {k : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (hP : ProgOK P) (hrv : ∀ x v, rv x = some v → v ∈ R)
    (h : Step P m (SK.mid x fn M w c k).stmt (.ok m' s')) (hwf : (SK.mid x fn M w c k).WF)
    (hcl : (SK.mid x fn M w c k).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.mid x fn M w c k).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hcd : MemCodes P m) (ht : TypedAt P m (SK.mid x fn M w c k).stmt)
    (hck : CatchOK m (SK.mid x fn M w c k).stmt) (hnv : m.nv ≤ m'.nv) (hh : HeapOK m')
    (hr : RelK P own S R (SK.mid x fn M w c k) m st ownMap) :
    Lost P S m (SK.mid x fn M w c k).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      (s2 = .scope x (.seq (SK.retOf w) k) ∨ ∃ c', s2 = .mid x fn M w c' k) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.mid x fn M w c k) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  obtain ⟨hrM, hjM, hxj, hmc, hnx, hxS, hfc, hMx, hxi, hoM, hcb⟩ := hr
  obtain ⟨c', rfl, hstc, htc, hckc⟩ := mid_inner_step h hfc ht hck
  have hmc' : MidCall own S x M m' c' := hmc.step hP hstc hcd htc hckc hnv
  have hxi' := XInv.step hP hMx hstc hcd htc hckc (hlt x hxS) hxi
  rcases hfc.step hstc with hc' | rfl | hu
  · exact .inr ⟨.mid x fn M w c' k, rfl, ⟨Step.exitFree hstc rfl hwf.1, hwf.2⟩, hcl, hS,
      .inr ⟨c', rfl⟩, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | mid hq => exact .mid hq, rfl,
      hrM, hjM, hxj, hmc', hnx, hxS, hc', hMx, hxi', hoM, fun h0 h1 => (hcb h0 h1).step hP hcd hstc⟩
  · obtain ⟨-, hpp, -⟩ := tie_panicPt hrM (hjM.comp hrM hnx)
    have hownF : ∀ y ∈ S, y ≠ x → Owns M y → st.fr.flg y = false → own y = false := by
      intro y hy hyx hownM hfy
      cases hoy : own y
      · rfl
      · have := (hjM y hy hyx).2.mpr ⟨hownM, hoy⟩; rw [hfy] at this; cases this
    have hfx0 : st.fr.flg x = false := by
      have hxR : x ∉ R := fun h => hrM.disj x h hxS
      have h0 := (ownIff_of (hrM.rel.ownIff x hxS)).2 hnx
      simpa [scrub, hxR] using h0
    -- (AGORA-1255) the binding's own bit is the callee's, or off for an owned
    -- heapless result, whose value then owns no block (AGORA-1274)
    have hcase : own x = fn.resOwn ∨
        (own x = false ∧ fn.resOwn = true ∧ fn.resTy.isHeapless = true) := by
      rcases hcl.1 with h0 | ⟨h0, hhl0⟩
      · exact .inl h0
      · cases hro : fn.resOwn
        · exact .inl h0
        · exact .inr ⟨h0, rfl, hhl0⟩
    have hxids : own x = false → fn.resOwn = true → fn.resTy.isHeapless = true →
        ∀ v, m'.st x = some ⟨true, some v⟩ → v.ids = [] := fun h0 h1 hhl0 v hv =>
      (((hcb h0 h1).step hP hcd hstc).wfv hv).ids_nil_of_isHeapless hhl0
    have hro1 : own x = true → fn.resOwn = true := fun hox => by
      rcases hcase with h | ⟨h0, -⟩
      · rw [← h, hox]
      · rw [hox] at h0; cases h0
    obtain ⟨st1, hrun1, hjr1, ow2, hr1⟩ : ∃ st1, runJOps (resOps (own x) x) st = some st1 ∧
        st1.jr = st.jr ∧ ∃ ow2, FrameRelR S R m' st1 ow2 := by
      rcases hcase with hoe | ⟨h0, h1, hhl0⟩
      · obtain ⟨st1, hrun1, -, hjr1, ow2, hr1⟩ :=
          midCall_end_res (resOwn := own x) hrM hxS hnx hmc' hownF hh (hxi'.end_owns.trans (by rw [hoe]))
        exact ⟨st1, hrun1, hjr1, ow2, hr1⟩
      · obtain ⟨ow2, hr1⟩ := midCall_end_unflagged hrM hxS hnx hmc' hownF hh (hxids h0 h1 hhl0)
        exact ⟨st, by rw [h0]; rfl, rfl, ow2, hr1⟩
    obtain ⟨st2, hrun2, hjr2', -, hr2⟩ := resOpsO_run (rv := rv)
      (fun v hv => ⟨hrv x v hv, fun e => hrM.disj v (hrv x v hv) (e ▸ hxS)⟩) hrun1 hr1
    have hjr2 : st2.jr = st.jr := hjr2'.trans hjr1
    obtain ⟨st3, hrun3, hjr3, hflg3, hr3⟩ : ∃ st3, runJOps (resJ (own x) x) st2 = some st3 ∧
        ((st3.jr = (x, x) :: st.jr ∧ (m'.st x).isSome ∧ own x = true) ∨
         (st3.jr = st.jr ∧ own x = false)) ∧
        (st3.fr.flg = st2.fr.flg) ∧
        FrameRelR S R m' st3 ow2 := by
      cases hox : own x
      · exact ⟨st2, by simp [resJ, runJOps], .inr ⟨hjr2, rfl⟩, rfl, hr2⟩
      · obtain ⟨st3, hrun3, -, hj3, hr3⟩ := tie_jpush hr2 hxS (by rw [hjr2]; exact hxj)
        exact ⟨st3, hrun3, .inl ⟨by rw [hj3, hjr2], hxi'.end_isSome, rfl⟩,
          run_jpush_flg hrun3, hr3⟩
    refine .inr ⟨.scope x (.seq (SK.retOf w) k), SK.retOf_stmt w, ⟨SK.retOf_wf w, hwf.2⟩,
      ⟨SK.retOf_calls (fun hd q hw => hcl.2.2.2 hd q hw), hcl.2.2.1, fun v hv => by
        rw [SK.retOf_hlVars] at hv; cases hv⟩,
      fun y hy => hS y (SK.retOf_ovars hy), .inl rfl,
      .panicPt :: (resOpsO rv (own x) x ++ resJ (own x) x), st3, ow2,
      (fun _ p2 h2 => by simp only [List.cons_append, List.append_assoc]; exact .mid (SK.retOf_lowK h2)), ?_, ?_⟩
    · show runJOps ([.panicPt] ++ (resOpsO rv (own x) x ++ resJ (own x) x)) st = some st3
      rw [runJOps_append, hpp]
      show runJOps (resOpsO rv (own x) x ++ resJ (own x) x) st = some st3
      rw [runJOps_append, hrun2]; exact hrun3
    · rw [RelK.retOf hwf.2]
      refine ⟨hr3, hjM.bind hxj (fun z hz hzx => (hmc'.end_isSome hz hzx).symm) hjr3
        (fun z hz => ?_), fun y hy sl hsl => ?_⟩
      · rw [hflg3, resOpsO_flg hrv (fun r hrR hS => hrM.disj r hrR hS) hrun2 hz]
        by_cases hzx : z = x
        · subst hzx
          cases hox : own z
          · simp [hfx0]
          · simp [hxi'.end_owns.mpr (hro1 hox)]
        · have hne : (z == x) = false := beq_eq_false_iff_ne.mpr hzx
          simp only [hne, Bool.and_false, Bool.false_eq_true, ↓reduceIte]
          rw [(hjM z hz hzx).2, hmc'.end_owns hz hzx]
      · by_cases hyx : y = x
        · subst hyx
          have hb := XInv.end_bit hxi'
          refine ⟨fun ht => ?_, fun hf hown v hv => ?_⟩
          · obtain ⟨w, hw⟩ := hb.mpr (hro1 ht)
            rw [hsl] at hw; cases hw; rfl
          · have hsv : m'.st y = some ⟨true, some v⟩ := by
              cases sl; simp only at hown hv; subst hown hv; exact hsl
            rcases hcase with hoe | ⟨h0, h1, hhl0⟩
            · have h2 := hb.mp ⟨some v, hsv⟩
              rw [← hoe, hf] at h2; cases h2
            · exact hxids h0 h1 hhl0 v hsv
        · rcases hmc'.end_kept hy hyx with hk | ⟨⟨v1, h1⟩, ⟨v2, h2⟩⟩
          · exact hoM.koa_at hy hk hsl
          · -- (AGORA-1528: a borrow at the start as now)
            rw [hsl] at h2; cases h2
            exact ⟨fun ht => (hoM y hy _ h1).1 ht, fun _ h => by cases h⟩
  · exact .inl (.call hfc hstc (fun y hy hyx =>
      (hmc y hy hyx).imp (fun h => h.2.1) (fun h => ⟨h.2.1, h.2.2.1⟩)) hu)

/-- The step of a destructor frame: it runs on, returns, or unwinds. -/
theorem dtor_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {M : Mem} {c : Stmt} {k : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (hP : ProgOK P) (h : Step P m (SK.dtor M c k).stmt (.ok m' s')) (hwf : (SK.dtor M c k).WF)
    (hcl : (SK.dtor M c k).CallsHl P S R own hl) (hS : ∀ z ∈ (SK.dtor M c k).ovars P, z ∈ S)
    (hcd : MemCodes P m) (ht : TypedAt P m (SK.dtor M c k).stmt)
    (hck : CatchOK m (SK.dtor M c k).stmt) (hnv : m.nv ≤ m'.nv) (hh : HeapOK m')
    (hr : RelK P own S R (SK.dtor M c k) m st ownMap) :
    Lost P S m (SK.dtor M c k).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.dtor M c k) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' := by
  simp only [RelK, SK.call?, SK.dt?] at hr
  obtain ⟨hrM, hjM, hdt, hfc, hoM⟩ := hr
  have h : Step P m (.seq c k.stmt) (.ok m' s') := h
  have ht : TypedAt P m (.seq c k.stmt) := ht
  have hck : CatchOK m (.seq c k.stmt) := hck
  obtain ⟨c', rfl, hstc⟩ := dtor_step h hfc
  have hdt' : DtRun S M m' c' := fun y hy => by
    obtain ⟨hco, hyn, hly⟩ := hdt y hy
    obtain ⟨hc', hy'⟩ := Step.covA (any := false) hP hstc hcd ht.seq hck hyn hly hco
    exact ⟨hc', hy', Nat.lt_of_lt_of_le hly hnv⟩
  rcases hfc.step hstc with hc' | rfl | hu
  · refine .inr ⟨.dtor M c' k, rfl, ⟨hc'.src, Step.exitFree hstc rfl hwf.2.1, hwf.2.2⟩, hcl, hS, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | dtor hq => exact .dtor hq, rfl, ?_⟩
    simp only [RelK, SK.call?, SK.dt?]
    exact ⟨hrM, hjM, hdt', hc', hoM⟩
  · obtain ⟨ow', hr', hj'⟩ := close_ko hrM hjM (fun y hy => (hdt' y hy).1) hh
    refine .inr ⟨.seq .skip k, rfl, ⟨trivial, hwf.2.2⟩, ⟨trivial, hcl, fun _ hv => by cases hv⟩, fun y hy => hS y hy,
      [], st, ow', fun _ p2 h2 => ?_, rfl, (RelK.of_noMid (s := .seq .skip k) ⟨trivial, hwf.2.2⟩).mpr ⟨hr', hj', hoM.ko (fun y hy => (hdt' y hy).1)⟩⟩
    cases h2 with
    | seq h1 hq => cases h1; exact .dtor hq
    | seqX h1 => cases h1
    | seqS h1 => cases h1
  · exact .inl (.seqL _ (.reap hfc hstc (fun y hy => (hdt y hy).2.1) hu))

/-- A scope's end: `jforget x; drop x; off x` for a drop-flagged slot (`own x =
    true`), `drop x; off x` for a non-drop-flagged slot (`own x = false`,
    borrowed or heapless owner). -/
theorem scopeEnd_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {sl : A2.Slot} {a' : Nat → Bool} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hst : m.st x = some sl) (hd : DropSlot m.alloc sl a') (hx : x ∈ S)
    (hr : RelK P own S R (.scope x .skip) m st ownMap) :
    Lost P S m (.scope x .skip) .skip ∨ ∃ s2 : SK, s2.stmt = .skip ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.scope x .skip) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 ({ m with alloc := a' }.remove x) st' ownMap' := by
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  cases hox : own x with
  | true =>
    obtain ⟨st1, hrun1, -, hjr1, hr1⟩ := tie_jforget hr x
    obtain ⟨fr', live', hrun, hr', _⟩ := tie_dropSlot hr1.rel hx hst hd
    obtain ⟨st', hrun2, hr2⟩ := lift2 hr1 (o1 := .drop x) (o2 := .off x)
      (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun hr'
    have hjr2 : st'.jr = st1.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun2
    refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [.jforget x, .drop x, .off x],
      st', _, fun _ p2 h2 => by cases h2; exact .scope hox (by simp) .skip,
      by show runJOps ([.jforget x] ++ [D.Op.toJOp (.drop x), D.Op.toJOp (.off x)]) st = some st'
         rw [runJOps_append, hrun1]; exact hrun2,
      ⟨hr2, hj.unbind (x := x) (by simp [Mem.remove, A2.upd]) (fun z hzx => by simp [Mem.remove, upd_ne _ _ hzx])
        (fun y hyx => by rw [hjr2, hjr1]; simp [hyx])
        (by rw [hjr2, hjr1]; simp)
        (fun z hz => by
          rw [run2_drop_off_flg hrun2, run_jforget_flg hrun1]
          by_cases hzx : z = x
          · subst hzx; simp [Owns, Mem.remove]
          · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.remove, upd_ne _ _ hzx]),
        ho.remove⟩⟩
  | false =>
    obtain ⟨fr', live', hrun, hr', _⟩ := tie_dropSlot hr.rel hx hst hd
    obtain ⟨st', hrun2, hr2⟩ := lift2 hr (o1 := .drop x) (o2 := .off x)
      (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun hr'
    have hjr2 : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun2
    refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [.drop x, .off x],
      st', _, fun _ p2 h2 => by cases h2; exact .scopeB hox (by simp) .skip, hrun2,
      ⟨hr2, hj.unbind (x := x) (by simp [Mem.remove, A2.upd]) (fun z hzx => by simp [Mem.remove, upd_ne _ _ hzx])
        (fun y _ => by rw [hjr2])
        (by rw [hjr2]; exact fun h => by have := ((hj x hx).1.mpr h).2; rw [hox] at this; cases this)
        (fun z hz => by
          rw [run2_drop_off_flg hrun2]
          by_cases hzx : z = x
          · subst hzx; simp [Owns, Mem.remove]
          · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.remove, upd_ne _ _ hzx]),
        ho.remove⟩⟩

/-- The end of an `in` parameter's scope (`rbindSkip`): a borrowing slot's
    scope end, its slot removed with no block dropped. -/
theorem rbindEnd_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {w : Option Val} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hst : m.st x = some ⟨false, w⟩) (hx : x ∈ S)
    (hr : RelK P own S R (.rbind x .skip) m st ownMap) :
    Lost P S m (.rbind x .skip) .skip ∨ ∃ s2 : SK, s2.stmt = .skip ∧ s2.WF ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.rbind x .skip) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 (m.remove x) st' ownMap' := by
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  have hox : own x = false := by
    cases h : own x
    · rfl
    · have := (ho x hx _ hst).1 h; simp at this
  obtain ⟨fr', live', hrun, hr', _⟩ := tie_dropSlot hr.rel hx hst (DropSlot.borrowed (a := m.alloc))
  obtain ⟨st', hrun2, hr2⟩ := lift2 hr (o1 := .drop x) (o2 := .off x)
    (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun hr'
  have hjr2 : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun2
  refine .inr ⟨.skip, rfl, trivial, trivial, fun _ h => (List.not_mem_nil h).elim, [.drop x, .off x],
    st', _, fun _ p2 h2 => by cases h2; exact .rbind hox .skip, hrun2,
    ⟨hr2, hj.unbind (x := x) (by simp [Mem.remove, A2.upd]) (fun z hzx => by simp [Mem.remove, upd_ne _ _ hzx])
      (fun y _ => by rw [hjr2])
      (by rw [hjr2]; exact fun h => by have := ((hj x hx).1.mpr h).2; rw [hox] at this; cases this)
      (fun z hz => by
        rw [run2_drop_off_flg hrun2]
        by_cases hzx : z = x
        · subst hzx; simp [Owns, Mem.remove]
        · simp only [hzx, ite_false]; rw [(hj z hz).2]; simp [Owns, Mem.remove, upd_ne _ _ hzx]),
      ho.remove⟩⟩

/-- A block left by an exit of it: what the exit leaves runs next, the ends
    of the scopes it leaves (`SK.exitAt`), with no operation of its own. -/
theorem blockExit_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {body : SK} {e : Stmt} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hwf : body.WF) (hcl : body.CallsHl P S R own hl) (hS : ∀ z ∈ body.ovars P, z ∈ S)
    (hx : ExitAt body.stmt 0 e) (hr : RelK P own S R (.block body) m st ownMap) :
    Lost P S m (.block body.stmt) e ∨ ∃ s2 : SK, s2.stmt = e ∧ s2.noMid ∧ s2.hlVars = [] ∧ s2.CallsHl P S R own hl ∧
      (∀ z ∈ s2.ovars P, z ∈ S) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (.block body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m st' ownMap' := by
  obtain ⟨e', rfl, hn, hc', hv, hhl, hq, hd, hcn, hde, hlx⟩ :=
    SK.exitAt (P := P) (own := own) (rv := rv) (S := S) (R := R) (hl := hl) body hwf hcl hx
  refine .inr ⟨e', rfl, hn, hhl, hc', fun z hz => hS z (hv z hz), [], st, ownMap,
    fun o p2 h2 => ?_, rfl, ?_⟩
  · obtain ⟨rfl, hp⟩ := hlx o p2 h2
    exact .blockX0 hp
  · simp only [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?, hq, hd, hcn, hde] at hr
    exact (RelK.of_noMid hn).mpr hr

/-! ## Channel operations (AGORA-1242) -/

/-- **AGORA-1274: a call's result at its end.** While a call runs whose
    owned result the binding `x` takes unflagged (`own x = false`), its
    frame's relation carries a typed bundle of the callee frame (`CBund`):
    after the callee's last step the value `x` owns is well formed at the
    callee's result type, so a heapless one owns no block. -/
theorem mid_end_wfv {P : Prog} (hP : ProgOK P) {own : Var → Bool} {S R : List Var} {x : Var}
    {fn : Fn} {M : Mem} {w : Option (List Var × Var)} {c c' : Stmt} {k : SK} {m m' : Mem}
    {st : D.JState} {ownMap : Nat → List Nat}
    (hr : RelK P own S R (SK.mid x fn M w c k) m st ownMap) (hcd : MemCodes P m)
    (hstc : Step P m c (.ok m' c')) (h0 : own x = false) (h1 : fn.resOwn = true)
    {v : Val} (hv : m'.st x = some ⟨true, some v⟩) : WFv fn.resTy v := by
  simp only [RelK, SK.call?] at hr
  exact ((hr.2.2.2.2.2.2.2.2.2.2 h0 h1).step hP hcd hstc).wfv hv

/-- …so a heapless result owns no block (`WFv.ids_nil_of_isHeapless`). -/
theorem mid_end_ids_nil {P : Prog} (hP : ProgOK P) {own : Var → Bool} {S R : List Var} {x : Var}
    {fn : Fn} {M : Mem} {w : Option (List Var × Var)} {c c' : Stmt} {k : SK} {m m' : Mem}
    {st : D.JState} {ownMap : Nat → List Nat}
    (hr : RelK P own S R (SK.mid x fn M w c k) m st ownMap) (hcd : MemCodes P m)
    (hstc : Step P m c (.ok m' c')) (h0 : own x = false) (h1 : fn.resOwn = true)
    (hhl : fn.resTy.isHeapless = true) {v : Val} (hv : m'.st x = some ⟨true, some v⟩) : v.ids = [] :=
  (mid_end_wfv hP hr hcd hstc h0 h1 hv).ids_nil_of_isHeapless hhl

/-- Updating `m.blk` and non-decreasing `m.nid` (with `m.alloc` and `m.st`
    unchanged) preserves `FrameRel`, `FrameRelR`, `JReg`, and `OwnAgree`. -/
theorem frameRel_blk_nid {S : List Var} {m m' : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap)
    (ha : m'.alloc = m.alloc) (hn : m.nid ≤ m'.nid) (hs : m'.st = m.st) :
    FrameRel S m' fr live ownMap where
  nodup := hr.nodup
  liveMade := hr.liveMade
  valMade := hr.valMade
  outside := hr.outside
  addrLive := fun b hb i hi =>
    ⟨ha ▸ (hr.addrLive b hb i hi).1, Nat.lt_of_lt_of_le (hr.addrLive b hb i hi).2 hn⟩
  addrDisj := hr.addrDisj
  ownIff := fun x hx => hs ▸ hr.ownIff x hx
  held := fun b hb => hs ▸ hr.held b hb
  uniqOwner := hr.uniqOwner

/-- Binding a fresh slot `x ∈ S` (`m.st x = none`) to an owned value `v` whose
    addresses are live and disjoint from every live D block: `D.Op.new x`. -/
theorem tie_letv_own_disj {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S m fr live ownMap) {x : Var} (hx : x ∈ S)
    (hnone : m.st x = none) {v : Val}
    (hal : ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
    (hdisj : ∀ b ∈ live, ∀ i ∈ ownMap b, i ∉ v.ids) :
    ∃ fr' live',
      D.stepC fr live (.new x) = some (fr', live') ∧
      FrameRel S (m.set x ⟨true, some v⟩) fr' live'
        (fun b => if b = fr.next then v.ids else ownMap b) := by
  let bNew := fr.next
  let fr' : D.Fr := { next := bNew + 1, val := D.upd fr.val x (some bNew), flg := D.upd fr.flg x true }
  let live' := bNew :: live
  let ownMap' := fun b => if b = bNew then v.ids else ownMap b
  have hbNotLive : bNew ∉ live := fun hm => Nat.lt_irrefl bNew (hr.liveMade bNew hm)
  refine ⟨fr', live', rfl, ?_⟩
  refine
    { nodup := List.nodup_cons.mpr ⟨hbNotLive, hr.nodup⟩
      liveMade := fun b hb => by
        rcases List.mem_cons.mp hb with rfl | hb
        · exact Nat.lt_succ_self _
        · exact Nat.lt_succ_of_lt (hr.liveMade b hb)
      valMade := fun s b hs => by
        by_cases hsx : s = x
        · subst hsx; simp [fr', D.upd] at hs; subst hs; exact Nat.lt_succ_self _
        · simp [fr', D.upd, hsx] at hs; exact Nat.lt_succ_of_lt (hr.valMade s b hs)
      outside := fun y hy => by
        have hyx : y ≠ x := fun h => hy (h ▸ hx)
        simp [fr', D.upd, hyx, hr.outside y hy]
      addrLive := fun b hb i hi => by
        rcases List.mem_cons.mp hb with rfl | hb
        · rw [ite_eq_left rfl] at hi; exact hal i hi
        · have hne : b ≠ bNew := fun h => hbNotLive (h ▸ hb)
          rw [ite_eq_right hne] at hi; exact hr.addrLive b hb i hi
      addrDisj := fun b1 hb1 b2 hb2 hne i hi1 hi2 => by
        rcases List.mem_cons.mp hb1 with rfl | hb1 <;> rcases List.mem_cons.mp hb2 with rfl | hb2
        · exact hne rfl
        · have hb2n : b2 ≠ bNew := fun h => hbNotLive (h ▸ hb2)
          rw [ite_eq_left rfl] at hi1; rw [ite_eq_right hb2n] at hi2
          exact hdisj b2 hb2 i hi2 hi1
        · have hb1n : b1 ≠ bNew := fun h => hbNotLive (h ▸ hb1)
          rw [ite_eq_right hb1n] at hi1; rw [ite_eq_left rfl] at hi2
          exact hdisj b1 hb1 i hi1 hi2
        · have hb1n : b1 ≠ bNew := fun h => hbNotLive (h ▸ hb1)
          have hb2n : b2 ≠ bNew := fun h => hbNotLive (h ▸ hb2)
          rw [ite_eq_right hb1n] at hi1; rw [ite_eq_right hb2n] at hi2
          exact hr.addrDisj b1 hb1 b2 hb2 hne i hi1 hi2
      ownIff := fun y hy => by
        by_cases hyx : y = x
        · subst hyx
          simp only [Mem.set, A2.upd, ↓reduceIte]
          exact .inr ⟨bNew, List.mem_cons_self, by simp [fr', D.upd], by simp [fr', D.upd], ite_eq_left rfl⟩
        · simp only [Mem.set, A2.upd, hyx, ↓reduceIte]
          have ho := hr.ownIff y hy
          cases hsy : m.st y with
          | none => rw [hsy] at ho; simpa [fr', D.upd, hyx] using ho
          | some sl =>
            cases sl with
            | mk o ov =>
              cases o with
              | false => rw [hsy] at ho; simpa [fr', D.upd, hyx] using ho
              | true =>
                cases ov with
                | none => rw [hsy] at ho; simpa [fr', D.upd, hyx] using ho
                | some w =>
                  rw [hsy] at ho
                  rcases ho with ⟨hw, hf⟩ | ⟨b, hb, hv, hf, hm⟩
                  · exact .inl ⟨hw, by simpa [fr', D.upd, hyx] using hf⟩
                  · have hbn : b ≠ bNew := fun h => hbNotLive (h ▸ hb)
                    exact .inr ⟨b, List.mem_cons_of_mem _ hb, by simpa [fr', D.upd, hyx] using hv,
                      by simpa [fr', D.upd, hyx] using hf, by rw [ite_eq_right hbn]; exact hm⟩
      held := fun b hb => by
        rcases List.mem_cons.mp hb with rfl | hb
        · exact ⟨x, hx, v, by simp [Mem.set], by simp [fr', D.upd], by simp [fr', D.upd], ite_eq_left rfl⟩
        · obtain ⟨y, hy, w, hsy, hv, hf, hm⟩ := hr.held b hb
          have hyx : y ≠ x := fun h => by subst h; rw [hnone] at hsy; cases hsy
          have hbn : b ≠ bNew := fun h => hbNotLive (h ▸ hb)
          exact ⟨y, hy, w, by simpa [Mem.set, upd_ne _ _ hyx] using hsy,
            by simpa [fr', D.upd, hyx] using hv, by simpa [fr', D.upd, hyx] using hf,
            by rw [ite_eq_right hbn]; exact hm⟩
      uniqOwner := fun y z b hy hz hb hvy hfy hvz hfz => by
        rcases List.mem_cons.mp hb with rfl | hb
        · have hyx : y = x := by
            by_cases h : y = x
            · exact h
            · simp [fr', D.upd, h] at hvy
              exact absurd (hr.valMade y bNew hvy) (Nat.lt_irrefl _)
          have hzx : z = x := by
            by_cases h : z = x
            · exact h
            · simp [fr', D.upd, h] at hvz
              exact absurd (hr.valMade z bNew hvz) (Nat.lt_irrefl _)
          exact hyx.trans hzx.symm
        · have hbn : b ≠ bNew := fun h => hbNotLive (h ▸ hb)
          have hyx : y ≠ x := fun h => by subst h; simp [fr', D.upd] at hvy; exact hbn hvy.symm
          have hzx : z ≠ x := fun h => by subst h; simp [fr', D.upd] at hvz; exact hbn hvz.symm
          simp [fr', D.upd, hyx] at hvy hfy
          simp [fr', D.upd, hzx] at hvz hfz
          exact hr.uniqOwner y z b hy hz hb hvy hfy hvz hfz }

theorem chanHl_reap {hl : List Var} {S : List Var} {m : Mem} {k : Nat} {t : Ty} {p : Val}
    (hch : ChanHl hl m) (hk : m.blk k = some ⟨t, .dead, some p⟩)
    (hhlS : ∀ a ∈ hl, a ∈ S) (hlt : ∀ y ∈ S, y < m.nv) :
    ChanHl hl { (m.set m.nv ⟨true, some p⟩) with nv := m.nv + 1, blk := upd m.blk k (some ⟨t, .dead, none⟩) } :=
  hch.mono_ty (BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl) (fun a ha => by
    have han : a ≠ m.nv := Nat.ne_of_lt (hlt a (hhlS a ha))
    exact .inl (by simp [Mem.set, upd_ne _ _ han]))

/-- Step 0 → 1 of `chan_new`: allocates the internal queue `q`, entering
    `chanNewMid 1` with no D operation yet. -/
theorem letChanNew_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {q k p x : Var} {el : Ty} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letChanNew q k p x el body).stmt (.ok m' s'))
    (hwf : (SK.letChanNew q k p x el body).WF)
    (hcl : (SK.letChanNew q k p x el body).CallsHl P S R own hl)
    (hS : ∀ z ∈ (SK.letChanNew q k p x el body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv)
    (hr : RelK P own S R (SK.letChanNew q k p x el body) m st ownMap)
    (hch : ChanHl hl m) (_hhlS : ∀ a ∈ hl, a ∈ S) :
    Lost P S m (SK.letChanNew q k p x el body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ (∀ m0, Took P m (SK.letChanNew q k p x el body) m0 s2) ∧ s2.CallsHl P S R own hl ∧
      (∀ z ∈ s2.ovars P, z ∈ S) ∧ (∀ v ∈ s2.hlVars, v ∈ (SK.letChanNew q k p x el body).hlVars) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letChanNew q k p x el body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧ RelChanHl hl s2 m' := by
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  obtain ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hclb⟩ := hcl
  cases h with
  | reap hs hk _ =>
    refine .inr ⟨.dtor m (.scopeD m.nv _ .skip) (.letChanNew q k p x el body), rfl, ⟨rfl, rfl, hwf⟩, fun _ => .reap (by assumption),
      ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hclb⟩,
      hS, fun _ hv => hv, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | dtor hq => exact hq, rfl, ?_, ?_⟩
    · simp only [RelK, SK.call?, SK.dt?]
      exact ⟨hr, hj, fun y hy => ⟨covA_reap (any := false) (.inl rfl) (hlt y hy), nmx_reap (hlt y hy),
        Nat.lt_succ_of_lt (hlt y hy)⟩, .scopeD _ _ _, ho⟩
    · simp only [RelChanHl, SK.call?, SK.dt?]
      exact ⟨hch, fun _ => BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl⟩
  | letv hq_none hev =>
    cases hev with
    | new hes =>
      refine .inr ⟨.chanNewMid 1 q k p x el m [] body, rfl, ⟨(fun _ h => by cases h), hwf⟩, fun _ => (fun _ _ _ hf => by cases hf; exact .inr .chan),
        ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hclb⟩,
        hS, fun _ hv => hv, [], st, ownMap,
        fun _ p2 h2 => by cases h2 with | chanNewMid hq => exact .letChanNew hq,
        rfl, ?_, ?_⟩
      · simp only [RelK, SK.call?, SK.dt?, SK.cn?, ChanNewInv]
        exact ⟨hr, hj, ho, hq_none, fun z _ hzq => .inl (by simp [Mem.set, upd_ne _ _ hzq]),
          ⟨_, by dsimp [Mem.set, A2.upd]; rw [ite_eq_left rfl]⟩⟩
      · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?]
        exact ⟨hch, fun _ => BlkTyLe.of_eq (Nat.le_add_right _ _) rfl⟩

/-- Helper: re-owning `M` to `m'` when `m'.st` keeps `M.st` (`KO`) outside
    `{q, k, p, x}` (all `none` in `M`), `q, p` are moved out, `k` is unowned,
    and `x` holds `.lk nid` (`ids = []`), executing `[put q, put k, put p, new x, jpush x x]`. -/
theorem chanNew_finish_ops {own : Var → Bool} {S R : List Var} {q k p x : Var} {nid : Nat}
    {M m' : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hqk : q ≠ k) (hqp : q ≠ p) (hqx : q ≠ x) (hkp : k ≠ p) (hkx : k ≠ x) (hpx : p ≠ x)
    (hqS : q ∈ S) (hkS : k ∈ S) (hpS : p ∈ S) (hxS : x ∈ S)
    (hoq : own q = false) (hok : own k = false) (hop : own p = false) (hox : own x = true)
    (hqM : M.st q = none) (hkM : M.st k = none) (hpM : M.st p = none) (hxM : M.st x = none)
    (hother : ∀ z ∈ S, z ≠ q → z ≠ k → z ≠ p → z ≠ x → KO (M.st z) (m'.st z))
    (hq' : m'.st q = some ⟨true, none⟩) (hk' : m'.st k = some ⟨false, some (.int 0)⟩)
    (hp' : m'.st p = some ⟨true, none⟩) (hx' : m'.st x = some ⟨true, some (.lk nid)⟩)
    (hrM : FrameRelR S R M st ownMap) (hjM : JReg own S M st) (hoM : OwnAgree own S M)
    (hh : HeapOK m') :
    ∃ st' ownMap',
      runJOps [.put q, .put k, .put p, .new x, .jpush x x] st = some st' ∧
      FrameRelR S R m' st' ownMap' ∧ JReg own S m' st' ∧ OwnAgree own S m' := by
  let m0 : Mem := { m' with st := fun z => if z = q ∨ z = k ∨ z = p ∨ z = x then none else m'.st z }
  have hown0 : ∀ z v, OwnedAt m0 z v → OwnedAt m' z v := by
    intro z v h
    dsimp only [OwnedAt, m0] at h
    split at h
    · cases h
    · exact h
  have hh0 : HeapOK m0 :=
    { nodup := fun z t h => hh.nodup z t (hown0 z t h)
      disj := fun z1 z2 t1 t2 hne h1 h2 => hh.disj z1 z2 t1 t2 hne (hown0 z1 t1 h1) (hown0 z2 t2 h2)
      alloc := fun z t h => hh.alloc z t (hown0 z t h)
      blk := fun k0 bl hk0 =>
        ⟨(hh.blk k0 bl hk0).1, (hh.blk k0 bl hk0).2.1,
         fun i hi => ⟨((hh.blk k0 bl hk0).2.2 i hi).1, ((hh.blk k0 bl hk0).2.2 i hi).2.1,
           fun z t h => ((hh.blk k0 bl hk0).2.2 i hi).2.2.1 z t (hown0 z t h),
           ((hh.blk k0 bl hk0).2.2 i hi).2.2.2⟩⟩
      views := hh.views }
  have hko0 : ∀ z ∈ S, KO (M.st z) (m0.st z) := by
    intro z hz
    dsimp only [m0]
    by_cases hzq : z = q
    · subst hzq; simp [hqM]; exact .inl rfl
    · by_cases hzk : z = k
      · subst hzk; simp [hkM]; exact .inl rfl
      · by_cases hzp : z = p
        · subst hzp; simp [hpM]; exact .inl rfl
        · by_cases hzx : z = x
          · subst hzx; simp [hxM]; exact .inl rfl
          · simp only [hzq, hzk, hzp, hzx, or_self, ↓reduceIte]
            exact hother z hz hzq hzk hzp hzx
  obtain ⟨ow0, hrR0, hj0⟩ := close_ko hrM hjM hko0 hh0
  have ho0 : OwnAgree own S m0 := hoM.ko hko0
  have hq0 : m0.st q = none := by simp [m0]
  have hk0 : m0.st k = none := by simp [m0]
  have hp0 : m0.st p = none := by simp [m0]
  have hx0 : m0.st x = none := by simp [m0]
  -- Step 2: run `.put q` (sets q to ⟨true, none⟩)
  obtain ⟨fr1, lv1, hst1, hrel1⟩ := tie_letv_put hrR0.rel hqS hq0 (sl := ⟨true, none⟩) trivial
  obtain ⟨st1, hrun1, hr1⟩ := lift1 hrR0 (o := .put q) (by simp [D.Op.slots, hqS]) hst1 hrel1
  -- Step 3: run `.put k` (sets k to ⟨false, some (.int 0)⟩)
  have hk1 : (m0.set q ⟨true, none⟩).st k = none := by simp [Mem.set, upd_ne _ _ hqk.symm, hk0]
  obtain ⟨fr2, lv2, hst2, hrel2⟩ := tie_letv_put hr1.rel hkS hk1 (sl := ⟨false, some (.int 0)⟩) trivial
  obtain ⟨st2, hrun2, hr2⟩ := lift1 hr1 (o := .put k) (by simp [D.Op.slots, hkS]) hst2 hrel2
  -- Step 4: run `.put p` (sets p to ⟨true, none⟩)
  have hp2 : ((m0.set q ⟨true, none⟩).set k ⟨false, some (.int 0)⟩).st p = none := by
    simp [Mem.set, upd_ne _ _ hkp.symm, upd_ne _ _ hqp.symm, hp0]
  obtain ⟨fr3, lv3, hst3, hrel3⟩ := tie_letv_put hr2.rel hpS hp2 (sl := ⟨true, none⟩) trivial
  obtain ⟨st3, hrun3, hr3⟩ := lift1 hr2 (o := .put p) (by simp [D.Op.slots, hpS]) hst3 hrel3
  -- Step 5: run `.new x` (sets x to ⟨true, some (.lk nid)⟩, ids = [])
  have hx3 : (((m0.set q ⟨true, none⟩).set k ⟨false, some (.int 0)⟩).set p ⟨true, none⟩).st x = none := by
    simp [Mem.set, upd_ne _ _ hpx.symm, upd_ne _ _ hkx.symm, upd_ne _ _ hqx.symm, hx0]
  obtain ⟨fr4, lv4, hst4, hrel4⟩ :=
    tie_letv_own_disj hr3.rel hxS hx3 (v := .lk nid) (fun _ hi => by cases hi) (fun _ _ _ _ hi => by cases hi)
  have hm4_eq : ((((m0.set q ⟨true, none⟩).set k ⟨false, some (.int 0)⟩).set p ⟨true, none⟩).set x
      ⟨true, some (.lk nid)⟩) = m' := by
    cases m' with
    | mk alloc nid0 nv st_m blk_m dt_m pan_m =>
      simp only [m0, Mem.set]
      congr 1
      funext z
      by_cases hzx : z = x
      · subst hzx; simp [A2.upd]; exact hx'.symm
      · rw [upd_ne _ _ hzx]
        by_cases hzp : z = p
        · subst hzp; simp [A2.upd]; exact hp'.symm
        · rw [upd_ne _ _ hzp]
          by_cases hzk : z = k
          · subst hzk; simp [A2.upd]; exact hk'.symm
          · rw [upd_ne _ _ hzk]
            by_cases hzq : z = q
            · subst hzq; simp [A2.upd]; exact hq'.symm
            · rw [upd_ne _ _ hzq]; simp [hzq, hzk, hzp, hzx]
  rw [hm4_eq] at hrel4
  obtain ⟨st4, hrun4, hr4⟩ := lift1 hr3 (o := .new x) (by simp [D.Op.slots, hxS]) hst4 hrel4
  -- Step 6: run `.jpush x x`
  have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
  have hjr2 : st2.jr = st1.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun2
  have hjr3 : st3.jr = st2.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun3
  have hjr4 : st4.jr = st3.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun4
  have hfrx : x ∉ st.jr.map Prod.fst := JReg.fresh hrR0 hj0 hx0
  obtain ⟨st5, hrun5, -, hjr5, hr5⟩ := tie_jpush hr4 hxS (by rw [hjr4, hjr3, hjr2, hjr1]; exact hfrx)
  have hrun_all : runJOps [.put q, .put k, .put p, .new x, .jpush x x] st = some st5 := by
    show runJOps ([D.Op.toJOp (.put q)] ++ [.put k, .put p, .new x, .jpush x x]) st = some st5
    rw [runJOps_append, hrun1]
    show runJOps ([D.Op.toJOp (.put k)] ++ [.put p, .new x, .jpush x x]) st1 = some st5
    rw [runJOps_append, hrun2]
    show runJOps ([D.Op.toJOp (.put p)] ++ [.new x, .jpush x x]) st2 = some st5
    rw [runJOps_append, hrun3]
    show runJOps ([D.Op.toJOp (.new x)] ++ [.jpush x x]) st3 = some st5
    rw [runJOps_append, hrun4]
    exact hrun5
  refine ⟨st5, _, hrun_all, hr5, ?_, ?_⟩
  · -- JReg own S m' st5
    intro z hz
    have hflg5 : st5.fr.flg z =
        if z = x then true
        else if z = p then false
        else if z = k then false
        else if z = q then false
        else st.fr.flg z := by
      rw [run_jpush_flg hrun5, run1_new_flg hrun4, run1_put_flg hrun3, run1_put_flg hrun2, run1_put_flg hrun1]
    refine ⟨?_, ?_⟩
    · rw [hjr5, hjr4, hjr3, hjr2, hjr1]
      by_cases hzx : z = x
      · subst hzx; simp [hx', hox]
      · simp only [List.mem_cons, Prod.mk.injEq, hzx, and_self, false_or]
        by_cases hzp : z = p
        · subst hzp
          refine ⟨fun ⟨_, ht⟩ => (by rw [hop] at ht; cases ht), fun hm => ?_⟩
          have := ((hj0 z hz).1.mpr hm).2; rw [hop] at this; cases this
        · by_cases hzk : z = k
          · subst hzk
            refine ⟨fun ⟨_, ht⟩ => (by rw [hok] at ht; cases ht), fun hm => ?_⟩
            have := ((hj0 z hz).1.mpr hm).2; rw [hok] at this; cases this
          · by_cases hzq : z = q
            · subst hzq
              refine ⟨fun ⟨_, ht⟩ => (by rw [hoq] at ht; cases ht), fun hm => ?_⟩
              have := ((hj0 z hz).1.mpr hm).2; rw [hoq] at this; cases this
            · have hz0 : m0.st z = m'.st z := by simp [m0, hzq, hzk, hzp, hzx]
              rw [← hz0]; exact (hj0 z hz).1
    · rw [hflg5]
      by_cases hzx : z = x
      · subst hzx; simp [hox, Owns, hx']
      · simp only [hzx, ite_false]
        by_cases hzp : z = p
        · subst hzp; simp [hop]
        · simp only [hzp, ite_false]
          by_cases hzk : z = k
          · subst hzk; simp [hok]
          · simp only [hzk, ite_false]
            by_cases hzq : z = q
            · subst hzq; simp [hoq]
            · simp only [hzq, ite_false]
              have hz0 : m0.st z = m'.st z := by simp [m0, hzq, hzk, hzp, hzx]
              rw [(hj0 z hz).2]; simp [Owns, hz0]
  · -- OwnAgree own S m'
    intro z hz sl hsl
    by_cases hzx : z = x
    · subst hzx; rw [hx'] at hsl; cases hsl
      exact ⟨fun _ => rfl, fun hof _ _ _ => (by rw [hox] at hof; cases hof)⟩
    · by_cases hzp : z = p
      · subst hzp; rw [hp'] at hsl; cases hsl
        exact ⟨fun ht => (by simp [hop] at ht), fun _ _ _ hv => by cases hv⟩
      · by_cases hzk : z = k
        · subst hzk; rw [hk'] at hsl; cases hsl
          exact ⟨fun ht => (by simp [hok] at ht), fun _ hf => by cases hf⟩
        · by_cases hzq : z = q
          · subst hzq; rw [hq'] at hsl; cases hsl
            exact ⟨fun ht => (by simp [hoq] at ht), fun _ _ _ hv => by cases hv⟩
          · have hz0 : m0.st z = m'.st z := by simp [m0, hzq, hzk, hzp, hzx]
            exact ho0 z hz sl (hz0.trans hsl)

/-- Steps 1 → 2, 2 → 3, and 3 → 4 of `chan_new` (`chanNewMid`), including any
    intervening destructor `reap` frame `c`. -/
theorem chanNewMid_lowK {P : Prog} (hP : ProgOK P) {S R hl : List Var} {own : Var → Bool}
    {rv : Var → Option Var} {stg : Nat} {q k p x : Var} {el : Ty} {M : Mem} {c : List Stmt}
    {body : SK} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.chanNewMid stg q k p x el M c body).stmt (.ok m' s'))
    (hwf : (SK.chanNewMid stg q k p x el M c body).WF)
    (hcl : (SK.chanNewMid stg q k p x el M c body).CallsHl P S R own hl)
    (hS : ∀ z ∈ (SK.chanNewMid stg q k p x el M c body).ovars P, z ∈ S)
    (hlt : ∀ y ∈ S, y < m.nv) (hcd : MemCodes P m)
    (ht : TypedAt P m (SK.chanNewMid stg q k p x el M c body).stmt)
    (hck : CatchOK m (SK.chanNewMid stg q k p x el M c body).stmt)
    (hnv : m.nv ≤ m'.nv) (hh : HeapOK m')
    (hr : RelK P own S R (SK.chanNewMid stg q k p x el M c body) m st ownMap)
    (hch : RelChanHl hl (SK.chanNewMid stg q k p x el M c body) m)
    (hhlS : ∀ a ∈ hl, a ∈ S) :
    Lost P S m (SK.chanNewMid stg q k p x el M c body).stmt s' ∨ ∃ s2 : SK, ∃ hl2 : List Var, s2.stmt = s' ∧ s2.WF ∧
        (s2.noMid ∨ ∃ stg2 c2, s2 = .chanNewMid stg2 q k p x el M c2 body) ∧ s2.CallsHl P S R own hl2 ∧
      (∀ z ∈ s2.ovars P, z ∈ S) ∧
      (hl2 = hl ∨ (el.isHeapless = true ∧ hl2 = x :: hl)) ∧
      (∀ v ∈ s2.hlVars, v ∈ (SK.chanNewMid stg q k p x el M c body).hlVars) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.chanNewMid stg q k p x el M c body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧ RelChanHl hl2 s2 m' := by
  have hqS : q ∈ S := hS q List.mem_cons_self
  have hkS : k ∈ S := hS k (List.mem_cons_of_mem _ List.mem_cons_self)
  have hpS : p ∈ S := hS p (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  have hxS : x ∈ S := hS x (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self)))
  obtain ⟨hchM, hbtM⟩ : ChanHl hl M ∧ (hl ≠ [] → BlkTyLe M m) := hch
  have hbtM' : hl ≠ [] → BlkTyLe M m' := fun hne => (hbtM hne).trans (Step.blkTyLe h)
  simp only [RelK, SK.call?, SK.dt?, SK.cn?] at hr
  obtain ⟨hrM, hjM, hoM, hcn_c⟩ := hr
  obtain ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hclb⟩ := hcl
  -- Helper: when a `reap` fires on `c = []`, pushing `.scopeD m.nv f0 .skip` onto `[]`.
  have step_reap : ∀ {rest : Stmt} {wrap : Stmt → Stmt} {k0 f0 : Nat} {t0 : Ty} {p0 : Val},
      c = [] → ChanNewInv stg S q k p M m →
      m.blk k0 = some ⟨t0, .dead, some p0⟩ →
      (let m0 := m.set m.nv ⟨true, some p0⟩
       m' = { m0 with nv := m.nv + 1, blk := upd m.blk k0 (some ⟨t0, .dead, none⟩) }) →
      (∀ c', (SK.chanNewMid stg q k p x el M c' body).stmt = wrap (c'.foldr Stmt.seq rest)) →
      s' = wrap (.seq (.scopeD m.nv f0 .skip) rest) →
      Lost P S m (SK.chanNewMid stg q k p x el M c body).stmt s' ∨ ∃ s2 : SK, ∃ hl2 : List Var, s2.stmt = s' ∧ s2.WF ∧
        (s2.noMid ∨ ∃ stg2 c2, s2 = .chanNewMid stg2 q k p x el M c2 body) ∧ s2.CallsHl P S R own hl2 ∧
        (∀ z ∈ s2.ovars P, z ∈ S) ∧
        (hl2 = hl ∨ (el.isHeapless = true ∧ hl2 = x :: hl)) ∧
        (∀ v ∈ s2.hlVars, v ∈ (SK.chanNewMid stg q k p x el M c body).hlVars) ∧
        ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
          LowK P own rv (SK.chanNewMid stg q k p x el M c body) o (ops ++ p2)) ∧
          runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧ RelChanHl hl2 s2 m' := by
    intro rest wrap k0 f0 t0 p0 hcnil hcnm hk0 hm' hwrap hs'
    subst hcnil; dsimp only at hm'; subst hm'
    refine .inr ⟨.chanNewMid stg q k p x el M [.scopeD m.nv f0 .skip] body, hl,
      by rw [hwrap, hs']; rfl,
      ⟨fun d0 hd0 => (List.mem_singleton.mp hd0) ▸ rfl, hwf.2⟩, .inr ⟨_, _, rfl⟩,
      ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hclb⟩,
      hS, .inl rfl, fun _ hv => hv, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | chanNewMid hq => exact .chanNewMid hq, rfl, ?_, ?_⟩
    · simp only [RelK, SK.call?, SK.dt?, SK.cn?]
      exact ⟨hrM, hjM, hoM,
        fun d0 hd0 => (List.mem_singleton.mp hd0) ▸ .incall (.scopeD _ _ _),
        (fun _ h => by cases h),
        m, hcnm, fun y hy => ⟨covA_reap (any := false) (.inl rfl) (hlt y hy),
          fun d0 hd0 => (List.mem_singleton.mp hd0) ▸ nmx_reap (hlt y hy),
          Nat.lt_succ_of_lt (hlt y hy)⟩⟩
    · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?]
      exact ⟨hchM, hbtM'⟩
  -- Helper: when `c = d :: ds` takes a step inside `wrap`.
  have step_dtor : ∀ {d : Stmt} {ds : List Stmt} {rest s_in : Stmt} {wrap : Stmt → Stmt}, c = d :: ds →
      Step P m (.seq d (ds.foldr Stmt.seq rest)) (.ok m' s_in) →
      TypedAt P m (.seq d (ds.foldr Stmt.seq rest)) → CatchOK m (.seq d (ds.foldr Stmt.seq rest)) →
      (∀ c', (SK.chanNewMid stg q k p x el M c' body).stmt = wrap (c'.foldr Stmt.seq rest)) →
      (∀ u v, Lost P S m u v → Lost P S m (wrap u) (wrap v)) →
      s' = wrap s_in →
      Lost P S m (SK.chanNewMid stg q k p x el M c body).stmt s' ∨ ∃ s2 : SK, ∃ hl2 : List Var, s2.stmt = s' ∧ s2.WF ∧
        (s2.noMid ∨ ∃ stg2 c2, s2 = .chanNewMid stg2 q k p x el M c2 body) ∧ s2.CallsHl P S R own hl2 ∧
        (∀ z ∈ s2.ovars P, z ∈ S) ∧
        (hl2 = hl ∨ (el.isHeapless = true ∧ hl2 = x :: hl)) ∧
        (∀ v ∈ s2.hlVars, v ∈ (SK.chanNewMid stg q k p x el M c body).hlVars) ∧
        ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
          LowK P own rv (SK.chanNewMid stg q k p x el M c body) o (ops ++ p2)) ∧
          runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧ RelChanHl hl2 s2 m' := by
    intro d ds rest s_in wrap hceq hstep ht_in hck_in hwrap hdead hs'
    subst hceq
    obtain ⟨hdtors, htail, M0, hcn0, hdt0⟩ := hcn_c
    cases hstep with
    | reap hsrc hk0 _ =>
      have hd_src : d.src = true := by simp only [Stmt.src, Bool.and_eq_true] at hsrc; exact hsrc.1
      refine .inr ⟨.chanNewMid stg q k p x el M (.scopeD m.nv _ .skip :: d :: ds) body, hl,
        by rw [hwrap, hs']; rfl,
        ⟨fun d0 hd0 => (List.mem_cons.mp hd0).elim (fun e => e ▸ rfl) (hwf.1 d0), hwf.2⟩, .inr ⟨_, _, rfl⟩,
        ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hclb⟩,
        hS, .inl rfl, fun _ hv => hv, [], st, ownMap,
        fun _ p2 h2 => by cases h2 with | chanNewMid hq => exact .chanNewMid hq, rfl, ?_, ?_⟩
      · simp only [RelK, SK.call?, SK.dt?, SK.cn?]
        exact ⟨hrM, hjM, hoM,
          fun d0 hd0 => (List.mem_cons.mp hd0).elim (fun e => e ▸ .incall (.scopeD _ _ _)) (hdtors d0),
          fun d0 hd0 => (List.mem_cons.mp hd0).elim (fun e => .inl (e ▸ hd_src)) (htail d0),
          M0, hcn0, fun y hy => ⟨covA_reap (any := false) ((hdtors d List.mem_cons_self).ko_of_src hd_src (hdt0 y hy).1) (hlt y hy),
            fun d0 hd0 => (List.mem_cons.mp hd0).elim (fun e => e ▸ nmx_reap (hlt y hy)) ((hdt0 y hy).2.1 d0),
            Nat.lt_succ_of_lt (hlt y hy)⟩⟩
      · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?]
        exact ⟨hchM, hbtM'⟩
    | seqSkip =>
      have hcnm : ChanNewInv stg S q k p M m := hcn0.ko_step hqS hkS hpS (fun y hy => (hdt0 y hy).1)
      refine .inr ⟨.chanNewMid stg q k p x el M ds body, hl, by rw [hwrap, hs'],
        ⟨fun d0 hd0 => hwf.1 d0 (List.mem_cons_of_mem _ hd0), hwf.2⟩, .inr ⟨_, _, rfl⟩,
        ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hclb⟩,
        hS, .inl rfl, fun _ hv => hv, [], st, ownMap,
        fun _ p2 h2 => by cases h2 with | chanNewMid hq => exact .chanNewMid hq, rfl, ?_, ?_⟩
      · simp only [RelK, SK.call?, SK.dt?, SK.cn?]
        cases ds with
        | nil => exact ⟨hrM, hjM, hoM, hcnm⟩
        | cons d1 ds' =>
          exact ⟨hrM, hjM, hoM, fun d0 hd0 => hdtors d0 (List.mem_cons_of_mem _ hd0),
            fun d0 hd0 => htail d0 (List.mem_cons_of_mem _ hd0),
            m, hcnm, fun y hy => ⟨covA_refl_tail (htail d1 List.mem_cons_self),
              fun d0 hd0 => (hdt0 y hy).2.1 d0 (List.mem_cons_of_mem _ hd0), (hdt0 y hy).2.2⟩⟩
      · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?]
        exact ⟨hchM, hbtM'⟩
    | seqL hstd =>
      rename_i d'
      rcases (hdtors d List.mem_cons_self).step (fun y hy => (hdt0 y hy).2.1 d List.mem_cons_self) hstd with hd' | hdead'
      · refine .inr ⟨.chanNewMid stg q k p x el M (d' :: ds) body, hl, by rw [hwrap, hs']; rfl,
          ⟨fun d0 hd0 => (List.mem_cons.mp hd0).elim
            (fun e => e ▸ Step.exitFree hstd rfl (hwf.1 d List.mem_cons_self))
            (fun hm => hwf.1 d0 (List.mem_cons_of_mem _ hm)), hwf.2⟩, .inr ⟨_, _, rfl⟩,
          ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hclb⟩,
          hS, .inl rfl, fun _ hv => hv, [], st, ownMap,
          fun _ p2 h2 => by cases h2 with | chanNewMid hq => exact .chanNewMid hq, rfl, ?_, ?_⟩
        · simp only [RelK, SK.call?, SK.dt?, SK.cn?]
          refine ⟨hrM, hjM, hoM,
            fun d0 hd0 => (List.mem_cons.mp hd0).elim (fun e => e ▸ hd') (fun hm => hdtors d0 (List.mem_cons_of_mem _ hm)),
            htail, M0, hcn0, fun y hy => ?_⟩
          obtain ⟨hco, hyn, hly⟩ := hdt0 y hy
          obtain ⟨hc', hy'⟩ := Step.covA (any := false) hP hstd hcd ht_in.seq hck_in (hyn d List.mem_cons_self) hly hco
          exact ⟨hc', fun d0 hd0 => (List.mem_cons.mp hd0).elim (fun e => e ▸ hy') (fun hm => hyn d0 (List.mem_cons_of_mem _ hm)),
            Nat.lt_of_lt_of_le hly hnv⟩
        · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?]
          exact ⟨hchM, hbtM'⟩
      · refine .inl ?_
        rw [hwrap (d :: ds), hs']
        exact hdead _ _ (.seqL _ hdead')
  have stage3 : (hst_eq : ∀ c', (SK.chanNewMid stg q k p x el M c' body).stmt =
        .scope q (.scope k (.scope p (c'.foldr Stmt.seq (.letv x (.lockNew (.prod (.vec el) .int) p) body.stmt))))) →
      (hcn3_of : ∀ m0, ChanNewInv stg S q k p M m0 →
        M.st q = none ∧ M.st k = none ∧ M.st p = none ∧
        (∀ z ∈ S, z ≠ q → z ≠ k → z ≠ p → KO (M.st z) (m0.st z)) ∧
        m0.st q = some ⟨true, none⟩ ∧ m0.st k = some ⟨false, some (.int 0)⟩ ∧
        (∃ vp, m0.st p = some ⟨true, some vp⟩)) →
      Lost P S m (SK.chanNewMid stg q k p x el M c body).stmt s' ∨ ∃ s2 : SK, ∃ hl2 : List Var, s2.stmt = s' ∧ s2.WF ∧
        (s2.noMid ∨ ∃ stg2 c2, s2 = .chanNewMid stg2 q k p x el M c2 body) ∧ s2.CallsHl P S R own hl2 ∧
        (∀ z ∈ s2.ovars P, z ∈ S) ∧
        (hl2 = hl ∨ (el.isHeapless = true ∧ hl2 = x :: hl)) ∧
        (∀ v ∈ s2.hlVars, v ∈ (SK.chanNewMid stg q k p x el M c body).hlVars) ∧
        ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
          LowK P own rv (SK.chanNewMid stg q k p x el M c body) o (ops ++ p2)) ∧
          runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧ RelChanHl hl2 s2 m' := by
    intro hst_eq hcn3_of
    rw [hst_eq c] at h ht hck
    cases hc : c with
    | cons d ds =>
      subst hc
      cases h with
      | reap hs _ _ => simp [Stmt.src] at hs
      | scopeIn h1 =>
        cases h1 with
        | reap hs _ _ => simp [Stmt.src] at hs
        | scopeIn h2 =>
          cases h2 with
          | reap hs _ _ => simp [Stmt.src] at hs
          | scopeIn h3 =>
            exact step_dtor (wrap := fun r => .scope q (.scope k (.scope p r))) rfl h3
              ht.scope.scope.scope hck hst_eq (fun _ _ hd => .scope _ (.scope _ (.scope _ hd))) rfl
    | nil =>
      subst hc
      have hcn : ChanNewInv stg S q k p M m := hcn_c
      cases h with
      | reap hs _ _ => simp [Stmt.src] at hs
      | scopeIn h1 =>
        cases h1 with
        | reap hs _ _ => simp [Stmt.src] at hs
        | scopeIn h2 =>
          cases h2 with
          | reap hs _ _ => simp [Stmt.src] at hs
          | scopeIn h3 =>
            cases h3 with
            | reap _ hk0 _ =>
              exact step_reap (wrap := fun r => .scope q (.scope k (.scope p r)))
                rfl hcn hk0 rfl hst_eq rfl
            | letv hx_none hev =>
              obtain ⟨hqM, hkM, hpM, hother, hqm, hkm, vp, hpm⟩ := hcn3_of m hcn
              cases hev with
              | lockNew htk hfr _ =>
                cases htk with
                | bor hs _ => rw [hpm] at hs; cases hs
                | own hsp =>
                  rw [hpm] at hsp; cases hsp
                  have hxM : M.st x = none := by
                    rcases hother x hxS hqx.symm hkx.symm hpx.symm with h0 | ⟨_, _, _, h2, _⟩
                    · rw [hx_none] at h0; exact h0.symm
                    · rw [hx_none] at h2; cases h2
                  let m1 := m.set p ⟨true, none⟩
                  let m2 : Mem := { m1 with nid := m1.nid + 1, blk := upd m1.blk m1.nid (some ⟨.prod (.vec el) .int, .lock, some vp⟩) }
                  have hother' : ∀ z ∈ S, z ≠ q → z ≠ k → z ≠ p → z ≠ x →
                      KO (M.st z) ((m2.set x ⟨true, some (.lk m1.nid)⟩).st z) := by
                    intro z hz hzq hzk hzp hzx
                    simp only [m2, m1, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzp]
                    exact hother z hz hzq hzk hzp
                  have hq' : (m2.set x ⟨true, some (.lk m1.nid)⟩).st q = some ⟨true, none⟩ := by
                    simp [m2, m1, Mem.set, upd_ne _ _ hqx, upd_ne _ _ hqp, hqm]
                  have hk' : (m2.set x ⟨true, some (.lk m1.nid)⟩).st k = some ⟨false, some (.int 0)⟩ := by
                    simp [m2, m1, Mem.set, upd_ne _ _ hkx, upd_ne _ _ hkp, hkm]
                  have hp' : (m2.set x ⟨true, some (.lk m1.nid)⟩).st p = some ⟨true, none⟩ := by
                    simp [m2, m1, Mem.set, upd_ne _ _ hpx]
                  have hx' : (m2.set x ⟨true, some (.lk m1.nid)⟩).st x = some ⟨true, some (.lk m1.nid)⟩ := by
                    simp [m2, m1, Mem.set]
                  obtain ⟨st', ow', hrun, hr', hj', ho'⟩ :=
                    chanNew_finish_ops hqk hqp hqx hkp hkx hpx hqS hkS hpS hxS hoq hok hop hox
                      hqM hkM hpM hxM hother' hq' hk' hp' hx' hrM hjM hoM hh
                  let hl2 := if el.isHeapless then x :: hl else hl
                  refine .inr ⟨.scope q (.scope k (.scope p (.scope x body))), hl2, rfl,
                    SK.WF.of_noMid (s := body) hwf.2, .inl hwf.2, hclb, hS,
                    by by_cases hel : el.isHeapless = true <;> simp [hl2, hel],
                    fun v hv => by
                      simp only [SK.hlVars] at hv ⊢
                      by_cases hel : el.isHeapless = true
                      · simp [hel, hv]
                      · simp [hel, hv],
                    [.put q, .put k, .put p, .new x, .jpush x x], st', ow',
                    fun _ p2 h2 => .chanNewMid h2, hrun, ?_, ?_⟩
                  · rw [RelK.of_noMid (s := .scope q (.scope k (.scope p (.scope x body)))) hwf.2]
                    exact ⟨hr', hj', ho'⟩
                  · rw [RelChanHl.of_noMid (s := .scope q (.scope k (.scope p (.scope x body)))) hwf.2]
                    have hch_old : ChanHl hl (m2.set x ⟨true, some (.lk m1.nid)⟩) := by
                      cases hl with
                      | nil => exact ChanHl.nil _
                      | cons _ _ =>
                        exact hchM.mono_ty (hbtM' (List.cons_ne_nil _ _)) (fun a ha => by
                          have haq : a ≠ q := fun e => hqhl (by subst e; exact ha)
                          have hak : a ≠ k := fun e => hkhl (by subst e; exact ha)
                          have hap : a ≠ p := fun e => hphl (by subst e; exact ha)
                          have hax : a ≠ x := fun e => hxhl (by subst e; exact ha)
                          exact .inl (hchM.eq_of_ko ha (hother' a (hhlS a ha) haq hak hap hax)))
                    by_cases hel : el.isHeapless = true
                    · simp only [hl2, hel, ite_true]
                      intro a ha
                      rcases List.mem_cons.mp ha with hax | ha
                      · subst a
                        refine ⟨fun T hT => by
                          change (m2.set x ⟨true, some (.lk m1.nid)⟩).st x = _ at hT
                          rw [hx'] at hT; cases hT; rfl, fun o k' hst' => ?_⟩
                        change (m2.set x ⟨true, some (.lk m1.nid)⟩).st x = _ at hst'
                        rw [hx'] at hst'; cases hst'
                        refine ⟨rfl, by simp [m1, Mem.set], el, hel, fun bl hbl => ?_⟩
                        simp [m1, Mem.set, A2.upd] at hbl; subst hbl; rfl
                      · exact hch_old a ha
                    · simp only [hl2, hel]
                      exact hch_old
  cases stg with
  | zero => exact stage3 (fun _ => rfl) (fun _ h => h)
  | succ n =>
    cases n with
    | zero =>
      cases hc : c with
      | cons d ds =>
        subst hc
        cases h with
        | reap hs _ _ => simp [SK.stmt, Stmt.src] at hs
        | scopeIn h1 =>
          exact step_dtor (wrap := fun r => .scope q r) rfl h1 ht.scope hck (fun _ => rfl)
            (fun _ _ hd => .scope _ hd) rfl
      | nil =>
        subst hc
        have hcn : ChanNewInv 1 S q k p M m := hcn_c
        cases h with
        | reap hs _ _ => simp [SK.stmt, Stmt.src] at hs
        | scopeIn h1 =>
          cases h1 with
          | reap _ hk0 _ =>
            exact step_reap (wrap := fun r => .scope q r) rfl hcn hk0 rfl (fun _ => rfl) rfl
          | letv hk_none hev =>
            simp only [ChanNewInv] at hcn
            obtain ⟨hqM, hother, vq, hqm⟩ := hcn
            cases hev with
            | expr he =>
              cases he
              have hkM : M.st k = none := by
                rcases hother k hkS hqk.symm with h0 | ⟨_, _, _, h2, _⟩
                · rw [hk_none] at h0; exact h0.symm
                · rw [hk_none] at h2; cases h2
              refine .inr ⟨.chanNewMid 2 q k p x el M [] body, hl, rfl, ⟨(fun _ h => by cases h), hwf.2⟩, .inr ⟨_, _, rfl⟩,
                ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hclb⟩,
                hS, .inl rfl, fun _ hv => hv, [], st, ownMap,
                fun _ p2 h2 => by cases h2 with | chanNewMid hq => exact .chanNewMid hq,
                rfl, ?_, ?_⟩
              · simp only [RelK, SK.call?, SK.dt?, SK.cn?, ChanNewInv]
                exact ⟨hrM, hjM, hoM, hqM, hkM,
                  fun z hz hzq hzk => by simp [Mem.set, upd_ne _ _ hzk]; exact hother z hz hzq,
                  ⟨vq, by simp [Mem.set, upd_ne _ _ hqk, hqm]⟩, by simp [Mem.set]⟩
              · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?]
                exact ⟨hchM, hbtM'⟩
    | succ n' =>
      cases n' with
      | zero =>
        cases hc : c with
        | cons d ds =>
          subst hc
          cases h with
          | reap hs _ _ => simp [SK.stmt, Stmt.src] at hs
          | scopeIn h1 =>
            cases h1 with
            | reap hs _ _ => simp [Stmt.src] at hs
            | scopeIn h2 =>
              exact step_dtor (wrap := fun r => .scope q (.scope k r)) rfl h2 ht.scope.scope hck
                (fun _ => rfl) (fun _ _ hd => .scope _ (.scope _ hd)) rfl
        | nil =>
          subst hc
          have hcn : ChanNewInv 2 S q k p M m := hcn_c
          cases h with
          | reap hs _ _ => simp [SK.stmt, Stmt.src] at hs
          | scopeIn h1 =>
            cases h1 with
            | reap hs _ _ => simp [Stmt.src] at hs
            | scopeIn h2 =>
              cases h2 with
              | reap _ hk0 _ =>
                exact step_reap (wrap := fun r => .scope q (.scope k r)) rfl
                  hcn hk0 rfl (fun _ => rfl) rfl
              | letv hp_none hev =>
                simp only [ChanNewInv] at hcn
                obtain ⟨hqM, hkM, hother, ⟨vq, hqm⟩, hkm⟩ := hcn
                cases hev with
                | pair htk1 htk2 =>
                  cases htk1 with
                  | bor hs _ => rw [hqm] at hs; cases hs
                  | own hs1 =>
                    rw [hqm] at hs1; cases hs1
                    cases htk2 with
                    | own hs2 => simp [Mem.set, upd_ne _ _ hqk.symm, hkm] at hs2
                    | bor hs2 _ =>
                      simp [Mem.set, upd_ne _ _ hqk.symm, hkm] at hs2; cases hs2
                      have hpM : M.st p = none := by
                        rcases hother p hpS hqp.symm hkp.symm with h0 | ⟨_, _, _, h2, _⟩
                        · rw [hp_none] at h0; exact h0.symm
                        · rw [hp_none] at h2; cases h2
                      refine .inr ⟨.chanNewMid 3 q k p x el M [] body, hl, rfl, ⟨(fun _ h => by cases h), hwf.2⟩, .inr ⟨_, _, rfl⟩,
                        ⟨hqk, hqp, hqx, hkp, hkx, hpx, hqhl, hkhl, hphl, hxhl, hoq, hok, hop, hox, hclb⟩,
                        hS, .inl rfl, fun _ hv => hv, [], st, ownMap,
                        fun _ p2 h2 => by cases h2 with | chanNewMid hq => exact .chanNewMid hq,
                        rfl, ?_, ?_⟩
                      · simp only [RelK, SK.call?, SK.dt?, SK.cn?, ChanNewInv]
                        exact ⟨hrM, hjM, hoM, hqM, hkM, hpM,
                          fun z hz hzq hzk hzp => by
                            simp [Mem.set, upd_ne _ _ hzp, upd_ne _ _ hzq]; exact hother z hz hzq hzk,
                          by simp [Mem.set, upd_ne _ _ hqp],
                          by simp [Mem.set, upd_ne _ _ hkp, upd_ne _ _ hqk.symm, hkm],
                          ⟨_, by dsimp [Mem.set, A2.upd]; rw [ite_eq_left rfl]⟩⟩
                      · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?]
                        exact ⟨hchM, hbtM'⟩
      | succ _ => exact stage3 (fun _ => rfl) (fun _ h => h)

/-- Step of `chan_send a y` (heapless `y`, unowned int result `x`): `put x`. -/
theorem letChanSend_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x a y : Var} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letChanSend x a y body).stmt (.ok m' s'))
    (hwf : (SK.letChanSend x a y body).WF)
    (hcl : (SK.letChanSend x a y body).CallsHl P S R own hl)
    (hS : ∀ z ∈ (SK.letChanSend x a y body).ovars P, z ∈ S)
    (hlt : ∀ z ∈ S, z < m.nv)
    (hr : RelK P own S R (SK.letChanSend x a y body) m st ownMap)
    (hch : ChanHl hl m) (_hhlS : ∀ z ∈ hl, z ∈ S) :
    Lost P S m (SK.letChanSend x a y body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ (∀ m0, Took P m (SK.letChanSend x a y body) m0 s2) ∧ s2.CallsHl P S R own hl ∧
      (∀ z ∈ s2.ovars P, z ∈ S) ∧ (∀ v ∈ s2.hlVars, v ∈ (SK.letChanSend x a y body).hlVars) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letChanSend x a y body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧ RelChanHl hl s2 m' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
  have hSc : ∀ z ∈ (SK.scope x body).ovars P, z ∈ S := fun z hz =>
    (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (fun h => hS z (List.mem_cons_of_mem _
      (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ h))))
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  obtain ⟨hox, hoy, hxhl, hclb⟩ := hcl
  cases h with
  | reap hs hk _ =>
    refine .inr ⟨.dtor m (.scopeD m.nv _ .skip) (.letChanSend x a y body), rfl, ⟨rfl, rfl, hwf⟩, fun _ => .reap (by assumption),
      ⟨hox, hoy, hxhl, hclb⟩, hS, fun _ hv => hv, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | dtor hq => exact hq, rfl, ?_, ?_⟩
    · simp only [RelK, SK.call?, SK.dt?]
      exact ⟨hr, hj, fun y hy => ⟨covA_reap (any := false) (.inl rfl) (hlt y hy), nmx_reap (hlt y hy),
        Nat.lt_succ_of_lt (hlt y hy)⟩, .scopeD _ _ _, ho⟩
    · simp only [RelChanHl, SK.call?, SK.dt?]
      exact ⟨hch, fun _ => BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl⟩
  | letv hnone hev =>
    have hbt : BlkTyLe m _ := EvalR.blkTyLe hev
    have step_common : ∀ {m1 m2 : Mem} {n : Nat} {v0 : Val},
        TakeVal m y v0 m1 → BlkTyLe m m2 → m2.alloc = m1.alloc → m1.nid ≤ m2.nid →
        m2.st = m1.st →
        Lost P S m (SK.letChanSend x a y body).stmt (.scope x body.stmt) ∨ ∃ s2 : SK, s2.stmt = .scope x body.stmt ∧
          s2.WF ∧ (∀ m0, Took P m (SK.letChanSend x a y body) m0 s2) ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
          (∀ v ∈ s2.hlVars, v ∈ (SK.letChanSend x a y body).hlVars) ∧
          ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
            LowK P own rv (SK.letChanSend x a y body) o (ops ++ p2)) ∧
            runJOps ops st = some st' ∧ RelK P own S R s2 (m2.set x ⟨false, some (.int n)⟩) st' ownMap' ∧
            RelChanHl hl s2 (m2.set x ⟨false, some (.int n)⟩) := by
      intro m1 m2 n v0 htk hbl ha2 hn2 hs2
      obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho hy hoy htk
      have hnone1 : m1.st x = none := by
        cases htk with
        | bor _ _ => exact hnone
        | own hsl =>
          have hxy : x ≠ y := fun e => by subst e; rw [hnone] at hsl; cases hsl
          simp [Mem.set, upd_ne _ _ hxy, hnone]
      have hr2 : FrameRelR S R m2 st ownMap :=
        ⟨hr1.disj, hr1.regFlg, hr1.regMade, hr1.lentMade, hr1.jrIn, hr1.jrNodup,
         frameRel_blk_nid hr1.rel ha2 hn2 hs2⟩
      have hj2 : JReg own S m2 st := fun z hz => by simpa [Owns, hs2] using hj1 z hz
      have ho2 : OwnAgree own S m2 := fun z hz sl hsl => ho1 z hz sl (hs2 ▸ hsl)
      obtain ⟨fr', live', hst, hrel'⟩ := tie_letv_unowned hr2.rel hx (hs2 ▸ hnone1) (.int n)
      obtain ⟨st', hrun, hr'⟩ := lift1 hr2 (o := .put x) (by simp [D.Op.slots, hx]) hst hrel'
      have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
      refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, fun _ => .of_noMid hwf, hclb, hSc, fun _ hv => hv,
        [.put x], st', ownMap, fun _ p2 h2 => .letChanSend h2, hrun, ?_, ?_⟩
      · rw [RelK.of_noMid (s := .scope x body) hwf]
        refine ⟨hr', hj2.x.bind (JReg.fresh hr2 hj2 (hs2 ▸ hnone1))
          (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx]) (.inr ⟨hjr, hox⟩) (fun z hz => ?_),
          ho2.set ⟨fun ht => (by rw [hox] at ht; cases ht), fun _ hf _ _ => by cases hf⟩⟩
        rw [run1_put_flg hrun]
        by_cases hzx : z = x
        · subst hzx; simp [hox]
        · simp only [hzx, ite_false]; rw [(hj2 z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]
      · rw [RelChanHl.of_noMid (s := .scope x body) hwf]
        exact hch.mono_ty hbl (fun z hz => by
          have hzx : z ≠ x := fun e => hxhl (by subst e; exact hz)
          simp only [Mem.set, A2.upd, hzx, ite_false, hs2]
          cases htk with
          | bor _ _ => exact .inl rfl
          | own _ =>
            by_cases hzy : z = y
            · subst hzy; exact .inr (.inr ⟨true, by simp [Mem.set]⟩)
            · exact .inl (by simp [Mem.set, upd_ne _ _ hzy]))
    cases hev with
    | chanSend _ htk hk _ _ _ _ =>
      exact step_common (n := 1) htk hbt rfl (Nat.le_refl _) rfl
    | chanSendClosed _ htk _ _ hfr _ =>
      exact step_common (n := 0) htk hbt rfl (Nat.le_succ _) rfl

/-- Step of `chan_recv` / `chan_try_recv`: `[.new x, .jpush x x]` when
    `own x = true`, `[.put x]` when `own x = false` (channel `a ∈ hl`). -/
theorem letChanRecv_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {w : Bool} {a : Var} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letChanRecv x w a body).stmt (.ok m' s'))
    (hwf : (SK.letChanRecv x w a body).WF)
    (hcl : (SK.letChanRecv x w a body).CallsHl P S R own hl)
    (hS : ∀ z ∈ (SK.letChanRecv x w a body).ovars P, z ∈ S)
    (hlt : ∀ z ∈ S, z < m.nv) (ht : TypedAt P m (SK.letChanRecv x w a body).stmt)
    (hr : RelK P own S R (SK.letChanRecv x w a body) m st ownMap)
    (hch : ChanHl hl m) (_hhlS : ∀ z ∈ hl, z ∈ S) :
    Lost P S m (SK.letChanRecv x w a body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ (∀ m0, Took P m (SK.letChanRecv x w a body) m0 s2) ∧ s2.CallsHl P S R own hl ∧
      (∀ z ∈ s2.ovars P, z ∈ S) ∧ (∀ v ∈ s2.hlVars, v ∈ (SK.letChanRecv x w a body).hlVars) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letChanRecv x w a body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧ RelChanHl hl s2 m' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hSc : ∀ z ∈ (SK.scope x body).ovars P, z ∈ S := fun z hz =>
    (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (fun h => hS z (List.mem_cons_of_mem _
      (List.mem_cons_of_mem _ h)))
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  obtain ⟨hox_or, hxhl, hclb⟩ := hcl
  cases h with
  | reap hs hk _ =>
    refine .inr ⟨.dtor m (.scopeD m.nv _ .skip) (.letChanRecv x w a body), rfl, ⟨rfl, rfl, hwf⟩, fun _ => .reap (by assumption),
      ⟨hox_or, hxhl, hclb⟩, hS, fun _ hv => hv, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | dtor hq => exact hq, rfl, ?_, ?_⟩
    · simp only [RelK, SK.call?, SK.dt?]
      exact ⟨hr, hj, fun y hy => ⟨covA_reap (any := false) (.inl rfl) (hlt y hy), nmx_reap (hlt y hy),
        Nat.lt_succ_of_lt (hlt y hy)⟩, .scopeD _ _ _, ho⟩
    · simp only [RelChanHl, SK.call?, SK.dt?]
      exact ⟨hch, fun _ => BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl⟩
  | letv hnone hev =>
    have hbt : BlkTyLe m _ := EvalR.blkTyLe hev
    obtain ⟨_, Γ, _, _, _, hi⟩ := ht
    cases hox : own x with
    | false =>
      have ha_hl : a ∈ hl := hox_or.elim (fun h1 => by rw [hox] at h1; cases h1) id
      have step_hl : ∀ {m2 : Mem} {v : Val},
          BlkTyLe m m2 → m2.alloc = m.alloc → m.nid ≤ m2.nid → m2.st = m.st →
          v.ids = [] →
          Lost P S m (SK.letChanRecv x w a body).stmt (.scope x body.stmt) ∨ ∃ s2 : SK, s2.stmt = .scope x body.stmt ∧
            s2.WF ∧ (∀ m0, Took P m (SK.letChanRecv x w a body) m0 s2) ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
            (∀ v ∈ s2.hlVars, v ∈ (SK.letChanRecv x w a body).hlVars) ∧
            ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
              LowK P own rv (SK.letChanRecv x w a body) o (ops ++ p2)) ∧
              runJOps ops st = some st' ∧ RelK P own S R s2 (m2.set x ⟨true, some v⟩) st' ownMap' ∧
              RelChanHl hl s2 (m2.set x ⟨true, some v⟩) := by
        intro m2 v hbl ha2 hn2 hs2 hids
        have hr2 : FrameRelR S R m2 st ownMap :=
          ⟨hr.disj, hr.regFlg, hr.regMade, hr.lentMade, hr.jrIn, hr.jrNodup,
           frameRel_blk_nid hr.rel ha2 hn2 hs2⟩
        have hj2 : JReg own S m2 st := fun z hz => by simpa [Owns, hs2] using hj z hz
        have ho2 : OwnAgree own S m2 := fun z hz sl hsl => ho z hz sl (hs2 ▸ hsl)
        obtain ⟨fr', live', hst, hrel'⟩ := tie_letv_heapless hr2.rel hx (hs2 ▸ hnone) hids
        obtain ⟨st', hrun, hr'⟩ := lift1 hr2 (o := .put x) (by simp [D.Op.slots, hx]) hst hrel'
        have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
        refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, fun _ => .of_noMid hwf, hclb, hSc, fun _ hv => hv,
          [.put x], st', ownMap, fun _ p2 h2 => by simpa [hox] using LowK.letChanRecv (w := w) (a := a) h2,
          hrun, ?_, ?_⟩
        · rw [RelK.of_noMid (s := .scope x body) hwf]
          refine ⟨hr', hj2.x.bind (JReg.fresh hr2 hj2 (hs2 ▸ hnone))
            (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx]) (.inr ⟨hjr, hox⟩) (fun z hz => ?_),
            ho2.set ⟨fun _ => rfl, fun _ _ w' hw' => by cases hw'; exact hids⟩⟩
          rw [run1_put_flg hrun]
          by_cases hzx : z = x
          · subst hzx; simp [hox]
          · simp only [hzx, ite_false]; rw [(hj2 z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]
        · rw [RelChanHl.of_noMid (s := .scope x body) hwf]
          exact hch.mono_ty hbl (fun z hz => by
            have hzx : z ≠ x := fun e => hxhl (by subst e; exact hz)
            exact .inl (by simp [Mem.set, A2.upd, hzx, hs2]))
      cases hev with
      | chanRecv ha hk _ _ _ _ =>
        obtain ⟨-, -, el, hel, hty⟩ := (hch a ha_hl).2 _ _ ha
        have ht0 := hty _ hk
        have hwf_pay := (hi.blocks _ _ hk).2.2.1 _ rfl |>.1.undtor
        rw [ht0] at hwf_pay
        cases hwf_pay with
        | pair hwf_q _ =>
          cases hwf_q with
          | node hwf_es =>
            exact step_hl hbt rfl (Nat.le_refl _) rfl
              ((hwf_es _ List.mem_cons_self).ids_nil_of_isHeapless hel)
      | chanRecvNone _ _ _ _ =>
        exact step_hl hbt rfl (Nat.le_refl _) rfl rfl
    | true =>
      have step_own : ∀ {m2 : Mem} {v : Val},
          BlkTyLe m m2 → m2.alloc = m.alloc → m.nid ≤ m2.nid → m2.st = m.st →
          (∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid) →
          (∀ b ∈ st.live, ∀ i ∈ ownMap b, i ∉ v.ids) →
          Lost P S m (SK.letChanRecv x w a body).stmt (.scope x body.stmt) ∨ ∃ s2 : SK, s2.stmt = .scope x body.stmt ∧
            s2.WF ∧ (∀ m0, Took P m (SK.letChanRecv x w a body) m0 s2) ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
            (∀ v ∈ s2.hlVars, v ∈ (SK.letChanRecv x w a body).hlVars) ∧
            ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
              LowK P own rv (SK.letChanRecv x w a body) o (ops ++ p2)) ∧
              runJOps ops st = some st' ∧ RelK P own S R s2 (m2.set x ⟨true, some v⟩) st' ownMap' ∧
              RelChanHl hl s2 (m2.set x ⟨true, some v⟩) := by
        intro m2 v hbl ha2 hn2 hs2 hal hdisj
        have hr2 : FrameRelR S R m2 st ownMap :=
          ⟨hr.disj, hr.regFlg, hr.regMade, hr.lentMade, hr.jrIn, hr.jrNodup,
           frameRel_blk_nid hr.rel ha2 hn2 hs2⟩
        have hj2 : JReg own S m2 st := fun z hz => by simpa [Owns, hs2] using hj z hz
        have ho2 : OwnAgree own S m2 := fun z hz sl hsl => ho z hz sl (hs2 ▸ hsl)
        obtain ⟨fr', live', hst, hrel'⟩ := tie_letv_own_disj hr2.rel hx (hs2 ▸ hnone)
          (fun i hi => ⟨ha2 ▸ (hal i hi).1, Nat.lt_of_lt_of_le (hal i hi).2 hn2⟩) hdisj
        obtain ⟨st1, hrun1, hr1⟩ := lift1 hr2 (o := .new x) (by simp [D.Op.slots, hx]) hst hrel'
        have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
        have hfrx := JReg.fresh hr2 hj2 (hs2 ▸ hnone)
        obtain ⟨st2, hrun2, -, hjr2, hr'⟩ := tie_jpush hr1 hx (by rw [hjr1]; exact hfrx)
        refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, fun _ => .of_noMid hwf, hclb, hSc, fun _ hv => hv,
          [.new x, .jpush x x], st2, (fun b => if b = (scrub R st.fr).next then v.ids else ownMap b),
          fun _ p2 h2 => by simpa [hox] using LowK.letChanRecv (w := w) (a := a) h2,
          by show runJOps ([D.Op.toJOp (.new x)] ++ [.jpush x x]) st = some st2
             rw [runJOps_append, hrun1]; exact hrun2, ?_, ?_⟩
        · rw [RelK.of_noMid (s := .scope x body) hwf]
          refine ⟨hr', hj2.x.bind hfrx (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx])
            (.inl ⟨by rw [hjr2, hjr1], by simp [Mem.set], hox⟩) (fun z hz => ?_),
            ho2.set ⟨fun _ => rfl, fun hof => by rw [hox] at hof; cases hof⟩⟩
          rw [run_jpush_flg hrun2, run1_new_flg hrun1]
          by_cases hzx : z = x
          · subst hzx; simp [hox, Owns, Mem.set]
          · simp only [hzx, ite_false]; rw [(hj2 z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]
        · rw [RelChanHl.of_noMid (s := .scope x body) hwf]
          exact hch.mono_ty hbl (fun z hz => by
            have hzx : z ≠ x := fun e => hxhl (by subst e; exact hz)
            exact .inl (by simp [Mem.set, upd_ne _ _ hzx, hs2]))
      cases hev with
      | chanRecv _ hk _ _ _ _ =>
        have hbo := hi.heap.blk _ _ hk
        refine step_own hbt rfl (Nat.le_refl _) rfl ?_ ?_
        · intro i hi_v
          have hi_pay := hbo.2.2 i (by simp [Blk.tree, Val.ids, idsL]; exact .inr (.inr (.inl hi_v)))
          exact ⟨hi_pay.1, hi_pay.2.1⟩
        · intro b hb i hi_b hi_v
          obtain ⟨z, _, T, hz, _, _, hm⟩ := hr.rel.held b hb
          rw [hm] at hi_b
          exact (hbo.2.2 i (by simp [Blk.tree, Val.ids, idsL]; exact .inr (.inr (.inl hi_v)))).2.2.1 z T hz hi_b
      | chanRecvNone _ _ _ _ =>
        exact step_own hbt rfl (Nat.le_refl _) rfl
          (fun _ hi => by simp [Val.ids] at hi) (fun _ _ _ _ hi => by simp [Val.ids] at hi)

/-- Step of `chan_close a` (unowned int result `x`): `put x`. -/
theorem letChanClose_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x a : Var} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letChanClose x a body).stmt (.ok m' s'))
    (hwf : (SK.letChanClose x a body).WF)
    (hcl : (SK.letChanClose x a body).CallsHl P S R own hl)
    (hS : ∀ z ∈ (SK.letChanClose x a body).ovars P, z ∈ S)
    (hlt : ∀ z ∈ S, z < m.nv)
    (hr : RelK P own S R (SK.letChanClose x a body) m st ownMap)
    (hch : ChanHl hl m) (_hhlS : ∀ z ∈ hl, z ∈ S) :
    Lost P S m (SK.letChanClose x a body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ (∀ m0, Took P m (SK.letChanClose x a body) m0 s2) ∧ s2.CallsHl P S R own hl ∧
      (∀ z ∈ s2.ovars P, z ∈ S) ∧ (∀ v ∈ s2.hlVars, v ∈ (SK.letChanClose x a body).hlVars) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letChanClose x a body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧ RelChanHl hl s2 m' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hSc : ∀ z ∈ (SK.scope x body).ovars P, z ∈ S := fun z hz =>
    (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (fun h => hS z (List.mem_cons_of_mem _
      (List.mem_cons_of_mem _ h)))
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  obtain ⟨hox, hxhl, hclb⟩ := hcl
  cases h with
  | reap hs hk _ =>
    refine .inr ⟨.dtor m (.scopeD m.nv _ .skip) (.letChanClose x a body), rfl, ⟨rfl, rfl, hwf⟩, fun _ => .reap (by assumption),
      ⟨hox, hxhl, hclb⟩, hS, fun _ hv => hv, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | dtor hq => exact hq, rfl, ?_, ?_⟩
    · simp only [RelK, SK.call?, SK.dt?]
      exact ⟨hr, hj, fun y hy => ⟨covA_reap (any := false) (.inl rfl) (hlt y hy), nmx_reap (hlt y hy),
        Nat.lt_succ_of_lt (hlt y hy)⟩, .scopeD _ _ _, ho⟩
    · simp only [RelChanHl, SK.call?, SK.dt?]
      exact ⟨hch, fun _ => BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl⟩
  | letv hnone hev =>
    have hbt : BlkTyLe m _ := EvalR.blkTyLe hev
    have step_close : ∀ {m2 : Mem}, BlkTyLe m m2 → m2.alloc = m.alloc → m.nid ≤ m2.nid → m2.st = m.st →
        Lost P S m (SK.letChanClose x a body).stmt (.scope x body.stmt) ∨ ∃ s2 : SK, s2.stmt = .scope x body.stmt ∧
          s2.WF ∧ (∀ m0, Took P m (SK.letChanClose x a body) m0 s2) ∧ s2.CallsHl P S R own hl ∧ (∀ z ∈ s2.ovars P, z ∈ S) ∧
          (∀ v ∈ s2.hlVars, v ∈ (SK.letChanClose x a body).hlVars) ∧
          ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
            LowK P own rv (SK.letChanClose x a body) o (ops ++ p2)) ∧
            runJOps ops st = some st' ∧ RelK P own S R s2 (m2.set x ⟨false, some (.int 0)⟩) st' ownMap' ∧
            RelChanHl hl s2 (m2.set x ⟨false, some (.int 0)⟩) := by
      intro m2 hbl ha2 hn2 hs2
      have hr2 : FrameRelR S R m2 st ownMap :=
        ⟨hr.disj, hr.regFlg, hr.regMade, hr.lentMade, hr.jrIn, hr.jrNodup,
         frameRel_blk_nid hr.rel ha2 hn2 hs2⟩
      have hj2 : JReg own S m2 st := fun z hz => by simpa [Owns, hs2] using hj z hz
      have ho2 : OwnAgree own S m2 := fun z hz sl hsl => ho z hz sl (hs2 ▸ hsl)
      obtain ⟨fr', live', hst, hrel'⟩ := tie_letv_unowned hr2.rel hx (hs2 ▸ hnone) (.int 0)
      obtain ⟨st', hrun, hr'⟩ := lift1 hr2 (o := .put x) (by simp [D.Op.slots, hx]) hst hrel'
      have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
      refine .inr ⟨.scope x body, rfl, SK.WF.of_noMid (s := body) hwf, fun _ => .of_noMid hwf, hclb, hSc, fun _ hv => hv,
        [.put x], st', ownMap, fun _ p2 h2 => .letChanClose h2, hrun, ?_, ?_⟩
      · rw [RelK.of_noMid (s := .scope x body) hwf]
        refine ⟨hr', hj2.x.bind (JReg.fresh hr2 hj2 (hs2 ▸ hnone))
          (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx]) (.inr ⟨hjr, hox⟩) (fun z hz => ?_),
          ho2.set ⟨fun ht => (by rw [hox] at ht; cases ht), fun _ hf _ _ => by cases hf⟩⟩
        rw [run1_put_flg hrun]
        by_cases hzx : z = x
        · subst hzx; simp [hox]
        · simp only [hzx, ite_false]; rw [(hj2 z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]
      · rw [RelChanHl.of_noMid (s := .scope x body) hwf]
        exact hch.mono_ty hbl (fun z hz => by
          have hzx : z ≠ x := fun e => hxhl (by subst e; exact hz)
          exact .inl (by simp [Mem.set, A2.upd, hzx, hs2]))
    cases hev with
    | chanClose _ _ _ => exact step_close hbt rfl (Nat.le_refl _) rfl

/-! ## Destructor literals (AGORA-1245) -/

theorem DtorC.inCall {x : Var} : ∀ c : DtorC x, InCall c.stmt
  | .scope _ => .scope _ _
  | .scopeD _ _ => .scopeD _ _ _

theorem DtorC.step {P : Prog} {S : List Var} {x : Var} :
    ∀ {c : DtorC x} {m m' : Mem} {s' : Stmt}, Step P m c.stmt (.ok m' s') →
      (∃ c' : DtorC x, s' = c'.stmt) ∨ (s' = .skip ∧ m'.st x = none) ∨ Lost P S m c.stmt s'
  | .scope _, _, _, _, h => by
    cases h with
    | scopeIn _ => exact .inl ⟨.scope _, rfl⟩
    | scopeSkip _ _ => exact .inr (.inl ⟨rfl, by simp [Mem.remove, A2.upd]⟩)
    | reap hs _ _ => cases hs
  | .scopeD _ _, _, _, _, h => by
    cases h with
    | scopeDIn _ => exact .inl ⟨.scopeD _ _, rfl⟩
    | scopeDEnd _ _ => exact .inl ⟨.scope _, rfl⟩
    | scopeDMoved _ => exact .inr (.inl ⟨rfl, by simp [Mem.remove, A2.upd]⟩)
    | scopeDDrain _ => exact .inl ⟨.scopeD _ _, rfl⟩
    | scopeDEmpty _ => exact .inl ⟨.scope _, rfl⟩
    | scopeDP hp _ _ => exact .inr (.inr (.own hp))
    | scopeDPDrain hp _ => exact .inr (.inr (.own hp))
    | reap hs _ _ => cases hs

theorem letdMake_args_bor_ids_nil {P : Prog} {m : Mem} {x : Var} {f : Nat} {mk : Make} {s : Stmt}
    (ht : TypedAt P m (.letd x f mk.rhs s)) :
    ∀ a ∈ mk.args, ∀ v, m.st a = some ⟨false, some v⟩ → v.ids = [] := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  generalize hs : Stmt.letd x f mk.rhs s = s0 at ht
  induction ht with
  | letd _ _ _ hrt _ _ _ _ _ _ _ _ _ => cases hs; exact make_args_live hi hrt
  | @letdk _ Γ _ F _ y z _ _ Ey Ez _ _ _ sw _ _ _ hy hys hz hzl _ _ _ _ _ _ _ _ _ =>
    obtain ⟨Ey', hEy', hly, -⟩ := hys y List.mem_cons_self
    cases mk <;> cases sw <;> simp [Make.rhs, Rhs.kpair] at hs
    all_goals
      obtain ⟨_, _, ⟨rfl, rfl⟩, _⟩ := hs
      intro a ha v hv
      simp only [Make.args, List.mem_cons, List.not_mem_nil, or_false] at ha
      rcases ha with rfl | rfl
      · first | exact bor_ids_nil hi hEy' hly hv | exact bor_ids_nil hi hz hzl hv
      · first | exact bor_ids_nil hi hEy' hly hv | exact bor_ids_nil hi hz hzl hv
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases mk <;> simp [Make.rhs] at hs

theorem letd_var_own {P : Prog} {m m1 : Mem} {x : Var} {f : Nat} {y : Var} {s : Stmt}
    {v : Val} {o : Bool} (ht : TypedAt P m (.letd x f (.var y) s))
    (hev : EvalR m (.var y) (.ok v o m1)) : o = true := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  generalize hs : Stmt.letd x f (.var y) s = s0 at ht
  induction ht with
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | @letd _ Γ' _ _ _ _ _ _ _ _ _ _ _ _ _ _ hrt hown _ _ _ _ _ _ _ =>
    cases hs
    have hflag : ∀ b, m.st y = some ⟨b, some v⟩ → o = b := fun b hb => by
      cases hev with
      | moveOwn h => rw [hb] at h; cases h; rfl
      | copy h => rw [hb] at h; cases h; rfl
    have hrv : ∃ b, m.st y = some ⟨b, some v⟩ := by
      cases hev with
      | moveOwn h => exact ⟨_, h⟩
      | copy h => exact ⟨_, h⟩
    obtain ⟨b, hb⟩ := hrv
    rw [hflag b hb]
    have hchk : ∀ Er, Γ' y = some Er → Er.mode.ownSlot = true → b = true := fun Er hEr hm => by
      obtain ⟨sl, h1, -, h2⟩ := hi.slotS y Er hEr (hi.noDyn y Er hEr)
      rw [hb] at h1; cases h1; exact h2.1.trans hm
    cases hrt with
    | moveOwn hEr _ hcan => exact hchk _ hEr (by rw [hcan.ownSlot])
    | copyRoot hEr _ _ => exact hchk _ hEr (by simp at hown)
    | copyBor hEr _ _ => exact hchk _ hEr (by simp at hown; rw [hown]; rfl)
    | moveUp hEr _ hm => exact hchk _ hEr (by rw [hm]; rfl)
    | copyUp hEr _ _ => exact hchk _ hEr (by simp at hown; rw [hown]; rfl)
  | _ => simp [Rhs.kpair] at hs

theorem tie_drop_remove {S : List Var} {M : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (hr : FrameRel S M fr live ownMap) {x : Var} (hx : x ∈ S) :
    ∃ fr' live', runOpsC [.drop x, .off x] fr live = some (fr', live') ∧
      FrameRel S (M.remove x) fr' live' ownMap := by
  cases hf : fr.flg x with
  | false =>
    refine ⟨⟨fr.val, fun z => if z = x then false else fr.flg z, fr.next⟩, live,
      by simp [runOpsC, stepC, hf]; funext z; simp [D.upd],
      ⟨hr.nodup, hr.liveMade, hr.valMade, fun z hz => by
        have hzx : z ≠ x := fun e => hz (e ▸ hx)
        simpa [hzx] using hr.outside z hz,
       hr.addrLive, hr.addrDisj, fun z hz => ?_, fun b hb => ?_, fun a b0 bl ha hb hbl => ?_⟩⟩
    · by_cases hzx : z = x
      · subst hzx; simp [Mem.remove, A2.upd]
      · simpa [Mem.remove, upd_ne _ _ hzx, hzx] using hr.ownIff z hz
    · obtain ⟨y, hyS, v, hy, hyv, hyf, hyo⟩ := hr.held b hb
      have hyx : y ≠ x := fun e => by subst e; rw [hf] at hyf; cases hyf
      exact ⟨y, hyS, v, by simpa [Mem.remove, upd_ne _ _ hyx] using hy, hyv, by simpa [hyx] using hyf, hyo⟩
    · intro hva hfa hvb hfb
      have hax : a ≠ x := fun e => by subst e; simp at hfa
      have hbx : b0 ≠ x := fun e => by subst e; simp at hfb
      exact hr.uniqOwner a b0 bl ha hb hbl hva (by simpa [hax] using hfa) hvb (by simpa [hbx] using hfb)
  | true =>
    have hown := hr.ownIff x hx
    cases hst : M.st x with
    | none => rw [hst] at hown; rw [hf] at hown; cases hown
    | some sl =>
      rcases sl with ⟨ow, vo⟩
      cases ow with
      | false => rw [hst] at hown; rw [hf] at hown; cases hown
      | true =>
        cases vo with
        | none => rw [hst] at hown; rw [hf] at hown; cases hown
        | some v =>
          rw [hst] at hown
          rcases hown with ⟨_, hfl⟩ | ⟨b, hb, hval, _, _⟩
          · rw [hf] at hfl; cases hfl
          refine ⟨⟨fr.val, fun z => if z = x then false else fr.flg z, fr.next⟩, live.erase b,
            by simp [runOpsC, stepC, hf, hval, hb]; funext z; simp [D.upd],
            ⟨hr.nodup.erase b, fun b' hb' => hr.liveMade b' (List.mem_of_mem_erase hb'),
             hr.valMade, fun z hz => by
              have hzx : z ≠ x := fun e => hz (e ▸ hx)
              simpa [hzx] using hr.outside z hz,
             fun b' hb' => hr.addrLive b' (List.mem_of_mem_erase hb'),
             fun b1 hb1 b2 hb2 => hr.addrDisj b1 (List.mem_of_mem_erase hb1) b2 (List.mem_of_mem_erase hb2),
             fun z hz => ?_, fun b' hb' => ?_, fun a b0 bl ha hb0 hbl => ?_⟩⟩
          · by_cases hzx : z = x
            · subst hzx; simp [Mem.remove, A2.upd]
            · simp only [Mem.remove, upd_ne _ _ hzx, hzx, ite_false]
              have hz0 := hr.ownIff z hz
              cases hzs : M.st z with
              | none => rw [hzs] at hz0; exact hz0
              | some slz =>
                rcases slz with ⟨owz, voz⟩
                cases owz with
                | false => rw [hzs] at hz0; exact hz0
                | true =>
                  cases voz with
                  | none => rw [hzs] at hz0; exact hz0
                  | some vz =>
                    rw [hzs] at hz0
                    rcases hz0 with h1 | ⟨bz, hbz, hzv, hzf, hzo⟩
                    · exact .inl h1
                    · have hne : bz ≠ b := fun e => hzx (hr.uniqOwner z x b hz hx hb (e ▸ hzv) hzf hval hf)
                      exact .inr ⟨bz, (List.mem_erase_of_ne hne).mpr hbz, hzv, hzf, hzo⟩
          · obtain ⟨y, hyS, vy, hy, hyv, hyf, hyo⟩ := hr.held b' (List.mem_of_mem_erase hb')
            have hyx : y ≠ x := fun e => by
              subst e; rw [hval] at hyv; cases hyv
              exact hr.nodup.not_mem_erase hb'
            exact ⟨y, hyS, vy, by simpa [Mem.remove, upd_ne _ _ hyx] using hy, hyv, by simpa [hyx] using hyf, hyo⟩
          · intro hva hfa hvb hfb
            have hax : a ≠ x := fun e => by subst e; simp at hfa
            have hbx : b0 ≠ x := fun e => by subst e; simp at hfb
            exact hr.uniqOwner a b0 bl ha hb0 (List.mem_of_mem_erase hbl) hva
              (by simpa [hax] using hfa) hvb (by simpa [hbx] using hfb)

theorem letdMake_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {f : Nat} {mk : Make} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letdMake x f mk body).stmt (.ok m' s'))
    (hwf : (SK.letdMake x f mk body).WF)
    (hcl : (SK.letdMake x f mk body).CallsHl P S R own hl)
    (hS : ∀ z ∈ (SK.letdMake x f mk body).ovars P, z ∈ S)
    (hlt : ∀ z ∈ S, z < m.nv) (ht : TypedAt P m (SK.letdMake x f mk body).stmt)
    (hr : RelK P own S R (SK.letdMake x f mk body) m st ownMap)
    (hch : ChanHl hl m) :
    Lost P S m (SK.letdMake x f mk body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ (∀ m0, Took P m (SK.letdMake x f mk body) m0 s2) ∧ s2.CallsHl P S R own hl ∧
      (∀ z ∈ s2.ovars P, z ∈ S) ∧ (∀ v ∈ s2.hlVars, v ∈ (SK.letdMake x f mk body).hlVars) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letdMake x f mk body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧ RelChanHl hl s2 m' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hSc : ∀ z ∈ (SK.scopeD x f body).ovars P, z ∈ S := fun z hz =>
    (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (fun h => hS z (List.mem_cons_of_mem _
      (List.mem_append_right _ h)))
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  obtain ⟨hxhl, hmk_own, hclb⟩ := hcl
  cases h with
  | reap hs hk _ =>
    refine .inr ⟨.dtor m (.scopeD m.nv _ .skip) (.letdMake x f mk body), rfl, ⟨rfl, rfl, hwf⟩, fun _ => .reap (by assumption),
      ⟨hxhl, hmk_own, hclb⟩, hS, fun _ hv => hv, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | dtor hq => exact hq, rfl, ?_, ?_⟩
    · simp only [RelK, SK.call?, SK.dt?]
      exact ⟨hr, hj, fun y hy => ⟨covA_reap (any := false) (.inl rfl) (hlt y hy), nmx_reap (hlt y hy),
        Nat.lt_succ_of_lt (hlt y hy)⟩, .scopeD _ _ _, ho⟩
    · simp only [RelChanHl, SK.call?, SK.dt?]
      exact ⟨hch, fun _ => BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl⟩
  | letd hnone hev =>
    rename_i m2 v o
    have hbor := letdMake_args_bor_ids_nil ht
    have hbl : BlkTyLe m m2 := EvalR.blkTyLe hev
    have hstep : o = true ∧ v.ids = [] ∧ FrameRelR S R m2 st ownMap ∧ JReg own S m2 st ∧
        OwnAgree own S m2 ∧ m2.st x = none ∧
        (∀ z ∈ hl, m2.st z = m.st z ∨ m2.st z = some ⟨true, none⟩) := by
      have take_st : ∀ {m0 m1 : Mem} {y : Var} {w : Val}, TakeVal m0 y w m1 →
          ∀ z, m1.st z = m0.st z ∨ m1.st z = some ⟨true, none⟩ := by
        intro m0 m1 y w ht0 z
        cases ht0 with
        | own _ =>
          by_cases hzy : z = y
          · subst hzy; exact .inr (by simp [Mem.set, A2.upd])
          · exact .inl (by simp [Mem.set, upd_ne _ _ hzy])
        | bor _ _ => exact .inl rfl
      cases mk with
      | pair y z =>
        cases hev with
        | pair ht1 ht2 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hz : z ∈ S := hS z (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hmk_own y (by simp [Make.args])
          have hoz : own z = false := hmk_own z (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, hb1⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          obtain ⟨hv2, hr2, hj2, ho2, hn2, _⟩ :=
            takeVal_heapless hr1 hj1 ho1 hz hoz
              (fun v' h' => hbor z (by simp [Make.args]) v' (hb1 z v' h')) ht2
          refine ⟨rfl, by simp [Val.ids, hv1, hv2], hr2, hj2, ho2, hn2 x (hn1 x hnone), fun u _ => ?_⟩
          rcases take_st ht2 u with h2 | h2
          · rw [h2]; exact take_st ht1 u
          · exact .inr h2
      | pack fs te ms y cs =>
        cases hev with
        | pack ht1 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hmk_own y (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, _⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          exact ⟨rfl, by simp [Val.ids, hv1], hr1, hj1, ho1, hn1 x hnone, fun u _ => take_st ht1 u⟩
      | inl y b =>
        cases hev with
        | inl ht1 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hmk_own y (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, _⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          exact ⟨rfl, by simp [Val.ids, hv1], hr1, hj1, ho1, hn1 x hnone, fun u _ => take_st ht1 u⟩
      | inr a0 y =>
        cases hev with
        | inr ht1 =>
          have hy : y ∈ S := hS y (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp [Make.args])))
          have hoy : own y = false := hmk_own y (by simp [Make.args])
          obtain ⟨hv1, hr1, hj1, ho1, hn1, _⟩ :=
            takeVal_heapless hr hj ho hy hoy (hbor y (by simp [Make.args])) ht1
          exact ⟨rfl, by simp [Val.ids, hv1], hr1, hj1, ho1, hn1 x hnone, fun u _ => take_st ht1 u⟩
    obtain ⟨rfl, hv_nil, hr2, hj2, ho2, hnone2, hhl_st⟩ := hstep
    have hch' : ChanHl hl (m2.set x ⟨true, some v⟩) :=
      hch.mono_ty hbl (fun z hz => by
        have hzx : z ≠ x := fun e => hxhl (by subst e; exact hz)
        rcases hhl_st z hz with h1 | h1
        · exact .inl (by simp [Mem.set, upd_ne _ _ hzx, h1])
        · exact .inr (.inr (by simp [Mem.set, upd_ne _ _ hzx, h1])))
    cases hox : own x with
    | false =>
      obtain ⟨fr', live', hst, hrel'⟩ := tie_letv_heapless hr2.rel hx hnone2 hv_nil
      obtain ⟨st', hrun, hr'⟩ := lift1 hr2 (o := .put x) (by simp [D.Op.slots, hx]) hst hrel'
      have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
      refine .inr ⟨.scopeD x f body, rfl, SK.WF.of_noMid (s := body) hwf, fun _ => .of_noMid hwf, hclb, hSc,
        fun _ hv => hv, [.put x], st', ownMap,
        fun _ p2 h2 => by simpa [hox] using LowK.letdMake (mk := mk) h2, hrun, ?_, ?_⟩
      · rw [RelK.of_noMid (s := .scopeD x f body) hwf]
        refine ⟨hr', hj2.x.bind (JReg.fresh hr2 hj2 hnone2)
          (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx]) (.inr ⟨hjr, hox⟩) (fun z hz => ?_),
          ho2.set ⟨fun _ => rfl, fun _ _ w' hw' => by cases hw'; exact hv_nil⟩⟩
        rw [run1_put_flg hrun]
        by_cases hzx : z = x
        · subst hzx; simp [hox]
        · simp only [hzx, ite_false]; rw [(hj2 z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]
      · rw [RelChanHl.of_noMid (s := .scopeD x f body) hwf]; exact hch'
    | true =>
      obtain ⟨fr', live', hst, hrel'⟩ := tie_letv_own_disj hr2.rel hx hnone2
        (fun i hi => by rw [hv_nil] at hi; cases hi) (fun _ _ i _ hi => by rw [hv_nil] at hi; cases hi)
      obtain ⟨st1, hrun1, hr1⟩ := lift1 hr2 (o := .new x) (by simp [D.Op.slots, hx]) hst hrel'
      have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
      have hfrx := JReg.fresh hr2 hj2 hnone2
      obtain ⟨st2, hrun2, -, hjr2, hr'⟩ := tie_jpush hr1 hx (by rw [hjr1]; exact hfrx)
      refine .inr ⟨.scopeD x f body, rfl, SK.WF.of_noMid (s := body) hwf, fun _ => .of_noMid hwf, hclb, hSc,
        fun _ hv => hv, [.new x, .jpush x x], st2,
        (fun b => if b = (scrub R st.fr).next then v.ids else ownMap b),
        fun _ p2 h2 => by simpa [hox] using LowK.letdMake (mk := mk) h2,
        by show runJOps ([D.Op.toJOp (.new x)] ++ [.jpush x x]) st = some st2
           rw [runJOps_append, hrun1]; exact hrun2, ?_, ?_⟩
      · rw [RelK.of_noMid (s := .scopeD x f body) hwf]
        refine ⟨hr', hj2.x.bind hfrx (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx])
          (.inl ⟨by rw [hjr2, hjr1], by simp [Mem.set], hox⟩) (fun z hz => ?_),
          ho2.set ⟨fun _ => rfl, fun hof => by rw [hox] at hof; cases hof⟩⟩
        rw [run_jpush_flg hrun2, run1_new_flg hrun1]
        by_cases hzx : z = x
        · subst hzx; simp [hox, Owns, Mem.set]
        · simp only [hzx, ite_false]; rw [(hj2 z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]
      · rw [RelChanHl.of_noMid (s := .scopeD x f body) hwf]; exact hch'

theorem letdVar_lowK {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var}
    {x : Var} {f : Nat} {y : Var} {body : SK}
    {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat}
    (h : Step P m (SK.letdVar x f y body).stmt (.ok m' s'))
    (hwf : (SK.letdVar x f y body).WF)
    (hcl : (SK.letdVar x f y body).CallsHl P S R own hl)
    (hS : ∀ z ∈ (SK.letdVar x f y body).ovars P, z ∈ S)
    (hlt : ∀ z ∈ S, z < m.nv) (ht : TypedAt P m (SK.letdVar x f y body).stmt)
    (hr : RelK P own S R (SK.letdVar x f y body) m st ownMap)
    (hch : ChanHl hl m) :
    Lost P S m (SK.letdVar x f y body).stmt s' ∨ ∃ s2 : SK, s2.stmt = s' ∧ s2.WF ∧ (∀ m0, Took P m (SK.letdVar x f y body) m0 s2) ∧ s2.CallsHl P S R own hl ∧
      (∀ z ∈ s2.ovars P, z ∈ S) ∧ (∀ v ∈ s2.hlVars, v ∈ (SK.letdVar x f y body).hlVars) ∧
      ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 →
        LowK P own rv (SK.letdVar x f y body) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧ RelChanHl hl s2 m' := by
  have hx : x ∈ S := hS x List.mem_cons_self
  have hy : y ∈ S := hS y (List.mem_cons_of_mem _ List.mem_cons_self)
  have hSc : ∀ z ∈ (SK.scopeD x f body).ovars P, z ∈ S := fun z hz =>
    (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (fun h => hS z (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ h)))
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
  obtain ⟨hown_ok, hxhl, hclb⟩ := hcl
  cases h with
  | reap hs hk _ =>
    refine .inr ⟨.dtor m (.scopeD m.nv _ .skip) (.letdVar x f y body), rfl, ⟨rfl, rfl, hwf⟩, fun _ => .reap (by assumption),
      ⟨hown_ok, hxhl, hclb⟩, hS, fun _ hv => hv, [], st, ownMap,
      fun _ p2 h2 => by cases h2 with | dtor hq => exact hq, rfl, ?_, ?_⟩
    · simp only [RelK, SK.call?, SK.dt?]
      exact ⟨hr, hj, fun z hz => ⟨covA_reap (any := false) (.inl rfl) (hlt z hz), nmx_reap (hlt z hz),
        Nat.lt_succ_of_lt (hlt z hz)⟩, .scopeD _ _ _, ho⟩
    · simp only [RelChanHl, SK.call?, SK.dt?]
      exact ⟨hch, fun _ => BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl⟩
  | letd hnone hev =>
    have ho_eq : _ = true := letd_var_own ht hev
    cases hev with
    | copy _ => cases ho_eq
    | moveOwn hmy =>
      rename_i v
      have hxy : x ≠ y := fun e => by subst e; rw [hnone] at hmy; cases hmy
      have hch' : ChanHl hl ((m.set y ⟨true, none⟩).set x ⟨true, some v⟩) :=
        hch.mono_ty (BlkTyLe.of_eq (Nat.le_refl _) rfl) (fun z hz => by
          have hzx : z ≠ x := fun e => hxhl (by subst e; exact hz)
          by_cases hzy : z = y
          · subst hzy; exact .inr (.inr (by simp [Mem.set, A2.upd, hzx]))
          · exact .inl (by simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]))
      cases hoy : own y with
      | false =>
        have hv_nil : _ = [] := (ho y hy _ hmy).2 hoy rfl _ rfl
        have hnone2 : (m.set y ⟨true, none⟩).st x = none := by simp [Mem.set, upd_ne _ _ hxy, hnone]
        obtain ⟨hr1, hj1, ho1⟩ := takeVal_relK hr hj ho hy hoy (TakeVal.own hmy)
        cases hox : own x with
        | true =>
          obtain ⟨fr', live', hst, hrel'⟩ := tie_letv_own_disj hr1.rel hx hnone2
            (fun i hi => by rw [hv_nil] at hi; cases hi) (fun _ _ i _ hi => by rw [hv_nil] at hi; cases hi)
          obtain ⟨st1, hrun1, hr2⟩ := lift1 hr1 (o := .new x) (by simp [D.Op.slots, hx]) hst hrel'
          have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
          have hfrx := JReg.fresh hr1 hj1 hnone2
          obtain ⟨st2, hrun2, -, hjr2, hr'⟩ := tie_jpush hr2 hx (by rw [hjr1]; exact hfrx)
          refine .inr ⟨.scopeD x f body, rfl, SK.WF.of_noMid (s := body) hwf, fun _ => .of_noMid hwf, hclb, hSc,
            fun _ hv => hv, [.new x, .jpush x x], st2,
            (fun b => if b = (scrub R st.fr).next then v.ids else ownMap b),
            fun _ p2 h2 => by simpa [dvarOps, hox, hoy] using LowK.letdVar (y := y) h2,
            by show runJOps ([D.Op.toJOp (.new x)] ++ [.jpush x x]) st = some st2
               rw [runJOps_append, hrun1]; exact hrun2, ?_, ?_⟩
          · rw [RelK.of_noMid (s := .scopeD x f body) hwf]
            refine ⟨hr', hj1.x.bind hfrx (fun z _ hzx => by simp [Mem.set, upd_ne _ _ hzx])
              (.inl ⟨by rw [hjr2, hjr1], by simp [Mem.set], hox⟩) (fun z hz => ?_),
              ho1.set ⟨fun _ => rfl, fun hof => by rw [hox] at hof; cases hof⟩⟩
            rw [run_jpush_flg hrun2, run1_new_flg hrun1]
            by_cases hzx : z = x
            · subst hzx; simp [hox, Owns, Mem.set]
            · simp only [hzx, ite_false]; rw [(hj1 z hz).2]; simp [Owns, Mem.set, upd_ne _ _ hzx]
          · rw [RelChanHl.of_noMid (s := .scopeD x f body) hwf]; exact hch'
        | false =>
          obtain ⟨fr', live', hst, -, hrel'⟩ := tie_letv_move hr.rel hx hy hxy hnone hmy
          obtain ⟨st', hrun, hr'⟩ := lift2 hr (o1 := .copy x y) (o2 := .off y)
            (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl
                · simp [D.Op.slots] at hz; rcases hz with rfl | rfl <;> assumption
                · simp [D.Op.slots] at hz; subst hz; exact hy) hst hrel'
          have hjr : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun
          refine .inr ⟨.scopeD x f body, rfl, SK.WF.of_noMid (s := body) hwf, fun _ => .of_noMid hwf, hclb, hSc,
            fun _ hv => hv, [.copy x y, .off y], st', ownMap,
            fun _ p2 h2 => by simpa [dvarOps, varOps, hox, hoy] using LowK.letdVar (y := y) h2, hrun, ?_, ?_⟩
          · rw [RelK.of_noMid (s := .scopeD x f body) hwf]
            refine ⟨hr', hj.x.bind (JReg.fresh hr hj hnone) (fun z _ hzx => ?_) (.inr ⟨hjr, hox⟩) (fun z hz => ?_),
              (ho.set ⟨fun _ => rfl, fun _ _ _ hw => by cases hw⟩).set
                ⟨fun _ => rfl, fun _ _ w' hw' => by cases hw'; exact hv_nil⟩⟩
            · by_cases hzy : z = y
              · subst hzy; simp [Mem.set, upd_ne _ _ hzx, hmy]
              · simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
            · rw [run2_copy_off_flg hxy hrun]
              by_cases hzy : z = y
              · subst hzy; simp [hxy.symm, Owns, Mem.set]
              · by_cases hzx : z = x
                · subst hzx; have hfy := (hj y hy).2; simp [Owns, hmy, hoy] at hfy; simp [hox, hfy]
                · simp only [hzy, hzx, ite_false]; rw [(hj z hz).2]
                  simp [Owns, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
          · rw [RelChanHl.of_noMid (s := .scopeD x f body) hwf]; exact hch'
      | true =>
        have hox : own x = true := hown_ok.elim (fun h1 => by rw [hoy] at h1; cases h1) id
        obtain ⟨fr', live', hst, -, hrel'⟩ := tie_letv_move hr.rel hx hy hxy hnone hmy
        obtain ⟨st1, hrun1, hr1⟩ := lift2 hr (o1 := .copy x y) (o2 := .off y)
          (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl
              · simp [D.Op.slots] at hz; rcases hz with rfl | rfl <;> assumption
              · simp [D.Op.slots] at hz; subst hz; exact hy) hst hrel'
        have hjr1 : st1.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun1
        have hfrx := JReg.fresh hr hj hnone
        obtain ⟨st2, hrun2, -, hjr2, hr'⟩ := tie_jpush hr1 hx (by rw [hjr1]; exact hfrx)
        refine .inr ⟨.scopeD x f body, rfl, SK.WF.of_noMid (s := body) hwf, fun _ => .of_noMid hwf, hclb, hSc,
          fun _ hv => hv, [.copy x y, .off y, .jpush x x], st2, ownMap,
          fun _ p2 h2 => by simpa [dvarOps, varOps, hox, hoy] using LowK.letdVar (y := y) h2,
          by show runJOps ([D.Op.toJOp (.copy x y), D.Op.toJOp (.off y)] ++ [.jpush x x]) st = some st2
             rw [runJOps_append, hrun1]; exact hrun2, ?_, ?_⟩
        · rw [RelK.of_noMid (s := .scopeD x f body) hwf]
          refine ⟨hr', hj.x.bind hfrx (fun z _ hzx => ?_)
            (.inl ⟨by rw [hjr2, hjr1], by simp [Mem.set], hox⟩) (fun z hz => ?_),
            (ho.set ⟨fun _ => rfl, fun _ _ _ hw => by cases hw⟩).set
              ⟨fun _ => rfl, fun hof => by rw [hox] at hof; cases hof⟩⟩
          · by_cases hzy : z = y
            · subst hzy; simp [Mem.set, upd_ne _ _ hzx, hmy]
            · simp [Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
          · rw [run_jpush_flg hrun2, run2_copy_off_flg hxy hrun1]
            by_cases hzy : z = y
            · subst hzy; simp [hxy.symm, Owns, Mem.set]
            · by_cases hzx : z = x
              · subst hzx; have hfy := (hj y hy).2; simp [Owns, hmy, hoy] at hfy; simp [hox, hfy, Owns, Mem.set]
              · simp only [hzy, hzx, ite_false]; rw [(hj z hz).2]
                simp [Owns, Mem.set, upd_ne _ _ hzx, upd_ne _ _ hzy]
        · rw [RelChanHl.of_noMid (s := .scopeD x f body) hwf]; exact hch'

theorem close_dtorEnd {S R : List Var} {own : Var → Bool} {x : Var} {M m' : Mem}
    {st : D.JState} {ownMap : Nat → List Nat}
    (hrM : FrameRelR S R M st ownMap) (hjM : JReg own S M st) (hoM : OwnAgree own S M)
    (hx : x ∈ S) (_hMx : M.st x ≠ none) (hmx : m'.st x = none)
    (hko : ∀ y ∈ S, y ≠ x → KO (M.st y) (m'.st y)) (hh : HeapOK m') :
    ∃ st' ownMap', runJOps (endOps own x) st = some st' ∧
      FrameRelR S R m' st' ownMap' ∧ JReg own S m' st' ∧ OwnAgree own S m' := by
  have hko' : ∀ y ∈ S, KO ((M.remove x).st y) (m'.st y) := fun y hy => by
    by_cases hyx : y = x
    · subst hyx; exact .inl (by simp [Mem.remove, A2.upd, hmx])
    · simpa [Mem.remove, upd_ne _ _ hyx] using hko y hy hyx
  cases hox : own x with
  | true =>
    obtain ⟨st1, hrun1, -, hjr1, hr1⟩ := tie_jforget hrM x
    obtain ⟨fr', live', hrun, hr'⟩ := tie_drop_remove hr1.rel hx
    obtain ⟨st', hrun2, hr2⟩ := lift2 hr1 (o1 := .drop x) (o2 := .off x)
      (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun hr'
    have hjr2 : st'.jr = st1.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun2
    have hj2 : JReg own S (M.remove x) st' :=
      hjM.unbind (x := x) (by simp [Mem.remove, A2.upd]) (fun z hzx => by simp [Mem.remove, upd_ne _ _ hzx])
        (fun y hyx => by rw [hjr2, hjr1]; simp [hyx])
        (by rw [hjr2, hjr1]; simp)
        (fun z hz => by
          rw [run2_drop_off_flg hrun2, run_jforget_flg hrun1]
          by_cases hzx : z = x
          · subst hzx; simp [Owns, Mem.remove]
          · simp only [hzx, ite_false]; rw [(hjM z hz).2]; simp [Owns, Mem.remove, upd_ne _ _ hzx])
    obtain ⟨ow', hr3, hj3⟩ := close_ko hr2 hj2 hko' hh
    exact ⟨st', ow', by
      simp only [endOps, hox, ite_true]
      show runJOps ([.jforget x] ++ [D.Op.toJOp (.drop x), D.Op.toJOp (.off x)]) st = some st'
      rw [runJOps_append, hrun1]; exact hrun2, hr3, hj3, hoM.remove.ko hko'⟩
  | false =>
    obtain ⟨fr', live', hrun, hr'⟩ := tie_drop_remove hrM.rel hx
    obtain ⟨st', hrun2, hr2⟩ := lift2 hrM (o1 := .drop x) (o2 := .off x)
      (by intro o ho z hz; simp at ho; rcases ho with rfl | rfl <;> simp_all [D.Op.slots]) hrun hr'
    have hjr2 : st'.jr = st.jr := runJOps_jr (by simp [jfree, D.Op.toJOp]) hrun2
    have hj2 : JReg own S (M.remove x) st' :=
      hjM.unbind (x := x) (by simp [Mem.remove, A2.upd]) (fun z hzx => by simp [Mem.remove, upd_ne _ _ hzx])
        (fun y _ => by rw [hjr2])
        (by rw [hjr2]; exact fun h => by have := ((hjM x hx).1.mpr h).2; rw [hox] at this; cases this)
        (fun z hz => by
          rw [run2_drop_off_flg hrun2]
          by_cases hzx : z = x
          · subst hzx; simp [Owns, Mem.remove]
          · simp only [hzx, ite_false]; rw [(hjM z hz).2]; simp [Owns, Mem.remove, upd_ne _ _ hzx])
    obtain ⟨ow', hr3, hj3⟩ := close_ko hr2 hj2 hko' hh
    exact ⟨st', ow', by simp only [endOps, hox, Bool.false_eq_true, ite_false]; exact hrun2,
      hr3, hj3, hoM.remove.ko hko'⟩

theorem reap_lowK_hl {P : Prog} {S R hl : List Var} {own : Var → Bool} {rv : Var → Option Var} {s : SK}
    {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (hwf : s.WF) (hsrc : s.stmt.src = true) (hcl : s.CallsHl P S R own hl)
    (hS : ∀ x ∈ s.ovars P, x ∈ S) (hlt : ∀ y ∈ S, y < m.nv) (hr : RelK P own S R s m st ownMap)
    (hch : RelChanHl hl s m) (hhlS : ∀ a ∈ hl, a ∈ S) {k f : Nat} {t : Ty} {p : Val} {m0 : Mem}
    (hk : m.blk k = some ⟨t, .dead, some p⟩) :
    Lost P S m s.stmt (.seq (.scopeD m.nv f .skip) s.stmt) ∨
      ∃ s2 : SK, ∃ hl2 : List Var, s2.stmt = .seq (.scopeD m.nv f .skip) s.stmt ∧ s2.WF ∧
        Took P m s m0 s2 ∧ s2.CallsHl P S R own hl2 ∧ (∀ x ∈ s2.ovars P, x ∈ S) ∧
        (∀ v ∈ hl, v ∈ hl2) ∧ (∀ v ∈ hl2, v ∈ hl ∨ v ∈ s.hlVars) ∧
        (∀ v ∈ s2.hlVars, v ∈ s.hlVars) ∧ (∀ a ∈ hl2, a ∈ S) ∧
        ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
          runJOps ops st = some st' ∧
          RelK P own S R s2 { (m.set m.nv ⟨true, some p⟩) with
            nv := m.nv + 1, blk := upd m.blk k (some ⟨t, .dead, none⟩) } st' ownMap' ∧
          RelChanHl hl2 s2 { (m.set m.nv ⟨true, some p⟩) with
            nv := m.nv + 1, blk := upd m.blk k (some ⟨t, .dead, none⟩) } := by
  have hn := SK.noMid_of_src hwf hsrc
  have ⟨hr0, hj0, ho0⟩ := (RelK.of_noMid hn).mp hr
  have hch0 : ChanHl hl m := (RelChanHl.of_noMid hn).mp hch
  refine .inr ⟨.dtor m (.scopeD m.nv f .skip) s, hl, rfl, ⟨rfl, rfl, hn⟩, .reap (by assumption), hcl, hS,
    fun _ ha => ha, fun _ ha => .inl ha, fun _ hv => hv, hhlS, [], st, ownMap,
    fun _ p2 h2 => by cases h2 with | dtor hq => exact hq, rfl, ?_, ?_⟩
  · simp only [RelK, SK.call?, SK.dt?]
    exact ⟨hr0, hj0, fun y hy => ⟨covA_reap (any := false) (.inl rfl) (hlt y hy), nmx_reap (hlt y hy),
      Nat.lt_succ_of_lt (hlt y hy)⟩, .scopeD _ _ _, ho0⟩
  · simp only [RelChanHl, SK.call?, SK.dt?]
    exact ⟨hch0, fun _ => BlkTyLe.upd_ty (Nat.le_refl _) hk rfl rfl⟩

/-- Removing a slot outside `S` keeps the caller's frame relation
    (AGORA-1248: a returned closure call's receiver binding closes). -/
theorem FrameRel.remove {S : List Var} {m : Mem} {fr : D.Fr} {live : List Nat}
    {ownMap : Nat → List Nat} (h : FrameRel S m fr live ownMap) {p : Var} (hp : p ∉ S) :
    FrameRel S (m.remove p) fr live ownMap where
  nodup := h.nodup
  liveMade := h.liveMade
  valMade := h.valMade
  outside := h.outside
  addrLive := h.addrLive
  addrDisj := h.addrDisj
  ownIff := fun x hx => by
    have hxp : x ≠ p := fun e => hp (e ▸ hx)
    simpa [Mem.remove, upd_ne _ _ hxp] using h.ownIff x hx
  held := fun b hb => by
    obtain ⟨x, hx, v, hv, h2⟩ := h.held b hb
    have hxp : x ≠ p := fun e => hp (e ▸ hx)
    exact ⟨x, hx, v, by simpa [Mem.remove, upd_ne _ _ hxp] using hv, h2⟩
  uniqOwner := h.uniqOwner

theorem FrameRelR.remove {S R : List Var} {m : Mem} {st : D.JState} {ownMap : Nat → List Nat}
    (h : FrameRelR S R m st ownMap) {p : Var} (hp : p ∉ S) : FrameRelR S R (m.remove p) st ownMap :=
  { h with rel := h.rel.remove hp }

theorem JReg.remove {own : Var → Bool} {S : List Var} {m : Mem} {st : D.JState}
    (h : JReg own S m st) {p : Var} (hp : p ∉ S) : JReg own S (m.remove p) st := fun y hy => by
  have hyp : y ≠ p := fun e => hp (e ▸ hy)
  simpa [Owns, Mem.remove, upd_ne _ _ hyp] using h y hy

theorem OwnAgree.remove' {own : Var → Bool} {S : List Var} {m : Mem} (ho : OwnAgree own S m)
    {p : Var} : OwnAgree own S (m.remove p) := by
  have := ho.remove (x := p) (a := m.alloc)
  simpa using this

theorem ChanHl.remove {hl : List Var} {m : Mem} (h : ChanHl hl m) {p : Var} (hp : p ∉ hl) :
    ChanHl hl (m.remove p) :=
  h.mono_ty (BlkTyLe.refl _) (fun a ha => .inl (by
    have hap : a ≠ p := fun e => hp (e ▸ ha)
    simp [Mem.remove, upd_ne _ _ hap]))

/-! ## A closure call's start (AGORA-1248) -/

theorem mem_inoutArgsK : ∀ {ps : List (PMode × Ty)} {as : List Var} {p : (PMode × Ty) × Var},
    p ∈ ps.zip as → (∃ b, p.1.1 = .inout b) → p.2 ∈ inoutArgsK ps as
  | [], _, _, hp, _ => by simp at hp
  | _, [], _, hp, _ => by simp at hp
  | (pm, t) :: ps, a :: as, p, hp, hps => by
    simp only [List.zip_cons_cons, List.mem_cons] at hp
    rcases hp with rfl | hp
    · obtain ⟨b, hb⟩ := hps; simp only at hb; subst hb; simp [inoutArgsK]
    · cases pm <;> simp [inoutArgsK, mem_inoutArgsK hp hps]

/-- A call typed by `CallT` passes no `inout` argument as a `sink` argument
    too (`letcall_inout_not_sink`'s argument, for any `CallT`). -/
theorem callT_inout_not_sink {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {f : Nat}
    {args : List Var} {E : Entry} {fn : Fn} (hcT : CallT P Γ F f args E Γ1)
    (hf : P[f]? = some fn) :
    ∀ v ∈ inoutArgs fn.params args, ∀ p ∈ fn.params.zip args, p.1.1 = .sink → p.2 ≠ v := by
  obtain ⟨fn', hf', hlen, harg, -⟩ := hcT
  rw [hf] at hf'; cases hf'
  intro v hv p hp hps hpv
  obtain ⟨i, b, t, hpi, rfl⟩ := inoutArgs_mem_iff hv
  obtain ⟨j, hj⟩ := List.mem_iff_getElem?.mp hp
  rw [List.getElem?_zip_eq_some] at hj
  obtain ⟨hpj, haj⟩ := hj
  have hil : i < fn.params.length := (List.getElem?_eq_some_iff.mp hpi).1
  have hjl : j < fn.params.length := (List.getElem?_eq_some_iff.mp hpj).1
  have hij : j ≠ i := fun e => by
    subst e; have h1 := Option.some.inj (hpi.symm.trans hpj); rw [← h1] at hps; cases hps
  obtain ⟨Ea, -, -, -, hmv, -⟩ := harg i hil
  have hmi : fn.params[i].1 = .inout b := by
    rw [List.getElem?_eq_some_iff.mp hpi |>.2]
  have hm : fn.params[i].1.moves = true := by rw [hmi]; rfl
  have hd := ((hmv hm).2.2.2.2 j hjl hij).1
  have hgj : args.getD j 0 = p.2 := by
    rw [List.getD_eq_getElem?_getD, haj]; rfl
  exact hd (hgj.trans hpv)

theorem len_tail_of_head {ps : List (PMode × Ty)} {t : PMode × Ty} {c : Var} {zs : List Var}
    (hhd : ps.head? = some t) (hlen : (c :: zs).length = ps.length) :
    zs.length = ps.tail.length := by
  cases ps with
  | nil => cases hhd
  | cons p0 rest => simp only [List.length_cons, List.tail_cons] at hlen ⊢; omega

/-- **Opening a typed closure call** (AGORA-1248): the code the package
    runs implements the interface `P[σ]` (`pkg_code`), and the call of the
    code on the environment's slot, the arguments and the captures is typed
    in a context the store with the environment bound holds (`A2.open_pkg`,
    as `A2.cloProgress` opens it). -/
theorem callc_open {P : Prog} (hP : ProgOK P) {m : Mem} (hcd : MemCodes P m)
    {x c : Var} {j σ : Nat} {zs : List Var} {k : Stmt} (hiv : InvAt P m (.callc x c j σ zs k))
    {o : Bool} {fs : List Nat} {te : Ty} {ms : List Nat} {env : Val} {cs : List (Var × PMode × Ty)}
    {f : Nat} {fn : Fn} (hc : m.st c = some ⟨o, some (.pkg fs te ms env cs)⟩)
    (hfs : fs[j]? = some f) (hf : P[f]? = some fn) :
    ∃ sig, P[σ]? = some sig ∧ fn.params = (.inp, te) :: sig.params.tail ++ cs.map (·.2) ∧
      fn.resOwn = sig.resOwn ∧ zs.length = sig.params.tail.length ∧
      ∃ Γe F' E' Γ', MInv (envMem m env) Γe ∧
        CallT P Γe F' f (m.nv :: zs ++ cs.map (·.1)) E' Γ' := by
  obtain ⟨ξ, Γ, F, Δ, ht, hi, -⟩ := hiv
  generalize hs : Stmt.callc x c j σ zs k = s0 at ht
  induction ht with
  | callc _ hx _ hcΓ htc hj hσ hhd _ hcT hnz =>
    cases hs
    have hlc := callT_recv_live hcT hcΓ
    obtain ⟨o0, fs0, te0, env0, cs0, hslot⟩ := pkg_slot hi.toMInv hcΓ hlc htc
    rw [hc] at hslot; cases hslot
    obtain ⟨f', fn', hfs', hf', hps, _, hro, _, _, _, hnt, hton⟩ := pkg_code hcd hc hj hσ hhd
    rw [hfs] at hfs'; cases hfs'; rw [hf] at hf'; cases hf'
    have hcc := (cleanC_of hcΓ).trans (congrArg some (clean_id (Or.inl (fun h => by rw [h] at htc; cases htc)) hlc))
    obtain ⟨hie, _, hcT'⟩ := open_pkg hP (cleanC_none.mpr hx) hcc htc hσ hhd
      (hcT.clean hσ ⟨c, List.mem_cons_self, _, _, by unfold argE; rw [hcΓ]; exact htc⟩) hnz
      hi.clean cleanC_clean hc hf hps hnt hton
    refine ⟨_, hσ, hps, hro, ?_, _, _, _, _, hie, hcT'⟩
    obtain ⟨sig', hσ', hlen, -⟩ := hcT
    obtain rfl := Option.some.inj (hσ.symm.trans hσ')
    exact len_tail_of_head hhd hlen
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

/-- `callc_inout_owns` with an argument's own `inout` position named:
    one of the call's own arguments is passed to an `inout` parameter of
    the interface (`inoutArgsK`). -/
theorem callc_inout_K {P : Prog} {m : Mem} (hcd : MemCodes P m) {x c : Var} {j σ : Nat}
    {zs : List Var} {k : Stmt} (ht : TypedAt P m (.callc x c j σ zs k)) {o : Bool} {fs : List Nat}
    {te : Ty} {ms : List Nat} {env : Val} {cs : List (Var × PMode × Ty)} {f : Nat} {fn : Fn}
    (hc : m.st c = some ⟨o, some (.pkg fs te ms env cs)⟩) (hfs : fs[j]? = some f)
    (hf : P[f]? = some fn) {sig : Fn} (hσ : P[σ]? = some sig) :
    ∀ p ∈ fn.params.zip (m.nv :: zs ++ cs.map (·.1)), (∃ b, p.1.1 = .inout b) →
      p.2 = m.nv ∨ p.2 ∈ inoutArgsK sig.params.tail zs ∨
        ∃ T, m.st p.2 = some ⟨true, some T⟩ ∧ T.ids ≠ [] := by
  obtain ⟨_, Γ, F, Δ, ht, hi⟩ := ht
  generalize hs : Stmt.callc x c j σ zs k = s0 at ht
  induction ht with
  | callc _ _ _ h4 h5 h6 h7 h8 _ h10 =>
    cases hs
    intro p hp hpi
    have hlc := callT_recv_live h10 h4
    obtain ⟨o0, fs0, te0, env0, cs0, hslot0⟩ := pkg_slot hi h4 hlc h5
    rw [hc] at hslot0; cases hslot0
    obtain ⟨f', fn', hfs', hf', hps, _⟩ := pkg_code hcd hc h6 h7 h8
    rw [hfs] at hfs'; cases hfs'; rw [hf] at hf'; cases hf'
    obtain ⟨sig', hσ', hlen, _, _⟩ := h10
    have heq : sig' = _ := Option.some.inj (hσ'.symm.trans h7)
    subst heq
    have hzl : ((PMode.inp, te) :: sig'.params.tail).length = (m.nv :: zs).length := by
      cases h : sig'.params with
      | nil => rw [h] at h8; cases h8
      | cons p0 rest => rw [h] at hlen; simp only [List.length_cons] at hlen; simp [hlen]
    rw [hps, List.zip_append hzl] at hp
    rcases List.mem_append.mp hp with hp | hp
    · simp only [List.zip_cons_cons, List.mem_cons] at hp
      rcases hp with rfl | hp
      · exact .inl rfl
      · obtain rfl : sig' = sig := Option.some.inj (h7.symm.trans hσ)
        exact .inr (.inl (mem_inoutArgsK hp hpi))
    · obtain ⟨ci, hci, rfl⟩ := mem_zip_map hp
      right; right
      obtain ⟨b, hb⟩ := hpi
      have hpk := (hi.pkgs c _ _ hc rfl fs te ms env cs (Sub.refl _)).2.1 ci hci
      rcases hpk with h | ⟨_, _, _, s, hty⟩
      · rw [hb] at h; cases h
      · obtain ⟨Ev, hEv, hlv, -, hEvty, hown, -⟩ := (pkg_caps hi h4 hlc h5 hc).2.2 ci hci
        obtain ⟨sl, hsl, -, hok⟩ := hi.slotS ci.1 Ev hEv (Mode.ne_dyn_of_ownSlot hown)
        have hsl_own : sl.own = true := hok.1.trans hown
        obtain ⟨T, hT, -⟩ := (hok.2.1 hown).2.2 hlv
        have hwf : WFv Ev.ty T := (hok.2.1 hown).2.1 T hT
        rw [hEvty, hty] at hwf
        cases hwf with
        | @node _ c' d' es' _ =>
          refine ⟨Val.node s c' d' es', ?_, by simp [Val.ids]⟩
          rcases sl with ⟨o', v'⟩
          simp only at hsl_own hT
          rw [hsl, hsl_own, hT]
  | sub hw _ _ ih => exact ih (hi.weaker hw) hs
  | _ => cases hs

theorem envMem_st_lt {m : Mem} {env : Val} {y : Var} (hy : y < m.nv) :
    (envMem m env).st y = m.st y := by
  have hne : y ≠ m.nv := Nat.ne_of_lt hy
  show (m.set m.nv _).st y = _
  rw [Mem.set_st, upd_ne _ _ hne]

theorem owns_envMem {m : Mem} {env : Val} {y : Var} (hy : y < m.nv) :
    Owns (envMem m env) y ↔ Owns m y := by
  simp only [Owns, envMem_st_lt hy]

/-- A `sink` position of the code's registers, padded at the receiver and
    the captures (never `sink`), is one of the interface's. -/
theorem zip_sink_reg {te : Ty} {ps cs : List (PMode × Ty)} {r0 : Var} {rs rcs : List Var}
    (hr : rs.length = ps.length) (hcs : ∀ c ∈ cs, c.1 ≠ .sink)
    {q : (PMode × Ty) × Var} (hq : q ∈ ((.inp, te) :: (ps ++ cs)).zip (r0 :: (rs ++ rcs)))
    (hs : q.1.1 = .sink) : q ∈ ps.zip rs := by
  simp only [List.zip_cons_cons, List.mem_cons] at hq
  rcases hq with rfl | hq
  · cases hs
  · rw [List.zip_append hr.symm] at hq
    rcases List.mem_append.mp hq with hq | hq
    · exact hq
    · exact absurd hs (hcs _ (List.of_mem_zip hq).1)

/-- **A closure call's inside starts covered**, as `midCall_start` for an
    ordinary call: every slot of `S` older than the call but `x` is covered
    by the inside `callIn` (`covA_callIn`), named by it nowhere (`callIn`
    names `x` and slots from `base + 1`), and older than the fresh ones. -/
theorem callc_midCall_start {own : Var → Bool} {S : List Var} {M : Mem} {x : Var} {fn : Fn}
    {args : List Var} {base : Nat} (hb : fn.body.src = true) (hlt : ∀ y ∈ S, y < base)
    (hnv : base + 1 ≤ M.nv)
    (hio : ∀ y ∈ S, y ≠ x → y ∈ inoutArgs fn.params args →
      ∃ T, M.st y = some ⟨true, some T⟩ ∧ (own y = true ∨ T.ids ≠ []))
    -- (AGORA-1528: a closure's code writes nothing back, `CapS`)
    (hbk : fn.thruBk = []) :
    MidCov own S x M M (callIn fn args (base + 1) x) := by
  intro y hy hyx
  refine ⟨covA_callIn hb args (base + 1) x (hio y hy hyx) (.inl rfl), fun h => ?_, ?_⟩
  · rcases nmx_callIn h with h | h | ⟨p, hp, _⟩
    · exact absurd (hlt y hy) (Nat.not_lt.mpr (Nat.le_of_succ_le h))
    · exact hyx h
    · rw [hbk] at hp; cases hp
  · exact Nat.lt_of_lt_of_le (hlt y hy) (Nat.le_of_succ_le hnv)

/-- A closure's code writes nothing back. -/
theorem callc_thruBk {P : Prog} {m : Mem} (hcd : MemCodes P m) {x c : Var} {j σ : Nat} {zs : List Var} {k : Stmt}
    (ht : TypedAt P m (.callc x c j σ zs k)) {o : Bool} {fs : List Nat} {te : Ty} {ms : List Nat} {env : Val}
    {cs : List (Var × PMode × Ty)} {f : Nat} {fn : Fn} (hc : m.st c = some ⟨o, some (.pkg fs te ms env cs)⟩)
    (hfs : fs[j]? = some f) (hf : P[f]? = some fn) : fn.thruBk = [] :=
  (TypedAt.capS hcd 0 ht o fs te ms env cs f fn hc hfs hf).1

/-- **A closure call's `inout` arguments at its inside's start**: an
    `inout` argument older than the environment's slot is not the result
    binding, and owns a value there — one of the call's own arguments
    passed `inout` by the interface, or a capture whose value carries heap
    addresses (`callc_inout_K`). -/
theorem callc_inout_start {P : Prog} (hP : ProgOK P) {m : Mem} (hcd : MemCodes P m)
    {x c : Var} {j σ : Nat} {zs : List Var} {k : Stmt} (hiv : InvAt P m (.callc x c j σ zs k))
    {o : Bool} {fs : List Nat} {te : Ty} {ms : List Nat} {env : Val} {cs : List (Var × PMode × Ty)}
    {f : Nat} {fn : Fn} {sig : Fn} {m1 : Mem} (hc : m.st c = some ⟨o, some (.pkg fs te ms env cs)⟩)
    (hfs : fs[j]? = some f) (hf : P[f]? = some fn) (hσ : P[σ]? = some sig) (hxn : m.st x = none)
    (hb : BindParams (envMem m env) fn.params (m.nv :: zs ++ cs.map (·.1)) (m.nv + 1) 0 m1) :
    ∀ y, y < m.nv → y ∈ inoutArgs fn.params (m.nv :: zs ++ cs.map (·.1)) →
      y ≠ x ∧ ∃ T, (callStart (envMem m env) m1 fn x).st y = some ⟨true, some T⟩ ∧
        (y ∈ inoutArgsK sig.params.tail zs ∨ T.ids ≠ []) := by
  intro y hy hv
  obtain ⟨_, _, _, _, _, Γe, F', E', Γ', hie, hcT'⟩ := callc_open hP hcd hiv hc hfs hf
  obtain ⟨w, hw⟩ := callT_inout_owns hie hcT' hf y hv
  rw [envMem_st_lt hy] at hw
  have hyx : y ≠ x := fun e => by rw [e, hxn] at hw; cases hw
  have hkeep := bindParams_keep hb (Nat.lt_succ_of_lt hy) (callT_inout_not_sink hcT' hf y hv)
  have hst : (callStart (envMem m env) m1 fn x).st y = m.st y := by
    rw [callStart_st hyx (Nat.lt_succ_of_lt hy), hkeep, envMem_st_lt hy]
  refine ⟨hyx, w, hst.trans hw, ?_⟩
  obtain ⟨i, b, t, hpi, hge⟩ := inoutArgs_mem_iff hv
  have hz := mem_zip_of_getElem? (BindParams.length_eq hb).symm hpi
  rw [hge] at hz
  rcases callc_inout_K hcd hiv.typedAt hc hfs hf hσ _ hz ⟨b, rfl⟩ with h | h | ⟨T, hT, hne⟩
  · exact absurd h (Nat.ne_of_lt hy)
  · exact .inl h
  · rw [hw] at hT; cases hT; exact .inr hne

/-- A closure call in flight (AGORA-1248): A2's `Step.callc` runs the code's
    inside under the environment's binding `m.nv`, in a frozen node holding
    `heldFor`, from the store `callStart (envMem m env) m1 fn x`. -/
abbrev SK.callcMid (m m1 : Mem) (env : Val) (fn : Fn) (x : Var) (args : List Var) (k : SK) : SK :=
  .mid x fn (callStart (envMem m env) m1 fn x) (some (heldFor fn.params (m.nv :: args) m.nv x, m.nv))
    (callIn fn (m.nv :: args) (m.nv + 1) x) k

/-- **A closure call's start, lowered** (AGORA-1248), as `letcall_lowK`'s
    call case: the `sink` arguments the interface `P[σ]` names among `zs`
    are loaded and handed over through `rs`, and the call in flight is
    related to the journal state after. -/
theorem callc_lowK {P : Prog} (hP : ProgOK P) {S R hl : List Var} {own : Var → Bool}
    {rv : Var → Option Var} {x c : Var} {j σ : Nat} {zs rs : List Var} {k : SK}
    {m : Mem} {st : D.JState} {ownMap : Nat → List Nat} (hcd : MemCodes P m)
    (hiv : InvAt P m (SK.callc x c j σ zs rs k).stmt)
    (hwf : (SK.callc x c j σ zs rs k).WF) (hcl : (SK.callc x c j σ zs rs k).CallsHl P S R own hl)
    (hS : ∀ z ∈ (SK.callc x c j σ zs rs k).ovars P, z ∈ S) (hlt : ∀ y ∈ S, y < m.nv)
    (hrel : RelK P own S R (SK.callc x c j σ zs rs k) m st ownMap)
    {o : Bool} {fs : List Nat} {te : Ty} {ms : List Nat} {env : Val} {cs : List (Var × PMode × Ty)}
    {f : Nat} {fn : Fn} {m1 : Mem} (hc : m.st c = some ⟨o, some (.pkg fs te ms env cs)⟩)
    (hfs : fs[j]? = some f) (hf : P[f]? = some fn) (hxn : m.st x = none)
    (hb : BindParams (envMem m env) fn.params (m.nv :: zs ++ cs.map (·.1)) (m.nv + 1) 0 m1) :
    (SK.callcMid m m1 env fn x (zs ++ cs.map (·.1)) k).WF ∧
      (SK.callcMid m m1 env fn x (zs ++ cs.map (·.1)) k).CallsHl P S R own hl ∧
      (∀ z ∈ (SK.callcMid m m1 env fn x (zs ++ cs.map (·.1)) k).ovars P, z ∈ S) ∧
      ∃ ops st', (∀ o p2, LowK P own rv (SK.callcMid m m1 env fn x (zs ++ cs.map (·.1)) k) o p2 →
          LowK P own rv (SK.callc x c j σ zs rs k) o (ops ++ p2)) ∧
        runJOps ops st = some st' ∧
        RelK P own S R (SK.callcMid m m1 env fn x (zs ++ cs.map (·.1)) k)
          (callStart (envMem m env) m1 fn x) st' ownMap := by
  obtain ⟨hxhl, ⟨sig, hσ, hown0, hsinkOwn, hioOwn⟩, hlen, hnd, hrR, hclk⟩ := hcl
  obtain ⟨sig', hσ', hps, hro, hzl, -⟩ := callc_open hP hcd hiv hc hfs hf
  obtain rfl := Option.some.inj (hσ.symm.trans hσ')
  have hx : x ∈ S := hS x List.mem_cons_self
  have hargs : ∀ a ∈ sinkArgs sig.params.tail zs, a ∈ S := fun a ha =>
    hS a (List.mem_cons_of_mem _ (List.mem_append_left _ (by simp only [hσ]; exact ha)))
  have hxlt := hlt x hx
  have hxv : x ≠ m.nv := Nat.ne_of_lt hxlt
  obtain ⟨hr, hj, ho⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hrel
  obtain ⟨_, _, _, _, _, hmi⟩ := hiv.typedAt
  have hcsn := pkgsOK_noSink (hmi.pkgs c _ _ hc rfl)
  obtain ⟨_, _, hSA, hSO⟩ := callc_hand (te := te) (n := m.nv) (r := 0) (ys := cs.map (·.1))
    (rcs := List.replicate cs.length 0) hzl (hlen.trans hzl) hcsn
  have hps' : fn.params = (.inp, te) :: (sig.params.tail ++ cs.map (·.2)) := by rw [hps]; rfl
  rw [← hps'] at hSA hSO
  have hflg : ∀ p ∈ fn.params.zip (m.nv :: zs ++ cs.map (·.1)), p.1.1 = .sink →
      st.fr.flg p.2 = true := by
    intro p hp hps'
    have hmS : p.2 ∈ sinkArgs sig.params.tail zs := hSA ▸ mem_sinkArgs hp hps'
    have hpS := hargs p.2 hmS
    have hpl := hlt p.2 hpS
    have hownP : Owns m p.2 :=
      (owns_envMem hpl).mp (bindParams_sink_owns hb p hp hps' (Nat.lt_succ_of_lt hpl))
    exact (hj p.2 hpS).2.mpr ⟨hownP, hsinkOwn p.2 hmS⟩
  have hlenP : (0 :: (rs ++ List.replicate cs.length 0)).length =
      (m.nv :: (zs ++ cs.map (·.1))).length := by simp [hlen]
  have hrR' : ∀ q ∈ fn.params.zip (0 :: (rs ++ List.replicate cs.length 0)), q.1.1 = .sink →
      q.2 ∈ R := by
    intro q hq hqs
    rw [hps'] at hq
    exact hrR q.2 (List.of_mem_zip (zip_sink_reg (hlen.trans hzl) hcsn hq hqs)).2
  obtain ⟨st', hrun0, hr'⟩ := callc_frameR' hxn hxv hb hlenP hrR' (hSA ▸ hargs) hlt hr hflg
  replace hrun0 : runJOps (sinkOpsR fn.params (m.nv :: (zs ++ cs.map (·.1)))
      (0 :: (rs ++ List.replicate cs.length 0))) st = some st' := hrun0
  rw [hSO] at hrun0
  have hrun := sinkOpsR_split hnd (fun r hrs ha => hr.disj r (hrR r hrs) (hargs r ha)) hrun0
  have hjr : st'.jr = st.jr := runJOps_jr (fun _ ho => sinkOpsR_jfree ho) hrun0
  have hnx := callStart_x_not_owns (m := envMem m env) (m1 := m1) (fn := fn)
    (Nat.lt_succ_of_lt hxlt)
  have hjM : JRegX own S x (callStart (envMem m env) m1 fn x) st' := fun y hy hyx => by
    have hyR : y ∉ R := fun h => hr.disj y h hy
    have hyl := hlt y hy
    refine ⟨?_, ?_⟩
    · rw [hjr, callStart_st hyx (Nat.lt_succ_of_lt hyl), bindParams_isSome hb (Nat.lt_succ_of_lt hyl),
        envMem_st_lt hyl]
      exact (hj y hy).1
    · rw [sinkOpsR_flg hlen hrR hrun0 hyR]
      by_cases hys : y ∈ sinkArgs sig.params.tail zs
      · simp only [hys, ite_true, Bool.false_eq_true, false_iff, not_and]
        intro hownM _
        have hown1 : Owns m1 y := by
          obtain ⟨w, hw⟩ := hownM; rw [callStart_st hyx (Nat.lt_succ_of_lt hyl)] at hw; exact ⟨w, hw⟩
        exact bindParams_sink_not_owns hb (Nat.lt_succ_of_lt hyl) (hSA ▸ hys) hown1
      · simp only [hys, ite_false]
        rw [(hj y hy).2]
        have hst_eq : (callStart (envMem m env) m1 fn x).st y = m.st y := by
          rw [callStart_st hyx (Nat.lt_succ_of_lt hyl),
            bindParams_keep hb (Nat.lt_succ_of_lt hyl)
              (fun p hp hps he => hys (hSA ▸ (he ▸ mem_sinkArgs hp hps))),
            envMem_st_lt hyl]
        simp [Owns, hst_eq]
  have hstart := callc_inout_start hP hcd hiv hc hfs hf hσ hxn hb
  have hbk0 := callc_thruBk hcd hiv.typedAt hc hfs hf
  have hioS : ∀ y ∈ S, y ≠ x → y ∈ inoutArgs fn.params (m.nv :: zs ++ cs.map (·.1)) →
      ∃ T, (callStart (envMem m env) m1 fn x).st y = some ⟨true, some T⟩ ∧
        (own y = true ∨ T.ids ≠ []) := fun y hy _ hv => by
    obtain ⟨_, T, hT, hk⟩ := hstart y (hlt y hy) hv
    exact ⟨T, hT, hk.imp_left (fun h => (hioOwn y h).1 hy)⟩
  refine ⟨⟨exitFree_callIn _ _ _ _, hwf⟩,
    ⟨.inl (hown0.trans hro.symm), hxhl, hclk, fun hd q h => by cases h; exact fun hq => Nat.lt_irrefl _ (hlt _ hq)⟩,
    fun y hy => (List.mem_cons.mp hy).elim (fun e => e ▸ hx)
      (fun h => hS y (List.mem_cons_of_mem _ (List.mem_append_right _ h))),
    loadsR sig.params.tail zs rs ++ sinksR sig.params.tail zs rs, st', ?_, hrun, ?_⟩
  · intro _ p2 h2
    cases h2 with
    | mid hq => rw [List.append_assoc, hown0]; exact .callc hσ hq
  · have hxr : x ≠ m.nv + 1 + fn.params.length := fun e =>
      Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hxlt (e ▸ Nat.le_add_right_of_le (Nat.le_succ _)))
    have hio : x ∉ inoutArgs fn.params (m.nv :: zs ++ cs.map (·.1)) := fun hm =>
      (hstart x hxlt hm).1 rfl
    refine ⟨hr', hjM, by rw [hjr]; exact hj.fresh hr hxn,
      (callc_midCall_start (body_src hP hf) hlt (by show m.nv + 1 ≤ m.nv + 1 + fn.nvars; omega) hioS hbk0).toMid,
      hnx, hx, InCall.callIn _ _ _ _, by simp [callStart, envMem, Mem.set, upd_ne _ _ hxr],
      XInv.start (body_src hP hf) (Nat.lt_succ_of_lt hxlt) hio (by simp [Fn.bkArgs, hbk0]), ⟨fun y hy sl hsl => ?_,
        fun h0 h1 => by rw [hown0.trans hro.symm, h1] at h0; cases h0⟩⟩
    by_cases hyx : y = x
    · subst hyx
      simp [callStart, envMem, Mem.set, upd_ne _ _ hxr] at hsl
      subst hsl
      exact ⟨fun ht => by rw [hro, ← hown0]; exact ht, fun _ _ _ hv => by cases hv⟩
    · have hyl := hlt y hy
      rw [callStart_st hyx (Nat.lt_succ_of_lt hyl)] at hsl
      obtain ⟨sl0, h0, hso, hval⟩ := bindParams_own hb (Nat.lt_succ_of_lt hyl) hsl
      rw [envMem_st_lt hyl] at h0
      obtain ⟨h1, h2⟩ := ho y hy sl0 h0
      exact ⟨fun ht => hso ▸ h1 ht, fun hf hown v hv => h2 hf (hso.symm ▸ hown) v (hval v hv)⟩


/-- **One step of a body with calls, with registers and heapless-channel tracking.** -/
theorem stepK_low_hl {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) :
    ∀ (s : SK) {hl : List Var} {m m' : Mem} {s' : Stmt} {st : D.JState} {ownMap : Nat → List Nat},
      Step P m s.stmt (.ok m' s') → s.WF → s.CallsHl P S R own hl → (∀ x ∈ s.ovars P, x ∈ S) →
      (∀ y ∈ S, y < m.nv) → MemCodes P m →
      InvAt P m s.stmt → CatchOK m s.stmt → m.nv ≤ m'.nv → HeapOK m' →
      RelK P own S R s m st ownMap → RelChanHl hl s m → (∀ a ∈ hl, a ∈ S) →
      Lost P S m s.stmt s' ∨ ∃ s2 : SK, ∃ hl2 : List Var, s2.stmt = s' ∧ s2.WF ∧ Took P m s m' s2 ∧ s2.CallsHl P S R own hl2 ∧
        (∀ x ∈ s2.ovars P, x ∈ S) ∧ (∀ v ∈ hl, v ∈ hl2) ∧ (∀ v ∈ hl2, v ∈ hl ∨ v ∈ s.hlVars) ∧
        (∀ v ∈ s2.hlVars, v ∈ s.hlVars) ∧ (∀ a ∈ hl2, a ∈ S) ∧
        ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
          runJOps ops st = some st' ∧ RelK P own S R s2 m' st' ownMap' ∧
          RelChanHl hl2 s2 m' := by
  intro s
  induction s with
  | skip =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
  | seq a b iha _ =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv hck hnv hh hr hch hhlS
    have ht := hiv.typedAt
    have hSa : ∀ x ∈ a.ovars P, x ∈ S := fun x hx => hS x (List.mem_append_left _ hx)
    have hSb : ∀ x ∈ b.ovars P, x ∈ S := fun x hx => hS x (List.mem_append_right _ hx)
    have h : Step P m (.seq a.stmt b.stmt) (.ok m' s') := h
    generalize hA : a.stmt = A at h
    cases h with
    | reap hs hk _ =>
      subst hA
      exact reap_lowK_hl (s := .seq a b) hwf hs hcl hS hlt hr hch hhlS hk
    | seqSkip =>
      obtain rfl := SK.stmt_skip hA
      refine .inr ⟨b, hl, rfl, SK.WF.of_noMid hwf.2, .of_noMid hwf.2, hcl.2.1, hSb, fun _ ha => ha, fun _ ha => .inl ha,
        fun v hv => List.mem_append_right _ hv, hhlS, [], st, ownMap,
        fun _ p2 h2 => .seq .skip h2, rfl, ?_, ?_⟩
      · exact (RelK.of_noMid hwf.2).mpr ((RelK.of_noMid (s := .seq .skip b) ⟨trivial, hwf.2⟩).mp hr)
      · exact (RelChanHl.of_noMid hwf.2).mpr ((RelChanHl.of_noMid (s := .seq .skip b) ⟨trivial, hwf.2⟩).mp hch)
    | seqL ha' =>
      subst hA
      rcases iha ha' hwf.1 hcl.1 hSa hlt hcd hiv.seq hck hnv hh hr hch hhlS with
        hd | ⟨a2, hl2, rfl, hwf2, htk2, hcl2, hS2, hsub, hnew, hhlv, hhlS2, ops, st', ow', hlow, hrun, hr', hch'⟩
      · exact .inl (.seqL _ hd)
      have hclb2 : b.CallsHl P S R own hl2 :=
        hcl.2.1.weaken hsub (fun v hv => (hnew v hv).imp id (fun hva => hcl.2.2 v hva))
      refine .inr ⟨.seq a2 b, hl2, rfl, ⟨hwf2, hwf.2⟩, htk2.seq _,
        ⟨hcl2, hclb2, fun v hv => hcl.2.2 v (hhlv v hv)⟩,
        fun x hx => (List.mem_append.mp hx).elim (hS2 x) (hSb x),
        hsub, fun v hv => (hnew v hv).imp id (fun hva => List.mem_append_left _ hva),
        fun v hv => (List.mem_append.mp hv).elim (fun h1 => List.mem_append_left _ (hhlv v h1))
          (fun h2 => List.mem_append_right _ h2),
        hhlS2, ops, st', ow', ?_, hrun, hr', hch'⟩
      intro _ p2 h2
      cases h2 with
      | seq hpa hpb => rw [← List.append_assoc]; exact .seq (hlow _ _ hpa) hpb
      | seqX hpa => exact .seqX (hlow _ _ hpa)
      | seqS hpa => exact .seqS (hlow _ _ hpa)
  | letNew x t body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    have hch0 : ChanHl hl m := hch
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | letv hnone hev =>
      rcases letNew_lowK (rv := rv) (.letv hnone hev) hwf hcl hS hlt hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, hsc, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := hsc hs2
      have hbt : BlkTyLe m _ := EvalR.blkTyLe hev
      cases hev with
      | new _ =>
        exact .inr ⟨.scope x body, hl, rfl, hwf2, .of_noMid hwf, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
          fun _ hv => hv, hhlS, ops, st', ow', hlow, hrun, hr',
          (RelChanHl.of_noMid (s := .scope x body) hwf).mpr
            (hch0.mono_ty (hbt.trans (BlkTyLe.of_eq (Nat.le_refl _) rfl)) (fun a ha => .inl (by
              have hax : a ≠ x := fun e => hcl.2.1 (by subst e; exact ha)
              simp [Mem.set, upd_ne _ _ hax])))⟩
  | letUndef x t body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    have hch0 : ChanHl hl m := hch
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | letv _ hev => cases hev
    | letvU hnone =>
      rcases letUndef_lowK (rv := rv) (.letvU hnone) hwf hcl hS hlt hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, hsc, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := hsc hs2
      exact .inr ⟨.scope x body, hl, rfl, hwf2, .of_noMid hwf, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        fun _ hv => hv, hhlS, ops, st', ow', hlow, hrun, hr',
        (RelChanHl.of_noMid (s := .scope x body) hwf).mpr
          (hch0.mono_ty (BlkTyLe.of_eq (Nat.le_refl _) rfl) (fun a ha => .inl (by
            have hax : a ≠ x := fun e => hcl.2.1 (by subst e; exact ha)
            simp [Mem.set, upd_ne _ _ hax])))⟩
  | letExpr x e body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    have hch0 : ChanHl hl m := hch
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | letv hnone hev =>
      rcases letExpr_lowK (rv := rv) (.letv hnone hev) hwf hcl hS hlt hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, hsc, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := hsc hs2
      cases hev with
      | expr he =>
        exact .inr ⟨.scope x body, hl, rfl, hwf2, .of_noMid hwf, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
          fun _ hv => hv, hhlS, ops, st', ow', hlow, hrun, hr',
          (RelChanHl.of_noMid (s := .scope x body) hwf).mpr
            (hch0.mono_ty (BlkTyLe.of_eq (Nat.le_refl _) rfl) (fun a ha => .inl (by
              have hax : a ≠ x := fun e => hcl.2.1 (by subst e; exact ha)
              simp [Mem.set, upd_ne _ _ hax])))⟩
  | letLend x l body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    have hch0 : ChanHl hl m := hch
    replace h : Step P m (.letv x l.rhs body.stmt) (.ok m' s') := h
    generalize hrr : l.rhs = rr at h
    cases h with
    | letvU _ => cases l <;> cases hrr
    | reap hs hk _ => subst hrr; exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | letv hnone hev =>
      subst hrr
      rcases letLend_lowK (rv := rv) (.letv hnone hev) hwf hcl hS hlt hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, hsc, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := hsc hs2
      obtain ⟨rfl, hsm, -, -, hbt⟩ := l.eval hev
      exact .inr ⟨.scope x body, hl, rfl, hwf2, .of_noMid hwf, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        fun _ hv => hv, hhlS, ops, st', ow', hlow, hrun, hr',
        (RelChanHl.of_noMid (s := .scope x body) hwf).mpr
          (hch0.mono_ty (hbt.trans (BlkTyLe.of_eq (Nat.le_refl _) rfl)) (fun a ha => .inl (by
            have hax : a ≠ x := fun e => hcl.2.1 (by subst e; exact ha)
            simp [Mem.set, upd_ne _ _ hax, hsm])))⟩
  | letMake x mk body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ hiv _ _ _ hr hch hhlS
    have ht := hiv.typedAt
    have hch0 : ChanHl hl m := hch
    replace h : Step P m (.letv x mk.rhs body.stmt) (.ok m' s') := h
    generalize hrr : mk.rhs = rr at h
    cases h with
    | letvU _ => cases mk <;> cases hrr
    | reap hs hk _ => subst hrr; exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | letv hnone hev =>
      subst hrr
      rcases letMake_lowK (rv := rv) (.letv hnone hev) hwf hcl hS hlt ht hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, hsc, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := hsc hs2
      have hbt : BlkTyLe m _ := EvalR.blkTyLe hev
      have htk_st : ∀ {m0 m1 : Mem} {y : Var} {w : Val}, TakeVal m0 y w m1 →
          ∀ a, m1.st a = m0.st a ∨ m1.st a = none ∨ ∃ o', m1.st a = some ⟨o', none⟩ := by
        intro m0 m1 y w htk a
        cases htk with
        | bor _ _ => exact .inl rfl
        | own _ =>
          by_cases hay : a = y
          · subst hay; exact .inr (.inr ⟨true, by simp [Mem.set]⟩)
          · exact .inl (by simp [Mem.set, upd_ne _ _ hay])
      refine .inr ⟨.scope x body, hl, rfl, hwf2, .of_noMid hwf, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        fun _ hv => hv, hhlS, ops, st', ow', hlow, hrun, hr',
        (RelChanHl.of_noMid (s := .scope x body) hwf).mpr ?_⟩
      cases mk with
      | pair _ _ =>
        cases hev with
        | pair ht1 ht2 =>
          exact hch0.mono_ty hbt (fun a ha => by
            have hax : a ≠ x := fun e => hcl.2.1 (by subst e; exact ha)
            simp only [Mem.set, upd_ne _ _ hax]
            rcases htk_st ht2 a with h2 | h2 | ⟨o', h2⟩
            · rw [h2]; exact htk_st ht1 a
            · exact .inr (.inl h2)
            · exact .inr (.inr ⟨o', h2⟩))
      | pack _ _ _ _ _ =>
        cases hev with
        | pack ht1 =>
          exact hch0.mono_ty hbt (fun a ha => by
            have hax : a ≠ x := fun e => hcl.2.1 (by subst e; exact ha)
            simp only [Mem.set, upd_ne _ _ hax]
            exact htk_st ht1 a)
      | inl _ _ =>
        cases hev with
        | inl ht1 =>
          exact hch0.mono_ty hbt (fun a ha => by
            have hax : a ≠ x := fun e => hcl.2.1 (by subst e; exact ha)
            simp only [Mem.set, upd_ne _ _ hax]
            exact htk_st ht1 a)
      | inr _ _ =>
        cases hev with
        | inr ht1 =>
          exact hch0.mono_ty hbt (fun a ha => by
            have hax : a ≠ x := fun e => hcl.2.1 (by subst e; exact ha)
            simp only [Mem.set, upd_ne _ _ hax]
            exact htk_st ht1 a)
  | letVar x y body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    have hch0 : ChanHl hl m := hch
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | letv hnone hev =>
      rcases letVar_lowK (rv := rv) (.letv hnone hev) hwf hcl hS hlt hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, hsc, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := hsc hs2
      refine .inr ⟨.scope x body, hl, rfl, hwf2, .of_noMid hwf, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        fun _ hv => hv, hhlS, ops, st', ow', hlow, hrun, hr',
        (RelChanHl.of_noMid (s := .scope x body) hwf).mpr ?_⟩
      cases hev with
      | moveOwn _ =>
        exact hch0.mono_ty (BlkTyLe.refl _) (fun a ha => by
          have hax : a ≠ x := fun e => hcl.2.1 (by subst e; exact ha)
          by_cases hay : a = y
          · subst hay; exact .inr (.inr ⟨true, by simp [Mem.set, upd_ne _ _ hax]⟩)
          · exact .inl (by simp [Mem.set, upd_ne _ _ hax, upd_ne _ _ hay]))
      | copy _ =>
        exact hch0.mono_ty (BlkTyLe.refl _) (fun a ha => by
          have hax : a ≠ x := fun e => hcl.2.1 (by subst e; exact ha)
          exact .inl (by simp [Mem.set, upd_ne _ _ hax]))
  | scope x body ih =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv hck hnv hh hr hch hhlS
    have ht := hiv.typedAt
    have hx : x ∈ S := hS x List.mem_cons_self
    have hSb : ∀ z ∈ body.ovars P, z ∈ S := fun z hz => hS z (List.mem_cons_of_mem _ hz)
    have h : Step P m (.scope x body.stmt) (.ok m' s') := h
    generalize hB : body.stmt = B at h
    cases h with
    | reap hs _ _ => simp [Stmt.src] at hs
    | scopeSkip hst hd =>
      obtain rfl := SK.stmt_skip hB
      have hch0 : ChanHl hl m := hch
      rcases scopeEnd_lowK (rv := rv) (hl := hl) hst hd hx hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := SK.stmt_skip hs2
      exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr',
        hch0.mono_ty (BlkTyLe.of_eq (Nat.le_refl _) rfl) (fun a _ => by
          by_cases hax : a = x
          · subst hax; exact .inr (.inl (by simp [Mem.remove]))
          · exact .inl (by simp [Mem.remove, upd_ne _ _ hax]))⟩
    | scopeIn hb =>
      subst hB
      rcases ih hb hwf hcl hSb hlt hcd hiv.scope hck hnv hh hr hch hhlS with
        hd | ⟨b2, hl2, rfl, hwf2, htk2, hcl2, hS2, hsub, hnew, hhlv, hhlS2, ops, st', ow', hlow, hrun, hr', hch'⟩
      · exact .inl (.scope _ hd)
      refine .inr ⟨.scope x b2, hl2, rfl, hwf2, htk2.scope _, hcl2,
        fun z hz => (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (hS2 z),
        hsub, hnew, hhlv, hhlS2, ops, st', ow', ?_, hrun, hr', hch'⟩
      intro _ p2 h2
      cases h2 with
      | scope ho' hn hb2 => rw [← List.append_assoc]; exact .scope ho' hn (hlow _ _ hb2)
      | scopeB ho' hn hb2 => rw [← List.append_assoc]; exact .scopeB ho' hn (hlow _ _ hb2)
      | scopeS hb2 => exact .scopeS (hlow _ _ hb2)
  | rbind x body ih =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv hck hnv hh hr hch hhlS
    have ht := hiv.typedAt
    have hx : x ∈ S := hS x List.mem_cons_self
    have hSb : ∀ z ∈ body.ovars P, z ∈ S := fun z hz => hS z (List.mem_cons_of_mem _ hz)
    have h : Step P m (.rbind x body.stmt) (.ok m' s') := h
    generalize hB : body.stmt = B at h
    cases h with
    | reap hs _ _ => simp [Stmt.src] at hs
    | rbindSkip hst =>
      obtain rfl := SK.stmt_skip hB
      have hch0 : ChanHl hl m := hch
      rcases rbindEnd_lowK (P := P) (rv := rv) (hl := hl) hst hx hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      have hch' : ChanHl hl (m.remove x) :=
        hch0.mono_ty (BlkTyLe.of_eq (Nat.le_refl _) rfl) (fun a _ => by
          by_cases hax : a = x
          · subst hax; exact .inr (.inl (by simp [Mem.remove]))
          · exact .inl (by simp [Mem.remove, upd_ne _ _ hax]))
      obtain rfl := SK.stmt_skip hs2
      exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr', hch'⟩
    | rbindIn hb =>
      subst hB
      rcases ih hb hwf hcl hSb hlt hcd hiv.rbind hck hnv hh hr hch hhlS with
        hd | ⟨b2, hl2, rfl, hwf2, htk2, hcl2, hS2, hsub, hnew, hhlv, hhlS2, ops, st', ow', hlow, hrun, hr', hch'⟩
      · exact .inl (.rbind _ hd)
      refine .inr ⟨.rbind x b2, hl2, rfl, hwf2, htk2.rbind _, hcl2,
        fun z hz => (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (hS2 z),
        hsub, hnew, hhlv, hhlS2, ops, st', ow', ?_, hrun, hr', hch'⟩
      intro _ p2 h2
      cases h2 with
      | rbind ho' hb2 => rw [← List.append_assoc]; exact .rbind ho' (hlow _ _ hb2)
      | rbindS hb2 => exact .rbindS (hlow _ _ hb2)
  | ite c a b =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    have hSa : ∀ x ∈ a.ovars P, x ∈ S := fun x hx => hS x (List.mem_append_left _ hx)
    have hSb : ∀ x ∈ b.ovars P, x ∈ S := fun x hx => hS x (List.mem_append_right _ hx)
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | iteT he hn =>
      refine .inr ⟨a, hl, rfl, SK.WF.of_noMid hwf.1, .of_noMid hwf.1, hcl.1, hSa, fun _ ha => ha, fun _ ha => .inl ha,
        fun v hv => List.mem_append_left _ hv, hhlS, [], st, ownMap,
        fun _ p2 h2 => .iteT (Expr.mayT_of_eval he hn) h2, rfl,
        (RelK.of_noMid hwf.1).mpr ((RelK.of_noMid (s := .ite c a b) hwf).mp hr),
        (RelChanHl.of_noMid hwf.1).mpr hch⟩
    | iteF he =>
      refine .inr ⟨b, hl, rfl, SK.WF.of_noMid hwf.2, .of_noMid hwf.2, hcl.2, hSb, fun _ ha => ha, fun _ ha => .inl ha,
        fun v hv => List.mem_append_right _ hv, hhlS, [], st, ownMap,
        fun _ p2 h2 => .iteF (Expr.mayF_of_eval he) h2, rfl,
        (RelK.of_noMid hwf.2).mpr ((RelK.of_noMid (s := .ite c a b) hwf).mp hr),
        (RelChanHl.of_noMid hwf.2).mpr hch⟩
  | «while» c body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | «while» =>
      refine .inr ⟨.ite c (.seq body (.while c body)) .skip, hl, rfl, ⟨⟨hwf, hwf⟩, trivial⟩, .of_noMid ⟨⟨hwf, hwf⟩, trivial⟩,
        ⟨⟨hcl.1, hcl, hcl.2⟩, trivial⟩, ?_, fun _ ha => ha, fun _ ha => .inl ha, ?_, hhlS,
        [], st, ownMap, ?_, rfl,
        (RelK.of_noMid (s := .ite c (.seq body (.while c body)) .skip) ⟨⟨hwf, hwf⟩, trivial⟩).mpr
          ((RelK.of_noMid (s := .while c body) hwf).mp hr),
        (RelChanHl.of_noMid (s := .ite c (.seq body (.while c body)) .skip) ⟨⟨hwf, hwf⟩, trivial⟩).mpr hch⟩
      · intro x hx
        rcases List.mem_append.mp hx with hx | hx
        · exact (List.mem_append.mp hx).elim (hS x) (hS x)
        · exact (List.not_mem_nil hx).elim
      · intro v hv
        simp only [SK.hlVars, List.append_nil, List.mem_append] at hv
        exact hv.elim id id
      · intro _ p2 h2
        cases h2 with
        | iteT _ h2 =>
          cases h2 with
          | seq hp hq => rw [List.nil_append]; exact .whileRound hp hq
          | seqX hp => exact .whileX hp
          | seqS hp => exact .whileS hp
        | iteF _ h2 => cases h2; exact .whileExit
        | stopIte => exact .stopWhile
  | letcall x f args rs k =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv _ _ _ hr hch hhlS
    have ht := hiv.typedAt
    have hch0 : ChanHl hl m := hch
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | letcall hf hxn hb =>
      rcases letcall_lowK (rv := rv) hP (.letcall hf hxn hb) hwf hcl hS hlt hcd hiv hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, hmid_eq, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain ⟨hxhl, ⟨fn0, hf0, _, _, hio_hl⟩, _, _, _, _⟩ := hcl
      obtain rfl := Option.some.inj (hf0.symm.trans hf)
      have mk_ch : ∀ {m1 : Mem}, BindParams m fn0.params args m.nv 0 m1 →
          ChanHl hl (callStart m m1 fn0 x) ∧
          MidCov (fun _ => false) hl x (callStart m m1 fn0 x) (callStart m m1 fn0 x) (callIn fn0 args m.nv x) := fun {m1} hb =>
        ⟨hch0.mono_ty (BlkTyLe.of_eq (by simp [callStart, BindParams.nid hb]) (by simp [callStart, BindParams.blk hb])) (fun a ha => by
          have hax : a ≠ x := fun e => hxhl (by subst e; exact ha)
          have halt : a < m.nv := hlt a (hhlS a ha)
          rw [callStart_st hax halt]
          by_cases has : a ∈ sinkArgs fn0.params args
          · have hown1 : ¬ Owns m1 a := bindParams_sink_not_owns hb halt has
            cases hsa : m1.st a with
            | none => exact .inr (.inl rfl)
            | some sl =>
              cases sl with
              | mk o ov =>
                cases ov with
                | none => exact .inr (.inr ⟨o, rfl⟩)
                | some w =>
                  cases o with
                  | true => exact (hown1 ⟨w, hsa⟩).elim
                  | false =>
                    obtain ⟨sl0, h0, hso, hval⟩ := bindParams_own hb halt hsa
                    exact .inl (by
                      cases sl0 with | mk o0 ov0 =>
                      simp at hso; subst hso
                      have := hval w rfl; subst this; exact h0.symm)
          · exact .inl (bindParams_keep hb halt (fun p hp hps he => has (he ▸ mem_sinkArgs hp hps)))),
         midCov_start hP ht hf hxn hb (fun y hy => hlt y (hhlS y hy))
          (fun y hy hm => by
            obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hm
            obtain ⟨t, htp⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
            have hpl : p < args.length := by
              have := (List.getElem?_eq_some_iff.mp htp).1
              rwa [BindParams.length_eq hb]
            exact hio_hl.2 p hp _ (by simp [List.getD, List.getElem?_eq_getElem hpl]) hy)
          (fun y hy hio => absurd hy (hio_hl.1 y (inoutArgs_sub_inoutArgsK (BindParams.len hb).symm hio)).2)⟩
      obtain ⟨hch', hmc_hl⟩ := mk_ch hb
      have h2_eq := hmid_eq fn0 hf hs2
      subst h2_eq
      exact .inr ⟨_, hl, rfl, hwf2, (fun _ _ _ hf => by cases hf; exact .inr .call), hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        fun _ hv => hv, hhlS, ops, st', ow', hlow, hrun, hr',
        ⟨hch', fun _ => BlkTyLe.refl _, hmc_hl⟩⟩
  | callc x c j σ zs rs k _ =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv _ _ _ hr hch hhlS
    have hch0 : ChanHl hl m := hch
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | @callc m1 _ _ _ _ _ _ _ fs te ms env cs f fn hc hfs hf hxn hb =>
      obtain ⟨hwf2, hcl2, hS2, ops, st', hlow, hrun, hr'⟩ :=
        callc_lowK (rv := rv) hP hcd hiv hwf hcl hS hlt hr hc hfs hf hxn hb
      obtain ⟨hxhl, ⟨sig, hσ, -, -, hioOwn⟩, -⟩ := hcl
      have hstart := callc_inout_start hP hcd hiv hc hfs hf hσ hxn hb
      have hch' : ChanHl hl (callStart (envMem m env) m1 fn x) :=
        hch0.mono_ty (BlkTyLe.of_eq (by simp [callStart, envMem, BindParams.nid hb])
          (by simp [callStart, envMem, BindParams.blk hb])) (fun a ha => by
          have hax : a ≠ x := fun e => hxhl (by subst e; exact ha)
          have hal : a < m.nv := hlt a (hhlS a ha)
          rw [callStart_st hax (Nat.lt_succ_of_lt hal)]
          by_cases has : a ∈ sinkArgs fn.params (m.nv :: zs ++ cs.map (·.1))
          · have hown1 : ¬ Owns m1 a := bindParams_sink_not_owns hb (Nat.lt_succ_of_lt hal) has
            cases hsa : m1.st a with
            | none => exact .inr (.inl rfl)
            | some sl =>
              cases sl with
              | mk o ov =>
                cases ov with
                | none => exact .inr (.inr ⟨o, rfl⟩)
                | some w =>
                  cases o with
                  | true => exact (hown1 ⟨w, hsa⟩).elim
                  | false =>
                    obtain ⟨sl0, h0, hso, hval⟩ := bindParams_own hb (Nat.lt_succ_of_lt hal) hsa
                    rw [envMem_st_lt hal] at h0
                    exact .inl (by
                      cases sl0 with | mk o0 ov0 =>
                      simp at hso; subst hso
                      have := hval w rfl; subst this; exact h0.symm)
          · exact .inl ((bindParams_keep hb (Nat.lt_succ_of_lt hal)
              (fun p hp hps he => has (he ▸ mem_sinkArgs hp hps))).trans (envMem_st_lt hal)))
      have hmc : MidCov (fun _ => false) hl x (callStart (envMem m env) m1 fn x)
          (callStart (envMem m env) m1 fn x) (callIn fn (m.nv :: (zs ++ cs.map (·.1))) (m.nv + 1) x) :=
        callc_midCall_start (body_src hP hf) (fun y hy => hlt y (hhlS y hy))
          (by show m.nv + 1 ≤ m.nv + 1 + fn.nvars; omega)
          (fun y hy _ hv => by
            obtain ⟨_, T, hT, hk⟩ := hstart y (hlt y (hhlS y hy)) hv
            exact ⟨T, hT, .inr (hk.resolve_left (fun h => (hioOwn y h).2 hy))⟩)
          (callc_thruBk hcd hiv.typedAt hc hfs hf)
      exact .inr ⟨SK.callcMid m m1 env fn x (zs ++ cs.map (·.1)) k, hl, rfl, hwf2, (fun _ _ _ hf => by cases hf; exact .inr .callc), hcl2, hS2,
        fun _ ha => ha, fun _ ha => .inl ha, fun _ hv => hv, hhlS, ops, st', ownMap, hlow, hrun, hr',
        ⟨hch', fun _ => BlkTyLe.refl _, hmc⟩⟩
  | wrapEnd hd rb b ih =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv hck hnv hh hr hch hhlS
    have hr0 : RelK P own S R b m st ownMap := hr
    have hch0 : RelChanHl hl b m := hch
    -- the wrapper's closing leaves the plain frame relation at a skip body
    have plain : b = .skip → FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m ∧
        ChanHl hl m := by
      rintro rfl
      have h3 : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := by
        simpa [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?] using hr0
      exact ⟨h3.1, h3.2.1, h3.2.2, by simpa [RelChanHl, SK.call?, SK.dt?, SK.cn?, SK.de?] using hch0⟩
    cases rb with
    | some p =>
      have h' : Step P m (.frozen hd [] (.rbind p b.stmt)) (.ok m' s') := h
      have hiv' : InvAt P m (.frozen hd [] (.rbind p b.stmt)) := hiv
      have hck' : CatchOK m b.stmt := hck
      generalize hB : b.stmt = B at h' hiv' hck'
      cases h' with
      | frozenIn hs =>
        cases hs with
        | rbindIn hb =>
          subst hB
          rcases ih hb hwf hcl.2 hS hlt hcd hiv'.frozen.rbind hck' hnv hh hr0 hch0 hhlS with
            hd' | ⟨b2, hl2, rfl, hwf2, htk2, hcl2, hS2, hsub, hnew, hhlv, hhlS2, ops, st', ow', hlow, hrun, hr', hch'⟩
          · exact .inl (.frozen _ _ (.rbind _ hd'))
          · exact .inr ⟨.wrapEnd hd (some p) b2, hl2, rfl, hwf2, htk2.wrapS _ _, ⟨hcl.1, hcl2⟩, hS2, hsub, hnew, hhlv,
              hhlS2, ops, st', ow', fun o p2 h2 => (by cases h2 with | wrapEnd hq => exact .wrapEnd (hlow o p2 hq)),
              hrun, hr', hch'⟩
        | rbindSkip hp =>
          obtain rfl := SK.stmt_skip hB
          obtain ⟨hrM, hjM, hoM, hcM⟩ := plain rfl
          have hpS : p ∉ S := hcl.1 p rfl
          have hphl : p ∉ hl := fun h => hpS (hhlS p h)
          refine .inr ⟨.wrapEnd hd none .skip, hl, rfl, trivial, .of_none rfl, ⟨(fun _ h => nomatch h), trivial⟩,
            (fun _ h => nomatch h), fun _ ha => ha, fun _ ha => .inl ha, (fun _ h => nomatch h), hhlS,
            [], st, ownMap, fun o p2 h2 => (by cases h2 with | wrapEnd hq => exact .wrapEnd hq), rfl, ?_, ?_⟩
          · simp only [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?]
            exact ⟨hrM.remove hpS, hjM.remove hpS, hoM.remove'⟩
          · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?, SK.de?]
            exact hcM.remove hphl
        | reap hs => simp [Stmt.src] at hs
      | reap hs => simp [Stmt.src] at hs
    | none =>
      have h' : Step P m (.frozen hd [] b.stmt) (.ok m' s') := h
      have hiv' : InvAt P m (.frozen hd [] b.stmt) := hiv
      have hck' : CatchOK m b.stmt := hck
      generalize hB : b.stmt = B at h' hiv' hck'
      cases h' with
      | frozenIn hb =>
        subst hB
        rcases ih hb hwf hcl.2 hS hlt hcd hiv'.frozen hck' hnv hh hr0 hch0 hhlS with
          hd' | ⟨b2, hl2, rfl, hwf2, htk2, hcl2, hS2, hsub, hnew, hhlv, hhlS2, ops, st', ow', hlow, hrun, hr', hch'⟩
        · exact .inl (.frozen _ _ hd')
        · exact .inr ⟨.wrapEnd hd none b2, hl2, rfl, hwf2, htk2.wrapN _, ⟨hcl.1, hcl2⟩, hS2, hsub, hnew, hhlv,
            hhlS2, ops, st', ow', fun o p2 h2 => (by cases h2 with | wrapEnd hq => exact .wrapEnd (hlow o p2 hq)),
            hrun, hr', hch'⟩
      | frozenSkip =>
        obtain rfl := SK.stmt_skip hB
        obtain ⟨hrM, hjM, hoM, hcM⟩ := plain rfl
        refine .inr ⟨.skip, hl, rfl, trivial, .of_none rfl, trivial, (fun _ h => nomatch h), fun _ ha => ha,
          fun _ ha => .inl ha, (fun _ h => nomatch h), hhlS, [], st, ownMap,
          fun o p2 h2 => (by cases h2 with | skip => exact .wrapEnd .skip), rfl, ?_, ?_⟩
        · simp only [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?]; exact ⟨hrM, hjM, hoM⟩
        · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?, SK.de?]; exact hcM
      | reap hs => simp [Stmt.src] at hs
  | mid x fn M w c k =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv hck hnv hh hr hch hhlS
    have ht := hiv.typedAt
    obtain ⟨hchM, hbtM, hmc_hl⟩ : ChanHl hl M ∧ (hl ≠ [] → BlkTyLe M m) ∧ MidCov (fun _ => false) hl x M m c := hch
    have hbtM' : hl ≠ [] → BlkTyLe M m' := fun hne => (hbtM hne).trans (Step.blkTyLe h)
    rcases mid_lowK hP hrv h hwf hcl hS hlt hcd ht hck hnv hh hr with
      hd | ⟨s2, hs2, hwf2, hcl2, hS2, hs2_eq, ops, st', ow', hlow, hrun, hr'⟩
    · exact .inl hd
    obtain ⟨_, _, _, _, _, _, hfc, _, _, _⟩ := hr
    obtain ⟨c'', he, hstc, htc, hckc⟩ := mid_inner_step h hfc ht hck
    have hmc_hl' : MidCov (fun _ => false) hl x M m' c'' := fun a ha hax => by
      obtain ⟨hco, hyn, hly⟩ := hmc_hl a ha hax
      obtain ⟨hc', hy'⟩ := Step.covA (any := false) hP hstc hcd htc hckc hyn hly hco
      exact ⟨hc', hy', Nat.lt_of_lt_of_le hly hnv⟩
    rcases hs2_eq with rfl | ⟨c', rfl⟩
    · have hc''_skip : c'' = .skip := by
        rw [he, SK.retOf_stmt] at hs2
        have := (Stmt.scope.injEq ..).mp hs2
        have := (Stmt.seq.injEq ..).mp this.2
        exact (callWrap_inj this.1).symm
      subst hc''_skip
      have hch' : ChanHl hl m' := by
        cases hl with
        | nil => exact ChanHl.nil _
        | cons _ _ =>
          exact hchM.mono_ty (hbtM' (List.cons_ne_nil _ _)) (fun a ha =>
            .inl (hchM.eq_of_ko ha (hmc_hl' a ha (fun e => hcl.2.1 (by subst e; exact ha))).1))
      exact .inr ⟨.scope x (.seq (SK.retOf w) k), hl, hs2, hwf2, .of_none (by cases w <;> rfl), hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        fun v hv => by simpa [SK.hlVars, SK.retOf_hlVars] using hv, hhlS, ops, st', ow', hlow, hrun, hr',
        (RelChanHl.retOf hwf.2).mpr hch'⟩
    · have hc''_eq : c'' = c' := by
        rw [he] at hs2; dsimp [SK.stmt] at hs2
        have := (Stmt.scope.injEq ..).mp hs2
        have := (Stmt.seq.injEq ..).mp this.2
        exact (callWrap_inj this.1).symm
      subst hc''_eq
      exact .inr ⟨.mid x fn M w c'' k, hl, hs2, hwf2, (fun _ _ _ hf => by cases hf; exact .inl ⟨_, rfl, hstc⟩), hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        fun _ hv => hv, hhlS, ops, st', ow', hlow, hrun, hr', ⟨hchM, hbtM', hmc_hl'⟩⟩
  | dtor M c k =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv hck hnv hh hr hch hhlS
    have ht := hiv.typedAt
    obtain ⟨hchM, hbtM⟩ : ChanHl hl M ∧ (hl ≠ [] → BlkTyLe M m) := hch
    have hbtM' : hl ≠ [] → BlkTyLe M m' := fun hne => (hbtM hne).trans (Step.blkTyLe h)
    simp only [RelK, SK.call?, SK.dt?] at hr
    obtain ⟨hrM, hjM, hdt, hfc, hoM⟩ := hr
    have h : Step P m (.seq c k.stmt) (.ok m' s') := h
    have ht : TypedAt P m (.seq c k.stmt) := ht
    have hck : CatchOK m (.seq c k.stmt) := hck
    obtain ⟨c', rfl, hstc⟩ := dtor_step h hfc
    have hdt' : DtRun S M m' c' := fun y hy => by
      obtain ⟨hco, hyn, hly⟩ := hdt y hy
      obtain ⟨hc', hy'⟩ := Step.covA (any := false) hP hstc hcd ht.seq hck hyn hly hco
      exact ⟨hc', hy', Nat.lt_of_lt_of_le hly hnv⟩
    rcases hfc.step hstc with hc' | rfl | hu
    · refine .inr ⟨.dtor M c' k, hl, rfl, ⟨hc'.src, Step.exitFree hstc rfl hwf.2.1, hwf.2.2⟩, (fun _ _ _ hf => by cases hf; exact .inl ⟨_, rfl, hstc⟩),
        hcl, hS, fun _ ha => ha, fun _ ha => .inl ha, fun _ hv => hv, hhlS, [], st, ownMap,
        fun _ p2 h2 => by cases h2 with | dtor hq => exact .dtor hq, rfl, ?_, ⟨hchM, hbtM'⟩⟩
      simp only [RelK, SK.call?, SK.dt?]
      exact ⟨hrM, hjM, hdt', hc', hoM⟩
    · obtain ⟨ow', hr', hj'⟩ := close_ko hrM hjM (fun y hy => (hdt' y hy).1) hh
      have hch' : ChanHl hl m' := by
        cases hl with
        | nil => exact ChanHl.nil _
        | cons _ _ =>
          exact hchM.mono_ty (hbtM' (List.cons_ne_nil _ _)) (fun a ha =>
            .inl (hchM.eq_of_ko ha (hdt' a (hhlS a ha)).1))
      refine .inr ⟨.seq .skip k, hl, rfl, ⟨trivial, hwf.2.2⟩, .of_none rfl, ⟨trivial, hcl, fun _ hv => by cases hv⟩,
        fun y hy => hS y hy, fun _ ha => ha, fun _ ha => .inl ha, fun _ hv => hv, hhlS,
        [], st, ow', fun _ p2 h2 => ?_, rfl,
        (RelK.of_noMid (s := .seq .skip k) ⟨trivial, hwf.2.2⟩).mpr ⟨hr', hj', hoM.ko (fun y hy => (hdt' y hy).1)⟩,
        (RelChanHl.of_noMid (s := .seq .skip k) ⟨trivial, hwf.2.2⟩).mpr hch'⟩
      cases h2 with
      | seq h1 hq => cases h1; exact .dtor hq
      | seqX h1 => cases h1
      | seqS h1 => cases h1
    · exact .inl (.seqL _ (.reap hfc hstc (fun y hy => (hdt y hy).2.1) hu))
  | block body ih =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv hck hnv hh hr hch hhlS
    have ht := hiv.typedAt
    have hSb : ∀ z ∈ body.ovars P, z ∈ S := hS
    have h : Step P m (.block body.stmt) (.ok m' s') := h
    generalize hB : body.stmt = B at h
    cases h with
    | reap hs hk _ =>
      subst hB
      exact reap_lowK_hl (s := .block body) hwf hs hcl hS hlt hr hch hhlS hk
    | blockIn hb =>
      subst hB
      rcases ih hb hwf hcl hSb hlt hcd hiv.block hck hnv hh hr hch hhlS with
        hd | ⟨b2, hl2, rfl, hwf2, htk2, hcl2, hS2, hsub, hnew, hhlv, hhlS2, ops, st', ow', hlow, hrun, hr', hch'⟩
      · exact .inl (.block hd)
      refine .inr ⟨.block b2, hl2, rfl, hwf2, htk2.block, hcl2, hS2, hsub, hnew, hhlv, hhlS2,
        ops, st', ow', ?_, hrun, hr', hch'⟩
      intro _ p2 h2
      cases h2 with
      | block hp => exact .block (hlow _ _ hp)
      | blockX0 hp => exact .blockX0 (hlow _ _ hp)
      | blockX hp => exact .blockX (hlow _ _ hp)
      | blockS hp => exact .blockS (hlow _ _ hp)
    | blockSkip =>
      obtain rfl := SK.stmt_skip hB
      exact .inr ⟨.skip, hl, rfl, trivial, .of_none rfl, trivial, fun _ h => (List.not_mem_nil h).elim,
        fun _ ha => ha, fun _ ha => .inl ha, (fun _ hv => by cases hv), hhlS, [], st, ownMap,
        (fun _ p2 h2 => by cases h2; exact .block .skip), rfl, hr, hch⟩
    | blockExit hx =>
      subst hB
      rcases blockExit_lowK (body := body) (rv := rv) (hl := hl) hwf hcl hS hx hr with
        hd | ⟨s2, hs2, hnm2, hhl2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain ⟨_, _, _, _, _, _, hq, hd0, hcn0, hde0, _⟩ :=
        SK.exitAt (P := P) (own := own) (rv := rv) (S := S) (R := R) (hl := hl) body hwf hcl hx
      have hch0 : ChanHl hl m := by
        simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?, SK.de?, hq, hd0, hcn0, hde0] at hch; exact hch
      exact .inr ⟨s2, hl, hs2, SK.WF.of_noMid hnm2, .of_noMid hnm2, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun v hv => by rw [hhl2] at hv; cases hv),
        hhlS, ops, st', ow', hlow, hrun, hr', (RelChanHl.of_noMid hnm2).mpr hch0⟩
  | exit =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
  | assignExpr x e =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    have hch0 : ChanHl hl m := hch
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | assign h1 hev hsl hd =>
      rcases assignExpr_lowK (rv := rv) (.assign h1 hev hsl hd) hwf hcl hS hlt hr with
        hd' | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd'
      obtain rfl := SK.stmt_skip hs2
      cases hev with
      | expr he =>
        exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
          (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr',
          hch0.mono_ty (BlkTyLe.of_eq (Nat.le_refl _) rfl) (fun a ha => .inl (by
            have hax : a ≠ x := fun e => hcl.2 (by subst e; exact ha)
            simp [Mem.set, upd_ne _ _ hax]))⟩
  | assignVar x y =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    have hch0 : ChanHl hl m := hch
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | assign h1 hev hsl hd =>
      rcases assignVar_lowK (rv := rv) (.assign h1 hev hsl hd) hwf hcl hS hlt hr with
        hd' | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd'
      obtain rfl := SK.stmt_skip hs2
      refine .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr', ?_⟩
      cases hev with
      | moveOwn _ =>
        exact hch0.mono_ty (BlkTyLe.of_eq (Nat.le_refl _) rfl) (fun a ha => by
          have hax : a ≠ x := fun e => hcl.2.2 (by subst e; exact ha)
          by_cases hay : a = y
          · subst hay; exact .inr (.inr ⟨true, by simp [Mem.set, upd_ne _ _ hax]⟩)
          · exact .inl (by simp [Mem.set, upd_ne _ _ hax, upd_ne _ _ hay]))
      | copy _ =>
        exact hch0.mono_ty (BlkTyLe.of_eq (Nat.le_refl _) rfl) (fun a ha => by
          have hax : a ≠ x := fun e => hcl.2.2 (by subst e; exact ha)
          exact .inl (by simp [Mem.set, upd_ne _ _ hax]))
  | loop body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | loop =>
      refine .inr ⟨.seq body (.loop body), hl, rfl, ⟨SK.WF.of_noMid hwf, hwf⟩, .of_noMid ⟨hwf, hwf⟩,
        ⟨hcl.1, hcl, hcl.2⟩, fun z hz => hS z ((List.mem_append.mp hz).elim id id),
        fun _ ha => ha, fun _ ha => .inl ha,
        fun v hv => (List.mem_append.mp hv).elim id id, hhlS, [], st, ownMap, ?_, rfl,
        (RelK.of_noMid (s := .seq body (.loop body)) ⟨hwf, hwf⟩).mpr
          ((RelK.of_noMid (s := .loop body) hwf).mp hr),
        (RelChanHl.of_noMid (s := .seq body (.loop body)) ⟨hwf, hwf⟩).mpr hch⟩
      intro _ p2 h2
      cases h2 with
      | seq hp hq => rw [List.nil_append]; exact .loopRound hp hq
      | seqX hp => exact .loopX hp
      | seqS hp => exact .loopS hp
  | push x y =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ hh hr hch hhlS
    have hch0 : ChanHl hl m := hch
    have hbt : BlkTyLe m m' := Step.blkTyLe h
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | push htk hx h1 h2 =>
      rcases push_lowK (rv := rv) (.push htk hx h1 h2) hwf hcl hS hlt hh hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := SK.stmt_skip hs2
      exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr',
        hch0.mono_ty hbt (fun a ha => by
          by_cases hax : a = x
          · subst hax
            have h0 := (hch0 a ha).1 _ (by
              cases htk with
              | bor _ _ => exact hx
              | own _ =>
                by_cases hxy : a = y
                · subst hxy; simp [Mem.set, A2.upd] at hx
                · simpa [Mem.set, upd_ne _ _ hxy] using hx)
            simp [Val.ids] at h0
          · cases htk with
            | bor _ _ => exact .inl (by simp [Mem.set, upd_ne _ _ hax])
            | own _ =>
              by_cases hay : a = y
              · subst hay; exact .inr (.inr ⟨true, by simp [Mem.set, upd_ne _ _ hax]⟩)
              · exact .inl (by simp [Mem.set, upd_ne _ _ hax, upd_ne _ _ hay]))⟩
    | pushRealloc htk hx h1 h2 =>
      rcases push_lowK (rv := rv) (.pushRealloc htk hx h1 h2) hwf hcl hS hlt hh hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := SK.stmt_skip hs2
      exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr',
        hch0.mono_ty hbt (fun a ha => by
          by_cases hax : a = x
          · subst hax
            have h0 := (hch0 a ha).1 _ (by
              cases htk with
              | bor _ _ => exact hx
              | own _ =>
                by_cases hxy : a = y
                · subst hxy; simp [Mem.set, A2.upd] at hx
                · simpa [Mem.set, upd_ne _ _ hxy] using hx)
            simp [Val.ids] at h0
          · cases htk with
            | bor _ _ => exact .inl (by simp [Mem.set, upd_ne _ _ hax])
            | own _ =>
              by_cases hay : a = y
              · subst hay; exact .inr (.inr ⟨true, by simp [Mem.set, upd_ne _ _ hax]⟩)
              · exact .inl (by simp [Mem.set, upd_ne _ _ hax, upd_ne _ _ hay]))⟩
  | free x r =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    have hch0 : ChanHl hl m := hch
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | free hxv hf =>
      rcases free_lowK (rv := rv) (.free hxv hf) hwf hcl hS hlt hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := SK.stmt_skip hs2
      exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr',
        hch0.mono_ty (BlkTyLe.of_eq (Nat.le_refl _) rfl) (fun a _ => by
          by_cases hax : a = x
          · subst hax; exact .inr (.inr ⟨true, by simp [Mem.set]⟩)
          · exact .inl (by simp [Mem.set, upd_ne _ _ hax]))⟩
  | edit b x e =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ hh hr hch hhlS
    have hch0 : ChanHl hl m := hch
    have hbt : BlkTyLe m m' := Step.blkTyLe h
    have edit_hl_tk : ∀ {m1 m2 : Mem} {y r : Var} {v T T' : Val} {t : Ty} {c d : Nat} {es : List Val},
        TakeVal m y v m1 → NodeOf m1 x r T t c d es →
        BlkTyLe m m2 → (∀ a, m2.st a = (m1.set r ⟨true, some T'⟩).st a) →
        ChanHl hl m2 := by
      intro m1 m2 y r v T T' t c d es htk hn hbl hst
      exact hch0.mono_ty hbl (fun a ha => by
        rw [hst a]
        by_cases har : a = r
        · subst har
          have h0 := (hch0 a ha).1 _ (by
            cases htk with
            | bor _ _ => exact hn.2.2.1
            | own _ =>
              by_cases hry : a = y
              · subst hry; have hbad := hn.2.2.1; simp [Mem.set, A2.upd] at hbad
              · simpa [Mem.set, upd_ne _ _ hry] using hn.2.2.1)
          exact absurd h0 (NodeOf.ids_ne_nil hn)
        · cases htk with
          | bor _ _ => exact .inl (by simp [Mem.set, upd_ne _ _ har])
          | own _ =>
            by_cases hay : a = y
            · subst hay; exact .inr (.inr ⟨true, by simp [Mem.set, upd_ne _ _ har]⟩)
            · exact .inl (by simp [Mem.set, upd_ne _ _ har, upd_ne _ _ hay]))
    have edit_hl_notk : ∀ {m2 : Mem} {r : Var} {T T' : Val} {t : Ty} {c d : Nat} {es : List Val},
        NodeOf m x r T t c d es →
        BlkTyLe m m2 → (∀ a, m2.st a = (m.set r ⟨true, some T'⟩).st a) →
        ChanHl hl m2 := by
      intro m2 r T T' t c d es hn hbl hst
      exact hch0.mono_ty hbl (fun a ha => by
        rw [hst a]
        by_cases har : a = r
        · subst har; exact absurd ((hch0 a ha).1 _ hn.2.2.1) (NodeOf.ids_ne_nil hn)
        · exact .inl (by simp [Mem.set, upd_ne _ _ har]))
    have edit_hl_oob : ∀ {m1 m2 : Mem} {y : Var} {v : Val},
        TakeVal m y v m1 → BlkTyLe m m2 → (∀ a, m2.st a = m1.st a) →
        ChanHl hl m2 := by
      intro m1 m2 y v htk hbl hst
      exact hch0.mono_ty hbl (fun a _ => by
        rw [hst a]
        cases htk with
        | bor _ _ => exact .inl rfl
        | own _ =>
          by_cases hay : a = y
          · subst hay; exact .inr (.inr ⟨true, by simp [Mem.set]⟩)
          · exact .inl (by simp [Mem.set, upd_ne _ _ hay]))
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk
    | editPush htk hn h1 =>
      rcases edit_lowK (rv := rv) (.editPush htk hn h1) hwf hcl hS hlt hh hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := SK.stmt_skip hs2
      exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr',
        edit_hl_tk htk hn hbt (fun _ => rfl)⟩
    | editPushRealloc htk hn h1 =>
      rcases edit_lowK (rv := rv) (.editPushRealloc htk hn h1) hwf hcl hS hlt hh hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := SK.stmt_skip hs2
      exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr',
        edit_hl_tk htk hn hbt (fun _ => rfl)⟩
    | editTrunc h1 hn h2 h3 =>
      rcases edit_lowK (rv := rv) (.editTrunc h1 hn h2 h3) hwf hcl hS hlt hh hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := SK.stmt_skip hs2
      exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr',
        edit_hl_notk hn hbt (fun _ => rfl)⟩
    | editSet h1 h2 htk hn h3 h4 =>
      rcases edit_lowK (rv := rv) (.editSet h1 h2 htk hn h3 h4) hwf hcl hS hlt hh hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := SK.stmt_skip hs2
      exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr',
        edit_hl_tk htk hn hbt (fun _ => rfl)⟩
    | editSetOOB h1 htk hn h2 h3 =>
      rcases edit_lowK (rv := rv) (.editSetOOB h1 htk hn h2 h3) hwf hcl hS hlt hh hr with
        hd | ⟨s2, hs2, hwf2, hcl2, hS2, ops, st', ow', hlow, hrun, hr'⟩
      · exact .inl hd
      obtain rfl := SK.stmt_skip hs2
      exact .inr ⟨.skip, hl, rfl, hwf2, .of_none rfl, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, ops, st', ow', hlow, hrun, hr',
        edit_hl_oob htk hbt (fun _ => rfl)⟩
  | letChanNew q k p x el body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    rcases letChanNew_lowK (rv := rv) h hwf hcl hS hlt hr hch hhlS with
      hd | ⟨s2, hs2, hwf2, htk2, hcl2, hS2, hhlv, ops, st', ow', hlow, hrun, hr', hch'⟩
    · exact .inl hd
    exact .inr ⟨s2, hl, hs2, hwf2, htk2 _, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha, hhlv, hhlS,
      ops, st', ow', hlow, hrun, hr', hch'⟩
  | chanNewMid stg q k p x el M c body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv hck hnv hh hr hch hhlS
    have ht := hiv.typedAt
    have hxS : x ∈ S := hS x (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self)))
    rcases chanNewMid_lowK hP h hwf hcl hS hlt hcd ht hck hnv hh hr hch hhlS with
      hd | ⟨s2, hl2, hs2, hwf2, hty2, hcl2, hS2, hhl_or, hhlv, ops, st', ow', hlow, hrun, hr', hch'⟩
    · exact .inl hd
    have htk2 : Took P m (SK.chanNewMid stg q k p x el M c body) m' s2 := by
      rcases hty2 with hn2 | ⟨_, _, rfl⟩
      · exact .of_noMid hn2
      · exact fun _ _ _ hf => by cases hf; exact .inl ⟨_, rfl, hs2 ▸ h⟩
    have hsub : ∀ a ∈ hl, a ∈ hl2 := by
      rcases hhl_or with rfl | ⟨_, rfl⟩
      · exact fun _ ha => ha
      · exact fun _ ha => List.mem_cons_of_mem _ ha
    have hnew : ∀ a ∈ hl2, a ∈ hl ∨ a ∈ (SK.chanNewMid stg q k p x el M c body).hlVars := by
      rcases hhl_or with rfl | ⟨hel, rfl⟩
      · exact fun _ ha => .inl ha
      · intro a ha
        rcases List.mem_cons.mp ha with rfl | ha
        · exact .inr (by simp [SK.hlVars, hel])
        · exact .inl ha
    have hhlS2 : ∀ a ∈ hl2, a ∈ S := by
      rcases hhl_or with rfl | ⟨_, rfl⟩
      · exact hhlS
      · intro a ha; rcases List.mem_cons.mp ha with rfl | ha; exact hxS; exact hhlS a ha
    exact .inr ⟨s2, hl2, hs2, hwf2, htk2, hcl2, hS2, hsub, hnew, hhlv, hhlS2, ops, st', ow', hlow, hrun, hr', hch'⟩
  | letChanSend x a y body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    rcases letChanSend_lowK (rv := rv) h hwf hcl hS hlt hr hch hhlS with
      hd | ⟨s2, hs2, hwf2, htk2, hcl2, hS2, hhlv, ops, st', ow', hlow, hrun, hr', hch'⟩
    · exact .inl hd
    exact .inr ⟨s2, hl, hs2, hwf2, htk2 _, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha, hhlv, hhlS,
      ops, st', ow', hlow, hrun, hr', hch'⟩
  | letChanRecv x w a body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ hiv _ _ _ hr hch hhlS
    have ht := hiv.typedAt
    rcases letChanRecv_lowK (rv := rv) h hwf hcl hS hlt ht hr hch hhlS with
      hd | ⟨s2, hs2, hwf2, htk2, hcl2, hS2, hhlv, ops, st', ow', hlow, hrun, hr', hch'⟩
    · exact .inl hd
    exact .inr ⟨s2, hl, hs2, hwf2, htk2 _, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha, hhlv, hhlS,
      ops, st', ow', hlow, hrun, hr', hch'⟩
  | letChanClose x a body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    rcases letChanClose_lowK (rv := rv) h hwf hcl hS hlt hr hch hhlS with
      hd | ⟨s2, hs2, hwf2, htk2, hcl2, hS2, hhlv, ops, st', ow', hlow, hrun, hr', hch'⟩
    · exact .inl hd
    exact .inr ⟨s2, hl, hs2, hwf2, htk2 _, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha, hhlv, hhlS,
      ops, st', ow', hlow, hrun, hr', hch'⟩
  | letdMake x f mk body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ hiv _ _ _ hr hch hhlS
    have ht := hiv.typedAt
    rcases letdMake_lowK (rv := rv) h hwf hcl hS hlt ht hr hch with
      hd | ⟨s2, hs2, hwf2, htk2, hcl2, hS2, hhlv, ops, st', ow', hlow, hrun, hr', hch'⟩
    · exact .inl hd
    exact .inr ⟨s2, hl, hs2, hwf2, htk2 _, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha, hhlv, hhlS,
      ops, st', ow', hlow, hrun, hr', hch'⟩
  | letdVar x f y body =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ hiv _ _ _ hr hch hhlS
    have ht := hiv.typedAt
    rcases letdVar_lowK (rv := rv) h hwf hcl hS hlt ht hr hch with
      hd | ⟨s2, hs2, hwf2, htk2, hcl2, hS2, hhlv, ops, st', ow', hlow, hrun, hr', hch'⟩
    · exact .inl hd
    exact .inr ⟨s2, hl, hs2, hwf2, htk2 _, hcl2, hS2, fun _ ha => ha, fun _ ha => .inl ha, hhlv, hhlS,
      ops, st', ow', hlow, hrun, hr', hch'⟩
  | scopeD x f body ih =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv hck hnv hh hr hch hhlS
    have ht := hiv.typedAt
    have hx : x ∈ S := hS x List.mem_cons_self
    have hSb : ∀ z ∈ body.ovars P, z ∈ S := fun z hz => hS z (List.mem_cons_of_mem _ hz)
    have h : Step P m (.scopeD x f body.stmt) (.ok m' s') := h
    generalize hB : body.stmt = B at h
    cases h with
    | reap hs _ _ => simp [Stmt.src] at hs
    | scopeDIn hb =>
      subst hB
      rcases ih hb hwf hcl hSb hlt hcd hiv.scopeD hck hnv hh hr hch hhlS with
        hd | ⟨b2, hl2, rfl, hwf2, htk2, hcl2, hS2, hsub, hnew, hhlv, hhlS2, ops, st', ow', hlow, hrun, hr', hch'⟩
      · exact .inl (.scopeD x f hd)
      refine .inr ⟨.scopeD x f b2, hl2, rfl, hwf2, htk2.scopeD _ _, hcl2,
        fun z hz => (List.mem_cons.mp hz).elim (fun e => e ▸ hx) (hS2 z),
        hsub, hnew, hhlv, hhlS2, ops, st', ow', ?_, hrun, hr', hch'⟩
      intro _ p2 h2
      cases h2 with
      | scopeD hn hb2 => rw [← List.append_assoc]; exact .scopeD hn (hlow _ _ hb2)
      | scopeDS hb2 => exact .scopeDS (hlow _ _ hb2)
    | scopeDMoved hst =>
      obtain rfl := SK.stmt_skip hB
      obtain ⟨hrM, hjM, hoM⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
      have hch0 : ChanHl hl m := hch
      obtain ⟨st', ow', hrun, hr', hj', ho'⟩ := close_dtorEnd hrM hjM hoM hx
        (by rw [hst]; simp) (by simp [Mem.remove, A2.upd])
        (fun y _ hyx => .inl (by simp [Mem.remove, upd_ne _ _ hyx])) hh
      have hch' : ChanHl hl (m.remove x) :=
        hch0.mono_ty (BlkTyLe.of_eq (Nat.le_refl _) rfl) (fun a _ => by
          by_cases hax : a = x
          · subst hax; exact .inr (.inl (by simp [Mem.remove, A2.upd]))
          · exact .inl (by simp [Mem.remove, upd_ne _ _ hax]))
      exact .inr ⟨.skip, hl, rfl, trivial, .of_none rfl, trivial, fun _ h => (List.not_mem_nil h).elim,
        fun _ ha => ha, fun _ ha => .inl ha, (fun _ hv => by cases hv), hhlS,
        endOps own x, st', ow',
        fun _ p2 h2 => by cases h2; simpa using LowK.scopeD (x := x) (f := f) (o := .fin) (by simp) .skip,
        hrun, ⟨hr', hj', ho'⟩, hch'⟩
    | scopeDEnd hst _ =>
      obtain rfl := SK.stmt_skip hB
      obtain ⟨hrM, hjM, hoM⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
      have hch0 : ChanHl hl m := hch
      refine .inr ⟨.dtorEnd x m (.scope (.letcall m.nv f [x] .skip)), hl, rfl, rfl, .ends, trivial,
        fun _ h => (List.not_mem_nil h).elim, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, [], st, ownMap,
        fun _ p2 h2 => by cases h2; simpa using LowK.scopeD (x := x) (f := f) (o := .fin) (by simp) .skip,
        rfl, ?_, ?_⟩
      · simp only [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?]
        refine ⟨hrM, hjM, fun y hy hyx => ?_, hoM, hx, by rw [hst]; simp⟩
        refine ⟨.inl rfl, ?_, Nat.lt_succ_of_lt (hlt y hy)⟩
        simp [DtorC.stmt, Stmt.nmx, hyx, Nat.ne_of_lt (hlt y hy)]
      · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?, SK.de?]
        exact ⟨hch0, fun _ => BlkTyLe.of_eq (Nat.le_refl _) rfl⟩
    | scopeDDrain hst =>
      obtain rfl := SK.stmt_skip hB
      obtain ⟨hrM, hjM, hoM⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
      have hch0 : ChanHl hl m := hch
      refine .inr ⟨.dtorEnd x m (.scopeD f (.letd m.nv f (.remove x (.lit 0)) .skip)), hl, rfl, rfl, .ends, trivial,
        fun _ h => (List.not_mem_nil h).elim, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, [], st, ownMap,
        fun _ p2 h2 => by cases h2; simpa using LowK.scopeD (x := x) (f := f) (o := .fin) (by simp) .skip,
        rfl, ?_, ?_⟩
      · simp only [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?]
        refine ⟨hrM, hjM, fun y hy hyx => ?_, hoM, hx, by rw [hst]; simp⟩
        refine ⟨.inl rfl, ?_, Nat.lt_succ_of_lt (hlt y hy)⟩
        simp [DtorC.stmt, Stmt.nmx, Rhs.vars, Expr.vars, hyx, Nat.ne_of_lt (hlt y hy)]
      · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?, SK.de?]
        exact ⟨hch0, fun _ => BlkTyLe.of_eq (Nat.le_refl _) rfl⟩
    | scopeDEmpty hst =>
      obtain rfl := SK.stmt_skip hB
      obtain ⟨hrM, hjM, hoM⟩ : FrameRelR S R m st ownMap ∧ JReg own S m st ∧ OwnAgree own S m := hr
      have hch0 : ChanHl hl m := hch
      refine .inr ⟨.dtorEnd x m (.scope .skip), hl, rfl, rfl, .ends, trivial,
        fun _ h => (List.not_mem_nil h).elim, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, [], st, ownMap,
        fun _ p2 h2 => by cases h2; simpa using LowK.scopeD (x := x) (f := f) (o := .fin) (by simp) .skip,
        rfl, ?_, ?_⟩
      · simp only [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?]
        refine ⟨hrM, hjM, fun y hy hyx => ?_, hoM, hx, by rw [hst]; simp⟩
        exact ⟨.inl rfl, by simp [DtorC.stmt, Stmt.nmx, hyx], hlt y hy⟩
      · simp only [RelChanHl, SK.call?, SK.dt?, SK.cn?, SK.de?]
        exact ⟨hch0, fun _ => BlkTyLe.of_eq (Nat.le_refl _) rfl⟩
    | scopeDP hp _ _ => subst hB; exact .inl (.own hp)
    | scopeDPDrain hp _ => subst hB; exact .inl (.own hp)
  | dtorEnd x M c =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt hcd hiv hck hnv hh hr hch hhlS
    have ht := hiv.typedAt
    obtain ⟨hchM, hbtM⟩ : ChanHl hl M ∧ (hl ≠ [] → BlkTyLe M m) := hch
    have hbtM' : hl ≠ [] → BlkTyLe M m' := fun hne => (hbtM hne).trans (Step.blkTyLe h)
    simp only [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?] at hr
    obtain ⟨hrM, hjM, hdt, hoM, hx, hMx⟩ := hr
    have hdt' : DtEndRun S x M m' s' := fun y hy hyx => by
      obtain ⟨hco, hyn, hly⟩ := hdt y hy hyx
      obtain ⟨hc', hy'⟩ := Step.covA (any := false) hP h hcd ht hck hyn hly hco
      exact ⟨hc', hy', Nat.lt_of_lt_of_le hly hnv⟩
    rcases DtorC.step h with ⟨c', rfl⟩ | ⟨rfl, hmx⟩ | hu
    · refine .inr ⟨.dtorEnd x M c', hl, rfl, Step.exitFree h rfl hwf, (fun _ _ _ hf => by cases hf; exact .inl ⟨_, rfl, h⟩), trivial,
        fun _ h => (List.not_mem_nil h).elim, fun _ ha => ha, fun _ ha => .inl ha,
        (fun _ hv => by cases hv), hhlS, [], st, ownMap,
        fun _ p2 h2 => by cases h2; exact .dtorEnd, rfl, ?_, ⟨hchM, hbtM'⟩⟩
      simp only [RelK, SK.call?, SK.dt?, SK.cn?, SK.de?]
      exact ⟨hrM, hjM, hdt', hoM, hx, hMx⟩
    · obtain ⟨st', ow', hrun, hr', hj', ho'⟩ := close_dtorEnd hrM hjM hoM hx hMx hmx
        (fun y hy hyx => (hdt' y hy hyx).1) hh
      have hch' : ChanHl hl m' := by
        cases hl with
        | nil => exact ChanHl.nil _
        | cons _ _ =>
          exact hchM.mono_ty (hbtM' (List.cons_ne_nil _ _)) (fun a ha => by
            by_cases hax : a = x
            · subst hax; exact .inr (.inl hmx)
            · exact .inl (hchM.eq_of_ko ha (hdt' a (hhlS a ha) hax).1))
      exact .inr ⟨.skip, hl, rfl, trivial, .of_none rfl, trivial, fun _ h => (List.not_mem_nil h).elim,
        fun _ ha => ha, fun _ ha => .inl ha, (fun _ hv => by cases hv), hhlS,
        endOps own x, st', ow', fun _ p2 h2 => by cases h2; simpa using LowK.dtorEnd,
        hrun, ⟨hr', hj', ho'⟩, hch'⟩
    · exact .inl hu
  | panic =>
    intro hl m m' s' st ownMap h hwf hcl hS hlt _ _ _ _ _ hr hch hhlS
    cases h with
    | reap hs hk _ => exact reap_lowK_hl hwf hs hcl hS hlt hr hch hhlS hk

/-- **A whole run of a body with calls** (`Steps0`), threading `hl`. -/
theorem stepsK0_low_hl {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m' s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps0 P m t (.ok m' .skip) →
      ∀ (s : SK) (hl : List Var), s.stmt = t → I m s → s.WF → s.CallsHl P S R own hl →
      (∀ x ∈ s.ovars P, x ∈ S) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, RelK P own S R s m st ownMap →
      RelChanHl hl s m → (∀ a ∈ hl, a ∈ S) →
      ∃ p st' ownMap', LowK P own rv s .fin p ∧ runJOps p st = some st' ∧
        FrameRelR S R m' st' ownMap' ∧ JReg own S m' st' := by
  intro m m' t h
  generalize hR : (Res.ok m' Stmt.skip) = R0 at h
  induction h with
  | refl =>
    intro s hl hs _ _ _ _ st ownMap hr _ _
    cases hR
    obtain rfl := SK.stmt_skip hs
    exact ⟨[], st, ownMap, .skip, rfl, hr.1, hr.2.1⟩
  | @step m1 m2 t1 t2 _ hst hrest ih =>
    intro s hl hs hIs hwf hcl hS st ownMap hr hch hhlS
    subst hs
    obtain ⟨hlt, hcd, ht, hck⟩ := hI _ _ hIs
    obtain ⟨hnv, hh⟩ := hstep _ _ _ _ hIs hst
    rcases stepK_low_hl hP hrv s hst hwf hcl hS hlt hcd ht hck hnv hh hr hch hhlS with
      hd | ⟨s2, hl2, rfl, hwf2, _, hcl2, hS2, _, _, _, hhlS2, ops, st1, ow1, hlow, hrun, hr1, hch1⟩
    · subst hR
      exact absurd rfl (DeadX.steps0 hrest hd.dead).ne_skip
    obtain ⟨p2, st', ow', hp2, hrun2, hr'⟩ :=
      ih hR s2 hl2 rfl (hpres _ _ _ _ hIs hst) hwf2 hcl2 hS2 hr1 hch1 hhlS2
    refine ⟨ops ++ p2, st', ow', hlow _ _ hp2, ?_, hr'⟩
    rw [runJOps_append, hrun]
    exact hrun2
  | panic => cases hR

/-- **A whole run of a body with calls** (`Steps0`). -/
theorem stepsK0_low {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m' s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps0 P m t (.ok m' .skip) →
      ∀ (s : SK), s.stmt = t → I m s → s.WF → s.Calls P S R own → (∀ x ∈ s.ovars P, x ∈ S) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, RelK P own S R s m st ownMap →
      ∃ p st' ownMap', LowK P own rv s .fin p ∧ runJOps p st = some st' ∧
        FrameRelR S R m' st' ownMap' ∧ JReg own S m' st' :=
  by
    intro m m' t h s hs hIs hwf hcl hS st ownMap hr
    exact stepsK0_low_hl hP hrv I hI hstep hpres h s [] hs hIs hwf hcl hS hr (RelChanHl.nil s m)
      (fun _ ha => by cases ha)

/-! ## With the sweep -/

theorem XP.st {M : Mem} {x : Var} {m : Mem} {c : Stmt} (h : XP M x m c) :
    ∀ {m' : Mem}, m'.st x = m.st x → XP M x m' c := by
  induction h with
  | assign r h => intro m' he; exact .assign r (he.trans h)
  | seq hn hc hg => intro m' he; exact .seq hn (cov_st he hc) hg
  | scope hr _ ih => intro m' he; exact .scope hr (ih he)
  | scopeD hr _ ih => intro m' he; exact .scopeD hr (ih he)

theorem XInv.st {M : Mem} {x : Var} {fn : Fn} {m m' : Mem} {c : Stmt} (h : XInv M x fn m c)
    (he : m'.st x = m.st x) : XInv M x fn m' c := by
  rcases h with h | ⟨M2, v, h1, h2, h3⟩ | h
  · exact .inl (h.st he)
  · exact .inr (.inl ⟨M2, v, h1, cov_st he h2, h3⟩)
  · exact .inr (.inr h)

/-- **The sweep keeps the caller's relation.** -/
theorem RelK.sweepD {S R : List Var} {s : SK} {m : Mem} {st : D.JState}
    {ownMap : Nat → List Nat} (h : RelK P own S R s m st ownMap) (hh : HeapOK m) :
    RelK P own S R s m.sweepD st ownMap := by
  cases hq : s.call? with
  | none =>
    cases hd : s.dt? with
    | none =>
      cases hcn : s.cn? with
      | none =>
        cases hde : s.de? with
        | none =>
          simp only [RelK, hq, hd, hcn, hde] at h ⊢
          exact ⟨frameRelR_sweepD h.1 hh, h.2⟩
        | some q =>
          obtain ⟨x, M, c⟩ := q
          simp only [RelK, hq, hd, hcn, hde] at h ⊢
          exact ⟨h.1, h.2.1, fun y hy hyx =>
            ⟨covA_st (congrFun (Mem.sweepD_st m) y) (h.2.2.1 y hy hyx).1, (h.2.2.1 y hy hyx).2⟩, h.2.2.2⟩
      | some q =>
        obtain ⟨stg, qv, kv, pv, xv, el, M, c⟩ := q
        simp only [RelK, hq, hd, hcn] at h ⊢
        refine ⟨h.1, h.2.1, h.2.2.1, ?_⟩
        cases c with
        | nil =>
          cases stg with
          | zero => simpa [ChanNewInv, Mem.sweepD_st] using h.2.2.2
          | succ n =>
            cases n with
            | zero => simpa [ChanNewInv, Mem.sweepD_st] using h.2.2.2
            | succ n' =>
              cases n' with
              | zero => simpa [ChanNewInv, Mem.sweepD_st] using h.2.2.2
              | succ _ => simpa [ChanNewInv, Mem.sweepD_st] using h.2.2.2
        | cons d ds =>
          obtain ⟨hdtors, htail, M0, hcn0, hdt0⟩ := h.2.2.2
          exact ⟨hdtors, htail, M0, hcn0, fun y hy => ⟨covA_st (by rw [Mem.sweepD_st]) (hdt0 y hy).1,
            (hdt0 y hy).2.1, by simpa using (hdt0 y hy).2.2⟩⟩
    | some q =>
      obtain ⟨M, c⟩ := q
      simp only [RelK, hq, hd] at h ⊢
      obtain ⟨hrM, hjM, hdt, hfc, hoM⟩ := h
      exact ⟨hrM, hjM, fun y hy => ⟨covA_st (by rw [Mem.sweepD_st]) (hdt y hy).1, (hdt y hy).2.1,
        by simpa using (hdt y hy).2.2⟩, hfc, hoM⟩
  | some q =>
    obtain ⟨x, fn, M, c⟩ := q
    simp only [RelK, hq] at h ⊢
    obtain ⟨hrM, hjM, hxj, hmc, hnx, hxS, hfc, hMx, hxi, hoM, hcb⟩ := h
    exact ⟨hrM, hjM, hxj, midCall_sweepD hmc, hnx, hxS, hfc, hMx, hxi.st (by simp), hoM,
      fun h0 h1 => (hcb h0 h1).sweepD⟩

/-- A dead statement stays dead over the settling. -/
theorem Dead.settle {P : Prog} {m m2 : Mem} {s s2 : Stmt} (h : Settle P m s m2 s2)
    (hd : Dead s) : Dead s2 := by
  induction h with
  | done _ => exact hd
  | reap hst _ _ ih => exact ih (hd.step hst)

/-- A dead statement stays dead over a run with the sweep. -/
theorem Dead.steps {P : Prog} {m m' : Mem} {c t : Stmt} (h : Steps P m c (.ok m' t))
    (hc : Dead c) : Dead t := by
  generalize hR : (Res.ok m' t) = R0 at h
  induction h with
  | refl => cases hR; exact hc
  | step hst hset _ ih => exact ih (Dead.settle hset (hc.step hst)) hR
  | panic => cases hR

/-- **The settling after a step**, threading `hl`. -/
theorem settleK_hl {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2) :
    ∀ {m m2 : Mem} {t t2 : Stmt}, Settle P m t m2 t2 →
      ∀ (s : SK) (hl : List Var), s.stmt = t → I m s → s.WF → s.CallsHl P S R own hl →
      (∀ x ∈ s.ovars P, x ∈ S) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, RelK P own S R s m st ownMap →
      RelChanHl hl s m → (∀ a ∈ hl, a ∈ S) →
      Unwinds P S m t m2 t2 ∨ ∃ s2 : SK, ∃ hl2 : List Var, s2.stmt = t2 ∧ I m2 s2 ∧ s2.WF ∧ Since P m s m2 s2 ∧
        s2.CallsHl P S R own hl2 ∧ (∀ x ∈ s2.ovars P, x ∈ S) ∧ (∀ a ∈ hl2, a ∈ S) ∧
        ∃ ops st' ownMap', (∀ o p2, LowK P own rv s2 o p2 → LowK P own rv s o (ops ++ p2)) ∧
          runJOps ops st = some st' ∧ RelK P own S R s2 m2 st' ownMap' ∧
          RelChanHl hl2 s2 m2 := by
  intro m m2 t t2 h
  induction h with
  | done _ =>
    intro s hl hs hIs hwf hcl hS st ownMap hr hch hhlS
    subst hs
    exact .inr ⟨s, hl, rfl, hIs, hwf, .refl, hcl, hS, hhlS, [], st, ownMap, fun _ _ h => h, rfl, hr, hch⟩
  | reap hst _ hset ih =>
    intro s hl hs hIs hwf hcl hS st ownMap hr hch hhlS
    subst hs
    obtain ⟨hlt, hcd, ht, hck⟩ := hI _ _ hIs
    obtain ⟨hnv, hh⟩ := hstep _ _ _ _ hIs hst
    rcases stepK_low_hl hP hrv s hst hwf hcl hS hlt hcd ht hck hnv hh hr hch hhlS with
      hd | ⟨s1, hl1, rfl, hwf1, htk1, hcl1, hS1, _, _, _, hhlS1, ops, st1, ow1, hlow, hrun, hr1, hch1⟩
    · exact .inl ⟨_, _, _, _, .refl, hst, hd, .of_settle hset⟩
    rcases ih s1 hl1 rfl (hpres _ _ _ _ hIs hst) hwf1 hcl1 hS1 (hr1.sweepD hh) hch1.sweepD hhlS1 with
      hd | ⟨s2, hl2, rfl, hI2, hwf2, hsc2, hcl2, hS2, hhlS2, ops2, st2, ow2, hlow2, hrun2, hr2, hch2⟩
    · exact .inl (hd.after (.step hst .refl))
    refine .inr ⟨s2, hl2, rfl, hI2, hwf2, (htk1.since hst).trans (.step hst .refl) hsc2, hcl2, hS2, hhlS2, ops ++ ops2, st2, ow2,
      fun _ p2 h2 => by rw [List.append_assoc]; exact hlow _ _ (hlow2 _ _ h2), ?_, hr2, hch2⟩
    rw [runJOps_append, hrun]
    exact hrun2

/-- **A whole run with the sweep** (`A2.Steps`) of a body with calls, threading `hl`. -/
theorem stepsK_low_hl {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps P m t (.ok m' .skip) →
      ∀ (s : SK) (hl : List Var), s.stmt = t → I m s → s.WF → s.CallsHl P S R own hl →
      (∀ x ∈ s.ovars P, x ∈ S) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, RelK P own S R s m st ownMap →
      RelChanHl hl s m → (∀ a ∈ hl, a ∈ S) →
      ∃ p st' ownMap', LowK P own rv s .fin p ∧ runJOps p st = some st' ∧
        FrameRelR S R m' st' ownMap' ∧ JReg own S m' st' := by
  intro m m' t h
  generalize hR : (Res.ok m' Stmt.skip) = R0 at h
  induction h with
  | refl =>
    intro s hl hs _ _ _ _ st ownMap hr _ _
    cases hR
    obtain rfl := SK.stmt_skip hs
    exact ⟨[], st, ownMap, .skip, rfl, hr.1, hr.2.1⟩
  | @step m1 m2 m3 t1 t2 t3 _ hst hset hrest ih =>
    intro s hl hs hIs hwf hcl hS st ownMap hr hch hhlS
    subst hs
    obtain ⟨hlt, hcd, ht, hck⟩ := hI _ _ hIs
    obtain ⟨hnv, hh⟩ := hstep _ _ _ _ hIs hst
    rcases stepK_low_hl hP hrv s hst hwf hcl hS hlt hcd ht hck hnv hh hr hch hhlS with
      hd | ⟨s1, hl1, rfl, hwf1, _, hcl1, hS1, _, _, _, hhlS1, ops, st1, ow1, hlow, hrun, hr1, hch1⟩
    · subst hR
      exact absurd rfl (DeadX.steps hrest (DeadX.settle hset hd.dead)).ne_skip
    rcases settleK_hl hP hrv I hI hstep hpres hset s1 hl1 rfl (hpres _ _ _ _ hIs hst) hwf1 hcl1 hS1
        (hr1.sweepD hh) hch1.sweepD hhlS1 with
      hd | ⟨s2, hl2, rfl, hI2, hwf2, _, hcl2, hS2, hhlS2, ops2, st2, ow2, hlow2, hrun2, hr2, hch2⟩
    · subst hR
      exact absurd rfl (DeadX.steps hrest hd.dead).ne_skip
    obtain ⟨p3, st', ow', hp3, hrun3, hr'⟩ := ih hR s2 hl2 rfl hI2 hwf2 hcl2 hS2 hr2 hch2 hhlS2
    refine ⟨ops ++ (ops2 ++ p3), st', ow', hlow _ _ (hlow2 _ _ hp3), ?_, hr'⟩
    rw [runJOps_append, hrun]
    show runJOps (ops2 ++ p3) st1 = some st'
    rw [runJOps_append, hrun2]
    exact hrun3
  | panic => cases hR

/-- **A whole run with the sweep** (`A2.Steps`) of a body with calls. -/
theorem stepsK_low {P : Prog} (hP : ProgOK P) {S R : List Var} {own : Var → Bool}
    {rv : Var → Option Var} (hrv : ∀ x v, rv x = some v → v ∈ R) (I : Mem → SK → Prop)
    (hI : ∀ m s, I m s → (∀ y ∈ S, y < m.nv) ∧ MemCodes P m ∧ InvAt P m s.stmt ∧
      CatchOK m s.stmt)
    (hstep : ∀ m s m' s', I m s → Step P m s.stmt (.ok m' s') → m.nv ≤ m'.nv ∧ HeapOK m')
    (hpres : ∀ m s m' (s2 : SK), I m s → Step P m s.stmt (.ok m' s2.stmt) → I m'.sweepD s2) :
    ∀ {m m' : Mem} {t : Stmt}, Steps P m t (.ok m' .skip) →
      ∀ (s : SK), s.stmt = t → I m s → s.WF → s.Calls P S R own → (∀ x ∈ s.ovars P, x ∈ S) →
      ∀ {st : D.JState} {ownMap : Nat → List Nat}, RelK P own S R s m st ownMap →
      ∃ p st' ownMap', LowK P own rv s .fin p ∧ runJOps p st = some st' ∧
        FrameRelR S R m' st' ownMap' ∧ JReg own S m' st' :=
  by
    intro m m' t h s hs hIs hwf hcl hS st ownMap hr
    exact stepsK_low_hl hP hrv I hI hstep hpres h s [] hs hIs hwf hcl hS hr (RelChanHl.nil s m)
      (fun _ ha => by cases ha)

end D.Tie

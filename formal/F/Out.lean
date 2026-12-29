module

public import F.Eval

@[expose] public section

/-!
# F — what a run prints (AGORA-1022)

A program's output is an event of the runtime's printers (the spec's "a
foreign call is an event"): it touches no memory, so in the deep term a
print is `.out` (a number, in decimal) or `.text` (bytes), and erases to
`.skip`; in the translator's term it is `.outs` or `.texts` before the
reads the call makes, and erases to those reads. `F.runO` is `F.run` that also records the bytes printed (last first,
`F.emit`; `F.retO` puts them in order);
its run is `F.run`'s (`F.runO_fst`), so everything `F.run_agree` says of a
run holds of it, and the output is what the model is held to besides the
result.
-/

namespace F

open A2

/-- The decimal digits of `n`, as bytes. -/
def digits (n : Nat) : List Nat := (Nat.toDigits 10 n).map Char.toNat

/-- A canonical number of type `t` in decimal, as the runtime prints it
    (`nurl_print_int`: signed for a signed type). -/
def showDec (t : ITy) (n : Nat) : List Nat :=
  if t.signed && decide (2 ^ (t.w - 1) ≤ n) then 45 :: digits (2 ^ t.w - n) else digits n

/-- The output so far, `o`, kept last byte first, with `bs` printed after it:
    a print costs its own length, however much was printed before (an
    append to the end would walk all of it, and the kernel's check of a
    long run would pay that at every print). `retO` and `M.go` put the
    bytes back in order. -/
def emit (o bs : List Nat) : List Nat := List.reverseAux bs o

/-- **One step of the evaluator with output** (`F.step`, AGORA-1296): the
    bytes printed appended to `o`; a loop's or `while`'s next round and a
    call's expansion - its body and the caller's continuation after it - by
    `rec`. -/
def stepO (VP : VProg) (rec : Mem → List Nat → VStmt → Outcome × List Nat) :
    Mem → List Nat → VStmt → Outcome × List Nat
  | m, o, .skip => (.ok m, o)
  | m, o, .panic => (.panic m .explicit, o)
  | m, o, .exit n => (.exit m n, o)
  | m, o, .out e nl =>
    match e.eval m with
    | some (.ok n) => (.ok m, emit o (showDec e.ty n ++ (if nl then [10] else [])))
    | _ => (.stuck, o)
  | m, o, .text bs => (.ok m, emit o bs)
  | m, o, .outs e nl s =>
    match e.eval m with
    | some (.ok n) => stepO VP rec m (emit o (showDec e.ty n ++ (if nl then [10] else []))) s
    | _ => (.stuck, o)
  | m, o, .texts bs s => stepO VP rec m (emit o bs) s
  | m, o, .block s =>
    let r := stepO VP rec m o s
    (closeBlock r.1, r.2)
  | m, o, .loop s =>
    let r := stepO VP rec m o s
    match r.1 with
    | .ok m1 => rec m1 r.2 (.loop s)
    | x => (x, r.2)
  | m, o, .seq a b =>
    let r := stepO VP rec m o a
    match r.1 with
    | .ok m1 => stepO VP rec m1 r.2 b
    | x => (x, r.2)
  | m, o, .letv x r b =>
    match m.st x, r.eval m with
    | none, some (.panic p) => (.panic m p, o)
    | none, some (.ok v ow m1) =>
      if x < m1.nv then
        let q := stepO VP rec (m1.set x ⟨ow, some v⟩) o b
        (closeScope x q.1, q.2)
      else (.stuck, o)
    | _, _ => (.stuck, o)
  | m, o, .assign x r => (step VP (fun _ _ => .fuel) m (.assign x r), o)
  | m, o, .push x y => (step VP (fun _ _ => .fuel) m (.push x y), o)
  | m, o, .ite c a b =>
    if c.checks then (.stuck, o) else
    match c.eval m with
    | some (.ok n) => if n = 0 then stepO VP rec m o b else stepO VP rec m o a
    | _ => (.stuck, o)
  | m, o, .while c b =>
    if c.checks then (.stuck, o) else
    match c.eval m with
    | some (.ok 0) => (.ok m, o)
    | some (.ok _) =>
      let r := stepO VP rec m o b
      match r.1 with
      | .ok m1 => rec m1 r.2 (.while c b)
      | x => (x, r.2)
    | _ => (.stuck, o)
  | m, o, .letcall x f args b =>
    match VP[f]? with
    | some fn =>
      if (m.st x).isNone && (!fn.resOwn || fn.resTy.dhead.isNone) && decide (x < m.nv) &&
          decide (fn.params.length < fn.nvars) then
        match bindParams m fn.params args m.nv 0 with
        | some m' =>
          rec { (m'.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩
                       with nv := m.nv + fn.nvars } o
            (callStmtV fn args m.nv x b)
        | none => (.stuck, o)
      else (.stuck, o)
    | none => (.stuck, o)
  | m, o, .scope x s => let r := stepO VP rec m o s; (closeScope x r.1, r.2)
  | m, o, .rbind p s => let r := stepO VP rec m o s; (closeRbind p r.1, r.2)
  | m, o, .frozen _ _ s => let r := stepO VP rec m o s; (closeFrozen r.1, r.2)
  | m, o, .outv y nl s =>
    match (TPart.str y).bytes m with
    | some bs => stepO VP rec m (emit o (bs ++ (if nl then [10] else []))) s
    | none => (.stuck, o)

/-- **The evaluator with output**: `F.run`, and the bytes printed, appended
    to `o`. -/
def runO (VP : VProg) : Nat → Mem → List Nat → VStmt → Outcome × List Nat
  | 0, _, o, _ => (.fuel, o)
  | k + 1, m, o, s => stepO VP (runO VP k) m o s

/-- **Its step is `F.step`'s**, for runs `recO` whose own are `rec`'s
    (AGORA-1296): recording the output changes nothing else. -/
theorem stepO_fst (VP : VProg) (recO : Mem → List Nat → VStmt → Outcome × List Nat)
    (rec : Mem → VStmt → Outcome) (hrec : ∀ m o s, (recO m o s).1 = rec m s) :
    ∀ (m : Mem) (o : List Nat) (s : VStmt), (stepO VP recO m o s).1 = step VP rec m s
  | m, o, .skip => by simp [stepO, step]
  | m, o, .panic => by simp [stepO, step]
  | m, o, .exit n => by simp [stepO, step]
  | m, o, .text _ => by simp [stepO, step]
  | m, o, .out e nl => by simp only [stepO, step]; split <;> simp_all
  | m, o, .assign x r => by simp only [stepO, step]
  | m, o, .push x y => by simp only [stepO, step]
  | m, o, .outs e nl s => by
    simp only [stepO, step]
    cases h : e.eval m with
    | none => simp
    | some v => cases v with
      | error _ => simp
      | ok n => simp only; exact stepO_fst VP recO rec hrec m _ s
  | m, o, .texts bs s => by simp only [stepO, step]; exact stepO_fst VP recO rec hrec m _ s
  | m, o, .outv y nl s => by
    simp only [stepO, step]
    cases h : (TPart.str y).bytes m with
    | none => simp
    | some bs => simp only; exact stepO_fst VP recO rec hrec m _ s
  | m, o, .block s => by simp only [stepO, step]; rw [stepO_fst VP recO rec hrec m o s]
  | m, o, .scope x s => by simp only [stepO, step]; rw [stepO_fst VP recO rec hrec m o s]
  | m, o, .rbind p s => by simp only [stepO, step]; rw [stepO_fst VP recO rec hrec m o s]
  | m, o, .frozen z io s => by simp only [stepO, step]; rw [stepO_fst VP recO rec hrec m o s]
  | m, o, .seq a b => by
    simp only [stepO, step]
    have h1 := stepO_fst VP recO rec hrec m o a
    rcases hr : stepO VP recO m o a with ⟨oc, o1⟩
    rw [hr] at h1; simp only at h1; rw [← h1]
    cases oc with
    | ok m1 => exact stepO_fst VP recO rec hrec m1 o1 b
    | _ => rfl
  | m, o, .ite c a b => by
    simp only [stepO, step]
    cases hc : c.checks
    · simp only [Bool.false_eq_true, ite_false]
      cases h : c.eval m with
      | none => simp
      | some v => cases v with
        | error _ => simp
        | ok n =>
          simp only
          by_cases hn : n = 0
          · simp only [hn, ite_true]; exact stepO_fst VP recO rec hrec m o b
          · simp only [hn, ite_false]; exact stepO_fst VP recO rec hrec m o a
    · simp
  | m, o, .letv x r b => by
    simp only [stepO, step]
    cases hx : m.st x with
    | some _ => simp
    | none =>
      cases he : r.eval m with
      | none => simp
      | some rv =>
        cases rv with
        | panic p => simp
        | ok v ow m1 =>
          simp only
          by_cases hl : x < m1.nv
          · simp only [hl, ite_true]; rw [stepO_fst VP recO rec hrec _ o b]
          · simp [hl]
  | m, o, .loop s => by
    simp only [stepO, step]
    have h1 := stepO_fst VP recO rec hrec m o s
    rcases hr : stepO VP recO m o s with ⟨oc, o1⟩
    rw [hr] at h1; simp only at h1; rw [← h1]
    cases oc with
    | ok m1 => exact hrec m1 o1 (.loop s)
    | _ => rfl
  | m, o, .while c b => by
    simp only [stepO, step]
    cases hc : c.checks
    · simp only [Bool.false_eq_true, ite_false]
      cases h : c.eval m with
      | none => simp
      | some v => cases v with
        | error _ => simp
        | ok n =>
          cases n with
          | zero => simp
          | succ n' =>
            simp only
            have h1 := stepO_fst VP recO rec hrec m o b
            rcases hr : stepO VP recO m o b with ⟨oc, o1⟩
            rw [hr] at h1; simp only at h1; rw [← h1]
            cases oc with
            | ok m1 => exact hrec m1 o1 (.while c b)
            | _ => rfl
    · simp
  | m, o, .letcall x f args b => by
    simp only [stepO, step]
    cases hf : VP[f]? with
    | none => simp
    | some fn =>
      simp only
      by_cases hg : ((m.st x).isNone && (!fn.resOwn || fn.resTy.dhead.isNone) && decide (x < m.nv) &&
          decide (fn.params.length < fn.nvars)) = true
      · simp only [hg, ite_true]
        cases hb : bindParams m fn.params args m.nv 0 with
        | none => simp
        | some m' => simp only; exact hrec _ o _
      · simp [hg]

/-- **Its run is `F.run`'s**: recording the output changes nothing else. -/
theorem runO_fst (VP : VProg) : ∀ (k : Nat) (m : Mem) (o : List Nat) (s : VStmt),
    (runO VP k m o s).1 = run VP k m s
  | 0, _, _, _ => rfl
  | k + 1, m, o, s => stepO_fst VP (runO VP k) (run VP k) (runO_fst VP k) m o s

/-- How a run with output ended, as a model's result: the number binding
    `x` holds and the output at a normal end, the panic and the output
    before it; `none` out of fuel or stuck. -/
def retO (r : Outcome × List Nat) (t : ITy) (x : Var) : Option (Except Panic Nat × List Nat) :=
  match r.1 with
  | .ok m => (readInt m t x).map fun v => (.ok v, r.2.reverse)
  | .panic _ p => some (.error p, r.2.reverse)
  | _ => none

end F

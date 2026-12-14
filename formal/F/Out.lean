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

/-- **The evaluator with output**: `F.run`, and the bytes printed, appended
    to `o`. -/
def runO (VP : VProg) : Nat → Mem → List Nat → VStmt → Outcome × List Nat
  | 0, _, o, _ => (.fuel, o)
  | _ + 1, m, o, .skip => (.ok m, o)
  | _ + 1, m, o, .panic => (.panic m .explicit, o)
  | _ + 1, m, o, .exit n => (.exit m n, o)
  | _ + 1, m, o, .out e nl =>
    match e.eval m with
    | some (.ok n) => (.ok m, emit o (showDec e.ty n ++ (if nl then [10] else [])))
    | _ => (.stuck, o)
  | _ + 1, m, o, .text bs => (.ok m, emit o bs)
  | k + 1, m, o, .outs e nl s =>
    match e.eval m with
    | some (.ok n) => runO VP k m (emit o (showDec e.ty n ++ (if nl then [10] else []))) s
    | _ => (.stuck, o)
  | k + 1, m, o, .texts bs s => runO VP k m (emit o bs) s
  | k + 1, m, o, .block s =>
    let r := runO VP k m o s
    (closeBlock r.1, r.2)
  | k + 1, m, o, .loop s =>
    let r := runO VP k m o s
    match r.1 with
    | .ok m1 => runO VP k m1 r.2 (.loop s)
    | x => (x, r.2)
  | k + 1, m, o, .seq a b =>
    let r := runO VP k m o a
    match r.1 with
    | .ok m1 => runO VP k m1 r.2 b
    | x => (x, r.2)
  | k + 1, m, o, .letv x r b =>
    match m.st x, r.eval m with
    | none, some (.panic p) => (.panic m p, o)
    | none, some (.ok v ow m1) =>
      if x < m1.nv then
        let q := runO VP k (sweepS (m1.set x ⟨ow, some v⟩)) o b
        (closeScope x q.1, q.2)
      else (.stuck, o)
    | _, _ => (.stuck, o)
  | k + 1, m, o, .assign x r => (run VP (k + 1) m (.assign x r), o)
  | k + 1, m, o, .push x y => (run VP (k + 1) m (.push x y), o)
  | k + 1, m, o, .ite c a b =>
    if c.checks then (.stuck, o) else
    match c.eval m with
    | some (.ok n) => if n = 0 then runO VP k m o b else runO VP k m o a
    | _ => (.stuck, o)
  | k + 1, m, o, .while c b =>
    if c.checks then (.stuck, o) else
    match c.eval m with
    | some (.ok 0) => (.ok m, o)
    | some (.ok _) =>
      let r := runO VP k m o b
      match r.1 with
      | .ok m1 => runO VP k m1 r.2 (.while c b)
      | x => (x, r.2)
    | _ => (.stuck, o)
  | k + 1, m, o, .letcall x f args b =>
    match VP[f]? with
    | some fn =>
      if (m.st x).isNone && (!fn.resOwn || fn.resTy.dhead.isNone) && decide (x < m.nv) &&
          decide (fn.params.length < fn.nvars) then
        match bindParams m fn.params args m.nv 0 with
        | some m' =>
          runO VP k (sweepS { (m'.set x ⟨fn.resOwn, none⟩).set (m.nv + fn.params.length) ⟨fn.resOwn, none⟩
                       with nv := m.nv + fn.nvars }) o
            (callStmtV fn args m.nv x b)
        | none => (.stuck, o)
      else (.stuck, o)
    | none => (.stuck, o)
  | k + 1, m, o, .scope x s => let r := runO VP k m o s; (closeScope x r.1, r.2)
  | k + 1, m, o, .rbind p s => let r := runO VP k m o s; (closeRbind p r.1, r.2)
  | k + 1, m, o, .frozen _ _ s => let r := runO VP k m o s; (closeFrozen r.1, r.2)
  | k + 1, m, o, .outv y nl s =>
    match (TPart.str y).bytes m with
    | some bs => runO VP k m (emit o (bs ++ (if nl then [10] else []))) s
    | none => (.stuck, o)

/-- **Its run is `F.run`'s**: recording the output changes nothing else. -/
theorem runO_fst (VP : VProg) : ∀ (k : Nat) (m : Mem) (o : List Nat) (s : VStmt),
    (runO VP k m o s).1 = run VP k m s
  | 0, _, _, _ => rfl
  | k + 1, m, o, s => by
    have ih := runO_fst VP k
    cases s with
    | letv x r b =>
      simp only [runO, run]
      cases hx : m.st x with
      | some _ => rfl
      | none =>
        cases he : r.eval m with
        | none => rfl
        | some rv =>
          cases rv with
          | panic p => rfl
          | ok v ow m1 =>
            simp only
            split
            · simp only [ih]
            · rfl
    | letcall x f args b =>
      simp only [runO, run]
      cases hf : VP[f]? with
      | none => rfl
      | some fn =>
        simp only
        split
        · cases hb : bindParams m fn.params args m.nv 0 with
          | none => rfl
          | some m' => simp only [ih]
        · rfl
    | _ => simp only [runO, run] <;> (repeat' split) <;> simp_all

/-- How a run with output ended, as a model's result: the number binding
    `x` holds and the output at a normal end, the panic and the output
    before it; `none` out of fuel or stuck. -/
def retO (r : Outcome × List Nat) (t : ITy) (x : Var) : Option (Except Panic Nat × List Nat) :=
  match r.1 with
  | .ok m => (readInt m t x).map fun v => (.ok v, r.2.reverse)
  | .panic _ p => some (.error p, r.2.reverse)
  | _ => none

end F

module

public import A2.Syntax
public import D.Rename

@[expose] public section

/-!
# The definitions a function's embedding record is checked with (AGORA-1127)

`D.Tie.FnEmb.ok` and `D.Tie.FnEmb.Holds` (`D.EmbCert`) reach these definitions
and no theorem. They live here, apart from the modules that prove things of
them, so that a certificate's `Drops.lean`, which imports `D.EmbCert`, loads
them and not those modules' theorems (`D.EmbCert` imports the proofs
privately). Each part keeps the namespace and the text it had in the module
named in its heading; that module imports this one.
-/

/-! ## From `D.TieReg` -/

namespace D.Tie

open A2

/-- A run of `JOp`s that keeps the state (`none` at the first error). -/
def runJOps : List D.JOp → D.JState → Option D.JState
  | [], st => some st
  | o :: os, st => (D.stepJC st o).bind (runJOps os)

end D.Tie

/-! ## From `D.ForceFlag` -/

namespace D


/-- At a `dropForce`, the slot's flag is set; any other operation passes. -/
def forceOK (st : JState) : JOp → Bool
  | .dropForce s => st.fr.flg s
  | _ => true

/-- `runJCPre` that also asks, at every `dropForce`, that the slot's flag is
    set. -/
def runJCPreF : List JOp → JState → Bool
  | [], _ => true
  | o :: os, st =>
    forceOK st o &&
    match stepJC st o with
    | some st' => runJCPreF os st'
    | none => false

end D

/-! ## From `D.CallWhole` -/

namespace D.Tie

open A2

/-- The D operations at a call's end: `new x` for an owned result. -/
def resOps (resOwn : Bool) (x : Var) : List D.JOp := if resOwn then [.new x] else []

end D.Tie

/-! ## From `D.HandOver` -/

namespace D.Tie

open A2

/-- The loads of the `sink` arguments, ahead of the call. -/
def loadsR : List (PMode × Ty) → List Var → List Var → List D.JOp
  | (.sink, _) :: ps, a :: as, r :: rs => [.read a, .copy r a, .off a] ++ loadsR ps as rs
  | _ :: ps, _ :: as, _ :: rs => loadsR ps as rs
  | _, _, _ => []

/-- The sinks of the `sink` arguments' registers, at the call. -/
def sinksR : List (PMode × Ty) → List Var → List Var → List D.JOp
  | (.sink, _) :: ps, _ :: as, r :: rs => [.sink r, .off r] ++ sinksR ps as rs
  | _ :: ps, _ :: as, _ :: rs => sinksR ps as rs
  | _, _, _ => []

/-- The arguments a call moves into `sink` parameters: the only ones the
    caller's graph hands over (`loadsR`), so the only ones its frame must
    hold. An `in` or `inout` argument is lent for the call. -/
def sinkArgs : List (PMode × Ty) → List Var → List Var
  | (.sink, _) :: ps, a :: as => a :: sinkArgs ps as
  | _ :: ps, _ :: as => sinkArgs ps as
  | _, _ => []

theorem sinkArgs_sub : ∀ {ps : List (PMode × Ty)} {as : List Var} {a : Var},
    a ∈ sinkArgs ps as → a ∈ as
  | (.sink, _) :: ps, b :: as, a, h => by
    simp only [sinkArgs, List.mem_cons] at h
    rcases h with rfl | h
    · exact List.mem_cons_self
    · exact List.mem_cons_of_mem _ (sinkArgs_sub h)
  | (.inp, _) :: ps, _ :: as, a, h | (.inout _, _) :: ps, _ :: as, a, h =>
    List.mem_cons_of_mem _ (sinkArgs_sub (by simpa [sinkArgs] using h))
  | [], _, a, h | _ :: _, [], a, h => by simp [sinkArgs] at h

theorem sinkArgs_map (β : Var → Var) : ∀ (ps : List (PMode × Ty)) (as : List Var),
    sinkArgs ps (as.map β) = (sinkArgs ps as).map β
  | (.sink, _) :: ps, a :: as => by simp [sinkArgs, sinkArgs_map β ps as]
  | (.inp, _) :: ps, _ :: as | (.inout _, _) :: ps, _ :: as => by
    simp [sinkArgs, sinkArgs_map β ps as]
  | [], _ | _ :: _, [] => by simp [sinkArgs]

/-- The arguments a call passes to `inout` parameters, mirroring `A2.inoutArgs`
    without importing `A2.Semantics`. -/
def inoutArgsK : List (PMode × Ty) → List Var → List Var
  | (.inout _, _) :: ps, a :: as => a :: inoutArgsK ps as
  | _ :: ps, _ :: as => inoutArgsK ps as
  | _, _ => []

theorem inoutArgsK_map (β : Var → Var) : ∀ (ps : List (PMode × Ty)) (as : List Var),
    inoutArgsK ps (as.map β) = (inoutArgsK ps as).map β
  | (.inout _, _) :: ps, a :: as => by simp [inoutArgsK, inoutArgsK_map β ps as]
  | (.inp, _) :: ps, _ :: as | (.sink, _) :: ps, _ :: as => by
    simp [inoutArgsK, inoutArgsK_map β ps as]
  | [], _ | _ :: _, [] => by simp [inoutArgsK]

/-- The extractor's shape for an owned call result put into a binding: a
    block made on the register `v`, copied into `x`, the register's flag
    then off. -/
def resOpsV (resOwn : Bool) (x v : Var) : List D.JOp :=
  if resOwn then [.new v, .copy x v, .off v] else []

/-- A call's result operations: on the binding, or through the register
    `rv x` names. -/
def resOpsO (rv : Var → Option Var) (resOwn : Bool) (x : Var) : List D.JOp :=
  match rv x with
  | none => resOps resOwn x
  | some v => resOpsV resOwn x v

end D.Tie

/-! ## From `D.CallStep` -/

namespace D.Tie

open A2

/-- What a lent binding reads (AGORA-1130): a view of `y`'s elements
    (`slice_from_vec`, `string_data`), a field of the struct `y` (`.fst`,
    `.snd`, or one at a path, `.field`, AGORA-2256), `y` borrowed (a cursor, a borrowed argument), or an element of
    the `Vec` or slice `y` (`vec_at`, `slice_at`), or the payload of the enum
    `y` a match lends (`.getl`, `.getr`, AGORA-1196), or a literal's static
    text (`.slit`, AGORA-1243: the constant nurlc binds to an immutable raw
    text, which nothing owns or frees). A2 evaluates each to a value that
    owns nothing, without changing the store (`EvalR.view`, `.fst`, `.snd`,
    `.borrowOwn`, `.borrowBor`, `.at`, `.sat`, `.getl`, `.getr`) or, a
    literal's text, only adding fresh addresses and the static block that
    holds the text (`EvalR.slit`: no slot changes, `Lend.eval`); an element
    out of range, or an enum in the other variant, panics (`.atOOB`,
    `.satOOB`, `.getlP`, `.getrP`), and no run through a panic ends
    normally. -/
inductive Lend where
  | view (y : Var)
  | fst (y : Var)
  | snd (y : Var)
  | field (p : List Bool) (y : Var)
  | borrow (y : Var)
  | at (y : Var) (i : Expr)
  | sat (y : Var) (i : Expr)
  | getl (y : Var)
  | getr (y : Var)
  | slit (bs : List Nat)

def Lend.rhs : Lend → Rhs
  | .view y => .view y
  | .fst y => .fst y
  | .snd y => .snd y
  | .field p y => .field p y
  | .borrow y => .borrow y
  | .at y i => .at y i
  | .sat y i => .sat y i
  | .getl y => .getl y
  | .getr y => .getr y
  | .slit bs => .slit bs

/-- A heapless compound value binding (AGORA-1194): a pair (struct literal),
    a closure package (`.pack`), or a sum variant (`.inl`/`.inr`) whose
    arguments carry no heap addresses (`own = false`). A2 makes the binding an
    owning slot (`EvalR ... (.ok v true m2)`), while the binary gives it no
    drop flag (`own x = false`, `v.ids = []`). -/
inductive Make where
  | pair (y z : Var)
  | pack (fs : List Nat) (te : Ty) (ms : List Nat) (y : Var) (cs : List (Var × PMode × Ty))
  | inl (y : Var) (b : Ty)
  | inr (a : Ty) (y : Var)

def Make.rhs : Make → Rhs
  | .pair y z => .pair y z
  | .pack fs te ms y cs => .pack fs te ms y cs
  | .inl y b => .inl y b
  | .inr a y => .inr a y

/-- The operand slots taken into the compound value (`TakeVal`). -/
def Make.args : Make → List Var
  | .pair y z => [y, z]
  | .pack _ _ _ y _ => [y]
  | .inl y _ => [y]
  | .inr _ y => [y]

/-- May a branch on `c` take its first arm? Not on the literal 0, which
    A2 evaluates to 0 alone (`Eval.lit`, `Step.iteT` needs a value not 0). -/
def _root_.A2.Expr.mayT : Expr → Bool
  | .lit n => n != 0
  | _ => true

/-- May a branch on `c` take its second arm? Only on the literal 0 among
    literals (`Step.iteF` needs the value 0). -/
def _root_.A2.Expr.mayF : Expr → Bool
  | .lit n => n == 0
  | _ => true

/-- A type whose values carry no heap addresses (`Val.ids = []`). -/
def _root_.A2.Ty.isHeapless : Ty → Bool
  | .int => true
  | .prod a b => a.isHeapless && b.isHeapless
  | .sum a b => a.isHeapless && b.isHeapless
  | .slice _ => true
  | .arc _ => true
  | .lk _ => true
  | .cell _ => true
  | .rguard _ => true
  | .dtor _ t => t.isHeapless
  | _ => false

/-- An in-flight destructor cleanup closing `x`: `.scope x b` or
    `.scopeD x f b` (AGORA-1245). One that catches a panic is none of them: the
    body is lost there (`Lost.own`).
    Its statement is never `.skip` and never source (`src = false`). -/
inductive DtorC (x : Var) where
  | scope (b : Stmt)
  | scopeD (f : Nat) (b : Stmt)

def DtorC.stmt {x : Var} : DtorC x → Stmt
  | .scope b => .scope x b
  | .scopeD f b => .scopeD x f b

/-- What a call in flight runs inside, around the callee's frames
    (AGORA-1248): nothing for a direct call (`letcall`, `none`); A2's
    `.frozen held []` and the receiver's `.rbind p` for a call through a
    closure package (`callc`, `some (held, p)`). The call returns when the
    callee's frames are done; the wrapper then closes as `SK.wrapEnd`. -/
def callWrap : Option (List Var × Var) → Stmt → Stmt
  | none, c => c
  | some (h, p), c => .frozen h [] (.rbind p c)

/-- A body with branches, loops and calls, and a call in flight. -/
inductive SK where
  | skip
  | seq (a b : SK)
  | letNew (x : Var) (t : Ty) (body : SK)
  /-- AGORA-1280: an owner declared before its value (`Rhs.undef`, A2's
      `StmtT.letu`): its slot owns and holds nothing, registered as an
      owner's, until an assignment moves a value in -/
  | letUndef (x : Var) (t : Ty) (body : SK)
  | letExpr (x : Var) (e : Expr) (body : SK)
  /-- a lent binding (`Lend`): a view, a field read, a borrow. It owns
      nothing, like an expression's -/
  | letLend (x : Var) (l : Lend) (body : SK)
  /-- a heapless compound value binding (`Make`, AGORA-1194): `.pair`, `.pack`,
      `.inl`, or `.inr` whose operands carry no heap addresses (`own = false`).
      A2 makes it an owning slot with `v.ids = []`; the binary gives it no drop
      flag (`put x`). -/
  | letMake (x : Var) (mk : Make) (body : SK)
  | letVar (x y : Var) (body : SK)
  | scope (x : Var) (body : SK)
  /-- an `in` parameter's scope (A2's `rbind`, AGORA-1130): a borrow bound
      for the call, which owns nothing and leaves no exit through it -/
  | rbind (p : Var) (body : SK)
  | ite (c : Expr) (a b : SK)
  | while (c : Expr) (body : SK)
  | letcall (x : Var) (f : Nat) (args rs : List Var) (k : SK)
  /-- a call through a closure package (A2's `callc`, AGORA-1248): `x` takes
      the result of the code at index `j` of the package `c` holds, called
      with `c`'s environment as its receiver and `zs` after it; its interface
      is `P[σ]`. `rs` are the registers the `sink` arguments among `zs` are
      loaded into, as `letcall`'s. The captures are `inp`/`inout`, never
      `sink` (`CapsOK`), so the interface says every hand-over. -/
  | callc (x c : Var) (j σ : Nat) (zs rs : List Var) (k : SK)
  | mid (x : Var) (fn : Fn) (M : Mem) (w : Option (List Var × Var)) (c : Stmt) (k : SK)
  /-- A closure call that has returned, its wrapper still closing
      (AGORA-1248): the receiver binding, then the frozen frame. These
      are A2's bookkeeping with nothing of the binary behind them, so
      they emit nothing; what runs inside (a destructor reaped as the
      callee ended) is the body `b`'s. -/
  | wrapEnd (hd : List Var) (rb : Option Var) (b : SK)
  | dtor (M : Mem) (c : Stmt) (k : SK)
  | block (body : SK)
  | exit (n : Nat)
  | assignExpr (x : Var) (e : Expr)
  | assignVar (x y : Var)
  /-- `while T`: the body, again and again; only an exit leaves it -/
  | loop (body : SK)
  /-- `vec_push x y` (AGORA-1130): an element that owns nothing appended to
      the `Vec` `x` owns, in place: no slot comes or goes -/
  | push (x y : Var)
  /-- `vec_free x` (AGORA-1196): the `Vec` an owning slot holds is freed
      and the slot holds nothing after it, as an owner moved out does: its
      own bit and its registration stay, and the end of its scope drops
      nothing. The free is a call's hand-over of a `sink` argument: the
      block goes through the register `r` the extractor loads it into. -/
  | free (x r : Var)
  /-- a change of the elements of the `Vec` a borrow `x` reaches (`vec_push`,
      `vec_truncate`, `vec_set` through it, AGORA-1130): the owner's slot is
      given a new value in place, an element taken in owns nothing -/
  | edit (b : Bool) (x : Var) (e : Edit)
  /-- `chan_new` (AGORA-1242): `tolean` / `C.Elab` desugars `chan_new` into
      a fresh queue `q`, closed flag `k = 0`, pair `p = (q, k)`, and
      `lockNew (.prod (.vec el) .int) p` bound to `x`. The compiled code
      makes the queue inside the channel in one call, so the four bindings
      step to `[.put q, .put k, .put p, .new x, .jpush x x]` as one chunk. -/
  | letChanNew (q k p x : Var) (el : Ty) (body : SK)
  /-- In-flight intermediate stage (`1`, `2`, or `3`) of `letChanNew`, between
      the queue `.new`, flag `.lit 0`, `.pair`, and `.lockNew` steps (`noMid = false`). -/
  | chanNewMid (stage : Nat) (q k p x : Var) (el : Ty) (M : Mem) (c : List Stmt) (body : SK)
  /-- `chan_send a y` (AGORA-1242): sends a heapless value `y` on channel `a`,
      returning an unowned integer (`put x`). -/
  | letChanSend (x a y : Var) (body : SK)
  /-- `chan_recv` / `chan_try_recv` (AGORA-1242): receives an owned option
      from channel `a`; `put x` when heapless (`own x = false`, channel in `hl`),
      `[.new x, .jpush x x]` when drop-flagged (`own x = true`). -/
  | letChanRecv (x : Var) (w : Bool) (a : Var) (body : SK)
  /-- `chan_close a` (AGORA-1242): closes channel `a`, returning an unowned
      integer (`put x`). -/
  | letChanClose (x a : Var) (body : SK)
  /-- `letd x f mk s` (AGORA-1245): binds a heapless compound destructor value
      (`pair`/`pack`/`inl`/`inr`), either with a drop flag (`own x = true`:
      `[.new x, .jpush x x]`) or without (`own x = false`: `[.put x]`). -/
  | letdMake (x : Var) (f : Nat) (mk : Make) (body : SK)
  /-- `letd x f (.var y) s` (AGORA-1245): moves a destructor value from `y`
      into `x` (`dvarOps own x y`). -/
  | letdVar (x : Var) (f : Nat) (y : Var) (body : SK)
  /-- `scopeD x f s` (AGORA-1245): destructor frame of `x`, running `f` on `x`
      at scope end before dropping `x` (`endOps own x`). -/
  | scopeD (x : Var) (f : Nat) (body : SK)
  /-- In-flight destructor cleanup of `scopeD x f .skip` (AGORA-1245): `c` runs
      `f` and closes `x` (`noMid = false`). -/
  | dtorEnd (x : Var) (M : Mem) (c : DtorC x)
  /-- `panic` (AGORA-1130): no run through it ends normally, so it has no
      lowering and is placed anywhere -/
  | panic

def SK.stmt : SK → Stmt
  | .skip => .skip
  | .seq a b => .seq a.stmt b.stmt
  | .letNew x t s => .letv x (.new t) s.stmt
  | .letUndef x t s => .letv x (.undef t) s.stmt
  | .letExpr x e s => .letv x (.expr e) s.stmt
  | .letLend x l s => .letv x l.rhs s.stmt
  | .letMake x mk s => .letv x mk.rhs s.stmt
  | .letVar x y s => .letv x (.var y) s.stmt
  | .scope x s => .scope x s.stmt
  | .rbind p s => .rbind p s.stmt
  | .ite c a b => .ite c a.stmt b.stmt
  | .while c s => .while c s.stmt
  | .letcall x f args _ k => .letcall x f args k.stmt
  | .callc x c j σ zs _ k => .callc x c j σ zs k.stmt
  | .mid x _ _ w c k => .scope x (.seq (callWrap w c) k.stmt)
  | .wrapEnd hd rb b => .frozen hd [] (match rb with | some p => .rbind p b.stmt | none => b.stmt)
  | .dtor _ c k => .seq c k.stmt
  | .block s => .block s.stmt
  | .exit n => .exit n
  | .assignExpr x e => .assign x (.expr e)
  | .assignVar x y => .assign x (.var y)
  | .loop s => .loop s.stmt
  | .push x y => .push x y
  | .free x _ => .free x
  | .edit b x e => .edit b x e
  | .letChanNew q k p x el s =>
      .letv q (.new el) (.letv k (.expr (.lit 0)) (.letv p (.pair q k)
        (.letv x (.lockNew (.prod (.vec el) .int) p) s.stmt)))
  | .chanNewMid stage q k p x el _ c s =>
      let wrap (rest : Stmt) : Stmt := c.foldr Stmt.seq rest
      match stage with
      | 1 => .scope q (wrap (.letv k (.expr (.lit 0)) (.letv p (.pair q k)
        (.letv x (.lockNew (.prod (.vec el) .int) p) s.stmt))))
      | 2 => .scope q (.scope k (wrap (.letv p (.pair q k)
        (.letv x (.lockNew (.prod (.vec el) .int) p) s.stmt))))
      | _ => .scope q (.scope k (.scope p (wrap
        (.letv x (.lockNew (.prod (.vec el) .int) p) s.stmt))))
  | .letChanSend x a y s => .letv x (.chanSend a y) s.stmt
  | .letChanRecv x w a s => .letv x (.chanRecv w a) s.stmt
  | .letChanClose x a s => .letv x (.chanClose a) s.stmt
  | .letdMake x f mk s => .letd x f mk.rhs s.stmt
  | .letdVar x f y s => .letd x f (.var y) s.stmt
  | .scopeD x f s => .scopeD x f s.stmt
  | .dtorEnd _ _ c => c.stmt
  | .panic => .panic

/-- Nothing in flight anywhere: no call, no destructor. -/
def SK.noMid : SK → Prop
  | .skip => True
  | .seq a b => a.noMid ∧ b.noMid
  | .letNew _ _ s => s.noMid
  | .letUndef _ _ s => s.noMid
  | .letExpr _ _ s => s.noMid
  | .letLend _ _ s => s.noMid
  | .letMake _ _ s => s.noMid
  | .letVar _ _ s => s.noMid
  | .scope _ s => s.noMid
  | .rbind _ s => s.noMid
  | .ite _ a b => a.noMid ∧ b.noMid
  | .while _ s => s.noMid
  | .letcall _ _ _ _ k => k.noMid
  | .callc _ _ _ _ _ _ k => k.noMid
  | .mid _ _ _ _ _ _ => False
  | .wrapEnd _ _ _ => False
  | .dtor _ _ _ => False
  | .block s => s.noMid
  | .exit _ => True
  | .assignExpr _ _ => True
  | .assignVar _ _ => True
  | .loop s => s.noMid
  | .push _ _ => True
  | .free _ _ => True
  | .edit _ _ _ => True
  | .letChanNew _ _ _ _ _ s => s.noMid
  | .chanNewMid _ _ _ _ _ _ _ _ _ => False
  | .letChanSend _ _ _ s => s.noMid
  | .letChanRecv _ _ _ s => s.noMid
  | .letChanClose _ _ s => s.noMid
  | .letdMake _ _ _ s => s.noMid
  | .letdVar _ _ _ s => s.noMid
  | .scopeD _ _ s => s.noMid
  | .dtorEnd _ _ _ => False
  | .panic => True

/-- The journal registration of a call's result, when the callee hands back
    an owned value. -/
def resJ (resOwn : Bool) (x : Var) : List D.JOp := if resOwn then [.jpush x x] else []

end D.Tie

/-! ## From `D.Embed` -/

namespace D.Tie

open A2

/-- `Walk cfg P os Q`: from `P` the graph runs exactly `os` and stands at `Q`. -/
inductive Walk (cfg : D.CFG) : Nat × Nat → List D.JOp → Nat × Nat → Prop
  | refl {p : Nat × Nat} : Walk cfg p [] p
  | op {i k : Nat} {b : D.Block} {o : D.JOp} {os : List D.JOp} {q : Nat × Nat} :
      cfg[i]? = some b → b.ops[k]? = some o → Walk cfg (i, k + 1) os q →
      Walk cfg (i, k) (o :: os) q
  | edge {i k j : Nat} {b bj : D.Block} {os : List D.JOp} {q : Nat × Nat} :
      cfg[i]? = some b → k = b.ops.length → j ∈ b.succs → cfg[j]? = some bj →
      Walk cfg (j, 0) os q → Walk cfg (i, k) os q

/-- A walk, checked: from `P` the graph runs exactly `os` and can stand at
    `Q`, within `n` moves. At a block's end it tries each successor. -/
def wk (cfg : D.CFG) : Nat → Nat × Nat → List D.JOp → Nat × Nat → Bool
  | 0, p, os, q => os.isEmpty && p == q
  | n + 1, (i, k), os, q =>
    (os.isEmpty && (i, k) == q) ||
    match cfg[i]? with
    | none => false
    | some b =>
      if k < b.ops.length then
        match os with
        | [] => false
        | o :: os' => b.ops[k]? == some o && wk cfg n (i, k + 1) os' q
      else
        k == b.ops.length && b.succs.any (fun j => (cfg[j]?).isSome && wk cfg n (j, 0) os q)

/-- Two positions a body ends at alike: each lies in a block with no
    successor, both returning or both not, no further than its end, with the
    same operations left. A
    walk from either runs the same operations (`Walk.retEq`), so the run
    after it cannot tell them apart: an early return's block and the normal
    end's, where the compiler copies the function's last operations into
    each. -/
def RetEq (cfg : D.CFG) (A B : Nat × Nat) : Prop :=
  ∃ a b, cfg[A.1]? = some a ∧ cfg[B.1]? = some b ∧ a.succs = [] ∧ b.succs = [] ∧
    a.isRet = b.isRet ∧ A.2 ≤ a.ops.length ∧ B.2 ≤ b.ops.length ∧ a.ops.drop A.2 = b.ops.drop B.2

/-- The same position, or one a body ends at alike. -/
def AtEq (cfg : D.CFG) (A B : Nat × Nat) : Prop := A = B ∨ RetEq cfg A B

/-- `AtEq`, by evaluation. -/
def atEqB (cfg : D.CFG) (A B : Nat × Nat) : Bool :=
  A == B ||
    match cfg[A.1]?, cfg[B.1]? with
    | some a, some b => a.succs.isEmpty && b.succs.isEmpty && a.isRet == b.isRet &&
        decide (A.2 ≤ a.ops.length) &&
        decide (B.2 ≤ b.ops.length) && a.ops.drop A.2 == b.ops.drop B.2
    | _, _ => false

/-- The body shape of a source statement, if it has one; a call's registers
    are read off `regs` at its result binding (the extractor's loads), and a
    free's register off `fregs` at the slot it frees. -/
def SK.ofStmt (regs : Var → List Var) (fregs : Var → Option Var) : Stmt → Option SK
  | .skip => some .skip
  | .seq a b =>
    match SK.ofStmt regs fregs a, SK.ofStmt regs fregs b with
    | some a', some b' => some (.seq a' b')
    | _, _ => none
  | .letv x (.new t) (.letv kv (.expr (.lit 0)) (.letv p (.pair q' k')
      (.letv y (.lockNew (.prod (.vec el') .int) p') s0))) =>
    if x == q' && kv == k' && p == p' && t == el' &&
        x != kv && x != p && x != y && kv != p && kv != y && p != y then
      (SK.ofStmt regs fregs s0).map (.letChanNew x kv p y t)
    else none
  | .letv x (.new t) s => (SK.ofStmt regs fregs s).map (.letNew x t)
  | .letv x (.undef t) s => (SK.ofStmt regs fregs s).map (.letUndef x t)
  | .letv x (.chanSend a y) s => (SK.ofStmt regs fregs s).map (.letChanSend x a y)
  | .letv x (.chanRecv w a) s => (SK.ofStmt regs fregs s).map (.letChanRecv x w a)
  | .letv x (.chanClose a) s => (SK.ofStmt regs fregs s).map (.letChanClose x a)
  | .letv x (.expr e) s => (SK.ofStmt regs fregs s).map (.letExpr x e)
  | .letv x (.view y) s => (SK.ofStmt regs fregs s).map (.letLend x (.view y))
  | .letv x (.fst y) s => (SK.ofStmt regs fregs s).map (.letLend x (.fst y))
  | .letv x (.snd y) s => (SK.ofStmt regs fregs s).map (.letLend x (.snd y))
  | .letv x (.field p y) s => (SK.ofStmt regs fregs s).map (.letLend x (.field p y))
  | .letv x (.borrow y) s => (SK.ofStmt regs fregs s).map (.letLend x (.borrow y))
  | .letv x (.at y i) s => (SK.ofStmt regs fregs s).map (.letLend x (.at y i))
  | .letv x (.sat y i) s => (SK.ofStmt regs fregs s).map (.letLend x (.sat y i))
  | .letv x (.getl y) s => (SK.ofStmt regs fregs s).map (.letLend x (.getl y))
  | .letv x (.getr y) s => (SK.ofStmt regs fregs s).map (.letLend x (.getr y))
  | .letv x (.slit bs) s => (SK.ofStmt regs fregs s).map (.letLend x (.slit bs))
  | .letv x (.pair y z) s => (SK.ofStmt regs fregs s).map (.letMake x (.pair y z))
  | .letv x (.pack fs te ms y cs) s => (SK.ofStmt regs fregs s).map (.letMake x (.pack fs te ms y cs))
  | .letv x (.inl y b) s => (SK.ofStmt regs fregs s).map (.letMake x (.inl y b))
  | .letv x (.inr a y) s => (SK.ofStmt regs fregs s).map (.letMake x (.inr a y))
  | .letv x (.var y) s => (SK.ofStmt regs fregs s).map (.letVar x y)
  | .letd x f (.pair y z) s => (SK.ofStmt regs fregs s).map (.letdMake x f (.pair y z))
  | .letd x f (.pack fs te ms y cs) s => (SK.ofStmt regs fregs s).map (.letdMake x f (.pack fs te ms y cs))
  | .letd x f (.inl y b) s => (SK.ofStmt regs fregs s).map (.letdMake x f (.inl y b))
  | .letd x f (.inr a y) s => (SK.ofStmt regs fregs s).map (.letdMake x f (.inr a y))
  | .letd x f (.var y) s => (SK.ofStmt regs fregs s).map (.letdVar x f y)
  | .ite c a b =>
    match SK.ofStmt regs fregs a, SK.ofStmt regs fregs b with
    | some a', some b' => some (.ite c a' b')
    | _, _ => none
  | .while c s => (SK.ofStmt regs fregs s).map (.while c)
  | .scope x s => (SK.ofStmt regs fregs s).map (.scope x)
  | .rbind p s => (SK.ofStmt regs fregs s).map (.rbind p)
  | .letcall x f args s => (SK.ofStmt regs fregs s).map (.letcall x f args (regs x))
  | .callc x c j σ zs s => (SK.ofStmt regs fregs s).map (.callc x c j σ zs (regs x))
  | .block s => (SK.ofStmt regs fregs s).map .block
  | .exit n => some (.exit n)
  | .assign x (.expr e) => some (.assignExpr x e)
  | .assign x (.var y) => some (.assignVar x y)
  | .loop s => (SK.ofStmt regs fregs s).map .loop
  | .push x y => some (.push x y)
  | .free x => (fregs x).map (.free x)
  | .edit b x e => some (.edit b x e)
  | .panic => some .panic
  | _ => none

end D.Tie

/-! ## From `D.Shadow` -/

namespace D.Tie

open A2

/-- `a` and `b` agree but on the values and drop flags of the slots of `K`,
    and on the journal unless `J` is false. -/
structure Ag (J : Bool) (K : List D.Slot) (a b : D.JState) : Prop where
  live : a.live = b.live
  lentB : a.lentB = b.lentB
  next : a.fr.next = b.fr.next
  val : ∀ x, x ∉ K → a.fr.val x = b.fr.val x
  flg : ∀ x, x ∉ K → a.fr.flg x = b.fr.flg x
  jr : J = true → a.jr = b.jr

/-- The slots whose value or flag decides what an operation does to the live
    blocks or the frame. A `read` and a panic point change nothing when they
    pass, so they read none here. -/
def _root_.D.JOp.rd : D.JOp → List D.Slot
  | .clr s | .sink s | .drop s | .dropForce s => [s]
  | .copy _ s => [s]
  | _ => []

/-- The slot an operation makes afresh: its value and flag after it do not
    depend on what they were. -/
def _root_.D.JOp.made : D.JOp → Option D.Slot
  | .new s | .put s | .lent s => some s
  | .copy d _ => some d
  | _ => none

/-- The slots that may differ after the operation runs on both sides. -/
def _root_.D.JOp.after (o : D.JOp) (K : List D.Slot) : List D.Slot :=
  match o.made with
  | some d => K.filter (· != d)
  | none => K

/-- An operation that changes no live or lent block, no counter and (when
    `J`) no journal entry: it may run on one side only. -/
def _root_.D.JOp.quiet (J : Bool) : D.JOp → Bool
  | .copy _ _ | .off _ | .put _ | .read _ | .panicPt => true
  | .jpush _ _ | .jforget _ => !J
  | _ => false

/-- The slot a quiet operation writes. -/
def _root_.D.JOp.wr : D.JOp → Option D.Slot
  | .copy d _ | .off d | .put d => some d
  | _ => none

/-- The slots that may differ after a quiet operation runs on one side. -/
def _root_.D.JOp.taint (o : D.JOp) (K : List D.Slot) : List D.Slot :=
  match o.wr with
  | some d => d :: K
  | none => K

/-- An operation that neither reads nor writes the journal. -/
def _root_.D.JOp.jfree : D.JOp → Bool
  | .jpush _ _ | .jforget _ | .panicPt => false
  | _ => true

/-- The slots of `Z` have their drop flag off in `a`. -/
def Off (Z : List D.Slot) (a : D.JState) : Prop := ∀ x ∈ Z, a.fr.flg x = false

/-- The slots with their flag off after the operation, from those `Z` with
    their flag off before: `put`, `lent`, `off` and `clr` leave the slot's
    flag off, `new` sets it, a `copy` takes its source's. -/
def _root_.D.JOp.zs (o : D.JOp) (Z : List D.Slot) : List D.Slot :=
  match o with
  | .new s => Z.filter (· != s)
  | .put s | .lent s | .off s | .clr s => s :: Z
  | .copy d s => if Z.contains s then d :: Z else Z.filter (· != d)
  | _ => Z

/-- The ideal run's `drop x` against the emitted run's `dropForce x`, on a
    slot that may not differ. -/
def forceB (K : List D.Slot) : D.JOp → D.JOp → Bool
  | .drop x, .dropForce y => x == y && !K.contains x
  | _, _ => false

/-- The ideal run's `drop x` of a slot whose flag is off. -/
def goneB (Z : List D.Slot) : D.JOp → Bool
  | .drop x => Z.contains x
  | _ => false

/-- A shadow, decided in one pass with at most `n` moves: the same operation
    on both sides where it may run there, else a scope end (`dropForce` for
    the ideal `drop`, or nothing for the `drop` of a slot whose flag is off),
    else the emitted side's quiet operation, else the ideal side's, else a
    registration moved ahead. The slots that may differ and those whose flag
    is off at the end, if it finds one. -/
def shadowB (J : Bool) :
    Nat → List D.Slot → List D.Slot → List D.JOp → List D.JOp → Option (List D.Slot × List D.Slot)
  | _, K, Z, [], [] => some (K, Z)
  | 0, _, _, _, _ => none
  | n + 1, K, Z, p, q =>
    match p, q with
    | o :: p', o' :: q' =>
      if o = o' ∧ o.rd.all (fun s => !K.contains s) then shadowB J n (o.after K) (o.zs Z) p' q'
      else if forceB K o o' then shadowB J n K Z p' q'
      else if o'.quiet J then shadowB J n (o'.taint K) Z p q'
      else if goneB Z o then shadowB J n K Z p' q
      else if o.quiet J then shadowB J n (o.taint K) (o.zs Z) p' q
      else match p' with
        | .jpush s f :: p'' => if o.jfree then shadowB J n K Z (.jpush s f :: o :: p'') q else none
        | _ => none
    | [], o' :: q' => if o'.quiet J then shadowB J n (o'.taint K) Z [] q' else none
    | o :: p', [] =>
      if goneB Z o then shadowB J n K Z p' []
      else if o.quiet J then shadowB J n (o.taint K) (o.zs Z) p' [] else none
    | [], [] => some (K, Z)

/-! ### Register aliases (AGORA-1196)

The compiler often moves a value through a register: it loads the source into
the register (`copy r y`, a quiet operation of the emitted run only) and copies
the register on (`copy x r`), where the ideal run copies the source directly
(`copy x y`). `shadowB` cannot pair the two copies: the register differs, so
the target would differ after them. An alias `(r, y)` says that on the emitted
side the register holds what `y` holds, value and flag, until either is
written. Then the emitted `copy x r` makes `x` what the ideal `copy x y` makes
it, where `y` agrees (`viaB`). `shadowAl` is `shadowB` with the aliases the
emitted run's copies make, and with the ideal run's quiet operations taken
ahead of the emitted run's, so that an ideal copy meets the emitted one it
pairs with. A chunk is checked with `shadowB` first and with `shadowAl` where
that fails (`chunkB`), so every chunk `shadowB` accepts is accepted as before. -/

/-- The slots whose value or flag an operation may change, on the side it runs
    on. A `sink`, a `drop` and a `dropForce` change the live blocks only. -/
def _root_.D.JOp.wrs : D.JOp → List D.Slot
  | .new s | .put s | .lent s | .clr s | .off s => [s]
  | .copy d _ => [d]
  | _ => []

/-- Register aliases: pairs `(r, y)` whose value and flag agree on the emitted
    side. -/
abbrev AL := List (D.Slot × D.Slot)

/-- The aliases an operation leaves alone: those whose slots it does not
    write. -/
def alKill (o : D.JOp) (L : AL) : AL :=
  L.filter (fun p => !o.wrs.contains p.1 && !o.wrs.contains p.2)

/-- The aliases after an operation of the emitted run: those it leaves alone,
    and the one a copy makes. -/
def alStep (o : D.JOp) (L : AL) : AL :=
  match o with
  | .copy r y => (r, y) :: alKill o L
  | _ => alKill o L

/-- A `copy`: the ideal run's copy waits for the emitted run's quiet
    operations, which may load the register it is matched through (`viaB`). -/
def _root_.D.JOp.isCopy : D.JOp → Bool
  | .copy _ _ => true
  | _ => false

/-- The ideal run's `copy d y` against the emitted run's `copy d r`, where `r`
    holds what `y` holds on the emitted side and `y` agrees. -/
def viaB (K : List D.Slot) (L : AL) : D.JOp → D.JOp → Bool
  | .copy d y, .copy d' r => d == d' && L.contains (r, y) && !K.contains y
  | _, _ => false

/-- `shadowB` with register aliases: the same moves and a copy through a
    register (`viaB`), the ideal run's quiet operations ahead of the emitted
    run's, but for a copy, which lets the emitted run's go first. -/
def shadowAl (J : Bool) :
    Nat → List D.Slot → List D.Slot → AL → List D.JOp → List D.JOp →
      Option (List D.Slot × List D.Slot)
  | _, K, Z, _, [], [] => some (K, Z)
  | 0, _, _, _, _, _ => none
  | n + 1, K, Z, L, p, q =>
    match p, q with
    | o :: p', o' :: q' =>
      if o = o' ∧ o.rd.all (fun s => !K.contains s) then
        shadowAl J n (o.after K) (o.zs Z) (alStep o L) p' q'
      else if forceB K o o' then shadowAl J n K Z L p' q'
      else if viaB K L o o' then shadowAl J n (o.after K) (o.zs Z) (alStep o' L) p' q'
      else if goneB Z o then shadowAl J n K Z L p' q
      else if o.quiet J && !(o.isCopy && o'.quiet J) then shadowAl J n (o.taint K) (o.zs Z) L p' q
      else if o'.quiet J then shadowAl J n (o'.taint K) Z (alStep o' L) p q'
      else match p' with
        | .jpush s f :: p'' => if o.jfree then shadowAl J n K Z L (.jpush s f :: o :: p'') q else none
        | _ => none
    | [], o' :: q' => if o'.quiet J then shadowAl J n (o'.taint K) Z (alStep o' L) [] q' else none
    | o :: p', [] =>
      if goneB Z o then shadowAl J n K Z L p' []
      else if o.quiet J then shadowAl J n (o.taint K) (o.zs Z) L p' [] else none
    | [], [] => some (K, Z)

end D.Tie

/-! ## From `D.ShadowEmb` -/

namespace D.Tie

open A2

/-- What a position promises of the two runs: the slots that may differ
    (`.1`) and those whose flag is off on the ideal side (`.2`). -/
abbrev SZ := List D.Slot × List D.Slot

/-- `x` promises at least what `y` does: no more slots may differ, and no
    fewer have their flag off. -/
def SZ.le (x y : SZ) : Prop := (∀ s ∈ x.1, s ∈ y.1) ∧ (∀ s ∈ y.2, s ∈ x.2)

/-- `SZ.le`, by evaluation. -/
def SZ.leB (x y : SZ) : Bool := x.1.all (fun s => y.1.contains s) && y.2.all (fun s => x.2.contains s)

/-- `ShRun J A p q B`: from states agreeing but on `A.1`, with the slots of
    `A.2` off on the ideal side, the ideal operations `p` and the emitted
    `q`, when both run and the emitted run's every `dropForce` is on a set
    flag, end agreeing but on `B.1`, with the slots of `B.2` off. -/
def ShRun (J : Bool) (A : SZ) (p q : List D.JOp) (B : SZ) : Prop :=
  ∀ (a b a' b' : D.JState), Ag J A.1 a b → Off A.2 a → runJOps p a = some a' →
    runJOps q b = some b' → D.runJCPreF q b = true → Ag J B.1 a' b' ∧ Off B.2 a'

/-- The ideal chunk of a scope end, by the slot's own bit. -/
def endOps (own : Var → Bool) (x : Var) : List D.JOp :=
  if own x then [.jforget x, .drop x, .off x] else [.drop x, .off x]

/-- The ideal chunk of a `let` from a variable, by the slot's own bit. -/
def varOps (own : Var → Bool) (x y : Var) : List D.JOp :=
  if own x then [.copy x y, .off y, .jpush x x] else [.copy x y, .off y]

/-- The ideal chunk of a `letd` from a variable: when `x` gains a drop flag
    from a heapless unflagged source `y`, `new x; jpush x x`; otherwise
    `varOps own x y` (AGORA-1245). -/
def dvarOps (own : Var → Bool) (x y : Var) : List D.JOp :=
  if own x && !own y then [.new x, .jpush x x] else varOps own x y

/-- The ideal chunk of a call: the loads, the sinks, the panic point and the
    result's operations, by the result binding's own bit `o` (the callee's
    `resOwn`, or `false` for a heapless result, AGORA-1255). -/
def callOps (rv : Var → Option Var) (fn : Fn) (o : Bool) (x : Var) (args rs : List Var) :
    List D.JOp :=
  loadsR fn.params args rs ++ (sinksR fn.params args rs ++
    .panicPt :: (resOpsO rv o x ++ resJ o x))

/-- The ideal chunk of a call through a closure package (AGORA-1248): a
    call's, over its interface `sig`'s parameters after the receiver (the
    receiver is `inp` and a capture never `sink`, so the code's own
    parameter list hands over the same, `callc_hand`). -/
def callcOps (rv : Var → Option Var) (sig : Fn) (x : Var) (zs rs : List Var) : List D.JOp :=
  callOps rv { sig with params := sig.params.tail } sig.resOwn x zs rs

/-- The ideal chunk of a free: the slot's block handed over through the
    register `r`, as a `sink` argument's (`loadsR`, `sinksR`). -/
def freeOps (x r : Var) : List D.JOp := [.read x, .copy r x, .off x, .sink r, .off r]

/-- The ideal chunk of an assignment from a variable: into an owning slot,
    what it held is dropped and the owner moved in; into a borrowing one,
    no slot's block or flag changes. -/
def asgOps (own : Var → Bool) (x y : Var) : List D.JOp :=
  if own x then [.drop x, .off x, .copy x y, .off y] else []

/-- A block around a point: its end, what the end promises, and the scopes
    opened inside it so far, innermost first. -/
structure XT where
  pos : Nat × Nat
  sz : SZ
  scopes : List Var

/-- The blocks around a point, innermost first. -/
abbrev XS := List XT

/-- A scope opened inside the innermost block. -/
def XS.push (x : Var) : XS → XS
  | [] => []
  | t :: ts => { t with scopes := x :: t.scopes } :: ts

/-- Where an exit that leaves `n` blocks besides the innermost lands, and what
    that position promises. -/
def tgt (Γ : XS) (n : Nat) : Option ((Nat × Nat) × SZ) := Γ[n]?.map fun t => (t.pos, t.sz)

/-- The ideal ends of the scopes such an exit leaves, innermost first. -/
def exitOps (own : Var → Bool) : XS → Nat → List D.JOp
  | [], _ => []
  | t :: _, 0 => t.scopes.flatMap (endOps own)
  | t :: ts, n + 1 => t.scopes.flatMap (endOps own) ++ exitOps own ts n

/-- The body cannot end normally: every way through it takes an exit. An
    exit; a loop with no condition; a sequence whose either part cannot; a
    branch whose arms both cannot; a binding or a scope whose body cannot. -/
def SK.noNormal : SK → Bool
  | .exit _ => true
  | .panic => true
  | .loop _ => true
  | .seq a b => a.noNormal || b.noNormal
  | .ite _ a b => a.noNormal && b.noNormal
  | .scope _ s => s.noNormal
  | .letNew _ _ s => s.noNormal
  | .letUndef _ _ s => s.noNormal
  | .letExpr _ _ s => s.noNormal
  | .letLend _ _ s => s.noNormal
  | .letMake _ _ s => s.noNormal
  | .letVar _ _ s => s.noNormal
  | .letcall _ _ _ _ k => k.noNormal
  | .callc _ _ _ _ _ _ k => k.noNormal
  | .letChanNew _ _ _ _ _ s => s.noNormal
  | .letChanSend _ _ _ s => s.noNormal
  | .letChanRecv _ _ _ s => s.noNormal
  | .letChanClose _ _ s => s.noNormal
  | .letdMake _ _ _ s => s.noNormal
  | .letdVar _ _ _ s => s.noNormal
  | .scopeD _ _ s => s.noNormal
  | _ => false

/-- `EmbE J P cfg own rv Γ s A KA C KC`: the body `s`, inside the blocks `Γ`,
    sits in the graph from `A` to `C`, each chunk's emitted operations along a
    walk shadowing its ideal chunk, from the slots `KA` that may differ at `A`
    to `KC` at `C`. A block's end is where an exit of it lands; an exit's
    emitted operations shadow the ends of the scopes it leaves, along a walk
    to its target. -/
inductive EmbE (J : Bool) (P : Prog) (cfg : D.CFG) (own : Var → Bool) (rv : Var → Option Var) :
    XS → SK → Nat × Nat → SZ → Nat × Nat → SZ → Prop
  | skip {Γ : XS} {A : Nat × Nat} {K K' : SZ} : SZ.le K K' → EmbE J P cfg own rv Γ .skip A K A K'
  | seq {Γ : XS} {a b : SK} {A B C : Nat × Nat} {KA KB KC : SZ} :
      EmbE J P cfg own rv Γ a A KA B KB → EmbE J P cfg own rv Γ b B KB C KC →
      EmbE J P cfg own rv Γ (.seq a b) A KA C KC
  | letNew {Γ : XS} {x : Var} {t : Ty} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA [.new x, .jpush x x] q KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letNew x t s) A KA C KC
  /-- AGORA-1280: an owner declared before its value: registered, holding
      nothing -/
  | letUndef {Γ : XS} {x : Var} {t : Ty} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA [.jpush x x] q KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letUndef x t s) A KA C KC
  | letExpr {Γ : XS} {x : Var} {e : Expr} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA [.put x] q KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letExpr x e s) A KA C KC
  /-- a lent binding: a borrowing slot's, as an expression's -/
  | letLend {Γ : XS} {x : Var} {l : Lend} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA [.put x] q KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letLend x l s) A KA C KC
  /-- a heapless compound value binding: no drop flag (`put x`) -/
  | letMake {Γ : XS} {x : Var} {mk : Make} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA [.put x] q KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letMake x mk s) A KA C KC
  | letVar {Γ : XS} {x y : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA (varOps own x y) q KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letVar x y s) A KA C KC
  | scope {Γ : XS} {x : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      EmbE J P cfg own rv (XS.push x Γ) s A KA B KB → Walk cfg B q C →
      ShRun J KB (endOps own x) q KC → EmbE J P cfg own rv Γ (.scope x s) A KA C KC
  /-- a scope whose body cannot end normally: its end runs only on the exits
      that leave it, which shadow it (`exitOps`), so it needs no walk of its
      own -/
  | scopeX {Γ : XS} {x : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} :
      s.noNormal = true → EmbE J P cfg own rv (XS.push x Γ) s A KA B KB →
      EmbE J P cfg own rv Γ (.scope x s) A KA C KC
  /-- an `in` parameter's scope: no exit leaves it (A2 has none through it),
      so its body sits inside the same blocks, and its end is a borrowing
      slot's -/
  | rbind {Γ : XS} {p : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      EmbE J P cfg own rv Γ s A KA B KB → Walk cfg B q C →
      ShRun J KB (endOps own p) q KC → EmbE J P cfg own rv Γ (.rbind p s) A KA C KC
  | ite {Γ : XS} {c : Expr} {a b : SK} {A A1 A2 C : Nat × Nat} {K KC : SZ} :
      Walk cfg A [] A1 → EmbE J P cfg own rv Γ a A1 K C KC →
      Walk cfg A [] A2 → EmbE J P cfg own rv Γ b A2 K C KC →
      EmbE J P cfg own rv Γ (.ite c a b) A K C KC
  /-- a branch whose other arm panics (a bounds check the graph makes inside
      a call): no run that ends normally or takes an exit goes through a
      panic, so the arm that goes on is placed from where the branch starts,
      and the graph needs no edge for it -/
  | iteP {Γ : XS} {c : Expr} {a : SK} {A C : Nat × Nat} {K KC : SZ} :
      EmbE J P cfg own rv Γ a A K C KC → EmbE J P cfg own rv Γ (.ite c a .panic) A K C KC
  /-- a branch on a literal not 0 (`? T`): A2 takes the first arm alone, and
      so does the compiled code, which folds the branch; that arm is placed
      from where the branch starts -/
  | iteL {Γ : XS} {n : Nat} {a b : SK} {A C : Nat × Nat} {K KC : SZ} :
      n ≠ 0 → EmbE J P cfg own rv Γ a A K C KC →
      EmbE J P cfg own rv Γ (.ite (.lit n) a b) A K C KC
  /-- …and on the literal 0 (`? F`): the second arm alone -/
  | iteL0 {Γ : XS} {a b : SK} {A C : Nat × Nat} {K KC : SZ} :
      EmbE J P cfg own rv Γ b A K C KC → EmbE J P cfg own rv Γ (.ite (.lit 0) a b) A K C KC
  | while {Γ : XS} {c : Expr} {s : SK} {A B C : Nat × Nat} {K H : SZ} :
      SZ.le K H → Walk cfg A [] B → EmbE J P cfg own rv Γ s B H A H → Walk cfg A [] C →
      EmbE J P cfg own rv Γ (.while c s) A K C H
  /-- a loop with no condition: its head as a `while`'s, and no way out but an
      exit, so it does not end where it starts -/
  | loop {Γ : XS} {s : SK} {A B C : Nat × Nat} {K H KC : SZ} :
      SZ.le K H → Walk cfg A [] B → EmbE J P cfg own rv Γ s B H A H →
      EmbE J P cfg own rv Γ (.loop s) A K C KC
  | letcall {Γ : XS} {x : Var} {f : Nat} {args rs : List Var} {k : SK} {fn : Fn}
      {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      P[f]? = some fn → Walk cfg A q B → ShRun J KA (callOps rv fn (own x) x args rs) q KB →
      EmbE J P cfg own rv Γ (.scope x (.seq .skip k)) B KB C KC →
      EmbE J P cfg own rv Γ (.letcall x f args rs k) A KA C KC
  | callc {Γ : XS} {x c : Var} {j σ : Nat} {zs rs : List Var} {k : SK} {sig : Fn}
      {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      P[σ]? = some sig → Walk cfg A q B → ShRun J KA (callcOps rv sig x zs rs) q KB →
      EmbE J P cfg own rv Γ (.scope x (.seq .skip k)) B KB C KC →
      EmbE J P cfg own rv Γ (.callc x c j σ zs rs k) A KA C KC
  /-- a block: its end is where an exit of it lands -/
  | block {Γ : XS} {s : SK} {A C : Nat × Nat} {KA KC : SZ} :
      EmbE J P cfg own rv (⟨C, KC, []⟩ :: Γ) s A KA C KC →
      EmbE J P cfg own rv Γ (.block s) A KA C KC
  /-- an exit: the ends of the scopes it leaves, along a walk to its target,
      or to a point the body ends at alike (`AtEq`: an early return's copy of
      the end); it does not end where it starts -/
  | exit {Γ : XS} {n : Nat} {A C T T' : Nat × Nat} {KA KC KT : SZ} {q : List D.JOp} :
      tgt Γ n = some (T, KT) → AtEq cfg T T' → Walk cfg A q T' →
      ShRun J KA (exitOps own Γ n) q KT → EmbE J P cfg own rv Γ (.exit n) A KA C KC
  | assignExpr {Γ : XS} {x : Var} {e : Expr} {A C : Nat × Nat} {KA KC : SZ} {q : List D.JOp} :
      Walk cfg A q C → ShRun J KA [] q KC → EmbE J P cfg own rv Γ (.assignExpr x e) A KA C KC
  | assignVar {Γ : XS} {x y : Var} {A C : Nat × Nat} {KA KC : SZ} {q : List D.JOp} :
      Walk cfg A q C → ShRun J KA (asgOps own x y) q KC →
      EmbE J P cfg own rv Γ (.assignVar x y) A KA C KC
  /-- a push: no slot comes or goes, the emitted operations shadow none -/
  | push {Γ : XS} {x y : Var} {A C : Nat × Nat} {KA KC : SZ} {q : List D.JOp} :
      Walk cfg A q C → ShRun J KA [] q KC → EmbE J P cfg own rv Γ (.push x y) A KA C KC
  /-- a free: the emitted operations shadow the hand-over through `r` -/
  | free {Γ : XS} {x r : Var} {A C : Nat × Nat} {KA KC : SZ} {q : List D.JOp} :
      Walk cfg A q C → ShRun J KA (freeOps x r) q KC →
      EmbE J P cfg own rv Γ (.free x r) A KA C KC
  | edit {Γ : XS} {b : Bool} {x : Var} {e : Edit} {A C : Nat × Nat} {KA KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q C → ShRun J KA [] q KC → EmbE J P cfg own rv Γ (.edit b x e) A KA C KC
  /-- `chan_new` (AGORA-1242): the queue, flag and pair are unowned temporaries
      whose drop flags stay off, and the channel slot `x` is a fresh owner. -/
  | letChanNew {Γ : XS} {q k p x : Var} {el : Ty} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {qs : List D.JOp} :
      Walk cfg A qs B → ShRun J KA [.put q, .put k, .put p, .new x, .jpush x x] qs KB →
      EmbE J P cfg own rv Γ (.scope q (.scope k (.scope p (.scope x s)))) B KB C KC →
      EmbE J P cfg own rv Γ (.letChanNew q k p x el s) A KA C KC
  /-- `chan_send` of a heapless value (AGORA-1242): unowned int result (`put x`). -/
  | letChanSend {Γ : XS} {x a y : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {qs : List D.JOp} :
      Walk cfg A qs B → ShRun J KA [.put x] qs KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letChanSend x a y s) A KA C KC
  /-- `chan_recv` / `chan_try_recv` (AGORA-1242): `[.new x, .jpush x x]` when
      drop-flagged (`own x = true`), `[.put x]` when heapless (`own x = false`). -/
  | letChanRecv {Γ : XS} {x : Var} {w : Bool} {a : Var} {s : SK} {A B C : Nat × Nat}
      {KA KB KC : SZ} {qs : List D.JOp} :
      Walk cfg A qs B →
      ShRun J KA (if own x then [.new x, .jpush x x] else [.put x]) qs KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letChanRecv x w a s) A KA C KC
  /-- `chan_close` (AGORA-1242): unowned int result (`put x`). -/
  | letChanClose {Γ : XS} {x a : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {qs : List D.JOp} :
      Walk cfg A qs B → ShRun J KA [.put x] qs KB →
      EmbE J P cfg own rv Γ (.scope x s) B KB C KC →
      EmbE J P cfg own rv Γ (.letChanClose x a s) A KA C KC
  | letdMake {Γ : XS} {x : Var} {f : Nat} {mk : Make} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA (if own x then [.new x, .jpush x x] else [.put x]) q KB →
      EmbE J P cfg own rv Γ (.scopeD x f s) B KB C KC →
      EmbE J P cfg own rv Γ (.letdMake x f mk s) A KA C KC
  | letdVar {Γ : XS} {x : Var} {f : Nat} {y : Var} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ}
      {q : List D.JOp} :
      Walk cfg A q B → ShRun J KA (dvarOps own x y) q KB →
      EmbE J P cfg own rv Γ (.scopeD x f s) B KB C KC →
      EmbE J P cfg own rv Γ (.letdVar x f y s) A KA C KC
  | scopeD {Γ : XS} {x : Var} {f : Nat} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} {q : List D.JOp} :
      EmbE J P cfg own rv (XS.push x Γ) s A KA B KB → Walk cfg B q C →
      ShRun J KB (endOps own x) q KC → EmbE J P cfg own rv Γ (.scopeD x f s) A KA C KC
  | scopeDX {Γ : XS} {x : Var} {f : Nat} {s : SK} {A B C : Nat × Nat} {KA KB KC : SZ} :
      s.noNormal = true → EmbE J P cfg own rv (XS.push x Γ) s A KA B KB →
      EmbE J P cfg own rv Γ (.scopeD x f s) A KA C KC
  /-- a panic: no lowering of it ends normally, so it ends anywhere -/
  | panic {Γ : XS} {A C : Nat × Nat} {KA KC : SZ} : EmbE J P cfg own rv Γ .panic A KA C KC

/-- A set of slots as a number: bit `x` set for each `x` of `l`. The kernel
    tests a bit of a number in one step; it finds a member of a list by
    walking it. -/
def toMask (l : List D.Slot) : Nat := l.foldr (fun x m => m ||| 2 ^ x) 0

/-- The slots of mask `m`, ascending: slot `i` where bit `i` of `m` is set. -/
def ofMask (m : Nat) : List D.Slot := (List.range (m.log2 + 1)).filter m.testBit

/-- What a position promises, as masks: the slots that may differ (`.1`) and
    those whose flag is off on the ideal side (`.2`), each the bits of a
    number (`SZ.toM`). -/
abbrev SM := Nat × Nat

/-- A promise as masks. -/
def SZ.toM (x : SZ) : SM := (toMask x.1, toMask x.2)

/-- The promise of masks `k`: the slots of each. -/
def SM.sz (k : SM) : SZ := (ofMask k.1, ofMask k.2)

/-- `SZ.le` on masks: no bit of `x.1` outside `y.1`, none of `y.2` outside
    `x.2`. -/
def SM.leB (x y : SM) : Bool := (x.1 ||| y.1) == y.1 && (y.2 ||| x.2) == x.2

/-- Mask `k` with slot `x` added. -/
def mset (k x : Nat) : Nat := k ||| 2 ^ x

/-- Mask `k` without slot `x`. -/
def mclr (k x : Nat) : Nat := k ^^^ (k &&& 2 ^ x)

/-- `JOp.after` on a mask. -/
def _root_.D.JOp.afterM (o : D.JOp) (k : Nat) : Nat :=
  match o.made with
  | some d => mclr k d
  | none => k

/-- `JOp.taint` on a mask. -/
def _root_.D.JOp.taintM (o : D.JOp) (k : Nat) : Nat :=
  match o.wr with
  | some d => mset k d
  | none => k

/-- `JOp.zs` on a mask. -/
def _root_.D.JOp.zsM (o : D.JOp) (z : Nat) : Nat :=
  match o with
  | .new s => mclr z s
  | .put s | .lent s | .off s | .clr s => mset z s
  | .copy d s => if z.testBit s then mset z d else mclr z d
  | _ => z

/-- `forceB` on a mask. -/
def forceM (k : Nat) : D.JOp → D.JOp → Bool
  | .drop x, .dropForce y => x == y && !k.testBit x
  | _, _ => false

/-- `goneB` on a mask. -/
def goneM (z : Nat) : D.JOp → Bool
  | .drop x => z.testBit x
  | _ => false

/-- `shadowB` on masks: the same moves, the slots that may differ and those
    whose flag is off each the bits of a number (`shadowM_toMask`). -/
def shadowM (J : Bool) : Nat → Nat → Nat → List D.JOp → List D.JOp → Option SM
  | _, k, z, [], [] => some (k, z)
  | 0, _, _, _, _ => none
  | n + 1, k, z, p, q =>
    match p, q with
    | o :: p', o' :: q' =>
      if o = o' ∧ o.rd.all (fun s => !k.testBit s) then shadowM J n (o.afterM k) (o.zsM z) p' q'
      else if forceM k o o' then shadowM J n k z p' q'
      else if o'.quiet J then shadowM J n (o'.taintM k) z p q'
      else if goneM z o then shadowM J n k z p' q
      else if o.quiet J then shadowM J n (o.taintM k) (o.zsM z) p' q
      else match p' with
        | .jpush s f :: p'' => if o.jfree then shadowM J n k z (.jpush s f :: o :: p'') q else none
        | _ => none
    | [], o' :: q' => if o'.quiet J then shadowM J n (o'.taintM k) z [] q' else none
    | o :: p', [] =>
      if goneM z o then shadowM J n k z p' []
      else if o.quiet J then shadowM J n (o.taintM k) (o.zsM z) p' [] else none
    | [], [] => some (k, z)

/-- `viaB` on a mask. -/
def viaM (k : Nat) (L : AL) : D.JOp → D.JOp → Bool
  | .copy d y, .copy d' r => d == d' && L.contains (r, y) && !k.testBit y
  | _, _ => false

/-- `shadowAl` on masks (`shadowAlM_toMask`); the aliases stay a list. -/
def shadowAlM (J : Bool) : Nat → Nat → Nat → AL → List D.JOp → List D.JOp → Option SM
  | _, k, z, _, [], [] => some (k, z)
  | 0, _, _, _, _, _ => none
  | n + 1, k, z, L, p, q =>
    match p, q with
    | o :: p', o' :: q' =>
      if o = o' ∧ o.rd.all (fun s => !k.testBit s) then
        shadowAlM J n (o.afterM k) (o.zsM z) (alStep o L) p' q'
      else if forceM k o o' then shadowAlM J n k z L p' q'
      else if viaM k L o o' then shadowAlM J n (o.afterM k) (o.zsM z) (alStep o' L) p' q'
      else if goneM z o then shadowAlM J n k z L p' q
      else if o.quiet J && !(o.isCopy && o'.quiet J) then shadowAlM J n (o.taintM k) (o.zsM z) L p' q
      else if o'.quiet J then shadowAlM J n (o'.taintM k) z (alStep o' L) p q'
      else match p' with
        | .jpush s f :: p'' => if o.jfree then shadowAlM J n k z L (.jpush s f :: o :: p'') q else none
        | _ => none
    | [], o' :: q' => if o'.quiet J then shadowAlM J n (o'.taintM k) z (alStep o' L) [] q' else none
    | o :: p', [] =>
      if goneM z o then shadowAlM J n k z L p' []
      else if o.quiet J then shadowAlM J n (o.taintM k) (o.zsM z) L p' [] else none
    | [], [] => some (k, z)

/-- The positions of an emitted embedding, each with the slots that may differ
    there as masks (`SM`), and each chunk's emitted operations. A block's end
    is the body's; an exit's target is its block's. A loop with no condition
    has a `while`'s positions, its head and its body's start, and no edge
    out. -/
inductive EAE where
  | skip
  | seq (B : Nat × Nat) (KB : SM) (a b : EAE)
  | bind (q : List D.JOp) (B : Nat × Nat) (KB : SM) (body : EAE)
  | scope (B : Nat × Nat) (KB : SM) (q : List D.JOp) (body : EAE)
  | ite (A1 A2 : Nat × Nat) (a b : EAE)
  /-- a branch whose second arm panics: the first arm's positions -/
  | iteP (a : EAE)
  /-- a branch on a literal: the positions of the arm it takes -/
  | iteL (a : EAE)
  | while (B : Nat × Nat) (H : SM) (body : EAE)
  | block (body : EAE)
  | exit (q : List D.JOp)
  /-- an exit landing at `T`, a point its target's block ends at alike -/
  | exitAt (q : List D.JOp) (T : Nat × Nat)
  | assign (q : List D.JOp)
deriving Repr

/-- A block around a point as `embBX` carries it: `XT` with its promise as
    masks. -/
structure XTM where
  pos : Nat × Nat
  sz : SM
  scopes : List Var

/-- A block around a point, its promise as masks. -/
def XT.toM (t : XT) : XTM := ⟨t.pos, t.sz.toM, t.scopes⟩

/-- `XS.push`, on blocks carried as masks. -/
def XTM.push (x : Var) : List XTM → List XTM
  | [] => []
  | t :: ts => { t with scopes := x :: t.scopes } :: ts

/-- `tgt`, on blocks carried as masks. -/
def tgtM (Γ : List XTM) (n : Nat) : Option ((Nat × Nat) × SM) := Γ[n]?.map fun t => (t.pos, t.sz)

/-- `exitOps`, on blocks carried as masks. -/
def exitOpsM (own : Var → Bool) : List XTM → Nat → List D.JOp
  | [], _ => []
  | t :: _, 0 => t.scopes.flatMap (endOps own)
  | t :: ts, n + 1 => t.scopes.flatMap (endOps own) ++ exitOpsM own ts n

/-- One chunk, checked: its emitted operations `q` along a walk from `A` to
    `B`, shadowing the ideal `p` from `KA`, with the slots at its end within
    `KB`, all as masks. -/
def chunkB (J : Bool) (cfg : D.CFG) (n : Nat) (A : Nat × Nat) (KA : SM)
    (p q : List D.JOp) (B : Nat × Nat) (KB : SM) : Bool :=
  wk cfg n A q B &&
    ((match shadowM J n KA.1 KA.2 p q with
      | some K' => SM.leB K' KB
      | none => false) ||
     -- (…else through register aliases, AGORA-1196)
     (match shadowAlM J n KA.1 KA.2 [] p q with
      | some K' => SM.leB K' KB
      | none => false))

/-- The emitted embedding inside the blocks `Γ`, checked against the
    positions, with `n` moves allowed per walk and per shadow, each promise as
    masks. -/
def embBX (J : Bool) (P : Prog) (cfg : D.CFG) (own : Var → Bool) (rv : Var → Option Var)
    (n : Nat) : List XTM → SK → EAE → Nat × Nat → SM → Nat × Nat → SM → Bool
  | _, s, .skip, A, KA, C, KC =>
    match s with
    | .skip => A == C && SM.leB KA KC
    | .panic => true
    | _ => false
  | Γ, s, .seq B KB ea eb, A, KA, C, KC =>
    match s with
    | .seq a b =>
      embBX J P cfg own rv n Γ a ea A KA B KB && embBX J P cfg own rv n Γ b eb B KB C KC
    | _ => false
  | Γ, s, .bind q B KB e, A, KA, C, KC =>
    match s with
    | .letNew x _ s =>
      chunkB J cfg n A KA [.new x, .jpush x x] q B KB &&
        embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letUndef x _ s =>
      chunkB J cfg n A KA [.jpush x x] q B KB &&
        embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letExpr x _ s =>
      chunkB J cfg n A KA [.put x] q B KB && embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letLend x _ s =>
      chunkB J cfg n A KA [.put x] q B KB && embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letMake x _ s =>
      chunkB J cfg n A KA [.put x] q B KB && embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letVar x y s =>
      chunkB J cfg n A KA (varOps own x y) q B KB &&
        embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letcall x f args rs k =>
      match P[f]? with
      | some fn =>
        chunkB J cfg n A KA (callOps rv fn (own x) x args rs) q B KB &&
          embBX J P cfg own rv n Γ (.scope x (.seq .skip k)) e B KB C KC
      | none => false
    | .callc x _ _ σ zs rs k =>
      match P[σ]? with
      | some sig =>
        chunkB J cfg n A KA (callcOps rv sig x zs rs) q B KB &&
          embBX J P cfg own rv n Γ (.scope x (.seq .skip k)) e B KB C KC
      | none => false
    | .letChanNew qv k p x _ s =>
      chunkB J cfg n A KA [.put qv, .put k, .put p, .new x, .jpush x x] q B KB &&
        embBX J P cfg own rv n Γ (.scope qv (.scope k (.scope p (.scope x s)))) e B KB C KC
    | .letChanSend x _ _ s =>
      chunkB J cfg n A KA [.put x] q B KB && embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letChanRecv x _ _ s =>
      chunkB J cfg n A KA (if own x then [.new x, .jpush x x] else [.put x]) q B KB &&
        embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letChanClose x _ s =>
      chunkB J cfg n A KA [.put x] q B KB && embBX J P cfg own rv n Γ (.scope x s) e B KB C KC
    | .letdMake x f _ s =>
      chunkB J cfg n A KA (if own x then [.new x, .jpush x x] else [.put x]) q B KB &&
        embBX J P cfg own rv n Γ (.scopeD x f s) e B KB C KC
    | .letdVar x f y s =>
      chunkB J cfg n A KA (dvarOps own x y) q B KB &&
        embBX J P cfg own rv n Γ (.scopeD x f s) e B KB C KC
    | _ => false
  | Γ, s, .scope B KB q e, A, KA, C, KC =>
    match s with
    | .scope x s =>
      if s.noNormal then embBX J P cfg own rv n (XTM.push x Γ) s e A KA B KB
      else embBX J P cfg own rv n (XTM.push x Γ) s e A KA B KB &&
        chunkB J cfg n B KB (endOps own x) q C KC
    | .scopeD x _ s =>
      if s.noNormal then embBX J P cfg own rv n (XTM.push x Γ) s e A KA B KB
      else embBX J P cfg own rv n (XTM.push x Γ) s e A KA B KB &&
        chunkB J cfg n B KB (endOps own x) q C KC
    | .rbind p s =>
      embBX J P cfg own rv n Γ s e A KA B KB && chunkB J cfg n B KB (endOps own p) q C KC
    | _ => false
  | Γ, s, .ite A1 A2 ea eb, A, KA, C, KC =>
    match s with
    | .ite _ a b =>
      wk cfg n A [] A1 && embBX J P cfg own rv n Γ a ea A1 KA C KC && wk cfg n A [] A2 &&
        embBX J P cfg own rv n Γ b eb A2 KA C KC
    | _ => false
  | Γ, s, .iteP e, A, KA, C, KC =>
    match s with
    | .ite _ a .panic => embBX J P cfg own rv n Γ a e A KA C KC
    | _ => false
  | Γ, s, .iteL e, A, KA, C, KC =>
    match s with
    | .ite (.lit k) a b =>
      if k = 0 then embBX J P cfg own rv n Γ b e A KA C KC
      else embBX J P cfg own rv n Γ a e A KA C KC
    | _ => false
  | Γ, s, .while B H e, A, KA, C, KC =>
    match s with
    | .while _ s =>
      SM.leB KA H && KC == H && wk cfg n A [] B && embBX J P cfg own rv n Γ s e B H A H &&
        wk cfg n A [] C
    | .loop s => SM.leB KA H && wk cfg n A [] B && embBX J P cfg own rv n Γ s e B H A H
    | _ => false
  | Γ, s, .block e, A, KA, C, KC =>
    match s with
    | .block s => embBX J P cfg own rv n (⟨C, KC, []⟩ :: Γ) s e A KA C KC
    | _ => false
  | Γ, s, .exit q, A, KA, _, _ =>
    match s with
    | .exit k =>
      match tgtM Γ k with
      | some (T, KT) => chunkB J cfg n A KA (exitOpsM own Γ k) q T KT
      | none => false
    | _ => false
  | Γ, s, .exitAt q T', A, KA, _, _ =>
    match s with
    | .exit k =>
      match tgtM Γ k with
      | some (T, KT) => atEqB cfg T T' && chunkB J cfg n A KA (exitOpsM own Γ k) q T' KT
      | none => false
    | _ => false
  | _, s, .assign q, A, KA, C, KC =>
    match s with
    | .assignExpr _ _ => chunkB J cfg n A KA [] q C KC
    | .assignVar x y => chunkB J cfg n A KA (asgOps own x y) q C KC
    | .push _ _ => chunkB J cfg n A KA [] q C KC
    | .free x r => chunkB J cfg n A KA (freeOps x r) q C KC
    | .edit _ _ _ => chunkB J cfg n A KA [] q C KC
    | _ => false

/-- The emitted embedding of a whole body, checked against the positions,
    with `n` moves allowed per walk and per shadow: no block around it, the
    promises at its ends read into masks. -/
def embBE (J : Bool) (P : Prog) (cfg : D.CFG) (own : Var → Bool) (rv : Var → Option Var)
    (n : Nat) (s : SK) (e : EAE) (A : Nat × Nat) (KA : SZ) (C : Nat × Nat) (KC : SZ) : Bool :=
  embBX J P cfg own rv n [] s e A KA.toM C KC.toM

/-- The caller's slots it names. -/
def SK.vars : SK → List Var
  | .skip => []
  | .seq a b => a.vars ++ b.vars
  | .letNew x _ s => x :: s.vars
  | .letUndef x _ s => x :: s.vars
  | .letExpr x _ s => x :: s.vars
  | .letLend x _ s => x :: s.vars
  | .letMake x mk s => x :: (mk.args ++ s.vars)
  | .letVar x y s => x :: y :: s.vars
  | .scope x s => x :: s.vars
  | .rbind p s => p :: s.vars
  | .ite _ a b => a.vars ++ b.vars
  | .while _ s => s.vars
  | .letcall x _ args _ k => x :: (args ++ k.vars)
  | .callc x c _ _ zs _ k => x :: c :: (zs ++ k.vars)
  | .mid x _ _ _ _ k => x :: k.vars
  | .wrapEnd _ _ b => b.vars
  | .dtor _ _ k => k.vars
  | .block s => s.vars
  | .exit _ => []
  | .assignExpr x _ => [x]
  | .assignVar x y => [x, y]
  | .loop s => s.vars
  | .push x y => [x, y]
  | .free x _ => [x]
  | .edit _ x e => x :: e.vars
  | .letChanNew q k p x _ s => q :: k :: p :: x :: s.vars
  | .chanNewMid _ q k p x _ _ _ s => q :: k :: p :: x :: s.vars
  | .letChanSend x a y s => x :: a :: y :: s.vars
  | .letChanRecv x _ a s => x :: a :: s.vars
  | .letChanClose x a s => x :: a :: s.vars
  | .letdMake x _ mk s => x :: (mk.args ++ s.vars)
  | .letdVar x _ y s => x :: y :: s.vars
  | .scopeD x _ s => x :: s.vars
  | .dtorEnd _ _ _ => []
  | .panic => []

/-- The caller's slots whose ownership the body's steps read or change, which
    the frame relation must hold: `SK.vars` but a call's arguments other than
    its `sink` ones (lent for the call: only a `sink` argument is handed
    over, `loadsR`) and the `Vec` a `push` changes in place (its own bit
    and block stay, `relK_reval`). A callee's `inout` parameter, the
    caller's own slot, may stand only there: the caller's frame holds it
    (AGORA-1199). -/
def SK.ovars (P : Prog) : SK → List Var
  | .skip => []
  | .seq a b => a.ovars P ++ b.ovars P
  | .letNew x _ s => x :: s.ovars P
  | .letUndef x _ s => x :: s.ovars P
  | .letExpr x _ s => x :: s.ovars P
  | .letLend x _ s => x :: s.ovars P
  | .letMake x mk s => x :: (mk.args ++ s.ovars P)
  | .letVar x y s => x :: y :: s.ovars P
  | .scope x s => x :: s.ovars P
  | .rbind p s => p :: s.ovars P
  | .ite _ a b => a.ovars P ++ b.ovars P
  | .while _ s => s.ovars P
  | .letcall x f args _ k =>
      x :: ((match P[f]? with
        | some fn => sinkArgs fn.params args
        | none => args) ++ k.ovars P)
  | .callc x _ _ σ zs _ k =>
      x :: ((match P[σ]? with
        | some sig => sinkArgs sig.params.tail zs
        | none => zs) ++ k.ovars P)
  | .mid x _ _ _ _ k => x :: k.ovars P
  | .wrapEnd _ _ b => b.ovars P
  | .dtor _ _ k => k.ovars P
  | .block s => s.ovars P
  | .exit _ => []
  | .assignExpr x _ => [x]
  | .assignVar x y => [x, y]
  | .loop s => s.ovars P
  | .push _ y => [y]
  | .free x _ => [x]
  | .edit _ x e => x :: e.vars
  | .letChanNew q k p x _ s => q :: k :: p :: x :: s.ovars P
  | .chanNewMid _ q k p x _ _ _ s => q :: k :: p :: x :: s.ovars P
  | .letChanSend x a y s => x :: a :: y :: s.ovars P
  | .letChanRecv x _ a s => x :: a :: s.ovars P
  | .letChanClose x a s => x :: a :: s.ovars P
  | .letdMake x _ mk s => x :: (mk.args ++ s.ovars P)
  | .letdVar x _ y s => x :: y :: s.ovars P
  | .scopeD x _ s => x :: s.ovars P
  | .dtorEnd _ _ _ => []
  | .panic => []

theorem SK.ovars_sub (P : Prog) : ∀ (s : SK), ∀ v ∈ s.ovars P, v ∈ s.vars
  | .skip, v, h => h
  | .seq a b, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_append] at h ⊢
    exact h.imp (SK.ovars_sub P a v) (SK.ovars_sub P b v)
  | .letNew x _ s, v, h | .letUndef x _ s, v, h | .letExpr x _ s, v, h | .letLend x _ s, v, h | .scope x s, v, h
  | .rbind x s, v, h | .mid x _ _ _ _ s, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_cons] at h ⊢
    exact h.imp id (SK.ovars_sub P s v)
  | .letMake x mk s, v, h | .letdMake x _ mk s, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_cons, List.mem_append] at h ⊢
    exact h.imp id (Or.imp id (SK.ovars_sub P s v))
  | .letVar x y s, v, h | .letdVar x _ y s, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_cons] at h ⊢
    exact h.imp id (Or.imp id (SK.ovars_sub P s v))
  | .scopeD x _ s, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_cons] at h ⊢
    exact h.imp id (SK.ovars_sub P s v)
  | .dtorEnd _ _ _, _, h => h
  | .ite _ a b, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_append] at h ⊢
    exact h.imp (SK.ovars_sub P a v) (SK.ovars_sub P b v)
  | .while _ s, v, h | .dtor _ _ s, v, h | .block s, v, h | .loop s, v, h | .wrapEnd _ _ s, v, h =>
    SK.ovars_sub P s v h
  | .letcall x f args _ k, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_cons, List.mem_append] at h ⊢
    refine h.imp id (Or.imp ?_ (SK.ovars_sub P k v))
    split
    · exact sinkArgs_sub
    · exact id
  | .callc x c _ σ zs _ k, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_cons, List.mem_append] at h ⊢
    refine h.imp id (fun h' => .inr (h'.imp ?_ (SK.ovars_sub P k v)))
    split
    · exact sinkArgs_sub
    · exact id
  | .exit _, v, h | .assignExpr _ _, v, h | .assignVar _ _, v, h | .edit _ _ _, v, h
  | .free _ _, v, h | .panic, v, h => h
  | .letChanNew q k p x _ s, v, h | .chanNewMid _ q k p x _ _ _ s, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_cons] at h ⊢
    exact h.imp id (Or.imp id (Or.imp id (Or.imp id (SK.ovars_sub P s v))))
  | .letChanSend x a y s, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_cons] at h ⊢
    exact h.imp id (Or.imp id (Or.imp id (SK.ovars_sub P s v)))
  | .letChanRecv x _ a s, v, h | .letChanClose x a s, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_cons] at h ⊢
    exact h.imp id (Or.imp id (SK.ovars_sub P s v))
  | .push x y, v, h => by
    simp only [SK.ovars, SK.vars, List.mem_cons, List.not_mem_nil, or_false] at h ⊢
    exact .inr h

/-- Variables bound to heapless-element channels in `s` (via `letChanNew` /
    `chanNewMid` with `el.isHeapless = true`). -/
def SK.hlVars : SK → List Var
  | .seq a b => a.hlVars ++ b.hlVars
  | .ite _ a b => a.hlVars ++ b.hlVars
  | .letChanNew _ _ _ x el s => if el.isHeapless then x :: s.hlVars else s.hlVars
  | .chanNewMid _ _ _ _ x el _ _ s => if el.isHeapless then x :: s.hlVars else s.hlVars
  | .scope _ s | .rbind _ s | .while _ s | .block s | .loop s
  | .letNew _ _ s | .letUndef _ _ s | .letExpr _ _ s | .letLend _ _ s | .letMake _ _ s
  | .letVar _ _ s | .letcall _ _ _ _ s | .callc _ _ _ _ _ _ s | .mid _ _ _ _ _ s | .wrapEnd _ _ s | .dtor _ _ s
  | .letChanSend _ _ _ s | .letChanRecv _ _ _ s | .letChanClose _ _ s
  | .letdMake _ _ _ s | .letdVar _ _ _ s | .scopeD _ _ s => s.hlVars
  | _ => []

/-- `SK.Calls` as a check, carrying `hl` (variables known to hold heapless-element
    channels so `chanRecv` with `own x = false` is sound). Heapless channels
    created inside a loop body are intentionally unsupported (`s.hlVars` disjoint
    from `s.vars`, which `tv_embed.nu` mirrors) so `hl` grows monotonically across
    steps without needing per-iteration fact retraction. -/
def SK.callsHlB (P : Prog) (S R : List Var) (own : Var → Bool) (hl : List Var) : SK → Bool
  | .skip => true
  | .seq a b => a.callsHlB P S R own hl && b.callsHlB P S R own hl &&
      a.hlVars.all (fun v => !b.vars.contains v)
  | .letNew x _ s => own x && !hl.contains x && s.callsHlB P S R own hl
  | .letUndef x _ s => own x && !hl.contains x && s.callsHlB P S R own hl
  | .letExpr x _ s => !own x && !hl.contains x && s.callsHlB P S R own hl
  | .letLend x _ s => !own x && !hl.contains x && s.callsHlB P S R own hl
  | .letMake x mk s => !own x && !hl.contains x && mk.args.all (fun y => !own y) &&
      s.callsHlB P S R own hl
  | .letVar x y s => own x == own y && !hl.contains x && s.callsHlB P S R own hl
  | .scope _ s => s.callsHlB P S R own hl
  | .rbind _ s => s.callsHlB P S R own hl
  | .ite _ a b => a.callsHlB P S R own hl && b.callsHlB P S R own hl
  | .while _ s => s.callsHlB P S R own hl && s.hlVars.all (fun v => !s.vars.contains v)
  | .letcall x f args rs k =>
      !hl.contains x &&
      (match P[f]? with
       | some fn => (own x == fn.resOwn || (!own x && fn.resTy.isHeapless)) &&
           (sinkArgs fn.params args).all own &&
           (inoutArgsK fn.params args).all (fun a => (!S.contains a || own a) && !hl.contains a) &&
           -- (AGORA-1528: a channel no block tracks is no argument written back)
           fn.thruBk.all (fun p => args[p]?.all fun a => !hl.contains a)
       | none => false) &&
        rs.length == args.length && decide rs.Nodup && rs.all (fun r => R.contains r) &&
        k.callsHlB P S R own hl
  | .callc x _ _ σ zs rs k =>
      !hl.contains x &&
      (match P[σ]? with
       | some sig => own x == sig.resOwn &&
           (sinkArgs sig.params.tail zs).all own &&
           (inoutArgsK sig.params.tail zs).all (fun a => (!S.contains a || own a) && !hl.contains a)
       | none => false) &&
        rs.length == zs.length && decide rs.Nodup && rs.all (fun r => R.contains r) &&
        k.callsHlB P S R own hl
  | .mid x fn _ w _ k => (own x == fn.resOwn || (!own x && fn.resTy.isHeapless)) &&
      !hl.contains x && k.callsHlB P S R own hl &&
      (match w with
       | some (_, q) => !S.contains q
       | none => true)
  | .wrapEnd _ rb b =>
      (match rb with
       | some q => !S.contains q
       | none => true) && b.callsHlB P S R own hl
  | .dtor _ _ k => k.callsHlB P S R own hl
  | .block s => s.callsHlB P S R own hl
  | .exit _ => true
  | .assignExpr x _ => !own x && !hl.contains x
  | .assignVar x y => x != y && own x == own y && !hl.contains x
  | .loop s => s.callsHlB P S R own hl && s.hlVars.all (fun v => !s.vars.contains v)
  | .push _ y => !own y
  | .free x r => own x && R.contains r
  | .edit _ _ e => match e with | .push y => !own y | .trunc _ => true | .set _ y => !own y
  | .letChanNew q k p x el s =>
      q != k && q != p && q != x && k != p && k != x && p != x &&
      !hl.contains q && !hl.contains k && !hl.contains p && !hl.contains x &&
      !own q && !own k && !own p && own x &&
      s.callsHlB P S R own (if el.isHeapless then x :: hl else hl)
  | .chanNewMid _ q k p x el _ _ s =>
      q != k && q != p && q != x && k != p && k != x && p != x &&
      !hl.contains q && !hl.contains k && !hl.contains p && !hl.contains x &&
      !own q && !own k && !own p && own x &&
      s.callsHlB P S R own (if el.isHeapless then x :: hl else hl)
  | .letChanSend x _ y s => !own x && !own y && !hl.contains x && s.callsHlB P S R own hl
  | .letChanRecv x _ a s => (own x || hl.contains a) && !hl.contains x && s.callsHlB P S R own hl
  | .letChanClose x _ s => !own x && !hl.contains x && s.callsHlB P S R own hl
  | .letdMake x _ mk s => !hl.contains x && mk.args.all (fun y => !own y) &&
      s.callsHlB P S R own hl
  | .letdVar x _ y s => (!own y || own x) && !hl.contains x && s.callsHlB P S R own hl
  | .scopeD _ _ s => s.callsHlB P S R own hl
  | .dtorEnd _ _ _ => true
  | .panic => true

/-- `SK.Calls` as a check: each call names a function of `P` and a register
    per argument, among `R`, the registers distinct; each `sink` argument and
    each `inout` argument in `S` is drop-flagged (`own`); each binding's own
    bit is the one `own` gives it (`D.Tie.SK.callsB_sound`). -/
def SK.callsB (P : Prog) (S R : List Var) (own : Var → Bool) (s : SK) : Bool :=
  s.callsHlB P S R own []

/-- A slot that may differ at the end is a register or off on the ideal side. -/
def endB (R : List D.Slot) (KC : SZ) : Bool := KC.1.all fun x => R.contains x || KC.2.contains x

/-- No block of the graph registers a slot in the journal. -/
def noJpushB (cfg : D.CFG) : Bool :=
  cfg.all fun b => b.ops.all fun o => match o with | .jpush _ _ => false | _ => true

end D.Tie

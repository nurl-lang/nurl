module
public import K.Loops
public meta import Lean

public meta section

/-!
# A definition's second form, for the kernel to run (AGORA-1407)

A certificate's checks are decided by the kernel's own evaluator
(`decide +kernel`), which is not a compiler. Three habits of it cost most of
the time a check of `C/Elab.lean` took (measured on examples/find.nu):

* it unfolds a function by copying its whole body with the arguments put in,
  and then runs one branch of it: 71 % of what it copied;
* it reduces an argument when it is asked for, and forgets the steps on the
  way: a third of all unfoldings were of an expression unfolded before, nearly
  all of them a fold's value (`K/Loops.lean`, `foldlS`);
* a recursion over a list goes through `List.brecOn`, two steps of the
  recursor an element, and each step writes the recursor's rule out anew for
  its universes.

`kernel_form f` writes a second definition for `f` and for every definition
`f` reaches, in which

* a match is the recursor it comes down to, and a branch or a function handed
  on that is long enough is a constant of its own, applied to what it needs:
  what does not run is one name;
* a fold brings its value to a constructor at every step, and the list
  functions are those of `C/Fast.lean` and `K/Loops.lean`, written out where
  they are used;
* an instance's function (`==`, `++`, `>>=`) is the function itself, and a
  number is a number.

**Nothing here is trusted.** Every new definition comes with a theorem that it
equals the old one, which the kernel checks like any other, and the last of
them is what the command is for: `K.f_eq : K.f = f`, and
`K.f_of : K.f x … = b → f x … = b`. A mistake in this file is an error of the
build, or a form that is slower than it might be; it cannot make a false
theorem. (This file is the one place beside the proof that imports Lean's own
code, which could put a declaration into the environment past the kernel:
`check.sh` keeps the proof's libraries from importing it, reads it for the
ways there are to do that, and has the kernel replay every declaration of the
library's other modules.)

Who changes a definition the kernel runs need not know of any of this. Where
the pass cannot follow, the definition stays as it is and is used so;
`kernel_form?` says which.
-/

open Lean Meta Elab Command

namespace K.Pass

/-- What the kernel computes itself, on numbers: used as it is. -/
def builtin : List Name := [``Nat.add, ``Nat.sub, ``Nat.mul, ``Nat.div, ``Nat.mod, ``Nat.gcd, ``Nat.beq, ``Nat.ble,
  ``Nat.land, ``Nat.lor, ``Nat.xor, ``Nat.shiftLeft, ``Nat.shiftRight, ``Nat.pow, ``Nat.log2]

/-- `@g = @f`: `g` stands for `f`. -/
def standIns : List Name := [``List.anyK_eq, ``List.allK_eq, ``List.foldlK_eq, ``List.foldrK_eq, ``List.containsK_eq,
  ``List.filterK_eq, ``List.mapK_eq, ``List.findK?_eq, ``List.appendK_eq, ``List.reverseK_eq, ``Option.mapK_eq,
  ``List.lengthK_eq, ``List.filterMapK_eq, ``List.beqK_eq, ``List.getK_eq, ``List.dropK_eq, ``List.takeK_eq,
  ``List.reverseAuxK_eq, ``List.recB_eq, ``Nat.recB_eq]

/-- Written out where they are used, and where their list is among the
    arguments. (A walk over a list that is a constant stays a call: the kernel
    would run it to see that nothing changed.) -/
def loops : List (Name × Nat) := [(``List.anyK, 1), (``List.allK, 1), (``List.foldlK, 4), (``List.foldrK, 4),
  (``List.containsK, 2), (``List.filterK, 2), (``List.mapK, 3), (``List.findK?, 2), (``List.appendK, 1),
  (``List.reverseK, 1), (``Option.mapK, 3), (``List.lengthK, 1), (``List.filterMapK, 3), (``List.beqK, 2),
  (``List.getK, 1), (``List.dropK, 2), (``List.takeK, 2), (``List.reverseAuxK, 1), (``List.foldlS, 5),
  (``List.forceK, 2), (``Option.forceK, 3), (``Prod.forceK, 5), (``Bool.forceK, 1), (``K.carry, 2)]

/-- The recursions, and where the step is among the arguments: written out as
    walks are, and the step with them (`steps`). -/
def recursions : List (Name × Nat) := [(``List.recB, 3), (``Nat.recB, 2)]

/-- The choices written with a name of their own: how many arguments each
    takes, and which of them are branches. -/
def choices : List (Name × Nat × List Nat) := [(``and, 2, [1]), (``or, 2, [1]), (``not, 1, []), (``cond, 4, [2, 3]),
  (``ite, 5, [3, 4]), (``dite, 5, [3, 4])]

/-- A branch is worth a constant of its own from this many copied terms on,
    beside what naming it costs. -/
def slack : Nat := 8

/-- How long the kernel may take to see that a definition's new form is the
    old one (in thousands of the allocations it counts itself, so the answer
    is the same on every machine). A match it cannot decide makes it evaluate
    what is matched as far as that goes, which on a word known in part is a
    long way; such a definition keeps its form. -/
def budget : Nat := 1000

structure St where
  /-- Which definition stands for a constant (none: it stays). -/
  done : Std.HashMap (Name × List Level) (Option Name) := {}
  /-- What an instance's function is, and the theorem that says so. -/
  insts : Std.HashMap Expr (Option (Expr × Name)) := {}
  /-- Names given so far, and the one the next branches go under. -/
  next : Nat := 0
  base : Name := .anonymous
  lifted : Nat := 0
  /-- A recursion's step (`f._f`) as it was before its branches were set apart. -/
  steps : Std.HashMap Name Expr := {}
  /-- What stayed as it was: in which of the two steps, and why. -/
  left : Array (Name × String × String) := #[]

abbrev M := StateRefT St MetaM

/-- The definitions a module wrote, for the modules after it. -/
initialize forms : SimplePersistentEnvExtension (Name × List Level × Name) (Std.HashMap (Name × List Level) Name) ←
  registerSimplePersistentEnvExtension {
    addEntryFn := fun m (c, ls, f) => m.insert (c, ls) f
    addImportedFn := fun es => es.foldl (init := {}) fun m a => a.foldl (init := m) fun m (c, ls, f) => m.insert (c, ls) f }

/-- A name for the `n`-th definition of this module, `c`'s. -/
def named (c : String) : M Name := do
  let env ← getEnv
  let mut n := (← get).next
  -- (an earlier command of the module has used some)
  while env.contains (env.mainModule.str s!"{c}_{n}") do n := n + 1
  modify fun s => { s with next := n + 1 }
  return env.mainModule.str s!"{c}_{n}"

/-- A definition, its body there for the kernel in the modules that import it.
    (Checked here and now: `write` goes on without one that is refused.) -/
def addDef (name : Name) (type value : Expr) (hints : ReducibilityHints) : MetaM Unit :=
  withOptions (Elab.async.set · false) do
    addDecl (forceExpose := true) (.defnDecl { name, levelParams := [], type, value, hints, safety := .safe })

def addThm (name : Name) (type value : Expr) : MetaM Unit :=
  addDecl (.thmDecl { name, levelParams := [], type, value })

/-- `name : new = old`, by the kernel's own comparison, within `budget`. -/
def addSame (name : Name) (new old : Expr) : MetaM Unit := do
  let type ← mkEq new old
  let value ← mkEqRefl new
  withOptions (fun o => Elab.async.set (maxHeartbeats.set o budget) false) (addThm name type value)

/-- `x`, or why not (too long for the kernel among it). -/
def attempt (x : M α) : M (Except String α) :=
  tryCatchRuntimeEx (return .ok (← x)) fun ex => return .error (← ex.toMessageData.toString)

/-! ## Terms -/

/-- `f` at each subterm of `e`, once each. -/
def eachTerm (e : Expr) (f : Expr → MetaM Unit) : MetaM Unit := do
  let mut stack := #[e]
  let mut seen : Std.HashSet Expr := {}
  while !stack.isEmpty do
    let x := stack.back!
    stack := stack.pop
    if seen.contains x then continue
    seen := seen.insert x
    f x
    match x with
    | .app g a => stack := stack.push g |>.push a
    | .lam _ t b _ | .forallE _ t b _ => stack := stack.push t |>.push b
    | .letE _ t v b _ => stack := stack.push t |>.push v |>.push b
    | .mdata _ b | .proj _ _ b => stack := stack.push b
    | _ => pure ()

/-- The subterms of `e` that `p` takes. -/
def termsOf (e : Expr) (p : Expr → MetaM Bool) : MetaM (Array Expr) := do
  let out ← IO.mkRef #[]
  eachTerm e fun x => do if ← p x then out.modify (·.push x)
  out.get

/-- How many terms the kernel copies when it puts values for `e`'s variables:
    those that name one, a shared one once. -/
partial def cost (e : Expr) : Nat := (go e ({}, 0)).2
where
  go (e : Expr) (s : Std.HashSet Expr × Nat) : Std.HashSet Expr × Nat :=
    if !(e.hasFVar || e.hasLooseBVars) || s.1.contains e then s else
    let s := (s.1.insert e, s.2 + 1)
    match e with
    | .app f a => go a (go f s)
    | .lam _ t b _ | .forallE _ t b _ => go b (go t s)
    | .letE _ t v b _ => go b (go v (go t s))
    | .mdata _ b | .proj _ _ b => go b s
    | _ => s

/-- The variables `b` needs, in order and with those their types name, but
    `ys`. -/
def needs (b : Expr) (ys : Array Expr) : MetaM (Array Expr) := do
  let mut s : Std.HashSet FVarId := {}
  let mut todo := (collectFVars {} b).fvarIds.toList
  for y in ys do todo := (collectFVars {} (← inferType y)).fvarIds.toList ++ todo
  while !todo.isEmpty do
    let f := todo.head!
    todo := todo.tail!
    if s.contains f then continue
    s := s.insert f
    todo := (collectFVars {} (← f.getType)).fvarIds.toList ++ todo
  let lctx ← getLCtx
  let ds := (s.toArray.filterMap lctx.find?).qsort fun a b => a.index < b.index
  return (ds.map (·.toExpr)).filter (!ys.contains ·)

/-- `c`'s body with the arguments put in. -/
def unfold? (e : Expr) : MetaM (Option Expr) := do
  let .const c ls := e.getAppFn | return none
  let some (.defnInfo d) := (← getEnv).find? c | return none
  return some ((d.value.instantiateLevelParams d.levelParams ls).beta e.getAppArgs)

/-- A class's function on an instance that is written out: the instance's own. -/
def instFn? (e : Expr) : MetaM (Option Expr) := do
  let .const c _ := e.getAppFn | return none
  let some pi ← getProjectionFnInfo? c | return none
  let args := e.getAppArgs
  unless pi.fromClass && args.size > pi.numParams do return none
  withDefault do
    let inst ← whnf args[pi.numParams]!
    let .const k _ := inst.getAppFn | return none
    let some (.ctorInfo ci) := (← getEnv).find? k | return none
    let some v := inst.getAppArgs[ci.numParams + pi.i]? | return none
    return some (v.beta args[pi.numParams + 1 :])

/-- Numbers and instances' functions as the kernel would open them. -/
partial def plain (e : Expr) : MetaM Expr := do
  match e with
  | .lam .. => lambdaTelescope e fun ys b => do mkLambdaFVars ys (← plain b)
  | .letE n t v b _ =>
    let v ← plain v
    withLetDecl n t v fun x => do mkLetFVars (usedLetOnly := false) #[x] (← plain (b.instantiate1 x))
  | .mdata _ b => plain b
  | .proj s i b => return .proj s i (← plain b)
  | .app .. =>
    let f := e.getAppFn
    let args := e.getAppArgs
    if f.isLambda then return ← plain (f.beta args)
    if f.isConstOf ``OfNat.ofNat && args.size == 3 && args[0]!.isConstOf ``Nat then
      if let .lit _ := args[1]! then return args[1]!
    if let some r ← instFn? e then return ← plain r
    let g ← if f.isConst then pure f else plain f
    return mkAppN g (← args.mapM fun a => do if (← inferType a).isSort then return a else plain a)
  | _ => return e

/-! ## Branches as constants -/

/-- `fun ys => b` as a constant applied to what it needs, `ys` after that. -/
def lift (ys : Array Expr) (b : Expr) : M Expr := do
  let fs ← needs b ys
  let all := fs ++ ys
  let mut v := b.abstract all
  let mut t := (← instantiateMVars (← inferType b)).abstract all
  for i in [0:all.size] do
    let j := all.size - 1 - i
    -- (a `let`'s variable goes in as an argument too)
    let d ← all[j]!.fvarId!.getDecl
    let ty := d.type.abstractRange j all
    v := .lam d.userName ty v .default
    t := .forallE d.userName ty t .default
  let s ← get
  let nm := s.base.str s!"l{s.lifted}"
  addDef nm t v .abbrev
  set { s with lifted := s.lifted + 1 }
  return mkAppN (.const nm []) fs

/-- A match on a constructor: what it comes down to. -/
def known? (ri : RecursorVal) (ls : List Level) (args : Array Expr) : MetaM (Option Expr) := do
  let major := args[ri.getMajorIdx]!
  let .const k _ := major.getAppFn | return none
  let some rule := ri.rules.find? (·.ctor == k) | return none
  let fields := major.getAppArgs[major.getAppNumArgs - rule.nfields :]
  return some ((rule.rhs.instantiateLevelParams ri.levelParams ls).beta
    (args[: ri.getFirstMinorIdx + ri.numMinors] ++ fields ++ args[ri.getMajorIdx + 1 :]))

/-- For each of a recursor's branches: how many fields its constructor has, and
    how many arguments it takes with the recursor's own answers for those that
    are of the type itself. -/
def arities (ri : RecursorVal) : MetaM (Array (Nat × Nat)) :=
  forallTelescope ri.type fun xs _ => do
    let types ← xs[ri.getFirstMinorIdx : ri.getFirstMinorIdx + ri.numMinors].toArray.mapM (inferType ·)
    return ri.rules.toArray.zipWith (fun r t => (r.nfields, t.getNumHeadForalls)) types

/-- Is `e` a constructor's application? -/
def isMade (e : Expr) : MetaM Bool := do
  let .const k _ := e.getAppFn | return false
  return (← getEnv).find? k matches some (.ctorInfo _)

/-- Is a walk's list a constant? -/
def overConst (at_ : Nat) (args : Array Expr) : Bool :=
  match args[at_]? with
  | some l => l.getAppFn.isConst && !l.hasFVar && !l.hasLooseBVars
  | none => false

mutual

/-- A branch, or a function handed on. -/
partial def branch (e : Expr) : M Expr := do
  let worth (n : Nat) (e : Expr) : Bool := cost e > 2 * n + 1 + slack
  if e.isLambda then
    lambdaTelescope e fun ys b => do
      let b ← form b
      let n := (← needs b ys).size
      let whole := (← mkLambdaFVars ys b).eta
      -- (one that needs nothing is not copied)
      if n > 0 && whole.isLambda && worth n whole then lift ys b else return whole
  else
    let b ← form e
    if b.getAppFn.isConst && cost b ≤ 2 * b.getAppNumArgs + 1 then return b
    if worth (← needs b #[]).size b then lift #[] b else return b

/-- One of a recursor's branches (`arities`). One that goes on with the rest is a
    constant however short it is: the kernel unfolds a constant in a loop, but
    goes from one step of a recursor into the next on its stack, and a walk
    that is nothing but steps would take as much of it as the list is long. -/
partial def step (fields all : Nat) (e : Expr) : M Expr := do
  let goesOn ← lambdaTelescope e fun ys b => return ys[fields : all].any fun y => b.containsFVar y.fvarId!
  if goesOn then lambdaTelescope e fun ys b => do lift ys (← form b) else branch e

partial def form (e : Expr) : M Expr := do
  match e with
  | .lam .. => lambdaTelescope e fun ys b => do mkLambdaFVars ys (← form b)
  | .letE n t v b _ =>
    let v ← form v
    withLetDecl n t v fun x => do mkLetFVars (usedLetOnly := false) #[x] (← form (b.instantiate1 x))
  | .mdata _ b => form b
  | .proj s i b =>
    let b ← form b
    if let .const k _ := b.getAppFn then
      if let some (.ctorInfo ci) := (← getEnv).find? k then
        if let some x := b.getAppArgs[ci.numParams + i]? then return x
    return .proj s i b
  | .app .. =>
    let f := e.getAppFn
    let mut args := e.getAppArgs
    if f.isLambda then return ← form (f.beta args)
    let .const c _ := f | return mkAppN (← form f) (← args.mapM handed)
    let env ← getEnv
    if let some info ← getMatcherInfo? c then
      if args.size ≥ info.arity then
        -- (before the match is opened: it may name a branch twice)
        -- (one whose choice is known is only opened)
        unless ← args[info.getFirstDiscrPos : info.getFirstDiscrPos + info.numDiscrs].toArray.anyM (isMade ·) do
          for i in info.getAltRange do args := args.set! i (← branch args[i]!)
        if let some r ← unfold? (mkAppN f args) then return ← form r
    if let some (_, n, bs) := choices.find? (·.1 == c) then
      if args.size ≥ n then
        for i in bs do args := args.set! i (← branch args[i]!)
        if let some r ← unfold? (mkAppN f args) then return ← form r
    if let some (_, at_) := loops.find? (·.1 == c) then
      if !overConst at_ args then
        if let some r ← unfold? e then
          if !r.isLambda then return ← form r
    if let some (_, at_) := recursions.find? (·.1 == c) then
      if args.size > at_ then
        let step := args[at_]!
        let steps := (← get).steps
        let inside := match step.getAppFn with
          | .const g _ => (steps[g]?.map (·.beta step.getAppArgs)).getD step
          | _ => step
        -- (the step itself is opened; what it is handed for further back is not)
        if let some r ← unfold? (.app (mkAppN f args[: at_]) (.fvar ⟨`step⟩)) then
          let r := r.replace fun
            | .app (.app (.fvar ⟨`step⟩) x) y => some (.app (.app inside x) y)
            | _ => none
          return ← form (mkAppN (r.replaceFVar (.fvar ⟨`step⟩) step) args[at_ + 1 :])
    if isCasesOnRecursor env c || (match c with | .str _ s => s.startsWith "_sparseCasesOn_" | _ => false) then
      if let some r ← unfold? e then return ← form r
    if let some (.recInfo ri) := env.find? c then
      if args.size > ri.getMajorIdx then
        if let some r ← known? ri f.constLevels! args then return ← form r
        for i in [ri.getFirstMinorIdx : ri.getFirstMinorIdx + ri.numMinors], (fields, all) in ← arities ri do
          args := args.set! i (← step fields all args[i]!)
        args := args.set! ri.getMajorIdx (← form args[ri.getMajorIdx]!)
        for i in [ri.getMajorIdx + 1 : args.size] do args := args.set! i (← handed args[i]!)
        return mkAppN f args
    return mkAppN f (← args.mapM handed)
  | _ => return e

partial def handed (a : Expr) : M Expr := do
  if a.isLambda then branch a
  else if (← inferType a).isSort then return a
  else form a

end

/-! ## One closed term for another -/

/-- `new`, `old` and a proof of `new = old`. -/
structure Rule where
  old : Expr
  new : Expr
  proof : Expr

/-- How a value of type `t` is handed on as a constructor, and that this is
    the value; `g` is what the rest makes of it. None where there is nothing to
    bring about. -/
partial def force? (t g : Expr) : MetaM (Option (Expr × Expr)) := do
  let t ← whnf t
  let u ← getDecLevel t
  let v ← getDecLevel g
  let on (f p : Name) (as : Array Expr) : Expr × Expr :=
    (mkAppN (.const f [u, v]) as, mkAppN (.const p [u, v]) as)
  let inner (a : Expr) : MetaM (Expr × Expr) := return (← force? a g).getD (on ``K.carry ``K.carry_eq #[a, g])
  match t.getAppFnArgs with
  | (``List, #[a]) => return some (on ``List.forceK ``List.forceK_eq #[a, g])
  | (``Bool, _) => return some (.app (.const ``Bool.forceK [v]) g, .app (.const ``Bool.forceK_eq [v]) g)
  | (``Option, #[a]) =>
    let (f, p) ← inner a
    let (h, q) := on ``Option.forceK ``Option.forceK_eq #[a, g, f]
    return some (h, .app q p)
  | (``Prod, #[a, b]) =>
    let (f, p) ← inner a
    let (f', p') ← inner b
    let (h, q) := on ``Prod.forceK ``Prod.forceK_eq #[a, b, g, f, f']
    return some (h, mkApp2 q p p')
  | _ => return none

/-- The list functions of `e` and what stands for them. -/
def listRules (e : Expr) : MetaM (Array Rule) := do
  let cs ← termsOf e (pure ·.isConst)
  let mut out := #[]
  for t in standIns do
    let info ← getConstInfo t
    let some (_, l, r) := info.type.eq? | throwError "not an equality: {t}"
    -- (the two sides may name their universes in another order)
    let names := r.constLevels!.filterMap fun | .param n => some n | _ => none
    for k in cs do
      if k.constName! == r.constName! then
        let us := k.constLevels!
        out := out.push ⟨k, l.instantiateLevelParams names us,
          .const t (info.levelParams.map fun n => (Level.param n).instantiateParams names us)⟩
  return out

/-- The folds of `e` over a value that can be brought to a constructor. -/
def foldRules (e : Expr) : MetaM (Array Rule) := do
  let mut out := #[]
  for k in ← termsOf e fun x => pure (x.isAppOfArity ``List.foldlK 2 && !x.hasLooseBVars) do
    let ls := k.getAppFn.constLevels!
    let #[a, b] := k.getAppArgs | continue
    let some (f, p) ← force? a a | continue
    out := out.push ⟨k, mkAppN (.const ``List.foldlS ls) #[a, b, f], mkAppN (.const ``List.foldlS_eq ls) #[a, b, f, p]⟩
  return out

/-- The instances' functions of `e`, without their arguments. -/
def instRules (e : Expr) : M (Array Rule) := do
  let ks ← termsOf e fun x => do
    let .const c _ := x.getAppFn | return false
    if c == ``OfNat.ofNat || x.hasLooseBVars || x.hasFVar then return false
    let some pi ← getProjectionFnInfo? c | return false
    return pi.fromClass && x.getAppNumArgs == pi.numParams + 1
  let mut out := #[]
  for k in ks do
    let r ← if let some r := (← get).insts[k]? then pure r else
      let r ← do
        let some f ← instFn? k | pure none
        let f ← plain f
        let nm ← named "inst"
        match ← attempt (addSame nm f k) with
          | .ok _ => pure (some (f, nm))
          | .error _ => pure none
      modify fun s => { s with insts := s.insts.insert k r }
      pure r
    if let some (f, p) := r then out := out.push ⟨k, f, .const p []⟩
  return out

/-- `e` with each rule's `new` for its `old`, and the proof that it is `e`.
    All at once where that is well typed; else one by one, and what a type
    depends on stays. -/
def replaceAll (e : Expr) (rs : Array Rule) : MetaM (Expr × Expr) := do
  let go (e : Expr) (rs : Array Rule) : MetaM (Option (Expr × Expr)) := do
    let ds := rs.map fun r => (`x, fun _ => inferType r.old)
    withLocalDeclsD ds fun xs => do
      let at_ : Std.HashMap Expr Expr := .ofList (rs.map (·.old) |>.zip xs).toList
      let b := e.replace (at_[·]?)
      let ok ← try
          check b
          let t ← instantiateMVars (← inferType b)
          pure !(xs.any fun x => t.containsFVar x.fvarId!)
        catch _ => pure false
      unless ok do return none
      let F ← mkLambdaFVars xs b
      let new := F.beta (rs.map (·.new))
      let mut p ← mkEqRefl F
      for r in rs do p ← mkCongr p r.proof
      return some (new, ← mkExpectedTypeHint p (← mkEq new e))
  if rs.isEmpty then return (e, ← mkEqRefl e)
  if let some r ← go e rs then return r
  let mut e := e
  let mut p ← mkEqRefl e
  for r in rs do
    if let some (e', q) ← go e #[r] then
      e := e'
      p ← mkEqTrans q p
  return (e, p)

/-! ## Definitions -/

mutual

/-- The definition that stands for `c` at `ls`; none where `c` stays. -/
partial def ofConst (c : Name) (ls : List Level) : M (Option Name) := do
  if let some r := (← get).done[(c, ls)]? then return r
  let r ← if let some f := (forms.getState (← getEnv))[(c, ls)]? then pure (some f) else write c ls
  modify fun s => { s with done := s.done.insert (c, ls) r }
  return r

partial def write (c : Name) (ls : List Level) : M (Option Name) := do
  let env ← getEnv
  let some (.defnInfo d) := env.find? c | return none
  if builtin.contains c || loops.any (·.1 == c) || recursions.any (·.1 == c) || choices.any (·.1 == c) then return none
  if (← getMatcherInfo? c).isSome || isCasesOnRecursor env c || isBRecOnRecursor env c then return none
  let type := d.type.instantiateLevelParams d.levelParams ls
  if ← (forallTelescopeReducing type fun _ b => return b.isSort) <||> isProp type then return none
  let name ← named (toString c)
  let old := Expr.const c ls
  let mut cur := d.value.instantiateLevelParams d.levelParams ls
  let mut proof ← mkExpectedTypeHint (← mkEqRefl old) (← mkEq cur old)
  -- its own names first, closed terms all, each with its theorem
  let consts (e : Expr) : M (Array Rule) := do
    (← termsOf e (pure ·.isConst)).filterMapM fun k => do
      return (← ofConst k.constName! k.constLevels!).map fun f => ⟨k, .const f [], .const (f.str "eq") []⟩
  for rules in [instRules, (listRules ·), (foldRules ·)] do
    let (e, p) ← replaceAll cur (← rules cur)
    (cur, proof) := (e, ← mkEqTrans p proof)
  -- then what it does with its arguments, by the kernel's comparison; where
  -- there is no new form, or the kernel does not see that it is the old one,
  -- the definition stays as it is
  let same (what : String) (make : Expr → M Expr) (cur proof : Expr) : M (Expr × Expr) := do
    let r ← attempt do
      let new ← make cur
      if new == cur then return (cur, proof)
      -- (a step of this proof alone, private: a module that imports the form
      -- does not load it)
      let nm := mkPrivateName env (name.str what)
      addSame nm new cur
      return (new, ← mkEqTrans (.const nm []) proof)
    match r with
    | .ok r => return r
    | .error why =>
      modify fun s => { s with left := s.left.push (c, what, (why.splitOn "\n").head!) }
      return (cur, proof)
  (cur, proof) ← same "plain" (plain ·) cur proof
  let (e, p) ← replaceAll cur (← consts cur)
  (cur, proof) := (e, ← mkEqTrans p proof)
  modify fun s => { s with base := name, steps := if c matches .str _ "_f" then s.steps.insert name cur else s.steps }
  (cur, proof) ← same "form" form cur proof
  addDef name type cur d.hints
  addThm (name.str "eq") (← mkEq (.const name []) old) proof
  modifyEnv (forms.addEntry · (c, ls, name))
  return some name

end

/-- `K.f`, `K.f_eq : K.f = f` and `K.f_of : K.f x … = b → f x … = b`. -/
def command (id : Ident) : M Unit := do
  let c ← realizeGlobalConstNoOverloadWithInfo id
  let info ← getConstInfo c
  unless info.levelParams.isEmpty do throwError "{c} is of several universes"
  let some f ← ofConst c [] | throwError "{c} is not a definition the kernel runs"
  let short := (`K).str c.getString!
  addDef short info.type (.const f []) .abbrev
  let eq := short.appendAfter "_eq"
  addThm eq (← mkEq (.const short []) (.const c [])) (.const (f.str "eq") [])
  forallTelescope info.type fun xs t => do
    withLocalDeclD `b t fun b => do
      let new := mkAppN (.const short []) xs
      let old := mkAppN (.const c []) xs
      withLocalDeclD `h (← mkEq new b) fun h => do
        let mut p := Expr.const eq []
        for x in xs do p ← mkCongrFun p x
        let v ← mkEqTrans (← mkEqSymm p) h
        let ys := xs.push b
        let v ← mkLambdaFVars (ys.push h) v
        let ty ← mkForallFVars (ys.push h) (← mkEq old b)
        -- (all but the hypothesis are read off the statement it proves)
        addThm (short.appendAfter "_of") (implicit ys.size ty) (implicitL ys.size v)
where
  implicit : Nat → Expr → Expr
    | n + 1, .forallE x t b _ => .forallE x t (implicit n b) .implicit
    | _, e => e
  implicitL : Nat → Expr → Expr
    | n + 1, .lam x t b _ => .lam x t (implicitL n b) .implicit
    | _, e => e

def run (fs : Array Syntax) (report : Bool) : CommandElabM Unit :=
  -- (one command writes a few thousand definitions: no bound on it as a whole)
  liftTermElabM <| withTheReader Core.Context ({ · with maxHeartbeats := 0, maxRecDepth := 100000 }) do
    let ((), s) ← (do for f in fs do command ⟨f⟩ : M Unit).run {}
    if report then
      logInfo m!"{s.next} definitions, {s.lifted} branches of their own; left as they are: {s.left.toList}"

/-- `kernel_form f g …`: see this file's head. -/
syntax (name := kernelForm) "kernel_form" (ppSpace ident)+ : command
@[command_elab kernelForm] def elabKernelForm : CommandElab := fun stx => run stx[1].getArgs false

/-- …and say how much was written, and what stayed as it was. -/
syntax (name := kernelForm?) "kernel_form?" (ppSpace ident)+ : command
@[command_elab kernelForm?] def elabKernelForm? : CommandElab := fun stx => run stx[1].getArgs true

end K.Pass

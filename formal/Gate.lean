import Lean.Elab.Command

/-!
# The proof's gate (AGORA-1070)

`formal/check.sh` builds every module and then asks Lean itself which axioms
the proof rests on. `#formal_gate A1 A2 …` walks the environment: every
constant declared in a module of the named libraries, and everything those
constants reach (their types, their values, their constructors and recursor
rules), down through Lean's own library. Every axiom met on the way must be
one of Lean's three (`propext`, `Classical.choice`, `Quot.sound`). Anything
else is an error that names the constants of the proof that rest on it:

* a `sorry` (the axiom `sorryAx`);
* `native_decide` / `decide +native` (an axiom per use, `….native_decide.ax_…`,
  that trusts compiled code and whatever `@[implemented_by]` or `@[extern]`
  gave it);
* an `axiom` of the proof's own, or one reached through a library lemma.

Nothing here reads printed text: the old gate matched `#print axioms`' output
line by line, and a list Lean wrapped over several lines (it wraps past 120
columns, which a `native_decide` axiom's name alone exceeds) matched nowhere
and passed. Nor is there a hand-kept list of theorems: a theorem outside the
cone of the listed names was never looked at.

The walk also checks that every `.lean` file under the libraries' directories
is a module the file imports (a module nothing imports is not built into the
proof, and what it holds is not checked), and that the proof's modules import
only each other: none imports Lean's elaborator, so none can run code that
puts a declaration into the environment past the kernel. (A kernel check
switched off by an option, `debug.skipKernelTC`, leaves no axiom behind:
`check.sh` replays every module through the kernel, `leanchecker`, for that.)

`+here` adds the constants declared in the file itself, before the command:
the gate's own tests use it (`gate_tests/`), on scratch declarations.
-/

open Lean Elab Command

namespace Gate

/-- The axioms a proof may rest on: Lean's three. -/
def standardAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- The constants a declaration names: its type's and its value's, an
    inductive type's constructors, a recursor's rules. -/
def uses : ConstantInfo → Array Name
  | .axiomInfo v => v.type.getUsedConstants
  | .defnInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | .thmInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | .opaqueInfo v => v.type.getUsedConstants ++ v.value.getUsedConstants
  | .quotInfo _ => #[]
  | .ctorInfo v => v.type.getUsedConstants
  | .recInfo v => v.rules.foldl (fun acc r => acc ++ r.rhs.getUsedConstants) v.type.getUsedConstants
  | .inductInfo v => v.type.getUsedConstants ++ v.ctors.toArray

structure Walk where
  /-- Every constant reached. -/
  seen : NameSet := {}
  /-- Every axiom reached. -/
  axioms : NameSet := {}
  /-- Names used that the environment does not hold (none, in a sound build). -/
  missing : NameSet := {}

/-- Reach everything `c` rests on. -/
partial def visit (kenv : Kernel.Environment) (c : Name) : StateM Walk Unit := do
  if (← get).seen.contains c then return
  modify fun s => { s with seen := s.seen.insert c }
  match kenv.find? c with
  | none => modify fun s => { s with missing := s.missing.insert c }
  | some ci =>
    if ci matches .axiomInfo _ then modify fun s => { s with axioms := s.axioms.insert c }
    (uses ci).forM (visit kenv)

/-- Is `m` a module of library `root` (`root` itself, or `root.…`)? -/
def inLib (root m : Name) : Bool := root.isPrefixOf m

/-- The module of each `.lean` file under `dir/<root>` and `dir/<root>.lean`. -/
partial def sourceModules (dir : System.FilePath) (root : Name) : IO (Array Name) := do
  let mut out := #[]
  let top := dir / (root.toString ++ ".lean")
  if ← top.pathExists then out := out.push root
  let sub := dir / root.toString
  if ← sub.isDir then
    let rec go (d : System.FilePath) (pre : Name) (acc : Array Name) : IO (Array Name) := do
      let mut acc := acc
      for e in ← d.readDir do
        if ← e.path.isDir then
          acc ← go e.path (pre.str e.fileName) acc
        else if e.fileName.endsWith ".lean" then
          acc := acc.push (pre.str ((System.FilePath.mk e.fileName).fileStem.getD e.fileName))
      return acc
    out ← go sub root out
  return out

/-- Which constants of `seen` rest on an axiom of `bad`: the least set closed
    under "names one that does". -/
def tainted (kenv : Kernel.Environment) (seen : NameSet) (bad : NameSet) : NameSet := Id.run do
  let mut t := bad
  let mut changed := true
  while changed do
    changed := false
    for c in seen do
      if !t.contains c then
        if let some ci := kenv.find? c then
          if (uses ci).any t.contains then
            t := t.insert c
            changed := true
  return t

syntax (name := formalGate) "#formal_gate" (" +here")? (ppSpace ident)+ : command

@[command_elab formalGate] def elabFormalGate : CommandElab := fun stx => do
  let here := !stx[1].isNone
  let roots := stx[2].getArgs.map (·.getId)
  let env ← getEnv
  let kenv := env.checked.get
  let mods := env.header.moduleNames
  -- every source file of the libraries is a module of this environment
  let dir : System.FilePath := (System.FilePath.mk (← getFileName)).parent.getD "."
  let mut unbuilt : Array Name := #[]
  for r in roots do
    for m in ← (sourceModules dir r : IO _) do
      unless mods.contains m do unbuilt := unbuilt.push m
  unless unbuilt.isEmpty do
    throwError "formal gate: {unbuilt.size} source file(s) of the proof are imported by nothing, so what they \
      hold is not checked: {unbuilt.toList}"
  -- the proof's modules import only each other (and Lean's prelude, `Init`)
  let mut nmods : Nat := 0
  let mut foreign : Array (Name × Name) := #[]
  for h : i in [0:mods.size] do
    let m := mods[i]
    if roots.any (inLib · m) then
      nmods := nmods + 1
      if let some md := env.header.moduleData[i]? then
        for imp in md.imports do
          unless roots.any (inLib · imp.module) || imp.module == `Init do
            foreign := foreign.push (m, imp.module)
  unless foreign.isEmpty do
    throwError "formal gate: {foreign.size} import(s) of the proof's modules leave the proof:       {foreign.toList.take 20}"
  -- the proof's own constants
  let isOwn (c : Name) : Bool :=
    match env.getModuleIdxFor? c with
    | some i => roots.any (inLib · mods[i.toNat]!)
    | none => here
  let own : Array Name := kenv.constants.fold (init := #[]) fun acc c _ => if isOwn c then acc.push c else acc
  if own.isEmpty then throwError "formal gate: no constant found in {roots.toList}"
  -- everything they rest on
  let (_, w) := (own.forM (visit kenv)).run {}
  unless w.missing.isEmpty do
    throwError "formal gate: {w.missing.size} name(s) the proof uses are not in the environment: \
      {w.missing.toList.take 20}"
  let bad := w.axioms.toList.filter (!standardAxioms.contains ·)
  unless bad.isEmpty do
    let badSet : NameSet := bad.foldl (·.insert ·) {}
    let t := tainted kenv w.seen badSet
    let hit := (own.filter fun c => t.contains c && !badSet.contains c).qsort Name.lt
    let ownBad := (own.filter badSet.contains).qsort Name.lt
    throwError "formal gate: the proof rests on {bad.length} axiom(s) besides {standardAxioms}:\n  \
      {bad}\n\
      {ownBad.size} of them the proof declares itself: {ownBad.toList.take 30}\n\
      {hit.size} constant(s) of the proof rest on them, the first: {hit.toList.take 30}"
  -- (one plain line: `check.sh` asks for it, and a list Lean's formatter may
  -- break over lines is what this gate replaced)
  let rootsS := " ".intercalate (roots.toList.map toString)
  let axiomsS := " ".intercalate ((w.axioms.toArray.qsort Name.lt).toList.map toString)
  logInfo (s!"formal gate: {own.size} constants of {nmods} modules of [{rootsS}], and the " ++
    s!"{w.seen.size - own.size} they reach, rest on [{axiomsS}] only")

end Gate

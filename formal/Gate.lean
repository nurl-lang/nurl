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

The walk starts from every declaration each module of the proof stored, not
from the environment's one constant a name: Lean keeps one body of two
theorems with one name and one statement, and the other is read here too. No
declaration of the proof may be `unsafe`, `partial` or `opaque`.

The walk also checks that every `.lean` file under the libraries' directories
is a module the file imports (a module nothing imports is not built into the
proof, and what it holds is not checked), and that the proof's modules import
only each other: none imports Lean's elaborator, so none can run code that
puts a declaration into the environment past the kernel. (A kernel check
switched off by an option, `debug.skipKernelTC`, leaves no axiom behind:
`check.sh` replays every module through the kernel, `leanchecker`, for that.)

`+here` adds the constants declared in the file itself, before the command:
the gate's own tests use it (`gate_tests/`), on scratch declarations.

`#formal_forms K by K.Pass over A1 A2 …` asks the same of a library whose
declarations a program writes (AGORA-1407: `K/Pass.lean`, second forms of the
proof's definitions for the kernel to run, each with a theorem that it is the
first). `K.Pass` imports Lean, so it is not of the proof: nothing it declares
is looked at, only what it wrote into the library's other modules, which are
walked as the proof's are. Those import the proof, each other and nothing
else, and `K.Pass` as a tool of their build only (`meta import`). That the
kernel saw what it wrote is the replay's to say. The proof's own libraries
import none of it: to them it is a foreign module.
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

/-- Where a library's sources lie, as Lean finds a module's file: `A2` in
    `A2`, `Proof.Core` in `Proof/Core`. -/
def rootPath (root : Name) : System.FilePath :=
  System.mkFilePath (root.components.map toString)

/-- The module of each `.lean` file under `dir/<root>` and `dir/<root>.lean`. -/
partial def sourceModules (dir : System.FilePath) (root : Name) : IO (Array Name) := do
  let mut out := #[]
  let top := dir / (rootPath root).addExtension "lean"
  if ← top.pathExists then out := out.push root
  let sub := dir / rootPath root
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

/-- The compiler's twin of a recursive definition `f`: `f._unsafe_rec`, where
    `f` itself is an ordinary definition. -/
def isRecTwin (kenv : Kernel.Environment) (c : Name) : Bool :=
  if let .str f s := c then
    s == "_unsafe_rec" &&
      ((kenv.find? f).map fun fi => !fi.isUnsafe && !fi.isPartial && fi matches .defnInfo _).getD false
  else false

/-- The gate over the libraries `roots`, whose modules may import `over`'s
    too. `pass`: a module of theirs that writes the others' declarations.
    `title` starts the line a passing run prints. -/
def gate (title : String) (roots over : Array Name) (here : Bool := false) (pass : Option Name := none) :
    CommandElabM Unit := do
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
    if roots.any (inLib · m) && some m != pass then
      nmods := nmods + 1
      if let some md := env.header.moduleData[i]? then
        for imp in md.imports do
          let known := if some imp.module == pass then imp.isMeta else (roots ++ over).any (inLib · imp.module)
          unless known || imp.module == `Init do
            foreign := foreign.push (m, imp.module)
  unless foreign.isEmpty do
    throwError "formal gate: {foreign.size} import(s) of the proof's modules leave the proof:       {foreign.toList.take 20}"
  -- the proof's own constants
  -- the proof's own declarations: every one each of its modules stored, body
  -- and all. Not "the constants of the environment that come from those
  -- modules": Lean takes two theorems of one name and one statement from two
  -- modules and keeps one body (it makes a definition's equation lemmas where
  -- they are first used, so the proof has such pairs), and the body it drops
  -- would go unread.
  let mut stored : Array ConstantInfo := #[]
  for h : i in [0:mods.size] do
    if roots.any (inLib · mods[i]) && some mods[i] != pass then
      if let some md := env.header.moduleData[i]? then
        stored := stored ++ md.constants
  if here then
    stored := kenv.constants.fold (init := stored) fun acc c ci =>
      if (env.getModuleIdxFor? c).isNone then acc.push ci else acc
  let own : Array Name := (stored.foldl (fun (acc : NameSet) ci => acc.insert ci.name) {}).toArray
  if own.isEmpty then throwError "formal gate: no constant found in {roots.toList}"
  -- nothing of the proof is `unsafe`, `partial` or `opaque`: code the kernel
  -- does not check as a proof, or a constant it cannot see through (and the
  -- replay skips them). The compiler's own twin of a recursive definition
  -- (`f._unsafe_rec`, which no theorem can name) is not the proof's doing.
  let hidden := ((stored.filter fun ci =>
    (ci.isUnsafe || ci.isPartial || ci matches .opaqueInfo _) && !isRecTwin kenv ci.name).map (·.name)).qsort Name.lt
  unless hidden.isEmpty do
    throwError "formal gate: {hidden.size} declaration(s) of the proof are `unsafe`, `partial` or `opaque`, \
      which the kernel does not check as it checks a proof: {hidden.toList.take 30}"
  -- everything they rest on: each stored declaration's own type and body,
  -- then what those name, through the environment
  let walk : StateM Walk Unit := stored.forM fun ci => do
    modify fun s => { s with seen := s.seen.insert ci.name }
    if ci matches .axiomInfo _ then modify fun s => { s with axioms := s.axioms.insert ci.name }
    (uses ci).forM (visit kenv)
  let (_, w) := walk.run {}
  unless w.missing.isEmpty do
    throwError "formal gate: {w.missing.size} name(s) the proof uses are not in the environment: \
      {w.missing.toList.take 20}"
  let bad := w.axioms.toList.filter (!standardAxioms.contains ·)
  unless bad.isEmpty do
    let badSet : NameSet := bad.foldl (·.insert ·) {}
    let t := tainted kenv w.seen badSet
    -- (a stored body the environment dropped is judged by what it names itself)
    let hit := ((stored.filter fun ci =>
      !badSet.contains ci.name && (t.contains ci.name || (uses ci).any t.contains)).foldl
        (fun (acc : NameSet) ci => acc.insert ci.name) {}).toArray.qsort Name.lt
    let ownBad := (own.filter badSet.contains).qsort Name.lt
    throwError "formal gate: the proof rests on {bad.length} axiom(s) besides {standardAxioms}:\n  \
      {bad}\n\
      {ownBad.size} of them the proof declares itself: {ownBad.toList.take 30}\n\
      {hit.size} constant(s) of the proof rest on them, the first: {hit.toList.take 30}"
  -- (one plain line: `check.sh` asks for it, and a list Lean's formatter may
  -- break over lines is what this gate replaced)
  let rootsS := " ".intercalate (roots.toList.map toString)
  let axiomsS := " ".intercalate ((w.axioms.toArray.qsort Name.lt).toList.map toString)
  logInfo (s!"{title}: {own.size} constants of {nmods} modules of [{rootsS}], and the " ++
    s!"{w.seen.size - own.size} they reach, rest on [{axiomsS}] only")

syntax (name := formalGate) "#formal_gate" (" +here")? (ppSpace ident)+ : command

@[command_elab formalGate] def elabFormalGate : CommandElab := fun stx =>
  gate "formal gate" (stx[2].getArgs.map (·.getId)) #[] (here := !stx[1].isNone)

syntax (name := formalForms) "#formal_forms " ident " by " ident " over" (ppSpace ident)+ : command

@[command_elab formalForms] def elabFormalForms : CommandElab := fun stx =>
  gate "formal forms" #[stx[1].getId] (stx[5].getArgs.map (·.getId)) (pass := stx[3].getId)

/-! ## The documents (`#formal_docs`)

`CLAIM.md`, `README.md`, `RULES.md` and the change rows cite the proof by
name and quote two of its definitions. A citation is checked like the rest:

* every name between backticks that starts with a library's name and a dot
  (`A2.memory_safe`, `C.Elab`) is a constant of the proof, a namespace one of
  its constants lies in, or a module. A name followed by `*`, `…` or `/`, or
  ending in `_`, is a pattern or a path and is skipped;
* every paragraph of a `lean` code block is, white space aside, text of the
  proof's sources. A quoted definition that the source has since changed (an
  argument added) fails here, where a reader would have been told the old one.

Names without a library's prefix are not checked: `touch_seen` in running text
is not told apart from a word. -/

/-- May `c` be part of a name as the documents write one? -/
def nameChar (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '\'' || c == '.' || c == '!' || c == '?'

/-- The parts of a line between a pair of backticks. -/
def codeSpans (line : String) : Array String := Id.run do
  let segs := (line.splitOn "`").toArray
  let mut out := #[]
  for h : i in [0:segs.size] do
    if i % 2 == 1 && i + 1 < segs.size then out := out.push segs[i]
  return out

/-- The names in `span` that start with one of `roots` and a dot. -/
def namesIn (roots : Array Name) (span : String) : Array String := Id.run do
  let cs := span.toList.toArray
  let lean := ".lean".toList.toArray
  let mut out := #[]
  let mut i := 0
  while i < cs.size do
    let startOK := i == 0 || !(nameChar cs[i - 1]! || cs[i - 1]! == '/')
    if startOK && cs[i]!.isAlpha then
      let mut j := i
      while j < cs.size && nameChar cs[j]! do j := j + 1
      let next := cs[j]?
      -- (a sentence's full stop is none of the name's)
      let mut e := j
      while e > i && cs[e - 1]! == '.' do e := e - 1
      let tok := cs.extract i e
      let rooted := roots.any fun r =>
        let pre := (r.toString ++ ".").toList.toArray
        pre.size < tok.size && tok.extract 0 pre.size == pre &&
          (tok[pre.size]!.isAlpha || tok[pre.size]! == '_')
      let pattern := next == some '*' || next == some '…' || next == some '/' || tok.back? == some '_' ||
        (tok.size ≥ lean.size && tok.extract (tok.size - lean.size) tok.size == lean)
      if rooted && !pattern then out := out.push (String.ofList tok.toList)
      i := j
    else
      i := i + 1
  return out

/-- White space runs as one space, none at either end. -/
def squeeze (s : String) : String := Id.run do
  let mut acc := ""
  let mut gap := false
  for c in s.toList do
    if c.isWhitespace then gap := true
    else
      if gap && !acc.isEmpty then acc := acc.push ' '
      gap := false
      acc := acc.push c
  return acc

/-- Every `.lean` file under `dir/<root>`, and `dir/<root>.lean`. -/
partial def sourceFiles (dir : System.FilePath) (root : Name) : IO (Array System.FilePath) := do
  let mut out := #[]
  let top := dir / (rootPath root).addExtension "lean"
  if ← top.pathExists then out := out.push top
  let sub := dir / rootPath root
  if ← sub.isDir then
    let rec go (d : System.FilePath) (acc : Array System.FilePath) : IO (Array System.FilePath) := do
      let mut acc := acc
      for e in ← d.readDir do
        if ← e.path.isDir then acc ← go e.path acc
        else if e.fileName.endsWith ".lean" then acc := acc.push e.path
      return acc
    out ← go sub out
  return out

syntax (name := formalDocs) "#formal_docs" (ppSpace ident)+ " in" (ppSpace str)+
  (" except" (ppSpace ident)+)? : command

@[command_elab formalDocs] def elabFormalDocs : CommandElab := fun stx => do
  let roots := stx[1].getArgs.map (·.getId)
  let paths := stx[3].getArgs.filterMap (·.isStrLit?)
  let allowed : Array Name := if stx[4].isNone then #[] else stx[4][1].getArgs.map (·.getId)
  let env ← getEnv
  let mods := env.header.moduleNames
  let dir : System.FilePath := (System.FilePath.mk (← getFileName)).parent.getD "."
  -- the documents: a file, or every `.md` file of a directory
  let mut docs : Array System.FilePath := #[]
  for p in paths do
    let f := dir / p
    if ← f.isDir then
      let es ← (f.readDir : IO _)
      docs := docs ++ ((es.filter (·.fileName.endsWith ".md")).map (·.path)).qsort (·.toString < ·.toString)
    else if ← f.pathExists then docs := docs.push f
    else throwError "formal docs: there is no {f}"
  -- the namespaces of the proof: every prefix of a constant under a library's name
  let spaces : NameSet := env.constants.fold (init := {}) fun acc c _ =>
    if roots.contains c.getRoot then Id.run do
      let mut acc := acc
      let mut p := c.getPrefix
      while !p.isAnonymous && !acc.contains p do
        acc := acc.insert p
        p := p.getPrefix
      return acc
    else acc
  -- the sources, white space squeezed
  let mut src := ""
  for r in roots do
    for f in ← (sourceFiles dir r : IO _) do
      src := src ++ squeeze (← IO.FS.readFile f) ++ " "
  let mut nNames : Nat := 0
  let mut nQuotes : Nat := 0
  let mut badNames : Array String := #[]
  let mut badQuotes : Array String := #[]
  for d in docs do
    let name := d.fileName.getD d.toString
    let lines := ((← IO.FS.readFile d).splitOn "\n").toArray
    let mut inLean := false
    let mut para := ""
    let mut paraLine := 0
    for h : k in [0:lines.size] do
      let line := lines[k]
      let flat := squeeze line
      let fence := flat.startsWith "```"
      -- a `lean` block's paragraphs end at a blank line and at the block's end
      if inLean && (fence || flat.isEmpty) then
        let q := squeeze para
        unless q.isEmpty do
          nQuotes := nQuotes + 1
          unless (src.splitOn q).length > 1 do
            badQuotes := badQuotes.push s!"{name}:{paraLine}: {q.take 100}"
        para := ""
      if fence then
        inLean := !inLean && flat.startsWith "```lean"
      else if inLean then
        if para.isEmpty then paraLine := k + 1
        para := para ++ line ++ "\n"
      else
        for span in codeSpans line do
          for tok in namesIn roots span do
            nNames := nNames + 1
            let n := tok.toName
            unless env.contains n || spaces.contains n || mods.contains n || allowed.contains n do
              badNames := badNames.push s!"{name}:{k + 1}: {tok}"
  let nl := "\n  "
  unless badNames.isEmpty do
    let listed := nl.intercalate badNames.toList
    throwError "formal docs: {badNames.size} name(s) the documents cite are no constant, namespace or module of the proof (a theorem renamed since, or a misspelling):{nl}{listed}"
  unless badQuotes.isEmpty do
    let listed := nl.intercalate badQuotes.toList
    throwError "formal docs: {badQuotes.size} paragraph(s) of `lean` code blocks are not text of the proof's sources, white space aside (a definition changed since it was quoted):{nl}{listed}"
  logInfo s!"formal docs: {nNames} names cited in {docs.size} documents are the proof's, and {nQuotes} quoted declarations are its sources' text"

end Gate

### Performance

- **The kernel's elab check reduces each stored value once** (AGORA-1400).
  The Lean kernel caches a reduction only under the term it was asked
  about. A value `C.Elab` stored in a structure and read through a
  projection (a function's record, the setup's tables, the context a match
  arm rebuilds) was therefore reduced again from its definition on every
  path that reached it that way. Such values are now stored as their first
  cell (`headNF`, `CoreFn.nf`, `VTab.nf`), so every path reaches the value
  through a case split whose reduction the kernel caches. The passes over
  a function's bindings (`viewVars`, `lentHolds`) read only the body's
  `let` lines (`letLines`), and a body's `let … use` alias steps and closure
  literals are read once (`aliasEdges`, `cloLits`). Each rewrite is proved
  to give the same answer (`litAliasStep_lines`, `cloLits_any`,
  `cloLits_all`, `viewVarStep_lines`, `lentHolds_lines`, `headNF_eq`,
  `CoreFn.nf_eq`), and the term built is the same: the elab parity run
  matches 577 programs and differs on none. Instructions of the check
  (callgrind, Lean 4.35, Linux x86_64): `examples/find.nu` 77.4 G → 73.6 G
  (−5.0 %), `examples/chaotic-showcase.nu` 71.0 G → 66.4 G (−6.4 %),
  `examples/csv_demo.nu` 32.9 G → 32.3 G (−1.9 %). Peak memory falls by
  up to 2 %.

### nurl-cert, formal C: a closure with a nested result, and a closure's call whose body exits (AGORA-1187)

- **formal/C:** the exit-aware checker `checkXTc` now takes `callc` (a call through a closure) whose body leaves through an exit, as it took `letcall`'s. The case is in `callcPreXT` and `callcPostXT`, out of the function as `withElem`'s is. The pattern it admits: a closure's answer matched with an early return in an arm.
  - Its soundness case in `checkXTc_sound` follows `letcall`'s, with `StmtT.callc`'s premises as `checkStmt2Tc` decides them.
  - A `callc` that `checkStmt2Tc` takes whole is checked exactly as before.
  - No theorem statement changed, and no axiom was added.
- **nurl-cert:** a closure type whose result is a nested type with no closure in it (`{ i1, %Json, %E }`, an option) is translated; its arguments stay strict.
  - The interface's never-run body makes a fresh result of a sum type: the first variant of a fresh payload, with the other side only named (`.inl`).
  - A closure code whose fallback `ret c` would hand back such a type (nurlc's zeroed value) is left out. C.Elab takes no such closure type (`nestedOrPtrB`).
- **Effect:** cluster_trace and cluster_rpc are accepted.
- No language change and no migration.

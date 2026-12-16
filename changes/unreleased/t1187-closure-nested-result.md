### Added

- **The verified checker takes a closure's call whose body exits, and nurl-cert translates a closure with a nested result** (AGORA-1187).
  - **formal/C:** the exit-aware checker `checkXTc` now takes `callc` with exits in its body, as it took `letcall`'s (`callcPreXT`, `callcPostXT`). This is the pattern of a closure's answer matched with an early return in an arm.
    - Its soundness case follows `letcall`'s.
    - A `callc` that `checkStmt2Tc` takes whole is checked as before.
    - No theorem statement changed, and no axiom was added.
  - **nurl-cert:** a closure type whose result is a nested type with no closure in it (`{ i1, %Json, %E }`, an option) is translated.
    - Its interface's never-run body makes a fresh sum: the first variant of a fresh payload (`.inl`).
    - A closure code whose fallback `ret c` would hand back such a type (nurlc's zeroed value) is left out. C.Elab takes no such closure type.
  - Effect: cluster_trace and cluster_rpc are accepted.
  - No language change and no migration.

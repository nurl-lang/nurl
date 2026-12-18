### Changed

- **The core IR shows a match arm's guard, and marks an arm a literal payload decides** (AGORA-1339, for AGORA-1187).
  - **Before.** `nurlc --emit-core` wrote `arm <variant> ?` for an arm with a guard or a literal payload, and the guard as an `eval` of its value. Nothing showed where the guard ended and the body began, or that the arms after it run where the guard is false.
  - **Now.** A guarded arm (`Rect n ? > n 10 →`) is `arm Rect ?`, and its guard is an `if` around the arm's body: the last statement of the arm's scope, after the payload's binding and the guard's computation (`core_guard`, `core_arm_end`). An arm that only a literal payload decides (`Rect 3 →`) is `arm Rect =`. An or-pattern is its variants, as before. A closure built inside a guarded arm keeps its own guards: each function's builder starts above its enclosing function's (`g_core_guard_b`). Code generation is unchanged. docs/dev/CORE_IR.md describes the new form, and `compiler/tests/core_ir.sh` checks it.
  - **Migration.** A reader of the core IR that took `?` as "a guard or a literal" now also sees `=`; the certifier's interpreter and `fmodel` refuse both, as before.

### Added

- **nurl-cert 0.10.0 certifies match arms with a guard, a literal payload or an or-pattern** (AGORA-1339, for AGORA-1187).
  - A marked arm is a choice between it and the arms after it for its variant. A guarded arm's guard lines may only read: a number computed, a payload that is a number.
  - A match's default arm now runs in place, where a variant's arms may all fail, instead of after the chain behind a flag. With the flag, a function ending in such a match, every arm returning, had a path with no result, and the checker refused it.
  - On an enum of numbers the match is a choice among the arms some variant may run, each walked once, the default too. On a data enum, a default holding a match of its own that runs in several places still runs once after the chain, and an or-pattern of several variants whose body holds a match is refused, so no body is walked once per variant at every level.
  - C.Elab mirrors both rules; `elab_parity` reports 0 differences over 564 programs.

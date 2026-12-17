### Added

- **A2 models a copy of a closure whose environment owns nothing** (AGORA-1319 part 2, groundwork for chaotic-showcase's parser combinators).
  - **Why.** nurlc copies a closure it captures, or hands to a parameter the result keeps, with `nurl_closure_clone`. That call counts the environment, so the copy outlives the original. A2 had no copy of a package: a combinator's result depended on the caller's temporary closure, and dropping that temporary ended it.
  - **`Cross.lent`.** A closure class whose environment may hold views and bindings by name, as `any`'s, but owns nothing (`Ty.lentEnv`: numbers, views and such closures only). `Cross.Fits` gains its clause. `Cross.Le` now orders the classes by `Cross.tag`, so `lent`, like `dropd`, relates only to itself.
  - **`Rhs.dup y`.** A copy of an owned `lent` package. Its value owns no address (`WFv.lent_noNode`), so no address gets a second owner. It holds what `y` holds, never `y` itself. Preservation (`out_dup`) and progress are proved, and the A3 lemmas carry it.
  - **Checker.** C's verified checker decides `dup` (`inferRhs2`), proved sound.
  - **No new axiom; nothing translates differently yet.** The translator and C.Elab use it in the next step.

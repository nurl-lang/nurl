### Changed

- **formal A2: a moved owner's dependencies on its old binding are rooted at its new one** (AGORA-1077, item 1). `StmtT.letv` typed the body with the moved entry as `RhsT.moveOwn` made it. So a view stored in `y`'s tree through a share of `y` (`⟨y, .share⟩`) kept naming `y` after `y` was emptied, and the new owner's writes did not end it. The body is now typed with `r.bindE x E`. For an owner moved out of `y` (`.var y`, mode `.own`), every dependency rooted at `y` in memory is rooted at `x` (`Entry.rootTo`). Every other right-hand side binds as before (`Rhs.bindE_of_ne`).
  - New lemmas: `ViewAt.moveTo`, `ViewsOK.rootTo`, `MInv.rootTo`, `MInv.bindE`.
  - Repaired: the preservation, renaming, well-formedness, name and freshness proofs. The C checkers (`C/A2Stmt.lean`, `C/A2Exit.lean`) bind the same entry.
  - No existing program's typing changes: no rule today gives a binding a dependency on itself, so `bindE` is the identity on every current derivation.
  - This is the first step towards a landing invariant that names the block a share dependency lands in.
  - `letcall` with moved arguments, `letd`, assignment and a moved element pushed into a container need the same change. AGORA-1077 records what each needs.

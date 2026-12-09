### Added

- **formal A2: a view kept across its owner's move into a literal is typed** (AGORA-1173; `formal/A2/MoveKeep.lean`, design in `formal/A2/MOVE_KEEP_DESIGN.md`). nurlc keeps a view of `a` after `: W w @ W { a 1 }` (Agora #799). A2's typing ended the view at the move, so the shape was the first entry of `formal/CLAIM.md`'s "Outside A2". Now:
  - `A2.StmtT.letk`: the literal of an owner whose type holds no destructor and an integer roots every view of the owner at the literal's binding (`A2.keepCtx`), instead of ending it.
  - `A2.MovedInto.viewsOK` and `A2.MInv.keepStep`: the store after the move validates every re-rooted view. Preservation, progress and the other facts over the typing take the new case. The renaming lemma takes it too: the re-root commutes with the lift (`A2.RSetup.liftE_moveAll`), and the frame holds nothing rooted at a moved owner (new field `A2.RSetup.OK.Φclean`).
  - `A2.MoveKeepWitness`: the probe `view_of_a_vec_kept_across_its_move_into_a_literal_runs_clean` is typed, and every run of it is safe and leaks nothing.
  - A literal of other fields, a struct of destructor values, and the `sink` call that hands the value back whole (AGORA-869) stay outside A2.

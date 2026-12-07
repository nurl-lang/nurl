### Added

- **formal A2: a view kept across its owner's move into a literal's field holds in the store** (AGORA-1173; `formal/A2/MoveKeep.lean`, design in `formal/A2/MOVE_KEEP_DESIGN.md`). nurlc keeps a view of `a` after `: W w @ W { a 1 }` (Agora #799). A2's typing ends the view at the move. This is the first entry of `formal/CLAIM.md`'s "Outside A2". Now:
  - `A2.MovedInto.viewsOK` / `valOK`: a move of `y`'s owned value into a fresh `x` as a part of its value keeps every block where it was. Whatever a dependency rooted at `y` validated, the same dependency rooted at `x` validates.
  - `A2.keepCtx`: the context after `letv x (pair y z)` with every dependency on `y` rooted at `x`. It is well formed, reaches no binding from itself, and keeps names and fresh borrows (`CtxWF.keep`, `NoSelf.keep`, `NameWF.keep`, `FreshOK.keep`).
  - `A2.MInv.keepStep`: the step of `letv x (pair y z)`, `y` an owner and `z` an integer, keeps the memory invariant in that context.
  - The typing rule that uses these comes next; until then the shape stays outside A2.

### Added

- **formal A2: the reach through borrowed parameters, and its laws** (AGORA-1159, for AGORA-1077 item 1; `formal/A2/Typing.lean`, `formal/A2/Steps.lean`, `formal/A2/TypingFacts.lean`). `Reaches Γ v r` says that `v` reaches `r` through a memory dependency, or through a live borrowed parameter that reaches `r`. `NoSelf Γ` says that no live binding reaches itself. The new lemmas prove that `NoSelf` is kept:
  - by kills, scope ends, new slots and moves;
  - at the end of a live borrowed parameter's scope (`NoSelf.exitRoot`), the step a direct, one-step form of the invariant could not take;
  - by a weaker context whose extra dependencies reach nothing back (`NewNoReach`, `NoSelf.of_new`).

  `formal/A2/COUNT_DESIGN.md` records why the invariant belongs in `MInv`, the form `Weaker` must carry, and the work that remains: carrying `NewNoReach` across a call's lift in `A2/Rename.lean`.

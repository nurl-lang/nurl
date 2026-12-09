### Added

- **formal A2: the reach through borrowed parameters, and its laws** (AGORA-1159, for AGORA-1077 item 1; `formal/A2/Typing.lean`, `formal/A2/Steps.lean`, `formal/A2/TypingFacts.lean`). `Reaches Γ v r` says that `v` reaches `r` through a memory dependency, or through a live borrowed parameter that reaches `r`. `NoSelf Γ` says that no live binding reaches itself. The new lemmas prove that `NoSelf` is kept:
  - by kills, scope ends, new slots and moves;
  - at the end of a live borrowed parameter's scope (`NoSelf.exitRoot`), the step a direct, one-step form of the invariant could not take;
  - by a weaker context whose extra dependencies reach nothing back (`NewNoReach`, `NoSelf.of_new`).

  `formal/A2/COUNT_DESIGN.md` records why the invariant belongs in `MInv`, the form `Weaker` must carry, and how it is carried through calls.
- **formal A2: the memory invariant now proves that no live binding reaches itself** (AGORA-1159, for AGORA-1077 item 1). `MInv.noSelf` is a field of the invariant, and every step, call and weakening proves it.
  - `Weaker` has a fourth part, `NewNoReach`: whatever the weaker context holds beyond the stronger reaches nothing back.
  - The typing carries `NoSelfDep`, the one-step form of the property, through calls, panics, exits, loops and scope ends, and across a call's lift (`formal/A2/Rename.lean`).
  - The checker in `formal/C/` decides the new premises.
  - A change to a live owner's own tree no longer relies on a view in that tree staying valid through a share of the owner (`ViewsOK.keep_noSelf`). That case cannot arise for a live owner.

  Two changes make the model refuse more; nurlc is unchanged:
  - A callee's summary may no longer store an `inout` parameter's view into that same parameter. `FnOK` checks `o.2.1 ≠ o.1` for every `outHolds` entry. A2 roots a view at a whole binding, so such a view is a dependency of the parameter on itself. nurlc tracks it field by field (the `callee_leaving_its_inout_struct_viewing_its_own_field_then_the_field_grown_is_refused` probe), and such a callee is outside A2.
  - The checker accepts a weakening only when it can show that the extra dependency is rooted elsewhere than its binding.

  `formal/A2/COUNT_DESIGN.md` records the design, and `formal/rules/t1159.md` adds the rules row.

### Changed

- **Formal: a call that changes a value through a borrow may pass a text beside it** (AGORA-1316 stage 4c, `formal/A2/THRU_PARAM_DESIGN.md`).
  - `( add_unique arr name )` passes the text `name` beside the value `arr` it changes. `ThruCallOK` asked that such a call passes no views. It now asks that views go to parameters whose types hold them (`argMemF`). As before, no other argument may reach the value the call changes (`ThruArgsOK`).
  - The callee changes nothing through those views: in a function with a `thru` parameter, every ordinary region (of a parameter that is no `thru` one) is sealed (`regionS`), and a body that changes elements through one is refused.
  - A closure's interface that changes elements through a borrow has no `thru` parameter (`Implements`).
- `C/ThruWitness.lean`: `name_prog`, `name_views`, `name_self`, `sealed` and `sealed_read`, each checked by the kernel.
- With its parameters marked by hand, as the translator will mark them (stage 5b), every function of `jira_manager`'s term is accepted. No program changes yet: the translator puts no parameter in `thru`. The proof is complete, with no axiom added.

### Added

- **A2 has recursive enums and structs** (AGORA-1187). `formal/A2`'s types gain `mus a b` and `mup a b`: `sum a b` or `prod a b` in which `rv` stands for the type itself. This is the type a recursive `%Json` becomes, where a `Vec` of the enum is one of its variants' payloads.
  - A value of such a type is a value of its unfolding (`Ty.undtor`, each `rv` replaced by the type). So the enum and struct rules (`isl`, `getl`, `getr`, `takel`, `taker`, `fst`, `snd`) read it unchanged, as they read a destructor type.
  - `Ty.ok` admits one only of plain data (numbers, `Vec`s, structs and enums of them) whose `rv` lies under a `Vec` (`plainR`, `guardR`). Every unfolding is then one heap node deeper, and a value of the type is a finite tree.
  - A new right-hand side, `fold y σ`, moves an owner of the unfolding into a binding of the recursive type `σ` (`EvalR.fold`, `RhsT.fold`). It is the one step that changes a value's type to a recursive one, and it changes nothing at run time.
- Every theorem of A1, A2, A3, B, C, D and F holds over the extended types, with no statement weakened and no new axiom (`formal/check.sh`: the three standard axioms only).
  - The proofs gained the new cases: drops (`noDropd`, payloads and elements under `mus`, `mup` and `rv`), views (`ViewsOK.undtor_iff`, `SharesOK.undtor_iff`), progress, names, renaming, reachability and leaks, A3's lock rules, and C's destructor reading (`tyDtors`).
  - `RhsT.wf_move` is shared by a move and a fold.
- The translator emits both: a recursive data enum becomes `mus`, and its variant literal is folded in (`fold`), as `t1187-data-enums.md` describes.

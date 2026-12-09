### Changed

- **Phase D places a body that pushes into a `Vec` in its graph (AGORA-1130).** A push of an element that owns nothing (`vec_push v 7`) used to stop the embedding with "SK.ofStmt does not read its body: a statement .push". D now reads it as `SK.push x y`. Its ideal lowering runs no operation: the `Vec`'s slot keeps its block, which now holds one more element, possibly in a new buffer (`pushRealloc`). nurlc's register copy of the `inout` argument is quiet in the shadow.
  - The proof: `D.Tie.push_lowK` proves the step against A2's `push` and `pushRealloc` rules. It uses `D.Tie.relK_reval` (an owning slot given a new value in place keeps the frame, the journal and the own bits, via `frameRelR_reown` and `HeapOK` after the step), and is added to `stepK_low`, `EmbE`, `embBX` and their soundness proofs. No theorem statement was weakened and no axiom was added.
  - `SK.Calls` requires the element to own nothing (`own y = false`). tv_embed refuses a push of an owning element ("a push of an element that owns"), since that push moves the element out of its slot.
  - Coverage: on the certify corpus, functions placed in their graphs go from 14 to 17 of 66. `vec_push_len`'s and `view_len`'s mains now embed.
  - The nurl-cert tests follow: the no-claim example is now `raw_strings_literal_and_fresh` (a raw text no slot holds), `vec_push_len` is a placed example, `view_len` gains a raw-text function, and the `--rebuild` swap uses a program whose main still does not embed. Drops.lean is made from the bundle's term, so a refused term swapped in under `vec_push_len` (whose main is now placed) is refused by the Drops check before Lean runs. The test asserts that now, and its Lean-refusal case uses a twin of `use_after_move_refused` that pushes through the alias, for which both terms give the same Drops.lean.

- **Phase D reads field reads and borrows as lent bindings (AGORA-1130).** Before, `SK.ofStmt` stopped at "a binding of .fst" and at `.snd` and `.borrow`. A2 evaluates each of these, and `.view`, without changing the store, to a value that owns nothing (`EvalR.fst`, `.snd`, `.borrowOwn`, `.borrowBor`, `.view`). So one constructor now covers all four.
  - **Break (formal names):** `D.Tie.SK.letView x y` is now `D.Tie.SK.letLend x l`, with `l : D.Tie.Lend` (`.view y`, `.fst y`, `.snd y` or `.borrow y`) and statement `.letv x l.rhs`. `LowK`, `Emb`, `EmbE`, `letView_lowK` → `letLend_lowK` are renamed to match. The new `D.Tie.Lend.eval` gives the step's two facts for every case, so the proof is unchanged otherwise.
  - **Migration:** the in-repo users are formal/D and a test comment; there are no others.
  - **tv_embed:** reads `.fst`, `.snd` and `.borrow` (`TC_FST`, `TC_SND`, `TC_BORROW`) as it reads a view, as an expression's binding.
  - **Coverage:** corpus functions placed go from 17 to 20 of 66: `struct_fields_read`'s `sum`, `struct_raw_text_field_handed_to_a_reader`'s `show`, and `clo_two_captures_passed_to_a_function`'s closure. A test pins `sum`.

- **Phase D reads a change of a `Vec`'s elements through a borrow (AGORA-1130).** These are `vec_push`, `vec_truncate` and `vec_set` reached through a borrow: `.edit b x e`. Before, `SK.ofStmt` stopped at "a statement .edit".
  - `D.Tie.SK.edit b x e` is that statement. Its ideal lowering runs no operation (`LowK.edit`).
  - `D.Tie.edit_lowK` proves every rule: `editPush`, `editPushRealloc`, `editTrunc`, `editSet` and `editSetOOB`. The owner's slot gets a new value in place (`relK_reval`), and the element taken in owns nothing (`SK.Calls`: `Edit.Lends`).
  - tv_embed reads `.edit` (`TC_EDIT`, `SKN_EDIT`) as it reads a push, and refuses an element that owns.
  - Coverage: 20 → 22 of 66. The mains of `string_grown_by_chars` and `string_grown_by_a_one_field_struct_byte` are now placed; a test pins the first.

- **Phase D reads element reads and panics (AGORA-1130).**
  - **Element reads:** `Lend` gains `.at y i` (`vec_at`) and `.sat y i` (`slice_at`). A2 evaluates both without changing the store, to an element that owns nothing; out of range they panic (`EvalR.atOOB`, `.satOOB`). `Lend.eval` covers them with no change to its proof.
  - **Panics:** `D.Tie.SK.panic` is the `panic` statement. It has no lowering: no run through it ends normally, and A2 has no normal step for it but a reap (`panic_lowK`). So `EmbE.panic` places it anywhere, and the check accepts it as `EAE.skip`.
  - **tv_embed:** reads `.at` and `.sat` as lent bindings and `.panic` as `SKN_PANIC`, which ends wherever its block wants it to. The prescan no longer refuses `.panic`.
  - **Pinned examples:** `formal/D/EmbCert.lean`'s `.sat` example is now accepted, and its refusal example moves to `.pop` (an element moved out). `formal/D/Embed.lean`'s examples follow.
  - **Coverage:** 22 → 24 of 66: the mains of `vec_elements_read_between_pushes` and `foreach_summing_a_vec`. A test pins the first.
  - **Not yet placed:** `vec_numbers_stored_by_index` and `vec_reserved_then_pushed` now stop at "a branch that is not at the end of a block with two successors". nurlc's bounds check before a `vec_set` is not where the term's branch is.

### Fixed

- **tv_embed: a scope node's slot sets were owned twice.** In `__te_emb`, a scope whose body cannot end normally passed `. rb k1` and `. rb k2` by value into `__te_node`, which stores them, and then returned the same vectors in its `TeR`. The ownership checker on this branch rejects this as a use after a move. It now passes copies (`__te_copy`), as the neighbouring cases already do.

### Changed

- **nurlc's core IR shows a raw-text join's literal arms, and the certificate translates the join as a view of static text** (AGORA-1187). For `? v \`T\` \`F\`` and `?? o { T x → \`some\` F → \`none\` }`, the core IR used to declare the join (`let j none`) but show no arm's value: a literal was an operand with nothing to track.
  - Each such arm now gives the join its literal: `assign vJ use c`, with the bytes in the values IR (`core_arm_end`). Emitted code is unchanged, byte for byte, for nurlc itself and every example.
  - The `.nu` translator reads a join of raw text whose every arm is a literal as nurlc compiles it. nurlc joins the constants' addresses and copies nothing, so the join is a view of static text (`Rhs.slit`), and so is an immutable binding of it.
  - The values IR's translation reads it the same way (`vterm`). Its literal assignments now read the literal's bytes at the operand after the target.
  - A function that prints such a join, hands it back, or hands back a binding of it is now translated and proved. Before, these functions were left to stubs (#2886's "raw text bound before its value"). Examples: 34 accepted (was 33), 3 more own functions conditional. `C.Elab` still leaves such a join out (stricter).
  - Test program `packages/nurl-cert/tests/raw_text_join_of_literals.nu` now expects every function proved.

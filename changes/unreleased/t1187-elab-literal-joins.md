### Changed

- **The kernel builds the term of a join of literals and of a function handing back only literals** (AGORA-1187). C.Elab, the Lean mirror of the `.nu` translator, refused both (stricter), so such a program's certificate rested on the translator's term (its ledger row) instead of Cert.elab. Examples affected: `pb`'s `( nurl_print ? v \`T\` \`F\` )`, and `glyph`'s `^ \`✦\``.
  - A join of raw text whose every arm is a literal (`litJoinB`) is now a view of static text in C.Elab, as in the translator (`__lit_join`). The same holds for an immutable binding a `let … use` chain gives one's value (`staticJoinRefB`).
  - A function whose every `ret` is a literal or such a join (`litOnlyB`, the translator's `lit_only`), lent from no parameter, hands back `.slice .int` lending nothing. A literal it hands back is `.slit []` (`Ctx.resSlit`).
  - Examples: math_basic, time_basic and primordial are now certified with Cert.elab (the kernel built the term), not the translator's term.
  - New Elab corpus program `tools/ncore/elab/literal_joins_handed_back_and_printed.nu`: it matches by `decide +kernel`.

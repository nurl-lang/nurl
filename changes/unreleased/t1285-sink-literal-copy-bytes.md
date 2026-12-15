### Fixed

- **In the values-mode term, the copy of a literal handed straight to a raw-text `sink` parameter carries the literal's bytes** (AGORA-1285, reported by CodeRabbit on #2882). For `( take \`direct\` )` with `@ take sink s x`, nurlc hands the call a copy of the literal's static text (`__nurl_sinkstr`). The `.nu` translator's values mode made that copy an empty buffer (`.new .int`), because only a copy of a view binding recorded its source. F's term would then have given the callee a value the program does not have.
  - The copy is now a fresh text of the literal's bytes (`F.VRhs.text [.lit bs]`), which erases to the same buffer, so `vp_erase` holds.
  - A literal whose bytes the values IR does not carry is refused in values mode wherever it is handed to a raw-text parameter, not only a view parameter.
  - F.model still does not model a function with a `sink` parameter, so no model of such a program is claimed (it is reported "not modelled").
  - New probe `tools/ncore/certify/literal_handed_straight_to_a_sink.nu` in the certify and fmodel corpora. formal/CLAIM.md states the case.

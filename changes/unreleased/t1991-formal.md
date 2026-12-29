### Changed

- **The proof builds without a warning on Lean 4.35** (AGORA-1991): the 549 it
  printed were deprecated names, simp arguments and binders nothing used.
  `formal/check.sh` fails on one. No theorem's statement changed.

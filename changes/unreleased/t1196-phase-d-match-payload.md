### Added

- **Phase D places a match arm that lends its enum's payload** (AGORA-1196,
  part 1). `.letv x (.getl y)` and `.letv x (.getr y)` are what a match on a
  borrowed or owned enum binds. They are now lent bindings in
  `D.Tie.Lend` (`getl`, `getr`), read by `D.Tie.SK.ofStmt` and by
  nurl-cert's `tv_embed.nu`. A2 evaluates each without changing the store,
  to a value that owns nothing (`EvalR.getl`, `EvalR.getr`), and the other
  variant panics (`getlP`, `getrP`). `D.Tie.letLend_lowK`,
  `D.Tie.Lend.eval` and `D.Tie.SK.ofStmt_sound` cover them unchanged, with
  no new axiom and no weakened statement (`formal/check.sh`: A1–F
  complete).

  A function that matches a `!v IoErr` parameter (nurl-cert_test.sh's
  `rmatch`) now embeds. It was refused with "a binding of .getl" before.
  In the certify corpus, `option_built_and_matched`'s `main` now reads
  past its `.getr` and stops at the call that returns its `?i` by value
  ("no emitted operations shadow [.panicPt, .new 1, .jpush 1 1]"). The
  other 85 programs embed exactly as before. `.inl` builds an owned
  heapless value, as `.pair` does, and stays with AGORA-1194's model.

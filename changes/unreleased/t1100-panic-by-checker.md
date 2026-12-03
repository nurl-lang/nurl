### Added

- **formal D: a call that may panic, from the checker's verdict** (AGORA-1100, step 2c-iii; formal/D/CallWhole.lean).
  - `panicPt_of_pre`: where the checker accepts a run `pre ++ panicPt :: rest` (`runJCPre`, which `D.checkCFG_prefix_sound` gives for every finite execution of a certified graph) and `pre` took the frame to `st`, the journal drain at the call succeeds, the `panicPt` step keeps `st`, and `FrameRelR` holds as before. The call's simulation takes the panic point from the certificate instead of from `tie_panicPt`'s premise that every owning slot is in the journal. That premise would have needed journal pushes in the lowering and a completeness proof for them.
  - `runJCPre_after`: an accepted prefix run is still accepted after any part of it that ran.
  - No NURL program, nurlc, nurl-cert or runtime code changes.

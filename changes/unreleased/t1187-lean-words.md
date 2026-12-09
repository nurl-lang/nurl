### Performance

- **`Elab.lean`'s words leave out what the kernel never reads** (AGORA-1187). The words of `Program.core` (`cert_words`, `words.nu`) are what the kernel elaborates `Cert.elab` from. Every type the kernel looks up scans all of their top-level lines. They now leave out three kinds of line:
  - `prim` lines: no rule of `C.Elab` reads them.
  - A `ty` line of a type named `%…` or `{ … }` that no printed line could name (`__wd_tyrefs`). It is kept when one could, closed over the `ty` lines printed.
  - In an unconditional certificate, the records of the library functions the program calls. `progOfS` leaves them out when nothing is assumed, so only a conditional certificate's stubs read them.

  `elabIR` answers the same on every certify program and hole probe (`tools/ncore/elab_parity.sh`, which also runs it on every line). translate_test 1c checks the rule against a Python reading of it. `nurl-cert verify` writes the words again with the same rule.
  - Measured with `nurl-cert certify` against the base before the library stubs (median of 3 runs, peak memory):
    - Same bundle on both sides: `sand` 4.63 → 4.26 s and 627 → 602 MB; `doomfire` 4.15 → 4.07 s and 631 → 596 MB; `pixels_demo` 4.41 → 4.38 s and 627 → 596 MB.
    - Bundles that now also carry `Cert.elab`, which the base did not build: `gameoflife` 3.98 → 4.12 s, `math_basic` 1.74 → 3.18 s, `audio_tone` 2.54 → 3.61 s, `transport` 4.19 → 6.12 s and `replicated_counter` 4.44 → 6.98 s. Before this change the last two took 10.2 s and 14.9 s, at 1.1 and 1.35 GB.
    - Programs the base left unsupported and that now certify: `ws_client` in 6.8 s, `supervisor` in 3.3 s.
  - **Migration:** a bundle's `Elab.lean` changes, so `verify` refuses one made by an earlier `nurl-cert`. Run `nurl-cert certify` on the program again. No bundle is committed in the repository.

### Fixed

- **nurl-cert reads the whole list of axioms Lean prints for a claim, and a report it cannot read is no report** (AGORA-1070). A claim's status comes from the axioms `#print axioms` lists for it. Lean breaks a list too long for 120 columns after every comma, and nurl-cert took the message by its first line: `[propext,` and three more lines read as `propext` alone, so a claim would have read `proved` whatever else it rested on. No bundle got a wrong `proved` from this: under `kernel` the claims' lists fit one line, and an axiom reaches a claim only through `formal/`, whose own gate found none (above). Under `fast` every list is long, so every `validated` claim's `axioms` held `propext` only and never the compiled-code axiom the documentation says it lists.
  - Each message of Lean's is now one whole report. It counts only in one of Lean's two forms (`does not depend on any axioms`, or `depends on axioms: [...]` closed by the message's end); anything else, or two reports of a name that differ, leaves the claim `open`.
  - Under `fast`, `validated` now requires a compiled-code axiom (`…._native.native_decide.ax_…`) in the list. A list of standard axioms only is `open` there: the profile decides by compiled code, so that is not its proof's list.
  - `tests/axioms_unit.nu` holds the cases, with Lean 4.35's own texts: a list over four lines with another axiom in it is `open`, not `proved`. The fast profile's test reads `claims[].axioms` in place of the ledger row's wording, and a manifest with the lists cut at their first line does not verify.

### Changed

- **A `fast` bundle made before this change does not verify**: its manifest lists `propext` where Lean lists four axioms. Certify it again (`nurl-cert certify prog.nu --profile fast`). `kernel` bundles are unchanged, byte for byte.

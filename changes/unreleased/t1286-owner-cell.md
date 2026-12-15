### Added

- **A result owned on some calls and lent on others, whose owned answer hands over storage, is read through an owner cell** (AGORA-1286). Example: `pick` hands back its parameter or a fresh String, and nurlc's per-call ownership bit says which. Until now such a function was refused ("a result owned or lent per call"): A2's results are owned or lent, one or the other.
  - The `.nu` translator now reads the bit as A2's owner-cell encoding, already typed in `formal/A2/DynCell.lean`, where `memory_safe` and `no_leak_end` apply to it. No new formal rule, axiom or checker mode was needed.
  - The function takes a last parameter, an option of its result's type, handed `inout .replace`. A fresh answer goes into it: one bound once by a call whose result is owned on every call, or by a literal. The result lends the cell's payload (`.inner`) or the parameters `lkind` names. Any other answer is left untranslated.
  - Each caller binds a `none` cell around the call. The result is a borrow, and the cell's scope end is nurlc's release under the bit.
  - A caller that moves the result (hands it back, gives it to another binding, or passes it to a `sink` or `inout` parameter) is left untranslated with its reason, so no program becomes refused. `C.Elab` leaves both out (stricter).
  - `packages/nurl-cert/tests/owned_or_lent_per_call.nu`: `pick` and `main` are translated and certified; `keep`, which hands pick's result back, is left out.

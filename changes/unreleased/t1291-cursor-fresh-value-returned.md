### Fixed

- **A `: ~` binding of a parameter that is given a value of its own and handed back no longer leaks it** (AGORA-1291). Example: `: ~ String x p  ? c { = x ( string_from … ) } {}  ^ x`.
  - nurlc answered "lent" on every run of such a function, so the fresh value went to the caller as a borrow and no one released it. That is one leak per call: 1,000 Strings for 1,000 calls under valgrind.
  - The function now answers per call by the binding's drop flag (`retdyn=1`, `retost=1`), so the caller releases the fresh value and never the argument.
  - The rule applies only where the binding is written a value on some path (`__mostw`) that may be storage of its own (`__most`). A cursor changed only in place (`_h2_prune_closed`'s) keeps its answer.
  - The emitted code is unchanged, byte for byte, for nurlc itself and every example.
  - The certificate refused such a program, which failed safe. It is now accepted, with the function left to a stub ("an answer per call neither fresh nor a parameter's"), not refused.
  - Regression test `compiler/tests/cursor_over_a_parameter_given_its_own_value_returned.nu` reports `live: 0`; it was 10 before.

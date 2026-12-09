### Added

- **A conditional certificate takes in the library functions the program calls, each assumed by a stub** (AGORA-1187). A library function that an own function of the program calls joins the translated program with its body left out. It is assumed by a stub built from its signature and its call summary (`__fn_stub`; C.Elab's `progOfS` and `fnStubElab`).
  - Its ledger row reads "a library function, assumed". `verify` rebuilds the set from the bundle's `Program.core`, and the capabilities (`N.cap`) carry each stub's classes.
  - `verify` now matches an assumed function to its coverage row by name. `Program.lean`'s indices count the library functions taken in, and coverage lists only the program's own.
  - A stub that cannot be built over the program is left out, and a call of that function is refused as before. That covers a function whose signature is outside the translation, or one whose result views what it was handed.
  - `ws_client`, `supervisor`, `supervisor_strategy`, `math_basic` and `transport` now have the kernel-built term (`Cert.elab`). Earlier, C.Elab refused them, or built a program other than the translator's.
- C.Elab reads more of what the translator takes, with no checker rule changed:
  - a closure code's stub, from the signature its body would have (`cloSigElab`, shared with `cloFnElab`);
  - a result `{ i1, T, E }` and an enum whose variants carry only numbers, in any program, not only one that spawns (`tyR`). A result's error payload is read and a result literal refused in any program too, as the translator does;
  - a dotted destructor-only type name such as `%dyn.NetTransport` (`dNameOk`).
- C.Elab refuses what the translator refuses, so `tools/ncore/elab_parity.sh` finds no term C.Elab builds alone. Two rules:
  - a library function enters the program only in a conditional translation, and only assumed;
  - a closure code that changes a capture its environment holds is not translated.

### Changed

- **A closure that changes a capture its environment holds is assumed by a stub, not translated** (AGORA-1187). Its environment is taken lent (`Implements`: `.inp`), so a body changing it through the environment cannot be checked yet. The program is decided by the conditional term instead. `clo_pushes_under_a_view_of_its_capture_refused` stays refused (`C.certOK2BA`), and `tools/ncore/elab_parity.sh` lists it as declined on purpose until mutating closures are translated.

### Fixed

- **A stubbed function's closure types keep the program's interface numbering** (AGORA-1187). A function given a stub now meets the closure types its translation would meet (`__clo_meet`, C.Elab's `cloScanT`). So the program's closure interfaces and their indices no longer depend on which functions were translated.
- **A stub may not assume a result that views its arguments** (AGORA-1187). A library function returning a slice, such as `slice_of_str`, got a stub whose result was owned. No checked body has that signature, and a caller could keep the view with no lender behind it. A result that is lent is likewise left to a body the translation checks, as C.Elab already did (`borrowedB`).

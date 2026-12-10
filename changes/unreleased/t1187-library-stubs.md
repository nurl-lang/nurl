### Added

- **A conditional certificate takes in the library functions the program calls, each assumed by a stub** (AGORA-1187). A library function that an own function of the program calls joins the translated program with its body left out. It is assumed by a stub built from its signature and its call summary (`__fn_stub`; C.Elab's `progOfS` and `fnStubElab`).
  - Its ledger row reads "a library function, assumed". `verify` rebuilds the set from the bundle's `Program.core`, and the capabilities (`N.cap`) carry each stub's classes.
  - `verify` now matches an assumed function to its coverage row by name. `Program.lean`'s indices count the library functions taken in, and coverage lists only the program's own.
  - A stub that cannot be built over the program is left out, and a call of that function is refused as before. That covers a function whose signature is outside the translation, or one whose result views what it was handed and is not a slice nurlc marks lent (AGORA-1193, below). It covers a function that can be handed a closure too: its body calls the closure, which a stub does not name, so no real body would complete the stub (`Completes` asks the same calls) and the certificate would say nothing of the callback (`tyHoldsClo`). So does a library function whose own body calls a function of the program, one of its own or another library function the program's own functions call, itself included: the stub names no callee, so its real body would not complete it either (`progOfS`, `__lib_stubs`). The callees are checked against the library functions first selected, before any is left out, so a function that calls one left out for this rule is left out too. Over `examples/`, 24 own functions that call such a function are therefore unsupported, where they would be open (23) or conditional (1), and one program is unsupported, not accepted. No function proved changed, and every program main accepts is still accepted.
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
- **A stub assumes a result that views its arguments only as nurlc marks it lent** (AGORA-1187, AGORA-1193). A library function returning a slice, such as `slice_of_str`, got a stub whose result was owned. No checked body has that signature, and a caller could keep the view with no lender behind it. A slice result is now assumed only as nurlc's summary marks it lent, a borrow of the parameters it names (`lentSig`, AGORA-1193). An owned slice result is refused, and any other borrowed result is still left to a body the translation checks, as C.Elab already did (`borrowedB`).
- **A library function's second record of a name is not counted** (AGORA-1187). The translator takes the first record of a library function's name. `cert_prog_functions` numbers it the same way. The capability table (`caps.nu`) and C.Elab's `progOfS` (`firstLibs`) kept every record, so a repeated name shifted every index after it. They now keep the first record too.
- **A failed stub probe leaves no type expansion behind** (AGORA-1187). `__mod_settle` restores the expansion stacks (`expanding`, `rvhit`, `clo_list`) after a stub that cannot be built. The translation's own loop restores `rvhit` too now, beside the two it restored.

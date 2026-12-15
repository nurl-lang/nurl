### Changed

- **A library function that calls another taken-in function is now assumed, not left out** (AGORA-1187). In a conditional certificate, each library function the program calls is taken in as a stub. Until now, one whose own body calls another function of the program (`elapsed_ms_since` calls `monotonic_ns`) was left out of the program, and any call of it was refused ("call of …, not in the program"). The stub could not name the callee, so no real body would complete it (`C.Completes` asks for the same calls).
  - The stub now keeps those calls. It names each callee, `(.letcall 0 g [] .skip)`, in the order the body first names it, so the real body completes it.
  - Both sides of the mirror do this: nurl-cert's `__lib_calls` and C.Elab's `libCallsBody` (`progOfS`).
  - Examples: accepted programs 34 → 36 (csv_demo, smtp_send); unsupported own functions 214 → 202; conditional 41 → 47; 0 refused.
  - New test program `packages/nurl-cert/tests/library_function_calling_another_taken_in.nu`: accepted, Cert.elab, verifies.

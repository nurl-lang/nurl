### Added

- **`C.Elab` reads the standard library's `Shared T` as A3.5's cell share, as the `.nu` translator does since #2892** (AGORA-1187).
  - `tyR` gained a `.cell` case. `sharedPay` reads the `ty` line: base `Shared`, one type argument, a library drop. `cellPayB` takes a payload built of numbers, buffers, pairs, sums, lock and cell shares. A payload named with raw text is left out.
  - `.cell` joins nurl-cert's list of constructors the kernel's term may hold (`ELAB_CTORS`). A term that holds it names a new ledger row, `enc-cells`, with its design note, and the claims' premises name it too.
  - A program holding such a handle, whose payload is within C.Elab's subset, now has its term built by the kernel (Cert.elab) rather than taken from the translation ledger row. Example: a `PNCounter`, a payload of Vecs of numbers.
  - New test program `packages/nurl-cert/tests/shared_counter_is_a_cell.nu`: accepted, Cert.elab, the bundle verifies.

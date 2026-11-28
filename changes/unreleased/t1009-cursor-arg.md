### Changed

- **nurl-cert: a cursor over a local owner handed to a function certifies as the owner handed on** (AGORA-1009). Take a `: ~` cursor of a `Vec` or a `String` over a local owner, bound once and never pointed elsewhere, handed to a parameter its callee does not declare `inout`. It shares the owner's handle, so what the callee does to the buffer it does to the owner's. The translation handed the callee the cursor's borrow, which A2 refuses for a parameter the callee changes, so a correct program was refused. Now the owner is handed on. A parameter declared `inout` keeps the borrow, since the callee could put another value in the cursor's own slot. `C.Elab.elabIR` builds the same term. The hole probe `container_and_a_cursor_of_another_handed_to_a_callee_that_loops_and_grows` now certifies, and no other verdict changes.

### Performance

- With AGORA-1009 parts 2 to 4, certifying the 62 certify programs takes 0.100 % fewer instructions than main 4e96adcf0 (45 programs fewer, 17 more). Certifying nurlc itself takes 0.54 % fewer (79.65 G against 80.09 G), and the summed peak memory is 0.05 % lower.

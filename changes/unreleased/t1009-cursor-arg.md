### Changed

- **nurl-cert: a cursor over a local owner handed to a function certifies as the owner handed on** (AGORA-1009). Take a `: ~` cursor of a `Vec` or a `String` over a local owner, bound once and never pointed elsewhere, handed to a parameter its callee does not declare `inout`. It shares the owner's handle, so what the callee does to the buffer it does to the owner's. The translation handed the callee the cursor's borrow, which A2 refuses for a parameter the callee changes, so a correct program was refused. Now the owner is handed on. A parameter declared `inout` keeps the borrow, since the callee could put another value in the cursor's own slot. `C.Elab.elabIR` builds the same term. The hole probe `container_and_a_cursor_of_another_handed_to_a_callee_that_loops_and_grows` now certifies, and no other verdict changes.

### Performance

- This step's checks look at the argument's own `v` line first, a mutable binding of a `Vec` or a `String`, before any table of the function is built. Against main 3e9ddf384 it costs +0.040 % instructions over the 62 certify programs and +0.035 % certifying nurlc itself (79.62 G against 79.59 G), with the same peak memory. AGORA-1009 as a whole, against the main it started from (60fef6f3d / 4e96adcf0), stays faster: −0.10 % over the certify programs and −0.5 % for nurlc.

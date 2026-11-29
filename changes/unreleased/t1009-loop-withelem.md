### Changed

- **nurl-cert: a loop that changes its element certifies as A2's `withElem`** (AGORA-1009, AGORA-994's loop-element family). In nurlc a `foreach x v` element is the element in place, so a change made through it, or through a cursor over it, changes the container's element (agora #482). The translation read each element through the loop's view (`.sat`), which may not be changed, so the program was refused. Now each round hands the element over with `withElem` and gives it back after the body. This applies where the body changes the element, `v` is an owner the body does not name, the element is no number, and nothing in the body leaves the loop. The element is then a root for the cursor rules of AGORA-1009's earlier parts. The hole probes `loop_element_cleared_by_a_helper_through_a_cursor_over_it` and `views_of_nested_loop_elements_kept_across_a_later_loop_reusing_the_names` now certify, and no other verdict changes.

### Added

- **formal C: the verified checker takes a `withElem` body that holds exits of its own** (AGORA-1009). `C.checkXTc` checked an element handed over (`withElem`) only with the exit-free checker, `checkStmt2Tc`, so a body holding a loop was refused although A2 types it: the loop's exits stay in the body. The new case tries `checkStmt2Tc` first, so every verdict it gave before stands. Then it checks the body with `checkXTc` itself and accepts where no exit obligation leaves the body. Its soundness case in `checkXTc_sound` takes the body's typing at the empty exit context, which is what `StmtT.withElem` asks for. No axiom is added and no statement changes.

### Performance

- Against main f1f2d0b49, this step costs +0.053 % instructions over the 62 certify programs (`perf stat -e instructions:u`). The verified checker's new `withElem` case is part of what the kernel instantiates at every statement; an inline version cost +0.08 %, so the case calls two helpers. Certifying nurlc itself is unchanged (79.62 G), and the summed peak memory is 0.02 % lower. AGORA-1009 as a whole stays faster than the main it started from: about −0.05 % over the certify programs and −0.5 % for nurlc.

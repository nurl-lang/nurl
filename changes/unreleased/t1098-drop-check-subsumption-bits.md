### Performance

- **The drop-path check compares an edge's states on bit sets** (AGORA-1098). Every certified program checks its `Drops.lean` in Lean's kernel (`D.checkCFGs`, `decide +kernel`). At every edge, `D.subAbs` asks whether the block's end state is covered by its successor's invariant. It pairs the groups of the two states, then:
  - asks of that list, for every two pairs, whether the pairing is one-to-one (`mapInjective`);
  - asks for each slot whether a pair is in it or ends in a group (`subSlot`).

  Each question walked the pair list, so an edge cost the square of the slots. On the certify corpus's largest program (`joins_each_freeing_a_different_vec`: 44 slots, 67 blocks) the kernel's evaluation was about 710 MB and 5 s of the check's 1.07 GB and 7.7 s.

  `D.subAbsF` keeps the pairing as two numbers, whose bit operations the kernel runs natively:
  - the pair `(a, b)` is bit `a · W + b`, with its transpose alongside (`D.pairBits`);
  - a pair is then one `testBit`, and "some pair ends in `gb`" is a non-empty row (`D.rowOf`);
  - the pairing is one-to-one when every pair's row, and its transpose's, is its own bit (`D.injB`), which is linear in the pairs.

  The row width `W` is the larger of the two states' next group numbers, so no pass over the slots is needed for it. A pass over the pairs alone asks both groups of every pair below it before any set is built, so a set never passes `W²` bits, whatever a witness holds. When a pair's group is not, or when `W` passes 256, `D.subAbs` itself is taken, which answers without a set.

  Proof: `D.subAbsF_eq : subAbsF a b = subAbs a b`, so `D.checkCFGF_eq` and the soundness theorems are as they were, and the same graphs are accepted and the same refused. No axiom; `formal/check.sh` is complete. The model (`subAbs`, `AbsInv`) and its soundness proof stay on the list.

  Lean's check of `Drops.lean`, against main's library, min of 4 alternated runs:

  | Program | Before | After |
  |---|---|---|
  | `joins_each_freeing_a_different_vec` | 1070 MB / 7.0 s | 849 MB / 5.1 s |
  | `ecdsa_verify_matrix` | 670 MB / 3.65 s | 622 MB / 3.31 s |
  | `http_static_traversal` | 500 MB / 2.06 s | 498 MB / 2.04 s |
  | `owners_rotated_in_a_loop` (small) | 312.8 MB / 0.32 s | 312.9 MB / 0.32 s |

  Over the 68 certify programs, `nurl-cert certify` against the session's start (min of 5 alternated runs, each side with its own `nurlc`): wall −0.76 %, CPU −0.77 %, peak RSS summed −0.50 %, the largest peak 1111 → 900 MB; every program exits as it did. The drop check itself decides as before by `D.subAbsF_eq`.

  A first cut that found `W` by a pass over both states' slots cost `http_static_traversal` +6 MB. The pass over the pairs alone does not.

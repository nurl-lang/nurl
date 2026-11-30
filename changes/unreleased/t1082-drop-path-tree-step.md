### Performance

- **The drop-path check steps a block on a tree of slots** (AGORA-1082). `D.stepAbs` keeps a function's drop slots in a list: a read walks to its slot, a write rebuilds the list up to it, and `hasOtherGrp` (is another slot holding this value?) scans every slot with a walk for each, at every `off`. One operation cost the kernel the number of slots, an `off` of a value's last holder their square, and nurlc gives each unnamed temporary a slot. `D.stepAbsT` is the same step with the slots in a radix tree (`C.CtxT`): a read or a write is the slot number's bit length, the groups the slots carry are a bit set of each subtree (`grpsT`), so "does another slot carry `g`" is one bit of the tree with the slot taken out, a `killGrp` passes over the subtrees that do not carry `g`, and a panic point's "every live group is in the journal" is an inclusion of two bit sets.
  - A block of fewer than 8 operations is stepped on the list, as before (`stepBlockH`): building the tree and reading it back costs about the slots times their bit length, which a short block does not pay back (`joins_each_freeing_a_different_vec` has 134 blocks of about one operation each). So is one whose group numbers may pass 2^16 (`grpBound`): the tree's group sets are numbers with a bit for each group number, and a witness may count its groups from anywhere (from 2^31, say, which a set of that many bits would not fit Lean's kernel).
  - Proof: `stepAbsT_rel` (a tree state that is a list state, `AbsT.Rel`, steps to one that is the list's step, operation by operation; where one stops, the other stops), `stepBlockF_eq : stepBlockF ops a = stepBlock ops a`, `stepBlockH_eq`, `checkCFGF_eq : checkCFGF n cfg invs = checkCFG n cfg invs`. `D.checkCFGs` is defined with `checkCFGF`; the statements of `checkCFGs_sound` and `checkCFGs_prefix_sound` are as they were, and the model (`Abs`, `stepAbs`, `subAbs`, `AbsInv`) and its soundness proof stay on the list. The same graphs are accepted and the same refused: that is the equality. No axiom is added; `formal/check.sh` is complete.
  - Measured, Lean on the bundle's `Drops.lean` alone (kernel profile, 4 cores / 15 GB), before → after:

    | program | slots | operations | before | after |
    |---|---:|---:|---:|---:|
    | 80 `vec_push`es in `main` | 82 | 322 | 3.7 s, 0.70 GB | 1.5 s, 0.56 GB |
    | 320 `vec_push`es in `main` | 322 | 1282 | 42.5 s, 3.85 GB | 7.8 s, 0.90 GB |
    | `compiler/tests/ecdsa_verify_matrix` | 105 | 378 | 16.3 s, 2.02 GB | 4.9 s, 0.87 GB |
    | `compiler/tests/http_static_traversal` | 49 | 178 | 3.7 s, 0.74 GB | 3.3 s, 0.70 GB |
    | `tools/ncore/certify/joins_each_freeing_a_different_vec` | 44 | 154 | 8.5 s, 1.23 GB | 8.5 s, 1.19 GB |

    Most of `ecdsa_verify_matrix`'s time was `hasOtherGrp`'s scans at its 105 `off`s. What is left in `joins_each_freeing_a_different_vec` is the comparison of states on its 170 edges (`subAbs`, unchanged) and Lean's elaboration of the literal; of the 7.8 s of 320 pushes, the elaboration of the literal is 1.4 s and the 1282 steps are the rest, about 2 ms a step.
  - Whole bundles: 1000 `vec_push`es and 1000 `string_push_str`s in one function certify (74 s and 2.4 GB, 87 s and 4.1 GB, with AGORA-1078; `Drops.lean` alone 25 s and 2.0 GB for the `vec_push`es); both passed 13 GB in the drop-path check before, and Lean stopped on their `Drops.lean` (below).
  - The certify programs (68, one at a time, the two trees alternated per program, the minimum of 5 runs, against main c3c4505): CPU time 99.69 s → 98.83 s (−0.9 %), wall −0.5 %, the sum of the peak RSS +0.03 %. Verdicts, base against branch, one bundle a program: the same verdict and the same status of every claim on all 5762 programs of the certify programs, the hole sweep, `examples/` and `compiler/tests`.

### Changed

- **A long `dropCFGs` literal carries the bound Lean's elaborator needs** (AGORA-1082). Past about 2400 elements that differ, Lean recurses about three deep an element of the literal, whatever lists they are in (one block of 3000 operations, or 40 blocks of 100), and stopped at its default bound with "maximum recursion depth has been reached" before any check. `Drops.lean` now has `set_option maxRecDepth <n> in` before `dropCFGs` when the literal has more than 2000 commas, n = 4 × its commas + 512. The bound limits only the elaborator's recursion. Of the 577 bundles with a `Drops.lean` over the certify programs, the hole sweep, `examples/` and `compiler/tests`, three get the line (`joins_each_freeing_a_different_vec`, `http_static_traversal`, `ecdsa_verify_matrix`): a bundle of such a program made before this change does not verify with this `nurl-cert`, and the other way round. Certify it again.

### Known issues

- The comparison of two states on an edge (`D.subAbs`) is as it was: a function of many blocks pays for its slots at each edge (`joins_each_freeing_a_different_vec`: about 3 of its 8.5 s of `Drops.lean`), and Lean's elaboration of a long literal is a second or two of its own.

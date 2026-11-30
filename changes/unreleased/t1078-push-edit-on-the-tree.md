### Performance

- **A function of many pushes certifies: a push and a change through a borrow are decided on the context's tree** (AGORA-1078, AGORA-1075's rest). formal C's checker decided `.push` and `.edit` (`vec_push`, `string_push_str`, an element set or a truncation through a borrow) on a function context and read the answer back into a table over every variable of the function. Three things cost the kernel the function's size at each statement, and each is gone:
  - The context after is built on the tree: the stored element's hand-over (`pushArgT`), the kills, the vector's or the borrow's entry as one `set`; the duplicates a push makes are dropped at the vector's entry only (`settleOutT`, where `settleOutL2` rebuilt the table).
  - The checks walk the tree, where they read each variable of the domain from the root (a read through a tree a kill has just mapped costs the kernel several times a step of a walk), and a walk for `x` passes over a subtree whose root set lacks `x` (`allNaming`, as `noPinT` does since AGORA-1052): `dtorSafeT`, `heldOKB`.
  - A kill that ends nothing leaves the tree as it stands (`killT`): the walk asks first whether any entry is hit. Before, every push, edit, `sink` or `inout` argument and closure call mapped the whole tree, so every subtree became a new term and what the kernel knew of it (its root set, its earlier walks) was lost. A loop body's push seldom ends a borrow.
  - Proof: `pushArgT_sound` (`PushArg` on the tree's reads), `killT_get` (`killT` is `kill`, by `kill_eq_self_of_noHits` where nothing is hit), `killNamesT_get`, `killHvT_get`, `holdOnT_get` (the tree's reads are the rule's context, slot by slot), `allNaming_sound`, `dtorSafeT_sound`, `settleOutT_out`. `pushBT_soundP`, `editBB_sound`, `editBVB_sound`, `thruOKRB_sound`, `thruOKB_sound` and `thruVB_sound` are stated on the tree's reads and no longer need the domain. No theorem of the chain changes, no axiom is added, and the checker decides the same relation: `formal/check.sh` is complete. `settleL2`, `settleOutL2` and their lemmas are removed (nothing reads a context into a table to settle it any more).
  - Measured (`nurl-cert certify`, kernel profile, 4 cores / 15 GB), before (AGORA-1075's tree) → after:

    | `main`'s body | N | before | after |
    |---|---:|---:|---:|
    | `( vec_push [i] v k )` | 80 | 17.9 s, 1.83 GB | 5.0 s, 0.56 GB |
    | `( string_push_str t `x` )` | 80 | 34.4 s, 3.26 GB | 5.6 s, 0.57 GB |
    | `( vec_push [i] v k )` | 160 | not run | 12.6 s, 1.21 GB |
    | `( string_push_str t `x` )` | 160 | not run | 16.5 s, 1.21 GB |
    | `( vec_push [i] v k )` | 320 | not run | 36.5 s, 3.7 GB |
    | `( string_push_str t `x` )` | 320 | not run | 43.1 s, 3.7 GB |

    The statement checker alone (`checkXT` on the same bodies, Lean's start taken off): 160 pushes took it 82 s and 9.8 GB and take 2.3 s and 0.83 GB; 160 edits passed 12 GB after 118 s and take 5.0 s and 1.0 GB. The verdict (`C.certOK2B`) of 1000 pushes or of 1000 edits is decided in under 32 s / 2.9 GB and 45 s / 4.5 GB. At N = 320 the bundle's time and its peak are the drop-path check's (below).
  - The certify programs (68, one at a time, the two trees alternated per program, the minimum of 5 runs, against main with AGORA-1075): CPU time 94.11 s → 93.34 s (−0.8 %), wall 87.42 s → 87.07 s (−0.4 %), the sum of the peak RSS 27517 MB → 27506 MB (−0.04 %). Verdicts, base against branch, one bundle a program: the same verdict and the same status of every claim on all 5742 programs of the certify programs (68), the hole sweep (4468), `examples/` (65) and `compiler/tests` (1141).

### Known issues

- The drop-path check of `Drops.lean` (`D.checkCFGs`, Phase D) costs N² in a function of N slots: of the 36.5 s and 3.7 GB that 320 `vec_push`es take, 27.5 s and the peak are its; 1000 pushes pass 13 GB there. Filed as AGORA-1082.
- The other statement forms that end in a table over the domain (`.insert`, `.free`, `.rbind`, `.takeB`, `.unpair`, the join of an `if`) are as they were; each is rarer in a function body than a push or a call.

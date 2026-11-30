### Performance

- **A function of many calls certifies: the verified checker decides a call on the context's tree** (AGORA-1075). formal C's checker kept the context as a tree for bindings, assignments and exits (AGORA-1051, 1052, 1053), but decided a call on a function context (`callB2`) and read the answer, `callPost`, back into a tree over the whole domain: every variable of the function, at every call, each read through `callPost`'s closures. The translation gives each unnamed temporary a variable of its own, so the domain grows with the body, and a function of N calls cost the kernel about N^2.4. `CallDec` now reads and answers a `CtxT`. `callB2T` asks `callB2` its verdict on the tree's own reads and builds the context after the call on the tree (`callPostT`): an `inp` argument leaves the tree as it is, a `sink` or `inout` one is a map and a set. The duplicates a call makes are dropped at the call's result and its arguments only (`settleT`, where `settleL2` rebuilt the table). A right-hand side whose typing leaves the context as it is keeps the tree too: a borrow, an element or a part lent, a view (`Rhs.keeps`: `borrow`, `at`, `view`, `sat`, `fst`, `snd`, `getl`, `getr`). `rhsTreeFast` read their answer back into a table over the domain as well, so 80 `vec_at`s in one function cost 33 s and 2.7 GB.
  - Proof: `RhsT.keeps_ctx` (every rule of `RhsT` for those forms ends in the context it began in, so whatever decides the form, the context after is the context before), `callPostT_get` (the tree's reads are `callPost`'s, for every slot), `callB2T_OK` (`CallT` from `callB2_sound`, unchanged), `dedupAtT_rel` and `stmtT_settleT` (the settled tree is the tree, or weaker than it: one `sub` step, as `stmtT_settleIn2` was). `checkStmt2Tc_sound` and `checkXTc_sound` take the new cases (`letcall`, `letrec`, `callc`, `callcE`). No theorem statement changes, no axiom is added, and the checker decides the same relation: `formal/check.sh` is complete.
  - Measured (`nurl-cert certify`, kernel profile, 4 cores / 15 GB), before → after:

    | `main`'s body | N | before | after |
    |---|---:|---:|---:|
    | `( chk k k+1 )` | 80 | 95 s, 6.6 GB | 4.0 s, 0.65 GB |
    | `: b ck ( chk k k+1 )` | 80 | 125 s, 9.0 GB | 5.7 s, 0.74 GB |
    | `? ! ( chk k k+1 ) { = f + f 1 } {}` | 80 | 165 s, 12.3 GB | 10.4 s, 0.98 GB |
    | `( chk k k+1 )` | 320 | not run | 15.8 s, 1.8 GB |
    | `( chk k k+1 )` | 1000 | Lean stops (below) | 58 s, 5.4 GB, accepted with `Cert.elab` |
    | `= f + f ( vec_at [i] v 0 )` | 80 | 33 s, 2.7 GB | 5.7 s, 0.6 GB |
    | `( nurl_println ( string_data t ) )` | 80 | 44 s, 3.3 GB | 9.4 s, 1.05 GB |

  - `compiler/tests/ecdsa_p256_wycheproof`, `ecdsa_p256_wycheproof_der` and `ecdsa_p384_wycheproof_der`, whose check passed 13 GB and did not finish, end with a verdict: accepted, their claims `assumed` on two functions the translation does not cover, in 29 s / 2.6 GB, 56 s / 5.1 GB and 59 s / 5.4 GB.
  - The certify programs (68, one at a time, the two trees alternated per program, the minimum of 5 runs): CPU time 92.46 s → 91.86 s (−0.6 %), wall 85.23 s → 84.82 s (−0.5 %), the sum of the peak RSS 27632 MB → 27669 MB (+0.1 %, within the runs' spread: these programs make few calls). Verdicts, base against branch, one bundle a program: the same verdict and the same status of every claim on the certify programs (68), the hole sweep (4468), `examples/` (65) and `compiler/tests` (1141), 5742 programs, but for the three ecdsa tests above. The coverage table in `formal/README.md` is regenerated: `compiler/tests` has 205 accepted programs where it had 202, and 788 of its own functions `proved` (9.2 %) where it had 455 (5.3 %): the 333 functions of those three programs, which were `error`.

### Changed

- **A deep term's `set_option maxRecDepth` is 8 × its nesting + 128, where it was 4 ×** (AGORA-1075). A body of 1000 calls with literal arguments (each a `letcall` under the bindings of its untracked numbers, nesting 3006) needed between 14000 and 15200 of Lean's elaborator, 5 a level, above the 4 × + 128 a bundle gave it, so Lean stopped with "maximum recursion depth has been reached" before any check. The bound limits only the elaborator's recursion. A bundle of a deep term made before this change has the old line and does not verify with this `nurl-cert`, and the other way round: certify it again.

### Known issues

- A push and a change through a borrow (`.push`, `.edit`: `vec_push`, `string_push_str`) still read the context back into a table over the whole domain: 80 `vec_push`es in one function cost the kernel 16 s and 1.9 GB, 80 `string_push_str`s 29 s and 3.3 GB. Filed as AGORA-1078.
- A function's unnamed temporaries each get a variable of their own and stay in scope to its end, so the context still grows with the body: 1000 calls take 5.4 GB.

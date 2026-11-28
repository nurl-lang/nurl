### Performance

- **The kernel checks a long function's certificate about 5× faster, with
  a third of the memory** (AGORA-1051). The verified checker
  (`formal/C/A2Stmt.lean`, `checkStmt2T`) walked the whole context at every
  `assign` and every end of a scope. One walk, `noPinB`, looked up every
  variable of the function's domain from the tree's root. Reduced by the
  Lean kernel (`decide +kernel` in a bundle's Claims.lean), these walks
  made a body's check quadratic in its length.
  - `NoPin` is now decided by a walk of the tree's entries (`noPinT`,
    proved sound as `noPinT_sound`).
  - All three walks first ask whether an entry names the variable at all
    (`rootIn`). Every test of ending, moving or replacing `x` holds of an
    entry that does not name it (`endOKEntry_of_rootIn`,
    `moveOKEntry_of_rootIn`, `hits_of_rootIn`, `noPinEntry_of_rootIn`).
  - The checker accepts exactly what it accepted before. No theorem
    statement changed, and no axiom was added.
  - On a generated function of 300 statements, the verdict takes 11.8 s
    and 1.7 GB instead of 57 s and 5.3 GB. One of 1000 statements now
    certifies (87 s, 8.5 GB) where Lean ran out of 14 GB before.
  - The 62 certify programs give the same manifests, in the same time.

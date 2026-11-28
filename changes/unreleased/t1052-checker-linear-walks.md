### Performance

- **The kernel's check of a long function grows with its length, not with
  the square of it, and a function of 3000 statements certifies**
  (AGORA-1052). Two parts of the verified checker (`formal/C/A2Stmt.lean`)
  each walked the rest of the context or of the body at every statement:
  - **Context walks.** `endOK2TreeGo`, `moveOKTreeGo` and `noPinT` now pass
    over a whole subtree whose root set (`rootsT`) lacks the variable
    (`rootsT_rootIn`). The root set is a plain function of the subtree, so
    the kernel computes it once for each subtree and reuses it while the
    contexts share that subtree.
  - **`src` checks.** `checkStmt2T` asks a source statement's `src` once
    (`checkStmt2Tc` with `chk` false) instead of at every binding and
    sequence. Each of those checks was a walk of the rest of the body. A
    statement that is not source as a whole is checked as before.
  - `checkStmt2T` keeps its name, signature and soundness theorem. No
    theorem statement changed, and no axiom was added.
  - The kernel's check of the body takes 9.5 s at 1000 statements, against
    24 s with only AGORA-1051's change. A generated function of 3000
    statements now certifies, its term the kernel's (`Cert.elab`), and
    verifies: 106 s and 6.9 GB, where Lean ran out of memory before.
    `nurl-cert_test.sh` 2f certifies and verifies it.

### Changed

- **The elaborator's bound for a deep term is 4 × its nesting depth + 128,
  instead of 2 ×** (`cert_rec_depth`, AGORA-1052). A long body needs about
  2.5 to 2.7 times its depth: 15180 at depth 6008. The old bound stopped
  Lean's elaboration of a 3000-statement term with "maximum recursion depth
  has been reached". Program.lean's third line and Elab.lean's
  `set_option … in` carry the new value, and the grammar check asks for
  exactly that value. A term nested between 97 and 192 deep now gets the
  line too; a shallower one still has none.
  - **Migration:** a bundle with a deep term certified before this change
    has the old value, so `verify` refuses it: certify it again. The
    repository holds none.

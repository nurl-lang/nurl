### Performance

- **The kernel's check of a body with early returns (`checkXT`) moves onto
  `CtxT` with deduplicated obligations and linear scaling on the early-return
  generator; a 2000-statement function with an early return every 10
  statements certifies in the kernel profile** (AGORA-1053). Previously, any
  `exit` inside a function caused `pre2T` to fall back to `checkXT` on a
  function `Ctx` at every enclosing binding, repeatedly walking `hasExit`,
  `hasLoop`, `Stmt.src`, the full domain `D`, and growing exit-obligation
  chains.
  - **`checkXTc` on `CtxT`** (`formal/C/A2Exit.lean`): replaces `pre2T` /
    `hasExit` / `hasLoop` with a single-pass tree-backed checker (`CtxT Entry`)
    that checks `Stmt.src` once at entry (`chk := !s.src`), uses `RT`,
    `exitScopeTree` (with `rootsT` subtree skipping and `kill`-elision),
    `joinIte2Tree`, and tail-recursive `seq` when the left side has no
    obligations.
  - **Deduplicated tree obligations (`OblT`)**: `mergeObl` and `oblUnderT` /
    `oblUnderDT` deduplicate equal `(depth, CtxT)` obligations (preserving
    first-occurrence order) as scopes exit, bounding repeated equal
    obligations rather than distinct ones.
  - **Memoized subtree fast paths (`formal/C/A2Weaker.lean`)**: `wfSimpleT`
    and `freshSimpleT` are pure functions of a `CtxT` subtree so the kernel
    caches them across shared subtrees, letting `wfTree` and `freshOKTree`
    skip plain subtrees in `O(1)`. Structurally recursive `weakerEntriesTree`
    and `exitToEntriesTree` (via `allNoneTree`) keep all tree comparisons
    kernel-reducible.
  - `checkXT`, `checkX`, and their soundness theorems keep their exact
    signatures. `formal/check.sh` passes at rc 0 on the standard axioms with
    no theorem weakened and no axiom added.
  - Measured on the early-return generator (an early return every 10
    statements, kernel profile):
    - N = 30: 1.68 s / 434 MB (was 6.65 s / 779 MB)
    - N = 60: 2.67 s / 491 MB (was 37.01 s / 2.22 GB)
    - N = 120: 5.03 s / 624 MB (was 234 s / 9.5 GB)
    - N = 300: 11.85 s / 1.08 GB (was OOM > 13.5 GB)
    - N = 1000: 39.19 s / 3.00 GB
    - N = 2000 (200 early returns): 85.57 s / 5.90 GB certify, 85.29 s /
      5.90 GB verify, `Cert.elab` proved (`nurl-cert_test.sh` 2f).

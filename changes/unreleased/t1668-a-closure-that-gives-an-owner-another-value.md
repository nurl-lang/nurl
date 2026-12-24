### Security

- **A closure that gives an owner another value no longer frees what a
  binding took from it** (AGORA-1668). `: String e ? c m ( mk )`, then a call
  that runs `\ → v { = m ( mk ) }`, then a read of `e`: freed memory. The
  change of AGORA-1504 had brought it.
- **A borrow that a closure ended stays ended** (AGORA-1668). `: ~ String e
  ? c m n`, a call that runs `\ → v { = m ( mk ) }`, then `= m ( mk )` made
  `e` usable again, over freed memory. A use of `e` after that is refused.
  Migration: read `e` before the closure runs, or bind it anew.

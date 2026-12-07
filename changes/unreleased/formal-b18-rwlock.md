### Added

- **formal: phase-B model of `RwLocked` (B18, `formal/B/RwLock.lean`)**. The model is `stdlib/std/rwlock.nu` as a machine of one block, like `B/ArcSteps.lean`. Its steps are the lock, clone, unlock and release of every handle and guard, then the last owner's destroy and free, interleaved across threads in any order. The invariant is inductive (`B.RwStep.inv`, `B.RwRun.init_inv`). Proven:
  - A write guard at rest is the only guard, with no acquisition under way (`B.rw_write_alone`).
  - A read guard at rest sees no writer (`B.rw_read_shared`).
  - Every unlock gives up a lock that is held (`B.rw_unlock_held`).
  - While anything holds the block, the lock is not destroyed and the block is not freed (`B.rw_access_live`, `B.rw_step_live`).
  - The lock is destroyed once and unheld, and only after that is the block freed (`B.rw_destroy_unheld`, `B.rw_once`).

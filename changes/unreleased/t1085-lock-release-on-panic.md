### Fixed

- **A panic under a lock, caught by `recover`, lets the lock go** (AGORA-1085). Before, the lock stayed held: the next `locked_*` call on the same thread aborted with "this thread already holds the Locked", and another thread waited for ever. This covers:
  - `locked_with`, `locked_update`, `locked_apply` and `locked_await`, whose closure may panic;
  - `locked_set`, where the old value's destructor runs under the lock;
  - `locked_get`, where a handle's `_clone` runs under the lock;
  - `mutex_with`'s body.

  The lock an operation holds is now a journaled record of its frame (`LkHold`, `MutexHold`), whose drop releases it on the unwind as well as at the end. One exception keeps the lock held, as before: a `T` that can hold a handle whose copies are one state, with a panic that comes before the operation's crossing check has passed. The code under the lock may have left a share of that state outside, which only the check refuses, and releasing the lock would hand the state to another thread while the share still changes it. The new compile-time constant `( mem_send_checks [T] )` says which types those are. The value is left as the panicking code left it, and is a whole value of its type. There is no poisoning, so no later operation has to answer for the panic. A pool's `make` that panics now gives back the place it reserved (`PoolSlot`); before, the pool's capacity shrank by one for good. docs/MEMORY.md §6.5 says what a panic under a lock leaves.

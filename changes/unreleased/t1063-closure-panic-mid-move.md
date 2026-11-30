### Security

- **A caller's closure that panics part-way through a library move no
  longer leaves the container broken** (AGORA-1063). Four raw library
  routines called the caller's closure while the container was in a state
  its own drop could not take, and a `recover` above caught the panic with
  that state still there, all in safe code:
  `sort_by`'s insertion sort shifted elements over `x`'s slot while it
  compared (one element in two slots, one in none: a use after free at the
  Vec's drop), and its tail merge left stale copies in the Vec while the
  right run sat in a block; `btree_remove` copied the predecessor (or
  successor) into the inner node and then removed it from its leaf by a
  descent that compared, the key in two nodes while `cmp` ran (a use after
  free at the tree's drop); `HashMap` / `Set` rehashing installed empty
  buffers and set the count to 0 before calling `hash_fn` on each old entry
  (every entry not yet moved leaked, the map left with `len == 0`); and
  `map_clone_with` marked a slot occupied before cloning into it (the
  clone's drop ran a `% Drop` destructor on a value never made).
  Now, whenever a caller's closure runs, the container holds each of its
  elements exactly once and its counts are right: the insertion sort sinks
  `x` by swaps; the tail merge keeps a hole record (`SortMergeHole`) in the
  journal whose drop moves the unmerged right run back into the hole;
  `btree_remove` takes the predecessor or successor out of its subtree by a
  descent that compares nothing (`__bt_pop_max` / `__bt_pop_min`); a
  rehash builds the new table aside and installs it last; `map_clone_with`
  (and `HashMap_clone`, and `Set_clone`, whose copy may run a library
  handle's own `_clone`) store a slot's copies, then mark and count it.
  No extra pass or allocation, nothing freed by hand, no new `unsafe`;
  `sort_by`, map/set insert and `btree_remove` are as fast as before or
  faster. The formal model gains phase B11 (`formal/B/Unwind.lean`): a
  model per routine in which the closure may panic at each call, with the
  theorem that the container holds each element once there; B4's rehash
  exclusion is gone. Hole probes `sort_by_comparator_panic_at_every_call_*`,
  `sort_by_comparator_panics_mid_insertion_shift_runs_clean`,
  `sort_by_drop_element_comparator_panics_*`,
  `btree_remove_comparator_panic_at_every_call_runs_clean`,
  `map_set_hash_panic_at_every_call_during_rehash_runs_clean`,
  `set_add_hash_panic_at_every_call_during_rehash_runs_clean`,
  `map_clone_with_clone_panic_at_every_call_runs_clean`; compiler test
  `closure_panic_mid_library_move`. The audit of the other closure-taking
  routines over raw storage found deep copies that leak what they copied
  when a copy hook panics (AGORA-1083), and a generic struct named with a
  leading `__` whose `_drop` hook is silently never run (AGORA-1084).

### Fixed

- **A struct literal with a raw-pointer field built from a lent `*( Vec T )`
  links** (AGORA-1063). The copy of the field asked for clone glue
  `__nurl_clone_Vec__T*` — no LLVM name — and clang rejected the module; a
  pointer owns nothing it points at, so it now copies as itself, as
  `__clone_request` and `__type_needs_drop` already said (agora #355).
  `sort_by` over a `Vec` of `Vec`s on its tail-merge path is the program
  that met it. Compiler test `sort_by_tail_merge_of_vecs`.

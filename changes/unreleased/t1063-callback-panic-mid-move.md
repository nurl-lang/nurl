### Fixed

- **A caller's closure that panics under `recover` in the middle of a library move leaves the container whole** (AGORA-1063). Five raw library routines ran the caller's comparator, hash or clone while the container was in a state its own drop could not take, so a panic caught by `recover` led to a use-after-free, a double free or a leak in safe code. Each one now keeps its container holding every element exactly once, with its counts right, whenever the closure runs:
  - `sort_by`'s insertion sort moves the element it inserts down one slot per comparison it loses, so the element is always in the Vec. Before, the element was held in the frame alone while a neighbour sat in two slots.
  - `sort_by`'s merge of a sorted Vec with appended elements keeps its state in a journaled record, `SortMergeHole`. If the comparator panics, the record's drop copies the right part's unmerged elements back into the slots the merge has not written yet.
  - `btree_remove` takes an inner entry's predecessor (successor) out of its subtree first, through new helpers `__bt_pop_max` / `__bt_pop_min` that call no comparator, and only then puts it in the entry's slot. Before, the key was copied up first and then removed from its leaf by a search on the comparator, so it sat in two nodes while that search ran.
  - `__map_grow` and `__set_grow` build the new buffers in their own frame and install them only once every entry is in. Before, a `hash_fn` panic left the map with its count at 0 and every entry not yet moved leaked.
  - `map_clone_with` writes the slot's key, value, state byte and count only after both clones are made. Before, the state byte went in first, so a panic left a slot marked occupied over bytes never written, and the copy's drop ran a destructor on them.
  - `HashMap_clone` and `Set_clone` copy each element through `mem_dup`, which runs a library handle's own `_clone`, and that hook may panic. They now store an element before marking its slot occupied and counting it, as `map_clone_with` does. Before, a panic left the copy marked over an element never written, and the copy's drop ran the handle's destructor on zeros.
  - `arc_free_with`, found by an audit of every stdlib routine that runs a caller's closure over raw storage, now releases the Arc's storage before the hook runs. Before, a hook that panicked leaked the storage. The other clone routines that copy through `mem_dup` (`vec_clone`, `BTree_clone`, `Deque_clone` and their kin) are AGORA-1083's.
- **nurlc: a generic struct's `* A` field set in a literal, with `A` a Vec, is no longer "copied" through a clone function that does not exist** (AGORA-1063). `__clone_supported` took `%Vec__i64*` for a Vec, so the literal called `@__nurl_clone_Vec__i64*` and clang refused the module. A pointer copies as itself.

### Performance

- `sort_by`'s insertion-sort cutoff is now ranges of up to 17 elements, down from 21, because each insertion step makes one store more than before. Sorts of 18 elements are about 20% faster than before. `btree_remove` tests the kid itself at every descent and calls `__bt_fixup` only when the kid needs a refill: removing from a 500k-entry tree executes 2.9% fewer instructions with integer keys and 4.5% fewer with String keys.

### Added

- **formal B11** (`formal/B/Callback.lean`, `formal/B/BTree.lean`): models of `__sort_insertion`, `__sort_merge_tail`, `__map_grow`, `map_clone_with` and `btree_remove` run against a closure that may panic at any call. The theorems `B.CB.insSort_perm`, `B.CB.merge_perm`, `B.CB.grow_safe`, `B.CB.clone_ok` and `B.BT.btreeRemove_safe` prove that the container holds each of its elements exactly once at every such call. B4's note that a `hash_fn` panic was outside its theorem is replaced by `B.CB.grow_safe`.

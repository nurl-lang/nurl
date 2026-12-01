### Security

- **A library deep copy whose element's own `_clone` panics no longer leaks
  the copies already made** (AGORA-1083). `vec_clone`, `vec_extend`,
  `vec_extend_range`, `slice_to_vec`, `Deque_clone`, `BTree_clone` and
  `Box_clone` wrote each copy into storage they counted only after the
  loop (a Vec's `len`, a node's `nkeys`, a Deque or a BTree root built and
  installed last, a Box's block allocated before its copy). A copy that runs
  a package handle's own `_clone`, and panics under a `recover`, left every
  copy made before it to nobody. Now each copy is counted as it is stored
  wherever a copy may run code of the program's own (`mem_drop_runs_code`,
  a sound test for it: other element types keep the plain loop); a BTree's
  copy puts each node into its slot before filling it and counts an entry
  once both its copies are stored; a Box's copy is made before its block.
  `ordmap_remove` takes the key and the value out of the map before the key
  is dropped: a key destructor that panicked left one key fewer than
  values, every later key reading its neighbour's value. Hole probe
  `deep_copy_whose_handle_clone_panics_at_every_call_runs_clean`; compiler
  test `ordmap_remove_key_destructor_panics`. `BTree_clone` and `vec_clone`
  are as fast as before. (`arc_free_with`, whose hook panicking still leaks the Arc's block,
  is AGORA-1087.)

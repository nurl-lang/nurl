### Added

- **formal: phase-B model of the symbol table (B16, `formal/B/SymTab.lean`)**. The model is `stdlib/core/symtab.nu` on the provenance heap: the hash chains threaded through the parallel `names` / `types` / `prev` arrays and the buckets, related slot by slot to the list of entries, with the hash any function. Proven:
  - `nurl_sym_new` represents the empty list (`B.ST.new_ok`).
  - `__sym_find`'s walk stops and answers exactly the index of the entry with the key, or -1; `nurl_sym_get` answers the bound value or none (`B.ST.find_ok`, `B.ST.find_absent`, `B.ST.get_found`, `B.ST.get_absent`).
  - `nurl_sym_def` on a bound key replaces the value in place, handing the old one out once (`B.ST.def_replace`); on a new key it appends through any `__sym_grow` and `__sym_rehash` (`B.ST.grow_ok`, `B.ST.rehash_ok`, `B.ST.def_insert`).
  - `nurl_sym_free` hands every entry out once and frees each block once (`B.ST.free_ok`).

  `__sym_hash_n`'s reads of the key bytes are not in the model.

### Changed

- **The kernel's check of a certificate's term looks a function's variables
  up by id** (AGORA-1356). `C.Elab` keeps each function's variables in a
  binary trie keyed by id (`VTab`, `VTrie`), beside the list a walk reads,
  so a lookup (`lastVar`) takes as many kernel steps as the id has bits,
  where a scan of the variables took one step per variable. A function
  that binds 400 variables is checked in 7.2 s and 1.35 GB, down from
  16.0 s and 2.83 GB; `examples/find.nu`'s check drops from 17.4 s to
  16.8 s and from 2.93 GB to 2.81 GB. The term it builds is the same.

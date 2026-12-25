### Fixed

- **A literal that ends a block is what the literal alone is, handed back and as
  an argument** (AGORA-1861). `@ f K p → B { ^ { @ B { p 1 } } }`, `K` with a
  `% Drop` and no copy, dropped an argument its caller keeps under a name twice in
  v0.105.0, and `( use { @ B { p 1 } } )` leaked a temporary one. Both are now
  `^ @ B { p 1 }` and `( use @ B { p 1 } )`, in every block, and are refused where
  those are.

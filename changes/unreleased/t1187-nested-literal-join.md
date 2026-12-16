### Added

- **nurl-cert translates raw text chosen among literals by nested `?`s** (AGORA-1187), for example `? == k 0 `host` ? == k 1 `srflx` `relay``.
  - A join of literals is a view of static text. An arm may now give it another join of literals, nested up to four deep, which copies the view (`litJoinD`).
  - A function that hands such text back lends nothing. Before, it was "a result copying a view an argument holds".
  - C.Elab builds the same term.
  - `examples/nat.nu`'s `kind_name` and `type_name` are now translated.

### Fixed

- **A join of literals is checked in one pass a depth** (AGORA-1187). nurl-cert worked out each depth's joins as a set from the one below, a pass of the body for each candidate. Before, it recursed into each arm's join, so it checked a join again for every path that reached it. Five joins each given 64 times the one below took some 4.5e9 line visits; they now take one pass a depth. C.Elab's `litJoinD` works the same way (`litJoinLevel`, `litJoinCands`).

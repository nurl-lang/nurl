### Added

- **nurl-cert translates raw text chosen among literals by nested `?`s** (AGORA-1187), for example `? == k 0 `host` ? == k 1 `srflx` `relay``.
  - A join of literals is a view of static text. An arm may now give it another join of literals, nested up to four deep, which copies the view (`litJoinD`).
  - A function that hands such text back lends nothing. Before, it was "a result copying a view an argument holds".
  - C.Elab builds the same term.
  - `examples/nat.nu`'s `kind_name` and `type_name` are now translated.

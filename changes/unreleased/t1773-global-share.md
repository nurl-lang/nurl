### Fixed

- **A global set at start keeps its share when it is handed back or given to a
  `sink`** (AGORA-1773). `^ g`, `( eat g )` and the same through a second name,
  a block, a join or a call that lends it gave the global's only share of an
  `Arc`, `Locked`, `Channel`, `Mutex` away, and the next use read freed memory.
  Each hands over a share of its own now, as a struct field did. No program has
  to change.

### Fixed

- **The ownership engine sees a shared payload below where it cuts a place** (AGORA-1122). The engine follows a loan's place five steps deep, and a summary's lend three. A loan cut short above an `Arc` or an `Rc` said nothing about the payload below it, so mode B (`--engine-answers --walk-raw-only`) and `--engine-only` accepted three kinds of program the walk refuses:
  - writing through a view of an `Arc` payload five or more structs down;
  - writing through such a view that a callee hands back from below its three steps (a data race once the `Arc` is shared);
  - reading a view of an `Rc` payload six structs down after a push through another handle moved the buffer (a use after free);
  - the same two through a handle that a callee lends from four structs down its parameter: the caller typed the rest of the path from the struct where the summary's cut stops, and found no payload there.

  A cut loan now keeps the shared payloads below the cut (handle type and path below its `*`) and the type at its real place, from which a path below the cut place is typed. A summary keeps both for its lends. A change through such a loan is checked as a change inside those payloads, and a change inside one ends the loan. tools/ncore does the same. The default build, where the walk decides, is unchanged.

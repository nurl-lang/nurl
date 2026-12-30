### Fixed

- **What a `% Frozen` handle lends may not be changed where its type is `% Sync`,
  too** (AGORA-2116). nurlc took such a type for one that orders its changes, as
  a `Locked` does, and checked code changed what other threads read.
- Which handles hand what they hold to one thread at a time is asked of the
  library's own types: a program's `Locked` or `Pool` is judged by what it is.
- An error in the body of a function whose header names a type through an
  import's alias (`V::Vec`) is told as itself. nurlc told the author to rewrite
  the header instead, taking `::` for another language's `name: type`.

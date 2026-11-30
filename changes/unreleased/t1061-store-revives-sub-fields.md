### Fixed

- **A store into a struct field gives the fields under it back** (AGORA-1061). A field a `sink` took had a value again only after a store into exactly that path; a store into the field above it, which replaces the whole struct the taken field lives in, left it counted as taken:

  ```
  @ cycle inout Holder h → v {
      ( take . . h in buf )
      = . h in @ Inner { ( vec_new [u] ) }    // refused: "its caller gets it back with that field empty"
  }
  ```

  The store now gives every field under the stored path a value again, as an assignment to a binding gives all of its fields one. Accepted too: `= . h in ( rebuild . . h in buf )` with `rebuild` taking the buffer. Still refused: a store into a sibling path, and a call in the right-hand side that reads the taken field (it runs before the store). No source changes.

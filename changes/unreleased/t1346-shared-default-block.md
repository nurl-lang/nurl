### Fixed

- **Certify proves a function ending in a data enum's match whose default
  holds a match and runs for several variants** (AGORA-1346). Such a
  default runs once, after the chain of tag tests: formal/C's elaborator
  (`goDmatch`) now puts the chain in a block and the default after it, in
  a block around both. Each arm that ends leaves both blocks, and where a
  variant's arms may all fail the chain leaves the inner block only, to
  the default. Before, the chain set a flag that the default read after
  it, and the checker saw a path past the match where no arm ran: with
  every arm returning, that path had no result and the function was
  refused.
- `break` and `continue` in the elaborator's terms exit by the depth of
  the innermost loop's body (`M.loopExit`), as `ret` exits by the
  function's, so the blocks of such a match between them and their loop
  are counted.

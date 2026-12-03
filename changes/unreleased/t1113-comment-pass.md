### Performance

- **nurlc's comment-line pass finds lines with `memchr`** (AGORA-1113).
  The pass that empties whole-line comments in each source snapshot
  walked every byte of every file a compile reads; it now finds each
  line's end, the next backtick and the next `//` with `memchr` and
  moves each kept line whole, with the same result.

### Fixed

- **The v0.97.0 notes measured the comment-line pass again** (AGORA-1113):
  with both compilers built in one tree, the corpus' compile CPU time is
  unchanged (it was reported 1.4 % lower) and its RSS 1.6 % lower (0.8 %).
  This entry replaces those two numbers.

### Fixed

- **nurl-cert's translator no longer overflows the stack on a long or
  deeply nested function** (AGORA-1049). A statement's term holds the rest
  of its list and a block's term holds its body, so the translator
  (`packages/nurl-cert/src/tolean.nu`, `__stmts`) recursed once per
  statement and once per level of nesting. A large function overflowed
  the native stack, and `nurl-cert certify` ended in a segmentation fault
  with no bundle. Five in-tree packages hit it: audio, f5tts, nurlbox,
  nwasm and swarm-mcp. nwasm's `__exec_func` has 6155 statements and
  blocks nested 407 deep. The walk is now one loop over frames on the
  heap, and it takes its steps in the recursion's order. Every number it
  draws and every term it builds are the ones the recursion built: on all
  5565 programs of the certify, holes, examples, tests and packages corpora,
  all 26453 function terms and every reason for refusing a function are
  byte-identical. The translation now runs in a 256 KB stack.
  `translate_test.sh` 1d translates a body of 3000 statements, with blocks
  nested 661 deep, in a 1 MB stack, the size of the main thread's stack on
  Windows.

### Performance

- **nurl-cert builds the translation's module once, instead of making it
  again from another module's fields** (AGORA-1049). Each remake copied
  the whole core IR. That came to two extra copies of the IR held while
  translating, plus the time to make and drop them. On the largest
  packages' core IR, translation runs 27–31 % fewer instructions and
  35–40 % less wall time, and its peak memory falls by about 60 %:
  anomaly from 321 MB to 127 MB, swarm-mcp from 220 MB to 87 MB.

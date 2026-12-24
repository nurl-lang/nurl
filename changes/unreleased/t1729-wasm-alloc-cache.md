### Performance

- **The runtime's allocation cache on wasm** (AGORA-1729). A free reads the
  block's size from the word in front of it, as it does with glibc, instead
  of asking the library through the general path (a probe at start checks
  that the word says what the library says). And the cache's classes follow
  the blocks zig's libc really hands out: a miss asks for the whole block, so
  any block of a class fits any request of it. No more memory is used.
  `json_parse`'s wasm module runs 0.92 of the instructions, and
  `payload_state_machine`'s 0.96; native programs are unchanged.

### Added

- **formal: phase-B model of the terminal's foreign hand-offs (B20, `formal/B/Term.lean`)**. The terminal's raw code hands C a data pointer and a byte count four times. The model takes any bytes C stores and assumes only the sizes the C interface promises. It proves that each hand-off stays inside its buffer:
  - `term_raw_enable`'s `tcgetattr`, `cfmakeraw` and `tcsetattr` store and read only inside their `sizeof(struct termios)`-byte buffers, and the saved state holds that many written bytes.
  - `term_raw_disable`'s restore reads only written cells of `saved`, whatever length a callee left it (agora #159's length test). On the state `term_raw_enable` made, it restores.
  - `__term_winsz`'s `ioctl` fits its 8-byte word, and its answer is `-1` or a positive `u16`.
  - `__term_getb`'s `read` fits its one byte.

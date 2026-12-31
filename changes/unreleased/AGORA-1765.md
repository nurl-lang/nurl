### Performance

- **A large program built in parts is divided by its calls** (AGORA-1765). A function that
  is reached only through another one is in that one's part, and is not copied there any
  more. With four parts, all of them together have 27 % less code to compile than in
  0.109.0 for `nurlbox`, 12 % for `nurldb` and 7 % for `nurlc.nu`, and the largest one,
  which a build waits for, 26 to 31 % less. A build of `nurl-cert` takes 26.5 seconds on
  four cores, not 29.8, and one of `nurlbox` after an edit of its own file 2.8, not 6.6.
  A copy that a part names more than once is there to be inlined and leaves no code.
  Programs run as fast as in 0.109.0: between 4 % fewer instructions (a measurement of
  `packages/otel` with attributes) and 1 % more (`lua`).

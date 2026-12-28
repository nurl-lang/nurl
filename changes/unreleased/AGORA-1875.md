### Changed

- **nurlc compiles large programs with fewer instructions than v0.106.0**
  (AGORA-1875): 0.8 to 1 % fewer on `http_basic`, `hub` and `swarm-mcp`, 0.6 % on
  `nurldb`, and 1 to 2 % less memory.
  A number, a raw string or a closure that is given its value once is read without
  a temporary of its own, and the lines that the output stage blanked are no
  longer written: the IR of nurlc itself is 4 % smaller.
  An effect on a place asks for the place's type once for each loan it is held against, not
  three times, and not at all for a loan on another variable: `packages/lua` compiles with
  6 % fewer instructions.

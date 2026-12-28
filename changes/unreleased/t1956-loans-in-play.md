### Performance

- **Programs whose functions borrow much compile faster** (AGORA-1956). The
  ownership check asked every change to a value about every loan its function had
  ever made on it, and nearly all of those were held by nothing any more. It asks
  about the ones in use now. `packages/lua` compiles with PCT_LUA fewer instructions
  and nurl-cert with PCT_CERT fewer, in 30 MB less memory. A function that gives
  one variable a value in many branches, or an interpreter's loop with many arms
  that leave it, takes time in proportion to its size, where it took the square.

### Performance

- **Searches in long strings on wasm** (AGORA-1747). zig's libc, which every
  wasm module links, measures the whole string before `strstr` or `strchr`
  look at it, so a loop of searches with early hits was quadratic there. The
  runtime brings its own of both, as it does with `strlen`, and they stop at
  the first hit. The compiler built as a wasm module compiles
  `net_sim_clients.nu` in 7.0 s where it took 99, and itself in 12 s and
  430 MB, to the same bytes as the native one.

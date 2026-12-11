### Performance

- **Library `inline` functions compile only when something reaches them**
  (AGORA-1230 follow-up). Lazy compilation treated every `inline`
  function in an imported library file as a root. Each one compiled, along
  with all it referenced, even in a program that used none of them. An
  `inline` function is now like any other library function: lazy_reach
  reaches it by name and compiles it in place, and a late compile keeps
  its `alwaysinline` prefix. `simd` functions stay roots. An empty `main`
  that imports `std/udp` compiles in 8.5 % fewer instructions
  (2.01 G → 1.84 G, peak RSS 28.5 → 27.2 MB), one that imports
  `ext/json` in 9.8 % fewer, and nproxy in 0.27 % fewer. The output is
  the same program: everything a program uses is compiled as before.

### Performance

- A program of 400 KB of IR and more builds in parts, one to a core, each of
  which is compiled once, to machine code, and joined by a plain link: on four
  cores `examples/find.nu` takes half of the time that it took in one piece,
  `bench/pq.nu` two thirds of a link with ThinLTO, and the files are as large as in
  one piece within a tenth and as fast. `nurlc` cuts the module where few calls
  cross (AGORA-2085).

### Changed

- `NURL_SPLIT=N` and `NURL_SPLIT_MIN` say how a program is cut and no longer choose
  the thin link; `NURL_LTO=thin` does.

### Fixed

- A program split for ThinLTO holds a copy of each `inline` function in each part
  that calls it, whatever its size. One that hands over 32-byte registers and stayed
  in another part would have been called as compiled for a CPU without them.

### Changed

- On Linux with clang, `nurl.sh` compiles a program once, to machine code, and
  links it with the runtime's machine code: no link-time optimisation, nothing
  optimised twice (docs/BUILDING.md, "One pass"). A program of a megabyte of
  IR and more is split and thin-linked as before, and so is any other where
  `NURL_SPLIT=N` or `NURL_SPLIT_MIN` asks for it. `NURL_SPLIT=0` builds a
  program of any size in one pass. `NURL_LTO=thin` goes the old
  way for a program that is not split (AGORA-2032).

### Added

- `nurlc --whole-program`: everything in the module is `internal` but `main` and
  what is exported (AGORA-2032).

### Performance

- A program that does not ask what the CPU has no longer finds out before `main`,
  and one that prints and captures nothing does not carry the capture buffer:
  1 to 2 KB less in every program (AGORA-2032).

### Fixed

- A program that defines a function under the name of one of C's (`sqrt`) got C's
  answer where the argument is a constant (AGORA-2032).

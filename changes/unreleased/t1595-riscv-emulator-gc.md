### Changed

- **`packages/RISC-V-emulator` 0.2.0 runs RV64GC** (AGORA-1595): the M, A,
  F, D, C, Zicsr and Zifencei extensions, floating point exact in every
  rounding mode, and the Linux system calls of programs linked against glibc
  or musl. `--dir` lets a program read files, `--deterministic` makes every
  run the same.

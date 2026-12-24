# Changelog

## [0.2.0] — 2026-12-24

Requires NURL 0.106.0.

### Added

- RV64GC: the M, A, F, D, C, Zicsr and Zifencei extensions, as rows of the
  instruction table. Floating point is exact in every rounding mode, with
  exact flags; the host's unit computes a result only where it cannot
  differ.
- The Linux system calls that a program linked against glibc or musl makes:
  memory mapping, files for reading below `--dir`, clocks, random bytes,
  and the calls that need no more than an answer.
- `--dir` and `--deterministic`, and `proc_allow_dir` and `proc_deterministic`
  in the library. Without the latter a process has the host's clocks and random
  bytes.
- Tests: 25 C programs (`tests/bench/`), riscv-tests' user-level suites,
  random programs over every instruction, and system calls with odd
  arguments, whose answers are those of a real kernel.

### Changed

- The interpreter's loop holds the usual cases only and leaves with a reason
  for the others. Those programs take it 0.70 times what they take
  Spike and 1.8 times what they take libriscv's interpreter (geometric
  means).

## [0.1.0] — 2026-12-23

### Added

- The instruction table (`isa/rv64gc.isa`) with RV64I, and the generator
  that turns it into the decoder, the operation facts and the interpreter's
  loop.
- The interpreter: predecoded records found by index, a software TLB, exact
  traps and instruction limits, stores that take effect on instruction
  fetch at once.
- User mode: a page-mapped address space of 2^38 bytes, the ELF loader, and
  the Linux system calls a program needs to print and exit.
- The command `riscv-emulator PROGRAM [ARG…]`.
- Tests: the machine as a library, hostile ELF files, and random programs
  compared with QEMU's user mode.

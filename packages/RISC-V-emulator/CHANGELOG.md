# Changelog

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

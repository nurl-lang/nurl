# Changelog

## [0.15.1] — 2026-12-28

Requires NURL 0.106.0 and a64 0.1.1.

### Fixed

- `adds` and `cmn` of 32 bits with an extended register are executed. A program
  that had one stopped with "unknown instruction".
- System calls read an `int` argument from the low half of its register, as Linux
  does. A program that passes `AT_FDCWD` with `mov w0, #-100`, which zig's
  compiler writes, got `EBADF` from `access`, `unlink`, `symlink` and others.
- `futex` compares the low 32 bits of the value a thread waits with.

## [0.15.0] — 2026-12-28

The first version in this repository. Requires NURL 0.106.0.

### Added

- `arm64-emulator PROGRAM`: static and dynamically linked AArch64 Linux
  programs in an interpreter of the Armv8.0 instructions, floating point and
  vectors included, with threads, child processes, signals, pipes, `execve` with
  scripts, file locks and TCP connections.
- `--root`, `--tmp` and `--home`: the directories the guest sees, the first for
  reading only. Neither `..` nor a link leads out of them.
- `--net` and `--env`: without them there is no network, and of the host's
  environment only the few variables the README names.
- `--system`: flat binaries on bare metal, with a serial port and a finisher.
- `--fuel`, `--mem`, `--trace`, `--strace` and `--stats`.
- The same as a library.
- Tests: `tests/fuzz.py` compares random instructions of every row of the table
  with QEMU, `tests/programs.sh` C and C++ programs; hostile ELF files, and a check
  that the package has no `unsafe` and calls no foreign function but the ones
  listed.

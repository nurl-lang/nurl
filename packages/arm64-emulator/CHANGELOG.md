# Changelog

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

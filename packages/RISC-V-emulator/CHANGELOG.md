# Changelog

## [0.4.2] — 2026-12-30

### Fixed

- `views_new` takes at most 64 views. The size of very many wrapped, and
  `view_map` then took a view for there that was not. No machine asks for more
  than a handful.
- A machine drops its generated code before the memory the code works on: the
  registration for faults went after the reservation, whose place another
  machine may have by then.
- Reading less than nothing from the host's standard input reads nothing.

### Changed

- Every `unsafe` and `raw` function says why it is sound (`// SAFETY:`), and
  `raw.nu` says what an access that runs past the end of a guarded window does:
  it faults. `cells_fill` and what leads into and out of generated code are
  checked code; one function runs it (`__go`).

## [0.4.1] — 2026-12-25

### Fixed

- The program generator's `access` is `load_or_store`: the C library has an
  `access` that every program holds, and the next compiler refuses a second one
  with another signature (AGORA-1552). No behaviour changed.

## [0.4.0] — 2026-12-24

Requires NURL 0.106.0.

### Added

- A whole machine: `riscv-emulator -M virt -kernel FILE`, with QEMU's options.
  Machine, supervisor and user mode, traps, interrupts, Sv39, Sstc and
  Svadu; CLINT, PLIC, serial port, power register, virtio entropy and
  network, a device tree, and SBI 2.0 answered in the place of firmware.
  docs/MACHINE.md describes it.
- `system_new`, `system_attach`, `system_run`, `virt_new` and `virt_boot` in
  the library, and `Device`, which a new device implements.
- Generated code under address translation: a memory access is one host
  instruction there, too.
- Tests: riscv-tests' physical and virtual environments, the official
  architecture tests, random privileged programs in lockstep and against
  QEMU's machine, and hostile drivers for the devices. What the translator
  knows of an address is checked along random programs' branches, loops and
  calls, too.

### Changed

- Generated code takes fewer host instructions, 1.84 for one of the guest's
  in the mean of the benchmark programs after 1.97. Calls in loops leave the
  registers they hand on where they are, a carry is the host's carry, loops
  without a use for rcx have an eleventh register, and what a loop keeps at
  home is used there. A region leaves out what has never run, its entry is no
  way into the loop it lies in, and a block that nobody has reached yet has
  its registers where the loop around it has them. The programs take 1.41
  times as long as native ones after 1.47, in one race, `fib` 1.93 times after
  2.76.

## [0.3.0] — 2026-12-24

Requires NURL 0.106.0.

### Added

- On x86-64, programs run as generated code: regions of blocks and loops,
  host registers for the guest's, host calls and returns for the guest's,
  one host instruction for a memory access. Traps, instruction limits and
  code that modifies itself are as exact as in the interpreter. The 25
  benchmark programs take 1.61 times as long as native ones, translation
  included, 1.49 with ten times the work; QEMU takes 2.86 and 2.66 times.
  docs/JIT.md describes it.
- `--interpret`, `--eager` and `--stats`, and `machine_jit` in the library.
- Tests: lockstep of generated code and interpreter, random programs with
  functions, loops, faults and self-modification, and entered at any
  instruction with anything in the registers. `tests/gate/` counts host
  instructions per guest instruction, by class, by program and as code, blocks,
  memory, mappings and runs grow, and times programs beside other emulators.

### Changed

- While a machine runs generated code the host's page permissions are the
  guest's.

### Fixed

- A name that goes up from where a link leads (`link/../../file`) is followed
  to where it goes; it was refused when it left the directory as text.
- `mremap` counted a mapping that moves twice against the page limit, and
  refused what would have fit.
- One `read`, `pread64`, `readv` or `writev` moves at most what Linux moves
  in one call, 2,147,479,552 bytes.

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

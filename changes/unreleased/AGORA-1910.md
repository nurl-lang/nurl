### Fixed

- **An installed NURL builds programs as fast as a checkout does
  (AGORA-1910).** On Linux a release builds with the zig it brings, and
  nothing of the runtime was inlined into those programs, not even an atomic
  add: the runtime's functions named their CPU, the program's named none, and
  LLVM inlines only into a function whose CPU has all the callee's has.
  `nurl.sh` now gives the program's functions the runtime's CPU and links with
  ThinLTO, as it does with clang. Counting an event with `packages/otel` takes
  51 instructions where it took 77, a recorded span 3568 where it took 4193,
  decoding H.264 11 705 a macroblock where it took 12 450.
- **A program the bundled zig builds runs on other machines.** Without LTO
  (`-g`, `--coverage` and `--emit-asm` on Linux, every build on Windows) it was
  compiled for the CPU of the machine it was built on, and one built on an
  AVX-512 machine died on a machine without it. It is now for the
  architecture's baseline, as with clang. What gains from a wider CPU is a
  `simd` function, which picks its clone at run time.

### Changed

- **Smaller programs from an installed NURL on Linux:** the runtime's debug
  information is no longer linked in. `@ main → i { ^ 0 }` is 9 kB where it
  was 57 kB, and small programs build a fifth faster. The archive holds the
  runtime for its zig once instead of twice.

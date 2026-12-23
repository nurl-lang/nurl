### Added

- **`packages/RISC-V-emulator`: a RISC-V emulator in pure NURL**, published
  as `riscv-emulator` (AGORA-1594). It runs static RV64I Linux programs and
  is a library of machines with exact traps and instruction limits. Its
  decoder, disassembler and interpreter are generated from one instruction
  table.
- Runtime: `nurl_vmem_discard(base, off, len)` gives the memory behind part
  of a reservation back to the host; the range stays reserved and reads as
  zeros.

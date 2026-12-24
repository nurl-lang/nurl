### Changed

- **`packages/RISC-V-emulator` 0.3.0 translates to x86-64** (AGORA-1596).
  Programs run as generated code with exact traps, exact instruction limits
  and code that may modify itself; elsewhere, and with `--interpret`, the
  interpreter runs them with the same results.

### Added

- **`packages/RISC-V-emulator` 0.4.0 is a whole machine** (AGORA-1597):
  `riscv-emulator -M virt -kernel FILE` takes QEMU's options and boots what
  is built for its board, NURL's RV64 unikernel images among it. Machine,
  supervisor and user mode, Sv39, interrupts, a serial port, virtio entropy
  and network, a device tree and SBI 2.0, interpreted or as generated code.

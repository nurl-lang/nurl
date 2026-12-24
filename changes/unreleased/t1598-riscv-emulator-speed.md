### Changed

- **`packages/RISC-V-emulator` runs programs in fewer host instructions**
  (AGORA-1598): 1.84 for one of the guest's in the mean of its 25 benchmark
  programs after 1.97. They take 1.41 times as long as native ones,
  translation included, where QEMU's translator takes 2.64.

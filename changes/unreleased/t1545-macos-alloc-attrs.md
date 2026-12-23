### Fixed

- **The allocator attribute test holds on macOS** (AGORA-1545). Its wipes were
  C functions, which clang ties to a CPU on Apple targets and LLVM then does
  not inline into NURL code, so `macos-tests` failed on every push to main.

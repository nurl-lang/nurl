### Fixed

- **`nurl-cert` stops at a type too large to write out** (AGORA-1563). It
  spelled a type of 8^10 parts until the machine ran out of memory, which
  killed the nightly coverage run. Such a function is `unsupported` now.

### Added

- **nurl-cert 0.33.43 checks code over an `Arc` or a `Locked` whose value has a
  `% Drop`** (AGORA-2235). `nurlc --emit-core` says of such a handle that ending
  it runs destructors of the program's own and no other code of it (`p` on its
  `ty` line).

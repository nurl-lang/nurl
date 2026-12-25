### Changed

- **The certificate of a large program takes half the memory and less time** (AGORA-1632). `nurl-cert certify` of
  packages/dnsd's answering engine takes 158 s and 4.6 GB, where it took 203 s and 10.3 GB; its server's certificate
  takes 228 s and 4.9 GB, and did not fit in a machine of 16 GB.
  A large program's verdict and `Cert.elab` are several theorems, each about a range of its functions, and the
  kernel takes fewer steps for every program. No claim changes.

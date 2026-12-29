### Changed

- **nurl-cert 0.29.0: a certificate is checked in about 60 % of the time, and two
  thirds of the memory** (AGORA-1407). `nurl --certify examples/find.nu` waits 10.2 s
  for Lean where it waited 17.5, in 1.26 GB for 1.97; the DNS server of
  packages/dnsd, 123 s for 196, in 3.67 GB for 5.19. The kernel runs a second form of the checker, written for
  its evaluator and proved equal to the first (`formal/K/`). Certify again: the
  bundles of an older version are not this one's.

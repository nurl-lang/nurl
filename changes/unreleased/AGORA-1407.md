### Changed

- **nurl-cert 0.29.0: a certificate is checked in 60 % of the time, and of the
  memory** (AGORA-1407). `nurl --certify examples/find.nu` waits 11.0 s for Lean where
  it waited 16.9, in 1.21 GB for 1.96; the DNS server of packages/dnsd, 122 s for
  197, in 3.05 GB for 5.20. The kernel runs a second form of the checker, written for
  its evaluator and proved equal to the first (`formal/K/`). Certify again: the
  bundles of an older version are not this one's.

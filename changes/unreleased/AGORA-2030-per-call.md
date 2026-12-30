### Fixed

- **`--emit-core` says of every function whether it answers per call who owns its
  result** (AGORA-2030): `retdyn` was the borrow walk's answer alone, and the
  engine knows more. No compiled code changes.
- **nurl-cert 0.30.0 no longer refuses two shapes of correct programs**
  (AGORA-2030), and `packages/agora` has a certificate: a function that hands
  back a lent payload on some calls and a fresh value on others, and raw text
  taken in an arm of a `?` from a temporary made there.

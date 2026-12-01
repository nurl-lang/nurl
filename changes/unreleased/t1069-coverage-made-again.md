### Security

- **`nurl-cert verify` makes a bundle's coverage again instead of reading
  it** (AGORA-1069, item 2). `coverage.functions[].status` was only
  checked to be one of the known statuses, and the counts beside the
  functions to be non-negative numbers. A bundle whose functions were
  edited from `refused` to `proved`, or whose counts were inflated,
  verified, and `nurl-cert coverage` summed those numbers into the tables
  that are published. `verify` now works out each function's status and
  reason from the verdict, the M claims' statuses Lean has just reported,
  and Program.lean's assumed functions, as certify does
  (`cert_cov_status`):
  - In an accepted program, every function has the program's status and
    reason, except that a conditional program's assumed functions are
    `unsupported`.
  - In a program that was not accepted, no function is above `open`.
  - The counts must be exactly what the functions add up to.

### Changed

- **Breaking (nurl-cert): a function of a conditional certificate is
  `conditional`, not `proved`** (AGORA-1069, item 2). In a bundle whose M claims are
  `assumed` (AGORA-1033), what is proved of a non-assumed function holds
  only if the assumed functions follow their summaries. `coverage`
  marked such a function `proved`, or `validated` under `fast`, and the
  coverage table counted it with the unconditional ones. It now has a
  status of its own, `conditional` (certificate schema: one more value
  of `coverage.functions[].status`), and its own column in `nurl-cert
  coverage`.
  - **Migration:** certify a conditional bundle again. One written
    before this does not verify: its functions say `proved`.
  - The in-repo tests are migrated.
  - formal/README.md's coverage tables gain the column when they are
    next regenerated (`packages/nurl-cert/tests/coverage.sh certify all
    --readme`, the nightly certify-coverage workflow).

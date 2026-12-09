### Added

- **formal: phase-B model of RSA's Montgomery rows (B25, `formal/B/RsaMont.lean`)**. `stdlib/std/rsa_mont.nu`'s row kernels zero only part of their `2n+1`-limb scratch and fill the rest with each row's carry word. Proven:
  - Every multiply and squaring row reads only limbs written before it. It stores its carry where no earlier row's sum lies, and the rows leave `[0, 2n)` written for the diagonal pass and the reduction (`B.RM.mulRows_ok`, `B.RM.mulRows_done`, `B.RM.sqrRows_ok`, `B.RM.sqrRows_done`, `B.RM.redc_ok`).
  - The generic multiply indexes in range, reads only q digits already computed, and overwrites a digit only once no later column reads it (`B.RM.mulGen_low`, `B.RM.mulGen_high`).

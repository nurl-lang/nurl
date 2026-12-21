### Changed

- **The kernel's check of a certificate's term takes fewer steps per choice
  and comparison** (AGORA-1396). Inside `C.Elab`, `==` on numbers is
  `Nat.beq` (one step the kernel takes at once on two literals, where
  Lean's `BEq Nat` goes through `Nat.decEq` and `decide`), and an
  `if … then … else` is `cond` on its condition's `Bool`, one step where
  `ite` first asks the condition's `Decidable` instance. Both are scoped to
  `C.Elab`; the term it builds is the same. On Windows x86_64 with
  Lean 4.35: `examples/find.nu`'s check drops from 16.6 s to 15.5 s and
  from 2.81 GB to 2.70 GB; `examples/chaotic-showcase.nu`'s from 15.4 s to 14.5 s
  and from 2.65 GB to 2.55 GB.

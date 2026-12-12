### Added

- **Phase D pairs a copy through a register** (AGORA-1196, part 3). The
  compiled code moves a value from one owner to another by loading it
  into a register and copying the register on (`read a; copy r a; …;
  copy t r`), where the ideal lowering copies the owner (`copy t a`).
  `D.Tie.shadowAl` is `shadowB` with register aliases: a copy into a
  register records that the register holds what its source holds, until
  either is written (`D.Tie.alStep`, `D.JOp.wrs`), and the ideal
  run's `copy t a` pairs with the emitted `copy t r` while that alias
  stands and `a` agrees (`D.Tie.viaB`). An ideal copy lets the emitted
  run's quiet operations go first, as they may make the alias it needs.
  `D.Tie.chunkB` accepts a chunk that `shadowM` or `D.Tie.shadowAlM`
  (the alias shadow on masks) shadows, so every chunk accepted before is
  accepted now.
  `D.Tie.shadowAl_run` proves the new shadow sound against the operations'
  semantics, `D.Tie.shadowAlM_toMask` ties the mask form to it, and
  `chunkB_sound` covers both cases. There is no new axiom and no weakened
  statement (`formal/check.sh`: A1–F complete, standard axioms only).

### Fixed

- **nurl-cert places owners rotated through registers in a loop**
  (AGORA-1196). nurl-cert mirrors the alias shadow (`__te_shadow_al`) and
  checks each chunk against both shadows, as `chunkB` does. Where no end is
  sought, a chunk takes the alias shadow when it leaves fewer slots that
  may differ, and among those the shortest prefix. Before, the first
  statement's chunk took every quiet operation of the loop's round, the
  next statements' loads included. Their registers and owners then
  differed at its end, and the loop's head promise grew to hold every
  owner it moves, so no round could be shadowed ("no emitted operations
  shadow [.drop 6, .off 6, .copy 6 2, .off 2]").

  In the certify corpus, `owners_rotated_in_a_loop`'s `main` now embeds.
  The other 85 programs embed exactly as before (44 → 45 functions
  embedded; certify wall time over the corpus 164.6 s → 166.9 s, and
  182.6 s → 168.0 s in an earlier run: within noise).

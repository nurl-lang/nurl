### Added

- **Phase D places a `vec_free`** (AGORA-1196, part 2). `.free x` is now
  `D.Tie.SK.free x r`: what the compiled code does, a hand-over of the
  owning slot's block through the register `r` it loads it into, as a
  `sink` argument's (`D.Tie.freeOps`: `read x; copy r x; off x; sink r;
  off r`). `D.Tie.SK.ofStmt` reads the register off a new map, the
  certificate record's `fregs` (default empty, so other records are
  unchanged). `D.Tie.free_lowK` ties A2's `Step.free` to those operations
  through `D.Tie.tie_reg_sink` and the new `D.Tie.frameRelR_alloc` (the
  freed addresses are no live block's), with no new axiom and no weakened
  statement (`formal/check.sh`: A1–F complete).

### Fixed

- **nurl-cert places a call given a `Vec` after a borrow of it**
  (AGORA-1196). The chunk before a call or a free took every quiet
  operation after its own, the call's load of its `sink` argument
  included, so the call's chunk could never shadow its `sink`
  ("no emitted operations shadow [.read 3, .copy 16 3, .off 3, .sink 16,
  …]"). A chunk now stops short of a hand-over's load: a `read s; copy r s`
  whose register a later operation sinks.

  In the certify corpus, `raw_string_given_to_a_sink`'s `main` now
  embeds, and `joins_each_freeing_a_different_vec` reads past its frees
  and stops at the record's size bound (22 `Vec`s, 22 joins). The other
  84 programs embed exactly as before (43 → 44 functions embedded; certify
  wall time over the corpus 138.5 s → 141.4 s and, in an earlier run,
  149.9 s → 145.0 s: within noise).

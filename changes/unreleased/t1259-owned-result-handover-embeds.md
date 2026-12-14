### Added

- **Phase D places a function that returns an owned value it made** (AGORA-1259). An example is `@ mk … → String { : String w … ^ w }`. The binary's `ret` hands the result to the caller (`sink RES`, then `off`s), past where the body ends. With AGORA-1271's Lean (`FnEmb.fin`, `finB`), the record now states that hand-over.
  - nurl-cert's tv moves the returned value into `RES` as the term's assignment does (`copy RES v; off v`). It keys `RES` to the result variable and turns a flagless result slot off.
  - tv_embed places that move in the assignment's chunk, not among the trailing quiet operations of the chunk before. So the result's slot does not differ where the body ends (`endB`).
  - tv_embed then emits `fin := some (q, C')`: the rest of the returning block, read through the slot map.
  - A record whose hand-over sinks a register instead of the result is refused by the kernel (new check).
  - tv over the examples' whole programs validates the same functions.

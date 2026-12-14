### Added

- **Phase D places a function that binds a call's heapless owned result** (AGORA-1255). Examples are an option or struct of numbers, such as `option_built_and_matched`'s `main`, which binds `pick`'s `?i`. The binary gives such a binding no drop flag, but D's lowering read the result's flag from the callee's `resOwn`, so the binding's chunk had no place in the graph.
  - `SK.CallsHl` now also accepts a heapless result taken unflagged (`own x = false`). `LowK`, `callOps` and the embedding checks lower the result by the binding's own bit.
  - `mid_lowK` proves that call's end. No operation runs for the binding. The frame relates through `frameRelR_reown'`: the value the binding owns has no block (`mid_end_ids_nil`), from the callee frame's typed bundle that `letcall_lowK` establishes (AGORA-1274).
  - `D`'s `InvAt` carries A2's `HZ` beside `Inv` (`InvAt.seq` etc., `Redex.typedZ`).
  - nurl-cert's tv_embed reads the binding's bit the same way.
  - A record that takes a String result unflagged is refused by the kernel (new check).
  - No theorem is weakened; formal/check.sh passes.

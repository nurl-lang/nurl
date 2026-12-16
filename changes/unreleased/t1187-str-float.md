### Added

- **`nurl_str_float` is a proved runtime primitive** (AGORA-1187).
  - B layer: `B.textStrM` models a fresh block holding a text and its NUL, and `B.textStrM_ok` proves it does not go wrong for any text with no NUL. That is `B.intStrM_ok`'s proof over any such text.
  - `B.nurl_str_float_refines` proves that the runtime's double-to-text call refines A2's `.letv x (.new .int) rest`. It holds of every NUL-free spelling the formatter writes, so it does not depend on the digits.
  - The summary table gains a `proved` row: 70 rows, 47 proved.
  - The translator (`__intrinsic_`) and C.Elab (`strFloatB`, in the intrinsic family `nurl`) take the call as they take `nurl_str_int`: the number read first, then a fresh String. In the values mode it is refused, since the functional model does not carry a double's digits.
  - The runtime's non-finite spellings (`nan`, `inf`, `-inf`) now come from `nurl_strdup`, through `nurl_alloc`, as every other spelling does and as the model allocates. Before, libc's `strdup` made them, so the allocation counters missed them.
  - Effect: json_basic is accepted.

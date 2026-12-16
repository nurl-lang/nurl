### Added

- **nurl-cert translates nurlc's value clone of an enum** (`nurl_strdup` of an option or a result; AGORA-1187), in the translator's `__deep_copy` and in C.Elab's `deepCopy`.
  - The copy is declared before its value (`.undef`, as a value join's).
  - Its tag is tested (`.isl`), and each arm's payload is lent (`.getl`, `.getr`), copied in its turn and put back in the same variant (`.inl`, `.inr`).
  - A recursive type is still not translated.
  - In the values mode (`F.VRhs` has no owner bound before its value) it is refused, as `__rhs` refuses one.
  - A `Vec` of enums is copied element by element, each element in its turn (`__copy_loop`, as C.Elab's `copyLoop`).
  - A closure interface's fresh result may be a `Vec` of such types (`plainTy`: numbers, buffers, structs and enums of them).
  - Example: a closure that hands back an option a function made is proved, where it was unsupported.

### Added

- **nurl-cert translates nurlc's value clone of an enum** (`nurl_strdup` of an option or a result; AGORA-1187), in the translator's `__deep_copy` and in C.Elab's `deepCopy`.
  - The copy is declared before its value (`.undef`, as a value join's).
  - Its tag is tested (`.isl`), and each arm's payload is lent (`.getl`, `.getr`), copied in its turn and put back in the same variant (`.inl`, `.inr`).
  - A recursive type is still not translated.
  - Example: a closure that hands back an option a function made is proved, where it was unsupported.

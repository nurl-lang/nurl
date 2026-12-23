### Fixed

- **A binding of type `!?P E` compiles where `P` is a struct that owns nothing and `E` owns something** (AGORA-1601). The type such a value is dropped through was named with the `%` of `P` in it, which LLVM refuses. Matching the call without binding it was not affected.

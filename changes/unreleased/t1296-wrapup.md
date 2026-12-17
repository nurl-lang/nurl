### Added

- **`fmodel`: a literal bound in a branch of a function that calls itself** (AGORA-1296). The address frame of the panic case reads the callee's frame through the literal's sweep: `sweep_frame` also rewrites with the context's hypotheses (`simp (disch := omega) only [*]`). The refusal "a literal bound in a branch of a function that calls itself" is gone. Such a body is costly to check: a probe of `rb(n) = len(\`ab\`) in a branch, + rb(n - 1)` proves in 817 s and 6.9 GB, so it is not part of the certify corpus.
- **`fmodel`: a String or Vec made around a byte Vec's control block** (`agg - 1 vX/ctl`) is modelled as that Vec's bytes (AGORA-1296), a first step toward Strings in the model. A body using `string_from` or `string_data` still stops later, at the library's `__sbuf__` internals and at `u8*`. Notes `agora-1296-string-model` and `agora-1296-parked`.

  Over the whole `fmodel` corpus, 27 models and 20 equations prove, with 0 refused by the kernel and 27 binaries agreeing, in 1,747 s, against 1,847 s.

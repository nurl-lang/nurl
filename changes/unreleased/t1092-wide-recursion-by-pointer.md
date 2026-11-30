### Security

- **A recursive function whose signature carries a wide vector, reached
  from a `simd` body, passes its arguments right** (AGORA-1092). Such a
  function (a v256 / v512, or a struct holding one, by value) is
  `alwaysinline`, so that no call crosses between functions compiled for
  different feature sets. A recursive one keeps a call the inliner cannot
  remove: inlined into a `simd` function's AVX2 clone, its recursion
  called the baseline function with the v256 in a ymm register where the
  callee read two xmm ones, and every argument after it was wrong —
  `btree_set` of a struct holding a v256 faulted, as did two functions of
  the program's own that call each other. Every such function now crosses
  as a `simd` clone's body does: a pointer body (`<name>.vabi`, still
  `alwaysinline`, no features of its own) that takes its wide values by
  pointer, under a wrapper that spills them; and every pointer body calls
  the others' pointer bodies, so a call left in a cycle is by pointer and
  has one layout under every feature set. Where everything inlines the
  spill and the load meet in one frame and are gone. Hole probe
  `recursive_generic_over_a_wide_struct_called_from_simd_runs_clean`;
  compiler test `wide_struct_recursive_from_simd`.

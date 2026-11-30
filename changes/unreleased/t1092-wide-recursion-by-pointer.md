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
  the program's own that call each other. When the module is written, the
  compiler now reads the call graph among these functions off it, and each
  one on a cycle crosses as a `simd` clone's body does: a pointer body
  (`<name>.vabi`, `linkonce_odr`, still `alwaysinline`, no features of its
  own) that takes its wide values by pointer, under a wrapper that spills
  them; its calls on the cycle go to the others' pointer bodies, so a call
  left in a cycle is by pointer and has one layout under every feature
  set. Every function off a cycle, and every call off one, compiles
  exactly as before: the 25 benchmark rows' assembly is unchanged. A
  pointer parameter (`<4 x i64>*`, `%S*`) no longer counts as carrying a
  wide value — it crosses as a pointer under every feature set — so an
  indirect call or a `simd` / tier body no longer spills one. Hole probe
  `recursive_generic_over_a_wide_struct_called_from_simd_runs_clean`;
  compiler test `wide_struct_recursive_from_simd`.

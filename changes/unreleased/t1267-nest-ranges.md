### Changed

- **Vec bounds checks go in loops whose indices are ranges, not just the counter plus an offset** (AGORA-1267). Range versioning (AGORA-1182, AGORA-1198) runs a loop as a copy without its accesses' checks when a guard ahead of it holds. Its guard now also tests a range `[lo, hi]` it computes for each index:
  - **Loop nests**: a loop with inner `~ <` / `~ <=` loops is copied whole under one guard. Each counter lies in `[its least first value, its greatest bound - 1]`. Ranges combine by sums, differences and products by a fixed `m ≥ 0`. A nest that calls a function of the program's is still copied loop by loop: a second call site can stop LLVM inlining the callee. `~ <=` loops are versioned too.
  - **What the branches on the way to an access say**: `? & >= dx 0 < dx w { … }` bounds `dx`, and through `dx = x - r + 1` also `r`. `x % k` lies in `[-(k - 1), k - 1]`.
  - **Ranges a loop keeps**: an index that steps and wraps, `= i + i 40  ? >= i L { = i - i L } {}`, stays in `[0, L - 1]` every round. nurlc checks one round of the body at compile time, and the guard tests the index where the loop starts.
- Headless twins of the examples (callgrind instructions, 300 frames; the raw-pointer twin in brackets):
  - pixels_demo: 110.3 M → 84.4 M (83.8 M);
  - doomfire: 515.2 M → 449.7 M (444.1 M);
  - gameoflife: 261.5 M → 205.4 M (114.4 M). Its cell painting had its guard on every row, which kept LLVM from unrolling the 8 × 8 block. The rest of its gap is not bounds checks (LLVM does not vectorise the Vec stores), which AGORA-1267 records.
- Compile time unchanged (self-compile −0.04 % instructions).
- Proved in `formal/D/RangeVersion.lean`: `iv_counter`, `iv_counter_le`, `iv_add`, `iv_sub`, `iv_mul`, `iv_index_below_length`, `iv_meet`, `fact_slt`, `fact_sgt`, `fact_add`, `fact_sub`, `fact_rsub`, `iv_srem`, `iv_hull`, `iv_inductive`.

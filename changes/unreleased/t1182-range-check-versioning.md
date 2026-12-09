### Performance

- **A loop over a Vec whose index stays in range runs without per-access
  bounds checks** (AGORA-1182). An innermost `~ < i n { … }` loop that
  steps its counter by one and reads or writes `( vec_at v + i c )` or
  `( vec_put_loc v + i c … )` gets a second copy. One guard block before
  the loop compares the counter's start and the bound with the Vec's
  length once. If they fit, the copy runs, and ahead of each access's own
  check it states `index < length` for LLVM, which then removes that check
  as redundant wherever it can prove the length unchanged. If they do
  not fit (a Vec too short for the loop's range at entry, a bound past
  the end, values near the edge of i64), the original loop runs with
  every check intact, so an out-of-range index still panics with the
  same message. A Vec that shrinks inside the loop does not stop the
  copy, whose accesses keep their check against the current length. The code author
  writes nothing new. On the 300-frame example runs, sand uses 28% fewer
  instructions (frame time −14%), gameoflife 59% fewer (−33%) and
  pixels_demo 10% fewer (−4%), with every frame hash-identical. The
  guard's arithmetic is proved in `formal/D/RangeVersion.lean`.

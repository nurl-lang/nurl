### Changed

- **BREAKING: a `TraceAsyncSpan` has no `span` field** (`stdlib/std/trace.nu`,
  AGORA-2094). `( trace_async_ref a )` gives the `TraceSpan` that `trace_str`,
  `trace_error` and the others are called with. The field let a program put a
  `TraceSpan`, which belongs to one thread, into a value that goes to another.
  The type is now sendable by what it holds, not by a promise.

### Fixed

- **Use after free: `metric_bounds`, `metric_is_exponential` and `metric_read`
  while another thread calls `metric_collect_on`** (AGORA-2094). They read an
  instrument's plan as it was being replaced. A plan is read once it is
  complete; until then there are no bounds.
- A measurement read the word that says where its number lies with no atomic
  instruction, while `metric_collect_on` or the first use of a `MetricBound`
  could be writing it (AGORA-2094).

### Added

- **A value per fiber: `stdlib/std/fiber_local.nu`** (AGORA-1589). A
  `( FiberLocal T )` is one name with a value of its own in every fiber, and in
  every thread outside fibers. What a fiber or thread starts begins with a copy
  of its value; `fiber_local_with` and `fiber_local_enter` put the old value
  back on every way out, a panic included. It may be a global set at start, or
  be made as it is first wanted (`fiber_local_once`). A
  program that makes none runs the same instructions as before.
- **W3C Trace Context: `stdlib/std/trace_context.nu`** (AGORA-1589). A
  `SpanContext` holds the 128-bit trace id, the span id, the sampled and
  random flags and the vendors' tracestate. `stdlib/ext/http_trace.nu` reads
  it from HTTP headers and writes it to them. The W3C's own test suite passes
  (`tools/w3c_trace_gate.sh`, 41 of 41, level 2 and strict).
- **`rand_id64`** (`stdlib/std/random.nu`): a random 64-bit identifier from a
  pool each thread draws from the operating system 1 KB at a time, so it costs
  a few nanoseconds instead of a system call.

### Changed

- **Breaking: `stdlib/std/trace.nu`** (AGORA-1589) holds the current
  `SpanContext` of the running fiber or thread: `trace_current`,
  `trace_enter`, `trace_with`. `trace_start`, `trace_set`, `trace_clear`,
  `trace_current_trace`, `trace_current_span`, `trace_new_span`,
  `trace_hex16`, `traceparent_format` and the 64-bit `TraceParsed` are gone.
  `traceparent_parse` is in `stdlib/std/trace_context.nu`: it takes a
  `( Slice u )` instead of a text and answers a `?SpanContext`. Migration:

  | before | now |
  |---|---|
  | `( trace_start )` | `: TraceScope t ( trace_enter ( span_context_root ) )` |
  | `( trace_set tid sid )` | `trace_enter` or `trace_with` with the `SpanContext` |
  | `( trace_clear )` | the end of that scope |
  | `( trace_current_trace )` | `( trace_id_hex ( trace_current ) )`, a String |
  | `( trace_current_span )` | `( span_id_hex ( trace_current ) )`, a String |
  | `( trace_new_span )` | `( span_context_child ctx )` |
  | `( traceparent_format tid sid )` | `( traceparent_push out ctx )`, `out` a String |
  | `( traceparent_parse text )` | `( traceparent_parse ( slice_of_str text ) )` |

### Fixed

- **Two requests at once no longer share one trace** (AGORA-1589). The
  current trace was one pair of numbers for the whole process, so a request
  served beside another read and overwrote its ids. An incoming trace id also
  lost its upper 64 bits, its flags were always written as sampled, and
  tracestate was dropped, which cut the trace for every service after a NURL
  one. `stdlib/ext/cluster.nu` keeps the caller's trace id and tracestate and
  sends a child span's id with them.
- **A panic in the copy of what a thread or a fiber starts with** (AGORA-1589).
  `thread_spawn` copies what the closure holds; where a copy hook of the
  program's panicked, the new thread's handle was left behind. And the
  compiler took a spawn for a call that cannot unwind, so a field taken out of
  an `inout` parameter could be spawned across before it was given a new value:
  a panic there left the caller an emptied field. That is refused now.
  Migration: give the field its new value before the spawn.
- **A program's own generic called `Box` is a type of its own** (AGORA-1589).
  The compiler took it for `stdlib/core/box.nu`'s where it asks what dropping
  a value runs: a `Vec` of them left the elements after a destructor that
  panicked undropped.
- **On a unikernel, a fiber or a thread that ends collects its refcount
  cycles** (AGORA-1589, `unikernel/runtime_bare.c`), as on a hosted system. They
  stayed until the guest stopped.
- **`fiber_join` gives its handle up before it joins** (AGORA-1589). On a
  unikernel the join of a fiber that `runtime_shutdown` stopped before it ran
  releases what the fiber was to begin with; where a destructor there panicked,
  the fiber's memory was given back twice.

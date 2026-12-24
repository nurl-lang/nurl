### Added

- **Spans: OpenTelemetry's tracing API in the standard library** (AGORA-1589,
  `stdlib/std/trace.nu`). `: TraceSpan s ( trace_span `load user` )` is a child of the
  current span and ends with its scope, a `^`, a `\` and a panic included;
  `trace_str`, `trace_int`, `trace_event`, `trace_link`, `trace_error` and
  `trace_span_with` say more about it, and `trace_async_span` outlives the code that
  started it. A library writes spans without choosing where they go. Without an
  SDK (`packages/otel`) a span is one test: nothing is built, nothing is
  allocated.
- **`at_end`** (`stdlib/std/at_end.nu`): code that runs once, at the end of its
  scope or of the program, whichever comes first: also when the program calls
  exit, is ended by SIGTERM, SIGINT or SIGHUP, or by a panic nobody caught.
  Several run one at a time, the newest first, and the program waits for them.
- **`locked_try_take`** (`stdlib/std/thread.nu`): `locked_take` where nobody has
  the value, and an answer at once where somebody does.
- **`stdlib/std/otel_attrs.nu`**: attributes, a collection of named values kept as
  the bytes OTLP sends, with limits on number, length and size.
- **`stdlib/std/semconv.nu`**: names of OpenTelemetry's semantic conventions
  1.46.0, generated from the conventions' own model.
- `sys_pid` (`stdlib/std/sysinfo.nu`); `thread_ordinal`
  (`stdlib/std/thread.nu`), a small number for the running thread;
  `hp_conn_from_tcp`; `hp_conn_set_deadline` and `tls_set_deadline`, a time
  after which no operation on a connection goes on; and `hp_stream_open_on_pieces`, a request whose
  body lies in several places (`stdlib/ext/http_pure.nu`).

### Changed

- `stdlib/ext/http_pure.nu` sends a request's body from where it lies. It was
  copied behind the head first.

### Security

- **A redirect to another origin takes no credentials along** (AGORA-1589,
  `hp_stream_open` in `stdlib/ext/http_pure.nu`, and what is built on it). The
  caller's `Authorization`, `Proxy-Authorization` and `Cookie` headers went to
  whatever host a server pointed at. A program whose other host needs them
  follows that redirect itself, with a request that carries the header. A
  redirect that turns the request into a
  GET leaves the headers behind that described its body.

### Fixed

- **On a unikernel a `cond_wait_ms` in a thread or a fiber gives up in its time**
  (AGORA-1589, `unikernel/runtime_bare.c`). It waited until it was signalled,
  and ended the program as a deadlock where nothing else could run.

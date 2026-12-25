### Added

- **HTTP requests have spans** (AGORA-1589), by OpenTelemetry's conventions:
  every request a server answers (`stdlib/ext/http_server.nu`,
  `http2_conn.nu`, `http3_conn.nu`) and every request
  `stdlib/ext/http_pure.nu` sends. A caller's trace goes on, and goes along to
  whoever is called. The router names the span after its route. The span of a
  streamed response and of a WebSocket lasts as long as they do.
  `packages/otel` turns it on; `( http_telemetry_on )` does for a program that
  only hands traces on.
- **A program without telemetry holds none of it** (AGORA-1761). The servers and
  clients tell of their requests by `stdlib/ext/http_watch.nu` and
  `http_watch_server.nu`, to one listener or to nobody: then a request pays a
  few tests, and nothing more is compiled. `tools/check_plain_http.py` keeps it so.
- **What runs at the end is held to what a thread's code is** (AGORA-1761):
  `at_end` refuses a closure that captures what two threads may not have, for
  after a signal it runs beside the others.
- `stdlib/ext/http_telemetry.nu`: which headers are recorded, by name, and
  whether a caller's trace is followed or only linked to. A query string, a
  body and the values of `Authorization`, `Proxy-Authorization`, `Cookie` and
  `Set-Cookie` are never recorded.
- `trace_span_from`, `trace_span_nearest`, `trace_fill` and `trace_panicked`
  (`stdlib/std/trace.nu`), for who writes such an instrumentation;
  `tcp_is_tls` (`stdlib/std/net.nu`).

### Fixed

- **A fiber that asks twice whether a socket can be read gets the same answer
  twice** (AGORA-1589). `tcp_read_ready`, a wait of 0 ms, took the reactor's
  event with it, and the read after it waited for one that had come. An HTTP/2
  client inside a program with more than four fibers hung.
- **A handler that panics over HTTP/3 answers 500** (AGORA-1589), as over
  HTTP/1.1 and HTTP/2. The panic ended the program.

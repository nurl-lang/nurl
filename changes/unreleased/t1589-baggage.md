### Added

- **Baggage** (AGORA-1589): `stdlib/std/baggage.nu`, names and values that
  belong to the running fiber like the current trace, and go along with a
  request in W3C's `baggage` header. The HTTP servers let a caller's in and
  `stdlib/ext/http_pure.nu` sends the current one, in a program that turned
  that on (`baggage_propagate`; `packages/otel` does, as `OTEL_PROPAGATORS`
  says). A stranger's header is read up to W3C's limits, 64 members and 8192
  bytes, and what is malformed in it is left out.
- **RPC calls are reported the same way as HTTP requests** (AGORA-1589):
  `stdlib/ext/rpc_watch.nu` tells one listener or nobody, and
  `stdlib/ext/rpc_telemetry.nu` makes spans and durations of it.
  `packages/gRPC` tells.
- `trace_propagate` (`stdlib/std/trace.nu`): whether traces go from service to
  service at all.

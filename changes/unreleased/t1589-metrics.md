### Added

- **Metrics** (AGORA-1589): `stdlib/std/metric.nu`, OpenTelemetry's metrics
  API. Counters, up-down counters, gauges, histograms, and instruments that ask
  a callback. A library measures; the program decides where the numbers go. A
  measurement takes no lock and allocates nothing: 28 instructions for a
  counter, some 1000 with two attributes to look up, 30 when they are bound
  beforehand, and 9 while nobody collects.
- `stdlib/std/metric_read.nu` and `metric_data.nu`, for who exports them
  (`packages/otel`): cumulative or since the last time, explicit or exponential
  buckets, a limit on series.
- **`stdlib/ext/prometheus.nu`**: the same numbers for Prometheus to scrape, in
  its text format or as OpenMetrics.
- **HTTP servers and clients measure their requests**
  (`stdlib/ext/http_measure.nu`): `http.server.request.duration` by method,
  route, status, scheme and protocol, `http.client.request.duration` by method,
  server, status, protocol and error, once `packages/otel` or `prometheus_start`
  asks for it.
- A global set at start may hold a `Metric`.

### Changed

- **What a tracing SDK is told with is held to what a thread's code is**
  (AGORA-1589): `( trace_sdk \ inout TraceSpanData d → v { … } )` makes the
  `TraceSdk` that `trace_install` takes, and its closures stand in `Arc`s.
  Before, a closure over an `Rc` was accepted and called by every thread.

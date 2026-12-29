# Changelog

## [0.4.1] — 2026-12-28

### Changed

- The tests close every connection, pipe and log file they open. The library is the same.

## [0.4.0] — 2026-12-24

Requires NURL 0.106.0 (`stdlib/std/baggage.nu`).

### Added

- **OTLP over gRPC and as JSON over HTTP** (AGORA-1589): `OTEL_EXPORTER_OTLP_PROTOCOL` is `http/protobuf`, `http/json` or `grpc`, for all signals or for one. gRPC with TLS and gzip, one connection until it breaks, the protocol's retries with `RetryInfo`.
- **Baggage** goes along with a request, and `OTEL_PROPAGATORS` says what does.
- README: the spans and durations of gRPC calls, which `grpc` 0.4 reports.

## [0.3.0] — 2026-12-24

Requires NURL 0.106.0 (`stdlib/std/log_record.nu`).

### Added

- **Logs to any OpenTelemetry backend** (AGORA-1589): what a program and its libraries write with `stdlib/std/log.nu`, and records of `stdlib/std/log_record.nu`, with the trace and the span they were said in, over OTLP/HTTP protobuf. Standard error stays as it is. What the exporter itself has to say is not sent.
- `OTEL_LOGS_EXPORTER`, `OTEL_BLRP_*`, `OTEL_LOGRECORD_*_LIMIT`, `OTEL_EXPORTER_OTLP_LOGS_*`.

## [0.2.0] — 2026-12-24

Requires NURL 0.106.0 (`stdlib/std/metric.nu`).

### Added

- **Metrics to any OpenTelemetry backend** (AGORA-1589): the numbers of a program and its libraries, collected every minute, over OTLP/HTTP protobuf. Cumulative, delta or low-memory temporality; explicit or exponential histograms; a limit on series.
- Views (`OtelConfig.views`): an instrument by another name, with fewer attributes, in other buckets, or not at all.
- `OTEL_METRICS_EXPORTER`, `OTEL_METRIC_EXPORT_*`, `OTEL_EXPORTER_OTLP_METRICS_*`.

### Changed

- **A sampler of the program's own is made by `otel_own_sampler`**: `= . c sampler ( otel_own_sampler \ TraceSampleAsk a → TraceSampleAnswer { … } )`, not `@ OtelSampler { OtelOwnSampler \ … }`. Every thread asks it, so the compiler refuses one that captures what two threads may not have.

## [0.1.2] — 2026-12-24

Requires NURL 0.106.0 (`http_telemetry_on`).

### Changed

- `otel_start` turns the spans of HTTP requests on (AGORA-1761). The library's servers and clients do not bring them along any more, so a program that does not start telemetry compiles none of it.

## [0.1.1] — 2026-12-24

Requires NURL 0.106.0 (`stdlib/ext/http_telemetry.nu`).

### Added

- README: the spans of HTTP requests, which the standard library's servers and clients make, and what they record (AGORA-1589).

## [0.1.0] — 2026-12-23

Requires NURL 0.106.0 (`stdlib/std/trace.nu`'s spans).

### Added

- **Traces to any OpenTelemetry backend** (AGORA-1589): `otel_start` exports the spans of a program and its libraries over OTLP/HTTP protobuf, with gzip and TLS.
- Sampling: always on, always off, a share by trace id, a sampler of the program's own; by the parent's decision or not.
- A bounded queue, batches, retries with backoff and `Retry-After`, partial success, time limits on everything. What is left is sent as the program ends, by `exit`, a signal or a panic too.
- Configuration by the standard `OTEL_*` variables, or in code. Resource attributes for the service, process, host, container and Kubernetes pod.
- `COMPLIANCE.md`: what is implemented of the specification, feature by feature.

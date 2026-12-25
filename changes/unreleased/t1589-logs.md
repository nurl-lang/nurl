### Added

- **Log records** (AGORA-1589): `stdlib/std/log_record.nu`, OpenTelemetry's
  logs API: a severity, a text, typed attributes, an event's name, a time of
  its own. In a program that exports its logs (`packages/otel`) each line of
  `stdlib/std/log.nu` goes to the backend too, with the trace and the span it
  was said in; what is written to standard error does not change.

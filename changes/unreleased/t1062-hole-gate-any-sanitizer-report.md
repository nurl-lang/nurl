### Fixed

- **The hole gate counts every sanitizer report as a fault** (AGORA-1062).
  `tools/fuzz/holes/check.sh` decided HOLE from a list of fault kinds that
  missed ASan's `stack-overflow` (a write through a null handle), so such a
  run read "ACCEPTED: ran clean" and a `runs-clean` guard that started to
  crash that way kept passing. The list names `stack-overflow` now, and any
  other `ERROR: …Sanitizer:` report or `…Sanitizer:DEADLYSIGNAL` counts too.
  The exit status is still not the test: an uncaught panic aborts by
  design, and a probe may return any code. `run_san_tests.sh` already
  matched the generic markers. Tests in `tools/tests/test_holes_check.py`.

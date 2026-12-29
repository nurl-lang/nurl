### Fixed

- `posix_wait_exit` (std/process) gives 128 and the signal's number for a child that a signal ended, as its description says. It gave -1, and so did `process_run_inherit` for a program that was killed (AGORA-2052).

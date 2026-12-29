### Fixed

- **A raw text handed on through a function is still the caller's** (AGORA-1791). `process_run_shell` and every function of a program's own that hands its `s` parameter to `process_run_shell_ex` were taken to give the caller's text a new value, and a text that `metric_counter` and its siblings capture for changed, so a program that read the text afterwards, or gave two views of one Vec, was refused.

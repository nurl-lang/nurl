### Fixed

- **An import path with a line break is refused at the `$`** (AGORA-1378)
  with a message of one line. It went on to "cannot open import" with the
  broken path quoted across lines, which a reader of nurlc's output (the
  nurlapi diagnostics parser) could take for other lines.
- **wasmbuilder 0.3.11 reads an old toolchain's refusal of
  `--ffi-host-imports` from stderr's first line only** (AGORA-1378). Any
  mention of the flag or of `usage: nurlc` in stderr counted, including
  source a diagnostic echoes. A build then retried without the flag and
  reported the retry's diagnostic instead of its own.

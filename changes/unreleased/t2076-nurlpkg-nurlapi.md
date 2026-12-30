### Added

- **`output_stdout_bytes`, `output_stderr_bytes`** (`stdlib/std/process.nu`,
  AGORA-2076): a child's output as a `Slice u`, every NUL included.
  `output_stdout` reads as text, up to the first one.

### Fixed

- **The playground's voice relay no longer shares a connection between
  threads** (AGORA-2076). Every member's worker wrote to the connections of the
  others, whose own workers were reading them: a data race on the state of a
  `TcpConn`, which is one thread's. Each member has an outbox now, and only its
  own worker touches its connection. `nurlapi/e2e_test.py` tests the relay.
- `nurlpkg login` leaked the token it read (AGORA-2076).

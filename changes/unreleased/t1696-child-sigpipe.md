### Fixed

- **A child process has SIGPIPE at its default** (AGORA-1696). `process_run*`
  and `process_spawn*` handed the child the parent's setting, and an ignored
  signal stays ignored over `exec`. Under a server, or a runner that ignores
  SIGPIPE, a child whose reader had gone wrote an error to the terminal in
  place of ending: `cat: stdout: Broken pipe`.

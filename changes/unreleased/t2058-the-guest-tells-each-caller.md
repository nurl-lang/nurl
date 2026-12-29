### Fixed

- In a unikernel image too, a connection's reader is told of its own read, and
  its writer of its own write (AGORA-2058): the image's socket layer kept one
  error for both.

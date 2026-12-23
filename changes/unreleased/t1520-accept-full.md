### Security

- **A server that runs out of file descriptors goes on when there are some again** (AGORA-1520). `tcp_accept` failed when the process had no descriptor left for the next connection, and every accept loop took the failure for its listener's stop: `server_run`, `server_run_async` and `server_run_pool` returned `Ok`. An accept fails now only when its listener is stopped or broken. Out of descriptors or memory, it waits until some are released, and a connection that broke while it was queued is passed over. A server that is full can still be stopped.

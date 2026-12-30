### Changed

- **BREAKING: what a `Pool`'s closures share must be Sync, and so must its
  error type** (`stdlib/std/pool.nu`, AGORA-2094). `make`, `check` and `probe`
  run on several threads at once, and the two errors a pool is made with go to
  every caller that waits in vain. A closure that grows a `Vec` it captured, or
  an `E` with a `PNCounter` in it, compiled and raced; both are refused now.
- **BREAKING: a QUIC or HTTP/3 server takes its UDP socket over**
  (`quic_server_new`, `http3_server_new`, `http3_server_new_streams`,
  AGORA-2094). Its loop and a caller who kept the socket would change it
  together. Read what is needed of it first (`udp_local_port`) and leave the
  closing to the server; a copy kept elsewhere is a panic. The transport
  parameters are copied: changing the caller's afterwards changes nothing.
- **BREAKING: what a hook of the HTTP servers changes must be Sync, and a
  connection runs the hook that was set as it began** (`server_set_upgrade`,
  `server_set_stream`, AGORA-2094).
- **BREAKING: what a route's or a remote function's handler shares must be Sync
  when it is registered** (`router_get` and the others, `registry_register`,
  AGORA-2094). It was asked where a server took the router, and not of a copy
  used on a thread of the program's own.
- **BREAKING: only the library changes a `TraceSpanData`** (AGORA-2094). An SDK
  reads the record it is lent as before; other threads may be reading it too.
- `quic_server_set_retry_at`, `http3_server_set_header_ms` and
  `http3_server_set_ext_connect` may be called at any time, from any thread.
  `quic_server_steer` panics once the server runs.

### Added

- `tcp_conn_shutter` gives a `TcpShutter`, which shuts a connection from any
  thread while its owner uses and closes it; `quic_tp_copy` (AGORA-2094).

### Fixed

- **What `mcp_task_args` lends is read-only** (`stdlib/ext/mcp_tasks.nu`,
  AGORA-2094). Any number of threads read a task's arguments with no lock, yet
  `json_obj_set` was let through on them: a data race. The compiler refuses the
  change; `json_clone` what is to be changed.
- **Use after free: an HTTP/3 loop handed a datagram to one that was just being
  set up** (`quic_server_steer`, AGORA-2094), as a server with several loops
  on one address does while it starts.
- **Use after free: `netsim_connect` while another thread crashes the node it
  connects from** (AGORA-2094). It reports `NetClosed`.
- A hook that closed its connection raced with `server_drain`, which could shut
  a socket already freed, and `server_set_upgrade` and `server_set_stream`
  raced with every connection being served (AGORA-2094).
- Two threads that each opened a TLS listener raced on a table all listeners
  shared (AGORA-2094). A listener holds its certificates itself.
- `tcp_local_addr`, `tcp_local_port` and `tcp_set_nonblock_listener` could
  reach a descriptor that was somebody else's by then when another thread closed
  the listener, and `tcp_close_listener` hung while another thread was in
  `tcp_listener_pending` without a time limit (AGORA-2094).
- `thread_join` gave a failed join back with a plain store beside atomic ones
  (AGORA-2094).
- **Use after free: a signal after the listener given to
  `signal_install_shutdown` had gone** (AGORA-2094). The handler finds it
  stopped.
- **A leak in the library's own code**: an arm of a `??` that hands on a value
  whose type holds an `Arc` or a `Shared` kept what the arm itself owned for
  ever (AGORA-2094). `tcp_listener_sites` leaked a listener's certificates at
  each call.
- `tcp_listener_pending` answers -1 on the unikernel, too, for a listener that
  is closed while it waits (AGORA-2094).

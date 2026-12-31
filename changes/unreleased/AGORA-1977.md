### Fixed

- **`wasmbuilder --threads` builds again** (AGORA-1977). The runtime did not compile for wasm32 with threads: the per-thread stash of empty containers took in `<pthread.h>`, whose functions the runtime defines for that target itself. A thread's end gives its stash back there, too. Continuous integration compiles the four forms of the wasm runtime now.
- **`udp_close` wakes a thread that waits in a receive on the socket** (AGORA-2117). On Linux it slept on until a datagram came, on a descriptor that was closed. The receive now answers `NetClosed`.

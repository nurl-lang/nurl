### Added

- **`NURL_SAN=thread ./nurl.sh prog.nu`** builds a program with ThreadSanitizer (AGORA-1449): generated code (`nurlc --sanitize-thread`), the C runtime, and fibers, each known to TSan as a thread of its own. CI runs the scheduler, channel, lock, netpoller and TLS tests under it (`tools/tsan_gate.sh`), the weekly fuzz run every test with threads.

### Fixed

- **Threads that spawn their first fiber at the same time start one runtime** (AGORA-1515). Each could start its own over the other's: 3 in 100 runs of such a program hung, crashed or lost a fiber.
- **A thread that spawns while another stops the runtime gets one that runs** (AGORA-1515). The fiber could be queued just after the stop, in a run that was over: its join never returned, on one core at full load. On Windows, a connection shut down from a thread during the stop could close the poller's completion port that had just been opened.
- **A fiber runtime started again after `runtime_shutdown` sleeps and waits** (AGORA-1515). Every `sleep_ms` and socket wait in it returned at once. On Windows it could also hang: a wake still queued at the stop kept every later one from being sent.
- **A fiber that `runtime_shutdown` abandoned stays ended** (AGORA-1515). A channel send, a signal or a closed channel put it back to run in the next runtime, which had not counted it, so `runtime_run` returned with fibers still running; one that waited with a deadline was reached through freed memory. Such a wake goes to the next waiter now, and joining the fiber returns instead of waiting for good. A stop on the unikernel no longer ends detached threads, nor cuts a sleeping thread's sleep short.
- **`fiber_join` inside a fiber parks it** (AGORA-1515). It blocked the worker, so a fiber that joined another on the only worker waited for good.
- **`runtime_run` inside a fiber is a panic that says so**, and `runtime_shutdown` inside a fiber asks for the stop that `runtime_run` then finishes (AGORA-1515). The first hung; the second took the runtime down under the fiber that called it.
- **The library's shared tables (SHA-2, SHA-3, X25519, P-256, ML-KEM, CRC, base64) and the TLS session cache are read in order on ARM64** (AGORA-1515). Each kept its address in a global, whose accesses are relaxed, so a thread could see a table before what was written into it.
- **Output captured on two threads at once stays whole** (AGORA-1449). `nurl_print_buf_start` and `nurl_print_buf_stop` changed the capture buffer beside the print lock: text was lost, or written to stdout, or the program ended up "out of" capture frames.

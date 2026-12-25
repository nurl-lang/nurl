# Async runtime — stackful fibers, no function colouring

NURL ships an **M:N stackful-fiber runtime**: many lightweight fibers
multiplex onto a small pool of OS worker threads, with an I/O reactor
that parks a fiber on a socket and resumes it when the socket is ready.
The defining property is **no function colouring** — there is no
`async` keyword, no `await`, no split between sync and async functions.
Ordinary code runs unchanged inside a fiber; blocking I/O calls become
cooperative automatically when invoked from fiber context.

```nurl
$ `stdlib/std/async.nu`

@ main → i {
    ( runtime_init 0 )                  // 0 = worker count from NURL_WORKERS, default = cores
    ( spawn \ → v { ( nurl_print `hello from a fiber\n` ) } )
    ( runtime_run )                     // blocks until every fiber is done
    ^ 0
}
```

## 1. The model

- **Stackful.** Each fiber owns a real (mmap'd) stack, switched by
  swapping the callee-saved registers and `rsp` (see §5), so *any*
  function can yield beneath any call depth, with no compiler
  transformation and no state machine. The cost is address space per
  fiber: a 1 MiB reservation that becomes memory only as deep as the
  fiber goes (§5). Stacks do not move.
- **M:N.** `runtime_init workers` starts a pool of OS threads
  (`workers = 0` reads `$NURL_WORKERS`, defaulting to the core count).
  Fibers are scheduled onto whichever worker is free.
- **Work stealing.** Each worker keeps a run queue (mutex-protected
  FIFO); an idle worker steals the front half of a victim's queue.
- **Service order.** A worker runs fibers in the order they became
  runnable. Every push onto a run queue stamps the fiber from one
  clock; the worker takes the older of its own queue's head and the
  global queue's head, and a yield re-stamps the fiber behind
  everything that became runnable meanwhile. So a worker never runs a
  fiber while an older one waits in its queues: not a spawn ahead of
  an unparked fiber, not fresh I/O ahead of older I/O. A saturated
  worker would otherwise let new local work overtake fibers on the
  global queue, which raises tail latency.
  `compiler/tests/sched_ready_order.nu` checks the order.
- **Admission.** A fiber parked in an accept runs as soon as its
  listener is polled ready, ahead of everything queued: the netpoller
  hands it back to run now, the poll(2) reactor puts it at the head of
  the global queue with the oldest stamp, and the unikernel's
  socket layer wakes it to the head of the bare runtime's run queue.
  Accepting is how the connections waiting in the kernel's queue enter
  the service order (each one's fiber is stamped when it is spawned),
  and it is cheap: an accept and a spawn per connection. Queued at the
  tail like any woken fiber, the accept would wait a whole pass of the
  run queue, and work that became runnable meanwhile would go ahead of
  connections that arrived before it. With admission the accept waits at
  most one poll window: `compiler/tests/sched_accept_admission.nu` checks
  that a connection is accepted within half a pass of a 64-fiber queue,
  counted from its arrival in the listener's queue
  (`tcp_listener_pending`). The bound needs a busy worker to poll I/O
  itself, which the netpoller's workers do (Linux, macOS, FreeBSD,
  Windows). Where the reactor is a thread of its own (the `poll(2)`
  fallback), the wake waits for that thread's time slice first.
- **Netpoller (Linux, macOS, FreeBSD, Windows).** There is no reactor
  thread on these hosts: an IDLE
  WORKER becomes the I/O poller. It takes the poll lease and blocks in `epoll_wait` itself; a
  ready fiber resumes directly on that worker — no queue hop, no
  cross-thread wake chain, no core migration. That direct run is for
  an idle worker only: what a busy worker's poll wakes joins the
  queues' tails in event order. Surplus ready fibers are
  split: the oldest few stay on the poller's own local queue (warm
  cache, no wake), and anything beyond that bounded share is appended
  to the global FIFO as one pre-linked chain, which every worker
  drains in fair batches (`len / workers + 1` per grab, one lock
  acquisition). The split is what bounds tail latency: under
  saturation stealing never fires (it needs an empty thief queue), so
  an unbounded local haul would drain a 100-event burst at one core's
  speed. Workers also poll at every 16th dispatch, whatever is queued:
  ready I/O enters the service order when it is polled, so this bounds
  how long it waits unpolled. Sockets are registered once per fd lifetime
  (`EPOLLIN|EPOLLOUT|EPOLLET`, persistent); readiness edges that
  arrive while a fiber is busy are banked in per-fd ready bits, so
  under load the next wait consumes the bit and skips the park
  entirely. Deadlines live in a min-heap; an `eventfd` wakes a
  sleeping poller when a nearer deadline or new runnable work appears.
  The edge-triggered contract is safe because every stdlib wait runs
  only after the fd answered `EAGAIN` — a fresh readiness transition
  is always a fresh edge. Closing a socket routes through the
  netpoller (`nurl_close_sock`), which wakes any parked waiter and
  resets the per-fd slot before the fd number can be reused.
  The same design runs over three kernel queues. **macOS and FreeBSD:**
  `kqueue`, with `EVFILT_READ`/`EVFILT_WRITE` under `EV_CLEAR` as the
  edge trigger (a filter per direction, added the first time a wait
  asks for it) and an `EVFILT_USER` event as the wake. **Windows:**
  `ProcessSocketNotifications` (Windows 11 / Server 2022, build 20348
  and later) posts socket readiness to an I/O completion port with a
  persistent, edge-triggered registration — `EPOLLET` in Winsock's
  terms — and the idle poller blocks in `GetQueuedCompletionStatusEx`.
  A socket's slot is its handle value / 4; a close advances the slot's
  generation, which every notification carries, so one still queued
  for a closed socket never reaches the socket that reuses the handle
  value; and since an edge registration does not report a state that
  is already true, a socket's first registration is followed by one
  zero-timeout probe. A socket has at most one notification queued,
  and an edge raised while it waits to be dequeued is dropped, not
  added to its event mask: a dequeued notification
  vouches only for the directions it carries, so the slot marks the
  others blind, and the socket is asked about a blind direction before
  a fiber parks on it, or at once when one already is. A reader woken
  by IN notifications, whose writes never fill the send buffer, never
  asks. On an older Windows a socket wait from a fiber
  panics with that explanation; timers and channel parks still work.
- **Reactor (other POSIX).** NetBSD, DragonFly and any other host
  without one of those queues run a dedicated thread with the portable
  `poll(2)` loop plus a timer wheel: a fiber that would block registers
  the fd and parks; the reactor unparks it when the fd is ready or the
  timeout fires.

## 2. API surface (`stdlib/std/async.nu`)

| Function | Meaning |
|---|---|
| `runtime_init i workers → v` | start the pool (0 ⇒ `$NURL_WORKERS`, default one per CPU the process may use; at most 64). The first `spawn` does this when nothing has; a call while the pool runs does nothing |
| `runtime_worker_count → i` | the pool's worker threads; 0 while it does not run |
| `runtime_run → v` | block until the pending-fiber count reaches 0 or the runtime is stopped; inside a fiber it panics |
| `runtime_shutdown → v` | stop: wake the workers and join them, and abandon the fibers that have not ended; inside a fiber it asks for the stop, and `runtime_run` (or a thread's `fiber_join`) finishes it. The next `spawn` starts the runtime anew |
| `spawn ( @ v ) body → Fiber` | fire-and-forget fiber |
| `spawn_joinable ( @ v ) body → Fiber` | fiber whose completion can be awaited; a handle dropped unjoined detaches it |
| `fiber_join sink Fiber f → v` | wait until a joinable fiber finishes, or a stop abandons it; a fiber parks meanwhile, a thread blocks; takes the handle |
| `yield → v` | cooperative reschedule point |
| `fiber_current → ?Fiber` | the running fiber, `None` outside fiber context |
| `fiber_worker_id → i` | index of the worker executing this fiber, −1 outside a worker |
| `wait_readable i fd i timeout_ms → i` | park until fd is readable: 1 ready, 0 timeout, −1 outside a fiber; a negative timeout waits without a limit |
| `wait_writable i fd i timeout_ms → i` | the same for writable |

A ready answer is a hint: it may report an event that an earlier read has
already used, or one from the connection being set up. Wait only after a
read or write reported that it would block, and try again after the wait.

`Fiber` is a sealed, move-only handle: binding it to another name moves
it, and `fiber_join` takes it, so a fiber is joined at most once. The join
of a handle from `spawn` or `fiber_current`, which is not joinable, returns
at once. `sleep_ms` lives in `stdlib/std/time.nu`; inside a fiber it parks
the fiber instead of blocking the worker.

## 3. Async I/O

The socket operations of `stdlib/std/net.nu` look at the context they run
in. `tcp_accept`, `tcp_read_chunk`, `tcp_read_into`, `tcp_write_all` and
the rest park on a fiber until the socket is ready, and block on a thread.
So the HTTP request parser, response builder, router and middleware are
plain functions that work identically under `server_run_pool` (threads)
and `server_run_async` (fibers).

`tcp_accept_async`, `tcp_read_chunk_async` and `tcp_write_all_async` are
the fiber halves of these calls. Use them on a fiber only: on a thread they
do not wait. Where the call would block, `tcp_accept_async` returns
`NetAccept` and the other two `NetTimeout` at once.

**Channels are fiber-aware** (`stdlib/std/channel.nu`): `chan_send` /
`chan_recv` park the calling fiber on the channel's waiter list and
resume on the next send/recv; from a plain thread the same calls use the
per-channel condvar. One `Channel[A]` type serves both worlds.

**Pools are fiber-aware too** (`stdlib/std/pool.nu`): a checkout that
finds every resource lent parks the fiber with a deadline
(`nurl_fiber_park_with_mutex_ms`), and a returned resource wakes it with
`nurl_fiber_wake` — the two race for the wait entry under the reactor
lock, so a wake that loses to the deadline does nothing and the fiber
runs once. A thread on the same pool waits on its condvar.
`pool_new_tended` also probes a resource that has been idle for long before it
lends it, and drops one that is too old; `pool_drain` closes the pool and waits
for the lent ones, for a program that ends.

**`server_run_async`** (`stdlib/ext/http_server.nu`) drives the HTTP
server on fibers: one accept fiber per worker (`server_set_acceptors`
sets another number) and one fiber per connection. Call `runtime_init`
first: a pool that is not running has no workers to count, and the server
gets one accept fiber. It returns when the
listener is closed and every connection has ended. Keep-alive, the
request-line timeout and the DoS limits are the same code
(`__serve_accepted`) under `server_run`, `server_run_pool` and
`server_run_async`.

**TLS on fibers.** A TLS read or write that would block parks the fiber,
and the worker moves to another connection. The handshake runs on the
connection's own fiber, not on the accept fiber, so handshakes overlap,
and a failed one, such as a plain-TCP probe of a TLS port, ends that
connection only. A server with its own accept loop gets the same with
`tcp_accept_transport`, which accepts without a handshake, and
`tcp_conn_complete_tls` on the connection's fiber.

**Outbound connects park too.** On a fiber `tcp_connect` (and what is built
on it: `tcp_connect_tls*`, the psql, redis and HTTP clients) connects a
non-blocking socket and parks for writability. `getaddrinfo` resolves a
name on a small resolver thread pool (`stdlib/runtime_ffi.c` §18-r)
while the fiber parks on the job's completion signal (an eventfd, a pipe,
or on Windows a self-connected loopback UDP socket, because `WSAPoll` waits
on sockets only). `tcp_connect_timeout` puts one deadline over both.

`packages/http` exposes this as **`http_app_async a n`**: a fiber per
connection and `n` worker threads. `0` means one per CPU the *process* may
use (`sys_available_parallelism`): the affinity mask (`taskset`, cpusets)
capped by the container's cgroup CPU quota, not the machine's CPU count.

## 4. Semantics worth knowing

- **`runtime_run` waits for pending = 0.** Every `spawn` bumps a pending
  count; every completed fiber decrements it. A server's accept fiber
  keeps the count non-zero, so `runtime_run` does not return while it
  accepts. `server_stop` closes the listener and `runtime_shutdown` stops
  the runtime; `server_drain s deadline_ms` stops gracefully: it also
  closes idle keep-alive connections, whose fibers would otherwise wait out
  the idle timeout, and bounds the wait for requests in flight.
- **A stop ends its fibers for good.** `runtime_shutdown` abandons a fiber
  that has not ended where it stands, and nothing runs it again: a channel
  send, a signal or a deadline passes it by and goes to the next waiter, a
  join of it returns, and a runtime started later neither runs it nor waits
  for it. What its frames own is not released.
- **Spawn is not a thread.** The closure runs on some worker's fiber; a
  CPU-bound fiber that never yields occupies its worker until it does.
  `yield` inside long computations keeps latency flat.
- **Crossing fibers follows the same ownership rules as threads.** A
  `spawn` closure moves its owned captures (naming one again is an error)
  and takes its own share of each `Channel` / `Mutex` / `Arc` / `Locked` /
  `RwLocked` / `Atomic` ([`MEMORY.md` §6.2](MEMORY.md)). A `: ~`
  by-reference capture may not reach it ([`MEMORY.md` §2.3](MEMORY.md)).
  State fibers change lives in a `( Locked T )`, an `( RwLocked T )` or an
  `Atomic`, or goes through a `Channel`; an `Arc` shares a value nobody
  changes ([`MEMORY.md` §6.5](MEMORY.md)).
- **A value can follow a fiber.** A `( FiberLocal T )` (`stdlib/std/fiber_local.nu`)
  has one value per fiber, and one per thread outside fibers; a fiber or
  thread starts with a copy of its starter's. `fiber_local_with` sets it for the
  length of a closure and puts the old value back on every way out, a panic
  included. The current trace (`stdlib/std/trace.nu`) is one. The values
  belong to the fiber, so a switch does not move them; a program that
  makes no `FiberLocal` allocates nothing for them.
- **A fiber that waits parks; its worker runs on.** Every blocking wait
  in `std/thread.nu` and `std/channel.nu` — a `Cond`, so a `Locked`
  whose value another fiber has checked out (`locked_take`),
  `locked_await`, `sem_acquire`; `chan_recv`; `pool_get` — parks the
  waiting fiber and lets its worker run the others, the one it waits
  for included; on a thread it sleeps the thread. Fibers and threads
  may share each of them.
  A `Mutex` itself is still the OS mutex: hold it for a few
  instructions, never across I/O or a sleep — `locked_take` /
  `locked_restore` are the way to keep a value across a park.

## 5. Platform support

Fibers need pthreads, `mmap`, and a stackful context switch. The switch
has two backends:

- **`stdlib/runtime_ctx.c`** — NURL's own inline-assembly switch on all three
  64-bit ISAs (`x86_64` SysV, `AArch64` AAPCS64, and `RISC-V64` LP64D), and
  on x64 Windows (the Microsoft x64 ABI: `rdi`, `rsi` and `xmm6`–`xmm15`
  callee-saved too, and the TIB's stack bounds switched per fiber, since the
  CRT's `longjmp` — every panic — unwinds against them). It
  depends on the instruction set alone, so it needs no libc support at
  all (including musl, macOS ARM64 where Apple's `ucontext` is broken, and
  freestanding unikernels), and it does not pay `swapcontext`'s `sigprocmask`
  syscall on every switch.
- **`ucontext`** (`getcontext`/`makecontext`/`swapcontext`) — fallback on
  other POSIX architectures whose libcs ship a working one.

| Platform | Fibers |
|---|---|
| Linux x86_64 / arm64 / riscv64 (glibc **or musl**) | ✔ own asm switch (`runtime_ctx.c`) |
| macOS x86_64 / arm64 | ✔ own asm switch (`runtime_ctx.c`) |
| FreeBSD / NetBSD / DragonFly (x86_64 / arm64) | ✔ own asm switch (`runtime_ctx.c`, `ucontext` fallback on other ISAs) |
| Unikernel (x86_64 / arm64 / riscv64) | ✔ own asm switch (`runtime_bare.c`) |
| Windows x64 (MSVC-target clang and MinGW) | ✔ own asm switch (`runtime_ctx.c`), `VirtualAlloc` stacks |
| WASI with threads (`wasmbuilder --threads`) | each fiber is a thread of its own; socket calls block that thread |
| WASI without threads, Windows arm64 | stubbed |

**What "stubbed" means.** With no backend `spawn` returns a null handle and
*the closure never runs at all*. A program that spawns work and prints the
result gets zeros and exit 0: a silent wrong answer, not a slower right
one. Treat a stubbed platform as "no async", not as "async without
concurrency".

**A spawn that fails stops the program.** `spawn` returns a `Fiber`, not a
`Result`, so when the runtime cannot allocate a fiber's stack it aborts, as
it does when `malloc` fails:

```text
nurl: cannot create a fiber — out of memory for its stack (or the stack could not be protected)
```

On a unikernel the message ends in the number of live fibers, `(11 live)`,
and a fiber's stack is a fixed 64 KiB. On a hosted platform a
stack reserves **1 MiB of address space** (4 MiB in a `NURL_SAN=1` build,
whose frames are several times larger) and becomes memory only as deep
as the fiber goes: an idle fiber costs a few KiB of RSS on Linux and
macOS, and about 20 KiB of commit charge on Windows, where the stack
grows a page at a time through a guard page as a thread's does. A fiber
that goes past the reservation faults on the guard page below it. Frames
are larger at `-O0` than at `-O2`, so the same program recurses less deep
there. A recycled stack keeps at most its
top 64 KiB as memory. Budget the RSS your fibers' deepest calls reach
when sizing a machine; the address space is free on 64-bit.

## Operational caveats

- **A wait on a fiber leaves the socket non-blocking.** Once a fiber has
  accepted, read or written on a `TcpListener` / `TcpConn`, or a `*_async`
  call has run on it, the socket has `O_NONBLOCK` set. A call on the same
  handle from a thread then returns `NetTimeout` where it would block. Use
  the handle from fibers only, or set the mode back with
  `tcp_set_nonblock_listener l 0` / `tcp_set_nonblock_conn c 0`.

### Implementation notes (runtime maintainers)

- **Thread-local reads must stay un-inlined under LTO.** Any `runtime_ffi.c` §24 function
  that reads `nurl__tls_worker` carries `__attribute__((noinline))`:
  cross-TU inlining of a `__thread` access under `clang -O2 -flto` lowers the
  segment-register-relative load incorrectly, returning a stale/NULL worker
  pointer (symptom: `nurl_fiber_current` returns 0 inside a resumed fiber, so
  fiber-aware `tcp_accept` falls through to the blocking path and surfaces
  `NetTimeout`). A new TLS-reading runtime entry point must be annotated the
  same way.
- **The spin-then-park window is learned per fiber.**
  `nurl__reactor_wait` may probe the fd before paying a park
  (`nurl__spin_ready`). Each fiber keeps an estimate of how long its I/O
  waits take — every wait counts, a spin that caught the fd and a park
  alike — and spins only while that estimate is below the cap, for twice
  the estimate plus a margin (the whole cap before it has one). A
  peer that sends its next request at once answers within the window
  and skips the park, while a client with think time, an idle keep-alive
  connection or a listener stops being spun on after a wait or two. The cap is
  `NURL_SPIN_US` (µs; 0 = never spin), else 100 µs, else 0 under a
  cgroup CPU quota or with one usable CPU; and only a runtime with at
  most 4 live fibers spins at all, so a loaded server does not burn
  cores.
- **Park-vs-unpark ordering.** `nurl__reactor_wait` fills the wait
  entry but does not publish it; the worker loop hands it to
  `nurl__reactor_activate` only after the parking fiber's context
  switch completes, so an unpark cannot fire before the context is
  fully saved. On Linux the activation IS the point the entry becomes
  matchable (chain insert / ready-bit consume under the netpoller
  lock); on the poll(2) backend it flips the entry's `active` flag.
  Channel-coordinated parks use the symmetric `pending_unlock`
  deferral.
- **The netpoller's edge-triggered contract.** A wait may only follow
  an `EAGAIN` (or a short write) on that fd — that is what makes a
  banked ready bit trustworthy and a missed edge impossible. Every
  `stdlib` async wrapper already has this shape (try, then wait);
  a new wrapper must keep it. The reverse order (wait first, then
  read) can hang under `EPOLLET`: data still in the buffer delivers
  no new edge.

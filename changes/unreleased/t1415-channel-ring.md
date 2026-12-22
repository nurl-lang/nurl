### Performance

- **Receiving from a channel costs the same however long its queue is**
  (AGORA-1415). A receive moved every message behind the one it took. The
  queue is now a Deque, a ring buffer: draining 160 000 queued messages takes
  2 ms instead of 2 s, and closing a channel no longer costs more for each
  fiber parked on it.
- **A Deque is two to five times faster** (AGORA-1415). It finds a slot
  without a division, grows where it stands and allocates no buffer before its
  first element.
- **Threads and channels cost a program that does not use them less to
  compile** (AGORA-1415). A marker impl (`% Sync Channel {}`) no longer counts
  as a use of the type it marks, and the functions behind a `select` compile
  only for a program that has one. An unused `std/channel` costs half of what
  it did.

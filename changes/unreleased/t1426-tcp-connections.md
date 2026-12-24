### Fixed

- **The NURL TCP stack does not open two connections with one four-tuple**
  (AGORA-1426). Its local ports start over after 16 384 connections, and one
  still in use was given out again: both connections then got the first one's
  segments. `tstack_connect` takes the next port that is free for that peer, and
  answers -1 when the caller names one that is not.
- **`tstack_accept` does not offer a connection that has ended**
  (AGORA-1426). One that was reset before anybody accepted it stayed in its
  listener's line by its slot number, held a place there, and once the slot was
  taken again `accept` gave out that other connection, a different peer's or
  another listener's.

### Performance

- **What a frame costs the NURL TCP stack does not grow with its connections**
  (AGORA-1426), in a unikernel as in `net_sim`. A segment looked for its connection in the
  whole table, and every turn of the event loop asked each connection for its
  timers, some 450 instructions for each that was idle. Now a map finds the
  connection and a heap holds the deadlines. A request and its answer with 1 600
  connections open take 17 900 instructions instead of 1.49 million, 17 800
  instead of 18 000 with one.

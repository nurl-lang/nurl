### Performance

- **A router with many routes finds the right one faster** (AGORA-1426). Each
  request matched its path against every route a byte at a time. A route whose
  fixed start is not the path's is passed over now with one comparison: a request
  to the last of 100 routes takes 9 200 instructions to dispatch instead of
  91 500. The order still decides, the first route that matches serves.
- **Fibers waiting for a resource of a `Pool` leave its line in constant time**
  (AGORA-1426), where each looked for itself among all that waited. With 20 000
  waiting for two resources the user time of a run falls from 0.16 to 0.05 s.
- **A distributed channel hands out a message in constant time** (AGORA-1426),
  where each one taken moved all that waited behind it. 160 000 messages queued
  and taken: 5.5 s before, 0.03 s now. The server finds a channel by hash.

### Added

- **formal: phase-B model of `Deque` (B15, `formal/B/Deque.lean`)**. The model is `stdlib/std/deque.nu`'s ring buffer on the provenance heap, as a refinement of a list: element `i` sits in slot `(head + i) % cap` of the live buffer. On a represented deque every operation succeeds and represents the list it means. Proven:
  - `deque_push_back` / `deque_push_front` give `es ++ [x]` / `x :: es` and never write over a live element (`B.DQ.ring_inj`, `B.DQ.pushBack_ok`, `B.DQ.pushFront_ok`).
  - `__dq_ensure`'s growth copies every element once, in order, and frees the old block after the last copy (`B.DQ.ensure_ok`).
  - `deque_pop_front`, `deque_pop_back` and `deque_get` answer the list's head, last element and `es[idx]?` (`B.DQ.popFront_ok`, `B.DQ.popBack_ok`, `B.DQ.get_ok`).
  - `Deque_clone` stopped after any `k` copies, as a panic in an element's `_clone` stops it (AGORA-1083), is a deque of exactly those duplicates in a block of its own (`B.DQ.clone_prefix`).

  The release of the elements (`__dq_release`, `deque_clear`) is not in the model yet.

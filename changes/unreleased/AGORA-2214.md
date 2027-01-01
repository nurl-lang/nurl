### Fixed

- **A sanitized program that ends while fibers wait reports no leak for what they hold**
  (AGORA-2214). A server that has answered its last request ends with `nurl_exit`, and its
  loops are parked then. LeakSanitizer was told of a fiber's frames only when the runtime was
  stopped, so `NURL_SAN=1` called what they held lost: 262 KB in `nproxy` with HTTP/3. It is
  told at every end of the program now, and what a fiber that has ended lost is still reported.
  Only builds with AddressSanitizer change.

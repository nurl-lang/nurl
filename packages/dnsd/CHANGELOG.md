# Changelog

## [0.1.0] — 2026-12-23

Requires NURL 0.106.0 (`stdlib/net/dnswire.nu`).

- The engine's first part: it reads a request's header, question and EDNS
  record and answers FORMERR, NOTIMP, BADVERS or REFUSED. It holds no zone.
- `src/engine.nu`, the engine as a program of its own (requests in hex on
  standard input), with a certificate: no memory it does not own is read or
  written, everything allocated is released, and no input stops it with an
  error.

# Changelog

## [0.2.0] — 2026-12-23

- Zone files (RFC 1035 §5): `$ORIGIN`, `$TTL`, 25 record types in their text
  form and any type by RFC 3597. A zone that is not good is refused with its
  line and the reason.
- The engine answers for the names and types its zones hold, with compressed
  names and truncation. What a zone does not hold, aliases, wildcards and
  referrals get SERVFAIL.
- `src/engine.nu` takes its zones as arguments, so its certificate says that it
  reads its command line and files.
- `tests/zone_test.py` and `tests/fuzz.py`.

## [0.1.0] — 2026-12-23

Requires NURL 0.106.0 (`stdlib/net/dnswire.nu`).

- The engine's first part: it reads a request's header, question and EDNS
  record and answers FORMERR, NOTIMP, BADVERS or REFUSED. It holds no zone.
- `src/engine.nu`, the engine as a program of its own (requests in hex on
  standard input), with a certificate: no memory it does not own is read or
  written, everything allocated is released, and no input stops it with an
  error.

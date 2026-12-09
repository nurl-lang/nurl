### Changed

- **`nurl_str_to_int` means one thing on every target** (AGORA-1170; `stdlib/core/string.nu`). It was libc's `atoll`, whose result ISO C leaves undefined for a value outside i64's range. In practice glibc, musl and the Windows CRT saturated, and the unikernel's nolibc wrapped. It ran on text off the network: a `Content-Length` and an HTTP status (`ext/http_pure.nu`), a cookie's `Max-Age` (`ext/cookies.nu`), a JSON number (`ext/json.nu`).
  - It is NURL code now: white space skipped, an optional sign, then the decimal digits up to the first byte that is not one, and 0 when there are none.
  - A value out of range saturates to the nearer end of i64, which is what glibc answered. Only the unikernel's answer changes: wrapping becomes saturating.
  - Nothing to migrate: no in-repo caller relied on wrapping.

### Added

- **formal B10: `nurl_str_to_int` is proved, no longer assumed** (AGORA-1170; `formal/B/StrToInt.lean`, `formal/B/Summaries.lean`). The model is its code, read for read: `B.wsScan`, the sign, and `B.digScan`.
  - `B.strToIntM_ok`: for a text in a live block it does not go wrong. Every scan stops at or before the text's NUL.
  - `B.nurl_str_to_int_refines`: it refines `(.letv x (.expr .any) rest)`.

  `formal/B/SUMMARIES.md` now has 44 proved rows and 4 assumed: `thread_spawn_owned`, `thread_join` and the two allocation counters.

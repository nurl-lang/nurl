### Fixed

- **A program with fibers built with `NURL_SAN=thread` could die in ThreadSanitizer
  itself** (AGORA-1961): "DEADLYSIGNAL" a few times in a thousand runs, where a fiber
  that parked on a channel or a condition variable was woken at once by another
  worker. The program had no fault, and a build without the sanitizer is as it was.

### Fixed

- **nurl-cert 0.33.1 proves programs that hand a `Vec` on to a function that
  grows it under another name, or to one it assumes** (AGORA-2103): it refused
  them where nurlc's summary says only that an element's buffer may move.

### Added

- **nurl-cert translates a slice literal of numbers, `[i | 3 4 5 ]`, read an element at a time** (AGORA-1187).
  - nurlc allocates the literal's buffer, and its binding owns it. The buffer is released where the binding's scope ends, on every way out of the scope.
  - In A2 that is an owned buffer of numbers, `.vec .int`. It is made by `.new` and a push of each element, then moved into the binding. An element read is `.at`, bounds-checked as nurlc checks it (`nurl_panic_index`).
  - C.Elab builds the same term (`sliceLits`), so such a program's term is the kernel's own (`Cert.elab`).
  - `examples/gameoflife.nu` is now proved in full: 4 of 4 functions, where before its `main` was unsupported (`type %{ i64*, i64 }`).
  - Still left out, with the type untranslated:
    - a literal or its binding handed to a call, returned, changed, or read any way but one element at a time into a number;
    - a slice literal of anything but numbers (`[Point | …]`).

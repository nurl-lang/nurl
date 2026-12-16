### Added

- **nurl-cert translates a slice literal of structs of numbers, and a `foreach` over a slice literal** (AGORA-1187).
  - The binding owns a buffer of the structs' pairs, for example `.vec (.prod .int .int)`. Each element, a struct literal, is pushed in order. The loop lends each element through a view of the buffer (`.sat`), as a loop over a `Vec` does.
  - C.Elab builds the same term (`sliceElTy`, `sliceLits`, `goEach`).
  - `examples/slice_test.nu` is now proved in full: 2 of 2 functions.
  - Still left out: a slice literal of structs that hold anything but numbers (a `String`, a `Vec`, a view).

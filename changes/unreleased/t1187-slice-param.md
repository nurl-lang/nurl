### Added

- **nurl-cert translates a slice parameter of numbers that the function only reads** (AGORA-1187), for example `@ total [i src → i`.
  - Reading its length (`. src length`) or an element into a number (`. src k`) makes it a view, `.slice .int`.
  - An element read is `.sat`, bounds-checked as nurlc checks it.
  - A slice literal's binding handed to such a parameter is viewed, as owned text handed to a view parameter is. A slice literal's own length is its buffer's (`.len`).
  - C.Elab builds the same term (`sliceParamOkB`, `sliceArgOk`, `viewParamB`).
  - `examples/test_05_closures_and_capture.nu`'s `map_i` now translates.
  - Still left out: a slice parameter handed on to another call, kept, or changed, and a slice of anything but numbers.

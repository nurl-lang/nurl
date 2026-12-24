### Fixed

- **The compiler built as a wasm module checks ownership as the native one
  does** (AGORA-1736). It read a function's rows with the step of a 32-bit
  pointer where they are written 8 bytes apart, judged statements by other
  statements' rows and refused correct programs: everything that imports
  `stdlib/std/tls.nu`, `arc_basic.nu`, `btree_basic.nu` and others of the
  compiler's own tests.

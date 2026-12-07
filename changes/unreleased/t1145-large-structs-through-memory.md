### Performance

- **A large struct passed by value goes through memory** (AGORA-1145).
  nurlc wrote a struct argument as an LLVM first-class aggregate, `%T %v`,
  so the optimiser rebuilt each one a field at a time and instruction
  selection took it apart again. For nurllama's 300-field model state, one
  loader function took 27 s of a 72 s link. A struct of 64 or more scalar
  leaves is now passed `ptr byval(%T)`, as clang passes one. The callee still
  gets its own copy, made at the call, so the value semantics do not change.
  Only the program's own functions (`@__nurl_fn.<name>`) and the helpers
  the module defines for itself (below), called directly, are rewritten. A struct holding an over-aligned vector (a `v256` field)
  keeps its vector ABI. Everything that can be reached from outside the
  module keeps the platform's aggregate ABI: calls to C (declared)
  functions, exported (`&`, `--keep`) and `dllexport` functions, the memory
  model's copy and drop helpers, any function whose address is taken, and
  every function of a module without `main` (a library linked on its own).
  A helper the module defines for itself (`linkonce_odr`, such as a struct's
  clone) is rewritten under its own name, `NAME.bv`, so another module's
  copy of it never meets the rewritten one at link time.
  Measured on nurllama with `clang -O2`: 61.6 s / 3.14 GB → 50.8 s /
  1.79 GB. nurlc's own front end pays about 37 MB of peak RSS while it writes
  the rewritten module (202 → 239 MB on nurllama). The module it was made
  from is released before the rewritten one is emitted. A program with no
  large struct is unchanged, byte for byte.

### Added

- **`tools/cuda_stubs_check.sh`** (AGORA-1145), a build step. Every CUDA
  driver and NVRTC function a package declares must have a fallback in
  `stdlib/cuda_stubs.c` / `stdlib/nvrtc_stubs.c`. A missing one only showed
  up as a link failure on a machine without CUDA (`cuMemcpyPeer`,
  `cuCtxGetCurrent`, `cuDevicePrimaryCtxGetState` were missing; they are
  added).

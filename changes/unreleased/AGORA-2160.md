### Fixed

- **A program with a looping `simd` function over slices is a valid module to an older LLVM, too** (AGORA-2160). That all of a slice can be read is said through the runtime (`nurl_readable`), whose compiler says it as it can. In the module itself, a length known at run time was refused by the verifier of LLVM 18. The code is the same with the bundled zig and with clang 22 or later.

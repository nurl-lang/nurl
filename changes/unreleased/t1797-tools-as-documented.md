### Fixed

- **nurlfmt: a trait or an impl after a declaration that ends in a word keeps its form** (AGORA-1797). After ``& `c` @ getpid → i`` a `% Sub { … }` was taken for a `%Trait` type and became `%Sub { … }`, without its empty line.
- **`nurlpkg build` and `nurlpkg install` use `$NURL_CC`** (AGORA-1797), as `test` and `bench` do.
- **Playground: a native build links only what a NURL program can call** (AGORA-1797). It asked for libcurl, OpenSSL, libpq and zlib, which nothing uses, so on a machine without their development packages every build failed. The image no longer builds a static libcurl for Windows.
- The Kubernetes example `unikernel/k8s/server.nu` compiles, and says at once that it serves; the QEMU gates build and ask it (AGORA-1797).

### Removed

- `buildwasm.sh` and `wasmnurl.sh` (AGORA-1797). They could not work: the server answers JSON, not the binary they asked for, and the compiler's source is larger than the body it takes. *Migration:* packages/wasmbuilder compiles a program, the compiler too, to WebAssembly on your machine, and packages/nwasm runs it. Whoever had a `nurlc.wasm` and used it for native programs runs it on nwasm the same way (it writes LLVM IR) and links that IR with `clang -O2 out.ll stdlib/runtime.o -o prog -lm -lpthread -ldl`, which is what the script did.

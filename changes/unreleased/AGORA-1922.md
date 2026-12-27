### Fixed

- **A failed `nurl.bat` or installer on Windows could answer exit code 0** (AGORA-1922): `exit /b 1` in a nested block loses its code under `cmd /c`, which is how `nurlpkg` and other programs start a batch file. The error was printed and the caller went on: a missing canvas, CUDA or loader piece, `--emit-asm`, no compiler to link with, a certified module clang could not compile, a prefix the installer could not write to. No batch file has such an exit now, and a test holds that.

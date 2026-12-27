### Added

- **`NURL_EXTRA_OBJS` on Windows** (AGORA-1836): `nurl.bat` links the object and library files it names, and passes on the flags in it (`-lgdi32`), as `nurl.sh` does. A file that does not exist is an error by its name. docs/BUILDING.md has how to call C functions of your own.

### Fixed

- **The error for an FFI library the toolchain does not have says what helps** (AGORA-1836). It said to install `lib<name>-dev` and run `build.sh`, for every name and on Windows too. It names the package for the libraries `build.sh` looks for, says where Windows has none, and for any other name how to link your own C code: declare it under `c` and give the object in `NURL_EXTRA_OBJS`.

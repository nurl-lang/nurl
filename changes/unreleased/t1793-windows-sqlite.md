### Added

- **`env_exe_path`, the file of the running program** (AGORA-1825), on Linux,
  Windows, macOS and FreeBSD. `agora`, `anomaly`, `recon-kit` and `whisper`
  read `/proc/self/exe`, which only Linux has: elsewhere the pages and weights
  installed with them were not found.
- **A program that uses SQLite builds on Windows** (AGORA-1793), and with it
  the packages `agora`, `anomaly` and `registry` install. `stdlib/ext/sqlite.nu`
  is linked against the SQLite that is part of Windows (`winsqlite3.dll`), by
  the bundled zig and by clang; there is nothing to install.
- **`nurl_code_open`, the way back from `nurl_code_seal`** (AGORA-1788): a page
  of generated code is writable again and not executable. Where there are no
  such pages it says so, as the other `nurl_code_*` functions do. `nwasm`
  links on Windows with it.

### Fixed

- **`nurlpkg build --out C:\dir\name` writes there.** On Windows only a path
  with a leading `/` counted as absolute, and any other was put behind the
  package's directory, which failed.

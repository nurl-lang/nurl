### Fixed

- **Windows programs see their argv, environment and file names as UTF-8**
  (AGORA-1135). A Windows process speaks its ANSI code page (cp1252 on most
  western machines) through every narrow API: argv, `getenv`, `fopen`,
  `CreateFileA`, `FindFirstFileA`. NURL strings are UTF-8, so
  `ncode -p "äiti"` handed the program the byte 0xE4 for ä. A path with a
  non-ASCII character was not found, and `file_map`, which converts its
  path as UTF-8, disagreed with the rest of the file layer. The runtime
  object now carries an application manifest whose `activeCodePage` is
  UTF-8. Every image links that object, so each one is affected:
  `nurl.bat` with clang and with the bundled zig, the Linux-hosted mingw-w64
  cross link, and the toolchain's own `nurlc`, `nurlpkg` and `nurlfmt`.
  The manifest is written as resource sections in the runtime's own
  source, so no resource compiler and no link-line change is needed. It
  needs Windows 10 version 1903 or later; an older Windows keeps the ANSI
  code page. `tools/tests/test_windows_process.py` passes a non-ASCII
  argument, environment value, file and directory through the wide Windows
  APIs to a program built on each ABI.

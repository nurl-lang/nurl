### Performance

- **The Windows and FreeBSD archives' `nurlc` is optimised by a profile of its
  own work** (AGORA-2092), as the Linux ones' is. On Windows it takes 13 % less
  time to compile `nurlc.nu` and 6 to 10 % less on other programs, with the same
  output and the same memory. `tools/profile-nurlc.sh --install` does it for a
  compiler built from source, on Windows too.

### Fixed

- The `.sha256` file of the Windows archive ends in a plain newline, so
  `sha256sum -c` takes it (AGORA-2092).

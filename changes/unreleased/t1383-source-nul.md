### Fixed

- **A NUL byte in a source file is refused at its line and column**
  (AGORA-1383). nurlc read a source as a C string, so everything after a NUL
  was dropped without a word and the rest of the file was never checked.
  The source is now read whole by `nurl_read_source` /
  `nurl_read_source_stdin` (stdlib/std/source.nu), for a file, an imported
  file and `--stdin`, and a NUL is an error where it stands.

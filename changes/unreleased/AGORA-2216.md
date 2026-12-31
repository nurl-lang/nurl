### Fixed

- **`fs_link` of a symlink names the symlink on macOS, too** (std/fs, AGORA-2216). The
  system's `link` follows it there, and the new name was one of the file it leads to.

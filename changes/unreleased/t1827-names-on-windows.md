### Fixed

- **The names in a tar archive and a package's assets are judged by
  `path_rel_ok`** like every other path a program is sent, with both
  separators and drive letters, on every platform. On Windows `tar_unpack`
  also refuses a name the system would change (`TarUnsafePath`).
- **A file on Windows goes by its own name** (AGORA-1827). `path_canonical`
  and `path_within` follow links there and write short names out,
  `fs_lstat` knows a link, and `dir_remove_all` removes the link itself.
  `symlink` looks at a relative target from the directory the link lies in, so a
  link to a directory is made as one whatever the working directory is.

### Added

- **`path_name_within root p`** (`stdlib/std/path.nu`): the name of `p` from
  `root` on, or none when `p` is not inside it.

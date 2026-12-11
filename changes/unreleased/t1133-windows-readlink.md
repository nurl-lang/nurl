### Fixed

- **`fs_readlink` reads links on Windows, so a second `nurlpkg install`
  accepts the path dependencies it linked itself** (AGORA-1133). The
  runtime's Windows `readlink` was a stub that always failed with ENOSYS.
  As a result, `nurlpkg install` took every `deps/<name>` link it had made
  for "not a link" on the next run, refused each path dependency and
  exited 1. `readlink` now opens the link itself and reads its reparse
  data: the target of a symbolic link, or of a junction, in the code page
  `symlink` writes. Like POSIX it writes no NUL, truncates at the buffer
  size, and answers EINVAL for anything that is not a link. Then a
  second fault showed: nurlpkg's join of a link's target onto its
  directory took only a leading `/` for absolute. So the drive path a
  Windows link holds (`C:\…\app/../lib`) was joined under the directory
  and never matched. It now asks `path_is_absolute`. `fs_advanced`'s
  symlink round trip runs on Windows as everywhere else (its
  Windows-only golden, which recorded the stub's error, is gone), and
  `tools/tests/test_windows_process.py` installs a path dependency twice.

### Added

- **`pfile_open` reads past the page cache with `PFILE_READ_DIRECT`**
  (AGORA-1429): O_DIRECT where the platform and the file system have it, an
  ordinary read-only handle where not. Offset, length and address are
  multiples of `PFILE_DIRECT_ALIGN`. Reading 12 GB in 1.1 MB ranges scattered
  over a file larger than memory: 2.2 GB/s and 5.5 s of CPU through a
  mapping with read-ahead hints, 2.5 GB/s and 1.6 s directly.
- **`file_map_stat path` maps a file and says what it was** (std/mmap,
  AGORA-1429): the `FileStat` is asked of the handle the bytes are mapped
  from, so it is about them, whatever the path names a moment later.
  `file_map` no longer waits for a writer when the path is a pipe.

### Fixed

- **`sys_mem_available` counts the control group's limit on Linux**
  (AGORA-1429): in a container or a `systemd-run -p MemoryMax=` scope it
  answered with the whole machine's free memory, and a program that sized a
  buffer by it was killed. It is now the least of MemAvailable and what
  every group the process is in (cgroup v1 or v2, up to the root, wherever
  mountinfo says it is mounted) has left, file cache counted as free.
- **Windows: `fs_stat`, `fs_lstat`, `fs_fstat` and `pfile_stat` give the
  size of a file of 2 GB and more** (AGORA-1429). The C runtime's plain
  `struct stat` holds 32 bits of it: a 5 GB file was 1 GB, or an error.
  Every field now comes from one open handle: `ino` and `dev` are the file's
  index and its volume, no longer 0 and a drive number, `nlink` counts its
  links, the times have their fraction of a second, and `rdev` is 0. A path
  that cannot be opened is an error, not a record with fields missing.

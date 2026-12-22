### Added

- **`pfile_open` reads past the page cache with `PFILE_READ_DIRECT`**
  (AGORA-1429): O_DIRECT where the platform and the file system have it, an
  ordinary read-only handle where not. Offset, length and address are
  multiples of `PFILE_DIRECT_ALIGN`. Reading 12 GB in 1.1 MB ranges scattered
  over a file larger than memory: 2.2 GB/s and 5.5 s of CPU through a
  mapping with read-ahead hints, 2.5 GB/s and 1.6 s directly.
- **`file_map_of f` maps a file that is already open** (std/mmap,
  AGORA-1429): what was learned from the handle (`pfile_stat`, a lock) is
  about the bytes mapped, whatever the path names by then.

### Fixed

- **`sys_mem_available` counts the control group's limit on Linux**
  (AGORA-1429): in a container or a `systemd-run -p MemoryMax=` scope it
  answered with the whole machine's free memory, and a program that sized a
  buffer by it was killed. It is now the least of MemAvailable and what
  every group the process is in (cgroup v1 or v2, up to the root) has left,
  file cache counted as free.

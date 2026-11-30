### Fixed

- **`nurl-cert certify` replaces its bundle whole** (AGORA-1089).
  certify used to delete the old bundle's files, then write the new
  ones. A run that stopped in between (nurlc refused, Lean missing, a
  full disk, a kill) left `--out` with neither bundle.
  - It now writes the new bundle into `<out>.new`. Once the manifest is
    written, the last file certify writes, it renames the old bundle to
    `<out>.old`, the new one to `<out>`, and removes the old.
  - A run that stops early leaves the previous bundle untouched, and so
    does one whose manifest write failed or whose Lean could not start.
    A `<out>.old` left with no `<out>` beside it is put back by the next
    certify. Between the two renames `--out` is briefly absent.
  - One certify per bundle at a time: a run holds an exclusive lock on
    `<out>.lock` (released by the kernel when the process ends, killed
    or not), and a second run on the same `--out` stops at once. The
    `<out>.lock` file stays beside the bundle. The nurlc and Lean a run
    starts do not inherit the lock, so a killed certify's children never
    keep the next run out. `--out`'s missing parent directories are made
    before the lock is taken, as before.
  - Certify replaces or removes `--out`, `<out>.new` and `<out>.old`
    only when they hold nothing but bundle files; otherwise it stops
    with an error naming the first other file. Move such a file out, or
    point `--out` at a directory of its own.
- **`std/pfile`: `pfile_open`'s descriptor is not inherited by child
  processes** (AGORA-1089). It is opened close-on-exec (`O_CLOEXEC`;
  `_O_NOINHERIT` on Windows). Before, a process started while a `PFile`
  was open (std/process) kept the file open, and with it a lock taken
  with `pfile_try_lock`, until the child exited, even after the parent
  had died. `posix_const` answers `O_CLOEXEC` on every target (0 where
  there is no exec). recon-kit's server lock set the flag by hand with
  `fcntl`, on POSIX only; that code is gone.

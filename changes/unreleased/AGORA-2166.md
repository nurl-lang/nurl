### Added

- **MD5, SHA-1, SHA-384 and SHA-512 of a message in pieces** (AGORA-2166):
  `md5_init`, `md5_update` and `md5_final`, and the same for `sha1` and `sha512`,
  as `std/hash_sha256.nu` has them; SHA-384 is `sha384_init`, and then
  `sha512_update` and `sha512_final`. What is larger than memory can be hashed.
- **`bufreader_read_line_lf`** (std/bufio): a line without its `\n`, and with the
  `\r` before it, which `bufreader_read_line` and `_into` take away as well; it
  says whether there was a `\n`.

- **`stat_same`** (std/fs): whether two `FileStat`s are of one file, whatever the
  names. **`PFILE_WRITE`** (std/pfile): a file one may write to but not read.

- **`fs_set_owner`**, **`fs_copy_acl`** and **`fs_umask`** (std/fs, AGORA-2166):
  `chown` and `lchown`, a file's access control list for the one that takes its
  place (on Linux; elsewhere none is copied, and that is no error), and `umask`.
  **`flush_all`** (core/io) flushes standard output and says whether all that was
  printed has got out: for a program that goes on, as a shell does behind
  `cmd > file`.

### Fixed

- **`cmp_string` compared two Strings up to the first NUL** (AGORA-2166), so that
  `a\0b` and `a\0c` were one key to a sort or an ordered map, though not to
  `string_eq`. It compares all bytes. (And sorting 200,000 Strings takes 49 ms, not
  59.)
- **`fs_copy_file` emptied the file** when `src` and `dst` were the same one (by a
  hard link or a symlink, too), and `dst` when `src` was a directory
  (AGORA-2166). Both are errors now, `AlreadyExists` the first, and nothing is
  written.
- **On a unikernel's FAT volume every file had inode 1** (AGORA-2166), so that any
  two were one file for whoever compares: each has a number of its own now, by its
  name and by its handle (`fatfs_stat_id`, `fatfs_handle_id`). The files of the
  image's archive have none (0).

### Performance

- `md5_pure` takes 15 % fewer instructions, `sha1_pure` 8 %, and neither depends
  on what the compiler finds worth inlining (AGORA-2166).

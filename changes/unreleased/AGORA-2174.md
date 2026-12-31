### Added

- **DEFLATE and gzip in pieces** (AGORA-2174): `deflate_init`, `deflate_update`,
  `deflate_final` and the same for `inflate` (std/deflate), `gzip` and `gunzip`
  (ext/compress). Three to five MB are held, whatever goes through, and however
  long a block of it is; packing
  takes 2 % more instructions than of a whole buffer, and the result is some
  tenths of a percent larger.
- **A tar archive a member at a time** (ext/tar, AGORA-2174): `tar_head_bytes`
  writes a header, `tar_scan_block` and `tar_scan_more` read one, GNU's long
  names and pax records too (of one member and of all that follow), and
  `tar_name_ok` says whether a name stays under the directory. `tar_create` and `tar_parse` are as they were.

### Fixed

- `time_format` and its relatives write a year past 9999 (`10000-01-01`, not
  `:000-01-01`) and one before year 0 (AGORA-2174).

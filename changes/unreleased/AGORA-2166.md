### Added

- **MD5, SHA-1, SHA-384 and SHA-512 of a message in pieces** (AGORA-2166):
  `md5_init`, `md5_update` and `md5_final`, and the same for `sha1`, `sha384` and
  `sha512`, as `std/hash_sha256.nu` has them. What is larger than memory can be
  hashed.
- **`bufreader_read_line_lf`** (std/bufio): a line without its `\n`, and with the
  `\r` before it, which `bufreader_read_line` and `_into` take away as well; it
  says whether there was a `\n`.

### Performance

- `md5_pure` takes 15 % fewer instructions, `sha1_pure` 8 %, and neither depends
  on what the compiler finds worth inlining (AGORA-2166).

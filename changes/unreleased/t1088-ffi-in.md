### Fixed

- **Strings handed to the standard library's C functions are released
  again** (AGORA-1088). A foreign (`&`) parameter with no contract may be
  kept by the C side, so an owned string that can reach it is never
  released by its caller. That is the safe choice, but 97 parameters of 66
  declarations in `stdlib/` and `packages/` were left unmarked although their C function
  only reads them during the call: hosts, paths, URLs, HTTP method,
  headers and body, certificate PEMs, ALPN lists, commands, `argv` and
  `cwd`, environment names and values, SQL text, lock-diagnostic names,
  CUDA and WGSL kernel names and sources. A string owned on one path and
  borrowed on another (`? fresh { ^ ( nurl_str_cat a b ) } ^ a`) that
  reached one of them leaked on every call, even from safe code:
  `posix_const` leaked 1 000 strings in 1 000 calls. They are declared
  `in` now, after checking each C (or JavaScript host) implementation for
  a pointer kept past the call. Parameters a C function writes through,
  frees or keeps stay unmarked: FILE handles, `free`, `realloc`, read
  buffers, `nurl_stash_push`, and `sqlite3_prepare_v2`'s SQL, which its
  `tail` result points into. Test `ffi_in_param_frees`.
- **Migration:** none for callers. A foreign declaration in your own code
  that only reads a string or pointer parameter should say `in` too
  (spec §7.2). The exception is a parameter that what the function returns
  may point into (`memchr`, `strstr`, `sqlite3_prepare_v2`'s SQL and its
  `tail`): `in` also says the result holds nothing of the parameter, so
  that parameter stays unmarked.
  `stdlib/std/bufio.nu`'s `memchr` loses the `in` it had on `hay` for that
  reason. Its one caller turns the result into an offset at once, so
  nothing changes for it.

### Added

- `stdlib/ext/json_doc.nu`: `json_doc(text)`, a JSON text parsed for reading.
  All its values lie in one table and its strings where they are in the text,
  so nothing is allocated for each. Parsing a text and reading every value of
  it takes about half of the time of `json_parse` and the same reading, on one
  core of a Sapphire Rapids Xeon: 2.2 MB of coordinates 6.7 → 2.4 ms, 4.8 MB of
  indented records 4.8 → 2.1 ms, 3.4 MB of long strings 1.7 → 1.0 ms. It takes and
  refuses the texts that `json_parse` does, with the same errors (AGORA-2000).
- `nurl_v256_eqmask8`, `nurl_v256_ltmask8`, `nurl_v256_sltmask8` and
  `nurl_v256_bcast8`: what the `v128` ones do, 32 bytes at a time. A module that
  does not call them pays nothing for them.

### Performance

- `json_parse`: strings with escapes 3 times faster, indented text 1.4 times.

### Changed

- A function of the standard library that calls a primitive over numbers or
  vector registers (`nurl_ctz`, `nurl_umulhi`, `nurl_v128_add8`, …) is checked as
  safe code, like a program's own: such a call counted as raw memory and took
  the function out of the borrow checks. So does one with a field read of a
  parameter whose name is a type's word (`Row v`, `. v size`) no more. Some 280
  more functions are checked, the codecs, the ciphers and the parsers among them.

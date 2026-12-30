### Added

- **`toml_error` says what is wrong with a TOML text, and where** (AGORA-2133):
  `line 2, column 5: this cannot be read here: b = ,`. `toml_parse` answers with a kind of
  error alone; the text is read again for its place, so that one that is read costs
  what it did.

### Fixed

- **`nurl_str_to_int` of a null string is 0** (AGORA-2133), as of the empty one, which
  a null string reads as everywhere else. `( nurl_str_to_int ( getenv `PORT` ) )`
  ended the program where `PORT` was not set.

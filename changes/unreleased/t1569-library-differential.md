### Fixed

- **YAML: a quote inside plain text is a character** (AGORA-1569). `don't: 1` was read as one string, `it's: x` with a line after it was refused, and `msg: it's fine # note` kept its comment. `[1, 2,]` had a third element, null; `key : 1` had a blank in its key.
- **YAML: every escape of a double-quoted text is read** (`\xNN`, `\uNNNN`, `\UNNNNNNNN`, `\e`, `\_` …), where the letters were kept.
- **YAML: what `yaml_stringify` writes, other readers read as text** (AGORA-1569): `no`, `0x1f`, `.inf`, `12:30`, `=` are quoted, and control characters are written as escapes.
- **TOML: `toml_stringify` writes control characters as escapes**; they went out as they were, which no TOML reader takes.
- **`toml_expand_env` keeps its promise that a value cannot add a key** (AGORA-1569). A backslash in the value was not escaped: one at the end took the closing quote with it. A line break was written as one.
- **TOML, YAML, CBOR: a text with a zero byte is carried whole**, as in JSON; it was cut there, and two keys alike up to it became one.
- **A key with a zero byte is not the shorter key** (AGORA-1569). `json_obj_get`, `json_obj_has` and `json_obj_set` compared keys up to the first zero byte, so `{"a\u0000b":1,"a":2}` answered 1 for `a`, and a set changed the wrong pair; `json_eq` compared strings so. `json_clone`, `toml_as_str`, the serde copies, `xml_tag`, `xml_text_value`, `xml_attr` and the CSV reader copied a text up to its first zero byte; they copy all of it. `manifest_parse` and `lock_parse` refuse a document with a zero byte in any key or text (`toml_has_zero_byte`). `nurlpkg verify` reads both files as `nurlpkg lock` does, and one it cannot read is no match (it passed over an unreadable manifest).
- **CSV: empty cells are not lost** (AGORA-1569). A row that is one empty quoted cell was skipped, and the writer wrote it as a blank line; a delimiter at the end of the text lost the cell after it. `csv_table` skips blank lines as the reader does, where one at the top was the header; `csv_write`, `csv_table_write` and `csv_table_select_cols` keep a lone empty cell too, and `csv_write` a zero byte. `csv_table_select_cols` answers no table where none of its columns exists; it was one of empty rows. `csv_table_write` leaves the file alone for such a table, or one that did not load; it wrote one empty line and answered T. With `csv_dialect_unquoted`, `csv_writer_ok`, `csv_writer_close` and `csv_table_write` answer F after a cell that needs a quote; it was written so that it read back as something else. 100,000 blank lines no longer overflow the stack.
- **`time_parse_iso` refuses a date that does not exist** (AGORA-1569): `2023-02-29` was 1 March, `2024-00-10` December of the year before; hour 24, minute 60 and an offset of 25 hours passed too.
- **`tz_parse` reads a rule with a time before midnight** (`M3.5.0/-1`, Greenland's); the sign was skipped with the time, and the change came at 02:00. A rule whose change falls in the year before or after is followed there. `tz_parse` refuses times of more than a week and 60 minutes.
- **XML: the white space a text begins with is kept** (`one <b>two</b> three`).
- **`-0.0` is written `-0`** (`-0.0` in JSON), and `float_parse` takes the numbers below 2.2e-308 that `float_to_string` writes (AGORA-1569).

### Changed

- **A key given twice in a YAML mapping or a TOML table is an error, and so is a TOML table opened twice** (AGORA-1569), as both languages have it. TOML kept both values and gave the first, YAML the last.
- **TOML refuses** two pairs on one line, a line break inside `"…"` (a forgotten quote took the next line) and `022`.
- **YAML refuses** text after a closing quote or bracket (`"a": 1` written `"a":1` was the string `a`) and escapes it does not have (`"\d+"`).
- **`regex_compile` refuses syntax it does not have** (AGORA-1569): counted repeats (`a{2}`) and unknown escapes (`\b`, `\1`). It took them for text, and the pattern matched itself.

### Added

- **`tools/fuzz/libdiff.py`** compares the library with other implementations, about 20,000 cases in CI and 700,000 a week (AGORA-1569).

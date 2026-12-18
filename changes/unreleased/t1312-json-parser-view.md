### Changed

- **The JSON parser reads its input through a view, with no raw pointer of its own** (AGORA-1312). Its state (`JsonParser`) holds the document as a `( Slice u )`, and every parsing function takes the state `inout`:
  - every byte is read with `slice_byte`;
  - no `*JsonParser`, no `mem_addr`, no `*u` cast of the text;
  - tokens are copied out with `string_from_slice`.

  `__jp_eof`, `__jp_peek`, `__jp_skip_ws`, `__jp_number`, `__jp_string` and the rest are now safe code that the borrow checker checks. Only the parse stack's packed Vec calls (`vec_with_cap_packed`, `vec_split_off_packed`) are still `raw`.
- **Root entry and wrappers.** `json_parse_slice` is the root entry. `json_parse` (`slice_of_str`), `json_parse_bytes` (`slice_from_vec`) and `json_parse_n` (`slice_from_raw`, for `unsafe` callers holding a pointer) wrap it. The results are unchanged, error positions included.

### Added

- **`string_from_slice ( Slice u ) s i from i n → String`** (core/string.nu): the bytes of a window of a byte view, copied into a fresh owned String in the packed layout. The window is held inside the view the way `string_substr` holds one inside a string.
- **`slice_index_unquoted ( Slice u ) s i from i quote → i`** (core/slice.nu): the first index at or past `from` holding `quote`, a backslash or a control byte, or -1. It reads sixteen bytes a step and never reads past the view; this is the scan a quoted-string reader needs.

- **`slice_index_unquoted` is a proved B row** (AGORA-1312, `formal/B/Summaries.lean`). It has the form `slice_byte`'s has: the view is read, checked live, then a number is bound. Its model reads the view's cells one at a time from the index it is handed, each inside the view's live block, and stops at the first quote, backslash or control byte, or at the view's end. The model never goes wrong. Its answer is -1 or an index inside the view (`B.unqScan_ok`, `B.slice_index_unquoted_refines`). nurl-cert 0.16.0 translates a call of it (C.Elab's `intrSliceP`). Parity program: `tools/ncore/elab/slice_scanned_for_a_quote.nu`.

- **`string_from_slice` is a proved B row** (AGORA-1312). It has `string_substr`'s form (`.new .int`). Its model holds the window into the view's length and copies it, every read inside the view, into a fresh buffer of exactly the window and its NUL: the packed layout, modelled by `stringFromCap`, with `string_from_agree` generalised to any capacity in `string_from_cap_agree`. The view's block is left as it was (`B.string_from_slice_refines`). Parity program: `tools/ncore/elab/string_window_of_a_view_copied.nu`.

### Performance

- **`bench/json_parse` got faster.** 2000 parses of `bench/data.json`: 0.282 s → 0.273 s median wall time, 149.5M → 148.9M instructions (callgrind, 50 parses), peak memory unchanged (13.9 MB).
  - The number scan runs on a local cursor; past the view's end `slice_byte` reads 0, which ends each loop with no end test of its own.
  - Keyword matching compares against packed constants.
  - The bounds tests are unsigned, so they merge with `slice_byte`'s.

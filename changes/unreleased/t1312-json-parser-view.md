### Changed

- **The JSON parser reads its input through a view, with no raw pointer of its own** (AGORA-1312). Its state (`JsonParser`) holds the document as a `( Slice u )`, and every parsing function takes the state `inout`:
  - every byte is read with `slice_byte`;
  - no `*JsonParser`, no `mem_addr`, no `*u` cast of the text;
  - tokens are copied out with `string_from_slice`.

  `__jp_eof`, `__jp_peek`, `__jp_skip_ws`, `__jp_number`, `__jp_string`, `json_parse_slice` and every other parsing function are now safe code that the ownership engine checks, in every program, the `ncode` package's included. Only `json_parse_n`, which takes a raw pointer, is still raw code.
- **`vec_with_cap_packed` and `vec_split_off_packed` are no longer `raw`** (AGORA-1312). They were `raw` because the caller had to keep the element type aligned to at most 8. That has been a compile error where they are instantiated since AGORA-1066 (`mem_align_at_most`), so the caller has no contract left to keep. Safe code calls them now, and an `unsafe` function written only to call them can drop its `unsafe`. Migration: none needed; the two in-repo tests that wrapped them in `unsafe` (`json_packed_containers`, `packed_vec_of_an_option_of_an_enum`) no longer do.
- **A private library helper that calls itself, or a group of them that call each other, is safe code unless one of them uses raw memory** (AGORA-1312). The scan that sorts library functions into safe and raw code took a helper still being scanned for raw, so every function of a recursive descent parser was raw. It now takes such a helper for safe while it is scanned. If one of the group turns out raw, every answer given since the outermost scan began is withdrawn and scanned again.
- **The scan reads `. p pos` as the field of `p`'s own struct** (AGORA-1312). It decides whether a library function uses raw memory, and it matched a field read by the field's name alone. `. p pos` on a `JsonParser` counted as raw wherever any sealed library struct also has a field `pos`: `Sha3Impl`, `ZsDec`, `InflState`, …, about thirty names in all. So the JSON parser was safe in a small program and raw in `ncode`. When the object is a name declared with a struct type, as a parameter (`inout JsonParser p`) or a binding (`: ~ JsonParser p …`), the read is now that struct's field, raw only if that struct is sealed. Test: `compiler/tests/lib_safe_fn.sh`.
- **Root entry and wrappers.** `json_parse_slice` is the root entry. `json_parse` (`slice_of_str`), `json_parse_bytes` (`slice_from_vec`) and `json_parse_n` (`slice_from_raw`, for `unsafe` callers holding a pointer) wrap it. The results are unchanged, error positions included.

### Fixed

- **A tree popped off a parser's stack holds nothing of the text the parser views** (AGORA-1364). The parser state holds a view of the text beside a Vec of owned trees. `vec_pop`'s summary says its result holds what an element of the Vec holds, and the ownership engine answered that with everything the state parameter holds, the view included. A parse result handed back after the text was released was refused: "the returned value holds a view of a value released before it". A part of a value whose type has no room for a view, a borrowed handle or a shared handle (an `Arc`, a `Channel`) holds nothing of another value. The engine applied that rule only to raw library results; it now applies it to every call's result and to every function's summary (`et_held_roomless`). A shared handle keeps its row: `arima`'s `_ar_job` keeps an `Arc` share. Test: `compiler/tests/tree_popped_off_a_parser_holds_none_of_its_view.nu`.

### Added

- **`string_from_slice ( Slice u ) s i from i n → String`** (core/string.nu): the bytes of a window of a byte view, copied into a fresh owned String in the packed layout. The window is held inside the view the way `string_substr` holds one inside a string.
- **`slice_index_unquoted ( Slice u ) s i from i quote → i`** (core/slice.nu): the first index at or past `from` holding `quote`, a backslash or a control byte, or -1. It reads sixteen bytes a step and never reads past the view; this is the scan a quoted-string reader needs.

- **`slice_index_unquoted` is a proved B row** (AGORA-1312, `formal/B/Summaries.lean`). It has the form `slice_byte`'s has: the view is read, checked live, then a number is bound. Its model reads the view's cells one at a time from the index it is handed, each inside the view's live block, and stops at the first quote, backslash or control byte, or at the view's end. The model never goes wrong. Its answer is -1 or an index inside the view (`B.unqScan_ok`, `B.slice_index_unquoted_refines`). The proof is about the model. The library code reads sixteen bytes a step with `nurl_v128_ldn`, which reads no byte past the view. That this code reads only those cells and answers as the model does is the library's SIMD contract: trusted, as the code behind every B row is, not proved. nurl-cert 0.16.0 translates a call of it (C.Elab's `intrSliceP`). Parity program: `tools/ncore/elab/slice_scanned_for_a_quote.nu`.

- **`string_from_slice` is a proved B row** (AGORA-1312). It has `string_substr`'s form (`.new .int`). Its model holds the window into the view's length and copies it, every read inside the view, into a fresh buffer of exactly the window and its NUL: the packed layout, modelled by `stringFromCap`, with `string_from_agree` generalised to any capacity in `string_from_cap_agree`. The view's block is left as it was (`B.string_from_slice_refines`). Parity program: `tools/ncore/elab/string_window_of_a_view_copied.nu`.

### Performance

- **`bench/json_parse` got faster.** 2000 parses of `bench/data.json`: 0.282 s → 0.273 s median wall time, 149.5M → 148.9M instructions (callgrind, 50 parses), peak memory unchanged (13.9 MB).
  - The number scan runs on a local cursor; past the view's end `slice_byte` reads 0, which ends each loop with no end test of its own.
  - Keyword matching compares against packed constants.
  - The bounds tests are unsigned, so they merge with `slice_byte`'s.

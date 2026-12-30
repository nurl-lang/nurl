### Changed

- `nurl_str_slice` says what it costs: it measures its text as far as the slice's end, so a loop that cuts a text into its lines takes `string_from_slice` of a slice, which measures nothing (AGORA-2080). The library's search of the documentation does so.

### Performance

- `string_ends_with` reads the end of the text alone, however long the text is (AGORA-2070). It measured the whole of it first, so asking after every append cost the square of the length. A zero byte in the text is a byte like any other to it now; the text ended there for it before.
- `sse_parse_frame` (ext/http) reads an event of many `data:` lines in proportion to its length. It measured the whole event again for each line.

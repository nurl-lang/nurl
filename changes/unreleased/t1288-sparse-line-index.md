### Performance

- **nurlc's shared line index has one entry per 512 bytes, not per line** (AGORA-1288). Since AGORA-1282 part 1, a file's newline index is built once and lives as long as the file's text, which is the whole compile. Every imported file's index (four bytes a line) stayed resident at the compile's peak, and self-compile peak RSS rose about 0.4 %.
  - Entry `b` now holds the number of line breaks before byte `b × 512`. One `memchr` walk fills it, where two did, and it takes 1/128 of the text.
  - `nurl_lex_set_pos`, its one reader, takes the entry for the position's block and counts the breaks in at most 512 bytes. It counts from the block's start or from the lexer's own position, whichever is nearer. No binary search, and no scan grows with line length.
  - Against the compiler before this change:
    - peak RSS self-compiling −396 KB (below the level before AGORA-1282 part 1), compiling `examples/async_http_server.nu` −196 KB
    - instructions self-compiling −0.08 %, compiling `packages/nurllama` −0.15 %
    - output byte-identical

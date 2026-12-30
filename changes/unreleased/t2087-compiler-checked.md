### Changed

- **nurlc is checked code but for about 230 functions of 3,600 lines** (766 of
  40,000 before, AGORA-2087, AGORA-2091). It reads text through slices, keeps
  its number tables, symbol tables and lexers behind handles whose every access
  is bounded, and holds its string globals in a pool that lasts as long as the
  compile. A wrong index in the compiler ends the compile with a message; it
  read or wrote other memory before. What it accepts, what it says and the code
  it writes are the same.

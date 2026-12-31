### Fixed

- **`toml_error` tells the right place** (AGORA-2133): a key given twice is told where
  it stands and not where its value ends, columns count characters and not bytes, and
  of a long line the part round the place is shown. A text that is TOML, but of a kind
  the parser does not read, is no longer called none: `this cannot be read here`.

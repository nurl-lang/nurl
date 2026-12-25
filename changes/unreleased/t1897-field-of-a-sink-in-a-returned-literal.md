### Fixed

- **A field of a `sink` parameter handed back in a literal leaves the rest to be
  released** (AGORA-1897). `@ f sink W w → ?String { ^ @ ?String { T . w f } }`
  leaked `w`'s other fields, as every returned literal did whose last value was such
  a field.

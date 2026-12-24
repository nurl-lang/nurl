### Fixed

- **A cookie jar sends its cookies in the order RFC 6265 gives** (AGORA-1424): of
  two with paths of one length the one it had first, and a cookie given again
  keeps its place, unless the first had run out. A cookie given again or deleted moved
  others about.

### Performance

- **Reading XML, normalizing a path, finding bytes and finding a zip entry take
  time in proportion to their input** (AGORA-1424). Each measured or searched
  the whole of it again for every part. In instructions, for each part of an
  input of so many:

  | | parts | before | now |
  |---|---:|---:|---:|
  | `xml_parse`, attributes | 6 000 | 7 500 | 830 |
  | `xml_parse`, comments | 10 000 | 12 300 | 1 300 |
  | `path_normalize`, segments | 10 000 | 3 300 | 690 |
  | `bytes_index_of`, a needle that almost matches everywhere | 10 000 | 45 000 | 38 |
  | `zip_find`, every name once | 4 000 | 63 600 | 1 000 |

  Small inputs gain as well: `path_normalize` of five segments and an XML
  document of ten children a tenth or less, `bytes_index_of` of a word in a
  sentence two thirds. Opening a zip archive of 32 entries or more takes some 200
  instructions more an entry, for the table that finds them.

- **A search for bytes is linear on every target** (AGORA-1424). Windows and a
  unikernel compared the whole needle at each place where its first byte fits,
  and so did `nurl_byte_substr`, the CSV reader's filter, everywhere. They share
  one search now (`stdlib/nurl_find.h`), which goes over to the Two-Way
  algorithm once the plain one compares too much. A word in a sentence is found
  in half the time.

- **A cookie jar keeps its cookies in the order it sends them** (AGORA-1424), so a
  request no longer sorts them, which took the square of their number when their
  paths grew longer, and matches them without copying the host for each.

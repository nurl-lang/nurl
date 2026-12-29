### Changed

- A regular expression goes through a long text (16 KiB, or 512 bytes once a scan
  has entered 200 positions) 3 to 12 times faster: the places where a match could
  begin are marked 64 bytes at a time, and a table made of the pattern reads on
  from there. 50 MB of a log are searched for a literal in 4 ms (it was 12), for
  IP addresses in 38 ms (135) and for all 5.6 million words in 27 ms (380). A
  search stays linear in the text: what is read for nothing is bounded
  (AGORA-1999).

### Added

- `regex_find_all_in(r, text, out)`: all matches of a slice, onto the end of a
  `( Vec Match )`.

### Fixed

- `regex_next_from` with a place before the end of the last match could miss
  matches, or shorten them, in a text that a scan had already read past.

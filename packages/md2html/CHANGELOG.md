# Changelog

## [0.1.6] — 2026-12-23

### Performance

- **A long line converts in time proportional to its length** (AGORA-1426). Each
  `[` and `<http` searched the rest of the line for its closing, and each bold
  text and link measured the whole line again. 20 000 `[a](` in one line took 0.43
  seconds, and a line of 20 000 links, code spans and bold words 0.98: both take
  under ten milliseconds. The HTML is the same.

## [0.1.5] — 2026-10-21

### Fixed

- Installable as a dependency: the sources in `src/` imported their siblings as
  `src/<name>.nu`, which resolves only with the package root as the working
  directory, not under a consumer's `deps/md2html/`. They are written relative to
  the importing file (`<name>.nu`) now, which resolves in both layouts.

## [0.1.4] — 2026-10-10

Requires NURL 0.72.0 (`slice_of_str`). Rendering is linear in the
document. Finding each line's end read the document with `nurl_str_get`,
which measures it from its start on every call, so a large document
rendered in quadratic time: the 1.2 MB NURL changelog took 36.5 s and
now takes 0.02 s, a 263 KB table-heavy document 1.11 s and now 0.00 s.
The document is measured once (`slice_of_str`) and every scan reads the
view (`slice_byte`); the line helpers take it from their caller. Output
is byte-identical.

## [0.1.3] — 2026-10-03

Requires NURL 0.69.0.

Nothing is released by hand any more: the converter and the CLI no longer
call `string_free`, `vec_free`, `vec_free_with` or `args_free` — the input
string, the heading-id scratch string, the list-state vector and the argument
parser are dropped at the end of their scopes. The library API
(`md_to_html`) is unchanged.


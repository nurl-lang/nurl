### Added

- **The registry shows a package's files, its changelog, diagrams and
  highlighted code.** Every file of a release opens in a viewer at
  `/packages/<name>/<version>/files/<path>` (the files list links to it):
  markdown rendered (with a source view), images shown, code highlighted
  with line numbers and `#L<n>` anchors, `?raw=1` for the bytes. A
  Readme · Changelog · Files · API tab bar heads every package page; the
  Changelog tab (and an About link) appears when the release carries a
  `CHANGELOG.md`. Code is highlighted on the server with the playground's
  own NURL Monarch grammar and colours (plus toml, json, sh, yaml, nginx,
  C, Rust, Go, Python, JS/TS and others). ```` ```mermaid ```` blocks and
  `.mmd` files are drawn with mermaid.js and ```` ```svg ```` blocks shown
  as images, as nurllama does (Source toggle, SVG download, copy, zoom).

### Fixed

- **Registry READMEs render `<details>`/`<summary>` sections** instead of
  printing the tags as text, and `~~~` fences, longer fences and indented
  fences render as code. README links to non-image files open the file
  viewer instead of failing, and files with paths past 100 characters are
  found.

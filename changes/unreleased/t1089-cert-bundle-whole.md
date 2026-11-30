### Fixed

- **`nurl-cert certify` replaces its bundle whole** (AGORA-1089).
  certify used to delete the old bundle's files, then write the new
  ones. A run that stopped in between (nurlc refused, Lean missing, a
  full disk, a kill) left `--out` with neither bundle.
  - It now writes the new bundle into `<out>.new`. Once the manifest is
    written, the last file certify writes, it renames the old bundle to
    `<out>.old`, the new one to `<out>`, and removes the old.
  - A run that stops early leaves the previous bundle untouched. A
    `<out>.old` left with no `<out>` beside it is put back by the next
    certify.
  - Certify replaces or removes `--out`, `<out>.new` and `<out>.old`
    only when they hold nothing but bundle files; otherwise it stops
    with an error naming the first other file. A manifest write that
    fails deletes what it wrote. Move such a file out, or point `--out`
    at a directory of its own.

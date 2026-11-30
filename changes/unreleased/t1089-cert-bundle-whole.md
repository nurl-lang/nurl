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
  - An `--out` holding files a bundle does not have is left alone,
    with an error, because the whole directory would be replaced.
    Point `--out` at a directory of its own.

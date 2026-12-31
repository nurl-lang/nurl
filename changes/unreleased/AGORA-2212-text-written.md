### Fixed

- **Soundness: nurl-cert 0.33.25 certifies no program that writes into a string
  literal through a slice** (AGORA-2212). Since 0.33.13 it took such a write
  for harmless. `nurlc` refuses these programs; `nurlc --emit-core` says so of
  the function now: `textw=1`, core IR format 6. nurl-cert refuses an older
  format, so it needs the `nurlc` of this release, and a bundle made before is
  made again.

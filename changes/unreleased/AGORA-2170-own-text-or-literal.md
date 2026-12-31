### Fixed

- **nurl-cert 0.33.20 proves functions that hand back text of their own on
  some paths and a literal on others** (AGORA-2170), `^ ( nurl_str_cat a b )`
  beside `` ^ `` ``. `nurlc --emit-core` says it of a function: `ret_text=1`.

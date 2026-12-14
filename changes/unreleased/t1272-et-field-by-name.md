### Performance

- **nurlc's ownership engine finds a struct field by name in one lookup** (AGORA-1272). `et_field` walked a struct's fields in order until the name matched, and the engine asks it for every field access it reads (`eng_ty_at`). On nurllama, whose model state has about 300 fields, that was 236 M name compares, a quarter of the compile. `et_of` now records each struct's fields in a (type, name) → index table as it reads them; the first field of a name answers, as the walk did. nurllama: 48.1 G → 36.9 G instructions (−23 %); emitted IR byte-identical.

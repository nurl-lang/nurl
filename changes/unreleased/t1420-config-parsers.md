### Security

- **YAML and TOML nest only so deep** (AGORA-1420). 100 KB of `- ` in a YAML document, or of `[` in a TOML one, overflowed the stack and ended the process; on a fiber's stack 10 KB were enough. YAML's limit of 256 levels holds for its block style too, block and flow together, as in ext/json.nu; deeper is `YamlSyntax`. TOML takes 80 levels of arrays and inline tables and 80 keys in a header (`TOML_MAX_DEPTH`); deeper is `TomlSyntax`. YAML's parser copied the rest of a line once for each dash; it reads it in place.

### Changed

- **ext/csv: a row under its columns' names is a `( Dict String )`** (AGORA-1420, breaking). `csv_dict_reader_next` gave a `( HashMap s String )`, hashed without a key, so a file could be written whose columns all share one hash, and its keys were views of the reader's header, good only as long as the reader. The row owns its names now, keeps the header's order, and `csv_dict_writer_writerow` takes one. *Migration:* `( dict_get [String] row name )` in place of `map_get` with its two closures; `dict_new` and `dict_set` to make a row; import `stdlib/std/dict.nu`.

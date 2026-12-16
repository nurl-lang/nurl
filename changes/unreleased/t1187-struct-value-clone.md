### Added

- **nurl-cert translates nurlc's value clone of a struct, and a closure that hands back a struct** (AGORA-1187).
  - `nurl_strdup` of a `%Struct` (gen_ret's `mem_emit_cloneif`) is a deep copy (`__deep_copy`; C.Elab's `deepCopy`):
    - a number is read;
    - a `Vec` is copied element by element;
    - a struct is copied part by part through the lends of its pairs (`.fst`, `.snd`), the copies then paired.
  - Where a `Vec`'s elements are structs, the copy loop copies each element the same way.
  - A view, an enum or a recursive type is still not translated.
  - A closure type whose result is a struct of numbers, buffers and structs of them now has an interface. Its never-run body makes a fresh result, its parts bound after the result's variable (`__made_let`; C.Elab's `madeLet`).
  - Effect: the closures of async_http_server, h2c_server and static_server translate.
  - No language change and no migration.

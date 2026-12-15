### nurl-cert: a struct's value clone, and a closure handing back a struct (AGORA-1187)

- nurlc's value clone of a struct, `nurl_strdup` of a `%Struct` (gen_ret's `mem_emit_cloneif`), is translated as a deep copy (`__deep_copy`; C.Elab's `deepCopy`): a number is read, a `Vec` is copied element by element, and a struct is copied part by part through the lends of its pairs (`.fst`, `.snd`), the copies then paired. Where a `Vec`'s elements are structs, the copy loop copies each element the same way. A view, an enum or a recursive type is still not translated.
- A closure type whose result is a struct of numbers, buffers and structs of them now has an interface. Its never-run body makes a fresh result, its parts bound after the result's variable (`__made_let`; C.Elab's `madeLet`).
- Effect: the closures of async_http_server, h2c_server and static_server translate. Those programs now stop at their next reason, the cell payload that holds the router's closures (AGORA-1293).
- No language change and no migration.

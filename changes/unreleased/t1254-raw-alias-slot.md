### Fixed

- **nurl-cert's tv follows an immutable raw alias's slot** (AGORA-1254). `: s b a` compiles to a local slot holding a copy of `a`'s pointer. tv refused every read back of it as raw text borrowed from untracked memory, so a function that read `b` was never validated in Phase D. tv now reads a load from such a slot as the value that was stored there: a read of it while `a` holds the value is validated, and a read after `a`'s release, reassignment or hand-over is still refused. `runtime_text_aliased_then_read` is validated and placed in its graph.

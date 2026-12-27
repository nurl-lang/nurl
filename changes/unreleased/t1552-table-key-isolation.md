### Fixed

- **Identifiers that spell compiler-internal symbol-table keys no longer alter generated code or skip destructors** (AGORA-1552). A local, parameter, function, field, variant or type named like a compiler metadata key (such as `n__ptr` beside `n`, `__user_drops__`, `__owned_strings__`, or `__mtmp0`) is isolated at lex time so it cannot collide with compiler-internal table entries; foreign C symbols and diagnostics continue to use the source spelling.

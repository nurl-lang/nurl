### Fixed

- **nurlc no longer dies with SIGSEGV at module end on a well-formed program** (AGORA-1090). Two module-end passes share a memo that `__cond_holds` reads. `resolve_rckeeps` ran first and asked `__cond_holds` about a condition before `resolve_cond_edges`, the second pass, had made the memo, so it read through a table that did not exist. The crash needed a function that keeps a share of an `Rc` under a lend condition. `__cond_holds` now makes its memo where it first reads it. The other lazily made symbol tables were checked: each is made, or tested, before every read.

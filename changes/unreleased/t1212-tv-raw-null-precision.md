### Changed

- **`nurl-cert tv`: carry raw-text nullness across edges, joins, and loops** (AGORA-1212, AGORA-1213): moves `raw_null` (intersected on CFG join), `raw_unk` (unioned on CFG join), and proven-null registers `reg_null` (intersected on CFG join) into `TvMeta`, replacing the function-wide `raw_init`/`raw_init_used`/`raw_ld_null` approximations. Enables loop pre-store `__nurl_rawstr_release`, gives loads right after a slot's own release a proven-null identity, and propagates proven-null registers stored into raw slots.

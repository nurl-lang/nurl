### Fixed

- A function whose result lends a slice on its good side and owns its error,
  `→ !( Slice u ) Err`, leaked every error: the caller was told that the call
  lends. In v0.107.0 to v0.108.0 this reached results that view a struct of
  slices, as psql's `pg_get_view`; in older versions, those that view what a
  struct owns (AGORA-2192).

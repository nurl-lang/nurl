### Fixed

- **`nurl-cert` accepts a match's payload handed to a call that takes it over** (AGORA-1618). `?? r { T _ → {} F e → { ( string_free e ) } }`, `( panic_info_free i )` after a `recover`, `( vec_free [i] v )` and `( vec_push [String] all s )` were refused, though they free each value once. A payload used after such a call, or freed twice, is refused as before.

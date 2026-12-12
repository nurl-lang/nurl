### Added

- **`nurl-cert tv` models run-time raw-text hand-overs (`select` on `nurl_ret_owned_get`)** (AGORA-1209): ties `nurl_ret_owned_get()` and its `icmp ne/eq 0` to the immediately preceding raw-pointer call in the same block, allocates one virtual slot per hand-over keyed on the call result so repeated `select`s share one owner, and tracks non-escaping local shuttle `alloca i8*` slots in `TvMeta` so every load aliases the same owner (`raw_strings_held_in_a_vec`'s `main` is now `proved-path-model`; certify-gate unsupported own functions: 13 → 12).

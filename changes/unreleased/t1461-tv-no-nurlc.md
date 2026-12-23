### Fixed

- **`nurl-cert tv` no longer reports a false mismatch when it cannot start `nurlc`** (AGORA-1461). With no compiler to ask which runtime functions may stop, it took every one to, and refused right code that grows a `Set` under a `recover`. It now uses the built-in table that `certify` and `verify` use, and says so.

### Fixed

- **`nurl-cert tv` no longer reports a false mismatch when it cannot start `nurlc`** (AGORA-1461). With no compiler to ask which runtime functions may stop, it took every one to, and refused right code that grows a `Set` under a `recover`. It now uses the built-in table that `certify` and `verify` use, and says so.
- **`nurl-cert`'s built-in table of runtime functions that may stop agrees with the compiler's** (AGORA-1461). It took `nurl_closure_drop_nonnull`, whose drop may run a destructor that panics, for one that cannot. Only `unsafe` code can call it directly. A test now compares the two over every runtime function's name.

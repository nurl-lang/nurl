### Fixed

- **`nurl-cert` takes a library function's lent result as lent** (AGORA-1664): `rc_get`, `arc_get`, `slice_at`, `slice_sub`. It assumed that the caller owns it, so a certificate could not have caught a use of the value after its source was changed or released, had the compiler missed it. `nurlc --emit-core` prints `ret_borrow=1` for every function whose result its callers borrow, also where it hands back what another function lends.

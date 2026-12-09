### Added

- **formal: phase-B model of ML-KEM's raw indexing (B24, `formal/B/Mlkem.lean`)**. `stdlib/std/mlkem.nu` indexes polynomials and byte strings through `vec_data` pointers with bounds fixed by FIPS 203's shapes. Proven:
  - The transform table's stores stay inside their layers, and every zeta read is in range (`B.MLK.ztab_ok`, `B.MLK.ztab_inj`, `B.MLK.ztabBm_ok`).
  - The samplers read and write inside their bytes and their 256 coefficients, and `__cbd` writes every coefficient (`B.MLK.rej_ok`, `B.MLK.cbd2_ok`, `B.MLK.cbd2_onto`, `B.MLK.cbd3_ok`, `B.MLK.cbd3_onto`).
  - The byte encoder writes exactly the `32·d` bytes its length commits, and the decoder reads only its `32·d` (`B.MLK.encPoly_ok`, `B.MLK.encPoly_cover`, `B.MLK.decPoly_ok`, `B.MLK.byteEncode_ok`).

### Fixed

- **`__byte_encode` (ML-KEM) could expose bytes it never wrote after a recovered panic.** It took the `32·d` new bytes into `out`'s length before checking `d`. A `d` no FIPS 203 parameter set has then panicked, and a caller that recovered found those uninitialised bytes as elements of `out`. Now the panic path gives the length back first. The fast path is unchanged: 8,097,112 instructions on `mlkem_vectors` before and after. Test: `compiler/tests/mlkem_byte_encode_bad_d.nu`.

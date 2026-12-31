### Performance

- **`nurl_addc_lo` and `nurl_addc_hi` share one sum** (AGORA-1725), as the halves
  of a product do. X25519 takes 1.7 % fewer instructions on x86-64; on
  WebAssembly in nwasm it takes 4 % fewer and Poly1305 4.5 %. RSA, P-256 and
  P-384 take what they did.

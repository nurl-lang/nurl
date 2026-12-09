# NURL post-quantum crypto peer-comparison

Generated `2026-12-09T03:34:10Z` by `bench/run_pq.sh`. **Do not edit by hand** — the next run overwrites it.

Single-core µs/op for the three NIST post-quantum standards — ML-KEM (FIPS 203, the KEM in the X25519MLKEM768 hybrid TLS group), ML-DSA (FIPS 204, certificate signatures) and SLH-DSA (FIPS 205, the hash-based fallback) — plus the SHAKE128 bulk throughput they are all built from. NURL is the pure-NURL stdlib (`std/mlkem`, `std/mldsa`, `std/slhdsa`); Rust is the pure-Rust RustCrypto crates. Both sides are portable safe-language implementations with no hand-written assembly, measured by the same harness discipline (iteration-calibrated timed loops, per-op OS randomness, hedged signing, medians of 3 runs). The ratios compare those two implementations, not the two languages — "Where the ratios come from" below says what they do and do not show.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `a098bece1dcf9a36ad8d9801f4dc80cf2523a2a8` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48221503311 |
| NURL | `v0.99.0-32-ga098bece1` |
| Rust | rustc 1.100.1 (20ddd0171 2026-11-25) |

| Implementation | Source |
|---|---|
| NURL | `stdlib/std/{mlkem,mldsa,slhdsa,hash_sha3}.nu`, `./nurl.sh -O2` |
| Rust | RustCrypto `ml-kem 0.3.2`, `ml-dsa 0.1.1`, `slh-dsa 0.2.0-rc.5`, `shake 0.1.0`, `--release` (opt-level 3, fat LTO) |

## SHAKE128 bulk throughput

Every scheme below spends most of its cycles in Keccak; this is the one-shot absorb rate over an 8 MB message (single lane — the multi-lane SIMD Keccak NURL uses inside SLH-DSA shows up in that table instead).

| | NURL | Rust |
|---|---:|---:|
| SHAKE128 absorb 8 MB | 428 MB/s | **474 MB/s** |

## ML-KEM (FIPS 203)

| Operation | NURL µs/op | Rust µs/op | Rust / NURL |
|---|---:|---:|---:|
| ML-KEM-512 keygen | **9.7** | 22.0 | 2.28× |
| ML-KEM-512 encaps | **8.9** | 19.9 | 2.24× |
| ML-KEM-512 decaps | **10.2** | 25.4 | 2.48× |
| ML-KEM-768 keygen | **17.2** | 38.4 | 2.24× |
| ML-KEM-768 encaps | **13.8** | 33.9 | 2.45× |
| ML-KEM-768 decaps | **15.9** | 41.2 | 2.58× |
| ML-KEM-1024 keygen | **24.8** | 61.0 | 2.46× |
| ML-KEM-1024 encaps | **19.3** | 52.4 | 2.72× |
| ML-KEM-1024 decaps | **21.8** | 62.4 | 2.86× |

## ML-DSA (FIPS 204)

| Operation | NURL µs/op | Rust µs/op | Rust / NURL |
|---|---:|---:|---:|
| ML-DSA-44 keygen | **31.6** | 143 | 4.53× |
| ML-DSA-44 sign | **116** | 322 | 2.79× |
| ML-DSA-44 verify | **34.4** | 43.6 | 1.27× |
| ML-DSA-65 keygen | **75.5** | 227 | 3.01× |
| ML-DSA-65 sign | **180** | 564 | 3.13× |
| ML-DSA-65 verify | **54.6** | 59.2 | 1.09× |
| ML-DSA-87 keygen | **78.7** | 351 | 4.46× |
| ML-DSA-87 sign | **210** | 582 | 2.77× |
| ML-DSA-87 verify | **78.5** | 84.2 | 1.07× |

## SLH-DSA (FIPS 205)

| Operation | NURL µs/op | Rust µs/op | Rust / NURL |
|---|---:|---:|---:|
| SLH-DSA-SHAKE-128s keygen | **28 083** | 212 106 | 7.55× |
| SLH-DSA-SHAKE-128s sign | **213 320** | 1 616 099 | 7.58× |
| SLH-DSA-SHAKE-128s verify | **377** | 1 535 | 4.07× |
| SLH-DSA-SHAKE-128f keygen | **439** | 3 319 | 7.56× |
| SLH-DSA-SHAKE-128f sign | **12 982** | 77 617 | 5.98× |
| SLH-DSA-SHAKE-128f verify | **1 067** | 4 713 | 4.42× |
| SLH-DSA-SHAKE-192f keygen | **645** | 4 871 | 7.55× |
| SLH-DSA-SHAKE-192f sign | **20 420** | 124 588 | 6.10× |
| SLH-DSA-SHAKE-192f verify | **1 508** | 6 687 | 4.43× |
| SLH-DSA-SHAKE-256f keygen | **1 718** | 12 813 | 7.46× |
| SLH-DSA-SHAKE-256f sign | **38 302** | 256 378 | 6.69× |
| SLH-DSA-SHAKE-256f verify | **1 582** | 6 768 | 4.28× |

(Best per row in **bold**. `Rust / NURL` > 1 means NURL is faster. `n/a` = toolchain absent or the harness failed.)

## Where the ratios come from

This table compares two implementations, not two languages. Before quoting a ratio, know what it is made of:

- **Start from the control row.** Single-lane SHAKE128 is the closest thing here to a pure language-and-compiler comparison: the same scalar Keccak permutation, the same workload, no API or vectorisation asymmetry on either side. In this run the two columns are within 10% of each other. Ratios far above that elsewhere are implementation differences, not language ones — compare the ML-DSA verify rows (1.07–1.27× in this run), the least asymmetric scheme-level operations.
- **SLH-DSA (4.1–7.6×): batched Keccak vs scalar Keccak.** SLH-DSA's cost is thousands of short, independent hash chains. NURL batches them four Keccak lanes at a time (`std/hash_sha3x4`: `simd`-prefixed NURL source the compiler vectorises to AVX2 behind a runtime CPU check); RustCrypto `slh-dsa` hashes one lane at a time. No assembly on either side, but these rows compare a batched implementation against a scalar one. A Rust port of the same four-lane strategy (e.g. via `std::simd`) should close most of this gap; no such crate path existed at measurement time.
- **ML-KEM and ML-DSA (1.1–4.5×): a tuned implementation against young crates.** Both columns spend most of these cycles in the same scalar Keccak the control row measures directly, so the gaps live in what surrounds it — sampling, NTT, serialisation, memory traffic. The RustCrypto lattice crates are pre-1.0 and have not had a dedicated performance pass; the NURL stdlib has been profiled and tuned across several releases. These rows have not been root-caused one by one: read them as optimised-vs-not-yet-optimised implementations, with the language contribution bounded by the control row above.
- **Neither column is the fastest known.** The scheme authors' AVX2 assembly implementations beat both columns on the lattice schemes; see the header of `bench/pq.nu` for that comparison.

## Notes

- **Correctness is pinned elsewhere.** Every NURL algorithm here is byte-exact against NIST ACVP vectors (`tools/*_acvp_gate.nu`); this report only measures speed.
- **API-surface caveat (ML-DSA sign).** RustCrypto signs from a pre-expanded signing key (expansion paid once at keygen); NURL's `mldsa_sign` takes the FIPS 204 byte-string secret key and expands per call. The NURL column pays that expansion inside every sign op, the Rust column does not.
- **Randomness.** Keygen, encaps and hedged signing draw per-op OS entropy on both sides (NURL `nurl_rand_fill`, Rust `SysRng`), so the syscall cost is in both columns.
- Single core, loopback-free, allocation costs included. Absolute numbers depend heavily on the host; compare columns within one run, not across machines.

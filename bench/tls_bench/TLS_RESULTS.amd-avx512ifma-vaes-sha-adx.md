# NURL TLS benchmark — NURL vs Rust (rustls / aws-lc-rs) — CPU family `amd-avx512ifma-vaes-sha-adx`

Generated `2026-12-19T07:17:20Z` by `bench/tls_bench/run_tls.sh` (MODE=**full**) on `AMD EPYC 9V45 96-Core Processor`, commit `9fc6dec31864`, [CI run](https://github.com/nurl-lang/nurl/actions/runs/50458398247). **Do not edit by hand** — the next run on this CPU family overwrites it; the index of every family is [`TLS_RESULTS.md`](TLS_RESULTS.md).

Every cost a TLS 1.3 HTTP stack pays — handshakes (full, resumed, per group and certificate), the record layer on small and large responses, and the client side — measured against the stack production Rust deploys: rustls on aws-lc-rs (assembly AES-GCM and X25519, the X25519MLKEM768 hybrid), hyper on tokio, reqwest. The NURL server is the `packages/http` HttpApp, the NURL client `packages/http-client`. Servers pinned to cores `0-0`, the load generator to `1-3`.

## Where to focus

NURL's result as a share of Rust's (100 % = parity; for latencies the inverse, so higher is always better), worst first, on CPU family `amd-avx512ifma-vaes-sha-adx`. The last column is what the measurements below say the gap is made of.

| # | Area | Metric | NURL | Rust | NURL / Rust | Verdict | What the gap is |
|--:|---|---|--:|--:|--:|---|---|
| 1 | server handshake | Full · ECDSA P-256 · X25519MLKEM768 — unloaded latency p50 | 278 µs | 222 µs | 80 % | behind |  |
| 2 | server handshake | Full · RSA-2048 · X25519 — handshakes/s | 2,574/s | 3,222/s | 80 % | behind | server CPU 388 vs 310 µs/handshake: of the 78.1 µs gap, 40.1 µs is primitive crypto (largest: RSA-2048 PSS sign, +38.2 µs), 38.0 µs is protocol / runtime / I/O |
| 3 | server handshake | Resumed · X25519 (psk_dhe_ke) — unloaded latency p50 | 150 µs | 124 µs | 83 % | behind |  |
| 4 | server handshake | Full · ECDSA P-256 · X25519MLKEM768 — handshakes/s | 6,232/s | 7,079/s | 88 % | behind | server CPU 160 vs 141 µs/handshake: of the 19.1 µs gap, 0.47 µs is primitive crypto (largest: X25519 shared, +2.57 µs), 18.6 µs is protocol / runtime / I/O |
| 5 | server handshake | Full · RSA-2048 · X25519 — unloaded latency p50 | 421 µs | 372 µs | 88 % | behind |  |
| 6 | server handshake | Full · ECDSA P-256 · P-256 — handshakes/s | 6,530/s | 6,927/s | 94 % | behind | server CPU 153 vs 144 µs/handshake: of the 8.85 µs gap, 3.36 µs is primitive crypto (largest: P-256 ECDH shared, +5.21 µs), 5.50 µs is protocol / runtime / I/O |
| 7 | server handshake | Full · ECDSA P-256 · X25519 — handshakes/s | 7,977/s | 8,379/s | 95 % | parity | server CPU 125 vs 119 µs/handshake: of the 5.91 µs gap, 0.96 µs is primitive crypto (largest: X25519 shared, +2.57 µs), 4.95 µs is protocol / runtime / I/O |
| 8 | server handshake | Full · ECDSA P-256 · P-256 — unloaded latency p50 | 247 µs | 242 µs | 98 % | parity |  |
| 9 | record layer | Keep-alive 1 KB over TLS — req/s | 110,517/s | 112,548/s | 98 % | parity | TLS adds 0.75 µs CPU per request on NURL, 0.72 µs on Rust (TLS minus plaintext) |
| 10 | record layer | Keep-alive 1 KB plaintext — req/s (baseline) | 120,669/s | 122,714/s | 98 % | parity | not TLS: the HTTP/1.1 server itself |
| 11 | bulk | 1 MB bodies, one connection, AES-128-GCM — MB/s | 3,216 MB/s | 3,259 MB/s | 99 % | parity | server CPU 305 vs 299 ns/KB; the AEAD alone is 51.5 vs 42.3 ns/KB |
| 12 | server handshake | Resumed · X25519 (psk_dhe_ke) — handshakes/s | 9,454/s | 9,248/s | 102 % | parity | server CPU/handshake 105 vs 108 µs |
| 13 | server handshake | Full · ECDSA P-256 · X25519 — unloaded latency p50 | 184 µs | 212 µs | 115 % | ahead |  |
| 14 | client (http-client vs reqwest) | Keep-alive 1 KB — req/s | 35,352/s | 30,505/s | 116 % | ahead |  |
| 15 | client (http-client vs reqwest) | New connection per request, resumed — req/s | 2,384/s | 2,026/s | 118 % | ahead | p50 412 vs 488 µs per request |
| 16 | bulk | 1 MB bodies, one connection, ChaCha20-Poly1305 — MB/s | 1,758 MB/s | 1,435 MB/s | 123 % | ahead | server CPU 449 vs 679 ns/KB; the AEAD alone is 215 vs 353 ns/KB |
| 17 | client (http-client vs reqwest) | New connection per request, full handshake — req/s | 2,316/s | 1,784/s | 130 % | ahead | p50 422 vs 551 µs per request |
| 18 | client (http-client vs reqwest) | Keep-alive 1 MB bodies — MB/s | 2,560 MB/s | 1,844 MB/s | 139 % | ahead |  |

## Server handshakes

Saturation: hs=15 lat=5 ka=10 client=6 prim_runs=3 — a fresh TCP + TLS connection per request (`Connection: close`, 14-byte body), closed loop, client pins one group and AES-128-GCM. *Server CPU / handshake* is the server process's utime + stime over the cell divided by the handshakes completed. *Crypto budget* is the sum of the server's primitives for that handshake from the primitive table (key share + shared secret [+ ML-KEM encaps] [+ signature] + 16× HKDF-Expand-Label); *rest* = CPU − budget: the protocol code, allocation, the runtime and the socket I/O. A server utilisation below 85 % means the generator, not the server, set the rate (†); ‡ marks a cell with fewer than 50 handshakes in the window, too few for a CPU-per-handshake figure.

| Handshake | Server | handshakes/s | server util | CPU / hs (µs) | crypto budget (µs) | rest (µs) | latency p50 / p99 under load (µs) | unloaded p50 (µs) | resumed |
|---|---|--:|--:|--:|--:|--:|--:|--:|--:|
| Full · ECDSA P-256 · X25519 | NURL | 7,977 | 100 % | 125 | 35.6 | 89.5 | 4,238 / 5,306 | 184 | — |
| Full · ECDSA P-256 · X25519 | RUST | 8,379 | 100 % | 119 | 34.6 | 84.6 | 3,996 / 5,782 | 212 | — |
| Resumed · X25519 (psk_dhe_ke) | NURL | 9,454 | 100 % | 105 | 25.6 | 79.9 | 3,504 / 4,242 | 150 | 100 % |
| Resumed · X25519 (psk_dhe_ke) | RUST | 9,248 | 100 % | 108 | 23.7 | 84.3 | 3,925 / 5,411 | 124 | 100 % |
| Full · ECDSA P-256 · P-256 | NURL | 6,530 | 100 % | 153 | 52.4 | 100 | 5,182 / 6,845 | 247 | — |
| Full · ECDSA P-256 · P-256 | RUST | 6,927 | 100 % | 144 | 49.0 | 94.9 | 5,640 / 7,478 | 242 | — |
| Full · ECDSA P-256 · X25519MLKEM768 | NURL | 6,232 | 100 % | 160 | 45.6 | 115 | 5,412 / 7,754 | 278 | — |
| Full · ECDSA P-256 · X25519MLKEM768 | RUST | 7,079 | 100 % | 141 | 45.2 | 95.9 | 5,403 / 7,787 | 222 | — |
| Full · RSA-2048 · X25519 | NURL | 2,574 | 100 % | 388 | 269 | 119 | 12,917 / 20,776 | 421 | — |
| Full · RSA-2048 · X25519 | RUST | 3,222 | 100 % | 310 | 229 | 81.0 | 9,807 / 16,619 | 372 | — |

## Record layer — small keep-alive requests

64 keep-alive connections, `GET /1k` back to back, over TLS (AES-128-GCM) and over plaintext HTTP. *TLS overhead* is the TLS row's server CPU per request minus the plaintext row's: what the record layer costs per request-response pair.

| Server | transport | req/s | server util | CPU / req (µs) | p50 / p99 (µs) | TLS overhead / req (µs) |
|---|---|--:|--:|--:|--:|--:|
| NURL | TLS | 110,517 | 100 % | 9.03 | 577 / 631 | 0.75 |
| NURL | plaintext | 120,669 | 100 % | 8.28 | 526 / 714 |  |
| RUST | TLS | 112,548 | 100 % | 8.86 | 571 / 709 | 0.72 |
| RUST | plaintext | 122,714 | 100 % | 8.14 | 529 / 601 |  |

## Bulk — one connection, 1 MB bodies

One keep-alive connection downloading `/1m` back to back. *ns / KB* is server CPU per KiB delivered; the AEAD row of the primitive table is the floor a userspace record layer can reach. The kTLS row runs the NURL server with `NURL_KTLS=1`; *kTLS engaged* is the kernel's `TlsTxSw` counter over the cell — 0 means the kernel refused (no `tls` module) and the row is userspace again.

| Server | suite | MB/s | server util | server ns / KB | AEAD floor ns / KB | kTLS engaged |
|---|---|--:|--:|--:|--:|--:|
| NURL | aes128 | 3,216 | 96 % | 305 | 51.5 | — |
| NURL | chacha | 1,758 | 77 % | 449 | 215 | — |
| NURL | plain | 6,406 | 93 % | 149 | n/a | — |
| NURL | aes128+ktls | 1,619 | 88 % | 560 | 51.5 | yes |
| RUST | aes128 | 3,259 | 95 % | 299 | 42.3 | — |
| RUST | chacha | 1,435 | 95 % | 679 | 353 | — |
| RUST | plain | 6,300 | 93 % | 151 | n/a | — |

## Client — `packages/http-client` vs reqwest

Both single-threaded and sequential, both against the same Rust server, both offering their defaults (X25519MLKEM768 first). *full*: a new connection per request with resumption off (`http_client_set_resume F` / rustls `Resumption::disabled`), *resume*: a new connection per request offering the cached ticket, *ka*: one pooled keep-alive connection.

| Case | Client | req/s | MB/s | p50 / p99 (µs) | errors |
|---|---|--:|--:|--:|--:|
| full:/ | http-client | 2,316 | 0.03 | 422 / 671 | 0 |
| full:/ | reqwest | 1,784 | 0.02 | 551 / 833 | 0 |
| resume:/ | http-client | 2,384 | 0.03 | 412 / 512 | 0 |
| resume:/ | reqwest | 2,026 | 0.03 | 488 / 555 | 0 |
| ka:/1k | http-client | 35,352 | 36.2 | 27.0 / 41.0 | 0 |
| ka:/1k | reqwest | 30,505 | 31.2 | 32.0 / 44.0 | 0 |
| ka:/1m | http-client | 2,442 | 2,560 | 409 / 459 | 0 |
| ka:/1m | reqwest | 1,759 | 1,844 | 483 / 832 | 0 |

## Primitives — single core

Medians of 3 run(s), `bench_auto` discipline on both sides (ramp until a pass clears 50 ms). NURL is the pure-NURL stdlib; Rust is aws-lc-rs. *NURL kernel* is the implementation the module says it engages on this CPU (`prims --tiers`: `aes_gcm_cpu_tier`, `rsa_cpu_tier`, …).

| Primitive | NURL kernel | NURL µs/op | Rust µs/op | NURL / Rust speed |
|---|---|--:|--:|--:|
| X25519 keygen | `adx` | 5.73 | 4.94 | 86 % |
| X25519 shared | `adx` | 18.3 | 15.7 | 86 % |
| P-256 ECDH keygen | `adx` | 7.00 | 6.45 | 92 % |
| P-256 ECDH shared | `adx` | 33.8 | 28.6 | 85 % |
| ML-KEM-768 encaps | `avx2` | 10.0 | 10.5 | 105 % |
| ECDSA P-256 sign | `adx` | 9.96 | 10.9 | 110 % |
| ECDSA P-256 verify | `adx` | 37.7 | 32.9 | 87 % |
| RSA-2048 PSS sign | `ifma` | 243 | 205 | 84 % |
| HKDF-Expand-Label | `sha-ni` | 0.10 | 0.19 | 191 % |
| SHA-256 16 KB | `sha-ni` | 7.71 | 7.53 | 98 % |
| AES-128-GCM seal 16 KB | `vaes512` | 0.82 | 0.68 | 82 % |
| ChaCha20-Poly1305 seal 16 KB | `avx512` | 3.44 | 5.65 | 164 % |

## Environment

| Item | Value |
|---|---|
| CPU family | `amd-avx512ifma-vaes-sha-adx` (vendor and flags; see bench/tls_bench/README.md) |
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | `AMD EPYC 9V45 96-Core Processor` |
| CPU vendor | `AuthenticAMD` |
| CPU flags (the crypto-relevant ones present) | `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi` |
| Logical cores | `4` |
| Server cores | `0-0` |
| Generator cores | `1-3` |
| Commit | `9fc6dec318640848c42665e571ec04aaee81d2ca` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50458398247 |
| NURL | `v0.104.0-2-g9fc6dec31` |
| NURL_CPU_* masking | `none` |
| OPENSSL_ia32cap (aws-lc's CPUID mask) | `unset` |
| Rust | `rustc 1.100.1 (20ddd0171 2026-11-25)` |
| Cell durations (s) | `hs=15 lat=5 ka=10 client=6 prim_runs=3` |
| rustls | `0.23.46` |
| aws-lc-rs | `1.18.2` |
| hyper | `1.12.0` |
| tokio | `1.54.1` |
| reqwest | `0.12.28` |
| NURL CPU probes | `v3=1 aes=1 vaes=1 vaes512=1 sha=1 adx=1 ifma=1` |

### Reading these numbers

- **Read pairs, not cells.** Both servers ran on the same cores in the same run; a shared CI VM moves absolute numbers between runs by more than it moves the ratio.
- **A ratio belongs to its CPU family.** aws-lc and NURL each pick kernels by CPUID, so the same code can lead on one family and trail on another. Compare this report only with an earlier one of the same family; the index sets the families side by side.
- **CPU per operation is the absolute number.** Rates depend on how many cores the server had; server CPU per handshake / per request / per KB does not, and it is what the crypto budget is subtracted from.
- **The crypto budget is a floor, not a model.** It counts each primitive once at its single-core, warm-cache cost. *Rest* therefore also holds cache misses the microbenchmark does not see — a large *rest* with a small primitive gap points at the protocol code, the allocator or the I/O path.
- **The client rows include the library.** http-client and reqwest are measured as an application calls them (pooling, header handling, response assembly), not as bare TLS.

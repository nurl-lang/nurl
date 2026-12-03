# NURL TLS benchmark — NURL vs Rust (rustls / aws-lc-rs) — CPU family `amd-avx2-vaes-sha-adx`

Generated `2026-12-03T11:48:57Z` by `bench/tls_bench/run_tls.sh` (MODE=**full**) on `AMD EPYC 7763 64-Core Processor`, commit `c22053cb9a5d`, [CI run](https://github.com/nurl-lang/nurl/actions/runs/47098520583). **Do not edit by hand** — the next run on this CPU family overwrites it; the index of every family is [`TLS_RESULTS.md`](TLS_RESULTS.md).

Every cost a TLS 1.3 HTTP stack pays — handshakes (full, resumed, per group and certificate), the record layer on small and large responses, and the client side — measured against the stack production Rust deploys: rustls on aws-lc-rs (assembly AES-GCM and X25519, the X25519MLKEM768 hybrid), hyper on tokio, reqwest. The NURL server is the `packages/http` HttpApp, the NURL client `packages/http-client`. Servers pinned to cores `0-0`, the load generator to `1-3`.

## Where to focus

NURL's result as a share of Rust's (100 % = parity; for latencies the inverse, so higher is always better), worst first, on CPU family `amd-avx2-vaes-sha-adx`. The last column is what the measurements below say the gap is made of.

| # | Area | Metric | NURL | Rust | NURL / Rust | Verdict | What the gap is |
|--:|---|---|--:|--:|--:|---|---|
| 1 | server handshake | Full · RSA-2048 · X25519 — handshakes/s | 1,006/s | 1,158/s | 87 % | behind | server CPU 992 vs 862 µs/handshake: of the 130 µs gap, 102 µs is primitive crypto (largest: RSA-2048 PSS sign, +100 µs), 28.3 µs is protocol / runtime / I/O |
| 2 | server handshake | Full · RSA-2048 · X25519 — unloaded latency p50 | 1,070 µs | 966 µs | 90 % | behind |  |
| 3 | bulk | 1 MB bodies, one connection, ChaCha20-Poly1305 — MB/s | 964 MB/s | 1,065 MB/s | 91 % | behind | server CPU 1,008 vs 901 ns/KB; the AEAD alone is 527 vs 433 ns/KB |
| 4 | server handshake | Full · ECDSA P-256 · P-256 — unloaded latency p50 | 437 µs | 412 µs | 94 % | behind |  |
| 5 | server handshake | Full · ECDSA P-256 · X25519MLKEM768 — unloaded latency p50 | 448 µs | 426 µs | 95 % | parity |  |
| 6 | server handshake | Full · ECDSA P-256 · P-256 — handshakes/s | 3,772/s | 3,892/s | 97 % | parity | server CPU 265 vs 256 µs/handshake: of the 8.16 µs gap, 10.9 µs is primitive crypto (largest: P-256 ECDH shared, +11.0 µs), NURL's protocol / runtime / I/O is 2.78 µs CHEAPER than Rust's |
| 7 | server handshake | Full · ECDSA P-256 · X25519MLKEM768 — handshakes/s | 3,979/s | 4,036/s | 99 % | parity | server CPU 251 vs 247 µs/handshake: of the 3.91 µs gap, 6.44 µs is primitive crypto (largest: ML-KEM-768 encaps, +4.80 µs), NURL's protocol / runtime / I/O is 2.53 µs CHEAPER than Rust's |
| 8 | record layer | Keep-alive 1 KB plaintext — req/s (baseline) | 70,888/s | 71,797/s | 99 % | parity | not TLS: the HTTP/1.1 server itself |
| 9 | server handshake | Full · ECDSA P-256 · X25519 — handshakes/s | 4,519/s | 4,505/s | 100 % | parity | server CPU/handshake 221 vs 221 µs |
| 10 | bulk | 1 MB bodies, one connection, AES-128-GCM — MB/s | 1,538 MB/s | 1,496 MB/s | 103 % | parity | server CPU 551 vs 634 ns/KB; the AEAD alone is 135 vs 246 ns/KB |
| 11 | server handshake | Resumed · X25519 (psk_dhe_ke) — handshakes/s | 5,398/s | 5,039/s | 107 % | ahead | server CPU/handshake 185 vs 198 µs |
| 12 | client (http-client vs reqwest) | Keep-alive 1 MB bodies — MB/s | 932 MB/s | 847 MB/s | 110 % | ahead |  |
| 13 | server handshake | Full · ECDSA P-256 · X25519 — unloaded latency p50 | 346 µs | 384 µs | 111 % | ahead |  |
| 14 | record layer | Keep-alive 1 KB over TLS — req/s | 61,920/s | 55,043/s | 112 % | ahead | TLS adds 1.98 µs CPU per request on NURL, 4.14 µs on Rust (TLS minus plaintext) |
| 15 | server handshake | Resumed · X25519 (psk_dhe_ke) — unloaded latency p50 | 248 µs | 281 µs | 113 % | ahead |  |
| 16 | client (http-client vs reqwest) | New connection per request, resumed — req/s | 1,571/s | 1,264/s | 124 % | ahead | p50 634 vs 781 µs per request |
| 17 | client (http-client vs reqwest) | New connection per request, full handshake — req/s | 1,526/s | 1,163/s | 131 % | ahead | p50 650 vs 850 µs per request |
| 18 | client (http-client vs reqwest) | Keep-alive 1 KB — req/s | 15,423/s | 11,274/s | 137 % | ahead |  |

## Server handshakes

Saturation: hs=15 lat=5 ka=10 client=6 prim_runs=3 — a fresh TCP + TLS connection per request (`Connection: close`, 14-byte body), closed loop, client pins one group and AES-128-GCM. *Server CPU / handshake* is the server process's utime + stime over the cell divided by the handshakes completed. *Crypto budget* is the sum of the server's primitives for that handshake from the primitive table (key share + shared secret [+ ML-KEM encaps] [+ signature] + 16× HKDF-Expand-Label); *rest* = CPU − budget: the protocol code, allocation, the runtime and the socket I/O. A server utilisation below 85 % means the generator, not the server, set the rate (†); ‡ marks a cell with fewer than 50 handshakes in the window, too few for a CPU-per-handshake figure.

| Handshake | Server | handshakes/s | server util | CPU / hs (µs) | crypto budget (µs) | rest (µs) | latency p50 / p99 under load (µs) | unloaded p50 (µs) | resumed |
|---|---|--:|--:|--:|--:|--:|--:|--:|--:|
| Full · ECDSA P-256 · X25519 | NURL | 4,519 | 100 % | 221 | 60.6 | 160 | 7,493 / 9,057 | 346 | — |
| Full · ECDSA P-256 · X25519 | RUST | 4,505 | 100 % | 221 | 59.0 | 162 | 8,190 / 10,510 | 384 | — |
| Resumed · X25519 (psk_dhe_ke) | NURL | 5,398 | 100 % | 185 | 43.1 | 142 | 6,141 / 7,384 | 248 | 100 % |
| Resumed · X25519 (psk_dhe_ke) | RUST | 5,039 | 100 % | 198 | 41.4 | 157 | 7,304 / 9,505 | 281 | 100 % |
| Full · ECDSA P-256 · P-256 | NURL | 3,772 | 100 % | 265 | 94.9 | 170 | 8,992 / 11,249 | 437 | — |
| Full · ECDSA P-256 · P-256 | RUST | 3,892 | 100 % | 256 | 83.9 | 172 | 8,317 / 10,320 | 412 | — |
| Full · ECDSA P-256 · X25519MLKEM768 | NURL | 3,979 | 100 % | 251 | 78.3 | 173 | 8,530 / 10,353 | 448 | — |
| Full · ECDSA P-256 · X25519MLKEM768 | RUST | 4,036 | 100 % | 247 | 71.8 | 175 | 7,987 / 10,499 | 426 | — |
| Full · RSA-2048 · X25519 | NURL | 1,006 | 100 % | 992 | 805 | 187 | 33,019 / 46,458 | 1,070 | — |
| Full · RSA-2048 · X25519 | RUST | 1,158 | 100 % | 862 | 703 | 159 | 27,591 / 39,275 | 966 | — |

## Record layer — small keep-alive requests

64 keep-alive connections, `GET /1k` back to back, over TLS (AES-128-GCM) and over plaintext HTTP. *TLS overhead* is the TLS row's server CPU per request minus the plaintext row's: what the record layer costs per request-response pair.

| Server | transport | req/s | server util | CPU / req (µs) | p50 / p99 (µs) | TLS overhead / req (µs) |
|---|---|--:|--:|--:|--:|--:|
| NURL | TLS | 61,920 | 100 % | 16.1 | 1,033 / 1,171 | 1.98 |
| NURL | plaintext | 70,888 | 100 % | 14.1 | 907 / 978 |  |
| RUST | TLS | 55,043 | 99 % | 18.1 | 1,209 / 1,378 | 4.14 |
| RUST | plaintext | 71,797 | 100 % | 13.9 | 916 / 1,015 |  |

## Bulk — one connection, 1 MB bodies

One keep-alive connection downloading `/1m` back to back. *ns / KB* is server CPU per KiB delivered; the AEAD row of the primitive table is the floor a userspace record layer can reach. The kTLS row runs the NURL server with `NURL_KTLS=1`; *kTLS engaged* is the kernel's `TlsTxSw` counter over the cell — 0 means the kernel refused (no `tls` module) and the row is userspace again.

| Server | suite | MB/s | server util | server ns / KB | AEAD floor ns / KB | kTLS engaged |
|---|---|--:|--:|--:|--:|--:|
| NURL | aes128 | 1,538 | 83 % | 551 | 135 | — |
| NURL | chacha | 964 | 95 % | 1,008 | 527 | — |
| NURL | plain | 4,511 | 92 % | 210 | n/a | — |
| NURL | aes128+ktls | 858 | 70 % | 833 | 135 | yes |
| RUST | aes128 | 1,496 | 93 % | 634 | 246 | — |
| RUST | chacha | 1,065 | 94 % | 901 | 433 | — |
| RUST | plain | 4,113 | 92 % | 229 | n/a | — |

## Client — `packages/http-client` vs reqwest

Both single-threaded and sequential, both against the same Rust server, both offering their defaults (X25519MLKEM768 first). *full*: a new connection per request with resumption off (`http_client_set_resume F` / rustls `Resumption::disabled`), *resume*: a new connection per request offering the cached ticket, *ka*: one pooled keep-alive connection.

| Case | Client | req/s | MB/s | p50 / p99 (µs) | errors |
|---|---|--:|--:|--:|--:|
| full:/ | http-client | 1,526 | 0.02 | 650 / 717 | 0 |
| full:/ | reqwest | 1,163 | 0.02 | 850 / 913 | 0 |
| resume:/ | http-client | 1,571 | 0.02 | 634 / 700 | 0 |
| resume:/ | reqwest | 1,264 | 0.02 | 781 / 870 | 0 |
| ka:/1k | http-client | 15,423 | 15.8 | 62.0 / 89.0 | 0 |
| ka:/1k | reqwest | 11,274 | 11.5 | 85.0 / 113 | 0 |
| ka:/1m | http-client | 889 | 932 | 1,122 / 1,176 | 0 |
| ka:/1m | reqwest | 808 | 847 | 1,197 / 1,724 | 0 |

## Primitives — single core

Medians of 3 run(s), `bench_auto` discipline on both sides (ramp until a pass clears 50 ms). NURL is the pure-NURL stdlib; Rust is aws-lc-rs. *NURL kernel* is the implementation the module says it engages on this CPU (`prims --tiers`: `aes_gcm_cpu_tier`, `rsa_cpu_tier`, …).

| Primitive | NURL kernel | NURL µs/op | Rust µs/op | NURL / Rust speed |
|---|---|--:|--:|--:|
| X25519 keygen | `adx` | 9.61 | 8.70 | 91 % |
| X25519 shared | `adx` | 31.3 | 28.0 | 89 % |
| P-256 ECDH keygen | `adx` | 12.9 | 10.3 | 80 % |
| P-256 ECDH shared | `adx` | 62.3 | 51.2 | 82 % |
| ML-KEM-768 encaps | `avx2` | 17.6 | 12.8 | 73 % |
| ECDSA P-256 sign | `adx` | 17.6 | 17.6 | 101 % |
| ECDSA P-256 verify | `adx` | 67.0 | 57.5 | 86 % |
| RSA-2048 PSS sign | `adx` | 762 | 661 | 87 % |
| HKDF-Expand-Label | `sha-ni` | 0.14 | 0.29 | 218 % |
| SHA-256 16 KB | `sha-ni` | 10.4 | 10.3 | 99 % |
| AES-128-GCM seal 16 KB | `vaes` | 2.17 | 3.93 | 181 % |
| ChaCha20-Poly1305 seal 16 KB | `avx2` | 8.43 | 6.93 | 82 % |

## Environment

| Item | Value |
|---|---|
| CPU family | `amd-avx2-vaes-sha-adx` (vendor and flags; see bench/tls_bench/README.md) |
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | `AMD EPYC 7763 64-Core Processor` |
| CPU vendor | `AuthenticAMD` |
| CPU flags (the crypto-relevant ones present) | `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq` |
| Logical cores | `4` |
| Server cores | `0-0` |
| Generator cores | `1-3` |
| Commit | `c22053cb9a5d472767fe91c33a3574d88e32bc75` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/47098520583 |
| NURL | `v0.97.0-18-gc22053cb9` |
| NURL_CPU_* masking | `none` |
| OPENSSL_ia32cap (aws-lc's CPUID mask) | `unset` |
| Rust | `rustc 1.100.1 (20ddd0171 2026-11-25)` |
| Cell durations (s) | `hs=15 lat=5 ka=10 client=6 prim_runs=3` |
| rustls | `0.23.46` |
| aws-lc-rs | `1.18.2` |
| hyper | `1.12.0` |
| tokio | `1.54.1` |
| reqwest | `0.12.28` |
| NURL CPU probes | `v3=1 aes=1 vaes=1 vaes512=0 sha=1 adx=1 ifma=0` |

### Reading these numbers

- **Read pairs, not cells.** Both servers ran on the same cores in the same run; a shared CI VM moves absolute numbers between runs by more than it moves the ratio.
- **A ratio belongs to its CPU family.** aws-lc and NURL each pick kernels by CPUID, so the same code can lead on one family and trail on another. Compare this report only with an earlier one of the same family; the index sets the families side by side.
- **CPU per operation is the absolute number.** Rates depend on how many cores the server had; server CPU per handshake / per request / per KB does not, and it is what the crypto budget is subtracted from.
- **The crypto budget is a floor, not a model.** It counts each primitive once at its single-core, warm-cache cost. *Rest* therefore also holds cache misses the microbenchmark does not see — a large *rest* with a small primitive gap points at the protocol code, the allocator or the I/O path.
- **The client rows include the library.** http-client and reqwest are measured as an application calls them (pooling, header handling, response assembly), not as bare TLS.

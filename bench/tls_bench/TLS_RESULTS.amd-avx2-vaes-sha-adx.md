# NURL TLS benchmark — NURL vs Rust (rustls / aws-lc-rs) — CPU family `amd-avx2-vaes-sha-adx`

Generated `2026-12-18T14:29:31Z` by `bench/tls_bench/run_tls.sh` (MODE=**full**) on `AMD EPYC 9V74 80-Core Processor`, commit `c07add2ec119`, [CI run](https://github.com/nurl-lang/nurl/actions/runs/50314344022). **Do not edit by hand** — the next run on this CPU family overwrites it; the index of every family is [`TLS_RESULTS.md`](TLS_RESULTS.md).

Every cost a TLS 1.3 HTTP stack pays — handshakes (full, resumed, per group and certificate), the record layer on small and large responses, and the client side — measured against the stack production Rust deploys: rustls on aws-lc-rs (assembly AES-GCM and X25519, the X25519MLKEM768 hybrid), hyper on tokio, reqwest. The NURL server is the `packages/http` HttpApp, the NURL client `packages/http-client`. Servers pinned to cores `0-0`, the load generator to `1-3`.

## Where to focus

NURL's result as a share of Rust's (100 % = parity; for latencies the inverse, so higher is always better), worst first, on CPU family `amd-avx2-vaes-sha-adx`. The last column is what the measurements below say the gap is made of.

| # | Area | Metric | NURL | Rust | NURL / Rust | Verdict | What the gap is |
|--:|---|---|--:|--:|--:|---|---|
| 1 | server handshake | Full · RSA-2048 · X25519 — handshakes/s | 946/s | 1,055/s | 90 % | behind | server CPU 1,055 vs 946 µs/handshake: of the 110 µs gap, 89.2 µs is primitive crypto (largest: RSA-2048 PSS sign, +87.5 µs), 20.5 µs is protocol / runtime / I/O |
| 2 | bulk | 1 MB bodies, one connection, ChaCha20-Poly1305 — MB/s | 785 MB/s | 876 MB/s | 90 % | behind | server CPU 1,026 vs 1,105 ns/KB; the AEAD alone is 600 vs 496 ns/KB |
| 3 | server handshake | Full · RSA-2048 · X25519 — unloaded latency p50 | 1,145 µs | 1,075 µs | 94 % | behind |  |
| 4 | record layer | Keep-alive 1 KB plaintext — req/s (baseline) | 77,338/s | 79,819/s | 97 % | parity | not TLS: the HTTP/1.1 server itself |
| 5 | server handshake | Full · ECDSA P-256 · X25519MLKEM768 — handshakes/s | 4,137/s | 4,124/s | 100 % | parity | server CPU/handshake 241 vs 242 µs |
| 6 | record layer | Keep-alive 1 KB over TLS — req/s | 70,419/s | 69,803/s | 101 % | parity | TLS adds 1.21 µs CPU per request on NURL, 1.73 µs on Rust (TLS minus plaintext) |
| 7 | server handshake | Full · ECDSA P-256 · P-256 — handshakes/s | 4,025/s | 3,981/s | 101 % | parity | server CPU/handshake 248 vs 251 µs |
| 8 | server handshake | Full · ECDSA P-256 · X25519 — handshakes/s | 4,925/s | 4,804/s | 103 % | parity | server CPU/handshake 203 vs 207 µs |
| 9 | server handshake | Full · ECDSA P-256 · X25519MLKEM768 — unloaded latency p50 | 464 µs | 477 µs | 103 % | parity |  |
| 10 | server handshake | Full · ECDSA P-256 · P-256 — unloaded latency p50 | 443 µs | 456 µs | 103 % | parity |  |
| 11 | server handshake | Resumed · X25519 (psk_dhe_ke) — unloaded latency p50 | 246 µs | 255 µs | 104 % | parity |  |
| 12 | client (http-client vs reqwest) | Keep-alive 1 MB bodies — MB/s | 980 MB/s | 906 MB/s | 108 % | ahead |  |
| 13 | server handshake | Resumed · X25519 (psk_dhe_ke) — handshakes/s | 5,910/s | 5,359/s | 110 % | ahead | server CPU/handshake 169 vs 186 µs |
| 14 | server handshake | Full · ECDSA P-256 · X25519 — unloaded latency p50 | 356 µs | 396 µs | 111 % | ahead |  |
| 15 | client (http-client vs reqwest) | New connection per request, resumed — req/s | 1,566/s | 1,249/s | 125 % | ahead | p50 637 vs 793 µs per request |
| 16 | bulk | 1 MB bodies, one connection, AES-128-GCM — MB/s | 1,275 MB/s | 999 MB/s | 128 % | ahead | server CPU 658 vs 980 ns/KB; the AEAD alone is 146 vs 274 ns/KB |
| 17 | client (http-client vs reqwest) | New connection per request, full handshake — req/s | 1,520/s | 1,131/s | 134 % | ahead | p50 655 vs 875 µs per request |
| 18 | client (http-client vs reqwest) | Keep-alive 1 KB — req/s | 22,389/s | 15,912/s | 141 % | ahead |  |

## Server handshakes

Saturation: hs=15 lat=5 ka=10 client=6 prim_runs=3 — a fresh TCP + TLS connection per request (`Connection: close`, 14-byte body), closed loop, client pins one group and AES-128-GCM. *Server CPU / handshake* is the server process's utime + stime over the cell divided by the handshakes completed. *Crypto budget* is the sum of the server's primitives for that handshake from the primitive table (key share + shared secret [+ ML-KEM encaps] [+ signature] + 16× HKDF-Expand-Label); *rest* = CPU − budget: the protocol code, allocation, the runtime and the socket I/O. A server utilisation below 85 % means the generator, not the server, set the rate (†); ‡ marks a cell with fewer than 50 handshakes in the window, too few for a CPU-per-handshake figure.

| Handshake | Server | handshakes/s | server util | CPU / hs (µs) | crypto budget (µs) | rest (µs) | latency p50 / p99 under load (µs) | unloaded p50 (µs) | resumed |
|---|---|--:|--:|--:|--:|--:|--:|--:|--:|
| Full · ECDSA P-256 · X25519 | NURL | 4,925 | 100 % | 203 | 66.2 | 136 | 6,898 / 8,403 | 356 | — |
| Full · ECDSA P-256 · X25519 | RUST | 4,804 | 100 % | 207 | 65.8 | 142 | 7,667 / 9,982 | 396 | — |
| Resumed · X25519 (psk_dhe_ke) | NURL | 5,910 | 100 % | 169 | 47.9 | 121 | 5,628 / 6,701 | 246 | 100 % |
| Resumed · X25519 (psk_dhe_ke) | RUST | 5,359 | 100 % | 186 | 46.2 | 140 | 6,879 / 8,776 | 255 | 100 % |
| Full · ECDSA P-256 · P-256 | NURL | 4,025 | 100 % | 248 | 98.8 | 149 | 8,430 / 10,682 | 443 | — |
| Full · ECDSA P-256 · P-256 | RUST | 3,981 | 100 % | 251 | 92.7 | 158 | 8,122 / 10,890 | 456 | — |
| Full · ECDSA P-256 · X25519MLKEM768 | NURL | 4,137 | 100 % | 241 | 85.0 | 156 | 8,208 / 10,151 | 464 | — |
| Full · ECDSA P-256 · X25519MLKEM768 | RUST | 4,124 | 100 % | 242 | 81.6 | 160 | 7,840 / 10,555 | 477 | — |
| Full · RSA-2048 · X25519 | NURL | 946 | 100 % | 1,055 | 877 | 178 | 35,693 / 50,156 | 1,145 | — |
| Full · RSA-2048 · X25519 | RUST | 1,055 | 100 % | 946 | 788 | 158 | 30,251 / 46,442 | 1,075 | — |

## Record layer — small keep-alive requests

64 keep-alive connections, `GET /1k` back to back, over TLS (AES-128-GCM) and over plaintext HTTP. *TLS overhead* is the TLS row's server CPU per request minus the plaintext row's: what the record layer costs per request-response pair.

| Server | transport | req/s | server util | CPU / req (µs) | p50 / p99 (µs) | TLS overhead / req (µs) |
|---|---|--:|--:|--:|--:|--:|
| NURL | TLS | 70,419 | 100 % | 14.1 | 902 / 1,009 | 1.21 |
| NURL | plaintext | 77,338 | 100 % | 12.9 | 831 / 903 |  |
| RUST | TLS | 69,803 | 100 % | 14.3 | 924 / 1,034 | 1.73 |
| RUST | plaintext | 79,819 | 100 % | 12.5 | 812 / 904 |  |

## Bulk — one connection, 1 MB bodies

One keep-alive connection downloading `/1m` back to back. *ns / KB* is server CPU per KiB delivered; the AEAD row of the primitive table is the floor a userspace record layer can reach. The kTLS row runs the NURL server with `NURL_KTLS=1`; *kTLS engaged* is the kernel's `TlsTxSw` counter over the cell — 0 means the kernel refused (no `tls` module) and the row is userspace again.

| Server | suite | MB/s | server util | server ns / KB | AEAD floor ns / KB | kTLS engaged |
|---|---|--:|--:|--:|--:|--:|
| NURL | aes128 | 1,275 | 82 % | 658 | 146 | — |
| NURL | chacha | 785 | 79 % | 1,026 | 600 | — |
| NURL | plain | 3,671 | 95 % | 264 | n/a | — |
| NURL | aes128+ktls | 867 | 66 % | 777 | 146 | yes |
| RUST | aes128 | 999 | 96 % | 980 | 274 | — |
| RUST | chacha | 876 | 94 % | 1,105 | 496 | — |
| RUST | plain | 3,712 | 94 % | 260 | n/a | — |

## Client — `packages/http-client` vs reqwest

Both single-threaded and sequential, both against the same Rust server, both offering their defaults (X25519MLKEM768 first). *full*: a new connection per request with resumption off (`http_client_set_resume F` / rustls `Resumption::disabled`), *resume*: a new connection per request offering the cached ticket, *ka*: one pooled keep-alive connection.

| Case | Client | req/s | MB/s | p50 / p99 (µs) | errors |
|---|---|--:|--:|--:|--:|
| full:/ | http-client | 1,520 | 0.02 | 655 / 717 | 0 |
| full:/ | reqwest | 1,131 | 0.02 | 875 / 921 | 0 |
| resume:/ | http-client | 1,566 | 0.02 | 637 / 689 | 0 |
| resume:/ | reqwest | 1,249 | 0.02 | 793 / 835 | 0 |
| ka:/1k | http-client | 22,389 | 22.9 | 43.0 / 65.0 | 0 |
| ka:/1k | reqwest | 15,912 | 16.3 | 60.0 / 85.0 | 0 |
| ka:/1m | http-client | 935 | 980 | 1,067 / 1,104 | 0 |
| ka:/1m | reqwest | 864 | 906 | 1,149 / 1,220 | 0 |

## Primitives — single core

Medians of 3 run(s), `bench_auto` discipline on both sides (ramp until a pass clears 50 ms). NURL is the pure-NURL stdlib; Rust is aws-lc-rs. *NURL kernel* is the implementation the module says it engages on this CPU (`prims --tiers`: `aes_gcm_cpu_tier`, `rsa_cpu_tier`, …).

| Primitive | NURL kernel | NURL µs/op | Rust µs/op | NURL / Rust speed |
|---|---|--:|--:|--:|
| X25519 keygen | `adx` | 10.6 | 10.0 | 95 % |
| X25519 shared | `adx` | 35.0 | 31.3 | 89 % |
| P-256 ECDH keygen | `adx` | 13.3 | 11.5 | 86 % |
| P-256 ECDH shared | `adx` | 64.8 | 56.7 | 87 % |
| ML-KEM-768 encaps | `avx2` | 18.8 | 15.9 | 84 % |
| ECDSA P-256 sign | `adx` | 18.3 | 19.6 | 107 % |
| ECDSA P-256 verify | `adx` | 71.5 | 64.3 | 90 % |
| RSA-2048 PSS sign | `adx` | 829 | 742 | 89 % |
| HKDF-Expand-Label | `sha-ni` | 0.15 | 0.31 | 205 % |
| SHA-256 16 KB | `sha-ni` | 11.8 | 11.7 | 99 % |
| AES-128-GCM seal 16 KB | `vaes` | 2.34 | 4.39 | 188 % |
| ChaCha20-Poly1305 seal 16 KB | `avx2` | 9.60 | 7.93 | 83 % |

## Environment

| Item | Value |
|---|---|
| CPU family | `amd-avx2-vaes-sha-adx` (vendor and flags; see bench/tls_bench/README.md) |
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | `AMD EPYC 9V74 80-Core Processor` |
| CPU vendor | `AuthenticAMD` |
| CPU flags (the crypto-relevant ones present) | `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq` |
| Logical cores | `4` |
| Server cores | `0-0` |
| Generator cores | `1-3` |
| Commit | `c07add2ec119bf4828877aa124145d97c5531382` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50314344022 |
| NURL | `v0.103.0-92-gc07add2ec` |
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

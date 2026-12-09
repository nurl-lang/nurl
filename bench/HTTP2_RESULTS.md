# NURL HTTP/2-server peer-comparison

Generated `2026-12-09T03:36:29Z` by `bench/run_http2.sh`. **Do not edit by hand** — the next run overwrites it.

The HTTP/2 companion of [`HTTP_RESULTS.md`](HTTP_RESULTS.md) (which stays HTTP/1.1-only). Each implementation accepts a connection, speaks HTTP/2 (RFC 9113 + HPACK, RFC 7541) and answers every request on every stream with the same 14-byte `Hello, World!\n` body (`text/plain`). Section 1 is cleartext HTTP/2 with prior knowledge (§3.4 — the `PRI * HTTP/2.0` preface, what `curl --http2-prior-knowledge`, `h2load` and `oha --http2` send); section 2 negotiates `h2` over ALPN (§3.3) on a self-signed EC (P-256) certificate, which `oha` accepts with `--insecure`.

The NURL server is `bench/http_server.nu` **unchanged from the HTTP/1.1 benchmark**: the `packages/http` HttpApp facade in `http_app_async` mode serves both protocols on every listener — ALPN decides over TLS, the connection preface decides on cleartext. The Rust peer drives hyper's `http2` connection builder on tokio (rustls with ALPN `h2` for TLS); the Node peer is the built-in `node:http2` module (`allowHTTP1: false` for TLS).

**Cells are `C x P`: C connections, each carrying P concurrent streams** (`oha --http2 -c C -p P`), so C x P requests are in flight. `1 x 100` is one connection multiplexing a hundred streams — HTTP/2's own axis, which HTTP/1.1 has no equivalent for; `50 x 1` is fifty connections with one stream each, the closest thing to the HTTP/1.1 `C = 50` cell.

**Read the throughput columns, not the latency columns, at high in-flight counts.** These are *closed-loop* measurements: `oha` fires the next request on a stream the instant the previous one returns. If a server's in-flight work saturates below C x P, the extra requests queue inside `oha` and never reach the server, so `req/s` is the server's true saturation throughput but the latency percentiles describe only the requests in flight. Such cells are marked ‡ and left un-bold. The effective in-flight count is `req/s x mean-latency` (Little's law).

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1018-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077520 KiB |
| Commit | `a098bece1dcf9a36ad8d9801f4dc80cf2523a2a8` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48221435053 |
| NURL | `v0.99.0-32-ga098bece1` |
| Rust | rustc 1.100.1 (20ddd0171 2026-11-25) |
| Node | v24.22.3 |
| Load generator | oha 1.8.0 |

| Setting | Value |
|---|---|
| Throughput/latency | median of 3 x 10 s closed-loop runs |
| Cells (C x P) | 1x1 , 1x10 , 1x100 , 10x1 , 10x10 , 50x1 , 50x10 |
| TLS cert | self-signed EC P-256, `CN=localhost`, ALPN `h2` |

## 1. Cleartext HTTP/2 (h2c, prior knowledge)

|              | Server  | 1 x 1 | 1 x 10 | 1 x 100 | 10 x 1 | 10 x 10 | 50 x 1 | 50 x 10 |
|--------------|---------|--------:|--------:|--------:|--------:|--------:|--------:|--------:|
| **req/s**    | NURL    | 33 069 | **112 315** | **245 495** | 144 717 | **338 628** | 166 228 | **361 976** |
|              | Rust    | **36 398** | 9 069 | 26 445 | **147 315** | 102 105 | **171 251** | 278 558 |
|              | Node    | 28 367 | 75 889 | 115 473 | 68 875 | 103 759 | 66 305 | 98 401 |
| **p50 (ms)** | NURL    | 0.04 | **0.09** | **0.39** | **0.06** | 0.26 | **0.27** | **1.20** |
|              | Rust    | **0.02** | **0.09** | 0.58 | 0.07 | **0.17** | 0.29 | 1.72 |
|              | Node    | 0.03 | 0.12 | 0.74 | 0.13 | 0.84 | 0.71 | 4.79 |
| **p99 (ms)** | NURL    | **0.06** | **0.12** | **0.68** | 0.19 | **0.77** | 0.75 | 4.22 |
|              | Rust    | **0.06** | 40.92 | 41.79 | **0.14** | 40.81 | **0.54** | **3.46** |
|              | Node    | **0.06** | 0.17 | 5.19 | 0.30 | 5.05 | 1.25 | 14.97 |

### NURL, same server and listener: HTTP/2 (P = 1) vs HTTP/1.1

The same binary, the same port, `oha` with and without `--http2`. The gap is the protocol's own cost — framing, HPACK, flow-control bookkeeping — with everything else held equal.

| C | HTTP/2 req/s | HTTP/1.1 req/s | HTTP/2 / HTTP/1.1 | HTTP/2 p50 (ms) | HTTP/1.1 p50 (ms) |
|--:|------------:|--------------:|------------------:|----------------:|-----------------:|
| 1 | 33 069 | 43 208 | 0.77x | 0.04 | 0.01 |
| 10 | 144 717 | 211 883 | 0.68x | 0.06 | 0.04 |
| 50 | 166 228 | 246 428 | 0.67x | 0.27 | 0.19 |

## 2. HTTP/2 over TLS (ALPN h2)

|              | Server  | 1 x 1 | 1 x 10 | 1 x 100 | 10 x 1 | 10 x 10 | 50 x 1 | 50 x 10 |
|--------------|---------|--------:|--------:|--------:|--------:|--------:|--------:|--------:|
| **req/s**    | NURL    | **32 375** | **100 229** | **211 545** | 129 812 | **286 146** | 140 109 | **306 600** |
|              | Rust    | 31 842 | 9 556 | 33 253 | **133 103** | 123 807 | **153 038** | 244 536 |
|              | Node    | 24 745 | 71 469 | 112 224 | 55 717 | 92 407 | 49 042 | 81 354 |
| **p50 (ms)** | NURL    | **0.02** | 0.10 | **0.45** | **0.06** | 0.30 | **0.32** | **1.46** |
|              | Rust    | 0.04 | **0.09** | 0.58 | 0.07 | **0.25** | **0.32** | 1.97 |
|              | Node    | 0.05 | 0.13 | 0.76 | 0.17 | 1.01 | 0.92 | 5.77 |
| **p99 (ms)** | NURL    | **0.06** | **0.13** | **0.67** | 0.21 | **0.88** | 0.84 | 4.53 |
|              | Rust    | **0.06** | 40.86 | 41.73 | **0.15** | 40.56 | **0.61** | **3.85** |
|              | Node    | 0.07 | 0.28 | 5.02 | 0.37 | 5.50 | 1.45 | 17.77 |

### NURL, same server and listener: HTTP/2 (P = 1) vs HTTP/1.1

The same binary, the same port, `oha` with and without `--http2`. The gap is the protocol's own cost — framing, HPACK, flow-control bookkeeping — with everything else held equal.

| C | HTTP/2 req/s | HTTP/1.1 req/s | HTTP/2 / HTTP/1.1 | HTTP/2 p50 (ms) | HTTP/1.1 p50 (ms) |
|--:|------------:|--------------:|------------------:|----------------:|-----------------:|
| 1 | 32 375 | 44 685 | 0.72x | 0.02 | 0.01 |
| 10 | 129 812 | 187 805 | 0.69x | 0.06 | 0.05 |
| 50 | 140 109 | 192 465 | 0.73x | 0.32 | 0.25 |

(Best per column in **bold**; latency winners are chosen only among non-starved cells. ‡ = closed-loop starved. `n/a` = tool absent; `FAIL` = the server did not complete that cell.)

## Notes

- **No connection-setup-rate table here.** `oha --disable-keepalive` has no effect on its HTTP/2 client (it keeps the C connections and reuses them), so the per-connection cost cannot be measured with this generator. The TLS handshake is protocol-independent; its rate is in `HTTP_RESULTS.md` §3. What HTTP/2 adds on top of it is one SETTINGS exchange per connection.
- Rust serves TLS through `tokio-rustls` (ALPN `h2`); Node through `http2.createSecureServer`. Each uses its conventional stack, so the columns compare deployments, not just ciphers.
- HTTP/2 conformance is not this report's job: `tools/h2spec_gate.sh` runs h2spec (146/146, strict 147/147) against the same NURL HttpApp in CI. A fast server that fails h2spec would not be listed as a win.
- Loopback only, 14-byte body. Absolute numbers depend heavily on the host; compare columns within one run, not across machines, and compare against `HTTP_RESULTS.md` only when both were produced on the same runner class.

### Planned rigor

1. **Open-loop latency.** A fixed-rate generator (`oha -q --latency-correction --http2`) at 50/80/95 % of each server's measured throughput, reporting p50/p99/p99.9 — the `bench/http_torture` treatment, for HTTP/2.
2. **Realistic bodies.** 1 KB / 16 KB / 1 MB responses, where DATA framing, flow-control windows and the per-stream WINDOW_UPDATE traffic start to matter; a 14-byte body measures HEADERS + HPACK.
3. **Core isolation** (server and generator on disjoint cores) and **CPU-time per request**, as in the torture harness.

# HTTP torture — NURL vs Rust (hyper/rustls)

Open-loop, coordinated-omission corrected (`oha -q --latency-correction`). Server pinned to cores `0-1`, generator to `2-3`. Both peers serve byte-identical bodies. MODE=**full**.

- Host: **GitHub Actions ubuntu-latest runner** — `Linux 7.0.0-1024-azure` — AMD EPYC 9V45 96-Core Processor (4 CPUs)
- CPU family `amd-avx512ifma-vaes-sha-adx` (bench/cpu_env.py) — flags: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
- NURL: `v0.104.0-25-g3b98fa675`  ·  Rust peer: rustc `1.100.1`, hyper 1.11.1, rustls 0.23.43, tokio 1.53.1  ·  oha: `oha 1.8.0`  ·  commit `3b98fa675`
- Run: https://github.com/nurl-lang/nurl/actions/runs/50549077195
- Sustainable capacity = highest offered rate with achieved ≥ 97% of target and p99 ≤ 50 ms.
- **†** the VM's steal passed 2 % of the cell's window (a stall coordinated-omission correction charges to the server being measured). **‡** the generator used ≥ 90 % of its cores (`2-3`): the rate is oha's ceiling, not the server's. On a capacity cell a mark means the run at the knee carried it. **errors**: server-attributable count and its commonest type, then the harness artefacts in brackets — the full list is under *Errors by type*.

### Body 1k — sustainable capacity & tail under load

The 80 % cell is 3 runs: p50 / p99 / p99.9 as median [min–max] (ms). Measured first: NURL.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 120000 | 0.525/2.333/9.934 | 0.880 / 5.81 [2.98–6.77] / 23.08 [10.66–25.41] | 0.957/26.722/61.678 | 11.15 / 10.46 / 9.75 | 0 (+23 harness: deadline) |
| RUST | 168000 ‡ | 0.697/2.938/27.441 | 1.075 / 34.35 [13.55–42.24] / 69.03 [41.36–73.08] | 1.242/82.860/92.082 | 9.16 / 9.40 / 9.44 | 0 (+26 harness: deadline) |

### Body 16k — sustainable capacity & tail under load

The 80 % cell is 3 runs: p50 / p99 / p99.9 as median [min–max] (ms). Measured first: RUST.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 124000 | 0.583/3.914/22.371 | 1.049 / 3.91 [3.76–12.83] / 21.49 [9.69–38.37] | 1.603/67.968/98.733 | 12.79 / 12.35 / 12.89 | 0 (+20 harness: deadline) |
| RUST | 136000 ‡ | 0.717/2.244/7.180 | 1.252 / 23.98 [22.80–49.56] / 57.22 [48.08–65.78] | 1.632/105.730/133.258 ‡ | 12.28 / 11.98 / 12.29 | 0 (+23 harness: deadline) |

### Body 1m — sustainable capacity & tail under load

Measured first: NURL.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 6500 | 0.418/1.603/7.189 | 0.552/2.373/14.799 | 0.678/16.078/55.778 | 166.77 / 165.88 / 173.29 | 0 (+7 harness: deadline) |
| RUST | 6250 | 0.312/1.338/5.520 | 0.391/4.889/25.741 | 0.539/15.380/55.879 | 173.13 / 170.41 / 170.21 | 0 (+15 harness: deadline) |

### Body 1k — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 33831 ‡ | 2.934/3.687/6.167 | 1.0000 | 0 (+98 harness: deadline) |
| RUST | 33528 ‡ | 2.926/3.652/6.527 | 1.0000 | 0 (+95 harness: deadline) |

### Body 16k — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 32560 ‡ | 3.071/3.550/7.109 | 1.0000 | 0 (+90 harness: deadline) |
| RUST | 31891 ‡ | 3.076/3.757/7.092 | 1.0000 | 0 (+93 harness: deadline) |

### Body 1m — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 6019 ‡ | 16.649/18.133/21.451 | 1.0000 | 0 (+95 harness: deadline) |
| RUST | 5943 ‡ | 16.867/18.370/25.991 | 1.0000 | 0 (+98 harness: deadline) |

### Slowloris — 200 trickle clients held open, fast-client latency meanwhile (16k)

| Server | fast-client req/s | p50/p99 (ms) | survived | errors |
|---|--:|--:|:--:|--:|
| NURL | 178759 ‡ | 0.111/0.159 | yes | 0 (+16 harness: deadline) |
| RUST | 174364 ‡ | 0.116/0.156 | yes | 0 (+18 harness: deadline) |

### Keep-alive scale — 2000 concurrent keep-alive connections (1k body)

| Server | conns | req/s | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|--:|
| NURL | 2000 | 110642 ‡ | 17.908/20.669/47.327 | 1.0000 | 0 (+1695 harness: deadline) |
| RUST | 2000 | 111063 ‡ | 17.927/22.537/31.509 | 1.0000 | 0 (+1713 harness: deadline) |

### TLS 1.3 session resumption — does a reconnect skip the full handshake?

| Server | resumption supported? | ticket | reconnect |
|---|:--:|:--:|:--:|
| NURL | yes | ticket issued | yes (Reused) |
| RUST | yes | ticket issued | yes (Reused) |

### Soak — 600s open-loop at 80% of capacity (16k), sampled every 10s

| Server | req/s | p50/p99/p99.9 (ms) | ok | errors | RSS KiB start→end (max) | RSS KiB/min | CPU % of a core | open fds start→end (max) | steal > 2 % |
|---|--:|--:|--:|--:|--:|--:|--:|--:|---|
| NURL | 63032 § | 0.707/10.439/563.369 | 1.0000 | 0 (+9 harness: deadline) | 4860→8396 (max 8972) | +27.6 | 82 | 9→9 (max 409) | none |
| RUST | 63032 § | 0.587/7.072/394.999 | 1.0000 | 0 (+3 harness: deadline) | 4848→9236 (max 10212) | +29.1 | 74 | 9→9 (max 409) | none |

**§** offered 63033 req/s, not 80 % of capacity: oha keeps every request's result until the run ends (~200 B each), and 600 s at the higher rate would not fit in 50 % of the host's available memory. Capped: NURL, RUST.

---

### Errors by type

Harness artefacts are errors the measurement makes (`deadline`, `EMFILE`, `EADDRNOTAVAIL`); every other message counts against the server. Server-attributable errors in this run: **0**.

| Cell | Server | Kind | Error | Count |
|---|---|---|---|--:|
| 1k capacity search | NURL | harness | aborted due to deadline | 21 |
| 1k load 50% | NURL | harness | aborted due to deadline | 2 |
| 1k load 80% | NURL | harness | aborted due to deadline | 18 |
| 1k load 95% | NURL | harness | aborted due to deadline | 3 |
| 1k capacity search | RUST | harness | aborted due to deadline | 79 |
| 1k load 50% | RUST | harness | aborted due to deadline | 10 |
| 1k load 80% | RUST | harness | aborted due to deadline | 13 |
| 1k load 95% | RUST | harness | aborted due to deadline | 3 |
| 16k capacity search | RUST | harness | aborted due to deadline | 96 |
| 16k load 50% | RUST | harness | aborted due to deadline | 3 |
| 16k load 80% | RUST | harness | aborted due to deadline | 15 |
| 16k load 95% | RUST | harness | aborted due to deadline | 5 |
| 16k capacity search | NURL | harness | aborted due to deadline | 36 |
| 16k load 50% | NURL | harness | aborted due to deadline | 7 |
| 16k load 80% | NURL | harness | aborted due to deadline | 12 |
| 16k load 95% | NURL | harness | aborted due to deadline | 1 |
| 1m capacity search | NURL | harness | aborted due to deadline | 68 |
| 1m load 50% | NURL | harness | aborted due to deadline | 2 |
| 1m load 80% | NURL | harness | aborted due to deadline | 2 |
| 1m load 95% | NURL | harness | aborted due to deadline | 3 |
| 1m capacity search | RUST | harness | aborted due to deadline | 63 |
| 1m load 50% | RUST | harness | aborted due to deadline | 6 |
| 1m load 80% | RUST | harness | aborted due to deadline | 3 |
| 1m load 95% | RUST | harness | aborted due to deadline | 6 |
| 1k churn | RUST | harness | aborted due to deadline | 95 |
| 1k churn | NURL | harness | aborted due to deadline | 98 |
| 16k churn | NURL | harness | aborted due to deadline | 90 |
| 16k churn | RUST | harness | aborted due to deadline | 93 |
| 1m churn | RUST | harness | aborted due to deadline | 98 |
| 1m churn | NURL | harness | aborted due to deadline | 95 |
| slowloris | NURL | harness | aborted due to deadline | 16 |
| slowloris | RUST | harness | aborted due to deadline | 18 |
| keep-alive scale | RUST | harness | aborted due to deadline | 1713 |
| keep-alive scale | NURL | harness | aborted due to deadline | 1695 |
| soak | NURL | harness | aborted due to deadline | 9 |
| soak | RUST | harness | aborted due to deadline | 3 |

### Environment per cell (max over the cell's runs, % of the window)

| Cell | Server | steal | iowait | generator CPU |
|---|---|--:|--:|--:|
| 1k capacity search | NURL | 0.0 | 0.0 | 77 |
| 1k load 50% | NURL | 0.0 | 0.0 | 43 |
| 1k load 80% | NURL | 0.0 | 0.0 | 62 |
| 1k load 95% | NURL | 0.0 | 0.0 | 67 |
| 1k capacity search | RUST | 0.0 | 0.0 | 97 |
| 1k load 50% | RUST | 0.0 | 0.0 | 50 |
| 1k load 80% | RUST | 0.0 | 0.0 | 79 |
| 1k load 95% | RUST | 0.0 | 0.0 | 89 |
| 16k capacity search | RUST | 0.0 | 0.0 | 98 |
| 16k load 50% | RUST | 0.0 | 0.0 | 53 |
| 16k load 80% | RUST | 0.0 | 0.0 | 82 |
| 16k load 95% | RUST | 0.0 | 0.0 | 93 |
| 16k capacity search | NURL | 0.0 | 0.0 | 90 |
| 16k load 50% | NURL | 0.0 | 0.0 | 47 |
| 16k load 80% | NURL | 0.0 | 0.0 | 72 |
| 16k load 95% | NURL | 0.0 | 0.0 | 86 |
| 1m capacity search | NURL | 0.0 | 0.0 | 62 |
| 1m load 50% | NURL | 0.0 | 0.0 | 29 |
| 1m load 80% | NURL | 0.0 | 0.0 | 41 |
| 1m load 95% | NURL | 0.0 | 0.0 | 50 |
| 1m capacity search | RUST | 0.0 | 0.0 | 68 |
| 1m load 50% | RUST | 0.0 | 0.0 | 27 |
| 1m load 80% | RUST | 0.0 | 0.0 | 39 |
| 1m load 95% | RUST | 0.0 | 0.0 | 45 |
| 1k churn | RUST | 0.0 | 0.0 | 99 |
| 1k churn | NURL | 0.0 | 0.0 | 99 |
| 16k churn | NURL | 0.0 | 0.0 | 99 |
| 16k churn | RUST | 0.0 | 0.0 | 99 |
| 1m churn | RUST | 0.0 | 0.0 | 100 |
| 1m churn | NURL | 0.0 | 0.0 | 100 |
| slowloris | NURL | 0.0 | 0.0 | 98 |
| slowloris | RUST | 0.0 | 0.0 | 98 |
| keep-alive scale | RUST | 0.0 | 0.0 | 99 |
| keep-alive scale | NURL | 0.0 | 0.0 | 99 |
| soak | NURL | 0.0 | 0.0 | 51 |
| soak | RUST | 0.0 | 0.0 | 47 |

### Wall time per dimension

| Dimension | wall |
|---|--:|
| build | 0 min 53 s |
| settle | 2 min 0 s |
| loadlevels | 13 min 39 s |
| churn | 2 min 2 s |
| slowloris | 0 min 18 s |
| keepalive | 0 min 41 s |
| tls_resume | 0 min 3 s |
| soak | 20 min 17 s |
| **all** | **39 min 54 s** |

### Reading these numbers

- **A ‡ on a 1 KB capacity is the generator's ceiling, not the server's.** When both servers report a ‡ capacity, that is `oha` on 2-3 hitting its own generation limit — the honest conclusion is "both faster than this host can drive".
- **Read the body-size axis as the data path.** A difference that grows from 1 KB to 16 KB to 1 MB is a per-byte cost, not a per-request one; the CPU-per-request column makes it visible directly. The two such costs this harness found — the response body copied into the connection's wire buffer before the write, and the handler's buffer copied into the response — are gone (head and body leave in one `sendmsg`; a response can borrow a caller-owned body).
- **A tail claim needs the spread.** The 80 % cell of 1 KB and 16 KB is several runs; a difference inside their [min–max] ranges is not a difference.
- **Read the soak's drift, not its tail.** A † names a stall the VM's host caused, which coordinated-omission correction back-charges to the server being measured. The RSS slope and the fd counts are the server-specific signal (bounded per-connection buffers, freed at connection close).

# HTTP torture — NURL vs Rust (hyper/rustls)

Open-loop, coordinated-omission corrected (`oha -q --latency-correction`). Server pinned to cores `0-1`, generator to `2-3`. Both peers serve byte-identical bodies. MODE=**full**.

- Host: **GitHub Actions ubuntu-latest runner** — `Linux 7.0.0-1020-azure` — AMD EPYC 7763 64-Core Processor (4 CPUs)
- CPU family `amd-avx2-vaes-sha-adx` (bench/cpu_env.py) — flags: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
- NURL: `v0.97.0-18-gc22053cb9`  ·  Rust peer: rustc `1.100.1`, hyper 1.11.1, rustls 0.23.43, tokio 1.53.1  ·  oha: `oha 1.8.0`  ·  commit `c22053cb9`
- Run: https://github.com/nurl-lang/nurl/actions/runs/47098568918
- Sustainable capacity = highest offered rate with achieved ≥ 97% of target and p99 ≤ 50 ms.
- **†** the VM's steal passed 2 % of the cell's window (a stall coordinated-omission correction charges to the server being measured). **‡** the generator used ≥ 90 % of its cores (`2-3`): the rate is oha's ceiling, not the server's. On a capacity cell a mark means the run at the knee carried it. **errors**: server-attributable count and its commonest type, then the harness artefacts in brackets — the full list is under *Errors by type*.

### Body 1k — sustainable capacity & tail under load

The 80 % cell is 3 runs: p50 / p99 / p99.9 as median [min–max] (ms). Measured first: NURL.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 72000 ‡ | 0.509/3.044/17.394 | 0.982 / 7.04 [4.34–8.70] / 14.37 [9.98–41.20] | 1.403/20.184/63.338 | 18.79 / 18.28 / 17.90 | 0 (+21 harness: deadline) |
| RUST | 56000 | 0.427/1.900/9.512 | 0.760 / 3.14 [2.44–5.50] / 13.97 [10.62–21.27] | 0.845/4.105/14.883 | 20.41 / 18.81 / 17.64 | 0 (+23 harness: deadline) |

### Body 16k — sustainable capacity & tail under load

The 80 % cell is 3 runs: p50 / p99 / p99.9 as median [min–max] (ms). Measured first: RUST.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 72000 ‡ | 0.708/4.160/25.411 | 1.315 / 41.67 [8.10–216.16] / 73.82 [19.69–251.09] | 133.809/639.692/659.488 ‡ | 23.10 / 21.91 / 23.71 | 0 (+291 harness: deadline) |
| RUST | 72000 ‡ | 0.701/4.515/22.004 | 1.175 / 18.26 [7.18–63.22] / 70.30 [25.26–73.43] | 1.762/22.873/34.847 | 22.11 / 21.87 / 21.62 | 0 (+29 harness: deadline) |

### Body 1m — sustainable capacity & tail under load

Measured first: NURL.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 3500 | 0.579/1.309/2.651 | 0.680/1.795/6.918 | 0.733/4.334/33.853 | 254.01 / 256.43 / 259.70 | 0 (+13 harness: deadline) |
| RUST | 3500 | 0.460/2.167/5.841 | 0.552/2.876/9.335 | 0.611/6.271/51.556 | 309.71 / 277.87 / 273.09 | 0 (+12 harness: deadline) |

### Body 1k — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 18772 ‡ | 5.353/6.177/9.926 | 1.0000 | 0 (+85 harness: deadline) |
| RUST | 18822 ‡ | 5.342/6.170/7.110 | 1.0000 | 0 (+99 harness: deadline) |

### Body 16k — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 17880 ‡ | 5.654/6.262/7.814 | 1.0000 | 0 (+92 harness: deadline) |
| RUST | 17762 ‡ | 5.657/6.409/7.715 | 1.0000 | 0 (+95 harness: deadline) |

### Body 1m — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 3479 ‡ | 28.710/32.752/37.485 | 1.0000 | 0 (+94 harness: deadline) |
| RUST | 3432 ‡ | 29.131/32.437/36.842 | 1.0000 | 0 (+97 harness: deadline) |

### Slowloris — 200 trickle clients held open, fast-client latency meanwhile (16k)

| Server | fast-client req/s | p50/p99 (ms) | survived | errors |
|---|--:|--:|:--:|--:|
| NURL | 94951 ‡ | 0.208/0.311 | yes | 0 (+12 harness: deadline) |
| RUST | 93595 ‡ | 0.209/0.309 | yes | 0 (+17 harness: deadline) |

### Keep-alive scale — 2000 concurrent keep-alive connections (1k body)

| Server | conns | req/s | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|--:|
| NURL | 2000 | 84483 ‡ | 23.380/28.425/57.147 | 1.0000 | 0 (+1538 harness: deadline) |
| RUST | 2000 | 78897 ‡ | 24.491/80.618/149.306 | 1.0000 | 0 (+1695 harness: deadline) |

### TLS 1.3 session resumption — does a reconnect skip the full handshake?

| Server | resumption supported? | ticket | reconnect |
|---|:--:|:--:|:--:|
| NURL | yes | ticket issued | yes (Reused) |
| RUST | yes | ticket issued | yes (Reused) |

### Soak — 600s open-loop at 80% of capacity (16k), sampled every 10s

| Server | req/s | p50/p99/p99.9 (ms) | ok | errors | RSS KiB start→end (max) | RSS KiB/min | CPU % of a core | open fds start→end (max) | steal > 2 % |
|---|--:|--:|--:|--:|--:|--:|--:|--:|---|
| NURL | 57599 | 1.115/854.658/1707.973 | 1.0000 | 0 (+49 harness: deadline) | 4984→8516 (max 9092) | +22.3 | 115 | 9→9 (max 409) | none |
| RUST | 57599 | 1.322/723.924/1385.178 | 1.0000 | 0 (+4 harness: deadline) | 4500→8976 (max 9552) | +29.4 | 121 | 9→9 (max 409) | none |

---

### Errors by type

Harness artefacts are errors the measurement makes (`deadline`, `EMFILE`, `EADDRNOTAVAIL`); every other message counts against the server. Server-attributable errors in this run: **0**.

| Cell | Server | Kind | Error | Count |
|---|---|---|---|--:|
| 1k capacity search | NURL | harness | aborted due to deadline | 82 |
| 1k load 50% | NURL | harness | aborted due to deadline | 3 |
| 1k load 80% | NURL | harness | aborted due to deadline | 14 |
| 1k load 95% | NURL | harness | aborted due to deadline | 4 |
| 1k capacity search | RUST | harness | aborted due to deadline | 25 |
| 1k load 50% | RUST | harness | aborted due to deadline | 3 |
| 1k load 80% | RUST | harness | aborted due to deadline | 14 |
| 1k load 95% | RUST | harness | aborted due to deadline | 6 |
| 16k capacity search | RUST | harness | aborted due to deadline | 83 |
| 16k load 50% | RUST | harness | aborted due to deadline | 5 |
| 16k load 80% | RUST | harness | aborted due to deadline | 16 |
| 16k load 95% | RUST | harness | aborted due to deadline | 8 |
| 16k capacity search | NURL | harness | aborted due to deadline | 251 |
| 16k load 50% | NURL | harness | aborted due to deadline | 7 |
| 16k load 80% | NURL | harness | aborted due to deadline | 215 |
| 16k load 95% | NURL | harness | aborted due to deadline | 69 |
| 1m capacity search | NURL | harness | aborted due to deadline | 188 |
| 1m load 50% | NURL | harness | aborted due to deadline | 3 |
| 1m load 80% | NURL | harness | aborted due to deadline | 4 |
| 1m load 95% | NURL | harness | aborted due to deadline | 6 |
| 1m capacity search | RUST | harness | aborted due to deadline | 74 |
| 1m load 50% | RUST | harness | aborted due to deadline | 5 |
| 1m load 80% | RUST | harness | aborted due to deadline | 4 |
| 1m load 95% | RUST | harness | aborted due to deadline | 3 |
| 1k churn | RUST | harness | aborted due to deadline | 99 |
| 1k churn | NURL | harness | aborted due to deadline | 85 |
| 16k churn | NURL | harness | aborted due to deadline | 92 |
| 16k churn | RUST | harness | aborted due to deadline | 95 |
| 1m churn | RUST | harness | aborted due to deadline | 97 |
| 1m churn | NURL | harness | aborted due to deadline | 94 |
| slowloris | NURL | harness | aborted due to deadline | 12 |
| slowloris | RUST | harness | aborted due to deadline | 17 |
| keep-alive scale | RUST | harness | aborted due to deadline | 1695 |
| keep-alive scale | NURL | harness | aborted due to deadline | 1538 |
| soak | NURL | harness | aborted due to deadline | 49 |
| soak | RUST | harness | aborted due to deadline | 4 |

### Environment per cell (max over the cell's runs, % of the window)

| Cell | Server | steal | iowait | generator CPU |
|---|---|--:|--:|--:|
| 1k capacity search | NURL | 0.0 | 0.0 | 98 |
| 1k load 50% | NURL | 0.0 | 0.0 | 46 |
| 1k load 80% | NURL | 0.0 | 0.0 | 68 |
| 1k load 95% | NURL | 0.0 | 0.0 | 79 |
| 1k capacity search | RUST | 0.0 | 0.0 | 73 |
| 1k load 50% | RUST | 0.0 | 0.0 | 39 |
| 1k load 80% | RUST | 0.0 | 0.0 | 56 |
| 1k load 95% | RUST | 0.0 | 0.0 | 61 |
| 16k capacity search | RUST | 0.0 | 0.0 | 98 |
| 16k load 50% | RUST | 0.0 | 0.0 | 50 |
| 16k load 80% | RUST | 0.0 | 0.0 | 76 |
| 16k load 95% | RUST | 0.0 | 0.0 | 90 |
| 16k capacity search | NURL | 0.0 | 0.0 | 98 |
| 16k load 50% | NURL | 0.0 | 0.0 | 51 |
| 16k load 80% | NURL | 0.0 | 0.0 | 77 |
| 16k load 95% | NURL | 0.0 | 0.0 | 97 |
| 1m capacity search | NURL | 0.0 | 0.0 | 63 |
| 1m load 50% | NURL | 0.0 | 0.0 | 30 |
| 1m load 80% | NURL | 0.0 | 0.0 | 43 |
| 1m load 95% | NURL | 0.0 | 0.0 | 50 |
| 1m capacity search | RUST | 0.0 | 0.0 | 56 |
| 1m load 50% | RUST | 0.0 | 0.0 | 30 |
| 1m load 80% | RUST | 0.0 | 0.0 | 42 |
| 1m load 95% | RUST | 0.0 | 0.0 | 48 |
| 1k churn | RUST | 0.0 | 0.0 | 100 |
| 1k churn | NURL | 0.0 | 0.0 | 99 |
| 16k churn | NURL | 0.0 | 0.0 | 100 |
| 16k churn | RUST | 0.0 | 0.0 | 100 |
| 1m churn | RUST | 0.0 | 0.0 | 100 |
| 1m churn | NURL | 0.0 | 0.0 | 100 |
| slowloris | NURL | 0.0 | 0.0 | 98 |
| slowloris | RUST | 0.0 | 0.0 | 98 |
| keep-alive scale | RUST | 0.0 | 0.0 | 97 |
| keep-alive scale | NURL | 0.0 | 0.0 | 99 |
| soak | NURL | 0.0 | 0.0 | 74 |
| soak | RUST | 0.0 | 0.0 | 76 |

### Wall time per dimension

| Dimension | wall |
|---|--:|
| build | 1 min 18 s |
| settle | 2 min 0 s |
| loadlevels | 12 min 48 s |
| churn | 2 min 1 s |
| slowloris | 0 min 19 s |
| keepalive | 0 min 41 s |
| tls_resume | 0 min 3 s |
| soak | 20 min 28 s |
| **all** | **39 min 40 s** |

### Reading these numbers

- **A ‡ on a 1 KB capacity is the generator's ceiling, not the server's.** When both servers report a ‡ capacity, that is `oha` on 2-3 hitting its own generation limit — the honest conclusion is "both faster than this host can drive".
- **Read the body-size axis as the data path.** A difference that grows from 1 KB to 16 KB to 1 MB is a per-byte cost, not a per-request one; the CPU-per-request column makes it visible directly. The two such costs this harness found — the response body copied into the connection's wire buffer before the write, and the handler's buffer copied into the response — are gone (head and body leave in one `sendmsg`; a response can borrow a caller-owned body).
- **A tail claim needs the spread.** The 80 % cell of 1 KB and 16 KB is several runs; a difference inside their [min–max] ranges is not a difference.
- **Read the soak's drift, not its tail.** A † names a stall the VM's host caused, which coordinated-omission correction back-charges to the server being measured. The RSS slope and the fd counts are the server-specific signal (bounded per-connection buffers, freed at connection close).

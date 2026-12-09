# HTTP torture — NURL vs Rust (hyper/rustls)

Open-loop, coordinated-omission corrected (`oha -q --latency-correction`). Server pinned to cores `0-1`, generator to `2-3`. Both peers serve byte-identical bodies. MODE=**full**.

- Host: **GitHub Actions ubuntu-latest runner** — `Linux 7.0.0-1020-azure` — AMD EPYC 7763 64-Core Processor (4 CPUs)
- CPU family `amd-avx2-vaes-sha-adx` (bench/cpu_env.py) — flags: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
- NURL: `v0.99.0-32-ga098bece1`  ·  Rust peer: rustc `1.100.1`, hyper 1.11.1, rustls 0.23.43, tokio 1.53.1  ·  oha: `oha 1.8.0`  ·  commit `a098bece1`
- Run: https://github.com/nurl-lang/nurl/actions/runs/48221380079
- Sustainable capacity = highest offered rate with achieved ≥ 97% of target and p99 ≤ 50 ms.
- **†** the VM's steal passed 2 % of the cell's window (a stall coordinated-omission correction charges to the server being measured). **‡** the generator used ≥ 90 % of its cores (`2-3`): the rate is oha's ceiling, not the server's. On a capacity cell a mark means the run at the knee carried it. **errors**: server-attributable count and its commonest type, then the harness artefacts in brackets — the full list is under *Errors by type*.

### Body 1k — sustainable capacity & tail under load

The 80 % cell is 3 runs: p50 / p99 / p99.9 as median [min–max] (ms). Measured first: NURL.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 96000 ‡ | 0.684/1.539/7.475 | 1.035 / 4.24 [3.85–7.34] / 16.03 [15.15–19.69] | 1.506/5.804/28.296 | 14.82 / 14.73 / 14.91 | 0 (+19 harness: deadline) |
| RUST | 104000 ‡ | 0.718/1.762/6.257 | 1.322 / 19.02 [4.56–46.63] / 53.48 [14.97–55.52] | 1.932/358.666/378.523 ‡ | 15.33 / 15.15 / 15.76 | 0 (+35 harness: deadline) |

### Body 16k — sustainable capacity & tail under load

The 80 % cell is 3 runs: p50 / p99 / p99.9 as median [min–max] (ms). Measured first: RUST.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 88000 ‡ | 0.663/2.036/7.342 | 1.130 / 14.35 [13.70–26.99] / 34.63 [26.03–59.98] | 1.697/383.085/394.484 | 17.68 / 17.66 / 17.82 | 0 (+57 harness: deadline) |
| RUST | 88000 ‡ | 0.676/3.915/12.084 | 1.139 / 6.18 [4.41–106.45] / 19.82 [14.44–125.30] | 1.593/62.529/93.893 | 18.99 / 18.34 / 18.49 | 0 (+43 harness: deadline) |

### Body 1m — sustainable capacity & tail under load

Measured first: NURL.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 4500 | 0.545/1.352/1.944 | 0.691/1.598/13.726 | 0.744/5.265/61.048 | 236.67 / 234.32 / 241.53 | 0 (+21 harness: deadline) |
| RUST | 4000 | 0.410/1.109/1.718 | 0.554/1.168/4.359 | 0.591/2.438/39.231 | 280.76 / 261.27 / 256.33 | 0 (+16 harness: deadline) |

### Body 1k — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 19612 ‡ | 5.138/5.826/6.672 | 1.0000 | 0 (+89 harness: deadline) |
| RUST | 19597 ‡ | 5.120/5.920/6.754 | 1.0000 | 0 (+88 harness: deadline) |

### Body 16k — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 18833 ‡ | 5.386/5.877/6.842 | 1.0000 | 0 (+96 harness: deadline) |
| RUST | 18751 ‡ | 5.378/6.018/6.995 | 1.0000 | 0 (+88 harness: deadline) |

### Body 1m — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 4420 ‡ | 22.723/24.305/28.311 | 1.0000 | 0 (+94 harness: deadline) |
| RUST | 4362 ‡ | 23.035/24.422/28.342 | 1.0000 | 0 (+97 harness: deadline) |

### Slowloris — 200 trickle clients held open, fast-client latency meanwhile (16k)

| Server | fast-client req/s | p50/p99 (ms) | survived | errors |
|---|--:|--:|:--:|--:|
| NURL | 98331 ‡ | 0.200/0.295 | yes | 0 (+15 harness: deadline) |
| RUST | 88825 ‡ | 0.205/0.453 | yes | 0 (+18 harness: deadline) |

### Keep-alive scale — 2000 concurrent keep-alive connections (1k body)

| Server | conns | req/s | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|--:|
| NURL | 2000 | 102289 ‡ | 19.224/23.333/55.154 | 1.0000 | 0 (+1556 harness: deadline) |
| RUST | 2000 | 100506 ‡ | 19.474/27.236/44.300 | 1.0000 | 0 (+1695 harness: deadline) |

### TLS 1.3 session resumption — does a reconnect skip the full handshake?

| Server | resumption supported? | ticket | reconnect |
|---|:--:|:--:|:--:|
| NURL | yes | ticket issued | yes (Reused) |
| RUST | yes | ticket issued | yes (Reused) |

### Soak — 600s open-loop at 80% of capacity (16k), sampled every 10s

| Server | req/s | p50/p99/p99.9 (ms) | ok | errors | RSS KiB start→end (max) | RSS KiB/min | CPU % of a core | open fds start→end (max) | steal > 2 % |
|---|--:|--:|--:|--:|--:|--:|--:|--:|---|
| NURL | 70399 | 1.203/971.895/1683.110 | 1.0000 | 0 (+8 harness: deadline) | 4868→8396 (max 8972) | +21.8 | 120 | 9→9 (max 409) | none |
| RUST | 70399 | 1.277/865.604/1754.626 | 1.0000 | 0 (+9 harness: deadline) | 4704→9252 (max 9856) | +36.0 | 128 | 9→9 (max 409) | none |

---

### Errors by type

Harness artefacts are errors the measurement makes (`deadline`, `EMFILE`, `EADDRNOTAVAIL`); every other message counts against the server. Server-attributable errors in this run: **0**.

| Cell | Server | Kind | Error | Count |
|---|---|---|---|--:|
| 1k capacity search | NURL | harness | aborted due to deadline | 31 |
| 1k load 50% | NURL | harness | aborted due to deadline | 3 |
| 1k load 80% | NURL | harness | aborted due to deadline | 11 |
| 1k load 95% | NURL | harness | aborted due to deadline | 5 |
| 1k capacity search | RUST | harness | aborted due to deadline | 68 |
| 1k load 50% | RUST | harness | aborted due to deadline | 3 |
| 1k load 80% | RUST | harness | aborted due to deadline | 31 |
| 1k load 95% | RUST | harness | aborted due to deadline | 1 |
| 16k capacity search | RUST | harness | aborted due to deadline | 197 |
| 16k load 50% | RUST | harness | aborted due to deadline | 8 |
| 16k load 80% | RUST | harness | aborted due to deadline | 12 |
| 16k load 95% | RUST | harness | aborted due to deadline | 23 |
| 16k capacity search | NURL | harness | aborted due to deadline | 117 |
| 16k load 50% | NURL | harness | aborted due to deadline | 8 |
| 16k load 80% | NURL | harness | aborted due to deadline | 7 |
| 16k load 95% | NURL | harness | aborted due to deadline | 42 |
| 1m capacity search | NURL | harness | aborted due to deadline | 405 |
| 1m load 50% | NURL | harness | aborted due to deadline | 8 |
| 1m load 80% | NURL | harness | aborted due to deadline | 6 |
| 1m load 95% | NURL | harness | aborted due to deadline | 7 |
| 1m capacity search | RUST | harness | aborted due to deadline | 417 |
| 1m load 50% | RUST | harness | aborted due to deadline | 4 |
| 1m load 80% | RUST | harness | aborted due to deadline | 3 |
| 1m load 95% | RUST | harness | aborted due to deadline | 9 |
| 1k churn | RUST | harness | aborted due to deadline | 88 |
| 1k churn | NURL | harness | aborted due to deadline | 89 |
| 16k churn | NURL | harness | aborted due to deadline | 96 |
| 16k churn | RUST | harness | aborted due to deadline | 88 |
| 1m churn | RUST | harness | aborted due to deadline | 97 |
| 1m churn | NURL | harness | aborted due to deadline | 94 |
| slowloris | NURL | harness | aborted due to deadline | 15 |
| slowloris | RUST | harness | aborted due to deadline | 18 |
| keep-alive scale | RUST | harness | aborted due to deadline | 1695 |
| keep-alive scale | NURL | harness | aborted due to deadline | 1556 |
| soak | NURL | harness | aborted due to deadline | 8 |
| soak | RUST | harness | aborted due to deadline | 9 |

### Environment per cell (max over the cell's runs, % of the window)

| Cell | Server | steal | iowait | generator CPU |
|---|---|--:|--:|--:|
| 1k capacity search | NURL | 0.0 | 0.0 | 97 |
| 1k load 50% | NURL | 0.0 | 0.0 | 47 |
| 1k load 80% | NURL | 0.0 | 0.0 | 73 |
| 1k load 95% | NURL | 0.0 | 0.0 | 86 |
| 1k capacity search | RUST | 0.0 | 0.0 | 97 |
| 1k load 50% | RUST | 0.0 | 0.0 | 50 |
| 1k load 80% | RUST | 0.0 | 0.0 | 79 |
| 1k load 95% | RUST | 0.0 | 0.0 | 92 |
| 16k capacity search | RUST | 0.0 | 0.0 | 98 |
| 16k load 50% | RUST | 0.0 | 0.0 | 49 |
| 16k load 80% | RUST | 0.0 | 0.0 | 75 |
| 16k load 95% | RUST | 0.0 | 0.0 | 88 |
| 16k capacity search | NURL | 0.0 | 0.0 | 98 |
| 16k load 50% | NURL | 0.0 | 0.0 | 48 |
| 16k load 80% | NURL | 0.0 | 0.0 | 75 |
| 16k load 95% | NURL | 0.0 | 0.0 | 87 |
| 1m capacity search | NURL | 0.0 | 0.0 | 92 |
| 1m load 50% | NURL | 0.0 | 0.0 | 33 |
| 1m load 80% | NURL | 0.0 | 0.0 | 48 |
| 1m load 95% | NURL | 0.0 | 0.0 | 54 |
| 1m capacity search | RUST | 0.0 | 0.1 | 92 |
| 1m load 50% | RUST | 0.0 | 0.0 | 31 |
| 1m load 80% | RUST | 0.0 | 0.0 | 43 |
| 1m load 95% | RUST | 0.0 | 0.0 | 49 |
| 1k churn | RUST | 0.0 | 0.0 | 100 |
| 1k churn | NURL | 0.0 | 0.0 | 100 |
| 16k churn | NURL | 0.0 | 0.0 | 100 |
| 16k churn | RUST | 0.0 | 0.0 | 100 |
| 1m churn | RUST | 0.0 | 0.0 | 100 |
| 1m churn | NURL | 0.0 | 0.0 | 100 |
| slowloris | NURL | 0.0 | 0.0 | 98 |
| slowloris | RUST | 0.0 | 0.0 | 94 |
| keep-alive scale | RUST | 0.0 | 0.0 | 98 |
| keep-alive scale | NURL | 0.0 | 0.0 | 98 |
| soak | NURL | 0.0 | 0.0 | 75 |
| soak | RUST | 0.0 | 0.0 | 76 |

### Wall time per dimension

| Dimension | wall |
|---|--:|
| build | 1 min 10 s |
| settle | 2 min 0 s |
| loadlevels | 13 min 19 s |
| churn | 2 min 1 s |
| slowloris | 0 min 19 s |
| keepalive | 0 min 41 s |
| tls_resume | 0 min 3 s |
| soak | 20 min 28 s |
| **all** | **40 min 2 s** |

### Reading these numbers

- **A ‡ on a 1 KB capacity is the generator's ceiling, not the server's.** When both servers report a ‡ capacity, that is `oha` on 2-3 hitting its own generation limit — the honest conclusion is "both faster than this host can drive".
- **Read the body-size axis as the data path.** A difference that grows from 1 KB to 16 KB to 1 MB is a per-byte cost, not a per-request one; the CPU-per-request column makes it visible directly. The two such costs this harness found — the response body copied into the connection's wire buffer before the write, and the handler's buffer copied into the response — are gone (head and body leave in one `sendmsg`; a response can borrow a caller-owned body).
- **A tail claim needs the spread.** The 80 % cell of 1 KB and 16 KB is several runs; a difference inside their [min–max] ranges is not a difference.
- **Read the soak's drift, not its tail.** A † names a stall the VM's host caused, which coordinated-omission correction back-charges to the server being measured. The RSS slope and the fd counts are the server-specific signal (bounded per-connection buffers, freed at connection close).

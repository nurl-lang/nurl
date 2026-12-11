# HTTP torture — NURL vs Rust (hyper/rustls)

Open-loop, coordinated-omission corrected (`oha -q --latency-correction`). Server pinned to cores `0-1`, generator to `2-3`. Both peers serve byte-identical bodies. MODE=**full**.

- Host: **GitHub Actions ubuntu-latest runner** — `Linux 7.0.0-1020-azure` — AMD EPYC 7763 64-Core Processor (4 CPUs)
- CPU family `amd-avx2-vaes-sha-adx` (bench/cpu_env.py) — flags: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
- NURL: `v0.101.0-13-g14415fdc8`  ·  Rust peer: rustc `1.100.1`, hyper 1.11.1, rustls 0.23.43, tokio 1.53.1  ·  oha: `oha 1.8.0`  ·  commit `14415fdc8`
- Run: https://github.com/nurl-lang/nurl/actions/runs/48872160362
- Sustainable capacity = highest offered rate with achieved ≥ 97% of target and p99 ≤ 50 ms.
- **†** the VM's steal passed 2 % of the cell's window (a stall coordinated-omission correction charges to the server being measured). **‡** the generator used ≥ 90 % of its cores (`2-3`): the rate is oha's ceiling, not the server's. On a capacity cell a mark means the run at the knee carried it. **errors**: server-attributable count and its commonest type, then the harness artefacts in brackets — the full list is under *Errors by type*.

### Body 1k — sustainable capacity & tail under load

The 80 % cell is 3 runs: p50 / p99 / p99.9 as median [min–max] (ms). Measured first: NURL.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 96000 ‡ | 0.718/3.403/8.964 | 1.219 / 5.93 [4.22–79.99] / 38.30 [25.71–86.75] | 1.501/21.115/45.142 | 15.38 / 15.11 / 14.98 | 0 (+19 harness: deadline) |
| RUST | 88000 ‡ | 0.488/1.439/21.617 | 0.983 / 6.94 [3.55–34.39] / 37.43 [28.08–51.92] | 1.326/5.861/40.967 | 16.08 / 15.33 / 15.16 | 0 (+26 harness: deadline) |

### Body 16k — sustainable capacity & tail under load

The 80 % cell is 3 runs: p50 / p99 / p99.9 as median [min–max] (ms). Measured first: RUST.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 76000 | 0.455/1.398/10.722 | 0.895 / 4.72 [4.64–8.05] / 18.11 [17.73–18.19] | 1.163/4.461/14.328 | 18.44 / 18.12 / 18.33 | 0 (+16 harness: deadline) |
| RUST | 88000 ‡ | 0.658/2.158/15.594 | 1.241 / 174.10 [14.48–197.40] / 189.81 [39.20–220.44] | 1.544/26.937/46.566 | 18.84 / 18.50 / 18.49 | 0 (+24 harness: deadline) |

### Body 1m — sustainable capacity & tail under load

Measured first: NURL.

| Server | Sustainable req/s | 50% p50/p99/p99.9 (ms) | 80% p50/p99/p99.9 | 95% p50/p99/p99.9 | CPU µs/req at 50/80/95% | errors |
|---|--:|--:|--:|--:|--:|--:|
| NURL | 4250 | 0.562/1.308/1.947 | 0.750/1.677/10.143 | 0.826/3.273/59.534 | 247.54 / 274.13 / 278.45 | 0 (+17 harness: deadline) |
| RUST | 4000 | 0.457/0.920/1.671 | 0.606/1.988/12.435 | 0.688/3.504/48.184 | 321.51 / 299.38 / 301.06 | 0 (+22 harness: deadline) |

### Body 1k — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 19728 ‡ | 5.101/5.785/6.941 | 1.0000 | 0 (+92 harness: deadline) |
| RUST | 19649 ‡ | 5.114/5.897/6.936 | 1.0000 | 0 (+91 harness: deadline) |

### Body 16k — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 18970 ‡ | 5.351/5.819/6.836 | 1.0000 | 0 (+94 harness: deadline) |
| RUST | 18801 ‡ | 5.373/5.982/6.765 | 1.0000 | 0 (+90 harness: deadline) |

### Body 1m — connection churn (no keep-alive, fresh conn/request)

| Server | req/s (churn) | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|
| NURL | 4100 ‡ | 24.479/26.851/30.432 | 1.0000 | 0 (+97 harness: deadline) |
| RUST | 4078 ‡ | 24.563/26.637/30.797 | 1.0000 | 0 (+98 harness: deadline) |

### Slowloris — 200 trickle clients held open, fast-client latency meanwhile (16k)

| Server | fast-client req/s | p50/p99 (ms) | survived | errors |
|---|--:|--:|:--:|--:|
| NURL | 98192 ‡ | 0.200/0.303 | yes | 0 (+16 harness: deadline) |
| RUST | 97153 ‡ | 0.200/0.313 | yes | 0 (+17 harness: deadline) |

### Keep-alive scale — 2000 concurrent keep-alive connections (1k body)

| Server | conns | req/s | p50/p99/p99.9 (ms) | ok | errors |
|---|--:|--:|--:|--:|--:|
| NURL | 2000 | 91777 ‡ | 21.425/26.305/55.479 | 1.0000 | 0 (+1825 harness: deadline) |
| RUST | 2000 | 86436 ‡ | 22.479/80.262/153.761 | 1.0000 | 0 (+1793 harness: deadline) |

### TLS 1.3 session resumption — does a reconnect skip the full handshake?

| Server | resumption supported? | ticket | reconnect |
|---|:--:|:--:|:--:|
| NURL | yes | ticket issued | yes (Reused) |
| RUST | yes | ticket issued | yes (Reused) |

### Soak — 600s open-loop at 80% of capacity (16k), sampled every 10s

| Server | req/s | p50/p99/p99.9 (ms) | ok | errors | RSS KiB start→end (max) | RSS KiB/min | CPU % of a core | open fds start→end (max) | steal > 2 % |
|---|--:|--:|--:|--:|--:|--:|--:|--:|---|
| NURL | 60799 | 0.913/480.362/1230.503 | 1.0000 | 0 (+4 harness: deadline) | 5196→8728 (max 9304) | +21.9 | 105 | 9→9 (max 409) | none |
| RUST | 70399 | 1.222/789.648/1652.060 | 1.0000 | 0 (+3 harness: deadline) | 4620→9048 (max 9896) | +35.8 | 128 | 9→9 (max 409) | none |

---

### Errors by type

Harness artefacts are errors the measurement makes (`deadline`, `EMFILE`, `EADDRNOTAVAIL`); every other message counts against the server. Server-attributable errors in this run: **0**.

| Cell | Server | Kind | Error | Count |
|---|---|---|---|--:|
| 1k capacity search | NURL | harness | aborted due to deadline | 60 |
| 1k load 50% | NURL | harness | aborted due to deadline | 3 |
| 1k load 80% | NURL | harness | aborted due to deadline | 13 |
| 1k load 95% | NURL | harness | aborted due to deadline | 3 |
| 1k capacity search | RUST | harness | aborted due to deadline | 89 |
| 1k load 50% | RUST | harness | aborted due to deadline | 6 |
| 1k load 80% | RUST | harness | aborted due to deadline | 14 |
| 1k load 95% | RUST | harness | aborted due to deadline | 6 |
| 16k capacity search | RUST | harness | aborted due to deadline | 107 |
| 16k load 50% | RUST | harness | aborted due to deadline | 3 |
| 16k load 80% | RUST | harness | aborted due to deadline | 18 |
| 16k load 95% | RUST | harness | aborted due to deadline | 3 |
| 16k capacity search | NURL | harness | aborted due to deadline | 79 |
| 16k load 50% | NURL | harness | aborted due to deadline | 4 |
| 16k load 80% | NURL | harness | aborted due to deadline | 9 |
| 16k load 95% | NURL | harness | aborted due to deadline | 3 |
| 1m capacity search | NURL | harness | aborted due to deadline | 410 |
| 1m load 50% | NURL | harness | aborted due to deadline | 5 |
| 1m load 80% | NURL | harness | aborted due to deadline | 5 |
| 1m load 95% | NURL | harness | aborted due to deadline | 7 |
| 1m capacity search | RUST | harness | aborted due to deadline | 391 |
| 1m load 50% | RUST | harness | aborted due to deadline | 8 |
| 1m load 80% | RUST | harness | aborted due to deadline | 8 |
| 1m load 95% | RUST | harness | aborted due to deadline | 6 |
| 1k churn | RUST | harness | aborted due to deadline | 91 |
| 1k churn | NURL | harness | aborted due to deadline | 92 |
| 16k churn | NURL | harness | aborted due to deadline | 94 |
| 16k churn | RUST | harness | aborted due to deadline | 90 |
| 1m churn | RUST | harness | aborted due to deadline | 98 |
| 1m churn | NURL | harness | aborted due to deadline | 97 |
| slowloris | NURL | harness | aborted due to deadline | 16 |
| slowloris | RUST | harness | aborted due to deadline | 17 |
| keep-alive scale | RUST | harness | aborted due to deadline | 1793 |
| keep-alive scale | NURL | harness | aborted due to deadline | 1825 |
| soak | NURL | harness | aborted due to deadline | 4 |
| soak | RUST | harness | aborted due to deadline | 3 |

### Environment per cell (max over the cell's runs, % of the window)

| Cell | Server | steal | iowait | generator CPU |
|---|---|--:|--:|--:|
| 1k capacity search | NURL | 0.0 | 0.0 | 97 |
| 1k load 50% | NURL | 0.0 | 0.0 | 49 |
| 1k load 80% | NURL | 0.0 | 0.0 | 75 |
| 1k load 95% | NURL | 0.0 | 0.0 | 85 |
| 1k capacity search | RUST | 0.0 | 0.0 | 97 |
| 1k load 50% | RUST | 0.0 | 0.0 | 46 |
| 1k load 80% | RUST | 0.0 | 0.0 | 68 |
| 1k load 95% | RUST | 0.0 | 0.0 | 79 |
| 16k capacity search | RUST | 0.0 | 0.0 | 98 |
| 16k load 50% | RUST | 0.0 | 0.0 | 48 |
| 16k load 80% | RUST | 0.0 | 0.0 | 75 |
| 16k load 95% | RUST | 0.0 | 0.0 | 88 |
| 16k capacity search | NURL | 0.0 | 0.0 | 98 |
| 16k load 50% | NURL | 0.0 | 0.0 | 44 |
| 16k load 80% | NURL | 0.0 | 0.0 | 65 |
| 16k load 95% | NURL | 0.0 | 0.0 | 77 |
| 1m capacity search | NURL | 0.0 | 0.0 | 91 |
| 1m load 50% | NURL | 0.0 | 0.0 | 32 |
| 1m load 80% | NURL | 0.0 | 0.0 | 49 |
| 1m load 95% | NURL | 0.0 | 0.0 | 56 |
| 1m capacity search | RUST | 0.0 | 0.0 | 93 |
| 1m load 50% | RUST | 0.0 | 0.1 | 33 |
| 1m load 80% | RUST | 0.0 | 0.0 | 46 |
| 1m load 95% | RUST | 0.0 | 0.0 | 54 |
| 1k churn | RUST | 0.0 | 0.0 | 99 |
| 1k churn | NURL | 0.0 | 0.0 | 100 |
| 16k churn | NURL | 0.0 | 0.0 | 100 |
| 16k churn | RUST | 0.0 | 0.0 | 100 |
| 1m churn | RUST | 0.0 | 0.0 | 100 |
| 1m churn | NURL | 0.0 | 0.0 | 100 |
| slowloris | NURL | 0.0 | 0.0 | 98 |
| slowloris | RUST | 0.0 | 0.0 | 98 |
| keep-alive scale | RUST | 0.0 | 0.0 | 97 |
| keep-alive scale | NURL | 0.0 | 0.0 | 99 |
| soak | NURL | 0.0 | 0.0 | 65 |
| soak | RUST | 0.0 | 0.0 | 76 |

### Wall time per dimension

| Dimension | wall |
|---|--:|
| build | 0 min 33 s |
| settle | 2 min 0 s |
| loadlevels | 13 min 19 s |
| churn | 2 min 1 s |
| slowloris | 0 min 19 s |
| keepalive | 0 min 41 s |
| tls_resume | 0 min 3 s |
| soak | 20 min 28 s |
| **all** | **39 min 25 s** |

### Reading these numbers

- **A ‡ on a 1 KB capacity is the generator's ceiling, not the server's.** When both servers report a ‡ capacity, that is `oha` on 2-3 hitting its own generation limit — the honest conclusion is "both faster than this host can drive".
- **Read the body-size axis as the data path.** A difference that grows from 1 KB to 16 KB to 1 MB is a per-byte cost, not a per-request one; the CPU-per-request column makes it visible directly. The two such costs this harness found — the response body copied into the connection's wire buffer before the write, and the handler's buffer copied into the response — are gone (head and body leave in one `sendmsg`; a response can borrow a caller-owned body).
- **A tail claim needs the spread.** The 80 % cell of 1 KB and 16 KB is several runs; a difference inside their [min–max] ranges is not a difference.
- **Read the soak's drift, not its tail.** A † names a stall the VM's host caused, which coordinated-omission correction back-charges to the server being measured. The RSS slope and the fd counts are the server-specific signal (bounded per-connection buffers, freed at connection close).

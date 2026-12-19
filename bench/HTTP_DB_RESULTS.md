# NURL HTTP + database peer-comparison

Generated `2026-12-19T07:33:14Z` by `bench/run_http.sh --suite db`. **Do not edit by hand** — the next run overwrites it.

The endpoints a service puts in front of a database — TechEmpower's five tests and HttpArena's `async-db` profile — served by `bench/http_server.nu` (the `packages/http` HttpApp facade in `http_app_async` mode, the database through `packages/psql`: one connection that every fiber's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `pg_query_many`) and by the Rust peer `bench/rust_http_server` (hyper on tokio's multi-thread runtime, the database through `tokio-postgres`: one client every task's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `try_join_all`). Both serve the same bytes (`bench/http_db_schema.sql`: 10 000 `world` rows, TechEmpower's 12 fortunes, 100 000 `items`, deterministic), and every endpoint is checked on both before a request is timed. Node has no database peer here.

**`CPU us/req` is the column to compare.** Server CPU time (`utime+stime` over every thread, read from `/proc/<pid>/stat` around the measured window) divided by the exact number of responses: what one request costs the server, whoever is the bottleneck. `req/s` here is often the database's ceiling rather than the server's — the database has cores of its own, one backend per connection — so two servers can show the same `req/s` at very different costs. The latency columns are closed-loop, as in `HTTP_RESULTS.md` (‡ = fewer connections in flight than offered, by Little's law).

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 7763 64-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `9fc6dec318640848c42665e571ec04aaee81d2ca` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50458339658 |
| NURL | `v0.104.0-2-g9fc6dec31` |
| Rust | rustc 1.100.1 (20ddd0171 2026-11-25) |
| Load generator | oha 1.8.0 |
| Database | throwaway PostgreSQL 18.7 (Ubuntu 18.7-1.pgdg26.04+5) on cores `2-2` (`taskset`), durability off |

| Setting | Value |
|---|---|
| Each cell | median of 3 x 10 s closed-loop runs, keep-alive; both servers up for the whole run, their cells alternating (NURL's, then Rust's, per path and concurrency) so a noisy stretch of a shared machine lands on both |
| Concurrencies | 64 , 256 |
| Core isolation | server on cores `0-1`, generator on cores `3-3` (`taskset`); the database as above |
| Worker threads | 2 per server (`NURL_WORKERS` / `TOKIO_WORKER_THREADS`) |
| CPU steal | 0.00 % of the machine's time over the measured cells (a VM's host taking its cores back) |
| Machine load | 1.83 at start (quiet) |

## Endpoint check

Before any timing: `/json`; `/db`; `/queries` with 20, 0, `foo` and 501 (→ 20, 1, 1, 500 rows); `/fortunes` (13 rows, the `<script>` row escaped, the added row present, byte order); `/updates?queries=5`; `/async-db?min=10&max=50&limit=5` (5 items in range, `tags` a list, `rating` an object).

| Server | Check |
|---|---|
| NURL | passed |
| Rust | passed |

## At a glance: server CPU per request

| Endpoint | NURL C=64 | Rust C=64 | NURL/Rust | NURL C=256 | Rust C=256 | NURL/Rust |
|---|---:|---:|---:|---:|---:|---:|
| `/json` | 16.63 | 17.34 | 0.96 | 15.90 | 16.52 | 0.96 |
| `/db` | 48.34 | 45.02 | 1.07 | 48.54 | 44.73 | 1.09 |
| `/queries?queries=20` | 285.67 | 267.12 | 1.07 | 350.40 | 268.05 | 1.31 |
| `/fortunes` | 48.74 | 47.87 | 1.02 | 48.44 | 46.99 | 1.03 |
| `/updates?queries=20` | 342.49 | 264.24 | 1.30 | 391.04 | 274.89 | 1.42 |
| `/async-db?limit=50` | 121.96 | 86.53 | 1.41 | 124.64 | 90.22 | 1.38 |

(µs of server CPU per request; NURL/Rust below 1 means NURL spends less.)

## 1. `/json`

A `{"message":"hello, world!"}` object serialised per request — no database.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **84 894** | **84 766** |
|              | Rust    | 83 426 | 84 120 |
| **p50 (ms)** | NURL    | **0.42** | **3.41** |
|              | Rust    | **0.42** | 4.37 |
| **p99 (ms)** | NURL    | **3.48** | **4.99** |
|              | Rust    | **3.48** | 5.08 |
| **CPU us/req** | NURL    | **16.63** | **15.90** |
|              | Rust    | 17.34 | 16.52 |

## 2. `/db`

One random `world` row by primary key, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 32 681 | **32 757** |
|              | Rust    | **32 693** | 32 578 |
| **p50 (ms)** | NURL    | **1.94** | **7.86** |
|              | Rust    | 1.96 | 7.88 |
| **p99 (ms)** | NURL    | 2.40 | 8.86 |
|              | Rust    | **2.30** | **8.76** |
| **CPU us/req** | NURL    | 48.34 | 48.54 |
|              | Rust    | **45.02** | **44.73** |

## 3. `/queries?queries=20`

N random `world` rows, one query each — all n sent together — as a json array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **2 599** | **2 645** |
|              | Rust    | 2 473 | 2 493 |
| **p50 (ms)** | NURL    | **24.56** | **97.14** |
|              | Rust    | 25.82 | 102.89 |
| **p99 (ms)** | NURL    | **27.60** | **102.85** |
|              | Rust    | 28.48 | 116.37 |
| **CPU us/req** | NURL    | 285.67 | 350.40 |
|              | Rust    | **267.12** | **268.05** |

## 4. `/fortunes`

Every `fortune` row plus one added at request time, sorted by message, as an escaped html table.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **34 632** | **34 891** |
|              | Rust    | 34 174 | 34 686 |
| **p50 (ms)** | NURL    | **1.83** | **7.36** |
|              | Rust    | 1.86 | 7.39 |
| **p99 (ms)** | NURL    | **2.26** | 8.94 |
|              | Rust    | 2.39 | **8.76** |
| **CPU us/req** | NURL    | 48.74 | 48.44 |
|              | Rust    | **47.87** | **46.99** |

## 5. `/updates?queries=20`

N random `world` rows read one query each, each given a new random number, written back by one `update … from unnest(…)`, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **1 952** | **2 056** |
|              | Rust    | 1 932 | 1 920 |
| **p50 (ms)** | NURL    | **32.83** | **124.64** |
|              | Rust    | 33.05 | 133.71 |
| **p99 (ms)** | NURL    | 37.30 | **140.85** |
|              | Rust    | **36.79** | 144.49 |
| **CPU us/req** | NURL    | 342.49 | 391.04 |
|              | Rust    | **264.24** | **274.89** |

## 6. `/async-db?limit=50`

Up to `limit` `items` rows with `price between min and max` (no index: a scan), as `{"items":[…],"count":n}` with a nested `rating` and a jsonb `tags` array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **6 714** | **6 676** |
|              | Rust    | 6 138 | 6 122 |
| **p50 (ms)** | NURL    | **9.51** | **38.29** |
|              | Rust    | 10.42 | 41.75 |
| **p99 (ms)** | NURL    | **10.23** | **40.20** |
|              | Rust    | 10.78 | 43.95 |
| **CPU us/req** | NURL    | 121.96 | 124.64 |
|              | Rust    | **86.53** | **90.22** |

(Best per row in **bold**; latency winners only among non-starved cells. ‡ = closed-loop starved. `n/a` = tool absent; `FAIL` = the server failed its check or did not complete the cell.)

## Notes

- **One database connection per server**, pipelined — the shape both drivers are built for, and one PostgreSQL backend (one core) behind each server. A server that is cheaper per request than the database can keep up with shows it in `CPU us/req`, not in `req/s`.
- **`/updates`** reads its rows one query each (as TechEmpower requires) and writes them back in one statement, ids sorted so two requests touching the same rows lock them in the same order.
- **Against HttpArena's profiles.** `async-db` here has HttpArena's query, parameters, clamping and response shape over synthetic data of the same schema; HttpArena's `fortunes` has 200 rows where TechEmpower's (used here) has 12, so its pages are 15–30x larger.
- Loopback only, HTTP/1.1, plaintext to the database. Compare columns within one run, not across machines.

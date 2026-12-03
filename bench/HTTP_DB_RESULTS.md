# NURL HTTP + database peer-comparison

Generated `2026-12-03T12:03:48Z` by `bench/run_http.sh --suite db`. **Do not edit by hand** — the next run overwrites it.

The endpoints a service puts in front of a database — TechEmpower's five tests and HttpArena's `async-db` profile — served by `bench/http_server.nu` (the `packages/http` HttpApp facade in `http_app_async` mode, the database through `packages/psql`: one connection that every fiber's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `pg_query_many`) and by the Rust peer `bench/rust_http_server` (hyper on tokio's multi-thread runtime, the database through `tokio-postgres`: one client every task's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `try_join_all`). Both serve the same bytes (`bench/http_db_schema.sql`: 10 000 `world` rows, TechEmpower's 12 fortunes, 100 000 `items`, deterministic), and every endpoint is checked on both before a request is timed. Node has no database peer here.

**`CPU us/req` is the column to compare.** Server CPU time (`utime+stime` over every thread, read from `/proc/<pid>/stat` around the measured window) divided by the exact number of responses: what one request costs the server, whoever is the bottleneck. `req/s` here is often the database's ceiling rather than the server's — the database has cores of its own, one backend per connection — so two servers can show the same `req/s` at very different costs. The latency columns are closed-loop, as in `HTTP_RESULTS.md` (‡ = fewer connections in flight than offered, by Little's law).

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366636 KiB |
| Commit | `c22053cb9a5d472767fe91c33a3574d88e32bc75` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/47098754612 |
| NURL | `v0.97.0-18-gc22053cb9` |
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
| Machine load | 1.92 at start (quiet) |

## Endpoint check

Before any timing: `/json`; `/db`; `/queries` with 20, 0, `foo` and 501 (→ 20, 1, 1, 500 rows); `/fortunes` (13 rows, the `<script>` row escaped, the added row present, byte order); `/updates?queries=5`; `/async-db?min=10&max=50&limit=5` (5 items in range, `tags` a list, `rating` an object).

| Server | Check |
|---|---|
| NURL | passed |
| Rust | passed |

## At a glance: server CPU per request

| Endpoint | NURL C=64 | Rust C=64 | NURL/Rust | NURL C=256 | Rust C=256 | NURL/Rust |
|---|---:|---:|---:|---:|---:|---:|
| `/json` | 11.89 | 12.11 | 0.98 | 12.09 | 12.26 | 0.99 |
| `/db` | 26.67 | 25.53 | 1.04 | 26.30 | 23.25 | 1.13 |
| `/queries?queries=20` | 186.16 | 186.41 | 1.00 | 226.66 | 188.08 | 1.21 |
| `/fortunes` | 29.98 | 28.07 | 1.07 | 28.73 | 27.11 | 1.06 |
| `/updates?queries=20` | 240.63 | 185.01 | 1.30 | 278.77 | 193.65 | 1.44 |
| `/async-db?limit=50` | 82.80 | 56.83 | 1.46 | 86.44 | 59.54 | 1.45 |

(µs of server CPU per request; NURL/Rust below 1 means NURL spends less.)

## 1. `/json`

A `{"message":"hello, world!"}` object serialised per request — no database.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **104 892** | **99 452** |
|              | Rust    | 103 337 | 98 426 |
| **p50 (ms)** | NURL    | **0.27** | **1.42** |
|              | Rust    | 0.28 | 1.43 |
| **p99 (ms)** | NURL    | **3.41** | **4.64** |
|              | Rust    | 3.44 | 4.80 |
| **CPU us/req** | NURL    | **11.89** | **12.09** |
|              | Rust    | 12.11 | 12.26 |

## 2. `/db`

One random `world` row by primary key, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 64 569 | **66 580** |
|              | Rust    | **65 681** | 66 358 |
| **p50 (ms)** | NURL    | 0.51 | 4.31 |
|              | Rust    | **0.50** | **4.24** |
| **p99 (ms)** | NURL    | 3.60 | **5.88** |
|              | Rust    | **3.59** | 6.04 |
| **CPU us/req** | NURL    | 26.67 | 26.30 |
|              | Rust    | **25.53** | **23.25** |

## 3. `/queries?queries=20`

N random `world` rows, one query each — all n sent together — as a json array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 4 343 | **4 475** |
|              | Rust    | **4 424** | 4 409 |
| **p50 (ms)** | NURL    | 14.73 | **57.34** |
|              | Rust    | **14.46** | 58.01 |
| **p99 (ms)** | NURL    | 15.51 | **59.07** |
|              | Rust    | **15.41** | 63.79 |
| **CPU us/req** | NURL    | **186.16** | 226.66 |
|              | Rust    | 186.41 | **188.08** |

## 4. `/fortunes`

Every `fortune` row plus one added at request time, sorted by message, as an escaped html table.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 60 559 | 63 975 |
|              | Rust    | **64 497** | **64 686** |
| **p50 (ms)** | NURL    | 1.03 | 3.93 |
|              | Rust    | **0.93** | **3.84** |
| **p99 (ms)** | NURL    | **1.59** | 6.23 |
|              | Rust    | 3.39 | **6.22** |
| **CPU us/req** | NURL    | 29.98 | 28.73 |
|              | Rust    | **28.07** | **27.11** |

## 5. `/updates?queries=20`

N random `world` rows read one query each, each given a new random number, written back by one `update … from unnest(…)`, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 3 014 | **3 196** |
|              | Rust    | **3 232** | 3 163 |
| **p50 (ms)** | NURL    | 21.19 | **80.09** |
|              | Rust    | **19.64** | 81.00 |
| **p99 (ms)** | NURL    | 23.35 | **84.79** |
|              | Rust    | **22.47** | 85.40 |
| **CPU us/req** | NURL    | 240.63 | 278.77 |
|              | Rust    | **185.01** | **193.65** |

## 6. `/async-db?limit=50`

Up to `limit` `items` rows with `price between min and max` (no index: a scan), as `{"items":[…],"count":n}` with a nested `rating` and a jsonb `tags` array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **9 750** | **9 734** |
|              | Rust    | 9 173 | 9 125 |
| **p50 (ms)** | NURL    | **6.56** | **26.29** |
|              | Rust    | 6.98 | 28.10 |
| **p99 (ms)** | NURL    | **6.81** | **27.27** |
|              | Rust    | 7.16 | 28.74 |
| **CPU us/req** | NURL    | 82.80 | 86.44 |
|              | Rust    | **56.83** | **59.54** |

(Best per row in **bold**; latency winners only among non-starved cells. ‡ = closed-loop starved. `n/a` = tool absent; `FAIL` = the server failed its check or did not complete the cell.)

## Notes

- **One database connection per server**, pipelined — the shape both drivers are built for, and one PostgreSQL backend (one core) behind each server. A server that is cheaper per request than the database can keep up with shows it in `CPU us/req`, not in `req/s`.
- **`/updates`** reads its rows one query each (as TechEmpower requires) and writes them back in one statement, ids sorted so two requests touching the same rows lock them in the same order.
- **Against HttpArena's profiles.** `async-db` here has HttpArena's query, parameters, clamping and response shape over synthetic data of the same schema; HttpArena's `fortunes` has 200 rows where TechEmpower's (used here) has 12, so its pages are 15–30x larger.
- Loopback only, HTTP/1.1, plaintext to the database. Compare columns within one run, not across machines.

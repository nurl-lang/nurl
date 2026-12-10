# NURL HTTP + database peer-comparison

Generated `2026-12-10T10:08:33Z` by `bench/run_http.sh --suite db`. **Do not edit by hand** — the next run overwrites it.

The endpoints a service puts in front of a database — TechEmpower's five tests and HttpArena's `async-db` profile — served by `bench/http_server.nu` (the `packages/http` HttpApp facade in `http_app_async` mode, the database through `packages/psql`: one connection that every fiber's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `pg_query_many`) and by the Rust peer `bench/rust_http_server` (hyper on tokio's multi-thread runtime, the database through `tokio-postgres`: one client every task's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `try_join_all`). Both serve the same bytes (`bench/http_db_schema.sql`: 10 000 `world` rows, TechEmpower's 12 fortunes, 100 000 `items`, deterministic), and every endpoint is checked on both before a request is timed. Node has no database peer here.

**`CPU us/req` is the column to compare.** Server CPU time (`utime+stime` over every thread, read from `/proc/<pid>/stat` around the measured window) divided by the exact number of responses: what one request costs the server, whoever is the bottleneck. `req/s` here is often the database's ceiling rather than the server's — the database has cores of its own, one backend per connection — so two servers can show the same `req/s` at very different costs. The latency columns are closed-loop, as in `HTTP_RESULTS.md` (‡ = fewer connections in flight than offered, by Little's law).

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 7763 64-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `30a3c8ad796116e1d08cd195ddf5d077ddc78522` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48518110531 |
| NURL | `v0.100.0-2-g30a3c8ad7` |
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
| Machine load | 1.82 at start (quiet) |

## Endpoint check

Before any timing: `/json`; `/db`; `/queries` with 20, 0, `foo` and 501 (→ 20, 1, 1, 500 rows); `/fortunes` (13 rows, the `<script>` row escaped, the added row present, byte order); `/updates?queries=5`; `/async-db?min=10&max=50&limit=5` (5 items in range, `tags` a list, `rating` an object).

| Server | Check |
|---|---|
| NURL | passed |
| Rust | passed |

## At a glance: server CPU per request

| Endpoint | NURL C=64 | Rust C=64 | NURL/Rust | NURL C=256 | Rust C=256 | NURL/Rust |
|---|---:|---:|---:|---:|---:|---:|
| `/json` | 16.47 | 17.16 | 0.96 | 15.87 | 16.44 | 0.97 |
| `/db` | 45.02 | 44.52 | 1.01 | 46.34 | 43.96 | 1.05 |
| `/queries?queries=20` | 282.49 | 268.52 | 1.05 | 325.75 | 285.36 | 1.14 |
| `/fortunes` | 49.12 | 46.98 | 1.05 | 48.89 | 44.56 | 1.10 |
| `/updates?queries=20` | 363.66 | 270.57 | 1.34 | 399.01 | 283.63 | 1.41 |
| `/async-db?limit=50` | 120.29 | 88.13 | 1.36 | 120.87 | 91.22 | 1.33 |

(µs of server CPU per request; NURL/Rust below 1 means NURL spends less.)

## 1. `/json`

A `{"message":"hello, world!"}` object serialised per request — no database.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **84 630** | **82 275** |
|              | Rust    | 83 403 | 82 220 |
| **p50 (ms)** | NURL    | **0.42** | **4.42** |
|              | Rust    | 0.43 | **4.42** |
| **p99 (ms)** | NURL    | **3.49** | 5.45 |
|              | Rust    | **3.49** | **5.17** |
| **CPU us/req** | NURL    | **16.47** | **15.87** |
|              | Rust    | 17.16 | 16.44 |

## 2. `/db`

One random `world` row by primary key, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 33 308 | **34 636** |
|              | Rust    | **33 628** | 34 368 |
| **p50 (ms)** | NURL    | 1.91 | **7.40** |
|              | Rust    | **1.90** | 7.43 |
| **p99 (ms)** | NURL    | 2.33 | **8.88** |
|              | Rust    | **2.24** | 9.04 |
| **CPU us/req** | NURL    | 45.02 | 46.34 |
|              | Rust    | **44.52** | **43.96** |

## 3. `/queries?queries=20`

N random `world` rows, one query each — all n sent together — as a json array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **2 586** | **2 662** |
|              | Rust    | 2 460 | 2 478 |
| **p50 (ms)** | NURL    | **24.67** | **96.37** |
|              | Rust    | 26.00 | 103.63 |
| **p99 (ms)** | NURL    | **27.16** | **100.92** |
|              | Rust    | 28.27 | 114.75 |
| **CPU us/req** | NURL    | 282.49 | 325.75 |
|              | Rust    | **268.52** | **285.36** |

## 4. `/fortunes`

Every `fortune` row plus one added at request time, sorted by message, as an escaped html table.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 33 098 | 34 038 |
|              | Rust    | **35 632** | **38 221** |
| **p50 (ms)** | NURL    | 1.93 | 7.56 |
|              | Rust    | **1.78** | **6.69** |
| **p99 (ms)** | NURL    | **2.21** | 8.59 |
|              | Rust    | 2.44 | **8.45** |
| **CPU us/req** | NURL    | 49.12 | 48.89 |
|              | Rust    | **46.98** | **44.56** |

## 5. `/updates?queries=20`

N random `world` rows read one query each, each given a new random number, written back by one `update … from unnest(…)`, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **1 894** | **2 021** |
|              | Rust    | 1 875 | 1 868 |
| **p50 (ms)** | NURL    | **33.70** | **127.24** |
|              | Rust    | 33.88 | 137.22 |
| **p99 (ms)** | NURL    | **38.28** | **142.96** |
|              | Rust    | 40.86 | 159.28 |
| **CPU us/req** | NURL    | 363.66 | 399.01 |
|              | Rust    | **270.57** | **283.63** |

## 6. `/async-db?limit=50`

Up to `limit` `items` rows with `price between min and max` (no index: a scan), as `{"items":[…],"count":n}` with a nested `rating` and a jsonb `tags` array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **6 591** | **6 602** |
|              | Rust    | 6 165 | 6 155 |
| **p50 (ms)** | NURL    | **9.70** | **38.76** |
|              | Rust    | 10.38 | 41.61 |
| **p99 (ms)** | NURL    | **10.18** | **40.33** |
|              | Rust    | 10.82 | 42.92 |
| **CPU us/req** | NURL    | 120.29 | 120.87 |
|              | Rust    | **88.13** | **91.22** |

(Best per row in **bold**; latency winners only among non-starved cells. ‡ = closed-loop starved. `n/a` = tool absent; `FAIL` = the server failed its check or did not complete the cell.)

## Notes

- **One database connection per server**, pipelined — the shape both drivers are built for, and one PostgreSQL backend (one core) behind each server. A server that is cheaper per request than the database can keep up with shows it in `CPU us/req`, not in `req/s`.
- **`/updates`** reads its rows one query each (as TechEmpower requires) and writes them back in one statement, ids sorted so two requests touching the same rows lock them in the same order.
- **Against HttpArena's profiles.** `async-db` here has HttpArena's query, parameters, clamping and response shape over synthetic data of the same schema; HttpArena's `fortunes` has 200 rows where TechEmpower's (used here) has 12, so its pages are 15–30x larger.
- Loopback only, HTTP/1.1, plaintext to the database. Compare columns within one run, not across machines.

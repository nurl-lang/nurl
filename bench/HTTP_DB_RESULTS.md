# NURL HTTP + database peer-comparison

Generated `2026-12-19T23:00:54Z` by `bench/run_http.sh --suite db`. **Do not edit by hand** — the next run overwrites it.

The endpoints a service puts in front of a database — TechEmpower's five tests and HttpArena's `async-db` profile — served by `bench/http_server.nu` (the `packages/http` HttpApp facade in `http_app_async` mode, the database through `packages/psql`: one connection that every fiber's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `pg_query_many`) and by the Rust peer `bench/rust_http_server` (hyper on tokio's multi-thread runtime, the database through `tokio-postgres`: one client every task's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `try_join_all`). Both serve the same bytes (`bench/http_db_schema.sql`: 10 000 `world` rows, TechEmpower's 12 fortunes, 100 000 `items`, deterministic), and every endpoint is checked on both before a request is timed. Node has no database peer here.

**`CPU us/req` is the column to compare.** Server CPU time (`utime+stime` over every thread, read from `/proc/<pid>/stat` around the measured window) divided by the exact number of responses: what one request costs the server, whoever is the bottleneck. `req/s` here is often the database's ceiling rather than the server's — the database has cores of its own, one backend per connection — so two servers can show the same `req/s` at very different costs. The latency columns are closed-loop, as in `HTTP_RESULTS.md` (‡ = fewer connections in flight than offered, by Little's law).

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `3b98fa67542d56251a75ce63d90c4b22e811db15` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50549110056 |
| NURL | `v0.104.0-25-g3b98fa675` |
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
| Machine load | 1.71 at start (quiet) |

## Endpoint check

Before any timing: `/json`; `/db`; `/queries` with 20, 0, `foo` and 501 (→ 20, 1, 1, 500 rows); `/fortunes` (13 rows, the `<script>` row escaped, the added row present, byte order); `/updates?queries=5`; `/async-db?min=10&max=50&limit=5` (5 items in range, `tags` a list, `rating` an object).

| Server | Check |
|---|---|
| NURL | passed |
| Rust | passed |

## At a glance: server CPU per request

| Endpoint | NURL C=64 | Rust C=64 | NURL/Rust | NURL C=256 | Rust C=256 | NURL/Rust |
|---|---:|---:|---:|---:|---:|---:|
| `/json` | 11.84 | 12.09 | 0.98 | 12.15 | 12.35 | 0.98 |
| `/db` | 26.02 | 25.21 | 1.03 | 26.49 | 22.90 | 1.16 |
| `/queries?queries=20` | 202.06 | 182.19 | 1.11 | 314.97 | 190.52 | 1.65 |
| `/fortunes` | 28.47 | 28.15 | 1.01 | 28.11 | 26.02 | 1.08 |
| `/updates?queries=20` | 245.32 | 185.15 | 1.32 | 284.76 | 195.77 | 1.45 |
| `/async-db?limit=50` | 84.29 | 57.65 | 1.46 | 88.85 | 58.62 | 1.52 |

(µs of server CPU per request; NURL/Rust below 1 means NURL spends less.)

## 1. `/json`

A `{"message":"hello, world!"}` object serialised per request — no database.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **102 868** | **97 399** |
|              | Rust    | 102 022 | 96 754 |
| **p50 (ms)** | NURL    | **0.28** | **1.46** |
|              | Rust    | **0.28** | 1.48 |
| **p99 (ms)** | NURL    | **3.42** | **4.69** |
|              | Rust    | 3.45 | 4.76 |
| **CPU us/req** | NURL    | **11.84** | **12.15** |
|              | Rust    | 12.09 | 12.35 |

## 2. `/db`

One random `world` row by primary key, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 65 810 | 63 567 |
|              | Rust    | **66 393** | **64 775** |
| **p50 (ms)** | NURL    | **0.49** | 4.88 |
|              | Rust    | **0.49** | **4.82** |
| **p99 (ms)** | NURL    | 3.59 | 5.88 |
|              | Rust    | **3.58** | **5.86** |
| **CPU us/req** | NURL    | 26.02 | 26.49 |
|              | Rust    | **25.21** | **22.90** |

## 3. `/queries?queries=20`

N random `world` rows, one query each — all n sent together — as a json array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 4 371 | 4 388 |
|              | Rust    | **4 460** | **4 487** |
| **p50 (ms)** | NURL    | 14.57 | 58.25 |
|              | Rust    | **14.33** | **56.98** |
| **p99 (ms)** | NURL    | 16.08 | 64.08 |
|              | Rust    | **15.51** | **60.67** |
| **CPU us/req** | NURL    | 202.06 | 314.97 |
|              | Rust    | **182.19** | **190.52** |

## 4. `/fortunes`

Every `fortune` row plus one added at request time, sorted by message, as an escaped html table.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 62 718 | 64 126 |
|              | Rust    | **64 435** | **65 779** |
| **p50 (ms)** | NURL    | 0.98 | 3.93 |
|              | Rust    | **0.94** | **3.73** |
| **p99 (ms)** | NURL    | **1.58** | **6.05** |
|              | Rust    | 1.60 | 6.32 |
| **CPU us/req** | NURL    | 28.47 | 28.11 |
|              | Rust    | **28.15** | **26.02** |

## 5. `/updates?queries=20`

N random `world` rows read one query each, each given a new random number, written back by one `update … from unnest(…)`, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 3 039 | 3 150 |
|              | Rust    | **3 219** | **3 176** |
| **p50 (ms)** | NURL    | 21.00 | 80.78 |
|              | Rust    | **19.79** | **80.63** |
| **p99 (ms)** | NURL    | 26.61 | 90.95 |
|              | Rust    | **22.56** | **86.29** |
| **CPU us/req** | NURL    | 245.32 | 284.76 |
|              | Rust    | **185.15** | **195.77** |

## 6. `/async-db?limit=50`

Up to `limit` `items` rows with `price between min and max` (no index: a scan), as `{"items":[…],"count":n}` with a nested `rating` and a jsonb `tags` array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **9 938** | **9 891** |
|              | Rust    | 9 177 | 9 209 |
| **p50 (ms)** | NURL    | **6.42** | **25.86** |
|              | Rust    | 6.97 | 27.82 |
| **p99 (ms)** | NURL    | **6.76** | **27.19** |
|              | Rust    | 7.17 | 28.58 |
| **CPU us/req** | NURL    | 84.29 | 88.85 |
|              | Rust    | **57.65** | **58.62** |

(Best per row in **bold**; latency winners only among non-starved cells. ‡ = closed-loop starved. `n/a` = tool absent; `FAIL` = the server failed its check or did not complete the cell.)

## Notes

- **One database connection per server**, pipelined — the shape both drivers are built for, and one PostgreSQL backend (one core) behind each server. A server that is cheaper per request than the database can keep up with shows it in `CPU us/req`, not in `req/s`.
- **`/updates`** reads its rows one query each (as TechEmpower requires) and writes them back in one statement, ids sorted so two requests touching the same rows lock them in the same order.
- **Against HttpArena's profiles.** `async-db` here has HttpArena's query, parameters, clamping and response shape over synthetic data of the same schema; HttpArena's `fortunes` has 200 rows where TechEmpower's (used here) has 12, so its pages are 15–30x larger.
- Loopback only, HTTP/1.1, plaintext to the database. Compare columns within one run, not across machines.

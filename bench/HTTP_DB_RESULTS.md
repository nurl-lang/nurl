# NURL HTTP + database peer-comparison

Generated `2026-12-09T03:51:04Z` by `bench/run_http.sh --suite db`. **Do not edit by hand** — the next run overwrites it.

The endpoints a service puts in front of a database — TechEmpower's five tests and HttpArena's `async-db` profile — served by `bench/http_server.nu` (the `packages/http` HttpApp facade in `http_app_async` mode, the database through `packages/psql`: one connection that every fiber's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `pg_query_many`) and by the Rust peer `bench/rust_http_server` (hyper on tokio's multi-thread runtime, the database through `tokio-postgres`: one client every task's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `try_join_all`). Both serve the same bytes (`bench/http_db_schema.sql`: 10 000 `world` rows, TechEmpower's 12 fortunes, 100 000 `items`, deterministic), and every endpoint is checked on both before a request is timed. Node has no database peer here.

**`CPU us/req` is the column to compare.** Server CPU time (`utime+stime` over every thread, read from `/proc/<pid>/stat` around the measured window) divided by the exact number of responses: what one request costs the server, whoever is the bottleneck. `req/s` here is often the database's ceiling rather than the server's — the database has cores of its own, one backend per connection — so two servers can show the same `req/s` at very different costs. The latency columns are closed-loop, as in `HTTP_RESULTS.md` (‡ = fewer connections in flight than offered, by Little's law).

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 7763 64-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `a098bece1dcf9a36ad8d9801f4dc80cf2523a2a8` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48221332298 |
| NURL | `v0.99.0-32-ga098bece1` |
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
| Machine load | 1.96 at start (quiet) |

## Endpoint check

Before any timing: `/json`; `/db`; `/queries` with 20, 0, `foo` and 501 (→ 20, 1, 1, 500 rows); `/fortunes` (13 rows, the `<script>` row escaped, the added row present, byte order); `/updates?queries=5`; `/async-db?min=10&max=50&limit=5` (5 items in range, `tags` a list, `rating` an object).

| Server | Check |
|---|---|
| NURL | passed |
| Rust | passed |

## At a glance: server CPU per request

| Endpoint | NURL C=64 | Rust C=64 | NURL/Rust | NURL C=256 | Rust C=256 | NURL/Rust |
|---|---:|---:|---:|---:|---:|---:|
| `/json` | 16.31 | 16.94 | 0.96 | 15.86 | 16.30 | 0.97 |
| `/db` | 44.72 | 44.45 | 1.01 | 44.31 | 44.26 | 1.00 |
| `/queries?queries=20` | 256.69 | 250.39 | 1.03 | 308.49 | 261.41 | 1.18 |
| `/fortunes` | 48.23 | 47.14 | 1.02 | 45.52 | 46.79 | 0.97 |
| `/updates?queries=20` | 347.43 | 258.59 | 1.34 | 378.84 | 264.31 | 1.43 |
| `/async-db?limit=50` | 116.90 | 83.29 | 1.40 | 118.14 | 86.85 | 1.36 |

(µs of server CPU per request; NURL/Rust below 1 means NURL spends less.)

## 1. `/json`

A `{"message":"hello, world!"}` object serialised per request — no database.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **84 097** | **82 146** |
|              | Rust    | 83 230 | 80 483 |
| **p50 (ms)** | NURL    | **0.42** | **4.42** |
|              | Rust    | 0.43 | 4.45 |
| **p99 (ms)** | NURL    | **3.49** | 5.22 |
|              | Rust    | **3.49** | **5.15** |
| **CPU us/req** | NURL    | **16.31** | **15.86** |
|              | Rust    | 16.94 | 16.30 |

## 2. `/db`

One random `world` row by primary key, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 33 275 | 33 825 |
|              | Rust    | **33 705** | **33 931** |
| **p50 (ms)** | NURL    | 1.91 | 7.57 |
|              | Rust    | **1.89** | **7.56** |
| **p99 (ms)** | NURL    | 2.28 | **8.24** |
|              | Rust    | **2.23** | 8.27 |
| **CPU us/req** | NURL    | 44.72 | 44.31 |
|              | Rust    | **44.45** | **44.26** |

## 3. `/queries?queries=20`

N random `world` rows, one query each — all n sent together — as a json array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **2 685** | **2 754** |
|              | Rust    | 2 562 | 2 601 |
| **p50 (ms)** | NURL    | **23.78** | **93.15** |
|              | Rust    | 24.98 | 98.80 |
| **p99 (ms)** | NURL    | 27.20 | **98.37** |
|              | Rust    | **27.09** | 104.80 |
| **CPU us/req** | NURL    | 256.69 | 308.49 |
|              | Rust    | **250.39** | **261.41** |

## 4. `/fortunes`

Every `fortune` row plus one added at request time, sorted by message, as an escaped html table.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 32 957 | **37 495** |
|              | Rust    | **35 556** | 36 072 |
| **p50 (ms)** | NURL    | 1.94 | **6.83** |
|              | Rust    | **1.78** | 7.11 |
| **p99 (ms)** | NURL    | 2.20 | 8.34 |
|              | Rust    | **2.19** | **8.03** |
| **CPU us/req** | NURL    | 48.23 | **45.52** |
|              | Rust    | **47.14** | 46.79 |

## 5. `/updates?queries=20`

N random `world` rows read one query each, each given a new random number, written back by one `update … from unnest(…)`, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 1 894 | **2 069** |
|              | Rust    | **1 958** | 1 970 |
| **p50 (ms)** | NURL    | 32.83 | **124.15** |
|              | Rust    | **32.61** | 130.72 |
| **p99 (ms)** | NURL    | 41.96 | 145.09 |
|              | Rust    | **36.14** | **136.35** |
| **CPU us/req** | NURL    | 347.43 | 378.84 |
|              | Rust    | **258.59** | **264.31** |

## 6. `/async-db?limit=50`

Up to `limit` `items` rows with `price between min and max` (no index: a scan), as `{"items":[…],"count":n}` with a nested `rating` and a jsonb `tags` array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **6 749** | **6 704** |
|              | Rust    | 6 275 | 6 252 |
| **p50 (ms)** | NURL    | **9.46** | **38.13** |
|              | Rust    | 10.19 | 40.91 |
| **p99 (ms)** | NURL    | **10.04** | **39.93** |
|              | Rust    | 10.58 | 42.35 |
| **CPU us/req** | NURL    | 116.90 | 118.14 |
|              | Rust    | **83.29** | **86.85** |

(Best per row in **bold**; latency winners only among non-starved cells. ‡ = closed-loop starved. `n/a` = tool absent; `FAIL` = the server failed its check or did not complete the cell.)

## Notes

- **One database connection per server**, pipelined — the shape both drivers are built for, and one PostgreSQL backend (one core) behind each server. A server that is cheaper per request than the database can keep up with shows it in `CPU us/req`, not in `req/s`.
- **`/updates`** reads its rows one query each (as TechEmpower requires) and writes them back in one statement, ids sorted so two requests touching the same rows lock them in the same order.
- **Against HttpArena's profiles.** `async-db` here has HttpArena's query, parameters, clamping and response shape over synthetic data of the same schema; HttpArena's `fortunes` has 200 rows where TechEmpower's (used here) has 12, so its pages are 15–30x larger.
- Loopback only, HTTP/1.1, plaintext to the database. Compare columns within one run, not across machines.

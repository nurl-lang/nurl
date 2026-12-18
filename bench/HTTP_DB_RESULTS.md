# NURL HTTP + database peer-comparison

Generated `2026-12-18T14:43:28Z` by `bench/run_http.sh --suite db`. **Do not edit by hand** — the next run overwrites it.

The endpoints a service puts in front of a database — TechEmpower's five tests and HttpArena's `async-db` profile — served by `bench/http_server.nu` (the `packages/http` HttpApp facade in `http_app_async` mode, the database through `packages/psql`: one connection that every fiber's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `pg_query_many`) and by the Rust peer `bench/rust_http_server` (hyper on tokio's multi-thread runtime, the database through `tokio-postgres`: one client every task's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `try_join_all`). Both serve the same bytes (`bench/http_db_schema.sql`: 10 000 `world` rows, TechEmpower's 12 fortunes, 100 000 `items`, deterministic), and every endpoint is checked on both before a request is timed. Node has no database peer here.

**`CPU us/req` is the column to compare.** Server CPU time (`utime+stime` over every thread, read from `/proc/<pid>/stat` around the measured window) divided by the exact number of responses: what one request costs the server, whoever is the bottleneck. `req/s` here is often the database's ceiling rather than the server's — the database has cores of its own, one backend per connection — so two servers can show the same `req/s` at very different costs. The latency columns are closed-loop, as in `HTTP_RESULTS.md` (‡ = fewer connections in flight than offered, by Little's law).

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 7763 64-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `c07add2ec119bf4828877aa124145d97c5531382` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50314268616 |
| NURL | `v0.103.0-92-gc07add2ec` |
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
| Machine load | 1.97 at start (quiet) |

## Endpoint check

Before any timing: `/json`; `/db`; `/queries` with 20, 0, `foo` and 501 (→ 20, 1, 1, 500 rows); `/fortunes` (13 rows, the `<script>` row escaped, the added row present, byte order); `/updates?queries=5`; `/async-db?min=10&max=50&limit=5` (5 items in range, `tags` a list, `rating` an object).

| Server | Check |
|---|---|
| NURL | passed |
| Rust | passed |

## At a glance: server CPU per request

| Endpoint | NURL C=64 | Rust C=64 | NURL/Rust | NURL C=256 | Rust C=256 | NURL/Rust |
|---|---:|---:|---:|---:|---:|---:|
| `/json` | 16.70 | 17.89 | 0.93 | 16.05 | 16.77 | 0.96 |
| `/db` | 46.65 | 45.12 | 1.03 | 46.06 | 44.89 | 1.03 |
| `/queries?queries=20` | 289.67 | 265.09 | 1.09 | 345.21 | 276.45 | 1.25 |
| `/fortunes` | 47.77 | 48.02 | 0.99 | 46.72 | 47.43 | 0.99 |
| `/updates?queries=20` | 364.61 | 271.93 | 1.34 | 408.34 | 281.25 | 1.45 |
| `/async-db?limit=50` | 125.73 | 87.86 | 1.43 | 131.12 | 93.10 | 1.41 |

(µs of server CPU per request; NURL/Rust below 1 means NURL spends less.)

## 1. `/json`

A `{"message":"hello, world!"}` object serialised per request — no database.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **83 904** | **83 088** |
|              | Rust    | 83 210 | 82 880 |
| **p50 (ms)** | NURL    | **0.42** | **4.41** |
|              | Rust    | **0.42** | **4.41** |
| **p99 (ms)** | NURL    | 3.49 | **5.03** |
|              | Rust    | **3.48** | 5.07 |
| **CPU us/req** | NURL    | **16.70** | **16.05** |
|              | Rust    | 17.89 | 16.77 |

## 2. `/db`

One random `world` row by primary key, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 33 337 | **34 340** |
|              | Rust    | **33 532** | 34 239 |
| **p50 (ms)** | NURL    | 1.90 | 7.51 |
|              | Rust    | **1.89** | **7.46** |
| **p99 (ms)** | NURL    | 2.45 | 8.72 |
|              | Rust    | **2.28** | **8.39** |
| **CPU us/req** | NURL    | 46.65 | 46.06 |
|              | Rust    | **45.12** | **44.89** |

## 3. `/queries?queries=20`

N random `world` rows, one query each — all n sent together — as a json array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **2 558** | **2 596** |
|              | Rust    | 2 469 | 2 481 |
| **p50 (ms)** | NURL    | **24.92** | **98.97** |
|              | Rust    | 25.92 | 103.56 |
| **p99 (ms)** | NURL    | **27.07** | **110.07** |
|              | Rust    | 27.47 | 112.20 |
| **CPU us/req** | NURL    | 289.67 | 345.21 |
|              | Rust    | **265.09** | **276.45** |

## 4. `/fortunes`

Every `fortune` row plus one added at request time, sorted by message, as an escaped html table.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 34 208 | 35 439 |
|              | Rust    | **35 165** | **35 808** |
| **p50 (ms)** | NURL    | 1.85 | 7.23 |
|              | Rust    | **1.80** | **7.16** |
| **p99 (ms)** | NURL    | 2.33 | 9.73 |
|              | Rust    | **2.21** | **8.38** |
| **CPU us/req** | NURL    | **47.77** | **46.72** |
|              | Rust    | 48.02 | 47.43 |

## 5. `/updates?queries=20`

N random `world` rows read one query each, each given a new random number, written back by one `update … from unnest(…)`, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 1 834 | **2 022** |
|              | Rust    | **1 888** | 1 893 |
| **p50 (ms)** | NURL    | **33.59** | **126.64** |
|              | Rust    | 33.88 | 136.23 |
| **p99 (ms)** | NURL    | 42.83 | **132.08** |
|              | Rust    | **36.26** | 144.42 |
| **CPU us/req** | NURL    | 364.61 | 408.34 |
|              | Rust    | **271.93** | **281.25** |

## 6. `/async-db?limit=50`

Up to `limit` `items` rows with `price between min and max` (no index: a scan), as `{"items":[…],"count":n}` with a nested `rating` and a jsonb `tags` array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **6 608** | **6 600** |
|              | Rust    | 6 073 | 6 050 |
| **p50 (ms)** | NURL    | **9.62** | **38.75** |
|              | Rust    | 10.52 | 42.34 |
| **p99 (ms)** | NURL    | **10.53** | **40.53** |
|              | Rust    | 10.90 | 43.61 |
| **CPU us/req** | NURL    | 125.73 | 131.12 |
|              | Rust    | **87.86** | **93.10** |

(Best per row in **bold**; latency winners only among non-starved cells. ‡ = closed-loop starved. `n/a` = tool absent; `FAIL` = the server failed its check or did not complete the cell.)

## Notes

- **One database connection per server**, pipelined — the shape both drivers are built for, and one PostgreSQL backend (one core) behind each server. A server that is cheaper per request than the database can keep up with shows it in `CPU us/req`, not in `req/s`.
- **`/updates`** reads its rows one query each (as TechEmpower requires) and writes them back in one statement, ids sorted so two requests touching the same rows lock them in the same order.
- **Against HttpArena's profiles.** `async-db` here has HttpArena's query, parameters, clamping and response shape over synthetic data of the same schema; HttpArena's `fortunes` has 200 rows where TechEmpower's (used here) has 12, so its pages are 15–30x larger.
- Loopback only, HTTP/1.1, plaintext to the database. Compare columns within one run, not across machines.

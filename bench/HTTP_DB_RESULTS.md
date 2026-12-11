# NURL HTTP + database peer-comparison

Generated `2026-12-11T21:05:18Z` by `bench/run_http.sh --suite db`. **Do not edit by hand** — the next run overwrites it.

The endpoints a service puts in front of a database — TechEmpower's five tests and HttpArena's `async-db` profile — served by `bench/http_server.nu` (the `packages/http` HttpApp facade in `http_app_async` mode, the database through `packages/psql`: one connection that every fiber's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `pg_query_many`) and by the Rust peer `bench/rust_http_server` (hyper on tokio's multi-thread runtime, the database through `tokio-postgres`: one client every task's queries are pipelined on, statements prepared once, and the N queries of one `/queries` or `/updates` request sent together with `try_join_all`). Both serve the same bytes (`bench/http_db_schema.sql`: 10 000 `world` rows, TechEmpower's 12 fortunes, 100 000 `items`, deterministic), and every endpoint is checked on both before a request is timed. Node has no database peer here.

**`CPU us/req` is the column to compare.** Server CPU time (`utime+stime` over every thread, read from `/proc/<pid>/stat` around the measured window) divided by the exact number of responses: what one request costs the server, whoever is the bottleneck. `req/s` here is often the database's ceiling rather than the server's — the database has cores of its own, one backend per connection — so two servers can show the same `req/s` at very different costs. The latency columns are closed-loop, as in `HTTP_RESULTS.md` (‡ = fewer connections in flight than offered, by Little's law).

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1018-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077524 KiB |
| Commit | `14415fdc853d6695787e53e020cc4cd780f9db18` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48872095818 |
| NURL | `v0.101.0-13-g14415fdc8` |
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
| Machine load | 1.86 at start (quiet) |

## Endpoint check

Before any timing: `/json`; `/db`; `/queries` with 20, 0, `foo` and 501 (→ 20, 1, 1, 500 rows); `/fortunes` (13 rows, the `<script>` row escaped, the added row present, byte order); `/updates?queries=5`; `/async-db?min=10&max=50&limit=5` (5 items in range, `tags` a list, `rating` an object).

| Server | Check |
|---|---|
| NURL | passed |
| Rust | passed |

## At a glance: server CPU per request

| Endpoint | NURL C=64 | Rust C=64 | NURL/Rust | NURL C=256 | Rust C=256 | NURL/Rust |
|---|---:|---:|---:|---:|---:|---:|
| `/json` | 7.67 | 7.63 | 1.01 | 8.02 | 8.25 | 0.97 |
| `/db` | 16.10 | 16.06 | 1.00 | 15.75 | 15.13 | 1.04 |
| `/queries?queries=20` | 150.15 | 145.52 | 1.03 | 217.57 | 148.22 | 1.47 |
| `/fortunes` | 18.44 | 18.41 | 1.00 | 18.04 | 18.05 | 1.00 |
| `/updates?queries=20` | 177.98 | 142.32 | 1.25 | 205.32 | 147.52 | 1.39 |
| `/async-db?limit=50` | 73.38 | 53.69 | 1.37 | 74.12 | 53.52 | 1.38 |

(µs of server CPU per request; NURL/Rust below 1 means NURL spends less.)

## 1. `/json`

A `{"message":"hello, world!"}` object serialised per request — no database.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **144 851** | **124 116** |
|              | Rust    | 142 434 | 122 512 |
| **p50 (ms)** | NURL    | **0.20** | **1.01** |
|              | Rust    | **0.20** | 1.02 |
| **p99 (ms)** | NURL    | **3.31** | **4.29** |
|              | Rust    | 3.32 | **4.29** |
| **CPU us/req** | NURL    | 7.67 | **8.02** |
|              | Rust    | **7.63** | 8.25 |

## 2. `/db`

One random `world` row by primary key, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **115 421** | 113 685 |
|              | Rust    | 113 474 | **115 101** |
| **p50 (ms)** | NURL    | **0.54** | 2.13 |
|              | Rust    | 0.55 | **2.12** |
| **p99 (ms)** | NURL    | **0.82** | **4.77** |
|              | Rust    | 0.83 | 5.25 |
| **CPU us/req** | NURL    | 16.10 | 15.75 |
|              | Rust    | **16.06** | **15.13** |

## 3. `/queries?queries=20`

N random `world` rows, one query each — all n sent together — as a json array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 6 256 | 6 057 |
|              | Rust    | **6 373** | **6 330** |
| **p50 (ms)** | NURL    | 10.24 | 42.44 |
|              | Rust    | **10.05** | **40.57** |
| **p99 (ms)** | NURL    | 10.48 | 43.03 |
|              | Rust    | **10.31** | **41.04** |
| **CPU us/req** | NURL    | 150.15 | 217.57 |
|              | Rust    | **145.52** | **148.22** |

## 4. `/fortunes`

Every `fortune` row plus one added at request time, sorted by message, as an escaped html table.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | **106 598** | **109 052** |
|              | Rust    | 105 894 | 107 431 |
| **p50 (ms)** | NURL    | **0.59** | **2.31** |
|              | Rust    | 0.60 | 2.36 |
| **p99 (ms)** | NURL    | **0.87** | **4.10** |
|              | Rust    | 0.92 | 4.21 |
| **CPU us/req** | NURL    | 18.44 | **18.04** |
|              | Rust    | **18.41** | 18.05 |

## 5. `/updates?queries=20`

N random `world` rows read one query each, each given a new random number, written back by one `update … from unnest(…)`, as json.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 4 223 | 4 436 |
|              | Rust    | **4 621** | **4 684** |
| **p50 (ms)** | NURL    | 15.13 | 57.73 |
|              | Rust    | **13.88** | **54.91** |
| **p99 (ms)** | NURL    | 16.44 | 61.32 |
|              | Rust    | **15.04** | **58.42** |
| **CPU us/req** | NURL    | 177.98 | 205.32 |
|              | Rust    | **142.32** | **147.52** |

## 6. `/async-db?limit=50`

Up to `limit` `items` rows with `price between min and max` (no index: a scan), as `{"items":[…],"count":n}` with a nested `rating` and a jsonb `tags` array.

|              | Server  | C = 64 | C = 256 |
|--------------|---------|--------:|--------:|
| **req/s**    | NURL    | 13 953 | 13 958 |
|              | Rust    | **14 064** | **14 296** |
| **p50 (ms)** | NURL    | **4.59** | 18.35 |
|              | Rust    | 4.80 | **18.09** |
| **p99 (ms)** | NURL    | **4.71** | **18.65** |
|              | Rust    | 4.99 | 19.62 |
| **CPU us/req** | NURL    | 73.38 | 74.12 |
|              | Rust    | **53.69** | **53.52** |

(Best per row in **bold**; latency winners only among non-starved cells. ‡ = closed-loop starved. `n/a` = tool absent; `FAIL` = the server failed its check or did not complete the cell.)

## Notes

- **One database connection per server**, pipelined — the shape both drivers are built for, and one PostgreSQL backend (one core) behind each server. A server that is cheaper per request than the database can keep up with shows it in `CPU us/req`, not in `req/s`.
- **`/updates`** reads its rows one query each (as TechEmpower requires) and writes them back in one statement, ids sorted so two requests touching the same rows lock them in the same order.
- **Against HttpArena's profiles.** `async-db` here has HttpArena's query, parameters, clamping and response shape over synthetic data of the same schema; HttpArena's `fortunes` has 200 rows where TechEmpower's (used here) has 12, so its pages are 15–30x larger.
- Loopback only, HTTP/1.1, plaintext to the database. Compare columns within one run, not across machines.

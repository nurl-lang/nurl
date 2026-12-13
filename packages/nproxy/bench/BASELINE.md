# Baseline before nproxy's first change (main c48b376f8, 2026-12-09)

Compile (setarch -R, build/nurlc, IR only):

| Source | instructions:u | wall | peak RSS |
|---|---:|---:|---:|
| compiler/nurlc.nu | 25 875 067 271 | 7.48–7.63 s | 190 332 KB |
| bench/http_server.nu | 10 837 062 252 | 2.89–2.93 s | 101 120 KB |

Run time: bench/run_http.sh (DURATION=8 ITERS=1 CONCURRENCIES="1 50 256")

## 1. Plaintext HTTP

|              | Server  | C = 1 | C = 50 | C = 256 |
|--------------|---------|--------:|--------:|--------:|
| **req/s**    | NURL    | **12 006** | **212 503** | **245 099** |
|              | Rust    | 9 061 | 198 396 | 232 305 |
|              | Node    | 8 357 | 20 694 | 21 008 |
| **p50 (ms)** | NURL    | **0.07** | **0.22** | **0.95** |
|              | Rust    | 0.11 | 0.23 | 1.03 |
|              | Node    | 0.11 | 2.32 | 11.84 |
| **p99 (ms)** | NURL    | **0.18** | **0.55** | **2.09** |
|              | Rust    | 0.20 | 0.76 | 2.81 |
|              | Node    | 0.23 | 4.86 | 15.20 |
| **CPU us/req** | NURL    | **42.89** | **23.68** | 21.98 |
|              | Rust    | 52.68 | 24.93 | **21.90** |
|              | Node    | 87.30 | 49.11 | 48.12 |

## 2. TLS (HTTPS)

|              | Server  | C = 1 | C = 50 | C = 256 |
|--------------|---------|--------:|--------:|--------:|
| **req/s**    | NURL    | **10 105** | **176 130** | **184 699** |
|              | Rust    | 8 184 | 153 485 | 180 598 |
|              | Node    | 6 338 | 16 518 | 15 592 |
| **p50 (ms)** | NURL    | **0.09** | **0.28** | **1.25** |
|              | Rust    | 0.12 | 0.30 | 1.27 |
|              | Node    | 0.15 | 2.92 | 15.71 |
| **p99 (ms)** | NURL    | **0.19** | **0.65** | 4.21 |
|              | Rust    | 0.23 | 0.89 | **3.27** |
|              | Node    | 0.27 | 4.49 | 20.25 |
| **CPU us/req** | NURL    | **47.24** | **26.08** | **25.06** |
|              | Rust    | 56.04 | 30.54 | 28.25 |
|              | Node    | 119.09 | 61.31 | 67.12 |

(Best per row in **bold**; latency winners are chosen only among non-starved cells. ‡ = closed-loop starved. `n/a` = tool absent; `FAIL` = the server did not complete that cell.)

## 3. Connection-setup rate (new connection per request)

`--disable-keepalive`, so each request pays a fresh connection. For `http` that is the accept/teardown rate; for `https` it is **TLS handshakes per second** — the pure-NURL P-256 ECDHE + ECDSA-verify path (no OpenSSL, no AES-NI-tier handshake assembly) against rustls and Node. This is the cost a short-lived-connection edge deployment actually pays, and the one the keep-alive tables above amortise to nothing.

| Server | http conn/s | https handshakes/s |
|--------|------------:|-------------------:|
| NURL   | 21 914 | **12 082** |
| Rust   | **37 708** | 11 438 |
| Node   | 7 401 | 1 341 |

## Notes

- **What the TLS tables measure.** With keep-alive, a connection handshakes once and then serves many requests, so the section-2 gap to plaintext is the per-record AEAD, *not* the handshake. The handshake cost lives in section 3, where every request is a new connection.
- Rust serves TLS through `tokio-rustls`; Node through its built-in `https` module. Each uses its conventional stack, so the columns compare deployments, not just ciphers.
- Loopback only, HTTP/1.1 only, 14-byte body. No HTTP/2. Absolute numbers depend heavily on the host; compare columns within one run, not across machines.

### Planned rigor

Known limits of this harness, in priority order — each is a measurement this run does **not** yet make, called out so a reader does not have to guess:
1. **Open-loop latency.** Replace the closed-loop latency columns with a fixed-rate generator (`oha -q`, or `wrk2`/`vegeta`) at 50/80/95 % of each server's measured throughput, reporting p50/p99/p99.9/max. Closed loop cannot measure latency above capacity (coordinated omission), which is why saturated cells are marked ‡ rather than trusted.
2. ~~**Core isolation.**~~ **Done** — the server and the generator run on disjoint core sets via `taskset` and every runtime that sizes a pool from `nproc` is given the same worker count. See the Environment block; a run on fewer than 4 cores, or without `taskset`, says so there instead.
3. ~~**CPU-time per request.**~~ **Done**, and without the `getrusage` call the original plan wanted in each server: `utime+stime` read externally from `/proc/<pid>/stat` is the same figure and needs no code change in any peer, so NURL, Rust and Node are all measured the same way. Divided by the exact response count from oha's status-code histogram, never by `rps x duration`.
4. **Record-layer throughput.** Re-run TLS with 16 KB and 1 MB bodies; a 14-byte body exercises the handshake and framing, not the AEAD stream.

# After (this change, same machine, 2026-12-09)

The change touches the compiler not at all and the standard library in
three places: `std/net.nu` (the `_async` pair on TLS, `tcp_read_into`
keeping no memory for an empty buffer while it waits), `std/sysinfo.nu`
(`sys_fd_limit`, `sys_fd_limit_raise`) and one runtime function.

Compile (setarch -R, build/nurlc, IR only):

| Source | instructions:u | Δ vs main | peak RSS |
|---|---:|---:|---:|
| compiler/nurlc.nu | 25 875 069 997 | +0.00 % | 189 928 KB (−0.2 %) |
| bench/http_server.nu | 10 846 796 653 | +0.09 % | 100 772 KB (−0.3 %) |

The +9.7 M instructions on a program that imports `std/net.nu` are the
new `net.nu` lines, measured A/B with only that file swapped: the TLS
checks are +4.5 M and the empty-buffer path +5.3 M. Nothing in `net.nu`
is unused, so there is nothing to trade them against there.

Run time: `bench/run_http.sh` with the same settings gave the same
figures within noise at C = 50 and 256, plain and TLS. Plaintext at
C = 1 read 9–13 % lower, but TLS at C = 1, which never reaches the
changed code, moved as much that afternoon, so the CPU's clock had
drifted. A/B with the same server built against main's `net.nu` and
against this one, run alternately (CPU µs per request, read from
`/proc/<pid>/stat`):

| | main `net.nu` | this `net.nu` |
|---|---:|---:|
| C = 1 (3 runs) | 53.67 / 53.33 / 59.83 | 49.50 / 47.50 / 51.83 |
| C = 50 (2 runs) | 23.80 / 22.77 | 23.77 / 22.75 |

## Review round (same machine, 2026-12-09)

The fixes from the first review were measured A/B against the build before
them, alternated, on the same pinned cores (3 workers on cores 3–5, oha on
6–11, CPU µs per request read from `/proc/<pid>/stat`):

| | before | after |
|---|---:|---:|
| proxied, C = 256 (3 runs) | 34.15 / 33.60 / 33.90 µs | 34.60 / 34.75 / 34.60 µs |
| fixed answer, C = 256 (2 runs) | 18.97 / 19.03 µs | 18.97 / 19.20 µs |
| RSS at start / 10 000 idle connections | 2.67 MB / 59.5–59.7 MB | 2.64 MB / 59.1–59.7 MB |

Proxied requests cost about 2 % more CPU: that is the one non-blocking
read a pooled upstream connection now gets before it is reused, which
keeps a stray or late response from being handed to the next client and
finds a connection the upstream closed before a request is sent on it.
Fixed answers and memory are unchanged within noise. Throughput through
the proxy stays above nginx's on the same cores (≈ 86 k vs 70 k req/s).

The second review round (read deadlines over TLS records, no Vec per
chunk scan, HEAD-aware errors, failures counted from broken responses)
was measured the same way against the first round's build, alternated:
proxied 34.43 / 34.90 / 35.20 µs before, 34.97 / 34.43 / 34.23 µs after;
fixed answer 19.53 / 19.33 µs before, 19.30 / 19.97 µs after. Both are
unchanged within noise.

The third round (TLS records bounded as a whole by the socket's timeout;
read deadlines keep the socket's own timeout) was measured against the
second round's build, alternated, CPU time and instructions per request
(`perf stat -e instructions:u,instructions:k` on the proxy over a fixed
number of requests):

| | CPU µs before | CPU µs after | user instr. before → after | kernel instr. before → after |
|---|---:|---:|---:|---:|
| HTTPS keep-alive, fixed answer | 23.30–23.45 | 23.55–24.10 | 14 294 → 14 368 | 29 142 → 29 131 |
| proxied, plain | 34.40–34.63 | 34.67–35.20 | 17 125 → 17 200 | 58 989 → 59 004 |
| fixed answer, plain | 19.27–19.33 | 19.20 | | |

The work per request is unchanged within 0.5 % of user instructions
(+75, 0.2 % of the total with the kernel's). The CPU time moved 1–2 %
on the TLS and proxied paths, which the instruction counts put down to
code placement rather than work. A first attempt that set absolute
deadlines around nproxy's idle waits read the clock on every keep-alive
request and cost 2 % in instructions-backed time; the bound moved into
the record layer, where no clock is read while records arrive whole.

The fourth round (the record bound per read call; transport timeouts)
against the third, instructions per request: HTTPS keep-alive user
14 348 → 14 298, kernel 29 151 → 29 135; proxied plain user 17 198 →
17 108. Neutral, within noise.

The fifth round (one TLS read bounded as a whole from its first wait;
a partly arrived request gets the header timeout) against the fourth:
HTTPS keep-alive CPU 23.45–24.20 → 23.50–23.65 µs per request; user
instructions 14 331 → 14 449 (+0.8 %, one clock read before each park
on a TLS read; the kernel's 29 159 → 29 165, so +0.3 % of the total);
proxied plain user 17 185 → 17 115. The fourth round read no clock
until a record came in pieces, but then a byte arriving late in a wait
restarted a full timeout (up to twice the timeout); the reactor reads
no clock on its fast path, so the bound's start costs this one read.

# Byte ranges (AGORA-1215, same machine, 2026-12-10)

Baseline: main a86b1d0c3, recorded before the first change. Compile
(setarch -R, build/nurlc, IR only; no compiler change in this work):

| Source | before: instructions:u / peak RSS | after | Δ |
|---|---:|---:|---:|
| compiler/nurlc.nu | 25 372 651 445 / 182 836 KB | unchanged (not touched) | 0 |
| bench/http_server.nu | 10 346 313 570 / 95 960 KB | 10 426 800 996 / 97 828 KB | +0.78 % |
| packages/nproxy/src/main.nu | 5 176 610 464 / 52 320 KB | 5 269 359 617 / 52 728 KB | +1.79 % |
| stdlib/ext/http_static.nu | 6 856 384 660 / 64 628 KB | 6 936 858 112 / 64 984 KB | +1.17 % |

The growth is the new code being compiled, not a slower compiler: an
A/B with only `$ stdlib/ext/http_range.nu` added to the old
http_static.nu costs +54 M, of which range_eval is 26 M. Compiling a
function costs the same in both contexts per call site (measured with
generated bodies of 100 calls each). bench/http_server.nu grows because
packages/http's static handler is serve_static.

Run time (3 workers on cores 3–5, oha -c 64 for 5 s on 6–11, CPU µs
per request from /proc/<pid>/stat, A/B alternated twice, two runs each):

| | before | after |
|---|---:|---:|
| fixed answer | 19.85–20.29 | 20.04–20.26 |
| static, 14 B file | 44.12–44.90 | 44.78–45.03 |
| static, 1 MiB file | 243.8–251.0 | 244.6–256.0 |
| proxied | 37.02–38.23 | 37.50–37.76 |
| RSS after the runs | 3.7–4.5 MB | 3.8–4.5 MB |

A whole-file answer now also says `Accept-Ranges: bytes` and looks for
one Range field. That is within noise in every row.

# HTTP/2 (AGORA-1216, same machine, 2026-12-10)

Against the same baseline (main a86b1d0c3). Compile (setarch -R, IR only):

| Source | before | after | Δ |
|---|---:|---:|---:|
| compiler/nurlc.nu | 25 372 651 445 | 25 372 653 245 | 0.00 % |
| bench/http_server.nu | 10 346 313 570 / 95 960 KB | 10 453 117 396 / 98 128 KB | +1.03 % (Range +0.78, this +0.25) |
| packages/nproxy/src/main.nu | 5 176 610 464 / 52 320 KB | 6 220 811 827 / 60 332 KB | +20.2 % (the HTTP/2 server it now holds) |

Run time, HTTP/1.1 paths, instructions per request (perf stat on the
proxy, 200 000 requests, oha -c 64; user / kernel):

| | before | after |
|---|---:|---:|
| fixed answer | 11 296 / 28 387 | 11 061 / 28 418 (−2.1 % user) |
| static, 14 B file | 20 282 / 66 589 | 17 570 / 66 562 (−13.4 % user) |
| proxied | 18 152 / 60 915 | 17 762 / 60 297 (−2.1 % user, −1.0 % kernel) |

The new client I/O layer (ctx.nu cx_write) cost about 170 user instructions
per request. Two changes more than pay for it: request heads are checked by
bit-map character classes, and the standard library's `posix_const`
(nurl_native_constant) now keeps each answer instead of scanning a hundred
names with strcmp. pfile_open asked seven of those per static file.

HTTP/2, same cores (3 workers), oha `--http2 -c 8 -p 8` (64 streams at
once) against HTTP/1.1 `-c 64`:

| | HTTP/1.1 req/s · p50 · p99 · CPU µs | HTTP/2 req/s · p50 · p99 · CPU µs |
|---|---|---|
| fixed answer | 146 933 · 0.43 · 0.60 ms · 20.3 | 101 413 · 0.62 · 1.15 ms · 28.7 |
| proxied | 73 233 · 0.69 · 3.71 ms · 37.9 | 59 574 · 1.06 · 1.61 ms · 49.1 |
| static, 14 B | 67 353 · 0.93 · 1.24 ms · 44.4 | 69 120 · 0.91 · 1.68 ms · 42.4 |

Peak RSS over all six runs: 15.9 MB. An HTTP/2 request costs more CPU than
an HTTP/1.1 one for now, mostly in allocation: the standard library's
header lists are owned Strings, and each stream's context is fresh. The
proxied p99 is lower than HTTP/1.1's. Static files cost less, because a
stream's DATA leaves in fewer system calls than a response per
connection.

# HTTP/3, and the review round of HTTP/2 (AGORA-1216, AGORA-1217, 2026-12-10)

Against the same baseline (main a86b1d0c3). Compile (setarch -R, IR only):

| Source | before | after | Δ |
|---|---:|---:|---:|
| compiler/nurlc.nu | 25 372 651 445 | 25 372 652 579 | 0.00 % |
| bench/http_server.nu | 10 346 313 570 / 95 960 KB | 10 655 642 504 / 99 580 KB | +3.0 % |
| packages/nproxy/src/main.nu | 5 176 610 464 / 52 320 KB | 9 274 248 541 / 91 560 KB | +79 % |

The compiler itself is no slower: the growth is the code these programs now
contain. nproxy holds a whole HTTP/2 server and a whole QUIC + HTTP/3 stack
it did not before. bench/http_server.nu goes through packages/http, which
imports the HTTP/3 server, so the streaming mode added there is compiled for
it too.

Run time, HTTP/1.1 (instructions per request, user / kernel, 200 000
requests):

| | before | after |
|---|---:|---:|
| fixed answer | 11 297 / 28 489 | 11 302 / 28 422 |
| static, 14 B file | 20 304 / 66 683 | 17 836 / 66 585 (−12.2 % user) |
| proxied | 18 179 / 61 062 | 18 183 / 60 679 (−0.6 % kernel) |

HTTP/2 (oha --http2 -c 8 -p 8, 3 workers): fixed answer 103 583 req/s at
28.3 µs CPU, proxied 59 345 req/s at 49.3 µs, static 69 177 req/s at 42.4 µs.
A stream is counted under way until its connection's loop has sent it
(sstream_count_until_done), not by its handler waiting for that: the wait
cost 9 %.

HTTP/3 (bench/h3load.nu, 64 connections, one request after another on each,
the client also NURL on cores 6–11):

| nproxy workers | req/s | p50 | p99 | CPU µs / request | peak RSS |
|---|---:|---:|---:|---:|---:|
| 1 | 18 051 | 3.15 ms | 5.34 ms | 48.4 | 8.9 MB |
| 3 | 13 719 | 4.53 ms | 8.10 ms | 105.6 | 15.3 MB |

One QUIC loop serves an address, so more workers only move the stream
fibers away from it (AGORA-1222: a loop per worker, SO_REUSEPORT). The
client's QUIC stack waits in 2 ms steps, so one connection alone sees 2 ms
per request whatever the server does. The standard library's own buffered
HTTP/3 server, on the same client, does 25 700 req/s at 28 µs: nproxy's
stream path adds a fiber per request and the HTTP/1.1-form head it serves
from.

# WebSockets, and HTTP/3 on every core (AGORA-1229, AGORA-1230, 2026-12-11)

Against main d94c01857. Every A/B here is of `NURL_SPLIT=0` builds: the
default split build moved its partition boundaries when a module was
added and swung nproxy's per-request instructions by 20 % on its own.

**The machine's cores.** CPUs 6–11 of this i7-5930K are the hyperthreads
of 0–5, so the setup above (server on 3–5, generator on 6–11) puts the
generator on the server's own cores: with three busy workers the two
share every physical core. The HTTP/3 scaling numbers below are given
both ways; "isolated" is server on 3–5 alone (9–11 idle), generator on
0–2 and 6–8.

HTTP/1.1, instructions per request (user / kernel):

| | before | after |
|---|---:|---:|
| fixed answer | 9 106 / 28 619 | 8 589 / 28 597 (−5.7 %) |
| static, 14 B file | 15 333 / 67 067 | 14 905 / 67 077 (−2.8 %) |
| proxied | 14 701 / 61 055 | 14 343 / 60 680 (−2.4 %) |

The access log's time is made once a second per connection.

HTTP/2 (oha --http2 -c 8 -p 8 on 6–11, 3 workers):

| | before | after |
|---|---:|---:|
| fixed answer | 106 956 req/s, 27.3 µs | 120 519 req/s, 24.1 µs |
| proxied | 60 454 req/s, 48.2 µs | 63 740 req/s, 45.7 µs |
| static | 70 599 req/s, 41.5 µs | 82 558 req/s, 35.3 µs |
| peak RSS | 15.6 MB | 13.0 MB |

HTTP/3 (bench/h3load.nu, 64 connections, one request after another on
each; the generator now runs its connections on fibers — as threads it
waited 1 ms in every drain of its socket, the stdlib bug fixed here, and
spent more CPU than the server):

| setup | workers | before | after | p50 | p99 | CPU µs / request |
|---|---:|---:|---:|---:|---:|---:|
| generator on 6–11 | 1 | 26 226 req/s | 31 619 req/s | 1.90 ms | 3.35 ms | 37.9 → 31.5 |
| generator on 6–11 | 3 | 24 598 req/s | 67 758 req/s | 0.79 ms | 2.23 ms | 78.7 → 42.6 |
| isolated | 1 | | 39 616 req/s | 1.60 ms | 2.44 ms | 25.1 |
| isolated | 3 | | 86 095 req/s | 0.63 ms | 1.64 ms | 33.1 |

Three workers serve 2.14× (generator on 6–11) to 2.2× (isolated) what one
does; before, three served less than one. The same generator shape over
HTTP/2 (oha --http2 -c 64 -p 1, isolated) costs 28.5 µs a request on one
worker and 35.8 µs on three, so HTTP/3 now costs what HTTP/2 does —
0.88× and 0.92× — and HTTP/2 scales 2.33× on this machine with that
client. Multiplexed (-c 8 -p 8) HTTP/2 needs 13.7 µs: eight streams share
each connection's reads and writes, which one request at a time on 64
connections cannot. The task asked for 2.5× and ≤ 1.2× HTTP/2: the
second holds; the first is above what HTTP/2 itself reaches here (the
cycles per request grow by a third from one busy core to three, the same
instructions — allocator and cache traffic between the cores).

What changed on the HTTP/3 path, in the order it paid: the QUIC packet
sealed and opened where it lies (no Vec per nonce, sample, mask, body,
packet), frames parsed into one kept frame, QPACK's and HPACK's static
tables found by the name's length instead of a 99-way comparison chain
per entry, a stream's bytes written into its frame from the send buffer,
a turn's datagrams sent together (sendmmsg), a fiber woken from a worker
queued on that worker, two QUIC loops per worker (the kernel's
per-address hash then evens out), and the client's 2 ms gone.

WebSocket tunnels: see README (100 MB each way at the direct
connection's speed; 10 000 idle tunnels at 30 KB each).

Compile (instructions, IR only): bench/http_server.nu 10 833 705 625 →
10 910 068 884 (+0.7 %), packages/nproxy/src/main.nu 9 432 334 739 →
9 661 968 292 (+2.4 %): extended CONNECT, the tunnel, the steering and
batching paths are new code these programs compile. compiler/nurlc.nu is
unchanged.

## The response cache (AGORA-1231)

Measured against main e033f4df9 built with the same nurlc. Run time:
`perf stat -e instructions:u,instructions:k` on the proxy over 200 000
requests, `oha -c 64`, two workers, after a 20 000-request warm-up; each
row two runs.

| | before | after |
|---|---:|---:|
| proxied, a location without a cache: user / kernel instructions per request | 15 616–15 619 / 59 535–59 959 | 14 398–14 399 / 59 574–59 680 (−7.8 % user) |
| proxied, req/s | 62 374–64 727 | 59 199–64 364 (noise of the box) |

A request to a location without a cache builds nothing for it: the
cache's per-request state is flags and numbers (`CFill`), and its
buffers (`CFillD`) are made only on the cache path. The −7.8 % user
instructions is code placement around px_handle (the work is the same),
not a saving the change was designed for.

Cache hit vs static file, same server, same small body (8 bytes):

| | user / kernel instructions per request | req/s |
|---|---:|---:|
| cache hit (`/c/fresh`) | 22 228–22 235 / 29 707–29 879 | 95 217–102 633 |
| static file (`/s/f.txt`) | 14 305–14 354 / 67 094–67 101 | 56 423–58 426 |

A hit does more user work (key, two lock rounds, Age and Cache-Status)
but no file system calls, and serves 1.7× the static path's rate.

Compile (setarch -R, IR only, same nurlc): packages/nproxy/src/main.nu
9 722 422 860 → 10 321 504 316 instructions (+6.2 %), peak RSS
95 184 → 100 364 KB, from the code it adds (ext/http_cache.nu,
cache.nu, proxy_cache.nu, std/lru.nu): the compiler itself is unchanged.

Cache hits against nginx 1.29's proxy_cache (bench/cache_vs_nginx.sh;
3 workers each on cores 0-2, upstream on 3-5, oha on 6-11, 200 000
requests for one stored 8-byte response):

| | nproxy | nginx |
|---|---:|---:|
| 50 connections: req/s (p99) | 106 096 (1.3 ms) | 67 685 (1.1 ms) |
| 256 connections: req/s (p99) | 105 694 (7.6 ms) | 67 894 (4.3 ms) |

Soak (bench/cache_soak.sh, SOAK_SECONDS=120, max_mem 8 MB, max_disk
16 MB, a new 4 KB key per request): 1 424 371 responses at 11 869 req/s;
RSS 21 MB warm, 28 MB at most (+7 MB); the disk tier 15 MB at most,
3 903 files. Before std/hashmap.nu cleared tombstones at the same size,
the LRU's index doubled under the churn and the same run reached
+59 MB (and kept doubling).

# SNI and certificate reload (AGORA-1228, same machine, 2026-12-13)

Baseline: main 6c6b5ecee, recorded before the first change. The
compiler is untouched; the standard library gains SNI selection and
copy-on-write certificate sets (std/tls_server.nu, std/net.nu,
std/quic_conn.nu), and nproxy gains certs.nu. nproxy on 4 workers
(cores 0–3), clients on 4–7 and 12–15, `bench/handshakes.nu` with 64
connections for 5 s (X25519MLKEM768, no resumption).

TLS handshakes, main and branch alternated over four rounds, server
instructions per handshake from `perf stat -p` (user / kernel):

| | main | this change | Δ |
|---|---:|---:|---:|
| ECDSA P-256: handshakes/s | 17 593–19 080 | 17 322–18 457 | −1.7 % |
| ECDSA P-256: user / kernel instr per handshake | 951 630 / 114 762 | 956 860 / 114 858 | +0.55 % / +0.08 % |
| ECDSA + ML-DSA-65 twin: handshakes/s | 10 323–10 813 | 10 311–10 387 | −1.6 % |
| ECDSA + ML-DSA-65: user / kernel instr per handshake | 2 642 284 / 124 777 | 2 639 682 / 124 838 | −0.10 % / +0.05 % |

The handshake path does the same work as before when an address has one
certificate set and no names: no SNI is parsed and nothing more is
allocated. The +0.55 % on the ECDSA path comes with generic byte helpers
LTO now leaves out of line, not from code the handshake runs. Classical
clients (oha, X25519, no keep-alive, two rounds of 3 × 5 s): 25 286–26 196 req/s
before, 25 011–25 328 after; HTTPS keep-alive c256 409–437 k before,
399–432 k after, p99 1.0 ms both.

Three sites on one address (a.test, b.test and a default), every client
asking for the default name, so each handshake parses SNI and searches
the names: 16 539–17 054 handshakes/s, against 17 012–17 593 for the
one-certificate configuration in the same runs (−2.4 % on the means). Main could not
serve this configuration.

Memory: RSS at start 3 768 KB (ECDSA) and 3 800 KB (with the ML-DSA
twin), against 3 320–3 424 and 3 440–3 560. The difference is the
P-256 fixed-base table every ECDSA handshake builds on first use, now
built when the key is checked against its certificate. Peak RSS after the
runs is the same: 30 112 KB against 30 108 (ECDSA). A first version
checked the pair by signing and verifying a CertificateVerify. That held
on to the ML-DSA signer's working memory (+688 KB for the server's whole
life), so the check now compares public keys instead (d·G, the RSA
modulus, ML-DSA's `tr`).

Compile (setarch -R, build/nurlc, IR only, same nurlc):

| Source | main | this change | Δ |
|---|---:|---:|---:|
| packages/nproxy/src/main.nu | 10 455 283 253 / 104 428 KB | 10 662 189 256 / 106 588 KB | +1.98 % / +2.1 % |
| bench/http_server.nu | 10 457 399 390 / 101 120 KB | 10 565 420 101 / 101 960 KB | +1.03 % / +0.8 % |

That is the new code being compiled (SNI selection, name validation,
the sites builders, certs.nu); the compiler is unchanged.

A graceful stop with HTTP/3 also no longer waits for a client gone
silent: it ended in about 300 ms once the last request was answered,
where it could take up to `drain_ms` (std/quic_server.nu post_all).

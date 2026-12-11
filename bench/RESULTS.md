# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-11T18:12:23Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V45 96-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `0c8a40e03ec796f04513f59aa334b66594b32dee` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48843609537 |
| NURL | `v0.101.0-12-g0c8a40e03` |
| C | clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117) |
| Rust | rustc 1.100.1 (20ddd0171 2026-11-25) |
| Node | v24.22.3 |
| Python | Python 3.14.4 |

| Setting | Value |
|---|---|
| NURL flags | `nurlc` → LLVM IR; `clang -O2 -flto=thin -c`; link `clang -O2 -flto=thin -Wl,-plugin-opt,O3` (ThinLTO backend at O3 — the standard `nurl.sh` release pipeline) |
| C flags | `clang -O2 -flto=thin -c`; link `clang -O2 -flto=thin -Wl,-plugin-opt,O3` — the identical pipeline, so neither column gets a backend the other lacks |
| Rust flags | `rustc -C opt-level=3` — rustc has no prelink/backend split; opt-level 3 is the `cargo build --release` default |
| Node / Python | `node` / `python3`, no flags |
| Timed runs per cell | up to 5, adaptive: as many as fit in 8000 ms |
| Timed compiles per cell | 3 (median) |
| Per-run timeout | 300 s |
| Workload scale | ×1 — the published contract (`--scale N` / `BENCH_SCALE=N` multiplies it) |

## 1. Run time (median wall clock, ms — lower is better)

Whole-process wall clock, start-up included. Every implementation of a
row prints the same line (section 3), so a row's cells are timings of the
same computation. **Bold** is the fastest cell in the row; `n/a` is a
language the row is not implemented in (bench/manifest.tsv).

| Benchmark | NURL | C | Rust | Node | Python |
|---|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _2.630_ | _2.612_ | _2.752_ | _20.480_ | _10.245_ |
| `lcg` | 29.457 | **29.432** | 29.572 | 1097.487 | 2706.363 |
| `packet_classifier` | **41.628** | 41.759 | 41.830 | 125.532 | 2352.907 |
| `ring_write` | 29.463 | **29.338** | 29.521 | 49.058 | 3370.218 |
| `histogram_bins` | 29.470 | **29.378** | 29.613 | 50.056 | 3081.742 |
| `prefix_scan` | 17.081 | **17.009** | 17.226 | 47.705 | 2218.824 |
| `binary_search` | **15.544** | 15.654 | 16.237 | 67.646 | 3462.660 |
| `sort_window` | **21.072** | 21.957 | 21.263 | 129.726 | 6433.492 |
| `bloom_filter` | 10.114 | **9.964** | 10.098 | 1563.166 | 4189.847 |
| `hash_join` | **16.188** | 16.436 | 18.682 | 1868.193 | 4091.143 |
| `sieve` | 15.846 | 15.806 | **15.472** | 48.441 | 1707.420 |
| `fib` | **19.897** | 19.996 | 20.287 | 74.618 | 537.999 |
| `collatz` | 10.444 | **10.424** | 10.512 | 36.667 | 357.492 |
| `matmul` | 21.250 | 21.212 | **21.188** | 49.653 | 1532.642 |
| `json_parse` | **5.240** | 8.229 | 11.542 | 25.672 | 21.513 |
| `nbody` | **17.352** | 28.305 | 17.950 | 59.142 | 1310.114 |
| `safe_record_array` | 45.213 | **40.011** | 44.162 | n/a | n/a |
| `payload_state_machine` | 61.159 | 61.991 | **58.077** | n/a | n/a |
| `captured_closure_queue` | **72.590** | 76.063 | 82.358 | n/a | n/a |
| `dynamic_method_mix` | 94.615 | 93.650 | **93.174** | n/a | n/a |
| `csv_table_pipeline` | **56.493** | 64.794 | 57.508 | n/a | n/a |
| `chacha20` | **4.727** | 18.846 | 19.973 | n/a | n/a |
| `poly1305` | **7.719** | 16.217 | 16.464 | n/a | n/a |
| `blake2b` | **25.042** | 42.566 | 47.187 | n/a | n/a |
| `sha512` | **30.230** | 30.244 | 32.976 | n/a | n/a |
| `x25519` | **19.914** | 30.284 | 31.034 | n/a | n/a |

## 2. Compile time (median, ms)

NURL's compile is two stages: `nurlc` emits LLVM IR, then `clang`
lowers and links it against `stdlib/runtime.o`. **NURL total** is the
number comparable to the C and Rust columns: a cold compile, measured
against a wiped cache exactly as C and Rust pay their full cost every
time. **NURL rebuild** is the same compile again with the ThinLTO
cache warm — `nurl.sh`'s default on Linux (docs/BUILDING.md → The
ThinLTO cache) — which is what every build after the first costs; C
and Rust have no default equivalent (`ccache`/`sccache` are opt-in
add-ons). The floor row is what each toolchain costs for a program
that does nothing — for NURL that is dominated by the LTO link every
NURL binary pays for, so subtract it to read the marginal cost of the
benchmark itself. Node and Python have no column here: they compile
at run time, inside their own cells above.

| Benchmark | NURL `nurlc` | NURL `clang` | **NURL total** | NURL rebuild | C `clang` | Rust `rustc` |
|---|---:|---:|---:|---:|---:|---:|
| _(floor: empty program)_ | _4.182_ | _53.458_ | _**57.640**_ | _23.332_ | _30.905_ | _48.239_ |
| `lcg` | 4.407 | 57.368 | **61.775** | 23.430 | 36.858 | 55.479 |
| `packet_classifier` | 4.469 | 57.322 | **61.791** | 23.275 | 37.847 | 56.310 |
| `ring_write` | 8.050 | 59.430 | **67.480** | 26.776 | 38.116 | 56.635 |
| `histogram_bins` | 8.057 | 60.307 | **68.364** | 26.835 | 50.729 | 61.396 |
| `prefix_scan` | 8.212 | 59.518 | **67.730** | 27.316 | 40.520 | 61.076 |
| `binary_search` | 8.287 | 59.620 | **67.907** | 27.372 | 39.683 | 63.165 |
| `sort_window` | 8.114 | 60.496 | **68.610** | 27.094 | 43.829 | 63.518 |
| `bloom_filter` | 8.517 | 61.305 | **69.822** | 27.479 | 41.885 | 60.847 |
| `hash_join` | 10.267 | 98.965 | **109.232** | 29.202 | 80.003 | 90.441 |
| `sieve` | 8.306 | 61.195 | **69.501** | 27.883 | 57.788 | 67.869 |
| `fib` | 4.570 | 57.439 | **62.009** | 23.815 | 37.396 | 56.060 |
| `collatz` | 4.592 | 59.115 | **63.707** | 23.845 | 37.830 | 56.109 |
| `matmul` | 8.312 | 59.572 | **67.884** | 27.272 | 44.911 | 71.156 |
| `json_parse` | 26.887 | 175.325 | **202.212** | 46.252 | 66.619 | 125.041 |
| `nbody` | 9.216 | 63.926 | **73.142** | 28.394 | 53.432 | 86.275 |
| `safe_record_array` | 10.520 | 151.185 | **161.705** | 29.575 | 45.423 | 74.736 |
| `payload_state_machine` | 14.319 | 127.550 | **141.869** | 33.836 | 47.754 | 77.236 |
| `captured_closure_queue` | 13.156 | 161.664 | **174.820** | 32.122 | 52.947 | 94.982 |
| `dynamic_method_mix` | 11.790 | 157.614 | **169.404** | 30.905 | 50.648 | 88.989 |
| `csv_table_pipeline` | 47.091 | 310.400 | **357.491** | 66.328 | 125.060 | 188.562 |
| `chacha20` | 35.778 | 264.881 | **300.659** | 54.587 | 57.658 | 88.675 |
| `poly1305` | 29.828 | 169.580 | **199.408** | 48.985 | 59.806 | 97.103 |
| `blake2b` | 19.753 | 166.112 | **185.865** | 38.765 | 59.413 | 95.140 |
| `sha512` | 18.761 | 188.128 | **206.889** | 37.876 | 59.388 | 87.334 |
| `x25519` | 26.302 | 654.448 | **680.750** | 45.219 | 535.319 | 312.031 |

## 3. Correctness gate

Each row is timed only when all of its implementations print the same
line. A speed number for a program computing something else is worthless,
so a mismatch drops the row out of the tables above rather than being
reported as a fast cell.

| Benchmark | Output | Verdict |
|---|---|---|
| `lcg` | `-7585129161289236796` | identical across 5 languages |
| `packet_classifier` | `4205972061` | identical across 5 languages |
| `ring_write` | `8299504528805184357` | identical across 5 languages |
| `histogram_bins` | `1215643728` | identical across 5 languages |
| `prefix_scan` | `492982549` | identical across 5 languages |
| `binary_search` | `805907445` | identical across 5 languages |
| `sort_window` | `2815490238` | identical across 5 languages |
| `bloom_filter` | `2351703` | identical across 5 languages |
| `hash_join` | `6152419568754618368` | identical across 5 languages |
| `sieve` | `664579` | identical across 5 languages |
| `fib` | `9227465` | identical across 5 languages |
| `collatz` | `350` | identical across 5 languages |
| `matmul` | `393199` | identical across 5 languages |
| `json_parse` | `20` | identical across 5 languages |
| `nbody` | `4595260366167553674` | identical across 5 languages |
| `safe_record_array` | `7272179836431339923` | identical across 3 languages |
| `payload_state_machine` | `7410019181044824385` | identical across 3 languages |
| `captured_closure_queue` | `1139091110298229923` | identical across 3 languages |
| `dynamic_method_mix` | `1376727108579200197` | identical across 3 languages |
| `csv_table_pipeline` | `4173891341820504351` | identical across 3 languages |
| `chacha20` | `3720502699256473595` | identical across 3 languages |
| `poly1305` | `2498856793803813402` | identical across 3 languages |
| `blake2b` | `8590291023788228918` | identical across 3 languages |
| `sha512` | `7091519178481951668` | identical across 3 languages |
| `x25519` | `6127485567278337128` | identical across 3 languages |

## 4. Reading the numbers

* A cell near the floor row is mostly process start-up, dynamic linking
  and page faults rather than the benchmark. The rows worth comparing are
  the ones in the tens of milliseconds and up.
* All three compiled back ends are LLVM-based and all three are allowed to
  be clever: LLVM will fold an affine recurrence or unroll a loop by a
  different factor in each language. A cell measures optimised throughput
  of the same algorithm, not the source-level iteration count.
* Nine of the original fifteen benchmarks are defined over 64-bit unsigned integers.
  Python has arbitrary-precision integers and masks; JS has no 64-bit
  integer at all, so those rows use `BigInt` where the algorithm genuinely
  needs 64 bits and Numbers with `Math.imul` where 32 bits suffice. Each
  file says which and why. That gap *is* part of what this table reports.
* `nbody` is the counterweight to the row above, and the only row defined
  over IEEE-754 doubles rather than integers. That is the type JavaScript
  does have — its one numeric type is the double — so Node runs the same
  arithmetic as the compiled backends with no representation tax, and lands
  near 2x C instead of the 30-50x the BigInt rows cost it. It is also the
  only row whose critical path runs through the FPU's long-latency sqrt and
  divide units rather than the integer ALU. All five ports use the same
  operation order and the same struct-of-arrays layout, so the checksum —
  the final energy's bit pattern — is exact across all five.
* `json_parse` is the one row whose gate is "every parser accepted the
  document" rather than a structural checksum: each language uses the
  parser in its own box (Python `json`, Node `JSON.parse`, NURL
  `stdlib/ext/json.nu`), and C and Rust — whose boxes are empty — carry a
  small hand-written recursive-descent parser in the benchmark file.
* `chacha20`, `poly1305`, `blake2b`, `sha512` and `x25519` are NURL / C /
  Rust only. Their NURL file is a driver around the standard library's own
  implementation (stdlib/std/chacha20poly1305.nu, hash_blake2b.nu,
  hash_sha512.nu, x25519.nu) — the row measures the stdlib a NURL program
  actually gets. C and Rust, whose standard libraries have none of the
  five, carry the same formulation written out by hand: Poly1305 at
  radix 2^64 and the donna-c64 X25519 field at radix 2^51, both with
  native 128-bit products. ChaCha20 is the one deliberate difference: C
  and Rust run the scalar RFC rounds, while the stdlib runs it on `v128`
  lanes (`v256` lanes in its x86-64-v3 clone). Each source names its
  RFC/FIPS test vector; x25519 at x1 reproduces RFC 7748's 1000-iteration
  value.
* `safe_record_array`, `payload_state_machine`, `captured_closure_queue`,
  `dynamic_method_mix` and `csv_table_pipeline` are NURL / C / Rust only.
  Each measures one language mechanism — by-value records in a checked
  Vec, payload-bearing enums and results, the closure ABI, trait-object
  dispatch, and the stdlib CSVTable parser with its zero-copy views — and
  is written in safe NURL (no `unsafe`). C spells closures and trait
  objects as the { code, environment } pairs they lower to, and carries
  the CSVTable layout by hand; see bench/README.md for what differs.
* Wall clock on a machine that was not quiesced drifts a few per cent
  between runs, and more on a shared CI runner. Compare deltas between
  runs of the same workflow, not absolutes across machines.

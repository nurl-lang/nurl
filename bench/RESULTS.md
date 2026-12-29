# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-29T22:47:37Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366604 KiB |
| Commit | `714b7e55c983c3da9c66f826f99da7fde9be2d18` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/52629257231 |
| NURL | `v0.107.0` |
| C | clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117) |
| Rust | rustc 1.101.0 (4fe83d837 2026-12-22) |
| Node | v24.24.0 |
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
| _(floor: empty program)_ | _3.078_ | _3.027_ | _3.212_ | _23.795_ | _12.748_ |
| `lcg` | 36.390 | **36.272** | 36.448 | 1461.163 | 4042.122 |
| `packet_classifier` | 51.327 | **51.302** | 51.449 | 129.404 | 3432.561 |
| `ring_write` | 39.062 | **38.979** | 39.172 | 62.725 | 5454.274 |
| `histogram_bins` | **36.626** | 36.721 | 36.793 | 64.343 | 4712.744 |
| `prefix_scan` | 20.979 | **20.970** | 21.128 | 58.582 | 3240.311 |
| `binary_search` | **29.824** | 34.342 | 35.622 | 94.538 | 4880.205 |
| `sort_window` | **25.272** | 25.283 | 25.325 | 128.393 | 9921.871 |
| `bloom_filter` | **15.454** | 16.472 | 17.924 | 2148.627 | 5890.172 |
| `hash_join` | 25.184 | **22.641** | 25.362 | 2602.594 | 5698.876 |
| `sieve` | **18.861** | 23.852 | 20.800 | 63.511 | 2608.594 |
| `fib` | **23.737** | 27.674 | 28.145 | 117.809 | 888.319 |
| `collatz` | 12.552 | **12.496** | 12.902 | 45.337 | 554.903 |
| `matmul` | 38.177 | 38.098 | **38.015** | 63.584 | 2511.923 |
| `json_parse` | **6.392** | 10.877 | 15.385 | 34.534 | 29.216 |
| `nbody` | **22.209** | 41.251 | 22.848 | 80.216 | 2487.178 |
| `safe_record_array` | 50.011 | **48.920** | 56.749 | n/a | n/a |
| `payload_state_machine` | **63.758** | 64.810 | 66.510 | n/a | n/a |
| `captured_closure_queue` | 76.439 | **75.404** | 87.040 | n/a | n/a |
| `dynamic_method_mix` | 105.395 | **102.025** | 103.864 | n/a | n/a |
| `csv_table_pipeline` | **62.241** | 81.811 | 71.559 | n/a | n/a |
| `chacha20` | **6.323** | 34.384 | 29.669 | n/a | n/a |
| `poly1305` | **12.542** | 20.316 | 20.617 | n/a | n/a |
| `blake2b` | **34.458** | 57.302 | 62.787 | n/a | n/a |
| `sha512` | **31.971** | 40.563 | 43.860 | n/a | n/a |
| `x25519` | **31.549** | 44.592 | 45.376 | n/a | n/a |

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
| _(floor: empty program)_ | _5.235_ | _37.337_ | _**42.572**_ | _26.244_ | _38.057_ | _52.411_ |
| `lcg` | 5.290 | 39.200 | **44.490** | 25.003 | 42.602 | 54.717 |
| `packet_classifier` | 5.594 | 39.000 | **44.594** | 25.559 | 44.083 | 55.277 |
| `ring_write` | 8.304 | 40.530 | **48.834** | 28.398 | 44.238 | 56.135 |
| `histogram_bins` | 8.604 | 60.763 | **69.367** | 28.693 | 61.949 | 62.481 |
| `prefix_scan` | 8.476 | 43.043 | **51.519** | 28.775 | 45.979 | 58.543 |
| `binary_search` | 8.518 | 44.071 | **52.589** | 28.557 | 44.813 | 59.681 |
| `sort_window` | 8.866 | 47.537 | **56.403** | 29.110 | 50.477 | 64.364 |
| `bloom_filter` | 9.274 | 45.140 | **54.414** | 29.051 | 48.360 | 60.791 |
| `hash_join` | 11.747 | 77.887 | **89.634** | 31.647 | 97.195 | 96.244 |
| `sieve` | 8.831 | 43.648 | **52.479** | 29.022 | 51.006 | 64.720 |
| `fib` | 5.684 | 38.387 | **44.071** | 25.275 | 43.491 | 55.835 |
| `collatz` | 5.719 | 39.062 | **44.781** | 25.517 | 43.571 | 56.105 |
| `matmul` | 8.976 | 44.957 | **53.933** | 29.086 | 52.439 | 72.023 |
| `json_parse` | 53.031 | 239.098 | **292.129** | 74.166 | 77.708 | 136.461 |
| `nbody` | 9.795 | 63.393 | **73.188** | 30.074 | 63.004 | 84.111 |
| `safe_record_array` | 13.032 | 54.441 | **67.473** | 32.943 | 53.187 | 76.345 |
| `payload_state_machine` | 18.330 | 62.225 | **80.555** | 39.024 | 55.594 | 78.259 |
| `captured_closure_queue` | 16.343 | 72.342 | **88.685** | 36.358 | 61.038 | 99.492 |
| `dynamic_method_mix` | 15.343 | 68.140 | **83.483** | 35.851 | 59.467 | 91.690 |
| `csv_table_pipeline` | 52.806 | 211.582 | **264.388** | 73.421 | 149.679 | 211.254 |
| `chacha20` | 37.854 | 223.021 | **260.875** | 58.317 | 68.987 | 93.776 |
| `poly1305` | 27.526 | 150.280 | **177.806** | 47.967 | 71.597 | 104.210 |
| `blake2b` | 28.319 | 255.577 | **283.896** | 48.668 | 69.136 | 100.907 |
| `sha512` | 33.426 | 142.154 | **175.580** | 53.937 | 68.223 | 89.734 |
| `x25519` | 33.176 | 471.261 | **504.437** | 53.348 | 738.416 | 396.711 |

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

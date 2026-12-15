# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-15T09:44:18Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366624 KiB |
| Commit | `57de076a7f2b99552e88f704c61a8ca72c58f341` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/49509428392 |
| NURL | `v0.103.0` |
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
| _(floor: empty program)_ | _2.991_ | _2.944_ | _3.114_ | _23.665_ | _12.740_ |
| `lcg` | 36.347 | **36.247** | 36.548 | 1485.245 | 4305.904 |
| `packet_classifier` | 51.476 | **51.461** | 51.698 | 128.109 | 3561.856 |
| `ring_write` | 39.210 | **39.064** | 39.227 | 62.431 | 5212.385 |
| `histogram_bins` | 36.722 | **36.621** | 36.785 | 64.200 | 4455.668 |
| `prefix_scan` | **21.006** | 21.089 | 21.149 | 59.288 | 3300.171 |
| `binary_search` | 31.207 | 34.189 | **30.796** | 92.591 | 4834.946 |
| `sort_window` | **25.407** | 25.468 | 25.462 | 128.347 | 8467.150 |
| `bloom_filter` | **15.686** | 16.690 | 17.999 | 2209.497 | 5721.802 |
| `hash_join` | 22.918 | **22.799** | 25.351 | 2668.968 | 5808.150 |
| `sieve` | 21.468 | 24.389 | **21.322** | 62.496 | 2570.218 |
| `fib` | 27.760 | 27.768 | **23.637** | 117.565 | 894.044 |
| `collatz` | 12.548 | **12.438** | 12.623 | 45.859 | 543.354 |
| `matmul` | **37.733** | 38.020 | 37.871 | 63.816 | 2489.963 |
| `json_parse` | **6.547** | 11.011 | 15.723 | 36.660 | 29.485 |
| `nbody` | **22.424** | 41.395 | 23.037 | 77.504 | 2506.499 |
| `safe_record_array` | 51.383 | **48.941** | 56.887 | n/a | n/a |
| `payload_state_machine` | 65.496 | 64.767 | **64.676** | n/a | n/a |
| `captured_closure_queue` | 77.754 | **75.449** | 88.715 | n/a | n/a |
| `dynamic_method_mix` | 101.840 | **101.752** | 125.413 | n/a | n/a |
| `csv_table_pipeline` | **70.923** | 83.316 | 73.933 | n/a | n/a |
| `chacha20` | **6.447** | 34.674 | 29.656 | n/a | n/a |
| `poly1305` | **12.769** | 20.389 | 20.651 | n/a | n/a |
| `blake2b` | **38.835** | 57.019 | 63.051 | n/a | n/a |
| `sha512` | 40.765 | **40.511** | 44.296 | n/a | n/a |
| `x25519` | **29.552** | 44.558 | 45.609 | n/a | n/a |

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
| _(floor: empty program)_ | _5.069_ | _66.595_ | _**71.664**_ | _28.166_ | _37.726_ | _57.904_ |
| `lcg` | 4.972 | 69.267 | **74.239** | 27.091 | 42.643 | 65.993 |
| `packet_classifier` | 5.174 | 70.084 | **75.258** | 27.321 | 43.976 | 65.848 |
| `ring_write` | 9.662 | 71.495 | **81.157** | 31.754 | 44.043 | 65.676 |
| `histogram_bins` | 10.082 | 74.697 | **84.779** | 32.856 | 62.748 | 74.541 |
| `prefix_scan` | 9.938 | 73.446 | **83.384** | 32.511 | 47.308 | 69.144 |
| `binary_search` | 9.971 | 71.985 | **81.956** | 32.121 | 44.724 | 70.355 |
| `sort_window` | 9.937 | 73.453 | **83.390** | 32.227 | 50.413 | 74.673 |
| `bloom_filter` | 10.471 | 73.778 | **84.249** | 32.515 | 48.712 | 72.732 |
| `hash_join` | 13.048 | 123.822 | **136.870** | 35.567 | 97.789 | 108.731 |
| `sieve` | 10.147 | 73.125 | **83.272** | 32.467 | 50.937 | 76.660 |
| `fib` | 5.279 | 71.964 | **77.243** | 27.946 | 44.350 | 66.431 |
| `collatz` | 5.244 | 72.354 | **77.598** | 28.007 | 45.134 | 66.675 |
| `matmul` | 10.257 | 73.328 | **83.585** | 32.582 | 52.527 | 84.598 |
| `json_parse` | 34.194 | 213.268 | **247.462** | 57.723 | 79.282 | 151.888 |
| `nbody` | 11.420 | 76.698 | **88.118** | 34.114 | 64.151 | 98.276 |
| `safe_record_array` | 12.790 | 181.284 | **194.074** | 35.857 | 53.013 | 88.641 |
| `payload_state_machine` | 18.433 | 160.727 | **179.160** | 41.673 | 55.215 | 90.206 |
| `captured_closure_queue` | 16.402 | 197.256 | **213.658** | 39.290 | 61.898 | 114.163 |
| `dynamic_method_mix` | 15.053 | 194.735 | **209.788** | 38.201 | 59.591 | 106.045 |
| `csv_table_pipeline` | 62.796 | 392.893 | **455.689** | 85.913 | 151.379 | 224.291 |
| `chacha20` | 48.236 | 344.067 | **392.303** | 71.171 | 69.928 | 106.816 |
| `poly1305` | 40.192 | 205.748 | **245.940** | 62.652 | 72.537 | 120.413 |
| `blake2b` | 25.051 | 199.576 | **224.627** | 47.735 | 70.441 | 114.885 |
| `sha512` | 24.230 | 240.298 | **264.528** | 47.403 | 69.771 | 103.680 |
| `x25519` | 34.765 | 911.538 | **946.303** | 57.964 | 741.620 | 413.309 |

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

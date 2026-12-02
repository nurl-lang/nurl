# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-02T19:32:04Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `fe96c3aa6160902cc2c3afe3562732eca95b392a` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/46951705237 |
| NURL | `v0.97.0` |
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
| _(floor: empty program)_ | _2.842_ | _2.831_ | _2.989_ | _20.077_ | _11.415_ |
| `lcg` | 31.869 | **31.559** | 31.904 | 1180.855 | 2839.552 |
| `packet_classifier` | 44.683 | 44.273 | **43.751** | 135.646 | 2482.768 |
| `ring_write` | 30.858 | 30.863 | **30.272** | 53.282 | 3433.435 |
| `histogram_bins` | **31.197** | 31.414 | 31.328 | 54.002 | 3121.434 |
| `prefix_scan` | **17.231** | 17.370 | 18.102 | 50.100 | 2303.221 |
| `binary_search` | 17.250 | **16.902** | 17.637 | 73.645 | 3603.327 |
| `sort_window` | 23.519 | **23.338** | 23.376 | 143.523 | 6605.869 |
| `bloom_filter` | 10.859 | **10.815** | 10.994 | 1625.435 | 4116.420 |
| `hash_join` | **17.267** | 17.303 | 19.607 | 1939.495 | 4288.782 |
| `sieve` | 16.679 | 16.405 | **16.335** | 52.963 | 1890.997 |
| `fib` | **21.703** | 21.901 | 22.205 | 82.610 | 577.257 |
| `collatz` | 11.511 | 11.480 | **11.399** | 43.370 | 399.418 |
| `matmul` | 22.832 | **22.657** | 22.981 | 55.504 | 1620.524 |
| `json_parse` | **5.935** | 9.400 | 13.301 | 31.374 | 26.377 |
| `nbody` | **19.333** | 31.109 | 20.538 | 65.679 | 1405.235 |
| `safe_record_array` | 51.022 | **44.887** | 48.128 | n/a | n/a |
| `payload_state_machine` | 65.439 | 66.369 | **64.040** | n/a | n/a |
| `captured_closure_queue` | **78.576** | 83.133 | 87.893 | n/a | n/a |
| `dynamic_method_mix` | 106.722 | **101.054** | 102.421 | n/a | n/a |
| `csv_table_pipeline` | 62.699 | 71.630 | **60.966** | n/a | n/a |
| `chacha20` | **5.511** | 20.830 | 22.888 | n/a | n/a |
| `poly1305` | **8.409** | 17.098 | 17.758 | n/a | n/a |
| `blake2b` | **27.634** | 46.700 | 51.078 | n/a | n/a |
| `sha512` | **32.081** | 34.786 | 35.870 | n/a | n/a |
| `x25519` | **21.691** | 32.893 | 33.863 | n/a | n/a |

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
| _(floor: empty program)_ | _5.469_ | _67.589_ | _**73.058**_ | _28.711_ | _37.519_ | _53.434_ |
| `lcg` | 5.333 | 64.417 | **69.750** | 25.887 | 40.816 | 59.984 |
| `packet_classifier` | 5.487 | 65.670 | **71.157** | 26.587 | 42.556 | 62.269 |
| `ring_write` | 9.773 | 66.348 | **76.121** | 30.591 | 41.886 | 60.289 |
| `histogram_bins` | 9.936 | 67.815 | **77.751** | 31.150 | 58.018 | 68.736 |
| `prefix_scan` | 9.839 | 64.678 | **74.517** | 30.883 | 44.714 | 65.681 |
| `binary_search` | 9.602 | 64.123 | **73.725** | 30.037 | 43.287 | 68.891 |
| `sort_window` | 10.946 | 76.102 | **87.048** | 34.041 | 57.612 | 74.476 |
| `bloom_filter` | 11.362 | 81.756 | **93.118** | 43.204 | 49.588 | 71.106 |
| `hash_join` | 12.041 | 104.061 | **116.102** | 32.223 | 84.869 | 105.439 |
| `sieve` | 10.304 | 66.033 | **76.337** | 31.489 | 48.182 | 71.236 |
| `fib` | 6.525 | 79.978 | **86.503** | 31.332 | 47.553 | 63.870 |
| `collatz` | 5.987 | 69.193 | **75.180** | 28.997 | 44.697 | 65.154 |
| `matmul` | 10.110 | 66.841 | **76.951** | 31.800 | 50.218 | 81.239 |
| `json_parse` | 30.890 | 196.243 | **227.133** | 53.345 | 72.932 | 144.876 |
| `nbody` | 11.442 | 73.045 | **84.487** | 33.680 | 62.832 | 91.489 |
| `safe_record_array` | 13.297 | 175.928 | **189.225** | 35.539 | 54.249 | 87.182 |
| `payload_state_machine` | 19.989 | 152.281 | **172.270** | 42.551 | 53.758 | 90.082 |
| `captured_closure_queue` | 16.132 | 191.411 | **207.543** | 37.979 | 60.736 | 115.230 |
| `dynamic_method_mix` | 14.412 | 181.023 | **195.435** | 36.037 | 58.146 | 100.121 |
| `csv_table_pipeline` | 57.906 | 354.686 | **412.592** | 79.980 | 142.758 | 226.338 |
| `chacha20` | 43.652 | 316.786 | **360.438** | 66.006 | 66.068 | 132.489 |
| `poly1305` | 36.535 | 192.351 | **228.886** | 57.922 | 65.937 | 112.056 |
| `blake2b` | 24.589 | 193.372 | **217.961** | 46.178 | 67.133 | 108.203 |
| `sha512` | 22.876 | 211.006 | **233.882** | 44.647 | 65.534 | 97.925 |
| `x25519` | 31.993 | 671.794 | **703.787** | 53.140 | 592.850 | 340.845 |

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

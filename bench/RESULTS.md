# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-31T09:30:20Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 7763 64-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `05d88d6ad45dee828b0b1eea0c538267d27a5b1d` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/52938773782 |
| NURL | `v0.108.0-28-g05d88d6ad` |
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
| _(floor: empty program)_ | _3.453_ | _3.388_ | _3.633_ | _29.182_ | _16.279_ |
| `lcg` | **41.765** | 42.217 | 41.930 | 1835.728 | 4830.703 |
| `packet_classifier` | 59.443 | 59.348 | **59.254** | 171.643 | 4077.923 |
| `ring_write` | **44.913** | 44.949 | 45.419 | 73.190 | 6191.254 |
| `histogram_bins` | **42.130** | 43.442 | 43.279 | 73.032 | 5873.997 |
| `prefix_scan` | 28.061 | **24.190** | 24.604 | 72.639 | 4216.050 |
| `binary_search` | **37.646** | 43.114 | 44.207 | 116.376 | 6357.742 |
| `sort_window` | 29.685 | **29.669** | 29.921 | 201.884 | 12075.131 |
| `bloom_filter` | **18.674** | 19.307 | 20.328 | 2940.474 | 7293.218 |
| `hash_join` | 30.409 | **29.229** | 32.183 | 3537.635 | 7730.776 |
| `sieve` | **24.483** | 28.905 | 25.930 | 77.336 | 3099.926 |
| `fib` | **27.919** | 32.625 | 32.727 | 143.426 | 1122.137 |
| `collatz` | 14.786 | **14.624** | 14.818 | 55.022 | 696.031 |
| `matmul` | 36.205 | **35.859** | 36.084 | 77.888 | 2939.126 |
| `json_parse` | **7.715** | 13.946 | 19.270 | 40.858 | 38.015 |
| `nbody` | **25.418** | 49.344 | 27.813 | 109.713 | 3040.412 |
| `safe_record_array` | 59.550 | **58.881** | 67.020 | n/a | n/a |
| `payload_state_machine` | **75.120** | 75.151 | 77.888 | n/a | n/a |
| `captured_closure_queue` | 89.797 | **88.043** | 100.044 | n/a | n/a |
| `dynamic_method_mix` | **89.601** | 120.789 | 119.404 | n/a | n/a |
| `csv_table_pipeline` | **69.083** | 97.830 | 86.720 | n/a | n/a |
| `chacha20` | **10.300** | 41.776 | 34.160 | n/a | n/a |
| `poly1305` | **13.632** | 23.740 | 23.795 | n/a | n/a |
| `blake2b` | **39.609** | 67.263 | 71.893 | n/a | n/a |
| `sha512` | **36.990** | 50.261 | 55.115 | n/a | n/a |
| `x25519` | **36.629** | 51.610 | 51.859 | n/a | n/a |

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
| _(floor: empty program)_ | _6.312_ | _42.513_ | _**48.825**_ | _29.923_ | _41.449_ | _58.885_ |
| `lcg` | 6.738 | 44.351 | **51.089** | 29.463 | 49.630 | 65.198 |
| `packet_classifier` | 6.964 | 45.810 | **52.774** | 30.336 | 51.612 | 65.110 |
| `ring_write` | 14.699 | 48.503 | **63.202** | 38.352 | 52.095 | 66.882 |
| `histogram_bins` | 15.137 | 75.856 | **90.993** | 38.337 | 75.518 | 73.719 |
| `prefix_scan` | 15.393 | 54.563 | **69.956** | 39.203 | 54.709 | 70.272 |
| `binary_search` | 16.125 | 60.324 | **76.449** | 41.485 | 55.730 | 75.371 |
| `sort_window` | 16.360 | 62.177 | **78.537** | 40.872 | 61.117 | 80.842 |
| `bloom_filter` | 16.342 | 56.161 | **72.503** | 40.636 | 60.660 | 75.237 |
| `hash_join` | 20.444 | 104.260 | **124.704** | 44.862 | 122.501 | 120.863 |
| `sieve` | 15.516 | 54.294 | **69.810** | 38.695 | 59.249 | 74.809 |
| `fib` | 6.876 | 43.698 | **50.574** | 29.449 | 48.885 | 64.563 |
| `collatz` | 7.028 | 46.631 | **53.659** | 30.369 | 50.881 | 66.180 |
| `matmul` | 15.852 | 56.285 | **72.137** | 39.596 | 62.258 | 87.619 |
| `json_parse` | 68.370 | 296.123 | **364.493** | 92.647 | 97.333 | 170.550 |
| `nbody` | 24.057 | 83.952 | **108.009** | 48.044 | 75.954 | 105.820 |
| `safe_record_array` | 16.693 | 64.426 | **81.119** | 40.202 | 62.525 | 92.872 |
| `payload_state_machine` | 23.740 | 74.543 | **98.283** | 47.538 | 66.007 | 96.207 |
| `captured_closure_queue` | 20.818 | 87.702 | **108.520** | 44.177 | 73.865 | 120.968 |
| `dynamic_method_mix` | 19.310 | 92.485 | **111.795** | 43.793 | 70.693 | 113.380 |
| `csv_table_pipeline` | 96.012 | 395.630 | **491.642** | 119.928 | 188.695 | 264.667 |
| `chacha20` | 52.934 | 283.113 | **336.047** | 77.211 | 85.542 | 119.076 |
| `poly1305` | 37.694 | 190.363 | **228.057** | 62.183 | 83.838 | 128.793 |
| `blake2b` | 37.340 | 321.001 | **358.341** | 61.000 | 83.117 | 124.762 |
| `sha512` | 43.959 | 183.053 | **227.012** | 68.007 | 83.782 | 109.171 |
| `x25519` | 46.975 | 625.796 | **672.771** | 70.019 | 970.484 | 508.860 |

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

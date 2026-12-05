# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-05T10:47:07Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 7763 64-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `26af506b8813673a8faa2c7964163c58a0187936` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/47510474887 |
| NURL | `v0.99.0-6-g26af506b8` |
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
| _(floor: empty program)_ | _3.411_ | _3.428_ | _3.659_ | _28.290_ | _15.485_ |
| `lcg` | 41.742 | **41.447** | 41.664 | 1817.329 | 4786.827 |
| `packet_classifier` | 58.510 | **58.497** | 58.775 | 167.042 | 4021.339 |
| `ring_write` | 44.789 | **44.600** | 44.796 | 71.656 | 6181.302 |
| `histogram_bins` | 42.037 | 43.125 | **41.634** | 72.060 | 5662.156 |
| `prefix_scan` | **24.097** | 24.102 | 24.127 | 69.529 | 4240.676 |
| `binary_search` | 42.194 | 42.041 | **38.061** | 111.825 | 6035.193 |
| `sort_window` | 28.633 | **28.623** | 28.786 | 197.834 | 11782.008 |
| `bloom_filter` | **17.799** | 19.803 | 20.916 | 2786.034 | 7087.314 |
| `hash_join` | **28.883** | 29.130 | 31.740 | 3371.438 | 7622.076 |
| `sieve` | **26.876** | 30.228 | 26.908 | 76.930 | 3084.002 |
| `fib` | 32.315 | 32.241 | **27.776** | 136.433 | 1117.669 |
| `collatz` | 14.901 | **14.635** | 14.806 | 55.552 | 693.234 |
| `matmul` | 36.655 | **36.062** | 36.361 | 76.329 | 3105.135 |
| `json_parse` | **8.441** | 13.788 | 18.848 | 41.333 | 38.266 |
| `nbody` | **26.731** | 49.142 | 27.573 | 104.807 | 2979.666 |
| `safe_record_array` | 58.834 | **57.502** | 66.240 | n/a | n/a |
| `payload_state_machine` | 77.215 | **73.314** | 75.812 | n/a | n/a |
| `captured_closure_queue` | 88.496 | **87.553** | 104.228 | n/a | n/a |
| `dynamic_method_mix` | 123.485 | **117.339** | 150.160 | n/a | n/a |
| `csv_table_pipeline` | **84.968** | 96.732 | 88.123 | n/a | n/a |
| `chacha20` | **9.672** | 41.197 | 33.814 | n/a | n/a |
| `poly1305` | **13.794** | 23.459 | 23.576 | n/a | n/a |
| `blake2b` | **44.493** | 67.048 | 71.658 | n/a | n/a |
| `sha512` | **48.681** | 49.312 | 51.886 | n/a | n/a |
| `x25519` | **35.275** | 51.003 | 52.524 | n/a | n/a |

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
| _(floor: empty program)_ | _6.290_ | _74.995_ | _**81.285**_ | _31.559_ | _41.682_ | _65.716_ |
| `lcg` | 6.475 | 81.180 | **87.655** | 31.337 | 47.983 | 73.243 |
| `packet_classifier` | 6.504 | 80.622 | **87.126** | 31.212 | 48.614 | 74.212 |
| `ring_write` | 13.259 | 82.812 | **96.071** | 38.100 | 49.517 | 74.742 |
| `histogram_bins` | 13.701 | 84.555 | **98.256** | 38.523 | 72.706 | 83.010 |
| `prefix_scan` | 14.078 | 86.294 | **100.372** | 39.784 | 54.549 | 80.733 |
| `binary_search` | 14.065 | 85.888 | **99.953** | 40.220 | 52.906 | 89.635 |
| `sort_window` | 13.765 | 84.007 | **97.772** | 38.556 | 57.084 | 85.611 |
| `bloom_filter` | 14.455 | 85.833 | **100.288** | 39.394 | 55.115 | 80.483 |
| `hash_join` | 17.899 | 146.514 | **164.413** | 42.598 | 118.981 | 127.074 |
| `sieve` | 14.040 | 85.249 | **99.289** | 39.497 | 58.804 | 88.680 |
| `fib` | 6.920 | 83.324 | **90.244** | 32.052 | 49.015 | 76.208 |
| `collatz` | 6.974 | 85.129 | **92.103** | 32.539 | 50.515 | 75.072 |
| `matmul` | 14.850 | 87.357 | **102.207** | 40.818 | 64.900 | 104.842 |
| `json_parse` | 48.309 | 264.986 | **313.295** | 75.092 | 93.952 | 181.402 |
| `nbody` | 15.862 | 90.406 | **106.268** | 41.475 | 75.480 | 113.753 |
| `safe_record_array` | 17.517 | 224.200 | **241.717** | 43.256 | 60.684 | 102.411 |
| `payload_state_machine` | 27.117 | 191.683 | **218.800** | 52.512 | 63.841 | 106.930 |
| `captured_closure_queue` | 22.511 | 246.070 | **268.581** | 48.555 | 72.788 | 132.006 |
| `dynamic_method_mix` | 20.693 | 237.861 | **258.554** | 46.799 | 68.424 | 122.947 |
| `csv_table_pipeline` | 87.220 | 510.679 | **597.899** | 113.063 | 185.637 | 276.061 |
| `chacha20` | 71.079 | 457.488 | **528.567** | 96.835 | 81.204 | 124.485 |
| `poly1305` | 58.242 | 256.401 | **314.643** | 84.707 | 84.833 | 139.762 |
| `blake2b` | 36.172 | 246.256 | **282.428** | 62.162 | 80.675 | 133.687 |
| `sha512` | 34.368 | 307.330 | **341.698** | 60.452 | 80.190 | 120.417 |
| `x25519` | 51.651 | 1069.916 | **1121.567** | 77.075 | 965.061 | 515.892 |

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

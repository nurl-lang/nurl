# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-21T11:09:36Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `9efdac15033c375630707e543606f1c8600be290` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50785960885 |
| NURL | `v0.105.0` |
| C | clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117) |
| Rust | rustc 1.100.1 (20ddd0171 2026-11-25) |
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
| _(floor: empty program)_ | _3.799_ | _3.671_ | _3.961_ | _29.750_ | _16.304_ |
| `lcg` | 41.720 | **41.521** | 41.910 | 1803.803 | 4882.248 |
| `packet_classifier` | 58.822 | **58.793** | 58.940 | 167.571 | 4113.528 |
| `ring_write` | 44.382 | **44.230** | 44.426 | 71.485 | 6448.180 |
| `histogram_bins` | 43.101 | 42.982 | **41.547** | 73.538 | 5781.368 |
| `prefix_scan` | 23.930 | **23.752** | 23.868 | 71.054 | 4273.057 |
| `binary_search` | 41.933 | 41.970 | **37.902** | 112.218 | 6339.740 |
| `sort_window` | 29.405 | **29.277** | 29.372 | 200.541 | 11770.727 |
| `bloom_filter` | **17.999** | 20.415 | 21.057 | 2890.132 | 7205.190 |
| `hash_join` | **28.226** | 28.854 | 31.784 | 3422.195 | 8136.115 |
| `sieve` | 27.496 | 30.522 | **27.283** | 76.857 | 3142.602 |
| `fib` | 30.981 | 32.656 | **28.096** | 139.304 | 1128.343 |
| `collatz` | 14.620 | **14.455** | 14.708 | 56.671 | 682.908 |
| `matmul` | 36.137 | **36.090** | 36.388 | 77.687 | 2958.959 |
| `json_parse` | **8.541** | 13.529 | 18.779 | 42.422 | 38.060 |
| `nbody` | **26.651** | 49.201 | 27.858 | 105.729 | 3026.622 |
| `safe_record_array` | 59.207 | **57.540** | 65.895 | n/a | n/a |
| `payload_state_machine` | 77.018 | **73.424** | 75.668 | n/a | n/a |
| `captured_closure_queue` | 93.190 | **87.851** | 104.307 | n/a | n/a |
| `dynamic_method_mix` | 117.752 | **117.696** | 149.426 | n/a | n/a |
| `csv_table_pipeline` | **84.750** | 99.676 | 89.023 | n/a | n/a |
| `chacha20` | **9.958** | 41.249 | 33.916 | n/a | n/a |
| `poly1305` | **13.568** | 23.119 | 23.634 | n/a | n/a |
| `blake2b` | **44.621** | 67.114 | 72.242 | n/a | n/a |
| `sha512` | 50.001 | **49.403** | 51.831 | n/a | n/a |
| `x25519` | **34.121** | 51.425 | 52.522 | n/a | n/a |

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
| _(floor: empty program)_ | _5.980_ | _78.686_ | _**84.666**_ | _32.327_ | _42.389_ | _70.586_ |
| `lcg` | 5.979 | 88.402 | **94.381** | 32.471 | 51.039 | 77.845 |
| `packet_classifier` | 5.950 | 85.414 | **91.364** | 33.051 | 51.262 | 84.278 |
| `ring_write` | 11.210 | 87.442 | **98.652** | 36.535 | 51.418 | 76.321 |
| `histogram_bins` | 11.320 | 85.921 | **97.241** | 36.475 | 71.707 | 83.099 |
| `prefix_scan` | 11.282 | 83.619 | **94.901** | 35.865 | 51.898 | 78.202 |
| `binary_search` | 11.959 | 89.266 | **101.225** | 37.661 | 52.978 | 84.853 |
| `sort_window` | 11.885 | 87.445 | **99.330** | 37.193 | 57.652 | 91.499 |
| `bloom_filter` | 13.588 | 96.577 | **110.165** | 42.604 | 58.975 | 87.187 |
| `hash_join` | 15.696 | 153.649 | **169.345** | 41.212 | 120.539 | 129.625 |
| `sieve` | 11.575 | 87.776 | **99.351** | 38.012 | 60.064 | 88.383 |
| `fib` | 6.065 | 86.916 | **92.981** | 32.656 | 55.424 | 83.541 |
| `collatz` | 5.984 | 85.415 | **91.399** | 31.117 | 50.069 | 76.486 |
| `matmul` | 12.262 | 87.749 | **100.011** | 37.384 | 61.160 | 98.594 |
| `json_parse` | 45.103 | 272.968 | **318.071** | 72.029 | 94.809 | 184.888 |
| `nbody` | 13.783 | 93.120 | **106.903** | 40.557 | 75.992 | 120.374 |
| `safe_record_array` | 15.385 | 224.271 | **239.656** | 41.145 | 61.044 | 103.474 |
| `payload_state_machine` | 21.871 | 196.500 | **218.371** | 47.818 | 66.477 | 111.879 |
| `captured_closure_queue` | 19.694 | 249.052 | **268.746** | 47.465 | 72.841 | 139.019 |
| `dynamic_method_mix` | 18.244 | 250.491 | **268.735** | 46.690 | 71.819 | 127.927 |
| `csv_table_pipeline` | 80.393 | 503.550 | **583.943** | 107.092 | 184.789 | 284.298 |
| `chacha20` | 64.786 | 438.948 | **503.734** | 91.494 | 83.212 | 131.261 |
| `poly1305` | 54.891 | 261.019 | **315.910** | 80.204 | 85.574 | 141.808 |
| `blake2b` | 31.015 | 252.476 | **283.491** | 57.394 | 82.834 | 138.789 |
| `sha512` | 29.187 | 300.777 | **329.964** | 55.283 | 82.131 | 123.876 |
| `x25519` | 46.363 | 1188.685 | **1235.048** | 72.569 | 969.493 | 527.297 |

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

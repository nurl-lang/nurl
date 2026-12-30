# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-30T00:25:40Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `b465fc4ed4a01b934d9c5edf692a61f9f4dffcc5` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/52644202280 |
| NURL | `v0.107.1` |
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
| _(floor: empty program)_ | _3.434_ | _3.544_ | _3.651_ | _26.515_ | _14.662_ |
| `lcg` | **41.038** | 41.041 | 41.192 | 1792.622 | 4832.676 |
| `packet_classifier` | **58.141** | 58.174 | 58.301 | 165.566 | 4033.251 |
| `ring_write` | 44.251 | **44.180** | 44.252 | 70.079 | 6106.531 |
| `histogram_bins` | 42.660 | **42.501** | 42.702 | 70.693 | 5645.444 |
| `prefix_scan` | 23.703 | **23.489** | 23.883 | 67.451 | 4139.697 |
| `binary_search` | 41.773 | **41.258** | 42.945 | 109.236 | 5951.882 |
| `sort_window` | **28.455** | 28.572 | 28.692 | 197.299 | 11976.972 |
| `bloom_filter` | **17.322** | 19.395 | 20.260 | 3317.507 | 7108.713 |
| `hash_join` | 31.747 | **28.597** | 31.075 | 3433.599 | 7666.880 |
| `sieve` | **21.037** | 27.592 | 24.394 | 73.848 | 3142.762 |
| `fib` | **27.629** | 32.184 | 32.074 | 137.010 | 1154.143 |
| `collatz` | **14.213** | 14.272 | 14.342 | 55.022 | 694.365 |
| `matmul` | 35.939 | **35.824** | 36.230 | 73.611 | 2834.144 |
| `json_parse` | **7.358** | 13.181 | 18.465 | 39.701 | 36.364 |
| `nbody` | **26.256** | 48.677 | 27.240 | 103.005 | 3030.988 |
| `safe_record_array` | 57.219 | **57.036** | 65.720 | n/a | n/a |
| `payload_state_machine` | **72.735** | 73.131 | 76.140 | n/a | n/a |
| `captured_closure_queue` | 88.528 | **87.446** | 98.218 | n/a | n/a |
| `dynamic_method_mix` | 125.762 | 117.294 | **117.164** | n/a | n/a |
| `csv_table_pipeline` | **73.948** | 96.079 | 84.781 | n/a | n/a |
| `chacha20` | **9.585** | 41.124 | 33.553 | n/a | n/a |
| `poly1305` | **13.723** | 23.180 | 23.470 | n/a | n/a |
| `blake2b` | **39.680** | 67.007 | 71.638 | n/a | n/a |
| `sha512` | **36.987** | 49.258 | 54.575 | n/a | n/a |
| `x25519` | **35.706** | 50.666 | 51.614 | n/a | n/a |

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
| _(floor: empty program)_ | _5.816_ | _41.659_ | _**47.475**_ | _29.400_ | _39.720_ | _57.652_ |
| `lcg` | 5.947 | 41.666 | **47.613** | 27.458 | 46.412 | 61.128 |
| `packet_classifier` | 6.107 | 41.830 | **47.937** | 27.512 | 47.452 | 61.023 |
| `ring_write` | 9.648 | 44.896 | **54.544** | 31.845 | 48.802 | 63.070 |
| `histogram_bins` | 9.767 | 69.615 | **79.382** | 31.535 | 70.486 | 69.952 |
| `prefix_scan` | 9.786 | 47.721 | **57.507** | 31.412 | 51.298 | 66.406 |
| `binary_search` | 9.852 | 49.061 | **58.913** | 31.453 | 48.875 | 67.727 |
| `sort_window` | 10.140 | 52.354 | **62.494** | 31.756 | 55.774 | 73.511 |
| `bloom_filter` | 10.710 | 49.618 | **60.328** | 32.435 | 53.941 | 68.252 |
| `hash_join` | 13.740 | 91.067 | **104.807** | 35.250 | 115.742 | 113.914 |
| `sieve` | 9.918 | 49.086 | **59.004** | 32.370 | 56.757 | 74.253 |
| `fib` | 6.196 | 41.469 | **47.665** | 27.663 | 46.803 | 61.770 |
| `collatz` | 6.346 | 43.481 | **49.827** | 28.192 | 48.133 | 62.735 |
| `matmul` | 10.402 | 49.876 | **60.278** | 32.503 | 59.178 | 83.724 |
| `json_parse` | 65.904 | 287.803 | **353.707** | 88.033 | 90.001 | 160.908 |
| `nbody` | 11.527 | 72.876 | **84.403** | 33.556 | 71.643 | 97.645 |
| `safe_record_array` | 15.710 | 61.187 | **76.897** | 37.676 | 57.973 | 86.194 |
| `payload_state_machine` | 22.520 | 71.503 | **94.023** | 44.684 | 61.637 | 90.819 |
| `captured_closure_queue` | 19.522 | 85.134 | **104.656** | 42.031 | 70.597 | 116.400 |
| `dynamic_method_mix` | 18.401 | 79.470 | **97.871** | 40.910 | 67.332 | 109.177 |
| `csv_table_pipeline` | 66.868 | 258.170 | **325.038** | 89.782 | 181.747 | 256.038 |
| `chacha20` | 49.288 | 271.934 | **321.222** | 71.769 | 80.051 | 109.824 |
| `poly1305` | 35.306 | 183.458 | **218.764** | 58.475 | 84.168 | 125.656 |
| `blake2b` | 36.126 | 310.662 | **346.788** | 58.837 | 80.559 | 120.559 |
| `sha512` | 43.424 | 174.867 | **218.291** | 66.470 | 82.667 | 111.306 |
| `x25519` | 42.070 | 588.057 | **630.127** | 64.327 | 946.019 | 497.444 |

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

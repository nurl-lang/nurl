# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-21T08:57:41Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `4a2798776e8757386cd624492652d470a394a410` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50763693957 |
| NURL | `v0.104.0-37-g4a2798776` |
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
| _(floor: empty program)_ | _2.936_ | _2.904_ | _3.107_ | _21.932_ | _12.270_ |
| `lcg` | 35.986 | **35.967** | 36.097 | 1461.666 | 4112.265 |
| `packet_classifier` | 51.479 | **51.171** | 51.286 | 127.403 | 3367.398 |
| `ring_write` | 38.824 | **38.682** | 38.907 | 60.870 | 5245.144 |
| `histogram_bins` | 36.411 | **36.368** | 36.507 | 62.575 | 4336.220 |
| `prefix_scan` | **20.649** | 20.710 | 20.844 | 57.336 | 3326.236 |
| `binary_search` | 33.916 | 33.870 | **30.332** | 90.758 | 5107.160 |
| `sort_window` | 25.139 | **25.093** | 25.235 | 127.982 | 8725.610 |
| `bloom_filter` | **15.376** | 16.329 | 17.861 | 2149.081 | 5752.068 |
| `hash_join` | 22.801 | **22.580** | 25.287 | 2611.696 | 5576.174 |
| `sieve` | **20.668** | 23.729 | 20.832 | 63.289 | 2595.532 |
| `fib` | 24.557 | 27.726 | **23.707** | 120.072 | 891.877 |
| `collatz` | 12.447 | **12.383** | 12.539 | 45.797 | 546.164 |
| `matmul` | **37.700** | 38.554 | 37.853 | 63.795 | 2371.355 |
| `json_parse` | **6.643** | 11.060 | 15.416 | 35.466 | 29.994 |
| `nbody` | **22.447** | 41.410 | 23.067 | 81.771 | 2470.938 |
| `safe_record_array` | 50.888 | **48.889** | 56.846 | n/a | n/a |
| `payload_state_machine` | 66.995 | 64.817 | **64.651** | n/a | n/a |
| `captured_closure_queue` | 78.380 | **75.530** | 88.848 | n/a | n/a |
| `dynamic_method_mix` | **101.600** | 101.898 | 125.403 | n/a | n/a |
| `csv_table_pipeline` | **71.263** | 83.885 | 74.771 | n/a | n/a |
| `chacha20` | **6.565** | 34.677 | 29.948 | n/a | n/a |
| `poly1305` | **13.026** | 20.464 | 20.710 | n/a | n/a |
| `blake2b` | **38.975** | 57.297 | 62.781 | n/a | n/a |
| `sha512` | 41.069 | **40.840** | 44.699 | n/a | n/a |
| `x25519` | **30.182** | 44.662 | 45.660 | n/a | n/a |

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
| _(floor: empty program)_ | _4.921_ | _63.385_ | _**68.306**_ | _26.420_ | _35.096_ | _57.212_ |
| `lcg` | 4.907 | 68.317 | **73.224** | 26.339 | 41.002 | 62.354 |
| `packet_classifier` | 4.994 | 69.684 | **74.678** | 26.687 | 42.657 | 63.616 |
| `ring_write` | 9.287 | 71.619 | **80.906** | 31.095 | 48.809 | 64.550 |
| `histogram_bins` | 9.504 | 71.845 | **81.349** | 30.882 | 60.008 | 70.341 |
| `prefix_scan` | 9.503 | 71.514 | **81.017** | 31.622 | 45.856 | 68.126 |
| `binary_search` | 9.487 | 70.559 | **80.046** | 31.192 | 42.822 | 68.523 |
| `sort_window` | 9.590 | 71.743 | **81.333** | 31.512 | 48.860 | 73.476 |
| `bloom_filter` | 10.322 | 75.148 | **85.470** | 33.005 | 47.881 | 70.996 |
| `hash_join` | 12.757 | 122.191 | **134.948** | 34.583 | 97.053 | 106.283 |
| `sieve` | 9.636 | 72.582 | **82.218** | 31.702 | 50.488 | 75.466 |
| `fib` | 5.154 | 70.639 | **75.793** | 27.426 | 42.963 | 64.546 |
| `collatz` | 5.189 | 72.114 | **77.303** | 27.351 | 43.465 | 65.695 |
| `matmul` | 10.363 | 75.997 | **86.360** | 32.750 | 52.214 | 84.990 |
| `json_parse` | 35.749 | 221.652 | **257.401** | 59.171 | 78.709 | 150.701 |
| `nbody` | 11.197 | 78.759 | **89.956** | 34.035 | 64.323 | 97.438 |
| `safe_record_array` | 12.942 | 189.694 | **202.636** | 36.480 | 53.190 | 89.501 |
| `payload_state_machine` | 17.880 | 162.400 | **180.280** | 41.097 | 56.370 | 92.025 |
| `captured_closure_queue` | 16.308 | 203.612 | **219.920** | 39.428 | 62.976 | 113.347 |
| `dynamic_method_mix` | 15.110 | 201.372 | **216.482** | 38.454 | 60.054 | 106.667 |
| `csv_table_pipeline` | 61.812 | 396.786 | **458.598** | 85.153 | 152.300 | 232.875 |
| `chacha20` | 49.014 | 350.597 | **399.611** | 72.077 | 70.466 | 108.116 |
| `poly1305` | 41.195 | 212.748 | **253.943** | 64.337 | 73.281 | 119.286 |
| `blake2b` | 24.536 | 204.441 | **228.977** | 47.655 | 69.785 | 114.992 |
| `sha512` | 23.860 | 241.331 | **265.191** | 46.520 | 70.048 | 103.801 |
| `x25519` | 35.891 | 922.199 | **958.090** | 59.603 | 751.928 | 416.447 |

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

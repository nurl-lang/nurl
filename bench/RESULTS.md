# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-11T00:58:29Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | INTEL(R) XEON(R) PLATINUM 8573C (4 logical cores) |
| Memory | 16365616 KiB |
| Commit | `4dc5f9b68e2f79eb00da9f17ad59df36978e3160` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48685076595 |
| NURL | `v0.101.0` |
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
| _(floor: empty program)_ | _2.881_ | _2.861_ | _3.064_ | _28.004_ | _14.311_ |
| `lcg` | **42.713** | 42.745 | 42.906 | 1426.147 | 4125.251 |
| `packet_classifier` | 72.145 | 72.284 | **71.807** | 175.487 | 3427.239 |
| `ring_write` | 46.726 | **46.548** | 47.097 | 71.619 | 5030.071 |
| `histogram_bins` | **43.764** | 43.784 | 43.790 | 73.998 | 4687.411 |
| `prefix_scan` | 25.022 | **24.798** | 25.006 | 70.220 | 3287.330 |
| `binary_search` | 36.339 | 41.633 | **34.400** | 118.916 | 5177.759 |
| `sort_window` | **41.903** | 42.120 | 43.184 | 187.064 | 9348.775 |
| `bloom_filter` | **16.355** | **16.355** | 16.589 | 2436.316 | 6541.234 |
| `hash_join` | 25.756 | **25.588** | 28.121 | 3073.074 | 6642.014 |
| `sieve` | 42.340 | 44.891 | **42.306** | 91.417 | 2696.079 |
| `fib` | 31.919 | 31.796 | **31.174** | 120.246 | 851.704 |
| `collatz` | 18.308 | **18.105** | 18.234 | 66.064 | 566.042 |
| `matmul` | 22.859 | **22.760** | 22.811 | 73.738 | 2469.891 |
| `json_parse` | **7.220** | 11.082 | 14.748 | 39.332 | 33.571 |
| `nbody` | 25.123 | 36.897 | **25.047** | 84.930 | 2236.661 |
| `safe_record_array` | 68.105 | **63.449** | 67.166 | n/a | n/a |
| `payload_state_machine` | 88.944 | **84.946** | 86.810 | n/a | n/a |
| `captured_closure_queue` | 97.905 | **93.142** | 113.354 | n/a | n/a |
| `dynamic_method_mix` | 122.453 | 122.485 | **121.083** | n/a | n/a |
| `csv_table_pipeline` | **87.642** | 103.830 | 97.230 | n/a | n/a |
| `chacha20` | **6.615** | 36.310 | 34.365 | n/a | n/a |
| `poly1305` | **12.343** | 25.204 | 25.365 | n/a | n/a |
| `blake2b` | **43.746** | 49.877 | 55.922 | n/a | n/a |
| `sha512` | 44.776 | **43.345** | 47.833 | n/a | n/a |
| `x25519` | **30.827** | 44.627 | 44.450 | n/a | n/a |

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
| _(floor: empty program)_ | _5.020_ | _69.856_ | _**74.876**_ | _26.050_ | _35.785_ | _58.673_ |
| `lcg` | 5.035 | 76.028 | **81.063** | 27.011 | 41.650 | 66.625 |
| `packet_classifier` | 5.629 | 77.176 | **82.805** | 27.987 | 43.634 | 68.480 |
| `ring_write` | 12.016 | 78.140 | **90.156** | 33.662 | 43.775 | 68.268 |
| `histogram_bins` | 12.463 | 82.499 | **94.962** | 34.924 | 63.741 | 72.957 |
| `prefix_scan` | 12.347 | 79.574 | **91.921** | 34.457 | 47.667 | 72.094 |
| `binary_search` | 12.249 | 78.738 | **90.987** | 34.001 | 44.755 | 75.188 |
| `sort_window` | 12.127 | 79.388 | **91.515** | 34.141 | 51.368 | 81.090 |
| `bloom_filter` | 13.511 | 82.885 | **96.396** | 36.378 | 51.376 | 77.935 |
| `hash_join` | 16.386 | 142.467 | **158.853** | 38.902 | 109.778 | 124.907 |
| `sieve` | 12.344 | 79.926 | **92.270** | 34.861 | 52.297 | 83.602 |
| `fib` | 5.677 | 78.627 | **84.304** | 28.474 | 47.270 | 76.207 |
| `collatz` | 5.624 | 78.543 | **84.167** | 28.108 | 44.398 | 70.023 |
| `matmul` | 12.857 | 79.853 | **92.710** | 35.128 | 54.806 | 90.767 |
| `json_parse` | 43.049 | 266.624 | **309.673** | 65.482 | 88.074 | 178.067 |
| `nbody` | 13.958 | 83.943 | **97.901** | 36.513 | 67.812 | 106.230 |
| `safe_record_array` | 15.494 | 223.674 | **239.168** | 38.565 | 54.478 | 96.444 |
| `payload_state_machine` | 24.633 | 196.198 | **220.831** | 47.351 | 58.035 | 102.358 |
| `captured_closure_queue` | 19.493 | 248.206 | **267.699** | 42.142 | 69.119 | 129.338 |
| `dynamic_method_mix` | 18.268 | 242.356 | **260.624** | 40.832 | 65.491 | 120.419 |
| `csv_table_pipeline` | 77.640 | 501.184 | **578.824** | 100.959 | 179.585 | 277.719 |
| `chacha20` | 58.239 | 423.490 | **481.729** | 80.900 | 75.719 | 119.106 |
| `poly1305` | 48.290 | 255.443 | **303.733** | 70.871 | 79.725 | 134.050 |
| `blake2b` | 32.383 | 248.227 | **280.610** | 54.869 | 76.534 | 130.132 |
| `sha512` | 31.238 | 291.289 | **322.527** | 54.047 | 76.850 | 117.769 |
| `x25519` | 43.726 | 1139.210 | **1182.936** | 66.497 | 905.508 | 512.160 |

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

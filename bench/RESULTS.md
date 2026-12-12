# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-12T15:47:25Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `e033f4df9cb15684481b262cf7b8b9640da67c3b` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48992781879 |
| NURL | `v0.102.0` |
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
| _(floor: empty program)_ | _3.043_ | _3.021_ | _3.210_ | _24.606_ | _12.322_ |
| `lcg` | **36.105** | 36.203 | 36.196 | 1476.695 | 4074.645 |
| `packet_classifier` | 51.362 | **51.171** | 51.498 | 128.632 | 3322.599 |
| `ring_write` | **38.864** | 39.007 | 39.000 | 61.954 | 5127.255 |
| `histogram_bins` | 36.500 | **36.488** | 36.622 | 62.559 | 4537.257 |
| `prefix_scan` | 20.873 | **20.869** | 21.135 | 58.971 | 3205.938 |
| `binary_search` | **29.577** | 34.066 | 30.459 | 92.806 | 4994.596 |
| `sort_window` | 25.207 | **25.110** | 25.351 | 127.750 | 8398.652 |
| `bloom_filter` | **15.479** | 16.433 | 18.222 | 2209.829 | 5908.795 |
| `hash_join` | 22.730 | **22.653** | 25.241 | 2679.138 | 5702.911 |
| `sieve` | 20.891 | 23.628 | **20.734** | 61.861 | 2486.731 |
| `fib` | 27.634 | 27.715 | **23.623** | 117.136 | 893.745 |
| `collatz` | 12.437 | **12.368** | 12.505 | 44.592 | 579.463 |
| `matmul` | 37.915 | 38.034 | **37.497** | 62.604 | 2367.545 |
| `json_parse` | **6.529** | 10.729 | 15.127 | 33.169 | 28.501 |
| `nbody` | **22.099** | 40.985 | 22.808 | 76.715 | 2475.659 |
| `safe_record_array` | 50.953 | **48.755** | 56.663 | n/a | n/a |
| `payload_state_machine` | 65.541 | 64.712 | **64.578** | n/a | n/a |
| `captured_closure_queue` | 77.545 | **75.174** | 88.577 | n/a | n/a |
| `dynamic_method_mix` | 101.795 | **101.660** | 125.291 | n/a | n/a |
| `csv_table_pipeline` | **69.575** | 81.387 | 73.469 | n/a | n/a |
| `chacha20` | **6.278** | 34.200 | 29.403 | n/a | n/a |
| `poly1305` | **12.463** | 20.058 | 20.248 | n/a | n/a |
| `blake2b` | **38.435** | 56.797 | 62.512 | n/a | n/a |
| `sha512` | **40.275** | 40.385 | 44.105 | n/a | n/a |
| `x25519` | **29.546** | 44.399 | 45.273 | n/a | n/a |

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
| _(floor: empty program)_ | _4.812_ | _63.443_ | _**68.255**_ | _27.215_ | _35.731_ | _57.770_ |
| `lcg` | 4.941 | 69.452 | **74.393** | 26.671 | 42.076 | 64.341 |
| `packet_classifier` | 5.136 | 67.651 | **72.787** | 26.597 | 41.849 | 63.715 |
| `ring_write` | 9.948 | 72.129 | **82.077** | 32.088 | 44.346 | 65.401 |
| `histogram_bins` | 10.014 | 73.261 | **83.275** | 32.052 | 61.775 | 72.764 |
| `prefix_scan` | 9.895 | 72.348 | **82.243** | 32.077 | 45.715 | 68.237 |
| `binary_search` | 10.041 | 71.315 | **81.356** | 31.792 | 44.196 | 69.919 |
| `sort_window` | 10.021 | 72.164 | **82.185** | 31.645 | 51.128 | 75.615 |
| `bloom_filter` | 10.494 | 72.152 | **82.646** | 32.091 | 47.235 | 70.085 |
| `hash_join` | 13.032 | 121.668 | **134.700** | 34.979 | 96.272 | 112.350 |
| `sieve` | 9.798 | 70.316 | **80.114** | 31.775 | 49.389 | 74.811 |
| `fib` | 5.193 | 69.309 | **74.502** | 26.926 | 42.343 | 64.705 |
| `collatz` | 5.137 | 68.920 | **74.057** | 26.762 | 42.341 | 64.551 |
| `matmul` | 10.385 | 71.206 | **81.591** | 32.091 | 52.127 | 82.573 |
| `json_parse` | 34.664 | 205.101 | **239.765** | 56.664 | 76.436 | 147.285 |
| `nbody` | 11.461 | 74.800 | **86.261** | 33.270 | 62.467 | 94.849 |
| `safe_record_array` | 13.019 | 177.887 | **190.906** | 35.276 | 51.844 | 86.298 |
| `payload_state_machine` | 18.543 | 153.116 | **171.659** | 40.519 | 54.111 | 90.617 |
| `captured_closure_queue` | 15.945 | 192.707 | **208.652** | 38.038 | 60.743 | 109.230 |
| `dynamic_method_mix` | 15.098 | 188.575 | **203.673** | 37.247 | 57.970 | 103.080 |
| `csv_table_pipeline` | 62.840 | 384.207 | **447.047** | 85.319 | 148.545 | 222.414 |
| `chacha20` | 49.312 | 339.116 | **388.428** | 71.096 | 68.055 | 104.867 |
| `poly1305` | 40.792 | 205.669 | **246.461** | 62.745 | 71.100 | 115.309 |
| `blake2b` | 25.467 | 195.901 | **221.368** | 47.939 | 68.619 | 112.381 |
| `sha512` | 24.168 | 235.353 | **259.521** | 46.143 | 68.976 | 102.719 |
| `x25519` | 36.486 | 900.791 | **937.277** | 58.601 | 733.316 | 409.068 |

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

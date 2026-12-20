# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-20T08:12:23Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1021-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077508 KiB |
| Commit | `3b98fa67542d56251a75ce63d90c4b22e811db15` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50599625216 |
| NURL | `v0.104.0-25-g3b98fa675` |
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
| _(floor: empty program)_ | _2.494_ | _2.398_ | _2.529_ | _20.819_ | _10.589_ |
| `lcg` | 33.753 | **33.682** | 33.874 | 1145.442 | 3268.983 |
| `packet_classifier` | 58.017 | **57.836** | 57.975 | 140.782 | 2653.568 |
| `ring_write` | 36.757 | 37.029 | **36.626** | 56.472 | 3939.501 |
| `histogram_bins` | 35.166 | **35.009** | 35.224 | 58.894 | 3654.750 |
| `prefix_scan` | 19.556 | **19.413** | 19.468 | 53.597 | 2624.888 |
| `binary_search` | 31.364 | 30.693 | **25.433** | 92.561 | 4230.227 |
| `sort_window` | 33.771 | **33.767** | 34.823 | 146.683 | 7755.121 |
| `bloom_filter` | 13.015 | **12.847** | 13.044 | 1998.559 | 4750.292 |
| `hash_join` | **20.011** | 20.296 | 22.232 | 2445.956 | 5343.475 |
| `sieve` | 38.945 | 38.925 | **38.228** | 78.219 | 2210.523 |
| `fib` | 21.833 | 23.540 | **20.198** | 95.966 | 666.521 |
| `collatz` | 14.786 | **14.532** | 14.547 | 52.275 | 447.721 |
| `matmul` | 17.409 | **17.404** | 17.637 | 58.141 | 1863.919 |
| `json_parse` | **5.791** | 8.498 | 11.231 | 28.205 | 24.857 |
| `nbody` | 19.783 | 28.838 | **19.441** | 67.531 | 1756.856 |
| `safe_record_array` | 51.341 | **49.509** | 52.407 | n/a | n/a |
| `payload_state_machine` | 70.367 | 67.532 | **65.005** | n/a | n/a |
| `captured_closure_queue` | 77.930 | **73.429** | 91.108 | n/a | n/a |
| `dynamic_method_mix` | 99.184 | 98.039 | **97.495** | n/a | n/a |
| `csv_table_pipeline` | **68.538** | 75.153 | 75.065 | n/a | n/a |
| `chacha20` | **5.162** | 28.774 | 27.442 | n/a | n/a |
| `poly1305` | **9.592** | 21.416 | 21.596 | n/a | n/a |
| `blake2b` | **34.941** | 40.348 | 44.405 | n/a | n/a |
| `sha512` | **35.379** | 36.388 | 42.148 | n/a | n/a |
| `x25519` | **24.860** | 35.215 | 35.005 | n/a | n/a |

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
| _(floor: empty program)_ | _3.485_ | _48.672_ | _**52.157**_ | _19.645_ | _23.563_ | _48.781_ |
| `lcg` | 3.838 | 56.930 | **60.768** | 19.760 | 29.561 | 53.792 |
| `packet_classifier` | 4.123 | 60.035 | **64.158** | 20.709 | 30.897 | 51.944 |
| `ring_write` | 7.744 | 59.007 | **66.751** | 23.413 | 29.697 | 53.547 |
| `histogram_bins` | 8.003 | 61.105 | **69.108** | 24.040 | 49.185 | 59.081 |
| `prefix_scan` | 8.176 | 62.826 | **71.002** | 25.751 | 36.224 | 56.413 |
| `binary_search` | 8.357 | 63.109 | **71.466** | 26.068 | 34.899 | 59.711 |
| `sort_window` | 8.473 | 64.986 | **73.459** | 26.533 | 38.243 | 64.436 |
| `bloom_filter` | 8.696 | 63.074 | **71.770** | 25.884 | 37.214 | 60.500 |
| `hash_join` | 10.992 | 111.217 | **122.209** | 29.704 | 84.424 | 97.694 |
| `sieve` | 8.341 | 63.420 | **71.761** | 25.949 | 38.185 | 66.285 |
| `fib` | 4.192 | 59.241 | **63.433** | 21.095 | 32.562 | 55.145 |
| `collatz` | 4.418 | 62.863 | **67.281** | 22.948 | 34.205 | 55.091 |
| `matmul` | 8.641 | 64.045 | **72.686** | 27.155 | 44.813 | 74.496 |
| `json_parse` | 31.337 | 213.423 | **244.760** | 50.639 | 69.745 | 143.950 |
| `nbody` | 9.425 | 66.458 | **75.883** | 27.484 | 53.224 | 87.598 |
| `safe_record_array` | 11.155 | 178.253 | **189.408** | 30.332 | 43.804 | 80.324 |
| `payload_state_machine` | 15.613 | 153.186 | **168.799** | 34.816 | 46.078 | 83.117 |
| `captured_closure_queue` | 14.219 | 195.519 | **209.738** | 34.027 | 53.503 | 106.185 |
| `dynamic_method_mix` | 13.079 | 189.147 | **202.226** | 31.992 | 49.590 | 98.078 |
| `csv_table_pipeline` | 54.713 | 386.918 | **441.631** | 73.951 | 142.875 | 217.260 |
| `chacha20` | 40.565 | 327.414 | **367.979** | 59.521 | 58.405 | 96.373 |
| `poly1305` | 34.380 | 201.795 | **236.175** | 53.328 | 62.839 | 106.988 |
| `blake2b` | 21.074 | 195.786 | **216.860** | 40.260 | 59.876 | 105.266 |
| `sha512` | 20.315 | 226.921 | **247.236** | 39.321 | 60.858 | 94.768 |
| `x25519` | 29.757 | 870.244 | **900.001** | 48.630 | 700.498 | 393.077 |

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

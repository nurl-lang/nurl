# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-11-30T11:38:00Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1018-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077528 KiB |
| Commit | `51b77a509c1486b0fc513085cb45bfe2ad884b43` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/46410098694 |
| NURL | `v0.95.0-81-g51b77a509` |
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
| _(floor: empty program)_ | _2.400_ | _2.379_ | _2.468_ | _20.867_ | _10.324_ |
| `lcg` | 34.255 | **34.082** | 34.118 | 1127.581 | 3339.727 |
| `packet_classifier` | 57.756 | **57.649** | 57.820 | 138.747 | 2622.527 |
| `ring_write` | 37.082 | 37.682 | **36.969** | 55.461 | 3980.943 |
| `histogram_bins` | 35.385 | **35.303** | 35.334 | 58.665 | 3715.935 |
| `prefix_scan` | 19.773 | **19.672** | 19.721 | 55.022 | 2762.864 |
| `binary_search` | 31.110 | 31.283 | **25.505** | 92.286 | 4122.720 |
| `sort_window` | **34.064** | 34.131 | 34.859 | 146.121 | 7394.753 |
| `bloom_filter` | 13.049 | **12.920** | 13.029 | 1976.948 | 4877.485 |
| `hash_join` | 20.910 | **20.182** | 22.257 | 2406.340 | 5395.591 |
| `sieve` | 38.503 | **37.260** | 37.451 | 74.436 | 2138.392 |
| `fib` | 23.812 | 23.864 | **20.408** | 95.959 | 668.258 |
| `collatz` | 14.757 | **14.603** | 14.639 | 52.089 | 447.026 |
| `matmul` | 17.272 | 17.356 | **17.161** | 57.366 | 1953.441 |
| `json_parse` | **5.601** | 8.339 | 11.017 | 29.049 | 24.673 |
| `nbody` | 19.524 | 28.723 | **19.240** | 67.862 | 1781.195 |
| `safe_record_array` | 60.592 | **49.071** | 52.052 | n/a | n/a |
| `payload_state_machine` | 66.029 | 67.474 | **64.718** | n/a | n/a |
| `captured_closure_queue` | 78.630 | **73.122** | 91.041 | n/a | n/a |
| `dynamic_method_mix` | 98.085 | 98.450 | **97.508** | n/a | n/a |
| `csv_table_pipeline` | **68.677** | 76.433 | 73.879 | n/a | n/a |
| `chacha20` | **5.120** | 28.693 | 27.390 | n/a | n/a |
| `poly1305` | **9.632** | 21.534 | 21.566 | n/a | n/a |
| `blake2b` | **35.432** | 40.981 | 44.460 | n/a | n/a |
| `sha512` | **35.417** | 36.852 | 42.556 | n/a | n/a |
| `x25519` | **24.443** | 35.268 | 34.661 | n/a | n/a |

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
| _(floor: empty program)_ | _4.328_ | _51.937_ | _**56.265**_ | _21.261_ | _25.972_ | _40.672_ |
| `lcg` | 4.355 | 56.230 | **60.585** | 20.168 | 29.092 | 45.463 |
| `packet_classifier` | 4.566 | 56.546 | **61.112** | 21.030 | 29.273 | 45.061 |
| `ring_write` | 9.547 | 57.423 | **66.970** | 25.461 | 31.482 | 46.536 |
| `histogram_bins` | 9.860 | 60.583 | **70.443** | 26.972 | 51.695 | 52.678 |
| `prefix_scan` | 9.918 | 61.140 | **71.058** | 27.820 | 37.346 | 51.680 |
| `binary_search` | 9.459 | 57.622 | **67.081** | 25.296 | 31.825 | 50.395 |
| `sort_window` | 10.166 | 60.323 | **70.489** | 26.626 | 39.946 | 57.614 |
| `bloom_filter` | 10.540 | 62.157 | **72.697** | 28.387 | 39.332 | 54.551 |
| `hash_join` | 12.767 | 105.826 | **118.593** | 30.782 | 83.668 | 88.583 |
| `sieve` | 10.047 | 61.408 | **71.455** | 28.523 | 39.907 | 58.125 |
| `fib` | 4.981 | 59.675 | **64.656** | 23.762 | 33.988 | 49.024 |
| `collatz` | 4.852 | 59.752 | **64.604** | 22.396 | 34.369 | 45.904 |
| `matmul` | 10.257 | 63.281 | **73.538** | 29.096 | 43.359 | 68.202 |
| `json_parse` | 34.019 | 178.586 | **212.605** | 52.799 | 67.498 | 132.150 |
| `nbody` | 11.025 | 64.787 | **75.812** | 28.728 | 53.763 | 76.977 |
| `safe_record_array` | 12.622 | 148.814 | **161.436** | 31.742 | 43.404 | 69.896 |
| `payload_state_machine` | 19.560 | 118.418 | **137.978** | 37.629 | 44.335 | 73.720 |
| `captured_closure_queue` | 15.895 | 175.377 | **191.272** | 34.544 | 51.780 | 93.650 |
| `dynamic_method_mix` | 15.156 | 171.472 | **186.628** | 33.950 | 47.554 | 86.718 |
| `csv_table_pipeline` | 62.147 | 391.077 | **453.224** | 81.010 | 141.609 | 206.430 |
| `chacha20` | 45.678 | 344.777 | **390.455** | 63.924 | 57.325 | 86.188 |
| `poly1305` | 37.770 | 193.415 | **231.185** | 56.779 | 63.586 | 97.442 |
| `blake2b` | 25.471 | 166.247 | **191.718** | 43.775 | 59.392 | 95.106 |
| `sha512` | 24.643 | 231.640 | **256.283** | 43.392 | 61.562 | 84.792 |
| `x25519` | 34.510 | 787.775 | **822.285** | 53.258 | 702.375 | 385.296 |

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

# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-30T21:34:10Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V45 96-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `bb2a1e85e89cca610bedd0876afab48070e9a5cc` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/52843507811 |
| NURL | `v0.108.0` |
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
| _(floor: empty program)_ | _2.976_ | _2.987_ | _3.224_ | _24.241_ | _11.885_ |
| `lcg` | **32.276** | 32.531 | 32.894 | 1166.502 | 2921.384 |
| `packet_classifier` | 45.309 | **44.844** | 45.337 | 140.578 | 2524.996 |
| `ring_write` | 31.939 | 31.575 | **31.471** | 54.384 | 3502.346 |
| `histogram_bins` | 31.743 | 31.390 | **31.016** | 58.119 | 3274.764 |
| `prefix_scan` | **18.208** | 18.422 | 18.654 | 52.465 | 2310.014 |
| `binary_search` | 17.476 | **16.893** | 18.045 | 75.351 | 3665.243 |
| `sort_window` | 22.261 | **22.010** | 22.129 | 136.747 | 6550.720 |
| `bloom_filter` | 10.639 | **10.482** | 10.648 | 1647.398 | 4095.708 |
| `hash_join` | 18.993 | **17.447** | 19.510 | 1973.924 | 4230.702 |
| `sieve` | **14.389** | 17.126 | 17.109 | 52.928 | 1681.343 |
| `fib` | 21.349 | **20.405** | 20.460 | 78.617 | 550.609 |
| `collatz` | 10.913 | 10.773 | **10.726** | 39.025 | 378.909 |
| `matmul` | **22.364** | 22.804 | 22.793 | 53.417 | 1590.578 |
| `json_parse` | **5.215** | 8.793 | 11.449 | 27.220 | 23.122 |
| `nbody` | **17.973** | 30.935 | 19.831 | 64.515 | 1349.268 |
| `safe_record_array` | 46.454 | **43.732** | 48.122 | n/a | n/a |
| `payload_state_machine` | 64.085 | 63.977 | **63.609** | n/a | n/a |
| `captured_closure_queue` | **75.420** | 79.056 | 83.420 | n/a | n/a |
| `dynamic_method_mix` | **72.838** | 95.847 | 96.501 | n/a | n/a |
| `csv_table_pipeline` | **48.364** | 71.923 | 62.878 | n/a | n/a |
| `chacha20` | **5.310** | 20.702 | 22.020 | n/a | n/a |
| `poly1305` | **8.544** | 17.853 | 17.738 | n/a | n/a |
| `blake2b` | **41.049** | 45.024 | 49.892 | n/a | n/a |
| `sha512` | **21.270** | 32.695 | 34.872 | n/a | n/a |
| `x25519` | **21.206** | 31.630 | 32.557 | n/a | n/a |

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
| _(floor: empty program)_ | _5.846_ | _37.464_ | _**43.310**_ | _26.665_ | _37.109_ | _50.276_ |
| `lcg` | 6.134 | 39.710 | **45.844** | 26.141 | 42.052 | 52.453 |
| `packet_classifier` | 6.082 | 39.821 | **45.903** | 25.900 | 43.734 | 54.903 |
| `ring_write` | 11.540 | 42.003 | **53.543** | 31.458 | 44.316 | 53.927 |
| `histogram_bins` | 11.139 | 55.591 | **66.730** | 28.998 | 55.091 | 59.050 |
| `prefix_scan` | 10.848 | 44.068 | **54.916** | 29.621 | 43.768 | 55.607 |
| `binary_search` | 11.612 | 48.348 | **59.960** | 31.613 | 43.196 | 56.041 |
| `sort_window` | 11.659 | 49.459 | **61.118** | 31.302 | 49.330 | 60.584 |
| `bloom_filter` | 11.323 | 42.253 | **53.576** | 28.943 | 45.232 | 57.227 |
| `hash_join` | 13.308 | 76.467 | **89.775** | 32.230 | 87.101 | 86.459 |
| `sieve` | 11.061 | 42.422 | **53.483** | 29.225 | 47.673 | 61.344 |
| `fib` | 5.614 | 35.590 | **41.204** | 22.894 | 39.882 | 51.505 |
| `collatz` | 5.658 | 36.971 | **42.629** | 24.955 | 41.941 | 50.016 |
| `matmul` | 11.496 | 43.544 | **55.040** | 29.396 | 49.265 | 66.940 |
| `json_parse` | 42.720 | 210.224 | **252.944** | 62.063 | 71.860 | 124.433 |
| `nbody` | 15.382 | 59.399 | **74.781** | 32.774 | 55.940 | 75.035 |
| `safe_record_array` | 12.433 | 51.326 | **63.759** | 31.012 | 52.993 | 74.059 |
| `payload_state_machine` | 16.953 | 59.732 | **76.685** | 37.959 | 52.663 | 73.410 |
| `captured_closure_queue` | 15.236 | 69.237 | **84.473** | 34.855 | 57.813 | 89.362 |
| `dynamic_method_mix` | 13.476 | 68.169 | **81.645** | 31.412 | 53.215 | 83.006 |
| `csv_table_pipeline` | 57.576 | 267.321 | **324.897** | 75.401 | 132.552 | 190.087 |
| `chacha20` | 30.309 | 193.996 | **224.305** | 48.785 | 65.699 | 88.231 |
| `poly1305` | 22.434 | 129.553 | **151.987** | 40.709 | 66.797 | 95.553 |
| `blake2b` | 22.922 | 210.395 | **233.317** | 41.451 | 64.460 | 90.992 |
| `sha512` | 27.512 | 127.729 | **155.241** | 46.245 | 65.265 | 82.986 |
| `x25519` | 27.408 | 379.896 | **407.304** | 45.491 | 567.449 | 322.789 |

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

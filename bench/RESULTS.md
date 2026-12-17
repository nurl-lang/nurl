# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-17T08:32:16Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1018-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077520 KiB |
| Commit | `5c251d0ca5ee28ca443d7ff3fa04663699ec58e3` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50009575850 |
| NURL | `v0.103.0-58-g5c251d0ca` |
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
| _(floor: empty program)_ | _2.393_ | _2.371_ | _2.436_ | _19.408_ | _10.630_ |
| `lcg` | **33.826** | 33.902 | 34.097 | 1123.831 | 3294.059 |
| `packet_classifier` | 58.092 | **57.971** | 58.063 | 139.532 | 2676.964 |
| `ring_write` | **37.102** | 37.635 | 37.106 | 57.382 | 3944.427 |
| `histogram_bins` | **35.610** | 35.710 | 35.772 | 59.193 | 3661.096 |
| `prefix_scan` | 19.835 | **19.658** | 19.781 | 55.272 | 2711.641 |
| `binary_search` | 31.488 | 30.977 | **25.374** | 92.649 | 4262.199 |
| `sort_window` | 33.996 | **33.881** | 34.636 | 144.164 | 7612.657 |
| `bloom_filter` | 13.146 | **12.980** | 13.053 | 1967.476 | 4768.829 |
| `hash_join` | **20.266** | 20.450 | 22.413 | 2406.905 | 5319.253 |
| `sieve` | **38.644** | 38.974 | 38.753 | 78.214 | 2152.669 |
| `fib` | 22.121 | 23.935 | **20.667** | 95.125 | 667.104 |
| `collatz` | 15.043 | 14.862 | **14.744** | 53.551 | 446.624 |
| `matmul` | **16.822** | 17.151 | 17.225 | 56.981 | 2036.666 |
| `json_parse` | **5.851** | 8.624 | 11.285 | 29.426 | 25.707 |
| `nbody` | 19.571 | 28.605 | **19.193** | 65.346 | 1758.713 |
| `safe_record_array` | 50.732 | **49.036** | 51.949 | n/a | n/a |
| `payload_state_machine` | 69.890 | 66.687 | **64.251** | n/a | n/a |
| `captured_closure_queue` | 77.276 | **72.764** | 90.627 | n/a | n/a |
| `dynamic_method_mix` | 98.664 | 98.055 | **97.041** | n/a | n/a |
| `csv_table_pipeline` | **67.908** | 78.089 | 75.440 | n/a | n/a |
| `chacha20` | **5.171** | 29.052 | 27.905 | n/a | n/a |
| `poly1305` | **9.683** | 21.550 | 21.782 | n/a | n/a |
| `blake2b` | **35.135** | 40.471 | 44.326 | n/a | n/a |
| `sha512` | **35.675** | 36.521 | 43.542 | n/a | n/a |
| `x25519` | **24.655** | 35.114 | 34.842 | n/a | n/a |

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
| _(floor: empty program)_ | _3.824_ | _54.547_ | _**58.371**_ | _21.056_ | _27.527_ | _47.834_ |
| `lcg` | 4.048 | 59.207 | **63.255** | 21.244 | 32.652 | 54.201 |
| `packet_classifier` | 4.124 | 59.818 | **63.942** | 21.439 | 32.868 | 53.452 |
| `ring_write` | 8.018 | 62.151 | **70.169** | 25.971 | 35.879 | 58.005 |
| `histogram_bins` | 8.249 | 63.569 | **71.818** | 26.476 | 53.262 | 62.090 |
| `prefix_scan` | 8.166 | 63.988 | **72.154** | 26.222 | 37.623 | 58.674 |
| `binary_search` | 8.210 | 61.522 | **69.732** | 25.822 | 36.244 | 58.978 |
| `sort_window` | 8.320 | 64.260 | **72.580** | 26.247 | 41.202 | 64.050 |
| `bloom_filter` | 8.741 | 64.860 | **73.601** | 27.010 | 39.379 | 60.502 |
| `hash_join` | 11.166 | 112.892 | **124.058** | 30.079 | 87.500 | 99.348 |
| `sieve` | 8.348 | 64.441 | **72.789** | 27.266 | 43.104 | 68.750 |
| `fib` | 4.298 | 61.761 | **66.059** | 22.300 | 34.591 | 56.481 |
| `collatz` | 4.585 | 64.544 | **69.129** | 23.632 | 36.799 | 57.668 |
| `matmul` | 8.604 | 64.313 | **72.917** | 27.340 | 43.762 | 73.664 |
| `json_parse` | 29.505 | 210.505 | **240.010** | 48.717 | 71.201 | 142.793 |
| `nbody` | 9.448 | 68.689 | **78.137** | 28.551 | 55.279 | 86.262 |
| `safe_record_array` | 11.008 | 175.072 | **186.080** | 29.757 | 42.260 | 77.038 |
| `payload_state_machine` | 15.385 | 150.914 | **166.299** | 34.156 | 44.644 | 80.847 |
| `captured_closure_queue` | 13.889 | 193.067 | **206.956** | 32.707 | 51.664 | 103.284 |
| `dynamic_method_mix` | 13.021 | 191.177 | **204.198** | 31.842 | 50.244 | 95.855 |
| `csv_table_pipeline` | 54.076 | 386.032 | **440.108** | 73.254 | 142.298 | 217.223 |
| `chacha20` | 40.738 | 331.163 | **371.901** | 60.035 | 61.300 | 96.246 |
| `poly1305` | 34.676 | 203.673 | **238.349** | 53.990 | 64.064 | 106.218 |
| `blake2b` | 21.169 | 196.692 | **217.861** | 40.197 | 60.902 | 104.569 |
| `sha512` | 20.345 | 227.102 | **247.447** | 39.215 | 60.098 | 94.171 |
| `x25519` | 29.972 | 868.817 | **898.789** | 49.173 | 698.895 | 392.572 |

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

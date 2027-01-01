# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2027-01-01T17:31:11Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `643e1ab110314d116d236be78b2fb91d51019913` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/53172588854 |
| NURL | `v0.109.2` |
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
| _(floor: empty program)_ | _3.528_ | _3.369_ | _3.542_ | _29.374_ | _15.569_ |
| `lcg` | 41.105 | **40.927** | 41.180 | 1792.917 | 4889.766 |
| `packet_classifier` | **50.566** | 58.150 | 58.447 | 168.109 | 4148.814 |
| `ring_write` | 44.220 | **44.078** | 44.360 | 71.149 | 5985.034 |
| `histogram_bins` | **41.487** | 42.747 | 43.038 | 70.884 | 5591.683 |
| `prefix_scan` | **11.689** | 23.367 | 23.813 | 68.338 | 4280.307 |
| `binary_search` | **35.777** | 41.379 | 42.954 | 111.212 | 6017.210 |
| `sort_window` | 28.681 | **28.527** | 28.731 | 198.350 | 11855.061 |
| `bloom_filter` | **18.574** | 19.324 | 20.208 | 2912.466 | 7178.351 |
| `hash_join` | 29.491 | **28.471** | 31.019 | 3428.836 | 7644.213 |
| `sieve` | **24.333** | 30.672 | 27.118 | 79.902 | 3090.325 |
| `fib` | **27.095** | 31.617 | 31.931 | 134.895 | 1121.086 |
| `collatz` | 14.223 | **14.055** | 14.196 | 53.624 | 691.300 |
| `matmul` | **35.279** | 35.421 | 35.629 | 74.570 | 2910.357 |
| `json_parse` | **7.333** | 13.184 | 18.351 | 39.635 | 36.497 |
| `nbody` | **24.862** | 48.482 | 27.080 | 104.789 | 2991.398 |
| `safe_record_array` | 57.095 | **56.976** | 65.674 | n/a | n/a |
| `payload_state_machine` | 73.048 | **72.783** | 75.853 | n/a | n/a |
| `captured_closure_queue` | 88.300 | **87.091** | 98.015 | n/a | n/a |
| `dynamic_method_mix` | **87.195** | 116.832 | 117.978 | n/a | n/a |
| `csv_table_pipeline` | **66.458** | 94.729 | 85.019 | n/a | n/a |
| `chacha20` | **9.443** | 40.621 | 33.157 | n/a | n/a |
| `poly1305` | **12.898** | 22.815 | 23.046 | n/a | n/a |
| `blake2b` | **39.536** | 66.963 | 71.037 | n/a | n/a |
| `sha512` | **35.379** | 49.145 | 54.591 | n/a | n/a |
| `x25519` | **35.760** | 50.724 | 50.996 | n/a | n/a |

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
| _(floor: empty program)_ | _6.109_ | _41.564_ | _**47.673**_ | _27.703_ | _40.981_ | _58.781_ |
| `lcg` | 6.926 | 44.726 | **51.652** | 31.388 | 47.487 | 62.056 |
| `packet_classifier` | 6.633 | 43.162 | **49.795** | 28.679 | 48.513 | 62.104 |
| `ring_write` | 14.795 | 46.849 | **61.644** | 36.451 | 48.727 | 63.788 |
| `histogram_bins` | 14.934 | 73.006 | **87.940** | 36.483 | 71.047 | 71.148 |
| `prefix_scan` | 15.086 | 51.809 | **66.895** | 37.039 | 52.148 | 67.903 |
| `binary_search` | 15.156 | 55.226 | **70.382** | 37.012 | 50.147 | 68.900 |
| `sort_window` | 15.941 | 58.608 | **74.549** | 38.026 | 56.646 | 73.512 |
| `bloom_filter` | 15.848 | 51.571 | **67.419** | 37.696 | 54.793 | 69.496 |
| `hash_join` | 20.045 | 99.656 | **119.701** | 41.864 | 116.912 | 115.013 |
| `sieve` | 15.340 | 51.076 | **66.416** | 36.989 | 57.220 | 74.128 |
| `fib` | 6.845 | 41.822 | **48.667** | 28.260 | 47.759 | 63.376 |
| `collatz` | 6.867 | 43.806 | **50.673** | 28.466 | 48.745 | 63.045 |
| `matmul` | 15.624 | 54.443 | **70.067** | 38.025 | 58.603 | 82.280 |
| `json_parse` | 67.516 | 286.649 | **354.165** | 89.592 | 90.124 | 160.896 |
| `nbody` | 23.824 | 80.955 | **104.779** | 46.320 | 73.333 | 97.661 |
| `safe_record_array` | 16.314 | 61.747 | **78.061** | 38.735 | 59.043 | 86.943 |
| `payload_state_machine` | 23.670 | 71.082 | **94.752** | 45.254 | 62.809 | 91.158 |
| `captured_closure_queue` | 20.441 | 85.426 | **105.867** | 42.861 | 70.339 | 117.406 |
| `dynamic_method_mix` | 19.187 | 89.607 | **108.794** | 41.104 | 67.045 | 108.535 |
| `csv_table_pipeline` | 94.610 | 385.569 | **480.179** | 116.806 | 182.028 | 255.002 |
| `chacha20` | 50.920 | 273.945 | **324.865** | 72.828 | 78.861 | 110.050 |
| `poly1305` | 36.287 | 181.362 | **217.649** | 58.947 | 84.601 | 124.731 |
| `blake2b` | 36.881 | 311.639 | **348.520** | 59.083 | 78.902 | 119.062 |
| `sha512` | 44.462 | 176.558 | **221.020** | 67.188 | 79.307 | 104.910 |
| `x25519` | 45.943 | 636.943 | **682.886** | 67.782 | 953.504 | 497.694 |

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

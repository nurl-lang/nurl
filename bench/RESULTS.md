# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-26T00:15:14Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1021-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077504 KiB |
| Commit | `c0efa6839e505ec6d3605fe5eb02cead4b9cff48` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/51868533148 |
| NURL | `v0.106.0` |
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
| _(floor: empty program)_ | _2.381_ | _2.319_ | _2.467_ | _19.865_ | _10.584_ |
| `lcg` | 34.082 | **33.919** | 33.994 | 1137.428 | 3286.693 |
| `packet_classifier` | 57.950 | **57.722** | 57.813 | 138.806 | 2597.398 |
| `ring_write` | 36.727 | 37.109 | **36.676** | 56.979 | 3907.686 |
| `histogram_bins` | 34.992 | **34.952** | 35.123 | 57.831 | 3651.646 |
| `prefix_scan` | 19.577 | **19.367** | 19.544 | 54.419 | 2650.836 |
| `binary_search` | **22.867** | 31.236 | 32.695 | 93.734 | 4333.673 |
| `sort_window` | 33.952 | **33.882** | 34.675 | 144.734 | 7371.775 |
| `bloom_filter` | 12.924 | **12.764** | 12.847 | 1994.598 | 4912.661 |
| `hash_join` | 20.099 | **20.001** | 22.154 | 2449.166 | 5266.003 |
| `sieve` | 37.869 | 38.139 | **37.790** | 75.229 | 2136.967 |
| `fib` | **22.251** | 23.296 | 23.461 | 95.243 | 664.827 |
| `collatz` | 14.522 | **14.267** | 14.500 | 51.625 | 444.714 |
| `matmul` | 17.165 | **16.899** | 17.117 | 57.341 | 1962.901 |
| `json_parse` | **5.372** | 8.276 | 10.980 | 26.089 | 24.193 |
| `nbody` | 19.274 | 28.300 | **18.971** | 63.490 | 1745.118 |
| `safe_record_array` | 60.358 | **48.430** | 51.033 | n/a | n/a |
| `payload_state_machine` | 69.008 | 66.572 | **66.473** | n/a | n/a |
| `captured_closure_queue` | 78.090 | **72.548** | 84.139 | n/a | n/a |
| `dynamic_method_mix` | 95.517 | 96.696 | **94.806** | n/a | n/a |
| `csv_table_pipeline` | **66.475** | 73.604 | 71.070 | n/a | n/a |
| `chacha20` | **5.098** | 28.669 | 27.379 | n/a | n/a |
| `poly1305` | **9.427** | 21.244 | 21.390 | n/a | n/a |
| `blake2b` | **34.503** | 39.978 | 43.844 | n/a | n/a |
| `sha512` | **34.993** | 36.036 | 39.544 | n/a | n/a |
| `x25519` | **24.512** | 35.066 | 34.696 | n/a | n/a |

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
| _(floor: empty program)_ | _3.790_ | _64.276_ | _**68.066**_ | _20.938_ | _25.205_ | _41.004_ |
| `lcg` | 4.076 | 69.836 | **73.912** | 20.892 | 30.600 | 45.536 |
| `packet_classifier` | 4.336 | 71.855 | **76.191** | 21.466 | 31.916 | 46.469 |
| `ring_write` | 6.834 | 79.747 | **86.581** | 24.079 | 31.796 | 48.270 |
| `histogram_bins` | 6.839 | 80.017 | **86.856** | 24.839 | 50.575 | 53.119 |
| `prefix_scan` | 6.935 | 72.634 | **79.569** | 24.516 | 35.179 | 50.484 |
| `binary_search` | 7.248 | 86.578 | **93.826** | 26.247 | 34.194 | 52.622 |
| `sort_window` | 7.280 | 86.332 | **93.612** | 25.412 | 38.937 | 55.907 |
| `bloom_filter` | 7.256 | 78.724 | **85.980** | 23.463 | 35.699 | 49.988 |
| `hash_join` | 9.496 | 99.138 | **108.634** | 24.380 | 76.570 | 82.898 |
| `sieve` | 6.665 | 81.007 | **87.672** | 21.719 | 33.791 | 55.077 |
| `fib` | 4.304 | 69.486 | **73.790** | 20.815 | 29.333 | 45.303 |
| `collatz` | 4.350 | 71.263 | **75.613** | 21.743 | 31.159 | 45.937 |
| `matmul` | 7.078 | 80.264 | **87.342** | 22.725 | 36.589 | 60.511 |
| `json_parse` | 40.446 | 259.461 | **299.907** | 56.360 | 60.456 | 124.020 |
| `nbody` | 7.909 | 82.879 | **90.788** | 24.114 | 46.294 | 70.486 |
| `safe_record_array` | 11.281 | 177.615 | **188.896** | 29.342 | 38.634 | 66.076 |
| `payload_state_machine` | 15.790 | 157.145 | **172.935** | 34.298 | 41.178 | 70.002 |
| `captured_closure_queue` | 14.499 | 192.712 | **207.211** | 33.015 | 47.580 | 91.616 |
| `dynamic_method_mix` | 13.427 | 190.067 | **203.494** | 31.422 | 45.049 | 82.454 |
| `csv_table_pipeline` | 47.088 | 380.359 | **427.447** | 65.332 | 135.489 | 205.694 |
| `chacha20` | 42.172 | 323.661 | **365.833** | 61.161 | 59.163 | 86.769 |
| `poly1305` | 35.315 | 207.360 | **242.675** | 53.980 | 61.721 | 97.454 |
| `blake2b` | 20.279 | 200.134 | **220.413** | 39.112 | 56.550 | 92.759 |
| `sha512` | 20.118 | 213.554 | **233.672** | 38.238 | 56.243 | 80.587 |
| `x25519` | 30.314 | 858.801 | **889.115** | 49.470 | 696.503 | 382.555 |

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

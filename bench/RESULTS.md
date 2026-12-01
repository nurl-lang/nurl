# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-01T16:13:32Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 7763 64-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `8e496ada888a65cd4b2fb5cf7106f4358649a112` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/46687041260 |
| NURL | `v0.96.0` |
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
| _(floor: empty program)_ | _3.640_ | _3.382_ | _3.654_ | _29.042_ | _15.755_ |
| `lcg` | **41.621** | 41.746 | 41.778 | 1788.484 | 4910.620 |
| `packet_classifier` | 58.734 | **58.626** | 58.963 | 171.506 | 4058.014 |
| `ring_write` | **44.600** | 44.631 | 44.874 | 72.751 | 6416.641 |
| `histogram_bins` | 42.110 | 43.099 | **41.826** | 72.837 | 6231.010 |
| `prefix_scan` | 24.113 | **24.007** | 24.354 | 70.017 | 4481.859 |
| `binary_search` | 41.973 | 41.989 | **38.008** | 110.670 | 5974.715 |
| `sort_window` | **29.135** | 29.417 | 29.223 | 201.770 | 11883.001 |
| `bloom_filter` | **17.859** | 19.871 | 20.742 | 2746.085 | 7427.613 |
| `hash_join` | **28.934** | 29.055 | 32.083 | 3366.485 | 7671.882 |
| `sieve` | 25.433 | 29.329 | **25.407** | 77.111 | 3292.554 |
| `fib` | 32.458 | 32.422 | **27.941** | 135.265 | 1115.232 |
| `collatz` | 14.542 | **14.434** | 14.637 | 55.591 | 689.151 |
| `matmul` | 36.125 | **35.961** | 36.295 | 76.901 | 2850.744 |
| `json_parse` | **8.403** | 13.655 | 18.743 | 41.683 | 38.811 |
| `nbody` | **26.664** | 49.194 | 27.870 | 105.904 | 2976.392 |
| `safe_record_array` | 58.926 | **57.583** | 68.538 | n/a | n/a |
| `payload_state_machine` | 77.128 | **73.106** | 75.430 | n/a | n/a |
| `captured_closure_queue` | 88.754 | **87.482** | 104.180 | n/a | n/a |
| `dynamic_method_mix` | 121.444 | **119.153** | 149.273 | n/a | n/a |
| `csv_table_pipeline` | **84.832** | 99.186 | 88.521 | n/a | n/a |
| `chacha20` | **10.108** | 41.441 | 33.867 | n/a | n/a |
| `poly1305` | **14.006** | 23.520 | 23.948 | n/a | n/a |
| `blake2b` | **44.756** | 67.163 | 71.895 | n/a | n/a |
| `sha512` | **48.664** | 49.236 | 51.876 | n/a | n/a |
| `x25519` | **35.887** | 51.260 | 52.397 | n/a | n/a |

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
| _(floor: empty program)_ | _6.618_ | _78.776_ | _**85.394**_ | _33.641_ | _43.081_ | _58.961_ |
| `lcg` | 6.580 | 83.829 | **90.409** | 32.110 | 49.062 | 64.442 |
| `packet_classifier` | 6.692 | 81.523 | **88.215** | 31.870 | 49.673 | 63.366 |
| `ring_write` | 14.012 | 84.904 | **98.916** | 39.342 | 50.574 | 65.552 |
| `histogram_bins` | 14.043 | 85.235 | **99.278** | 39.792 | 73.846 | 73.450 |
| `prefix_scan` | 14.308 | 88.487 | **102.795** | 40.106 | 55.367 | 70.383 |
| `binary_search` | 14.043 | 83.666 | **97.709** | 38.913 | 50.969 | 70.128 |
| `sort_window` | 14.195 | 85.538 | **99.733** | 39.734 | 58.014 | 75.984 |
| `bloom_filter` | 14.913 | 87.241 | **102.154** | 40.617 | 56.285 | 70.918 |
| `hash_join` | 18.595 | 150.010 | **168.605** | 44.030 | 118.734 | 115.425 |
| `sieve` | 14.534 | 86.344 | **100.878** | 40.192 | 59.869 | 77.957 |
| `fib` | 6.877 | 83.609 | **90.486** | 32.960 | 50.214 | 64.646 |
| `collatz` | 7.159 | 84.863 | **92.022** | 32.728 | 51.120 | 64.831 |
| `matmul` | 15.156 | 87.012 | **102.168** | 40.627 | 61.181 | 88.339 |
| `json_parse` | 49.384 | 262.813 | **312.197** | 75.626 | 91.643 | 169.894 |
| `nbody` | 16.478 | 91.771 | **108.249** | 42.279 | 74.887 | 103.610 |
| `safe_record_array` | 18.089 | 221.493 | **239.582** | 44.296 | 60.738 | 90.294 |
| `payload_state_machine` | 27.999 | 190.809 | **218.808** | 53.738 | 64.561 | 94.031 |
| `captured_closure_queue` | 22.159 | 240.872 | **263.031** | 48.176 | 72.753 | 121.751 |
| `dynamic_method_mix` | 21.265 | 239.398 | **260.663** | 47.276 | 69.480 | 111.890 |
| `csv_table_pipeline` | 89.178 | 509.267 | **598.445** | 115.446 | 186.871 | 267.026 |
| `chacha20` | 72.670 | 470.895 | **543.565** | 99.293 | 85.600 | 116.356 |
| `poly1305` | 60.946 | 261.614 | **322.560** | 87.253 | 87.456 | 130.063 |
| `blake2b` | 37.233 | 250.584 | **287.817** | 63.494 | 83.479 | 126.625 |
| `sha512` | 35.072 | 304.709 | **339.781** | 60.977 | 81.495 | 109.978 |
| `x25519` | 52.204 | 1081.773 | **1133.977** | 78.166 | 967.663 | 508.757 |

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

# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-06T10:26:33Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | INTEL(R) XEON(R) PLATINUM 8573C (4 logical cores) |
| Memory | 16365620 KiB |
| Commit | `33f4e2f51337fe5ef2a78dd98c7bea09121b5050` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/47637771832 |
| NURL | `v0.99.0-9-g33f4e2f51` |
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
| _(floor: empty program)_ | _2.755_ | _2.652_ | _2.796_ | _26.334_ | _13.776_ |
| `lcg` | 43.032 | **42.552** | 42.564 | 1439.451 | 4137.225 |
| `packet_classifier` | **71.162** | 71.260 | 72.598 | 177.110 | 3353.352 |
| `ring_write` | 46.852 | **46.834** | 47.360 | 72.676 | 5178.655 |
| `histogram_bins` | 44.384 | 44.017 | **43.910** | 75.933 | 4614.179 |
| `prefix_scan` | 24.678 | **24.547** | 25.100 | 70.540 | 3360.978 |
| `binary_search` | 42.681 | 42.028 | **34.990** | 118.490 | 5393.203 |
| `sort_window` | 42.562 | **42.336** | 43.657 | 188.346 | 9859.790 |
| `bloom_filter` | 16.114 | **15.982** | 15.983 | 2454.224 | 6275.901 |
| `hash_join` | 25.739 | **25.002** | 27.379 | 3066.847 | 6666.414 |
| `sieve` | 41.705 | 44.194 | **41.113** | 90.299 | 2548.936 |
| `fib` | 31.429 | 30.888 | **30.372** | 118.934 | 854.344 |
| `collatz` | 17.678 | 17.553 | **17.525** | 63.656 | 573.630 |
| `matmul` | **22.210** | 22.388 | 22.278 | 70.066 | 2514.735 |
| `json_parse` | **6.812** | 10.438 | 14.123 | 34.853 | 31.733 |
| `nbody` | 24.822 | 36.441 | **24.371** | 83.241 | 2266.281 |
| `safe_record_array` | 67.438 | **63.394** | 67.083 | n/a | n/a |
| `payload_state_machine` | 89.236 | **84.411** | 86.763 | n/a | n/a |
| `captured_closure_queue` | 98.249 | **92.967** | 113.482 | n/a | n/a |
| `dynamic_method_mix` | 130.059 | 122.831 | **121.176** | n/a | n/a |
| `csv_table_pipeline` | **83.026** | 94.936 | 91.712 | n/a | n/a |
| `chacha20` | **6.285** | 36.989 | 33.992 | n/a | n/a |
| `poly1305` | **11.821** | 24.732 | 24.789 | n/a | n/a |
| `blake2b` | **43.413** | 49.546 | 54.957 | n/a | n/a |
| `sha512` | 44.422 | **43.448** | 47.802 | n/a | n/a |
| `x25519` | **30.622** | 44.229 | 43.983 | n/a | n/a |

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
| _(floor: empty program)_ | _5.424_ | _64.352_ | _**69.776**_ | _25.962_ | _32.236_ | _57.320_ |
| `lcg` | 5.617 | 71.628 | **77.245** | 26.175 | 39.389 | 64.722 |
| `packet_classifier` | 6.040 | 74.764 | **80.804** | 27.634 | 39.545 | 66.730 |
| `ring_write` | 12.267 | 74.720 | **86.987** | 33.633 | 41.417 | 66.730 |
| `histogram_bins` | 12.604 | 75.217 | **87.821** | 33.412 | 64.496 | 73.062 |
| `prefix_scan` | 12.571 | 76.500 | **89.071** | 33.862 | 45.015 | 70.062 |
| `binary_search` | 12.688 | 75.712 | **88.400** | 33.662 | 41.942 | 70.668 |
| `sort_window` | 13.000 | 77.844 | **90.844** | 33.336 | 48.388 | 78.582 |
| `bloom_filter` | 13.607 | 79.929 | **93.536** | 35.682 | 45.613 | 71.554 |
| `hash_join` | 16.580 | 132.588 | **149.168** | 37.115 | 103.327 | 122.600 |
| `sieve` | 12.406 | 73.818 | **86.224** | 32.598 | 48.177 | 77.186 |
| `fib` | 5.875 | 72.351 | **78.226** | 26.084 | 39.183 | 64.961 |
| `collatz` | 5.949 | 73.302 | **79.251** | 26.708 | 39.619 | 63.043 |
| `matmul` | 12.823 | 74.348 | **87.171** | 33.133 | 48.170 | 86.075 |
| `json_parse` | 43.346 | 259.918 | **303.264** | 64.552 | 83.547 | 170.614 |
| `nbody` | 13.781 | 77.858 | **91.639** | 34.074 | 63.377 | 101.769 |
| `safe_record_array` | 15.856 | 219.640 | **235.496** | 37.635 | 49.202 | 92.793 |
| `payload_state_machine` | 25.054 | 185.630 | **210.684** | 46.385 | 53.404 | 93.846 |
| `captured_closure_queue` | 20.238 | 240.564 | **260.802** | 41.797 | 60.842 | 122.682 |
| `dynamic_method_mix` | 19.394 | 236.064 | **255.458** | 41.381 | 57.063 | 112.597 |
| `csv_table_pipeline` | 78.159 | 490.352 | **568.511** | 100.478 | 173.836 | 269.015 |
| `chacha20` | 58.563 | 433.523 | **492.086** | 80.237 | 71.346 | 113.576 |
| `poly1305` | 48.513 | 250.077 | **298.590** | 70.422 | 74.782 | 129.365 |
| `blake2b` | 32.097 | 241.711 | **273.808** | 53.582 | 71.507 | 124.584 |
| `sha512` | 31.445 | 291.649 | **323.094** | 52.908 | 71.883 | 112.303 |
| `x25519` | 44.750 | 1026.163 | **1070.913** | 66.329 | 905.989 | 505.956 |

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

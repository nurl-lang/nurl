# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-29T09:37:57Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `afe8ca26af638461853a22a974485d59952480d9` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/52491360805 |
| NURL | `v0.106.0-58-gafe8ca26a` |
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
| _(floor: empty program)_ | _3.117_ | _3.034_ | _3.148_ | _24.922_ | _13.283_ |
| `lcg` | **36.341** | 36.372 | 36.428 | 1466.541 | 4044.615 |
| `packet_classifier` | 51.438 | **51.382** | 51.525 | 127.591 | 3368.117 |
| `ring_write` | 39.059 | **38.995** | 39.361 | 64.272 | 4929.606 |
| `histogram_bins` | 36.885 | **36.777** | 36.923 | 65.102 | 4512.936 |
| `prefix_scan` | 21.048 | **20.983** | 21.198 | 60.316 | 3373.544 |
| `binary_search` | **29.409** | 34.382 | 35.905 | 93.779 | 4815.072 |
| `sort_window` | 25.345 | **25.066** | 25.456 | 130.381 | 8797.355 |
| `bloom_filter` | **15.579** | 16.534 | 18.047 | 2143.510 | 5443.587 |
| `hash_join` | 22.777 | **22.608** | 25.300 | 2639.242 | 5724.986 |
| `sieve` | **18.875** | 24.207 | 20.992 | 63.128 | 2520.982 |
| `fib` | **24.533** | 27.647 | 27.797 | 118.071 | 882.708 |
| `collatz` | 12.589 | **12.555** | 12.818 | 46.653 | 549.300 |
| `matmul` | **37.298** | 37.513 | 37.922 | 63.168 | 2403.807 |
| `json_parse` | **5.827** | 10.746 | 15.039 | 34.267 | 27.943 |
| `nbody` | **22.005** | 41.076 | 22.743 | 76.887 | 2342.139 |
| `safe_record_array` | 49.797 | **49.015** | 56.808 | n/a | n/a |
| `payload_state_machine` | 65.055 | **64.824** | 66.481 | n/a | n/a |
| `captured_closure_queue` | 79.616 | **75.450** | 87.094 | n/a | n/a |
| `dynamic_method_mix` | 106.381 | **102.087** | 104.018 | n/a | n/a |
| `csv_table_pipeline` | **58.602** | 82.996 | 70.825 | n/a | n/a |
| `chacha20` | **6.521** | 34.640 | 29.761 | n/a | n/a |
| `poly1305` | **12.844** | 20.186 | 20.389 | n/a | n/a |
| `blake2b` | **34.169** | 56.800 | 62.704 | n/a | n/a |
| `sha512` | **28.558** | 40.588 | 44.035 | n/a | n/a |
| `x25519` | **29.688** | 44.653 | 45.389 | n/a | n/a |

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
| _(floor: empty program)_ | _5.335_ | _104.005_ | _**109.340**_ | _29.088_ | _37.631_ | _50.685_ |
| `lcg` | 5.544 | 106.877 | **112.421** | 28.503 | 44.190 | 55.168 |
| `packet_classifier` | 5.683 | 108.677 | **114.360** | 29.169 | 44.503 | 56.158 |
| `ring_write` | 8.482 | 114.200 | **122.682** | 31.482 | 45.921 | 57.073 |
| `histogram_bins` | 8.884 | 114.033 | **122.917** | 32.217 | 62.451 | 62.001 |
| `prefix_scan` | 8.690 | 110.150 | **118.840** | 31.926 | 47.295 | 59.310 |
| `binary_search` | 8.888 | 115.180 | **124.068** | 32.024 | 45.385 | 60.521 |
| `sort_window` | 8.922 | 119.465 | **128.387** | 31.754 | 50.746 | 64.297 |
| `bloom_filter` | 9.035 | 114.084 | **123.119** | 31.394 | 48.723 | 60.910 |
| `hash_join` | 11.553 | 120.292 | **131.845** | 33.757 | 96.499 | 96.591 |
| `sieve` | 8.814 | 115.043 | **123.857** | 31.421 | 50.807 | 65.167 |
| `fib` | 5.697 | 105.251 | **110.948** | 27.904 | 42.942 | 55.575 |
| `collatz` | 5.782 | 107.375 | **113.157** | 28.398 | 44.852 | 55.755 |
| `matmul` | 9.127 | 115.997 | **125.124** | 32.197 | 52.624 | 72.022 |
| `json_parse` | 45.240 | 293.563 | **338.803** | 68.733 | 75.857 | 133.905 |
| `nbody` | 9.712 | 113.856 | **123.568** | 31.835 | 63.101 | 84.156 |
| `safe_record_array` | 13.154 | 208.139 | **221.293** | 35.857 | 51.719 | 74.514 |
| `payload_state_machine` | 18.425 | 187.910 | **206.335** | 41.417 | 54.877 | 78.621 |
| `captured_closure_queue` | 16.279 | 227.950 | **244.229** | 39.631 | 62.214 | 100.051 |
| `dynamic_method_mix` | 15.855 | 222.252 | **238.107** | 39.296 | 59.798 | 91.628 |
| `csv_table_pipeline` | 52.125 | 398.901 | **451.026** | 76.078 | 148.770 | 208.843 |
| `chacha20` | 36.671 | 337.044 | **373.715** | 59.733 | 67.811 | 95.329 |
| `poly1305` | 27.508 | 238.731 | **266.239** | 51.581 | 73.253 | 104.713 |
| `blake2b` | 27.246 | 314.649 | **341.895** | 49.647 | 70.090 | 101.487 |
| `sha512` | 32.910 | 668.417 | **701.327** | 55.661 | 68.977 | 90.906 |
| `x25519` | 32.384 | 847.488 | **879.872** | 55.549 | 737.587 | 400.934 |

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

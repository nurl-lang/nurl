# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-28T09:53:28Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1021-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077500 KiB |
| Commit | `6f18e6578097c8ad8755d1a3b43f44f8d1a461d5` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/52268945346 |
| NURL | `v0.106.0-17-g6f18e6578` |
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
| _(floor: empty program)_ | _2.418_ | _2.414_ | _2.495_ | _21.264_ | _10.604_ |
| `lcg` | 34.299 | **34.214** | 34.285 | 1140.296 | 3379.204 |
| `packet_classifier` | 57.733 | **57.575** | 57.862 | 140.710 | 2582.884 |
| `ring_write` | 36.904 | 37.276 | **36.755** | 57.289 | 4034.993 |
| `histogram_bins` | 36.005 | 35.848 | **35.846** | 61.990 | 3630.748 |
| `prefix_scan` | 19.802 | **19.730** | 19.960 | 58.569 | 2626.231 |
| `binary_search` | **23.145** | 31.088 | 32.658 | 94.653 | 4194.460 |
| `sort_window` | 34.304 | **34.121** | 35.022 | 146.350 | 7366.797 |
| `bloom_filter` | 13.150 | **13.098** | 13.265 | 2010.538 | 4990.123 |
| `hash_join` | 20.397 | **20.341** | 22.670 | 2460.823 | 5288.660 |
| `sieve` | 38.234 | **37.842** | 38.590 | 79.741 | 2117.490 |
| `fib` | **22.724** | 23.596 | 23.818 | 96.976 | 665.310 |
| `collatz` | 14.673 | **14.457** | 14.647 | 52.689 | 445.214 |
| `matmul` | **17.044** | 17.132 | 17.208 | 59.126 | 1911.128 |
| `json_parse` | **5.531** | 8.450 | 11.035 | 29.431 | 25.257 |
| `nbody` | 19.534 | 28.749 | **19.316** | 67.156 | 1764.297 |
| `safe_record_array` | 60.425 | **49.015** | 51.774 | n/a | n/a |
| `payload_state_machine` | 69.529 | 67.163 | **66.947** | n/a | n/a |
| `captured_closure_queue` | 78.651 | **73.226** | 84.729 | n/a | n/a |
| `dynamic_method_mix` | 96.917 | 97.724 | **95.720** | n/a | n/a |
| `csv_table_pipeline` | **66.965** | 77.856 | 71.910 | n/a | n/a |
| `chacha20` | **5.159** | 28.789 | 27.443 | n/a | n/a |
| `poly1305` | **9.515** | 21.307 | 21.500 | n/a | n/a |
| `blake2b` | **35.013** | 40.448 | 44.534 | n/a | n/a |
| `sha512` | **35.321** | 36.541 | 39.788 | n/a | n/a |
| `x25519` | **24.515** | 35.279 | 35.189 | n/a | n/a |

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
| _(floor: empty program)_ | _3.909_ | _66.253_ | _**70.162**_ | _21.533_ | _26.810_ | _42.435_ |
| `lcg` | 4.373 | 72.141 | **76.514** | 23.229 | 33.329 | 46.884 |
| `packet_classifier` | 4.293 | 69.304 | **73.597** | 21.042 | 30.564 | 45.908 |
| `ring_write` | 7.012 | 79.850 | **86.862** | 24.680 | 32.467 | 47.391 |
| `histogram_bins` | 7.198 | 82.667 | **89.865** | 26.215 | 52.768 | 55.716 |
| `prefix_scan` | 7.331 | 75.906 | **83.237** | 26.085 | 37.772 | 52.427 |
| `binary_search` | 7.513 | 88.176 | **95.689** | 26.977 | 36.598 | 55.241 |
| `sort_window` | 7.516 | 87.624 | **95.140** | 26.716 | 40.948 | 59.153 |
| `bloom_filter` | 7.908 | 85.345 | **93.253** | 27.048 | 39.962 | 55.179 |
| `hash_join` | 10.179 | 108.593 | **118.772** | 28.957 | 85.717 | 90.223 |
| `sieve` | 7.318 | 87.423 | **94.741** | 26.122 | 40.759 | 58.790 |
| `fib` | 4.601 | 72.830 | **77.431** | 23.025 | 33.779 | 48.942 |
| `collatz` | 4.584 | 72.733 | **77.317** | 23.252 | 33.225 | 48.251 |
| `matmul` | 7.697 | 86.455 | **94.152** | 26.336 | 41.968 | 64.878 |
| `json_parse` | 42.456 | 270.226 | **312.682** | 62.002 | 69.769 | 132.359 |
| `nbody` | 8.392 | 87.080 | **95.472** | 26.914 | 53.825 | 77.731 |
| `safe_record_array` | 11.476 | 181.719 | **193.195** | 30.478 | 42.255 | 69.558 |
| `payload_state_machine` | 16.416 | 159.180 | **175.596** | 35.525 | 44.506 | 72.722 |
| `captured_closure_queue` | 14.882 | 194.845 | **209.727** | 34.272 | 52.711 | 94.484 |
| `dynamic_method_mix` | 13.837 | 192.610 | **206.447** | 33.310 | 49.054 | 87.393 |
| `csv_table_pipeline` | 48.448 | 386.057 | **434.505** | 67.633 | 142.072 | 204.842 |
| `chacha20` | 42.828 | 324.971 | **367.799** | 62.075 | 58.678 | 87.150 |
| `poly1305` | 35.820 | 208.966 | **244.786** | 54.805 | 61.781 | 97.550 |
| `blake2b` | 20.877 | 200.289 | **221.166** | 40.488 | 60.450 | 95.375 |
| `sha512` | 20.714 | 216.993 | **237.707** | 39.725 | 59.515 | 84.515 |
| `x25519` | 31.455 | 866.308 | **897.763** | 50.956 | 699.133 | 383.378 |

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

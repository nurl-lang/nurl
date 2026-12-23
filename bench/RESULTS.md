# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-23T08:50:26Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `475bf11f989d3501a16a5f2ec72183bf387f11e4` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/51289677457 |
| NURL | `v0.105.0-53-g475bf11f9` |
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
| _(floor: empty program)_ | _3.106_ | _3.058_ | _2.901_ | _20.998_ | _11.000_ |
| `lcg` | 31.745 | 31.772 | **31.727** | 1162.283 | 2881.262 |
| `packet_classifier` | 44.325 | **43.792** | 44.260 | 138.588 | 2506.534 |
| `ring_write` | 33.476 | **32.792** | 32.901 | 57.369 | 3705.904 |
| `histogram_bins` | 32.379 | 32.625 | **32.221** | 55.583 | 3354.721 |
| `prefix_scan` | 18.145 | **17.857** | 18.281 | 49.829 | 2417.203 |
| `binary_search` | **16.832** | 16.971 | 17.544 | 72.157 | 3657.256 |
| `sort_window` | 22.926 | 22.848 | **22.816** | 143.019 | 7144.809 |
| `bloom_filter` | 11.908 | **11.564** | 11.777 | 1682.498 | 4384.622 |
| `hash_join` | 21.086 | **18.081** | 20.636 | 2016.330 | 4409.839 |
| `sieve` | 17.061 | 17.187 | **16.963** | 52.776 | 1826.509 |
| `fib` | 23.323 | **21.691** | 22.530 | 81.978 | 595.548 |
| `collatz` | 11.889 | **11.728** | 11.763 | 40.772 | 404.683 |
| `matmul` | 23.129 | 23.130 | **22.995** | 54.818 | 1732.720 |
| `json_parse` | **5.530** | 8.860 | 12.577 | 28.713 | 22.943 |
| `nbody` | **18.693** | 30.452 | 19.308 | 68.334 | 1443.081 |
| `safe_record_array` | 52.057 | **45.284** | 50.014 | n/a | n/a |
| `payload_state_machine` | 71.536 | 71.035 | **69.544** | n/a | n/a |
| `captured_closure_queue` | **83.370** | 84.886 | 91.449 | n/a | n/a |
| `dynamic_method_mix` | 106.968 | **105.629** | 108.766 | n/a | n/a |
| `csv_table_pipeline` | **62.114** | 70.863 | 64.373 | n/a | n/a |
| `chacha20` | **5.310** | 20.649 | 21.255 | n/a | n/a |
| `poly1305` | **8.275** | 17.870 | 18.063 | n/a | n/a |
| `blake2b` | **26.773** | 46.666 | 51.711 | n/a | n/a |
| `sha512` | 34.385 | **33.633** | 36.540 | n/a | n/a |
| `x25519` | **21.270** | 32.525 | 33.252 | n/a | n/a |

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
| _(floor: empty program)_ | _4.456_ | _65.510_ | _**69.966**_ | _24.881_ | _33.285_ | _54.549_ |
| `lcg` | 4.747 | 69.272 | **74.019** | 25.280 | 40.016 | 60.298 |
| `packet_classifier` | 4.932 | 70.025 | **74.957** | 25.703 | 41.936 | 61.842 |
| `ring_write` | 7.202 | 79.303 | **86.505** | 28.080 | 42.229 | 62.244 |
| `histogram_bins` | 7.577 | 84.689 | **92.266** | 29.948 | 59.879 | 72.580 |
| `prefix_scan` | 7.121 | 73.478 | **80.599** | 28.798 | 45.918 | 67.817 |
| `binary_search` | 7.297 | 82.106 | **89.403** | 28.799 | 42.248 | 64.477 |
| `sort_window` | 7.517 | 86.104 | **93.621** | 28.541 | 47.523 | 72.932 |
| `bloom_filter` | 7.974 | 81.943 | **89.917** | 29.356 | 46.528 | 69.360 |
| `hash_join` | 9.978 | 106.859 | **116.837** | 30.689 | 88.486 | 101.836 |
| `sieve` | 7.490 | 83.545 | **91.035** | 28.763 | 50.190 | 73.259 |
| `fib` | 5.170 | 72.270 | **77.440** | 26.524 | 42.161 | 63.456 |
| `collatz` | 5.264 | 74.879 | **80.143** | 27.080 | 42.520 | 62.718 |
| `matmul` | 7.802 | 86.087 | **93.889** | 29.201 | 50.675 | 81.477 |
| `json_parse` | 26.360 | 202.678 | **229.038** | 48.081 | 73.442 | 137.659 |
| `nbody` | 8.106 | 84.381 | **92.487** | 29.184 | 58.517 | 89.085 |
| `safe_record_array` | 11.040 | 165.695 | **176.735** | 31.904 | 51.411 | 84.939 |
| `payload_state_machine` | 15.171 | 151.809 | **166.980** | 36.738 | 53.344 | 87.912 |
| `captured_closure_queue` | 14.761 | 192.360 | **207.121** | 36.589 | 59.954 | 106.328 |
| `dynamic_method_mix` | 13.172 | 183.150 | **196.322** | 34.901 | 56.613 | 101.091 |
| `csv_table_pipeline` | 44.790 | 368.357 | **413.147** | 67.754 | 137.695 | 203.764 |
| `chacha20` | 37.999 | 298.674 | **336.673** | 59.187 | 64.459 | 98.613 |
| `poly1305` | 31.245 | 193.940 | **225.185** | 52.763 | 66.897 | 108.495 |
| `blake2b` | 18.816 | 186.334 | **205.150** | 40.460 | 65.659 | 103.553 |
| `sha512` | 18.723 | 201.737 | **220.460** | 39.826 | 65.345 | 98.198 |
| `x25519` | 26.997 | 716.025 | **743.022** | 47.409 | 581.530 | 353.307 |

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

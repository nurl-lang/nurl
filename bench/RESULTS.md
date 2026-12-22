# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-22T08:56:32Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V45 96-Core Processor (4 logical cores) |
| Memory | 16366596 KiB |
| Commit | `8052e024093649c0b991daac3978644344949046` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/51014932268 |
| NURL | `v0.105.0-27-g8052e0240` |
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
| _(floor: empty program)_ | _2.961_ | _2.926_ | _3.292_ | _21.227_ | _12.573_ |
| `lcg` | **30.306** | 31.018 | 30.666 | 1114.087 | 2757.925 |
| `packet_classifier` | **42.146** | 42.326 | 44.146 | 130.392 | 2357.268 |
| `ring_write` | **29.885** | 30.055 | 29.967 | 53.876 | 3396.287 |
| `histogram_bins` | 29.991 | **29.475** | 29.521 | 50.987 | 3075.912 |
| `prefix_scan` | 17.487 | **17.287** | 17.721 | 50.815 | 2240.824 |
| `binary_search` | 16.954 | **16.031** | 17.345 | 70.400 | 3397.390 |
| `sort_window` | 22.110 | **21.962** | 22.399 | 136.367 | 6584.730 |
| `bloom_filter` | 10.330 | **10.271** | 10.477 | 1584.536 | 3879.035 |
| `hash_join` | 17.235 | **16.965** | 19.790 | 1871.412 | 4185.929 |
| `sieve` | 16.324 | 16.635 | **16.203** | 53.354 | 1648.256 |
| `fib` | 20.663 | **20.393** | 20.755 | 80.890 | 543.936 |
| `collatz` | 10.630 | **10.560** | 11.154 | 41.358 | 378.679 |
| `matmul` | **22.833** | 23.536 | 23.653 | 56.395 | 1538.935 |
| `json_parse` | **5.657** | 8.994 | 12.541 | 29.157 | 23.774 |
| `nbody` | **18.926** | 30.562 | 19.165 | 64.825 | 1366.890 |
| `safe_record_array` | 45.294 | **40.147** | 45.764 | n/a | n/a |
| `payload_state_machine` | 67.633 | 63.963 | **59.773** | n/a | n/a |
| `captured_closure_queue` | **75.276** | 80.942 | 86.685 | n/a | n/a |
| `dynamic_method_mix` | 99.989 | **95.577** | 97.047 | n/a | n/a |
| `csv_table_pipeline` | **59.187** | 69.673 | 60.810 | n/a | n/a |
| `chacha20` | **5.194** | 19.641 | 21.095 | n/a | n/a |
| `poly1305` | **7.928** | 17.087 | 17.996 | n/a | n/a |
| `blake2b` | **27.942** | 43.669 | 48.776 | n/a | n/a |
| `sha512` | **30.641** | 32.595 | 34.008 | n/a | n/a |
| `x25519` | **20.874** | 32.065 | 31.776 | n/a | n/a |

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
| _(floor: empty program)_ | _4.865_ | _61.889_ | _**66.754**_ | _26.532_ | _36.759_ | _54.947_ |
| `lcg` | 5.254 | 70.792 | **76.046** | 27.102 | 43.262 | 61.995 |
| `packet_classifier` | 5.032 | 66.873 | **71.905** | 25.872 | 42.167 | 61.073 |
| `ring_write` | 7.058 | 64.354 | **71.412** | 28.160 | 43.245 | 63.129 |
| `histogram_bins` | 7.191 | 66.098 | **73.289** | 27.730 | 54.130 | 66.920 |
| `prefix_scan` | 7.070 | 65.914 | **72.984** | 28.035 | 41.544 | 61.993 |
| `binary_search` | 7.189 | 64.388 | **71.577** | 27.044 | 42.571 | 66.533 |
| `sort_window` | 7.155 | 62.985 | **70.140** | 27.032 | 44.997 | 68.085 |
| `bloom_filter` | 7.636 | 66.159 | **73.795** | 28.552 | 45.416 | 68.029 |
| `hash_join` | 9.240 | 105.587 | **114.827** | 30.053 | 82.758 | 100.451 |
| `sieve` | 7.355 | 65.532 | **72.887** | 28.294 | 48.361 | 75.253 |
| `fib` | 4.939 | 63.963 | **68.902** | 25.432 | 41.849 | 61.263 |
| `collatz` | 5.225 | 69.022 | **74.247** | 27.460 | 41.751 | 60.926 |
| `matmul` | 7.394 | 67.431 | **74.825** | 28.081 | 50.110 | 78.126 |
| `json_parse` | 26.126 | 199.187 | **225.313** | 47.715 | 70.909 | 136.943 |
| `nbody` | 8.174 | 71.190 | **79.364** | 29.158 | 57.046 | 85.508 |
| `safe_record_array` | 11.201 | 162.190 | **173.391** | 31.553 | 50.239 | 83.258 |
| `payload_state_machine` | 14.554 | 146.825 | **161.379** | 36.292 | 51.037 | 85.750 |
| `captured_closure_queue` | 13.744 | 177.356 | **191.100** | 34.078 | 57.235 | 104.015 |
| `dynamic_method_mix` | 12.576 | 181.918 | **194.494** | 33.889 | 56.629 | 98.620 |
| `csv_table_pipeline` | 40.442 | 330.302 | **370.744** | 62.413 | 131.052 | 204.630 |
| `chacha20` | 36.999 | 287.721 | **324.720** | 57.765 | 63.659 | 102.906 |
| `poly1305` | 30.609 | 185.184 | **215.793** | 52.108 | 65.301 | 107.381 |
| `blake2b` | 18.501 | 179.356 | **197.857** | 39.590 | 63.231 | 101.631 |
| `sha512` | 18.580 | 206.246 | **224.826** | 40.413 | 67.061 | 96.650 |
| `x25519` | 27.135 | 687.941 | **715.076** | 48.318 | 578.417 | 341.723 |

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

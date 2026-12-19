# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-19T01:16:34Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `13bb309982ae00c681e6dfd0e3966166f23e65e5` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50423140143 |
| NURL | `v0.104.0` |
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
| _(floor: empty program)_ | _3.041_ | _2.953_ | _3.091_ | _22.664_ | _12.466_ |
| `lcg` | 36.077 | **36.049** | 36.346 | 1462.792 | 4026.595 |
| `packet_classifier` | 51.265 | **51.251** | 51.340 | 128.344 | 3318.300 |
| `ring_write` | 38.869 | **38.846** | 38.956 | 60.959 | 4945.179 |
| `histogram_bins` | 36.529 | **36.466** | 36.626 | 64.364 | 4400.678 |
| `prefix_scan` | 20.819 | **20.743** | 20.942 | 59.694 | 3369.283 |
| `binary_search` | 33.945 | 34.020 | **30.328** | 91.529 | 4825.602 |
| `sort_window` | 25.141 | **25.011** | 25.226 | 131.382 | 8484.888 |
| `bloom_filter` | **15.224** | 16.321 | 17.843 | 2118.071 | 5691.258 |
| `hash_join` | 22.796 | **22.670** | 25.277 | 2597.004 | 5648.781 |
| `sieve` | 20.876 | 23.819 | **20.733** | 62.417 | 2626.035 |
| `fib` | 24.468 | 27.559 | **23.691** | 116.957 | 845.845 |
| `collatz` | **12.705** | 12.755 | 12.905 | 47.862 | 535.002 |
| `matmul` | 38.124 | 37.717 | **37.639** | 62.110 | 2372.612 |
| `json_parse` | **6.558** | 10.822 | 15.021 | 32.884 | 28.619 |
| `nbody` | **22.027** | 41.119 | 22.688 | 79.412 | 2484.414 |
| `safe_record_array` | 51.063 | **48.732** | 56.726 | n/a | n/a |
| `payload_state_machine` | 66.933 | 64.604 | **64.484** | n/a | n/a |
| `captured_closure_queue` | 77.742 | **75.191** | 88.912 | n/a | n/a |
| `dynamic_method_mix` | 107.474 | **101.972** | 125.148 | n/a | n/a |
| `csv_table_pipeline` | **69.644** | 80.336 | 72.726 | n/a | n/a |
| `chacha20` | **6.270** | 34.291 | 29.423 | n/a | n/a |
| `poly1305` | **12.501** | 20.063 | 20.245 | n/a | n/a |
| `blake2b` | **38.055** | 56.874 | 62.770 | n/a | n/a |
| `sha512` | 40.595 | **40.456** | 44.207 | n/a | n/a |
| `x25519` | **29.640** | 44.432 | 45.256 | n/a | n/a |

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
| _(floor: empty program)_ | _4.716_ | _64.358_ | _**69.074**_ | _26.554_ | _35.518_ | _58.462_ |
| `lcg` | 5.062 | 69.282 | **74.344** | 26.780 | 41.557 | 64.916 |
| `packet_classifier` | 5.081 | 69.931 | **75.012** | 26.875 | 43.406 | 67.994 |
| `ring_write` | 9.230 | 71.864 | **81.094** | 31.576 | 43.293 | 67.445 |
| `histogram_bins` | 9.387 | 72.143 | **81.530** | 31.446 | 60.143 | 72.232 |
| `prefix_scan` | 9.390 | 72.345 | **81.735** | 31.535 | 45.776 | 69.746 |
| `binary_search` | 9.504 | 70.991 | **80.495** | 31.488 | 44.304 | 72.912 |
| `sort_window` | 9.723 | 73.816 | **83.539** | 32.121 | 49.077 | 77.556 |
| `bloom_filter` | 10.011 | 73.093 | **83.104** | 31.800 | 47.658 | 72.203 |
| `hash_join` | 12.570 | 122.742 | **135.312** | 34.821 | 96.447 | 108.606 |
| `sieve` | 9.591 | 71.508 | **81.099** | 31.887 | 50.587 | 76.441 |
| `fib` | 5.252 | 70.184 | **75.436** | 27.415 | 42.176 | 66.546 |
| `collatz` | 5.212 | 70.594 | **75.806** | 27.082 | 43.148 | 67.951 |
| `matmul` | 9.711 | 72.984 | **82.695** | 31.629 | 51.182 | 82.856 |
| `json_parse` | 32.002 | 207.862 | **239.864** | 54.319 | 77.052 | 147.839 |
| `nbody` | 11.239 | 76.278 | **87.517** | 33.095 | 62.305 | 96.614 |
| `safe_record_array` | 12.357 | 178.247 | **190.604** | 34.601 | 53.709 | 87.479 |
| `payload_state_machine` | 17.740 | 155.969 | **173.709** | 39.589 | 53.942 | 92.337 |
| `captured_closure_queue` | 15.429 | 193.880 | **209.309** | 37.617 | 60.627 | 111.615 |
| `dynamic_method_mix` | 14.360 | 190.848 | **205.208** | 36.303 | 60.313 | 108.196 |
| `csv_table_pipeline` | 57.475 | 383.421 | **440.896** | 79.959 | 149.085 | 224.467 |
| `chacha20` | 46.699 | 339.238 | **385.937** | 68.648 | 68.180 | 106.148 |
| `poly1305` | 39.645 | 203.666 | **243.311** | 61.862 | 71.257 | 117.177 |
| `blake2b` | 23.817 | 196.864 | **220.681** | 46.396 | 68.904 | 114.353 |
| `sha512` | 23.030 | 236.402 | **259.432** | 45.402 | 69.475 | 103.701 |
| `x25519` | 33.747 | 904.766 | **938.513** | 55.984 | 734.195 | 410.997 |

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

# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2027-01-01T09:50:46Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366604 KiB |
| Commit | `f0bc75b9befbb704fd583623b63f5383e901b0b3` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/53120915924 |
| NURL | `v0.109.1-7-gf0bc75b9b` |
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
| _(floor: empty program)_ | _3.118_ | _3.108_ | _3.284_ | _26.267_ | _13.740_ |
| `lcg` | 36.502 | **36.419** | 36.613 | 1480.996 | 4106.082 |
| `packet_classifier` | **44.628** | 51.418 | 51.688 | 128.331 | 3416.418 |
| `ring_write` | 38.927 | **38.923** | 39.041 | 62.653 | 5198.326 |
| `histogram_bins` | **36.992** | 36.997 | 37.108 | 65.055 | 4497.906 |
| `prefix_scan` | **10.907** | 21.363 | 21.369 | 62.026 | 3238.422 |
| `binary_search` | **27.869** | 34.383 | 36.108 | 93.765 | 4954.249 |
| `sort_window` | 25.544 | **25.462** | 25.566 | 130.886 | 9629.617 |
| `bloom_filter` | **15.760** | 16.793 | 18.410 | 2147.963 | 5695.038 |
| `hash_join` | 23.163 | **22.982** | 25.781 | 2629.008 | 5594.838 |
| `sieve` | **19.186** | 24.147 | 20.941 | 62.997 | 2425.438 |
| `fib` | **24.077** | 28.192 | 28.190 | 118.254 | 888.432 |
| `collatz` | 12.575 | **12.425** | 12.970 | 46.113 | 531.666 |
| `matmul` | 38.404 | 38.321 | **38.032** | 64.766 | 2463.656 |
| `json_parse` | **6.671** | 11.337 | 16.029 | 36.545 | 31.054 |
| `nbody` | **21.459** | 41.252 | 22.865 | 78.969 | 2471.999 |
| `safe_record_array` | 50.163 | **49.003** | 56.893 | n/a | n/a |
| `payload_state_machine` | **63.702** | 64.816 | 66.562 | n/a | n/a |
| `captured_closure_queue` | 76.823 | **75.544** | 87.215 | n/a | n/a |
| `dynamic_method_mix` | **75.575** | 101.796 | 104.046 | n/a | n/a |
| `csv_table_pipeline` | **56.486** | 84.200 | 72.337 | n/a | n/a |
| `chacha20` | **6.461** | 34.670 | 30.031 | n/a | n/a |
| `poly1305` | **12.926** | 20.576 | 20.744 | n/a | n/a |
| `blake2b` | **34.678** | 57.571 | 62.842 | n/a | n/a |
| `sha512` | **30.478** | 40.477 | 44.078 | n/a | n/a |
| `x25519` | **31.377** | 44.622 | 45.237 | n/a | n/a |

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
| _(floor: empty program)_ | _5.519_ | _37.468_ | _**42.987**_ | _26.426_ | _37.332_ | _50.478_ |
| `lcg` | 5.919 | 38.726 | **44.645** | 26.221 | 42.922 | 54.531 |
| `packet_classifier` | 5.937 | 38.580 | **44.517** | 26.745 | 44.402 | 55.304 |
| `ring_write` | 12.541 | 42.197 | **54.738** | 32.713 | 45.636 | 56.886 |
| `histogram_bins` | 12.856 | 63.588 | **76.444** | 33.574 | 62.541 | 63.194 |
| `prefix_scan` | 12.847 | 48.264 | **61.111** | 33.752 | 48.538 | 61.440 |
| `binary_search` | 12.934 | 50.697 | **63.631** | 34.353 | 46.480 | 61.523 |
| `sort_window` | 13.394 | 51.981 | **65.375** | 34.613 | 51.035 | 65.588 |
| `bloom_filter` | 13.650 | 47.039 | **60.689** | 34.548 | 49.680 | 62.537 |
| `hash_join` | 17.010 | 87.883 | **104.893** | 38.491 | 105.833 | 98.898 |
| `sieve` | 12.911 | 46.233 | **59.144** | 33.008 | 51.098 | 65.984 |
| `fib` | 5.856 | 38.651 | **44.507** | 26.476 | 43.975 | 56.766 |
| `collatz` | 6.249 | 40.679 | **46.928** | 27.043 | 45.094 | 56.003 |
| `matmul` | 13.519 | 47.776 | **61.295** | 34.438 | 54.582 | 73.163 |
| `json_parse` | 56.786 | 253.722 | **310.508** | 78.021 | 79.359 | 140.870 |
| `nbody` | 19.663 | 69.990 | **89.653** | 41.238 | 64.399 | 87.825 |
| `safe_record_array` | 13.935 | 56.323 | **70.258** | 35.215 | 53.762 | 76.339 |
| `payload_state_machine` | 19.567 | 62.959 | **82.526** | 40.698 | 55.425 | 80.149 |
| `captured_closure_queue` | 17.065 | 74.133 | **91.198** | 38.224 | 62.560 | 100.850 |
| `dynamic_method_mix` | 16.004 | 77.879 | **93.883** | 36.883 | 60.816 | 94.934 |
| `csv_table_pipeline` | 78.082 | 324.849 | **402.931** | 99.561 | 151.051 | 212.219 |
| `chacha20` | 39.030 | 233.084 | **272.114** | 60.059 | 70.568 | 94.633 |
| `poly1305` | 28.335 | 152.821 | **181.156** | 49.654 | 73.163 | 104.643 |
| `blake2b` | 29.130 | 262.973 | **292.103** | 49.803 | 69.986 | 102.166 |
| `sha512` | 35.067 | 146.881 | **181.948** | 55.377 | 70.403 | 92.260 |
| `x25519` | 36.145 | 508.934 | **545.079** | 57.500 | 751.224 | 398.485 |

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

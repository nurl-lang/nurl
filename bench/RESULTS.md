# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-10T16:57:12Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V74 80-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `83f3258473fdb5fd681e8ec0cbb88703e129b5ba` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/48597398724 |
| NURL | `v0.100.0-6-g83f325847` |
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
| _(floor: empty program)_ | _3.615_ | _3.579_ | _3.800_ | _29.163_ | _15.969_ |
| `lcg` | 46.348 | **46.277** | 46.493 | 1906.265 | 5321.545 |
| `packet_classifier` | 65.771 | **65.728** | 66.011 | 161.916 | 4380.490 |
| `ring_write` | 49.829 | **49.762** | 50.000 | 77.276 | 6344.486 |
| `histogram_bins` | 46.863 | **46.795** | 47.002 | 79.932 | 5648.076 |
| `prefix_scan` | 26.579 | **26.469** | 26.780 | 75.313 | 4115.892 |
| `binary_search` | **37.673** | 43.552 | 38.795 | 115.502 | 6679.901 |
| `sort_window` | 32.134 | **32.116** | 32.338 | 165.163 | 10931.862 |
| `bloom_filter` | **19.401** | 20.777 | 22.785 | 2784.405 | 7397.040 |
| `hash_join` | 29.036 | **29.020** | 32.371 | 3423.592 | 7493.545 |
| `sieve` | **26.122** | 29.787 | 26.271 | 77.481 | 3146.380 |
| `fib` | 35.299 | 35.253 | **30.173** | 149.973 | 1123.582 |
| `collatz` | **15.834** | 15.856 | 16.137 | 57.625 | 722.684 |
| `matmul` | 48.377 | **48.142** | 48.842 | 79.752 | 3034.566 |
| `json_parse` | **8.017** | 13.768 | 19.531 | 41.797 | 36.196 |
| `nbody` | **28.062** | 52.742 | 29.036 | 97.642 | 3037.150 |
| `safe_record_array` | 65.570 | **62.566** | 72.831 | n/a | n/a |
| `payload_state_machine` | 84.020 | 83.056 | **82.846** | n/a | n/a |
| `captured_closure_queue` | 99.883 | **96.731** | 113.888 | n/a | n/a |
| `dynamic_method_mix` | **130.869** | 131.291 | 161.221 | n/a | n/a |
| `csv_table_pipeline` | **89.466** | 101.359 | 93.738 | n/a | n/a |
| `chacha20` | **11.027** | 43.939 | 37.641 | n/a | n/a |
| `poly1305` | **14.792** | 25.724 | 25.953 | n/a | n/a |
| `blake2b` | **49.193** | 72.891 | 80.584 | n/a | n/a |
| `sha512` | 51.761 | **51.720** | 56.531 | n/a | n/a |
| `x25519` | **37.897** | 56.856 | 58.144 | n/a | n/a |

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
| _(floor: empty program)_ | _6.009_ | _81.325_ | _**87.334**_ | _33.793_ | _44.286_ | _70.368_ |
| `lcg` | 6.081 | 85.768 | **91.849** | 33.406 | 52.061 | 77.201 |
| `packet_classifier` | 6.208 | 85.471 | **91.679** | 33.303 | 52.945 | 79.614 |
| `ring_write` | 13.641 | 89.681 | **103.322** | 40.889 | 53.823 | 80.428 |
| `histogram_bins` | 13.784 | 90.206 | **103.990** | 40.830 | 75.756 | 88.891 |
| `prefix_scan` | 13.798 | 89.576 | **103.374** | 41.359 | 56.922 | 84.917 |
| `binary_search` | 13.816 | 87.593 | **101.409** | 40.991 | 54.753 | 85.238 |
| `sort_window` | 13.944 | 89.254 | **103.198** | 40.830 | 60.724 | 91.888 |
| `bloom_filter` | 14.573 | 90.436 | **105.009** | 41.780 | 60.087 | 86.833 |
| `hash_join` | 17.923 | 154.668 | **172.591** | 44.898 | 121.167 | 132.195 |
| `sieve` | 13.642 | 88.825 | **102.467** | 40.584 | 61.513 | 91.783 |
| `fib` | 6.708 | 88.841 | **95.549** | 38.795 | 51.999 | 79.021 |
| `collatz` | 6.344 | 86.560 | **92.904** | 33.332 | 53.287 | 80.618 |
| `matmul` | 14.337 | 88.408 | **102.745** | 41.259 | 63.435 | 101.462 |
| `json_parse` | 47.473 | 262.840 | **310.313** | 74.810 | 96.336 | 184.359 |
| `nbody` | 15.679 | 93.361 | **109.040** | 42.662 | 77.068 | 117.292 |
| `safe_record_array` | 17.143 | 224.479 | **241.622** | 44.121 | 63.977 | 107.835 |
| `payload_state_machine` | 26.916 | 194.497 | **221.413** | 53.932 | 67.238 | 110.779 |
| `captured_closure_queue` | 21.269 | 245.432 | **266.701** | 48.571 | 75.207 | 139.171 |
| `dynamic_method_mix` | 19.921 | 241.420 | **261.341** | 47.294 | 72.649 | 129.355 |
| `csv_table_pipeline` | 82.895 | 490.434 | **573.329** | 110.588 | 188.660 | 280.362 |
| `chacha20` | 66.570 | 433.902 | **500.472** | 93.958 | 85.039 | 130.575 |
| `poly1305` | 54.718 | 260.521 | **315.239** | 82.335 | 88.298 | 144.450 |
| `blake2b` | 35.197 | 249.962 | **285.159** | 62.407 | 84.923 | 140.188 |
| `sha512` | 33.871 | 299.581 | **333.452** | 60.961 | 84.826 | 127.686 |
| `x25519` | 49.029 | 1157.817 | **1206.846** | 75.997 | 964.157 | 523.043 |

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

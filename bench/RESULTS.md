# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2027-01-02T05:57:44Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1024-azure x86_64` |
| CPU | AMD EPYC 7763 64-Core Processor (4 logical cores) |
| Memory | 16366600 KiB |
| Commit | `c4784425b6a07bd828d0ab6c091a89a463b0900d` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/53256244740 |
| NURL | `v0.109.3` |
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
| _(floor: empty program)_ | _3.675_ | _3.670_ | _3.938_ | _28.770_ | _15.720_ |
| `lcg` | 41.689 | 41.611 | **41.404** | 1791.102 | 4729.250 |
| `packet_classifier` | **51.043** | 58.848 | 58.985 | 168.303 | 4181.391 |
| `ring_write` | 45.293 | **45.181** | 45.404 | 75.384 | 6066.567 |
| `histogram_bins` | **41.786** | 43.069 | 42.988 | 72.777 | 5478.273 |
| `prefix_scan` | **11.892** | 23.691 | 23.899 | 68.530 | 4074.677 |
| `binary_search` | **36.235** | 41.440 | 43.010 | 111.244 | 6038.653 |
| `sort_window` | 28.709 | **28.646** | 28.911 | 198.986 | 16713.455 |
| `bloom_filter` | **18.695** | 19.507 | 20.503 | 2945.749 | 7335.149 |
| `hash_join` | 29.670 | **28.654** | 31.304 | 3434.097 | 7612.612 |
| `sieve` | **21.651** | 27.783 | 24.169 | 73.163 | 3233.930 |
| `fib` | **27.186** | 31.982 | 32.491 | 136.737 | 1102.607 |
| `collatz` | 14.268 | **14.221** | 14.663 | 53.922 | 687.176 |
| `matmul` | 35.573 | **35.460** | 35.890 | 75.560 | 3098.066 |
| `json_parse` | **7.633** | 13.372 | 18.605 | 39.815 | 37.906 |
| `nbody` | **25.049** | 49.087 | 27.489 | 106.425 | 3023.649 |
| `safe_record_array` | 58.573 | **58.442** | 65.976 | n/a | n/a |
| `payload_state_machine` | 73.910 | **73.514** | 75.993 | n/a | n/a |
| `captured_closure_queue` | 88.606 | **87.683** | 98.025 | n/a | n/a |
| `dynamic_method_mix` | **87.528** | 117.330 | 118.944 | n/a | n/a |
| `csv_table_pipeline` | **66.544** | 94.725 | 83.781 | n/a | n/a |
| `chacha20` | **9.788** | 41.018 | 33.648 | n/a | n/a |
| `poly1305` | **13.090** | 23.003 | 23.151 | n/a | n/a |
| `blake2b` | **39.517** | 66.854 | 71.419 | n/a | n/a |
| `sha512` | **35.814** | 49.032 | 54.320 | n/a | n/a |
| `x25519` | **36.029** | 50.914 | 51.515 | n/a | n/a |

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
| _(floor: empty program)_ | _6.695_ | _44.790_ | _**51.485**_ | _30.437_ | _46.001_ | _59.216_ |
| `lcg` | 6.748 | 43.787 | **50.535** | 28.561 | 48.198 | 62.810 |
| `packet_classifier` | 6.744 | 43.889 | **50.633** | 29.255 | 48.488 | 63.333 |
| `ring_write` | 14.990 | 47.426 | **62.416** | 38.470 | 50.525 | 66.056 |
| `histogram_bins` | 14.852 | 73.717 | **88.569** | 37.689 | 72.707 | 72.855 |
| `prefix_scan` | 15.258 | 53.135 | **68.393** | 37.872 | 53.608 | 70.790 |
| `binary_search` | 15.349 | 55.700 | **71.049** | 37.304 | 50.473 | 69.759 |
| `sort_window` | 16.008 | 58.045 | **74.053** | 37.709 | 57.275 | 75.053 |
| `bloom_filter` | 15.929 | 52.861 | **68.790** | 38.408 | 56.057 | 72.091 |
| `hash_join` | 20.132 | 101.407 | **121.539** | 42.578 | 118.020 | 116.179 |
| `sieve` | 15.823 | 52.412 | **68.235** | 38.144 | 58.490 | 75.401 |
| `fib` | 6.981 | 42.784 | **49.765** | 28.528 | 47.994 | 62.841 |
| `collatz` | 7.023 | 43.876 | **50.899** | 28.931 | 49.025 | 63.347 |
| `matmul` | 15.701 | 53.835 | **69.536** | 37.865 | 60.239 | 83.952 |
| `json_parse` | 67.745 | 288.103 | **355.848** | 90.429 | 91.032 | 163.763 |
| `nbody` | 24.077 | 82.381 | **106.458** | 47.163 | 74.102 | 99.575 |
| `safe_record_array` | 16.265 | 62.115 | **78.380** | 38.737 | 60.492 | 92.667 |
| `payload_state_machine` | 23.581 | 72.382 | **95.963** | 45.967 | 63.049 | 93.718 |
| `captured_closure_queue` | 20.528 | 85.805 | **106.333** | 43.008 | 71.751 | 117.514 |
| `dynamic_method_mix` | 19.500 | 90.426 | **109.926** | 42.303 | 68.257 | 109.856 |
| `csv_table_pipeline` | 94.928 | 384.133 | **479.061** | 117.292 | 182.224 | 258.363 |
| `chacha20` | 50.650 | 272.188 | **322.838** | 73.441 | 80.945 | 111.092 |
| `poly1305` | 36.815 | 180.623 | **217.438** | 59.186 | 85.421 | 126.892 |
| `blake2b` | 37.488 | 313.144 | **350.632** | 59.926 | 80.168 | 120.475 |
| `sha512` | 45.151 | 177.106 | **222.257** | 67.457 | 80.236 | 106.840 |
| `x25519` | 46.206 | 635.933 | **682.139** | 68.822 | 949.635 | 497.983 |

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

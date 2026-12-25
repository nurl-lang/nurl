# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-25T09:06:22Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1021-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077496 KiB |
| Commit | `789d8f2c264323cadac3eacf4ddaa0b086f61d0c` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/51759045096 |
| NURL | `v0.105.0-208-g789d8f2c2` |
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
| _(floor: empty program)_ | _2.479_ | _2.408_ | _2.494_ | _20.907_ | _11.115_ |
| `lcg` | 33.987 | **33.709** | 33.838 | 1129.953 | 3246.627 |
| `packet_classifier` | 58.218 | 58.138 | **58.088** | 140.088 | 2590.576 |
| `ring_write` | **36.850** | 37.154 | 36.953 | 57.690 | 3997.181 |
| `histogram_bins` | **34.989** | 35.046 | 35.135 | 57.442 | 3648.977 |
| `prefix_scan` | 19.505 | **19.390** | 19.530 | 54.131 | 2622.387 |
| `binary_search` | **22.512** | 30.523 | 31.978 | 91.777 | 4074.063 |
| `sort_window` | 33.980 | **33.809** | 34.572 | 145.221 | 7338.738 |
| `bloom_filter` | 12.979 | **12.781** | 12.834 | 1980.160 | 4876.764 |
| `hash_join` | 20.149 | **20.007** | 22.128 | 2449.917 | 5287.564 |
| `sieve` | 38.832 | 38.625 | **38.104** | 73.536 | 2013.717 |
| `fib` | **21.985** | 23.168 | 23.318 | 92.607 | 661.430 |
| `collatz` | 14.529 | **14.393** | 14.475 | 51.482 | 443.018 |
| `matmul` | 17.018 | **16.882** | 16.998 | 54.237 | 1908.470 |
| `json_parse` | **5.339** | 8.246 | 10.983 | 27.666 | 24.014 |
| `nbody` | 19.210 | 28.141 | **18.937** | 64.609 | 1742.280 |
| `safe_record_array` | 50.108 | **48.349** | 50.908 | n/a | n/a |
| `payload_state_machine` | 68.635 | **65.944** | 66.191 | n/a | n/a |
| `captured_closure_queue` | 77.333 | **72.031** | 83.429 | n/a | n/a |
| `dynamic_method_mix` | 97.303 | 96.743 | **94.485** | n/a | n/a |
| `csv_table_pipeline` | **65.014** | 72.615 | 68.396 | n/a | n/a |
| `chacha20` | **5.041** | 28.506 | 27.023 | n/a | n/a |
| `poly1305` | **9.596** | 21.066 | 21.197 | n/a | n/a |
| `blake2b` | **34.390** | 40.934 | 45.169 | n/a | n/a |
| `sha512` | **34.877** | 35.906 | 38.960 | n/a | n/a |
| `x25519` | **24.226** | 34.324 | 34.251 | n/a | n/a |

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
| _(floor: empty program)_ | _4.071_ | _66.769_ | _**70.840**_ | _21.727_ | _27.732_ | _43.148_ |
| `lcg` | 3.959 | 68.707 | **72.666** | 20.527 | 29.620 | 44.747 |
| `packet_classifier` | 4.409 | 72.229 | **76.638** | 22.734 | 33.847 | 48.055 |
| `ring_write` | 7.043 | 82.457 | **89.500** | 26.037 | 33.959 | 49.523 |
| `histogram_bins` | 6.898 | 80.392 | **87.290** | 24.543 | 49.345 | 51.077 |
| `prefix_scan` | 6.820 | 71.022 | **77.842** | 23.921 | 34.526 | 50.414 |
| `binary_search` | 7.170 | 84.161 | **91.331** | 25.588 | 34.244 | 52.755 |
| `sort_window` | 7.239 | 85.918 | **93.157** | 25.255 | 38.184 | 55.771 |
| `bloom_filter` | 7.708 | 83.424 | **91.132** | 25.906 | 38.174 | 53.194 |
| `hash_join` | 9.778 | 105.400 | **115.178** | 27.631 | 82.934 | 88.179 |
| `sieve` | 6.995 | 81.070 | **88.065** | 23.327 | 35.066 | 54.361 |
| `fib` | 4.172 | 66.626 | **70.798** | 19.580 | 28.536 | 44.529 |
| `collatz` | 4.138 | 68.231 | **72.369** | 20.312 | 30.652 | 47.086 |
| `matmul` | 6.987 | 79.925 | **86.912** | 22.453 | 36.573 | 61.187 |
| `json_parse` | 40.872 | 265.855 | **306.727** | 59.231 | 62.679 | 127.809 |
| `nbody` | 7.755 | 82.144 | **89.899** | 23.951 | 47.826 | 71.964 |
| `safe_record_array` | 11.049 | 182.153 | **193.202** | 28.923 | 39.198 | 65.024 |
| `payload_state_machine` | 15.727 | 155.734 | **171.461** | 33.047 | 41.353 | 67.176 |
| `captured_closure_queue` | 14.287 | 198.260 | **212.547** | 32.987 | 46.850 | 88.621 |
| `dynamic_method_mix` | 13.139 | 192.317 | **205.456** | 31.104 | 43.451 | 81.805 |
| `csv_table_pipeline` | 47.798 | 385.059 | **432.857** | 66.866 | 134.998 | 200.291 |
| `chacha20` | 41.601 | 319.925 | **361.526** | 59.861 | 54.632 | 82.276 |
| `poly1305` | 34.705 | 202.200 | **236.905** | 51.052 | 55.731 | 91.920 |
| `blake2b` | 20.101 | 195.139 | **215.240** | 37.307 | 52.734 | 88.973 |
| `sha512` | 19.569 | 214.280 | **233.849** | 36.375 | 52.357 | 76.747 |
| `x25519` | 29.805 | 855.576 | **885.381** | 48.490 | 689.770 | 376.878 |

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

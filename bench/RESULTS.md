# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-03T20:23:42Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1018-aws x86_64` |
| CPU | Intel(R) Xeon(R) 6975P-C (4 logical cores) |
| Memory | 16077528 KiB |
| Commit | `def99650f61db9ba64f4214e3b731f595a326f37` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/47194212904 |
| NURL | `v0.98.0` |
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
| _(floor: empty program)_ | _2.440_ | _2.384_ | _2.507_ | _19.439_ | _10.471_ |
| `lcg` | 33.926 | **33.702** | 33.817 | 1132.633 | 3296.525 |
| `packet_classifier` | 58.325 | **57.721** | 57.863 | 136.750 | 2647.069 |
| `ring_write` | 36.639 | 37.053 | **36.603** | 55.343 | 3995.694 |
| `histogram_bins` | 35.193 | **34.996** | 35.046 | 56.124 | 3670.816 |
| `prefix_scan` | **19.441** | 19.549 | 19.547 | 53.274 | 2640.733 |
| `binary_search` | 30.704 | 31.028 | **25.298** | 90.966 | 4257.155 |
| `sort_window` | 33.766 | **33.719** | 34.625 | 144.343 | 7410.483 |
| `bloom_filter` | 12.873 | **12.800** | 12.960 | 1979.702 | 4897.842 |
| `hash_join` | 20.682 | **20.239** | 22.149 | 2415.105 | 5305.615 |
| `sieve` | 39.269 | **38.758** | 38.915 | 75.825 | 2069.923 |
| `fib` | 23.773 | 23.629 | **20.315** | 93.430 | 667.603 |
| `collatz` | 14.815 | 14.434 | **14.372** | 50.461 | 447.871 |
| `matmul` | **16.853** | 16.942 | 17.244 | 56.226 | 1917.662 |
| `json_parse` | **5.540** | 8.334 | 10.947 | 26.436 | 24.459 |
| `nbody` | 19.464 | 28.565 | **19.080** | 64.918 | 1755.332 |
| `safe_record_array` | 50.555 | **48.680** | 51.435 | n/a | n/a |
| `payload_state_machine` | 69.364 | 66.444 | **63.754** | n/a | n/a |
| `captured_closure_queue` | 76.653 | **72.755** | 90.282 | n/a | n/a |
| `dynamic_method_mix` | 98.965 | 97.502 | **96.938** | n/a | n/a |
| `csv_table_pipeline` | **66.493** | 73.030 | 72.604 | n/a | n/a |
| `chacha20` | **5.201** | 28.752 | 27.258 | n/a | n/a |
| `poly1305` | **9.453** | 21.235 | 21.341 | n/a | n/a |
| `blake2b` | **34.886** | 40.118 | 43.935 | n/a | n/a |
| `sha512` | **34.986** | 36.216 | 42.304 | n/a | n/a |
| `x25519` | **24.496** | 34.836 | 34.491 | n/a | n/a |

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
| _(floor: empty program)_ | _4.501_ | _49.603_ | _**54.104**_ | _20.116_ | _24.509_ | _46.089_ |
| `lcg` | 4.199 | 54.954 | **59.153** | 19.450 | 27.789 | 52.695 |
| `packet_classifier` | 4.368 | 54.124 | **58.492** | 19.219 | 29.496 | 48.470 |
| `ring_write` | 9.111 | 55.935 | **65.046** | 24.962 | 31.922 | 51.838 |
| `histogram_bins` | 9.718 | 59.772 | **69.490** | 26.028 | 47.943 | 61.067 |
| `prefix_scan` | 9.656 | 60.333 | **69.989** | 26.671 | 33.471 | 53.357 |
| `binary_search` | 9.367 | 56.203 | **65.570** | 24.143 | 29.474 | 55.957 |
| `sort_window` | 9.453 | 57.481 | **66.934** | 24.602 | 35.119 | 57.773 |
| `bloom_filter` | 9.825 | 58.911 | **68.736** | 25.888 | 37.863 | 56.237 |
| `hash_join` | 12.784 | 105.824 | **118.608** | 30.451 | 84.217 | 96.442 |
| `sieve` | 9.423 | 56.915 | **66.338** | 24.880 | 35.687 | 62.971 |
| `fib` | 4.812 | 58.208 | **63.020** | 21.850 | 31.733 | 52.025 |
| `collatz` | 4.736 | 60.097 | **64.833** | 20.679 | 29.081 | 49.491 |
| `matmul` | 9.732 | 58.856 | **68.588** | 25.288 | 39.764 | 67.488 |
| `json_parse` | 33.136 | 205.730 | **238.866** | 51.408 | 62.915 | 138.222 |
| `nbody` | 10.251 | 59.814 | **70.065** | 25.253 | 50.682 | 79.858 |
| `safe_record_array` | 12.020 | 173.173 | **185.193** | 28.969 | 36.308 | 71.222 |
| `payload_state_machine` | 18.918 | 148.250 | **167.168** | 36.331 | 40.263 | 77.483 |
| `captured_closure_queue` | 15.468 | 188.758 | **204.226** | 31.836 | 45.626 | 99.158 |
| `dynamic_method_mix` | 14.564 | 186.467 | **201.031** | 32.626 | 44.822 | 90.260 |
| `csv_table_pipeline` | 59.624 | 389.970 | **449.594** | 78.468 | 135.641 | 214.669 |
| `chacha20` | 43.839 | 339.908 | **383.747** | 62.465 | 54.837 | 92.114 |
| `poly1305` | 36.416 | 197.666 | **234.082** | 53.865 | 57.584 | 101.771 |
| `blake2b` | 23.919 | 190.655 | **214.574** | 41.232 | 55.223 | 102.221 |
| `sha512` | 23.456 | 227.143 | **250.599** | 41.265 | 54.774 | 87.474 |
| `x25519` | 33.131 | 787.772 | **820.903** | 51.828 | 700.884 | 393.940 |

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

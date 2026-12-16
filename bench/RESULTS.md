# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-16T13:33:41Z` by `bench/bench.sh`. **Do not edit by hand** — the next
run overwrites it. The machine-readable form of this same run is
[`results/latest.json`](results/latest.json), which is what the landing
page renders its table from.

## Environment

| Item | Value |
|---|---|
| Host | `GitHub Actions ubuntu-latest runner` |
| Kernel | `Linux 7.0.0-1020-azure x86_64` |
| CPU | AMD EPYC 9V45 96-Core Processor (4 logical cores) |
| Memory | 16366632 KiB |
| Commit | `dd78b26254c54bf552a7bc5a8107ce1e824eeb88` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/49807484256 |
| NURL | `v0.103.0-38-gdd78b2625` |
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
| _(floor: empty program)_ | _3.203_ | _3.317_ | _3.416_ | _24.085_ | _13.153_ |
| `lcg` | 32.270 | **32.001** | 32.443 | 1198.563 | 2931.525 |
| `packet_classifier` | 46.253 | **45.810** | 45.971 | 141.223 | 2518.472 |
| `ring_write` | 32.201 | **32.143** | 32.239 | 57.016 | 3599.738 |
| `histogram_bins` | 32.054 | **31.759** | 32.394 | 55.771 | 3351.329 |
| `prefix_scan` | 19.282 | 19.269 | **18.950** | 52.502 | 2394.305 |
| `binary_search` | **17.660** | 17.755 | 18.315 | 75.875 | 4128.654 |
| `sort_window` | 23.270 | **22.611** | 23.274 | 141.692 | 6893.312 |
| `bloom_filter` | **11.310** | 11.361 | 11.679 | 1669.627 | 4064.989 |
| `hash_join` | **17.671** | 18.086 | 20.726 | 1999.077 | 4332.802 |
| `sieve` | 18.074 | **17.744** | 17.808 | 54.844 | 1861.318 |
| `fib` | 22.675 | 23.075 | **22.178** | 81.933 | 571.223 |
| `collatz` | 11.400 | **11.100** | 11.340 | 43.199 | 385.494 |
| `matmul` | 22.890 | **22.660** | 23.541 | 55.026 | 1610.368 |
| `json_parse` | **6.110** | 9.572 | 13.140 | 32.015 | 26.552 |
| `nbody` | **18.986** | 30.952 | 19.898 | 65.972 | 1373.652 |
| `safe_record_array` | 46.824 | **43.248** | 47.473 | n/a | n/a |
| `payload_state_machine` | 65.478 | **63.358** | 63.731 | n/a | n/a |
| `captured_closure_queue` | **75.356** | 84.224 | 87.264 | n/a | n/a |
| `dynamic_method_mix` | 105.003 | **99.452** | 101.024 | n/a | n/a |
| `csv_table_pipeline` | **61.960** | 70.816 | 62.046 | n/a | n/a |
| `chacha20` | **5.581** | 20.631 | 21.871 | n/a | n/a |
| `poly1305` | **8.685** | 17.976 | 18.174 | n/a | n/a |
| `blake2b` | **27.334** | 45.997 | 51.060 | n/a | n/a |
| `sha512` | **32.851** | 32.920 | 36.195 | n/a | n/a |
| `x25519` | **22.169** | 33.352 | 34.338 | n/a | n/a |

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
| _(floor: empty program)_ | _5.192_ | _67.676_ | _**72.868**_ | _28.351_ | _38.708_ | _60.752_ |
| `lcg` | 5.332 | 70.861 | **76.193** | 27.648 | 44.111 | 69.299 |
| `packet_classifier` | 5.557 | 76.797 | **82.354** | 29.685 | 47.047 | 69.719 |
| `ring_write` | 9.035 | 72.841 | **81.876** | 31.674 | 46.359 | 71.662 |
| `histogram_bins` | 9.009 | 72.002 | **81.011** | 30.973 | 58.670 | 72.782 |
| `prefix_scan` | 8.593 | 74.267 | **82.860** | 32.431 | 48.320 | 73.558 |
| `binary_search` | 9.127 | 73.069 | **82.196** | 33.340 | 45.661 | 69.788 |
| `sort_window` | 9.417 | 75.873 | **85.290** | 32.849 | 52.316 | 76.962 |
| `bloom_filter` | 10.115 | 80.273 | **90.388** | 32.562 | 52.693 | 72.194 |
| `hash_join` | 11.191 | 114.483 | **125.674** | 33.384 | 91.296 | 106.416 |
| `sieve` | 8.867 | 74.788 | **83.655** | 31.832 | 51.803 | 76.450 |
| `fib` | 5.359 | 69.566 | **74.925** | 27.441 | 43.959 | 65.287 |
| `collatz` | 5.284 | 71.402 | **76.686** | 27.658 | 46.228 | 67.066 |
| `matmul` | 9.164 | 71.874 | **81.038** | 31.063 | 52.216 | 82.112 |
| `json_parse` | 28.188 | 203.105 | **231.293** | 50.434 | 75.864 | 146.219 |
| `nbody` | 10.196 | 76.390 | **86.586** | 32.648 | 62.478 | 96.253 |
| `safe_record_array` | 10.986 | 168.921 | **179.907** | 32.300 | 52.743 | 84.714 |
| `payload_state_machine` | 14.827 | 142.153 | **156.980** | 35.462 | 53.040 | 86.219 |
| `captured_closure_queue` | 13.413 | 181.627 | **195.040** | 34.288 | 58.565 | 104.422 |
| `dynamic_method_mix` | 12.728 | 181.280 | **194.008** | 34.449 | 57.533 | 99.284 |
| `csv_table_pipeline` | 52.849 | 343.402 | **396.251** | 74.629 | 142.984 | 206.920 |
| `chacha20` | 36.918 | 298.345 | **335.263** | 59.509 | 66.141 | 101.284 |
| `poly1305` | 31.591 | 189.565 | **221.156** | 53.644 | 73.319 | 110.675 |
| `blake2b` | 21.265 | 195.940 | **217.205** | 44.325 | 71.683 | 109.890 |
| `sha512` | 19.635 | 210.185 | **229.820** | 41.734 | 67.664 | 97.140 |
| `x25519` | 29.123 | 731.462 | **760.585** | 50.736 | 600.568 | 358.088 |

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

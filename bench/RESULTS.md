# Benchmark results — NURL vs C vs Rust vs Node vs Python

Generated `2026-12-19T07:58:59Z` by `bench/bench.sh`. **Do not edit by hand** — the next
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
| Commit | `9fc6dec318640848c42665e571ec04aaee81d2ca` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50461922077 |
| NURL | `v0.104.0-2-g9fc6dec31` |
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
| _(floor: empty program)_ | _2.412_ | _2.345_ | _2.442_ | _19.746_ | _10.779_ |
| `lcg` | 33.724 | **33.563** | 33.714 | 1130.617 | 3284.588 |
| `packet_classifier` | 57.351 | **57.195** | 57.362 | 136.141 | 2649.288 |
| `ring_write` | 36.559 | 37.003 | **36.486** | 54.501 | 3911.269 |
| `histogram_bins` | 34.824 | **34.681** | 34.850 | 55.393 | 3614.734 |
| `prefix_scan` | 19.463 | **19.237** | 19.292 | 54.203 | 2667.024 |
| `binary_search` | 31.395 | 30.576 | **25.006** | 89.690 | 4152.254 |
| `sort_window` | 33.445 | **33.432** | 34.316 | 140.461 | 7678.091 |
| `bloom_filter` | 12.768 | **12.716** | 12.810 | 1987.497 | 4881.432 |
| `hash_join` | **19.753** | 19.941 | 21.755 | 2436.962 | 5309.991 |
| `sieve` | 37.076 | 37.777 | **36.507** | 74.035 | 2081.626 |
| `fib` | 21.429 | 23.153 | **19.985** | 90.984 | 662.013 |
| `collatz` | 14.388 | 14.167 | **14.158** | 48.951 | 442.788 |
| `matmul` | 17.096 | **16.808** | 16.950 | 54.077 | 1942.538 |
| `json_parse` | **5.567** | 8.216 | 10.868 | 28.124 | 24.050 |
| `nbody` | 19.170 | 28.100 | **18.873** | 62.861 | 1740.858 |
| `safe_record_array` | 50.078 | **48.143** | 50.927 | n/a | n/a |
| `payload_state_machine` | 68.495 | 65.795 | **63.315** | n/a | n/a |
| `captured_closure_queue` | 76.255 | **71.877** | 89.320 | n/a | n/a |
| `dynamic_method_mix` | 97.094 | 96.311 | **95.858** | n/a | n/a |
| `csv_table_pipeline` | **64.794** | 72.221 | 70.457 | n/a | n/a |
| `chacha20` | **5.013** | 28.461 | 27.079 | n/a | n/a |
| `poly1305` | **9.338** | 21.032 | 21.280 | n/a | n/a |
| `blake2b` | **34.223** | 39.624 | 43.461 | n/a | n/a |
| `sha512` | **34.832** | 35.729 | 42.152 | n/a | n/a |
| `x25519` | **23.998** | 34.383 | 33.995 | n/a | n/a |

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
| _(floor: empty program)_ | _3.313_ | _46.072_ | _**49.385**_ | _17.121_ | _22.092_ | _47.023_ |
| `lcg` | 3.659 | 54.798 | **58.457** | 18.353 | 26.933 | 50.310 |
| `packet_classifier` | 3.962 | 57.302 | **61.264** | 18.935 | 28.024 | 49.547 |
| `ring_write` | 7.615 | 56.592 | **64.207** | 21.813 | 28.095 | 49.012 |
| `histogram_bins` | 7.643 | 56.249 | **63.892** | 21.936 | 44.793 | 54.435 |
| `prefix_scan` | 7.590 | 56.677 | **64.267** | 21.895 | 30.835 | 52.711 |
| `binary_search` | 7.775 | 57.136 | **64.911** | 22.863 | 28.805 | 52.933 |
| `sort_window` | 7.791 | 58.176 | **65.967** | 22.250 | 34.020 | 59.311 |
| `bloom_filter` | 8.131 | 57.382 | **65.513** | 22.582 | 31.543 | 53.542 |
| `hash_join` | 10.424 | 101.361 | **111.785** | 24.684 | 77.862 | 88.190 |
| `sieve` | 7.699 | 57.235 | **64.934** | 22.220 | 34.098 | 60.412 |
| `fib` | 3.870 | 54.507 | **58.377** | 18.018 | 27.192 | 49.117 |
| `collatz` | 3.999 | 56.697 | **60.696** | 18.450 | 28.753 | 49.384 |
| `matmul` | 8.040 | 59.367 | **67.407** | 23.276 | 35.257 | 65.636 |
| `json_parse` | 30.281 | 202.344 | **232.625** | 45.721 | 59.927 | 131.454 |
| `nbody` | 8.713 | 59.084 | **67.797** | 23.648 | 45.964 | 77.926 |
| `safe_record_array` | 10.401 | 167.060 | **177.461** | 25.539 | 35.307 | 70.126 |
| `payload_state_machine` | 14.785 | 142.225 | **157.010** | 30.116 | 37.762 | 72.975 |
| `captured_closure_queue` | 13.583 | 187.178 | **200.761** | 29.505 | 45.989 | 96.132 |
| `dynamic_method_mix` | 12.554 | 181.628 | **194.182** | 28.647 | 42.227 | 88.537 |
| `csv_table_pipeline` | 52.842 | 375.758 | **428.600** | 70.485 | 132.320 | 207.364 |
| `chacha20` | 40.083 | 319.550 | **359.633** | 57.472 | 52.418 | 89.774 |
| `poly1305` | 33.579 | 194.839 | **228.418** | 50.912 | 58.964 | 101.129 |
| `blake2b` | 20.576 | 188.977 | **209.553** | 37.309 | 52.944 | 98.185 |
| `sha512` | 19.623 | 216.678 | **236.301** | 35.146 | 52.552 | 83.539 |
| `x25519` | 28.951 | 850.068 | **879.019** | 46.720 | 686.803 | 381.558 |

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

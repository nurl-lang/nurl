# WebAssembly and native benchmark — raw measurements

Generated `2026-12-23T21:14:30Z` by `bench/wasmraw.py report`. Generated file; the next run
overwrites it. Every number below is in [`results/wasmraw.json`](results/wasmraw.json), with every individual
sample.

| Item | Value |
|---|---|
| Commit | `49017c047556df9b6f02f39a3423cbbb67d2bd69` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/51431834202 |
| Workload scale | ×1 (`BENCH_SCALE` in every source) |
| Timed runs per cell | 5 |
| Timed compiles per artefact | 3 |
| Per-run timeout | 1800 s |
| Run-order seed | 2039710298 |
| Jobs (one per part file) | 25 |
| Rows in this report | 25 of 25 in `bench/manifest.tsv` |

## Method

* Corpus: `bench/manifest.tsv`. Sources: `bench/<name>.{nu,c,rs}`, unchanged except
  the one `BENCH_SCALE` line, rewritten to the workload scale before compiling.
* Each row is measured in one job on one host (section Hosts). A row's cells and
  the empty-program (floor) cells are measured in the same job.
* Gate: every cell runs once, untimed, its stdout captured. The output printed by
  more than half of the row's cells is the row's output. A cell that printed
  anything else, exited non-zero or timed out is not timed and takes no part in
  any comparison. Floor cells must exit 0 and print nothing.
* Timed rounds: 5. In every round every remaining cell, row and floor alike,
  runs once, in an order shuffled with Python's `random.Random(seed)`; the seed and
  every round's order are in the JSON.
* One sample: `bench/wasmraw_spawn.c` reads `CLOCK_MONOTONIC` immediately before
  `fork(2)` and immediately after `wait4(2)` returns for the child (wall). User CPU,
  system CPU and peak RSS are the child's `rusage` from that `wait4(2)`. CPU time is
  user + system, summed over all threads of the process. stdin and stderr are
  `/dev/null`; stdout is `/dev/null` in timed runs and a file in the gate run.
  Working directory: the repository root. No CPU pinning.
* Environment: identical in every cell except the eight `NURL_CPU_*` variables
  (`NURL_CPU_V3`, `NURL_CPU_V4`, `NURL_CPU_AES`, `NURL_CPU_VAES`, `NURL_CPU_VAES512`, `NURL_CPU_SHA`, `NURL_CPU_ADX`, `NURL_CPU_IFMA`): `1` in every cell, `0` in
  `nurl.native.dispatch-off`. `stdlib/runtime_core.c` masks a CPU feature from the
  NURL standard library's run-time dispatch when its variable is `0`; any other
  value leaves detection as it is.
* Statistics per cell: median, minimum and maximum over the timed runs. No sample is
  discarded.
* Winner: in each comparison (section Wins) the cell with the lowest median wall
  time wins the row. Equal medians all win. Every difference counts.

### Cells

| Cell | Artefact built with | Run as |
|---|---|---|
| `nurl.native` | `nurlc <src.nu>` → `.ll`; `clang -O2 -flto -Wl,-plugin-opt,-align-all-functions=6 -Wl,--as-needed <.ll> stdlib/runtime.o -lm -lpthread` (+ the FFI libs the runtime was built against) | `<nurl native>` |
| `nurl.native.dispatch-off` | the `nurl.native` binary | `<nurl native>` with `NURL_CPU_*=0` |
| `nurl.native.march-native` | as `nurl.native`, with `-march=native` added to the clang step | `<nurl native -march>` |
| `c.native` | `clang -O2 <src.c> -lm` | `<c native>` |
| `c.native.march-native` | `clang -O2 -march=native -ffp-contract=off <src.c> -lm` (clang's default `-ffp-contract=on` fuses `a*b+c` into FMA when the target has it) | `<c native -march>` |
| `rust.native` | `rustc -C opt-level=2 <src.rs>` | `<rust native>` |
| `rust.native.march-native` | `rustc -C opt-level=2 -C target-cpu=native <src.rs>` | `<rust native -march>` |
| `nurl.wasm.wasmtime` | `wasmbuilder -q <src.nu>` (packages/wasmbuilder, built from this checkout) | `wasmtime run -C cache=n --dir . <nurl wasm>` |
| `nurl.wasm.nwasm` | `wasmbuilder -q <src.nu>` (packages/wasmbuilder, built from this checkout) | `nwasm run --dir . <nurl wasm>` |
| `c.wasm.wasmtime` | `zig cc --target=wasm32-wasi -O2 <src.c> -lm` | `wasmtime run -C cache=n --dir . <c wasm>` |
| `c.wasm.nwasm` | `zig cc --target=wasm32-wasi -O2 <src.c> -lm` | `nwasm run --dir . <c wasm>` |
| `rust.wasm.wasmtime` | `rustc --target wasm32-wasip1 -C opt-level=2 <src.rs>` | `wasmtime run -C cache=n --dir . <rust wasm>` |
| `rust.wasm.nwasm` | `rustc --target wasm32-wasip1 -C opt-level=2 <src.rs>` | `nwasm run --dir . <rust wasm>` |

`wasmbuilder` and `nwasm` are built from `packages/` with `NURL_SPLIT=0 ./nurl.sh`.
`-C cache=n` turns off wasmtime's on-disk compiled-module cache. The floor programs:
`@ main → i { ^ 0 }`, `int main(void) { return 0; }`, `fn main() {}`, built and run
exactly as the row cells.

## Hosts

| Part | Rows | CPU | Family | Logical CPUs | Memory KiB | Kernel | Governor |
|---|---|---|---|---:|---:|---|---|
| 0 | `binary_search` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 1 | `blake2b` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 2 | `bloom_filter` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 3 | `captured_closure_queue` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 4 | `chacha20` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 5 | `collatz` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 6 | `csv_table_pipeline` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366592 | `Linux 7.0.0-1024-azure x86_64` | — |
| 7 | `dynamic_method_mix` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 8 | `fib` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077500 | `Linux 7.0.0-1021-aws x86_64` | — |
| 9 | `hash_join` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 10 | `histogram_bins` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 11 | `json_parse` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 12 | `lcg` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366596 | `Linux 7.0.0-1024-azure x86_64` | — |
| 13 | `matmul` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077508 | `Linux 7.0.0-1021-aws x86_64` | — |
| 14 | `nbody` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 15 | `packet_classifier` | AMD EPYC 9V74 80-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 16 | `payload_state_machine` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 17 | `poly1305` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 18 | `prefix_scan` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 19 | `ring_write` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 20 | `safe_record_array` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 21 | `sha512` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 22 | `sieve` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 23 | `sort_window` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 24 | `x25519` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |

CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):

* part 0: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 1: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 2: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 3: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 4: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 5: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 6: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 7: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 8: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 9: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 10: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 11: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 12: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 13: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 14: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 15: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 16: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 17: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 18: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 19: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 20: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 21: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 22: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 23: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 24: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`

## Toolchains

| Tool | Version |
|---|---|
| nurl | `v0.105.0-79-g49017c047` |
| clang | `clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117)` |
| rustc | `rustc 1.100.1 (20ddd0171 2026-11-25)` |
| zig | `zig 0.17.1` |
| wasmtime | `wasmtime 48.0.2 (e9f1ea232 2026-09-10)` |
| wasmbuilder | `wasmbuilder 0.3.11` |
| nwasm | `nwasm 3.1.7 (pure NURL)` |
| python | `3.14.4` |

## NURL standard library CPU dispatch

Output of this program, built as `nurl.native` and as `nurl.wasm` are, on each host:

```
$ `stdlib/std/chacha20poly1305.nu`
$ `stdlib/std/x25519.nu`
@ main → i {
    ( nurl_println ( chacha20poly1305_cpu_tier ) )
    ( nurl_println ( x25519_cpu_tier ) )
    ^ 0
}
```

| Part | Native | Native, `NURL_CPU_*=0` | wasm on wasmtime | wasm on nwasm |
|---|---|---|---|---|
| 0 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 1 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 2 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 3 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 4 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 5 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 6 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 7 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 8 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 9 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 10 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 11 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 12 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 13 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 14 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 15 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 16 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 17 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 18 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 19 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 20 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 21 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 22 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 23 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 24 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |

The two words are `chacha20poly1305_cpu_tier` and `x25519_cpu_tier`
(`stdlib/std/chacha20poly1305.nu`, `stdlib/std/x25519.nu`).

## Native cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL | NURL dispatch-off | NURL -march | C | C -march | Rust | Rust -march |
|---|---:|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _0.580_ | _0.530_ | _0.549_ | _0.605_ | _0.610_ | _0.823_ | _0.803_ |
| `lcg` | **27.346** | 27.512 | 27.363 | 27.438 | 27.528 | 27.741 | 27.615 |
| `packet_classifier` | 62.632 | **62.597** | 62.622 | 62.741 | 62.764 | 62.829 | 62.813 |
| `ring_write` | 41.247 | 41.247 | **39.003** | 41.327 | 39.421 | 41.654 | 39.218 |
| `histogram_bins` | 38.596 | 38.623 | 38.430 | 38.851 | 38.464 | 40.704 | **38.409** |
| `prefix_scan` | 20.831 | 21.025 | **20.799** | 20.859 | 21.052 | 21.286 | 21.132 |
| `binary_search` | 35.314 | 35.177 | **31.832** | 35.275 | 39.156 | 44.270 | 40.551 |
| `sort_window` | **20.184** | 20.233 | 20.530 | 39.062 | 43.696 | 20.513 | 20.227 |
| `bloom_filter` | 12.739 | 13.247 | 13.171 | 15.259 | 13.288 | 15.589 | **12.569** |
| `hash_join` | **15.827** | 15.832 | 19.590 | 18.663 | 18.985 | 18.919 | 18.967 |
| `sieve` | 17.775 | 18.629 | 16.301 | 17.681 | 15.918 | 18.264 | **15.807** |
| `fib` | **18.169** | 18.232 | 18.448 | 20.241 | 20.413 | 18.486 | 18.334 |
| `collatz` | 8.450 | 8.537 | **8.416** | 8.607 | 8.611 | 9.139 | 8.927 |
| `matmul` | 15.297 | 15.749 | 14.466 | 15.270 | 14.554 | 15.444 | **14.385** |
| `json_parse` | **4.043** | 4.884 | 5.008 | 9.149 | 9.750 | 13.750 | 12.760 |
| `nbody` | 23.685 | 23.602 | 24.119 | 25.679 | 27.764 | **22.464** | 24.118 |
| `safe_record_array` | 60.193 | 59.400 | 60.089 | **55.634** | 57.223 | 60.926 | 61.246 |
| `payload_state_machine` | 64.212 | 63.919 | 62.766 | 62.103 | 62.407 | 61.985 | **61.978** |
| `captured_closure_queue` | 94.501 | 94.469 | 95.576 | 91.151 | **87.690** | 104.674 | 104.018 |
| `dynamic_method_mix` | 99.944 | 99.617 | 122.393 | 106.953 | **97.541** | 100.726 | 100.954 |
| `csv_table_pipeline` | 85.272 | 84.934 | 84.246 | 99.019 | 96.279 | 85.622 | **84.231** |
| `chacha20` | **6.870** | 13.276 | 7.392 | 37.001 | 30.937 | 38.173 | 33.989 |
| `poly1305` | 9.978 | 18.648 | **9.191** | 17.703 | 18.432 | 17.964 | 17.964 |
| `blake2b` | **35.869** | 35.979 | 36.560 | 56.383 | 53.440 | 60.467 | 58.786 |
| `sha512` | 46.095 | 45.427 | **39.991** | 48.997 | 40.911 | 48.532 | 41.509 |
| `x25519` | **18.993** | 24.071 | 20.230 | 33.213 | 31.834 | 32.371 | 31.359 |

## wasm cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL wasmtime | NURL nwasm | C wasmtime | C nwasm | Rust wasmtime | Rust nwasm |
|---|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _18.039_ | _2.259_ | _4.349_ | _1.386_ | _18.781_ | _2.818_ |
| `lcg` | 46.304 | **30.225** | 44.113 | 32.254 | 47.840 | 32.160 |
| `packet_classifier` | 89.454 | **58.082** | 85.251 | 60.954 | 93.074 | 61.222 |
| `ring_write` | 82.291 | **49.749** | 76.866 | 51.593 | 84.103 | 51.984 |
| `histogram_bins` | 80.712 | **46.129** | 73.178 | 48.673 | 81.946 | 52.242 |
| `prefix_scan` | 44.544 | **13.605** | 37.759 | 19.908 | 44.060 | 16.019 |
| `binary_search` | 94.802 | 58.851 | 91.863 | **58.131** | 98.732 | 61.461 |
| `sort_window` | 51.313 | 32.856 | 40.831 | 25.386 | 42.926 | **25.010** |
| `bloom_filter` | 42.088 | **16.524** | 36.406 | 23.983 | 39.804 | 23.603 |
| `hash_join` | 49.927 | **30.426** | 44.890 | 31.847 | 49.362 | 37.550 |
| `sieve` | 50.555 | 30.768 | 53.648 | **27.339** | 52.074 | 33.925 |
| `fib` | 55.550 | **26.146** | 49.429 | 28.210 | 59.800 | 27.010 |
| `collatz` | 31.272 | **16.887** | 29.830 | 19.020 | 33.687 | 19.071 |
| `matmul` | 37.466 | **17.602** | 37.148 | 19.310 | 41.653 | 19.553 |
| `json_parse` | 42.781 | 22.036 | 28.961 | **19.173** | 45.411 | 21.925 |
| `nbody` | 47.197 | **27.400** | 40.347 | 28.567 | 44.896 | 28.814 |
| `safe_record_array` | 106.361 | 80.303 | 95.420 | **79.143** | 103.633 | 81.849 |
| `payload_state_machine` | 184.058 | 156.889 | 114.390 | **95.991** | 116.251 | 98.681 |
| `captured_closure_queue` | 200.560 | 181.576 | 189.594 | **172.573** | 207.325 | 183.428 |
| `dynamic_method_mix` | 204.750 | 198.565 | **182.597** | 202.145 | 194.632 | 208.173 |
| `csv_table_pipeline` | 204.638 | 176.294 | 190.668 | 164.338 | 186.895 | **157.863** |
| `chacha20` | 85.389 | **48.134** | 75.969 | 63.954 | 83.961 | 61.242 |
| `poly1305` | 122.254 | 56.979 | 111.664 | 55.188 | 140.474 | **54.086** |
| `blake2b` | 73.712 | **51.031** | 89.749 | 76.447 | 105.968 | 97.087 |
| `sha512` | 96.390 | 73.353 | 94.269 | 75.306 | 100.451 | **70.384** |
| `x25519` | 172.502 | 100.158 | 223.141 | **88.683** | 288.184 | 89.721 |

## Wins

Per comparison: how many rows each cell won (lowest median wall time). A tie counts
for every tied cell. Rows where a cell of the comparison is not ok are counted only
among the cells that are.

**native, default flags: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 18 |
| `c.native` | 5 |
| `rust.native` | 2 |

**native, -march=native: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 12 |
| `rust.native.march-native` | 10 |
| `c.native.march-native` | 3 |

**native, NURL CPU dispatch off vs C / Rust default flags** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.dispatch-off` | 16 |
| `c.native` | 7 |
| `rust.native` | 2 |

**wasm on wasmtime: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.wasmtime` | 21 |
| `nurl.wasm.wasmtime` | 3 |
| `rust.wasm.wasmtime` | 1 |

**wasm on nwasm: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 14 |
| `c.wasm.nwasm` | 7 |
| `rust.wasm.nwasm` | 4 |

**NURL module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 25 |
| `nurl.wasm.wasmtime` | 0 |

**C module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.nwasm` | 24 |
| `c.wasm.wasmtime` | 1 |

**Rust module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `rust.wasm.nwasm` | 24 |
| `rust.wasm.wasmtime` | 1 |

**all thirteen cells** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 8 |
| `rust.native.march-native` | 6 |
| `nurl.native.march-native` | 5 |
| `c.native.march-native` | 2 |
| `nurl.wasm.nwasm` | 2 |
| `c.native` | 1 |
| `rust.native` | 1 |
| `nurl.native.dispatch-off` | 0 |
| `nurl.wasm.wasmtime` | 0 |
| `c.wasm.wasmtime` | 0 |
| `c.wasm.nwasm` | 0 |
| `rust.wasm.wasmtime` | 0 |
| `rust.wasm.nwasm` | 0 |

### Winner per row

`next / winner` is the next-lowest median in the comparison divided by the winner's.

| Benchmark | Comparison | Winner | Median ms | next / winner |
|---|---|---|---:|---:|
| `lcg` | native, default flags: NURL / C / Rust | `nurl.native` | 27.346 | 1.0034 |
| `lcg` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 27.363 | 1.0061 |
| `lcg` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 27.438 | 1.0027 |
| `lcg` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 44.113 | 1.0497 |
| `lcg` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 30.225 | 1.0640 |
| `lcg` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 30.225 | 1.5320 |
| `lcg` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 32.254 | 1.3677 |
| `lcg` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 32.160 | 1.4876 |
| `lcg` | all thirteen cells | `nurl.native` | 27.346 | 1.0006 |
| `packet_classifier` | native, default flags: NURL / C / Rust | `nurl.native` | 62.632 | 1.0017 |
| `packet_classifier` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 62.622 | 1.0023 |
| `packet_classifier` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 62.597 | 1.0023 |
| `packet_classifier` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 85.251 | 1.0493 |
| `packet_classifier` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 58.082 | 1.0494 |
| `packet_classifier` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 58.082 | 1.5401 |
| `packet_classifier` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 60.954 | 1.3986 |
| `packet_classifier` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 61.222 | 1.5203 |
| `packet_classifier` | all thirteen cells | `nurl.wasm.nwasm` | 58.082 | 1.0494 |
| `ring_write` | native, default flags: NURL / C / Rust | `nurl.native` | 41.247 | 1.0019 |
| `ring_write` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 39.003 | 1.0055 |
| `ring_write` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 41.247 | 1.0019 |
| `ring_write` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 76.866 | 1.0706 |
| `ring_write` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 49.749 | 1.0371 |
| `ring_write` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 49.749 | 1.6541 |
| `ring_write` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 51.593 | 1.4899 |
| `ring_write` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 51.984 | 1.6179 |
| `ring_write` | all thirteen cells | `nurl.native.march-native` | 39.003 | 1.0055 |
| `histogram_bins` | native, default flags: NURL / C / Rust | `nurl.native` | 38.596 | 1.0066 |
| `histogram_bins` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 38.409 | 1.0005 |
| `histogram_bins` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 38.623 | 1.0059 |
| `histogram_bins` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 73.178 | 1.1030 |
| `histogram_bins` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 46.129 | 1.0551 |
| `histogram_bins` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 46.129 | 1.7497 |
| `histogram_bins` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 48.673 | 1.5035 |
| `histogram_bins` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 52.242 | 1.5686 |
| `histogram_bins` | all thirteen cells | `rust.native.march-native` | 38.409 | 1.0005 |
| `prefix_scan` | native, default flags: NURL / C / Rust | `nurl.native` | 20.831 | 1.0013 |
| `prefix_scan` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 20.799 | 1.0122 |
| `prefix_scan` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 20.859 | 1.0080 |
| `prefix_scan` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 37.759 | 1.1669 |
| `prefix_scan` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 13.605 | 1.1775 |
| `prefix_scan` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 13.605 | 3.2741 |
| `prefix_scan` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 19.908 | 1.8966 |
| `prefix_scan` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 16.019 | 2.7504 |
| `prefix_scan` | all thirteen cells | `nurl.wasm.nwasm` | 13.605 | 1.1775 |
| `binary_search` | native, default flags: NURL / C / Rust | `c.native` | 35.275 | 1.0011 |
| `binary_search` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 31.832 | 1.2301 |
| `binary_search` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 35.177 | 1.0028 |
| `binary_search` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 91.863 | 1.0320 |
| `binary_search` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 58.131 | 1.0124 |
| `binary_search` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 58.851 | 1.6109 |
| `binary_search` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 58.131 | 1.5803 |
| `binary_search` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 61.461 | 1.6064 |
| `binary_search` | all thirteen cells | `nurl.native.march-native` | 31.832 | 1.1051 |
| `sort_window` | native, default flags: NURL / C / Rust | `nurl.native` | 20.184 | 1.0163 |
| `sort_window` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 20.227 | 1.0150 |
| `sort_window` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 20.233 | 1.0138 |
| `sort_window` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 40.831 | 1.0513 |
| `sort_window` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 25.010 | 1.0150 |
| `sort_window` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 32.856 | 1.5618 |
| `sort_window` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 25.386 | 1.6084 |
| `sort_window` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 25.010 | 1.7164 |
| `sort_window` | all thirteen cells | `nurl.native` | 20.184 | 1.0021 |
| `bloom_filter` | native, default flags: NURL / C / Rust | `nurl.native` | 12.739 | 1.1978 |
| `bloom_filter` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 12.569 | 1.0479 |
| `bloom_filter` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 13.247 | 1.1519 |
| `bloom_filter` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 36.406 | 1.0933 |
| `bloom_filter` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 16.524 | 1.4284 |
| `bloom_filter` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 16.524 | 2.5470 |
| `bloom_filter` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 23.983 | 1.5180 |
| `bloom_filter` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 23.603 | 1.6864 |
| `bloom_filter` | all thirteen cells | `rust.native.march-native` | 12.569 | 1.0136 |
| `hash_join` | native, default flags: NURL / C / Rust | `nurl.native` | 15.827 | 1.1792 |
| `hash_join` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 18.967 | 1.0009 |
| `hash_join` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 15.832 | 1.1788 |
| `hash_join` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 44.890 | 1.0996 |
| `hash_join` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 30.426 | 1.0467 |
| `hash_join` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 30.426 | 1.6409 |
| `hash_join` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 31.847 | 1.4095 |
| `hash_join` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 37.550 | 1.3145 |
| `hash_join` | all thirteen cells | `nurl.native` | 15.827 | 1.0003 |
| `sieve` | native, default flags: NURL / C / Rust | `c.native` | 17.681 | 1.0053 |
| `sieve` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 15.807 | 1.0070 |
| `sieve` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 17.681 | 1.0330 |
| `sieve` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 50.555 | 1.0300 |
| `sieve` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 27.339 | 1.1254 |
| `sieve` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 30.768 | 1.6431 |
| `sieve` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 27.339 | 1.9623 |
| `sieve` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 33.925 | 1.5350 |
| `sieve` | all thirteen cells | `rust.native.march-native` | 15.807 | 1.0070 |
| `fib` | native, default flags: NURL / C / Rust | `nurl.native` | 18.169 | 1.0175 |
| `fib` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 18.334 | 1.0062 |
| `fib` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 18.232 | 1.0139 |
| `fib` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 49.429 | 1.1238 |
| `fib` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 26.146 | 1.0330 |
| `fib` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 26.146 | 2.1246 |
| `fib` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 28.210 | 1.7522 |
| `fib` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 27.010 | 2.2140 |
| `fib` | all thirteen cells | `nurl.native` | 18.169 | 1.0035 |
| `collatz` | native, default flags: NURL / C / Rust | `nurl.native` | 8.450 | 1.0185 |
| `collatz` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 8.416 | 1.0232 |
| `collatz` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 8.537 | 1.0081 |
| `collatz` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 29.830 | 1.0483 |
| `collatz` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 16.887 | 1.1263 |
| `collatz` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 16.887 | 1.8519 |
| `collatz` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 19.020 | 1.5684 |
| `collatz` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 19.071 | 1.7664 |
| `collatz` | all thirteen cells | `nurl.native.march-native` | 8.416 | 1.0041 |
| `matmul` | native, default flags: NURL / C / Rust | `c.native` | 15.270 | 1.0018 |
| `matmul` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 14.385 | 1.0056 |
| `matmul` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 15.270 | 1.0114 |
| `matmul` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 37.148 | 1.0086 |
| `matmul` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 17.602 | 1.0970 |
| `matmul` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 17.602 | 2.1285 |
| `matmul` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 19.310 | 1.9238 |
| `matmul` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 19.553 | 2.1303 |
| `matmul` | all thirteen cells | `rust.native.march-native` | 14.385 | 1.0056 |
| `json_parse` | native, default flags: NURL / C / Rust | `nurl.native` | 4.043 | 2.2627 |
| `json_parse` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 5.008 | 1.9470 |
| `json_parse` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 4.884 | 1.8734 |
| `json_parse` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 28.961 | 1.4772 |
| `json_parse` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 19.173 | 1.1436 |
| `json_parse` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 22.036 | 1.9414 |
| `json_parse` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 19.173 | 1.5105 |
| `json_parse` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 21.925 | 2.0712 |
| `json_parse` | all thirteen cells | `nurl.native` | 4.043 | 1.2078 |
| `nbody` | native, default flags: NURL / C / Rust | `rust.native` | 22.464 | 1.0543 |
| `nbody` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 24.118 | 1.0000 |
| `nbody` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 22.464 | 1.0507 |
| `nbody` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 40.347 | 1.1128 |
| `nbody` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 27.400 | 1.0426 |
| `nbody` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 27.400 | 1.7225 |
| `nbody` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 28.567 | 1.4123 |
| `nbody` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 28.814 | 1.5581 |
| `nbody` | all thirteen cells | `rust.native` | 22.464 | 1.0507 |
| `safe_record_array` | native, default flags: NURL / C / Rust | `c.native` | 55.634 | 1.0819 |
| `safe_record_array` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 57.223 | 1.0501 |
| `safe_record_array` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 55.634 | 1.0677 |
| `safe_record_array` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 95.420 | 1.0861 |
| `safe_record_array` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 79.143 | 1.0147 |
| `safe_record_array` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 80.303 | 1.3245 |
| `safe_record_array` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 79.143 | 1.2057 |
| `safe_record_array` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 81.849 | 1.2661 |
| `safe_record_array` | all thirteen cells | `c.native` | 55.634 | 1.0286 |
| `payload_state_machine` | native, default flags: NURL / C / Rust | `rust.native` | 61.985 | 1.0019 |
| `payload_state_machine` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 61.978 | 1.0069 |
| `payload_state_machine` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 61.985 | 1.0019 |
| `payload_state_machine` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 114.390 | 1.0163 |
| `payload_state_machine` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 95.991 | 1.0280 |
| `payload_state_machine` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 156.889 | 1.1732 |
| `payload_state_machine` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 95.991 | 1.1917 |
| `payload_state_machine` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 98.681 | 1.1780 |
| `payload_state_machine` | all thirteen cells | `rust.native.march-native` | 61.978 | 1.0001 |
| `captured_closure_queue` | native, default flags: NURL / C / Rust | `c.native` | 91.151 | 1.0367 |
| `captured_closure_queue` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 87.690 | 1.0899 |
| `captured_closure_queue` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 91.151 | 1.0364 |
| `captured_closure_queue` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 189.594 | 1.0578 |
| `captured_closure_queue` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 172.573 | 1.0522 |
| `captured_closure_queue` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 181.576 | 1.1045 |
| `captured_closure_queue` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 172.573 | 1.0986 |
| `captured_closure_queue` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 183.428 | 1.1303 |
| `captured_closure_queue` | all thirteen cells | `c.native.march-native` | 87.690 | 1.0395 |
| `dynamic_method_mix` | native, default flags: NURL / C / Rust | `nurl.native` | 99.944 | 1.0078 |
| `dynamic_method_mix` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 97.541 | 1.0350 |
| `dynamic_method_mix` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 99.617 | 1.0111 |
| `dynamic_method_mix` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 182.597 | 1.0659 |
| `dynamic_method_mix` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 198.565 | 1.0180 |
| `dynamic_method_mix` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 198.565 | 1.0311 |
| `dynamic_method_mix` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 182.597 | 1.1071 |
| `dynamic_method_mix` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 194.632 | 1.0696 |
| `dynamic_method_mix` | all thirteen cells | `c.native.march-native` | 97.541 | 1.0213 |
| `csv_table_pipeline` | native, default flags: NURL / C / Rust | `nurl.native` | 85.272 | 1.0041 |
| `csv_table_pipeline` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 84.231 | 1.0002 |
| `csv_table_pipeline` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 84.934 | 1.0081 |
| `csv_table_pipeline` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 186.895 | 1.0202 |
| `csv_table_pipeline` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 157.863 | 1.0410 |
| `csv_table_pipeline` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 176.294 | 1.1608 |
| `csv_table_pipeline` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 164.338 | 1.1602 |
| `csv_table_pipeline` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 157.863 | 1.1839 |
| `csv_table_pipeline` | all thirteen cells | `rust.native.march-native` | 84.231 | 1.0002 |
| `chacha20` | native, default flags: NURL / C / Rust | `nurl.native` | 6.870 | 5.3855 |
| `chacha20` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 7.392 | 4.1853 |
| `chacha20` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 13.276 | 2.7871 |
| `chacha20` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 75.969 | 1.1052 |
| `chacha20` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 48.134 | 1.2723 |
| `chacha20` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 48.134 | 1.7740 |
| `chacha20` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 63.954 | 1.1879 |
| `chacha20` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 61.242 | 1.3710 |
| `chacha20` | all thirteen cells | `nurl.native` | 6.870 | 1.0759 |
| `poly1305` | native, default flags: NURL / C / Rust | `nurl.native` | 9.978 | 1.7741 |
| `poly1305` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 9.191 | 1.9546 |
| `poly1305` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 17.703 | 1.0148 |
| `poly1305` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 111.664 | 1.0948 |
| `poly1305` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 54.086 | 1.0204 |
| `poly1305` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 56.979 | 2.1456 |
| `poly1305` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 55.188 | 2.0233 |
| `poly1305` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 54.086 | 2.5972 |
| `poly1305` | all thirteen cells | `nurl.native.march-native` | 9.191 | 1.0857 |
| `blake2b` | native, default flags: NURL / C / Rust | `nurl.native` | 35.869 | 1.5719 |
| `blake2b` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 36.560 | 1.4617 |
| `blake2b` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 35.979 | 1.5671 |
| `blake2b` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 73.712 | 1.2176 |
| `blake2b` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 51.031 | 1.4981 |
| `blake2b` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 51.031 | 1.4445 |
| `blake2b` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 76.447 | 1.1740 |
| `blake2b` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 97.087 | 1.0915 |
| `blake2b` | all thirteen cells | `nurl.native` | 35.869 | 1.0031 |
| `sha512` | native, default flags: NURL / C / Rust | `nurl.native` | 46.095 | 1.0529 |
| `sha512` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 39.991 | 1.0230 |
| `sha512` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 45.427 | 1.0683 |
| `sha512` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 94.269 | 1.0225 |
| `sha512` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 70.384 | 1.0422 |
| `sha512` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 73.353 | 1.3141 |
| `sha512` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 75.306 | 1.2518 |
| `sha512` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 70.384 | 1.4272 |
| `sha512` | all thirteen cells | `nurl.native.march-native` | 39.991 | 1.0230 |
| `x25519` | native, default flags: NURL / C / Rust | `nurl.native` | 18.993 | 1.7044 |
| `x25519` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 20.230 | 1.5501 |
| `x25519` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 24.071 | 1.3448 |
| `x25519` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 172.502 | 1.2936 |
| `x25519` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 88.683 | 1.0117 |
| `x25519` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 100.158 | 1.7223 |
| `x25519` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 88.683 | 2.5162 |
| `x25519` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 89.721 | 3.2120 |
| `x25519` | all thirteen cells | `nurl.native` | 18.993 | 1.0651 |

## Per benchmark

Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak
RSS: median over the timed runs; floor: median wall of the same cell built from the
empty program, measured in the same rounds.

### `lcg`

20M-step 64-bit LCG + xorshift. Part 12 (`amd-avx512ifma-vaes-sha-adx`). Output: `-7585129161289236796`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 27.346 | 27.277 | 28.227 | 1.0000 | 27.295 | 1544 | 0.580 |
| `nurl.native.dispatch-off` | ok | 5 | 27.512 | 27.389 | 28.173 | 1.0061 | 27.429 | 1544 | 0.530 |
| `nurl.native.march-native` | ok | 5 | 27.363 | 27.214 | 27.567 | 1.0006 | 27.295 | 1548 | 0.549 |
| `c.native` | ok | 5 | 27.438 | 27.341 | 28.133 | 1.0034 | 27.383 | 1700 | 0.605 |
| `c.native.march-native` | ok | 5 | 27.528 | 27.449 | 28.383 | 1.0067 | 27.458 | 1696 | 0.610 |
| `rust.native` | ok | 5 | 27.741 | 27.544 | 30.200 | 1.0145 | 27.660 | 2148 | 0.823 |
| `rust.native.march-native` | ok | 5 | 27.615 | 27.471 | 28.580 | 1.0099 | 27.561 | 2128 | 0.803 |
| `nurl.wasm.wasmtime` | ok | 5 | 46.304 | 45.543 | 47.799 | 1.6933 | 63.514 | 39908 | 18.039 |
| `nurl.wasm.nwasm` | ok | 5 | 30.225 | 30.082 | 31.675 | 1.1053 | 30.151 | 3920 | 2.259 |
| `c.wasm.wasmtime` | ok | 5 | 44.113 | 43.150 | 46.988 | 1.6132 | 52.437 | 40296 | 4.349 |
| `c.wasm.nwasm` | ok | 5 | 32.254 | 32.055 | 32.639 | 1.1795 | 32.007 | 5860 | 1.386 |
| `rust.wasm.wasmtime` | ok | 5 | 47.840 | 46.612 | 48.058 | 1.7495 | 89.268 | 43784 | 18.781 |
| `rust.wasm.nwasm` | ok | 5 | 32.160 | 31.873 | 32.278 | 1.1760 | 32.062 | 6432 | 2.818 |

### `packet_classifier`

25M unpredictable branches. Part 15 (`amd-avx2-vaes-sha-adx`). Output: `4205972061`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 62.632 | 62.535 | 63.254 | 1.0783 | 62.511 | 1544 | 0.833 |
| `nurl.native.dispatch-off` | ok | 5 | 62.597 | 62.518 | 63.080 | 1.0777 | 62.459 | 1544 | 0.759 |
| `nurl.native.march-native` | ok | 5 | 62.622 | 62.581 | 62.830 | 1.0782 | 62.523 | 1544 | 0.775 |
| `c.native` | ok | 5 | 62.741 | 62.607 | 62.761 | 1.0802 | 62.568 | 1688 | 0.847 |
| `c.native.march-native` | ok | 5 | 62.764 | 62.677 | 63.185 | 1.0806 | 62.620 | 1712 | 0.836 |
| `rust.native` | ok | 5 | 62.829 | 62.764 | 63.339 | 1.0817 | 62.697 | 2164 | 1.048 |
| `rust.native.march-native` | ok | 5 | 62.813 | 62.745 | 63.666 | 1.0815 | 62.683 | 2040 | 1.048 |
| `nurl.wasm.wasmtime` | ok | 5 | 89.454 | 88.437 | 92.849 | 1.5401 | 119.064 | 41276 | 30.016 |
| `nurl.wasm.nwasm` | ok | 5 | 58.082 | 57.785 | 59.919 | 1.0000 | 57.963 | 3984 | 2.757 |
| `c.wasm.wasmtime` | ok | 5 | 85.251 | 84.719 | 85.629 | 1.4678 | 103.495 | 42752 | 5.600 |
| `c.wasm.nwasm` | ok | 5 | 60.954 | 60.512 | 62.169 | 1.0494 | 60.832 | 5884 | 2.040 |
| `rust.wasm.wasmtime` | ok | 5 | 93.074 | 91.571 | 93.369 | 1.6025 | 167.551 | 43864 | 33.206 |
| `rust.wasm.nwasm` | ok | 5 | 61.222 | 60.755 | 61.796 | 1.0540 | 60.950 | 6432 | 3.562 |

### `ring_write`

20M ring-buffer stores. Part 19 (`amd-avx2-vaes-sha-adx`). Output: `8299504528805184357`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 41.247 | 41.148 | 41.871 | 1.0575 | 41.148 | 1548 | 0.703 |
| `nurl.native.dispatch-off` | ok | 5 | 41.247 | 41.203 | 41.603 | 1.0575 | 41.171 | 1548 | 0.710 |
| `nurl.native.march-native` | ok | 5 | 39.003 | 38.912 | 40.036 | 1.0000 | 38.923 | 1548 | 0.699 |
| `c.native` | ok | 5 | 41.327 | 41.262 | 41.595 | 1.0596 | 41.250 | 1700 | 0.751 |
| `c.native.march-native` | ok | 5 | 39.421 | 38.956 | 39.523 | 1.0107 | 39.322 | 1768 | 0.754 |
| `rust.native` | ok | 5 | 41.654 | 41.412 | 42.334 | 1.0679 | 41.565 | 2168 | 0.924 |
| `rust.native.march-native` | ok | 5 | 39.218 | 39.128 | 39.606 | 1.0055 | 39.131 | 2144 | 0.950 |
| `nurl.wasm.wasmtime` | ok | 5 | 82.291 | 80.551 | 83.187 | 2.1098 | 112.497 | 40844 | 29.020 |
| `nurl.wasm.nwasm` | ok | 5 | 49.749 | 48.947 | 50.065 | 1.2755 | 49.647 | 4108 | 2.607 |
| `c.wasm.wasmtime` | ok | 5 | 76.866 | 75.612 | 78.494 | 1.9708 | 93.587 | 43616 | 5.572 |
| `c.wasm.nwasm` | ok | 5 | 51.593 | 51.500 | 51.965 | 1.3228 | 51.486 | 5872 | 1.976 |
| `rust.wasm.wasmtime` | ok | 5 | 84.103 | 83.072 | 86.702 | 2.1563 | 161.855 | 40976 | 31.883 |
| `rust.wasm.nwasm` | ok | 5 | 51.984 | 51.920 | 53.004 | 1.3328 | 51.864 | 6432 | 4.085 |

### `histogram_bins`

20M binned increments. Part 10 (`amd-avx2-vaes-sha-adx`). Output: `1215643728`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 38.596 | 38.513 | 39.155 | 1.0048 | 38.516 | 1548 | 0.704 |
| `nurl.native.dispatch-off` | ok | 5 | 38.623 | 38.601 | 39.269 | 1.0055 | 38.542 | 1548 | 0.704 |
| `nurl.native.march-native` | ok | 5 | 38.430 | 38.369 | 38.735 | 1.0005 | 38.338 | 1548 | 0.699 |
| `c.native` | ok | 5 | 38.851 | 38.626 | 39.151 | 1.0115 | 38.769 | 1692 | 0.743 |
| `c.native.march-native` | ok | 5 | 38.464 | 38.191 | 38.804 | 1.0014 | 38.353 | 1796 | 0.741 |
| `rust.native` | ok | 5 | 40.704 | 40.416 | 41.118 | 1.0597 | 40.602 | 2168 | 0.954 |
| `rust.native.march-native` | ok | 5 | 38.409 | 38.304 | 39.039 | 1.0000 | 38.331 | 2044 | 0.939 |
| `nurl.wasm.wasmtime` | ok | 5 | 80.712 | 80.114 | 82.126 | 2.1013 | 111.903 | 41360 | 29.109 |
| `nurl.wasm.nwasm` | ok | 5 | 46.129 | 44.296 | 46.370 | 1.2010 | 45.673 | 4000 | 3.213 |
| `c.wasm.wasmtime` | ok | 5 | 73.178 | 71.347 | 73.757 | 1.9052 | 90.876 | 43676 | 7.173 |
| `c.wasm.nwasm` | ok | 5 | 48.673 | 48.413 | 51.347 | 1.2672 | 48.563 | 5820 | 1.972 |
| `rust.wasm.wasmtime` | ok | 5 | 81.946 | 81.497 | 82.509 | 2.1335 | 159.497 | 40792 | 34.699 |
| `rust.wasm.nwasm` | ok | 5 | 52.242 | 50.974 | 53.505 | 1.3601 | 52.093 | 6352 | 4.343 |

### `prefix_scan`

1M 16-wide prefix scans. Part 18 (`amd-avx2-vaes-sha-adx`). Output: `492982549`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 20.831 | 20.809 | 21.313 | 1.5311 | 20.763 | 1548 | 0.839 |
| `nurl.native.dispatch-off` | ok | 5 | 21.025 | 20.870 | 21.285 | 1.5454 | 20.938 | 1548 | 0.767 |
| `nurl.native.march-native` | ok | 5 | 20.799 | 20.738 | 21.433 | 1.5287 | 20.718 | 1548 | 0.736 |
| `c.native` | ok | 5 | 20.859 | 20.774 | 21.044 | 1.5332 | 20.773 | 1808 | 0.765 |
| `c.native.march-native` | ok | 5 | 21.052 | 20.821 | 21.292 | 1.5473 | 20.976 | 1708 | 0.805 |
| `rust.native` | ok | 5 | 21.286 | 20.935 | 21.958 | 1.5646 | 21.187 | 2156 | 1.162 |
| `rust.native.march-native` | ok | 5 | 21.132 | 21.078 | 21.419 | 1.5533 | 21.028 | 2224 | 1.120 |
| `nurl.wasm.wasmtime` | ok | 5 | 44.544 | 38.581 | 46.573 | 3.2741 | 72.896 | 43448 | 29.845 |
| `nurl.wasm.nwasm` | ok | 5 | 13.605 | 11.917 | 14.594 | 1.0000 | 13.540 | 2992 | 3.221 |
| `c.wasm.wasmtime` | ok | 5 | 37.759 | 35.283 | 39.285 | 2.7754 | 56.166 | 42792 | 5.203 |
| `c.wasm.nwasm` | ok | 5 | 19.908 | 16.551 | 20.872 | 1.4633 | 19.497 | 5120 | 2.390 |
| `rust.wasm.wasmtime` | ok | 5 | 44.060 | 42.797 | 50.056 | 3.2385 | 120.273 | 39728 | 33.956 |
| `rust.wasm.nwasm` | ok | 5 | 16.019 | 15.392 | 16.348 | 1.1775 | 15.859 | 5248 | 4.566 |

### `binary_search`

5M lower-bound searches. Part 0 (`amd-avx2-vaes-sha-adx`). Output: `805907445`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 35.314 | 35.100 | 37.562 | 1.1094 | 35.236 | 1548 | 0.723 |
| `nurl.native.dispatch-off` | ok | 5 | 35.177 | 35.122 | 37.806 | 1.1051 | 35.104 | 1548 | 0.706 |
| `nurl.native.march-native` | ok | 5 | 31.832 | 30.999 | 32.515 | 1.0000 | 31.754 | 1548 | 0.686 |
| `c.native` | ok | 5 | 35.275 | 35.152 | 35.584 | 1.1082 | 35.203 | 1800 | 0.795 |
| `c.native.march-native` | ok | 5 | 39.156 | 38.419 | 42.685 | 1.2301 | 39.088 | 1708 | 0.762 |
| `rust.native` | ok | 5 | 44.270 | 43.927 | 45.878 | 1.3907 | 44.191 | 2172 | 1.131 |
| `rust.native.march-native` | ok | 5 | 40.551 | 39.474 | 41.925 | 1.2739 | 40.472 | 2132 | 0.970 |
| `nurl.wasm.wasmtime` | ok | 5 | 94.802 | 91.571 | 102.941 | 2.9782 | 126.273 | 43668 | 28.230 |
| `nurl.wasm.nwasm` | ok | 5 | 58.851 | 54.340 | 65.373 | 1.8488 | 58.693 | 4040 | 3.261 |
| `c.wasm.wasmtime` | ok | 5 | 91.863 | 88.664 | 93.720 | 2.8859 | 109.589 | 40560 | 5.689 |
| `c.wasm.nwasm` | ok | 5 | 58.131 | 57.273 | 62.477 | 1.8262 | 58.029 | 5896 | 2.164 |
| `rust.wasm.wasmtime` | ok | 5 | 98.732 | 96.385 | 107.131 | 3.1017 | 174.800 | 44436 | 31.896 |
| `rust.wasm.nwasm` | ok | 5 | 61.461 | 60.665 | 68.406 | 1.9308 | 61.326 | 6432 | 4.148 |

### `sort_window`

2M 8-element bubble sorts. Part 23 (`amd-avx512ifma-vaes-sha-adx`). Output: `2815490238`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 20.184 | 20.133 | 20.736 | 1.0000 | 20.116 | 1548 | 0.664 |
| `nurl.native.dispatch-off` | ok | 5 | 20.233 | 20.189 | 20.675 | 1.0024 | 20.154 | 1548 | 0.672 |
| `nurl.native.march-native` | ok | 5 | 20.530 | 20.240 | 20.816 | 1.0171 | 20.324 | 1548 | 0.708 |
| `c.native` | ok | 5 | 39.062 | 38.474 | 40.014 | 1.9353 | 38.993 | 1816 | 0.729 |
| `c.native.march-native` | ok | 5 | 43.696 | 42.850 | 44.357 | 2.1649 | 43.619 | 1824 | 0.761 |
| `rust.native` | ok | 5 | 20.513 | 20.143 | 21.314 | 1.0163 | 20.423 | 2144 | 1.005 |
| `rust.native.march-native` | ok | 5 | 20.227 | 20.081 | 20.560 | 1.0021 | 20.144 | 2064 | 0.916 |
| `nurl.wasm.wasmtime` | ok | 5 | 51.313 | 48.867 | 61.214 | 2.5422 | 70.093 | 41032 | 21.113 |
| `nurl.wasm.nwasm` | ok | 5 | 32.856 | 26.272 | 34.656 | 1.6278 | 32.164 | 4052 | 2.204 |
| `c.wasm.wasmtime` | ok | 5 | 40.831 | 38.866 | 43.375 | 2.0229 | 50.090 | 39584 | 4.990 |
| `c.wasm.nwasm` | ok | 5 | 25.386 | 24.798 | 28.521 | 1.2577 | 25.272 | 5828 | 1.640 |
| `rust.wasm.wasmtime` | ok | 5 | 42.926 | 42.567 | 46.242 | 2.1267 | 88.597 | 39492 | 21.521 |
| `rust.wasm.nwasm` | ok | 5 | 25.010 | 24.639 | 29.271 | 1.2391 | 24.842 | 6412 | 2.863 |

### `bloom_filter`

4M Bloom-filter queries. Part 2 (`amd-avx512ifma-vaes-sha-adx`). Output: `2351703`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 12.739 | 12.709 | 13.446 | 1.0136 | 12.675 | 1548 | 0.749 |
| `nurl.native.dispatch-off` | ok | 5 | 13.247 | 12.932 | 13.648 | 1.0540 | 13.152 | 1548 | 0.579 |
| `nurl.native.march-native` | ok | 5 | 13.171 | 12.701 | 14.596 | 1.0479 | 13.104 | 1548 | 0.576 |
| `c.native` | ok | 5 | 15.259 | 15.187 | 15.375 | 1.2141 | 15.193 | 1700 | 0.609 |
| `c.native.march-native` | ok | 5 | 13.288 | 12.672 | 13.909 | 1.0572 | 13.191 | 1688 | 0.627 |
| `rust.native` | ok | 5 | 15.589 | 15.431 | 16.003 | 1.2403 | 15.495 | 2136 | 0.768 |
| `rust.native.march-native` | ok | 5 | 12.569 | 12.354 | 12.991 | 1.0000 | 12.482 | 2156 | 0.802 |
| `nurl.wasm.wasmtime` | ok | 5 | 42.088 | 38.587 | 51.455 | 3.3487 | 66.803 | 40264 | 23.799 |
| `nurl.wasm.nwasm` | ok | 5 | 16.524 | 15.715 | 17.133 | 1.3147 | 15.875 | 3064 | 2.777 |
| `c.wasm.wasmtime` | ok | 5 | 36.406 | 34.996 | 42.256 | 2.8966 | 49.801 | 39356 | 5.035 |
| `c.wasm.nwasm` | ok | 5 | 23.983 | 17.124 | 25.923 | 1.9082 | 23.893 | 5100 | 1.506 |
| `rust.wasm.wasmtime` | ok | 5 | 39.804 | 39.016 | 45.983 | 3.1669 | 98.246 | 42664 | 25.430 |
| `rust.wasm.nwasm` | ok | 5 | 23.603 | 17.812 | 23.799 | 1.8779 | 23.542 | 5276 | 2.891 |

### `hash_join`

5M hash-table probes. Part 9 (`amd-avx512ifma-vaes-sha-adx`). Output: `6152419568754618368`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 15.827 | 15.730 | 17.292 | 1.0000 | 15.765 | 1556 | 0.585 |
| `nurl.native.dispatch-off` | ok | 5 | 15.832 | 15.701 | 16.482 | 1.0003 | 15.756 | 1556 | 0.633 |
| `nurl.native.march-native` | ok | 5 | 19.590 | 19.017 | 21.023 | 1.2377 | 19.529 | 1552 | 0.615 |
| `c.native` | ok | 5 | 18.663 | 18.421 | 19.054 | 1.1792 | 18.603 | 1820 | 0.661 |
| `c.native.march-native` | ok | 5 | 18.985 | 18.653 | 19.842 | 1.1996 | 18.896 | 1712 | 0.647 |
| `rust.native` | ok | 5 | 18.919 | 18.654 | 19.842 | 1.1954 | 18.851 | 2232 | 0.876 |
| `rust.native.march-native` | ok | 5 | 18.967 | 18.722 | 19.606 | 1.1984 | 18.900 | 2180 | 0.851 |
| `nurl.wasm.wasmtime` | ok | 5 | 49.927 | 48.153 | 51.313 | 3.1546 | 70.103 | 41344 | 20.049 |
| `nurl.wasm.nwasm` | ok | 5 | 30.426 | 30.267 | 38.492 | 1.9224 | 30.332 | 4264 | 2.263 |
| `c.wasm.wasmtime` | ok | 5 | 44.890 | 44.232 | 51.704 | 2.8363 | 58.690 | 43268 | 5.372 |
| `c.wasm.nwasm` | ok | 5 | 31.847 | 31.685 | 33.075 | 2.0122 | 31.759 | 5884 | 1.493 |
| `rust.wasm.wasmtime` | ok | 5 | 49.362 | 48.503 | 53.441 | 3.1189 | 95.307 | 40648 | 20.039 |
| `rust.wasm.nwasm` | ok | 5 | 37.550 | 31.390 | 38.153 | 2.3726 | 37.474 | 6560 | 2.605 |

### `sieve`

Sieve of Eratosthenes to 10M. Part 22 (`amd-avx512ifma-vaes-sha-adx`). Output: `664579`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 17.775 | 17.395 | 20.207 | 1.1245 | 17.713 | 11276 | 0.602 |
| `nurl.native.dispatch-off` | ok | 5 | 18.629 | 18.107 | 19.062 | 1.1786 | 18.537 | 11276 | 0.578 |
| `nurl.native.march-native` | ok | 5 | 16.301 | 15.475 | 18.015 | 1.0313 | 16.233 | 11276 | 0.580 |
| `c.native` | ok | 5 | 17.681 | 17.417 | 17.905 | 1.1186 | 17.609 | 11520 | 0.628 |
| `c.native.march-native` | ok | 5 | 15.918 | 14.938 | 16.472 | 1.0070 | 15.819 | 11536 | 0.744 |
| `rust.native` | ok | 5 | 18.264 | 18.006 | 19.795 | 1.1554 | 18.166 | 11888 | 0.793 |
| `rust.native.march-native` | ok | 5 | 15.807 | 15.049 | 16.524 | 1.0000 | 15.728 | 11836 | 0.872 |
| `nurl.wasm.wasmtime` | ok | 5 | 50.555 | 49.610 | 58.374 | 3.1983 | 72.571 | 53244 | 24.185 |
| `nurl.wasm.nwasm` | ok | 5 | 30.768 | 24.231 | 32.272 | 1.9465 | 30.211 | 13568 | 2.585 |
| `c.wasm.wasmtime` | ok | 5 | 53.648 | 45.763 | 60.336 | 3.3940 | 67.010 | 49260 | 4.603 |
| `c.wasm.nwasm` | ok | 5 | 27.339 | 26.533 | 32.227 | 1.7296 | 27.258 | 15624 | 1.562 |
| `rust.wasm.wasmtime` | ok | 5 | 52.074 | 49.526 | 61.803 | 3.2944 | 110.116 | 48968 | 25.350 |
| `rust.wasm.nwasm` | ok | 5 | 33.925 | 26.829 | 34.646 | 2.1462 | 32.789 | 16208 | 2.836 |

### `fib`

Recursive fib(35). Part 8 (`intel-avx512ifma-vaes-sha-adx`). Output: `9227465`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 18.169 | 18.140 | 18.764 | 1.0000 | 18.113 | 1544 | 0.594 |
| `nurl.native.dispatch-off` | ok | 5 | 18.232 | 18.205 | 18.609 | 1.0035 | 18.167 | 1544 | 0.556 |
| `nurl.native.march-native` | ok | 5 | 18.448 | 18.145 | 19.004 | 1.0154 | 18.367 | 1544 | 0.589 |
| `c.native` | ok | 5 | 20.241 | 20.158 | 20.294 | 1.1140 | 20.180 | 1800 | 0.545 |
| `c.native.march-native` | ok | 5 | 20.413 | 20.306 | 20.745 | 1.1235 | 20.343 | 1716 | 0.688 |
| `rust.native` | ok | 5 | 18.486 | 18.276 | 19.045 | 1.0175 | 18.432 | 2112 | 0.689 |
| `rust.native.march-native` | ok | 5 | 18.334 | 18.174 | 18.883 | 1.0091 | 18.259 | 2160 | 0.777 |
| `nurl.wasm.wasmtime` | ok | 5 | 55.550 | 50.830 | 61.872 | 3.0575 | 75.226 | 43292 | 19.784 |
| `nurl.wasm.nwasm` | ok | 5 | 26.146 | 25.473 | 38.621 | 1.4391 | 25.738 | 3956 | 1.806 |
| `c.wasm.wasmtime` | ok | 5 | 49.429 | 48.406 | 54.837 | 2.7205 | 61.705 | 39788 | 3.831 |
| `c.wasm.nwasm` | ok | 5 | 28.210 | 27.988 | 37.373 | 1.5527 | 28.082 | 5888 | 1.633 |
| `rust.wasm.wasmtime` | ok | 5 | 59.800 | 54.045 | 62.113 | 3.2914 | 112.001 | 40580 | 22.201 |
| `rust.wasm.nwasm` | ok | 5 | 27.010 | 26.571 | 35.538 | 1.4866 | 26.937 | 6408 | 2.353 |

### `collatz`

Longest Collatz chain below 100k. Part 5 (`amd-avx512ifma-vaes-sha-adx`). Output: `350`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 8.450 | 8.302 | 9.051 | 1.0041 | 8.395 | 1544 | 0.590 |
| `nurl.native.dispatch-off` | ok | 5 | 8.537 | 8.321 | 8.843 | 1.0144 | 8.450 | 1544 | 0.595 |
| `nurl.native.march-native` | ok | 5 | 8.416 | 8.352 | 9.090 | 1.0000 | 8.367 | 1548 | 0.565 |
| `c.native` | ok | 5 | 8.607 | 8.501 | 8.769 | 1.0227 | 8.538 | 1696 | 0.600 |
| `c.native.march-native` | ok | 5 | 8.611 | 8.386 | 9.179 | 1.0232 | 8.561 | 1804 | 0.579 |
| `rust.native` | ok | 5 | 9.139 | 8.515 | 9.172 | 1.0858 | 8.915 | 2012 | 0.776 |
| `rust.native.march-native` | ok | 5 | 8.927 | 8.506 | 9.640 | 1.0607 | 8.855 | 2156 | 0.901 |
| `nurl.wasm.wasmtime` | ok | 5 | 31.272 | 30.982 | 34.178 | 3.7158 | 49.701 | 40420 | 19.142 |
| `nurl.wasm.nwasm` | ok | 5 | 16.887 | 15.797 | 18.832 | 2.0065 | 16.789 | 3012 | 2.263 |
| `c.wasm.wasmtime` | ok | 5 | 29.830 | 28.666 | 30.650 | 3.5444 | 39.161 | 42932 | 4.339 |
| `c.wasm.nwasm` | ok | 5 | 19.020 | 17.725 | 19.657 | 2.2600 | 18.219 | 5316 | 1.532 |
| `rust.wasm.wasmtime` | ok | 5 | 33.687 | 31.802 | 36.592 | 4.0028 | 73.980 | 42740 | 19.515 |
| `rust.wasm.nwasm` | ok | 5 | 19.071 | 18.369 | 19.156 | 2.2661 | 18.994 | 6372 | 2.534 |

### `matmul`

256x256 integer matrix product. Part 13 (`intel-avx512ifma-vaes-sha-adx`). Output: `393199`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 15.297 | 14.720 | 15.420 | 1.0634 | 15.242 | 2956 | 0.598 |
| `nurl.native.dispatch-off` | ok | 5 | 15.749 | 14.967 | 16.355 | 1.0948 | 15.567 | 2956 | 0.603 |
| `nurl.native.march-native` | ok | 5 | 14.466 | 13.733 | 14.737 | 1.0056 | 14.414 | 2960 | 0.516 |
| `c.native` | ok | 5 | 15.270 | 15.026 | 15.704 | 1.0615 | 15.223 | 3328 | 0.471 |
| `c.native.march-native` | ok | 5 | 14.554 | 14.298 | 14.778 | 1.0117 | 14.481 | 3352 | 0.485 |
| `rust.native` | ok | 5 | 15.444 | 15.273 | 15.608 | 1.0736 | 15.353 | 3660 | 0.728 |
| `rust.native.march-native` | ok | 5 | 14.385 | 14.180 | 15.371 | 1.0000 | 14.325 | 3660 | 0.628 |
| `nurl.wasm.wasmtime` | ok | 5 | 37.466 | 35.033 | 39.993 | 2.6045 | 59.467 | 44708 | 22.209 |
| `nurl.wasm.nwasm` | ok | 5 | 17.602 | 17.012 | 18.921 | 1.2236 | 17.449 | 4568 | 2.016 |
| `c.wasm.wasmtime` | ok | 5 | 37.148 | 31.605 | 37.693 | 2.5824 | 51.064 | 43620 | 4.880 |
| `c.wasm.nwasm` | ok | 5 | 19.310 | 19.013 | 27.035 | 1.3423 | 19.229 | 6624 | 1.257 |
| `rust.wasm.wasmtime` | ok | 5 | 41.653 | 40.878 | 44.394 | 2.8955 | 90.312 | 40920 | 24.630 |
| `rust.wasm.nwasm` | ok | 5 | 19.553 | 19.068 | 22.664 | 1.3592 | 19.477 | 7196 | 2.441 |

### `json_parse`

20 parses of a 64 KB document. Part 11 (`amd-avx512ifma-vaes-sha-adx`). Output: `20`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 4.043 | 4.039 | 5.510 | 1.0000 | 3.980 | 2212 | 0.683 |
| `nurl.native.dispatch-off` | ok | 5 | 4.884 | 4.150 | 5.145 | 1.2078 | 4.781 | 2212 | 0.604 |
| `nurl.native.march-native` | ok | 5 | 5.008 | 4.006 | 5.660 | 1.2384 | 4.936 | 2212 | 0.606 |
| `c.native` | ok | 5 | 9.149 | 8.546 | 9.834 | 2.2627 | 9.027 | 2208 | 0.660 |
| `c.native.march-native` | ok | 5 | 9.750 | 8.660 | 9.979 | 2.4112 | 9.673 | 2216 | 0.633 |
| `rust.native` | ok | 5 | 13.750 | 12.864 | 14.987 | 3.4006 | 13.653 | 2784 | 0.939 |
| `rust.native.march-native` | ok | 5 | 12.760 | 12.531 | 13.603 | 3.1558 | 12.667 | 2784 | 0.836 |
| `nurl.wasm.wasmtime` | ok | 5 | 42.781 | 41.458 | 46.789 | 10.5801 | 91.613 | 43420 | 25.163 |
| `nurl.wasm.nwasm` | ok | 5 | 22.036 | 19.835 | 29.496 | 5.4498 | 20.381 | 4972 | 2.183 |
| `c.wasm.wasmtime` | ok | 5 | 28.961 | 27.234 | 33.206 | 7.1623 | 60.151 | 40940 | 4.699 |
| `c.wasm.nwasm` | ok | 5 | 19.173 | 16.095 | 22.071 | 4.7416 | 19.059 | 6232 | 1.665 |
| `rust.wasm.wasmtime` | ok | 5 | 45.411 | 44.285 | 47.537 | 11.2306 | 126.981 | 40572 | 25.202 |
| `rust.wasm.nwasm` | ok | 5 | 21.925 | 21.678 | 29.268 | 5.4223 | 21.679 | 6932 | 3.079 |

### `nbody`

500k n-body integration steps. Part 14 (`amd-avx512ifma-vaes-sha-adx`). Output: `4595260366167553674`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 23.685 | 23.457 | 25.172 | 1.0543 | 23.630 | 1548 | 0.615 |
| `nurl.native.dispatch-off` | ok | 5 | 23.602 | 23.498 | 24.031 | 1.0507 | 23.548 | 1548 | 0.544 |
| `nurl.native.march-native` | ok | 5 | 24.119 | 24.051 | 24.312 | 1.0736 | 24.069 | 1552 | 0.526 |
| `c.native` | ok | 5 | 25.679 | 25.582 | 25.713 | 1.1431 | 25.626 | 1816 | 0.582 |
| `c.native.march-native` | ok | 5 | 27.764 | 27.480 | 27.910 | 1.2359 | 27.647 | 1840 | 0.601 |
| `rust.native` | ok | 5 | 22.464 | 22.327 | 22.537 | 1.0000 | 22.356 | 2172 | 0.701 |
| `rust.native.march-native` | ok | 5 | 24.118 | 24.009 | 24.456 | 1.0736 | 24.059 | 2284 | 0.776 |
| `nurl.wasm.wasmtime` | ok | 5 | 47.197 | 42.547 | 52.196 | 2.1010 | 64.648 | 43628 | 17.682 |
| `nurl.wasm.nwasm` | ok | 5 | 27.400 | 26.778 | 39.582 | 1.2197 | 27.311 | 4108 | 2.100 |
| `c.wasm.wasmtime` | ok | 5 | 40.347 | 39.445 | 44.374 | 1.7960 | 49.961 | 39752 | 4.383 |
| `c.wasm.nwasm` | ok | 5 | 28.567 | 28.242 | 30.673 | 1.2717 | 28.443 | 5864 | 1.279 |
| `rust.wasm.wasmtime` | ok | 5 | 44.896 | 42.085 | 48.542 | 1.9986 | 85.203 | 40392 | 19.469 |
| `rust.wasm.nwasm` | ok | 5 | 28.814 | 28.532 | 29.136 | 1.2827 | 28.750 | 6412 | 2.372 |

### `safe_record_array`

10M by-value record updates in a Vec. Part 20 (`intel-avx512ifma-vaes-sha-adx`). Output: `7272179836431339923`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 60.193 | 57.078 | 61.297 | 1.0819 | 60.004 | 1692 | 0.596 |
| `nurl.native.dispatch-off` | ok | 5 | 59.400 | 57.295 | 60.648 | 1.0677 | 59.298 | 1692 | 0.598 |
| `nurl.native.march-native` | ok | 5 | 60.089 | 57.719 | 60.811 | 1.0801 | 60.025 | 1692 | 0.535 |
| `c.native` | ok | 5 | 55.634 | 54.602 | 57.905 | 1.0000 | 55.534 | 1828 | 0.579 |
| `c.native.march-native` | ok | 5 | 57.223 | 54.726 | 59.366 | 1.0286 | 57.085 | 1828 | 0.609 |
| `rust.native` | ok | 5 | 60.926 | 60.425 | 61.901 | 1.0951 | 60.801 | 2236 | 0.710 |
| `rust.native.march-native` | ok | 5 | 61.246 | 58.239 | 62.710 | 1.1009 | 61.168 | 2276 | 0.788 |
| `nurl.wasm.wasmtime` | ok | 5 | 106.361 | 104.002 | 114.267 | 1.9118 | 147.565 | 45764 | 24.724 |
| `nurl.wasm.nwasm` | ok | 5 | 80.303 | 79.273 | 84.424 | 1.4434 | 80.213 | 4364 | 2.996 |
| `c.wasm.wasmtime` | ok | 5 | 95.420 | 91.143 | 99.343 | 1.7151 | 111.713 | 43136 | 4.776 |
| `c.wasm.nwasm` | ok | 5 | 79.143 | 77.888 | 82.516 | 1.4226 | 79.051 | 5984 | 1.521 |
| `rust.wasm.wasmtime` | ok | 5 | 103.633 | 99.164 | 110.711 | 1.8628 | 172.406 | 40992 | 28.492 |
| `rust.wasm.nwasm` | ok | 5 | 81.849 | 78.389 | 86.516 | 1.4712 | 81.715 | 6560 | 2.880 |

### `payload_state_machine`

10M events through an enum/result state machine. Part 16 (`amd-avx512ifma-vaes-sha-adx`). Output: `7410019181044824385`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 64.212 | 63.618 | 64.583 | 1.0361 | 64.080 | 1556 | 0.616 |
| `nurl.native.dispatch-off` | ok | 5 | 63.919 | 63.731 | 64.373 | 1.0313 | 63.818 | 1556 | 0.596 |
| `nurl.native.march-native` | ok | 5 | 62.766 | 62.529 | 63.133 | 1.0127 | 62.665 | 1492 | 0.601 |
| `c.native` | ok | 5 | 62.103 | 62.011 | 62.293 | 1.0020 | 62.017 | 1792 | 0.652 |
| `c.native.march-native` | ok | 5 | 62.407 | 61.503 | 62.760 | 1.0069 | 61.675 | 1700 | 0.629 |
| `rust.native` | ok | 5 | 61.985 | 61.801 | 62.601 | 1.0001 | 61.866 | 2192 | 0.790 |
| `rust.native.march-native` | ok | 5 | 61.978 | 61.901 | 62.749 | 1.0000 | 61.876 | 2168 | 0.829 |
| `nurl.wasm.wasmtime` | ok | 5 | 184.058 | 177.571 | 186.951 | 2.9698 | 214.539 | 41532 | 22.805 |
| `nurl.wasm.nwasm` | ok | 5 | 156.889 | 156.385 | 159.754 | 2.5314 | 156.737 | 4252 | 2.591 |
| `c.wasm.wasmtime` | ok | 5 | 114.390 | 110.589 | 117.018 | 1.8457 | 126.980 | 43732 | 4.741 |
| `c.wasm.nwasm` | ok | 5 | 95.991 | 95.062 | 97.230 | 1.5488 | 95.847 | 5852 | 1.785 |
| `rust.wasm.wasmtime` | ok | 5 | 116.251 | 115.635 | 118.277 | 1.8757 | 176.106 | 41096 | 26.631 |
| `rust.wasm.nwasm` | ok | 5 | 98.681 | 96.148 | 99.556 | 1.5922 | 98.547 | 6428 | 2.778 |

### `captured_closure_queue`

10M calls through a queue of 16 closures. Part 3 (`intel-avx512ifma-vaes-sha-adx`). Output: `1139091110298229923`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 94.501 | 94.335 | 109.230 | 1.0777 | 94.285 | 1568 | 0.680 |
| `nurl.native.dispatch-off` | ok | 5 | 94.469 | 94.285 | 94.802 | 1.0773 | 94.380 | 1568 | 0.681 |
| `nurl.native.march-native` | ok | 5 | 95.576 | 95.006 | 100.652 | 1.0899 | 95.470 | 1568 | 0.648 |
| `c.native` | ok | 5 | 91.151 | 91.045 | 92.910 | 1.0395 | 91.056 | 1712 | 0.710 |
| `c.native.march-native` | ok | 5 | 87.690 | 86.618 | 88.760 | 1.0000 | 87.613 | 1844 | 0.694 |
| `rust.native` | ok | 5 | 104.674 | 103.767 | 105.877 | 1.1937 | 104.529 | 2236 | 0.861 |
| `rust.native.march-native` | ok | 5 | 104.018 | 103.979 | 104.609 | 1.1862 | 103.885 | 2164 | 0.834 |
| `nurl.wasm.wasmtime` | ok | 5 | 200.560 | 199.471 | 214.057 | 2.2871 | 255.028 | 44700 | 27.469 |
| `nurl.wasm.nwasm` | ok | 5 | 181.576 | 178.926 | 191.418 | 2.0707 | 181.210 | 4396 | 2.611 |
| `c.wasm.wasmtime` | ok | 5 | 189.594 | 186.669 | 189.659 | 2.1621 | 214.378 | 44772 | 5.620 |
| `c.wasm.nwasm` | ok | 5 | 172.573 | 171.600 | 176.378 | 1.9680 | 172.404 | 5952 | 1.619 |
| `rust.wasm.wasmtime` | ok | 5 | 207.325 | 204.290 | 208.297 | 2.3643 | 286.378 | 40712 | 30.776 |
| `rust.wasm.nwasm` | ok | 5 | 183.428 | 179.407 | 187.995 | 2.0918 | 183.307 | 6344 | 3.039 |

### `dynamic_method_mix`

10M two-method calls on 64 trait objects. Part 7 (`amd-avx512ifma-vaes-sha-adx`). Output: `1376727108579200197`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 99.944 | 99.454 | 100.227 | 1.0246 | 99.841 | 1568 | 0.613 |
| `nurl.native.dispatch-off` | ok | 5 | 99.617 | 99.390 | 101.149 | 1.0213 | 99.512 | 1568 | 0.596 |
| `nurl.native.march-native` | ok | 5 | 122.393 | 118.225 | 126.233 | 1.2548 | 122.280 | 1568 | 0.612 |
| `c.native` | ok | 5 | 106.953 | 106.743 | 107.385 | 1.0965 | 106.848 | 1828 | 0.659 |
| `c.native.march-native` | ok | 5 | 97.541 | 97.254 | 97.803 | 1.0000 | 97.440 | 1816 | 0.636 |
| `rust.native` | ok | 5 | 100.726 | 100.139 | 100.798 | 1.0327 | 100.382 | 2168 | 0.822 |
| `rust.native.march-native` | ok | 5 | 100.954 | 98.884 | 102.084 | 1.0350 | 100.826 | 2172 | 0.824 |
| `nurl.wasm.wasmtime` | ok | 5 | 204.750 | 204.114 | 209.264 | 2.0991 | 246.370 | 42468 | 24.996 |
| `nurl.wasm.nwasm` | ok | 5 | 198.565 | 196.484 | 206.692 | 2.0357 | 197.411 | 4368 | 2.248 |
| `c.wasm.wasmtime` | ok | 5 | 182.597 | 181.533 | 187.068 | 1.8720 | 202.327 | 44360 | 5.062 |
| `c.wasm.nwasm` | ok | 5 | 202.145 | 201.173 | 205.583 | 2.0724 | 201.996 | 5952 | 1.608 |
| `rust.wasm.wasmtime` | ok | 5 | 194.632 | 193.538 | 198.305 | 1.9954 | 254.894 | 42856 | 25.589 |
| `rust.wasm.nwasm` | ok | 5 | 208.173 | 207.987 | 210.629 | 2.1342 | 208.064 | 6512 | 3.194 |

### `csv_table_pipeline`

4 parses + scans of a 100k-row RFC 4180 table. Part 6 (`amd-avx2-vaes-sha-adx`). Output: `4173891341820504351`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 85.272 | 84.432 | 86.211 | 1.0124 | 85.181 | 21120 | 0.733 |
| `nurl.native.dispatch-off` | ok | 5 | 84.934 | 84.728 | 86.801 | 1.0084 | 84.828 | 21176 | 0.715 |
| `nurl.native.march-native` | ok | 5 | 84.246 | 83.931 | 85.602 | 1.0002 | 84.143 | 21116 | 0.713 |
| `c.native` | ok | 5 | 99.019 | 98.747 | 99.960 | 1.1756 | 98.917 | 24808 | 0.800 |
| `c.native.march-native` | ok | 5 | 96.279 | 94.997 | 97.646 | 1.1430 | 96.158 | 24904 | 0.749 |
| `rust.native` | ok | 5 | 85.622 | 84.872 | 88.449 | 1.0165 | 85.524 | 26492 | 0.964 |
| `rust.native.march-native` | ok | 5 | 84.231 | 83.853 | 85.165 | 1.0000 | 84.072 | 26512 | 0.937 |
| `nurl.wasm.wasmtime` | ok | 5 | 204.638 | 197.556 | 217.790 | 2.4295 | 286.702 | 65660 | 30.975 |
| `nurl.wasm.nwasm` | ok | 5 | 176.294 | 167.473 | 181.330 | 2.0930 | 172.912 | 25540 | 3.714 |
| `c.wasm.wasmtime` | ok | 5 | 190.668 | 186.272 | 195.500 | 2.2636 | 223.703 | 79672 | 5.288 |
| `c.wasm.nwasm` | ok | 5 | 164.338 | 161.935 | 173.032 | 1.9511 | 163.264 | 42700 | 2.390 |
| `rust.wasm.wasmtime` | ok | 5 | 186.895 | 173.356 | 196.819 | 2.2188 | 276.943 | 77520 | 32.673 |
| `rust.wasm.nwasm` | ok | 5 | 157.863 | 149.634 | 161.091 | 1.8742 | 156.753 | 41636 | 3.930 |

### `chacha20`

ChaCha20 over 16 MiB (RFC 8439). Part 4 (`amd-avx2-vaes-sha-adx`). Output: `3720502699256473595`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 6.870 | 6.730 | 7.672 | 1.0000 | 6.801 | 1704 | 0.792 |
| `nurl.native.dispatch-off` | ok | 5 | 13.276 | 13.240 | 13.978 | 1.9323 | 13.192 | 1704 | 0.716 |
| `nurl.native.march-native` | ok | 5 | 7.392 | 6.755 | 8.010 | 1.0759 | 7.155 | 1704 | 0.715 |
| `c.native` | ok | 5 | 37.001 | 36.930 | 37.149 | 5.3855 | 36.909 | 1952 | 0.776 |
| `c.native.march-native` | ok | 5 | 30.937 | 29.576 | 32.340 | 4.5030 | 30.816 | 1832 | 0.799 |
| `rust.native` | ok | 5 | 38.173 | 38.068 | 39.634 | 5.5562 | 38.060 | 2160 | 0.989 |
| `rust.native.march-native` | ok | 5 | 33.989 | 33.918 | 34.662 | 4.9472 | 33.892 | 2168 | 0.965 |
| `nurl.wasm.wasmtime` | ok | 5 | 85.389 | 75.678 | 101.255 | 12.4285 | 133.465 | 45228 | 29.611 |
| `nurl.wasm.nwasm` | ok | 5 | 48.134 | 46.225 | 55.755 | 7.0060 | 47.325 | 4420 | 3.393 |
| `c.wasm.wasmtime` | ok | 5 | 75.969 | 73.531 | 79.231 | 11.0574 | 95.588 | 40540 | 6.276 |
| `c.wasm.nwasm` | ok | 5 | 63.954 | 59.367 | 66.398 | 9.3086 | 63.800 | 5928 | 2.142 |
| `rust.wasm.wasmtime` | ok | 5 | 83.961 | 79.987 | 93.897 | 12.2207 | 163.851 | 40588 | 32.996 |
| `rust.wasm.nwasm` | ok | 5 | 61.242 | 61.067 | 66.646 | 8.9138 | 61.105 | 6436 | 4.147 |

### `poly1305`

Poly1305 MACs over 64 MiB (RFC 8439). Part 17 (`amd-avx512ifma-vaes-sha-adx`). Output: `2498856793803813402`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 9.978 | 9.925 | 10.089 | 1.0857 | 9.918 | 1696 | 0.614 |
| `nurl.native.dispatch-off` | ok | 5 | 18.648 | 18.559 | 18.766 | 2.0290 | 18.561 | 1696 | 0.606 |
| `nurl.native.march-native` | ok | 5 | 9.191 | 9.093 | 9.403 | 1.0000 | 9.120 | 1696 | 0.611 |
| `c.native` | ok | 5 | 17.703 | 17.668 | 17.820 | 1.9261 | 17.643 | 1944 | 0.636 |
| `c.native.march-native` | ok | 5 | 18.432 | 18.274 | 18.733 | 2.0055 | 18.360 | 1944 | 0.641 |
| `rust.native` | ok | 5 | 17.964 | 17.927 | 18.696 | 1.9546 | 17.884 | 2168 | 0.810 |
| `rust.native.march-native` | ok | 5 | 17.964 | 17.814 | 18.374 | 1.9546 | 17.882 | 2232 | 0.824 |
| `nurl.wasm.wasmtime` | ok | 5 | 122.254 | 119.483 | 129.249 | 13.3019 | 156.884 | 44120 | 22.413 |
| `nurl.wasm.nwasm` | ok | 5 | 56.979 | 56.801 | 65.730 | 6.1996 | 56.892 | 4208 | 2.620 |
| `c.wasm.wasmtime` | ok | 5 | 111.664 | 109.188 | 123.431 | 12.1496 | 126.792 | 40620 | 5.789 |
| `c.wasm.nwasm` | ok | 5 | 55.188 | 53.501 | 60.302 | 6.0048 | 55.079 | 5848 | 1.544 |
| `rust.wasm.wasmtime` | ok | 5 | 140.474 | 135.436 | 144.148 | 15.2843 | 199.199 | 40492 | 24.707 |
| `rust.wasm.nwasm` | ok | 5 | 54.086 | 53.906 | 54.732 | 5.8848 | 53.985 | 6432 | 2.987 |

### `blake2b`

BLAKE2b-512 over 32 MiB (RFC 7693). Part 1 (`amd-avx512ifma-vaes-sha-adx`). Output: `8590291023788228918`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 35.869 | 35.757 | 35.957 | 1.0000 | 35.800 | 1568 | 0.605 |
| `nurl.native.dispatch-off` | ok | 5 | 35.979 | 35.844 | 36.585 | 1.0031 | 35.906 | 1568 | 0.619 |
| `nurl.native.march-native` | ok | 5 | 36.560 | 36.422 | 37.058 | 1.0193 | 36.482 | 1572 | 0.595 |
| `c.native` | ok | 5 | 56.383 | 56.060 | 56.764 | 1.5719 | 56.293 | 1932 | 0.652 |
| `c.native.march-native` | ok | 5 | 53.440 | 53.159 | 54.886 | 1.4899 | 53.309 | 1832 | 0.645 |
| `rust.native` | ok | 5 | 60.467 | 59.943 | 62.192 | 1.6858 | 60.360 | 2168 | 0.784 |
| `rust.native.march-native` | ok | 5 | 58.786 | 57.897 | 59.983 | 1.6389 | 58.684 | 2220 | 0.795 |
| `nurl.wasm.wasmtime` | ok | 5 | 73.712 | 70.755 | 86.923 | 2.0550 | 115.555 | 43180 | 22.920 |
| `nurl.wasm.nwasm` | ok | 5 | 51.031 | 50.246 | 58.479 | 1.4227 | 50.927 | 4416 | 2.880 |
| `c.wasm.wasmtime` | ok | 5 | 89.749 | 87.033 | 94.175 | 2.5021 | 104.388 | 43668 | 4.319 |
| `c.wasm.nwasm` | ok | 5 | 76.447 | 75.245 | 80.219 | 2.1313 | 76.314 | 5988 | 1.641 |
| `rust.wasm.wasmtime` | ok | 5 | 105.968 | 104.063 | 111.674 | 2.9543 | 166.003 | 43400 | 25.174 |
| `rust.wasm.nwasm` | ok | 5 | 97.087 | 89.738 | 97.551 | 2.7067 | 96.712 | 6140 | 2.814 |

### `sha512`

SHA-512 over 16 MiB (FIPS 180-4). Part 21 (`amd-avx2-vaes-sha-adx`). Output: `7091519178481951668`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 46.095 | 45.262 | 46.768 | 1.1526 | 45.991 | 1568 | 0.806 |
| `nurl.native.dispatch-off` | ok | 5 | 45.427 | 44.764 | 47.360 | 1.1359 | 45.332 | 1696 | 0.720 |
| `nurl.native.march-native` | ok | 5 | 39.991 | 39.887 | 41.496 | 1.0000 | 39.894 | 1692 | 0.697 |
| `c.native` | ok | 5 | 48.997 | 48.924 | 50.765 | 1.2252 | 48.890 | 1864 | 0.739 |
| `c.native.march-native` | ok | 5 | 40.911 | 39.712 | 42.835 | 1.0230 | 40.784 | 1828 | 0.732 |
| `rust.native` | ok | 5 | 48.532 | 48.343 | 51.931 | 1.2136 | 48.426 | 2236 | 0.895 |
| `rust.native.march-native` | ok | 5 | 41.509 | 41.118 | 43.418 | 1.0380 | 41.408 | 2156 | 0.945 |
| `nurl.wasm.wasmtime` | ok | 5 | 96.390 | 93.796 | 107.628 | 2.4103 | 148.891 | 42184 | 29.460 |
| `nurl.wasm.nwasm` | ok | 5 | 73.353 | 71.983 | 78.584 | 1.8342 | 73.197 | 4360 | 3.440 |
| `c.wasm.wasmtime` | ok | 5 | 94.269 | 90.893 | 96.472 | 2.3573 | 113.363 | 42800 | 7.663 |
| `c.wasm.nwasm` | ok | 5 | 75.306 | 69.567 | 79.790 | 1.8831 | 75.185 | 5856 | 2.063 |
| `rust.wasm.wasmtime` | ok | 5 | 100.451 | 94.913 | 111.342 | 2.5119 | 178.320 | 40156 | 32.322 |
| `rust.wasm.nwasm` | ok | 5 | 70.384 | 69.260 | 77.879 | 1.7600 | 70.241 | 6008 | 3.840 |

### `x25519`

1000 chained X25519 scalar mults (RFC 7748). Part 24 (`amd-avx512ifma-vaes-sha-adx`). Output: `6127485567278337128`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 18.993 | 18.357 | 20.510 | 1.0000 | 18.928 | 1576 | 0.600 |
| `nurl.native.dispatch-off` | ok | 5 | 24.071 | 23.302 | 24.377 | 1.2674 | 24.007 | 1576 | 0.618 |
| `nurl.native.march-native` | ok | 5 | 20.230 | 19.148 | 20.833 | 1.0651 | 20.155 | 1576 | 0.580 |
| `c.native` | ok | 5 | 33.213 | 31.853 | 33.359 | 1.7487 | 33.144 | 1824 | 0.607 |
| `c.native.march-native` | ok | 5 | 31.834 | 31.657 | 32.258 | 1.6761 | 31.708 | 1820 | 0.613 |
| `rust.native` | ok | 5 | 32.371 | 30.841 | 33.207 | 1.7044 | 32.285 | 2188 | 0.841 |
| `rust.native.march-native` | ok | 5 | 31.359 | 30.362 | 32.389 | 1.6511 | 31.232 | 2124 | 0.893 |
| `nurl.wasm.wasmtime` | ok | 5 | 172.502 | 164.471 | 180.060 | 9.0823 | 211.030 | 47840 | 19.054 |
| `nurl.wasm.nwasm` | ok | 5 | 100.158 | 99.284 | 100.834 | 5.2734 | 100.025 | 5232 | 2.300 |
| `c.wasm.wasmtime` | ok | 5 | 223.141 | 209.628 | 228.216 | 11.7486 | 244.220 | 51988 | 4.555 |
| `c.wasm.nwasm` | ok | 5 | 88.683 | 85.874 | 95.940 | 4.6692 | 88.574 | 14092 | 1.472 |
| `rust.wasm.wasmtime` | ok | 5 | 288.184 | 273.948 | 299.740 | 15.1731 | 344.254 | 51212 | 19.923 |
| `rust.wasm.nwasm` | ok | 5 | 89.721 | 87.658 | 91.102 | 4.7239 | 89.521 | 15700 | 2.508 |

## Compile time

Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor)_ | _63.045_ | _63.161_ | _38.552_ | _22.460_ | _23.078_ | _28.914_ | _49.413_ | _49.520_ | _81.746_ |
| `lcg` | 67.637 | 70.422 | 42.969 | 26.959 | 28.364 | 29.472 | 55.775 | 57.052 | 64.963 |
| `packet_classifier` | 104.699 | 107.174 | 66.950 | 42.401 | 45.027 | 46.373 | 81.493 | 85.740 | 94.692 |
| `ring_write` | 109.075 | 112.047 | 67.901 | 36.321 | 38.981 | 40.009 | 72.779 | 76.313 | 84.359 |
| `histogram_bins` | 112.450 | 115.674 | 71.292 | 38.768 | 41.895 | 40.312 | 74.660 | 79.785 | 88.566 |
| `prefix_scan` | 102.729 | 104.851 | 70.063 | 38.909 | 41.181 | 40.235 | 75.351 | 77.841 | 88.596 |
| `binary_search` | 115.205 | 120.125 | 68.068 | 36.045 | 38.668 | 40.408 | 76.495 | 79.236 | 88.635 |
| `sort_window` | 100.472 | 103.109 | 60.821 | 37.668 | 39.303 | 40.464 | 73.643 | 75.600 | 82.340 |
| `bloom_filter` | 96.612 | 100.771 | 61.762 | 34.462 | 39.243 | 33.796 | 66.669 | 71.936 | 76.246 |
| `hash_join` | 139.316 | 146.278 | 86.936 | 52.094 | 66.781 | 37.340 | 90.608 | 106.514 | 99.450 |
| `sieve` | 97.613 | 105.421 | 60.824 | 37.021 | 43.280 | 34.688 | 72.746 | 78.745 | 85.912 |
| `fib` | 73.284 | 71.435 | 36.248 | 23.697 | 23.868 | 24.393 | 54.396 | 53.302 | 62.710 |
| `collatz` | 70.094 | 71.771 | 44.037 | 29.483 | 29.171 | 30.887 | 61.558 | 59.274 | 65.539 |
| `matmul` | 96.852 | 101.822 | 47.867 | 33.072 | 35.912 | 26.515 | 72.458 | 78.538 | 81.175 |
| `json_parse` | 322.480 | 334.291 | 227.222 | 59.435 | 62.947 | 37.352 | 154.509 | 158.678 | 135.009 |
| `nbody` | 87.661 | 94.322 | 55.153 | 39.658 | 42.470 | 29.291 | 69.431 | 74.079 | 84.083 |
| `safe_record_array` | 222.227 | 231.262 | 80.664 | 36.799 | 36.762 | 28.170 | 87.705 | 87.377 | 95.998 |
| `payload_state_machine` | 183.349 | 230.313 | 104.394 | 44.481 | 53.607 | 40.224 | 90.495 | 93.073 | 104.212 |
| `captured_closure_queue` | 287.381 | 290.888 | 117.494 | 49.504 | 52.110 | 34.858 | 126.816 | 129.174 | 123.532 |
| `dynamic_method_mix` | 222.378 | 227.523 | 110.823 | 44.772 | 47.370 | 36.607 | 104.647 | 107.991 | 171.374 |
| `csv_table_pipeline` | 612.600 | 634.765 | 470.103 | 145.091 | 159.730 | 41.657 | 261.108 | 269.019 | 262.408 |
| `chacha20` | 594.536 | 560.405 | 755.729 | 64.978 | 79.111 | 42.619 | 119.144 | 130.916 | 128.199 |
| `poly1305` | 353.787 | 313.272 | 289.000 | 59.488 | 59.877 | 36.963 | 106.415 | 111.587 | 155.436 |
| `blake2b` | 300.586 | 298.949 | 182.922 | 52.147 | 60.574 | 34.813 | 108.976 | 118.107 | 124.797 |
| `sha512` | 385.245 | 389.089 | 209.524 | 54.631 | 60.849 | 40.857 | 112.752 | 133.109 | 131.258 |
| `x25519` | 827.733 | 762.751 | 511.958 | 344.031 | 319.432 | 32.471 | 405.355 | 401.644 | 409.452 |

## Artefact size

Bytes as built, and after removing debug information: native with `strip`, wasm with
every custom section removed. The `.debug_*` sections and custom sections present are
in the JSON (`facts`).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `lcg` | 15224 / 10800 | 15480 / 11056 | 28397 / 28397 | 6176 / 4520 | 6432 / 4776 | 951944 / 20785 | 4493016 / 337472 | 4493288 / 337744 | 2188649 / 52529 |
| `packet_classifier` | 15224 / 10800 | 15416 / 10992 | 28323 / 28323 | 6160 / 4488 | 6368 / 4696 | 951967 / 20712 | 4493400 / 337592 | 4493608 / 337800 | 2188561 / 52258 |
| `ring_write` | 17656 / 12648 | 17848 / 12840 | 28965 / 28965 | 6352 / 4656 | 6504 / 4840 | 952241 / 20784 | 4493416 / 337656 | 4493688 / 337928 | 2188602 / 52341 |
| `histogram_bins` | 17912 / 12904 | 18488 / 13480 | 29041 / 29041 | 6592 / 4896 | 7216 / 5544 | 952442 / 20867 | 4493680 / 337896 | 4494368 / 338584 | 2188706 / 52421 |
| `prefix_scan` | 15480 / 11056 | 15544 / 11120 | 28775 / 28775 | 6424 / 4760 | 6520 / 4856 | 953216 / 21146 | 4493648 / 337880 | 4493632 / 337864 | 2188961 / 52694 |
| `binary_search` | 19376 / 14248 | 19504 / 14376 | 29065 / 29065 | 6744 / 5080 | 6872 / 5208 | 952973 / 21292 | 4494312 / 338528 | 4494472 / 338688 | 2189450 / 53113 |
| `sort_window` | 18736 / 13608 | 18736 / 13608 | 29338 / 29338 | 6408 / 4744 | 6488 / 4824 | 953514 / 21244 | 4493744 / 337976 | 4493744 / 337976 | 2189059 / 52792 |
| `bloom_filter` | 17848 / 12840 | 18296 / 13288 | 29206 / 29206 | 6512 / 4816 | 7216 / 5520 | 953506 / 21008 | 4493608 / 337832 | 4493800 / 338024 | 2188820 / 52547 |
| `hash_join` | 24504 / 19496 | 22008 / 17000 | 31162 / 31162 | 8480 / 6784 | 11200 / 9504 | 960571 / 23024 | 4495792 / 340040 | 4498496 / 342744 | 2191104 / 54796 |
| `sieve` | 18608 / 13480 | 19376 / 14248 | 28991 / 28991 | 6800 / 5080 | 8144 / 6424 | 953133 / 21565 | 4492848 / 337432 | 4493680 / 338264 | 2188538 / 52371 |
| `fib` | 15200 / 10736 | 15200 / 10736 | 28285 / 28285 | 6208 / 4520 | 6208 / 4520 | 951872 / 20673 | 4492512 / 337096 | 4492512 / 337096 | 2188159 / 52076 |
| `collatz` | 15160 / 10736 | 15480 / 11056 | 28307 / 28307 | 6136 / 4472 | 6248 / 4584 | 951985 / 20697 | 4492448 / 337064 | 4492544 / 337160 | 2188174 / 52100 |
| `matmul` | 18864 / 13736 | 20592 / 15464 | 29238 / 29238 | 6984 / 5232 | 8072 / 6320 | 953716 / 21713 | 4493760 / 338160 | 4494880 / 339280 | 2189277 / 53039 |
| `json_parse` | 44856 / 36688 | 44984 / 36816 | 49140 / 49140 | 10040 / 7968 | 10056 / 7984 | 1045212 / 29912 | 4507096 / 348808 | 4507096 / 348808 | 2219684 / 77334 |
| `nbody` | 19952 / 14824 | 20400 / 15272 | 30832 / 30832 | 8112 / 6264 | 8224 / 6376 | 956085 / 22675 | 4494312 / 338936 | 4494808 / 339432 | 2189866 / 53802 |
| `safe_record_array` | 35504 / 28448 | 35632 / 28576 | 37867 / 37867 | 6872 / 5144 | 7352 / 5624 | 955691 / 21937 | 4494552 / 338512 | 4494600 / 338560 | 2190014 / 53501 |
| `payload_state_machine` | 29520 / 23232 | 29584 / 23296 | 34972 / 34972 | 7048 / 5280 | 7048 / 5280 | 957949 / 21889 | 4495168 / 339064 | 4495152 / 339048 | 2190215 / 53623 |
| `captured_closure_queue` | 41040 / 33008 | 41040 / 33008 | 40629 / 40629 | 9120 / 7088 | 9120 / 7088 | 961914 / 23455 | 4500256 / 342056 | 4500240 / 342040 | 2193350 / 55455 |
| `dynamic_method_mix` | 39872 / 31992 | 39872 / 31992 | 39435 / 39435 | 8872 / 6608 | 8888 / 6624 | 959274 / 22633 | 4498304 / 340856 | 4498304 / 340856 | 2192040 / 54687 |
| `csv_table_pipeline` | 72736 / 64360 | 73120 / 64744 | 71343 / 71343 | 17232 / 15136 | 18096 / 16000 | 988494 / 30490 | 4505072 / 348480 | 4505824 / 349232 | 2199736 / 62632 |
| `chacha20` | 48704 / 42024 | 48160 / 41256 | 40900 / 40900 | 7648 / 5928 | 8608 / 6888 | 959571 / 22480 | 4494016 / 338584 | 4494800 / 339368 | 2189790 / 53608 |
| `poly1305` | 41896 / 34760 | 40752 / 33288 | 36423 / 36423 | 7520 / 5800 | 8096 / 6376 | 957618 / 22299 | 4493824 / 338392 | 4494288 / 338856 | 2189482 / 53289 |
| `blake2b` | 42424 / 35464 | 43384 / 36424 | 44818 / 44818 | 9072 / 7256 | 9824 / 8008 | 962097 / 23846 | 4496368 / 340872 | 4497440 / 341944 | 2191842 / 55560 |
| `sha512` | 40032 / 32864 | 39968 / 32800 | 42973 / 42973 | 8368 / 6584 | 8880 / 7096 | 958613 / 23154 | 4495024 / 339536 | 4496160 / 340672 | 2190783 / 54511 |
| `x25519` | 50016 / 43432 | 50032 / 43496 | 50152 / 50152 | 40312 / 38592 | 34352 / 32664 | 1203726 / 76838 | 4527024 / 371592 | 4521376 / 365944 | 2244463 / 108355 |

## wasm module facts

`target_features`: the module's `target_features` custom section as written by the
linker (`+` used). `nwasm inline`: defined functions whose body is byte-identical to
one that `packages/nwasm` replaces with inline instructions at every direct call
(the `__m3_*` bodies in `packages/nwasm/src/interp.nu`: a 64×64→128-bit multiply).

| Benchmark | Module | Defined functions | target_features | nwasm inline |
|---|---|---:|---|---|
| `lcg` | nurl | 89 | — | — |
| `lcg` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `lcg` | rust | 218 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `packet_classifier` | nurl | 89 | — | — |
| `packet_classifier` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `packet_classifier` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `ring_write` | nurl | 93 | — | — |
| `ring_write` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `ring_write` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `histogram_bins` | nurl | 93 | — | — |
| `histogram_bins` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `histogram_bins` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `prefix_scan` | nurl | 90 | — | — |
| `prefix_scan` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `prefix_scan` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `binary_search` | nurl | 94 | — | — |
| `binary_search` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `binary_search` | rust | 223 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sort_window` | nurl | 94 | — | — |
| `sort_window` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sort_window` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `bloom_filter` | nurl | 94 | — | — |
| `bloom_filter` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `bloom_filter` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `hash_join` | nurl | 94 | — | — |
| `hash_join` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `hash_join` | rust | 223 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sieve` | nurl | 93 | — | — |
| `sieve` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sieve` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `fib` | nurl | 90 | — | — |
| `fib` | c | 47 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `fib` | rust | 218 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `collatz` | nurl | 89 | — | — |
| `collatz` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `collatz` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `matmul` | nurl | 94 | — | — |
| `matmul` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `matmul` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `json_parse` | nurl | 160 | — | — |
| `json_parse` | c | 89 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `json_parse` | rust | 292 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `nbody` | nurl | 94 | — | — |
| `nbody` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `nbody` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `safe_record_array` | nurl | 115 | — | — |
| `safe_record_array` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `safe_record_array` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `payload_state_machine` | nurl | 107 | — | — |
| `payload_state_machine` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `payload_state_machine` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `captured_closure_queue` | nurl | 132 | — | — |
| `captured_closure_queue` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `captured_closure_queue` | rust | 235 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `dynamic_method_mix` | nurl | 129 | — | — |
| `dynamic_method_mix` | c | 60 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `dynamic_method_mix` | rust | 232 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `csv_table_pipeline` | nurl | 149 | — | __m3_crt ×1 |
| `csv_table_pipeline` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `csv_table_pipeline` | rust | 229 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `chacha20` | nurl | 108 | — | — |
| `chacha20` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `chacha20` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `poly1305` | nurl | 109 | — | __m3_crt ×1 |
| `poly1305` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | __m3_crt ×1 |
| `poly1305` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | __m3_rust ×1 |
| `blake2b` | nurl | 111 | — | — |
| `blake2b` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `blake2b` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sha512` | nurl | 118 | — | — |
| `sha512` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sha512` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `x25519` | nurl | 111 | — | __m3_crt ×1 |
| `x25519` | c | 48 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | __m3_crt ×1 |
| `x25519` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | __m3_rust ×1 |

## Outputs

| Benchmark | Row output | Cells printing it | Other cells |
|---|---|---:|---|
| `lcg` | `-7585129161289236796` | 13 / 13 | — |
| `packet_classifier` | `4205972061` | 13 / 13 | — |
| `ring_write` | `8299504528805184357` | 13 / 13 | — |
| `histogram_bins` | `1215643728` | 13 / 13 | — |
| `prefix_scan` | `492982549` | 13 / 13 | — |
| `binary_search` | `805907445` | 13 / 13 | — |
| `sort_window` | `2815490238` | 13 / 13 | — |
| `bloom_filter` | `2351703` | 13 / 13 | — |
| `hash_join` | `6152419568754618368` | 13 / 13 | — |
| `sieve` | `664579` | 13 / 13 | — |
| `fib` | `9227465` | 13 / 13 | — |
| `collatz` | `350` | 13 / 13 | — |
| `matmul` | `393199` | 13 / 13 | — |
| `json_parse` | `20` | 13 / 13 | — |
| `nbody` | `4595260366167553674` | 13 / 13 | — |
| `safe_record_array` | `7272179836431339923` | 13 / 13 | — |
| `payload_state_machine` | `7410019181044824385` | 13 / 13 | — |
| `captured_closure_queue` | `1139091110298229923` | 13 / 13 | — |
| `dynamic_method_mix` | `1376727108579200197` | 13 / 13 | — |
| `csv_table_pipeline` | `4173891341820504351` | 13 / 13 | — |
| `chacha20` | `3720502699256473595` | 13 / 13 | — |
| `poly1305` | `2498856793803813402` | 13 / 13 | — |
| `blake2b` | `8590291023788228918` | 13 / 13 | — |
| `sha512` | `7091519178481951668` | 13 / 13 | — |
| `x25519` | `6127485567278337128` | 13 / 13 | — |


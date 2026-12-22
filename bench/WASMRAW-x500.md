# WebAssembly and native benchmark — raw measurements

Generated `2026-12-22T10:14:00Z` by `bench/wasmraw.py report`. Generated file; the next run
overwrites it. Every number below is in [`results/wasmraw-x500.json`](results/wasmraw-x500.json), with every individual
sample.

| Item | Value |
|---|---|
| Commit | `c5528d77f86d2d5ffbca5e178b5bc5b0c8ad09bd` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/51003398923 |
| Workload scale | ×500 (`BENCH_SCALE` in every source) |
| Timed runs per cell | 10 |
| Timed compiles per artefact | 3 |
| Per-run timeout | 1800 s |
| Run-order seed | 1611275019 |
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
* Timed rounds: 10. In every round every remaining cell, row and floor alike,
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
| 1 | `blake2b` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 2 | `bloom_filter` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366592 | `Linux 7.0.0-1024-azure x86_64` | — |
| 3 | `captured_closure_queue` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 4 | `chacha20` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 5 | `collatz` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077504 | `Linux 7.0.0-1021-aws x86_64` | — |
| 6 | `csv_table_pipeline` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 7 | `dynamic_method_mix` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 8 | `fib` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366596 | `Linux 7.0.0-1024-azure x86_64` | — |
| 9 | `hash_join` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077508 | `Linux 7.0.0-1021-aws x86_64` | — |
| 10 | `histogram_bins` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 11 | `json_parse` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 12 | `lcg` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 13 | `matmul` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 14 | `nbody` | Intel(R) Xeon(R) Platinum 8370C CPU @ 2.80GHz | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 15 | `packet_classifier` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366596 | `Linux 7.0.0-1024-azure x86_64` | — |
| 16 | `payload_state_machine` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 17 | `poly1305` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366592 | `Linux 7.0.0-1024-azure x86_64` | — |
| 18 | `prefix_scan` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 19 | `ring_write` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 20 | `safe_record_array` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366592 | `Linux 7.0.0-1024-azure x86_64` | — |
| 21 | `sha512` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 22 | `sieve` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 23 | `sort_window` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 24 | `x25519` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |

CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):

* part 0: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 1: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 2: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 3: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 4: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 5: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 6: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 7: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 8: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 9: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 10: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 11: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 12: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 13: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 14: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 15: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 16: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 17: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 18: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 19: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 20: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 21: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 22: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 23: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 24: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`

## Toolchains

| Tool | Version |
|---|---|
| nurl | `v0.105.0-24-gc5528d77f` |
| clang | `clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117)` |
| rustc | `rustc 1.100.1 (20ddd0171 2026-11-25)` |
| zig | `zig 0.17.1` |
| wasmtime | `wasmtime 48.0.2 (e9f1ea232 2026-09-10)` |
| wasmbuilder | `wasmbuilder 0.3.10` |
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
| 1 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 2 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 3 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 4 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 5 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 6 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 7 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 8 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 9 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 10 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 11 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 12 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 13 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 14 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 15 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 16 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 17 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 18 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 19 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 20 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 21 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 22 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 23 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 24 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |

The two words are `chacha20poly1305_cpu_tier` and `x25519_cpu_tier`
(`stdlib/std/chacha20poly1305.nu`, `stdlib/std/x25519.nu`).

## Native cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL | NURL dispatch-off | NURL -march | C | C -march | Rust | Rust -march |
|---|---:|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _0.592_ | _0.583_ | _0.601_ | _0.641_ | _0.643_ | _0.856_ | _0.869_ |
| `lcg` | 14462.648 | **14352.449** | 14449.213 | 14448.192 | 14574.609 | 14413.725 | 14525.553 |
| `packet_classifier` | 27216.193 | 27215.879 | 27240.996 | 27273.070 | 27205.921 | 27210.050 | **27203.201** |
| `ring_write` | 19713.883 | 19385.199 | **18015.874** | 19299.947 | 18127.194 | 19324.984 | 18071.062 |
| `histogram_bins` | 16555.812 | 16557.584 | 16368.469 | 16562.954 | 16363.806 | 16556.762 | **16362.787** |
| `prefix_scan` | 8820.276 | 8822.210 | 8790.516 | 8813.787 | 8792.043 | 8811.517 | **8787.119** |
| `binary_search` | 17844.683 | 17823.342 | **15345.349** | 17821.623 | 17875.632 | 18225.223 | 17847.732 |
| `sort_window` | 12754.981 | 12753.301 | 12447.632 | 33500.929 | 33989.044 | **12444.329** | 12447.036 |
| `bloom_filter` | 6384.497 | 6400.654 | 6410.685 | 7640.181 | 6262.435 | 7679.377 | **6066.954** |
| `hash_join` | **8878.184** | 8896.973 | 9762.902 | 10101.991 | 9626.117 | 9774.643 | 9721.304 |
| `sieve` | 8915.611 | 8901.630 | 8171.345 | 8907.097 | 8654.996 | 8873.036 | **7529.622** |
| `fib` | 9226.844 | **9190.128** | 9243.917 | 9548.576 | 9578.258 | 9446.873 | 9429.445 |
| `collatz` | 9262.600 | 9262.701 | 8897.494 | 9323.419 | **8864.193** | 9195.309 | 8891.981 |
| `matmul` | 15563.381 | 15594.831 | 17943.546 | 15544.917 | 17962.422 | **15517.661** | 17956.333 |
| `json_parse` | 1111.816 | 1120.085 | **1104.071** | 2917.619 | 2881.723 | 4335.795 | 4351.297 |
| `nbody` | 17072.067 | 17063.659 | 18043.728 | 17057.756 | 17985.587 | **15711.711** | 15918.796 |
| `safe_record_array` | 22279.316 | 22127.713 | 22978.559 | **19856.359** | 20161.894 | 21682.808 | 22459.937 |
| `payload_state_machine` | 36776.684 | 36794.767 | 36764.970 | 34950.320 | 34926.322 | **33483.964** | 33518.808 |
| `captured_closure_queue` | 44271.606 | 44271.468 | 42760.175 | 42003.735 | **38858.108** | 47155.310 | 47156.363 |
| `dynamic_method_mix` | 46343.425 | 46604.909 | 45196.231 | 45631.012 | 44602.889 | **44405.707** | 44576.829 |
| `csv_table_pipeline` | 21282.484 | 21528.323 | 21525.639 | 33099.027 | 31991.847 | 21385.322 | **20958.526** |
| `chacha20` | 1602.454 | 5405.168 | **1602.145** | 15473.494 | 12537.472 | 16896.385 | 13609.872 |
| `poly1305` | 2431.491 | 7153.399 | **2330.644** | 6844.339 | 6866.628 | 6846.800 | 6886.775 |
| `blake2b` | 20094.536 | **20087.808** | 20467.537 | 32109.865 | 28941.022 | 33499.037 | 32687.888 |
| `sha512` | 18759.674 | 18765.973 | **17004.067** | 19875.934 | 17837.514 | 20145.284 | 17967.003 |
| `x25519` | **13300.812** | 16982.903 | 13566.307 | 23359.920 | 21988.460 | 22177.059 | 22542.308 |

## wasm cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL wasmtime | NURL nwasm | C wasmtime | C nwasm | Rust wasmtime | Rust nwasm |
|---|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _7.544_ | _1.864_ | _4.872_ | _1.609_ | _21.968_ | _2.785_ |
| `lcg` | 14485.261 | **14444.957** | 14462.998 | 14485.423 | 14509.229 | 14479.828 |
| `packet_classifier` | 25320.659 | 23389.260 | 25339.382 | **23388.525** | 25319.731 | 23398.464 |
| `ring_write` | 23915.531 | **19888.429** | 23961.027 | 20465.582 | 24083.903 | 20980.187 |
| `histogram_bins` | 21668.257 | 17021.847 | 19764.466 | 17404.296 | 20927.727 | **17017.784** |
| `prefix_scan` | 3712.084 | **2737.154** | 3613.326 | 3611.406 | 3717.176 | 2742.609 |
| `binary_search` | 28673.547 | **24035.956** | 30044.054 | 24318.221 | 29594.440 | 25662.781 |
| `sort_window` | 19255.977 | 22143.549 | 14777.630 | 21135.138 | **14360.632** | 20161.279 |
| `bloom_filter` | 7026.680 | 5698.829 | 7290.897 | 5701.918 | 6806.700 | **5674.451** |
| `hash_join` | 15955.940 | 14042.087 | **13154.168** | 14072.508 | 16278.686 | 13920.037 |
| `sieve` | 10177.178 | 12224.141 | 12668.397 | 12516.913 | 12482.073 | **10029.957** |
| `fib` | 11703.362 | **9704.349** | 12017.280 | 9735.240 | 10952.621 | 9728.514 |
| `collatz` | 11583.933 | 10779.844 | 11608.180 | **10653.647** | 11593.090 | 10788.911 |
| `matmul` | 14861.071 | 13084.080 | 13066.336 | **10917.869** | 12172.953 | 11230.051 |
| `json_parse` | 3150.459 | 3082.714 | 1434.864 | **1381.532** | 3107.358 | 2925.436 |
| `nbody` | 17984.687 | 20036.160 | 17025.272 | **16786.256** | 17643.881 | 17916.735 |
| `safe_record_array` | 26045.497 | 28466.775 | 25893.988 | 26536.103 | **25237.656** | 29121.399 |
| `payload_state_machine` | 77459.340 | 78365.485 | 56346.909 | **51527.329** | 53144.014 | 56389.539 |
| `captured_closure_queue` | **68183.413** | 85159.076 | 70437.289 | 76491.260 | 74632.077 | 85432.150 |
| `dynamic_method_mix` | 73849.979 | 81346.994 | **70693.798** | 79161.844 | 72160.745 | 77705.586 |
| `csv_table_pipeline` | 41141.680 | 42100.210 | 35929.037 | 36642.759 | 32759.045 | **30334.342** |
| `chacha20` | 15433.868 | **15354.670** | 17900.592 | 19059.273 | 17760.868 | 19497.299 |
| `poly1305` | 30815.550 | 15219.659 | 29045.117 | **14306.399** | 34348.539 | 14814.925 |
| `blake2b` | **22567.365** | 27597.259 | 35444.500 | 40141.127 | 44455.857 | 50435.054 |
| `sha512` | **22486.260** | 22596.412 | 23349.473 | 24415.702 | 23806.321 | 25425.979 |
| `x25519` | 104542.260 | 60014.252 | 134105.018 | 59928.878 | 173549.340 | **59921.675** |

## Wins

Per comparison: how many rows each cell won (lowest median wall time). A tie counts
for every tied cell. Rows where a cell of the comparison is not ok are counted only
among the cells that are.

**native, default flags: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 11 |
| `rust.native` | 10 |
| `c.native` | 4 |

**native, -march=native: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 11 |
| `rust.native.march-native` | 10 |
| `c.native.march-native` | 4 |

**native, NURL CPU dispatch off vs C / Rust default flags** (25 rows)

| Cell | Rows won |
|---|---:|
| `rust.native` | 11 |
| `nurl.native.dispatch-off` | 9 |
| `c.native` | 5 |

**wasm on wasmtime: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.wasmtime` | 9 |
| `c.wasm.wasmtime` | 8 |
| `rust.wasm.wasmtime` | 8 |

**wasm on nwasm: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.nwasm` | 9 |
| `nurl.wasm.nwasm` | 8 |
| `rust.wasm.nwasm` | 8 |

**NURL module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 15 |
| `nurl.wasm.wasmtime` | 10 |

**C module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.nwasm` | 15 |
| `c.wasm.wasmtime` | 10 |

**Rust module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `rust.wasm.nwasm` | 16 |
| `rust.wasm.wasmtime` | 9 |

**all thirteen cells** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 6 |
| `rust.native` | 4 |
| `nurl.native.dispatch-off` | 3 |
| `rust.native.march-native` | 3 |
| `nurl.native` | 2 |
| `c.native.march-native` | 2 |
| `c.wasm.nwasm` | 2 |
| `c.native` | 1 |
| `nurl.wasm.nwasm` | 1 |
| `rust.wasm.nwasm` | 1 |
| `nurl.wasm.wasmtime` | 0 |
| `c.wasm.wasmtime` | 0 |
| `rust.wasm.wasmtime` | 0 |

### Winner per row

`next / winner` is the next-lowest median in the comparison divided by the winner's.

| Benchmark | Comparison | Winner | Median ms | next / winner |
|---|---|---|---:|---:|
| `lcg` | native, default flags: NURL / C / Rust | `rust.native` | 14413.725 | 1.0024 |
| `lcg` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 14449.213 | 1.0053 |
| `lcg` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 14352.449 | 1.0043 |
| `lcg` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 14462.998 | 1.0015 |
| `lcg` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 14444.957 | 1.0024 |
| `lcg` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 14444.957 | 1.0028 |
| `lcg` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 14462.998 | 1.0016 |
| `lcg` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 14479.828 | 1.0020 |
| `lcg` | all thirteen cells | `nurl.native.dispatch-off` | 14352.449 | 1.0043 |
| `packet_classifier` | native, default flags: NURL / C / Rust | `rust.native` | 27210.050 | 1.0002 |
| `packet_classifier` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 27203.201 | 1.0001 |
| `packet_classifier` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 27210.050 | 1.0002 |
| `packet_classifier` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 25319.731 | 1.0000 |
| `packet_classifier` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 23388.525 | 1.0000 |
| `packet_classifier` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 23389.260 | 1.0826 |
| `packet_classifier` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 23388.525 | 1.0834 |
| `packet_classifier` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 23398.464 | 1.0821 |
| `packet_classifier` | all thirteen cells | `c.wasm.nwasm` | 23388.525 | 1.0000 |
| `ring_write` | native, default flags: NURL / C / Rust | `c.native` | 19299.947 | 1.0013 |
| `ring_write` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 18015.874 | 1.0031 |
| `ring_write` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 19299.947 | 1.0013 |
| `ring_write` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 23915.531 | 1.0019 |
| `ring_write` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 19888.429 | 1.0290 |
| `ring_write` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 19888.429 | 1.2025 |
| `ring_write` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 20465.582 | 1.1708 |
| `ring_write` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 20980.187 | 1.1479 |
| `ring_write` | all thirteen cells | `nurl.native.march-native` | 18015.874 | 1.0031 |
| `histogram_bins` | native, default flags: NURL / C / Rust | `nurl.native` | 16555.812 | 1.0001 |
| `histogram_bins` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 16362.787 | 1.0001 |
| `histogram_bins` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 16556.762 | 1.0000 |
| `histogram_bins` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 19764.466 | 1.0589 |
| `histogram_bins` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 17017.784 | 1.0002 |
| `histogram_bins` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 17021.847 | 1.2730 |
| `histogram_bins` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 17404.296 | 1.1356 |
| `histogram_bins` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 17017.784 | 1.2298 |
| `histogram_bins` | all thirteen cells | `rust.native.march-native` | 16362.787 | 1.0001 |
| `prefix_scan` | native, default flags: NURL / C / Rust | `rust.native` | 8811.517 | 1.0003 |
| `prefix_scan` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 8787.119 | 1.0004 |
| `prefix_scan` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 8811.517 | 1.0003 |
| `prefix_scan` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 3613.326 | 1.0273 |
| `prefix_scan` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 2737.154 | 1.0020 |
| `prefix_scan` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 2737.154 | 1.3562 |
| `prefix_scan` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 3611.406 | 1.0005 |
| `prefix_scan` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 2742.609 | 1.3553 |
| `prefix_scan` | all thirteen cells | `nurl.wasm.nwasm` | 2737.154 | 1.0020 |
| `binary_search` | native, default flags: NURL / C / Rust | `c.native` | 17821.623 | 1.0013 |
| `binary_search` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 15345.349 | 1.1631 |
| `binary_search` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 17821.623 | 1.0001 |
| `binary_search` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 28673.547 | 1.0321 |
| `binary_search` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 24035.956 | 1.0117 |
| `binary_search` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 24035.956 | 1.1929 |
| `binary_search` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 24318.221 | 1.2355 |
| `binary_search` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 25662.781 | 1.1532 |
| `binary_search` | all thirteen cells | `nurl.native.march-native` | 15345.349 | 1.1614 |
| `sort_window` | native, default flags: NURL / C / Rust | `rust.native` | 12444.329 | 1.0250 |
| `sort_window` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 12447.036 | 1.0000 |
| `sort_window` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 12444.329 | 1.0248 |
| `sort_window` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 14360.632 | 1.0290 |
| `sort_window` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 20161.279 | 1.0483 |
| `sort_window` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 19255.977 | 1.1500 |
| `sort_window` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 14777.630 | 1.4302 |
| `sort_window` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 14360.632 | 1.4039 |
| `sort_window` | all thirteen cells | `rust.native` | 12444.329 | 1.0002 |
| `bloom_filter` | native, default flags: NURL / C / Rust | `nurl.native` | 6384.497 | 1.1967 |
| `bloom_filter` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 6066.954 | 1.0322 |
| `bloom_filter` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 6400.654 | 1.1937 |
| `bloom_filter` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 6806.700 | 1.0323 |
| `bloom_filter` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 5674.451 | 1.0043 |
| `bloom_filter` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 5698.829 | 1.2330 |
| `bloom_filter` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 5701.918 | 1.2787 |
| `bloom_filter` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 5674.451 | 1.1995 |
| `bloom_filter` | all thirteen cells | `rust.wasm.nwasm` | 5674.451 | 1.0043 |
| `hash_join` | native, default flags: NURL / C / Rust | `nurl.native` | 8878.184 | 1.1010 |
| `hash_join` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 9626.117 | 1.0099 |
| `hash_join` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 8896.973 | 1.0986 |
| `hash_join` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 13154.168 | 1.2130 |
| `hash_join` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 13920.037 | 1.0088 |
| `hash_join` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 14042.087 | 1.1363 |
| `hash_join` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 13154.168 | 1.0698 |
| `hash_join` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 13920.037 | 1.1694 |
| `hash_join` | all thirteen cells | `nurl.native` | 8878.184 | 1.0021 |
| `sieve` | native, default flags: NURL / C / Rust | `rust.native` | 8873.036 | 1.0038 |
| `sieve` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 7529.622 | 1.0852 |
| `sieve` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 8873.036 | 1.0032 |
| `sieve` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 10177.178 | 1.2265 |
| `sieve` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 10029.957 | 1.2188 |
| `sieve` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 10177.178 | 1.2011 |
| `sieve` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 12516.913 | 1.0121 |
| `sieve` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 10029.957 | 1.2445 |
| `sieve` | all thirteen cells | `rust.native.march-native` | 7529.622 | 1.0852 |
| `fib` | native, default flags: NURL / C / Rust | `nurl.native` | 9226.844 | 1.0238 |
| `fib` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 9243.917 | 1.0201 |
| `fib` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 9190.128 | 1.0279 |
| `fib` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 10952.621 | 1.0685 |
| `fib` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 9704.349 | 1.0025 |
| `fib` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 9704.349 | 1.2060 |
| `fib` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 9735.240 | 1.2344 |
| `fib` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 9728.514 | 1.1258 |
| `fib` | all thirteen cells | `nurl.native.dispatch-off` | 9190.128 | 1.0040 |
| `collatz` | native, default flags: NURL / C / Rust | `rust.native` | 9195.309 | 1.0073 |
| `collatz` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 8864.193 | 1.0031 |
| `collatz` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 9195.309 | 1.0073 |
| `collatz` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 11583.933 | 1.0008 |
| `collatz` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 10653.647 | 1.0118 |
| `collatz` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 10779.844 | 1.0746 |
| `collatz` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 10653.647 | 1.0896 |
| `collatz` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 10788.911 | 1.0745 |
| `collatz` | all thirteen cells | `c.native.march-native` | 8864.193 | 1.0031 |
| `matmul` | native, default flags: NURL / C / Rust | `rust.native` | 15517.661 | 1.0018 |
| `matmul` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 17943.546 | 1.0007 |
| `matmul` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 15517.661 | 1.0018 |
| `matmul` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 12172.953 | 1.0734 |
| `matmul` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 10917.869 | 1.0286 |
| `matmul` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 13084.080 | 1.1358 |
| `matmul` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 10917.869 | 1.1968 |
| `matmul` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 11230.051 | 1.0840 |
| `matmul` | all thirteen cells | `c.wasm.nwasm` | 10917.869 | 1.0286 |
| `json_parse` | native, default flags: NURL / C / Rust | `nurl.native` | 1111.816 | 2.6242 |
| `json_parse` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 1104.071 | 2.6101 |
| `json_parse` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 1120.085 | 2.6048 |
| `json_parse` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 1434.864 | 2.1656 |
| `json_parse` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 1381.532 | 2.1175 |
| `json_parse` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 3082.714 | 1.0220 |
| `json_parse` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 1381.532 | 1.0386 |
| `json_parse` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 2925.436 | 1.0622 |
| `json_parse` | all thirteen cells | `nurl.native.march-native` | 1104.071 | 1.0070 |
| `nbody` | native, default flags: NURL / C / Rust | `rust.native` | 15711.711 | 1.0857 |
| `nbody` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 15918.796 | 1.1298 |
| `nbody` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 15711.711 | 1.0857 |
| `nbody` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 17025.272 | 1.0363 |
| `nbody` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 16786.256 | 1.0673 |
| `nbody` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 17984.687 | 1.1141 |
| `nbody` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 16786.256 | 1.0142 |
| `nbody` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 17643.881 | 1.0155 |
| `nbody` | all thirteen cells | `rust.native` | 15711.711 | 1.0132 |
| `safe_record_array` | native, default flags: NURL / C / Rust | `c.native` | 19856.359 | 1.0920 |
| `safe_record_array` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 20161.894 | 1.1140 |
| `safe_record_array` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 19856.359 | 1.0920 |
| `safe_record_array` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 25237.656 | 1.0260 |
| `safe_record_array` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 26536.103 | 1.0728 |
| `safe_record_array` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 26045.497 | 1.0930 |
| `safe_record_array` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 25893.988 | 1.0248 |
| `safe_record_array` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 25237.656 | 1.1539 |
| `safe_record_array` | all thirteen cells | `c.native` | 19856.359 | 1.0154 |
| `payload_state_machine` | native, default flags: NURL / C / Rust | `rust.native` | 33483.964 | 1.0438 |
| `payload_state_machine` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 33518.808 | 1.0420 |
| `payload_state_machine` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 33483.964 | 1.0438 |
| `payload_state_machine` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 53144.014 | 1.0603 |
| `payload_state_machine` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 51527.329 | 1.0944 |
| `payload_state_machine` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 77459.340 | 1.0117 |
| `payload_state_machine` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 51527.329 | 1.0935 |
| `payload_state_machine` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 53144.014 | 1.0611 |
| `payload_state_machine` | all thirteen cells | `rust.native` | 33483.964 | 1.0010 |
| `captured_closure_queue` | native, default flags: NURL / C / Rust | `c.native` | 42003.735 | 1.0540 |
| `captured_closure_queue` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 38858.108 | 1.1004 |
| `captured_closure_queue` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 42003.735 | 1.0540 |
| `captured_closure_queue` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 68183.413 | 1.0331 |
| `captured_closure_queue` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 76491.260 | 1.1133 |
| `captured_closure_queue` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 68183.413 | 1.2490 |
| `captured_closure_queue` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 70437.289 | 1.0859 |
| `captured_closure_queue` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 74632.077 | 1.1447 |
| `captured_closure_queue` | all thirteen cells | `c.native.march-native` | 38858.108 | 1.0810 |
| `dynamic_method_mix` | native, default flags: NURL / C / Rust | `rust.native` | 44405.707 | 1.0276 |
| `dynamic_method_mix` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 44576.829 | 1.0006 |
| `dynamic_method_mix` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 44405.707 | 1.0276 |
| `dynamic_method_mix` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 70693.798 | 1.0208 |
| `dynamic_method_mix` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 77705.586 | 1.0187 |
| `dynamic_method_mix` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 73849.979 | 1.1015 |
| `dynamic_method_mix` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 70693.798 | 1.1198 |
| `dynamic_method_mix` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 72160.745 | 1.0768 |
| `dynamic_method_mix` | all thirteen cells | `rust.native` | 44405.707 | 1.0039 |
| `csv_table_pipeline` | native, default flags: NURL / C / Rust | `nurl.native` | 21282.484 | 1.0048 |
| `csv_table_pipeline` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 20958.526 | 1.0271 |
| `csv_table_pipeline` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 21385.322 | 1.0067 |
| `csv_table_pipeline` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 32759.045 | 1.0968 |
| `csv_table_pipeline` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 30334.342 | 1.2080 |
| `csv_table_pipeline` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 41141.680 | 1.0233 |
| `csv_table_pipeline` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 35929.037 | 1.0199 |
| `csv_table_pipeline` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 30334.342 | 1.0799 |
| `csv_table_pipeline` | all thirteen cells | `rust.native.march-native` | 20958.526 | 1.0155 |
| `chacha20` | native, default flags: NURL / C / Rust | `nurl.native` | 1602.454 | 9.6561 |
| `chacha20` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 1602.145 | 7.8254 |
| `chacha20` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 5405.168 | 2.8627 |
| `chacha20` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 15433.868 | 1.1508 |
| `chacha20` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 15354.670 | 1.2413 |
| `chacha20` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 15354.670 | 1.0052 |
| `chacha20` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 17900.592 | 1.0647 |
| `chacha20` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 17760.868 | 1.0978 |
| `chacha20` | all thirteen cells | `nurl.native.march-native` | 1602.145 | 1.0002 |
| `poly1305` | native, default flags: NURL / C / Rust | `nurl.native` | 2431.491 | 2.8149 |
| `poly1305` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 2330.644 | 2.9462 |
| `poly1305` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 6844.339 | 1.0004 |
| `poly1305` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 29045.117 | 1.0610 |
| `poly1305` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 14306.399 | 1.0355 |
| `poly1305` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 15219.659 | 2.0247 |
| `poly1305` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 14306.399 | 2.0302 |
| `poly1305` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 14814.925 | 2.3185 |
| `poly1305` | all thirteen cells | `nurl.native.march-native` | 2330.644 | 1.0433 |
| `blake2b` | native, default flags: NURL / C / Rust | `nurl.native` | 20094.536 | 1.5979 |
| `blake2b` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 20467.537 | 1.4140 |
| `blake2b` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 20087.808 | 1.5985 |
| `blake2b` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 22567.365 | 1.5706 |
| `blake2b` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 27597.259 | 1.4545 |
| `blake2b` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 22567.365 | 1.2229 |
| `blake2b` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 35444.500 | 1.1325 |
| `blake2b` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 44455.857 | 1.1345 |
| `blake2b` | all thirteen cells | `nurl.native.dispatch-off` | 20087.808 | 1.0003 |
| `sha512` | native, default flags: NURL / C / Rust | `nurl.native` | 18759.674 | 1.0595 |
| `sha512` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 17004.067 | 1.0490 |
| `sha512` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 18765.973 | 1.0591 |
| `sha512` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 22486.260 | 1.0384 |
| `sha512` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 22596.412 | 1.0805 |
| `sha512` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 22486.260 | 1.0049 |
| `sha512` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 23349.473 | 1.0457 |
| `sha512` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 23806.321 | 1.0680 |
| `sha512` | all thirteen cells | `nurl.native.march-native` | 17004.067 | 1.0490 |
| `x25519` | native, default flags: NURL / C / Rust | `nurl.native` | 13300.812 | 1.6673 |
| `x25519` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 13566.307 | 1.6208 |
| `x25519` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 16982.903 | 1.3058 |
| `x25519` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 104542.260 | 1.2828 |
| `x25519` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 59921.675 | 1.0001 |
| `x25519` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 60014.252 | 1.7420 |
| `x25519` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 59928.878 | 2.2377 |
| `x25519` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 59921.675 | 2.8963 |
| `x25519` | all thirteen cells | `nurl.native` | 13300.812 | 1.0200 |

## Per benchmark

Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak
RSS: median over the timed runs; floor: median wall of the same cell built from the
empty program, measured in the same rounds.

### `lcg`

20M-step 64-bit LCG + xorshift. Part 12 (`amd-avx512ifma-vaes-sha-adx`). Output: `3091211205866336910`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 14462.648 | 13693.608 | 14624.929 | 1.0077 | 14461.821 | 1412 | 0.592 |
| `nurl.native.dispatch-off` | ok | 10 | 14352.449 | 13739.560 | 14582.053 | 1.0000 | 14351.367 | 1388 | 0.583 |
| `nurl.native.march-native` | ok | 10 | 14449.213 | 13860.039 | 14584.245 | 1.0067 | 14448.151 | 1414 | 0.601 |
| `c.native` | ok | 10 | 14448.192 | 13698.147 | 14691.830 | 1.0067 | 14446.548 | 1714 | 0.641 |
| `c.native.march-native` | ok | 10 | 14574.609 | 13828.637 | 14713.332 | 1.0155 | 14573.592 | 1752 | 0.643 |
| `rust.native` | ok | 10 | 14413.725 | 13583.563 | 14714.191 | 1.0043 | 14412.731 | 2168 | 0.856 |
| `rust.native.march-native` | ok | 10 | 14525.553 | 13711.493 | 14710.031 | 1.0121 | 14523.999 | 2060 | 0.869 |
| `nurl.wasm.wasmtime` | ok | 10 | 14485.261 | 13818.522 | 14663.513 | 1.0093 | 14500.279 | 42578 | 7.544 |
| `nurl.wasm.nwasm` | ok | 10 | 14444.957 | 13840.443 | 14550.596 | 1.0064 | 14444.119 | 3924 | 1.864 |
| `c.wasm.wasmtime` | ok | 10 | 14462.998 | 13848.563 | 14621.377 | 1.0077 | 14473.047 | 43594 | 4.872 |
| `c.wasm.nwasm` | ok | 10 | 14485.423 | 13811.871 | 14666.668 | 1.0093 | 14484.519 | 5864 | 1.609 |
| `rust.wasm.wasmtime` | ok | 10 | 14509.229 | 13940.453 | 14707.747 | 1.0109 | 14552.015 | 40716 | 21.968 |
| `rust.wasm.nwasm` | ok | 10 | 14479.828 | 13898.680 | 14654.315 | 1.0089 | 14478.680 | 6440 | 2.785 |

### `packet_classifier`

25M unpredictable branches. Part 15 (`amd-avx2-vaes-sha-adx`). Output: `3803536411`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 27216.193 | 27190.865 | 27350.820 | 1.1637 | 27213.112 | 1414 | 0.748 |
| `nurl.native.dispatch-off` | ok | 10 | 27215.879 | 27189.651 | 27361.796 | 1.1636 | 27214.213 | 1416 | 0.705 |
| `nurl.native.march-native` | ok | 10 | 27240.996 | 27192.637 | 27306.853 | 1.1647 | 27236.876 | 1402 | 0.718 |
| `c.native` | ok | 10 | 27273.070 | 27185.864 | 27367.778 | 1.1661 | 27271.431 | 1710 | 0.805 |
| `c.native.march-native` | ok | 10 | 27205.921 | 27191.117 | 27363.072 | 1.1632 | 27204.464 | 1750 | 0.757 |
| `rust.native` | ok | 10 | 27210.050 | 27191.605 | 27324.041 | 1.1634 | 27207.907 | 2078 | 0.978 |
| `rust.native.march-native` | ok | 10 | 27203.201 | 27189.679 | 27346.523 | 1.1631 | 27201.501 | 2180 | 0.969 |
| `nurl.wasm.wasmtime` | ok | 10 | 25320.659 | 25279.040 | 25420.377 | 1.0826 | 25346.277 | 44164 | 10.915 |
| `nurl.wasm.nwasm` | ok | 10 | 23389.260 | 23313.175 | 23424.624 | 1.0000 | 23386.667 | 3866 | 2.512 |
| `c.wasm.wasmtime` | ok | 10 | 25339.382 | 25279.399 | 25456.766 | 1.0834 | 25355.323 | 40544 | 6.274 |
| `c.wasm.nwasm` | ok | 10 | 23388.525 | 23317.737 | 23446.379 | 1.0000 | 23385.153 | 5872 | 2.265 |
| `rust.wasm.wasmtime` | ok | 10 | 25319.731 | 25284.335 | 25412.128 | 1.0826 | 25381.636 | 40460 | 34.820 |
| `rust.wasm.nwasm` | ok | 10 | 23398.464 | 23324.305 | 23469.813 | 1.0004 | 23396.966 | 6422 | 4.327 |

### `ring_write`

20M ring-buffer stores. Part 19 (`amd-avx512ifma-vaes-sha-adx`). Output: `3174345333472594499`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 19713.883 | 18081.699 | 20259.048 | 1.0943 | 19713.080 | 1416 | 0.667 |
| `nurl.native.dispatch-off` | ok | 10 | 19385.199 | 18151.875 | 20523.828 | 1.0760 | 19384.516 | 1414 | 0.641 |
| `nurl.native.march-native` | ok | 10 | 18015.874 | 17078.829 | 18584.780 | 1.0000 | 18015.020 | 1416 | 0.666 |
| `c.native` | ok | 10 | 19299.947 | 17782.916 | 20562.876 | 1.0713 | 19299.600 | 1746 | 0.695 |
| `c.native.march-native` | ok | 10 | 18127.194 | 17422.301 | 19370.526 | 1.0062 | 18126.367 | 1758 | 0.704 |
| `rust.native` | ok | 10 | 19324.984 | 17989.574 | 20478.293 | 1.0727 | 19323.959 | 2074 | 0.923 |
| `rust.native.march-native` | ok | 10 | 18071.062 | 17163.291 | 19290.436 | 1.0031 | 18070.645 | 2160 | 0.884 |
| `nurl.wasm.wasmtime` | ok | 10 | 23915.531 | 22729.661 | 24989.575 | 1.3275 | 23936.491 | 43430 | 9.007 |
| `nurl.wasm.nwasm` | ok | 10 | 19888.429 | 19551.541 | 21846.214 | 1.1039 | 19887.678 | 3886 | 2.155 |
| `c.wasm.wasmtime` | ok | 10 | 23961.027 | 22621.967 | 25473.583 | 1.3300 | 23974.703 | 43412 | 5.097 |
| `c.wasm.nwasm` | ok | 10 | 20465.582 | 19618.021 | 22240.198 | 1.1360 | 20464.928 | 5892 | 1.745 |
| `rust.wasm.wasmtime` | ok | 10 | 24083.903 | 22056.316 | 25263.918 | 1.3368 | 24146.402 | 43364 | 28.782 |
| `rust.wasm.nwasm` | ok | 10 | 20980.187 | 19509.099 | 21828.092 | 1.1645 | 20979.118 | 6426 | 3.270 |

### `histogram_bins`

20M binned increments. Part 10 (`amd-avx512ifma-vaes-sha-adx`). Output: `7982487919`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 16555.812 | 16552.592 | 16573.678 | 1.0118 | 16554.732 | 1410 | 0.611 |
| `nurl.native.dispatch-off` | ok | 10 | 16557.584 | 16552.483 | 16571.157 | 1.0119 | 16556.674 | 1416 | 0.584 |
| `nurl.native.march-native` | ok | 10 | 16368.469 | 16359.448 | 16389.628 | 1.0003 | 16367.490 | 1402 | 0.619 |
| `c.native` | ok | 10 | 16562.954 | 16551.153 | 16601.767 | 1.0122 | 16561.609 | 1806 | 0.646 |
| `c.native.march-native` | ok | 10 | 16363.806 | 16360.790 | 16381.557 | 1.0001 | 16362.858 | 1798 | 0.638 |
| `rust.native` | ok | 10 | 16556.762 | 16551.839 | 16592.222 | 1.0119 | 16555.730 | 2036 | 0.837 |
| `rust.native.march-native` | ok | 10 | 16362.787 | 16359.050 | 16377.916 | 1.0000 | 16361.792 | 2110 | 0.822 |
| `nurl.wasm.wasmtime` | ok | 10 | 21668.257 | 21642.700 | 27283.294 | 1.3242 | 21687.791 | 40596 | 9.003 |
| `nurl.wasm.nwasm` | ok | 10 | 17021.847 | 17008.660 | 17049.711 | 1.0403 | 17020.847 | 3946 | 1.869 |
| `c.wasm.wasmtime` | ok | 10 | 19764.466 | 19755.858 | 19788.753 | 1.2079 | 19776.671 | 40456 | 4.926 |
| `c.wasm.nwasm` | ok | 10 | 17404.296 | 17380.000 | 17416.038 | 1.0637 | 17403.251 | 5832 | 1.551 |
| `rust.wasm.wasmtime` | ok | 10 | 20927.727 | 20897.248 | 20957.494 | 1.2790 | 20983.913 | 40770 | 28.555 |
| `rust.wasm.nwasm` | ok | 10 | 17017.784 | 17012.171 | 17027.752 | 1.0400 | 17016.749 | 6432 | 3.367 |

### `prefix_scan`

1M 16-wide prefix scans. Part 18 (`amd-avx512ifma-vaes-sha-adx`). Output: `3395853589`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 8820.276 | 8811.665 | 8825.460 | 3.2224 | 8819.861 | 1416 | 0.586 |
| `nurl.native.dispatch-off` | ok | 10 | 8822.210 | 8814.215 | 8829.757 | 3.2231 | 8821.645 | 1416 | 0.594 |
| `nurl.native.march-native` | ok | 10 | 8790.516 | 8786.637 | 8810.603 | 3.2116 | 8790.000 | 1416 | 0.600 |
| `c.native` | ok | 10 | 8813.787 | 8808.766 | 8829.365 | 3.2201 | 8813.235 | 1764 | 0.641 |
| `c.native.march-native` | ok | 10 | 8792.043 | 8786.719 | 8811.460 | 3.2121 | 8791.316 | 1796 | 0.634 |
| `rust.native` | ok | 10 | 8811.517 | 8808.168 | 8819.897 | 3.2192 | 8811.059 | 2142 | 0.823 |
| `rust.native.march-native` | ok | 10 | 8787.119 | 8782.525 | 8791.994 | 3.2103 | 8786.672 | 2136 | 0.818 |
| `nurl.wasm.wasmtime` | ok | 10 | 3712.084 | 3709.282 | 3714.970 | 1.3562 | 3730.847 | 42520 | 8.673 |
| `nurl.wasm.nwasm` | ok | 10 | 2737.154 | 2732.717 | 2753.404 | 1.0000 | 2736.904 | 4002 | 1.753 |
| `c.wasm.wasmtime` | ok | 10 | 3613.326 | 3608.641 | 3626.018 | 1.3201 | 3627.471 | 43552 | 4.524 |
| `c.wasm.nwasm` | ok | 10 | 3611.406 | 3608.497 | 3619.985 | 1.3194 | 3611.079 | 5872 | 1.520 |
| `rust.wasm.wasmtime` | ok | 10 | 3717.176 | 3710.456 | 3736.913 | 1.3580 | 3772.836 | 43840 | 25.029 |
| `rust.wasm.nwasm` | ok | 10 | 2742.609 | 2737.278 | 2767.829 | 1.0020 | 2742.375 | 6430 | 3.014 |

### `binary_search`

5M lower-bound searches. Part 0 (`amd-avx2-vaes-sha-adx`). Output: `904118933`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 17844.683 | 17797.163 | 17942.324 | 1.1629 | 17843.360 | 1388 | 0.717 |
| `nurl.native.dispatch-off` | ok | 10 | 17823.342 | 17758.081 | 18090.039 | 1.1615 | 17822.514 | 1400 | 0.703 |
| `nurl.native.march-native` | ok | 10 | 15345.349 | 14783.861 | 15652.964 | 1.0000 | 15344.227 | 1416 | 0.716 |
| `c.native` | ok | 10 | 17821.623 | 17761.079 | 17968.819 | 1.1614 | 17820.558 | 1704 | 0.758 |
| `c.native.march-native` | ok | 10 | 17875.632 | 17594.956 | 18119.876 | 1.1649 | 17874.319 | 1772 | 0.755 |
| `rust.native` | ok | 10 | 18225.223 | 18181.465 | 18277.694 | 1.1877 | 18224.138 | 2116 | 0.986 |
| `rust.native.march-native` | ok | 10 | 17847.732 | 17778.472 | 18007.930 | 1.1631 | 17846.477 | 2156 | 0.960 |
| `nurl.wasm.wasmtime` | ok | 10 | 28673.547 | 28639.110 | 28699.521 | 1.8685 | 28695.633 | 42182 | 11.555 |
| `nurl.wasm.nwasm` | ok | 10 | 24035.956 | 24015.908 | 24057.799 | 1.5663 | 24033.126 | 3884 | 2.266 |
| `c.wasm.wasmtime` | ok | 10 | 30044.054 | 30005.896 | 30068.421 | 1.9579 | 30058.202 | 40366 | 7.113 |
| `c.wasm.nwasm` | ok | 10 | 24318.221 | 24294.944 | 24373.377 | 1.5847 | 24316.766 | 5880 | 2.051 |
| `rust.wasm.wasmtime` | ok | 10 | 29594.440 | 29574.902 | 30081.586 | 1.9286 | 29669.050 | 43724 | 37.050 |
| `rust.wasm.nwasm` | ok | 10 | 25662.781 | 25636.542 | 25688.168 | 1.6723 | 25660.762 | 6498 | 4.260 |

### `sort_window`

2M 8-element bubble sorts. Part 23 (`amd-avx2-vaes-sha-adx`). Output: `3475051954`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 12754.981 | 12748.540 | 12786.754 | 1.0250 | 12753.945 | 1414 | 0.724 |
| `nurl.native.dispatch-off` | ok | 10 | 12753.301 | 12746.176 | 12780.105 | 1.0248 | 12752.255 | 1400 | 0.739 |
| `nurl.native.march-native` | ok | 10 | 12447.632 | 12439.812 | 12485.289 | 1.0003 | 12446.603 | 1416 | 0.747 |
| `c.native` | ok | 10 | 33500.929 | 33463.336 | 34822.655 | 2.6921 | 33498.605 | 1704 | 0.778 |
| `c.native.march-native` | ok | 10 | 33989.044 | 33914.285 | 34117.613 | 2.7313 | 33986.383 | 1698 | 0.752 |
| `rust.native` | ok | 10 | 12444.329 | 12440.274 | 12475.420 | 1.0000 | 12443.191 | 2040 | 1.018 |
| `rust.native.march-native` | ok | 10 | 12447.036 | 12441.352 | 12458.116 | 1.0002 | 12446.081 | 2154 | 0.976 |
| `nurl.wasm.wasmtime` | ok | 10 | 19255.977 | 19179.256 | 19381.998 | 1.5474 | 19280.127 | 43760 | 11.340 |
| `nurl.wasm.nwasm` | ok | 10 | 22143.549 | 22113.501 | 22194.467 | 1.7794 | 22138.129 | 3986 | 2.605 |
| `c.wasm.wasmtime` | ok | 10 | 14777.630 | 14769.761 | 14823.241 | 1.1875 | 14795.859 | 40660 | 5.577 |
| `c.wasm.nwasm` | ok | 10 | 21135.138 | 21095.270 | 21155.059 | 1.6984 | 21133.592 | 5760 | 2.077 |
| `rust.wasm.wasmtime` | ok | 10 | 14360.632 | 14346.116 | 14375.377 | 1.1540 | 14431.231 | 43826 | 34.325 |
| `rust.wasm.nwasm` | ok | 10 | 20161.279 | 20142.355 | 20176.512 | 1.6201 | 20159.654 | 6426 | 4.552 |

### `bloom_filter`

4M Bloom-filter queries. Part 2 (`amd-avx512ifma-vaes-sha-adx`). Output: `1176287396`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 6384.497 | 6322.887 | 6684.902 | 1.1251 | 6383.999 | 1416 | 0.622 |
| `nurl.native.dispatch-off` | ok | 10 | 6400.654 | 6221.151 | 6680.818 | 1.1280 | 6399.194 | 1412 | 0.634 |
| `nurl.native.march-native` | ok | 10 | 6410.685 | 6123.637 | 6712.732 | 1.1297 | 6410.263 | 1412 | 0.620 |
| `c.native` | ok | 10 | 7640.181 | 7226.685 | 8098.038 | 1.3464 | 7639.651 | 1742 | 0.707 |
| `c.native.march-native` | ok | 10 | 6262.435 | 5929.332 | 6460.849 | 1.1036 | 6262.038 | 1802 | 0.654 |
| `rust.native` | ok | 10 | 7679.377 | 7330.254 | 7809.708 | 1.3533 | 7678.808 | 2144 | 0.902 |
| `rust.native.march-native` | ok | 10 | 6066.954 | 5734.220 | 6267.613 | 1.0692 | 6066.566 | 2074 | 0.869 |
| `nurl.wasm.wasmtime` | ok | 10 | 7026.680 | 6938.303 | 7341.428 | 1.2383 | 7045.481 | 40912 | 8.591 |
| `nurl.wasm.nwasm` | ok | 10 | 5698.829 | 5325.614 | 5902.650 | 1.0043 | 5698.500 | 3988 | 1.962 |
| `c.wasm.wasmtime` | ok | 10 | 7290.897 | 6867.341 | 7562.491 | 1.2849 | 7306.068 | 41552 | 5.839 |
| `c.wasm.nwasm` | ok | 10 | 5701.918 | 5374.525 | 5927.067 | 1.0048 | 5701.518 | 5770 | 1.667 |
| `rust.wasm.wasmtime` | ok | 10 | 6806.700 | 6412.144 | 7212.657 | 1.1995 | 6866.137 | 40766 | 28.787 |
| `rust.wasm.nwasm` | ok | 10 | 5674.451 | 5410.108 | 5926.138 | 1.0000 | 5674.095 | 6426 | 3.141 |

### `hash_join`

5M hash-table probes. Part 9 (`intel-avx512ifma-vaes-sha-adx`). Output: `0`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 8878.184 | 8859.062 | 8938.082 | 1.0000 | 8877.691 | 1424 | 0.715 |
| `nurl.native.dispatch-off` | ok | 10 | 8896.973 | 8856.271 | 8957.307 | 1.0021 | 8896.504 | 1424 | 0.651 |
| `nurl.native.march-native` | ok | 10 | 9762.902 | 9744.733 | 9818.151 | 1.0997 | 9762.399 | 1402 | 0.692 |
| `c.native` | ok | 10 | 10101.991 | 10077.632 | 10160.194 | 1.1378 | 10101.410 | 1820 | 0.708 |
| `c.native.march-native` | ok | 10 | 9626.117 | 9594.720 | 9672.695 | 1.0842 | 9625.477 | 1704 | 0.616 |
| `rust.native` | ok | 10 | 9774.643 | 9748.716 | 9803.258 | 1.1010 | 9774.035 | 2172 | 0.871 |
| `rust.native.march-native` | ok | 10 | 9721.304 | 9698.740 | 9748.936 | 1.0950 | 9720.821 | 2138 | 0.773 |
| `nurl.wasm.wasmtime` | ok | 10 | 15955.940 | 15926.890 | 16148.881 | 1.7972 | 15977.083 | 43864 | 7.678 |
| `nurl.wasm.nwasm` | ok | 10 | 14042.087 | 14009.973 | 14088.902 | 1.5816 | 14041.337 | 4102 | 1.608 |
| `c.wasm.wasmtime` | ok | 10 | 13154.168 | 13117.660 | 13255.577 | 1.4816 | 13167.987 | 40660 | 4.507 |
| `c.wasm.nwasm` | ok | 10 | 14072.508 | 14042.027 | 14125.027 | 1.5851 | 14071.882 | 5956 | 1.493 |
| `rust.wasm.wasmtime` | ok | 10 | 16278.686 | 16252.780 | 16337.651 | 1.8336 | 16328.703 | 43460 | 25.912 |
| `rust.wasm.nwasm` | ok | 10 | 13920.037 | 13881.470 | 13976.527 | 1.5679 | 13919.291 | 6534 | 2.417 |

### `sieve`

Sieve of Eratosthenes to 10M. Part 22 (`amd-avx2-vaes-sha-adx`). Output: `332289500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 8915.611 | 7964.676 | 9087.962 | 1.1841 | 8914.172 | 11272 | 0.720 |
| `nurl.native.dispatch-off` | ok | 10 | 8901.630 | 8850.116 | 9056.914 | 1.1822 | 8900.183 | 11272 | 0.736 |
| `nurl.native.march-native` | ok | 10 | 8171.345 | 7303.275 | 8384.696 | 1.0852 | 8170.728 | 11270 | 0.749 |
| `c.native` | ok | 10 | 8907.097 | 7983.794 | 9277.564 | 1.1829 | 8906.269 | 11524 | 0.787 |
| `c.native.march-native` | ok | 10 | 8654.996 | 8603.266 | 8716.670 | 1.1495 | 8654.227 | 11510 | 0.808 |
| `rust.native` | ok | 10 | 8873.036 | 7949.792 | 9406.405 | 1.1784 | 8872.270 | 11850 | 1.026 |
| `rust.native.march-native` | ok | 10 | 7529.622 | 7496.099 | 7701.447 | 1.0000 | 7528.883 | 11838 | 0.969 |
| `nurl.wasm.wasmtime` | ok | 10 | 10177.178 | 10095.683 | 10258.686 | 1.3516 | 10205.793 | 50710 | 10.476 |
| `nurl.wasm.nwasm` | ok | 10 | 12224.141 | 12144.818 | 12349.125 | 1.6235 | 12222.808 | 13714 | 2.269 |
| `c.wasm.wasmtime` | ok | 10 | 12668.397 | 12627.671 | 12835.701 | 1.6825 | 12684.138 | 51350 | 6.406 |
| `c.wasm.nwasm` | ok | 10 | 12516.913 | 11740.694 | 12607.368 | 1.6624 | 12515.459 | 15536 | 2.134 |
| `rust.wasm.wasmtime` | ok | 10 | 12482.073 | 11766.260 | 12780.101 | 1.6577 | 12552.751 | 53170 | 37.299 |
| `rust.wasm.nwasm` | ok | 10 | 10029.957 | 9990.753 | 10453.201 | 1.3321 | 10028.586 | 16200 | 4.247 |

### `fib`

Recursive fib(35). Part 8 (`amd-avx512ifma-vaes-sha-adx`). Output: `4613732500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 9226.844 | 8883.766 | 9333.226 | 1.0040 | 9226.317 | 1416 | 0.610 |
| `nurl.native.dispatch-off` | ok | 10 | 9190.128 | 8779.224 | 9322.337 | 1.0000 | 9189.592 | 1416 | 0.571 |
| `nurl.native.march-native` | ok | 10 | 9243.917 | 8980.956 | 9488.888 | 1.0059 | 9243.345 | 1400 | 0.604 |
| `c.native` | ok | 10 | 9548.576 | 9125.742 | 9745.847 | 1.0390 | 9547.815 | 1752 | 0.644 |
| `c.native.march-native` | ok | 10 | 9578.258 | 9132.171 | 9668.426 | 1.0422 | 9577.740 | 1752 | 0.618 |
| `rust.native` | ok | 10 | 9446.873 | 9044.114 | 9627.426 | 1.0279 | 9446.274 | 2138 | 0.838 |
| `rust.native.march-native` | ok | 10 | 9429.445 | 9048.475 | 9550.318 | 1.0260 | 9428.962 | 2022 | 0.848 |
| `nurl.wasm.wasmtime` | ok | 10 | 11703.362 | 11357.335 | 12037.954 | 1.2735 | 11722.358 | 43150 | 7.224 |
| `nurl.wasm.nwasm` | ok | 10 | 9704.349 | 9394.509 | 10063.041 | 1.0560 | 9703.699 | 3944 | 1.697 |
| `c.wasm.wasmtime` | ok | 10 | 12017.280 | 11585.999 | 12354.138 | 1.3076 | 12027.931 | 41674 | 4.871 |
| `c.wasm.nwasm` | ok | 10 | 9735.240 | 9283.290 | 9918.055 | 1.0593 | 9734.716 | 5880 | 1.485 |
| `rust.wasm.wasmtime` | ok | 10 | 10952.621 | 10582.928 | 11230.437 | 1.1918 | 10998.141 | 43296 | 22.304 |
| `rust.wasm.nwasm` | ok | 10 | 9728.514 | 9314.867 | 9977.756 | 1.0586 | 9727.987 | 6406 | 2.744 |

### `collatz`

Longest Collatz chain below 100k. Part 5 (`intel-avx512ifma-vaes-sha-adx`). Output: `744`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 9262.600 | 9249.242 | 9357.270 | 1.0449 | 9261.903 | 1414 | 0.696 |
| `nurl.native.dispatch-off` | ok | 10 | 9262.701 | 9247.212 | 9350.562 | 1.0450 | 9262.191 | 1416 | 0.635 |
| `nurl.native.march-native` | ok | 10 | 8897.494 | 8880.392 | 8903.868 | 1.0038 | 8896.864 | 1412 | 0.707 |
| `c.native` | ok | 10 | 9323.419 | 9316.689 | 9417.210 | 1.0518 | 9322.708 | 1704 | 0.693 |
| `c.native.march-native` | ok | 10 | 8864.193 | 8852.316 | 8955.367 | 1.0000 | 8863.578 | 1810 | 0.638 |
| `rust.native` | ok | 10 | 9195.309 | 9187.914 | 9297.036 | 1.0374 | 9194.635 | 2108 | 0.854 |
| `rust.native.march-native` | ok | 10 | 8891.981 | 8880.251 | 8968.057 | 1.0031 | 8891.541 | 2168 | 0.734 |
| `nurl.wasm.wasmtime` | ok | 10 | 11583.933 | 11574.201 | 11753.775 | 1.3068 | 11603.922 | 40772 | 7.406 |
| `nurl.wasm.nwasm` | ok | 10 | 10779.844 | 10771.534 | 10888.805 | 1.2161 | 10779.023 | 3970 | 1.543 |
| `c.wasm.wasmtime` | ok | 10 | 11608.180 | 11603.716 | 11697.899 | 1.3096 | 11620.987 | 40458 | 4.456 |
| `c.wasm.nwasm` | ok | 10 | 10653.647 | 10646.908 | 10763.638 | 1.2019 | 10652.952 | 5876 | 1.421 |
| `rust.wasm.wasmtime` | ok | 10 | 11593.090 | 11581.412 | 11709.444 | 1.3079 | 11643.650 | 43632 | 24.338 |
| `rust.wasm.nwasm` | ok | 10 | 10788.911 | 10780.371 | 10876.729 | 1.2171 | 10788.055 | 6402 | 2.420 |

### `matmul`

256x256 integer matrix product. Part 13 (`amd-avx2-vaes-sha-adx`). Output: `196607939`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 15563.381 | 15534.066 | 15603.893 | 1.4255 | 15562.206 | 2948 | 0.725 |
| `nurl.native.dispatch-off` | ok | 10 | 15594.831 | 15483.980 | 15650.059 | 1.4284 | 15590.804 | 2796 | 0.792 |
| `nurl.native.march-native` | ok | 10 | 17943.546 | 17861.933 | 18086.548 | 1.6435 | 17941.396 | 2796 | 0.715 |
| `c.native` | ok | 10 | 15544.917 | 15473.789 | 15648.928 | 1.4238 | 15543.668 | 3254 | 0.783 |
| `c.native.march-native` | ok | 10 | 17962.422 | 17770.486 | 18144.049 | 1.6452 | 17961.145 | 3224 | 0.774 |
| `rust.native` | ok | 10 | 15517.661 | 15435.255 | 15645.686 | 1.4213 | 15516.589 | 3634 | 1.036 |
| `rust.native.march-native` | ok | 10 | 17956.333 | 17907.945 | 18202.063 | 1.6447 | 17955.369 | 3708 | 1.146 |
| `nurl.wasm.wasmtime` | ok | 10 | 14861.071 | 14765.329 | 14951.283 | 1.3612 | 14884.837 | 42432 | 11.475 |
| `nurl.wasm.nwasm` | ok | 10 | 13084.080 | 13023.355 | 13144.169 | 1.1984 | 13082.951 | 5532 | 2.242 |
| `c.wasm.wasmtime` | ok | 10 | 13066.336 | 13042.551 | 13150.276 | 1.1968 | 13084.886 | 43200 | 6.497 |
| `c.wasm.nwasm` | ok | 10 | 10917.869 | 10899.226 | 10944.271 | 1.0000 | 10917.103 | 7406 | 2.185 |
| `rust.wasm.wasmtime` | ok | 10 | 12172.953 | 12136.268 | 12281.076 | 1.1150 | 12247.300 | 43410 | 33.183 |
| `rust.wasm.nwasm` | ok | 10 | 11230.051 | 11202.646 | 11253.190 | 1.0286 | 11228.810 | 7900 | 4.449 |

### `json_parse`

20 parses of a 64 KB document. Part 11 (`amd-avx512ifma-vaes-sha-adx`). Output: `10000`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 1111.816 | 1070.526 | 1147.051 | 1.0070 | 1111.624 | 2084 | 0.574 |
| `nurl.native.dispatch-off` | ok | 10 | 1120.085 | 1087.195 | 1156.209 | 1.0145 | 1119.957 | 2084 | 0.550 |
| `nurl.native.march-native` | ok | 10 | 1104.071 | 1066.028 | 1181.358 | 1.0000 | 1103.908 | 2084 | 0.582 |
| `c.native` | ok | 10 | 2917.619 | 2860.061 | 3006.333 | 2.6426 | 2917.360 | 2202 | 0.615 |
| `c.native.march-native` | ok | 10 | 2881.723 | 2819.169 | 2972.879 | 2.6101 | 2881.455 | 2208 | 0.604 |
| `rust.native` | ok | 10 | 4335.795 | 4299.006 | 4483.722 | 3.9271 | 4334.818 | 2772 | 0.812 |
| `rust.native.march-native` | ok | 10 | 4351.297 | 4275.385 | 4479.956 | 3.9411 | 4350.950 | 2784 | 0.780 |
| `nurl.wasm.wasmtime` | ok | 10 | 3150.459 | 3066.248 | 3243.869 | 2.8535 | 3185.416 | 44662 | 7.343 |
| `nurl.wasm.nwasm` | ok | 10 | 3082.714 | 3010.436 | 3129.746 | 2.7921 | 3082.106 | 6114 | 1.680 |
| `c.wasm.wasmtime` | ok | 10 | 1434.864 | 1398.043 | 1610.492 | 1.2996 | 1454.829 | 42040 | 5.026 |
| `c.wasm.nwasm` | ok | 10 | 1381.532 | 1350.730 | 1441.239 | 1.2513 | 1381.146 | 6894 | 1.443 |
| `rust.wasm.wasmtime` | ok | 10 | 3107.358 | 2996.613 | 3175.211 | 2.8145 | 3167.076 | 41542 | 21.143 |
| `rust.wasm.nwasm` | ok | 10 | 2925.436 | 2852.567 | 3000.530 | 2.6497 | 2925.072 | 7390 | 2.753 |

### `nbody`

500k n-body integration steps. Part 14 (`intel-avx512ifma-vaes-sha-adx`). Output: `4595257639126130921`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 17072.067 | 17058.264 | 17129.405 | 1.0866 | 17071.008 | 1416 | 0.623 |
| `nurl.native.dispatch-off` | ok | 10 | 17063.659 | 17059.274 | 17088.122 | 1.0860 | 17062.674 | 1400 | 0.609 |
| `nurl.native.march-native` | ok | 10 | 18043.728 | 18036.762 | 18095.471 | 1.1484 | 18042.691 | 1388 | 0.639 |
| `c.native` | ok | 10 | 17057.756 | 16901.931 | 17099.418 | 1.0857 | 17055.986 | 1756 | 0.644 |
| `c.native.march-native` | ok | 10 | 17985.587 | 17838.287 | 18027.598 | 1.1447 | 17984.448 | 1714 | 0.667 |
| `rust.native` | ok | 10 | 15711.711 | 15696.924 | 15745.679 | 1.0000 | 15710.628 | 2164 | 0.807 |
| `rust.native.march-native` | ok | 10 | 15918.796 | 15875.722 | 15952.518 | 1.0132 | 15917.951 | 2160 | 0.797 |
| `nurl.wasm.wasmtime` | ok | 10 | 17984.687 | 17966.270 | 17997.994 | 1.1447 | 18009.596 | 42694 | 9.925 |
| `nurl.wasm.nwasm` | ok | 10 | 20036.160 | 20023.488 | 20091.680 | 1.2752 | 20033.819 | 3992 | 2.497 |
| `c.wasm.wasmtime` | ok | 10 | 17025.272 | 17007.800 | 17046.482 | 1.0836 | 17043.037 | 41930 | 5.526 |
| `c.wasm.nwasm` | ok | 10 | 16786.256 | 16771.704 | 16801.285 | 1.0684 | 16785.544 | 5878 | 1.530 |
| `rust.wasm.wasmtime` | ok | 10 | 17643.881 | 17618.283 | 17662.747 | 1.1230 | 17716.357 | 40822 | 33.837 |
| `rust.wasm.nwasm` | ok | 10 | 17916.735 | 17908.401 | 17944.620 | 1.1403 | 17915.572 | 6400 | 3.428 |

### `safe_record_array`

10M by-value record updates in a Vec. Part 20 (`amd-avx512ifma-vaes-sha-adx`). Output: `493282795038660272`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 22279.316 | 21856.205 | 22475.567 | 1.1220 | 22277.226 | 1542 | 0.597 |
| `nurl.native.dispatch-off` | ok | 10 | 22127.713 | 21447.966 | 22819.508 | 1.1144 | 22125.829 | 1542 | 0.597 |
| `nurl.native.march-native` | ok | 10 | 22978.559 | 22225.488 | 23461.779 | 1.1572 | 22976.159 | 1564 | 0.607 |
| `c.native` | ok | 10 | 19856.359 | 19216.475 | 20478.793 | 1.0000 | 19854.566 | 1822 | 0.622 |
| `c.native.march-native` | ok | 10 | 20161.894 | 19436.561 | 20379.948 | 1.0154 | 20160.100 | 1836 | 0.618 |
| `rust.native` | ok | 10 | 21682.808 | 20765.196 | 22122.201 | 1.0920 | 21681.213 | 2270 | 0.841 |
| `rust.native.march-native` | ok | 10 | 22459.937 | 21741.764 | 22979.035 | 1.1311 | 22458.165 | 2272 | 0.835 |
| `nurl.wasm.wasmtime` | ok | 10 | 26045.497 | 25510.834 | 26319.671 | 1.3117 | 26070.435 | 45380 | 8.135 |
| `nurl.wasm.nwasm` | ok | 10 | 28466.775 | 28137.891 | 28837.444 | 1.4336 | 28464.114 | 4294 | 1.750 |
| `c.wasm.wasmtime` | ok | 10 | 25893.988 | 25326.020 | 26385.794 | 1.3041 | 25903.717 | 41630 | 4.788 |
| `c.wasm.nwasm` | ok | 10 | 26536.103 | 25986.908 | 27030.454 | 1.3364 | 26533.871 | 5982 | 1.532 |
| `rust.wasm.wasmtime` | ok | 10 | 25237.656 | 24414.179 | 25481.406 | 1.2710 | 25278.445 | 43114 | 21.181 |
| `rust.wasm.nwasm` | ok | 10 | 29121.399 | 27999.930 | 29758.471 | 1.4666 | 29119.171 | 6566 | 2.886 |

### `payload_state_machine`

10M events through an enum/result state machine. Part 16 (`intel-avx512ifma-vaes-sha-adx`). Output: `5347458162351205441`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 36776.684 | 36747.466 | 36838.230 | 1.0983 | 36777.213 | 1392 | 0.609 |
| `nurl.native.dispatch-off` | ok | 10 | 36794.767 | 36748.092 | 36817.400 | 1.0989 | 36794.020 | 1426 | 0.545 |
| `nurl.native.march-native` | ok | 10 | 36764.970 | 36745.817 | 36802.722 | 1.0980 | 36765.041 | 1392 | 0.593 |
| `c.native` | ok | 10 | 34950.320 | 34921.811 | 34984.479 | 1.0438 | 34949.709 | 1700 | 0.623 |
| `c.native.march-native` | ok | 10 | 34926.322 | 34910.853 | 34948.757 | 1.0431 | 34926.768 | 1748 | 0.600 |
| `rust.native` | ok | 10 | 33483.964 | 33463.189 | 33523.998 | 1.0000 | 33483.643 | 2204 | 0.766 |
| `rust.native.march-native` | ok | 10 | 33518.808 | 33497.865 | 33577.224 | 1.0010 | 33519.404 | 2266 | 0.755 |
| `nurl.wasm.wasmtime` | ok | 10 | 77459.340 | 77397.479 | 77591.664 | 2.3133 | 77495.742 | 43228 | 8.849 |
| `nurl.wasm.nwasm` | ok | 10 | 78365.485 | 78316.587 | 89848.298 | 2.3404 | 78364.147 | 4118 | 1.855 |
| `c.wasm.wasmtime` | ok | 10 | 56346.909 | 56320.619 | 56368.237 | 1.6828 | 56364.001 | 43758 | 5.645 |
| `c.wasm.nwasm` | ok | 10 | 51527.329 | 51480.837 | 51564.143 | 1.5389 | 51527.577 | 5802 | 1.501 |
| `rust.wasm.wasmtime` | ok | 10 | 53144.014 | 53101.576 | 53181.738 | 1.5871 | 53208.421 | 43720 | 27.957 |
| `rust.wasm.nwasm` | ok | 10 | 56389.539 | 56374.155 | 56416.929 | 1.6841 | 56389.655 | 6426 | 2.751 |

### `captured_closure_queue`

10M calls through a queue of 16 closures. Part 3 (`amd-avx2-vaes-sha-adx`). Output: `7807778943232562778`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 44271.606 | 44179.412 | 44375.703 | 1.1393 | 44268.445 | 1436 | 0.745 |
| `nurl.native.dispatch-off` | ok | 10 | 44271.468 | 44241.898 | 44358.120 | 1.1393 | 44267.943 | 1418 | 0.716 |
| `nurl.native.march-native` | ok | 10 | 42760.175 | 42723.911 | 42799.322 | 1.1004 | 42758.467 | 1436 | 0.719 |
| `c.native` | ok | 10 | 42003.735 | 41829.527 | 42258.448 | 1.0810 | 42001.858 | 1728 | 0.761 |
| `c.native.march-native` | ok | 10 | 38858.108 | 38820.620 | 38899.362 | 1.0000 | 38855.869 | 1716 | 0.754 |
| `rust.native` | ok | 10 | 47155.310 | 47142.720 | 47190.161 | 1.2135 | 47153.488 | 2150 | 0.954 |
| `rust.native.march-native` | ok | 10 | 47156.363 | 47098.576 | 47193.752 | 1.2136 | 47154.202 | 2204 | 0.947 |
| `nurl.wasm.wasmtime` | ok | 10 | 68183.413 | 68063.327 | 68403.178 | 1.7547 | 68237.579 | 44932 | 10.990 |
| `nurl.wasm.nwasm` | ok | 10 | 85159.076 | 85041.654 | 85592.900 | 2.1915 | 85153.037 | 4284 | 2.370 |
| `c.wasm.wasmtime` | ok | 10 | 70437.289 | 70316.544 | 70718.550 | 1.8127 | 70459.423 | 44124 | 6.381 |
| `c.wasm.nwasm` | ok | 10 | 76491.260 | 76356.987 | 76768.925 | 1.9685 | 76487.789 | 5920 | 2.011 |
| `rust.wasm.wasmtime` | ok | 10 | 74632.077 | 74423.614 | 75905.382 | 1.9206 | 74710.940 | 42622 | 34.480 |
| `rust.wasm.nwasm` | ok | 10 | 85432.150 | 85286.980 | 85811.075 | 2.1986 | 85424.503 | 6294 | 4.049 |

### `dynamic_method_mix`

10M two-method calls on 64 trait objects. Part 7 (`intel-avx512ifma-vaes-sha-adx`). Output: `842230619483537169`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 46343.425 | 45280.056 | 47920.662 | 1.0436 | 46341.426 | 1412 | 0.602 |
| `nurl.native.dispatch-off` | ok | 10 | 46604.909 | 45335.322 | 47552.564 | 1.0495 | 46600.057 | 1412 | 0.552 |
| `nurl.native.march-native` | ok | 10 | 45196.231 | 43742.652 | 46512.455 | 1.0178 | 45192.732 | 1392 | 0.630 |
| `c.native` | ok | 10 | 45631.012 | 44457.391 | 47002.737 | 1.0276 | 45627.094 | 1838 | 0.651 |
| `c.native.march-native` | ok | 10 | 44602.889 | 43311.127 | 45585.390 | 1.0044 | 44599.595 | 1824 | 0.556 |
| `rust.native` | ok | 10 | 44405.707 | 43541.031 | 45640.316 | 1.0000 | 44400.171 | 2136 | 0.808 |
| `rust.native.march-native` | ok | 10 | 44576.829 | 43750.961 | 45766.644 | 1.0039 | 44573.947 | 2156 | 0.724 |
| `nurl.wasm.wasmtime` | ok | 10 | 73849.979 | 71374.926 | 74933.159 | 1.6631 | 73881.487 | 45056 | 8.722 |
| `nurl.wasm.nwasm` | ok | 10 | 81346.994 | 78810.834 | 85353.057 | 1.8319 | 81342.400 | 4258 | 1.788 |
| `c.wasm.wasmtime` | ok | 10 | 70693.798 | 68983.386 | 71879.316 | 1.5920 | 70707.335 | 43892 | 5.038 |
| `c.wasm.nwasm` | ok | 10 | 79161.844 | 77127.171 | 81002.580 | 1.7827 | 79156.916 | 5950 | 1.516 |
| `rust.wasm.wasmtime` | ok | 10 | 72160.745 | 70380.679 | 75582.603 | 1.6250 | 72215.808 | 44226 | 25.097 |
| `rust.wasm.nwasm` | ok | 10 | 77705.586 | 75851.668 | 81373.551 | 1.7499 | 77701.466 | 6420 | 2.762 |

### `csv_table_pipeline`

4 parses + scans of a 100k-row RFC 4180 table. Part 6 (`amd-avx512ifma-vaes-sha-adx`). Output: `1111406597239007603`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 21282.484 | 20981.759 | 21844.285 | 1.0155 | 21280.228 | 21056 | 0.610 |
| `nurl.native.dispatch-off` | ok | 10 | 21528.323 | 20854.797 | 22008.992 | 1.0272 | 21525.976 | 21056 | 0.671 |
| `nurl.native.march-native` | ok | 10 | 21525.639 | 20589.752 | 21930.980 | 1.0271 | 21522.812 | 21118 | 0.593 |
| `c.native` | ok | 10 | 33099.027 | 31440.508 | 33593.378 | 1.5793 | 33094.198 | 24912 | 0.650 |
| `c.native.march-native` | ok | 10 | 31991.847 | 30879.862 | 33134.696 | 1.5264 | 31987.518 | 24818 | 0.638 |
| `rust.native` | ok | 10 | 21385.322 | 21039.377 | 21993.873 | 1.0204 | 21382.863 | 26480 | 0.911 |
| `rust.native.march-native` | ok | 10 | 20958.526 | 20256.101 | 21617.552 | 1.0000 | 20955.936 | 26454 | 0.827 |
| `nurl.wasm.wasmtime` | ok | 10 | 41141.680 | 40655.947 | 41988.345 | 1.9630 | 41185.264 | 68870 | 7.734 |
| `nurl.wasm.nwasm` | ok | 10 | 42100.210 | 40599.102 | 42649.176 | 2.0087 | 42095.457 | 25316 | 1.929 |
| `c.wasm.wasmtime` | ok | 10 | 35929.037 | 34815.529 | 37102.006 | 1.7143 | 35943.243 | 79714 | 5.416 |
| `c.wasm.nwasm` | ok | 10 | 36642.759 | 35782.910 | 36947.366 | 1.7483 | 36637.986 | 42668 | 1.520 |
| `rust.wasm.wasmtime` | ok | 10 | 32759.045 | 31370.625 | 33739.183 | 1.5630 | 32804.703 | 80492 | 22.113 |
| `rust.wasm.nwasm` | ok | 10 | 30334.342 | 29463.313 | 31128.429 | 1.4474 | 30330.429 | 41654 | 2.742 |

### `chacha20`

ChaCha20 over 16 MiB (RFC 8439). Part 4 (`amd-avx512ifma-vaes-sha-adx`). Output: `335126746446435994`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 1602.454 | 1600.144 | 1616.042 | 1.0002 | 1602.267 | 1574 | 0.608 |
| `nurl.native.dispatch-off` | ok | 10 | 5405.168 | 5403.481 | 5427.933 | 3.3737 | 5404.815 | 1576 | 0.593 |
| `nurl.native.march-native` | ok | 10 | 1602.145 | 1599.491 | 1622.656 | 1.0000 | 1601.939 | 1568 | 0.612 |
| `c.native` | ok | 10 | 15473.494 | 15460.119 | 15511.966 | 9.6580 | 15472.340 | 1834 | 0.651 |
| `c.native.march-native` | ok | 10 | 12537.472 | 12528.701 | 12547.615 | 7.8254 | 12536.644 | 1864 | 0.637 |
| `rust.native` | ok | 10 | 16896.385 | 16827.601 | 16965.142 | 10.5461 | 16895.755 | 2190 | 0.854 |
| `rust.native.march-native` | ok | 10 | 13609.872 | 13590.463 | 13638.321 | 8.4948 | 13609.044 | 2210 | 0.834 |
| `nurl.wasm.wasmtime` | ok | 10 | 15433.868 | 15386.733 | 15484.712 | 9.6333 | 15470.688 | 43472 | 8.486 |
| `nurl.wasm.nwasm` | ok | 10 | 15354.670 | 15343.775 | 15421.037 | 9.5838 | 15353.854 | 4390 | 1.824 |
| `c.wasm.wasmtime` | ok | 10 | 17900.592 | 17859.876 | 17992.922 | 11.1729 | 17914.923 | 43134 | 4.752 |
| `c.wasm.nwasm` | ok | 10 | 19059.273 | 19032.797 | 19129.884 | 11.8961 | 19058.533 | 5884 | 1.905 |
| `rust.wasm.wasmtime` | ok | 10 | 17760.868 | 17724.289 | 17798.557 | 11.0857 | 17815.408 | 41850 | 26.513 |
| `rust.wasm.nwasm` | ok | 10 | 19497.299 | 19455.676 | 19539.531 | 12.1695 | 19496.233 | 6556 | 3.124 |

### `poly1305`

Poly1305 MACs over 64 MiB (RFC 8439). Part 17 (`amd-avx512ifma-vaes-sha-adx`). Output: `617985324282525503`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 2431.491 | 2405.046 | 2546.623 | 1.0433 | 2431.250 | 1392 | 0.554 |
| `nurl.native.dispatch-off` | ok | 10 | 7153.399 | 7084.953 | 7222.200 | 3.0693 | 7152.631 | 1502 | 0.555 |
| `nurl.native.march-native` | ok | 10 | 2330.644 | 2316.825 | 2455.519 | 1.0000 | 2330.418 | 1440 | 0.563 |
| `c.native` | ok | 10 | 6844.339 | 6786.914 | 7060.328 | 2.9367 | 6843.845 | 1924 | 0.638 |
| `c.native.march-native` | ok | 10 | 6866.628 | 6817.064 | 7157.861 | 2.9462 | 6866.052 | 1946 | 0.576 |
| `rust.native` | ok | 10 | 6846.800 | 6802.532 | 7147.014 | 2.9377 | 6846.372 | 2238 | 0.802 |
| `rust.native.march-native` | ok | 10 | 6886.775 | 6797.472 | 7081.177 | 2.9549 | 6886.053 | 2160 | 0.811 |
| `nurl.wasm.wasmtime` | ok | 10 | 30815.550 | 30645.226 | 31324.038 | 13.2219 | 30838.179 | 42430 | 7.305 |
| `nurl.wasm.nwasm` | ok | 10 | 15219.659 | 15003.689 | 15715.880 | 6.5302 | 15218.867 | 4132 | 1.788 |
| `c.wasm.wasmtime` | ok | 10 | 29045.117 | 28769.884 | 29928.240 | 12.4623 | 29053.732 | 40474 | 4.366 |
| `c.wasm.nwasm` | ok | 10 | 14306.399 | 14246.518 | 14869.220 | 6.1384 | 14305.567 | 5896 | 1.568 |
| `rust.wasm.wasmtime` | ok | 10 | 34348.539 | 33978.320 | 35185.331 | 14.7378 | 34391.060 | 40644 | 20.763 |
| `rust.wasm.nwasm` | ok | 10 | 14814.925 | 14689.363 | 15396.761 | 6.3566 | 14813.687 | 6444 | 2.541 |

### `blake2b`

BLAKE2b-512 over 32 MiB (RFC 7693). Part 1 (`amd-avx2-vaes-sha-adx`). Output: `8708907482688270081`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 20094.536 | 20075.326 | 20138.551 | 1.0003 | 20092.860 | 1416 | 0.741 |
| `nurl.native.dispatch-off` | ok | 10 | 20087.808 | 20073.132 | 20110.368 | 1.0000 | 20086.970 | 1440 | 0.726 |
| `nurl.native.march-native` | ok | 10 | 20467.537 | 20445.326 | 20533.693 | 1.0189 | 20466.538 | 1440 | 0.730 |
| `c.native` | ok | 10 | 32109.865 | 32070.123 | 32165.395 | 1.5985 | 32107.393 | 1886 | 0.796 |
| `c.native.march-native` | ok | 10 | 28941.022 | 28900.354 | 30942.391 | 1.4407 | 28937.799 | 1890 | 0.777 |
| `rust.native` | ok | 10 | 33499.037 | 33465.568 | 33751.539 | 1.6676 | 33497.482 | 2254 | 0.980 |
| `rust.native.march-native` | ok | 10 | 32687.888 | 32623.794 | 33262.300 | 1.6273 | 32685.093 | 2162 | 0.983 |
| `nurl.wasm.wasmtime` | ok | 10 | 22567.365 | 22549.412 | 23287.806 | 1.1234 | 22621.891 | 43176 | 11.650 |
| `nurl.wasm.nwasm` | ok | 10 | 27597.259 | 27536.597 | 27688.499 | 1.3738 | 27595.465 | 4412 | 2.357 |
| `c.wasm.wasmtime` | ok | 10 | 35444.500 | 35398.660 | 35476.557 | 1.7645 | 35462.774 | 41968 | 6.422 |
| `c.wasm.nwasm` | ok | 10 | 40141.127 | 40059.924 | 40347.725 | 1.9983 | 40138.708 | 5966 | 2.101 |
| `rust.wasm.wasmtime` | ok | 10 | 44455.857 | 44395.031 | 46380.757 | 2.2131 | 44533.328 | 40190 | 34.504 |
| `rust.wasm.nwasm` | ok | 10 | 50435.054 | 50299.296 | 50829.166 | 2.5107 | 50433.160 | 6146 | 4.539 |

### `sha512`

SHA-512 over 16 MiB (FIPS 180-4). Part 21 (`amd-avx512ifma-vaes-sha-adx`). Output: `3358080520504852300`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 18759.674 | 18731.812 | 21298.291 | 1.1032 | 18758.035 | 1440 | 0.594 |
| `nurl.native.dispatch-off` | ok | 10 | 18765.973 | 18728.030 | 18851.290 | 1.1036 | 18765.064 | 1440 | 0.591 |
| `nurl.native.march-native` | ok | 10 | 17004.067 | 16996.673 | 17033.317 | 1.0000 | 17003.281 | 1416 | 0.597 |
| `c.native` | ok | 10 | 19875.934 | 19856.986 | 19915.699 | 1.1689 | 19874.799 | 1862 | 0.653 |
| `c.native.march-native` | ok | 10 | 17837.514 | 17828.231 | 17848.805 | 1.0490 | 17835.607 | 1830 | 0.642 |
| `rust.native` | ok | 10 | 20145.284 | 20121.502 | 20168.747 | 1.1847 | 20144.520 | 2156 | 0.847 |
| `rust.native.march-native` | ok | 10 | 17967.003 | 17928.409 | 18009.170 | 1.0566 | 17966.073 | 2206 | 0.852 |
| `nurl.wasm.wasmtime` | ok | 10 | 22486.260 | 22458.620 | 22533.038 | 1.3224 | 22522.776 | 44760 | 8.753 |
| `nurl.wasm.nwasm` | ok | 10 | 22596.412 | 22574.000 | 22653.873 | 1.3289 | 22594.942 | 4352 | 1.819 |
| `c.wasm.wasmtime` | ok | 10 | 23349.473 | 23281.590 | 23386.859 | 1.3732 | 23362.425 | 43158 | 4.647 |
| `c.wasm.nwasm` | ok | 10 | 24415.702 | 24387.435 | 24452.904 | 1.4359 | 24414.529 | 5890 | 1.590 |
| `rust.wasm.wasmtime` | ok | 10 | 23806.321 | 23736.480 | 23826.473 | 1.4000 | 23861.165 | 43366 | 27.099 |
| `rust.wasm.nwasm` | ok | 10 | 25425.979 | 25393.394 | 25475.211 | 1.4953 | 25424.285 | 6012 | 3.110 |

### `x25519`

1000 chained X25519 scalar mults (RFC 7748). Part 24 (`amd-avx512ifma-vaes-sha-adx`). Output: `4027493261639291887`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 13300.812 | 13277.765 | 13382.157 | 1.0000 | 13299.708 | 1448 | 0.621 |
| `nurl.native.dispatch-off` | ok | 10 | 16982.903 | 16950.857 | 17074.488 | 1.2768 | 16979.478 | 1444 | 0.607 |
| `nurl.native.march-native` | ok | 10 | 13566.307 | 13525.836 | 13586.698 | 1.0200 | 13564.961 | 1448 | 0.593 |
| `c.native` | ok | 10 | 23359.920 | 23043.296 | 24042.487 | 1.7563 | 23357.836 | 1760 | 0.666 |
| `c.native.march-native` | ok | 10 | 21988.460 | 21882.365 | 22054.713 | 1.6532 | 21986.304 | 1716 | 0.653 |
| `rust.native` | ok | 10 | 22177.059 | 22062.239 | 22218.515 | 1.6673 | 22175.246 | 2128 | 0.843 |
| `rust.native.march-native` | ok | 10 | 22542.308 | 22456.186 | 22614.911 | 1.6948 | 22539.135 | 2162 | 0.842 |
| `nurl.wasm.wasmtime` | ok | 10 | 104542.260 | 104293.313 | 110291.071 | 7.8598 | 104584.971 | 47796 | 8.164 |
| `nurl.wasm.nwasm` | ok | 10 | 60014.252 | 59965.876 | 60162.819 | 4.5121 | 60008.957 | 4734 | 1.930 |
| `c.wasm.wasmtime` | ok | 10 | 134105.018 | 133804.327 | 135179.273 | 10.0825 | 134124.236 | 54808 | 4.687 |
| `c.wasm.nwasm` | ok | 10 | 59928.878 | 59806.381 | 60075.202 | 4.5057 | 59924.537 | 14112 | 1.772 |
| `rust.wasm.wasmtime` | ok | 10 | 173549.340 | 173347.412 | 178157.307 | 13.0480 | 173610.550 | 52972 | 27.465 |
| `rust.wasm.nwasm` | ok | 10 | 59921.675 | 59846.526 | 60540.464 | 4.5051 | 59916.639 | 15454 | 2.930 |

## Compile time

Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor)_ | _63.158_ | _65.033_ | _47.042_ | _28.633_ | _29.833_ | _35.658_ | _56.792_ | _58.540_ | _64.380_ |
| `lcg` | 73.938 | 74.194 | 50.084 | 32.654 | 34.439 | 35.572 | 65.788 | 66.199 | 71.440 |
| `packet_classifier` | 91.768 | 88.861 | 59.061 | 36.306 | 38.501 | 40.317 | 71.433 | 74.529 | 84.441 |
| `ring_write` | 86.228 | 87.790 | 62.313 | 35.635 | 39.071 | 38.989 | 71.358 | 76.182 | 84.319 |
| `histogram_bins` | 78.476 | 81.482 | 57.422 | 33.974 | 36.089 | 35.975 | 65.994 | 69.069 | 75.634 |
| `prefix_scan` | 79.205 | 80.262 | 57.665 | 34.077 | 34.610 | 34.835 | 65.539 | 68.050 | 134.805 |
| `binary_search` | 94.654 | 97.563 | 69.234 | 36.848 | 39.119 | 41.135 | 76.932 | 80.150 | 91.348 |
| `sort_window` | 98.768 | 97.001 | 77.431 | 40.587 | 42.362 | 40.305 | 82.363 | 83.224 | 94.243 |
| `bloom_filter` | 81.392 | 87.093 | 63.242 | 35.071 | 40.477 | 34.035 | 68.890 | 70.888 | 84.817 |
| `hash_join` | 123.210 | 114.971 | 79.154 | 46.059 | 52.771 | 25.216 | 80.441 | 82.772 | 89.865 |
| `sieve` | 97.215 | 104.090 | 70.820 | 44.952 | 50.039 | 41.578 | 88.602 | 97.869 | 98.081 |
| `fib` | 68.750 | 69.141 | 44.737 | 31.014 | 33.345 | 31.395 | 61.732 | 62.429 | 66.769 |
| `collatz` | 60.602 | 63.327 | 38.582 | 24.074 | 23.554 | 25.006 | 53.861 | 48.778 | 61.825 |
| `matmul` | 104.953 | 110.523 | 76.680 | 49.944 | 61.499 | 47.505 | 111.043 | 110.892 | 110.817 |
| `json_parse` | 252.893 | 263.290 | 178.948 | 49.896 | 53.025 | 30.993 | 133.636 | 137.414 | 118.909 |
| `nbody` | 94.382 | 96.295 | 68.435 | 48.984 | 51.087 | 32.902 | 85.231 | 88.621 | 97.449 |
| `safe_record_array` | 175.175 | 180.250 | 74.434 | 38.713 | 43.818 | 35.640 | 84.695 | 85.631 | 86.896 |
| `payload_state_machine` | 177.124 | 179.731 | 87.225 | 34.598 | 34.482 | 27.170 | 78.653 | 75.964 | 81.875 |
| `captured_closure_queue` | 271.492 | 275.205 | 135.477 | 52.810 | 56.186 | 40.320 | 126.618 | 131.816 | 125.794 |
| `dynamic_method_mix` | 218.454 | 217.871 | 101.405 | 42.056 | 43.016 | 27.289 | 100.325 | 109.253 | 105.435 |
| `csv_table_pipeline` | 475.744 | 505.931 | 326.267 | 116.520 | 128.083 | 35.877 | 209.284 | 218.842 | 206.285 |
| `chacha20` | 467.933 | 386.669 | 569.536 | 54.888 | 57.600 | 36.842 | 102.938 | 106.783 | 110.576 |
| `poly1305` | 267.255 | 247.034 | 216.733 | 49.037 | 50.247 | 29.332 | 94.636 | 96.972 | 96.188 |
| `blake2b` | 370.256 | 371.606 | 240.375 | 63.931 | 66.947 | 42.488 | 132.043 | 143.168 | 139.460 |
| `sha512` | 313.607 | 326.284 | 166.715 | 47.696 | 57.942 | 36.316 | 99.712 | 110.664 | 106.499 |
| `x25519` | 1057.993 | 958.768 | 630.517 | 458.706 | 462.590 | 37.373 | 516.091 | 507.946 | 540.129 |

## Artefact size

Bytes as built, and after removing debug information: native with `strip`, wasm with
every custom section removed. The `.debug_*` sections and custom sections present are
in the JSON (`facts`).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `lcg` | 11888 / 8336 | 12080 / 8528 | 25919 / 25919 | 6176 / 4520 | 6256 / 4600 | 951976 / 20755 | 4493016 / 337472 | 4493096 / 337552 | 2188619 / 52499 |
| `packet_classifier` | 11888 / 8336 | 12016 / 8464 | 25876 / 25876 | 6176 / 4504 | 6336 / 4664 | 952047 / 20713 | 4493416 / 337608 | 4493576 / 337768 | 2188562 / 52259 |
| `ring_write` | 12216 / 8576 | 12536 / 8896 | 26141 / 26141 | 6368 / 4672 | 6472 / 4808 | 952321 / 20785 | 4493432 / 337672 | 4493656 / 337896 | 2188603 / 52342 |
| `histogram_bins` | 12536 / 8896 | 13240 / 9600 | 26238 / 26238 | 6608 / 4912 | 7216 / 5544 | 952522 / 20868 | 4493680 / 337896 | 4494400 / 338616 | 2188707 / 52422 |
| `prefix_scan` | 12144 / 8592 | 12080 / 8528 | 26328 / 26328 | 6424 / 4760 | 6424 / 4760 | 953298 / 21148 | 4493648 / 337880 | 4493632 / 337864 | 2188963 / 52696 |
| `binary_search` | 13128 / 9512 | 13256 / 9640 | 26250 / 26250 | 6760 / 5096 | 6856 / 5192 | 953053 / 21293 | 4494360 / 338576 | 4494520 / 338736 | 2189499 / 53162 |
| `sort_window` | 12368 / 8784 | 12368 / 8784 | 26517 / 26517 | 6408 / 4744 | 6488 / 4824 | 953593 / 21243 | 4493744 / 337976 | 4493744 / 337976 | 2189058 / 52791 |
| `bloom_filter` | 12408 / 8768 | 12920 / 9280 | 26381 / 26381 | 6512 / 4816 | 7216 / 5520 | 953585 / 21009 | 4493608 / 337832 | 4493800 / 338024 | 2188821 / 52548 |
| `hash_join` | 19760 / 16088 | 16048 / 12376 | 28421 / 28421 | 8480 / 6784 | 9680 / 7984 | 960652 / 23026 | 4495856 / 340104 | 4497088 / 341336 | 2191138 / 54830 |
| `sieve` | 12536 / 8896 | 13176 / 9536 | 26219 / 26219 | 7016 / 5264 | 7464 / 5712 | 953223 / 21485 | 4492992 / 337576 | 4493648 / 338232 | 2188591 / 52424 |
| `fib` | 11864 / 8272 | 11864 / 8272 | 25875 / 25875 | 6272 / 4584 | 6272 / 4584 | 952012 / 20711 | 4492560 / 337144 | 4492560 / 337144 | 2188197 / 52114 |
| `collatz` | 11824 / 8272 | 12016 / 8464 | 25860 / 25860 | 6136 / 4472 | 6296 / 4632 | 952064 / 20698 | 4492448 / 337064 | 4492608 / 337224 | 2188175 / 52101 |
| `matmul` | 12856 / 9216 | 14584 / 10944 | 26486 / 26486 | 7112 / 5360 | 8968 / 7216 | 953856 / 21729 | 4493840 / 338240 | 4495216 / 339616 | 2189317 / 53079 |
| `json_parse` | 43672 / 35776 | 43736 / 35840 | 48779 / 48779 | 10040 / 7968 | 10056 / 7984 | 1045292 / 29914 | 4507144 / 348856 | 4507336 / 349048 | 2219734 / 77384 |
| `nbody` | 13768 / 10152 | 13576 / 9960 | 28093 / 28093 | 8112 / 6264 | 7968 / 6120 | 956165 / 22677 | 4494312 / 338936 | 4494104 / 338728 | 2189868 / 53804 |
| `safe_record_array` | 34296 / 27616 | 34808 / 28128 | 37162 / 37162 | 6872 / 5144 | 8552 / 6824 | 955771 / 21938 | 4494568 / 338528 | 4494984 / 338944 | 2190015 / 53502 |
| `payload_state_machine` | 28072 / 22184 | 28072 / 22184 | 34135 / 34135 | 7048 / 5280 | 7048 / 5280 | 958029 / 21890 | 4495216 / 339112 | 4495200 / 339096 | 2190264 / 53672 |
| `captured_closure_queue` | 39896 / 32240 | 39896 / 32240 | 39959 / 39959 | 9120 / 7088 | 9152 / 7120 | 961994 / 23456 | 4500304 / 342104 | 4500304 / 342104 | 2193399 / 55504 |
| `dynamic_method_mix` | 38896 / 31352 | 38960 / 31416 | 38826 / 38826 | 8872 / 6608 | 8888 / 6624 | 959354 / 22634 | 4498352 / 340904 | 4498352 / 340904 | 2192089 / 54736 |
| `csv_table_pipeline` | 71824 / 63784 | 73232 / 65192 | 70827 / 70827 | 17232 / 15136 | 18112 / 16016 | 988574 / 30491 | 4505104 / 348512 | 4506112 / 349520 | 2199785 / 62681 |
| `chacha20` | 47312 / 41040 | 41400 / 34896 | 40063 / 40063 | 7648 / 5928 | 8320 / 6600 | 959651 / 22481 | 4494016 / 338584 | 4494640 / 339208 | 2189791 / 53609 |
| `poly1305` | 40568 / 33800 | 39424 / 32328 | 35587 / 35587 | 7520 / 5800 | 8096 / 6376 | 957699 / 22301 | 4493824 / 338392 | 4494336 / 338904 | 2189484 / 53291 |
| `blake2b` | 41096 / 34504 | 42056 / 35464 | 43997 / 43997 | 9072 / 7256 | 9232 / 7416 | 962177 / 23847 | 4496400 / 340904 | 4497296 / 341800 | 2191875 / 55593 |
| `sha512` | 38704 / 31904 | 38896 / 32096 | 42152 / 42152 | 8368 / 6584 | 9872 / 8088 | 958693 / 23155 | 4495056 / 339568 | 4496560 / 341072 | 2190816 / 54544 |
| `x25519` | 48560 / 42384 | 48512 / 42384 | 49315 / 49315 | 40312 / 38592 | 34352 / 32664 | 1203806 / 76839 | 4527024 / 371592 | 4521376 / 365944 | 2244464 / 108356 |

## wasm module facts

`target_features`: the module's `target_features` custom section as written by the
linker (`+` used). `nwasm inline`: defined functions whose body is byte-identical to
one that `packages/nwasm` replaces with inline instructions at every direct call
(the `__m3_*` bodies in `packages/nwasm/src/interp.nu`: a 64×64→128-bit multiply).

| Benchmark | Module | Defined functions | target_features | nwasm inline |
|---|---|---:|---|---|
| `lcg` | nurl | 71 | — | — |
| `lcg` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `lcg` | rust | 218 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `packet_classifier` | nurl | 71 | — | — |
| `packet_classifier` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `packet_classifier` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `ring_write` | nurl | 72 | — | — |
| `ring_write` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `ring_write` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `histogram_bins` | nurl | 73 | — | — |
| `histogram_bins` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `histogram_bins` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `prefix_scan` | nurl | 72 | — | — |
| `prefix_scan` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `prefix_scan` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `binary_search` | nurl | 73 | — | — |
| `binary_search` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `binary_search` | rust | 223 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sort_window` | nurl | 73 | — | — |
| `sort_window` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sort_window` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `bloom_filter` | nurl | 73 | — | — |
| `bloom_filter` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `bloom_filter` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `hash_join` | nurl | 73 | — | — |
| `hash_join` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `hash_join` | rust | 223 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sieve` | nurl | 73 | — | — |
| `sieve` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sieve` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `fib` | nurl | 72 | — | — |
| `fib` | c | 47 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `fib` | rust | 218 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `collatz` | nurl | 71 | — | — |
| `collatz` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `collatz` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `matmul` | nurl | 73 | — | — |
| `matmul` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `matmul` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `json_parse` | nurl | 158 | — | — |
| `json_parse` | c | 89 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `json_parse` | rust | 292 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `nbody` | nurl | 73 | — | — |
| `nbody` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `nbody` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `safe_record_array` | nurl | 109 | — | — |
| `safe_record_array` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `safe_record_array` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `payload_state_machine` | nurl | 101 | — | — |
| `payload_state_machine` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `payload_state_machine` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `captured_closure_queue` | nurl | 126 | — | — |
| `captured_closure_queue` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `captured_closure_queue` | rust | 235 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `dynamic_method_mix` | nurl | 124 | — | — |
| `dynamic_method_mix` | c | 60 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `dynamic_method_mix` | rust | 232 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `csv_table_pipeline` | nurl | 144 | — | __m3_crt ×1 |
| `csv_table_pipeline` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `csv_table_pipeline` | rust | 229 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `chacha20` | nurl | 102 | — | — |
| `chacha20` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `chacha20` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `poly1305` | nurl | 103 | — | __m3_crt ×1 |
| `poly1305` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | __m3_crt ×1 |
| `poly1305` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | __m3_rust ×1 |
| `blake2b` | nurl | 105 | — | — |
| `blake2b` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `blake2b` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sha512` | nurl | 112 | — | — |
| `sha512` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sha512` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `x25519` | nurl | 105 | — | __m3_crt ×1 |
| `x25519` | c | 48 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | __m3_crt ×1 |
| `x25519` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | __m3_rust ×1 |

## Outputs

| Benchmark | Row output | Cells printing it | Other cells |
|---|---|---:|---|
| `lcg` | `3091211205866336910` | 13 / 13 | — |
| `packet_classifier` | `3803536411` | 13 / 13 | — |
| `ring_write` | `3174345333472594499` | 13 / 13 | — |
| `histogram_bins` | `7982487919` | 13 / 13 | — |
| `prefix_scan` | `3395853589` | 13 / 13 | — |
| `binary_search` | `904118933` | 13 / 13 | — |
| `sort_window` | `3475051954` | 13 / 13 | — |
| `bloom_filter` | `1176287396` | 13 / 13 | — |
| `hash_join` | `0` | 13 / 13 | — |
| `sieve` | `332289500` | 13 / 13 | — |
| `fib` | `4613732500` | 13 / 13 | — |
| `collatz` | `744` | 13 / 13 | — |
| `matmul` | `196607939` | 13 / 13 | — |
| `json_parse` | `10000` | 13 / 13 | — |
| `nbody` | `4595257639126130921` | 13 / 13 | — |
| `safe_record_array` | `493282795038660272` | 13 / 13 | — |
| `payload_state_machine` | `5347458162351205441` | 13 / 13 | — |
| `captured_closure_queue` | `7807778943232562778` | 13 / 13 | — |
| `dynamic_method_mix` | `842230619483537169` | 13 / 13 | — |
| `csv_table_pipeline` | `1111406597239007603` | 13 / 13 | — |
| `chacha20` | `335126746446435994` | 13 / 13 | — |
| `poly1305` | `617985324282525503` | 13 / 13 | — |
| `blake2b` | `8708907482688270081` | 13 / 13 | — |
| `sha512` | `3358080520504852300` | 13 / 13 | — |
| `x25519` | `4027493261639291887` | 13 / 13 | — |


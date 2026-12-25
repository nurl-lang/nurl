# WebAssembly and native benchmark — raw measurements

Generated `2026-12-25T23:46:50Z` by `bench/wasmraw.py report`. Generated file; the next run
overwrites it. Every number below is in [`results/wasmraw-x500.json`](results/wasmraw-x500.json), with every individual
sample.

| Item | Value |
|---|---|
| Commit | `3cd304ea9d07cc2c93cb2668842291f6dd90de63` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/51848708904 |
| Workload scale | ×500 (`BENCH_SCALE` in every source) |
| Timed runs per cell | 10 |
| Timed compiles per artefact | 3 |
| Per-run timeout | 1800 s |
| Run-order seed | 309101352 |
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
| 0 | `binary_search` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 1 | `blake2b` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 2 | `bloom_filter` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 3 | `captured_closure_queue` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 4 | `chacha20` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 5 | `collatz` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 6 | `csv_table_pipeline` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 7 | `dynamic_method_mix` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 8 | `fib` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 9 | `hash_join` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 10 | `histogram_bins` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 11 | `json_parse` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 12 | `lcg` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 13 | `matmul` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 14 | `nbody` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 15 | `packet_classifier` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 16 | `payload_state_machine` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 17 | `poly1305` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 18 | `prefix_scan` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 19 | `ring_write` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 20 | `safe_record_array` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 21 | `sha512` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 22 | `sieve` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 23 | `sort_window` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 24 | `x25519` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |

CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):

* part 0: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 1: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 2: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 3: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 4: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 5: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 6: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 7: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 8: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 9: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 10: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 11: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 12: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 13: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 14: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 15: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 16: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 17: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 18: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 19: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 20: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 21: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 22: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 23: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 24: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`

## Toolchains

| Tool | Version |
|---|---|
| nurl | `v0.105.0-233-g3cd304ea9` |
| clang | `clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117)` |
| rustc | `rustc 1.101.0 (4fe83d837 2026-12-22)` |
| zig | `zig 0.17.1` |
| wasmtime | `wasmtime 48.0.2 (e9f1ea232 2026-09-10)` |
| wasmbuilder | `wasmbuilder 0.4.0` |
| nwasm | `nwasm 3.16.0 (pure NURL)` |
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
| 0 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 1 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 2 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 3 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 4 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 5 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 6 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 7 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 8 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 9 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 10 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 11 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 12 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 13 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 14 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 15 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 16 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 17 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 18 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 19 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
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
| _(floor, measured in the `lcg` job)_ | _0.726_ | _0.712_ | _0.716_ | _0.756_ | _0.759_ | _0.959_ | _0.968_ |
| `lcg` | 18652.717 | 18671.057 | 18651.915 | **18650.072** | 18663.847 | 18657.211 | 18654.933 |
| `packet_classifier` | 23862.504 | 23866.387 | 23863.749 | 23862.839 | 23866.840 | 23864.820 | **23862.061** |
| `ring_write` | 14262.363 | 14355.260 | 14305.684 | 14208.512 | 14320.438 | **14177.748** | 14203.151 |
| `histogram_bins` | 16552.707 | 16555.715 | **16359.678** | 16557.684 | 16363.867 | 16554.104 | 16361.564 |
| `prefix_scan` | 7203.327 | 7194.007 | 7182.101 | 7228.714 | **7177.705** | 7184.148 | 7209.147 |
| `binary_search` | 6480.425 | 6473.604 | **6255.985** | 6442.936 | 6265.791 | 6762.455 | 6622.546 |
| `sort_window` | 15977.939 | 15895.073 | 16001.981 | 28876.704 | 34222.614 | 15588.528 | **15314.041** |
| `bloom_filter` | 7038.525 | 7043.686 | 7305.620 | 8242.332 | 7776.654 | 8242.174 | **6536.232** |
| `hash_join` | **8155.569** | 8169.244 | 9126.491 | 9385.919 | 8927.720 | 9419.447 | 9144.456 |
| `sieve` | 16385.985 | 16416.345 | **14757.376** | 16479.149 | 14894.618 | 16528.758 | 16001.218 |
| `fib` | 8949.757 | **8867.889** | 8964.045 | 9148.345 | 9157.170 | 9208.801 | 9292.201 |
| `collatz` | 9677.352 | 9686.887 | 9297.371 | 9748.722 | **9214.199** | 9772.586 | 9314.633 |
| `matmul` | 9188.094 | 9127.381 | 7984.564 | 9175.275 | **7948.598** | 9198.273 | 7985.530 |
| `json_parse` | 1515.990 | 1516.159 | **1513.439** | 3202.449 | 3196.221 | 4588.379 | 4605.215 |
| `nbody` | 13079.090 | 13081.479 | 15141.980 | 13666.297 | 14943.949 | **12016.291** | 12347.031 |
| `safe_record_array` | 20827.175 | 20816.744 | 21506.071 | **18511.034** | 18950.771 | 20844.156 | 20989.956 |
| `payload_state_machine` | 36102.091 | 36131.700 | 36047.245 | 35089.609 | **34734.744** | 35347.219 | 35210.279 |
| `captured_closure_queue` | **37232.003** | 37287.678 | 37500.050 | 37809.523 | 38102.644 | 39879.008 | 40603.155 |
| `dynamic_method_mix` | 50032.307 | 49838.306 | 50605.638 | 53228.840 | **48198.896** | 49528.390 | 49944.911 |
| `csv_table_pipeline` | 20177.948 | 20330.424 | 20324.613 | 30933.659 | 29389.133 | **19749.742** | 20098.940 |
| `chacha20` | **1058.203** | 6139.015 | 1101.830 | 8421.802 | 14127.298 | 9636.404 | 8544.207 |
| `poly1305` | **5019.385** | 10287.273 | 10363.376 | 9672.489 | 9708.152 | 9660.130 | 9618.106 |
| `blake2b` | **17594.854** | 17598.747 | 17882.924 | 27739.504 | 26190.259 | 29427.089 | 28469.318 |
| `sha512` | 22953.548 | 22987.968 | 19636.962 | 24032.497 | **19496.024** | 23743.711 | 20699.049 |
| `x25519` | **10485.750** | 12712.463 | 10823.401 | 17167.420 | 17074.538 | 16640.206 | 16258.728 |

## wasm cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL wasmtime | NURL nwasm | C wasmtime | C nwasm | Rust wasmtime | Rust nwasm |
|---|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _27.139_ | _1.297_ | _5.409_ | _1.918_ | _34.722_ | _3.319_ |
| `lcg` | 18685.177 | **18658.530** | 18678.938 | 18670.395 | 18695.303 | 18662.181 |
| `packet_classifier` | 22181.419 | **20454.009** | 22180.404 | 20455.062 | 22188.203 | 20455.904 |
| `ring_write` | 16549.443 | **14228.488** | 16654.067 | 14265.143 | 16708.575 | 14247.343 |
| `histogram_bins` | 21142.021 | 17012.112 | 19756.898 | **16738.829** | 20912.975 | 17010.649 |
| `prefix_scan` | 2013.375 | 1851.226 | 2279.565 | 1873.607 | 2013.593 | **1843.498** |
| `binary_search` | 19283.039 | **7717.554** | 20293.262 | 7761.491 | 19512.447 | 8428.560 |
| `sort_window` | 13210.235 | 12316.237 | 12847.731 | **12204.916** | 12716.509 | 12271.331 |
| `bloom_filter` | 7162.452 | **6076.123** | 7848.299 | 6763.794 | 7107.057 | 6177.492 |
| `hash_join` | 13667.657 | **11352.547** | 12210.301 | 12183.498 | 15101.705 | 12351.286 |
| `sieve` | 16836.613 | **16819.893** | 19918.565 | 17360.429 | 18726.932 | 17516.562 |
| `fib` | 11197.996 | 9420.183 | 11595.879 | **9412.926** | 10623.383 | 9423.224 |
| `collatz` | 12054.503 | 8826.404 | 12130.257 | **8824.980** | 12132.404 | 8844.233 |
| `matmul` | 8243.175 | 8551.505 | **7987.671** | 8377.759 | 8484.054 | 8478.607 |
| `json_parse` | 2467.756 | 1960.895 | 2529.700 | **1486.929** | 3643.198 | 3053.915 |
| `nbody` | 13879.143 | 13034.273 | 12769.962 | **12566.298** | 12991.990 | 12721.531 |
| `safe_record_array` | 24050.658 | 23655.313 | 24194.275 | 23754.757 | 23454.518 | **23115.685** |
| `payload_state_machine` | 52534.565 | 46787.372 | 52110.633 | **45200.234** | 51263.238 | 45846.379 |
| `captured_closure_queue` | 54051.922 | 45044.137 | 58763.431 | **44031.557** | 58276.336 | 49416.358 |
| `dynamic_method_mix` | 86591.231 | 70049.954 | 79477.505 | **68180.207** | 82023.110 | 74369.193 |
| `csv_table_pipeline` | 23346.979 | **20283.373** | 34286.994 | 23857.795 | 30804.678 | 26714.634 |
| `chacha20` | 11743.825 | **9884.139** | 11986.647 | 11152.387 | 12058.795 | 11457.079 |
| `poly1305` | 56568.660 | 18777.820 | 55573.860 | **15547.667** | 65264.789 | 17157.436 |
| `blake2b` | **19418.661** | 19608.278 | 31074.691 | 28678.544 | 37972.716 | 31796.675 |
| `sha512` | 26462.747 | **24381.601** | 27347.424 | 27012.454 | 28700.817 | 26040.333 |
| `x25519` | 80252.616 | **26190.287** | 91959.987 | 29205.201 | 114824.006 | 29049.548 |

## Wins

Per comparison: how many rows each cell won (lowest median wall time). A tie counts
for every tied cell. Rows where a cell of the comparison is not ok are counted only
among the cells that are.

**native, default flags: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 14 |
| `rust.native` | 6 |
| `c.native` | 5 |

**native, -march=native: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 10 |
| `c.native.march-native` | 8 |
| `rust.native.march-native` | 7 |

**native, NURL CPU dispatch off vs C / Rust default flags** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.dispatch-off` | 12 |
| `rust.native` | 8 |
| `c.native` | 5 |

**wasm on wasmtime: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.wasmtime` | 12 |
| `c.wasm.wasmtime` | 8 |
| `rust.wasm.wasmtime` | 5 |

**wasm on nwasm: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 12 |
| `c.wasm.nwasm` | 11 |
| `rust.wasm.nwasm` | 2 |

**NURL module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 23 |
| `nurl.wasm.wasmtime` | 2 |

**C module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.nwasm` | 24 |
| `c.wasm.wasmtime` | 1 |

**Rust module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `rust.wasm.nwasm` | 25 |
| `rust.wasm.wasmtime` | 0 |

**all thirteen cells** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 6 |
| `c.native.march-native` | 4 |
| `nurl.native.march-native` | 3 |
| `rust.native` | 3 |
| `c.wasm.nwasm` | 3 |
| `c.native` | 2 |
| `nurl.wasm.nwasm` | 2 |
| `nurl.native.dispatch-off` | 1 |
| `rust.wasm.nwasm` | 1 |
| `rust.native.march-native` | 0 |
| `nurl.wasm.wasmtime` | 0 |
| `c.wasm.wasmtime` | 0 |
| `rust.wasm.wasmtime` | 0 |

### Winner per row

`next / winner` is the next-lowest median in the comparison divided by the winner's.

| Benchmark | Comparison | Winner | Median ms | next / winner |
|---|---|---|---:|---:|
| `lcg` | native, default flags: NURL / C / Rust | `c.native` | 18650.072 | 1.0001 |
| `lcg` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 18651.915 | 1.0002 |
| `lcg` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 18650.072 | 1.0004 |
| `lcg` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 18678.938 | 1.0003 |
| `lcg` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 18658.530 | 1.0002 |
| `lcg` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 18658.530 | 1.0014 |
| `lcg` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 18670.395 | 1.0005 |
| `lcg` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 18662.181 | 1.0018 |
| `lcg` | all thirteen cells | `c.native` | 18650.072 | 1.0001 |
| `packet_classifier` | native, default flags: NURL / C / Rust | `nurl.native` | 23862.504 | 1.0000 |
| `packet_classifier` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 23862.061 | 1.0001 |
| `packet_classifier` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 23862.839 | 1.0001 |
| `packet_classifier` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 22180.404 | 1.0000 |
| `packet_classifier` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 20454.009 | 1.0001 |
| `packet_classifier` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 20454.009 | 1.0845 |
| `packet_classifier` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 20455.062 | 1.0843 |
| `packet_classifier` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 20455.904 | 1.0847 |
| `packet_classifier` | all thirteen cells | `nurl.wasm.nwasm` | 20454.009 | 1.0001 |
| `ring_write` | native, default flags: NURL / C / Rust | `rust.native` | 14177.748 | 1.0022 |
| `ring_write` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 14203.151 | 1.0072 |
| `ring_write` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 14177.748 | 1.0022 |
| `ring_write` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 16549.443 | 1.0063 |
| `ring_write` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 14228.488 | 1.0013 |
| `ring_write` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 14228.488 | 1.1631 |
| `ring_write` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 14265.143 | 1.1675 |
| `ring_write` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 14247.343 | 1.1728 |
| `ring_write` | all thirteen cells | `rust.native` | 14177.748 | 1.0018 |
| `histogram_bins` | native, default flags: NURL / C / Rust | `nurl.native` | 16552.707 | 1.0001 |
| `histogram_bins` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 16359.678 | 1.0001 |
| `histogram_bins` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 16554.104 | 1.0001 |
| `histogram_bins` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 19756.898 | 1.0585 |
| `histogram_bins` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 16738.829 | 1.0162 |
| `histogram_bins` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 17012.112 | 1.2428 |
| `histogram_bins` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 16738.829 | 1.1803 |
| `histogram_bins` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 17010.649 | 1.2294 |
| `histogram_bins` | all thirteen cells | `nurl.native.march-native` | 16359.678 | 1.0001 |
| `prefix_scan` | native, default flags: NURL / C / Rust | `rust.native` | 7184.148 | 1.0027 |
| `prefix_scan` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 7177.705 | 1.0006 |
| `prefix_scan` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 7184.148 | 1.0014 |
| `prefix_scan` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 2013.375 | 1.0001 |
| `prefix_scan` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 1843.498 | 1.0042 |
| `prefix_scan` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 1851.226 | 1.0876 |
| `prefix_scan` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 1873.607 | 1.2167 |
| `prefix_scan` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 1843.498 | 1.0923 |
| `prefix_scan` | all thirteen cells | `rust.wasm.nwasm` | 1843.498 | 1.0042 |
| `binary_search` | native, default flags: NURL / C / Rust | `c.native` | 6442.936 | 1.0058 |
| `binary_search` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 6255.985 | 1.0016 |
| `binary_search` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 6442.936 | 1.0048 |
| `binary_search` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 19283.039 | 1.0119 |
| `binary_search` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 7717.554 | 1.0057 |
| `binary_search` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 7717.554 | 2.4986 |
| `binary_search` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 7761.491 | 2.6146 |
| `binary_search` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 8428.560 | 2.3150 |
| `binary_search` | all thirteen cells | `nurl.native.march-native` | 6255.985 | 1.0016 |
| `sort_window` | native, default flags: NURL / C / Rust | `rust.native` | 15588.528 | 1.0250 |
| `sort_window` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 15314.041 | 1.0449 |
| `sort_window` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 15588.528 | 1.0197 |
| `sort_window` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 12716.509 | 1.0103 |
| `sort_window` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 12204.916 | 1.0054 |
| `sort_window` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 12316.237 | 1.0726 |
| `sort_window` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 12204.916 | 1.0527 |
| `sort_window` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 12271.331 | 1.0363 |
| `sort_window` | all thirteen cells | `c.wasm.nwasm` | 12204.916 | 1.0054 |
| `bloom_filter` | native, default flags: NURL / C / Rust | `nurl.native` | 7038.525 | 1.1710 |
| `bloom_filter` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 6536.232 | 1.1177 |
| `bloom_filter` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 7043.686 | 1.1702 |
| `bloom_filter` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 7107.057 | 1.0078 |
| `bloom_filter` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 6076.123 | 1.0167 |
| `bloom_filter` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 6076.123 | 1.1788 |
| `bloom_filter` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 6763.794 | 1.1603 |
| `bloom_filter` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 6177.492 | 1.1505 |
| `bloom_filter` | all thirteen cells | `nurl.wasm.nwasm` | 6076.123 | 1.0167 |
| `hash_join` | native, default flags: NURL / C / Rust | `nurl.native` | 8155.569 | 1.1509 |
| `hash_join` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 8927.720 | 1.0223 |
| `hash_join` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 8169.244 | 1.1489 |
| `hash_join` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 12210.301 | 1.1194 |
| `hash_join` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 11352.547 | 1.0732 |
| `hash_join` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 11352.547 | 1.2039 |
| `hash_join` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 12183.498 | 1.0022 |
| `hash_join` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 12351.286 | 1.2227 |
| `hash_join` | all thirteen cells | `nurl.native` | 8155.569 | 1.0017 |
| `sieve` | native, default flags: NURL / C / Rust | `nurl.native` | 16385.985 | 1.0057 |
| `sieve` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 14757.376 | 1.0093 |
| `sieve` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 16416.345 | 1.0038 |
| `sieve` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 16836.613 | 1.1123 |
| `sieve` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 16819.893 | 1.0321 |
| `sieve` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 16819.893 | 1.0010 |
| `sieve` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 17360.429 | 1.1474 |
| `sieve` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 17516.562 | 1.0691 |
| `sieve` | all thirteen cells | `nurl.native.march-native` | 14757.376 | 1.0093 |
| `fib` | native, default flags: NURL / C / Rust | `nurl.native` | 8949.757 | 1.0222 |
| `fib` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 8964.045 | 1.0215 |
| `fib` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 8867.889 | 1.0316 |
| `fib` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 10623.383 | 1.0541 |
| `fib` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 9412.926 | 1.0008 |
| `fib` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 9420.183 | 1.1887 |
| `fib` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 9412.926 | 1.2319 |
| `fib` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 9423.224 | 1.1274 |
| `fib` | all thirteen cells | `nurl.native.dispatch-off` | 8867.889 | 1.0092 |
| `collatz` | native, default flags: NURL / C / Rust | `nurl.native` | 9677.352 | 1.0074 |
| `collatz` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 9214.199 | 1.0090 |
| `collatz` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 9686.887 | 1.0064 |
| `collatz` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 12054.503 | 1.0063 |
| `collatz` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 8824.980 | 1.0002 |
| `collatz` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 8826.404 | 1.3657 |
| `collatz` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 8824.980 | 1.3745 |
| `collatz` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 8844.233 | 1.3718 |
| `collatz` | all thirteen cells | `c.wasm.nwasm` | 8824.980 | 1.0002 |
| `matmul` | native, default flags: NURL / C / Rust | `c.native` | 9175.275 | 1.0014 |
| `matmul` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 7948.598 | 1.0045 |
| `matmul` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 9127.381 | 1.0052 |
| `matmul` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 7987.671 | 1.0320 |
| `matmul` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 8377.759 | 1.0120 |
| `matmul` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 8243.175 | 1.0374 |
| `matmul` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 7987.671 | 1.0488 |
| `matmul` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 8478.607 | 1.0006 |
| `matmul` | all thirteen cells | `c.native.march-native` | 7948.598 | 1.0045 |
| `json_parse` | native, default flags: NURL / C / Rust | `nurl.native` | 1515.990 | 2.1124 |
| `json_parse` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 1513.439 | 2.1119 |
| `json_parse` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 1516.159 | 2.1122 |
| `json_parse` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 2467.756 | 1.0251 |
| `json_parse` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 1486.929 | 1.3188 |
| `json_parse` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 1960.895 | 1.2585 |
| `json_parse` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 1486.929 | 1.7013 |
| `json_parse` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 3053.915 | 1.1930 |
| `json_parse` | all thirteen cells | `c.wasm.nwasm` | 1486.929 | 1.0178 |
| `nbody` | native, default flags: NURL / C / Rust | `rust.native` | 12016.291 | 1.0884 |
| `nbody` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 12347.031 | 1.2103 |
| `nbody` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 12016.291 | 1.0886 |
| `nbody` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 12769.962 | 1.0174 |
| `nbody` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 12566.298 | 1.0124 |
| `nbody` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 13034.273 | 1.0648 |
| `nbody` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 12566.298 | 1.0162 |
| `nbody` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 12721.531 | 1.0213 |
| `nbody` | all thirteen cells | `rust.native` | 12016.291 | 1.0275 |
| `safe_record_array` | native, default flags: NURL / C / Rust | `c.native` | 18511.034 | 1.1251 |
| `safe_record_array` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 18950.771 | 1.1076 |
| `safe_record_array` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 18511.034 | 1.1246 |
| `safe_record_array` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 23454.518 | 1.0254 |
| `safe_record_array` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 23115.685 | 1.0233 |
| `safe_record_array` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 23655.313 | 1.0167 |
| `safe_record_array` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 23754.757 | 1.0185 |
| `safe_record_array` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 23115.685 | 1.0147 |
| `safe_record_array` | all thirteen cells | `c.native` | 18511.034 | 1.0238 |
| `payload_state_machine` | native, default flags: NURL / C / Rust | `c.native` | 35089.609 | 1.0073 |
| `payload_state_machine` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 34734.744 | 1.0137 |
| `payload_state_machine` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 35089.609 | 1.0073 |
| `payload_state_machine` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 51263.238 | 1.0165 |
| `payload_state_machine` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 45200.234 | 1.0143 |
| `payload_state_machine` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 46787.372 | 1.1228 |
| `payload_state_machine` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 45200.234 | 1.1529 |
| `payload_state_machine` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 45846.379 | 1.1182 |
| `payload_state_machine` | all thirteen cells | `c.native.march-native` | 34734.744 | 1.0102 |
| `captured_closure_queue` | native, default flags: NURL / C / Rust | `nurl.native` | 37232.003 | 1.0155 |
| `captured_closure_queue` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 37500.050 | 1.0161 |
| `captured_closure_queue` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 37287.678 | 1.0140 |
| `captured_closure_queue` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 54051.922 | 1.0782 |
| `captured_closure_queue` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 44031.557 | 1.0230 |
| `captured_closure_queue` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 45044.137 | 1.2000 |
| `captured_closure_queue` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 44031.557 | 1.3346 |
| `captured_closure_queue` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 49416.358 | 1.1793 |
| `captured_closure_queue` | all thirteen cells | `nurl.native` | 37232.003 | 1.0015 |
| `dynamic_method_mix` | native, default flags: NURL / C / Rust | `rust.native` | 49528.390 | 1.0102 |
| `dynamic_method_mix` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 48198.896 | 1.0362 |
| `dynamic_method_mix` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 49528.390 | 1.0063 |
| `dynamic_method_mix` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 79477.505 | 1.0320 |
| `dynamic_method_mix` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 68180.207 | 1.0274 |
| `dynamic_method_mix` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 70049.954 | 1.2361 |
| `dynamic_method_mix` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 68180.207 | 1.1657 |
| `dynamic_method_mix` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 74369.193 | 1.1029 |
| `dynamic_method_mix` | all thirteen cells | `c.native.march-native` | 48198.896 | 1.0276 |
| `csv_table_pipeline` | native, default flags: NURL / C / Rust | `rust.native` | 19749.742 | 1.0217 |
| `csv_table_pipeline` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 20098.940 | 1.0112 |
| `csv_table_pipeline` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 19749.742 | 1.0294 |
| `csv_table_pipeline` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 23346.979 | 1.3194 |
| `csv_table_pipeline` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 20283.373 | 1.1762 |
| `csv_table_pipeline` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 20283.373 | 1.1510 |
| `csv_table_pipeline` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 23857.795 | 1.4371 |
| `csv_table_pipeline` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 26714.634 | 1.1531 |
| `csv_table_pipeline` | all thirteen cells | `rust.native` | 19749.742 | 1.0177 |
| `chacha20` | native, default flags: NURL / C / Rust | `nurl.native` | 1058.203 | 7.9586 |
| `chacha20` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 1101.830 | 7.7546 |
| `chacha20` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 6139.015 | 1.3718 |
| `chacha20` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 11743.825 | 1.0207 |
| `chacha20` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 9884.139 | 1.1283 |
| `chacha20` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 9884.139 | 1.1881 |
| `chacha20` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 11152.387 | 1.0748 |
| `chacha20` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 11457.079 | 1.0525 |
| `chacha20` | all thirteen cells | `nurl.native` | 1058.203 | 1.0412 |
| `poly1305` | native, default flags: NURL / C / Rust | `nurl.native` | 5019.385 | 1.9246 |
| `poly1305` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 9618.106 | 1.0094 |
| `poly1305` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 9660.130 | 1.0013 |
| `poly1305` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 55573.860 | 1.0179 |
| `poly1305` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 15547.667 | 1.1035 |
| `poly1305` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 18777.820 | 3.0125 |
| `poly1305` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 15547.667 | 3.5744 |
| `poly1305` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 17157.436 | 3.8039 |
| `poly1305` | all thirteen cells | `nurl.native` | 5019.385 | 1.9162 |
| `blake2b` | native, default flags: NURL / C / Rust | `nurl.native` | 17594.854 | 1.5766 |
| `blake2b` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 17882.924 | 1.4645 |
| `blake2b` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 17598.747 | 1.5762 |
| `blake2b` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 19418.661 | 1.6002 |
| `blake2b` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 19608.278 | 1.4626 |
| `blake2b` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 19418.661 | 1.0098 |
| `blake2b` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 28678.544 | 1.0836 |
| `blake2b` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 31796.675 | 1.1942 |
| `blake2b` | all thirteen cells | `nurl.native` | 17594.854 | 1.0002 |
| `sha512` | native, default flags: NURL / C / Rust | `nurl.native` | 22953.548 | 1.0344 |
| `sha512` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 19496.024 | 1.0072 |
| `sha512` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 22987.968 | 1.0329 |
| `sha512` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 26462.747 | 1.0334 |
| `sha512` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 24381.601 | 1.0680 |
| `sha512` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 24381.601 | 1.0854 |
| `sha512` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 27012.454 | 1.0124 |
| `sha512` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 26040.333 | 1.1022 |
| `sha512` | all thirteen cells | `c.native.march-native` | 19496.024 | 1.0072 |
| `x25519` | native, default flags: NURL / C / Rust | `nurl.native` | 10485.750 | 1.5869 |
| `x25519` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 10823.401 | 1.5022 |
| `x25519` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 12712.463 | 1.3090 |
| `x25519` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 80252.616 | 1.1459 |
| `x25519` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 26190.287 | 1.1092 |
| `x25519` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 26190.287 | 3.0642 |
| `x25519` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 29205.201 | 3.1488 |
| `x25519` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 29049.548 | 3.9527 |
| `x25519` | all thirteen cells | `nurl.native` | 10485.750 | 1.0322 |

## Per benchmark

Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak
RSS: median over the timed runs; floor: median wall of the same cell built from the
empty program, measured in the same rounds.

### `lcg`

20M-step 64-bit LCG + xorshift. Part 12 (`amd-avx2-vaes-sha-adx`). Output: `3091211205866336910`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 18652.717 | 18644.504 | 18703.109 | 1.0001 | 18651.516 | 1392 | 0.726 |
| `nurl.native.dispatch-off` | ok | 10 | 18671.057 | 18652.076 | 18713.673 | 1.0011 | 18669.534 | 1542 | 0.712 |
| `nurl.native.march-native` | ok | 10 | 18651.915 | 18645.863 | 18686.889 | 1.0001 | 18650.840 | 1544 | 0.716 |
| `c.native` | ok | 10 | 18650.072 | 18644.112 | 18663.480 | 1.0000 | 18648.946 | 1698 | 0.756 |
| `c.native.march-native` | ok | 10 | 18663.847 | 18644.666 | 18680.755 | 1.0007 | 18661.128 | 1712 | 0.759 |
| `rust.native` | ok | 10 | 18657.211 | 18644.539 | 18715.586 | 1.0004 | 18656.020 | 2138 | 0.959 |
| `rust.native.march-native` | ok | 10 | 18654.933 | 18644.279 | 18698.412 | 1.0003 | 18653.990 | 2086 | 0.968 |
| `nurl.wasm.wasmtime` | ok | 10 | 18685.177 | 18674.699 | 18714.407 | 1.0019 | 18715.425 | 40736 | 27.139 |
| `nurl.wasm.nwasm` | ok | 10 | 18658.530 | 18650.817 | 18678.684 | 1.0005 | 18657.314 | 3924 | 1.297 |
| `c.wasm.wasmtime` | ok | 10 | 18678.938 | 18673.717 | 18762.148 | 1.0015 | 18695.537 | 43274 | 5.409 |
| `c.wasm.nwasm` | ok | 10 | 18670.395 | 18649.809 | 18693.251 | 1.0011 | 18668.726 | 4474 | 1.918 |
| `rust.wasm.wasmtime` | ok | 10 | 18695.303 | 18682.870 | 18718.322 | 1.0024 | 18769.534 | 41968 | 34.722 |
| `rust.wasm.nwasm` | ok | 10 | 18662.181 | 18652.611 | 18695.145 | 1.0006 | 18660.978 | 6250 | 3.319 |

### `packet_classifier`

25M unpredictable branches. Part 15 (`amd-avx512ifma-vaes-sha-adx`). Output: `3803536411`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 23862.504 | 23859.900 | 23867.756 | 1.1666 | 23860.643 | 1544 | 0.607 |
| `nurl.native.dispatch-off` | ok | 10 | 23866.387 | 23859.677 | 23871.608 | 1.1668 | 23863.366 | 1542 | 0.600 |
| `nurl.native.march-native` | ok | 10 | 23863.749 | 23861.028 | 23869.059 | 1.1667 | 23862.042 | 1392 | 0.616 |
| `c.native` | ok | 10 | 23862.839 | 23859.325 | 23871.482 | 1.1667 | 23860.653 | 1752 | 0.653 |
| `c.native.march-native` | ok | 10 | 23866.840 | 23860.443 | 23868.999 | 1.1669 | 23862.921 | 1802 | 0.629 |
| `rust.native` | ok | 10 | 23864.820 | 23862.295 | 23877.063 | 1.1668 | 23863.010 | 2108 | 0.805 |
| `rust.native.march-native` | ok | 10 | 23862.061 | 23860.402 | 23875.529 | 1.1666 | 23860.150 | 2114 | 0.822 |
| `nurl.wasm.wasmtime` | ok | 10 | 22181.419 | 22177.166 | 22191.021 | 1.0845 | 22203.212 | 40780 | 20.943 |
| `nurl.wasm.nwasm` | ok | 10 | 20454.009 | 20449.836 | 20467.427 | 1.0000 | 20452.410 | 3936 | 1.269 |
| `c.wasm.wasmtime` | ok | 10 | 22180.404 | 22176.303 | 22191.020 | 1.0844 | 22192.583 | 41764 | 4.921 |
| `c.wasm.nwasm` | ok | 10 | 20455.062 | 20452.681 | 20459.699 | 1.0001 | 20453.181 | 4500 | 1.424 |
| `rust.wasm.wasmtime` | ok | 10 | 22188.203 | 22182.876 | 22196.567 | 1.0848 | 22243.001 | 43576 | 26.347 |
| `rust.wasm.nwasm` | ok | 10 | 20455.904 | 20452.250 | 20459.631 | 1.0001 | 20454.506 | 6234 | 2.268 |

### `ring_write`

20M ring-buffer stores. Part 19 (`amd-avx512ifma-vaes-sha-adx`). Output: `3174345333472594499`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 14262.363 | 13722.894 | 14626.432 | 1.0060 | 14261.344 | 1392 | 0.625 |
| `nurl.native.dispatch-off` | ok | 10 | 14355.260 | 13721.728 | 14511.301 | 1.0125 | 14354.204 | 1546 | 0.580 |
| `nurl.native.march-native` | ok | 10 | 14305.684 | 13950.931 | 14634.595 | 1.0090 | 14302.799 | 1470 | 0.578 |
| `c.native` | ok | 10 | 14208.512 | 13838.533 | 14435.601 | 1.0022 | 14207.361 | 1704 | 0.660 |
| `c.native.march-native` | ok | 10 | 14320.438 | 14000.378 | 14562.240 | 1.0101 | 14318.597 | 1750 | 0.650 |
| `rust.native` | ok | 10 | 14177.748 | 13870.846 | 14578.813 | 1.0000 | 14176.655 | 2102 | 0.810 |
| `rust.native.march-native` | ok | 10 | 14203.151 | 13797.344 | 14466.626 | 1.0018 | 14202.199 | 2110 | 0.865 |
| `nurl.wasm.wasmtime` | ok | 10 | 16549.443 | 16048.507 | 17096.975 | 1.1673 | 16566.039 | 40930 | 18.628 |
| `nurl.wasm.nwasm` | ok | 10 | 14228.488 | 13858.880 | 14603.632 | 1.0036 | 14227.338 | 4030 | 1.049 |
| `c.wasm.wasmtime` | ok | 10 | 16654.067 | 16226.855 | 17160.919 | 1.1747 | 16664.460 | 40504 | 4.691 |
| `c.wasm.nwasm` | ok | 10 | 14265.143 | 13830.162 | 14494.500 | 1.0062 | 14264.138 | 4488 | 1.397 |
| `rust.wasm.wasmtime` | ok | 10 | 16708.575 | 16229.231 | 16896.389 | 1.1785 | 16752.825 | 41730 | 22.766 |
| `rust.wasm.nwasm` | ok | 10 | 14247.343 | 13825.738 | 14585.399 | 1.0049 | 14246.330 | 6238 | 2.438 |

### `histogram_bins`

20M binned increments. Part 10 (`amd-avx512ifma-vaes-sha-adx`). Output: `7982487919`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 16552.707 | 16549.008 | 16563.160 | 1.0118 | 16551.883 | 1470 | 0.632 |
| `nurl.native.dispatch-off` | ok | 10 | 16555.715 | 16549.825 | 16564.829 | 1.0120 | 16554.625 | 1548 | 0.622 |
| `nurl.native.march-native` | ok | 10 | 16359.678 | 16354.752 | 16371.612 | 1.0000 | 16358.947 | 1548 | 0.604 |
| `c.native` | ok | 10 | 16557.684 | 16550.621 | 16566.570 | 1.0121 | 16556.541 | 1792 | 0.646 |
| `c.native.march-native` | ok | 10 | 16363.867 | 16355.371 | 16379.480 | 1.0003 | 16362.764 | 1704 | 0.655 |
| `rust.native` | ok | 10 | 16554.104 | 16548.804 | 16564.765 | 1.0119 | 16552.893 | 2166 | 0.803 |
| `rust.native.march-native` | ok | 10 | 16361.564 | 16355.192 | 16366.692 | 1.0001 | 16360.619 | 2126 | 0.839 |
| `nurl.wasm.wasmtime` | ok | 10 | 21142.021 | 21133.150 | 21157.347 | 1.2923 | 21161.283 | 40836 | 21.100 |
| `nurl.wasm.nwasm` | ok | 10 | 17012.112 | 17003.525 | 17022.226 | 1.0399 | 17011.044 | 4050 | 1.118 |
| `c.wasm.wasmtime` | ok | 10 | 19756.898 | 19745.046 | 19764.226 | 1.2077 | 19769.378 | 41694 | 4.593 |
| `c.wasm.nwasm` | ok | 10 | 16738.829 | 16728.124 | 16751.442 | 1.0232 | 16737.638 | 4520 | 1.465 |
| `rust.wasm.wasmtime` | ok | 10 | 20912.975 | 20902.103 | 20925.488 | 1.2783 | 20968.943 | 40428 | 26.761 |
| `rust.wasm.nwasm` | ok | 10 | 17010.649 | 17008.943 | 17019.888 | 1.0398 | 17009.608 | 6280 | 2.430 |

### `prefix_scan`

1M 16-wide prefix scans. Part 18 (`amd-avx512ifma-vaes-sha-adx`). Output: `3395853589`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 7203.327 | 7144.496 | 7275.634 | 3.9074 | 7202.873 | 1392 | 0.579 |
| `nurl.native.dispatch-off` | ok | 10 | 7194.007 | 7154.736 | 7398.637 | 3.9024 | 7193.568 | 1544 | 0.547 |
| `nurl.native.march-native` | ok | 10 | 7182.101 | 7139.314 | 7276.042 | 3.8959 | 7181.646 | 1544 | 0.567 |
| `c.native` | ok | 10 | 7228.714 | 7162.925 | 7472.959 | 3.9212 | 7228.269 | 1712 | 0.611 |
| `c.native.march-native` | ok | 10 | 7177.705 | 7142.068 | 7274.001 | 3.8935 | 7177.222 | 1800 | 0.600 |
| `rust.native` | ok | 10 | 7184.148 | 7146.214 | 7236.649 | 3.8970 | 7183.743 | 2128 | 0.761 |
| `rust.native.march-native` | ok | 10 | 7209.147 | 7174.067 | 7424.920 | 3.9106 | 7208.693 | 2194 | 0.765 |
| `nurl.wasm.wasmtime` | ok | 10 | 2013.375 | 1985.322 | 2062.576 | 1.0921 | 2032.845 | 42904 | 16.955 |
| `nurl.wasm.nwasm` | ok | 10 | 1851.226 | 1832.413 | 1919.698 | 1.0042 | 1851.037 | 3972 | 1.023 |
| `c.wasm.wasmtime` | ok | 10 | 2279.565 | 2235.671 | 2332.972 | 1.2365 | 2289.579 | 43298 | 4.159 |
| `c.wasm.nwasm` | ok | 10 | 1873.607 | 1845.815 | 1900.293 | 1.0163 | 1873.390 | 4502 | 1.295 |
| `rust.wasm.wasmtime` | ok | 10 | 2013.593 | 1997.203 | 2055.006 | 1.0923 | 2056.157 | 43734 | 20.173 |
| `rust.wasm.nwasm` | ok | 10 | 1843.498 | 1829.678 | 1862.359 | 1.0000 | 1843.275 | 6408 | 2.125 |

### `binary_search`

5M lower-bound searches. Part 0 (`amd-avx512ifma-vaes-sha-adx`). Output: `904118933`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 6480.425 | 6436.265 | 6617.205 | 1.0359 | 6480.016 | 1548 | 0.586 |
| `nurl.native.dispatch-off` | ok | 10 | 6473.604 | 6420.268 | 6546.064 | 1.0348 | 6473.200 | 1392 | 0.558 |
| `nurl.native.march-native` | ok | 10 | 6255.985 | 6224.135 | 6559.763 | 1.0000 | 6255.707 | 1548 | 0.547 |
| `c.native` | ok | 10 | 6442.936 | 6388.982 | 6640.147 | 1.0299 | 6442.532 | 1750 | 0.620 |
| `c.native.march-native` | ok | 10 | 6265.791 | 6234.395 | 6521.864 | 1.0016 | 6265.335 | 1796 | 0.589 |
| `rust.native` | ok | 10 | 6762.455 | 6710.987 | 7076.283 | 1.0810 | 6762.197 | 2170 | 0.746 |
| `rust.native.march-native` | ok | 10 | 6622.546 | 6569.009 | 6837.405 | 1.0586 | 6622.206 | 2132 | 0.795 |
| `nurl.wasm.wasmtime` | ok | 10 | 19283.039 | 19137.673 | 19761.905 | 3.0823 | 19300.592 | 42864 | 17.210 |
| `nurl.wasm.nwasm` | ok | 10 | 7717.554 | 7683.894 | 7976.765 | 1.2336 | 7717.123 | 4048 | 0.989 |
| `c.wasm.wasmtime` | ok | 10 | 20293.262 | 20160.830 | 20684.180 | 3.2438 | 20302.364 | 43820 | 4.676 |
| `c.wasm.nwasm` | ok | 10 | 7761.491 | 7722.291 | 8064.752 | 1.2407 | 7760.984 | 4502 | 1.251 |
| `rust.wasm.wasmtime` | ok | 10 | 19512.447 | 19412.276 | 20267.289 | 3.1190 | 19556.772 | 40980 | 20.261 |
| `rust.wasm.nwasm` | ok | 10 | 8428.560 | 8378.621 | 8780.262 | 1.3473 | 8427.371 | 6312 | 1.988 |

### `sort_window`

2M 8-element bubble sorts. Part 23 (`intel-avx512ifma-vaes-sha-adx`). Output: `3475051954`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 15977.939 | 15550.255 | 16368.506 | 1.3091 | 15976.770 | 1546 | 0.628 |
| `nurl.native.dispatch-off` | ok | 10 | 15895.073 | 15599.683 | 16170.127 | 1.3024 | 15893.913 | 1392 | 0.581 |
| `nurl.native.march-native` | ok | 10 | 16001.981 | 15754.315 | 17238.575 | 1.3111 | 16000.711 | 1392 | 0.627 |
| `c.native` | ok | 10 | 28876.704 | 28464.839 | 29623.143 | 2.3660 | 28874.667 | 1696 | 0.690 |
| `c.native.march-native` | ok | 10 | 34222.614 | 33450.609 | 36243.942 | 2.8040 | 34218.500 | 1696 | 0.685 |
| `rust.native` | ok | 10 | 15588.528 | 15141.381 | 16391.529 | 1.2772 | 15586.262 | 2162 | 0.670 |
| `rust.native.march-native` | ok | 10 | 15314.041 | 15034.470 | 16416.528 | 1.2547 | 15312.965 | 2156 | 0.868 |
| `nurl.wasm.wasmtime` | ok | 10 | 13210.235 | 12960.603 | 13802.029 | 1.0824 | 13231.915 | 44226 | 20.490 |
| `nurl.wasm.nwasm` | ok | 10 | 12316.237 | 12085.044 | 12892.176 | 1.0091 | 12315.240 | 3966 | 1.067 |
| `c.wasm.wasmtime` | ok | 10 | 12847.731 | 12596.121 | 13335.396 | 1.0527 | 12859.504 | 43774 | 4.679 |
| `c.wasm.nwasm` | ok | 10 | 12204.916 | 11913.495 | 12923.811 | 1.0000 | 12203.368 | 4496 | 1.340 |
| `rust.wasm.wasmtime` | ok | 10 | 12716.509 | 12440.332 | 13299.463 | 1.0419 | 12765.726 | 41008 | 24.934 |
| `rust.wasm.nwasm` | ok | 10 | 12271.331 | 11978.094 | 12820.681 | 1.0054 | 12270.206 | 6292 | 2.210 |

### `bloom_filter`

4M Bloom-filter queries. Part 2 (`amd-avx2-vaes-sha-adx`). Output: `1176287396`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 7038.525 | 7024.762 | 7048.857 | 1.1584 | 7038.032 | 1548 | 0.777 |
| `nurl.native.dispatch-off` | ok | 10 | 7043.686 | 7029.633 | 7052.842 | 1.1592 | 7043.230 | 1546 | 0.747 |
| `nurl.native.march-native` | ok | 10 | 7305.620 | 7301.156 | 7324.423 | 1.2023 | 7305.269 | 1548 | 0.764 |
| `c.native` | ok | 10 | 8242.332 | 8240.103 | 8253.249 | 1.3565 | 8241.848 | 1700 | 0.828 |
| `c.native.march-native` | ok | 10 | 7776.654 | 7773.562 | 7791.685 | 1.2799 | 7776.083 | 1708 | 0.809 |
| `rust.native` | ok | 10 | 8242.174 | 8240.681 | 8255.997 | 1.3565 | 8241.714 | 2130 | 1.002 |
| `rust.native.march-native` | ok | 10 | 6536.232 | 6533.325 | 6546.021 | 1.0757 | 6535.785 | 2180 | 0.988 |
| `nurl.wasm.wasmtime` | ok | 10 | 7162.452 | 7154.706 | 7169.764 | 1.1788 | 7194.601 | 42170 | 26.575 |
| `nurl.wasm.nwasm` | ok | 10 | 6076.123 | 6073.391 | 6081.442 | 1.0000 | 6075.466 | 4166 | 1.349 |
| `c.wasm.wasmtime` | ok | 10 | 7848.299 | 7836.902 | 7881.930 | 1.2917 | 7867.093 | 41786 | 7.006 |
| `c.wasm.nwasm` | ok | 10 | 6763.794 | 6756.166 | 6778.875 | 1.1132 | 6763.368 | 4528 | 2.009 |
| `rust.wasm.wasmtime` | ok | 10 | 7107.057 | 7102.338 | 7137.009 | 1.1697 | 7185.176 | 42174 | 33.525 |
| `rust.wasm.nwasm` | ok | 10 | 6177.492 | 6171.908 | 6201.892 | 1.0167 | 6177.043 | 6296 | 3.555 |

### `hash_join`

5M hash-table probes. Part 9 (`intel-avx512ifma-vaes-sha-adx`). Output: `0`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 8155.569 | 8150.495 | 8591.066 | 1.0000 | 8154.884 | 1556 | 0.615 |
| `nurl.native.dispatch-off` | ok | 10 | 8169.244 | 8152.213 | 9173.897 | 1.0017 | 8168.639 | 1554 | 0.523 |
| `nurl.native.march-native` | ok | 10 | 9126.491 | 9101.995 | 9147.186 | 1.1191 | 9126.057 | 1552 | 0.587 |
| `c.native` | ok | 10 | 9385.919 | 9340.977 | 9468.660 | 1.1509 | 9385.409 | 1834 | 0.695 |
| `c.native.march-native` | ok | 10 | 8927.720 | 8901.871 | 9075.628 | 1.0947 | 8927.073 | 1714 | 0.689 |
| `rust.native` | ok | 10 | 9419.447 | 9413.008 | 9656.223 | 1.1550 | 9418.810 | 2204 | 0.715 |
| `rust.native.march-native` | ok | 10 | 9144.456 | 9130.242 | 9280.087 | 1.1213 | 9143.932 | 2158 | 0.738 |
| `nurl.wasm.wasmtime` | ok | 10 | 13667.657 | 13544.610 | 13807.583 | 1.6759 | 13687.579 | 42752 | 18.850 |
| `nurl.wasm.nwasm` | ok | 10 | 11352.547 | 11294.735 | 11570.508 | 1.3920 | 11351.763 | 4438 | 1.099 |
| `c.wasm.wasmtime` | ok | 10 | 12210.301 | 12169.345 | 12323.758 | 1.4972 | 12223.683 | 44144 | 4.806 |
| `c.wasm.nwasm` | ok | 10 | 12183.498 | 12143.760 | 12391.037 | 1.4939 | 12181.177 | 4920 | 1.248 |
| `rust.wasm.wasmtime` | ok | 10 | 15101.705 | 15067.035 | 15364.644 | 1.8517 | 15152.149 | 40904 | 23.610 |
| `rust.wasm.nwasm` | ok | 10 | 12351.286 | 12267.194 | 12619.012 | 1.5145 | 12349.255 | 6710 | 2.090 |

### `sieve`

Sieve of Eratosthenes to 10M. Part 22 (`intel-avx512ifma-vaes-sha-adx`). Output: `332289500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 16385.985 | 16055.329 | 16755.133 | 1.1104 | 16385.267 | 11274 | 0.623 |
| `nurl.native.dispatch-off` | ok | 10 | 16416.345 | 16090.712 | 16594.734 | 1.1124 | 16414.112 | 11120 | 0.584 |
| `nurl.native.march-native` | ok | 10 | 14757.376 | 14603.866 | 14922.826 | 1.0000 | 14756.679 | 11120 | 0.609 |
| `c.native` | ok | 10 | 16479.149 | 16140.928 | 16659.744 | 1.1167 | 16478.029 | 11520 | 0.627 |
| `c.native.march-native` | ok | 10 | 14894.618 | 14602.863 | 15216.047 | 1.0093 | 14893.909 | 11510 | 0.639 |
| `rust.native` | ok | 10 | 16528.758 | 16071.193 | 16867.322 | 1.1200 | 16527.984 | 11788 | 0.747 |
| `rust.native.march-native` | ok | 10 | 16001.218 | 15710.024 | 16207.566 | 1.0843 | 16000.668 | 11808 | 0.796 |
| `nurl.wasm.wasmtime` | ok | 10 | 16836.613 | 16526.126 | 17098.501 | 1.1409 | 16859.440 | 51696 | 22.175 |
| `nurl.wasm.nwasm` | ok | 10 | 16819.893 | 16654.035 | 17165.243 | 1.1398 | 16818.960 | 13698 | 1.137 |
| `c.wasm.wasmtime` | ok | 10 | 19918.565 | 19557.176 | 20153.754 | 1.3497 | 19935.495 | 50266 | 5.066 |
| `c.wasm.nwasm` | ok | 10 | 17360.429 | 16973.692 | 17845.462 | 1.1764 | 17359.786 | 14288 | 1.357 |
| `rust.wasm.wasmtime` | ok | 10 | 18726.932 | 18398.111 | 19106.091 | 1.2690 | 18788.253 | 50182 | 29.607 |
| `rust.wasm.nwasm` | ok | 10 | 17516.562 | 17097.421 | 17717.056 | 1.1870 | 17515.482 | 16110 | 2.223 |

### `fib`

Recursive fib(35). Part 8 (`amd-avx512ifma-vaes-sha-adx`). Output: `4613732500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 8949.757 | 8796.667 | 9635.104 | 1.0092 | 8949.333 | 1466 | 0.567 |
| `nurl.native.dispatch-off` | ok | 10 | 8867.889 | 8691.009 | 9276.455 | 1.0000 | 8867.287 | 1544 | 0.566 |
| `nurl.native.march-native` | ok | 10 | 8964.045 | 8682.806 | 9205.346 | 1.0108 | 8963.790 | 1542 | 0.578 |
| `c.native` | ok | 10 | 9148.345 | 9061.894 | 9383.214 | 1.0316 | 9148.002 | 1792 | 0.598 |
| `c.native.march-native` | ok | 10 | 9157.170 | 9007.697 | 10049.270 | 1.0326 | 9156.711 | 1698 | 0.605 |
| `rust.native` | ok | 10 | 9208.801 | 9041.894 | 9332.076 | 1.0384 | 9208.501 | 2106 | 0.755 |
| `rust.native.march-native` | ok | 10 | 9292.201 | 9027.190 | 9776.565 | 1.0478 | 9291.788 | 2034 | 0.792 |
| `nurl.wasm.wasmtime` | ok | 10 | 11197.996 | 10962.291 | 11833.358 | 1.2628 | 11216.035 | 43648 | 18.751 |
| `nurl.wasm.nwasm` | ok | 10 | 9420.183 | 9193.736 | 10126.442 | 1.0623 | 9419.080 | 3912 | 1.074 |
| `c.wasm.wasmtime` | ok | 10 | 11595.879 | 11425.682 | 11961.933 | 1.3076 | 11606.394 | 40588 | 4.359 |
| `c.wasm.nwasm` | ok | 10 | 9412.926 | 9245.215 | 9660.121 | 1.0615 | 9412.624 | 4512 | 1.267 |
| `rust.wasm.wasmtime` | ok | 10 | 10623.383 | 9998.151 | 11039.556 | 1.1980 | 10661.609 | 40340 | 21.537 |
| `rust.wasm.nwasm` | ok | 10 | 9423.224 | 9333.210 | 9922.353 | 1.0626 | 9422.932 | 6230 | 2.015 |

### `collatz`

Longest Collatz chain below 100k. Part 5 (`intel-avx512ifma-vaes-sha-adx`). Output: `744`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 9677.352 | 9495.304 | 9889.770 | 1.0966 | 9676.885 | 1466 | 0.600 |
| `nurl.native.dispatch-off` | ok | 10 | 9686.887 | 9602.255 | 9782.770 | 1.0977 | 9686.179 | 1544 | 0.609 |
| `nurl.native.march-native` | ok | 10 | 9297.371 | 9205.564 | 9382.510 | 1.0535 | 9293.626 | 1476 | 0.636 |
| `c.native` | ok | 10 | 9748.722 | 9620.900 | 9938.004 | 1.1047 | 9747.826 | 1798 | 0.646 |
| `c.native.march-native` | ok | 10 | 9214.199 | 9104.472 | 9309.451 | 1.0441 | 9213.662 | 1754 | 0.741 |
| `rust.native` | ok | 10 | 9772.586 | 9588.953 | 9897.065 | 1.1074 | 9772.036 | 2116 | 0.693 |
| `rust.native.march-native` | ok | 10 | 9314.633 | 9192.172 | 9458.412 | 1.0555 | 9313.967 | 2168 | 0.843 |
| `nurl.wasm.wasmtime` | ok | 10 | 12054.503 | 11889.054 | 12152.398 | 1.3660 | 12077.995 | 40880 | 20.204 |
| `nurl.wasm.nwasm` | ok | 10 | 8826.404 | 8756.749 | 8867.308 | 1.0002 | 8825.849 | 3968 | 1.149 |
| `c.wasm.wasmtime` | ok | 10 | 12130.257 | 12017.173 | 12195.338 | 1.3745 | 12143.235 | 40268 | 4.756 |
| `c.wasm.nwasm` | ok | 10 | 8824.980 | 8697.210 | 8884.746 | 1.0000 | 8824.352 | 4502 | 1.329 |
| `rust.wasm.wasmtime` | ok | 10 | 12132.404 | 11940.080 | 12304.200 | 1.3748 | 12187.546 | 42714 | 26.618 |
| `rust.wasm.nwasm` | ok | 10 | 8844.233 | 8717.144 | 9049.969 | 1.0022 | 8843.295 | 6236 | 2.279 |

### `matmul`

256x256 integer matrix product. Part 13 (`amd-avx512ifma-vaes-sha-adx`). Output: `196607939`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 9188.094 | 9138.024 | 9663.488 | 1.1559 | 9187.409 | 2956 | 0.567 |
| `nurl.native.dispatch-off` | ok | 10 | 9127.381 | 8914.891 | 9358.822 | 1.1483 | 9126.579 | 2956 | 0.577 |
| `nurl.native.march-native` | ok | 10 | 7984.564 | 7931.957 | 8083.796 | 1.0045 | 7983.800 | 2962 | 0.564 |
| `c.native` | ok | 10 | 9175.275 | 8886.613 | 9476.321 | 1.1543 | 9174.393 | 3148 | 0.599 |
| `c.native.march-native` | ok | 10 | 7948.598 | 7872.443 | 8060.819 | 1.0000 | 7947.891 | 3344 | 0.610 |
| `rust.native` | ok | 10 | 9198.273 | 8897.712 | 9397.484 | 1.1572 | 9197.573 | 3680 | 0.754 |
| `rust.native.march-native` | ok | 10 | 7985.530 | 7909.272 | 8106.272 | 1.0046 | 7984.860 | 3672 | 0.818 |
| `nurl.wasm.wasmtime` | ok | 10 | 8243.175 | 8190.488 | 8536.884 | 1.0371 | 8256.667 | 43762 | 16.871 |
| `nurl.wasm.nwasm` | ok | 10 | 8551.505 | 8438.397 | 8821.213 | 1.0759 | 8550.938 | 5576 | 1.079 |
| `c.wasm.wasmtime` | ok | 10 | 7987.671 | 7849.919 | 8208.103 | 1.0049 | 7997.693 | 44510 | 4.376 |
| `c.wasm.nwasm` | ok | 10 | 8377.759 | 8207.542 | 8604.177 | 1.0540 | 8377.130 | 6116 | 1.256 |
| `rust.wasm.wasmtime` | ok | 10 | 8484.054 | 8296.185 | 8579.423 | 1.0674 | 8524.680 | 45152 | 19.104 |
| `rust.wasm.nwasm` | ok | 10 | 8478.607 | 8356.422 | 8836.358 | 1.0667 | 8477.687 | 7888 | 1.984 |

### `json_parse`

20 parses of a 64 KB document. Part 11 (`intel-avx512ifma-vaes-sha-adx`). Output: `10000`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 1515.990 | 1496.787 | 1537.286 | 1.0195 | 1515.657 | 2220 | 0.598 |
| `nurl.native.dispatch-off` | ok | 10 | 1516.159 | 1490.440 | 1534.760 | 1.0197 | 1515.965 | 2220 | 0.569 |
| `nurl.native.march-native` | ok | 10 | 1513.439 | 1484.608 | 1548.028 | 1.0178 | 1513.186 | 2220 | 0.587 |
| `c.native` | ok | 10 | 3202.449 | 3178.652 | 3230.216 | 2.1537 | 3202.248 | 2202 | 0.637 |
| `c.native.march-native` | ok | 10 | 3196.221 | 3168.040 | 3239.302 | 2.1495 | 3195.948 | 2206 | 0.634 |
| `rust.native` | ok | 10 | 4588.379 | 4558.785 | 4659.096 | 3.0858 | 4588.070 | 2792 | 0.680 |
| `rust.native.march-native` | ok | 10 | 4605.215 | 4538.593 | 4658.806 | 3.0971 | 4604.833 | 2816 | 0.773 |
| `nurl.wasm.wasmtime` | ok | 10 | 2467.756 | 2443.831 | 2504.182 | 1.6596 | 2517.822 | 43786 | 20.727 |
| `nurl.wasm.nwasm` | ok | 10 | 1960.895 | 1936.299 | 1992.886 | 1.3188 | 1960.591 | 5652 | 1.064 |
| `c.wasm.wasmtime` | ok | 10 | 2529.700 | 2514.844 | 2542.932 | 1.7013 | 2557.282 | 42124 | 4.748 |
| `c.wasm.nwasm` | ok | 10 | 1486.929 | 1464.438 | 1503.904 | 1.0000 | 1486.590 | 5652 | 1.280 |
| `rust.wasm.wasmtime` | ok | 10 | 3643.198 | 3631.060 | 3790.996 | 2.4501 | 3725.175 | 41564 | 26.106 |
| `rust.wasm.nwasm` | ok | 10 | 3053.915 | 3028.214 | 3299.032 | 2.0538 | 3053.647 | 7752 | 2.163 |

### `nbody`

500k n-body integration steps. Part 14 (`intel-avx512ifma-vaes-sha-adx`). Output: `4595257639126130921`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 13079.090 | 13011.176 | 13270.421 | 1.0884 | 13078.029 | 1392 | 0.719 |
| `nurl.native.dispatch-off` | ok | 10 | 13081.479 | 12987.347 | 13433.731 | 1.0886 | 13080.463 | 1544 | 0.658 |
| `nurl.native.march-native` | ok | 10 | 15141.980 | 15052.979 | 15693.197 | 1.2601 | 15140.030 | 1546 | 0.634 |
| `c.native` | ok | 10 | 13666.297 | 13627.494 | 14025.596 | 1.1373 | 13665.130 | 1812 | 0.782 |
| `c.native.march-native` | ok | 10 | 14943.949 | 14902.135 | 15550.426 | 1.2436 | 14942.363 | 1710 | 0.745 |
| `rust.native` | ok | 10 | 12016.291 | 11993.978 | 12260.218 | 1.0000 | 12014.969 | 2086 | 0.795 |
| `rust.native.march-native` | ok | 10 | 12347.031 | 12293.552 | 12677.616 | 1.0275 | 12344.179 | 2084 | 0.864 |
| `nurl.wasm.wasmtime` | ok | 10 | 13879.143 | 13842.744 | 14407.668 | 1.1550 | 13903.034 | 41080 | 23.029 |
| `nurl.wasm.nwasm` | ok | 10 | 13034.273 | 12946.775 | 13286.387 | 1.0847 | 13032.790 | 4256 | 1.205 |
| `c.wasm.wasmtime` | ok | 10 | 12769.962 | 12744.903 | 13244.930 | 1.0627 | 12784.389 | 40372 | 5.855 |
| `c.wasm.nwasm` | ok | 10 | 12566.298 | 12514.597 | 13010.332 | 1.0458 | 12564.999 | 4618 | 1.535 |
| `rust.wasm.wasmtime` | ok | 10 | 12991.990 | 12832.397 | 13534.380 | 1.0812 | 13059.417 | 41908 | 29.855 |
| `rust.wasm.nwasm` | ok | 10 | 12721.531 | 12684.485 | 12917.324 | 1.0587 | 12720.438 | 6382 | 2.407 |

### `safe_record_array`

10M by-value record updates in a Vec. Part 20 (`amd-avx512ifma-vaes-sha-adx`). Output: `493282795038660272`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 20827.175 | 20671.780 | 20934.819 | 1.1251 | 20825.929 | 1602 | 0.562 |
| `nurl.native.dispatch-off` | ok | 10 | 20816.744 | 20673.522 | 20968.216 | 1.1246 | 20815.458 | 1520 | 0.566 |
| `nurl.native.march-native` | ok | 10 | 21506.071 | 21320.771 | 22061.975 | 1.1618 | 21503.185 | 1520 | 0.566 |
| `c.native` | ok | 10 | 18511.034 | 18409.340 | 18606.026 | 1.0000 | 18509.558 | 1818 | 0.605 |
| `c.native.march-native` | ok | 10 | 18950.771 | 18647.433 | 19127.085 | 1.0238 | 18948.651 | 1878 | 0.599 |
| `rust.native` | ok | 10 | 20844.156 | 20705.890 | 20994.118 | 1.1260 | 20842.900 | 2178 | 0.719 |
| `rust.native.march-native` | ok | 10 | 20989.956 | 20707.415 | 21460.688 | 1.1339 | 20988.588 | 2284 | 0.779 |
| `nurl.wasm.wasmtime` | ok | 10 | 24050.658 | 23980.690 | 24274.738 | 1.2993 | 24067.428 | 42678 | 18.114 |
| `nurl.wasm.nwasm` | ok | 10 | 23655.313 | 23589.160 | 23923.401 | 1.2779 | 23653.564 | 4308 | 1.023 |
| `c.wasm.wasmtime` | ok | 10 | 24194.275 | 24061.727 | 24227.071 | 1.3070 | 24204.061 | 41830 | 4.115 |
| `c.wasm.nwasm` | ok | 10 | 23754.757 | 23680.978 | 23988.354 | 1.2833 | 23753.508 | 4760 | 1.249 |
| `rust.wasm.wasmtime` | ok | 10 | 23454.518 | 23382.808 | 23627.364 | 1.2671 | 23492.505 | 43308 | 19.547 |
| `rust.wasm.nwasm` | ok | 10 | 23115.685 | 22916.868 | 23196.971 | 1.2488 | 23113.754 | 6530 | 1.985 |

### `payload_state_machine`

10M events through an enum/result state machine. Part 16 (`amd-avx2-vaes-sha-adx`). Output: `5347458162351205441`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 36102.091 | 36079.654 | 36231.428 | 1.0394 | 36099.755 | 1392 | 0.762 |
| `nurl.native.dispatch-off` | ok | 10 | 36131.700 | 36078.691 | 36190.634 | 1.0402 | 36129.368 | 1392 | 0.706 |
| `nurl.native.march-native` | ok | 10 | 36047.245 | 36016.509 | 36124.803 | 1.0378 | 36042.638 | 1392 | 0.752 |
| `c.native` | ok | 10 | 35089.609 | 35044.514 | 35136.197 | 1.0102 | 35086.869 | 1716 | 0.789 |
| `c.native.march-native` | ok | 10 | 34734.744 | 34661.333 | 34760.623 | 1.0000 | 34732.171 | 1756 | 0.768 |
| `rust.native` | ok | 10 | 35347.219 | 35308.987 | 35441.470 | 1.0176 | 35344.825 | 2242 | 0.940 |
| `rust.native.march-native` | ok | 10 | 35210.279 | 35197.705 | 35321.442 | 1.0137 | 35206.020 | 2214 | 0.990 |
| `nurl.wasm.wasmtime` | ok | 10 | 52534.565 | 52447.233 | 52751.177 | 1.5125 | 52567.237 | 42346 | 25.800 |
| `nurl.wasm.nwasm` | ok | 10 | 46787.372 | 46735.904 | 46870.843 | 1.3470 | 46784.766 | 4112 | 1.345 |
| `c.wasm.wasmtime` | ok | 10 | 52110.633 | 52048.807 | 52460.565 | 1.5002 | 52123.552 | 43782 | 5.645 |
| `c.wasm.nwasm` | ok | 10 | 45200.234 | 45190.038 | 45329.978 | 1.3013 | 45197.418 | 4622 | 2.014 |
| `rust.wasm.wasmtime` | ok | 10 | 51263.238 | 51219.092 | 51330.063 | 1.4758 | 51337.509 | 43322 | 32.808 |
| `rust.wasm.nwasm` | ok | 10 | 45846.379 | 45816.718 | 45887.423 | 1.3199 | 45843.897 | 6950 | 4.253 |

### `captured_closure_queue`

10M calls through a queue of 16 closures. Part 3 (`amd-avx512ifma-vaes-sha-adx`). Output: `7807778943232562778`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 37232.003 | 36592.163 | 37931.382 | 1.0000 | 37230.236 | 1396 | 0.586 |
| `nurl.native.dispatch-off` | ok | 10 | 37287.678 | 36293.065 | 37934.280 | 1.0015 | 37284.897 | 1396 | 0.599 |
| `nurl.native.march-native` | ok | 10 | 37500.050 | 36443.279 | 38361.461 | 1.0072 | 37498.357 | 1396 | 0.579 |
| `c.native` | ok | 10 | 37809.523 | 37356.738 | 38965.227 | 1.0155 | 37808.218 | 1816 | 0.620 |
| `c.native.march-native` | ok | 10 | 38102.644 | 37362.926 | 39088.573 | 1.0234 | 38100.997 | 1758 | 0.623 |
| `rust.native` | ok | 10 | 39879.008 | 39422.203 | 41413.490 | 1.0711 | 39876.538 | 2176 | 0.777 |
| `rust.native.march-native` | ok | 10 | 40603.155 | 39804.923 | 41792.175 | 1.0905 | 40600.590 | 2150 | 0.806 |
| `nurl.wasm.wasmtime` | ok | 10 | 54051.922 | 52881.533 | 55731.718 | 1.4518 | 54072.296 | 42660 | 18.371 |
| `nurl.wasm.nwasm` | ok | 10 | 45044.137 | 43567.331 | 46255.892 | 1.2098 | 45042.075 | 4170 | 1.089 |
| `c.wasm.wasmtime` | ok | 10 | 58763.431 | 56599.009 | 59779.267 | 1.5783 | 58773.712 | 41472 | 4.491 |
| `c.wasm.nwasm` | ok | 10 | 44031.557 | 43047.701 | 45347.321 | 1.1826 | 44029.228 | 4652 | 1.353 |
| `rust.wasm.wasmtime` | ok | 10 | 58276.336 | 56686.417 | 59106.588 | 1.5652 | 58318.405 | 40890 | 20.604 |
| `rust.wasm.nwasm` | ok | 10 | 49416.358 | 48086.476 | 50422.011 | 1.3273 | 49412.761 | 6980 | 2.239 |

### `dynamic_method_mix`

10M two-method calls on 64 trait objects. Part 7 (`amd-avx512ifma-vaes-sha-adx`). Output: `842230619483537169`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 50032.307 | 49481.511 | 50558.047 | 1.0380 | 50028.600 | 1478 | 0.608 |
| `nurl.native.dispatch-off` | ok | 10 | 49838.306 | 49559.754 | 50784.448 | 1.0340 | 49834.959 | 1560 | 0.599 |
| `nurl.native.march-native` | ok | 10 | 50605.638 | 50449.970 | 50871.106 | 1.0499 | 50601.723 | 1564 | 0.602 |
| `c.native` | ok | 10 | 53228.840 | 52951.211 | 54906.387 | 1.1044 | 53223.156 | 1696 | 0.657 |
| `c.native.march-native` | ok | 10 | 48198.896 | 48154.893 | 48227.334 | 1.0000 | 48194.490 | 1790 | 0.647 |
| `rust.native` | ok | 10 | 49528.390 | 48946.882 | 49790.738 | 1.0276 | 49525.141 | 2168 | 0.819 |
| `rust.native.march-native` | ok | 10 | 49944.911 | 49129.201 | 50310.575 | 1.0362 | 49939.876 | 2246 | 0.821 |
| `nurl.wasm.wasmtime` | ok | 10 | 86591.231 | 86131.596 | 87175.187 | 1.7965 | 86622.681 | 45678 | 21.215 |
| `nurl.wasm.nwasm` | ok | 10 | 70049.954 | 66840.556 | 70713.825 | 1.4534 | 70043.120 | 4294 | 1.113 |
| `c.wasm.wasmtime` | ok | 10 | 79477.505 | 79103.896 | 80134.104 | 1.6489 | 79489.238 | 43626 | 4.548 |
| `c.wasm.nwasm` | ok | 10 | 68180.207 | 67528.357 | 71065.206 | 1.4146 | 68172.810 | 4756 | 1.459 |
| `rust.wasm.wasmtime` | ok | 10 | 82023.110 | 81759.792 | 82223.529 | 1.7018 | 82077.095 | 40670 | 26.588 |
| `rust.wasm.nwasm` | ok | 10 | 74369.193 | 70648.953 | 77371.089 | 1.5430 | 74361.212 | 6484 | 2.255 |

### `csv_table_pipeline`

4 parses + scans of a 100k-row RFC 4180 table. Part 6 (`amd-avx512ifma-vaes-sha-adx`). Output: `1111406597239007603`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 20177.948 | 19968.418 | 20489.642 | 1.0217 | 20176.626 | 21056 | 0.602 |
| `nurl.native.dispatch-off` | ok | 10 | 20330.424 | 20020.280 | 20701.806 | 1.0294 | 20328.381 | 21056 | 0.553 |
| `nurl.native.march-native` | ok | 10 | 20324.613 | 19990.092 | 21595.132 | 1.0291 | 20322.685 | 21116 | 0.552 |
| `c.native` | ok | 10 | 30933.659 | 30306.147 | 31610.014 | 1.5663 | 30929.800 | 24914 | 0.656 |
| `c.native.march-native` | ok | 10 | 29389.133 | 28966.300 | 31271.494 | 1.4881 | 29386.213 | 24920 | 0.625 |
| `rust.native` | ok | 10 | 19749.742 | 19248.479 | 20091.671 | 1.0000 | 19747.934 | 26538 | 0.750 |
| `rust.native.march-native` | ok | 10 | 20098.940 | 19628.361 | 20385.857 | 1.0177 | 20096.400 | 26484 | 0.782 |
| `nurl.wasm.wasmtime` | ok | 10 | 23346.979 | 23117.506 | 23746.972 | 1.1821 | 23384.923 | 70954 | 17.705 |
| `nurl.wasm.nwasm` | ok | 10 | 20283.373 | 20182.919 | 20696.727 | 1.0270 | 20281.087 | 27210 | 1.069 |
| `c.wasm.wasmtime` | ok | 10 | 34286.994 | 33865.664 | 35366.966 | 1.7361 | 34299.924 | 81310 | 5.720 |
| `c.wasm.nwasm` | ok | 10 | 23857.795 | 23712.204 | 24486.063 | 1.2080 | 23854.948 | 42042 | 1.315 |
| `rust.wasm.wasmtime` | ok | 10 | 30804.678 | 30590.622 | 31430.999 | 1.5598 | 30849.583 | 78830 | 19.803 |
| `rust.wasm.nwasm` | ok | 10 | 26714.634 | 26386.878 | 27252.006 | 1.3527 | 26712.227 | 42324 | 2.041 |

### `chacha20`

ChaCha20 over 16 MiB (RFC 8439). Part 4 (`amd-avx512ifma-vaes-sha-adx`). Output: `335126746446435994`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 1058.203 | 1050.596 | 1098.389 | 1.0000 | 1058.018 | 1704 | 0.584 |
| `nurl.native.dispatch-off` | ok | 10 | 6139.015 | 6059.670 | 6330.351 | 5.8014 | 6138.615 | 1610 | 0.577 |
| `nurl.native.march-native` | ok | 10 | 1101.830 | 1061.746 | 1139.630 | 1.0412 | 1101.617 | 1700 | 0.576 |
| `c.native` | ok | 10 | 8421.802 | 8227.497 | 8646.770 | 7.9586 | 8421.296 | 1918 | 0.627 |
| `c.native.march-native` | ok | 10 | 14127.298 | 13843.112 | 14414.929 | 13.3503 | 14126.301 | 1880 | 0.618 |
| `rust.native` | ok | 10 | 9636.404 | 9419.749 | 9944.881 | 9.1064 | 9635.677 | 2180 | 0.795 |
| `rust.native.march-native` | ok | 10 | 8544.207 | 8476.780 | 8722.674 | 8.0743 | 8543.359 | 2262 | 0.815 |
| `nurl.wasm.wasmtime` | ok | 10 | 11743.825 | 11466.483 | 12089.153 | 11.0979 | 11768.470 | 43280 | 18.499 |
| `nurl.wasm.nwasm` | ok | 10 | 9884.139 | 9710.161 | 10095.522 | 9.3405 | 9883.434 | 4966 | 1.068 |
| `c.wasm.wasmtime` | ok | 10 | 11986.647 | 11606.421 | 12292.731 | 11.3274 | 11999.753 | 42918 | 4.592 |
| `c.wasm.nwasm` | ok | 10 | 11152.387 | 10863.829 | 11365.350 | 10.5390 | 11149.987 | 4630 | 1.354 |
| `rust.wasm.wasmtime` | ok | 10 | 12058.795 | 11835.650 | 12247.736 | 11.3955 | 12099.192 | 40644 | 20.614 |
| `rust.wasm.nwasm` | ok | 10 | 11457.079 | 11269.836 | 11857.017 | 10.8269 | 11456.103 | 6442 | 2.111 |

### `poly1305`

Poly1305 MACs over 64 MiB (RFC 8439). Part 17 (`amd-avx2-vaes-sha-adx`). Output: `617985324282525503`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 5019.385 | 5015.322 | 5254.938 | 1.0000 | 5019.005 | 1568 | 0.716 |
| `nurl.native.dispatch-off` | ok | 10 | 10287.273 | 10268.502 | 10299.155 | 2.0495 | 10286.651 | 1632 | 0.702 |
| `nurl.native.march-native` | ok | 10 | 10363.376 | 10345.914 | 10386.446 | 2.0647 | 10362.607 | 1568 | 0.723 |
| `c.native` | ok | 10 | 9672.489 | 9663.659 | 9683.788 | 1.9270 | 9671.836 | 1828 | 0.756 |
| `c.native.march-native` | ok | 10 | 9708.152 | 9706.100 | 9713.530 | 1.9341 | 9707.486 | 1824 | 0.762 |
| `rust.native` | ok | 10 | 9660.130 | 9653.798 | 9678.990 | 1.9246 | 9659.396 | 2164 | 0.957 |
| `rust.native.march-native` | ok | 10 | 9618.106 | 9611.595 | 9638.293 | 1.9162 | 9617.245 | 2204 | 0.963 |
| `nurl.wasm.wasmtime` | ok | 10 | 56568.660 | 56525.630 | 56771.950 | 11.2700 | 56600.615 | 44784 | 25.345 |
| `nurl.wasm.nwasm` | ok | 10 | 18777.820 | 18764.095 | 18799.217 | 3.7411 | 18776.022 | 4326 | 1.341 |
| `c.wasm.wasmtime` | ok | 10 | 55573.860 | 55537.933 | 55595.884 | 11.0718 | 55588.257 | 41638 | 5.788 |
| `c.wasm.nwasm` | ok | 10 | 15547.667 | 15541.131 | 15567.193 | 3.0975 | 15546.918 | 4642 | 1.958 |
| `rust.wasm.wasmtime` | ok | 10 | 65264.789 | 65147.671 | 65401.324 | 13.0025 | 65333.395 | 42002 | 34.381 |
| `rust.wasm.nwasm` | ok | 10 | 17157.436 | 17148.124 | 17181.809 | 3.4182 | 17156.415 | 6458 | 3.415 |

### `blake2b`

BLAKE2b-512 over 32 MiB (RFC 7693). Part 1 (`amd-avx512ifma-vaes-sha-adx`). Output: `8708907482688270081`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 17594.854 | 17574.901 | 17611.703 | 1.0000 | 17592.457 | 1568 | 0.592 |
| `nurl.native.dispatch-off` | ok | 10 | 17598.747 | 17577.936 | 17647.436 | 1.0002 | 17597.951 | 1568 | 0.580 |
| `nurl.native.march-native` | ok | 10 | 17882.924 | 17855.010 | 18236.928 | 1.0164 | 17882.063 | 1572 | 0.580 |
| `c.native` | ok | 10 | 27739.504 | 27714.816 | 28805.168 | 1.5766 | 27738.458 | 1874 | 0.641 |
| `c.native.march-native` | ok | 10 | 26190.259 | 26132.829 | 27029.442 | 1.4885 | 26188.677 | 1842 | 0.624 |
| `rust.native` | ok | 10 | 29427.089 | 29400.569 | 29459.284 | 1.6725 | 29425.800 | 2238 | 0.799 |
| `rust.native.march-native` | ok | 10 | 28469.318 | 28428.100 | 28825.841 | 1.6180 | 28468.483 | 2240 | 0.816 |
| `nurl.wasm.wasmtime` | ok | 10 | 19418.661 | 19404.422 | 19454.090 | 1.1037 | 19455.175 | 45162 | 21.049 |
| `nurl.wasm.nwasm` | ok | 10 | 19608.278 | 19584.300 | 19656.194 | 1.1144 | 19607.645 | 5374 | 1.109 |
| `c.wasm.wasmtime` | ok | 10 | 31074.691 | 31045.725 | 31160.310 | 1.7661 | 31088.191 | 40552 | 4.551 |
| `c.wasm.nwasm` | ok | 10 | 28678.544 | 28646.603 | 28767.184 | 1.6299 | 28676.802 | 4754 | 1.406 |
| `rust.wasm.wasmtime` | ok | 10 | 37972.716 | 37946.271 | 40052.602 | 2.1582 | 38030.040 | 41840 | 25.420 |
| `rust.wasm.nwasm` | ok | 10 | 31796.675 | 31779.165 | 32249.508 | 1.8072 | 31795.016 | 6086 | 2.320 |

### `sha512`

SHA-512 over 16 MiB (FIPS 180-4). Part 21 (`amd-avx2-vaes-sha-adx`). Output: `3358080520504852300`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 22953.548 | 22804.873 | 23040.292 | 1.1773 | 22952.325 | 1540 | 0.745 |
| `nurl.native.dispatch-off` | ok | 10 | 22987.968 | 22811.433 | 23033.082 | 1.1791 | 22986.576 | 1564 | 0.754 |
| `nurl.native.march-native` | ok | 10 | 19636.962 | 19621.300 | 19675.300 | 1.0072 | 19636.055 | 1520 | 0.723 |
| `c.native` | ok | 10 | 24032.497 | 23966.645 | 24105.827 | 1.2327 | 24030.223 | 1878 | 0.793 |
| `c.native.march-native` | ok | 10 | 19496.024 | 19479.680 | 19523.678 | 1.0000 | 19493.129 | 1924 | 0.777 |
| `rust.native` | ok | 10 | 23743.711 | 23681.765 | 23784.419 | 1.2179 | 23742.365 | 2244 | 0.950 |
| `rust.native.march-native` | ok | 10 | 20699.049 | 20632.184 | 20824.314 | 1.0617 | 20698.302 | 2208 | 0.981 |
| `nurl.wasm.wasmtime` | ok | 10 | 26462.747 | 26411.340 | 26538.976 | 1.3573 | 26500.262 | 42094 | 26.508 |
| `nurl.wasm.nwasm` | ok | 10 | 24381.601 | 24345.504 | 24918.789 | 1.2506 | 24380.406 | 4474 | 1.295 |
| `c.wasm.wasmtime` | ok | 10 | 27347.424 | 27282.616 | 27422.175 | 1.4027 | 27366.252 | 41364 | 6.722 |
| `c.wasm.nwasm` | ok | 10 | 27012.454 | 26981.834 | 27037.303 | 1.3855 | 27010.667 | 4646 | 2.004 |
| `rust.wasm.wasmtime` | ok | 10 | 28700.817 | 28668.312 | 28757.110 | 1.4721 | 28778.851 | 43256 | 33.873 |
| `rust.wasm.nwasm` | ok | 10 | 26040.333 | 26012.973 | 26085.850 | 1.3357 | 26038.999 | 6050 | 3.353 |

### `x25519`

1000 chained X25519 scalar mults (RFC 7748). Part 24 (`intel-avx512ifma-vaes-sha-adx`). Output: `4027493261639291887`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 10485.750 | 10176.396 | 10955.415 | 1.0000 | 10484.969 | 1572 | 0.589 |
| `nurl.native.dispatch-off` | ok | 10 | 12712.463 | 12554.652 | 13031.231 | 1.2124 | 12711.399 | 1572 | 0.532 |
| `nurl.native.march-native` | ok | 10 | 10823.401 | 10574.285 | 11330.134 | 1.0322 | 10822.444 | 1574 | 0.571 |
| `c.native` | ok | 10 | 17167.420 | 16681.173 | 17504.704 | 1.6372 | 17166.071 | 1824 | 0.637 |
| `c.native.march-native` | ok | 10 | 17074.538 | 16594.715 | 17468.171 | 1.6284 | 17073.073 | 1770 | 0.687 |
| `rust.native` | ok | 10 | 16640.206 | 16124.384 | 17019.948 | 1.5869 | 16636.858 | 2164 | 0.657 |
| `rust.native.march-native` | ok | 10 | 16258.728 | 15631.003 | 16599.355 | 1.5506 | 16256.627 | 2118 | 0.791 |
| `nurl.wasm.wasmtime` | ok | 10 | 80252.616 | 78865.668 | 82859.429 | 7.6535 | 80286.859 | 45846 | 19.260 |
| `nurl.wasm.nwasm` | ok | 10 | 26190.287 | 25745.254 | 27282.136 | 2.4977 | 26188.538 | 7146 | 1.087 |
| `c.wasm.wasmtime` | ok | 10 | 91959.987 | 90965.049 | 93889.396 | 8.7700 | 91982.938 | 55208 | 4.826 |
| `c.wasm.nwasm` | ok | 10 | 29205.201 | 28173.469 | 29992.315 | 2.7852 | 29203.385 | 15522 | 1.223 |
| `rust.wasm.wasmtime` | ok | 10 | 114824.006 | 113033.010 | 116852.089 | 10.9505 | 114893.250 | 54260 | 24.905 |
| `rust.wasm.nwasm` | ok | 10 | 29049.548 | 28396.784 | 29398.348 | 2.7704 | 29047.823 | 17252 | 2.145 |

## Compile time

Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor)_ | _89.195_ | _89.282_ | _106.526_ | _30.700_ | _32.245_ | _43.766_ | _55.088_ | _56.744_ | _69.245_ |
| `lcg` | 98.464 | 100.485 | 113.681 | 37.175 | 38.277 | 42.755 | 60.979 | 63.845 | 75.953 |
| `packet_classifier` | 81.195 | 83.984 | 89.407 | 29.859 | 31.841 | 34.278 | 51.761 | 59.966 | 63.333 |
| `ring_write` | 88.946 | 92.593 | 92.317 | 31.697 | 33.410 | 35.906 | 55.133 | 54.519 | 63.223 |
| `histogram_bins` | 97.790 | 101.094 | 106.561 | 33.765 | 35.596 | 36.382 | 55.615 | 58.198 | 66.592 |
| `prefix_scan` | 82.798 | 82.268 | 87.672 | 31.761 | 33.852 | 31.750 | 50.686 | 52.292 | 59.430 |
| `binary_search` | 85.612 | 87.301 | 85.934 | 28.315 | 30.663 | 31.635 | 49.671 | 53.045 | 59.374 |
| `sort_window` | 99.410 | 100.581 | 99.827 | 33.532 | 29.714 | 27.918 | 60.560 | 60.106 | 67.186 |
| `bloom_filter` | 119.051 | 125.206 | 138.864 | 42.466 | 46.149 | 41.815 | 68.298 | 71.044 | 83.249 |
| `hash_join` | 129.632 | 128.167 | 124.048 | 45.653 | 49.655 | 24.654 | 72.667 | 78.670 | 81.625 |
| `sieve` | 109.273 | 114.079 | 106.698 | 34.807 | 36.419 | 29.790 | 65.133 | 69.704 | 76.688 |
| `fib` | 76.398 | 77.274 | 81.064 | 30.843 | 31.895 | 32.431 | 49.086 | 51.136 | 58.349 |
| `collatz` | 80.138 | 84.003 | 85.398 | 27.723 | 27.060 | 29.196 | 52.859 | 53.352 | 63.524 |
| `matmul` | 94.039 | 102.162 | 92.857 | 37.200 | 44.005 | 30.594 | 62.140 | 70.240 | 69.285 |
| `json_parse` | 438.076 | 434.185 | 405.467 | 52.839 | 52.537 | 27.909 | 136.254 | 142.076 | 128.434 |
| `nbody` | 127.201 | 179.150 | 157.250 | 59.920 | 56.898 | 34.857 | 84.343 | 96.241 | 98.392 |
| `safe_record_array` | 166.171 | 171.811 | 126.234 | 36.123 | 39.603 | 30.370 | 63.360 | 66.893 | 71.679 |
| `payload_state_machine` | 217.511 | 218.664 | 188.253 | 46.913 | 48.544 | 40.461 | 87.280 | 90.193 | 96.994 |
| `captured_closure_queue` | 208.092 | 208.702 | 193.017 | 42.493 | 46.560 | 34.685 | 92.190 | 96.072 | 94.408 |
| `dynamic_method_mix` | 219.641 | 223.426 | 212.691 | 44.136 | 47.399 | 37.303 | 90.385 | 93.045 | 95.112 |
| `csv_table_pipeline` | 406.313 | 440.363 | 488.946 | 100.731 | 112.324 | 31.159 | 163.826 | 173.665 | 165.280 |
| `chacha20` | 396.393 | 321.349 | 273.359 | 60.970 | 52.919 | 32.449 | 78.654 | 81.814 | 84.704 |
| `poly1305` | 403.935 | 378.279 | 294.627 | 68.440 | 88.771 | 42.440 | 109.827 | 112.547 | 123.358 |
| `blake2b` | 299.296 | 297.855 | 272.950 | 51.960 | 59.887 | 35.081 | 95.336 | 104.417 | 103.965 |
| `sha512` | 373.377 | 374.630 | 320.584 | 54.808 | 60.706 | 40.410 | 101.100 | 112.723 | 112.089 |
| `x25519` | 988.704 | 911.648 | 640.967 | 407.558 | 361.097 | 27.028 | 452.417 | 429.996 | 472.823 |

## Artefact size

Bytes as built, and after removing debug information: native with `strip`, wasm with
every custom section removed. The `.debug_*` sections and custom sections present are
in the JSON (`facts`).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `lcg` | 15216 / 10800 | 15408 / 10992 | 26993 / 26993 | 6176 / 4520 | 6256 / 4600 | 951976 / 20755 | 4607528 / 337560 | 4607608 / 337640 | 2223132 / 52499 |
| `packet_classifier` | 15216 / 10800 | 15536 / 11120 | 26902 / 26902 | 6176 / 4504 | 6336 / 4664 | 952047 / 20713 | 4607944 / 337712 | 4608104 / 337872 | 2223075 / 52259 |
| `ring_write` | 17640 / 12648 | 17896 / 12904 | 27610 / 27610 | 6368 / 4672 | 6472 / 4808 | 952321 / 20785 | 4607968 / 337776 | 4608208 / 338016 | 2223116 / 52342 |
| `histogram_bins` | 17896 / 12904 | 18536 / 13544 | 27684 / 27684 | 6608 / 4912 | 7216 / 5544 | 952522 / 20868 | 4608232 / 338016 | 4608888 / 338672 | 2223220 / 52422 |
| `prefix_scan` | 15472 / 11056 | 15408 / 10992 | 27337 / 27337 | 6424 / 4760 | 6424 / 4760 | 953298 / 21148 | 4608184 / 337984 | 4608184 / 337984 | 2223476 / 52696 |
| `binary_search` | 19360 / 14248 | 19424 / 14312 | 27688 / 27688 | 6760 / 5096 | 7048 / 5384 | 953053 / 21293 | 4608872 / 338664 | 4609208 / 339000 | 2224012 / 53162 |
| `sort_window` | 18720 / 13608 | 18720 / 13608 | 27459 / 27459 | 6408 / 4744 | 6536 / 4872 | 953593 / 21243 | 4608280 / 338080 | 4608280 / 338080 | 2223571 / 52791 |
| `bloom_filter` | 17832 / 12840 | 18024 / 13032 | 27811 / 27811 | 6512 / 4816 | 6736 / 5040 | 953585 / 21009 | 4608136 / 337936 | 4608328 / 338128 | 2223334 / 52548 |
| `hash_join` | 24488 / 19496 | 20904 / 15912 | 30171 / 30171 | 8480 / 6784 | 9680 / 7984 | 960652 / 23026 | 4610408 / 340224 | 4611640 / 341456 | 2225667 / 54846 |
| `sieve` | 18656 / 13544 | 19232 / 14120 | 27709 / 27709 | 7016 / 5264 | 7416 / 5664 | 953223 / 21485 | 4607528 / 337680 | 4608104 / 338256 | 2223104 / 52424 |
| `fib` | 15184 / 10736 | 15184 / 10736 | 26950 / 26950 | 6272 / 4584 | 6272 / 4584 | 952012 / 20711 | 4607096 / 337248 | 4607096 / 337248 | 2222710 / 52114 |
| `collatz` | 15152 / 10736 | 15344 / 10928 | 26886 / 26886 | 6136 / 4472 | 6296 / 4632 | 952064 / 20698 | 4606984 / 337168 | 4607144 / 337328 | 2222688 / 52101 |
| `matmul` | 18976 / 13864 | 24480 / 19368 | 27933 / 27933 | 7112 / 5360 | 12696 / 10944 | 953856 / 21729 | 4608368 / 338344 | 4614176 / 344152 | 2223830 / 53079 |
| `json_parse` | 53680 / 44456 | 54448 / 45224 | 53605 / 53605 | 10040 / 7968 | 10024 / 7952 | 1045292 / 29914 | 4621776 / 348880 | 4621792 / 348896 | 2255418 / 78418 |
| `nbody` | 19936 / 14824 | 19936 / 14824 | 29685 / 29685 | 8112 / 6264 | 7968 / 6120 | 956165 / 22677 | 4608848 / 339040 | 4608832 / 339024 | 2224381 / 53804 |
| `safe_record_array` | 34128 / 27352 | 34576 / 27800 | 32299 / 32299 | 6872 / 5144 | 8552 / 6824 | 955771 / 21938 | 4609088 / 338616 | 4609520 / 339048 | 2224528 / 53502 |
| `payload_state_machine` | 29528 / 23248 | 29592 / 23312 | 30245 / 30245 | 7048 / 5280 | 7048 / 5280 | 958029 / 21890 | 4609736 / 339200 | 4609720 / 339184 | 2224777 / 53672 |
| `captured_closure_queue` | 39280 / 31528 | 39280 / 31528 | 38634 / 38634 | 9120 / 7088 | 9248 / 7216 | 961994 / 23456 | 4614824 / 342192 | 4615064 / 342432 | 2227912 / 55504 |
| `dynamic_method_mix` | 38176 / 30576 | 38240 / 30640 | 37802 / 37802 | 8872 / 6608 | 8888 / 6624 | 959354 / 22634 | 4612864 / 340992 | 4612864 / 340992 | 2226602 / 54736 |
| `csv_table_pipeline` | 72240 / 63992 | 73840 / 65592 | 73665 / 73665 | 17232 / 15136 | 18112 / 16016 | 988574 / 30491 | 4619624 / 348600 | 4620648 / 349624 | 2234298 / 62681 |
| `chacha20` | 48456 / 41848 | 42472 / 35640 | 36075 / 36075 | 7648 / 5928 | 8320 / 6600 | 959651 / 22481 | 4608568 / 338704 | 4609224 / 339360 | 2224304 / 53609 |
| `poly1305` | 41456 / 34392 | 41784 / 34392 | 31799 / 31799 | 7520 / 5800 | 7536 / 5816 | 957699 / 22301 | 4608376 / 338512 | 4608424 / 338560 | 2223997 / 53291 |
| `blake2b` | 41984 / 35096 | 42944 / 36056 | 40338 / 40338 | 9072 / 7256 | 9824 / 8008 | 962177 / 23847 | 4610952 / 341024 | 4612040 / 342112 | 2226404 / 55609 |
| `sha512` | 34984 / 28664 | 34984 / 28664 | 36626 / 36626 | 8368 / 6584 | 8880 / 7096 | 958693 / 23155 | 4609568 / 339656 | 4610704 / 340792 | 2225329 / 54544 |
| `x25519` | 49576 / 43064 | 49448 / 42936 | 45261 / 45261 | 40312 / 38592 | 34456 / 32736 | 1203806 / 76839 | 4641624 / 371760 | 4635528 / 365664 | 2278982 / 108356 |

## wasm module facts

`target_features`: the module's `target_features` custom section as written by the
linker (`+` used). `nwasm inline`: defined functions whose body is byte-identical to
one that `packages/nwasm` replaces with inline instructions at every direct call
(the `__m3_*` bodies in `packages/nwasm/src/interp.nu`: a 64×64→128-bit multiply).

| Benchmark | Module | Defined functions | target_features | nwasm inline |
|---|---|---:|---|---|
| `lcg` | nurl | 88 | — | — |
| `lcg` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `lcg` | rust | 218 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `packet_classifier` | nurl | 88 | — | — |
| `packet_classifier` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `packet_classifier` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `ring_write` | nurl | 93 | — | — |
| `ring_write` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `ring_write` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `histogram_bins` | nurl | 93 | — | — |
| `histogram_bins` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `histogram_bins` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `prefix_scan` | nurl | 88 | — | — |
| `prefix_scan` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `prefix_scan` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `binary_search` | nurl | 93 | — | — |
| `binary_search` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `binary_search` | rust | 223 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sort_window` | nurl | 89 | — | — |
| `sort_window` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sort_window` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `bloom_filter` | nurl | 93 | — | — |
| `bloom_filter` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `bloom_filter` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `hash_join` | nurl | 94 | — | — |
| `hash_join` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `hash_join` | rust | 223 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sieve` | nurl | 93 | — | — |
| `sieve` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sieve` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `fib` | nurl | 89 | — | — |
| `fib` | c | 47 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `fib` | rust | 218 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `collatz` | nurl | 88 | — | — |
| `collatz` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `collatz` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `matmul` | nurl | 93 | — | — |
| `matmul` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `matmul` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `json_parse` | nurl | 168 | — | — |
| `json_parse` | c | 89 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `json_parse` | rust | 293 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `nbody` | nurl | 94 | — | — |
| `nbody` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `nbody` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `safe_record_array` | nurl | 102 | — | — |
| `safe_record_array` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `safe_record_array` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `payload_state_machine` | nurl | 100 | — | — |
| `payload_state_machine` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `payload_state_machine` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `captured_closure_queue` | nurl | 123 | — | — |
| `captured_closure_queue` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `captured_closure_queue` | rust | 235 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `dynamic_method_mix` | nurl | 120 | — | — |
| `dynamic_method_mix` | c | 60 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `dynamic_method_mix` | rust | 232 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `csv_table_pipeline` | nurl | 137 | — | __m3_crt ×1 |
| `csv_table_pipeline` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `csv_table_pipeline` | rust | 229 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `chacha20` | nurl | 99 | — | — |
| `chacha20` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `chacha20` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `poly1305` | nurl | 102 | — | __m3_crt ×1 |
| `poly1305` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | __m3_crt ×1 |
| `poly1305` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | __m3_rust ×1 |
| `blake2b` | nurl | 104 | — | — |
| `blake2b` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `blake2b` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sha512` | nurl | 101 | — | — |
| `sha512` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sha512` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `x25519` | nurl | 100 | — | __m3_crt ×1 |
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

